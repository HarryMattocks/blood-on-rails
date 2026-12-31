require "resolv"
# Patterns on text that is not ASCII: a pattern written in ASCII reads UTF-8 as Ruby does.
module Lab
  S = "caf\u00e9 \u00b7 na\u00efve <li class=\"b\u00fccher x\">z"
  def self.case_0 = S.scan(/class="([^"]*)"/).flatten
  def self.case_1 = (S =~ /na/)
  def self.case_2 = S[/\w+ve/]
  def self.case_3 = S.gsub(/[^a-z ]/, "_")
  def self.case_4 = S.scan(/\w+/)
  def self.case_5 = S.sub(/./, "X") + S[/.\z/]
  def self.case_6 = S.match?(/(?<![\w-])x(?![\w-])/)
  def self.case_7 = (m = S.match(/(\S+) \S (\S+)/); [m[1], m[2], m.begin(0), m.pre_match.size])
  def self.case_8 = S.scan(/\W/).size
  def self.case_9 = "\u00e9t\u00e9".gsub(/t/) { |x| x.upcase }
  def self.case_10 = S.split(" ").map { _1[/\A[^a-z]/] }.compact.size
  def self.case_11 = S.scan(/<li/).size
  # Letters past ASCII in the pattern itself: alone, in a class, and without regard to case.
  NAMES = [ "Open de France – presented by Café Noir", "Cup, Powered By Été", "Classic | PRESENTED BY x", "Plain Open", "El Gouna — powered  by y", "Zürich: presented by", "presented by nobody" ].freeze
  SPONSOR = /\s*(?:[-–—,:|]\s*)?\b((?:presented|powered)\s+by\s+\S.*)\z/i
  def self.case_12 = NAMES.map { |n| n.sub(SPONSOR, "") }
  def self.case_13 = NAMES.map { |n| n[SPONSOR, 1] }
  def self.case_14 = S.scan(/[à-ÿ]/)
  def self.case_15 = S.gsub(/[^éü a-z]/, "_")
  def self.case_16 = [ "ÉTÉ", "été", "Ete", "ÉtÉ!" ].map { |w| w.match?(/\Aété\z/i) }
  def self.case_17 = [ "STRASSE é", "strasse", "plain k ü", "Über Kiosk" ].map { |w| w[/k|ss|ü/i] }
  def self.case_18 = "naïve café".scan(/ï|é/).size + ("·a·" =~ /a·/)
  def self.case_19 = [ "a · b", "a·b", "·" ].map { |w| w.split(/\s*·\s*/) }
  def self.case_20 = [ "À la carte", "à la carte", "a la carte" ].map { |w| w.sub(/\A[àâ]/i, "A") }
  # A look behind of more than one character, each way of one length.
  def self.case_21 = [ "@ann hi @bob", "x@cy", "say @dédé now" ].map { |w| w.scan(/(?<=\A|\s)@(\w+)/).flatten }
  def self.case_22 = "price: $10, cost: $200, was $3".scan(/(?<=cost: \$|was \$)\d+/)
  def self.case_23 = "foobar barbar éébar".gsub(/(?<!foo|éé)bar/, "BAR")
  def self.case_24 = "ab12 cd34 e5".scan(/(?<=[a-z]{2})\d+/)
  def self.case_26 = [ "À à Â â É é a A", "- – —" ].map { |w| [ w.scan(/[àâ]/i), w.scan(/[à]/i), w.scan(/[^é ]/i), w.scan(/[Éa]/i), w.scan(/[^-– ]/) ] }
  def self.case_25 = [ "café x", "cafe x", " x" ].map { |w| w =~ /(?<=é )x/ }
  # \p{...}: on ASCII text.
  def self.case_27 = [ "ab", "a1", "Open 2024", "x", "", "A-b cd", "\u00c9t\u00e9 2024", "\u4e2d\u6587 x", "1\u00e9", "Z\u00fcrich\u2013Open \u00df" ].map { |w| [ w.match?(/\p{L}{2}/), w[/\p{Lu}\p{Ll}*/], w.scan(/\P{L}/).size, w[/\p{Alnum}+\z/] ] }
  # unicode_normalize: a text the form leaves as it is.
  def self.case_28 = [ "plain", "caf\u00e9 \u2013 na\u00efve", "Z\u00fcrich \u00b7 \u4e2d\u6587", "" ].map { |w| w.unicode_normalize(:nfkc) + "|" + w.unicode_normalize + "|" + w.unicode_normalized?.to_s }
  WORDS = %w[beta alpha].freeze
  NUMS = [ 3, 1, 2 ].freeze
  def self.pick(*names, last) = "#{names.join("+")}/#{last}"
  def self.case_29 = [ pick(*WORDS, "z"), pick(*NUMS, 9), [ 0, *NUMS ].max, format("%s-%s", *WORDS) ]
  # Back references, \\u and \\p inside a class, emoji by their property, split with groups.
  def self.case_30 = [ "aa bb cd", "abab", "xyzzy", "\u00e9\u00e9 ee" ].map { |w| [ w.scan(/(\w)\1/).flatten, w[/(?<two>\w\w)\k<two>/], w.match?(/\A(.)(.)\2\1?/) ] }
  def self.case_31 = [ "a \u00b7 b", "a\u00a0\u00b7\u00a0b", "a\u00b7b", "x \u00b7 y \u00b7 z" ].map { |w| w.split(/[ \u00a0]\u00b7[ \u00a0]/) }
  def self.case_32 = [ "Final \u{1F3C6} today", "ok\u2764\uFE0F", "plain", "A\u00e9\u{1F600}b" ].map { |w| [ w.gsub(/[\p{So}\u{FE0F}\u{200D}]/, "*"), w.scan(/[\p{Lu}\d]/), w[/(?<=\p{Ll})\s*[\p{So}\u{FE0F}]/].to_s, w.gsub(/[^\p{L} ]/, "") ] }
  def self.case_33 = [ "a1b22c", "1a", "ab", "", "a--b-c" ].map { |w| [ w.split(/(\d+)/), w.split(/(-)|(\d)/), w.split(/(?<sep>-+)/), w.split(/(x)?(\d)/, 2) ] }
  def self.case_34 = [ "Tom &amp; Jerry &lt;3 &quot;x&quot; &#39;y&#39; &#233; &#x1F600; &apos;", "&amp;amp; &bogus; &# &#xZZ; & &amp", "&#65;&#x41;&#0065;&lt&gt;" ].map { |w| CGI.unescapeHTML(w) }
  def self.case_35 = [ 0, 1, 2, 16, 10.5 ].map { |x| Math.sqrt(x).round(6) }.join(" ") + " " + [ "word", "Word", "1st", "", " x" ].map { |w| w.upcase_first }.join("|")
  ADDRESSES = [ "", "0", "1.2.3.4", "255.255.255.255", "256.1.1.1", "01.2.3.4", "1.2.3", "1.2.3.4.5", "::", "::1", "fe80::1", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:1.2.3.4", "::ffff:1.2.3.4", "::ffff:999.2.3.4", "g::1", "1::2::3", " 1.2.3.4", "1.2.3.4 ", "12345::", "1:2:3:4:5:6:7", "fe80::1%eth0", "fe80:1:2:3:4:5:6:7%en0", "FE80::a%1", "2001:db8::8a2e:370:7334", "2001:DB8:0:0:8:800:200C:417A", "::1.2.3.4", "1::", "a:b:c:d:e:f:0:1.2.3.4" ].freeze
  # Long patterns, and written with /x in parts: the two Ruby's own library has for addresses.
  V4 = Resolv::IPv4::Regex
  V6 = Resolv::IPv6::Regex
  # Patterns joined by Regexp.union, each with options of its own: (?i-mx:...) beside (?-mix:...) and (?m-ix:...).
  DROP = Regexp.union([ "\\Awatch live\\b", "\\Arest of the world\\s*:", "subscribe today", "club\\.test\\/(?:join|c\\/[a-z]+)" ].map { Regexp.new(_1, Regexp::IGNORECASE) })
  MIXED = Regexp.union(/ab+c/i, /Exact\b/, /x.y/m, "a.b*", /[k-m]\d/i)
  LINES = [ "Watch LIVE now", "watch lively", "REST OF THE WORLD : here", "the rest of the world:", "Subscribe Today!", "see CLUB.TEST/Join", "club.test/c/Abc", "club.test/d/x", "plain", "",
            "ABBC", "exact", "Exact!", "Exactly", "x\ny", "X\nY", "a.b*", "aXb*", "K9 l0 M5 n1" ].freeze
  def self.case_37 = LINES.map { |w| (w.match?(DROP) ? "d" : "-") + (w.match?(MIXED) ? "m" : "-") + w[MIXED].to_s }.join(" | ")
  def self.case_38 = LINES.map { |w| w.gsub(DROP, "<>").sub(MIXED) { "[#{_1}]" } }.join(" | ")
  def self.case_36 = ADDRESSES.map { |a| (a.match?(V4) ? "4" : "-") + (a.match?(V6) ? "6" : "-") }.join(" ")

end
