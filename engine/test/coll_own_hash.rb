# When objects with their own hash and eql? are asked, and how often.
def p(*list) = puts(list.map { |x| x.inspect.gsub(/0x\h+/, "0x") })

def t = (yield rescue [$!.class, $!.message]).then { |x| p x }
class M; attr_reader :n; def initialize(h, e) = (@h, @e = h, e; @n = []); def hash = (@n << :hash; @h); def eql?(o) = (@n << :eql; @e); end
x, y = M.new(0, true), M.new(0, true); p [x, y].uniq.size, x.n, y.n
x, y = Object.new, Object.new; $l = []
[x, y].each_with_index { |o, i| o.define_singleton_method(:hash) { $l << [i, :hash]; 0 }; o.define_singleton_method(:eql?) { |q| $l << [i, :eql]; true } }
p [x, y].uniq.size, ([x] - [y]).size, ([x] | [y]).size, ([x] & [y]).size, $l
class T; def inspect = 5; def to_s = "abc"; end
p [T.new], { a: T.new }
class T2; def inspect = 5; def to_s = raise("boom"); end
t { [T2.new].inspect }
h = { "a" => 1, "b" => 2 }; r = []; h.each_pair { |k,| r << k }; p r; r = []; h.each { |k,| r << k }; p r; p h.map { |k,| k }, h.select { |k,| k }, h.any? { |k,| r << k; false }
k = [1]; h = { k => 1 }; k << 2; p h.key?(k); h.rehash; p h.key?(k)
a, b = [1], [2]; h = { a => 1, b => 2 }; b[0] = 1; h.rehash; p h, h.size
class F; def respond_to_missing?(n, p) = ($l << [n, p]; false); end
$l = []; [F.new].flatten; p $l
class F3; def respond_to_missing?(n, p) = (true); def method_missing(n, *) = ($l << n; nil); end
$l = []; [F3.new].flatten.size; p $l
class F4; def respond_to?(n, p = false) = ($l << [n, p]; true); end; $l = []; t { [F4.new].flatten.size }; p $l
class F5; def method_missing(n, *) = ($l << n; super); end; $l = []; t { [F5.new].flatten.size }; p $l
a = (1..20).to_a; a.shift(5); a.pop(3); p a.sort { |p, q| q <=> p }.size
b = [1, 2, 3]; p b.sort_by! { |x| b << x + 10 if b.size < 8; -x }, b
c = [[:a, 1]]; i = 0; t { c.to_h { |x| c << [:b, 2] if (i += 1) < 3; x } }
t { [1, 2, 3][(3..1).step(1)] }; t { [1, 2, 3, 4, 5, 6][(-1..0) % -1] }; t { [0, 1, 2, 3, 4, 5].[]((-1..) % -1) }; t { [0, 1, 2, 3, 4, 5][(..0) % -1] }; t { [0, 1, 2, 3, 4, 5][(..1) % -1] }
t { [0, 1, 2, 3, 4, 5][(..-2) % -2] }; t { [0, 1][(5..) % 1] }; t { [0, 1][(-5..) % 2] }; t { [0, 1][(3..) % -1] }; t { [0, 1][(2..) % 1] }
class C; include Comparable; def <=>(o) = :x; end; t { C.new == C.new }; t { C.new < C.new }
class A2; def to_ary = 1; def ==(o) = :yes; end; p [1] == A2.new
t { Enumerator::ArithmeticSequence.allocate }; t { Enumerator::ArithmeticSequence.new }
e = Enumerator.new { |y| $r = y.yield(1); }; e.each { nil }; p $r; p Enumerator.new { |y| y.yield }.to_a, Enumerator.new { |y| y.yield 1, 2 }.to_a, Enumerator.new { |y| y << 1 << 2 }.next
p ((1..10) % 2), (1..10).step(2), (1.0..2.0).step(0.5).to_a, ((1..10) % 3).to_a
t { nil.foo }; t { [1, 2].each_slice(2).with_index(1).to_a }; t { [4, 5].each_with_index.to_a }
t { Enumerator.new(Object.new) { } }; t { Object.new.to_enum.each { } }; t { Enumerator::Product.new(1..2).send(:initialize_copy, 5) }
