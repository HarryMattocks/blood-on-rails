module Bor
  # What Rails itself calls on a controller, a page or a record, and an app may have a version of its own of:
  # `_render_template`, `protect_against_forgery?`, `token_tag`. The app's version stands around what Rails does, which
  # is what its `super` is. One that is not known here keeps the whole route with Rails: compiled code would pass it by.
  module Overrides
    NIL = V.new(".None", :nil).freeze

    # ---------- which methods of Rails the app has its own of ----------

    # The app's own version of a method that Rails calls by itself, or nil.
    def hook(k, name)
      ((@own_versions ||= {})[[k, name]] ||= [@app.find_def(k, name)])[0]
    end
    # Met by name where the app calls them (the app's version comes first there), or followed below and in settings.rb.
    KNOWN = %i[default_url_options _render_template protect_against_forgery? allow_browser no_store notice alert cache token_tag cookies]
    # Fragments: the app's own read_fragment, write_fragment, combined_fragment_cache_key, perform_caching and
    # cache_store are followed where a page keeps one (fragments.rb); the other two are never called by what is compiled.
    KNOWN_ABOVE = %i[read_fragment write_fragment fragment_exist? expire_fragment combined_fragment_cache_key perform_caching cache_store]
    # Gems whose own versions are followed where they matter (assets.rb, streams.rb).
    # (Installed, propshaft-1.1.0/, or taken from git, propshaft-<commit>/.)
    FOLLOWED = %r{/gems/(propshaft|importmap-rails|turbo-rails|stimulus-rails|jbuilder)-(\d|\h{12}/)}
    # A gem's own version that only adds a case of its own and hands everything else on (`render` of wicked_pdf 2.8.2:
    # `render_with_wicked_pdf(options)` where the first thing given is a hash with :pdf in it, else `super`), read at
    # these digests. A render with pdf: is not compiled (names.rb), so compiled code only ever takes the `super`.
    PASSED_ON = { "wicked_pdf/pdf_helper.rb" => [%w[8cb1ca62e3faaa6e], %i[render render_to_string]] }.freeze
    def passed_on?(m)
      file = m.source_location&.first.to_s
      known = PASSED_ON.find { |end_of, _| file.end_with?("/lib/#{end_of}") } or return false
      known[1][1].include?(m.name) && known[1][0].include?(Digest::SHA256.file(file).hexdigest[0, 16])
    end
    def overridden(k)
      (k.instance_methods + k.private_instance_methods - Object.instance_methods - Object.private_instance_methods).uniq.select do |name|
        next false unless @app.find_def(k, name)
        m = k.instance_method(name)
        next false if FOLLOWED.match?(m.source_location&.first.to_s)
        next false if passed_on?(m)
        while (m = m.super_method)
          file = m.source_location&.first
          break true if file && @app.framework?(file) && !file.start_with?("(eval", "<") && !file.end_with?("routing/route_set.rb", "helpers.rb") && m.owner.name
        end
      end
    end
    # Rails' own page helpers that others of them call.
    def called_inside?(name)
      Overrides.inside[name] ||= [Overrides.sources.any? { |s| s.gsub(/^\s*#.*$|\bdef #{Regexp.escape(name)}/, "").match?(/(?<![\w:@"'.])#{Regexp.escape(name)}(?![\w:?!=])/) }]
      Overrides.inside[name][0]
    end
    def self.inside = @inside ||= {}
    def self.sources
      @sources ||= [ActionView::Base, (Turbo::StreamsHelper if defined?(Turbo::StreamsHelper))].compact.flat_map do |k|
        at = (Object.const_source_location(k.name) || ["."])[0]
        Dir["#{File.dirname(at)}/{action_view/helpers,.}/**/*_helper.rb"] + Dir["#{File.dirname(at)}/*_helper.rb"]
      end.uniq.map { File.read(_1) }
    end
    def heeds_the_app!(k)
      why = ((@heeded ||= {})[k] ||= [begin
        own = overridden(k) - KNOWN - KNOWN_ABOVE
        if own.any? then "#{own.first}, which Rails calls and the app has a version of its own of"
        elsif k.respond_to?(:view_context_class) && (h = (overridden(k.view_context_class) - KNOWN).find { called_inside?(_1) })
          "the helper #{h}, which Rails' own helpers call and the app has a version of its own of"
        end
      end])[0]
      raise Unsupported.new(why, k.name) if why
    end
    def action(r)
      k = @app.const("#{r.controller.camelize}Controller")
      heeds_the_app!(k) if k.is_a?(Class) && k <= ActionController::Metal
      super
    end

    # What `super` is in the app's version of a method of Rails: the work Rails does there.
    def standing_around(d, work)
      @in_place ||= {}.compare_by_identity
      @in_place[d.node] = true
      was = (@supers ||= {}.compare_by_identity)[d.node]
      @supers[d.node] = work
      yield
    ensure
      @supers[d.node] = was
    end
    def up(n, args, block, keys = nil)
      work = @supers&.[](@fn.def_node)
      work ||= -> { allowed } if @fn.kind == :controller && @fn.def_node.respond_to?(:name) && @fn.def_node.name == :protect_against_forgery? && hook(Object.const_get(@fn.raw_cls), :protect_against_forgery?)&.node.equal?(@fn.def_node)
      return super unless work
      nope("super with other arguments in #{@fn.def_node.name}", n) if block || (n.is_a?(Prism::SuperNode) && n.arguments)
      work.()
    end

    # ---------- _render_template(options) ----------

    # Where the layout comes from when the render does not say: [path, whether the controller names it].
    def layout_for(cls, f)
      # `layout false`: none.
      return [nil, true] if cls._layout == false
      return ["layouts/#{cls._layout}", true] if cls._layout.is_a?(String)
      [cls.ancestors.grep(Class).filter_map { "layouts/#{_1.controller_path}" if _1.respond_to?(:controller_path) && _1.controller_path }.find { @app.views.key?([_1, f]) }, false]
    end
    def rendering(partial: nil, layout: nil)
      d = @fn.kind == :controller && hook(Object.const_get(@fn.cls), :_render_template)
      return yield unless d
      nope("render inside _render_template", d.node) if @rendering
      began = @rendering = true
      standing_around(d, -> { yield; V.new("0", :rendered_body) }) do
        call_def(d, nil, [V.new("0", :render_options, { partial:, layout: })], d.node, kind: :controller, mod: d.owner)
      end
    ensure
      @rendering = false if began
    end
    def show_template(path, node = nil, own: nil, locals: {})
      rendering(layout: own) { super }
    end
    def do_render_to_string(n, args)
      return super unless @fn.kind == :controller && hook(Object.const_get(@fn.cls), :_render_template)
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      rendering(partial: true, layout: false) { emit "#{out} = #{settle(super).code}" }
      V.new(out, :safe)
    end
    AROUND = %i[render_options layout_rule layout_found rendered_body]
    def static?(v) = AROUND.include?(v.type) || super
    def show(t) = { render_options: "what a render was given", layout_rule: "the rule for a layout", layout_found: "a layout", rendered_body: "a page" }[t] || super
    def truth(v) = AROUND.include?(v.type) ? "true" : super
    def equal(a, b, *rest)
      return super unless AROUND.include?(a.type) || AROUND.include?(b.type)
      other = AROUND.include?(a.type) ? b : a
      nope("#{show(a.type)} == #{show(b.type)}") unless [true, false].include?(other.lit) || other.type == :nil
      V.new("false", :bool, false)
    end
    def render_options_call(me, n, args, _used)
      k = expr(args[0]).lit if args.size == 1 && %i[[] key?].include?(n.name)
      nope("`#{n.name}` on what a render was given", n) unless n.name == :[] && me.lit.key?(k)
      x = me.lit[k]
      return x.nil? ? NIL : from_ruby("a partial") if k == :partial
      return from_ruby(x) unless x.nil?
      V.new("0", :layout_rule)
    end
    def responds(me, name, n)
      return super unless AROUND.include?(me.type)
      nope("respond_to?(:#{name}) of #{show(me.type)}", n) unless %i[layout_rule layout_found].include?(me.type) && %i[call virtual_path].include?(name)
      from_ruby(name == (me.type == :layout_rule ? :call : :virtual_path))
    end
    # What Rails has there is a Proc: called with a lookup, formats and keys, it finds the layout.
    def layout_rule_call(_me, n, args, _used)
      f = n.name == :call && args.size == 3 && expr(args[1])
      f = f && (f.lit || (f.parts && f.parts[1].map(&:lit)))
      nope("`#{n.name}` on the rule for a layout", n) unless f == [:html] || f == ["html"]
      cls = Object.const_get(@fn.cls)
      if cls._layout.is_a?(Proc)
        nope("a layout of its own", n) unless beside_the_answer?(cls._layout)
        emit "if cx.rt.frame { fail cx.rt.elsewhere(\"the layout for a frame, asked for in _render_template\") }"
      end
      path, named = layout_for(cls, "html")
      path.nil? ? NIL : named ? from_ruby(path) : V.new("0", :layout_found, path)
    end
    def layout_found_call(me, n, args, _used)
      nope("`#{n.name}` on a layout", n) unless n.name == :virtual_path && args.empty?
      from_ruby(me.lit)
    end

    # ---------- the forgery check ----------

    # Whether this answer is guarded, as the app says it; nil when it says nothing of its own.
    def guarded
      note(:own, :protect_against_forgery?, :controller)
      k = Object.const_get(@fn.raw_cls)
      d = k.respond_to?(:_helper_methods) && hook(k, :protect_against_forgery?) or return
      with_ctx(ctx_now.merge(kind: :controller, me: nil)) { held(settle(call_def(d, nil, [], d.node, kind: :controller, mod: d.owner))) }
    end
    # What Rails says to it: the setting.
    def allowed
      note(:forgery)
      from_ruby(Object.const_get(@fn.raw_cls).allow_forgery_protection ? true : false)
    end
    # The setting itself, where Rails' own methods ask for it (protect_against_forgery?, under embed_authenticity_token?).
    def do_allow_forgery_protection(n, args) = (@fn.kind == :controller && args.empty? ? allowed : nope("allow_forgery_protection", n))
    def if_guarded
      g = guarded or return yield
      return (yield if g.lit) if [true, false].include?(g.lit)
      emit "if #{truth(g)} {"
      yield
      emit "}"
    end
    def do_verify_authenticity_token(n, args)
      if_guarded { super }
      NIL
    end
    def write_tag_csrf_meta_tags(*) = if_guarded { super }
    # Every form and button writes its token through token_tag.
    def def_text(d)
      b = d.node.body
      b = b.body[0] if b.is_a?(Prism::StatementsNode) && b.body.size == 1
      b.is_a?(Prism::StringNode) ? b.unescaped : nil
    end
    def token(to, method)
      k = Object.const_get(@fn.raw_cls)
      note(:own, :token_tag, :view)
      d = @fn.kind == :view && k.respond_to?(:_helpers) && hook(k._helpers, :token_tag)
      return if_guarded { super } unless d
      o = V.new(nil, :options, { action: to, method: method.is_a?(String) ? from_ruby(method) : method })
      # Each of the app's own, nearest first: `super` in one is the next of them, and in the last Rails' own.
      owners = k._helpers.ancestors.select { |m| m.instance_methods(false).include?(:token_tag) || m.private_instance_methods(false).include?(:token_tag) }
      chain = owners.filter_map { |m| (x = @app.find_def(m, :token_tag)) && x.owner.equal?(m) ? x : nil }
      rails = -> { capture { if_guarded { super(to, method) } } }
      run = lambda do |i|
        next rails.() if i >= chain.size
        standing_around(chain[i], -> { run.(i + 1) }) { call_def(chain[i], nil, [NIL], chain[i].node, kind: :view, mod: chain[i].owner, named: { form_options: o }) }
      end
      v = chain.first&.node.equal?(d.node) ? run.(0) : standing_around(d, rails) { call_def(d, nil, [NIL], d.node, kind: :view, mod: d.owner, named: { form_options: o }) }
      v = settle(v)
      # A text that is not marked safe is escaped by form_tag (+) and not by button_to (safe_concat): one the method
      # writes out whole, that escaping leaves as it is ("", Campfire's, where forgery protection reads only a header),
      # is the same either way.
      if v.type == :str && (said = def_text(chain.first || d))
        return emit("cx.rt.raw(#{text(said)})") if ERB::Util.html_escape(said) == said
      end
      nope("token_tag that gives #{show(v.type)}", d.node) unless v.type == :safe
      emit "cx.rt.raw(#{v.code})"
    end

    # ---------- records ----------

    # What a save asks of the record, and what it goes through.
    SAVES = %i[readonly? save save! valid? validate create_or_update _create_record _update_record destroy destroy_row touch update_columns run_callbacks attributes_for_update attributes_for_create changed_attribute_names_to_save perform_validations read_attribute_for_validation]
    def unwritable(c)
      super || (@saves ||= {}).fetch(c) do
        m = @app.model(c)
        k = SAVES.find { hook(m, _1) }
        @saves[c] = k && "#{k} of its own, which Rails asks"
      end
    end
    def dom_id_of(r, prefix)
      t = r.type.is_a?(Array) && r.type[0] == :opt ? r.type[1] : r.type
      nope("dom_id of a #{t[1]}, which says its key itself") if t.is_a?(Array) && t[0] == :obj && t[1].is_a?(String) && hook(@app.model(t[1]), :to_key)
      super
    end
  end
  class Compiler
    prepend Overrides
  end
end
