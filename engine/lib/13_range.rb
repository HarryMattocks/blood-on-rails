class Range
  include Enumerable

  def self.new(first, last, open = false)
    unless Integer === first && Integer === last || first.nil? || last.nil?
      order = begin
        first <=> last
      rescue StandardError
        nil
      end
      raise ArgumentError, "bad value for range" if order.nil?
    end
    __make(first, last, open ? true : false)
  end

  def first(n = (one = true))
    raise RangeError, "cannot get the first element of beginless range" if self.begin.nil?

    one ? self.begin : super(n)
  end

  def last(n = (one = true))
    raise RangeError, "cannot get the last element of endless range" if self.end.nil?
    return self.end if one
    return to_a.last(n) unless Integer === self.begin && Integer === self.end

    top = exclude_end? ? self.end - 1 : self.end
    raise ArgumentError, "negative array size (or size too big)" if n < 0

    from = [self.begin, top - n + 1].max
    (from..top).to_a
  end

  def each
    from = self.begin
    to = self.end
    return to_enum(:each) { size } unless block_given?

    if Integer === from
      if to.nil?
        while true
          yield from
          from += 1
        end
      end
      if Numeric === to
        to = Integer === to ? (exclude_end? ? to - 1 : to) : (exclude_end? && to.floor == to ? to.floor - 1 : to.floor)
        while from <= to
          yield from
          from += 1
        end
        return self
      end
    end
    raise TypeError, "can't iterate from #{from.class}" unless from.respond_to?(:succ)

    if String === from
      return from.__upto(to, exclude_end?) { |x| yield x } && self unless to.nil?
    end
    if Symbol === from
      (from.to_s..to&.to_s).each { |x| yield x.to_sym } unless exclude_end?
      (from.to_s...to&.to_s).each { |x| yield x.to_sym } if exclude_end?
      return self
    end
    if to.nil?
      while true
        yield from
        from = from.succ
      end
    end
    while (order = (from <=> to)) && (exclude_end? ? order < 0 : order <= 0)
      yield from
      break if order == 0

      from = from.succ
    end
    self
  end

  def reverse_each
    return to_enum(:reverse_each) { size } unless block_given?
    raise TypeError, "can't iterate from #{self.end.class}" if self.end.nil?

    if Integer === self.end && (Integer === self.begin || self.begin.nil?)
      i = exclude_end? ? self.end - 1 : self.end
      while self.begin.nil? || i >= self.begin
        yield i
        i -= 1
      end
      return self
    end
    super { |x| yield x }
  end

  def size
    from = self.begin
    to = self.end
    if Integer === from
      return Float::INFINITY if to.nil?
      return nil unless Numeric === to
      return Float::INFINITY if Float === to && to.infinite? == 1

      top = to.floor
      top -= 1 if exclude_end? && top == to
      return top < from ? 0 : top - from + 1
    end
    return nil unless Numeric === from || from.nil?
    return Float::INFINITY if from.nil? && Numeric === to
    return nil unless Numeric === to || to.nil?
    return Float::INFINITY if to.nil?

    n = ((to - from) / 1).floor + 1
    n -= 1 if exclude_end? && from + n - 1 == to
    n < 0 ? 0 : n
  end

  def count(*args, &)
    return super unless args.empty? && !block_given?
    return Float::INFINITY if self.begin.nil? || self.end.nil?

    Integer === self.begin && Integer === self.end ? size : super
  end

  def to_a
    raise RangeError, "cannot convert endless range to an array" if self.end.nil?

    out = []
    each { |x| out << x }
    out
  end
  alias to_ary_entries to_a
  undef_method :to_ary_entries
  alias entries to_a

  def cover?(value)
    if Range === value
      return false if value.begin.nil? && !self.begin.nil? || value.end.nil? && !self.end.nil?
      return false if !value.begin.nil? && !value.end.nil? && ((o = (value.begin <=> value.end)).nil? || o > 0 || (o == 0 && value.exclude_end?))

      return false unless self.begin.nil? || (o = (self.begin <=> value.begin)) && o <= 0
      return true if self.end.nil?

      order = (value.end <=> self.end)
      return false if order.nil?
      return true if order < 0 || (order == 0 && (!exclude_end? || value.exclude_end?))
      return false unless value.exclude_end? && Integer === value.begin && Integer === value.end

      last = value.end - 1
      return exclude_end? ? last < self.end : last <= self.end
    end
    return false unless self.begin.nil? || ((o = (self.begin <=> value)) && o <= 0)
    return true if self.end.nil?

    o = (value <=> self.end)
    o ? (exclude_end? ? o < 0 : o <= 0) : false
  end

  def ===(value) = cover?(value)

  def include?(value)
    return cover?(value) if Numeric === self.begin || Numeric === self.end
    if String === self.begin || String === self.end
      raise TypeError, "cannot determine inclusion in beginless/endless ranges" if self.begin.nil? || self.end.nil?

      return String === value && any? { |x| x == value }
    end
    return cover?(value) if defined?(Time) && (Time === self.begin || Time === self.end)
    raise TypeError, "cannot determine inclusion in beginless/endless ranges" if self.begin.nil? || self.end.nil?

    super
  end
  alias member? include?

  def ==(other) = equal?(other) || (Range === other && self.begin == other.begin && self.end == other.end && exclude_end? == other.exclude_end?)

  def min(*args, &block)
    raise RangeError, "cannot get the minimum of beginless range" if self.begin.nil?
    if block || !args.empty?
      raise RangeError, "cannot get the minimum of endless range with custom comparison method" if self.end.nil?

      return super
    end
    return self.begin if self.end.nil?

    o = (self.begin <=> self.end)
    o > 0 || (o == 0 && exclude_end?) ? nil : self.begin
  end

  def max(*args, &block)
    raise RangeError, "cannot get the maximum of endless range" if self.end.nil?
    if block || !args.empty? || (exclude_end? && !(Numeric === self.end))
      raise RangeError, "cannot get the maximum of beginless range with custom comparison method" if self.begin.nil?

      return super
    end
    o = self.begin.nil? ? -1 : (self.begin <=> self.end)
    return nil if o > 0
    return self.end unless exclude_end?
    raise TypeError, "cannot exclude non Integer end value" unless Integer === self.end
    raise TypeError, "cannot exclude end value with non Integer begin value" unless Integer === self.begin || self.begin.nil?

    o == 0 ? nil : self.end - 1
  end

  def minmax(&) = block_given? ? super : [min, max]

  def sum(init = 0)
    return super unless !block_given? && Integer === self.begin && Integer === self.end

    top = exclude_end? ? self.end - 1 : self.end
    top < self.begin ? init : init + (top - self.begin + 1) * (top + self.begin) / 2
  end

  def to_s = "#{self.begin}#{exclude_end? ? "..." : ".."}#{self.end}"

  def step(n = (none = true; 1))
    unless block_given?
      raise ArgumentError, "step can't be 0" if n == 0
      return Enumerator::ArithmeticSequence.new(self.begin, self.end, n, exclude_end?, [self, :step, none ? [] : [n]]) if Numeric === self.begin || (self.begin.nil? && Numeric === self.end)

      return to_enum(:step, n)
    end
    raise ArgumentError, "#step iteration for beginless ranges is meaningless" if self.begin.nil?
    raise ArgumentError, "step can't be 0" if n == 0
    raise ArgumentError, "step can't be negative" if n < 0

    if Numeric === self.begin
      self.begin.__steps(self.end, n, exclude_end?) { |x| yield x }
    else
      i = 0
      each { |x| yield x if i % n == 0; i += 1 }
    end
    self
  end
  def %(n) = step(n)

  def bsearch
    return to_enum(:bsearch) unless block_given?

    low = self.begin
    high = self.end
    raise TypeError, "can't do binary search for #{(low || high).class}" unless (Integer === low || low.nil?) && (Integer === high || high.nil?)

    if high.nil?
      width = 1
      width *= 2 until (r = yield(low + width)) == true || (Numeric === r && r <= 0)
      return (low..low + width).bsearch { |x| yield x }
    end
    high -= 1 if exclude_end?
    found = nil
    while low <= high
      mid = (low + high).div(2)
      r = yield(mid)
      if r == true || (Numeric === r && r <= 0)
        found = mid
        return mid if r == 0

        found = nil if Numeric === r
        high = mid - 1
      else low = mid + 1
      end
    end
    found
  end

  def overlap?(other)
    raise TypeError, "wrong argument type #{other.class} (expected Range)" unless Range === other

    empty = ->(r) { !r.begin.nil? && !r.end.nil? && ((o = (r.begin <=> r.end)).nil? || o > 0 || (o == 0 && r.exclude_end?)) }
    return false if empty[self] || empty[other]

    before = ->(a, b) { a.begin.nil? || b.end.nil? || ((o = (a.begin <=> b.end)) && (b.exclude_end? ? o < 0 : o <= 0)) }
    before[self, other] && before[other, self] ? true : false
  end

  def dup = self
  def clone(freeze: nil) = self
end
