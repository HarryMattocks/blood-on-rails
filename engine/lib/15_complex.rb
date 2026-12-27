# Complex. Reading one from text is in src/ratio.blood.
class Numeric
  def real = self
  def imaginary = 0
  alias imag imaginary
  def i = Complex.__raw(0, self)
  def to_c = Complex.__raw(self, 0)
  def abs2 = self * self
  def arg = negative? ? Math::PI : 0
  alias angle arg
  alias phase arg
  def rectangular = [self, 0]
  alias rect rectangular
  def polar = [abs, arg]
  def conj = self
  alias conjugate conj
end

class Complex < Numeric
  Comparable.instance_methods(false).each { |name| undef_method(name) if name != :== }
  undef_method :%, :div, :divmod, :floor, :ceil, :modulo, :remainder, :round, :step, :truncate, :i, :positive?, :negative?

  def real = @__real
  def imaginary = @__imaginary
  alias imag imaginary
  def real? = false
  def to_c = self
  def rectangular = [@__real, @__imaginary]
  alias rect rectangular
  def polar = [abs, arg]
  def arg = Math.atan2(@__imaginary, @__real)
  alias angle arg
  alias phase arg
  def conjugate = __like(@__real, -@__imaginary)
  alias conj conjugate
  def -@ = __like(-@__real, -@__imaginary)
  def abs2 = Complex.__add(Complex.__mul(@__real, @__real), Complex.__mul(@__imaginary, @__imaginary))
  def finite? = @__real.finite? && @__imaginary.finite? ? true : false
  def infinite? = @__real.infinite? || @__imaginary.infinite? ? 1 : nil
  def hash = [Complex, @__real, @__imaginary].hash
  def __real? = @__imaginary == 0

  def abs
    if @__real == 0
      size = @__imaginary.abs
      return Float === @__real && !(Float === @__imaginary) ? size.to_f : size
    end
    if @__imaginary == 0
      size = @__real.abs
      return Float === @__imaginary && !(Float === @__real) ? size.to_f : size
    end
    Math.hypot(@__real, @__imaginary)
  end
  alias magnitude abs

  # What Complex.__new gives, of the receiver's class.
  def __made(real, imaginary)
    return __like(real, imaginary) unless Complex === real || Complex === imaginary

    Complex.__new(real, imaginary)
  end

  def +(other)
    return __made(Complex.__add(@__real, other.real), Complex.__add(@__imaginary, other.imaginary)) if Complex === other
    return __made(Complex.__add(@__real, other), @__imaginary) if Numeric === other && other.real?

    __coerce(other, :+)
  end

  def -(other)
    return __made(Complex.__sub(@__real, other.real), Complex.__sub(@__imaginary, other.imaginary)) if Complex === other
    return __made(Complex.__sub(@__real, other), @__imaginary) if Numeric === other && other.real?

    __coerce(other, :-)
  end

  def *(other)
    return __made(*Complex.__product(@__real, @__imaginary, other.real, other.imaginary)) if Complex === other
    return __made(Complex.__mul(@__real, other), Complex.__mul(@__imaginary, other)) if Numeric === other && other.real?

    __coerce(other, :*)
  end

  def /(other) = __divide(other, :quo)
  alias quo /
  def fdiv(other) = __divide(other, :fdiv)

  def __divide(other, how)
    if Complex === other
      a = @__real
      b = @__imaginary
      c = other.real
      d = other.imaginary
      exact = !(Float === a || Float === b || Float === c || Float === d)
      if c.abs > d.abs
        r = d.__send__(how, c)
        n = Complex.__mul(c, Complex.__add(1, Complex.__mul(r, r)))
        x = Complex.__add(a, Complex.__mul(b, r)).__send__(how, n)
        y = Complex.__sub(b, Complex.__mul(a, r)).__send__(how, n)
      else
        r = c.__send__(how, d)
        n = Complex.__mul(d, Complex.__add(1, Complex.__mul(r, r)))
        x = Complex.__add(Complex.__mul(a, r), b).__send__(how, n)
        y = Complex.__sub(Complex.__mul(b, r), a).__send__(how, n)
      end
      return exact ? __made(Complex.__plain(x), Complex.__plain(y)) : __made(x, y)
    end
    if Numeric === other && other.real?
      return __made(Complex.__plain(@__real.__send__(how, other)), Complex.__plain(@__imaginary.__send__(how, other)))
    end

    __coerce(other, how)
  end

  def **(other)
    return Complex.__raw(1, 0) if Numeric === other && !(Float === other) && other == 0

    other = other.numerator if Rational === other && other.denominator == 1
    other = other.real if Complex === other && !(Float === other.imaginary) && other.imaginary == 0
    return Complex.__raw(@__real, @__imaginary) if other.equal?(1)

    found = Integer === other && __turned_power(other)
    return found if found

    if Complex === other
      size = abs
      angle = arg
      a = other.real
      b = other.imaginary
      return Complex.polar(Math.exp(Complex.__sub(Complex.__mul(a, Math.log(size)), Complex.__mul(b, angle))),
                           Complex.__add(Complex.__mul(angle, a), Complex.__mul(b, Math.log(size))))
    end
    if Integer === other && other.abs < 4611686018427387904
      return 1.quo(self).__whole_power(-other) if other < 0

      return __whole_power(other)
    end
    if Numeric === other && other.real?
      __power_too_big if Integer === other
      return Complex.polar(abs**other, Complex.__mul(arg, other))
    end

    __coerce(other, :**)
  end

  # A number on an axis or a diagonal turns by whole eighths, so its powers are exact.
  def __turned_power(n)
    if @__imaginary == 0
      x = @__real
      turn = 0
    elsif @__real == 0
      x = @__imaginary
      turn = 2
    elsif @__real == @__imaginary
      x = @__real
      turn = 1
    elsif @__real == -@__imaginary
      x = @__imaginary
      turn = 3
    else
      return
    end
    if x < 0
      x = -x
      turn += 4
    end
    if turn.even?
      size = x**n
    else
      size = (2 * x * x)**(n / 2)
      size *= x if n.odd?
    end
    none = Float === size ? 0.0 : Rational === size ? Rational.__raw(0, 1) : 0
    eighth = turn * n % 8
    real = eighth == 2 || eighth == 6 ? none : eighth < 2 || eighth == 7 ? size : -size
    imaginary = eighth % 4 == 0 ? none : eighth < 4 ? size : -size
    Complex.__raw(real, imaginary)
  end

  def __whole_power(n)
    xr = zr = @__real
    xi = zi = @__imaginary
    if xi == 0
      zr **= n
    elsif xr == 0
      zi **= n
      zi = -zi if n[1] == 1
      zr, zi = zi, zr if n.even?
    else
      n -= 1
      while n > 0
        while n.even?
          xr, xi = Complex.__sub(Complex.__mul(xr, xr), Complex.__mul(xi, xi)), Complex.__mul(Complex.__mul(2, xr), xi)
          n /= 2
        end
        zr, zi = Complex.__product(zr, zi, xr, xi)
        n -= 1
      end
    end
    Complex.__raw(zr, zi)
  end

  def ==(other)
    return @__real == other.real && @__imaginary == other.imaginary if Complex === other
    return @__real == other && @__imaginary == 0 if Numeric === other && other.real?

    other == self ? true : false
  end

  def eql?(other)
    Complex === other && @__real.class == other.real.class && @__imaginary.class == other.imaginary.class && self == other
  end

  def <=>(other)
    return __compare_with(other) unless Numeric === other
    return nil unless @__imaginary == 0
    return other.imaginary == 0 ? @__real <=> other.real : nil if Complex === other

    other.real? ? @__real <=> other : @__real.__compare_with(other)
  end

  def coerce(other)
    return [other, self] if Complex === other
    return [Complex.__raw(other, 0), self] if Numeric === other && other.real?

    raise TypeError, "#{other.class} can't be coerced into #{self.class}"
  end

  def denominator = Complex.__denominator(@__real).lcm(Complex.__denominator(@__imaginary))

  def numerator
    all = denominator
    Complex.__raw(@__real.numerator * (all / Complex.__denominator(@__real)),
                  @__imaginary.numerator * (all / Complex.__denominator(@__imaginary)))
  end

  def to_s = __text(@__real.to_s, @__imaginary.abs.to_s)
  def inspect = "(#{__text(@__real.inspect, @__imaginary.abs.inspect)})"

  def __text(real, imaginary)
    minus = Float === @__imaginary ? !@__imaginary.nan? && @__imaginary.__minus? : @__imaginary < 0
    text = "#{real}#{minus ? "-" : "+"}#{imaginary}"
    text << "*" unless text.getbyte(-1).between?(48, 57)
    text << "i"
  end

  def __real_only(to)
    return @__real if !(Float === @__imaginary) && @__imaginary == 0

    raise RangeError, "can't convert #{self} into #{to}"
  end
  def to_i = __real_only("Integer").to_i
  def to_f = __real_only("Float").to_f
  def to_r = __real_only("Rational").to_r
  def rationalize(*eps)
    raise ArgumentError, "wrong number of arguments (given #{eps.size}, expected 0..1)" if eps.size > 1

    __real_only("Rational").rationalize(*eps)
  end

  private def marshal_dump = [@__real, @__imaginary]

  class << self
    undef_method :new, :allocate

    # Adding an exact zero, or multiplying by an exact one, keeps the other as it is, signed zeros too.
    def __add(x, y)
      return x.__send__(:+, y) unless x.class.__as_made?(:+)
      return y if Integer === x && x == 0
      return x if Integer === y && y == 0

      x + y
    end

    def __sub(x, y)
      return x.__send__(:-, y) unless x.class.__as_made?(:-)

      Integer === y && y == 0 ? x : x - y
    end

    def __mul(x, y)
      return x.__send__(:*, y) unless x.class.__as_made?(:*)

      if Integer === x
        return 0 if Integer === y && (x == 0 || y == 0)
        return y if x == 1
      end
      Integer === y && y == 1 ? x : x * y
    end

    # A zero wins over an infinity here.
    def __safe_mul(a, b)
      a_zero = a == 0
      b_zero = b == 0
      a = a.__minus? ? -1.0 : 1.0 if !a_zero && b_zero && Float === a && !a.nan?
      b = b.__minus? ? -1.0 : 1.0 if !b_zero && a_zero && Float === b && !b.nan?
      __mul(a, b)
    end

    def __product(a, b, c, d) = [__sub(__safe_mul(a, c), __safe_mul(b, d)), __add(__safe_mul(a, d), __safe_mul(b, c))]
    def __plain(x) = Rational === x && x.denominator == 1 ? x.numerator : x
    def __denominator(x) = Rational === x || Float === x ? x.denominator : 1

    # The parts may be complex themselves, when some other kind of number answered with one.
    def __new(real, imaginary)
      if Complex === imaginary
        return __raw(__sub(real.real, imaginary.imaginary), __add(real.imaginary, imaginary.real)) if Complex === real

        return __raw(__sub(real, imaginary.imaginary), __add(0, imaginary.real))
      end
      Complex === real ? __raw(real.real, __add(real.imaginary, imaginary)) : __raw(real, imaginary)
    end

    def __real(x)
      case x
      when Integer, Float, Rational then x
      when Complex
        raise TypeError, "not a real" unless x.imaginary == 0

        x.real
      else
        raise TypeError, "not a real" unless Numeric === x && x.real?

        x
      end
    end

    def rectangular(real, imaginary = 0) = __raw(__real(real), __real(imaginary))
    alias rect rectangular

    def polar(size, angle = 0)
      x = __real(size)
      y = __real(angle)
      return __raw(x, 0.0) if x == 0 || y == 0
      return __new(__mul(x, Math.cos(y)), __mul(x, Math.sin(y))) unless Float === y

      if y == Math::PI
        __raw(-x, 0.0)
      elsif y == Math::PI / 2
        __raw(0.0, x)
      elsif y == Math::PI / 2 + Math::PI
        __raw(0.0, -x)
      else
        __raw(__mul(x, Math.cos(y)), __mul(x, Math.sin(y)))
      end
    end

    # Of a size and an angle in half turns.
    def __polar_pi(size, turns)
      whole = turns.truncate
      part = turns - whole
      if part == 0.5 || part == -0.5
        size = -size if whole.odd? ^ (part < 0)
        __raw(0.0, size)
      elsif part == 0
        whole.odd? ? -size : size
      else
        __raw(size * Math.cos(turns * Math::PI), size * Math.sin(turns * Math::PI))
      end
    end

    def __number(text)
      return text if Integer === text
      return text.to_r if text.include?("/")

      text.include?(".") || text.include?("e") || text.include?("E") ? text.to_f : text.to_i
    end

    def __read(text, strict)
      good, polar, a, b = __scan(text, strict)
      return if strict && !good

      polar ? self.polar(__number(a), __number(b)) : __new(__number(a), __number(b))
    end

    def __part(value, exception)
      if String === value
        if Numeric.__null?(value)
          return unless exception

          raise ArgumentError, "string contains null byte"
        end
        text = value
        value = __read(text, true)
        if value.nil?
          return unless exception

          raise ArgumentError, "invalid value for convert(): #{text.inspect}"
        end
      end
      Complex === value && !(Float === value.imaginary) && value.imaginary == 0 ? value.real : value
    end

    def __from(value)
      raise TypeError, "can't convert #{Numeric.__name(value)} into Complex" unless Numeric.__can?(value, :to_c)

      made = value.__send__(:to_c)
      return made if Complex === made

      raise TypeError, "can't convert #{Numeric.__name(value)} to Complex (#{Numeric.__name(value)}#to_c gives #{Numeric.__name(made)})"
    end

    def __convert(a, b, alone, exception)
      if nil.equal?(a) || (nil.equal?(b) && !alone)
        return nil unless exception

        raise TypeError, "can't convert nil into Complex"
      end
      a = __part(a, exception)
      return nil if nil.equal?(a)

      if alone
        return a if Complex === a || (Numeric === a && !a.real?)
        return __raw(__real(a), 0) if Numeric === a
        return __from(a) if exception

        return begin
          __from(a)
        rescue Exception
          nil
        end
      end
      b = __part(b, exception)
      return nil if nil.equal?(b)
      return a if Complex === a && !(Float === b) && b == 0
      if Numeric === a && Numeric === b && !((Complex === a ? a.__real? : a.real?) && (Complex === b ? b.__real? : b.real?))
        return __add(a, __mul(b, I))
      end
      return nil unless exception || Integer === b || Float === b || Rational === b

      __raw(__real(a), __real(b))
    end

    private def convert(a, b = (alone = true; nil))
      made = __convert(a, b, alone, true)
      Numeric === a && a.real? && (alone || (Numeric === b && b.real?)) ? __raw(made.real, made.imaginary) : made
    end
  end

  I = __raw(0, 1)
end

class Float
  def arg = nan? ? self : __minus? ? Math::PI : 0
  alias angle arg
  alias phase arg
end

class NilClass
  def to_c = Complex.__raw(0, 0)
end

class String
  def to_c = Complex.__read(self, false)
end

module Kernel
  private

  def Complex(a, b = (alone = true; nil), exception: true)
    unless exception == true || exception == false
      raise ArgumentError, "expected true or false as exception: #{exception.inspect}"
    end
    return a if Complex === a && alone

    Complex.__convert(a, b, alone, exception)
  end
end
