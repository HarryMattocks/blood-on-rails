# Encodings and converters, compared with CRuby.
def try(name = nil)
  r = yield
  puts "#{name}#{r.inspect}"
rescue StandardError, NotImplementedError => e
  puts "#{name}#{e.class}: #{e.message}"
end

# The way between every two encodings.
sum = 0
none = 0
Encoding.list.each do |a|
  Encoding.list.each do |b|
    path = Encoding::Converter.search_convpath(a, b)
    path.flatten.each { |e| e.to_s.each_byte { |c| sum = (sum * 31 + c) & 0xffffffffffff } }
  rescue Encoding::ConverterNotFoundError => e
    none += 1
    e.message.each_byte { |c| sum = (sum * 31 + c) & 0xffffffffffff }
  end
end
p sum, none

# Every character of the smaller encodings, there and back.
Encoding.list.each do |e|
  next if e.dummy? || !e.ascii_compatible? || e.name =~ /\A(UTF|CESU|UTF8)/
  bytes = (128..255).map { |c| c.chr.force_encoding(e) }
  good = bytes.map { |c| c.encode("UTF-8") rescue $!.class.name[0, 12] }
  back = good.map { |c| c.encode(e).ord rescue $!.class.name[0, 12] }
  puts "#{e}: #{good.join.sum(32)} #{back.inspect.sum(32)}"
end

text = "aé€日本語あ\u{1f600}<&\">\r\n\n\rz"
broken = "a\xffb\xe3\x81c"
%w[UTF-16 UTF-16LE UTF-32BE UTF-8 US-ASCII ISO-8859-1 ISO-8859-15 Windows-1252 Shift_JIS EUC-JP ISO-2022-JP Windows-31J GB18030 Big5 EUC-KR UTF-7 KOI8-R IBM437 ASCII-8BIT nope].each do |to|
  try("#{to} plain ") { text.encode(to) }
  try("#{to} replace ") { text.encode(to, undef: :replace) }
  try("#{to} replace with ") { text.encode(to, undef: :replace, invalid: :replace, replace: "[?]") }
  try("#{to} fallback hash ") { text.encode(to, fallback: { "é" => "e", "€" => "E", "日" => "x" }) }
  try("#{to} fallback proc ") { text.encode(to, fallback: ->(c) { "<#{c.ord.to_s(16)}>" }) }
  try("#{to} xml ") { text.encode(to, xml: :text) }
  try("#{to} attr ") { text.encode(to, xml: :attr) }
  try("#{to} crlf ") { text.encode(to, undef: :replace, crlf_newline: true) }
  try("#{to} cr ") { text.encode(to, undef: :replace, newline: :cr) }
  try("#{to} universal ") { text.encode(to, undef: :replace, universal_newline: true) }
  try("#{to} broken ") { broken.encode(to) }
  try("#{to} broken replace ") { broken.encode(to, invalid: :replace) }
  try("#{to} from sjis ") { "\x82\xA0\x82".dup.force_encoding("Shift_JIS").encode(to, invalid: :replace, undef: :replace) }
  try("#{to} from latin ") { "\xE9".encode(to, "ISO-8859-1") }
end
try { "a".encode("UTF-8", xml: :other) }
try { "a".encode("UTF-8", newline: :other) }
try { "a".encode("UTF-8", newline: 1) }
try { "a".encode("UTF-8", invalid: :other) }
try { "a".encode(nil) }
try { "a".encode(1) }
try { "é".freeze.encode!("UTF-16LE") }
try { (+"é").encode!("ISO-8859-1") }

# A converter fed piece by piece.
ec = Encoding::Converter.new("UTF-8", "ISO-2022-JP")
try { [ec.convert("日"), ec.convert("本"), ec.finish] }
ec = Encoding::Converter.new("EUC-JP", "UTF-8")
try { [ec.convert("\xa4"), ec.convert("\xa2"), ec.finish] }
try { ec.inspect }
ec = Encoding::Converter.new("UTF-8", "EUC-JP", universal_newline: true)
try { ec.convpath }
[4, 1, 20].each do |size|
  ec = Encoding::Converter.new("UTF-8", "UTF-16LE")
  src = +"a\u3042\xffb\xe3"
  5.times { dst = +""; r = ec.primitive_convert(src, dst, nil, size); p [r, dst, src, ec.primitive_errinfo, ec.last_error&.message] }
end
ec = Encoding::Converter.new("UTF-8", "ISO-8859-1", undef: :replace)
try { ec.replacement }
try { ec.replacement = "é"; [ec.convert("a日"), ec.replacement] }
try { ec.replacement = "日" }
ec = Encoding::Converter.new("UTF-8", "EUC-JP")
try { dst = +""; [ec.primitive_convert(+"abc\u{fe}def", dst), ec.insert_output("?"), ec.primitive_convert(+"x", dst), dst] }
ec = Encoding::Converter.new("UTF-16LE", "ISO-8859-1")
try { src = "\x00\xd8\x61\x00".dup; [ec.primitive_convert(src, +""), ec.primitive_errinfo, ec.putback, ec.putback, src] }
try { Encoding::Converter.new("UTF-8", "nope") }
try { Encoding::Converter.new("", "", xml: :text).convert("<") }
try { Encoding::Converter.new([["UTF-8", "EUC-JP"], "crlf_newline"]).convert("あ\n") }
try { Encoding::Converter.new([]) }
try { Encoding::Converter.asciicompat_encoding("ISO-2022-JP") }
try { Encoding::Converter.asciicompat_encoding("UTF-8") }
try { Encoding::Converter.new("UTF-8", "EUC-JP") == Encoding::Converter.new("UTF-8", "EUC-JP") }
begin
  "日".encode("ISO-8859-1")
rescue => e
  p e.error_char, e.source_encoding, e.destination_encoding, e.source_encoding_name, e.destination_encoding_name
end
begin
  "\xe3\x81a".encode("UTF-16LE")
rescue => e
  p e.error_bytes, e.readagain_bytes, e.incomplete_input?
end

# Broken wide text with a decorator, and names given by an object.
begin; "\x00\xD8a\x00".dup.force_encoding("UTF-16LE").encode("UTF-16", crlf_newline: true); rescue => e; p e.message, e.source_encoding_name; end
begin; "a".dup.force_encoding(Class.new { def to_str = "zip"; def to_s = "a thing" }.new); rescue => e; p e.message; end
p Encoding.name_list.size, Encoding.name_list.last(4), Encoding.locale_charmap, Encoding.find("locale"), Encoding.default_external
begin; "h\u00E9".encode("UTF-16LE").sub("\u00E9".encode("UTF-16LE"), "[\\0]"); rescue => e; p e.message; end
p "h\u00E9".encode("UTF-16LE").sub("\u00E9".encode("UTF-16LE"), "\\0\\0")
