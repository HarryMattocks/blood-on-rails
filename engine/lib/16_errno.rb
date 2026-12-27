# System errors. What a number means and which names exist come from the system (src/os.blood).
class SystemCallError
  class << self
    # `new` with a number gives the Errno class for it.
    def new(*args, **opts, &block)
      return super unless equal?(SystemCallError)

      args << opts unless opts.empty?
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 1..3)" unless args.size.__between?(1, 3)

      message, number, where = args
      message, number = nil, message if args.size == 1 && Integer === message
      made = ((number && Errno.__known(Errno.__int(number))) || self).allocate
      made.__fill(message, number, where)
      made
    end

    def exception(...) = __new(...)

    def ===(other)
      if !(Exception === other && other.class.ancestors.include?(SystemCallError))
        return false unless other.respond_to?(:errno)
      elsif equal?(SystemCallError)
        return true
      end
      other.errno == self::Errno
    end
  end

  def initialize(message = nil, *more)
    known = self.class.const_defined?(:Errno)
    raise ArgumentError, "wrong number of arguments (given #{more.size + 1}, expected #{known ? "0..2" : "1..3"})" if more.size > (known ? 1 : 2)

    if known
      __fill(message, self.class::Errno, more[0])
    elsif more.empty? && Integer === message
      __fill(nil, message, nil)
    else
      __fill(message, *more)
    end
  end

  def __fill(message, number = nil, where = nil)
    text = number ? Errno.__text(Errno.__int(number)) : "unknown error"
    text = "#{text}#{" @ #{where}" unless where.nil?} - #{Errno.__str(message)}" unless message.nil?
    @__message = text
    @__errno = number
  end

  def errno = @__errno
end

module Errno
  class NOERROR < SystemCallError
    Errno = 0
  end
  @known = { 0 => NOERROR }
  __list.each do |name, number|
    if number == 0
      const_set(name, NOERROR)
    elsif (same = @known[number])
      const_set(name, same)
    else
      made = Class.__new(SystemCallError)
      const_set(name, made)
      made.const_set(:Errno, number)
      @known[number] = made
    end
  end

  class << self
    def __known(number) = @known[number]

    # The class for a number, made when the system gives one Ruby has no name for.
    def __class(number)
      @known[number] ||= const_set("E#{number.to_s.rjust(3, "0")}", Class.__new(SystemCallError)).tap { |c| c.const_set(:Errno, number) }
    end
  end
end
