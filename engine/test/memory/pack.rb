begin; s = [1].pack("x1900000000"); puts "packed"; rescue NoMemoryError => e; puts "rescued #{e.class}"; end
begin; a = []; loop { a << [1, 2, 3, 4].pack("Q*x99000") }; rescue NoMemoryError => e; a = nil; puts "rescued #{e.class} (many)"; end
puts "alive"
