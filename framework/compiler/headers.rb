module Bor
  # What a controller says about its answer: headers, cache rules, status.
  class Compiler
    CC = %i[max_age public private no_store no_cache must_revalidate must_understand stale_while_revalidate stale_if_error immutable]
    SECONDS = %i[max_age stale_while_revalidate stale_if_error]
    def do_response(_n, _a) = @fn.kind == :controller ? V.new("0", :response_out) : nil
    def response_out_call(_me, n, args, _used)
      case n.name
      when :headers then V.new("0", :headers_out)
      when :cache_control then V.new("0", :cache_rules)
      when :status, :response_code then V.new("cx.rt.status.to_i64()", :int)
      when :status= then v = need(expr(args[0]), :status); emit "cx.rt.status = #{v.type == :int && v.lit ? v.lit : status_of(v)}"; NIL
      when :successful? then V.new("(cx.rt.status >= 200 && cx.rt.status < 300)", :bool)
      when :redirect?, :redirection? then V.new(n.name == :redirect? ? "(cx.rt.status == 301 || cx.rt.status == 302 || cx.rt.status == 303 || cx.rt.status == 307 || cx.rt.status == 308)" : "(cx.rt.status >= 300 && cx.rt.status < 400)", :bool)
      when :set_header then header_out(header_name(args[0], n), expr(args[1]), n)
      end
    end
    # These are the answer's own business, or written later than any code of the app can see.
    LATER = %w[content-length etag location transfer-encoding date]
    def header_name(node, n)
      name = expr(node).lit or nope("a header whose name is worked out", n)
      name = name.to_s.downcase
      nope("the header #{name}", n) if LATER.include?(name) || name == "content-type"
      name
    end
    def headers_out_call(me, n, args, _used)
      case n.name
      when :[]
        name = header_name(args[0], n)
        return NIL if name == "set-cookie" # cookies are put in after the app
        nope("reading the header #{name}, which every answer has", n) if @app.default_headers.keys.any? { _1.to_s.downcase == name }
        hold("cx.rt.head_get(#{q(name)})", [:opt, :str])
      when :[]= then header_out(header_name(args[0], n), expr(args[1]), n)
      when :delete then emit "cx.rt.head_drop(#{q(header_name(args[0], n))})"; NIL
      when :merge!, :update
        h = expr(args[0])
        nope("these headers", n) unless h.type == :options
        h.lit.each { |k, v| nope("the header #{k}", n) if (LATER + %w[set-cookie content-type]).include?(k.to_s.downcase); header_out(k.to_s.downcase, v, n) }
        NIL
      end
    end
    def header_out(name, v, n)
      nope("the header set-cookie", n) if name == "set-cookie"
      v = settle(v)
      # Rack 3 keeps a header given nil, and the server writes it empty (`response.headers["X-Rev"] = nil`).
      return (emit("cx.rt.head_set(#{q(name)}, rt.S { v: 0 })?"); NIL) if v.type == :nil
      if opt?(v.type) then some(v, -> { emit "cx.rt.head_set(#{q(name)}, rt.S { v: 0 })?" }) { |x| header_out(name, x, n) }; return v end
      s = settle(v.type == :int ? V.new(nil, :str, nil, [v]) : v)
      nope("the header #{name} from #{show(v.type)}", n) unless %i[str safe sym].include?(s.type)
      emit "cx.rt.head_set(#{q(name)}, #{s.code})?"
      NIL
    end

    # response.cache_control: which rules are there, and what they say. -2 is absent, -1 nil, 0 and 1 no and yes.
    def cache_rules_call(me, n, args, _used)
      slot = ->(node) { k = expr(node).lit; CC.index(k&.to_sym) or nope("the cache rule #{k.inspect}", n) }
      case n.name
      when :[] then i = slot.(args[0]); SECONDS.include?(CC[i]) ? nope("reading #{CC[i]}", n) : V.new("(cx.rt.cc[#{i}] == 1)", :bool)
      when :[]= then rule_out(slot.(args[0]), expr(args[1]), n); NIL
      when :delete then emit "cx.rt.cc[#{slot.(args[0])}] = 0 - 2"; NIL
      when :replace, :merge!
        h = args[0] ? expr(args[0]) : V.new(nil, :options, {})
        nope("these cache rules", n) unless h.type == :options
        CC.each_index { emit "cx.rt.cc[#{_1}] = 0 - 2" } if n.name == :replace
        h.lit.each { |k, v| rule_out(CC.index(k.to_sym) || nope("the cache rule #{k}", n), v, n) }
        NIL
      when :key?, :has_key? then V.new("(cx.rt.cc[#{slot.(args[0])}] != 0 - 2)", :bool)
      when :empty?, :none? then V.new("!cx.rt.ruled()", :bool)
      when :any? then V.new("cx.rt.ruled()", :bool)
      end
    end
    def rule_out(i, v, n)
      v = settle(v)
      code = if v.type == :nil then "0 - 1"
             elsif SECONDS.include?(CC[i])
               v = need(v, :to_i)
               v.type == :mspan ? "(#{v.code} * 2_629_746)" : %i[span dspan].include?(v.type) ? "(#{v.code} / 1_000_000)" : v.type == :int ? v.code : nope("#{CC[i]} from #{show(v.type)}", n)
             else "(if #{truth(v)} { 1 } else { 0 })" end
      emit "cx.rt.cc[#{i}] = #{code}"
    end
    def do_expires_in(n, args)
      o = args[1] ? expr(args[1]).lit : {}
      nope("expires_in with #{(o.keys - CC).join(", ")}", n) if (o.keys - CC).any?
      emit "cx.rt.cc[#{CC.index(:no_store)}] = 0 - 2"
      rule_out(0, expr(args[0]), n)
      %i[public must_revalidate stale_while_revalidate stale_if_error immutable].each { |k| rule_out(CC.index(k), o[k] || NIL, n) }
      NIL
    end
    def only_rule(k) = (CC.each_index { emit "cx.rt.cc[#{_1}] = 0 - 2" }; emit("cx.rt.cc[#{CC.index(k)}] = 1"); NIL)
    def do_no_store(_n, _a) = only_rule(:no_store)
    def do_expires_now(_n, _a) = only_rule(:no_cache)
    def session_options_call(_me, n, args, _used)
      return nil unless n.name == :[]= && expr(args[0]).lit == :skip
      emit "cx.rt.no_session = #{truth(expr(args[1]))}"
      NIL
    end
  end
end
