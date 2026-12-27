# Hash#each_with_object
def run_hash_ewo(h, n)
  last = nil
  n.times do
    last = h.each_with_object({}) do |(k, v), out|
      out[k] = v * 2 if v.even?
    end
  end
  last.size
end

h = {}
100.times { |i| h[:"k#{i}"] = i }
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_hash_ewo(h, 50)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_hash_ewo(h, 20_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
