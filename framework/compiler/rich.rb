module Bor
  # Small things around values that may not be there: a hash or a list or nothing, as a hash or a list; keys left out by
  # a list of the running program; a pattern asked of a value of several kinds; a record's rich text, which most
  # records have none of.
  module Rich
    NIL = V.new(".None", :nil).freeze

    def typed_call(me, n, args, used)
      return own_controller_call(me, n, args, used) if me.type == :own_controller
      if (r = number_helper(me, n, args)) then return r end
      if dhash?(me.type) && args.empty? && drops_default?(n)
        now = V.new(held(me).code, [:hash, me.type[1], me.type[2]])
        # The hash is the same one under the name it was asked by.
        if n.receiver.is_a?(Prism::LocalVariableReadNode)
          nope("a hash that loses its default on one path only", n) if @fn.depth.positive?
          @fn.vars[n.receiver.name] = now
        elsif !n.receiver.is_a?(Prism::CallNode) then nope("a hash that loses its default", n) end
        return now
      end
      # nil.to_i is 0; a hash or a list has no number in it, and is an error of its own when it comes.
      if opt?(me.type) && placed?(me.type[1]) && %i[to_i to_f].include?(n.name) && args.empty?
        emit "if #{held(me).code}.is_some() { fail cx.rt.elsewhere(\"#{n.name} of #{show(me.type[1]).delete("\"")}\") }"
        return from_ruby(n.name == :to_i ? 0 : 0.0)
      end
      if me.type == [:opt, :rich_text] && args.empty? && !n.block && (r = rich_text_maybe(held(me), n)) then return r end
      # nil.to_h is {}, nil.to_a is [].
      if opt?(me.type) && args.empty? && !n.block && ((n.name == :to_h && hash?(me.type[1])) || (n.name == :to_a && arr?(me.type[1]) && me.type[1][1] != :nil))
        t = me.type[1]
        m, r, x = held(me), tmp, tmp
        code, none = lines { hash?(t) ? hash_new(t[1], t[2]) : new_list(t[1]) }
        emit "let #{r}: u32 = 0"
        emit "if #{m.code} is .Some(#{x}) { #{r} = #{x} } else {"
        @fn.lines.concat(code)
        emit "#{r} = #{none.code}"
        emit "}"
        return V.new(r, t)
      end
      super
    end

    # What needs no working out may be looked at as often as one likes.
    SAID = [Prism::SymbolNode, Prism::StringNode, Prism::IntegerNode, Prism::LocalVariableReadNode, Prism::NilNode, Prism::TrueNode, Prism::FalseNode, Prism::SelfNode, Prism::ConstantReadNode, Prism::ConstantPathNode,
            Prism::SplatNode, Prism::KeywordHashNode, Prism::BlockArgumentNode, Prism::InstanceVariableReadNode].freeze
    def options_call(me, n, args, used)
      # Each thing a held hash is asked with is worked out once, however often it is looked at to decide.
      if @fn.kind != :middleware && args.any? { |a| a.is_a?(Prism::Node) && SAID.none? { a.is_a?(_1) } }
        args = args.map do |a|
          next a if !a.is_a?(Prism::Node) || SAID.any? { a.is_a?(_1) }
          v = expr(a)
          v = held(v) if v.code && !v.parts && v.lit.nil? && !static?(v)
          given(v, a)
        end
        n = Hashes::Rewritten.new(n, args, n.block, n.name)
      end
      return hash_call(to_hash(me), n, args, used) if n.name == :except && args.size == 1 && args[0].is_a?(Prism::SplatNode) && me.lit && !(args[0].expression && expr(args[0].expression).lit.is_a?(Array))
      super
    end
    # Threads and what runs in them, queues, open files: things that go on, not values that stay as they are.
    def live?(x)
      return true if [Thread, IO, Thread::Queue, Thread::ConditionVariable].any? { _1 === x }
      defined?(Concurrent::Synchronization::Object) && x.class.name.to_s.start_with?("Concurrent::") && !x.instance_of?(Concurrent::Map)
    end
    # A constant like 300.. or a range of times: held with its ends, as one the source writes.
    def from_ruby(x)
      return nil if live?(x)
      v = super
      return v unless v.nil? && x.is_a?(Range)
      ends = [x.begin, x.end].map { |e| e.nil? ? NIL : from_ruby(e) || (return nil) }
      V.new(nil, :bounds, x.exclude_end? ? :without_end : nil, ends)
    end
    # `when /\Aplayer-(\d+)\z/` of a value that may be nil or no text at all: nil matches no pattern.
    def find_match(text, re_v, n, from = nil)
      text = settle(text) unless text.type == :nil
      return super unless any?(text.type)
      fan(text) { |x| x.type == :nil ? NIL : super(x, re_v, n, from) }
    end

    # ---------- a tag that takes its attributes from a hash of the running program ----------

    def attribute_flags = @attribute_flags ||= ActionView::Helpers::TagHelper::BOOLEAN_ATTRIBUTES.map(&:to_s).uniq.sort
    # `tag.div(class: "x", **panel.to_h)`: which attributes there are is known when the page runs.
    def late_options(args)
      kw = args.last
      return unless kw.is_a?(Prism::KeywordHashNode) && kw.elements.any?(Prism::AssocSplatNode)
      # Looked at once to see what it is, and then written: what the first look did to the names here is taken back.
      were = @fn.vars.dup
      _, v = lines { (@arms ||= {})[@scopes.last] = true if @scopes&.any?; expr(kw) }
      @fn.vars.replace(were)
      hash?(v.type) ? real(expr(kw)) : nil
    end
    def element(name, args, block)
      how, @ends = @ends, nil
      h = late_options(args)
      @ends = how
      return super unless h
      @ends = nil
      inner = args.size > 1 ? args[0] : nil
      how = ends(how, inner, block)
      page "<#{name}"
      late_attrs(h)
      return page(how == :void ? ">" : " />") unless how == :pair
      page ">"
      if inner then write_node(inner) elsif block then block_content(block) end
      page "</#{name}>"
    end
    def tag_call(me, n, args, used)
      if n.name == :attributes && args.size == 1 && (h = late_options(args)) then return capture { late_attrs(h, first: true) } end
      super
    end
    # Each in its turn, as Rails writes them: a flag by its name, data and aria with what is in them, nil not at all.
    def late_attrs(h, first: false)
      return if void?(h.type[1])
      sep = first ? tmp : nil
      emit "let #{sep} = true" if first
      gap = -> { first ? emit("if #{sep} { #{sep} = false } else { cx.rt.lit(\" \") }") : page(" ") }
      walk(h) do |k, v|
        k = held(k)
        emit "cx.rt.attribute(#{k.code})?"
        flag = tmp
        emit "let #{flag} = cx.rt.one_of(#{k.code}, [#{attribute_flags.map { q(_1) }.join(", ")}])"
        each_kind(v) do |x|
          next NIL if x.type == :nil
          if hash?(x.type)
            nope("a hash in the attributes of a tag, where they are gathered") if first
            emit "if cx.rt.reads(#{k.code}, \"data\") {"
            hash_attrs("data", x)
            emit "} else if cx.rt.reads(#{k.code}, \"aria\") {"
            hash_attrs("aria", x)
            if @picture && !first
              emit "} else if cx.rt.reads(#{k.code}, \"srcset\") {"
              page " srcset=\""
              write(srcset_text(x))
              page "\""
              flush
            end
            emit "} else { fail cx.rt.elsewhere(\"a hash as an attribute of a tag\") }"
            next NIL
          end
          nope("#{show(x.type)} as an attribute of a tag") unless %i[str safe sym int bool].include?(x.type)
          emit "if #{flag} { #{"if #{x.code} {" if x.type == :bool}"
          gap.call
          emit "cx.rt.esc(#{k.code})"
          page "=\""
          emit "cx.rt.esc(#{k.code})"
          page "\""
          flush
          emit "#{"}" if x.type == :bool} } else {"
          gap.call
          emit "cx.rt.esc(#{k.code})"
          page "=\""
          x.type == :safe ? emit("cx.rt.quoted(#{x.code})") : write(x)
          page "\""
          flush
          emit "}"
          NIL
        end
      end
    end
    # A number where only a number will do: of a value of several kinds, the one that is a number.
    def whole_number(v, n)
      return v if v.type == :int || v.type == :never
      nope("#{show(v.type)} as a whole number", n) unless any?(v.type) && kinds_of(v.type).include?(:int)
      x = tmp
      emit "let .K#{kind_id(:int)}(#{x}) = #{held(v).code} else { fail cx.rt.elsewhere(\"what is no whole number where one is wanted\") }"
      V.new(x, :int)
    end
    # Written once for each kind a value may be of; nil is passed over.
    def each_kind(v, &one)
      v = held(v)
      return fan(v, effect: true, &one) if any?(v.type)
      return some(v) { |x| one.(x) } if opt?(v.type)
      one.(v) unless %i[nil never].include?(v.type)
    end

    # `self.class` in a middleware: its own class, whose methods it may call.
    def free_call(n, args, used)
      return try_call(@fn.me, n, args, used) if %i[try try!].include?(n.name) && n.receiver.nil? && @fn.me && args.any? && @app.find_def(klass_of_me, n.name).nil?
      return exec_here(n, args) if n.name == :instance_exec && %i[controller view].include?(@fn.kind) && (n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode))
      if @fn.kind == :object && @fn.me&.type == :config_object && (n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode)) && !(n.receiver.nil? && args.empty? && @fn.vars.key?(n.name)) && @fn.me.lit[2].respond_to?(n.name, true) && @fn.me.lit[2].method(n.name).owner != Kernel
        return config_object_call(@fn.me, n, args, used)
      end
      if n.name == :class && n.receiver.is_a?(Prism::SelfNode) && args.empty? && n.block.nil? && @fn.kind == :middleware && @fn.mod.is_a?(Class) then return V.new(nil, [:class, @fn.mod]) end
      super
    end

    # A hash and one with nothing in it: the same when neither has anything.
    def equal(a, b, no)
      empty = ->(v) { v.type == :options && v.lit == {} ? V.new("0", [:hash, :never, :never]) : v }
      if hash?(a.type) || hash?(b.type) then a, b = empty.(a), empty.(b) end
      if hash?(a.type) && hash?(b.type) && (void?(a.type[1]) || void?(b.type[1]))
        some_, = [a, b].reject { void?(_1.type[1]) }
        return V.new(some_ ? "(#{hkeys(held(some_))}.len() #{no ? "!=" : "=="} 0)" : (!no).to_s, :bool)
      end
      super
    end

    # instance_exec(query, &rule) in a controller: the lambda with the controller as its self.
    def exec_here(n, args)
      b = n.block
      nope("instance_exec with this block", n) unless b.is_a?(Prism::BlockArgumentNode) && b.expression
      f = held(settle(expr(b.expression))).then { |v| opt?(v.type) ? need(v, :instance_exec) : v }
      vals = args.map { |a| v = expr(a); given(static?(v) || v.parts ? v : held(settle(v)), a) }
      here = { me: @fn.me, cls: @fn.raw_cls, kind: @fn.kind }
      one = lambda do |v|
        next V.new("0", :never) if v.type == :never
        blk = if v.type == :proc then v.lit
              elsif late?(v.type) then late_block(v)
              else nope("instance_exec of #{show(v.type)}", n) end
        call_block(Blk.new(blk.node, blk.ctx.merge(here), nil, blk.lambda, nil), vals.map(&:v))
      end
      any?(f.type) ? fan(f) { |x| one.(x) } : one.(f)
    end

    # parameterize begins with transliterate: letters past ASCII as the language's table has them.
    def more_text(me, n, args, used)
      return scan_each(me, n, args) if n.name == :scan && args.size == 1 && n.block && @fn.kind != :middleware
      return super unless n.name == :parameterize && me.lit.nil? && !@plain_letters && @fn.kind != :middleware
      word = held(settle(me))
      plain = class_call(V.new(nil, [:class, I18n]), Hashes::Rewritten.new(n, [given(V.new(word.code, :str), n)], nil, :transliterate), [given(V.new(word.code, :str), n)], true)
      @plain_letters = true
      super(held(settle(plain)), n, args, used)
    ensure
      @plain_letters = false
    end

    # text.scan(/(a)(b)/) { |a, b| ... }: each thing found, in turn.
    def scan_each(me, n, args)
      looks = ->(x) { x.is_a?(Prism::NumberedReferenceReadNode) || x.is_a?(Prism::BackReferenceReadNode) || (x.is_a?(Prism::GlobalVariableReadNode) && x.name == :$~) || x.compact_child_nodes.any?(&looks) }
      nope("scan with a block that asks for $1", n) if n.block.is_a?(Prism::BlockNode) && n.block.body && looks[n.block.body]
      re = expr(args[0])
      nope("scan for #{show(re.type)}", n) unless re.type == :regex
      me = held(settle(me))
      list_call(scanned(me, re, n), Hashes::Rewritten.new(n, [], n.block, :each), [], false)
      me
    end

    # ActiveSupport::NumberHelper.number_to_delimited(x): what the page's own helpers do, under its other names.
    NUMBERS = { number_to_delimited: :number_with_delimiter, number_to_rounded: :number_with_precision, number_to_currency: :number_to_currency, number_to_percentage: :number_to_percentage,
                number_to_human_size: :number_to_human_size, number_to_human: :number_to_human }.freeze
    def number_helper(me, n, args)
      return unless me.type.is_a?(Array) && me.type[0] == :class && me.type[1] == ActiveSupport::NumberHelper && (name = NUMBERS[n.name]) && n.block.nil?
      nope("ActiveSupport::NumberHelper.#{n.name}", n) unless respond_to?(:"do_#{name}", true)
      vals = args.map { |a| a.is_a?(Prism::KeywordHashNode) ? a : given(held(settle(expr(a))), a) }
      r = with_ctx(ctx_now.merge(kind: :view, me: nil)) { send(:"do_#{name}", Hashes::Rewritten.new(n, vals, nil, name), vals) }
      # As a text: a helper of a page gives what is safe there, NumberHelper a plain text.
      r = settle(r)
      r.type == :safe ? V.new(r.code, :str) : r
    end

    # hash.tap { |h| h.default_proc = nil }: from there on a key that is not there is nil.
    def drops_default?(n)
      b = n.block
      return false unless n.name == :tap && b.is_a?(Prism::BlockNode) && b.body.is_a?(Prism::StatementsNode) && b.body.body.size == 1
      c = b.body.body[0]
      c.is_a?(Prism::CallNode) && c.name == :default_proc= && c.arguments&.arguments&.first.is_a?(Prism::NilNode) && (c.receiver.is_a?(Prism::LocalVariableReadNode) || c.receiver.is_a?(Prism::ItLocalVariableReadNode))
    end

    # ---------- configuration objects with code in them ----------

    # What a constant's object holds and the program cannot (a lambda, a logger) is not nil: reading it is refused.
    # Of the app's own configuration it is read as it stands: a value asked at the start, or the code itself.
    def get_field(me, name, *more)
      if me.type == :config_object
        mod, how, o = me.lit
        nope("#{name} of #{mod}.#{how}, which the app sets while it serves") if @app.sets?(name.to_s.delete_prefix("@"))
        v = o.instance_variable_get(name)
        return NIL if v.nil? && !o.instance_variable_defined?(name)
        return from_ruby(v) || nope("#{name} of #{mod}.#{how}: a lambda that uses what is around it") if v.is_a?(Proc)
        return settled(v, ["config_ivar", mod.name, how.to_s, name.to_s], [], "#{name} of #{mod}.#{how}")
      end
      nope("#{name} of #{me.type[1]}, which the program cannot hold") if me.lit.nil? && me.type.is_a?(Array) && me.type[0] == :inst && @unheld&.key?([me.type[1], name])
      super
    end
    # `config` inside the module it is the configuration of, and its own methods.
    def own(n, args)
      if @fn.kind == :module && args.empty? && n.block.nil? && @fn.mod.is_a?(Module) && !@fn.vars.key?(n.name) && (v = config_object(@fn.mod, n)) then return v end
      super
    end
    def config_object_call(me, n, args, used)
      v = super and return v
      mod, _, o = me.lit
      d = @app.find_def(o.class, n.name) or return nil
      vals, named = arguments(args)
      inline(d, me, bind_args(params_of(d), vals, named, n, d), n.block && blk_of(n.block), n, kind: :object, mod: d.owner, cls: @fn.raw_cls)
    end

    # ---------- conditions ----------

    # where(event_id: set), where(player_id: [ a&.id, b ]): a set is asked as the list it is, and a list with something
    # that may be nil as one made when the page runs.
    def test_of(c, k, v, n)
      if opt?(v.type) && set?(v.type[1])
        t = tmp
        emit "let .Some(#{t}) = #{settle(v).code} else { fail cx.rt.elsewhere(\"a condition on a set that is not there\") }"
        v = V.new(t, v.type[1])
      end
      v = listed(real(v)) if set?(v.type)
      if v.parts && v.parts[0] == :list && v.parts[1].none? { static?(_1) }
        vs = v.parts[1].map { settle(_1) }
        if vs.any? { opt?(_1.type) } && (col = cols(c).find { _1.name == k.to_s }) && (t = vs.map(&:type).reduce { |a, b| join(a, b) }) && %i[int str sym date].include?(bare(t))
          return [:list, cq(c, col.name), real(V.new(nil, [:arr, t], nil, [:list, vs])), col]
        end
      end
      super
    end

    # ---------- lists inside a hash that a name holds ----------

    # `found = { kinds: [], tags: [] }`, filled by methods it is given to: each empty list is a variable of its own, so
    # that what is put into it says what it is a list of.
    def on_local_variable_write_node(n)
      # `stills = {}`, given another hash on some path further down: a hash of the program from the start.
      if @fn.kind != :middleware && @fn.def_node && given_deep(@fn.def_node).include?(n.name) &&
         ((n.value.is_a?(Given) && n.value.v.type == :options && n.value.v.lit == {}) || (n.value.is_a?(Prism::HashNode) && n.value.elements.empty?))
        n = Bor::Write.new(n.name, given(hash_new(:never, :never), n), n.location)
      end
      made = super
      return made if @fn.kind == :middleware || !n.is_a?(Prism::LocalVariableWriteNode) || !n.value.is_a?(Prism::HashNode)
      now = @fn.vars[n.name]
      return made unless now&.type == :options && now.lit.is_a?(Hash)
      empty = n.value.elements.filter_map { |e| e.key.unescaped.to_sym if e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) && e.value.is_a?(Prism::ArrayNode) && e.value.elements.empty? }
      return made if empty.empty?
      depth, @fn.depth = @fn.depth, 0
      lit = now.lit.dup
      empty.each do |k|
        x = var(:"#{n.name}__#{k}", [:arr, :nil])
        emit "#{x.code} = #{x.type == [:arr, :nil] ? "0u32" : new_list(x.type[1]).code}"
        lit[k] = V.new(x.code, x.type)
      end
      @fn.depth = depth
      v = V.new(nil, :options, lit)
      @static_at[v] = @static_at[now] if @static_at&.key?(now)
      @fn.vars[n.name] = v
      v
    end
    def grow(n, type)
      r = n.receiver
      r = r.receiver while r.is_a?(Prism::CallNode) && %i[<< push append concat].include?(r.name) && r.receiver
      if r.is_a?(Prism::CallNode) && r.name == :[] && r.receiver.is_a?(Prism::LocalVariableReadNode) && r.arguments&.arguments&.size == 1 && (k = r.arguments.arguments[0]).is_a?(Prism::SymbolNode) &&
         (h = @fn.vars[r.receiver.name])&.type == :options && (v = h.lit && h.lit[k.unescaped.to_sym]) && (full = v.code.to_s[/\Av_(\w+)\z/, 1]) && @types.key?(key = [:var, @fn.key, full.to_sym])
        learn(key, type)
        return true
      end
      super
    end

    # A key that may be nil, alone: there is no such key, and what Rails makes of it is Rails'.
    def cache_part(v, n, inside)
      v = settle(v)
      return super if inside || !opt?(v.type)
      x = tmp
      emit "let .Some(#{x}) = #{held(v).code} else { fail cx.rt.elsewhere(\"nil as a cache key\") }"
      cache_part(V.new(x, v.type[1]), n, false)
    end

    # ---------- `controller`, in a page ----------

    def do_controller(n, args)
      return V.new(nil, :own_controller) if view? && args.empty? && @fn.raw_cls
      nope("`controller` here", n)
    end
    def own_controller_call(_me, n, args, used)
      k = Object.const_get(@fn.raw_cls)
      name = n.name
      if %i[send public_send __send__ respond_to?].include?(name)
        said = args[0] && known_text(expr(args[0])) or nope("`#{name}` on the controller, of a name that is worked out", n)
        all = name == :respond_to? && args[1] && expr(args[1]).lit == true
        note(:answers, said.to_sym)
        return from_ruby(k.public_method_defined?(said) || !!(all && (k.private_method_defined?(said) || k.method_defined?(said)))) if name == :respond_to?
        name, args = said.to_sym, args[1..]
      end
      return here(name) if Pages::HERE.key?(name) && args.empty?
      return caching_value if name == :perform_caching && args.empty?
      # The cache a page keeps its fragments in by hand (read_multi): Rails.cache (fragments.rb).
      return V.new("0", :rails_cache) if name == :cache_store && args.empty? && keeps_in_rails_cache?(k)
      note(:own, name, :controller)
      d = @app.find_def(@fn.raw_cls, name) or nope("`#{name}` on the controller", n)
      vals, named = arguments(args)
      call_def(d, nil, vals, n, kind: :controller, mod: d.owner, named:)
    end

    # Locals that are given on one path only take the partial's own default on the other.
    def partial(name, locals)
      if locals.is_a?(Hash) && locals.values.any? { |v| v.is_a?(V) && maybe(v) }
        dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
        v = @app.view("#{dir}/_#{base}", @fn.format || "html")
        ps = v && strict_locals(v)
        # One whose default is worked out by the partial itself: with it on the one path, without it on the other.
        k, x = locals.find do |k, x|
          next unless x.is_a?(V) && maybe(x) && ps && ps != :none
          p = ps.keywords.find { _1.name == k }
          p.is_a?(Prism::OptionalKeywordParameterNode) && !(p.value.is_a?(Prism::NilNode) && opt?(x.type) && !static?(x)) && Blocks::PLAIN_DEFAULTS.none? { p.value.is_a?(_1) }
        end
        if k
          emit "if #{maybe(x)} {"
          [locals.merge(k => V.new(x.code, x.type, x.lit, x.parts)), locals.except(k)].each_with_index do |given, i|
            emit "} else {" if i == 1
            code, = lines { or_rails(ps) { partial(name, given); NIL } }
            @fn.lines.concat(code)
          end
          emit "}"
          return NIL
        end
        locals = locals.to_h do |k, x|
          next [k, x] unless x.is_a?(V) && maybe(x)
          p = ps && ps != :none && ps.keywords.find { _1.name == k }
          # What it hands on in its `**options` is the next one's to look at.
          next [k, x] if p.nil? && ps && ps != :none && ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && ps.keyword_rest.name
          nope("the local #{k} of #{name}, given on one path only", nil) unless p
          [k, given_or_default(x, p, name, nil)]
        end
      end
      super
    end

    # Of a value of several kinds, the text it is when it is one; nil stays nil, and any other kind is Rails' to judge.
    def only_text(v, what, n)
      return v unless any?(v.type)
      fan(v) do |x|
        next x if x.type == :nil
        next V.new(x.code, :str) if %i[str safe].include?(x.type)
        json?(x.type) ? hold("cx.rt.json_str(#{x.code})?", :str) : nope("#{what} of #{show(x.type)}", n)
      end
    end

    # concat(x) in a page's block: x is written where the block writes.
    def do_concat(n, args)
      nope("concat outside a page", n) unless view? && args.size == 1
      write_node(args[0])
      NIL
    end

    # Rails.application.routes.url_helpers.plans_path: the route's own path, past any helper of that name.
    def url_helpers_path(n, used)
      r = n.receiver
      return unless n.name.end_with?("_path") && n.block.nil? && r.is_a?(Prism::CallNode) && r.name == :url_helpers && r.receiver && r.receiver.slice.delete_prefix("::") == "Rails.application.routes"
      nope("a path of routes with options of their own", n) if (Rails.application.routes.default_url_options.keys - %i[host protocol port]).any?
      vals = (n.arguments&.arguments || []).map { |a| a.is_a?(Prism::KeywordHashNode) ? a : given(settle(expr(a)), a) }
      with_ctx(ctx_now.merge(kind: :view, cls: "ApplicationController", me: nil)) { route_call(n.name.to_s, vals) }
    end

    # list.grep(Post): those of the list that are one, with what a block makes of each.
    def list_call(me, n, args, used)
      return super unless n.name == :grep && args.size == 1 && @fn.kind != :middleware
      k = expr(args[0])
      return super unless k.type.is_a?(Array) && k.type[0] == :class && k.type[1].is_a?(Class)
      me = as_list(real(me))
      return me if me.type[1] == :nil
      blk = n.block && blk_of(n.block)
      list, code = gather do |add|
        walk(me) do |x|
          is = kind_test(x, k.type[1], n)
          next if is.lit == false
          emit "if #{truth(is)} {" unless is.lit == true
          y = any?(x.type) ? as_one_of(x, k.type[1]) : opt?(x.type) ? need(x, :grep) : x
          add.(blk ? call_block(blk, [y]) : y)
          emit "}" unless is.lit == true
        end
      end
      splice(code)
      list
    end
    def klass_of_me = @fn.me.type.is_a?(Array) && %i[obj inst].include?(@fn.me.type[0]) ? klass(@fn.me.type) : Object
    # A value of several kinds that is known to be one of a class: as that kind, where only one of them is.
    def as_one_of(x, k)
      fit = kinds_of(x.type).select { |t| (c = ruby_kind(t)) && c.any? { _1 <= k } }
      return x unless fit.size == 1
      coerce(x, fit[0])
    end

    # `yield` in a template or a partial that is a layout: what the block, or the page inside, writes, as a value
    # (`body = yield`). Only `<%= yield %>` puts it on the page, and there it is written at once.
    def on_yield_node(n)
      return super unless view? && @fn.def_node.nil?
      at_once, @at_once = @at_once, nil
      return super if at_once.equal?(n)
      if (name = n.arguments&.arguments&.first)
        return hold("cx.rt.slot(#{expr(name).code})", [:opt, :safe])
      end
      up = method(:on_yield_node).super_method
      capture { up.call(n) }
    end
    def write_node(x, *more, **named)
      @at_once = x if x.is_a?(Prism::YieldNode) && x.arguments.nil?
      super
    end

    # A picture whose attributes are a hash of the running program: as Rails writes them, its address last.
    def write_tag_image_tag(n, args, block)
      args = by_name(args, 1)
      h = args.size == 2 && args[1].is_a?(Prism::KeywordHashNode) && late_options(args) or return super(n, args, block)
      src = need(settle(expr(args[0])), :to_str)
      # One of several kinds: the text it is when it is one; anything else is Rails' to say.
      src = settle(fan(src) { |x| %i[str safe].include?(x.type) ? V.new(x.code, :str) : json?(x.type) ? hold("cx.rt.json_str(#{x.code})?", :str) : nope("image_tag of #{show(x.type)}", n) }) if any?(src.type)
      src = hold("cx.rt.json_str(#{src.code})?", :str) if json?(src.type)
      nope("image_tag of #{show(src.type)}", n) unless %i[str safe].include?(src.type)
      src = src.lit.is_a?(String) ? (src.lit.match?(%r{\A(/|https?:)}) ? from_ruby(src.lit) : from_ruby(asset(src.lit, ""))) : picture_address(src)
      walk(h) { |k, _| emit "if cx.rt.one_of(#{k.code}, [\"size\", \"src\", \"skip_pipeline\"]) { fail cx.rt.elsewhere(\"a picture's options that are known when the page runs\") }" }
      @picture = true
      page "<img"
      late_attrs(h)
      attr("src", src)
      page " />"
      NIL
    ensure
      @picture = false
    end

    # `@record.model_name.param_key` of a record that is one of several models: each its own.
    def on_call_node(n, used: true)
      r = n.receiver
      if @fn.kind != :middleware && (path = url_helpers_path(n, used)) then return path end
      if r.is_a?(Prism::CallNode) && r.name == :model_name && r.receiver && r.arguments.nil? && n.arguments.nil? && n.block.nil? && !r.safe_navigation? && !n.safe_navigation? && @fn.kind != :middleware
        me = settle(expr(r.receiver))
        if any?(bare(me.type)) || (opt?(me.type) && any?(me.type[1]))
          return fan(me) { |x| x.type == :nil ? need(x, :model_name) : typed_call(typed_call(x, Hashes::Rewritten.new(r, [], nil, :model_name), [], true), Hashes::Rewritten.new(n, [], nil, n.name), [], true) || nope("model_name of #{show(x.type)}", n) }
        end
      end
      super
    end

    # t(cond ? "a" : "b.#{c}", ...): each of the two as it stands.
    def do_t(n, args)
      i = args[0]
      i = i.body.body[0] if i.is_a?(Prism::ParenthesesNode) && i.body.is_a?(Prism::StatementsNode) && i.body.body.size == 1
      return super unless i.is_a?(Prism::IfNode) && n.is_a?(Prism::CallNode) && (arms = [i.statements, i.subsequent.is_a?(Prism::ElseNode) ? i.subsequent.statements : nil]).all? { |a| a&.body&.size == 1 } && arms.any? { |a| a.body[0].is_a?(Prism::InterpolatedStringNode) }
      split = (@split_texts ||= {}.compare_by_identity)[n] ||= begin
        calls = arms.map { |a| a.copy(body: [n.copy(arguments: n.arguments.copy(arguments: [a.body[0], *n.arguments.arguments[1..]]))]) }
        i.copy(statements: calls[0], subsequent: i.subsequent.copy(statements: calls[1]))
      end
      expr(split)
    end
    alias do_translate do_t

    # image_tag(src, { alt: "" }.merge(more)): the options as one hash and not by name. For Rails that is the same.
    AS_ONE = { image_tag: 1, link_to: 2, content_tag: 2, button_to: 2, mail_to: 2 }.freeze
    BY_NAME = Prism.parse("x(**y)").value.statements.body[0].arguments.arguments[0]
    def by_name(args, at)
      last = args.last
      return args if args.size != at + 1 || last.is_a?(Prism::KeywordHashNode) || last.is_a?(Prism::BlockArgumentNode) || last.is_a?(Given)
      return args[0...-1] if last.is_a?(Prism::NilNode)
      [*args[0...-1], (@by_name ||= {}.compare_by_identity)[last] ||= BY_NAME.copy(elements: [BY_NAME.elements[0].copy(value: last)])]
    end
    AS_ONE.except(:image_tag).each { |tag, at| define_method(:"write_tag_#{tag}") { |n, args, block| super(n, by_name(args, block && tag == :link_to ? at - 1 : at), block) } }

    def keeps_in_rails_cache?(k)
      k.cache_store.equal?(Rails.cache) && facts.same(["fragments_in", k.name], "where the app keeps fragments")
      k.cache_store.equal?(Rails.cache)
    end

    # render(cond ? "a" : "b", ...): each of the two as it stands.
    def write_tag_render(n, args, block)
      i = args[0]
      return super unless i.is_a?(Prism::IfNode) && n.is_a?(Prism::CallNode) && (arms = [i.statements, i.subsequent.is_a?(Prism::ElseNode) ? i.subsequent.statements : nil]).all? { |a| a&.body&.size == 1 && a.body[0].is_a?(Prism::StringNode) }
      split = (@split_renders ||= {}.compare_by_identity)[n] ||= begin
        calls = arms.map { |a| a.copy(body: [n.copy(arguments: n.arguments.copy(arguments: [a.body[0], *n.arguments.arguments[1..]]))]) }
        i.copy(statements: calls[0], subsequent: i.subsequent.copy(statements: calls[1]))
      end
      write_node(split)
      NIL
    end

    # t("kinds.#{kind}") where kind may be nil or one of several kinds: what it writes into the key.
    def choice(n, ps, *rest)
      super(n, ps.map { |p| p.is_a?(V) && !p.parts && (opt?(p.type) || any?(p.type)) ? held(settle(V.new(nil, :str, nil, [p]))) : p }, *rest)
    end

    # ---------- has_rich_text ----------

    # record.about: the text a record has beside its table. What Action Text makes of the HTML it keeps (the HTML again,
    # its words) is asked of the app's Ruby, once for each text; how it is drawn on a page (to_s) is Rails'.
    def static?(v) = v.type == :own_controller || super
    # Kept as the row it stands in, or none: a record always has its rich text, be it an empty one.
    def blood(t) = t == :rich_text ? "Option<u32>" : t == :rich_content || t == :rich_fragment || (t.is_a?(Array) && t[0] == :rich_found) ? "rt.S" : super
    def show(t) = t.is_a?(Array) && t[0] == :rich_found ? "the elements #{t[1]} of a rich text" : { rich_text: "rich text", rich_content: "the body of a rich text", rich_fragment: "the fragment of a rich text", own_controller: "the controller" }[t] || super
    def obj_call(me, n, args, used)
      if args.empty? && !n.block && (r = rich_text_of(me.type[1], n.name)) && ((d = @app.find_def(me.type[1], n.name)).nil? || d.file.to_s.include?("action_text") || d.file.to_s.include?("actiontext"))
        row = association(held(me), r, n) || super(me, Hashes::Rewritten.new(n, [], nil, r.name), [], true) or nope("the rich text #{n.name}", n)
        return V.new(held(row).code, :rich_text)
      end
      super
    end
    def rich_text_of(c, name)
      return unless defined?(ActionText::RichText)
      k = @app.model(c)
      r = k.reflect_on_association(:"rich_text_#{name}")
      r if r && r.macro == :has_one && r.klass <= ActionText::RichText
    end
    # The HTML it keeps, nil where there is none.
    def rich_stored(me)
      x = tmp
      hold("(if #{held(me).code} is .Some(#{x}) { #{pool("ActionText::RichText")}[#{x}.to_u64()].c_body } else { Option<rt.S>.None })", [:opt, :str])
    end
    def rich_words(me)
      out, x = tmp, tmp
      from = rich_stored(me)
      emit "let #{out}: rt.S = #{zero(:str)}"
      emit "if #{from.code} is .Some(#{x}) { if #{x}.len() > 0 { #{out} = cx.rt.ask(\"rich_words\", [#{x}])? } }"
      V.new(out, :str)
    end
    def rich_text_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      me = held(me)
      case n.name
      when :nil? then from_ruby(false)
      when :present? then V.new("!cx.rt.blank(#{rich_words(me).code})", :bool)
      when :blank?, :empty? then n.name == :blank? ? V.new("cx.rt.blank(#{rich_words(me).code})", :bool) : V.new("(#{rich_words(me).code}.len() == 0)", :bool)
      when :presence then hold("(if cx.rt.blank(#{rich_words(me).code}) { Option<Option<u32>>.None } else { Option<Option<u32>>.Some(#{me.code}) })", [:opt, :rich_text])
      when :body then V.new(rich_stored(me).code, [:opt, :rich_content])
      when :to_plain_text then rich_words(me)
      end
    end
    def rich_content_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      case n.name
      when :to_html then hold("cx.rt.ask(\"rich_html\", [#{me.code}])?", :str)
      when :to_plain_text then hold("cx.rt.ask(\"rich_words\", [#{me.code}])?", :str)
      when :fragment then V.new(me.code, :rich_fragment)
      end
    end
    # content.fragment: the HTML as Action Text parses it, asked of Action Text itself. find_all(tag) by a name known
    # here, and whether that found any; its words as the fragment gives them (attachments as they stand in the HTML).
    def rich_fragment_call(me, n, args, _used)
      return nil unless n.block.nil?
      case n.name
      when :to_plain_text then args.empty? ? hold("cx.rt.ask(\"rich_fragment_words\", [#{me.code}])?", :str) : nil
      when :find_all
        tag = args.size == 1 && settle(expr(args[0]))
        nope("find_all on the fragment of a rich text by #{tag ? show(tag.type) : "more than one name"}", n) unless tag && tag.type == :str && tag.lit.is_a?(String) && tag.lit.match?(/\A[a-z][a-z0-9-]*\z/)
        V.new(me.code, [:rich_found, tag.lit])
      end
    end
    def rich_found_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil? && %i[empty? any? present? blank? none?].include?(n.name)
      has = hold("cx.rt.rich_has(#{me.code}, #{text(me.type[1])})?", :bool)
      %i[any? present?].include?(n.name) ? has : V.new("!#{has.code}", :bool)
    end
    # record&.about: nothing where there is no record.
    def rich_text_maybe(me, n)
      return V.new("!(#{me.code}.is_some())", :bool) if n.name == :nil?
      return unless %i[present? blank? presence].include?(n.name)
      rich_text_call(hold("(match #{me.code} { .Some(x) => x, .None => Option<u32>.None })", :rich_text), n, [], true)
    end
    # What is never blank, as Ruby has it: it answers to no `empty?`.
    NEVER_BLANK = %i[int float time date ztime moment span dspan mspan irange decimal zone uri match enum].freeze
    # Whether there is nothing in it: of a query by asking the database, of an object by its own `blank?` or `empty?`.
    def blank(v)
      t = v.type
      return "cx.rt.blank(#{rich_words(held(v)).code})" if t == :rich_text
      return "true" if t == [:arr, :nil] || t == [:opt, [:arr, :nil]] # an empty list has no place of its own
      if opt?(t) && asked_to_know?(t[1])
        none = tmp
        emit "let #{none}: bool = true"
        some(held(v)) { |x| emit "#{none} = #{blank(x)}" }
        return none
      end
      return "!#{hold("#{model_fn(t[1], :there)}(mut cx, #{v.code})?", :bool).code}" if t.is_a?(Array) && t[0] == :rel
      if inst?(t) && (own = own_blank(t))
        r = settle(typed_call(v, Hashes::Rewritten.new(Prism.parse("x.#{own}").value.statements.body[0], [], nil, own), [], true))
        return truth(r)
      end
      # The request of a controller is an object with no `empty?` of its own: never blank.
      return "false" if t == :request && @fn.kind != :middleware && defined?(ActionDispatch::Request) && !ActionDispatch::Request.method_defined?(:empty?)
      # (In a middleware the request and its parts are asked in their own ways.)
      nope("whether #{show(t)} is blank") if t.is_a?(Symbol) && @fn.kind != :middleware && !static?(v) && super == "false" && !NEVER_BLANK.include?(t) && !%i[never bool].include?(t)
      super
    end
    def own_blank(t) = %i[blank? empty?].find { |m| @app.find_def(klass(t), m) }
    def asked_to_know?(t) = t == :rich_text || (t.is_a?(Array) && t[0] == :rel) || (inst?(t) && !!own_blank(t))
    def truth(v) = v.type == :rich_text ? "true" : super
  end
  class Compiler
    prepend Rich
  end
end
