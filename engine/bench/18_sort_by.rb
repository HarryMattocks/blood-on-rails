# Array#sort_by (numeric keys and object keys)
class Row
  attr_reader :rank, :label
  def initialize(rank, label)
    @rank = rank
    @label = label
  end
end

def run_sort_by(rows, n)
  acc = 0
  n.times do
    by_rank = rows.sort_by { |r| r.rank }
    by_label = rows.sort_by(&:label)
    acc += by_rank[0].rank + by_label[-1].rank
  end
  acc
end

rows = []
x = 12345
200.times do |i|
  x = (x * 1103515245 + 12345) & 0x7fffffff
  rows << Row.new(x % 10_000, format("row_%04d", (x >> 8) % 10_000))
end

runs = (ENV["BENCH_RUNS"] || 3).to_i
run_sort_by(rows, 20)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_sort_by(rows, 3_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
