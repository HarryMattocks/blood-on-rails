# instance_variable_get / instance_variable_set
class Record
  def initialize
    @a = 1
    @b = 2
    @c = 3
    @d = 4
  end
end

def run_ivars(rec, n)
  sum = 0
  i = 0
  while i < n
    rec.instance_variable_set(:@a, i)
    rec.instance_variable_set(:@b, i + 1)
    sum += rec.instance_variable_get(:@a) + rec.instance_variable_get(:@b) +
           rec.instance_variable_get(:@c) + rec.instance_variable_get(:@d)
    i += 1
  end
  sum
end

rec = Record.new
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_ivars(rec, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_ivars(rec, 1_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
