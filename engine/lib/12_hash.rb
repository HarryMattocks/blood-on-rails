class Hash
  include Enumerable

  def self.ruby2_keywords_hash?(hash)
    raise TypeError, "wrong argument type #{hash.class} (expected Hash)" unless Hash === hash

    __keywords?(hash)
  end

  def self.ruby2_keywords_hash(hash)
    raise TypeError, "wrong argument type #{hash.class} (expected Hash)" unless Hash === hash

    __as_keywords(hash.__dup)
  end

  private def __keyword_preset
    return unless Warning[:deprecated]

    __warn("Calling Hash.new with keyword arguments is deprecated and will be removed in Ruby 3.4; use Hash.new({ key: value }) instead", uplevel: 0, category: :deprecated)
  end

  def default_proc=(block)
    __check
    unless block.nil?
      given = block
      block = __maybe(block, :to_proc, nil) unless Proc === block
      raise TypeError, "wrong default_proc type #{given.class} (expected Proc)" unless Proc === block
      if block.__lambda? && (n = block.__arity) != 2 && (n >= 0 || n < -3)
        raise TypeError, "default_proc takes two arguments (2 for #{n < 0 ? -n - 1 : n})"
      end
    end
    self.__maker = block
  end

  # Loops go by place, with `__walk` keeping new keys out until `__walked`.

  def each
    return __to_enum(__called) { size } unless block_given?

    __walk
    i = -1
    begin
      if __two?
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
    return __to_enum(:each_key) { size } unless block_given?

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
    return __to_enum(:each_value) { size } unless block_given?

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
    keys.__map! { |key| __fetch(key) { |k| yield k } }
  end

  def to_proc
    hash = self
    lambda { |key| hash.__get(key) }
  end

  # Drop the pairs for which the block does not say `want`.
  def __keep(want)
    __check
    before = __size
    __walk
    i = -1
    begin
      while (i = __next(i + 1))
        __drop(i) if yield(__key(i), __val(i)) ? !want : want
      end
    ensure
      __walked
    end
    before != __size
  end

  def select(&block)
    return __to_enum(__called) { size } unless block

    out = __bare
    out.__keep(true, &block)
    out
  end
  alias filter select

  def reject(&block)
    return __to_enum(:reject) { size } unless block

    out = __bare
    out.__keep(false, &block)
    out
  end

  def select!(&block)
    return __to_enum(__called) { size } unless block

    __keep(true, &block) ? self : nil
  end
  alias filter! select!

  def keep_if(&block)
    return __to_enum(:keep_if) { size } unless block

    __keep(true, &block)
    self
  end

  def reject!(&block)
    return __to_enum(:reject!) { size } unless block

    __keep(false, &block) ? self : nil
  end

  def delete_if(&block)
    return __to_enum(:delete_if) { size } unless block

    __keep(false, &block)
    self
  end

  def any?(pattern = (none = true), &block)
    return false if __empty?

    unless none
      __caution("given block not used") if block
      __each { |*pair| return true if pattern.__send__(:===, pair[0]) }
      return false
    end
    return true unless block

    if __two?(&block) then __each { |k, v| return true if yield(k, v) }
    else __each { |pair| return true if yield(pair) }
    end
    false
  end

  def __to_h
    out = {}
    __each { |k, v| out.__add_pair(yield(k, v)) }
    out
  end

  def __merge(*others)
    others.__each do |other|
      __to_hash(other).__each_pair do |k, v|
        # The key is hashed once, as C's update does; a value for a key the block took out goes nowhere.
        at = __place(k, v)
        next unless at

        __walk
        begin
          v = yield(k, __val(at), v)
        ensure
          __walked
        end
        __set_val(at, v)
      end
    end
    self
  end
  NONE__ = Object.__new.freeze

  def transform_values(&block)
    return __to_enum(:transform_values) { size } unless block

    out = __bare
    out.__transform_values!(&block)
    out
  end

  def transform_values!
    return __to_enum(:transform_values!) { size } unless block_given?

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
    return __to_enum(:transform_keys) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    out = {}
    __each_pair { |k, v| out[__rename(k, names) { yield k }] = v } if block_given?
    __each_pair { |k, v| out[__rename(k, names)] = v } unless block_given?
    out
  end

  def __rename(key, names)
    if names
      found = names.__find(key, NONE__)
      return found unless NONE__.equal?(found)
    end
    block_given? ? yield : key
  end

  def transform_keys!(names = (none = true))
    return __to_enum(:transform_keys!) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    __check
    made = {}
    __keys.__zip(__values) do |k, v|
      name = block_given? ? __rename(k, names) { yield k } : __rename(k, names)
      __delete(k) unless made.__key?(k)
      __store(name, v)
      made[name] = nil
    end
    self
  end

  def flatten(depth = 1)
    depth = __int(depth)
    return __to_a if depth == 0

    out = __flat
    if depth > 1 then out.__flatten!(depth - 1)
    elsif depth < 0 then out.__flatten!
    end
    out
  end
end
