$stdout.sync = true
require "lifetime.so"
L = Lifetime
text = "held by C over two collections " * 40
p L.held_ptr(text) == text, L.held_ptr(+"short") , L.only_c
s = L.grow_write
p s.size, s[0, 5], s[1998, 4], s[-3, 3]
p L.locked(+"locked"), L.dup_then_change(+"the original")
old = Array.new(60); GC.start
p L.store_young(old), old[49], old.compact.size, L.register_global
p L.protect(1) { |x| x + 1 }, L.protect(1) { raise ArgumentError, "from the block" }, L.protect(2) { |x| throw :out rescue :thrown }
# A chain of data objects that only the last one keeps alive.
last = nil
10.times { |i| last = L.node(last, i) }
GC.start; GC.start
p L.chain(last), L.freed
last = nil
5.times { GC.start; 2000.times { +"garbage" } }
p L.freed >= 9
# Another thread sleeps in C without the lock while this one forks: the child is a process of its own.
napper = Thread.new { L.sleep_nogvl(300) }
sleep 0.05
pid = fork { x = (1..1000).map { |i| i.to_s }.join.size; exit!(x == 2893 ? 7 : 8) }
Process.wait(pid)
p $?.exitstatus, napper.value
# A signal while C sleeps without the lock, and signals while Ruby allocates and collects.
got = 0
trap("USR1") { got += 1 }
sender = Thread.new { 20.times { Process.kill("USR1", Process.pid); sleep 0.005 } }
L.sleep_nogvl(150)
made = 0
200.times { made += Array.new(500) { |i| "x#{i}" }.size; GC.start if made % 20_000 == 0 }
sender.join
sleep 0.05
p got > 0, made
