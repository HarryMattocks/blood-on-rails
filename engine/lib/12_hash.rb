class Hash
  include Enumerable

  def self.ruby2_keywords_hash?(hash)
    raise TypeError, "wrong argument type #{hash.class} (expected Hash)" unless Hash === hash

    __keywords?(hash)
  end

  def self.ruby2_keywords_hash(hash)
    raise TypeError, "wrong argument type #{hash.class} (expected Hash)" unless Hash === hash

    __as_keywords(hash.dup)
  end

  def initialize(default = (none = true; nil), **options, &block)
    __check
    if block
      raise ArgumentError, "wrong number of arguments (given 1, expected 0)" unless none

      self.default_proc = block
    elsif none && !options.empty?
      warn("Calling Hash.new with keyword arguments is deprecated and will be removed in Ruby 3.4; use Hash.new({ key: value }) instead", uplevel: 0, category: :deprecated)
      self.default = options
    else self.default = default
    end
    self
  end
  private :initialize

  def default_proc=(block)
    __check
    unless block.nil?
      given = block
      block = block.to_proc if !(Proc === block) && block.respond_to?(:to_proc)
      raise TypeError, "wrong default_proc type #{given.class} (expected Proc)" unless Proc === block
      if block.lambda? && (n = block.arity) != 2 && (n >= 0 || n < -3)
        raise TypeError, "default_proc takes two arguments (2 for #{n < 0 ? -n - 1 : n})"
      end
    end
    self.__maker = block
  end

  # Loops go by place, with `__walk` keeping new keys out until `__walked`.

  def each(&block)
    return to_enum(__called) { size } unless block

    __walk
    i = -1
    begin
      if __two?(&block)
        yield __key(i), __val(i) while (i = __next(i + 1))
      else
        yield __pair(i) while (i = __next(i + 1))
      end
    ensure
      __walked
    end
    self
  end
  alias each_pair each

  def each_key
    return to_enum(:each_key) { size } unless block_given?

    __walk
    i = -1
    begin
      yield __key(i) while (i = __next(i + 1))
    ensure
      __walked
    end
    self
  end

  def each_value
    return to_enum(:each_value) { size } unless block_given?

    __walk
    i = -1
    begin
      yield __val(i) while (i = __next(i + 1))
    ensure
      __walked
    end
    self
  end

  def __fetch_values(*keys)
    keys.map! { |key| fetch(key) { |k| yield k } }
  end

  def to_proc
    hash = self
    lambda { |key| hash[key] }
  end

  # Drop the pairs for which the block does not say `want`.
  def __keep(want)
    __check
    before = size
    __walk
    i = -1
    begin
      while (i = __next(i + 1))
        __drop(i) if yield(__key(i), __val(i)) ? !want : want
      end
    ensure
      __walked
    end
    before != size
  end

  def select(&block)
    return to_enum(__called) { size } unless block

    out = __bare
    out.__keep(true, &block)
    out
  end
  alias filter select

  def reject(&block)
    return to_enum(:reject) { size } unless block

    out = __bare
    out.__keep(false, &block)
    out
  end

  def select!(&block)
    return to_enum(__called) { size } unless block

    __keep(true, &block) ? self : nil
  end
  alias filter! select!

  def keep_if(&block)
    return to_enum(:keep_if) { size } unless block

    __keep(true, &block)
    self
  end

  def reject!(&block)
    return to_enum(:reject!) { size } unless block

    __keep(false, &block) ? self : nil
  end

  def delete_if(&block)
    return to_enum(:delete_if) { size } unless block

    __keep(false, &block)
    self
  end

  def any?(pattern = (none = true), &block)
    return false if empty?

    unless none
      __caution("given block not used") if block
      each { |*pair| return true if pattern === pair[0] }
      return false
    end
    return true unless block

    if __two?(&block) then each { |k, v| return true if yield(k, v) }
    else each { |pair| return true if yield(pair) }
    end
    false
  end

  def __to_h
    out = {}
    each { |k, v| out.__add_pair(yield(k, v)) }
    out
  end

  def __merge(*others)
    others.each do |other|
      __to_hash(other).each_pair do |k, v|
        old = __find(k, NONE)
        v = yield(k, old, v) unless NONE.equal?(old)
        store(k, v)
      end
    end
    self
  end
  NONE = Object.new.freeze
  private_constant :NONE

  def transform_values(&block)
    return to_enum(:transform_values) { size } unless block

    out = __bare
    out.transform_values!(&block)
    out
  end

  def transform_values!
    return to_enum(:transform_values!) { size } unless block_given?

    __check
    __walk
    i = -1
    begin
      __set_val(i, yield(__val(i))) while (i = __next(i + 1))
    ensure
      __walked
    end
    self
  end

  def transform_keys(names = (none = true))
    return to_enum(:transform_keys) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    out = {}
    each_pair { |k, v| out[__rename(k, names) { yield k }] = v } if block_given?
    each_pair { |k, v| out[__rename(k, names)] = v } unless block_given?
    out
  end

  def __rename(key, names)
    if names
      found = names.__find(key, NONE)
      return found unless NONE.equal?(found)
    end
    block_given? ? yield : key
  end

  def transform_keys!(names = (none = true))
    return to_enum(:transform_keys!) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    __check
    made = {}
    keys.zip(values) do |k, v|
      name = block_given? ? __rename(k, names) { yield k } : __rename(k, names)
      delete(k) unless made.key?(k)
      self[name] = v
      made[name] = nil
    end
    self
  end

  def flatten(depth = 1)
    depth = __int(depth)
    return to_a if depth == 0

    out = __flat
    if depth > 1 then out.flatten!(depth - 1)
    elsif depth < 0 then out.flatten!
    end
    out
  end
end
