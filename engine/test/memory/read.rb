begin; File.open("/dev/zero") { |f| d = f.read(3_000_000_000); puts "read done" }; rescue NoMemoryError => e; puts "rescued #{e.class}"; end
begin; File.open("/dev/zero") { |f| d = +""; loop { d << f.readpartial(1 << 20) } }; rescue NoMemoryError => e; puts "rescued #{e.class} (in pieces)"; end
puts "alive"
