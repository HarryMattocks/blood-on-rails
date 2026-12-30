# frozen_string_literal: true
# relation.to_sql, for SQL that is put into other SQL: where("EXISTS (#{links.select(1).to_sql})").
#
# The text is the query as this program asks it, with its values written in: it says the same as the SQL Rails
# writes, but is not the same text letter for letter. So it has a kind of its own, "SQL made of a query", which may
# be put into a text (that is then of the same kind), joined, and given to `where`; it is never shown on a page,
# compared, or kept, where the letters would count. Anything else asked of it is not compiled.
module Bor
  module SqlText
    def sqlq?(t) = t == :sqlq
    def show(t) = t == :sqlq ? "SQL made of a query" : t.is_a?(Array) && t[0] == :sel1 ? "a query that asks for 1" : super
    def blood(t) = t == :sqlq ? "rt.S" : super
    def join(a, b, at = nil) = a != b && [a, b].include?(:sqlq) && ([a, b] - %i[sqlq str safe]).empty? ? :sqlq : super
    def coerce(v, t, node = nil) = t == :sqlq && %i[str safe].include?(v.type) ? V.new(settle(v).code, :sqlq) : super
    # As a piece of a text it is its letters; the text around it is then SQL made of a query too (see below).
    def to_text(v, *more) = v.is_a?(V) && v.type == :sqlq && !v.parts ? V.new(v.code, :str) : super
    def write(v)
      nope("SQL made of a query, shown on a page") if v.is_a?(V) && (v.type == :sqlq || (v.parts && v.parts[0] != :list && v.parts.any? { _1.is_a?(V) && _1.type == :sqlq }))
      super
    end
    def on_interpolated_string_node(n)
      r = super
      r.parts && r.parts[0] != :list && r.parts.any? { _1.is_a?(V) && _1.type == :sqlq } ? V.new(r.code, :sqlq, nil, r.parts) : r
    end

    def rel_call(me, n, args, used)
      c = me.type[1]
      case n.name
      when :to_sql
        return super unless args.empty? && n.block.nil?
        pick = (@picked ||= {})[me.code]
        return hold("rt.w_rel_sql(mut cx.rt, #{me.code}, #{text("SELECT #{pick || "#{tq(c)}.*"} FROM #{tq(c)}")})?", :sqlq)
      when :select
        # select(1): a query that only says whether there is a row. Its SQL is all that can be asked of it.
        if args.size == 1 && n.block.nil? && args[0].is_a?(Prism::IntegerNode) && args[0].value == 1
          return V.new(hold("cx.rt.rel_copy(#{me.code})", me.type).code, [:sel1, c])
        end
      when :from
        # from("(#{a.to_sql} UNION #{b.to_sql}) AS posts"): rows from there, under the name of the model's own table,
        # so that every column is found as before.
        if args.size == 1 && n.block.nil?
          x = expr(args[0])
          tail = x.parts && x.parts[0] != :list && x.parts.last.is_a?(String) ? x.parts.last : nil
          nope("from(...) of what is not SQL made of a query, or not under the name #{@app.table(c)}", n) unless x.type == :sqlq && tail&.match?(/\)\s+(AS\s+)?"?#{Regexp.escape(@app.table(c))}"?\s*\z/i)
          return hold("cx.rt.rel_from(#{me.code}, #{settle(x).code})", me.type)
        end
      when :where
        if args.size == 1 && n.block.nil? && !args[0].is_a?(Prism::KeywordHashNode) && !args[0].is_a?(Prism::HashNode) && !args[0].is_a?(Prism::StringNode)
          x = expr(args[0])
          if x.type == :sqlq
            cond = settle(V.new(nil, :sqlq, nil, ["(", settle(x), ")"]))
            return hold("cx.rt.rel_where(#{me.code}, #{cond.code}, [])", me.type)
          end
          it = given(x, n)
          return super(me, Hashes::Rewritten.new(n, [it], nil, n.name), [it], used)
        end
      end
      super
    end
    def sel1_call(me, n, args, _used)
      return nil unless n.name == :to_sql && args.empty? && n.block.nil?
      c = me.type[1]
      hold("rt.w_rel_sql(mut cx.rt, #{me.code}, #{text("SELECT 1 FROM #{tq(c)}")})?", :sqlq)
    end
    # Pieces of SQL joined are SQL.
    def typed_call(me, n, args, used)
      return super unless n.name == :join && (t = real_type(me)) && (arr?(t) || tup?(t)) && (arr?(t) ? t[1] == :sqlq : t[1].include?(:sqlq) && (t[1] - %i[sqlq str safe]).empty?)
      r = super
      r && %i[str safe].include?(settle(r).type) ? V.new(settle(r).code, :sqlq) : r
    end
  end
  class Compiler
    prepend SqlText
  end
end
