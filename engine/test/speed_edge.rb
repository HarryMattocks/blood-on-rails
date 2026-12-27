# Edge cases for interpreter fast paths, caches, lazy Env, kwargs, and invalidations.

# 1. Integer overflow promotion to BigInt on all arithmetic/superinstruction fast paths.
big = (1 << 62) - 1
p big + 1, big.succ, (-big - 1) - 1, (1 << 40) * (1 << 40), (1 << 40) << 30
x = big
x += 1
p x, x.class
y = big
z = 2
y += z
p y

# 2. Polymorphic call site (5 classes) + trivial method redefinition.
class P1; def initialize(v) = @v = v; def val = @v; end
class P2; def initialize(v) = @v = v; def val = @v + 1; end
class P3; def initialize(v) = @v = v; def val = @v + 2; end
class P4; def initialize(v) = @v = v; def val = @v + 3; end
class P5; def initialize(v) = @v = v; def val = @v + 4; end
objs = [P1.new(10), P2.new(10), P3.new(10), P4.new(10), P5.new(10)]
p objs.map { |o| o.val }
class P1; def val = @v + 100; end
p objs.map { |o| o.val }

# 3. attr_reader / attr_writer cache + redefinition + frozen error.
class Box
  attr_accessor :a, :b
  def initialize(a, b) = (@a = a; @b = b)
end
bx = Box.new(1, 2)
p bx.a, bx.b
bx.a = 9
p bx.a
class Box; alias a b; end
p bx.a
bx.freeze
begin; bx.a = 3; rescue FrozenError => e; p e.class; end

# 4. Keyword calls: in-order, out-of-order, defaults (literal + computed), missing, unknown, private FCALL.
def kw_fn(x, a:, b: 10, c: x * 2) = [x, a, b, c]
p kw_fn(3, a: 1, b: 2, c: 4)
p kw_fn(3, c: 9, a: 5)
p kw_fn(3, a: 7)
begin; kw_fn(3, b: 1); rescue ArgumentError => e; p e.message; end
begin; kw_fn(3, a: 1, z: 2); rescue ArgumentError => e; p e.message; end

# 5. Constant cache invalidation: const_set, remove_const, private_constant, include.
module CM
  X = 1
  def self.read_x = X
end
p CM.read_x, CM::X
CM.send(:remove_const, :X)
CM.const_set(:X, 2)
p CM.read_x, CM::X
module CM2; Y = 42; end
module CM; include CM2; def self.read_y = Y; end
p CM.read_y, CM::Y
CM.private_constant :X
begin; CM::X; rescue NameError => e; p e.class; end
p CM.read_x

# 6. Hash literal fast lookup with default_proc & compare_by_identity.
hd = Hash.new { |h, k| k << "!"; k }
p hd["abc"]
h_id = {}.compare_by_identity
k1 = +"lit"
h_id[k1] = 99
p h_id["lit"], h_id[k1]

# 7. Lazy Env materialization: binding, eval, local_variables, $~, flip-flop, rescue, catch/throw.
def env_test(a, b)
  c = a + b
  "abc123" =~ /(\d+)/
  m = $1
  lv = local_variables.sort
  ev = eval("a + b + c")
  [m, lv, ev]
end
p env_test(4, 5)

def catch_test(tag)
  catch(tag) do
    throw(tag, :ok)
    :nope
  end
end
p catch_test(:go)

# 8. Refinements override fast-path BOPs inside using scope only.
module RefAdd
  refine Integer do
    def +(other) = super * 10
  end
end
def plain_add(a, b) = a + b
module UsesRef
  using RefAdd
  def self.ref_add(a, b) = a + b
end
p plain_add(2, 3), UsesRef.ref_add(2, 3), plain_add(2, 3)

# 9. Core operator redefinition & prepend invalidates BOPs.
module PrependLen
  def length = super + 1000
end
a = [1, 2, 3]
p a.length
Array.prepend(PrependLen)
p a.length
