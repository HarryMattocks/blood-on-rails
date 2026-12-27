# Comparable (<, <=, >, >=, between?, clamp)
class Score
  include Comparable
  attr_reader :v
  def initialize(v) = @v = v
  def <=>(other) = @v <=> other.v
end

def run_cmp(items, lo, hi, n)
  acc = 0
  len = items.length
  i = 0
  while i < n
    a = items[i % len]
    b = items[(i + 1) % len]
    acc += 1 if a < b
    acc += 2 if a >= lo
    acc += 4 if a.between?(lo, hi)
    acc += a.clamp(lo, hi).v
    i += 1
  end
  acc
end

items = (0...100).map { |i| Score.new(i) }
lo = Score.new(20)
hi = Score.new(80)
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_cmp(items, lo, hi, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_cmp(items, lo, hi, 300_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
