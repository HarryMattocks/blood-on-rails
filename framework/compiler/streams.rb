module Bor
  # Turbo streams: `turbo_stream.replace(...)` and its like as Turbo writes them, `render turbo_stream:`, and the
  # format a request asks for when it names several, as Turbo's forms do.
  module Streams
    NIL = V.new(".None", :nil).freeze
    def blood(t) = t == :streams ? "i64" : super
    def zero(t) = t == :streams ? zero(:int) : super
    def show(t) = t == :streams ? "the builder of turbo streams" : super

    def free_call(n, args, used)
      if n.name == :turbo_stream && n.receiver.nil? && args.empty? && !n.block && !@fn.vars.key?(:turbo_stream) && %i[controller view].include?(@fn.kind)
        return V.new("0", :streams)
      end
      super
    end
    def typed_call(me, n, args, used) = me.type == :streams ? stream_call(n, args) : super
    # <%= turbo_stream.replace "id" do %> ... <% end %>: a page hands the block on beside the call.
    def write_node(x, block = nil, raw = false)
      if block && x.is_a?(Prism::CallNode) && x.receiver.is_a?(Prism::CallNode) && x.receiver.name == :turbo_stream && x.receiver.receiver.nil? && x.receiver.arguments.nil? && !@fn.vars.key?(:turbo_stream)
        return write(stream_call(x, x.arguments&.arguments || [], block))
      end
      super
    end

    STREAMED = %i[remove replace before after update append prepend]
    # <turbo-stream action="replace" target="id"><template>...</template></turbo-stream>: what goes inside is a text
    # as it stands, a partial in HTML, or what a block writes. A record as the target is named by its dom_id.
    def stream_call(n, args, blk = n.block)
      all = n.name.to_s.end_with?("_all")
      act = n.name.to_s.delete_suffix("_all").to_sym
      nope("turbo_stream.#{n.name}", n) unless STREAMED.include?(act)
      kw = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      plain = args.reject { _1.equal?(kw) }
      nope("turbo_stream.#{n.name} with these arguments", n) unless plain.size.between?(1, act == :remove ? 1 : 2) && plain.none? { _1.is_a?(Prism::BlockArgumentNode) || _1.is_a?(Prism::SplatNode) }
      els = kw ? kw.elements : []
      nope("turbo_stream.#{n.name} with options that are worked out", n) unless els.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
      nope("turbo_stream.remove with more than its target", n) if act == :remove && (els.any? || blk)
      method = els.find { _1.key.unescaped == "method" }
      rendering = els - [method]
      nope("turbo_stream.#{n.name} with a block and a partial", n) if blk && rendering.any? { %w[partial layout].include?(_1.key.unescaped) }
      target = settle(expr(plain[0]))
      return target if target.type == :never
      content = plain[1] && settle(expr(plain[1]))
      content = nil if content && content.type == :nil
      nope("turbo_stream.#{n.name} with #{show(content.type)} inside", n) if content && !%i[str safe].include?(content.type)
      how = method && settle(expr(method.value))
      was = [@fn.kind, @fn.format]
      @fn.kind, @fn.format = :view, "html"
      capture do
        page "<turbo-stream"
        attr("method", how) if how && how.type != :nil
        page " action=\"#{act}\""
        t = target.type
        named = lambda do |x|
          id = settle(dom_id_of(x, nil))
          attr(all ? "targets" : "target", all ? V.new(nil, :str, nil, ["#", id]) : id)
        end
        # A record that is not there is no target at all: Turbo then writes none.
        if opt?(t) && t[1].is_a?(Array) && t[1][0] == :obj then some(held(target), -> {}) { |x| named.(x) }
        elsif opt?(t) && %i[str safe sym].include?(t[1]) then some(held(target), -> {}) { |x| attr(all ? "targets" : "target", x) }
        elsif (t.is_a?(Array) && t[0] == :obj) || any?(t) then named.(target)
        elsif %i[str safe sym].include?(t) then attr(all ? "targets" : "target", target)
        else nope("turbo_stream.#{n.name} of #{show(t)}", n) end
        page ">"
        unless act == :remove
          page "<template>"
          if content then emit "cx.rt.raw(#{content.code})"
          elsif blk then block_content(blk, [])
          elsif rendering.size == 1 && rendering[0].key.unescaped == "html"
            # html: a text is escaped unless it is HTML already.
            v = settle(expr(rendering[0].value))
            nope("turbo_stream.#{n.name} with html: #{show(v.type)}", n) unless %i[str safe].include?(v.type)
            write(v)
          elsif rendering.any? then write_tag_render(n, [kw.copy(elements: rendering)], nil)
          elsif !%i[str safe sym].include?(bare(t)) then nope("turbo_stream.#{n.name} of a record with nothing inside", n) end # its own partial
          page "</template>"
        end
        page "</turbo-stream>"
      end
    ensure
      @fn.kind, @fn.format = was if was
    end

    # render turbo_stream: one, or a list of them: written one after another, as Turbo's own kind of answer.
    def do_render(n, args)
      o = args.last
      return super unless !view? && args.size == 1 && o.is_a?(Prism::KeywordHashNode) && (h = o.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "turbo_stream" })
      rest = (o.elements - [h]).to_h { |a| [a.key.is_a?(Prism::SymbolNode) ? a.key.unescaped.to_sym : nope("render turbo_stream: with this", n), a.value] }
      nope("render turbo_stream: with #{(rest.keys - %i[status]).join(", ")}", n) unless (rest.keys - %i[status]).empty?
      v = expr(h.value)
      out = lambda do |x|
        x = settle(x)
        nope("render turbo_stream: #{show(x.type)}", n) unless %i[str safe].include?(x.type)
        emit "cx.rt.raw(#{x.code})"
      end
      t = real_type(v)
      if arr?(t) || tup?(t) || (v.parts && v.parts[0] == :list) then walk(v, unroll: true) { |x, _| out.(x) } else out.(v) end
      emit "cx.rt.status = #{status_of(expr(rest[:status]))}" if rest[:status]
      emit "cx.rt.ctype = \"text/vnd.turbo-stream.html; charset=utf-8\""
      emit "cx.rt.performed = true"
      V.new("true", :bool)
    end

    # ---------- which format ----------

    # A request may ask for several formats in order (Turbo: its streams, then HTML). Rails takes the first of them
    # that the action answers, or that has a template; the program is told which those are before it chooses.
    def do_respond_to(n, args)
      f = n.block&.parameters&.parameters&.requireds&.[](0)&.name
      names = []
      look = ->(x) { x.is_a?(Prism::Node) or next; names << x.name.to_s if x.is_a?(Prism::CallNode) && x.receiver.is_a?(Prism::LocalVariableReadNode) && x.receiver.name == f; x.compact_child_nodes.each(&look) }
      look.(n.block.body) if f && n.block.body
      emit "cx.rt.pick([#{names.uniq.map { q(_1) }.join(", ")}])" if names.any? && !names.include?("any") && !names.include?("all")
      super
    end
    # Inside respond_to the answer is of the format taken, whatever is then rendered in it: a plain text under
    # format.html is sent as HTML.
    def format_call(_me, n, _args, _used)
      f = n.name.to_s
      return super unless Mime[f]
      was, @fn.format = @fn.format, f
      code, = lines { n.block ? body(n.block.body) : show_template("#{folder}/#{@fn.action}", n) }
      @fn.format = was
      emit "if !cx.rt.performed && cx.rt.wants(#{q(f)}) {"
      @fn.lines.concat(code)
      # (An answer with no body, from head, says its kind without a charset and already has the format's.)
      emit "if cx.rt.performed && cx.rt.ctype.contains(\";\") { cx.rt.ctype = #{q("#{Mime[f]}; charset=utf-8")} }"
      emit "}"
      NIL
    end
    def show_template(path, node = nil, **)
      unless @fn.format
        cls = Object.const_get(@fn.cls)
        at = path
        at = cls.ancestors.grep(Class).select { _1.respond_to?(:controller_path) && _1.controller_path }.map { "#{_1.controller_path}/#{path.delete_prefix("#{folder}/")}" }.find { @app.view_names(_1).any? } || path if path.start_with?("#{folder}/")
        names = @app.view_names(at)
        emit "cx.rt.pick([#{names.map { q(_1) }.join(", ")}])" if names.any?
      end
      super
    end
    # request.format.html?: of the first format asked for, whichever the action then answers in.
    def request_format_call(_me, n, _args, _used)
      m = n.name.to_s
      if m == "html?"
        # Mime::Type#html? is true of every kind with "html" in its name: a Turbo Stream is one.
        names = Mime::SET.select { |t| t.symbol && (t.symbol == :html || t.to_s.include?("html")) }.map { _1.symbol.to_s }.uniq
        return V.new("(#{names.map { "cx.rt.asks(#{q(_1)})" }.join(" || ")})", :bool)
      end
      return V.new("cx.rt.asks(#{q(m.chomp("?"))})", :bool) if m.end_with?("?") && Mime::EXTENSION_LOOKUP.key?(m.chomp("?"))
      # request.format.to_s: the kind it names ("text/html"), of the kinds the app has at the start as at the build.
      if %w[to_s to_str].include?(m)
        facts.same(["format_kinds"], "the kinds of answer the app knows")
        out = tmp
        emit "let #{out}: rt.S = rt.S { v: 0 }"
        emit "if cx.rt.asks_all() { #{out} = #{text("*/*")}"
        emit "} else if cx.rt.format_none { #{out} = #{text("")}"
        Facts::Asks.format_kinds(@app).each { |(sym, str)| emit "} else if cx.rt.asks(#{q(sym)}) { #{out} = #{text(str)}" }
        emit "} else { fail cx.rt.elsewhere(#{q("a format of the request that is no kind the app has")}) }"
        return V.new(out, :str)
      end
      super
    end
    def main_for(main)
      mimes = Mime::LOOKUP.select { |_, t| t.symbol }.map { |s, t| "(#{q(s)}, #{q(t.symbol.to_s)})" }
      rules = Facts::Asks.accept_rules(@app)
      facts.same(["accept_rules"], "how Rails reads the Accept header (strict_accept_header, ignore_accept_header)")
      super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.mimes = [#{mimes.join(", ")}]\nr.strict_accept = #{rules[0]}\nr.use_accept = #{!rules[1]}" }
    end
  end
  class Facts
    module Asks
      def self.accept_rules(_app)
        m = ActionDispatch::Http::MimeNegotiation
        [m.respond_to?(:strict_accept_header) ? !!m.strict_accept_header : false, !!ActionDispatch::Request.ignore_accept_header]
      end
      def self.format_kinds(_app) = Mime::SET.select(&:symbol).map { [_1.symbol.to_s, _1.to_s] }.uniq { _1[0] }
    end
  end
  class Compiler
    prepend Streams
  end
end
