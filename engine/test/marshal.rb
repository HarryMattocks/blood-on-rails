# Marshal: the bytes of a dump, what reads back, streams, hooks, and dumps no program would write.
S0 = Struct.new(:a); D0 = Data.define(:x); K0 = Struct.new(:a, :b, keyword_init: true)
class Rsub < Range; end
class Asub < Array; end
class Hsub < Hash; end
class Ssub < String; end
class Xsub < Regexp; end
class U; def initialize() = @a = 1; def marshal_dump() = [@a]; def marshal_load(x) = @a = x; end
class V; def _dump(l) = "é#{l}"; def self._load(s) = s; end
class Vi; def _dump(l) = "a".b.tap { |s| s.instance_variable_set(:@z, 1) }; def self._load(s) = [s, s.instance_variables]; end
class E2 < StandardError; def initialize(a) = (@a = a; super("q")); end
class E3 < StandardError; def initialize(a) = (super("q"); @a = a); end
class E4 < StandardError; def initialize(a) = @a = a; end
class BB < BasicObject; end
module PP; end
module Rk; def self.k(*a) = a.last; singleton_class.send(:ruby2_keywords, :k); end
class Rt; def respond_to?(n, p = false) = n == :marshal_dump ? true : super; def method_missing(n, *a) = n == :marshal_dump ? [5] : super; end
class Rself; def marshal_dump = self.class.new; end
class Dself; def _dump(l) = 3; end
class Rec; def _dump(l) = "x".dup.tap { |s| s.instance_variable_set(:@me, self) }; end
class Grow; def marshal_dump = $grow.instance_variable_set(:@new, 1) && 1; end
class Shrink; def marshal_dump = $grow.remove_instance_variable(:@a) && 1; end
class Apush; def marshal_dump = $arr.push(1) && 1; end
class Hpush; def marshal_dump = $hash[:q] = 1; end
def exc; yield; rescue Exception => e; e; end
def rt(x) = Marshal.load(Marshal.dump(x))
def ob(*v) = Object.new.tap { |o| v.each_slice(2) { |a, b| o.instance_variable_set(a, b) } }
class W; attr_reader :all; def initialize = @all = []; def write(s) = (@all << s.dup; s.bytesize); end
class Wb < W; def binmode = @all << :bin; end
class Rd; def initialize(s) = (@s = s; @i = 0; @l = []); attr_reader :l; def getbyte = (@l << :b; @i += 1; @s.getbyte(@i - 1)); def read(n) = (@l << n; r = @s.byteslice(@i, n); @i += n; r == "" ? nil : r); end
def t
  r = begin
    yield.inspect
  rescue StandardError, NotImplementedError, SystemStackError, NoMemoryError => e
    "#{e.class}: #{e.message.b}"
  end
  puts r.b.gsub(/0x[0-9a-f]{12,16}/, "0xADDR")
end
def d(&b) = t { Marshal.dump(b.call) }
def l(s) = t { x = Marshal.load(s); [x.class, x.inspect[0, 9], x.is_a?(Object) && x.instance_variables] }

d { proc {} }
d { 1.method(:+) }
d { Integer.instance_method(:+) }
d { "a".match(/a/) }
d { STDOUT }
d { Thread.current }
d { Mutex.new }
d { Queue.new }
d { SizedQueue.new(1) }
d { ConditionVariable.new }
d { Fiber.new {} }
d { [1].each }
d { [1].lazy }
d { [1].each + [2] }
d { 1.step(3) }
d { binding }
d { Encoding::UTF_8 }
d { Encoding::Shift_JIS }
d { Encoding::Converter.new("UTF-8", "UTF-16LE") }
d { ObjectSpace::WeakMap.new }
d { ENV }
d { Random }
d { Time.at(0).utc }
d { Time.at(1, 123456789, :nsec, in: "+09:00") }
d { Time.at(1.5r / 7, in: "-02:30") }
d { Time.utc(2900, 1, 1) }
d { Time.utc(1800, 5, 6, 7, 8, 9) }
d { Set[1] }
d { Complex(1, 2) }
d { 3r }
d { 1..2 }
d { ("a"..."b") }
d { (1..) }
d { Rsub.new(1, 2) }
d { Rsub.new(1, 2).tap { |r| r.instance_variable_set(:@q, 1) } }
d { S0.new(1) }
d { S0.new(1).tap { |r| r.instance_variable_set(:@q, 1) } }
d { D0.new(x: 2) }
d { K0.new(a: 1, b: [2]) }
d { Kernel }
d { String }
d { Class.new }
d { Module.new }
d { Class.new.new }
d { Object.new.singleton_class }
d { /a/ }
d { /é/i }
d { /a/n }
d { /a b/mx }
d { Xsub.new("é") }
d { Xsub.new("a") }
d { {}.compare_by_identity }
d { Hsub.new.compare_by_identity }
d { Hash.new(3) }
d { Hash.new {} }
d { Hsub[1, 2] }
d { Asub[1] }
d { Ssub.new("é") }
d { Asub.new.tap { |a| a.instance_variable_set(:@x, a) } }
d { nil }
d { true }
d { false }
d { [0, 1, -1, 122, 123, -123, -124, 255, 256, -256, -257, 65535, 65536, 2**30 - 1, 2**30, -2**30, -2**30 - 1, 2**31, 2**62 - 1, 2**62, -2**62, -2**62 - 1, 2**64, 2**80, -2**80, 2**16, 2**32 - 1] }
d { (y = -0.0; [y, y]) }
d { [1.0, 10.0, 100.0, 123.456, 0.1, 0.001, 0.0001, 0.00001, 1e15, 1e16, 1e17, 1.0e23, 1.234e-7, 5e-324, 1.7976931348623157e308, -2.5, 3.14, 1e100, 123456789.125, 1.0 / 3] }
d { [Float::NAN, Float::INFINITY, -Float::INFINITY] }
d { [:é, :a, "é".encode("EUC-JP").to_sym, "x".encode("UTF-16LE"), :a, :é, "\xff".b.to_sym] }
d { ["a".encode("Shift_JIS"), "b".encode("Shift_JIS"), "c".b, "d".encode("US-ASCII"), "\xff", "é"] }
d { "x".dup.tap { |s| s.instance_variable_set(:@a, 1) } }
d { "x".b.tap { |s| s.instance_variable_set(:@a, 1) } }
d { (a = []; a << a; a) }
d { (h = {}; h[:me] = h; h) }
d { (o = ob; o.instance_variable_set(:@me, o); o) }
d { ob(:@a, 1, :@b, "x", :@c, [:@a]) }
d { (s = "a"; [s, s, "a"]) }
d { Object.new.extend(Comparable, Enumerable) }
d { "a".dup.extend(Comparable) }
d { [1].extend(PP, Comparable) }
d { S0.new(1).extend(PP) }
d { (o = Object.new; o.singleton_class.prepend(PP); o) }
d { (o = Object.new; o.extend(Comparable); o.singleton_class.prepend(PP); o) }
d { (o = Object.new; def o.x = 1; o) }
d { (o = Object.new; o.singleton_class.instance_variable_set(:@a, 1); o) }
d { Object.new.extend(Module.new) }
d { (o = ob; o.singleton_class; o) }
d { Rk.k(b: 2) }
d { [Rk.k(b: 2), {b: 2}] }
d { [u = U.new, u] }
d { [V.new, v = V.new, v] }
d { V.new.tap { |v| v.instance_variable_set(:@a, 1) } }
d { [Vi.new, Vi.new] }
d { Rt.new }
d { Rself.new }
d { Dself.new }
d { Rec.new }
d { BB.new }
d { ($grow = ob(:@a, Grow.new)) }
d { ($grow = ob(:@a, Shrink.new, :@b, 1)) }
d { ($arr = [Apush.new]) }
d { ($hash = {1 => Hpush.new}) }
d { RuntimeError.new }
d { RuntimeError.new("a") }
d { exc { raise "x" } }
d { exc { begin; raise "a"; rescue; raise "b"; end } }
d { exc { raise RuntimeError, "m", ["b:2"] } }
d { exc { raise "x" }.tap { |e| e.set_backtrace(["a:1"]) } }
d { E2.new(1) }
d { E3.new(1) }
d { E4.new(1) }
d { E4.allocate }
d { NameError.new("a", :b, receiver: 1) }
d { NoMethodError.new("a", :b, [1], receiver: 2) }
d { FrozenError.new("f", receiver: 3) }
d { SystemExit.new(true, "m") }
d { StopIteration.new }
d { Errno::ENOENT.new("z") }
d { LoadError.new("a") }
d { exc { nil.foo(1) } }
d { exc { foo } }
d { exc { Foo } }
d { exc { throw :b, 3 } }
d { exc { raise Interrupt } }
d { exc { 1.upto } }

t { [Marshal.dump([[[]]], 4), (Marshal.dump([[[]]], 3) rescue $!), (Marshal.dump("é", 1)), (Marshal.dump([1], 1) rescue $!), (Marshal.dump(1, 0) rescue $!), Marshal.dump([[[]]], -5)] }
t { [Marshal.method(:load).arity, Marshal.method(:dump).arity, Marshal.constants.sort, Marshal.respond_to?(:restore), Marshal.private_instance_methods, Marshal.singleton_methods.sort] }
t { [(Marshal.load(5) rescue $!), (Marshal.dump(1, Object.new) rescue $!), (Marshal.dump(1, nil) rescue $!), (Marshal.dump(1, nil, 1) rescue $!), (Marshal.dump rescue $!), (Marshal.dump(1, 2, 3, 4) rescue $!), (Marshal.load rescue $!)] }
t { w = W.new; [Marshal.dump([1, "a"], w).equal?(w), w.all] }
t { w = Wb.new; Marshal.dump([1, "a"], w, 5); w.all }
t { w = W.new; Marshal.dump(["a" * 5000, "b" * 5000, "c" * 9000, :d], w); w.all.map(&:size) }
t { w = W.new; Marshal.dump((0..5000).to_a, w); w.all.map(&:size) }
t { r = Rd.new(Marshal.dump([1, "abc", { a: [1, 2.5] }, "x" * 20000, :sym])); [Marshal.load(r).inspect.size, r.l] }
t { r = Rd.new(Marshal.dump((0..9000).map(&:to_s))); [Marshal.load(r).size, r.l.tally] }
t { r = Rd.new(Marshal.dump([S0.new(1), S0.new([1, 2, 3]), "z", { 1 => 2, 3 => 4 }])); [Marshal.load(r), r.l] }
t { r = Rd.new(Marshal.dump("abc")[0..-6]); Marshal.load(r) }
t { Marshal.load(Rd.new("\4")) }
t { rt([1, "a", :b, 2.5, nil, true, 2**70, { a: 1, "b" => [] }, 1..2, "a".."b", S0.new(1), D0.new(x: 1), String, Kernel, 3r, 2i, /a/i, /é/, :é]) }
t { [rt(1..2).frozen?, rt(Rsub.new(1, 2)).frozen?, rt(3r).frozen?, rt(D0.new(x: 1)).frozen?, rt(/a/).frozen?, rt("a").frozen?, rt(Rsub.new(1, 2)).class] }
t { [rt(Xsub.new("é")), rt(Xsub.new("é")).class, rt(Xsub.new("a")).encoding, rt(/a/n).options, rt(/é/).encoding, rt(/a/) == /a/, rt(/a/).match?("xa")] }
t { [rt("é").encoding, rt("a".b).encoding, rt("a".encode("Shift_JIS")).encoding, rt(:é).encoding, rt("é".encode("EUC-JP").to_sym).encoding, rt(["x".encode("EUC-JP")] * 2).map(&:encoding), rt("\xff").valid_encoding?] }
t { [rt(Asub[1]).class, rt(Hsub[1, 2]).class, rt(Ssub.new("a")).class, rt(Hsub.new.compare_by_identity).then { |h| [h.class, h.compare_by_identity?] }, rt({}.compare_by_identity).compare_by_identity?, rt(Hash.new(3))[1]] }
t { [Hash.ruby2_keywords_hash?(rt(Rk.k(b: 2))), Hash.ruby2_keywords_hash?(rt({ b: 2 }))] }
t { [rt(Object.new.extend(Comparable, PP)).singleton_class.ancestors[1, 3], rt("a".dup.extend(PP)).singleton_class.include?(PP)] }
t { rt((o = Object.new; o.singleton_class.prepend(PP); o)) }
t { (a = []; a << a; rt(a)).then { |x| x[0].equal?(x) } }
t { (h = {}; h[:me] = h; rt(h)).then { |x| x[:me].equal?(x) } }
t { (s = "a"; rt([s, s])).then { |x| x[0].equal?(x[1]) } }
t { Marshal.load(Marshal.dump([ob(:@a, "x"), S0.new([1]), 1..2, /a/, Object, 1.5]), freeze: true).then { |a| [a.map(&:frozen?), a[0].instance_variable_get(:@a).frozen?, a[1].a.frozen?] } }
t { l = []; Marshal.load(Marshal.dump([1, "a", :b, :b, { c: 2.5 }, nil, true, 2**70, 1..2, S0.new(3), String, 3r, /x/, Time.at(0).utc]), ->(x) { l << x.inspect; x }); l }
t { l = []; s = "q"; r = Marshal.load(Marshal.dump([s, s, [s]]), ->(x) { l << x; x.is_a?(String) ? x.upcase : x }); [l, r] }
t { l = []; u = U.new; Marshal.load(Marshal.dump([u, u, V.new]), ->(x) { l << x.class; x }); l }
t { l = []; Marshal.load(Marshal.dump([S0.new([1]), Object.new.extend(PP), Asub[1]]), proc { |x| l << x.class; x }); l }
t { Marshal.load(Marshal.dump([1, [2]]), ->(x) { x.is_a?(Integer) ? x * 2 : x }) }
t { Marshal.load(Marshal.dump([1, "a"]), ->(x) { x.is_a?(String) ? x.frozen? : x }, freeze: true) }
t { Marshal.load(Marshal.dump(1), 5) }
t { rt(V.new) }
t { rt(Vi.new) }
t { rt(U.new).instance_variable_get(:@a) }
t { rt("x".dup.tap { |s| s.instance_variable_set(:@a, 1) }).instance_variables }
t { rt(Asub.new.tap { |a| a.instance_variable_set(:@x, a) }).then { |a| a.instance_variable_get(:@x).equal?(a) } }
t { rt(Rsub.new(1, 2).tap { |r| r.instance_variable_set(:@q, 1) }).instance_variable_get(:@q) }
t { f = rt(e = exc { raise "x" }); [f.backtrace == e.backtrace, f.instance_variables, f.backtrace_locations, f.message, f.cause, Marshal.dump(f) == Marshal.dump(e)] }
t { f = rt(exc { begin; raise "a"; rescue; raise "b"; end }); [f.cause.message, f.message, f.cause.class, f.cause.cause] }
t { f = rt(E2.new(1)); [f.instance_variables, f.message] }
t { f = rt(exc { nil.foo(1) }); [f.class, f.message, f.name, f.args, (f.receiver rescue $!.message)] }
t { f = rt(SystemExit.new(3)); [f.status, f.success?] }
t { f = rt(exc { raise Errno::ENOENT, "f" }); [f.errno, f.message, f.class] }
t { [rt(Encoding::UTF_8), rt([Encoding::EUC_JP] * 2), Encoding._load("UTF-8"), Encoding::UTF_8._dump] }
t { [rt(Time.at(1, 123456789, :nsec, in: "+09:00")), rt(Time.at(0, 1.5r, in: "UTC")).inspect, rt(Time.at(1r / 3)).to_r, rt(Time.utc(2900)), rt(Time.at(5, in: "+01:00")).utc_offset] }
t { [rt(Set[1, [2]]), rt(Random.new(3)).rand(100), rt(Random.new(3)) == Random.new(3)] }
t { rt(10**400) == 10**400 && rt(-10**400) == -10**400 }
t { [0.1, 1e23, 5e-324, 1.7976931348623157e308, -0.0, 1e16, 123456789012345680.0, Float::INFINITY].all? { |f| rt(f).equal?(f) || rt(f).to_s == f.to_s } }
t { b = []; 3000.times { b = [b] }; n = 0; r = rt(b); (r = r[0]; n += 1) until r.empty?; n }
t { b = []; b << b.dup; b = [b] * 3; rt(b) }
t { [Marshal.load("\4\bIu:\x17NameError::message\6a\6:\6EF"), Marshal.load("\4\7i\0")] }
t { Marshal.load("\4\bo:\vObject\6:\6ai\6").then { |o| [o.instance_variables, Marshal.dump(o)] } }

l("\x04\bo:\bFoo\x00")
l("\x04\bo:\vA::B::C\x00")
l("\x04\bo:\nS0::Q\x00")
l("\x04\bc\x05")
l("\x04\bc\x06#")
l("\x04\bo:\vKernel\x00")
l("\x04\bm\vString")
l("\x04\bc\vKernel")
l("\x04\bM\vKernel")
l("\x04\bIc\vString\x06:\x06@ai\x06")
l("\x04\bIM\vString\x06:\x06@ai\x06")
l("\x04\bo:\vString\x00")
l("\x04\bo:\aS0\x00")
l("\x04\bS:\vString\x00")
l("\x04\bS:\vObject\x00")
l("\x04\bS:\aS0\x00")
l("\x04\bS:\aS0\x06:\x06bi\x06")
l("\x04\bu:\vString\x00")
l("\x04\bU:\vString\x00")
l("\x04\bC:\vString[\x00")
l("\x04\bC:\vObject[\x00")
l("\x04\bC:\vString\"\x00")
l("\x04\bC:\tAsub\"\x00")
l("\x04\bC:\tAsub[\x00")
l("\x04\bC:\tAsub{\x00")
l("\x04\bC:\tAsubi\x06")
l("\x04\bC:\tAsubo:\vObject\x00")
l("\x04\bC:\tRsubo:\nRange\x00")
l("\x04\b@\x06")
l("\x04\b;\x06")
l("\x04\bz")
l("\x04\b[\x06")
l("\x04\b")
l("")
l("\x04")
l("\x03\x00i\x00")
l("\x04\ti\x00")
l("\x04\ai\x00")
l("\x04\bi\x05a")
l("\x04\b\"\xFA")
l("\x04\b[\xFA")
l("\x04\b{\xFA")
l("\x04\b[\x06@\x00")
l("\x04\bU:\rRational[\x06i\x06")
l("\x04\bU:\rRational[\ai\x06i\x00")
l("\x04\bU:\rRational[\ai\x06i\xFA")
l("\x04\bU:\rRational[\ai\ai\t")
l("\x04\bU:\rRational[\ai\x06f\x061")
l("\x04\bU:\fComplex[\x06i\x06")
l("\x04\bU:\fComplex[\ai\x06i\a")
l("\x04\bU:\rRationali\x00")
l("\x04\be:\vString\"\x00")
l("\x04\be:\vStringo:\vObject\x00")
l("\x04\be:\vKernelo:\vObject\x00")
l("\x04\be:\x0FComparablee:\vStringo:\vObject\x00")
l("\x04\be:\x0FComparablee:\vString\"\x00")
l("\x04\bo:\nRange\x00")
l("\x04\bo:\nRange\x06:\texclT")
l("\x04\bo:\nRange\b:\texclF:\nbegini\x06:\bendI\"\x06a\x06:\x06ET")
l("\x04\bo:\nRange\b:\texclF:\nbegini\x06:\bendi\b")
l("\x04\bd:\vString\x00")
l("\x04\bd:\vObject\x00")
l("\x04\bd:\nRange\x00")
l("\x04\bI:\x06\xE9\x06:\x06ET")
l("\x04\bI:\a\xC3\xA9\x06:\x06ET")
l("\x04\bI:\x06a\x06:\x06ET")
l("\x04\bI[\x06i\x06\x06:\x06ET")
l("\x04\bI[\x00\x06:\x06KT")
l("\x04\bI{\x00\x06:\x06KT")
l("\x04\bIi\x06\x06:\a@ai\x06")
l("\x04\bl+\a\x01\x00\x00\x00")
l("\x04\bl-\x06\x01\x00")
l("\x04\bl+\x00")
l("\x04\bl+\xFA")
l("\x04\bl+\n\x00\x00\x00\x00\x00\x00\x00\x00\x01\x00")
l("\x04\bf\t1e99")
l("\x04\bf\bnan")
l("\x04\bf\t-inf")
l("\x04\bf\b-1.")
l("\x04\bf\x00")
l("\x04\bf\x06x")
l("\x04\bf\a.5")
l("\x04\bf\t1e+5")
l("\x04\bf\a+5")
l("\x04\bf\n1.5\x00\xFF")
l("\x04\bf\f0.1\x00\x99\x9A")
l("\x04\bi\t")
l("\x04\b:\x06a")
l("\x04\b/\x06a\x00")
l("\x04\b/\x06(\x00")
l("\x04\b/\a\\g\x00")
l("\x04\b/\b\\\\g\x00")
l("\x04\bI/\a\\w\x00\x06:\x06EF")
l("\x04\bo:\x06a\x00")
l("\x04\bo\"\x06a\x00")
l("\x04\bo;\x00")
l("\x04\boI;\x00")
l("\x04\b[\x06;\x00")
l("\x04\b[\a:\x06a;\x00")
l("\x04\bo:\bA:B\x00")
l("\x04\bo:\rMath::PI\x00")
l("\x04\bi\x06extra")
l("\x04\bo:\fInteger\x00")
l("\x04\bo:\vSymbol\x00")
l("\x04\bo:\x0EThreadxxx\x00")
l("\x04\bo:\vThread\x00")
l("\x04\bo:\x0EComparable\x00")
l("\x04\bI\"\x06a\x06:\rencoding\"\x0EShift_JIS")
l("\x04\bI\"\x06a\x06:\rencoding\"\bzzz")
l("\x04\bI:\x06a\x06:\rencoding\"\nUTF-8")
