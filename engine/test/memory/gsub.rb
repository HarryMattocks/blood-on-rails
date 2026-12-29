s = "ab" * 20_000_000
begin; t = s.gsub("a", "x" * 60); puts "gsub done"; rescue NoMemoryError => e; puts "rescued #{e.class}"; end
puts "alive"
