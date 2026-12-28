# A `return` in a proc of the program's own code when what called it runs in a lambda, a class or a method.
def try(name)
  yield
  p [name, :went_on]
rescue LocalJumpError => e
  p [name, e.message, e.reason]
end
$leave = proc { return }
begin
  lambda { $leave.call }.call
rescue LocalJumpError => e
  p e
end
leave = proc { return }
try(1) { lambda { $leave.call }.call }
try(2) { lambda { class A; $leave.call; end }.call }
try(3) { lambda { A.class_eval { $leave.call } }.call }
try(4) { class A; $leave.call; end }
try(5) { lambda { leave.call }.call }
def m = $leave.call
try(6) { lambda { m }.call }
at_exit { p :end }
try(7) { [1].each { $leave.call } }
p :not_here
