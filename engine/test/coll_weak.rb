# Weak maps, finalizers, object ids and ObjectSpace.

def t = yield rescue "#{$!.class}: #{$!.message.gsub(/0x\h+/, "0x")}"
def gc = (GC.start; x = 1; x)
def x(s) = s.gsub(/0x\h+/, "0x")
p nil.object_id, true.object_id, false.object_id, 1.0.object_id, 0.0.object_id, 5.object_id, (2**61).object_id
a = Object.new; b = Object.new
p b.object_id - a.object_id, a.object_id == a.object_id, a.object_id == a.dup.object_id, :a.object_id == :a.object_id, "a".object_id == "a".object_id
p ObjectSpace._id2ref(a.object_id).equal?(a), [nil, true, false, 1.0, 0.0, 7, -7, 2**61, :a].map { |v| ObjectSpace._id2ref(v.object_id) }
p t { ObjectSpace._id2ref(3**50) }, t { ObjectSpace._id2ref(100000000) }, t { ObjectSpace._id2ref("a") }
class K; end
def fill(n) = n.times { ObjectSpace.define_finalizer(K.new, proc { |i| $gone << i.class }) }
$gone = []; fill(50); gc; gc
p $gone.size > 40, $gone.uniq
m = ObjectSpace::WeakMap.new
def fillmap(m) = 100.times { |i| m[Object.new] = "v#{i}" }
fillmap(m); k = Object.new; m[k] = (v = "kept"); m[1] = 2; gc; gc
p m.size < 20, m[k], m[1], m.key?(k), m.key?(Object.new), m.delete(1), m.delete(1), m.delete(9) { |z| [z] }
w = ObjectSpace::WeakMap.new
p x(w.inspect); w[:a] = 1; w[$s = "s"] = nil; w[1.5] = ($z = "z"); p x(w.inspect)
p w.keys, w.values, w.size, w.each { }.equal?(w), t { w.each }, w.map { |k, v| [k, v] }, t { ObjectSpace::WeakMap.new.each.class }, w.to_a, w.include?("s"), w.member?(:a)
p w.dup.size, w.clone.size; w.freeze; w[2] = 3; p w.size
s1 = "k"; s2 = "k"; w = ObjectSpace::WeakMap.new; w[s1] = 1; p w[s1], w[s2]
q = ObjectSpace::WeakKeyMap.new
key = "key"; q[key] = 5; p q["key"], q.getkey("key").equal?(key), key.frozen?, q.key?("key"), q.key?("no"), q.getkey("no"), x(q.inspect)
q[$k = "key"] = 6; p q["key"], q.getkey("key").equal?(key), q.delete("key"), q.delete("key"), q.delete("key") { |z| z * 2 }, q.clear.equal?(q)
[1, 1.5, :a, nil, true, 2**80].each { |z| p t { q[z] = 1 } }
def fillkeys(q) = 100.times { |i| q["k#{i}"] = i }
fillkeys(q); gc; gc; p q.inspect[/size=(\d+)/, 1].to_i < 20
p t { q.each { } }, ObjectSpace::WeakMap.ancestors.take(2), ObjectSpace::WeakKeyMap.ancestors.take(2)
o = Object.new; pr = proc { |i| }
p ObjectSpace.define_finalizer(o, pr) == [0, pr], ObjectSpace.define_finalizer(o, pr).frozen?, ObjectSpace.undefine_finalizer(o).equal?(o)
[1, :a, nil, 1.5, 2**80, "x".freeze].each { |z| p t { ObjectSpace.define_finalizer(z) { } }, t { ObjectSpace.undefine_finalizer(z) } }
p t { ObjectSpace.define_finalizer(+"", 3) }, t { ObjectSpace.define_finalizer(+"") }
class A; end; class B < A; end; class C < B; end
p ObjectSpace.each_object(A.singleton_class).to_a.sort_by(&:name), ObjectSpace.each_object(Class).include?(C), ObjectSpace.each_object(K).class
a1 = [A.new, B.new]; p ObjectSpace.each_object(A).to_a.size, ObjectSpace.each_object(A) { }, ObjectSpace.each_object(B.new.singleton_class).size
p ObjectSpace.each_object(Class).size, ObjectSpace.each_object(Class).inspect, t { ObjectSpace.each_object(3) { } }, ObjectSpace.each_object(Module).include?(Kernel)
c = ObjectSpace.count_objects; p c[:TOTAL].class, c[:FREE] < c[:TOTAL], c[:T_STRING] > 0, t { ObjectSpace.count_objects(3) }, ObjectSpace.count_objects({z: 9})[:z]
p ObjectSpace.garbage_collect, t { ObjectSpace.garbage_collect(foo: 1) }, t { "a".send(:initialize_copy, 1) }, t { Object.new.send(:initialize_copy, 1) }, t { Object.new.freeze.send(:initialize_copy, Object.new) }
ObjectSpace.define_finalizer(o, proc { |i| puts "at the end #{i == $id}" }); $id = o.object_id
ObjectSpace.define_finalizer("last", proc { |i| raise "oops" })
at_exit { puts "exit" }
a = "b"; p (a..."c").to_s, a, (a.."c").inspect, a, (1..).inspect, (..1).inspect, (nil..nil).inspect, (1..).to_s, [1].each.inspect.encoding, ("é".."z").to_s.encoding, (1..2).to_s.encoding
