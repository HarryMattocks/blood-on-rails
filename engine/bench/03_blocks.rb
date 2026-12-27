# Blocks and yield: times, array each, custom yield loop.
def repeat(n)
  i = 0
  while i < n
    yield i
    i += 1
  end
end

s1 = 0
1_000_000.times { |x| s1 += x }

s2 = 0
repeat(500_000) { |x| s2 += x }

arr = (0...1000).to_a
s3 = 0
500.times do
  arr.each { |x| s3 += x }
end

puts [s1, s2, s3].join(",")
