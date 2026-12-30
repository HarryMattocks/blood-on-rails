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
      if n.name == :respond_to? && args.size.between?(1, 2) && expr(args[0]).lit == :to_unsafe_h
        return V.new("true", :bool, true) if %i[params query_params].include?(me.type)
        return V.new("false", :bool, false) if hash?(real_type(me)) || me.type == :options
      end
      return super unless me.type == :answer_text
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
      emit "} else { fail cx.rt.elsewhere(\"a partial that is not there\") }"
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
  end
  class Compiler
    prepend Answers
  end
end
