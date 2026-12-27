def t = p(yield)
def e
  p yield
rescue Exception => x
  puts "#{x.class}: #{x.message}"
end

t { [/a(.)/ =~ "xaby", $1, $~, $&, $`, $', $+] }
t { [/z/ =~ "xaby", $1, $~] }
if /(?<year>\d+)-(?<mon>\d+)/ =~ "on 2024-05-06"
  p year, mon, $~[:mon], $~["year"], $~.pre_match, $~.post_match
end

# Making and showing them.
t { [/ab+c/ix, /a\/b/, /a#{1 + 1}\/b/m, /é/, /\n\t\u3042/, /a/n, /#{"x/y"}/, Regexp.new("a/b"), Regexp.new("\n\x01")] }
t { [/ab+c/ix.to_s, /(?i-m:ab)/.to_s, /(?mix)a/.to_s, /(?i)/.to_s, /a\/b/.to_s, /(?-i:x)/i.to_s] }
t { [/a/.source, /\//.source, /a/mix.options, /a/n.options, /é/.options, /a/u.options, /\xff/n.options] }
t { [/a/.encoding, /é/.encoding, /a/u.encoding, /\xff/n.encoding, /a/n.encoding].map(&:to_s) } if defined?(Encoding)
t { [/a/ == /a/, /a/ == /a/i, /a/.eql?(/a/), /a/.hash == /a/.hash, /a/u == /a/, { /a/ => 1 }[/a/]] }
t { [/a/.frozen?, Regexp.new("a").frozen?, /a/.dup.frozen?, /a/.clone.frozen?, /a#{1}/.frozen?, Regexp.union("a").frozen?] }
e { Regexp.new("(") }
e { Regexp.new("[a") }
e { Regexp.new("a**", true) }
e { Regexp.new("*") }
e { Regexp.new("\\xz") }
e { Regexp.new("\\u12") }
e { Regexp.new("(?<a") }
e { Regexp.new("\\k<x>") }
e { Regexp.new("x", "iq") }
e { Regexp.new(3) }
e { Regexp.new }
e { Regexp.allocate.source }
e { Regexp.allocate =~ "a" }
t { Regexp.allocate.inspect[0, 9] }
e { /a/.send(:initialize, "b") }
e { Regexp.new("a").send(:initialize, "b") }
t { [Regexp.new("a", "mix"), Regexp.new("a", 5), Regexp.new("a", true), Regexp.new("a", false), Regexp.new(/a/i), Regexp.compile("q")] }
e { x = "("; /#{x}/ }
e { x = "[z"; /a#{x}/i }

# Asking.
t { [/a/.match("cat"), /a/.match("dog"), /a/.match(nil), /a/.match("aXa", 1).begin(0), /a/.match("aXa", -1).begin(0), /a/.match("a", 5), /a/.match("a", -5)] }
t { /(.)(.)/.match("ab") { |m| m.captures.reverse } }
t { [/x*/.match("ab", 5), /x*/.match("ab", 2), /x*/.match?("ab", 5), /x*/.match?("ab", 2), /b/.match?("ab", -1)] }
t { [/a/.match?("cat"), /a/.match?(nil), /a/.match?(:cat), /a/ === "cat", /a/ === nil, /a/ === :cat, /a/ === 3] }
e { /a/ =~ 3 }
e { /a/.match(3) }
e { /a/.match? 3 }
e { /a/.match }
t { "abc" =~ /z/; $~ }
t { [/a/ =~ nil, $~] }
def inner = "zz" =~ /(z)/
t { "abc" =~ /(b)/; inner; $1 }
t { "abc" =~ /(b)/; [1].each { "xyz" =~ /(y)/ }; $1 }
t { "abc" =~ /(b)/; proc { $1 }.call }
t { $~ = /b/.match("abc"); [$&, $~.begin(0)] }
e { $~ = 3 }
t { $~ = nil; [$~, $1, $&, $`, $', $+] }
t { "ab" =~ /(a)(x)?/; [defined?($1), defined?($2), defined?($3), defined?($&), defined?($~), defined?($+)] }
t { "zz" =~ /a/; [defined?($1), defined?($&)] }
t { case "hello world" when /(?<w>w\w+)/; [$~[:w], $1, Regexp.last_match(1), Regexp.last_match(:w), Regexp.last_match]; end }

# MatchData.
m = /(?<a>.)(?<b>.)?(?<c>z)?/.match("héllo")
t { [m, m.to_a, m.captures, m.names, m.size, m.named_captures, m.named_captures(symbolize_names: true)] }
t { [m.begin(:b), m.end(:b), m.offset(1), m.byteoffset(1), m.byteoffset(2), m.offset(:c), m.begin("c")] }
t { [m[0], m[-1], m[-2], m[-4], m[9], m[0, 2], m[1..], m[-2..], m[5..], m[:a], m["b"], m[1, 9], m[4, 1], m[5, 1]] }
t { [m.values_at(0, :a, "b", -1, 1..2), m.string, m.string.frozen?, m.regexp, m.pre_match, m.post_match, m.to_s] }
t { [m.deconstruct_keys([:a]), m.deconstruct_keys(nil), m.deconstruct_keys([:zz]), m.deconstruct_keys([:a, :q])] }
t { case m; in { a:, b: }; [a, b]; end }
t { case /(.)(.)/.match("xy"); in [a, b]; [a, b]; end }
t { [m == /(?<a>.)(?<b>.)?(?<c>z)?/.match("héllo"), m == /./.match("héllo"), m.eql?(m), m.hash == m.dup.hash, m.dup] }
t { [m.match(:a), m.match(2), m.match(3), m.match_length(:b), m.match_length(3)] }
e { m[:nope] }
e { m["no pe"] }
e { m.begin(9) }
e { m.begin(-1) }
e { m.begin(:x) }
e { m.offset("y") }
e { m.deconstruct_keys(3) }
e { m.deconstruct_keys(["a"]) }
e { MatchData.new }
e { MatchData.allocate }
t { /(?<x>a)|(?<x>b)/.match("b").then { |q| [q[:x], q.named_captures, q.names, q, q.regexp.named_captures] } }
t { /(a)(b)?/.match("a").inspect }
t { /日(本)/.match("これは日本語").then { |q| [q.begin(0), q.end(1), q.byteoffset(1), q.pre_match, q.post_match, /本/ =~ "日本"] } }

# Escaping, joining and the rest.
t { [Regexp.escape("a.b*c [x] {y} #z\n\t\r\f\v-\\"), Regexp.quote("plain"), Regexp.escape(:sym), Regexp.escape("é.")] }
t { [Regexp.union, Regexp.union("a.b", /c/i), Regexp.union(["x", "y"]), Regexp.union(/z/), Regexp.union("p+"), Regexp.union(/a\/b/, /c/m)] }
e { Regexp.union(3) }
e { Regexp.union("a", 3) }
t { [Regexp.try_convert(/a/), Regexp.try_convert("a")] }
t { [Regexp.linear_time?(/a+/), Regexp.linear_time?(/(a)\1/), Regexp.linear_time?("(?=a)"), Regexp.linear_time?("a", "i")] }
t { [/(?<a>.)(?<b>.)(?<a>.)/.names, /(?<a>.)(?<b>.)(?<a>.)/.named_captures, /(.)/.names] }
t { 3.times.map { |i| /#{i}x/o } }
t { 3.times.map { |i| /#{i}x/ =~ "1x" } }
t { %w[a b a b].map { |x| /#{x}(.)/.match("a1b2")[1] } }
t { [Regexp.timeout, Regexp.new("a", timeout: 1.5).timeout, /a/.timeout] }
e { Regexp.new("a", timeout: 0) }
e { Regexp.new("a", timeout: -1) }
e { Regexp.new("a", timeout: "x") }
e { Regexp.new("^(a*)*\\1$", timeout: 0.05) =~ "a" * 50_000 + "x" }
Regexp.timeout = 0.05
t { Regexp.timeout }
e { /^(a*)*\1$/ =~ "a" * 50_000 + "x" }
Regexp.timeout = nil
class Sub < Regexp; end
t { [Sub.new("a").class, Sub.new("a"), Sub.new("a") == /a/, Sub.new("a").match("a")] }
t { [/\p{Alpha}+/.match("éa1")[0], /[[:upper:]]+/.match("abÉC")[0], /\h+/.match("xyz1f")[0], /\R/.match("a\r\nb").offset(0), /\X/.match("e\u0301x")[0].size] }
t { [/(?<!a)b/ =~ "abb", /a(?=c)/ =~ "abac", /(?>a+)b/ =~ "aab", /\Aa\z/.match?("a\n"), /a$/.match?("a\nb"), /(?<p>\((?:[^()]|\g<p>)*\))/.match("x(a(b)c)")[:p]] }
t { [/a.c/ =~ "a\nc", /a.c/m =~ "a\nc", /a b/x =~ "ab", /A/i =~ "xa", /ß/i =~ "SS", /É/i =~ "é"] }
long = "é" * 1000 + "x(1)" * 200
at = 0
n = 0
while (r = /x\((\d)\)/.match(long, at))
  at = r.end(0)
  n += r[1].to_i
end
t { [n, at] }
s = "abc" * 200
r = /b/.match(s)
s << "zzz"
s[0] = "Q"
t { [r.string.size, r.pre_match, /Q/ =~ s, /zzz/ =~ s, s.size] }
e { "\xff" =~ /a/ }
e { "\xff" =~ /é/ }
f = 200.times.map { |i| Regexp.new("k#{i}(\\d)") }
t { f.each_with_index.sum { |q, i| q.match("k#{i}7")[1].to_i } }
# A thread's or fiber's block has its own last match.
"foo" =~ /(o+)/
t { Thread.new { a = $1; "bar" =~ /(a)/; [a, $1, [1].map { "xyz" =~ /(y)/; $1 }, $1] }.value }
t { [$~, $1] }
def deep = ("deep" =~ /(e)/; Thread.new { "in" =~ /(n)/; deep2 + $1 }.value + $1)
def deep2 = ("two" =~ /(w)/; $1)
t { "foo" =~ /(o+)/; [Fiber.new { [$1, "bar" =~ /(a)/, Fiber.yield($1), $1] }.then { |f| [f.resume, $1, "q" =~ /(q)/, f.resume(5), $1] }, deep] }
t { "x" =~ /\Kx/; ["abc" =~ /b\Kc/, $~.begin(0)] }
t { Regexp.allocate.encoding }
e { Regexp.new("".dup.force_encoding("UTF-16LE"), Regexp::FIXEDENCODING) =~ " " }
e { /a/ =~ "a".encode("UTF-16LE") }
e { [/日/ =~ "あ日".encode("EUC-JP"), 1] }
3.times { |i| /l(.)/ =~ "é" if i == 1; e { /l(.)/ =~ "a".encode("UTF-16LE") } }
alias $whole $&
alias $last_match_too $~
t { "abc" =~ /b/; [$whole, $last_match_too] }
e { $whole = 1 }
t { $last_match_too = /c/.match("abc"); $& }
# `$_` belongs to the method too.
$_ = nil
t { [(true if /foo/), $_] }
$_ = "a foo"
def own_line = [$_, ($_ = "x"), $_]
t { [(true if /foo/), $~, ~/fo/, (true if /o#{"o"}/), own_line, $_, [1].map { $_ = "bar" }, $_, defined?($_), Thread.new { $_ }.value] }
