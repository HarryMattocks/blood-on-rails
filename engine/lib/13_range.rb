class Range
  include Enumerable

  def each(&block)
    return __to_enum(:each) { size } unless block

    i = __begin
    to = __end
    if Integer === i && (to.nil? || Integer === to)
      if to.nil?
        while true
          yield i
          i += 1
        end
      elsif __exclude_end?
        while i < to
          yield i
          i += 1
        end
      else
        while i <= to
          yield i
          i += 1
        end
      end
    elsif Symbol === i && (to.nil? || Symbol === to)
      __each_text(i.name, to&.name) { |x| yield x.to_sym }
    elsif (text = __try_string(i)) then __each_text(text, to, &block)
    else __each_next(&block)
    end
    self
  end

  def __each_text(from, to, &block)
    return String.instance_method(:upto).bind_call(from, to, __exclude_end?, &block) unless to.nil?

    if from.match?(/\A[0-9]+\z/)
      n = from.to_i
      while true
        yield n.to_s.rjust(from.size, "0")
        n += 1
      end
    end
    x = String.__new(from)
    until x.empty?
      following = x.succ
      yield x
      x = __to_string(following)
    end
  end

  def __each_next
    x = __begin
    to = __end
    raise TypeError, "can't iterate from #{x.class.__to_s}" unless __responds?(x, :succ)

    if to.nil?
      while true
        yield x
        x = x.succ
      end
    end
    while (order = __order(x, to)) && (__exclude_end? ? order < 0 : order <= 0)
      yield x
      break if order == 0

      x = x.succ
    end
  end

  # Below 0, 0 or above 0, or nil for two values that do not compare.
  def __order(x, y)
    r = x <=> y
    r.nil? ? nil : __sign(r, x, y)
  end

  def reverse_each(&block)
    return __to_enum(:reverse_each) { size } unless block

    from = __begin
    i = __end
    raise TypeError, "can't iterate from #{i.class}" if i.nil?
    return super unless Integer === i && (from.nil? || Integer === from)

    i -= 1 if __exclude_end?
    if from.nil?
      while true
        yield i
        i -= 1
      end
    end
    while i >= from
      yield i
      i -= 1
    end
    self
  end

  def step(n = (none = true; 1), &block)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1)" if none && __called == :%

    from = __begin
    to = __end
    unless block
      args = none ? [] : [n]
      n = Integer.__int(n) unless Numeric === n
      raise ArgumentError, "step can't be 0" if n == 0

      if Numeric === from ? to.nil? || Numeric === to : from.nil? && Numeric === to
        return Enumerator::ArithmeticSequence.__make(from, to, n, __exclude_end?, [self, __called, args])
      end

      return __to_enum(__called, *args) do |*given|
        by = given.empty? ? 1 : __step(given[0])
        Numeric === from && Numeric === to ? from.__interval(to, by, __exclude_end?) : nil
      end
    end
    n = __step(n)
    if Integer === from && Integer === n && (to.nil? || Integer === to)
      to -= 1 if to && __exclude_end?
      while to.nil? || from <= to
        yield from
        from += n
      end
    elsif Symbol === from && (to.nil? || Symbol === to) then __every(n, block) { |out| __each_text(from.name, to&.name) { |x| out.call(x.to_sym) } }
    elsif Float === from || Float === to || Float === n
      # What is not a number is refused.
      __float(from).__float_each(to.nil? ? Float::INFINITY : __float(to), __float(n), __exclude_end?, &block)
    elsif Numeric === from || __like_int?(from) || __like_int?(to)
      x = from
      i = 0
      while to.nil? || (__exclude_end? ? x < to : x <= to)
        yield x
        i += 1
        x = from + i * n
      end
    elsif (text = __try_string(from)) then __every(n, block) { |out| __each_text(text, to, &out) }
    else __every(n, block) { |out| __each_next(&out) }
    end
    self
  end
  alias % step

  def __step(n)
    n = Integer.__int(n) unless Numeric === n
    order = __order(n, 0) || __compare(n, 0)
    raise ArgumentError, "step can't be negative" if order < 0
    raise ArgumentError, "step can't be 0" if order == 0

    n
  end

  def __float(x)
    case x
    when nil, true, false then raise TypeError, "no implicit conversion to float from #{x.inspect}"
    when String then raise TypeError, "no implicit conversion to float from string"
    else Float(x)
    end
  end

  def __like_int?(value) = !value.nil? && value.respond_to?(:to_int, true) && Integer === value.to_int

  def __integer?(value) = Integer === value || (value.respond_to?(:integer?) && value.integer?)

  # Give the block the first of every `n` values.
  def __every(n, block)
    left = 1
    yield(proc do |x|
      left -= 1
      if left == 0
        left = n
        block.call(x)
      end
    end)
  end

  def size
    from = __begin
    to = __end
    if Numeric === from
      return from.__interval(to, 1, __exclude_end?) if Numeric === to
      return Float::INFINITY if to.nil?
    elsif from.nil? && Numeric === to then return Float::INFINITY
    end
    nil
  end

  def count(*args, &)
    return super if !args.empty? || block_given?
    return Float::INFINITY if __begin.nil? || __end.nil?

    (Integer === __begin && __size) || super
  end

  def first(*args)
    raise RangeError, "cannot get the first element of beginless range" if __begin.nil?

    args.empty? ? __begin : __first(*args)
  end

  def __first(n)
    n = __int(n)
    raise ArgumentError, "negative array size (or size too big)" if n < 0

    out = []
    return out if n == 0

    each do |x|
      out << x
      break if out.__size == n
    end
    out
  end

  def last(*args)
    from = __begin
    to = __end
    raise RangeError, "cannot get the last element of endless range" if to.nil?
    return to if args.empty?
    return Array(self).__last(*args) unless Integer === from && Integer === to && Range.__as_made?(:each)

    __last(from, __exclude_end? ? to - 1 : to, *args)
  end

  def __last(from, to, *args)
    # Of nothing there is no last, however many are asked for.
    return [] if to < from
    raise ArgumentError, "wrong number of arguments (given #{args.__size}, expected 1)" unless args.__size == 1

    n = __int(args.__at(0))
    raise ArgumentError, "negative array size" if n < 0

    from = to - n + 1 if n < to - from + 1
    (from..to).to_a
  end

  def min(*args, &block)
    raise RangeError, "cannot get the minimum of beginless range" if __begin.nil?

    if block
      raise RangeError, "cannot get the minimum of endless range with custom comparison method" if __end.nil?

      return super
    end
    return __first(*args) unless args.empty?
    return __begin if __end.nil?

    order = __compare(__begin, __end)
    order > 0 || (order == 0 && __exclude_end?) ? nil : __begin
  end

  def max(*args, &block)
    from = __begin
    to = __end
    raise RangeError, "cannot get the maximum of endless range" if to.nil?

    if block || !args.empty? || (__exclude_end? && !(Numeric === to))
      raise RangeError, "cannot get the maximum of beginless range with custom comparison method" if from.nil?

      return super
    end
    order = from.nil? ? -1 : __compare(from, to)
    return nil if order > 0
    return to unless __exclude_end?
    raise TypeError, "cannot exclude non Integer end value" unless Integer === to
    return nil if order == 0
    raise TypeError, "cannot exclude end value with non Integer begin value" unless Integer === from

    to - 1
  end

  def minmax(&) = block_given? ? super : [min, max]

  def __to_a
    out = []
    each { |*x| out << (x.__size > 1 ? x : x.__at(0)) }
    out
  end

  def __include(value)
    from = __begin
    to = __end
    return __cover?(value) if __like_int?(from) || __like_int?(to)

    if String === from && String === to
      value = __try_string(value)
      return false if value.nil?

      if from.bytesize == 1 && to.bytesize == 1 && from.ascii_only? && to.ascii_only?
        return false unless value.bytesize == 1
        return from <= value && (__exclude_end? ? value < to : value <= to) if value.ascii_only?
      end
      from.upto(to, __exclude_end?) { |x| return true if x == value }
      return false
    end
    return true if from.nil? && to.nil? && (Numeric === value || (defined?(Time) && Time === value))
    raise TypeError, "cannot determine inclusion in beginless/endless ranges" if from.nil? || to.nil?

    Enumerable.instance_method(:include?).bind_call(self, value)
  end

  def __cover_range(other)
    from = __begin
    to = __end
    first = other.__begin
    last = other.__end
    return false if (to && last.nil?) || (from && first.nil?)
    return false if !first.nil? && !last.nil? && ((order = __order(first, last)).nil? || order > (other.__exclude_end? ? -1 : 0))
    return false unless first.nil? || self === first

    order = to.nil? ? (last.nil? ? 0 : 1) : __order(to, last)
    return false if order.nil?
    return order >= 0 if __exclude_end? == other.__exclude_end?
    return order > 0 if __exclude_end?
    return true if order >= 0

    top = begin
      other.max
    rescue TypeError
      nil
    end
    !top.nil? && !(order = __order(to, top)).nil? && order >= 0
  end

  def overlap?(other)
    raise TypeError, "wrong argument type #{other.class.__to_s} (expected Range)" unless Range === other

    from = __begin
    first = other.__begin
    return false if __empty?(from, other.__end, other.__exclude_end?) || __empty?(first, __end, __exclude_end?)

    if !from.nil? && !first.nil?
      order = __order(from, first)
      return false if order.nil?
      return true if order == 0
    elsif from.nil? && first.nil? then return !(__end <=> other.__end).nil?
    end
    !__empty?(from, __end, __exclude_end?) && !__empty?(first, other.__end, other.__exclude_end?)
  end

  def __empty?(from, to, open)
    return false if from.nil? || to.nil?

    order = __order(from, to)
    order.nil? || order > 0 || (open && order == 0)
  end

  def bsearch(&block)
    from = __begin
    to = __end
    if Float === from || Float === to
      return __to_enum(:bsearch) unless block

      low = Range.__place(from.nil? ? -Float::INFINITY : Float(from))
      high = Range.__place(to.nil? ? Float::INFINITY : Float(to))
      return __bsearch(low, __exclude_end? ? high : high + 1) do |i|
        x = Range.__at_place(i)
        [x, yield(x)]
      end
    end
    unless __integer?(from) ? to.nil? || __integer?(to) : from.nil? && __integer?(to)
      raise TypeError, "can't do binary search for #{from.class}"
    end
    return __to_enum(:bsearch) unless block

    open = __exclude_end?
    reach = 1
    if to.nil?
      while true
        middle = from + reach
        way = __way(yield(middle))
        return middle if way == 0

        if way < 0
          to = middle
          open = false
          break
        end
        reach *= 2
        from = middle
      end
    elsif from.nil?
      while true
        middle = to - reach
        way = __way(yield(middle))
        return middle if way == 0

        if way > 0
          from = middle
          open = false
          break
        end
        reach *= 2
        to = middle
      end
    end
    to = to.to_int
    __bsearch(from.to_int, open ? to : to + 1) { |i| [i, yield(i)] }
  end

  # Search from `low` up to but without `high`. The block gives a place's value and what the caller's block says of it.
  def __bsearch(low, high)
    found = nil
    low -= 1
    while low + 1 < high
      middle = (low + high).div(2)
      value, said = yield(middle)
      way = __way(said)
      return value if way == 0

      if way < 0
        found = value if true.equal?(said)
        high = middle
      else low = middle
      end
    end
    found
  end

  # Whether to look lower (-1), higher (1) or no further (0).
  def __way(said)
    return -1 if true.equal?(said)
    return 1 unless said
    raise TypeError, "wrong argument type #{said.class} (must be numeric, true, false or nil)" unless Numeric === said

    __order(said, 0) || __compare(said, 0)
  end
end
