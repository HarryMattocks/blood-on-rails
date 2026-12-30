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
end
