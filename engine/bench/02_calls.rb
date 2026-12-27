# Method calls: monomorphic, polymorphic, attr_reader/writer, trivial, and keyword args.
class A
  attr_accessor :x
  def initialize(x) = @x = x
  def val = @x
  def add(n) = @x + n
  def kw(a:, b: 1) = @x + a + b
end

class B
  def initialize(x) = @x = x
  def val = @x + 1
end

class C
  def initialize(x) = @x = x
  def val = @x + 2
end

a = A.new(10)
poly = [A.new(1), B.new(2), C.new(3)]

# Monomorphic + attr_reader/writer
s1 = 0
i = 0
while i < 500_000
  a.x = i
  s1 += a.x + a.add(3)
  i += 1
end

# Polymorphic
s2 = 0
i = 0
while i < 500_000
  o = poly[i % 3]
  s2 += o.val
  i += 1
end

# Keyword arguments
s3 = 0
i = 0
while i < 300_000
  s3 += a.kw(a: i, b: 2)
  i += 1
end

puts [s1, s2, s3].join(",")
