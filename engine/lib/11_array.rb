class Array
  include Enumerable

  def self.[](*items) = equal?(Array) ? items : __alloc.__replace(items)
  def self.try_convert(value) = __try_array(value)

  def __make(size)
    __clear
    i = 0
    while i < size
      __set(i, yield(i))
      i += 1
    end
    self
  end

  def each
    return __to_enum(:each) { size } unless block_given?

    i = 0
    while i < __size
      yield __at(i)
      i += 1
    end
    self
  end

  def each_index
    return __to_enum(:each_index) { size } unless block_given?

    i = 0
    while i < __size
      yield i
      i += 1
    end
    self
  end

  def reverse_each
    return __to_enum(:reverse_each) { size } unless block_given?

    i = __size - 1
    while i >= 0
      yield __at(i)
      i = __size if i > __size
      i -= 1
    end
    self
  end

  def map
    return __to_enum(__called) { size } unless block_given?

    out = Array.__cap(__size)
    i = 0
    while i < __size
      out << yield(__at(i))
      i += 1
    end
    out
  end
  alias collect map

  def map!
    return __to_enum(__called) { size } unless block_given?

    __check
    i = 0
    while i < __size
      __set(i, yield(__at(i)))
      i += 1
    end
    self
  end
  alias collect! map!

  def select
    return __to_enum(__called) { size } unless block_given?

    out = []
    i = 0
    while i < __size
      x = __at(i)
      out << x if yield(x)
      i += 1
    end
    out
  end
  alias filter select

  def reject
    return __to_enum(:reject) { size } unless block_given?

    out = []
    i = 0
    while i < __size
      x = __at(i)
      out << x unless yield(x)
      i += 1
    end
    out
  end

  def select!
    return __to_enum(__called) { size } unless block_given?

    __check
    from = to = 0
    begin
      while from < __size
        x = __at(from)
        if yield(x)
          __put(to, x) if from != to
          to += 1
        end
        from += 1
      end
    ensure
      __close(to, from)
    end
    from != to ? self : nil
  end
  alias filter! select!

  def keep_if
    return __to_enum(:keep_if) { size } unless block_given?

    __check
    from = to = 0
    begin
      while from < __size
        x = __at(from)
        if yield(x)
          __put(to, x) if from != to
          to += 1
        end
        from += 1
      end
    ensure
      __close(to, from)
    end
    self
  end

  def reject!
    return __to_enum(:reject!) { size } unless block_given?

    __check
    from = to = 0
    begin
      while from < __size
        x = __at(from)
        unless yield(x)
          __put(to, x) if from != to
          to += 1
        end
        from += 1
      end
    ensure
      __close(to, from)
    end
    from != to ? self : nil
  end

  def delete_if
    return __to_enum(:delete_if) { size } unless block_given?

    __check
    from = to = 0
    begin
      while from < __size
        x = __at(from)
        unless yield(x)
          __put(to, x) if from != to
          to += 1
        end
        from += 1
      end
    ensure
      __close(to, from)
    end
    self
  end

  # `array[(from..to).step(n)]` and `array[(from..to) % n]`.
  def __every(sequence)
    step = __int(sequence.step)
    from = sequence.begin
    to = sequence.end
    open = sequence.exclude_end? && !to.nil?
    from = from.nil? ? nil : __int(from)
    to = to.nil? ? nil : __int(to)
    if step < 0
      to += 1 if open
      from, to, open = to, from, false
    end
    from ||= 0
    to ||= -1
    # Steps over items ask for a range inside the array.
    strict = step < -1 || step > 1
    from += size if from < 0
    to += size if to < 0
    to += 1 unless open
    if from < 0 || from > size || (strict && to - from > size)
      return nil unless strict

      raise RangeError, "#{sequence.inspect} out of range"
    end

    to = size if to > size
    return [] if to <= from
    raise ArgumentError, "slice step cannot be zero" if step == 0

    part = __get(from, to - from)
    return part if step == 1

    out = []
    i = step < 0 ? part.size - 1 : 0
    while i >= 0 && i < part.size
      out << part.__at(i)
      i += step
    end
    out
  end

  def __index
    return __to_enum(__called == :__index ? :index : __called) unless block_given?

    i = 0
    while i < __size
      return i if yield(__at(i))

      i += 1
    end
    nil
  end

  def __rindex
    return __to_enum(:rindex) unless block_given?

    i = __size - 1
    while i >= 0
      return i if yield(__at(i))

      i = __size if i > __size
      i -= 1
    end
    nil
  end

  def __count
    n = i = 0
    while i < __size
      n += 1 if yield(__at(i))
      i += 1
    end
    n
  end

  def __any
    i = 0
    while i < __size
      return true if yield(__at(i))

      i += 1
    end
    false
  end

  def __all
    i = 0
    while i < __size
      return false unless yield(__at(i))

      i += 1
    end
    true
  end

  def __none
    i = 0
    while i < __size
      return false if yield(__at(i))

      i += 1
    end
    true
  end

  def __one
    found = false
    i = 0
    while i < __size
      if yield(__at(i))
        return false if found

        found = true
      end
      i += 1
    end
    found
  end

  def __fill(from, to)
    while from < to
      __set(from, yield(from))
      from += 1
    end
    self
  end

  def __uniq
    seen = {}
    i = 0
    while i < __size
      x = __at(i)
      seen.__first(yield(x), x)
      i += 1
    end
    seen.__values
  end

  def __uniq_now(&)
    out = __uniq(&)
    return nil if out.__size == __size

    __replace(out)
  end

  def __to_h
    out = {}
    i = 0
    while i < __size
      out.__add_pair(yield(__at(i)), i)
      i += 1
    end
    out
  end

  def __sum(init = 0)
    state = [init, 0.0, false, Integer === init || Rational === init]
    i = 0
    while i < __size
      state.__sum_step(yield(__at(i)))
      i += 1
    end
    state.__sum_end
  end

  def __min(n = nil, &block)
    return __few(n, false, nil, &block) unless n.nil?

    __extreme(-1, &block)
  end

  def __max(n = nil, &block)
    return __few(n, true, nil, &block) unless n.nil?

    __extreme(1, &block)
  end

  def __extreme(want)
    return nil if __size == 0

    best = __at(0)
    i = 1
    while i < __size
      x = __at(i)
      best = x if __sign(yield(x, best), x, best) == want
      i += 1
    end
    best
  end

  # CRuby looks for the largest first, which shows in what is compared when that fails.
  def minmax
    return super if block_given?

    most = __most
    [__least, most]
  end

  def sort_by!(&block)
    return __to_enum(:sort_by!) { size } unless block

    __check
    __replace(sort_by(&block))
  end

  def take_while
    return __to_enum(:take_while) unless block_given?

    i = 0
    i += 1 while i < __size && yield(__at(i))
    __get(0, i)
  end

  def drop_while
    return __to_enum(:drop_while) unless block_given?

    i = 0
    i += 1 while i < __size && yield(__at(i))
    __get(i, __size - i)
  end

  def cycle(n = (none = true; nil))
    unless block_given?
      count = proc { size == 0 ? 0 : n.nil? ? Float::INFINITY : size * [__int(n), 0].max }
      return none ? __to_enum(:cycle, &count) : __to_enum(:cycle, n, &count)
    end

    n = __int(n) unless n.nil?
    until __size == 0 || (n && (n -= 1) < 0)
      i = 0
      while i < __size
        yield __at(i)
        i += 1
      end
    end
    nil
  end

  def __zip(*others, &block)
    others.map! do |other|
      list = __try_array(other)
      next list if list
      raise TypeError, "wrong argument type #{other.class} (must respond to :each)" unless __answers?(other, :each)

      list = []
      if __size > 0
        other.each do |*x|
          list << Enumerable.__one(x)
          break if list.__size >= __size
        end
      end
      list
    end
    out = []
    spread = block && block.arity > 1
    i = 0
    while i < __size
      row = [__at(i)]
      others.__each { |list| row << list.__at(i) }
      if spread then yield(*row)
      elsif block then yield(row)
      else out << row
      end
      i += 1
    end
    block ? nil : out
  end

  def __product(*others)
    lists = [__get(0, __size), *others.map { |list| list.__get(0, list.__size) }]
    return self if lists.any?(&:empty?)

    at = Array.__new(lists.__size, 0)
    while true
      row = []
      at.each_with_index { |i, k| row << lists.__at(k).__at(i) }
      yield row
      k = at.__size - 1
      while (at[k] += 1) == lists.__at(k).__size
        at[k] = 0
        k -= 1
        return self if k < 0
      end
    end
  end

  # The rest walk a copy, by places in it that move on after each row.

  def combination(given)
    # The count is converted first, block or none.
    n = __int(given)
    return __to_enum(:combination, given) { Array.__choose(size, __int(given)) } unless block_given?

    return self if n < 0 || n > __size

    items = __get(0, __size)
    last = items.__size - n
    at = Array.__new(n) { |i| i }
    while true
      yield items.__pick(at)
      k = n - 1
      k -= 1 while k >= 0 && at.__at(k) == last + k
      return self if k < 0

      i = at.__at(k)
      while k < n
        at[k] = i += 1
        k += 1
      end
    end
  end

  def self.__choose(size, n)
    n = size - n if n > size - n
    return 0 if n < 0

    out = 1
    n.times { |i| out = out * (size - i) / (i + 1) }
    out
  end

  def self.__arrange(size, n)
    return 0 if n < 0 || n > size

    out = 1
    n.times { |i| out *= size - i }
    out
  end

  def permutation(*args)
    # Without a block the arguments are only kept, however many.
    return __to_enum(:permutation, *args) { Array.__arrange(size, args.__at(0).nil? ? size : __int(args.__at(0))) } unless block_given?
    raise ArgumentError, "wrong number of arguments (given #{args.__size}, expected 0..1)" if args.__size > 1

    n = args.__at(0)
    n = n.nil? ? __size : __int(n)
    return self if n < 0 || n > __size

    items = __get(0, __size)
    size = items.__size
    # Every place is in `at`; the first `n` make the row and the rest wait, `left` counting the turns each has.
    at = Array.__new(size) { |i| i }
    left = Array.__new(n) { |i| size - i }
    while true
      yield items.__pick(at.take(n))
      k = n - 1
      while k >= 0
        if (left[k] -= 1) == 0
          at << at.delete_at(k)
          left[k] = size - k
          k -= 1
        else
          other = size - left.__at(k)
          at[k], at[other] = at.__at(other), at.__at(k)
          break
        end
      end
      return self if k < 0
    end
  end

  def repeated_combination(given)
    n = __int(given)
    unless block_given?
      return __to_enum(:repeated_combination, given) do
        k = __int(given)
        k == 0 ? 1 : k < 0 || size == 0 ? 0 : Array.__choose(size + k - 1, k)
      end
    end

    items = __get(0, __size)
    return self if n < 0 || (n > 0 && items.empty?)

    last = items.__size - 1
    at = Array.__new(n, 0)
    while true
      yield items.__pick(at)
      k = n - 1
      k -= 1 while k >= 0 && at.__at(k) == last
      return self if k < 0

      i = at.__at(k) + 1
      while k < n
        at[k] = i
        k += 1
      end
    end
  end

  def repeated_permutation(given)
    n = __int(given)
    return __to_enum(:repeated_permutation, given) { (k = __int(given)) < 0 ? 0 : size**k } unless block_given?

    items = __get(0, __size)
    return self if n < 0 || (n > 0 && items.empty?)

    at = Array.__new(n, 0)
    while true
      yield items.__pick(at)
      k = n - 1
      while k >= 0 && (at[k] += 1) == items.__size
        at[k] = 0
        k -= 1
      end
      return self if k < 0
    end
  end

  def bsearch(&)
    return __to_enum(:bsearch) unless block_given?

    i = __bsearch_index(&)
    i && __at(i)
  end

  def bsearch_index
    return __to_enum(:bsearch_index) unless block_given?

    low = 0
    high = __size
    found = nil
    while low < high
      mid = low + (high - low) / 2
      r = yield(__at(mid))
      case r
      when true then found = high = mid
      when false, nil then low = mid + 1
      when Numeric
        order = r <=> 0
        return mid if order == 0

        order < 0 ? high = mid : low = mid + 1
      else raise TypeError, "wrong argument type #{r.class} (must be numeric, true, false or nil)"
      end
    end
    found
  end

  def sample(n = (one = true), random: nil)
    return empty? ? nil : __at(Kernel.rand(__size)) if one

    shuffle.first(n)
  end

  def shuffle(random: nil)
    out = __get(0, __size)
    i = out.size
    while i > 1
      j = random ? random.rand(i) : Kernel.rand(i)
      i -= 1
      out[i], out[j] = out[j], out[i]
    end
    out
  end

  def shuffle!(**opts) = __replace(shuffle(**opts))
end
