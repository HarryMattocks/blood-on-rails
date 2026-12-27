# 30M Integer#times with a block — matches long.rb
def run_times(n)
  x = 0
  n.times { |i| x += i }
  x
end

runs = (ENV["BENCH_RUNS"] || 2).to_i
run_times(2_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_times(30_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
