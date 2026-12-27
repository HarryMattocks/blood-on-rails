class Regexp
  IGNORECASE = 1
  EXTENDED = 2
  MULTILINE = 4
  FIXEDENCODING = 16
  NOENCODING = 32

  class TimeoutError < RegexpError; end

  class << self
    alias compile new

    def linear_time?(source, options = nil, timeout: nil)
      return new(source, options, timeout: timeout).__linear? unless Regexp === source

      __rb_warn("flags ignored") unless options.nil?
      source.__linear?
    end
  end

  def initialize(source, options = nil, timeout: nil)
    if Regexp === source
      __rb_warn("flags ignored") unless options.nil?
      __copy_from(source)
    else
      bits =
        case options
        when Integer then options
        when nil, false then 0
        when true then IGNORECASE
        else
          text = String.try_convert(options)
          if text
            text.each_char.inject(0) do |all, c|
              all | ({ "i" => 1, "x" => 2, "m" => 4 }[c] || raise(ArgumentError, "unknown regexp option: #{text}"))
            end
          else
            __rb_warn("expected true or false as ignorecase: #{options.inspect}") if $VERBOSE
            IGNORECASE
          end
        end
      __init(source, bits)
    end
    __limit(timeout)
  end

  def named_captures = __groups.to_h
  def encoding = source.encoding
end

class MatchData
  class << self
    undef_method :new
    undef_method :allocate
  end

  def values_at(*indexes)
    all = nil
    indexes.flat_map do |i|
      case i
      when Integer, String, Symbol then [self[i]]
      else (all ||= to_a).values_at(i)
      end
    end
  end

  def named_captures(symbolize_names: false)
    return {} unless __regexp

    __regexp.names.to_h { |name| [symbolize_names ? name.to_sym : name, __group(name)] }
  end

  def deconstruct_keys(keys)
    return {} unless __regexp
    return named_captures(symbolize_names: true) if keys.nil?
    raise TypeError, "wrong argument type #{keys.class} (expected Array)" unless Array === keys
    return {} if __regexp.names.size < keys.size

    found = {}
    keys.each do |key|
      raise TypeError, "wrong argument type #{key.class} (expected Symbol)" unless Symbol === key

      text = __group(key)
      return found if text == false

      found[key] = text
    end
    found
  end
end

module Kernel
  private

  # What CRuby's own C code warns: silent only when $VERBOSE is nil.
  def __rb_warn(message)
    return if $VERBOSE.nil?

    place = caller(1, 1)&.first
    place = place && place[0, place.index(":in ") || place.size]
    $stderr.write("#{"#{place}: " if place}warning: #{message}\n")
  end
end
