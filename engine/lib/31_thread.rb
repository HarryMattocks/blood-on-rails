class Thread
  class << self
    # Asked of a subclass, these mean the same.
    def abort_on_exception = $__threads_abort
    def report_on_exception = $__threads_report

    def abort_on_exception=(on)
      $__threads_abort = on ? true : false
    end

    def report_on_exception=(on)
      $__threads_report = on ? true : false
    end

    def new(*args, **opts, &block)
      made = __blank
      made.__send__(:initialize, *args, **opts, &block)
      raise ThreadError, "uninitialized thread - check `#{self}#initialize'" unless made.__started?

      made
    end

    def start(*args, **opts, &block)
      raise ArgumentError, "tried to create Proc object without a block" unless block

      made = __blank
      made.__begin(args, opts, block)
      made
    end
    alias fork start

    def current = __current
    def main = $__main_thread
    def exit = current.kill

    def kill(thread)
      raise TypeError, "wrong argument type #{Errno.__type(thread)} (expected VM/thread)" unless Thread === thread

      thread.kill
    end

    def stop
      raise ThreadError, "stopping only thread\n\tnote: use sleep to stop forever" if Thread.list.size == 1

      nil until __park(nil, false)
      nil
    end

    # What the threads were doing when none of them could go on.
    def __deadlock
      threads = list
      at = ->(x) { "0x%016x" % (x.object_id << 3) }
      text = "No live threads left. Deadlock?\n#{threads.size} threads, #{threads.size} sleeps current:#{at.(current)} main thread:#{at.(main)}\n"
      threads.each do |t|
        text << "* #{t.inspect.sub(/ \w+>\z/, " sleep_forever>")}\n   rb_thread_t:#{at.(t)} native:#{at.(t)} int:0"
        t.__joiners.each { |fiber| text << "\n    depended by: tb_thread_id:#{at.(fiber.__thread)}" }
        text << "\n   \n"
      end
      text
    end

    # The exception that raise(*args) would raise.
    def __exception(args, opts)
      return RuntimeError.new("") if args.empty? && opts.empty?

      args.push(opts) unless opts.empty?
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0..3)" if args.size > 3

      type, message, trace = args
      if args.size == 1 && String === type then made = RuntimeError.new(type)
      else
        raise TypeError, "exception class/object expected" unless type.respond_to?(:exception, true)

        made = args.size > 1 ? type.__send__(:exception, message) : type.__send__(:exception)
      end
      raise TypeError, "exception object expected" unless Exception === made

      made.set_backtrace(trace) if args.size > 2
      made.__set_cause($!) unless made.__has_cause?
      made
    end

    def handle_interrupt(mask)
      raise ArgumentError, "block is needed." unless block_given?

      mask = Hash.__given(mask)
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

      # An enumerator over this is a caller too.
      if (by = Thread.__called_by) then Thread::Backtrace.__locations([by, *__trace]).each(...)
      else caller_locations(1)&.each(...)
      end
      nil
    end
  end
  $__threads_report = true
  $__threads_abort = false

  def initialize(*args, **opts, &block)
    Kernel.raise ThreadError, "must be called with a block" unless block
    Kernel.raise ThreadError, "already initialized thread#{" - #{@__where.join(":")}" if @__where}" if @__id

    __begin(args, opts, block)
  end

  def __begin(args, opts, block)
    from = Thread.current
    Kernel.raise ThreadError, "can't start a new thread (frozen ThreadGroup)" if from.group.frozen?

    @__where = block.source_location
    @__group = from.group
    @__ractor = from.__ractor
    @__masks = from.__masks.dup
    @__pending = []
    @__priority = from.priority
    @report_on_exception = Thread.report_on_exception
    @abort_on_exception = false
    @__storage = Fiber.current.__storage&.dup
    @__run = [args, opts, block]
    @__id = __spawn(method(:__main).to_proc)
    Thread.__turns(@__id, @__priority) if @__priority != 0
  end

  # What the main thread is from when the others are ended.
  def __over
    @__over = true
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
    $__main_thread = self
    Thread.__name_main(self)
    @__first_fiber = Fiber.current
  end

  def __started? = !@__id.nil?
  def __ending? = @__killed
  def __ended? = @__done
  attr_accessor :__ends_on
  def __id = @__id
  def __masks = @__masks
  def __joiners = @__joiners || []
  def __first_fiber = @__first_fiber
  def __scheduler = @__scheduler

  # A mutex this thread holds has others waiting for it, who go on if the thread ends with it.
  def __keeps(mutex) = (@__mutexes ||= {}.compare_by_identity)[mutex] = true

  # A scheduler that is replaced runs what it still has to the end first.
  def __schedule_with(scheduler)
    if (old = @__scheduler)
      begin
        if old.respond_to?(:scheduler_close, true) then old.__send__(:scheduler_close)
        elsif old.respond_to?(:close, true) then old.__send__(:close)
        end
      ensure
        @__scheduler = nil
      end
    end
    @__scheduler = scheduler
  end

  class << self
    # Wait as one of `list` until __wake_one is called on it, or for `left` nanoseconds. A fiber under a scheduler
    # waits there, so that its thread's other fibers go on.
    # The scheduler is told `name` when the wait is over.
    def __wait(list, blocker, left, name = blocker, quiet = false)
      now = Fiber.current
      now.__blocker = name
      list << now
      begin
        if (scheduler = Fiber.current_scheduler)
          scheduler.block(blocker, left && left / 1e9)
        else
          quiet ? __park_quietly : __park(left, false)
        end
      ensure
        list.__drop(now)
      end
    end

    def __wake_one(list)
      while (waiting = list.shift)
        thread = waiting.__thread
        next if thread.__ended?

        if (scheduler = thread.__scheduler) && !waiting.blocking?
          scheduler.unblock(waiting.__blocker, waiting)
        else
          __wake(thread.__id)
        end
        return true
      end
      false
    end

    # A time as `rb_num2dbl` reads it: anything with `to_f` will do.
    def __seconds(limit)
      return if limit.nil?

      unless Numeric === limit
        raise TypeError, "no implicit conversion to float from string" if String === limit
        raise TypeError, "can't convert #{Numeric.__name(limit)} into Float" unless __answers?(limit, :to_f)

        limit = limit.__send__(:to_f)
      end
      (Float.__given(limit) * 1_000_000_000).clamp(-1.0, 9.2e18).to_i
    end
  end

  # What runs on the thread's own stack.
  def __main(_first)
    args, opts, block = @__run
    @__run = nil
    early = @__first_fiber
    @__first_fiber = Fiber.current
    @__first_fiber.instance_variable_set(:@__locals, early.__locals) if early
    @__first_fiber.instance_variable_set(:@__storage, @__storage)
    Thread.__apart if @__ractor
    begin
      __interrupts(false)
      TracePoint.__event(1024, self, nil)
      made = block.call(*args, **opts)
      __end_child(nil) if @__is_main
    rescue Exception => e
      # A fork in here made this the main thread of a child.
      @__is_main ? __end_child(e) : __raise(e)
    ensure
      __schedule_with(nil) if @__scheduler
    end
    @__value = made
  rescue SystemExit => e
    @__ending = true
    @__error = e
    Thread.main.raise(e)
  rescue Exception => e
    @__ending = true
    @__error = e
    $stderr.write("#{inspect} terminated with exception (report_on_exception is true):\n#{e.full_message}") if @report_on_exception
    Thread.main.raise(e) if @abort_on_exception || Thread.abort_on_exception || $DEBUG
  ensure
    TracePoint.__event(2048, self, nil)
    @__trace_funcs&.each(&:disable)
    @__done = true
    Thread.__wake_one(@__joiners) until @__joiners.nil? || @__joiners.empty?
    @__mutexes&.each_key { |m| m.__let_go(self) }
  end

  def join(limit = nil)
    left = Thread.__seconds(limit)
    Kernel.raise ThreadError, "Target thread must not be current thread" if equal?(Thread.current)
    Kernel.raise ThreadError, "Target thread must not be main thread" if @__is_main

    stop = left && Thread.__clock + left
    until @__done
      return nil if left && left <= 0

      Thread.__wait(@__joiners ||= [], self, left, Thread.current)
      left = stop - Thread.__clock if stop
    end
    Kernel.raise(@__error) if @__error

    self
  end

  def value
    join
    @__value
  end

  def alive? = !@__done && !@__over
  def stop? = @__done || Thread.__state(@__id) != 0

  def status
    return @__error ? nil : false if @__done || @__over
    return "sleep" if !equal?(Thread.current) && Thread.__state(@__id) != 0

    @__killed ? "aborting" : "run"
  end

  def __status_name
    return "dead" if @__done
    state = equal?(Thread.current) ? 0 : Thread.__state(@__id)
    return %w[sleep sleep_forever][state - 1] if state != 0

    @__killed ? "aborting" : "run"
  end

  def raise(*args, **opts)
    Kernel.raise ThreadError, "uninitialized thread" unless @__pending
    return nil if @__done

    @__pending << Thread.__exception(args, opts)
    # For the running thread this is Kernel#raise, unless a handle_interrupt puts it off.
    equal?(Thread.current) ? Thread.__look(__interrupts(false)) : Thread.__poke(@__id)
    nil
  end

  def kill
    return self if @__done || @__id.nil?

    Kernel.exit if @__is_main
    @__killed = true
    if equal?(Thread.current)
      __die
    else
      @__pending << nil
      Thread.__poke(@__id)
    end
    self
  end
  # Running finalizers, with signals to wait until they are done.
  attr_accessor :__busy

  # What else was to be raised here is forgotten.
  def __die
    @__pending.clear
    Thread.__end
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
    Signal.__deliver if @__is_main && !$__trapping && !__busy
    return if @__ending

    # The first ones were looked at before, and nothing changed for them: not to go over a long list each time.
    @__refused = 0 unless @__refused && @__refused_in.equal?(@__masks.__last)
    i = blocking ? 0 : @__refused
    while i < @__pending.size
      error = @__pending[i]
      if __allowed?(error, blocking)
        @__pending.delete_at(i)
        @__refused -= 1 if i < @__refused
        __die if error.nil?
        Thread.__poke(@__id) unless @__pending.empty?
        error.nil? ? Thread.__end : __raise(error.exception)
      end
      i += 1
    end
    @__refused_in = @__masks.__last
    @__refused = @__pending.size
    # Whether some are left for when the thread waits.
    !@__pending.empty?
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
    return false unless @__pending
    return !@__pending.empty? if type.nil?
    Kernel.raise TypeError, "class or module required for rescue clause" unless Module === type

    @__pending.any? { |e| type === e }
  end

  # Before the thread runs, what is set for it waits in a fiber that never does.
  def __now_fiber = equal?(Thread.current) ? Fiber.current : (@__first_fiber ||= Fiber.allocate)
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
    __rb_warn("block supersedes default value argument") if block && !none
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
      text = String.__given(text)
      Kernel.raise ArgumentError, "ASCII incompatible encoding (#{text.encoding})" unless text.encoding.ascii_compatible?
      Kernel.raise ArgumentError, "string contains null byte" if text.include?("\0")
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
    @__priority = Integer.__int32(value).clamp(-3, 3)
    Thread.__turns(@__id, @__priority) if @__id
    value
  end

  def group = @__group
  def __group=(group)
    @__group = group
  end

  # All run on one thread of the system. Still each has a number of its own, as programs tell threads apart by it.
  def native_thread_id = @__done ? nil : Process.pid + (equal?(Thread.main) ? 0 : @__id)

  def backtrace(from = 0, count = (all = true; nil))
    @__done ? nil : Backtrace.__cut(Backtrace.__lines(Thread.__trace_of(@__id)), from, all ? nil : count)
  end

  def backtrace_locations(from = 0, count = (all = true; nil))
    @__done ? nil : Backtrace.__cut(Backtrace.__locations(Thread.__trace_of(@__id)), from, all ? nil : count)
  end

  def to_s
    text = Kernel.instance_method(:to_s).bind_call(self).delete_suffix(">")
    text = "#{text}#{"@#{@name}" if @name}#{" #{@__where.join(":")}" if @__where} #{__status_name}>"
    text.ascii_only? ? text.b : text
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

      # Where in the program's code this is, as a number for RubyVM: a built-in method is where it was called.
      def __place
        i = @__index or return
        i += 1 while (@__raw[i] || 0).odd?
        @__raw[i]
      end

      def absolute_path
        return nil unless @__filed

        @__absolute ||= (at = __place) && RubyVM::FrozenCore.__iseq_real(at)
        path = RubyVM::FrozenCore.__full_path(@path)
        @__absolute ||= File.exist?(path) ? File.realpath(path) : File.expand_path(path)
      end

      def base_label
        at = @label.start_with?("block ", "rescue in ", "ensure in ") ? @label.rindex(" in ") : nil
        at ? @label[at + 4, @label.size] : @label
      end

      def to_s = "#{@path}#{":#{@lineno}" if @lineno != 0}:in `#{@label}'"
      def inspect = to_s.inspect
      def instance_variables = []
    end
    Location.singleton_class.undef_method(:new)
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
          made.instance_variable_set(:@__raw, raw)
          made.instance_variable_set(:@__index, i / 4)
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
        return [] if count == 0

        list[from, count]
      end

      def limit = @limit || -1
      def __limit=(count)
        @limit = count
      end
    end
  end

  class Mutex
    def initialize = nil

    def locked? = !@__owner.nil? && @__owner.__thread.alive?
    def owned? = @__owner.equal?(Fiber.current)

    def try_lock
      return false if locked?

      @__owner = Fiber.current
      true
    end

    def lock
      me = Fiber.current
      Kernel.raise ThreadError, "can't be called from trap context" if $__trapping && Thread.current.equal?(Thread.main)
      __take(me, false) if @__owner
      @__owner = me
      self
    end

    # Wait until nobody holds it. A quiet wait leaves interrupts for later.
    def __take(me, quiet)
      Kernel.raise ThreadError, "deadlock; recursive locking" if @__owner.equal?(me)

      while @__owner && (home = @__owner.__thread).alive?
        if home.equal?(me.__thread) && !Thread.ignore_deadlock && !Fiber.current_scheduler
          Kernel.raise ThreadError, "deadlock; lock already owned by another fiber belonging to the same thread"
        end

        home.__keeps(self)
        Thread.__wait(@__waiting ||= [], self, nil, self, quiet)
      end
      me.__thread.__keeps(self) unless @__waiting.nil? || @__waiting.empty?
    end

    def __lock_quietly
      me = Fiber.current
      __take(me, true) if @__owner
      @__owner = me
    end

    # The thread that held this has ended.
    def __let_go(thread)
      return unless @__owner && @__owner.__thread.equal?(thread)

      @__owner = nil
      Thread.__wake_one(@__waiting) if @__waiting
    end

    def unlock
      unless @__owner.equal?(Fiber.current)
        Kernel.raise ThreadError, locked? ? "Attempt to unlock a mutex which is locked by another thread/fiber" : "Attempt to unlock a mutex which is not locked"
      end

      @__owner = nil
      Thread.__wake_one(@__waiting) if @__waiting
      self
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
      ns = Thread.__interval(limit) unless limit.nil?
      unlock
      started = Thread.__clock
      woken = true
      begin
        if (scheduler = Fiber.current_scheduler)
          scheduler.kernel_sleep(limit)
        elsif ns != 0
          woken = Thread.__park(ns, false) != false
        end
      ensure
        __lock_quietly
      end
      woken || ns.nil? ? ((Thread.__clock - started) / 1e9).round : nil
    end
  end

  class ConditionVariable
    undef_method :initialize_copy

    def initialize = @__waiting = []
    def __alone = @__waiting&.clear

    def wait(mutex, limit = nil)
      now = Fiber.current
      @__waiting << now
      begin
        mutex.sleep(limit)
      ensure
        @__waiting.__drop(now)
      end
    end

    def signal
      Thread.__wake_one(@__waiting)
      self
    end

    def broadcast
      count = @__waiting.size
      Thread.__wake_one(@__waiting) while (count -= 1) >= 0
      self
    end

    def marshal_dump = Kernel.raise(TypeError, "can't dump #{self.class}")
  end

  class Queue
    undef_method :initialize_copy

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

      (@__items || __unready).push(item)
      Thread.__wake_one(@__takers)
      self
    end
    alias << push
    alias enq push

    def pop(non_block = false, timeout: nil)
      Kernel.raise ArgumentError, "can't set a timeout if non_block is enabled" if non_block && !timeout.nil?

      left = nil
      stop = Thread.__clock + Thread.__seconds(timeout) unless timeout.nil?
      while (@__items || __unready).empty?
        Kernel.raise ThreadError, "queue empty" if non_block
        return nil if @__closed

        if stop
          left = stop - Thread.__clock
          return nil if left <= 0
        end
        Thread.__wait(@__takers, self, left)
      end
      @__items.shift
    end
    alias shift pop
    alias deq pop

    def close
      unless @__closed
        @__closed = true
        Thread.__wake_one(@__takers) until @__takers.nil? || @__takers.empty?
      end
      self
    end

    def closed? = @__closed ? true : false
    def empty? = (@__items || __unready).empty?
    def length = (@__items || __unready).size
    alias size length

    def clear
      (@__items || __unready).clear
      self
    end

    def num_waiting = @__takers ? @__takers.size : 0

    def __unready = Kernel.raise(TypeError, "#{inspect} not initialized")

    # In the child of a fork, where the other threads are gone.
    def __alone
      @__takers&.clear
      @__givers&.clear
    end

    def freeze = Kernel.raise(TypeError, "cannot freeze #{inspect}")
    def marshal_dump = Kernel.raise(TypeError, "can't dump #{self.class}")
  end

  class SizedQueue < Queue
    def max = @__max
    def empty? = (@__items || __unready).empty?
    def length = (@__items || __unready).size
    alias size length
    def freeze = Kernel.raise(TypeError, "cannot freeze #{inspect}")

    def initialize(max)
      max = Integer.__int64(max)
      Kernel.raise ArgumentError, "queue size must be positive" unless max > 0

      super()
      @__max = max
      @__givers = []
    end

    def max=(value)
      value = Integer.__int64(value)
      Kernel.raise ArgumentError, "queue size must be positive" unless value > 0

      room = value - @__max
      @__max = value
      room.times { Thread.__wake_one(@__givers) } if room > 0
      value
    end

    def push(item, non_block = false, timeout: nil)
      Kernel.raise ArgumentError, "can't set a timeout if non_block is enabled" if non_block && !timeout.nil?

      left = nil
      stop = Thread.__clock + Thread.__seconds(timeout) unless timeout.nil?
      while true
        Kernel.raise ClosedQueueError, "queue closed" if @__closed
        break if (@__items || __unready).size < @__max
        Kernel.raise ThreadError, "queue full" if non_block

        if stop
          left = stop - Thread.__clock
          return nil if left <= 0
        end
        Thread.__wait(@__givers, self, left)
      end
      super(item)
    end
    alias << push
    alias enq push

    def pop(...)
      item = super
      Thread.__wake_one(@__givers) if @__items.size < @__max
      item
    end
    alias shift pop
    alias deq pop

    def close
      super
      Thread.__wake_one(@__givers) until @__givers.nil? || @__givers.empty?
      self
    end

    def clear
      super
      Thread.__wake_one(@__givers) until @__givers.nil? || @__givers.empty?
      self
    end

    def num_waiting = @__takers ? @__takers.size + @__givers.size : 0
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
    if @__owner == Fiber.current
      @__count += 1
      return true
    end
    return false unless (@__lock ||= Mutex.new).try_lock

    @__owner = Fiber.current
    @__count = 1
    true
  end
  alias try_mon_enter try_enter
  alias mon_try_enter try_enter

  def enter
    if @__owner == (me = Fiber.current)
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
      exit
    end
  end
  alias mon_synchronize synchronize

  def mon_locked? = @__lock ? @__lock.locked? : false
  def mon_owned? = @__owner == Fiber.current && mon_locked?

  def mon_check_owner
    raise ThreadError, "current thread not owner" unless @__owner == Fiber.current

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
      @__owner = Fiber.current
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

class Thread
  # A length of time in nanoseconds, as sleep takes it.
  def self.__interval(limit)
    raise TypeError, "can't convert #{limit.class} into time interval" unless Numeric === limit || limit.respond_to?(:divmod)
    unless Integer === limit || Float === limit
      parts = Array.try_convert(limit.divmod(1)) or raise TypeError, "can't convert #{limit.class} into time interval"
      limit = Integer.__int(parts[0]) * 1_000_000_000 + Integer.__int(parts[1] * 1_000_000_000)
      raise ArgumentError, "time interval must not be negative" if limit < 0

      return limit
    end
    raise ArgumentError, "time interval must not be negative" if limit < 0

    (limit * 1_000_000_000).to_i
  end
end

module Kernel
  def sleep(limit = (none = true; nil))
    started = Thread.__clock
    if (scheduler = Fiber.current_scheduler)
      none ? scheduler.kernel_sleep : scheduler.kernel_sleep(limit)
    elsif limit.nil?
      nil until Thread.__park(nil, true)
    else
      left = Thread.__interval(limit)
      stop = started + left
      Thread.pass if left == 0
      left = stop - Thread.__clock while left > 0 && !Thread.__park(left, true)
    end
    ((Thread.__clock - started) / 1e9).round
  end

  private :sleep
end
