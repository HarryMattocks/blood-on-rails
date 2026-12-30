# Hashes as values, lists, tuples and values of more than one type.
module Lab
  PRICES = { "tea" => 3, "cake" => 5, "pie" => 4 }.freeze
  ROLES = { admin: "Admin", guest: "Guest" }.freeze
  TREE = { a: { b: { c: 7 } }, list: [1, 2] }.freeze
  WORDS = %w[pear fig apple kiwi plum fig].freeze
  ROWS = [{ name: "ann", age: 30 }, { name: "bob", age: 25 }, { name: "cy", age: 30 }].freeze

  def self.name_of(key) = ROLES[key]
  def self.build(n)
    h = {}
    n.times { |i| h["k#{i}"] = i * i }
    h
  end
  def self.mixed(i) = i == 0 ? 1 : i == 1 ? "one" : i == 2 ? :two : nil
  def self.words = WORDS

  def self.case_0 = PRICES["tea"]
  def self.case_1 = PRICES["milk"]
  def self.case_2 = PRICES.fetch("cake")
  def self.case_3 = PRICES.fetch("milk", 0)
  def self.case_4 = PRICES.fetch("milk") { |k| k.size }
  def self.case_5 = PRICES.fetch("milk")
  def self.case_6 = PRICES.key?("pie")
  def self.case_7 = PRICES.keys.join(",")
  def self.case_8 = PRICES.values.sum
  def self.case_9 = PRICES.size
  def self.case_10 = PRICES.map { |k, v| "#{k}=#{v}" }.join("&")
  def self.case_11 = PRICES.select { |_, v| v > 3 }.keys.join(",")
  def self.case_12 = PRICES.reject { |k, _| k == "tea" }.size
  def self.case_13 = PRICES.transform_values { _1 * 2 }["pie"]
  def self.case_14 = PRICES.to_a.first.last
  def self.case_15 = PRICES.sort_by { |_, v| -v }.first.first
  def self.case_16 = PRICES.min_by { |_, v| v }.first
  def self.case_17 = PRICES.max_by { |_, v| v }&.first
  def self.case_18 = PRICES.sum { |_, v| v }
  def self.case_19 = PRICES.any? { |_, v| v > 4 }
  def self.case_20 = PRICES.count { |k, _| k.size == 3 }
  def self.case_21 = PRICES.slice("tea", "pie").keys.join
  def self.case_22 = PRICES.except("tea").keys.join
  def self.case_23 = PRICES.merge("tea" => 9, "jam" => 1).values.join
  def self.case_24 = PRICES.find { |_, v| v == 5 }&.first
  def self.case_25 = PRICES.each_with_object([]) { |(k, v), acc| acc << k if v.odd? }.join
  def self.case_26 = PRICES.group_by { |_, v| v.even? }.keys.join(",")
  def self.case_27 = PRICES.partition { |_, v| v > 3 }.map(&:size).join
  def self.case_28 = name_of(:admin)
  def self.case_29 = name_of(:nobody)
  def self.case_30 = TREE.dig(:a, :b, :c)
  def self.case_31 = TREE.dig(:a, :x, :c)
  def self.case_32 = TREE[:list].last
  def self.case_33 = build(4)["k3"]
  def self.case_34 = build(3).keys.join
  def self.case_35 = build(3).values.sum
  def self.case_36 = (h = { a: 1 }; h[:b] = 2; h.merge!(c: 3); h.keys.join)
  def self.case_37 = (h = { "a" => 1 }; h.delete("a"); h.empty?)
  def self.case_38 = (h = Hash.new rescue {}; h.size)
  def self.case_39 = (h = { a: 1, b: nil }; h.compact.size)
  def self.case_40 = (h = { a: 1 }; h[:a] += 5; h[:a])
  def self.case_41 = (h = {}; h[:n] ||= 4; h[:n] ||= 9; h[:n])
  def self.case_42 = { a: 1, "a" => 2 }.size
  def self.case_43 = ({ a: 1 } == { a: 1 })
  def self.case_44 = ({ a: 1, b: 2 } == { b: 2, a: 1 })
  def self.case_45 = ({ a: 1 } == { a: 2 })
  def self.case_46 = WORDS.group_by(&:size).map { |k, v| "#{k}:#{v.size}" }.join(" ")
  def self.case_47 = WORDS.index_by { _1[0] }.keys.join
  def self.case_48 = WORDS.sort_by { [_1.size, _1] }.join(" ")
  def self.case_49 = WORDS.sort.join(" ")
  def self.case_50 = WORDS.min_by(&:size)
  def self.case_51 = WORDS.max_by(&:size)
  def self.case_52 = WORDS.uniq.size
  def self.case_53 = WORDS.tally["fig"]
  def self.case_54 = WORDS.partition { _1.size > 3 }.map { _1.join("+") }.join(" | ")
  def self.case_55 = WORDS.zip([1, 2, 3]).map { |w, n| "#{w}#{n}" }.join(",")
  def self.case_56 = [[1, [2]], [3]].flatten.sum
  def self.case_57 = [1, nil, 2, nil].compact.sum
  def self.case_58 = WORDS.filter_map { _1.upcase if _1.start_with?("p") }.join
  def self.case_59 = WORDS.each_with_index.map { |w, i| "#{i}#{w[0]}" }.join
  def self.case_60 = WORDS.first(2).join + WORDS.last(2).join
  def self.case_61 = WORDS.take(1).size + WORDS.drop(4).size
  def self.case_62 = WORDS.to_set.size
  def self.case_63 = WORDS.each_slice(4).map(&:size).join
  def self.case_64 = WORDS.reverse.first
  def self.case_65 = (WORDS - %w[fig]).size
  def self.case_66 = (WORDS & %w[fig kiwi nut]).join
  def self.case_67 = (%w[a b] | %w[b c]).join
  def self.case_68 = (%w[a b] + %w[b c]).join
  def self.case_69 = WORDS.include?("kiwi")
  def self.case_70 = WORDS[1..2].join
  def self.case_71 = WORDS[-1]
  def self.case_72 = WORDS[9]
  def self.case_73 = WORDS.map(&:size).max
  def self.case_74 = WORDS.map(&:size).minmax.join("-")
  def self.case_75 = ROWS.map { _1[:name] }.join
  def self.case_76 = ROWS.sum { _1[:age] }
  def self.case_77 = ROWS.group_by { _1[:age] }.transform_values(&:size).map { |k, v| "#{k}x#{v}" }.join(",")
  def self.case_78 = ROWS.sort_by { [-_1[:age], _1[:name]] }.map { _1[:name] }.join
  def self.case_79 = ROWS.find { _1[:name] == "bob" }&.dig(:age)
  def self.case_80 = ROWS.pluck(:name).join("/")
  def self.case_81 = [mixed(0), mixed(1), mixed(2), mixed(3)].map { _1.to_s }.join(",")
  def self.case_82 = [mixed(0), mixed(1)].map { |v| v.is_a?(Integer) ? v + 1 : v.to_s.size }.sum
  def self.case_83 = (v = mixed(1); case v when Integer then "int" when String then "str:#{v}" else "other" end)
  def self.case_84 = (v = mixed(3); v.nil? ? "nil" : v.to_s)
  def self.case_85 = [1, "a", :b, nil].map { _1.nil? ? 0 : 1 }.sum
  def self.case_86 = (a = [1, "two"]; a.first + a.last.size)
  def self.case_87 = [[1, "a"], [2, "b"]].to_h[2]
  def self.case_88 = [["x", 1], ["y", 2]].to_h { |k, v| [k.upcase, v * 2] }["Y"]
  def self.case_89 = words.each_with_index.to_a.last.last
  def self.case_90 = { a: 1 }.merge({ b: "two" }).values.map(&:to_s).join
  def self.case_91 = (h = { a: [1] }; h[:a] << 2; h[:a].size)
  def self.case_92 = PRICES.each_pair.map { |k, v| k.size + v }.sum
  def self.case_93 = PRICES.filter_map { |k, v| k if v < 5 }.join
  def self.case_94 = PRICES.sort_by { |k, _| k }.map(&:last).join
  def self.case_95 = PRICES.invert[4]
  def self.case_96 = PRICES.key(5)
  def self.case_97 = PRICES.values_at("tea", "nope", "pie").map { _1.to_s }.join("|")
  def self.case_98 = PRICES.count
  def self.case_99 = PRICES.first.join
end
