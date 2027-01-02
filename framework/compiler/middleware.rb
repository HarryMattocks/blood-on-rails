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
    NIL = V.new(".None", :nil).freeze

    # What follows the opening of a request, for a session that is not in the cookie (dbsessions.rb).
    def after_open = ""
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
      scopes = owner.is_a?(Module) ? App.name_of(owner).to_s.split("::").then { |p| p.size.downto(1).map { |k| Object.const_get(p.first(k).join("::")) } } : []
      holder = [*scopes, Object].find { _1.const_defined?(short, false) } || [*scopes, Object].find { _1.const_defined?(short) }
      # Not found is not the same as nothing: a constant may be nil where the app is built and a text where it is served.
      return super unless holder && @app.varies?(short, owner)
      full = holder == Object ? short : "#{holder.name}::#{short}"
      # One that is no single text or number is taken as it is here, and must be the same where the app is served.
      if x && !Facts.kind(x) && (v = from_ruby(x))
        facts.same(["constant", full], "the constant #{full}")
        return v
      end
      fact(["const", full], "the constant #{full}", n)
    end

    # ---------- the chain ----------

    # Called once in every pass, after the routes. Writes the functions that stand around the pages.
    def around(table, blocked = nil)
      @conf_at = %w[session https hsts redirect defaults].to_h { [_1, facts.value(["conf", _1], "config: #{_1}")] }
      @json_at = %w[html seps].to_h { [_1, facts.value(["json_escapes", _1], "what JSON escapes: #{_1}")] }
      # The keys of the app's cookies are the app's to give, each start: how it comes by them (which digest its key
      # generator had when it was made) is not for the compiled program to work out again. With them come a signed
      # cookie and a sealed session cookie the app has just made, which the program must be able to read.
      @key_at = %w[session signed].to_h { [_1, facts.value(["cookie_key", _1], "the key of the #{_1} cookies") || blocked("the key of the app's #{_1} cookies cannot be asked for")] }
      @sample_at = %w[signed session].to_h { [_1, facts.value(["cookie_sample", _1], "a #{_1} cookie made by the app") || blocked("a #{_1} cookie of the app's making cannot be asked for")] }
      facts.same(["cookie_ways"], "how the app signs and seals its cookies")
      # No route is compiled when something around them could not be: then there is nothing to put them in.
      return @chained = false if blocked
      facts.same(["guarded"], "what keeps an app with Ruby")
      facts.same(["stack"], "the app's middleware and their order")
      facts.same(["ssl"], "config.ssl_options")
      # Rails' own middleware for these stand in every stack, with nothing to do until the app is given a policy or a list
      # of hosts. An app that has none where it is built must have none where it is served.
      facts.same(["csp", "shape"], "the shape of the content security policy")
      facts.same(["permissions", "shape"], "the shape of the permissions policy")
      facts.same(["hosts_set"], "whether there is a config.hosts")
      @env, @replaced, @blockers = {}, { true => [], false => [] }, []
      @chained = @app.own.any? || @app.config.hosts.any? || !!@app.config.content_security_policy || !!@app.config.permissions_policy
      return unless @chained
      @asked = {}
      env_at("REQUEST_METHOD")
      first = [true, false].map { link(0, _1) }
      # Everything that stands in the way is said at once, so that `bor check` need not be asked once for each.
      if @blockers.any?
        all = @blockers.uniq { [_1.message, _1.at] }
        blocked(all.size == 1 ? all[0].message : all.each_with_index.map { |b, i| "#{i + 1}. #{b.message}#{" (#{b.at})" if i.positive? && b.at}" }.join("  "), all[0].at)
      end
      inner
      keys = @env.keys.map { q(_1) }.join(", ")
      put "serve", <<~BLOOD.lines.map(&:chomp), ret: "http.Response"
        cx.mw.begin(mut cx.rt, req, [#{keys}])
        if !cx.mw.known { fail cx.rt.elsewhere("a method the compiled routes do not take") }
        cx.mw.opened = try { cx.rt.open(req, cx.facts.conf)?
        #{after_open}true } catch { rt.Raise { .. } => false }
        // What is not for compiled code at all goes to Rails at once, which runs its middleware itself.
        if !cx.mw.opened && cx.rt.err is .Elsewhere { fail rt.Raise {} }
        if cx.mw.reads { let _ = #{first[0]}(mut cx)? } else { let _ = #{first[1]}(mut cx)? }
        cx.mw.give()
      BLOOD
      missing = @asked.keys - (@written || {}).keys
      blocked("env[#{missing[0].inspect}], which no compiled middleware writes: only what the request itself says can be read", @asked[missing[0]]) if missing.any?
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
      keys = ["let .Ok(sealing) = (try std.enc.hex_decode_vec(cx.rt.owned(cx.facts.text(#{@key_at["session"]})))) else { return \"the key of the app's session cookie did not come as it should\" }",
              "let .Ok(signing) = (try std.enc.hex_decode_vec(cx.rt.owned(cx.facts.text(#{@key_at["signed"]})))) else { return \"the key of the app's signed cookies did not come as it should\" }",
              "cx.facts.conf.cookie_key = move sealing", "cx.rt.signed_key = move signing",
              "let unproved = cx.rt.keys_proved(cx.facts.conf.clone(), cx.facts.text(#{@sample_at["signed"]}), cx.facts.text(#{@sample_at["session"]}))", "if !unproved.is_empty() { return unproved }"]
      ["fn learn(mut cx: Cx, sent: [u8]) -> str needs { crypt.Ssl } {", "if !cx.facts.load(mut cx.rt, sent, #{q(facts.id)}, #{q(facts.kinds)}) { return cx.facts.why.clone() }",
       *@conf_at.map { |k, i| "cx.facts.conf.#{format(set[k], i)}" }, *keys, *@json_at.map { |k, i| "cx.rt.json_#{k} = cx.facts.flag(#{i})" }, "cx.facts.on = true", "\"\"", "}"].join("\n")
    end
    # Build's MAIN, with the middleware around the page where the app has any.
    def main_for(main)
      if chained?
        main = main.sub(/^cx\.rt\.open\(req, conf\)\?\n.*?^let a = cx\.rt\.finish\(conf\)\?\n/m) { "let a = serve(mut cx, req)?\n" }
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
      around_one(e, name, nn, reads, go)
    rescue Blocked => b
      @blockers << b
      nn
    rescue Unsupported
      raise
    rescue RuntimeError => err
      # One that cannot be read as it stands in this app: a reason like any other, and not the end of the build.
      @blockers << Blocked.new("#{e.name}: #{err.message}", nil)
      nn
    end
    def around_one(e, name, nn, reads, go)
      if !App::PLAIN.include?(e.name)
        hand = HANDS[e.name]
        # A hand's lines run on the way in; what it does on the way out stands after :go.
        if hand
          lines = send(hand, e)
          return put(name, lines.include?(:go) ? lines.map { _1 == :go ? go : _1 } : [*lines, go])
        end
        return compiled(e, name, nn, reads)
      end
      case e.name
      when "ActionDispatch::ShowExceptions"
        # As in Rails: an error becomes its page here, and the middleware outside this one see that page.
        put name, ["let ok = try { #{go}", "true } catch { rt.Raise { .. } => false }", "if !ok {", "if cx.facts.conf.engine && cx.rt.passes() { fail rt.Raise {} }", "cx.rt.undo_tx()",
                   "let page = cx.rt.failed_answer(cx.facts.conf)", "cx.mw.take(move page)", "cx.mw.paged_now()", "}"]
      when "ActionDispatch::HostAuthorization" then (h = hosts).empty? ? nn : put(name, [*h, go])
      when "ActionDispatch::ContentSecurityPolicy::Middleware" then @app.config.content_security_policy ? put(name, [go, "let _ = #{csp}(mut cx)?"]) : nn
      when "ActionDispatch::PermissionsPolicy::Middleware" then @app.config.permissions_policy ? put(name, [go, *permissions]) : nn
      else PASSES[e.name] ? put(name, [go, "cx.mw.pass(rt.#{PASSES[e.name]})"]) : nn
      end
    end

    # The page itself: what Build's MAIN does for an app with nothing around it.
    def inner
      page = Compiler::MAIN[/^cx\.rt\.open\(req, conf\)\?\n(.*?)^let a = cx\.rt\.finish\(conf\)\?\n/m, 1] or raise "build.rb: the lines between open and finish in MAIN are not found"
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
      a, x = mw_side(yes, tail)
      wa, @now.went = @now.went, went
      b, y = mw_side(no, tail)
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

    # One side of an `if` in `call`. A side that cannot be compiled, met before the app is called, is Rails': the
    # whole request goes there, this middleware with it (a body packed with gzip that the middleware unpacks).
    def mw_side(list, tail)
      went = @now.went
      depth = @fn.depth
      lines { mw_stmts(list, tail) }
    rescue Unsupported => e
      raise if went || list.empty?
      @now.went = went
      @fn.depth = depth
      [["if true { fail cx.rt.elsewhere(#{q("#{@now.entry.name}: #{e.message}")}) }"], V.new("0", :never)]
    end
    # What `call` gives back: the answer of the app as it is, or one of its own. Its own is Rails' to give.
    def mw_answer(n)
      n = n.body.body[0] while n.is_a?(Prism::ParenthesesNode) && n.body&.body&.size == 1
      return mw_branch(n, true) if n.is_a?(Prism::IfNode) || n.is_a?(Prism::UnlessNode)
      return mw_stmt(n) if n.is_a?(Prism::ReturnNode)
      # `call` with a rescue of its own (def call(env) ... rescue Zlib::Error ... end): an error that only other code
      # raises is never met in compiled code, so its answer is never given here; the rest is `call` as it stands.
      return mw_stmts(list_of_stmts(n.statements), true) if n.is_a?(Prism::BeginNode) && never_met?(n)
      if app_call?(n) then go; return NIL end
      if n.is_a?(Prism::MultiWriteNode) || n.is_a?(Prism::LocalVariableWriteNode) then r = mw_stmt(n); return r if @now.went end
      same = (n.is_a?(Prism::LocalVariableReadNode) && @now.parts[n.name] == :response) ||
             (n.is_a?(Prism::ArrayNode) && n.elements.size == 3 && n.elements.each_with_index.all? { |x, i| x.is_a?(Prism::LocalVariableReadNode) && @now.parts[x.name] == %i[status headers body][i] })
      return NIL if same && @now.went
      mw_own(n)
    end
    def never_met?(n)
      return false unless n.rescue_clause && !n.ensure_clause && !n.else_clause && n.statements
      c = n.rescue_clause
      while c
        return false if c.exceptions.empty?
        kinds = c.exceptions.flat_map { |e| rescued(e, c) }
        return false if Compiler::RAISED.any? { |_, k| kinds.any? { Object.const_get(k) <= _1 } }
        c = c.subsequent
      end
      true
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

    # A method of the middleware that is given a block: the block is written out where the method yields. It may only
    # use what it is given, because it is compiled inside the method.
    def call_with_block(d, vals, n)
      b = n.block
      nope("a block handed on with &", n) unless b.is_a?(Prism::BlockNode)
      outside = ->(x) { (x.is_a?(Prism::LocalVariableReadNode) && x.depth.positive?) || x.is_a?(Prism::InstanceVariableReadNode) || x.compact_child_nodes.any?(&outside) }
      nope("a block that uses names from outside it, given to a method of the middleware", b) if b.body && outside.(b.body)
      cls = "#{@fn.cls}&#{b.location.start_line}:#{b.location.start_column}"
      (@yields ||= {})[cls] = b
      call_def(d, nil, vals, n, kind: :middleware, mod: @fn.mod, cls:)
    end
    def on_yield_node(n)
      return super unless @fn.kind == :middleware
      b = (@yields ||= {})[@fn.cls] or nope("yield in a method that was given no block", n)
      vals = (n.arguments&.arguments || []).map { settle(expr(_1)) }
      names = case b.parameters
              when nil then []
              when Prism::NumberedParametersNode then (1..b.parameters.maximum).map { :"_#{_1}" }
              when Prism::ItParametersNode then [:it]
              else b.parameters.parameters&.requireds&.map { _1.respond_to?(:name) ? _1.name : nope("a block that takes its argument apart", b) } || []
              end
      scope(names.zip(vals).to_h { |k, v| [k, v || NIL] }) { body(b.body) }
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
        env_written(k)
        # The page reads this one as text.
        emit "let _ = cx.rt.sound(#{v.code})?" if MOVED[k] && v.type == :str
        nope("env[#{k.inspect}] may become nothing, and the page reads it", n) if MOVED[k] && v.type != :str
        emit "cx.mw.env_set(#{env_at(k)}, #{coerce(v, [:opt, :str]).code})"
        v
      when :delete
        k = env_key(args[0])
        nope("#{@now.entry.name} deletes env[#{k.inspect}], which the page was read from before", n) if FIXED.include?(k) || k.start_with?("rack.", "action_dispatch.", "action_controller.", "puma.")
        env_written(k)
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
    def env_written(k)
      return if (@written ||= {}).key?(k)
      @written[k] = true
      @changed = true
    end
    # REQUEST_METHOD. Which methods it can be is known for each of the two chains, so a test for another one is decided here.
    def verb(overridden)
      v = hold(overridden ? "cx.mw.verb_in(mut cx.rt, #{env_at("REQUEST_METHOD")})?" : "(cx.mw.env(mut cx.rt, #{env_at("REQUEST_METHOD")})? ?? #{zero(:str)})", :str)
      # Only in `call` itself, which is written once for each chain: a method it calls is written once for both.
      (@among ||= {})[v.code] = VERBS[@now.reads] if in_call?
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

    # ---------- the request as Rack and Rails read it ----------

    def rack_request_call(_me, n, args, used)
      head = ->(k) { hold("cx.mw.env(mut cx.rt, #{env_at(k)})?", [:opt, :str]) }
      case n.name
      when :env then V.new("0", :env)
      when :media_type then hold("cx.mw.media_type(mut cx.rt, #{env_at("CONTENT_TYPE")})?", [:opt, :str])
      when :path_info, :path then hold("(cx.mw.env(mut cx.rt, #{env_at("PATH_INFO")})? ?? #{zero(:str)})", :str)
      when :query_string then hold("(cx.mw.env(mut cx.rt, #{env_at("QUERY_STRING")})? ?? #{zero(:str)})", :str)
      when :request_method then verb((at_of("Rack::MethodOverride") || 1 << 30) < @now.entry.at)
      when :get?, :post?, :put?, :patch?, :delete?, :head?, :options? then equal(verb((at_of("Rack::MethodOverride") || 1 << 30) < @now.entry.at), from_ruby(n.name.to_s.chomp("?").upcase), false)
      when :POST
        # The whole form as Rack reads it, with every error it may raise on the way: Rails reads it, and answers.
        return nil unless args.empty? && n.block.nil?
        # Asked for what it may raise only, its value dropped: a form that was read here without a fault and is
        # within the limits of Rack's reader raises nothing there either (the limits are the build's, names.rb).
        if used == false
          facts.same(["rack_form_limits"], "how large a form Rack reads")
          bytes, pairs = facts.answer(["rack_form_limits"]).split.map(&:to_i)
          emit "cx.rt.form_whole(#{bytes}, #{pairs})?"
          return NIL
        end
        emit "if true { fail cx.rt.elsewhere(\"a form that Rack reads whole\") }"
        NIL
      when :host
        # Rack's own reading of the host: what a proxy said it was, else the Host header, without the port.
        hold("cx.mw.rack_host(mut cx.rt, #{env_at("HTTP_FORWARDED")}, #{env_at("HTTP_X_FORWARDED_HOST")}, #{env_at("HTTP_HOST")})?", :str)
      when :form_data?, :parseable_data?
        return nil unless args.empty? && n.block.nil?
        t = held(hold("cx.mw.media_type(mut cx.rt, #{env_at("CONTENT_TYPE")})?", [:opt, :str]))
        kinds = n.name == :form_data? ? Rack::Request::Helpers::FORM_DATA_MEDIA_TYPES : Rack::Request::Helpers::PARSEABLE_DATA_MEDIA_TYPES
        among = "(match #{t.code} { .Some(x) => #{kinds.map { "cx.rt.same(x, #{text(_1)})" }.join(" || ")}, .None => false })"
        return V.new(among, :bool) if n.name == :parseable_data?
        # A POST that names no kind is a form to Rack; the method is the one the request came with.
        post = equal(verb(false), from_ruby("POST"), false)
        hold("((#{post.code} && !#{t.code}.is_some()) || #{among})", :bool)
      when :user_agent then head.("HTTP_USER_AGENT")
      when :referer, :referrer then head.("HTTP_REFERER")
      when :get_header, :fetch_header then args.size == 1 && !n.block ? env_call(V.new("0", :env), Struct.new(:name, :block, :location).new(:[], nil, n.location), args, true) : nil
      when :form_pairs
        # As Rack reads a form: parts between "&", each cut at its first "=" and unescaped. A form in several parts is Rails'.
        sep = Rack::QueryParser::DEFAULT_SEP
        nope("this version of Rack's form reading", n) unless sep == "&" || sep == /& */n
        emit "cx.mw.form_pairs(mut cx.rt, #{env_at("CONTENT_TYPE")}, #{env_at("REQUEST_METHOD")}, #{env_at("RAW_POST_DATA")}, #{sep != "&"})?"
        V.new("0", :form_pairs)
      end
    end
    def ad_request_call(me, n, args, used)
      case n.name
      when :media_type then hold("cx.mw.media_type_known(mut cx.rt, #{mimes}, #{env_at("CONTENT_TYPE")})?", [:opt, :str])
      when :raw_post then hold("(cx.mw.env(mut cx.rt, #{env_at("RAW_POST_DATA")})? ?? #{zero(:str)})", :str)
      when :env, :get_header, :fetch_header, :user_agent, :referer, :referrer, :query_string then rack_request_call(me, n, args, used)
      end
    end
    # Every media type Rails knows where the app runs, as "name<tab>its own name<tab>symbol".
    def mimes
      ok = "[a-zA-Z0-9][a-zA-Z0-9#{Regexp.escape('!#$&-^_.+')}]{0,126}"
      nope("this version of Rails' media types") unless Mime::Type::MIME_NAME == ok && Mime::Type::MIME_REGEXP.source.gsub("\\/", "/").start_with?("\\A(?:\\*/\\*|#{ok}/(?:\\*|#{ok})(?>")
      i = facts.value(["mimes"], "the media types Rails knows")
      "cx.facts.list(#{i})"
    end
    def mime_call(me, n, _args, _used)
      case n.name
      when :symbol then hold("cx.rt.mime(#{mimes}, #{me.code}, 2)?", [:opt, :sym])
      when :to_s, :to_str then need(hold("cx.rt.mime(#{mimes}, #{me.code}, 1)?", [:opt, :str]), :to_s)
      end
    end
    # The fields of a form, each a name and what was given for it, which is nothing where there was no "=".
    def form_pairs_call(_me, n, _args, _used)
      b = n.block
      names = b.is_a?(Prism::BlockNode) && b.parameters.is_a?(Prism::BlockParametersNode) ? b.parameters.parameters.requireds.map { _1.respond_to?(:name) ? _1.name : nil } : []
      nope("form_pairs.#{n.name} without a block of |name, value|", n) unless names.size == 2 && names.all?
      each_pair = lambda do |&per|
        i = tmp
        emit "let #{i}: u64 = 0"
        emit "while #{i} < cx.mw.pairs.len() {"
        emit "let k#{i} = cx.mw.pairs[#{i}].0"
        emit "let v#{i} = cx.mw.pairs[#{i}].1"
        emit "#{i} += 1"
        scope({ names[0] => V.new("k#{i}", :str), names[1] => V.new("v#{i}", [:opt, :str]) }) { @fn.depth += 1; per.(body(b.body)); @fn.depth -= 1 }
        emit "}"
      end
      case n.name
      when :flat_map, :map
        t = nil
        code, = lines do
          each_pair.call do |v|
            many = n.name == :flat_map && v.type.is_a?(Array) && v.type[0] == :arr
            vs = many ? (v.parts ? v.parts[1].map { settle(_1) } : nope("flat_map of a list that is worked out", n)) : [settle(v)]
            t = vs.map(&:type).reduce(t) { |a, x| join(a, x) }
            vs.each { |x| emit "@@.push(@#{x.code}@#{x.type.inspect}@)" }
          end
        end
        return V.new(nil, [:arr, :nil], []) if t.nil?
        list = hold("#{arrays(t)}_new([])", [:arr, t])
        # Each value is fitted to what the list holds once that is known.
        @fn.lines.concat(code.map { |l| l.sub(/@@\.push\(@(.*)@(.*?)@\)/) { "#{slot(arrays(t), list)}.push(#{coerce(V.new($1, eval($2)), t).code})" } })
        list
      when :any?
        r = tmp
        emit "let #{r} = false"
        each_pair.call { |v| emit "if #{truth(settle(v))} { #{r} = true }" }
        V.new(r, :bool)
      end
    end
    def rails_app_call(_me, n, args, _used) = n.name == :importmap && args.empty? && defined?(Importmap) ? V.new("0", :importmap) : nil
    # The import map as JSON: made once, when the app has started (Importmap::Map keeps it), so it is asked for at the start.
    def importmap_call(_me, n, args, _used)
      return nil unless n.name == :to_json
      o = args.size == 1 && args[0].is_a?(Prism::KeywordHashNode) ? expr(args[0]).lit : {}
      r = o[:resolver]
      nope("importmap.to_json without the helpers of a controller as its resolver", n) unless o.keys == [:resolver] && r.type.is_a?(Array) && r.type[0] == :helpers
      asset_host(n, r.type[1] == :self ? nil : r.type[1])
      fact(["importmap", r.type[1] == :self ? "ActionController::Base" : r.type[1]], "the import map", n)
    end

    # A `rescue` around code in which nothing can raise is left out: Blood refuses a catch that no failure reaches.
    def on_begin_node(n)
      return super unless n.rescue_clause && !n.ensure_clause && !n.else_clause
      code, v = lines { @fn.depth += 1; r = settle(body(n.statements)); @fn.depth -= 1; r }
      return super if code.any? { _1.match?(/\)\?(?!\?)|\bfail /) }
      @fn.lines.concat(code)
      v
    end

    # ---------- lists ----------

    def join(a, b, at = nil)
      empty = ->(t) { t == [:arr, :nil] }
      list = ->(t) { t.is_a?(Array) && t[0] == :arr }
      return b if empty.(a) && list.(b)
      return a if empty.(b) && list.(a)
      super
    end
    def coerce(v, t, node = nil)
      return hold("#{arrays(t[1])}_new([])", t) if v.type == [:arr, :nil] && t.is_a?(Array) && t[0] == :arr && t[1] != :nil
      super
    end
    def blood(t) = %i[ip mime].include?(t) ? "rt.S" : super
    def same(a, b, t) = t == :ip ? "cx.rt.same(#{a}, #{b})" : super
    def ruby_class(t)
      t = bare(t)
      return Array if t.is_a?(Array) && t[0] == :arr
      { str: String, safe: String, sym: Symbol, int: Integer, float: Float, nil: NilClass }[t]
    end
    def new_list(t) = hold("#{arrays(t)}_new([])", [:arr, t])
    # A list the source spells out, taken one by one: for what has no form the program could keep in a list.
    def spelt?(me) = me.parts && me.parts[0] == :list && me.parts[1].all? { !_1.lit.nil? }
    def arr_call(me, n, args, used)
      b = n.block
      one = ->(blk) { blk.is_a?(Prism::BlockNode) ? (blk.parameters.is_a?(Prism::NumberedParametersNode) ? :_1 : blk.parameters.is_a?(Prism::ItParametersNode) ? :it : blk.parameters&.parameters&.requireds&.first&.name) : nil }
      if spelt?(me) && b.is_a?(Prism::BlockNode) && (me.type[1] == :ipnet || (@fn.kind == :middleware && n.name == :each)) && me.parts[1].size <= 32
        name = one.(b)
        case n.name
        when :each
          me.parts[1].each { |x| scope(name ? { name => x } : {}) { body(b.body) } }
          return me
        when :any?, :all?, :none?
          r = tmp
          emit "let #{r} = #{n.name != :any?}"
          me.parts[1].each do |x|
            code, c = lines { @fn.depth += 1; v = scope(name ? { name => x } : {}) { truth(settle(body(b.body))) }; @fn.depth -= 1; v }
            emit "if #{r} == #{n.name != :any?} {"
            @fn.lines.concat(code)
            emit "#{r} = #{n.name == :all? ? c : n.name == :any? ? c : "!(#{c})"}"
            emit "}"
          end
          return V.new(r, :bool)
        end
      end
      nope("a list of #{show(me.type[1])} used like this", n) if me.type[1] == :ipnet
      case n.name
      when :grep, :compact
        if n.name == :grep
          k = args.size == 1 && expr(args[0])
          nope("grep of anything but a class", n) unless k && k.type.is_a?(Array) && k.type[0] == :class && !b
        end
        me = settle(me)
        t = me.type[1]
        return me if t == :nil
        cls = ruby_class(t) or nope("#{n.name} of a list of #{show(t)}", n)
        return new_list(bare(t)) if n.name == :grep && !(cls <= k.type[1])
        return me unless opt?(t)
        out = new_list(bare(t))
        i = tmp
        emit "for #{i} in 0..#{slot(arrays(t), me)}.len() { if #{slot(arrays(t), me)}[#{i}] is .Some(x) { #{slot(arrays(bare(t)), out)}.push(x) } }"
        return out
      when :reverse
        me = settle(me)
        return me if me.type[1] == :nil
        t = me.type[1]
        out = new_list(t)
        i = tmp
        emit "let #{i} = #{slot(arrays(t), me)}.len()"
        emit "while #{i} > 0 { #{i} -= 1"
        emit "let x = #{slot(arrays(t), me)}[#{i}]"
        emit "#{slot(arrays(t), out)}.push(x) }"
        return out
      when :take_while
        nope("take_while without a block", n) unless b.is_a?(Prism::BlockNode)
        me = settle(me)
        return me if me.type[1] == :nil
        t = me.type[1]
        out = new_list(t)
        each(arrays(t), me, t, b) { |v, x| emit "if !(#{truth(settle(v))}) { break }"; emit "#{slot(arrays(t), out)}.push(#{x})" }
        return out
      when :[]
        if args.size == 1 && !args[0].is_a?(Prism::RangeNode) && !(me.parts && me.lit)
          i = need(expr(args[0]), :[])
          i = hold(i.code, :int) if i.type == :int
          if i.type == :int
            me = settle(me)
            # Things of several kinds written out one by one are a pair or more, not a list of one kind.
            if tup?(me.type) then it = given(i, n); return tup_call(me, Hashes::Rewritten.new(n, [it], nil, :[]), [it], used) end
            return NIL if me.type[1] == :nil
            t = me.type[1]
            at = tmp
            emit "let #{at}: i64 = if #{i.code} < 0 { #{slot(arrays(t), me)}.len().to_i64() + #{i.code} } else { #{i.code} }"
            # Where an element may itself be nil, nil is also what stands past the ends.
            return hold("(if #{at} >= 0 && #{at} < #{slot(arrays(t), me)}.len().to_i64() { #{slot(arrays(t), me)}[#{at}.to_u64()] } else { #{zero(t)} })", t) if opt?(t) && !any?(t[1])
            whole = opt?(t) || any?(t)
            it = "#{slot(arrays(t), me)}[#{at}.to_u64()]"
            return hold("(if #{at} >= 0 && #{at} < #{slot(arrays(t), me)}.len().to_i64() { #{whole ? it : "Option<#{blood(t)}>.Some(#{it})"} } else { #{whole ? nothing(t) : "Option<#{blood(t)}>.None"} })", opt(t))
          end
        end
        if args.size == 1 && args[0].is_a?(Prism::RangeNode)
          r = expr(args[0])
          # From the start on, which is never past the end: any other start may give nil in Ruby.
          nope("a part of a list that does not start at 0", n) unless r.parts[0].lit == 0
          me = settle(me)
          return me if me.type[1] == :nil
          t = me.type[1]
          out = new_list(t)
          len, e, i = tmp, tmp, tmp
          last = hold(r.parts[1].code, :int)
          emit "let #{len}: i64 = #{slot(arrays(t), me)}.len().to_i64()"
          emit "let #{e}: i64 = std.num.clamp((if #{last.code} < 0 { #{len} + #{last.code} } else { #{last.code} }) + 1, 0, #{len})"
          emit "for #{i} in 0..#{e}.to_u64() { let x = #{slot(arrays(t), me)}[#{i}]"
          emit "#{slot(arrays(t), out)}.push(x) }"
          return out
        end
      end
      super
    end
    def plus_lists(a, b, n)
      a, b = settle(a), settle(b)
      nope("`+` between #{show(a.type)} and #{show(b.type)}", n) unless b.type.is_a?(Array) && b.type[0] == :arr
      t = join(a.type, b.type, nil)[1]
      return a if t == :nil
      out = new_list(t)
      [a, b].each do |l|
        next if l.type[1] == :nil
        i = tmp
        emit "for #{i} in 0..#{slot(arrays(t), l)}.len() { let x = #{slot(arrays(t), l)}[#{i}]"
        emit "#{slot(arrays(t), out)}.push(x) }"
      end
      out
    end

    # ---------- addresses ----------

    def ip_call(_me, _n, _args, _used) = nil
    # A range of addresses the source names (IPAddr.new("10.0.0.0/8")): its family, and where it begins and ends.
    def ipnet_call(me, n, args, _used)
      return nil unless %i[include? ===].include?(n.name) && args.size == 1
      a = need(settle(expr(args[0])), :include?)
      nope("#{n.name} of #{show(a.type)} in a range of addresses", n) unless a.type == :ip
      x = me.lit
      r = x.to_range
      hex = format("%02x%032x%032x", x.ipv4? ? 4 : 6, r.first.to_i, r.last.to_i)
      hold("cx.rt.ip_within(#{a.code}, #{text(hex)})", :bool)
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
      right, b = lines { @fn.depth += 1; r = settle(expr(n.right)); @fn.depth -= 1; r }
      db = decided(b)
      if !d.nil? && !db.nil? then @pre.delete(n.left); return bool(db) end
      if db == !stop_on_false && a.type == :bool then @pre.delete(n.left); return bool(db) end
      # `thing && yes_or_no`: nil when there is no thing, as in Ruby.
      if stop_on_false && opt?(a.type) && bare(a.type) != :bool && b.type == :bool
        @pre.delete(n.left)
        r = tmp
        emit "let #{r}: Option<bool> = .None"
        emit "if #{truth(a)} {"
        @fn.lines.concat(right)
        emit "#{r} = .Some(#{b.code})"
        emit "}"
        return V.new(r, [:opt, :bool])
      end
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
      return plus_lists(me, expr(args[0]), n) if n.name == :+ && args.size == 1 && me.type.is_a?(Array) && me.type[0] == :arr
      # A list the source spells out is taken one by one here, before it is made a list of the program.
      return arr_call(me, n, args, used) if spelt?(me) && n.block.is_a?(Prism::BlockNode) && (me.type[1] == :ipnet || (@fn.kind == :middleware && n.name == :each))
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

    # The content security policy header, as ActionDispatch::ContentSecurityPolicy::Middleware writes it. The helper sends
    # the policy with a mark where the nonce goes and one for each source that is code; such a source is compiled.
    def csp
      return "mw_csp" if @fns.key?([:mw, "mw_csp"])
      @fns[[:mw, "mw_csp"]] = nil
      facts.same(["csp", "shape"], "the shape of the content security policy")
      shape = facts.answer(["csp", "shape"])
      blocked("a content security policy with nonces put into every script and style tag by itself", "config") if shape["auto"].any?
      name, text = facts.value(["csp", "name"], "the content security policy header"), facts.value(["csp", "template"], "the content security policy")
      procs = @app.config.content_security_policy.directives.values.grep(Array).flatten.grep(Proc)
      blocked("a content security policy with more than 60 sources that are code", "config") if procs.size > 60
      made = procs.each_with_index.map { |p, k| policy_source(p, k) }
      walk = ["let t = cx.rt.owned(cx.facts.text(#{text}))", "let tb: [u8] = t", "let o = std.bytes.Bytes.with_capacity(tb.len() + 128)", "let i: u64 = 0", "let any = false", "let sep = false", "while i < tb.len() {", "let c = tb[i]", "if c == 2 { o.push_str(n) }",
              # Rails joins the sources there are with one space: a source that is code and gives nothing leaves none.
              "else if c == 3 { sep = true }", "else if c == 4 { sep = false }", "else if c == ';' { o.push_byte(c)\nany = false\nsep = false }",
              "else if c == 1 && i + 1 < tb.len() { i += 1", "let k = tb[i]", *made.each_with_index.map { |code, k| "#{"else " if k.positive?}if k == #{48 + k} {\n#{code.join("\n")}\n}" }, "}",
              "else { if sep { if any { o.push_byte(' ') }\nsep = false\nany = true }\no.push_byte(c) }", "i += 1", "}", "if cx.rt.csp_apply(o.into_str_lossy(), n)? is .Some(h) { cx.mw.put(cx.rt.owned(cx.facts.text(#{name})), h) }"]
      put "mw_csp", ["if cx.mw.status == 304 || cx.mw.has(\"content-security-policy\") || cx.mw.has(\"content-security-policy-report-only\") { return .None }",
                     *(nonce ? ["let nonce = #{nonce}(mut cx)?", "let n = cx.rt.owned(nonce)"] : ["let n = \"\""]),
                     *(procs.empty? ? ["if cx.rt.csp_apply(rt.csp_fill(cx.rt.view(cx.facts.text(#{text})), n), n)? is .Some(h) { cx.mw.put(cx.rt.owned(cx.facts.text(#{name})), h) }"] : walk)]
    end
    # A source of the policy that is code (`-> { ... }`). Rails runs it for every answer, on the controller or the request;
    # here it may ask neither, only what the app itself knows. Gives the lines that write its sources into `o`.
    def policy_source(proc, k)
      node, file = @app.lambda_node(proc)
      key = [:mw, :policy_source, k]
      v = nil
      function(key, "mw_csp_#{k}", file:, kind: :policy, mod: Object) { v = settle(body(node.body)) }
      t = v.type
      got = tmp
      one = ->(x, _sep = nil) { "cx.rt.csp_source(mut o, #{x}, any)?\nany = true\nsep = false" }
      call = "let #{got} = mw_csp_#{k}(mut cx)?"
      case t
      when :nil then [call.sub("let #{got} = ", "let _ = ")]
      when :str then [call, one.(got)]
      when [:opt, :str] then [call, "if #{got} is .Some(x) { #{one.("x")} }"]
      when [:arr, :str] then arrays(:str); [call, "for j in 0..cx.a_rt_s[#{got}.to_u64()].len() { let x = cx.a_rt_s[#{got}.to_u64()][j]", one.("x", "j > 0"), "}"]
      when [:arr, :nil] then [call.sub("let #{got} = ", "let _ = ")]
      else nope("a content security policy source that gives #{show(t)}", node)
      end
    rescue Unsupported => e
      blocked("a content security policy source that is worked out for each request: #{e.message}", e.at || file)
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
        when :alphanumeric then return args.size <= 1 ? hold("cx.rt.random_word(#{size.(16)})?", :str) : nil
        when :uuid
          if args.empty?
            u = tmp
            emit "let #{u}: str = rt.w_uuid(mut cx.rt)?"
            return hold("cx.rt.str(#{u})", :str)
          end
        end
        nope("SecureRandom.#{n.name}", n)
      end
      one = ->(what) { nope("#{App.name_of(k)}.#{n.name} with these arguments", n) unless args.size == 1; need(settle(expr(args[0])), n.name).then { |v| any?(v.type) && (kinds_of(v.type) - %i[str safe]).empty? ? settle(V.new(nil, :str, nil, [v])) : v }.tap { |v| nope("#{App.name_of(k)}.#{n.name} of #{show(v.type)}", n) unless %i[str safe].include?(v.type) } }
      case [App.name_of(k), n.name]
      when ["Rack::Utils", :unescape_path] then return hold("cx.rt.unescape_path(#{one.(:s).code})", :str)
      when ["Rack::Utils", :unescape] then return hold("cx.rt.unescape_form(#{one.(:s).code})?", :str)
      when ["Rack::Request", :new], ["ActionDispatch::Request", :new]
        nope("#{App.name_of(k)}.new of something that is not the request", n) unless args.size == 1 && expr(args[0]).type == :env
        return V.new("0", k == Rack::Request ? :rack_request : :ad_request)
      when ["Mime::Type", :lookup] then return V.new(one.(:s).code, :mime)
      when ["IPAddr", :new] then return hold("cx.rt.ip(#{one.(:s).code})?", :ip)
      when ["Digest::SHA256", :digest] then return hold("cx.rt.sha256(#{one.(:s).code}, false)", :str)
      when ["Digest::SHA256", :hexdigest] then return hold("cx.rt.sha256(#{one.(:s).code}, true)", :str)
      when ["Digest::SHA256", :base64digest] then return hold("cx.rt.base64(cx.rt.sha256(#{one.(:s).code}, false))", :str)
      when ["Base64", :strict_encode64] then return hold("cx.rt.base64(#{one.(:s).code})", :str)
      when ["Rails", :application] then return V.new("0", :rails_app) if args.empty?
      end
      return V.new("0", [:helpers, k.name]) if n.name == :helpers && args.empty? && k.is_a?(Class) && k <= ActionController::Base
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
    def from_ruby(x) = x.is_a?(Regexp) ? V.new(nil, :regex, x) : defined?(IPAddr) && x.is_a?(IPAddr) ? V.new(nil, :ipnet, x) : super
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
      case n.name
      when :dup, :+@, :freeze, :itself then return me if args.empty?
      when :force_encoding
        return V.new(me.code, me.type, me.lit, me.parts) if utf8_named?(args[0]) || args[0]&.slice.to_s.match?(/\A(::)?Encoding::(BINARY|ASCII_8BIT)\z/)
        nope("force_encoding(#{args[0]&.slice})", n)
      when :valid_encoding?
        # Bytes are always valid as bytes: the question only means something for a text that was just called UTF-8.
        nope("valid_encoding? of a text whose encoding is not known here", n) unless forced_utf8?(n.receiver)
        return V.new("cx.rt.utf8(#{settle(me).code})", :bool)
      when :scrub
        nope("scrub of a text whose encoding is not known here", n) unless forced_utf8?(n.receiver)
        nope("scrub with anything but \"\"", n) unless args.size == 1 && expr(args[0]).lit == ""
        return hold("cx.rt.scrub(#{settle(me).code})", :str)
      when :delete
        c = args.size == 1 && expr(args[0]).lit
        nope("delete of more than one plain character", n) unless c.is_a?(String) && c.bytesize == 1 && c.ascii_only? && !"^-\\".include?(c)
        return hold("cx.rt.without(#{settle(me).code}, #{c.ord})", :str)
      end
      super
    end
    def utf8_named?(node) = node && (node.slice.match?(/\A(::)?Encoding::UTF_8\z/) || (node.is_a?(Prism::StringNode) && node.unescaped.casecmp?("utf-8")))
    def forced_utf8?(node)
      node = node.receiver while node.is_a?(Prism::CallNode) && %i[dup itself].include?(node.name)
      node.is_a?(Prism::CallNode) && node.name == :force_encoding && utf8_named?(node.arguments&.arguments&.first)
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

    # Their `call` is not compiled: it was read, and what is written here is what it does for a request that is none of
    # its own. READ names the files that were read, by the start of their SHA-256: another version of a gem keeps the app
    # with Ruby until somebody has read that one too.
    HANDS = { "RequestStore::Middleware" => :hand_request_store, "Sentry::Rails::CaptureExceptions" => :hand_sentry, "Sentry::Rails::RescuedExceptionInterceptor" => :hand_sentry,
              "OmniAuth::Builder" => :hand_omniauth, "Rack::Deflater" => :hand_squeeze, "Rack::Brotli" => :hand_squeeze }
    # sentry-rails and sentry-ruby 6.2.0 (the second digest of each) differ from 7.1.0 only in what is done with an error
    # (no context of the execution is sent, and a transaction that ends in one is closed as 500 whatever the error) and
    # in a transaction's start (no time in the queue): errors and traced requests are Rails' in every version.
    READ = { "request_store/middleware.rb" => %w[993ea071c7001d5f], "sentry/rails/capture_exceptions.rb" => %w[64b32a4273498378 2bcd6084d21a6df0], "sentry/rack/capture_exceptions.rb" => %w[52227a73a5fa7579 f52b5483d1c53646],
             "sentry/rails/rescued_exception_interceptor.rb" => %w[02a53b5836f95333], "omniauth/strategy.rb" => %w[b78e5728661baba1 4e328c14ff160e8a d9491beaa667c1ae ba5dde7131095c8b],
             "omniauth/builder.rb" => %w[5ab27b44adfadecb 91d6b32596edcf93], "omniauth/strategy/paths.rb" => %w[4a58fc6bdeb4a216],
             "omniauth/strategies/openid_connect.rb" => %w[b68ef4fcab1af5a1], "rack/deflater.rb" => %w[092b95e69b49f978], "rack/brotli/deflater.rb" => %w[89533035793de532] }
    def read!(klass, method = :call)
      file = klass.instance_method(method).source_location&.first.to_s
      known = READ.find { |end_of, _| file.end_with?("/lib/#{end_of}") }
      blocked("#{klass.name}: a version of this gem whose middleware has not been read (#{file[%r{/gems/([^/]+)/}, 1]})", klass.name) unless known && known[1].include?(Digest::SHA256.file(file).hexdigest[0, 16])
    end

    # request_store 1.7.0, lib/request_store/middleware.rb. `call` starts a store for the thread (RequestStore.begin!),
    # calls the app, and ends and clears the store when the body has been sent. It reads nothing of the request and
    # changes nothing in the answer. No request has to go to Rails for it: compiled code has no way to read the store
    # (a route that calls RequestStore is not compiled).
    def hand_request_store(e)
      read!(e.klass)
      []
    end

    # sentry-rails 7.1.0 and 7.2.0 (lib/sentry/rails/capture_exceptions.rb, rescued_exception_interceptor.rb) on sentry-ruby
    # 6.5 to 7.2 (lib/sentry/rack/capture_exceptions.rb). Both begin with `return @app.call(env) unless Sentry.initialized?`.
    # Initialized, the first one follows every request (a scope, a transaction, the count of sessions) and reports errors,
    # which a compiled page would escape. Not initialized, it does nothing. Initialized without tracing or profiling
    # (a DSN and no sample rate), what it sends for a request that ends well is the count of sessions only: then a
    # compiled page is answered here, and one that ends in an error Sentry would report is handed to Rails whole, which
    # raises it again under Sentry's eyes (Rt.passes). With tracing or profiling on, every request is Sentry's to follow
    # and the compiled routes stay off. Which of these holds is asked at the build and again at every start.
    def hand_sentry(e)
      read!(e.klass)
      read!(e.klass.superclass) if e.klass.superclass.name == "Sentry::Rack::CaptureExceptions"
      how = facts.answer(["reports", "sentry"])
      blocked("Sentry follows every request where the app is built (tracing or profiling is on), and a compiled page would not be seen by it", e.name) if how == "follows"
      facts.same(["reports", "sentry"], "how Sentry reports")
      @reports = { "off" => 0, "errors" => 1, "all" => 2 }.fetch(how)
      []
    end
    # 0: nobody is told of errors; 1: errors are Rails' to answer, but for those Sentry leaves out; 2: every error is.
    def reports = @reports || 0

    # omniauth 2.1.4, lib/omniauth/strategy.rb (`call!`) and builder.rb. Each provider is a strategy that answers itself
    # only on its two paths: where sign-in starts and where the provider sends the visitor back (`on_request_path?`,
    # `on_callback_path?`: the path in small letters without a last "/", compared without regard to case). On every other
    # path it calls the app and touches neither the request nor the answer. That is not so in test mode (mock_call!), with
    # a strategy that has an `other_phase` of its own, or with a path that is code: with any of these the app stays with Ruby.
    # A request for one of the two paths of any provider goes to Rails; the paths are asked for at the start.
    #
    # omniauth_openid_connect 0.8.0, lib/omniauth/strategies/openid_connect.rb: its `other_phase` answers a path that begins
    # with the request path followed by `logout_path` (a sign-out at the provider) and calls the app for every other. So
    # every path that begins with such a strategy's request path goes to Rails too.
    #
    # omniauth 2.2.0, 2.3.1 and 2.4.1 (strategy.rb, strategy/paths.rb, builder.rb): the same, with these differences. The
    # builder keeps the stack it builds. `call` hands a request that is on neither path straight to the app; `call!` does
    # so after `phase_call`, which answers on the two paths only (and in `other_phase`, as before). The path is compared
    # with its runs of "/" made one (`squeeze`), and the path a provider sends the visitor back to also counts with an
    # ending like ".json" (`on_callback_path?`). What changed from 2.2.0 to 2.4.1 is inside the two phases. The rule here
    # is the wider one for every version: more goes to Rails than an older OmniAuth would take, never less.
    def hand_omniauth(e)
      read!(e.klass)
      read!(OmniAuth::Strategy, :call!)
      read!(OmniAuth::Strategy::Paths, :on_callback_path?) if defined?(OmniAuth::Strategy::Paths)
      shape = facts.answer(["omniauth", e.at, "shape"])
      blocked("OmniAuth in test mode", e.name) if shape["test"]
      odd = shape["strategies"].find { |s| s[1] == "its own" || s[2] }
      blocked("the OmniAuth strategy #{odd[0]}: #{odd[1] == "its own" ? "it has an other_phase that has not been read" : "one of its paths is code that is more than a list of paths"}", e.name) if odd
      read!(OmniAuth::Strategies::OpenIDConnect, :other_phase) if shape["strategies"].any? { _1[1] == "openid_connect" }
      facts.same(["omniauth", e.at, "shape"], "the providers of OmniAuth")
      paths, under = facts.value(["omniauth", e.at, "paths"], "the paths of OmniAuth"), facts.value(["omniauth", e.at, "under"], "the paths of OmniAuth")
      ["if cx.mw.on_path(mut cx.rt, cx.facts.list(#{paths}), cx.facts.list(#{under}), #{env_at("PATH_INFO")})? { fail cx.rt.elsewhere(\"a path of OmniAuth's own\") }"]
    end
  end

  class Compiler
    prepend Around
    RAISED.merge!(Argument: "ArgumentError", BadAddress: "IPAddr::InvalidAddressError", BadMime: "Mime::Type::InvalidMimeType")
  end

  module Facts::Asks
    module_function

    # Whether the app's JSON escapes <, > and & ("html") and the two line separators ("seps"): Rails 8.1 stopped
    # escaping the separators.
    def json_escapes(_app, which)
      e = ActiveSupport::JSON::Encoding
      which == "html" ? !!e.escape_html_entities_in_json : (e.respond_to?(:escape_js_separators_in_json) ? !!e.escape_js_separators_in_json : true)
    end
    def hosts(app) = app.config.hosts.grep(String).map(&:downcase)
    def hosts_more(app) = app.config.hosts.any? { !_1.is_a?(String) }
    def hosts_set(app) = app.config.hosts.any?

    def csp(app, what)
      c = app.config
      policy = c.content_security_policy
      marks = policy ? policy.directives.values.grep(Array).flatten.grep(Proc) : []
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
          # A source that is code is a mark (1 and its number) that the compiled program fills in for each answer.
          list = sources.map { |s| s.is_a?(Proc) ? "\u0001#{(48 + marks.index { |m| m.equal?(s) }).chr}" : s.to_s }
          bad = list.find { _1.include?(";") || _1 != _1.gsub(/[[:space:]]/, "") } and raise "Invalid Content Security Policy #{d}"
          # With sources that are code, each source begins at a mark (3) and the list ends at one (4): the program puts the spaces between those there are.
          next "#{d} #{list.map { "\u0003#{_1}" }.join}\u0004#{" 'nonce-\u0002'" if with.include?(d)}" if marks.any?
          "#{d} #{list.join(" ")}#{" 'nonce-\u0002'" if with.include?(d)}"
        end.join("; ")
      end
    end

    def quiet(_app, what) = what == "sentry" ? !(defined?(Sentry) && Sentry.initialized?) : nil
    # How Sentry stands: off, following every request, or told of errors only; and then whether it leaves out the
    # errors a compiled page answers itself (a record that is not there, a bad request, a format nobody has).
    QUIET_ERRORS = %w[ActiveRecord::RecordNotFound ActionController::RoutingError ActionController::ParameterMissing ActionController::BadRequest ActionController::InvalidAuthenticityToken ActionController::UnknownFormat]
    def reports(_app, what)
      raise "reports of #{what}" unless what == "sentry"
      return "off" unless defined?(Sentry) && Sentry.initialized?
      c = Sentry.configuration
      # A rate of nothing follows no request: what is begun for it is never sent.
      follows = c.traces_sample_rate.to_f.positive? || !c.traces_sampler.nil?
      follows ||= c.respond_to?(:profiles_sample_rate) && c.profiles_sample_rate.to_f.positive?
      return "follows" if follows
      QUIET_ERRORS.all? { c.excluded_exceptions.include?(_1) } ? "errors" : "all"
    end
    # The strategies of an OmniAuth::Builder at this place of the stack, as it makes them for a request.
    # request_path: ->(env) { %w[/auth/a /auth/b].include?(env["PATH_INFO"]) }: a request path given as code that only
    # asks whether the path is one of a list written out. The list, or nil for any other code. (The paths go to Rails
    # by the wider rule of all OmniAuth paths: without regard to case or a last "/", so never fewer than the code takes.)
    def listed_paths(code)
      return nil unless code.is_a?(Proc) && code.lambda? && code.arity == 1
      file, line = code.source_location
      found = []
      look = ->(x) { found << x if x.is_a?(Prism::LambdaNode) && x.location.start_line == line; x.compact_child_nodes.each(&look) }
      look.(Prism.parse_file(file).value)
      return nil unless found.size == 1
      l = found[0]
      name = l.parameters.is_a?(Prism::BlockParametersNode) && (ps = l.parameters.parameters) && ps.requireds.size == 1 && ps.optionals.empty? && ps.rest.nil? && ps.keywords.empty? && ps.requireds[0].is_a?(Prism::RequiredParameterNode) ? ps.requireds[0].name : nil
      body = l.body.is_a?(Prism::StatementsNode) && l.body.body.size == 1 ? l.body.body[0] : nil
      return nil unless name && body.is_a?(Prism::CallNode) && body.name == :include? && body.block.nil? && !body.safe_navigation? && body.arguments&.arguments&.size == 1
      list, asked = body.receiver, body.arguments.arguments[0]
      return nil unless list.is_a?(Prism::ArrayNode) && list.elements.any? && list.elements.all? { _1.is_a?(Prism::StringNode) }
      return nil unless asked.is_a?(Prism::CallNode) && asked.name == :[] && asked.receiver.is_a?(Prism::LocalVariableReadNode) && asked.receiver.name == name && asked.arguments&.arguments&.size == 1 &&
                        asked.arguments.arguments[0].is_a?(Prism::StringNode) && asked.arguments.arguments[0].unescaped == "PATH_INFO"
      list.elements.map(&:unescaped)
    rescue StandardError
      nil
    end
    def omniauth(app, at, what)
      b = Stack.of(app)[at]&.instance
      raise "no OmniAuth::Builder at #{at}" unless b.is_a?(OmniAuth::Builder)
      list = []
      x = b.to_app
      while x.is_a?(OmniAuth::Strategy)
        list << x
        x = x.instance_variable_get(:@app)
      end
      # Whose `other_phase` a strategy has, if any: OmniAuth itself has none.
      phase = ->(s) { s.respond_to?(:other_phase) ? (s.method(:other_phase).owner.name == "OmniAuth::Strategies::OpenIDConnect" ? "openid_connect" : "its own") : nil }
      case what
      when "shape" then { "test" => !!OmniAuth.config.test_mode, "strategies" => list.map { |s| [s.class.name, phase.(s), (s.options[:request_path].respond_to?(:call) && listed_paths(s.options[:request_path]).nil?) || s.options[:callback_path].respond_to?(:call)] } }
      when "paths" then list.flat_map { |s| [s.request_path, s.callback_path, *(listed_paths(s.options[:request_path]) if s.options[:request_path].respond_to?(:call))] }.compact.map(&:downcase).uniq
      when "under" then list.select { phase.(_1) == "openid_connect" }.map { _1.request_path.downcase }.uniq
      end
    end
    def mimes(_app) = Mime::LOOKUP.map { |k, t| "#{k}\t#{t}\t#{t.symbol}" }
    def importmap(_app, controller) = Rails.application.importmap.to_json(resolver: Object.const_get(controller).helpers)

    def permissions(app, what)
      policy = app.config.permissions_policy
      case what
      when "shape" then { "policy" => !policy.nil?, "procs" => policy ? policy.directives.values.flatten.grep(Proc).map { |p| p.source_location.then { |f, l| "#{app.rel(f)}:#{l}" } } : [] }
      when "template" then policy && !policy.directives.empty? ? policy.build(nil) : ""
      end
    end
  end
end

require_relative "blocks"
require_relative "objects"
require_relative "hashes"
require_relative "ruby"
require_relative "pages"
require_relative "uri"
require_relative "sets"
