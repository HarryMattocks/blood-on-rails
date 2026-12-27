ENV = Object.__new
ENV.extend(Enumerable)

class << ENV
  def [](name) = __env_get(name)

  def fetch(name, default = (none = true; nil))
    __caution("block supersedes default value argument") if block_given? && !none
    value = __env_get(name)
    return value unless value.nil?
    return yield(name) if block_given?
    raise KeyError.__new("key not found: \"#{name}\"", receiver: self, key: name) if none

    default
  end

  def []=(name, value)
    __env_set(name, value)
    value
  end
  alias store []=

  def __each_kept
    all = __env_all
    i = 0
    while i < all.__size
      value = __env_get(all.__at(i))
      yield all.__at(i), value unless value.nil?
      i += 2
    end
  end

  def each(&block)
    return __to_enum(__called) { __env_size } unless block

    all = __env_all
    two = __two?(&block)
    i = 0
    while i < all.__size
      if two then yield all.__at(i), all.__at(i + 1)
      else yield [all.__at(i), all.__at(i + 1)]
      end
      i += 2
    end
    self
  end
  alias each_pair each

  def each_key(&block)
    return __to_enum(:each_key) { __env_size } unless block

    keys.each(&block)
    self
  end

  def each_value(&block)
    return __to_enum(:each_value) { __env_size } unless block

    values.each(&block)
    self
  end

  def delete(name)
    given = name
    name = __to_string(name)
    value = __env_get(name)
    return block_given? ? yield(given) : nil if value.nil?

    __env_set(name, nil)
    value
  end

  def delete_if(&block)
    return __to_enum(:delete_if) { __env_size } unless block

    reject!(&block)
    self
  end

  def keep_if(&block)
    return __to_enum(:keep_if) { __env_size } unless block

    select!(&block)
    self
  end

  def reject!
    return __to_enum(:reject!) { __env_size } unless block_given?

    gone = false
    __each_kept { |name, value| (delete(name); gone = true) if yield(name, value) }
    gone ? self : nil
  end

  def select!
    return __to_enum(__called) { __env_size } unless block_given?

    gone = false
    __each_kept { |name, value| (delete(name); gone = true) unless yield(name, value) }
    gone ? self : nil
  end
  alias filter! select!

  def reject(&block)
    return __to_enum(:reject) { __env_size } unless block

    to_hash.delete_if(&block)
  end

  def select
    return __to_enum(__called) { __env_size } unless block_given?

    out = {}
    __each_kept { |name, value| out[name] = value if yield(name, value) }
    out
  end
  alias filter select

  def slice(*names)
    out = {}
    names.each { |name| (value = __env_get(name)) && out[name] = value }
    out
  end

  def except(*names) = to_hash.except(*names)

  def clear
    keys.each { |name| delete(name) }
    self
  end

  def shift
    all = __env_all
    return nil if all.empty?

    pair = [all.__at(0), all.__at(1)]
    delete(pair[0])
    pair
  end

  def replace(hash)
    left = keys.to_h { |name| [name.b, name] }
    return self if equal?(hash)

    __to_hash(hash).each do |name, value|
      self[name] = value
      left.delete(__to_string(name).b)
    end
    left.each_value { |name| delete(name) }
    self
  end

  def update(*hashes)
    hashes.each do |hash|
      next if equal?(hash)

      __to_hash(hash).each do |name, value|
        if block_given? && !(old = __env_get(name)).nil? then value = yield(name, old, value) end
        __env_set(name, value)
      end
    end
    self
  end
  alias merge! update

  def key(value)
    value = __to_string(value)
    value = value.b
    each { |name, x| return name if x.b == value }
    nil
  end

  def rassoc(value)
    value = __try_string(value) or return nil
    name = key(value)
    name && [name.b, value]
  end

  def assoc(name)
    name = __to_string(name)
    value = __env_get(name)
    value && [name, value]
  end

  def key?(name) = !__env_get(name).nil?
  alias include? key?
  alias has_key? key?
  alias member? key?

  def value?(value)
    value = __try_string(value) or return nil
    !key(value).nil?
  end
  alias has_value? value?

  def values_at(*names) = names.map { |name| __env_get(name) }

  def keys
    all = __env_all
    Array.__new(all.__size / 2) { |i| all.__at(i * 2) }
  end

  def values
    all = __env_all
    Array.__new(all.__size / 2) { |i| all.__at(i * 2 + 1) }
  end

  def to_a = __env_all.each_slice(2).to_a
  def to_hash = Hash[to_a]
  def to_h(&block) = block ? to_hash.to_h(&block) : to_hash
  def invert = to_hash.invert
  def size = __env_size
  alias length size
  def empty? = __env_size == 0
  def rehash = nil
  def to_s = "ENV".dup.force_encoding(Encoding::US_ASCII)
  def inspect = to_hash.inspect

  def freeze = raise(TypeError, "cannot freeze ENV")
  def dup = raise(TypeError, "Cannot dup ENV, use ENV.to_h to get a copy of ENV as a hash")

  def clone(freeze: nil)
    raise ArgumentError, "unexpected value for freeze: #{freeze.class}" unless freeze.nil? || freeze == true || freeze == false

    raise TypeError, "Cannot clone ENV, use ENV.to_h to get a copy of ENV as a hash"
  end

  undef_method :initialize, :initialize_clone, :initialize_copy, :initialize_dup
end
