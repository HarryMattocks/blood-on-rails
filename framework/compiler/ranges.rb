module Bor
  # A range of whole numbers as a value of the running program: what an object of a constant holds (`counts: 3..10`).
  # It is one number with both ends in it. Only one that has its end in it and is not empty: then its ends are its
  # least and its greatest, and nothing else has to be said of it.
  module Ranges
    def packed(x)
      return unless x.instance_of?(Range) && !x.exclude_end? && [x.begin, x.end].all? { |i| i.instance_of?(Integer) && i.between?(-2**31, 2**31 - 1) } && x.begin <= x.end
      V.new((x.begin * 2**32 + (x.end & 0xffffffff)).to_s, :irange)
    end
    def blood(t) = t == :irange ? "i64" : super
    def show(t) = t == :irange ? "a range of whole numbers" : super
    def typed_call(me, n, args, used)
      return super unless me.type == [:opt, :irange] && !self.class::WHOLE.include?(n.name) && !%i[present? blank? presence try == != nil? ===].include?(n.name)
      super(need(me, n.name), n, args, used)
    end
    def irange_call(me, n, args, used)
      v = held(me)
      a, b = V.new("(#{v.code} >> 32)", :int), V.new("((#{v.code} << 32) >> 32)", :int)
      if args.empty? && !n.block
        case n.name
        when :begin, :first then return a
        when :end, :last then return b
        # A range that ends before it begins has nothing in it: its min is nil.
        when :min, :max
          emit "if #{a.code} > #{b.code} { fail cx.rt.elsewhere(\"the #{n.name} of a range with nothing in it\") }"
          return n.name == :min ? a : b
        when :size, :count, :length then return n.name == :length ? nil : hold("(if #{b.code} < #{a.code} { 0 } else { #{b.code} - #{a.code} + 1 })", :int)
        when :exclude_end? then return from_ruby(false)
        end
      end
      nope("`#{n.name}` on a range of whole numbers", n) unless %i[include? cover? === member? each map to_a].include?(n.name)
      range_call(V.new(nil, :range, nil, [a, b]), n, args, used)
    end
  end
  class Compiler
    prepend Ranges
  end
end
