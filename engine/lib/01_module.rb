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
      raise TypeError, "wrong argument type #{m.class} (expected module)" unless m.instance_of?(Module) || (Module === m && !(Class === m))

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

  def private_constant(*_names) = nil
  def public_constant(*_names) = nil
  def deprecate_constant(*_names) = self
  def autoload(name, path) = __autoload(name, path)
  def set_temporary_name(_name) = self
  def undefined_instance_methods = []
  def refinements = []

  private

  def ruby2_keywords(*_names) = nil
end

class Class
  def self.new(parent = Object, &block)
    made = __make(parent, false)
    parent.__send__(:inherited, made)
    made.class_exec(made, &block) if block
    made
  end
end
