# Code made from text that only something unusual holds on to, across collections.
ENV["BOR_CODE_GC"] = "1"
def gc = (3.times { GC.start }; 200.times { |i| eval("q#{i} = #{i}; [q#{i}, \"#{i}\"].map { |z| z }") })
r = []
h = {}; eval('h[:dflt] = Hash.new { |a, k| a[k] = k * 2 }'); gc; r << h[:dflt][21]
eval('def m1(a, b = a + 1, *c, k: b * 2) = [a, b, c, k]'); um = method(:m1).unbind; gc; r << um.bind(self).call(1); undef m1; gc; r << (um.bind(self).call(2) rescue $!.class)
e = eval('[1, 2, 3, 4].each_slice(2)'); en = eval('Enumerator.new { |y| y << 1; y << 2; y << 3 }'); en.next; gc; r << en.next << e.map(&:sum)
f = eval('Fiber.new { |x| y = Fiber.yield(x + 1); Fiber.yield(y * 2); :done }'); r << f.resume(1); gc; r << f.resume(5); gc; r << f.resume
t = eval('Thread.new { Thread.stop; [4, 5].map { |v| v + 1 } }'); sleep 0.05; gc; t.run; r << t.value
o = Object.new; eval('def o.method_missing(n, *a) = n == :zz ? [n, a] : super'); eval('def o.respond_to_missing?(n, p) = n == :zz'); gc; r << o.zz(1) << o.respond_to?(:zz) << o.method(:zz).call(3)
c = eval('Class.new { attr_accessor :v; define_method(:dm) { |x = 7| [x, v] }; alias_method :al, :dm; def self.inherited(k) = (@k ||= []) << k; private def pr = 1 }'); gc; i = c.new; i.v = 3; r << i.al << i.dm(1) << (i.pr rescue $!.class); Class.new(c); gc; r << c.instance_variable_get(:@k).size
begin; eval("def boom\n raise 'x'\nend\nboom", binding, "made.rb", 40); rescue => ex; end; gc; r << ex.backtrace.first(2) << ex.backtrace_locations.first.lineno
b = eval('zz = 9; binding'); gc; r << b.local_variable_get(:zz) << b.eval('zz + 1') << b.source_location.class
s = eval(':upcase.to_proc >> ->(q) { q + "!" }'); cu = eval('->(a, b, c) { a + b + c }.curry'); gc; r << s.call("a") << cu[1][2][3]
at = eval('ObjectSpace::WeakMap.new'); k = Object.new; at[k] = eval('-> { :weak }'); keep = at[k]; gc; r << at[k].call
trap(:USR1, &eval('->(n) { $sig = n }')); gc; Process.kill(:USR1, $$); sleep 0.02; r << $sig.class
ObjectSpace.define_finalizer(Object.new, eval('->(id) { $fin = 1 }')); 3.times { gc }; r << [nil, 1].include?($fin)
m = Module.new; eval('m.module_eval { refine(Integer) { def tw = self * 2 } }'); gc; r << (eval('Module.new { using m; X9 = 4.tw }'); X9 rescue $!.class)
r << catch(:a) { eval('[1].each { gc; throw :a, 5 }') }; x = eval('proc { |v| next v + 1 }'); gc; r << x.(1) << [1, 2].sum(&x) << [3, 1].sort_by(&eval('proc { |v| -v }'))
at_exit(&eval('-> { puts "bye" }')); warn_was = Warning.method(:warn); lz = eval('(1..).lazy.map { |v| v * 3 }.select(&:even?)'); gc; r << lz.first(2)
puts r.map(&:inspect)
