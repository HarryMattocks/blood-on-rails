# Array#pack and String#unpack.
def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message}"
end
ints = [0, 1, -1, 127, 128, 255, 256, 65535, -32768, 2**31, 2**32 - 1, -2**31, 2**62, 2**63, 2**64 - 1, -2**63, 2**70 + 5]
%w[c C s S i I l L q Q j J n N v V s< S> l_ L! q> Q< i! j> S_ l!>].each do |d|
  s = ints.pack("#{d}*")
  p d, s, s.unpack("#{d}*"), s.encoding
end
floats = [0.0, -0.0, 1.5, 1e300, -2.25, Float::INFINITY, Float::NAN, 3, 2r]
%w[f F e g d D E G].each { |d| s = floats.pack("#{d}*"); p d, s, s.unpack("#{d}*") }
p ["abc", "de", "f"].pack("A5a4Z*"), ["abc"].pack("A"), ["abc"].pack("Z2"), ["abc"].pack("a*x2"), [nil].pack("a3"), ["abc"].pack("A0")
%w[B b H h].each { |d| ["", "3", "10110", "abcdef01", "zZ9"].each { |t| p [t].pack("#{d}*"), [t].pack(d), [t].pack("#{d}12"), [t].pack("#{d}5"), t.unpack("#{d}*"), t.unpack(d), t.unpack("#{d}9") } }
p [1, 2].pack("Cx3C"), [1, 2].pack("CCX"), [1, 2, 3].pack("C@4CXC"), [1].pack("@3C"), [1, 2].pack("CC@1")
p [0x20AC, 65, 0x7FFFFFFF, 0x10FFFF].pack("U*"), [65].pack("U").encoding, [65, 66].pack("CU").encoding, [65, 66].pack("UC").encoding, [].pack("").encoding, ["a"].pack("m").encoding
p "€A".unpack("U*"), "\xF0\x90\x80\x80".b.unpack("U*")
["\xC0\x80", "\xE2\x82", "\x80", "\xFF", "\xE2A\x82"].each { |s| try { s.unpack("U*") } }
long = (0..255).to_a.pack("C*")
p [long].pack("m"), [long].pack("m0"), [long].pack("m30"), [long].pack("u"), [long].pack("u99"), [long].pack("M"), ["a b \t\nc=d "].pack("M"), ["é" * 40].pack("M10"), ["ab"].pack("m"), ["a"].pack("m0"), [""].pack("m"), [""].pack("u"), [12].pack("M")
p [long].pack("m").unpack1("m") == long, [long].pack("m0").unpack1("m0") == long, [long].pack("u").unpack1("u") == long, [long].pack("M").unpack1("M") == long
p "YQ".unpack("m"), "Y Q = =".unpack("m"), "=YWJj".unpack("m"), "YWJ".unpack("m"), "YWJjZ".unpack("m"), "a=3D=\nb=\r\nc=zz".unpack("M"), "a=".unpack("M"), "#86)C\n".unpack("u"), "".unpack("m")
["YQ", "YR==", "YQ==a", "Y===", "YWJ=", "YWK=", "YWJj", "Y Q=", "\nYQ=="].each { |s| try { s.unpack("m0") } }
p [1, 300, 2**70, 0].pack("w*"), [1, 300, 2**70, 0].pack("w*").unpack("w*"), "\x81".b.unpack("w")
p "abc  \0".unpack("A*"), "abc\0def".unpack("Z*a"), "abc\0def".unpack("Z5a"), "abc".unpack("a2 a2 a2"), "abcd".unpack("a@0a x X a"), "abc".unpack("C2x@0C*"), "ab".unpack("s2"), "ab".unpack("l"), "abc".unpack("s*"), "".unpack("C"), "abcd".unpack("a # note\n a")
p "abc".unpack1("@1a"), "abc".unpack1("a", offset: 2), "abc".unpack("a*", offset: 1), "abc".unpack1("C*"), "".unpack1("C"), "abc".unpack1("x")
"abc".unpack("C*") { |x| print x, " " }; puts
["abc"].each { |s| try { s.unpack("a", offset: 4) }; try { s.unpack("a", offset: -1) }; try { s.unpack("@4") }; try { s.unpack("X") }; try { s.unpack("x4") } }
try { [1].pack("CC") }
try { [1].pack("X") }
try { ["a"].pack("C") }
try { [nil].pack("N") }
try { ["a"].pack("d") }
try { [nil].pack("d") }
try { [1].pack("a") }
try { [-1].pack("U") }
try { [-1].pack("w") }
try { [1].pack("y") }
try { [1].pack("C\u00e9") }
try { [1].pack("\x01") }
try { [1].pack("a_") }
try { [1].pack("n<") }
try { [1].pack("s<>") }
try { [1].pack("%") }
try { "a".unpack("%") }
try { "a".unpack("R") }
try { [1].pack("C99999999999999999999") }
try { [1].pack(1) }
try { [1].pack("C", buffer: 1) }
try { [1].pack("C", buffer: "a".freeze) }
b = +"abc"
p [1].pack("C", buffer: b).equal?(b), b, [1].pack("@6C", buffer: b), [65].pack("@1C", buffer: b), b.encoding, [nil].pack("p"), "\0" * 8 .then { 1 }
p ("\0" * 8).unpack("p"), ("\0" * 8).unpack("P")
class Whole; def to_int = 7; end
class Text; def to_str = "txt"; def to_s = "s"; end
p [Whole.new].pack("C"), [Text.new].pack("a*"), [Text.new].pack("M"), [Text.new].pack("m"), [1.9].pack("C")
p(("".unpack("@") rescue $!.message), "abc".unpack("@a"), "abc".unpack("@"))
[nil, 1e300, Float::NAN, 1 << 70].each { |x| [x].pack("U") rescue puts "#{$!.class}: #{$!.message}" }
packed = ["hello", nil, "you"].pack("p*")
p packed.size, packed.unpack("p*"), packed.dup.unpack("p3"), packed.unpack1("p"), ["hello"].pack("P3").unpack("P3 "), [nil].pack("P")
p((packed.to_sym.to_s.unpack("p") rescue $!.message), (([1].pack("Q") << packed).unpack("p") rescue $!.message), (["ab"].pack("P3") rescue $!.message))
got = []
p "ab".unpack("C3") { |x| got << x }, got
