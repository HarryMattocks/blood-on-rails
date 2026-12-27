# 3M hash insert/update and miss lookup — matches long.rb
def run_hash(n)
  h = {}
  n.times { |i| h[i % 1000] = i; h[:a] }
  h.size + h[999]
end

runs = (ENV["BENCH_RUNS"] || 2).to_i
run_hash(2_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_hash(3_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
