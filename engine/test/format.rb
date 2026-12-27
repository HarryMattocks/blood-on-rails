puts format("%d|%5d|%-5d|%05d|%+d|% d", 1, 2, 3, 4, 5, 6)
puts format("%x %X %o %b %#x %#o %#b", 255, 255, 8, 5, 255, 8, 5)
puts format("%x %b %o", -255, -5, -8), format("%.3d %+x", 5, -255)
puts format("%f %.2f %10.3f %-10.1f| %e %g %g %g", 1.5, 2.345, 3.14159, 2.5, 12345.678, 0.0001, 1e10, 123456789.0)
puts format("%s %p %-6s| %6s %.2s", "a", "a", "bc", "de", "xyz")
puts format("%<a>d %{b} %<a>05.1f", a: 1, b: "two"), format("%2$s %1$s", 1, 2), format("%c%c", 65, "z"), format("%%")
puts format("%*d %-*d|", 5, 1, 5, 2), "%s and %s" % [1, 2], "%s" % nil, "%05.1f%%" % 99.55
begin; format("%d", "x"); rescue => e; puts e.message; end
begin; format("%d"); rescue => e; puts e.message; end
begin; format("%<z>d", { a: 1 }); rescue => e; puts e.message, e.class; end
puts format("%d", 2**70), format("%d", 3.99), format("%f", 1e20), format("%.0f", 0.5), format("%.0f", 1.5), format("%.10g", 0.1)
