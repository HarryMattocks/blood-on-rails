# What a file defines at its top level, and lists of methods.
def t; end
[1].each { def in_block; end }
begin; raise "x"; rescue; def in_rescue; end; end
def outer; def inner; end; end
outer
public
def open; end
private
def shut; end
public def one; end
public :t
private :t
p %i[t in_block in_rescue outer inner open shut one].map { |m| [m, Object.private_method_defined?(m), Object.public_method_defined?(m)] }
p (1.shut rescue $!.message), 1.respond_to?(:shut), 1.respond_to?(:open)
eval("def ev; end"); p Object.private_method_defined?(:ev)
eval("def ev2; end", TOPLEVEL_BINDING); p Object.private_method_defined?(:ev2)
Class.new { def self.go = [1].each { } ; def m; end; p public_method_defined?(:m) }
p 1.methods.include?(:+), :a.methods.include?(:to_proc), 1.0.public_methods.size > 20, nil.methods.include?(:&), 1.private_methods.include?(:puts), 5.singleton_methods, 5.protected_methods
o = Object.new; def o.x = 1; p o.methods - Object.instance_methods, o.methods(false), o.singleton_methods, o.public_methods(false).include?(:x)
begin; "a" =~ 1; rescue NoMethodError => e; p e.message; end
begin; Object.new =~ /a/; rescue NoMethodError => e; p e.message[0, 40]; end
p nil =~ /a/, :a =~ /a/, (1 !~ /a/ rescue $!.class), Object.method_defined?(:=~), Object.method_defined?(:instance_variable_names)
p method(:t).owner, method(:puts).unbind.class, self.class.private_instance_methods(false).include?(:outer)
