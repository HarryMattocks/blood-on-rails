# Fibers, threads, locks, queues and signals.
f = Fiber.new { |x| y = Fiber.yield(x + 1); z = Fiber.yield(y * 2); :"end#{z}" }
p f.resume(1), f.resume(10), f.alive?, f.resume(5), f.alive?
begin
  f.resume
rescue FiberError => e
  puts e.message
end
g = Fiber.new { [3, 1, 2].sort_by { |v| Fiber.yield(v) } }
p g.resume, g.resume(9), g.resume(1), g.resume(5)
h = Fiber.new { begin; Fiber.yield 1; rescue => e; "caught #{e.message}"; ensure; puts "ensured"; end }
h.resume
p h.raise("boom")
p((Fiber.new { raise "inside" }.resume rescue $!.message))
e = [1, 2, 3].each
p e.next, e.peek, e.next, e.next
begin
  e.next
rescue StopIteration => s
  p s.message, s.result
end
fib = Enumerator.new { |y| a, b = 0, 1; loop { y << a; a, b = b, a + b } }
p fib.take(10), fib.lazy.select(&:even?).first(5), fib.next, fib.next, fib.next
1000.times { x = [1, 2].each; x.next }
GC.start
k = Fiber.new { begin; Fiber.yield; ensure; puts "killed"; end }
k.resume
p k.kill.alive?

log = []
t = Thread.new(4) { |n| n.times { |i| log << i; Thread.pass }; :done }
p t.value, log, t.alive?, t.status
p Thread.new { Thread.current[:a] = 1; Thread.current.thread_variable_set(:b, 2); [Thread.current[:a], Thread.current.thread_variable_get(:b)] }.value
q = Queue.new
c = Thread.new { out = []; while (v = q.pop); out << v; end; out }
5.times { |i| q << i }
q.close
p c.value
m = Mutex.new
n = 0
10.times.map { Thread.new { 200.times { m.synchronize { v = n; Thread.pass if v % 50 == 0; n = v + 1 } } } }.each(&:join)
p n
z = SizedQueue.new(2)
w = Thread.new { 6.times { |i| z.push(i) }; z.close }
r = []
while (v = z.pop)
  r << v
end
p r
began = Process.clock_gettime(Process::CLOCK_MONOTONIC) rescue nil
4.times.map { Thread.new { sleep 0.05 } }.each(&:join)
slow = Thread.new { sleep }
sleep 0.01
p slow.status, slow.stop?
slow.kill
slow.join
p slow.status
bad = Thread.new { Thread.current.report_on_exception = false; raise ArgumentError, "in thread" }
begin
  bad.join
rescue => e
  p e.class, e.message
end
busy = Thread.new { i = 0; i += 1 while true }
sleep 0.02
busy.raise(IOError, "stop")
busy.report_on_exception = false
p((busy.join rescue $!.class))
mon = Monitor.new
cond = mon.new_cond
ready = false
waiter = Thread.new { mon.synchronize { cond.wait_until { ready }; :woke } }
mon.synchronize { ready = true; cond.signal }
p waiter.value
p mon.synchronize { mon.synchronize { :twice } }
begin
  m.synchronize { m.lock }
rescue ThreadError => e
  puts e.message
end
x = Thread.new { Thread.handle_interrupt(RuntimeError => :never) { sleep 0.02; :kept }.tap { |v| Thread.current[:v] = v }; sleep }
sleep 0.005
x.report_on_exception = false
x.raise("late")
p((x.join rescue $!.message), x[:v]) if x
p [1, 2].each_entry.next rescue p $!.class
begin
  Thread.new { Thread.stop }.join
rescue Exception => e
  puts e.class, e.message[0, 31]
end
