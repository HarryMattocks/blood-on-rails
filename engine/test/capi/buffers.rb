$stdout.sync = true
require "buffers.so"
B = Buffers
p B.fill("hello", 10), B.fill("", 0), B.fill("x" * 200, 200).size
p B.two, B.two
p B.cstr(""), B.cstr("abc"), B.cstr(+""), B.fill("abcd", 5), B.cstr("")
p B.slow, B.cut
p B.sum([]), B.sum([1, 2, 3]), B.put([]), B.put([1, 2])
s = +"abc"
s.instance_variable_set(:@a, 1)
s.instance_variable_set(:@b, 2)
p B.drop(s).instance_variables
p B.keep(30)
o = B.hide(Object.new)
p o.instance_variables, o.inspect.include?("secret"), B.hidden(o)
s = +"ab"
sizes = 5.times.map { s << "cdefghi"; B.cstr(s) }
p sizes, 50.times.map { |i| B.cstr("n#{i}" * (i % 5)) }.sum
