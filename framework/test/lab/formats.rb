# Numbers with decimals in a format, and JSON of hashes.
module Lab
  def self.r(n) = n * 1.0
  def self.case_0 = format("%.2f", r(3) / 7)
  def self.case_1 = format("%.1f|%.0f|%f", 2.25, 2.5, 1.0 / 3)
  def self.case_2 = "%.2f" % (r(1005) / 1000)
  def self.case_3 = format("%.3f", r(-1) / 3) + format("%.2f", 0.125) + format("%.2f", 0.375)
  def self.case_4 = format("%.2f", 5)
  def self.case_5 = format("%d items at %.2f", 3, 19.999)
  def self.case_6 = format("%.10f", r(2) / 3)
  def self.case_10 = {}.to_json
  def self.case_11 = (h = {}; h[1] = "a"; h[2] = "b"; h.to_json)
  def self.case_12 = { a: { b: [1, nil, "x"] }, "c" => {} }.to_json
  def self.case_13 = (h = { "k" => 1 }; g = {}; [h.to_json, g.to_json])
  # Float#round(digits), a number and a class inside a text, a list as a sentence.
  SIZES = [ 24, 30, 32, 40, 44, 56, 64, 72, 96, 1, 3, 7, 10, 15, 33, 100, 250 ].freeze
  def self.rem(size) = size <= 96 ? "#{(size / 16.0).round(4)}rem" : "#{size}px"
  def self.case_14 = SIZES.map { |n| rem(n) }
  def self.case_15 = [ 2.675, 1.005, 0.125, 1.15, 2.5, -2.675, 1234.5678, 0.1 + 0.2, 1.0 / 3, 2.0 / 3, 99.995, 0.045 ].map { |f| [ f.round(2), f.round(1), f.round(3) ] }.flatten.map(&:to_s).join(" ")
  def self.case_16 = (1..40).map { |i| (i / 7.0).round(i % 5 + 1).to_s }.join(" ")
  def self.case_17 = (1..30).map { |i| "#{(i * 37 % 101) / 8.0}|#{(i / 3.0).round(2)}" }
  class Odd < StandardError; end
  def self.case_18 = begin; raise Odd, "x"; rescue StandardError => e; "#{e.class}: no"; end
  def self.sentence(list, **o) = list.to_sentence(**o)
  def self.case_19 = [ [], %w[one], %w[one two], %w[one two three], %w[a b c d] ].map { |l| l.to_sentence }
  def self.case_20 = [ %w[one two], %w[one two three] ].map { |l| l.to_sentence(last_word_connector: " and ") + "; " + l.to_sentence(words_connector: " / ", two_words_connector: " + ", last_word_connector: " & ") }
  def self.case_21 = [ 1, 2, 3 ].to_sentence + " " + [ :a, nil, "c" ].to_sentence
end
