require "uri"

module Bor
  # URI.parse and what is asked of an address afterwards. The text is taken apart by Ruby's own two patterns (URI and
  # relative reference of RFC 3986, compiled like any pattern of the app), and the parts are kept as Ruby's URI keeps
  # them. http and https addresses and those of no known scheme are done here; any other scheme is Rails' to read.
  module Uris
    NIL = V.new(".None", :nil).freeze
    PARTS = %i[kind scheme userinfo host port path opaque query fragment]
    PORTS = { 1 => 80, 2 => 443 }

    def blood(t) = t == :uri ? "u32" : super
    def ruby_kind(t) = t == :uri ? [URI::Generic] : super
    def uri_pool = (@pools["t_uri"] = "(i64, Option<rt.S>, Option<rt.S>, Option<rt.S>, Option<i64>, Option<rt.S>, Option<rt.S>, Option<rt.S>, Option<rt.S>)"; "cx.t_uri")
    def upart(me, name) = "#{uri_pool}[#{me.code}.to_u64()].#{PARTS.index(name)}"
    def uri_fail(k, msg)
      emit "cx.rt.app_err = #{error_id(k)}"
      emit "if true { fail cx.rt.raise(.Error, #{q(msg)}) }"
    end

    def class_call(me, n, args, used)
      return super unless me.type[1].equal?(URI) && %i[parse].include?(n.name) && args.size == 1
      parsed(expr(args[0]), n)
    end
    def free_call(n, args, used)
      return parsed(expr(args[0]), n) if n.receiver.nil? && n.name == :URI && args.size == 1
      super
    end
    def parsed(s, n)
      s = settle(s)
      return s if s.type == :uri
      s = need(only_text(s, "URI.parse", n), :parse)
      nope("URI.parse of #{show(s.type)}", n) unless %i[str safe].include?(s.type)
      hold("#{uri_parse_fn}(mut cx, #{s.code})?", :uri)
    end
    def uri_parse_fn
      key = [:uri_parse]
      return "uri_parse" if @fns.key?(key)
      function(key, "uri_parse", args: { s: :str }, file: "uri", mod: Object, kind: :module) do
        s = V.new("v_s", :str)
        learn([:ret, key], :uri)
        emit "if !cx.rt.ascii_only(v_s) {"
        uri_fail(URI::InvalidURIError, "URI must be ascii only")
        emit "}"
        was, @quiet_match = @quiet_match, true
        row = ->(m, names, rel) do
          g = ->(name) { i = names[name] or raise "no group #{name}"; group(m, i) }
          scheme = rel ? NIL : hold("cx.rt.downcase(#{need(g.("scheme"), :downcase).code})?", :str)
          opaque = rel ? NIL : g.("path-rootless")
          kind = tmp
          emit "let #{kind}: i64 = 0"
          unless rel
            emit "if cx.rt.same(#{scheme.code}, #{text("http")}) { #{kind} = 1 } else if cx.rt.same(#{scheme.code}, #{text("https")}) { #{kind} = 2 }"
            known = (URI.scheme_list.keys.map(&:downcase) - %w[http https]).map { "cx.rt.same(#{scheme.code}, #{text(_1)})" }
            emit "else if #{known.join(" || ")} { fail cx.rt.elsewhere(\"an address of a scheme that has a class of its own\") }" if known.any?
          end
          path = hold("(match #{g.("path-abempty").code} { .Some(x) => Option.Some(x), .None => (match #{g.("path-absolute").code} { .Some(x) => Option.Some(x), .None => #{rel ? "(match #{g.("path-noscheme").code} { .Some(x) => Option.Some(x), .None => #{g.("path-empty").code} })" : g.("path-empty").code} }) })", [:opt, :str])
          query = hold(g.("query").code, [:opt, :str])
          port = hold("(match #{g.("port").code} { .Some(x) => (if x.len() == 0 { Option<i64>.None } else { cx.rt.cast_int(x) }), .None => .None })", [:opt, :int])
          out = tmp
          emit "let #{out}: u32 = 0"
          unless rel
            emit "if #{opaque.code} is .Some(o) {"
            # An address like mailto:a@b: everything after the scheme is one part.
            whole = settle(V.new(nil, :str, nil, [V.new("o", :str), hold("(match #{query.code} { .Some(x) => x, .None => #{text("")} })", :str)]))
            emit "let w = if #{query.code}.is_some() { cx.rt.replace(#{whole.code}, #{text("")}, #{text("")}, false) } else { o }"
            emit "let w2 = if #{query.code} is .Some(x) { uri_join(mut cx, o, x) } else { o }"
            emit "#{uri_pool}.push((#{kind}, Option.Some(#{scheme.code}), .None, .None, .None, .None, Option.Some(w2), .None, #{g.("fragment").code}))"
            emit "#{out} = (#{uri_pool}.len() - 1).to_u32()"
            emit "} else {"
          end
          emit "let q: Option<rt.S> = .None"
          emit "if #{query.code} is .Some(x) { q = cx.rt.uri_query(x)"
          emit "if !q.is_some() {"
          uri_fail(URI::InvalidURIError, "invalid percent escape")
          emit "} }"
          emit "let p: Option<i64> = #{port.code}"
          emit "if !p.is_some() && #{kind} == 1 { p = .Some(80) }"
          emit "if !p.is_some() && #{kind} == 2 { p = .Some(443) }"
          emit "#{uri_pool}.push((#{kind}, #{rel ? "Option<rt.S>.None" : "Option.Some(#{scheme.code})"}, #{g.("userinfo").code}, #{g.("host").code}, p, #{path.code}, .None, q, #{g.("fragment").code}))"
          emit "#{out} = (#{uri_pool}.len() - 1).to_u32()"
          emit "}" unless rel
          out
        end
        abs = V.new(nil, :regex, URI::RFC3986_Parser::RFC3986_URI)
        rel = V.new(nil, :regex, URI::RFC3986_Parser::RFC3986_relative_ref)
        r = tmp
        emit "let #{r}: u32 = 0"
        m = find_match(s, abs, nil)
        emit "if #{m.code} is .Some(m1) {"
        emit "#{r} = #{row.(V.new("m1", :match), rx(abs, nil)[2], false)}"
        emit "} else {"
        m2 = find_match(s, rel, nil)
        emit "if #{m2.code} is .Some(m2) {"
        emit "#{r} = #{row.(V.new("m2", :match), rx(rel, nil)[2], true)}"
        emit "} else {"
        uri_fail(URI::InvalidURIError, "bad URI(is not URI?)")
        emit "} }"
        @quiet_match = was
        V.new(r, :uri)
      end
      @uses_uri = true
      "uri_parse"
    end

    def typed_call(me, n, args, used)
      return super unless bare(me.type) == :uri && !%i[nil? present? blank? presence then tap itself].include?(n.name)
      # respond_to?(:request_uri): only an http or https address has one (nil has none, and says so without failing).
      if n.name == :respond_to?
        return super unless args.size == 1 && expr(args[0]).lit == :request_uri
        me = held(settle(me))
        return V.new("(#{upart(me, :kind)} >= 1)", :bool) unless opt?(me.type)
        x = tmp
        return hold("(match #{me.code} { .Some(#{x}) => #{upart(V.new(x, :uri), :kind)} >= 1, .None => false })", :bool)
      end
      me = held(need(me, n.name))
      kind = upart(me, :kind)
      case n.name
      when :scheme, :userinfo, :host, :query, :fragment, :opaque, :path then hold(upart(me, n.name), [:opt, :str])
      when :port then hold(upart(me, :port), [:opt, :int])
      when :hostname
        h = held(hold(upart(me, :host), [:opt, :str]))
        hold("(match #{h.code} { .Some(x) => Option.Some(if x.len() >= 2 && cx.rt.start_with(x, #{text("[")}) && cx.rt.end_with(x, #{text("]")}) { rt.S.at(x.from() + 1, x.len() - 2) } else { x }), .None => .None })", [:opt, :str])
      when :absolute?, :absolute then V.new("#{upart(me, :scheme)}.is_some()", :bool)
      when :relative? then V.new("!#{upart(me, :scheme)}.is_some()", :bool)
      when :is_a?, :kind_of?, :instance_of?
        k = expr(args[0]).type[1]
        return V.new("(#{kind} == 2)", :bool) if k == URI::HTTPS
        return V.new(n.name == :instance_of? ? "(#{kind} == 1)" : "(#{kind} >= 1)", :bool) if k == URI::HTTP
        return V.new(n.name == :instance_of? ? "(#{kind} == 0)" : "true", :bool) if k == URI::Generic
        from_ruby(n.name != :instance_of? && [Object, BasicObject, Kernel, URI].include?(k))
      when :to_s, :to_str then hold("uri_text(mut cx, #{me.code})", :str)
      when :request_uri
        emit "if #{kind} < 1 { fail cx.rt.nil_call(\"request_uri\") }"
        hold("uri_request(mut cx, #{me.code})", [:opt, :str])
      when :dup, :clone
        emit "#{uri_pool}.push(#{uri_pool}[#{me.code}.to_u64()])"
        hold("(#{uri_pool}.len() - 1).to_u32()", :uri)
      when :path=
        v = held(need(settle(expr(args[0])), :path=))
        nope("path = #{show(v.type)}", n) unless %i[str safe].include?(v.type)
        emit "if #{upart(me, :opaque)}.is_some() {"
        uri_fail(URI::InvalidURIError, "path conflicts with opaque")
        emit "}"
        ok = match_test_quiet(v, V.new(nil, :regex, URI::RFC3986_PARSER.regexp[:ABS_PATH]), n)
        rel = match_test_quiet(v, V.new(nil, :regex, URI::RFC3986_PARSER.regexp[:REL_PATH]), n)
        emit "if #{v.code}.len() > 0 && !#{ok.code} && (#{upart(me, :scheme)}.is_some() || !#{rel.code}) {"
        uri_fail(URI::InvalidComponentError, "bad component(expected absolute path component)")
        emit "}"
        emit "#{upart(me, :path)} = Option.Some(#{v.code})"
        v
      when :==, :eql?
        o = settle(expr(args[0]))
        return from_ruby(false) unless o.type == :uri
        V.new("cx.rt.same(uri_text(mut cx, #{me.code}), uri_text(mut cx, #{held(o).code}))", :bool)
      end
    end
    def add_text(p)
      return super unless p.is_a?(V) && !p.parts && p.type == :uri
      nope("an address inside a text: say to_s")
    end

    # What the program needs of its own to print an address.
    URI_FNS = <<~BLOOD
      fn uri_join(mut cx: Cx, a: rt.S, b: rt.S) -> rt.S {
      let at = cx.rt.begin()
      cx.rt.add(a)
      cx.rt.text.push_byte('?')
      cx.rt.add(b)
      cx.rt.done(at)
      }
      fn uri_text(mut cx: Cx, u: u32) -> rt.S {
      let x = cx.t_uri[u.to_u64()]
      let at = cx.rt.begin()
      if x.1 is .Some(s) { cx.rt.add(s)
      cx.rt.text.push_byte(':') }
      if x.6 is .Some(o) { cx.rt.add(o) } else {
      if x.3.is_some() { cx.rt.text.push_str("//") }
      if x.2 is .Some(i) { cx.rt.add(i)
      cx.rt.text.push_byte('@') }
      if x.3 is .Some(h) { cx.rt.add(h) }
      if x.4 is .Some(p) { if !((x.0 == 1 && p == 80) || (x.0 == 2 && p == 443)) { cx.rt.text.push_byte(':')
      cx.rt.add_int(p) } }
      if x.5 is .Some(p) { cx.rt.add(p) }
      if x.7 is .Some(q) { cx.rt.text.push_byte('?')
      cx.rt.add(q) }
      }
      if x.8 is .Some(f) { cx.rt.text.push_byte('#')
      cx.rt.add(f) }
      cx.rt.done(at)
      }
      fn uri_request(mut cx: Cx, u: u32) -> Option<rt.S> {
      let x = cx.t_uri[u.to_u64()]
      let .Some(p) = x.5 else { return .None }
      let at = cx.rt.begin()
      if p.len() == 0 || cx.rt.text.byte(p.from()) != '/' { cx.rt.text.push_byte('/') }
      cx.rt.add(p)
      if x.7 is .Some(q) { cx.rt.text.push_byte('?')
      cx.rt.add(q) }
      .Some(cx.rt.done(at))
      }
    BLOOD
    def state
      r = super
      r[3] << URI_FNS if @pools.key?("t_uri")
      r
    end
  end
  class Compiler
    prepend Uris
  end
end
