# Changing a list while walking it, lists inside themselves, frozen ones, subclasses, default procs.

# Collections that change while they are walked, that hold themselves, and that are frozen; subclasses and default procs.
def t = (yield rescue "#{$!.class}: #{$!.message}").then { |x| p x }
h = { a: 1, b: 2 }
t { h.each { h[:c] = 3 } }; t { h.each { h[:a] = 9 }; h }; t { h.each { |k, _| h.delete(k) }; h }
h = { a: 1 }; t { h.each { h.rehash } }; h[:z] = 1; p h
t { h.each_key { h.default = 5 }; h[:q] }; t { h.transform_values! { |v| h[:new] = 1; v } }
h = (1..20).to_h { |i| [i, i] }; r = []; h.each { |k, _| h.delete(k + 1); r << k }; p r, h.size
h = { 1 => 2 }; t { h.each { |k, v| h.clear }; h }; t { h.select! { raise "x" } }; h[5] = 6; p h
a = [1, 2, 3, 4]; r = []; a.each { |x| r << x; a.shift if x == 1 }; p r, a
a = [1, 2, 3]; r = []; a.each { |x| r << x; a << x if a.size < 6 }; p r
a = [1, 2, 3, 4]; t { a.reject! { |x| raise "stop" if x == 3; x == 1 } }; p a
a = [5, 3, 1]; t { a.sort! { |x, y| a.clear; x <=> y } }; p a
a = [1]; a << a; h = { a: 1 }; h[:h] = h; p a, h, a == a, a.hash == a.hash, a.flatten(1).size; t { a.flatten }; t { a.join }; t { a <=> a }
b = [1]; b << b; t { a == b }; p [a, h].inspect
c = {}.compare_by_identity; c["a".dup] = 1; c["a".dup] = 2; p c, c.size, c["a"], c.dup.compare_by_identity?, c.select { true }.compare_by_identity?, c.to_h.compare_by_identity?, c.invert.compare_by_identity?, c == { "a" => 1 }
f = [1, 2].freeze; fh = { a: [1] }.freeze
[-> { f << 1 }, -> { f.push }, -> { f.concat }, -> { f.clear }, -> { f.sort! }, -> { f.map!(&:to_s) }, -> { f.delete(9) }, -> { f.unshift }, -> { f.uniq! }, -> { f.compact! }, -> { f[0] = 1 }, -> { f.fill(1) }, -> { f.pop }, -> { f.insert(1) }, -> { f.replace(f) },
 -> { fh[:a] = 1 }, -> { fh.delete(:zz) }, -> { fh.clear }, -> { fh.merge!({}) }, -> { fh.default = 1 }, -> { fh.compact! }, -> { fh.reject! { false } }, -> { fh.compare_by_identity }, -> { fh.shift }, -> { fh.rehash }, -> { fh.store(1, 2) }].each { |l| t(&l) }
class A < Array; end; class H < Hash; end
x = A[3, 1, [2]]
p x.class, x.map { 1 }.class, x.dup.class, (x + [1]).class, x[0, 2].class, x.flatten.class, x.uniq.class, x.to_a.class, x.sort_by(&:to_s).class, x.reverse.class, x.first(1).class, (x * 2).class, x.rotate.class, x.select { true }.class, x.compact.class, A.new(2) { |i| i }, A[1] == [1], [1].eql?(A[1])
y = H[a: 1]; p y.class, y.select { true }.class, y.merge({}).class, y.dup.class, y.to_h.class, y.reject { false }.class, y.invert.class, y.transform_values(&:to_s).class, y.compact.class, y.except(:a).class, y.slice(:a).class, y == { a: 1 }
d = Hash.new { |hh, k| hh[k] = k * 2 }; p d[2], d, d.fetch(2), d.dig(5), d.key?(9), d.values_at(1, 2), d.to_a, d.default, d.default(3), d.dup[7], d.default_proc.class, d.default_proc.arity
t { d.fetch(:none) }; t { Hash.new(1) { } }; t { Hash.new(1, 2) }; t { d.default_proc = 1 }; t { d.default_proc = ->(q) { } }; t { d.default_proc = nil; d[1000] }
t { { a: 1 }.fetch("b") }; t { [1].fetch(4) }; t { [1].fetch(-3) }; p [1].fetch(4, :d), [1].fetch(4) { |i| i * 2 }
s = "key"; k = { s => 1 }; s << "x"; p k, k.keys[0].frozen?, s
p({ 1 => :a, 1.0 => :b, 1r => :c }.size, { nil => 1 }[nil], { [1, [2]] => 1 }[[1, [2]]], { 0.0 => 1 }[-0.0], { Float::NAN => 1 }.key?(Float::NAN), { "é" => 1 }["é".b], { "a" => 1 }["a".b], { 2**70 => 1 }[2**70])
p({ b: 1, a: 2 }.min_by { |_, v| v }, { b: 1, a: 2 }.sort, { b: 1, a: 2 }.sum { |_, v| v }, { b: 1, a: 2 }.sort_by { |q, _| q }.to_h, { b: 1 }.any? { |q, v| v == 1 }, { b: 1 }.find { |q, v| v == 1 }, { a: nil }.compact, { a: { b: [5] } }.dig(:a, :b, 0), { a: 1 }.filter_map { |q, v| q }, { a: 1, b: 2 }.partition { |q, v| v > 1 }, { a: 1 }.each_with_object([]) { |(q, v), m| m << q << v }, { a: 1 }.reduce([]) { |m, (q, v)| m << v })
p({ a: 1 }.merge({ a: 2, b: 3 }, { a: 5 }) { |q, o, n| [q, o, n] }, { a: 1 } <= { a: 1, b: 2 }, { a: 1 } > {}, { a: 1 }.assoc(:a), { a: 1 }.rassoc(1), { a: 1 }.flat_map { |q, v| [q, v] }, { a: 1 }.zip([1]), { a: 1, b: 1 }.group_by { |_, v| v }, { a: 2 }.to_h { |q, v| [v, q] }, { a: 1 }.transform_keys({ a: :c }), { a: 1, b: 2 }.transform_keys({ a: :c }, &:to_s))
big = (1..5000).to_h { |i| ["k#{i}", i] }; 5000.times { |i| big.delete("k#{i}") if i.odd? }; p big.size, big["k4998"], big.first, big.shift, big.keys.last, big.sum { |_, v| v }
m = (1..300).map { |i| i * 7 % 101 }; p m.uniq.size, (m | [1000]).size, (m & [5, 6]).size, (m - [5, 6]).size, m.sort.first(3), m.sort_by { |i| -i }.first(2), m.tally.values.uniq.sort, m.max(2), m.min(2), m.minmax, m.sum, m.each_slice(7).map(&:sum).size, m.include?(100), m.index(100), m.group_by(&:odd?).keys, m.partition { |i| i > 50 }.map(&:size), m.bsearch { |i| i >= 0 }, m.sort.bsearch { |i| i >= 50 }
