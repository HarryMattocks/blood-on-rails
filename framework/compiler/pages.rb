module Bor
  # What a page and its helpers ask of Action View besides the tags: blocks that give their content either by
  # writing or by their value, the locals a partial names, what was rendered so far, and joining what is HTML with
  # what is not.
  module Pages
    NIL = V.new(".None", :nil)

    # The content of a block given to a helper, as `capture` takes it: what the block wrote, or, when it wrote
    # nothing, the text it gave back.
    def block_content(block, args = [])
      at = tmp
      emit "let #{at} = cx.rt.out.len()"
      v = settle(call_block(blk_of(block), args))
      return if %i[nil never].include?(v.type) || !(kinds_of(v.type) & %i[str safe]).any?
      emit "if cx.rt.out.len() == #{at} {"
      any?(v.type) ? fan(v, effect: true) { |x| write(x) if %i[str safe].include?(x.type); NIL } : write(v)
      emit "}"
    end

    # ---------- a partial's own locals ----------

    # `<%# locals: (title:, back: nil) -%>`: the partial takes these and no others, as a method takes its keywords.
    def strict_locals(v)
      (@strict ||= {})[v.file] ||= begin
        src = File.read(@app.path(v.file)) rescue ""
        m = src.match(/<%#\s*locals:\s*\((.*?)\)\s*-?%>/m)
        m ? (Prism.parse("def x(#{m[1]}); end").value.statements.body[0].parameters || :none) : false
      end
    end
    def template(path, format, locals = {}, cls = @fn.cls)
      v = @app.view(path, format) or nope("no template #{path}.#{format}")
      ps = strict_locals(v)
      if ps
        keys = ps == :none ? [] : ps.keywords
        nope("a partial whose locals are not all named ones (#{v.file})") if ps != :none && (ps.requireds.any? || ps.optionals.any? || ps.rest || ps.keyword_rest)
        (locals.keys - keys.map(&:name)).each { nope("unknown local: :#{_1} for #{v.file}") }
        keys.grep(Prism::RequiredKeywordParameterNode).each { nope("missing local: :#{_1.name} for #{v.file}") unless locals.key?(_1.name) }
      end
      # What only the compiler can hold cannot be handed to a function: such a partial is written out in place.
      types = locals.transform_values { |x| static?(x) && !(x.parts && x.parts[0] == :list) ? nope("a local that is #{show(x.type)}, for #{v.file}") : x.type }
      key = [:view, path, format, cls, @fn.action, types]
      name = "v_#{path.gsub(/\W/, "_")}_#{format}_#{fn_id(key)}"
      unless @fns.key?(key)
        function(key, name, args: types, file: v.file, cls:, format:, kind: :view, mod: Object.const_get(cls), action: @fn.action) do
          @fn.given = types.keys
          if ps && ps != :none
            ps.keywords.grep(Prism::OptionalKeywordParameterNode).each do |o|
              next if types.key?(o.name)
              x = expr(o.value)
              next @fn.vars[o.name] = x if static?(x) || x.type == :nil || !x.lit.nil?
              x = settle(x)
              y = var(o.name, x.type)
              emit "#{y.code} = #{coerce(x, y.type).code}"
            end
          end
          v.kind == :jbuilder ? jbuilder(v.ast) : body(v.ast)
          NIL
        end
        @fns[key] = quiet(@fns[key])
      end
      name
    end

    def free_call(n, args, used)
      if n.receiver.nil? && view? && !(args.empty? && @fn.vars.key?(n.name))
        case n.name
        when :local_assigns then return V.new(nil, :options, (@fn.given || []).to_h { [_1, @fn.vars[_1] || NIL] }) if args.empty?
        when :content_for?
          s = hold("cx.rt.slot(#{settle(expr(args[0])).code})", [:opt, :safe])
          return V.new("!(#{blank(s)})", :bool)
        when :content_for
          return rendered_page if args.size == 1 && !n.block && expr(args[0]).lit == :layout
        when :output_buffer then return hold("cx.rt.so_far()", :safe) if args.empty?
        when :view_flow then return V.new(nil, :view_flow) if args.empty?
        when :safe_join then return joined_safely(n, args)
        when :json_escape then return json_escaped(args, n)
        when :action_cable_meta_tag then return cable_tag(n) if args.empty?
        when :mail_to then return mail_link(n, args)
        when :binding then return V.new(nil, :binding) if args.empty?
        end
      end
      super
    end
    # The page inside the layout: what the template wrote, which the layout is put around.
    def rendered_page = hold("cx.rt.str(cx.inner)", :safe)
    def view_flow_call(_me, n, args, _used)
      return nil unless n.name == :get && args.size == 1
      k = expr(args[0])
      return rendered_page if k.lit == :layout
      hold("cx.rt.slot(#{settle(k).code})", [:opt, :safe])
    end
    # binding.local_variable_get(:class): a local whose name Ruby keeps for itself.
    def binding_call(_me, n, args, _used)
      return nil unless n.name == :local_variable_get && args.size == 1 && (s = expr(args[0]).lit)
      @fn.vars[s.to_sym] || nope("no local #{s} here", n)
    end

    # safe_join: every part escaped unless it is HTML already, lists inside lists taken apart, nothing for nil.
    def joined_safely(n, args)
      list = expr(args[0])
      sep = args[1] ? settle(expr(args[1])) : nil
      sep = nil if sep && sep.lit == ""
      # Parts are made before the join is begun, so that what one of them writes does not land in the middle.
      list = real(list) unless list.parts && list.parts[0] == :list && list.parts[1].none? { static?(_1) && !_1.parts }
      capture do
        first = tmp
        emit "let #{first} = true"
        one = ->(x) do
          x = real(x)
          next walk(x) { |y| one.(y) } if arr?(x.type) && x.type[1] != :nil
          next spread(x, 0).each { one.(_1) } if tup?(x.type)
          next if arr?(x.type)
          next fan(x, effect: true) { |y| one.(y); NIL } if any?(x.type) && kinds_of(x.type).any? { arr?(_1) || tup?(_1) }
          if sep
            emit "if #{first} { #{first} = false } else {"
            write(sep)
            emit "}"
          end
          write(x) unless x.type == :nil
        end
        if list.parts && list.parts[0] == :list then list.parts[1].map { real(_1) }.each { one.(_1) } else one.(list) end
      end
    end
    def do_safe_join(n, args) = joined_safely(n, args)
    def json_escaped(args, n)
      v = need(settle(expr(args[0])), :json_escape)
      nope("json_escape of #{show(v.type)}", n) unless %i[str safe].include?(v.type)
      hold("cx.rt.json_escape(#{v.code})", v.type)
    end
    def class_call(me, n, args, used)
      k = me.type[1]
      return json_escaped(args, n) if k == ERB::Util && n.name == :json_escape && args.size == 1
      if k == ERB::Util && %i[html_escape h].include?(n.name) && args.size == 1
        return capture { write(settle(expr(args[0]))) }
      end
      super
    end

    # <meta name="action-cable-url">, when the app says where its cable is: known when the app has started.
    def cable_tag(n)
      url = (ActionCable.server.config.url || ActionCable.server.config.mount_path) if defined?(ActionCable)
      url = url.call if url.respond_to?(:call)
      facts.same(["cable"], "where Action Cable is")
      return NIL unless url
      from_ruby(ActiveSupport::SafeBuffer.new(%(<meta name="action-cable-url" content="#{ERB::Util.html_escape(url)}" />)))
    end
    # mail_to "a@b.c", "Write", class: "x": a link, the address escaped for a link as Rails does it.
    def mail_link(n, args)
      o = options_of(args)
      plain = args.reject { _1.is_a?(Prism::KeywordHashNode) }
      nope("mail_to with subject:, body:, cc:, bcc: or reply_to:", n) if (o.keys & %i[subject body cc bcc reply_to]).any?
      to = settle(expr(plain[0]))
      nope("mail_to with an address that is worked out", n) unless to.lit.is_a?(String)
      href = "mailto:#{ERB::Util.url_encode(to.lit).gsub("%40", "@")}"
      capture do
        page "<a"
        attrs(o)
        page " href=\"#{ERB::Util.html_escape(href)}\">"
        if n.block then block_content(n.block) elsif plain[1] then write_node(plain[1]) else page(ERB::Util.html_escape(to.lit).to_s) end
        page "</a>"
      end
    end
  end

  class Fn
    # The locals a partial was given, for local_assigns.
    attr_accessor :given
  end
  class Facts
    module Asks
      def self.cable(_app) = defined?(ActionCable) ? (u = ActionCable.server.config.url || ActionCable.server.config.mount_path; u.respond_to?(:call) ? "code" : u) : nil
    end
  end
  class Compiler
    prepend Pages
  end
end
