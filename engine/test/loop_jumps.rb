# The instruction loop goes from one instruction to the next without using machine stack: a strand has 8 MB of it,
# and these run millions of instructions in one frame, in a loop and in a straight line.
def count(n)
  i = 0
  s = 0
  while i < n
    s += i
    i += 1
  end
  s
end
# Built-ins, frames that have been asked for, and blocks on the way: none may leave anything on the machine stack either.
class Box; attr_accessor :v; def initialize = @v = 0; def bump(a) = (@v += a.size); def each2 = (yield 1; yield 2); end
def calls(n)
  b = Box.new
  a = [1, 2]
  i = 0
  while i < n
    b.bump(a)
    b.each2 { |x| b.v += x }
    i.abs
    i += 1
  end
  b.v
end
eval("def straight\n  x = 0\n" + "  x += 1\n" * 50_000 + "  x\nend")
p Thread.new { [count(1_000_000), straight, straight, calls(300_000)] }.value
f = Fiber.new { Fiber.yield count(1_000_000); straight }
p f.resume, f.resume
p count(1_000_000), straight, calls(300_000)
