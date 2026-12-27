# A small stand-in for mspec, enough to run ruby/spec's core files on the engine and on CRuby alike.
require "rbconfig"
class SpecExpectationNotMetError < StandardError; end

module Spec
  class << self
    attr_accessor :groups, :results, :mocks, :shared
  end
  self.groups = []
  self.results = []
  self.mocks = []
  self.shared = {}

  class Group
    attr_reader :name, :hooks, :parent, :inside, :shared_hooks

    def initialize(name, parent)
      @name = name
      @parent = parent
      @inside = []
      @hooks = { before_each: [], after_each: [], before_all: [], after_all: [] }
      # Hooks of shared examples count for the examples next to them too.
      @shared_hooks = { before_each: [], after_each: [] }
    end

    def full_name = parent ? "#{parent.full_name} #{name}" : name.to_s
    def outer(kind) = (parent ? parent.outer(kind) : []) + hooks[kind]
    def inner(kind) = hooks[kind] + (parent ? parent.inner(kind) : [])
  end

  def self.run(group, name, block)
    return if block.nil?

    mocks.clear
    env = Spec.env
    begin
      (group.outer(:before_each) + group.shared_hooks[:before_each]).each { |b| env.instance_exec(&b) }
      env.instance_exec(&block)
      mocks.each(&:__verify)
      error = nil
    rescue Exception => e
      raise if SystemExit === e || Interrupt === e
      error = e
    end
    mocks.each(&:__restore)
    begin
      (group.shared_hooks[:after_each] + group.inner(:after_each)).each { |b| env.instance_exec(&b) }
    rescue Exception => e
      error ||= e
    end
    title = "#{group.full_name} #{name}".gsub(/#<(\S+?):0x\h+/, "#<\\1:")
    results << [title, error]
    if error
      text = (error.message.to_s rescue "?")
      puts "FAIL #{title}"
      $stderr.puts "FAIL #{title}\n     #{error.class}: #{text[0, 300]}\n     #{(error.backtrace || []).reject { |l| l.include?("mspec.rb") || l.include?("spec_helper.rb") }.first(3).join("\n     ")}"
    else
      puts "ok   #{title}"
    end
  end

  def self.env = @env ||= Object.new

  # What `x.should` gives. It has no methods of its own, so that `x.should.frozen?` asks x.
  class Positive < BasicObject
    def initialize(value) = @value = value
    def ==(other) = check(@value == other, "expected #{other.inspect}, got #{@value.inspect}")
    def !=(other) = check(@value != other, "expected not #{other.inspect}")
    def =~(other) = check(@value =~ other, "expected #{@value.inspect} to match #{other.inspect}")
    %i[< > <= >=].each { |op| define_method(op) { |o| check(@value.__send__(op, o), "expected #{@value.inspect} #{op} #{o.inspect}") } }
    def match(matcher) = check(matcher.matches?(@value), matcher.message(@value, "to"))
    def check(ok, text) = ok ? true : ::Kernel.raise(::SpecExpectationNotMetError, text)
    def raise(...) = match(::Spec.env.raise_error(...))
    def equal?(other) = method_missing(:equal?, other)
    def instance_exec(...) = method_missing(:instance_exec, ...)

    def method_missing(name, *args, &block)
      check(@value.__send__(name, *args, &block), "expected #{@value.inspect}.#{name}(#{args.map(&:inspect).join(", ")}) to be true")
    end
  end

  class Negative < Positive
    def ==(other) = check(!(@value == other), "expected not #{other.inspect}")
    def =~(other) = check(!(@value =~ other), "expected #{@value.inspect} not to match")
    def match(matcher) = check(!matcher.matches?(@value), matcher.message(@value, "not to"))

    def method_missing(name, *args, &block)
      check(!@value.__send__(name, *args, &block), "expected #{@value.inspect}.#{name}(#{args.map(&:inspect).join(", ")}) to be false")
    end
  end

  class Matcher
    def initialize(name, &test)
      @name = name
      @test = test
    end

    def matches?(value) = @test.call(value)
    def message(value, to) = "expected #{value.inspect rescue "it"} #{to} #{@name}#{" (#{@note})" if @note}"
    attr_writer :note
  end

  class Expectation
    def initialize(mock, name, negative)
      @mock = mock
      @name = name
      @min = negative ? 0 : 1
      @max = negative ? 0 : 1
      @count = 0
      @returns = [nil]
    end

    attr_reader :name

    def with(*args)
      @args = args
      self
    end

    def and_return(*values)
      @returns = values
      @max = @min = values.size if values.size > 1
      self
    end

    def and_raise(error)
      @error = error
      self
    end

    def and_yield(*args)
      (@yields ||= []) << args
      self
    end

    def times_of(n) = { once: 1, twice: 2 }.fetch(n, n)

    def exactly(n)
      n = times_of(n)
      @min = @max = n
      self
    end

    def at_least(n)
      @min = times_of(n)
      @max = Float::INFINITY
      self
    end

    def at_most(n)
      @min = 0
      @max = times_of(n)
      self
    end

    def any_number_of_times
      @min = 0
      @max = Float::INFINITY
      self
    end

    def times = self
    def once = exactly(1)
    def twice = exactly(2)
    def accepts?(args) = @args.nil? || @args == [:any_args] || (@args == [:no_args] ? args.empty? : @args == args)

    def call(args, block)
      @count += 1
      raise SpecExpectationNotMetError, "#{@name} called #{@count} times, at most #{@max}" if @count > @max
      raise @error if @error
      @yields&.each { |y| block.call(*y) }
      @returns[@count - 1] || @returns.last
    end

    def __verify
      raise SpecExpectationNotMetError, "expected #{@name} to be called #{@min} times, was #{@count}" if @count < @min
    end
  end

  # The calls expected on one object, and how to put it back.
  class Mock
    def self.for(object, name)
      found = Spec.mocks.find { |m| m.object.equal?(object) && m.name == name }
      return found if found

      Spec.mocks << (made = new(object, name))
      made
    end

    attr_reader :object, :name, :expected

    def initialize(object, name)
      @object = object
      @name = name
      @expected = []
      mock = self
      single = (class << object; self; end)
      @had = single.instance_methods(false).include?(name) && single.instance_method(name)
      single.__send__(:define_method, name) { |*args, &block| mock.call(args, block) }
      single.__send__(:public, name)
    end

    def call(args, block)
      found = @expected.reverse.find { |e| e.accepts?(args) }
      raise SpecExpectationNotMetError, "unexpected #{@name}(#{args.inspect})" unless found

      found.call(args, block)
    end

    def __verify = @expected.each(&:__verify)

    def __restore
      single = (class << @object; self; end)
      single.__send__(:remove_method, @name)
      single.__send__(:define_method, @name, @had) if @had
    rescue StandardError
      nil
    end
  end
end

class Object
  NO_MATCHER = Object.new

  def should(matcher = NO_MATCHER) = NO_MATCHER.equal?(matcher) ? Spec::Positive.new(self) : Spec::Positive.new(self).match(matcher)
  def should_not(matcher = NO_MATCHER) = NO_MATCHER.equal?(matcher) ? Spec::Negative.new(self) : Spec::Negative.new(self).match(matcher)

  def should_receive(name)
    Spec::Mock.for(self, name).expected << (made = Spec::Expectation.new(self, name, false))
    made
  end

  def should_not_receive(name)
    Spec::Mock.for(self, name).expected << (made = Spec::Expectation.new(self, name, true))
    made
  end

  def stub!(name) = should_receive(name).any_number_of_times
  def mock(name = "mock", **) = MockObject.new(name)
  def mock_int(value) = MockObject.new("int").tap { |m| m.should_receive(:to_int).any_number_of_times.and_return(value) }
  def mock_numeric(name, **) = NumericMockObject.new(name)
  def mock_to_path(path) = MockObject.new("path").tap { |m| m.should_receive(:to_path).and_return(path) }

  def describe(name = nil, options = nil, &block)
    outer = Spec.groups.last
    if options.is_a?(Hash) && options[:shared]
      Spec.shared[name] = block
      return
    end
    Spec.groups << (group = Spec::Group.new(name, outer))
    begin
      yield
    ensure
      Spec.groups.pop
    end
    outer ? outer.inside << group : group_run(group)
  end
  alias context describe

  def group_run(group)
    # Examples and inner groups are kept until the hooks of the whole group are known.
    list = group.instance_variable_get(:@list) || []
    env = Spec.env
    group.hooks[:before_all].each { |b| env.instance_exec(&b) }
    list.each { |name, block| Spec.run(group, name, block) }
    group.inside.each { |inner| group_run(inner) }
    group.hooks[:after_all].each { |b| env.instance_exec(&b) }
  end

  def it(name = nil, &block)
    group = Spec.groups.last
    group.instance_variable_set(:@list, []) unless group.instance_variable_get(:@list)
    group.instance_variable_get(:@list) << [name, block]
  end
  alias specify it

  def before(kind = :each, &block) = Spec.groups.last.hooks[:"before_#{kind}"] << block
  def after(kind = :each, &block) = Spec.groups.last.hooks[:"after_#{kind}"] << block

  def it_behaves_like(name, method = (same_method = true; nil), object = (same_object = true; nil))
    block = Spec.shared.fetch(name)
    outer = Spec.groups.last
    describe("(#{method})") do
      before(:each) do
        @method = method unless same_method
        @object = object unless same_object
      end
      block.call
      made = Spec.groups.last.hooks
      outer&.shared_hooks&.each { |kind, list| list.concat(made[kind].drop(kind == :before_each ? 1 : 0)) }
    end
  end
  alias it_should_behave_like it_behaves_like

  def equal(other) = Spec::Matcher.new("be #{other.inspect}") { |v| v.equal?(other) }
  def eql(other) = Spec::Matcher.new("eql #{other.inspect}") { |v| v.eql?(other) }
  def be_nil = Spec::Matcher.new("be nil") { |v| v.nil? }
  def be_true = Spec::Matcher.new("be true") { |v| v == true }
  def be_false = Spec::Matcher.new("be false") { |v| v == false }
  def be_empty = Spec::Matcher.new("be empty") { |v| v.empty? }
  def be_an_instance_of(type) = Spec::Matcher.new("be an instance of #{type}") { |v| v.instance_of?(type) }
  def be_kind_of(type) = Spec::Matcher.new("be a #{type}") { |v| v.is_a?(type) }
  def be_ancestor_of(type) = Spec::Matcher.new("be an ancestor of #{type}") { |v| type.ancestors.include?(v) }
  def be_close(other, by) = Spec::Matcher.new("be close to #{other}") { |v| (v - other).abs < by }
  def be_nan = Spec::Matcher.new("be NaN") { |v| v.is_a?(Float) && v.nan? }
  def be_positive_infinity = Spec::Matcher.new("be Infinity") { |v| v.infinite? == 1 }
  def be_negative_infinity = Spec::Matcher.new("be -Infinity") { |v| v.infinite? == -1 }
  def be_positive_zero = Spec::Matcher.new("be 0.0") { |v| v == 0.0 && 1.0 / v > 0 }
  def be_negative_zero = Spec::Matcher.new("be -0.0") { |v| v == 0.0 && 1.0 / v < 0 }
  def be_computed_by(name, *args) = Spec::Matcher.new("be computed by #{name}") { |v| v.all? { |row| *me, out = row; me.first.__send__(name, *me.drop(1), *args) == out } }
  def include(*items) = Spec::Matcher.new("include #{items.inspect}") { |v| items.all? { |i| v.include?(i) } }
  def include_any_of(*items) = Spec::Matcher.new("include any of #{items.inspect}") { |v| items.any? { |i| v.include?(i) } }
  def match_yaml(other) = eql(other)
  def have_method(name) = Spec::Matcher.new("have method #{name}") { |v| v.respond_to?(name) }
  def have_constant(name) = Spec::Matcher.new("have constant #{name}") { |v| v.constants.include?(name.to_sym) }
  def have_instance_method(name, all = true) = Spec::Matcher.new("have instance method #{name}") { |v| v.instance_methods(all).include?(name.to_sym) }
  def have_private_instance_method(name, all = true) = Spec::Matcher.new("have private method #{name}") { |v| v.private_instance_methods(all).include?(name.to_sym) }
  def have_public_instance_method(name, all = true) = Spec::Matcher.new("have public method #{name}") { |v| v.public_instance_methods(all).include?(name.to_sym) }
  def have_protected_instance_method(name, all = true) = Spec::Matcher.new("have protected method #{name}") { |v| v.protected_instance_methods(all).include?(name.to_sym) }
  def have_private_method(name) = Spec::Matcher.new("have private method #{name}") { |v| v.private_methods.include?(name.to_sym) }
  def have_singleton_method(name) = Spec::Matcher.new("have singleton method #{name}") { |v| v.singleton_methods.include?(name.to_sym) }
  def have_instance_variable(name) = Spec::Matcher.new("have #{name}") { |v| v.instance_variables.include?(name.to_sym) }
  def have_class_variable(name) = Spec::Matcher.new("have #{name}") { |v| v.class_variables.include?(name.to_sym) }
  def infinity_value = Float::INFINITY
  def nan_value = Float::NAN
  def bignum_value(plus = 0) = 0x8000_0000_0000_0000 + 0x8000_0000_0000_0000 + plus
  def fixnum_max = 2**62 - 1
  def fixnum_min = -(2**62)
  def min_long = -(2**63)
  def max_long = 2**63 - 1
  def eval_available? = RUBY_ENGINE == "ruby"

  # Which message a failed conversion gives varies in the C code before 4.1, and mspec does not look at it there.
  def raise_consistent_error(type, _text = nil, &block) = raise_error(type, &block)

  def raise_error(type = Exception, text = nil, cause: (any = true))
    made = Spec::Matcher.new("raise #{type}#{" #{text.inspect}" if text}") do |body|
      body.call
      made.note = "nothing raised"
      false
    rescue Exception => e
      made.note = "#{e.class}: #{e.message}"
      good = Class === type ? type === e : true
      good &&= text === e.message if text.is_a?(String) || (defined?(Regexp) && text.is_a?(Regexp))
      good &&= any || e.cause.equal?(cause)
      yield e if good && block_given?
      good
    end
  end


  def ruby_version_is(*wanted)
    range = wanted.first
    here = "3.3"
    low, high, open = range.is_a?(Range) ? [range.begin, range.end, range.exclude_end?] : [range, nil, false]
    ok = (low.nil? || low == "" || Spec.version(low) <= Spec.version(here)) &&
         (high.nil? || (open ? Spec.version(here) < Spec.version(high) : Spec.version(here) <= Spec.version(high)))
    return ok unless block_given?

    yield if ok
  end

  def ruby_bug(_id, range) = ruby_version_is(range) ? nil : yield
  # Without a block, the two platform guards answer whether they match.
  def platform_is(*names, **opts)
    match = (names.empty? || names.include?(:linux)) && (!opts[:c_long_size] || opts[:c_long_size] == 64) && (!opts[:pointer_size] || opts[:pointer_size] == 64)
    block_given? ? (yield if match) : match
  end

  # Features that not every system has. A spec file turns on those it finds.
  def with_feature(*names)
    yield if names.all? { |name| MSpec.feature_enabled?(name) }
  end

  def platform_is_not(*names)
    match = !names.include?(:linux)
    block_given? ? (yield if match) : match
  end

  def not_supported_on(*) = yield
  def guard(test) = test.call ? yield : nil
  def guard_not(test) = test.call ? nil : yield
  def as_superuser = nil
  def as_user = yield

  # Hours are ahead of UTC here, and behind it in TZ.
  def with_timezone(name, offset = nil, daylight_saving_zone = "")
    old = ENV["TZ"]
    ENV["TZ"] = "#{name}#{"#{-offset}:00:00" if offset}#{daylight_saving_zone}"
    yield
  ensure
    ENV["TZ"] = old
  end

  def suppress_warning
    old = $VERBOSE
    $VERBOSE = nil
    yield
  ensure
    $VERBOSE = old
  end

  def conflicts_with(*) = yield
  def kernel_version_is(*) = nil
  def little_endian = yield
  def big_endian = nil
  def suppress_keyword_warning = yield
end

module MSpec
  @features = []
  def self.enable_feature(name) = @features << name
  def self.feature_enabled?(name) = @features.include?(name)
end

# Files, programs and output, as mspec itself has them.
class Object
  private

  def tmp(name, uniquify = true)
    mkdir_p SPEC_TEMP_DIR unless Dir.exist? SPEC_TEMP_DIR
    if uniquify && !name.empty?
      slash = name.rindex("/")
      name.insert(slash ? slash + 1 : 0, "#{SPEC_TEMP_UNIQUIFIER.succ!}-")
    end
    File.join(SPEC_TEMP_DIR, name)
  end

  def cp(source, dest) = IO.copy_stream(source, dest)

  def mkdir_p(path)
    name, *parts = File.expand_path(path).split("/")
    parts.each do |part|
      name = File.join(name, part)
      raise ArgumentError, "path component of #{path} is a file" if File.file?(name)
      next if File.directory?(name)

      begin
        Dir.mkdir(name)
      rescue Errno::EEXIST
        raise unless File.directory?(name)
      end
    end
  end

  def rm_r(*paths)
    paths.each do |path|
      path = File.expand_path(path)
      raise ArgumentError, "#{path} is not prefixed by #{SPEC_TEMP_DIR}" unless path.start_with?(SPEC_TEMP_DIR)

      if File.symlink?(path) then File.unlink(path)
      elsif File.directory?(path)
        Dir.entries(path).each { |name| rm_r("#{path}/#{name}") unless name == "." || name == ".." }
        Dir.rmdir(path)
      elsif File.exist?(path) then File.delete(path)
      end
    end
  end

  def touch(name, mode = "w")
    mkdir_p(File.dirname(name))
    File.open(name, mode) { |f| yield f if block_given? }
  end

  def fixture(file, *args)
    path = File.dirname(file).delete_suffix("/shared")
    path = File.respond_to?(:realpath) ? File.realpath(path) : File.expand_path(path)
    File.join(path, path.end_with?("/fixtures") ? "" : "fixtures", args)
  end

  def new_fd(name, mode = "w:utf-8")
    mode = mode.fetch(:mode) { raise ArgumentError, "new_fd options Hash must include :mode" } if Hash === mode
    IO.sysopen(name, mode)
  end

  def new_io(name, mode = "w:utf-8") = Hash === mode ? File.new(name, **mode) : File.new(name, mode)

  def argf(argv)
    raise "Only 1 or 2 filenames are allowed for the argf helper: #{argv.inspect}" if argv.empty? || argv.length > 2
    raise "Cannot nest calls to the argf helper" if @argf

    @argf = ARGF.class.new(*argv)
    first = @argf.file
    begin
      yield
    ensure
      [first, @argf.file].each { |file| file.close if !file.closed? && file != STDIN }
      @argf = nil
    end
  end

  def argv(args)
    if args == :restore
      ARGV.replace(@__mspec_saved_argv__ || [])
    else
      @__mspec_saved_argv__ = ARGV.dup
      ARGV.replace(args)
      if block_given?
        begin
          yield
        ensure
          argv(:restore)
        end
      end
    end
  end

  def flunk(text = "This example is a failure") = raise(SpecExpectationNotMetError, "Failed: #{text}")
  def skip(reason = "no reason") = raise(SpecExpectationNotMetError, "skipped: #{reason}")

  def ruby_cmd(code, opts = {})
    raise "escape: true is no longer supported in ruby_cmd, use ruby_exe or a fixture" if opts[:escape]

    body = code && !File.exist?(code) ? "-e #{code.inspect}" : code
    [RUBY_EXE, opts[:options], body, opts[:args]].compact.join(" ")
  end

  def ruby_exe(code = :not_given, opts = {})
    raise "ruby_exe(..., dir: dir) is no longer supported, use Dir.chdir" if opts[:dir]
    return RUBY_EXE.split(" ") if code == :not_given

    env = (opts[:env] || {}).to_h { |key, value| [key.to_s, value] }
    saved = env.keys.select { |key| ENV.key?(key) }.to_h { |key| [key, ENV[key]] }
    env.each { |key, value| ENV[key] = value }
    if code && !File.exist?(code) && opts.delete(:escape) != false
      file = tmp("rubyexe.rb")
      File.open(file, "w") { |f| f.write(code) }
      code = file
    end
    wanted = opts.fetch(:exit_status, 0)
    begin
      command = ruby_cmd(code, opts)
      options = command.end_with?(" 2>&1") ? { err: [:child, :out] } : {}
      out = IO.popen(command.delete_suffix(" 2>&1"), **options, &:read)
      status = Process.last_status
      got = status.exited? ? status.exitstatus : :"SIG#{Signal.signame(status.termsig)}"
      if got != wanted
        raise SpecExpectationNotMetError, "Expected exit status is #{wanted.inspect} but actual is #{got.inspect} for command ruby_exe(#{command.inspect})\nOutput:\n#{out}"
      end
      out
    ensure
      saved.each { |key, value| ENV[key] = value }
      env.each_key { |key| ENV.delete(key) unless saved.key?(key) }
      File.delete(file) if file
    end
  end

  def complain(text = nil, options = {})
    text, options = nil, text if Hash === text
    Spec::Matcher.new("complain") do |body|
      old, verbose = $stderr, $VERBOSE
      $stderr = said = IOStub.new
      $VERBOSE = options.fetch(:verbose, false)
      begin
        body.call
      ensure
        $stderr, $VERBOSE = old, verbose
      end
      (text.nil? || (Regexp === text ? said =~ text : said == text)) && !said.to_s.empty?
    end
  end

  def output(out = nil, err = nil)
    Spec::Matcher.new("output") do |body|
      olds = [$stdout, $stderr]
      $stdout = said = IOStub.new
      $stderr = warned = IOStub.new
      begin
        body.call
      ensure
        $stdout, $stderr = olds
      end
      [[out, said], [err, warned]].all? { |want, got| want.nil? || (Regexp === want ? got =~ want : got == want) }
    end
  end

  def output_to_fd(what, to = STDOUT)
    Spec::Matcher.new("output to fd") do |body|
      old = to.dup
      path = tmp("mspec_output_to_#{$$}")
      File.open(path, "w+") do |file|
        to.reopen(file)
        begin
          body.call
        ensure
          to.reopen(old)
          old.close
        end
        file.rewind
        got = file.read
        Regexp === what ? !(got =~ what).nil? : got == what
      end
    ensure
      File.delete(path) if path
    end
  end

  def block_caller
    Spec::Matcher.new("block the caller") do |body|
      thread = Thread.new { body.call }
      loop do
        case thread.status
        when "sleep"
          thread.kill
          thread.join
          break true
        when false
          thread.join
          break false
        when nil then thread.value
        else Thread.pass
        end
      end
    end
  end
end

# Stands in for $stdout and $stderr, and compares as the text written to it.
class IOStub
  def initialize
    @buffer = []
    @output = "".dup
  end

  def write(*items) = self << items.join

  def <<(item)
    @buffer << item
    self
  end

  def print(*items) = write(items.join + $\.to_s)
  def printf(format, *args) = self << sprintf(format, *args)
  def puts(*items) = write(items.empty? ? "\n" : items.map { |item| item.to_s.chomp }.push(nil).join("\n"))

  def flush
    @output += @buffer.join
    @buffer.clear
    self
  end

  def to_s
    flush
    @output
  end
  alias to_str to_s

  def method_missing(name, ...) = to_s.__send__(name, ...)
  def ==(other) = to_s == other
  def =~(other) = to_s =~ other
  def inspect = to_s.inspect
end

SPEC_TEMP_DIR = "#{Dir.pwd}/rubyspec_temp/#{$$}"
SPEC_TEMP_UNIQUIFIER = "0".dup
CODE_LOADING_DIR = File.expand_path("fixtures/code", ENV.fetch("BOR_SPECS"))
RUBY_EXE = ENV.fetch("BOR_EXE") unless defined?(RUBY_EXE)

at_exit do
  if Dir.respond_to?(:delete) && File.respond_to?(:directory?)
    Dir.delete(SPEC_TEMP_DIR) if File.directory?(SPEC_TEMP_DIR)
  end
rescue SystemCallError
  $stderr.puts "The rubyspec temp directory is not empty."
end

def Spec.version(text) = text.split(".").map(&:to_i).then { |a, b| a * 1000 + b.to_i }

class MockObject
  def initialize(name) = @name = name
end

class NumericMockObject < Numeric
  def initialize(name) = @name = name
  def singleton_method_added(_name) = nil
end

module ScratchPad
  def self.clear = @record = nil
  def self.record(value) = @record = value
  def self.<<(value)
    @record << value
    self
  end
  def self.recorded = @record
  def self.inspect = "<ScratchPad #{@record.inspect}>"
end

TOLERANCE = 0.00003
TIME_TOLERANCE = 20.0

at_exit do
  bad = Spec.results.count { |_, e| e }
  puts "#{Spec.results.size - bad} passed, #{bad} failed"
end
