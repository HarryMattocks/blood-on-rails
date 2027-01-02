module Bor
  # What an association is given to hold: record.association(:name).target = other, for a belongs_to with a rule or a
  # key of its own, which asks the database each time it is read; and whether one is loaded, asked of a record that
  # may be nothing.
  module Targets
    def given_target?(r) = r.macro == :belongs_to && !r.polymorphic? && (r.scope || key_of_other(r) != "id")

    # Such an association is read from what it was given, when it was given something, and from the database when not.
    # A has_one the app somewhere gives its record by hand (record.association(:profile).target = x): the record notes
    # what it was given (g_NAME: 0 nothing given, 1 given nothing, else the record's place and 2), and is asked that
    # before the database. Which names are given so is read from the app's source once.
    def given_ones
      @given_ones ||= Dir[Rails.root.join("app/**/*.rb").to_s, Rails.root.join("lib/**/*.rb").to_s].flat_map do |f|
        File.read(f).scan(/association\(:(\w+)\)(?:\.tap\s*(?:\{|do)[^\n]*?|\s*)\.?target\s*=/).flatten
      end.uniq
    end
    def given_one?(r) = r.macro == :has_one && !r.through_reflection? && given_ones.include?(r.name.to_s)
    def association(me, r, n)
      if given_one?(r) && me.type.is_a?(Array) && me.type[0] == :obj
        me = held(me)
        out = tmp
        emit "let #{out}: Option<u32> = .None"
        emit "if #{rec(me)}.g_#{r.name} == 0 {"
        @fn.depth += 1
        v = settle(super(me, r, n))
        @fn.depth -= 1
        emit "#{out} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
        emit "} else if #{rec(me)}.g_#{r.name} > 1 { #{out} = .Some((#{rec(me)}.g_#{r.name} - 2).to_u32()) }"
        return V.new(out, [:opt, [:obj, r.klass.name]])
      end
      return held_many(me, r, n) { super(_1, r, n) } if r.macro == :has_many && given_many?(me.type[1], r)
      return super unless given_target?(r)
      me = held(me)
      out = tmp
      emit "let #{out}: Option<u32> = #{rec(me)}.a_#{r.name}"
      code, v = lines { @fn.depth += 1; x = settle(super(me, r, n)); @fn.depth -= 1; x }
      emit "if #{out}.is_none() && !(#{given_nothing(me, r)}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      emit "}"
      V.new(out, [:opt, [:obj, r.klass.name]])
    end
    def association_of_call(me, n, args, used)
      _, owner, name = me.type
      r = owner.type.is_a?(Array) ? @app.reflection(owner.type[1], name.to_s) : nil
      # association(:x).tap { |a| a.target = ... }.loaded!: the block is given the association, which is given back;
      # loaded! says what giving it a target has said already.
      if n.name == :tap && args.empty? && n.block.is_a?(Prism::BlockNode)
        call_block(blk_of(n.block), [me])
        return me
      end
      return r&.macro == :belongs_to ? me : Compiler::NIL if n.name == :loaded! && args.empty? && !n.block && r && (given_one?(r) || r.macro == :has_many || given_target?(r))
      if r && n.name == :target= && args.size == 1 && given_one?(r) && !opt?(owner.type)
        v = settle(expr(args[0]))
        nope("the target of #{name} as #{show(v.type)}", n) unless bare(v.type) == [:obj, r.klass.name] || v.type == :nil
        owner = held(owner)
        v = held(v)
        emit "#{rec(owner)}.g_#{name} = #{v.type == :nil ? "1" : opt?(v.type) ? "(match #{v.code} { .Some(x) => x.to_i64() + 2, .None => 1 })" : "#{v.code}.to_i64() + 2"}"
        return v
      end
      return many_given(owner, r, settle(expr(args[0])), n) if r && n.name == :target= && args.size == 1 && r.macro == :has_many
      return super unless r && n.name == :target= && args.size == 1 && given_target?(r)
      v = settle(expr(args[0]))
      owner = held(owner)
      nope("the target of #{name} as #{show(v.type)}", n) unless bare(v.type) == [:obj, r.klass.name] || v.type == :nil
      v = held(v)
      emit "#{rec(owner)}.a_#{name} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      nothing_given(owner, r, v, n)
      v
    end
    # An association given nothing (`.target = nil`) is loaded and empty in Rails: asked again it is nil, and the
    # database is not asked. A record has no place for "nothing, and known to be nothing", so it notes the key it had
    # when it was given nothing (n_NAME: the key and one; 0 when it never was): as long as the key is that one, the answer is nil.
    # With another key Rails would find the association stale and ask again, and so is it here.
    def nothing_noted?(r)
      given_target?(r) && (k = cols(r.active_record.name).find { _1.name == r.foreign_key.to_s }) && k.type == :int ? true : false
    rescue Unsupported
      false
    end
    def given_nothing(me, r) = nothing_noted?(r) ? "(#{rec(me)}.n_#{r.name} > 0 && #{rec(me)}.n_#{r.name} == (#{rec(me)}.c_#{r.foreign_key} ?? 0) + 1)" : "false"
    def nothing_given(owner, r, v, n)
      return if !opt?(v.type) && v.type != :nil && !nothing_noted?(r)
      unless nothing_noted?(r)
        emit(v.type == :nil ? "if true { fail cx.rt.elsewhere(\"an association given nothing to hold (#{r.active_record.name}##{r.name})\") }" : "if #{v.code}.is_none() { fail cx.rt.elsewhere(\"an association given nothing to hold (#{r.active_record.name}##{r.name})\") }")
        return
      end
      key = "((#{rec(owner)}.c_#{r.foreign_key} ?? 0) + 1)"
      emit "#{rec(owner)}.n_#{r.name} = #{v.type == :nil ? key : opt?(v.type) ? "if #{v.code}.is_none() { #{key} } else { 0 }" : "0"}"
    end
    # A has_many that is somewhere given its records (video.association(:matches).target = list) keeps them in the
    # record, as a query that already has its rows: what reads them reads those very records, what asks the database
    # (where, order, count) still asks it. Not given any, it is the query it always was.
    def given_many?(c, r) = @given_many&.dig(c.to_s)&.include?(r.name.to_s)
    def held_many(me, r, _n)
      me = held(me)
      out = tmp
      emit "let #{out}: u32 = 0"
      emit "if #{rec(me)}.h_#{r.name} is .Some(q) { #{out} = q } else {"
      q = yield(me)
      emit "#{out} = #{q.code}"
      emit "#{rec(me)}.h_#{r.name} = .Some(#{out})" # and once read, its rows stay with the record
      emit "}"
      f = @fk&.dig(q.code) and @fk[out] = f
      V.new(out, q.type)
    end
    def many_given(owner, r, v, n)
      c = owner.type[1].to_s
      to = r.klass.name
      v = hold("#{model_fn(to, :rows)}(mut cx, #{v.code})?", [:arr, [:obj, to]]) if v.type == [:rel, to]
      if opt?(v.type) && arr?(v.type[1])
        # no list at all is Rails' to say
        t = tmp
        emit "let .Some(#{t}) = #{held(v).code} else { fail cx.rt.elsewhere(\"no list given to an association to hold (#{c}##{r.name})\") }"
        v = V.new(t, v.type[1])
      end
      if v.type == [:arr, [:opt, [:obj, to]]]
        # a list that might have nothing in a place: with a record in every place it is the list of them
        v = held(v)
        all = hold("#{arrays([:obj, to])}_new([])", [:arr, [:obj, to]])
        from = arrays([:opt, [:obj, to]])
        emit "for i in 0..#{from}[#{v.code}.to_u64()].len() { if #{from}[#{v.code}.to_u64()][i] is .Some(x) { #{arrays([:obj, to])}[#{all.code}.to_u64()].push(x) } else { fail cx.rt.elsewhere(\"nothing among the records an association is given\") } }"
        v = all
      end
      nope("the records of #{r.name} as #{show(v.type)}", n) unless v.type == [:arr, [:obj, to]]
      unless given_many?(c, r)
        ((@given_many ||= {})[c] ||= []) << r.name.to_s
        once_more
      end
      owner = held(owner)
      v = held(v)
      q = association(owner, r, n)
      emit "#{rec(owner)}.h_#{r.name} = .Some(cx.rt.rel_holding(#{q.code}, #{v.code}))"
      v
    end
    def struct(c)
      names = @given_many&.dig(c.to_s) || []
      noted = belongs(c).select { nothing_noted?(_1) }.map { "n_#{_1.name}: i64 = 0, " }
      noted += @app.model(c).reflect_on_all_associations(:has_one).select { given_one?(_1) }.map { "g_#{_1.name}: i64 = 0, " }
      return super if names.empty? && noted.empty?
      super.map { |l| l.sub("mask: rt.Bits = rt.Bits {}, ", "mask: rt.Bits = rt.Bits {}, #{names.map { "h_#{_1}: Option<u32> = .None, " }.join}#{noted.join}") }
    end
    # pluck(Arel.sql("CASE WHEN t.starts > 0 THEN t.views ELSE t.other END")): a choice the database makes between
    # columns. What it gives is what those columns hold, when they all hold one kind (whole numbers, numbers with a
    # point, or texts); nothing where a column may hold nothing, where there is no ELSE, or where NULL is written.
    # The conditions are the database's to read. A text written inside the SQL could hide a word of the CASE: Rails'.
    def raw_field(c, sql, n)
      super
    rescue Blocked, Refused
      raise
    rescue Unsupported
      s = sql.strip
      m = s.match(/\ACASE\s+WHEN\s+(.+)\s+END\z/im)
      raise unless m && !s.include?("'") && s.scan(/\bCASE\b/i).size == 1
      body = m[1]
      rest = body[/\s+ELSE\s+(.+)\z/im, 1]
      arms = body.sub(/\s+ELSE\s+.+\z/im, "").split(/\s+WHEN\s+/i).map { |arm| arm.split(/\s+THEN\s+/i, 2)[1] }
      raise if arms.any?(&:nil?)
      gives = [*arms, *rest].map(&:strip)
      fields = gives.reject { _1.match?(/\ANULL\z/i) }.map { |g| g.match?(/\A[\w."]+\z/) && !g.match?(/\A\d/) ? field_of(c, g.delete('"'), n) : (raise) }
      hows = fields.map(&:how).uniq
      raise unless hows.size == 1 && %i[int float str].include?(hows[0]) && fields.all? { bare(_1.type) == hows[0] }
      some = rest && gives.none? { _1.match?(/\ANULL\z/i) } && fields.none? { opt?(_1.type) }
      Grouped::Field.new(some ? hows[0] : [:opt, hows[0]], s, hows[0], hows[0])
    end
    # pluck(:id, :retention) where the column is a list kept in the row (PostgreSQL): the list, read as a record's is.
    def field_of(c, x, n)
      super
    rescue Blocked, Refused
      raise
    rescue Unsupported => e
      raise unless e.message == "pluck of a list column" && (x.is_a?(Symbol) || x.is_a?(String)) && pg?
      k = cols(c).find { _1.name == x.to_s }
      raise unless k && k.type.is_a?(Array) && %i[int str].include?(k.type[1])
      Grouped::Field.new(k.null == false ? k.type : [:opt, k.type], cq(c, k.name), [:list, k.type[1]], k.type)
    end
    def read_field(f, st, i)
      return super unless f.how.is_a?(Array) && f.how[0] == :list
      got = hold("#{list_col(f.how[1])}(mut cx, #{st}, #{i})?", [:opt, f.of])
      opt?(f.type) ? got : V.new("(#{got.code} ?? #{arrays(f.how[1])}_new([]))", f.type)
    end
    # where(sql) with a text that is put together while the program runs and nothing to fill in: the condition as it
    # is written, in brackets. A `?` in it would be taken for a place to fill, so such a text is Rails'.
    def where_text(me, n, args, used)
      a = held(settle(expr(args[0])))
      emit "if cx.rt.include(#{a.code}, #{text("?")}) { fail cx.rt.elsewhere(\"a condition put together with a ? in it\") }"
      me = held(me)
      out, at = tmp, tmp
      emit "let #{out}: u32 = #{me.code}"
      # A blank text is no condition at all.
      emit "if !cx.rt.blank(#{a.code}) {"
      emit "let #{at} = cx.rt.begin()"
      emit "cx.rt.add(#{text("(")})"
      emit "cx.rt.add(#{a.code})"
      emit "cx.rt.add(#{text(")")})"
      emit "#{out} = cx.rt.rel_where(#{me.code}, cx.rt.done(#{at}), [])"
      emit "}"
      V.new(out, me.type)
    end
    # where("status IN (?)", [a, b, c]): a list that is written out stands in its place thing by thing, as Rails
    # writes it; an empty one is NULL there.
    def where_sql(me, sql, more, n, no = false)
      return super if more.empty? || more.last.is_a?(Prism::KeywordHashNode) || sql.count("?") != more.size
      vs = more.map { expr(_1) }
      each = vs.zip(more).map { |v, a| given(v, a) }
      # the things of a list that is written out, or that the source spells whole
      things = ->(v) { v.parts && v.parts[0] == :list ? v.parts[1] : v.lit.is_a?(Array) && v.lit.all? { |x| [Integer, String, Symbol, V].any? { x.is_a?(_1) } } ? v.lit.map { _1.is_a?(V) ? _1 : from_ruby(_1) } : nil }
      return super(me, sql, each, n, no) unless vs.any? { things.(_1) }
      i = -1
      out = []
      sql = sql.gsub("?") do
        v = vs[i += 1]
        all = things.(v) or next (out << each[i]; "?")
        next "NULL" if all.empty?
        all.each { |x| out << given(x, more[i]) }
        (["?"] * all.size).join(",")
      end
      super(me, sql, out, n, no)
    end
    def put_together?(node)
      return false if node.is_a?(Prism::KeywordHashNode) || node.is_a?(Prism::HashNode) || node.is_a?(Prism::StringNode) || node.is_a?(Prism::SymbolNode)
      _, v = lines { whole_text(expr(node)) }
      v.type == :str && v.lit.nil? && !(v.parts && v.parts[0] == :list)
    end
    # ---------- a query written for its SQL ----------

    # Model.where(...).group(:x).select("'d', x, NULL, MAX(updated_at)").to_sql: a query that picks what it is
    # written to pick (no `*` among it), wanted as SQL to go into other SQL (a UNION). Its SQL is written where the
    # select stands (sqltext.rb's kind of SQL, with its values in it); `having("...")` adds to it, `to_sql` gives
    # it. A select that names every thing it picks (`x AS y`) in a way records can be read from stays what it was.
    def blood(t) = t == :sqlsel ? "rt.S" : super
    def show(t) = t == :sqlsel ? "a query written for its SQL" : super
    def written_pick(c, args, n)
      return unless n.name == :select && args.size == 1 && !n.block && args[0].is_a?(Prism::StringNode)
      items = apart(args[0].unescaped).map(&:strip)
      return if items.any? { _1 == "*" || _1.end_with?(".*") }
      return items unless items.all? { _1.match?(/\sas\s/i) }
      # every thing named: for its SQL only when records could not be read from it
      fields = begin
        lines { more_fields(c, n, args) }[1]
      rescue Unsupported
        nil
      end
      fields.nil? || fields.any? { |_, f| f.type.nil? } ? items : nil
    end
    def sql_of(rel, c, pick, tail) = hold("cx.rt.rel_sql_tail(#{(rel.code ? rel : rel_new(c)).code}, #{text("SELECT #{pick} FROM #{tq(c)}")}, #{text(tail)})?", :sqlsel)
    def sqlsel_call(me, n, args, _used)
      case n.name
      when :to_sql then args.empty? && !n.block ? V.new(me.code, :sqlq) : nil
      when :having
        sql = args.size == 1 && !n.block && whole_text(expr(args[0])).lit
        nope("having with #{args.map(&:slice).join(", ")}", n) unless sql.is_a?(String) && !sql.include?("?")
        me = held(me)
        at = tmp
        emit "let #{at} = cx.rt.begin()"
        emit "cx.rt.add(#{me.code})"
        emit "cx.rt.add(#{text(" HAVING (#{sql})")})"
        hold("cx.rt.done(#{at})", :sqlsel)
      end
    end
    def grouped_call(me, n, args, used)
      g = me.lit
      items = written_pick(g.rel.type[1], args, n)
      return super unless items && g.having.nil? && !g.more
      sql_of(g.rel, g.rel.type[1], args[0].unescaped, " GROUP BY #{g.fields.map(&:sql).join(", ")}")
    end
    # connection.select_rows(sql): the rows the database gives for SQL made of queries, each a list of its values
    # as Rails' adapter hands them over: nil, a whole number, a Float, a text, true or false, and on PostgreSQL a
    # moment for a timestamp. A value of any other kind (an exact number, a date) is Rails' to read.
    # A Float among the things of a list that are joined into a text: as Float#to_s writes it.
    def add_text(p)
      return super unless p.is_a?(V) && p.type == :float && !p.parts
      emit "cx.rt.add_float(#{p.code})?" # straight into the text that is being built
    end
    # where(id: picks[:ids]) with a value that is one of several kinds (it came out of a hash of mixed things): the
    # kind that is a list of what the column holds is the one meant; any other kind is Rails' to ask with.
    def test_of(c, k, v, n)
      col = cols(c).find { _1.name == k.to_s }
      # A list whose things are of several kinds (lists of numbers and of pairs kept in one hash become one kind of
      # list): each thing must be of the column's kind, or Rails asks.
      mixed = ->(t) { arr?(t) && (any?(t[1]) || opt?(t[1])) && kinds_of(t[1]).size > 2 && kinds_of(t[1]).include?(col.type) }
      if col && !v.parts && %i[int str].include?(col.type) && v.type.is_a?(Array) && (mixed.(v.type) || (opt?(v.type) && mixed.(v.type[1])))
        v = held(settle(v))
        if opt?(v.type)
          some = tmp
          emit "let .Some(#{some}) = #{v.code} else { fail cx.rt.elsewhere(\"a condition on a list that is nil\") }"
          v = V.new(some, v.type[1])
        end
        out = new_list(col.type)
        walk(v) do |x|
          y = tmp
          emit "let .K#{kind_id(col.type)}(#{y}) = #{held(x).code} else { fail cx.rt.elsewhere(\"a condition on a list with what is not of the column's kind\") }"
          emit "#{slot(arrays(col.type), out)}.push(#{y})"
        end
        return super(c, k, out, n)
      end
      return super if v.parts || !v.type.is_a?(Array) || v.type[0] != :any
      return super unless col
      want = kinds_of(v.type).select { |t| arr?(t) && bare(t[1]) == col.type && !opt?(t[1]) }
      return super unless want.size == 1 && %i[int str].include?(col.type)
      x = tmp
      emit "let .K#{kind_id(want[0])}(#{x}) = #{held(settle(v)).code} else { fail cx.rt.elsewhere(\"a condition on what is no list of the column's kind\") }"
      super(c, k, V.new(x, want[0]), n)
    end
    ROW_KINDS = %i[nil int float str time bool].freeze
    def class_call(me, n, args, used)
      k = me.type[1]
      if defined?(Digest::MD5) && k == Digest::MD5 && n.name == :hexdigest && args.size == 1 && !n.block
        v = need(settle(expr(args[0])), :hexdigest)
        one = ->(x) { %i[str safe].include?(x.type) ? hold("cx.rt.md5_hex(#{x.code})?", :str) : nope("Digest::MD5.hexdigest of #{show(x.type)}", n) }
        return any?(v.type) ? settle(fan(held(v), &one)) : one.(v)
      end
      return V.new(nil, :connection) if n.name == :connection && args.empty? && !n.block && k.is_a?(Class) && defined?(ActiveRecord::Base) && k <= ActiveRecord::Base && k.method(:connection).owner.name.to_s.start_with?("ActiveRecord")
      super
    end
    def connection_call(me, n, args, used)
      return super unless n.name == :select_rows && args.size.between?(1, 2) && !n.block
      sql = settle(expr(args[0]))
      nope("select_rows of #{show(sql.type)}", n) unless %i[sqlq str].include?(sql.type)
      cell = ROW_KINDS.reduce { |a, b| union(a, b) }
      rows = new_list([:arr, cell])
      st, i, k, c = tmp, tmp, tmp, tmp
      emit "let #{st} = cx.rt.rows_open(#{sql.code})?"
      emit "while cx.rt.rows_step(#{st})? {"
      row = new_list(cell)
      emit "let #{i}: i32 = 0"
      emit "while #{i} < rt.Sqlite.cols(#{st}) {"
      emit "let #{k} = cx.rt.rows_kind(#{st}, #{i})?"
      emit "let #{c}: #{blood(cell)} = #{zero(cell)}"
      [[1, :int, "rt.Sqlite.col_int(#{st}, #{i})"], [2, :float, "rt.Sqlite.col_real(#{st}, #{i})"], [3, :str, "(cx.rt.col_str(#{st}, #{i}) ?? rt.S { v: 0 })"],
       [4, :time, "(cx.rt.col_time(#{st}, #{i}) ?? 0)"], [5, :bool, "(rt.Sqlite.col_int(#{st}, #{i}) != 0)"]].each do |kind, t, code|
        emit "if #{k} == #{kind} {"
        emit "#{c} = #{coerce(hold(code, t), cell, n).code}"
        emit "}"
      end
      emit "#{slot(arrays(cell), row)}.push(#{c})"
      emit "#{i} += 1"
      emit "}"
      emit "#{slot(arrays([:arr, cell]), rows)}.push(#{row.code})"
      emit "}"
      rows
    end
    # The first and the last of a query that already has its rows are of those rows, as Rails has them.
    def rel_call(me, n, args, used)
      return sql_of(me, me.type[1], args[0].unescaped, "") if written_pick(me.type[1], args, n)
      return where_text(me, n, args, used) if n.name == :where && args.size == 1 && !n.block && me.code && put_together?(args[0])
      return super unless %i[first last].include?(n.name) && args.empty? && !n.block && me.code
      c = me.type[1]
      me = held(me)
      out = tmp
      code, v = lines { x = super(me, n, args, used); x && settle(x) }
      unless v && v.type.is_a?(Array) && bare(v.type) == [:obj, c]
        @fn.lines.concat(code)
        return v
      end
      emit "let #{out}: Option<u32> = .None"
      emit "if cx.rt.rels[#{me.code}.to_u64()].rows is .Some(a) {"
      emit "let n = #{arrays([:obj, c])}[a.to_u64()].len()"
      emit "if n > 0 { #{out} = .Some(#{arrays([:obj, c])}[a.to_u64()][#{n.name == :first ? "0" : "n - 1"}]) }"
      emit "} else {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, [:opt, [:obj, c]], n).code}"
      emit "}"
      V.new(out, [:opt, [:obj, c]])
    end
    # record&.association(:name)&.loaded?: nothing for no record, and for a record what loaded? says here (no).
    def on_call_node(n, used: true)
      r = n.receiver
      # nil.to_f is 0.0 and nil.to_i is 0: so for what may be nil, or is one of several kinds with nil among them.
      if %i[to_f to_i].include?(n.name) && n.arguments.nil? && !n.block && r && !n.safe_navigation? && !n.is_a?(Hashes::Rewritten)
        _, seen = lines { settle(expr(r)) }
        zero_of = -> { from_ruby(n.name == :to_f ? 0.0 : 0) }
        if seen.type == :nil then expr(r); return zero_of.()
        elsif opt?(seen.type) || (any?(seen.type) && kinds_of(seen.type).include?(:nil))
          v = held(settle(expr(r)))
          one = ->(x) { x.type == :nil ? zero_of.() : settle(typed_call(x, n, [], true) || nope("`#{n.name}` on #{show(x.type)}", n)) }
          return settle(fan(v, &one)) if any?(v.type)
          t = n.name == :to_f ? :float : :int
          out = tmp
          emit "let #{out}: #{blood(t)} = #{zero(t)}"
          some(v) { |x| emit "#{out} = #{coerce(one.(x), t, n).code}" }
          return V.new(out, t)
        end
      end
      # query.arel.exists, given to `where`: "EXISTS (the query)", SQL made of a query like any `to_sql` (sqltext.rb).
      if n.name == :exists && n.arguments.nil? && !n.block && r.is_a?(Prism::CallNode) && r.name == :arel && r.arguments.nil? && !r.block && r.receiver
        q = settle(expr(r.receiver))
        nope("`arel` on #{show(q.type)}", n) unless q.type.is_a?(Array) && q.type[0] == :rel && q.code
        c = q.type[1]
        sub = hold("rt.w_rel_sql(mut cx.rt, #{q.code}, #{text("SELECT #{tq(c)}.* FROM #{tq(c)}")})?", :sqlq)
        return settle(V.new(nil, :sqlq, nil, ["EXISTS (", sub, ")"]))
      end
      asked = n.name == :loaded? && n.arguments.nil? && !n.block && r.is_a?(Prism::CallNode) && r.name == :association && !r.block &&
              r.arguments&.arguments&.size == 1 && r.arguments.arguments[0].is_a?(Prism::SymbolNode) && r.receiver
      return super unless asked
      said = ->(x) { typed_call(typed_call(x, r, r.arguments.arguments, true) || nope("`association` on #{show(x.type)}", n), n, [], true) || nope("whether #{r.arguments.slice} is loaded", n) }
      unless r.safe_navigation?
        # Of a value that may be a record of one class or of another: the associations themselves are of two kinds
        # and cannot be one value, but whether each is loaded is one answer. Asked of each kind in its own arm.
        kind = begin lines { expr(r.receiver) }[1].type rescue nil end
        return super unless kind.is_a?(Array) && kind[0] == :any
        return fan(expr(r.receiver)) { |x| x.type == :nil ? nope("`association` on nil", n) : said.(x) }
      end
      whose = settle(expr(r.receiver))
      return NIL if whose.type == :nil
      return said.(whose) unless opt?(whose.type)
      whose = held(whose)
      out = tmp
      emit "let #{out}: Option<bool> = .None"
      some(whose) { |x| emit "#{out} = Option.Some(#{said.(x).code})" }
      V.new(out, [:opt, :bool])
    end
    NIL = V.new(".None", :nil).freeze
  end
  class Compiler
    prepend Targets
  end
end
