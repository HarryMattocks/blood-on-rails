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
end
