# Kernel#respond_to? (public, missing, private, respond_to_missing?)
class Plain
  def alpha = 1
  def beta = 2
  private
  def secret = 3
end

class Dynamic
  def respond_to_missing?(name, include_private = false)
    name == :dyn_ok || super
  end
end

def run_respond_to(p, d, n)
  hits = 0
  i = 0
  while i < n
    hits += 1 if p.respond_to?(:alpha)
    hits += 1 if p.respond_to?(:nope)
    hits += 1 if p.respond_to?(:secret)
    hits += 1 if p.respond_to?(:secret, true)
    hits += 1 if d.respond_to?(:dyn_ok)
    hits += 1 if d.respond_to?(:dyn_no)
    i += 1
  end
  hits
end

p = Plain.new
d = Dynamic.new
runs = (ENV["BENCH_RUNS"] || 3).to_i
run_respond_to(p, d, 1_000)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_respond_to(p, d, 500_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
