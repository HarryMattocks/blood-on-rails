class Range
  include Enumerable

  def each(&block)
    return to_enum(:each) { size } unless block

    i = self.begin
    to = self.end
    if Integer === i && (to.nil? || Integer === to)
      if to.nil?
        while true
          yield i
          i += 1
        end
      elsif exclude_end?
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
    return from.upto(to, exclude_end?, &block) unless to.nil?

    if from.match?(/\A[0-9]+\z/)
      n = from.to_i
      while true
        yield n.to_s.rjust(from.size, "0")
        n += 1
      end
    end
    x = String.new(from)
    until x.empty?
      following = x.succ
      yield x
      x = __to_string(following)
    end
  end

  def __each_next
    x = self.begin
    to = self.end
    raise TypeError, "can't iterate from #{x.class}" unless x.respond_to?(:succ)

    if to.nil?
      while true
        yield x
        x = x.succ
      end
    end
    while (order = __order(x, to)) && (exclude_end? ? order < 0 : order <= 0)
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
    return to_enum(:reverse_each) { size } unless block

    from = self.begin
    i = self.end
    raise TypeError, "can't iterate from #{i.class}" if i.nil?
    return super unless Integer === i && (from.nil? || Integer === from)

    i -= 1 if exclude_end?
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
    from = self.begin
    to = self.end
    unless block
      args = none ? [] : [n]
      n = __int(n) unless Numeric === n
      raise ArgumentError, "step can't be 0" if n == 0

      if Numeric === from ? to.nil? || Numeric === to : from.nil? && Numeric === to
        return Enumerator::ArithmeticSequence.__make(from, to, n, exclude_end?, [self, __called, args])
      end

      return to_enum(__called, *args) do |*given|
        by = given.empty? ? 1 : __step(given[0])
        Numeric === from && Numeric === to ? from.__interval(to, by, exclude_end?) : nil
      end
    end
    n = __step(n)
    if Integer === from && Integer === n && (to.nil? || Integer === to)
      to -= 1 if to && exclude_end?
      while to.nil? || from <= to
        yield from
        from += n
      end
    elsif Symbol === from && (to.nil? || Symbol === to) then __every(n, block) { |out| __each_text(from.name, to&.name) { |x| out.call(x.to_sym) } }
    elsif Float === from || Float === to || Float === n
      # As Kernel#Float converts, so that what is not a number is refused.
      Float(from).__float_each(to.nil? ? Float::INFINITY : Float(to), Float(n), exclude_end?, &block)
    elsif Numeric === from || __like_int?(from) || __like_int?(to)
      x = from
      i = 0
      while to.nil? || (exclude_end? ? x < to : x <= to)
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
    n = __int(n) unless Numeric === n
    order = __order(n, 0) || __compare(n, 0)
    raise ArgumentError, "step can't be negative" if order < 0
    raise ArgumentError, "step can't be 0" if order == 0

    n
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
    from = self.begin
    to = self.end
    if Numeric === from
      return from.__interval(to, 1, exclude_end?) if Numeric === to
      return Float::INFINITY if to.nil?
    elsif from.nil? && Numeric === to then return Float::INFINITY
    end
    nil
  end

  def count(*args, &)
    return super if !args.empty? || block_given?
    return Float::INFINITY if self.begin.nil? || self.end.nil?

    (Integer === self.begin && size) || super
  end

  def first(*args)
    raise RangeError, "cannot get the first element of beginless range" if self.begin.nil?

    args.empty? ? self.begin : __first(*args)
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
    from = self.begin
    to = self.end
    raise RangeError, "cannot get the last element of endless range" if to.nil?
    return to if args.empty?
    return to_a.last(*args) unless Integer === from && Integer === to && Range.instance_method(:each).owner.equal?(method(:each).owner)

    __last(from, exclude_end? ? to - 1 : to, *args)
  end

  def __last(from, to, n)
    return [] if to < from

    n = __int(n)
    raise ArgumentError, "negative array size" if n < 0

    from = to - n + 1 if n < to - from + 1
    (from..to).to_a
  end

  def min(*args, &block)
    raise RangeError, "cannot get the minimum of beginless range" if self.begin.nil?

    if block
      raise RangeError, "cannot get the minimum of endless range with custom comparison method" if self.end.nil?

      return super
    end
    return first(*args) unless args.empty?
    return self.begin if self.end.nil?

    order = __compare(self.begin, self.end)
    order > 0 || (order == 0 && exclude_end?) ? nil : self.begin
  end

  def max(*args, &block)
    from = self.begin
    to = self.end
    raise RangeError, "cannot get the maximum of endless range" if to.nil?

    if block || !args.empty? || (exclude_end? && !(Numeric === to))
      raise RangeError, "cannot get the maximum of beginless range with custom comparison method" if from.nil?

      return super
    end
    order = from.nil? ? -1 : __compare(from, to)
    return nil if order > 0
    return to unless exclude_end?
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
    from = self.begin
    to = self.end
    return cover?(value) if __like_int?(from) || __like_int?(to)

    if String === from && String === to
      value = __try_string(value)
      return false if value.nil?

      if from.bytesize == 1 && to.bytesize == 1 && from.ascii_only? && to.ascii_only?
        return false unless value.bytesize == 1
        return from <= value && (exclude_end? ? value < to : value <= to) if value.ascii_only?
      end
      from.upto(to, exclude_end?) { |x| return true if x == value }
      return false
    end
    return true if from.nil? && to.nil? && (Numeric === value || (defined?(Time) && Time === value))
    raise TypeError, "cannot determine inclusion in beginless/endless ranges" if from.nil? || to.nil?

    Enumerable.instance_method(:include?).bind_call(self, value)
  end

  def __cover_range(other)
    from = self.begin
    to = self.end
    first = other.begin
    last = other.end
    return false if (to && last.nil?) || (from && first.nil?)
    return false if !first.nil? && !last.nil? && ((order = __order(first, last)).nil? || order > (other.exclude_end? ? -1 : 0))
    return false unless first.nil? || self === first

    order = to.nil? ? (last.nil? ? 0 : 1) : __order(to, last)
    return false if order.nil?
    return order >= 0 if exclude_end? == other.exclude_end?
    return order > 0 if exclude_end?
    return true if order >= 0

    top = begin
      other.max
    rescue TypeError
      nil
    end
    !top.nil? && !(order = __order(to, top)).nil? && order >= 0
  end

  def overlap?(other)
    raise TypeError, "wrong argument type #{other.class} (expected Range)" unless Range === other

    from = self.begin
    first = other.begin
    return false if __empty?(from, other.end, other.exclude_end?) || __empty?(first, self.end, exclude_end?)

    if !from.nil? && !first.nil?
      order = __order(from, first)
      return false if order.nil?
      return true if order == 0
    elsif from.nil? && first.nil? then return !(self.end <=> other.end).nil?
    end
    !__empty?(from, self.end, exclude_end?) && !__empty?(first, other.end, other.exclude_end?)
  end

  def __empty?(from, to, open)
    return false if from.nil? || to.nil?

    order = __order(from, to)
    order.nil? || order > 0 || (open && order == 0)
  end

  def bsearch(&block)
    from = self.begin
    to = self.end
    if Float === from || Float === to
      return to_enum(:bsearch) unless block

      low = Range.__place(from.nil? ? -Float::INFINITY : Float(from))
      high = Range.__place(to.nil? ? Float::INFINITY : Float(to))
      return __bsearch(low, exclude_end? ? high : high + 1) do |i|
        x = Range.__at_place(i)
        [x, yield(x)]
      end
    end
    unless __integer?(from) ? to.nil? || __integer?(to) : from.nil? && __integer?(to)
      raise TypeError, "can't do binary search for #{from.class}"
    end
    return to_enum(:bsearch) unless block

    open = exclude_end?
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
        found = value if said == true
        high = middle
      else low = middle
      end
    end
    found
  end

  # Whether to look lower (-1), higher (1) or no further (0).
  def __way(said)
    return -1 if said == true
    return 1 unless said
    raise TypeError, "wrong argument type #{said.class} (must be numeric, true, false or nil)" unless Numeric === said

    __order(said, 0) || __compare(said, 0)
  end

  def to_s = +"#{self.begin}" << (exclude_end? ? "..." : "..") << "#{self.end}"

  def inspect
    dots = exclude_end? ? "..." : ".."
    return "(... #{dots} ...)" unless __enter(self, 2)

    begin
      from = self.begin
      to = self.end
      text = +"#{from.inspect if !from.nil? || to.nil?}" << dots
      from.nil? || !to.nil? ? text << to.inspect : text
    ensure
      __leave
    end
  end
end
