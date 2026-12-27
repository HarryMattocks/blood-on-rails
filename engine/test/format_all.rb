# `format` over flags, widths, precisions and values, compared with CRuby.
class Num; def to_int = 7; def to_i = 8; def to_f = 1.5; def to_s = "num"; def inspect = "#<num>"; end
ints = [0, 1, -1, 7, -8, 255, -256, 2**31, -2**31, 2**64, -2**64, 10**30, -10**30, 1.9, -1.9, 3r, "0x1f", "12", "-0b11"]
floats = [0.0, -0.0, 1.0, -1.5, 123456.789, 1e-5, 1e20, 1e100, 1.0 / 3, 2.5, 0.5, Float::INFINITY, -Float::INFINITY, Float::NAN, 5, 10**25, 1/3r, "1.5"]
texts = ["", "a", "héé", :sym, nil, true, [1, "a"], 1.5]
flags = ["", "-", "+", " ", "0", "#", "-+", "+0", " 0", "#0", "-#", "#+ ", "-0"]
sizes = ["", "1", "12", ".0", ".3", "12.5", "3.8"]
show = ->(f, v) { format(f, v) rescue "#{$!.class} #{$!.message}" }
{ "dixXobBu" => ints, "feEgGaA" => floats, "sp" => texts }.each do |letters, values|
  letters.each_char do |c|
    flags.each { |g| puts "%#{g}#{c} " + sizes.map { |s| values.map { |v| show["%#{g}#{s}#{c}", v] } }.flatten.join("|") }
  end
end
def try(*a) = p(format(*a))
[["%c", 97], ["%c", "xyz"], ["%5c|%-5c|", "é", 233], ["%c", -1], ["%c", 0x110000], ["%c", nil], ["%c".b, 300], ["%c".encode("US-ASCII"), 200], ["%c".encode("US-ASCII"), 300],
 ["%d"], ["%d", nil], ["%d", "z"], ["%d", Num.new], ["%f", Num.new], ["%s", Num.new], ["%p", Num.new], ["%d", Float::NAN], ["%f", "z"], ["%f", nil], ["%x", []],
 ["%%"], ["%5%"], ["%"], ["%z", 1], ["%-"], ["%.", 1], ["%\n"], ["%\0"], ["% "], ["a%"],
 ["%1$s %2$s %1$s", 1, 2], ["%1$s %s", 1], ["%s %1$s", 1], ["%0$s", 1], ["%3$s", 1], ["%1$1$s", 1], ["%*d|%-*d|%*1$d", 5, 1, 5, 2], ["%*d", -5, 1], ["%2$*1$d", 5, 1], ["%.*f", 2, 1.239], ["%.*f", -2, 1.239],
 ["%<a>d %{b}", { a: 1, b: 2 }], ["%<a>5.1f|%-5{a}|%5<a>s", { a: 1 }], ["%<a>s", {}], ["%<a>s", 1], ["%<a>s %s", { a: 1 }], ["%s %<a>s", { a: 1 }], ["%<a", { a: 1 }], ["%<a><b>s", { a: 1, b: 2 }], ["%{a}", Hash.new { |_, k| k.to_s * 2 }],
 ["%99999999999d", 1], ["%.99999999999d", 1], ["%5 d", 1], ["%.3-d", 1], ["%5.5.5d", 1], ["%55 5d", 1],
 ["%s", "あ".encode("EUC-JP")], ["é%s", "あ".encode("EUC-JP")], ["%s%s", "é", "\xff".b], ["%.2s", "日本語"], ["%6.2s|", "日本語"], ["%s".encode("UTF-16LE"), 1], ["%s", "a".encode("UTF-16LE")]
].each do |a|
  p format(*a)
rescue StandardError => e
  puts "#{a.inspect}: #{e.class} #{e.message}"
end
p "%s %s" % [1, 2], "%s" % nil, "%s" % [[1, 2]], "%p" % [nil], "%<a>s" % { a: 1 }, "%s" % { a: 1 }, ("%s %s" % 1 rescue $!.message)
p format("%s", "a").encoding, format("%d".encode("US-ASCII"), 1).encoding, format("%s".encode("US-ASCII"), "é").encoding, format("%p", nil).frozen?
