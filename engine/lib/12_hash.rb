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
    return self unless (i = __next(0))

    __walk
    begin
      if __two?
        while i
          yield __key(i), __val(i)
          i = __next(i + 1)
        end
      else
        while i
          yield __pair(i)
          i = __next(i + 1)
        end
      end
    ensure
      __walked
    end
    self
  end
  alias each_pair each

  def each_key
    return __to_enum(:each_key) { size } unless block_given?
    return self unless (i = __next(0))

    __walk
    begin
      while i
        yield __key(i)
        i = __next(i + 1)
      end
    ensure
      __walked
    end
    self
  end

  def each_value
    return __to_enum(:each_value) { size } unless block_given?
    return self unless (i = __next(0))

    __walk
    begin
      while i
        yield __val(i)
        i = __next(i + 1)
      end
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

  def select
    return __to_enum(__called) { size } unless block_given?

    out = __bare
    return out unless (i = out.__next(0))

    out.__walk
    begin
      while i
        out.__drop(i) unless yield(out.__key(i), out.__val(i))
        i = out.__next(i + 1)
      end
    ensure
      out.__walked
    end
    out
  end
  alias filter select

  def reject
    return __to_enum(:reject) { size } unless block_given?

    out = __bare
    return out unless (i = out.__next(0))

    out.__walk
    begin
      while i
        out.__drop(i) if yield(out.__key(i), out.__val(i))
        i = out.__next(i + 1)
      end
    ensure
      out.__walked
    end
    out
  end

  def select!
    return __to_enum(__called) { size } unless block_given?

    __check
    return nil unless (i = __next(0))

    before = __size
    __walk
    begin
      while i
        __drop(i) unless yield(__key(i), __val(i))
        i = __next(i + 1)
      end
    ensure
      __walked
    end
    before != __size ? self : nil
  end
  alias filter! select!

  def keep_if
    return __to_enum(:keep_if) { size } unless block_given?

    __check
    return self unless (i = __next(0))

    __walk
    begin
      while i
        __drop(i) unless yield(__key(i), __val(i))
        i = __next(i + 1)
      end
    ensure
      __walked
    end
    self
  end

  def reject!
    return __to_enum(:reject!) { size } unless block_given?

    __check
    return nil unless (i = __next(0))

    before = __size
    __walk
    begin
      while i
        __drop(i) if yield(__key(i), __val(i))
        i = __next(i + 1)
      end
    ensure
      __walked
    end
    before != __size ? self : nil
  end

  def delete_if
    return __to_enum(:delete_if) { size } unless block_given?

    __check
    return self unless (i = __next(0))

    __walk
    begin
      while i
        __drop(i) if yield(__key(i), __val(i))
        i = __next(i + 1)
      end
    ensure
      __walked
    end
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

  def transform_values
    return __to_enum(:transform_values) { size } unless block_given?

    out = __bare
    return out unless (i = out.__next(0))

    out.__walk
    begin
      while i
        out.__set_val(i, yield(out.__val(i)))
        i = out.__next(i + 1)
      end
    ensure
      out.__walked
    end
    out
  end

  def transform_values!
    return __to_enum(:transform_values!) { size } unless block_given?

    __check
    return self unless (i = __next(0))

    __walk
    begin
      while i
        __set_val(i, yield(__val(i)))
        i = __next(i + 1)
      end
    ensure
      __walked
    end
    self
  end

  def transform_keys(names = (none = true))
    return __to_enum(:transform_keys) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    out = {}
    return out unless (i = __next(0))

    __walk
    begin
      if names.nil?
        while i
          out.__store(yield(__key(i)), __val(i))
          i = __next(i + 1)
        end
      elsif block_given?
        while i
          k = __key(i)
          found = names.__find(k, NONE__)
          out.__store(NONE__.equal?(found) ? yield(k) : found, __val(i))
          i = __next(i + 1)
        end
      else
        while i
          k = __key(i)
          found = names.__find(k, NONE__)
          out.__store(NONE__.equal?(found) ? k : found, __val(i))
          i = __next(i + 1)
        end
      end
    ensure
      __walked
    end
    out
  end

  def transform_keys!(names = (none = true))
    return __to_enum(:transform_keys!) { size } if none && !block_given?

    names = none ? nil : __to_hash(names)
    __check
    return self if __empty?

    ks = __keys
    vs = __values
    n = ks.__size
    i = 0
    made = {}
    if names.nil?
      while i < n
        k = ks.__at(i)
        name = yield(k)
        __delete(k) unless made.__key?(k)
        __store(name, vs.__at(i))
        made[name] = nil
        i += 1
      end
    elsif block_given?
      while i < n
        k = ks.__at(i)
        found = names.__find(k, NONE__)
        name = NONE__.equal?(found) ? yield(k) : found
        __delete(k) unless made.__key?(k)
        __store(name, vs.__at(i))
        made[name] = nil
        i += 1
      end
    else
      while i < n
        k = ks.__at(i)
        found = names.__find(k, NONE__)
        name = NONE__.equal?(found) ? k : found
        __delete(k) unless made.__key?(k)
        __store(name, vs.__at(i))
        made[name] = nil
        i += 1
      end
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
