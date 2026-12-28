# `using` in a block that runs again, and what an undefined name says where refinements are in force.
module R
  refine(String) { def to_s = :R }
end
2.times do |i|
  p [i, "".to_s]
  using R if i == 0
  p [i, "".to_s]
end
p "".to_s
class T
  using Module.new { refine(Object) { def `(s) = s } }
  def a = (qqq rescue p $!)
  def b = (eval("qqq") rescue p $!)
  def c = (self.qqq rescue p $!)
  def d = (qqq() rescue p $!)
end
T.new.instance_eval { a; b; c; d }
module M
  refine(String) { def upcase = reverse }
end
puts eval(%{using M; "hello world".upcase})
puts "hello world".upcase
