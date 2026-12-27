# Calling define_method closure-backed methods
class Calc
  def initialize(base)
    @base = base
  end

  [[:add_one, 1], [:add_five, 5], [:add_ten, 10]].each do |name, delta|
    define_method(name) { |x| @base + x + delta }
  end
end

def run_dm(c, n)
  sum = 0
  i = 0
  while i < n
    sum += c.add_one(i) + c.add_five(i) + c.add_ten(i)
    i += 1
  end
  sum
end

c = Calc.new(7)
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_dm(c, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_dm(c, 1_000_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
