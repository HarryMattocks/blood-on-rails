module Bor
  # What a controller does around its answer: the forgery check asked for by name, `super` in one of its methods,
  # a partial rendered to a text, a template rendered inside a page, a partial whose name is worked out.
  module Answers
    NIL = V.new(".None", :nil).freeze

    # verify_authenticity_token called in a method of the app (after a test of its own): the same check.
    def do_verify_authenticity_token(n, args)
      nope("verify_authenticity_token with arguments", n) unless args.empty? && @fn.kind == :controller
      emit "cx.rt.verify_csrf()?"
      NIL
    end

    # `super` in a controller's method: the method of that name further up, in a parent or a concern of the app.
    def up(n, args, block, keys = nil)
      name = @fn.def_node&.respond_to?(:name) ? @fn.def_node.name : nil
      # `super` in a record's own method of an association's name (def winner; ...; super; end): the association as
      # it would be read were the method not there.
      if name && args.empty? && !block && @fn.me && @fn.me.type.is_a?(Array) && @fn.me.type[0] == :obj && @app.reflection(@fn.me.type[1], name.to_s)
        defs = @app.instance_variable_get(:@defs)
        key = [@app.model(@fn.me.type[1]), name, false]
        was = defs[key]
        defs[key] = :none
        begin
          return obj_call(@fn.me, Prism.parse("x.#{name}").value.statements.body[0], [], true) || nope("super to the association #{name}", n)
        ensure
          defs[key] = was
        end
      end
      return super unless name && @fn.kind == :controller && @fn.me.nil? && @fn.mod.is_a?(Module) && !block
      k = Object.const_get(@fn.cls)
      above = k.ancestors.drop_while { !_1.equal?(@fn.mod) }.drop(1)
      owner = above.find { |a| a.instance_methods(false).include?(name) || a.private_instance_methods(false).include?(name) }
      d = owner && @app.find_def(owner, name)
      nope("super to #{owner || "nothing"}##{name}, which is not the app's", n) unless d && d != :none
      vals, named = arguments(args)
      call_def(d, nil, vals, n, kind: :controller, mod: d.owner, named: (keys || {}).merge(named), blk: nil)
    end

    # render_to_string(partial: ..., locals: ..., formats: :html): what the partial writes, as a text.
    def do_render_to_string(n, args)
      kw = args.last
      nope("this render_to_string", n) unless @fn.kind == :controller && args.size == 1 && kw.is_a?(Prism::KeywordHashNode) && kw.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
      keys = kw.elements.map { _1.key.unescaped }
      nope("render_to_string with #{(keys - %w[partial locals collection as formats layout]).join(", ")}", n) unless keys.include?("partial") && (keys - %w[partial locals collection as formats layout]).empty?
      el = ->(k) { kw.elements.find { _1.key.unescaped == k }&.value }
      f = el.("formats") && expr(el.("formats")).lit
      nope("render_to_string in a format that is worked out or not HTML", n) if el.("formats") && ![:html, "html", [:html]].include?(f.is_a?(Array) ? f.map { _1.respond_to?(:lit) ? _1.lit : _1 } : f)
      nope("render_to_string with a layout", n) if el.("layout") && expr(el.("layout")).lit != false
      was = [@fn.kind, @fn.format]
      @fn.kind, @fn.format = :view, "html"
      capture { write_tag_render(n, [kw.copy(elements: kw.elements.reject { %w[formats layout].include?(_1.key.unescaped) })], nil) }
    ensure
      @fn.kind, @fn.format = was if was
    end

    # I18n.transliterate(text): every letter past ASCII as the language's table has it (I18n's own table and the
    # rule of the language's file), and "?" for one that is in neither. The gem's code for it is not compiled: it
    # reads settings kept for each fiber. A rule that is code, or another replacement, is Rails'.
    def i18n_call(n, args)
      return super unless n.name == :transliterate && args.size.between?(1, 2) && !args[0].is_a?(Prism::KeywordHashNode)
      o = args[1] ? (args[1].is_a?(Prism::KeywordHashNode) && expr(args[1]).lit) : {}
      nope("I18n.transliterate with these options", n) unless o && (o.keys - [:locale]).empty? && (o[:locale].nil? || o[:locale].lit)
      v = held(need(settle(expr(args[0])), :transliterate))
      # What may be of several kinds: the text it is. Anything else is Ruby's error.
      v = held(fan(v) { |x| %i[str safe sym].include?(x.type) ? V.new(x.code, :str) : nope("I18n.transliterate(#{show(x.type)})", n) }) if any?(v.type)
      nope("I18n.transliterate(#{show(v.type)})", n) unless %i[str safe sym].include?(v.type)
      # The table is the one of the language named, or of the page's: each language's is written out.
      one = lambda do
        rule = I18n.t(:"i18n.transliterate.rule", locale: t_lang.to_sym, resolve: false, default: {})
        nope("I18n.transliterate by a rule that is code", n) unless rule.is_a?(Hash)
        table = I18n::Backend::Transliterator::HashTransliterator::DEFAULT_APPROXIMATIONS.merge(rule.to_h { |k, x| [k.to_s, x.to_s] })
        nope("I18n.transliterate by a table with more than letters in it", n) unless table.all? { |k, x| k.is_a?(String) && k.size == 1 && !k.ascii_only? && x.is_a?(String) && !x.include?("\0") }
        t = table.sort.map { |k, x| "#{k}\0#{x}\0" }.join
        V.new(text(t), :str, t)
      end
      table = o[:locale] ? in_lang(o[:locale].lit.to_sym, &one) : by_lang(&one)
      hold("cx.rt.translit(#{v.code}, #{table.code})?", :str)
    end
    # Model.uncached { ... }: the block. Nothing here remembers a query within a request, so there is nothing to go round.
    def class_call(me, n, args, used)
      if n.name == :uncached && n.block && args.empty? && me.type[1].is_a?(Class) && defined?(ActiveRecord::Base) && me.type[1] <= ActiveRecord::Base
        return call_block(blk_of(n.block), [])
      end
      super
    end

    # send(:"load_#{name}") and respond_to?(:"load_#{name}", true) in a controller: the name is worked out, but the
    # methods it can be are those of the controller that begin and end as written. respond_to? says whether it is
    # one of them; send calls the one it is. A name that is no method raises in Ruby: Rails says so.
    def named_methods(k, parts, all)
      shape = Regexp.new("\\A" + parts.map { _1.is_a?(String) ? Regexp.escape(_1) : ".+" }.join + "\\z")
      (k.public_instance_methods + (all ? k.private_instance_methods + k.protected_instance_methods : [])).uniq.select { _1.to_s.match?(shape) }.sort
    end
    def free_call(n, args, used)
      named = n.receiver.nil? && @fn.kind == :controller && !n.block && %i[send public_send __send__ respond_to?].include?(n.name) && args.any? && !args[0].is_a?(Prism::SplatNode)
      return super unless named
      name = expr(args[0])
      # The written parts of the name, as the source has them: :"load_#{x}" begins with load_.
      written = args[0].is_a?(Prism::InterpolatedSymbolNode) || args[0].is_a?(Prism::InterpolatedStringNode) ? args[0].parts.map { _1.is_a?(Prism::StringNode) ? _1.unescaped : :worked_out } : nil
      return super unless name.lit.nil? && written && written.any?(String) && %i[sym str].include?(bare(name.type))
      # What is already known for such a call (one of a few names from a list) comes first.
      depth, vars = @fn.depth, @fn.vars.dup
      begin
        code, r = lines { super }
        return (@fn.lines.concat(code); r) unless r.nil?
      rescue Blocked, Refused, StaticReturn
        raise
      rescue Unsupported
        @pending = nil
        @fn.depth, @fn.vars = depth, vars
      end
      k = Object.const_get(@fn.cls)
      asked = held(settle(name))
      if n.name == :respond_to?
        all = args[1] ? expr(args[1]).lit == true : false
        nope("respond_to? with more than a name and true", n) if args.size > 2 || (args[1] && ![true, false, nil].include?(expr(args[1]).lit))
        list = named_methods(k, written, all)
        return V.new("false", :bool, false) if list.empty?
        return hold("(#{list.map { "cx.rt.same(#{asked.code}, #{text(_1.to_s)})" }.join(" || ")})", :bool)
      end
      nope("#{n.name} of a worked-out name with arguments", n) unless args.size == 1
      list = named_methods(k, written, n.name != :public_send)
      nope("#{n.name} of a name that fits no method", n) if list.empty?
      nope("#{n.name} of a name that fits #{list.size} methods", n) if list.size > 40
      list.each_with_index do |m, i|
        emit "#{"} else " if i.positive?}if cx.rt.same(#{asked.code}, #{text(m.to_s)}) {"
        d = @app.find_def(k, m)
        code, = lines do
          @fn.depth += 1
          or_rails(n) { d && d != :none ? call_def(d, nil, [], n, kind: :controller, mod: d.owner, blk: nil) : nope("#{m}, which is not the app's"); NIL }
          @fn.depth -= 1
        end
        @fn.lines.concat(code)
      end
      emit "} else { fail cx.rt.elsewhere(\"a method by a name that is none here\") }"
      NIL
    end

    # What a controller asks of its own answer after the page is written (an after_action): the kind it is of, and
    # whether its text has something in it.
    def show(t) = t == :answer_text ? "the text of the answer" : super
    def static?(v) = v.type == :answer_text || super
    def response_out_call(me, n, args, used)
      return hold("cx.rt.own_kind()?", [:opt, :str]) if n.name == :media_type && args.empty?
      return V.new(nil, :answer_text) if n.name == :body && args.empty?
      super
    end
    def typed_call(me, n, args, used)
      # params.respond_to?(:to_unsafe_h): the parameters of a request do; a hash made of them does not.
      # params.to_unsafe_h, read by its names: the parameters themselves.
      return me if %i[to_unsafe_h to_unsafe_hash].include?(n.name) && args.empty? && me.type == :params
      if n.name == :respond_to? && args.size.between?(1, 2) && expr(args[0]).lit == :to_unsafe_h
        return V.new("true", :bool, true) if %i[params query_params].include?(me.type)
        return V.new("false", :bool, false) if hash?(real_type(me)) || me.type == :options
      end
      return super unless me.type == :answer_text
      # Whether the text is empty, and its size in bytes: what the page has written so far, as response.body is.
      return hold("(cx.rt.out.len() == 0)", :bool) if n.name == :empty? && args.empty?
      return hold("cx.rt.out.len().to_i64()", :int) if n.name == :bytesize && args.empty?
      nope("`#{n.name}` on #{show(me.type)}", n) unless n.name == :include? && args.size == 1
      x = need(settle(expr(args[0])), :include?)
      nope("include?(#{show(x.type)}) of #{show(me.type)}", n) unless %i[str safe].include?(x.type)
      hold("cx.rt.out_has(#{x.code})", :bool)
    end

    # send_data(text, type: ..., disposition: ..., filename: ...): the text as a file, with the headers Rails gives one.
    def do_send_data(n, args)
      kw = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      nope("this send_data", n) unless @fn.kind == :controller && args.size == (kw ? 2 : 1) && !args[0].is_a?(Prism::KeywordHashNode)
      o = kw ? expr(kw).lit : {}
      nope("send_data with options that are worked out", n) unless o
      nope("send_data with #{(o.keys - %i[type disposition filename status]).join(", ")}", n) unless (o.keys - %i[type disposition filename status]).empty?
      type = o.key?(:type) ? o[:type].lit : "application/octet-stream"
      nope("send_data with a type that is worked out", n) unless type.is_a?(String) || (type.is_a?(Symbol) && Mime[type])
      nope("send_data that learns its type from the file's name", n) if !o.key?(:type) && o[:filename]
      # The type as Rails' own answer comes to write it: with no charset but one the type itself names.
      r = ActionDispatch::Response.new
      r.content_type = type
      r.sending_file = true
      r.content_type = type.is_a?(Symbol) ? Mime[type] : type
      kind = r.get_header("Content-Type") or nope("send_data of a type Rails cannot write", n)
      how = o.key?(:disposition) ? o[:disposition].lit : "attachment"
      nope("send_data with a disposition that is worked out", n) unless o[:disposition].nil? || !o[:disposition].lit.nil? || o[:disposition].type == :nil
      nope("send_data with the disposition #{how.inspect}", n) unless how.nil? || how == false || how.to_s.match?(/\A[a-z]+\z/)
      data = settle(need(expr(args[0]), :to_s))
      nope("send_data of #{show(data.type)}", n) unless %i[str safe].include?(data.type)
      if how
        if o[:filename] && o[:filename].type != :nil
          name = held(need(settle(o[:filename]), :to_s))
          nope("send_data named by #{show(name.type)}", n) unless %i[str safe].include?(name.type)
          emit "cx.rt.file_name(#{name.code})?"
          header_out("content-disposition", V.new(nil, :str, nil, ["#{how}; filename=\"", name, "\"; filename*=UTF-8''", name]), n)
        else header_out("content-disposition", from_ruby(how.to_s), n) end
      end
      header_out("content-transfer-encoding", from_ruby("binary"), n)
      emit "cx.rt.status = #{status_of(o[:status])}" if o[:status]
      emit "cx.rt.ctype = #{q(kind)}"
      emit "cx.rt.raw(#{data.code})"
      emit "cx.rt.performed = true"
      V.new("true", :bool)
    end

    def write_tag_render(n, args, block)
      o = (args.last.is_a?(Prism::KeywordHashNode) && expr(args.last).lit) || {}
      # render template: "dir/name" inside a page: that template, written here without a layout.
      if args.size == 1 && o.keys == [:template] && !block
        name = o[:template].lit or nope("render template: with a name that is worked out", n)
        format = @fn.format || "html"
        nope("no template #{name}.#{format}", n) unless name.to_s.include?("/") && @app.view(name.to_s, format)
        return emit("#{template(name.to_s, format)}(mut cx)?")
      end
      first = args[0].is_a?(Prism::KeywordHashNode) || args[0].nil? ? nil : expr(args[0])
      return super unless first && first.type == :str && first.lit.nil? && !(o[:layout] && block)
      # A name that is worked out: one of the partials there are. With no folder in what is written of it, those of
      # the page's own folder; a name that is none of them is Rails' to refuse.
      parts = first.parts || [first]
      bare = parts.none? { _1.is_a?(String) && _1.include?("/") }
      return super unless bare || !(parts[0].is_a?(String) && parts[0].include?("/"))
      shape = Regexp.new("\\A" + parts.map { _1.is_a?(String) ? Regexp.escape(_1) : "[^/]+" }.join + "\\z")
      format = @fn.format || "html"
      dirs = Object.const_get(bare ? @fn.cls : @fn.raw_cls).ancestors.grep(Class).filter_map { _1.controller_path if _1.respond_to?(:controller_path) && _1.controller_path }
      names = {}
      @app.views.keys.each do |path, f|
        base = File.basename(path)
        next unless f == format && base.start_with?("_") && !base.include?(".")
        dir, nm = File.dirname(path), base[1..]
        if bare
          # The first of the controller's folders that has it, as Rails looks.
          next unless nm.match?(shape) && dirs.include?(dir)
          names[nm] = "#{dir}/#{nm}" if names[nm].nil? || dirs.index(dir) < dirs.index(File.dirname(names[nm]))
        elsif "#{dir}/#{nm}".match?(shape) then names["#{dir}/#{nm}"] = "#{dir}/#{nm}" end
      end
      nope("render of a name that is worked out: no partial it could be", n) if names.empty?
      nope("render of one of #{names.size} partials", n) if names.size > 200
      s = held(settle(first))
      locals = o[:locals] ? o[:locals].lit : o.except(:partial)
      nope("render with locals that are worked out", n) unless locals.is_a?(Hash)
      names.sort.each_with_index do |(said, nm), i|
        emit "#{"} else " if i.positive?}if cx.rt.same(#{s.code}, #{text(said)}) {"
        code, = lines { or_rails(n) { partial(nm, locals); NIL } }
        @fn.lines.concat(code)
      end
      emit "} else { fail cx.rt.elsewhere(#{q("a partial that is not there (#{@fn.file})")}) }"
    end
    def partial(name, locals)
      nope("a partial with locals that are worked out") unless locals.is_a?(Hash)
      super
    end
    def attrs(opts)
      nope("a tag with options that are worked out") if opts.nil?
      super
    end
    def dom_id_of(r, prefix) = r.type == :never ? r : super

    # <%= yield %> in a partial that was rendered around a block (render layout: "frame" do ... end): the block writes
    # onto the page where the yield stands, and what its last line happens to be worth is not written after it. Only
    # a block that wrote nothing and is worth a text has that text written, as Rails' capture has it.
    def partial_here(name, locals, blk)
      (@around_blocks ||= {}.compare_by_identity)[blk] = true if blk
      super
    end
    def on_yield_node(n)
      return super unless view? && @fn.blk && @around_blocks&.key?(@fn.blk) && n.arguments.nil?
      block_content(@fn.blk)
      NIL
    end

    # tag.attributes(hash), tag.attributes(a: 1, **hash): no element of that name, but the attributes themselves as
    # they would stand in a tag, with no space before the first.
    def element(name, args, block)
      return super unless name == "attributes" && args.size == 1 && !block
      a = args[0]
      text = capture do
        if a.is_a?(Prism::KeywordHashNode) && a.elements.none?(Prism::AssocSplatNode) then attrs(options_of(args))
        else
          h = real(settle(expr(a)))
          h.type == :options ? attrs(h.lit) : hash?(h.type) ? late_attrs(h) : nope("tag.attributes(#{show(h.type)})", a)
        end
      end
      emit "cx.rt.raw(cx.rt.strip(#{text.code}))"
    end

    # hash.except(*list) with a list that may not be there: `*nil` is no key at all, and the hash is as it was.
    def without_keys(me, l, n)
      return super unless opt?(l.type) && (arr?(l.type[1]) || set?(l.type[1]))
      l = held(l)
      out = tmp
      emit "let #{out}: #{blood(me.type)} = #{zero(me.type)}"
      some(l, -> { emit "#{out} = #{hash_copy(me).code}" }) { |x| emit "#{out} = #{super(me, x, n).code}" }
      V.new(out, me.type)
    end

    # Loofah.html5_fragment(text).scrub!(:prune).text(encode_special_chars: false): the text an HTML5 parser reads
    # out of a text. For two kinds of text that is known without parsing (Rt.markup_text): one with nothing in it
    # that could be markup is itself; and, pruned, one that goes on with a single tag of a name that is no element
    # ("more & <so on>") is what stands before the tag. Tried against Loofah 2.25.3 and Nokogiri 1.19.7 on 35,772
    # and 45,506 texts, 0 different. Anything else is for the parser, so Rails'.
    HTML_NAMES = %w[a abbr acronym address applet area article aside audio b base basefont bdi bdo bgsound big blink blockquote body br button canvas caption center cite code col colgroup command
                    content data datalist dd del details dfn dialog dir div dl dt element em embed fieldset figcaption figure font footer form frame frameset h1 h2 h3 h4 h5 h6 head header hgroup
                    hr html i iframe image img input ins isindex kbd keygen label legend li link listing main map mark marquee math menu menuitem meta meter multicol nav nextid nobr noembed
                    noframes noscript object ol optgroup option output p param picture plaintext pre progress q rb rbc rp rt rtc ruby s samp script search section select selectedcontent shadow
                    slot small source spacer span strike strong style sub summary sup svg table tbody td template textarea tfoot th thead time title tr track tt u ul var video wbr xmp].freeze
    def element_names
      lists = %i[ACCEPTABLE_ELEMENTS ALLOWED_ELEMENTS ALLOWED_ELEMENTS_WITH_LIBXML2].filter_map { Loofah::HTML5::SafeList.const_get(_1).to_a if Loofah::HTML5::SafeList.const_defined?(_1) }
      " #{(HTML_NAMES + lists.flatten.map { _1.to_s.downcase }).uniq.sort.join(" ")} "
    end
    # <%= Margin.kept(key) do %> ... <% end.html_safe %>: what is called on the end of the block is called on what the
    # method gives, and that is what the page writes, as Ruby reads Action View's own `append= Margin.kept(key) do`.
    def written_whole(n)
      (@written_whole ||= {}.compare_by_identity).fetch(n) do
        root = n
        root = root.receiver while root.receiver.is_a?(Prism::CallNode) && root.receiver.receiver
        w = root.receiver if root.is_a?(Prism::CallNode)
        x = w.arguments&.arguments if w.is_a?(Prism::CallNode) && w.receiver.nil? && %i[__e __r].include?(w.name) && w.block.is_a?(Prism::BlockNode)
        @written_whole[n] = if x && x.size == 1 && x[0].is_a?(Prism::CallNode) && x[0].block.nil?
          inner = x[0].copy(block: w.block)
          chain = ->(c) { c.equal?(root) ? c.copy(receiver: inner) : c.copy(receiver: chain.(c.receiver)) }
          w.copy(arguments: w.arguments.copy(arguments: [chain.(n)]), block: nil)
        end
      end
    end
    def on_call_node(n, used: true)
      if n.receiver.is_a?(Prism::CallNode) && view? && (whole = written_whole(n)) then return on_call_node(whole, used:) end
      a = n.arguments&.arguments || []
      plain = n.name == :text && !n.block && a.size == 1 && a[0].is_a?(Prism::KeywordHashNode) && a[0].elements.size == 1 &&
              (e = a[0].elements[0]).is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) && e.key.unescaped == "encode_special_chars" && e.value.is_a?(Prism::FalseNode)
      r = n.receiver
      prune = false
      how = nil
      if plain && r.is_a?(Prism::CallNode) && r.name == :scrub! && !r.block && r.arguments&.arguments&.size == 1 &&
         (w = r.arguments.arguments[0]).is_a?(Prism::SymbolNode) && %w[prune strip].include?(w.unescaped)
        how = w.unescaped
        prune = how == "prune"
        r = r.receiver
      end
      from = plain && r.is_a?(Prism::CallNode) && r.name == :html5_fragment && !r.block && r.arguments&.arguments&.size == 1 &&
             (r.receiver.is_a?(Prism::ConstantReadNode) || r.receiver.is_a?(Prism::ConstantPathNode)) && r.receiver.slice.delete_prefix("::") == "Loofah" && defined?(::Loofah::HTML5::SafeList)
      return super unless from
      s = held(need(settle(expr(r.arguments.arguments[0])), :html5_fragment))
      nope("Loofah.html5_fragment(#{show(s.type)})", n) unless %i[str safe].include?(s.type)
      out = tmp
      emit "let #{out}: rt.S = (if cx.rt.markup_text(#{s.code}, #{prune}, #{text(element_names)}) is .Some(x) { x } else { cx.rt.ask(\"loofah\", [#{[s.code, *(text(how) if how)].join(", ")}])? })"
      V.new(out, :str)
    end

    # image_path(name) with a name a method worked out: one of the app's own pictures, which are all known where the
    # app is built, each with the address its digest gives; an address that is whole already stands as it is.
    PICTURES = %w[.jpg .jpeg .png .gif .svg .webp .avif .ico].freeze
    def do_image_path(n, args)
      return super unless args.size == 1 && defined?(Propshaft)
      v = expr(args[0])
      return super(n, [given(v, args[0])]) if v.lit.is_a?(String) || (v.parts && v.parts.any?(String))
      s = held(need(settle(v), :image_path))
      nope("image_path of #{show(s.type)}", n) unless %i[str safe].include?(s.type)
      unless @fns.key?([:model, "picture_named"])
        all = Rails.application.assets.load_path.assets.map { _1.logical_path.to_s }.select { |f| PICTURES.any? { f.end_with?(_1) } }.sort
        nope("image_path among #{all.size} pictures", n) unless all.size.between?(1, 600)
        @fns[[:model, "picture_named"]] = []
        @fns[[:model, "picture_named"]] = [sig("picture_named", ", name: rt.S", "rt.S"),
          "if cx.rt.begins_with(name, \"/\") || cx.rt.begins_with(name, \"http://\") || cx.rt.begins_with(name, \"https://\") { return name }",
          *all.map { |f| "if cx.rt.reads(name, #{q(f)}) { return #{text(ActionController::Base.helpers.image_path(f))} }" },
          "fail cx.rt.elsewhere(\"an image there is not\")", "}"]
      end
      hold("picture_named(mut cx, #{s.code})?", :str)
    end

    # m["#{side}_name"]: a group of a match by a name put together while the program runs. It is one of the names the
    # pattern has; any other name is an error in Ruby, so Rails'.
    def match_call_on(me, n, args, used)
      return super unless n.name == :[] && args.size == 1
      names = me.type.is_a?(Array) ? me.type[1].to_h : (@last_names && @last_names[@fn]) || {}
      k = expr(args[0])
      return super(me, n, [given(k, args[0])], used) if names.empty? || !k.lit.nil? || !%i[str sym].include?(k.type)
      k = held(settle(k))
      me = held(me)
      out = tmp
      emit "let #{out}: Option<rt.S> = .None"
      got = names.map { |_, i| group(me, i).code }
      names.each_with_index { |(name, _), j| emit "#{"} else " if j.positive?}if cx.rt.reads(#{k.code}, #{q(name.to_s)}) { #{out} = #{got[j]}" }
      emit "} else { fail cx.rt.elsewhere(\"a group of a name the pattern has not\") }"
      V.new(out, [:opt, :str])
    end

    # list.all?(Integer), any?(/x/), none?(String): each thing is asked as `pattern === thing` asks it: whether it is
    # of the class, or a text the pattern is found in.
    def list_call(me, n, args, used)
      # [ seconds_left, 15.seconds ].min: a number and a length of time side by side are compared by their seconds,
      # and the one that wins is given as what it is.
      if %i[min max].include?(n.name) && args.empty? && !n.block && me.parts && me.parts[0] == :list && me.parts[1].size == 2
        x, y = me.parts[1].map { settle(_1) }
        secs = ->(v) { v.type == :span ? "(#{v.code}.to_f64() / 1000000.0)" : v.type == :int ? "#{v.code}.to_f64()" : v.type == :float ? v.code : nil }
        if [x, y].map(&:type).include?(:span) && x.type != y.type && secs.(x) && secs.(y) && (t = union(x.type, y.type))
          x, y = held(x), held(y)
          out = tmp
          emit "let #{out}: #{blood(t)} = #{zero(t)}"
          emit "if #{secs.(x)} #{n.name == :min ? "<=" : ">="} #{secs.(y)} { #{out} = #{coerce(x, t, n).code} } else { #{out} = #{coerce(y, t, n).code} }"
          return V.new(out, t)
        end
      end
      a = args[0]
      return super unless %i[all? any? none?].include?(n.name) && args.size == 1 && !n.block && !n.is_a?(Hashes::Rewritten) &&
                          (a.is_a?(Prism::ConstantReadNode) || a.is_a?(Prism::ConstantPathNode) || a.is_a?(Prism::RegularExpressionNode))
      ask = a.is_a?(Prism::RegularExpressionNode) ? "(pat__.is_a?(String) || pat__.is_a?(Symbol)) && pat__.match?(#{a.slice})" : "pat__.is_a?(#{a.slice})"
      blk = Prism.parse("x.#{n.name} { |pat__| #{ask} }").value.statements.body[0].block
      super(me, Hashes::Rewritten.new(n, [], blk, n.name), [], used)
    end

    # json[key] with a key that may be nil: a hash read from JSON has no such key, so nil; else as by the key.
    def json_call(me, n, args, used)
      return super unless n.name == :[] && args.size == 1 && !n.is_a?(Hashes::Rewritten)
      k = settle(expr(args[0]))
      it = given(k, args[0])
      return super(me, Hashes::Rewritten.new(n, [it], nil, :[]), [it], used) unless opt?(k.type) && %i[str sym].include?(k.type[1])
      me, k = held(me), held(k)
      out = tmp
      emit "let #{out}: #{blood([:opt, me.type])} = .None"
      some(k) do |x|
        one = given(x, args[0])
        v = super(me, Hashes::Rewritten.new(n, [one], nil, :[]), [one], used)
        emit "#{out} = #{settle(v).code}" unless v.nil? || v.type == :nil
      end
      V.new(out, [:opt, me.type])
    end

    # t(this_year ? "formats.day_month" : "formats.date"): one of two keys the source spells out, by the condition.
    def translate(n, args, html_helper)
      k = args[0]
      word = ->(x) { x.is_a?(Prism::StatementsNode) && x.body.size == 1 && (x.body[0].is_a?(Prism::StringNode) || x.body[0].is_a?(Prism::SymbolNode)) ? x.body[0] : nil }
      two = k.is_a?(Prism::IfNode) && k.subsequent.is_a?(Prism::ElseNode) && (yes = word.(k.statements)) && (no = word.(k.subsequent.statements))
      return super unless two
      on = truth(held(settle(expr(k.predicate))))
      a_code, a = lines { @fn.depth += 1; x = settle(super(n, [yes, *args[1..]], html_helper)); @fn.depth -= 1; x }
      b_code, b = lines { @fn.depth += 1; x = settle(super(n, [no, *args[1..]], html_helper)); @fn.depth -= 1; x }
      t = join(a.type, b.type)
      out = tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}"
      emit "if #{on} {"
      @fn.lines.concat(a_code)
      emit "#{out} = #{coerce(a, t, n).code}"
      emit "} else {"
      @fn.lines.concat(b_code)
      emit "#{out} = #{coerce(b, t, n).code}"
      emit "}"
      V.new(out, t)
    end

    # response.headers[name] = value with a name known only when the page runs (headers kept with a page and put
    # back), and the ETag an answer is given by the app itself; request.fresh?(response) by that mark.
    def headers_out_call(me, n, args, used)
      return super unless %i[[] []=].include?(n.name) && args.size == (n.name == :[] ? 1 : 2)
      name = expr(args[0])
      word = name.lit.is_a?(String) || name.lit.is_a?(Symbol) ? name.lit.to_s.downcase : nil
      if word == "etag"
        return hold("cx.rt.head_get(\"etag\")", [:opt, :str]) if n.name == :[]
        put = lambda do |x|
          next (emit "cx.rt.head_drop(\"etag\")"; NIL) if x.type == :nil
          nope("an ETag that is #{show(x.type)}", n) unless %i[str safe].include?(x.type)
          emit "cx.rt.head_set(\"etag\", #{x.code})?"
          NIL
        end
        v = held(settle(expr(args[1])))
        any?(v.type) ? fan(v, effect: true, &put) : opt?(v.type) ? some(v, -> { emit "cx.rt.head_drop(\"etag\")" }) { |x| put.(x) } : put.(v)
        return v
      end
      return super(me, n, [given(name, args[0]), *args[1..]], used) if word || n.name == :[]
      put = lambda do |k, x|
        nope("a header named by #{show(k.type)}", n) unless %i[str sym].include?(k.type)
        next (emit "cx.rt.head_named(#{k.code}, .None)?"; NIL) if x.type == :nil
        nope("a header that is #{show(x.type)}", n) unless %i[str safe sym int].include?(x.type)
        x = settle(V.new(nil, :str, nil, [x])) if x.type == :int
        emit "cx.rt.head_named(#{k.code}, .Some(#{x.code}))?"
        NIL
      end
      k = held(settle(name))
      v = held(settle(expr(args[1])))
      each = ->(kk) { any?(v.type) ? fan(v, effect: true) { |x| put.(kk, x) } : opt?(v.type) ? some(v, -> { put.(kk, NIL) }) { |x| put.(kk, x) } : put.(kk, v); NIL }
      any?(k.type) ? fan(k, effect: true, &each) : each.(k)
      v
    end
    def request_call(me, n, args, used)
      return super unless n.name == :fresh? && args.size == 1 && !n.block && expr(args[0]).type == :response_out
      hold("cx.rt.fresh_by_mark()?", :bool)
    end

    # A hash with nothing in it, where one of some kind is wanted (one side of a choice is `{}` or what an empty list
    # groups into): an empty one of that kind.
    def coerce(v, t, node = nil)
      return hash_new(t[1], t[2]) if hash?(t) && v.type.is_a?(Array) && v.type[0] == :hash && v.type != t && void?(v.type[1]) && !void?(t[1])
      super
    end

    # asset_path("landing/poster.webp"): the address the file's digest gives, known where the app is built.
    def do_asset_path(n, args)
      v = args.size == 1 ? expr(args[0]) : nil
      return picture_address(v) if v && !v.lit.is_a?(String) && v.type != :nil
      nope("asset_path of a name that is worked out", n) unless v && v.lit.is_a?(String)
      from_ruby(ActionController::Base.helpers.asset_path(v.lit))
    end
    # A link to what is one of several kinds (an address out of a hash whose values are texts and words): to the
    # text or record it is; nothing and a word are Rails' to link to.
    def address(v, full: false)
      return super unless any?(v.type)
      settle(fan(held(v)) { |x| %i[nil sym].include?(x.type) ? nope("a link to #{show(x.type)}") : address(x, full:) })
    end

    # form.check_box(:name, { checked: ..., class: ... }, "0", "1"): its options as a hash of their own and the two
    # values it stands for. They were passed over (the box came out plain, with 1 and 0), which was a wrong page.
    def form_field(form, n, args, block)
      return super unless %i[checkbox check_box].include?(n.name) && args.size >= 2 && (args[1].is_a?(Prism::HashNode) || args.size > 2)
      _, cls, sc, = form.type
      obj = cls && V.new(form.code, [:obj, cls])
      # A field's name that is worked out is no name the compiler can write: Rails writes that page.
      attr_name = spelled(expr(args[0])) or nope("form.#{n.name} of a name that is worked out", n)
      opts = expr(args[1])
      nope("form.check_box with options that are #{show(opts.type)}", n) unless opts.type == :options && args.size <= 4
      o = opts.lit.dup
      yes, no = [args[2], args[3]].map { |a| a.nil? ? nil : (expr(a).lit.is_a?(String) ? expr(a).lit : nope("form.check_box with a value that is worked out", n)) }
      checked = o.delete(:checked) or nope("form.check_box with options of its own and no checked:", n)
      nm = sc ? "#{sc}[#{attr_name}]" : attr_name
      id = sc ? "#{sc}_#{attr_name}" : attr_name
      wrap(obj, attr_name) do
        page "<input name=\"#{nm}\" type=\"hidden\" value=\"#{ERB::Util.html_escape(no || "0")}\"#{hidden_end}<input"
        attrs(o)
        page " type=\"checkbox\" value=\"#{ERB::Util.html_escape(yes || "1")}\""
        on = settle(checked)
        nope("form.check_box checked: #{show(on.type)}", n) unless bare(on.type) == :bool || on.type == :nil
        emit "if #{truth(on)} {"
        page " checked=\"checked\""
        emit "}"
        page "#{own_name_id(o, nm, id)} />"
      end
    end

    # <%= Kept.fetch(reader, :key) do %> ... <% end %>: a method of one of the app's own modules written with a block
    # of the page. The block is the method's (it yields to it), as with a helper of the app's own.
    def write_node(x, block = nil, raw = false)
      if block && view? && x.is_a?(Prism::CallNode) && x.block.nil? && (x.receiver.is_a?(Prism::ConstantReadNode) || x.receiver.is_a?(Prism::ConstantPathNode)) &&
         (k = (@app.const(x.receiver.slice.delete_prefix("::"), @fn.mod) rescue nil)).is_a?(Module) && @app.find_def(k, x.name, singleton: true)
        x = (@with_block ||= {}.compare_by_identity)[x] ||= x.copy(block: block)
        block = nil
      end
      super
    end

    # Pair.new(*list), for a Data or Struct with no initialize of its own and a list whose length is only known when
    # it runs: with one thing for each member it is made of them; with any other number, or with what is no list, it
    # is Rails' to say.
    def make(k, n, args)
      one = args.size == 1 && args[0].is_a?(Prism::SplatNode) && args[0].expression
      return super unless one && (data?(k) || struct?(k)) && !@app.find_def(k, :initialize) && !known_length(one)
      list = settle(expr(one))
      return made_of(k, list, n) if arr?(list.type)
      return super unless list.type.is_a?(Array) && list.type[0] == :any && kinds_of(list.type).any? { arr?(_1) }
      settle(fan(list) { |x| arr?(x.type) ? made_of(k, x, n) : nope("#{k.name}.new(*#{show(x.type)})", n) })
    end
    def made_of(k, list, n)
      list = held(list)
      ms = k.members
      whole = "#{arrays(list.type[1])}[#{list.code}.to_u64()]"
      emit "if #{whole}.len() != #{ms.size} { fail cx.rt.elsewhere(\"#{k.name.split("::").last}.new with a list of another length\") }"
      r = fresh(k.name)
      ms.each_with_index { |m, i| set_field(r, :"@#{m}", hold("#{whole}[#{i}]", list.type[1]), n, init: true) }
      emit "#{opool(k.name)}[#{r.code}.to_u64()].fz = true" if data?(k)
      r
    end
  end
  class Compiler
    prepend Answers
  end
  # Rails.application.routes.recognize_path(path): which route a path would go to, and what its parts would be.
  #
  # The routes are tried on the path in their order, as the compiled router tries them on a request: the same tests,
  # written once in a function of their own (recognize_path), with the path's parts standing where the request's do.
  # What comes out is a number for the route and the way it was written (-1: no route, an error as in Rails; -2: a
  # route this cannot be sure of: one with a condition on the request, a mounted app, a part that takes several
  # parts, a rule that cannot be written here). [:controller], [:action] and a part by its name are read by that
  # number. Only routes that answer GET are tried, as recognize_path does when no method is named.
  module Recognized
    def rails_app_call(me, n, args, used)
      return V.new(nil, :route_set) if n.name == :routes && args.empty? && !n.block
      super
    end
    def blood(t) = t == :recognized ? "i64" : super
    def show(t) = { route_set: "the app's routes", recognized: "a recognized path", url_helpers: "the routes' own helpers" }[t] || super
    def static?(v) = v.type == :route_set || v.type == :url_helpers || super
    # Rails.application.routes.url_helpers: a path asked of it by its name, or by public_send with a name the source
    # spells out, or one of the names the file spells (`routes.public_send(step.route)`).
    def url_helpers_call(_me, n, args, used)
      name = n.name.to_s
      no = -> { nope("`#{name}` on the routes' own helpers", n) }
      return offline_route_call(name, args, n) || no[] if name.match?(/_(path|url)\z/)
      no[] unless %i[public_send send].include?(n.name) && args[0] && !n.block
      which = expr(args[0])
      return offline_route_call(which.lit.to_s, args[1..], n) || no[] if which.lit.is_a?(Symbol) || which.lit.is_a?(String)
      which = need(settle(which), :public_send) if opt?(which.type)
      names = File.read(File.join(@app.dir, @fn.file)).scan(/:(\w+_path)\b/).flatten.uniq.select { |x| @app.routes.any? { _1.name == x.delete_suffix("_path") } }
      nope("public_send on the routes' own helpers with #{names.any? ? show(which.type) : "a name its file does not spell"}", n) unless names.any? && %i[sym str].include?(which.type)
      x = held(settle(which))
      arm = lambda do |i|
        next Thunk.new(-> { emit "if true { fail cx.rt.elsewhere(\"a path asked of the routes by a name its file does not spell\") }"; V.new("0", :never) }, n.location) if i == names.size
        Thunk.new(-> { branch(-> { "cx.rt.same(#{x.code}, #{text(names[i])})" }, Thunk.new(-> { settle(offline_route_call(names[i], args[1..], n) || no[]) }, n.location), arm[i + 1], used) }, n.location)
      end
      expr(arm[0], used:)
    end
    def typed_call(me, n, args, used)
      return V.new(nil, :url_helpers) if me.type == :route_set && n.name == :url_helpers && args.empty? && !n.block
      if me.type == :route_set
        ok = n.name == :recognize_path && args.size.between?(1, 2) && !n.block
        more = ok && args[1] ? (args[1].is_a?(Prism::KeywordHashNode) && expr(args[1]).lit) : {}
        nope("`#{n.name}` on the app's routes", n) unless ok && more && (more.keys - [:method]).empty? && (more[:method].nil? || more[:method].lit.to_s.downcase == "get")
        # No path at all is the root, as Rails takes it.
        path = settle(expr(args[0]))
        path = from_ruby("") if path.type == :nil
        path = V.new("(#{path.code} ?? #{text("")})", :str) if path.type == [:opt, :str] || path.type == [:opt, :safe]
        path = held(path)
        nope("recognize_path(#{show(path.type)})", n) unless %i[str safe].include?(path.type)
        got = hold("#{recognizer}(mut cx, #{path.code})?", :int)
        # No route takes it: the error Rails raises, which the app may catch.
        emit "if #{got.code} == 0 - 1 { cx.rt.app_err = #{error_id(ActionController::RoutingError)}\nfail cx.rt.raise(.Error, \"No route matches the path\") }"
        emit "if #{got.code} < 0 { fail cx.rt.elsewhere(\"recognize_path of a path that may be a route's with a condition of its own\") }"
        return V.new(got.code, :recognized)
      end
      if me.type == :recognized
        k = args.size == 1 && n.name == :[] && !n.block ? expr(args[0]).lit : nil
        nope("`#{n.name}` on a recognized path", n) unless k.is_a?(Symbol)
        return recognized_part(me, k, n)
      end
      super
    end
    SHAPES = 8
    def recognized_routes = @app.in_order.each_with_index.select { |r, _| r.verb.empty? || r.verb.split("|").include?("GET") }
    # The function that tries the routes: the place of the route in their order, times SHAPES, and which of its ways.
    def recognizer
      key = [:recognize_path]
      return "recognize_path" if @fns.key?(key)
      function(key, "recognize_path", args: { path: :str }, file: "config/routes.rb", kind: :module, mod: Object) do
        emit "let old: Vec<rt.S> = []"
        emit "let cut = cx.rt.cut"
        emit "cx.rt.path_aside(v_path, mut old)"
        emit "let n = cx.rt.segs.len()"
        emit "let got: i64 = 0 - 1"
        recognized_routes.each do |r, at|
          app = r.journey.app
          conds = app.respond_to?(:constraints) ? app.constraints : (app.instance_variable_get(:@constraints) || [])
          plain = r.controller && r.action && app.respond_to?(:dispatcher?) && app.dispatcher? && conds.empty?
          # A route with a condition on the request, at a path that is written out (a root for one host): Rails asks the
          # condition of a request it makes up from the path alone, so what it says is the same each time. It is asked
          # now, and again at the start.
          if !plain && conds.any? && r.controller && r.action && r.shapes.size == 1 && !r.shapes[0].open && r.shapes[0].parts.all? { |p| p.all?(String) }
            place = Rails.application.routes.routes.to_a.index { _1.equal?(r.journey) }
            if place
              ask = ["route_takes", place, "/" + r.shapes[0].parts.map(&:join).join("/")]
              says = facts.answer(ask)
              facts.same(ask, "whether a route with a condition takes the path #{ask[2]}")
              next if says == false
              plain = says == true
            end
          end
          # A redirect is passed over; anything else that is no plain route may take the path or not.
          next if !plain && conds.empty? && app.respond_to?(:engine?) && !app.engine? && !app.dispatcher?
          nope("recognize_path with a route written in more than #{SHAPES} ways") if r.shapes.size > SHAPES
          r.shapes.each_with_index do |s, k|
            sure = plain && !s.open
            tests = ["got == 0 - 1", s.open ? "n >= #{s.parts.size}" : "n == #{s.parts.size}"]
            s.parts.each_with_index do |p, i|
              last = !s.open && i == s.parts.size - 1
              if p.all?(String) then tests << (last && s.format ? "cx.rt.ends(#{i}, #{q(p.join)})" : "cx.rt.is(#{i}, #{q(p.join)})")
              elsif p.one? && p[0].is_a?(Symbol) then tests << "cx.rt.named(#{i}, #{last && s.format}, #{r.needs.key?(p[0])})"
              else
                sure = false
                tests << "cx.rt.begins(#{i}, #{q(p[0])})" if p[0].is_a?(String)
              end
            end
            emit "if #{tests.join(" && ")} {"
            closing = 0
            r.needs.each do |name, re|
              i = s.parts.index([name]) or next
              test = (re.is_a?(Regexp) && fits("cx.rt.part(#{i})", re) rescue nil)
              unless test then sure = false; next end
              emit "if #{fits("cx.rt.segs[#{i}]", re)} { cx.rt.cut = .None }" if s.format && i == s.parts.size - 1
              emit "if #{test} {"
              closing += 1
            end
            emit "got = #{sure ? at * SHAPES + k : "0 - 2"}"
            # Only a way that has a format may have found one: what an earlier try left is put away.
            emit "cx.rt.cut = .None" unless s.format && s.parts.any?
            emit "}" * (closing + 1)
          end
        end
        emit "cx.rt.path_back(old, cut)"
        V.new("got", :int)
      end
      "recognize_path"
    end
    # One thing of what was recognized, by the number of the route and its way.
    def recognized_part(me, k, n)
      routes = recognized_routes
      if %i[controller action].include?(k)
        names = Array.new(@app.in_order.size, "")
        routes.each { |r, at| names[at] = (k == :controller ? r.controller : r.action).to_s }
        return hold("cx.rt.line_of(#{text(names.join("\n"))}, #{me.code} / #{SHAPES})", :str)
      end
      # Where the part of that name stands in each route's ways: a letter for each, 'a' where it has none, 'z' where
      # the route says the value itself (defaults: { format: :json }).
      table = +"a" * (@app.in_order.size * SHAPES)
      said = Array.new(@app.in_order.size, "")
      routes.each do |r, at|
        said[at] = r.defaults[k].to_s if r.defaults.key?(k)
        r.shapes.each_with_index do |s, j|
          i = s.parts.index([k])
          table[at * SHAPES + j] = i && i < 24 ? (98 + i).chr : (i ? (nope("recognize_path's #{k}, far along a route", n)) : r.defaults.key?(k) ? "z" : "a")
        end
      end
      out = tmp
      emit "let #{out}: Option<rt.S> = .None"
      if k == :format
        # What stands after the dot of the last part, or what the route says.
        emit "#{out} = cx.rt.seen_format()"
        emit "if #{out}.is_none() && cx.rt.plural_form(#{text(table)}, #{me.code}) == 25 { #{out} = .Some(cx.rt.line_of(#{text(said.join("\n"))}, #{me.code} / #{SHAPES})) }" if table.include?("z")
        return V.new(out, [:opt, :str])
      end
      return Ruby::NIL unless table.match?(/[^a]/)
      at = tmp
      emit "let #{at}: i64 = cx.rt.plural_form(#{text(table)}, #{me.code})"
      emit "if #{at} == 25 { #{out} = .Some(cx.rt.line_of(#{text(said.join("\n"))}, #{me.code} / #{SHAPES})) }" if table.include?("z")
      emit "if #{at} > 0 && #{at} < 25 { #{out} = .Some(cx.rt.seen_part((#{at} - 1).to_u64())?) }"
      V.new(out, [:opt, :str])
    end
  end
  class Compiler
    prepend Recognized
  end

  # The keys of the app's cookies and a cookie of each kind made by the app's own jar, asked at the build and at every
  # start (facts.rb). The keys are what the app's own key generator gives for the app's own salts: an app whose
  # generator was made before its settings were applied derives with another digest than its settings say.
  module Facts::Asks
    module_function
    def cookie_key(_app, which)
      d = Rails.application.config.action_dispatch
      kg = Rails.application.key_generator
      key = which == "session" ? kg.generate_key(d.authenticated_encrypted_cookie_salt, ActiveSupport::MessageEncryptor.key_len(d.encrypted_cookie_cipher || "aes-256-gcm")) : kg.generate_key(d.signed_cookie_salt)
      key.unpack1("H*")
    end
    def cookie_sample(app, which)
      jar = ActionDispatch::Request.new(Rails.application.env_config.merge("rack.url_scheme" => "https", "HTTP_HOST" => "sample.invalid", "REQUEST_METHOD" => "GET", "PATH_INFO" => "/")).cookie_jar
      if which == "signed"
        jar.signed[:bor_sample] = "sample"
        jar[:bor_sample].to_s
      else
        jar.encrypted[app.session_name] = { value: { "bor_sample" => "sample" } }
        jar[app.session_name].to_s
      end
    end
    def cookie_ways(_app)
      d = Rails.application.config.action_dispatch
      [d.signed_cookie_digest.to_s, d.encrypted_cookie_cipher.to_s, d.cookies_serializer.to_s, d.use_authenticated_cookie_encryption.to_s]
    end
  end
end
