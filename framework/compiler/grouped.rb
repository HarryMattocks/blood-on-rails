module Bor
  # Rows put together and counted (`group(:round).count`), what written SQL gives (`pick(Arel.sql("COUNT(*)"))`), and
  # lists given to a call with a star whose length is known here.
  module Grouped
    NIL = V.new(".None", :nil).freeze
    Group = Struct.new(:rel, :fields, :having, :binds, :more)
    # One thing a query gives: its kind in the program, the SQL that asks for it, and how it is read.
    Field = Struct.new(:type, :sql, :how, :of)

    def static?(v) = %i[grouped preloader forwarded model_name verifier connection grouped_where].include?(v.type) || super
    def blood(t) = t == :sql ? "rt.S" : super
    def show(t) = { sql: "written SQL", grouped: "a grouped query", preloader: "a preloader" }[t] || super

    # What only the compiler holds has no code of its own: used as a value of the program it is made one, or said here.
    def hold(code, type) = code.nil? ? nope("#{show(type)}, which only the compiler holds, used as a value") : super
    def coerce(v, t, node = nil)
      return V.new(v.code, t) if [v.type, t] == %i[time moment] || [v.type, t] == [[:opt, :time], [:opt, :moment]]
      return super(V.new(v.code, :moment), t, node) if v.type == :time && t == [:opt, :moment]
      # A list among several kinds, one of which is a list of what this one's things can be made: made that list first.
      if any?(t) && arr?(v.type) && v.code && !kinds_of(t).include?(v.type) && (lists = kinds_of(t).select { arr?(_1) }).size == 1 && v.type[1] != :nil
        return super(coerce(v, lists[0], node), t, node)
      end
      # Among several kinds of time, one of which is a moment: [published_at, finish].compact.max || Time.at(0).
      if bare(v.type) == :time && any?(t) && !kinds_of(t).include?(:time) && kinds_of(t).include?(:moment)
        return super(V.new(v.code, opt?(v.type) ? [:opt, :moment] : :moment), t, node)
      end
      # So many nils, as a list of things that may be nil.
      if arr?(v.type) && v.type[1] == [:opt, :never] && arr?(t) && (opt?(t[1]) || any?(t[1])) && t != v.type
        v = settle(v)
        out = new_list(t[1])
        emit "for _ in 0..#{len(v)} { #{slot(arrays(t[1]), out)}.push(#{zero(t[1])}) }"
        return out
      end
      # An empty list among lists of a kind that is known since.
      if any?(t) && any?(v.type) && kinds_of(v.type) - kinds_of(t) == [[:arr, :nil]] && kinds_of(t).count { arr?(_1) } == 1
        list = kinds_of(t).find { arr?(_1) }
        r, v = tmp, held(v)
        emit "let #{r}: Any = #{v.code}"
        emit "if #{v.code} is .K#{kind_id([:arr, :nil])}(_) { #{r} = Any.K#{kind_id(list)}(#{arrays(list[1])}_new([])) }"
        return V.new(r, t)
      end
      return super unless v.code.nil? && !v.parts && !%i[never nil].include?(v.type)
      made = real(v)
      nope("#{show(v.type)}, which only the compiler holds, used as a value", node) if made.code.nil?
      super(made, t, node)
    end

    # A hash with fixed keys that is kept under an @name is one of the program from the start.
    def on_instance_variable_write_node(n)
      return super if @fn.kind == :middleware || n.is_a?(Write)
      x = expr(n.value)
      super(Write.new(n.name, given(x.type == :options ? real(x) : x, n), n.location))
    end

    # `a && b` is nil or b where `a` is a thing or nothing: what `a` is does not come out.
    def both(n, stop_on_false)
      return super if !stop_on_false || @fn.kind == :middleware
      a = settle(expr(n.left))
      plain = opt?(a.type) && a.type[1] != :bool && !any?(a.type[1]) && !json?(a.type[1])
      return super(n.copy(left: given(a, n.left)), stop_on_false) unless plain
      a = held(a)
      @fn.depth += 1
      code, b = lines { or_rails(n.right) { settle(expr(n.right)) } }
      @fn.depth -= 1
      b = V.new("0", :never) if b.lit.is_a?(StandardError)
      b = V.new(b.code, b.type) if static?(b) && b.type != :options
      code, b = [code, b].then { |c, v| v.type == :options ? (more, v = lines { real(v) }; [c + more, v]) : [c, v] }
      t = %i[never nil].include?(b.type) ? :nil : opt(b.type)
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}" unless t == :nil
      emit "if #{truth(a)} {"
      @fn.lines.concat(code)
      unless t == :nil
        more, fit = lines { coerce(b, t) }
        @fn.lines.concat(more)
        emit "#{r} = #{fit.code}"
      end
      emit "}"
      t == :nil ? NIL : V.new(r, t)
    end

    # `x.respond_to?(:name) ? x.name : x`: on either side x is only what it can be there.
    def on_if_node(n, used: true)
      c = n.predicate
      return super unless c.is_a?(Prism::CallNode) && c.name == :respond_to? && (r = c.receiver).is_a?(Prism::LocalVariableReadNode) && (v = @fn.vars[r.name]) && opt?(v.type) && n.subsequent.is_a?(Prism::ElseNode)
      test = settle(expr(c))
      return super if test.lit == true || test.lit == false
      there = "#{held(settle(v)).code}.is_some()"
      return super unless [there, "!#{there}"].include?(test.code)
      inner = tmp
      some, none = [[n.statements, true], [n.subsequent.statements, false]].partition { |_, yes| yes == (test.code == there) }.map { _1[0][0] }
      yes = Thunk.new(-> { emit "let #{inner}: #{blood(v.type[1])} = #{v.code} ?? #{zero(v.type[1])}"; scope({ r.name => V.new(inner, v.type[1]) }, anew: false) { body(some) } }, n.location)
      no = Thunk.new(-> { scope({ r.name => NIL }, anew: false) { body(none) } }, n.location)
      branch(-> { there }, yes, no, used)
    end

    def on_interpolated_symbol_node(n)
      v = on_interpolated_string_node(n)
      lit = known_text(v)
      return from_ruby(lit.to_sym) if lit
      v = settle(v)
      V.new(v.code, :sym)
    end

    # ---------- what a query gives ----------

    # A column by its name, `table.column` as well, where the table may go by a name a join gave it.
    def field_of(c, x, n)
      return x if x.is_a?(Field)
      name = x.to_s
      k = cols(c).find { _1.name == name }
      owner, sql = c, k && cq(c, k.name)
      if k.nil? && x.is_a?(String) && (m = name.match(/\A"?(\w+)"?\."?(\w+)"?\z/))
        table = (@aliases ||= {})[m[1]] || m[1]
        nope("#{m[1]}, a name for two tables", n) if table == :both
        owner = @app.model_of_table(table) or nope("the table #{m[1]}", n)
        k = cols(owner).find { _1.name == m[2] }
        sql = "\"#{m[1]}\".\"#{m[2]}\""
      end
      k or nope("pluck of #{x.inspect}", n)
      nope("pluck of a list column", n) if k.type.is_a?(Array)
      t = col_type(owner, k)
      e = t if t.is_a?(Array)
      t = :str if e
      Field.new(k.null == false || k.name == "id" ? t : [:opt, t], sql, k.type == :json ? :str : k.type, e || t)
    end
    # Written SQL has no column to say what it gives: a count is a number, the largest or smallest of a column is what
    # the column holds, and what takes a text out of JSON is a text, looked at again when it is there.
    def raw_field(c, sql, n)
      s = sql.strip
      return Field.new(:int, s, :int, :int) if s.match?(/\Acount\((?:\*|(?:distinct\s+)?[\w."]+)\)\z/i)
      if (m = s.match(/\A(?:max|min)\(\s*([\w."]+)\s*\)\z/i))
        f = field_of(c, m[1].delete('"'), n)
        # An enum is read as the number it is kept as. SQLite keeps no kind with what it works out: a time is its text.
        how = f.how
        nope("#{s}: a time where the clock is not UTC", n) if how == :time && pg? && Time.zone_default && Time.zone_default.name !~ /\A(Etc\/)?UTC\z/
        how = :str if !pg? && %i[time date].include?(how)
        nope("#{s}, which gives a #{how}", n) unless %i[int float str time date].include?(how)
        return Field.new([:opt, how], s, how, how)
      end
      return Field.new([:opt, :str], s, :text_only, :str) if s.match?(/\A\(\s*select\s+(?:max|min)\(.*->>.*\)\z/im) || s.match?(/\A[\w."]+\s*->>\s*'[^']*'\z/)
      # A column of a table that is joined, where the database gives it as it is.
      if (m = s.match(/\A(\w+)\.\w+\z/)) && @app.model_of_table((@aliases ||= {})[m[1]].then { |a| a.is_a?(String) ? a : m[1] })
        f = field_of(c, s, n)
        return Field.new([:opt, f.how], f.sql, f.how, f.how) if %i[int str].include?(f.how) && f.of == f.how
      end
      nope("pluck of #{sql.squish.truncate(80).inspect}", n)
    end
    # Field `i` of the row that `st` stands at.
    def read_field(f, st, i)
      return hold("cx.rt.col_text_only(#{st}, #{i})?", [:opt, :str]) if f.how == :text_only
      v = hold("cx.rt.col_#{f.how}(#{st}, #{i})", [:opt, f.of])
      v = V.new("(match #{v.code} { .Some(x) => Option<rt.S>.Some(#{enum_value("x", f.of)}), .None => Option<rt.S>.None })", [:opt, :str]) if f.of.is_a?(Array)
      opt?(f.type) ? hold(v.code, f.type) : V.new("(#{v.code} ?? #{zero(f.type)})", f.type)
    end
    # The names written joins give to tables.
    def aliased(sql)
      sql.scan(/\bjoin\s+"?(\w+)"?\s+(?:as\s+)?"?(\w+)"?\s+on\b/i) do |table, as|
        @aliases = (@aliases || {}).merge(as => [nil, table].include?(@aliases&.[](as)) ? table : :both)
      end
      sql
    end

    # ---------- group ----------

    def rel_call(me, n, args, used)
      return V.new(nil, :connection) if n.name == :connection && args.empty? && !@app.find_def(@app.model(me.type[1]), :connection, singleton: true)
      return with_more(me, n, args) if n.name == :select && n.block.nil? && args.any? { |a| a.is_a?(Prism::StringNode) && a.unescaped.match?(/\sas\s/i) }
      return super unless n.name == :group && args.any? && n.block.nil?
      c = me.type[1]
      fields = args.flat_map do |a|
        v = expr(a)
        (v.lit.is_a?(Array) ? v.lit : [v.lit]).map { |x| x.is_a?(Symbol) || x.is_a?(String) ? field_of(c, x, n) : nope("group by #{a.slice}", n) }
      end
      V.new(nil, :grouped, Group.new(me, fields, nil, []))
    end
    # select("shows.*, halls.name AS hall_name"): whole records, each remembering what else was asked of its row.
    def with_more(me, n, args) = rows_with(me, more_fields(me.type[1], n, args), n)
    def more_fields(c, n, args)
      args.flat_map do |a|
        v = whole_text(expr(a))
        next (cols(c).any? { _1.name == v.lit.to_s } ? [] : nope("select of #{a.slice}", n)) if v.lit.is_a?(Symbol)
        nope("select of #{a.slice}", n) unless v.lit.is_a?(String)
        apart(v.lit).filter_map do |s|
          next if s == "#{@app.table(c)}.*" || s == "*"
          m = s.match(/\A(.+?)\s+as\s+"?(\w+)"?\z/im) or nope("select of #{s}", n)
          nope("select of #{s}, under the name of a column", n) if @app.columns(c).any? { _1.name == m[2] } || @app.model(c).method_defined?(m[2])
          f = begin
            m[1].match?(/\A[\w."]+\z/) ? field_of(c, m[1].delete('"'), n) : raw_field(c, m[1], n)
          rescue Unsupported
            # Asked for so that the query can order by it. Code that reads it does not compile.
            nil
          end
          next [m[2], Field.new(nil, m[1], nil, nil)] if f.nil?
          nope("select of #{s}", n) unless %i[int str float bool time date text_only].include?(f.how)
          # Read as the database gives it: the other model's enums and columns have no say.
          t = f.how == :text_only ? :str : f.how
          [m[2], Field.new([:opt, t], f.sql, f.how, t)]
        end
      end
    end
    # "a, f(b, c) AS d" at its own commas.
    def apart(sql)
      out, deep = [+""], 0
      sql.each_char do |ch|
        deep += 1 if ch == "("
        deep -= 1 if ch == ")"
        ch == "," && deep.zero? ? out << +"" : out.last << ch
      end
      out.map(&:strip)
    end
    def rows_with(me, more, n, g = nil)
      c = me.type[1]
      more.each { |name, f| learn([:ivar, c, :"@#{name}"], f.type[1]) if f.type }
      list, st = new_list([:obj, c]), tmp
      own = select(c)[/\ASELECT (.*) FROM /m, 1] or nope("the columns of #{c}", n)
      nope("a select of values of its own", n) if more.any? { |_, f| f.sql.include?("?") }
      head = text("SELECT #{[own, *more.map { |name, f| "#{f.sql} AS \"#{name}\"" }].join(", ")} FROM #{tq(c)}")
      emit "let #{st}: u64 = #{g ? grouped_open(g, me, head) : "cx.rt.rel_open(#{me.code}, #{head})?"}"
      emit "while cx.rt.step(#{st})? {"
      r = V.new(hold("#{model_fn(c, :load)}(mut cx, #{st})?", :node).code, [:obj, c])
      more.each_with_index { |(name, f), i| next unless f.type; v = read_field(f, st, own_count(own) + i); emit "#{rec(r)}.i_#{name} = #{v.code}" }
      emit "#{slot(arrays([:obj, c]), list)}.push(#{r.code})"
      emit "}"
      list
    end
    def grouped_open(g, rel, head) = "cx.rt.rel_grouped(#{rel.code}, #{head}, #{text(g.fields.map(&:sql).join(", "))}, #{g.having ? text(g.having) : "rt.S { v: 0 }"}, [#{g.binds.join(", ")}])?"
    def own_count(sql) = sql.count(",") + 1

    def grouped_where_call(me, n, args, _used)
      return nil unless n.name == :not
      g = me.lit
      r = where_chain_call(V.new(g.rel.code, [:where_chain, g.rel.type[1]]), n, args, true)
      V.new(nil, :grouped, Group.new(r, g.fields, g.having, g.binds, g.more))
    end
    def grouped_call(me, n, args, _used)
      g = me.lit
      return V.new(nil, :grouped_where, g) if n.name == :where && args.empty?
      c = g.rel.type[1]
      again = ->(rel) { V.new(nil, :grouped, Group.new(rel, g.fields, g.having, g.binds, g.more)) }
      case n.name
      when :select
        nope("select of a grouped query", n) if g.more || n.block
        # Whole records put together: by their own id, on which every other column hangs.
        nope("records grouped by something other than their id", n) unless g.fields.size == 1 && g.fields[0].sql == cq(c, "id")
        return V.new(nil, :grouped, Group.new(g.rel, g.fields, g.having, g.binds, more_fields(c, n, args)))
      when :to_a, :each, :map, :size, :length, :index_by, :group_by, :to_h, :filter_map, :flat_map, :first, :any?, :empty?, :reject, :sort_by, :each_with_index
        nope("`#{n.name}` of a grouped query without its own select", n) unless g.more
        list = rows_with(g.rel, g.more, n, g)
        return n.name == :to_a ? list : typed_call(list, n, args, true)
      when :order, :reorder, :limit, :where, :includes, :preload, :distinct, :joins, :left_joins, :offset, :unscope, :merge
        r = typed_call(g.rel, n, args, true)
        r && r.type == g.rel.type ? again.(r) : nope("#{n.name} of a grouped query", n)
      when :having
        sql = whole_text(expr(args[0])).lit
        nope("having with #{args[0].slice}", n) unless sql.is_a?(String)
        binds = []
        vals = args[1..].map { settle(expr(_1)) }
        nope("having with #{sql.count("?")} places and #{vals.size} values", n) if sql.count("?") != vals.size || vals.any? { _1.type == :options }
        i = -1
        sql = "(#{sql.gsub("?") { sql_value(vals[i += 1], binds, n) }})"
        V.new(nil, :grouped, Group.new(g.rel, g.fields, [g.having, sql].compact.join(" AND "), g.binds + binds, g.more))
      when :count, :sum, :maximum, :minimum
        nope("#{n.name} with a block of a grouped query", n) if n.block
        what = grouped_figure(c, n, args)
        kt = g.fields.size == 1 ? bare(g.fields[0].type) : [:tup, g.fields.map(&:type)]
        h = hash_new(kt, what.type)
        through(g, [what, *g.fields]) do |v, *ks|
          k = g.fields.size == 1 ? ks[0] : tuple(ks)
          if opt?(k.type)
            t = tmp
            emit "let .Some(#{t}) = #{k.code} else { rt.Sqlite.reset(#{@grouped_at})\nfail cx.rt.elsewhere(\"a group of rows with nothing to go by\") }"
            k = V.new(t, k.type[1])
          end
          hash_put(h, k, v)
        end
        h
      when :pluck
        fs = args.map { |a| v = expr(a); v.type == :sql ? raw_field(c, v.lit || nope("pluck of SQL that is worked out", n), n) : field_of(c, v.lit, n) }
        t = fs.size == 1 ? fs[0].type : [:tup, fs.map(&:type)]
        list = new_list(t)
        through(g, fs) { |*vs| emit "#{slot(arrays(t), list)}.push(#{coerce(vs.size == 1 ? vs[0] : tuple(vs), t).code})" }
        list
      end
    end
    def grouped_figure(c, n, args)
      return Field.new(:int, "COUNT(*)", :int, :int) if n.name == :count && (args.empty? || expr(args[0]).lit == :all)
      f = field_of(c, expr(args[0]).lit, n)
      return Field.new(:int, "COUNT(#{f.sql})", :int, :int) if n.name == :count
      nope("#{n.name} of #{args[0].slice}", n) unless f.how == :int || (n.name != :sum && %i[str date time].include?(f.how))
      return Field.new(:int, "SUM(#{f.sql})", :int, :int) if n.name == :sum && !f.of.is_a?(Array)
      nope("#{n.name} of #{args[0].slice}", n) if n.name == :sum
      Field.new(f.type, "#{n.name == :maximum ? "MAX" : "MIN"}(#{f.sql})", f.how, f.of)
    end
    # A value out of JSON where a column is asked about is one of the column's kind.
    def for_column(c, k, v, node)
      v = settle(v)
      if json?(bare(v.type)) && %i[int str bool float].include?(k.type)
        t = k.type
        v = opt?(v.type) ? coerce(held(v), [:opt, t], node) : json_as(v, t)
      end
      super(c, k, v, node)
    end
    def list_in(q, name, v, col, no, n)
      t = v.type[1]
      if json?(bare(t)) && %i[int str].include?(col.type)
        v, want = held(settle(v)), opt?(t) ? [:opt, col.type] : col.type
        list = new_list(want)
        walk(v) { |x| emit "#{slot(arrays(want), list)}.push(#{coerce(x, want).code})" }
        v = list
      end
      super
    end
    # where(favouritable: record) for a record that may be nil: only when it is not.
    def test_of(c, k, v, n)
      if v.type.is_a?(Array) && opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :obj && (r = @app.reflection(c, k.to_s)) && r.polymorphic?
        t = tmp
        emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.elsewhere(\"a condition on a record that is nil\") }"
        v = V.new(t, v.type[1])
      end
      super
    end

    # Each row of a grouped query.
    def through(g, fields)
      st = @grouped_at = tmp
      emit "let #{st}: u64 = #{grouped_open(g, g.rel, text("SELECT #{fields.map(&:sql).join(", ")} FROM #{tq(g.rel.type[1])}"))}"
      emit "while cx.rt.step(#{st})? {"
      yield(*fields.each_with_index.map { |f, i| read_field(f, st, i) })
      emit "}"
    end

    # ---------- a star before a list whose length is known ----------

    def on_call_node(n, used: true)
      if @fn.kind != :middleware && n.arguments&.arguments&.any?(Prism::SplatNode)
        list = n.arguments.arguments.flat_map { |a| (a.is_a?(Prism::SplatNode) && a.expression && (vs = known_length(a.expression))) ? vs.map { |v| given(v, a) } : [a] }
        n = n.copy(arguments: Args.new(list, n.arguments)) if list.none?(Prism::SplatNode) || list.size != n.arguments.arguments.size
      end
      super(n, used:)
    end
    Args = Struct.new(:arguments, :node) do
      def location = node.location
      def slice = node.slice
      def compact_child_nodes = arguments
      def copy(arguments:) = Args.new(arguments, node)
    end
    def known_length(x)
      if (l = written_list(x)) then return l.type == :never ? [l] : l.parts[1] end
      if x.is_a?(Prism::LocalVariableReadNode)
        v = @fn.vars[x.name] or return
        return v.parts[1] if v.parts && v.parts[0] == :list
        return tup?(v.type) ? spread(v, 0) : nil
      end
      return unless x.is_a?(Prism::CallNode) && !x.safe_navigation?
      if x.name == :divmod && x.arguments&.arguments&.size == 1 && x.block.nil?
        v = expr(x)
        return v.parts && v.parts[0] == :list ? v.parts[1] : tup?(v.type) ? spread(v, 0) : nope("`*#{x.slice}`", x)
      end
      # last.map { Arel.sql(_1) }, of a list that is written out.
      if x.name == :map && x.block.is_a?(Prism::BlockNode) && x.arguments.nil? && (r = x.receiver).is_a?(Prism::LocalVariableReadNode) && (l = @fn.vars[r.name])
        all = l.parts && l.parts[0] == :list ? l.parts[1] : (vs = listed_once(r.name)) ? vs.map { expr(_1) } : tup?(l.type) ? spread(l, 0) : nil
        return if all.nil? || all.size > 16
        blk = blk_of(x.block)
        return all.map { |v| call_block(blk, [v]) }
      end
    end

    # The things of a list a variable is given once, written out, and that nothing changes: plain values, settings and
    # constants, which say the same however often they are asked.
    def listed_once(name)
      d = @fn.def_node or return
      found = []
      w = lambda do |n|
        found << (n.value.is_a?(Prism::ArrayNode) && n.value.elements.none?(Prism::SplatNode) && same_again?(n.value) ? n.value.elements : nil) if n.is_a?(Prism::LocalVariableWriteNode) && n.name == name
        found << nil if n.respond_to?(:name) && n.name == name && n.class.name.match?(/LocalVariable(?!Read|Write)/)
        found << nil if n.is_a?(Prism::CallNode) && n.receiver.is_a?(Prism::LocalVariableReadNode) && n.receiver.name == name && (Steady::CHANGE[n.name] || n.name.end_with?("!"))
        n.compact_child_nodes.each(&w)
      end
      w[d]
      found.size == 1 ? found[0] : nil
    end
    def same_again?(n)
      case n
      when Prism::ArrayNode, Prism::ArgumentsNode then n.compact_child_nodes.all? { same_again?(_1) }
      when Prism::StringNode, Prism::SymbolNode, Prism::IntegerNode, Prism::FloatNode, Prism::TrueNode, Prism::FalseNode, Prism::NilNode, Prism::ConstantReadNode, Prism::ConstantPathNode then true
      when Prism::CallNode then n.name == :[] && n.block.nil? && n.arguments && same_again?(n.arguments) && (r = n.receiver).is_a?(Prism::CallNode) && r.arguments.nil? && r.block.nil? && (r.receiver.nil? || same_again?(r.receiver))
      end
    end

    # ---------- a method named by one of a few words ----------

    # public_send(:"#{ROUTES.fetch(mode, :match)}_path", match): each name it may be, compiled, and chosen by the word.
    def free_call(n, args, used)
      return super unless %i[public_send send __send__].include?(n.name) && args.any? && !args[0].is_a?(Prism::SplatNode)
      call = ->(name) { free_call(Hashes::Rewritten.new(n, args[1..], n.block, name.to_sym), args[1..], used) || nope("`#{name}`", n) }
      name = expr_word(args[0]) || (few_words(args[0]) ? nil : known_text(expr(args[0])))
      return call.(name) if name
      v, words = few_words(args[0])
      return super unless v
      pick = ->(at) do
        word, whole = words[at]
        return call.(whole) if at == words.size - 1
        branch(-> { "cx.rt.reads(#{v.code}, #{q(word.to_s)})" }, -> { call.(whole) }, -> { pick.(at + 1) }, used)
      end
      pick.(0)
    end
    # A way of a branch may be worked out here instead of being written in the source.
    def body(node) = node.is_a?(Proc) ? node.call : super
    def expr_word(a) = (a.is_a?(Prism::SymbolNode) || a.is_a?(Prism::StringNode)) && a.unescaped
    # A text whose every part is known.
    def known_text(v)
      return v.lit.to_s if v.lit.is_a?(String) || v.lit.is_a?(Symbol)
      all = v.parts && v.parts[0] != :list && v.parts.map { |p| p.is_a?(String) ? p : p.is_a?(V) && (p.lit.is_a?(String) || p.lit.is_a?(Symbol) || p.lit.is_a?(Integer)) ? p.lit.to_s : nil }
      all && all.none?(&:nil?) ? all.join : nil
    end
    # The word itself as a value, and every [word, name made with it] it can be.
    def few_words(a)
      return unless (a.is_a?(Prism::InterpolatedSymbolNode) || a.is_a?(Prism::InterpolatedStringNode)) && a.parts.count { !_1.is_a?(Prism::StringNode) } == 1
      x = a.parts.find { !_1.is_a?(Prism::StringNode) }
      x = x.statements.body[0] if x.is_a?(Prism::EmbeddedStatementsNode) && x.statements&.body&.size == 1
      return unless x.is_a?(Prism::CallNode) && x.name == :fetch && x.block.nil? && (x.receiver.is_a?(Prism::ConstantReadNode) || x.receiver.is_a?(Prism::ConstantPathNode)) && x.arguments&.arguments&.size == 2
      h = expr(x.receiver)
      other = expr(x.arguments.arguments[1]).lit
      return unless h.type == :options && [other, *h.lit.values.map(&:lit)].all? { _1.is_a?(Symbol) || _1.is_a?(String) }
      v = held(settle(expr(x)))
      return unless %i[sym str].include?(v.type)
      [v, [*h.lit.values.map(&:lit), other].uniq.map { |w| [w, a.parts.map { |p| p.is_a?(Prism::StringNode) ? p.unescaped : w.to_s }.join] }]
    end

    # ---------- small things ----------

    # A time out of the database beside Time.at(0), whose zone is the machine's: a moment, of which no hour is asked.
    def join(a, b, at = nil) = a != b && [a, b].all? { %i[time moment].include?(_1) } ? :moment : super
    def same(a, b, t) = t == :ztime ? "(#{a}.t == #{b}.t)" : super
    # Two JSON values, either of which may be nil.
    def equal(a, b, no)
      return super unless json?(bare(a.type)) && json?(bare(b.type)) && (opt?(a.type) || opt?(b.type))
      a, b = [a, b].map { |v| held(coerce(v, opt(v.type))) }
      r, x, y = tmp, tmp, tmp
      emit "let #{r} = #{a.code} is .None && #{b.code} is .None"
      emit "if #{a.code} is .Some(#{x}) { if #{b.code} is .Some(#{y}) { #{r} = cx.rt.json_same(#{x}, #{y})? } }"
      V.new(no ? "!#{r}" : r, :bool)
    end

    def class_call(me, n, args, used)
      k = me.type[1]
      # What is fetched beforehand changes nothing of the answer.
      # Array.new(buckets, 0): so many of a thing that is never changed in place.
      if k == Array && n.name == :new && args.size == 2 && !n.block
        many, v = need(settle(expr(args[0])), :to_int), settle(expr(args[1]))
        nope("Array.new of #{show(many.type)} things that are #{show(v.type)}", n) unless many.type == :int && %i[int float bool sym].include?(v.type)
        many, v = hold(many.code, :int), hold(v.code, v.type)
        emit "if #{many.code} < 0 { fail cx.rt.raise(.Argument, \"negative array size\") }"
        out = new_list(v.type)
        emit "for _ in 0..#{many.code} { #{slot(arrays(v.type), out)}.push(#{v.code}) }"
        return out
      end
      if k == Array && n.name == :new && args.size == 1 && !n.block && (size = expr(args[0]).lit).is_a?(Integer) && size.between?(1, 12) then return list_of([NIL] * size) end
      return V.new(nil, :preloader) if defined?(ActiveRecord::Associations::Preloader) && k == ActiveRecord::Associations::Preloader && n.name == :new
      super
    end
    def preloader_call(_me, n, args, _used) = n.name == :call && args.empty? ? NIL : nil

    def model_name_call(me, n, args, _used) = args.empty? && %i[element singular plural param_key route_key singular_route_key collection i18n_key name to_s cache_key].include?(n.name) ? from_ruby(me.lit.public_send(n.name)) : nil

    # `def self.call(...) = new(...).call`: what it was given, handed on as it is.
    def call_def(d, me, args, node, kind:, mod:, cls: @fn.raw_cls, named: {}, blk: :from_call)
      ps = params_of(d)
      # *pair into a method that names what it takes: it has to have as many things as that.
      more = args.last
      if more && more.type.is_a?(Array) && more.type[0] == :splat_of && ps && ps.rest.nil? && ps.posts.empty? && ps.optionals.empty? && (left = ps.requireds.size - args.size + 1).between?(1, 8)
        l = V.new(more.code, more.type[1])
        emit "if #{len(l)} != #{left} { fail cx.rt.elsewhere(\"a list of another length than the method takes\") }"
        args = args[0..-2] + (0...left).map { |i| hold(at(l, i.to_s), l.type[1]) }
      end
      return super unless ps && ps.keyword_rest.is_a?(Prism::ForwardingParameterNode)
      nope("... after other parameters", node) if ps.requireds.any? || ps.optionals.any?
      nope("a block handed on by ...", node) if node.is_a?(Prism::CallNode) && node.block
      keep = ->(v) { static?(v) || v.parts || v.code.nil? ? v : held(v) }
      inline(d, me, { "...": V.new(nil, :forwarded, [args.map(&keep), named.transform_values(&keep)]) }, nil, node, kind:, mod:, cls:)
    end
    def arguments(args)
      if args.last.is_a?(Prism::ForwardingArgumentsNode)
        vals, named = @fn.vars[:"..."].lit
        return [args[0..-2].map { expr(_1) } + vals, named.dup]
      end
      plain, others = args.partition { !_1.is_a?(Prism::KeywordHashNode) && !_1.is_a?(Prism::BlockArgumentNode) }
      return super unless plain.any? { _1.is_a?(Prism::SplatNode) && _1.expression }
      got = plain.map { |a| a.is_a?(Prism::SplatNode) ? [true, a.expression ? expr(a.expression) : list_of(@fn_rest || nope("* here", a)), a] : [false, expr(a), a] }
      open = got.index { |star, v, _| star && !(v.type == :nil || v.type == [:arr, :nil] || tup?(v.type) || (v.parts && v.parts[0] == :list) || v.lit.is_a?(Array)) }
      out = got[0...(open || got.size)].flat_map { |star, v, _| star ? (v.type == :nil || v.type == [:arr, :nil] ? [] : spread(v, 0, true)) : [v] }
      if open
        # From the first list whose length only the program knows, all is one list, for a method that takes the rest.
        list = got.size == open + 1 && arr?(got[open][1].type) ? settle(got[open][1]) : nil
        list ||= begin
          l, code = gather do |add|
            got[open..].each do |star, v, a|
              next add.(v) unless star
              put = ->(x) do
                if x.type == :nil then NIL
                elsif arr?(x.type) then x.type[1] == :nil ? NIL : walk(x) { |y| add.(y) }
                elsif tup?(x.type) then spread(x, 0).each { add.(_1) }
                elsif opt?(x.type) && (arr?(x.type[1]) || tup?(x.type[1]) || (x.type[1].is_a?(Array) && x.type[1][0] == :rel)) then t = tmp; emit "if #{held(x).code} is .Some(#{t}) {"; put.(real(V.new(t, x.type[1]))); emit "}"
                elsif any?(x.type) then fan(x, effect: true) { |y| put.(y); NIL }
                # *query: its records; *record: the record itself.
                elsif x.type.is_a?(Array) && x.type[0] == :rel && x.code then walk(hold("#{model_fn(x.type[1], :rows)}(mut cx, #{x.code})?", [:arr, [:obj, x.type[1]]])) { |y| add.(y) }
                elsif x.type.is_a?(Array) && x.type[0] == :obj then add.(x)
                else nope("a splat of #{show(x.type)}", a) end
              end
              put.(real(v))
            end
          end
          splice(code)
          l
        end
        out << V.new(list.code || settle(list).code, [:splat_of, list.type])
      end
      rest, named = super(others)
      [out + rest, named]
    end

    # A name given once, a word the source knows, stands for that word wherever it is read after.
    def on_local_variable_write_node(n)
      return super if @fn.kind == :middleware || @fn.depth.positive? || !n.is_a?(Prism::LocalVariableWriteNode) || !only_write?(n.name)
      x = expr(n.value)
      lit = known_text(x) if %i[str sym].include?(x.type)
      r = super(Write.new(n.name, given(x, n), n.location))
      v = @fn.vars[n.name]
      if lit && v && v.type == x.type && !v.parts && v.lit.nil? && !v.frozen? then @fn.vars[n.name] = V.new(v.code, v.type, x.type == :sym ? lit.to_sym : lit) end
      r
    end
    def only_write?(name)
      d = @fn.def_node or return false
      (@only_writes ||= {}.compare_by_identity)[d] ||= begin
        seen = Hash.new(0)
        w = lambda do |n|
          seen[n.name] += 1 if n.respond_to?(:name) && n.class.name.match?(/LocalVariable(?!Read)|ParameterNode/)
          # Changed in place: `name << "x"`.
          seen[n.receiver.name] += 2 if n.is_a?(Prism::CallNode) && n.receiver.is_a?(Prism::LocalVariableReadNode) && (Steady::CHANGE[n.name] || n.name.end_with?("!"))
          n.compact_child_nodes.each(&w)
        end
        w[d]
        seen
      end
      @only_writes[d][name] == 1
    end

    # A hash given by ** is the method's own from its first line on.
    def inline(d, me, given, blk, node, kind:, mod:, cls:)
      given.each_value { |v| (@static_at ||= {}.compare_by_identity)[v] = (@scopes || []).dup if v.is_a?(V) && v.type == :options && v.lit && !@static_at&.key?(v) }
      super
    end

    # Rails.application.message_verifier(:name).verified(token): a message nobody here signed is nil. One that was signed
    # is opened by Rails.
    def verifier_call(me, n, args, _used)
      return nil unless n.name == :verified && args.any? && args.drop(1).all? { _1.is_a?(Prism::KeywordHashNode) }
      name = me.lit
      v = Rails.application.message_verifier(name)
      kind = v.instance_variable_get(:@digest).to_s.upcase
      nope("a message verifier with #{kind}", n) unless %w[SHA1 SHA256].include?(kind) && v.instance_variable_get(:@rotations).to_a.empty?
      facts.same(["verifier_kind", name.to_s], "how messages of #{name} are signed")
      token = settle(expr(args[0]))
      return NIL if token.type == :nil
      token = need(token, :verified)
      nope("verified of #{show(token.type)}", n) unless %i[str safe].include?(token.type)
      emit "if cx.rt.signed_by(#{token.code}, #{fact(["verifier_secret", name.to_s], "the key messages of #{name} are signed with", n).code}, #{kind == "SHA1"}) { fail cx.rt.elsewhere(\"a message that was signed\") }"
      V.new("Option<rt.S>.None", [:opt, :json])
    end
    def time_words(v) = settle(V.new(nil, :str, nil, [clock(v, "%Y-%m-%d %H:%M:%S", nil), " UTC"]))
    def add_text(p) = p.is_a?(V) && p.type == :time ? super(time_words(p)) : super

    # Player.connection.quote(text)
    def connection_call(_me, n, args, _used)
      return nil unless n.name == :quote && args.size == 1
      v = need(settle(expr(args[0])), :quote)
      nope("quote of #{show(v.type)}", n) unless %i[str safe sym].include?(v.type)
      hold("cx.rt.sql_quote(#{v.code})", :str)
    end

    # config/plans.yml by Rails.application.config_for(:plans). One without code in it says the same wherever the app is
    # served, and is known here; one with code is read there (settings.rb).
    def rails_app_call(me, n, args, used)
      if n.name == :message_verifier && args.size == 1 && ((name = expr(args[0]).lit).is_a?(Symbol) || name.is_a?(String)) then return V.new(nil, :verifier, name) end
      return super unless n.name == :config_for && args.size == 1 && ((name = expr(args[0]).lit).is_a?(Symbol) || name.is_a?(String))
      file = Rails.root.join("config", "#{name}.yml")
      return super if !file.file? || file.read.include?("<%")
      # The values are remembered and not what stands for them here: a text has another place in each pass.
      whole = (@config_files ||= {})[name.to_s] ||= [plain_config(Rails.application.config_for(name.to_sym))]
      facts.same(["plain", ["config_for", name.to_s], []], "config/#{name}.yml")
      from_ruby(whole[0]) or nope("config/#{name}.yml, which holds more than plain values", n)
    end
    def plain_config(v) = v.is_a?(Hash) ? v.to_h.transform_values { plain_config(_1) } : v.is_a?(Array) ? v.map { plain_config(_1) } : v

    def date_call(me, n, args, used)
      return V.new("(#{me.code} + 2_440_588)", :int) if n.name == :jd && args.empty?
      super
    end
    def int_call(me, n, args, used)
      return hold("(if #{me.code} != 0 { Option<i64>.Some(#{me.code}) } else { .None })", [:opt, :int]) if n.name == :nonzero? && args.empty?
      return super unless %i[divmod fdiv].include?(n.name) && args.size == 1
      by = held(need(settle(expr(args[0])), n.name))
      if n.name == :fdiv
        nope("fdiv by #{show(by.type)}", n) unless %i[int float].include?(by.type)
        return hold("(#{me.lit ? "#{me.lit}i64" : me.code}.to_f64() / #{by.type == :int ? "#{by.code}.to_f64()" : by.code})", :float)
      end
      nope("divmod by #{show(by.type)}", n) unless by.type == :int
      me = held(me)
      list_of([binary(me, :/, by, n), binary(me, :%, by, n)].map { |v| hold(v.code, :int) })
    end
    def float_call(me, n, args, used)
      if n.name == :between? && args.size == 2
        me = held(me)
        a, b = args.map { |x| held(coerce(need(settle(expr(x)), :between?), :float)) }
        return V.new("(#{me.code} >= #{a.code} && #{me.code} <= #{b.code})", :bool)
      end
      return super unless n.name == :clamp && args.any?
      a, b = args.size == 1 ? expr(args[0]).then { |r| r.type == :range || (r.type == :bounds && r.lit.nil?) ? r.parts : nope("clamp to #{show(r.type)}", n) } : args.map { settle(expr(_1)) }
      nope("clamp of a Float between #{show(a.type)} and #{show(b.type)}", n) unless [a, b].all? { |v| %i[float int nil].include?(v.type) }
      v = hold(me.code, :float)
      a, b = [a, b].map { |x| x.type == :nil || x.lit ? x : held(x) }
      x, y = [a, b].map { |e| e.type == :nil ? nil : coerce(e, :float).code }
      # Two ends that are written out are compared here.
      crossed = x && y && (a.lit && b.lit ? (a.lit > b.lit ? "true" : nil) : "#{x} > #{y}")
      emit "if #{v.code} != #{v.code}#{" || #{crossed}" if crossed} { fail cx.rt.elsewhere(\"a number held between ends that hold nothing\") }"
      # The nearer end comes back as it was written: a whole number stays one.
      t = [a, b].map(&:type).include?(:int) ? union(:float, :int) : :float
      out = tmp
      emit "let #{out}: #{blood(t)} = #{coerce(v, t).code}"
      emit "if #{v.code} < #{x} { #{out} = #{coerce(a, t).code} }" if x
      emit "if #{v.code} > #{y} { #{out} = #{coerce(b, t).code} }" if y
      V.new(out, t)
    end

    # Cache names of a record: "players/7", and with the time of its last change "players/7-20261230080000000000".
    def obj_call(me, n, args, used)
      if %i[cache_key cache_key_with_version cache_version].include?(n.name) && args.empty? && !@app.find_def(me.type[1], n.name)
        c = me.type[1]
        k = @app.model(c)
        nope("#{n.name} of a #{c}", n) unless k.cache_versioning && k.cache_timestamp_format == :usec && (@app.columns(c).map(&:name) & %w[updated_at updated_on]) == %w[updated_at]
        me = held(me)
        id = hold("#{rec(me)}.c_id", [:opt, :int])
        emit "if #{id.code} is .None || #{rec(me)}.c_updated_at is .None { fail cx.rt.elsewhere(\"the cache key of a record that is new\") }"
        at = hold("(#{rec(me)}.c_updated_at ?? 0)", :time)
        stamp = clock(at, "%Y%m%d%H%M%S", n)
        stamp = settle(V.new(nil, :str, nil, [stamp, hold("cx.rt.digits_str(rt.modulo(#{at.code}, 1_000_000), 6)", :str)]))
        name = "#{k.model_name.cache_key}/"
        return settle(stamp) if n.name == :cache_version
        return settle(V.new(nil, :str, nil, [name, V.new("(#{id.code} ?? 0)", :int), *(n.name == :cache_key ? [] : ["-", stamp])]))
      end
      if n.name == :model_name && args.empty? then return V.new(nil, :model_name, @app.model(me.type[1]).model_name) end
      asked = n.name == :[] && args.size == 1 ? expr(args[0]).lit.to_s : args.empty? ? n.name.to_s : ""
      if asked != "" && (t = @types[[:ivar, me.type[1], :"@#{asked}"]]) && !@app.model(me.type[1]).method_defined?(asked) && !@app.model(me.type[1]).private_method_defined?(asked) && cols(me.type[1]).none? { _1.name == asked }
        return V.new("#{rec(held(me))}.i_#{asked}", opt(t))
      end
      # The app's own reader stands before the column's. What it asks by self[:name] or super is the column.
      c = me.type[1]
      if args.empty? && (k = cols(c).find { _1.name == n.name.to_s }) && (d = @app.find_def(c, n.name))
        return call_def(d, held(me), [], n, kind: :model, mod: @app.model(c))
      end
      if (n.name == :[] || n.name == :read_attribute) && args.size == 1 && (w = expr(args[0]).lit) && (k = cols(c).find { _1.name == w.to_s }) && @app.find_def(c, w.to_sym)
        return V.new("#{rec(held(me))}.c_#{k.name}", [:opt, col_type(c, k)])
      end
      super
    end

    # `super` in a method that stands before a column's own reader.
    def up(n, args, block, keys = nil)
      d = @fn.def_node
      if @fn.kind == :model && @fn.me && args.empty? && d.respond_to?(:name) && (k = cols(@fn.me.type[1]).find { _1.name == d.name.to_s })
        m = @app.model(@fn.me.type[1]).instance_method(d.name)
        above = m.super_method
        return V.new("#{rec(@fn.me)}.c_#{k.name}", [:opt, col_type(@fn.me.type[1], k)]) if above.nil? || above.owner.is_a?(ActiveRecord::AttributeMethods::GeneratedAttributeMethods)
      end
      super
    end

    # ---------- lists ----------

    def enumerator_call(me, n, args, used)
      op, list = me.lit
      return super unless %i[sort_by group_by].include?(op) && %i[with_index each_with_index].include?(n.name)
      off = args[0] ? held(need(settle(expr(args[0])), :with_index)) : nil
      blk = blk_of(n.block) or nope("with_index without a block", n)
      pairs, code = gather { |add| walk(list) { |x, i| add.(list_of([x, off ? hold("(#{i.code} + #{off.code})", :int) : hold(i.code, :int)])) } }
      splice(code)
      nope("group_by.with_index", n) if op == :group_by
      r = list_call(pairs, Hashes::Rewritten.new(n, [], blk, op), [], used)
      list_call(r, Hashes::Rewritten.new(n, [], Blk.new(nil, nil, ->(p, *) { spread(p, 2)[0] }), :map), [], used)
    end

    # ---------- locals handed on in a hash ----------

    # What the program ever puts under a name: `{ draw: Draw.new }` says what a partial is given that is handed `**hash`.
    def to_hash(v, t = nil)
      if v.type == :options && @fn.kind != :middleware
        v.lit.each do |k, x|
          next unless k.is_a?(Symbol)
          t2 = real_type(x)
          seen = (@under ||= {})[k] ||= []
          next if t2 == :nil || seen.include?(t2) || seen.size > 8
          seen << t2
          @changed = true
        end
      end
      super
    end
    # render "tabs/#{tab}", **locals: each partial it may be takes what its own `locals:` line names.
    def write_tag_render(n, args, block)
      k = args.last
      return super unless block.nil? && args.size == 2 && k.is_a?(Prism::KeywordHashNode) && k.elements.size == 1 && k.elements[0].is_a?(Prism::AssocSplatNode) && k.elements[0].value
      h = expr(k.elements[0].value)
      h = need(h, :to_hash) if opt?(h.type) && hash?(h.type[1])
      return super unless hash?(h.type) && h.type[1] == :sym
      h = held(h)
      first = expr(args[0])
      names = first.lit.is_a?(String) ? [first.lit] : partials_like(first, n)
      s = held(settle(first))
      names.each_with_index do |name, i|
        emit "#{"} else " if i.positive?}if cx.rt.same(#{s.code}, #{text(name)}) {"
        code, = lines { or_rails(n) { partial(name, locals_from(h, name, n)); NIL } }
        @fn.lines.concat(code)
      end
      emit "} else { fail cx.rt.elsewhere(#{q("a partial that is not there (#{@fn.file})")}) }"
      NIL
    end
    def locals_from(h, name, n)
      path = name.include?("/") ? "#{File.dirname(name)}/_#{File.basename(name)}" : nope("render of #{name} without its folder", n)
      v = @app.view(path, @fn.format || "html") or nope("no partial #{name}", n)
      ps = strict_locals(v)
      nope("a partial that does not say what it takes (#{v.file})", n) if !ps || ps == :none || ps.keyword_rest
      # Every name it is given must be one of its own.
      names = ps.keywords.map { q(_1.name.to_s) }
      walk(h) { |k, _| emit "if !cx.rt.one_of(#{k.code}, [#{names.join(", ")}]) { fail cx.rt.elsewhere(\"a partial given other names than it takes\") }" }
      ps.keywords.to_h do |k|
        ts = (@under || {})[k.name].to_a & kinds_of(h.type[2])
        # Not known by its name: whatever the hash holds.
        ts = [bare(h.type[2])] unless ts.size == 1
        there = hash_at(h, from_ruby(k.name))
        got = held(hash_get(h, from_ruby(k.name)))
        if k.is_a?(Prism::RequiredKeywordParameterNode)
          got = need(got, k.name) if opt?(got.type)
          next [k.name, held(coerce(got, ts[0], n))]
        end
        # One it may be without: what it says it is then.
        plain = settle(expr(k.value))
        t = join(opt?(got.type) || any?(got.type) ? opt(ts[0]) : ts[0], plain.type)
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        a, = lines { emit "#{out} = #{coerce(coerce(got, opt(ts[0]), n), t, n).code}" }
        b, = lines { emit "#{out} = #{coerce(plain, t, n).code}" }
        emit "if #{there} >= 0 {"
        @fn.lines.concat(a)
        emit "} else {"
        @fn.lines.concat(b)
        emit "}"
        [k.name, V.new(out, t)]
      end
    end

    # A partial given a hash the source spells out (`loading: {}`) is written out where it is rendered.
    def partial(name, locals)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      v = @app.view("#{dir}/_#{base}", @fn.format || "html")
      ps = v && strict_locals(v)
      # `**`: whatever else it is given is not looked at.
      locals = locals.slice(*ps.keywords.map(&:name)) if ps && ps != :none && ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && ps.keyword_rest.name.nil?
      more = ps && ps != :none && ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && ps.keyword_rest.name
      return super unless (more || locals.any? { |_, v| v.type == :options }) && @fn.kind != :middleware
      partial_here(name, locals, nil)
    end

    # A list the source spells out, of classes or made into them, stays with the compiler.
    # A block that makes a method's name of what it is given is compiled for each thing of a short list.
    def names_methods?(blk)
      return false unless blk.is_a?(Prism::BlockNode)
      (@names_methods ||= {}.compare_by_identity).fetch(blk) do
        w = ->(x) { (x.is_a?(Prism::CallNode) && %i[public_send send association read_attribute].include?(x.name) && x.arguments && !x.arguments.arguments[0].is_a?(Prism::SymbolNode) && !x.arguments.arguments[0].is_a?(Prism::StringNode)) || (x.is_a?(Prism::CallNode) && x.receiver.nil? && %i[format sprintf].include?(x.name) && x.arguments&.arguments&.first.is_a?(Prism::LocalVariableReadNode)) || (x.is_a?(Prism::CallNode) && x.name == :[] && x.arguments&.arguments&.first.then { _1.is_a?(Prism::InterpolatedSymbolNode) || _1.is_a?(Prism::InterpolatedStringNode) } && x.receiver.is_a?(Prism::SelfNode)) || x.compact_child_nodes.any?(&w) }
        @names_methods[blk] = w.(blk)
      end
    end
    def static_map(me, n)
      if %i[map each].include?(n.name) && names_methods?(n.block) && (vs = me.parts && me.parts[0] == :list && me.parts[1]) && vs.size.between?(1, 12) && vs.all? { _1.lit.is_a?(Symbol) || _1.lit.is_a?(String) }
        blk = blk_of(n.block)
        got = vs.map { |v| r = call_block(blk, [v]); n.name == :map && !r.parts ? settle(r) : r }
        return n.name == :map ? list_of(got) : me
      end
      return unless n.name == :map && n.block && (vs = me.parts && me.parts[0] == :list && me.parts[1]) && vs.any? && vs.size <= 32
      return unless vs.any? { static?(_1) && !_1.parts && _1.type != :options } || (vs.size <= 8 && vs.all? { _1.type == :options }) || (n.block.is_a?(Prism::BlockArgumentNode) && n.block.expression.is_a?(Prism::SymbolNode) && n.block.expression.unescaped == "constantize" && vs.all? { _1.lit.is_a?(String) })
      blk = blk_of(n.block)
      list_of(vs.map { |v| call_block(blk, [v]) })
    end
    FRESH = %i[dup clone map select filter reject compact uniq to_a sort_by sort + - first last take drop flat_map filter_map reverse].freeze
    def list_call(me, n, args, used)
      if (r = static_map(me, n)) then return r end
      if n.name == :[]= && args.size == 2 && opt?((i = settle(expr(args[0]))).type)
        args = [given(need(i, :[]=), n), args[1]]
        return super(me, Hashes::Rewritten.new(n, args, nil, :[]=), args, used)
      end
      # `row << more` as the last word on a row that is a pair or a triple: a longer one.
      if n.name == :<< && args.size == 1 && (n.receiver.is_a?(Prism::LocalVariableReadNode)) && (tup?(me.type) || (me.parts && me.parts[0] == :list)) && last_read?(n)
        return list_of(spread(me, 0) + [settle(expr(args[0]))])
      end
      if %i[max_by min_by].include?(n.name) && args.size == 1 && n.block then return best_of(me, n, args) end
      case n.name
      when :insert, :push, :append, :<<, :unshift, :prepend
        # A list just made, given a thing of another kind: nobody else holds it, so a wider one takes its place.
        r = n.receiver
        if r.is_a?(Prism::CallNode) && FRESH.include?(r.name) && r.block.nil? && args.none?(Prism::SplatNode) && arr?((me = real(me)).type)
          me = held(me)
          vals = (n.name == :insert ? args[1..] : args).map { |a| v = real(expr(a)); hold(v.code, v.type) }
          t = me.type[1]
          want = vals.map(&:type).reduce(t == :nil ? nil : t) { |a, b| a.nil? ? b : join(a, b) }
          if want && want != t
            wide = new_list(want)
            walk(me) { |x| emit "#{slot(arrays(want), wide)}.push(#{coerce(x, want).code})" } unless t == :nil
            me = wide
          end
          args = [*(args[0] if n.name == :insert), *vals.map { given(_1, n) }].compact
          return super(me, Hashes::Rewritten.new(n, args, nil, n.name), args, used)
        end
      when :chunk_while, :slice_when
        blk = blk_of(n.block) or nope("#{n.name} without a block", n)
        me = held(as_list(me))
        t = me.type[1]
        return list_of([]) if t == :nil
        out, part, before = hold("#{arrays(me.type)}_new([])", [:arr, me.type]), tmp, tmp
        emit "let #{part}: u32 = #{arrays(t)}_new([])"
        emit "let #{before}: #{blood(t)} = #{zero(t)}"
        walk(me) do |x, i|
          emit "if #{i.code} > 0 {"
          c = truth(settle(call_block(blk, [V.new(before, t), x])))
          emit "if #{n.name == :chunk_while ? "!(#{c})" : c} { #{slot(arrays(me.type), out)}.push(#{part})\n#{part} = #{arrays(t)}_new([]) }"
          emit "}"
          emit "#{slot(arrays(t), V.new(part, me.type))}.push(#{x.code})"
          emit "#{before} = #{x.code}"
        end
        emit "if #{slot(arrays(t), V.new(part, me.type))}.len() > 0 { #{slot(arrays(me.type), out)}.push(#{part}) }"
        return out
      when :each_index
        if args.empty?
          count = need(list_call(me, Hashes::Rewritten.new(n, [], nil, :size), [], true), :size)
          return typed_call(V.new(nil, :range, nil, [from_ruby(0), binary(count, :-, from_ruby(1), n)]), Hashes::Rewritten.new(n, [], n.block, :each), [], used) if n.block
          return typed_call(V.new(nil, :range, nil, [from_ruby(0), binary(count, :-, from_ruby(1), n)]), Hashes::Rewritten.new(n, [], nil, :to_a), [], used)
        end
      end
      super
    end
    # Whether nothing in the method reads the receiver after this place.
    def last_read?(n)
      d = @fn.def_node or return false
      from = n.location.end_offset
      later = ->(x) { (x.is_a?(Prism::LocalVariableReadNode) && x.name == n.receiver.name && x.location.start_offset >= from) || x.compact_child_nodes.any?(&later) }
      !later.(d)
    end
    # max_by(3) { ... }: the three, largest first. Which of two alike comes first Ruby leaves open: then Rails says.
    def best_of(me, n, args)
      k = held(need(settle(expr(args[0])), n.name))
      blk = blk_of(n.block)
      me = held(as_list(me))
      return me if me.type[1] == :nil
      keys = list_call(me, Hashes::Rewritten.new(n, [], blk, :map), [], true)
      keys = held(settle(keys))
      nope("#{n.name} by #{show(keys.type[1])}", n) unless %i[int float str].include?(bare(keys.type[1]))
      if opt?(keys.type[1])
        solid = new_list(keys.type[1][1])
        walk(keys) { |x| emit "#{slot(arrays(solid.type[1]), solid)}.push(#{need(x, :<=>).code})" }
        keys = solid
      end
      order = ordered(me, Hashes::Rewritten.new(n, [], blk, :sort_by), [], blk)
      ks = held(settle(list_call(keys, Hashes::Rewritten.new(n, [], nil, :sort), [], true)))
      if n.name == :max_by then order, ks = reversed(order), reversed(ks) end
      i = tmp
      emit "for #{i} in 1..std.num.min(#{len(ks)}, (#{k.code} + 1).to_u64()) { if #{equal(V.new("#{slot(arrays(ks.type[1]), ks)}[#{i}]", ks.type[1]), V.new("#{slot(arrays(ks.type[1]), ks)}[#{i} - 1]", ks.type[1]), false).code} { fail cx.rt.elsewhere(\"#{n.name} of things alike\") } }"
      list_call(order, Hashes::Rewritten.new(n, [given(k, n)], nil, :first), [given(k, n)], true)
    end
    # 5.minutes * 2
    def binary(a, op, b, n)
      if %i[- & |].include?(op) && (arr?(real_type(a)) || tup?(real_type(a))) then return list_call(real(a), Hashes::Rewritten.new(n, [given(b, n)], nil, op), [given(b, n)], true) end
      # Two numbers the source spells out: Blood would not know their kind, and the answer is known.
      if %i[< > <= >=].include?(op) && a.type == :int && b.type == :int && [a, b].all? { _1.code.to_s.match?(/\A(?:\d+|\(0 - \d+\))\z/) }
        x, y = [a, b].map { |v| v.code.start_with?("(") ? -v.code[/\d+/].to_i : v.code.to_i }
        return from_ruby(x.public_send(op, y))
      end
      # Ruby has no number and nil together: the error is Rails' to answer.
      a = need(a, :+) if op == :+ && opt?(a.type) && (arr?(a.type[1]) || tup?(a.type[1]))
      if op == :+ && arr?(real_type(a)) && [b, V.new("0", bare(b.type))].any? { arr?(real_type(_1)) || tup?(real_type(_1)) || (_1.type.is_a?(Array) && _1.type[0] == :rel) } then return plus_lists(a, b, n) end
      if op == :+ && a.type == :safe && b.type == :str && @fn.kind != :middleware then return settle(V.new(nil, :safe, nil, [a, hold("cx.rt.escaped(#{settle(b).code})", :safe)])) end
      b = V.new("0", :nil) if kinds_of(b.type) - %i[nil never] == []
      b = need(b, :coerce) if b.type == :nil && %i[+ - * / % < > <= >=].include?(op) && %i[int float].include?(bare(a.type))
      # A whole number by a length of whole seconds the source spells out: a whole number, as Ruby divides two of them.
      if op == :/ && a.type == :int && b.type == :span && b.lit.is_a?(ActiveSupport::Duration) && b.lit.value.is_a?(Integer) && b.lit.value != 0
        return V.new("rt.floor_div(#{held(a).code}, #{b.lit.value})", :int)
      end
      if op == :* && [a, b].map(&:type).sort_by(&:to_s) == %i[int span]
        x, y = a.type == :span ? [a, b] : [b, a]
        return from_ruby(x.lit * y.lit) if x.lit.is_a?(ActiveSupport::Duration) && y.lit.is_a?(Integer)
      end
      super
    end
    # A list and one that may be nil: nil is an error in Ruby.
    def plus_lists(a, b, n)
      b = typed_call(b, Hashes::Rewritten.new(n, [], nil, :to_a), [], true) if b.type.is_a?(Array) && b.type[0] == :rel
      super(a, opt?(b.type) && (arr?(b.type[1]) || tup?(b.type[1])) ? need(b, :+) : b, n)
    end

    # An enum's own map (Article.statuses) answers to symbols and to texts.
    def enum_words(v) = v.tap { (@either_key ||= {}.compare_by_identity)[v.lit] = true if v.type == :options }
    def options_call(me, n, args, used)
      return me if n.name == :deep_dup && args.empty?
      return V.new(nil, :options, me.lit.transform_keys { _1.is_a?(String) ? _1.to_sym : _1 }) if n.name == :symbolize_keys && args.empty? && me.lit && !@either_key&.key?(me.lit)
      # options.merge!(title: word), likewise.
      if %i[merge! update].include?(n.name) && args.size == 1 && !n.block && (r = n.receiver).is_a?(Prism::LocalVariableReadNode) && @fn.vars[r.name].equal?(me) && (at = @static_at&.[](me)) && at == (@scopes || []) && (o = expr(args[0])).type == :options
        now = V.new(nil, :options, over(me.lit, o.lit))
        @static_at[now] = at
        return @fn.vars[r.name] = now
      end
      # options.delete(:class), on the path where the name was given its hash: from here on it is the hash without it.
      if n.name == :delete && args.size == 1 && !n.block && (r = n.receiver).is_a?(Prism::LocalVariableReadNode) && @fn.vars[r.name].equal?(me) && (at = @static_at&.[](me)) && at == (@scopes || []) && !(k = expr(args[0]).lit).nil?
        now = V.new(nil, :options, me.lit.except(k))
        @static_at[now] = at
        @fn.vars[r.name] = now
        return me.lit[k] || NIL
      end
      if @either_key&.key?(me.lit) && args.any? && %i[[] fetch dig key? has_key? include? member?].include?(n.name)
        k = expr(args[0])
        k = k.lit.is_a?(Symbol) ? from_ruby(k.lit.to_s) : settle(k).then { |v| bare(v.type) == :sym ? V.new(v.code, opt?(v.type) ? [:opt, :str] : :str) : v }
        args = [given(k, n), *args.drop(1)]
        return super(me, Hashes::Rewritten.new(n, args, n.block, n.name), args, used)
      end
      super
    end
    def once(h)
      nope("an enum's map kept under a name") if @either_key&.key?(h)
      super
    end

    # found.default = []: what a key that is not there gives.
    def hash_call(me, n, args, used)
      if n.name == :default= && args.size == 1
        v = real(expr(args[0]))
        vt = me.type[2]
        return v if void?(vt)
        nope("a default of #{show(v.type)} for a hash of #{show(vt)}", n) unless arr?(vt) && arr?(v.type) && (v.type[1] == :nil || v.type == vt)
        learn([:hash_default], :bool)
        @pools["h_def"] = "(u32, u32)"
        v = v.type[1] == :nil ? hold("#{arrays(vt[1])}_new([])", vt) : v
        emit "cx.h_def.push((#{me.code}, #{v.code}))"
        return v
      end
      # slice(*names), for names known only when the program runs, in the order they are named.
      if n.name == :slice && args.size == 1 && args[0].is_a?(Prism::SplatNode) && n.block.nil?
        return slice_by(me, as_list(expr(args[0].expression)), n)
      end
      return me if void?(me.type[1]) && args.empty? && %i[stringify_keys symbolize_keys deep_stringify_keys deep_symbolize_keys].include?(n.name)
      nope("`#{n.name}` of a hash with a default of its own", n) if %i[default default_proc].include?(n.name)
      super
    end
    # The hash cut down to the names of a list, in the order they are named.
    def slice_by(me, ks, n)
      out = hash_new(me.type[1], me.type[2])
      return out if void?(me.type[1]) || void?(me.type[2]) || ks.type[1] == :nil
      # A name that is nil is no key of a hash whose keys are never nil; a number is no key of a hash of texts.
      # Names that may each be of several kinds (a list read back from a store): one of the keys' kind is looked up,
      # and what can never be a key of this hash (a text among numbers, nil) finds nothing.
      if any?(ks.type[1])
        key = bare(me.type[1])
        keys = any?(key) ? kinds_of(key) : [key]
        never = ->(t) { keys == [:int] ? t != :int : (keys - %i[str safe sym]).empty? && %i[int float bool nil].include?(t) }
        hit = lambda do |k|
          k = held(coerce(k, me.type[1]))
          at = hash_at(me, k)
          emit "if #{at} >= 0 {"
          hash_put(out, k, V.new("#{hvals(me)}[#{at}.to_u64()]", me.type[2]))
          emit "}"
        end
        walk(ks) do |k|
          fan(held(k), effect: true) do |x|
            # (nil is a key only of a hash whose keys may be nil)
            if x.type == key || (x.type == :nil && opt?(me.type[1])) then hit[x]
            elsif !never[x.type] then nope("slice of a hash of #{show(me.type[1])} by #{show(x.type)}", n) end
            Compiler::NIL
          end
        end
        return out
      end
      maybe = ks.type[1] != me.type[1] && opt?(ks.type[1])
      kt = maybe ? ks.type[1][1] : ks.type[1]
      return out if kt == :int && (any?(me.type[1]) ? kinds_of(me.type[1]) : [me.type[1]]).all? { %i[str safe sym].include?(_1) }
      nope("slice of a hash of #{show(me.type[1])} by #{show(ks.type[1])}", n) unless kt == me.type[1]
      one = lambda do |k|
        k = held(k)
        at = hash_at(me, k)
        emit "if #{at} >= 0 {"
        hash_put(out, k, V.new("#{hvals(me)}[#{at}.to_u64()]", me.type[2]))
        emit "}"
      end
      walk(ks) { |k| maybe ? some(held(k), &one) : one[k] }
      return out
    end
    def hash_get(h, k)
      r = super
      return r unless @types[[:hash_default]] && arr?(h.type[2])
      @pools["h_def"] = "(u32, u32)"
      @fns[[:plain, "hash_default"]] ||= ["fn hash_default(cx: Cx, h: u32) -> Option<u32> {", "let i = cx.h_def.len()", "while i > 0 { i -= 1", "if cx.h_def[i].0 == h { return .Some(cx.h_def[i].1) } }", ".None", "}"]
      hold("(if #{held(r).code} is .None { hash_default(cx, #{h.code}) } else { #{r.code} })", r.type)
    end

    # ---------- JSON ----------

    # The later of two JSON values: texts beside texts (dates as JSON has them); any other is for Rails.
    def compare(a, b, n)
      return super(V.new(a.code, :time), V.new(b.code, :time), n) if [a, b].any? { _1.type == :moment } && [a, b].all? { %i[time moment].include?(_1.type) }
      return super unless json?(a.type) && json?(b.type)
      super(json_as(a, :str), json_as(b, :str), n)
    end

    # nil.to_h is an empty hash, and so is a JSON value that is one.
    def typed_call(me, n, args, used)
      if opt?(me.type) && json?(me.type[1]) && args.empty? && n.block.nil? && %i[to_h to_hash].include?(n.name)
        nope("to_hash of nil", n) if n.name == :to_hash
        me = held(me)
        r = hold(text("{}"), me.type[1])
        emit "if #{me.code} is .Some(x) { #{r.code} = cx.rt.json_only(x, '{')? }"
        return r
      end
      if %i[public_send send __send__].include?(n.name) && args[0].is_a?(Prism::InterpolatedStringNode) | args[0].is_a?(Prism::InterpolatedSymbolNode) && (name = known_text(expr(args[0])))
        return typed_call(me, Hashes::Rewritten.new(n, args[1..], n.block, name.to_sym), args[1..], used) || nope("`#{name}` on #{show(me.type)}", n)
      end
      if n.name == :values_at && me.type == :params && n.block.nil? && args.any? && args.none?(Prism::SplatNode)
        return list_of(args.map { |a| settle(params_call(me, Hashes::Rewritten.new(n, [a], nil, :[]), [a], true)) })
      end
      if n.name == :values_at && json?(me.type) && args.any? && args.none?(Prism::SplatNode)
        me = held(me)
        return list_of(args.map { |a| json_at(me, json_key(a, me, n)) })
      end
      if n.name == :constantize && args.empty? && me.type == :str && me.lit.is_a?(String) && (k = me.lit.safe_constantize).is_a?(Module) && k.name == me.lit
        return V.new(nil, [:class, k])
      end
      # rows.sort_by.with_index { |row, i| ... }
      if %i[sort_by min_by max_by group_by].include?(n.name) && n.block.nil? && args.empty? && (arr?(real_type(me)) || hash?(real_type(me))) then return V.new(nil, :enumerator, [n.name, arr?(real_type(me)) ? as_list(me) : typed_call(real(me), Prism.parse("x.to_a").value.statements.body[0], [], true)]) end
      return V.new("(#{held(me).code} is .N)", :bool) if n.name == :nil? && any?(me.type) && args.empty?
      if n.name == :squeeze && %i[str sym].include?(me.type) && args.size == 1 && (c = expr(args[0]).lit).is_a?(String) && c.size == 1 && c.ascii_only? && c !~ /[\\^-]/ && me.lit.nil?
        return hold("cx.rt.squeeze(#{me.code}, #{c.ord})", :str)
      end
      return hold("cx.rt.squeeze_all(#{settle(me).code})", :str) if n.name == :squeeze && %i[str sym].include?(me.type) && args.empty? && me.lit.nil? && !n.block
      return hold("cx.rt.demodulize(#{settle(me).code})", :str) if n.name == :demodulize && me.type == :str && args.empty? && me.lit.nil? && !n.block
      return V.new(me.code, :str, me.lit&.to_s) if me.type == :sym && args.empty? && %i[to_s name id2name].include?(n.name)
      # Its keys are texts already.
      if json?(me.type) && n.name == :transform_keys && args.empty? && n.block.is_a?(Prism::BlockArgumentNode) && n.block.expression.is_a?(Prism::SymbolNode)
        to = n.block.expression.unescaped
        nope("transform_keys(&:#{to}) of a JSON value", n) unless %w[to_s to_sym].include?(to)
        return V.new(hold("cx.rt.json_only(#{me.code}, '{')?", me.type).code, to == "to_s" ? :json : :jsonx)
      end
      super
    end
  end

  module Facts::Asks
    module_function
    def verifier_secret(_app, name) = Rails.application.message_verifier(name).instance_variable_get(:@secret)
    def verifier_kind(_app, name) = Rails.application.message_verifier(name).then { |v| [v.instance_variable_get(:@digest).to_s, v.instance_variable_get(:@rotations).to_a.size] }
    def config_for(_app, name) = Rails.application.config_for(name.to_sym)
  end
  class Compiler
    prepend Grouped
  end
end
