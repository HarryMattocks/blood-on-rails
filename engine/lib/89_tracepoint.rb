# TracePoint after vm_trace.c and trace_point.rb. src/tracepoint.blood finds the events.
class TracePoint
  EVENTS__ = { line: 1, class: 2, end: 4, call: 8, return: 16, c_call: 32, c_return: 64, raise: 128, b_call: 256, b_return: 512,
               thread_begin: 1024, thread_end: 2048, fiber_switch: 4096, script_compiled: 8192, rescue: 131_072 }.freeze
  NAMES__ = EVENTS__.invert.freeze
  EVERY__ = EVENTS__.values.sum
  # Those that happen in code, and with them the kinds of code (method, block and class bodies) that have them.
  AIMED__ = { call: [1], return: [1], b_call: [2], b_return: [2], class: [3], end: [3] }.freeze
  @__active = []

  class << self
    # A singleton class shows as what it is the class of, as the old hooks have it.
    def __plain_class(owner) = Class === owner && owner.singleton_class? ? owner.attached_object : owner

    def new(*events, &block)
      wanted = events.empty? ? EVERY__ : events.inject(0) { |all, event| all | __flag(event) }
      raise ArgumentError, "must be called with a block" unless block

      made = __blank
      made.__set_up(wanted, block)
      made
    end

    def trace(*events, &block)
      made = __new(*events, &block)
      made.enable
      made
    end

    def stat = {}

    def allow_reentry
      raise ArgumentError, "no block given" unless block_given?
      raise RuntimeError, "No need to allow reentrance." unless __reenter(true)

      begin
        yield
      ensure
        __reenter(false)
      end
    end

    def __active = @__active
    def __compiled(script, code) = __event(8192, nil, [script&.dup, RubyVM::InstructionSequence.__at(code)])

    def __flag(event)
      event = event.to_sym if !(Symbol === event) && event.respond_to?(:to_sym)
      raise TypeError, "wrong argument type #{event.class} (expected symbol)" unless Symbol === event
      return 8 | 256 | 32 if event == :a_call
      return 16 | 512 | 64 if event == :a_return

      EVENTS__.fetch(event) { raise ArgumentError, "unknown event: #{event}" }
    end
  end

  def __set_up(events, block)
    @__events = events
    @__block = block
  end

  def enable(target: nil, target_line: nil, target_thread: :default)
    was = @__on ? true : false
    target_thread = block_given? && target.nil? && target_line.nil? ? Thread.current : nil if target_thread == :default
    raise ArgumentError, "can not override target_thread filter" if target_thread && @__thread

    @__thread = target_thread
    if target.nil?
      raise ArgumentError, "only target_line is specified" unless target_line.nil?
      raise ArgumentError, "can't nest-enable a targeting TracePoint" if @__aimed

      __turn_on unless was
    else
      __aim(target, target_line)
    end
    return was unless block_given?

    begin
      yield
    ensure
      was ? __turn_on : __turn_off
    end
  end

  def disable
    was = @__on ? true : false
    unless block_given?
      __turn_off
      return was
    end
    raise ArgumentError, "can't disable a targeting TracePoint in a block" if @__aimed

    __turn_off
    begin
      yield
    ensure
      was ? __turn_on : __turn_off
    end
  end

  def enabled? = @__on ? true : false

  def __turn_on
    return if @__on

    @__on = true
    TracePoint.__active << self
    TracePoint.__add(self, @__events, @__thread, nil, nil, nil)
  end

  def __turn_off
    @__thread = nil
    return unless @__on

    @__on = @__aimed = false
    TracePoint.__active.delete_if { |tp| tp.equal?(self) }
    TracePoint.__remove(self)
  end

  def __aim(target, line)
    raise ArgumentError, "can't nest-enable a targeting TracePoint" if @__on

    unless line.nil?
      raise ArgumentError, "target_line is specified, but line event is not specified" if @__events & 1 == 0

      line = Integer.__int32(line)
    end
    codes = TracePoint.__codes(target, line) or raise ArgumentError, "specified target is not supported"
    kinds = codes.map { |code| code[1] }
    # A method made of a block has the events of both.
    kinds << 1 if Method === target || UnboundMethod === target
    can = [[1, 2], [131_072, 3], [32 | 64, 4]].any? { |events, at| @__events & events != 0 && codes.any? { |code| code[at] } } || AIMED__.any? { |event, at| @__events & EVENTS__[event] != 0 && kinds.intersect?(at) }
    can = codes.any? { |code| code[2] } if line
    raise ArgumentError, "can not enable any hooks" unless can

    @__on = @__aimed = true
    TracePoint.__active << self
    TracePoint.__add(self, @__events, @__thread, codes.map(&:first), line, target)
  end

  # An event: [event, path, line, method, called as, class, self, value, frame].
  def __hit(args)
    was = @__now
    @__now = args
    @__block.call(self)
  ensure
    @__now = was
  end

  def event = NAMES__[__now[0]]
  def path = __now[1]
  def lineno = __now[2]
  def method_id = __now[3]
  def callee_id = __now[4]
  def defined_class = __now[5]
  def self = __now[6]

  def binding
    return nil if __now[0] & (32 | 64) != 0

    TracePoint.__binding(__now[8])
  end

  def return_value
    raise RuntimeError, "not supported by this event" if __now[0] & (16 | 64 | 512) == 0

    __now[7]
  end

  def raised_exception
    raise RuntimeError, "not supported by this event" if __now[0] & (128 | 131_072) == 0

    __now[7]
  end

  def eval_script
    raise RuntimeError, "not supported by this event" if __now[0] != 8192

    __now[7][0]
  end

  def instruction_sequence
    raise RuntimeError, "not supported by this event" if __now[0] != 8192

    __now[7][1]
  end

  def parameters
    case __now[0]
    when 8, 16, 256, 512 then TracePoint.__frame_parameters(__now[8])
    when 32, 64
      found = begin
        __now[5].instance_method(__now[4])
      rescue NameError
        __now[5].instance_method(__now[3])
      end
      found.arity.negative? ? [[:rest]] : [[:req]] * found.arity
    when 1024, 2048, 4096 then nil
    else raise RuntimeError, "not supported by this event"
    end
  end

  def inspect
    return "#<TracePoint:#{@__on ? "enabled" : "disabled"}>" unless @__now

    case event
    when :line
      method_id ? "#<TracePoint:line #{path}:#{lineno} in `#{method_id}'>" : "#<TracePoint:line #{path}:#{lineno}>"
    when :call, :c_call, :return, :c_return then "#<TracePoint:#{event} `#{method_id}' #{path}:#{lineno}>"
    when :thread_begin, :thread_end then "#<TracePoint:#{event} #{self.self.inspect}>"
    else "#<TracePoint:#{event} #{path}:#{lineno}>"
    end
  end

  private

  def __now = @__now || raise(RuntimeError, "access from outside")
end

module Kernel
  # The hook of set_trace_func: a TracePoint that calls a proc the old way.
  def set_trace_func(function)
    old = RubyVM::FrozenCore.__trace_func
    RubyVM::FrozenCore.__trace_func = nil
    old&.disable
    return nil if function.nil?
    raise TypeError, "trace_func needs to be Proc" unless Proc === function

    trace = TracePoint.__new(:line, :class, :end, :call, :return, :c_call, :c_return, :raise) do |tp|
      function.call(tp.event.name.tr("_", "-"), tp.path, tp.lineno, tp.method_id, tp.binding, TracePoint.__plain_class(tp.defined_class))
    end
    RubyVM::FrozenCore.__trace_func = trace
    trace.enable
    TracePoint.__inside(nil)
    function
  end

  def trace_var(name, command = (none = true; nil), &block)
    command = block if none
    raise ArgumentError, "tried to create Proc object without a block" if none && block.nil?
    return untrace_var(name) if command.nil?

    (RubyVM::FrozenCore.__watched[__watch(name)] ||= []).unshift(command)
    nil
  end

  def untrace_var(name, command = nil)
    name = String.__given(name).to_sym unless Symbol === name
    raise NameError.__new("undefined global variable #{name}", name) unless global_variables.include?(name) || RubyVM::FrozenCore.__watched.key?(name)

    list = RubyVM::FrozenCore.__watched[name] || []
    if command.nil?
      gone = list.dup
      list.clear
    else
      gone = list.delete(command) && [command]
    end
    __unwatch(name) if list.empty?
    gone
  end
  private :set_trace_func, :trace_var, :untrace_var
end

class Thread
  # Only of this thread.
  def set_trace_func(function)
    @__trace_funcs&.each(&:disable)
    @__trace_funcs = nil
    return nil if function.nil?
    raise TypeError, "trace_func needs to be Proc" unless Proc === function

    __add_trace_func(function)
  end

  def add_trace_func(function)
    raise TypeError, "trace_func needs to be Proc" unless Proc === function

    __add_trace_func(function)
  end

  def __add_trace_func(function)
    trace = TracePoint.__new(:line, :class, :end, :call, :return, :c_call, :c_return, :raise) do |tp|
      function.call(tp.event.name.tr("_", "-"), tp.path, tp.lineno, tp.method_id, tp.binding, TracePoint.__plain_class(tp.defined_class))
    end
    (@__trace_funcs ||= []) << trace
    trace.enable(target_thread: self)
    TracePoint.__inside(self)
    function
  end
end

class << RubyVM::FrozenCore
  attr_accessor :__trace_func

  # Global variable => what trace_var was given for it, newest first.
  def __watched = @watched ||= {}

  def __changed(name, value)
    return if @changing

    @changing = true
    begin
      __watched[name]&.dup&.each { |command| String === command ? TOPLEVEL_BINDING.eval(command) : command.call(value) }
    ensure
      @changing = false
    end
  end
end
