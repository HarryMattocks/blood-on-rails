# Hash literal lookups, hash building, array indexing, string building.
h = { "alpha" => 1, "beta" => 2, "gamma" => 3, "delta" => 4, "epsilon" => 5 }
s1 = 0
i = 0
while i < 1_000_000
  s1 += h["alpha"] + h["beta"] + h["gamma"]
  i += 1
end

built = {}
i = 0
while i < 150_000
  built["k#{i}"] = i
  i += 1
end

arr = [10, 20, 30, 40, 50]
s2 = 0
i = 0
while i < 1_000_000
  arr[i % 5] = i
  s2 += arr[i % 5] + arr.length
  i += 1
end

buf = +""
i = 0
while i < 200_000
  buf << "ab"
  i += 1
end

puts [s1, built.size, built["k77"], s2, buf.length].join(",")
