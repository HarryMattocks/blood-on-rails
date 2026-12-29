begin; b = IO::Buffer.new(1_900_000_000); puts "made"; rescue NoMemoryError, SystemCallError, IO::Buffer::AllocationError => e; puts "refused"; end
begin; b = IO::Buffer.new(1 << 20); loop { b.resize(b.size * 2) }; rescue NoMemoryError, SystemCallError, IO::Buffer::AllocationError => e; b = nil; puts "refused on growth"; end
puts "alive"
