require "override.so"
def t
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message.lines.first}"
end
o = Odd.new
t { o.magic(1, 2) }
t { o.nothing }
t { [o.respond_to?(:magic), o.respond_to?(:other), o.method(:magic).call(3)] }
t { [{ o => 1 }[Odd.new], [o, Odd.new].uniq.size, o.hash] }
t { ["#{o}", "a" + o, File.join("a", o), o] }
t { [o == Odd.new, o < Odd.new, [o, Odd.new].max.inspect] }
t { a, b = o; [a, b, [[0], o].flatten, [1, 2].zip(o)] }
t { [o.map { |x| x * 2 }, o.include?(4), o.to_a, o.sort] }
t { [1, 2].map(&o) }
t { [5 + o, [7] * 2, [1, 2, 3].first(2), "x" * Integer(o)].map { |x| x.is_a?(String) ? x.size : x } }
t { def kw(**k) = k; kw(**o) }
t { case Odd.new when o then :hit else :miss end }
class Kid < Odd; end
t { Odd.last }
t { [OddString.new("a") + "b", "#{OddString.new("a")}", OddString.new("q").to_s] }
t { [OddArray.new([1]).each { |x| break x }, OddArray.new([1])[0], OddArray.new([1, 2]).map { |x| x }] }
