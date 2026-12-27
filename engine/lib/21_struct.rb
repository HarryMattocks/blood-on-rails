class Struct
  include Enumerable

  def self.new(*names, **options, &block)
    name = names.__shift unless names.empty? || Symbol === names[0]
    how = options.__delete(:keyword_init)
    unless options.empty?
      raise ArgumentError, "unknown keyword#{"s" if options.size > 1}: #{options.__keys.__map(&:inspect).__join(", ")}"
    end

    names = __names(names, "struct")
    if name.nil? then made = Class.__new(self)
    else
      name = __to_string(name)
      raise NameError.__new("identifier #{name} needs to be constant", name.to_sym, receiver: self) unless __constant?(name)

      if __const_defined?(name, false)
        __caution("redefining constant #{self}::#{name}")
        __remove_const(name)
      end
      made = __named(name)
    end
    made.__setup(names, false)
    made.__instance_variable_set(:@__keyword_init, how ? true : how)
    made.__makes(:new, :new)
    made.__makes(:new, :[])
    class << made
      def members = __members.dup
      def keyword_init? = __keyword_init
      def inspect = __keyword_init ? "#{super}(keyword_init: true)" : super
    end
    made.__class_eval(&block) if block
    made
  end

  def self.__keyword_init
    c = self
    c = c.__superclass until c.__instance_variable_defined?(:@__keyword_init)
    c.__instance_variable_get(:@__keyword_init)
  end

  def each
    return __to_enum(:each) { size } unless block_given?

    i = 0
    n = __size
    while i < n
      yield __at(i)
      i += 1
    end
    self
  end

  def each_pair(&block)
    return __to_enum(:each_pair) { size } unless block

    names = self.class.__members
    two = __two?(&block)
    i = 0
    while i < names.__size
      if two then yield names.__at(i), __at(i)
      else yield [names.__at(i), __at(i)]
      end
      i += 1
    end
    self
  end

  def select
    return __to_enum(__called) { size } unless block_given?

    out = []
    i = 0
    n = __size
    while i < n
      x = __at(i)
      out << x if yield(x)
      i += 1
    end
    out
  end
  alias filter select

  def __to_h_with
    out = {}
    self.class.__members.__each_with_index { |name, i| out.__add_pair(yield(name, __at(i))) }
    out
  end
end

class Data
  class << self
    undef_method :new

    def define(*names, &block)
      made = Class.__new(self)
      made.__setup(__names(names, "data"), true)
      made.__makes(:new, :__make)
      made.__makes(:__new, :new)
      made.__makes(:__new, :[])
      class << made
        def members = __members.dup
        undef_method :define
      end
      made.__class_eval(&block) if block
      made
    end
  end

  def with(*args, **changes)
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0)" unless args.empty?
    return self if changes.empty?

    self.class.__make(**__to_h, **changes)
  end

  def __to_h_with(&block)
    out = {}
    __to_h.__each { |k, v| out.__add_pair(yield(k, v)) }
    out
  end
end
