# Symbol#to_proc on integers, strings, and user objects
class Box
  attr_reader :val
  def initialize(v) = @val = v
end

def run_s2p(nums, boxes, n)
  total = 0
  n.times do
    total += nums.select(&:even?).length
    total += boxes.map(&:val).length
  end
  total
end

nums = (1..1000).to_a
boxes = nums.map { |i| Box.new(i) }
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_s2p(nums, boxes, 10)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_s2p(nums, boxes, 3_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
