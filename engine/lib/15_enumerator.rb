class Enumerator
  include Enumerable

  class Yielder
    def initialize(&block)
      raise LocalJumpError, "no block given" unless block

      @__block = block
    end

    ruby2_keywords def yield(*args) = @__block.call(*args)

    def <<(value)
      @__block.call(value)
      self
    end

    def to_proc = method(:yield).to_proc
  end

  # What Enumerator.new { |y| ... } walks over.
  class Generator
    include Enumerable

    def initialize(block = nil, &given)
      block ||= given
      raise LocalJumpError, "no block given" unless block
      raise TypeError, "wrong argument type #{block.class} (expected Proc/Method)" unless Proc === block || Method === block

      @__block = block
    end

    # Without a block it only matters once something is yielded.
    def each(*args, **opts, &block) = @__block.call(Yielder.__new(&(block || ->(*) { raise(LocalJumpError, "no block given (yield)") })), *args, **opts)
  end

  # What Enumerator.produce walks over.
  class Producer
    include Enumerable

    def __setup(none, first, block)
      @__none = none
      @__first = first
      @__block = block
      self
    end

    def each
      return self unless block_given?

      begin
        value = @__first
        yield value unless @__none
        yield value = @__block.call(value) while true
      rescue StopIteration
        nil
      end
      self
    end
  end

  def self.__for(object, name, args, opts, size) = Enumerator.__alloc.__setup(object, name, args, opts, size)

  def self.produce(first = (none = true; nil), &block)
    raise ArgumentError, "no block given" unless block

    __for(Producer.__alloc.__setup(none, first, block), :each, [], {}, Float::INFINITY)
  end

  def self.product(*lists, **options, &block)
    raise ArgumentError, "unknown keyword#{"s" if options.size > 1}: #{options.keys.map(&:inspect).join(", ")}" unless options.empty?

    made = Product.__new(*lists)
    return made unless block

    made.each(&block)
    nil
  end

  def initialize(size = nil, &block)
    raise ArgumentError, "no block given" unless block

    __check_frozen
    size = __whole(size) unless size.nil? || size.respond_to?(:call) || (Float === size && size.infinite? == 1)
    __setup(Generator.__new(&block), :each, [], {}, size)
  end

  def __setup(object, name, args, opts, size)
    @__object = object
    @__name = Symbol === name ? name : (text = __try_string(name)) ? text.__to_sym : raise(TypeError, "#{name.inspect} is not a symbol nor a string")
    @__args = args
    @__opts = opts
    @__size = size
    self
  end

  def initialize_copy(other)
    raise TypeError, "can't copy execution context" if other.__walking?

    super
    @__fiber = @__ahead = @__stop = @__fed = nil
    self
  end
  private :initialize_copy

  def __walking? = @__fiber ? true : false

  def each(*args, **opts, &block)
    unless args.empty? && opts.empty?
      made = __dup
      made.__setup(@__object, @__name, @__args + args, @__opts.__merge(opts), nil)
      return block ? made.__each(&block) : made
    end
    return self unless block
    return @__object.__send__(@__name, &block) if @__args.empty? && @__opts.empty?

    @__object.__send__(@__name, *@__args, **@__opts, &block)
  end

  def size
    return @__size unless @__size.respond_to?(:call)

    @__size.call(*@__args, **@__opts)
  end

  # Built-in methods that give a block one value at a time over arrays, hashes and ranges.
  SINGLE__ = {
    each: true, each_entry: true, reverse_each: true, map: true, collect: true, map!: true, collect!: true, flat_map: true,
    collect_concat: true, select: true, filter: true, find_all: true, reject: true, filter_map: true, each_slice: true,
    each_cons: true, group_by: true, partition: true, sort_by: true, min_by: true, max_by: true, find: true, detect: true,
    find_index: true, index: true, each_index: true, each_key: true, each_value: true, times: true, each_char: true,
  }.freeze

  # Walk with each step's values as one, giving the block's results back to what is walked.
  def __walk(&block)
    return __each(&block) if SINGLE__.key?(@__name) && @__object.__single?

    __each { |*x| yield(x.__size > 1 ? x : x.__at(0)) }
  end

  def with_index(offset = (none = true; nil))
    unless block_given?
      return none ? __to_enum(:with_index) { size } : __to_enum(:with_index, offset) { size }
    end

    i = offset.nil? ? 0 : __whole(offset)
    __walk do |x|
      n = i
      i += 1
      yield x, n
    end
  end

  def __whole(value)
    return value if Integer === value
    return value.to_i if Float === value

    __int(value)
  end

  def each_with_index
    return __to_enum(:each_with_index) { size } unless block_given?

    i = 0
    __walk do |x|
      n = i
      i += 1
      yield x, n
    end
  end

  def with_object(memo)
    return __to_enum(__called, memo) { size } unless block_given?

    __walk { |x| yield x, memo }
    memo
  end
  alias each_with_object with_object

  def +(other) = Chain.__over(self, other)

  def inspect
    return __shown("#<#{self.class}: uninitialized>") unless @__name
    return __shown("#<#{self.class}: ...>") unless __enter(self, 2)

    begin
      __show
    ensure
      __leave
    end
  end

  def __show = __shown("#<#{self.class}: #{@__object.inspect}:#{@__name}#{__show_args(@__args, @__opts)}>")

  def __show_args(args, opts = {})
    if opts.empty? && Hash === args[-1] && !args[-1].empty? && args[-1].keys.all?(Symbol)
      opts = args[-1]
      args = args[0...-1]
    end
    return "" if args.empty? && opts.empty?

    "(#{(args.map(&:inspect) + opts.map { |k, v| "#{k}: #{v.inspect}" }).join(", ")})"
  end

  def next_values = __take_values

  def __take_values
    __check_frozen
    found = @__ahead
    @__ahead = nil
    found || __next_values
  end

  def next = Enumerable.__one(__take_values)

  def peek_values = __peek_values.dup

  def __peek_values
    __check_frozen
    @__ahead ||= __next_values
  end

  def peek
    values = __peek_values
    values.__size > 1 ? values.dup : values.__at(0)
  end

  def __next_values
    if @__stop
      again = StopIteration.__new(@__stop.message)
      again.__result = @__stop.result
      raise again, cause: @__stop
    end
    unless @__fiber&.alive?
      @__ahead = nil
      @__fiber = Fiber.__new do
        result = each do |*x|
          Fiber.yield(x)
          fed = @__fed
          @__fed = nil
          fed&.__at(0)
        end
        @__stop = StopIteration.__new("iteration reached an end")
        @__stop.__result = result
        nil
      end
    end
    found = @__fiber.resume
    return found unless @__stop

    @__fiber = @__ahead = @__fed = nil
    raise @__stop
  end

  def feed(value)
    __check_frozen
    raise TypeError, "feed value already set" if @__fed

    @__fed = [value]
    nil
  end

  def rewind
    __check_frozen
    @__object.rewind if @__object.respond_to?(:rewind)
    @__fiber = @__ahead = @__stop = @__fed = nil
    self
  end

  # The size of several lists taken together, or nil or infinity when one has it.
  def self.__total(lists, total)
    lists.each do |list|
      n = list.respond_to?(:size) ? list.size : nil
      return n if n.nil? || (Float === n && n.infinite?)
      return nil unless Integer === n

      total = yield(total, n)
    end
    total
  end

  class Chain < Enumerator
    def self.__over(*parts)
      chain = __new(*parts)
      parts.any?(Lazy) ? chain.lazy : chain
    end

    def initialize(*parts)
      __check_frozen
      @__parts = parts.freeze
      @__at = -1
      self
    end

    def __state = @__parts ? [@__parts, @__at] : raise(ArgumentError, "uninitialized chain")

    def initialize_copy(other)
      Kernel.instance_method(:initialize_copy).bind_call(self, other)
      @__parts, @__at = other.__state unless equal?(other)
      self
    end
    private :initialize_copy

    def each(*args, &block)
      unless block
        return args.empty? ? __to_enum(:each) { size } : __to_enum(:each, *args)
      end

      @__parts.each_with_index do |part, i|
        @__at = i
        part.each(*args, &block)
      end
      self
    end

    def size = Enumerator.__total(@__parts, 0) { |total, n| total + n }

    def rewind
      while @__at >= 0
        part = @__parts[@__at]
        part.rewind if part.respond_to?(:rewind)
        @__at -= 1
      end
      self
    end

    def inspect
      return __shown("#<#{self.class}: uninitialized>") unless @__parts
      return __shown("#<#{self.class}: ...>") unless __enter(self, 2)

      begin
        __shown("#<#{self.class}: #{@__parts.inspect}>")
      ensure
        __leave
      end
    end

    undef_method :feed, :next, :next_values, :peek, :peek_values
  end

  class Product < Enumerator
    def initialize(*lists, **options)
      raise ArgumentError, "unknown keyword#{"s" if options.size > 1}: #{options.keys.map(&:inspect).join(", ")}" unless options.empty?

      __check_frozen
      @__lists = lists.freeze
      self
    end

    def __state = @__lists || raise(ArgumentError, "uninitialized product")

    def initialize_copy(other)
      Kernel.instance_method(:initialize_copy).bind_call(self, other)
      @__lists = other.__state unless equal?(other)
      self
    end
    private :initialize_copy

    def each(&block)
      return __to_enum(:each) { size } unless block

      __step(0, [], block)
      self
    end

    def __step(at, row, block)
      return block.call(row.dup) if at == @__lists.size

      @__lists[at].each_entry do |x|
        row[at] = x
        __step(at + 1, row, block)
      end
    end

    def size = Enumerator.__total(@__lists, 1) { |total, n| total * n }

    def rewind
      @__lists.each { |list| list.rewind if list.respond_to?(:rewind) }
      self
    end

    def inspect
      return __shown("#<#{self.class}: uninitialized>") unless @__lists
      return __shown("#<#{self.class}: ...>") unless __enter(self, 2)

      begin
        __shown("#<#{self.class}: #{@__lists.inspect}>")
      ensure
        __leave
      end
    end

    undef_method :feed, :next, :next_values, :peek, :peek_values
  end

  class ArithmeticSequence < Enumerator
    attr_reader :begin, :end, :step

    # `from` is the object, method and arguments that made it, for showing it.
    def self.__make(first, last, step, open, from) = __blank.__fill(first, last, step, open, from)
    class << self
      undef_method :new
      def allocate = raise(TypeError, "allocator undefined for #{self}")
    end

    def __fill(first, last, step, open, from)
      @begin = first
      @end = last
      @step = step
      @__open = open
      __setup(from[0], from[1], from[2], {}, nil)
    end

    def exclude_end? = @__open

    # Array#[] looks for this.
    def __seq? = true

    def each(&block)
      return self unless block

      step = @step
      if !(Complex === step) && (Float === @begin || Float === @end || Float === step)
        top = @end.nil? ? (step < 0 ? -Float::INFINITY : Float::INFINITY) : Float(@end)
        Float(@begin).__float_each(top, Float(step), @__open, &block)
        return self
      end
      i = @begin
      if @end.nil?
        while true
          yield i
          i += step
        end
      end
      if step == 0
        yield i while true
      end
      last = i + step * (@end - i).div(step)
      last -= step if @__open && last == @end
      if step < 0
        while i >= last
          yield i
          i += step
        end
      else
        while last >= i
          yield i
          i += step
        end
      end
      self
    end

    def size
      if Float === @begin || Float === @end || Float === @step
        top = @end.nil? ? (@step < 0 ? -Float::INFINITY : Float::INFINITY) : @end.to_f
        return Numeric.__float_steps(@begin.to_f, top, @step.to_f, @__open)
      end
      return Float::INFINITY if @end.nil?

      step = Numeric === @step ? @step : __int(@step)
      return Float::INFINITY if step == 0

      n = (@end - @begin).div(step)
      return 0 if n < 0

      @__open && @begin + step * n == @end ? n : n + 1
    end

    def first(n = (one = true))
      if one
        return nil if @begin.nil?
        return nil if !@end.nil? && (@step > 0 ? @begin > @end : @step < 0 && @begin < @end)

        return @begin
      end
      n = __int(n)
      raise ArgumentError, "attempt to take negative size" if n < 0
      raise ArgumentError, "array size too big" if @end.nil? && n > 1152921504606846975

      __take(n)
    end

    def last(n = (one = true))
      raise RangeError, "cannot get the last element of endless arithmetic sequence" if @end.nil?

      count = (@end - @begin).div(@step)
      return one ? nil : [] if count < 0

      last = @begin + @step * count
      if @__open && last == @end then last -= @step
      else count += 1
      end
      return last if one

      n = __whole(n)
      n = count if n > count
      raise ArgumentError, "negative array size" if n < 0

      from = last - @step * n
      Array.__new(n) { from += @step }
    end

    def ==(other)
      ArithmeticSequence === other && @begin == other.begin && @end == other.end && @step == other.step && @__open == other.exclude_end?
    end
    alias eql? ==
    alias === ==

    def hash = [@__open, @begin, @end, @step].hash

    def inspect
      shown = Range === @__object ? "(#{@__object.inspect})" : @__object.inspect
      "(#{shown}.#{@__name}#{__show_args(@__args)})"
    end
  end

  # A lazy enumerator has a list of steps, which one walker takes each value of the source through.
  class Lazy < Enumerator
    # `name` and `args` are for showing it, and `value` is what the step needs besides its block.
    class Step__
      attr_reader :kind, :block, :value, :name, :args

      def initialize(kind, block, value, name, args)
        @kind = kind
        @block = block
        @value = value
        @name = name
        @args = args
      end

      # The size after this step, or nil when only a walk can tell.
      def size(before)
        case @kind
        when :map, :zip, :zip_lists, :with_index then before
        when :take then before.nil? || (Integer === before && before < @value) ? before : @value
        when :drop then before.nil? ? nil : [before - @value, 0].max
        end
      end
    end

    class Walk__
      def initialize(steps, out)
        @steps = steps
        @out = out
        @state = Array.__new(steps.size)
        @stop = false
      end

      # The last value a step made, which the source's `each` gets back from its block.
      attr_reader :value

      # Take a value through the steps from `i` on. False when the walk is over.
      # `packed` says that the value is several, which a block gets as several.
      def go(i, value, packed)
        steps = @steps
        while i < steps.__size
          @value = value
          step = steps.__at(i)
          case step.kind
          when :map
            value = packed ? step.block.call(*value) : step.block.call(value)
            packed = false
          when :select then return !@stop unless step.block.call(value)
          when :reject then return !@stop if step.block.call(value)
          when :filter_map
            value = packed ? step.block.call(*value) : step.block.call(value)
            return !@stop unless value

            packed = false
          when :take
            left = (@state[i] || step.value) - 1
            @state[i] = left
            @stop = true if left == 0
          when :take_while
            unless packed ? step.block.call(*value) : step.block.call(value)
              @stop = true
              return false
            end
          when :drop
            left = @state[i] || step.value
            if left > 0
              @state[i] = left - 1
              return !@stop
            end
          when :drop_while
            unless @state[i]
              return !@stop if packed ? step.block.call(*value) : step.block.call(value)

              @state[i] = true
            end
          when :flat_map
            value = packed ? step.block.call(*value) : step.block.call(value)
            packed = false
            stop = @stop
            if !(Array === value) && value.respond_to?(:force) && value.respond_to?(:each)
              @stop = false
              value.each { |*x| break unless go(i + 1, x.__size > 1 ? x : x.__at(0), x.__size > 1) }
              @stop ||= stop
              return !@stop
            end
            if (list = __try_array(value))
              @stop = false
              k = 0
              while k < list.__size
                return false unless go(i + 1, list.__at(k), false)

                k += 1
              end
              @stop = stop
              return !@stop
            end
          when :grep
            return !@stop unless step.value.__send__(:===, value)

            if step.block
              value = step.block.call(value)
              packed = false
            end
          when :grep_v
            return !@stop if step.value.__send__(:===, value)

            if step.block
              value = step.block.call(value)
              packed = false
            end
          when :uniq
            key = !step.block ? value : packed ? step.block.call(*value) : step.block.call(value)
            seen = (@state[i] ||= {})
            return !@stop if seen.key?(key)

            seen[key] = true
          when :compact then return !@stop if value.nil?
          when :with_index
            n = @state[i] || step.value
            @state[i] = n + 1
            if step.block
              step.block.call(value, n)
              packed = false
            else
              value = [value, n]
              packed = true
            end
          when :zip_lists
            n = @state[i] || 0
            @state[i] = n + 1
            value = [value, *step.value.map { |list| list.__at(n) }]
          when :zip
            lists = (@state[i] ||= step.value.map(&:to_enum))
            value = [value, *lists.map { |list| Walk__.following(list) }]
            packed = true
          end
          i += 1
        end
        @value = value
        @out << value
        !@stop
      end

      def self.following(list)
        list.next
      rescue StopIteration
        nil
      end
    end

    %i[map collect flat_map collect_concat select find_all filter filter_map reject grep grep_v zip take take_while
       drop drop_while uniq].each do |name|
      alias_method :"_enumerable_#{name}", name
      private :"_enumerable_#{name}"
    end
    alias _enumerable_with_index with_index
    private :_enumerable_with_index

    def self.__over(object, name, args, opts, size) = Lazy.__alloc.__setup(object, name, args, opts, size).__plain(name == :each)

    def initialize(from, size = nil, &block)
      raise ArgumentError, "tried to call lazy new without a block" unless block

      __check_frozen
      __setup(Generator.__new { |out| from.each { |*x| block.call(out, *x) } }, :each, [], {}, size)
      @__from = from
      self
    end

    # Shown without the name of a method.
    def __plain(plain)
      @__plain = plain
      self
    end

    def __with(from, steps)
      @__source = from
      @__steps = steps
      __setup(from, :each, [], {}, nil)
    end

    def each(*args, **opts, &block)
      return super unless @__steps && block && args.empty? && opts.empty?
      return nil if @__steps.any? { |step| step.kind == :take && step.value == 0 }

      walk = Walk__.__new(@__steps, Yielder.__new(&block))
      @__source.each do |*x|
        break unless walk.go(0, x.__size > 1 ? x : x.__at(0), x.__size > 1)

        walk.value
      end
    end

    def size
      return super unless @__steps

      @__steps.inject(@__source.size) { |n, step| step.size(n) }
    end

    def __add(kind, block = nil, value = nil, args = [])
      name = __frame_name
      steps = (@__steps || []) + [Step__.__new(kind, block, value, name, args)]
      Lazy.__alloc.__with(@__steps ? @__source : self, steps)
    end

    def __show
      return __shown("#<#{self.class}: #{(@__from.nil? ? @__object : @__from).inspect}#{":#{@__name}" unless @__plain}#{__show_args(@__args, @__opts)}>") unless @__steps

      @__steps.inject(@__source.inspect) { |text, step| __shown("#<#{self.class}: #{text}:#{step.name}#{__show_args(step.args)}>") }
    end

    def lazy = self
    alias force to_a
    def eager = Enumerator.__for(self, :each, [], {}, -> { size })

    def map(&block)
      raise ArgumentError, "tried to call lazy map without a block" unless block

      __add(:map, block)
    end
    alias collect map

    def flat_map(&block)
      raise ArgumentError, "tried to call lazy flat_map without a block" unless block

      __add(:flat_map, block)
    end
    alias collect_concat flat_map

    def select(&block)
      raise ArgumentError, "tried to call lazy select without a block" unless block

      __add(:select, block)
    end
    alias filter select
    alias find_all select

    def filter_map(&block)
      raise ArgumentError, "tried to call lazy filter_map without a block" unless block

      __add(:filter_map, block)
    end

    def reject(&block)
      raise ArgumentError, "tried to call lazy reject without a block" unless block

      __add(:reject, block)
    end

    def take_while(&block)
      raise ArgumentError, "tried to call lazy take_while without a block" unless block

      __add(:take_while, block)
    end

    def drop_while(&block)
      raise ArgumentError, "tried to call lazy drop_while without a block" unless block

      __add(:drop_while, block)
    end

    def grep(pattern, &block) = __add(:grep, block, pattern, [pattern])
    def grep_v(pattern, &block) = __add(:grep_v, block, pattern, [pattern])
    def compact = __add(:compact)
    def uniq(&block) = __add(:uniq, block)

    def take(n)
      n = __int(n)
      raise ArgumentError, "attempt to take negative size" if n < 0

      __add(:take, nil, n, [n])
    end

    def drop(n)
      n = __int(n)
      raise ArgumentError, "attempt to drop negative size" if n < 0

      __add(:drop, nil, n, [n])
    end

    def with_index(offset = 0, &block)
      offset = 0 if offset.nil?
      __add(:with_index, block, __int(offset), [offset])
    end

    def zip(*others, &block)
      return super if block

      lists = others.map { |other| __try_array(other) || break }
      return __add(:zip_lists, nil, lists, lists) if lists

      others.each do |other|
        raise TypeError, "wrong argument type #{other.class} (must respond to :each)" unless __try_array(other) || other.respond_to?(:each)
      end
      __add(:zip, nil, others, others)
    end

    def chunk(...) = super.lazy
    def slice_before(...) = super.lazy
    def slice_after(...) = super.lazy
    def slice_when(...) = super.lazy
    def chunk_while(...) = super.lazy

    def to_enum(name = :each, *args, **opts, &size)
      special = :"_enumerable_#{name}"
      name = special if Lazy.private_method_defined?(special)
      Lazy.__over(self, name, args, opts, size).__plain(false)
    end
    alias enum_for to_enum
  end
end

module Kernel
  # Whether `each` gives one value at a time, asked from another object.
  def __single? = __yields_one?
end

module Enumerable
  def chain(*others) = Enumerator::Chain.__over(self, *others)
end
