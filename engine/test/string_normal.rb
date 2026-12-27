FORMS = %i[nfc nfd nfkc nfkd]
def show(s) = s.dump

# Every character by itself.
(0..0x10).each do |plane|
  text = +""
  (0..0xFFFF).each { |c| c += plane * 0x10000; text << c << "\n" unless (0xD800..0xDFFF) === c }
  puts "#{plane}: #{FORMS.map { |f| n = text.unicode_normalize(f); [n.size, n.sum(48)] }}"
end

# Letters and marks in every order, among them ones that block each other.
parts = "aAeoOuyq\u00c5\u00ea\u01b7\u1ea1\u0308\u0301\u0327\u0323\u0345\u0338\u0342\u031b\u0304\u0313\u05b0\u05bc\u0915\u093c\u09c7\u09be\u09d7\u0dd9\u0dcf\u0dca\u0ddc" \
  "\u1100\u1161\u11a8\uac00\uac01\u1112\u1175\u11c2\u11a7\u3132\ufb01\u2126\u00bd\u1fb7\u03b1\u{1d15e}\u{1d157}\u{1d165}\u{11131}\u{11127}\u{11347}\u{1133e}\u{11357}\u0f71\u0f72\u0f74\u0f73\u0344".chars
seed = 7
bad = []
sums = Hash.new(0)
3000.times do
  s = (0...(seed % 7 + 2)).map { seed = (seed * 1103515245 + 12345) & 0x7fffffff; parts[(seed >> 8) % parts.size] }.join
  FORMS.each do |f|
    n = s.unicode_normalize(f)
    sums[f] = (sums[f] * 31 + n.sum(32) + n.unpack("U*").each_with_index.sum { |c, i| c * (i + 1) } + (s.unicode_normalized?(f) ? 1 : 0)) & 0xffffffffffff
    bad << show(s) unless n.unicode_normalized?(f)
  end
end
p sums, bad.size

def try
  r = yield
  p r, r.encoding
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end
try { "é".unicode_normalize(:nfd) }
try { "é".encode("UTF-16LE").unicode_normalize(:nfd) }
try { "é".encode("GB18030").unicode_normalize }
try { "é".encode("ISO-8859-1").unicode_normalize }
try { "é".encode("ISO-8859-1").unicode_normalized?.to_s }
try { "abc".b.unicode_normalize }
try { "abc".encode("US-ASCII").unicode_normalize(:other) }
try { "abc".unicode_normalize(:other) }
try { "abc".unicode_normalize("nfc") }
try { "\xff".unicode_normalize }
try { "\xff".unicode_normalized?.to_s }
try { +"e\u0301".unicode_normalize! }
try { "e\u0301".freeze.unicode_normalize! }
