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
      return if %i[nil never].include?(v.type) || !(kinds_of(v.type) & %i[str safe]).any?
      emit "if cx.rt.out.len() == #{at} {"
      any?(v.type) ? fan(v, effect: true) { |x| write(x) if %i[str safe].include?(x.type); NIL } : write(v)
      emit "}"
    end

    # A tag's option that is a list or a hash, as Rails writes it: `class:` takes what is there and true, any other a
    # list joined by spaces; inside data: such a value is JSON.
    def attrs(opts)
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
          nope("#{prefix}: a hash that holds #{show(x.type)}") unless %i[str sym safe int bool].include?(x.type)
          page " #{prefix}-"
          write(V.new("cx.rt.tr(#{k.code}, #{text("_")}, #{text("-")})", :str))
          page "=\""
          write(x.type == :bool ? V.new(nil, :str, nil, [x]) : x.type == :safe ? V.new(x.code, :str) : x)
          page "\""
        end
        v = real(v)
        if any?(v.type) then fan(v, effect: true) { |y| one.(y); NIL }
        elsif opt?(v.type) then some(held(v)) { |y| one.(y) }
        else one.(v) end
      end
    end
    def attr(name, v, data: false)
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
      (@strict ||= {})[v.file] ||= begin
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
        nope("a partial whose locals are not all named ones (#{v.file})") if ps != :none && (ps.requireds.any? || ps.optionals.any? || ps.rest || ps.keyword_rest)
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
    def write_tag_render(n, args, block)
      o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
      if o[:layout] && block && args.size == 1
        name = o[:layout].lit or nope("render layout: with a name that is worked out", n)
        return partial_here(name.to_s, o[:locals] ? o[:locals].lit : {}, blk_of(block))
      end
      first = args[0].is_a?(Prism::KeywordHashNode) ? nil : expr(args[0])
      return super unless first && first.type == :str && first.lit.nil?
      shape = first.parts ? Regexp.new("\\A" + first.parts.map { _1.is_a?(String) ? Regexp.escape(_1) : "[^/]+" }.join + "\\z") : nope("render of a name that is wholly worked out", n)
      nope("render of a name with no fixed folder", n) unless first.parts[0].is_a?(String) && first.parts[0].include?("/")
      format = @fn.format || "html"
      # Not the same partial in another language (_terms.fr.html.erb): which of those is used is Rails' to say, by the page's language.
      names = @app.views.keys.filter_map { |path, f| next unless f == format && File.basename(path).start_with?("_") && !File.basename(path).include?("."); nm = "#{File.dirname(path)}/#{File.basename(path)[1..]}"; nm if nm.match?(shape) }.uniq.sort
      nope("render of #{first.parts.map { _1.is_a?(String) ? _1 : "..." }.join}: no such partial", n) if names.empty?
      nope("render of one of #{names.size} partials", n) if names.size > 200
      s = held(settle(first))
      locals = o[:locals] ? o[:locals].lit : o.except(:partial)
      names.each_with_index do |nm, i|
        emit "#{"} else " if i.positive?}if cx.rt.same(#{s.code}, #{text(nm)}) {"
        # One that takes other locals, or cannot be compiled, is Rails' when it is the one asked for.
        code, = lines { or_rails(n) { partial(nm, locals); NIL } }
        @fn.lines.concat(code)
      end
      emit "} else { fail cx.rt.elsewhere(\"a partial that is not there\") }"
    end
    # A partial written out where it is rendered, so that it can yield to a block.
    def partial_here(name, locals, blk)
      dir, base = name.include?("/") ? [File.dirname(name), File.basename(name)] : [view_dir(name), name]
      format = @fn.format || "html"
      v = @app.view("#{dir}/_#{base}", format) or nope("no template #{dir}/_#{base}.#{format}")
      ps = strict_locals(v)
      if ps
        keys = ps == :none ? [] : ps.keywords
        (locals.keys - keys.map(&:name)).each { nope("unknown local: :#{_1} for #{v.file}") }
        keys.grep(Prism::RequiredKeywordParameterNode).each { nope("missing local: :#{_1.name} for #{v.file}") unless locals.key?(_1.name) }
      end
      @fn.frames += 1
      vars = locals.to_h { |k, x| [k, static?(x) || x.parts ? x : held(settle(x))] }
      ctx = { vars:, file: v.file, prefix: "#{@fn.prefix}p#{@fn.frames}_", ret: nil, blk: blk || :none, def_node: nil }
      with_ctx(ctx) do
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

    # ---------- the address of the page itself ----------

    # `url_for(only_path: false, host: ...)`: the page's own address. Rails makes it from the route that answers and
    # from what the address gave for its parts; which route and which parts is asked of Rails while building.
    def page_address(n, opts)
      opts = opts.dup
      only = opts.delete(:only_path)
      nope("url_for with only_path worked out", n) unless only.nil? || [true, false].include?(only.lit)
      base = %i[host protocol port].select { opts.key?(_1) }.to_h { [_1, opts.delete(_1)] }
      nope("url_for with #{opts.keys.join(", ")}", n) unless opts.empty?
      rs = routes_here.select { _1.verb.to_s.match?(/GET/i) }
      nope("url_for on a page with #{rs.size} routes", n) unless rs.size == 1
      r = rs[0]
      mark = ->(k) { "bor0#{k}0bor" }
      recall = { controller: r.controller, action: r.action }.merge(r.journey.required_parts.to_h { [_1, mark.(_1)] })
      got = Rails.application.routes.formatter.generate(nil, recall.slice(:controller, :action, :id), recall)
      nope("url_for: Rails finds no route for the page", n) unless got.is_a?(ActionDispatch::Journey::Formatter::RouteWithParams) && got.instance_variable_get(:@route).equal?(r.journey) &&
                                                                  got.path(nil) == r.journey.format(recall.except(:controller, :action))
      vals = r.journey.required_parts.to_h { |k| [k, need(expr(Prism.parse("params[:#{k}]").value.statements.body[0]), :to_param)] }
      return link_for(r, [], vals, full: false) if only.nil? || only.lit
      return link_for(r, [], vals, full: true) if base.empty?
      settle(V.new(nil, :str, nil, [link_base(base), link_for(r, [], vals, full: false)]))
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
        a.type == :nil ? own.call : some(held(a), own) { |x| emit "#{r} = cx.rt.current_page(#{x.code})" }
        return V.new(r, :bool)
      end
      nope("current_page?(#{show(a.type)})", n) unless %i[str safe].include?(a.type)
      hold("cx.rt.current_page(#{a.code})", :bool)
    end
    # The route's own pattern, as `request.route_uri_pattern` has it.
    def route_pattern(n)
      specs = routes_here.map { _1.journey.path.spec.to_s }.uniq
      nope("route_uri_pattern on a page with #{specs.size} routes", n) unless specs.size == 1
      from_ruby(specs[0])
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
      mark = opts[:delimiter] ? settle(opts[:delimiter]) : from_ruby(I18n.t(:"number.format.delimiter", locale: t_lang, default: ","))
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
      c = Object.const_get(me.type[1])
      bare = (@bare ||= {}.compare_by_identity)[n] ||= n.copy(receiver: nil, call_operator_loc: nil)
      return free_call(bare, args, used) if view?
      if !c._helper_methods.include?(n.name) && (d = @app.find_def(c._helpers, n.name))
        vals, named = arguments(args)
        return call_def(d, nil, vals, n, kind: :view, mod: d.owner, named:)
      end
      given = args.map { |a| a.is_a?(Prism::KeywordHashNode) || a.is_a?(Prism::BlockArgumentNode) ? a : given(settle(expr(a)), a) }
      with_ctx(ctx_now.merge(kind: :view)) { free_call(bare, given, used) }
    end

    def do_helpers(_n, args) = args.empty? && @fn.kind == :controller ? V.new("0", [:helpers, @fn.cls]) : nil

    # `render html: text`: the text as the whole answer, with no layout; a text that is not HTML is escaped.
    def do_render(n, args)
      o = args.last
      return super unless !view? && args.size == 1 && o.is_a?(Prism::KeywordHashNode) && (h = o.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "html" })
      rest = (o.elements - [h]).to_h { |a| [a.key.is_a?(Prism::SymbolNode) ? a.key.unescaped.to_sym : nope("render html: with this", n), expr(a.value)] }
      nope("render html: with #{(rest.keys - %i[status layout]).join(", ")}", n) unless (rest.keys - %i[status layout]).empty? && (!rest.key?(:layout) || rest[:layout].lit == false)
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
      # hold, so the block is the page. The key is worked out all the same, as Rails works it out before it looks.
      if n.receiver.nil? && n.block.is_a?(Prism::BlockNode) && view? && %i[cache cache_if cache_unless].include?(n.name) && !@fn.vars.key?(n.name)
        args.each { |a| a.is_a?(Prism::KeywordHashNode) ? expr(a).lit.each_value { settle(_1) } : real(expr(a)) }
        call_block(blk_of(n.block), [])
        return NIL
      end
      if n.receiver.nil? && !n.block && %i[controller view].include?(@fn.kind) && !@fn.vars.key?(n.name)
        return page_here(n, args) if n.name == :current_page?
        if n.name == :url_for && args.size == 1 && args[0].is_a?(Prism::KeywordHashNode)
          o = arguments(args)[1]
          return page_address(n, o) if (o.keys - %i[only_path host protocol port]).empty?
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
    def on_self_node(n) = @fn.kind == :view && @fn.me.nil? ? V.new("0", [:helpers, @fn.cls]) : super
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
    def write_tag_stylesheet_link_tag(n, args, b)
      return super unless args.any?(Prism::SplatNode)
      o = options_of(args)
      h = ActionController::Base.helpers
      sheets = Rails.application.assets.load_path.assets.select { _1.logical_path.to_s.end_with?(".css") }.to_h { |a| [a.logical_path.to_s.delete_suffix(".css"), h.path_to_stylesheet(a.logical_path.to_s.delete_suffix(".css"))] }
      facts.same(["sheets"], "the app's stylesheets")
      table = from_ruby(sheets)
      first = tmp
      emit "let #{first} = true"
      one = ->(name) do
        name = held(need(settle(name), :stylesheet_link_tag))
        href = held(need(hash_get(to_hash(table), name), :stylesheet_link_tag_of_a_sheet_that_is_not_there))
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
