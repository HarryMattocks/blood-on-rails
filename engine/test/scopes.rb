# What CRuby's own tests asked for: lines below zero, `using` in a binding, SCRIPT_LINES__, `alias foo foo`.
def z; yield; rescue Exception => e; p e.class, e.message; end
o = Object.new
o.instance_eval("def t(e = false);raise if e; __LINE__;end", "test", -100)
z { p o.t }
z { p o.method(:t).source_location[1] }
z { begin; o.t(true); rescue => e; p e.backtrace_locations.first.lineno, e.backtrace; end }
z { p o.method(:t).to_proc.source_location }
z { eval("begin; 3; ensure 5; end and self") ; p 3 }
z { p eval("def q2; (return 1) && 2; end") }
z { p eval("def q3; x = (begin; return; end); end") }
def a1 = :old
class K1; def foo = 1; alias foo foo; def foo = 2; end
$VERBOSE = true
class K2; def foo = 1; alias foo foo; def foo = 2; end
class K3; def foo = 1; def foo = 2; end
$VERBOSE = false
z { eval("def m1; END { }; end") }
begin; Class.new { alias nope nada }; rescue NameError => e; puts e.backtrace; end
begin; Class.new { undef nada }; rescue NameError => e; puts e.backtrace; end
m = Module.new { refine(String) { def upcase = reverse } }
b = binding
z { p "ab".upcase; p eval("using m; 'ab'.upcase", b), eval("'ab'.upcase", b), "ab".upcase }
SCRIPT_LINES__ = {}
File.write("/tmp/bor_sl.rb", "a = 1\nb = 2"); load "/tmp/bor_sl.rb"
p SCRIPT_LINES__; eval("1\n2", nil, "evv"); p SCRIPT_LINES__.keys
p [caller(5, 0), caller(500), caller(500, 0), caller(0, 0), caller(1, 0)]
File.delete("/tmp/bor_sl.rb")
