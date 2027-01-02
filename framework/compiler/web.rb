module Bor
  # Controllers, templates and the helpers they call. Helpers write to the page where they stand; nothing is built and copied.
  class Facts
    module Asks
      def self.view_formats(_app) = (ActionView::Base.default_formats || %i[html text js css xml json]).map(&:to_s)
    end
  end
  class Compiler
    # ---------- calls without a receiver ----------

    def free_call(n, args, used)
      return @fn.vars[n.name] if args.empty? && n.receiver.nil? && @fn.vars.key?(n.name)
      name = n.name.to_s
      return rel_call(@fn.me, n, args, used) if @fn.kind == :relation
      if @fn.me && @fn.kind == :model && (r = obj_call(@fn.me, n, args, used)) then return r end
      if %i[controller view].include?(@fn.kind)
        # The app's own method of a route's name stands before the route's.
        if name.end_with?("_path", "_url") && (r = own(n, args)) then return r end
        r = route_call(name, args) and return r
        return send(:"do_#{name}", n, args) if respond_to?(:"do_#{name}", true)
        return capture { send(:"write_tag_#{name}", n, args, n.block) } if @fn.kind == :view && respond_to?(:"write_tag_#{name}", true)
      end
      own(n, args)
    end
    def view? = @fn.kind == :view

    # A method of the class or module the code stands in; a page also sees its controller's helper methods.
    def own(n, args)
      if view?
        note(:own, n.name, :view)
        c = Object.const_get(@fn.raw_cls)
        nope("a helper called outside a page", n) unless c.respond_to?(:_helper_methods)
        if c._helper_methods.include?(n.name) && (d = @app.find_def(c, n.name)) then kind, mod = :controller, d.owner
        elsif (d = @app.find_def(c._helpers, n.name)) then kind, mod = :view, d.owner end
      elsif @fn.kind == :module && (d = @app.find_def(@fn.mod, n.name, singleton: true)) then kind, mod = :module, @fn.mod
      elsif @fn.kind == :current
        unless (d = @app.find_def(@fn.mod, n.name))
          # self.user = x: the attribute set; before, this read an attribute named "user=", which was nil.
          return current_set(@fn.mod, n.name.to_s.chomp("=").to_sym, expr(args[0]), n) if n.name.end_with?("=") && args.size == 1
          nope("`#{n.name}` in #{@fn.mod.name}, which is no attribute of it", n) unless args.empty? && current_attr?(@fn.mod, n.name)
          return current_get(@fn.mod, n.name, n)
        end
        kind, mod = :current, @fn.mod
      elsif @fn.kind == :controller && (note(:own, n.name, :controller); d = @app.find_def(@fn.raw_cls, n.name)) then kind, mod = :controller, d.owner end
      return nil unless d
      vals, named = arguments(args)
      call_def(d, nil, vals, n, kind:, mod:, named:)
    end

    # post_path(post), edit_post_url(post, format: :json), articles_path(page: 2, anchor: "top")
    def route_call(name, args)
      m = name.match(/\A(\w+)_(path|url)\z/) or return nil
      r = @app.routes.find { _1.name == m[1] } or return nil
      vals, opts = arguments(args)
      # Options that are only known when the page is asked for go into the query.
      late = vals.pop if vals.any? && hash?(vals.last.type)
      opts = vals.pop.lit.merge(opts) if vals.any? && vals.last.type == :options && vals.last.lit
      link_for(r, vals, late ? opts.merge("\0late": late) : opts.dup, full: m[2] == "url")
    end
    # A helper of the routes' own (Rails.application.routes.url_helpers.x_path): the address is made with no request
    # behind it, so nothing of the page's own address is recalled and no controller's default_url_options are asked.
    def offline_route_call(name, args, n)
      nope("#{name} of the routes' own helpers, which needs a host", n) if name.end_with?("_url")
      nope("#{name} of the routes' own helpers, where the routes have default_url_options", n) if Rails.application.routes.default_url_options.any?
      was, @offline = @offline, true
      route_call(name, args)
    ensure
      @offline = was
    end
    def link_for(r, vals, opts, full: false)
      opts = opts.dup
      late = opts.delete(:"\0late")
      # url_for of the page itself always asks the formatter, which recalls.
      asked = opts.delete(:"\0formatter")
      bare = opts.empty? && late.nil? && !asked
      @app.filled(r, vals.size, opts.keys).each { |name, i| opts[name] = vals[i] }
      parts = full ? [V.new("cx.rt.str(cx.rt.base)", :str).then { hold(_1.code, :str) }] : []
      segs = r.segs
      # The optional part in front, usually a language.
      if segs[0].to_s.start_with?("?")
        front = front_part(r, segs[0][1..].to_sym, opts, vals, bare, late)
        opts.delete(segs[0][1..].to_sym)
        segs = segs.drop(1)
        # Alone it is the whole address: "/fr", or "/" without it.
        front = hold("cx.rt.or_root(#{settle(front).code}, #{text("/")})", :str) if front && segs.empty? && !front.lit
        parts << front if front && front.lit != ""
        front_given = front && (front.lit.nil? || front.lit != "")
      end
      if segs.any? { _1.include?("(") || _1.start_with?("*") || _1.match?(/.:|\A:\w+\W/) }
        parts.concat(spec_parts(r, r.journey.path.spec, opts) || nope("the address needs more"))
        parts << "/" if parts.empty? || (full && parts.size == 1)
        segs = nil
      end
      # What a hash known only when the page is asked for has under a name of the address goes there.
      from_late = ->(k) { late && hash_get(late, from_ruby(late.type[1] == :str ? k : k.to_sym)) }
      # A part not given is the route's default for it (the named route's helper merges its defaults in), if it has one.
      from_default = ->(k) { (d = r.defaults[k.to_sym]).is_a?(String) || d.is_a?(Symbol) || d.is_a?(Integer) ? from_ruby(d.to_s) : nil }
      segs&.each { |s| parts << "/"; parts << (s.start_with?(":") ? param_of(opts.delete(s[1..].to_sym) || from_late.(s[1..]) || from_default.(s[1..]) || nope("the address needs #{s[1..]}")) : s) }
      parts << "/" if segs&.empty? && !front_given
      if (f = opts.delete(:format))
        # A route with no place for a format (get "manifest.json", format: false) leaves a format it is given out.
        nope("an address whose format is worked out") unless f.type == :nil || [String, Symbol, FalseClass, TrueClass].any? { f.lit.is_a?(_1) }
        parts << "." << f.lit.to_s if r.format
      end
      anchor = opts.delete(:anchor)
      anchor = nil if anchor&.type == :nil
      nope("a computed anchor") if anchor && !anchor.lit
      anchor &&= "##{ActionDispatch::Journey::Router::Utils.escape_fragment(anchor.lit.to_s)}"
      # One that is nil is left out.
      opts = opts.reject { |_, v| v.type == :nil }
      if late || opts.any? { |_, v| opt?(v.type) || any?(v.type) || hash?(v.type) || v.type == :options || arr?(v.type) }
        opts = opts.transform_values { |v| v.type == :options || (v.parts && v.parts[0] == :list) ? real(v) : v }
        return V.new(nil, :str, nil, squeeze([*parts, late_query(r, late, opts), *anchor]))
      end
      opts.sort_by { _1[0].to_s }.each_with_index { |(k, v), i|
        nope("a query of #{show(v.type)}") if opt?(v.type) || !%i[int str sym].include?(v.type)
        parts << (i.zero? ? "?" : "&") << "#{CGI.escape(k.to_s)}=" << (v.type == :int ? v : hold("form_part(mut cx, #{settle(v).code})", :str)) }
      parts << anchor if anchor
      V.new(nil, :str, nil, squeeze(parts))
    end
    # What stands in the optional part in front of an address, as Journey's formatter decides it: what the link gives;
    # or, when the link does not name it, what this page's own address has there (it is recalled), if the route was
    # drawn in a scope that names the part, or if the link gives a part that stands after it. A helper called with
    # nothing but the parts it must have, of a route with no rules for its parts, recalls nothing (Rails writes such
    # an address without asking the formatter). Gives "/fr" or "".
    def front_part(r, name, opts, vals, bare, late)
      # A hash of the program that names the part itself sends the request to Rails (late_query): here it does not.
      # With options it is no bare call; and whether it gives a part that stands further on must be known.
      bare &&= !late
      nope("the address may need #{name}") if late && r.journey.required_parts.any? { |p| !opts.key?(p) && !opts.key?(p.to_s) } && r.journey.required_parts.size > vals.size
      if opts.key?(name)
        v = settle(opts[name])
        return from_ruby("") if v.type == :nil
        one = ->(x) { V.new(nil, :str, nil, ["/", param_of(x)]) }
        return one.(v) unless opt?(v.type)
        v = held(v)
        out = tmp
        emit "let #{out}: rt.S = #{zero(:str)}"
        some(v) { |x| emit "#{out} = #{settle(one.(x)).code}" }
        return V.new(out, :str)
      end
      # (the routes' own helpers have no page to recall from, and nobody's default_url_options)
      return from_ruby("") if @offline
      j = r.journey
      quick = j.path.requirements.empty? && r.segs.none? { _1.include?("*") } && bare && vals.size == j.required_parts.size
      scoped = j.respond_to?(:scope_options) ? j.scope_options.keys : []
      if quick
        own = Rails.application.routes.default_url_options.any? || (@fn.raw_cls && (c = (Object.const_get(@fn.raw_cls) rescue nil)) && c.respond_to?(:instance_method) && (c.instance_method(:default_url_options).owner.name.to_s.start_with?("Action") ? false : true rescue false))
        return from_ruby("") unless own
        # With options of the app's own the formatter is asked after all, when they are not empty: only then would
        # a part named by the scope be recalled.
        nope("a link past a part in front that its scope names, with default_url_options of the app's own") if scoped.include?(name)
        return hold("cx.rt.front_link(#{text(name.to_s)}, #{text("/")}, false)", :str)
      end
      after = j.parts.drop_while { _1 != name }.drop(1)
      kept = scoped.include?(name) || after.any? { |p| (opts.key?(p) && opts[p].type != :nil) || scoped.include?(p) }
      # default_url_options may name it for every link (path_params): that comes before what is recalled.
      hold("cx.rt.front_link(#{text(name.to_s)}, #{text("/")}, #{kept ? true : false})", :str)
    end
    # The address of a route with parts that may be left out: each is written when all it names is given.
    def spec_parts(r, s, opts)
      k = ->(x) { x.name.to_s.delete_prefix(":").delete_prefix("*").to_sym }
      case s.type
      when :CAT then a = spec_parts(r, s.left, opts) and b = spec_parts(r, s.right, opts) and a + b
      when :GROUP
        names = s.left.to_enum(:each).select { _1.type == :SYMBOL || _1.type == :STAR }.map { |x| x.type == :STAR ? k.(x.left) : k.(x) }
        return [] if names.include?(:format) || !names.all? { opts.key?(_1) && opts[_1].type != :nil }
        maybe_nil = names.select { opt?(opts[_1].type) }
        return spec_parts(r, s.left, opts) if maybe_nil.empty?
        # Written when all it names is there while the program runs.
        there = maybe_nil.to_h { |n| [n, held(opts[n])] }
        inner = opts.merge(there.transform_values { |v| V.new("#{v.code}_x", v.type[1]) })
        out = tmp
        code, v = lines { @fn.depth += 1; x = settle(V.new(nil, :str, nil, squeeze(spec_parts(r, s.left, inner) || nope("an address with this optional part")))); @fn.depth -= 1; x }
        emit "let #{out}: rt.S = #{zero(:str)}"
        there.each_value { |v| emit "if #{v.code} is .Some(#{v.code}_x) {" }
        @fn.lines.concat(code)
        emit "#{out} = #{v.code}"
        there.each_value { emit "}" }
        names.each { opts.delete(_1) }
        [V.new(out, :str)]
      when :SYMBOL
        v = opts.delete(k.(s)) or return
        [param_of(v)]
      when :STAR then nope("an address with a part of any length")
      when :SLASH then ["/"]
      when :DOT then ["."]
      when :LITERAL then [s.left.to_s]
      else nope("this address") end
    end
    # A name the source spells out, whole or in pieces the compiler knows (`:"hide_#{what}"` for each of a constant
    # list): nil when it is worked out as the program runs.
    def spelled(v)
      return v.lit.to_s if v.lit.is_a?(String) || v.lit.is_a?(Symbol)
      return nil unless v.parts && %i[str sym].include?(v.type)
      v.parts.map { |p| p.is_a?(String) ? p : p.is_a?(V) && !p.parts && (p.lit.is_a?(String) || p.lit.is_a?(Symbol) || p.lit.is_a?(Integer)) ? p.lit.to_s : (return nil) }.join
    end
    # The locals a render names, when the source spells the hash out. A hash that is only known when the page runs is
    # not taken for no locals (a partial with defaults of its own would be drawn with those): Rails draws it.
    def spelt_locals(v, n) = v.lit.is_a?(Hash) ? v.lit : nope("render with locals: that are worked out", n)
    # What an option says when the source spells it out; nil when it is not given. One that is only known when the
    # page runs is never taken for "not given": Rails writes that page.
    def said_or_none(v, what, n)
      return nil if v.nil? || v.type == :nil
      v.lit.nil? ? nope("#{what} that is worked out", n) : v.lit
    end
    def squeeze(parts) = parts.chunk_while { |a, b| a.is_a?(String) && b.is_a?(String) }.flat_map { |c| c[0].is_a?(String) ? [c.join] : c }
    def param_of(v)
      v = need(v, :to_param)
      return "" if v.type == :never
      if v.type.is_a?(Array) && v.type[0] == :obj
        if (d = @app.find_def(v.type[1], :to_param))
          v = held(v)
          s = settle(call_def(d, v, [], d.node, kind: :model, mod: d.owner))
          s = need(s, :to_param)
          return s if s.type == :int
          nope("a to_param that is #{show(s.type)}") unless %i[str sym].include?(s.type)
          return hold("url_part(mut cx, #{s.code})", :str)
        end
        return need(V.new("#{rec(v)}.c_id", [:opt, :int]), :to_param)
      end
      if v.type.is_a?(Array) && v.type[0] == :inst
        v = settle(typed_call(v, Prism.parse("x.to_param").value.statements.body[0], [], true) || nope("#{show(v.type)} in an address"))
        v = need(v, :to_param)
      end
      return v if v.type == :int
      if any?(v.type)
        v = fan(v) { |x| x.type == :nil ? V.new("0", :never).tap { emit "if true { fail cx.rt.elsewhere(\"an address that needs what is nil\") }" } : settle(V.new(nil, :str, nil, [(x.type.is_a?(Array) && %i[obj inst].include?(x.type[0]) ? param_of(x) : nil) || typed_call(x, Prism.parse("x.to_param").value.statements.body[0], [], true) || typed_call(x, Prism.parse("x.to_s").value.statements.body[0], [], true) || nope("#{show(x.type)} in an address")])) }
      end
      v = V.new(v.code, :str) if v.type == :sym
      v = from_ruby(v.lit.to_s) if v.type == :bool && !v.lit.nil?
      nope("#{show(v.type)} in an address") unless %i[str safe].include?(v.type)
      hold("url_part(mut cx, #{v.code})", :str)
    end
    def route_named(name) = @app.routes.find { _1.name == name }
    def key_of(c) = c.gsub("::", "_").underscore
    # What a link may point at: text, a record, or :back.
    def address(v, full: false)
      return v unless v.type.is_a?(Array) || v.type == :nil
      v = need(v, :to_model)
      # Never reached: what came before it always raises.
      return from_ruby("") if v.type == :never
      return v if v.type == :str
      nope("a link to #{show(v.type)}") unless v.type.is_a?(Array) && v.type[0] == :obj
      r = route_named(key_of(v.type[1])) or nope("no route for a #{v.type[1]}")
      link_for(r, [v], {}, full:)
    end

    # ---------- controllers ----------

    def do_params(_n, _a) = V.new("1", :params)
    def params_call(me, n, args, _used)
      case n.name
      when :[] then V.new("cx.rt.param_text(#{me.code}, #{expr(args[0]).code})", [:opt, :str])
      when :expect
        a = expr_or_shape(args[0])
        return hold("cx.rt.expect_text(#{me.code}, #{a.code})?", :str) if a.type == :sym
        key, names = a.lit.first
        list = names.lit.map(&:to_s)
        hold("cx.rt.expect_hash(#{me.code}, #{text(key)}, [#{list.map { text(_1) }.join(", ")}])?", [:attrs, list])
      when :require
        k = expr(args[0])
        V.new(hold("cx.rt.require_any(#{me.code}, #{k.code})?", :str).code, [:required, me.code, k.code])
      when :permit then V.new(me.code, [:attrs, args.map { |x| (w = expr(x).lit).is_a?(String) || w.is_a?(Symbol) ? w.to_s : nope("permit with a name that is worked out", x) }])
      end
    end
    # What params.require found: a hash when it is asked for its keys, else text.
    def required_call(me, n, args, used)
      if %i[permit [] expect].include?(n.name)
        h = V.new(hold("cx.rt.require_hash(#{me.type[1]}, #{me.type[2]})?", :node).code, :params)
        return params_call(h, n, args, used)
      end
      typed_call(V.new(me.code, :str), n, args, used)
    end
    # The names in `post: [:title, :body]` are read, not built.
    def expr_or_shape(n)
      return expr(n) unless n.is_a?(Prism::KeywordHashNode)
      a = n.elements[0]
      nope("this shape of params.expect", n) unless n.elements.size == 1 && a.value.is_a?(Prism::ArrayNode) && a.value.elements.all?(Prism::SymbolNode)
      V.new(nil, :options, { a.key.unescaped => V.new(nil, :names, a.value.elements.map(&:unescaped)) })
    end

    # A status: a number, or a name the compiler can read. One that may be nil is asked for what it holds (nil is
    # Rails' to answer); a name that is worked out is not guessed at. (Taken as it came, such a status was 0.)
    def status_of(v)
      v = need(settle(v), :status) if v.lit.nil? && opt?(v.type)
      return v.lit ? v.lit.to_s : v.code + ".to_u16()" if v.type == :int
      code = [Symbol, String, Integer].any? { v.lit.is_a?(_1) } ? Rack::Utils.status_code(v.lit) : 0
      nope("a status that is worked out (#{show(v.type)})") unless code.positive?
      code.to_s
    end
    def do_redirect_to(_n, args)
      to = expr(args[0])
      o = args[1] ? expr(args[1]).lit : {}
      notices(o)
      to = settle(address(to))
      to = need(to, :to_s)
      # An address that is never there: what raises stands before this line.
      emit "cx.rt.redirect(#{to.type == :never ? "rt.S { v: 0 }" : to.code}, #{o[:status] ? status_of(o[:status]) : 302})"
      V.new("true", :bool)
    end
    def notices(o) = %i[notice alert].each { |k| flash_put(k, o[k], false) if o[k] }
    # A message that may be nil: given with a redirect it is then no message; stored by the app itself, Rails keeps the nil.
    def flash_put(k, v, kept, now: false)
      v = settle(v)
      return (emit("if true { fail cx.rt.elsewhere(\"a flash message that is nil\") }") if kept) if v.type == :nil
      v = fan(v) { |x| x.type == :nil ? NIL : settle(V.new(nil, :str, nil, [x])) } if any?(v.type)
      if opt?(v.type)
        v = held(v)
        x = tmp
        code, = lines { flash_put(k, V.new(x, v.type[1]), kept, now:) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit kept ? "} else { fail cx.rt.elsewhere(\"a flash message that is nil\") }" : "}"
        return
      end
      nope("#{show(v.type)} as a flash message") unless %i[str safe sym].include?(v.type)
      emit "cx.rt.flash_set#{"_now" if now}(#{q(k.to_s)}, #{v.code})"
    end
    def do_head(_n, args)
      nope("head with headers") if args.size > 1
      code = status_of(expr(args[0]))
      emit "cx.rt.status = #{code}"
      # An answer without a body still says in which format it would have been, where none is said yet; one of a
      # status that has no content (1xx, 204, 205, 304) says none (Rails' include_content?).
      # A kind said before keeps its name and loses its charset (response.charset = false).
      emit "if !(cx.rt.status < 200 || cx.rt.status == 204 || cx.rt.status == 205 || cx.rt.status == 304) { if cx.rt.ctype.is_empty() { cx.rt.ctype = cx.rt.bare_type()? } else { cx.rt.ctype = cx.rt.without_charset(cx.rt.ctype) } }"
      emit "cx.rt.performed = true"
      emit "cx.rt.vary = false" # only a render says what the answer varies by, even one of nothing
      V.new("true", :bool) # `head :x and return` goes on past the `and`
    end
    def do_render(n, args)
      return capture { write_tag_render(n, args, n.block) } if view?
      o = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      plain = args[0].equal?(o) ? nil : args[0]
      opts = {}
      o&.elements&.each { |a| opts[a.key.unescaped.to_sym] = a.key.unescaped == "json" ? a.value : expr(a.value) }
      emit "cx.rt.status = #{status_of(opts[:status])}" if opts[:status]
      if (loc = opts[:location])
        s = settle(address(loc, full: true))
        emit "cx.rt.location = cx.rt.owned(#{s.code})"
      end
      if (opts.key?(:json) || opts.key?(:plain)) && (more = opts.keys - %i[json plain status location layout]).any? then nope("render with #{more.join(", ")}", n) end
      if opts[:json]
        emit "cx.rt.ctype = \"application/json; charset=utf-8\""
        # Rails 8.1's defaults (escape_json_responses false): render json: escapes neither <, >, & nor the line
        # separators. Elsewhere, and in JSON written by templates, what the app's JSON settings say.
        k = Object.const_get(@fn.raw_cls)
        note(:cattr, :escape_json_responses)
        plain = k.respond_to?(:escape_json_responses?) && !k.escape_json_responses?
        emit "cx.rt.json_plain()" if plain
        json(expr(opts[:json]))
        emit "cx.rt.json_escaped()" if plain
        emit "cx.rt.performed = true"
      elsif opts[:plain]
        emit "cx.rt.ctype = \"text/plain; charset=utf-8\""
        body = settle(opts[:plain])
        emit "cx.rt.raw(#{body.type == :never ? zero(:str) : body.code})"
        emit "cx.rt.performed = true"
      else
        page_with(n, plain ? expr(plain).lit || nope("render of a template whose name is worked out", n) : nil, opts)
      end
      V.new("true", :bool)
    end
    def folder = Object.const_get(@fn.cls).controller_path

    def renders_itself?(node)
      found = false
      w = ->(x) { found ||= x.is_a?(Prism::CallNode) && x.name == :render && x.receiver.nil? && x.arguments; x.compact_child_nodes.each(&w) unless found }
      w[node]
      !!found
    end
    # The template in the format asked for, inside its layout.
    # `own`: a layout named or refused by the render itself; `locals`: what it hands to the template.
    def show_template(path, node = nil, own: nil, locals: {})
      cls = Object.const_get(@fn.cls)
      call = ->(at, f, given = {}) { "#{template(at, f, given)}(#{["mut cx", *given.values.map(&:code)].join(", ")})?" }
      # A template of the parent's stands in for one that is missing.
      path = cls.ancestors.grep(Class).select { _1.respond_to?(:controller_path) && _1.controller_path }.map { "#{_1.controller_path}/#{path.delete_prefix("#{folder}/")}" }.find { @app.view_names(_1).any? } || path if path.start_with?("#{folder}/")
      formats = @app.view_names(path)
      formats &= [@fn.format] if @fn.format
      nope("no template #{path}#{" for #{@fn.format}" if @fn.format}", node) if formats.empty?
      unless @fn.format
        facts.same(["view_formats"], "the formats Action View looks in for */*")
        emit "cx.rt.pick_any([#{formats.map { q(_1) }.join(", ")}], [#{Facts::Asks.view_formats(@app).map { q(_1) }.join(", ")}])"
      end
      formats.each_with_index do |f, i|
        emit "#{"} else " if i.positive?}if cx.rt.wants(#{q(f)}) {" unless @fn.format
        in_each_tongue(path, f) { |at| emit call.(at, f, locals) }
        # `layout x, only:/except:`: for an action the conditions leave out, Rails looks for the layout as though the
        # class named none (_implied_layout_name, then the parent's).
        lcls = cls
        if own.nil? && f == "html" && cls._layout_conditions.any?
          conds = cls._layout_conditions
          nope("a layout with conditions #{conds.keys.join(", ")}", node) unless (conds.keys - %i[only except]).empty? && @fn.action
          act = @fn.action.to_s
          unless conds[:only] ? conds[:only].include?(act) : !conds[:except].include?(act)
            if @app.views.key?(["layouts/#{cls.controller_path}", f]) then own = "layouts/#{cls.controller_path}"
            else
              lcls = cls.superclass
              nope("a layout with conditions in #{lcls.name} too", node) if lcls._layout_conditions.any?
            end
          end
        end
        nope("a layout of its own", node) if own.nil? && f == "html" && (!(lcls._layout.nil? || lcls._layout == false || lcls._layout.is_a?(String) || (lcls._layout.is_a?(Proc) && beside_the_answer?(lcls._layout))))
        layout = own.is_a?(String) ? own : own == false ? nil : layout_for(lcls, f)[0]
        if f == "html" && layout
          emit "let page_#{i} = std.mem.replace(mut cx.rt.out, std.mem.take(mut cx.inner))"
          emit "cx.inner = move page_#{i}"
          # Turbo asks for a frame's page in a layout of its own, unless the controller names one.
          framed = own.nil? && lcls._layout.is_a?(Proc) && @app.view_names("layouts/turbo_rails/frame").any?
          emit "if cx.rt.frame { #{template("layouts/turbo_rails/frame", f)}(mut cx)? } else {" if framed
          in_each_tongue(layout, f) { |at| emit "#{template(at, f)}(mut cx)?" }
          emit "}" if framed
          emit "cx.inner.clear()"
        end
        emit "cx.rt.ctype = #{q({ "html" => "text/html; charset=utf-8", "json" => "application/json; charset=utf-8", "turbo_stream" => "text/vnd.turbo-stream.html; charset=utf-8" }[f] || "#{Mime[f] || nope("a template for #{f}", node)}; charset=utf-8")}"
      end
      emit "} else { fail cx.rt.no_format(\"no template for this format\") }" unless @fn.format
      emit "cx.rt.performed = true"
    end
    def template(path, format, locals = {}, cls = @fn.raw_cls)
      v = @app.view(path, format) or nope("no template #{path}.#{format}")
      types = locals.transform_values(&:type)
      key = [:view, path, format, cls, @fn.action, types]
      name = "v_#{path.gsub(/\W/, "_")}_#{format}_#{fn_id(key)}"
      unless @fns.key?(key)
        function(key, name, args: types, file: v.file, cls:, format:, kind: :view, mod: Object.const_get(cls), action: @fn.action) { @fn.tree = v.ast; v.kind == :jbuilder ? jbuilder(v.ast) : body(v.ast); NIL }
        @fns[key] = quiet(@fns[key])
      end
      name
    end
    # A template returns nothing.
    def quiet(ls) = ls.map { |l| l.sub("-> Option<i64> needs", "needs").sub(/\Areturn \.None\z/, "return") }

    def do_respond_to(n, _args)
      f = n.block.parameters.parameters.requireds[0].name
      scope({ f => V.new("0", :format) }) { body(n.block.body) }
      emit "if !cx.rt.performed { fail cx.rt.no_format(\"no answer in this format\") }"
      NIL
    end
    def format_call(_me, n, _args, _used)
      f = n.name.to_s
      was, @fn.format = @fn.format, f
      code, = lines { n.block ? body(n.block.body) : show_template("#{folder}/#{@fn.action}", n) }
      @fn.format = was
      emit "if !cx.rt.performed && cx.rt.wants(#{q(f)}) {"
      @fn.lines.concat(code)
      emit "}"
      NIL
    end
    def do_flash(_n, _a) = V.new("0", :flash)
    def flash_call(_me, n, args, _used)
      return V.new("cx.rt.flash_empty()", :bool) if %i[empty? none?].include?(n.name)
      return V.new("!cx.rt.flash_empty()", :bool) if %i[any? present?].include?(n.name)
      if n.name == :each
        i = tmp
        emit "let n#{i} = cx.rt.flash_all()"
        emit "for #{i} in 0..n#{i} {"
        @fn.depth += 1
        call_block(blk_of(n.block), [hold("cx.rt.slots[cx.rt.slots.len() - n#{i} + #{i}].0", :str), hold("cx.rt.slots[cx.rt.slots.len() - n#{i} + #{i}].1", :str)])
        @fn.depth -= 1
        emit "}"
        emit "cx.rt.slots.truncate(cx.rt.slots.len() - n#{i})"
        return NIL
      end
      # flash.now: what is said there is for this request only (Rt.flash_set_now).
      return V.new("0", :flash_now) if n.name == :now && args.empty? && !n.block
      flash_at(n, args, false)
    end
    def flash_now_call(_me, n, args, _used) = flash_at(n, args, true)
    def flash_at(n, args, now)
      nope("flash#{".now" if now}.#{n.name}", n) unless %i[[] []=].include?(n.name) && args[0]
      if n.name == :[]=
        v = held(settle(expr(args[1])))
        flash_under(args[0], n) { |k| flash_put(k, v, true, now:) }
        return NIL
      end
      k = spelled(expr(args[0])) or nope("a flash under a name that is worked out", n)
      hold("cx.rt.flash_get(#{q(k.to_s)})", [:opt, :str])
    end
    # The name a flash is said under: one the source spells out, or one of two words by a name that is only read
    # (`flash.now[ok ? :notice : :alert] = text`): then each in its own arm.
    def flash_under(node, n)
      x = node
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      other = x.is_a?(Prism::IfNode) ? (x.respond_to?(:subsequent) ? x.subsequent : x.consequent) : nil
      word = ->(st) { st && st.body.size == 1 && (st.body[0].is_a?(Prism::SymbolNode) || st.body[0].is_a?(Prism::StringNode)) ? st.body[0].unescaped : nil }
      t = x.is_a?(Prism::IfNode) ? x.predicate : nil
      plain = t.is_a?(Prism::LocalVariableReadNode) || t.is_a?(Prism::InstanceVariableReadNode) || (t.is_a?(Prism::CallNode) && t.variable_call? && @fn.vars.key?(t.name))
      if plain && other.is_a?(Prism::ElseNode) && (a = word[x.statements]) && (b = word[other.statements])
        c = hold(truth(settle(expr(t))), :bool).code
        yes, = lines { @fn.depth += 1; yield(a); @fn.depth -= 1 }
        no, = lines { @fn.depth += 1; yield(b); @fn.depth -= 1 }
        emit "if #{c} {"
        @fn.lines.concat(yes)
        emit "} else {"
        @fn.lines.concat(no)
        emit "}"
        return
      end
      yield(spelled(expr(node)) || nope("a flash under a name that is worked out", n))
    end

    # One route: what comes before the action, the action, and its template if it answered nothing itself.
    def action(r)
      cls = "#{r.controller.camelize}Controller"
      k = @app.const(cls) or raise Unsupported.new("no #{cls}", "config/routes.rb")
      raise Unsupported.new("a controller of a gem", cls) if @app.framework?(Object.const_source_location(cls)[0]) || !Object.const_source_location(cls)[0].start_with?(@app.dir)
      raise Unsupported.new("an address the compiled router cannot tell apart", r.to_s) unless told_apart?(r)
      r.needs.each { |n, re| fits("x", re) if r.shapes.any? { |s| s.parts.include?([n]) } }
      # An error goes to Rails, which runs the app's own handler: what was written is taken back first (Rt.writes).
      @rescues = k.rescue_handlers.any?
      key = [:action, cls, r.action]
      name = "a_#{r.controller.gsub(/\W/, "_")}_#{r.action}"
      function(key, name, file: @app.rel(Object.const_source_location(cls)[0]), cls:, mod: k, kind: :controller, action: r.action) do
        emit "cx.rt.rescues = true" if @rescues
        # A Content-Type that is no media type is an error to Rails before anything of the action runs.
        (@headers ||= {})["content-type"] = true
        emit "cx.rt.content_type_fits()?"
        d = @app.find_def(cls, r.action.to_sym)
        raise Unsupported.new("no such action", "#{cls}##{r.action}") if !d && @app.view_names("#{k.controller_path}/#{r.action}").empty?
        list = @app.callbacks(k, r.action).reject { |_, filter, _| beside_the_answer?(filter) }
        # Each callback stands around those after it: a before runs and may answer, an after runs when what it stands
        # around is done, an around runs with the rest as its block. `halted` says that a before answered: then no
        # after callback runs, and every around goes on behind its yield.
        halted = list.any? { _1[0] == :around } ? tmp : nil
        emit "let #{halted} = false" if halted
        inside = links = nil
        # A callback that stands around the rest runs it from inside a method of its own: names mean here what they mean in
        # the controller, not there.
        here = { vars: {}, me: @fn.me, cls:, mod: k, kind: :controller, file: @fn.file }
        chain = ->(i) { with_ctx(here.merge(vars: {})) { links.(i) } }
        links = ->(i) do
          if i == list.size
            call_def(d, nil, [], d.node, kind: :controller, mod: d.owner) if d
            shown = @app.view_names("#{k.controller_path}/#{r.action}").any?
            if shown || !d
              emit "if !cx.rt.performed {" if d
              # An action that renders it with locals leaves nothing to do here: the template alone, which may not
              # compile without them, is only for a request that comes to this line.
              code, = begin
                lines { show_template("#{k.controller_path}/#{r.action}") }
              rescue Unsupported => e
                raise if !d || e.is_a?(Blocked) || e.is_a?(Refused)
                raise unless renders_itself?(d.node)
                [["fail cx.rt.elsewhere(#{q("the action's own template, without what it is given: #{e.message}"[0, 160])})"]]
              end
              @fn.lines.concat(code)
              emit "}" if d
            else emit "if !cx.rt.performed { cx.rt.status = 204\ncx.rt.performed = true\ncx.rt.vary = false }" end
            next
          end
          kind, filter, conds = list[i]
          m = nil
          case filter
          when Symbol
            if filter == :verify_authenticity_token && kind == :before && !@app.find_def(k, filter)
              # Rails 8.2: it only marks that it ran; the check is verify_request_for_forgery_protection's (forgery82.rb).
              next chain.(i + 1) if forgery82?
              # Rails 8.1: a GET is marked for the check of what it answers (below), and the request is verified, under
              # the callback's own conditions.
              run = -> { emit "cx.rt.origin_marked = cx.rt.method == \"GET\""; if_guarded { emit("cx.rt.verify_csrf()?") }; NIL }
            elsif forgery82? && %i[verify_request_for_forgery_protection append_sec_fetch_site_to_vary_header].include?(filter) && !@app.find_def(k, filter)
              run = forgery82_run(filter, kind, k, list, i)
            elsif filter == :verify_same_origin_request && kind == :after && !@app.find_def(k, filter)
              # JavaScript answered to a GET it marked, and not asked for by a script of the page's own: Rails refuses it.
              run = -> { emit "cx.rt.same_origin_js()?"; NIL }
            else
              m = @app.find_def(k, filter)
              # One of Rails' own, such as no_store.
              raise Unsupported.new("the #{kind} callback #{filter}", cls) unless m || (kind != :around && %i[no_store expires_now reset_session].include?(filter) && respond_to?(:"do_#{filter}", true))
              run = -> { m ? call_def(m, nil, [], m.node, kind: :controller, mod: m.owner) : send(:"do_#{filter}", nil, []) }
            end
          when ->(x) { defined?(::Audited::Sweeper) && x.instance_of?(::Audited::Sweeper) }
            # audited 5.8.0, lib/audited/sweeper.rb: around every action it keeps the controller, the request's address
            # and id, and a way to ask who is signed in, for the audits written while the action runs, and forgets
            # them after it. Compiled code writes no record that is audited (writes.rb), so nothing reads what is kept;
            # what is left of it is that the request is asked for its address. That is an error in one case only: a
            # request that names its own address (Client-Ip) beside what the proxies say (ActionDispatch::RemoteIp).
            # A request with that header is Rails' to judge; any other has an address and nothing happens.
            at = filter.method(:around).source_location[0]
            raise Unsupported.new("the around callback Audited::Sweeper, in a version that has not been read", cls) unless kind == :around && conds.empty? && Digest::SHA256.file(at).hexdigest[0, 16] == "4010780d97d55c77"
            (@headers ||= {})["client-ip"] = true
            emit "if cx.rt.header(\"client-ip\") is .Some(_) { fail cx.rt.elsewhere(\"a request that names its own address, asked for it by the audited gem\") }"
            next chain.(i + 1)
          when Proc
            file, line = filter.source_location
            # A version of the app's own that lets every browser in.
            let_by = nil
            if file.end_with?("metal/allow_browser.rb") && (ours = hook(k, :allow_browser))
              next chain.(i + 1) if ours.node.body.nil? || ours.node.body.body.all?(Prism::NilNode)
              # `def allow_browser(**) = ours? ? nil : super`: Rails' own check, but for the requests the app lets by.
              let_by = lets_by(ours.node) or raise Unsupported.new("allow_browser of the app's own", cls)
            end
            next chain.(i + 1) if file.include?("/importmap-rails-") || file.end_with?("request_forgery_protection.rb")
            if file.end_with?("metal/allow_browser.rb")
              gate = browser_gate(filter, k)
              run = let_by ? -> { emit "if !(#{condition(let_by, k)}) {"; gate.(); emit "}" } : gate
            elsif file.end_with?("metal/content_security_policy.rb")
              run = csp_callback(filter, k)
            elsif file.end_with?("metal/rate_limiting.rb")
              # rate_limit: counted in the cache as Rails counts it (cache.rb).
              run = -> { rate_limited(filter, k) }
            else
              node, at = @app.lambda_node(filter)
              run = -> { with_ctx({ file: at, mod: @app.module_at(filter.source_location) || k }) { scope(closed_over(filter, node)) { body(node.body) } } }
            end
          else raise Unsupported.new("the #{kind} callback #{filter.class}", cls) end
          test = conds.map { |c, want| x = condition(c, k); want ? x : "!(#{x})" }
          # A condition that never holds (`if: -> { request.content_security_policy }` without a policy): the callback never runs.
          next chain.(i + 1) if test.any? { %w[false !(true)].include?(_1) }
          case kind
          when :around
            raise Unsupported.new("an around callback that is a block", "#{cls}, #{filter.inspect[0, 40]}") unless m
            rest = Blk.new(nil, nil, ->(*) do
              to = landing
              was, inside = inside, to
              code, = lines { chain.(i + 1) }
              inside = was
              land(to, code, NIL)
              NIL
            end)
            if test.empty?
              call_def(m, nil, [], m.node, kind: :controller, mod: m.owner, blk: rest)
            else
              # With a condition: around the rest where it holds, and the rest alone where it does not.
              c = tmp
              emit "let #{c} = #{test.join(" && ")}"
              with, = lines { @fn.depth += 1; call_def(m, nil, [], m.node, kind: :controller, mod: m.owner, blk: rest); @fn.depth -= 1 }
              without, = lines { @fn.depth += 1; chain.(i + 1); @fn.depth -= 1 }
              emit "if #{c} {"
              @fn.lines.concat(with)
              emit "} else {"
              @fn.lines.concat(without)
              emit "}"
            end
          when :after
            chain.(i + 1)
            code, = lines { @fn.depth += 1; run.call; @fn.depth -= 1 }
            next if code.empty?
            both = [*test, *("!#{halted}" if halted)]
            emit "if #{both.join(" && ")} {" if both.any?
            @fn.lines.concat(code)
            emit "}" if both.any?
          else
            code, = lines { @fn.depth += 1; run.call; @fn.depth -= 1 }
            if code.any?
              emit "if #{test.join(" && ")} {" if test.any?
              @fn.lines.concat(code)
              emit "}" if test.any?
              if inside
                emit "if cx.rt.performed {"
                emit "#{halted} = true"
                leave(inside, NIL)
                emit "}"
              else emit "if cx.rt.performed { return .None }" end
            end
            chain.(i + 1)
          end
        end
        chain.(0)
        learn([:ret, key], [:opt, :int])
        NIL
      end
      name
    end
    # Callbacks of Rails' own gems that change nothing in the answer to a plain request. A Turbo Frame request, which one
    # of them does change, is left to the engine from the start (Rt.open).
    def beside_the_answer?(f)
      return %i[turbo_tracking_request_id].include?(f) if f.is_a?(Symbol)
      # (A gem's own directory, or Rails' taken from git, where each gem is a directory of rails-<commit>.)
      f.is_a?(Proc) && f.source_location[0].match?(%r{/gems/(?:rails-\h+/(?:actiontext|activestorage)/|(?:actiontext|activestorage|turbo-rails)-)})
    end
    # The one test of `def allow_browser(**) = test? ? nil : super`, a method of the controller asked with nothing.
    def lets_by(d)
      body = d.body.is_a?(Prism::StatementsNode) ? d.body.body : [d.body]
      x = body.size == 1 ? body[0] : nil
      return nil unless x.is_a?(Prism::IfNode) && x.statements&.body&.size == 1 && x.statements.body[0].is_a?(Prism::NilNode)
      other = x.respond_to?(:subsequent) ? x.subsequent : x.consequent
      return nil unless other.is_a?(Prism::ElseNode) && other.statements&.body&.size == 1 && (other.statements.body[0].is_a?(Prism::ForwardingSuperNode) || other.statements.body[0].is_a?(Prism::SuperNode))
      t = x.predicate
      t.is_a?(Prism::CallNode) && t.receiver.nil? && t.arguments.nil? && t.block.nil? ? t.name : nil
    end
    def condition(c, k)
      case c
      when Symbol then m = @app.find_def(k, c) or raise Unsupported.new("the condition #{c}", k.name); truth(call_def(m, nil, [], m.node, kind: :controller, mod: m.owner))
      when Proc then node, = @app.lambda_node(c); scope(closed_over(c, node)) { truth(settle(body(node.body))) }
      else raise Unsupported.new("a condition of a callback", k.name) end
    end

    def do_controller_name(_n, _a) = from_ruby(Object.const_get(@fn.cls).controller_name)
    def do_controller_path(_n, _a) = from_ruby(Object.const_get(@fn.cls).controller_path)
    def do_action_name(_n, _a) = from_ruby(@fn.action)
    def do_request(_n, _a) = V.new("0", :request)
    def request_call(_me, n, args, _used)
      case n.name
      when :get? then V.new("(cx.rt.method == \"GET\" && !cx.rt.head_only)", :bool)
      # A controller and its pages have the path as the router tidied it; middleware before it, as it was sent.
      when :path then hold(@fn.kind == :middleware ? "cx.rt.str(cx.rt.path)" : "cx.rt.route_path()", :str)
      when :url then hold(@fn.kind == :middleware ? "cx.rt.url()" : "cx.rt.route_url()", :str)
      when :fullpath then hold(@fn.kind == :middleware ? "cx.rt.fullpath()" : "cx.rt.route_fullpath()", :str)
      when :original_url then hold("cx.rt.url()", :str)
      when :original_fullpath then hold("cx.rt.fullpath()", :str)
      when :headers then V.new("0", :headers)
      when :path_parameters then V.new("0", :path_params)
      when :content_mime_type
        (@headers ||= {})["content-type"] = true
        hold("(if cx.rt.header(\"content-type\") is .Some(_) { Option<u32>.Some(0) } else { .None })", [:opt, :body_mime])
      when :query_parameters, :GET then V.new("0", :query_params)
      when :base_url then hold("cx.rt.str(cx.rt.base)", :str)
      when :session_options then V.new("0", :session_options)
      when :head? then V.new("cx.rt.head_only", :bool)
      when :post? then V.new("(cx.rt.method == \"POST\")", :bool)
      when :request_method, :method then hold("cx.rt.str(#{n.name == :method ? "cx.rt.method" : "(if cx.rt.head_only { \"HEAD\" } else { cx.rt.method })"})", :str)
      when :host then hold("cx.rt.host()", :str)
      when :referer, :referrer then (@headers ||= {})["referer"] = true; hold("cx.rt.header(\"referer\")", [:opt, :str])
      when :query_string then hold("cx.rt.str(cx.rt.query)", :str)
      when :format then emit("cx.rt.format_read()?"); V.new("0", :request_format)
      when :user_agent then hold("cx.rt.str(cx.rt.agent)", :str)
      when :host_with_port then hold("cx.rt.host_with_port()", :str)
      when :optional_port then hold("cx.rt.optional_port()", [:opt, :int])
      when :protocol then hold("cx.rt.protocol_s()", :str)
      when :ssl? then args.empty? ? V.new("cx.rt.same(#{hold("cx.rt.protocol_s()", :str).code}, #{text("https://")})", :bool) : nil
      # A compiled app stands at the root (an app with a relative_url_root is not compiled, app.rb): SCRIPT_NAME is "".
      when :script_name then from_ruby("")
      when :content_security_policy then request_csp(n)
      end
    end
    def request_format_call(_me, n, _args, _used)
      m = n.name.to_s
      return V.new("cx.rt.wants(#{q(m.chomp("?"))})", :bool) if m.end_with?("?") && Mime::EXTENSION_LOOKUP.key?(m.chomp("?"))
    end
    def headers_call(_me, n, args, _used)
      return nil unless n.name == :[]
      name = expr(args[0]).lit or nope("a computed header name", n)
      nope("the CGI name of a header", n) if name.to_s.match?(/\A[A-Z_]+\z/)
      (@headers ||= {})[name.to_s.downcase] = true
      hold("cx.rt.header(#{q(name.to_s.downcase)})", [:opt, :str])
    end
    # What stands under a name of the session is a text, a number, true or false, or more: known only while the program
    # runs, so it is read as a JSON value is (json.rb): each use says what it needs, and a value that is something
    # else sends the request to Rails. What compiled code puts there is text; anything else is kept as it is.
    def do_session(_n, _a) = V.new("0", :session)
    # reset_session: a new session with nothing in it (Rt.session_reset), where the session is a cookie.
    # form_authenticity_token in an action: the session's token, masked, as the page's csrf-token meta tag holds it.
    def do_form_authenticity_token(n, args)
      nope("form_authenticity_token for one form", n) unless args.empty?
      hold("cx.rt.csrf_token()?", :str)
    end
    def do_reset_session(n, _a)
      nope("reset_session where the session is not kept in a cookie", n) unless @app.cookie_sessions?
      emit "cx.rt.session_reset()?"
      NIL
    end
    def session_call(_me, n, args, _used)
      # A session the app's store keeps; one that is turned off (`session_store :disabled`) is not compiled.
      if n.name == :enabled? && args.empty?
        nope("a session store that is turned off", n) if defined?(ActionDispatch::Session::Disabled) && Rails.application.config.session_store == ActionDispatch::Session::Disabled
        return from_ruby(true)
      end
      # All it holds, as a JSON text in the order Ruby's hash has it (Rt.session_hash).
      return hold("cx.rt.session_hash()?", :json) if %i[to_hash to_h].include?(n.name) && args.empty? && !n.block
      k = q(args[0] ? spelled(expr(args[0])) || nope("the session asked by a name that is worked out", n) : "")
      case n.name
      when :[] then hold("cx.rt.session_json(#{k})", [:opt, :json])
      when :[]=
        v = settle(expr(args[1]))
        # A list of texts, numbers and what the session held before: kept as the JSON that says it.
        if arr?(v.type)
          v = held(v)
          vs = new_list([:opt, :str])
          walk(v) { |x| emit "#{slot(arrays([:opt, :str]), vs)}.push(#{json_piece(x, n)})" } unless v.type[1] == :nil
          emit "cx.rt.session_set_json(#{k}, rt.w_json_list(mut cx.rt, #{slot(arrays([:opt, :str]), vs)}.clone()))?"
          return v
        end
        nope("#{show(v.type)} in the session", n) unless bare(v.type) == :str
        emit(opt?(v.type) ? "if #{v.code} is .Some(x) { cx.rt.session_set(#{k}, x) } else { cx.rt.session_drop(#{k}) }" : "cx.rt.session_set(#{k}, #{v.code})")
        v
      when :delete then v = hold("cx.rt.session_json(#{k})", [:opt, :json]); emit "cx.rt.session_drop(#{k})"; v
      end
    end
    def do_cookies(_n, _a) = V.new("", :cookies)
    # `code` says which jar: s for signed, p for permanent.
    def cookies_call(me, n, args, _used)
      kind = me.code
      # The whole jar as a hash (Rt.cookies_hash): of the plain jar only.
      return hold("cx.rt.cookies_hash()?", :json) if %i[to_h to_hash].include?(n.name) && args.empty? && !n.block && kind.empty?
      case n.name
      when :signed then V.new("#{kind}s", :cookies)
      when :permanent then V.new("#{kind}p", :cookies)
      when :[] then hold(kind.include?("s") ? "cx.rt.cookie_signed(#{expr(args[0]).code})?" : "cx.rt.cookie(#{expr(args[0]).code})", [:opt, :str])
      # An assignment is worth what it was given (`cookies[:a] = { value: ... }` is that hash, which is true), never nil.
      when :[]= then cookie_write(kind, expr(args[0]).code, expr(args[1]), n)
      when :delete
        o = args[1] ? (expr(args[1]).then { |x| x.type == :options ? x.lit : nope("cookies.delete with options that are #{show(x.type)}", n) }) : {}
        nope("cookies.delete with #{(o.keys - %i[same_site httponly secure path]).join(", ")}", n) if (o.keys - %i[same_site httponly secure path]).any? || !plain_path?(o[:path])
        # What it gives back is the cookie that was there, as it came (a signed one unread), or nil.
        was = hold("cx.rt.cookie(#{expr(args[0]).code})", [:opt, :str])
        emit "cx.rt.cookie_delete(#{expr(args[0]).code}, #{cookie_rest(o, n)})"
        emit "cx.rt.cookie_path(#{expr(args[0]).code}, #{q(o[:path].lit)})" unless root_path?(o[:path])
        was
      end
    end
    # The end of a Set-Cookie line, as a text of the program. `secure` and `httponly` may be known only when it runs.
    def cookie_rest(o, n)
      fixed = ->(k) { v = o[k]; v.nil? || v.type == :nil ? nil : v.lit.nil? ? nope("a computed #{k} of a cookie", n) : v.lit }
      flag = ->(k, word) do
        v = o[k]
        next "" if v.nil? || v.type == :nil
        next (v.lit ? word : "") unless v.lit.nil? || maybe(v)
        c = maybe(v) ? "(#{maybe(v)} && #{v.lit.nil? ? truth(settle(v)) : v.lit.to_s})" : truth(settle(v))
        t = tmp
        emit "let #{t} = if #{c} { #{q(word)} } else { \"\" }"
        "${#{t}}"
      end
      nope("a same_site that is there only sometimes", n) if o[:same_site] && maybe(o[:same_site])
      site = o.key?(:same_site) ? fixed.(:same_site) : (s = @app.config.action_dispatch.cookies_same_site_protection; s.is_a?(Proc) ? :lax : s)
      "\"#{flag.(:secure, "; secure")}#{flag.(:httponly, "; httponly")}#{"; samesite=#{site == true ? "strict" : site.to_s.downcase}" if site}\""
    end
    # A cookie's path is / unless it is given another.
    def plain_path?(v) = root_path?(v) || (v.lit.is_a?(String) && v.lit.match?(%r{\A/[\w/.-]*\z}))
    def root_path?(v) = v.nil? || v.type == :nil || v.lit == "/"
    def cookie_write(kind, name, v, n)
      o = v.type == :options ? v.lit : { value: v }
      nope("a cookie with #{(o.keys - %i[value expires httponly same_site secure path]).join(", ")}", n) if (o.keys - %i[value expires httponly same_site secure path]).any? || !plain_path?(o[:path])
      x = need(settle(o[:value]), :value)
      till = o[:expires] && settle(o[:expires])
      at = if till then %i[span dspan].include?(till.type) ? "Option.Some(cx.rt.now + #{till.code})" : till.type == :mspan ? "Option.Some(rt.months_on(cx.rt.now, #{till.code}))" : till.type == :time ? "Option.Some(#{till.code})" : nope("this expires:", n)
           elsif kind.include?("p") then "Option.Some(rt.years_on(cx.rt.now, 20))" else "Option<i64>.None" end
      at = hold(at, [:opt, :time]).code
      if kind.include?("s")
        json = case x.type when :str then "cx.rt.json_of(#{x.code})" when :int, :bool then x.lit.nil? ? "\"${#{x.code}}\"" : q(x.lit.to_s) else nope("#{show(x.type)} in a signed cookie", n) end
        x = hold("cx.rt.cookie_seal(#{name}, #{json}, #{at})", :str)
      else x = settle(%i[str safe].include?(x.type) ? x : V.new(nil, :str, nil, [x])) end
      emit "cx.rt.cookie_set(#{name}, #{x.code}, #{at}, #{cookie_rest(o, n)})"
      emit "cx.rt.cookie_path(#{name}, #{q(o[:path].lit)})" unless root_path?(o[:path])
      v
    end

    # ---------- the page ----------

    def on___t(n) = page(n.arguments.arguments[0].unescaped)
    def do___t(n, args) = (page(args[0].unescaped); NIL)
    def do___r(n, args) = do___e(n, args, raw: true)
    def do___e(n, args, raw: false)
      x = args[0]
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body&.body&.size == 1
      return NIL if x.nil? || (x.is_a?(Prism::ParenthesesNode) && x.body.nil?)
      write_node(x, n.block, raw)
      NIL
    end
    def write_node(x, block = nil, raw = false)
      if (x.is_a?(Prism::IfNode) || x.is_a?(Prism::UnlessNode))
        pick = ->(node) { node.nil? ? nil : node.is_a?(Prism::StatementsNode) && node.body.size == 1 ? node.body[0] : node.is_a?(Prism::ElseNode) ? pick.(node.statements) : node }
        no = x.is_a?(Prism::IfNode) ? pick.(x.subsequent) : pick.(x.else_clause)
        c = truth(expr(x.predicate))
        c = "!(#{c})" if x.is_a?(Prism::UnlessNode)
        @fn.depth += 1
        a, p = lines { or_rails(x.statements) { write_node(pick.(x.statements), nil, raw) if x.statements; NIL } }
        b, r = lines { or_rails(no) { write_node(no, nil, raw) if no; NIL } }
        raise p.lit if p.lit.is_a?(StandardError) && r.lit.is_a?(StandardError)
        @fn.depth -= 1
        emit "if #{c} {"
        @fn.lines.concat(a)
        if b.any? then emit "} else {"; @fn.lines.concat(b) end
        return emit("}")
      end
      if x.is_a?(Prism::CallNode) && !(x.receiver.nil? && @fn.vars.key?(x.name))
        if x.receiver.is_a?(Prism::CallNode) && x.receiver.name == :tag && x.receiver.receiver.nil? && x.receiver.arguments.nil?
          drawn, @ends = drawn_as(x.name)
          return element(drawn, x.arguments&.arguments || [], block || x.block)
        end
        if x.receiver.nil? && x.name == :tag && x.arguments.nil? then return end
        w = :"write_tag_#{x.name}"
        return send(w, x, x.arguments&.arguments || [], block || x.block) if x.receiver.nil? && respond_to?(w, true)
        # (in a partial the form it was given reads as a call of that name: it is the local all the same)
        named = x.receiver.is_a?(Prism::LocalVariableReadNode) || (x.receiver.is_a?(Prism::CallNode) && x.receiver.variable_call?)
        if named && @fn.vars[x.receiver.name]&.type.then { _1.is_a?(Array) && _1[0] == :form }
          return form_field(@fn.vars[x.receiver.name], x, x.arguments&.arguments || [], block || x.block)
        end
      end
      v = expr(x)
      if v.type == [:arr, :safe] || (v.type.is_a?(Array) && v.type[0] == :arr) then nope("a list on a page", x) end
      write(raw ? as_html(v, x) : v)
    end
    # What is written as it stands, whatever is in it: also a text that may be nil, or a word.
    def as_html(v, at = nil)
      return fan(v) { |x| as_html(x, at) } if any?(v.type) && !v.parts
      t = bare(v.type)
      return V.new(v.code, opt?(v.type) ? [:opt, :safe] : :safe, v.lit.is_a?(Symbol) ? v.lit.to_s : v.lit, v.parts) if %i[str sym].include?(t)
      nope("#{show(v.type)} written without escaping", at) unless %i[safe int bool float time date nil never span].include?(t) || (t.is_a?(Array) && t[0] == :enum)
      v
    end
    def write(v)
      v = to_text(v)
      return page(ERB::Util.html_escape(v.lit).to_s) if v.lit.is_a?(String) && v.type == :str
      return page(v.lit) if v.lit.is_a?(String) && v.type == :safe
      return v.parts.each { |p| p.is_a?(String) ? page(v.type == :safe ? p : ERB::Util.html_escape(p).to_s) : write(v.type == :safe ? as_html(p) : p) } if v.parts
      case v.type
      when :str, :sym then emit "cx.rt.esc(#{v.code})"
      when :safe then emit "cx.rt.raw(#{v.code})"
      when :int then emit "cx.rt.int(#{v.code})"
      when :bool then emit "cx.rt.bool(#{v.code})"
      when :time then emit "cx.rt.time(#{v.code})"
      when :date then write(date_call(v, Prism.parse("x.to_s").value.statements.body[0], [], true))
      when :float then emit "float_text(mut cx, #{v.code})"
      when :nil, :never then nil
      else opt?(v.type) ? some(v) { write(_1) } : nope("#{show(v.type)} on a page") end
    end
    # Something that writes, wanted as a value.
    def capture
      at = tmp
      emit "let #{at} = cx.rt.out.len()"
      yield
      hold("cx.rt.cut(#{at})", :safe)
    end
    def on_yield_node(n) = (write_tag_yield(n); NIL)

    def attrs(opts)
      # One that is there on a condition only is written on that condition only.
      when_there = lambda do |v, &write|
        on = v.is_a?(V) && maybe(v) or next write.call
        emit "if #{on} {"
        write.call
        emit "}"
      end
      opts.each do |k, v|
        when_there.call(v) do
          if v.is_a?(V) && v.type == :options
            nope("#{k}: {...} on a tag") unless %i[data aria].include?(k)
            v.lit.each { |a, b| when_there.call(b) { attr("#{k}-#{a.to_s.tr("_", "-")}", b, data: true) } }
          else attr(k.to_s, v) end
        end
      end
    end
    def attr(name, v, data: false)
      return page(" #{name}=\"#{ERB::Util.html_escape(v)}\"") if v.is_a?(String)
      return if v.type == :nil
      return page(" #{name}=\"#{ERB::Util.html_escape(v.lit.to_s)}\"") if v.type == :sym && v.lit
      # Those Rails writes by their name alone (allowfullscreen="allowfullscreen"), as the app's own Rails lists them.
      if attribute_flags.include?(name)
        return v.lit ? page(" #{name}=\"#{name}\"") : nil unless v.lit.nil?
        emit "if #{truth(v)} {"
        page " #{name}=\"#{name}\""
        return emit "}"
      end
      return some(v) { attr(name, _1, data:) } if opt?(v.type)
      # Of several kinds: nothing is written where it is nil.
      if any?(v.type)
        fan(v, effect: true) { |x| attr(name, x, data:); NIL }
        return
      end
      # What is HTML already stays as it is, but for its quotes.
      if v.type == :safe
        return page(" #{name}=\"#{v.lit.gsub('"', "&quot;")}\"") if v.lit.is_a?(String)
        v = settle(v)
        page " #{name}=\""
        emit "cx.rt.quoted(#{v.code})"
        return page("\"")
      end
      page " #{name}=\""
      write(v)
      page "\""
    end

    def options_of(args) = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}

    def write_tag_yield(_n, args = nil, _b = nil)
      name = (args || _n.arguments&.arguments || [])[0]
      return emit("cx.rt.out.push_bytes(cx.inner)") unless name
      t = hold("cx.rt.slot(#{expr(name).code})", [:opt, :safe])
      write(t)
    end
    def do_content_for(n, args)
      name = expr(args[0]).code
      return hold("cx.rt.slot(#{name})", [:opt, :safe]) if args.size == 1 && !n.block
      # flush: true puts the content in the place of what was there, as it is: Rails does not escape it then.
      if (h = args.last).is_a?(Prism::KeywordHashNode)
        o = expr(h)
        nope("content_for with options", n) unless o.type == :options && o.lit.is_a?(Hash) && o.lit.keys == [:flush] && [true, false].include?(o.lit[:flush].lit)
        args = args[0..-2]
        nope("content_for with options and nothing to put there", n) unless args.size == 2 || (args.size == 1 && n.block)
        if o.lit[:flush].lit
          v = n.block ? capture { block_content(n.block) } : settle(expr(args[1]))
          nope("content_for with #{show(v.type)}, flush: true", n) unless %i[str safe].include?(v.type)
          emit "cx.rt.slot_put(#{name}, #{v.code})"
          return NIL
        end
      end
      nope("content_for with options", n) if args.any?(Prism::KeywordHashNode) || args.size > 2
      v = n.block ? capture { block_content(n.block) } : (x = expr(args[1]); x.type == :safe ? x : capture { write(x) })
      emit "cx.rt.slot_add(#{name}, #{v.code})"
      NIL
    end
    # provide(name, content) or provide(name) { ... }: added to what the page holds under the name, as content_for adds
    # it (Turbo's turbo_exempts_page_from_preview); it gives nil. A page that streams would send it at once: Rails'.
    def do_provide(n, args)
      nope("provide with nothing to add", n) unless (args.size == 2 || (args.size == 1 && n.block)) && !args.any?(Prism::KeywordHashNode)
      do_content_for(n, args)
    end
    def do_notice(_n, _a) = hold("cx.rt.flash_get(\"notice\")", [:opt, :str])
    def do_alert(_n, _a) = hold("cx.rt.flash_get(\"alert\")", [:opt, :str])
    def do_pluralize(n, args)
      c, w = settle(expr(args[0])), expr(args[1]).lit
      nope("pluralize of a word that is worked out", n) unless w.is_a?(String)
      many = args[2] && !args[2].is_a?(Prism::KeywordHashNode) ? (expr(args[2]).lit || nope("pluralize with a plural that is worked out", n)) : w.pluralize
      # A count that is a whole number, or nothing (Rails then writes 0 and the plural): any other kind is not written here.
      one = lambda do |x|
        next from_ruby("0 #{many}") if x.type == :nil
        nope("pluralize of #{show(x.type)}", n) unless x.type == :int
        x = held(x)
        settle(V.new(nil, :str, nil, [x, " ", hold("(if #{x.code} == 1 { #{text(w)} } else { #{text(many)} })", :str)]))
      end
      return settle(fan(held(c), &one)) if any?(c.type)
      return one.(c) unless opt?(c.type)
      c = need(c, :pluralize)
      word = hold("(if #{c.code} == 1 { #{text(w)} } else { #{text(many)} })", :str)
      V.new(nil, :str, nil, [c, " ", word])
    end
    def do_dom_id(_n, args) = dom_id_of(expr(args[0]), args[1] && expr(args[1]))
    # article_3, edit_article_3, new_article
    def dom_id_of(r, prefix)
      r = need(r, :to_key)
      nope("dom_id of #{show(r.type)}") unless r.type.is_a?(Array) && r.type[0] == :obj
      pre = prefix ? prefix.lit&.to_s || known_text(prefix) : nil
      made = prefix && pre.nil? ? held(need(settle(prefix), :to_s)) : nil # known when the page runs
      n = @app.model(r.type[1]).model_name.param_key
      id = V.new("#{rec(r)}.c_id", [:opt, :int])
      saved = "#{id.code}.is_some()"
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      a, = lines { emit "#{out} = #{settle(V.new(nil, :str, nil, made ? [made, "_#{n}_", id] : ["#{pre}#{"_" if pre}#{n}_", id])).code}" }
      b, = lines { emit "#{out} = #{made ? settle(V.new(nil, :str, nil, [made, "_#{n}"])).code : text("#{pre || "new"}_#{n}")}" }
      emit "if #{saved} {"
      @fn.lines.concat(a)
      emit "} else {"
      @fn.lines.concat(b)
      emit "}"
      V.new(out, :str)
    end
    def do_class_names(_n, args)
      vals, named = arguments(args)
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      word = ->(v) { emit "if cx.rt.begin() > #{at} { cx.rt.text.push_str(\" \") }"; add_text(v) }
      vals.each { |v| opt?(v.type) ? some(v) { word.(_1) } : word.(v) }
      named.each { |k, v| c = truth(v); next if c == "false"; emit "if #{c} {"; word.(from_ruby(k.to_s)); emit "}" }
      # Each word once, however it came.
      hold("cx.rt.tokens(cx.rt.done(#{at}))?", :str)
    end
    alias do_token_list do_class_names
    def do_safe_join(_n, args)
      list = settle(expr(args[0]))
      sep = args[1] ? expr(args[1]) : from_ruby("")
      nope("safe_join of #{show(list.type)}") unless list.type.is_a?(Array) && list.type[0] == :arr
      capture do
        i = tmp
        emit "for #{i} in 0..#{slot(arrays(list.type[1]), list)}.len() {"
        emit "if #{i} > 0 {"
        write(sep)
        emit "}"
        emit "let x#{i} = #{slot(arrays(list.type[1]), list)}[#{i}]"
        write(V.new("x#{i}", list.type[1]))
        emit "}"
      end
    end
    def write_tag_simple_format(_n, args, _b)
      # Said as it is anyway: no attributes, and a <p> around each piece.
      plain = args.drop(1).all? { |a| (h = expr(a)).type == :options && h.lit.is_a?(Hash) && (h.lit.empty? || (h.lit.keys == [:wrapper_tag] && h.lit[:wrapper_tag].lit.to_s == "p" && a.is_a?(Prism::KeywordHashNode))) }
      nope("simple_format with options") unless plain
      v = settle(expr(args[0]))
      v = opt?(v.type) ? hold("(#{v.code} ?? #{zero(:str)})", :str) : v
      emit "cx.rt.simple_format(#{v.code})?"
    end
    # tag.div("text", class: "x")
    def do_tag(_n, args) = args.empty? ? V.new("0", :tag) : nope("tag(...) with a name")
    # What this Rails makes of `tag.path` with nothing in it: how the element is written, and how it ends (tag.br is
    # <br>, tag.path <path />, tag.div <div></div>, tag.animate_motion <animateMotion />).
    def drawn_as(name)
      return ["attributes", nil] if name == :attributes # no element: answers.rb
      (@drawn_as ||= {})[name] ||= begin
        s = ActionController::Base.helpers.tag.public_send(name).to_s
        m = s.match(%r{\A<([\w-]+)( />|>|></\1>)\z}) or nope("tag.#{name}")
        [m[1], { " />" => :closed, ">" => :void }[m[2]] || :pair]
      end
    end
    def tag_call(_me, n, args, _used)
      name, @ends = drawn_as(n.name)
      capture { element(name, args, n.block) }
    end
    # How the element ends that is being written; content_tag always writes both of its ends.
    def ends(how, inner, block)
      given = block || (inner && !inner.is_a?(Prism::NilNode))
      how ||= :pair
      nope("a void element with something in it") if how == :void && given
      how == :closed && given ? :pair : how
    end
    def element(name, args, block)
      how, @ends = @ends, nil
      o = options_of(args)
      inner = args[0].is_a?(Prism::KeywordHashNode) ? nil : args[0]
      how = ends(how, inner, block)
      page "<#{name}"
      attrs(o)
      return page(how == :void ? ">" : " />") unless how == :pair
      page ">"
      if inner then write_node(inner) elsif block then block_content(block) end
      page "</#{name}>"
    end
    def write_tag_turbo_frame_tag(n, args, block)
      o = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      ids = args.reject { _1.equal?(o) }.map { expr(_1) }
      opts = o ? expr(o).lit.dup : {}
      src, target = opts.delete(:src), opts.delete(:target)
      id = if ids[0].type.is_a?(Array) || ids[0].type == :nil then dom_id_of(ids[0], ids[1])
           else V.new(nil, :str, nil, squeeze(ids.flat_map { |v| ["_", v.lit ? v.lit.to_s : need(settle(v), :to_param)] }.drop(1))) end
      page "<turbo-frame"
      attrs(opts)
      attr("id", id)
      # An address that is not there on some path (`src: (path if x)`) is not written then; neither is an empty one.
      if src && src.type != :nil
        if opt?(src.type) then some(held(settle(src))) { |x| attr("src", settle(address(x))) }
        else attr("src", settle(address(src))) end
      end
      attr("target", target) if target
      page ">"
      block_content(block) if block
      page "</turbo-frame>"
    end
    def write_tag_content_tag(n, args, block) = element((expr(args[0]).lit || nope("content_tag with a name that is worked out", n)).to_s, args[1..], block)
    def do_truncate(n, args)
      o = options_of(args)
      s = need(expr(args[0]), :truncate)
      hold("cx.rt.truncate(#{settle(s).code}, #{o[:length]&.code || 30})", :str)
    end
    def do_raw(_n, args) = expr(args[0]).then { V.new(_1.code, :safe, _1.lit, _1.parts) }
    # h(x), html_escape(x): a text marked safe as it is; anything else as its to_s with what HTML reads escaped; nil "".
    def do_h(n, args) = escaped_value(n, args)
    def do_html_escape(n, args) = escaped_value(n, args)
    def escaped_value(n, args)
      nope("#{n.name} of #{args.size} things", n) unless args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode)
      v = settle(expr(args[0]))
      settle(fan(held(v)) do |x|
        next V.new(text(""), :safe) if x.type == :nil
        next x if x.type == :safe
        t = settle(V.new(nil, :str, nil, [x]))
        nope("#{n.name} of #{show(x.type)}", n) unless t.type == :str
        hold("cx.rt.escaped(#{t.code})", :safe)
      end)
    end

    def write_tag_link_to(n, args, block)
      o = options_of(args)
      label = block ? nil : args[0]
      to = address(expr(args[block ? 0 : 1]))
      page "<a"
      attrs(o)
      attr("href", to.type == :str || to.type == :safe ? to : settle(to))
      page ">"
      block ? block_content(block) : write_node(label)
      page "</a>"
    end
    def write_tag_button_to(n, args, block)
      o = options_of(args)
      method = o.delete(:method)
      nope("button_to with a method that is worked out", n) if method && method.lit.nil? && method.type != :nil
      method = (method&.lit || :post).to_s
      to = settle(address(expr(args[block ? 0 : 1])))
      form = o.delete(:form)
      css = o.delete(:form_class)
      open = ->(f) { page "<form"; attrs({ **f, class: f[:class] || css || "button_to" }) }
      if form && !form.lit.is_a?(Hash) && form.type != :nil
        # A form: that is only known when the page runs is never taken for none. One that is a hash the source spells
        # out, there or not by a test (`look = { data: ... } if ok`, then `form: look`), is written in the arm where
        # it is there; any other is Rails' page.
        said = opt?(form.type) && once_said(n, :form)
        nope("button_to with form: that is worked out (#{show(form.type)})", n) unless said
        there = held(settle(form))
        emit "if #{there.code}.is_some() {"
        open.(said)
        emit "} else {"
        open.({})
        emit "}"
      else
        open.(form&.lit || {})
      end
      button = lambda do
        page "<button"
        attrs(o)
        page " type=\"submit\">"
        block ? block_content(block) : write_node(args[0])
        page "</button>"
      end
      if form_tag_button?
        # Rails 8.2: the form is form_tag's, its method last and its hidden fields before the button.
        nope("button_to remote:", n) if o.key?(:remote)
        facts.same(["exfiltration"], "whether forms are written after markup that closes what is open")
        nope("forms written after markup that closes what is open", n) if Facts::Asks.exfiltration(nil)
        method = method.downcase
        page " action=\""
        write(to)
        page "\" accept-charset=\"UTF-8\" method=\"#{method == "get" ? "get" : "post"}\">"
        unless method == "get"
          page "<input type=\"hidden\" name=\"_method\" value=\"#{ERB::Util.html_escape(method)}\"#{hidden_end}" unless ["post", ""].include?(method)
          token(to, method)
        end
        button.()
        button_extras
        return page("</form>")
      end
      page " method=\"#{method == "get" ? "get" : "post"}\" action=\""
      write(to)
      page "\">"
      page "<input type=\"hidden\" name=\"_method\" value=\"#{method}\"#{hidden_end}" unless %w[get post].include?(method)
      button.()
      token(to, method) unless method == "get"
      button_extras
      page "</form>"
    end
    # Whether button_to is Rails 8.2's, which writes its form with form_tag (navigation_helper.rb), or the one before.
    def form_tag_button? = ActionView::Base.instance_method(:button_to).source_location&.first.to_s.end_with?("/navigation_helper.rb")
    def button_extras = nil
    # The hash a local holds when it holds one: for `key: name` among a call's options, where `name` is written once
    # in its method, as `name = { ...spelled out... } if test`. nil when it is anything else.
    def once_said(n, key)
      d = @fn.def_node or return nil
      pair = n.arguments&.arguments&.last.then { |h| h.is_a?(Prism::KeywordHashNode) ? h.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == key.to_s } : nil }
      name = pair && pair.value.is_a?(Prism::LocalVariableReadNode) ? pair.value.name : (return nil)
      writes = []
      look = lambda do |x, under|
        writes << [x, under] if x.class.name.match?(/LocalVariable(\w*Write|Target)Node\z/) && x.name == name
        x.compact_child_nodes.each { look[_1, x.is_a?(Prism::IfNode) || x.is_a?(Prism::UnlessNode) ? x : under] }
      end
      look[d, nil]
      return nil unless writes.size == 1 && writes[0][0].is_a?(Prism::LocalVariableWriteNode) && writes[0][0].value.is_a?(Prism::HashNode)
      code, v = lines { expr(writes[0][0].value) }
      code.empty? && v.type == :options && v.lit.is_a?(Hash) && v.lit.values.none? { maybe(_1) } ? v.lit : nil
    end
    # A field's own name and id, after what the page gave: a name or an id the page gives stands where it was given.
    def own_name_id(o, nm, id) = "#{" name=\"#{nm}\"" unless o.key?(:name)}#{" id=\"#{id}\"" unless o.key?(:id)}"
    # How a hidden field Rails writes for a form ends: with autocomplete="off" where the app has Rails say so.
    def hidden_end
      facts.same(["hidden"], "whether hidden fields say autocomplete")
      ActionView::Base.remove_hidden_field_autocomplete ? " />" : " autocomplete=\"off\" />"
    end
    def token(to, method)
      page "<input type=\"hidden\" name=\"authenticity_token\" value=\""
      emit "cx.rt.csrf_form(#{to.code}, #{method.is_a?(String) ? q(method) : method.code})?"
      page "\"#{hidden_end}"
    end
    def write_tag_csrf_meta_tags(*) = (page("<meta name=\"csrf-param\" content=\"authenticity_token\" />\n<meta name=\"csrf-token\" content=\""); emit("cx.rt.csrf_page()?"); page("\" />"))
    def write_tag_csp_meta_tag(*) = (nope("a content security policy") if @app.config.content_security_policy)
    def asset(name, ext)
      name += ext unless File.extname(name) == ext || ext.empty?
      ActionController::Base.helpers.asset_path(name)
    end
    def write_tag_stylesheet_link_tag(_n, args, _b)
      o = options_of(args)
      names = args.reject { _1.is_a?(Prism::KeywordHashNode) }.flat_map { |a|
        x = expr(a).lit
        x == :app || x == :all ? ActionController::Base.helpers.then { |h| x == :app ? h.app_stylesheets_paths : h.all_stylesheets_paths }.map(&:to_s) : [x.to_s]
      }
      emit "cx.rt.links_begin()"
      names.each_with_index do |s, i|
        page "\n" if i.positive?
        href = asset(s, ".css")
        emit "cx.rt.link(#{q("<#{href}>; rel=preload; as=style; nopush")})"
        page "<link rel=\"stylesheet\" href=\"#{href}\""
        attrs(o)
        page " />"
      end
    end
    # image_path("court/lines-#{camera}.svg"): the app's files whose names fit are known, so the page picks among them.
    def do_image_path(n, args)
      nope("image_path with options", n) if args.size > 1
      v = expr(args[0])
      return from_ruby(ActionController::Base.helpers.image_path(v.lit)) if v.lit.is_a?(String)
      nope("image_path of a name that is worked out", n) unless v.parts && v.parts.any?(String) && defined?(Propshaft)
      ps = v.parts.map { |p| p.is_a?(String) ? p : settle(to_text(p)) }
      re = /\A#{ps.map { _1.is_a?(String) ? Regexp.escape(_1) : "(.+)" }.join}\z/
      fit = Rails.application.assets.load_path.assets.map { _1.logical_path.to_s }.select { re.match?(_1) }
      nope("image_path that fits #{fit.size} files", n) unless fit.size.between?(1, 100)
      name = settle(V.new(nil, :str, nil, ps))
      r = tmp
      emit "let #{r}: rt.S = rt.S { v: 0 }"
      fit.each_with_index { |f, i| emit "#{"} else " if i.positive?}if cx.rt.reads(#{name.code}, #{q(f)}) { #{r} = #{text(ActionController::Base.helpers.image_path(f))}" }
      emit "} else { fail cx.rt.elsewhere(\"an image there is not\") }"
      V.new(r, :str)
    end
    # A picture whose address is known only when the page is asked for: a whole address stands as it is; the name of one
    # of the app's own files is looked up for its address.
    def image_from(v, o)
      v = need(v, :to_str)
      v = fan(v) { |x| %i[str safe].include?(x.type) ? V.new(x.code, :str) : json?(x.type) ? hold("cx.rt.json_str(#{x.code})?", :str) : nope("image_tag of #{show(x.type)}") } if any?(v.type)
      v = hold("cx.rt.json_str(#{v.code})?", :str) if json?(v.type)
      nope("image_tag of #{show(v.type)}") unless %i[str safe].include?(v.type)
      # One of the app's own files is written with its digest (pages.rb picture_address: the files are all known);
      # a name that is none of them is Rails' to refuse.
      v = picture_address(hold(v.code, v.type))
      page "<img"
      attrs(o)
      attr("src", v)
      img_end
    end
    # What image_tag's size gave (width and height, after the address), and the tag's end.
    def img_end
      page " width=\"#{@img_dims[0]}\" height=\"#{@img_dims[1]}\"" if @img_dims&.any?
      page " />"
    end
    def write_tag_image_tag(n, args, _b)
      o = options_of(args)
      # What the app says of every image (image_loading, image_decoding) is added by Rails; not here.
      h = ActionView::Helpers::AssetTagHelper
      nope("image_tag where the app gives every image a loading or decoding") if (h.respond_to?(:image_loading) && h.image_loading) || (h.respond_to?(:image_decoding) && h.image_decoding)
      s = expr(args[0])
      # size: "30x45" or 300 is width and height, after the address; anything else is neither.
      dims = nil
      if o.key?(:size)
        sz = o[:size].lit
        nope("image_tag with a size worked out, or beside a width or height", n) unless (sz.is_a?(String) || sz.is_a?(Integer)) && !o.key?(:width) && !o.key?(:height)
        t = sz.to_s
        dims = t.match?(/\A(\d+|\d+\.\d+)x(\d+|\d+\.\d+)\z/) ? t.split("x") : t.match?(/\A(\d+|\d+\.\d+)\z/) ? [t, t] : []
        o = o.except(:size)
      end
      if !s.lit.is_a?(String)
        was, @img_dims = @img_dims, dims
        begin
          return image_from(settle(s), o)
        ensure
          @img_dims = was
        end
      end
      s = s.lit
      page "<img"
      attrs(o)
      page " src=\"#{s.match?(%r{\A(/|https?:)}) ? s : asset(s, "")}\""
      was, @img_dims = @img_dims, dims
      img_end
      @img_dims = was
    end

    # ---------- partials ----------

    def write_tag_render(n, args, block)
      o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
      first = args[0].is_a?(Prism::KeywordHashNode) ? nil : expr(args[0])
      # render "shared/notice" do ... end: the partial yields to the block, as a layout does. A block given to any
      # other render is not passed by: that is Rails'.
      if block
        nope("render with a block", n) unless respond_to?(:partial_here, true)
        return partial_here(first.lit, o, blk_of(block)) if first && first.lit.is_a?(String) && args.size <= 2
        named = first.nil? && args.size == 1 && o[:partial]&.lit.is_a?(String) && (o.keys - %i[partial locals]).empty?
        return partial_here(o[:partial].lit, o[:locals] ? spelt_locals(o[:locals], n) : {}, blk_of(block)) if named
        nope("render with a block", n)
      end
      if first && first.lit.is_a?(String) then partial(first.lit, o)
      elsif first
        v = need(first, :to_partial_path)
        v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{v.code})?", [:arr, [:obj, v.type[1]]]) if v.type[0] == :rel
        if v.type[0] == :arr then each(arrays(v.type[1]), v, v.type[1], nil_block) { |_| } if false; many(v) else one_record(v) end
      elsif o[:partial]
        name = o[:partial].lit or nope("render partial: with a name that is worked out", n)
        if (c = o[:collection])
          many(c, name, said_or_none(o[:as], "as:", n))
        else partial(name, o[:locals] ? spelt_locals(o[:locals], n) : o.except(:partial)) end
      else nope("this render", n) end
    end
    def one_record(v) = partial("#{@app.model(v.type[1]).model_name.collection}/#{key_of(v.type[1])}", { key_of(v.type[1]).to_sym => v })
    def many(v, name = nil, as = nil)
      v = need(v, :each)
      v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{v.code})?", [:arr, [:obj, v.type[1]]]) if v.type[0] == :rel
      t = v.type[1]
      v = hold(v.code, v.type) unless v.code.match?(/\A\w+\z/)
      i, x = tmp, tmp
      code, = lines { r = V.new(x, t); name ? partial(name, { (as || name[/\w+\z/]).to_sym => r }) : one_record(r) }
      emit "for #{i} in 0..#{slot(arrays(t), v)}.len() {"
      emit "let #{x} = #{slot(arrays(t), v)}[#{i}]"
      @fn.lines.concat(code)
      emit "}"
    end
    def partial(name, locals)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      # In one order, whatever order they are written in: two calls with the same names have one function.
      vals = locals.transform_values { settle(_1) }.sort_by { _1[0].to_s }.to_h
      f = template("#{dir}/_#{base}", @fn.format || "html", vals)
      emit "#{f}(#{["mut cx", *vals.values.map(&:code)].join(", ")})?"
    end

    # A bare name is looked for beside the controller's own templates, as Rails does.
    def view_dir(name)
      note(:dir, name)
      dirs = Object.const_get(@fn.raw_cls).ancestors.grep(Class).filter_map { _1.controller_path if _1.respond_to?(:controller_path) && _1.controller_path }
      dirs.find { @app.view_names("#{_1}/_#{name}").any? } || nope("no partial _#{name}")
    end

    # ---------- forms ----------

    def write_tag_form_with(n, args, block)
      o = expr(args[0]).lit
      m = o.delete(:model)
      url = o.delete(:url)
      scope_name = said_or_none(o.delete(:scope), "scope:", n)&.to_s
      method = said_or_none(o.delete(:method), "method:", n)&.to_s
      cls = nil
      if m
        if m.type.is_a?(Array) && m.type[0] == :arr && m.parts
          *above, m = m.parts[1]
          above = above.map { need(_1, :to_model) }
        end
        obj = need(m, :to_model)
        cls = obj.type[1]
        scope_name ||= @app.model(cls).model_name.param_key
        saved = "#{rec(obj)}.saved"
        unless url
          pre = (above || []).map { key_of(_1.type[1]) }
          many = route_named([*pre, @app.model(cls).model_name.route_key].join("_")) or nope("no route for new #{cls} records", n)
          one = route_named([*pre, key_of(cls)].join("_"))
          to = tmp
          emit "let #{to}: rt.S = #{zero(:str)}"
          a, = lines { emit(one ? "#{to} = #{settle(link_for(one, [*above, obj], {})).code}" : "fail cx.rt.raise(.Error, #{q("no route for a saved #{cls}")})") }
          b, = lines { emit "#{to} = #{settle(link_for(many, [*above], {})).code}" }
          emit "if #{saved} {"
          @fn.lines.concat(a)
          emit "} else {"
          @fn.lines.concat(b)
          emit "}"
          url = V.new(to, :str)
        end
      end
      url = settle(address(url || nope("form_with without model: or url:", n)))
      # What Rails puts on the form: these few options and what is under html:, in that order; any other is not written.
      html = o[:html]
      nope("form_with with html: that is worked out", n) if html && !(html.type == :options && html.lit.is_a?(Hash))
      html = html ? html.lit.transform_keys(&:to_sym) : {}
      # local: false (or nil) is a form the page's script sends: data-remote="true", after what Rails always writes.
      # Without local: the app's setting says which; that, and the ids and no utf8 field written here, are the
      # settings as they are at the build (names.rb).
      remote = form_remote?(o, html, n)
      odd = (o.keys & %i[namespace builder skip_default_ids enforce_utf8 skip_enforcing_utf8 fields_model allow_method_names_outside_object]) + (html.keys & %i[method action remote authenticity_token enforce_utf8 multipart enctype])
      nope("form_with with #{odd.join(", ")}", n) if odd.any?
      unless (tok = o[:authenticity_token]).nil? || tok.lit == false || tok.lit == true || tok.type == :nil then nope("form_with with an authenticity_token of its own", n) end
      sends = o[:multipart]&.then { |x| [true, false].include?(x.lit) || x.type == :nil ? x.lit : nope("form_with with multipart: worked out", n) } || o[:enctype]
      o = o.slice(:id, :class, :data).merge(html)
      o[:enctype] = from_ruby("multipart/form-data") if sends
      page "<form"
      attrs(o)
      page " action=\""
      write(url)
      page "\" accept-charset=\"UTF-8\"#{" data-remote=\"true\"" if remote} method=\"#{method == "get" ? "get" : "post"}\">"
      if method.nil? && m
        emit "if #{saved} {"
        page "<input type=\"hidden\" name=\"_method\" value=\"patch\"#{hidden_end}"
        emit "}"
        token(url, V.new("(if #{saved} { \"patch\" } else { \"post\" })", :raw)) unless tok&.lit == false
      elsif method != "get"
        page "<input type=\"hidden\" name=\"_method\" value=\"#{method}\"#{hidden_end}" unless [nil, "post"].include?(method)
        token(url, method || "post") unless tok&.lit == false
      end
      f = V.new(obj&.code, [:form, cls, scope_name, obj&.type])
      block_content(block, [f])
      page "</form>"
    end

    def form_remote?(o, _html, n)
      nope("form_with with local", n) if o.key?(:local)
      false
    end

    def human_attr(cls, a) = cls ? @app.model(cls).human_attribute_name(a) : a.humanize
    INPUTS = { text_field: "text", email_field: "email", password_field: "password", number_field: "number", hidden_field: "hidden", url_field: "url", telephone_field: "tel", phone_field: "tel", search_field: "search", color_field: "color" }
    def form_field(form, n, args, block)
      _, cls, sc, = form.type
      obj = cls && V.new(form.code, [:obj, cls])
      name = n.name
      return submit(form, args, sc, obj) if name == :submit
      # A field's name that is worked out is no name the compiler can write: Rails writes that page.
      attr_name = args[0].nil? || args[0].is_a?(Prism::KeywordHashNode) ? expr(args[0]).lit.to_s : (spelled(expr(args[0])) or nope("form.#{n.name} of a name that is worked out", n))
      o = options_of(args)
      nm = sc ? "#{sc}[#{attr_name}]" : attr_name
      id = sc ? "#{sc}_#{attr_name}" : attr_name
      col = cls && cols(cls).find { _1.name == attr_name }
      val = obj && col && V.new("#{rec(obj)}.c_#{attr_name}", [:opt, col.type])
      wrap(obj, attr_name, skip: name == :hidden_field) do
        case
        when name == :label
          page "<label"
          attrs(o)
          page " for=\"#{id}\">"
          if block then block_content(block) elsif args[1] && !args[1].is_a?(Prism::KeywordHashNode) then write_node(args[1]) else page(ERB::Util.html_escape(human_attr(cls, attr_name))) end
          page "</label>"
        when INPUTS.key?(name)
          given = o[:value]
          page "<input"
          o[:size] ||= o[:maxlength] if o[:maxlength] && !o.key?(:size)
          attrs(o)
          # (form.hidden_field: Rails says autocomplete="off" after what the page gave, where the app has it say so)
          page " autocomplete=\"off\"" if name == :hidden_field && hidden_end.include?("autocomplete") && !o.key?(:autocomplete)
          page " type=\"#{INPUTS[name]}\""
          v = name == :password_field ? nil : val
          as_typed(obj, attr_name, v) { attr("value", _1) } if v && !given
          page "#{own_name_id(o, nm, id)} />"
          page "" if name == :hidden_field
        when %i[textarea text_area].include?(name)
          page "<textarea"
          attrs(o)
          page "#{own_name_id(o, nm, id)}>\n"
          as_typed(obj, attr_name, val) { write(_1) } if val
          page "</textarea>"
        when %i[checkbox check_box].include?(name)
          page "<input name=\"#{nm}\" type=\"hidden\" value=\"0\"#{hidden_end}<input"
          attrs(o)
          page " type=\"checkbox\" value=\"1\""
          if val
            emit "if #{truth(col.type == :int ? V.new("(#{val.code} ?? 0) != 0", :bool) : val)} {"
            page " checked=\"checked\""
            emit "}"
          end
          page "#{own_name_id(o, nm, id)} />"
        else nope("form.#{name}", n) end
      end
    end
    # A form that comes back shows what was typed, not what it was understood as.
    def as_typed(obj, name, v)
      return yield(v) unless @types[[:put, obj.type[1], name]]
      some(hold("cx.rt.typed_in(#{owner(obj)}, #{text(name)})", [:opt, :str]), -> { yield v }) { yield _1 }
    end
    # A field whose value was refused stands in a div of its own.
    def wrap(obj, attr_name, skip: false)
      return yield if skip || obj.nil?
      bad = hold("cx.rt.failed_on(#{owner(obj)}, #{text(attr_name)})", :bool).code
      emit "if #{bad} {"
      page "<div class=\"field_with_errors\">"
      emit "}"
      yield
      emit "if #{bad} {"
      page "</div>"
      emit "}"
    end
    def submit(_form, args, _sc, obj)
      o = options_of(args)
      label = args[0] && !args[0].is_a?(Prism::KeywordHashNode) ? expr(args[0]) : nil
      put = ->(s) { page "<input type=\"submit\""; attr("name", o.key?(:name) ? o[:name] : "commit"); page " value=\""; s.call; page "\""; attrs(o.except(:name)); page " data-disable-with=\""; s.call; page "\" />" }
      return put.(-> { write(label) }) if label || obj.nil?
      n = @app.model(obj.type[1]).model_name.human
      emit "if #{rec(obj)}.saved {"
      put.(-> { page "Update #{n}" })
      emit "} else {"
      put.(-> { page "Create #{n}" })
      emit "}"
    end

    # ---------- JSON ----------

    def json(v)
      return page(JSON.generate(v.lit)) if v.lit.is_a?(String) && v.type == :str && v.lit.match?(/\A[\w \/.:-]*\z/)
      if v.type == :options
        page "{"
        v.lit.each_with_index { |(k, x), i| page "#{"," if i.positive?}#{JSON.generate(k.to_s)}:"; json(x) }
        return page "}"
      end
      v = settle(v)
      case v.type
      when :str, :safe, :sym then emit "cx.rt.json(#{v.code})"
      when :int then emit "cx.rt.int(#{v.code})"
      when :bool then emit "cx.rt.bool(#{v.code})"
      when :time then emit "cx.rt.json_time(#{v.code})"
      when :float then emit "float_text(mut cx, #{v.code})"
      when :nil then page "null"
      when Array
        case v.type[0]
        when :opt then some(v, -> { page "null" }) { json(_1) }
        when :errors then emit "cx.rt.json_failures(#{owner(v)})"
        when :obj
          v = hold(v.code, v.type) unless v.code.match?(/\A\w+\z/)
          page "{"
          cols(v.type[1]).each_with_index { |k, i| page "#{"," if i.positive?}\"#{k.name}\":"; json(V.new("#{rec(v)}.c_#{k.name}", [:opt, k.type])) }
          page "}"
        when :arr, :rel then json_list(v) { json(_1) }
        when :enum
          # An enum's value outside its record: its word, and null for a number that has none.
          e = @app.enum(v.type[1], v.type[2])
          nope("#{show(v.type)}, kept as text, as JSON") unless e.values.all?(Integer)
          emit "match #{v.code} {"
          e.each { |w, val| emit "#{val} => cx.rt.json(#{text(w)})," }
          emit "_ => cx.rt.lit(\"null\")"
          emit "}"
        else nope "#{show(v.type)} as JSON" end
      else nope "#{show(v.type)} as JSON" end
    end
    def json_list(v)
      v = need(v, :each)
      v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{v.code})?", [:arr, [:obj, v.type[1]]]) if v.type[0] == :rel
      i, x = tmp, tmp
      page "["
      code, = lines { yield V.new(x, v.type[1]) }
      emit "for #{i} in 0..#{slot(arrays(v.type[1]), v)}.len() {"
      emit "if #{i} > 0 { cx.rt.lit(\",\") }"
      emit "let #{x} = #{slot(arrays(v.type[1]), v)}[#{i}]"
      @fn.lines.concat(code)
      emit "}"
      page "]"
    end

    # A Jbuilder template is an object, unless it says array!.
    def jbuilder(ast)
      whole = ast.body.size == 1 && ast.body[0].is_a?(Prism::CallNode) && ast.body[0].name == :array!
      whole ? json_stmts(ast) : json_object { json_stmts(ast) }
    end
    def json_object
      was, @json_n, held, @json_at = @json_n, 0, @json_at, @fn.depth
      page "{"
      yield
      page "}"
      @json_n, @json_at = was, held
    end
    def json_name(k)
      nope("a JSON key inside a condition") if @fn.depth != @json_at
      page "#{"," if @json_n.positive?}#{JSON.generate(k)}:"
      @json_n += 1
    end
    def json_stmts(ast) = ast.body.each { |s| s.is_a?(Prism::CallNode) && s.receiver.is_a?(Prism::CallNode) && s.receiver.name == :json && s.receiver.receiver.nil? ? json_line(s) : stmt(s) }
    def json_line(s)
      args = s.arguments&.arguments || []
      case s.name
      when :extract!
        o = need(expr(args[0]), :extract!)
        args[1..].each { |a| k = a.unescaped; json_name(k); json(obj_call(o, Prism.parse("x.#{k}").value.statements.body[0], [], true)) }
      when :array!
        o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
        json_list(settle(expr(args[0]))) do |x|
          if o[:partial] then json_object { json_partial(o[:partial].lit || nope("a partial for JSON with a name that is worked out", s), { (said_or_none(o[:as], "as:", s) || nope("a partial for JSON without as:", s)).to_sym => x }) }
          else name = s.block.parameters.parameters.requireds[0].name; json_object { scope({ name => x }) { json_stmts(s.block.body) } } end
        end
      when :partial!
        o = args[1] ? expr(args[1]).lit : {}
        json_partial(expr(args[0]).lit, o.transform_values { settle(_1) })
      else
        json_name(s.name.to_s)
        if s.block && args[0]
          json_list(settle(expr(args[0]))) { |x| json_object { scope({ s.block.parameters.parameters.requireds[0].name => x }) { json_stmts(s.block.body) } } }
        elsif s.block then json_object { json_stmts(s.block.body) }
        else json(expr(args[0])) end
      end
    end
    # Written into the object that asks for it.
    def json_partial(name, locals)
      v = @app.view("#{File.dirname(name)}/_#{File.basename(name)}", "json") or nope("no template #{name}.json")
      locals = locals.transform_values { |x| opt?(x.type) ? need(x, name) : x }
      was, @fn.file = @fn.file, v.file
      scope(locals) { json_stmts(v.ast) }
      @fn.file = was
    end
  end
end
