module Bor
  # What a controller asks of its request beyond the plain things (web.rb): the marks the app's own middleware leaves in
  # its env, the query as a hash, whether a script asked; and hashes the compiler holds that are changed on one path.
  module Asked
    NIL = V.new(".None", :nil).freeze
    def static?(v) = %i[req_env mime].include?(v.type) || super
    def show(t) = { req_env: "request.env", mime: "a media type" }[t] || super

    # ---------- request.env ----------

    # A mark of the app's own: `request.env["shop.signed_in"] = true`. It lives for the request, and middleware that wraps
    # the app reads it afterwards from the same place.
    def mark_key(node, n)
      k = expr(node).lit
      nope("request.env with a key that is worked out", n) unless k.is_a?(String)
      k
    end
    def env_field(k)
      @ivars[["Env", :"@#{k.gsub(/\W/, "_")}"]] = @types[[:ivar, "Env", :"@#{k.gsub(/\W/, "_")}"]]
      "cx.#{ivar_name("Env", k.gsub(/\W/, "_"))}"
    end
    def env_type(k) = @types[[:ivar, "Env", :"@#{k.gsub(/\W/, "_")}"]]
    def env_mark!(k, n)
      nope("request.env[#{k.inspect}], which is not the app's own", n) if k.match?(/\A(?:HTTP_|REQUEST_|SERVER_|REMOTE_|PATH_INFO|QUERY_STRING|SCRIPT_NAME|CONTENT_|rack\.|action_|puma\.|omniauth\.|sentry\.|warden)/)
    end
    def env_get(k, n)
      if (h = k[/\AHTTP_([A-Z0-9_]+)\z/, 1])
        name = h.downcase.tr("_", "-")
        (@headers ||= {})[name] = true
        return hold("cx.rt.header(#{q(name)})", [:opt, :str])
      end
      # What ShowExceptions notes of the request that failed, before it asks the app's error pages for an answer: that
      # second asking goes through Rails' own stack, never through a compiled action, so here there is none.
      return NIL if %w[action_dispatch.original_path action_dispatch.original_request_method].include?(k)
      env_mark!(k, n)
      t = env_type(k) or return NIL
      V.new(env_field(k), opt(t))
    end
    def env_put(k, v, n)
      env_mark!(k, n)
      v = real(v)
      learn([:ivar, "Env", :"@#{k.gsub(/\W/, "_")}"], bare(v.type)) unless v.type == :nil
      t = env_type(k) or return v
      emit "#{env_field(k)} = #{coerce(v, opt(t), n).code}"
      v
    end
    def req_env_call(_me, n, args, _used)
      case n.name
      when :[] then env_get(mark_key(args[0], n), n) if args.size == 1
      when :key?, :has_key?, :include? then V.new("#{held(settle(env_get(mark_key(args[0], n), n))).code}.is_some()", :bool) if args.size == 1
      when :[]=, :store then env_put(mark_key(args[0], n), expr(args[1]), n) if args.size == 2
      end
    end
    def request_call(me, n, args, used)
      case n.name
      when :env then return V.new(nil, :req_env) if args.empty?
      when :get_header, :fetch_header then return env_get(mark_key(args[0], n), n) if args.size == 1 && !n.block
      when :set_header then return env_put(mark_key(args[0], n), expr(args[1]), n) if args.size == 2
      when :xhr?, :xml_http_request?
        (@headers ||= {})["x-requested-with"] = true
        # Rails looks for the word anywhere, in capitals or not.
        return hold("cx.rt.by_script()", :bool) if args.empty?
      end
      super
    end
    # request.format == Mime::ALL and its kin.
    def constant(x, n) = defined?(Mime::Type) && x.is_a?(Mime::Type) ? V.new(nil, :mime, x) : super
    def equal(a, b, no)
      a, b = b, a if a.type == :mime
      a, b = b, a if b.type == :request_format
      if a.type == :request_format && b.lit.is_a?(Symbol) && Mime::EXTENSION_LOOKUP.key?(b.lit.to_s)
        r = hold("(cx.rt.asks(#{q(b.lit.to_s)}) && !cx.rt.asks_all())", :bool)
        return no ? V.new("!#{r.code}", :bool) : r
      end
      return super unless b.type == :mime && a.type == :request_format
      nope("request.format compared with #{b.lit.inspect}") unless b.lit.is_a?(Mime::AllType) || b.lit.symbol
      r = b.lit.is_a?(Mime::AllType) ? hold("cx.rt.asks_all()", :bool) : hold("cx.rt.asks(#{q(b.lit.symbol.to_s)})", :bool)
      no ? V.new("!#{r.code}", :bool) : r
    end

    # ---------- a text without its HTML ----------

    def do_strip_tags(n, args)
      nope("strip_tags with #{args.size} arguments", n) unless args.size == 1
      vendor = ActionView::Helpers::SanitizeHelper.sanitizer_vendor
      nope("strip_tags by #{vendor}", n) unless defined?(Rails::HTML5::Sanitizer) && vendor == Rails::HTML5::Sanitizer
      facts.same(["sanitizer"], "which sanitizer the app's helpers use")
      v = settle(only_text(settle(expr(args[0])), "strip_tags", n))
      return NIL if v.type == :nil
      nope("strip_tags of #{show(v.type)}", n) unless %i[str safe].include?(bare(v.type))
      return hold("cx.rt.strip_tags(#{v.code})?", :safe) unless opt?(v.type)
      r, x = tmp, tmp
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{held(v).code} is .Some(#{x}) { #{r} = .Some(cx.rt.strip_tags(#{x})?) }"
      V.new(r, [:opt, :safe])
    end

    # a.equal?(b): the very same thing. Known for records, objects, lists and hashes, which are places here, and for a
    # value out of JSON, which is the place in the text it was read from.
    def typed_call(me, n, args, used)
      return super unless n.name == :equal? && args.size == 1 && !(me.type.is_a?(Array) && me.type[0] == :class)
      a, b = settle(me), settle(expr(args[0]))
      return V.new("#{(a.type == :nil ? b : a).then { |v| v.type == :nil ? "true" : opt?(v.type) ? "!(#{held(v).code}.is_some())" : "false" }}", :bool) if a.type == :nil || b.type == :nil
      ta, tb = bare(a.type), bare(b.type)
      return from_ruby(false) if ta != tb && !opt?(a.type) && !opt?(b.type) && !any?(ta) && !any?(tb)
      place = json?(ta) ? ->(x) { "#{x}.v" } : ta.is_a?(Array) && %i[obj inst arr hash].include?(ta[0]) ? ->(x) { x } : nope("equal? of #{show(ta)}", n)
      nope("equal? of #{show(ta)} and #{show(tb)}", n) unless ta == tb
      a, b = [a, b].map { |v| held(coerce(v, [:opt, ta])) }
      V.new("(match (#{a.code}, #{b.code}) { (.Some(x), .Some(y)) => #{place.("x")} == #{place.("y")}, (.None, .None) => true, _ => false })", :bool)
    end

    # ---------- the query as a hash ----------

    WHOLE_QUERY = %i[empty? any? present? blank? size length count reject select filter each map to_h dup except keys values to_query sort_by transform_values merge find all? none? each_with_object filter_map compact_blank symbolize_keys]
    def query_params_call(me, n, args, used)
      plain = n.block || !%i[[] key? has_key? include? slice].include?(n.name)
      if WHOLE_QUERY.include?(n.name) && plain
        return typed_call(query_hash(n), n, args, used)
      end
      super
    end
    def query_hash(_n)
      h = hash_new(:str, [:opt, :str])
      # A query with lists or hashes in it is for Rails.
      emit "cx.rt.query_all(mut #{hkeys(h)}, mut #{hvals(h)})?"
      h
    end
    def settle(v) = v.type == :query_params ? query_hash(nil) : super
    def real(v) = v.type == :query_params ? query_hash(nil) : super

    # ---------- a held hash that changes on one path ----------

    # `options[:class] = ...` in one arm of a branch: known in that arm, and after it as either the one or the other.
    def on_the_path?(me)
      at = @static_at&.[](me) or return false
      now = @scopes || []
      now[0, at.size] == at && now[at.size..].all? { @arms&.key?(_1) }
    end
    def options_call(me, n, args, used)
      r = n.receiver
      if me.lit && r.is_a?(Prism::LocalVariableReadNode) && @fn.vars[r.name].equal?(me) && on_the_path?(me) && !n.block
        now = case n.name
              when :[]=, :store
                k = args.size == 2 ? expr(args[0]).lit : nil
                if !k.nil?
                  v = expr(args[1])
                  v = settle(v) if v.parts && v.parts[0] == :list && v.parts[1].none? { static?(_1) }
                  v = held(v) if v.code && !v.parts && v.lit.nil? && v.type != :nil
                  given = v
                  me.lit.merge(k => v)
                end
              when :merge!, :update then (o = expr(args[0])).type == :options && args.size == 1 ? over(me.lit, o.lit) : nil
              when :delete then k = args.size == 1 ? expr(args[0]).lit : nil; k.nil? || maybe(me.lit[k]) ? nil : (given = me.lit[k] || NIL; me.lit.except(k))
              end
        if now
          now = V.new(nil, :options, now)
          @static_at[now] = (@scopes || []).dup
          @fn.vars[r.name] = now
          return given || now
        end
      end
      super
    end
    def branch(cond, yes, no, used)
      before = @fn.kind == :middleware ? {} : @fn.vars.select { |_, v| v.type == :options && v.lit && @static_at&.key?(v) }
      return super if before.empty?
      from, depth, made, after = @fn.lines.size, (@scopes || []).size, [], {}
      arm = lambda do |node, side|
        next node if node.nil?
        lambda do
          inside = (@scopes || []).size > depth
          (@arms ||= {})[@scopes.last] = true if inside
          v = body(node)
          next v unless inside
          before.each do |name, was|
            now = @fn.vars[name]
            next if now.nil? || now.equal?(was)
            @fn.vars[name] = was
            next if v.type == :never
            (after[name] ||= []) << [side, (now.lit && after[name].nil? | after[name].empty? ? either_way(was, now, made) : nil)]
          end
          v
        end
      end
      r = super(cond, arm.(yes, 0), arm.(no, 1), used)
      @fn.lines.insert(from, *made) if made.any?
      after.each do |name, ways|
        merged = ways.size == 1 ? ways[0][1] : nil
        v = V.new(nil, :options, merged || before[name].lit)
        # Changed on both: which of the two it is after them is not known.
        @static_at[v] = merged ? (@scopes || []).dup : [:gone]
        @fn.vars[name] = v
      end
      r
    end
    # The hash after a path that changed it: what is new there is chosen when the program runs. nil when it cannot be said.
    def either_way(was, now, made)
      out = was.lit.dup
      (was.lit.keys | now.lit.keys).each do |k|
        a, b = was.lit[k], now.lit[k]
        next if a.equal?(b)
        # One of them is there only sometimes: whether it is, and what it is, are carried through the path side by side.
        if [a, b].compact.any? { maybe(_1) }
          return nil if [a, b].compact.any? { static?(_1) }
          ona, onb = [a, b].map { |v| v.nil? ? "false" : maybe(v) || "true" }
          on, r = tmp, tmp
          more, x = a ? lines { real(V.new(a.code, a.type, a.lit, a.parts)) } : [[], nil]
          y = b && real(V.new(b.code, b.type, b.lit, b.parts))
          t = [x&.type, y&.type].compact.reduce { |p, q| join(p, q) }
          return nil if t == :nil || t == :never
          first, fit = x ? lines { coerce(x, t) } : [[], nil]
          made << "let #{on} = #{ona}"
          made.concat(more).concat(first) << "let #{r}: #{blood(t)} = #{fit ? fit.code : zero(t)}"
          emit "#{on} = #{onb}"
          emit "#{r} = #{coerce(y, t).code}" if y
          (@maybe ||= {}.compare_by_identity)[out[k] = V.new(r, t)] = on
          next
        end
        if b.nil?
          on = tmp
          made << "let #{on} = true"
          emit "#{on} = false"
          x = V.new(a.code, a.type, a.lit, a.parts)
          (@maybe ||= {}.compare_by_identity)[x] = on
          out[k] = x
          next
        end
        b = real(b)
        if a.nil?
          on, r = tmp, tmp
          made << "let #{on} = false"
          return nil if b.type == :never
          if b.type == :nil then x = V.new(".None", :nil)
          else
            made << "let #{r}: #{blood(b.type)} = #{zero(b.type)}"
            emit "#{r} = #{b.code}"
            x = V.new(r, b.type)
          end
          emit "#{on} = true"
          (@maybe ||= {}.compare_by_identity)[x] = on
          out[k] = x
        else
          more, was_v = lines { real(a) }
          t = join(was_v.type, b.type)
          return nil if t == :nil
          first, fit = lines { coerce(was_v, t) }
          r = tmp
          made.concat(more).concat(first) << "let #{r}: #{blood(t)} = #{fit.code}"
          emit "#{r} = #{coerce(b, t).code}"
          out[k] = V.new(r, t)
        end
      end
      out
    rescue Unsupported
      nil
    end
  end
  module Facts::Asks
    module_function
    def sanitizer(_app) = ActionView::Helpers::SanitizeHelper.sanitizer_vendor.name
    def fragments_in(_app, name) = Object.const_get(name).cache_store.equal?(Rails.cache)
  end
  class Compiler
    prepend Asked
  end
end
