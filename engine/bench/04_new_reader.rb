# 5M Class#new with initialize and attr_reader — matches long.rb
class P
  attr_reader :x
  def initialize(x) = @x = x
end

def run_new(n)
  s = 0
  n.times { s += P.new(1).x }
  s
end

runs = (ENV["BENCH_RUNS"] || 2).to_i
run_new(2_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_new(5_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
