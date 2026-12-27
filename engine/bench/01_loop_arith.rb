# Tight loops, integer/float arithmetic, and recursive calls (fib).
def fib(n)
  n < 2 ? n : fib(n - 1) + fib(n - 2)
end

s = 0
i = 0
while i < 4_000_000
  s = s + (i & 255) - (i % 7)
  i = i + 1
end

f = 0.0
j = 0
while j < 1_000_000
  f = f + 1.5
  j = j + 1
end

puts [fib(27), s, f.to_i].join(",")
