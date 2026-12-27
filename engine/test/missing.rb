# Methods that are not there, how they were called, and errors on the way out.
def go(x) = x.each_entry { |a| p a }
a = Object.new
def a.each_entry = yield(1)
b = Object.new
def b.each_entry = yield(2)
go(a); go(b)
begin; go(Object.new); rescue NoMethodError => e; p e.name; end

quiet = Class.new { def method_missing(*) = super }.new
def tell = yield
[-> { quiet.instance_eval("foo") }, -> { quiet.instance_eval("foo()") }, -> { quiet.foo }, -> { quiet.public_send(:foo, 1) }, -> { quiet.send(:foo, 1) },
 -> { quiet.puts }, -> { Object.new.foo(2) }, -> { Object.new.instance_eval { foo(2) } }, -> { Object.new.instance_eval { foo } }].each do |f|
  f.call
rescue NameError => e
  p [e.class, e.name, e.message[/\A[^`]*/], *(NoMethodError === e ? [e.args, e.private_call?] : e.local_variables.sort.first(3))]
end
p NoMethodError.new("m", :x).args

def jump
  lambda do
    next
  rescue
    p :bad
  ensure
    raise "from ensure"
  end.call
rescue => e
  p e
end
jump
def looped
  flag = true
  while flag
    flag = false
    begin
      next
    rescue
      p :bad
    ensure
      raise "from the loop"
    end
  end
rescue => e
  p e
end
looped

frozen = ArgumentError.new("foo").freeze
begin; raise frozen, cause: RuntimeError.new("bar"); rescue => e; p e, e.equal?(frozen), e.cause, e.backtrace; end
def need(x:, y:, z: 1) = nil
begin; need(3); rescue ArgumentError => e; p e.message; end
begin; proc { |a:| a }.call; rescue ArgumentError => e; p e.message; end
begin; proc { |a:| a }.call(a: 1, b: 2); rescue ArgumentError => e; p e.message; end
begin; eval("raise(#{(0...140000).to_a.join(", ")})"); rescue SystemStackError => e; p e.message; end

class Missing; def method_missing(name, *args) = [name, args]; end
p [Missing.new].dig(0, 1, 2)
begin; [Object.new].dig(0, 1); rescue TypeError => e; p e.message; end
g = Enumerator::Generator.new { |y, *rest, **opts| [rest, opts] }
p g.each(1, a: 2)
p Enumerator::Generator.new { |y| y.yield(1, k: 2) }.each { |x, k:| p [x, k] }

# A copied class looks in the copy.
class Original
  NAME = :original
  @@shared = :old
  def name = NAME
  def shared = @@shared
  def shared=(x)
    @@shared = x
  end
end
Copy = Original.clone
Copy.send(:remove_const, :NAME)
Copy::NAME = :copy
Copy.new.shared = :new
p Copy.new.name, Original.new.name, Copy.new.shared, Original.new.shared
m = Module.new { class_variable_set(:@@v, 1) }.freeze
c = Class.new { include m }
begin; c.class_variable_set(:@@v, 2); rescue FrozenError => e; p e.class; end
c = Class.new
c.extend(Module.new { class_variable_set(:@@of_module, 1) })
c.class_variable_set(:@@of_class, 1)
p c.singleton_class.class_variables

$stderr = $stdout
$DEBUG = true
begin; raise "loud"; rescue; end
begin; Integer("x"); rescue ArgumentError; end
$DEBUG = false
at_exit { p $! }
at_exit { raise "late" }
END { return }
