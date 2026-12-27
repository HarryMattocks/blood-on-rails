class Module
  def self.new(&block)
    made = Class.__make(nil, true)
    made.__send__(:initialize)
    made.module_exec(made, &block) if block
    made
  end

  def include(*modules)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1+)" if modules.empty?

    i = modules.__size
    while (i -= 1) >= 0
      m = modules.__at(i)
      raise TypeError, "wrong argument type #{m.class} (expected Module)" unless m.instance_of?(Module) || (Module === m && !(Class === m))

      m.__send__(:append_features, self)
      m.__send__(:included, self)
    end
    self
  end

  def prepend(*modules)
    i = modules.__size
    while (i -= 1) >= 0
      m = modules.__at(i)
      m.__send__(:prepend_features, self)
      m.__send__(:prepended, self)
    end
    self
  end

  def include?(other) = !equal?(other) && !(Class === other) && ancestors.include?(other)
  def included_modules = ancestors.reject { |m| Class === m || m.equal?(self) }
  def <(other) = equal?(other) ? false : self <= other
  def >=(other) = other <= self
  def >(other) = equal?(other) ? false : other <= self

  def <=>(other)
    return 0 if equal?(other)
    return nil unless Module === other

    below = self <= other
    below.nil? ? nil : (below ? -1 : 1)
  end

  def ==(other) = equal?(other)
  def hash = object_id.hash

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

  def private_constant(*names) = __mark_consts(names, 1, true)
  def public_constant(*names) = __mark_consts(names, 1, false)

  def deprecate_constant(*names)
    __mark_consts(names, 2, true)
    self
  end

  def autoload(name, path) = __autoload(name, path)

  def set_temporary_name(name)
    raise RuntimeError, "can't change permanent name" if self.name && !__name_for_now(self.name)

    unless name.nil?
      name = name.to_str
      raise ArgumentError, "empty class/module name" if name.empty?
      if name.split("::", -1).all? { |part| __constant_name?(part) }
        raise ArgumentError, "the temporary name must not be a constant path to avoid confusion"
      end
    end
    raise RuntimeError, "can't change permanent name" unless __name_for_now(name)

    self
  end

  def const_source_location(name, inherit = true)
    parts = Symbol === name ? [name.name] : name.to_str.split("::", -1)
    home = self
    if parts.size > 1 && parts[0].empty?
      parts.shift
      home = Object
    end
    last = parts.pop.to_s
    [*parts, last].each { |part| raise NameError.new("wrong constant name #{name}", name.to_sym, receiver: self) unless __constant_name?(part) }
    parts.each { |part| home = home.const_get(part, inherit) }
    home.__const_spot(last.to_sym, inherit)
  end

  private

  def ruby2_keywords(*names)
    raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

    names.each do |name|
      case instance_method(name).__ruby2_keywords(self)
      when 1 then __rb_warn("Skipping set of ruby2_keywords flag for #{name} (method accepts keywords or post arguments or method does not accept argument splat)")
      when 2 then raise NameError.new("method `#{name}' is not defined in #{self}", name.to_sym, receiver: self)
      when 3 then __rb_warn("Skipping set of ruby2_keywords flag for #{name} (method not defined in Ruby)")
      end
    end
    nil
  end
end

class Class
  def self.new(parent = Object, &block)
    raise TypeError, "can't create instance of singleton class" unless equal?(Class)

    made = __make(parent, false)
    parent.__send__(:inherited, made)
    made.class_exec(made, &block) if block
    made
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
