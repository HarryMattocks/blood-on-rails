a = Array.new(3000, "x" * 1_000_000)
begin; s = a.join; puts "joined done"; rescue NoMemoryError => e; puts "rescued #{e.class}"; end
puts "alive"
