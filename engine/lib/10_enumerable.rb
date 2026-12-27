module Comparable
  def ==(other)
    return true if equal?(other)

    r = (self <=> other)
    r.nil? ? false : r == 0
  end

  def __cmp(other)
    r = (self <=> other)
    raise ArgumentError, "comparison of #{self.class} with #{Comparable.__what(other)} failed" if r.nil?

    r
  end

  def self.__what(value)
    case value
    when nil, true, false, Integer, Float then value.inspect
    else value.class.to_s
    end
  end

  def <(other) = __cmp(other) < 0
  def <=(other) = __cmp(other) <= 0
  def >(other) = __cmp(other) > 0
  def >=(other) = __cmp(other) >= 0
  def between?(low, high) = !(self < low) && !(self > high)

  def clamp(low, high = (range = true))
    if range
      raise TypeError, "wrong argument type #{low.class} (expected Range)" unless Range === low
      raise ArgumentError, "cannot clamp with an exclusive range" if low.exclude_end? && !low.end.nil?

      low, high = low.begin, low.end
    end
    raise ArgumentError, "min argument must be less than or equal to max argument" if !low.nil? && !high.nil? && (low <=> high) > 0
    return low if !low.nil? && (self <=> low) < 0
    return high if !high.nil? && (self <=> high) > 0

    self
  end
end

module Enumerable
  # Methods below see a yield of several values as one array, as CRuby does, with |*x| and __one.
  def self.__one(args) = args.__size > 1 ? args : args.__at(0)

  def self.__count(n)
    n = n.to_int unless Integer === n
    n
  rescue NoMethodError
    raise TypeError, "no implicit conversion of #{n.nil? ? "nil" : n.class} into Integer"
  end

  def __size_or_nil = respond_to?(:size) ? size : nil

  def to_a(*args, **opts)
    out = []
    each(*args, **opts) { |*x| out << Enumerable.__one(x) }
    out
  end
  alias entries to_a

  def map
    return to_enum(:map) { __size_or_nil } unless block_given?

    out = []
    each { |*x| out << yield(*x) }
    out
  end
  alias collect map

  def flat_map
    return to_enum(:flat_map) { __size_or_nil } unless block_given?

    out = []
    each do |*x|
      r = yield(*x)
      list = Array === r ? r : (r.respond_to?(:to_ary) ? r.to_ary : nil)
      list ? out.concat(list) : out << r
    end
    out
  end
  alias collect_concat flat_map

  def select
    return to_enum(:select) { __size_or_nil } unless block_given?

    out = []
    each { |*x| x = Enumerable.__one(x); out << x if yield(x) }
    out
  end
  alias filter select

  def filter_map
    return to_enum(:filter_map) { __size_or_nil } unless block_given?

    out = []
    each { |*x| (r = yield(*x)) && out << r }
    out
  end

  def reject
    return to_enum(:reject) { __size_or_nil } unless block_given?

    out = []
    each { |*x| x = Enumerable.__one(x); out << x unless yield(x) }
    out
  end

  def find(if_none = nil)
    return to_enum(:find, if_none) unless block_given?

    each { |*x| x = Enumerable.__one(x); return x if yield(x) }
    if_none&.call
  end
  alias detect find

  def find_index(value = (none = true))
    return to_enum(:find_index) if none && !block_given?

    i = 0
    each do |*x|
      x = Enumerable.__one(x)
      return i if none ? yield(x) : x == value

      i += 1
    end
    nil
  end

  def find_all(&) = block_given? ? select(&) : to_enum(:find_all) { __size_or_nil }

  def each_with_index(*args)
    return to_enum(:each_with_index, *args) { __size_or_nil } unless block_given?

    i = 0
    each(*args) { |*x| yield Enumerable.__one(x), i; i += 1 }
    self
  end

  def each_with_object(memo)
    return to_enum(:each_with_object, memo) { __size_or_nil } unless block_given?

    each { |*x| yield Enumerable.__one(x), memo }
    memo
  end

  def each_entry(*args)
    return to_enum(:each_entry, *args) { __size_or_nil } unless block_given?

    each(*args) { |*x| yield Enumerable.__one(x) }
    self
  end

  def reverse_each(&block)
    return to_enum(:reverse_each) { __size_or_nil } unless block

    to_a.reverse_each(&block)
    self
  end

  def inject(init = (no_init = true), op = (no_op = true; nil))
    if no_op && !no_init && !block_given?
      op = init
      no_init = true
      no_op = false
    end
    raise LocalJumpError, "no block given" if no_op && !block_given?

    memo = no_init ? nil : init
    first = no_init
    op = op.to_sym if String === op
    each do |*x|
      x = Enumerable.__one(x)
      if first
        memo = x
        first = false
      else
        memo = no_op ? yield(memo, x) : memo.__send__(op, x)
      end
    end
    memo
  end
  alias reduce inject

  def sum(init = 0)
    total = init
    lost = 0.0
    float = false
    each do |*x|
      x = block_given? ? yield(*x) : Enumerable.__one(x)
      if float && (Float === x || Integer === x)
        # Kahan-Babuska, as CRuby, so long sums of floats come out the same.
        x = x.to_f
        if !x.finite? || !total.finite?
          total += x
          next
        end
        t = total + x
        lost += total.abs >= x.abs ? (total - t) + x : (x - t) + total
        total = t
      elsif Float === x && (Float === total || Integer === total) && !float
        float = true
        a = total.to_f
        total = a
        redo
      elsif float
        total = (total + lost) + x
        float = false
        lost = 0.0
      else
        total += x
        float = false
      end
    end
    float && total.finite? ? total + lost : total
  end

  def count(value = (none = true))
    n = 0
    if !none then each { |*x| n += 1 if Enumerable.__one(x) == value }
    elsif block_given? then each { |*x| n += 1 if yield(*x) }
    else each { |*| n += 1 }
    end
    n
  end

  def first(n = (one = true))
    if one
      each { |*x| return Enumerable.__one(x) }
      return nil
    end
    take(n)
  end

  def take(n)
    n = Enumerable.__count(n)
    raise ArgumentError, "attempt to take negative size" if n < 0

    out = []
    return out if n == 0

    each { |*x| out << Enumerable.__one(x); break if out.__size >= n }
    out
  end

  def take_while
    return to_enum(:take_while) unless block_given?

    out = []
    each { |*x| break unless yield(*x); out << Enumerable.__one(x) }
    out
  end

  def drop(n)
    n = Enumerable.__count(n)
    raise ArgumentError, "attempt to drop negative size" if n < 0

    out = []
    i = 0
    each { |*x| out << Enumerable.__one(x) if i >= n; i += 1 }
    out
  end

  def drop_while
    return to_enum(:drop_while) unless block_given?

    out = []
    dropping = true
    each { |*x| dropping &&= yield(*x); out << Enumerable.__one(x) unless dropping }
    out
  end

  def include?(value)
    each { |*x| return true if Enumerable.__one(x) == value }
    false
  end
  alias member? include?

  def all?(pattern = (none = true))
    if !none then each { |*x| return false unless pattern === Enumerable.__one(x) }
    elsif block_given? then each { |*x| return false unless yield(*x) }
    else each { |*x| return false unless Enumerable.__one(x) }
    end
    true
  end

  def any?(pattern = (none = true))
    if !none then each { |*x| return true if pattern === Enumerable.__one(x) }
    elsif block_given? then each { |*x| return true if yield(*x) }
    else each { |*x| return true if Enumerable.__one(x) }
    end
    false
  end

  def none?(pattern = (none = true))
    if !none then each { |*x| return false if pattern === Enumerable.__one(x) }
    elsif block_given? then each { |*x| return false if yield(*x) }
    else each { |*x| return false if Enumerable.__one(x) }
    end
    true
  end

  def one?(pattern = (none = true))
    n = 0
    each do |*x|
      hit = !none ? pattern === Enumerable.__one(x) : (block_given? ? yield(*x) : Enumerable.__one(x))
      return false if hit && (n += 1) > 1
    end
    n == 1
  end

  def sort(&) = to_a.sort(&)

  def sort_by
    return to_enum(:sort_by) { __size_or_nil } unless block_given?

    pairs = []
    each { |*x| x = Enumerable.__one(x); pairs << [yield(x), x] }
    pairs.__sort(->(a, b) { a.__at(0) <=> b.__at(0) || raise(ArgumentError, "comparison of #{a.__at(0).class} with #{Comparable.__what(b.__at(0))} failed") }).map { |pair| pair.__at(1) }
  end

  def min(n = (one = true; nil), &block)
    return __least(n, block) { |list| list } unless one || n.nil?

    __extreme(-1, block)
  end

  def max(n = (one = true; nil), &block)
    return __least(n, block) { |list| list.reverse } unless one || n.nil?

    __extreme(1, block)
  end

  def __least(n, block)
    raise ArgumentError, "negative size (#{n})" if n < 0

    yield(block ? sort(&block) : sort).first(n)
  end

  def __extreme(want, block)
    best = nil
    first = true
    each do |*x|
      x = Enumerable.__one(x)
      if first
        best = x
        first = false
      else
        order = block ? block.call(x, best) : (x <=> best)
        raise ArgumentError, "comparison of #{x.class} with #{Comparable.__what(best)} failed" if order.nil?

        best = x if want < 0 ? order < 0 : order > 0
      end
    end
    best
  end

  def minmax(&) = [min(&), max(&)]

  def min_by(n = nil, &block)
    return to_enum(:min_by, *n) { __size_or_nil } unless block
    return sort_by(&block).first(n) if n

    best = key = nil
    first = true
    each do |*x|
      x = Enumerable.__one(x)
      k = yield(x)
      best, key, first = x, k, false if first || (k <=> key) < 0
    end
    best
  end

  def max_by(n = nil, &block)
    return to_enum(:max_by, *n) { __size_or_nil } unless block
    return sort_by(&block).reverse.first(n) if n

    best = key = nil
    first = true
    each do |*x|
      x = Enumerable.__one(x)
      k = yield(x)
      best, key, first = x, k, false if first || (k <=> key) > 0
    end
    best
  end

  def minmax_by(&block) = block ? [min_by(&block), max_by(&block)] : to_enum(:minmax_by) { __size_or_nil }

  def group_by
    return to_enum(:group_by) { __size_or_nil } unless block_given?

    out = {}
    each { |*x| x = Enumerable.__one(x); (out[yield(x)] ||= []) << x }
    out
  end

  def partition
    return to_enum(:partition) { __size_or_nil } unless block_given?

    yes = []
    no = []
    each { |*x| x = Enumerable.__one(x); (yield(x) ? yes : no) << x }
    [yes, no]
  end

  def tally(into = nil)
    raise FrozenError, "can't modify frozen #{into.class}: #{into.inspect}" if into&.frozen?

    out = into || {}
    each do |*x|
      x = Enumerable.__one(x)
      seen = out.fetch(x, 0)
      raise TypeError, "wrong argument type #{seen.class} (expected Integer)" unless Integer === seen

      out[x] = seen + 1
    end
    out
  end

  def tally_by(&) = block_given? ? map(&).tally : to_enum(:tally_by)

  def to_h(*args)
    out = {}
    each(*args) do |*x|
      x = block_given? ? yield(*x) : Enumerable.__one(x)
      out.__add_pair(x)
    end
    out
  end

  def to_set(klass = Set, *args, &) = klass.new(self, *args, &)

  def uniq
    seen = {}
    out = []
    each do |*x|
      x = Enumerable.__one(x)
      key = block_given? ? yield(x) : x
      next if seen.key?(key)

      seen[key] = true
      out << x
    end
    out
  end

  def zip(*others)
    others = others.map { |o| Array === o ? o : (o.respond_to?(:to_ary) ? o.to_ary : (o.respond_to?(:each) ? o.to_enum(:each).to_a : raise(TypeError, "wrong argument type #{o.class} (must respond to :each)"))) }
    out = block_given? ? nil : []
    i = 0
    each do |*x|
      row = [Enumerable.__one(x), *others.map { |o| o[i] }]
      out ? out << row : yield(row)
      i += 1
    end
    out
  end

  def each_slice(n)
    n = Enumerable.__count(n)
    raise ArgumentError, "invalid slice size" if n <= 0
    return to_enum(:each_slice, n) { (s = __size_or_nil) && (s + n - 1) / n } unless block_given?

    part = []
    each do |*x|
      part << Enumerable.__one(x)
      if part.__size == n
        yield part
        part = []
      end
    end
    yield part unless part.empty?
    self
  end

  def each_cons(n)
    n = Enumerable.__count(n)
    raise ArgumentError, "invalid size" if n <= 0
    return to_enum(:each_cons, n) { (s = __size_or_nil) && [s - n + 1, 0].max } unless block_given?

    part = []
    each do |*x|
      part.shift if part.__size == n
      part << Enumerable.__one(x)
      yield part.dup if part.__size == n
    end
    self
  end

  def cycle(n = nil)
    return to_enum(:cycle, *n) { (s = __size_or_nil) && (s == 0 ? 0 : n ? s * [n, 0].max : Float::INFINITY) } unless block_given?

    unless n.nil?
      n = Enumerable.__count(n)
      return nil if n <= 0
    end
    seen = []
    each { |*x| x = Enumerable.__one(x); seen << x; yield x }
    return nil if seen.empty?

    if n
      (n - 1).times { seen.each { |x| yield x } }
    else
      seen.each { |x| yield x } while true
    end
    nil
  end

  def chunk_while(&block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    slice_when { |a, b| !block.call(a, b) }
  end

  def slice_when(&block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    from = self
    Enumerator.new do |out|
      part = nil
      last = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        if part.nil? then part = [x]
        elsif block.call(last, x)
          out << part
          part = [x]
        else part << x
        end
        last = x
      end
      out << part if part
    end
  end

  def slice_before(pattern = (none = true), &block)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1)" if none && !block

    from = self
    Enumerator.new do |out|
      part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        if part && (none ? block.call(x) : pattern === x)
          out << part
          part = [x]
        else (part ||= []) << x
        end
      end
      out << part if part
    end
  end

  def slice_after(pattern = (none = true), &block)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1)" if none && !block

    from = self
    Enumerator.new do |out|
      part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        (part ||= []) << x
        if none ? block.call(x) : pattern === x
          out << part
          part = nil
        end
      end
      out << part if part
    end
  end

  def chunk(&block)
    return to_enum(:chunk) { __size_or_nil } unless block

    from = self
    Enumerator.new do |out|
      key = part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        k = block.call(x)
        case k
        when nil, :_separator
          out << [key, part] if part
          part = nil
        when :_alone
          out << [key, part] if part
          out << [:_alone, [x]]
          part = nil
        else
          raise RuntimeError, "symbols beginning with an underscore are reserved" if Symbol === k && k.start_with?("_")

          if part && key == k then part << x
          else
            out << [key, part] if part
            key = k
            part = [x]
          end
        end
      end
      out << [key, part] if part
    end
  end

  def compact = reject(&:nil?)
  def grep(pattern) = each_with_object([]) { |x, out| out << (block_given? ? yield(x) : x) if pattern === x }
  def grep_v(pattern) = each_with_object([]) { |x, out| out << (block_given? ? yield(x) : x) unless pattern === x }
  def lazy = Enumerator::Lazy.new(self, __size_or_nil) { |out, *x| out.yield(*x) }
end
