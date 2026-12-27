# Recursive fib(34) — matches long.rb
def fib(n) = n < 2 ? n : fib(n - 1) + fib(n - 2)

runs = (ENV["BENCH_RUNS"] || 2).to_i
fib(20)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = fib(34)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
