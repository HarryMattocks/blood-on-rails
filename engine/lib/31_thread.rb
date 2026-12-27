class Thread
  class << self
    attr_reader :abort_on_exception, :report_on_exception

    def abort_on_exception=(on)
      @abort_on_exception = on ? true : false
    end

    def report_on_exception=(on)
      @report_on_exception = on ? true : false
    end

    def new(*args, **opts, &block)
      made = allocate
      made.__send__(:initialize, *args, **opts, &block)
      raise ThreadError, "uninitialized thread - check `#{self}#initialize'" unless made.__started?

      made
    end

    def start(*args, **opts, &block)
      raise ArgumentError, "tried to create Proc object without a block" unless block

      made = allocate
      made.__begin(args, opts, block)
      made
    end
    alias fork start

    def current = __current
    def main = @__main
    def exit = current.kill

    def kill(thread) = thread.kill

    def stop
      raise ThreadError, "stopping only thread\n\tnote: use sleep to stop forever" if Thread.list.size == 1

      __park(nil, false)
      nil
    end

    # The exception that raise(*args) would raise.
    def __exception(args, opts)
      return RuntimeError.new("unhandled exception") if args.empty? && opts.empty?

      type, message, trace = args
      opts = opts.dup
      cause = opts.delete(:cause) if opts.key?(:cause)
      made = if String === type then RuntimeError.new(type)
      elsif !type.respond_to?(:exception) then raise(TypeError, "exception class/object expected")
      elsif args.size > 1 then type.exception(message, **opts)
      else opts.empty? ? type.exception : type.exception(opts)
      end
      raise TypeError, "exception object expected" unless Exception === made

      made.set_backtrace(trace) if trace
      made.__set_cause(cause) if cause
      made
    end

    def handle_interrupt(mask)
      raise ArgumentError, "block is needed." unless block_given?

      mask = mask.to_hash
      mask.each_value do |timing|
        raise ArgumentError, "unknown mask signature" unless timing == :immediate || timing == :on_blocking || timing == :never
      end
      now = current
      masks = now.__masks
      masks.push(mask)
      begin
        now.__interrupts(false)
        yield
      ensure
        masks.pop
        now.__interrupts(false)
      end
    end

    def pending_interrupt?(error = nil) = current.pending_interrupt?(error)

    def each_caller_location(...)
      raise LocalJumpError, "no block given" unless block_given?

      caller_locations(2).each(...)
      nil
    end
  end
  @report_on_exception = true
  @abort_on_exception = false

  def initialize(*args, **opts, &block)
    raise ThreadError, "must be called with a block" unless block
    raise ThreadError, "already initialized thread" if @__id

    __begin(args, opts, block)
  end

  def __begin(args, opts, block)
    from = Thread.current
    @__where = block.source_location
    @__group = from.group
    @__masks = from.__masks.dup
    @__pending = []
    @__priority = from.priority
    @report_on_exception = Thread.report_on_exception
    @abort_on_exception = false
    @__storage = Fiber.current.__storage&.dup
    @__run = [args, opts, block]
    @__id = __spawn(method(:__main).to_proc)
  end

  def __become_main
    @__id = 0
    @__masks = []
    @__pending = []
    @__priority = 0
    @__is_main = true
    @__group = ThreadGroup::Default
    @report_on_exception = true
    @abort_on_exception = false
    Thread.instance_variable_set(:@__main, self)
    Thread.__name_main(self)
  end

  def __started? = !@__id.nil?
  def __id = @__id
  def __masks = @__masks
  def __first_fiber = @__first_fiber

  # What runs on the thread's own stack.
  def __main(_first)
    args, opts, block = @__run
    @__run = nil
    @__first_fiber = Fiber.current
    @__first_fiber.instance_variable_set(:@__storage, @__storage)
    __interrupts(false)
    @__value = block.call(*args, **opts)
  rescue SystemExit => e
    @__error = e
    Thread.main.raise(e) unless @__is_main
  rescue Exception => e
    @__error = e
    if @report_on_exception && !@__joined
      $stderr.write("#{inspect} terminated with exception (report_on_exception is true):\n#{e.full_message}")
    end
    Thread.main.raise(e) if @abort_on_exception || Thread.abort_on_exception || $DEBUG
  ensure
    @__done = true
    @__joiners&.each { |t| Thread.__wake(t.__id) if t.alive? }
    @__joiners = nil
  end

  def join(limit = nil)
    raise ThreadError, "Target thread must not be current thread" if equal?(Thread.current)
    raise ThreadError, "Target thread must not be main thread" if @__is_main

    seconds = case limit
    when nil then nil
    when Numeric then limit
    else raise TypeError, "timeout must be non-negative" unless limit.respond_to?(:to_f)
         limit.to_f
    end
    stop = seconds && Thread.__clock + (seconds * 1_000_000_000).to_i
    until @__done
      left = stop && stop - Thread.__clock
      return nil if left && left <= 0

      (@__joiners ||= []) << Thread.current
      begin
        Thread.__park(left, false)
      ensure
        @__joiners&.delete(Thread.current)
      end
    end
    Kernel.raise(@__error) if @__error

    self
  end

  def value
    join
    @__value
  end

  def alive? = !@__done
  def stop? = @__done || Thread.__state(@__id) != 0

  def status
    return @__error ? nil : false if @__done
    return "aborting" if @__killed
    return "run" if equal?(Thread.current)

    Thread.__state(@__id) == 0 ? "run" : "sleep"
  end

  def __status_name
    return "dead" if @__done
    return "aborting" if @__killed
    return "run" if equal?(Thread.current)

    %w[run sleep sleep_forever][Thread.__state(@__id)]
  end

  def raise(*args, **opts)
    return nil if @__done

    error = Thread.__exception(args, opts)
    if equal?(Thread.current)
      __interrupts(false)
      __raise(error)
    end
    @__pending << error
    Thread.__poke(@__id)
    nil
  end

  def kill
    return self if @__done

    Kernel.exit if @__is_main
    @__killed = true
    if equal?(Thread.current)
      Thread.__end
    else
      @__pending << nil
      Thread.__poke(@__id)
    end
    self
  end
  alias terminate kill
  alias exit kill

  def wakeup
    Kernel.raise ThreadError, "killed thread" if @__done

    Thread.__wake(@__id)
    self
  end

  def run
    wakeup
    Thread.pass
    self
  end

  # Raise what is waiting for this thread, unless a handle_interrupt puts it off.
  def __interrupts(blocking)
    Signal.__deliver if @__is_main
    i = 0
    while i < @__pending.size
      error = @__pending[i]
      if __allowed?(error, blocking)
        @__pending.delete_at(i)
        Thread.__poke(@__id) unless @__pending.empty?
        error.nil? ? Thread.__end : __raise(error)
      end
      i += 1
    end
  end

  def __allowed?(error, blocking)
    i = @__masks.size
    type = error.nil? ? Integer : error.class
    while (i -= 1) >= 0
      @__masks[i].each do |wanted, timing|
        next unless type <= wanted || (error.nil? && wanted == Object)

        return timing == :immediate || (timing == :on_blocking && blocking)
      end
    end
    true
  end

  def pending_interrupt?(type = nil)
    return !@__pending.empty? if type.nil?
    Kernel.raise TypeError, "class or module required for rescue clause" unless Module === type

    @__pending.any? { |e| type === e }
  end

  def __now_fiber = equal?(Thread.current) ? Fiber.current : (@__first_fiber || Fiber.allocate)
  def __key(name)
    return name if Symbol === name
    Kernel.raise TypeError, "#{name.inspect} is not a symbol nor a string" unless name.respond_to?(:to_str)

    name.to_str.to_sym
  end

  def [](name) = __now_fiber.__locals[__key(name)]

  def []=(name, value)
    Kernel.raise FrozenError.new("can't modify frozen thread locals", receiver: self) if frozen?

    value.nil? ? __now_fiber.__locals.delete(__key(name)) : __now_fiber.__locals[__key(name)] = value
    value
  end

  def key?(name) = __now_fiber.__locals.key?(__key(name))
  def keys = __now_fiber.__locals.keys

  def fetch(name, default = (none = true), &block)
    warn("block supersedes default value argument") if block && !none
    locals = __now_fiber.__locals
    key = __key(name)
    return locals[key] if locals.key?(key)
    return yield(name) if block
    return default unless none

    Kernel.raise KeyError.new("key not found: #{key.inspect}", receiver: self, key: key)
  end

  def thread_variable_get(name) = @__variables&.[](__key(name))
  def thread_variable?(name) = @__variables&.key?(__key(name)) || false
  def thread_variables = @__variables&.keys || []

  def thread_variable_set(name, value)
    Kernel.raise FrozenError.new("can't modify frozen thread locals", receiver: self) if frozen?

    @__variables ||= {}
    value.nil? ? @__variables.delete(__key(name)) : @__variables[__key(name)] = value
    value
  end

  attr_reader :name, :report_on_exception, :abort_on_exception

  def name=(text)
    unless text.nil?
      text = text.to_str
      Kernel.raise ArgumentError, "ASCII incompatible encoding (#{text.encoding})" unless text.encoding.ascii_compatible?
    end
    @name = text&.dup&.freeze
  end

  def report_on_exception=(on)
    @report_on_exception = on ? true : false
  end

  def abort_on_exception=(on)
    @abort_on_exception = on ? true : false
  end

  def priority = @__priority

  def priority=(value)
    @__priority = value.to_int.clamp(-3, 3)
    value
  end

  def group = @__done ? nil : @__group
  def __group=(group)
    @__group = group
  end

  def native_thread_id = @__done ? nil : Process.pid

  def backtrace(from = 0, count = (all = true; nil))
    @__done ? nil : Backtrace.__cut(Backtrace.__lines(Thread.__trace(@__id)), from, all ? nil : count)
  end

  def backtrace_locations(from = 0, count = (all = true; nil))
    @__done ? nil : Backtrace.__cut(Backtrace.__locations(Thread.__trace(@__id)), from, all ? nil : count)
  end

  def to_s
    text = Kernel.instance_method(:to_s).bind_call(self).delete_suffix(">")
    "#{text}#{"@#{@name}" if @name}#{" #{@__where.join(":")}" if @__where} #{__status_name}>"
  end
  alias inspect to_s

  def instance_variables = super - %i[@name @report_on_exception @abort_on_exception]

  class Backtrace
    # One line of a backtrace.
    class Location
      attr_reader :path, :lineno, :label

      def initialize(path, lineno, label, filed)
        @path = path
        @lineno = lineno
        @label = label
        @__filed = filed
      end

      def absolute_path
        return nil unless @__filed

        @__absolute ||= File.exist?(@path) ? File.realpath(@path) : File.expand_path(@path)
      end

      def base_label
        at = @label.start_with?("block ", "rescue in ", "ensure in ") ? @label.rindex(" in ") : nil
        at ? @label[at + 4, @label.size] : @label
      end

      def to_s = "#{@path}#{":#{@lineno}" if @lineno > 0}:in `#{@label}'"
      def inspect = to_s.inspect
      def instance_variables = []
    end
    Location.singleton_class.undef_method(:new, :allocate)
    singleton_class.undef_method(:new)

    class << self
      def __lines(raw) = __trace_lines(raw)

      def __locations(raw)
        out = []
        parts = __trace_places(raw)
        i = 0
        while i < parts.__size
          made = Location.__blank
          made.__send__(:initialize, parts.__at(i), parts.__at(i + 1), parts.__at(i + 2), parts.__at(i + 3))
          out << made
          i += 4
        end
        out
      end

      # The part `caller` and its relatives are asked for.
      def __cut(list, from, count)
        if Range === from
          first = from.begin.nil? ? 0 : from.begin.to_int
          raise ArgumentError, "negative level (#{first})" if first < 0 && from.end.nil? && false

          return list[from]
        end
        from = from.to_int
        raise ArgumentError, "negative level (#{from})" if from < 0
        return list[from, list.size] if count.nil?

        count = count.to_int
        raise ArgumentError, "negative size (#{count})" if count < 0

        list[from, count]
      end

      def limit = -1
    end
  end

  class Mutex
    def locked? = !@__owner.nil? && !Thread.__home(@__owner).nil?
    def owned? = @__owner == Thread.__me

    def try_lock
      return false if locked?

      @__owner = Thread.__me
      true
    end

    def lock
      me = Thread.__me
      Kernel.raise ThreadError, "deadlock; recursive locking" if @__owner == me

      while @__owner && (home = Thread.__home(@__owner))
        now = Thread.current
        if home.equal?(now) && !Thread.ignore_deadlock
          Kernel.raise ThreadError, "deadlock; lock already owned by another fiber belonging to the same thread"
        end

        (@__waiting ||= []) << now
        begin
          Thread.__park(nil, false)
        ensure
          @__waiting.delete(now)
        end
      end
      @__owner = me
      self
    end

    def unlock
      if @__owner != (me = Thread.__me)
        Kernel.raise ThreadError, locked? ? "Attempt to unlock a mutex which is locked by another thread/fiber" : "Attempt to unlock a mutex which is not locked"
      end

      @__owner = nil
      __wake_one
      self
    end

    def __wake_one
      while (waiting = @__waiting&.shift)
        return Thread.__wake(waiting.__id) if waiting.alive?
      end
    end

    def synchronize
      Kernel.raise ThreadError, "must be called with a block" unless block_given?

      lock
      begin
        yield
      ensure
        unlock if owned?
      end
    end

    def sleep(limit = nil)
      Kernel.raise ArgumentError, "time interval must not be negative" if limit && limit < 0

      started = Thread.__clock
      unlock
      woken = nil
      begin
        woken = Thread.__park(limit && (limit * 1_000_000_000).to_i, false)
      ensure
        lock
      end
      limit.nil? || woken ? ((Thread.__clock - started) / 1e9).round : nil
    end
  end

  class ConditionVariable
    def wait(mutex, limit = nil)
      now = Thread.current
      waiting = (@__waiting ||= [])
      waiting << now
      begin
        mutex.sleep(limit)
      ensure
        waiting.delete(now)
      end
      # Timed out if nothing woke it: Mutex#sleep says which.
      mutex
    end

    def signal
      while (waiting = @__waiting&.shift)
        next unless waiting.alive?

        Thread.__wake(waiting.__id)
        break
      end
      self
    end

    def broadcast
      waiting = @__waiting || []
      waiting.shift.then { |t| Thread.__wake(t.__id) if t.alive? } until waiting.empty?
      self
    end

    def marshal_dump = Kernel.raise(TypeError, "can't dump #{self.class}")
  end

  class Queue
    def initialize(items = (none = true; []))
      unless none
        Kernel.raise TypeError, "can't convert #{items.class} into Array" unless items.respond_to?(:to_a)

        items = items.to_a
        Kernel.raise TypeError, "can't convert #{items.class} into Array" unless Array === items
      end
      @__items = items.dup
      @__takers = []
    end

    def push(item)
      Kernel.raise ClosedQueueError, "queue closed" if @__closed

      @__items.push(item)
      __wake(@__takers)
      self
    end
    alias << push
    alias enq push

    def pop(non_block = false, timeout: nil)
      Kernel.raise ArgumentError, "can't set a timeout if non_block is enabled" if non_block && timeout

      stop = nil
      while @__items.empty?
        Kernel.raise ThreadError, "queue empty" if non_block
        return nil if @__closed

        left = nil
        if timeout
          stop ||= Thread.__clock + (Float(timeout) * 1_000_000_000).to_i
          left = stop - Thread.__clock
          return nil if left <= 0
        end
        __wait(@__takers, left)
      end
      @__items.shift
    end
    alias shift pop
    alias deq pop

    def __wait(list, left)
      now = Thread.current
      list << now
      begin
        Thread.__park(left, false)
      ensure
        list.delete(now)
      end
    end

    def __wake(list)
      while (waiting = list.shift)
        return Thread.__wake(waiting.__id) if waiting.alive?
      end
    end

    def close
      unless @__closed
        @__closed = true
        __wake(@__takers) until @__takers.empty?
      end
      self
    end

    def closed? = @__closed ? true : false
    def empty? = @__items.empty?
    def length = @__items.size
    alias size length

    def clear
      @__items.clear
      self
    end

    def num_waiting = @__takers.size
    def freeze = Kernel.raise(TypeError, "cannot freeze #{inspect}")
    def marshal_dump = Kernel.raise(TypeError, "can't dump #{self.class}")
  end

  class SizedQueue < Queue
    attr_reader :max

    def initialize(max)
      max = Integer(max)
      Kernel.raise ArgumentError, "queue size must be positive" unless max > 0

      super()
      @max = max
      @__givers = []
    end

    def max=(value)
      Kernel.raise ArgumentError, "queue size must be positive" unless value > 0

      room = value - @max
      @max = value
      room.times { __wake(@__givers) } if room > 0
      value
    end

    def push(item, non_block = false, timeout: nil)
      Kernel.raise ArgumentError, "can't set a timeout if non_block is enabled" if non_block && timeout

      stop = nil
      while true
        Kernel.raise ClosedQueueError, "queue closed" if @__closed
        break if @__items.size < @max
        Kernel.raise ThreadError, "queue full" if non_block

        left = nil
        if timeout
          stop ||= Thread.__clock + (Float(timeout) * 1_000_000_000).to_i
          left = stop - Thread.__clock
          return nil if left <= 0
        end
        __wait(@__givers, left)
      end
      super(item)
    end
    alias << push
    alias enq push

    def pop(...)
      item = super
      __wake(@__givers) if @__items.size < @max
      item
    end
    alias shift pop
    alias deq pop

    def close
      super
      __wake(@__givers) until @__givers.empty?
      self
    end

    def clear
      super
      __wake(@__givers) until @__givers.empty?
      self
    end

    def num_waiting = @__takers.size + @__givers.size
    def instance_variables = super - [:@max]
  end
end

Mutex = Thread::Mutex
Queue = Thread::Queue
SizedQueue = Thread::SizedQueue
ConditionVariable = Thread::ConditionVariable

class ThreadGroup
  def initialize = @__enclosed = false
  def list = Thread.list.select { |t| t.group.equal?(self) }
  def enclosed? = @__enclosed

  def enclose
    @__enclosed = true
    self
  end

  def add(thread)
    raise ThreadError, "can't move to the frozen thread group" if frozen?
    raise ThreadError, "can't move to the enclosed thread group" if @__enclosed
    return nil unless (from = thread.group)
    raise ThreadError, "can't move from the frozen thread group" if from.frozen?
    raise ThreadError, "can't move from the enclosed thread group" if from.enclosed?

    thread.__group = self
    self
  end

  Default = new
end

# A lock its owner may take again. In CRuby this is the monitor extension.
class Monitor
  def try_enter
    if @__owner == Thread.__me
      @__count += 1
      return true
    end
    return false unless (@__lock ||= Mutex.new).try_lock

    @__owner = Thread.__me
    @__count = 1
    true
  end
  alias try_mon_enter try_enter
  alias mon_try_enter try_enter

  def enter
    if @__owner == (me = Thread.__me)
      @__count += 1
    else
      (@__lock ||= Mutex.new).lock
      @__owner = me
      @__count = 1
    end
    nil
  end
  alias mon_enter enter

  def exit
    mon_check_owner
    if (@__count -= 1) == 0
      @__owner = nil
      @__lock.unlock
    end
    nil
  end
  alias mon_exit exit

  def synchronize
    enter
    begin
      yield
    ensure
      exit if mon_owned?
    end
  end
  alias mon_synchronize synchronize

  def mon_locked? = @__lock ? @__lock.locked? : false
  def mon_owned? = @__owner == Thread.__me && mon_locked?

  def mon_check_owner
    raise ThreadError, "current thread not owner" unless @__owner == Thread.__me

    nil
  end

  def new_cond = MonitorMixin::ConditionVariable.new(self)

  def wait_for_cond(condition, timeout)
    count = @__count
    @__owner = nil
    @__count = 0
    begin
      condition.wait(@__lock, timeout)
    ensure
      @__owner = Thread.__me
      @__count = count
    end
    true
  end
end

module MonitorMixin
  class ConditionVariable
    def initialize(monitor)
      @monitor = monitor
      @cond = Thread::ConditionVariable.new
    end

    def wait(timeout = nil)
      @monitor.mon_check_owner
      @monitor.wait_for_cond(@cond, timeout)
    end

    def wait_while
      wait while yield
    end

    def wait_until
      wait until yield
    end

    def signal
      @monitor.mon_check_owner
      @cond.signal
    end

    def broadcast
      @monitor.mon_check_owner
      @cond.broadcast
    end
  end

  def self.extend_object(object)
    super
    object.__send__(:mon_initialize)
  end

  def mon_try_enter = @mon_data.try_enter
  alias try_mon_enter mon_try_enter
  def mon_enter = @mon_data.enter
  def mon_exit = @mon_data.exit
  def mon_locked? = @mon_data.mon_locked?
  def mon_owned? = @mon_data.mon_owned?
  def mon_synchronize(&block) = @mon_data.synchronize(&block)
  alias synchronize mon_synchronize
  def new_cond = ::MonitorMixin::ConditionVariable.new(@mon_data)

  def initialize(...)
    super
    mon_initialize
  end

  def mon_initialize
    raise ThreadError, "already initialized" if defined?(@mon_data) && @mon_data_owner_object_id == object_id

    @mon_data = ::Monitor.new
    @mon_data_owner_object_id = object_id
  end
end

module Signal
  LIST = { "EXIT" => 0, "HUP" => 1, "INT" => 2, "QUIT" => 3, "ILL" => 4, "TRAP" => 5, "ABRT" => 6, "IOT" => 6, "BUS" => 7, "FPE" => 8,
           "KILL" => 9, "USR1" => 10, "SEGV" => 11, "USR2" => 12, "PIPE" => 13, "ALRM" => 14, "TERM" => 15, "STKFLT" => 16, "CHLD" => 17,
           "CLD" => 17, "CONT" => 18, "STOP" => 19, "TSTP" => 20, "TTIN" => 21, "TTOU" => 22, "URG" => 23, "XCPU" => 24, "XFSZ" => 25,
           "VTALRM" => 26, "PROF" => 27, "WINCH" => 28, "IO" => 29, "POLL" => 29, "PWR" => 30, "SYS" => 31 }.freeze
  private_constant :LIST
  @handlers = {}

  class << self
    def list = LIST.dup

    def signame(number)
      LIST.each { |name, n| return name.dup if n == number }
      nil
    end

    def __number(signal)
      if Integer === signal
        raise ArgumentError, "invalid signal number (#{signal})" if signal < 0 || signal > 64

        return signal
      end
      raise ArgumentError, "bad signal type #{signal.class}" unless Symbol === signal || signal.respond_to?(:to_str)

      name = Symbol === signal ? signal.name : signal.to_str
      LIST.fetch(name.delete_prefix("SIG")) { raise ArgumentError, "unsupported signal `SIG#{name.delete_prefix("SIG")}'" }
    end

    def trap(signal, command = (none = true), &block)
      number = __number(signal)
      raise ArgumentError, "can't trap reserved signal: SIG#{signame(number)}" if [4, 8, 9, 11, 19, 26].include?(number)
      raise ArgumentError, "tried to create Proc object without a block" if none && !block

      command = block if none
      how = case command
      when nil, "", "SIG_IGN", "IGNORE" then command.nil? ? (command = nil; 1) : (command = "IGNORE"; 1)
      when "DEFAULT", "SIG_DFL", "SYSTEM_DEFAULT"
        [2, 1, 15, 14, 10, 12].include?(number) && command != "SYSTEM_DEFAULT" ? (command = "DEFAULT"; 2) : 0
      when "EXIT" then 2
      else 2
      end
      old = @handlers.fetch(number, number == 0 ? nil : "DEFAULT")
      @handlers[number] = command
      __set(number, how) unless number == 0
      old
    end

    # Run the handlers of the signals that have come in. Only the main thread does.
    def __deliver
      bits = __take
      return if bits == 0

      1.upto(62) do |number|
        next if bits[number] == 0

        case (handler = @handlers.fetch(number, "DEFAULT"))
        when "DEFAULT"
          Kernel.__send__(:__raise, number == 2 ? Interrupt.new("") : SignalException.new("SIG#{signame(number)}"))
        when "EXIT" then Kernel.exit
        when nil, "IGNORE" then nil
        else handler.call(number)
        end
      end
    end

    def __at_exit = @handlers[0].respond_to?(:call) ? @handlers[0].call(0) : nil
  end
end

module Kernel
  def sleep(limit = (forever = true))
    started = Thread.__clock
    if forever || limit.nil?
      raise TypeError, "can't convert NilClass into time interval" unless forever

      Thread.__park(nil, true)
    else
      raise TypeError, "can't convert #{limit.class} into time interval" unless Numeric === limit || limit.respond_to?(:divmod)
      raise ArgumentError, "time interval must not be negative" if limit < 0

      ns = (limit * 1_000_000_000).to_i
      ns.zero? ? Thread.pass : Thread.__park(ns, true)
    end
    ((Thread.__clock - started) / 1e9).round
  end

  def trap(...) = Signal.trap(...)
  private :sleep, :trap
end
