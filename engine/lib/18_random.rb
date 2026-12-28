# Random and the methods that take one. The generator is in src/random.blood.
class Random::Base
  def initialize(seed = (none = true))
    __check_frozen
    Random.__start(self, none ? Random.new_seed : Integer.__int(seed))
  end

  def rand(*max) = Random.__checked(self, max)
  def bytes(n) = Random.__bytes(self, Integer.__int(n))

  def seed
    Random.__state(self) unless @__seed
    @__seed
  end
end

class Random
  def initialize_copy(other)
    return self if equal?(other)

    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
    raise TypeError, "initialize_copy should take same class object" unless other.class == self.class

    Random.__restore(self, *Random.__state(other), other.seed)
  end

  def ==(other) = self.class == other.class && Random.__state(self) == Random.__state(other) && seed == other.seed

  private

  def state = Random.__state(self)[0]
  def left = Random.__state(self)[1]
  def marshal_dump = [*Random.__state(self), seed]

  def marshal_load(dump)
    raise TypeError, "wrong argument type #{dump.class} (expected Array)" unless Array === dump
    raise ArgumentError, "wrong dump data" unless dump.size.__between?(1, 3)

    Random.__restore(self, Integer.__int(dump[0]), dump.size > 1 ? dump[1] : 1, dump.size > 2 ? Integer.__int(dump[2]) : 0)
  end

  class << self
    def rand(*max) = __checked(self, max)
    def bytes(n) = __bytes(Random, Integer.__int(n))

    def seed
      __state(Random) unless @__seed
      @__seed
    end

    def srand(seed = (none = true))
      seed = none ? new_seed : Integer.__int(seed)
      old = Random.seed
      __start(Random, seed)
      old
    end

    # One of its subclasses still means the generator all share.
    def __source(from) = Class === from && from <= Random ? Random : from

    def __checked(from, args)
      from = __source(from)
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0..1)" if args.size > 1
      return __real(from, true) if args.empty?

      max = args[0]
      found = __below(from, max)
      Integer.__int(max) if found == false
      raise ArgumentError, "invalid argument - #{max}" if found.nil?

      found
    end

    # A number below a number, or in a range. nil when there is none, false when `max` is neither.
    def __below(from, max)
      return nil if max.nil?

      unless Float === max
        whole = __to_int(max)
        return whole > 0 ? __int(from, whole - 1) : nil if whole
      end
      if Numeric === max
        top = __finite(max.to_f)
        return nil if top < 0

        found = __real(from, true)
        return top > 0 ? found * top : found
      end
      __in(from, max)
    end

    def __to_int(value)
      return value if Integer === value
      return nil unless value.respond_to?(:to_int, true)

      made = value.__send__(:to_int)
      return made if made.nil? || Integer === made

      raise TypeError, "can't convert #{value.class} to Integer (#{value.class}#to_int gives #{made.class})"
    end

    def __finite(x) = x.finite? ? x : raise(Errno::EDOM)

    def __in(from, range)
      unless Range === range
        return false if Enumerator::ArithmeticSequence === range
        return false unless range.respond_to?(:begin) && range.respond_to?(:end) && range.respond_to?(:exclude_end?)
      end
      low = range.begin
      high = range.end
      open = range.exclude_end?
      raise Errno::EDOM if low.nil? || high.nil?
      return false unless high.respond_to?(:-, true)

      size = high.__send__(:-, low)
      raise Errno::EDOM if size.nil?
      return false if size == false

      if !(Float === size) && (whole = __to_int(size))
        whole -= 1 if open
        return nil if whole < 0

        return low + __int(from, whole)
      end
      return low unless Numeric === size

      size = size.to_f
      if size.infinite?
        bottom = __finite(low.to_f) / 2.0
        top = __finite(high.to_f) / 2.0
        middle = top + bottom
        return (__real(from, open) - 0.5) * (top - bottom) * 2 + middle
      end
      raise Errno::EDOM if size.nan?
      return nil if size < 0 || (size == 0 && open)

      found = size == 0 ? 0.0 : __real(from, open) * size
      Numeric === low ? found + low.to_f : low + found
    end

    private

    def state = __state(Random)[0]
    def left = __state(Random)[1]
  end

  module Formatter
    def random_number(*max)
      raise ArgumentError, "wrong number of arguments (given #{max.size}, expected 0..1)" if max.size > 1

      from = Random.__source(self)
      return Random.__real(from, true) if max.empty?

      found = Random.__below(from, max[0])
      raise ArgumentError, "invalid argument - #{max[0]}" if found == false

      found.nil? ? Random.__real(from, true) : found
    end
    alias rand random_number
  end

  class Base
    include Formatter
    extend Formatter
  end
end

module Kernel
  private

  def __rand(max = nil)
    return Random.__real(Random, true) if max.nil?

    found = Integer === max ? false : Random.__in(Random, max)
    return found unless found == false

    max = Integer.__int(max)
    max == 0 ? Random.__real(Random, true) : Random.__int(Random, max.abs - 1)
  end

  def srand(*seed) = Random.srand(*seed)
end

class Array
  def shuffle!(random: Random) = __shuffle(Random.__source(random))
  def shuffle(random: Random) = [*self].__shuffle(Random.__source(random))
  def sample(n = (one = true; nil), random: Random) = __sample(Random.__source(random), one, n)
end
