# frozen_string_literal: true
module Bor
  # A range of whole numbers that is kept: @span = first..last, an attribute of an object, nil where there is none. It
  # lies as a constant's range does, its two ends in one number (ranges.rb). Written with three dots it is
  # Rails' to keep, since what its end is called is then another thing than where it stops.
  # A lambda given to an object (Order.new(rate: -> { rate_of(user) })) is kept as carried.rb keeps one in a hash.
  module KeptRanges
    def on_range_node(n)
      r = super
      (@three_dots ||= {}.compare_by_identity)[r] = true if n.exclude_end?
      r
    end
    def keep_range(v, n)
      nope("a range written with three dots, kept", n) if @three_dots&.key?(v)
      a, b = v.parts.map { |x| hold(x.lit ? "#{x.lit}i64" : x.code, :int) }
      # As a constant's range lies (ranges.rb): its two ends in one number.
      emit "if #{[a, b].map { |x| "#{x.code} > 2_147_483_647 || #{x.code} < 0 - 2_147_483_648" }.join(" || ")} { fail cx.rt.elsewhere(\"a range too long to be kept here\") }"
      hold("(#{a.code} * 4_294_967_296 + (#{b.code} & 4_294_967_295))", :irange)
    end
    def whole_range?(v) = v.is_a?(V) && v.type == :range && v.parts&.size == 2 && v.parts.all? { _1.type == :int }
    def set_field(me, name, v, node = nil, init: false)
      v = keep_range(v, node) if whole_range?(v)
      v = carry(v) if v.type == :proc && v.lit.is_a?(Blk) && v.lit.node
      super(me, name, v, node, init:)
    end
    def on_instance_variable_write_node(n)
      x = n.value
      x = x.body.body[0] if x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      return super unless x.is_a?(Prism::RangeNode) && @fn.kind != :middleware && @fn.kind != :module
      v = expr(x)
      super(n.copy(value: given(whole_range?(v) ? keep_range(v, n) : v, x)))
    end
    def coerce(v, t, node = nil)
      return super unless whole_range?(v) && bare(t) == :irange
      super(keep_range(v, node), t, node)
    end
    def equal(a, b, no)
      return super unless a.type == :irange && b.type == :irange
      a, b = held(a), held(b)
      V.new("(#{a.code} #{no ? "!=" : "=="} #{b.code})", :bool)
    end
  end
  class Compiler
    prepend KeptRanges
  end
end
