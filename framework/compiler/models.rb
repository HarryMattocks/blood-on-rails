module Bor
  # Active Record: columns, relations, saving and validations, written out for each model from db/schema.rb.
  class Compiler
    def setup = @ivars = {}

    def pg? = @app.adapter == :pg
    def is = pg? ? "IS NOT DISTINCT FROM" : "IS"
    def is_not = pg? ? "IS DISTINCT FROM" : "IS NOT"
    def pool(c) = "cx.r_#{c.gsub("::", "_").underscore}"
    def flat(c) = c.gsub("::", "_")
    def rec(v) = "#{pool(v.type[1])}[#{v.code}.to_u64()]"
    SIMPLE = %i[int bool str float time]
    def cols(c) = @app.columns(c).each { |k| nope("a #{k.type} column (#{@app.table(c)}.#{k.name})") unless SIMPLE.include?(k.type) }
    def col_type(c, k) = @app.enum(c, k.name) ? [:enum, c, k.name] : k.type
    def tag(c) = (@tags ||= {})[c] ||= @tags.size + 1
    def owner(v) = "(#{tag(v.type[1])}u64 << 32 | #{v.code}.to_u64())"
    BINDS = { int: "rt.int_bind(%s)", bool: "rt.bool_bind(%s)", str: "rt.str_bind(%s)", float: "rt.float_bind(%s)", time: "cx.rt.time_bind(%s)" }

    # Functions every model needs, written the first time each is used.
    def model_fn(c, what, *more)
      name = "#{what}_#{flat(c)}#{"_#{more.join("_")}" if more.any?}"
      (@models_used ||= {})[c] = true
      return name if @fns.key?([:model, name])
      @fns[[:model, name]] = []
      begin
        @fns[[:model, name]] = send(:"write_#{what}", c, name, *more)
      rescue StandardError
        # One that could not be written is not there: those who asked for it are refused, not left calling nothing.
        @fns.delete([:model, name])
        raise
      end
      name
    end
    def sig(name, args, ret) = "fn #{name}(mut cx: Cx#{args}) -> #{ret} needs { #{NEEDS} } fails { rt.Raise } {"

    def struct(c)
      ["@derive(Copy) pub struct R_#{flat(c)} { saved: bool = false, mask: rt.Bits = rt.Bits {}, ord: u32 = 0, ofix: u8 = 0, #{belongs(c).map { |r| "a_#{r.name}: Option<u32> = .None, " }.join}#{cols(c).map { |k| "c_#{k.name}: Option<#{blood(k.type)}> = .None" }.join(", ")}#{remembered(c).map { |k, t| ", i_#{k}: #{blood(opt(t))} = #{zero(opt(t))}" }.join} }"]
    end
    def select(c) = "SELECT #{cols(c).map { |k| "\"#{@app.table(c)}\".\"#{k.name}\"" }.join(", ")} FROM \"#{@app.table(c)}\""

    def write_load(c, name)
      get = cols(c).each_with_index.map { |k, i| "c_#{k.name}: cx.rt.col_#{k.type}(st, #{i})" }
      [sig(name, ", st: u64", "u32"), "let r = R_#{flat(c)} { saved: true, #{get.join(", ")} }", "#{pool(c)}.push(r)", "(#{pool(c)}.len() - 1).to_u32()", "}"]
    end
    # The rows of a relation, read once however often it is asked.
    def write_rows(c, name)
      list = arrays([:obj, c])
      [sig(name, ", q: u32", "u32"), "if cx.rt.rels[q.to_u64()].rows is .Some(a) { return a }", "let st = cx.rt.rel_open(q, #{text(select(c))})?", "let a = #{list}_new([])",
       "while cx.rt.step(st)? { let r = #{model_fn(c, :load)}(mut cx, st)?", "#{list}[a.to_u64()].push(r) }", *preloads(c, list), "cx.rt.rels[q.to_u64()].rows = .Some(a)", "a", "}"]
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
      given = enum_defaults(c)
      defaults = cols(c).filter_map { |k|
        next "c_#{k.name}: .Some(#{given[k.name]})" if given[k.name]
        next if k.default.nil?
        v = case k.type when :str then text(k.default) when :json then text(JSON.generate(k.default)) when :bool, :int, :float then k.default.to_s else next end
        "c_#{k.name}: .Some(#{v})"
      }
      ["fn #{name}(mut cx: Cx) -> u32 {", "#{pool(c)}.push(R_#{flat(c)} { #{defaults.join(", ")} })", "(#{pool(c)}.len() - 1).to_u32()", "}"]
    end
    # One column from what a form sent.
    def write_put(c, name, col)
      learn([:put, c, col], :bool)
      k = cols(c).find { _1.name == col }
      cast = case k.type
             when :str then ".Some(cx.rt.params[p.to_u64()].val)"
             when :int then @app.enum(c, col) ? "enum_#{flat(c)}_#{col}(mut cx, cx.rt.params[p.to_u64()].val)" : "cx.rt.cast_int(cx.rt.params[p.to_u64()].val)"
             else "cx.rt.cast_#{k.type}(cx.rt.params[p.to_u64()].val)" end
      ["fn #{name}(mut cx: Cx, me: u32, p: u32) #{"needs { #{NEEDS} } fails { rt.Raise } " if set_fails(c, k) == "?"}{", "let kind = cx.rt.params[p.to_u64()].kind", "if kind != rt.TEXT && kind != rt.NULL { return }",
       "if kind == rt.TEXT { let raw = cx.rt.params[p.to_u64()].val", "cx.rt.typed.push((#{owner(V.new("me", [:obj, c]))}, #{text(col)}, raw)) }",
       "let v: Option<#{blood(k.type)}> = if kind == rt.NULL { .None } else { #{cast} }", "#{model_fn(c, :set, col)}(mut cx, me, v)#{set_fails(c, k)}", "}"]
    end
    # Remembers which columns changed, as an UPDATE names only those.
    def write_set(c, name, col)
      i = cols(c).index { _1.name == col }
      k = cols(c)[i]
      at = "#{pool(c)}[me.to_u64()]"
      eq = k.type == :str ? "cx.rt.same(a, b)" : "a == b"
      tidy = @app.macros(c, :normalizes).find { |m| m.arguments.arguments.grep(Prism::SymbolNode).any? { _1.unescaped == col } }
      change = tidy ? normalized(c, name, tidy, k) : nil
      ["fn #{name}(mut cx: Cx, me: u32, #{change ? "v0" : "v"}: Option<#{blood(k.type)}>) #{"needs { #{NEEDS} } fails { rt.Raise } " if change}{", *change, "let old = #{at}.c_#{col}", "let same = match (old, v) { (.Some(a), .Some(b)) => #{eq}, (.None, .None) => true, _ => false }",
       "if same { return }", "#{at}.c_#{col} = v", "#{at}.mask = #{at}.mask.with(#{i})", "}"]
    end
    def belongs(c) = @app.model(c).reflect_on_all_associations(:belongs_to).reject(&:polymorphic?)
    # `normalizes :email, with: ->(e) { ... }`: its own small function.
    def normalized(c, name, macro, k)
      l = option(macro.arguments.arguments, :with)
      nope("normalizes without a plain block", macro) unless l.is_a?(Prism::LambdaNode)
      x = l.parameters.parameters.requireds[0].name
      f = "tidy_#{name}"
      function([:tidy, name], f, args: { x => k.type }, file: @app.macro_file(macro), mod: @app.model(c), kind: :model) { body(l.body) }
      r = ret([:tidy, name])
      ["let v: Option<#{blood(k.type)}> = .None", "if v0 is .Some(x) { let y = #{f}(mut cx, x)?", (opt?(r) ? "v = y }" : "v = .Some(y) }")]
    end
    def enum_defaults(c)
      @app.macros(c, :enum).to_h { |m|
        as = m.arguments.arguments
        d = option(as, :default)
        v = d && @app.enum(c, as[0].unescaped)[d.unescaped]
        [as[0].unescaped, v]
      }.compact
    end
    # Records named in `includes` come in one query, not one each.
    def preloads(c, list)
      belongs(c).flat_map do |r|
        to = r.klass.name
        next [] unless @app.tables.key?(r.klass.table_name) && (@types[[:preload, c, r.name]])
        key = "c_#{r.foreign_key}"
        ["if cx.rt.preloads(q, #{text(r.name.to_s)}) {", "let ids: Vec<i64> = []", "for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i]",
         "if #{pool(c)}[x.to_u64()].#{key} is .Some(id) { if !ids.contains(id) { ids.push(id) } } }", "let from = #{pool(to)}.len()",
         "let at = cx.rt.begin()", "cx.rt.add(#{text("#{select(to)} WHERE \"id\" IN (")})", "for i in 0..ids.len() { if i > 0 { cx.rt.text.push_str(\", \") }", "cx.rt.text.push_i64(ids[i]) }", "cx.rt.text.push_str(\")\")",
         "if ids.len() > 0 {", "let sql = cx.rt.done(at)", "let st = cx.rt.sql_once(sql)?", "while cx.rt.step(st)? { let _ = #{model_fn(to, :load)}(mut cx, st)? }", "rt.Sqlite.finish(st)", "}",
         "for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i]", "for k in from..#{pool(to)}.len() { if #{pool(to)}[k].c_id == #{pool(c)}[x.to_u64()].#{key} { #{pool(c)}[x.to_u64()].a_#{r.name} = .Some(k.to_u32()) } } }", "}"]
      end
    end

    # The callbacks the app added; what Rails adds for itself is done by the code here.
    OWN = /\A(before_save_collection_association|after_save_collection_association|autosave_associated_records_for_|validate_associated_records_for_|_ensure_no_duplicate_errors|normalize_changed_in_place_attributes|has_secure_|cant_modify_encrypted_attributes)/
    def model_callbacks(c, chain, kind, me)
      @app.model(c).send(:"_#{chain}_callbacks").select { _1.kind == kind }.each do |k|
        f = k.filter
        next if f.is_a?(Symbol) && OWN.match?(f.to_s)
        unless f.is_a?(Symbol) && (d = @app.find_def(c, f))
          next if f.is_a?(Proc) && @app.framework?(f.source_location[0]) # dependent: and the like
          raise Unsupported.new("a #{kind}_#{chain} callback (#{f.is_a?(Symbol) ? f : "a block"})", c)
        end
        raise Unsupported.new("a callback with if: or unless:", "#{d.file}:#{d.node.location.start_line}") if [:@if, :@unless].any? { |i| k.instance_variable_get(i).any? }
        call_def(d, me, [], d.node, kind: :model, mod: @app.model(c), cls: nil)
      end
    end
    # Code written with the compiler's own statements, inside a hand-written function.
    def inside(c, name)
      outer, @fn, held, @pending = @fn, Fn.new([:inside, name], file: @app.rel(Object.const_source_location(c)[0]), me: V.new("me", [:obj, c]), kind: :model, mod: @app.model(c)), @pending, nil
      yield V.new("me", [:obj, c])
      flush
      @fn.lines
    ensure
      @fn, @pending = outer, held
    end

    def write_valid(c, name)
      me = V.new("me", [:obj, c])
      out = [sig(name, ", me: u32", "bool"), "cx.rt.forgive(#{owner(me)})"]
      out.concat(inside(c, name) { |x| model_callbacks(c, :validation, :before, x) })
      @app.model(c).validators.each do |v|
        o = v.options.except(:message, :if, :unless, :on)
        kind = v.class.name.demodulize
        raise Unsupported.new("validates with if:, unless: or on:", c) if (v.options.key?(:if) && v.options[:message] != :required) || v.options.key?(:unless) || v.options.key?(:on)
        v.attributes.each do |a|
          a = a.to_s
          say = ->(msg) { "cx.rt.fail_on(#{owner(me)}, #{text(a)}, #{text(v.options[:message].is_a?(String) ? v.options[:message] : msg)})" }
          if (r = @app.reflection(c, a))
            raise Unsupported.new("validates #{kind} of an association", c) unless kind == "PresenceValidator" && r.macro == :belongs_to && !r.polymorphic?
            out << "if #{pool(c)}[me.to_u64()].c_#{r.foreign_key} is .Some(id) { let st = cx.rt.sql(#{text("SELECT 1 FROM \"#{r.klass.table_name}\" WHERE \"id\" = ?")})?"
            out << "rt.Sqlite.bind_int(st, 1, id)" << "let there = cx.rt.step(st)?" << "rt.Sqlite.reset(st)" << "if !there { #{say["must exist"]} } } else { #{say["must exist"]} }"
            next
          end
          k = cols(c).find { _1.name == a } or raise Unsupported.new("validates :#{a}, which is not a column", c)
          at = "#{pool(c)}[me.to_u64()].c_#{a}"
          case kind
          when "PresenceValidator" then out << "if #{blank(V.new(at, [:opt, k.type]))} { #{say["can't be blank"]} }"
          when "LengthValidator"
            out << "let n_#{a}: i64 = match #{at} { .Some(s) => cx.rt.chars(s), .None => 0 }"
            o.each do |rule, x|
              many = x == 1 ? "character" : "characters"
              case rule
              when :minimum then out << "if n_#{a} < #{x} { #{say["is too short (minimum is #{x} #{many})"]} }"
              when :maximum then out << "if n_#{a} > #{x} { #{say["is too long (maximum is #{x} #{many})"]} }"
              when :is then out << "if n_#{a} != #{x} { #{say["is the wrong length (should be #{x} #{many})"]} }"
              else raise Unsupported.new("length: #{rule}", c) end
            end
          when "InclusionValidator"
            list = o[:in] || o[:within]
            raise Unsupported.new("validates inclusion in something computed", c) unless list.respond_to?(:map)
            test = list.map { |x| x.nil? ? "#{at} is .None" : k.type == :str ? "(match #{at} { .Some(s) => cx.rt.same(s, #{text(x)}), .None => false })" : "#{at} == .Some(#{x})" }.join(" || ")
            out << "if !(#{test}) { #{say["is not included in the list"]} }"
          when "UniquenessValidator"
            raise Unsupported.new("uniqueness with options", c) unless o.except(:case_sensitive).empty?
            out << "{ let st = cx.rt.sql(#{text("SELECT 1 FROM \"#{@app.table(c)}\" WHERE \"#{a}\" #{is} ? AND \"id\" #{is_not} ? LIMIT 1")})?" << "let b1 = #{BINDS[k.type] % at}" << "cx.rt.bind(st, 1, b1)" <<
              "cx.rt.bind(st, 2, rt.int_bind(#{pool(c)}[me.to_u64()].c_id))" << "let there = cx.rt.step(st)?" << "rt.Sqlite.reset(st)" << "if there { #{say["has already been taken"]} } }"
          else raise Unsupported.new("validates with #{kind}", c) end
        end
      end
      unless (more = @app.model(c)._validate_callbacks.map(&:filter).reject { _1.is_a?(ActiveModel::Validator) || (_1.is_a?(Symbol) && OWN.match?(_1.to_s)) }).empty?
        raise Unsupported.new("validate #{more[0].inspect[0, 40]}", c)
      end
      out << "cx.rt.failures(#{owner(me)}) == 0" << "}"
    end
    def option(args, name) = args.grep(Prism::KeywordHashNode).flat_map(&:elements).find { _1.key.unescaped == name.to_s }&.value

    # false when a validation failed, as `save` answers.
    def write_save(c, name)
      at = "#{pool(c)}[me.to_u64()]"
      own = cols(c).reject { _1.name == "id" }
      t = @app.table(c)
      idx = ->(n) { cols(c).index { |k| k.name == n } }
      stamp = ->(n) { cols(c).any? { _1.name == n } }
      out = [sig(name, ", me: u32", "bool"), "if !#{model_fn(c, :valid)}(mut cx, me)? { return false }", "cx.rt.writes()?"]
      out.concat(inside(c, name) { |x| model_callbacks(c, :save, :before, x) })
      %i[create update].each { |k| raise Unsupported.new("a before_#{k} callback", c) if @app.model(c).send(:"_#{k}_callbacks").any? { |x| !(x.filter.is_a?(Symbol) && OWN.match?(x.filter.to_s)) } }
      raise Unsupported.new("an after_commit callback", c) if @app.model(c)._commit_callbacks.any? { !_1.filter.is_a?(Symbol) || !OWN.match?(_1.filter.to_s) }
      out << "if #{at}.saved {" << "if #{at}.mask.any() {"
      out << "#{model_fn(c, :set, "updated_at")}(mut cx, me, .Some(cx.rt.now))" if stamp["updated_at"]
      out << "let mask = #{at}.mask" << "let at = cx.rt.begin()" << "cx.rt.add(#{text("UPDATE \"#{t}\" SET ")})" << "let sep = false"
      own.each { |k| out << "if mask.has(#{idx[k.name]}) { if sep { cx.rt.text.push_str(\", \") }" << "sep = true" << "cx.rt.text.push_str(#{q("\"#{k.name}\" = ?")}) }" }
      out << "cx.rt.add(#{text(" WHERE \"#{t}\".\"id\" = ?")})" << "let st = cx.rt.sql(cx.rt.done(at))?" << "let i: i32 = 1"
      own.each { |k| out << "if mask.has(#{idx[k.name]}) { let b = #{BINDS[k.type] % "#{at}.c_#{k.name}"}" << "cx.rt.bind(st, i, b)" << "i += 1 }" }
      out << "cx.rt.bind(st, i, rt.int_bind(#{at}.c_id))" << "cx.rt.run(st)? }" << "} else {"
      %w[created_at updated_at].select(&stamp).each { |n| out << "if #{at}.c_#{n} is .None { #{at}.c_#{n} = .Some(cx.rt.now) }" }
      out << "let st = cx.rt.sql(#{text("INSERT INTO \"#{t}\" (#{own.map { "\"#{_1.name}\"" }.join(", ")}) VALUES (#{own.map { "?" }.join(", ")}) RETURNING \"id\"")})?"
      own.each_with_index { |k, i| out << "{ let b = #{BINDS[k.type] % "#{at}.c_#{k.name}"}" << "cx.rt.bind(st, #{i + 1}, b) }" }
      out << "let _ = cx.rt.step(st)?" << "#{at}.c_id = .Some(rt.Sqlite.col_int(st, 0))" << "rt.Sqlite.reset(st)" << "#{at}.saved = true" << "}" << "#{at}.mask = rt.Bits {}"
      out.concat(inside(c, name) { |x| model_callbacks(c, :save, :after, x) })
      out << "true" << "}"
    end
    def write_destroy(c, name)
      out = [sig(name, ", me: u32", "bool"), "cx.rt.writes()?"]
      deps = @app.model(c).reflect_on_all_associations.select { _1.options[:dependent] && _1.macro != :belongs_to }
      out << "let outer = cx.rt.begin_tx()?" if deps.any?
      deps.each do |r|
        raise Unsupported.new("dependent: :#{r.options[:dependent]}", c) unless r.options[:dependent] == :destroy && r.macro == :has_many && !r.through_reflection? && !r.type
        to = r.klass.name
        cols(to) # refuses what it cannot load
        out << "{ let q = cx.rt.rel()" << "q = cx.rt.rel_where(q, #{text("\"#{r.klass.table_name}\".\"#{r.foreign_key}\" = ?")}, [rt.int_bind(#{pool(c)}[me.to_u64()].c_id)])" << "let a = #{model_fn(to, :rows)}(mut cx, q)?" <<
          "for i in 0..#{arrays([:obj, to])}[a.to_u64()].len() { let _ = #{model_fn(to, :destroy)}(mut cx, #{arrays([:obj, to])}[a.to_u64()][i])? } }"
      end
      raise Unsupported.new("a callback around destroy", c) if @app.model(c)._destroy_callbacks.any? { |k| !(k.filter.is_a?(Proc) && @app.framework?(k.filter.source_location[0])) && !(k.filter.is_a?(Symbol) && OWN.match?(k.filter.to_s)) }
      out << "let st = cx.rt.sql(#{text("DELETE FROM \"#{@app.table(c)}\" WHERE \"#{@app.table(c)}\".\"id\" = ?")})?" << "cx.rt.bind(st, 1, rt.int_bind(#{pool(c)}[me.to_u64()].c_id))" << "cx.rt.run(st)?" << "#{pool(c)}[me.to_u64()].saved = false"
      out << "cx.rt.end_tx(outer)?" if deps.any?
      out << "true" << "}"
    end

    # ---------- calls ----------

    # Something asked of a class: a model, Current, Time, or a module of the app's own.
    def class_call(me, n, args, used)
      k = me.type[1]
      if @app.model?(k)
        name = k.name
        case n.name
        when :new, :create, :create!
          r = hold("#{model_fn(name, :blank)}(mut cx)", [:obj, name])
          assign(r, args[0]) if args[0]
          return n.name == :new ? r : save(r, n.name == :create!)
        when :all then return hold("cx.rt.rel()", [:rel, name])
        when :name, :model_name then return from_ruby(name)
        end
        return rel_call(hold("cx.rt.rel()", [:rel, name]), n, args, used)
      end
      if k < ActiveSupport::CurrentAttributes
        a = n.name.to_s.chomp("=").to_sym
        if k.method_defined?(a) && (d = @app.find_def(k, n.name))
          # Current.entitlements_for(user, at: now): what is given by name is given by name.
          vals, named = arguments(args)
          return call_def(d, nil, vals, n, kind: :current, mod: k, cls: App.name_of(k), named:)
        end
        return current_set(k, a, expr(args[0]), n) if n.name.end_with?("=")
        return current_get(k, a, n)
      end
      if k == I18n then return i18n_call(n, args) end
      case [App.name_of(k), n.name]
      when ["Time", :current], ["Time", :now] then return V.new("cx.rt.now", :time)
      when ["Date", :current], ["Date", :today] then return V.new("rt.floor_div(cx.rt.now, 86_400_000_000)", :date)
      end
      if (d = @app.find_def(k, n.name, singleton: true))
        vals, named = arguments(args)
        return call_def(d, nil, vals, n, kind: :module, mod: k, named:)
      end
    end
    # Current.session lives for the request, as an instance variable of its class would.
    def current_get(k, a, n)
      if (m = @app.macros(App.name_of(k), :delegate).find { |x| x.arguments.arguments.grep(Prism::SymbolNode).any? { _1.unescaped == a.to_s } })
        to = option(m.arguments.arguments, :to).unescaped
        inner = current_get(k, to.to_sym, n)
        return NIL if inner.type == :nil
        call = Prism.parse("x&.#{a}").value.statements.body[0]
        was, @fn.vars[:__to] = @fn.vars[:__to], inner
        r = safe_on(inner, call)
        @fn.vars[:__to] = was
        return r
      end
      key = [:ivar, k.name, a]
      t = @types[key] or return NIL
      @ivars[[k.name, a]] = t
      V.new("cx.iv_#{flat(k.name)}_#{a}", opt(t))
    end
    def current_set(k, a, v, n)
      v = settle(v)
      key = [:ivar, k.name, a]
      learn(key, bare(v.type)) unless v.type == :nil
      t = @types[key] or return NIL
      @ivars[[k.name, a]] = t
      emit "cx.iv_#{flat(k.name)}_#{a} = #{coerce(v, opt(t), n).code}"
      v
    end
    def safe_on(me, call)
      t = tmp
      code, v = lines { settle(typed_call(V.new(t, bare(me.type)), call, [], true) || nope("`#{call.name}` on #{show(me.type)}")) }
      r = opt(v.type)
      out = tmp
      emit "let #{out}: #{blood(r)} = .None"
      emit "if #{me.code} is .Some(#{t}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, r).code}"
      emit "}"
      V.new(out, r)
    end
    # Current.session ||= find_session
    def on_call_or_write_node(n)
      me = expr(n.receiver)
      now = settle(typed_call(me, Prism.parse("x.#{n.read_name}").value.statements.body[0], [], true) || nope("`#{n.read_name}`", n))
      @fn.depth += 1
      code, = lines {
        v = settle(expr(n.value))
        # Ruby calls the writer: the app's own where it has one (def session=(value); super(value); ...; end).
        if me.type[0] == :class && (d = @app.find_def(me.type[1], :"#{n.read_name}="))
          call_def(d, nil, [v], n, kind: :current, mod: me.type[1], cls: App.name_of(me.type[1]))
        elsif me.type[0] == :class then current_set(me.type[1], n.read_name, v, n)
        else
          k = cols(me.type[1]).find { _1.name == n.read_name.to_s } or nope("`#{n.slice}`", n)
          emit "#{model_fn(me.type[1], :set, k.name)}(mut cx, #{me.code}, #{coerce(v, [:opt, col_type(me.type[1], k)], n).code})#{set_fails(me.type[1], k)}"
        end
      }
      @fn.depth -= 1
      emit "if !(#{truth(now)}) {"
      @fn.lines.concat(code)
      emit "}"
      settle(typed_call(me, Prism.parse("x.#{n.read_name}").value.statements.body[0], [], true))
    end
    def set_fails(c, k) = @app.macros(c, :normalizes).any? { |m| m.arguments.arguments.grep(Prism::SymbolNode).any? { _1.unescaped == k.name } } ? "?" : ""
    # A value for a column: an enum takes its word, a number column the number in a text.
    def for_column(c, k, v, node)
      t = col_type(c, k)
      if t.is_a?(Array)
        return v if bare(v.type) == t || v.type == :nil
        i = @app.enum(c, k.name)[v.lit.to_s] if v.lit
        nope("#{k.name} from #{show(v.type)}", node) unless i
        # (an enum whose words are kept as texts, not as numbers, is not written here)
        nope("#{c}##{k.name}, whose words the table keeps as texts", node) unless i.is_a?(Integer)
        return V.new(i.to_s, t)
      end
      return V.new("(#{v.type == :str ? "cx.rt.cast_#{k.type}(#{v.code})" : "cx.rt.cast_#{k.type}_opt(#{v.code})"})", [:opt, k.type]) if bare(v.type) == :str && %i[int bool float time].include?(k.type)
      v
    end
    def as_id(v)
      case v.type
      when [:opt, :str] then "cx.rt.cast_int_opt(#{v.code})"
      when :int then "Option.Some(#{v.code})"
      when :str then "cx.rt.cast_int(#{v.code})"
      when [:opt, :int] then v.code
      else nope "find(#{show(v.type)})" end
    end

    def rel_call(me, n, args, used)
      c = me.type[1]
      case n.name
      when :all then me
      when :includes, :preload
        args.each { |a| s = expr(a).lit or nope("this includes", n); r = @app.reflection(c, s.to_s) or nope("includes(:#{s})", n); nope("includes of a #{r.macro}", n) unless r.macro == :belongs_to && !r.polymorphic?
          learn([:preload, c, s.to_sym], :bool); me = hold("cx.rt.rel_preload(#{me.code}, #{text(s.to_s)})", me.type) }
        me
      when :find
        return nil unless args.size == 1
        r = hold("#{model_fn(c, :first, "any")}(mut cx, cx.rt.rel_where(#{me.code}, #{text("\"#{@app.table(c)}\".\"id\" = ?")}, [rt.int_bind(#{as_id(settle(expr(args[0])))})]))?", [:opt, [:obj, c]])
        t = tmp
        emit "let .Some(#{t}) = #{r.code} else { fail cx.rt.raise(.NotFound, #{q("Couldn't find #{c}")}) }"
        V.new(t, [:obj, c])
      when :new, :build, :create, :create!
        f = @fk&.dig(me.code)
        r = hold("#{model_fn(c, :blank)}(mut cx)", [:obj, c])
        nope("#{n.name} on a query that is not an association", n) unless f
        emit "#{model_fn(c, :set, f[0])}(mut cx, #{r.code}, #{f[1]})"
        assign(r, args[0]) if args[0]
        %i[new build].include?(n.name) ? r : save(r, n.name == :create!)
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
      else
        if (vals = @app.enum_word(c, n.name)&.then { |e, i| [e, { n.name.to_s => i }] })
          return hold("cx.rt.rel_where(#{me.code}, #{text("\"#{@app.table(c)}\".\"#{vals[0]}\" = #{vals[1][n.name.to_s]}")}, [])", me.type)
        end
        scope_call(me, n, args)
      end
    end
    def bind(v)
      b = bare(v.type)
      b = :int if b.is_a?(Array) && b[0] == :enum
      nope "a #{show(b)} in a query" unless BINDS[b = b == :safe || b == :sym ? :str : b]
      BINDS[b] % (opt?(v.type) ? v.code : "Option.Some(#{v.code})")
    end
    def where(me, opts, n)
      opts.reduce(me) do |q, (k, v)|
        c = me.type[1]
        v = settle(v)
        if v.type.is_a?(Array) && v.type[0] == :obj then k = "#{k}_id"; v = V.new("#{rec(v)}.c_id", [:opt, :int]) end
        col = cols(c).find { _1.name == k.to_s } or nope("#{c} has no column #{k}", n)
        v = for_column(c, col, v, n)
        if v.type == :str && set_fails(c, col) == "?" then v = hold("tidy_#{model_fn(c, :set, col.name)}(mut cx, #{v.code})?", :str) end
        next hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(c)}\".\"#{k}\" IS NULL")}, [])", me.type) if v.type == :nil
        hold("cx.rt.rel_where(#{q.code}, #{text("\"#{@app.table(c)}\".\"#{k}\" #{opt?(v.type) ? is : "="} ?")}, [#{bind(v)}])", me.type)
      end
    end
    # A scope's block, or a class method of the model, run on this query.
    def scope_call(me, n, args)
      c = me.type[1]
      vals, named = arguments(args)
      if (m = @app.macros(c, :scope).find { _1.arguments.arguments[0].unescaped == n.name.to_s })
        l = m.arguments.arguments[1]
        nope("this scope", n) unless l.is_a?(Prism::LambdaNode)
        file = @app.macro_file(m)
        return call_def(Def.new(LambdaDef.new(n.name, l), file, c), me, vals, n, kind: :relation, mod: @app.model(c), named:)
      end
      d = @app.find_def(c, n.name, singleton: true) or return nil
      call_def(d, me, vals, n, kind: :relation, mod: @app.model(c), named:)
    end
    LambdaDef = Struct.new(:name, :lambda) do
      def parameters = lambda.parameters&.parameters
      def body = lambda.body
      def location = lambda.location
    end

    def obj_call(me, n, args, _used)
      c = me.type[1]
      name = n.name.to_s
      me = hold(me.code, me.type) unless me.code.match?(/\A\w+\z/)
      if (k = cols(c).find { _1.name == name }) && args.empty? then return V.new("#{rec(me)}.c_#{name}", [:opt, col_type(c, k)]) end
      if name.end_with?("=") && (k = cols(c).find { _1.name == name.chomp("=") })
        v = settle(expr(args[0]))
        emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{coerce(for_column(c, k, v, n), [:opt, col_type(c, k)], n).code})#{set_fails(c, k)}"
        return v
      end
      if (d = @app.find_def(c, n.name))
        vals, named = arguments(args)
        return call_def(d, me, vals, n, kind: :model, mod: @app.model(c), named:)
      end
      if name.end_with?("?") && args.empty?
        q = name.chomp("?")
        if (e = @app.enum_word(c, q)) then return V.new("(#{rec(me)}.c_#{e[0]} == .Some(#{e[1]}))", :bool) end
        if (k = cols(c).find { _1.name == q })
          at = V.new("#{rec(me)}.c_#{q}", [:opt, k.type])
          return V.new({ bool: truth(at), int: "((#{at.code} ?? 0) != 0)" }[k.type] || "!(#{blank(at)})", :bool)
        end
      end
      if (r = @app.reflection(c, name)) && args.empty?
        nope("the association #{name}", n) if r.polymorphic? || r.through_reflection? || r.type || r.options[:primary_key]
        to = r.klass.name
        if r.macro == :belongs_to
          f = "get_#{flat(c)}_#{name}"
          unless @fns.key?([:model, f])
            @fns[[:model, f]] = []
            @fns[[:model, f]] = [sig(f, ", me: u32", "Option<u32>"), "if #{pool(c)}[me.to_u64()].a_#{name} is .Some(x) { return .Some(x) }", "if #{pool(c)}[me.to_u64()].c_#{r.foreign_key} is .None { return .None }", "let q = cx.rt.rel()",
              "q = cx.rt.rel_where(q, #{text("\"#{r.klass.table_name}\".\"id\" = ?")}, [rt.int_bind(#{pool(c)}[me.to_u64()].c_#{r.foreign_key})])", "let x = #{model_fn(to, :first, "any")}(mut cx, q)?", "#{pool(c)}[me.to_u64()].a_#{name} = x", "x", "}"]
          end
          return hold("#{f}(mut cx, #{me.code})?", [:opt, [:obj, to]])
        end
        nope("a #{r.macro}", n) unless r.macro == :has_many && r.scope.nil?
        id = "#{rec(me)}.c_id"
        q = hold("cx.rt.rel()", [:rel, to])
        q = hold("cx.rt.rel_where(#{q.code}, #{text("\"#{r.klass.table_name}\".\"#{r.foreign_key}\" = ?")}, [rt.int_bind(#{id})])", [:rel, to])
        (@fk ||= {})[q.code] = [r.foreign_key.to_s, id]
        return q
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
          col = cols(c).find { _1.name == k.to_s } or nope("the attribute '#{k}' of #{c}", node)
          emit "#{model_fn(c, :set, col.name)}(mut cx, #{me.code}, #{coerce(for_column(c, col, x, node), [:opt, col_type(c, col)], node).code})#{set_fails(c, col)}"
        end
      when Array
        nope("these attributes", node) unless v.type[0] == :attrs
        v.type[1].each do |k|
          cols(c).any? { _1.name == k } or nope("unknown attribute '#{k}' for #{c}", node)
          p = tmp
          emit "let #{p} = cx.rt.param(#{v.code}, #{text(k)})"
          emit "if #{p} != 0 { #{model_fn(c, :put, k)}(mut cx, #{me.code}, #{p})#{set_fails(c, cols(c).find { _1.name == k })} }"
        end
      else nope("these attributes", node) end
    end

    def errors_call(me, n, args, _used)
      o = owner(me)
      case n.name
      when :any?, :present? then V.new("(cx.rt.failures(#{o}) > 0)", :bool)
      when :empty?, :none? then V.new("(cx.rt.failures(#{o}) == 0)", :bool)
      when :count, :size then V.new("cx.rt.failures(#{o})", :int)
      when :full_messages
        list = hold("#{arrays(:str)}_new([])", [:arr, :str])
        i = tmp
        emit "for #{i} in 0..cx.rt.failed.len() {"
        emit "if cx.rt.failed[#{i}].owner != #{o} { continue }"
        m = error_call(V.new("cx.rt.failed[#{i}]", :error), Prism.parse("x.full_message").value.statements.body[0], [], true)
        emit "#{slot(arrays(:str), list)}.push(#{m.code})"
        emit "}"
        list
      when :map, :collect
        # What the block gives for each of the record's errors, in order.
        return nil unless (n.block.is_a?(Prism::BlockNode) || n.block.is_a?(Prism::BlockArgumentNode)) && args.empty?
        i, x = tmp, tmp
        inner, got = lines { @fn.depth += 1; v = settle(call_block(blk_of(n.block), [V.new(x, :error)])); @fn.depth -= 1; v }
        list = new_list(got.type)
        emit "for #{i} in 0..cx.rt.failed.len() {"
        emit "if cx.rt.failed[#{i}].owner != #{o} { continue }"
        emit "let #{x} = cx.rt.failed[#{i}]"
        @fn.lines.concat(inner)
        emit "#{slot(arrays(got.type), list)}.push(#{got.code})"
        emit "}"
        list
      when :each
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
      when :type then hold("cx.rt.failure_type(#{me.code})?", :sym)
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
