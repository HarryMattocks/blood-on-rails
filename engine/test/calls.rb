def a(x, y = x + 1, *r, z, k: 1, m:, **o, &b) = [x, y, r, z, k, m, o, b&.call]
p a(1, 2, m: 3)
p a(1, 2, 3, 4, 5, m: 3, k: 9, q: 1) { :blk }
begin
  a(1, 2)
rescue ArgumentError => e
  puts e.message
end
def b(a, b) = a
[[1], [1, 2, 3], [1, 2, 3, 4]].each do |args|
  b(*args)
rescue ArgumentError => e
  puts e.message
else
  puts "fine"
ensure
  puts "done"
end
def c(a:, b: 2) = [a, b]
begin; c(a: 1, z: 2, w: 3); rescue ArgumentError => e; puts e.message; end
begin; c; rescue ArgumentError => e; puts e.message; end
h = { a: 5 }
p c(**h), c(**h, b: 6)
def kw(*a, **k) = [a, k]
p kw(1, h), kw(1, **h), kw(h), kw({ "a" => 1 }), kw("a" => 1)
def opt(h = {}) = h
p opt(a: 1), opt
pr = proc { |x, (y, z), *w| [x, y, z, w] }
p pr.call(1, [2, 3], 4, 5), pr.call([1, [2, 3]]), pr.call(1), pr.(1, 2)
l = ->(x, y = 2) { [x, y] }
p l[1], l.call(1, 3), l.arity, pr.arity, l.lambda?
begin; l.call; rescue ArgumentError => e; puts e.message; end
def y2 = yield(1, 2)
y2 { |a| p a }
y2 { |a, b, c| p [a, b, c] }
y2 { |*a| p a }
def early
  [1, 2, 3].each { |x| return x * 10 if x == 2 }
  :never
end
p early
r = [1, 2, 3].each { |x| break x + 100 if x == 2 }
p r
p([1, 2, 3].map { |x| next 0 if x == 2; x })
def ens
  yield
ensure
  puts "ensure"
end
p(ens { 5 })
def ens2
  return 1
ensure
  puts "e2"
end
p ens2
n = 0
begin
  n += 1
  raise "x" if n < 3
  puts "ok after #{n}"
rescue
  retry
end
i = 0
while true
  i += 1
  next if i == 2
  break if i > 3
  puts i
end
a, (b, *c), d = 1, [2, 3, 4], 5
p a, b, c, d
*x, y = 1, 2, 3
p x, y
x, y = y, x
p x, y
class Foo
  attr_accessor :v
  def initialize(v) = @v = v
  def method_missing(name, *args)
    name.to_s.end_with?("!") ? [name, args] : super
  end
  def respond_to_missing?(n, p = false) = n.to_s.end_with?("!") || super
  def ==(o) = o.is_a?(Foo) && v == o.v
  protected def prot = 1
  private def priv = 2
  def call_prot(o) = o.prot
end
class Bar < Foo
  def initialize(v, w) = (super(v); @w = w)
  def v = super + @w
end
b = Bar.new(1, 2)
p b.v, b.zap!(1), b.respond_to?(:zip!), b.respond_to?(:zip)
begin; b.zip; rescue NoMethodError => e; puts e.message.sub(/0x\h+/, "") rescue puts e.message; end
begin; b.priv; rescue NoMethodError => e; puts e.message; end
begin; b.prot; rescue NoMethodError => e; puts e.message; end
p b.call_prot(b), Foo.new(3) == Foo.new(3), Foo.new(3) != Foo.new(4)
begin; nil.foo; rescue => e; puts e.message; end
begin; zork; rescue NameError => e; puts e.message, e.class; end
begin; Zork; rescue NameError => e; puts e.message; end
module M; def hi = "M" + super; end
class Base; def hi = "base"; end
class D < Base; include M; def hi = "D" + super; end
module Pre; def hi = "P" + super; end
D.prepend(Pre)
p D.new.hi, D.ancestors.first(4)
o = Object.new
def o.x = 5
p o.x, o.singleton_methods
class << o; def z = 6; end
p o.z
p defined?(foo), defined?(p), defined?(String), defined?(@a), defined?(x), defined?(yield)
case 5 when 1..3 then p 1 when Integer then p :int end
case [1, [2, 3]]
in [a, [b, *]] then p [a, b] end
case { name: "x", age: 3 }
in { name: String => nm, age: Integer => ag } if ag > 2 then p nm, ag end
p (begin; Integer("zz"); rescue => e; e.message; end)
catch(:done) { 10.times { |i| throw :done if i == 3; print i } }
puts
$g = 1
p $g
p __method__.inspect
def mm = __method__
p mm
p [1, 2, 3].frozen?, "a".frozen?, :a.frozen?
begin; "a".freeze << "b"; rescue => e; puts e.message, e.class; end
alias zed mm
p zed
puts <<~T
  heredoc #{1 + 1}
    indented
T
p 7 / 2, -7 / 2, -7 % 3, 2**100, 10.fdiv(4), 1e20, 1.0e-5, 100.0, 1.23456789012345e15, 1e16
p 1 <=> 2, 5 & 3, 1 << 70, 2**64 >> 3, -1 >> 5, 0.1 + 0.2
