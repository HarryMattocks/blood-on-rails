# String: every method, on ASCII, UTF-8, broken and wide text.
def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message}"
end

s = "héllo wörld"
p s.length, s.bytesize, s.reverse, s.upcase, s.swapcase, s.capitalize, "ÉCOLE".downcase, "straße".upcase, "ǆ".capitalize
p s[0], s[1], s[-1], s[1, 3], s[1..3], s[1...-1], s[20], s[11], s[11, 1], s[12, 1], s["wör"], s["x"], s[/w./], s[/(h)(.)/, 2]
p s.index("l"), s.index("l", 4), s.rindex("l"), s.rindex("l", 4), s.byteindex("w"), s.byterindex("l"), s.index("zz"), s.index(/o/), s.index("", 11), s.index("", 12)
try { s.byteindex("l", 2) }
p s.tr("a-y", "b-z"), s.tr("^a-z", "*"), s.tr("lo", ""), "hello".tr("el", "ip"), "hello".tr("a-y", "b-z"), "hello".tr('^l', "é"), "aabbcc".tr_s("ab", "x"), "hello".tr("a\\-z", "*")
try { "hello".tr("z-a", "x") }
try { "hello".tr("é-a", "x") }
p "hello".delete("l", "lo"), "hello".delete("a-k", "^e"), "aaabbb".squeeze, "aaabbb".squeeze("a"), "hello world".count("lo", "o"), "ééa".squeeze, "ééa".count("é")
try { "hello".delete }
try { "hello".count }
p "az".succ, "zz".succ, "a9".succ, "Az".succ, "zZ9".succ, "-9".succ, "1.9.9".succ, "".succ, "***".succ, "<<koala>>".succ, "é".succ, "\xFF".b.succ, "a-".succ, "1.9".succ, "Zz".succ
p "a".upto("e").to_a, "9".upto("11").to_a, "25".upto("5").to_a, "07".upto("11").to_a, "a".upto("e", true).to_a, "aa".upto("ad").to_a, "a".upto("bb").to_a.size
p " \t hi \0\n".strip, "\0 hi".lstrip, " hi \0".rstrip, "hi\r\n".chomp, "hi\n\n".chomp, "hi\r\n\n".chomp(""), "hello".chomp("llo"), "hi\r\n".chop, "é".chop, "x".chomp(nil), "hi\r".chomp, "hi\n".chomp("\n")
p "abc".center(10, "xy"), "abc".ljust(6, "é"), "abc".rjust(2), "é".center(4)
try { "a".center(4, "") }
p "a b  c ".split, "a,b,,c,,".split(","), "a,b,,c,,".split(",", -1), "a,b,c".split(",", 2), "abc".split(""), " a b".split(" "), " a b".split(/ /), "a1b2".split(/\d/), "a1b2".split(/(\d)/), "héé".split("é"), "".split(","), "abc".split("", 2), "a  b".split(" ", 2)
p "a\nb\nc".lines, "a\nb\n".lines(chomp: true), "a\n\n\nb\n".lines(""), "axbxc".lines("x"), "a\r\nb".lines(chomp: true), "a\n\n\nb\n\n".lines("", chomp: true), "abc".each_line(nil).to_a
p s.chars, s.bytes.size, s.codepoints, "e\u0301a\r\nb".grapheme_clusters, "a\r\nb".grapheme_clusters, "👨‍👩‍👧x".grapheme_clusters
p s.partition("o"), s.rpartition("o"), s.partition("zz"), s.rpartition("zz"), s.partition(/w./), s.rpartition(/l/)
p "0x1A".hex, "-0x1A".hex, "zz".hex, "0b11".oct, "0o17".oct, "789".oct, "0x1f".oct, "12abc".to_i, "1_000".to_i, "z".to_i(36), "0b101".to_i(0), "0b101".to_i(2), " 12".to_i, "1__2".to_i, "9" * 30 .to_i
p "99999999999999999999999".to_i, "-0b11".to_i(0)
try { "1".to_i(1) }
p "hello".sum, "é".sum(8), "abc".sum(0), "abc".crypt("ab")
try { "a".crypt("a") }
p "abc\xFFd".scrub, "abc\xFFd".scrub("?"), "a\xE3\x81".scrub { |x| "<#{x.unpack1("H*")}>" }, "ok".scrub
try { "a\xFF".scrub("\xFF") }
p "h\n\e\u0001é\xFF\#{x}#x\#$x".inspect, "é\t\"".dump, "é\t\"".dump.undump, "\u{1F600}".dump, "\xFF\\".b.dump.undump
try { "abc".undump }
try { '"\u{110000}"'.undump }
p "abc" <=> "abd", "a" <=> "ab", "a" <=> 1, "a" == :a, "a".eql?("a"), "É".casecmp("é"), "É".casecmp?("é"), "a".casecmp(1), "ab".casecmp("AC")
p "é" == "é".b, "a" == "a".b, "é".hash == "é".b.hash, "a".hash == "a".b.hash
t = +"hello"
t[0] = "J"; p t
t[1..2] = "é"; p t
t["lo"] = "LO"; p t
t[/L./] = "?"; p t
try { t["zz"] = "x" }
try { t[50] = "x" }
t[-1, 1] = "end"; p t
t.insert(1, "--"); p t
t.insert(-1, "."); p t
try { t.insert(99, "x") }
p t.slice!(0), t.slice!(0..1), t.slice!("end"), t.slice!(/zz/), t
t = +"héllo"
p t.byteslice(1, 2), t.byteslice(2, 1), t.getbyte(1), t.setbyte(0, 72), t, t.bytesplice(0, 1, "XY"), t
try { t.bytesplice(3, 1, "a") }
p t.prepend("a", "b"), t.concat("c", "d"), t.concat(233), t << 0x3042, t.replace("new"), t.clear, t.empty?
try { "abc".b << 256 }
try { "a" * -1 }
try { "a" + 1 }
try { "a" + nil }
try { "é" + "é".encode("UTF-16LE") }
try { "é" + "\xE9".b }
p "a" + "é", ("a".b + "é").encoding, ("é" + "a".b).encoding, ("" + "é".b).encoding, ("".b + "é").encoding
p "abc".start_with?("ab", "x"), "abc".start_with?(/b/), "abc".end_with?("bc"), "é".end_with?("\xA9"), "abc".delete_prefix("a"), "abc".delete_suffix("c"), "abc".delete_prefix("x")
p "hello".sub("l", "L"), "hello".gsub("l", "L"), "hello".sub(/l(.)/, '<\1\0\\\\>'), "hello".gsub(/[el]/, "e" => "3", "l" => 1), "hello".gsub(/l/) { |m| m.upcase + $~.begin(0).to_s }, "hello".gsub("l").to_a, "héé".gsub("", "-"), "abc".gsub(/x*/, "-")
p "hello".gsub(/z/, ""), (+"hello").gsub!(/z/, ""), (+"hello").sub!("l") { "" }, $~, "a.b".gsub(".", "-")
"hello".gsub("l", "L"); p $~, $~.pre_match
p "hello world".scan(/o/), "hello world".scan(/(l)(.)/), "hello".scan("l"), "abc".scan(/x*/)
"hello".scan(/l/) { print $~.begin(0), " " }; puts
p "abc" =~ /c/, "héc" =~ /c/, "abc".match(/b/), "abc".match?("b"), "abc".match(/b/, 2), "abc".match(/b/) { |m| m[0] * 2 }
try { "a" =~ "a" }
try { "abc".freeze << "d" }
try { "abc".freeze.upcase! }
try { "".freeze.strip! }
p (+"abc").upcase!, (+"ABC").upcase!, (+"abc").squeeze!, (+"aabb").squeeze!, (+"abc").tr!("x", "y"), (+"abc").delete!("x"), (+"a ").strip!, (+"a").strip!, (+"a").chomp!, (+"").chop!, (+"ab").succ!, (+"ab").reverse!
p "I".downcase(:turkic), "ß".downcase(:fold), "é".upcase(:ascii)
try { "a".upcase(:fold) }
try { "a".upcase(:x) }
try { "a".upcase(:ascii, :turkic) }
class Sub < String; end
u = Sub.new("abc")
p u.class, u.upcase.class, u[0].class, u.dup.class, (u + "x").class, (u * 2).class, u.to_s.class, u.inspect, u == "abc", u.center(9).class
p String.new, String.new.encoding, String.new("a", encoding: "ascii"), String.new(capacity: 10), String.try_convert(1), String.try_convert("a")
try { String.new(1) }
p (-"abc").equal?(-"abc"), (-"a#{1}").frozen?, (+"abc").frozen?
p "abc".unpack1("a2") if "".respond_to?(:unpack1) && "x".respond_to?(:__never)
p "%05d|%-5s|%+.2f|%x|%#o|%08b|%e|%c|%%|%s" % [42, "é", 3.14159, 255, 8, 5, 12345.678, 233, :sym]
p "%<a>d %{b}" % { a: 1, b: 2 }, "%-+5d|" % 3, "%x" % -255, "%b" % -5, "%o" % -8, "%.3s" % "abcdef", "%5.1f" % 2.25, "%2$s %1$s" % %w[a b], "%*d" % [5, 1], "%-*d|" % [5, 1], "%#x" % 0, "%.0d" % 0, "% d" % 5, "%.10x" % -1, "%010x" % -1, "%+x" % -255, "%s" % nil, "%p" % [nil], "%-10p|" % [:a]
["%d", "%z", "%5", "%", "%1$s %s", "%<a>s", "%{a} %s", "%c", "%.5%", "%5 d", "%.0.1d", "%99999999999d"].each { |f| try { f % ["x"] } }
try { "%<a>s" % { b: 1 } }
try { format("%d", nil) }
try { format("%d", "1x") }

# One object for equal frozen text, and Kernel#String.
frozen = %w[one object].join(" ")
p (-frozen).equal?("one object".freeze), "one object".freeze.equal?(-"one object"), frozen.freeze.equal?(-frozen)
class NoText; undef to_s; end
class OddText; def to_s = 1; end
class Hidden; def respond_to?(name, all = false) = false; end
class Late; def to_str = "str"; def to_s = "s"; end
class Wrong; def to_str = 1; end
[nil, 1, 1.5, :a, "a", [1], NoText.new, OddText.new, Hidden.new, Late.new, Wrong.new].each do |x|
  p String(x), Kernel.String(x)
rescue TypeError => e
  p e.message
end
p String(s = Class.new(String).new("x")).equal?(s), "%s" % Late.new

# A symbol's proc calls public methods only.
class Shy; def go = [self].map(&:hush); protected def hush = 1; end
begin; Shy.new.go; rescue NoMethodError => e; p e.message[/\A.* called/]; end

# Grapheme clusters of broken text.
["\xE3", "a\xE3", "\xE3\x81", "a\xE3\x81b", "a\u0301\xCC", "\xF0\x9F\x98", "\r\xE3", "e\u0301\r\n\u{1F468}\u200D\u{1F469}"].each { |s| p s.grapheme_clusters, s.each_grapheme_cluster.size }
["\x00\xD8", "\x61\x00\x00\xD8", "\x00\xDC\x61\x00", "\x61\x00\x01", "\x3D\xD8\x00\xDE\x01"].each { |s| p s.dup.force_encoding("UTF-16LE").grapheme_clusters }
["\x00\x00\xD8\x00", "\x00\x11\x00\x00\x00\x00\x00a", "\x00\x00\x00a\x01"].each { |s| p s.dup.force_encoding("UTF-32BE").grapheme_clusters }

# Bytes inside a character that only look like a separator, and boundaries in broken text.
s = "\uFF21\uFF22".encode("Shift_JIS")
p s.split("a"), s.lines("a"), s.split("`"), s.index("a"), (s + "x").split("a"), (s + "xax").split("a"), ("a" + s).lines("a"), (s + "a").lines("a"), s.partition("a"), s.split("a", -1), s.split("a", 2)
t = "\xC3\xA9\xFF".dup.force_encoding("EUC-JP")
p t.start_with?("\xC3\xA9".dup.force_encoding("EUC-JP")), t.delete_prefix("\xC3\xA9".dup.force_encoding("US-ASCII"))
w = "".encode("UTF-16LE")
p w.sub("", "[]").encoding, w.sub("", "[\\0]").encoding, w.gsub("", "[\\0]").encoding, w.gsub("", "[]").encoding, w.sub("", "\u00E9\\0").encoding, w.sub("", "x\\").encoding
p "".encode("US-ASCII").sub("", "\\\\").encoding, "\u00E9".sub("\u00E9", "[\\0]"), "a".b.sub("a", "[\\0]").encoding

# What a frozen string looks at first, and lists of methods that leave no singleton class.
s = "hello".freeze
s.methods; s.public_methods(false)
[2.5, -1, 1 << 70, 3, nil].each { |x| s << x rescue puts "#{$!.class}: #{$!.message}" }
[nil, "l"].each { |x| s.sub!(x) { "" } rescue puts "#{$!.class}: #{$!.message}" }

# The order CRuby looks at things in.
["", " ", "+", " +", "a", "- 1"].each { |x| p((x.to_i(1) rescue $!.message)) }
p "abc".tr("a", "UTF-8"), "".tr("a", "UTF-8"), ("abc".tr("a-e", "UTF-8") rescue $!.message), ("abc".tr("^a", "UTF-8") rescue $!.message)
p "h\u00E9".slice!("h".encode("US-ASCII")).encoding, "abc".end_with?(""), ("\xFF".dup.force_encoding("UTF-16BE").byterindex("a") rescue $!.message)
p "\xFFa".upcase(:ascii), ("\xFFa".swapcase(:ascii) rescue $!.message)
class Mine < String; end
m = Mine.new("abc"); f = Mine.new("abc").freeze; i = "abc".dup; i.instance_variable_set(:@a, 1)
p (-m).class, (-m).equal?(m), (-f).equal?(f), (-i).equal?(-"abc"), (-i).instance_variables, (-(+"abc")).equal?(-"abc"), i.frozen?, m.frozen?
fi = "abc".dup; fi.instance_variable_set(:@a, 1); fi.freeze; p (-fi).equal?(fi), (-fi).instance_variables
sg = "abc".dup; def sg.x = 1; p (-sg).equal?("abc".freeze), sg.dup.singleton_methods

# Loops that go eight bytes at a time.
[*0..127].each_slice(1) { |c| x = c.pack("C") * 9; print x.upcase == x.each_char.map(&:upcase).join, x.swapcase == x.each_char.map(&:swapcase).join ? "" : "!" }
puts
t = "aé日\u{1F600}bcdefgh ĳ kLmNoP" * 3
p (0...t.size).map { |i| t[i] } == t.chars, (0..t.size).all? { |i| t[i, 5] == t.each_char.to_a[i, 5].join }, (0..t.size).map { |i| t.index("b", i) }, t.upcase(:ascii), t.swapcase(:ascii), t.capitalize(:ascii), t.size
p "aabbccdd  ee".squeeze, "aabbccdd  ee".squeeze("a-c"), "mississippi".delete("sp"), "mississippi".count("^i"), "abcdefghijk".tr("a-e", "x"), "\xE9\xE9a".dup.force_encoding("ISO-8859-1").squeeze, ("\xFFaa".delete("a") rescue $!.message)
p "Content-Type".casecmp?("content-TYPE"), "ABC".downcase(:fold), :ABC.casecmp?(:abc), "ABCdefGHIjk \u00C9".casecmp?("abcDEFghiJK \u00E9"), "STRASSE".casecmp?("stra\u00DFe")
%i[upcase downcase capitalize swapcase].each { |m| [[], [:ascii], [:turkic], [:lithuanian], [:fold]].each { |o| p((("aZ[`{@9 mixedCASEword".public_send(m, *o)) rescue $!.message)) } }
