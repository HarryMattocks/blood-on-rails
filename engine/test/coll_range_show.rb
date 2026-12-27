# A range shown twice is not a range inside itself.
r = 1..2
p r, r, [r, r], [1..2, 1..2], { r => r }
a = []
inside = (a..a)
a << inside
p inside, a, [inside], inside
puts inside.inspect, a.inspect
