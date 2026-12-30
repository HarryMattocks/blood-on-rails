module Bor
  # Every route of the app, in order, as Rails' own router would find it. The compiled program must know the routes it does
  # not serve too: an address that belongs to one of them is not for a later route that would also fit.
  class App
    # A way an address can be written: `parts` of [literal texts and :names], an optional format at the end, or a prefix only.
    Shape = Struct.new(:parts, :format, :open, keyword_init: true)

    def shapes(journey)
      optional_format = false
      walk = lambda do |n|
        case n.type
        when :CAT then walk[n.left].product(walk[n.right]).map { _1 + _2 }
        when :GROUP
          inner = n.left
          if inner.to_s == ".:format" then optional_format = true; [[]] else [[]] + walk[inner] end
        when :SLASH then [["/"]]
        when :DOT then [["."]]
        when :LITERAL then [[n.left.to_s]]
        when :SYMBOL then [[n.left.to_s.delete_prefix(":").to_sym]]
        when :STAR then [[:*]]
        when :OR then n.children.flat_map { walk[_1] }
        else [[:*]] end
      end
      walk[journey.path.spec].map do |tokens|
        parts = tokens.slice_when { |a, _| a == "/" }.map { |s| s.reject { _1 == "/" } }.reject(&:empty?)
        parts = parts.map { |p| p.chunk_while { |a, b| a.is_a?(String) && b.is_a?(String) }.flat_map { |c| c[0].is_a?(String) ? [c.join] : c } }
        star = parts.index { _1.include?(:*) }
        Shape.new(parts: star ? parts.first(star) : parts, format: optional_format, open: !!star || !journey.path.anchored)
      end
    end

    private

    def route(r)
      return nil if r.internal
      c, a = r.defaults[:controller], r.defaults[:action]
      # Redirects, mounted apps, routes with a condition on the request: Rails' to answer, but they stand in the order.
      plain = c && a && r.app.respond_to?(:dispatcher?) && r.app.dispatcher? && r.app.is_a?(ActionDispatch::Routing::RouteSet::Dispatcher)
      spec = r.path.spec.to_s.delete_suffix("(.:format)")
      segs = spec.split("/").reject(&:empty?)
      if spec.start_with?("(/:") && (name = spec[/\A\(\/:(\w+)\)/, 1]) then segs = ["?#{name}"] + spec.delete_prefix("(/:#{name})").split("/").reject(&:empty?) end
      # The front page of an app with a language in front: /(:locale)
      segs = ["?#{$1}"] if spec =~ /\A\/\(:(\w+)\)\z/
      route = Route.new(verb: r.verb.to_s, segs:, controller: c, action: a, name: r.name, needs: r.path.requirements.dup, defaults: r.defaults.except(:controller, :action), format: r.path.spec.to_s.end_with?("(.:format)") || nil)
      route.shapes, route.journey = shapes(r), r
      (@order ||= []) << route
      plain ? route : nil
    end

    public

    def in_order = @order
    # Which part of the address each plain argument of `team_path(a, b)` fills. Rails is asked: apps change this rule.
    def filled(route, count, named)
      h = ActionDispatch::Routing::RouteSet::NamedRouteCollection::UrlHelper.allocate
      h.send(:handle_positional_args, {}, named.to_h { [_1, nil] }, (0...count).to_a, {}, route.journey.segment_keys).select { |_, i| i.is_a?(Integer) }
    end
  end

  class Compiler
    # Whether a route can be told apart exactly; if not, Rails tells.
    def told_apart?(r)
      r.shapes.all? { |s| !s.open && s.parts.all? { |p| p.one? || p.all?(String) } }
    end

    # Finds the route as Rails does: in order, the first that fits. A route that is not compiled ends the search as well.
    def dispatch(table)
      @route_no = nil
      done = table.to_h { |r, f| [r.object_id, [f]] }
      out = ["fn dispatch(mut cx: Cx) -> Option<i64> needs { #{NEEDS} } fails { rt.Raise } {", "let n = cx.rt.segs.len()"]
      @app.in_order.each do |r|
        f = done[r.object_id]
        verbs = r.verb.empty? ? [] : r.verb.split("|")
        r.shapes.each_with_index do |s, k|
          tests = []
          tests << (verbs.one? ? "cx.rt.method == #{q(verbs[0])}" : "(#{verbs.map { "cx.rt.method == #{q(_1)}" }.join(" || ")})") if verbs.any?
          tests << (s.open ? "n >= #{s.parts.size}" : "n == #{s.parts.size}")
          s.parts.each_with_index do |p, i|
            last = !s.open && i == s.parts.size - 1
            if p.all?(String) then tests << (last && s.format ? "cx.rt.ends(#{i}, #{q(p.join)})" : "cx.rt.is(#{i}, #{q(p.join)})")
            elsif f then tests << "cx.rt.named(#{i}, #{last && s.format}, #{r.needs.key?(p[0])})"
            else
              # Not ours: enough to know that it may be that route's.
              tests << "cx.rt.begins(#{i}, #{q(p[0])})" if p[0].is_a?(String)
              tests << "cx.rt.named(#{i}, #{last && s.format}, #{r.needs.key?(p[0])})" if p.one?
            end
          end
          # Where it begins with the optional part, usually a language, the page is Rails' for now.
          given = s.parts.flatten.grep(Symbol)
          ours = f && !(r.segs[0].to_s.start_with?("?") && given.include?(r.segs[0][1..].to_sym))
          out << "if #{tests.join(" && ")} {"
          rules = r.needs.select { |n, re| s.parts.include?([n]) && (f || (fits("x", re) rescue false)) }
          closing = nil
          if rules.any?
            rules.each do |n, re|
              i = s.parts.index([n])
              # As the pattern takes all it can, a format is only what the rule does not take.
              out << "if #{fits("cx.rt.segs[#{i}]", re)} { cx.rt.cut = .None }" if s.format && i == s.parts.size - 1
              out << "if #{fits("cx.rt.part(#{i})", re)} {"
            end
            closing = "}" * rules.size
          end
          if ours
            out << "cx.rt.route_format(#{s.format && s.parts.any? ? "true" : "false"})"
            s.parts.each_with_index { |p, i| out << "cx.rt.path_param(#{text(p[0].to_s)}, #{i})?" if p[0].is_a?(Symbol) }
            r.defaults.each do |n, v|
              next if given.include?(n)
              if n == :format then out << "if !cx.rt.format_given { cx.rt.format = #{text(v.to_s)}\ncx.rt.format_given = true\ncx.rt.vary = false }"
              else out << "cx.rt.fixed_param(#{text(n.to_s)}, #{text(v.to_s)})" end
            end
            out << "cx.rt.own = #{@app.routes.index { _1.equal?(r) } || 4_294_967_295}"
            out << "cx.rt.worth(#{@route_no = (@route_no || -1) + 1})?" if f[0]
            out << (f[0] ? "return #{f[0]}(mut cx)?" : "cx.rt.lit(#{q(%(<!DOCTYPE html><html><body style="background-color: green"></body></html>))})\ncx.rt.ctype = \"text/html; charset=utf-8\"\nreturn .None")
          else out << "fail cx.rt.raise(.NoRoute, \"a route that is not compiled\")" end
          out << closing if closing
          out << "}"
        end
      end
      out << "fail cx.rt.raise(.NoRoute, \"no route\")" << "}"
    end
    # A route's pattern for one part: words are compared, the rest is a program for the pattern.
    def fits(part, re)
      words = re.source.split("|")
      if re.options & Regexp::IGNORECASE == 0 && words.all? { _1.match?(/\A[\w-]+\z/) || _1.match?(/\A(?:\w|\\-|-)+\z/) } then return words.map { "std.bytes.eq(cx.rt.view(#{part}), #{q(_1.gsub("\\-", "-"))})" }.join(" || ") end
      return "(try cx.rt.rx(#{text(Rx.compile(Regexp.new("\\A(?:#{re.source})\\z", re.options)))}, #{part})) is .Ok(true)"
    end
  end
end
