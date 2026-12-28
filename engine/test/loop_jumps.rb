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
eval("def straight\n  x = 0\n" + "  x += 1\n" * 50_000 + "  x\nend")
p Thread.new { [count(1_000_000), straight, straight] }.value
f = Fiber.new { Fiber.yield count(1_000_000); straight }
p f.resume, f.resume
p count(1_000_000), straight
