# Enumerators walked by hand: next, peek, feed, rewind, size.

# Enumerators driven from outside: next, peek, rewind, feed, size, and what stops them.
def t = (yield rescue "#{$!.class}: #{$!.message}").then { |x| p x }
e = [1, 2, 3].each
p e.next, e.peek, e.next, e.next
t { e.next }; t { e.peek }
begin; e.next; rescue StopIteration => x; p x.result, x.class; end
e.rewind; p e.next, e.size
e = Enumerator.new(3) { |y| r = y.yield(1); p [:got, r]; y << 2 << 3; y.yield 4, 5; y.yield; y.yield nil; y.yield [6]; :done }
p e.next; e.feed(:fed); p e.next, e.next, e.next, e.next_values, e.next_values, e.next_values
begin; e.next; rescue StopIteration => x; p x.result; end
p e.size, e.rewind.equal?(e), e.peek_values, e.next_values
t { e.feed(1); e.feed(2) }
o = Object.new
def o.each = (yield 1; raise "inside")
e = o.to_enum; p e.next; t { e.next }; t { e.next }
def o.each(*a, **k) = (yield a, k; yield 2; :end)
e = o.to_enum(:each, 1, z: 2); p e.next, e.next; t { e.next }; p e.inspect[/:each.*/]
e = o.enum_for(:each) { 42 }; p e.size
p o.to_enum(:each, 5).with_index(3).to_a, o.to_enum.with_object([]).to_a
a = [1, 2, 3].each; b = %w[a b c].each; r = []; loop { r << [a.next, b.next] }; p r
p (loop { a.next })
e = [1, 2, 3].map; p e.with_index { |x, i| x * i }, e.with_index(1).to_a, e.each_with_index.to_a, [5, 6].each.with_index(1).map { |x, i| [x, i] }
p [4, 5].each_with_index.next, { a: 1 }.each.next, { a: 1 }.each_with_index.next, "ab".each_char.next
g = (1..3).each_entry; p g.next, g.dup.next rescue p $!.class, $!.message
e = [1, 2].each; e.next; t { e.dup }; t { e.clone }; p [1, 2].each.dup.next
z = Enumerator.produce(1) { |x| raise StopIteration if x > 3; x + 1 }; p z.to_a, z.size, z.next, z.next, z.lazy.map { |x| x * 2 }.first(2)
p Enumerator.produce([0, 1]) { |a, b| [b, a + b] }.take(5).map(&:first)
c = [1, 2].each + [3] + (4..5); p c.to_a, c.size, c.inspect, c.lazy.map { |x| x + 1 }.to_a; t { c.next }
p Enumerator::Chain.new([1], [2]).with_index.to_a, Enumerator::Product.new([1, 2], [3, 4]).to_a, Enumerator.product([1, 2], 3..4).size
l = (1..Float::INFINITY).lazy
p l.map { |x| x * 2 }.select { |x| x % 3 == 0 }.reject(&:odd?).first(3), l.take(3).to_a, l.take_while { |x| x < 4 }.to_a, l.drop(2).first, l.zip("a".."z").first(2), l.flat_map { |x| [x, -x] }.first(4)
p l.uniq { |x| x % 3 }.first(3), l.chunk_while { |x, y| y % 4 != 0 }.first(2), l.slice_when { |x, y| y % 3 == 0 }.first(2), l.with_index.map { |x, i| x * i }.first(3), l.compact.first(1), l.filter_map { |x| x * 2 if x.even? }.first(2), l.tally_by(&:odd?) rescue p $!.class
p l.map { |x| x }.size, l.select(&:even?).size, l.eager.class, (1..3).lazy.eager.map { |x| x }, (1..4).lazy.map { |x| x + 1 }.inspect, (1..4).lazy.take(2).drop(1).inspect
n = l.map { |x| x * 3 }; p n.next, n.next, n.peek
# Leaving a loop over an enumerator runs its ensure, and enumerators inside enumerators keep their places.
e = Enumerator.new { |y| begin; y << 1; y << 2; ensure; p :closed; end }
e.each { |x| break }; p e.first, e.take(1)
outer = Enumerator.new { |y| i = [10, 20].each; loop { y << i.next }; y << :end }
p outer.next, outer.next, outer.next; t { outer.next }
p [1, 2, 3].each_slice(2).size, [1, 2, 3].each_cons(2).size, [3, 1].cycle.size, [3, 1].cycle(2).size, [].cycle.size, 5.times.size, (1..10).step(3).size, [1, 2, 3].combination(2).size, loop.size
