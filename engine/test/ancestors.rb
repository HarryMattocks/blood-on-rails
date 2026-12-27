# Where modules go among the ancestors, which of them super goes on from when one is there twice, and whose self it takes.
def labelled(name, &) = Module.new(&).tap { |m| m.define_singleton_method(:inspect) { name } }
m0 = labelled("m0") { def x = [:m0, *super] }
m1 = labelled("m1") { def x = [:m1, *super]; prepend m0 }
m3 = labelled("m3") { include m1; prepend m1 }
p m3.ancestors
p labelled("m3") { prepend m1; include m1 }.ancestors
p labelled("m3") { include m1; include m1 }.ancestors

base = Class.new { def x = [:base] }
sub = Class.new(base) { def x = [:sub, *super] }
m = labelled("m") { def x = [:m, *super] }
sub.include m
sub.prepend m
sub.prepend m
p sub.new.x
p sub.new.method(:x).super_method.super_method.call
sub.prepend m1
p sub.new.x
late = labelled("late") { def x = [:late, *super] }
m.include late
p sub.new.x, sub.ancestors.first(8).map(&:inspect).grep(/\A[ml]/)
m0.prepend labelled("later") { def x = [:later, *super] }
p sub.new.x

# A module that the superclass has too.
over = Module.new { def y = super << :over }
a = Class.new { def y = [:a] }
b = Class.new(a) { include over }
c = Class.new(b) { include over }
p c.new.y, c.ancestors.count(over)
a2 = Class.new { def y = [:a] }
b2 = Class.new(a2)
c2 = Class.new(b2) { include over }
b2.include over
p c2.new.y, c2.ancestors.count(over)

begin; m.include(m); rescue ArgumentError => e; p e.message; end
begin; m.prepend(m); rescue ArgumentError => e; p e.message; end
p Class.new { prepend m; def own = 1 }.instance_methods(false)

class Below; def foo = :below; end
class Above < Below
  def foo(other) = other.instance_eval { super() }
end
begin; Above.new.foo("text"); rescue TypeError => e; p e.message; end
p Above.new.foo(Above.new) rescue p $!
