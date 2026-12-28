class Module
  def include(*modules)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1+)" if modules.empty?

    Module.__each_mixin(modules, "include") do |m|
      m.__send__(:append_features, self)
      m.__send__(:included, self)
    end
    self
  end

  def prepend(*modules)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1+)" if modules.empty?

    Module.__each_mixin(modules, "prepend") do |m|
      m.__send__(:prepend_features, self)
      m.__send__(:prepended, self)
    end
    self
  end

  # All are checked before the first goes in, and the last goes in first.
  def self.__each_mixin(modules, what)
    i = n = modules.__size
    while (i -= 1) >= 0
      m = modules.__at(i)
      next if m.instance_of?(Module)

      Module.__only_module(m)
      raise TypeError, "Cannot #{what} refinement" if Refinement === m
    end
    yield modules.__at(n) while (n -= 1) >= 0
  end

  def self.__only_module(m)
    raise TypeError, "wrong argument type #{m.class} (expected Module)" unless Module === m && !(Class === m)
  end

  # Without arguments, the constants seen from where it is asked.
  def self.constants(*inherit)
    return super unless inherit.empty? && equal?(Module)

    __constants_here
  end

  def include?(other)
    Module.__only_module(other)
    !equal?(other) && __ancestors.__include?(other)
  end

  def included_modules = __ancestors.__reject { |m| Class === m || m.equal?(self) }
  def <(other) = equal?(other) ? false : __le(other)
  def >=(other) = __same_kind(other).__le(self)
  def >(other) = equal?(other) ? false : __same_kind(other).__le(self)

  def __same_kind(other)
    raise TypeError, "compared with non class/module" unless Module === other

    other
  end

  def <=>(other)
    return 0 if equal?(other)
    return nil unless Module === other

    below = __le(other)
    below.nil? ? nil : (below ? -1 : 1)
  end

  def ==(other) = equal?(other)
  def freeze = super

  def method_defined?(name, inherit = true)
    seen = __visibility(name, inherit)
    seen == 0 || seen == 2
  end

  def public_method_defined?(name, inherit = true) = __visibility(name, inherit) == 0
  def private_method_defined?(name, inherit = true) = __visibility(name, inherit) == 1
  def protected_method_defined?(name, inherit = true) = __visibility(name, inherit) == 2

  def private_class_method(*names)
    singleton_class.__send__(:private, *names)
    nil
  end

  def public_class_method(*names)
    singleton_class.__send__(:public, *names)
    nil
  end

  def private_constant(*names) = names.empty? ? __no_names(:private_constant) : __mark_consts(names, 1, true)
  def public_constant(*names) = names.empty? ? __no_names(:public_constant) : __mark_consts(names, 1, false)
  def __no_names(what) = $VERBOSE ? __rb_warn("#{what} with no argument is just ignored") : nil

  def deprecate_constant(*names)
    names.empty? ? __no_names(:deprecate_constant) : __mark_consts(names, 2, true)
    self
  end

  def set_temporary_name(name)
    raise RuntimeError, "can't change permanent name" if self.name && !__name_for_now(self.name)

    unless name.nil?
      name = name.to_str
      raise ArgumentError, "empty class/module name" if name.empty?
      if name.delete_prefix("::").split("::", -1).all? { |part| __constant_name?(part) }
        raise ArgumentError, "the temporary name must not be a constant path to avoid confusion"
      end
    end
    raise RuntimeError, "can't change permanent name" unless __name_for_now(name)

    self
  end

  def const_source_location(name, inherit = true)
    text = Symbol === name || !name.respond_to?(:to_str) ? name : name.to_str
    raise TypeError, "#{name.inspect} is not a symbol nor a string" unless Symbol === text || String === text

    parts = Symbol === text ? [text.name] : text.split("::", -1)
    home = self
    if parts.size > 1 && parts[0].empty?
      parts.shift
      home = Object
    end
    last = parts.pop.to_s
    [*parts, last].each { |part| raise NameError.__new("wrong constant name #{name}", name.to_sym, receiver: self) unless __constant_name?(part) }
    parts.each do |part|
      home = home.const_get(part, inherit)
      raise TypeError, "#{name} does not refer to class/module" unless Module === home
    end
    home.__const_spot(last.to_sym, inherit)
  end

  private

  def initialize(&block)
    module_exec(self, &block) if block
  end

  def initialize_copy(other) = __take_copy(other)
  def initialize_clone(other, freeze: nil) = initialize_copy(other)

  def ruby2_keywords(name, *names)
    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

    [name, *names].each do |name|
      found = !(Class === self) && !method_defined?(name) && !private_method_defined?(name) ? Object.instance_method(name) : instance_method(name)
      case found.__ruby2_keywords(self)
      when 1 then __rb_warn("Skipping set of ruby2_keywords flag for #{name.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)} (method accepts keywords or post arguments or method does not accept argument splat)")
      when 2 then __rb_warn("Skipping set of ruby2_keywords flag for #{name.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)} (can only set in method defining module)")
      when 3 then __rb_warn("Skipping set of ruby2_keywords flag for #{name.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)} (method not defined in Ruby)")
      end
    end
    nil
  end
end

class Class
  undef_method :append_features, :prepend_features, :extend_object, :module_function

  private

  def initialize(parent = Object, &block)
    __init(parent)
    parent.__send__(:inherited, self)
    class_exec(self, &block) if block
  end
end

module Warning
  @categories = { deprecated: false, experimental: true, performance: false }

  class << self
    def [](category) = @categories.fetch(__category(category))

    def []=(category, on)
      @categories[__category(category)] = on ? true : false
      on
    end

    def __category(category)
      raise TypeError, "wrong argument type #{category.class} (expected Symbol)" unless Symbol === category
      raise ArgumentError, "unknown category: #{category}" unless @categories.key?(category)

      category
    end

    # The text `puts` would write.
    def __lines(items, out)
      items.each do |item|
        next __lines(item, out) if Array === item

        text = String === item ? item : item.to_s
        out << text
        out << "\n" unless text.end_with?("\n")
      end
    end

    def __takes_category? = !(method_defined?(:warn) || singleton_class.method_defined?(:warn)) || method(:warn).arity != 1

    def instance_variables = super - [:@categories]
  end

  def warn(message, category: nil)
    raise TypeError, "wrong argument type #{message.class} (expected String)" unless String === message
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{message.encoding}" unless message.encoding.ascii_compatible?
    return nil unless category.nil? || Warning[category]

    $stderr.write(message)
    nil
  end
  extend self
end
