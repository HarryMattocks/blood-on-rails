require "shellwords"
require_relative "facts"
require_relative "regex"

module Bor
  # No route of the app may be compiled: something stands before every page that compiled code cannot do as Rails does.
  class Blocked < Unsupported; end
  # These routes may not be compiled, for a reason that is not in their own code.
  class Refused < Unsupported
    attr_accessor :routes
  end

  class App
    def stack = Stack.of(self)
    # The middleware Rails does not bring itself.
    def own = stack.reject { PLAIN.include?(_1.name) }
    # Where the questions for the start are written, and the command that asks them when the program runs by itself.
    attr_accessor :asks_at
    def ask_command = asks_at && [RbConfig.ruby, "-W0", "-rbundler/setup", File.expand_path("start.rb", __dir__), asks_at].shelljoin
  end

  # What stands around every page: the app's middleware in their order, its host rules and its policies.
  #
  # Each middleware becomes one Blood function that calls the next, as in Rack. For one the app wrote, `call(env)` is
  # compiled as it stands: `env` is the request, `@app.call(env)` is the call of the next function, and what it gives
  # back is the answer in `cx.mw`. Whatever a middleware answers itself is not compiled: there Rails answers the
  # request, which is always right as long as nothing was written.
  module Around
    # Rails' own middleware whose header appears in the answer once they have been passed on the way out.
    PASSES = { "Rack::ETag" => "ST_ETAG", "Rack::ConditionalGet" => "ST_FRESH", "ActionDispatch::Cookies" => "ST_COOKIES", "ActionDispatch::RequestId" => "ST_REQUEST_ID",
               "Rack::Runtime" => "ST_RUNTIME", "ActionDispatch::SSL" => "ST_SSL" }
    # What the page itself was read from before the middleware ran: a middleware may not change these.
    FIXED = %w[PATH_INFO QUERY_STRING REQUEST_METHOD SCRIPT_NAME CONTENT_TYPE CONTENT_LENGTH RAW_POST_DATA HTTP_COOKIE HTTP_HOST HTTP_ACCEPT HTTP_X_REQUEST_ID HTTP_TURBO_FRAME HTTP_X_FORWARDED_PROTO
               HTTP_X_FORWARDED_HOST HTTP_X_FORWARDED_SSL HTTP_X_FORWARDED_PORT HTTP_X_HTTP_METHOD_OVERRIDE]
    # Changed keys the page reads from a place of its own.
    MOVED = { "HTTP_USER_AGENT" => ->(i) { "cx.rt.agent = cx.mw.env_text(cx.rt, #{i}) ?? \"\"" }, "HTTP_ORIGIN" => ->(i) { "cx.rt.origin = cx.mw.env_text(cx.rt, #{i})" },
              "HTTP_X_CSRF_TOKEN" => ->(i) { "cx.rt.token = cx.mw.env_text(cx.rt, #{i})" }, "HTTP_IF_NONE_MATCH" => ->(i) { "cx.rt.none_match = cx.mw.env_text(cx.rt, #{i})" } }
    VERBS = { true => %w[GET HEAD], false => %w[POST PUT PATCH DELETE] }

    Now = Struct.new(:entry, :nn, :reads, :went, :fn, :parts)
    NIL = V.new(".None", :nil)

    def facts = @app.facts
    def fact(ask, name, node = nil)
      i = facts.value(ask, name) or nope("#{name}, which is #{facts.answer(ask).class} where the app is built: not a text, a number, true or false, or a list of texts", node)
      case facts.values[i].kind
      when "T" then V.new("cx.facts.text(#{i})", :str)
      when "N" then NIL
      when "B" then V.new("cx.facts.flag(#{i})", :bool)
      when "I" then V.new("cx.facts.int(#{i})", :int)
      when "F" then V.new("cx.facts.float(#{i})", :float)
      when "L" then arrays(:str); hold("Vec_new_rt_s(mut cx.a_rt_s, cx.facts.list(#{i}))", [:arr, :str])
      end
    end

    # A constant whose value may differ where the app is served is asked for at the start.
    def constant(x, n)
      return super if x.is_a?(Module)
      name = n.slice.delete_prefix("::")
      owner = name.include?("::") ? @app.const(name.rpartition("::")[0], @fn.mod) : @fn.mod
      short = name.rpartition("::")[2]
      scopes = owner.is_a?(Module) ? owner.name.to_s.split("::").then { |p| p.size.downto(1).map { |k| Object.const_get(p.first(k).join("::")) } } : []
      holder = [*scopes, Object].find { _1.const_defined?(short, false) } || [*scopes, Object].find { _1.const_defined?(short) }
      # Not found is not the same as nothing: a constant may be nil where the app is built and a text where it is served.
      return super unless holder && @app.varies?(short, owner)
      full = holder == Object ? short : "#{holder.name}::#{short}"
      fact(["const", full], "the constant #{full}", n)
    end

    # ---------- the chain ----------

    # Called once in every pass, after the routes. Writes the functions that stand around the pages.
    def around(table)
      @conf_at = %w[session https hsts redirect defaults].to_h { [_1, facts.value(["conf", _1], "config: #{_1}")] }
      facts.same(["guarded"], "what keeps an app with Ruby")
      facts.same(["stack"], "the app's middleware and their order")
      facts.same(["ssl"], "config.ssl_options")
      @env, @replaced = {}, { true => [], false => [] }
      @chained = @app.own.any? || @app.config.hosts.any? || !!@app.config.content_security_policy || !!@app.config.permissions_policy
      return unless @chained
      @asked = {}
      env_at("REQUEST_METHOD")
      first = [true, false].map { link(0, _1) }
      inner
      keys = @env.keys.map { q(_1) }.join(", ")
      put "serve", <<~BLOOD.lines.map(&:chomp), ret: "http.Response"
        cx.mw.begin(mut cx.rt, req, [#{keys}])
        if !cx.mw.known { fail cx.rt.elsewhere("a method the compiled routes do not take") }
        cx.mw.opened = try { cx.rt.open(req, cx.facts.conf)?
        true } catch { rt.Raise { .. } => false }
        // What is not for compiled code at all goes to Rails at once, which runs its middleware itself.
        if !cx.mw.opened && cx.rt.err is .Elsewhere { fail rt.Raise {} }
        if cx.mw.reads { let _ = #{first[0]}(mut cx)? } else { let _ = #{first[1]}(mut cx)? }
        cx.mw.give()
      BLOOD
      missing = @asked.keys - (@written || {}).keys
      blocked("env[#{missing[0].inspect}], which no compiled middleware writes: only what the request itself says can be read", @asked[missing[0]]) if missing.any?
      refuse_writers(table)
    rescue Blocked
      raise
    rescue Unsupported => e
      raise Blocked.new(e.message, e.at)
    end
    def chained? = @chained

    # Takes the facts in when the helper has sent them, and puts the settings among them where the server reads them.
    def learned
      set = { "session" => "session_name = cx.rt.owned(cx.facts.text(%d))", "https" => "https = cx.facts.flag(%d)", "hsts" => "hsts = cx.facts.flag(%d)", "redirect" => "redirect_http = cx.facts.flag(%d)",
              "defaults" => "defaults = cx.rt.owned(cx.facts.text(%d))" }
      ["fn learn(mut cx: Cx, sent: [u8]) -> str {", "if !cx.facts.load(mut cx.rt, sent, #{q(facts.id)}, #{q(facts.kinds)}) { return cx.facts.why.clone() }",
       *@conf_at.map { |k, i| "cx.facts.conf.#{format(set[k], i)}" }, "cx.facts.on = true", "\"\"", "}"].join("\n")
    end
    # Build's MAIN, with the middleware around the page where the app has any.
    def main_for(main)
      if chained?
        main = main.sub(/^cx\.rt\.open\(req, conf\)\?\n.*?^cx\.rt\.finish\(conf\)\?\n/m) { "serve(mut cx, req)?\n" }
        raise "build.rb: the lines between open and finish in MAIN are not found" unless main.include?("serve(mut cx, req)?")
      end
      main.sub("%ASK%") { q(@app.ask_command.to_s) }
    end
    def blocked(why, at = nil) = raise(Blocked.new(why, at))

    def serve_needs = @serve_needs ||= Compiler::MAIN[/fn answer\(.*?needs \{ (.*?) \}/, 1]
    def put(name, lines, ret: "Option<i64>", args: name == "serve" ? ", req: http.Request" : "")
      @fns[[:mw, name]] = ["fn #{name}(mut cx: Cx#{args}) -> #{ret} needs { #{serve_needs} } fails { rt.Raise } {", *lines, *(ret == "Option<i64>" ? [".None"] : []), "}"]
      name
    end

    # The function that runs the stack from place `i` inwards.
    def link(i, reads)
      stack = @app.stack
      return "mw_inner" if i == stack.size
      e = stack[i]
      name = "mw_#{i}_#{reads ? "r" : "w"}"
      nn = link(i + 1, reads)
      go = "let _ = #{nn}(mut cx)?"
      if !App::PLAIN.include?(e.name)
        hand = HANDS[e.name]
        return put(name, [*send(hand, e), go]) if hand
        return compiled(e, name, nn, reads)
      end
      case e.name
      when "ActionDispatch::ShowExceptions"
        # As in Rails: an error becomes its page here, and the middleware outside this one see that page.
        put name, ["let ok = try { #{go}", "true } catch { rt.Raise { .. } => false }", "if !ok {", "if cx.facts.conf.engine && cx.rt.passes() { fail rt.Raise {} }", "cx.rt.undo_tx()",
                   "let page = cx.rt.failed_answer(cx.facts.conf)", "cx.mw.take(move page)", "}"]
      when "ActionDispatch::HostAuthorization" then (h = hosts).empty? ? nn : put(name, [*h, go])
      when "ActionDispatch::ContentSecurityPolicy::Middleware" then @app.config.content_security_policy ? put(name, [go, "let _ = #{csp}(mut cx)?"]) : nn
      when "ActionDispatch::PermissionsPolicy::Middleware" then @app.config.permissions_policy ? put(name, [go, *permissions]) : nn
      else PASSES[e.name] ? put(name, [go, "cx.mw.pass(rt.#{PASSES[e.name]})"]) : nn
      end
    end

    # The page itself: what Build's MAIN does for an app with nothing around it.
    def inner
      page = Compiler::MAIN[/^cx\.rt\.open\(req, conf\)\?\n(.*?)^cx\.rt\.finish\(conf\)\?\n/m, 1] or raise "build.rb: the lines between open and finish in MAIN are not found"
      moved = @env.filter_map { |k, i| MOVED[k].call(i) if MOVED[k] && @written&.key?(k) }
      wanted = (@headers || {}).keys.filter_map { |h| k = "HTTP_#{h.upcase.tr("-", "_")}"; "cx.rt.header_put(#{q(h)}, cx.mw.env_text(cx.rt, #{@env[k]}))" if @written&.key?(k) && @env[k] }
      put "mw_inner", ["if !cx.mw.opened { fail rt.Raise {} }", "let conf = cx.facts.conf.clone()", *moved, *wanted, *page.lines.map(&:chomp), "let a = cx.rt.finish(conf)?", "cx.mw.take(move a)"]
    end

    def env_at(key) = @env[key] ||= @env.size
    def at_of(name) = @app.stack.index { _1.name == name }

    # ---------- a middleware the app wrote ----------

    def compiled(e, name, nn, reads)
      d = @app.find_def(e.klass, :call) or blocked("#{e.name}: `call` has no source the compiler can read", e.name)
      ps = d.node.parameters
      blocked("#{e.name}: `call` does not take the request alone", "#{d.file}:#{d.node.location.start_line}") unless ps && ps.requireds.size == 1 && ps.optionals.empty? && !ps.rest && ps.keywords.empty? && !ps.block
      key = [:mw, e.at, reads]
      was = @now
      @now = Now.new(e, nn, reads, false, nil, {})
      # The class with its place, so that one that stands in the stack twice is compiled for each place.
      function(key, name, file: d.file, cls: "#{e.name}##{e.at}", mod: e.klass, kind: :middleware, action: reads ? "r" : "w") do
        @now.fn = @fn
        @fn.vars[ps.requireds[0].name] = V.new("0", :env)
        r = mw_stmts(d.node.body.is_a?(Prism::StatementsNode) ? d.node.body.body : [d.node.body].compact, true)
        r.type == :never ? r : NIL
      end
      @fns[key][0] = @fns[key][0].sub("needs { #{Compiler::NEEDS} }", "needs { #{serve_needs} }")
      name
    rescue Unsupported => e2
      raise if e2.is_a?(Blocked)
      blocked("#{e.name} cannot be compiled: #{e2.message}", e2.at || d&.file)
    ensure
      @now = was
    end
    def in_call? = @now && @fn.equal?(@now.fn)

    # The statements of `call`, or of one branch of it. With `tail` the last one is what `call` gives back.
    def mw_stmts(list, tail)
      r = NIL
      list.each_with_index do |s, i|
        return mw_own(s) if tail && own_for_sure?(list[i..])
        r = tail && i == list.size - 1 ? mw_answer(s) : mw_stmt(s)
        return r if r.type == :never
      end
      nope("`call` ends without an answer", list.last) if tail && list.empty?
      r
    end
    def app_call?(n) = n.is_a?(Prism::CallNode) && n.name == :call && n.receiver.is_a?(Prism::InstanceVariableReadNode) && n.receiver.name == :@app && n.arguments&.arguments&.size == 1 && expr(n.arguments.arguments[0]).type == :env
    def go
      emit "let _ = #{@now.nn}(mut cx)?"
      @now.went = true
    end
    def list_of_stmts(n) = n.nil? ? [] : n.is_a?(Prism::StatementsNode) ? n.body : n.is_a?(Prism::ElseNode) ? list_of_stmts(n.statements) : [n]

    def mw_stmt(n)
      case n
      when Prism::ReturnNode
        r = mw_answer(n.arguments&.arguments&.first || nope("`call` gives back nothing here", n))
        emit "if true { return .None }" unless r.type == :never
        V.new("0", :never)
      when Prism::IfNode, Prism::UnlessNode then mw_branch(n, false)
      when Prism::MultiWriteNode
        return stmt(n) unless app_call?(n.value)
        nope("this way of taking the answer apart", n) unless n.lefts.size.between?(1, 3) && n.rest.nil? && n.rights.empty? && n.lefts.all?(Prism::LocalVariableTargetNode)
        go
        n.lefts.zip(%i[status headers body]).each { |t, what| @now.parts[t.name] = what; @fn.vars[t.name] = part(what) }
        NIL
      when Prism::LocalVariableWriteNode
        return stmt(n) unless app_call?(n.value)
        go
        @now.parts[n.name] = :response
        @fn.vars[n.name] = V.new("0", :response)
        NIL
      else
        nope("the answer of the app is not kept here", n) if app_call?(n)
        stmt(n)
      end
    end
    def part(what) = what == :status ? V.new("cx.mw.status.to_i64()", :int) : V.new("0", what == :headers ? :resp_headers : :resp_body)

    def mw_branch(n, tail)
      c = truth(expr(n.predicate))
      c = c == "true" ? "false" : c == "false" ? "true" : "!(#{c})" if n.is_a?(Prism::UnlessNode)
      yes, no = list_of_stmts(n.statements), list_of_stmts(n.is_a?(Prism::IfNode) ? n.subsequent : n.else_clause)
      return mw_stmts(yes, tail) if c == "true"
      return mw_stmts(no, tail) if c == "false"
      nope("`call` gives back nothing on one side of this", n) if tail && (yes.empty? || no.empty?)
      went = @now.went
      @fn.depth += 1
      a, x = lines { mw_stmts(yes, tail) }
      wa, @now.went = @now.went, went
      b, y = lines { mw_stmts(no, tail) }
      wb = @now.went
      @fn.depth -= 1
      # Past this point the app has been called if a side that goes on from here called it.
      @now.went = (x.type != :never && wa) || (y.type != :never && wb) || (x.type == :never && y.type == :never && went)
      emit "if #{c} {"
      @fn.lines.concat(a)
      if b.any? then emit "} else {"; @fn.lines.concat(b) end
      emit "}"
      x.type == :never && y.type == :never ? V.new("0", :never) : NIL
    end

    # What `call` gives back: the answer of the app as it is, or one of its own. Its own is Rails' to give.
    def mw_answer(n)
      n = n.body.body[0] while n.is_a?(Prism::ParenthesesNode) && n.body&.body&.size == 1
      return mw_branch(n, true) if n.is_a?(Prism::IfNode) || n.is_a?(Prism::UnlessNode)
      return mw_stmt(n) if n.is_a?(Prism::ReturnNode)
      if app_call?(n) then go; return NIL end
      if n.is_a?(Prism::MultiWriteNode) || n.is_a?(Prism::LocalVariableWriteNode) then r = mw_stmt(n); return r if @now.went end
      same = (n.is_a?(Prism::LocalVariableReadNode) && @now.parts[n.name] == :response) ||
             (n.is_a?(Prism::ArrayNode) && n.elements.size == 3 && n.elements.each_with_index.all? { |x, i| x.is_a?(Prism::LocalVariableReadNode) && @now.parts[x.name] == %i[status headers body][i] })
      return NIL if same && @now.went
      mw_own(n)
    end
    # An answer of the middleware's own: not compiled. After the app has run this is only right if nothing was written.
    def mw_own(n)
      @replaced[@now.reads] << [@now.entry.name, "#{@fn.file}:#{n.location.start_line}"] if @now.went
      emit "if true { fail cx.rt.elsewhere(#{q("#{@now.entry.name} answers this itself")}) }"
      V.new("0", :never)
    end
    # Whether these last statements of `call` can only end in an answer of the middleware's own: then none of them is
    # compiled, because Rails runs them all.
    def own_for_sure?(list)
      last = list.last
      plain = ->(n) { !(n.is_a?(Prism::ReturnNode) || (n.is_a?(Prism::InstanceVariableReadNode) && n.name == :@app)) && n.compact_child_nodes.all?(&plain) }
      return false unless list.all?(&plain)
      return false if last.is_a?(Prism::LocalVariableReadNode) || last.is_a?(Prism::IfNode) || last.is_a?(Prism::UnlessNode) || last.is_a?(Prism::BeginNode) || last.is_a?(Prism::ParenthesesNode)
      !(last.is_a?(Prism::ArrayNode) && last.elements.size == 3 && last.elements.all?(Prism::LocalVariableReadNode))
    end

    # A route that may write, behind a middleware that may put its own answer in the place of the route's: the request
    # could not be given to Rails any more.
    def refuse_writers(table)
      return if @replaced.values.all?(&:empty?)
      fns = @fns.values.compact.map(&:flatten).to_h { |ls| [ls[0].to_s[/\Afn (\w+)/, 1], ls] }
      writes = fns.select { |_, ls| ls.any? { _1.include?("cx.rt.wrote = true") } }.keys
      calls = fns.transform_values { |ls| ls.join("\n").scan(/\b([a-z]\w*)\(mut cx/).flatten.uniq & fns.keys }
      reach = ->(f, seen = {}) { next false if seen[f]; seen[f] = true; writes.include?(f) || (calls[f] || []).any? { reach.(_1, seen) } }
      bad = table.select { |r, f| f && @replaced[r.verb == "GET"].any? && (r.verb != "GET" || reach.(f)) }.map(&:first)
      return if bad.empty?
      who, at = @replaced[bad[0].verb == "GET"][0]
      e = Refused.new("#{who} may answer in its place after the route has written", at)
      e.routes = bad
      raise e
    end

    # ---------- what compiled middleware may say ----------

    def on_instance_variable_read_node(n)
      return super unless @fn.kind == :middleware
      return V.new("0", :next_app) if n.name == :@app
      e = @now.entry
      nope("#{n.name} of #{e.name}: the object Rails made of it was not found", n) unless e.instance
      fact(["ivar", e.at, e.name, n.name.to_s], "#{n.name} of #{e.name}", n)
    end
    def on_instance_variable_write_node(n) = @fn.kind == :middleware ? nope("a middleware that changes itself (#{n.name})", n) : super
    def on_instance_variable_or_write_node(n) = @fn.kind == :middleware ? nope("a middleware that changes itself (#{n.name})", n) : super
    def on_local_variable_write_node(n)
      return super unless in_call? && (what = @now.parts[n.name])
      nope("another #{what} in the place of the app's", n) unless what == :status
      v = need(settle(expr(n.value)), :status)
      nope("a status that is #{show(v.type)}", n) unless v.type == :int
      nope("#{@now.entry.name} changes the status before Rack::ETag has seen it", n) if (at_of("Rack::ETag") || -1) < @now.entry.at
      emit "cx.mw.status = #{v.code}.to_u16()"
      part(:status)
    end
    def on_return_node(n) = in_call? ? nope("return here", n) : super

    def own(n, args)
      return super unless @fn.kind == :middleware
      if n.name == :raise
        # Before the app has run, an error is Rails' to answer. One the method itself catches is caught there.
        emit "if true { fail cx.rt.elsewhere(#{q("#{@now.entry.name} raises here")}) }"
        return V.new("0", :never)
      end
      d = @app.find_def(@fn.mod, n.name) or return nil
      vals, named = arguments(args)
      return call_with_block(d, vals, n) if n.block
      call_def(d, nil, vals, n, kind: :middleware, mod: @fn.mod, named:)
    end

    def next_app_call(_me, n, _args, _used) = nope("`@app.#{n.name}` here", n)
    def response_call(_me, n, args, _used)
      return nil unless n.name == :[] && (i = expr(args[0]).lit).is_a?(Integer) && i.between?(0, 2)
      part(%i[status headers body][i])
    end
    def resp_body_call(_me, n, _args, _used) = nope("#{@now.entry.name} reads or changes the body", n)

    def env_key(node)
      k = expr(node).lit
      nope("env[...] with a key that is worked out", node) unless k.is_a?(String)
      k
    end
    def readable(k, node)
      return if %w[PATH_INFO QUERY_STRING REQUEST_METHOD SCRIPT_NAME CONTENT_TYPE CONTENT_LENGTH].include?(k) || (k.match?(/\AHTTP_[A-Z0-9_]+\z/) && k != "HTTP_VERSION")
      nope("env[#{k.inspect}]: only what the request itself says can be read", node) if k.start_with?("rack.", "action_dispatch.", "action_controller.", "puma.", "HTTP_", "SERVER_", "REMOTE_", "REQUEST_")
      # A key of the app's own: one of its middleware has to write it. Known when all of them are compiled.
      @asked[k] ||= "#{@fn.file}:#{node.location.start_line}"
    end
    def env_call(_me, n, args, _used)
      case n.name
      when :[] , :fetch
        nope("env.fetch with more than a key", n) if args.size != 1 || n.block
        k = env_key(args[0])
        readable(k, n)
        e = @now.entry
        inside = ->(name) { (at_of(name) || 1 << 30) < e.at }
        return verb(inside.("Rack::MethodOverride")) if k == "REQUEST_METHOD"
        return from_ruby(k.end_with?("PORT") ? "443" : "https").then { V.new(_1.code, :str) } if %w[HTTP_X_FORWARDED_PROTO HTTP_X_FORWARDED_PORT].include?(k) && inside.("ActionDispatch::AssumeSSL")
        v = hold("cx.mw.env(mut cx.rt, #{env_at(k)})?", [:opt, :str])
        # Puma always gives these three.
        v = hold("(#{v.code} ?? #{zero(:str)})", :str) if %w[PATH_INFO QUERY_STRING SCRIPT_NAME].include?(k)
        n.name == :fetch ? need(v, :fetch) : v
      when :[]=
        k = env_key(args[0])
        nope("#{@now.entry.name} changes env[#{k.inspect}], which the page was read from before", n) if FIXED.include?(k) || k.start_with?("rack.", "action_dispatch.", "action_controller.", "puma.")
        v = settle(expr(args[1]))
        nope("env[#{k.inspect}] = #{show(v.type)}", n) unless %i[str nil].include?(bare(v.type))
        written(k)
        # The page reads this one as text.
        emit "let _ = cx.rt.sound(#{v.code})?" if MOVED[k] && v.type == :str
        nope("env[#{k.inspect}] may become nothing, and the page reads it", n) if MOVED[k] && v.type != :str
        emit "cx.mw.env_set(#{env_at(k)}, #{coerce(v, [:opt, :str]).code})"
        v
      when :delete
        k = env_key(args[0])
        nope("#{@now.entry.name} deletes env[#{k.inspect}], which the page was read from before", n) if FIXED.include?(k) || k.start_with?("rack.", "action_dispatch.", "action_controller.", "puma.")
        written(k)
        was = hold("cx.mw.env(mut cx.rt, #{env_at(k)})?", [:opt, :str])
        emit "cx.mw.env_set(#{env_at(k)}, .None)"
        was
      when :key?, :has_key?, :include?
        k = env_key(args[0])
        readable(k, n)
        V.new("cx.mw.env(mut cx.rt, #{env_at(k)})?.is_some()", :bool).then { hold(_1.code, :bool) }
      end
    end
    # A key one middleware writes is one a later pass lets the others read.
    def written(k)
      return if (@written ||= {}).key?(k)
      @written[k] = true
      @changed = true
    end
    # REQUEST_METHOD. Which methods it can be is known for each of the two chains, so a test for another one is decided here.
    def verb(overridden)
      v = hold(overridden ? "cx.mw.verb_in(mut cx.rt, #{env_at("REQUEST_METHOD")})?" : "(cx.mw.env(mut cx.rt, #{env_at("REQUEST_METHOD")})? ?? #{zero(:str)})", :str)
      (@among ||= {})[v.code] = VERBS[@now.reads]
      v
    end
    def among(v) = v.type == :str && (@among ||= {})[v.code]

    def resp_headers_call(_me, n, args, _used)
      name = lambda do |node|
        v = expr(node)
        next q(v.lit.to_s.downcase) if v.lit.is_a?(String) || v.lit.is_a?(Symbol)
        nope("a header name that is #{show(v.type)}", node) unless v.type == :str
        "std.text.ascii_lower_str(cx.rt.owned(#{settle(v).code}))"
      end
      seen = ->(k) { nope("#{@now.entry.name} reads the #{k} header, which the front writes", n) if k == q("content-length") }
      case n.name
      when :[]
        k = name.(args[0])
        seen.(k)
        # Rack gives a list when there are several cookies: only whether there is one is asked here.
        return V.new("(if cx.mw.has(\"set-cookie\") { Option<u32>.Some(0) } else { Option<u32>.None })", [:opt, :cookies]) if k == q("set-cookie")
        hold("cx.mw.get(mut cx.rt, #{k})", [:opt, :str])
      when :[]=
        k = name.(args[0])
        nope("#{@now.entry.name} sets #{k}", n) if [q("set-cookie"), q("content-length")].include?(k)
        v = settle(expr(args[1]))
        v = need(v, :to_str) if opt?(v.type)
        nope("a header that is #{show(v.type)}", n) unless %i[str safe sym].include?(v.type)
        emit "cx.mw.put(#{k}, cx.rt.sound(#{v.code})?)"
        v
      when :delete
        k = name.(args[0])
        nope("#{@now.entry.name} deletes #{k}", n) if [q("set-cookie"), q("content-length")].include?(k)
        was = hold("cx.mw.get(mut cx.rt, #{k})", [:opt, :str])
        emit "cx.mw.del(#{k})"
        was
      when :key?, :has_key?, :include?
        k = name.(args[0])
        seen.(k)
        V.new("cx.mw.has(#{k})", :bool)
      end
    end

    # ---------- deciding at build time what is known there ----------

    def expr(node, used: true)
      return @pre.delete(node) if @pre&.key?(node)
      super
    end
    # Compiles a node now; whoever compiles it next gets this value.
    def pre(node) = ((@pre ||= {}.compare_by_identity)[node] = expr(node))
    def decided(v) = v.type == :bool && (v.code == "true" || v.code == "false") ? v.code == "true" : nil
    def bool(b) = V.new(b.to_s, :bool, b)

    def equal(a, b, no)
      a, b = b, a if among(b)
      if (set = among(a)) && b.lit.is_a?(String)
        return bool(no) unless set.include?(b.lit)
        return bool(!no) if set == [b.lit]
      end
      super
    end
    def both(n, stop_on_false)
      return super unless @fn.kind == :middleware
      a = pre(n.left)
      d = decided(a)
      if d == !stop_on_false then @pre.delete(n.left); return bool(d) end
      # The right side by itself, to see whether it decides the whole: `x && false` is false whatever x is.
      _, b = lines { @fn.depth += 1; r = expr(n.right); @fn.depth -= 1; r }
      db = decided(b)
      if !d.nil? && !db.nil? then @pre.delete(n.left); return bool(db) end
      if db == !stop_on_false && a.type == :bool then @pre.delete(n.left); return bool(db) end
      super
    end
    def on_unless_node(n, used: true)
      return super unless @fn.kind == :middleware
      d = decided(pre(n.predicate))
      return super if d.nil?
      @pre.delete(n.predicate)
      d ? body(n.else_clause&.statements) : body(n.statements)
    end
    def typed_call(me, n, args, used)
      if n.name == :in? && args.size == 1
        list = expr(args[0])
        nope("in? of #{show(list.type)}", n) unless list.type.is_a?(Array) && list.type[0] == :arr
        if (set = among(me)) && list.lit.is_a?(Array)
          return bool(false) if (set & list.lit).empty?
          return bool(true) if (set - list.lit).empty?
        end
        return V.new("false", :bool) if me.type == :nil
        return list.parts ? in_list(list, me) : nil
      end
      if n.name == :is_a? && args.size == 1 && @fn.kind == :middleware
        k = expr(args[0])
        nope("is_a? of #{args[0].slice}", n) unless k.type.is_a?(Array) && k.type[0] == :class
        t = bare(me.type)
        ruby = { str: String, safe: String, sym: Symbol, int: Integer, float: Float, bool: nil, nil: NilClass }[t.is_a?(Array) ? t[0] : t]
        ruby = Array if t.is_a?(Array) && t[0] == :arr
        nope("is_a? on #{show(me.type)}", n) unless ruby
        is = ruby <= k.type[1]
        return bool(false) unless is
        return opt?(me.type) ? V.new("#{settle(me).code}.is_some()", :bool) : bool(me.type != :nil)
      end
      super
    end

    # ---------- hosts and policies ----------

    # config.hosts. A host the plain names of the list allow goes on; for any other, Rails says whether it is blocked.
    def hosts
      return [] if @app.config.hosts.empty?
      l = facts.value(["hosts"], "config.hosts")
      more = facts.value(["hosts_more"], "config.hosts")
      ["if (cx.facts.list(#{l}).len() > 0 || cx.facts.flag(#{more})) && !cx.mw.host_ok(mut cx.rt, cx.facts.list(#{l}), #{env_at("HTTP_HOST")}, #{env_at("HTTP_X_FORWARDED_HOST")})? { fail cx.rt.elsewhere(\"a host that config.hosts may not allow\") }"]
    end

    # The content security policy header, as ActionDispatch::ContentSecurityPolicy::Middleware writes it.
    def csp
      return "mw_csp" if @fns.key?([:mw, "mw_csp"])
      facts.same(["csp", "shape"], "the shape of the content security policy")
      shape = facts.answer(["csp", "shape"])
      blocked("a content security policy source that is worked out for each request", shape["procs"][0]) if shape["procs"].any?
      name, text = facts.value(["csp", "name"], "the content security policy header"), facts.value(["csp", "template"], "the content security policy")
      put "mw_csp", ["if cx.mw.status == 304 || cx.mw.has(\"content-security-policy\") || cx.mw.has(\"content-security-policy-report-only\") { return .None }",
                     *(nonce ? ["let nonce = #{nonce}(mut cx)?", "let n = cx.rt.owned(nonce)"] : ["let n = \"\""]),
                     "cx.mw.put(cx.rt.owned(cx.facts.text(#{name})), rt.csp_fill(cx.rt.view(cx.facts.text(#{text})), n))"]
    end
    # The nonce of this request: made when it is first asked for, by the app's own generator.
    def nonce
      g = @app.config.content_security_policy_nonce_generator or return nil
      return "mw_nonce" if @fns.key?([:mw, "mw_nonce"])
      @fns[[:mw, "mw_nonce"]] = nil
      node, file = @app.lambda_node(g)
      key = [:mw, :nonce_gen]
      function(key, "mw_nonce_gen", file:, kind: :policy, mod: Object) do
        p = node.parameters&.parameters&.requireds&.first
        @fn.vars[p.name] = V.new("0", :policy_request) if p
        v = need(settle(body(node.body)), :to_s)
        nope("a nonce that is #{show(v.type)}", node) unless %i[str safe].include?(v.type)
        v
      end
      @fns[[:mw, "mw_nonce"]] = ["fn mw_nonce(mut cx: Cx) -> rt.S needs { #{Compiler::NEEDS} } fails { rt.Raise } {", "if cx.mw.nonce.is_empty() { let s = mw_nonce_gen(mut cx)?", "cx.mw.nonce = cx.rt.owned(s) }", "let n = cx.mw.nonce.clone()", "cx.rt.str(n)", "}"]
      "mw_nonce"
    rescue Unsupported => e
      blocked("the nonce generator of the content security policy: #{e.message}", e.at)
    end
    # What gems and Rails bring that a middleware or a policy may call.
    def class_call(me, n, args, used)
      k = me.type[1]
      if k == SecureRandom
        size = ->(default) { args[0] ? need(expr(args[0]), n.name).then { |v| v.type == :int ? v.code : nope("SecureRandom.#{n.name}(#{show(v.type)})", n) } : default.to_s }
        case n.name
        when :base64 then return hold("cx.rt.random_text(#{size.(16)}, 0)?", :str)
        when :urlsafe_base64 then return args.size <= 1 ? hold("cx.rt.random_text(#{size.(16)}, 1)?", :str) : nil
        when :hex then return hold("cx.rt.random_text(#{size.(16)}, 2)?", :str)
        end
        nope("SecureRandom.#{n.name}", n)
      end
      if k == ActiveSupport::SecurityUtils && n.name == :secure_compare && args.size == 2
        a, b = args.map { |x| need(settle(expr(x)), :secure_compare) }
        nope("secure_compare of #{show(a.type)} and #{show(b.type)}", n) unless [a, b].all? { %i[str safe].include?(_1.type) }
        return hold("cx.rt.secure_same(#{a.code}, #{b.code})", :bool)
      end
      super
    end
    def on_regular_expression_node(n)
      o = (n.ignore_case? ? Regexp::IGNORECASE : 0) | (n.multi_line? ? Regexp::MULTILINE : 0) | (n.extended? ? Regexp::EXTENDED : 0)
      V.new(nil, :regex, Regexp.new(n.unescaped, o))
    end
    def from_ruby(x) = x.is_a?(Regexp) ? V.new(nil, :regex, x) : super
    # `text.match?(pattern)`: the pattern becomes a program at build time.
    def matched(text, pattern, n)
      re = pattern.lit
      nope("a pattern that is worked out", n) unless re.is_a?(Regexp)
      text = settle(text)
      return bool(false).then { V.new("false", :bool) } if text.type == :nil
      nope("a pattern on #{show(text.type)}", n) unless %i[str safe sym].include?(text.type)
      hold("cx.rt.rx(#{text(Rx.compile(re))}, #{text.code})?", :bool)
    end
    def regex_call(me, n, args, _used) = n.name == :match? && args.size == 1 ? matched(need(expr(args[0]), :match?), me, n) : nil
    # What depends on how a text is encoded. What a middleware reads from the request is bytes to Ruby, and text here.
    ENCODED = %i[downcase upcase capitalize swapcase length size truncate humanize reverse chars]
    def str_call(me, n, args, used)
      if n.name == :match? && args.size == 1 && (p = pre(args[0])).type == :regex
        @pre.delete(args[0])
        return matched(me, p, n)
      end
      if @fn.kind == :middleware && ENCODED.include?(n.name)
        me = settle(me)
        emit "cx.rt.plain(#{me.code})?"
      end
      super
    end
    def on_string_node(n) = @fn.kind == :middleware && !n.unescaped.ascii_only? ? nope("a text that is not ASCII, in a middleware", n) : super
    def on_interpolated_string_node(n)
      nope("a text that is not ASCII, in a middleware", n) if @fn.kind == :middleware && n.parts.grep(Prism::StringNode).any? { !_1.unescaped.ascii_only? }
      super
    end
    alias sym_call str_call

    def policy_request_call(_me, n, _args, _used) = nope("a nonce made from the request (`request.#{n.name}`)", n)

    def permissions
      facts.same(["permissions", "shape"], "the shape of the permissions policy")
      shape = facts.answer(["permissions", "shape"])
      blocked("a permissions policy source that is worked out for each request", shape["procs"][0]) if shape["procs"].any?
      text = facts.value(["permissions", "template"], "the permissions policy")
      ["if !cx.mw.has(\"feature-policy\") && cx.facts.text(#{text}).len() > 0 { cx.mw.put(\"feature-policy\", cx.rt.owned(cx.facts.text(#{text}))) }"]
    end

    def write_tag_csp_meta_tag(*)
      return unless @app.config.content_security_policy
      nope("a content security policy of the controller's own") if controller_policy?
      return page("<meta name=\"csp-nonce\" />") unless (f = nonce)
      page "<meta name=\"csp-nonce\" content=\""
      v = hold("#{f}(mut cx)?", :str)
      emit "cx.rt.esc(#{v.code})"
      page "\" />"
    end
    def do_content_security_policy_nonce(_n, _a) = (f = nonce) ? hold("#{f}(mut cx)?", :str) : NIL
    def controller_policy? = false

    # ---------- gems whose middleware does nothing for an ordinary request ----------

    HANDS = {}
  end

  class Compiler
    prepend Around
    RAISED.merge!(Argument: "ArgumentError", BadAddress: "IPAddr::InvalidAddressError", BadMime: "Mime::Type::InvalidMimeType")
  end

  module Facts::Asks
    module_function

    def hosts(app) = app.config.hosts.grep(String).map(&:downcase)
    def hosts_more(app) = app.config.hosts.any? { !_1.is_a?(String) }

    def csp(app, what)
      c = app.config
      policy = c.content_security_policy
      case what
      when "name" then c.content_security_policy_report_only ? "content-security-policy-report-only" : "content-security-policy"
      when "shape"
        procs = policy ? policy.directives.values.grep(Array).flatten.grep(Proc).map { |p| p.source_location.then { |f, l| "#{app.rel(f)}:#{l}" } } : []
        { "policy" => !policy.nil?, "procs" => procs, "nonce" => c.content_security_policy_nonce_generator&.source_location&.then { |f, l| "#{app.rel(f)}:#{l}" },
          "auto" => [ActionView::Helpers::AssetTagHelper.try(:auto_include_nonce_for_scripts), ActionView::Helpers::AssetTagHelper.try(:auto_include_nonce_for_styles), ActionView::Helpers::JavaScriptHelper.try(:auto_include_nonce)] }
      when "template"
        return "" unless policy
        with = c.content_security_policy_nonce_generator ? (c.content_security_policy_nonce_directives || %w[script-src style-src]) : []
        policy.directives.filter_map do |d, sources|
          next (d if sources) unless sources.is_a?(Array)
          list = sources.map { |s| s.is_a?(Proc) ? raise("a source that is code") : s.to_s }
          bad = list.find { _1.include?(";") || _1 != _1.gsub(/[[:space:]]/, "") } and raise "Invalid Content Security Policy #{d}"
          "#{d} #{list.join(" ")}#{" 'nonce-\u0002'" if with.include?(d)}"
        end.join("; ")
      end
    end

    def permissions(app, what)
      policy = app.config.permissions_policy
      case what
      when "shape" then { "policy" => !policy.nil?, "procs" => policy ? policy.directives.values.flatten.grep(Proc).map { |p| p.source_location.then { |f, l| "#{app.rel(f)}:#{l}" } } : [] }
      when "template" then policy && !policy.directives.empty? ? policy.build(nil) : ""
      end
    end
  end
end
