# ObjectSpace: weak maps, finalizers and all the objects there are.
module ObjectSpace
  # A map that keeps neither its keys nor its values alive, and tells keys apart by identity.
  class WeakMap
    include Enumerable

    def __pairs = @__pairs ||= ObjectSpace.__weak(2)
    private :__pairs

    def freeze
      __pairs
      super
    end

    def initialize_copy(other)
      super
      @__pairs = ObjectSpace.__weak(2)
      self
    end
    private :initialize_copy

    def []=(key, value)
      __pairs[key] = value
      value.__id__
    end

    def [](key) = __pairs[key]
    def key?(key) = __pairs.key?(key)
    alias include? key?
    alias member? key?

    def delete(key)
      pairs = __pairs
      return pairs.delete(key) if pairs.key?(key)

      yield key if block_given?
    end

    def size = __pairs.size
    alias length size
    def keys = __pairs.keys
    def values = __pairs.values

    def each
      pairs = __pairs
      raise LocalJumpError, "no block given" unless block_given? || pairs.empty?

      pairs.keys.each { |key| yield key, pairs[key] if pairs.key?(key) }
      self
    end
    alias each_pair each

    def each_key
      pairs = __pairs
      raise LocalJumpError, "no block given" unless block_given? || pairs.empty?

      pairs.keys.each { |key| yield key if pairs.key?(key) }
      self
    end

    def each_value
      pairs = __pairs
      raise LocalJumpError, "no block given" unless block_given? || pairs.empty?

      pairs.keys.each { |key| yield pairs[key] if pairs.key?(key) }
      self
    end

    def inspect
      name = Kernel.instance_method(:to_s)
      show = ->(x) { ObjectSpace.__immediate?(x) ? x.inspect : name.bind_call(x) }
      text = name.bind_call(self)
      return text if size == 0

      "#{text.delete_suffix(">")}: #{__pairs.map { |key, value| "#{show[key]} => #{show[value]}" }.join(", ")}>"
    end
  end

  # A map that does not keep its keys alive.
  class WeakKeyMap
    def __pairs = @__pairs ||= ObjectSpace.__weak(1)
    private :__pairs

    def freeze
      __pairs
      super
    end

    def initialize_copy(other)
      super
      @__pairs = ObjectSpace.__weak(1)
      self
    end
    private :initialize_copy

    def []=(key, value)
      case key
      when Integer, Float, Symbol, nil, true, false then raise ArgumentError, "WeakKeyMap keys must be garbage collectable"
      end
      pairs = __pairs
      # The new key takes the place of one that is equal.
      pairs.delete(key)
      pairs[key] = value
    end

    def [](key) = __pairs[key]
    def key?(key) = __pairs.key?(key)
    def getkey(key) = __pairs.__own_key(key)

    def delete(key)
      pairs = __pairs
      return pairs.delete(key) if pairs.key?(key)

      yield key if block_given?
    end

    def clear
      __pairs.clear
      self
    end

    def inspect = "#{Kernel.instance_method(:to_s).bind_call(self).delete_suffix(">")} size=#{__pairs.size}>"
  end

  class << self
    def __immediate?(x)
      case x
      when nil, true, false, Symbol then true
      when Integer then x.bit_length < 63
      when Float then x.__id__ & 3 == 2
      else false
      end
    end

    # Run all finalizers at the end of the program, with those that they define.
    def __finalize_all
      until (left = __finals).empty?
        __finalize(left, false)
      end
    end

    # Run finalizers, given as pairs of an id and a list. An error in one does not stop the rest.
    # `busy` when nobody asked for them just now: then signals wait until they are done.
    def __finalize(pairs, busy)
      # What other threads raise in this one waits too.
      now = Thread.current
      was, now.__busy = now.__busy, busy
      now.__masks.push({ Object => :never })
      pairs.each do |id, list|
        list.each do |action|
          action.__send__(:call, id)
        rescue Exception => e
          text = "Exception in finalizer #{action.inspect}"
          # At the end no line is running, and CRuby names only the program.
          if Thread::Backtrace.__locations(__trace).empty? then Warning.warn("#{$0}: warning: #{text}\n") unless $VERBOSE.nil?
          else __rb_warn(text)
          end
          e.set_backtrace(e.backtrace.grep_v(/\A:/))
          $stderr.write(e.full_message(highlight: false)) unless $VERBOSE.nil?
        end
      end
    ensure
      now.__masks.pop
      now.__busy = was
      Thread.__look(now.__interrupts(false))
    end
  end

  module_function

  def each_object(of = nil)
    return __to_enum(:each_object, *(of.nil? ? [] : [of])) unless block_given?

    found = ObjectSpace.__all(of)
    found.select! { |x| Ractor.shareable?(x) } if Ractor.__several?
    found.each { |x| yield x }.size
  end

  def garbage_collect(full_mark: true, immediate_mark: true, immediate_sweep: true) = GC.start(full_mark:, immediate_mark:, immediate_sweep:)

  def count_objects(into = nil)
    raise TypeError, "non-hash given" unless into.nil? || Hash === into

    # Counted before anything is made here.
    total, free, object, string, array, hash, range, proc, method, regexp, match, float, big, classes, modules, scopes = ObjectSpace.__counts
    into ||= {}
    into.each_key { |name| into[name] = 0 }
    into[:TOTAL] = total
    into[:FREE] = free
    { T_OBJECT: object, T_CLASS: classes, T_MODULE: modules, T_FLOAT: float, T_STRING: string, T_REGEXP: regexp, T_ARRAY: array, T_HASH: hash,
      T_STRUCT: range, T_BIGNUM: big, T_DATA: proc + method, T_MATCH: match, T_IMEMO: scopes }.each { |name, n| into[name] = n if n > 0 }
    into
  end

  def define_finalizer(object, action = (none = true), &block)
    case object
    when nil, true, false, Symbol, Float then raise ArgumentError, "cannot define finalizer for #{object.class}"
    when Integer then raise ArgumentError, "cannot define finalizer for Integer" if ObjectSpace.__immediate?(object)
    end
    Kernel.instance_method(:__check_frozen).bind_call(object)
    if none
      action = block || raise(ArgumentError, "tried to create Proc object without a block")
    elsif !action.respond_to?(:call, true)
      raise ArgumentError, "wrong type argument #{action.class} (should be callable)"
    end
    __rb_warn("finalizer references object to be finalized") if ObjectSpace.__receiver(action).equal?(object)
    list = ObjectSpace.__finals(object)
    if (known = list.find { |x| x == action }) then action = known
    else list << action
    end
    [0, action].freeze
  end

  def undefine_finalizer(object)
    Kernel.instance_method(:__check_frozen).bind_call(object)
    ObjectSpace.__unfinal(object)
    object
  end

  def _id2ref(id)
    found = ObjectSpace.__from_id(id)
    raise RangeError, "#{id.to_s.inspect} is id of the unshareable object on multi-ractor" if Ractor.__several? && !Ractor.shareable?(found)

    found
  end
end
