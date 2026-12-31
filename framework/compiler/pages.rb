module Bor
  # What a page and its helpers ask of Action View besides the tags: blocks that give their content either by
  # writing or by their value, the locals a partial names, what was rendered so far, and joining what is HTML with
  # what is not.
  module Pages
    NIL = V.new(".None", :nil).freeze

    # The content of a block given to a helper, as `capture` takes it: what the block wrote, or, when it wrote
    # nothing, the text it gave back.
    def block_content(block, args = [])
      at = tmp
      emit "let #{at} = cx.rt.out.len()"
      block = blk_of(block) unless block.is_a?(Blk)
      # `&block` of a helper that was given none (a frame that is filled later): nothing is inside.
      return if block.nil?
      v = settle(call_block(block, args))
      # A block that wrote only blank space counts as having written nothing (capture asks `presence`): what it
      # wrote is taken back, and what it is worth stands in its place. A block of a page that ends in a piece of
      # the page's own text is worth that piece.
      last = block.node.respond_to?(:body) && block.node.body.is_a?(Prism::StatementsNode) ? block.node.body.body.last : nil
      if last.is_a?(Prism::CallNode) && last.name == :__t && last.receiver.nil?
        emit "if cx.rt.out_blank(#{at}) {"
        page(last.arguments.arguments[0].unescaped)
        emit "}"
        return
      end
      strs = !%i[nil never].include?(v.type) && (kinds_of(v.type) & %i[str safe]).any?
      emit "if cx.rt.out_blank(#{at}) {"
      (any?(v.type) ? fan(v, effect: true) { |x| write(x) if %i[str safe].include?(x.type); NIL } : write(v)) if strs
      emit "}"
    end

    # A tag's option that is a list or a hash, as Rails writes it: `class:` takes what is there and true, any other a
    # list joined by spaces; inside data: such a value is JSON.
    def attrs(opts)
      return super unless opts.is_a?(Hash)
      # A picture's srcset given as a hash is a text of addresses and sizes.
      opts = opts.to_h { |k, v| [k, @picture && k.to_s == "srcset" && v.is_a?(V) && !%i[str safe nil].include?(v.type) ? srcset_text(v) : v] } if @picture && opts.keys.any? { _1.to_s == "srcset" }
      plain = opts.reject { |k, v| k.to_s == "class" && v.is_a?(V) && v.type == :options }
      return super if plain.size == opts.size
      # In the order they were given.
      opts.each { |k, v| plain.key?(k) ? super({ k => v }) : attr("class", v) }
    end
    # data: and aria: given a hash of the program: one attribute for each pair, as Rails writes them. A value that is
    # nil is left out; one that is not a text is written as JSON writes it.
    def hash_attrs(prefix, h)
      h = held(settle(h))
      nope("#{prefix}: a hash with keys that are #{show(h.type[1])}") unless (kinds_of(h.type[1]) - %i[sym str]).empty?
      return if void?(h.type[2])
      walk(h) do |k, v|
        k = held(settle(V.new(nil, :str, nil, [any?(k.type) ? fan(k) { |x| V.new(x.code, :str) } : V.new(k.code, :str)])))
        one = ->(x) do
          next if x.type == :nil
          nested = hash?(x.type) || arr?(x.type) || tup?(x.type)
          nope("#{prefix}: a hash that holds #{show(x.type)}") unless nested || %i[str sym safe int bool].include?(x.type)
          # A hash or list inside is what JSON makes of it.
          inner = nested ? capture { json(x) } : nil
          page " #{prefix}-"
          write(V.new("cx.rt.tr(#{k.code}, #{text("_")}, #{text("-")})", :str))
          page "=\""
          write(inner ? V.new(inner.code, :str) : x.type == :bool ? V.new(nil, :str, nil, [x]) : x.type == :safe ? V.new(x.code, :str) : x)
          page "\""
        end
        v = real(v)
        if any?(v.type) then fan(v, effect: true) { |y| one.(y); NIL }
        elsif opt?(v.type) then some(held(v)) { |y| one.(y) }
        else one.(v) end
      end
    end
    # ---------- more tags ----------

    # content_tag(name, ...) with a name known only when the page is asked for: a plain name is written as it is.
    def write_tag_content_tag(n, args, block)
      name = expr(args[0])
      return super if name.lit
      name = settle(need(name, :to_s))
      name = settle(fan(name) { |x| %i[str sym].include?(x.type) ? V.new(x.code, :str) : nope("content_tag named by #{show(x.type)}", n) }) if any?(name.type)
      nope("content_tag named by #{show(name.type)}", n) unless %i[str sym].include?(name.type)
      name = held(V.new(name.code, :str))
      emit "cx.rt.tag_name(#{name.code})?"
      o = options_of(args[1..])
      inner = args[1] && !args[1].is_a?(Prism::KeywordHashNode) ? args[1] : nil
      page "<"
      emit "cx.rt.raw(#{name.code})"
      attrs(o)
      page ">"
      if inner then write_node(inner) elsif block then block_content(block) end
      page "</"
      emit "cx.rt.raw(#{name.code})"
      page ">"
    end
    # By the C library of the machine, as Ruby's own.
    LOGS = %i[log10 log2 log].freeze
    # button_to(..., params: { a: 1 }): each as a hidden field after the token, as Rails puts them.
    def write_tag_button_to(n, args, block)
      o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
      params = o[:params] or return super
      rest = Given.new(V.new(nil, :options, o.except(:params)), args.last.location)
      return super(n, [*args[0..-2], rest], block) if params.type == :nil
      # A hash that is there or not (`params: ({ a: 1 } if x)`), or one of the running program.
      t = bare(real_type(params))
      late = params.type != :options && hash?(t) && %i[str sym].include?(t[1]) && %i[str sym safe int bool].include?(bare(t[2]))
      nope("button_to with params that are #{show(params.type)}", n) unless late || (params.type == :options && params.lit.values.none? { _1.type == :options || maybe(_1) })
      @button_params = late ? held(settle(real(params))) : params.lit
      super(n, [*args[0..-2], rest], block)
    ensure
      @button_params = nil
    end
    def options_of(args) = args.last.is_a?(Given) && args.last.v.type == :options ? args.last.v.lit.dup : super
    def button_extras
      bare = ActionView::Base.remove_hidden_field_autocomplete
      facts.same(["hidden"], "whether hidden fields say autocomplete")
      if @button_params.is_a?(V)
        field = lambda do |k, v|
          page "<input type=\"hidden\""
          attr("name", V.new(settle(k).code, :str))
          attr("value", settle(v).then { |x| %i[int bool].include?(x.type) ? V.new(nil, :str, nil, [x]) : x })
          page(bare ? " />" : " autocomplete=\"off\" />")
        end
        whole = @button_params
        write = lambda do |h|
          # Rails puts them in the order of their names.
          emit "if #{hkeys(h)}.len() > 1 { fail cx.rt.elsewhere(\"button_to with several params that are known when the page runs\") }"
          walk(h) { |k, v| field.(k, v) }
        end
        return opt?(whole.type) ? some(whole) { |h| write.(h) } : write.(whole)
      end
      (@button_params || {}).sort_by { |k, _| k.to_s }.each do |k, v|
        page "<input type=\"hidden\" name=\"#{ERB::Util.html_escape(k.to_s)}\""
        attr("value", settle(v).then { |x| %i[int bool].include?(x.type) ? V.new(nil, :str, nil, [x]) : x })
        page(bare ? " />" : " autocomplete=\"off\" />")
      end
    end
    # form.button "Send", class: "x" and form.button(type: "submit") { ... }: a button named `button` that sends the form.
    def form_field(form, n, args, block)
      return super unless n.name == :button
      o = options_of(args)
      label = args[0] && !args[0].is_a?(Prism::KeywordHashNode) && !args[0].is_a?(Given) ? args[0] : nil
      nope("form.button with neither a text nor a block", n) unless label || block
      nope("form.button named by a symbol", n) if label.is_a?(Prism::SymbolNode)
      nope("form.button with formaction", n) if o.key?(:formaction)
      page "<button"
      attrs({ name: o[:name] || from_ruby("button"), type: o[:type] || from_ruby("submit"), **o.except(:name, :type) })
      page ">"
      block ? block_content(block, label ? [expr(label)] : []) : write_node(label)
      page "</button>"
    end

    # dom_id of a record that is one of several models: each kind has its own name. Of nothing, Rails raises.
    def dom_id_of(r, prefix)
      r = real(r)
      return super unless any?(bare(r.type)) || (opt?(r.type) && any?(r.type[1]))
      up = method(:dom_id_of).super_method
      fan(r) { |x| x.type == :nil ? need(x, :to_key) : up.call(x, prefix) }
    end

    # ---------- words ----------

    # What Active Support makes of a word, for a text known only when the page is asked for: its own steps, written
    # as Ruby and compiled like the app's. Only where the app has taught the inflector nothing of its own.
    WORDED = {
      humanize: 'w.tr("_", " ").lstrip.delete_suffix(" id").gsub(/([a-z\\d]+)/i) { |m| m.downcase }.sub(/\\A\\w/) { |m| m.upcase }',
      titleize: 'w.underscore.tr("_", " ").lstrip.delete_suffix(" id").gsub(/([a-z\\d]+)/i) { |m| m.downcase }.sub(/\\A\\w/) { |m| m.upcase }.gsub(/\\b(?<!\\w[\'\u2019`()])[a-z]/) { |m| m.capitalize }',
    }
    def more_text(me, n, args, used)
      return super unless WORDED.key?(n.name) && args.empty? && me.lit.nil? && @fn.kind != :middleware
      i = ActiveSupport::Inflector.inflections
      nope("#{n.name} where the app has words of its own for it", n) unless i.humans.empty? && i.acronyms.empty?
      node = (@worded ||= {})[n.name] ||= Prism.parse(WORDED[n.name]).value.statements.body[0]
      scope({ w: held(V.new(settle(me).code, :str)) }) { expr(node) }
    end

    # number_to_rounded(1.795, precision: 2): the number as Ruby writes it, rounded half up as a decimal.
    def rounded_number(n, args)
      vals, o = arguments(args)
      nope("number_to_rounded with #{(o.keys - [:precision]).join(", ")}", n) unless vals.size == 1 && (o.keys - [:precision]).empty?
      x = held(need(settle(vals[0]), :to_d))
      nope("number_to_rounded(#{show(x.type)})", n) unless %i[int float].include?(x.type)
      by_lang do
        f = I18n.t(:"number.format", locale: t_lang, default: {}).merge(I18n.t(:"number.precision.format", locale: t_lang, default: {}))
        nope("number_to_rounded in a language that groups digits or leaves out zeros", n) unless f[:delimiter].to_s.empty? && !f[:significant] && !f[:strip_insignificant_zeros]
        digits = o[:precision] ? need(settle(o[:precision]), :to_i) : from_ruby(f.fetch(:precision, 3))
        nope("precision: #{show(digits.type)}", n) unless digits.type == :int
        hold("cx.rt.rounded(#{coerce(x, :float).code}, #{digits.code}, #{text(f.fetch(:separator, ".").to_s)})?", :str)
      end
    end
    def do_number_with_precision(n, args) = rounded_number(n, args)

    # ---------- pictures ----------

    # The address of a picture named when the page is asked for: a whole address stands as it is; any other name is
    # looked up among the app's own files, which are all known now. A name that is none of them is Rails' to refuse.
    def picture_table
      h = ActionController::Base.helpers
      facts.same(["pictures"], "the app's own files and their addresses")
      @picture_table ||= Rails.application.assets.load_path.assets.to_h { |a| [a.logical_path.to_s, h.path_to_image(a.logical_path.to_s)] }
      to_hash(from_ruby(@picture_table))
    end
    def picture_address(v)
      v = held(need(settle(v), :to_str))
      # One name of several kinds: a text among them is looked up, and with anything else Rails says what is wrong.
      return fan(v) { |x| picture_address(x) } if any?(v.type)
      v = held(coerce(v, :str)) if json?(v.type)
      nope("a picture named by #{show(v.type)}") unless %i[str safe].include?(v.type)
      v = V.new(v.code, :str)
      out = tmp
      emit "let #{out}: rt.S = #{v.code}"
      code, found = lines { @fn.depth += 1; r = hash_get(picture_table, v); @fn.depth -= 1; r }
      emit "if !(cx.rt.begins_with(#{v.code}, \"/\") || cx.rt.begins_with(#{v.code}, \"http://\") || cx.rt.begins_with(#{v.code}, \"https://\")) {"
      @fn.lines.concat(code)
      emit "#{out} = #{found.code} ?? fail cx.rt.elsewhere(\"a picture that is none of the app's files\")"
      emit "}"
      V.new(out, :str)
    end
    # image_tag(srcset: { "a.png" => "1x", "b.png" => "2x" }): each address and its size, with commas between.
    def srcset_text(v)
      v = real(v)
      t = v.type
      return v if %i[str safe nil].include?(t)
      if hash?(t)
        return from_ruby("") if void?(t[1])
        list = new_list(:str)
        walk(held(v)) do |k, size|
          k = need(k, :to_str)
          push(list, settle(V.new(nil, :str, nil, [picture_address(k), " ", settle(size)])))
        end
        return asked(list, Prism.parse("x").value.statements.body[0], :join, from_ruby(", "))
      end
      nope("srcset: #{show(t)}") unless opt?(t) || any?(t)
      out = tmp
      emit "let #{out}: Option<rt.S> = .None"
      each = ->(x) { r = srcset_text(x); emit "#{out} = #{coerce(settle(r), [:opt, :str]).code}" unless r.type == :nil }
      opt?(t) ? some(held(v)) { |x| each.(x) } : fan(held(v), effect: true) { |x| each.(x); NIL }
      V.new(out, [:opt, :str])
    end
    def image_from(v, o)
      v = need(settle(v), :to_str)
      return super unless %i[str safe].include?(v.type)
      src = picture_address(v)
      @picture = true
      page "<img"
      attrs(o)
      attr("src", src)
      page " />"
    ensure
      @picture = false
    end
    def write_tag_image_tag(n, args, b)
      @picture = true
      super
    ensure
      @picture = false
    end

    def attr(name, v, data: false)
      return super(name, srcset_text(v)) if @picture && name == "srcset" && v.is_a?(V) && !%i[str safe nil].include?(v.type)
      # A value that is one of several kinds, a hash among them: each kind as it is written.
      if v.is_a?(V) && !v.parts && any?(v.type) && kinds_of(v.type).any? { hash?(_1) }
        return fan(held(settle(v)), effect: true) { |x| attr(name, x, data:) unless x.type == :nil; NIL }
      end
      # Under data: a hash or list is what JSON makes of it.
      if data && v.is_a?(V) && !v.parts && (hash?(v.type) || (opt?(v.type) && hash?(v.type[1])))
        return some(held(settle(v))) { |h| attr(name, h, data:) } if opt?(v.type)
        s = capture { json(v) }
        page " #{name}=\""
        write(V.new(s.code, :str))
        return page "\""
      end
      if %w[data aria].include?(name) && v.is_a?(V) && !v.parts && (hash?(v.type) || (opt?(v.type) && hash?(v.type[1])))
        return opt?(v.type) ? some(held(settle(v))) { |h| hash_attrs(name, h) } : hash_attrs(name, v)
      end
      return super unless v.is_a?(V) && (v.type == :options || (v.parts && v.parts[0] == :list) || arr?(v.type) || tup?(v.type) || (any?(v.type) && kinds_of(v.type).any? { arr?(_1) || tup?(_1) }))
      if data
        s = capture { json(real(v)) }
        page " #{name}=\""
        write(V.new(s.code, :str))
        return page "\""
      end
      nope("#{name}: {...} on a tag") if v.type == :options && name != "class"
      v = real(v) unless v.type == :options || (v.parts && v.parts[1].none? { static?(_1) && !_1.parts && _1.type != :options })
      v = held(v) unless v.parts || v.type == :options
      page " #{name}=\""
      first = tmp
      emit "let #{first} = true"
      word = ->(x, always) do
        x = real(x)
        next walk(x) { |y| word.(y, always) } if arr?(x.type) && x.type[1] != :nil
        next spread(x, 0).each { word.(_1, always) } if tup?(x.type)
        next if arr?(x.type)
        next fan(x, effect: true) { |y| word.(y, always); NIL } if any?(x.type)
        next if x.type == :nil && !always
        c = always || %i[int float].include?(x.type) ? nil : "!(#{blank(x)})"
        emit "if #{c} {" if c
        emit "if #{first} { #{first} = false } else { cx.rt.lit(\" \") }"
        write(x.type == :safe ? V.new(x.code, :str) : x.type == :bool ? V.new(nil, :str, nil, [x]) : x) unless x.type == :nil
        emit "}" if c
      end
      if v.type == :options
        v.lit.each { |k, x| c = truth(settle(x)); next if c == "false" || k.to_s.empty?; emit "if #{c} {"; word.(from_ruby(k.to_s), true); emit "}" }
      elsif v.parts then v.parts[1].each { |x| x.type == :options ? x.lit.each { |k, y| c = truth(settle(y)); next if c == "false"; emit "if #{c} {"; word.(from_ruby(k.to_s), true); emit "}" } : word.(x, name != "class") }
      else word.(v, name != "class") end
      page "\""
    end

    # ---------- a partial's own locals ----------

    # `<%# locals: (title:, back: nil) -%>`: the partial takes these and no others, as a method takes its keywords.
    def strict_locals(v)
      @strict ||= {}
      return @strict[v.file] if @strict.key?(v.file)
      @strict[v.file] = begin
        src = File.read(@app.path(v.file)) rescue ""
        m = src.match(/<%#\s*locals:\s*\((.*?)\)\s*-?%>/m)
        m ? (Prism.parse("def x(#{m[1]}); end").value.statements.body[0].parameters || :none) : false
      end
    end
    def template(path, format, locals = {}, cls = @fn.raw_cls)
      v = @app.view(path, format) or nope("no template #{path}.#{format}")
      ps = strict_locals(v)
      if ps
        keys = ps == :none ? [] : ps.keywords
        nope("a partial whose locals are not all named ones (#{v.file})") if ps != :none && (ps.requireds.any? || ps.optionals.any? || ps.rest || (ps.keyword_rest && !(ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && ps.keyword_rest.name.nil?)))
        # `**`: whatever else it is given is not looked at.
        if ps != :none && ps.keyword_rest then locals = locals.slice(*(locals.keys & keys.map(&:name))) end
        (locals.keys - keys.map(&:name)).each { nope("unknown local: :#{_1} for #{v.file}") }
        keys.grep(Prism::RequiredKeywordParameterNode).each { nope("missing local: :#{_1.name} for #{v.file}") unless locals.key?(_1.name) }
      end
      # What only the compiler can hold cannot be handed to a function: such a partial is written out in place.
      types = locals.transform_values { |x| static?(x) && !(x.parts && x.parts[0] == :list) ? nope("a local that is #{show(x.type)}, for #{v.file}") : x.type }
      # A partial given a symbol or true is compiled for it, up to eight of them, as a method is.
      lits = locals.filter_map { |k, x| [k, x.lit] if !x.parts && !opt?(x.type) && (x.lit.is_a?(Symbol) || x.lit == true || x.lit == false) }.to_h
      given = ((@literal_views ||= {})[path] ||= {})
      lits = {} unless given.key?(lits) || given.size < 8
      given[lits] = true
      key = shared_key([:view, path, format, types, lits], cls, @fn.raw_action)
      name = "v_#{path.gsub(/\W/, "_")}_#{format}_#{fn_id(key)}"
      unless @fns.key?(key)
        function(key, name, args: types, file: v.file, cls:, format:, kind: :view, mod: Object.const_get(cls), action: @fn.raw_action) do
          @fn.given = types.keys
          lits.each { |k, l| x = @fn.vars[k]; @fn.vars[k] = V.new(x.code, x.type, l) if x }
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
          @fn.tree = v.ast
          v.kind == :jbuilder ? jbuilder(v.ast) : body(v.ast)
          NIL
        end
        @fns[key] = quiet(@fns[key])
      end
      name
    end

    # ---------- render ----------

    # render "dir/#{name}": the partials it may name are all known, so the name picks one when the program runs. A name
    # that is no partial is an error in Rails, which then answers.
    # render layout: "x" do ... end: the partial is written out here, and its yield is the block.
    # The partials a name that is put together while the program runs may mean.
    def partials_like(first, n)
      shape = first.parts ? Regexp.new("\\A" + first.parts.map { _1.is_a?(String) ? Regexp.escape(_1) : "[^/]+" }.join + "\\z") : nope("render of a name that is wholly worked out", n)
      nope("render of a name with no fixed folder", n) unless first.parts.any? { _1.is_a?(String) && _1.match?(/\w/) && _1.include?("/") }
      format = @fn.format || "html"
      # Not the same partial in another language (_terms.fr.html.erb): which of those is used is Rails' to say, by the page's language.
      names = @app.views.keys.filter_map { |path, f| next unless f == format && File.basename(path).start_with?("_") && !File.basename(path).include?("."); nm = "#{File.dirname(path)}/#{File.basename(path)[1..]}"; nm if nm.match?(shape) }.uniq.sort
      nope("render of #{first.parts.map { _1.is_a?(String) ? _1 : "..." }.join}: no such partial", n) if names.empty?
      nope("render of one of #{names.size} partials", n) if names.size > 200
      names
    end
    def write_tag_render(n, args, block)
      o = (args.last.is_a?(Prism::KeywordHashNode) && expr(args.last).lit) || {}
      if o[:layout] && block && args.size == 1
        name = o[:layout].lit or nope("render layout: with a name that is worked out", n)
        return partial_here(name.to_s, o[:locals] ? o[:locals].lit : {}, blk_of(block))
      end
      first = args[0].is_a?(Prism::KeywordHashNode) ? nil : expr(args[0])
      return super unless first && first.type == :str && first.lit.nil?
      names = partials_like(first, n)
      s = held(settle(first))
      locals = o[:locals] ? o[:locals].lit : o.except(:partial)
      names.each_with_index do |nm, i|
        emit "#{"} else " if i.positive?}if cx.rt.same(#{s.code}, #{text(nm)}) {"
        # One that takes other locals, or cannot be compiled, is Rails' when it is the one asked for.
        code, = lines { or_rails(n) { partial(nm, locals); NIL } }
        @fn.lines.concat(code)
      end
      emit "} else { fail cx.rt.elsewhere(#{q("a partial that is not there (#{@fn.file})")}) }"
    end
    # A partial written out where it is rendered, so that it can yield to a block.
    def partial_here(name, locals, blk)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      format = @fn.format || "html"
      v = @app.view("#{dir}/_#{base}", format) or nope("no template #{dir}/_#{base}.#{format}")
      ps = strict_locals(v)
      if ps
        keys = ps == :none ? [] : ps.keywords
        # `**options`: whatever else it is given, by that name.
        more = ps != :none && ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && ps.keyword_rest.name
        if more
          rest = V.new(nil, :options, locals.except(*keys.map(&:name)))
          locals = locals.slice(*keys.map(&:name)).merge(more => rest)
        end
        (locals.keys - keys.map(&:name) - [more]).each { nope("unknown local: :#{_1} for #{v.file}") }
        keys.grep(Prism::RequiredKeywordParameterNode).each { nope("missing local: :#{_1.name} for #{v.file}") unless locals.key?(_1.name) }
      end
      @fn.frames += 1
      vars = locals.to_h { |k, x| [k, static?(x) || x.parts || !x.lit.nil? ? x : held(settle(x))] }
      ctx = { vars:, file: v.file, prefix: "#{@fn.prefix}p#{@fn.frames}_", ret: nil, blk: blk || :none, def_node: nil, tree: v.ast }
      with_ctx(ctx) do
        locals.each_key { bind_name(_1) } unless @fn.kind == :middleware
        was, @fn.given = @fn.given, locals.keys
        if ps && ps != :none
          ps.keywords.grep(Prism::OptionalKeywordParameterNode).each { |o| @fn.vars[o.name] = expr(o.value).then { |x| static?(x) || x.type == :nil || !x.lit.nil? ? x : held(settle(x)) } unless locals.key?(o.name) }
        end
        body(v.ast)
        @fn.given = was
      end
      NIL
    end

    # ---------- the routes of a mounted engine ----------

    # `mount Engine => "/at", as: "name"`: `name.x_path` is the engine's own route x under /at.
    def engines
      @engines ||= Rails.application.routes.routes.filter_map { |r|
        e = r.app.respond_to?(:app) ? r.app.app : nil
        [r.name.to_s, [e, r.path.spec.to_s.delete_suffix("(.:format)")]] if r.name && e.is_a?(Class) && e < Rails::Engine
      }.to_h
    end
    def engine_call(me, n, args, _used)
      m = n.name.to_s.match(/\A(\w+)_(path|url)\z/) or return nil
      engine, at = engines.fetch(me.type[1])
      jr = engine.routes.routes.find { _1.name == m[1] } or nope("#{me.type[1]} has no route #{m[1]}", n)
      @app.send(:route, jr)
      r = @app.instance_variable_get(:@order).pop
      vals, opts = arguments(args)
      late = vals.pop if vals.any? && hash?(vals.last.type)
      v = link_for(r, vals, late ? opts.merge("\0late": late) : opts.dup, full: m[2] == "url")
      parts = v.parts.dup
      at = at.chomp("/")
      # The engine's own address for its root is "/": under a mount point that is the mount point itself.
      parts.insert(m[2] == "url" ? 1 : 0, at) unless at.empty?
      V.new(nil, :str, nil, squeeze(parts))
    end

    # The function behind `here`: for each route its controller, the controller's short name, the action, the pattern.
    def here_function
      return [] unless @asks_here
      rows = @app.routes.each_with_index.filter_map do |r, i|
        k = Object.const_get("#{r.controller.camelize}Controller") rescue next
        "#{i} => { if what == 0 { #{text(r.controller)} } else if what == 1 { #{text(k.controller_name)} } else if what == 2 { #{text(r.action.to_s)} } else { #{text(r.journey.path.spec.to_s)} } }"
      end
      ["fn page_here(mut cx: Cx, what: i64) -> rt.S fails { rt.Raise } {", "match cx.rt.own {", *rows.map { "#{_1}," }, "_ => { fail cx.rt.elsewhere(\"a page whose route is not known\") }", "}", "}"]
    end

    # ---------- the address of the page itself ----------

    # `url_for(only_path: false, host: ...)`: the page's own address. Rails makes it from the route that answers and
    # from what the address gave for its parts; which route and which parts is asked of Rails while building.
    # More options are its query; with `late`, so is what a hash of the program holds.
    URL_WORDS = %i[controller action format anchor trailing_slash params path_params script_name original_script_name relative_url_root use_route routing_type user password subdomain domain tld_length _recall]
    def page_address(n, opts, late = nil)
      opts = opts.dup
      only = opts.delete(:only_path)
      nope("url_for with only_path worked out", n) unless only.nil? || [true, false].include?(only.lit)
      base = %i[host protocol port].select { opts.key?(_1) }.to_h { [_1, opts.delete(_1)] }
      rs = routes_here
      nope("url_for on a page with no route", n) if rs.empty?
      nope("url_for with #{(opts.keys & URL_WORDS).join(", ")}", n) if (opts.keys & URL_WORDS).any?
      # A name that is part of an address of this page may lead to another route.
      parts = @app.routes.select { |r| rs.any? { r.controller == _1.controller && r.action == _1.action } }.flat_map { _1.journey.parts.map(&:to_s) }.uniq
      nope("url_for with #{(opts.keys.map(&:to_s) & parts).join(", ")}", n) if (opts.keys.map(&:to_s) & parts).any?
      if late && parts.any?
        late = held(late)
        walk(late) { |k, _| k = settle(k); nope("url_for with a hash named by #{show(k.type)}", n) unless %i[str sym].include?(k.type); emit "if #{parts.map { "cx.rt.reads(#{k.code}, #{q(_1)})" }.join(" || ")} { fail cx.rt.elsewhere(\"url_for given a part of the address\") }" }
      end
      more = late ? opts.merge("\0late": late) : opts
      made = lambda do |r|
        vals = r.journey.required_parts.to_h { |k| [k, need(expr(Prism.parse("params[:#{k}]").value.statements.body[0]), :to_param)] }
        next link_for(r, [], vals.merge(more), full: false) if only.nil? || only.lit
        next link_for(r, [], vals.merge(more), full: true) if base.empty?
        V.new(nil, :str, nil, [link_base(base), link_for(r, [], vals.merge(more), full: false)])
      end
      # Which route Rails writes the address with, for each route that may have brought the request here.
      picks = rs.map { |r| [r, page_route(r)] }
      nope("url_for: Rails finds no route for the page", n) if picks.none? { _2 }
      return made.(picks[0][1]) if picks.map { _2 }.uniq.size == 1 && rs.size == @app.routes.count { _1.controller == rs[0].controller && _1.action == rs[0].action }
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      picks.each_with_index do |(r, to), i|
        emit "#{"} else " if i > 0}if cx.rt.own == #{@app.routes.index { _1.equal?(r) }} {"
        if to
          code, v = lines { @fn.depth += 1; x = settle(made.(to)); @fn.depth -= 1; x }
          @fn.lines.concat(code)
          emit "#{out} = #{v.code}"
        else emit "fail cx.rt.elsewhere(\"url_for where Rails finds no route for the page\")" end
      end
      emit "} else { fail cx.rt.elsewhere(\"url_for on a page whose route is not known\") }"
      V.new(out, :str)
    end
    # The route Rails picks for a page's own address when `r` answered: the first that fits the action and the parts
    # the address gave. It is asked of Rails with marks for the parts, and must give them all back.
    def page_route(r)
      # A value for each name that its rule in the routes takes.
      mark = lambda do |k|
        re = r.needs[k] or next "bor0#{k}0bor"
        next re.to_s unless re.is_a?(Regexp)
        ["bor0#{k}0bor", *re.source.scan(/[\w-]+/), "7", "2024", "2024-25", "a", "ab", "a-b", "a-v-b", "abc.d"].find { |x| Regexp.new("\\A(?:#{re.source})\\z", re.options).match?(x) } || (return nil)
      end
      # What the route itself says of a part (`defaults: { kind: "news" }`) is as good as asked for.
      recall = r.journey.defaults.merge(controller: r.controller, action: r.action).merge(r.journey.required_parts.to_h { [_1, mark.(_1)] })
      got = Rails.application.routes.formatter.generate(nil, recall.slice(:controller, :action, :id), recall)
      return nil unless got.is_a?(ActionDispatch::Journey::Formatter::RouteWithParams)
      j = got.instance_variable_get(:@route)
      to = @app.routes.find { _1.journey.equal?(j) } or return nil
      return nil unless (j.required_parts - r.journey.required_parts).empty? && got.path(nil) == j.format(recall.slice(*j.required_parts))
      to
    rescue ActionController::UrlGenerationError
      nil
    end
    # `current_page?("/address")`.
    def page_here(n, args)
      nope("current_page? with options", n) unless args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode)
      a = settle(expr(args[0]))
      # Without an address Rails asks whether the page is the one url_for gives for itself.
      if a.type == :nil || (opt?(a.type) && %i[str safe].include?(a.type[1]))
        r = tmp
        emit "let #{r} = false"
        own = -> { emit "#{r} = cx.rt.current_page(#{settle(page_address(n, {})).code})" }
        # Only a GET or HEAD is on any page at all: Rails says no before it looks for the address.
        if routes_here.none? { _1.verb.to_s.match?(/GET|HEAD/i) || _1.verb.to_s.empty? } then own = -> {} end
        a.type == :nil ? own.call : some(held(a), own) { |x| emit "#{r} = cx.rt.current_page(#{x.code})" }
        return V.new(r, :bool)
      end
      nope("current_page?(#{show(a.type)})", n) unless %i[str safe].include?(a.type)
      hold("cx.rt.current_page(#{a.code})", :bool)
    end
    # The route's own pattern, as `request.route_uri_pattern` has it.
    def route_pattern(n)
      return here(:pattern) if view?
      rs = routes_here
      specs = rs.map { _1.journey.path.spec.to_s }
      return from_ruby(specs[0]) if specs.uniq.size == 1
      nope("route_uri_pattern on a page with no route", n) if rs.empty?
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      rs.each_with_index { |r, i| emit "#{"} else " if i > 0}if cx.rt.own == #{@app.routes.index { _1.equal?(r) }} { #{out} = #{text(specs[i])}" }
      emit "} else { fail cx.rt.elsewhere(\"route_uri_pattern on a page whose route is not known\") }"
      V.new(out, :str)
    end

    # ---------- how long ago ----------

    DISTANCES = %w[less_than_x_seconds half_a_minute less_than_x_minutes x_minutes about_x_hours x_days about_x_months x_months about_x_years over_x_years almost_x_years]
    # A moment for distance_of_time_in_words, and the clock of its own zone, both in microseconds. A plain Time and a
    # date are on the clock of the server, which is UTC here as everywhere in a compiled program.
    def moment_and_wall(v, n)
      v = settle(need(v, :to_time))
      case v.type
      when :ztime then v = held(v); [moment(v), wall(v)]
      when :time then v = held(v); [v, v]
      when :date then v = hold("(#{v.code} * 86_400_000_000)", :time); [v, v]
      when :int then v = hold("(#{v.code} * 1_000_000)", :time); [v, v]
      else nope("how long ago #{show(v.type)} was", n) end
    end
    # distance_of_time_in_words(from, to, include_seconds: true), time_ago_in_words(from): Rails' own steps decide
    # which text and which number (runtime/ruby.blood); the text is the app's, in the page's language.
    def time_distance(n, from, to, opts)
      nope("#{n.name} with #{(opts.keys - [:include_seconds]).join(", ")}", n) unless (opts.keys - [:include_seconds]).empty?
      secs = opts[:include_seconds] ? settle(opts[:include_seconds]) : from_ruby(false)
      nope("include_seconds: #{show(secs.type)}", n) unless secs.type == :bool
      a, aw = moment_and_wall(from, n)
      b, bw = moment_and_wall(to, n)
      d = hold("rt.time_distance(#{a.code}, #{aw.code}, #{b.code}, #{bw.code}, #{secs.code})", :int)
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      DISTANCES.each_with_index do |key, i|
        code, v = lines { settle(one_text(n, "datetime.distance_in_words.#{key}", key == "half_a_minute" ? {} : { count: V.new("(#{d.code} % 1_000_000_000)", :int) }, nil, false)) }
        emit "#{"} else " if i.positive?}if #{d.code} / 1_000_000_000 == #{i} {"
        @fn.lines.concat(code)
        emit "#{out} = #{v.code}"
      end
      emit "}"
      V.new(out, :str)
    end
    def do_distance_of_time_in_words(n, args)
      vals, opts = arguments(args)
      opts = vals.pop.lit if vals.size == 3 && vals.last.type == :options
      nope("distance_of_time_in_words with #{vals.size} times", n) unless [1, 2].include?(vals.size)
      time_distance(n, vals[0], vals[1] || from_ruby(0), opts)
    end
    def do_time_ago_in_words(n, args)
      vals, opts = arguments(args)
      opts = vals.pop.lit if vals.size == 2 && vals.last.type == :options
      nope("time_ago_in_words with #{vals.size} times", n) unless vals.size == 1
      time_distance(n, vals[0], expr(Prism.parse("Time.now").value.statements.body[0]), opts)
    end
    alias do_distance_of_time_in_words_to_now do_time_ago_in_words

    # number_with_delimiter(12345) => "12,345", with the mark of the page's language unless one is given.
    def do_number_with_delimiter(n, args)
      vals, opts = arguments(args)
      nope("number_with_delimiter with #{(opts.keys - [:delimiter]).join(", ")}", n) unless vals.size == 1 && (opts.keys - [:delimiter]).empty?
      v = settle(vals[0])
      nope("number_with_delimiter(#{show(v.type)})", n) unless v.type == :int
      mark = opts[:delimiter] ? settle(opts[:delimiter]) : by_lang { from_ruby(I18n.t(:"number.format.delimiter", locale: t_lang, default: ",")) }
      nope("delimiter: #{show(mark.type)}", n) unless mark.type == :str
      hold("cx.rt.delimited(#{v.code}, #{mark.code})", :str)
    end

    # `<%= helper(...) do %> ... <% end %>` with a helper of the app's own: the block is the helper's, as Ruby has it
    # (`yield`, `capture(&block)`), not the output's.
    def write_node(x, block = nil, raw = false)
      if block && x.is_a?(Prism::CallNode) && x.block.nil? && x.receiver.nil? && !@fn.vars.key?(x.name) && !respond_to?(:"write_tag_#{x.name}", true) && view? &&
         (note(:own, x.name, :view); c = Object.const_get(@fn.raw_cls)) && ((c._helper_methods.include?(x.name) && @app.find_def(c, x.name)) || @app.find_def(c._helpers, x.name))
        x = (@with_block ||= {}.compare_by_identity)[x] ||= x.copy(block: block)
        block = nil
      end
      super
    end

    # ---------- a controller that asks its pages' helpers ----------

    # `helpers.x(...)` in a controller, `self.x(...)` in a page: the helper as a page calls it. One of the app's own is
    # called as it stands; one of Rails' is asked as a page asks, with what it is given worked out here first.
    def helpers_call(me, n, args, used)
      me = V.new(me.code, [:helpers, @fn.raw_cls]) if me.type[1] == :self
      nope("a page's helper outside a page", n) if me.type[1].nil?
      c = Object.const_get(me.type[1])
      bare = (@bare ||= {}.compare_by_identity)[n] ||= n.instance_of?(Hashes::Rewritten) ? Hashes::Rewritten.new(n.node.copy(receiver: nil, call_operator_loc: nil), n.args, n.block, n.as) : n.copy(receiver: nil, call_operator_loc: nil)
      return free_call(bare, args, used) if view?
      if !c._helper_methods.include?(n.name) && (d = @app.find_def(c._helpers, n.name))
        vals, named = arguments(args)
        return call_def(d, nil, vals, n, kind: :view, mod: d.owner, cls: me.type[1].to_s, named:)
      end
      given = args.map { |a| a.is_a?(Prism::KeywordHashNode) || a.is_a?(Prism::BlockArgumentNode) ? a : given(settle(expr(a)), a) }
      # As a page of that controller sees it, wherever the call stands (ApplicationController.helpers in a model).
      with_ctx(ctx_now.merge(kind: :view, cls: me.type[1].to_s, me: nil)) { free_call(bare, given, used) }
    end

    def do_helpers(_n, args) = args.empty? && @fn.kind == :controller ? V.new("0", [:helpers, @fn.cls]) : nil

    # `render html: text`: the text as the whole answer, with no layout; a text that is not HTML is escaped.
    def do_render(n, args)
      o = args.last
      return super unless !view? && args.size == 1 && o.is_a?(Prism::KeywordHashNode) && (h = o.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "html" })
      rest = (o.elements - [h]).to_h { |a| [a.key.is_a?(Prism::SymbolNode) ? a.key.unescaped.to_sym : nope("render html: with this", n), expr(a.value)] }
      nope("render html: with #{(rest.keys - %i[status layout content_type]).join(", ")}", n) unless (rest.keys - %i[status layout content_type]).empty? && (!rest.key?(:layout) || rest[:layout].lit == false)
      # content_type: the one such an answer has anyway, or none; any other is Rails' to write.
      if (ct = rest[:content_type])
        one = lambda do |x|
          next NIL if x.type == :nil
          nope("render html: with a content type that is #{show(x.type)}", n) unless %i[str safe sym].include?(x.type)
          emit "if !cx.rt.reads(#{x.code}, \"text/html; charset=utf-8\") { fail cx.rt.elsewhere(\"render html: with a content type of its own\") }"
          NIL
        end
        ct = held(settle(ct))
        any?(ct.type) ? fan(ct, effect: true, &one) : opt?(ct.type) ? some(ct) { |x| one.(x) } : one.(ct)
      end
      v = settle(expr(h.value))
      nope("render html: #{show(v.type)}", n) unless %i[str safe].include?(v.type)
      emit "cx.rt.status = #{status_of(rest[:status])}" if rest[:status]
      emit "cx.rt.ctype = \"text/html; charset=utf-8\""
      emit v.type == :safe ? "cx.rt.raw(#{v.code})" : "cx.rt.esc(#{v.code})"
      emit "cx.rt.performed = true"
      V.new("true", :bool)
    end

    def free_call(n, args, used)
      if n.receiver.nil? && args.empty? && !n.block && !@fn.vars.key?(n.name) && %i[controller view].include?(@fn.kind)
        return V.new(nil, [:engine, n.name.to_s]) if engines.key?(n.name.to_s)
      end
      # `cache key do ... end` in a page, and cache_if and cache_unless: what the block writes is what the cache would
      # hold, so the block is the page. The key only says where to look, and there is nowhere to look.
      if n.receiver.nil? && n.block.is_a?(Prism::BlockNode) && view? && %i[cache cache_if cache_unless].include?(n.name) && !@fn.vars.key?(n.name)
        call_block(blk_of(n.block), [])
        return NIL
      end
      if n.receiver.nil? && !n.block && %i[controller view].include?(@fn.kind) && !@fn.vars.key?(n.name)
        return page_here(n, args) if n.name == :current_page?
        if n.name == :url_for && args.size == 1 && args[0].is_a?(Prism::KeywordHashNode)
          vals, o = arguments(args)
          return page_address(n, o) if vals.empty?
        end
      end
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
        when :preload_link_tag then return preload_tag(n, args)
        when :binding then return V.new(nil, :binding) if args.empty?
        when :capture
          # capture { ... } and capture(&block): what the block writes or gives, as a value.
          b = n.block.is_a?(Prism::BlockNode) ? blk_of(n.block) : n.block ? blk_of(n.block) : nil
          vals = args.reject { _1.is_a?(Prism::BlockArgumentNode) }.map { expr(_1) }
          return b ? capture { block_content(b, vals) } : NIL
        end
      end
      super
    end
    # `self` in a helper is the page with its helpers: something to hand on (resolver: self), not a value.
    def on_self_node(n) = @fn.kind == :view && @fn.me.nil? ? V.new("0", [:helpers, :self]) : super
    # Which page this is, inside a template or a helper: asked while the program runs, so that a layout is written once
    # for all the pages that have it.
    HERE = { controller_path: 0, controller_name: 1, action_name: 2 }.freeze
    HERE.each_key { |k| define_method(:"do_#{k}") { |n, args| (view? || shared_code?) && args.empty? ? here(k) : super(n, args) } }
    # Code of a concern, or of a controller others are made from, means every page that has it.
    def shared_code? = @fn.kind == :controller && @fn.mod.is_a?(Module) && @fn.mod.name != @fn.raw_cls.to_s
    def here(what)
      @asks_here = true
      hold("page_here(mut cx, #{HERE[what] || 3})?", :str)
    end
    def request_call(me, n, args, used)
      return do_content_security_policy_nonce(n, args) if n.name == :content_security_policy_nonce && args.empty?
      return route_pattern(n) if n.name == :route_uri_pattern && args.empty?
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
          next some(held(x)) { |y| one.(y) } if opt?(x.type) && (arr?(x.type[1]) || tup?(x.type[1]))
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
    # Sentry asked by the app itself. Whether it is on is a fact of the start. What is noted for a report (the user,
    # tags) matters only when there is a report, and a request that ends in one is Rails' (middleware.rb, hand_sentry);
    # a report the app makes itself sends the request there too.
    def sentry_call(n, args)
      how = facts.answer(["reports", "sentry"])
      facts.same(["reports", "sentry"], "how Sentry reports")
      case n.name
      when :initialized? then args.empty? ? from_ruby(how != "off") : nil
      when :set_user, :set_tags, :set_extras, :set_context, :add_breadcrumb, :configure_scope
        nope("Sentry.#{n.name} where Sentry follows every request", n) if how == "follows"
        args.each { settle(expr(_1)) unless _1.is_a?(Prism::BlockArgumentNode) }
        NIL
      when :capture_exception, :capture_message
        args.each { settle(expr(_1)) unless _1.is_a?(Prism::BlockArgumentNode) }
        return NIL if how == "off"
        emit "if true { fail cx.rt.elsewhere(\"a report to Sentry\") }"
        V.new("0", :never)
      end
    end
    def class_call(me, n, args, used)
      if defined?(::Sentry) && me.type[1] == ::Sentry && (r = sentry_call(n, args)) then return r end
      if defined?(::CGI) && me.type[1] == ::CGI && args.size == 1 && %i[unescapeHTML unescape_html escapeURIComponent escape_uri_component].include?(n.name)
        s = settle(expr(args[0]))
        nope("CGI.#{n.name}(#{show(s.type)})", n) unless %i[str safe].include?(s.type)
        return hold(n.name.to_s.start_with?("unescape") ? "cx.rt.unescape_html(#{s.code})?" : "cx.rt.url_encode(#{s.code})", :str)
      end
      return dom_id_of(expr(args[0]), args[1] && expr(args[1])) if me.type[1] == ActionView::RecordIdentifier && n.name == :dom_id && [1, 2].include?(args.size)
      return rounded_number(n, args) if defined?(ActiveSupport::NumberHelper) && me.type[1] == ActiveSupport::NumberHelper && n.name == :number_to_rounded
      if me.type[1] == ::Zlib && n.name == :crc32 && args.size == 1
        x = need(settle(expr(args[0])), :crc32)
        nope("Zlib.crc32(#{show(x.type)})", n) unless %i[str safe].include?(x.type)
        return hold("rt.Sqlite.crc32(cx.rt.view(#{x.code}))", :int)
      end
      if me.type[1] == ::Math && LOGS.include?(n.name) && args.size == 1
        x = need(settle(expr(args[0])), n.name)
        nope("Math.#{n.name}(#{show(x.type)})", n) unless %i[int float].include?(x.type)
        # Ruby takes a whole number too large for a float apart itself.
        x = held(x)
        emit "if #{x.code} > 4503599627370496 { fail cx.rt.elsewhere(\"the logarithm of a very large number\") }" if x.type == :int && !x.lit
        x = held(coerce(x, :float))
        emit "if !(#{x.code} > 0.0) { fail cx.rt.elsewhere(\"the logarithm of a number that is not over nothing\") }"
        return hold("rt.Sqlite.#{n.name}(#{x.code})", :float)
      end
      if me.type[1] == ::Math && n.name == :sqrt && args.size == 1
        x = need(settle(expr(args[0])), :sqrt)
        nope("Math.sqrt(#{show(x.type)})", n) unless %i[int float].include?(x.type)
        x = held(coerce(x, :float))
        emit "if #{x.code} < 0.0 { fail cx.rt.elsewhere(\"the root of a number under nothing\") }"
        return hold("std.f64.sqrt(#{x.code})", :float)
      end
      k = me.type[1]
      return json_escaped(args, n) if k == ERB::Util && n.name == :json_escape && args.size == 1
      if k == ERB::Util && %i[html_escape h].include?(n.name) && args.size == 1
        return capture { write(settle(expr(args[0]))) }
      end
      super
    end

    # preload_link_tag: the link, and the same in the Link header of the answer. What Rails works out from the name of
    # the file is worked out here, while compiling.
    def preload_tag(n, args)
      o = options_of(args).dup
      src = expr(args[0]).lit or nope("preload_link_tag with a name that is worked out", n)
      fixed = o.transform_values { |x| x.type == :nil ? nil : x.lit.nil? ? nope("preload_link_tag with an option that is worked out", n) : x.lit }
      nope("preload_link_tag with skip_pipeline: or integrity:", n) if fixed.key?(:skip_pipeline) || fixed.key?(:integrity)
      nope("preload_link_tag where the policy gives the link a nonce", n) if (Rails.application.config.content_security_policy_nonce_directives || %w[script-src style-src]).then { |d| @app.config.content_security_policy_nonce_generator && d.include?("#{fixed[:as] || "x"}-src") }
      href = ActionController::Base.helpers.path_to_asset(src.to_s)
      ext = File.extname(src.to_s).downcase.delete(".")
      mime = fixed.delete(:type) || ActionView::Template::Types[ext]&.to_s
      as = fixed.delete(:as) || ActionController::Base.helpers.send(:resolve_link_as, ext, mime)
      cross = fixed.delete(:crossorigin)
      cross = "anonymous" if cross == true || (cross.blank? && as == "font")
      prio = fixed.delete(:fetchpriority)
      nopush = fixed.delete(:nopush) || false
      rel = mime.to_s == "module" ? "modulepreload" : "preload"
      link = "<#{href}>; rel=#{rel}; as=#{as}"
      link += "; type=#{mime}" if mime
      link += "; crossorigin=#{cross}" if cross
      link += "; fetchpriority=#{prio}" if prio
      link += "; nopush" if nopush
      emit "cx.rt.link(#{q(link)})"
      from_ruby(ActionController::Base.helpers.tag.link(rel:, href:, as:, type: mime, crossorigin: cross, fetchpriority: prio, **fixed))
    end
    # stylesheet_link_tag(*names): the names are known only when the program runs, but every sheet the app has is known
    # now, so each name is looked up among them. A name that is no sheet fails in Rails; here Rails is asked.
    # Every sheet the app has with its address, made once when the program starts.
    def sheet_table
      sheets = @app.instance_variable_get(:@sheets) || begin
        h = ActionController::Base.helpers
        names = Rails.application.assets.load_path.assets.map { _1.logical_path.to_s }.select { _1.end_with?(".css") }.map { _1.delete_suffix(".css") }
        @app.instance_variable_set(:@sheets, names.to_h { [_1, h.path_to_stylesheet(_1)] })
      end
      facts.same(["sheets"], "the app's stylesheets")
      kept(from_ruby(sheets), sheets)
    end
    def write_tag_stylesheet_link_tag(n, args, b)
      return super unless args.any?(Prism::SplatNode)
      o = options_of(args)
      table = sheet_table
      first = tmp
      emit "let #{first} = true"
      one = ->(name) do
        name = held(need(settle(name), :stylesheet_link_tag))
        href = held(need(hash_get(table, name), :stylesheet_link_tag_of_a_sheet_that_is_not_there))
        emit "if #{first} { #{first} = false } else { cx.rt.lit(\"\\n\") }"
        emit "let l#{first} = cx.rt.owned(#{href.code})"
        emit "cx.rt.link(\"<${l#{first}}>; rel=preload; as=style; nopush\")"
        page "<link rel=\"stylesheet\" href=\""
        write(href)
        page "\""
        attrs(o)
        page " />"
      end
      args.each do |a|
        next if a.is_a?(Prism::KeywordHashNode)
        next one.(expr(a)) unless a.is_a?(Prism::SplatNode)
        l = expr(a.expression)
        next if l.type == :nil
        # `*("app" if app?)`: one name, or none.
        if %i[str sym].include?(bare(l.type)) then next opt?(l.type) ? some(held(l)) { |x| one.(x) } : one.(l) end
        if l.parts && l.parts[0] == :list then l.parts[1].each { one.(_1) } else walk(as_list(l)) { |x| one.(x) } end
      end
    end
    # <meta name="action-cable-url">, when the app says where its cable is: known when the app has started.
    def cable_tag(n)
      url = (ActionCable.server.config.url || ActionCable.server.config.mount_path) if defined?(ActionCable)
      url = url.call if url.respond_to?(:call)
      facts.same(["cable"], "where Action Cable is")
      return NIL unless url
      from_ruby(ActiveSupport::SafeBuffer.new(%(<meta name="action-cable-url" content="#{ERB::Util.html_escape(url)}" />)))
    end
    # <%= mail_to address do %> ... <% end %>: the page's block is the link's content.
    def write_tag_mail_to(n, args, block) = write(mail_link(block ? Hashes::Rewritten.new(n, args, block, nil) : n, args))
    # mail_to "a@b.c", "Write", class: "x": a link, the address escaped for a link as Rails does it.
    def mail_link(n, args)
      o = options_of(args)
      plain = args.reject { _1.is_a?(Prism::KeywordHashNode) }
      nope("mail_to with subject:, body:, cc:, bcc: or reply_to:", n) if (o.keys & %i[subject body cc bcc reply_to]).any?
      to = held(need(settle(expr(plain[0])), :mail_to))
      nope("mail_to #{show(to.type)}", n) unless %i[str safe].include?(to.type)
      # The address in the link is percent-encoded, but for its @.
      href = to.lit.is_a?(String) ? nil : hold("cx.rt.replace(cx.rt.url_encode(#{to.code}), #{text("%40")}, #{text("@")}, true)", :str)
      name = plain[1] && !n.block ? settle(expr(plain[1])) : nil
      capture do
        page "<a"
        attrs(o)
        page " href=\"#{to.lit.is_a?(String) ? ERB::Util.html_escape("mailto:#{ERB::Util.url_encode(to.lit).gsub("%40", "@")}") : "mailto:"}"
        write(href) if href
        page "\">"
        if n.block then block_content(n.block) elsif name then write(name) else write(to) end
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
