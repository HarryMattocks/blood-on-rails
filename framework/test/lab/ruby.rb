# The rest of plain Ruby: assignment, case, errors, ensure, formats, text and patterns.
module Lab
  class Oops < StandardError; end
  class Deep < Oops; end
  NAME = /\A(?<first>[a-z]+)-(?<last>[a-z]+)\z/
  CODE = /\A\d+\z/

  def self.risky(n)
    raise Oops, "too big: #{n}" if n > 10
    raise Deep if n < 0
    raise "plain" if n == 7
    n * 2
  end
  def self.kind(v)
    case v
    when Integer then "int"
    when String, Symbol then "text"
    when nil then "nil"
    else "other"
    end
  end
  def self.size_word(n)
    case n
    when 0 then "none"
    when 1..3 then "few"
    when 4, 5, 6 then "some"
    else "many"
    end
  end
  def self.route(s)
    case s
    when /\Aadmin/ then "staff"
    when "home", "index" then "front"
    when *%w[help faq] then "help"
    else "page"
    end
  end
  def self.tidy
    log = []
    begin
      log << "a"
      yield log
      log << "b"
    ensure
      log << "z"
    end
    log.join
  end
  def self.leave_early(n)
    out = []
    [1, 2, 3].each do |v|
      begin
        return out.join + "!" if v == n
        out << v
      ensure
        out << 0
      end
    end
    out.join
  end

  def self.case_0 = risky(3)
  def self.case_1 = (risky(11) rescue "saved")
  def self.case_2 = (begin; risky(11); rescue Oops => e; e.message; end)
  def self.case_3 = (begin; risky(-1); rescue Deep; "deep"; rescue Oops; "oops"; end)
  def self.case_4 = (begin; risky(-1); rescue Oops => e; e.class.name; end)
  def self.case_5 = (begin; risky(7); rescue Oops; "oops"; rescue => e; e.message; end)
  def self.case_6 = (begin; risky(7); rescue Oops; "oops"; end)
  def self.case_7 = (begin; risky(12); rescue Oops; begin; risky(-1); rescue Deep => e; e.message; end; end)
  def self.case_8 = (begin; begin; risky(11); rescue Oops; raise; end; rescue => e; "again #{e.message}"; end)
  def self.case_9 = kind(1) + kind("a") + kind(:b) + kind(nil) + kind(1 > 0)
  def self.case_10 = [0, 2, 5, 9].map { size_word(_1) }.join(",")
  def self.case_11 = %w[admin/x home faq other].map { route(_1) }.join(",")
  def self.case_12 = tidy { |l| l << "m" }
  def self.case_13 = (tidy { |l| raise Oops, "x" } rescue "failed")
  def self.case_14 = leave_early(2)
  def self.case_15 = leave_early(9)
  def self.case_16 = (x = 5; y = x > 3 ? "big" : 0; y.to_s)
  def self.case_17 = (a = nil; a ||= 4; a ||= 5; a)
  def self.case_18 = (a = 3; a &&= a + 1; a)
  def self.case_19 = (a = 1; a += 2; a *= 3; a -= 1; a)
  def self.case_20 = (s = "a"; s += "b"; s * 2)
  def self.case_21 = format("%05d|%s|%d%%", 42, "x", 7)
  def self.case_22 = "%s-%s" % ["a", 2]
  def self.case_23 = "%03d" % 7
  def self.case_24 = ("ab-cd" =~ /-/)
  def self.case_25 = ("abcd" =~ /-/).nil?
  def self.case_26 = (m = "ann-lee".match(NAME); m[:last] + m[1])
  def self.case_27 = ("ann-lee" =~ NAME ? $~[:first] : "no")
  def self.case_28 = ("k=v" =~ /(\w)=(\w)/; "#{$2}#{$1}")
  def self.case_29 = "x12y345"[/\d+/]
  def self.case_30 = "x12y345"[/y(\d+)/, 1]
  def self.case_31 = "abc"[/\d+/].nil?
  def self.case_32 = "2024-05-06".sub("-", "/")
  def self.case_33 = "2024-05-06".gsub("-", "/")
  def self.case_34 = "a1b22c".gsub(/\d+/, "#")
  def self.case_35 = "a1b22c".gsub(/\d+/) { |d| (d.to_i * 2).to_s }
  def self.case_36 = "john smith".gsub(/(\w+) (\w+)/, '\2, \1')
  def self.case_37 = "hello".sub(/l+/) { _1.upcase }
  def self.case_38 = "a,b;c".scan(/[a-z]/).join
  def self.case_39 = "k1=v1&k2=v2".scan(/(\w+)=(\w+)/).map { |k, v| "#{v}#{k}" }.join
  def self.case_40 = "123".match?(CODE) && !"12a".match?(CODE)
  def self.case_41 = "  pad ".strip.center(7, "*")
  def self.case_42 = "hello world".first(3) + "hello world".last(2)
  def self.case_43 = "hello"[1..3] + "hello"[-1] + "hello"[1, 2]
  def self.case_44 = "Hello World".delete_prefix("Hello ").delete_suffix("d")
  def self.case_45 = "a b  c".squish.split(" ").size
  def self.case_46 = "abc".start_with?("x", "ab") && "abc".end_with?("bc")
  def self.case_47 = "b" <=> "a"
  def self.case_48 = ("apple" < "banana").to_s + "abc".casecmp?("ABC").to_s
  def self.case_49 = "ab" * 3
  def self.case_50 = "line\n".chomp + "x".ljust(3, ".") + "y".rjust(3)
  def self.case_51 = "héllo".chars.size
  def self.case_52 = "snake_case_word".split("_").map(&:capitalize).join
  def self.case_53 = "abc".index("c")
  def self.case_54 = Integer("42") + "7".to_i + "x".to_i
  def self.case_55 = (Integer("4x") rescue -1)
  def self.case_56 = [1, 2, 3].sum.to_s.rjust(3, "0")
  def self.case_57 = (1..4).map { _1 * 2 }.select(&:positive?).size
  def self.case_58 = (1..10).include?(5) && !(1...5).include?(5)
  def self.case_59 = 7.clamp(1, 5) + -3.abs + 10 / 3 + 10 % 3 + -7 / 2
  def self.case_60 = 5.between?(1, 9) && 5.positive? && !5.zero?
  def self.case_61 = (a = [3, 1, 2]; a.sort.first + a.max - a.min)
  def self.case_62 = (x = nil; x.to_s + x.to_a.size.to_s + (x || "d"))
  def self.case_63 = defined?(Lab) ? "yes" : "no"
  def self.case_64 = "str".dup + "str".freeze
  def self.case_65 = [1, [2, 3]].flatten.include?(3) ? "in" : "out"
  def self.case_66 = (v = "42"; v.respond_to?(:upcase).to_s + 42.respond_to?(:upcase).to_s)
  def self.case_67 = %w[a b].map(&:upcase).join
  def self.case_68 = "Tom".then { "Hi #{_1}" }.tap { |s| s.size }
  def self.case_69 = [nil, 1, false, "a"].map { _1 ? "t" : "f" }.join
  def self.case_70 = (unless 1 > 2 then "ok" else "no" end)
  def self.case_71 = ("ok" if 2 > 1).to_s + ("no" unless 2 > 1).to_s
  def self.case_72 = (i = 0; begin; i += 1; end while i < 3; i)
  def self.case_73 = [1, 2, 3].each_cons(2).map { |a, b| b - a }.sum
  def self.case_74 = "a-b_c".tr("-_", "  ")
  # Bits, places in a list, the last of a kind, words for an address, and what may be nil.
  def self.bracket(n) = n.to_i.positive? ? 1 << (n - 1).bit_length : 0
  def self.case_75 = [ 0, 1, 2, 3, 4, 5, 8, 9, 16, 17, 32, 33, 64, 100, 128 ].map { |n| bracket(n) }
  def self.case_76 = [ 0, 1, 2, 255, 256, 1023, -1, -2, -256, -257, 4611686018427387903 ].map { |n| [ n.bit_length, n.abs >> 3, 5 << (n.abs % 7) ] }
  def self.tally(points) = (games = [ 0, 0 ]; score = [ 0, 0 ]; points.each { |w| score[w - 1] += 1; if score[w - 1] == 3 then games[w - 1] += 1; score = [ 0, 0 ] end }; [ games, score ])
  def self.case_77 = [ [ 1, 1, 2, 1, 2, 2, 2, 1 ], [], [ 2 ], [ 1, 1, 1, 1, 1, 1, 2 ] ].map { |p| tally(p) }
  def self.case_78 = (l = %w[a b c]; l[1] = "B"; l[-1] = "z"; m = [ 1, 2, 3 ]; m[0] += 10; m[-2] *= 5; [ l, m ])
  def self.case_79 = [ %w[the of a], %w[x the y], %w[the], [] ].map { |w| [ w.rindex { |x| x.size > 1 }, w.rindex("the"), w.index { |x| x.size == 1 } ] }
  def self.case_80 = [ "Hello World", "  PSA -- Open  2024! ", "a_b-c", "x", "", "---", "Men's Final (Day 2)", "tab\there", "UPPER_lower-MiXed" ].map { |t| t.parameterize }
  def self.part(text) = (m = text.match(/(\w+)@(\w+)/); m[1].upcase_first + " at " + m[2].upcase)
  def self.case_81 = [ "ann@home", "bob@work x" ].map { |t| part(t) }
  def self.case_82 = (h = { "a" => "one" }; [ h["a"].upcase, h["a"].length, h.fetch("a").capitalize ])
end
