# GC: the shape of what it tells, its settings and its errors. The numbers are the engine's own.
def t = yield rescue "#{$!.class}: #{$!.message}"
def shape(x) = Hash === x ? x.to_h { |k, v| [k, shape(v)] } : Integer === x ? Integer : x

p shape(GC.stat), shape(GC.stat_heap), GC::INTERNAL_CONSTANTS, GC::OPTS, GC.latest_compact_info
p GC.latest_gc_info.keys, GC.latest_gc_info(:state), GC.stat(:count) == GC.count, GC.stat_heap(3, :slot_size)
p t { GC.stat(:foo) }, t { GC.stat(1) }, GC.stat({ a: 1 }).size, GC.stat({ count: nil }).size
p t { GC.stat_heap(9) }, t { GC.stat_heap(0, :foo) }, t { GC.stat_heap(nil, :slot_size) }, t { GC.stat_heap(0, 3) }, t { GC.stat_heap("a") }, GC.stat_heap(0, {}).size
p t { GC.latest_gc_info(:x) }, t { GC.latest_gc_info(3) }, t { GC.start(foo: 1) }, t { GC.start(1) }, GC.start(full_mark: true, immediate_sweep: true)

def made(n)
  before = GC.stat(:total_allocated_objects)
  n.times { Object.new }
  GC.stat(:total_allocated_objects) - before
end
p made(1000).between?(1000, 1020)

def runs
  before = GC.count
  yield
  GC.count - before
end
def busy = 400_000.times { Object.new }
p runs { GC.start; nil }, runs { busy } > 0
p GC.disable, GC.disable, runs { busy }, GC.enable, GC.enable
p GC.stress, (GC.stress = 1), GC.stress, (GC.stress = false)
p GC.auto_compact, (GC.auto_compact = 1), GC.auto_compact, (GC.auto_compact = false), GC.compact.keys, GC.verify_internal_consistency
p GC.measure_total_time, GC.total_time > 0, (GC.measure_total_time = nil), GC.measure_total_time
spent = GC.total_time
GC.start
p GC.total_time == spent, (GC.measure_total_time = true)

P = GC::Profiler
p P.enabled?, P.raw_data, P.total_time, P.result, P.enable, P.enabled?
GC.start
p P.raw_data.size, P.raw_data[0].keys, P.raw_data[0][:GC_FLAGS], P.total_time.class, P.result.lines.size, P.result.lines[1]
p P.clear, P.result, P.disable, P.raw_data, P.singleton_methods.sort
p GC.singleton_methods.sort, GC.constants.sort, GC.instance_methods
include GC
p garbage_collect, ObjectSpace.garbage_collect
