# A class nobody can reach goes, and its number is given to a new one: nothing that was remembered about the old one may be
# believed of the new.
module Reads; attr_reader :one, :two; def both = [one, two]; def set(a, b) = (@one, @two = a, b); end
def made(order) = Class.new { include Reads; define_method(:initialize) { order.each { |n| instance_variable_set("@#{n}", n) } } }
def ask(c) = (o = c.new; [o.one, o.two, o.both, o.instance_variable_get(:@two), o.instance_variable_defined?(:@three), o.send(:one)])
wrong = 0
30.times do |i|
  order = i.even? ? %i[one two] : %i[two three one]
  40.times { wrong += 1 if ask(made(order)) != [:one, :two, [:one, :two], :two, i.odd?, :one] }
  GC.start
end
p wrong
# The same for singleton classes, methods, constants and class variables.
30.times do |i|
  20.times do |j|
    o = Object.new
    if (i + j).even? then def o.name = :even; def o.only_even = 1 else def o.name = :odd end
    wrong += 1 if o.name != ((i + j).even? ? :even : :odd) || o.respond_to?(:only_even) != (i + j).even?
    c = Class.new; c.const_set(:V, i); c.class_variable_set(:@@v, j); c.instance_variable_set(:@v, i + j)
    wrong += 1 if [c.const_get(:V), c.class_variable_get(:@@v), c.instance_variable_get(:@v)] != [i, j, i + j]
    s = Struct.new(*(i.even? ? %i[a b] : %i[b a])).new(1, 2)
    wrong += 1 if s.a != (i.even? ? 1 : 2) || s.to_h.keys != (i.even? ? %i[a b] : %i[b a])
  end
  GC.start
end
p wrong
# A string class with its own initialize_copy: a clone starts empty, and no other string is touched by that.
class Own < String; attr_reader :ivar; def initialize(o) = (super; @ivar = 1); def initialize_copy(o) = ($r = object_id); end
keep = Array.new(300) { |i| "text #{i}".freeze }
2000.times { |i| o = Own.new("string"); c = o.clone; wrong += 1 if $r != c.object_id || c.ivar != 1 || c != "" || o != "string" }
p wrong, keep.each_with_index.count { |s, i| s != "text #{i}" }
