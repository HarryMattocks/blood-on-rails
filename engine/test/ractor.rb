# Ractors, and what may be shared between them.
$VERBOSE = nil
try = lambda do |&block|
  p block.call
rescue Exception => e
  puts "#{e.class}: #{e.message.gsub(/0x\h+/, "XX")}#{" (cause #{e.cause.inspect})" if e.cause}"
end
p Ractor.current.inspect, Ractor.count, Ractor.main.equal?(Ractor.current), Ractor.current.name
Ractor.current[:a] = 1
p Ractor.current["a"], Ractor.current[:b]

r = Ractor.new(1, [2, "x"], name: "adder") { |a, (b, c)| [a + b, c, name, self.class, Ractor.count] }
p r.name, r.take
p r.inspect.sub(/ \S*ractor.rb/, "")
try.() { r.take }
try.() { r.send(1) }

echo = Ractor.new do
  while (m = Ractor.receive) != :stop
    Ractor.yield([m, m.object_id])
  end
  :done
end
text = "abc"
echo << text
back, id = echo.take
p back, id == text.object_id
echo.send(:sym).send(:stop)
p echo.take[0], echo.take

s = +"moved"
mover = Ractor.new { receive }
mover.send(s, move: true)
p mover.take
try.() { s.size }
try.() { s == 1 }

a = 1
try.() { Ractor.new { a } }
try.() { Ractor.new { a = 2 } }
def yielder = Ractor.new { yield }
try.() { yielder {} }
try.() { Ractor.new }
try.() { Ractor.new(name: 5) {} }

bad = Ractor.new { Thread.current.report_on_exception = false; raise "inside" }
begin
  bad.take
rescue Ractor::RemoteError => e
  p e.message, e.cause, e.ractor.equal?(bad)
end

rs = 3.times.map { |i| Ractor.new(i) { |x| x * 10 } }
out = []
until rs.empty?
  from, value = Ractor.select(*rs)
  rs.delete(from)
  out << value
end
p out.sort

picky = Ractor.new { [Ractor.receive_if { |m| m.is_a?(String) }, Ractor.receive, Ractor.receive] }
picky << 1 << "s" << 2
p picky.take
closed = Ractor.new { Ractor.receive }
p closed.close_incoming, closed.close_incoming
begin
  closed.take
rescue Ractor::RemoteError => e
  p e.cause.class, e.cause.message
end
$stderr = $stdout.class.new(IO.sysopen("/dev/null", "w"))

# What may be shared.
p [1, :a, nil, "x".freeze, +"x", [1].freeze, ["x".freeze].freeze, [+"x"].freeze, {}.freeze, { a: [] }.freeze, Object, Object.new, Object.new.freeze, 1.5, 1r, 2**70,
  (1..2), ("a".."b"), /a/, Ractor.current, proc {}, method(:p).freeze, Struct.new(:a).new(1).freeze].map { |o| Ractor.shareable?(o) }
deep = { "k" => [+"v", { z: [1, +"w"] }], s: Struct.new(:q).new(+"e") }
p Ractor.make_shareable(deep).equal?(deep), deep.frozen?, deep["k"][1][:z][1].frozen?, deep[:s].q.frozen?, Ractor.shareable?(deep)
orig = [+"a", [+"b"]]
copy = Ractor.make_shareable(orig, copy: true)
p copy, copy.frozen?, orig.frozen?, orig[1].frozen?, copy[1].frozen?
loop1 = []
loop1 << loop1
p Ractor.make_shareable(loop1).frozen?, Ractor.shareable?(loop1)
try.() { Ractor.make_shareable(Thread.current) }
try.() { Ractor.make_shareable([Mutex.new]).size }
class Slack; def freeze = self; end
try.() { Ractor.make_shareable(Slack.new) }

count = 5
word = [1]
pr = nil.instance_exec { proc { count + 1 } }
p Ractor.shareable?(pr), Ractor.make_shareable(pr).call, Ractor.shareable?(pr)
count = 100
p pr.call
try.() { Ractor.make_shareable(nil.instance_exec { proc { word } }) }
try.() { Ractor.make_shareable(nil.instance_exec { proc { word = 1 } }) }
try.() { Ractor.make_shareable(Object.new.instance_exec { proc { 1 } }) }

# shareable_constant_value: literal
LIT = [1, "a", { b: ["c"] }]
p Ractor.shareable?(LIT)
begin
  VAL = Object.new
rescue Ractor::IsolationError => e
  p e.message
end
# shareable_constant_value: experimental_everything
EVERY = [Object.new, [+"z"]]
p Ractor.shareable?(EVERY)
src = [+"q"]
# shareable_constant_value: experimental_copy
COPY = src
p Ractor.shareable?(COPY), src.frozen?
# shareable_constant_value: none
NONE = [+"n"]
p NONE.frozen?
