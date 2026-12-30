module Bor
  # Rows put together and counted (`group(:round).count`), what written SQL gives (`pick(Arel.sql("COUNT(*)"))`), and
  # lists given to a call with a star whose length is known here.
  module Grouped
    NIL = V.new(".None", :nil).freeze
    Group = Struct.new(:rel, :fields, :having, :binds)
    # One thing a query gives: its kind in the program, the SQL that asks for it, and how it is read.
    Field = Struct.new(:type, :sql, :how, :of)

    def static?(v) = %i[grouped preloader].include?(v.type) || super
    def blood(t) = t == :sql ? "rt.S" : super
    def show(t) = { sql: "written SQL", grouped: "a grouped query", preloader: "a preloader" }[t] || super

    # What only the compiler holds has no code of its own: used as a value of the program it is made one, or said here.
    def hold(code, type) = code.nil? ? nope("#{show(type)}, which only the compiler holds, used as a value") : super
    def coerce(v, t, node = nil)
      return super unless v.code.nil? && !v.parts && !%i[never nil].include?(v.type)
      made = real(v)
      nope("#{show(v.type)}, which only the compiler holds, used as a value", node) if made.code.nil?
      super(made, t, node)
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
      return super unless n.name == :group && args.any? && n.block.nil?
      c = me.type[1]
      fields = args.flat_map do |a|
        v = expr(a)
        (v.lit.is_a?(Array) ? v.lit : [v.lit]).map { |x| x.is_a?(Symbol) || x.is_a?(String) ? field_of(c, x, n) : nope("group by #{a.slice}", n) }
      end
      V.new(nil, :grouped, Group.new(me, fields, nil, []))
    end
    def grouped_call(me, n, args, _used)
      g = me.lit
      c = g.rel.type[1]
      again = ->(rel) { V.new(nil, :grouped, Group.new(rel, g.fields, g.having, g.binds)) }
      case n.name
      when :order, :reorder, :limit, :where, :joins, :left_joins, :offset, :unscope, :merge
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
        V.new(nil, :grouped, Group.new(g.rel, g.fields, [g.having, sql].compact.join(" AND "), g.binds + binds))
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
    # Each row of a grouped query.
    def through(g, fields)
      st = @grouped_at = tmp
      emit "let #{st}: u64 = cx.rt.rel_grouped(#{g.rel.code}, #{text("SELECT #{fields.map(&:sql).join(", ")} FROM #{tq(g.rel.type[1])}")}, #{text(g.fields.map(&:sql).join(", "))}, #{g.having ? text(g.having) : "rt.S { v: 0 }"}, [#{g.binds.join(", ")}])?"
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
        all = l.parts && l.parts[0] == :list ? l.parts[1] : (vs = written_once(r.name)) ? vs.map { expr(_1) } : tup?(l.type) ? spread(l, 0) : nil
        return if all.nil? || all.size > 16
        blk = blk_of(x.block)
        return all.map { |v| call_block(blk, [v]) }
      end
    end

    # The things of a list a variable is given once, written out, and that nothing changes: plain values, settings and
    # constants, which say the same however often they are asked.
    def written_once(name)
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
      name = expr_word(args[0])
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

    def class_call(me, n, args, used)
      k = me.type[1]
      # What is fetched beforehand changes nothing of the answer.
      return V.new(nil, :preloader) if defined?(ActiveRecord::Associations::Preloader) && k == ActiveRecord::Associations::Preloader && n.name == :new
      super
    end
    def preloader_call(_me, n, args, _used) = n.name == :call && args.empty? ? NIL : nil

    # config/plans.yml by Rails.application.config_for(:plans). One without code in it says the same wherever the app is
    # served, and is known here; one with code is read there (settings.rb).
    def rails_app_call(me, n, args, used)
      return super unless n.name == :config_for && args.size == 1 && ((name = expr(args[0]).lit).is_a?(Symbol) || name.is_a?(String))
      file = Rails.root.join("config", "#{name}.yml")
      return super if !file.file? || file.read.include?("<%")
      (@config_files ||= {})[name.to_s] ||= begin
        r = from_ruby(plain_config(Rails.application.config_for(name.to_sym))) or nope("config/#{name}.yml, which holds more than plain values", n)
        facts.same(["plain", ["config_for", name.to_s], []], "config/#{name}.yml")
        r
      end
    end
    def plain_config(v) = v.is_a?(Hash) ? v.to_h.transform_values { plain_config(_1) } : v.is_a?(Array) ? v.map { plain_config(_1) } : v

    def date_call(me, n, args, used)
      return V.new("(#{me.code} + 2_440_588)", :int) if n.name == :jd && args.empty?
      super
    end
    def int_call(me, n, args, used)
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
      return super unless n.name == :clamp && args.any?
      a, b = args.size == 1 ? expr(args[0]).then { |r| r.type == :range || (r.type == :bounds && r.lit.nil?) ? r.parts : nope("clamp to #{show(r.type)}", n) } : args.map { settle(expr(_1)) }
      # The nearer end comes back as it was written: a whole number stays one.
      nope("clamp of a Float between #{show(a.type)} and #{show(b.type)}", n) unless [a, b].all? { |v| %i[float nil].include?(v.type) }
      v = hold(me.code, :float)
      v = hold("(if #{v.code} < #{a.code} { #{a.code} } else { #{v.code} })", :float) unless a.type == :nil
      v = hold("(if #{v.code} > #{b.code} { #{b.code} } else { #{v.code} })", :float) unless b.type == :nil
      v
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

    FRESH = %i[dup clone map select filter reject compact uniq to_a sort_by sort + - first last take drop flat_map filter_map reverse].freeze
    def list_call(me, n, args, used)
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
    # A list and one that may be nil: nil is an error in Ruby.
    def plus_lists(a, b, n) = super(a, opt?(b.type) && (arr?(b.type[1]) || tup?(b.type[1])) ? need(b, :+) : b, n)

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
      nope("`#{n.name}` of a hash with a default of its own", n) if %i[default default_proc].include?(n.name)
      super
    end
    def hash_get(h, k)
      r = super
      return r unless @types[[:hash_default]] && arr?(h.type[2])
      @pools["h_def"] = "(u32, u32)"
      @fns[[:plain, "hash_default"]] ||= ["fn hash_default(cx: Cx, h: u32) -> Option<u32> {", "let i = cx.h_def.len()", "while i > 0 { i -= 1", "if cx.h_def[i].0 == h { return .Some(cx.h_def[i].1) } }", ".None", "}"]
      hold("(if #{held(r).code} is .None { hash_default(cx, #{h.code}) } else { #{r.code} })", r.type)
    end

    # ---------- JSON ----------

    # nil.to_h is an empty hash, and so is a JSON value that is one.
    def typed_call(me, n, args, used)
      if opt?(me.type) && json?(me.type[1]) && args.empty? && n.block.nil? && %i[to_h to_hash].include?(n.name)
        nope("to_hash of nil", n) if n.name == :to_hash
        me = held(me)
        r = hold(text("{}"), me.type[1])
        emit "if #{me.code} is .Some(x) { #{r.code} = cx.rt.json_only(x, '{')? }"
        return r
      end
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
    def config_for(_app, name) = Rails.application.config_for(name.to_sym)
  end
  class Compiler
    prepend Grouped
  end
end
