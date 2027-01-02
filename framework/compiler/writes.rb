require "bigdecimal"

module Bor
  # The writing side of Active Record: making, changing and removing records as Rails does it, with its callbacks and
  # validations in Rails' own order. Stands in front of models.rb and relations.rb. What is not done here exactly as
  # Rails does it is refused, and the request is Rails' to answer.
  module Writes
    NIL = V.new(".None", :nil).freeze
    # `throw :abort` in a callback: a jump no landing takes, caught by the save it stops.
    ABORT = 4_000_000_000
    # Callbacks Rails adds for itself, which the code here does the work of, or which do nothing for a record compiled
    # code can make: a record with a file or rich text given to it is never made here.
    OWN = /\A(around_save_collection_association|before_save_collection_association|after_save_collection_association|autosave_associated_records_for_|validate_associated_records_for_|_ensure_no_duplicate_errors|normalize_changed_in_place_attributes|cant_modify_encrypted_attributes)/
    QUIET = %r{/(active_storage/attached/model|action_text/attribute)\.rb\z}

    # What is known of a query is known by the name it has in one pass over the program.
    def run(&pass) = super { @w_rels, @fk, @among = {}, {}, {}; pass.call }

    # ---------- what the program keeps for writing ----------

    def state
      fields, fresh, reset, defs = super
      [fields + ["w: rt.Wr"], fresh + ["w: rt.Wr.new()"], reset + ["cx.w.reset()"], defs]
    end
    def program(table)
      commits = (@commit_models ||= {}).keys.select { @fns.key?([:w, "commit_#{flat(_1)}"]) }
      @fns[[:w, "w_commits"]] = [
        "fn w_commits(mut cx: Cx) needs { #{Compiler::NEEDS} } fails { rt.Raise } {",
        "while cx.w.ran < cx.w.commits.len() {", "let e = cx.w.commits[cx.w.ran]", "cx.w.ran += 1", "let i = (e.0 & 0xFFFF_FFFF).to_u32()",
        *commits.map { |c| "if (e.0 >> 32) == #{tag(c)} { commit_#{flat(c)}(mut cx, i, e.1)? }" },
        "}", "cx.w.commits.truncate(0)", "cx.w.ran = 0", "}"] if @uses_commits
      @fns[[:w, "w_human"]] = human_fn if @uses_human
      super
    end

    # A record keeps what it was when it was read (`was`), and what the last save changed (`prev`, `smask`).
    def struct(c)
      extra = virtuals(c).map { |a| "x_#{a}: Option<rt.S> = .None, " }.join + list_cols(c).map { |k| "o_#{k.name}: Option<rt.S> = .None, " }.join
      super.map { |l| l.include?("mask: rt.Bits = rt.Bits {}, ") ? l.sub("mask: rt.Bits = rt.Bits {}, ", "mask: rt.Bits = rt.Bits {}, was: u32 = 0, prev: u32 = 0, smask: rt.Bits = rt.Bits {}, jset: rt.Bits = rt.Bits {}, born: bool = false, gone: bool = false, narrow: bool = false, saves: u32 = 0, rewrote: rt.Bits = rt.Bits {}, #{extra}") : raise(Unsupported.new("the record of #{c} is not laid out as writes.rb expects")) }
    end
    def row(me) = rec(me)
    # Which columns changed is kept as a bit for each (rt.Bits): two words, so up to 128 columns.
    def wide!(c) = cols(c).size > 128 ? raise(Unsupported.new("#{cols(c).size} columns, more than changes are kept for", c)) : nil
    # The place of a column among the bits.
    def bit(c, name) = wide!(c) || (cols(c).index { _1.name == name.to_s } || nope("#{c} has no column #{name} the compiler holds"))
    def bits_of(places) = "rt.Bits { a: #{places.select { _1 < 64 }.sum { 1 << _1 }}u64, b: #{places.select { _1 >= 64 }.sum { 1 << (_1 - 64) }}u64 }"
    def model_file(c) = @app.rel(Object.const_source_location(c)[0])
    def me_of(c) = V.new("me", [:obj, c])
    def call_named(name, block = nil) = Relations::CallLike.new(Prism.parse("x.#{name}").value.statements.body[0], name.to_sym)

    # A function of a model, written with the compiler's own statements. `args` are its parameters after the record.
    def wfn(c, what, args = {}, ret = nil, *more)
      name = "#{what}_#{flat(c)}#{"_#{more.join("_")}" if more.any?}"
      key = [:w, name]
      (@models_used ||= {})[c] = true
      return name if @fns.key?(key)
      learn([:ret, key], ret) if ret
      function(key, name, args: { self: [:obj, c], **args }, file: model_file(c), kind: :model, mod: @app.model(c), me: me_of(c)) { yield me_of(c) }
      name
    end

    # ---------- what cannot be written here ----------

    # Why records of this model are not made, changed or removed by compiled code, or nil.
    def unwritable(c)
      (@unwritable ||= {}).fetch(c) do
        m = @app.model(c)
        all = @app.columns(c)
        @unwritable[c] =
          if cols(c).size > 128 then "more than 128 columns"
          elsif (own_key = m.instance_variable_get(:@primary_key)) && (String === own_key || Symbol === own_key || Array === own_key) && own_key.to_s != "id" then "a key of its own (#{own_key.inspect})"
          elsif all.none? { _1.name == "id" && _1.type == :int } then "no id that is a whole number"
          elsif all.any? { _1.name == m.inheritance_column } then "classes that share one table"
          elsif (lk = all.find { _1.name == m.locking_column.to_s }) && m.lock_optimistically != false && !(lk.type == :int && cols(c).any? { _1.name == lk.name } && lk.default.to_s == "0" && lk.null == false) then "a lock by version that is not a whole number starting at 0, or may be nothing"
          elsif m.respond_to?(:encrypted_attributes) && m.encrypted_attributes.to_a.any? then "encrypted attributes"
          elsif m.readonly_attributes.any? then "attributes that may not change"
          elsif m.respond_to?(:audited_options) then "audits of every change (the audited gem), which are Rails' to write"
          elsif m.default_scopes.any? then "a default scope"
          elsif (r = m.reflect_on_all_associations.find { _1.options[:autosave] && !rails_own?(_1) }) then "the association #{r.name}, which is saved with it"
          elsif (r = m.reflect_on_all_associations(:belongs_to).find { _1.options[:counter_cache] && uncountable(_1) }) then "a counter kept on #{r.name}: #{uncountable(r)}"
          elsif (r = m.reflect_on_all_associations(:belongs_to).find { _1.options[:touch] && untouchable(_1) }) then "belongs_to #{r.name}, touch: true: #{untouchable(r)}"
          elsif (k = all.find { |x| !x.default.nil? && ![String, Integer, Float, TrueClass, FalseClass, Array, Hash].any? { |t| x.default.is_a?(t) } }) then "the column #{k.name}, whose default the database works out"
          elsif (k = cols(c).find { !_1.default.nil? && !_1.type.is_a?(Array) && !%i[str bool int float json decimal].include?(_1.type) }) then "the column #{k.name}, a #{k.type} with a default"
          elsif (a = own_attributes(c).find { |_, d| d.nil? }) then "the attribute #{a[0]}, declared with a kind or a default the compiler does not hold"
          elsif all.any? { _1.type == :virtual } then "a column the database works out"
          elsif (k = %w[created_on updated_on].find { |n| all.any? { _1.name == n } }) then "the column #{k}"
          elsif m.record_timestamps != true then "timestamps switched off"
          end
      end
    end
    def writable!(c, node = nil) = (why = unwritable(c)) && nope("writing a #{c}: #{why}", node)
    # The column a model locks its rows by (lock_version), when it does.
    # (asked of the schema, not of the database: a build needs none)
    def lock_col(c) = @app.model(c).then { |m| m.lock_optimistically != false && @app.columns(c).any? { _1.name == m.locking_column.to_s } ? m.locking_column.to_s : nil }
    # Ways of writing that Rails gives a lock by version a part in, and that are not written here yet.
    def unlocked!(c, what, node = nil) = lock_col(c) && nope("#{what} of a #{c}, which has a lock by version", node)
    # A record that is only made, not saved, needs less: what it starts with must be known.
    def makeable!(c, node = nil)
      m = @app.model(c)
      all = @app.columns(c)
      why = if m.default_scopes.any? then "a default scope"
            elsif all.any? { _1.name == m.inheritance_column } then "classes that share one table"
            elsif (k = all.find { |x| !x.default.nil? && ![String, Integer, Float, TrueClass, FalseClass, Array, Hash].any? { |t| x.default.is_a?(t) } }) then "the column #{k.name}, whose default the database works out"
            elsif (k = cols(c).find { !_1.default.nil? && !_1.type.is_a?(Array) && !%i[str bool int float json decimal].include?(_1.type) }) then "the column #{k.name}, a #{k.type} with a default"
            elsif (a = own_attributes(c).find { |_, d| d.nil? }) then "the attribute #{a[0]}, declared with a kind or a default the compiler does not hold"
            end
      nope("a new #{c}: #{why}", node) if why
    end
    WHOLE = %w[as_json to_json attributes serializable_hash to_xml inspect attribute_names_for_serialization attributes_before_type_cast].freeze
    def secrets_of(c) = (m = (@app.model(c) rescue nil)).respond_to?(:encrypted_attributes) ? m.encrypted_attributes.to_a.map(&:to_s) : []
    # A condition, a pluck or an order that names an encrypted column: Rails encrypts what it asks the database for
    # and decrypts what comes back.
    def secret_named!(c, n, args)
      names = secrets_of(c)
      return if names.empty?
      hit = nil
      walk = ->(x) do
        hit ||= names.find { |a| (x.is_a?(Prism::SymbolNode) && x.unescaped == a) || (x.is_a?(Prism::StringNode) && x.unescaped.match?(/\b#{Regexp.escape(a)}\b/)) }
        x.compact_child_nodes.each(&walk)
      end
      args.each(&walk)
      nope("#{hit}, which #{c} keeps encrypted, in `#{n.name}`", n) if hit
    end
    def encrypted?(c, name) = (m = @app.model(c)).respond_to?(:encrypted_attributes) && m.encrypted_attributes.to_a.map(&:to_s).include?(name.to_s)
    # An association to a record of Rails' own: rich text, or a file. Compiled code never gives one a value, so there is
    # nothing of it to save with its owner.
    def rails_own?(r) = (r.klass.name.to_s.start_with?("ActionText::", "ActiveStorage::") rescue false)
    # `attribute :x, default: ...` on the model or its concerns, for something the table holds: {name => what a new
    # record starts with, as Blood}, nil where the compiler does not hold it.
    def own_attributes(c)
      (@own_attributes ||= {})[c] ||= begin
        m = @app.model(c)
        @app.macros(c, :attribute).filter_map do |call|
          args = call.arguments&.arguments || []
          a = args.first
          k = a.respond_to?(:unescaped) && cols(c).find { _1.name == a.unescaped }
          next [a.unescaped, nil] if a.respond_to?(:unescaped) && !k && @app.columns(c).any? { _1.name == a.unescaped }
          next unless k
          d = option(args, :default)
          plain = args.size == 2 && args[1].is_a?(Prism::KeywordHashNode) && args[1].elements.size == 1 && d
          v = case d
              when Prism::ConstantReadNode, Prism::ConstantPathNode then @app.const(d.slice.delete_prefix("::"), m)
              when Prism::StringNode then d.unescaped
              when Prism::IntegerNode, Prism::FloatNode then d.value
              when Prism::TrueNode then true
              when Prism::FalseNode then false
              end
          # Kept as a thing of the build: a text of the program has its place anew in every pass.
          code = case [k.type, v]
                 in [:str, String] then [:text, v]
                 in [:int, Integer] then @app.enum(c, k.name) ? nil : [:code, "#{v}i64"]
                 in [:float, Float] then [:code, v.to_s]
                 in [:bool, true | false] then [:code, v.to_s]
                 in [:date, Date] then [:code, "#{(v - Date.new(1970, 1, 1)).to_i}i64"]
                 else nil end
          [k.name, plain && code ? code : nil]
        end.to_h
      end
    end
    # Why the counter a belongs_to keeps on its parent (counter_cache:) cannot be kept here, or nil.
    def uncountable(r)
      o = r.options[:counter_cache]
      return "it is not counted yet (active: false)" if o.is_a?(Hash) && o[:active] == false
      return "it may be of several kinds" if r.polymorphic?
      return "it is touched as well" if r.options[:touch]
      return "a key of its own" if r.options[:primary_key]
      to = r.klass.name
      return "its table is not known" unless @app.tables.key?(r.klass.table_name)
      col = r.counter_cache_column.to_s
      return "#{col} is no whole number of #{to}" unless cols(to).any? { _1.name == col && _1.type == :int }
      # Destroyed with its parent, a record does not count down: which way a record goes is not told apart here.
      back = r.klass.reflect_on_all_associations.find { |x| %i[has_many has_one].include?(x.macro) && x.klass == r.active_record && %i[destroy destroy_async].include?(x.options[:dependent]) rescue false }
      return "#{to} destroys these with itself (#{back.name})" if back
      nil
    rescue Unsupported, NameError => e
      e.message
    end
    # belongs_to ..., counter_cache: the parent's count goes up by one when a record is made and down by one when a row
    # was deleted, by a statement of its own that only adds to the number (COALESCE(count, 0) + 1: no callbacks, no
    # time of change; a lock's version goes up with it). A parent the record holds in memory counts along. A record that changes
    # parent moves the count from one to the other in Rails: that is Rails' to do.
    def count_parents(c, me, how)
      a = row(me)
      @app.model(c).reflect_on_all_associations(:belongs_to).select { _1.options[:counter_cache] }.each do |r|
        to, col, fk = r.klass.name, r.counter_cache_column.to_s, r.foreign_key.to_s
        if how == :changed
          emit "if m.has(#{bit(c, fk)}) { fail cx.rt.elsewhere(#{q("a counter kept on #{r.name}, given another #{r.name}")}) }"
          next
        end
        by = how == :made ? 1 : -1
        emit "if #{a}.c_#{fk} is .Some(_)#{" && gone_rows > 0" if how == :gone} {"
        st = tmp
        # (a parent with a lock by version has its version raised by one with the count, as update_counters does;
        # the parent held in memory keeps the version it was read with, as in Rails)
        lk = lock_col(to)
        emit "let #{st}: u64 = cx.rt.sql(#{text(%(UPDATE #{tq(to)} SET "#{col}" = COALESCE("#{col}", 0) + ?#{%(, "#{lk}" = COALESCE("#{lk}", 0) + 1) if lk} WHERE #{cq(to, "id")} = ?))})?"
        emit "cx.rt.bind(#{st}, 1, rt.Bind.Int(#{by < 0 ? "0 - 1" : "1"}))"
        emit "cx.rt.bind(#{st}, 2, rt.int_bind(#{a}.c_#{fk}))"
        emit "cx.rt.run(#{st})?"
        emit "cx.w.wrote += 1"
        if belongs(c).any? { _1.name == r.name }
          emit "if #{a}.a_#{r.name} is .Some(p) { #{pool(to)}[p.to_u64()].c_#{col} = .Some((#{pool(to)}[p.to_u64()].c_#{col} ?? 0) + #{by < 0 ? "(0 - 1)" : "1"}) }"
        end
        emit "}"
      end
    end
    # Why the parent of a belongs_to with touch: true cannot be touched here, or nil.
    def untouchable(r)
      return "it may be of several kinds" if r.polymorphic?
      to = r.klass.name
      return "its table is not known" unless @app.tables.key?(r.klass.table_name)
      return "it has callbacks of its own for that" if app_callbacks(to, :touch).any? || app_callbacks(to, :commit).any?
      return "it is touched on in turn" if r.klass.reflect_on_all_associations(:belongs_to).any? { _1.options[:touch] }
      return "a key of its own" if r.options[:primary_key]
      nil
    rescue Unsupported => e
      e.message
    end
    # What a model keeps beside its columns for a validation: `terms` of acceptance, `password_confirmation`.
    # What a record remembers beside its columns, given a value (a text or nothing).
    def virtual_set(me, name, code) = emit("#{row(me)}.x_#{name} = #{code}")
    def virtuals(c)
      (@virtuals ||= {})[c] ||= @app.model(c).validators.flat_map do |v|
        case v.class.name.demodulize
        when "ConfirmationValidator" then v.attributes.map { "#{_1}_confirmation" }
        when "AcceptanceValidator" then v.attributes.map(&:to_s)
        else [] end
      end.uniq.reject { |a| @app.columns(c).any? { _1.name == a } || @app.find_def(c, a.to_sym) || @app.find_def(c, :"#{a}=") }
    end

    # ---------- columns ----------

    # Keeps the record as it was before its first change.
    def write_set(c, name, col)
      k = cols(c).find { _1.name == col }
      if k.type.is_a?(Array)
        at = "#{pool(c)}[me.to_u64()]"
        tidy = @app.macros(c, :normalizes).find { |m| m.arguments.arguments.grep(Prism::SymbolNode).any? { _1.unescaped == col } }
        change = tidy ? normalized(c, name, tidy, k) : nil
        return ["fn #{name}(mut cx: Cx, me: u32, #{change ? "v0" : "v"}: Option<u32>) #{"needs { #{Compiler::NEEDS} } fails { rt.Raise } " if change}{", *change, "let old = #{at}.c_#{col}", "let same = match (old, v) { (.Some(a), .Some(b)) => #{list_same(k.type[1])}(mut cx, a, b), (.None, .None) => true, _ => false }",
                "if same { return }", "if #{at}.was == 0 { let copy = #{at}\n#{pool(c)}.push(copy)\n#{at}.was = #{pool(c)}.len().to_u32() }", "#{at}.c_#{col} = v", "#{at}.mask = #{at}.mask.with(#{bit(c, col)})", "}"]
      end
      if k.type == :json
        # The database says whether the value is another: two texts may be the same JSON.
        at = "#{pool(c)}[me.to_u64()]"
        return ["fn #{name}(mut cx: Cx, me: u32, v: Option<rt.S>) needs { #{Compiler::NEEDS} } fails { rt.Raise } {",
                "if #{at}.saved { let st = cx.rt.sql(#{text("SELECT (#{cq(c, col)} IS NOT DISTINCT FROM ?::jsonb) FROM #{tq(c)} WHERE #{cq(c, "id")} = ?")})?", "cx.rt.bind(st, 1, rt.str_bind(v))", "cx.rt.bind(st, 2, rt.int_bind(#{at}.c_id))",
                "let same = cx.rt.step(st)? && (cx.rt.col_bool(st, 0) ?? false)", "rt.Sqlite.reset(st)", "if same { return } }",
                "if #{at}.was == 0 { let copy = #{at}\n#{pool(c)}.push(copy)\n#{at}.was = #{pool(c)}.len().to_u32() }", "#{at}.c_#{col} = v", "#{at}.mask = #{at}.mask.with(#{bit(c, col)})", "#{at}.jset = #{at}.jset.with(#{bit(c, col)})", "}"]
      end
      if k.type == :decimal
        at = "#{pool(c)}[me.to_u64()]"
        return ["fn #{name}(mut cx: Cx, me: u32, v: Option<rt.S>) {", "let old = #{at}.c_#{col}", "let same = match (old, v) { (.Some(a), .Some(b)) => cx.rt.same(a, b), (.None, .None) => true, _ => false }", "if same { return }",
                "if #{at}.was == 0 { let copy = #{at}\n#{pool(c)}.push(copy)\n#{at}.was = #{pool(c)}.len().to_u32() }", "#{at}.c_#{col} = v", "#{at}.mask = #{at}.mask.with(#{bit(c, col)})", "}"]
      end
      out = super
      i = out.index("if same { return }") or raise Unsupported.new("the setter of #{c}##{col} is not laid out as writes.rb expects")
      at = "#{pool(c)}[me.to_u64()]"
      out.insert(i + 1, "if #{at}.was == 0 { let copy = #{at}\n#{pool(c)}.push(copy)\n#{at}.was = #{pool(c)}.len().to_u32() }")
      out
    end
    # An enum from what a form sent: its word, or nothing for a blank. Any other text is an error in Rails, unless the
    # enum is validated.
    def write_put(c, name, col)
      k = cols(c).find { _1.name == col }
      if k.type == :decimal
        learn([:put, c, col], :bool)
        return ["fn #{name}(mut cx: Cx, me: u32, p: u32) needs { #{Compiler::NEEDS} } fails { rt.Raise } {", "let kind = cx.rt.params[p.to_u64()].kind", "if kind != rt.TEXT && kind != rt.NULL { return }",
                "let v: Option<rt.S> = .None", "if kind == rt.TEXT { let raw = cx.rt.params[p.to_u64()].val", "cx.rt.typed.push((#{owner(me_of(c))}, #{text(col)}, raw))", "v = rt.w_decimal_cast(mut cx.rt, raw, #{decimal_scale(c, col)})? }",
                "#{model_fn(c, :set, col)}(mut cx, me, v)", "}"]
      end
      e = @app.enum(c, col) or return super
      learn([:put, c, col], :bool)
      raise Unsupported.new("an enum kept as #{show(k.type)} (#{c}##{col})", c) unless k.type == :int && e.values.all?(Integer)
      tests = e.map { |word, i| "if cx.rt.reads(raw, #{q(word)}) { v = .Some(#{i}) }" }
      ["fn #{name}(mut cx: Cx, me: u32, p: u32) needs { #{Compiler::NEEDS} } fails { rt.Raise } {", "let kind = cx.rt.params[p.to_u64()].kind", "if kind != rt.TEXT && kind != rt.NULL { return }",
       "let v: Option<i64> = .None", "if kind == rt.TEXT { let raw = cx.rt.params[p.to_u64()].val", "cx.rt.typed.push((#{owner(me_of(c))}, #{text(col)}, raw))",
       "if !cx.rt.blank(raw) {", tests.join("\nelse "),
       "else { #{validated_enum?(c, col) ? "fail cx.rt.elsewhere(#{q("a #{col} that is none of #{c}'s, kept for its validation")})" : "let word = cx.rt.owned(raw)\nfail cx.rt.raise(.Argument, \"'${word}' is not a valid #{col}\")"} }",
       "} }", "#{model_fn(c, :set, col)}(mut cx, me, v)#{set_fails(c, k)}", "}"]
    end
    def validated_enum?(c, col) = @app.model(c).validators.any? { |v| v.class.name.to_s.end_with?("InclusionValidator") && v.attributes.map(&:to_s) == [col.to_s] && v.options[:in].respond_to?(:sort) && v.options[:in].map(&:to_s).sort == @app.enum(c, col).keys.sort && !v.options.key?(:if) && !v.options.key?(:unless) && !v.options.key?(:on) && false }
    def put_fails(c, k) = @app.enum(c, k.name) || k.type == :decimal ? "?" : set_fails(c, k)
    # The columns that are not what they were: a bit for each.
    def w_dirty(c)
      wfn(c, :dirty, {}, :mask) do |me|
        wide!(c)
        a = row(me)
        emit "let m = #{a}.mask"
        emit "if m.any() && #{a}.was != 0 {"
        emit "let o = #{pool(c)}[(#{a}.was - 1).to_u64()]"
        cols(c).each_with_index do |k, i|
          eq = same_col(c, k, "x", "y")
          emit "if m.has(#{i}) { let same = match (#{a}.c_#{k.name}, o.c_#{k.name}) { (.Some(x), .Some(y)) => #{eq}, (.None, .None) => true, _ => false }\nif same { m = m.without(#{i}) } }"
        end
        emit "}"
        # A list may have been changed where it stands: what the database gave says whether it was.
        list_cols(c).each do |k|
          b = bit(c, k.name)
          emit "if #{a}.saved { if #{list_was(k.type[1])}(mut cx, #{a}.o_#{k.name}, #{a}.c_#{k.name}) { m = m.without(#{b}) } else { m = m.with(#{b}) } }"
        end
        V.new("m", :mask)
      end
    end
    # ---------- decimals ----------

    # A decimal is kept as the text BigDecimal#to_s gives ("12.5", "3.0"): two of them are the same number when they
    # are the same text. One with a precision and no scale is rounded by the database alone, and is not held.
    def decimal_scale(c, name)
      d = limits(c)[name.to_s]
      return unless d.is_a?(Array) && d[0] == :decimal
      d[1].nil? && d[2].nil? ? -1 : d[2]
    end
    def cols(c)
      held = super
      # Which columns are held may change from one pass to the next: the list is kept for as long as that one stands.
      (@w_cols ||= {}.compare_by_identity)[held] ||= @app.columns(c).any? { _1.type == :decimal } ? @app.columns(c).select { |k| held.include?(k) || (k.type == :decimal && decimal_scale(c, k.name)) } : held
    end
    def zero(t) = t == :decimal ? "rt.S { v: 0 }" : t == :mask ? "rt.Bits {}" : t.is_a?(Array) && t[0] == :changes ? "(rt.Bits {}, 0)" : super
    def show(t) = t == :decimal ? "BigDecimal" : super
    def to_text(v, *more) = v.type == :decimal ? V.new(v.code, :str) : super
    def same(a, b, t) = t == :decimal ? "cx.rt.same(#{a}, #{b})" : super
    def decimal_call(me, n, args, _used)
      return nil if args.any?
      case n.name
      when :to_s, :to_fs then V.new(me.code, :str)
      when :to_d then me
      when :to_f then V.new("(cx.rt.cast_float(#{me.code}) ?? 0.0)", :float)
      when :to_i, :truncate then V.new("(cx.rt.cast_int(#{me.code}) ?? 0)", :int)
      when :zero? then V.new("cx.rt.reads(#{me.code}, \"0.0\")", :bool)
      end
    end
    def for_column(c, k, v, node)
      return super unless k.type == :decimal
      scale = decimal_scale(c, k.name) or nope("the decimal #{k.name} given a value", node)
      v = settle(v)
      case bare(v.type)
      when :nil then v
      when :str, :safe then hold(opt?(v.type) ? "(match #{v.code} { .Some(s) => rt.w_decimal_cast(mut cx.rt, s, #{scale})?, .None => Option<rt.S>.None })" : "rt.w_decimal_cast(mut cx.rt, #{v.code}, #{scale})?", [:opt, :decimal])
      when :decimal then hold(opt?(v.type) ? "(match #{v.code} { .Some(s) => rt.w_decimal(mut cx.rt, s, #{scale}), .None => Option<rt.S>.None })" : "rt.w_decimal(mut cx.rt, #{v.code}, #{scale})", [:opt, :decimal])
      when :int
        nope("the decimal #{k.name} given a number that may be nil", node) if opt?(v.type)
        hold("rt.w_decimal(mut cx.rt, rt.w_int_text(mut cx.rt, #{v.code}), #{scale})", [:opt, :decimal])
      else nope("the decimal #{k.name} given #{show(v.type)}", node) end
    end

    # ---------- lists: PostgreSQL's varchar[] and bigint[] ----------

    def list_cols(c) = cols(c).select { _1.type.is_a?(Array) }
    def list_same(t)
      f = "w_list_same_#{t}"
      pl = arrays(t)
      @fns[[:w, f]] ||= ["fn #{f}(mut cx: Cx, a: u32, b: u32) -> bool {", "if a == b { return true }", "let n = #{pl}[a.to_u64()].len()", "if n != #{pl}[b.to_u64()].len() { return false }",
                         "for i in 0..n { let x = #{pl}[a.to_u64()][i]\nlet y = #{pl}[b.to_u64()][i]\nif !(#{t == :str ? "cx.rt.same(x, y)" : "x == y"}) { return false } }", "true", "}"]
      f
    end
    # The list as PostgreSQL reads one: {"a","b c"} and {1,2}.
    def list_text(t)
      f = "w_list_text_#{t}"
      pl = arrays(t)
      one = t == :str ? "cx.rt.text.push_byte('\"')\nfor k in x.from()..(x.from() + x.len()) { let ch = cx.rt.text.byte(k)\nif ch == '\"' || ch == '\\\\' { cx.rt.text.push_byte('\\\\') }\ncx.rt.text.push_byte(ch) }\ncx.rt.text.push_byte('\"')" : "cx.rt.text.push_i64(x)"
      @fns[[:w, f]] ||= ["fn #{f}(mut cx: Cx, l: u32) -> rt.S {", "let at = cx.rt.begin()", "cx.rt.text.push_byte('{')", "for i in 0..#{pl}[l.to_u64()].len() { if i > 0 { cx.rt.text.push_byte(',') }", "let x = #{pl}[l.to_u64()][i]", one, "}",
                         "cx.rt.text.push_byte('}')", "cx.rt.done(at)", "}"]
      f
    end
    # Whether a list is still what the database gave.
    def list_was(t)
      f = "w_list_was_#{t}"
      pl = arrays(t)
      @fns[[:w, f]] ||= ["fn #{f}(mut cx: Cx, was: Option<rt.S>, now: Option<u32>) -> bool {", "let .Some(l) = now else { return !was.is_some() }", "let .Some(s) = was else { return false }", "let parts: Vec<rt.S> = []", "cx.rt.pg_list(s, mut parts)",
                         "if parts.len() != #{pl}[l.to_u64()].len() { return false }", "for i in 0..parts.len() { let x = #{pl}[l.to_u64()][i]\nif !(#{t == :str ? "cx.rt.same(parts[i], x)" : "(cx.rt.cast_int(parts[i]) ?? 0) == x"}) { return false } }", "true", "}"]
      f
    end
    def same_col(c, k, x, y) = %i[str json decimal].include?(k.type) ? "cx.rt.same(#{x}, #{y})" : k.type.is_a?(Array) ? "#{list_same(k.type[1])}(mut cx, #{x}, #{y})" : "#{x} == #{y}"
    def blood(t) = t == :mask ? "rt.Bits" : t == :decimal ? "rt.S" : t.is_a?(Array) && t[0] == :destroyed ? "Option<u32>" : t.is_a?(Array) && t[0] == :changes ? "(rt.Bits, u32)" : super
    def dirty(me) = hold("#{w_dirty(me.type[1])}(mut cx, #{me.code})?", :mask)
    def changed?(me, name) = V.new("(#{dirty(me).code}.has(#{bit(me.type[1], name)}))", :bool)

    # A new record, as Rails makes it: what the table and the model give it to start with.
    def write_blank(c, name)
      makeable!(c)
      out = super
      sets = own_attributes(c).filter_map { |k, (how, x)| "#{pool(c)}[b.to_u64()].c_#{k} = .Some(#{how == :text ? text(x) : x})" if how }
      cols(c).each do |k|
        next unless k.type == :decimal && !k.default.nil?
        d = BigDecimal(k.default.to_s)
        d = d.round(decimal_scale(c, k.name)) if decimal_scale(c, k.name) >= 0
        sets << "#{pool(c)}[b.to_u64()].c_#{k.name} = .Some(#{text(d.to_s("F"))})"
      end
      return out if sets.empty?
      raise Unsupported.new("the new record of #{c} is not made as writes.rb expects", c) unless out[-1] == "}"
      [*out[0..-3], "let b = #{out[-2]}", *sets, "b", "}"]
    end
    # after_find and after_initialize follow every record that is read.
    def write_load(c, name)
      out = super
      if list_cols(c).any?
        i = out.index { _1.include?("{ saved: true, ") } or raise Unsupported.new("the reading of a #{c} is not laid out as writes.rb expects", c)
        keep = list_cols(c).map { |k| [k.name, cols(c).index(k)] }
        out[i] = out[i].sub("{ saved: true, ", "{ saved: true, #{keep.map { |nm, at| "o_#{nm}: o#{at}, " }.join}")
        out.insert(i, *keep.map { |_, at| "let o#{at} = cx.rt.col_str(st, #{at})" })
      end
      return out if app_callbacks(c, :initialize).empty? && app_callbacks(c, :find).empty?
      raise Unsupported.new("the reading of a #{c} is not laid out as writes.rb expects", c) unless out[-1] == "}" && out[0].include?("fails { rt.Raise }")
      f = wfn(c, :found) { |me| run_hooks(c, :find, :after, me); run_hooks(c, :initialize, :after, me); NIL }
      [*out[0..-3], "let me = #{out[-2]}", "let _ = #{f}(mut cx, me)?", "me", "}"]
    end
    # after_initialize at the end of `new`.
    def initialized(c, r)
      return if app_callbacks(c, :initialize).empty?
      f = wfn(c, :made) { |me| run_hooks(c, :initialize, :after, me); NIL }
      emit "let _ = #{f}(mut cx, #{r.code})?"
    end

    # ---------- callbacks ----------

    Hook = Struct.new(:kind, :filter, :conds, :on)
    SecureToken = Struct.new(:attribute)
    # The callbacks of a chain that the app wrote, each with its conditions. Rails' own are done by the code here, or
    # refused by name.
    def app_callbacks(c, chain)
      (@hooks ||= {})[[c, chain]] ||= @app.model(c).send(:"_#{chain}_callbacks").filter_map do |k|
        f = k.filter
        next if f.is_a?(Symbol) && OWN.match?(f.to_s)
        next if f.is_a?(ActiveModel::Validator)
        if f.is_a?(Proc) && @app.framework?(f.source_location[0])
          file = f.source_location[0]
          # dependent: is done where a record is destroyed, touch: where it is saved; a counter is refused before this.
          next if QUIET.match?(file) || file.end_with?("associations/builder/association.rb", "associations/builder/belongs_to.rb")
          # has_secure_token: a token for a record that is new and has none; nothing for one that was read.
          if file.end_with?("active_record/secure_token.rb")
            next Hook.new(k.kind, SecureToken.new(f.binding.local_variable_get(:attribute)), [], nil)
          end
          raise Unsupported.new("a callback of Rails' own that is not done here (#{file[%r{[^/]+/[^/]+\z}]})", c)
        end
        raise Unsupported.new("a #{k.kind}_#{chain} callback that is #{f.class}", c) unless f.is_a?(Symbol) || f.is_a?(Proc)
        conds, on = conditions_of(k, c)
        Hook.new(k.kind, f, conds, on)
      end
    end
    # [[condition, wanted], ...] and what `on:` named. Rails keeps `on:` as a condition of its own making.
    def conditions_of(k, c)
      on = nil
      conds = []
      [[:@if, true], [:@unless, false]].each do |iv, want|
        k.instance_variable_get(iv).each do |x|
          next if x.class.name == "ActiveSupport::Callbacks::Conditionals::Value"
          if x.is_a?(Proc) && @app.framework?(x.source_location[0])
            b = x.binding
            # belongs_to asks whether its record is there only when the key is new or missing.
            if x.source_location[0].end_with?("associations/builder/belongs_to.rb") && b.local_variable_defined?(:reflection)
              conds << [[:key_changed, b.local_variable_get(:reflection)], want]
              next
            end
            got = if b.local_variable_defined?(:context) then Array(b.local_variable_get(:context))
                  elsif b.local_variable_defined?(:fire_on) then Array(b.local_variable_get(:fire_on))
                  elsif b.local_variable_defined?(:options) && b.local_variable_get(:options).is_a?(Hash) && b.local_variable_get(:options)[:on] then Array(b.local_variable_get(:options)[:on])
                  end
            raise Unsupported.new("a callback with a condition of Rails' own (#{x.source_location[0][%r{[^/]+\z}]})", c) unless got && want
            on = on ? on & got : got
            next
          end
          conds << [x, want]
        end
      end
      [conds, on]
    end
    # A number for a validation context or what a commit followed: 1 create, 2 update, 3 destroy, then the app's own.
    def context_id(name) = { create: 1, update: 2, destroy: 3 }[name.to_sym] || ((@contexts ||= {})[name.to_sym] ||= @contexts.size + 4)
    def on_test(on, ctx) = on.nil? ? nil : on.empty? ? "false" : "(#{on.map { "#{ctx} == #{context_id(_1)}" }.join(" || ")})"

    # Runs one thing the app hung on a model: a method by name, or a block.
    def run_filter(c, f, me, what)
      if f.is_a?(SecureToken)
        # Its random token is made by Rails: a record that is new here without one of its own is Rails' to make.
        k = cols(c).find { _1.name == f.attribute.to_s }
        bare = k && %i[str].include?(k.type) ? " && (match #{pool(c)}[#{me.code}.to_u64()].c_#{k.name} { .Some(x) => cx.rt.blank(x), .None => true })" : ""
        emit "if !#{pool(c)}[#{me.code}.to_u64()].saved#{bare} { fail cx.rt.elsewhere(\"a new record with a secure token (#{f.attribute})\") }"
        return NIL
      end
      if f.is_a?(Symbol)
        d = @app.find_def(c, f)
        return call_def(d, me, [], d.node, kind: :model, mod: @app.model(c), cls: nil, blk: nil) if d
        # A method Rails made: published?, saved_change_to_title?
        return obj_call(me, call_named(f), [], true) || raise(Unsupported.new("#{what} :#{f}, whose source is not to be found", c))
      end
      node, file = @app.lambda_node(f)
      here = "#{file}:#{node.location.start_line}"
      raise Unsupported.new("#{what} that is a block with _1 or it", here) if node.parameters && !node.parameters.is_a?(Prism::BlockParametersNode)
      ps = node.parameters&.parameters
      names = ps ? ps.requireds.size : 0
      raise Unsupported.new("#{what} that is a block with these names (#{node.parameters.slice})", here) if ps && (names > 1 || ps.optionals.any? || ps.rest || ps.keywords.any? || ps.block)
      raise Unsupported.new("#{what} that is a block using names from outside it", here) if closed_over(f, node).any?
      call_def(Def.new(Compiler::LambdaDef.new(:"block_#{node.location.start_line}_#{node.location.start_column}", node), file, @app.model(c)), me, names == 1 ? [me] : [], node, kind: :model, mod: @app.model(c), cls: nil, blk: nil)
    end
    # A block that is a condition, looked at once without keeping what it compiles to: false whatever the record
    # (`association(:x).loaded? && ...`, which compiled code never has) means the callback is not there.
    def never_true?(c, cond, me)
      return false unless cond.is_a?(Proc) && !@app.framework?(cond.source_location[0])
      node, file = @app.lambda_node(cond)
      return false if node.parameters
      depth = @fn.depth
      _, v = lines { with_ctx({ vars: {}, me:, cls: nil, mod: @app.model(c), kind: :model, file:, prefix: "#{@fn.prefix}q#{@fn.frames += 1}_", ret: nil, blk: :none, def_node: node }) { body(node.body) } }
      v.type == :bool && v.lit == false
    rescue Unsupported, NoMethodError, TypeError, ArgumentError, NameError, KeyError
      false
    ensure
      @fn.depth = depth if depth
    end
    def test_of_cond(c, cond, me)
      if cond.is_a?(Array)
        r = cond[1]
        names = [r.foreign_key, *(r.foreign_type if r.polymorphic?)].flatten.map(&:to_s)
        return "(#{names.map { |k| "#{row(me)}.c_#{k} is .None || #{changed?(me, k).code}" }.join(" || ")})"
      end
      v = case cond
          when Symbol, Proc then run_filter(c, cond, me, "the condition")
          else raise Unsupported.new("a condition that is #{cond.class}", c) end
      truth(settle(v))
    end
    # The callbacks of one kind in a chain, in Rails' order. `ctx` is the context or the action, where `on:` asks.
    def run_hooks(c, chain, kind, me, ctx = nil)
      hooks = app_callbacks(c, chain)
      raise Unsupported.new("an around_#{chain} callback", c) if hooks.any? { _1.kind == :around }
      list = hooks.select { _1.kind == kind }
      # Rails keeps the callbacks that follow in the reverse of the order it runs them in, whichever way the app has
      # asked for those of a commit to be ordered.
      list = list.reverse if kind == :after
      list.each do |h|
        next if h.conds.any? { |cond, want| want && never_true?(c, cond, me) }
        tests = []
        code, = lines do
          @fn.depth += 1
          t = on_test(h.on, ctx)
          raise Unsupported.new("a #{kind}_#{chain} callback with on:", c) if t && ctx.nil?
          tests << t if t
          h.conds.each { |cond, want| x = test_of_cond(c, cond, me); tests << (want ? x : "!(#{x})") }
          @fn.depth -= 1
        end
        next if tests.include?("false") || tests.include?("!(true)")
        @fn.lines.concat(code)
        run = -> { run_filter(c, h.filter, me, "a #{kind}_#{chain} callback") }
        # One that hangs on whether an association is loaded: what cannot be compiled of it is Rails' where it is run.
        body, = lines { @fn.depth += 1; h.conds.any? && said_of(c).any? ? or_rails(h) { run.() } : run.(); @fn.depth -= 1 }
        next if body.empty?
        emit "if #{tests.join(" && ")} {" if tests.any?
        @fn.lines.concat(body)
        emit "}" if tests.any?
      end
    end
    # Callbacks that may stop what they stand before with `throw :abort`: true when they let it go on.
    def w_before(c, chain)
      wfn(c, :"before_#{chain}", { ctx: :int }, :bool) do |me|
        code, = lines { run_hooks(c, chain, :before, me, "v_ctx") }
        if code.any? { _1.match?(/\)\?(?!\?)|\bfail /) }
          emit "try {"
          @fn.lines.concat(code)
          emit "} catch { rt.Raise { .. } => { if cx.rt.jump == #{ABORT} { cx.rt.jump = 0\nreturn false } else { fail rt.Raise {} } } }"
        else @fn.lines.concat(code) end
        V.new("true", :bool)
      end
    end
    def before(c, chain, me, ctx = "0") = app_callbacks(c, chain).any? { _1.kind == :before } ? "#{w_before(c, chain)}(mut cx, #{me.code}, #{ctx})?" : "true"
    def free_call(n, args, used)
      # In a validator of the app's own: what it answers to itself, and its other methods.
      if @fn.kind == :validator && @fn.me && n.receiver.nil? && !(args.empty? && @fn.vars.key?(n.name))
        r = validator_call(@fn.me, n, args, used) and return r
        if (d = @app.find_def(@fn.mod, n.name))
          vals, named = arguments(args)
          return call_def(d, @fn.me, vals, n, kind: :validator, mod: @fn.mod, cls: nil, named:)
        end
      end
      if n.name == :throw && n.receiver.nil? && args.size == 1 && @fn.kind == :model && expr(args[0]).lit == :abort
        emit "cx.rt.jump = #{ABORT}"
        emit "if true { fail rt.Raise {} }"
        return V.new("0", :never)
      end
      super
    end

    # ---------- saving ----------

    # In place of relations.rb's, which refused records with JSON or list columns: those are saved here.
    def write_save(c, name) = [sig(name, ", me: u32", "bool"), "#{w_save(c)}(mut cx, me, true, 0)?", "}"]
    def write_valid(c, name) = [sig(name, ", me: u32", "bool"), "#{w_valid(c)}(mut cx, me, 0)?", "}"]
    def write_destroy(c, name) = [sig(name, ", me: u32", "bool"), "#{w_destroy(c)}(mut cx, me)?", "}"]

    # `save`: false when a validation failed or a callback stopped it. All it writes is one transaction, as in Rails.
    def w_save(c)
      wfn(c, :save2, { check: :bool, ctx: :int }, :bool) do |me|
        writable!(c)
        a = row(me)
        emit "if #{a}.gone { fail cx.rt.elsewhere(\"saving a record that was destroyed\") }"
        emit "if cx.w.building(#{owner(me)}) { fail cx.rt.elsewhere(\"saving a record with new records built on it\") }"
        # A save that fails is rolled back, and the rollback gives the record its attributes again: in their order.
        emit "if v_check { if !#{w_valid(c)}(mut cx, me, v_ctx)? { if #{a}.saved && #{a}.ofix == 0 { #{a}.ofix = 1 }\nreturn false } }"
        in_own_tx(me) { "#{w_saving(c)}(mut cx, me)?" }
      end
    end
    # A change with its callbacks, in a transaction of its own unless the app has one open. An error undoes it; a
    # callback that stops it undoes what was written for it, which with Rails behind is Rails' to do again.
    def in_own_tx(me)
      emit "cx.rt.writes()?"
      emit "let outer = cx.w.depth == 0"
      emit "let n0 = cx.w.wrote"
      emit "let c0 = cx.w.commits.len()"
      emit "let mine = cx.rt.begin_tx()?"
      emit "cx.w.depth += 1"
      emit "let ok = try { #{yield} } catch { rt.Raise { .. } => {"
      emit "cx.w.depth -= 1"
      emit "if mine { cx.rt.undo_tx() }"
      # Rails takes back what this change wrote and hands the error on. With Rails behind, one transaction holds the
      # whole request, so only Rails can do that: no rescue of the app may go on from here.
      emit "if !mine && outer && cx.rt.whole && cx.w.wrote != n0 && cx.rt.jump == 0 && !(cx.rt.err is .Elsewhere) { cx.rt.app_err = 0\nfail cx.rt.elsewhere(\"an error inside a change, after something was written\") }"
      emit "fail rt.Raise {}"
      emit "} }"
      emit "cx.w.depth -= 1"
      emit "if !ok {"
      emit "if outer && cx.w.wrote != n0 { if mine { cx.rt.undo_tx() } else { fail cx.rt.elsewhere(\"a change that a callback stopped after something was written\") } }"
      emit "cx.w.commits.truncate(c0)" # nothing of it is kept
      emit "if #{row(me)}.saved && #{row(me)}.ofix == 0 { #{row(me)}.ofix = 1 }" if me.is_a?(V) && me.type.is_a?(Array) && me.type[0] == :obj
      emit "if cx.rt.in_tx { cx.rt.end_tx(mine)? }"
      emit "return false"
      emit "}"
      emit "cx.rt.end_tx(mine)?"
      @uses_commits = true
      emit "if outer { w_commits(mut cx)? }"
      V.new("true", :bool)
    end
    def stamps(c) = %w[created_at updated_at].select { |n| cols(c).any? { _1.name == n && _1.type == :time } }
    def w_saving(c)
      wfn(c, :saving, {}, :bool) do |me|
        a = row(me)
        t = @app.table(c)
        own = cols(c).reject { |k| k.name == "id" || @app.model(c).ignored_columns.include?(k.name) }
        emit "if !#{before(c, :save, me)} { return false }"
        emit "if #{a}.saved {"
        # Rails asks every attribute whether it changed here, before the callbacks of an update (orders.rb).
        emit "if #{a}.ofix == 0 { #{a}.ord = cx.rt.ord_scan(#{a}.ord, #{w_dirty(c)}(mut cx, me)?, #{cols(c).size}, false) }"
        # Rails sets the time of change before the callbacks of an update, and only when something changed.
        if stamps(c).include?("updated_at")
          emit "let m0 = #{w_dirty(c)}(mut cx, me)?"
          emit "if m0.any() && !m0.has(#{bit(c, "updated_at")}) { #{model_fn(c, :set, "updated_at")}(mut cx, me, .Some(cx.rt.now)) }"
        end
        emit "if !#{before(c, :update, me)} { return false }"
        emit "let m = #{w_dirty(c)}(mut cx, me)?"
        emit "if m.any() {"
        emit "if m.has(#{cols(c).index { _1.name == "id" }}) { fail cx.rt.elsewhere(\"a record given another id\") }" if cols(c).any? { _1.name == "id" }
        count_parents(c, me, :changed)
        # A lock by version (ActiveRecord::Locking::Optimistic): the version goes up by one with whatever else is
        # written, and the row is written only where the version it was read with still stands.
        if (lk = lock_col(c))
          emit "if m.has(#{bit(c, lk)}) { fail cx.rt.elsewhere(\"a lock's version set by hand\") }"
          emit "let lock_was = #{a}.c_#{lk} ?? 0"
          emit "#{a}.c_#{lk} = .Some(lock_was + 1)"
          emit "m = m.with(#{bit(c, lk)})"
        end
        ranges(c, "m")
        emit "let sql = cx.rt.begin()"
        emit "cx.rt.add(#{text("UPDATE \"#{t}\" SET ")})"
        emit "let sep = false"
        own.each { |k| emit "if m.has(#{bit(c, k.name)}) { if sep { cx.rt.text.push_str(\", \") }\nsep = true\ncx.rt.text.push_str(#{q("\"#{k.name}\" = #{cast_of(k)}")}) }" }
        emit "cx.rt.add(#{text(" WHERE \"#{t}\".\"id\" = ?#{" AND \"#{t}\".\"#{lk}\" = ?" if lk}")})"
        emit "let st = cx.rt.sql(cx.rt.done(sql))?"
        emit "let i: i32 = 1"
        own.each { |k| emit "if m.has(#{bit(c, k.name)}) { let b = #{bind_col(c, k, "#{a}.c_#{k.name}")}\ncx.rt.bind(st, i, b)\ni += 1 }" }
        emit "cx.rt.bind(st, i, rt.int_bind(#{a}.c_id))"
        emit "cx.rt.bind(st, i + 1, rt.Bind.Int(lock_was))" if lk
        emit "cx.rt.run(st)?"
        # No row written: somebody else wrote it since it was read. The version is what it was again, as Rails leaves it.
        emit "if rt.w_changed(cx.rt) != 1 { #{a}.c_#{lk} = .Some(lock_was)\nfail cx.rt.raise(.Stale, #{q("Attempted to update a stale object: #{c}.")}) }" if lk
        emit "cx.w.wrote += 1"
        emit "}"
        applied(c, me, "m", false)
        run_hooks(c, :update, :after, me)
        emit "} else {"
        stamps(c).each { |n| emit "if #{a}.c_#{n} is .None { #{model_fn(c, :set, n)}(mut cx, me, .Some(cx.rt.now)) }" }
        emit "if !#{before(c, :create, me)} { return false }"
        emit "if #{a}.c_#{lk} is .None { #{a}.c_#{lk} = .Some(0) }" if lk
        ranges(c, nil)
        emit "let given = #{a}.c_id is .Some(_)"
        emit "let sql = cx.rt.begin()"
        emit "cx.rt.add(if given { #{text("INSERT INTO \"#{t}\" (\"id\"#{own.map { ", \"#{_1.name}\"" }.join}) VALUES (?#{own.map { ", #{cast_of(_1)}" }.join}) RETURNING \"id\"")} } else { #{own.any? ? text("INSERT INTO \"#{t}\" (#{own.map { "\"#{_1.name}\"" }.join(", ")}) VALUES (#{own.map { cast_of(_1) }.join(", ")}) RETURNING \"id\"") : text("INSERT INTO \"#{t}\" DEFAULT VALUES RETURNING \"id\"")} })"
        emit "let st = cx.rt.sql(cx.rt.done(sql))?"
        emit "let i: i32 = 1"
        emit "if given { cx.rt.bind(st, i, rt.int_bind(#{a}.c_id))\ni += 1 }"
        own.each { |k| emit "{ let b = #{bind_col(c, k, "#{a}.c_#{k.name}")}\ncx.rt.bind(st, i, b)\ni += 1 }" }
        emit "let _ = cx.rt.step(st)?"
        emit "let id = rt.Sqlite.col_int(st, 0)"
        emit "rt.Sqlite.reset(st)"
        emit "cx.w.wrote += 1"
        emit "let m = #{w_dirty(c)}(mut cx, me)?.with(0)"
        emit "if #{a}.was == 0 { let copy = #{a}\n#{pool(c)}.push(copy)\n#{a}.was = #{pool(c)}.len().to_u32() }"
        emit "#{a}.c_id = .Some(id)"
        emit "#{a}.saved = true"
        emit "cx.w.built_now(#{owner(me)})"
        applied(c, me, "m", true)
        run_hooks(c, :create, :after, me)
        count_parents(c, me, :made)
        emit "}"
        run_hooks(c, :save, :after, me)
        touch_parents(c, me, :saved)
        enroll(c, me, "(if #{a}.born { 1 } else { 2 })")
        V.new("true", :bool)
      end
    end
    # The changes are the record now: Rails forgets them before the callbacks that follow a write.
    def applied(c, me, mask, born)
      a = row(me)
      list_cols(c).each { |k| emit "#{a}.o_#{k.name} = match #{a}.c_#{k.name} { .Some(l) => .Some(#{list_text(k.type[1])}(mut cx, l)), .None => .None }" }
      emit "#{a}.smask = #{mask}"
      emit "#{a}.saves = #{a}.saves + 1"
      emit "#{a}.rewrote = rt.Bits {}"
      emit "#{a}.prev = #{a}.was"
      emit "#{a}.was = 0"
      emit "#{a}.mask = rt.Bits {}"
      emit "#{a}.born = #{born}"
      # From now on the attributes stand in the order they were first touched; a new record's in that of its columns.
      emit(born ? "#{a}.ofix = 2" : "if #{a}.ofix == 0 { #{a}.ofix = 1 }")
    end
    # A record with something to do when its transaction is kept. Twice in one transaction, Rails works out what it
    # was that happened to it; here that is left to Rails.
    def enroll(c, me, action)
      return unless commit_hooks?(c)
      (@commit_models ||= {})[c] = true
      w_commit(c)
      emit "if cx.w.enrolled(#{owner(me)}) { fail cx.rt.elsewhere(\"a record with an after_commit callback changed twice in one transaction\") }"
      emit "cx.w.commits.push((#{owner(me)}, #{action}))"
    end
    def commit_hooks?(c)
      raise Unsupported.new("an after_rollback callback", c) if app_callbacks(c, :rollback).any?
      app_callbacks(c, :commit).any?
    end
    def w_commit(c)
      wfn(c, :commit, { ctx: :int }) do |me|
        run_hooks(c, :commit, :after, me, "v_ctx")
        NIL
      end
    end
    # belongs_to ..., touch: true: the time of change of the record this one belongs to, and of the one it belonged to
    # before where the key changed. Rails does it when the transaction is about to be kept; nothing here reads it sooner.
    def touch_parents(c, me, how)
      a = row(me)
      @app.model(c).reflect_on_all_associations(:belongs_to).select { _1.options[:touch] }.each do |r|
        to = r.klass.name
        names = [*(r.options[:touch].to_s unless r.options[:touch] == true), *("updated_at" if stamps(to).include?("updated_at"))].uniq
        raise Unsupported.new("touch: of #{to}, which has a lock by version", c) if lock_col(to)
        names.each { |nm| cols(to).any? { _1.name == nm && _1.type == :time } or raise Unsupported.new("touch: #{nm} of #{to}", c) }
        next if names.empty?
        fk = r.foreign_key.to_s
        one = lambda do |id|
          st = tmp
          emit "let #{st}: u64 = cx.rt.sql(#{text("UPDATE #{tq(to)} SET #{names.map { "\"#{_1}\" = ?" }.join(", ")} WHERE #{cq(to, "id")} = ?")})?"
          names.each_with_index { |_, i| emit "{ let now = cx.rt.time_bind(.Some(cx.rt.now))\ncx.rt.bind(#{st}, #{i + 1}, now) }" }
          emit "cx.rt.bind(#{st}, #{names.size + 1}, rt.int_bind(#{id}))"
          emit "cx.rt.run(#{st})?"
          emit "cx.w.wrote += 1"
        end
        emit "if #{a}.smask.any() {" if how == :saved
        if how == :saved
          emit "if #{a}.smask.has(#{bit(c, fk)}) && #{a}.prev != 0 && #{pool(c)}[(#{a}.prev - 1).to_u64()].c_#{fk} is .Some(_) {"
          one.("#{pool(c)}[(#{a}.prev - 1).to_u64()].c_#{fk}")
          emit "}"
        end
        emit "if #{a}.c_#{fk} is .Some(_) {"
        one.("#{a}.c_#{fk}")
        if belongs(c).any? { _1.name == r.name }
          emit "if #{a}.a_#{r.name} is .Some(p) {"
          names.each { |nm| emit "#{pool(to)}[p.to_u64()].c_#{nm} = .Some(cx.rt.now)" }
          emit "}"
        end
        emit "}"
        emit "}" if how == :saved
      end
    end
    # A whole number too large for its column is an error in Rails before the database sees it.
    def ranges(c, mask)
      cols(c).each do |k|
        next unless k.type == :int && k.name != "id" && !@app.enum(c, k.name) && limits(c)[k.name] == 4
        emit "if #{"#{mask}.has(#{bit(c, k.name)}) && " if mask}(match #{row(me_of(c))}.c_#{k.name} { .Some(x) => x > 2147483647 || x < 0 - 2147483648, .None => false }) { fail cx.rt.raise(.Range, #{q("#{k.name} is out of range for a column of 4 bytes")}) }"
      end
    end
    # How wide each whole number of a table is: db/schema.rb says, and the compiler's own reading of it does not keep it.
    def limits(c)
      # The file is read once, for every table in it.
      ((@app.instance_variable_get(:@limits) || @app.instance_variable_set(:@limits, begin
        found = Hash.new { |h, k| h[k] = {} }
        table = nil
        File.foreach(@app.path("db/schema.rb")) do |l|
          if (m = l.match(/^\s*create_table "([^"]+)"/)) then table = m[1]
          elsif table && (m = l.match(/^\s*t\.(integer|bigint)\s+"([^"]+)"(.*)$/)) then found[table][m[2]] = m[1] == "bigint" ? 8 : (m[3][/limit: (\d+)/, 1] || 4).to_i.then { _1 > 4 ? 8 : 4 }
          elsif table && (m = l.match(/^\s*t\.jsonb\s+"([^"]+)"/)) then found[table][m[1]] = :jsonb
          elsif table && (m = l.match(/^\s*t\.decimal\s+"([^"]+)"(.*)$/)) then found[table][m[1]] = [:decimal, m[2][/precision: (\d+)/, 1]&.to_i, m[2][/scale: (\d+)/, 1]&.to_i]
          end
        end
        found
      end)))[@app.table(c)]
    end
    def jsonb?(c, name) = limits(c)[name.to_s] == :jsonb
    def cast_of(_k) = "?"
    def bind_col(c, k, code)
      return "(match #{code} { .Some(l) => rt.Bind.Text(#{list_text(k.type[1])}(mut cx, l)), .None => rt.Bind.Null })" if k.type.is_a?(Array)
      return "rt.str_bind(#{code})" if k.type == :json || k.type == :decimal
      bind_as(k.type, code)
    end

    # ---------- removing ----------

    # `destroy`: what hangs on the record goes first, as its associations say; then its own row.
    def w_destroy(c)
      wfn(c, :destroy2, {}, :bool) do |me|
        writable!(c)
        a = row(me)
        emit "if !#{a}.saved || #{a}.gone { fail cx.rt.elsewhere(\"destroy of a record that is not in the database\") }"
        in_own_tx(me) { "#{w_destroying(c)}(mut cx, me)?" }
      end
    end
    def w_destroying(c)
      wfn(c, :destroying, {}, :bool) do |me|
        a = row(me)
        m = @app.model(c)
        # Callbacks and what hangs on the record run in the order they were written in: Rails' own stand among them.
        chain = m._destroy_callbacks.select { _1.kind == :before }
        apps = app_callbacks(c, :destroy)
        raise Unsupported.new("an around_destroy callback", c) if apps.any? { _1.kind == :around }
        deps = m.reflect_on_all_associations.select { _1.options[:dependent] && _1.macro != :belongs_to }
        left = deps.dup
        code, = lines do
          chain.each do |k|
            f = k.filter
            if f.is_a?(Proc) && f.source_location[0].end_with?("associations/builder/association.rb")
              r = left.shift or raise Unsupported.new("what hangs on a #{c}, which the compiler cannot tell apart", c)
              dependent(c, r, me)
            elsif (h = apps.find { _1.filter.equal?(f) })
              tests = h.conds.map { |cond, want| x = test_of_cond(c, cond, me); want ? x : "!(#{x})" }
              body, = lines { @fn.depth += 1; run_filter(c, f, me, "a before_destroy callback"); @fn.depth -= 1 }
              emit "if #{tests.join(" && ")} {" if tests.any?
              @fn.lines.concat(body)
              emit "}" if tests.any?
            end
          end
        end
        raise Unsupported.new("what hangs on a #{c}, which the compiler cannot tell apart", c) if left.any?
        raise Unsupported.new("belongs_to with dependent:", c) if m.reflect_on_all_associations(:belongs_to).any? { _1.options[:dependent] }
        if code.any? { _1.match?(/\)\?(?!\?)|\bfail /) }
          emit "let go = try {"
          @fn.lines.concat(code)
          emit "true } catch { rt.Raise { .. } => { if cx.rt.jump == #{ABORT} { cx.rt.jump = 0\nfalse } else { fail rt.Raise {} } } }"
          emit "if !go { return false }"
        else @fn.lines.concat(code) end
        lk = lock_col(c)
        emit "let st = cx.rt.sql(#{text("DELETE FROM #{tq(c)} WHERE #{cq(c, "id")} = ?#{" AND #{cq(c, lk)} = ?" if lk}")})?"
        emit "cx.rt.bind(st, 1, rt.int_bind(#{a}.c_id))"
        emit "cx.rt.bind(st, 2, rt.Bind.Int(#{a}.c_#{lk} ?? 0))" if lk
        emit "cx.rt.run(st)?"
        emit "if rt.w_changed(cx.rt) == 0 { fail cx.rt.raise(.Stale, #{q("Attempted to destroy a stale object: #{c}.")}) }" if lk
        emit "let gone_rows = rt.w_changed(cx.rt)"
        emit "cx.w.wrote += 1"
        emit "#{a}.gone = true"
        count_parents(c, me, :gone)
        run_hooks(c, :destroy, :after, me)
        touch_parents(c, me, :gone)
        enroll(c, me, "3")
        V.new("true", :bool)
      end
    end
    # dependent: on a has_many or has_one.
    def dependent(c, r, me)
      how = r.options[:dependent]
      # has_one_attached: a record with no file has nothing to take with it; one with a file is Rails' to destroy,
      # which also clears the file away.
      if defined?(ActiveStorage::Attachment) && r.options[:class_name].to_s == "ActiveStorage::Attachment" && r.type && @app.tables.key?("active_storage_attachments")
        st, there = tmp, tmp
        emit "let #{st}: u64 = cx.rt.sql(#{text("SELECT 1 FROM \"active_storage_attachments\" WHERE \"record_id\" = ? AND \"record_type\" = '#{r.active_record.polymorphic_name}' LIMIT 1")})?"
        emit "cx.rt.bind(#{st}, 1, rt.int_bind(#{row(me)}.c_id))"
        emit "let #{there}: bool = cx.rt.step(#{st})?"
        emit "rt.Sqlite.reset(#{st})"
        emit "if #{there} { fail cx.rt.elsewhere(\"a record with a file attached, destroyed\") }"
        return
      end
      raise Unsupported.new("dependent: :#{how} on #{r.name}, which goes through another or has rules of its own", c) if r.through_reflection? || r.scope || r.options[:primary_key] || !@app.tables.key?(r.klass.table_name)
      to = r.klass.name
      id = "#{row(me)}.c_id"
      q = hold("cx.rt.rel_where(#{rel_new(to).code}, #{text("#{cq(to, r.foreign_key)} = ?")}, [rt.int_bind(#{id})])", [:rel, to])
      q = hold("cx.rt.rel_where(#{q.code}, #{text("#{cq(to, r.type)} = ?")}, [rt.Bind.Text(#{text(r.active_record.polymorphic_name)})])", q.type) if r.type
      # has_one: the one record the association reads (LIMIT 1, as its reader asks), and only that one; Rails'
      # has_one_association#delete. Several rows that point at the owner are left but for that one.
      if r.macro == :has_one && %i[destroy delete nullify].include?(how)
        one = held(hold("#{model_fn(to, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, to]]))
        x = tmp
        emit "if #{one.code} is .Some(#{x}) {"
        by_id = hold("cx.rt.rel_where(#{rel_new(to).code}, #{text("#{cq(to, "id")} = ?")}, [rt.int_bind(#{pool(to)}[#{x}.to_u64()].c_id)])", [:rel, to])
        case how
        when :destroy
          # throw(:abort) unless target.destroyed?
          emit "if !#{w_destroy(to)}(mut cx, #{x})? { cx.rt.jump = #{ABORT}\nfail rt.Raise {} }"
        when :delete then delete_rows(by_id)
        when :nullify
          sets = ["\"#{r.foreign_key}\" = NULL", *("\"#{r.type}\" = NULL" if r.type)]
          update_rows(by_id, sets.join(", "), [])
          emit "#{pool(to)}[#{x}.to_u64()].c_#{r.foreign_key} = .None"
          emit "#{pool(to)}[#{x}.to_u64()].c_#{r.type} = .None" if r.type
        end
        emit "}"
        return
      end
      case how
      when :destroy
        rows = rows_of(q)
        i = tmp
        emit "for #{i} in 0..#{slot(arrays([:obj, to]), rows)}.len() { let _ = #{w_destroy(to)}(mut cx, #{slot(arrays([:obj, to]), rows)}[#{i}])? }"
      when :delete_all, :delete
        raise Unsupported.new("dependent: :delete on #{r.name}", c) if how == :delete && r.macro != :has_one
        delete_rows(q)
      when :nullify
        sets = ["\"#{r.foreign_key}\" = NULL", *("\"#{r.type}\" = NULL" if r.type)]
        update_rows(q, sets.join(", "), [])
      when :restrict_with_exception, :restrict_with_error
        there = hold("#{model_fn(to, :there)}(mut cx, #{q.code})?", :bool)
        if how == :restrict_with_exception
          emit "if #{there.code} { fail cx.rt.raise(.Error, #{q("Cannot delete record because of dependent #{r.name}")}) }"
        else
          word = r.macro == :has_one ? "has_one" : "has_many"
          human = @app.model(c).human_attribute_name(r.name).downcase
          msg = I18n.t("activerecord.errors.messages.restrict_dependent_destroy.#{word}", record: human, locale: t_lang, raise: true)
          emit "if #{there.code} { cx.rt.fail_on(#{owner(me)}, #{text("base")}, #{text(msg)})"
          emit "cx.rt.jump = #{ABORT}"
          emit "fail rt.Raise {} }"
        end
      else raise Unsupported.new("dependent: :#{how}", c) end
    end
    # DELETE and UPDATE of what a query finds, by its conditions. One with joins, an order or a limit is Rails'.
    def delete_rows(q)
      emit "cx.rt.writes()?"
      n = hold("rt.w_change(mut cx.rt, #{q.code}, #{text("DELETE FROM #{tq(q.type[1])}")}, [])?", :int)
      emit "cx.w.wrote += 1"
      n
    end
    # update_all with a hash, of a model with a lock by version: Rails raises the version by one with whatever else is
    # set, unless the hash names the version itself. (With SQL written out it does not.)
    def locked_too(c, names, sets)
      lk = lock_col(c) or return sets
      return sets if names.any? { _1.to_s == lk }
      sets + [%("#{lk}" = COALESCE("#{lk}", 0) + 1)]
    end
    # The words a local's hash can have for keys: those it is written out with, and those it is given afterwards by
    # `name[:word] = ...`. nil where the name is used in any other way (then nothing is known of what it holds).
    def words_of_local_hash(name)
      root = @fn.def_node or return nil
      first, later, reads, writes = nil, [], 0, 0
      ok = true
      walk = lambda do |x|
        case x
        when Prism::LocalVariableWriteNode
          if x.name == name
            writes += 1
            v = x.value
            ok &&= v.is_a?(Prism::HashNode) && v.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
            first = v.elements.map { _1.key.unescaped.to_sym } if ok
          end
        when Prism::LocalVariableReadNode then reads += 1 if x.name == name
        when Prism::CallNode
          if x.name == :[]= && x.receiver.is_a?(Prism::LocalVariableReadNode) && x.receiver.name == name
            k = x.arguments&.arguments&.first
            k.is_a?(Prism::SymbolNode) && x.arguments.arguments.size == 2 ? later << k.unescaped.to_sym : ok = false
          end
        when Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode, Prism::LocalVariableTargetNode
          ok = false if x.name == name
        end
        x.compact_child_nodes.each(&walk)
      end
      walk[root]
      # (read only where it is given a word, and once more: where it is used)
      ok && first && writes == 1 && reads == later.size + 1 ? [first, later.uniq] : nil
    end
    def update_rows(q, sets, binds)
      emit "cx.rt.writes()?"
      n = hold("rt.w_change(mut cx.rt, #{q.code}, #{text("UPDATE #{tq(q.type[1])} SET #{sets}")}, [#{binds.join(", ")}])?", :int)
      emit "cx.w.wrote += 1"
      n
    end
  end
  class Compiler
    prepend Writes
    # A block that stands where a method would: the compiler walks it like one.
    LambdaDef.class_eval { def compact_child_nodes = [lambda] } unless LambdaDef.method_defined?(:compact_child_nodes)
  end
end

module Bor
  module Writes
    # ---------- validations ----------

    SENT = "\u0001value\u0001"
    # The words of a failed validation, as Rails would find them: the app's own translations first. Worked out here,
    # as the translations are known at the build. `%{value}` stays open for the value of the request.
    def message_for(c, attr, type, options)
      m = @app.model(c)
      opts = options.reject { |k, _| %i[if unless on allow_nil allow_blank strict prepend].include?(k) }
      raise Unsupported.new("a message that is worked out for each record (#{attr})", c) if opts.values.any? { _1.respond_to?(:call) }
      base = m.allocate
      base.define_singleton_method(:read_attribute_for_validation) { |_| SENT }
      s = I18n.with_locale(t_lang) { ActiveModel::Error.generate_message(attr.to_sym, type, base, opts.dup) }
      raise Unsupported.new("a message that is not text (#{attr} #{type})", c) unless s.is_a?(String)
      s
    rescue I18n::MissingInterpolationArgument, I18n::ArgumentError => e
      raise Unsupported.new("the message for #{attr} #{type}: #{e.message[0, 60]}", c)
    end
    # A value as the text a message, a pattern or a list is asked about: the word of an enum, not its number.
    def worded_value(v)
      v = settle(v)
      return V.new("(match #{v.code} { .Some(x) => Option<rt.S>.Some(#{enum_value("x", v.type[1])}), .None => Option<rt.S>.None })", [:opt, :str]) if opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :enum
      to_text(v)
    end
    # Puts a failure on the record. `value` is what `%{value}` in a message stands for.
    def fail_with(me, attr, type, options = {}, value = nil)
      c = me.type[1]
      s = message_for(c, attr, type, options)
      human_names(c, attr)
      msg = if s.include?(SENT)
              v = value ? worded_value(value) : NIL
              nope("a message that shows a value that is #{show(v.type)}") unless %i[str safe sym int nil].include?(bare(v.type))
              settle(V.new(nil, :str, nil, s.split(SENT, -1).flat_map { [_1, v] }[0..-2].reject { _1 == "" }))
            else V.new(text(s), :str) end
      emit "cx.rt.fail_typed(#{owner(me)}, #{text(attr.to_s)}, #{msg.code}, 1, #{text(type.to_s)})"
    end

    def w_valid(c)
      wfn(c, :valid2, { ctx: :int }, :bool) do |me|
        o = owner(me)
        emit "cx.rt.forgive(#{o})"
        emit "let ctx = if v_ctx == 0 { if #{row(me)}.saved { 2 } else { 1 } } else { v_ctx }"
        emit "if !#{before(c, :validation, me, "ctx")} { return false }"
        @app.model(c)._validate_callbacks.each { |k| validation(c, k, me) }
        run_hooks(c, :validation, :after, me, "ctx")
        V.new("(cx.rt.failures(#{o}) == 0)", :bool)
      end
    end
    # Nests the conditions as Rails asks them: the next is only looked at when the one before let it through.
    def under(c, conds, on, ctx, me)
      body, = lines { @fn.depth += 1; yield; @fn.depth -= 1 }
      return if body.empty?
      tests = []
      tests << -> { on_test(on, ctx) } if on
      conds.each { |cond, want| tests << -> { x = test_of_cond(c, cond, me); want ? x : "!(#{x})" } }
      wrap = ->(i) do
        next @fn.lines.concat(body) if i == tests.size
        @fn.depth += 1
        t = tests[i].call
        emit "if #{t} {"
        wrap.(i + 1)
        emit "}"
        @fn.depth -= 1
      end
      wrap.(0)
    end
    def validation(c, k, me)
      f = k.filter
      return if f.is_a?(Symbol) && OWN.match?(f.to_s)
      conds, on = conditions_of(k, c)
      under(c, conds, on, "ctx", me) do
        case f
        when ActiveModel::EachValidator then each_validator(c, f, me)
        when Symbol, Proc
          raise Unsupported.new("a validate block of Rails' own (#{f.source_location[0][%r{[^/]+\z}]})", c) if f.is_a?(Proc) && @app.framework?(f.source_location[0])
          run_filter(c, f, me, "validate")
        else raise Unsupported.new("validates_with #{f.class}", c) end
      end
    end
    RAILS_OWN = /\AActive(Model|Record)::Validations::/
    def each_validator(c, v, me)
      kind = v.class.name.to_s.demodulize
      return own_validator(c, v, me) unless RAILS_OWN.match?(v.class.name.to_s)
      o = v.options
      raise Unsupported.new("a validation that is strict", c) if o[:strict]
      v.attributes.each do |a|
        a = a.to_s
        if kind == "PresenceValidator" && (r = @app.reflection(c, a)) && r.macro == :belongs_to && r.polymorphic? && !@app.find_def(c, a.to_sym)
          owner_there(c, r, v, me)
          next
        end
        val = attr_value(c, a, me)
        code, = lines { @fn.depth += 1; send(:"check_#{kind.underscore}", c, a, val, v, me); @fn.depth -= 1 } if respond_to?(:"check_#{kind.underscore}", true)
        raise Unsupported.new("validates with #{kind}", c) unless code
        skip = []
        skip << nil_query(val).code if o[:allow_nil] || (kind == "AcceptanceValidator" && o[:allow_nil] != false)
        skip << blank_of(val, me) if o[:allow_blank]
        skip -= ["false"]
        next if skip.include?("true")
        emit "if !(#{skip.join(" || ")}) {" if skip.any?
        @fn.lines.concat(code)
        emit "}" if skip.any?
      end
    end
    # A validator of the app's own: its validate_each, with the record, the name and the value. The validator itself
    # answers to `class` and `options`.
    def own_validator(c, v, me)
      k = v.class
      d = @app.find_def(k, :validate_each) or raise Unsupported.new("validates with #{k}", c)
      raise Unsupported.new("validates with #{k}, a validator of a gem", c) if @app.framework?(Object.const_source_location(k.name)&.first.to_s)
      o = v.options
      unused = d.node.parameters&.requireds&.[](2)&.name.to_s.start_with?("_")
      v.attributes.each do |a|
        val = begin attr_value(c, a.to_s, me) rescue (unused ? NIL : raise) end
        code, = lines { @fn.depth += 1; call_def(d, V.new("0", [:validator, k.name, o.to_h]), [me, from_ruby(a.to_sym), val], d.node, kind: :validator, mod: k, cls: nil, blk: nil); @fn.depth -= 1 }
        skip = []
        skip << nil_query(val).code if o[:allow_nil]
        skip << blank_of(val, me) if o[:allow_blank]
        skip -= ["false"]
        next if skip.include?("true")
        emit "if !(#{skip.join(" || ")}) {" if skip.any?
        @fn.lines.concat(code)
        emit "}" if skip.any?
      end
    end
    def validator_call(me, n, args, _used)
      k = Object.const_get(me.type[1])
      case n.name
      when :class then args.empty? ? V.new(nil, [:class, k]) : nil
      when :options then args.empty? ? from_ruby(me.type[2]) : nil # each use of a validator has its own
      end
    end
    # What a validation looks at: the record's own answer to the name, which the app may have written itself.
    def attr_value(c, a, me)
      v = obj_call(me, call_named(a), [], true) or raise Unsupported.new("validates :#{a}, which the compiler cannot read", c)
      v.type.is_a?(Array) && v.type[0] == :rel ? v : held(settle(v))
    end
    def blank_of(v, me)
      return blank(v) unless v.type.is_a?(Array) && v.type[0] == :rel
      emit "if cx.w.building(#{owner(me)}) { fail cx.rt.elsewhere(\"a validation of records, some of them built and not saved\") }"
      "!#{hold("#{model_fn(v.type[1], :there)}(mut cx, #{v.code})?", :bool).code}"
    end
    # belongs_to ..., polymorphic: true must exist: the row its kind and key name. The kinds are the app's models; a
    # name that is none of them is Rails' to look up.
    def owner_there(c, r, v, me)
      a = row(me)
      key, kind = r.foreign_key.to_s, r.foreign_type.to_s
      raise Unsupported.new("validates presence of #{r.name}, whose key or kind is not held", c) unless cols(c).any? { _1.name == key && _1.type == :int } && cols(c).any? { _1.name == kind && _1.type == :str }
      there = tmp
      emit "let #{there} = false"
      emit "if #{a}.c_#{key} is .Some(id) { if #{a}.c_#{kind} is .Some(kind) {"
      kinds = ActiveRecord::Base.descendants.reject(&:abstract_class?).select { |m| m.name && @app.tables.key?(m.table_name) && @app.tables[m.table_name].any? { _1.name == "id" } && (pk = m.instance_variable_get(:@primary_key); !(String === pk) || pk == "id") }
      # (One test after another, not a chain of else: an app of two hundred models nests deeper than Blood reads.)
      known = tmp
      emit "let #{known} = false"
      kinds.group_by(&:polymorphic_name).each do |word, ms|
        emit "if !#{known} && cx.rt.reads(kind, #{q(word)}) { #{known} = true\nlet st = cx.rt.sql(#{text("SELECT 1 FROM \"#{ms[0].table_name}\" WHERE \"id\" = ? LIMIT 1")})?"
        emit "rt.Sqlite.bind_int(st, 1, id)"
        emit "#{there} = cx.rt.step(st)?"
        emit "rt.Sqlite.reset(st) }"
      end
      emit "if !#{known} { fail cx.rt.elsewhere(#{q("#{r.name} of a kind that is no model with an id here")}) }"
      emit "} }"
      emit "if !#{there} {"
      fail_with(me, r.name.to_s, :blank, v.options, nil)
      emit "}"
    end
    def check_presence_validator(c, a, val, v, me)
      emit "if #{blank_of(val, me)} {"
      fail_with(me, a, :blank, v.options, val)
      emit "}"
    end
    def check_absence_validator(c, a, val, v, me)
      emit "if !(#{blank_of(val, me)}) {"
      fail_with(me, a, :present, v.options, val)
      emit "}"
    end
    LENGTHS = { is: [:wrong_length, "=="], minimum: [:too_short, ">="], maximum: [:too_long, "<="] }
    def check_length_validator(c, a, val, v, me)
      o = v.options
      t = bare(val.type)
      size = lambda do |x|
        case x.type
        when :str, :safe, :sym then "cx.rt.chars(#{x.code})"
        when :int then "cx.rt.chars(#{settle(V.new(nil, :str, nil, [x])).code})"
        else x.type.is_a?(Array) && x.type[0] == :arr ? "#{slot(arrays(x.type[1]), x)}.len().to_i64()" : raise(Unsupported.new("the length of #{a}, which is #{show(x.type)}", c)) end
      end
      isnil, n = tmp, tmp
      if val.type == :nil then emit "let #{isnil} = true\nlet #{n}: i64 = 0"
      elsif opt?(val.type)
        emit "let #{isnil} = !#{val.code}.is_some()"
        emit "let #{n}: i64 = 0"
        some(val) { |x| emit "#{n} = #{size.(x)}" }
      else emit "let #{isnil} = false\nlet #{n}: i64 = #{size.(val)}" end
      _ = t
      LENGTHS.each do |key, (type, op)|
        want = o[key] or next
        next if want == Float::INFINITY
        raise Unsupported.new("length: { #{key}: } that is worked out", c) unless want.is_a?(Integer)
        # nil is too short and of the wrong length, but never too long, unless nil is spoken of.
        lets_nil = key == :maximum && o[:allow_nil].nil? && o[:allow_blank].nil?
        emit "if #{lets_nil ? "" : "#{isnil} || "}!(#{n} #{op} #{want}) {"
        fail_with(me, a, type, o.except(:minimum, :maximum, :within, :in, :is, :too_short, :too_long, :wrong_length).merge(count: want).then { |e| o[type] && !e[:message] ? e.merge(message: o[type]) : e }, val)
        emit "}"
      end
    end
    def check_format_validator(c, a, val, v, me)
      o = v.options
      re = o[:with] || o[:without]
      raise Unsupported.new("format with a pattern that is worked out", c) unless re.is_a?(Regexp)
      s = worded_value(val)
      nope("the format of #{a}, which is #{show(s.type)}") unless %i[str safe sym int nil].include?(bare(s.type))
      t = match_test(settle(V.new(nil, :str, nil, [s])), V.new(nil, :regex, re), call_named("match?"))
      emit "if #{o[:with] ? "!(#{t.code})" : t.code} {"
      fail_with(me, a, :invalid, o.except(:with, :without, :multiline), val)
      emit "}"
    end
    def check_inclusion_validator(c, a, val, v, me) = among_list(c, a, val, v, me, true)
    def check_exclusion_validator(c, a, val, v, me) = among_list(c, a, val, v, me, false)
    def among_list(c, a, val, v, me, want)
      o = v.options
      list = o[:in] || o[:within]
      val = held(worded_value(val))
      inside = case list
               when Array then list.empty? ? "false" : "(#{list.map { |x| equal(val, from_ruby(x) || raise(Unsupported.new("a list with #{x.class} in a validation of #{a}", c)), false).code }.join(" || ")})"
               when Range
                 raise Unsupported.new("a range of #{list.begin.class} in a validation of #{a}", c) unless [list.begin, list.end].compact.all? { _1.is_a?(Numeric) }
                 x = worded_value(val)
                 if %i[int float].include?(bare(x.type))
                   y = opt?(x.type) ? tmp : x.code
                   # (an end of the range is written as the column's own kind of number)
                   raise Unsupported.new("a range with a fraction in a validation of #{a}, a whole number", c) if bare(x.type) == :int && [list.begin, list.end].compact.any? { !_1.is_a?(Integer) }
                   edge = ->(e) { bare(x.type) == :float ? from_ruby(e.to_f).code : e.to_s }
                   tests = [("#{y} >= #{edge.(list.begin)}" if list.begin), ("#{y} #{list.exclude_end? ? "<" : "<="} #{edge.(list.end)}" if list.end)].compact
                   tests = ["true"] if tests.empty?
                   opt?(x.type) ? "(match #{x.code} { .Some(#{y}) => #{tests.join(" && ")}, .None => false })" : "(#{tests.join(" && ")})"
                 else "false" end
               when Proc, Symbol
                 members = if list.is_a?(Symbol) then run_filter(c, list, me, "the list")
                           else
                             node, file = @app.lambda_node(list)
                             raise Unsupported.new("a list that uses names from outside its block", "#{file}:#{node.location.start_line}") if closed_over(list, node).any?
                             call_def(Def.new(Compiler::LambdaDef.new(:"list_#{node.location.start_line}", node), file, @app.model(c)), nil, list.arity.zero? ? [] : [me], node, kind: :module, mod: @app.model(c), cls: nil, blk: nil)
                           end
                 at = call_named("include?")
                 truth(settle(typed_call(members, at, [given(worded_value(val), at)], true) || raise(Unsupported.new("a list that is #{show(members.type)} in a validation of #{a}", c))))
               else raise Unsupported.new("inclusion in #{list.class}", c) end
      emit "if #{want ? "!(#{inside})" : inside} {"
      fail_with(me, a, want ? :inclusion : :exclusion, o.except(:in, :within), val)
      emit "}"
    end
    def check_uniqueness_validator(c, a, val, v, me)
      o = v.options
      a2, val = column_of_attr(c, a, val, me)
      q = rel_new(c)
      k = cols(c).find { _1.name == a2 } or raise Unsupported.new("uniqueness of #{a}, which is not a column", c)
      if o[:case_sensitive] == false && k.type == :str
        x = settle(val)
        q = if x.type == :nil then where(q, { a2.to_sym => x }, nil)
            else
              raise Unsupported.new("uniqueness of #{a} without regard to case, on a column that is tidied first", c) if set_fails(c, k) == "?"
              y = opt?(x.type) ? x : V.new("Option.Some(#{x.code})", [:opt, :str])
              hold("(match #{y.code} { .Some(s) => cx.rt.rel_where(#{q.code}, #{text("LOWER(#{cq(c, a2)}) = LOWER(?)")}, [rt.Bind.Text(s)]), .None => cx.rt.rel_where(#{q.code}, #{text("#{cq(c, a2)} IS NULL")}, []) })", q.type)
            end
      else q = where(q, { a2.to_sym => val }, nil) end
      Array(o[:scope]).each do |s|
        s2, sv = column_of_attr(c, s.to_s, attr_raw(c, s.to_s, me), me)
        q = where(q, { s2.to_sym => sv }, nil)
        if (r = @app.reflection(c, s.to_s)) && r.polymorphic? then q = where(q, { r.foreign_type.to_sym => attr_raw(c, r.foreign_type, me) }, nil) end
      end
      q = hold("(if #{row(me)}.saved { cx.rt.rel_where(#{q.code}, #{text("#{cq(c, "id")} != ?")}, [rt.int_bind(#{row(me)}.c_id)]) } else { #{q.code} })", q.type)
      unique_order(c, a2, o, me)
      if (cond = o[:conditions])
        node, file = @app.lambda_node(cond)
        raise Unsupported.new("uniqueness with conditions that use names from outside their block", "#{file}:#{node.location.start_line}") if closed_over(cond, node).any?
        q = call_def(Def.new(Compiler::LambdaDef.new(:"conditions_#{node.location.start_line}", node), file, @app.model(c)), q, cond.arity.zero? ? [] : [me], node, kind: :relation, mod: @app.model(c), cls: nil, blk: nil)
        raise Unsupported.new("uniqueness with conditions that give #{show(q.type)}", c) unless q.type == [:rel, c]
      end
      emit "if #{hold("#{model_fn(c, :there)}(mut cx, #{q.code})?", :bool).code} {"
      fail_with(me, a, :taken, o.except(:case_sensitive, :scope, :conditions), val)
      emit "}"
    end
    def attr_raw(c, name, me) = (k = cols(c).find { _1.name == name }) ? V.new("#{row(me)}.c_#{name}", [:opt, col_type(c, k)]) : attr_value(c, name, me)
    # The column a validation of an association stands for, and its value.
    def column_of_attr(c, a, val, me)
      r = @app.reflection(c, a)
      return [a, val] unless r && !cols(c).any? { _1.name == a }
      raise Unsupported.new("uniqueness of the association #{a}", c) unless r.macro == :belongs_to && !r.options[:primary_key]
      [r.foreign_key.to_s, attr_raw(c, r.foreign_key.to_s, me)]
    end
    COMPARE = { greater_than: ">", greater_than_or_equal_to: ">=", equal_to: "==", less_than: "<", less_than_or_equal_to: "<=", other_than: "!=" }
    def check_numericality_validator(c, a, val, v, me)
      o = v.options
      k = cols(c).find { _1.name == a } or raise Unsupported.new("numericality of #{a}, which is not a column", c)
      raise Unsupported.new("numericality of #{a}, a #{show(k.type)} column", c) unless %i[int float decimal].include?(k.type) && !@app.enum(c, a)
      raise Unsupported.new("numericality of the decimal #{a} against a number with a fraction", c) if k.type == :decimal && o.slice(*COMPARE.keys).values.any?(Float)
      raise Unsupported.new("numericality of #{a}, which the app reads in its own way", c) if @app.find_def(c, a.to_sym)
      more = o.keys - COMPARE.keys - %i[only_integer odd even allow_nil allow_blank message if unless on in]
      raise Unsupported.new("numericality with #{more.join(", ")}", c) if more.any?
      raise Unsupported.new("numericality with only_integer that is worked out", c) unless [nil, true, false].include?(o[:only_integer])
      msg = o.slice(:message)
      col = V.new("#{row(me)}.c_#{a}", [:opt, k.type])
      # What was typed decides whether it is a number at all; what the column made of it is compared.
      raw = hold("cx.rt.typed_in(#{owner(me)}, #{text(a)})", [:opt, :str])
      kind = tmp
      emit "let #{kind}: i64 = match #{raw.code} { .Some(s) => rt.w_number(cx.rt, s), .None => if #{col.code} is .Some(_) { #{k.type == :int ? 1 : 2} } else { 0 } }"
      emit "if #{kind} == 2 && #{k.type == :decimal} { if #{raw.code} is .Some(s) { if rt.w_decimal(mut cx.rt, s, 0 - 1) is .None { fail cx.rt.elsewhere(\"a number written in a way the compiler does not read\") } } }"
      emit "if #{kind} == 3 { fail cx.rt.elsewhere(\"a number written in a way the compiler does not read\") }"
      shown = hold("(match #{raw.code} { .Some(s) => .Some(s), .None => #{k.type == :int ? "(match #{col.code} { .Some(x) => .Some(rt.w_int_text(mut cx.rt, x)), .None => .None })" : k.type == :decimal ? col.code : "Option<rt.S>.None"} })", [:opt, :str])
      emit "if #{kind} == 0 {"
      fail_with(me, a, :not_a_number, msg, shown)
      if o[:only_integer]
        emit "} else if #{kind} != 1 {"
        fail_with(me, a, :not_an_integer, msg, shown)
      end
      emit "} else {"
      # Rails compares the number that was given, not what a column of whole numbers kept of it.
      emit "if #{kind} == 2 { fail cx.rt.elsewhere(\"a number with a fraction given to a column of whole numbers\") }" if k.type == :int && (o.keys & (COMPARE.keys + %i[odd even in])).any?
      x = tmp
      emit(k.type == :decimal ? "let #{x}: f64 = match #{col.code} { .Some(s) => cx.rt.cast_float(s) ?? 0.0, .None => 0.0 }" : "let #{x} = #{col.code} ?? #{zero(k.type)}")
      num = V.new(x, k.type == :decimal ? :float : k.type)
      o.each do |key, want|
        if COMPARE[key]
          w = case want
              when Integer, Float then from_ruby(want)
              when Symbol then need(settle(run_filter(c, want, me, "the number")), key)
              else raise Unsupported.new("numericality with #{key}: #{want.class}", c) end
          raise Unsupported.new("numericality compared with #{show(w.type)}", c) unless %i[int float].include?(w.type)
          raise Unsupported.new("numericality with #{key}: that is worked out, in a message", c) unless w.lit
          emit "if !(#{binary(num, COMPARE[key].to_sym, w, nil).code}) {"
          fail_with(me, a, key, msg.merge(count: want), shown)
          emit "}"
        elsif %i[odd even].include?(key) && want
          raise Unsupported.new("numericality #{key} of a #{show(k.type)}", c) unless k.type == :int
          emit "if rt.modulo(#{x}, 2) != #{key == :odd ? 1 : 0} {"
          fail_with(me, a, key, msg, shown)
          emit "}"
        elsif key == :in
          raise Unsupported.new("numericality in #{want.class}", c) unless want.is_a?(Range) && [want.begin, want.end].compact.all? { _1.is_a?(Numeric) }
          tests = [("#{x} >= #{want.begin}" if want.begin), ("#{x} #{want.exclude_end? ? "<" : "<="} #{want.end}" if want.end)].compact
          emit "if !(#{tests.empty? ? "true" : tests.join(" && ")}) {"
          fail_with(me, a, :in, msg.merge(count: want), shown)
          emit "}"
        end
      end
      emit "}"
    end
    def check_confirmation_validator(c, a, val, v, me)
      o = v.options
      name = "#{a}_confirmation"
      raise Unsupported.new("confirmation of #{a}", c) unless virtuals(c).include?(name) && o[:case_sensitive] != false
      x = worded_value(val)
      raise Unsupported.new("confirmation of #{a}, which is #{show(x.type)}", c) unless bare(x.type) == :str || x.type == :nil
      again = V.new("#{row(me)}.x_#{name}", [:opt, :str])
      emit "if #{again.code} is .Some(_) && !(#{equal(x, again, false).code}) {"
      fail_with(me, name, :confirmation, o.except(:case_sensitive).merge(attribute: @app.model(c).human_attribute_name(a)), val)
      emit "}"
    end
    def check_acceptance_validator(c, a, val, v, me)
      o = v.options
      accept = Array(o[:accept] || ["1", true])
      ok = if virtuals(c).include?(a) then (words = accept.grep(String)).empty? ? "false" : "(#{words.map { equal(val, from_ruby(_1), false).code }.join(" || ")})"
           elsif bare(val.type) == :bool then accept.include?(true) ? truth(val) : accept.include?(false) ? "!(#{truth(val)})" : "false"
           else raise Unsupported.new("acceptance of #{a}, which is #{show(val.type)}", c) end
      emit "if !#{ok} {"
      fail_with(me, a, :accepted, o.except(:accept, :allow_nil), val)
      emit "}"
    end

    # ---------- the failures of a record, as the app asks for them ----------

    def errors_call(me, n, args, used)
      c = me.type[1]
      rec = V.new(me.code, [:obj, c])
      o = owner(rec)
      case n.name
      when :add
        attr = args[0] && expr(args[0]).lit
        nope("errors.add to a name that is worked out", n) unless attr.is_a?(Symbol) || attr.is_a?(String)
        rest = args[1..]
        opts = rest.last.is_a?(Prism::KeywordHashNode) ? expr(rest.pop).lit : {}
        type = rest[0] ? expr(rest[0]) : from_ruby(:invalid)
        human_names(c, attr)
        if type.type == :sym && type.lit
          lits = opts.to_h { |k, x| [k, x.lit.nil? && x.type != :nil ? nope("errors.add with #{k}: that is worked out", n) : x.lit] }
          fail_with(rec, attr, type.lit, lits, cols(c).any? { _1.name == attr.to_s } || @app.find_def(c, attr.to_sym) ? (obj_call(rec, call_named(attr), [], true) rescue nil) : nil)
        else
          nope("errors.add with options and a text", n) if opts.any?
          msg = settle(to_text(need(type, :add)))
          nope("errors.add of #{show(msg.type)}", n) unless %i[str safe].include?(msg.type)
          emit "cx.rt.fail_typed(#{o}, #{text(attr.to_s)}, #{msg.code}, 2, #{msg.code})"
        end
        NIL
      when :[], :messages_for
        attr = expr(args[0]).lit or nope("errors[...] by a name that is worked out", n)
        list = new_list(:str)
        i = tmp
        emit "for #{i} in 0..cx.rt.failed.len() { if cx.rt.failed[#{i}].owner == #{o} && cx.rt.reads(cx.rt.failed[#{i}].attr, #{q(attr.to_s)}) { #{slot(arrays(:str), list)}.push(cx.rt.failed[#{i}].msg) } }"
        list
      when :include?, :key?, :has_key?, :added?
        return nil unless args.size == 1
        attr = expr(args[0]).lit or nope("errors.#{n.name} by a name that is worked out", n)
        V.new("cx.rt.failed_on(#{o}, #{text(attr.to_s)})", :bool)
      when :clear then emit "cx.rt.forgive(#{o})"; NIL
      when :full_messages_for
        attr = expr(args[0]).lit or nope("errors.full_messages_for a name that is worked out", n)
        list = new_list(:str)
        i = tmp
        emit "for #{i} in 0..cx.rt.failed.len() {"
        emit "if cx.rt.failed[#{i}].owner != #{o} || !cx.rt.reads(cx.rt.failed[#{i}].attr, #{q(attr.to_s)}) { continue }"
        m = error_call(V.new("cx.rt.failed[#{i}]", :error), call_named("full_message"), [], true)
        emit "#{slot(arrays(:str), list)}.push(#{m.code})"
        emit "}"
        list
      else super end
    end
    def error_call(me, n, args, used)
      return super unless n.name == :full_message
      nope("full messages in a format of the app's own", n) if ActiveModel::Error.i18n_customize_full_message
      @uses_human = true
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      emit "if !cx.rt.reads(#{me.code}.attr, \"base\") { w_human(mut cx, #{me.code}.owner, #{me.code}.attr)\ncx.rt.text.push_str(\" \") }"
      emit "cx.rt.add(#{me.code}.msg)"
      hold("cx.rt.done(#{at})", :str)
    end
    # The names of attributes as people read them, where they are not the name with its first letter made large.
    def human_names(c, attr) = ((@humans ||= {})[c] ||= {})[attr.to_s] = true
    def human_fn
      out = ["fn w_human(mut cx: Cx, owner: u64, attr: rt.S) {"]
      (@models_used || {}).each_key do |c|
        m = @app.model(c)
        names = (@app.columns(c).map(&:name) + m.reflect_on_all_associations.map { _1.name.to_s } + virtuals(c) + m.validators.flat_map { _1.attributes.map(&:to_s) } + ((@humans || {})[c] || {}).keys).uniq
        odd = names.filter_map { |a| h = I18n.with_locale(t_lang) { m.human_attribute_name(a) }; [a, h] unless h == a.tr("_", " ").sub(/\A[a-z]/) { _1.upcase } }
        next if odd.empty?
        out << "if (owner >> 32) == #{tag(c)} {"
        odd.each { |a, h| out << "if cx.rt.reads(attr, #{q(a)}) { cx.rt.text.push_str(#{q(h)})\nreturn }" }
        out << "}"
      end
      out << "human(mut cx, attr)" << "}"
    end
  end
end

module Bor
  module Writes
    # ---------- what a new record of a query starts with ----------

    # What is known here of a query: the values its plain conditions give a record made from it, and the association
    # it came from. A query that is not known is asked, when the program runs, whether it has conditions at all.
    Known = Struct.new(:attrs, :assoc, :owner)
    PURE = %i[order reorder limit offset includes preload eager_load joins left_joins left_outer_joins distinct select all load readonly strict_loading references unscope except]
    def hold(code, type)
      r = type == :node && code.start_with?("rt.w_fetch") ? (t = tmp; emit("let #{t}: u32 = #{code}"); V.new(t, :node)) : super
      (@w_rels ||= {})[r.code] = Known.new({}, nil, nil) if code == "cx.rt.rel()"
      r
    end
    def known_rel(q) = (@w_rels ||= {})[q.code]
    def where(me, opts, n, wrap = nil)
      q = super
      if (k = known_rel(me)) && q.code != me.code
        plain = wrap ? {} : opts.select { |_, v| v.is_a?(V) && v.type != :options && v.type != :range && v.type != :bounds && !(v.type.is_a?(Array) && %i[arr rel].include?(v.type[0])) && !(v.parts && v.parts[0] == :list) }
        @w_rels[q.code] = Known.new(k.attrs.merge(plain), k.assoc, k.owner)
      end
      q
    end

    # ---------- queries ----------

    def rel_call(me, n, args, used)
      c = me.type[1]
      secret_named!(c, n, args)
      case n.name
      when :new, :build then return make_record(me, n, args, nil)
      when :create then return make_record(me, n, args, :save)
      when :create! then return make_record(me, n, args, :save!)
      when :find_or_initialize_by, :find_or_create_by, :find_or_create_by!, :create_or_find_by, :create_or_find_by!, :first_or_initialize, :first_or_create, :first_or_create! then return find_or_make(me, n, args)
      when :create_with
        o = args[0] && expr(args[0])
        nope("create_with #{args[0]&.slice}", n) unless o && o.type == :options && known_rel(me)
        q = hold("cx.rt.rel_copy(#{me.code})", me.type)
        @w_rels[q.code] = Known.new(known_rel(me).attrs.merge(o.lit.transform_values { held(settle(_1)) }), known_rel(me).assoc, known_rel(me).owner)
        return q
      when :delete_all
        nope("delete_all with conditions", n) if args.any?
        return unhook(me, n) || delete_rows(me)
      when :destroy_all
        nope("destroy_all with conditions", n) if args.any?
        writable!(c, n)
        rows = rows_of(me)
        i = tmp
        emit "for #{i} in 0..#{slot(arrays([:obj, c]), rows)}.len() { let _ = #{w_destroy(c)}(mut cx, #{slot(arrays([:obj, c]), rows)}[#{i}])? }"
        return rows
      when :delete_by, :destroy_by
        o = args[0] && expr(args[0])
        nope("#{n.name} #{args[0]&.slice}", n) unless o && o.type == :options && args.size == 1
        return rel_call(where(me, o.lit, n), call_named(n.name == :delete_by ? "delete_all" : "destroy_all"), [], used)
      when :update_all then return update_all(me, n, args)
      when :insert_all, :insert_all!, :insert, :insert!, :upsert, :upsert_all then return insert_rows(me, n, args)
      when :touch_all then nope("touch_all", n)
      when :delete, :destroy
        nope("#{n.name} of several", n) unless args.size == 1 && !(v = settle(expr(args[0]))).type.then { _1.is_a?(Array) && _1[0] == :arr }
        q = hold("cx.rt.rel_where(#{me.code}, #{text("#{cq(c, "id")} = ?")}, [rt.int_bind(#{as_id(v)})])", me.type)
        return delete_rows(q) if n.name == :delete
        r = must_find(hold("#{model_fn(c, :first, "any")}(mut cx, #{q.code})?", [:opt, [:obj, c]]), c)
        emit "let _ = #{w_destroy(c)}(mut cx, #{r.code})?"
        return r
      when :update, :update!
        if args.size == 2
          r = rel_call(me, call_named("find"), [args[0]], true)
          return obj_call(r, n, [args[1]], used)
        end
      when :lock then nope("lock: rows held for the length of a transaction", n)
      end
      r = super
      if r && r.type == me.type && r.code != me.code && !known_rel(r) && (k = known_rel(me)) && (PURE.include?(n.name) || n.name == :where)
        @w_rels[r.code] = Known.new(k.attrs, k.assoc, k.owner)
      end
      r
    end
    # Work for later, mail and broadcasts are not done by compiled code: the branch they stand in is Rails' to run,
    # with whatever it wrote before taken back first.
    def later!(what, n)
      why = "#{what}: work for later is Rails' to start, so Rails answers this branch (#{@fn.file}:#{n.location.start_line})"
      (@left ||= {})[why] = true
      note(:left, why)
      emit "if true { fail cx.rt.elsewhere(#{q(why)}) }"
      V.new("0", :never)
    end
    def class_call(me, n, args, used)
      k = me.type[1]
      if k.is_a?(Class)
        return later!("#{App.name_of(k)}.#{n.name}, a job", n) if defined?(ActiveJob::Base) && k <= ActiveJob::Base && !@app.find_def(k, n.name, singleton: true)
        return later!("#{App.name_of(k)}.#{n.name}, mail", n) if defined?(ActionMailer::Base) && k <= ActionMailer::Base
      end
      return V.new("0", :caster, k) if n.name == :new && args.empty? && [ActiveModel::Type::Boolean, ActiveModel::Type::Integer].include?(k)
      return later!("#{App.name_of(k)}.#{n.name}, a broadcast", n) if k.is_a?(Module) && n.name.start_with?("broadcast_") && App.name_of(k).to_s.start_with?("Turbo::")
      if k.is_a?(Class) && k <= ActiveRecord::Base
        secret_named!(App.name_of(k), n, args) if App.name_of(k) && !k.abstract_class?
        return in_transaction(n) if n.name == :transaction
        return rel_call(hold("cx.rt.rel()", [:rel, k.name]), n, args, used) if @app.model?(k) && %i[new create create!].include?(n.name)
      end
      super
    end

    # ActiveModel::Type::Boolean.new.cast(params[:on]): as a column of that kind would read it.
    def caster_call(me, n, args, _used)
      return nil unless %i[cast deserialize].include?(n.name) && args.size == 1
      v = settle(expr(args[0]))
      what = me.lit == ActiveModel::Type::Boolean ? :bool : :int
      return v if bare(v.type) == what
      return NIL if v.type == :nil
      nope("#{me.lit}.cast of #{show(v.type)}", n) unless %i[str safe].include?(bare(v.type))
      hold(opt?(v.type) ? "cx.rt.cast_#{what}_opt(#{v.code})" : "cx.rt.cast_#{what}(#{v.code})", [:opt, what])
    end
    # delete_all on an association is not DELETE unless the association says so.
    def unhook(me, n)
      k = known_rel(me) or return
      r = k.assoc or return
      how = r.options[:dependent]
      return if %i[delete_all destroy].include?(how)
      nope("delete_all on #{r.name}, dependent: #{how.inspect}", n) unless how.nil? || how == :nullify
      nope("delete_all on #{r.name}, an association of several kinds", n) if r.type
      emit "if cx.w.building(#{owner(k.owner)}) { fail cx.rt.elsewhere(\"delete_all on an association with new records built on it\") }"
      update_rows(me, "\"#{r.foreign_key}\" = NULL", [])
    end

    # Model.new, relation.build, association.create!: a new record with what the query gives it, then what the call
    # gives it, then its block; an association's own values come last, as Rails sets them.
    def make_record(me, n, args, how, given = nil)
      c = me.type[1]
      how ? writable!(c, n) : makeable!(c, n)
      k = known_rel(me)
      nope("#{n.name} of several records at once", n) if args[0].is_a?(Prism::ArrayNode)
      nope("#{n.name} with #{args.size} arguments", n) if args.size > 1
      r = hold("#{model_fn(c, :blank)}(mut cx)", [:obj, c])
      told_maker(k&.assoc, r)
      if k.nil?
        emit "if cx.rt.rels[#{me.code}.to_u64()].cond.len() > 0 || cx.rt.rels[#{me.code}.to_u64()].joins.len() > 0 { fail cx.rt.elsewhere(\"a record made from a query whose conditions are not known here\") }"
      elsif k.assoc
        emit "if !#{row(k.owner)}.saved { fail cx.rt.elsewhere(\"a record built on one that is not saved\") }"
      else k.attrs.each { |name, v| set_attr(r, name, v, n) } end
      if given then given.each { |name, v| set_attr(r, name, v, n) }
      elsif args[0] then assign(r, args[0]) end
      k.attrs.each { |name, v| set_attr(r, name, v, n) } if k&.assoc
      call_block(blk_of(n.block), [r]) if n.block
      initialized(c, r)
      if k&.assoc && how.nil?
        @taints or (@taints = true; @changed = true)
        emit "cx.w.built.push((#{owner(k.owner)}, #{owner(r)}))"
        emit "cx.w.tainted.push(#{me.code})"
      end
      case how
      when :save then emit "let _ = #{w_save(c)}(mut cx, #{r.code}, true, 0)?"
      when :save! then invalid!(r, hold("#{w_save(c)}(mut cx, #{r.code}, true, 0)?", :bool))
      end
      r
    end
    # RecordInvalid, with the message Rails gives it.
    def invalid!(me, ok)
      code, = lines do
        list = errors_call(V.new(me.code, [:errors, me.type[1]]), call_named("full_messages"), [], true)
        sep = Prism.parse("x.join(', ')").value.statements.body[0]
        all = settle(typed_call(list, sep, sep.arguments.arguments, true))
        words = I18n.with_locale(t_lang) { I18n.t("activerecord.errors.messages.record_invalid", errors: SENT) }
        msg = settle(V.new(nil, :str, nil, words.split(SENT, -1).flat_map { [_1, all] }[0..-2].reject { _1 == "" }))
        emit "cx.rt.app_err = #{error_id(ActiveRecord::RecordInvalid)}"
        emit "fail cx.rt.raise(.RecordInvalid, cx.rt.owned(#{msg.code}))"
      end
      emit "if !#{ok.code} {"
      @fn.lines.concat(code)
      emit "}"
      me
    end

    # find_or_create_by and its kin: what is found, or a new record with the same values.
    def find_or_make(me, n, args)
      c = me.type[1]
      first = n.name.to_s.start_with?("first_or")
      o = args[0] && expr(args[0])
      nope("#{n.name} #{args[0]&.slice}", n) unless args.size <= 1 && (o.nil? ? first : o.type == :options && o.lit.values.none? { maybe(_1) })
      given = (o ? o.lit : {}).transform_values { |v| v.type == :options || (v.parts && v.parts[0] == :list) ? v : held(settle(v)) }
      how = { find_or_initialize_by: nil, first_or_initialize: nil, find_or_create_by: :save, first_or_create: :save, create_or_find_by: :save }.fetch(n.name, :save!)
      find = -> { first ? rel_call(me, call_named("first"), [], true) : hold("#{model_fn(c, :first, "any")}(mut cx, #{where(me, given, n).code})?", [:opt, [:obj, c]]) }
      r = tmp
      emit "let #{r}: u32 = 0"
      if n.name.to_s.start_with?("create_or_find")
        # The row that is in the way is the answer. With Rails behind, a refused write has ended the transaction, and
        # Rails finds the row itself.
        code, made = lines { make_record(me, n, [], how, given) }
        emit "let made#{r} = try {"
        @fn.lines.concat(code)
        emit "#{r} = #{made.code}"
        emit "true } catch { rt.Raise { .. } => { if cx.rt.jump == 0 && cx.rt.err is .Database && rt.w_taken(cx.rt) { cx.rt.err = .None\nfalse } else { fail rt.Raise {} } } }"
        emit "if !made#{r} {"
        emit "#{r} = #{must_find(find.(), c).code}"
        emit "}"
        return V.new(r, [:obj, c])
      end
      found = find.()
      code, made = lines { @fn.depth += 1; x = make_record(me, n, first && args[0] ? args : [], how, first ? nil : given); @fn.depth -= 1; x }
      emit "if #{found.code} is .Some(x) { #{r} = x } else {"
      @fn.lines.concat(code)
      emit "#{r} = #{made.code}"
      emit "}"
      V.new(r, [:obj, c])
    end

    # update_all(views: 0), update_all("views = views + 1"): no callbacks, no validations, no time of change.
    def update_all(me, n, args)
      c = me.type[1]
      nope("update_all #{args.map(&:slice).join(", ")}", n) unless args.size == 1
      a = expr(args[0])
      if a.type == :options
        write = lambda do |pairs|
          sets, binds = [], []
          pairs.each do |name, v|
            nope("update_all of #{name}, which is worked out by the database", n) if v.type == :sql
            k = cols(c).find { _1.name == name.to_s && !_1.type.is_a?(Array) } or nope("update_all of #{name}, which is not a plain column of #{c}", n)
            x = for_column(c, k, settle(v), n)
            x = held(coerce(x, [:opt, col_type(c, k)], n))
            nope("update_all of #{name}, which is tidied first", n) if set_fails(c, k) == "?"
            sets << "\"#{k.name}\" = #{cast_of(k)}"
            binds << bind(x)
          end
          update_rows(me, locked_too(c, pairs.keys, sets).join(", "), binds)
        end
        # A column set on one path only (`changes[:strike] = true if strike`): the statement with it where it is
        # set and without it where it is not, so that the column is left alone there.
        sometimes = a.lit.select { |_, v| v.is_a?(V) && maybe(v) }
        return write.(a.lit) if sometimes.empty?
        nope("update_all of #{sometimes.size} columns that are each set on one path only", n) if sometimes.size > 2
        me = held(me)
        count = tmp
        emit "let #{count}: i64 = 0"
        [true, false].repeated_permutation(sometimes.size).each do |with|
          on = sometimes.keys.zip(with).to_h
          pairs = a.lit.reject { |k, _| on[k] == false }.transform_values { |v| maybe(v) ? V.new(v.code, v.type, v.lit, v.parts) : v }
          code, done = lines { @fn.depth += 1; r = write.(pairs); @fn.depth -= 1; r }
          emit "if #{sometimes.map { |k, v| on[k] ? "(#{maybe(v)})" : "!(#{maybe(v)})" }.join(" && ")} {"
          @fn.lines.concat(code)
          emit "#{count} = #{done.code}"
          emit "}"
        end
        return V.new(count, :int)
      end
      # A hash of the program under a local name, written out once with words for keys and given more words since
      # (`changes[:strike] = true if strike`), and used for nothing else: every column it can name is known, and
      # which of the later ones it holds is asked when the program runs. Each gets the statement of its own.
      if hash?(a.type) && a.type[1] == :sym && args[0].is_a?(Prism::LocalVariableReadNode) && (names = words_of_local_hash(args[0].name))
        first, later = names
        later -= first
        nope("update_all of #{later.size} columns that are each set on one path only", n) if later.size > 2
        h, me = held(settle(a)), held(me)
        at = (first + later).to_h { |name| [name, hold(hash_at(h, from_ruby(name)), :int)] }
        write = lambda do |some|
          sets, binds = [], []
          some.each do |name|
            k = cols(c).find { _1.name == name.to_s && !_1.type.is_a?(Array) } or nope("update_all of #{name}, which is not a plain column of #{c}", n)
            nope("update_all of #{name}, which is tidied first", n) if set_fails(c, k) == "?"
            emit "if #{at[name].code} < 0 { fail cx.rt.elsewhere(#{q("update_all of a hash that has lost #{name}")}) }"
            # (update_all writes a number into an enum's column as it is: `status: statuses.fetch(:hidden)`)
            x = fan(V.new("#{hvals(h)}[#{at[name].code}.to_u64()]", h.type[2])) do |one|
              t = col_type(c, k)
              coerce(t.is_a?(Array) && one.type == :int ? V.new(one.code, t) : for_column(c, k, one, n), [:opt, t], n)
            end
            sets << "\"#{k.name}\" = #{cast_of(k)}"
            # (as a save binds the column: a JSON value, a decimal or a list goes in as its text)
            binds << bind_col(c, k, held(coerce(x, [:opt, col_type(c, k)], n)).code)
          end
          update_rows(me, locked_too(c, some, sets).join(", "), binds)
        end
        return write.(first) if later.empty?
        count = tmp
        emit "let #{count}: i64 = 0"
        [true, false].repeated_permutation(later.size).each do |with|
          on = later.zip(with).to_h
          code, done = lines { @fn.depth += 1; r = write.(first + later.select { on[_1] }); @fn.depth -= 1; r }
          emit "if #{later.map { |name| "#{at[name].code} #{on[name] ? ">=" : "<"} 0" }.join(" && ")} {"
          @fn.lines.concat(code)
          emit "#{count} = #{done.code}"
          emit "}"
        end
        return V.new(count, :int)
      end
      nope("update_all with #{a.lit.is_a?(String) ? "SQL" : show(a.type)} that is worked out", n) unless a.lit.is_a?(String)
      update_rows(me, a.lit, [])
    end
    def insert_rows(me, n, args) = nope("`#{n.name}`: rows written past the model", n)

    # ---------- a transaction of the app's ----------

    # transaction do ... end. What it wrote is kept when the block ends or is left by return, next or break; an error
    # takes it back. With Rails behind, an error there is Rails' to meet, from the start of the request.
    # In place of relations.rb's: requires_new too.
    def in_transaction(n)
      opts = n.arguments ? (n.arguments.arguments.size == 1 && n.arguments.arguments[0].is_a?(Prism::KeywordHashNode) ? expr(n.arguments.arguments[0]).lit : nope("transaction with these arguments", n)) : {}
      nope("transaction without a block", n) if n.block.nil?
      nope("transaction with #{(opts.keys - [:requires_new]).join(", ")}", n) if (opts.keys - [:requires_new]).any?
      fresh = opts[:requires_new] && (opts[:requires_new].lit == true || nope("requires_new that is worked out", n))
      x = tmp
      back = error_id(ActiveRecord::Rollback)
      @uses_commits = true
      emit "cx.rt.writes()?"
      emit "let mine#{x} = cx.rt.begin_tx()?"
      emit "let d#{x} = cx.w.depth"
      emit "let c#{x} = cx.w.commits.len()"
      emit "let n#{x} = cx.w.wrote"
      emit "cx.w.depth = d#{x} + 1"
      emit "if !mine#{x} { rt.w_mark(mut cx.rt, d#{x})? }" if fresh
      code, v = lines { yield if block_given?; settle(call_block(blk_of(n.block), [])) }
      r = nil
      unless %i[nil never].include?(v.type)
        r = tmp
        emit "let #{r}: #{blood(v.type)} = #{zero(v.type)}"
      end
      emit "try {"
      @fn.lines.concat(code)
      emit "#{r} = #{v.code}" if r
      emit "} catch { rt.Raise { .. } => {"
      emit "cx.w.depth = d#{x}"
      emit "if cx.rt.jump != 0 {"
      emit "cx.rt.end_tx(mine#{x})?"
      emit "if d#{x} == 0 { w_commits(mut cx)? }"
      emit "fail rt.Raise {}"
      emit "}"
      emit "cx.w.commits.truncate(c#{x})"
      # ActiveRecord::Rollback ends the block quietly. Nested in another transaction it takes nothing back.
      emit "if cx.rt.app_err == #{back} {"
      emit "if cx.w.wrote != n#{x} && (d#{x} == 0#{" || true" if fresh}) { if mine#{x} { cx.rt.undo_tx() } else#{" if !mine#{x} && !cx.rt.whole { rt.w_back(mut cx.rt, d#{x})? } else" if fresh} { fail cx.rt.elsewhere(\"a transaction that is taken back\") } } else { cx.rt.end_tx(mine#{x})? }"
      emit "fail cx.rt.elsewhere(\"the value of a transaction that was taken back\")" if r
      emit "cx.rt.err = .None"
      emit "cx.rt.app_err = 0"
      emit "} else {"
      emit "if !mine#{x} && !cx.rt.whole { rt.w_back(mut cx.rt, d#{x})? }" if fresh
      # With Rails behind the error becomes Rails' to meet: no rescue of the app may take it for its own.
      emit "if cx.rt.whole { cx.rt.app_err = 0 }"
      emit "cx.rt.broke(mine#{x})?"
      emit "fail rt.Raise {}"
      emit "}"
      emit "} }"
      emit "cx.w.depth = d#{x}"
      emit "if cx.rt.in_tx { cx.rt.end_tx(mine#{x})? }"
      emit "if d#{x} == 0 { w_commits(mut cx)? }"
      r ? V.new(r, v.type) : v.type == :never ? v : NIL
    end

    # ---------- records ----------

    DIRTY = [[/\A(\w+)_changed\?\z/, :changed], [/\Awill_save_change_to_(\w+)\?\z/, :changed], [/\Asaved_change_to_(\w+)\?\z/, :saved], [/\A(\w+)_previously_changed\?\z/, :saved],
             [/\A(\w+)_was\z/, :was], [/\A(\w+)_in_database\z/, :was], [/\A(\w+)_before_last_save\z/, :before], [/\A(\w+)_previously_was\z/, :before]]
    def obj_call(me, n, args, used)
      c = me.type[1]
      name = n.name.to_s
      a = row(me = held(me))
      own = @app.find_def(c, n.name)
      nope("#{name}, which #{c} keeps encrypted", n) if !own && encrypted?(c, name.chomp("=").chomp("?"))
      # The whole record as Rails gives it has the readable values, which only Rails can make.
      nope("#{name} of #{c}, which keeps a column encrypted", n) if !own && WHOLE.include?(name) && secrets_of(c).any?
      secret_named!(c, n, args)
      # saved_change_to_title, title_previous_change: [what it was, what it is], or nothing where it did not change.
      if args.empty? && !own && (m = name.match(/\Asaved_change_to_(\w+)\z/) || name.match(/\A(\w+)_previous_change\z/)) && cols(c).any? { _1.name == m[1] }
        call = ->(x) { settle(obj_call(me, call_named(x), [], true) || nope("`#{x}` of #{c}", n)) }
        on = call.("saved_change_to_#{m[1]}?")
        pair = tuple([held(call.("#{m[1]}_before_last_save")), held(call.(m[1]))])
        return hold("(if #{on.code} { Option.Some(#{pair.code}) } else { .None })", opt(pair.type))
      end
      case name
      # clear_attribute_changes([:a, :b]): what these hold now is what they are taken to have held all along.
      when "clear_attribute_changes"
        names = args.size == 1 && !n.block ? expr(args[0]) : nil
        list = names && names.parts && names.parts[0] == :list ? names.parts[1].map(&:lit) : names&.lit
        nope("clear_attribute_changes of names that are worked out", n) unless list.is_a?(Array) && list.all? { _1.is_a?(Symbol) || _1.is_a?(String) }
        list.each do |k|
          col = cols(c).find { _1.name == k.to_s } or nope("clear_attribute_changes of #{k}, which the compiler holds no column for", n)
          nope("clear_attribute_changes of #{k}, a list", n) if list_cols(c).include?(col)
          emit "if #{a}.was != 0 { #{pool(c)}[(#{a}.was - 1).to_u64()].c_#{col.name} = #{a}.c_#{col.name} }"
          emit "#{a}.mask = #{a}.mask.without(#{bit(c, col.name)})"
        end
        return NIL
      when "save", "save!"
        o = args[0] ? expr(args[0]).lit : {}
        nope("#{name} with #{(o.keys - %i[validate context]).join(", ")}", n) if !o.is_a?(Hash) || (o.keys - %i[validate context]).any? || args.size > 1
        check = o[:validate] ? truth(settle(o[:validate])) : "true"
        ctx = o[:context] ? context_id(o[:context].lit || nope("a validation context that is worked out", n)) : 0
        ok = hold("#{w_save(c)}(mut cx, #{me.code}, #{check}, #{ctx})?", :bool)
        return name == "save" ? ok : invalid!(me, ok)
      when "valid?", "validate", "invalid?", "validate!"
        ctx = args[0] ? context_id(expr(args[0]).lit || nope("a validation context that is worked out", n)) : 0
        ok = hold("#{w_valid(c)}(mut cx, #{me.code}, #{ctx})?", :bool)
        return name == "invalid?" ? V.new("!#{ok.code}", :bool) : name == "validate!" ? invalid!(me, ok) : ok
      when "update", "update!"
        nope("#{name} with #{args.size} arguments", n) unless args.size == 1
        assign(me, args[0])
        ok = hold("#{w_save(c)}(mut cx, #{me.code}, true, 0)?", :bool)
        return name == "update" ? ok : invalid!(me, ok)
      when "assign_attributes", "attributes="
        assign(me, args[0])
        return NIL
      when "update_attribute", "update_attribute!"
        k = expr(args[0]).lit or nope("update_attribute of a name that is worked out", n)
        set_attr(me, k, expr(args[1]), n)
        ok = hold("#{w_save(c)}(mut cx, #{me.code}, false, 0)?", :bool)
        emit "if !#{ok.code} { fail cx.rt.raise(.Error, \"Failed to save the record\") }" if name.end_with?("!")
        return ok
      when "update_column", "update_columns" then return update_columns(me, n, args)
      when "increment!", "decrement!", "increment", "decrement"
        unlocked!(c, name, n) if name.end_with?("!")
        return step(me, n, args)
      when "toggle", "toggle!"
        k = cols(c).find { _1.name == expr(args[0]).lit.to_s && _1.type == :bool } or nope("#{name} of #{args[0]&.slice}", n)
        writable!(c, n)
        emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, .Some(!(#{a}.c_#{k.name} ?? false)))"
        return me if name == "toggle"
        return hold("#{w_save(c)}(mut cx, #{me.code}, false, 0)?", :bool)
      when "touch"
        unlocked!(c, name, n)
        return touch(me, n, args)
      when "destroy", "destroy!"
        nope("#{name} with arguments", n) if args.any?
        ok = hold("#{w_destroy(c)}(mut cx, #{me.code})?", :bool)
        # The record when it went, and false when a callback kept it.
        return hold("(if #{ok.code} { Option<u32>.Some(#{me.code}) } else { .None })", [:destroyed, c]) if name == "destroy"
        emit "if !#{ok.code} { cx.rt.app_err = #{error_id(ActiveRecord::RecordNotDestroyed)}\nfail cx.rt.raise(.Error, \"Failed to destroy #{c} with id=${#{a}.c_id ?? 0}\") }"
        return me
      when "delete"
        writable!(c, n)
        unlocked!(c, name, n)
        emit "if #{a}.saved && !#{a}.gone { cx.rt.writes()?"
        emit "let st = cx.rt.sql(#{text("DELETE FROM #{tq(c)} WHERE #{cq(c, "id")} = ?")})?"
        emit "cx.rt.bind(st, 1, rt.int_bind(#{a}.c_id))"
        emit "cx.rt.run(st)?"
        emit "cx.w.wrote += 1 }"
        emit "#{a}.gone = true"
        return me
      when "has_attribute?"
        if args.size == 1 && !own
          k = settle(expr(args[0]))
          known = @app.columns(c).map(&:name) - @app.model(c).ignored_columns
          return from_ruby(known.include?(k.lit.to_s)) if k.lit
          return V.new("(#{known.map { "cx.rt.reads(#{k.code}, #{q(_1)})" }.join(" || ")})", :bool) if %i[str sym].include?(k.type)
        end
      # Files given to a record in this request: none, as compiled code gives none.
      when "attachment_changes" then return V.new(nil, :options, {}) if args.empty? && !own && @app.model(c).respond_to?(:attachment_reflections)
      when "destroyed?" then return V.new("#{a}.gone", :bool)
      when "persisted?" then return V.new("(#{a}.saved && !#{a}.gone)", :bool)
      when "new_record?" then return V.new("!#{a}.saved", :bool)
      when "previously_new_record?" then return V.new("#{a}.born", :bool)
      when "changed?", "has_changes_to_save?" then return V.new("#{dirty(me).code}.any()", :bool) if args.empty? && !own
      when "saved_changes?" then return V.new("#{a}.smask.any()", :bool) if args.empty? && !own
      when "saved_changes" then return changes_of(me, "#{a}.smask", "prev") if args.empty? && !own
      when "changes", "changes_to_save" then return changes_of(me, dirty(me).code, "was") if args.empty? && !own
      when /\Abroadcast_/ then return later!("#{c}##{name}, a broadcast", n) if !own && defined?(Turbo::Broadcastable) && Turbo::Broadcastable.method_defined?(n.name) && !cols(c).any? { _1.name == name }
      when "lock!" then return lock_row(me, n) if args.empty?
      when "with_lock"
        nope("with_lock with arguments", n) if args.any?
        return in_transaction(n) { lock_row(me, n) }
      when "[]", "read_attribute", "_read_attribute"
        k = args.size == 1 && cols(c).find { _1.name == expr(args[0]).lit.to_s }
        return V.new("#{a}.c_#{k.name}", [:opt, col_type(c, k)]) if k
      when "[]=", "write_attribute", "_write_attribute"
        k = args.size == 2 && cols(c).find { _1.name == expr(args[0]).lit.to_s } or nope("#{name} of #{args[0]&.slice}", n)
        return column_set(me, k, expr(args[1]), n)
      end
      sides = args.size == 1 && args[0].is_a?(Prism::KeywordHashNode) && args[0].elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && %w[from to].include?(_1.key.unescaped) } && name.end_with?("?")
      if sides && !own
        DIRTY.each do |re, what|
          m = name.match(re) or next
          k = cols(c).find { _1.name == m[1] } or next
          next unless %i[changed saved].include?(what)
          t = [:opt, col_type(c, k)]
          now = V.new("#{a}.c_#{k.name}", t)
          at = what == :changed ? "was" : "prev"
          old = hold("(if #{a}.#{at} != 0 { #{pool(c)}[(#{a}.#{at} - 1).to_u64()].c_#{k.name} } else { #{a}.c_#{k.name} })", t)
          base = what == :changed ? changed?(me, k.name).code : "(#{a}.smask.has(#{bit(c, k.name)}))"
          same_as = ->(x, node) { w = settle(expr(node)); w = from_ruby(w.lit.to_s) if w.lit.is_a?(Symbol); equal(held(worded_value(x)), w, false).code }
          tests = args[0].elements.map { |e| e.key.unescaped == "to" ? same_as.(now, e.value) : same_as.(old, e.value) }
          return V.new("(#{[base, *tests].join(" && ")})", :bool)
        end
      end
      if args.empty? && !own
        DIRTY.each do |re, what|
          m = name.match(re) or next
          k = cols(c).find { _1.name == m[1] } or next
          b = bit(c, k.name)
          t = [:opt, col_type(c, k)]
          return case what
                 when :changed then changed?(me, k.name)
                 when :saved then V.new("(#{a}.smask.has(#{b}))", :bool)
                 when :was then hold("(if #{a}.was != 0 { #{pool(c)}[(#{a}.was - 1).to_u64()].c_#{k.name} } else { #{a}.c_#{k.name} })", t)
                 when :before then hold("(if #{a}.prev != 0 { #{pool(c)}[(#{a}.prev - 1).to_u64()].c_#{k.name} } else { #{a}.c_#{k.name} })", t)
                 end
        end
        return V.new("#{a}.x_#{name}", [:opt, :str]) if virtuals(c).include?(name)
      end
      if name.end_with?("=") && args.size == 1 && !%w[== != <= >= ===].include?(name)
        v = expr(args[0])
        set_attr(me, name.chomp("="), v, n)
        return v
      end
      if args.empty? && !own && (jk = cols(c).find { _1.name == name && _1.type == :json }) && pg? && jsonb?(c, name)
        emit "if #{a}.jset.has(#{bit(c, name)}) { fail cx.rt.elsewhere(#{q("#{name}, read after it was given a value in the same request")}) }"
      end
      # A reader the app wrote over a column is the app's to answer; inside it, the column itself is meant.
      if own && args.empty? && cols(c).any? { _1.name == name } && !(@fn.def_node.equal?(own.node))
        return call_def(own, me, [], n, kind: :model, mod: @app.model(c))
      end
      if (m = name.match(/\A(build|create)_(\w+?)(!?)\z/)) && (r = @app.reflection(c, m[2])) && !own
        return build_one(me, r, n, args, m[1] == "build" ? nil : m[3] == "!" ? :save! : :save)
      end
      r = super
      # A query that is an association of a record: what is built on it belongs to the record.
      if r && args.empty? && r.type.is_a?(Array) && r.type[0] == :rel && (ref = @app.reflection(c, name)) && !own
        plain = ref.macro == :has_many && !ref.through_reflection? && ref.scope.nil? && !ref.options[:primary_key]
        @w_rels[r.code] = Known.new(plain ? { ref.foreign_key.to_sym => V.new("#{a}.c_id", [:opt, :int]), **(ref.type ? { ref.type.to_sym => from_ruby(ref.active_record.polymorphic_name) } : {}) } : nil, ref, me) if plain
        @w_rels.delete(r.code) unless plain
        emit "if cx.w.building(#{owner(me)}) { cx.w.tainted.push(#{r.code}) }" if @taints
      elsif r && args.empty? && @taints && (ref = @app.reflection(c, name)) && ref.macro == :has_one && !own
        emit "if cx.w.building(#{owner(me)}) { fail cx.rt.elsewhere(\"an association read after a record was built on it\") }"
      end
      r
    end
    # request.raw_post and request.content_length: the body as it was sent, for a webhook that checks its signature.
    def request_call(me, n, args, used)
      return super unless args.empty? && %i[raw_post content_length content_type].include?(n.name)
      if n.name == :content_type # the header as it came, or nil when there is none or it is empty
        (@headers ||= {})["content-type"] = true
        h = hold("cx.rt.header(\"content-type\")", [:opt, :str])
        return hold("(if #{h.code} is .Some(t) && t.len() > 0 { #{h.code} } else { .None })", [:opt, :str])
      end
      if n.name == :content_length
        (@headers ||= {})["(length)"] = true
        return hold("(cx.rt.cast_int_opt(cx.rt.header(\"(length)\")) ?? 0)", :int)
      end
      (@headers ||= {})["(body)"] = true
      # In Ruby the body is a text of bytes: one with a letter beyond ASCII counts and joins otherwise, and is Rails'.
      hold("(cx.rt.header(\"(body)\") ?? fail cx.rt.elsewhere(\"a body with bytes beyond ASCII\"))", :str)
    end
    # where("data ? 'key'"): a question mark in written SQL with no values is the SQL's own (the jsonb operator), and
    # goes to PostgreSQL marked as such, so that it is not taken for the place of a value.
    def where_sql(me, sql, more, n, no = false)
      return super unless pg? && more.empty? && sql.include?("?")
      quote = nil
      kept = sql.each_char.map do |ch|
        if quote then quote = nil if ch == quote
        elsif ch == "'" || ch == '"' then quote = ch
        elsif ch == "?" then next "\u0002" end
        ch
      end.join
      r = super(me, kept, more, n, no)
      r
    end
    def text(s) = s.to_s.include?("\u0002") ? super(s.to_s.gsub("\u0002", "\\?")) : super
    # redirect_back_or_to(path), redirect_back(fallback_location: path): to the page the browser came from when that
    # is a page of this site, else to the path. Another site's address, or one Rails would have to take apart, is
    # Rails' to judge.
    def do_redirect_back_or_to(n, args) = back_or(n, args[0], args[1..])
    def do_redirect_back(n, args)
      o = args.last.is_a?(Prism::KeywordHashNode) ? args.last.elements : []
      to = o.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "fallback_location" } or nope("redirect_back without fallback_location:", n)
      back_or(n, to.value, args, skip: "fallback_location")
    end
    def back_or(n, to, rest, skip: nil)
      els = rest.last.is_a?(Prism::KeywordHashNode) ? rest.last.elements.reject { _1.is_a?(Prism::AssocNode) && _1.key.respond_to?(:unescaped) && _1.key.unescaped == skip } : []
      # `(ok ? :notice : :alert) => text`: one of two words by a name that is only read, each in its own arm.
      two = nil
      o = els.to_h do |e|
        if e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) then [e.key.unescaped.to_sym, expr(e.value)]
        elsif e.is_a?(Prism::AssocNode) && two.nil? && (words = two_words(e.key))
          two = [*words, held(settle(expr(e.value)))]
          [:"\0two", nil]
        else nope("redirect back with these options", n) end
      end
      o.delete(:"\0two")
      nope("redirect back with #{(o.keys - %i[notice alert status]).join(", ")}", n) if (o.keys - %i[notice alert status]).any? || rest.size > (rest.last.is_a?(Prism::KeywordHashNode) ? 1 : 0)
      if two
        test, a, b, v = two
        nope("redirect back with #{([a, b] - %i[notice alert]).join(", ")}", n) unless ([a, b] - %i[notice alert]).empty?
        c = hold(truth(settle(expr(test))), :bool).code
        yes, = lines { @fn.depth += 1; back_with(n, to, o.merge(a => v)); @fn.depth -= 1 }
        no, = lines { @fn.depth += 1; back_with(n, to, o.merge(b => v)); @fn.depth -= 1 }
        emit "if #{c} {"
        @fn.lines.concat(yes)
        emit "} else {"
        @fn.lines.concat(no)
        emit "}"
        return V.new("true", :bool)
      end
      back_with(n, to, o)
    end
    # The test and the two words of `(test ? :one : :other)`, where the test is a name that is only read.
    def two_words(x)
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      return nil unless x.is_a?(Prism::IfNode)
      other = x.respond_to?(:subsequent) ? x.subsequent : x.consequent
      t = x.predicate
      plain = t.is_a?(Prism::LocalVariableReadNode) || t.is_a?(Prism::InstanceVariableReadNode) || (t.is_a?(Prism::CallNode) && t.variable_call? && @fn.vars.key?(t.name))
      return nil unless plain && other.is_a?(Prism::ElseNode)
      words = [x.statements, other.statements].map { |st| st && st.body.size == 1 && st.body[0].is_a?(Prism::SymbolNode) ? st.body[0].unescaped.to_sym : (return nil) }
      [t, *words]
    end
    def back_with(n, to, o)
      notices(o)
      (@headers ||= {})["referer"] = true
      from = hold("cx.rt.header(\"referer\")", [:opt, :str])
      code, = lines { go = need(settle(address(expr(to))), :to_s); emit "cx.rt.redirect(#{go.type == :never ? "rt.S { v: 0 }" : go.code}, #{o[:status] ? status_of(o[:status]) : 302})" }
      emit "if #{from.code} is .Some(back) {"
      emit "if !rt.w_same_site(cx.rt, back) { fail cx.rt.elsewhere(\"a way back that is another site's, or no plain address\") }"
      emit "cx.rt.redirect(back, #{o[:status] ? status_of(o[:status]) : 302})"
      emit "} else {"
      @fn.lines.concat(code)
      emit "}"
      V.new("true", :bool)
    end
    # What `destroy` gives: the record, or false. false is no nil: `&.` goes on to it, and what is asked of it is an
    # error, as in Ruby.
    def destroyed_call(me, n, args, used)
      t = tmp
      emit "let .Some(#{t}) = #{me.code} else { fail cx.rt.raise(.NoMethod, #{q("undefined method '#{n.name}' for false")}) }"
      obj_call(V.new(t, [:obj, me.type[1]]), n, args, used)
    end
    def gone_kind?(t) = t.is_a?(Array) && t[0] == :destroyed
    def truth(v)
      return "#{v.code}.is_some()" if gone_kind?(v.type)
      return "(match #{v.code} { .Some(x) => x.is_some(), .None => false })" if opt?(v.type) && gone_kind?(v.type[1])
      super
    end
    # saved_changes, changes: { "title" => [was, is] } for each column that is another. Which columns those are is a
    # bit for each, known when the program runs; the columns asked about are known here, so slice, except, any? and
    # keys cost nothing, and the hash is only written out where it becomes JSON.
    def changes_of(me, mask, snap)
      hold("(#{mask}, #{me.code})", [:changes, me.type[1], snap, cols(me.type[1]).map(&:name), false])
    end
    # Rails keeps a record's changes in the order of its attributes: the columns as they were read, then the attributes
    # the model declares (LazyAttributeSet#keys), whatever was touched first; a new record's in the columns' order
    # too. So the order is known here for a model whose attributes are all columns; one that declares others is
    # Rails' where more than one change is written out, and so is a record read by a narrower select.
    def changes_in_order?(c)
      ((@changes_in_order ||= {})[c] ||= [begin
        m = @app.model(c)
        declared = m.ancestors.grep(Class).take_while { _1 != ActiveRecord::Base }.flat_map { |k| k.respond_to?(:pending_attribute_modifications, true) ? k.send(:pending_attribute_modifications).flat_map { |x| x.respond_to?(:name) ? [x.name.to_s] : x.respond_to?(:names) ? x.names.map(&:to_s) : [nil] } : [nil] }
        declared.none?(&:nil?) && (declared - @app.columns(c).map(&:name)).empty?
      end])[0]
    end
    # What the last save changed is also Rails' where the record was saved before in this request (Rails' clock has
    # moved on between the two, so updated_at is among the changes there), and where a column it changed has been
    # given another value since (Rails keeps what was written; here only what the record holds now is known).
    def own_starts?(c)
      @app.model(c).ancestors.grep(Class).take_while { _1 != ActiveRecord::Base }.any? { |k| !k.respond_to?(:pending_attribute_modifications, true) || k.send(:pending_attribute_modifications).any? { _1.class.name.to_s.end_with?("PendingDefault") } }
    end
    def several_changes(c, mask, names, a, what, saved: nil)
      emit "{ let n: u64 = 0"
      names.each { |name| emit "if #{mask}.has(#{bit(c, name)}) { n += 1 }" }
      emit "if n > 1#{" && #{a}.narrow" if changes_in_order?(c)} { fail cx.rt.elsewhere(#{q(what)}) }"
      if saved
        emit "if n > 0 && #{a}.saves > 1 { fail cx.rt.elsewhere(\"the changes of a record saved twice in one request\") }"
        emit "if n > 0 && #{mask}.only(#{w_dirty(c)}(mut cx, #{saved})?).any() { fail cx.rt.elsewhere(\"the changes of a record that was changed again after it was saved\") }"
        emit "if n > 0 && #{mask}.only(#{bits_of(names.map { bit(c, _1) })}).only(#{a}.rewrote).any() { fail cx.rt.elsewhere(\"the changes of a record that was changed again after it was saved\") }"
        # A new record whose model gives an attribute a start of its own (enum ..., default:; attribute ..., default:):
        # Rails counts that among what the first save changed.
        emit "if n > 0 && #{a}.born { fail cx.rt.elsewhere(\"the changes of a new record whose model gives attributes a start of its own\") }" if own_starts?(c)
      end
      emit "}"
    end
    def changes_kind?(t) = t.is_a?(Array) && t[0] == :changes
    def changes_bits(t) = bits_of(t[3].map { bit(t[1], _1) })
    def changes_call(me, n, args, _used)
      _, c, _, names, = t = me.type
      me = V.new("#{held(me).code}.0", t)
      word = ->(a) { x = expr(a).lit; x.is_a?(String) || x.is_a?(Symbol) ? x.to_s : nope("`#{n.name}` of changes by a name that is worked out", n) }
      set = "#{me.code}.only(#{changes_bits(t)})"
      case n.name
      when :slice, :except
        ks = args.map(&word)
        V.new(me.code.delete_suffix(".0"), [*t[0..2], names.select { ks.include?(_1) == (n.name == :slice) }, t[4], t[5] || [], :cut])
      when :transform_values
        b = n.block
        return nil unless b.is_a?(Prism::BlockArgumentNode) && b.expression.is_a?(Prism::SymbolNode) && b.expression.unescaped == "last"
        nope("the last of each change, of changes a filter has masked", n) if t[5]&.any?
        V.new(me.code.delete_suffix(".0"), [*t[0..3], true, *t[5..]])
      when :any?, :present? then n.block || args.any? ? nil : V.new("#{set}.any()", :bool)
      when :presence then n.block || args.any? ? nil : hold("(if #{set}.any() { Option.Some(#{me.code.delete_suffix(".0")}) } else { Option<(rt.Bits, u32)>.None })", [:opt, t])
      when :empty?, :blank?, :none? then n.block || args.any? ? nil : V.new("!#{set}.any()", :bool)
      when :key?, :has_key?, :include?, :member? then args.size == 1 ? (k = word.(args[0]); names.include?(k) ? V.new("(#{me.code}.has(#{bit(c, k)}))", :bool) : V.new("false", :bool, false)) : nil
      when :size, :count, :length then n.block || args.any? ? nil : hold("(#{names.map { "(if #{me.code}.has(#{bit(c, _1)}) { 1i64 } else { 0i64 })" }.join(" + ").then { |x| x.empty? ? "0i64" : x }})", :int)
      when :keys
        list = new_list(:str)
        several_changes(c, me.code, names, "#{pool(c)}[#{me.code.delete_suffix(".0")}.1.to_u64()]", "the changes of a record listed, in the order Rails keeps them in", saved: (t[2] == "prev" ? "#{me.code.delete_suffix(".0")}.1" : nil))
        names.each { |k| emit "if #{me.code}.has(#{bit(c, k)}) { #{slot(arrays(:str), list)}.push(#{text(k)}) }" }
        list
      when :to_json then args.empty? ? capture_json { write_changes(V.new(me.code.delete_suffix(".0"), t)) }.then { V.new(_1.code, :str) } : nil
      when :to_h, :to_hash, :dup, :stringify_keys then V.new(me.code.delete_suffix(".0"), t)
      end
    end
    def write_changes(v)
      _, c, snap, names, last, masked = v.type
      v = held(v)
      a = "#{pool(c)}[#{v.code}.1.to_u64()]"
      v = V.new("#{v.code}.0", v.type)
      first = tmp
      # Rails keeps the changes in the order the attributes were first touched in, which is not known here: where
      # the order can be seen (in a text, not in a jsonb column) more than one change is Rails' to write.
      several_changes(c, v.code, names, a, "the changes of a record written out, in the order Rails keeps them in", saved: (snap == "prev" ? v.code.delete_suffix(".0") + ".1" : nil)) unless @json_for_db
      emit "let #{first} = true"
      emit "cx.rt.lit(\"{\")"
      names.each do |name|
        k = cols(c).find { _1.name == name }
        t = [:opt, col_type(c, k)]
        one = ->(code) do
          x = V.new(code, t)
          x = held(worded_value(x)) if t[1].is_a?(Array) && t[1][0] == :enum
          x = V.new(x.code, [:opt, :str]) if k.type == :decimal
          if k.type == :date
            # (what the day's text takes to make stands where the day is there)
            x, day, out = held(x), tmp, tmp
            made, said = lines { settle(date_call(V.new(day, :date), call_named("to_s"), [], true)) }
            emit "let #{out}: Option<rt.S> = Option<rt.S>.None"
            emit "if #{x.code} is .Some(#{day}) {"
            @fn.lines.concat(made)
            emit "#{out} = Option.Some(#{said.code}) }"
            x = V.new(out, [:opt, :str])
          end
          json(x)
        end
        code, = lines do
          emit "if !#{first} { cx.rt.lit(\",\") }"
          emit "#{first} = false"
          # (a column the request's filter masks: the word Rails puts in its place)
          next emit("cx.rt.lit(#{q("#{JSON.generate(name)}:#{JSON.generate(ActiveSupport::ParameterFilter::FILTERED)}")})") if masked&.include?(name)
          emit "cx.rt.lit(#{q("#{JSON.generate(name)}:#{"[" unless last}")})"
          unless last
            one.("(if #{a}.#{snap} != 0 { #{pool(c)}[(#{a}.#{snap} - 1).to_u64()].c_#{name} } else { #{a}.c_#{name} })")
            emit "cx.rt.lit(\",\")"
          end
          one.("#{a}.c_#{name}")
          emit "cx.rt.lit(\"]\")" unless last
        end
        emit "if #{v.code}.has(#{bit(c, name)}) {"
        @fn.lines.concat(code)
        emit "}"
      end
      emit "cx.rt.lit(\"}\")"
    end
    def json(v)
      return write_changes(v) if v.is_a?(V) && changes_kind?(v.type)
      # A JSON value on its way into a jsonb column goes as the text it is: the database keeps the value, not the text.
      return emit("cx.rt.raw(#{settle(v).code})") if @json_for_db && v.is_a?(V) && json?(v.type)
      super
    end
    # What writes JSON to the page, kept as a JSON value instead.
    def capture_json
      at = tmp
      emit "let #{at} = cx.rt.out.len()"
      yield
      hold("cx.rt.cut(#{at})", :json)
    end
    # lock!: the row is the caller's until its transaction ends, and the record is read anew. PostgreSQL holds the row;
    # SQLite has no such hold, and Rails asks it for none.
    def lock_row(me, n)
      c = me.type[1]
      a = row(me)
      code, = lines do
        emit "if #{dirty(me).code}.any() { fail cx.rt.raise(.Error, \"Locking a record with unpersisted changes is not supported\") }"
        if pg?
          st = tmp
          emit "let #{st}: u64 = cx.rt.sql(#{text("SELECT 1 FROM #{tq(c)} WHERE #{cq(c, "id")} = ? FOR UPDATE")})?"
          emit "cx.rt.bind(#{st}, 1, rt.int_bind(#{a}.c_id))"
          emit "cx.rt.run(#{st})?"
        end
        obj_call(me, call_named("reload"), [], true) or nope("lock! of a #{c}", n)
      end
      emit "if #{a}.saved && !#{a}.gone {"
      @fn.lines.concat(code)
      emit "}"
      me
    end
    # build_profile, create_profile!: the one record of a has_one. Where there is one already Rails removes it first.
    def build_one(me, r, n, args, how)
      c = me.type[1]
      nope("#{n.name}: #{r.macro} #{r.name}, which goes through another or has rules of its own", n) unless r.macro == :has_one && !r.through_reflection? && r.scope.nil? && !r.options[:primary_key] && @app.tables.key?(r.klass.table_name)
      to = r.klass.name
      writable!(to, n)
      now = settle(obj_call(me, call_named(r.name), [], true))
      emit "if #{truth(now)} { fail cx.rt.elsewhere(#{q("#{n.name} where there is one already")}) }"
      emit "if !#{row(me)}.saved { fail cx.rt.elsewhere(\"a record built on one that is not saved\") }"
      x = hold("#{model_fn(to, :blank)}(mut cx)", [:obj, to])
      told_maker(r, x)
      assign(x, args[0]) if args[0]
      set_attr(x, r.foreign_key, V.new("#{row(me)}.c_id", [:opt, :int]), n)
      set_attr(x, r.type, from_ruby(r.active_record.polymorphic_name), n) if r.type
      call_block(blk_of(n.block), [x]) if n.block
      initialized(to, x)
      @taints or (@taints = true; @changed = true)
      emit "cx.w.built.push((#{owner(me)}, #{owner(x)}))"
      case how
      when :save then emit "let _ = #{w_save(to)}(mut cx, #{x.code}, true, 0)?"
      when :save! then invalid!(x, hold("#{w_save(to)}(mut cx, #{x.code}, true, 0)?", :bool))
      end
      x
    end
    def write_rows(c, name)
      out = super
      # A record read by a narrower select (Model.select(:a, :b)) keeps its changes in the select's order, which is
      # not followed here: it is marked, and its changes written out are Rails'.
      i = out.index { _1.include?("let r = #{model_fn(c, :load)}(mut cx, st)?") } or raise Unsupported.new("the reading of #{c} rows is not laid out as writes.rb expects", c)
      out[i] = "#{out[i]}\nif cx.rt.rels[q.to_u64()].pick.len() > 0 { #{pool(c)}[r.to_u64()].narrow = true }"
      @taints ? out.insert(1, "if cx.w.tainted.contains(q) { fail cx.rt.elsewhere(\"an association read with new records built on it\") }") : out
    end
    def write_there(c, name)
      out = super
      @taints ? out.insert(1, "if cx.w.tainted.contains(q) { fail cx.rt.elsewhere(\"an association asked about with new records built on it\") }") : out
    end

    # update_column(s): straight to the row, past callbacks, validations and the time of change. The record forgets
    # that these were ever otherwise.
    def update_columns(me, n, args)
      c = me.type[1]
      writable!(c, n)
      h = n.name == :update_column ? { expr(args[0]).lit => expr(args[1]) } : expr(args[0]).lit
      nope("#{n.name} with values that are worked out", n) unless h.is_a?(Hash) && h.keys.all? { _1.is_a?(Symbol) || _1.is_a?(String) }
      ks = h.keys.map { |k| cols(c).find { _1.name == k.to_s && !_1.type.is_a?(Array) } || nope("the column #{k} of #{c}", n) }
      vs = h.values.each_with_index.map { |v, i| coerce(for_column(c, ks[i], v, n), [:opt, col_type(c, ks[i])], n).then { hold(_1.code, _1.type) } }
      a = row(me)
      st = tmp
      emit "if !#{a}.saved || #{a}.gone { fail cx.rt.elsewhere(\"#{n.name} of a record that is not in the database\") }"
      emit "cx.rt.writes()?"
      emit "let #{st}: u64 = cx.rt.sql(#{text("UPDATE #{tq(c)} SET #{ks.map { "\"#{_1.name}\" = #{cast_of(_1)}" }.join(", ")} WHERE #{cq(c, "id")} = ?")})?"
      vs.each_with_index { |v, i| b = tmp; emit "let #{b} = #{bind(v)}"; emit "cx.rt.bind(#{st}, #{i + 1}, #{b})" }
      emit "cx.rt.bind(#{st}, #{vs.size + 1}, rt.int_bind(#{a}.c_id))"
      emit "cx.rt.run(#{st})?"
      emit "cx.w.wrote += 1"
      # (written past the record's memory of its changes: what the last save wrote there is no longer what it holds)
      ks.each { |k| emit "#{a}.rewrote = #{a}.rewrote.with(#{bit(c, k.name)})" }
      ks.each_with_index { |k, i| emit "#{a}.c_#{k.name} = #{vs[i].code}"; emit "if #{a}.was != 0 { #{pool(c)}[(#{a}.was - 1).to_u64()].c_#{k.name} = #{vs[i].code} }" }
      V.new("true", :bool)
    end
    # increment!(:views), decrement(:stock, 2)
    def step(me, n, args)
      c = me.type[1]
      name = n.name.to_s
      k = cols(c).find { _1.name == expr(args[0]).lit.to_s && _1.type == :int && !@app.enum(c, _1.name) } or nope("#{name} of #{args[0]&.slice}", n)
      nope("#{name} with touch:", n) if args.size > 2 || args.last.is_a?(Prism::KeywordHashNode)
      by = args[1] ? need(settle(expr(args[1])), :+) : from_ruby(1)
      nope("#{name} by #{show(by.type)}", n) unless by.type == :int
      by = V.new("(0 - #{by.code})", :int) if name.start_with?("decrement")
      a = row(me)
      writable!(c, n)
      unless name.end_with?("!")
        emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, .Some(cx.rt.iadd(#{a}.c_#{k.name} ?? 0, #{by.code})?))"
        return me
      end
      nw, old, st = tmp, tmp, tmp
      emit "if !#{a}.saved || #{a}.gone { fail cx.rt.elsewhere(\"#{name} of a record that is not in the database\") }"
      emit "let #{nw} = cx.rt.iadd(#{a}.c_#{k.name} ?? 0, #{by.code})?"
      emit "let #{old} = (if #{a}.was != 0 { #{pool(c)}[(#{a}.was - 1).to_u64()].c_#{k.name} } else { #{a}.c_#{k.name} }) ?? 0"
      emit "cx.rt.writes()?"
      emit "let #{st}: u64 = cx.rt.sql(#{text("UPDATE #{tq(c)} SET \"#{k.name}\" = COALESCE(\"#{k.name}\", 0) + ? WHERE #{cq(c, "id")} = ?")})?"
      emit "cx.rt.bind(#{st}, 1, rt.Bind.Int(#{nw} - #{old}))"
      emit "cx.rt.bind(#{st}, 2, rt.int_bind(#{a}.c_id))"
      emit "cx.rt.run(#{st})?"
      emit "cx.w.wrote += 1"
      emit "#{a}.c_#{k.name} = .Some(#{nw})"
      emit "if #{a}.was != 0 { #{pool(c)}[(#{a}.was - 1).to_u64()].c_#{k.name} = .Some(#{nw}) }"
      me
    end
    # touch, touch(:seen_at): the time of change and the times named, written past the validations.
    def touch(me, n, args)
      c = me.type[1]
      writable!(c, n)
      nope("touch with time:", n) if args.last.is_a?(Prism::KeywordHashNode)
      names = args.map { |x| s = expr(x).lit.to_s; cols(c).find { _1.name == s && _1.type == :time } ? s : nope("touch of #{x.slice}", n) }
      names |= ["updated_at"] if stamps(c).include?("updated_at")
      f = wfn(c, :touch, {}, :bool, *names) do |rec|
        a = row(rec)
        emit "if !#{a}.saved || #{a}.gone { fail cx.rt.elsewhere(\"touch of a record that is not in the database\") }"
        inner = wfn(c, :touching, {}, :bool, *names) do |x|
          b = row(x)
          if names.any?
            emit "let st = cx.rt.sql(#{text("UPDATE #{tq(c)} SET #{names.map { "\"#{_1}\" = ?" }.join(", ")} WHERE #{cq(c, "id")} = ?")})?"
            emit "let now = cx.rt.time_bind(.Some(cx.rt.now))"
            names.each_with_index { |_, i| emit "cx.rt.bind(st, #{i + 1}, now)" }
            emit "cx.rt.bind(st, #{names.size + 1}, rt.int_bind(#{b}.c_id))"
            emit "cx.rt.run(st)?"
            emit "cx.w.wrote += 1"
            names.each { |nm| emit "#{b}.c_#{nm} = .Some(cx.rt.now)"; emit "if #{b}.was != 0 { #{pool(c)}[(#{b}.was - 1).to_u64()].c_#{nm} = .Some(cx.rt.now) }" }
          end
          # The times written first, then every other attribute asked whether it changed, and the changes applied.
          emit "if #{b}.ofix == 0 { #{names.map { "#{b}.ord = cx.rt.ord_note(#{b}.ord, #{bit(c, _1)})" }.join("\n")}\n#{b}.ord = cx.rt.ord_scan(#{b}.ord, rt.Bits {}, #{cols(c).size}, false)\n#{b}.ofix = 1 }"
          run_hooks(c, :touch, :after, x)
          touch_parents(c, x, :touched)
          enroll(c, x, "2")
          V.new("true", :bool)
        end
        in_own_tx(rec) { "#{inner}(mut cx, me)?" }
      end
      hold("#{f}(mut cx, #{me.code})?", :bool)
    end

    # ---------- giving a record its values ----------

    # One value by the name of an attribute, as `record.name = value` would give it.
    def set_attr(me, name, v, node)
      c = me.type[1]
      name = name.to_s
      nope("#{name}, which #{c} keeps encrypted, given a value", node) if encrypted?(c, name)
      # A value that may be of several kinds is given as the kind it is.
      return fan(v, effect: true) { |x| set_attr(me, name, x, node) } if v.is_a?(V) && any?(v.type)
      if (d = @app.find_def(c, :"#{name}=")) && !@fn.def_node.equal?(d.node)
        return call_def(d, me, [static?(v) ? v : settle(v)], d.node, kind: :model, mod: @app.model(c), blk: nil)
      end
      if (k = cols(c).find { _1.name == name }) then return column_set(me, k, v, node) end
      if (k = left_out(c, name))
        # A JSON column is only held once some code asks for it: from the next pass on it is.
        if k.type == :json && respond_to?(:looks_into, true)
          looks_into(c, name)
          return v
        end
        nope("a #{k.type} column given a value (#{c}##{name})", node)
      end
      if (r = @app.reflection(c, name)) then return assoc_set(me, r, v, node) end
      if virtuals(c).include?(name)
        v = settle(to_text(v))
        nope("#{name} given #{show(v.type)}", node) unless bare(v.type) == :str || v.type == :nil
        virtual_set(me, name, coerce(v, [:opt, :str], node).code)
        return v
      end
      # attr_accessor, attr_writer: what the record remembers beside its columns.
      if given_attr?(c, name, :attr_writer)
        set = call_named("#{name}=")
        return obj_call(me, set, [given(static?(v) ? v : settle(v), set)], true) || nope("the attribute '#{name}' of #{c}", node)
      end
      nope("the attribute '#{name}' of #{c}", node)
    end
    def column_set(me, k, v, node)
      c = me.type[1]
      return list_given(me, k, v, node) if k.type.is_a?(Array)
      return json_given(me, k, v, node) if k.type == :json
      v = settle(v)
      v = held(v) unless v.type == :nil
      x = coerce(for_column(c, k, v, node), [:opt, col_type(c, k)], node)
      emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{x.code})#{set_fails(c, k)}"
      # Rails keeps what was given beside what the column made of it: a validation of numbers reads that, and so does
      # a form that comes back.
      unless k.type == :str
        if %i[str safe].include?(bare(v.type)) && !@app.enum(c, k.name)
          learn([:put, c, k.name], :bool)
          emit(opt?(v.type) ? "if #{v.code} is .Some(raw) { cx.rt.typed.push((#{owner(me)}, #{text(k.name)}, raw)) } else { rt.w_untyped(mut cx.rt, #{owner(me)}, #{text(k.name)}) }" : "cx.rt.typed.push((#{owner(me)}, #{text(k.name)}, #{v.code}))")
        else emit "if cx.rt.typed.len() > 0 { rt.w_untyped(mut cx.rt, #{owner(me)}, #{text(k.name)}) }" end
      end
      v
    end
    # A jsonb column takes any JSON: PostgreSQL keeps the value, not the text, so the text need not be Rails' to the
    # letter. What Rails then holds in memory is the app's own hash, which is not what the database gives back: the
    # value is not read again here before the record is read anew.
    def json_given(me, k, v, node)
      c = me.type[1]
      nope("the JSON of #{k.name} given a value: only PostgreSQL's json and jsonb are written by compiled code", node) unless pg?
      # A json column keeps the text it is given, so the text is Rails' to the letter (what to_json writes here);
      # a jsonb column keeps the value.
      exact = !jsonb?(c, k.name)
      v = settle(v) unless static?(v)
      x = if v.type == :nil then V.new("Option<rt.S>.None", [:opt, :str])
          elsif json?(bare(v.type))
            # (a JSON value read from elsewhere is the text it was read as: Rails would write it out anew)
            # (Rails' at this very place, when the program comes by it: what stands around it is compiled.)
            emit "if true { fail cx.rt.elsewhere(#{q("a JSON value given to #{k.name}, a column that keeps the text")}) }" if exact
            V.new(v.code, opt?(v.type) ? [:opt, :str] : :str)
          elsif opt?(v.type) && changes_kind?(v.type[1])
            # A record's changes, or nil where there were none (saved_changes.presence): the hash, or no value.
            v, one, out = held(v), tmp, tmp
            was, @json_for_db = @json_for_db, !exact
            begin
              emit "let #{out}: Option<rt.S> = Option<rt.S>.None"
              made, said = lines do
                emit "cx.rt.json_plain()" if exact
                settle(changes_call(V.new(one, v.type[1]), call_named("to_json"), [], true)).tap { emit "cx.rt.json_escaped()" if exact }
              end
              emit "if #{v.code} is .Some(#{one}) {"
              @fn.lines.concat(made)
              emit "#{out} = Option.Some(#{said.code}) }"
            ensure
              @json_for_db = was
            end
            V.new(out, [:opt, :str])
          else
            nope("the JSON of #{k.name} given #{show(v.type)}", node) unless v.type == :options || hash?(v.type) || (v.type.is_a?(Array) && v.type[0] == :arr) || changes_kind?(v.type)
            was, @json_for_db = @json_for_db, !exact
            begin
              # (Rails writes what goes into a column with nothing escaped for HTML.)
              emit "cx.rt.json_plain()" if exact
              settle(typed_call(v, call_named("to_json"), [], true) || nope("the JSON of #{k.name} given #{show(v.type)}", node)).tap { emit "cx.rt.json_escaped()" if exact }
            ensure
              @json_for_db = was
            end
          end
      emit "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{coerce(x, [:opt, :str], node).code})?"
      # Where the app's own value is what its JSON reads back as, reading it again is reading the column.
      emit "#{pool(c)}[#{me.code}.to_u64()].jset = #{pool(c)}[#{me.code}.to_u64()].jset.without(#{bit(c, k.name)})" if json_itself?(v)
      v
    end
    # Texts for keys; texts, whole numbers, true, false, nil, and lists and hashes of these: JSON gives them back as
    # they were. A symbol comes back a text, a time a text, a fraction may not come back at all.
    def json_itself?(v)
      return v.lit.all? { |k, x| k.is_a?(String) && x.is_a?(V) && json_itself?(x) } if v.type == :options && v.lit.is_a?(Hash)
      json_kind?(v.type)
    end
    def json_kind?(t)
      return %i[str int bool nil json].include?(t) unless t.is_a?(Array)
      case t[0]
      when :opt, :arr then json_kind?(t[1])
      when :hash then t[1] == :str && json_kind?(t[2])
      when :any then t[1].all? { json_kind?(_1) }
      else false
      end
    end
    # A list column takes a list of its own: Rails makes a new one of what it is given.
    def list_given(me, k, v, node)
      c = me.type[1]
      t = k.type[1]
      v = settle(v) unless v.type == [:arr, :nil]
      f = model_fn(c, :set, k.name)
      if v.type == :nil || v.type == [:arr, :nil]
        emit(v.type == :nil ? "#{f}(mut cx, #{me.code}, .None)#{set_fails(c, k)}" : "#{f}(mut cx, #{me.code}, .Some(#{new_list(t).code}))#{set_fails(c, k)}")
        return v
      end
      # Texts of any kind are texts here; a list that may hold nil is Rails' to write.
      v = V.new(v.code, opt?(v.type) ? [:opt, [:arr, :str]] : [:arr, :str]) if t == :str && bare(v.type).is_a?(Array) && bare(v.type)[0] == :arr && %i[safe sym].include?(bare(v.type)[1])
      nope("the list #{k.name} given #{show(v.type)}", node) unless bare(v.type) == [:arr, t]
      if opt?(v.type)
        v = held(v)
        x = tmp
        code, = lines { emit "#{f}(mut cx, #{me.code}, .Some(#{copy_list(V.new(x, [:arr, t])).code}))#{set_fails(c, k)}" }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "} else { #{f}(mut cx, #{me.code}, .None)#{set_fails(c, k)} }"
      else emit "#{f}(mut cx, #{me.code}, .Some(#{copy_list(held(v)).code}))#{set_fails(c, k)}" end
      v
    end
    # record.owner = other: the key of the other, and its kind where the association takes several.
    def assoc_set(me, r, v, node)
      c = me.type[1]
      nope("#{r.name}= on #{c}: #{r.macro}", node) unless r.macro == :belongs_to
      v = settle(v)
      key = cols(c).find { _1.name == r.foreign_key.to_s } or nope("the key of #{r.name}", node)
      kind = r.polymorphic? && (cols(c).find { _1.name == r.foreign_type.to_s } || nope("the kind of #{r.name}", node))
      cache = !r.polymorphic? && belongs(c).any? { _1.name == r.name }
      if v.type == :nil
        emit "#{model_fn(c, :set, key.name)}(mut cx, #{me.code}, .None)"
        emit "#{model_fn(c, :set, kind.name)}(mut cx, #{me.code}, .None)#{set_fails(c, kind)}" if kind
        emit "#{row(me)}.a_#{r.name} = .None" if cache
        return v
      end
      t = bare(v.type)
      nope("#{r.name}= given #{show(v.type)}", node) unless t.is_a?(Array) && t[0] == :obj
      to = @app.model(t[1])
      nope("#{r.name}= given a #{t[1]}", node) unless r.polymorphic? || to <= r.klass
      pk = r.polymorphic? ? "id" : (r.options[:primary_key] || "id").to_s
      nope("#{r.name}=, by a key of its own (#{pk})", node) unless cols(t[1]).any? { _1.name == pk && _1.type == key.type }
      put = lambda do |x|
        emit "if !#{row(x)}.saved { fail cx.rt.elsewhere(\"a record given another that is not saved yet\") }"
        emit "#{model_fn(c, :set, key.name)}(mut cx, #{me.code}, #{row(x)}.c_#{pk})"
        emit "#{model_fn(c, :set, kind.name)}(mut cx, #{me.code}, .Some(#{text(to.polymorphic_name)}))#{set_fails(c, kind)}" if kind
        emit "#{row(me)}.a_#{r.name} = .Some(#{x.code})" if cache
      end
      if opt?(v.type)
        v = held(v)
        x = tmp
        code, = lines { put.(V.new(x, t)) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "} else {"
        emit "#{model_fn(c, :set, key.name)}(mut cx, #{me.code}, .None)"
        emit "#{model_fn(c, :set, kind.name)}(mut cx, #{me.code}, .None)#{set_fails(c, kind)}" if kind
        emit "#{row(me)}.a_#{r.name} = .None" if cache
        emit "}"
      else put.(held(v)) end
      v
    end

    # assign_attributes, and what new, create and update are given: a hash of the source, or what the request sent
    # and the app let through.
    def assign(me, node)
      v = expr(node)
      c = me.type[1]
      makeable!(c, node)
      if v.type == :options
        v.lit.each { |k, x| maybe(x) ? nope("an attribute that is only sometimes given (#{k})", node) : set_attr(me, k, x, node) }
        return
      end
      nope("attributes that are #{show(v.type)}", node) unless v.type.is_a?(Array) && v.type[0] == :attrs
      assign_sent(me, v, node)
    end
    # A number, true or false from a JSON body, as a column of each kind reads it. What Rails makes of the rarer pairs
    # (a number for a time, true for a decimal) is left to Rails.
    def json_scalar(me, k, p)
      c = me.type[1]
      val = "cx.rt.params[#{p}.to_u64()].val"
      whole = "rt.w_number(cx.rt, #{val}) == 1"
      set = ->(code) { "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{code})#{set_fails(c, k)}" }
      no = "fail cx.rt.elsewhere(#{q("#{k.name}, a #{show(k.type)}, given a number or true/false sent as JSON")})"
      e = @app.enum(c, k.name)
      truth, number =
        if e
          words = e.values.all?(Integer) && k.type == :int && !validated_enum?(c, k.name)
          [no, words ? "if #{whole} && (#{e.values.map { "(cx.rt.cast_int(#{val}) ?? (0 - 1)) == #{_1}" }.join(" || ")}) { #{set.("cx.rt.cast_int(#{val})")} } else { let word = cx.rt.owned(#{val})\nfail cx.rt.raise(.Argument, \"'${word}' is not a valid #{k.name}\") }" : no]
        else
          case k.type
          when :bool then [set.(".Some(cx.rt.reads(#{val}, \"true\"))"), set.(".Some(!(#{whole} && (cx.rt.cast_int(#{val}) ?? 1) == 0))")]
          when :str then [set.(".Some(if cx.rt.reads(#{val}, \"true\") { #{text("t")} } else { #{text("f")} })"), "if #{whole} { #{set.(".Some(#{val})")} } else { #{no} }"]
          when :int then [set.(".Some(if cx.rt.reads(#{val}, \"true\") { 1 } else { 0 })"), "if #{whole} { #{set.("cx.rt.cast_int(#{val})")} } else { #{no} }"]
          when :float then [no, "if rt.w_number(cx.rt, #{val}) == 1 || rt.w_number(cx.rt, #{val}) == 2 { #{set.("cx.rt.cast_float(#{val})")} } else { #{no} }"]
          when :decimal then [no, set.("rt.w_decimal_cast(mut cx.rt, #{val}, #{decimal_scale(c, k.name)})?")]
          else [no, no] end
        end
      learn([:put, c, k.name], :bool)
      emit "cx.rt.typed.push((#{owner(me)}, #{text(k.name)}, #{val}))" # a form that comes back shows what was sent
      emit "if kind#{p} == rt.BOOL { #{truth} } else { #{number} }"
    end
    # In the order the request sent them, as Rails assigns them.
    def assign_sent(me, v, node)
      c = me.type[1]
      p, key = tmp, tmp
      emit "let #{p} = cx.rt.params[#{v.code}.to_u64()].first"
      emit "while #{p} != 0 {"
      emit "let #{key} = cx.rt.params[#{p}.to_u64()].key"
      emit "let kind#{p} = cx.rt.params[#{p}.to_u64()].kind"
      first = true
      v.type[1].each do |spec|
        name, shape = spec.is_a?(Array) ? spec : [spec, nil]
        shape = nil if shape == :num
        code, = lines do
          @fn.depth += 1
          plain = "(kind#{p} == rt.TEXT || kind#{p} == rt.NULL)"
          json = "(kind#{p} == rt.NUM || kind#{p} == rt.BOOL)"
          if shape == :list && (lk = cols(c).find { _1.name == name && _1.type.is_a?(Array) }) && !@app.find_def(c, :"#{name}=")
            l = new_list(lk.type[1])
            e = tmp
            emit "if kind#{p} == rt.LIST {"
            emit "let #{e} = cx.rt.params[#{p}.to_u64()].first"
            emit "while #{e} != 0 {"
            emit "if cx.rt.params[#{e}.to_u64()].kind != rt.TEXT && !(cx.rt.params[#{e}.to_u64()].kind == rt.NUM && rt.w_number(cx.rt, cx.rt.params[#{e}.to_u64()].val) == 1) { fail cx.rt.elsewhere(#{q("a list for #{name} with something in it that is no text")}) }"
            if lk.type[1] == :str then emit "#{slot(arrays(:str), l)}.push(cx.rt.params[#{e}.to_u64()].val)"
            else
              emit "if rt.w_number(cx.rt, cx.rt.params[#{e}.to_u64()].val) != 1 { fail cx.rt.elsewhere(#{q("a list for #{name} with something in it that is no whole number")}) }"
              emit "#{slot(arrays(:int), l)}.push(cx.rt.cast_int(cx.rt.params[#{e}.to_u64()].val) ?? 0)"
            end
            emit "#{e} = cx.rt.params[#{e}.to_u64()].next"
            emit "}"
            emit "#{model_fn(c, :set, name)}(mut cx, #{me.code}, .Some(#{l.code}))#{set_fails(c, lk)}"
            emit "}"
          elsif shape
            emit "if #{shape == :list ? "kind#{p} == rt.LIST" : "kind#{p} == rt.HASH"} { fail cx.rt.elsewhere(#{q("#{name}, which holds more than one value, given to a #{c}")}) }"
          elsif (d = @app.find_def(c, :"#{name}="))
            emit "if #{json} { fail cx.rt.elsewhere(#{q("#{name}= given a number or true/false sent as JSON")}) }"
            val = hold("(if kind#{p} == rt.TEXT { Option<rt.S>.Some(cx.rt.params[#{p}.to_u64()].val) } else { .None })", [:opt, :str])
            inner, = lines { call_def(d, me, [val], d.node, kind: :model, mod: @app.model(c), blk: nil) }
            emit "if #{plain} {"
            @fn.lines.concat(inner)
            emit "}"
          elsif encrypted?(c, name)
            emit "if #{plain} || #{json} { fail cx.rt.elsewhere(#{q("#{name}, which #{c} keeps encrypted, given by the request")}) }"
          elsif (k = cols(c).find { _1.name == name && !_1.type.is_a?(Array) })
            emit "if #{json} {"
            json_scalar(me, k, p)
            emit "} else {"
            emit "#{model_fn(c, :put, name)}(mut cx, #{me.code}, #{p})#{put_fails(c, k)}"
            emit "}"
          elsif virtuals(c).include?(name)
            emit "if #{json} { fail cx.rt.elsewhere(#{q("#{name} given a number or true/false sent as JSON")}) }"
            emit "if #{plain} {"
            virtual_set(me, name, "(if kind#{p} == rt.TEXT { Option.Some(cx.rt.params[#{p}.to_u64()].val) } else { .None })")
            emit "}"
          else
            emit "if #{plain} || #{json} { fail cx.rt.elsewhere(#{q("the attribute '#{name}' of #{c}, given by the request")}) }"
          end
          @fn.depth -= 1
        end
        emit "#{"} else " unless first}if cx.rt.reads(#{key}, #{q(name)}) {"
        @fn.lines.concat(code)
        first = false
      end
      # A date sent in parts ("starts_at(1i)") is let through under the name of its attribute.
      emit "#{"} else " unless first}if cx.rt.include(#{key}, #{text("(")}) { fail cx.rt.elsewhere(\"a value sent in several parts\")"
      emit "}"
      emit "#{p} = cx.rt.params[#{p}.to_u64()].next"
      emit "}"
    end
  end
end

module Bor
  module Writes
    # ---------- what the request sent, and what the app lets through ----------

    # The names a permit or expect lets through: a name for one value, [name, :list] for a list of values and
    # [name, :hash] for anything nested under the name.
    def spec_of(node, n)
      case node
      when Prism::SymbolNode, Prism::StringNode then [node.unescaped]
      when Prism::ArrayNode then node.elements.flat_map { spec_of(_1, n) }
      when Array then node.flat_map { spec_of(_1, n) }
      when Given then spec_from(plain_ruby(node.v, n), n)
      when Prism::SplatNode then spec_of(node.expression, n)
      when Prism::LocalVariableReadNode
        w = written_once(node.name) or return spec_from(plain_ruby(expr(node), n), n)
        spec_of(w, n)
      when Prism::HashNode, Prism::KeywordHashNode
        node.elements.map do |e|
          nope("this shape of permitted parameters (#{e.slice[0, 40]})", n) unless e.is_a?(Prism::AssocNode) && (e.key.is_a?(Prism::SymbolNode) || e.key.is_a?(Prism::StringNode))
          [e.key.unescaped, e.value.is_a?(Prism::ArrayNode) && e.value.elements.empty? ? :list : e.value.is_a?(Prism::HashNode) || e.value.is_a?(Prism::ArrayNode) ? :hash : shape_from(plain_ruby(expr(e.value), n))]
        end
      else spec_from(plain_ruby(expr(node), n), n) end
    end
    # The list a local was given, when the method gives it one once and never changes it.
    def written_once(name)
      root = @fn.def_node or return
      return if changed_later?(name)
      found = []
      walk = ->(x) { found << x if x.respond_to?(:name) && x.name == name && x.class.name.include?("LocalVariable") && !x.is_a?(Prism::LocalVariableReadNode); x.compact_child_nodes.each(&walk) }
      walk[root]
      found.size == 1 && found[0].is_a?(Prism::LocalVariableWriteNode) && found[0].value.is_a?(Prism::ArrayNode) ? found[0].value : nil
    end
    def shape_from(x) = x == [] ? :list : :hash
    def spec_from(x, n)
      Array(x).flat_map do |e|
        case e
        when Symbol, String then [e.to_s]
        when Hash then e.map { |k, v| [k.to_s, shape_from(v)] }
        else nope("this shape of permitted parameters (#{e.class})", n) end
      end
    end
    # A value of the build as plain Ruby: names, lists and hashes of them.
    def plain_ruby(v, n)
      return v.lit if v.lit.is_a?(Symbol) || v.lit.is_a?(String)
      return v.lit.to_h { |k, x| [k, plain_ruby(x, n)] } if v.type == :options && v.lit.is_a?(Hash)
      return v.parts[1].map { plain_ruby(_1, n) } if v.parts && v.parts[0] == :list
      return v.lit if v.lit.is_a?(Array)
      return [] if v.type == [:arr, :nil]
      nope("permitted parameters that are worked out", n)
    end
    def lists_of(spec) = "[#{spec.map { text(name_of(_1)) }.join(", ")}], [#{spec.map { "#{kind_code(_1)}u8" }.join(", ")}]"
    def kind_code(spec) = { nil => 0, num: 0, list: 1, hash: 2 }[spec.is_a?(Array) ? spec[1] : nil]
    # What two permits let through, together: a name is there under either. [name, :num] is a name the app itself may
    # have put a number under (`given[:n] = 1`): what stands there is known when the program runs.
    def join(a, b, at = nil)
      return super unless a.is_a?(Array) && b.is_a?(Array) && a[0] == :attrs && b[0] == :attrs && a != b
      both = a[1] + b[1]
      [:attrs, both.map { name_of(_1) }.uniq.map do |nm|
        xs = both.select { name_of(_1) == nm }.uniq
        next xs[0] if xs.size == 1
        xs.all? { !_1.is_a?(Array) || _1[1] == :num } ? [nm, :num] : raise(Unsupported.new("what a request sent under #{nm}, let through in two ways", at))
      end]
    end
    def coerce(v, t, node = nil)
      return V.new(v.code, t) if t.is_a?(Array) && t[0] == :attrs && v.type.is_a?(Array) && v.type[0] == :attrs && v.type != t && !v.code.nil?
      super
    end
    # The value put under a name, and how the name is let through from then on.
    def put_among(me, key, x, n)
      x = settle(x)
      case bare(x.type)
      when :str, :safe, :nil
        emit "rt.w_put(mut cx.rt, #{me.code}, #{text(key)}, #{coerce(x, [:opt, :str], n).code})"
      when :int
        if opt?(x.type)
          x = held(x)
          emit "if #{x.code} is .Some(i) { rt.w_put_num(mut cx.rt, #{me.code}, #{text(key)}, i) } else { rt.w_put(mut cx.rt, #{me.code}, #{text(key)}, .None) }"
        else emit "rt.w_put_num(mut cx.rt, #{me.code}, #{text(key)}, #{x.code})" end
      else nope("#{show(x.type)} put among what a request sent", n) end
    end
    def put_form(key, x) = bare(settle(x).type) == :int ? [key, :num] : key
    def name_of(spec) = spec.is_a?(Array) ? spec[0] : spec

    def params_call(me, n, args, used)
      case n.name
      when :expect
        a = args[0]
        if args.size == 1 && !a.is_a?(Prism::KeywordHashNode) && !a.is_a?(Prism::HashNode)
          k = expr(a)
          return k.type == :sym || k.type == :str ? hold("rt.w_expect_one(mut cx.rt, #{me.code}, #{settle(k).code})?", :str) : super
        end
        nope("this shape of params.expect", n) unless args.size == 1 && a.elements.size == 1 && a.elements[0].is_a?(Prism::AssocNode) && a.elements[0].key.respond_to?(:unescaped)
        v = a.elements[0].value
        nope("params.expect of a list of records", n) if v.is_a?(Prism::ArrayNode) && v.elements.size == 1 && v.elements[0].is_a?(Prism::ArrayNode)
        spec = spec_of(v, n)
        hold("rt.w_expect(mut cx.rt, #{me.code}, #{text(a.elements[0].key.unescaped)}, #{lists_of(spec)})?", [:attrs, spec])
      when :permit
        spec = args.flat_map { spec_of(_1, n) }
        hold("rt.w_permit(mut cx.rt, #{me.code}, #{lists_of(spec)})?", [:attrs, spec])
      when :fetch
        return nil unless args.size == 2 && (args[1].is_a?(Prism::HashNode) || args[1].is_a?(Prism::KeywordHashNode)) && args[1].elements.empty?
        V.new(hold("rt.w_fetch(mut cx.rt, #{me.code}, #{settle(expr(args[0])).code})?", :node).code, :params)
      when :dig
        keys = args.map { |x| k = expr(x); k.lit.is_a?(Symbol) || k.lit.is_a?(String) ? text(k.lit.to_s) : %i[str sym].include?(k.type) ? settle(k).code : nope("params.dig by #{show(k.type)}", n) }
        hold("rt.w_dig(mut cx.rt, #{me.code}, [#{keys.join(", ")}])?", [:opt, :str])
      when :key?, :has_key?, :include?, :member?
        return nil unless args.size == 1
        V.new("(cx.rt.param(#{me.code}, #{settle(expr(args[0])).code}) != 0)", :bool)
      when :[]
        # A name that holds a hash or a list is not text, and not nothing either.
        hold("rt.w_plain(mut cx.rt, #{me.code}, #{settle(expr(args[0])).code})?", [:opt, :str])
      when :to_unsafe_h, :to_unsafe_hash, :permit!, :to_h, :to_hash then nope("params.#{n.name}: every parameter, let through or not", n)
      when :permitted? then V.new("false", :bool, false)
      else super end
    end

    # What a permit let through: asked by name, or handed on as a hash of texts.
    def attrs_call(me, n, args, used)
      spec = me.type[1]
      names = spec.map { name_of(_1) }
      plain = spec.reject { _1.is_a?(Array) }
      case n.name
      when :[]
        k = args.size == 1 && expr(args[0]).lit or return nil
        return NIL unless names.include?(k.to_s)
        return hold("rt.w_num(mut cx.rt, #{me.code}, #{text(k.to_s)})?", [:opt, :int]) if spec.include?([k.to_s, :num])
        nope("`[]` of #{k}, which holds more than one value", n) unless plain.include?(k.to_s)
        hold("rt.w_scalar(mut cx.rt, #{me.code}, #{text(k.to_s)})?", [:opt, :str])
      when :[]=, :store
        # given[:name] = value: the value stands where the request's own would, for whoever is given `given` next. The
        # name that holds it learns that the name is let through.
        return nil unless args.size == 2 && ((k = expr(args[0]).lit).is_a?(String) || k.is_a?(Symbol))
        k = k.to_s
        x = settle(expr(args[1]))
        x = held(x) unless x.type == :nil || !x.lit.nil?
        form = put_form(k, x)
        nope("#{show(x.type)} put among what a request sent", n) unless %i[str safe nil int].include?(bare(x.type))
        now = spec.find { name_of(_1) == k }
        nope("`[]=` of #{k}, which holds more than one value", n) if now.is_a?(Array) && now[1] != :num
        want = now.nil? ? spec + [form] : now == form || now.is_a?(Array) ? spec : form.is_a?(Array) ? spec.map { _1 == now ? form : _1 } : spec
        if want != spec
          grow(n, [:attrs, want]) or nope("`[]=` on what a request sent, which no name holds", n)
          return x
        end
        put_among(held(me), k, x, n)
        x
      when :key?, :has_key?, :include?, :member?
        k = args.size == 1 && expr(args[0]).lit or return nil
        return V.new("false", :bool, false) unless names.include?(k.to_s)
        V.new("(cx.rt.param(#{me.code}, #{text(k.to_s)}) != 0)", :bool) # what a permit let through is all that is there
      when :permitted? then V.new("true", :bool, true)
      when :slice, :except
        # The same names are let through as before: which of them are there is known when the program runs.
        ks = args.flat_map { spec_of(_1, n) }.map { name_of(_1) }
        hold("rt.w_only(mut cx.rt, #{me.code}, [#{ks.map { text(_1) }.join(", ")}], #{n.name == :slice})", me.type)
      when :permit
        ks = args.flat_map { spec_of(_1, n) }
        inner = spec.select { |x| ks.any? { name_of(_1) == name_of(x) && kind_code(_1) == kind_code(x) } }
        hold("rt.w_permit(mut cx.rt, #{me.code}, #{lists_of(inner)})?", [:attrs, inner])
      when :delete
        k = args.size == 1 && expr(args[0]).lit or return nil
        return NIL unless names.include?(k.to_s)
        nope("`delete` of #{k}, which holds more than one value", n) unless plain.include?(k.to_s)
        hold("rt.w_take(mut cx.rt, #{me.code}, #{text(k.to_s)})?", [:opt, :str])
      when :merge
        o = args.size == 1 && expr(args[0])
        nope("`merge` of #{args[0]&.slice}", n) unless o && o.type == :options && o.lit.values.none? { maybe(_1) }
        more = o.lit.transform_values { |x| x = settle(x); x = settle(to_text(x)) unless bare(x.type) == :int; %i[str safe int].include?(bare(x.type)) || x.type == :nil ? x : nope("`merge` of #{show(x.type)} into what a request sent", n) }
        q2 = hold("rt.w_only(mut cx.rt, #{me.code}, [], false)", me.type)
        more.each { |key, x| put_among(q2, key.to_s, x, n) }
        V.new(q2.code, [:attrs, spec.reject { more.key?(name_of(_1).to_sym) } + more.map { |key, x| put_form(key.to_s, x) }])
      when :to_h, :to_hash
        nope("`#{n.name}` of parameters, some of which hold more than one value", n) unless spec == plain
        h = hash_new(:str, [:opt, :str])
        p = tmp
        emit "let #{p} = cx.rt.params[#{me.code}.to_u64()].first"
        emit "while #{p} != 0 {"
        emit "let kind#{p} = cx.rt.params[#{p}.to_u64()].kind"
        emit "if cx.rt.include(cx.rt.params[#{p}.to_u64()].key, #{text("(")}) { fail cx.rt.elsewhere(\"a value sent in several parts\") }"
        emit "if kind#{p} == rt.NUM || kind#{p} == rt.BOOL { fail cx.rt.elsewhere(\"a number or true/false sent as JSON, read as text\") }"
        emit "if (kind#{p} == rt.TEXT || kind#{p} == rt.NULL) && (#{plain.empty? ? "false" : plain.map { "cx.rt.reads(cx.rt.params[#{p}.to_u64()].key, #{q(_1)})" }.join(" || ")}) {"
        hash_put(h, V.new("cx.rt.params[#{p}.to_u64()].key", :str), V.new("(if kind#{p} == rt.TEXT { Option<rt.S>.Some(cx.rt.params[#{p}.to_u64()].val) } else { .None })", [:opt, :str]))
        emit "}"
        emit "#{p} = cx.rt.params[#{p}.to_u64()].next"
        emit "}"
        h
      when :empty?, :blank?, :present?, :any?
        return nil if n.block || args.any?
        t = "rt.w_any(cx.rt, #{me.code}, [#{spec.map { text(name_of(_1)) }.join(", ")}], [#{spec.map { "#{kind_code(_1)}u8" }.join(", ")}])"
        V.new(%i[present? any?].include?(n.name) ? t : "!#{t}", :bool)
      end
    end
  end
end
