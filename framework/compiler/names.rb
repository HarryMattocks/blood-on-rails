# frozen_string_literal: true
require "zlib"
# Small things of Ruby and Active Record that pages lean on:
#
# - record[:name] and record[name] (read_attribute): the column, read past nothing of the app's own. A name that is
#   worked out is read where the source shows every name it can be: a method that ends in `cond ? :a : :b`, however
#   it is reached. Any other name is Rails' to read.
# - nil.to_h and nil.to_a: the empty hash and the empty list.
# - `self` in a class of CurrentAttributes, and an empty list where one of several kinds is expected.
module Bor
  module Names
    # The texts and symbols an expression can come to, when the source spells them all out; nil when it does not.
    def written_ends(node, klass, single, depth = 0)
      return nil if depth > 4 || node.nil?
      case node
      when Prism::SymbolNode, Prism::StringNode then [node.unescaped]
      when Prism::ParenthesesNode, Prism::ElseNode then written_ends(node.is_a?(Prism::ElseNode) ? node.statements : node.body, klass, single, depth)
      when Prism::StatementsNode then node.body.size == 1 ? written_ends(node.body[0], klass, single, depth) : nil
      when Prism::IfNode, Prism::UnlessNode
        a = written_ends(node.statements, klass, single, depth)
        b = written_ends(node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause, klass, single, depth)
        a && b ? a + b : nil
      when Prism::CallNode
        return nil if node.block || klass.nil?
        r = node.receiver
        of_class = r.is_a?(Prism::CallNode) && r.name == :class && r.arguments.nil? && (r.receiver.nil? || r.receiver.is_a?(Prism::SelfNode))
        return nil unless r.nil? || r.is_a?(Prism::SelfNode) || of_class
        d = @app.find_def(klass, node.name, singleton: single || of_class)
        return nil unless d && d != :none && d.respond_to?(:node) && d.node.is_a?(Prism::DefNode)
        written_ends(d.node.body, klass, single || of_class, depth + 1)
      end
    rescue StandardError
      nil
    end

    def obj_call(me, n, args, used)
      if args.empty? && n.block.nil? && %i[to_param friendly_id].include?(n.name) && me.type.is_a?(Array) && me.type[0] == :obj && (f = friendly_of(me.type[1]))
        return friendly_param(held(me), f) if n.name == :to_param && friendly_param?(me.type[1])
        return V.new("#{rec(held(me))}.c_#{f[:field]}", [:opt, :str]) if n.name == :friendly_id && ((d = @app.find_def(me.type[1], :friendly_id)).nil? || d.file.to_s.include?("/friendly_id"))
      end
      # promoter.tournament_ids: the ids of what it has many of, asked of the database as Rails asks (pluck of the key).
      if args.empty? && n.block.nil? && n.name.to_s.end_with?("_ids") && me.type[1].is_a?(String) && !@app.find_def(me.type[1], n.name) && cols(me.type[1]).none? { _1.name == n.name.to_s } &&
         (r = @app.reflection(me.type[1], n.name.to_s.delete_suffix("_ids").pluralize)) && r.macro == :has_many
        many = obj_call(held(me), Relations::CallLike.new(n, r.name), [], true) or nope("`#{n.name}` on #{show(me.type)}", n)
        pluck = Prism.parse("x.pluck(:#{r.klass.primary_key rescue "id"})").value.statements.body[0]
        return typed_call(settle(many), pluck, pluck.arguments.arguments, true) || nope("`#{n.name}` on #{show(me.type)}", n)
      end
      text_enum_read(me.type[1], n, args)
      asked = text_enum_asked(me, n, args) and return asked
      c = me.type[1]
      return super unless %i[[] read_attribute].include?(n.name) && args.size == 1 && n.block.nil? && c.is_a?(String) && !@app.find_def(c, n.name)
      names = cols(c).map(&:name)
      read = lambda do |name|
        nope("#{c}##{name} read by its name, past a reader of the app's own", n) if @app.find_def(c, name.to_sym)
        nope("#{name}, which is no column of #{c}, read by its name", n) unless names.include?(name)
        typed_call(me, Hashes::Rewritten.new(n, [], nil, name.to_sym), [], true) || nope("#{c}##{name} read by its name", n)
      end
      k = expr(args[0])
      if (k.lit.is_a?(Symbol) || k.lit.is_a?(String)) && !k.parts
        # A written name is read as it was before (a column a query named among them); a column nothing read yet, here.
        return super unless names.include?(k.lit.to_s)
        r = super
        return r.nil? ? read.(k.lit.to_s) : r
      end
      ends = args[0].is_a?(Prism::Node) ? written_ends(args[0], @app.model(c), @fn.kind == :module) : nil
      nope("an attribute of #{c} read by a name that is worked out", n) unless ends && %i[sym str].include?(settle(k).type)
      me, k = held(me), held(settle(k))
      rows = ends.uniq.map { |name| code, v = lines { real(read.(name)) }; [name, code, v] }
      t = rows.map { _3.type }.reduce { |a, b| join(a, b) }
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}"
      rows.each_with_index do |(name, code, v), i|
        emit "#{"else " if i.positive?}if cx.rt.same(#{k.code}, #{text(name)}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(v, t, n).code}" unless v.type == :never || v.type == :nil
        emit "}"
      end
      emit "else { fail cx.rt.elsewhere(\"an attribute read by a name the source does not show\") }"
      V.new(r, t)
    end

    # In a class of CurrentAttributes `self` is whoever the class hands its attributes out for: self.cart ||= {} is
    # Current.cart ||= {}.
    def current_self? = @fn.me.nil? && @fn.kind == :current && @fn.mod.is_a?(Class) && @fn.mod < ActiveSupport::CurrentAttributes
    def on_self_node(n) = current_self? ? V.new(nil, [:class, @fn.mod]) : super
    def on_call_or_write_node(n)
      r = super
      n.receiver.is_a?(Prism::SelfNode) && current_self? ? rooted(r, @fn.mod, n.read_name) : r
    end
    # |first, *middle, last| given one list whose length is known only when the program runs: the first ones by their
    # places, the last ones from the end, and where there are too few for them all, what is there in its order.
    def block_params(n, args, lambda = false)
      ps = n.parameters
      p = ps.is_a?(Prism::BlockParametersNode) ? ps.parameters : nil
      plain = p && p.rest.is_a?(Prism::RestParameterNode) && p.optionals.empty? && p.keywords.empty? && !p.keyword_rest && !p.block && (p.requireds.size + p.posts.size).positive?
      return super unless plain && !lambda && args.size == 1 && !args[0].parts && !args[0].lit.is_a?(Array) && args[0].type != :nil
      v = settle(args[0])
      return super(n, [v], lambda) unless arr?(v.type) && v.type[1] != :nil
      v = held(v)
      out = {}
      (ps.locals || []).each { out[_1.name] = NIL }
      np, nq = p.requireds.size, p.posts.size
      t = v.type[1]
      size, from = tmp, tmp
      emit "let #{size}: u64 = #{len(v)}"
      emit "let #{from}: u64 = if #{size} >= #{np + nq}u64 { #{size} - #{nq}u64 } else { #{np}u64 }"
      p.requireds.each_with_index { |r, i| take(out, r, index_of(v, from_ruby(i))) }
      if p.rest.name
        tail = hold("#{arrays(t)}_new([])", v.type)
        i = tmp
        emit "for #{i} in #{np}u64..std.num.max(#{from}, #{np}u64) { let x = #{at(v, i)}\n#{slot(arrays(t), tail)}.push(x) }"
        out[p.rest.name] = tail
      end
      p.posts.each_with_index { |r, j| take(out, r, index_of(v, V.new("(#{from} + #{j}u64).to_i64()", :int))) }
      out
    end
    # {} beside a hash the app's own Ruby gave (request.get? ? {} : kept(request.filtered_parameters)): the empty
    # hash as JSON has it. (Not beside a column's value: `self.settings ||= {}` is a write, with rules of its own.)
    EMPTY_HASH = [:hash, :never, :never].freeze
    def join(a, b, at = nil)
      # The changes of a record of one class, all of its columns (none cut away by slice or except): which columns
      # the compiler holds may grow from one pass to the next, and the kind with them.
      if changes_kind?(a) && changes_kind?(b) && a != b && a[1] == b[1] && a[2] == b[2] && a[4] == b[4] && a[6].nil? && b[6].nil? && (a[5].nil? == b[5].nil?)
        names = cols(a[1]).map(&:name)
        return [*a[0..2], names, a[4], *(a[5] ? [names & (a[5] | b[5])] : [])] if (a[3] - names).empty? && (b[3] - names).empty?
      end
      return a if bare(a) == :jsonx && b == EMPTY_HASH
      return b if bare(b) == :jsonx && a == EMPTY_HASH
      super
    end
    # [] where one of several kinds is expected, one of them a list: the empty list of that kind.
    def coerce(v, t, node = nil)
      return V.new(opt?(t) ? "Option.Some(#{text("{}")})" : text("{}"), t) if v.type == EMPTY_HASH && bare(t) == :jsonx
      if any?(t) && arr?(v.type) && v.type[1] == :nil && (ls = kinds_of(t).select { arr?(_1) }).size == 1
        return as_any(hold("#{arrays(ls[0][1])}_new([])", ls[0]), t)
      end
      super
    end

    # A time, a date, or one of them that may be nil or one of several kinds, as a piece of a text: its words are made
    # before the text around it is begun. Made in the middle, they were written into that text as well.
    CLOCKED = %i[time date ztime].freeze
    def ready(p)
      return super unless p.is_a?(V) && !p.parts
      return time_words(p) if p.type == :time
      if opt?(p.type) && CLOCKED.include?(p.type[1])
        p = held(p)
        x, r = tmp, tmp
        code, w = lines { settle(V.new(nil, :str, nil, [V.new(x, p.type[1])])) }
        emit "let #{r}: Option<rt.S> = .None"
        emit "if #{p.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = .Some(#{w.code})"
        emit "}"
        return V.new(r, [:opt, :str])
      end
      if any?(p.type) && kinds_of(p.type).any? { CLOCKED.include?(_1) }
        return fan(held(p)) { |x| x.type == :nil ? V.new(text(""), :str) : settle(V.new(nil, :str, nil, [x])) }
      end
      super
    end
    # reselect(:column): what is asked of the rows anew; here, as with select, the one column a condition looks at.
    # ---------- friendly_id ----------

    # A model with `friendly_id :title, use: :slugged`: what the gem was told, read off the class. The gem's own code
    # is not followed (it reads what the class holds, which only the class knows): what it does for a slug is written
    # here, from friendly_id 5.x's finder_methods.rb and base.rb.
    def friendly_of(c)
      return nil unless c.is_a?(String)
      ((@friendly ||= {})[c] ||= [begin
        k = @app.model(c)
        cfg = defined?(FriendlyId) && k.respond_to?(:friendly_id_config) && k.singleton_class.include?(FriendlyId) ? k.friendly_id_config : nil
        if cfg
          more = %i[history scoped finders simple_i18n].select { |m| (cfg.uses?(m) rescue true) }
          field = cfg.query_field.to_s
          why = more.any? ? "with #{more.join(", ")}" : !cols(c).any? { _1.name == field && _1.type == :str } ? "whose #{field} is no text held here" :
                !cols(c).any? { _1.name == "id" && _1.type == :int } ? "whose key is no whole number" :
                @app.find_def(c, :parse_friendly_id, singleton: true) ? "with a parse_friendly_id of its own" : !Gem::Requirement.new("~> 5.5").satisfied_by?(Gem.loaded_specs["friendly_id"]&.version || Gem::Version.new("0")) ? "of a version not read here" : nil
          { field:, why:, routes: cfg.routes == :friendly, base: cfg.base, column: (cfg.slug_column.to_s rescue field) }
        end
      end])[0]
    end
    # relation.friendly.find(id), as the gem finds: an id that is a whole number in a text ("12") by the slug first
    # and then by the key; any other text by the slug, and no record is RecordNotFound; a whole number by the key.
    # A text that Ruby's Integer() may read although it is not written as Ruby writes a number is Rails'.
    def friendly_find(me, n, id, f)
      c = me.type[1]
      return nil unless me.code && %i[str safe].include?(bare(id.type))
      q = held(me)
      id = held(id)
      out, s = tmp, tmp
      emit "let #{out}: Option<u32> = Option<u32>.None"
      emit "if cx.rt.rels[#{q.code}.to_u64()].friendly {"
      emit(opt?(id.type) ? "let .Some(#{s}) = #{id.code} else { fail cx.rt.elsewhere(\"friendly.find of nil\") }" : "let #{s} = #{id.code}")
      emit "#{out} = #{model_fn(c, :first, "any")}(mut cx, cx.rt.rel_where(#{q.code}, #{text("#{cq(c, f[:field])} = ?")}, [rt.Bind.Text(#{s})]))?"
      emit "if #{out} is .None {"
      emit "if cx.rt.plain_int(#{s}) { #{out} = #{model_fn(c, :first, "any")}(mut cx, cx.rt.rel_where(#{q.code}, #{text("#{cq(c, "id")} = ?")}, [rt.int_bind(cx.rt.cast_int(#{s}))]))? }"
      emit "else if cx.rt.int_like(#{s}) { fail cx.rt.elsewhere(\"friendly.find of a text Ruby may read as a number\") }"
      emit "else { fail cx.rt.raise(.NotFound, #{q("can't find record with friendly id")}) }"
      emit "}"
      emit "} else {"
      emit "#{out} = #{model_fn(c, :first, "any")}(mut cx, cx.rt.rel_where(#{q.code}, #{text("#{cq(c, "id")} = ?")}, [rt.int_bind(#{as_id(V.new(id.code, id.type == :safe ? :str : id.type == [:opt, :safe] ? [:opt, :str] : id.type))})]))?"
      emit "}"
      must_find(V.new(out, [:opt, [:obj, c]]), c)
    end
    # record.to_param where friendly_id's own stands: the slug where there is one, else the key.
    def friendly_param?(c) = (f = friendly_of(c)) && f[:routes] && (d = @app.find_def(c, :to_param)) && d.file.to_s.include?("/friendly_id") ? f : nil
    def friendly_param(me, f)
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      emit "if #{rec(me)}.c_#{f[:field]} is .Some(w) && !cx.rt.blank(w) { #{out} = w } else {"
      code, key = lines { settle(V.new(nil, :str, nil, [need(V.new("#{rec(me)}.c_id", [:opt, :int]), :to_param)])) }
      @fn.lines.concat(code)
      emit "#{out} = #{key.code} }"
      V.new(out, :str)
    end
    # What friendly_id runs around a save (slugged.rb). A slug is made where the model says one is due (its own
    # should_generate_new_friendly_id?, or the gem's: no slug yet and something to make it from): making it asks the
    # database for the slugs taken and may add a code of chance, so that save is Rails'. A record that keeps its
    # slug is saved here. After a validation the gem puts a changed slug back where it has an error: a slug that
    # was changed and is to be looked at again is Rails' too.
    def call_def(d, me, args, node, **rest)
      who = me || @fn.me
      f = d.respond_to?(:file) && d.file.to_s.include?("/friendly_id") && d.node.respond_to?(:name) && who && who.type.is_a?(Array) && who.type[0] == :obj ? friendly_of(who.type[1]) : nil
      return super unless f && !f[:why] && f[:column] == f[:field]
      # The words no slug may be (reserved.rb: an exclusion whose list is asked of the class): the list as it is.
      if d.file.to_s.end_with?("friendly_id/reserved.rb") && args.size <= 1
        words = Array(@app.model(who.type[1]).friendly_id_config.reserved_words)
        nope("reserved words that are not texts", node) unless words.all?(String)
        return list_of(words.map { from_ruby(_1) })
      end
      case d.node.name
      when :should_generate_new_friendly_id?
        return super unless args.empty? && f[:base]
        who = held(who)
        base = settle(obj_call(who, call_named(f[:base].to_s), [], true) || nope("#{f[:base]}, which friendly_id makes a slug from", node))
        base = held(base) unless base.type == :nil
        none = base.type == :nil ? "true" : opt?(base.type) ? "(#{base.code} is .None)" : any?(base.type) ? nope("whether #{f[:base]} is nil, a value of several kinds", node) : "false"
        V.new("(#{rec(who)}.c_#{f[:field]} is .None && !(#{none}))", :bool)
      when :set_slug
        return super unless args.empty?
        who = held(who)
        due = settle(obj_call(who, call_named("should_generate_new_friendly_id?"), [], true) || nope("should_generate_new_friendly_id?", node))
        emit "if #{truth(due)} { fail cx.rt.elsewhere(\"a slug that friendly_id makes\") }"
        Overrides::NIL
      when :unset_slug_if_invalid
        return super unless args.empty?
        emit "if #{changed?(held(who), f[:field]).code} { fail cx.rt.elsewhere(\"a slug that was changed, which friendly_id looks at again after a validation\") }"
        Overrides::NIL
      else super
      end
    end
    def param_of(v)
      v = need(v, :to_param)
      if v.type.is_a?(Array) && v.type[0] == :obj && (f = friendly_param?(v.type[1]))
        return hold("url_part(mut cx, #{friendly_param(held(v), f).code})", :str)
      end
      super
    end

    def rel_call(me, n, args, used)
      if (f = friendly_of(me.type[1]))
        if n.name == :friendly && args.empty? && n.block.nil?
          nope("friendly of #{me.type[1]}, a friendly_id #{f[:why]}", n) if f[:why]
          return hold("cx.rt.rel_friendly(#{(me.code ? me : rel_new(me.type[1])).code})", [:rel, me.type[1]])
        end
        if n.name == :find && args.size == 1 && n.block.nil? && me.code && !f[:why]
          id = settle(expr(args[0]))
          found = friendly_find(me, n, id, f) and return found
          return super(me, Hashes::Rewritten.new(n, [given(id, n)], nil, :find), [given(id, n)], used)
        end
      end
      scoped = text_enum_scope(me, n, args) and return scoped
      # select(*columns) that leaves some columns out: the records are read whole here. They answer the same for
      # every column that was asked for; one that was left out is there too, where Rails would raise.
      if n.name == :select && n.block.nil? && args.any?(Prism::SplatNode)
        # *(names).map { arel_table[_1] }: each name as the table's own column, which says no more than the name.
        cols_of = args
        if args.size == 1 && (m = args[0].expression).is_a?(Prism::CallNode) && m.name == :map && m.arguments.nil? && m.receiver && m.block.is_a?(Prism::BlockNode) && m.block.body.is_a?(Prism::StatementsNode) &&
           m.block.body.body.size == 1 && (b = m.block.body.body[0]).is_a?(Prism::CallNode) && b.name == :[] && b.receiver.is_a?(Prism::CallNode) && b.receiver.name == :arel_table && b.receiver.receiver.nil? &&
           b.arguments&.arguments&.size == 1 && (b.arguments.arguments[0].is_a?(Prism::LocalVariableReadNode) || b.arguments.arguments[0].is_a?(Prism::ItLocalVariableReadNode))
          cols_of = [Struct.new(:expression).new(m.receiver)]
        end
        names = begin
          column_list(me.type[1], cols_of, n)
        rescue Blocked, Refused
          raise
        rescue Unsupported
          nil
        end
        return hold("cx.rt.rel_copy(#{me.code})", me.type) if names.is_a?(Array) && names.any? && names.all? { |x| (x.is_a?(String) || x.is_a?(Symbol)) && cols(me.type[1]).any? { _1.name == x.to_s } }
      end
      return super unless n.name == :reselect && n.block.nil? && args.any? && args.none? { _1.is_a?(Prism::SplatNode) || _1.is_a?(Prism::KeywordHashNode) }
      super(me, Hashes::Rewritten.new(n, args, nil, :select), args, used)
    end
    # A set beside a set that may be nil: nil there is Ruby's own error. A set is one of the kinds a value may be of.
    def other_list(v, n)
      v = real(v)
      v = need(v, :to_set) if opt?(v.type) && (set?(v.type[1]) || arr?(v.type[1]))
      super(v, n)
    end
    # hash.except(*keys) for keys known only when the program runs (a list or a set): the hash without them.
    def hash_call(me, n, args, used)
      # reverse_merge(other), with_defaults(other): other first, and what this hash has over it. With `!` this hash
      # becomes that.
      if %i[reverse_merge reverse_merge! with_defaults with_defaults!].include?(n.name) && args.size == 1 && n.block.nil? && !args[0].is_a?(Prism::SplatNode)
        o = real(expr(args[0]))
        o = there_or_rails(o, "a hash filled up from nil") if opt?(o.type) && hash?(o.type[1])
        nope("#{n.name} of #{show(o.type)}", n) unless hash?(o.type)
        me, o = held(me), held(o)
        bang = n.name.end_with?("!")
        return me if bang && !widen(me, o.type[1], o.type[2], n)
        kt, vt = bang ? [me.type[1], me.type[2]] : [join(me.type[1], o.type[1]), join(me.type[2], o.type[2])]
        out = hash_copy(o, kt, vt)
        hash_merge(out, me)
        return out unless bang
        emit "cx.h_all[#{me.code}.to_u64()] = cx.h_all[#{out.code}.to_u64()]"
        return me
      end
      return super unless n.name == :except && args.size == 1 && args[0].is_a?(Prism::SplatNode) && n.block.nil? && args[0].expression
      l = real(expr(args[0].expression))
      return super if l.parts && l.parts[0] == :list
      without_keys(held(me), l, n)
    end
    # A method of a module that only asks what the schema and the constants are (`defined?(Sport::Event) &&
    # Tournament.column_names.include?("event_id")`) is answered here as the compiler answers everything about the
    # schema: from the schema the app was built with. So the build knows which way such a question goes.
    UNSURE = Object.new.freeze
    def schema_answer(x, mod)
      case x
      when Prism::StatementsNode then x.body.size == 1 ? schema_answer(x.body[0], mod) : UNSURE
      when Prism::ParenthesesNode then x.body ? schema_answer(x.body, mod) : UNSURE
      when Prism::TrueNode then true
      when Prism::FalseNode then false
      when Prism::DefinedNode
        return UNSURE unless x.value.is_a?(Prism::ConstantReadNode) || x.value.is_a?(Prism::ConstantPathNode)
        @app.const(x.value.slice.delete_prefix("::"), mod).nil? ? nil : :defined
      when Prism::AndNode
        l = schema_answer(x.left, mod)
        l.equal?(UNSURE) || !l ? l : schema_answer(x.right, mod)
      when Prism::OrNode
        l = schema_answer(x.left, mod)
        l.equal?(UNSURE) || l ? l : schema_answer(x.right, mod)
      when Prism::CallNode
        if x.name == :! && x.receiver && x.arguments.nil?
          v = schema_answer(x.receiver, mod)
          return v.equal?(UNSURE) ? v : !v
        end
        return UNSURE unless x.name == :include? && x.block.nil? && x.arguments&.arguments&.size == 1 && x.arguments.arguments[0].is_a?(Prism::StringNode) && (r = x.receiver).is_a?(Prism::CallNode) &&
                             r.name == :column_names && r.arguments.nil? && r.block.nil? && (r.receiver.is_a?(Prism::ConstantReadNode) || r.receiver.is_a?(Prism::ConstantPathNode))
        k = @app.const(r.receiver.slice.delete_prefix("::"), mod)
        return UNSURE unless k.is_a?(Class) && defined?(ActiveRecord::Base) && k < ActiveRecord::Base && !k.abstract_class?
        names = (@app.columns(k.name).map(&:name) - k.ignored_columns.map(&:to_s) rescue nil)
        names.nil? || names.empty? ? UNSURE : names.include?(x.arguments.arguments[0].unescaped)
      else UNSURE
      end
    end
    # An app's action by the name of `cookies` stands in Rails' way: Rails itself never calls the controller's
    # `cookies` (it reads the request's jar), so such a controller is compiled; whoever does call it there, the app
    # or a page through the helper, would be given the action, which is Rails' to run (`controller.cookies` in a page
    # is the action as any other method of the controller: rich.rb).
    def own_cookies?(cls) = !!(cls && (k = Object.const_get(cls) rescue nil) && k.is_a?(Class) && hook(k, :cookies))
    def do_cookies(n, a)
      # (What is compiled once for several controllers is shared only among those with the same answer here.)
      note(:own, :cookies, :controller)
      nope("cookies, which the app has an action of that name for", n) if own_cookies?(@fn.raw_cls || @fn.cls)
      super
    end
    # form_with(local: false): whether the form is one the page's script sends. Rails takes anything but nil and
    # false for local; with none given its setting says (form_with_generates_remote_forms). A form so sent carries
    # its token like any other unless the app says otherwise (embed_authenticity_token_in_remote_forms = false),
    # which is Rails' then.
    def form_remote?(o, html, n)
      facts.same(["form_ways"], "how the app has Rails write its forms")
      ways = facts.answer(["form_ways"])
      nope("form_with in an app whose forms are written with other settings (#{ways})", n) unless ways.start_with?("ids=true utf8=false ")
      local = o[:local]
      remote =
        if !o.key?(:local) then ways.include?(" remote=true ")
        elsif local.type == :nil || local.lit == false then true
        elsif !local.lit.nil? then false
        else nope("form_with with local: that is worked out", n)
        end
      return false unless remote
      nope("form_with of a form the page's script sends, in an app that leaves its token out", n) if ways.end_with?(" embed=false")
      nope("form_with with local: false and a data-remote of its own", n) if html.key?(:"data-remote") || html.key?(:remote)
      true
    end
    # The controller's and the action's names as the words they are for this page, where a name is made of them: the
    # code of a concern, which otherwise asks them of the page while it runs, is then this controller's (this action's)
    # alone.
    def known_here
      was, @here_known = @here_known, true
      yield
    ensure
      @here_known = was
    end
    def here(what)
      return super unless @here_known && %i[controller view].include?(@fn.kind) && Pages::HERE.key?(what)
      k = Object.const_get(@fn.cls)
      from_ruby(what == :action_name ? @fn.action.to_s : k.public_send(what))
    end
    def free_call(n, args, used)
      # instance_variable_get("@#{controller_name.singularize}") in a controller or a page: the variable of that name,
      # where the name is known here; nothing where nobody gave it a value.
      if n.name == :instance_variable_get && n.receiver.nil? && n.block.nil? && args.size == 1 && %i[controller view].include?(@fn.kind)
        name = known_here { known_text(expr(args[0])) } or nope("instance_variable_get of a name that is worked out", n)
        nope("instance_variable_get of #{name.inspect}", n) unless name.match?(/\A@[a-z_]\w*\z/)
        return expr(Prism.parse(name).value.statements.body[0])
      end
      # render pdf: ... is wicked_pdf's to make, where the app has that gem (overrides.rb, PASSED_ON).
      if %i[render render_to_string].include?(n.name) && n.receiver.nil? && defined?(::WickedPdf::PdfHelper) && (h = args[0]) && (h.is_a?(Prism::KeywordHashNode) || h.is_a?(Prism::HashNode)) &&
         h.elements.any? { |x| !x.is_a?(Prism::AssocNode) || !(x.key.is_a?(Prism::SymbolNode) || x.key.is_a?(Prism::StringNode)) || x.key.unescaped == "pdf" }
        nope("#{n.name} with pdf:, or with names that are worked out, which wicked_pdf may take", n)
      end
      if n.receiver.nil? && args.empty? && n.block.nil? && @fn.mod.is_a?(Module) && !@fn.mod.is_a?(Class) && @fn.mod.respond_to?(n.name) && (d = @app.find_def(@fn.mod, n.name, singleton: true)) &&
         d.node.parameters.nil? && d.node.body
        says = schema_answer(d.node.body, @fn.mod)
        # What defined? itself says is a word, not true: only a plain yes, no or nil is given back.
        return from_ruby(says) if says == true || says == false || says.nil?
      end
      super
    end
    # Model.insert({ ... }): one row written past the model (no validations, no callbacks, no defaults but the
    # table's own), skipped where it would break a unique index, as Rails writes it. The times are the app's to give
    # where the table has them. What it gives back is only ever something that is there.
    def show(t) = t == :fparams ? "the request's filtered parameters" : t == :pfilter ? "the request's filter" : t == :row_written ? "what insert gives back" : t == :far_class ? "the class of an error the app's Ruby raised" : far_const?(t) ? "the constant #{t[1]}, an object of a gem" : super
    def blood(t) = t == :fparams || t == :pfilter ? "i64" : t == :row_written ? "bool" : t == :far_class ? "rt.S" : super
    def unitable?(t) = set?(t) || t == :row_written || super
    def insert_rows(me, n, args)
      c = me.type[1]
      return super unless n.name == :insert && args.size == 1 && n.block.nil? && (args[0].is_a?(Prism::HashNode) || args[0].is_a?(Prism::KeywordHashNode))
      h = expr(args[0])
      return super unless h.type == :options && h.lit.is_a?(Hash) && h.lit.any? && h.lit.values.none? { maybe(_1) }
      given = h.lit.map do |k, v|
        col = cols(c).find { _1.name == k.to_s } or nope("insert of #{k}, which is no column of #{c} the compiler writes", n)
        nope("insert of #{k}, a #{show(col_type(c, col))}", n) if col.type.is_a?(Array) || col.type == :json
        [col, v]
      end
      stamps = %w[created_at updated_at created_on updated_on].select { |s| @app.columns(c).any? { _1.name == s } } - given.map { _1[0].name }
      nope("insert without #{stamps.join(", ")}, which Rails then fills in", n) if stamps.any?
      vals = given.map { |col, v| x = settle(v); x.type == :nil ? "rt.Bind.Null" : bind(for_column(c, col, x, n)) }
      st = tmp
      emit "cx.rt.writes()?"
      emit "let #{st}: u64 = cx.rt.sql(#{text("INSERT INTO #{tq(c)} (#{given.map { "\"#{_1[0].name}\"" }.join(", ")}) VALUES (#{given.map { "?" }.join(", ")}) ON CONFLICT DO NOTHING")})?"
      vals.each_with_index { |b, i| emit "cx.rt.bind(#{st}, #{i + 1}, #{b})" }
      emit "cx.rt.run(#{st})?"
      emit "cx.w.wrote += 1"
      V.new("true", :row_written)
    end
    # One of several kinds where a list is wanted: the list it is when it is one (a list out of the cache too);
    # anything else is Ruby's own error, so Rails answers.
    def as_list(me)
      return super unless any?(me.type)
      fan(held(settle(me))) { |x| x.type == :mvl ? from_cached(x.code, [:arr, cache_plain], nil) : arr?(x.type) ? x : nope("#{show(x.type)}, where a list is wanted") }
    end
    # name ||= :itself.to_proc, in a method given a block under that name: the block is there, and stays.
    def on_local_variable_or_write_node(n)
      v = @fn.vars[n.name]
      v && v.type == :proc && v.code.nil? && v.lit ? v : kept_too(n, v) { super }
    end
    def on_local_variable_and_write_node(n) = kept_too(n, @fn.vars[n.name]) { super }
    # name ||= x, where the name is a block's own (or a method's): giving it a value makes a place for it that is not
    # where it came in. On the path that keeps what it had, that place must be given what it had, or the name would
    # still say what it said the last time round.
    def kept_too(n, before)
      r = yield
      after = @fn.vars[n.name]
      set_local(n.name, r, n) if before && after && r.is_a?(V) && r.code && before.code && before.code != after.code && r.code != after.code
      r
    end
    # A time zone is of its own class: neither a text nor a time.
    # (What is always nil is of nil's class; so is what never comes to be.)
    def ruby_kind(t) = t == :zone ? [ActiveSupport::TimeZone] : %i[nil never].include?(t) ? [NilClass] : super
    # pairs.to_h { ... }.except(nil): Ruby keeps a pair under nil for a moment and drops it; a hash here has no nil
    # for a key, so the pair is never put in.
    def expr(node, used: true)
      # Math.log2(n).round of a whole number: worked out in whole numbers, which says what the fraction would for
      # every n up to a million; past that, and for nothing or less, Rails answers.
      if node.is_a?(Prism::CallNode) && node.name == :round && node.arguments.nil? && node.block.nil? && !node.safe_navigation? && (l = node.receiver).is_a?(Prism::CallNode) &&
         l.name == :log2 && l.receiver&.slice == "Math" && l.block.nil? && l.arguments&.arguments&.size == 1 && @app.const("Math", @fn.mod) == ::Math
        x = settle(expr(l.arguments.arguments[0]))
        return hold("rt.w_log2_round(mut cx.rt, #{x.code})?", :int) if x.type == :int
        nope("Math.log2(#{show(x.type)}).round", node)
      end
      # makers.slice(*names).transform_values(&:call), of blocks written out under names: each one asked for is run,
      # in the order they are asked for, once.
      if node.is_a?(Prism::CallNode) && node.name == :transform_values && node.arguments.nil? && node.block.is_a?(Prism::BlockArgumentNode) && node.block.expression.is_a?(Prism::SymbolNode) &&
         node.block.expression.unescaped == "call" && (sl = node.receiver).is_a?(Prism::CallNode) && sl.name == :slice && sl.receiver && sl.block.nil? && !sl.safe_navigation? &&
         sl.arguments&.arguments&.size == 1 && sl.arguments.arguments[0].is_a?(Prism::SplatNode) && sl.arguments.arguments[0].expression
        h = expr(sl.receiver)
        if h.type == :options && h.lit.is_a?(Hash) && h.lit.any? && h.lit.keys.all?(String) && h.lit.values.all? { |v| v.is_a?(V) && v.type == :proc && !maybe(v) }
          names = settle(expr(sl.arguments.arguments[0].expression))
          nope("slice(*#{show(names.type)}) of blocks under names", node) unless arr?(names.type) && %i[str safe].include?(names.type[1])
          names = held(names)
          call = Prism.parse("x.call").value.statements.body[0]
          rows = h.lit.map { |k, pv| code, v = lines { real(typed_call(pv, call, [], true) || nope("a block under a name, called", node)) }; [k, code, v] }
          t = rows.map { _3.type }.reduce { |a, b| join(a, b) }
          out = hash_new(:str, t)
          walk(names) do |x|
            x = held(x)
            emit "if #{hash_at(out, x)} < 0 {"
            rows.each_with_index do |(k, code, v), i|
              emit "#{"else " if i.positive?}if cx.rt.same(#{x.code}, #{text(k)}) {"
              @fn.lines.concat(code)
              hash_put(out, x, v)
              emit "}"
            end
            emit "}"
          end
          return out
        end
        nope("slice(*names).transform_values(&:call) of #{show(h.type)}", node)
      end
      r = node.is_a?(Prism::CallNode) && node.name == :except && node.block.nil? && node.arguments&.arguments&.size == 1 && node.arguments.arguments[0].is_a?(Prism::NilNode) ? node.receiver : nil
      return super unless r.is_a?(Prism::CallNode) && r.name == :to_h && !r.safe_navigation?
      was, @nil_keys_out = @nil_keys_out, r.location.end_offset
      begin
        super
      ensure
        @nil_keys_out = was
      end
    end
    def without_keys(me, l, n)
      return fan(held(l)) { |x| without_keys(me, x, n) } if any?(l.type)
      l = listed(l) if set?(l.type)
      # *nil is nothing.
      l = typed_call(l, Prism.parse("x.to_a").value.statements.body[0], [], true) if opt?(l.type) && arr?(l.type[1]) && l.type[1][1] != :nil
      nope("except(*#{show(l.type)})", n) unless arr?(l.type)
      return hash_copy(me) if l.type[1] == :nil || void?(me.type[1])
      l = held(l)
      out = hash_new(me.type[1], me.type[2])
      walk(me) do |k, v|
        there = asked(l, n, :include?, k)
        emit "if !(#{there.code}) { #{hkeys(out)}.push(#{k.code})#{"\n#{hvals(out)}.push(#{v.code})" unless void?(me.type[2])} }"
      end
      out
    end
    # Two lengths of time are ordered as the seconds they are ([ttl, limit].min).
    def compare(a, b, n)
      return super unless %i[span dspan].include?(a.type) && %i[span dspan].include?(b.type)
      a, b = held(a), held(b)
      V.new("(if #{a.code} < #{b.code} { 0 - 1 } else if #{a.code} > #{b.code} { 1 } else { 0 })", :int)
    end
    # record.instance_variable_set(:@name, value), _get and _defined? with the name written out: the record's own
    # @name, as a method of its class would read and write it.
    IVAR_ASKS = { instance_variable_set: ["->(v) { %s = v }", 2], instance_variable_get: ["-> { %s }", 1], instance_variable_defined?: ["-> { defined?(%s) ? true : false }", 1] }.freeze
    def ivar_asked(me, n, args)
      src, count = IVAR_ASKS[n.name]
      return nil unless src && args.size == count && n.block.nil? && me.type.is_a?(Array) && %i[obj inst].include?(me.type[0])
      name = expr(args[0]).lit
      nope("#{n.name} by a name that is worked out", n) unless (name.is_a?(Symbol) || name.is_a?(String)) && name.to_s.match?(/\A@[a-z_]\w*\z/)
      # Each such lambda stands at a place of its own, so that no two are taken for one.
      pad = (Zlib.crc32("#{n.name} #{name} #{me.type[1]}") % 100_000) + 1
      node = Prism.parse("#{" " * pad}#{format(src, name)}").value.statements.body[0]
      k = me.type[0] == :obj ? @app.model(me.type[1]) : klass(me.type)
      d = Def.new(Compiler::LambdaDef.new(:"#{n.name.to_s.delete("?")}_#{name.to_s.delete("@")}", node), "(#{n.name} #{name} of #{me.type[1]})", k)
      vals = count == 2 ? [real(expr(args[1]))] : []
      if me.type[0] == :obj then call_def(d, held(me), vals, n, kind: :model, mod: k)
      else call_def(d, held(me), vals, n, kind: :object, mod: k, cls: me.type[1], blk: nil) end
    end
    # number_with_precision(x, precision:, delimiter:, separator:, strip_insignificant_zeros:): rounded half up as a
    # decimal, its whole part in groups, and without zeros at its end where that is asked. What the language says
    # stands for what is not given.
    def rounded_number(n, args)
      vals, o = arguments(args)
      exact = vals.size == 1 && bare(settle(vals[0]).type) == :decimal
      return super unless vals.size == 1 && (o.keys - %i[precision delimiter separator strip_insignificant_zeros]).empty? && ((o.keys - [:precision]).any? || exact)
      # The marks and the digits are the language's own where they are not given. The number is worked out once.
      vals = [held(settle(vals[0]))]
      by_lang do
        f = I18n.t(:"number.format", locale: t_lang, default: {}).merge(I18n.t(:"number.precision.format", locale: t_lang, default: {}))
        nope("number_with_precision in a language that counts the digits that matter", n) if f[:significant]
        said = ->(k) { o.key?(k) ? (o[k].lit.nil? && o[k].type != :nil ? nope("number_with_precision with #{k}: worked out", n) : o[k].lit) : f[k] }
        delim, sep, strip = said.(:delimiter).to_s, said.(:separator).to_s, said.(:strip_insignificant_zeros) ? true : false
        sep = "." if sep.empty?
        nope("number_with_precision with one mark for both", n) if delim == sep
        x = need(settle(vals[0]), :to_d)
        nope("number_with_precision(#{show(x.type)})", n) unless %i[int float decimal].include?(x.type)
        digits = o[:precision] && o[:precision].type != :nil ? need(settle(o[:precision]), :to_i) : from_ruby(f.fetch(:precision, 3))
        nope("precision: #{show(digits.type)}", n) unless digits.type == :int
        # An exact number is rounded as the digits it is written in.
        plain = x.type == :decimal ? hold("rt.w_decimal_rounded(mut cx.rt, #{x.code}, #{digits.code})?", :str) : hold("cx.rt.rounded(#{coerce(x, :float).code}, #{digits.code}, #{text(".")})?", :str)
        hold("rt.w_number_shape(mut cx.rt, #{plain.code}, #{text(sep)}, #{text(delim)}, #{strip})", :str)
      end
    end
    # number_with_delimiter of a text (what number_with_precision gave, say): the digits before its point in groups.
    # Nothing given is nothing back.
    def do_number_with_delimiter(n, args)
      vals, opts = arguments(args)
      v = vals.size == 1 ? settle(vals[0]) : nil
      # Of several kinds: a number or a text as it is written for that kind.
      if v && any?(v.type) && args.none?(Prism::SplatNode)
        return settle(fan(v) { |x| x.type == :nil ? x : settle(do_number_with_delimiter(n, [given(x, n), *args.drop(1)])) })
      end
      unless v && (opts.keys - %i[delimiter separator]).empty? && (%i[str safe].include?(bare(v.type)) || v.type == :nil)
        return super(n, args) unless v && vals.size == 1 && args.size == 1 + (opts.empty? ? 0 : 1) && !args[0].is_a?(Prism::SplatNode)
        if opt?(v.type) && v.type[1] == :int
          up = method(:do_number_with_delimiter).super_method
          return safe_block(v) { |x| up.call(n, [given(x, n), *args.drop(1)]) }
        end
        it = given(v, n)
        return super(n, [it, *args.drop(1)])
      end
      return V.new(".None", :nil) if v.type == :nil
      v = held(v)
      by_lang do
        f = I18n.t(:"number.format", locale: t_lang, default: {})
        mark = ->(k, d) { opts[k] ? (opts[k].lit.is_a?(String) ? opts[k].lit : nope("number_with_delimiter with #{k}: worked out", n)) : f.fetch(k, d).to_s }
        delim, sep = mark.(:delimiter, ","), mark.(:separator, ".")
        one = ->(x) { hold("rt.w_delimit_text(mut cx.rt, #{x.code}, #{text(delim)}, #{text(sep)})", :str) }
        if opt?(v.type)
          r = tmp
          emit "let #{r}: Option<rt.S> = .None"
          some(v) { |x| emit "#{r} = .Some(#{one.(x).code})" }
          V.new(r, [:opt, :str])
        else one.(v) end
      end
    end
    # request.request_id (uuid): the one the request came with, or one made now, which the answer's header then names.
    def request_call(me, n, args, used)
      # request.filtered_parameters: every parameter, with the words of those the app's filter masks. It is not made
      # here: only what the app's own Ruby is asked with it (below). request.parameter_filter: that filter.
      return V.new("0", :fparams, []) if n.name == :filtered_parameters && args.empty? && n.block.nil?
      return V.new("0", :pfilter) if n.name == :parameter_filter && args.empty? && n.block.nil?
      return super unless %i[request_id uuid].include?(n.name) && args.empty? && n.block.nil?
      hold("cx.rt.request_id()?", :str)
    end
    def fparams_call(me, n, args, _used)
      return nil unless n.name == :except && n.block.nil?
      names = args.map { |a| w = expr(a).lit; w.is_a?(String) ? w : nope("the request's filtered parameters without a name that is worked out or is no text", n) }
      V.new("0", :fparams, me.lit + names)
    end
    # request.parameter_filter.filter(record.saved_changes): the changes, with the word Rails puts for a column the
    # filter masks. Which columns those are is asked of Rails' own filter at the build, with the app's settings,
    # which have to be the same at the start.
    def pfilter_call(_me, n, args, _used)
      return nil unless n.name == :filter && args.size == 1 && n.block.nil?
      v = settle(expr(args[0]))
      nope("the request's filter over #{show(v.type)}", n) unless changes_kind?(v.type)
      nope("the request's filter over the last of each change", n) if v.type[4]
      facts.same(["param_filter"], "what the app filters out of what is logged")
      said = facts.answer(["param_filter"])
      nope("the request's filter, which is made of more than names (#{said})", n) if said.start_with?("no:")
      filter = ActiveSupport::ParameterFilter.new(Rails.application.env_config["action_dispatch.parameter_filter"] || [])
      masked = v.type[3].select { |name| filter.filter(name => [1, 2])[name] == ActiveSupport::ParameterFilter::FILTERED }
      V.new(v.code, [*v.type[0..4], masked, *v.type[6..]])
    end
    # A method of the controller's own given the request's filtered parameters: asked of the app's own Ruby each
    # time, where the method reads nothing but what it is given (recalled.rb). The parameters go there as Rails
    # holds them, in their order; it gives a hash or nil, which is a JSON value here.
    def fparams_given?(a)
      return @fn.vars[a.name]&.type == :fparams if a.is_a?(Prism::LocalVariableReadNode)
      a = a.receiver while a.is_a?(Prism::CallNode) && a.receiver && !(a.name == :filtered_parameters && a.arguments.nil?)
      a.is_a?(Prism::CallNode) && a.name == :filtered_parameters && a.receiver.is_a?(Prism::CallNode) && a.receiver.name == :request && a.receiver.receiver.nil?
    end
    def own(n, args)
      return super unless @fn.kind == :controller && n.receiver.nil? && n.block.nil? && args.size == 1 && @fn.raw_cls && fparams_given?(args[0])
      note(:own, n.name, :controller)
      d = @app.find_def(@fn.raw_cls, n.name) or return super
      v = expr(args[0])
      nope("#{n.name} given what is made of the request's filtered parameters (#{show(v.type)})", n) unless v.type == :fparams
      ok, why = recall(d, d.owner, :controller)
      nope("#{n.name} given the request's filtered parameters, which the app's own Ruby cannot be asked for: #{why}", n) unless ok
      @asks_params = true
      given = hold("params_here(mut cx)?", :str)
      got = hold("cx.rt.ask_each(\"own\", [#{text("params")}, #{text(App.name_of(d.owner) || @fn.raw_cls)}, #{text(n.name.to_s)}, #{given.code}, #{text(JSON.generate("filtered" => true, "except" => v.lit))}])?", :str)
      out = tmp
      emit "let #{out}: Option<rt.S> = Option<rt.S>.None"
      emit "if cx.rt.said_kind(#{got.code}) == 3 { #{out} = Option.Some(cx.rt.said_text(#{got.code})) } else if cx.rt.said_kind(#{got.code}) != 0 { fail cx.rt.elsewhere(\"what the app's Ruby gave for the request's parameters, which is no hash\") }"
      # (a hash that is asked by texts and by symbols alike, as the request's own is)
      V.new(out, [:opt, :jsonx])
    end
    # The request's parameters for this route, as Rails holds them (rt.blood, params_as_json): the route's own names
    # in the route's order, its defaults first, then the parts of the address.
    def here_function
      return super unless @asks_params
      rows = @app.routes.each_with_index.filter_map do |r, i|
        d = r.journey.defaults
        names = (d.keys.map(&:to_s) + r.journey.path.names.map(&:to_s)).uniq
        plain = d[:controller].is_a?(String) && d[:action].is_a?(String) && d.all? { |_, x| x.is_a?(String) }
        "#{i} => { #{plain ? "cx.rt.params_as_json([#{names.map { text(_1) }.join(", ")}], #{text(d[:controller])}, #{text(d[:action])})?" : "fail cx.rt.elsewhere(\"the parameters of a route that gives something other than texts\")"} }"
      end
      super + ["fn params_here(mut cx: Cx) -> rt.S fails { rt.Raise } {", "match cx.rt.own {", *rows.map { "#{_1}," }, "_ => { fail cx.rt.elsewhere(\"a page whose route is not known\") }", "}", "}"]
    end
    # yield where no block was given is Ruby's LocalJumpError: Rails raises it.
    def call_block(blk, args)
      return super if blk.is_a?(Blk) || @fn.kind == :middleware
      emit "if true { fail cx.rt.elsewhere(\"yield where no block was given\") }"
      V.new("0", :never)
    end
    # includes(nil) asks for nothing.
    # What to load beforehand, chosen when the program runs (cards ? WITH_CARDS : { court: :club }): nothing is loaded
    # beforehand here, and each record is fetched when it is asked for, which gives the same answers.
    def wanted(c, v, n, &found)
      return nil if v.type == :nil
      names = ->(t) { t == :sym || t == :nil || t == :never || (arr?(t) && (t[1] == :nil || names.(t[1]))) || (hash?(t) && names.(t[1]) && (void?(t[2]) || names.(t[2]))) || (tup?(t) && t[1].all? { names.(_1) }) || ((any?(t) || opt?(t)) && kinds_of(t).all? { names.(_1) }) }
      # (An association through another is not the same read one by one: owners.rb marks the request, and who then reads such a one in it asks Rails.)
      return (n.name == :eager_load ? nil : (unsure_all(c); unsure_now; nil)) if v.lit.nil? && !v.parts && v.type != :options && names.(v.type)
      super
    end
    # Date.new(2026) and Date.new(2026, 7): the first of the year, of the month.
    # Time.new(year, 3, day, 1, 0, 0, "+00:00"): Ruby's own time, at a distance from UTC that is written out. It is
    # the moment only (its hours are never asked here, as with Time.at); a day the month does not have, which Ruby
    # counts on into the next month, and an hour 24 or a second 60 are Rails' to work out.
    def time_new(n, args)
      off = expr(args[6]).lit
      m = off.is_a?(String) && off.match(/\A([+-])([01]\d|2[0-3]):([0-5]\d)\z/)
      far = off == "UTC" || off == "Z" ? 0 : m ? (m[1] == "-" ? -1 : 1) * (m[2].to_i * 3600 + m[3].to_i * 60) : nope("Time.new with #{args[6].slice} for its zone", n)
      # (nil for the month or the day is the first, for an hour, minute or second none.)
      y, mo, d, h, mi, sec = args[0, 6].each_with_index.map do |a, i|
        v = settle(expr(a))
        nope("Time.new from #{show(v.type)}", n) unless v.type == :int || ((v.type == [:opt, :int] || v.type == :nil) && i > 0)
        hold(v.type == :int ? v.code : v.type == :nil ? "#{i < 3 ? 1 : 0}i64" : "(match #{held(v).code} { .Some(x) => x, .None => #{i < 3 ? 1 : 0} })", :int).code
      end
      day = hold("rt.days_of(#{y}, #{mo}, #{d})", :int)
      c = tmp
      emit "let #{c} = rt.civil(#{day.code} * 86_400_000_000)"
      emit "if #{c}.m != #{mo} || #{c}.d != #{d} || #{h} < 0 || #{h} > 23 || #{mi} < 0 || #{mi} > 59 || #{sec} < 0 || #{sec} > 59 { fail cx.rt.elsewhere(\"a time Ruby counts on from\") }"
      hold("((#{day.code} * 86_400 + #{h} * 3600 + #{mi} * 60 + #{sec} - (#{far})) * 1_000_000)", :moment)
    end
    # time.utc where the app's zone is UTC: the same time (as a moment's is, timezones.rb).
    def time_call(me, n, args, used)
      return me if %i[utc getutc].include?(n.name) && args.empty? && n.block.nil?
      super
    end
    def class_call(me, n, args, used)
      # OpenSSL::Digest::SHA256.hexdigest(text): the same digest as Digest::SHA256's.
      if defined?(OpenSSL::Digest::SHA256) && me.type[1] == OpenSSL::Digest::SHA256 && %i[digest hexdigest base64digest].include?(n.name) && args.size == 1 && n.block.nil?
        return super(V.new(me.code, [me.type[0], Digest::SHA256], me.lit, me.parts), n, args, used)
      end
      return time_new(n, args) if me.type[1] == Time && n.name == :new && args.size == 7 && n.block.nil? && args.none? { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::SplatNode) }
      said = engine_says(me.type[1], n, args) and return said
      now = asked_now(me.type[1], n, args) and return now
      return super unless me.type[1] == Date && %i[new civil].include?(n.name) && [1, 2].include?(args.size) && n.block.nil? && args.none? { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::SplatNode) }
      one = Prism.parse("1").value.statements.body[0]
      full = [*args, *[one] * (3 - args.size)]
      super(me, Hashes::Rewritten.new(n, full, nil, n.name), full, used)
    end
    # A date and hours, minutes or seconds: the time that long after the day began, in the app's zone (UTC here).
    # (And a moment beside a time: which is the earlier, and the seconds between them.)
    def binary(a, op, b, n)
      x, y = settle(a), settle(b)
      return super(V.new(x.code, :time), op, V.new(y.code, :time), n) if %i[< > <= >= -].include?(op) && [x, y].any? { _1.type == :moment } && [x, y].all? { %i[time moment].include?(_1.type) }
      return super unless %i[+ -].include?(op)
      # A number of days that may be nil, taken from a date: nil is Ruby's own error; days stay days.
      y = need(y, op) if x.type == :date && y.type == [:opt, :dspan]
      d = y.lit
      clock = d.is_a?(ActiveSupport::Duration) && (d.parts.keys - %i[seconds minutes hours]).empty? && d.parts.values.all?(Integer) && (d.to_i % 86_400).nonzero?
      unless x.type == :date && y.type == :span && clock
        r = super(x, op, y, n)
        # Worked out of numbers alone, a date is given its kind here: two bare numbers cannot be compared in Blood.
        return r.type == :date && r.code.to_s.match?(/\A[\d\s()+\-*\/_]+\z/) ? hold(r.code, :date) : r
      end
      nope("a date and hours, where the app's zone is not UTC", n) unless Facts::Asks.app_zone(nil) == "UTC"
      facts.same(["app_zone"], "the app's time zone")
      V.new("(#{x.code} * 86_400_000_000 #{op} #{d.to_i}i64 * 1_000_000)", :time)
    end
    # A length of time above or below nothing; a range gone through as the list it is; nil.to_f.
    ASKED_AS_LIST = %i[flat_map filter_map each_with_object group_by partition sort_by min_by max_by to_h find detect select filter reject any? all? none? count sum find_index each_with_index].freeze
    def more_asked(me, n, args, used)
      if %i[span dspan].include?(me.type) && args.empty? && n.block.nil? && (cmp = { positive?: ">", negative?: "<", zero?: "==" }[n.name])
        return V.new("(#{held(settle(me)).code} #{cmp} 0)", :bool)
      end
      # A length of time as seconds (what one time less another is in Ruby).
      return V.new("(#{held(settle(me)).code}.to_f64() / 1000000.0)", :float) if %i[span dspan].include?(me.type) && n.name == :to_f && args.empty? && n.block.nil?
      if %i[range bounds].include?(me.type) && ASKED_AS_LIST.include?(n.name) && n.block
        list = typed_call(me, Hashes::Rewritten.new(n, [], nil, :to_a), [], true) or return nil
        return typed_call(list, n, args, used)
      end
      if n.name == :to_f && args.empty? && n.block.nil? && opt?(me.type) && %i[time ztime moment span dspan int float].include?(me.type[1])
        me = held(settle(me))
        x, r = tmp, tmp
        code, v = lines { settle(typed_call(V.new(x, me.type[1]), n, [], true) || nope("`to_f` on #{show(me.type[1])}", n)) }
        nope("`to_f` on #{show(me.type)}", n) unless v.type == :float
        emit "let #{r}: f64 = 0.0"
        emit "if #{me.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{v.code}"
        emit "}"
        return V.new(r, :float)
      end
      nil
    end
    # A hash made when the program runs is blank when nothing is in it; it, or a set, or nil where it is blank.
    def blank(v) = far_const?(v.type) ? "!#{far_present(v.type).code}" : hash?(v.type) ? (void?(v.type[1]) ? "true" : "(#{hkeys(v)}.len() == 0)") : super
    def typed_call(me, n, args, used)
      if IVAR_ASKS.key?(n.name) && (r = ivar_asked(me, n, args)) then return r end
      if (r = more_asked(me, n, args, used)) then return r end
      # changes.presence: nil where nothing changed (asked of the changes themselves, before any other rule).
      if n.name == :presence && args.empty? && n.block.nil? && changes_kind?(me.type) && (r = changes_call(me, n, args, used)) then return r end
      if n.name == :to_json && args.empty? && n.block.nil? && opt?(me.type) && changes_kind?(me.type[1])
        me, x, out = held(settle(me)), tmp, tmp
        emit "let #{out}: rt.S = #{text("null")}"
        code, said = lines { settle(changes_call(V.new(x, me.type[1]), n, args, used)) }
        emit "if #{me.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{out} = #{said.code} }"
        return V.new(out, :str)
      end
      return presence(held(settle(me))) if n.name == :presence && args.empty? && n.block.nil? && (set?(me.type) || hash?(me.type) || dhash?(me.type))
      # nil.to_a is the empty list also where what is asked is a list or nothing.
      if n.name == :to_a && args.empty? && n.block.nil? && opt?(me.type) && arr?(me.type[1]) && me.type[1][1] != :nil
        me = held(settle(me))
        fresh = hold("#{arrays(me.type[1][1])}_new([])", me.type[1])
        return hold("(match #{me.code} { .Some(x) => x, .None => #{fresh.code} })", me.type[1])
      end
      if me.type == :nil && args.empty? && n.block.nil?
        return V.new(nil, :options, {}) if n.name == :to_h
        return list_of([]) if n.name == :to_a
      end
      super
    end
    # An address that came out of the session (redirect_to session.delete(:return_to) || root_url) is a text there, or
    # the request is Rails'.
    def address(v, full: false)
      t = v.type
      text = ->(x) { json?(x.type) ? hold("cx.rt.json_str(#{x.code})?", :str) : x }
      return super(text.(held(v)), full:) if json?(t)
      return super(settle(fan(held(v), &text)), full:) if any?(t) && kinds_of(t).any? { json?(_1) }
      super
    end

    # asset_url("book.svg"), asset_url("brand/#{name}-icon.png"): the address asset_path gives, with where the request
    # came to in front of it (no asset host is set; one that is set makes it Rails'). A name that is an address
    # already stays as it is; one that begins with two slashes is Rails' to write out.
    def do_asset_url(n, args)
      nope("asset_url with #{args.map(&:slice).join(", ")}", n) unless args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode)
      nope("asset_url where the app does not stand at the root", n) if Rails.application.config.relative_url_root.present?
      nope("asset_url where assets are served from another host", n) unless asset_host(n).type == :nil
      path = settle(do_asset_path(n, args))
      nope("asset_url of #{show(path.type)}", n) unless %i[str safe].include?(path.type)
      path = held(V.new(path.code, :str))
      whole = settle(V.new(nil, :str, nil, [hold("cx.rt.str(cx.rt.base)", :str), path]))
      out = tmp
      emit "let #{out}: rt.S = #{path.code}"
      emit "if cx.rt.begins_with(#{path.code}, \"//\") { fail cx.rt.elsewhere(\"asset_url of an address without its scheme\") }"
      emit "if cx.rt.begins_with(#{path.code}, \"/\") { #{out} = #{whole.code} }"
      V.new(out, :str)
    end

    # javascript_path("editor/editor"): asset_path of the name with its ending, known where the app is built as
    # asset_path of a name spelled out is.
    def do_javascript_path(n, args)
      v = args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode) ? expr(args[0]) : nil
      nope("javascript_path of a name that is worked out", n) unless v && v.lit.is_a?(String)
      from_ruby(ActionController::Base.helpers.javascript_path(v.lit))
    end

    # TinyMCE::Rails::Engine.base, Turbo::Engine.engine_name: what an engine of a gem says of itself when nothing is
    # given to it, a setting of the gem's that stands for as long as the server runs. Asked when the server starts: a
    # text, a number, true, false or nothing. Asked of a method of the gem's own, or of Rails' plain readers of a name.
    ENGINE_READERS = %i[engine_name railtie_name isolated?].freeze
    def engine_says(k, n, args)
      return nil unless k.is_a?(Class) && defined?(Rails::Railtie) && k < Rails::Railtie && args.empty? && n.block.nil? && k.respond_to?(n.name)
      home = Object.const_source_location(k.name)&.first.to_s
      return nil if home.empty? || home.start_with?("#{Rails.root}/") || @app.framework?(home)
      m = k.method(n.name)
      at = m.source_location&.first.to_s
      own = !at.empty? && !at.start_with?("#{Rails.root}/") && !@app.framework?(at)
      return nil unless m.parameters.none? { _1[0] == :req || _1[0] == :keyreq } && (own || ENGINE_READERS.include?(n.name))
      fact(["engine_says", k.name, n.name.to_s], "what #{k.name} says of #{n.name}", n)
    end

    # What never comes to be (the name of the class of a record that is always nil) is null where JSON is written.
    def json(v)
      return page("null") if v.is_a?(V) && v.type == :never
      # The changes of a record, or nil where there were none (saved_changes.presence).
      if v.is_a?(V) && opt?(v.type) && changes_kind?(v.type[1])
        v, x = held(settle(v)), tmp
        code, = lines { super(V.new(x, v.type[1])) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "} else { cx.rt.lit(\"null\") }"
        return
      end
      super
    end

    # ---------- an enum whose words the table keeps as texts ----------

    # enum :status, { pending: "pending", confirmed: "confirmed" } on a column of texts: the column holds the word
    # itself, so it is read and asked as the text it is. Only a word the enum has may be asked for, written out
    # (Rails asks for NULL when given any other); giving the column a value is Rails' (it refuses a word it does not
    # have), and so are the methods the enum adds (confirmed?, the scopes), and an enum whose words differ from what
    # the table keeps for them.
    def for_column(c, k, v, node)
      e = @app.text_enum(c, k.name) or return super
      return super if @enum_given
      word = v.lit.is_a?(Symbol) || v.lit.is_a?(String) ? v.lit.to_s : nil
      nope("#{c}##{k.name}, whose words the table keeps as texts, given #{word ? "a word it does not have" : show(v.type)}", node) unless word && e[word] == word
      super
    end
    # record.state = "shut", Round.new(state: params[:word]): a word the enum has is that text in the column, nil and
    # a blank text are nil (Rails makes nothing of a blank), and any other word is Rails' own error: written out it
    # is Rails' route, come by on the way the request goes to Rails there. An enum that keeps any word for its
    # validation to refuse (validate:) is Rails'.
    def column_set(me, k, v, node)
      return super unless me.type.is_a?(Array) && me.type[1].is_a?(String) && (e = @app.text_enum(me.type[1], k.name))
      c = me.type[1]
      nope("#{c}##{k.name}, whose words are not what the table keeps for them, given a value", node) unless e.all? { |word, kept| word == kept }
      # (enum ..., validate: true is a validation that the word is one of the enum's; told by that, with no look at the table.)
      refuses = @app.model(c).validators_on(k.name.to_sym).none?(ActiveModel::Validations::InclusionValidator)
      nope("#{c}##{k.name}, an enum that keeps a word it does not have, given a value", node) unless refuses
      v = settle(v)
      word = v.lit.is_a?(Symbol) || v.lit.is_a?(String) ? v.lit.to_s : nil
      given =
        if v.type == :nil || v.lit == "" then Overrides::NIL
        elsif word
          nope("#{c}##{k.name}, whose words the table keeps as texts, given a word it does not have", node) unless e.key?(word)
          from_ruby(word)
        elsif bare(v.type) == :str
          v = held(v)
          x = tmp
          emit "let #{x}: Option<rt.S> = Option<rt.S>.None"
          test = "if #{e.keys.map { "cx.rt.same(w, #{text(_1)})" }.join(" || ")} { #{x} = Option.Some(w) } else if !#{blank(V.new("w", :str))} { fail cx.rt.elsewhere(\"a word the enum does not have\") }"
          emit(opt?(v.type) ? "if #{v.code} is .Some(w) { #{test} }" : "{ let w = #{v.code}\n#{test} }")
          V.new(x, [:opt, :str])
        else nope("#{c}##{k.name}, whose words the table keeps as texts, given #{show(v.type)}", node)
        end
      begin
        @enum_given = true
        super(me, k, given, node)
      ensure
        @enum_given = false
      end
    end
    # Its scopes (Report.closed) and its questions (report.closed?): the column is, or is asked for, that text.
    def text_enum_scope(me, n, args)
      c = me.type[1]
      w = args.empty? && n.block.nil? && c.is_a?(String) && !@app.find_def(c, n.name, singleton: true) ? @app.text_enum_word(c, n.name) : nil
      return nil unless w
      hold("cx.rt.rel_where(#{(me.code ? me : rel_new(c)).code}, #{text("#{cq(c, w[0])} = ?")}, [rt.Bind.Text(#{text(w[1])})])", [:rel, c])
    end
    def text_enum_asked(me, n, args)
      c = me.type[1]
      return nil unless c.is_a?(String) && args.empty? && n.name.to_s.end_with?("?") && !@app.find_def(c, n.name) && (w = @app.text_enum_word(c, n.name.to_s.chomp("?")))
      me = held(me)
      V.new("(match #{rec(me)}.c_#{w[0]} { .Some(x) => cx.rt.same(x, #{text(w[1])}), .None => false })", :bool)
    end
    def text_enum_read(c, n, args)
      return unless c.is_a?(String) && args.empty? && (e = @app.text_enum(c, n.name.to_s)) && e.any? { |word, kept| word != kept }
      nope("#{c}##{n.name}, whose words are not what the table keeps for them", n)
    end

    # sanitize_sql_array([ "id IN (#{branches.join(" UNION ")})", *ids ]): SQL put together while the program runs, and
    # as many whole numbers as it has places, in a list made on the way.
    def sql_filled(node, n)
      return super unless node.is_a?(Prism::ArrayNode) && node.elements.size == 2 && node.elements[1].is_a?(Prism::SplatNode) && node.elements[1].expression
      sql = settle(expr(node.elements[0]))
      return super if sql.lit
      nope("sanitize_sql_array of #{show(sql.type)}", n) unless %i[str safe].include?(sql.type)
      list = settle(expr(node.elements[1].expression))
      nope("sanitize_sql_array with #{show(list.type)} for its values", n) unless arr?(list.type) && bare(list.type[1]) == :int
      sql = held(sql)
      all = tmp
      emit "let #{all}: Vec<Option<i64>> = []"
      walk(held(list)) { |x| emit "#{all}.push(#{opt?(x.type) ? x.code : "Option.Some(#{x.code})"})" }
      hold("rt.w_sql_fill(mut cx.rt, #{sql.code}, #{all})?", :str)
    end

    # date.next_occurring(:monday), date.prev_occurring(:friday): the next such day after this one (a week on, when
    # this is one), the last before it.
    WEEKDAYS = %i[sunday monday tuesday wednesday thursday friday saturday].freeze
    def date_call(me, n, args, used)
      # date.sunday?, date.monday? and the others
      if args.empty? && n.block.nil? && n.name.end_with?("?") && (at = WEEKDAYS.index(n.name.to_s.chomp("?").to_sym))
        return V.new("(rt.modulo(#{held(me).code} + 4, 7) == #{at})", :bool)
      end
      return super unless %i[next_occurring prev_occurring].include?(n.name) && args.size == 1 && n.block.nil?
      day = expr(args[0]).lit
      at = day.is_a?(Symbol) || day.is_a?(String) ? WEEKDAYS.index(day.to_sym) : nil
      nope("#{n.name} of a day that is worked out or is none", n) unless at
      me = held(me)
      wday = "rt.modulo(#{me.code} + 4, 7)"
      # from 1 to 7 days on, or back
      gap = n.name == :next_occurring ? "(rt.modulo(#{at} - #{wday} + 6, 7) + 1)" : "(0 - (rt.modulo(#{wday} - #{at} + 6, 7) + 1))"
      hold("(#{me.code} + #{gap})", :date)
    end

    # ---------- a setting of a gem ----------

    # Reporting.config.current_user_method, Sentry.configuration.environment: what the settings of a gem say
    # under a name, read by the gem's own reader where the app is built, and the same where it is served or the
    # compiled routes stay off. A word, a text, a whole number, true, false or nothing.
    GEM_SETTINGS = %i[config configuration].freeze
    def gem_setting(n)
      r = n.receiver
      return nil unless n.arguments.nil? && n.block.nil? && !n.safe_navigation? && r.is_a?(Prism::CallNode) && GEM_SETTINGS.include?(r.name) && r.arguments.nil? && r.block.nil? &&
                        (r.receiver.is_a?(Prism::ConstantReadNode) || r.receiver.is_a?(Prism::ConstantPathNode)) && n.name.to_s.match?(/\A[a-z_]\w*\??\z/)
      mod = (@app.const(r.receiver.slice.delete_prefix("::"), @fn.mod) rescue nil)
      return nil unless mod.is_a?(Module) && mod.name && mod.respond_to?(r.name)
      home = Object.const_source_location(mod.name)&.first.to_s
      return nil if home.empty? || home.start_with?("#{Rails.root}/") || @app.framework?(home)
      settings = mod.public_send(r.name)
      return nil unless settings.respond_to?(n.name) && settings.method(n.name).arity.zero?
      said = settings.public_send(n.name)
      return nil unless [ Symbol, String, Integer, TrueClass, FalseClass, NilClass ].any? { said.is_a?(_1) }
      facts.same([ "gem_setting", mod.name, r.name.to_s, n.name.to_s ], "#{mod.name}.#{r.name}.#{n.name}")
      from_ruby(said)
    end
    def on_call_node(n, used: true) = gem_setting(n) || super
    # method = Gem.config.current_user_method ... controller.respond_to?(method): a name given such a setting once,
    # and nothing else anywhere in its method, still says it where it is read.
    def on_local_variable_write_node(n)
      r = super
      said = n.value.is_a?(Prism::CallNode) ? gem_setting(n.value) : nil
      ((@said_locals ||= {}.compare_by_identity)[@fn] ||= {})[n.name] = said.lit if said && (said.lit.is_a?(Symbol) || said.lit.is_a?(String)) && written_once?(n.name)
      r
    end
    def on_local_variable_read_node(n)
      v = super
      said = @said_locals && @said_locals[@fn] && @said_locals[@fn][n.name]
      said && v.lit.nil? && !v.parts ? V.new(v.code, v.type, said) : v
    end
    def written_once?(name)
      d = @fn.def_node or return false
      count = 0
      walk = lambda do |x|
        count += 1 if x.respond_to?(:name) && x.name == name && x.class.name.to_s.match?(/LocalVariable(Write|OrWrite|AndWrite|OperatorWrite|Target)Node\z/)
        x.compact_child_nodes.each(&walk)
      end
      walk.(d)
      count == 1
    end

    # ---------- what a gem says of this one request ----------

    # Sentry.get_trace_propagation_meta in a page: the tags that name the request's trace, which the gem makes anew
    # for each request and carries on from a trace that came in. Asked of the app's own Ruby each time, with the
    # headers of the request that the gem reads and no others (runtime: Rt.ask_now, bor_values.rb WITH_HEADERS, where
    # the gem's own public way of asking is written). Here only: which call it is, which headers go over, and when
    # the answer would not be the whole of what the gem does for a request (then Rails answers).
    ASKED_NOW = {
      [ "Sentry", :get_trace_propagation_meta ] => [ "sentry_meta", %w[sentry-trace baggage], :sentry_traces ]
    }.freeze
    def asked_now(k, n, args)
      return nil unless k.is_a?(Module) && args.empty? && n.block.nil?
      name, heads, how = ASKED_NOW[[ Module.instance_method(:name).bind_call(k), n.name ]]
      return nil unless name
      said = Facts::Asks.public_send(how, nil)
      nope("#{k.name}.#{n.name}: #{said.delete_prefix("no: ")}", n) if said.start_with?("no: ")
      facts.same([ how.to_s ], "how #{k.name} follows a request")
      heads.each { (@headers ||= {})[_1] = true }
      hold("cx.rt.ask_now(#{q(name)}, [#{heads.map { q(_1) }.join(", ")}], [#{heads.map { "cx.rt.header(#{q(_1)})" }.join(", ")}])?", :str)
    end

    # ---------- a constant that holds what the program cannot hold ----------

    # REDIS = Redis.new(url: ...) where there is one and nil where there is none: an object of a gem, which is another
    # object each time the app starts. Whether there is anything is asked at the start (`REDIS.nil?`, `present?`,
    # `blank?`); whatever else is asked of it is Rails' to do.
    def static?(v) = far_const?(v.type) || super
    def far_const?(t) = t.is_a?(Array) && t[0] == :far_const
    def constant(x, n)
      return super if x.nil? || x.is_a?(Module) || Facts.kind(x) || !far_object?(x)
      name = n.slice.delete_prefix("::")
      return super if name.include?("::") || !Object.const_defined?(name, false) || !Object.const_get(name).equal?(x) || !@app.varies?(name, @fn.mod)
      V.new(nil, [:far_const, name])
    end
    def far_object?(x)
      return false if [Numeric, String, Symbol, Array, Hash, Range, Time, Date, Regexp, Struct, Proc, Set].any? { x.is_a?(_1) } || x.equal?(true) || x.equal?(false)
      return false if defined?(Data) && x.is_a?(Data)
      at = x.class.name && Object.const_source_location(x.class.name)&.first
      !at.nil? && !at.start_with?("#{Rails.root}/")
    end
    def far_there(t) = fact([ "const_there", t[1] ], "whether the constant #{t[1]} holds anything")
    def far_present(t) = fact([ "const_present", t[1] ], "whether the constant #{t[1]} is present")
    def far_const_call(me, n, args, used)
      return far_call(me, n, args, used) unless args.empty? && !n.block && %i[nil? present? blank?].include?(n.name)
      return V.new("!#{far_there(me.type).code}", :bool) if n.name == :nil?
      n.name == :present? ? far_present(me.type) : V.new("!#{far_present(me.type).code}", :bool)
    end
    # REDIS.lpush("log", text): a call on such an object is made by the app's own Ruby, with the app's gem and its
    # settings, each time and once (runtime: Rt.far_call, bor_values.rb). What goes over and comes back is plain:
    # nothing, true or false, numbers, texts, lists and hashes of those under texts. After the call the request can
    # no longer be Rails', which would make it again: so it stands inside a `rescue` that takes any error (what the
    # call raises comes back by its class, for the app's own rescue to see), what the request wrote is kept before
    # it, and everything in the arms of that rescue must be compiled, or the whole of it is Rails' from the start.
    FAR_PLAIN = %i[nil bool int float str safe].freeze
    def far_plain?(t) = FAR_PLAIN.include?(t) || json?(t) || ((arr?(t) || opt?(t)) && far_plain?(t[1])) || (hash?(t) && %i[str safe].include?(t[1]) && far_plain?(t[2]))
    def far_call(me, n, args, used)
      name = me.type[1]
      nope("`#{n.name}` on #{show(me.type)}, outside a rescue that takes any error", n) unless @far_guard.to_i.positive?
      nope("`#{n.name}` on #{show(me.type)} with a block, names or a list spread out", n) if n.block || args.any? { |a| a.is_a?(Prism::KeywordHashNode) || a.is_a?(Prism::SplatNode) || a.is_a?(Prism::BlockArgumentNode) }
      nope("`#{n.name}` on #{show(me.type)}", n) unless n.name.to_s.match?(/\A[a-z_]\w*[?!]?\z/) && !n.safe_navigation?
      vals = args.map { settle(expr(_1)) }
      odd = vals.find { !far_plain?(_1.type) } and nope("#{name}.#{n.name} given #{show(odd.type)}", n)
      to_json = Prism.parse("x.to_json").value.statements.body[0]
      parts = ["["]
      vals.each_with_index do |v, i|
        parts << "," if i.positive?
        parts << (v.type == :nil ? "null" : settle(typed_call(held(v), to_json, [], true) || nope("#{name}.#{n.name} given #{show(v.type)}", n)))
      end
      parts << "]"
      given = settle(V.new(nil, :str, nil, parts.map { _1.is_a?(String) ? from_ruby(_1) : _1 }))
      @far_calls = @far_calls.to_i + 1
      hold("cx.rt.far_call(#{q(name)}, #{q(n.name.to_s)}, #{given.code}, #{used ? true : false})?", [:opt, :json])
    end
    # A rescue that takes any error, around such a call: its arms are compiled whole or not at all.
    def on_begin_node(n)
      return super unless n.rescue_clause && !n.ensure_clause && !n.else_clause && far_inside?(n.statements) && takes_any?(n)
      was, @far_guard = @far_guard, @far_guard.to_i + 1
      begin
        super
      ensure
        @far_guard = was
      end
    end
    def far_inside?(x)
      return false if x.nil?
      if x.is_a?(Prism::CallNode) && (x.receiver.is_a?(Prism::ConstantReadNode) || x.receiver.is_a?(Prism::ConstantPathNode)) && !%i[nil? present? blank?].include?(x.name)
        k = (@app.const(x.receiver.slice.delete_prefix("::"), @fn.mod) rescue nil)
        return true if !k.nil? && !k.is_a?(Module) && !Facts.kind(k) && far_object?(k)
      end
      x.compact_child_nodes.any? { far_inside?(_1) }
    end
    def takes_any?(n)
      c = n.rescue_clause
      while c
        return true if c.exceptions.empty? || c.exceptions.flat_map { |e| rescued(e, c) }.any? { StandardError <= _1 }
        c = c.subsequent
      end
      false
    end
    # Inside such a rescue nothing is left to Rails piece by piece: a part that cannot be compiled takes the whole.
    def or_rails(node) = @far_guard.to_i.positive? ? yield : super
    def far_tests(kinds, msg) = @far_guard.to_i.positive? ? ["(e#{msg} is .Far && (#{kinds.map { "cx.rt.far_is(#{q(_1.name)})" }.join(" || ")}))"] : super
    # The error such a call raised: its message, and its class by name.
    def caught_call(me, n, args, used)
      return super unless n.name == :class && args.empty? && @far_guard.to_i.positive?
      emit "if !(e#{me.code} is .Far) { fail cx.rt.elsewhere(\"the class of an error that compiled code raised\") }"
      hold("cx.rt.far_class()", :far_class)
    end
    def far_class_call(me, n, args, _used) = args.empty? && %i[name to_s inspect].include?(n.name) ? V.new(me.code, :str) : nil
    def to_text(v, *more) = v.type == :far_class ? V.new(v.code, :str) : super
    # (`nil?` and whether a thing is blank are answered before a call is looked up.)
    def nil_query(me) = far_const?(me.type) ? V.new("!#{far_there(me.type).code}", :bool) : super
  end
  # (The enums the compiler writes as numbers are those kept as numbers.)
  module TextEnums
    def enum(c, col) = super.then { |e| e && e.values.all?(Integer) ? e : nil }
    def text_enum(c, col) = model(c).defined_enums[col.to_s].then { |e| e && !e.values.all?(Integer) ? e : nil }
    # (A word of such an enum names no number: its scope and its question are written by names.rb.)
    def enum_word(c, name) = super.then { |r| r && r[1].is_a?(Integer) ? r : nil }
    def text_enum_word(c, name)
      (@enum_words && @enum_words[c.to_s] || (enum_word(c, name); @enum_words[c.to_s]))[name.to_s].then { |r| r && r[1].is_a?(String) ? r : nil }
    end
  end
  class App
    prepend TextEnums
  end
  class Facts
    module Asks
      def self.const_there(_app, name) = !Object.const_get(name).nil?
      def self.gem_setting(_app, mod, via, name) = Object.const_get(mod).public_send(via).public_send(name).then { _1.is_a?(Symbol) ? ":#{_1}" : _1 }
      # Sentry as compiled code can stand in for it: version 6.2, and no tracing of its own (with tracing each request
      # is a transaction that Sentry's middleware starts, ends and sends, which is more than the tags of a page).
      def self.sentry_traces(_app)
        return "none" unless defined?(::Sentry) && ::Sentry.respond_to?(:initialized?)
        v = Gem.loaded_specs["sentry-ruby"]&.version
        return "no: Sentry #{v}, whose way with a request is not known here" unless v && Gem::Requirement.new("~> 6.2.0").satisfied_by?(v)
        return "off" unless Sentry.initialized?
        return "no: Sentry traces each request as a transaction" if Sentry.configuration.tracing_enabled?
        "tags/#{v}"
      end
      def self.rack_form_limits(_app)
        q = Rack::Utils.default_query_parser
        "#{[q.respond_to?(:bytesize_limit) && q.bytesize_limit, 4_194_304].select { _1.is_a?(Integer) }.min} #{[q.instance_variable_get(:@params_limit), 4096].select { _1.is_a?(Integer) }.min}"
      end
      # The filter of what is logged, where it is names and patterns only (a block may do anything).
      def self.param_filter(_app)
        list = Array(Rails.application.env_config["action_dispatch.parameter_filter"])
        list.all? { _1.is_a?(String) || _1.is_a?(Symbol) || _1.is_a?(Regexp) } ? list.map(&:inspect).join(" ") : "no: #{list.reject { _1.is_a?(String) || _1.is_a?(Symbol) || _1.is_a?(Regexp) }.map(&:class).uniq.join(", ")}"
      end
      def self.form_ways(_app)
        f, t = ActionView::Helpers::FormHelper, ActionView::Helpers::FormTagHelper
        "ids=#{f.form_with_generates_ids.inspect} utf8=#{t.default_enforce_utf8.inspect} remote=#{f.form_with_generates_remote_forms.inspect} embed=#{t.embed_authenticity_token_in_remote_forms.inspect}"
      end
      def self.engine_says(_app, klass, name) = Object.const_get(klass).public_send(name)
      def self.const_present(_app, name) = Object.const_get(name).present?
    end
  end
  class Compiler
    prepend Names
  end
end
