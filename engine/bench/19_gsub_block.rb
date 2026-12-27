# String#gsub with a block (regexp and string patterns)
TEXT = "Hello <user> & \"friends\" at 2026-12-27: order #42, item #99, ref #108!"
MAP = { "<" => "&lt;", ">" => "&gt;", "&" => "&amp;", "\"" => "&quot;" }

def run_gsub(n)
  total = 0
  i = 0
  while i < n
    s1 = TEXT.gsub(/[<>&"]/) { |m| MAP[m] }
    s2 = s1.gsub(/\d+/) { |d| (d.to_i + 1).to_s }
    total += s2.bytesize
    i += 1
  end
  total
end

runs = (ENV["BENCH_RUNS"] || 3).to_i
run_gsub(200)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_gsub(40_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
