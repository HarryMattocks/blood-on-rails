# Rational. Reading one from text is in src/ratio.blood.
class Rational < Numeric
  def numerator = @__numerator
  def denominator = @__denominator
  def to_r = self
  def -@ = __like(-@__numerator, @__denominator)
  def positive? = @__numerator > 0
  def negative? = @__numerator < 0
  def abs = @__numerator < 0 ? -self : self
  alias magnitude abs
  def to_f = @__numerator.__ratio(@__denominator)
  def to_s = "#{@__numerator}/#{@__denominator}"
  def inspect = "(#{@__numerator}/#{@__denominator})"
  def hash = [Rational, @__numerator, @__denominator].hash

  def __plus(other)
    case other
    when Integer then __like(@__numerator + other * @__denominator, @__denominator)
    when Float then to_f + other
    when Rational then __add(other.numerator, other.denominator)
    else __coerce(other, :+)
    end
  end

  def __minus(other)
    case other
    when Integer then __like(@__numerator - other * @__denominator, @__denominator)
    when Float then to_f - other
    when Rational then __add(-other.numerator, other.denominator)
    else __coerce(other, :-)
    end
  end

  def __add(num, den)
    shared = @__denominator.gcd(den)
    sum = @__numerator * (den / shared) + num * (@__denominator / shared)
    left = sum.gcd(shared)
    __like(sum / left, @__denominator / shared * (den / left))
  end

  def __multiply(other)
    case other
    when Integer then __times(other, 1)
    when Float then to_f * other
    when Rational then __times(other.numerator, other.denominator)
    else __coerce(other, :*)
    end
  end

  def __divide(other)
    case other
    when Integer
      raise ZeroDivisionError, "divided by 0" if other == 0

      other < 0 ? __times(-1, -other) : __times(1, other)
    when Float then to_f / other
    when Rational
      num = other.numerator
      raise ZeroDivisionError, "divided by 0" if num == 0

      num < 0 ? __times(-other.denominator, -num) : __times(other.denominator, num)
    else __coerce(other, :/)
    end
  end

  def __times(num, den)
    a = @__numerator.gcd(den)
    b = @__denominator.gcd(num)
    __like((@__numerator / a) * (num / b), (@__denominator / b) * (den / a))
  end

  def fdiv(other)
    return self / 0.0 if other == 0

    (self / other).to_f
  end

  def **(other)
    return __like(1, 1) if Numeric === other && !(Float === other) && other == 0

    other = other.numerator if Rational === other && other.denominator == 1
    if Numeric === other && !(Float === other) && @__denominator == 1
      return __like(1, 1) if @__numerator == 1
      return __like(other.odd? ? -1 : 1, 1) if @__numerator == -1 && Integer === other

      if @__numerator == 0
        raise ZeroDivisionError, "divided by 0" if other < 0

        return __like(0, 1)
      end
    end
    case other
    when Integer
      if other.abs >= 4611686018427387904
        __power_too_big
        return to_f**other
      end
      num, den = other > 0 ? [@__numerator, @__denominator] : [@__denominator, @__numerator]
      num **= other.abs
      den **= other.abs
      return Float === den ? Float::NAN : num if Float === num
      return __like(0, 1) if Float === den

      den < 0 ? __like(-num, -den) : __like(num, den)
    when Float, Rational then to_f**other
    else __coerce(other, :**)
    end
  end

  def __order_with(other)
    case other
    when Integer then @__numerator <=> other * @__denominator
    when Rational then @__numerator * other.denominator <=> other.numerator * @__denominator
    when Float then to_f <=> other
    else __compare_with(other)
    end
  end

  def ==(other)
    case other
    when Integer then @__denominator == 1 && @__numerator == other
    when Rational then @__numerator == other.numerator && @__denominator == other.denominator
    when Float then to_f == other
    else other == self
    end
  end

  def coerce(other)
    case other
    when Integer then [__like(other, 1), self]
    when Float then [other, to_f]
    when Rational then [other, self]
    when Complex
      return [other, Complex.__raw(self, 0)] unless !(Float === other.imaginary) && other.imaginary == 0

      [Float === other.real ? other.real.to_r : __like(other.real, 1), self]
    else raise TypeError, "#{other.class} can't be coerced into #{self.class}"
    end
  end

  def to_i = @__numerator < 0 ? -(-@__numerator / @__denominator) : @__numerator / @__denominator
  def floor(*digits) = __to_place(digits, 3)
  def ceil(*digits) = __to_place(digits, 4)
  def truncate(*digits) = __to_place(digits, 5)
  def round(*digits, half: nil) = __to_place(digits, Numeric.__half(half))

  def __to_place(digits, how)
    raise ArgumentError, "wrong number of arguments (given #{digits.size}, expected 0..1)" if digits.size > 1
    return __whole(how) if digits.empty?

    n = digits[0]
    raise TypeError, "not an integer" unless Integer === n

    unit = 10**n
    big = self * unit
    return n < 0 ? 0 : self if Float === big

    big = Rational.__raw(big, 1) unless Rational === big
    found = Rational.__raw(big.__whole(how), 1) / unit
    n < 1 ? found.to_i : found
  end

  # As Float#__whole: 0 half up, 1 half down, 2 half even, 3 floor, 4 ceil, and 5 towards zero.
  def __whole(how)
    return @__numerator / @__denominator if how == 3
    return -(-@__numerator / @__denominator) if how == 4
    return to_i if how == 5

    twice = @__numerator.abs * 2 + @__denominator
    whole, rest = (how == 1 ? twice - 1 : twice).divmod(@__denominator * 2)
    whole -= 1 if how == 2 && rest == 0 && whole.odd?
    @__numerator < 0 ? -whole : whole
  end

  def rationalize(eps = (none = true))
    return self if none

    e = eps.abs
    from = abs
    low = e == 0 ? from : from - e
    high = e == 0 ? from : from + e
    return self if low == high

    found = Rational.__simplest(low, high)
    @__numerator < 0 ? -found : found
  end

  private def marshal_dump = [@__numerator, @__denominator]

  class << self
    undef_method :new, :allocate

    # The fraction with the smallest denominator between two numbers.
    def __simplest(a, b)
      p0 = q1 = 0
      p1 = q0 = 1
      until (c = a.ceil) < b
        k = c - 1
        p0, p1 = p1, k * p1 + p0
        q0, q1 = q1, k * q1 + q0
        a, b = 1.quo(b - k), 1.quo(a - k)
      end
      __new(c * p1 + p0, c * q1 + q0)
    end

    def __new(num, den)
      raise ZeroDivisionError, "divided by 0" if den == 0

      shared = num.gcd(den)
      shared = -shared if den < 0
      shared == 1 ? __raw(num, den) : __raw(num / shared, den / shared)
    end

    # What to_r makes of a value. When it has none and `must` is false, nil.
    def __from(value, must = true)
      return value if Rational === value

      unless Numeric.__can?(value, :to_r)
        return nil unless must

        raise TypeError, "can't convert #{Numeric.__name(value)} into Rational"
      end
      made = value.__send__(:to_r)
      return made if Rational === made || (nil.equal?(made) && !must)

      raise TypeError, "can't convert #{Numeric.__name(value)} to Rational (#{Numeric.__name(value)}#to_r gives #{Numeric.__name(made)})"
    end

    # nil when the text is not a number and `strict`; a Float when it is out of any range.
    def __read(text, strict, exception)
      minus, num, exp, den, below, whole = __scan(text)
      return strict ? nil : __raw(0, 1) if num.nil?
      return nil if strict && !whole

      if den
        if den == 0
          return nil unless exception

          raise ZeroDivisionError, "divided by 0"
        end
        exp -= below
      else
        den = 1
      end
      scale = exp.abs.bit_length > 62 ? Float::INFINITY : 10**exp.abs
      if exp < 0
        return minus ? -Float::INFINITY : Float::INFINITY if Float === scale

        num *= scale
      elsif Float === scale
        return minus ? -0.0 : 0.0
      else
        den *= scale
      end
      __new(minus ? -num : num, den)
    end

    def __part(value, exception)
      value = value.real if Complex === value && !(Float === value.imaginary) && value.imaginary == 0
      case value
      when Integer, Rational then value
      when Float then value.to_r
      when String
        found = __read(value, true, exception)
        return nil if found.nil? && !exception
        raise ArgumentError, "invalid value for convert(): #{value.inspect}" if found.nil?

        if Float === found && found != 0
          return nil unless exception

          raise FloatDomainError, "Infinity"
        end
        found
      else
        return value if Numeric.__can?(value, :to_r)

        begin
          made = Numeric.__can?(value, :to_int) ? value.__send__(:to_int) : nil
        rescue Exception
          made = nil
        end
        Integer === made ? made : value
      end
    end

    def __whole_part(value)
      return value if Integer === value
      raise TypeError, "not an integer" unless Numeric === value && value.integer?

      value.to_i
    end

    def __convert_any(a, b, alone, exception)
      if nil.equal?(a) || (nil.equal?(b) && !alone)
        return nil unless exception

        raise TypeError, "can't convert nil into Rational"
      end
      a = __part(a, exception)
      return nil if nil.equal?(a)

      if alone
        return a if Rational === a
        return __raw(a, 1) if Integer === a
        return __from(a) if exception

        return begin
          __from(a)
        rescue Exception
          nil
        end
      end
      b = __part(b, exception)
      return nil if nil.equal?(b)
      return a if Rational === a && !(Float === b) && b == 1

      unless exception
        begin
          a = __from(a) unless Numeric === a
          b = __from(b) unless Numeric === b
        rescue Exception
          return nil
        end
      else
        a = __from(a, false) unless Numeric === a
        b = __from(b, false) unless Numeric === b
      end
      if Numeric === a && Numeric === b && !(a.integer? && b.integer?)
        begin
          a = __from(a)
        rescue Exception
          # Left as it is, then.
        end
        return b.equal?(1) ? a : a / b
      end
      a = __whole_part(a)
      return nil if !exception && !(Numeric === b && b.integer?)

      __new(a, __whole_part(b))
    end

    private def convert(a, b = (alone = true; nil))
      made = __convert(a, b, alone, true)
      Integer === a && (alone || Integer === b) ? __raw(made.numerator, made.denominator) : made
    end
  end
end

class Numeric
  def numerator = to_r.numerator
  def denominator = to_r.denominator

  def quo(other)
    return fdiv(other) if Float === other

    Rational.__from(self) / other
  end
end

class NilClass
  def to_r = Rational.__raw(0, 1)
  def rationalize(_eps = nil) = Rational.__raw(0, 1)
end

class String
  def to_r
    found = Rational.__read(self, false, true)
    raise FloatDomainError, "Infinity" if Float === found && found != 0

    found
  end
end

module Kernel
  private

  def Rational(a, b = (alone = true; nil), exception: true)
    unless exception == true || exception == false
      raise ArgumentError, "expected true or false as exception: #{exception.inspect}"
    end

    Rational.__convert(a, b, alone, exception)
  end
end
