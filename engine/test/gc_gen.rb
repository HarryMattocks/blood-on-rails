# Regression tests for generational (minor) GC roots and write barriers:
# 1. Symbol#to_proc cache (`sym_procs`) must survive minor GC without slot reuse corruption.
# 2. Nested `once` regexes capturing outer locals must keep their full env chain.
# 3. Keyword argument binding must root the new Env if GC runs during binding.

GC.start

# Populate Symbol#to_proc cache with fresh young procs after major GC.
syms = [:to_s, :upcase, :downcase, :length, :size, :strip, :reverse, :inspect, :to_i, :bytesize]
out1 = []
syms.each do |s|
  out1 << [" Abc "].map(&s)
end
p out1

# Trigger minor GCs so any unmarked sym_procs slots get freed, then allocate real blocks
# with outer-scope captures (OP_GETLOC1) to reuse any freed K_PROC slots.
outer_add = 1000
3.times do
  arr = []
  30_000.times { |i| arr << "s#{i}" }
  arr = nil
  500.times do |j|
    local_k = outer_add + j
    [1, 2].map { |x| x + local_k }
  end
end

# Re-invoke every cached Symbol#to_proc; must still invoke the symbol method, not a hijacked block.
out2 = []
syms.each do |s|
  out2 << [" Abc "].map(&s)
end
p out2
p(out1 == out2)

# Test `once` inside a nested block referencing an outer local across minor GC.
def make_once_runner(tag)
  p1 = proc do
    re = /#{tag}/o
    [re.source, tag]
  end
  p1
end
r = make_once_runner("hello")
GC.start
30_000.times { Object.new }
p r.call
p r.call

# Test keyword binding with extra objects allocated across minor GC.
def kw_target(a, x: 1, y: 2, **rest)
  [a, x, y, rest]
end
kw_res = []
500.times do |i|
  h = { x: i, y: i + 1, z: "v#{i}" }
  kw_res << kw_target(i, **h)
end
p kw_res.last

# Test FK_IV_SET write barrier: old object storing young values via instance_variable_set across minor GC.
class IvBox; end
box = IvBox.new
box.instance_variable_set(:@v, "init")
GC.start # promote box to old generation
box.instance_variable_set(:@v, "young_" + "value")
box.instance_variable_set(:@w, ["nested_" + "elem"])
30_000.times { "tmp_" + "junk" }
p [box.instance_variable_get(:@v), box.instance_variable_get(:@w)]

# Test Hash#__set_val write barrier (used by transform_values!): old hash receiving young values across minor GC.
old_h = { a: "one", b: "two", c: "three" }
GC.start # promote old_h to old generation
old_h.transform_values! { |v| v + "_x" }
3.times { 30_000.times { "junk_" + "str" } }
p old_h

# Test finalizers: objects with finalizers survive minor collections and finalize on major GC.
fin_fired = false
def make_finalized(&cb)
  o = Object.new
  ObjectSpace.define_finalizer(o, cb)
  nil
end
make_finalized { fin_fired = true }
1_000.times { "alloc_" + "minor" }
p fin_fired
GC.start
p fin_fired

# Test structural write barriers across StringIO, StringScanner, Array, Struct, and outer Env slots.
require "stringio"
require "strscan"
old_sio = StringIO.new("init")
old_sc = StringScanner.new("init")
old_arr = ["a", "b", "c"]
SBox = Struct.new(:x, :y)
old_st = SBox.new("i", "j")
outer_var = "init"
outer_set = proc { |v| outer_var = v }
outer_get = proc { outer_var }
GC.start # promote all containers to old generation

old_sio.string = "young_" + "sio"
old_sc.string = "young_" + "scan_123"
old_sc.scan(Regexp.new("young_" + "scan"))
old_arr << ("young_" + "push")
old_arr[1] = "young_" + "idx"
old_arr.unshift("young_" + "unsh")
old_st.x = "young_" + "struct"
outer_set.call("young_" + "env")
3.times { 30_000.times { "junk_" + "gc" } }
p [old_sio.read, old_sc.matched, old_arr, old_st.x, outer_get.call]

# Test current strand body/pass root marking across minor GCs in threads using Method#to_proc.
class Worker
  def run(tag)
    1_500.times { "thr_" + tag }
    tag
  end
end
w = Worker.new
thrs = 4.times.map { |i| Thread.new("t#{i}", &w.method(:run)) }
p thrs.map(&:value)

# Test major-GC collection of unreachable classes, singleton classes, and dynamic symbols.
live_cls = Class.new { def hi; :live_ok; end }
live_obj = Object.new
def live_obj.tag; "singleton_ok"; end
live_sym = ("keep_sym_" + "live").to_sym

200.times do |i|
  c = Class.new { define_method(:m) { i } }
  c.new.m
  o = Object.new
  o.define_singleton_method(:s) { i }
  o.s
  ("mortal_sym_#{i}_" + "tmp").to_sym
end
GC.start
p [live_cls.new.hi, live_obj.tag, live_sym, Symbol.all_symbols.include?(live_sym)]

