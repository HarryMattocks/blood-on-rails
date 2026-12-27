# The Ruby half of the core library. Methods named __like_this are built into the engine (src/*.blood).

module Kernel
  def !~(other) = !(self =~ other)
  def <=>(other) = equal?(other) || self == other ? 0 : nil
  def itself = self
  def then = block_given? ? yield(self) : __to_enum(:then) { 1 }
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
    if copy.equal?(self)
      raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

      return copy
    end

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

  def define_singleton_method(name, body = (none = true; nil), &block)
    raise ArgumentError, "tried to create Proc object without a block" if none && !block

    singleton_class.define_method(name, none ? block : body)
  end
  def methods(all = true) = all ? __method_names(true, 4) : singleton_methods(false)
  def public_methods(all = true) = __method_names(all, 0)
  def private_methods(all = true) = __method_names(all, 1)
  def protected_methods(all = true) = __method_names(all, 2)

  def display(port = $stdout)
    port.write(self)
    nil
  end

  def to_enum(name = :each, *args, **opts, &size) = Enumerator.__for(self, name, args, opts, size)
  alias enum_for to_enum

  private

  def initialize_copy(other)
    return self if equal?(other)

    __check_frozen
    raise TypeError, "initialize_copy should take same class object" unless other.instance_of?(self.class)

    self
  end
  def initialize_dup(other) = initialize_copy(other)
  def initialize_clone(other, freeze: nil) = initialize_copy(other)

  def raise(error = (none = true; $!), message = (plain = true), trace = (untraced = true), cause: (same = true), **opts)
    if none
      __raise(ArgumentError.new("only cause is given with no arguments")) unless same
      error ||= RuntimeError.new("")
    elsif plain && (text = __try_string(error))
      # Alone, anything with `to_str` is the message of a RuntimeError.
      error = opts.empty? ? RuntimeError.new(text) : RuntimeError.new(text, **opts)
    elsif String === error
      __raise(TypeError.new("exception class/object expected"))
    elsif __answers?(error, :exception)
      if plain then error = opts.empty? ? error.exception : error.exception(**opts)
      else error = opts.empty? ? error.exception(message) : error.exception(message, **opts)
      end
      __raise(TypeError.new("exception object expected")) unless Exception === error
    else
      __raise(TypeError.new("exception class/object expected"))
    end
    error.set_backtrace(trace) unless untraced || trace.nil?
    if error.frozen?
      # A frozen one goes as it is, without what raising adds.
      return __raise(error) if error.__trace_now.nil?

      error = error.dup
    end
    if same
      # An error raised again inside a rescue of what it caused must not become its own cause.
      error.__set_cause($!) unless none || error.__has_cause?
    else
      error.__set_cause(cause) unless cause.nil? && error.__has_cause?
    end
    __raise(error)
  end
  alias fail raise

  def loop
    return __to_enum(:loop) { Float::INFINITY } unless block_given?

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
    __throw(tag, value)
    __raise(UncaughtThrowError.new(tag, value, "uncaught throw %p".b))
  end


  # The real one is in the library, which takes this one's place.
  def pp(*items)
    require "pp"
    pp(*items)
  end

  def warn(*messages, uplevel: nil, category: nil)
    return nil if $VERBOSE.nil? || messages.empty?

    text = messages[0]
    unless uplevel.nil?
      level = Integer.__int(uplevel)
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
      Warning.__category(category)
    end
    if Object.equal?(self) || !Warning.equal?(self)
      Warning.__takes_category? ? Warning.warn(text, category: category) : Warning.warn(text)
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

  def __respond_to_here(method)
    return unless Warning[:deprecated]

    me = method.receiver
    who = method.owner.singleton_class? || me.singleton_class.instance_methods(false).any? ? "#{me}." : "#{me.class}#"
    __rb_warn("#{who}respond_to?(:respond_to_missing?) uses the deprecated method signature, which takes one parameter")
    path, line = method.source_location
    Warning.warn("#{path}:#{line}: warning: respond_to? is defined here\n") if path
  end

  def __deprecated(message) = Warning[:deprecated] ? __rb_warn(message) : nil

  def __constant_again(name, was, _short)
    __rb_warn("already initialized constant #{name}")
    return if was == ":" || $VERBOSE.nil?

    Warning.warn("#{was}: warning: previous definition of #{name.split("::").last} was here\n")
  end

  def caller(from = 1, count = (all = true; nil)) = Thread::Backtrace.__cut(Thread::Backtrace.__lines(__trace), from, all ? nil : count)

  def caller_locations(from = 1, count = (all = true; nil))
    Thread::Backtrace.__cut(Thread::Backtrace.__locations(__trace), from, all ? nil : count)
  end

  def __dir_of(path) = File.dirname(File.realpath(path))
  def fork = raise(NotImplementedError, "fork() function is unimplemented on this machine")


end

