# Text run as code: eval, bindings, instance_eval and class_eval.
def told
  yield
rescue Exception => e
  puts "#{e.class}: #{e.message.lines.first&.chomp.gsub(/0x\h+/, "0x")}"
end

x = 1
p eval("x + 1")
eval("x = 5")
p x
eval("fresh = 3")
told { eval("fresh") }
b = binding
b.eval("fresh = 4")
p b.eval("fresh"), b.local_variables.first(4), b.local_variable_defined?(:fresh), b.local_variable_defined?(:nope)
b.local_variable_set(:made, 9)
b.local_variable_set(:x, 6)
p b.eval("made + x"), x, b.local_variable_get(:made)
told { b.local_variable_get(:nope) }
told { b.local_variable_get("1x") }
told { eval("1", 3) }
c = b.dup
c.eval("only_c = 1")
p c.local_variable_defined?(:only_c), b.local_variable_defined?(:only_c), c.eval("made")
p b.receiver, b.source_location.then { |f, l| [File.basename(f), l] }

def m(a, *r, k: 2, &blk)
  t = 10
  [1].each { |i| eval("t += i + a; t += yield(1)") }
  [t, eval("[a, r, k]"), eval("__method__"), eval("block_given?"), local_variables, binding.local_variables]
end
p m(1, 2, k: 3) { |v| v * 100 }
def leave = [1].each { eval("return 7") }
p leave
def brk = [1, 2].each { |i| eval("next i") }
told { eval("break") }

class A
  C = :a_const
  def initialize = @v = 3
  private def hidden = :hidden
  def bind = binding
  eval("def from_eval = [C, @v]")
  private
  eval("def born = 1")
end
p A.new.from_eval, A.private_method_defined?(:born)
p A.new.instance_eval("[@v, hidden, C, self.class]"), A.new.bind.eval("[@v, C]"), A.new.bind.receiver.class
A.class_eval("def added(z = C) = [z, x = 1]; D = 5; @@cv = 1", "f.rb", 40)
p A.new.added, A::D, A.class_variables, A.instance_method(:added).source_location
o = Object.new
o.instance_eval("def single = :single")
p o.single, o.singleton_methods
told { 5.instance_eval("def nope = 1") }

p eval("[__FILE__, __LINE__]").then { |f, l| [f.sub(/at .*\//, "at "), l] }
p eval("\n\n[__FILE__, __LINE__]", nil, "some.rb", 10), eval("__LINE__", b, "q", -5)
p eval("__dir__"), eval("__dir__", nil, "a/b.rb")
begin
  eval("\n raise 'oops'", nil, "raised.rb", 7)
rescue => e
  puts e.backtrace[0], e.backtrace.size
end
pr = proc { |q| w = q; binding }
q = pr.(3)
p q.local_variables.first(2), q.eval("[q, w]"), pr.binding.local_variable_defined?(:w)
told { :upcase.to_proc.binding }
adders = 3.times.map { |i| eval("->(n) { n + i }") }
p adders.map { _1.(10) }
3.times { |i| b.eval("total = (total || 0) + #{i}") }
p b.eval("total")
def handler
  raise "a"
rescue => e
  y = 2
  proc { [e.message, y, eval("y + 1")] }
end
h = handler
100.times { |i| [i].map { _1.to_s } }
p h.call
p eval("# frozen_string_literal: true\n'lit'.frozen?"), eval("'lit'.frozen?"), eval("# encoding: iso-8859-1\n'\xE9'".b).encoding
p eval("DATA rescue 'no data'\n__END__\nignored")
eval("BEGIN { p :begin }; p :body")
p eval(""), eval("nil"), eval("# just a comment")
class Conv; def to_str = "x * 2"; end
p eval(Conv.new)
told { eval(5) }
p b.eval("proc { x }").call, eval("lambda { |a, b = 2| [a, b] }").parameters
s = "p(x)"
2.times { eval(s); x += 1 }
