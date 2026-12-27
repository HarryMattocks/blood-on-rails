# Numeric, Integer and Float. The arithmetic is in src/integer.blood and src/real.blood.
class Numeric
  include Comparable

  def integer? = false
  def real? = true
  def finite? = true
  def infinite? = nil
  def zero? = self == 0 ? true : false
  def nonzero? = zero? ? nil : self
  def positive? = __coerced_with_zero(:>) ? true : false
  def negative? = __coerced_with_zero(:<) ? true : false

  def __coerced_with_zero(op)
    Numeric.__against_zero(self, op)
  end

  def self.__against_zero(x, op)
    raise ArgumentError, "comparison of #{x.class} with 0 failed" unless __answers?(x, op)

    x.__send__(op, 0)
  end

  # `x op y` by name, for a method that may be what that name leads to.
  def self.__by_name(x, op, y)
    calls = @__calls ||= []
    me = Thread.current
    if calls.__any? { |t, a, o, b| t.equal?(me) && a.equal?(x) && o == op && b.equal?(y) }
      raise NameError.new("#{x}#{op}#{y}", op, receiver: x)
    end

    calls.__push([me, x, op, y])
    begin
      x.__send__(op, y)
    ensure
      calls.__pop
    end
  end

  def +@ = self

  def -@
    zero, me = 0.__pair(self)
    zero - me
  end

  def <=>(other) = equal?(other) ? 0 : nil
  def abs = negative? ? -self : self
  alias magnitude abs
  def to_int = to_i
  def fdiv(other) = Float(self) / other

  def div(other)
    raise ZeroDivisionError, "divided by 0" if 0 == other

    (self / other).floor
  end

  def %(other) = self - other * div(other)
  alias modulo %
  def divmod(other) = [div(other), self % other]

  def remainder(other)
    me = self
    me, other = __pair(other) unless Numeric === other
    r = me % other
    if r != 0 && ((Numeric.__against_zero(me, :<) && Numeric.__against_zero(other, :>)) || (Numeric.__against_zero(me, :>) && Numeric.__against_zero(other, :<)))
      return Float === other && other.infinite? ? me : r - other
    end
    r
  end

  def coerce(other)
    return [other, self] if other.class == self.class

    [Float(other), Float(self)]
  end

  def floor(n = 0) = Float(self).floor(n)
  def ceil(n = 0) = Float(self).ceil(n)
  def round(n = 0, half: nil) = Float(self).round(n, half: half)
  def truncate(n = 0) = Float(self).truncate(n)
  def dup = self

  def clone(freeze: true)
    raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false
    raise ArgumentError, "unexpected value for freeze: #{freeze.class}" unless freeze.nil? || freeze == true

    self
  end

  def singleton_method_added(name)
    singleton_class.__send__(:remove_method, name)
    raise TypeError, "can't define singleton method \"#{name}\" for #{self.class}"
  end
  private :singleton_method_added

  def step(limit = (no_limit = true; nil), step = (no_step = true; nil), by: (no_by = true; nil), to: (no_to = true; nil), &block)
    raise ArgumentError, "to is given twice" unless no_to || no_limit
    raise ArgumentError, "step is given twice" unless no_by || no_step

    args = []
    args << limit unless no_limit
    args << step unless no_step
    named = {}
    named[:by] = by unless no_by
    named[:to] = to unless no_to
    args << named unless named.empty?
    limit = to unless no_to
    step = by unless no_by
    unless block
      step = 1 if step.nil?
      raise ArgumentError, "step can't be 0" if step == 0
      if (limit.nil? || Numeric === limit) && Numeric === step
        return Enumerator::ArithmeticSequence.__make(self, limit, step, false, [self, :step, args])
      end

      from = self
      return __to_enum(:step, limit, step) { from.__step_size(limit, step) }
    end
    raise TypeError, "step must be numeric" if no_by && !no_step && step.nil?
    raise ArgumentError, "step can't be 0" if step == 0

    __steps(limit, step.nil? ? 1 : step, false, &block)
    self
  end

  # From here to a limit, or for ever.
  def __steps(limit, step, open, &block)
    down = __step_down?(step)
    endless = limit.nil? || (Float === limit && limit.infinite? && (limit < 0) == down)
    if endless && !(Float === self) && !(Float === step)
      i = self
      while true
        yield i
        i += step
      end
    elsif Float === self || Float === limit || Float === step
      limit = down ? -Float::INFINITY : Float::INFINITY if limit.nil?
      __float_each(Numeric.__double(limit), Numeric.__double(step), open, &block)
    else
      i = self
      if down
        until i < limit || (open && i == limit)
          yield i
          i += step
        end
      else
        until i > limit || (open && i == limit)
          yield i
          i += step
        end
      end
    end
  end

  def __step_down?(step)
    # C asks for `>` as rb_check_funcall does, and only then says what is wrong.
    none = Hash::NONE__
    up = __maybe_with(step, :>, 0, none)
    raise TypeError, "0 can't be coerced into #{step.class}" if none.equal?(up)

    !up
  end

  def __step_size(limit, step)
    raise ArgumentError, "step can't be 0" if step == 0

    down = __step_down?(step)
    limit = down ? -Float::INFINITY : Float::INFINITY if limit.nil?
    __interval(limit, step, false)
  end

  # How many steps there are from here to a limit.
  def __interval(limit, step, open)
    return Numeric.__float_steps(self, limit, step, open) if Float === self || Float === limit || Float === step

    order = step <=> 0
    return Float::INFINITY if order == 0
    return 0 if order < 0 ? self < limit : self > limit

    n = (limit - self).div(step)
    n += 1 if !open || (order < 0 ? self + n * step > limit : self + n * step < limit)
    n
  end

  # Each float is worked out from the start, so that errors do not add up.
  def __float_each(limit, step, open)
    from = to_f
    n = Numeric.__float_steps(from, limit, step, open)
    if step.infinite?
      yield from if n > 0
      return
    end
    i = 0
    while i < n
      d = i * step + from
      d = limit if step >= 0 ? limit < d : d < limit
      yield d
      i += 1
    end
  end

  def self.__half(half)
    return 0 if half.nil?

    name = Symbol === half ? half.to_s : String === half ? half : half.respond_to?(:to_str) ? half.to_str : nil
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{name.encoding}" if name && !name.encoding.ascii_compatible?
    case name && name.downcase
    when "up" then 0
    when "down" then 1
    when "even" then 2
    else raise ArgumentError, "invalid rounding mode: #{name || half.inspect}"
    end
  end
end

class Integer
  def self.try_convert(value)
    return value if Integer === value

    none = Hash::NONE__
    made = __maybe(value, :to_int, none)
    return nil if none.equal?(made)
    return made if made.nil? || Integer === made

    raise TypeError, "can't convert #{value.class} to Integer (#{value.class}#to_int gives #{made.class})"
  end

  def times
    return __to_enum(:times) { self } unless block_given?

    i = 0
    while i < self
      yield i
      i += 1
    end
    self
  end

  def upto(limit)
    return __to_enum(:upto, limit) { __count_to(limit, 1) } unless block_given?

    i = self
    if Integer === limit
      while i <= limit
        yield i
        i += 1
      end
    else
      until i > limit
        yield i
        i += 1
      end
    end
    self
  end

  def downto(limit)
    return __to_enum(:downto, limit) { __count_to(limit, -1) } unless block_given?

    i = self
    if Integer === limit
      while i >= limit
        yield i
        i -= 1
      end
    else
      until i < limit
        yield i
        i -= 1
      end
    end
    self
  end

  def __count_to(limit, step)
    step > 0 ? self > limit : self < limit
    __interval(limit, step, false)
  end

  def integer? = true
  def ord = self
  def numerator = self
  def denominator = 1
  def to_c = Complex.__raw(self, 0)
  def to_r = Rational.__raw(self, 1)
  def rationalize(_eps = nil) = Rational.__raw(self, 1)
  def allbits?(mask) = self & (mask = Integer.__int(mask)) == mask
  def anybits?(mask) = self & Integer.__int(mask) != 0
  def nobits?(mask) = self & Integer.__int(mask) == 0
  def remainder(other) = Integer === other ? __remainder(other) : super
  def lcm(other) = (g = gcd(other)) == 0 ? 0 : (self / g * other).abs
  def gcdlcm(other) = [gcd(other), lcm(other)]
  def ceildiv(other) = -div(0 - other)

  # Integer#[] with a range, or a start and a length.
  def __bits(from, length = (range = from; nil))
    unless range
      return (self >> from) & ((1 << length) - 1)
    end
    # Anything that answers as a range does is one here.
    ends = __range_values(range)
    return __bit(from) unless ends

    low = ends.__at(0)
    high = ends.__at(1)
    open = ends.__at(2)
    if low.nil?
      return 0 if high < 0

      high += 1 unless open
      return 0 if self & ((1 << high) - 1) == 0

      raise ArgumentError, "The beginless range for Integer#[] results in infinity"
    end
    order = high.nil? ? nil : low <=> high
    if order && order < 0
      length = high - low
      length += 1 unless open
      return (self >> low) & ((1 << length) - 1)
    end
    return open ? 0 : __bit(low) if order == 0

    self >> low
  end

  def __unit(n) = (n = Integer.__int32(n)) >= 0 ? nil : n

  # A power of ten far past the number of digits is not worth working out.
  def floor(n = 0)
    return self unless (n = __unit(n))
    return 0 if self >= 0 && __past?(n)

    unit = 10**-n
    self / unit * unit
  end

  def ceil(n = 0)
    return self unless (n = __unit(n))
    return 0 if self <= 0 && __past?(n)

    unit = 10**-n
    -(-self / unit) * unit
  end

  def truncate(n = 0) = self < 0 ? ceil(n) : floor(n)
  def __past?(n) = -0.301 * bit_length - 2 > n

  def round(n = (none = true; 0), half: nil)
    return self if none

    n = Integer.__int32(n)
    how = Numeric.__half(half)
    return self if n >= 0
    return 0 if __past?(n)

    unit = 10**-n
    low = abs / unit * unit
    rest = (abs - low) * 2
    low += unit if rest > unit || (rest == unit && (how == 0 || (how == 2 && (low / unit).odd?)))
    self < 0 ? -low : low
  end

  def coerce(other) = Integer === other ? [other, self] : [Float(other), Float(self)]
end

class Float
  INFINITY = 1.0 / 0
  NAN = -(0.0 / 0)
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

  def zero? = self == 0.0
  def positive? = self > 0
  def negative? = self < 0
  def coerce(other) = [Float(other), self]

  def floor(n = 0)
    n = Integer.__int32(n)
    return __whole(3) if n == 0

    n > 0 ? __round(n, 3) : __whole(3).floor(n)
  end

  def ceil(n = 0)
    n = Integer.__int32(n)
    return __whole(4) if n == 0

    n > 0 ? __round(n, 4) : __whole(4).ceil(n)
  end

  def truncate(n = 0) = __minus? ? ceil(n) : floor(n)

  def round(n = 0, half: nil)
    n = Integer.__int32(n)
    how = Numeric.__half(half)
    return __whole(how) if n == 0
    return to_i.round(n, half: half) if n < 0

    # Ten to more than 14 places is not exact, so those are rounded as fractions.
    __round(n, how) || to_r.round(n, half: half).to_f
  end

  def to_r
    mantissa, exponent = __exactly
    exponent >= 0 ? Rational.__raw(mantissa << exponent, 1) : Rational(mantissa, 1 << -exponent)
  end

  def __exactly
    raise FloatDomainError, to_s unless finite?

    __decode
  end

  def to_c = Complex.__raw(self, 0)
  def numerator = finite? ? to_r.numerator : self
  def denominator = finite? ? to_r.denominator : 1

  def rationalize(eps = (none = true))
    return -(none ? (-self).rationalize : (-self).rationalize(eps)) if self < 0
    unless none
      e = eps.abs
      low = self - e
      high = self + e
      return low == high ? to_r : Rational.__simplest(low, high)
    end
    mantissa, exponent = __exactly
    return Rational.__raw(mantissa << exponent, 1) if mantissa == 0 || exponent >= 0

    two = 2 * mantissa
    unit = 1 << (1 - exponent)
    Rational.__simplest(Rational(two - 1, unit), Rational(two + 1, unit))
  end
end

module Kernel
  private

  def __power_too_big = warn("in a**b, b may be too big", uplevel: 0)

  def Integer(value, base = (no_base = true; 0), exception: true)
    return value if Integer === value && no_base && exception == true
    unless exception == true || exception == false
      raise ArgumentError, "expected true or false as exception: #{exception.inspect}"
    end

    unless no_base
      base = Integer.__int32(base)
      if base != 0 && !(String === value)
        text = value.respond_to?(:to_str) ? value.to_str : nil
        return nil if text.nil? && !exception
        raise ArgumentError, "base specified for non string value" if text.nil?

        value = text
      end
    end
    case value
    when Integer then return value
    when Float
      return !exception && !value.finite? ? nil : value.to_i
    when String
      found = Integer.__parse(value, base)
      return found if found || !exception

      raise ArgumentError, "invalid value for Integer(): #{value.inspect}"
    when nil
      return nil unless exception

      raise TypeError, "can't convert nil into Integer"
    end
    begin
      made = value.respond_to?(:to_int, true) ? value.__send__(:to_int) : nil
    rescue StandardError
      made = nil
    end
    return made if Integer === made

    if !(Numeric === value) && value.respond_to?(:to_str) && String === (text = value.to_str)
      found = Integer.__parse(text, base)
      return found if found || !exception

      raise ArgumentError, "invalid value for Integer(): #{text.inspect}"
    end
    unless exception
      begin
        made = value.respond_to?(:to_i, true) ? value.__send__(:to_i) : nil
      rescue StandardError
        return nil
      end
      return Integer === made ? made : nil
    end
    name = true.equal?(value) || false.equal?(value) ? value.inspect : value.class
    raise TypeError, "can't convert #{name} into Integer" unless value.respond_to?(:to_i, true)

    made = value.__send__(:to_i)
    return made if Integer === made

    raise TypeError, "can't convert #{value.class} to Integer (#{value.class}#to_i gives #{made.class})"
  end
end

module Math
  PI = 3.141592653589793
  E = 2.718281828459045

  def self.__complex_sqrt(x)
    size = x.abs.to_f
    real = x.real.to_f
    imaginary = sqrt((size - real) / 2.0)
    imaginary = -imaginary if x.imaginary < 0 || (Float === x.imaginary && x.imaginary == 0 && 1 / x.imaginary < 0)
    Complex(sqrt((size + real) / 2.0), imaginary)
  end

  %i[sqrt cbrt sin cos tan asin acos atan sinh cosh tanh asinh acosh atanh exp log2 log10 erf erfc gamma lgamma frexp].each do |name|
    define_method(name) { |x| Math.__send__(name, x) }
    private name
  end
  %i[atan2 hypot ldexp].each do |name|
    define_method(name) { |x, y| Math.__send__(name, x, y) }
    private name
  end

  private def log(*args) = Math.log(*args)
end
