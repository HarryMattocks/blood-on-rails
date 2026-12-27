class Numeric
  include Comparable

  def integer? = false
  def real? = true
  def finite? = true
  def infinite? = nil
  def zero? = self == 0
  def nonzero? = zero? ? nil : self
  def positive? = self > 0
  def negative? = self < 0
  def +@ = self
  def -@ = 0 - self
  def abs = self < 0 ? -self : self
  alias magnitude abs
  def to_int = to_i
  def div(other) = (raise ZeroDivisionError, "divided by 0" if other == 0) || (self / other).floor
  def %(other) = self - other * div(other)
  alias modulo %
  def divmod(other) = [div(other), self % other]
  def fdiv(other) = to_f / other
  def quo(other) = self / other

  def remainder(other)
    r = self % other
    r != 0 && ((self < 0 && other > 0) || (self > 0 && other < 0)) ? r - other : r
  end

  def coerce(other)
    return [other, self] if other.class == self.class

    [Float(other), Float(self)]
  end

  def floor(n = 0) = to_f.floor(n)
  def ceil(n = 0) = to_f.ceil(n)
  def round(n = 0) = to_f.round(n)
  def truncate(n = 0) = to_f.truncate(n)
  def dup = self

  def clone(freeze: true)
    raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

    self
  end

  def step(limit = nil, step = nil, by: (no_by = true; nil), to: (no_to = true; nil), &block)
    raise ArgumentError, "to is given twice" if !no_to && !limit.nil?
    raise ArgumentError, "step is given twice" if !no_by && !step.nil?

    limit = to unless no_to
    step = by unless no_by
    raise ArgumentError, "step can't be 0" if step == 0
    raise TypeError, "step must be numeric" if !no_by && by.nil? && block

    amount = step.nil? ? 1 : step
    return Enumerator::ArithmeticSequence.new(self, limit, amount, false, [self, :step, no_by && no_to ? [limit, step].compact : [{ by: by, to: to }.compact]]) unless block

    __steps(limit, amount, false, &block)
    self
  end

  # Count from self to a limit. Floats are worked out from the start each time so errors do not add up.
  def __steps(limit, step, open)
    if Float === self || Float === limit || Float === step
      n = Numeric.__float_steps(to_f, limit.nil? ? (step < 0 ? -Float::INFINITY : Float::INFINITY) : limit.to_f, step.to_f, open)
      i = 0
      while i < n
        d = i * step.to_f + to_f
        d = limit.to_f if limit && !open && (step > 0 ? d > limit : d < limit)
        yield d
        i += 1
      end
      return
    end
    x = self
    if limit.nil?
      while true
        yield x
        x += step
      end
    elsif step > 0
      while open ? x < limit : x <= limit
        yield x
        x += step
      end
    else
      while open ? x > limit : x >= limit
        yield x
        x += step
      end
    end
  end

  def self.__float_steps(from, to, step, open)
    n = (to - from) / step
    err = (from.abs + to.abs + (to - from).abs) / step.abs * Float::EPSILON
    return step > 0 ? (from <= to ? 1 : 0) : (from >= to ? 1 : 0) if step.infinite?
    return Float::INFINITY if n.infinite? && n > 0

    err = 0.5 if err > 0.5
    if open
      return 0 if n <= 0

      d = n < 1 ? 0 : (n - err).floor
      d += 1 if (d * step + from < to && step > 0) || (d * step + from > to && step < 0)
      d.to_i
    else
      return 0 if n < 0

      (n + err).floor.to_i + 1
    end
  end
end

class Integer
  def self.sqrt(n)
    n = Integer(n)
    raise Math::DomainError, 'Numerical argument is out of domain - "isqrt"' if n < 0
    return n if n < 2

    x = 1 << (n.bit_length + 1) / 2
    while (y = (x + n / x) / 2) < x
      x = y
    end
    x
  end

  def self.===(other) = super

  def self.try_convert(value) = Integer === value ? value : (value.respond_to?(:to_int) ? value.to_int : nil)

  def times
    return to_enum(:times) { self } unless block_given?

    i = 0
    while i < self
      yield i
      i += 1
    end
    self
  end

  def upto(limit)
    unless block_given?
      raise ArgumentError, "comparison of Integer with #{limit.inspect} failed" unless Numeric === limit
      return to_enum(:upto, limit) { [(limit - self).floor + 1, 0].max }
    end
    raise ArgumentError, "comparison of Integer with #{Comparable.__what(limit)} failed" unless Numeric === limit

    i = self
    while i <= limit
      yield i
      i += 1
    end
    self
  end

  def downto(limit)
    unless block_given?
      raise ArgumentError, "comparison of Integer with #{limit.inspect} failed" unless Numeric === limit
      return to_enum(:downto, limit) { [(self - limit).floor + 1, 0].max }
    end
    raise ArgumentError, "comparison of Integer with #{Comparable.__what(limit)} failed" unless Numeric === limit

    i = self
    while i >= limit
      yield i
      i -= 1
    end
    self
  end

  def integer? = true
  def succ = self + 1
  alias next succ
  def pred = self - 1
  def even? = self & 1 == 0
  def odd? = self & 1 == 1
  def zero? = self == 0
  def abs = self < 0 ? -self : self
  alias magnitude abs
  def ord = self
  def numerator = self
  def denominator = 1
  def to_c = Complex(self, 0)
  def to_r = Rational(self, 1)
  def rationalize(_eps = nil) = to_r
  def allbits?(mask) = self & __mask(mask) == __mask(mask)
  def anybits?(mask) = self & __mask(mask) != 0
  def nobits?(mask) = self & __mask(mask) == 0

  def __mask(mask)
    return mask if Integer === mask
    raise TypeError, "no implicit conversion of #{mask.nil? ? "nil" : mask.class} into Integer" unless mask.respond_to?(:to_int)

    mask.to_int
  end

  def div(other)
    raise ZeroDivisionError, "divided by 0" if other == 0

    Integer === other ? self / other : (self / other).floor
  end

  def divmod(other)
    return [self / other, self % other] if Integer === other
    raise ZeroDivisionError, "divided by 0" if other == 0

    [(self / other).floor, self % other]
  end

  def remainder(other)
    return super unless Integer === other

    r = abs % other.abs
    self < 0 ? -r : r
  end

  def pow(exponent, mod = (none = true))
    return self**exponent if none
    raise TypeError, "Integer#pow() 2nd argument not allowed unless a 1st argument is integer" unless Integer === exponent
    raise RangeError, "Integer#pow() 1st argument cannot be negative when 2nd argument specified" if exponent < 0
    raise TypeError, "Integer#pow() 2nd argument not allowed unless all arguments are integers" unless Integer === mod
    raise ZeroDivisionError, "divided by 0" if mod == 0

    out = 1 % mod
    base = self % mod
    while exponent > 0
      out = out * base % mod if exponent.odd?
      base = base * base % mod
      exponent >>= 1
    end
    out
  end

  def gcd(other)
    raise TypeError, "not an integer" unless Integer === other

    a = abs
    b = other.abs
    a, b = b, a % b while b != 0
    a
  end

  def lcm(other) = (raise TypeError, "not an integer" unless Integer === other) || (self == 0 || other == 0 ? 0 : (self / gcd(other) * other).abs)
  def gcdlcm(other) = [gcd(other), lcm(other)]

  def digits(base = 10)
    base = __mask(base)
    raise ArgumentError, "negative radix" if base < 0
    raise ArgumentError, "invalid radix #{base}" if base < 2
    raise Math::DomainError, "out of domain" if self < 0

    out = []
    n = self
    begin
      n, d = n.divmod(base)
      out << d
    end while n > 0
    out
  end

  def __places(n)
    n = __mask(n)
    n >= 0 ? nil : 10**-n
  end

  def floor(n = 0) = (unit = __places(n)) ? self / unit * unit : self
  def ceil(n = 0) = (unit = __places(n)) ? -(-self / unit) * unit : self
  def truncate(n = 0) = self < 0 ? ceil(n) : floor(n)

  def round(n = 0, half: :up)
    how = Float.__half(half)
    return self unless (unit = __places(n))

    low = abs / unit * unit
    rest = (abs - low) * 2
    up = rest > unit || (rest == unit && (how == :up || (how == :even && (low / unit).odd?)))
    r = up ? low + unit : low
    self < 0 ? -r : r
  end

  def ceildiv(other) = -div(0 - other)

  def coerce(other)
    return [other, self] if Integer === other

    [Float(other), to_f]
  end

  def __pow_rational(exponent) = Rational(self, 1)**exponent
end

class Float
  INFINITY = 1.0 / 0
  NAN = 0.0 / 0
  EPSILON = 2.220446049250313e-16
  MAX = 1.7976931348623157e+308
  MIN = 2.2250738585072014e-308
  DIG = 15
  MANT_DIG = 53
  RADIX = 2
  MAX_EXP = 1024
  MIN_EXP = -1021
  MAX_10_EXP = 308
  MIN_10_EXP = -307

  def self.__half(half)
    case half
    when nil, :up, "up" then :up
    when :down, "down" then :down
    when :even, "even" then :even
    else raise ArgumentError, "invalid rounding mode: #{half}"
    end
  end

  def zero? = self == 0.0
  def abs = self < 0 || (self == 0 && 1 / self < 0) ? -self : self
  alias magnitude abs
  def floor(n = 0) = (n = __digits(n)) > 0 ? __round(n, 1) : __round(0, 1).floor(n)
  def ceil(n = 0) = (n = __digits(n)) > 0 ? __round(n, 2) : __round(0, 2).ceil(n)
  def truncate(n = 0) = self < 0 ? ceil(n) : floor(n)

  def __digits(n)
    return n if Integer === n
    raise TypeError, "no implicit conversion of #{n.nil? ? "nil" : n.class} into Integer" unless n.respond_to?(:to_int)

    n.to_int
  end

  def round(n = 0, half: :up)
    n = __digits(n)
    how = Float.__half(half)
    return truncate.round(n, half: half) if n < 0
    return self if n > 0 && (n >= 17 || !finite?)
    return __round(n, how == :even ? 3 : 0) unless how == :down

    unit = 10.0**n
    x = abs * unit
    r = x.floor
    r += 1 if x - r > 0.5
    r = -r if self < 0
    n > 0 ? r / unit : r
  end

  def coerce(other) = [Float(other), self]
  def quo(other) = self / other
  def positive? = self > 0
  def negative? = self < 0
  def eql?(other) = Float === other && self == other

  def divmod(other)
    raise ZeroDivisionError, "divided by 0" if other == 0

    [((self - self % other) / other).round, self % other]
  end

  def div(other)
    raise ZeroDivisionError, "divided by 0" if other == 0

    (self / other).floor
  end

  def next_float
    return self if nan? || self == INFINITY
    return 5.0e-324 if self == 0

    __step_bits(self > 0 ? 1 : -1)
  end

  def prev_float
    return self if nan? || self == -INFINITY
    return -5.0e-324 if self == 0

    __step_bits(self > 0 ? -1 : 1)
  end
end

module Math
  PI = 3.141592653589793
  E = 2.718281828459045

  def self.__arg(x)
    return x.to_f if Integer === x || Float === x
    raise TypeError, "can't convert #{x.nil? ? "nil" : x.class} into Float" unless Numeric === x

    x.to_f
  end

  %i[sqrt cbrt sin cos tan asin acos atan sinh cosh tanh asinh acosh atanh exp log2 log10 erf erfc].each do |name|
    define_singleton_method(name) { |x| __fn(name, x, 0.0) }
    define_method(name) { |x| Math.__fn(name, x, 0.0) }
    private name
  end
  %i[atan2 hypot].each do |name|
    define_singleton_method(name) { |x, y| __fn(name, x, y) }
    define_method(name) { |x, y| Math.__fn(name, x, y) }
    private name
  end

  def self.log(x, base = (none = true))
    big = 0
    if Integer === x && x > 0 && x.bit_length > 1000
      big = x.bit_length - 1000
      x >>= big
    end
    r = __fn(:log, x, 0.0) + big * 0.6931471805599453
    none ? r : r / log(base)
  end
end
