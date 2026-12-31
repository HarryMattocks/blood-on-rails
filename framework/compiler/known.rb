# frozen_string_literal: true
# A constant list of objects that never change, each holding what the program cannot keep in a row: a pattern, a
# range with an open end.
#
#   ALL = [...].map { Team.new(name:, nickname: /\b#{nick}\b/i, seasons: 2025..) }.freeze
#   ALL.find { side.match?(_1.nickname) }      ALL.select { _1.seasons.cover?(year) }
#
# The list is written in the constant, so each thing in it is known while compiling, and with it what it holds. A
# block that asks a thing for such a field does not compile for "one of them, known when the page runs"; it does for
# each of them in turn. So find, select, reject, any?, all?, none?, count and find_index over such a list are written
# out thing by thing, in the list's order and stopping where Ruby stops; what comes out is a value like any other
# (one of the objects or nil, a list of them, yes or no, a number). each, map and their kin are done that way in
# hashes.rb already. Only a block that asks for such a field by name is gone through here; any other is a loop.
module Bor
  module Known
    ONE_BY_ONE = %i[find detect select filter reject any? all? none? count find_index].freeze
    def list_call(me, n, args, used)
      vs = me.parts && me.parts[0] == :list ? me.parts[1] : nil
      mine = n.block.is_a?(Prism::BlockNode) && args.empty? && ONE_BY_ONE.include?(n.name) && vs && vs.size.between?(1, 32) &&
             vs.all? { |v| v.lit && v.type.is_a?(Array) && v.type[0] == :inst } && vs.any? { |v| holds_more?(v.type[1]) }
      return super unless mine && asks_more?(n.block, vs.map { _1.type[1] }.uniq)
      one_by_one(vs, blk_of(n.block), n)
    end
    # Whether the block asks for such a field by its name (`_1.nickname`): then it is gone through thing by thing.
    # A refusal inside a block only makes that branch Rails', so it cannot be tried the usual way first.
    def asks_more?(node, classes)
      names = (@unheld || {}).keys.select { |c, _| classes.include?(c) }.map { |_, f| f.to_s.delete_prefix("@").to_sym }
      seen = ->(x) { x.is_a?(Prism::CallNode) && names.include?(x.name) && x.receiver && x.arguments.nil? || x.compact_child_nodes.any?(&seen) }
      seen.(node)
    end
    # A constant list of modules or classes (`ALL = [ Stakes, Meeting, Streak ].freeze`): a list only the compiler
    # holds, gone through thing by thing wherever it is used (`ALL.flat_map { |rule| rule.call(x) }`).
    def from_ruby(x)
      v = super
      return v if v || !x.is_a?(Array) || x.empty? || x.size > 64 || x.none?(Module)
      vs = x.map { |e| e.is_a?(Module) ? V.new(nil, [:class, e]) : from_ruby(e) }
      vs.all? ? V.new(nil, [:arr, :mixed], nil, [:list, vs]) : nil
    end
    # Whether objects of this class hold something no row can.
    def holds_more?(c) = (@unheld || {}).any? { |(k, _), _| k == c }

    def one_by_one(vs, blk, n)
      # What the block says of one thing: the lines that work it out, and the condition.
      asked = ->(x) { lines { @fn.depth += 1; t = truth(settle(call_block(blk, [x]))); @fn.depth -= 1; t } }
      case n.name
      when :any?, :all?, :none?
        r = tmp
        emit "let #{r} = #{n.name != :any?}"
        vs.each do |x|
          code, c = asked.(x)
          emit "if #{r} == #{n.name != :any?} {"
          splice(code)
          emit "if #{n.name == :all? ? "!(#{c})" : c} { #{r} = #{n.name == :any?} }"
          emit "}"
        end
        V.new(r, :bool)
      when :count
        r = tmp
        emit "let #{r}: i64 = 0"
        vs.each { |x| code, c = asked.(x); splice(code); emit "if #{c} { #{r} += 1 }" }
        V.new(r, :int)
      when :find, :detect, :find_index
        t = n.name == :find_index ? :int : vs.map(&:type).reduce { |a, b| join(a, b) }
        r = tmp
        emit "let #{r}: #{blood([:opt, t])} = .None"
        vs.each_with_index do |x, i|
          code, c = asked.(x)
          emit "if !(#{r}.is_some()) {"
          splice(code)
          emit "if #{c} { #{r} = #{coerce(n.name == :find_index ? from_ruby(i) : x, [:opt, t]).code} }"
          emit "}"
        end
        V.new(r, [:opt, t])
      else
        list, code = gather do |add|
          vs.each do |x|
            body, c = asked.(x)
            splice(body)
            emit "if #{n.name == :reject ? "!(#{c})" : c} {"
            add.(x)
            emit "}"
          end
        end
        splice(code)
        list
      end
    end
  end
  class Compiler
    prepend Known
  end
end
