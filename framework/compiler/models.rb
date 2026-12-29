module Bor
  # Active Record: columns, relations, saving and validations, written out for each model from db/schema.rb.
  class Compiler
    def setup = @ivars = {}

    def pool(c) = "cx.r_#{Words.under(c)}"
    def rec(v) = "#{pool(v.type[1])}[#{v.code}.to_u64()]"
    def cols(c) = @app.columns(c).each { |k| nope("a #{k.type} column (#{@app.table(c)}.#{k.name})") if %i[decimal date json binary clock].include?(k.type) }
    def tag(c) = (@tags ||= {})[c] ||= @tags.size + 1
    def owner(v) = "(#{tag(v.type[1])}u64 << 32 | #{v.code}.to_u64())"
    BINDS = { int: "rt.int_bind(%s)", bool: "rt.bool_bind(%s)", str: "rt.str_bind(%s)", float: "rt.float_bind(%s)", time: "cx.rt.time_bind(%s)" }

    # Functions every model needs, written the first time each is used.
    def model_fn(c, what, *more)
      name = "#{what}_#{c}#{"_#{more.join("_")}" if more.any?}"
      (@models_used ||= {})[c] = true
      return name if @fns.key?([:model, name])
      @fns[[:model, name]] = []
      @fns[[:model, name]] = send(:"write_#{what}", c, name, *more)
      name
    end
    def sig(name, args, ret) = "fn #{name}(mut cx: Cx#{args}) -> #{ret} needs { #{NEEDS} } fails { rt.Raise } {"

    def struct(c)
      ["@derive(Copy) pub struct R_#{c} { saved: bool = false, mask: u64 = 0, #{cols(c).map { |k| "c_#{k.name}: Option<#{blood(k.type)}> = .None" }.join(", ")} }"]
    end
    def select(c) = "SELECT #{cols(c).map { |k| "\"#{@app.table(c)}\".\"#{k.name}\"" }.join(", ")} FROM \"#{@app.table(c)}\""

    def write_load(c, name)
      get = cols(c).each_with_index.map { |k, i| "c_#{k.name}: cx.rt.col_#{k.type}(st, #{i})" }
      [sig(name, ", st: u64", "u32"), "let r = R_#{c} { saved: true, #{get.join(", ")} }", "#{pool(c)}.push(r)", "(#{pool(c)}.len() - 1).to_u32()", "}"]
    end
    # The rows of a relation, read once however often it is asked.
    def write_rows(c, name)
      list = arrays([:obj, c])
      [sig(name, ", q: u32", "u32"), "if cx.rt.rels[q.to_u64()].rows is .Some(a) { return a }", "let st = cx.rt.rel_open(q, #{text(select(c))})?", "let a = #{list}_new([])",
       "while cx.rt.step(st)? { let r = #{model_fn(c, :load)}(mut cx, st)?", "#{list}[a.to_u64()].push(r) }", "cx.rt.rels[q.to_u64()].rows = .Some(a)", "a", "}"]
    end
    def write_find(c, name)
      [sig(name, ", id: Option<i64>", "u32"), "let st = cx.rt.sql(#{text("#{select(c)} WHERE \"#{@app.table(c)}\".\"id\" = ? LIMIT 1")})?", "cx.rt.bind(st, 1, rt.int_bind(id))",
       "if !cx.rt.step(st)? { fail cx.rt.raise(.NotFound, #{q("Couldn't find #{c}")}) }", "let r = #{model_fn(c, :load)}(mut cx, st)?", "rt.Sqlite.reset(st)", "r", "}"]
    end
    def write_count(c, name)
      [sig(name, ", q: u32", "i64"), "let st = cx.rt.rel_open(q, #{text("SELECT COUNT(*) FROM \"#{@app.table(c)}\"")})?", "let _ = cx.rt.step(st)?", "let n = rt.Sqlite.col_int(st, 0)", "rt.Sqlite.reset(st)", "n", "}"]
    end
    def write_first(c, name, order)
      [sig(name, ", q0: u32", "Option<u32>"), "let q = q0", ("if cx.rt.rels[q.to_u64()].order.len() == 0 { q = cx.rt.rel_order(q, #{text("\"#{@app.table(c)}\".\"id\" ASC")}) }" if order == "asc"),
       "let one = cx.rt.rel_limit(q, 1, .None)", "let a = #{model_fn(c, :rows)}(mut cx, one)?", "let rows = #{arrays([:obj, c])}[a.to_u64()].len()", "if rows == 0 { return .None }", ".Some(#{arrays([:obj, c])}[a.to_u64()][0])", "}"].compact
    end
    def write_blank(c, name)
      defaults = cols(c).filter_map { |k|
        next if k.default.nil?
        v = case k.type when :str then text(k.default) when :bool, :int, :float then k.default.to_s else next end
        "c_#{k.name}: .Some(#{v})"
      }
      ["fn #{name}(mut cx: Cx) -> u32 {", "#{pool(c)}.push(R_#{c} { #{defaults.join(", ")} })", "(#{pool(c)}.len() - 1).to_u32()", "}"]
    end
    # One column from what a form sent.
    def write_put(c, name, col)
      k = cols(c).find { _1.name == col }
      cast = case k.type
             when :str then ".Some(cx.rt.params[p.to_u64()].val)"
             else "cx.rt.cast_#{k.type}(cx.rt.params[p.to_u64()].val)" end
      ["fn #{name}(mut cx: Cx, me: u32, p: u32) {", "let kind = cx.rt.params[p.to_u64()].kind", "if kind != rt.TEXT && kind != rt.NULL { return }",
       "let v: Option<#{blood(k.type)}> = if kind == rt.NULL { .None } else { #{cast} }", "#{model_fn(c, :set, col)}(mut cx, me, v)", "}"]
    end
    # Remembers which columns changed, as an UPDATE names only those.
    def write_set(c, name, col)
      i = cols(c).index { _1.name == col }
      k = cols(c)[i]
      at = "#{pool(c)}[me.to_u64()]"
      eq = k.type == :str ? "cx.rt.same(a, b)" : "a == b"
      ["fn #{name}(mut cx: Cx, me: u32, v: Option<#{blood(k.type)}>) {", "let old = #{at}.c_#{col}", "let same = match (old, v) { (.Some(a), .Some(b)) => #{eq}, (.None, .None) => true, _ => false }",
       "if same { return }", "#{at}.c_#{col} = v", "#{at}.mask = #{at}.mask | #{1 << i}", "}"]
    end
    def write_valid(c, name)
      me = V.new("me", [:obj, c])
      out = [sig(name, ", me: u32", "bool"), "cx.rt.forgive(#{owner(me)})"]
      say = ->(attr, msg) { "cx.rt.fail_on(#{owner(me)}, #{text(attr)}, #{text(msg)})" }
      @app.macros(c, :belongs_to).each do |m|
        as = m.arguments.arguments
        next if option(as, :optional).is_a?(Prism::TrueNode)
        n = as[0].unescaped
        out << "if #{pool(c)}[me.to_u64()].c_#{n}_id is .Some(id) { let st = cx.rt.sql(#{text("SELECT 1 FROM \"#{@app.table(target(as, n))}\" WHERE \"id\" = ?")})?"
        out << "rt.Sqlite.bind_int(st, 1, id)" << "let there = cx.rt.step(st)?" << "rt.Sqlite.reset(st)" << "if !there { #{say[n, "must exist"]} } } else { #{say[n, "must exist"]} }"
      end
      @app.macros(c, :validates).each do |m|
        names, opts = m.arguments.arguments.partition { _1.is_a?(Prism::SymbolNode) }
        names.map(&:unescaped).each do |a|
          k = cols(c).find { _1.name == a } or raise Unsupported.new("validates :#{a}, which is not a column", "#{@app.classes[c].file}:#{m.location.start_line}")
          at = "#{pool(c)}[me.to_u64()].c_#{a}"
          (opts.first&.elements || []).each do |o|
            rule, how = o.key.unescaped, o.value
            case rule
            when "presence" then out << "if #{blank(V.new(at, [:opt, k.type]))} { #{say[a, "can't be blank"]} }"
            when "length"
              out << "let n_#{a}: i64 = match #{at} { .Some(s) => cx.rt.chars(s), .None => 0 }"
              how.elements.each do |e|
                x = e.value.value
                many = x == 1 ? "character" : "characters"
                case e.key.unescaped
                when "minimum" then out << "if n_#{a} < #{x} { #{say[a, "is too short (minimum is #{x} #{many})"]} }"
                when "maximum" then out << "if n_#{a} > #{x} { #{say[a, "is too long (maximum is #{x} #{many})"]} }"
                when "is" then out << "if n_#{a} != #{x} { #{say[a, "is the wrong length (should be #{x} #{many})"]} }"
                else raise Unsupported.new("length: #{e.key.unescaped}", "#{@app.classes[c].file}:#{m.location.start_line}") end
              end
            when "uniqueness"
              raise Unsupported.new("uniqueness with options", "#{@app.classes[c].file}:#{m.location.start_line}") unless how.is_a?(Prism::TrueNode)
              out << "{ let st = cx.rt.sql(#{text("SELECT 1 FROM \"#{@app.table(c)}\" WHERE \"#{a}\" IS ? AND \"id\" IS NOT ? LIMIT 1")})?" << "let b1 = #{BINDS[k.type] % at}" << "cx.rt.bind(st, 1, b1)" <<
                "cx.rt.bind(st, 2, rt.int_bind(#{pool(c)}[me.to_u64()].c_id))" << "let there = cx.rt.step(st)?" << "rt.Sqlite.reset(st)" << "if there { #{say[a, "has already been taken"]} } }"
            else raise Unsupported.new("validates #{rule}:", "#{@app.classes[c].file}:#{m.location.start_line}") end
          end
        end
      end
      out << "cx.rt.failures(#{owner(me)}) == 0" << "}"
    end
    def option(args, name) = args.grep(Prism::KeywordHashNode).flat_map(&:elements).find { _1.key.unescaped == name.to_s }&.value
    def target(args, name) = (o = option(args, :class_name)) ? o.unescaped : Words.camel(Words.singular(name))

    # false when a validation failed, as `save` answers.
    def write_save(c, name)
      at = "#{pool(c)}[me.to_u64()]"
      own = cols(c).reject { _1.name == "id" }
      t = @app.table(c)
      idx = ->(n) { cols(c).index { |k| k.name == n } }
      stamp = ->(n) { cols(c).any? { _1.name == n } }
      out = [sig(name, ", me: u32", "bool"), "if !#{model_fn(c, :valid)}(mut cx, me)? { return false }", "if #{at}.saved {", "if #{at}.mask == 0 { return true }"]
      out << "#{model_fn(c, :set, "updated_at")}(mut cx, me, .Some(cx.rt.now))" if stamp["updated_at"]
      out << "let mask = #{at}.mask" << "let at = cx.rt.begin()" << "cx.rt.add(#{text("UPDATE \"#{t}\" SET ")})" << "let sep = false"
      own.each { |k| out << "if mask & #{1 << idx[k.name]} != 0 { if sep { cx.rt.text.push_str(\", \") }" << "sep = true" << "cx.rt.text.push_str(#{q("\"#{k.name}\" = ?")}) }" }
      out << "cx.rt.add(#{text(" WHERE \"#{t}\".\"id\" = ?")})" << "let st = cx.rt.sql(cx.rt.done(at))?" << "let i: i32 = 1"
      own.each { |k| out << "if mask & #{1 << idx[k.name]} != 0 { let b = #{BINDS[k.type] % "#{at}.c_#{k.name}"}" << "cx.rt.bind(st, i, b)" << "i += 1 }" }
      out << "cx.rt.bind(st, i, rt.int_bind(#{at}.c_id))" << "cx.rt.run(st)?" << "} else {"
      %w[created_at updated_at].select(&stamp).each { |n| out << "if #{at}.c_#{n} is .None { #{at}.c_#{n} = .Some(cx.rt.now) }" }
      out << "let st = cx.rt.sql(#{text("INSERT INTO \"#{t}\" (#{own.map { "\"#{_1.name}\"" }.join(", ")}) VALUES (#{own.map { "?" }.join(", ")})")})?"
      own.each_with_index { |k, i| out << "{ let b = #{BINDS[k.type] % "#{at}.c_#{k.name}"}" << "cx.rt.bind(st, #{i + 1}, b) }" }
      out << "cx.rt.run(st)?" << "#{at}.c_id = .Some(rt.Sqlite.last_id(cx.rt.db))" << "#{at}.saved = true" << "}" << "#{at}.mask = 0" << "true" << "}"
    end
    def write_destroy(c, name)
      out = [sig(name, ", me: u32", "bool")]
      @app.macros(c, :has_many, :has_one).each do |m|
        how = option(m.arguments.arguments, :dependent) or next
        raise Unsupported.new("dependent: on an association", "#{@app.classes[c].file}:#{m.location.start_line}") # its records first, in one transaction
      end
      out << "let st = cx.rt.sql(#{text("DELETE FROM \"#{@app.table(c)}\" WHERE \"#{@app.table(c)}\".\"id\" = ?")})?" << "cx.rt.bind(st, 1, rt.int_bind(#{pool(c)}[me.to_u64()].c_id))" << "cx.rt.run(st)?" << "#{pool(c)}[me.to_u64()].saved = false" << "true" << "}"
    end

    # ---------- calls ----------

    def const_call(name, n, args)
      return nil unless @app.model?(name)
      case n.name
      when :new, :create, :create!
        r = hold("#{model_fn(name, :blank)}(mut cx)", [:obj, name])
        assign(r, args[0]) if args[0]
        n.name == :new ? r : save(r, n.name == :create!)
      when :find then hold("#{model_fn(name, :find)}(mut cx, #{as_id(settle(expr(args[0])))})?", [:obj, name])
      when :all then hold("cx.rt.rel()", [:rel, name])
      else
        rel_call(hold("cx.rt.rel()", [:rel, name]), n, args, true)
      end
    end
    def as_id(v)
      case v.type
      when :int then "Option.Some(#{v.code})"
      when :str then "cx.rt.cast_int(#{v.code})"
      when [:opt, :int] then v.code
      else nope "find(#{show(v.type)})" end
    end

    def rel_call(me, n, args, used)
      c = me.type[1]
      case n.name
      when :all, :includes, :preload then me
      when :where
        return where(me, expr(args[0]).lit, n) if args.size == 1 && args[0].is_a?(Prism::KeywordHashNode)
        sql = expr(args[0])
        nope("where with SQL that is not a plain text", n) unless sql.lit
        vals = args[1..].map { |a| bind(settle(expr(a))) }
        hold("cx.rt.rel_where(#{me.code}, #{text("(#{sql.lit})")}, [#{vals.join(", ")}])", me.type)
      when :order
        cl = args.flat_map { |a|
          v = expr(a)
          next v.lit.map { |k, d| "\"#{@app.table(c)}\".\"#{k}\" #{d.lit.to_s.upcase}" } if v.type == :options
          v.type == :sym ? "\"#{@app.table(c)}\".\"#{v.lit}\" ASC" : v.lit || nope("order by a computed text", n)
        }
        hold("cx.rt.rel_order(#{me.code}, #{text(cl.join(", "))})", me.type)
      when :limit then hold("cx.rt.rel_limit(#{me.code}, #{need(expr(args[0]), :limit).code}, .None)", me.type)
      when :offset then hold("cx.rt.rel_limit(#{me.code}, 0, .Some(#{need(expr(args[0]), :offset).code}))", me.type)
      when :count then hold("#{model_fn(c, :count)}(mut cx, #{me.code})?", :int)
      when :find_by then hold("#{model_fn(c, :first, "any")}(mut cx, #{where(me, expr(args[0]).lit, n).code})?", [:opt, [:obj, c]])
      when :first then args.empty? ? hold("#{model_fn(c, :first, "asc")}(mut cx, #{me.code})?", [:opt, [:obj, c]]) : nil
      when :each, :map, :size, :length, :empty?, :any?, :to_a
        rows = hold("#{model_fn(c, :rows)}(mut cx, #{me.code})?", [:arr, [:obj, c]])
        n.name == :to_a ? rows : arr_call(rows, n, args, used)
      else scope_call(me, n, args) end
    end
    def bind(v)
      b = bare(v.type)
      nope "a #{show(b)} in a query" unless BINDS[b = b == :safe || b == :sym ? :str : b]
      BINDS[b] % coerce(v, opt(v.type)).code
    end
    def where(me, opts, n)
      opts.reduce(me) do |q, (k, v)|
        c = me.type[1]
        v = settle(v)
        if v.type.is_a?(Array) && v.type[0] == :obj then k = "#{k}_id"; v = V.new("#{rec(v)}.c_id", [:opt, :int]) end
        nope("#{c} has no column #{k}", n) unless cols(c).any? { _1.name == k.to_s }
        next hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(c)}\".\"#{k}\" IS NULL")}, [])", me.type) if v.type == :nil
        hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(c)}\".\"#{k}\" #{opt?(v.type) ? "IS" : "="} ?")}, [#{bind(v)}])", me.type)
      end
    end
    def scope_call(me, n, args)
      c = me.type[1]
      m = @app.macros(c, :scope).find { _1.arguments.arguments[0].unescaped == n.name.to_s } or return nil
      l = m.arguments.arguments[1]
      names = l.parameters&.parameters&.requireds.to_a.map(&:name)
      vals = args.map { settle(expr(_1)) }
      was, @relation = @relation, me
      scope(names.zip(vals).to_h) { body(l.body) }
    ensure
      @relation = was
    end

    def obj_call(me, n, args, _used)
      c = me.type[1]
      name = n.name.to_s
      me = hold(me.code, me.type) unless me.code.match?(/\A\w+\z/)
      if (k = cols(c).find { _1.name == name }) && args.empty? then return V.new("#{rec(me)}.c_#{name}", [:opt, k.type]) end
      if name.end_with?("=") && (k = cols(c).find { _1.name == name.chomp("=") })
        v = settle(expr(args[0]))
        emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{coerce(v, [:opt, k.type], n).code})"
        return v
      end
      if @app.find_def(c, n.name) then return call_def(c, me, @app.find_def(c, n.name)[1], args.map { expr(_1) }, n) end
      if (m = @app.macros(c, :belongs_to).find { _1.arguments.arguments[0].unescaped == name })
        to = target(m.arguments.arguments, name)
        id = V.new("#{rec(me)}.c_#{name}_id", [:opt, :int])
        q = hold("cx.rt.rel()", [:rel, to])
        q = hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(to)}\".\"id\" = ?")}, [#{bind(id)}])", [:rel, to])
        return hold("#{model_fn(to, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, to]])
      end
      if (m = @app.macros(c, :has_many).find { _1.arguments.arguments[0].unescaped == name })
        to = target(m.arguments.arguments, name)
        q = hold("cx.rt.rel()", [:rel, to])
        q = hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(to)}\".\"#{Words.under(c)}_id\" = ?")}, [#{bind(V.new("#{rec(me)}.c_id", [:opt, :int]))}])", [:rel, to])
        l = m.arguments.arguments[1]
        return l.is_a?(Prism::LambdaNode) ? (was, @relation = @relation, q; r = body(l.body); @relation = was; r) : q
      end
      case name
      when "persisted?" then V.new("#{rec(me)}.saved", :bool)
      when "new_record?" then V.new("!#{rec(me)}.saved", :bool)
      when "save", "save!" then save(me, name == "save!")
      when "valid?" then hold("#{model_fn(c, :valid)}(mut cx, #{me.code})?", :bool)
      when "update", "update!" then assign(me, args[0]); save(me, name == "update!")
      when "destroy", "destroy!" then emit "let _ = #{model_fn(c, :destroy)}(mut cx, #{me.code})?"; me
      when "errors" then V.new(me.code, [:errors, c])
      when "to_param" then V.new(nil, :str, nil, [need(V.new("#{rec(me)}.c_id", [:opt, :int]), :to_param)])
      end
    end
    def save(me, must)
      ok = hold("#{model_fn(me.type[1], :save)}(mut cx, #{me.code})?", :bool)
      return ok unless must
      emit "if !#{ok.code} { fail cx.rt.raise(.RecordInvalid, \"Validation failed\") }"
      me
    end
    def assign(me, node)
      c = me.type[1]
      v = expr(node)
      case v.type
      when :options
        v.lit.each do |k, x|
          x = settle(x)
          if x.type.is_a?(Array) && x.type[0] == :obj then k = "#{k}_id"; x = V.new("#{rec(x)}.c_id", [:opt, :int]) end
          col = cols(c).find { _1.name == k.to_s } or nope("unknown attribute '#{k}' for #{c}", node)
          emit "#{model_fn(c, :set, col.name)}(mut cx, #{me.code}, #{coerce(x, [:opt, col.type], node).code})"
        end
      when Array
        nope("these attributes", node) unless v.type[0] == :attrs
        v.type[1].each do |k|
          cols(c).any? { _1.name == k } or nope("unknown attribute '#{k}' for #{c}", node)
          p = tmp
          emit "let #{p} = cx.rt.param(#{v.code}, #{text(k)})"
          emit "if #{p} != 0 { #{model_fn(c, :put, k)}(mut cx, #{me.code}, #{p}) }"
        end
      else nope("these attributes", node) end
    end

    def errors_call(me, n, args, _used)
      o = owner(me)
      case n.name
      when :any?, :present? then V.new("(cx.rt.failures(#{o}) > 0)", :bool)
      when :empty?, :none? then V.new("(cx.rt.failures(#{o}) == 0)", :bool)
      when :count, :size then V.new("cx.rt.failures(#{o})", :int)
      when :each, :full_messages
        i = tmp
        inner, = lines {
          x = V.new("cx.rt.failed[#{i}]", :error)
          @fn.depth += 1
          scope({ n.block.parameters.parameters.requireds[0].name => x }) { body(n.block.body) }
          @fn.depth -= 1
        } if n.name == :each
        return nil unless inner
        emit "for #{i} in 0..cx.rt.failed.len() {"
        emit "if cx.rt.failed[#{i}].owner != #{o} { continue }"
        @fn.lines.concat(inner)
        emit "}"
        me
      end
    end
    def error_call(me, n, _args, _used)
      case n.name
      when :message then V.new("#{me.code}.msg", :str)
      when :attribute then V.new("#{me.code}.attr", :sym)
      when :full_message
        at = tmp
        emit "let #{at} = cx.rt.begin()"
        emit "human(mut cx, #{me.code}.attr)"
        emit "cx.rt.text.push_str(\" \")"
        emit "cx.rt.add(#{me.code}.msg)"
        hold("cx.rt.done(#{at})", :str)
      end
    end
  end
end
