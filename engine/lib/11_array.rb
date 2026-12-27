class Array
  include Enumerable

  def self.[](*items) = equal?(Array) ? items : allocate.replace(items)
  def self.try_convert(value) = value.respond_to?(:to_ary) ? value.to_ary : nil

  def initialize(size = (none = true; 0), value = nil)
    clear
    return self if none
    return replace(size.to_ary) if !block_given? && size.respond_to?(:to_ary)

    size = Enumerable.__count(size)
    raise ArgumentError, "negative array size" if size < 0
    raise ArgumentError, "array size too big" if size > 2**60
    return __fill(size, value) unless block_given?

    i = 0
    while i < size
      self << yield(i)
      i += 1
    end
    self
  end
  private :initialize

  def __index(value, what = nil)
    return value if Integer === value
    raise TypeError, "no implicit conversion from nil to integer" if value.nil?
    raise TypeError, "no implicit conversion of #{value == true || value == false ? value : value.class} into Integer" unless value.respond_to?(:to_int)

    value.to_int
  end

  def __check
    raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
  end

  def each
    return to_enum(:each) { size } unless block_given?

    i = 0
    while i < __size
      yield __at(i)
      i += 1
    end
    self
  end

  def each_index
    return to_enum(:each_index) { size } unless block_given?

    i = 0
    while i < __size
      yield i
      i += 1
    end
    self
  end

  def each_with_index
    return to_enum(:each_with_index) { size } unless block_given?

    i = 0
    while i < __size
      yield __at(i), i
      i += 1
    end
    self
  end

  def reverse_each
    return to_enum(:reverse_each) { size } unless block_given?

    i = __size - 1
    while i >= 0
      i = __size - 1 if i >= __size
      yield __at(i)
      i -= 1
    end
    self
  end

  def map
    return to_enum(:map) { size } unless block_given?

    out = []
    i = 0
    while i < __size
      out << yield(__at(i))
      i += 1
    end
    out
  end
  def collect(&) = block_given? ? map(&) : to_enum(:collect) { size }

  def map!
    return to_enum(:map!) { size } unless block_given?

    __check
    i = 0
    while i < __size
      self[i] = yield(__at(i))
      i += 1
    end
    self
  end
  def collect!(&) = block_given? ? map!(&) : to_enum(:collect!) { size }

  def select
    return to_enum(:select) { size } unless block_given?

    out = []
    i = 0
    while i < __size
      x = __at(i)
      out << x if yield(x)
      i += 1
    end
    out
  end
  def filter(&) = block_given? ? select(&) : to_enum(:filter) { size }

  def reject
    return to_enum(:reject) { size } unless block_given?

    out = []
    i = 0
    while i < __size
      x = __at(i)
      out << x unless yield(x)
      i += 1
    end
    out
  end

  # Keep what the block says to keep, and leave a consistent array if it raises.
  def __keep
    __check
    kept = []
    i = 0
    begin
      while i < __size
        x = __at(i)
        keep = yield(x)
        i += 1
        kept << x if keep
      end
    ensure
      changed = kept.__size != i
      replace(i < __size ? kept + __part(i, __size - i) : kept) if changed
    end
    changed
  end

  def __part(from, count) = [].replace(self).__send__(:[], from, count)

  def select!(&block)
    return to_enum(:select!) { size } unless block

    __keep(&block) ? self : nil
  end
  def filter!(&) = block_given? ? select!(&) : to_enum(:filter!) { size }
  def keep_if(&block)
    return to_enum(:keep_if) { size } unless block

    __keep(&block)
    self
  end

  def reject!
    return to_enum(:reject!) { size } unless block_given?

    __keep { |x| !yield(x) } ? self : nil
  end

  def delete_if
    return to_enum(:delete_if) { size } unless block_given?

    __keep { |x| !yield(x) }
    self
  end

  def at(i) = __at(__index(i))

  def first(n = (one = true))
    return __at(0) if one

    n = __index(n)
    raise ArgumentError, "negative array size (or size too big)" if n < 0

    __part(0, n)
  end

  def last(n = (one = true))
    return __at(-1) if one

    n = __index(n)
    raise ArgumentError, "negative array size (or size too big)" if n < 0

    n = __size if n > __size
    __part(__size - n, n)
  end

  def take(n)
    n = __index(n)
    raise ArgumentError, "attempt to take negative size" if n < 0

    __part(0, n)
  end

  def drop(n)
    n = __index(n)
    raise ArgumentError, "attempt to drop negative size" if n < 0

    __part(n, __size) || []
  end

  def pop(n = (one = true))
    return __pop if one

    __check
    n = __index(n)
    raise ArgumentError, "negative array size" if n < 0

    n = __size if n > __size
    out = __part(__size - n, n)
    self[__size - n, n] = []
    out
  end

  def shift(n = (one = true))
    return __shift if one

    __check
    n = __index(n)
    raise ArgumentError, "negative array size" if n < 0

    out = __part(0, n)
    self[0, n] = []
    out
  end

  def insert(at, *items)
    __check
    at = __index(at)
    return self if items.empty?

    if at < 0
      raise IndexError, "index #{at} too small for array; minimum: -#{__size + 1}" if at + __size + 1 < 0

      at += __size + 1
    end
    self[at, 0] = items
    self
  end

  def delete_at(i) = __delete_at(__index(i))

  def delete(value)
    found = none = Object.new
    __keep { |x| x == value ? (found = x; false) : true }
    return found unless none.equal?(found)

    block_given? ? yield(value) : nil
  end

  def slice!(from, count = (one = true))
    __check
    if one
      return __delete_at(__index(from)) unless Range === from

      out = self[from]
      return nil if out.nil?

      first = from.begin.nil? ? 0 : __index(from.begin)
      first += __size if first < 0
      self[first, out.__size] = []
      return out
    end
    from = __index(from)
    out = self[from, count]
    return nil if out.nil?

    from += __size if from < 0
    self[from, out.__size] = [] if out.__size > 0
    out
  end

  def fetch(i, default = (none = true))
    at = __index(i)
    at += __size if at < 0
    return __at(at) if at >= 0 && at < __size
    return yield(i) if block_given?
    return default unless none

    raise IndexError, "index #{__index(i)} outside of array bounds: #{-__size}...#{__size}"
  end

  def values_at(*places)
    out = []
    places.each do |place|
      if Range === place
        from = place.begin.nil? ? 0 : __index(place.begin)
        from += __size if from < 0
        to = place.end.nil? ? __size - 1 : __index(place.end)
        to += __size if to < 0
        to -= 1 if place.exclude_end? && !place.end.nil?
        raise RangeError, "#{place} out of range" if from < 0
        next if from > __size

        from.upto(to) { |i| out << __at(i) }
      else out << __at(__index(place))
      end
    end
    out
  end

  def dig(i, *rest)
    found = at(i)
    return found if rest.empty? || found.nil?
    raise TypeError, "#{found.class} does not have #dig method" unless found.respond_to?(:dig)

    found.dig(*rest)
  end

  def index(value = (none = true))
    return to_enum(:index) { nil } if none && !block_given?

    i = 0
    while i < __size
      return i if none ? yield(__at(i)) : __at(i) == value

      i += 1
    end
    nil
  end
  def find_index(value = (none = true), &) = none ? (block_given? ? index(&) : to_enum(:find_index) { nil }) : index(value)

  def rindex(value = (none = true))
    return to_enum(:rindex) { nil } if none && !block_given?

    i = __size - 1
    while i >= 0
      return i if none ? yield(__at(i)) : __at(i) == value

      i = __size if i > __size
      i -= 1
    end
    nil
  end

  def -(other) = __difference(Array(__ary(other)))

  def __ary(other)
    return other if Array === other
    raise TypeError, "no implicit conversion of #{other.nil? ? "nil" : other.class} into Array" unless other.respond_to?(:to_ary)

    other.to_ary
  end

  def __difference(other)
    seen = {}
    other.each { |x| seen[x] = true }
    reject { |x| seen.key?(x) }
  end

  def difference(*others) = others.inject(__part(0, __size)) { |out, o| out - o }
  def union(*others) = others.inject(__part(0, __size)) { |out, o| out.concat(__ary(o)) }.uniq
  def intersection(*others) = others.inject(uniq) { |out, o| out & o }
  def |(other) = (__part(0, __size) + __ary(other)).uniq

  def &(other)
    seen = {}
    __ary(other).each { |x| seen[x] = true }
    uniq.select { |x| seen.key?(x) }
  end

  def intersect?(other) = !(self & other).empty?

  def *(by)
    return join(by.to_str) if by.respond_to?(:to_str)

    by = __index(by)
    raise ArgumentError, "argument must be non-negative" if by < 0

    out = []
    by.times { out.concat(self) }
    out
  end

  def <=>(other)
    return nil unless other.respond_to?(:to_ary)

    other = other.to_ary
    return 0 if equal?(other)

    i = 0
    while i < __size && i < other.__size
      order = (__at(i) <=> other.__at(i))
      return order unless order == 0

      i += 1
    end
    __size <=> other.__size
  end

  def compact = reject { |x| nil.equal?(x) }
  def compact! = __keep { |x| !nil.equal?(x) } ? self : nil

  def uniq(&)
    seen = {}
    out = []
    each do |x|
      key = block_given? ? yield(x) : x
      next if seen.key?(key)

      seen[key] = true
      out << x
    end
    out
  end

  def uniq!(&)
    __check
    out = uniq(&)
    out.__size == __size ? nil : replace(out)
  end

  def flatten(depth = -1)
    depth = depth.nil? ? -1 : __index(depth)
    out = []
    __flatten_into(out, depth, [])
    out
  end

  def __flatten_into(out, depth, above)
    raise ArgumentError, "tried to flatten recursive array" if above.any? { |a| a.equal?(self) }

    above.push(self)
    changed = false
    each do |x|
      list = Array === x ? x : (!(String === x || Symbol === x || Numeric === x || nil.equal?(x)) && x.respond_to?(:to_ary, true) ? x.__send__(:to_ary) : nil)
      if list && depth != 0
        list.__flatten_into(out, depth - 1, above)
        changed = true
      else out << x
      end
    end
    above.pop
    changed
  end

  def flatten!(depth = -1)
    __check
    out = []
    changed = __flatten_into(out, depth.nil? ? -1 : __index(depth), [])
    changed ? replace(out) : nil
  end

  def reverse! = replace(reverse)

  def rotate(n = 1)
    return [] if empty?

    n = __index(n) % __size
    __part(n, __size) + __part(0, n)
  end

  def rotate!(n = 1)
    __check
    n = __index(n)
    replace(rotate(n))
  end

  def sort(&block) = __sort(block)
  def sort!(&block)
    __check
    replace(__sort(block))
  end

  def sort_by!(&block)
    return to_enum(:sort_by!) { size } unless block

    __check
    replace(sort_by(&block))
  end

  def transpose
    return [] if empty?

    rows = map { |r| __ary(r) }
    width = rows[0].__size
    rows.each { |r| raise IndexError, "element size differs (#{r.__size} should be #{width})" if r.__size != width }
    Array.new(width) { |i| rows.map { |r| r.__at(i) } }
  end

  def assoc(key) = each { |x| x = x.to_ary if !(Array === x) && x.respond_to?(:to_ary); return x if Array === x && x.__at(0) == key } && nil
  def rassoc(value) = each { |x| x = x.to_ary if !(Array === x) && x.respond_to?(:to_ary); return x if Array === x && x.__at(1) == value } && nil

  def fill(*args)
    __check
    if block_given?
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 0..2)" if args.size > 2
      from, count = args
    else
      raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 1..3)" if args.empty? || args.size > 3
      value, from, count = args
    end
    if Range === from
      raise TypeError, "no implicit conversion of Range into Integer" if count

      first = from.begin.nil? ? 0 : __index(from.begin)
      first += __size if first < 0
      raise RangeError, "#{from.inspect} out of range" if first < 0

      last = from.end.nil? ? __size : __index(from.end)
      last += __size if last < 0
      last += 1 unless from.exclude_end? || from.end.nil?
    else
      first = from.nil? ? 0 : __index(from)
      first += __size if first < 0
      first = 0 if first < 0
      last = count.nil? ? __size : first + __index(count)
    end
    i = first
    while i < last
      self[i] = block_given? ? yield(i) : value
      i += 1
    end
    self
  end

  def to_h
    out = {}
    each_with_index do |x, i|
      if block_given?
        x = yield(x)
        raise TypeError, "wrong element type #{x.class} (expected array)" unless x.respond_to?(:to_ary)
        out.__add_pair(x)
      else
        raise TypeError, "wrong element type #{x.class} at #{i} (expected array)" unless x.respond_to?(:to_ary)
        pair = x.to_ary
        raise ArgumentError, "wrong array length at #{i} (expected 2, was #{pair.size})" unless pair.size == 2

        out[pair.__at(0)] = pair.__at(1)
      end
    end
    out
  end

  def product(*others)
    lists = [self, *others.map { |o| __ary(o) }]
    unless block_given?
      raise RangeError, "too big to product" if lists.inject(1) { |n, l| n * l.size } > 2**62
    end
    out = [[]]
    lists.each { |list| out = out.flat_map { |row| list.map { |x| row + [x] } } }
    return out unless block_given?

    out.each { |row| yield row }
    self
  end

  def combination(n)
    n = __index(n)
    return to_enum(:combination, n) { Array.__choose(size, n) } unless block_given?

    items = __part(0, __size)
    __combine(items, n, 0, []) { |row| yield row }
    self
  end

  def self.__choose(size, n)
    return 0 if n < 0 || n > size

    (1..n).inject(1) { |r, i| r * (size - i + 1) / i }
  end

  def __combine(items, n, from, row, &block)
    return if n < 0
    return yield(row.dup) if n == 0

    i = from
    while i <= items.__size - n
      row.push(items.__at(i))
      __combine(items, n - 1, i + 1, row, &block)
      row.pop
      i += 1
    end
  end

  def permutation(n = nil)
    n = n.nil? ? nil : __index(n)
    return to_enum(:permutation, *n) { (k = n || size) < 0 || k > size ? 0 : (0...k).inject(1) { |r, i| r * (size - i) } } unless block_given?

    items = __part(0, __size)
    want = n || items.__size
    return self if want < 0 || want > items.__size

    __permute(items, want, [], Array.new(items.__size, false)) { |row| yield row }
    self
  end

  def __permute(items, n, row, used, &block)
    return yield(row.dup) if row.__size == n

    items.each_with_index do |x, i|
      next if used.__at(i)

      used[i] = true
      row.push(x)
      __permute(items, n, row, used, &block)
      row.pop
      used[i] = false
    end
  end

  def repeated_combination(n)
    n = __index(n)
    return to_enum(:repeated_combination, n) { n < 0 ? 0 : (n == 0 ? 1 : (size == 0 ? 0 : Array.__choose(size + n - 1, n))) } unless block_given?

    items = __part(0, __size)
    step = lambda do |from, row|
      if row.size == n then yield row.dup
      else from.upto(items.size - 1) { |i| step.call(i, row + [items[i]]) }
      end
    end
    step.call(0, []) if n >= 0
    self
  end

  def repeated_permutation(n)
    n = __index(n)
    return to_enum(:repeated_permutation, n) { n < 0 ? 0 : size**n } unless block_given?

    items = __part(0, __size)
    step = lambda do |row|
      if row.size == n then yield row.dup
      else items.each { |x| step.call(row + [x]) }
      end
    end
    step.call([]) if n >= 0
    self
  end

  def bsearch(&) = block_given? ? ((i = bsearch_index(&)) && __at(i)) : to_enum(:bsearch)

  def bsearch_index
    return to_enum(:bsearch_index) unless block_given?

    low = 0
    high = __size
    found = nil
    while low < high
      mid = (low + high) / 2
      r = yield(__at(mid))
      case r
      when true
        found = high = mid
      when false, nil then low = mid + 1
      when Numeric
        return mid if r == 0

        r < 0 ? high = mid : low = mid + 1
      else raise TypeError, "wrong argument type #{r.class} (must be numeric, true, false or nil)"
      end
    end
    found
  end

  def cycle(n = nil)
    return to_enum(:cycle, *n) { empty? ? 0 : n ? size * [__index(n), 0].max : Float::INFINITY } unless block_given?

    if n.nil?
      each { |x| yield x } until empty?
    else
      __index(n).times { each { |x| yield x } }
    end
    nil
  end

  def count(value = (none = true))
    return size if none && !block_given?

    n = 0
    each { |x| n += 1 if none ? yield(x) : x == value }
    n
  end

  def any?(pattern = (none = true))
    i = 0
    while i < __size
      x = __at(i)
      return true if none ? (block_given? ? yield(x) : x) : pattern === x

      i += 1
    end
    false
  end

  def deconstruct = self
  def freeze = super
  def filter_map
    return to_enum(:filter_map) { size } unless block_given?

    out = []
    each { |x| (r = yield(x)) && out << r }
    out
  end

  def sample(n = (one = true), random: nil)
    return empty? ? nil : __at(Kernel.rand(__size)) if one

    shuffle.first(n)
  end

  def shuffle(random: nil)
    out = __part(0, __size)
    i = out.size
    while i > 1
      j = random ? random.rand(i) : Kernel.rand(i)
      i -= 1
      out[i], out[j] = out[j], out[i]
    end
    out
  end

  def shuffle!(**opts) = replace(shuffle(**opts))
end
