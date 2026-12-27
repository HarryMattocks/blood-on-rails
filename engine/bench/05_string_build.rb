# 2M string interpolation + upcase + include? — matches long.rb
def run_str(n)
  c = 0
  n.times { |i| c += 1 if "a#{i}b".upcase.include?("B") }
  c
end

runs = (ENV["BENCH_RUNS"] || 2).to_i
run_str(2_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_str(2_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
