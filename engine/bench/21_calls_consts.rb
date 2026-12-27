# Polymorphic calls, keyword calls, and constant lookups (regression guard)
TOP_K = 7
module Scope
  VAL_K = 11
  class A
    attr_accessor :x
    def initialize(x) = @x = x
    def val = @x
    def kw(a:, b: 1) = @x + a + b + TOP_K + VAL_K
  end
  class B
    def initialize(x) = @x = x
    def val = @x + 1
  end
  class C
    def initialize(x) = @x = x
    def val = @x + 2
  end

  def self.run(a, poly, n)
    s = 0
    i = 0
    while i < n
      o = poly[i % 3]
      s += o.val + a.kw(a: i & 15, b: 2) + Scope::VAL_K
      i += 1
    end
    s
  end
end

a = Scope::A.new(10)
poly = [Scope::A.new(1), Scope::B.new(2), Scope::C.new(3)]
runs = (ENV["BENCH_RUNS"] || 3).to_i
Scope.run(a, poly, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = Scope.run(a, poly, 1_500_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
