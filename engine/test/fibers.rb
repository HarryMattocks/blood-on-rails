# Rules of fibers and threads: which thread a fiber belongs to, what may resume what, messages, types.
def try(what)
  r = yield
  puts "#{what}: #{r.inspect.gsub(/0x\h+/, "0x")}"
rescue Exception => e
  puts "#{what}: #{e.class}: #{e.message.gsub(/0x\h+/, "0x")}"
end

f = Fiber.new { 1 }
try("cross-thread resume") { Thread.new { begin; f.resume; rescue FiberError => e; e.message; end }.value }
try("cross-thread transfer") { Thread.new { begin; f.transfer; rescue FiberError => e; e.message; end }.value }
try("then here") { f.resume }
try("dead") { f.resume }
try("raise default") { x = Fiber.new { Fiber.yield }; x.resume; x.raise }
try("raise text") { x = Fiber.new { Fiber.yield }; x.resume; x.raise "no" }
try("raise class") { x = Fiber.new { Fiber.yield }; x.resume; x.raise ArgumentError }
try("raise class text trace") { x = Fiber.new { Fiber.yield }; x.resume; begin; x.raise ArgumentError, "t", ["a:1"]; rescue => e; [e.message, e.backtrace]; end }
try("raise unborn") { Fiber.new { }.raise "x" }
try("raise dead") { x = Fiber.new { }; x.resume; x.raise "x" }
try("raise not an exception") { x = Fiber.new { Fiber.yield }; x.resume; x.raise 1 }
try("raise caught inside") { x = Fiber.new { begin; Fiber.yield; rescue => e; "got #{e.message}"; end }; x.resume; x.raise "it" }
try("thread raise default") { t = Thread.new { Thread.current.report_on_exception = false; sleep }; Thread.pass until t.stop?; t.raise; begin; t.join; rescue => e; [e.class, e.message]; end }
try("current after transfer") { a = Fiber.new { Fiber.current.equal?(a) }; a.transfer }
try("transfer back") { main = Fiber.current; a = Fiber.new { main.transfer(:back) }; a.transfer }
try("transfer to yielding") { a = Fiber.new { Fiber.yield }; a.resume; a.transfer }
try("resume transferring") { main = Fiber.current; a = Fiber.new { main.transfer }; a.transfer; a.resume }
try("resume self") { a = Fiber.new { a.resume }; a.resume }
try("double") { a = Fiber.new { b = Fiber.new { a.resume }; b.resume }; a.resume }
try("yield at the root") { Fiber.yield }
try("kill") { x = Fiber.new { begin; Fiber.yield 1; ensure; puts "ensured"; end }; x.resume; [x.kill.equal?(x), x.alive?] }
try("kill unborn") { x = Fiber.new { }; x.kill; x.alive? }
try("kill dead") { x = Fiber.new { }; x.resume; x.kill.equal?(x) }
try("kill inside") { x = Fiber.new { Fiber.current.kill; puts "never" }; x.resume; x.alive? }
try("kill twice") { x = Fiber.new { Fiber.yield }; x.resume; x.kill; x.kill.equal?(x) }
try("kill resuming") { a = Fiber.new { b = Fiber.new { a.kill; 5 }; b.resume; 6 }; [a.resume, a.alive?] }
try("inspect") { Fiber.new { }.inspect.sub(/\S*fibers.rb/, "fibers.rb") }
try("inspect current") { Fiber.current.inspect.sub(/\S*fibers.rb/, "fibers.rb") }
try("inspect suspended") { x = Fiber.new { Fiber.yield }; x.resume; x.to_s.sub(/\S*fibers.rb/, "fibers.rb") }
try("inspect resuming") { a = Fiber.new { b = Fiber.new { a.inspect.sub(/\S*fibers.rb/, "fibers.rb") }; b.resume }; a.resume }
try("Fiber.new") { Fiber.new }
try("scheduler") { [Fiber.scheduler, Fiber.current_scheduler] }
try("bad scheduler") { Fiber.set_scheduler(Object.new) }
try("Fiber.schedule") { Fiber.schedule { } }
try("storage type") { Fiber.new(storage: 1) { } }
try("storage keys") { Fiber.new(storage: { "a" => 1 }) { } }
try("storage frozen") { Fiber.new(storage: { a: 1 }.freeze) { } }
try("backtrace") { x = Fiber.new { Fiber.yield }; x.resume; x.backtrace.map { |l| l[/fibers.*/] } }
try("backtrace unborn") { Fiber.new { }.backtrace }
try("backtrace dead") { x = Fiber.new { }; x.resume; x.backtrace }

try("Thread.allocate") { Thread.allocate }
try("Thread.new") { Thread.new }
try("Thread.start") { Thread.start }
try("again") { t = Thread.new { }; t.join; t.send(:initialize) { } }
try("no super") { c = Class.new(Thread) { def initialize; end }; c.new { } }
try("join text") { Thread.new { }.join("1") }
try("join object") { t = Thread.new { sleep }; t.join(Object.new) }
try("join nil") { Thread.new { }.join(nil).class }
try("join self") { Thread.current.join }
try("join main") { m = Thread.current; Thread.new { begin; m.join; rescue => e; e.message; end }.value }
try("priority") { t = Thread.new { }; t.priority = 9; [t.priority, (t.priority = -9), t.priority] }
try("priority type") { t = Thread.new { sleep }; t.priority = "x" }
try("priority inherits") { Thread.new { Thread.current.priority = 2; Thread.new { Thread.current.priority }.value }.value }
try("set frozen") { t = Thread.new { sleep }; t.freeze; t[:a] = 1 }
try("variable frozen") { t = Thread.new { sleep }; t.freeze; t.thread_variable_set(:a, 1) }
try("variable read") { t = Thread.new { sleep }; [t.thread_variable_get(:a), t.thread_variable?("b"), t.thread_variables] }
try("variable key") { Thread.current.thread_variable_get(1) }
try("local key") { Thread.current[1] }
try("local nil") { Thread.current[nil] }
try("run dead") { t = Thread.new { }; t.join; t.run }
try("wakeup dead") { t = Thread.new { }; t.join; t.wakeup }
try("run asleep") { t = Thread.new { sleep; :up }; Thread.pass until t.stop?; t.run; t.value }
try("aliases") { [Thread.instance_method(:exit) == Thread.instance_method(:kill), Thread.instance_method(:terminate) == Thread.instance_method(:kill), Thread.instance_method(:inspect) == Thread.instance_method(:to_s), Thread.method(:start) == Thread.method(:fork)] }
try("name") { t = Thread.new { sleep }; t.name = "abc"; [t.name, t.inspect.sub(/\S*fibers.rb/, "fibers.rb")] }
try("name nil") { t = Thread.new { sleep }; t.name = nil; t.name }
try("name type") { Thread.new { sleep }.name = 1 }
try("name nul") { Thread.new { sleep }.name = "a\0b" }
try("name encoding") { Thread.new { sleep }.name = "a".encode("UTF-16LE") }
try("main name") { [Thread.main.name, Thread.main.inspect] }
try("status") { a = Thread.new { sleep }; Thread.pass until a.stop?; b = Thread.new { }; b.join; c = Thread.new { Thread.current.report_on_exception = false; raise "x" }; (c.join rescue 0); [a.status, b.status, c.status, Thread.current.status] }
try("fetch") { Thread.current.fetch(:nope) }
try("fetch default") { [Thread.current.fetch(:nope, 1), Thread.current.fetch(:nope) { |k| k }] }
try("fetch none") { Thread.current.fetch }
try("stop only") { Thread.stop } if Thread.list.size == 1
try("group") { t = Thread.new { sleep }; g = ThreadGroup.new; g.add(t); [t.group.equal?(g), g.list.size, Thread.current.group == ThreadGroup::Default] }
try("group enclosed") { g = ThreadGroup.new; g.enclose; g.add(Thread.new { sleep }) }
try("pending") { Thread.current.pending_interrupt? }
try("handle") { Thread.handle_interrupt(RuntimeError => :nope) { } }
try("handle no block") { Thread.handle_interrupt(RuntimeError => :never) }
try("handle type") { Thread.handle_interrupt(1) { } }
try("mutex twice") { m = Mutex.new; m.lock; m.lock }
try("mutex unlock") { Mutex.new.unlock }
try("mutex other") { m = Mutex.new; Thread.new { m.lock; sleep }.then { |t| Thread.pass until t.stop? }; m.unlock }
try("mutex sleep") { m = Mutex.new; m.lock; [m.sleep(0.001).class, m.owned?] }
try("mutex sleep type") { m = Mutex.new; m.lock; m.sleep(-1) }
try("queue") { q = Queue.new([1, 2]); [q.size, q.pop, q.num_waiting, q.close.closed?, q.pop, q.pop] }
try("queue closed") { q = Queue.new; q.close; q << 1 }
try("queue empty") { Queue.new.pop(true) }
try("queue both") { Queue.new.pop(true, timeout: 1) }
try("queue timeout") { Queue.new.pop(timeout: 0.001) }
try("queue timeout type") { Queue.new.pop(timeout: "1") }
try("queue from") { Queue.new(1) }
try("queue frozen") { Queue.new.freeze }
try("sized") { q = SizedQueue.new(1); q << 1; [q.max, (q.push(2, true) rescue $!.message), q.push(2, timeout: 0.001)] }
try("sized zero") { SizedQueue.new(0) }
try("sized type") { SizedQueue.new("a") }
try("condvar") { m = Mutex.new; c = ConditionVariable.new; got = nil; t = Thread.new { m.synchronize { c.wait(m); got = 1 } }; Thread.pass until t.stop?; m.synchronize { c.signal }; t.join; got }
try("condvar marshal") { Marshal.dump(ConditionVariable.new) }
try("native id") { Thread.current.native_thread_id.class }
