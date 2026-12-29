module Bor
  # Controllers, templates and the helpers they call. Helpers write to the page where they stand; nothing is built and copied.
  class Compiler
    STATUS = { ok: 200, created: 201, accepted: 202, no_content: 204, moved_permanently: 301, found: 302, see_other: 303, not_modified: 304, bad_request: 400, unauthorized: 401, forbidden: 403, not_found: 404,
               unprocessable_entity: 422, unprocessable_content: 422, internal_server_error: 500 }

    # ---------- calls without a receiver ----------

    def free_call(n, args, used)
      return rel_call(@relation, n, args, used) if @relation && !@fn.vars.key?(n.name)
      return @fn.vars[n.name] if args.empty? && @fn.vars.key?(n.name)
      name = n.name.to_s
      if (r = route_call(name, args)) then return r end
      if @fn.me && @fn.me.type.is_a?(Array) && @fn.me.type[0] == :obj && (r = obj_call(@fn.me, n, args, used)) then return r end
      if respond_to?(:"do_#{name}", true) then return send(:"do_#{name}", n, args) end
      if respond_to?(:"write_tag_#{name}", true) && view? then return capture { send(:"write_tag_#{name}", n, args, n.block) } end
      if @fn.cls && (_, d = @app.find_def(@fn.cls, n.name)) then return call_def(@fn.cls, nil, d, args.map { expr(_1) }, n) end
      @app.classes.each_value { |k| if k.name.end_with?("Helper") && (d = k.defs[n.name]) then return call_def(k.name, nil, d, args.map { expr(_1) }, n) end } if view?
      nil
    end
    def view? = !!@fn.file&.end_with?(".erb") || @fn.cls.to_s.end_with?("Helper")

    # post_path(post), edit_post_url(post, format: :json)
    def route_call(name, args)
      m = name.match(/\A(\w+)_(path|url)\z/) or return nil
      r = @app.routes.find { _1.name == m[1] } or return nil
      vals = args.map { expr(_1) }
      opts = vals.last&.type == :options ? vals.pop.lit : {}
      parts = m[2] == "url" ? [V.new("base", :base)] : []
      parts = [] if m[2] == "path"
      parts << V.new(hold("cx.rt.str(cx.rt.base)", :str).code, :str) if m[2] == "url"
      parts.reject! { _1.is_a?(V) && _1.type == :base }
      r.segs.each { |s| parts << "/"; parts << (s.start_with?(":") ? param_of(vals.shift || opts.delete(s[1..].to_sym) || nope("#{name} needs #{s[1..]}")) : s) }
      parts << "/" if r.segs.empty?
      if (f = opts.delete(:format)) then parts << "." << f.lit.to_s end
      opts.each_with_index { |(k, v), i| parts << (i.zero? ? "?" : "&") << "#{k}=" << hold("url_part(mut cx, #{settle(v.type == :int ? V.new(nil, :str, nil, [v]) : v).code})", :str) }
      V.new(nil, :str, nil, squeeze(parts))
    end
    def squeeze(parts) = parts.chunk_while { |a, b| a.is_a?(String) && b.is_a?(String) }.flat_map { |c| c[0].is_a?(String) ? [c.join] : c }
    def param_of(v)
      v = need(v, :to_param)
      return need(V.new("#{rec(v)}.c_id", [:opt, :int]), :to_param) if v.type.is_a?(Array) && v.type[0] == :obj
      return v if v.type == :int
      hold("url_part(mut cx, #{v.code})", :str)
    end
    # What a link may point at: text, a record, or :back.
    def address(v, full: false)
      return v unless v.type.is_a?(Array) || v.type == :nil
      v = need(v, :to_model)
      return v if v.type == :str
      nope("a link to #{show(v.type)}") unless v.type[0] == :obj
      r = @app.routes.find { _1.name == Words.under(v.type[1]) } or nope("no route for a #{v.type[1]}")
      base = full ? [hold("cx.rt.str(cx.rt.base)", :str)] : []
      V.new(nil, :str, nil, squeeze(base + r.segs.flat_map { |s| ["/", s.start_with?(":") ? param_of(v) : s] }))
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
        t = hold("cx.rt.param(#{me.code}, #{k.code})", :node)
        emit "if #{t.code} == 0 { fail cx.rt.missing(#{k.code}) }"
        V.new(t.code, :params)
      when :permit then V.new(me.code, [:attrs, args.map { expr(_1).lit.to_s }])
      end
    end
    # The names in `post: [:title, :body]` are read, not built.
    def expr_or_shape(n)
      return expr(n) unless n.is_a?(Prism::KeywordHashNode)
      a = n.elements[0]
      nope("this shape of params.expect", n) unless n.elements.size == 1 && a.value.is_a?(Prism::ArrayNode) && a.value.elements.all?(Prism::SymbolNode)
      V.new(nil, :options, { a.key.unescaped => V.new(nil, :names, a.value.elements.map(&:unescaped)) })
    end

    def status_of(v)
      return v.code + ".to_u16()" if v.type == :int
      (STATUS[v.lit] or nope("status: #{v.lit}")).to_s
    end
    def do_redirect_to(_n, args)
      to = expr(args[0])
      o = args[1] ? expr(args[1]).lit : {}
      notices(o)
      to = settle(address(to))
      emit "cx.rt.redirect(#{need(to, :to_s).code}, #{o[:status] ? status_of(o[:status]) : 302})"
      NIL
    end
    def notices(o) = %i[notice alert].each { |k| emit "cx.rt.flash_set(\"#{k}\", #{settle(o[k]).code})" if o[k] }
    def do_head(_n, args)
      emit "cx.rt.status = #{status_of(expr(args[0]))}"
      emit "cx.rt.performed = true"
      NIL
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
      if opts[:json]
        emit "cx.rt.ctype = \"application/json; charset=utf-8\""
        json(expr(opts[:json]))
        emit "cx.rt.performed = true"
      elsif opts[:plain]
        emit "cx.rt.ctype = \"text/plain; charset=utf-8\""
        emit "cx.rt.raw(#{settle(opts[:plain]).code})"
        emit "cx.rt.performed = true"
      else
        a = plain ? expr(plain).lit : opts[:template]&.lit || opts[:action]&.lit || @action
        show_template(a.to_s.include?("/") ? a.to_s : "#{folder}/#{a}", n)
      end
      NIL
    end
    def folder = Words.under(@fn.cls.delete_suffix("Controller")).tr("::", "/")

    # The template in the format asked for, inside its layout.
    def show_template(path, node = nil)
      formats = @app.views.keys.select { _1[0] == path }.map(&:last)
      formats &= [@fn.format] if @fn.format
      nope("no template #{path}#{" for #{@fn.format}" if @fn.format}", node) if formats.empty?
      formats.each_with_index do |f, i|
        emit "#{"} else " if i.positive?}if cx.rt.wants(#{q(f)}) {" unless @fn.format
        emit "#{template(path, f)}(mut cx)?"
        layout = @app.views.key?(["layouts/#{folder}", f]) ? "layouts/#{folder}" : "layouts/application"
        if f == "html" && @app.views.key?([layout, f])
          emit "let page_#{i} = std.mem.replace(mut cx.rt.out, std.mem.take(mut cx.inner))"
          emit "cx.inner = move page_#{i}"
          emit "#{template(layout, f)}(mut cx)?"
          emit "cx.inner.clear()"
        end
        emit "cx.rt.ctype = #{q({ "html" => "text/html; charset=utf-8", "json" => "application/json; charset=utf-8" }[f] || "text/plain; charset=utf-8")}"
      end
      emit "} else { fail cx.rt.raise(.UnknownFormat, \"no template for this format\") }" unless @fn.format
      emit "cx.rt.performed = true"
    end
    def template(path, format, locals = {}, cls = @fn.cls)
      v = @app.views[[path, format]] or nope("no template #{path}.#{format}")
      types = locals.transform_values(&:type)
      key = [:view, path, format, cls, types]
      name = "v_#{path.gsub(/\W/, "_")}_#{format}_#{fn_id(key)}"
      unless @fns.key?(key)
        function(key, name, args: types, file: v.file, cls:, format:) { v.kind == :jbuilder ? jbuilder(v.ast) : body(v.ast); NIL }
        @fns[key] = quiet(@fns[key])
      end
      name
    end
    # A template returns nothing.
    def quiet(ls) = ls.map { |l| l.sub("-> Option<i64> needs", "needs").sub(/\Areturn \.None\z/, "return") }

    def do_respond_to(n, _args)
      f = n.block.parameters.parameters.requireds[0].name
      scope({ f => V.new("0", :format) }) { body(n.block.body) }
      emit "if !cx.rt.performed { fail cx.rt.raise(.UnknownFormat, \"no answer in this format\") }"
      NIL
    end
    def format_call(_me, n, _args, _used)
      f = n.name.to_s
      was, @fn.format = @fn.format, f
      code, = lines { n.block ? body(n.block.body) : show_template("#{folder}/#{@action}", n) }
      @fn.format = was
      emit "if !cx.rt.performed && cx.rt.wants(#{q(f)}) {"
      @fn.lines.concat(code)
      emit "}"
      NIL
    end
    def do_flash(_n, _a) = V.new("0", :flash)
    def flash_call(_me, n, args, _used)
      k = expr(args[0]).lit
      case n.name
      when :[] then hold("cx.rt.flash_get(#{q(k.to_s)})", [:opt, :str])
      when :[]= then emit "cx.rt.flash_set(#{q(k.to_s)}, #{settle(expr(args[1])).code})"; NIL
      end
    end

    # One route: what comes before the action, the action, and its template if it answered nothing itself.
    def action(r)
      cls = Words.camel(r.controller.tr("/", "_")) + "Controller"
      k = @app.classes[cls] or raise Unsupported.new("no #{cls}", "config/routes.rb")
      @action = r.action
      key = [:action, cls, r.action]
      name = "a_#{r.controller.gsub(/\W/, "_")}_#{r.action}"
      function(key, name, file: k.file, cls:) do
        api = @app.ancestors(cls).any? { _1.parent == "ActionController::API" }
        emit "cx.rt.verify_csrf()?" unless api || r.verb == "GET"
        @app.ancestors(cls).reverse.each do |c|
          c.macros.each do |m|
            @fn.file = c.file
            case m.name
            when :allow_browser then emit "if !cx.rt.modern() { return .Some(406) }"
            when :before_action
              as = m.arguments.arguments
              next if (o = option(as, :only)) && !names_in(o).include?(r.action)
              next if (o = option(as, :except)) && names_in(o).include?(r.action)
              nope("before_action if:", m) if option(as, :if) || option(as, :unless)
              as.grep(Prism::SymbolNode).each do |s|
                _, d = @app.find_def(cls, s.unescaped.to_sym)
                nope("no method #{s.unescaped}", m) unless d
                call_def(cls, nil, d, [], m)
                emit "if cx.rt.performed { return .None }"
              end
            when :stale_when_importmap_changes, :helper_method, :protect_from_forgery then nil
            else nope("`#{m.name}`", m) end
          end
        end
        @fn.file = k.file
        _, d = @app.find_def(cls, r.action.to_sym)
        call_def(cls, nil, d, [], d) if d
        emit "if !cx.rt.performed {" if d
        show_template("#{folder}/#{r.action}") if !d || @app.views.keys.any? { _1[0] == "#{folder}/#{r.action}" }
        emit "}" if d
        learn([:ret, key], [:opt, :int])
        NIL
      end
      name
    end
    def names_in(node) = (node.is_a?(Prism::ArrayNode) ? node.elements : [node]).map(&:unescaped)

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
      if x.is_a?(Prism::CallNode) && !(x.receiver.nil? && @fn.vars.key?(x.name))
        w = :"write_tag_#{x.name}"
        return send(w, x, x.arguments&.arguments || [], block || x.block) if x.receiver.nil? && respond_to?(w, true)
        if x.receiver.is_a?(Prism::LocalVariableReadNode) && @fn.vars[x.receiver.name]&.type.then { _1.is_a?(Array) && _1[0] == :form }
          return form_field(@fn.vars[x.receiver.name], x, x.arguments&.arguments || [], block || x.block)
        end
      end
      v = expr(x)
      write(raw ? V.new(v.code, v.type == :str ? :safe : v.type, v.lit, v.parts) : v)
    end
    def write(v)
      return page(ERB::Util.html_escape(v.lit).to_s) if v.lit.is_a?(String) && v.type == :str
      return page(v.lit) if v.lit.is_a?(String) && v.type == :safe
      return v.parts.each { |p| p.is_a?(String) ? page(v.type == :safe ? p : ERB::Util.html_escape(p).to_s) : write(v.type == :safe && p.type == :str ? V.new(p.code, :safe) : p) } if v.parts
      case v.type
      when :str, :sym then emit "cx.rt.esc(#{v.code})"
      when :safe then emit "cx.rt.raw(#{v.code})"
      when :int then emit "cx.rt.int(#{v.code})"
      when :bool then emit "cx.rt.bool(#{v.code})"
      when :time then emit "cx.rt.time(#{v.code})"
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
      opts.each do |k, v|
        if v.is_a?(V) && v.type == :options
          nope("#{k}: {...} on a tag") unless %i[data aria].include?(k)
          v.lit.each { |a, b| attr("#{k}-#{a.to_s.tr("_", "-")}", b, data: true) }
        else attr(k.to_s, v) end
      end
    end
    ONLY = %w[autofocus required disabled checked readonly multiple selected hidden autoplay controls async defer novalidate formnovalidate open]
    def attr(name, v, data: false)
      return page(" #{name}=\"#{ERB::Util.html_escape(v)}\"") if v.is_a?(String)
      return if v.type == :nil
      return page(" #{name}=\"#{ERB::Util.html_escape(v.lit.to_s)}\"") if v.type == :sym && v.lit
      if ONLY.include?(name)
        return v.lit ? page(" #{name}=\"#{name}\"") : nil unless v.lit.nil?
        emit "if #{truth(v)} {"
        page " #{name}=\"#{name}\""
        return emit "}"
      end
      return some(v) { attr(name, _1, data:) } if opt?(v.type)
      page " #{name}=\""
      write(v.type == :safe ? V.new(v.code, :str, v.lit, v.parts) : v)
      page "\""
    end

    def options_of(args) = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
    def inner(node, block)
      return write_node(node) if node
      body(block.body)
    end

    def write_tag_yield(_n, args = nil, _b = nil)
      name = (args || _n.arguments&.arguments || [])[0]
      return emit("cx.rt.out.push_bytes(cx.inner)") unless name
      t = hold("cx.rt.slot(#{expr(name).code})", [:opt, :safe])
      write(t)
    end
    def do_content_for(n, args)
      name = expr(args[0]).code
      return hold("cx.rt.slot(#{name})", [:opt, :safe]) if args.size == 1 && !n.block
      v = n.block ? capture { body(n.block.body) } : (x = expr(args[1]); x.type == :safe ? x : capture { write(x) })
      emit "cx.rt.slot_add(#{name}, #{v.code})"
      NIL
    end
    def do_notice(_n, _a) = hold("cx.rt.flash_get(\"notice\")", [:opt, :str])
    def do_alert(_n, _a) = hold("cx.rt.flash_get(\"alert\")", [:opt, :str])
    def do_pluralize(_n, args)
      c, w = settle(expr(args[0])), expr(args[1]).lit
      many = args[2] ? expr(args[2]).lit : Words.plural(w)
      word = hold("(if #{c.code} == 1 { #{text(w)} } else { #{text(many)} })", :str)
      V.new(nil, :str, nil, [c, " ", word])
    end
    def do_dom_id(_n, args)
      r = need(expr(args[0]), :to_key)
      pre = args[1] ? "#{expr(args[1]).lit}_" : ""
      id = V.new("#{rec(r)}.c_id", [:opt, :int])
      n = Words.under(r.type[1])
      return V.new(nil, :str, nil, ["#{pre}#{n}_", id]) if known_saved?
      V.new(nil, :str, nil, ["#{pre}#{n}_", id])
    end
    def known_saved? = false
    def do_raw(_n, args) = expr(args[0]).then { V.new(_1.code, :safe, _1.lit, _1.parts) }

    def write_tag_link_to(n, args, block)
      o = options_of(args)
      label = block ? nil : args[0]
      to = address(expr(args[block ? 0 : 1]))
      page "<a"
      attrs(o)
      attr("href", to.type == :str || to.type == :safe ? to : settle(to))
      page ">"
      block ? body(block.body) : write_node(label)
      page "</a>"
    end
    def write_tag_button_to(_n, args, block)
      o = options_of(args)
      method = (o.delete(:method)&.lit || :post).to_s
      to = settle(address(expr(args[block ? 0 : 1])))
      form = o.delete(:form)&.lit || {}
      page "<form"
      attrs({ class: o.delete(:form_class) || "button_to" }.merge(form))
      page " method=\"#{method == "get" ? "get" : "post"}\" action=\""
      write(to)
      page "\">"
      page "<input type=\"hidden\" name=\"_method\" value=\"#{method}\" />" unless %w[get post].include?(method)
      page "<button"
      attrs(o)
      page " type=\"submit\">"
      block ? body(block.body) : write_node(args[0])
      page "</button>"
      token(to, method) unless method == "get"
      page "</form>"
    end
    def token(to, method)
      page "<input type=\"hidden\" name=\"authenticity_token\" value=\""
      emit "cx.rt.csrf_form(#{to.code}, #{method.is_a?(String) ? q(method) : method.code})?"
      page "\" />"
    end
    def write_tag_csrf_meta_tags(*) = (page("<meta name=\"csrf-param\" content=\"authenticity_token\" />\n<meta name=\"csrf-token\" content=\""); emit("cx.rt.csrf_page()?"); page("\" />"))
    def write_tag_csp_meta_tag(*) = nil
    def asset(name, ext)
      name += ext unless File.extname(name) == ext || ext.empty?
      "/assets/#{@app.assets[name] || nope("no asset #{name}")}"
    end
    def write_tag_stylesheet_link_tag(_n, args, _b)
      o = options_of(args)
      names = args.reject { _1.is_a?(Prism::KeywordHashNode) }.flat_map { |a|
        x = expr(a).lit
        x == :app || x == :all ? Dir[@app.path("app/assets/stylesheets/**/*.css")].map { |f| f.delete_prefix(@app.path("app/assets/stylesheets/")) }.sort : [x.to_s]
      }
      names.each_with_index do |s, i|
        page "\n" if i.positive?
        href = asset(s, ".css")
        emit "cx.rt.link(#{q("<#{href}>; rel=preload; as=style; nopush")})"
        page "<link rel=\"stylesheet\" href=\"#{href}\""
        attrs(o)
        page " />"
      end
    end
    def write_tag_image_tag(_n, args, _b)
      o = options_of(args)
      s = expr(args[0]).lit or nope("image_tag with a computed name")
      page "<img"
      attrs(o)
      page " src=\"#{s.match?(%r{\A(/|https?:)}) ? s : asset(s, "")}\" />"
    end

    # ---------- partials ----------

    def write_tag_render(n, args, _block)
      o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
      first = args[0].is_a?(Prism::KeywordHashNode) ? nil : expr(args[0])
      if first && first.lit.is_a?(String) then partial(first.lit, o)
      elsif first
        v = need(first, :to_partial_path)
        v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{v.code})?", [:arr, [:obj, v.type[1]]]) if v.type[0] == :rel
        if v.type[0] == :arr then each(arrays(v.type[1]), v, v.type[1], nil_block) { |_| } if false; many(v) else one_record(v) end
      elsif o[:partial]
        name = o[:partial].lit
        if (c = o[:collection])
          many(c, name, o[:as]&.lit)
        else partial(name, o[:locals] ? o[:locals].lit : o.except(:partial)) end
      else nope("this render", n) end
    end
    def one_record(v) = partial("#{Words.plural(Words.under(v.type[1]))}/#{Words.under(v.type[1])}", { Words.under(v.type[1]).to_sym => v })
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
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [File.dirname(@app.views.values.find { _1.file == @fn.file }.path), name]
      vals = locals.transform_values { settle(_1) }
      f = template("#{dir}/_#{base}", @fn.format || "html", vals)
      emit "#{f}(#{["mut cx", *vals.values.map(&:code)].join(", ")})?"
    end

    # ---------- forms ----------

    def write_tag_form_with(n, args, block)
      o = expr(args[0]).lit
      m = o.delete(:model)
      url = o.delete(:url)
      scope_name = o.delete(:scope)&.lit&.to_s
      method = o.delete(:method)&.lit&.to_s
      cls = nil
      if m
        obj = need(m, :to_model)
        cls = obj.type[1]
        scope_name ||= Words.under(cls)
        saved = "#{rec(obj)}.saved"
        unless url
          many = @app.routes.find { _1.name == Words.plural(Words.under(cls)) } or nope("no route for new #{cls} records", n)
          to = tmp
          emit "let #{to}: rt.S = #{zero(:str)}"
          a, = lines { emit "#{to} = #{settle(address(obj)).code}" }
          emit "if #{saved} {"
          @fn.lines.concat(a)
          emit "} else { #{to} = #{text("/" + many.segs.join("/"))} }"
          url = V.new(to, :str)
        end
      end
      url = settle(address(url || nope("form_with without model: or url:", n)))
      page "<form"
      attrs(o)
      page " action=\""
      write(url)
      page "\" accept-charset=\"UTF-8\" method=\"#{method == "get" ? "get" : "post"}\">"
      if method.nil? && m
        emit "if #{saved} {"
        page "<input type=\"hidden\" name=\"_method\" value=\"patch\" />"
        emit "}"
        token(url, V.new("(if #{saved} { \"patch\" } else { \"post\" })", :raw))
      elsif method != "get"
        page "<input type=\"hidden\" name=\"_method\" value=\"#{method}\" />" unless [nil, "post"].include?(method)
        token(url, method || "post")
      end
      f = V.new(obj&.code, [:form, cls, scope_name, obj&.type])
      scope({ block.parameters.parameters.requireds[0].name => f }) { body(block.body) }
      page "</form>"
    end

    INPUTS = { text_field: "text", email_field: "email", password_field: "password", number_field: "number", hidden_field: "hidden", url_field: "url", telephone_field: "tel", phone_field: "tel", search_field: "search", color_field: "color" }
    def form_field(form, n, args, block)
      _, cls, sc, = form.type
      obj = cls && V.new(form.code, [:obj, cls])
      name = n.name
      return submit(form, args, sc, obj) if name == :submit
      attr_name = expr(args[0]).lit.to_s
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
          if block then body(block.body) elsif args[1] && !args[1].is_a?(Prism::KeywordHashNode) then write_node(args[1]) else page(ERB::Util.html_escape(Words.human(attr_name))) end
          page "</label>"
        when INPUTS.key?(name)
          given = o.delete(:value)
          page "<input"
          attrs(o)
          page " type=\"#{INPUTS[name]}\""
          v = given || (name == :password_field ? nil : val)
          attr("value", v) if v
          page " name=\"#{nm}\" id=\"#{id}\" />"
          page "" if name == :hidden_field
        when %i[textarea text_area].include?(name)
          page "<textarea"
          attrs(o)
          page " name=\"#{nm}\" id=\"#{id}\">\n"
          write(val) if val
          page "</textarea>"
        when %i[checkbox check_box].include?(name)
          page "<input name=\"#{nm}\" type=\"hidden\" value=\"0\" /><input"
          attrs(o)
          page " type=\"checkbox\" value=\"1\""
          if val
            emit "if #{truth(col.type == :int ? V.new("(#{val.code} ?? 0) != 0", :bool) : val)} {"
            page " checked=\"checked\""
            emit "}"
          end
          page " name=\"#{nm}\" id=\"#{id}\" />"
        else nope("form.#{name}", n) end
      end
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
      put = ->(s) { page "<input type=\"submit\" name=\"commit\" value=\""; s.call; page "\""; attrs(o); page " data-disable-with=\""; s.call; page "\" />" }
      return put.(-> { write(label) }) if label || obj.nil?
      n = Words.human(Words.under(obj.type[1]))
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
    def json_key(k)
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
        args[1..].each { |a| k = a.unescaped; json_key(k); json(obj_call(o, Prism.parse("x.#{k}").value.statements.body[0], [], true)) }
      when :array!
        o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
        json_list(settle(expr(args[0]))) do |x|
          if o[:partial] then json_object { json_partial(o[:partial].lit, { o[:as].lit.to_sym => x }) }
          else name = s.block.parameters.parameters.requireds[0].name; json_object { scope({ name => x }) { json_stmts(s.block.body) } } end
        end
      when :partial!
        o = args[1] ? expr(args[1]).lit : {}
        json_partial(expr(args[0]).lit, o.transform_values { settle(_1) })
      else
        json_key(s.name.to_s)
        if s.block && args[0]
          json_list(settle(expr(args[0]))) { |x| json_object { scope({ s.block.parameters.parameters.requireds[0].name => x }) { json_stmts(s.block.body) } } }
        elsif s.block then json_object { json_stmts(s.block.body) }
        else json(expr(args[0])) end
      end
    end
    # Written into the object that asks for it.
    def json_partial(name, locals)
      v = @app.views[["#{File.dirname(name)}/_#{File.basename(name)}", "json"]] or nope("no template #{name}.json")
      locals = locals.transform_values { |x| opt?(x.type) ? need(x, name) : x }
      was, @fn.file = @fn.file, v.file
      scope(locals) { json_stmts(v.ast) }
      @fn.file = was
    end
  end
end
