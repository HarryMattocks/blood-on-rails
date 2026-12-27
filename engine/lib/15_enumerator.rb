class Enumerator
  include Enumerable

  class Yielder
    def initialize(&block) = @__block = block
    def yield(*args) = @__block.call(*args)

    def <<(value)
      @__block.call(value)
      self
    end

    def to_proc = ->(*args) { self.yield(*args) }
  end

  # What Enumerator.new { |y| ... } walks over.
  class Generator
    include Enumerable

    def initialize(&block) = @__block = block
    def each(*args, &block) = @__block.call(Yielder.new(&block), *args)
  end

  def self.__for(object, name, args, opts, size)
    made = allocate
    made.__setup(object, name, args, opts, size)
    made
  end

  def self.produce(first = (none = true), &block)
    raise ArgumentError, "no block given" unless block

    new(Float::INFINITY) do |out|
      value = none ? block.call : first
      while true
        out << value
        value = block.call(value)
      end
    rescue StopIteration
      nil
    end
  end

  def self.product(*lists, &block)
    made = Product.new(*lists)
    block ? made.each(&block) : made
  end

  def initialize(size = nil, &block)
    raise ArgumentError, "no block given" unless block

    __setup(Generator.new(&block), :each, [], {}, size)
  end

  def __setup(object, name, args, opts, size)
    @__object = object
    @__name = name
    @__args = args
    @__opts = opts
    @__size = size
    self
  end

  def initialize_copy(other)
    raise TypeError, "can't copy execution context" if other.instance_variable_get(:@__fiber)

    super
  end

  def each(*args, &block)
    unless block
      return self if args.empty?

      return Enumerator.__for(@__object, @__name, @__args + args, @__opts, @__size)
    end
    @__object.__send__(@__name, *@__args, *args, **@__opts, &block)
  end

  def size = Proc === @__size ? @__object.instance_exec(*@__args, &@__size) : @__size

  def with_index(offset = 0)
    offset = offset.nil? ? 0 : offset.to_int
    return to_enum(:with_index, offset) { size } unless block_given?

    i = offset - 1
    each { |*x| yield Enumerable.__one(x), i += 1 }
  end

  def each_with_index(&) = block_given? ? with_index(0, &) : to_enum(:each_with_index) { size }

  def with_object(memo)
    return to_enum(:with_object, memo) { size } unless block_given?

    each { |*x| yield Enumerable.__one(x), memo }
    memo
  end
  alias each_with_object with_object

  def +(other) = Chain.new(self, other)

  def inspect
    return "#<#{self.class}: uninitialized>" unless @__name

    args = @__args.map(&:inspect) + @__opts.map { |k, v| "#{k}: #{v.inspect}" }
    "#<#{self.class}: #{@__object.inspect}:#{@__name}#{"(#{args.join(", ")})" unless args.empty?}>"
  end
  alias to_s inspect

  def next_values
    __fill
    raise @__stop if @__ahead.equal?(DONE)

    found = @__ahead
    @__ahead = nil
    found
  end

  def next = Enumerable.__one(next_values)

  def peek_values
    __fill
    raise @__stop if @__ahead.equal?(DONE)

    @__ahead
  end

  def peek = Enumerable.__one(peek_values)

  DONE = Object.new
  private_constant :DONE

  def __fill
    return if @__ahead

    @__fiber ||= Fiber.new do
      result = each do |*x|
        Fiber.yield(x)
        fed = @__fed
        @__fed = nil
        fed&.first
      end
      @__stop = StopIteration.new("iteration reached an end")
      @__stop.__result = result
      DONE
    end
    @__ahead = @__fiber.resume
  end

  def feed(value)
    raise TypeError, "feed value already set" if @__fed

    @__fed = [value]
    nil
  end

  def rewind
    @__object.rewind if @__object.respond_to?(:rewind)
    @__fiber = @__ahead = @__stop = @__fed = nil
    self
  end

  class Chain < Enumerator
    def initialize(*parts) = @__parts = parts

    def each(*args, &block)
      return args.empty? ? self : to_enum(:each, *args) unless block

      @__parts.each { |part| part.each(*args, &block) }
      self
    end

    def size
      total = 0
      @__parts.each do |part|
        n = part.size
        return n if n.nil? || (Float === n && n.infinite?)

        total += n
      end
      total
    end

    def rewind
      @__parts.reverse_each { |part| part.rewind if part.respond_to?(:rewind) }
      self
    end

    def +(other) = Chain.new(self, other)
    def inspect = "#<Enumerator::Chain: [#{@__parts.map(&:inspect).join(", ")}]>"
  end

  class Product < Enumerator
    def initialize(*lists) = @__lists = lists

    def each(&block)
      return self unless block

      __walk(0, [], &block)
      self
    end

    def __walk(at, row, &block)
      return yield(row.dup) if at == @__lists.size

      @__lists[at].each_entry { |x| __walk(at + 1, row + [x], &block) }
    end

    def size = @__lists.inject(1) { |n, list| (s = list.size) ? n * s : (return nil) }
    def rewind = @__lists.reverse_each { |list| list.rewind if list.respond_to?(:rewind) }.then { self }
    def inspect = "#<Enumerator::Product: #{@__lists.inspect}>"
  end

  class ArithmeticSequence < Enumerator
    attr_reader :begin, :end, :step

    def initialize(first, last, step, open, from)
      @begin = first
      @end = last
      @step = step
      @__open = open
      @__from = from
      __setup(self, :each, [], {}, nil)
    end

    def exclude_end? = @__open

    def each(&block)
      return self unless block

      @begin.__steps(@end, @step, @__open, &block)
      self
    end

    def size
      if [@begin, @end, @step].any?(Float)
        return Numeric.__float_steps(@begin.to_f, @end.nil? ? (@step < 0 ? -Float::INFINITY : Float::INFINITY) : @end.to_f, @step.to_f, @__open)
      end
      return Float::INFINITY if @end.nil?

      n = (@end - @begin).div(@step)
      n -= 1 if @__open && @begin + n * @step == @end
      n < 0 ? 0 : n + 1
    end

    def last(n = (one = true))
      raise RangeError, "cannot get the last element of endless arithmetic sequence" if @end.nil?

      all = to_a
      one ? all.last : all.last(n)
    end

    def ==(other) = ArithmeticSequence === other && @begin == other.begin && @end == other.end && @step == other.step && @__open == other.exclude_end?
    alias eql? ==
    alias === ==
    def hash = [@begin, @end, @step, @__open].hash

    def inspect
      object, name, args = @__from
      args = args.flat_map { |a| Hash === a ? a.map { |k, v| "#{k}: #{v.inspect}" } : [a.inspect] }
      "(#{Range === object ? "(#{object.inspect})" : object.inspect}.#{name}#{"(#{args.join(", ")})" unless args.empty?})"
    end
    alias to_s inspect
  end

  class Lazy < Enumerator
    def initialize(from, size = nil, &block)
      raise ArgumentError, "tried to call lazy new without a block" unless block

      @__from = from
      @__step = block
      __setup(from, :each, [], {}, size)
    end

    def each(*args, &block)
      return self unless block

      out = Yielder.new(&block)
      step = @__step
      @__from.each(*args) { |*x| step.call(out, *x) }
      self
    end

    def size = Proc === @__size ? @__size.call : @__size
    def lazy = self
    def force(*args) = to_a(*args)
    def eager = Enumerator.new(size) { |out| each { |*x| out.yield(*x) } }

    def __then(size = nil, &step) = Lazy.new(self, size, &step)

    def __need(block) = block || raise(ArgumentError, "tried to call lazy #{__callee__} without a block")

    def map(&block)
      raise ArgumentError, "tried to call lazy map without a block" unless block

      __then(size) { |out, *x| out << block.call(*x) }
    end
    alias collect map

    def select(&block)
      raise ArgumentError, "tried to call lazy select without a block" unless block

      __then { |out, *x| x = Enumerable.__one(x); out << x if block.call(x) }
    end
    alias filter select

    def reject(&block)
      raise ArgumentError, "tried to call lazy reject without a block" unless block

      __then { |out, *x| x = Enumerable.__one(x); out << x unless block.call(x) }
    end

    def filter_map(&block) = __then { |out, *x| (r = block.call(*x)) && out << r }
    def compact = __then { |out, *x| x = Enumerable.__one(x); out << x unless x.nil? }

    def flat_map(&block)
      raise ArgumentError, "tried to call lazy flat_map without a block" unless block

      __then do |out, *x|
        r = block.call(*x)
        if Array === r || r.respond_to?(:force) && r.respond_to?(:each) then r.each { |y| out << y }
        else out << r
        end
      end
    end
    alias collect_concat flat_map

    # A step that keeps state gets fresh state on each walk.
    def __stateful(size = nil, &walk)
      from = self
      Lazy.new(Enumerator.new { |out| walk.call(from, out) }, size) { |out, *x| out.yield(*x) }
    end

    def take(n)
      raise ArgumentError, "attempt to take negative size" if n < 0

      __stateful(size && [size, n].min) do |from, out|
        i = 0
        from.each { |*x| out.yield(*x); break if (i += 1) >= n } if n > 0
      end
    end

    def first(n = (one = true)) = one ? (each { |*x| return Enumerable.__one(x) } && nil) : take(n).to_a
    def take_while(&block) = __stateful { |from, out| from.each { |*x| block.call(*x) ? out.yield(*x) : break } }

    def drop(n)
      raise ArgumentError, "attempt to drop negative size" if n < 0

      __stateful(size && [size - n, 0].max) do |from, out|
        i = 0
        from.each { |*x| (i += 1) > n && out.yield(*x) }
      end
    end

    def drop_while(&block)
      __stateful do |from, out|
        dropping = true
        from.each { |*x| (dropping &&= block.call(*x)) || out.yield(*x) }
      end
    end

    def with_index(offset = 0, &block)
      __stateful(size) do |from, out|
        i = (offset || 0) - 1
        from.each do |*x|
          x = Enumerable.__one(x)
          i += 1
          if block
            block.call(x, i)
            out << x
          else out << [x, i]
          end
        end
      end
    end
    alias each_with_index with_index

    def uniq(&block)
      __stateful do |from, out|
        seen = {}
        from.each do |*x|
          x = Enumerable.__one(x)
          key = block ? block.call(x) : x
          next if seen.key?(key)

          seen[key] = true
          out << x
        end
      end
    end

    def zip(*others, &block)
      return super if block

      __stateful(size) do |from, out|
        lists = others.map { |o| Array === o ? o.each_entry : o.each_entry }
        from.each do |*x|
          out << [Enumerable.__one(x), *lists.map { |l| l.next rescue nil }]
        end
      end
    end

    def tap_each(&block) = __then(size) { |out, *x| block.call(*x); out.yield(*x) }
    def grep(pattern, &block) = __then { |out, *x| x = Enumerable.__one(x); out << (block ? block.call(x) : x) if pattern === x }
    def grep_v(pattern, &block) = __then { |out, *x| x = Enumerable.__one(x); out << (block ? block.call(x) : x) unless pattern === x }

    %i[slice_before slice_after slice_when chunk_while chunk].each do |name|
      define_method(name) { |*args, &block| super(*args, &block).lazy }
    end

    def to_enum(name = :each, *args, **opts, &size)
      from = self
      Lazy.new(Enumerator.__for(from, name, args, opts, size)) { |out, *x| out.yield(*x) }
    end
    alias enum_for to_enum

    def inspect = "#<Enumerator::Lazy: #{@__from.inspect}>"
  end
end
