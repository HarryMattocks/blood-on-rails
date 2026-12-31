module Bor
  # What an association is given to hold: record.association(:name).target = other, for a belongs_to with a rule or a
  # key of its own, which asks the database each time it is read; and whether one is loaded, asked of a record that
  # may be nothing.
  module Targets
    def given_target?(r) = r.macro == :belongs_to && !r.polymorphic? && (r.scope || key_of_other(r) != "id")

    # Such an association is read from what it was given, when it was given something, and from the database when not.
    def association(me, r, n)
      return held_many(me, r, n) { super(_1, r, n) } if r.macro == :has_many && given_many?(me.type[1], r)
      return super unless given_target?(r)
      me = held(me)
      out = tmp
      emit "let #{out}: Option<u32> = #{rec(me)}.a_#{r.name}"
      code, v = lines { @fn.depth += 1; x = settle(super(me, r, n)); @fn.depth -= 1; x }
      emit "if #{out}.is_none() {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      emit "}"
      V.new(out, [:opt, [:obj, r.klass.name]])
    end
    def association_of_call(me, n, args, used)
      _, owner, name = me.type
      r = owner.type.is_a?(Array) ? @app.reflection(owner.type[1], name.to_s) : nil
      return many_given(owner, r, settle(expr(args[0])), n) if r && n.name == :target= && args.size == 1 && r.macro == :has_many
      return super unless r && n.name == :target= && args.size == 1 && given_target?(r)
      v = settle(expr(args[0]))
      nope("the target of #{name} as #{show(v.type)}", n) unless bare(v.type) == [:obj, r.klass.name]
      v = held(v)
      # Given nothing, Rails has it loaded and empty; here nothing means "ask the database", so that is Rails' to keep.
      emit "if #{v.code}.is_none() { fail cx.rt.elsewhere(\"an association given nothing to hold\") }" if opt?(v.type)
      emit "#{rec(held(owner))}.a_#{name} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      v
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
        emit "let .Some(#{t}) = #{held(v).code} else { fail cx.rt.elsewhere(\"an association given nothing to hold\") }"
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
      names = @given_many&.dig(c.to_s) or return super
      super.map { |l| l.sub("mask: rt.Bits = rt.Bits {}, ", "mask: rt.Bits = rt.Bits {}, #{names.map { "h_#{_1}: Option<u32> = .None, " }.join}") }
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
    # The first and the last of a query that already has its rows are of those rows, as Rails has them.
    def rel_call(me, n, args, used)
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
      # query.arel.exists, given to `where`: "EXISTS (the query)", SQL made of a query like any `to_sql` (sqltext.rb).
      if n.name == :exists && n.arguments.nil? && !n.block && r.is_a?(Prism::CallNode) && r.name == :arel && r.arguments.nil? && !r.block && r.receiver
        q = settle(expr(r.receiver))
        nope("`arel` on #{show(q.type)}", n) unless q.type.is_a?(Array) && q.type[0] == :rel && q.code
        c = q.type[1]
        sub = hold("rt.w_rel_sql(mut cx.rt, #{q.code}, #{text("SELECT #{(@picked ||= {})[q.code] || "#{tq(c)}.*"} FROM #{tq(c)}")})?", :sqlq)
        return settle(V.new(nil, :sqlq, nil, ["EXISTS (", sub, ")"]))
      end
      asked = n.name == :loaded? && n.arguments.nil? && !n.block && r.is_a?(Prism::CallNode) && r.name == :association && !r.block &&
              r.arguments&.arguments&.size == 1 && r.arguments.arguments[0].is_a?(Prism::SymbolNode) && r.receiver && r.safe_navigation?
      return super unless asked
      whose = settle(expr(r.receiver))
      return NIL if whose.type == :nil
      return V.new("false", :bool, false) unless opt?(whose.type)
      hold("(match #{whose.code} { .Some(_) => Option.Some(false), .None => Option<bool>.None })", [:opt, :bool])
    end
    NIL = V.new(".None", :nil).freeze
  end
  class Compiler
    prepend Targets
  end
end
