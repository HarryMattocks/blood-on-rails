# IO::Buffer beyond what ruby/spec asks.
def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message}"
end
def plain(text) = text.to_s.gsub(/0x\h{16}/, "0xN")

p IO::Buffer.constants.sort.map { |name| [name, IO::Buffer.const_get(name)] }
b = IO::Buffer.new(20)
puts plain(b.inspect), plain(b)
try { b.get_value("U8", 0) }
s = +"hello"
IO::Buffer.for(s) do |x|
  try { s << "a" }
  try { s.setbyte(0, 1) }
  x.set_string("J")
  p s, x.readonly?, x.external?, x.locked?
end
p s, s.frozen?
s << "!"
p s
z = IO::Buffer.for("frozen".freeze)
p z.readonly?, plain(z)
try { z.set_value(:U8, 0, 1) }
try { b.set_value(:u64, 0, 2**64) }
try { b.set_value(:U8, 0, 2**40) }
try { b.set_value(:U8, 0, -1); b.get_value(:U8, 0) }
try { b.set_value(:f32, 0, "a") }
try { b.set_value(:U8, 0, 1.9); b.get_value(:U8, 0) }
try { b.get_value(:U8, 20) }
try { b & nil }
try { b.copy("a") }
try { b <=> 1 }
try { b.each_byte(1, 3).to_a }
try { b.each_byte.to_a }
try { b.each(:u32).to_a }
try { b.each(:u32, 1, 9).to_a }
try { b.values(5) }
try { b.values(:s16, 2, 3) }
try { b.get_values(:U8, 0) }
try { b.get_values([:U8, :f64], 0) }
try { b.set_values([:U8, :F32], 0, [7, 1.5]) }
try { b.get_values([:U8, :F32], 0) }
try { b.set_values([:U8], 0, []) }
try { b.hexdump(0, 20, 7) }
try { b.hexdump(3, 5, 0) }
try { b.hexdump(30) }
try { IO::Buffer.new(-1) }
try { IO::Buffer.new("a") }
try { b.resize(-1) }
try { IO::Buffer.new(2**62) }
try { IO::Buffer.size_of([:u32, :f64]) }
try { IO::Buffer.size_of(:zz) }
try { plain(IO::Buffer.new(0)) }
try { plain(IO::Buffer.new(4096)) }
try { IO::Buffer.new(300).inspect.lines.size }
try { IO::Buffer.string(4) { |x| x.set_string("abcd") } }
try { IO::Buffer.string(-4) { } }
try { b.dup.size }
c = b.slice(2, 4)
p plain(c), c.valid?
try { c.set_string("wxyz"); b.get_string(0, 8) }
try { b.slice(18, 5) }
try { b.resize(4); [c.valid?, plain(c)] }
try { c.get_value(:U8, 0) }
try { b.locked { b.resize(1) } }
try { b.locked { b.free } } if false
b = IO::Buffer.for("abcdef").dup
m = IO::Buffer.for("\x0f\xf0".b)
try { [b & m, b | m, b ^ m, ~b].map(&:get_string) }
try { b.xor!(m); b.get_string }
try { b.not!.get_string }
try { b.and!(b.slice(0, 2)) }
try { b & IO::Buffer.new(0) }
try { b.clear(65, 1, 2).get_string }
try { t = b.transfer; [b.null?, t.size, plain(b)] }
File.open(__FILE__) do |f|
  r = IO::Buffer.map(f, nil, 0, IO::Buffer::READONLY)
  p r.get_string(0, 12), r.size == File.size(__FILE__), plain(r).sub(/\+\d+/, "+N")
  try { r.set_string("x") }
  r.free
  g = IO::Buffer.new(16)
  p g.read(f, 4), g.get_string(0, 4), g.pread(f, 2, 3, 5), g.get_string(5, 3)
  try { g.read(f, 100) }
end
r, w = IO.pipe
try { [IO::Buffer.for("through a pipe").write(w, 7), w.write("!"), r.readpartial(100)] }
try { IO::Buffer.new(4).read(r, 1) == -Errno::EAGAIN::Errno }
GC.start
100.times { IO::Buffer.new(100_000) }
GC.start
p Process::UID.singleton_methods(false).sort, Process.private_instance_methods(false).include?(:clock_gettime), Signal.private_instance_methods(false).sort
