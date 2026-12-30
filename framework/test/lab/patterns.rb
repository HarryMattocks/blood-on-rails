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
end
