# method_missing dynamic dispatch (proxy / attribute hash pattern)
class Bag
  def initialize(data)
    @data = data
  end

  def method_missing(name, *args)
    if args.empty? && @data.key?(name)
      @data[name]
    else
      super
    end
  end

  def respond_to_missing?(name, include_private = false)
    @data.key?(name) || super
  end
end

def run_mm(bag, n)
  sum = 0
  i = 0
  while i < n
    sum += bag.foo + bag.bar + bag.baz
    i += 1
  end
  sum
end

bag = Bag.new({ foo: 10, bar: 20, baz: 30 })
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_mm(bag, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_mm(bag, 500_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
