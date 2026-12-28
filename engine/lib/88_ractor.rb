# Ractors after ractor.c and ractor.rb: each is a thread that shares nothing with the others but what is shareable.
class Ractor
  class Error < RuntimeError; end
  class IsolationError < Error; end
  class RemoteError < Error
    attr_reader :ractor
  end
  class MovedError < Error; end
  class ClosedError < StopIteration; end
  class UnsafeError < Error; end

  # What an object becomes when it was moved to another ractor.
  class MovedObject < BasicObject
    def method_missing(...) = ::Kernel.raise(MovedError, "can not send any methods to a moved object")
    alias __send__ method_missing
    alias ! method_missing
    alias == method_missing
    alias != method_missing
    alias __id__ method_missing
    alias equal? method_missing
    alias instance_eval method_missing
    alias instance_exec method_missing
    undef_method :instance_variable_get rescue nil
  end

  LOCK__ = Thread::Mutex.__new
  CHANGED__ = Thread::ConditionVariable.__new
  @__last = 0
  @__live = 0

  class << self
    attr_reader :main

    def new(*args, name: nil, &block)
      raise ArgumentError, "must be called with a block" unless block

      unless @__warned
        @__warned = true
        warn("Ractor is experimental, and the behavior may change in future versions of Ruby! Also there are many implementation issues.",
          uplevel: 0, category: :experimental)
      end
      name = String.__given(name) unless name.nil?
      ($stdout.flush rescue nil)
      from = Thread::Backtrace.__locations(__trace)[0]
      made = __blank
      made.__begin("#{from.path}:#{from.lineno}", name, args, __isolated(block, "isolate a Proc", false))
      made
    end

    def allocate = raise(TypeError, "allocator undefined for #{self}")
    def current = Thread.current.__ractor || main
    def count = @__live
    def receive = current.__receive
    alias recv receive
    def receive_if(&block) = current.__receive_if(block)
    def yield(obj, move: false) = current.__yield(obj, move)

    def select(*ractors, yield_value: (silent = true; nil), move: false)
      raise ArgumentError, "specify at least one ractor or `yield_value`" if silent && ractors.empty?

      me = current
      own = !ractors.delete(me).nil?
      me.__select(ractors, own, !silent, yield_value, move)
    end

    def shareable?(obj) = __fast_shareable?(obj) || obj.equal?(ENV) || __all_shareable?(obj, {}.compare_by_identity)

    def make_shareable(obj, copy: false)
      return obj if __fast_shareable?(obj)

      obj = __copied(obj, {}.compare_by_identity, "copy") if copy
      __make_shareable(obj, {}.compare_by_identity)
      obj
    end

    # What `# shareable_constant_value` and moving between ractors are made of.
    def __next_id = @__last += 1

    def __count(by) = @__live += by

    # Whether there was ever more than one, and whether this is the main one.
    def __several? = @__last > 1
    def __here_only? = Thread.current.__ractor.nil?
    def __std_get(idx) = current.__ractor_std_get(idx)
    def __std_set(idx, val) = current.__ractor_std_set(idx, val)

    # ---------- shareable objects ----------

    # Whether a frozen object of its kind may be shared.
    def __sharable_kind?(obj)
      case obj
      when Proc, Method, UnboundMethod, Thread, Thread::Mutex, Thread::Queue, Thread::ConditionVariable, Enumerator, Binding, Fiber, Random, Dir, ThreadGroup,
           Enumerator::Yielder, Enumerator::Generator, ObjectSpace::WeakMap, Thread::Backtrace::Location then false
      else true
      end
    end

    def __all_shareable?(obj, seen)
      return true if __fast_shareable?(obj)

      case obj
      when nil, true, false, Integer, Float, Symbol, Module, Ractor, Encoding then return true
      when Proc then return __shareable_proc?(obj)
      end
      return true if seen[obj]
      return false unless Kernel.instance_method(:frozen?).bind_call(obj) && __sharable_kind?(obj)

      seen[obj] = true
      __parts(obj).all? { |part| __all_shareable?(part, seen) }
    end

    # Everything an object refers to.
    def __parts(obj)
      parts = Kernel.instance_method(:instance_variables).bind_call(obj).map { |name| Kernel.instance_method(:instance_variable_get).bind_call(obj, name) }
      case obj
      when Array then parts.concat(obj)
      when Hash
        parts << (obj.default_proc || obj.default)
        obj.each_pair { |key, value| parts << key << value }
      when Struct, Data then parts.concat(obj.to_h.values)
      when Range then parts << obj.begin << obj.end
      when Complex then parts << obj.real << obj.imaginary
      when Rational then parts << obj.numerator << obj.denominator
      when Set then parts.concat(obj.to_a)
      end
      parts
    end

    def __make_shareable(obj, seen)
      return if __fast_shareable?(obj) || seen[obj] || __all_shareable?(obj, {}.compare_by_identity)
      return __isolated(obj, "make a Proc shareable", true) if Proc === obj
      raise Error, "can not make shareable object for #{obj}" unless __sharable_kind?(obj)

      unless Kernel.instance_method(:frozen?).bind_call(obj)
        obj.__send__(:freeze)
        raise Error, "#freeze does not freeze object correctly" unless Kernel.instance_method(:frozen?).bind_call(obj)
      end
      seen[obj] = true
      __parts(obj).each { |part| __make_shareable(part, seen) }
    end

    # A copy for another ractor: what cannot be shared is copied all the way down. With `how` "move" the original is given up.
    def __copied(obj, seen, how)
      return obj if __all_shareable?(obj, {}.compare_by_identity)
      return seen[obj] if seen.key?(obj)
      raise TypeError, "can not #{how} #{obj.class} object" if NameError === obj

      copy = Proc === obj || Method === obj ? nil : obj.clone(freeze: false)
      raise Error, "can not #{how} #{obj.class} object." unless copy && __sharable_kind?(obj)

      seen[obj] = copy
      Kernel.instance_method(:instance_variables).bind_call(copy).each do |name|
        value = copy.instance_variable_get(name)
        copy.instance_variable_set(name, __copied(value, seen, how))
      end
      case copy
      when Array then copy.map! { |item| __copied(item, seen, how) }
      when Hash
        raise Error, "can not #{how} Proc object." if copy.default_proc && !shareable?(copy.default_proc)

        copy.default = __copied(copy.default, seen, how) unless copy.default_proc
        pairs = copy.to_a
        copy.clear
        pairs.each { |key, value| copy.store(__copied(key, seen, how), __copied(value, seen, how)) }
      when Struct then copy.each_pair.to_a.each { |name, value| copy[name] = __copied(value, seen, how) }
      when Set then copy.replace(copy.map { |item| __copied(item, seen, how) })
      end
      copy.freeze if Kernel.instance_method(:frozen?).bind_call(obj)
      copy
    end

    def __given_over(obj, move)
      seen = {}.compare_by_identity
      copy = __copied(obj, seen, move ? "move" : "copy")
      seen.each_key { |old| __moved!(old) } if move
      copy
    end

    # ---------- procs ----------

    # A proc that sees nothing outside itself or, for a shareable one, copies of variables it only reads.
    def __isolated(proc, what, shared)
      return proc if __shareable_proc?(proc)

      written, read, yields = __outer_variables(proc)
      written += read unless shared
      text = " because it accesses outer variables (#{written.uniq.join(", ")})" unless written.empty?
      if text
        raise ArgumentError, "can not #{what}#{text}#{yields ? " and uses `yield'." : "."}"
      elsif yields
        raise ArgumentError, "can not #{what} because it uses `yield'."
      end
      if shared
        raise IsolationError, "Proc's self is not shareable: #{proc}" unless shareable?(proc.binding.receiver)

        read.uniq.each do |name|
          value = __outer_value(proc, name)
          next if shareable?(value)

          raise IsolationError, "can not make shareable Proc because it can refer unshareable object #{value.inspect} from variable `#{name}'"
        end
      end
      __isolate(proc)
      proc
    end
  end

  # ---------- one ractor ----------

  attr_reader :name

  def dup = Ractor.allocate
  def clone(freeze: nil) = Ractor.allocate

  def __begin(place, name, args, block)
    __set_up(place, name)
    @__incoming = args.map { |arg| Ractor.__given_over(arg, false) }
    Ractor.__count(1)
    count = args.size
    me = self
    @__thread = Thread.__new do
      Thread.current.__ractor = me
      Thread.__apart
      ended = nil
      given = Array.__new(count) { me.__receive }
      ended = [:value, me.instance_exec(*given, &block)]
    rescue Exception => e
      ended = [:error, e]
      raise
    ensure
      # Its other threads end with it. Without an end of its own it was killed.
      others = Thread.list.select { |t| t.__ractor.equal?(me) && !t.equal?(Thread.current) }
      others.each(&:kill).each { |t| t.join rescue nil }
      me.__finish(ended || [:value, nil])
    end
  end

  def __set_up(place, name)
    @__id = Ractor.__next_id
    @__place = place
    @name = name
    @__incoming = []
    @__outgoing = []
    @__takers = 0
    @__locals = {}
    @__state = "blocking"
  end

  def __be_main
    __set_up(nil, nil)
    @__state = "running"
    Ractor.__count(1)
    self
  end

  def inspect
    state = Ractor.current.equal?(self) ? "running" : @__state
    "#<Ractor:##{@__id}#{" #{@name}" if @name}#{" #{@__place}" if @__place} #{state}>"
  end
  alias to_s inspect

  def [](key) = @__locals[__local_key(key)]
  def []=(key, value)
    @__locals[__local_key(key)] = value
  end

  def __ractor_std_get(idx)
    @__stdio ||= [nil, nil, nil]
    @__stdio[idx] ||= IO.__wrap_std(idx)
  end

  def __ractor_std_set(idx, val)
    @__stdio ||= [nil, nil, nil]
    @__stdio[idx] = val
  end

  def send(obj, move: false)
    obj = Ractor.__given_over(obj, move)
    LOCK__.synchronize do
      raise ClosedError, "The incoming-port is already closed" if @__no_more

      @__incoming << obj
      CHANGED__.broadcast
    end
    self
  end
  alias << send

  def take
    LOCK__.synchronize do
      @__takers += 1
      CHANGED__.broadcast
      begin
        CHANGED__.wait(LOCK__) until __ready?
      ensure
        @__takers -= 1
      end
      __hand_over
    end
  end

  def close_incoming
    LOCK__.synchronize do
      was = @__no_more ? true : false
      @__no_more = true
      CHANGED__.broadcast
      was
    end
  end

  def close_outgoing
    LOCK__.synchronize do
      was = @__shut ? true : false
      @__shut = true
      @__outgoing.clear
      CHANGED__.broadcast
      was
    end
  end

  def __incoming = @__incoming
  def __wanted? = @__takers > 0

  # Whether `take` can go on, to a value or to an error.
  def __ready? = !@__outgoing.empty? || @__shut

  def __hand_over
    raise ClosedError, "The outgoing-port is already closed" if @__outgoing.empty?

    entry = @__outgoing.shift
    entry[2] = true
    @__shut = true if entry[0] != :yield
    CHANGED__.broadcast
    return entry[1] unless entry[0] == :error

    error = RemoteError.__new("thrown by remote Ractor.")
    error.instance_variable_set(:@ractor, self)
    raise error, cause: entry[1]
  end

  def __finish(entry)
    (@__stdio[1].flush rescue nil) if @__stdio && @__stdio[1]
    (@__stdio[2].flush rescue nil) if @__stdio && @__stdio[2]
    LOCK__.synchronize do
      @__no_more = true
      @__state = "terminated"
      @__outgoing << entry unless @__shut
      Ractor.__count(-1)
      CHANGED__.broadcast
    end
  end

  def __receive
    raise Error, "can not call receive/receive_if recursively" if @__choosing

    LOCK__.synchronize do
      while @__incoming.empty?
        raise ClosedError, "The incoming port is already closed" if @__no_more

        CHANGED__.wait(LOCK__)
      end
      @__incoming.shift
    end
  end

  def __receive_if(block)
    raise ArgumentError, "no block given" unless block
    raise Error, "can not call receive/receive_if recursively" if @__choosing

    seen = {}.compare_by_identity
    while true
      box = LOCK__.synchronize do
        while (found = @__incoming.index { |obj| !seen[obj] }).nil?
          raise ClosedError, "The incoming port is already closed" if @__no_more

          CHANGED__.wait(LOCK__)
        end
        [@__incoming[found]]
      end
      begin
        @__choosing = true
        wanted = block.call(box[0])
        done = true
      ensure
        @__choosing = false
        seen[box[0]] = true
        LOCK__.synchronize { (at = @__incoming.index { |obj| obj.equal?(box[0]) }) && @__incoming.delete_at(at) } if wanted || !done
      end
      return box[0] if wanted
    end
  end

  def __yield(obj, move)
    obj = Ractor.__given_over(obj, move)
    LOCK__.synchronize do
      raise ClosedError, "The outgoing-port is already closed" if @__shut

      @__outgoing << (entry = [:yield, obj, false])
      CHANGED__.broadcast
      until entry[2]
        raise ClosedError, "The outgoing-port is already closed" if @__shut

        CHANGED__.wait(LOCK__)
      end
    end
    nil
  end

  def __select(ractors, own, gives, value, move)
    LOCK__.synchronize do
      while true
        return [:receive, @__incoming.shift] if own && !@__incoming.empty?

        ready = ractors.find(&:__ready?)
        return [ready, ready.__hand_over] if ready

        if gives && @__takers > 0
          # Not before somebody takes it: until then it is still the program's.
          @__outgoing << (entry = [:yield, Ractor.__given_over(value, move), false])
          CHANGED__.broadcast
          CHANGED__.wait(LOCK__) until entry[2]
          return [:yield, nil]
        end
        raise ClosedError, "The incoming port is already closed" if own && @__no_more && ractors.empty? && !gives

        CHANGED__.wait(LOCK__)
      end
    end
  end

  private

  def __local_key(key) = Symbol === key ? key : String.__given(key).to_sym
  def receive = __receive
  alias recv receive
  def receive_if(&block) = __receive_if(block)

  @main = __blank.__be_main
end

class Thread
  attr_accessor :__ractor
end

class RubyVM::FrozenCore
  # What `# shareable_constant_value` compiles to.
  define_method(:make_shareable) { |value| Ractor.make_shareable(value) }
  define_method(:make_shareable_copy) { |value| Ractor.make_shareable(value, copy: true) }
  define_method(:ensure_shareable) do |value, name|
    raise Ractor::IsolationError, "cannot assign unshareable object to #{name}" unless Ractor.shareable?(value)

    value
  end
end
