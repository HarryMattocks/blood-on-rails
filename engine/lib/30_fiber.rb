class FiberError < StandardError; end
class ThreadError < StandardError; end

class Fiber
  def self.new(*args, **opts, &block)
    made = __alloc
    made.__send__(:initialize, *args, **opts, &block)
    made
  end

  def initialize(blocking: false, storage: true, &block)
    Kernel.raise ArgumentError, "tried to create Proc object without a block" unless block

    @__block = block
    @__blocking = blocking ? true : false
    @__storage = Fiber.__storage(storage)
    @__status = :created
    @__thread = Thread.current
    @__id = __make(method(:__main).to_proc)
  end

  def self.__storage(given)
    case given
    when true then Fiber.current.__storage&.dup
    when nil then nil
    when Hash
      Kernel.raise FrozenError.__new("storage must not be frozen", receiver: given) if given.frozen?

      given.each_key { |k| Kernel.raise TypeError, "wrong argument type #{k.class} (expected Symbol)" unless Symbol === k }
      given.dup
    else Kernel.raise TypeError, "storage must be a hash"
    end
  end

  # The running fiber. A thread's first one gets its object here.
  def self.__current_slow
    __now || begin
      root = __alloc
      root.__root(__adopt(root))
      root
    end
  end

  def __root(id)
    @__id = id
    @__status = :resumed
    @__blocking = true
    @__thread = Thread.current
    @__is_root = true
  end

  def __id = @__id
  def __storage = @__storage
  def __prev=(fiber)
    @__prev = fiber
  end
  attr_accessor :__yielding, :__resuming, :__status, :__last
  attr_reader :__killed, :__thread
  # What this fiber waits for, as a scheduler is told when the wait is over.
  attr_accessor :__blocker

  # What runs on the fiber's own stack. The value goes to whoever resumed it.
  def __main(first)
    args, opts = first
    TracePoint.__event(4096, @__thread, nil)
    out = @__block.call(*args, **opts)
    done = true
    __end_child(nil) if equal?(@__thread.__first_fiber)
    out
  rescue Exception => e
    done = true
    # A fork in here made this the first fiber of a child.
    equal?(@__thread.__first_fiber) ? __end_child(e) : __raise_on(e)
  ensure
    @__status = :terminated
    # What ends the thread in here goes on in the fiber that comes next.
    @__thread.__ends_on = true if !done && @__thread.__ending?
  end

  # The strand to go on with when this fiber ends: the one that resumed it, or its thread's first.
  def __back
    @__status = :terminated
    if (to = @__prev)
      @__prev = nil
      to.__resuming = nil
    else
      to = @__thread.__first_fiber
      to = to.__resuming while to.__resuming
    end
    to.__status = :resumed
    to.__id
  end

  def self.__switched = TracePoint.__event(4096, Thread.current, nil)

  def self.__pass(args, opts)
    args << opts unless opts.empty?
    args.size > 1 ? args : args[0]
  end

  def __switch(args, opts, how, resuming, yielding)
    from = Fiber.current
    if equal?(from)
      __raise(args) if how == 1
      return Fiber.__pass(args, opts)
    end
    Kernel.raise FiberError, "fiber called across threads" unless @__thread.equal?(Thread.current)
    Kernel.raise FiberError, "dead fiber called" if @__status == :terminated

    if resuming
      from.__resuming = self
      @__prev = from
      @__yielding = false
    end
    from.__yielding = true if yielding
    from.__status = resuming ? :resuming : :suspended
    value = how != 0 ? args : (@__status == :created ? [args, opts] : Fiber.__pass(args, opts))
    @__status = :resumed
    begin
      out = Fiber.__switch(@__id, value, how)
    rescue Exception => e
      out = from.__last = e
      Fiber.__end if from.__killed
      __raise_on(e.exception)
    ensure
      from.__status = :resumed
    end
    if @__thread.__ends_on
      @__thread.__ends_on = false
      Thread.__end
    end
    TracePoint.__event(4096, Thread.current, nil)
    from.__last = out
    # A fiber told to end goes on ending, whoever switches back to it.
    Fiber.__end if from.__killed
    out
  end

  def __check_resume(raising)
    if raising && @__status == :created
      Kernel.raise FiberError, "cannot raise exception on unborn fiber"
    elsif @__status == :terminated
      Kernel.raise FiberError, "attempt to resume a terminated fiber"
    elsif equal?(Fiber.current)
      Kernel.raise FiberError, "attempt to resume the current fiber"
    elsif @__prev
      Kernel.raise FiberError, "attempt to resume a resumed fiber (double resume)"
    elsif @__resuming
      Kernel.raise FiberError, "attempt to resume a resuming fiber"
    elsif !@__yielding && @__status != :created
      Kernel.raise FiberError, "attempt to resume a transferring fiber"
    end
  end

  def resume(*args, **opts)
    __check_resume(false)
    __switch(args, opts, 0, true, false)
  end

  def self.yield(*args, **opts)
    now = Fiber.current
    to = now.__take_prev or Kernel.raise FiberError, "attempt to yield on a not resumed fiber"
    to.__switch(args, opts, 0, false, true)
  end

  def __take_prev
    to = @__prev
    @__prev = nil
    to&.__resuming = nil
    to
  end

  def transfer(*args, **opts)
    Kernel.raise FiberError, "attempt to transfer to a resuming fiber" if @__resuming
    Kernel.raise FiberError, "attempt to transfer to a yielding fiber" if @__yielding

    __switch(args, opts, 0, false, false)
  end

  def raise(*args, **opts)
    return super if Fiber.current.equal?(self)

    __deliver(Thread.__exception(args, opts), 1)
  end

  def __deliver(value, how)
    if equal?(Fiber.current)
      __raise(how == 1 ? value : RuntimeError.__new(""))
    elsif @__resuming
      @__resuming.__deliver(value, how)
    elsif @__status == :suspended && !@__yielding
      __switch(value, nil, how, false, false)
    else
      __check_resume(true)
      __switch(value, nil, how, true, false)
    end
  end

  def kill
    return false if @__killed

    @__killed = true
    if @__status == :created
      @__status = :terminated
    elsif @__status != :terminated
      Fiber.current.equal?(self) ? Fiber.__end : __deliver(nil, 2)
    end
    self
  end

  def alive? = @__status != :terminated
  def blocking? = @__blocking
  def self.blocking? = current.blocking? && 1

  def self.blocking
    now = current
    return yield(now) if now.blocking?

    begin
      now.instance_variable_set(:@__blocking, true)
      yield now
    ensure
      now.instance_variable_set(:@__blocking, false)
    end
  end

  def storage
    Kernel.raise ArgumentError, "Fiber storage can only be accessed from the Fiber it belongs to" unless equal?(Fiber.current)

    @__storage&.dup
  end

  def storage=(value)
    Kernel.raise ArgumentError, "Fiber storage can only be accessed from the Fiber it belongs to" unless equal?(Fiber.current)

    @__storage = value.nil? ? nil : Fiber.__storage(value)
  end

  def __set(key, value)
    value.nil? ? @__storage&.delete(key) : (@__storage ||= {})[key] = value
  end

  def self.__fget_slow(key)
    Kernel.raise TypeError, "wrong argument type #{key.class} (expected Symbol)" unless Symbol === key

    current.__storage&.[](key)
  end

  def self.__fset_slow(key, value)
    Kernel.raise TypeError, "wrong argument type #{key.class} (expected Symbol)" unless Symbol === key

    current.__set(key, value)
  end

  # Fiber-local variables, which Thread#[] reads.
  def __locals = @__locals ||= {}

  def to_s
    where = @__block&.source_location
    status = @__resuming ? "suspended by resuming" : @__status == :resuming ? "resumed" : @__status
    "#{Kernel.instance_method(:to_s).bind_call(self).delete_suffix(">")}#{" #{where.join(":")}" if where} (#{status})>".b
  end
  alias inspect to_s

  def backtrace(from = 0, count = (all = true; nil)) = Thread::Backtrace.__cut(Thread::Backtrace.__lines(__frames), from, all ? nil : count)
  def backtrace_locations(from = 0, count = (all = true; nil)) = Thread::Backtrace.__cut(Thread::Backtrace.__locations(__frames), from, all ? nil : count)
  def __frames = @__status == :terminated || @__status == :created ? [] : Fiber.__trace_of(@__id)

  class << self
    def scheduler = Thread.current.__scheduler
    def current_scheduler = (scheduler = Thread.current.__scheduler) && !current.blocking? ? scheduler : nil

    def set_scheduler(scheduler)
      unless scheduler.nil?
        %i[block unblock kernel_sleep io_wait].each do |name|
          Kernel.raise ArgumentError, "Scheduler must implement ##{name}" unless scheduler.respond_to?(name)
        end
      end
      Thread.current.__schedule_with(scheduler)
    end

    def schedule(*args, **opts, &block)
      scheduler = self.scheduler or Kernel.raise RuntimeError, "No scheduler is available!"
      scheduler.fiber(*args, **opts, &block)
    end
  end
end
