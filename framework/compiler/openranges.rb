# frozen_string_literal: true
# A range of whole numbers whose ends may be missing or left out, as a value of the program.
#
# ranges.rb keeps a range a constant's object holds as one number: both ends there, the last one in it. This is for the
# others (0...300, 3600.., ..2019) and for where a range is picked when the program runs.
#
# A range is held by the compiler with its two ends (core.rb), which is all it takes while the range stands where it
# is used. Where it must be one value among others (in a pair, in a list, there on one path and nil on another, picked
# out of a hash by a key known only when the program runs) it has had nowhere to be. Here it has: its two ends, either
# of which may be missing, and whether the last is left out. Only what such a value is asked here is compiled:
# cover?, include? and === of a whole number, and a condition (where(seconds: range), where(seconds: [ranges])).
module Bor
  module OpenRanges
    ENDS = [[:opt, :int], [:opt, :int], :bool].freeze
    def show(t) = t == :xrange ? "a range of whole numbers with open ends" : super
    def blood(t) = t == :xrange ? "u32" : super
    def unitable?(t) = t == :xrange || super
    def ruby_kind(t) = t == :xrange ? [Range] : super
    def bare_range?(t) = t == :range || t == :bounds
    # A range and nil, or a range and a range of the program: a range of the program, or nil.
    def join(a, b, at = nil)
      return super if a == b
      ka, kb = [a, b].map { |t| x = t.is_a?(Array) && t[0] == :opt ? t[1] : t; bare_range?(x) ? :xrange : x }
      return super unless [ka, kb].include?(:xrange) && ([ka, kb] - %i[xrange nil]).empty?
      a == :nil || b == :nil || opt?(a) || opt?(b) ? [:opt, :xrange] : :xrange
    end
    def coerce(v, t, node = nil)
      return super unless bare_range?(v.type) && (t == :xrange || t == [:opt, :xrange])
      super(ranged(v, node), t, node)
    end
    # The range as a value: both ends must be whole numbers, or missing.
    def ranged(v, node = nil)
      return v unless bare_range?(v.type) && v.code.nil? && v.parts.is_a?(Array) && v.parts.size == 2
      a, b = v.parts.map { |x| x.nil? || x.type == :nil ? nil : settle(x) }
      nope("a range of #{show((a || b).type)}, used as a value", node) unless [a, b].compact.all? { _1.type == :int }
      some = ->(x) { x ? "Option<i64>.Some(#{x.code})" : "Option<i64>.None" }
      emit "#{tuples(ENDS)}.push((#{some.(a)}, #{some.(b)}, #{v.lit == :without_end}))"
      hold("(#{tuples(ENDS)}.len() - 1).to_u32()", :xrange)
    end
    def tuple(vs) = super(vs.map { |x| bare_range?(x.type) ? ranged(x) : x })

    # ranges_by_name[key] with a key known only when the program runs: which range it is is known only then, so each
    # is made a value first.
    def options_call(me, n, args, used)
      worked_out = args[0] && ![Prism::StringNode, Prism::SymbolNode, Prism::IntegerNode].any? { args[0].is_a?(_1) }
      if %i[[] fetch dig].include?(n.name) && worked_out && me.lit.is_a?(Hash) && me.lit.values.any? { |x| x.is_a?(V) && bare_range?(x.type) && !maybe(x) }
        me = V.new(nil, :options, me.lit.transform_values { |x| x.is_a?(V) && bare_range?(x.type) && !maybe(x) ? ranged(x, n) : x })
      end
      super
    end

    def xrange_call(me, n, args, _used)
      return nil unless %i[cover? include? member? ===].include?(n.name) && args.size == 1 && n.block.nil?
      x = settle(expr(args[0]))
      return nil unless x.type == :int || x.type == [:opt, :int]
      me = held(me)
      at = "#{tuples(ENDS)}[#{me.code}.to_u64()]"
      # nil is in no range.
      return hold("(match #{x.code} { .Some(y) => rt.w_in_range(#{at}, y), .None => false })", :bool) if opt?(x.type)
      hold("rt.w_in_range(#{at}, #{x.code})", :bool)
    end

    # where(seconds: range) and where(seconds: [range, range]): each range its ends, one OR another, as Rails writes
    # them; no range at all finds nothing.
    def test_of(c, k, v, n)
      t = v.type
      one = t == :xrange || t == [:opt, :xrange]
      many = arr?(t) && (t[1] == :xrange || t[1] == [:opt, :xrange])
      return super unless (one || many) && !v.parts
      col = cols(c).find { _1.name == k.to_s } or nope("#{c} has no column #{k} the compiler can ask for", n)
      nope("a range of whole numbers asked of #{k}, a #{show(col_type(c, col))}", n) unless col.type == :int && !col_type(c, col).is_a?(Array)
      v = held(settle(v))
      rs = tmp
      emit "let #{rs}: Vec<(Option<i64>, Option<i64>, bool)> = []"
      put = lambda do |x|
        next emit("#{rs}.push(#{tuples(ENDS)}[#{x.code}.to_u64()])") unless opt?(x.type)
        # nil beside ranges asks for rows without a value: Rails' to write.
        emit "if #{x.code} is .Some(r) { #{rs}.push(#{tuples(ENDS)}[r.to_u64()]) } else { fail cx.rt.elsewhere(\"nil where a range is asked of a column\") }"
      end
      many ? walk(v) { |x| put.(x) } : put.(v)
      [:ranges, cq(c, col.name), rs]
    end
    def where(me, opts, n, wrap = nil)
      return super unless opts.is_a?(Hash)
      mine, rest = {}, {}
      opts.each do |k, v|
        t = v.is_a?(V) ? v.type : nil
        (t == :xrange || t == [:opt, :xrange] || (arr?(t) && (t[1] == :xrange || t[1] == [:opt, :xrange])) ? mine : rest)[k] = v
      end
      return super if mine.empty?
      nope("where.not with several things at once, one of them a range known only when the program runs", n) if wrap && opts.size > 1
      q = rest.empty? ? me : super(me, rest, n, wrap)
      mine.each do |k, v|
        _, name, rs = test_of(me.type[1], k, v, n)
        bs = tmp
        emit "let #{bs}: Vec<rt.Bind> = []"
        cond = hold("rt.w_ranges_cond(mut cx.rt, #{text(name)}, #{rs}, mut #{bs}, #{!!wrap})", :str)
        q = hold("cx.rt.rel_where(#{q.code}, #{cond.code}, #{bs})", me.type)
      end
      q
    end
  end
  class Compiler
    prepend OpenRanges
  end
end
