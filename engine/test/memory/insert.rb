a = Array.new(1000, nil); more = Array.new(1_000_000, nil)
begin; loop { a.insert(500, *more) }; rescue NoMemoryError => e; a = nil; puts "rescued #{e.class}"; end
puts "alive"
