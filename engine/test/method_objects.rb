# Method objects, copies, procs and scopes: what CRuby's own tests of the language found.
p proc { |x = 1| }.arity, proc { |(x, y), z = 0| }.arity, proc { |x = 0, k: 1| }.arity, proc { |x, y = 0, *z, w, **o| }.arity, lambda { |x, k:| }.arity, lambda { |k: 1| }.arity

a = Class.new { private def foo(arg = nil) = 1 }
b = Class.new(a) { public :foo }
unbound = b.instance_method(:foo)
a.remove_method(:foo)
p unbound.parameters, unbound.bind_call(b.new), b.instance_methods(false)
begin; b.instance_method(:foo); rescue NameError => e; p e.name; end

o = Object.new
def o.foo = :foo
m = o.method(:foo)
def m.bar = :bar
p m.clone.bar, m.dup.respond_to?(:bar), o.method(:foo) == m
b = binding
class << b; attr_accessor :seen; end
b.seen = 1
p b.clone.seen, b.dup.respond_to?(:seen)
begin; Class.new { define_method(:foo, &Object.instance_method(:to_s)) }; rescue TypeError => e; p e.message; end
class Attrs
  attr_reader :one
  attr_accessor :two
end
p Attrs.instance_method(:one).source_location[1], Attrs.instance_method(:two=).source_location[1]
def functions
  Module.new do
    module_function
    define_method(:foo) { :foo }
  end
end
p functions.foo, functions.private_method_defined?(:foo)

def gone = -> { -> { proc { return :a } }.call.call }.call
begin; p gone; rescue LocalJumpError => e; p e.message; end
def once = -> { proc { return :b }.call; :c }.call
p once

def give(arg, kw)
  yield arg
  yield arg, **kw
  yield arg, kw
end
got = []
give([1, 2, 3], {}) { |x, y = 0| got << [x, y] }
p got

flip = proc { |n| true if (n == 3)..(n == 5) }
ready = Queue.new
t = Thread.new { flip[3]; ready.pop; (4..6).select { |i| flip[i] } }
Thread.pass until t.stop?
p (4..6).select { |i| flip[i] }
ready << 1
p t.value

class Holder
  include Enumerable
  def each(&b) = @b = b
  def outer = inner.merge(outer: $1)
  def inner
    @b.call("foo")
    { inner: $1 }
  end
end
h = Holder.new
seen = nil
h.grep(/(f..)/) { seen = $1 }
p h.outer, seen, $1

class Array
  undef initialize_copy
  def initialize_copy(*) = nil
end
p [1, 2].clone, [1, 2].dup
p "same".clone
o = Object.new
o.singleton_class.singleton_class.define_method(:deep) { :deep }
p o.clone.singleton_class.deep, 1.then { nil.clone(freeze: false) rescue $!.message }
frozen = Object.new.freeze
begin; frozen.singleton_class.const_set(:A, 1); rescue FrozenError => e; p e.receiver.equal?(frozen.singleton_class); end
begin; Module.send(:define_method, 1, 2, 3); rescue ArgumentError => e; p e.message; end
