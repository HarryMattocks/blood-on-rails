class NilClass
  TEXT = "".dup.force_encoding(Encoding::US_ASCII).freeze
  private_constant :TEXT

  def to_s = TEXT
  def to_a = []
  def to_h = {}
  def to_i = 0
  def to_f = 0.0
  def to_c = Complex(0, 0)
  def to_r = Rational(0, 1)

  def rationalize(*args)
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0..1)" if args.size > 1

    Rational(0, 1)
  end

  def nil? = true
  def &(_other) = false
  def |(other) = other ? true : false
  alias ^ |
  def =~(_other) = nil
  def ===(other) = equal?(other)
end

class TrueClass
  TEXT = "true".dup.force_encoding(Encoding::US_ASCII).freeze
  private_constant :TEXT

  def to_s = TEXT
  alias inspect to_s
  def &(other) = other ? true : false
  def |(_other) = true
  def ^(other) = !other
  def ===(other) = equal?(other)
end

class FalseClass
  TEXT = "false".dup.force_encoding(Encoding::US_ASCII).freeze
  private_constant :TEXT

  def to_s = TEXT
  alias inspect to_s
  def &(_other) = false
  def |(other) = other ? true : false
  alias ^ |
  def ===(other) = equal?(other)
end
