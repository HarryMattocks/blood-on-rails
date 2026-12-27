# TracePoint, set_trace_func and trace_var.
def foo(a, b = 2)
  x = a + b
  return x if x > 100
  [x].each do |y|
    y.to_s
  end
  x
end
class K
  def self.go = :go
  attr_reader :q
  def initialize; @q = 1; end
end
log = []
t = TracePoint.new(:line, :call, :return, :b_call, :b_return, :class, :end, :raise, :rescue) { |tp| log << [tp.event, tp.lineno, tp.method_id, tp.defined_class] if tp.path == __FILE__ }
p t.enabled?, t.enable, t.enabled?, t.inspect
foo(1)
begin
  foo(200)
  raise "x"
rescue => e
  e.message
end
begin; Integer("zz"); rescue ArgumentError; end
K.go
K.new.q
class K
  Z = 1
end
i = 0
while i < 3
  i += 1
end
while i < 6 do i += 1 end
def gives = [1, 2].each { |v| return v }
gives
def ens
  yield
ensure
  :done
end
[1, 2].each { |n| ens { next n } }
catch(:out) { throw :out }
case i
when 1 then 2
when 6
  3
end
r = eval("1 + 1\n2")
def deep(n) = n.zero? ? 0 : deep(n - 1)
deep(3)
p t.disable, t.enabled?, t.disable
log.each { |l| p l }

log = []
t = TracePoint.new(:c_call, :c_return) { |tp| log << [tp.event, tp.lineno, tp.method_id, tp.callee_id, tp.defined_class, tp.event == :c_return ? tp.return_value : tp.parameters] }
t.enable do
  [3, 1].sort
  "ab".upcase
  1 + 2
  Object.new.nil?
  [1].map { |v| v.succ }
end
log.each { |l| p l.map { |x| x.is_a?(Object) && x.class == Object ? :object : x } }

seen = []
trace = TracePoint.new(:return) { |tp| tp.path == __FILE__ and seen << [tp.return_value, tp.binding.local_variables, tp.self.equal?(self), tp.parameters] }
trace.enable { foo(5); deep(1) }
p seen
only = []
aimed = TracePoint.new(:line) { |tp| only << tp.lineno }
aimed.enable(target: method(:foo)) { foo(1); deep(1) }
p only
only.clear
aimed.enable(target: method(:foo), target_line: 6) { foo(1) }
p only
[-> { aimed.enable(target: 5) {} }, -> { aimed.enable(target_line: 5) {} }, -> { TracePoint.new(:nope) {} }, -> { TracePoint.new(:line) }, -> { aimed.lineno },
 -> { TracePoint.new(:line) { |tp| tp.return_value }.enable { 1 } }, -> { TracePoint.allow_reentry {} }].each do |f|
  f.call
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end
def boom = raise(TypeError, "in here")
errs = []
TracePoint.new(:raise) { |tp| errs << [tp.raised_exception.message, tp.method_id, tp.lineno] }.enable { boom rescue 1; Integer("q") rescue 2 }
p errs
order = []
a = TracePoint.new(:call) { |tp| order << :a if tp.path == __FILE__ }
b = TracePoint.new(:call) { |tp| order << :b if tp.path == __FILE__ }
a.enable { b.enable { deep(0) } }
p order
threads = []
TracePoint.new(:thread_begin, :thread_end) { |tp| threads << tp.event }.enable(target_thread: nil) { Thread.new {}.join }
p threads
scripts = []
TracePoint.new(:script_compiled) { |tp| scripts << tp.eval_script }.enable { eval("5 * 5") }
p scripts

calls = []
set_trace_func proc { |event, file, line, id, bind, klass| calls << [event, line, id, bind.class, klass] if event !~ /^c-/ && file == __FILE__ }
foo(3)
set_trace_func(nil)
calls.each { |c| p c }

trace_var(:$watched) { |v| puts "now #{v.inspect}" }
trace_var(:$watched, "puts 'text'")
$watched = 5
$watched = nil
p untrace_var(:$watched).size
$watched = 6
begin
  untrace_var(:$never_seen_here)
rescue NameError => e
  puts e.message
end
def a1(x, y = 1, k: x.to_s) = 1
l1 = ->(x, y = 2, k: 3) { 5 }
t1 = TracePoint.new(:call, :b_call) { |tp| p [tp.event, tp.lineno, %i[x y k].map { |v| tp.binding.local_variable_get(v) }] if tp.binding.local_variable_defined?(:x) }
t1.enable { a1(1); a1(1, 2); a1(1, 2, k: 3); l1.(1); l1.(1, 2, k: 4) }

# Methods made of blocks, break, and what built-in methods call on the way.
list = []
c = Class.new { define_method(:z) { |a, b = 3|
  1 }
  def w = 1 }
t = TracePoint.new(:call, :b_call, :b_return, :return, :line, :c_call) { |tp| list << [tp.event, tp.lineno, tp.method_id, tp.callee_id, tp.defined_class == c, (tp.return_value if %i[return b_return].include?(tp.event))] }
o = c.new
t.enable { o.z(1); [1].each { |x| x }; o.define_singleton_method(:y, &proc { 5 }); o.y; o.w }
list.each { |x| p x }; list.clear
t = TracePoint.new(:call, :b_call, :b_return, :return, :line) { |tp| list << [tp.event, tp.lineno, tp.method_id] }
t.enable(target: o.method(:z)) { o.z(1) }
p list; list.clear
class D; define_method(:q) { return 3 }; define_method(:r) { raise "x" }; end
t.enable { D.new.q; D.new.r rescue 0 }
p list
def aa(x) = x.foo
def bb(x) = x + 1
def cc
  begin; 1; rescue; 2; end
end
def dd; end
%i[line raise c_call c_return rescue call return b_call class].each { |e| %i[aa bb cc dd].each { |m| print e, " ", m, " "; p((TracePoint.new(e) {}.enable(target: method(m)) {} rescue $!.message)) } }
