# Refinements: what is in force where, super, and the ways of calling that see them.
module Loud
  refine Integer do
    def double = self * 2
    def to_s = "int:#{super}"
  end
  refine String do
    def shout = "#{self}!"
    def size = super + 100
    private def quiet = "sh"
  end
end

def before(n) = n.double
class Early; def try(n) = n.double; end

using Loud
p 3.double, "a".shout, "abc".size
puts "#{5}"
p [1, 2].map(&:double)
p 4.send(:double), 4.public_send(:double), 4.__send__(:double)
p 7.method(:double).call
p Integer.instance_method(:double)
p 3.respond_to?(:double)
begin; before(1); rescue NoMethodError => e; puts e.message; end
begin; Early.new.try(1); rescue NoMethodError => e; puts e.message; end
begin; "a".quiet; rescue NoMethodError => e; puts e.message; end

class Inside
  def try(n) = n.double
  def nested = [1].map { |x| x.double }
end
p Inside.new.try(4), Inside.new.nested

class Base; def who = "base"; end
module Front; def who = "front(#{super})"; end
Base.prepend(Front)
module Over
  refine(Base) { def who = "refined(#{super})" }
end
module Over2
  refine(Base) { def who = "again(#{super})" }
end
p Base.new.who
using Over
p Base.new.who
using Over2
p Base.new.who

module Shared
  def helper = "helped #{plain}"
  def plain = "plain"
end
module Imports
  refine(Array) { import_methods Shared }
end
using Imports
p [].helper

module Self
  refine(Symbol) { def twice = "#{self}#{self}"; def call_twice = twice }
end
begin; :a.twice; rescue NoMethodError => e; puts e.message; end
using Self
p :a.twice, :a.call_twice

p Loud.refinements, Loud.refinements[0].class, Loud.refinements[0].target
p Module.used_modules
p Module.used_refinements.size
begin; Loud.refine(3) {}; rescue NoMethodError => e; puts e.message; end
begin; Module.new { refine(3) {} }; rescue TypeError => e; puts e.message; end
begin; Module.new { refine(String) }; rescue ArgumentError => e; puts e.message; end
begin; Module.new { refine(String, &:x) }; rescue ArgumentError => e; puts e.message; end
begin; using 3; rescue TypeError => e; puts e.message; end
begin; using String; rescue TypeError => e; puts e.message; end
def in_method = using(Loud)
begin; in_method; rescue NoMethodError, RuntimeError => e; puts e.message; end
begin; Class.new { refine(String) {} }; rescue NoMethodError => e; p e.message.start_with?("undefined method `refine' for class"); end
