# Object allocation and instance variable reads/writes.
class Point
  attr_accessor :x, :y, :z
  def initialize(x, y, z)
    @x = x
    @y = y
    @z = z
  end

  def step(dx, dy, dz)
    @x += dx
    @y += dy
    @z += dz
    @x + @y + @z
  end
end

p1 = Point.new(1, 2, 3)
s1 = 0
i = 0
while i < 800_000
  s1 += p1.step(1, 2, -1)
  i += 1
end

s2 = 0
i = 0
while i < 300_000
  pt = Point.new(i, i + 1, i + 2)
  s2 += pt.x + pt.y + pt.z
  i += 1
end

puts [s1, s2].join(",")
