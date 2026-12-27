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

  def method(name) = __method(name, true) || __missing_method(name, true)

  def public_method(name)
    found = __method(name, true) or return __missing_method(name, false)
    case found.__visibility
    when 1 then raise NameError.new("method `#{name}' for class `#{self.class}' is private", name.to_sym, receiver: self)
    when 2 then raise NameError.new("method `#{name}' for class `#{self.class}' is protected", name.to_sym, receiver: self)
    end
    found
  end

  # A method object for what only method_missing answers.
  def __missing_method(name, all)
    name = name.to_str.to_sym unless Symbol === name
    if respond_to_missing?(name, all)
      receiver = self
      return __method_from(name, ->(*args, **opts, &block) { receiver.__send__(:method_missing, name, *args, **opts, &block) })
    end

    what = Module === self ? "#<Class:#{inspect}>" : self.class
    raise NameError.new("undefined method `#{name}' for class `#{what}'", name, receiver: self)
  end

  def singleton_method(name)
    found = __singleton_method(name)
    raise NameError.new("undefined singleton method `#{name}' for `#{self}'", name.to_sym, receiver: self) unless found

    found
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
      Kernel.__raise(ArgumentError.new("only cause is given with no arguments")) unless same
      error ||= RuntimeError.new("")
    elsif String === error
      error = plain && opts.empty? ? RuntimeError.new(error) : plain ? RuntimeError.new(error, **opts) : Kernel.__raise(TypeError.new("exception class/object expected"))
    elsif error.respond_to?(:exception)
      if plain then error = opts.empty? ? error.exception : error.exception(**opts)
      else error = opts.empty? ? error.exception(message) : error.exception(message, **opts)
      end
      Kernel.__raise(TypeError.new("exception object expected")) unless Exception === error
    else
      Kernel.__raise(TypeError.new("exception class/object expected"))
    end
    error.set_backtrace(trace) unless untraced || trace.nil?
    if same
      # An error raised again inside a rescue of what it caused must not become its own cause.
      error.__set_cause($!) unless none || error.__has_cause?
    else
      error.__set_cause(cause)
    end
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
  def warn(*messages, uplevel: nil, category: nil)
    return nil if $VERBOSE.nil? || messages.empty?

    text = messages[0]
    unless uplevel.nil?
      level = uplevel.to_int
      raise ArgumentError, "negative level (#{level})" if level < 0

      where = Thread::Backtrace.__locations(__trace).reject { |l| l.path.start_with?("<internal:") }[level]
    end
    if messages.size > 1 || !uplevel.nil? || !(String === text && text.end_with?("\n"))
      text = uplevel.nil? ? "" : where ? "#{where.path}:#{where.lineno}: warning: " : "warning: "
      Warning.__lines(messages, text)
    end
    unless category.nil?
      raise TypeError, "no implicit conversion of #{category.class} into Symbol" unless category.respond_to?(:to_sym)

      category = category.to_sym
      return nil unless Warning[category]
    end
    if Object.equal?(self) || !Warning.equal?(self)
      category.nil? || Warning.method(:warn).arity == 1 ? Warning.warn(text) : Warning.warn(text, category: category)
    else
      $stderr.write(text)
    end
    nil
  end

  # What CRuby's own code warns about, with the place in the program.
  def __rb_warn(message)
    return if $VERBOSE.nil?

    where = Thread::Backtrace.__locations(__trace)[0]
    Warning.warn("#{"#{where.path}:#{where.lineno}: " if where}warning: #{message}\n")
  end

  def __deprecated(message) = Warning[:deprecated] ? __rb_warn(message) : nil

  def __constant_again(name, was, _short)
    __rb_warn("already initialized constant #{name}")
    return if was == ":" || $VERBOSE.nil?

    Warning.warn("#{was}: warning: previous definition of #{name.split("::").last} was here\n")
  end

  def printf(format, *args)
    $stdout.write(format(format, *args))
    nil
  end

  def caller(from = 1, count = (all = true; nil)) = Thread::Backtrace.__cut(Thread::Backtrace.__lines(__trace), from, all ? nil : count)

  def caller_locations(from = 1, count = (all = true; nil))
    Thread::Backtrace.__cut(Thread::Backtrace.__locations(__trace), from, all ? nil : count)
  end

  def __dir_of(path) = File.dirname(File.realpath(path))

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
  def fork = raise(NotImplementedError, "fork() function is unimplemented on this machine")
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

