module Bor
  class Compiler
    # Years and months are a length in seconds where one is asked for, and steps of the calendar beside a time.
    module Calendar
      def int_call(me, n, args, used)
        k = { year: 12, years: 12, month: 1, months: 1 }[n.name] or return super
        V.new("(#{me.code} * #{k})", :mspan)
      end
      def months(v) = v.type == :mspan ? v.code : nil
      # A number of months, which is no fixed length: a month from now is the same day of the next one.
      def mspan_call(me, n, args, used)
        case n.name
        when :ago, :from_now, :since, :until
          at = args.empty? ? "cx.rt.now" : need(expr(args[0]), n.name).then { |v| v.type == :time ? v.code : nope("#{n.name} from #{show(v.type)}", n) }
          V.new("rt.months_on(#{at}, #{%i[ago until].include?(n.name) ? "0 - #{me.code}" : me.code})", :time)
        when :to_i, :in_seconds then V.new("(#{me.code} * 2_629_746)", :int)
        end
      end
      def from_ruby(x)
        return super unless x.is_a?(ActiveSupport::Duration) && (x.parts.keys & %i[months years]).any?
        return nil unless (x.parts.keys - %i[months years]).empty? && x.parts.values.all?(Integer)
        V.new((x.parts.fetch(:months, 0) + x.parts.fetch(:years, 0) * 12).to_s, :mspan, x)
      end
      def blood(t) = t == :mspan ? "i64" : super
      def show(t) = { mspan: "a number of months", span: "a length of time" }[t] || super
      def span_call(me, n, args, used)
        case n.name
        when :to_i, :in_seconds then V.new("(#{me.code} / 1_000_000)", :int)
        else super end
      end
      def binary(a, op, b, n)
        if a.type == :time && (m = months(b)) && %i[+ -].include?(op)
          return V.new("rt.months_on(#{a.code}, #{op == :- ? "0 - #{m}" : m})", :time)
        end
        super
      end
    end
    prepend Calendar

    # strftime with a format known while building: written out piece by piece.
    LONG = { "F" => "%Y-%m-%d", "T" => "%H:%M:%S", "R" => "%H:%M", "D" => "%m/%d/%y", "x" => "%m/%d/%y", "X" => "%H:%M:%S", "r" => "%I:%M:%S %p", "c" => "%a %b %e %H:%M:%S %Y", "v" => "%e-%^b-%Y", "h" => "%b" }
    def clock(t, f, n)
      t = hold(t.code, :time)
      c = tmp
      emit "let #{c} = rt.civil(#{t.code})"
      f = f.gsub(/%([FTRDxXrch])/) { LONG[$1] }
      ps = []
      f.scan(/%([-0^_]?)(\d*)(:?[a-zA-Z%])|([^%]+)|(%)/) do |flag, width, k, plain, odd|
        next ps << (plain || odd) if plain || odd
        nope("strftime %#{flag}#{width}#{k}", n) if !width.empty? && !%w[N L].include?(k)
        num = { "Y" => ["y", 1], "m" => ["m", 2], "d" => ["d", 2], "H" => ["h", 2], "M" => ["i", 2], "S" => ["s", 2] }[k]
        blank = ->(code) { hold("cx.rt.digits_blank(#{code}, #{flag == "-" ? 1 : 2}, #{flag == "0"})", :str) }
        ps << if num && flag != "_" then hold("cx.rt.digits_str(#{c}.#{num[0]}, #{flag == "-" ? 1 : num[1]})", :str)
              elsif k == "e" then blank.("#{c}.d")
              elsif k == "k" then blank.("#{c}.h")
              elsif k == "l" then blank.("((#{c}.h + 11) % 12 + 1)")
              elsif k == "I" && flag != "_" then hold("cx.rt.digits_str((#{c}.h + 11) % 12 + 1, #{flag == "-" ? 1 : 2})", :str)
              elsif k == "y" && flag != "_" then hold("cx.rt.digits_str(#{c}.y % 100, #{flag == "-" ? 1 : 2})", :str)
              elsif k == "L" || k == "N"
                w = width.empty? ? (k == "L" ? 3 : 9) : width.to_i
                nope("strftime %#{width}#{k}", n) unless w.between?(1, 9) && flag.empty?
                hold("cx.rt.fraction(#{c}.us, #{w})", :str)
              elsif k == "j" && flag != "_" then hold("cx.rt.digits_str(rt.floor_div(#{t.code}, 86_400_000_000) - rt.days_of(#{c}.y, 1, 1) + 1, #{flag == "-" ? 1 : 3})", :str)
              elsif %w[p P].include?(k) && %w[] .none? && %w[_ 0 -].none?(flag)
                am, pm = k == "p" ? %w[AM PM] : %w[am pm]
                hold("(if #{c}.h < 12 { #{text(am)} } else { #{text(pm)} })", :str)
              elsif "BbAa".include?(k) && ["", "^"].include?(flag)
                v = hold("cx.rt.name_of_#{"Bb".include?(k) ? "month" : "day"}(#{t.code}, #{k == k.upcase})", :str)
                flag == "^" ? hold("cx.rt.upcase(#{v.code})?", :str) : v
              elsif k == "u" && flag.empty? then hold("cx.rt.digits_str(rt.modulo(rt.floor_div(#{t.code}, 86_400_000_000) + 3, 7) + 1, 1)", :str)
              elsif k == "w" && flag.empty? then hold("cx.rt.digits_str(rt.modulo(rt.floor_div(#{t.code}, 86_400_000_000) + 4, 7), 1)", :str)
              elsif k == "s" && flag.empty? then V.new("rt.floor_div(#{t.code}, 1_000_000)", :int)
              elsif k == "%" then "%"
              elsif k == "n" then "\n"
              elsif k == "t" then "\t"
              elsif k == "Z" && flag.empty? then "UTC"
              elsif k == "z" && flag.empty? then "+0000"
              elsif k == ":z" && flag.empty? then "+00:00"
              else nope("strftime %#{flag}#{width}#{k}", n) end
      end
      V.new(nil, :str, nil, squeeze(ps))
    end
  end
end
