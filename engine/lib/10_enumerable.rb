module Comparable
  # A method that needs an answer from `<=>` passes it to __sign, which gives -1, 0 or 1, or raises when it is nil.
  def <(other) = __sign(self <=> other, self, other) < 0
  def <=(other) = __sign(self <=> other, self, other) <= 0
  def >(other) = __sign(self <=> other, self, other) > 0
  def >=(other) = __sign(self <=> other, self, other) >= 0
  def between?(low, high) = __sign(self <=> low, self, low) >= 0 && __sign(self <=> high, self, high) <= 0

  def clamp(low, high = (range = true))
    if range
      ends = __range_values(low)
      raise TypeError, "wrong argument type #{Array.__kind(low)} (expected Range)" unless ends
      raise ArgumentError, "cannot clamp with an exclusive range" if ends.__at(2) && !ends.__at(1).nil?

      low, high = ends.__at(0), ends.__at(1)
    end
    if !low.nil? && !high.nil? && __sign(low <=> high, low, high) > 0
      raise ArgumentError, "min argument must be less than or equal to max argument"
    end

    unless low.nil?
      order = __sign(self <=> low, self, low)
      return self if order == 0
      return low if order < 0
    end
    return high if !high.nil? && __sign(self <=> high, self, high) > 0

    self
  end
end

module Kernel
  private

  # A warning the core gives about the line that called it.
  def __caution(text)
    return if $VERBOSE.nil?

    where = __backtrace(0)[0]
    text = "#{where[/\A.*?:\d+/]}: warning: #{text}\n"
    defined?(Warning) ? Warning.warn(text) : $stderr.write(text)
  end

  def __no_key(hash, key)
    shown = begin
      key.inspect
    rescue Exception
      Kernel.instance_method(:to_s).bind_call(key)
    end
    shown = "#{shown[0, 62]}..." if shown.size > 65
    raise KeyError.__new("key not found: #{shown}", receiver: hash, key: key)
  end
end

module Enumerable
  # An `each` may yield several values, which most methods here take as one array and a few pass on as they are.
  # `__array` is the array itself when a plain one can be walked by place, which is much faster than a block in a block.

  def __each_one(*args, **opts, &block)
    return each(&block) if __yields_one? && args.empty?

    each(*args, **opts) { |*x| yield(Enumerable.__one(x)); nil }
  end

  # For the methods that tell `each` what their block returned.
  def __pass_each(*args, **opts, &block)
    return each(&block) if __yields_one? && args.empty?

    each(*args, **opts) { |*x| yield(Enumerable.__one(x)) }
  end

  def __size_or_nil = __maybe(self, :size, nil)

  def to_a(*args, **opts) = __entries(*args, **opts)
  alias entries to_a

  def __entries(*args, **opts)
    out = []
    __each_one(*args, **opts) { |x| out << x }
    out
  end

  # `each` may look at how many arguments the block takes.
  def map(&block)
    return __to_enum(__called) { __size_or_nil } unless block

    out = []
    if (h = __hash)
      return out unless (i = h.__next(0))

      h.__walk
      begin
        if block.lambda? && !block.arity.__between?(-2, 1)
          while i
            out << yield(h.__key(i), h.__val(i))
            i = h.__next(i + 1)
          end
        else
          while i
            out << yield(h.__pair(i))
            i = h.__next(i + 1)
          end
        end
      ensure
        h.__walked
      end
      return out
    end
    if __yields_one?
      # A lambda gets the key and the value of a pair as two arguments.
      if Hash === self && block.lambda? && !block.arity.__between?(-2, 1) then each { |x| out << yield(x[0], x[1]) }
      else each { |x| out << yield(x) }
      end
    elsif !block.lambda? && block.arity == 1 then each { |x| out << yield(x); nil }
    elsif !block.lambda? && block.arity == 2 then each { |x, y| out << yield(x, y); nil }
    else each { |*x| out << yield(*x); nil }
    end
    out
  end
  alias collect map

  def flat_map
    return __to_enum(__called) { __size_or_nil } unless block_given?

    out = []
    if (list = __array)
      i = 0
      while i < list.__size
        r = yield(list.__at(i))
        (more = __try_array(r)) ? out.concat(more) : out << r
        i += 1
      end
      return out
    end
    each do |*x|
      r = yield(*x)
      (more = __try_array(r)) ? out.concat(more) : out << r
      nil
    end
    out
  end
  alias collect_concat flat_map

  def select
    return __to_enum(__called) { __size_or_nil } unless block_given?

    out = []
    __each_one { |x| out << x if yield(x) }
    out
  end
  alias filter select
  alias find_all select

  def filter_map
    return __to_enum(:filter_map) { __size_or_nil } unless block_given?

    out = []
    if (list = __array)
      i = 0
      while i < list.__size
        (r = yield(list.__at(i))) && out << r
        i += 1
      end
    elsif __yields_one? then each { |x| (r = yield(x)) && out << r }
    else each { |*x| (r = yield(*x)) && out << r; nil }
    end
    out
  end

  def reject
    return __to_enum(:reject) { __size_or_nil } unless block_given?

    out = []
    __each_one { |x| out << x unless yield(x) }
    out
  end

  def find(if_none = (plain = true; nil))
    return plain ? __to_enum(__called) : __to_enum(__called, if_none) unless block_given?

    if (list = __array)
      i = 0
      while i < list.__size
        x = list.__at(i)
        return x if yield(x)

        i += 1
      end
    else __each_one { |x| return x if yield(x) }
    end
    if_none.nil? ? nil : if_none.call
  end
  alias detect find

  def find_index(value = (none = true))
    return __to_enum(:find_index) if none && !block_given?

    i = 0
    if none
      if __yields_one? then each { |x| return i if yield(x); i += 1 }
      else each { |*x| return i if yield(*x); i += 1 }
      end
    else
      __caution("given block not used") if block_given?
      __each_one { |x| return i if x == value; i += 1 }
    end
    nil
  end

  def each_with_index(*args)
    return __to_enum(:each_with_index, *args) { __size_or_nil } unless block_given?

    i = 0
    if args.empty?
      if (list = __array)
        while i < list.__size
          yield list.__at(i), i
          i += 1
        end
        return self
      elsif (h = __hash)
        return self unless (k = h.__next(0))

        h.__walk
        begin
          while k
            yield h.__pair(k), i
            i += 1
            k = h.__next(k + 1)
          end
        ensure
          h.__walked
        end
        return self
      end
    end
    __pass_each(*args) do |x|
      n = i
      i += 1
      yield x, n
    end
    self
  end

  def each_with_object(memo)
    return __to_enum(:each_with_object, memo) { __size_or_nil } unless block_given?

    if (list = __array)
      i = 0
      while i < list.__size
        yield list.__at(i), memo
        i += 1
      end
    elsif (h = __hash)
      return memo unless (i = h.__next(0))

      h.__walk
      begin
        while i
          yield h.__pair(i), memo
          i = h.__next(i + 1)
        end
      ensure
        h.__walked
      end
    else __pass_each { |x| yield x, memo }
    end
    memo
  end

  def each_entry(*args, **opts)
    return __to_enum(:each_entry, *args, **opts) { __size_or_nil } unless block_given?

    __each_one(*args, **opts) { |x| yield x }
    self
  end

  def reverse_each(*args)
    return __to_enum(:reverse_each, *args) { __size_or_nil } unless block_given?

    list = Enumerable.instance_method(:to_a).bind_call(self, *args)
    i = list.__size
    while i > 0
      i -= 1
      yield list.__at(i)
      i = list.__size if i > list.__size
    end
    self
  end

  def inject(init = (none = true), op = (one = true))
    if block_given?
      __caution("given block not used") if !one && $VERBOSE
    elsif none then raise ArgumentError, "wrong number of arguments (given 0, expected 1..2)"
    elsif one
      op = init
      none = true
    end
    unless block_given? && one
      raise TypeError, "#{op.inspect} is not a symbol nor a string" unless Symbol === op || (name = __try_string(op))

      op = name.to_sym if name
      return __fold(none, init, op)
    end

    memo = none ? nil : init
    if (list = __array)
      i = 0
      if none
        return nil if list.__size == 0

        memo = list.__at(0)
        i = 1
      end
      while i < list.__size
        memo = yield(memo, list.__at(i))
        i += 1
      end
      return memo
    elsif (h = __hash)
      return memo unless (k = h.__next(0))

      h.__walk
      begin
        if none
          memo = h.__pair(k)
          k = h.__next(k + 1)
        end
        while k
          memo = yield(memo, h.__pair(k))
          k = h.__next(k + 1)
        end
      ensure
        h.__walked
      end
      return memo
    end
    __each_one do |x|
      if none
        memo = x
        none = false
      else memo = yield(memo, x)
      end
    end
    memo
  end
  alias reduce inject

  def __fold(first, memo, op)
    if (list = __array)
      return first ? list.__fold_from(1, list.__at(0), op) : list.__fold_from(0, memo, op)
    end
    memo = nil if first
    plain = op == :+ && Integer.__as_made?(:+) && Float.__as_made?(:+) && Integer.public_method_defined?(:+)
    __each_one do |x|
      if first
        memo = x
        first = false
      else memo = plain ? memo + x : memo.__public_send(op, x)
      end
    end
    memo
  end

  def sum(init = 0)
    # C asks whatever it is given for the ends of a range, and adds whole numbers up at once.
    ends = __range_values(self)
    if ends && !block_given? && !(Float === init) && Integer === (from = ends.__at(0)) && Integer === ends.__at(1)
      top = ends.__at(2) ? ends.__at(1) - 1 : ends.__at(1)
      return top < from ? init : init + (top - from + 1) * (top + from) / 2
    end

    state = [init, 0.0, Float === init, nil]
    if block_given?
      each { |*x| state.__sum_step(yield(x.__size > 1 ? x : x.__at(0))); nil }
    else __each_one { |x| state.__sum_step(x) }
    end
    state.__sum_end
  end

  def count(value = (none = true))
    n = 0
    if !none
      __caution("given block not used") if block_given?
      __each_one { |x| n += 1 if x == value }
    elsif !block_given? then each { n += 1 }
    elsif __yields_one? then each { |x| n += 1 if yield(x) }
    else each { |*x| n += 1 if yield(*x); nil }
    end
    n
  end

  def first(n = (one = true))
    if one
      found = nil
      __each_one do |x|
        found = x
        break
      end
      return found
    end
    n = __int(n)
    raise ArgumentError, "attempt to take negative size" if n < 0
    raise ArgumentError, "array size too big" if n > 1152921504606846975

    __take(n)
  end

  def take(n)
    n = __int(n)
    raise ArgumentError, "attempt to take negative size" if n < 0
    raise ArgumentError, "array size too big" if n > 1152921504606846975

    __take(n)
  end

  def __take(n)
    out = []
    return out if n == 0

    __each_one do |x|
      out << x
      break if out.__size >= n
    end
    out
  end

  def take_while
    return __to_enum(:take_while) unless block_given?

    out = []
    each { |*x| break unless yield(*x); out << Enumerable.__one(x); nil }
    out
  end

  def drop(n)
    n = __int(n)
    raise ArgumentError, "attempt to drop negative size" if n < 0

    out = []
    i = 0
    __each_one { |x| out << x if i >= n; i += 1 }
    out
  end

  def drop_while
    return __to_enum(:drop_while) unless block_given?

    out = []
    dropping = true
    __each_one { |x| dropping &&= yield(x); out << x unless dropping }
    out
  end

  def include?(value)
    __each_one { |x| return true if x.equal?(value) || x == value }
    false
  end
  alias member? include?

  def all?(pattern = (none = true))
    __caution("given block not used") if !none && block_given?
    if !none then __each_one { |x| return false unless pattern.__send__(:===, x) }
    elsif !block_given? then __each_one { |x| return false unless x }
    elsif __yields_one? then each { |x| return false unless yield(x) }
    else each { |*x| return false unless yield(*x) }
    end
    true
  end

  def any?(pattern = (none = true))
    __caution("given block not used") if !none && block_given?
    if !none then __each_one { |x| return true if pattern.__send__(:===, x) }
    elsif !block_given? then __each_one { |x| return true if x }
    elsif __yields_one? then each { |x| return true if yield(x) }
    else each { |*x| return true if yield(*x) }
    end
    false
  end

  def none?(pattern = (none = true))
    __caution("given block not used") if !none && block_given?
    if !none then __each_one { |x| return false if pattern.__send__(:===, x) }
    elsif !block_given? then __each_one { |x| return false if x }
    elsif __yields_one? then each { |x| return false if yield(x) }
    else each { |*x| return false if yield(*x) }
    end
    true
  end

  def one?(pattern = (none = true))
    __caution("given block not used") if !none && block_given?
    found = false
    each do |*x|
      next unless !none ? pattern.__send__(:===, Enumerable.__one(x)) : (block_given? ? yield(*x) : Enumerable.__one(x))
      return false if found

      found = true
      nil
    end
    found
  end

  def sort(&) = __entries.__sort!(&)

  def sort_by
    return __to_enum(:sort_by) { __size_or_nil } unless block_given?

    if (list = __array)
      n = list.__size
      keys = Array.__cap(n)
      items = Array.__cap(n)
      i = 0
      while i < list.__size
        x = list.__at(i)
        keys << yield(x)
        items << x
        i += 1
      end
    else
      keys = []
      items = []
      __each_one { |x| keys << yield(x); items << x }
    end
    items.__sort_by(keys)
  end

  def min(n = nil, &block)
    return __few_of(n, false, &block) unless n.nil?

    __most(-1, block)
  end

  def max(n = nil, &block)
    return __few_of(n, true, &block) unless n.nil?

    __most(1, block)
  end

  # The count is checked before anything is walked, as C checks it.
  def __few_of(n, most, &block)
    n = __int(n)
    raise ArgumentError, "negative size (#{n})" if n < 0
    return [] if n == 0

    __entries.__few(n, most, nil, &block)
  end

  def __most(want, block)
    best = nil
    first = true
    __each_one do |x|
      if first
        best = x
        first = false
      elsif (block ? __sign(block.call(x, best), x, best) : __compare(x, best)) == want then best = x
      end
    end
    best
  end

  # CRuby compares two at a time, and which of several equal ones it returns follows from that.
  def minmax(&block)
    order = block ? ->(a, b) { __sign(yield(a, b), a, b) } : ->(a, b) { __compare(a, b) }
    min = max = last = nil
    n = 0
    update = lambda do |a, b|
      if n <= 2 then min, max = a, b
      else
        min = a if order.call(a, min) < 0
        max = b if order.call(b, max) > 0
      end
    end
    __each_one do |x|
      n += 1
      if n.odd? then last = x
      else
        c = order.call(last, x)
        c == 0 ? update.call(last, last) : c < 0 ? update.call(last, x) : update.call(x, last)
      end
    end
    update.call(last, last) if n.odd?
    [min, max]
  end

  def min_by(n = (none = true; nil))
    return none ? __to_enum(:min_by) { __size_or_nil } : __to_enum(:min_by, n) { __size_or_nil } unless block_given?
    return __few_by(n, false) { |x| yield x } unless n.nil?

    best = key = nil
    first = true
    __each_one do |x|
      k = yield(x)
      if first || __compare(k, key) < 0
        best = x
        key = k
        first = false
      end
    end
    best
  end

  def max_by(n = (none = true; nil))
    return none ? __to_enum(:max_by) { __size_or_nil } : __to_enum(:max_by, n) { __size_or_nil } unless block_given?
    return __few_by(n, true) { |x| yield x } unless n.nil?

    best = key = nil
    first = true
    __each_one do |x|
      k = yield(x)
      if first || __compare(k, key) > 0
        best = x
        key = k
        first = false
      end
    end
    best
  end

  def __few_by(n, most)
    n = __int(n)
    raise ArgumentError, "negative size (#{n})" if n < 0
    return [] if n == 0

    keys = []
    items = []
    __each_one { |x| keys << yield(x); items << x }
    items.__few(n, most, keys)
  end

  def minmax_by
    return __to_enum(:minmax_by) { __size_or_nil } unless block_given?

    pairs = []
    __each_one { |x| pairs << [yield(x), x] }
    pairs.minmax { |a, b| a.__at(0) <=> b.__at(0) }.map { |pair| pair&.__at(1) }
  end

  def group_by
    return __to_enum(:group_by) { __size_or_nil } unless block_given?

    out = {}
    __each_one do |x|
      key = yield(x)
      (list = out.__find(key, nil)) ? list << x : out[key] = [x]
    end
    out
  end

  def partition
    return __to_enum(:partition) { __size_or_nil } unless block_given?

    yes = []
    no = []
    __each_one { |x| (yield(x) ? yes : no) << x }
    [yes, no]
  end

  def tally(into = (none = true))
    unless none
      into = __to_hash(into)
      into.__check
    end
    out = none ? {} : into
    if (list = __array) then list.__tally_into(out)
    else __each_one { |x| out.__tally(x) }
    end
    out
  end

  def to_h(*args)
    out = {}
    if !block_given? then __pass_each(*args) { |x| out.__add_pair(x); out }
    else each(*args) { |*x| out.__add_pair(yield(*x)); out }
    end
    out
  end

  def uniq
    seen = {}
    if !block_given? then __each_one { |x| seen.__first(x, x) }
    else each { |*x| seen.__first(yield(*x), Enumerable.__one(x)); nil }
    end
    seen.values
  end

  def zip(*others)
    # The arrays among the arguments are taken as they are, up to the first that is none; then each is walked.
    lists = others
    i = 0
    while i < lists.__size
      list = __try_array(lists.__at(i))
      break unless list

      lists.__set(i, list)
      i += 1
    end
    if i < lists.__size
      i = 0
      while i < lists.__size
        other = lists.__at(i)
        raise TypeError, "wrong argument type #{other.class} (must respond to :each)" unless __responds?(other, :each)

        lists.__set(i, other.to_enum(:each))
        i += 1
      end
      walks = true
    end
    out = block_given? ? nil : []
    i = 0
    __each_one do |x|
      row = [x]
      k = 0
      while k < lists.__size
        list = lists.__at(k)
        if !walks then row << list.__at(i)
        elsif list.nil? then row << nil
        else
          row << begin
            list.next
          rescue StopIteration
            lists[k] = nil
          end
        end
        k += 1
      end
      i += 1
      if out then out << row
      else yield Enumerable.__one(row)
      end
    end
    out
  end

  def each_slice(n)
    n = __int(n)
    raise ArgumentError, "invalid slice size" if n <= 0

    unless block_given?
      return __to_enum(:each_slice, n) { (s = __size_or_nil) && (Float === s && s.infinite? ? s : (s + n - 1).div(n)) }
    end

    # C asks for the size to make room, whatever it then does with it.
    __size_or_nil
    if (list = __array)
      i = 0
      while i < list.__size
        yield list[i, n]
        i += n
      end
      return self
    end
    part = []
    __pass_each do |x|
      part << x
      if part.__size == n
        full = part
        part = []
        yield full
      end
    end
    yield part unless part.empty?
    self
  end

  def each_cons(n)
    n = __int(n)
    raise ArgumentError, "invalid size" if n <= 0
    return __to_enum(:each_cons, n) { (s = __size_or_nil) && [s - n + 1, 0].max } unless block_given?

    size = __size_or_nil
    return self if Integer === size && size >= 0 && size < 4611686018427387904 && n > size

    if (list = __array)
      i = 0
      while i + n <= list.__size
        yield list[i, n]
        i += 1
      end
      return self
    end
    part = []
    __pass_each do |x|
      part.shift if part.__size == n
      part << x
      yield part.dup if part.__size == n
    end
    self
  end

  def cycle(n = (none = true; nil))
    unless block_given?
      return __to_enum(:cycle, *(none ? [] : [n])) do
        times = n.nil? ? nil : __int(n)
        s = __size_or_nil
        s.nil? || s == 0 ? s : times.nil? ? Float::INFINITY : times <= 0 ? 0 : s * times
      end
    end

    unless n.nil?
      n = __int(n)
      return nil if n <= 0
    end
    seen = []
    several = []
    __each_one { |x| seen << x; several << Enumerable.__packed?(x); yield x }
    return nil if seen.empty?

    while n.nil? || (n -= 1) > 0
      i = 0
      while i < seen.__size
        x = seen.__at(i)
        yield several.__at(i) ? Enumerable.__one(x) : x
        i += 1
      end
    end
    nil
  end

  def chunk_while(&block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    __slice_when { |a, b| !block.call(a, b) }
  end

  def slice_when(&block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    from = self
    Enumerator.__new do |out|
      part = nil
      last = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        if part.nil? then part = [x]
        elsif block.call(last, x)
          out << part
          part = [x]
        else part << x
        end
        last = x
      end
      out << part if part
    end
  end

  def slice_before(pattern = (none = true), &block)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1)" if none && !block
    raise ArgumentError, "wrong number of arguments (given 1, expected 0)" if !none && block

    from = self
    Enumerator.__new do |out|
      part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        first = none ? block.call(x) : pattern.__send__(:===, x)
        if part && first
          out << part
          part = [x]
        else (part ||= []) << x
        end
      end
      out << part if part
    end
  end

  def slice_after(pattern = (none = true), &block)
    raise ArgumentError, "wrong number of arguments (given 0, expected 1)" if none && !block
    raise ArgumentError, "both pattern and block are given" if !none && block

    from = self
    Enumerator.__new do |out|
      part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        (part ||= []) << x
        if none ? block.call(x) : pattern.__send__(:===, x)
          out << part
          part = nil
        end
      end
      out << part if part
    end
  end

  def chunk(&block)
    return __to_enum(:chunk) { __size_or_nil } unless block

    from = self
    Enumerator.__new do |out|
      key = part = nil
      from.each do |*x|
        x = Enumerable.__one(x)
        k = block.call(x)
        case k
        when nil, :_separator
          out << [key, part] if part
          part = nil
        when :_alone
          out << [key, part] if part
          out << [:_alone, [x]]
          part = nil
        else
          raise RuntimeError, "symbols beginning with an underscore are reserved" if Symbol === k && k.start_with?("_")

          if part && key == k then part << x
          else
            out << [key, part] if part
            key = k
            part = [x]
          end
        end
      end
      out << [key, part] if part
    end
  end

  def compact
    out = []
    __each_one { |x| out << x unless nil.equal?(x) }
    out
  end

  def grep(pattern, &) = __grep(pattern, true, &)
  def grep_v(pattern, &) = __grep(pattern, false, &)

  def __grep(pattern, want)
    out = []
    if block_given?
      __each_one do |x|
        several = Enumerable.__packed?(x)
        out << yield(several ? Enumerable.__one(x) : x) if (pattern.__send__(:===, x) ? true : false) == want
      end
    elsif Regexp === pattern && pattern.method(:===).owner == Regexp
      # Without a block `$~` stays as it was.
      __each_one do |x|
        text = Symbol === x ? x : __try_string(x)
        out << x if (text.nil? ? false : pattern.match?(text)) == want
      end
    else __each_one { |x| out << x if (pattern.__send__(:===, x) ? true : false) == want }
    end
    out
  end

  def lazy = Enumerator::Lazy.__over(self, :each, [], {}, -> { __size_or_nil })
end
