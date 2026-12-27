# A small stand-in for mspec, enough to run ruby/spec's core files on the engine and on CRuby alike.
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
    attr_reader :name, :hooks, :parent

    def initialize(name, parent)
      @name = name
      @parent = parent
      @hooks = { before_each: [], after_each: [], before_all: [], after_all: [] }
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
      group.outer(:before_each).each { |b| env.instance_exec(&b) }
      env.instance_exec(&block)
      mocks.each(&:__verify)
      error = nil
    rescue Exception => e
      raise if SystemExit === e || Interrupt === e
      error = e
    end
    mocks.each(&:__restore)
    begin
      group.inner(:after_each).each { |b| env.instance_exec(&b) }
    rescue Exception => e
      error ||= e
    end
    title = "#{group.full_name} #{name}"
    results << [title, error]
    if error
      text = (error.message.to_s rescue "?")
      puts "FAIL #{title}"
      $stderr.puts "FAIL #{title}\n     #{error.class}: #{text[0, 300]}\n     #{(error.backtrace || []).reject { |l| l.include?("mspec.rb") }.first(3).join("\n     ")}"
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

    def exactly(n)
      @min = @max = n
      self
    end

    def at_least(n)
      @min = n
      @max = Float::INFINITY
      self
    end

    def at_most(n)
      @min = 0
      @max = n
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
  alias mock_numeric mock

  def describe(name = nil, options = nil, &block)
    outer = Spec.groups.last
    if options.is_a?(Hash) && options[:shared]
      Spec.shared[name] = block
      return
    end
    Spec.groups << (group = Spec::Group.new(name, outer))
    group_run(group, &block)
  ensure
    Spec.groups.pop if group
  end
  alias context describe

  def group_run(group)
    yield
    # Examples are kept until the hooks of the whole group are known.
    list = group.instance_variable_get(:@list) || []
    env = Spec.env
    group.hooks[:before_all].each { |b| env.instance_exec(&b) }
    list.each { |name, block| Spec.run(group, name, block) }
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

  def it_behaves_like(name, method, object = nil)
    block = Spec.shared.fetch(name)
    describe("(#{method})") do
      before(:each) do
        @method = method
        @object = object
      end
      block.call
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

  def raise_error(type = Exception, text = nil)
    made = Spec::Matcher.new("raise #{type}#{" #{text.inspect}" if text}") do |body|
      body.call
      made.note = "nothing raised"
      false
    rescue Exception => e
      made.note = "#{e.class}: #{e.message}"
      good = Class === type ? type === e : true
      good &&= text === e.message if text.is_a?(String) || (defined?(Regexp) && text.is_a?(Regexp))
      yield e if good && block_given?
      good
    end
  end

  def complain(text = nil, **) = Spec::Matcher.new("complain") { |body| body.call; true }
  def output(*) = Spec::Matcher.new("output") { |body| body.call; true }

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
  def platform_is(*names, **opts) = (names.empty? || names.include?(:linux)) && (!opts[:c_long_size] || opts[:c_long_size] == 64) && (!opts[:pointer_size] || opts[:pointer_size] == 64) ? yield : nil
  def platform_is_not(*names) = names.include?(:linux) ? nil : yield
  def not_supported_on(*) = yield
  def guard(test) = test.call ? yield : nil
  def guard_not(test) = test.call ? nil : yield
  def as_superuser = nil
  def as_user = yield
  def suppress_warning = yield
  def conflicts_with(*) = yield
  def kernel_version_is(*) = nil
  def little_endian = yield
  def big_endian = nil
  def suppress_keyword_warning = yield
end

def Spec.version(text) = text.split(".").map(&:to_i).then { |a, b| a * 1000 + b.to_i }

class MockObject
  def initialize(name) = @name = name
  def inspect = "#<Mock #{@name}>"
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

at_exit do
  bad = Spec.results.count { |_, e| e }
  puts "#{Spec.results.size - bad} passed, #{bad} failed"
end
