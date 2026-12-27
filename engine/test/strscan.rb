# StringScanner as the version that comes with CRuby does it, which a newer gem would hide.
p defined?(StringScanner), defined?(ScanError)
require(defined?(Gem) ? "#{RbConfig::CONFIG["rubyarchdir"]}/strscan" : "strscan")

def try
  p yield
rescue Exception => e
  puts "#{e.class}: #{e.message}"
end

p StringScanner::Version, StringScanner::Id, ScanError, StringScanner::Error.superclass, StringScanner.must_C_version
p StringScanner.instance_methods(false).sort - [:named_captures]

s = StringScanner.new(+"test string\nline two é日")
try { s }
try { [s.scan(/\w+/), s.pos, s.matched, s.matched_size, s.matched?, s.pre_match, s.post_match, s] }
try { [s.scan(/\w+/), s.matched, s.matched?, s.pre_match, s.post_match, s.matched_size, s.size, s.captures, s.values_at(0), s[0]] }
try { [s.scan(/^\s/), s.scan(/\As(tr)(x)?(?<in>i)/), s[1], s[2], s.size] }
try { s.unscan.pos }
try { s.unscan }
try { [s.scan(/(s)(t)(x)?/), s.captures, s.values_at(0, 1, -1, 5, 3), s[-1], s[-2], s[-9], s[9]] }
try { [s.scan("ring"), s.size, s.captures, s[0], s[1], s["x"], s[:x]] }
try { [s.scan("zz"), s.matched?] }
try { [s.scan(/(?<nl>\n)(?<r>l)(?<nl>i)?/), s["nl"], s[:r], s.named_captures, s.named_captures.keys.map(&:encoding)] }
try { s[:none] }
try { s["none"] }
try { s[nil] }
try { [s.bol?, s.beginning_of_line?, s.eos?, s.rest?, s.rest, s.rest_size] }
try { [s.check(/\w/), s.match?(/\w+/), s.pos, s.skip(/\w+/), s.pos] }
try { [s.exist?(/o/), s.check_until(/o/), s.pos, s.scan_until(/o/), s.pre_match, s.post_match, s.matched, s.pos] }
try { [s.skip_until(/é/), s.pos, s.charpos, s.getch, s.pos, s.matched, s.size, s.pre_match, s.getch, s] }
try { s.scan_until("a") }
try { s.scan_until(nil) }
try { s.scan(5) }
try { s.scan(nil) }
try { [s.pos = 0, s.pos = -3, s.get_byte, s.matched, s.get_byte, s.get_byte, s.get_byte] }
try { s.pos = 99 }
try { s.pos = -99 }
try { s.pointer = "a" }
try { [s.reset.pos, s.terminate.pos, s.eos?, s.rest, s.peek(3)] }
try { s.reset; [s.peek(4), s.peek(0), s.peek(100), s.scan_full(/te/, true, false), s.scan_full(/s/, false, true), s.scan_full(/s/, true, true), s.pos] }
try { [s.search_full(/r/, false, true), s.search_full(/r/, true, false), s.search_full(/zz/, true, true), s.pos] }
try { s.string = +"new\nstring"; [s.pos, s.matched, s.scan(/new/), s] }
try { [(s << " more").equal?(s), s.string, s.concat("!").rest] }
try { s << 5 }
try { s.string = 5 }
try { StringScanner.new }
try { StringScanner.new(5) }
try { StringScanner.new("a", 5, 5) }
try { StringScanner.new("a", true).fixed_anchor? }
try { StringScanner.new("a", foo: 1) }
try { StringScanner.allocate }
try { StringScanner.allocate.scan(/a/) }
try { StringScanner.allocate.fixed_anchor? }
s = StringScanner.new("ab\ncd", fixed_anchor: true)
try { [s.fixed_anchor?, s.scan(/ab/), s.scan(/\A\n/), s.scan(/\n/), s.scan(/^c(d)/), s[0], s[1], s.pre_match, s.post_match, s.unscan.pos, s.scan("c"), s.matched, s.getch, s.pre_match] }
s = StringScanner.new("ab\ncd")
try { [s.scan(/ab/), s.scan(/\A\n/), s.scan(/(?<=\n)c/), s.scan(/^c/), s.scan(/\Gd/)] }
s = StringScanner.new("foo bar")
s.scan(/(?<a>f)(o)?/)
t = s.dup
try { [t.pos, t.matched, t[:a], t[1], t.named_captures, t.scan(/o/), s.pos] }
try { s.__send__(:initialize_copy, 5) }
# Groups left over from a pattern that had more of them.
s = StringScanner.new("abc def")
try { [s.scan(/(a)(b)/), s.getch, s.size, s.captures, s.scan(/(x)(y)(z)/), s.scan(" "), s.size, s[1]] }
s = StringScanner.new("a:b")
try { [s.scan_until(/:/), s.scan(/b/), s.eos?, s.scan(//), s.scan(/$/), s.scan(/x/), s.getch, s.get_byte] }
str = +"shrinks"
s = StringScanner.new(str)
s.terminate
str.replace("s")
try { [s.scan(/a/), s.rest, s.rest_size, s.eos?, s.bol?, s.peek(1), s.getch, s] }
try { StringScanner.new("日本").tap { |x| x.pos = 1 }.scan(/./) }
try { StringScanner.new("\xff").scan(/./) }
try { StringScanner.new("é").scan("é".encode("euc-jp")) }
try { StringScanner.new("é".encode("euc-jp")).scan(/é/) }
try { [StringScanner.new("é\0\"\n12345"), StringScanner.new("é\0\"\n12345").tap { |x| x.pos = 6 }, StringScanner.new("")] }
class Sub < StringScanner; end
try { [Sub.new("abcdefgh"), Sub.new("")] }
$VERBOSE = true
$stderr = $stdout
s = StringScanner.new("abc")
s.getbyte; s.peep(1); s.empty?; s.restsize; s.clear
"x" =~ /x/
s.reset
s.scan(/b/)
p $~
