# Loops that only wait let other threads and signals have their turn, whatever they wait for and however they are written.
class W
  attr_accessor :done, :n
  def initialize = @n = 0
  def ivar = (1 until @done)
  def ivar_while = (nil while !@done)
  def own = (1 until done)
end
def later(w = nil)
  $x = nil
  Thread.new { sleep 0.01; $x = 1; w&.done = true }
end
later; true until $x
later; nil while !$x
later; (1 while $x.nil?)
later; 1 until $x == 1
later; 1 until $x != nil
later; 1 while $x != 1
later; begin; 1; end until $x
later; begin; 1; end while !$x
later; 1 until $x&.positive?
later; (true) until $x || false
later; loop { break if $x }
later; i = 0; i += 1 until $x; p i > 0
later; i = 0; i += 1 while $x.nil? && i >= 0
x = nil; Thread.new { sleep 0.01; x = 1 }; 1 until x
x = nil; Thread.new { sleep 0.01; x = 1 }; 1 while !x
x = 0; Thread.new { sleep 0.01; x = 9 }; 1 until x >= 9
x = 0; Thread.new { sleep 0.01; x = 9 }; 1 while x < 9
x = 9; Thread.new { sleep 0.01; x = 0 }; 1 until x < 9
x = []; Thread.new { sleep 0.01; x << 9 }; 1 while x.empty?
x = [1]; Thread.new { sleep 0.01; x.clear }; 1 until x.empty?
%i[ivar ivar_while own].each { |name| w = W.new; later(w); w.__send__(name) }
p :done
x = Thread.new { sleep 0.01; Process.kill(:TERM, $$) }
begin
  true until false
rescue SignalException => e
  p e.message
end
old = trap(:INT) { x = :hit }
Thread.new { sleep 0.01; Process.kill(:INT, $$) }
1 until x == :hit
trap(:INT, old)
a = Thread.new { true while true }
b = Thread.new { nil until nil }
c = Thread.new { i = 0; i += 1 until i < 0 }
sleep 0.01
p [a, b, c].map(&:alive?), [a, b, c].each(&:kill).map { |t| t.join(5) == t }
# And what they leave behind is cleared away.
s = nil
i = 0
(s = "x" * 10_000; i += 1) until i == 100_000
p File.read("/proc/self/statm").split[1].to_i * 4 < 400_000
