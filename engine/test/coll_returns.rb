# What `each` gets back from the block of an Enumerable method, lists that change while they are joined, and sizes near the largest integer.
def t = (p yield rescue p [$!.class, $!.message])
max = 2**63 - 1
a = [1, 2]
[2, 3, -2].each { |s| t { a[(0..max) % s] }; t { a[(0...max) % s] }; t { a[(0..) % s] }; t { a[(0..5) % s] }; t { a[(-1..max) % s] }; t { a[(1..max) % s] }; t { a[(max..0) % s] } }
class S < String
  def upto(...) = (p block_given?; super)
end
class DR; def initialize(a, b) = (@a, @b = a, b); def begin = @a; def end = @b; def exclude_end? = false; end
t { [1, 2, 3][DR.new(1, 2)] }
t { (S.new("a").."c").each { |x, &b| p x, b } }
t { [3, 1].flatten!(1, 2) }
t { [].freeze.flatten!(1, 2) }
t { [].freeze.flatten!(:a) }
class A; def to_ary = [self]; end
t { [A.new].join }
t { [[1, A.new]].join }
b = [1]; b << [b]
t { b.join("-") }
x = Struct.new(:ary).new
def x.to_str = (ary[2] = [0, 1, 2]; "z")
x.ary = ["a", "b", "c", x]
t { x.ary.join("") }
def x.to_str = (ary.clear; ary[0] = "b"; "z")
x.ary = Array.new(1023) { "a" } << x
t { x.ary.join("") }
def x.to_str = (ary << 5; "z")
x.ary = [1, x]
t { x.ary.join(",") }
t { ["é".encode("ISO-8859-1"), 1].join.encoding }
t { [1, "é"].join.encoding }
t { [[], "é"].join.encoding }
class E; include Enumerable; def each = (yield 1, 2; yield 3, 4; self); end
class V; include Enumerable
  attr_reader :got
  def each = (@got = [yield(1), yield(2), yield(nil)]; self)
end
%i[map flat_map select filter_map reject to_a each_with_index sort_by min_by group_by partition count find_index uniq to_h sum tally inject drop_while each_entry to_set reduce minmax one? none? any? all? find cycle zip each_slice each_cons chunk_while].each do |m|
  v = V.new
  r = begin
    case m
    when :each_slice, :each_cons then v.send(m, 2) { |*x| 7 }
    when :cycle then v.cycle(1) { 7 }
    when :to_h then v.to_h { |x| [x, 1] }
    when :to_a, :tally, :to_set, :minmax then v.send(m)
    else v.send(m) { |*x| 7 }
    end
  rescue => e
    e.class
  end
  p [m, v.got]
end
v = V.new; v.each_with_object(5) { 8 }; p v.got
v = V.new; v.include?(9); p v.got
v = V.new; v.first(5); p v.got
v = V.new; v.drop(1); p v.got
v = V.new; v.grep(1) { 6 }; p v.got
v = V.new; v.zip([1]) { 6 }; p v.got
%i[map select reject filter_map take_while drop_while flat_map uniq].each { |m| v = V.new; v.lazy.send(m) { |x| x == 2 ? nil : 9 }.to_a; p [m, v.got] }
v = V.new; v.lazy.map { 5 }.select { false }.to_a; p v.got
v = V.new; v.lazy.compact.with_index.to_a; p v.got
v = V.new; v.lazy.grep(1).to_a; p v.got
v = V.new; v.lazy.grep(1) { 5 }.zip([1]).to_a; p v.got
[1, 2].each { |n| E.new.zip(*[[8, 9]] * (n - 1), &->(a, b) { p [a, b] }) rescue p $!.message }
[[1, 2]].zip([3], &->(a, b) { p [a, b] }) rescue p $!.message
E.new.each_with_index.grep(->((a, b), c) { true }, &->(x, i) { p [x, i] }) rescue p $!.message
E.new.grep_v(5, &->(x, i) { p [x, i] })
E.new.sum(&->(x, i) { 1 }) rescue p $!.message
t { [1].to_h { true } }
t { E.new.to_h { nil } }
t { {a: 1}.to_h { 5 } }
t { Struct.new(:a).new(1).to_h { false } }
t { [].to_enum.first(2**62) }
t { (1..).step(2).first(2**61) }
t { (1..5).step(2).first(2**61) }
t { [1, 2].values_at(0..max) }
class CyclicRange < Range; def <=>(other) = true; end
x, y, z = Array.new(3) { CyclicRange.allocate }
x.send(:initialize, x, 1); y.send(:initialize, y, 1); z.send(:initialize, z, :another)
p x == y, x.eql?(y), x == z, x.eql?(z)
(S.new("a")..).each { |s| p s; break }
def (up = "a").upto(x, e, &b) = super { |y| b.call(y) { |z| 1 } }
(up.."c").each { |s, &b| p s, b }
chain = ((10..).lazy.select(&:even?).take(4) + (20..).lazy.select(&:odd?)).select { |x| x % 3 == 0 }
p chain.class, chain.next, chain.next, [1].chain([2]).class, [1].chain([2].lazy).class
h = {"key of a hash" => 1}
p h.keys[0].equal?("key of a hash".freeze), { ("key of " + "a hash") => 2 }.keys[0].equal?(h.keys[0])
ENV["COLL_A"] = "1"
was = ENV.to_h
ENV.replace("COLL_B" => "2")
p ENV.to_h
ENV.replace(was)
p ENV["COLL_A"], ENV.key?("COLL_B")
t { Enumerator.new(2**70) { }.size }
e = E.new.to_enum
e.peek_values << 9
p e.peek_values, e.next, [5].each_with_index.with_index(2**65).to_a
