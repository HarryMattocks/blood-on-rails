# The Ruby half of the core library. Methods named __like_this are built into the engine (src/*.blood).

module Kernel
  def =~(_other) = nil
  def !~(other) = !(self =~ other)
  def <=>(other) = equal?(other) || self == other ? 0 : nil
  def itself = self
  def then = block_given? ? yield(self) : to_enum(:then)
  alias yield_self then

  def tap
    yield self
    self
  end

  def dup
    copy = __copy(false)
    copy.__send__(:initialize_dup, self) unless copy.equal?(self)
    copy
  end

  def clone(freeze: nil)
    unless freeze.nil? || freeze == true || freeze == false
      raise ArgumentError, "unexpected value for freeze: #{freeze.class}"
    end

    copy = __copy(true)
    return copy if copy.equal?(self)

    freeze.nil? ? copy.__send__(:initialize_clone, self) : copy.__send__(:initialize_clone, self, freeze: freeze)
    copy.freeze if freeze || (freeze.nil? && frozen?)
    copy
  end

  def method(name)
    __method(name, true) || begin
      if respond_to_missing?(name.to_sym, true)
        receiver = self
        missing = name.to_sym
        ->(*args, **opts, &block) { receiver.__send__(:method_missing, missing, *args, **opts, &block) }
      else
        what = Class === self || Module === self ? "class `#<Class:#{self}>'" : "class `#{self.class}'"
        raise NameError.new("undefined method `#{name}' for #{what}", name.to_sym, receiver: self)
      end
    end
  end

  def public_method(name) = method(name)
  def singleton_method(name)
    raise NameError.new("undefined singleton method `#{name}' for #{inspect}", name.to_sym, receiver: self) unless singleton_methods(false).include?(name.to_sym)

    method(name)
  end

  def define_singleton_method(name, body = nil, &block) = singleton_class.define_method(name, body || block)
  def methods(all = true) = all ? singleton_class.instance_methods : singleton_methods(false)
  def public_methods(all = true) = singleton_class.public_instance_methods(all)
  def private_methods(all = true) = singleton_class.private_instance_methods(all)
  def protected_methods(all = true) = singleton_class.protected_instance_methods(all)

  def display(port = $stdout)
    port.write(self)
    nil
  end

  def instance_variable_names = instance_variables.map(&:to_s)
  def to_enum(name = :each, *args, **opts, &size) = Enumerator.__for(self, name, args, opts, size)
  alias enum_for to_enum

  private

  def initialize_copy(_other) = self
  def initialize_dup(other) = initialize_copy(other)
  def initialize_clone(other, freeze: nil) = initialize_copy(other)

  def raise(error = (none = true; $!), message = (plain = true), trace = (untraced = true), cause: (same = true), **opts)
    if none
      error ||= RuntimeError.new("unhandled exception")
    elsif String === error
      error = opts.empty? ? RuntimeError.new(error) : RuntimeError.new(error, **opts)
    elsif error.respond_to?(:exception)
      message = opts if plain && !opts.empty?
      error = plain && opts.empty? ? error.exception : error.exception(message)
      Kernel.__raise(TypeError.new("exception object expected")) unless Exception === error
    else
      Kernel.__raise(TypeError.new("exception class/object expected"))
    end
    error.set_backtrace(trace) unless untraced
    error.__set_cause(cause) unless same
    __raise(error)
  end
  alias fail raise

  def loop
    return to_enum(:loop) { Float::INFINITY } unless block_given?

    begin
      yield while true
    rescue StopIteration => e
      e.result
    end
  end

  def catch(tag = Object.new)
    yield tag
  rescue UncaughtThrowError => e
    e.tag.equal?(tag) ? e.value : __raise(e)
  end

  def throw(tag, value = nil)
    __raise(UncaughtThrowError.new(tag, value, "uncaught throw #{tag.inspect}"))
  end

  def puts(*items) = $stdout.puts(*items)
  def print(*items) = $stdout.print(*items)
  def putc(item) = $stdout.putc(item)

  def p(*items)
    items.each { |item| $stdout.puts(item.inspect) }
    items.size > 1 ? items : items[0]
  end

  def pp(*items) = p(*items)
  def warn(*items, uplevel: nil, category: nil)
    $stderr.puts(*items) unless items.empty? || $VERBOSE.nil?
    nil
  end

  def printf(format, *args)
    $stdout.write(format(format, *args))
    nil
  end

  def caller(from = 1, count = nil)
    lines = __backtrace(0).drop(from)
    count ? lines.first(count) : lines
  end

  def abort(message = nil)
    $stderr.puts(message) if message
    exit(1)
  end

  def exit(status = true)
    raise SystemExit.new(status == true ? 0 : status == false ? 1 : status)
  end

  def exit!(status = 0) = exit(status)

  def at_exit(&block)
    ($__at_exit ||= []) << block
    block
  end

  def Integer(value, base = nil, exception: true)
    case value
    when Integer then return value
    when Float
      return exception ? value.to_i : (value.finite? ? value.to_i : nil)
    when String
      found = value.__to_i(base || 0)
      return found if found
      return nil unless exception

      raise ArgumentError, "invalid value for Integer(): #{value.inspect}"
    when nil
      return nil unless exception

      raise TypeError, "can't convert nil into Integer"
    end
    return value.to_int if value.respond_to?(:to_int)
    return value.to_i if value.respond_to?(:to_i)
    return nil unless exception

    raise TypeError, "can't convert #{value.class} into Integer"
  end

  def Float(value, exception: true)
    case value
    when Float then value
    when Numeric then value.to_f
    when String
      value.__to_f(true) || (exception ? raise(ArgumentError, "invalid value for Float(): #{value.inspect}") : nil)
    when nil then exception ? raise(TypeError, "can't convert nil into Float") : nil
    else
      return value.to_f if value.respond_to?(:to_f)

      exception ? raise(TypeError, "can't convert #{value.class} into Float") : nil
    end
  end

  def String(value) = value.respond_to?(:to_str) ? value.to_str : value.to_s

  def Array(value)
    return [] if value.nil?
    return value.to_ary if value.respond_to?(:to_ary)
    return value.to_a if value.respond_to?(:to_a)

    [value]
  end

  def Hash(value)
    return {} if value.nil? || value == []
    raise TypeError, "can't convert #{value.class} into Hash" unless value.respond_to?(:to_hash)

    value.to_hash
  end

  def require(name)
    path = name.respond_to?(:to_path) ? name.to_path : name.to_str
    __find_feature(path) { |full| return __load(full, true) }
    return false if $__built_in.include?(path.delete_suffix(".rb").delete_suffix(".so"))

    raise LoadError.new("cannot load such file -- #{path}", path: path)
  end

  def require_relative(name)
    from = __caller_path
    require(File.expand_path(name, File.dirname(from)))
  end

  def load(name, _wrap = false)
    done = __load(name, false)
    raise LoadError.new("cannot load such file -- #{name}", path: name) if done.nil?

    true
  end

  def autoload(name, path) = Object.autoload(name, path)
  def srand(seed = 0) = 0
  def sleep(time = nil) = time.to_i
  def __method__ = nil
end

class NilClass
  def to_s = ""
  def to_a = []
  def to_h = {}
  def to_i = 0
  def to_f = 0.0
  def &(_other) = false
  def |(other) = other ? true : false
  def =~(_other) = nil
end

class TrueClass
  def to_s = "true"
  alias inspect to_s
  def &(other) = other ? true : false
  def |(_other) = true
  def ^(other) = !other
end

class FalseClass
  def to_s = "false"
  alias inspect to_s
  def &(_other) = false
  def |(other) = other ? true : false
  def ^(other) = other ? true : false
end

