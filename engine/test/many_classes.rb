# Operators are looked up again only when a class they are looked up in changes, whatever else is made or changed meanwhile.
def ops = [1 + 2, 3 < 4, [1, 2].size, "a" == "b", { a: 1 }[:a], nil.nil?, [3, 1].max]
p ops
100.times { |i| Class.new { define_method(:+) { |o| i } }; Module.new { def size = 9 } }
p ops
later = Module.new
class Array; end
Array.include(later)
p ops
later.define_method(:size) { 7 }
p ops
$more = 10
Array.prepend(Module.new { def size = super + $more })
p ops
$more = 0
p ops
sub = Class.new(Array) { def size = -1 }
p sub.new([1]).size, ops
module Comparable
  def extra = 1
end
class Integer
  alias old_plus +
  def +(other) = old_plus(other).old_plus(100)
end
p ops
class Integer
  alias + old_plus
end
p ops
class NilClass
  def nil? = :no
end
p ops
class NilClass
  remove_method :nil?
end
p ops
class String
  private def ==(other) = true
end
p((ops rescue $!.class))
class String
  remove_method :==
end
p ops

# A call with keywords whose receiver changes.
class A; def f(a: 1, b: 2) = [:a, a, b]; end
class B; def f(b: 3, a: 4) = [:b, a, b]; end
class C; def f(x = 5, b:, **o) = [:c, x, b, o]; end
all = [A.new, B.new, C.new, A.new]
2.times { p(all.map { |o| o.f(b: 1) }) }
p(all.first(2).map { |o| o.f })

# Constants that load on first use go with their module, and their places are used again.
300.times { |i| Module.new.autoload(:Foo, "none#{i}") }
GC.start
300.times { |i| Module.new.autoload(:Foo, "other#{i}") }
keep = Module.new
keep.autoload(:Bar, "/no/such/file")
GC.start
p keep.autoload?(:Bar), keep.constants
begin
  keep::Bar
rescue LoadError => e
  p e.message
end

# Refinements stay for as long as code runs under them.
made = 30.times.map do |i|
  c = Class.new { def foo = :plain }
  m = Module.new { refine(c) { class_eval "def foo = [#{i}, super()]" } }
  Class.new do
    using m
    define_method(:go) { c.new.foo }
  end
end
GC.start
50.times { Module.new { refine(Class.new) { def x = 1 } } }
GC.start
p made.map { |k| k.new.go }.uniq.size, made.last.new.go

# Scopes that blocks were given for a moment, and those that something still runs in.
kept = 20.times.map { |i| Object.new.instance_eval { @i = i; [self, proc { def self.mine = @i * 2; Comparable }, binding] } }
3.times { 2000.times { Object.new.instance_exec(1) { |x| x } }; Class.new.class_eval { def z = 1 }; GC.start }
kept.each { |_, code| code.call }
p kept.map { |me, _| me.mine }.sum, kept[3][2].eval("@i"), kept.map { |_, code| code.call }.uniq
fibers = 5.times.map { |i| Fiber.new { Object.new.instance_exec(i) { |x| Fiber.yield x; self.class } } }
p fibers.map(&:resume)
3.times { 1000.times { Class.new.class_exec { } }; GC.start }
p fibers.map(&:resume)

# Tracing aimed at one method, and then at all.
def aimed = 1
def other = 2
seen = []
tp = TracePoint.new(:call) { |t| seen << t.method_id }
3.times { tp.enable(target: method(:aimed)) { aimed; other } }
all = TracePoint.new(:call) { |t| seen << [t.method_id] }
tp.enable(target: method(:aimed)) { all.enable { aimed; other }; aimed; other }
aimed
p seen
