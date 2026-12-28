# What CRuby's own tests of the core classes ask for and ruby/spec does not.

# Objects only the engine makes.
[Encoding, Thread::Backtrace::Location, TracePoint, Enumerator::ArithmeticSequence].each do |c|
  c.allocate
rescue TypeError, NoMethodError => e
  puts "#{e.class}: #{e.message[/\A[^#]*/]}"
end

# A hash that meets itself through a program's own `hash` goes to the outermost one.
Pair = Struct.new(:a, :b)
x = Pair.new(1)
x.b = [x]
p x.hash == x.hash
class Loop
  attr_accessor :to
  def hash = [to].hash.tap { $asked = true }
end
one, two = Loop.new, Loop.new
one.to = two
two.to = one
p one.hash == one.hash, $asked

# A program's own `each` is what `to_a` goes by.
class Range
  alias old_each each
  def each(&block) = old_each { |i| block.call(i * 2) }
end
p (1..3).to_a
class Range
  alias each old_each
end

# Ids and the objects they belong to.
o = Object.new
p ObjectSpace._id2ref(o.object_id).equal?(o)
begin
  ObjectSpace._id2ref(2**40)
rescue RangeError => e
  puts e.message.sub(/0x\h+|\d+/, "N")
end

# What the last collection was.
GC.start
p GC.latest_gc_info.values_at(:major_by, :gc_by)
major = GC.stat(:major_gc_count)
GC.start(full_mark: false)
p GC.latest_gc_info(:major_by), GC.stat(:major_gc_count) - major
p GC.stat.keys == GC.stat({}).keys, (GC.stat(:nothing) rescue $!.message)

# A killed thread leaves popen without waiting for the program, and forgets what else was raised in it.
started = false
t = Thread.new { IO.popen(["sleep", "5"]) { started = true; sleep } }
Thread.pass until started && t.stop?
from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
t.kill
t.join
p Process.clock_gettime(Process::CLOCK_MONOTONIC) - from < 3
t = Thread.new do
  Thread.handle_interrupt(StandardError => :never) { Thread.stop }
end
Thread.pass until t.stop?
t.raise("late")
t.kill
p t.join.value

# Short text many times over.
s = "ab" * 100_001
p s.size, s[-3..], "x" * 0, ("é" * 5000).size

# A division long enough to go in steps.
n = 7**300_001
d = -(3**250_001)
q, r = n.divmod(d)
p q * d + r == n, r <= 0 && r > d, q.hash == (n / d).hash, (-n).remainder(d).negative?, (n * d) / d == n, (n * d - 1).divmod(d)[1] == -1

# Long numbers as text.
p (10**40_000 - 1).to_s == "9" * 40_000, (-(7**60_000)).to_s.to_i == -(7**60_000), (1 << 200_000).to_s(16) == "1#{"0" * 50_000}", (36**20_000).to_s(36).size
$VERBOSE = true
$stderr = $stdout
p (2**5000).to_f, 1.0 + 2**5000, -(2**5000) * 1.0
