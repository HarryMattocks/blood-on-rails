class CapiBase
  def hi(x, y: 1) = "base #{x} #{y}"
end
require "basic.so"
def try
  p yield
rescue => e
  puts "#{e.class}: #{e.message}"
end
B = Basic
try { B::LIMIT }
try { B.add(2, 3) }
try { B.add(2**62, 1) }
try { B.add(2**70, 1) }
try { B.add("2", 1) }
try { B.add(nil, 1) }
try { B.add(1) }
try { B.add(1.9, 1) }
try { B.count(1, :b, "c") }
try { B.all }
try { B.all(1, 2) }
try { B.greet("you") }
try { B.greet("é") }
try { B.greet(1) }
try { B.consts }
try { B.types([nil, true, false, 1, 2**70, 1.5, 1e300, :a, "s", [], {}, 1..2, /a/, "a".match(/a/), Object.new, String, Kernel, 1r, 1i, $stdout, Struct.new(:a).new(1), proc {}, Time.now, Thread.current, StandardError.new, B::Box.new(1), Encoding::UTF_8]) }
try { B.twice { |*a| a } }
try { B.twice }
try { B.bang("oh") }
try { B.bang("a\0b") }
try { B.rescued(-> { 5 }) }
try { B.rescued(-> { raise "x" }) }
begin
  B.rescued(-> { raise Exception, "through" })
rescue Exception => e
  p e
end
log = []
try { B.ensured(-> { 5 }, log) }
try { B.ensured(-> { raise "y" }, log) }
try { catch(:t) { B.ensured(-> { throw :t, 3 }, log) } }
p log
try { B.protect(-> { 5 }) }
try { B.protect(-> { raise IOError }) }
try { B.again(-> { raise IOError, "same" }) }
try { catch(:t) { B.again(-> { throw :t, 4 }) } }
def leave = B.ensured(-> { return 5 }, [])
try { leave }
def out = B.twice { return :left }
try { out }
try { B.over([1, 5, 9], 4) }
try { B.over([1, 5, 9], 40) }
try { B.opts(1, 2) }
try { B.opts(1, 2, 3, 4, 5, k: 6) {} }
try { B.opts(1, { "k" => 6 }) }
try { B.opts(1) }
try { B.shout("héllo") }
try { [B.built, B.built.encoding] }
try { B.flip({ a: 1, "b" => 2 }) }
box = B::Box.new("thing")
try { box.item }
try { [box.hits, box.dup.hits, box.clone.item] }
try { B::Box.allocate.item }
try { B::Box.instance_method(:item).bind(Object.new) }
try { B::Kid.new.hi(1, y: 2) }
try { B::Kid.new.hi(1) }
try { [B.method(:add).arity, B.method(:count).arity, B.method(:all).arity, B.method(:add).owner == B.singleton_class] }
kept = B::Box.new("kept" + "!")
20_000.times { B::Box.new("x" * 20) }
GC.start
try { kept.item }
try { B.any_freed }
nest = ->(n) { n == 0 ? raise("deep") : B.rescued(-> { nest.(n - 1); 1 }) }
try { nest.(5)[1].message }
f = Fiber.new { B.twice { |x| Fiber.yield x; x } }
try { [f.resume, f.resume, f.resume] }
[1.5, -1.5, 0.0, Float::INFINITY, -Float::INFINITY, Float::NAN].each { |x| try { B.floats(x) } }
