module Bor
  # Active Record as large apps use it. Stands in front of models.rb. The SQL need not be Rails' to the letter; what it
  # finds, and in which order, must be.
  module Relations
    NIL = V.new(".None", :nil).freeze

    # ---------- columns ----------

    # Kinds a compiled record holds. Another kind is left out of the query, and code that asks for it is not compiled.
    HELD = %i[int bool str float time date json]
    # A JSON column, which may be large, is only fetched when some code of the program looks into it.
    def cols(c) = (@cols ||= {})[c] ||= @app.columns(c).select { |k| k.type.is_a?(Array) ? pg? : HELD.include?(k.type) && (k.type != :json || @types[[:col, c, k.name]]) }
    def looks_into(c, name)
      return if @types[[:col, c, name]]
      @cols.delete(c)
      learn([:col, c, name], :bool)
      true
    end
    def fetched_late?(c, name) = @app.columns(c).any? { _1.name == name && _1.type == :json } && !@types[[:col, c, name]]
    def left_out(c, name) = @app.columns(c).find { _1.name == name && !cols(c).include?(_1) }
    def col_type(c, k) = super
    BIND_MORE = { date: "cx.rt.date_bind(%s)" }
    def bind_as(type, code) = (Compiler::BINDS[type] || BIND_MORE[type] || nope("a #{show(type)} in a query")) % code

    def write_load(c, name)
      lists = cols(c).each_with_index.select { |k, _| k.type.is_a?(Array) }
      get = cols(c).each_with_index.map { |k, i| "c_#{k.name}: #{k.type.is_a?(Array) ? "l#{i}" : "cx.rt.col_#{k.type == :json ? :str : k.type}(st, #{i})"}" }
      [sig(name, ", st: u64", "u32"), *lists.map { |k, i| "let l#{i} = #{list_col(k.type[1])}(mut cx, st, #{i})?" },
       "let r = R_#{flat(c)} { saved: true, #{get.join(", ")} }", "#{pool(c)}.push(r)", "(#{pool(c)}.len() - 1).to_u32()", "}"]
    end
    # A PostgreSQL array column.
    def list_col(t)
      f = "list_col_#{t}"
      @fns[[:model, f]] ||= begin
        pl = arrays(t)
        ["fn #{f}(mut cx: Cx, st: u64, i: i32) -> Option<u32> needs { rt.Sqlite } fails { rt.Raise } {", "let .Some(s) = cx.rt.col_str(st, i) else { return .None }",
         # A place with nothing in it ({a,NULL,c}) is nil in Ruby, which a list here cannot hold: never "NULL" or 0, Rails' then.
         "if cx.rt.pg_list_gap(s) { fail cx.rt.elsewhere(\"a list in a row with nothing in one of its places\") }", "let parts: Vec<rt.S> = []", "cx.rt.pg_list(s, mut parts)",
         "let a = #{pl}_new([])", "for k in 0..parts.len() { #{t == :str ? "#{pl}[a.to_u64()].push(parts[k])" : "#{pl}[a.to_u64()].push(cx.rt.cast_int(parts[k]) ?? 0)"} }", ".Some(a)", "}"]
      end
      f
    end
    def k_class(t) = t == :int ? Integer : String
    def write_blank(c, name)
      out = super
      return out if cols(c).none? { _1.type.is_a?(Array) }
      # A new record's empty lists.
      sets = cols(c).select { _1.type.is_a?(Array) && _1.default.is_a?(Array) && _1.default.all?(k_class(_1.type[1])) }.map { |k| "{ let l = #{arrays(k.type[1])}_new([#{k.default.map { |x| k.type[1] == :str ? text(x) : "#{x}i64" }.join(", ")}])\n#{pool(c)}[me.to_u64()].c_#{k.name} = .Some(l) }" }
      [*out[0..-3], "let me = (#{pool(c)}.len() - 1).to_u32()", *sets, "me", "}"]
    end
    def write_set(c, name, col)
      k = cols(c).find { _1.name == col }
      k.type.is_a?(Array) ? nope("setting the list #{col}") : super
    end
    def write_save(c, name)
      nope("saving a #{c}, which has a JSON column") if cols(c).any? { _1.type == :json }
      nope("saving a #{c}, which has a list column") if cols(c).any? { _1.type.is_a?(Array) }
      super
    end

    # Which columns two tables meet by. Active Record would ask the database, and there is none where an app is built.
    def key_of_other(r) = (r.options[:primary_key] || "id").to_s
    def key_of_own(r) = (r.options[:primary_key] || "id").to_s

    # ---------- the words of a query ----------

    def tq(c) = "\"#{@app.table(c)}\""
    def cq(c, k) = "#{tq(c)}.\"#{k}\""
    def rel_new(c) = hold("cx.rt.rel()", [:rel, c])

    # A range with an open end, or of times and dates: for conditions, and to ask what it covers.
    def on_range_node(n)
      a, b = [n.left, n.right].map do |x|
        next NIL unless x
        v = settle(expr(x))
        # One of several kinds, a whole number among them: the number it is when the program runs. A range that ends
        # in anything else is Rails' to make.
        if any?(v.type) && kinds_of(v.type).include?(:int) && !kinds_of(v.type).include?(:nil)
          v = fan(v) { |y| y.type == :int ? y : nope("a range with an end that is #{show(y.type)}", n) }
        end
        next v unless opt?(v.type)
        # nil here would leave the range open.
        t = tmp
        emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.elsewhere(\"a range with an end that is nil\") }"
        V.new(t, v.type[1])
      end
      if a.type == :int && b.type == :int
        b = binary(b, :-, from_ruby(1), n) if n.exclude_end?
        return V.new(nil, :range, nil, [a, b])
      end
      nope("this range", n) if [a, b].any? { opt?(_1.type) || (_1.type != :nil && !%i[int float time date ztime].include?(_1.type)) }
      V.new(nil, :bounds, n.exclude_end? ? :without_end : nil, [a, b])
    end
    def bounds_call(me, n, args, used)
      a, b = me.parts
      case n.name
      when :begin, :first, :min then return a if args.empty? && n.block.nil?
      when :end then return b if args.empty?
      when :last, :max then return b if args.empty? && n.block.nil? && me.lit.nil?
      when :exclude_end? then return from_ruby(!me.lit.nil?)
      when :to_a, :each, :map, :size, :count, :step, :select, :filter_map, :each_with_index, :flat_map, :each_slice, :reverse_each, :to_set, :group_by, :index_with, :to_h, :find, :any?, :all?
        return nil if n.name == :step
        nope("a range of #{show(a.type)} gone through", n) unless a.type == :date && b.type == :date
        list = new_list(:date)
        i, last = tmp, tmp
        emit "let #{i}: i64 = #{a.code}"
        emit "let #{last}: i64 = #{b.code}#{" - 1" if me.lit}"
        emit "if #{last} - #{i} > 40_000 { fail cx.rt.elsewhere(\"a very long range of days\") }"
        emit "while #{i} <= #{last} { #{slot(arrays(:date), list)}.push(#{i})\n#{i} += 1 }"
        return n.name == :to_a ? list : typed_call(list, n, args, used)
      end
      return nil unless %i[cover? include? === member?].include?(n.name) && args.size == 1
      x = need(expr(args[0]), n.name)
      a, b, x = [*me.parts, x].map { |v| v.type == :ztime ? moment(held(v)) : v }
      nope("a range of #{show(a.type)} asked about #{show(x.type)}", n) if [a, b].any? { _1.type != :nil && _1.type != x.type }
      tests = [("#{x.code} >= #{a.code}" if a.type != :nil), ("#{x.code} #{me.lit ? "<" : "<="} #{b.code}" if b.type != :nil)].compact
      V.new(tests.empty? ? "true" : "(#{tests.join(" && ")})", :bool)
    end

    # [sql with ?, binds] for column `k` being `v`, or among a list, or in a range.
    def test_of(c, k, v, n)
      v = settle(v) unless %i[range bounds].include?(v.type) || v.type == :options || (v.type.is_a?(Array) && v.type[0] == :arr && v.parts)
      if opt?(v.type) && v.type[1].is_a?(Array) && %i[arr rel].include?(v.type[1][0])
        x = tmp
        emit "let .Some(#{x}) = #{v.code} else { fail cx.rt.elsewhere(\"a condition on a list that is nil\") }"
        v = V.new(x, v.type[1])
      end
      if v.type == :options
        r = @app.reflection(c, k.to_s)
        to = r ? r.klass.name : @app.model_of_table(k.to_s) || nope("a condition on #{k}", n)
        all = v.lit.map { |k2, v2| test_of(to, k2, v2, n) }
        return [:all, all] unless all.all? { _1[0].is_a?(String) }
        return [all.map(&:first).join(" AND "), all.flat_map(&:last)]
      end
      if (r = @app.reflection(c, k.to_s)) && !cols(c).any? { _1.name == k.to_s }
        nope("a condition on the association #{k}", n) unless r.macro == :belongs_to
        if v.type.is_a?(Array) && v.type[0] == :arr && !r.polymorphic?
          # Records in a list stand for their ids; nil among them stays nil.
          ids = new_list([:opt, :int])
          walk(real(v)) do |x|
            x = settle(x)
            nope("a list of #{show(x.type)} in a condition", n) unless bare(x.type).is_a?(Array) && bare(x.type)[0] == :obj
            id = opt?(x.type) ? "(match #{x.code} { .Some(r) => #{rec(V.new("r", x.type[1]))}.c_id, .None => .None })" : "#{rec(x)}.c_id"
            emit "#{slot(arrays([:opt, :int]), ids)}.push(#{id})"
          end
          return test_of(c, r.foreign_key, ids, n)
        end
        v = settle(v)
        if r.polymorphic?
          # nil asks for no id, of whatever kind. A record asks for its kind and its id; which kind may be known
          # only at run time. One that is not saved has no id to ask for: Rails' to answer.
          return ["#{cq(c, r.foreign_key)} IS NULL", []] if v.type == :nil
          if v.type.is_a?(Array) && v.type[0] == :arr && v.type[1].is_a?(Array) && v.type[1][0] == :obj
            # Records of one kind in a list: their kind, and their ids. An empty list finds nothing.
            ids = new_list([:opt, :int])
            walk(real(v)) do |x|
              x = settle(x)
              emit "if #{rec(x)}.c_id.is_none() { fail cx.rt.elsewhere(\"a condition on a record that is not saved\") }"
              emit "#{slot(arrays([:opt, :int]), ids)}.push(#{rec(x)}.c_id)"
            end
            return [:all, [["#{cq(c, r.foreign_type)} = ?", ["rt.Bind.Text(#{text(@app.model(v.type[1][1]).polymorphic_name)})"]], test_of(c, r.foreign_key, ids, n)]]
          end
          kinds = kinds_of(v.type)
          nope("a condition on #{k} by #{show(v.type)}", n) unless kinds.all? { _1 == :nil || (_1.is_a?(Array) && _1[0] == :obj) }
          v = held(v)
          one = kinds.size == 1
          kind = one ? V.new(text(@app.model(v.type[1]).polymorphic_name), :str) : fan(v) { |x| V.new(text(x.type == :nil ? "" : @app.model(x.type[1]).polymorphic_name), :str) }
          id = one ? hold("(#{rec(v)}.c_id ?? -1)", :int) : fan(v) { |x| x.type == :nil ? V.new("0", :int) : hold("(#{rec(x)}.c_id ?? -1)", :int) }
          none = kinds.include?(:nil) ? fan(v) { |x| V.new((x.type == :nil).to_s, :bool) } : nil
          emit "if #{id.code} < 0 { fail cx.rt.elsewhere(\"a condition on a record that is not saved\") }"
          both = "#{cq(c, r.foreign_type)} = ? AND #{cq(c, r.foreign_key)} = ?"
          binds = ["rt.Bind.Text(#{kind.code})", "rt.Bind.Int(#{id.code})"]
          return [both, binds] unless none
          return ["((? = 1 AND #{cq(c, r.foreign_key)} IS NULL) OR (#{both}))", ["rt.Bind.Int(if #{none.code} { 1 } else { 0 })", *binds]]
        end
        if v.type.is_a?(Array) && v.type[0] == :obj then v = V.new("#{rec(v)}.c_id", [:opt, :int])
        elsif opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :obj then v = safe_on(v, Prism.parse("x.id").value.statements.body[0]) end
        k = r.foreign_key
      end
      col = cols(c).find { _1.name == k.to_s } or nope("#{c} has no column #{k} the compiler can ask for", n)
      name = cq(c, col.name)
      # nil, one value or a list of them, known only at run time: asked as a list, which finds the same rows.
      if any?(v.type) && (ks = kinds_of(v.type)).any? { arr?(_1) } && (one = (ks.map { arr?(_1) ? bare(_1[1]) : _1 } - [:nil]).uniq).size == 1 && %i[int str].include?(one[0])
        t = [:opt, one[0]]
        all = new_list(t)
        put = ->(x) { emit "#{slot(arrays(t), all)}.push(#{coerce(x, t, n).code})" }
        fan(v, effect: true) { |x| arr?(x.type) ? (walk(x) { |y| put.(y) } unless x.type[1] == :nil) : put.(x); NIL }
        return [:list, name, all, col]
      end
      if %i[range bounds].include?(v.type)
        a, b = v.parts
        out, binds = [], []
        ex = v.lit == :without_end
        [[a, ">="], [b, ex ? "<" : "<="]].each { |x, op| next if x.nil? || x.type == :nil; x = for_column(c, col, settle(x), n); out << "#{name} #{op} ?"; binds << bind(x) }
        return [out.empty? ? "1=1" : out.join(" AND "), binds]
      end
      if v.type.is_a?(Array) && v.type[0] == :arr
        v = V.new(nil, v.type, v.lit, [:list, v.lit.map { from_ruby(_1) }]) if v.lit.is_a?(Array) && !(v.parts && v.parts[0] == :list)
        if v.parts && v.parts[0] == :list
          vs = v.parts[1].map { settle(_1) }
          none, some = vs.partition { _1.type == :nil }
          binds = some.map { |x| nope("a list with something that may be nil in a condition", n) if opt?(x.type); bind(for_column(c, col, x, n)) }
          sql = binds.any? ? "#{name} IN (#{binds.map { "?" }.join(", ")})" : "1=0"
          sql = "(#{sql} OR #{name} IS NULL)" if none.any?
          return [sql, binds]
        end
        return [:list, name, v, col]
      end
      return [:sub, name, v] if v.type.is_a?(Array) && v.type[0] == :rel
      v = for_column(c, col, v, n)
      if v.type == :str && set_fails(c, col) == "?" then v = hold("tidy_#{model_fn(c, :set, col.name)}(mut cx, #{v.code})?", :str) end
      return ["#{name} IS NULL", []] if v.type == :nil
      opt?(v.type) ? ["#{name} #{is} ?", [bind(v)]] : ["#{name} = ?", [bind(v)]]
    end

    def where(me, opts, n, wrap = nil)
      nope("where with #{opts.class}", n) unless opts.is_a?(Hash)
      flat = ->(x) { x[0] == :all ? x[1].flat_map(&flat) : [x] }
      tests = opts.flat_map { |k, v| flat[test_of(me.type[1], k, v, n)] }
      plain, rest = tests.partition { _1[0].is_a?(String) }
      q = me
      nope("where.not with several things at once, one of them a query", n) if wrap && rest.any? && tests.size > 1
      if plain.any?
        sql = plain.map(&:first).join(" AND ")
        # One condition the other way round is written as Rails writes it.
        turned = wrap && plain.size == 1 ? (sql.match?(/\A[\w."]+ IS NULL\z/) ? sql.sub(/IS NULL\z/, "IS NOT NULL") : sql.match?(/\A[\w."]+ = \?\z/) ? sql.sub(/= \?\z/, "!= ?") : nil) : nil
        q = hold("cx.rt.rel_where(#{q.code}, #{text(turned || (wrap ? "NOT (#{sql})" : plain.size > 1 ? "(#{sql})" : sql))}, [#{plain.flat_map(&:last).join(", ")}])", me.type)
      end
      rest.each do |kind, name, v, col|
        q = if kind == :sub
              hold("cx.rt.rel_in(#{q.code}, #{text(name)}, #{sub_select(v, n)}, #{v.code}, #{!!wrap})", me.type)
            else
              list_in(q, name, v, col, !!wrap, n)
            end
      end
      q
    end
    # `where(id: Other.where(...).select(:x))`: what the inner query gives.
    def sub_select(v, n)
      c = v.type[1]
      text("SELECT #{cq(c, "id")} FROM #{tq(c)}")
    end
    def list_in(q, name, v, col, no, n)
      t = v.type[1]
      return hold("cx.rt.rel_where(#{q.code}, #{text(no ? "1=1" : "1=0")}, [])", q.type) if t == :nil
      # Whole numbers, texts and nil mixed, asked of a column of whole numbers: a number as it is, nil as no value,
      # and a text that is a number written out as that number (any other text Rails reads in its own way).
      if any?(t) && (kinds_of(t) - %i[int str nil]).empty? && col.type == :int && !col_type(q.type[1], col).is_a?(Array)
        v = held(settle(v))
        bs, i, x, among = tmp, tmp, tmp, tmp
        emit "let #{among}: u32 = 0"
        emit "{"
        emit "let #{bs}: Vec<rt.Bind> = []"
        emit "let nil_#{bs} = false"
        emit "for #{i} in 0..#{slot(arrays(t), v)}.len() { let #{x} = #{slot(arrays(t), v)}[#{i}]"
        fan(V.new(x, t), effect: true) do |y|
          case y.type
          when :nil then emit "nil_#{bs} = true"
          when :int then emit "#{bs}.push(rt.Bind.Int(#{y.code}))"
          else emit "#{bs}.push(rt.Bind.Int(rt.w_whole(mut cx.rt, #{y.code})?))"
          end
          NIL
        end
        emit "}"
        emit "#{among} = cx.rt.rel_among(#{q.code}, #{text(name)}, #{bs}, nil_#{bs}, #{no})"
        emit "}"
        return V.new(among, q.type)
      end
      nope("a list of #{show(t)} in a condition", n) unless %i[int str sym date].include?(bare(t))
      v = settle(v)
      bs, i, x = tmp, tmp, tmp
      among = tmp
      emit "let #{among}: u32 = 0"
      emit "{"
      emit "let #{bs}: Vec<rt.Bind> = []"
      emit "let nil_#{bs} = false"
      emit "for #{i} in 0..#{slot(arrays(t), v)}.len() { let #{x} = #{slot(arrays(t), v)}[#{i}]"
      code, = lines { emit "#{bs}.push(#{bind(for_column(q.type[1], col, V.new(opt?(t) ? "y" : x, bare(t)), n))})" }
      if opt?(t) then emit "if #{x} is .Some(y) {"; @fn.lines.concat(code); emit "} else { nil_#{bs} = true }" else @fn.lines.concat(code) end
      emit "}"
      emit "#{among} = cx.rt.rel_among(#{q.code}, #{text(name)}, #{bs}, nil_#{bs}, #{no})"
      emit "}"
      V.new(among, q.type)
    end
    def bind(v)
      b = bare(v.type)
      b = :int if b.is_a?(Array) && b[0] == :enum
      b = :str if %i[safe sym].include?(b)
      nope "a #{show(b)} in a query" unless b.is_a?(Symbol)
      bind_as(b, opt?(v.type) ? v.code : "Option.Some(#{v.code})")
    end
    def for_column(c, k, v, node)
      v = settle(v)
      b = bare(v.type)
      if k.type == :date && b == :time then return V.new("(#{need(v, :to_date).code}, 0).0", :date).then { V.new("rt.floor_div(#{need(v, :to_date).code}, 86_400_000_000)", :date) } end
      if k.type == :time && b == :date then return V.new("(#{need(v, :to_time).code} * 86_400_000_000)", :time) end
      if k.type == :date && b == :str then return V.new("cx.rt.cast_date(#{need(v, :to_date).code})", [:opt, :date]) end
      if %i[str sym].include?(b) && v.lit.nil? && (e = col_type(c, k)).is_a?(Array) && e[0] == :enum
        nope("#{c}##{k.name}, whose words the table keeps as texts", node) unless @app.enum(c, k.name).values.all?(Integer)
        v = held(v)
        r = tmp
        emit "let #{r}: Option<i64> = .None"
        x = opt?(v.type) ? tmp : v.code
        emit "if #{v.code} is .Some(#{x}) {" if opt?(v.type)
        @app.enum(c, k.name).each_with_index { |(word, i), at| emit "#{"else " if at.positive?}if cx.rt.reads(#{x}, #{q(word)}) { #{r} = .Some(#{i}) }" }
        emit "else { fail cx.rt.elsewhere(\"a word that is none of #{c}'s #{k.name}\") }"
        emit "}" if opt?(v.type)
        return V.new(r, [:opt, :int])
      end
      # Rails asks for the number itself when an enum is given one.
      return v if b == :int && (e = col_type(c, k)).is_a?(Array) && e[0] == :enum
      if k.type == :str && b == :int then return settle(V.new(nil, :str, nil, [need(v, :to_s)])) end
      if k.type == :str && b == :sym then return V.new(v.code, opt?(v.type) ? [:opt, :str] : :str, v.lit) end
      super
    end

    def join_sql(c, node, n, left = false)
      kind = left ? "LEFT OUTER JOIN" : "INNER JOIN"
      one = lambda do |from, name|
        r = @app.reflection(from, name.to_s) or nope("joins(:#{name}) of #{from}", n)
        nope("joins over #{name}, which may be of several kinds", n) if r.polymorphic?
        # Its own rule narrows the rows, which for this join is the same as a condition of the query.
        if r.scope then left ? nope("left_joins over #{name}, which has a scope", n) : (@join_rules ||= []) << r end
        if r.through_reflection?
          t = r.through_reflection
          s = r.source_reflection
          mid = t.klass.name
          a = one.(from, t.name)
          return [a[0] + " " + one.(mid, s.name)[0], r.klass.name]
        end
        to = r.klass.name
        on = r.macro == :belongs_to ? "#{cq(to, key_of_other(r))} = #{cq(from, r.foreign_key)}" : "#{cq(to, r.foreign_key)} = #{cq(from, key_of_own(r))}"
        on += " AND #{cq(to, r.type)} = '#{r.active_record.polymorphic_name}'" if r.type
        nope("a join of a table to itself", n) if to == from
        ["#{kind} #{tq(to)} ON #{on}", to]
      end
      walk = lambda do |from, x|
        case x
        when Symbol, String then [one.(from, x)[0]]
        when Array then x.flat_map { walk[from, _1] }
        when Hash then x.flat_map { |k, v| sql, to = one.(from, k); [sql, *walk[to, v]] }
        when V then walk[from, x.lit.is_a?(Hash) ? x.lit.transform_values { |v| v } : x.lit]
        else nope("these joins", n) end
      end
      walk[c, node]
    end

    # ---------- queries ----------

    KNOWN = %i[id created_at updated_at]
    def rel_call(me, n, args, used)
      c = me.type[1]
      ask = ->(q = me) { q }
      case n.name
      when :all, :load, :unscoped, :readonly, :strict_loading, :references, :extending then n.name == :unscoped ? rel_new(c) : me
      when :loaded? then V.new("(cx.rt.rels[#{me.code}.to_u64()].rows is .Some(_))", :bool)
      when :transaction then in_transaction(n)
      when /\Awith_attached_\w+\z/ then return me # what is loaded beforehand changes nothing of the answer
      # has_rich_text's own scopes, includes of the rich text (and of its embeds): loaded beforehand, the same answer.
      when ->(name) { args.empty? && !n.block && rich_scope?(c, name) } then return me
      when ->(name) { args.empty? && n.receiver.nil? && class_attr(n, args) } then return class_attr(n, args)
      when :arel_table then return V.new(nil, :arel, Arel::Table.new(@app.table(c)))
      when :sanitize_sql_array then return settle(sql_filled(args[0], n)) if args.size == 1
      when :sanitize_sql_like then return hold("cx.rt.sql_like(#{need(settle(expr(args[0])), :gsub).code})", :str) if args.size == 1
      when :column_names then own_columns(c)
      when :name, :table_name, :to_s then return from_ruby(n.name == :table_name ? @app.table(c) : c) if args.empty? && n.receiver.nil?
        super
      when :where
        return V.new(me.code, [:where_chain, c]) if args.empty?
        a = whole_text(expr(args[0]))
        return where(me, a.lit, n) if a.type == :options
        nope("where with SQL that is worked out", n) unless a.lit.is_a?(String)
        where_sql(me, a.lit, args[1..], n)
      when :rewhere then nope("rewhere", n)
      when :not then nil
      when :or, :and, :merge
        o = expr(args[0])
        nope("#{n.name} with #{show(o.type)}", n) unless o.type.is_a?(Array) && o.type[0] == :rel
        nope("or with a query on another table", n) if n.name == :or && o.type[1] != c
        hold("cx.rt.rel_#{n.name == :or ? "or" : "and"}(#{me.code}, #{o.code})", me.type)
      when :joins, :left_joins, :left_outer_joins
        sql = args.flat_map { |a| v = whole_text(expr(a)); v.lit.is_a?(String) ? [aliased(v.lit)] : join_sql(c, v.type == :options ? v : v.lit, n, n.name != :joins) }
        me = hold("cx.rt.rel_joins(#{me.code}, #{text(" " + sql.join(" "))})", me.type)
        rules, @join_rules = @join_rules, nil
        (rules || []).each do |r|
          rule = ruled(rel_new(r.klass.name), r, n)
          me = hold("cx.rt.rel_rule(#{me.code}, #{rule.code})?", me.type)
        end
        me
      when :none then hold("cx.rt.rel_where(#{me.code}, #{text("1=0")}, [])", me.type)
      when :without, :excluding
        # Rails: NOT (id IN (ids)) of the records given, nil left out; a record not saved leaves every row (IS NOT NULL).
        # Each record on its own (id != each) keeps the same rows, ids being never null.
        nope("#{n.name} with a block", n) if n.block
        recs = args.map { settle(expr(_1)) }
        nope("#{n.name} of #{recs.map { show(_1.type) }.uniq.join(", ")}, not #{c} records", n) unless recs.all? { |r| r.type == :nil || r.type == [:obj, c] || r.type == [:opt, [:obj, c]] }
        q = tmp
        emit "let #{q}: u32 = #{me.code}"
        recs.each do |r|
          next if r.type == :nil
          x = tmp
          r = held(r)
          emit(opt?(r.type) ? "if #{r.code} is .Some(#{x}) {" : "{ let #{x} = #{r.code}")
          one = V.new(x, [:obj, c])
          emit "if #{rec(one)}.c_id is .Some(_) { #{q} = cx.rt.rel_where(#{q}, #{text("NOT (#{cq(c, "id")} = ?)")}, [#{key_bind(one, "id")}]) }"
          emit "}"
        end
        V.new(q, me.type)
      when :distinct then hold("cx.rt.rel_distinct(#{me.code})", me.type)
      when :includes, :preload, :eager_load
        # includes(*names) asks for what includes(names) asks for.
        args.each { |a| wanted(c, expr(a.is_a?(Prism::SplatNode) && a.expression ? a.expression : a), n) { |name| me = hold("cx.rt.rel_preload(#{me.code}, #{text(name)})", me.type) } }
        me
      when :order, :reorder
        me = hold("cx.rt.rel_unordered(#{me.code})", me.type) if n.name == :reorder
        words = args.flat_map { order_words(c, expr(_1), n) }
        return me if words.empty?
        return hold("cx.rt.rel_order(#{me.code}, #{text(words.join(", "))})", me.type) if words.all?(String)
        parts = words.flat_map { [", ", _1.is_a?(V) ? V.new(_1.code, :str) : _1] }.drop(1)
        hold("cx.rt.rel_order(#{me.code}, #{settle(V.new(nil, :str, nil, squeeze(parts))).code})", me.type)
      when :unscope, :except
        # unscope(:select): a query here reads whole records whatever was selected, so there is nothing to take off;
        # the copy is no longer the narrow query that stood for one column.
        what = args.map { expr(_1).lit }
        nope("unscope(#{args.map(&:slice).join(", ")})", n) unless what.any? && what.uniq.size == what.size && (what - (n.name == :unscope ? %i[order select] : %i[order])).empty?
        hold(what.include?(:order) ? "cx.rt.rel_unordered(#{me.code})" : "cx.rt.rel_copy(#{me.code})", me.type)
      when :select
        return list_of_rows(me, n, args, used) if n.block
        names = args.any?(Prism::SplatNode) ? [column_list(c, args, n)] : args.map { expr(_1).lit }
        if names.size == 1 && names[0].is_a?(Array) && names[0].all? { |x| x.is_a?(String) || x.is_a?(Symbol) }
          # All but what a compiled record never holds.
          # Whole records are read whatever was left out: they answer everything the narrower ones would. (Asking
          # one of them for what was left out is an error in Rails; here it would be answered.)
          nope("select of #{args.map(&:slice).join(", ")}", n) unless names[0].all? { |x| @app.columns(c).any? { _1.name == x.to_s } }
          return hold("cx.rt.rel_picked(#{me.code}, #{text(names[0].map { |x| cq(c, x.to_s) }.join(", "))})", me.type)
        end
        nope("select of #{args.map(&:slice).join(", ")}", n) unless names.all? { |x| x.is_a?(Symbol) && cols(c).any? { _1.name == x.to_s } }
        # A narrower query of whole records gives the same answers; in a condition, its one column is what counts.
        hold("cx.rt.rel_picked(#{me.code}, #{text(names.map { |x| cq(c, x) }.join(", "))})", me.type)
      when :exists?
        q = args.empty? ? me : (a = expr(args[0]); a.type == :options ? where(me, a.lit, n) : where(me, { id: a }, n))
        hold("#{model_fn(c, :there)}(mut cx, #{q.code})?", :bool)
      when :any?, :empty?, :none?, :many?, :one?
        return list_of_rows(me, n, args, used) if n.block || %i[many? one?].include?(n.name)
        there = hold("#{model_fn(c, :there)}(mut cx, #{me.code})?", :bool)
        n.name == :any? ? there : V.new("!#{there.code}", :bool)
      when :present? then there = hold("#{model_fn(c, :there)}(mut cx, #{me.code})?", :bool)
      when :blank? then V.new("!#{hold("#{model_fn(c, :there)}(mut cx, #{me.code})?", :bool).code}", :bool)
      when :find_by, :find_by!
        return nil if args.empty?
        a = expr(args[0])
        q = a.type == :options ? where(me, a.lit, n) : where_sql(me, a.lit || nope("find_by with worked-out SQL", n), args[1..], n)
        r = hold("#{model_fn(c, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, c]])
        n.name == :find_by ? r : must_find(r, c)
      when :take!, :first!, :last!
        return super if args.any?
        must_find(typed_call(me, Prism.parse("x.#{n.name.to_s.chomp("!")}").value.statements.body[0], [], true), c)
      when :take, :first, :last
        return list_of_rows(n.name == :first && !me.type.nil? ? ordered_first(me, args) : me, n, args, used) if args.any?
        hold("#{model_fn(c, :first, { take: "any", first: "asc", last: "desc" }[n.name])}(mut cx, #{me.code})?", [:opt, [:obj, c]])
      when :pluck, :pick, :ids
        # Written SQL that asks for several things at its own commas gives as many columns.
        names = n.name == :ids ? [:id] : args.flat_map { |a| v = expr(a); v.type == :sql ? apart(v.lit || nope("pluck of SQL that is worked out", n)).map { |s| raw_field(c, s, n) } : [v.lit] }
        me = hold("cx.rt.rel_limit(#{me.code}, 1, .None)", me.type) if n.name == :pick
        v = plucked(me, names, n)
        n.name == :pick ? arr_call(v, Prism.parse("x.first").value.statements.body[0], [], true) : v
      when :maximum, :minimum, :sum, :average
        return list_of_rows(me, n, args, used) if n.block
        said = args[0] ? expr(args[0]).lit.to_s : ""
        # "other_table.column": a column of a table that is joined, read as that table has it.
        owner = said.match?(/\A\w+\.\w+\z/) && !(@aliases || {}).key?(said[/\A\w+/]) ? @app.model_of_table(said[/\A\w+/]) : c
        k = (cols(owner).find { _1.name == said[/\w+\z/] } if owner) or nope("#{n.name}(#{args[0]&.slice})", n)
        fn = { maximum: "MAX", minimum: "MIN", sum: "SUM", average: "AVG" }[n.name]
        nope("#{n.name} of a #{k.type} column", n) if n.name == :average || (n.name == :sum && k.type != :int) || k.type.is_a?(Array)
        st = open_rel(me, n.name == :sum ? "COALESCE(SUM(#{cq(owner, k.name)}), 0)" : "#{fn}(#{cq(owner, k.name)})")
        r = hold("cx.rt.col_#{k.type}(#{st}, 0)", [:opt, col_type(owner, k)])
        emit "rt.Sqlite.reset(#{st})"
        n.name == :sum ? V.new("(#{r.code} ?? 0)", :int) : r
      when :count
        return list_of_rows(me, n, args, used) if n.block
        a = args[0] && expr(args[0]).lit
        nope("count(#{args[0].slice})", n) unless a.nil? || a == :all || cols(c).any? { _1.name == a.to_s }
        f = model_fn(c, :count, *(a && a != :all ? [a] : []))
        hold("#{f}(mut cx, #{me.code})?", :int)
      when :find
        return list_of_rows(me, n, args, used) if n.block
        ids = expr(args[0])
        nope("find of several", n) if args.size > 1 || (ids.type.is_a?(Array) && ids.type[0] == :arr)
        q = hold("cx.rt.rel_where(#{me.code}, #{text("#{cq(c, "id")} = ?")}, [rt.int_bind(#{as_id(settle(ids))})])", me.type)
        must_find(hold("#{model_fn(c, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, c]]), c)
      when :to_a, :records, :load_async then rows_of(me)
      when :each, :map, :size, :length, :to_set, :index_by, :group_by, :sort_by, :filter_map, :flat_map, :each_with_index, :find_each, :reject, :partition, :min_by, :max_by, :to_h, :inject, :reduce, :each_with_object, :zip, :sum, :detect, :[], :+, :-, :uniq, :compact, :tally, :each_slice, :include?, :filter, :all?, :presence
        return super(me, n, args, used) if n.name == :size || n.name == :length
        nn = n.name == :find_each ? Prism.parse("x.each").value.statements.body[0].then { |x| CallLike.new(n, :each) } : n
        list_of_rows(me, nn, n.name == :find_each ? [] : args, used)
      when :new, :build, :create, :create! then super
      else super end
    end
    CallLike = Struct.new(:node, :as) do
      def name = as
      %i[block arguments receiver location slice safe_navigation? type opening_loc].each { |m| define_method(m) { node.send(m) } }
      def is_a?(k) = k == Prism::CallNode || super
    end
    def rows_of(me) = hold("#{model_fn(me.type[1], :rows)}(mut cx, #{me.code})?", [:arr, [:obj, me.type[1]]])
    def list_of_rows(me, n, args, used) = typed_call(rows_of(me), n, args, used)
    def ordered_first(me, args)
      q = hold("cx.rt.rel_ordered(#{me.code}, #{text("#{cq(me.type[1], "id")} ASC")})", me.type)
      k = need(expr(args[0]), :first)
      hold("cx.rt.rel_limit(#{q.code}, #{k.code}, .None)", me.type)
    end
    def must_find(r, c)
      t = tmp
      emit "let .Some(#{t}) = #{r.code} else { fail cx.rt.raise(.NotFound, #{q("Couldn't find #{c}")}) }"
      V.new(t, [:obj, c])
    end
    # record.association(:video).loaded? asks whether a query was saved, never what the answer is: here it says no, and
    # the page takes its other way to the same thing.
    def association_of_call(_me, n, args, _used) = n.name == :loaded? && args.empty? ? V.new("false", :bool, false) : nil
    def where_chain_call(me, n, args, _used)
      q = V.new(me.code, [:rel, me.type[1]])
      case n.name
      when :not
        a = whole_text(expr(args[0]))
        a.type == :options ? where(q, a.lit, n, true) : where_sql(q, a.lit || nope("where.not with worked-out SQL", n), args[1..], n, true)
      when :missing, :associated
        args.reduce(q) do |r, x|
          name = expr(x).lit
          ref = @app.reflection(me.type[1], name.to_s) or nope("where.#{n.name}(:#{name})", n)
          j = hold("cx.rt.rel_joins(#{r.code}, #{text(" " + join_sql(me.type[1], name, n, n.name == :missing).join(" "))})", q.type)
          hold("cx.rt.rel_where(#{j.code}, #{text("#{cq(ref.klass.name, "id")} IS #{"NOT " if n.name == :associated}NULL")}, [])", q.type)
        end
      end
    end
    # Model.arel_table[:published_at].desc.nulls_last: Arel itself makes it while compiling, from names and values the
    # code spells out, and writes it as SQL.
    def arel_call(me, n, args, _used)
      return nil if n.block
      vals = args.map { |a| known_value(a) || expr(a).then { |v| v.type == :arel ? [v.lit] : nope("a value that is worked out in Arel", n) } }.map(&:first)
      return nil unless me.lit.respond_to?(n.name)
      from_ruby(me.lit.public_send(n.name, *vals))
    end
    # What Arel asks of a database connection to write a name or a value.
    class Quoting
      def quote_table_name(s) = s.to_s.split(".").map { "\"#{_1.gsub('"', '""')}\"" }.join(".")
      def quote_column_name(s) = "\"#{s.to_s.gsub('"', '""')}\""
      def quote(v)
        case v
        when String, Symbol then "'#{v.to_s.gsub("'", "''")}'"
        when Integer, Float then v.to_s
        when true then "TRUE"
        when false then "FALSE"
        when nil then "NULL"
        else raise Unsupported.new("a #{v.class} in Arel") end
      end
      def cast_bound_value(v) = v
      def visitor = nil
    end
    def arel_sql(node)
      kind = pg? ? Arel::Visitors::PostgreSQL : Arel::Visitors::SQLite
      kind.new(Quoting.new).accept(node, Arel::Collectors::SQLString.new).value
    end
    def from_ruby(x)
      return V.new(text(x.to_s), :sql, x.to_s) if defined?(Arel::Nodes::SqlLiteral) && x.is_a?(Arel::Nodes::SqlLiteral)
      return V.new(nil, :arel, x) if defined?(Arel) && (x.is_a?(Arel::Nodes::Node) || x.is_a?(Arel::Attributes::Attribute) || x.is_a?(Arel::Table))
      super
    end
    # sanitize_sql_array(["x = ?", v]): the values written into the text, as the database's quoting has them.
    def sql_filled(node, n)
      l = node.is_a?(Prism::ArrayNode) ? list_of(node.elements.map { expr(_1) }) : expr(node)
      nope("sanitize_sql_array of something worked out", n) unless l.parts && l.parts[0] == :list && l.parts[1].any?
      sql, *vals = l.parts[1]
      sql = whole_text(sql).lit or nope("sanitize_sql_array with worked-out SQL", n)
      vals = vals.map { settle(_1) }
      # ["a = :x", x: v]: each name stands for its value wherever it is; `::text` is a cast and stays.
      if vals.size == 1 && vals[0].type == :options && vals[0].lit.is_a?(Hash) && !sql.include?("?") && !sql.include?("\\")
        named, vals = vals[0].lit.to_h { |k, v| [k.to_s, held(settle(v))] }, []
        sql = sql.gsub(/(:?):([a-zA-Z]\w*)/) do |whole|
          next whole if $1 == ":"
          vals << (named[$2] || nope("sanitize_sql_array without a value for #{$2}", n))
          "?"
        end
      end
      nope("sanitize_sql_array with names", n) if vals.any? { _1.type == :options } || sql.count("?") != vals.size
      parts = sql.split("?", -1).zip(vals).flat_map do |s, v|
        next [s] if v.nil?
        v = need(v, :quote)
        q = case v.type
            when :int then settle(V.new(nil, :str, nil, [v]))
            when :str, :sym, :safe then hold("cx.rt.sql_quote(#{v.code})", :str)
            when :date then hold("cx.rt.sql_quote(#{to_text(v).code})", :str)
            else nope("#{show(v.type)} in sanitize_sql_array", n) end
        [s, q]
      end
      V.new(nil, :str, nil, squeeze(parts.reject { _1 == "" }))
    end
    # A text written over several lines is one text.
    def whole_text(v) = v.lit.nil? && v.parts && v.parts.all?(String) ? from_ruby(v.parts.join) : v
    # where("a = ? AND b > ?", x, y), where("a = :a", a: x)
    def where_sql(me, sql, more, n, no = false)
      vals, named = more.last.is_a?(Prism::KeywordHashNode) ? [more[0..-2], expr(more.last).lit] : [more, {}]
      binds = []
      if named.any?
        nope("two kinds of values in one condition", n) if vals.any?
        sql = sql.gsub(/(?<!:):([a-z_]\w*)/) { v = named[$1.to_sym] or next $&; sql_value(settle(v), binds, n) }
      else
        vs = vals.map { settle(expr(_1)) }
        nope("a condition with #{sql.count("?")} places and #{vs.size} values", n) if sql.count("?") != vs.size
        return where_sql_lists(me, sql, vs, n, no) if vs.any? { arr?(_1.type) }
        i = -1
        sql = sql.gsub("?") { sql_value(vs[i += 1], binds, n) }
      end
      hold("cx.rt.rel_where(#{me.code}, #{text(no ? "NOT (#{sql})" : "(#{sql})")}, [#{binds.join(", ")}])", me.type)
    end
    # where("round IN (?)", names): a list fills its place with one mark for each value, NULL for nil among them and
    # for an empty list, as Rails writes them. How many there are is known only when the program runs, so the SQL and
    # its values are put together then.
    def where_sql_lists(me, sql, vs, n, no)
      bs = tmp
      emit "let #{bs}: Vec<rt.Bind> = []"
      parts = [no ? "NOT (" : "("]
      sql.split("?", -1).each_with_index do |piece, i|
        parts << piece
        v = vs[i] or next
        unless arr?(v.type)
          one = []
          parts << sql_value(v, one, n)
          one.each { emit "#{bs}.push(#{_1})" }
          next
        end
        t = v.type[1]
        nope("a list of #{show(t)} in written SQL", n) unless t == :nil || %i[int str sym].include?(bare(t))
        next parts << "NULL" if t == :nil
        v = held(v)
        at, k, x, marks = tmp, tmp, tmp, tmp
        mark = pg? && bare(t) == :int ? "?::bigint" : "?"
        emit "let #{at} = cx.rt.begin()"
        emit "for #{k} in 0..#{slot(arrays(t), v)}.len() { let #{x} = #{slot(arrays(t), v)}[#{k}]"
        emit "if #{k} > 0 { cx.rt.add(#{text(", ")}) }"
        if opt?(t)
          emit "if #{x} is .Some(y) { cx.rt.add(#{text(mark)})\n#{bs}.push(#{bind(V.new("y", bare(t)))}) } else { cx.rt.add(#{text("NULL")}) }"
        else
          emit "cx.rt.add(#{text(mark)})\n#{bs}.push(#{bind(V.new(x, t))})"
        end
        emit "}"
        emit "if #{slot(arrays(t), v)}.len() == 0 { cx.rt.add(#{text("NULL")}) }"
        emit "let #{marks}: rt.S = cx.rt.done(#{at})"
        parts << V.new(marks, :str)
      end
      parts << ")"
      hold("cx.rt.rel_where(#{me.code}, #{settle(V.new(nil, :str, nil, squeeze(parts.reject { _1 == "" }))).code}, #{bs})", me.type)
    end
    def sql_value(v, binds, n)
      nope("a list in written SQL", n) if v.type.is_a?(Array) && !opt?(v.type) && v.type[0] != :enum
      return "NULL" if v.type == :nil
      binds << bind(v)
      # The server cannot always tell a bare value's type from written SQL.
      pg? ? { date: "?::date", time: "?::timestamp", int: "?::bigint", bool: "?::boolean", float: "?::float8" }[bare(v.type)] || "?" : "?"
    end

    def order_words(c, v, n)
      dir = ->(d) { d = d.lit.to_s.downcase; %w[asc desc].include?(d) ? d.upcase : nope("this direction of an order", n) }
      return v.lit.flat_map { |k, d| d.type == :options ? d.lit.map { |k2, d2| "#{cq(@app.reflection(c, k.to_s)&.klass&.name || @app.model_of_table(k.to_s) || nope("an order by #{k}", n), k2)} #{dir[d2]}" } : ["#{cq(c, k)} #{dir[d]}"] } if v.type == :options
      return [arel_sql(v.lit)] if v.type == :arel
      return [v] if v.type == :sql && v.lit.nil?
      return v.parts[1].flat_map { order_words(c, _1, n) } if v.parts && v.parts[0] == :list
      return [v.lit.to_s] if v.type == :sql || v.lit.is_a?(String)
      nope("order by #{v.lit.inspect}", n) unless v.lit.is_a?(Symbol) && @app.columns(c).any? { _1.name == v.lit.to_s }
      ["#{cq(c, v.lit)} ASC"]
    end
    # The associations named by includes: those that can be loaded in one go are, the others when they are asked for.
    # select(*(column_names - %w[payload]).map { arel_table[_1] }): worked out here from the columns in db/schema.rb.
    Columns = Struct.new(:column_names, :arel_table)
    def column_list(c, args, n)
      plain = ->(x) { !x.is_a?(Prism::ConstantReadNode) && !x.is_a?(Prism::ConstantPathNode) && !(x.is_a?(Prism::CallNode) && x.receiver.nil? && !Columns.members.include?(x.name)) && !x.is_a?(Prism::XStringNode) && !x.is_a?(Prism::InstanceVariableReadNode) && x.compact_child_nodes.all?(&plain) }
      nope("this select", n) unless args.size == 1 && plain.(args[0].expression)
      names = @app.columns(c).map(&:name)
      l = Columns.new(names, ->(x) { x.to_s }).instance_eval(args[0].expression.slice)
      l.is_a?(Array) && l.all? { names.include?(_1.to_s) } ? l.map(&:to_s) : nope("this select", n)
    end
    # Active Record puts a proc of its own around a rule that takes no owner.
    def own_scope(r)
      s = r.scope
      return s unless s.source_location[0].end_with?("associations/builder/association.rb")
      v = s.binding.local_variables.map { s.binding.local_variable_get(_1) }.find { |x| x.is_a?(Proc) && !x.equal?(s) && !x.source_location[0].end_with?("builder/association.rb") }
      v || nope("the association #{r.name}, whose rule cannot be found")
    end
    # transaction do ... end. An error that leaves it takes back what it wrote: with Rails behind, the whole request starts
    # again there.
    def in_transaction(n)
      nope("transaction without a block, or with options", n) if n.block.nil? || n.arguments
      mine = tmp
      emit "cx.rt.writes()?"
      emit "let #{mine} = cx.rt.begin_tx()?"
      code, v = lines { settle(call_block(blk_of(n.block), [])) }
      r = nil
      unless %i[nil never].include?(v.type)
        r = tmp
        emit "let #{r}: #{blood(v.type)} = #{zero(v.type)}"
      end
      emit "try {"
      @fn.lines.concat(code)
      emit "#{r} = #{v.code}" if r
      emit "} catch { rt.Raise { .. } => {"
      # Left by return, next or break, it is kept; by an error, not.
      emit "if cx.rt.jump != 0 { cx.rt.end_tx(#{mine})? } else { cx.rt.broke(#{mine})? }"
      emit "fail rt.Raise {}"
      emit "} }"
      emit "cx.rt.end_tx(#{mine})?"
      r ? V.new(r, v.type) : v.type == :never ? v : NIL
    end
    def own_columns(c) = V.new(nil, [:arr, :str], @app.columns(c).map(&:name), [:list, @app.columns(c).map { from_ruby(_1.name) }])
    def rich_scope?(c, name)
      m = name.to_s.match(/\Awith_rich_text_(\w+?)(_and_embeds)?\z/) or return false
      d = @app.find_def(c, name)
      !!rich_text_of(c, m[1]) && (d.nil? || d.file.to_s.include?("action_text") || d.file.to_s.include?("actiontext"))
    end
    def wanted(c, v, n, &found)
      list = v.type == :options ? v.lit.map { |k, _| k } : v.type.is_a?(Array) && v.type[0] == :arr ? v.parts[1].flat_map { _1.type == :options ? _1.lit.keys : _1.lit } : [v.lit]
      list.each do |s|
        r = @app.reflection(c, s.to_s) or nope("includes(#{s.inspect})", n)
        next unless r.macro == :belongs_to && !r.polymorphic? && r.scope.nil?
        learn([:preload, c, s.to_sym], :bool)
        found.(s.to_s)
      end
    end
    def open_rel(me, what)
      st = hold("cx.rt.rel_open(#{me.code}, #{text("SELECT #{what} FROM #{tq(me.type[1])}")})?", :node)
      emit "let _ = cx.rt.step(#{st.code})?"
      st.code
    end
    def hold(code, type) = type == :node && code.start_with?("cx.rt.rel_open") ? (t = tmp; emit("let #{t}: u64 = #{code}"); V.new(t, :node)) : super

    def plucked(me, names, n)
      c = me.type[1]
      return V.new("0", :never) if names.map { |x| !x.is_a?(Grouped::Field) && fetched_late?(c, x.to_s) && looks_into(c, x.to_s) }.any?
      fs = names.map { |x| field_of(c, x, n) }
      types = fs.map(&:type)
      t = types.size == 1 ? types[0] : [:tup, types]
      list = new_list(t)
      st = tmp
      emit "let #{st}: u64 = cx.rt.rel_open(#{me.code}, #{text("SELECT #{fs.map(&:sql).join(", ")} FROM #{tq(c)}")})?"
      emit "while cx.rt.step(#{st})? {"
      vals = fs.each_with_index.map { |f, i| read_field(f, st, i) }
      emit "#{slot(arrays(t), list)}.push(#{coerce(types.size == 1 ? vals[0] : tuple(vals), t).code})"
      emit "}"
      list
    end

    # ---------- functions of a model ----------

    # Whether the query has a row (exists?): none where it is limited to none, as Rails answers before it asks
    # (`return false if limit_value == 0`); else its first row, the limit it had taken for one.
    def write_there(c, name) = [sig(name, ", q: u32", "bool"), "if cx.rt.rels[q.to_u64()].rows is .Some(a) { return #{arrays([:obj, c])}[a.to_u64()].len() > 0 }", "if cx.rt.rels[q.to_u64()].limit == 0 { return false }", "let one = cx.rt.rel_limit(q, 1, .None)", "let st = cx.rt.rel_open(one, #{text("SELECT 1 AS one FROM #{tq(c)}")})?", "let there = cx.rt.step(st)?", "rt.Sqlite.reset(st)", "there", "}"]
    def write_count(c, name, col = nil)
      what = col ? cq(c, col) : nil
      [sig(name, ", q: u32", "i64"), "if cx.rt.rels[q.to_u64()].rows is .Some(a) { #{"return #{arrays([:obj, c])}[a.to_u64()].len().to_i64()" unless col} }",
       "let st = cx.rt.rel_count(q, #{text(what || cq(c, "id"))}, #{!!col}, #{text(tq(c))})?", "let _ = cx.rt.step(st)?", "let n = rt.Sqlite.col_int(st, 0)", "rt.Sqlite.reset(st)", "n", "}"]
    end
    def write_first(c, name, order)
      return super if order == "any"
      [sig(name, ", q0: u32", "Option<u32>"),
       order == "asc" ? "let q = cx.rt.rel_ordered(q0, #{text("#{cq(c, "id")} ASC")})" : "if cx.rt.rels[q0.to_u64()].order.len() > 0 { fail cx.rt.elsewhere(\"the last of an ordered query\") }\nlet q = cx.rt.rel_order(q0, #{text("#{cq(c, "id")} DESC")})",
       "let one = cx.rt.rel_limit(q, 1, .None)", "let a = #{model_fn(c, :rows)}(mut cx, one)?", "if #{arrays([:obj, c])}[a.to_u64()].len() == 0 { return .None }", ".Some(#{arrays([:obj, c])}[a.to_u64()][0])", "}"]
    end

    # ---------- records ----------

    def obj_call(me, n, args, used)
      c = me.type[1]
      name = n.name.to_s
      # Known from the next pass on.
      if fetched_late?(c, name.chomp("?")) && !@app.find_def(c, n.name) && args.empty? then looks_into(c, name.chomp("?")); return V.new("0", :never) end
      if (k = left_out(c, name.chomp("=").chomp("?"))) then nope("a #{k.type} column (#{c}##{k.name})", n) unless @app.find_def(c, n.name) end
      case n.name
      when :update_column, :update_columns
        me = held(me)
        h = n.name == :update_column ? { expr(args[0]).lit => expr(args[1]) } : expr(args[0]).lit
        nope("#{n.name} with values that are worked out", n) unless h.is_a?(Hash)
        ks = h.keys.map { |k| cols(c).find { _1.name == k.to_s && !_1.type.is_a?(Array) } || nope("the column #{k} of #{c}", n) }
        vs = h.values.each_with_index.map { |v, i| coerce(for_column(c, ks[i], v, n), [:opt, col_type(c, ks[i])], n).then { hold(_1.code, _1.type) } }
        st = tmp
        emit "cx.rt.writes()?"
        emit "let #{st}: u64 = cx.rt.sql(#{text("UPDATE #{tq(c)} SET #{ks.map { "\"#{_1.name}\" = ?" }.join(", ")} WHERE #{cq(c, "id")} = ?")})?"
        vs.each_with_index { |v, i| b = tmp; emit "let #{b} = #{bind(v)}"; emit "cx.rt.bind(#{st}, #{i + 1}, #{b})" }
        emit "cx.rt.bind(#{st}, #{vs.size + 1}, rt.int_bind(#{rec(me)}.c_id))"
        emit "cx.rt.run(#{st})?"
        ks.each_with_index { |k, i| emit "#{rec(me)}.c_#{k.name} = #{vs[i].code}" }
        return V.new("true", :bool)
      when :id then return V.new("#{rec(me)}.c_id", [:opt, :int]) if args.empty?
      when :[] then return obj_call(me, CallLike.new(n, expr(args[0]).lit.to_sym), [], used) if args.size == 1 && expr(args[0]).lit
      when :read_attribute then return obj_call(me, CallLike.new(n, expr(args[0]).lit.to_sym), [], used) if expr(args[0]).lit
      when :class then return V.new(nil, [:class, @app.model(c)])
      when :reload
        me = held(me)
        t = hold("#{model_fn(c, :find)}(mut cx, #{rec(me)}.c_id)?", [:obj, c])
        # What the record remembers beside its columns stays.
        remembered(c).each { |k, _| emit "#{rec(t)}.i_#{k} = #{rec(me)}.i_#{k}" }
        emit "#{rec(me)} = #{rec(t)}"
        return me
      when :transaction then return in_transaction(n)
      when :association
        return V.new(nil, [:association_of, me, expr(args[0]).lit]) if args.size == 1 && expr(args[0]).lit
      when :destroyed? then return V.new("false", :bool)
      when :==, :eql? then return equal(me, expr(args[0]), false)
      when :hash then return nil
      end
      # has_one_attached :photo. Whether there is a file is known here; what is done with it is Active Storage's.
      if args.empty? && (at = @app.model(c).respond_to?(:reflect_on_attachment) && @app.model(c).reflect_on_attachment(name.to_sym)) && !@app.find_def(c, n.name)
        nope("#{name}, which is many files", n) unless at.macro == :has_one_attached
        return V.new(nil, :attached, [held(me), name])
      end
      if args.empty? && (r = @app.reflection(c, name)) && !@app.find_def(c, n.name)
        v = association(held(me), r, n) and return v
      end
      super
    end
    # profile&.photo&.attached?
    def safe_call(n, used)
      return super if n.arguments || !n.receiver
      me = settle(expr(n.receiver))
      if opt?(me.type) && me.type[1].is_a?(Array) && me.type[1][0] == :obj && (c = @app.model(me.type[1][1])).respond_to?(:reflect_on_attachment) && c.reflect_on_attachment(n.name)&.macro == :has_one_attached && !@app.find_def(c, n.name)
        return V.new(nil, :attached, [held(me), n.name.to_s])
      end
      # Worked out already: not a second time.
      it = given(me, n)
      same = Hashes::Rewritten.new(n, [], n.block, n.name)
      same.define_singleton_method(:receiver) { it }
      super(same, used)
    end
    def attached_call(me, n, args, used)
      owner, name = me.lit
      if opt?(owner.type)
        x, r = tmp, tmp
        code, v = lines { settle(attached_call(V.new(nil, :attached, [V.new(x, owner.type[1]), name]), n, args, used) || (return nil)) }
        emit "let #{r}: Option<bool> = .None"
        emit "if #{owner.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = .Some(#{v.code})"
        emit "}"
        return V.new(r, [:opt, :bool])
      end
      return nil unless %i[attached? present? blank? nil?].include?(n.name) && args.empty?
      return from_ruby(false) if n.name == :nil?
      c = owner.type[1]
      sql = "\"active_storage_attachments\".\"record_id\" = ? AND \"active_storage_attachments\".\"record_type\" = '#{@app.model(c).polymorphic_name}' AND \"active_storage_attachments\".\"name\" = '#{name}'"
      # Asked for all the records at once when Rails would have fetched them so; here each is asked for by itself.
      st = tmp
      emit "let #{st}: u64 = cx.rt.sql(#{text("SELECT 1 FROM \"active_storage_attachments\" WHERE #{sql} LIMIT 1")})?"
      emit "cx.rt.bind(#{st}, 1, rt.int_bind(#{rec(owner)}.c_id))"
      there = hold("cx.rt.step(#{st})?", :bool)
      emit "rt.Sqlite.reset(#{st})"
      n.name == :blank? ? V.new("!#{there.code}", :bool) : there
    end
    # What another record, or records, of this one are.
    # A query with an association's own rule put on it.
    def ruled(q, r, n)
      node, file = @app.lambda_node(own_scope(r))
      nope("the association #{r.name}, whose rule asks its owner", n) if node.parameters
      # A rule that reads names from around it (has_rich_text's `where(name: name)`) is written out here, with them.
      outside = closed_over(own_scope(r), node)
      if outside.any?
        at = { vars: outside, me: q, cls: @fn.raw_cls, mod: @app.model(r.klass.name), kind: :relation, file:, prefix: "#{@fn.prefix}r#{@fn.frames += 1}_", ret: nil, blk: nil, def_node: node }
        v = with_ctx(at) { settle(body(node.body)) }
        nope("the association #{r.name}, whose rule gives #{show(v.type)}", n) unless v.type == q.type
        return v
      end
      scope(outside) do
        call_def(Def.new(Compiler::LambdaDef.new(r.name, node), file, @app.model(r.klass.name)), q, [], n, kind: :relation, mod: @app.model(r.klass.name))
      end
    end
    # A key is mostly a number; one may be a text (primary_key: :code).
    def key_bind(me, name)
      k = cols(me.type[1]).find { _1.name == name.to_s } or nope("the key #{name} of #{me.type[1]}")
      kind = %i[int str].include?(k.type) ? k.type : nope("a key of the kind #{k.type}")
      "rt.#{kind}_bind(#{rec(me)}.c_#{name})"
    end
    def association(me, r, n)
      c = me.type[1]
      if r.macro == :belongs_to
        return nil if !r.polymorphic? && r.scope.nil? && key_of_other(r) == "id"
        return owner_of_many(me, r, n) if r.polymorphic?
        q = hold("cx.rt.rel_where(#{rel_new(r.klass.name).code}, #{text("#{cq(r.klass.name, key_of_other(r))} = ?")}, [#{key_bind(me, r.foreign_key)}])", [:rel, r.klass.name])
        if r.scope
          q = ruled(q, r, n)
        end
        return hold("#{model_fn(r.klass.name, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, r.klass.name]])
      end
      nope("the association #{r.name}: #{r.macro}", n) unless %i[has_many has_one].include?(r.macro)
      nope("an association to #{r.name}, which is not a table here", n) unless @app.tables.key?(r.klass.table_name)
      to = r.klass.name
      q = rel_new(to)
      if r.through_reflection?
        t = r.through_reflection
        s = r.source_reflection
        nope("the association #{r.name}, through one with rules of its own", n) if t.scope || s.scope || s.polymorphic? || t.through_reflection? || s.through_reflection? || t.type || s.type
        mid = t.klass.name
        on = s.macro == :belongs_to ? "#{cq(mid, s.foreign_key)} = #{cq(to, key_of_other(s))}" : "#{cq(mid, key_of_own(s))} = #{cq(to, s.foreign_key)}"
        q = hold("cx.rt.rel_joins(#{q.code}, #{text(" INNER JOIN #{tq(mid)} ON #{on}")})", q.type)
        key = t.macro == :belongs_to ? [cq(mid, "id"), t.foreign_key] : [cq(mid, t.foreign_key), key_of_own(t)]
        q = hold("cx.rt.rel_where(#{q.code}, #{text("#{key[0]} = ?")}, [#{key_bind(me, key[1])}])", q.type)
      else
        own = "#{rec(me)}.c_#{key_of_own(r)}"
        q = hold("cx.rt.rel_where(#{q.code}, #{text("#{cq(to, r.foreign_key)} = ?")}, [#{key_bind(me, key_of_own(r))}])", q.type)
        q = hold("cx.rt.rel_where(#{q.code}, #{text("#{cq(to, r.type)} = ?")}, [rt.Bind.Text(#{text(r.active_record.polymorphic_name)})])", q.type) if r.type
        (@fk ||= {})[q.code] = [r.foreign_key.to_s, own] unless r.type || r.scope
      end
      if r.scope
        q = ruled(q, r, n)
      end
      return q if r.macro == :has_many
      # has_one: asked once for each record.
      f = "one_#{flat(c)}_#{r.name}"
      @ones = (@ones || {}).merge([c, r.name.to_s] => to)
      _ = f
      hold("#{model_fn(to, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, to]])
    end
    def owner_of_many(_me, r, n) = nope("the association #{r.name}, which may be of several kinds", n)

    # What `inspect` writes of a value of a plain kind.
    def inspected(v, n)
      v = settle(v)
      return from_ruby(v.lit.inspect) if v.lit && !v.parts && !v.lit.is_a?(V)
      case v.type
      when :nil then from_ruby("nil")
      when :int, :float, :bool then settle(V.new(nil, :str, nil, [v]))
      when :str, :safe then hold("cx.rt.inspect(#{v.code})?", :str)
      when :sym then hold("cx.rt.inspect_sym(#{v.code})?", :str)
      when :json, :jsonx then hold("cx.rt.json_inspect(#{v.code})?", :str)
      when :date then settle(typed_call(v, d = Prism.parse("x.strftime('%a, %d %b %Y')").value.statements.body[0], d.arguments.arguments, true))
      else
        nope("`inspect` on #{show(v.type)}", n) unless v.type.is_a?(Array)
        case v.type[0]
        when :any then settle(fan(v) { |x| settle(inspected(x, n)) })
        when :hash
          # As this app's own Ruby writes a hash: 3.4 and later put spaces around the arrow and symbols before a colon.
          new = RUBY_VERSION >= "3.4"
          names = opt?(v.type[1]) ? [bare(v.type[1])] : any?(v.type[1]) ? kinds_of(v.type[1]) : [v.type[1]]
          nope("`inspect` on #{show(v.type)}", n) unless void?(v.type[1]) || names.all? { %i[str int nil].include?(_1) || (_1 == :sym && !new) }
          return from_ruby("{}") if void?(v.type[1])
          pairs = new_list(:str)
          walk(held(v)) do |k, x|
            key = inspected(k, n)
            emit "#{slot(arrays(:str), pairs)}.push(#{settle(V.new(nil, :str, nil, [settle(key), new ? " => " : "=>", settle(inspected(x, n))])).code})"
          end
          join = Prism.parse("x.join(', ')").value.statements.body[0]
          settle(V.new(nil, :str, nil, ["{", typed_call(pairs, join, join.arguments.arguments, true), "}"]))
        when :tup
          vs = spread(v, 0).map { |x| settle(inspected(x, n)) }
          settle(V.new(nil, :str, nil, ["[", *vs.flat_map { [", ", _1] }.drop(1), "]"]))
        when :enum then inspected(V.new(enum_value(v.code, v.type), :str), n)
        when :opt
          r, x = tmp, tmp
          emit "let #{r} = #{text("nil")}"
          code, = lines { emit "#{r} = #{settle(inspected(V.new(x, v.type[1]), n)).code}" }
          emit "if #{v.code} is .Some(#{x}) {"
          @fn.lines.concat(code)
          emit "}"
          V.new(r, :str)
        when :arr
          # A list nothing was ever put into has no place in the program.
          return from_ruby("[]") if v.type[1] == :nil
          out, i, x = new_list(:str), tmp, tmp
          from = slot(arrays(v.type[1]), v)
          emit "for #{i} in 0..#{from}.len() { let #{x} = #{from}[#{i}]"
          code, = lines { emit "#{slot(arrays(:str), out)}.push(#{settle(inspected(V.new(x, v.type[1]), n)).code})" }
          @fn.lines.concat(code)
          emit "}"
          all = typed_call(out, Prism.parse("x.join(', ')").value.statements.body[0], Prism.parse("x.join(', ')").value.statements.body[0].arguments.arguments, true)
          settle(V.new(nil, :str, nil, [from_ruby("["), all, from_ruby("]")]))
        else nope("`inspect` on #{show(v.type)}", n) end
      end
    end
    def typed_call(me, n, args, used)
      return inspected(me, n) if n.name == :inspect && args.empty? && (%i[nil int float bool str sym safe date].include?(me.type) || (me.type.is_a?(Array) && %i[opt arr enum tup any hash].include?(me.type[0])))
      super
    end

    def class_call(me, n, args, used)
      k = me.type[1]
      if defined?(Arel) && k == Arel && n.name == :sql
        s = whole_text(expr(args[0]))
        s = settle(s) if s.lit.nil?
        nope("Arel.sql of #{show(s.type)}", n) unless s.type == :str
        return V.new(s.code, :sql, s.lit || (respond_to?(:pinned_text, true) ? pinned_text(s) : nil))
      end
      if k == Date && %i[new civil].include?(n.name) && args.size == 3
        y, m, d = args.map { whole_number(need(settle(expr(_1)), :to_i), n) }
        if [y, m, d].all? { _1.lit.is_a?(Integer) }
          return V.new((Date.new(y.lit, m.lit, d.lit) - Date.new(1970, 1, 1)).to_i.to_s, :date)
        end
        t = hold("rt.days_of(#{y.code}, #{m.code}, #{d.code})", :date)
        c = tmp
        emit "let #{c} = rt.civil(#{t.code} * 86_400_000_000)"
        emit "if #{c}.m != #{m.code} || #{c}.d != #{d.code} { fail cx.rt.elsewhere(\"a date there is not\") }"
        return t
      end
      super
    end
    # More about a date.
    def date_call(me, n, args, used)
      case n.name
      when :past? then V.new("(#{me.code} < rt.floor_div(cx.rt.now, 86_400_000_000))", :bool)
      when :future? then V.new("(#{me.code} > rt.floor_div(cx.rt.now, 86_400_000_000))", :bool)
      when :today? then V.new("(#{me.code} == rt.floor_div(cx.rt.now, 86_400_000_000))", :bool)
      when :to_date then me
      when :between? then a, b = args.map { need(expr(_1), :between?) }; V.new("(#{me.code} >= #{a.code} && #{me.code} <= #{b.code})", :bool)
      when :clamp then a, b = args.map { need(expr(_1), :clamp) }; args.size == 2 ? V.new("std.num.clamp(#{me.code}, #{a.code}, #{b.code})", :date) : nil
      when :wday then V.new("rt.modulo(#{me.code} + 4, 7)", :int)
      when :yesterday, :prev_day then args.empty? ? V.new("(#{me.code} - 1)", :date) : nil
      when :tomorrow, :next_day, :succ then args.empty? ? V.new("(#{me.code} + 1)", :date) : nil
      else super end
    end
    def binary(a, op, b, n)
      a, b = settle(a), settle(b)
      if bare(a.type) == :date && b.type != :nil && !%i[== !=].include?(op)
        a = need(a, op)
        b = need(b, :coerce)
        return V.new("(#{a.code} #{op} #{b.code})", :date) if %i[+ -].include?(op) && b.type == :int
        return V.new("(#{a.code} #{op} #{b.code})", :bool) if %i[< > <= >=].include?(op) && b.type == :date
        if %i[+ -].include?(op) && %i[span mspan].include?(b.type)
          m = months(b)
          return V.new("rt.floor_div(rt.months_on(#{a.code} * 86_400_000_000, #{op == :- ? "0 - #{m}" : m}), 86_400_000_000)", :date) if m
          nope("a date and a length of time that is not whole days", n) unless b.lit.is_a?(ActiveSupport::Duration) ? (b.lit.to_i % 86_400).zero? : (b.lit.is_a?(Array) && %i[days weeks].include?(b.lit[1])) || b.code.include?("86400000000")
          return V.new("(#{a.code} #{op} (#{b.code} / 86_400_000_000))", :date)
        end
      end
      super(a, op, b, n)
    end
    def for_facts = nil
  end
  class Compiler
    prepend Relations
  end
  class App
    def model_of_table(t) = (@by_table ||= ActiveRecord::Base.descendants.reject(&:abstract_class?).group_by(&:table_name))[t]&.min_by { _1.name.length }&.name
  end
end
