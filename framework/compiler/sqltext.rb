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
    def unitable?(t) = t == :sqld || super
    def show(t) = t == :sqld ? "the digest of SQL made of a query" : t == :sqlq ? "SQL made of a query" : t == :sqlnum ? "a number the database worked out" : t.is_a?(Array) && t[0] == :sel1 ? "a query that asks for #{t[2] || 1}" : super
    def blood(t) = t == :sqlq || t == :sqlnum || t == :sqld ? "rt.S" : super
    # Digest::SHA256.hexdigest(query.to_sql): the digest of this program's SQL, not of Rails'. It tells two queries
    # apart as Rails' does, so it may be a part of a cache key (the entry is then this program's own, never one Rails
    # wrote under its key); it is never shown, compared or put into a text.
    def class_call(me, n, args, used)
      return super unless me.type[1] == Digest::SHA256 && n.name == :hexdigest && args.size == 1 && n.block.nil? && !args[0].is_a?(Prism::SplatNode) && !args[0].is_a?(Prism::KeywordHashNode)
      x = expr(args[0])
      return hold("cx.rt.sha256(#{settle(x).code}, true)", :sqld) if x.type == :sqlq
      it = given(x, n)
      super(me, Hashes::Rewritten.new(n, [it], nil, n.name), [it], used)
    end
    def cache_part(v, n, inside)
      v = settle(v)
      v.type == :sqld ? V.new(v.code, :str) : super
    end
    def join(a, b, at = nil) = a != b && [a, b].include?(:sqlq) && ([a, b] - %i[sqlq str safe]).empty? ? :sqlq : super
    def coerce(v, t, node = nil) = t == :sqlq && %i[str safe].include?(v.type) ? V.new(settle(v).code, :sqlq) : super
    # As a piece of a text it is its letters; the text around it is then SQL made of a query too (see below).
    def to_text(v, *more) = v.is_a?(V) && v.type == :sqlq && !v.parts ? V.new(v.code, :str) : super
    def write(v)
      nope("the digest of SQL made of a query, shown on a page") if v.is_a?(V) && v.type == :sqld
      nope("SQL made of a query, shown on a page") if v.is_a?(V) && (v.type == :sqlq || (v.parts && v.parts[0] != :list && v.parts.any? { _1.is_a?(V) && _1.type == :sqlq }))
      super
    end
    def on_interpolated_string_node(n)
      r = super
      r.parts && r.parts[0] != :list && r.parts.any? { _1.is_a?(V) && _1.type == :sqlq } ? V.new(r.code, :sqlq, nil, r.parts) : r
    end

    # ---------- numbers worked out by the database ----------

    # pluck of EXTRACT(EPOCH FROM ...) or SUM(...): a number whose kind in Ruby hangs on the database (a whole number,
    # a Float, or an exact number, by its version and by what was summed). So it is a kind of its own, the number as
    # the database wrote it, of which only what all three answer alike is asked: to_f, to_i, whether it is nil.
    def raw_field(c, sql, n)
      s = sql.strip
      whole = ->(x) { d = 0; x.each_char.with_index.all? { |ch, i| d += 1 if ch == "("; d -= 1 if ch == ")"; d.positive? || i == x.size - 1 } && d.zero? }
      if (s.match?(/\AEXTRACT\s*\(\s*EPOCH\s+FROM\s.+\)\z/im) || s.match?(/\ASUM\s*\(.+\)\z/im)) && whole.(s[s.index("(")..]) && !s.include?(";")
        return Grouped::Field.new([:opt, :sqlnum], s, :sqlnum, :sqlnum)
      end
      # md5(...) of whatever stands in it: a text, or nothing where there was nothing to digest.
      return Grouped::Field.new([:opt, :str], s, :text_only, :str) if pg? && s.match?(/\Amd5\s*\(.+\)\z/im) && whole.(s[s.index("(")..]) && !s.include?(";")
      # array_agg(DISTINCT stamps.label): the texts of a column as one list, with nil where a row had none.
      if pg? && (m = s.match(/\Aarray_agg\s*\(\s*(?:DISTINCT\s+)?"?(\w+)"?\."?(\w+)"?\s*\)\z/i))
        table = (@aliases ||= {})[m[1]] || m[1]
        owner = table == :both ? nil : @app.model_of_table(table)
        k = owner && cols(owner).find { _1.name == m[2] }
        return Grouped::Field.new([:opt, [:arr, [:opt, :str]]], s, :agg_str, [:arr, [:opt, :str]]) if k && k.type == :str
      end
      super
    end
    def read_field(f, st, i)
      return hold("cx.rt.col_str(#{st}, #{i})", [:opt, :sqlnum]) if f.how == :sqlnum
      return super unless f.how == :agg_str
      pl = arrays([:opt, :str])
      r, a, parts = tmp, tmp, tmp
      emit "let #{r}: Option<u32> = .None"
      emit "if cx.rt.col_str(#{st}, #{i}) is .Some(s) { let #{parts}: Vec<Option<rt.S>> = []\nrt.w_pg_list(mut cx.rt, s, mut #{parts})\nlet #{a} = #{pl}_new([])\nfor k in 0..#{parts}.len() { #{pl}[#{a}.to_u64()].push(#{parts}[k]) }\n#{r} = .Some(#{a}) }"
      V.new(r, [:opt, [:arr, [:opt, :str]]])
    end
    def sqlnum_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      case n.name
      when :to_f then hold("rt.w_sqlnum_f(mut cx.rt, #{me.code})?", :float)
      when :to_i then hold("rt.w_sqlnum_i(mut cx.rt, #{me.code})?", :int)
      end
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
        # select("stamps.entry_id AS id"): one column under the name of another. Records read from it would not be
        # the table's rows, so here too its SQL is all that can be asked.
        if args.size == 1 && n.block.nil? && args[0].is_a?(Prism::StringNode) && (m = args[0].unescaped.match(/\A\s*([\w."]+)\s+AS\s+"?(\w+)"?\s*\z/i)) && cols(c).any? { _1.name == m[2] }
          field_of(c, m[1].delete('"'), n)
          return V.new(hold("cx.rt.rel_copy(#{me.code})", me.type).code, [:sel1, c, args[0].unescaped.strip])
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
    # squish of SQL made of a query: white space outside its values becomes single spaces. Rails squishes inside the
    # values too; a value that squish would change is Rails' to write.
    def sqlq_call(me, n, args, _used)
      return nil unless n.name == :squish && args.empty? && n.block.nil?
      hold("rt.w_sql_squish(mut cx.rt, #{settle(me).code})?", :sqlq)
    end
    def sel1_call(me, n, args, _used)
      return nil unless n.name == :to_sql && args.empty? && n.block.nil?
      c = me.type[1]
      hold("rt.w_rel_sql(mut cx.rt, #{me.code}, #{text("SELECT #{me.type[2] || 1} FROM #{tq(c)}")})?", :sqlq)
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
