require "nogvl.so"
N = Nogvl
def took = (t = Process.clock_gettime(1); r = yield; [r, (Process.clock_gettime(1) - t).round(1)])
def later(sig, after = 0.2) = (pid = Process.pid; spawn("sleep #{after}; kill -#{sig} #{pid}"))
p N.reads("abc"), N.with(-> { 5 }), took { N.wait_io(100) }
# Alone, a signal reaches it.
trap(:USR1) { $hit = true }
job = later(:USR1); p took { N.wait_pipe }, $hit; Process.wait(job)
job = later(:USR1); p took { N.wait_io(5000) }; Process.wait(job)
trap(:USR2) { raise "from the handler" }
job = later(:USR2); p(took { begin; N.wait_pipe; rescue => e; e.message; end }); Process.wait(job)
job = later(:INT); p(took { begin; N.wait_io(5000); rescue Interrupt => e; e.class; end }); Process.wait(job)
# Among threads: they run side by side, and each can be stopped.
p took { 4.times.map { Thread.new { N.wait_io(200) } }.each(&:join).size }
p took { 3.times.map { Thread.new { N.wait_deaf(200) } }.each(&:join).size }
t = Thread.new { N.wait_pipe }; sleep 0.1; p t.status, took { t.wakeup; t.value }
t = Thread.new { begin; N.wait_io(5000); rescue => e; e.message; end }; sleep 0.1; p took { t.raise("stop"); t.value }
t = Thread.new { N.wait_pipe }; sleep 0.1; p took { t.kill; t.join.status }
t = Thread.new { N.with(-> { Thread.current[:a] = 1; raise "inside" }) rescue $!.message }; p t.value
p 3.times.map { |i| Thread.new { N.reads("x" * i * 100) } }.map(&:value)
n = 0; t = Thread.new { loop { n += 1; Thread.pass } }; N.wait_io(100); t.kill; p n > 10
# A forked child has none of the machine threads the parent made for this.
kid = fork do
  $stdout.sync = true
  p took { 2.times.map { Thread.new { N.wait_io(100) } }.each(&:join).size }
  job = later(:USR1); p took { N.wait_pipe }; Process.wait(job)
  job = later(:USR1); p took { N.wait_io(5000) }; Process.wait(job)
end
Process.wait(kid); p $?.exitstatus, took { 2.times.map { Thread.new { N.wait_io(100) } }.each(&:join).size }
