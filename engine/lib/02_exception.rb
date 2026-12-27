class Exception
  def self.exception(*args, **opts, &block) = __new(*args, **opts, &block)
  def self.to_tty? = $stderr.respond_to?(:tty?) && $stderr.equal?(STDERR) && $stderr.tty? ? true : false

  def initialize(message = nil)
    @__message = message
  end

  def exception(message = (same = true))
    return self if same || message.equal?(self)

    copy = __clone
    copy.__message = message
    copy
  end

  # As in C, so that a program's own of these in Object do not come between an error and who raises it.
  define_method(:respond_to?, Kernel.instance_method(:respond_to?))
  define_method(:respond_to_missing?, Kernel.instance_method(:respond_to_missing?))
  define_method(:method_missing, BasicObject.instance_method(:method_missing))
  private :method_missing, :respond_to_missing?

  def __message=(message)
    @__message = message
  end

  def __message_now = @__message
  def message = to_s
  def to_s = @__message.nil? ? self.class.__to_s : String(@__message)

  # What `rb_get_message` gives: the message if the error answers for one, as a String or nil.
  def __message_text
    text = __maybe(self, :message, nil)
    String === text ? text : __try_string(text)
  end

  def detailed_message(highlight: nil, **)
    unless highlight.nil? || highlight == true || highlight == false
      raise ArgumentError, "expected true or false as highlight: #{highlight.inspect}"
    end

    text = __message_text || ""
    name = self.class.__to_s
    if text.empty?
      name = "unhandled exception" if instance_of?(RuntimeError)
      return highlight ? "\e[1;4m#{name}\e[m" : name
    end
    # The text may have broken characters.
    size = text.b.index("\n")
    first = size ? text.byteslice(0, size) : text
    rest = text.byteslice(size + 1..) if size
    rest = nil if rest&.empty?
    # A class without a name is left out.
    name = nil if name.start_with?("#")
    return "#{first}#{" (#{name})" if name}#{"\n#{rest}" if rest}" unless highlight

    out = "\e[1m#{first}#{" (\e[1;4m#{name}\e[m\e[1m)\e[m" if name}"
    out << "\n" << rest.b.split("\n", -1).map { |line| line.empty? ? line : "\e[1m#{line}\e[m".b }.join("\n").force_encoding(rest.encoding) if rest
    out
  end

  def backtrace = __trace_now

  def __trace_now
    @__backtrace = Thread::Backtrace.__lines(@__trace) if @__trace && !@__backtrace && !@__given
    @__backtrace
  end

  def backtrace_locations = @__trace && (@__locations ||= Thread::Backtrace.__locations(@__trace))
  def cause = @__cause

  def set_backtrace(lines)
    lines = Exception.__check_backtrace(lines)
    @__given = true
    @__backtrace = lines
  end

  def self.__check_backtrace(lines)
    return lines if lines.nil?
    return [lines] if String === lines
    raise TypeError, "backtrace must be Array of String" unless Array === lines && lines.all?(String)

    lines
  end

  def __set_cause(cause)
    raise TypeError, "exception object expected" unless cause.nil? || Exception === cause
    return if equal?(cause)

    seen = cause
    while seen
      raise ArgumentError, "circular causes" if (seen = seen.cause) && equal?(seen)
    end
    @__cause = cause
    cause&.__caused
  end

  def __caused = @__caused = true

  def __has_cause? = defined?(@__cause) ? true : false

  def inspect
    text = "#{self}"
    return self.class.__to_s if text.empty?

    text.include?("\n") ? "#<#{self.class.__to_s}:#{text.inspect}>" : "#<#{self.class.__to_s}: #{text}>"
  end

  def full_message(highlight: nil, order: nil, **opts)
    unless highlight.nil? || highlight == true || highlight == false
      raise ArgumentError, "expected true or false as highlight: #{highlight.inspect}"
    end
    unless order.nil? || order == :top || order == :bottom
      raise ArgumentError, "expected :top or :bottom as order: #{order.inspect}"
    end

    highlight = Exception.to_tty? if highlight.nil?
    opts = { highlight: highlight, **opts }
    parts = []
    __report(opts, order == :bottom, [], parts)
    return parts.join unless order == :bottom

    title = highlight ? "\e[1mTraceback\e[m" : "Traceback"
    "#{title} (most recent call last):\n#{parts.join}"
  end

  # Writes an error that nobody rescued. What its methods raise by then is dropped, with whatever they were to give.
  def __print
    lines = begin backtrace; rescue Exception; nil end
    text = begin detailed_message(highlight: Exception.to_tty?); rescue Exception; nil end
    parts = []
    begin
      __report({ highlight: Exception.to_tty? }, false, [], parts, [lines, text])
    rescue Exception
      nil
    end
    text = parts.join
    # C writes to the real one past any encoding.
    if $stderr.equal?(STDERR) && $stderr.internal_encoding then $stderr.syswrite(text) else $stderr.write(text) end
  end

  def __say_raised
    return if SystemExit === self

    at = Thread::Backtrace.__locations(@__trace || __trace)[0]
    text = to_s
    text = Kernel.instance_method(:to_s).bind_call(self) unless String === text
    $stderr.write("Exception `#{self.class}'#{" at #{at.path}:#{at.lineno}" if at} - #{text}\n")
  end

  # An error's text, its backtrace and its causes, in either order.
  def __report(opts, reverse, shown, parts, known = nil)
    if known then lines, text = known
    else
      lines = Exception.__check_backtrace(backtrace)
      text = detailed_message(**opts) if __answers?(self, :detailed_message)
    end
    text = __try_string(text) unless String === text
    if text.nil? || text.empty?
      text = text && instance_of?(RuntimeError) ? "unhandled exception" : self.class.__to_s
      text = "\e[1;4m#{text}\e[m" if opts[:highlight]
    end
    head = lines&.first || Exception.__position
    head = "#{head}: " if head
    first = "#{head}#{text}\n"
    trace = __trace_text(lines, reverse)
    because = @__cause
    because = nil if because && (!(Exception === because) || shown.any? { |e| e.equal?(because) })
    shown << because if because
    if reverse
      because&.__report(opts, reverse, shown, parts)
      parts << trace << first
    else
      parts << first << trace
      because&.__report(opts, reverse, shown, parts)
    end
  end

  def self.__position = caller(0, 1)&.first&.sub(/\A(.*):in `<main>'\z/m, '\1')

  def __trace_text(lines, reverse)
    return "" if lines.nil? || lines.size < 2

    count = lines.size
    width = (count - 1).to_s.size
    skip = SystemStackError === self && count > 18 ? 9 : -1
    left = count - 18 + 5
    if (limit = Thread::Backtrace.limit) >= 0 && count > limit + 2
      skip = limit + 1
      left = count - skip
    end
    out = ""
    i = 1
    while i < count
      if i == skip
        out << "\t ... #{left} levels...\n"
        i += left
        break if i >= count
      end
      line = lines[reverse ? count - i : i]
      out << "\t#{"#{(count - i).to_s.rjust(width)}: " if reverse}from #{line}\n" if String === line
      i += 1
    end
    out
  end

  def ==(other)
    return true if equal?(other)

    none = Hash::NONE__
    if other.class.equal?(self.class)
      message = other.__message_now
      trace = other.__trace_now
    else
      # Something else is asked for its exception, message and backtrace; an error on the way means it is not equal.
      begin
        other = __maybe(other, :exception, none)
      rescue Exception
        return false
      end
      return false if none.equal?(other) || !other.class.equal?(self.class)
      return false if none.equal?(message = __maybe(other, :message, none))
      return false if none.equal?(trace = __maybe(other, :backtrace, none))
    end
    # Each is asked whether it equals the other, as `rb_equal` asks.
    return false unless @__message.equal?(message) || @__message.__send__(:==, message)

    mine = __trace_now
    mine.equal?(trace) || mine.__send__(:==, trace)
  end
end

class NameError
  attr_reader :name

  def initialize(message = nil, name = nil, receiver: (none = true; nil))
    super(message)
    @__plain = true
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
  def initialize(message = nil, name = nil, args = nil, priv = false, receiver: (none = true; nil))
    none ? super(message, name) : super(message, name, receiver: receiver)
    @__args = args
    @__private = priv ? true : false
  end

  def args = @__args
  def private_call? = @__private || false
end

class FrozenError
  def initialize(message = nil, receiver: (none = true; nil))
    super(message)
    @__receiver = receiver unless none
  end

  def receiver
    raise ArgumentError, "no receiver is available" unless instance_variable_defined?(:@__receiver)

    @__receiver
  end
end

class KeyError < IndexError
  def initialize(message = nil, receiver: (none = true; nil), key: (keyless = true; nil))
    super(message)
    @__receiver = receiver unless none
    @__key = key unless keyless
  end

  def receiver
    raise ArgumentError, "no receiver is available" unless instance_variable_defined?(:@__receiver)

    @__receiver
  end

  def key
    raise ArgumentError, "no key is available" unless instance_variable_defined?(:@__key)

    @__key
  end
end

class StopIteration < IndexError
  def result = @__result
  def __result=(value)
    @__result = value
  end
end

class LocalJumpError
  def exit_value = @exit_value
  def reason = @reason || :noreason
  def __outermost? = @__outermost
end

class ClosedQueueError < StopIteration; end
class FloatDomainError < RangeError; end
class RegexpError < StandardError; end
class IOError < StandardError; end
class EOFError < IOError; end
class EncodingError < StandardError; end
class SyntaxError < ScriptError
  # The file that did not parse.
  def path = @__path
end

class SecurityError < Exception; end
class NoMatchingPatternError < StandardError; end

class NoMatchingPatternKeyError < NoMatchingPatternError
  def initialize(message = nil, matchee: (none = true; nil), key: (keyless = true; nil))
    super(message)
    @__matchee = matchee unless none
    @__key = key unless keyless
  end

  def matchee
    raise ArgumentError, "no matchee is available" unless instance_variable_defined?(:@__matchee)

    @__matchee
  end

  def key
    raise ArgumentError, "no key is available" unless instance_variable_defined?(:@__key)

    @__key
  end
end

class LoadError
  def initialize(message = nil, path: nil)
    super(message)
    @__path = path
  end

  def path = @__path
end

class SystemExit < Exception
  def initialize(*args)
    status = 0
    if args[0] == true || args[0] == false
      status = args.shift ? 0 : 1
    elsif !args.empty? && (Integer === args[0] || args[0].respond_to?(:to_int))
      status = args.shift.to_int
    end
    super(*args)
    @__status = status
  end

  def status = @__status
  def success? = @__status == 0
end

class SignalException < Exception
  def initialize(*args)
    number = args[0].respond_to?(:to_int) ? args[0].to_int : nil
    most = number ? 2 : 1
    unless args.size.__between?(1, most)
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected #{most == 2 ? "1..2" : 1})"
    end

    if number
      raise ArgumentError, "invalid signal number (#{number})" if number < 0 || number > 64

      text = args.size > 1 ? args[1] : (name = Signal.signame(number)) ? "SIG#{name}" : "SIG#{number}"
    else
      number, text = Signal.__named(args[0])
    end
    super(text)
    @__signo = number
  end

  def signo = @__signo
  def signm = message
end

class Interrupt < SignalException
  def initialize(message = nil) = super(2, message)
end

class UncaughtThrowError < ArgumentError
  def initialize(tag, value, message = nil)
    super(message)
    @__tag = tag
    @__value = value
  end

  def tag = @__tag
  def value = @__value
  def to_s = (text = super).include?("%p") ? text.sub("%p", @__tag.inspect) : text
end

module Math
  class DomainError < StandardError; end
end
