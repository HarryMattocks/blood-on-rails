# Blocks and lambdas under an `each` that yields several values, and conversions of what is given.
def t = (yield rescue "#{$!.class}: #{$!.message}")
class Duck; def initialize(a, b) = (@a, @b = a, b); def begin = @a; def end = @b; def exclude_end? = false; end
d = Duck.new(1, 2)
p t { [1, 2, 3][d] }, t { [1, 2, 3].slice!(d) }, t { [1, 2, 3].values_at(d) }, t { [1, 2, 3].fill(0, d) }, t { a = [1, 2, 3]; a[d] = 9; a }, t { [1, 2, 3].first(d) }, t { 1.clamp(d) }
s = (..10).step(2); p t { s.each { } }, t { s.first(1) }, t { s.first }, t { s.to_a }, t { s.last }, t { s.size }, t { s.take(1) }
p t { (1..10.0).step(1).first(3) }, t { (1..Float::INFINITY).step(1r).first(3) }, t { 1.step(by: 2.0).first(2) }, t { (1..).step(1i).take(3) }, t { (1..).step(1i).first(3) }, t { 1.step(by: -1, to: -3.0).first(9) }, t { (1.0..2).step(0.5).first(9) }, t { 1.step(3, 0.5).first(1.9) }, t { 1.step(3).first(-1) }, t { 1.step(3).first(0) }, t { (3..1).step(1).first }, t { 1.step(3, -1).first }, t { (1..2r).step(1).first(2) }
h = {}; h[h] = :foo; h.rehash; p h[h], h.hash == {}.hash, h.hash == h.hash
h2 = {}; h2[h2] = :foo; p h.hash == h2.hash, [h].hash == [h2].hash
require "set"
s1 = Set["a"]; s1.add(s1).reset; s2 = Set["a", Set["a", s1]]; p s1 == s2, s1.hash == s2.hash, [s1].hash == [[s1]].hash
p t { Set[].merge(a: 1) }, t { {}.fetch("g" * 100) }, t { {}.fetch("g" * 60) }, t { {}.fetch("g" * 62) }, t { {}.fetch("g" * 64) }
class SubH < Hash; end
[Hash, SubH].each { |c| [5, 20].each { |n| a = c[]; (1..n).each { |k| a[k] = k }; p t { a.update({ 1 => 2 }) { |*| a.rehash; 1 }; 0 }, t { a.update({ 1 => 2 }) { |*| a[:new] = 1; 5 }; [a[1], a[:new]] }, t { a.merge!({ 1 => 2 }) { |*| a.delete(1); 5 }; a[1] } } }
k = Class.new { def self.to_s = "Kls"; def self.inspect = "Ins" }
p t { 1.0 < k.new }, t { a = [1, k.new]; a.max }, t { [k.new, 1].sort }, t { "a".clamp(k.new, 1) }, t { 3.clamp(k.new, 1) }, t { a = [3, k]; a.max }, t { [1, nil].max }, t { [1, 1.5, "x"].minmax }, t { (1..k.new) }
o = Object.new; def o.to_ary = [1, 2]
def y1(o) = yield(o)
p y1(o) { |a, b| [a, b] }, proc { |a, b| [a, b] }.call(o), proc { |a, *b| [a, b] }.call(o), proc { |a, | a }.call(o), y1(o) { |(a, b), c| [a, b, c] }, [[o, 1]].map { |(a, b), c| [a, b, c] }, [o].each_with_index.map { |(a, b), c| [a, b, c] }, y1(o) { |a| a.equal?(o) }
bad = Object.new; def bad.to_ary = 3; p t { y1(bad) { |a, b| 1 } }.sub(/0x\h+/, ""); nl = Object.new; def nl.to_ary = nil; p y1(nl) { |a, b| [a.equal?(nl), b] }
p Struct.new(:a).instance_method(:a=).parameters, Class.new { attr_writer :q }.instance_method(:q=).parameters
E2 = Class.new { include Enumerable; def each = (yield 1, 2; yield 3, 4; yield 5; self) }
E1 = Class.new { include Enumerable; def each = (yield 1, 2; yield 3, 4; self) }
E3 = Class.new { include Enumerable; def each = (yield [1, 2]; self) }
l2 = ->(a, b) { [a, b]; true }; l1 = ->(a) { a.inspect }; l3 = ->(a, b, c) { [a, b, c].inspect }; lo = ->(a, b = 7) { [a, b].inspect }; lr = ->(*a) { a.inspect }
%i[map flat_map find find_index find_all select filter filter_map reject partition group_by min_by max_by minmax_by sort_by each_entry count all? any? none? one? take_while drop_while sum uniq to_h each_with_index reverse_each cycle tally_by chunk_while slice_when each_slice each_cons zip chunk to_set inject each_with_object grep grep_v].each do |m|
  a = { cycle: [1], each_slice: [2], each_cons: [2], each_with_object: [9], grep: [Array], grep_v: [Array] }[m] || []
  [E1, E3, E2].each { |c| [l2, l1, l3, lo, lr].each_with_index { |l, i| next unless c.method_defined?(m); r = t { v = c.new.send(m, *a, &l); Enumerator === v ? v.to_a : v }; puts "#{m} #{c} #{i} #{r.inspect.gsub(/0x\h+/, "")[0, 90]}" } }
end
