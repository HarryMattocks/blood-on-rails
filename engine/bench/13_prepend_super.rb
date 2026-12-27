# Module#prepend with multi-layer super chains
module Layer1
  def compute(x)
    super(x + 1) + 1
  end
end

module Layer2
  def compute(x)
    super(x * 2) + 2
  end
end

module Layer3
  def compute(x)
    super + 3
  end
end

class Core
  prepend Layer1
  prepend Layer2
  prepend Layer3

  def compute(x)
    x + 10
  end
end

def run_prepend(obj, n)
  sum = 0
  i = 0
  while i < n
    sum += obj.compute(i & 255)
    i += 1
  end
  sum
end

obj = Core.new
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_prepend(obj, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_prepend(obj, 1_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
