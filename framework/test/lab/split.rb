# split by a pattern (also one that is found with nothing in it), partition and rpartition.
module Lab
  W = ["a.b.c", "", "abc", "a,,b,", ",a", "x@y.example.org", "caf\u00e9.bar", "..", "a b  c "]
  def self.case_0 = W.map { _1.split(/(?=\.)/) }
  def self.case_1 = W.map { _1.split(//) }
  def self.case_2 = W.map { _1.split(/,/) }
  def self.case_3 = W.map { _1.split(/\s+/) }
  def self.case_4 = W.map { _1.split(/\.|,/) }
  def self.case_5 = W.map { _1.rpartition("@") }
  def self.case_6 = W.map { _1.partition(".") }
  def self.case_7 = W.map { _1.rpartition(".") }
  def self.case_8 = W.map { _1.split(/x*/) }
  def self.case_9 = W.map { _1.split(/(?<=\.)/) }
  def self.case_10 = (local, at, domain = "ann@club.example".rpartition("@"); [local, at.empty?, domain.split(/(?=\.)/).flat_map { [_1, "|"] }[0...-1].join])
  def self.case_11 = W.map { _1.split(/b|$/) }
  # With a limit.
  LIMITS = [ -1, 0, 1, 2, 3, 9 ].freeze
  TEXTS = [ "a,b,,c,,", ",a", "", "abc", "a,,", ",,", "PSA Open 2024 Men\u2019s Final 2025-26 x" ].freeze
  def self.case_12 = TEXTS.map { |t| LIMITS.map { |n| t.split(",", n).join("|") + "#" + t.split(",", n).size.to_s } }
  def self.case_13 = TEXTS.map { |t| LIMITS.map { |n| t.split(/,+/, n).join("|") + "#" + t.split(/,/, n).size.to_s } }
  def self.case_14 = TEXTS.map { |t| t.split(/\s\d{4}(?:[-\/]\d{2,4})?\s*/, 2)[1].to_s }
  def self.case_15 = [ "a b  c", " x y", "one" ].map { |t| [ t.split(/\s/, 2), t.split(/ */, 3), t.split("b", -1), t.split(/(?=c)/, -1) ] }
end
