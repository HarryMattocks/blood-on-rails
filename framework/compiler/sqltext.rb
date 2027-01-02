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
    def show(t) = t == :raw_rows ? "the rows of written SQL" : t == :sqld ? "the digest of SQL made of a query" : t == :sqlq ? "SQL made of a query" : t == :sqlnum ? "a number the database worked out" : t.is_a?(Array) && t[0] == :sel1 ? "a query that asks for #{t[2] || 1}" : super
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
      # A column of the model's own table, written as SQL: Rails reads what comes back by the column's name, so it is
      # the column as the model has it (an enum its word).
      if (m = s.match(/\A"?(\w+)"?\."?(\w+)"?\z/)) && m[1] == @app.table(c) && cols(c).any? { _1.name == m[2] }
        f = field_of(c, m[2], n)
        return @in_sets && !opt?(f.type) ? Grouped::Field.new([:opt, f.type], f.sql, f.how, f.of) : f
      end
      # pluck("DISTINCT tournaments.id"): the model's own column, each of its values once.
      if (m = s.match(/\ADISTINCT\s+"?(\w+)"?\."?(\w+)"?\z/i)) && m[1] == @app.table(c) && cols(c).any? { _1.name == m[2] }
        f = field_of(c, m[2], n)
        return Grouped::Field.new(f.type, "DISTINCT #{f.sql}", f.how, f.of)
      end
      # What the database names a column it worked out is the function's name: a model with an attribute of that name
      # would read it as that attribute.
      named = s[/\A\(?\s*(\w+)/, 1].to_s.downcase
      return super if %w[case grouping md5 array_agg].include?(named) && (@app.columns(c).any? { _1.name == named } || @app.model(c).method_defined?(named))
      # (CASE WHEN ... THEN 'word' ... END): one of its words, or nothing.
      if s.match?(/\A\(\s*CASE\s.+\sEND\s*\)\z/im) && whole.(s) && !s.include?(";") && s.scan(/\bTHEN\b/i).size == s.scan(/\bTHEN\s+'[^']*'/i).size && s.scan(/\bELSE\b/i).size == s.scan(/\bELSE\s+'[^']*'/i).size
        return Grouped::Field.new([:opt, :str], s, :text_only, :str)
      end
      # GROUPING(a, b): which of them a row of GROUPING SETS leaves out, as one number.
      return Grouped::Field.new(:int, s, :int, :int) if pg? && s.match?(/\AGROUPING\s*\(.+\)\z/im) && whole.(s[s.index("(")..]) && !s.include?(";")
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

    # columns, keys = COLUMNS.values, COLUMNS.keys ... pluck(*columns.map { Arel.sql(_1) }): a name given once what a
    # constant holds, and never changed, is that list written out.
    def known_length(x)
      r = super
      return r if r
      # *(cond ? [:a] : []), where the build knows which: the list of the side taken.
      t = x
      t = t.body.body[0] while t.is_a?(Prism::ParenthesesNode) && t.body.is_a?(Prism::StatementsNode) && t.body.body.size == 1
      if t.is_a?(Prism::IfNode) && t.statements&.body&.size == 1 && t.subsequent.is_a?(Prism::ElseNode) && t.subsequent.statements&.body&.size == 1
        sides = [t.statements.body[0], t.subsequent.statements.body[0]]
        if sides.all? { _1.is_a?(Prism::ArrayNode) && _1.elements.none?(Prism::SplatNode) }
          c = expr(t.predicate)
          return sides[c.lit == true ? 0 : 1].elements.map { expr(_1) } if c.lit == true || c.lit == false
        end
      end
      return unless x.is_a?(Prism::CallNode) && !x.safe_navigation? && x.name == :map && x.block.is_a?(Prism::BlockNode) && x.arguments.nil? && x.receiver.is_a?(Prism::LocalVariableReadNode)
      src = given_once_of_constant(x.receiver.name) or return
      l = expr(src)
      all = l.parts && l.parts[0] == :list ? l.parts[1] : nil
      return if all.nil? || all.size > 16
      # { |c| Arel.sql(c) } of a text that is written out is that text as SQL, its letters known.
      body = x.block.body.is_a?(Prism::StatementsNode) && x.block.body.body.size == 1 ? x.block.body.body[0] : nil
      own = x.block.parameters.is_a?(Prism::BlockParametersNode) ? x.block.parameters.parameters&.requireds&.map { _1.respond_to?(:name) ? _1.name : nil } : x.block.parameters.is_a?(Prism::NumberedParametersNode) ? [:_1] : x.block.parameters.is_a?(Prism::ItParametersNode) ? [:it] : []
      arg = body.is_a?(Prism::CallNode) && body.name == :sql && body.receiver&.slice == "Arel" && body.block.nil? && body.arguments&.arguments&.size == 1 ? body.arguments.arguments[0] : nil
      plain = own.size == 1 && own[0] && (arg.is_a?(Prism::LocalVariableReadNode) || arg.is_a?(Prism::ItLocalVariableReadNode)) && (arg.is_a?(Prism::ItLocalVariableReadNode) ? own[0] == :it : arg.name == own[0])
      return all.map { |v| V.new(settle(v).code, :sql, v.lit) } if plain && all.all? { |v| v.lit.is_a?(String) && v.type == :str }
      blk = blk_of(x.block)
      all.map { |v| call_block(blk, [v]) }
    end
    def given_once_of_constant(name)
      d = @fn.def_node or return
      found = []
      w = lambda do |n|
        if n.is_a?(Prism::MultiWriteNode) && n.rest.nil? && n.rights.empty? && (i = n.lefts.index { _1.is_a?(Prism::LocalVariableTargetNode) && _1.name == name })
          found << (n.value.is_a?(Prism::ArrayNode) && n.value.elements.size == n.lefts.size && n.value.elements.none?(Prism::SplatNode) ? n.value.elements[i] : nil)
          next w[n.value]
        end
        found << n.value if n.is_a?(Prism::LocalVariableWriteNode) && n.name == name
        found << nil if n.respond_to?(:name) && n.name == name && n.class.name.match?(/LocalVariable(?!Read|Write)/)
        found << nil if n.is_a?(Prism::CallNode) && n.receiver.is_a?(Prism::LocalVariableReadNode) && n.receiver.name == name && (Steady::CHANGE[n.name] || n.name.end_with?("!"))
        n.compact_child_nodes.each(&w)
      end
      w[d]
      v = found.size == 1 ? found[0] : nil
      const = ->(c) { c.is_a?(Prism::ConstantReadNode) || c.is_a?(Prism::ConstantPathNode) }
      v if v && (const.(v) || (v.is_a?(Prism::CallNode) && %i[values keys].include?(v.name) && v.arguments.nil? && v.block.nil? && !v.safe_navigation? && const.(v.receiver)))
    end
    # connection.select_rows(sql).map { |id, n| ... }: the rows of written SQL that only reads (looked at when the
    # program runs: it must begin SELECT or WITH and change nothing), each value as the database wrote it. How many
    # columns there are is said by the names the block takes.
    def connection_call(me, n, args, used)
      return super unless n.name == :select_rows && args.size == 1 && n.block.nil?
      x = settle(expr(args[0]))
      nope("select_rows of #{show(x.type)}", n) unless x.type == :sqlq || x.type == :sql || (x.type == :str && x.lit.is_a?(String))
      V.new(x.code, :raw_rows)
    end
    def raw_rows_call(me, n, args, used)
      ps = n.block.is_a?(Prism::BlockNode) && n.block.parameters.is_a?(Prism::BlockParametersNode) ? n.block.parameters.parameters : nil
      plain = ps && ps.optionals.empty? && ps.rest.nil? && ps.posts.empty? && ps.keywords.empty? && ps.keyword_rest.nil? && ps.block.nil? && ps.requireds.size >= 2 && ps.requireds.all?(Prism::RequiredParameterNode)
      nope("`#{n.name}` on the rows of written SQL: only map and each, with a name for each column", n) unless %i[map each].include?(n.name) && args.empty? && plain
      st = tmp
      blk = blk_of(n.block)
      row = -> { ps.requireds.each_index.map { |i| hold("cx.rt.col_str(#{st}, #{i})", [:opt, :sqlnum]) } }
      emit "let #{st}: u64 = cx.rt.sql(rt.w_reads_only(mut cx.rt, #{me.code})?)?"
      if n.name == :each
        emit "while cx.rt.step(#{st})? {"
        call_block(blk, row.())
        emit "}"
        return NIL
      end
      list, code = gather do |add|
        emit "while cx.rt.step(#{st})? {"
        add.(call_block(blk, row.()))
        emit "}"
      end
      splice(code)
      list
    end
    # SQL kept in a constant that is asked for at the start (it may differ where the app is served): what it says
    # decides what is compiled, so it is read where the app is built and the start must say the same.
    def pinned_text(v)
      m = v.code.to_s.match(/\Acx\.facts\.text\((\d+)\)\z/) or return nil
      f = facts.values[m[1].to_i]
      return nil unless f && f.ask.is_a?(Array) && f.ask[0] == "const" && f.ask.size == 2
      s = Facts::Asks.sql_const(nil, f.ask[1])
      return nil unless s.is_a?(String)
      facts.same(["sql_const", f.ask[1]], "the SQL in #{f.ask[1]}")
      s
    end
    # group(Arel.sql("GROUPING SETS ((a), (b), ())")): the database's own way of counting by several things in one
    # pass. Only pluck is asked of such a query: what its rows are is said by what is plucked.
    def grouped_call(me, n, args, used)
      return super unless me.lit.fields.any? { _1.how == :sets }
      nope("`#{n.name}` of a query grouped by written SQL", n) unless n.name == :pluck && n.block.nil?
      # A row of one set has nothing in the columns of the others: every column may be nil, whatever the table says.
      nope("pluck of a column by its name, of a query grouped by sets", n) unless args.all? { expr(_1).type == :sql }
      was, @in_sets = @in_sets, true
      begin
        super
      ensure
        @in_sets = was
      end
    end
    def rel_call(me, n, args, used)
      c = me.type[1]
      case n.name
      when :group
        if pg? && args.size == 1 && n.block.nil? && !args[0].is_a?(Prism::SplatNode)
          x = expr(args[0])
          if x.type == :sql && x.lit.is_a?(String) && x.lit.match?(/\AGROUPING SETS\s*\(.+\)\z/im) && !x.lit.include?(";")
            return V.new(nil, :grouped, Grouped::Group.new(me, [Grouped::Field.new(nil, x.lit, :sets, nil)], nil, []))
          end
          it = given(x, n)
          return super(me, Hashes::Rewritten.new(n, [it], nil, n.name), [it], used)
        end
      when :to_sql
        return super unless args.empty? && n.block.nil?
        return hold("rt.w_rel_sql(mut cx.rt, #{me.code}, #{text("SELECT #{tq(c)}.* FROM #{tq(c)}")})?", :sqlq)
      when :select
        # select(1): a query that only says whether there is a row. Its SQL is all that can be asked of it.
        if args.size == 1 && n.block.nil? && args[0].is_a?(Prism::IntegerNode) && args[0].value == 1
          return V.new(hold("cx.rt.rel_picked(#{me.code}, rt.S { v: 0 })", me.type).code, [:sel1, c])
        end
        # select("stamps.entry_id AS id"): one column under the name of another. Records read from it would not be
        # the table's rows, so here too its SQL is all that can be asked.
        if args.size == 1 && n.block.nil? && args[0].is_a?(Prism::StringNode) && (m = args[0].unescaped.match(/\A\s*([\w."]+)\s+AS\s+"?(\w+)"?\s*\z/i)) && cols(c).any? { _1.name == m[2] }
          field_of(c, m[1].delete('"'), n)
          return V.new(hold("cx.rt.rel_picked(#{me.code}, rt.S { v: 0 })", me.type).code, [:sel1, c, args[0].unescaped.strip])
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
        # where(words.map { "label ILIKE ?" }.join(" AND "), *words.map { |w| "%#{w}%" }): the same written piece once
        # for each thing of a list, and a value for each. The SQL is made of the written piece alone.
        if args.size == 2 && n.block.nil? && (j = args[0]).is_a?(Prism::CallNode) && j.name == :join && j.block.nil? && j.arguments&.arguments&.size == 1 && j.arguments.arguments[0].is_a?(Prism::StringNode) &&
           (m = j.receiver).is_a?(Prism::CallNode) && m.name == :map && m.arguments.nil? && m.block.is_a?(Prism::BlockNode) && m.block.parameters.nil? && m.receiver.is_a?(Prism::LocalVariableReadNode) &&
           m.block.body.is_a?(Prism::StatementsNode) && m.block.body.body.size == 1 && (piece = m.block.body.body[0]).is_a?(Prism::StringNode) && piece.unescaped.count("?") == 1 &&
           args[1].is_a?(Prism::SplatNode) && (vm = args[1].expression).is_a?(Prism::CallNode) && vm.name == :map && vm.arguments.nil? && vm.block.is_a?(Prism::BlockNode) &&
           vm.receiver.is_a?(Prism::LocalVariableReadNode) && vm.receiver.name == m.receiver.name
          list = settle(expr(m.receiver))
          nope("where with a piece for each of #{show(list.type)}", n) unless arr?(list.type)
          bs, at, k, cond = tmp, tmp, tmp, tmp
          emit "let #{bs}: Vec<rt.Bind> = []"
          blk = blk_of(vm.block)
          mark = nil
          walk(held(list)) do |x|
            v = settle(call_block(blk, [x]))
            nope("where with a piece for each, given #{show(v.type)}", n) unless %i[str safe].include?(v.type)
            one = []
            mark = sql_value(v, one, n)
            one.each { emit "#{bs}.push(#{_1})" }
          end
          return me if mark.nil?
          emit "let #{at} = cx.rt.begin()"
          emit "for #{k} in 0..#{bs}.len() { if #{k} > 0 { cx.rt.add(#{text(j.arguments.arguments[0].unescaped)}) }\ncx.rt.add(#{text(piece.unescaped.sub("?", mark))}) }"
          emit "let #{cond}: rt.S = cx.rt.done(#{at})"
          whole = settle(V.new(nil, :str, nil, ["(", V.new(cond, :str), ")"]))
          # No piece at all is no condition, as Rails takes an empty text.
          return hold("(if #{bs}.len() == 0 { #{me.code} } else { cx.rt.rel_where(#{me.code}, #{whole.code}, #{bs}) })", me.type)
        end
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
  module Facts::Asks
    module_function
    def sql_const(_app, name) = Object.const_get(name).then { _1.is_a?(String) ? _1.to_s : nil }
  end
end
