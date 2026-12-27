# Conversions that change the list while it is being changed.

def t = (yield rescue [$!.class, $!.message]).then { |x| p x }
a = [1, 2]; seen = []
a.send(:initialize, 3) { |i| seen << a.dup; i }; p a, seen
class N; def initialize(&b) = @b = b; def to_int = @b.call; end
b = [1, 2, 3]; t { b.pop(N.new { b.freeze; 1 }) }; p b
b = [1, 2, 3]; t { b.shift(N.new { b.freeze; 1 }) }; p b
c = [1, 2, 3]; t { c.permutation(N.new { c.pop; 2 }).to_a }
c = [1, 2, 3]; r = []; t { c.permutation(N.new { c.pop; 2 }) { |x| r << x }; r }
c = [1, 2, 3]; r = []; t { c.repeated_permutation(N.new { c.pop; 2 }) { |x| r << x }; r }
c = [1, 2, 3]; r = []; t { c.combination(N.new { c.pop; 2 }) { |x| r << x }; r }
c = [1, 2, 3]; r = []; t { c.repeated_combination(N.new { c.pop; 2 }) { |x| r << x }; r }
m = 2**63 - 1
t { [1, 2, 3][0..m] }; t { [1, 2, 3][1..m] }; t { [1, 2, 3][0..m + 1] }; t { [1, 2, 3][m..m] }; t { [1, 2, 3].fill(0, 1..m) if false }
t { x = [1, 2, 3]; x[1..m] = 9; x }; t { x = [1, 2, 3]; x.slice!(1..m) }; t { [1, 2, 3].values_at(1..4) }; t { [1, 2, 3][-m - 1..1] }; t { [1, 2, 3][-m - 2..1] }
p Data.define.new.frozen?, Enumerator::Product.new.to_a, Enumerator.product.size
o = [3, 1, 2]; t { o.min(2) { |x, y| o.clear; x <=> y } }
t { (1..5).min(2) { |x, y| nil } }
t { (m - 2).step(m + 5, 3).first(2) }; t { (m - 2).step(m, 3).first(4) }; t { (-m).step(-m - 5, -3).first(4) }
class Bag; include Enumerable; def initialize(*x) = @x = x; def each(&) = @x.each(&); end
k = nil
t { Bag.new(*1..40).min(2) { |x, y| callcc rescue 0; x <=> y } }
h = [1, N.new { 1 }]; def (h[1]).hash = 5
p h.hash == [1, h[1]].hash
