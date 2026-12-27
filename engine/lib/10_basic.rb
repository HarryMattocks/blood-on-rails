class Integer
  def times
    return to_enum(:times) { self } unless block_given?

    i = 0
    while i < self
      yield i
      i += 1
    end
    self
  end
end

class Array
  def each
    return to_enum(:each) { size } unless block_given?

    i = 0
    while i < __size
      yield __at(i)
      i += 1
    end
    self
  end

  def map
    out = []
    i = 0
    while i < __size
      out << yield(__at(i))
      i += 1
    end
    out
  end

  def reverse_each
    i = __size - 1
    while i >= 0
      yield __at(i)
      i -= 1
    end
    self
  end

  def sum(init = 0)
    each { |x| init += block_given? ? yield(x) : x }
    init
  end

  def pop = __pop
  def drop(n) = self[n..] || []
  def first(n = (one = true)) = one ? __at(0) : self[0, n]
  def reject = each_with_object([]) { |x, out| out << x unless yield(x) }

  def each_with_object(memo)
    each { |x| yield x, memo }
    memo
  end
end

class Hash
  def each
    i = 0
    while i < __slots
      if (pair = __pair(i))
        yield pair
      end
      i += 1
    end
    self
  end
end

class String
  def split(by = " ", limit = 0) = __split(by, limit)
  def include?(other) = !__byteindex(other, 0).nil?
  def delete_suffix(other) = end_with?(other) ? byteslice(0, bytesize - other.bytesize) : dup
end
