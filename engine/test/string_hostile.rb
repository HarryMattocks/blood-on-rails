# Arguments whose conversion changes the string, and other text that must end in an answer or a Ruby error.
class Late
  def initialize(value, &change) = (@value, @change = value, change)
  def to_str = (@change.call; @value)
  def to_int = (@change.call; @value)
  def to_s = (@change.call; @value)
  def inspect = "late"
  def respond_to?(name, all = false) = name == :to_str || name == :to_ary || name == :to_hash ? name == :to_str && @value.is_a?(String) : super
end

def try(name)
  s = +"héllo wörld, héllo again"
  r = yield s
  puts "#{name}: #{r.inspect} #{s.inspect}"
rescue StandardError => e
  puts "#{name}: #{e.class} #{e.message} #{s.inspect}"
end

changes = {
  clear: ->(s) { s.clear }, cut: ->(s) { s.replace("hé") }, grow: ->(s) { s << "é" * 40 },
  wide: ->(s) { s.replace("h\0i\0".dup.force_encoding("UTF-16LE")) }, broken: ->(s) { s.replace("\xff\xfeh") }
}
changes.each do |how, change|
  int = ->(s, n) { Late.new(n) { change.call(s) } }
  str = ->(s, t) { Late.new(t) { change.call(s) } }
  puts "== #{how}"
  try("[]") { |s| s[int[s, 7]] }
  try("[],") { |s| s[int[s, 7], 3] }
  try("[,]") { |s| s[7, int[s, 3]] }
  try("[re]") { |s| s[/w(ö)r/, int[s, 1]] }
  try("[]=") { |s| s[int[s, 7]] = "x" }
  try("[]=,") { |s| s[7, int[s, 3]] = "x" }
  try("[]=str") { |s| s[7, 3] = str[s, "x"] }
  try("[]=re") { |s| s[/w(ö)r/, 1] = str[s, "x"] }
  try("[]=re n") { |s| s[/w(ö)r/, int[s, 1]] = "x" }
  try("[]=s") { |s| s["wör"] = str[s, "x"] }
  try("slice!") { |s| s.slice!(int[s, 7]) }
  try("slice!,") { |s| s.slice!(7, int[s, 3]) }
  try("slice!re") { |s| s.slice!(/w(ö)r/, int[s, 1]) }
  try("byteslice") { |s| s.byteslice(9, int[s, 3]) }
  try("bytesplice") { |s| s.bytesplice(8, int[s, 3], "x") }
  try("bytesplice s") { |s| s.bytesplice(8, 3, str[s, "x"]) }
  try("getbyte") { |s| s.getbyte(int[s, 9]) }
  try("setbyte") { |s| s.setbyte(int[s, 9], 65) }
  try("setbyte v") { |s| s.setbyte(9, int[s, 65]) }
  try("index") { |s| s.index("l", int[s, 9]) }
  try("index s") { |s| s.index(str[s, "l"], 9) }
  try("rindex") { |s| s.rindex("l", int[s, 9]) }
  try("rindex s") { |s| s.rindex(str[s, "l"], 9) }
  try("byteindex") { |s| s.byteindex("l", int[s, 9]) }
  try("byteindex s") { |s| s.byteindex(str[s, "l"], 9) }
  try("byterindex") { |s| s.byterindex("l", int[s, 9]) }
  try("byterindex s") { |s| s.byterindex(str[s, "l"], 9) }
  try("insert") { |s| s.insert(int[s, 7], "x") }
  try("insert s") { |s| s.insert(7, str[s, "x"]) }
  try("partition") { |s| s.partition(str[s, "wö"]) }
  try("rpartition") { |s| s.rpartition(str[s, "wö"]) }
  try("split") { |s| s.split(str[s, "l"]) }
  try("split n") { |s| s.split("l", int[s, 2]) }
  try("lines") { |s| s.lines(str[s, "l"]) }
  try("each_line") { |s| a = []; s.each_line(str[s, "l"], chomp: true) { |l| a << l }; a }
  try("tr") { |s| s.tr(str[s, "l"], "é") }
  try("tr!") { |s| s.tr!("l", str[s, "é"]) }
  try("delete!") { |s| s.delete!("l", str[s, "k-m"]) }
  try("squeeze!") { |s| s.squeeze!("l", str[s, "k-m"]) }
  try("count") { |s| s.count("l", str[s, "k-m"]) }
  try("chomp") { |s| s.chomp(str[s, "again"]) }
  try("chomp!") { |s| s.chomp!(str[s, "again"]) }
  try("delete_suffix!") { |s| s.delete_suffix!(str[s, "again"]) }
  try("delete_prefix!") { |s| s.delete_prefix!(str[s, "hé"]) }
  try("start_with?") { |s| s.start_with?("x", str[s, "hé"]) }
  try("center") { |s| s.center(int[s, 40], "é-") }
  try("ljust") { |s| s.ljust(40, str[s, "é-"]) }
  try("concat") { |s| s.concat("a", str[s, "é"]) }
  try("prepend") { |s| s.prepend("a", str[s, "é"]) }
  try("<<") { |s| s << str[s, "é"] }
  try("*") { |s| s * int[s, 2] }
  try("sum") { |s| s.sum(int[s, 8]) }
  try("sub") { |s| s.sub(str[s, "w"], "x") }
  try("sub!") { |s| s.sub!(/w(ö)/, str[s, "<\\1>"]) }
  try("sub! block") { |s| s.sub!(/w(ö)/) { change.call(s); "x" } }
  try("sub! to_s") { |s| s.sub!(/w(ö)/) { str[s, "x"] } }
  try("gsub!") { |s| s.gsub!(/l(.)é?/, str[s, "<\\1>"]) }
  try("gsub! block") { |s| s.gsub!(/l(.)/) { change.call(s); "x" } }
  try("gsub hash") { |s| h = Hash.new { change.call(s); "x" }; s.gsub(/l(.)/, h) }
  try("sub! hash") { |s| h = Hash.new { change.call(s); "x" }; s.sub!(/l(.)/, h) }
  try("scan") { |s| a = []; s.scan(/l./) { |m| a << m; change.call(s) }; a }
  try("each_char") { |s| n = 0; s.each_char { n += 1; change.call(s) if n == 2 }; n }
  try("each_byte") { |s| n = 0; s.each_byte { n += 1; change.call(s) if n == 2 }; n }
  try("replace") { |s| s.replace(str[s, "new"]) }
  try("casecmp") { |s| s.casecmp(str[s, "new"]) }
  try("unpack") { |s| s.unpack(str[s, "a3 C*"]) }
  try("force_encoding") { |s| s.force_encoding(str[s, "BINARY"]) }
  try("encode") { |s| s.encode(str[s, "ISO-8859-1"]) }
  try("%") { |s| s << "%s %s"; s % [str[s, "a"], 2] }
end

try("format array") { a = [1, 2, 3]; a[0] = Late.new("x") { a.clear }; "%s %s %s" % a }
try("format array 2") { a = [1, 2, 3]; a[0] = Late.new("x") { a[1] = "new" }; "%s %s %s" % a }
try("pack buffer") { b = +"ab"; [b].pack("a*", buffer: b) }
try("pack buffer m") { b = +"ab"; [b].pack("m", buffer: b) }
try("width") { "%2147483647s" % "é" }
try("width c") { "%-99999999999c" % "ab" }
