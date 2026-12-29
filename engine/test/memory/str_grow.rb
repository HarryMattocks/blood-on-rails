s = +""; chunk = "x" * 1_000_000
begin; loop { s << chunk }; rescue NoMemoryError => e; n = s.size; s = nil; puts "rescued #{e.class}: #{e.message}"; end
puts "alive"
