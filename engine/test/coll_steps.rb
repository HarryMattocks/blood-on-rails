# Range#step, % and the ends they refuse.
def p(*list) = puts(list.map { |x| x.inspect.gsub(/0x\h+/, "0x") })

def t = yield rescue "#{$!.class}: #{$!.message}"
o = Object.new; oo = Object.new; def oo.to_f = 2.0
f = Class.new(Numeric) { def to_f = 3.0; def <=>(o) = -1; def coerce(o) = [o, 1.0] }.new
p t { ("A".."G").step(2.0) { } }, t { ("A"..).step(2.0) { } }, t { (nil..1.0).step(2) { } }, t { (:a..:b).step(1.0) { } }, t { (o..).step(1.5) { } }, t { (oo..).step(1.5) { break } }, t { (Time.now..).step(1.5) { break 1 } }
p t { (1.0..).step(f) { |x| break x } }, t { (1..2.5).step(1) { |x| p x } }, t { (1..2r).step(1) { |x| p x } }, t { (1r..2).step(0.5) { |x| p x } }
p t { (1..nil).step("a") { } }, t { (1..3).step(nil) { } }
class Q; attr_reader :v; def initialize(v) = @v = v; def <=>(o) = ($n << v; v <=> o.v); def succ = Q.new(v + 1); def inspect = "Q#{v}"; end
$n = []; r = (Q.new(1)..Q.new(3)); p $n; r.each { }; p $n; p r === Q.new(2), $n
p t { Q.new(1)..3 }, t { (o..1) }, t { (o..o) }, t { ("a"..1) }, t { (1.."a") }, t { (1..nil) }, t { (nil.."a") }, t { (Object..String) }
p [["a", "b"], 3].join { }, t { [1, [2, [3]]].join("-") }
$, = "+"; p [1, 2].join, [1, [2, 3]].join; puts [1].inspect; $, = nil
p t { [1, [2, 3.0]].sum }, t { [3.0, 1].sum }, [1, 2].each_entry.to_a
w = ObjectSpace::WeakMap.new; b = BasicObject.new; w[b] = 1; w[1] = b; p w.size
p (1..2).to_s.encoding, (1..2).inspect.encoding, ("a".."é").to_s.encoding
class R2 < Range; end; p R2.new(1, 2).inspect, R2.new(nil, nil, true).inspect, ("é".."ü").to_s, (:a..:c).inspect, (nil..2).to_s
