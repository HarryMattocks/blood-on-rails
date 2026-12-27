# Random patterns against random text: run with CRuby and with the engine, every line must be the same.
# SEED picks the patterns, COUNT how many.
$seed = (ENV["SEED"] || "1").to_i
def pick(list)
  $seed = ($seed * 1_103_515_245 + 12_345) % 2_147_483_648
  list[($seed >> 8) % list.size]
end
ATOMS = ["a", "b", "ab", "é", "日", ".", "\\d", "\\w", "\\s", "\\S", "\\h", "[a-c]", "[^b]", "[é-ü]", "[[:alpha:]]", "\\p{L}", "\\P{Alpha}", "\\/", "/", "\\n", "\n",
  "\\x41", "\\u00e9", "\\u{65e5 61}", "\\101", "\\b", "\\B", "^", "$", "\\A", "\\z", "\\Z", "\\G", "\\R", "\\X", "\\K", " ", "#", "-", "\\-", "\\1", "\\k<n>", "\\t", "\\cA", "\\C-a",
  "\\xC3\\xA9", "\\e", "[a&&b]", "[\\w&&[^a]]", "[\\]a]", "(?#x)", "\\.", "\\*", "ß", "K"]
ODD = ["[]", "\\", "\\M-a", "\\Q", "\\u{110000}", "\\xC3", "[b-a]", "\\p{Nope}", "\\k<z>", "\\g<n>", "(?z)", "(?<1>a)"]
WRAPS = [["(", ")"], ["(?:", ")"], ["(?<n>", ")"], ["(?=", ")"], ["(?!", ")"], ["(?<=", ")"], ["(?<!", ")"], ["(?>", ")"], ["(?i:", ")"], ["(?x-m:", ")"], ["(?mi)", ""], ["(?a)", ""], ["(?u:", ")"], ["(?~", ")"], ["[", "]"]]
TIMES = ["", "", "", "", "*", "+", "?", "*?", "+?", "??", "{2}", "{1,3}", "{,2}", "{1,}", "*+", "**", "|", "|"]
TEXTS = ["", "a", "ab ba", "aé日b\n", "abab-12/3 #é", "A1 \n\r\nZÉéa", "e\u0301日本 ab\tß ss K", "aaaaaaaaab", "\x01\e a.b*c", "x" * 20 + "é"]
def pattern(deep)
  out = ""
  (1 + pick([0, 1, 2, 3])).times do
    out << (deep > 0 && pick([true, false, false]) ? (w = pick(WRAPS)) && w[0] + pattern(deep - 1) + w[1] : pick($wild ? ODD : ATOMS)) << pick(TIMES)
  end
  out
end
def show(name)
  puts "#{name} #{yield}"
rescue Regexp::TimeoutError
  puts "#{name} slow"
rescue RegexpError, ArgumentError, EncodingError, IndexError => e
  puts "#{name} #{e.class} #{e.message}"
end
# A few of them take for ever.
Regexp.timeout = 0.3
(ENV["COUNT"] || "300").to_i.times do |i|
  $wild = false
  text = pattern(2)
  $wild = pick([true] + [false] * 6)
  text << pattern(0) if $wild
  re = begin
    Regexp.new(text, pick([0, 0, 0, 1, 2, 4, 7, 16, 32]))
  rescue RegexpError, ArgumentError => e
    puts "#{i} #{e.class} #{e.message}"
    next
  end
  show(i) { [re, re.to_s, re.source, re.options, re.names, re.named_captures, re.fixed_encoding?, re.encoding, Regexp.linear_time?(re)].inspect }
  show(i) { Regexp.new(re.to_s).inspect }
  show(i) { Regexp.union(re, "a.b", /é/i).inspect }
  show(i) { Regexp.escape(text).inspect }
  3.times do
    s = pick(TEXTS)
    from = pick([0, 0, 1, 2, 5, -2])
    show(i) do
      m = re.match(s, from)
      m && [m, m.pre_match, m.post_match, m.begin(0), m.end(0), m.offset(m.size - 1), m.byteoffset(0), m.captures, m.named_captures, m.values_at(0, -1)].inspect
    end
    show(i) { [re =~ s, $~ && [$&, $1, $+, $`], re.match?(s, from), re === s].inspect }
  end
end
