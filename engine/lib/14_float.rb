class Float
  # By name, as C calls it, once a program has a `/` of its own.
  def quo(other) = Float.__as_made?(:/) ? self / other : Numeric.__by_name(self, :/, other)
  alias fdiv quo
end

class String
  def to_f = __to_f(false)
end

module Kernel
  private

  def Float(value, exception: true)
    unless exception == true || exception == false
      raise ArgumentError, "expected true or false as exception: #{exception.inspect}"
    end

    case value
    when Float then return value
    when Integer then return value.to_f
    when String
      if Numeric.__null?(value)
        return unless exception

        raise ArgumentError, "string for Float contains null byte"
      end
      found = value.__to_f(true)
      raise ArgumentError, "invalid value for Float(): #{value.b.inspect}" if !found && exception
      return found
    end
    return if !exception && (value.nil? || true.equal?(value) || false.equal?(value))

    begin
      from = value.nil? || true.equal?(value) || false.equal?(value) ? value.inspect : value.class
      raise TypeError, "can't convert #{from} into Float" unless from.is_a?(Module) && value.respond_to?(:to_f, true)
      found = value.__send__(:to_f)
      return found if Float === found

      raise TypeError, "can't convert #{from} to Float (#{from}#to_f gives #{found.class})"
    rescue Exception
      raise if exception
    end
  end
end
