class Hash
  include Enumerable

  def self.[](*items)
    out = allocate
    if items.size == 1
      item = items[0]
      if item.respond_to?(:to_hash)
        item.to_hash.each { |k, v| out[k] = v }
        return out
      elsif item.respond_to?(:to_ary)
        item.to_ary.each do |pair|
          raise ArgumentError, "wrong element type #{pair.class} (expected array)" unless pair.respond_to?(:to_ary)

          pair = pair.to_ary
          raise ArgumentError, "invalid number of elements (#{pair.size} for 1..2)" unless pair.size.between?(1, 2)

          out[pair[0]] = pair[1]
        end
        return out
      end
    end
    raise ArgumentError, "odd number of arguments for Hash" if items.size.odd?

    items.each_slice(2) { |k, v| out[k] = v }
    out
  end

  def self.try_convert(value) = value.respond_to?(:to_hash) ? value.to_hash : nil
  def self.ruby2_keywords_hash?(_hash) = false
  def self.ruby2_keywords_hash(hash) = hash.dup

  def initialize(default = (none = true; nil), capacity: nil, &block)
    raise ArgumentError, "wrong number of arguments (given 1, expected 0)" if block && !none

    if block
      raise TypeError, "default_proc takes two arguments (2 for #{block.arity})" if block.lambda? && block.arity != 2 && (block.arity >= 0 || block.arity < -3)

      self.default_proc = block
    else self.default = default
    end
  end
  private :initialize

  def __check
    raise FrozenError.new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
  end

  def __add_pair(pair)
    raise TypeError, "wrong element type #{pair.class} (expected array)" unless pair.respond_to?(:to_ary)

    pair = pair.to_ary
    raise ArgumentError, "element has wrong array length (expected 2, was #{pair.size})" unless pair.size == 2

    self[pair.__at(0)] = pair.__at(1)
  end

  def each
    return to_enum(:each) { size } unless block_given?

    i = 0
    while i < __slots
      if (pair = __pair(i))
        yield pair
      end
      i += 1
    end
    self
  end
  alias each_pair each

  def each_key
    return to_enum(:each_key) { size } unless block_given?

    each { |k, _| yield k }
  end

  def each_value
    return to_enum(:each_value) { size } unless block_given?

    each { |_, v| yield v }
  end

  def fetch(key, default = (none = true))
    found = __fetch(key, NONE)
    return found unless NONE.equal?(found)
    return yield(key) if block_given?
    return default unless none

    raise KeyError.new("key not found: #{key.inspect}", receiver: self, key: key)
  end
  NONE = Object.new.freeze
  private_constant :NONE

  def delete(key)
    found = __delete(key, NONE)
    return found unless NONE.equal?(found)

    block_given? ? yield(key) : nil
  end

  def dig(key, *rest)
    found = self[key]
    return found if rest.empty? || found.nil?
    raise TypeError, "#{found.class} does not have #dig method" unless found.respond_to?(:dig)

    found.dig(*rest)
  end

  def value?(value) = each { |_, v| return true if v == value } && false
  alias has_value? value?
  def key(value) = each { |k, v| return k if v == value } && nil
  def values_at(*keys) = keys.map { |k| self[k] }
  def fetch_values(*keys, &) = keys.map { |k| fetch(k, &) }
  def assoc(key) = each { |k, v| return [k, v] if k == key } && nil
  def rassoc(value) = each { |k, v| return [k, v] if v == value } && nil
  def to_proc = method(:[]).to_proc.then { |m| h = self; lambda { |k| h[k] } }
  def first(n = (one = true)) = one ? (each { |pair| return pair } && nil) : super(n)

  # A plain hash with the same pairs, and no default.
  def __bare
    out = {}
    out.compare_by_identity if compare_by_identity?
    out
  end

  def select
    return to_enum(:select) { size } unless block_given?

    out = __bare
    each { |k, v| out[k] = v if yield(k, v) }
    out
  end
  def filter(&) = block_given? ? select(&) : to_enum(:filter) { size }

  def reject
    return to_enum(:reject) { size } unless block_given?

    out = __bare
    each { |k, v| out[k] = v unless yield(k, v) }
    out
  end

  def __remove_if
    __check
    before = size
    each { |k, v| __delete(k, nil) if yield(k, v) }
    before != size
  end

  def select!
    return to_enum(:select!) { size } unless block_given?

    __remove_if { |k, v| !yield(k, v) } ? self : nil
  end
  def filter!(&) = block_given? ? select!(&) : to_enum(:filter!) { size }

  def keep_if
    return to_enum(:keep_if) { size } unless block_given?

    __remove_if { |k, v| !yield(k, v) }
    self
  end

  def reject!
    return to_enum(:reject!) { size } unless block_given?

    __remove_if { |k, v| yield(k, v) } ? self : nil
  end

  def delete_if
    return to_enum(:delete_if) { size } unless block_given?

    __remove_if { |k, v| yield(k, v) }
    self
  end

  def partition
    return to_enum(:partition) { size } unless block_given?

    yes = []
    no = []
    each { |k, v| (yield(k, v) ? yes : no) << [k, v] }
    [yes, no]
  end

  def min_by(n = nil, &block) = super
  def find_all(&) = to_a.select(&)

  def map
    return to_enum(:map) { size } unless block_given?

    out = []
    each { |pair| out << yield(pair) }
    out
  end
  alias collect map

  def any?(pattern = (none = true))
    return !empty? if none && !block_given?

    each { |pair| return true if none ? yield(pair) : pattern === pair }
    false
  end

  def all?(pattern = (none = true))
    return true if none && !block_given?

    each { |pair| return false unless none ? yield(pair) : pattern === pair }
    true
  end

  def count(value = (none = true))
    return size if none && !block_given?

    n = 0
    each { |pair| n += 1 if none ? yield(pair) : pair == value }
    n
  end

  def to_h
    return __plain unless block_given?

    out = {}
    each { |k, v| out.__add_pair(yield(k, v)) }
    out
  end

  def merge(*others, &block)
    out = dup
    others.each { |o| out.__merge(o, block) }
    out
  end

  def merge!(*others, &block)
    __check
    others.each { |o| __merge(o, block) }
    self
  end
  alias update merge!

  def __merge(other, block)
    unless Hash === other
      raise TypeError, "no implicit conversion of #{other.nil? ? "nil" : other.class} into Hash" unless other.respond_to?(:to_hash)

      other = other.to_hash
    end
    other.each do |k, v|
      if block && !NONE.equal?(old = __fetch(k, NONE))
        v = block.call(k, old, v)
      end
      store(k, v)
    end
  end

  def transform_values
    return to_enum(:transform_values) { size } unless block_given?

    out = __bare
    each { |k, v| out[k] = yield(v) }
    out
  end

  def transform_values!
    return to_enum(:transform_values!) { size } unless block_given?

    __check
    each { |k, v| store(k, yield(v)) }
    self
  end

  def transform_keys(names = nil)
    return to_enum(:transform_keys) { size } if names.nil? && !block_given?

    out = {}
    each do |k, v|
      new = names ? names.fetch(k) { block_given? ? yield(k) : k } : yield(k)
      out[new] = v
    end
    out
  end

  def transform_keys!(names = nil, &)
    return to_enum(:transform_keys!) { size } if names.nil? && !block_given?

    __check
    replace(transform_keys(names, &)).then { self }
  end

  def slice(*keys)
    out = __bare
    keys.each { |k| found = __fetch(k, NONE); out[k] = found unless NONE.equal?(found) }
    out
  end

  def except(*keys)
    out = __bare
    each { |k, v| out[k] = v }
    keys.each { |k| out.__delete(k, nil) }
    out
  end

  def invert = each_with_object({}) { |(k, v), out| out[v] = k }
  def compact = reject { |_, v| nil.equal?(v) }
  def compact! = reject! { |_, v| nil.equal?(v) }

  def shift
    __check
    each { |k, v| __delete(k, nil); return [k, v] }
    nil
  end

  def sort(&) = to_a.sort(&)
  def flatten(depth = 1)
    raise TypeError, "no implicit conversion of #{depth.class} into Integer" unless Integer === depth

    return to_a if depth == 0

    depth < 0 ? to_a.flatten : to_a.flatten(depth)
  end

  def sum(init = 0, &) = to_a.sum(init, &)
  def rehash = replace(to_a.each_with_object(__bare) { |(k, v), out| out[k] = v })
  def <=(other) = size <= other.to_hash.size && all? { |k, v| other.key?(k) && other[k] == v }
  def >=(other) = other.to_hash <= self
  def <(other) = size < other.to_hash.size && self <= other
  def >(other) = other.to_hash < self
  def deconstruct_keys(_keys) = self

  def filter_map
    return to_enum(:filter_map) { size } unless block_given?

    out = []
    each { |pair| (r = yield(pair)) && out << r }
    out
  end
end
