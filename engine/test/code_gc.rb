# Dynamic code reclamation: eval, module_eval, InstructionSequence, Binding, TracePoint, and backtraces across GC.
ENV["BOR_CODE_GC"] = "1"

# 1. Unique eval definitions survive while reachable and are replaced cleanly.
last = nil
60.times do |i|
  last = eval("a = #{i}; b = a + 1; def __code_gc_f; #{i}; end; __code_gc_f + b")
  GC.start if (i + 1) % 15 == 0
end
GC.start; GC.start
p [:eval_last, last, __code_gc_f]

# 2. Closure returned from unique eval keeps its code unit alive across multiple major GCs.
procs = (1..5).map { |i| eval("x = #{i * 10}; ->(y) { x + y }") }
40.times { |i| eval("v = #{i}; v + 1") }
GC.start; GC.start; GC.start
p [:closures, procs.map { |pr| pr.call(1) }]

# 3. Module eval with nested modules and constants.
vals = []
30.times do |i|
  m = Module.new
  vals << m.module_eval("module A; module B; X = #{i}; end; end; A::B::X")
  GC.start if (i + 1) % 10 == 0
end
GC.start; GC.start
p [:mod_eval, vals.first, vals.last, vals.size]

# 4. InstructionSequence compiled & binary round-trip kept alive by object, reclaimed after drop.
kept_iseq = RubyVM::InstructionSequence.compile("100 + 23", "kept.rb", "kept.rb", 1)
bin = kept_iseq.to_binary
loaded_iseq = RubyVM::InstructionSequence.load_from_binary(bin)
20.times do |i|
  RubyVM::InstructionSequence.compile("x = #{i}; x * 2", "tmp_#{i}.rb")
  GC.start if (i + 1) % 7 == 0
end
GC.start; GC.start
p [:iseq_eval, kept_iseq.eval, loaded_iseq.eval, kept_iseq.path]

# 5. Exception backtrace_locations from reclaimed eval remain readable while Exception is alive.
err = nil
begin
  eval("def __boom; raise 'kaboom'; end; __boom", binding, "boom_eval.rb", 42)
rescue => e
  err = e
end
20.times { |i| eval("def __boom; #{i}; end; __boom") }
GC.start; GC.start; GC.start
loc = err.backtrace_locations.first
p [:bt, err.message, loc.path, loc.lineno, loc.label]

# 6. Binding#local_variable_set in a loop + GC.
b = binding
20.times do |i|
  b.local_variable_set(:"__dyn_var_#{i}", i * 3)
  GC.start if (i + 1) % 7 == 0
end
GC.start; GC.start
p [:binding_vars, b.local_variable_get(:__dyn_var_0), b.local_variable_get(:__dyn_var_19)]

# 7. TracePoint over dynamic eval across GC.
calls = 0
tp = TracePoint.new(:call) { |t| calls += 1 if t.method_id == :__tp_f }
tp.enable do
  10.times do |i|
    eval("def __tp_f; #{i}; end; __tp_f")
    GC.start if (i + 1) % 3 == 0
  end
end
GC.start; GC.start
p [:tp_calls, calls]

# 8. Hash#each / Enumerable#all? with method block (regression check for block_two).
def __cy_z(a, b) = 1
def __cy_y(a) = a
h = { 1 => 2 }
h.each(&method(:__cy_y))
(h.all?(&method(:__cy_z)) rescue nil)
seen = nil
h.all?(&method(:__cy_y).tap { |m| seen = m })
got = []
h.all? { |x| got << x; true }
p [:hash_all, got]

# 9. Accessor source_location, const_source_location, Binding#source_location, and inline block across GC.
holder_cls = Class.new
eval("holder_cls.attr_reader :__gc_attr; holder_cls::GC_CONST = 7", binding, "holder_eval.rb", 101)
saved_binding = eval("x_bind = 9; binding", binding, "bind_eval.rb", 202)
20.times { |i| eval("tmp = #{i}") }
GC.start; GC.start
p [:holder_locs, holder_cls.instance_method(:__gc_attr).source_location, holder_cls.const_source_location(:GC_CONST), saved_binding.source_location]

def __yield_after_gc
  GC.start; GC.start
  yield 7
end
p [:inline_blk, eval("__yield_after_gc { |n| n * 6 }")]
