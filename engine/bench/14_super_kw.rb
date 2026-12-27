# super with keyword arguments (explicit and implicit zsuper)
class BaseSvc
  def call(x, a:, b: 2)
    x + a * 3 + b
  end
end

class MidSvc < BaseSvc
  def call(x, a:, b: 2)
    super(x + 1, a: a, b: b + 1)
  end
end

class LeafSvc < MidSvc
  def call(x, a:, b: 2)
    super + 1
  end
end

def run_super_kw(svc, n)
  sum = 0
  i = 0
  while i < n
    sum += svc.call(i, a: i & 15, b: 4)
    i += 1
  end
  sum
end

svc = LeafSvc.new
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_super_kw(svc, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_super_kw(svc, 500_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
