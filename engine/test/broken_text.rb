# Text operations on whole, broken and foreign strings in six encodings.
r = []
["\x80", "a\x80", "\xE3\x81", "あ", "\x81\x82", "é", "a", "\xC3", "\xA9", "\x82", "\x80\x80", "\xF0\x9F\x98\x80", "\x98\x80", ""].product(["UTF-8", "ASCII-8BIT", "EUC-JP", "Shift_JIS", "UTF-16LE", "US-ASCII"]).combination(2) do |(a, e), (b, f)|
  [[a, b, e, f], [b, a, f, e], [a, a, e, e], [a + b.b.force_encoding(a.encoding), b, e, e]].each do |x, y, g, h|
    s, t = x.b.force_encoding(g), y.b.force_encoding(h)
    r << [a, b, e, f].map(&:b) + %i[end_with? start_with? delete_suffix delete_prefix include? index rindex == partition rpartition].map { |m| (z = s.send(m, t); z.is_a?(Array) ? z.map(&:b) : z.is_a?(String) ? z.b : z) rescue $!.class }
  end
end
p r.size, r.hash == r.hash; puts r.map(&:inspect)
W = "䅁a䅁bあA亜\u4142\u0041\u0100".encode("UTF-16LE"); X = %w[䅁 a A あ \u0041 䅂 亜 Āa bあ].map { |t| t.encode("UTF-16LE") }
X.each { |t| p [W.rindex(t), (0..10).map { |i| W.rindex(t, i) }, (-10..-1).map { |i| W.rindex(t, i) }, W.index(t)] }
%w[EUC-JP Shift_JIS GB18030 Big5 UTF-16BE UTF-32LE].each { |e| w = "表ソ能ア申あ表a" ; t = %w[表 ソ a あ 申 \\ 能ア]; w2 = w.encode(e) rescue next; t.each { |x| x = x.encode(e) rescue next; p [e, w2.rindex(x), (0..8).map { |i| w2.rindex(x, i) }, w2.byterindex(x), w2.index(x)] rescue p [e, $!.class] } }
