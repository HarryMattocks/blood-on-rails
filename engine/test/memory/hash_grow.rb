h = {}; i = 0
begin; loop { h[i] = i; i += 1 }; rescue NoMemoryError => e; h = nil; puts "rescued #{e.class}"; end
puts "alive"
