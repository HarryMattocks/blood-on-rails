# lab_gen.rb SEED COUNT: writes a lab file of COUNT cases made by chance from the Ruby the compiler knows: objects, blocks,
# hashes, lists, case, errors, ensure, text and patterns. The same seed gives the same file. `lab.sh APP FILE` then runs
# them compiled and on CRuby.
#
# Numbers are kept small, so that none grows past 64 bits (which compiled code refuses and Ruby does not), and text is
# ASCII. Nothing divides by a value that may be zero.
class LabGen
  WORDS = %w[ant bee cat dog eel fox gnu hen ibis jay kiwi lark mole newt owl pig quail rat seal toad]
  HEAD = <<~RUBY
    module Lab
      class Fault < StandardError; end
      class Worse < Fault; end
      class Box
        attr_reader :n, :tag
        attr_accessor :extra
        def initialize(n, tag = "b") = (@n, @tag = n, tag)
        def double = Box.new(n * 2, tag)
        def label = "\#{tag}\#{n}"
        def ==(other) = other.is_a?(Box) && n == other.n
        def bigger?(other) = n > other.n
        def to_s = label
      end
      class Crate < Box
        def label = "crate:" + super
        def weight = n + 10
      end
      Pair = Data.define(:left, :right) do
        def sum = left + right
        def swap = with(left: right, right: left)
      end
      Slot = Struct.new(:key, :count)
      LIMIT = 5
      UNIT = Pair.new(left: 1, right: 1)
      BOXES = [Box.new(1, "x"), Box.new(4, "y"), Crate.new(2, "z")].freeze
      RATES = { "low" => 1, "mid" => 5, "top" => 9 }.freeze
      BUMP = ->(n) { n + 1 }
      WORD = /\\A[a-z]+\\z/
      PARTS = /([a-z]+)(\\d*)/

      def self.twice(x) = yield(yield(x))
      def self.each_of(list) = list.each { |v| yield v }
      def self.first_where(list)
        list.each { |v| return v if yield(v) }
        nil
      end
      def self.guarded(n)
        raise Fault, "over \#{n}" if n > 12
        raise Worse, "under" if n < -12
        n
      end
      def self.tally_up(list, &block) = list.map(&block).sum
      def self.joined(*parts, sep: "-") = parts.join(sep)
      def self.clip(n, lo = 0, hi: 9) = n < lo ? lo : n > hi ? hi : n
      def self.kind_of_thing(v)
        case v
        when Integer then "i\#{v}"
        when String then "s\#{v.size}"
        when nil then "nil"
        else "?"
        end
      end
  RUBY

  def initialize(seed) = @r = Random.new(seed)
  def n(max) = @r.rand(max)
  def pick(*xs) = xs[n(xs.size)]
  def word = WORDS[n(WORDS.size)]
  def small = n(9) - 2
  def fresh(kind) = (@names[kind] << "#{kind}#{@names[kind].size}").last
  # A new name for a value that was written before the name existed, so that it cannot name itself.
  def named(kind, e) = "#{fresh(kind)} = #{e}"
  def known(kind) = @names[kind].empty? ? nil : @names[kind][n(@names[kind].size)]

  # An expression of each kind. `d` is how deep it already is.
  def int(d = 0)
    return (known(:i) && n(2) == 0 ? known(:i) : small.to_s) if d > 2
    case n(22)
    when 0, 1 then small.to_s
    when 2, 3 then known(:i) || small.to_s
    when 4 then "(#{int(d + 1)} + #{int(d + 1)})"
    when 5 then "(#{int(d + 1)} - #{int(d + 1)})"
    when 6 then "(#{int(d + 2)} * #{n(3) + 1})"
    when 7 then "#{ints(d + 1)}.sum"
    when 8 then "#{ints(d + 1)}.size"
    when 9 then "#{str(d + 1)}.size"
    when 10 then "(#{bool(d + 1)} ? #{int(d + 1)} : #{int(d + 1)})"
    when 11 then "#{ints(d + 1)}.count { |v| #{bool_of("v")} }"
    when 12 then "(#{ints(d + 1)}.max || 0)"
    when 13 then "RATES.fetch(#{str(d + 2)}, #{small})"
    when 14 then "clip(#{int(d + 1)}#{pick("", ", 1", ", hi: 4", ", 2, hi: 6")})"
    when 15 then "(#{int(d + 1)} % #{n(4) + 2})"
    when 16 then "#{int(d + 1)}.abs"
    when 17 then "twice(#{int(d + 1)}) { |v| v + #{small} }"
    when 18 then "BUMP.call(#{int(d + 1)})"
    when 19 then "#{box(d + 1)}.n"
    when 20 then "tally_up(#{ints(d + 1)}) { |v| #{int_of("v")} }"
    else "(#{strs(d + 1)}.index(#{str(d + 2)}) || -1)"
    end
  end
  def int_of(v) = pick(v, "#{v} + 1", "#{v} * 2", "(#{v} > #{small} ? #{v} : 0)", "#{v} - #{small}", "#{v}.abs")
  def bool_of(v) = pick("#{v} > #{small}", "#{v}.even?", "#{v} == #{small}", "#{v} != #{small}", "#{v}.positive?", "#{v} < #{small} || #{v}.zero?")
  def str_of(v) = pick("#{v}.upcase", "#{v} + \"!\"", "#{v}.reverse", "#{v}[0]", "#{v}.capitalize", "\"<\#{#{v}}>\"")
  def bool(d = 0)
    return pick("true", "false") if d > 2
    case n(12)
    when 0 then pick("true", "false")
    when 1 then "(#{int(d + 1)} > #{int(d + 1)})"
    when 2 then "(#{int(d + 1)} == #{int(d + 1)})"
    when 3 then "#{ints(d + 1)}.include?(#{int(d + 1)})"
    when 4 then "#{str(d + 1)}.start_with?(#{str(d + 2)})"
    when 5 then "(#{bool(d + 1)} && #{bool(d + 1)})"
    when 6 then "(#{bool(d + 1)} || #{bool(d + 1)})"
    when 7 then "!#{bool(d + 1)}"
    when 8 then "#{ints(d + 1)}.#{pick("any?", "all?", "none?")} { |v| #{bool_of("v")} }"
    when 9 then "#{str(d + 1)}.match?(WORD)"
    when 10 then "(#{box(d + 1)} == #{box(d + 1)})"
    else "#{strs(d + 1)}.empty?"
    end
  end
  def str(d = 0)
    return (known(:s) && n(2) == 0 ? known(:s) : word.inspect) if d > 2
    case n(22)
    when 0, 1 then word.inspect
    when 2, 3 then known(:s) || word.inspect
    when 4 then "(#{str(d + 1)} + #{str(d + 1)})"
    when 5 then "\"\#{#{int(d + 1)}}:\#{#{str(d + 1)}}\""
    when 6 then "#{str(d + 1)}.#{pick("upcase", "capitalize", "reverse", "strip", "downcase")}"
    when 7 then "#{strs(d + 1)}.join(#{pick('","', '""', '"-"')})"
    when 8 then "(#{bool(d + 1)} ? #{str(d + 1)} : #{str(d + 1)})"
    when 9 then "#{int(d + 1)}.to_s"
    when 10 then "(#{strs(d + 1)}.first || \"none\")"
    when 11 then "#{str(d + 1)}.sub(#{pick('"a"', '"e"', "/[aeiou]/")}, #{pick('"_"', '"0"')})"
    when 12 then "#{str(d + 1)}.gsub(/[aeiou]/) { |c| c.upcase }"
    when 13 then "(#{str(d + 1)}[/[a-m]+/] || \"-\")"
    when 14 then "#{str(d + 1)}.first(#{n(3) + 1})"
    when 15 then "format(\"%03d/%s\", #{int(d + 1)}, #{str(d + 1)})"
    when 16 then "#{box(d + 1)}.label"
    when 17 then "kind_of_thing(#{pick(int(d + 1), str(d + 1), "nil")})"
    when 18 then "joined(#{str(d + 1)}, #{str(d + 1)}#{pick("", ", sep: \"+\"")})"
    when 19 then "(#{strs(d + 1)}.max_by { |w| w.size } || \"\")"
    when 20 then "(#{str(d + 1)} =~ PARTS ? \"\#{$1}|\#{$2}\" : \"no\")"
    else "#{strs(d + 1)}.#{pick("min", "max")}.to_s"
    end
  end
  def ints(d = 0)
    return "[#{Array.new(n(4)) { small }.join(", ")}]" if d > 2
    case n(14)
    when 0, 1 then "[#{Array.new(n(5)) { int(d + 2) }.join(", ")}]"
    when 2 then known(:li) || "[#{small}, #{small}]"
    when 3 then "#{ints(d + 1)}.map { |v| #{int_of("v")} }"
    when 4 then "#{ints(d + 1)}.#{pick("select", "reject")} { |v| #{bool_of("v")} }"
    when 5 then "#{ints(d + 1)}.#{pick("sort", "uniq", "reverse", "compact")}"
    when 6 then "(#{ints(d + 1)} + #{ints(d + 1)})"
    when 7 then "#{strs(d + 1)}.map(&:size)"
    when 8 then "#{ints(d + 1)}.first(#{n(3)})"
    when 9 then "RATES.values"
    when 10 then "#{ints(d + 1)}.each_with_index.map { |v, i| v * i }"
    when 11 then "BOXES.map(&:n)"
    when 12 then "#{ints(d + 1)}.filter_map { |v| v * 2 if #{bool_of("v")} }"
    else "(#{n(3)}..#{n(4) + 2}).to_a"
    end
  end
  def strs(d = 0)
    return "[#{Array.new(n(3)) { word.inspect }.join(", ")}]" if d > 2
    case n(12)
    when 0, 1 then "[#{Array.new(n(4)) { str(d + 2) }.join(", ")}]"
    when 2 then known(:ls) || "[#{word.inspect}]"
    when 3 then "#{strs(d + 1)}.map { |w| #{str_of("w")} }"
    when 4 then "#{strs(d + 1)}.select { |w| w.size > #{n(4)} }"
    when 5 then "#{strs(d + 1)}.#{pick("sort", "uniq", "reverse")}"
    when 6 then "#{ints(d + 1)}.map(&:to_s)"
    when 7 then "RATES.keys"
    when 8 then "#{str(d + 1)}.split(#{pick('"a"', '"e"', '""')})"
    when 9 then "#{strs(d + 1)}.sort_by { |w| [w.size, w] }"
    when 10 then "#{str(d + 1)}.scan(/[a-f]/)"
    else "BOXES.map { |b| b.label }"
    end
  end
  def box(d = 0)
    case n(7)
    when 0 then "Box.new(#{int(d + 2)})"
    when 1 then "Crate.new(#{int(d + 2)}, #{word.inspect})"
    when 2 then "BOXES[#{n(3)}]"
    when 3 then known(:b) || "BOXES.first"
    when 4 then "Box.new(#{int(d + 2)}).double"
    when 5 then "(BOXES.find { |b| b.n > #{small} } || Box.new(0))"
    else "BOXES.max_by(&:n)"
    end
  end
  # Something whose text shows a whole structure.
  def shown
    case n(16)
    when 0 then "#{ints}.group_by { |v| v % #{n(3) + 2} }"
    when 1 then "#{strs}.group_by(&:size).transform_values(&:size)"
    when 2 then "#{strs}.tally"
    when 3 then "#{ints}.partition { |v| #{bool_of("v")} }"
    when 4 then "#{strs}.zip(#{ints})"
    when 5 then "#{strs}.each_with_object({}) { |w, h| h[w] = w.size }"
    when 6 then "RATES.select { |_, v| v > #{small} }"
    when 7 then "RATES.map { |k, v| [v + #{small}, k] }.sort"
    when 8 then "{ a: #{int}, b: #{str}, c: #{bool} }"
    when 9 then "#{ints}.minmax"
    when 10 then "Pair.new(left: #{int}, right: #{int}).swap.to_h"
    when 11 then "[UNIT.sum, UNIT == Pair.new(left: 1, right: 1), UNIT.with(left: #{small}).left]"
    when 12 then "(s = Slot.new(#{word.inspect}, #{small}); s.count += 1; [s.key, s.count])"
    when 13 then "#{ints}.each_slice(2).to_a"
    when 14 then "RATES.to_a.flatten"
    else "#{strs}.index_by { |w| w[0] }"
    end
  end

  # One statement. It may give a name to a new value.
  def statement
    case n(16)
    when 0, 1 then named(:i, int)
    when 2, 3 then named(:s, str)
    when 4 then named(:li, ints)
    when 5 then named(:ls, strs)
    when 6 then named(:b, box)
    when 7
      v = known(:i) or return named(:i, int)
      "#{v} #{pick("+=", "-=")} #{int(1)}"
    when 8
      v = known(:i) or return named(:i, int)
      "#{ints}.each { |v| #{pick("next if v.even?; ", "break if v > 6; ", "")}#{v} += v }"
    when 9
      v = known(:i) or return named(:i, int)
      "if #{bool} then #{v} = #{int(1)} else #{v} -= 1 end"
    when 10
      s = known(:s) or return named(:s, str)
      "#{s} = case #{int(1)} when 0 then #{str(2)} when 1..3 then #{s} + \"~\" else #{s}.upcase end"
    when 11
      e = int(1)
      "#{fresh(:i)} = begin; guarded(#{e} * #{pick(1, 3, 5)}); rescue Worse; -99; rescue Fault => e; e.message.size; end"
    when 12
      e = pick("3", "LIMIT", int(2))
      v = fresh(:i)
      "#{v} = 0; #{e}.times { |k| #{v} += k }"
    when 13
      e = int(1)
      v = fresh(:s)
      "#{v} = \"\"; begin; #{v} += \"a\"; guarded(#{e} * 4); #{v} += \"b\"; rescue Fault; #{v} += \"r\"; ensure; #{v} += \"e\"; end"
    when 14
      a, b, c = int(1), int(1), bool(1)
      v = fresh(:i)
      w = fresh(:i)
      "#{v}, #{w} = #{a}, #{b}; #{v}, #{w} = #{w}, #{v} if #{c}"
    else
      v = fresh(:i)
      "#{v} = 0; k#{v} = 0; while k#{v} < #{n(5)}; k#{v} += 1; next if k#{v} == 2; #{v} += k#{v}; end"
    end
  end

  def one(i)
    @names = Hash.new { |h, k| h[k] = [] }
    body = Array.new(n(4)) { statement }
    last = Array.new(n(3) + 1) { pick(-> { int }, -> { str }, -> { bool }, -> { ints }, -> { strs }, -> { shown }, -> { "#{box}.to_s" }, -> { "first_where(#{ints}) { |v| #{bool_of("v")} }" }).call }
    "  def self.case_#{i}\n#{body.map { "    #{_1}\n" }.join}    [#{last.join(", ")}]\n  end\n"
  end

  def file(count) = HEAD + Array.new(count) { one(_1) }.join + "end\n"
end

puts LabGen.new(Integer(ARGV[0] || 1)).file(Integer(ARGV[1] || 200)) if $0 == __FILE__
