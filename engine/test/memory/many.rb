a = []
begin; loop { a << ("x" * 100_000) }; rescue NoMemoryError => e; n = a.size; a = nil; puts "rescued #{e.class}"; end
puts "alive"
