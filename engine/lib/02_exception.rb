class Exception
  def self.exception(*args, **opts, &block) = new(*args, **opts, &block)
  def self.to_tty? = false
  def self.===(other) = super

  def initialize(message = nil)
    @__message = message
  end

  def exception(message = (same = true))
    return self if same || message.equal?(self)

    copy = clone
    copy.instance_variable_set(:@__message, message)
    copy
  end

  def message = to_s.to_s
  def to_s = @__message.nil? ? self.class.name : @__message
  def detailed_message(highlight: false, **) = message.empty? ? self.class.name : "#{message} (#{self.class})"
  def backtrace = @__backtrace
  def cause = @__cause

  def backtrace_locations = nil

  def set_backtrace(lines)
    @__backtrace = String === lines ? [lines] : lines
  end

  def __set_cause(cause)
    raise TypeError, "exception object expected" unless cause.nil? || Exception === cause

    @__cause = cause unless equal?(cause)
  end

  def inspect
    text = to_s
    return self.class.to_s if text.empty?

    text.include?("\n") ? "#<#{self.class}: #{text.inspect}>" : "#<#{self.class}: #{text}>"
  end

  def full_message(highlight: false, order: :top, **)
    lines = backtrace || []
    head = detailed_message
    first, rest = head.split("\n", 2)
    out = "#{lines[0] || $0}: #{first}#{"\n#{rest}" if rest}"
    lines.drop(1).each { |line| out << "\n\tfrom #{line}" }
    out << "\n" if lines.size > 1
    if cause && !cause.equal?(self)
      out << "\n" unless out.end_with?("\n")
      out << cause.full_message
    end
    out
  end

  def ==(other)
    equal?(other) || (other.class == self.class && message == other.message && backtrace == other.backtrace)
  end
end

class NameError
  attr_reader :name

  def initialize(message = nil, name = nil, receiver: (none = true; nil))
    super(message)
    @__name = name
    @__receiver = receiver unless none
  end

  def name = @__name

  def receiver
    raise ArgumentError, "no receiver is available" unless instance_variable_defined?(:@__receiver)

    @__receiver
  end
end

class NoMethodError
  def initialize(message = nil, name = nil, args = [], priv = false, receiver: (none = true; nil))
    none ? super(message, name) : super(message, name, receiver: receiver)
    @__args = args
  end

  def args = @__args || []
end

class FrozenError
  def initialize(message = nil, receiver: (none = true; nil))
    super(message)
    @__receiver = receiver unless none
  end

  def receiver = @__receiver
end

class KeyError < IndexError
  def initialize(message = nil, receiver: nil, key: nil)
    super(message)
    @__receiver = receiver
    @__key = key
  end

  def receiver = @__receiver
  def key = @__key
end

class StopIteration < IndexError
  def result = @__result
  def __result=(value)
    @__result = value
  end
end

class ClosedQueueError < StopIteration; end
class FloatDomainError < RangeError; end
class FiberError < StandardError; end
class ThreadError < StandardError; end
class RegexpError < StandardError; end
class IOError < StandardError; end
class EOFError < IOError; end
class EncodingError < StandardError; end
class SyntaxError < ScriptError; end
class SecurityError < Exception; end
class NoMatchingPatternError < StandardError; end

class NoMatchingPatternKeyError < NoMatchingPatternError
  def initialize(message = nil, matchee: nil, key: nil)
    super(message)
    @__matchee = matchee
    @__key = key
  end

  def matchee = @__matchee
  def key = @__key
end

class LoadError
  def initialize(message = nil, path: nil)
    super(message)
    @__path = path
  end

  def path = @__path
end

class SystemExit < Exception
  def initialize(status = 0, message = "exit")
    super(message)
    @__status = status == true ? 0 : status == false ? 1 : status
  end

  def status = @__status
  def success? = @__status == 0
end

class SignalException < Exception; end
class Interrupt < SignalException; end

class UncaughtThrowError < ArgumentError
  def initialize(tag, value, message)
    super(message)
    @__tag = tag
    @__value = value
  end

  def tag = @__tag
  def value = @__value
end

module Math
  class DomainError < StandardError; end
end
