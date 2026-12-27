module Kernel
  class << self
    %i[Array Complex Float Hash Integer Rational String __callee__ __dir__ __method__ ` abort at_exit autoload autoload? binding
       block_given? caller caller_locations catch eval exec exit exit! fail fork format gets global_variables lambda load
       local_variables loop open p print printf proc putc puts raise rand readline readlines require require_relative select
       set_trace_func sleep spawn sprintf srand syscall system test throw trace_var trap untrace_var warn].each do |name|
      define_method(name, Kernel.instance_method(name)) if Kernel.private_method_defined?(name)
    end
  end
end

[NilClass, TrueClass, FalseClass, Integer, Float, Symbol].each do |c|
  c.singleton_class.undef_method(:new)
end

class RubyVM::FrozenCore
  define_method(:"core#raise") { |type, message| ::Kernel.raise(type, message) }
end

STDIN, STDOUT, STDERR = IO.__standard
$stdin = STDIN
$stdout = STDOUT
$stderr = STDERR
$VERBOSE = false
$, = nil
$/ = "\n"
$LOAD_PATH = []
$LOADED_FEATURES = []
$__built_in = %w[enumerator thread thread.rb fiber rational complex set monitor continuation io/wait io/nonblock fcntl]
Thread.allocate.__become_main
$PROGRAM_NAME = nil
RUBY_VERSION = "3.3.14"
RUBY_ENGINE = "ruby"
RUBY_PLATFORM = "x86_64-linux"
RUBY_PATCHLEVEL = 208
RUBY_RELEASE_DATE = "2026-11-19"
RUBY_REVISION = "f4c37f481b434fd34a132bdb91992bfde162aef8"
RUBY_COPYRIGHT = "ruby - Copyright (C) 1993-2026 Yukihiro Matsumoto"
RUBY_ENGINE_VERSION = RUBY_VERSION
RUBY_DESCRIPTION = "ruby #{RUBY_VERSION} (#{RUBY_RELEASE_DATE} revision #{RUBY_REVISION[0, 10]}) [#{RUBY_PLATFORM}]"
ARGV = []

class Object
  private

  def __find_feature(path)
    names = path.end_with?(".rb") ? [path] : ["#{path}.rb"]
    names.each do |name|
      yield name if name.start_with?("/")
      $LOAD_PATH.each { |dir| yield "#{dir}/#{name}" }
    end
  end

  # Runs the program and reports as the ruby command does. Returns the exit status.
  def __start(path)
    status = 0
    begin
      __load(path, true).nil? and raise LoadError.new("cannot load such file -- #{path}", path: path)
    rescue SystemExit => e
      status = e.status
    rescue Exception => e
      $stderr.puts(e.full_message)
      status = 1
    end
    Signal.__at_exit
    while (block = ($__at_exit || []).pop)
      begin
        block.call
      rescue SystemExit => e
        status = e.status
      rescue Exception => e
        $stderr.puts(e.full_message)
        status = 1
      end
    end
    (Thread.list - [Thread.current]).each(&:kill).each { |t| t.join rescue nil }
    ObjectSpace.__finalize(ObjectSpace.__finals)
    status
  end
end

class << self
  def to_s = "main"
  def inspect = "main"

  private

  def public(*names) = Object.__send__(:public, *names)
  def private(*names) = Object.__send__(:private, *names)
  def include(*modules) = Object.include(*modules)
  def define_method(...) = Object.define_method(...)

  def using(mod, &block)
    raise RuntimeError, "main.using is permitted only at toplevel" unless Module.__use_place(self) == 0

    Module.__check_refining(mod)
    __rb_warn("main.using doesn't call the given block#{", maybe for Module.new" unless mod.name}.") if block
    Module.__use(mod)
    self
  end
end
