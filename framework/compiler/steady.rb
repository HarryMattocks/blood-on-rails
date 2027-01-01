module Bor
  # More of what a page reads that is the same for as long as the server runs: what a method makes of the page's
  # language, the address of a stylesheet named while the page runs, where the app stands, code kept as a setting.
  module Steadily
    NIL = V.new(".None", :nil).freeze

    # `Strings.bundle(Locales.current.code)`: compiled pages have one language, the app's own. What the method makes of
    # it, when it reads nothing of the request, is asked when the server starts; another language is Rails'.
    def setting(mod, n, args)
      super || in_the_language(mod, n, args) || for_the_controller(mod, n, args)
    end
    # `PageVersion.for(controller_path)` where the path is known only when the page runs: worked out when the server
    # starts, for every controller the app has a route to.
    def for_the_controller(mod, n, args)
      return unless mod.is_a?(Module) && Module.instance_method(:name).bind_call(mod) && mod.method(:name).arity.zero? && n.block.nil? && args.size == 1 && args[0].is_a?(Prism::CallNode) && args[0].name == :controller_path && !(n.respond_to?(:safe_navigation?) && n.safe_navigation?)
      d = @app.find_def(mod, n.name, singleton: true) or return
      ps = d.node.parameters
      return unless ps && ps.requireds.size == 1 && ps.optionals.empty? && ps.rest.nil? && ps.keywords.empty? && ps.block.nil?
      ok, = @app.steady(mod, n.name)
      return unless ok
      v = held(settle(expr(args[0])))
      return unless v.type == :str && v.lit.nil?
      paths = @app.routes.map(&:controller).uniq.sort_by(&:b)
      said = Facts::Asks.for_controllers(@app, mod.name, n.name.to_s, paths)
      return unless said.all?(String)
      names = facts.value(["listed", paths], "the controllers") or return
      made = facts.value(["for_controllers", mod.name, n.name.to_s, paths], "#{mod.name}.#{n.name}") or return
      at, x = tmp, tmp
      emit "let #{at} = cx.facts.place(cx.rt, #{names}, #{v.code})"
      emit "let .Some(#{x}) = #{at} else { fail cx.rt.elsewhere(\"a controller that had no route when the server started\") }"
      hold("cx.facts.nth(#{made}, #{x})", :str)
    end
    LANGUAGE = %i[locale lang language locale_code].freeze
    def in_the_language(mod, n, args)
      called = Module.instance_method(:name).bind_call(mod) if mod.is_a?(Module)
      return unless called && n.block.nil? && args.size == 1 && !(n.respond_to?(:safe_navigation?) && n.safe_navigation?)
      return if [Prism::SplatNode, Prism::KeywordHashNode, Prism::BlockArgumentNode].any? { args[0].is_a?(_1) }
      d = @app.find_def(mod, n.name, singleton: true) or return
      ps = d.node.parameters
      return unless ps && ps.requireds.size == 1 && ps.optionals.empty? && ps.rest.nil? && ps.keywords.empty? && ps.block.nil? && LANGUAGE.include?(ps.requireds[0].respond_to?(:name) && ps.requireds[0].name)
      return unless d.node.slice.match?(/\bI18n\b/)
      ok, = @app.steady(mod, n.name)
      return unless ok
      v = held(settle(expr(args[0])))
      return v if v.type == :never
      nope("#{called}.#{n.name} of #{show(v.type)}", n) unless %i[sym str].include?(bare(v.type))
      if langs.size > 1
        # What it gives for each of the app's languages is asked now; which of them is known when the page is made.
        v = held(need(v, n.name))
        asks = langs.map { |l| ["call", called, n.name.to_s, [Facts::Asks.pack(v.type == :str ? l.to_s : l)]] }
        arms = asks.map { |ask| lines { real(settled(Facts::Asks.run(@app, ask), ask, [], "#{called}.#{n.name}")) } }
        t = arms.map { _2.type }.reduce { |a, b| join(a, b) }
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        arms.each_with_index do |(code, x), i|
          emit "#{"} else " if i.positive?}if cx.rt.same(#{v.code}, #{text(langs[i].to_s)}) {"
          @fn.lines.concat(code)
          emit "#{out} = #{coerce(x, t).code}"
        end
        emit "} else { fail cx.rt.elsewhere(\"a language the app does not have\") }"
        return V.new(out, t)
      end
      own = v.type == :str ? I18n.default_locale.to_s : I18n.default_locale
      v = held(need(v, n.name))
      emit "if !cx.rt.same(#{v.code}, #{text(own.to_s)}) { fail cx.rt.elsewhere(\"a language other than the app's own\") }"
      ask = ["call", called, n.name.to_s, [Facts::Asks.pack(own)]]
      settled(Facts::Asks.run(@app, ask), ask, [], "#{called}.#{n.name}")
    end

    # A lambda kept as a setting, which reads nothing of the place it was written in.
    def from_ruby(x)
      v = super
      return v unless v.nil? && x.is_a?(Proc)
      f, = x.source_location
      return unless f && !@app.framework?(f) && Bor.there?(f)
      node, file = proc_node(x)
      return unless node && taken_along(node).none? { x.binding.local_variables.include?(_1) }
      mod = x.binding.receiver.is_a?(Module) ? x.binding.receiver : Object
      V.new(nil, :proc, Blk.new(node, { vars: {}, me: nil, cls: nil, mod:, kind: :module, file:, prefix: "k_", ret: nil, blk: nil }, nil, x.lambda?, nil))
    rescue ArgumentError
      nil
    end

    # stylesheet_path(name), of a sheet named while the page runs: every sheet the app has is known.
    def do_stylesheet_path(n, args)
      nope("stylesheet_path with options", n) unless args.size == 1
      facts.same(["sheets"], "the app's stylesheets")
      h = ActionController::Base.helpers
      name = held(need(settle(expr(args[0])), :stylesheet_path))
      return name if name.type == :never
      return from_ruby(h.stylesheet_path(name.lit.to_s)) if name.lit.is_a?(String) || name.lit.is_a?(Symbol)
      table = sheet_table
      at = hash_get(table, name)
      r = tmp
      emit "let .Some(#{r}) = #{held(at).code} else { fail cx.rt.elsewhere(\"a stylesheet the app has no file for\") }"
      V.new(r, :str)
    end

    def class_call(me, n, args, used)
      if me.type[1] == CGI && n.name == :unescape && args.size == 1
        s = held(need(settle(expr(args[0])), :unescape))
        return s if s.type == :never
        nope("CGI.unescape of #{show(s.type)}", n) unless %i[str safe].include?(s.type)
        return hold("cx.rt.cgi_unescape(#{s.code})?", :str)
      end
      super
    end
    # Rails.root.to_s, asked where the app is served.
    def rails_root_call(me, n, args, used)
      return fact(["root"], "where the app stands", n) if n.name == :to_s && args.empty? && me.lit.is_a?(Array) && me.lit.empty?
      super
    end
    # A value object that has an initialize of its own is given its things by name, however they were written.
    def make(k, n, args)
      if data?(k) && @app.find_def(k, :initialize) && args.none? { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::BlockArgumentNode) } && args.any?
        vals, = arguments(args)
        nope("wrong number of arguments for #{k.name}.new", n) if vals.size > k.members.size || vals.any? { _1.type.is_a?(Array) && _1.type[0] == :splat_of }
        named = V.new(nil, :options, k.members.zip(vals).first(vals.size).to_h)
        return super(k, n, [given_names(named, n)])
      end
      # Tags.new(*pair): as many as it takes, or Ruby's error.
      if (data?(k) || struct?(k)) && !@app.find_def(k, :initialize) && args.size == 1 && args[0].is_a?(Prism::SplatNode) && args[0].expression
        l = held(real(expr(args[0].expression)))
        if arr?(l.type) && !tup?(l.type) && l.type[1] != :nil
          emit "if #{slot(arrays(l.type[1]), l)}.len() != #{k.members.size} { fail cx.rt.elsewhere(\"another number of things than #{k.name} takes\") }"
          vals = k.members.each_index.map { |i| given(hold("#{slot(arrays(l.type[1]), l)}[#{i}]", l.type[1]), n) }
          return super(k, n, vals)
        end
        return super(k, n, spread(l, 0).map { given(_1, n) }) if tup?(l.type)
      end
      super
    end
    NamedGiven = Struct.new(:v, :location)
    def given_names(options, n) = NamedGiven.new(options, n.location)
    def arguments(args) = args.size == 1 && args[0].is_a?(NamedGiven) ? [[], args[0].v.lit] : super
  end
  class Compiler
    prepend Steadily
  end
  module Facts::Asks
    module_function
    def root(_app) = Rails.root.to_s
    def listed(_app, words) = words
    # What a route's own conditions say of a request made up from a path, as recognize_path makes one.
    def route_takes(_app, place, path)
      r = Rails.application.routes.routes.to_a[place]
      req = ActionDispatch::Request.new(Rack::MockRequest.env_for(path, method: "GET"))
      r.app.matches?(req) && r.app.dispatcher? ? true : false
    rescue StandardError
      "other"
    end
    def for_controllers(_app, mod, name, paths) = paths.map { |x| Object.const_get(mod).public_send(name, x) }
  end
end
