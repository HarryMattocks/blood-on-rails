# Exceptions with ensure (no-raise ensure and raise/rescue/ensure)
class AppErr < StandardError; end

def with_ensure_ok(x)
  r = 0
  begin
    r = x + 1
  ensure
    r += 2
  end
  r
end

def with_ensure_raise(x)
  r = 0
  begin
    begin
      raise AppErr, "fail"
    rescue AppErr
      r = x
    end
  ensure
    r += 1
  end
  r
end

def run_exc(n_ok, n_err)
  s = 0
  i = 0
  while i < n_ok
    s += with_ensure_ok(i)
    i += 1
  end
  j = 0
  while j < n_err
    s += with_ensure_raise(j)
    j += 1
  end
  s
end

runs = (ENV["BENCH_RUNS"] || 3).to_i
run_exc(1_000, 100)
best = nil
res = nil
runs.times do
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  res = run_exc(2_000_000, 80_000)
  dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
  best = dt if best.nil? || dt < best
end
$stderr.puts format("BENCH_SEC %.6f", best)
puts res
