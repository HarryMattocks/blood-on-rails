# BigDecimal: which of two is more. One is kept as the text it is written in ("12.5"), so it is compared by its
# digits and never by way of a Float. A Float beside one is Rails': Ruby turns it into a decimal by rules of its own.
module Bor
  module Decimals
    # A whole number as the decimal it is.
    def as_decimal(v) = v.type == :int ? hold(settle(V.new(nil, :str, nil, [V.new("rt.w_int_text(mut cx.rt, #{v.code})", :str), ".0"])).code, :decimal) : v
    def decimal_pair?(a, b) = (a.type == :decimal && %i[decimal int].include?(b.type)) || (b.type == :decimal && a.type == :int)
    def compare(a, b, n)
      return super unless decimal_pair?(a, b)
      a, b = as_decimal(a), as_decimal(b)
      hold("rt.w_decimal_cmp(mut cx.rt, #{a.code}, #{b.code})?", :int)
    end
    def binary(a, op, b, n)
      return super unless %i[< > <= >= <=>].include?(op) && [a, b].any? { bare(settle(_1).type) == :decimal }
      a, b = need(settle(a), op), need(settle(b), :coerce)
      return super unless decimal_pair?(a, b)
      c = compare(a, b, n)
      op == :<=> ? c : V.new("(#{c.code} #{op} 0)", :bool)
    end
    def equal(a, b, no)
      a, b = settle(a), settle(b)
      a, b = b, a if bare(b.type) == :decimal
      return super unless bare(a.type) == :decimal && !%i[nil decimal].include?(bare(b.type)) && !any?(bare(b.type))
      case bare(b.type)
      when :int
        both = opt?(a.type) || opt?(b.type)
        unless both
          c = compare(a, b, nil)
          return V.new("(#{c.code} #{no ? "!=" : "=="} 0)", :bool)
        end
        a, b = [a, b].map { |v| held(coerce(v, opt(v.type))) }
        r, x, y = tmp, tmp, tmp
        emit "let #{r} = #{a.code} is .None && #{b.code} is .None"
        emit "if #{a.code} is .Some(#{x}) { if #{b.code} is .Some(#{y}) {"
        c = compare(V.new(x, :decimal), V.new(y, :int), nil)
        emit "#{r} = #{c.code} == 0 } }"
        V.new(no ? "!#{r}" : r, :bool)
      # A text is never a number, however it reads.
      when :str, :safe, :sym, :bool, :date, :time
        return V.new(no ? "true" : "false", :bool) unless opt?(a.type) && opt?(b.type)
        none = "(#{held(a).code} is .None && #{held(b).code} is .None)"
        V.new(no ? "!#{none}" : none, :bool)
      else nope("a BigDecimal compared with #{show(b.type)}") end
    end
    def decimal_call(me, n, args, used)
      said = super and return said
      return binary(me, n.name, expr(args[0]), n) if n.name == :<=> && args.size == 1
      return nil if args.any? || n.block
      me = held(me)
      sign = -> { compare(me, V.new("0", :int, 0), n).code }
      case n.name
      when :positive? then V.new("(#{sign.()} > 0)", :bool)
      when :negative? then V.new("(#{sign.()} < 0)", :bool)
      when :nonzero? then hold("(if #{sign.()} != 0 { .Some(#{me.code}) } else { Option<rt.S>.None })", [:opt, :decimal])
      when :round then V.new("(cx.rt.cast_int(rt.w_decimal_rounded(mut cx.rt, #{me.code}, 0)?) ?? 0)", :int)
      end
    end
  end
  class Compiler; prepend Decimals; end
end
