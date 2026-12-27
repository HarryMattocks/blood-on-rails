# Array#map and Array#select with blocks — matches long.rb
def run_map_select(a, n)
  last = nil
  n.times { last = a.map { |v| v * 2 }.select(&:even?) }
  last.length + last[-1]
end

a = (1..1000).to_a
runs = (ENV["BENCH_RUNS"] || 2).to_i
run_map_select(a, 20)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_map_select(a, 10_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
