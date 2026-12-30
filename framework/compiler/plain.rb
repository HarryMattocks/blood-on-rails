module Bor
  # Everyday things of a page that had no way of their own yet: a template rendered with locals, without a layout or in
  # another format, a text cut at a word, a feed's link, a format whose shape is only known when the program runs, and a
  # column named by a word out of a short list.
  module Plain
    NIL = V.new(".None", :nil).freeze

    # ---------- render, in a controller ----------

    # render :edit, status:, layout: false, locals: { }, formats: :text; render partial: "x". What else it is told is Rails'.
    def page_with(n, name, opts)
      known = %i[status location layout locals formats template action partial]
      nope("render with #{(opts.keys - known).join(", ")}", n) unless (opts.keys - known).empty?
      own = nil
      if opts.key?(:layout)
        own = opts[:layout].lit
        own = own ? "layouts/#{own}" : false unless own == true
        nope("render with a layout that is worked out", n) if own.nil? || (own == false && opts[:layout].lit != false)
        own = nil if own == true
        nope("no layout #{own}", n) if own && @app.view_names(own).empty?
      end
      locals = opts[:locals] ? opts[:locals].lit : {}
      nope("render with locals that are worked out", n) unless locals.is_a?(Hash)
      # Under names of their own, so that what one of them does is done once and in its order.
      locals = locals.transform_values { |v| static?(v) && !(v.parts && v.parts[0] == :list) ? v : settle(v) }.sort_by { _1[0].to_s }.to_h
      was = @fn.format
      if opts[:formats]
        f = opts[:formats].lit
        f = f[0] if f.is_a?(Array) && f.size == 1
        f = f.lit if f.is_a?(V)
        nope("render with formats that are worked out", n) unless f.is_a?(Symbol) || f.is_a?(String)
        nope("render in #{f} inside an answer in #{was}", n) if was && was != f.to_s
        @fn.format = f.to_s
      end
      if opts[:partial]
        nope("render partial: with a template", n) if name || opts[:template] || opts[:action]
        at = opts[:partial].lit
        nope("render of a partial whose name is worked out", n) unless at.is_a?(String)
        dir, base = at.include?("/") ? [File.dirname(at), File.basename(at)] : [view_dir(at), at]
        path = "#{dir}/_#{base}"
        own = false if own.nil?
      else
        a = (name || opts[:template]&.lit || opts[:action]&.lit || (opts.key?(:template) || opts.key?(:action) ? nope("render of a template whose name is worked out", n) : @fn.action)).to_s
        path = a.include?("/") ? a : "#{folder}/#{a}"
      end
      show_template(path, n, own:, locals:)
    ensure
      @fn.format = was if opts[:formats]
    end

    # ---------- text ----------

    # text.truncate(70, separator: " ", omission: "…")
    def str_call(me, n, args, used)
      if n.name == :truncate && args.size == 2 && args[1].is_a?(Prism::KeywordHashNode)
        o = expr(args[1])
        nope("truncate with options that are worked out", n) unless o.type == :options && o.lit.is_a?(Hash) && (o.lit.keys - %i[omission separator]).empty?
        me = held(settle(me))
        nope("truncate of HTML", n) unless me.type == :str
        most = held(need(settle(expr(args[0])), :truncate))
        nope("truncate at #{show(most.type)}", n) unless most.type == :int
        word = ->(k, other) do
          v = o.lit[k] or next from_ruby(other)
          v = settle(v)
          nope("truncate with #{k}: #{show(v.type)}", n) unless v.type == :str
          v
        end
        return hold("cx.rt.truncate_at(#{me.code}, #{most.code}, #{word.(:omission, "...").code}, #{word.(:separator, "").code})?", :str)
      end
      super
    end
    alias sym_call str_call

    # format(shape, name: ...) where the shape is a text of the running program: %{name} and %% are written here, any
    # other sign is Rails'.
    def formatted(f, args, n)
      return super if f.lit.is_a?(String)
      f = held(need(settle(f), :format))
      return V.new(zero(:str), :never) if f.type == :never
      vals = args.map { |a| a.is_a?(Prism::KeywordHashNode) || a.is_a?(Given) ? expr(a) : nope("a format that is worked out", n) }
      nope("a format that is worked out", n) unless f.type == :str && vals.size == 1 && vals[0].type == :options && vals[0].lit.is_a?(Hash) && vals[0].lit.keys.all?(Symbol)
      names = vals[0].lit.map { |k, v| [k.to_s, settle(V.new(nil, :str, nil, [settle(v)]))] }
      nope("a format given nothing", n) if names.empty?
      hold("cx.rt.shaped(#{f.code}, [#{names.map { |k, _| q(k) }.join(", ")}], [#{names.map { |_, v| v.code }.join(", ")}])?", :str)
    end

    # ---------- the text in HTML ----------

    # Nokogiri::HTML5.fragment(title).text, also after `fragment.css(".quiet").each(&:remove)`. What else is asked of
    # the fragment is Rails'.
    def static?(v) = %i[html_part html_found].include?(v.type) || super
    def show(t) = { html_part: "a fragment of HTML", html_found: "elements of a fragment" }[t] || super
    # A value of several kinds that are all texts, as a text.
    def text_of_kinds(v)
      return v unless any?(v.type) && kinds_of(v.type).all? { %i[str safe sym].include?(_1) }
      fan(v) { |x| V.new(x.code, :str) }
    end
    def class_call(me, n, args, used)
      return super unless defined?(Nokogiri::HTML5) && me.type[1] == Nokogiri::HTML5 && n.name == :fragment && args.size == 1 && !n.block
      v = held(text_of_kinds(need(settle(expr(args[0])), :fragment)))
      return v if v.type == :never
      nope("a fragment of #{show(v.type)}", n) unless TEXT.include?(v.type)
      part = V.new(v.code, :html_part, [])
      (@static_at ||= {}.compare_by_identity)[part] = (@scopes || []).dup
      part
    end
    CLASSES = /\A\s*\.[\w-]+(?:\s*,\s*\.[\w-]+)*\s*\z/
    def html_part_call(me, n, args, _used)
      if n.name == :css && args.size == 1 && !n.block
        # The classes are spelled out, or one of two that are.
        a = args[0]
        said = a.is_a?(Prism::IfNode) ? [a.statements, a.subsequent.is_a?(Prism::ElseNode) ? a.subsequent.statements : nil].map { _1&.body&.size == 1 ? _1.body[0] : nil } : [a]
        nope("elements found by more than their classes", n) unless said.all? { _1.is_a?(Prism::StringNode) && CLASSES.match?(_1.unescaped) }
        return V.new(nil, :html_found, [me, held(settle(expr(a)))])
      end
      return nil unless %i[text content inner_text].include?(n.name) && args.empty?
      return hold("cx.rt.html_text(#{me.code}, false)?", :str) if me.lit.empty?
      hold("cx.rt.html_text_without(#{me.code}, [#{me.lit.map(&:code).join(", ")}])?", :str)
    end
    def html_found_call(me, n, args, _used)
      return nil unless n.name == :each && args.empty? && n.block.is_a?(Prism::BlockArgumentNode) && n.block.expression.is_a?(Prism::SymbolNode) && %w[remove unlink].include?(n.block.expression.unescaped)
      part, classes = me.lit
      nope("a fragment changed on one path only", n) unless on_the_path?(part) && @static_at[part] == (@scopes || [])
      part.lit << classes
      NIL
    end

    # ---------- a column named by a word ----------

    # self[:"hide_#{part}"], where the part is known.
    def obj_call(me, n, args, used)
      if %i[[] read_attribute].include?(n.name) && args.size == 1 && (args[0].is_a?(Prism::InterpolatedSymbolNode) || args[0].is_a?(Prism::InterpolatedStringNode))
        name = known_text(expr(args[0])) or nope("a column whose name is worked out", n)
        args = [given(from_ruby(name.to_sym), n)]
        return super(me, Hashes::Rewritten.new(n, args, nil, n.name), args, used)
      end
      super
    end
    def static_map(me, n)
      vs = me.parts && me.parts[0] == :list && me.parts[1]
      return super unless %i[select filter reject].include?(n.name) && vs && vs.size.between?(1, 12) && vs.all? { _1.lit.is_a?(Symbol) || _1.lit.is_a?(String) } && vs.map(&:type).uniq.size == 1 && names_methods?(n.block)
      out = new_list(vs[0].type)
      blk = blk_of(n.block)
      vs.each do |v|
        t = truth(call_block(blk, [v]))
        emit "if #{n.name == :reject ? "!(#{t})" : t} { #{slot(arrays(v.type), out)}.push(#{settle(v).code}) }"
      end
      out
    end

    # ---------- a feed's link ----------

    # auto_discovery_link_tag(:rss, address, title: "..."), with its options in the order Rails writes them.
    def do_auto_discovery_link_tag(n, args)
      kind = args[0] ? expr(args[0]).lit : :rss
      nope("auto_discovery_link_tag of a kind that is worked out", n) unless kind.is_a?(Symbol) && args.size.between?(2, 3)
      o = args[2] ? expr(args[2]).lit : {}
      nope("auto_discovery_link_tag with options that are worked out", n) unless o.is_a?(Hash) && (o.keys - %i[rel type title]).empty?
      to = expr(args[1])
      nope("auto_discovery_link_tag to #{show(to.type)}", n) unless TEXT.include?(to.type)
      type = Mime[kind]
      capture do
        page "<link"
        attr("rel", o[:rel] || from_ruby("alternate"))
        attr("type", o[:type] || from_ruby((type || nope("a feed of #{kind}", n)).to_s))
        attr("title", o[:title] || from_ruby(kind.to_s.upcase))
        attr("href", to)
        page " />"
      end
    end
    TEXT = %i[str safe]
  end
  class Compiler
    prepend Plain
  end
end
