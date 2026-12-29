a = []
begin; loop { a.push(nil, nil, nil, nil, nil, nil, nil, nil) }; rescue NoMemoryError => e; n = a.size; a = nil; puts "rescued #{e.class}"; end
puts "alive"
