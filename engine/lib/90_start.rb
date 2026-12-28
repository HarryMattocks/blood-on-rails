module Kernel
  class << self
    %i[Array Complex Float Hash Integer Rational String __callee__ __dir__ __method__ ` abort at_exit autoload autoload? binding
       block_given? iterator? caller caller_locations catch eval exec exit exit! fail fork format gets global_variables lambda load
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
  define_method(:"core#raise") { |*error| ::Kernel.raise(*error) }
  define_method(:"core#frozen_at") do |text, path, line|
    text.instance_variable_set(:@__created, ", created at #{path}:#{line}")
    text.freeze
  end
end

[Encoding, Thread, Thread::Backtrace::Location, TracePoint, Enumerator::ArithmeticSequence, RubyVM::InstructionSequence,
 RubyVM::AbstractSyntaxTree::Node].each(&:__sealed)
Refinement.singleton_class.undef_method(:allocate)

STDIN, STDOUT, STDERR = IO.__standard
$stdin = STDIN
$stdout = STDOUT
$stderr = STDERR
$VERBOSE = false
$, = nil
$; = nil
$\ = nil
$/ = "\n"
Thread.__blank.__become_main
alias $PROGRAM_NAME $0
$DEBUG = false
alias $-d $DEBUG
alias $-v $VERBOSE
alias $-w $VERBOSE
RUBY_VERSION = "3.3.14".freeze
RUBY_ENGINE = "ruby".freeze
RUBY_PLATFORM = "x86_64-linux".freeze
RUBY_PATCHLEVEL = 208
RUBY_RELEASE_DATE = "2026-11-19".freeze
RUBY_REVISION = "f4c37f481b434fd34a132bdb91992bfde162aef8".freeze
RUBY_COPYRIGHT = "ruby - Copyright (C) 1993-2026 Yukihiro Matsumoto".freeze
RUBY_ENGINE_VERSION = RUBY_VERSION
RUBY_DESCRIPTION = "ruby #{RUBY_VERSION} (#{RUBY_RELEASE_DATE} revision #{RUBY_REVISION[0, 10]}) +BOR3 [#{RUBY_PLATFORM}]".freeze

class << self
  def to_s = "main"
  def inspect = "main"

  private

  def public(*names) = names.empty? ? Module.__file_visibility(0) : RubyVM::FrozenCore.__main_class(:public).__send__(:public, *names)
  def private(*names) = names.empty? ? Module.__file_visibility(1) : RubyVM::FrozenCore.__main_class(:private).__send__(:private, *names)
  def include(*modules) = RubyVM::FrozenCore.__main_class(:include).include(*modules)
  def define_method(...) = RubyVM::FrozenCore.__main_class(:define_method).define_method(...)
  def ruby2_keywords(*names) = RubyVM::FrozenCore.__main_class(:ruby2_keywords).__send__(:ruby2_keywords, *names)

  def using(mod, &block)
    raise RuntimeError, "main.using is permitted only at toplevel" unless Module.__use_place(self) == 0

    Module.__check_refining(mod)
    __rb_warn("main.using doesn't call the given block#{", maybe for Module.new" unless mod.name}.") if block
    Module.__use(mod)
    self
  end
end
