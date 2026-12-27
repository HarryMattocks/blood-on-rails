# Struct and Data: every error text, defaults, keywords, patterns, names inside themselves.
def p(*list) = puts(list.map { |x| x.inspect.gsub(/0x\h+/, "0x") })

S = Struct.new(:a, :b) do
  def sum = a + b
end
x = S.new(1, 2)
p x, x.sum, x.to_a, x == S.new(1, 2), x.eql?(S.new(1.0, 2)), x == S.new(1.0, 2), x.hash == S.new(1, 2).hash
x.a = 5; p x[:a], x["b"], x[0], x[-1], x.each.to_a, x.each_pair.to_a, x.members, S.members
%i[c].each { |k| begin; x[k]; rescue => e; p e.class, e.message, e.name; end }
begin; x[5]; rescue => e; p e.class, e.message; end
begin; x[-3]; rescue => e; p e.class, e.message; end
begin; S.new(1, 2, 3); rescue => e; p e.class, e.message; end
K = Struct.new(:a, :b, keyword_init: true)
p K.new(a: 1), K, K.inspect, K.keyword_init?, S.keyword_init?
begin; K.new(1); rescue => e; p e.class, e.message; end
begin; K.new(c: 1, d: 2); rescue => e; p e.class, e.message; end
p S.new(a: 1), S.new({ a: 1 }), S.new(a: 1, b: 2)
class P3 < Struct.new(:x, :y, :z); def initialize(x, y = 9) = super(x, y, 0); end
p P3.new(1), P3.new(1).dup, P3.new(1).freeze.frozen?
begin; P3.new(1).freeze.x = 2; rescue => e; p e.class, e.message; end
x.a = x; p x, x == x, x.hash == x.hash
D = Data.define(:w, :h) do
  def area = w * h
end
d = D.new(2, 3); p d, d.area, D.new(w: 1, h: 2), d.with(h: 9), d.to_h, d.frozen?, d.hash == D.new(2, 3).hash
[-> { D.new(1) }, -> { D.new(1, 2, 3) }, -> { D.new(w: 1) }, -> { D.new(w: 1, h: 2, z: 3) }, -> { d.instance_variable_set(:@a, 1) }, -> { D.define }, -> { Data.new }, -> { d.with(1) },
 -> { Struct.new(:a, :a) }, -> { Struct.new("a") }, -> { Struct.new(1) }, -> { Struct.new(:a=) }, -> { Struct.allocate }].each { |l| begin; p l.call; rescue Exception => e; p e.class, e.message; end }
D2 = Data.define(:amount, :unit) { def initialize(amount:, unit: "m") = super(amount: Float(amount), unit:) }
p D2.new(3), D2.new("4", "k"), D2.new(amount: 1)
case d; in { w:, h: } then p [w, h]; end
case S.new(1, 2); in [a, b] then p [a, b]; end
p Struct.new("Foo", :a).new(1), Struct::Foo, x.to_h.keys, S.new(1, 2).to_h { |k, v| [k.to_s, v * 2] }
p S.new([1, [2, 3]]).dig(:a, 1, 0), S.new(3, 4).values_at(0, 1, 0..1), S.new(3, 4).select(&:odd?), S.new(1, 2).sum
p Set[1, 2, 3] | [4], Set[1, 2] == Set[2, 1], Set[[1], [1]], [1, 1, 2].to_set, Set[3, 1].sort, Set[1, 2].subset?(Set[1, 2, 3]), Set[1, Set[2]].flatten, Set[1, 2].hash == Set[2, 1].hash
p S.singleton_methods.sort, S.instance_methods(false).sort, Set[1] <=> Set[1, 2], Set[1, 2, 3, 4].divide(&:odd?), Set[1, 2].inspect, { Set[1] => 1 }[Set[1]]

One = Struct.new(:a)
p((One.new(1).dig(:zz) rescue $!), (One.new(1).dig(4) rescue $!), (One.new(1).dig(:zz, 1) rescue $!), (One.new(1).dig("a") rescue $!))
