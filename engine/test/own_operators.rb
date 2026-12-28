# What a program makes of a core method does not reach into the library's own work, and what it gives a value is seen.

# A value with its own to_ary is spread over a block's parameters, whatever kind of value it is.
s = +"hi"
def s.to_ary = [99, 100]
def y(x) = yield(x)
def yp(x, &b) = yield(x)
pr = proc { |a,| a }
p [y(s) { |a,| a }, yp(s, &pr), y(s) { |a, b| [a, b] }, y("plain") { |a,| a }, y(:sym) { |a, b| [a, b] }]
class Symbol; def to_ary = [to_s, size]; end
p y(:sym) { |a, b| [a, b] }, yp(:other, &pr)
class Symbol; remove_method :to_ary; end
p y(:sym) { |a, b| [a, b] }

# The library counts with the numbers' own operators.
class Integer
  alias __plus +
  def +(o) = __plus(o).__plus(10)
end
n = 0
3.times { n = n.__plus(1) }
seen = []
[1, 2, 3].each { |x| seen << x }
5.upto(7) { |x| seen << x }
class Integer; alias + __plus; end
p n, seen

class Integer
  alias __less <
  def <(o) = !__less(o)
end
m = 0
3.times { m = m.__plus(1) }
seen = []
[1, 2].each { |x| seen << x }
[4, 5].each_with_index { |x, i| seen << [x, i] }
class Integer; alias < __less; end
p m, seen

# A symbol made from text that was put together lives as long as something names it.
before = Symbol.all_symbols.size
2000.times { |i| :"made_up_symbol_#{i}" }
GC.start
p Symbol.all_symbols.size - before < 100
