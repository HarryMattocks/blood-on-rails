# Random: the same numbers as CRuby for a seed.
def t
  r = begin
    yield.inspect
  rescue Exception => e
    "#{e.class}: #{e.message}"
  end
  puts r
end

t { Random.new(42).rand }
t { Random.new(42).rand(100) }
t { Random.new(42).seed }
t { r = Random.new(42); 5.times.map { r.rand } }
t { r = Random.new(42); 700.times.map { r.rand(1000) }.sum }
t { r = Random.new(2**100); 5.times.map { r.rand(2**70) } }
t { r = Random.new(-5); [r.seed, r.rand] }
t { r = Random.new(2**32); r.rand }
t { r = Random.new(2**32-1); r.rand }
t { r = Random.new(2**64+3); r.rand(1.5) }
t { r = Random.new(33); r.bytes(10) }
t { r = Random.new(33); r.bytes(0) }
t { r = Random.new(33); r.bytes(-1) }
t { r = Random.new(33); r.bytes("a") }
t { r = Random.new(33); r.rand(1..6) }
t { r = Random.new(33); r.rand(1...6) }
t { r = Random.new(33); r.rand(1.0..6) }
t { r = Random.new(33); r.rand(1.0...6) }
t { r = Random.new(33); r.rand(1r..6r) }
t { r = Random.new(33); r.rand(1r..13r/2) }
t { r = Random.new(33); r.rand(2**70..2**71) }
t { r = Random.new(33); r.rand(1..2**62) }
t { r = Random.new(33); r.rand(2**40) }
t { r = Random.new(33); r.rand(2**62) }
t { r = Random.new(33); r.rand(2**62+1) }
t { r = Random.new(33); r.rand(2**64) }
t { r = Random.new(33); r.rand(nil) }
t { r = Random.new(33); r.rand(0) }
t { r = Random.new(33); r.rand(-1) }
t { r = Random.new(33); r.rand(-1.5) }
t { r = Random.new(33); r.rand(0.0) }
t { r = Random.new(33); r.rand(-Float::MAX..Float::MAX) }
t { r = Random.new(33); r.rand("a") }
t { r = Random.new(33); r.rand("a".."b") }
t { r = Random.new(33); r.rand(1, 2) }
t { r = Random.new(33); r.rand(5r/2) }
t { r = Random.new(33); r.rand(false) }
t { r = Random.new(33); r.rand(1.5..1.5) }
t { r = Random.new(33); r.rand(1.5...1.5) }
t { r = Random.new(33); r.random_number }
t { r = Random.new(33); r.random_number(0) }
t { r = Random.new(33); r.random_number(-3) }
t { r = Random.new(33); r.random_number(7) }
t { r = Random.new(33); r.random_number(nil) }
t { r = Random.new(33); r.random_number("a") }
t { r = Random.new(33); r.random_number(1..3) }
t { srand(5); [rand, rand(10), rand(0), rand(-10), rand(1..3), rand(nil), rand(1.5), rand(2.5), Random.rand, Random.rand(3)] }
t { srand(5); srand(6) }
t { srand(5); Random.seed }
t { srand(5); Random.bytes(3) }
t { srand(5); Random.random_number(5) }
t { srand("a") }
t { srand(nil) }
t { srand(5.7); srand }
t { Random.srand(1, 2) }
t { rand("a") }
t { rand(1, 2) }
t { rand(3...3) }
t { Random.rand(0) }
t { Random.rand(nil) }
t { Random.rand(-1) }
t { Random.new("a") }
t { Random.new(nil) }
t { Random.new(3.7).seed }
t { Random.new(1, 2) }
t { Random.new(1) == Random.new(1) }
t { a = Random.new(1); b = a.dup; a.rand; [a == b, b.rand, a == b] }
t { a = Random.new(1); a.rand; b = a.clone; a.rand == b.rand }
t { Random.new(1).marshal_dump }
t { Random.new(1).send(:marshal_dump)[1..] }
t { Random.new(1).send(:left) }
t { a = Random.new(1); a.rand; a.send(:left) }
t { Random.new(1).send(:state) % 1000007 }
t { a = Random.new(1); b = Random.allocate; b.send(:marshal_load, a.send(:marshal_dump)); b.rand == a.rand }
t { Random.allocate.send(:marshal_load, []) }
t { Random.allocate.send(:marshal_load, 1) }
t { Random.allocate.send(:marshal_load, [1, 700]) }
t { Random.urandom(5).size }
t { Random.urandom(-5) }
t { Random.urandom("a") }
t { Random.ancestors.take(4) }
t { Random.superclass }
t { Random::Base.new }
t { Random.singleton_class.include?(Random::Formatter) }
t { [1,2,3,4,5].shuffle(random: Random.new(1)) }
t { [1,2,3,4,5].shuffle(random: 1) }
t { (1..100).to_a.shuffle(random: Random.new(7)).first(10) }
t { a = [1,2,3]; a.shuffle!(random: Random.new(1)).equal?(a) }
t { [].shuffle }
t { [1].freeze.shuffle! }
t { [1,2,3,4,5].sample(random: Random.new(1)) }
t { (0..13).map { |n| (1..12).to_a.sample(n, random: Random.new(9)) } }
t { (1..3000).to_a.sample(11, random: Random.new(9)) }
t { (1..3000).to_a.sample(30, random: Random.new(9)) }
t { (1..300).to_a.sample(5, random: Random.new(9)) }
t { [1,2,3].sample(-1) }
t { [1,2,3].sample("a") }
t { [1,2,3].sample(nil) }
t { [].sample }
t { [].sample(2) }
t { [1,2].sample(1, 2) }
t { [1,2].sample(foo: 1) }
t { srand(3); [(1..10).to_a.shuffle, (1..10).to_a.sample, (1..10).to_a.sample(3)] }
t { o = Object.new; def o.rand(n) = 0; [1,2,3,4].shuffle(random: o) }
t { o = Object.new; def o.rand(n) = n; [1,2,3,4].shuffle(random: o) }
t { o = Object.new; def o.rand(n) = -1; [1,2,3,4].shuffle(random: o) }
t { o = Object.new; def o.rand(n) = 1.5; [1,2,3,4].sample(2, random: o) }
t { o = Object.new; def o.rand(n) = "a"; [1,2,3,4].sample(2, random: o) }
t { o = Object.new; def o.rand(n) = 0; [1,2,3,4].shuffle!(random: o) }
t { m = Object.new.extend(Random::Formatter); def m.bytes(n) = "\x12\x34\x56\x78\x9a\xbc\xde\xf0"[0, n].b; [m.rand, m.random_number, m.random_number(10), m.rand(1.5), m.rand(1..100), m.random_number(2**40)] }
t { m = Object.new.extend(Random::Formatter); def m.bytes(n) = "a"; m.rand }
t { m = Object.new.extend(Random::Formatter); def m.bytes(n) = "a" * 100; m.rand }
t { m = Object.new.extend(Random::Formatter); def m.bytes(n) = nil; m.rand }
t { m = Object.new.extend(Random::Formatter); def m.bytes(n) = "\x12\x34\x56\x78\x9a\xbc\xde\xf0" * 2; m.rand(2**70) }
t { Class.new(Random).new(3).rand }
t { Class.new(Random).rand.class }
t { Random.new(5).frozen? }
t { Random.new(5).freeze.rand }
t { Random.new(5).instance_variables }

t { [[*1..20].shuffle(random: Random.new(5)), [1].shuffle(random: Random.new(1)), [].shuffle, Random.new(3).then { |r| [[1, 2].shuffle(random: r), r.rand(1000)] }, (srand(4); [*1..10].shuffle), [*1..5].shuffle!(random: Random.new(9)), ([1, 2].freeze.shuffle! rescue $!)] }
t { [method(:rand).arity, Kernel.method(:rand).arity, (rand(1,2) rescue $!), (Kernel.rand(1,2) rescue $!), (Object.new.rand rescue $!.class), (rand("a") rescue $!), srand(5).class, rand, rand(10), rand(-10), rand(0), rand(1.5), rand(1), rand(2**70), rand(1..6), rand(nil), Kernel.rand(100), Kernel.rand, rand(2**40)] }
