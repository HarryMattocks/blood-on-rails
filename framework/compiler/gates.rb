module Bor
  # What gates and stores among an app's middleware need beyond the plain ones: a note in the request that no compiled
  # code writes, a note that is true or false, a value the middleware works out once and keeps, and a text cut by a pattern.
  module Gates
    NIL = V.new(".None", :nil).freeze

    # A key of the app's own (env["shop.page"]) holds what the app's own code puts there: a middleware of it, or a
    # controller. A client cannot set one. Compiled pages never write the request's env (a page that does is not
    # compiled), so a key no compiled middleware writes holds nothing in a compiled request. If a middleware compiled
    # later in this pass does write it, the next pass reads it as that middleware left it.
    def own_key?(k)
      k.is_a?(String) && !Around::FIXED.include?(k) && !%w[PATH_INFO QUERY_STRING REQUEST_METHOD SCRIPT_NAME CONTENT_TYPE CONTENT_LENGTH RAW_POST_DATA].include?(k) &&
        !k.start_with?("rack.", "action_", "puma.", "HTTP_", "SERVER_", "REMOTE_", "REQUEST_", "CONTENT_", "GATEWAY_", "ORIGINAL_", "omniauth.", "sentry.", "warden")
    end
    # Such a key is kept in one place for the request, whoever writes it: a middleware here, or a page with
    # request.env[key] = value (asked.rb). Each reads what the other left; before anyone wrote, it is nothing.
    def env_call(me, n, args, used)
      k = args[0] && %i[[] fetch key? has_key? include? []= delete].include?(n.name) ? expr(args[0]).lit : nil
      # A key named by a constant that is a plain text where it is written (HEADER = "HTTP_X_KEY") is that text
      # wherever the app is served, though other constants of the file may be worked out from where it runs.
      if k.nil? && args[0] && (c = plain_const(args[0]))
        return env_call(me, n, [Prism.parse(c.dump).value.statements.body[0], *args[1..]], used)
      end
      # What the page was read from before the middleware ran (the cookies, the host) cannot be changed under it:
      # a request for which a middleware does that is handed to Rails at that point, whole.
      if k.is_a?(String) && %i[[]= delete].include?(n.name) && (Around::FIXED.include?(k) || k.start_with?("rack.", "action_dispatch.", "action_controller.", "puma.")) && !(@now && @now.went)
        args[1..].each { settle(expr(_1)) }
        emit "if true { fail cx.rt.elsewhere(#{q("#{@now.entry.name} changes env[#{k.inspect}], which the page was read from before")}) }"
        return V.new("0", :never)
      end
      # After the page, putting If-None-Match back changes nothing in an answer that is already judged.
      if k == "HTTP_IF_NONE_MATCH" && n.name == :[]= && args.size == 2 && @now && @now.went
        v = settle(expr(args[1]))
        nope("env[#{k.inspect}] = #{show(v.type)}", n) unless %i[str nil].include?(bare(v.type))
        emit "cx.mw.env_set(#{env_at(k)}, #{coerce(v, [:opt, :str]).code})"
        return v
      end
      return super unless own_key?(k) && !n.block
      case n.name
      when :[] then args.size == 1 ? env_get(k, n) : super
      when :fetch then args.size == 1 ? need(env_get(k, n), :fetch) : super
      when :key?, :has_key?, :include?
        v = env_get(k, n)
        v.type == :nil ? V.new("false", :bool, false) : V.new("#{held(settle(v)).code}.is_some()", :bool)
      when :[]=
        return super unless args.size == 2
        env_put(k, settle(expr(args[1])), n)
      when :delete
        was = env_get(k, n)
        return was if was.type == :nil
        was = held(hold(was.code, was.type))
        emit "#{env_field(k)} = .None"
        was
      else super
      end
    end

    # request.env.delete(key) in a page: what was there, and nothing after. A header of the request cannot be taken
    # out from under the page that was read from it.
    def req_env_call(me, n, args, used)
      # The one header a page may take out of its request and put back: If-None-Match, which only says whether the
      # answer may be "not modified". The page, the freshness of the answer and the middleware around see the same.
      if %i[delete []= store].include?(n.name) && !n.block && args[0] && expr(args[0]).lit == "HTTP_IF_NONE_MATCH"
        (@headers ||= {})["if-none-match"] = true
        if n.name == :delete && args.size == 1
          was = held(hold("cx.rt.inm_take()", [:opt, :str]))
          emit "cx.mw.env_named(\"HTTP_IF_NONE_MATCH\", .None)"
          return was
        elsif args.size == 2
          v = settle(expr(args[1]))
          nope("request.env[\"HTTP_IF_NONE_MATCH\"] = #{show(v.type)}", n) unless %i[str nil].include?(bare(v.type))
          o = held(coerce(v, [:opt, :str]))
          emit "cx.rt.inm_put(#{o.code})"
          emit "cx.mw.env_named(\"HTTP_IF_NONE_MATCH\", #{o.code})"
          return v
        end
      end
      return super unless n.name == :delete && args.size == 1 && !n.block
      k = mark_key(args[0], n)
      nope("request.env.delete(#{k.inspect}): the page was read from it", n) unless own_key?(k)
      was = env_get(k, n)
      return was if was.type == :nil
      was = held(hold(was.code, was.type))
      emit "#{env_field(k)} = .None"
      was
    end

    def plain_const(node)
      return nil unless node.is_a?(Prism::ConstantReadNode) || node.is_a?(Prism::ConstantPathNode)
      path = node.slice.delete_prefix("::").split("::")
      short = path.pop
      base = @fn.mod.is_a?(Module) && @fn.mod.name ? @fn.mod : Object
      holder = if path.empty?
        names = base.name.to_s.split("::")
        [*names.size.downto(1).map { Object.const_get(names.first(_1).join("::")) }, Object].find { _1.const_defined?(short, false) }
      else
        (base.const_get(path.join("::")) rescue nil)
      end
      return nil unless holder.is_a?(Module) && holder.const_defined?(short, false)
      v = holder.const_get(short)
      file, line = holder.const_source_location(short)
      return nil unless v.is_a?(String) && file && Bor.there?(file)
      written = Bor.lines_of(file)[line - 1].to_s[/\A\s*#{Regexp.escape(short)}\s*=\s*(["'])([^"'#\\]*)\1(?:\.freeze)?\s*(?:#.*)?\z/, 2]
      written == v ? v : nil
    end

    # `@target ||= Main.url`: nothing when the app starts, worked out by the first request that needs it and kept by
    # the object from then on. The program keeps it the same way, for itself. One that is already there when the app
    # starts is what it is (a fact, like any other value of the middleware).
    def on_instance_variable_or_write_node(n)
      return super unless @fn.kind == :middleware && n.name != :@app
      e = @now.entry
      nope("#{n.name} of #{e.name}: the object Rails made of it was not found", n) unless e.instance
      now = e.instance.instance_variable_get(n.name)
      return on_instance_variable_read_node(n) if now
      facts.same(["ivar", e.at, e.name, n.name.to_s], "#{n.name} of #{e.name}")
      depth = @fn.depth
      code, v = lines { @fn.depth += 1; r = settle(expr(n.value)); @fn.depth -= 1; r }
      @fn.depth = depth
      t = v.type
      nope("#{n.name} of #{e.name} kept as #{show(t)}", n) unless %i[str int bool].include?(t)
      f = "k_mw#{e.at}_#{n.name.to_s.delete("@")}"
      (@kept_state ||= {})[f] = t
      out, x = tmp, tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}"
      emit "let #{x} = cx.#{f}.clone()"
      emit "if #{x} is .Some(k#{x}) {"
      back, got = lines { @fn.depth += 1; r = from_keep("k#{x}", t); @fn.depth -= 1; r }
      @fn.lines.concat(back)
      emit "#{out} = #{got.code}"
      emit "} else {"
      @fn.lines.concat(code)
      emit "#{out} = #{v.code}"
      emit "cx.#{f} = .Some(#{to_keep(V.new(out, t))})"
      emit "}"
      V.new(out, t)
    end

    # `call` with an `ensure` and no `rescue`: its statements, and what the ensure says on every way out that is an
    # answer. A request that is handed to Rails leaves here without it: Rails runs the whole of `call` itself, and
    # nothing the ensure does may happen twice.
    def ensured?(n) = n.is_a?(Prism::BeginNode) && n.ensure_clause && n.rescue_clause.nil? && n.else_clause.nil?
    def mw_ensure
      list = (@mw_ensures || []).last or return
      was = @mw_ensures
      @mw_ensures = []
      list.each do |s|
        mark, depth, vars, went = @fn.lines.size, @fn.depth, @fn.vars.dup, @now.went
        begin
          mw_stmts([s], false)
        rescue Blocked, Refused
          raise
        rescue Unsupported => e
          # What the ensure does under a condition and cannot be done here (a lock let go that a page took): a
          # request for which the condition holds is handed to Rails whole; for every other the ensure is done.
          raise if e.is_a?(StaticReturn) || !((s.is_a?(Prism::IfNode) && s.subsequent.nil?) || (s.is_a?(Prism::UnlessNode) && s.else_clause.nil?))
          @fn.lines.slice!(mark..)
          @fn.depth, @fn.vars, @now.went = depth, vars, went
          c = truth(expr(s.predicate))
          c = "!(#{c})" if s.is_a?(Prism::UnlessNode)
          why = "#{e.message.gsub(/\s+/, " ")[0, 120]} (#{e.at || @fn.file})"
          (@left ||= {})[why] = true
          emit "if #{c} { fail cx.rt.elsewhere(#{q(why)}) }"
        end
      end
    ensure
      @mw_ensures = was if was
    end
    def mw_stmt(n)
      return super unless n.is_a?(Prism::ReturnNode) && (@mw_ensures || []).any? && in_call?
      r = mw_answer(n.arguments&.arguments&.first || nope("`call` gives back nothing here", n))
      return r if r.type == :never
      mw_ensure
      emit "if true { return .None }"
      V.new("0", :never)
    end

    # `plain(*@app.call(env))` at the end of `call`, where `plain(status, headers, body)` is a method of the middleware
    # that changes the headers and gives the three back as they came: the app is called, and its lines run on the answer.
    def mw_answer(n)
      if ensured?(n)
        (@mw_ensures ||= []) << list_of_stmts(n.ensure_clause.statements)
        begin
          r = mw_stmts(list_of_stmts(n.statements), true)
        ensure
          last = @mw_ensures.pop
        end
        return r if r.type == :never
        @mw_ensures << last
        begin
          mw_ensure
        ensure
          @mw_ensures.pop
        end
        return r
      end
      x = n
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body&.body&.size == 1
      as = x.is_a?(Prism::CallNode) && x.receiver.nil? && !x.block ? x.arguments&.arguments : nil
      return super unless as && as.size == 1 && as[0].is_a?(Prism::SplatNode) && as[0].expression && app_call?(as[0].expression)
      d = @app.find_def(@now.entry.klass, x.name)
      ps = d && d != :none ? d.node.parameters : nil
      names = ps && ps.requireds.size == 3 && ps.requireds.all?(Prism::RequiredParameterNode) && ps.optionals.empty? && ps.rest.nil? && ps.keywords.empty? && ps.keyword_rest.nil? && ps.block.nil? && ps.posts.empty? ? ps.requireds.map(&:name) : nil
      stmts = names && d.node.body.is_a?(Prism::StatementsNode) ? d.node.body.body : nil
      last = stmts&.last
      whole = last.is_a?(Prism::ArrayNode) && last.elements.size == 3 && last.elements.each_with_index.all? { |e, i| e.is_a?(Prism::LocalVariableReadNode) && e.name == names[i] }
      odd = ->(y) { y.is_a?(Prism::ReturnNode) || (y.class.name.include?("LocalVariable") && !y.is_a?(Prism::LocalVariableReadNode) && names.include?(y.name)) || y.compact_child_nodes.any?(&odd) }
      return super unless whole && stmts[0..-2].none?(&odd)
      was = names.to_h { [_1, [@now.parts[_1], @fn.vars[_1]]] }
      went, depth, vars = @now.went, @fn.depth, @fn.vars.dup
      back = -> { was.each { |nm, (p, v)| p ? @now.parts[nm] = p : @now.parts.delete(nm); v ? @fn.vars[nm] = v : @fn.vars.delete(nm) } }
      code, r = begin
        lines do
          go
          names.zip(%i[status headers body]).each { |nm, what| @now.parts[nm] = what; @fn.vars[nm] = part(what) }
          mw_stmts(stmts[0..-2], false)
        end
      rescue Blocked, Refused
        raise
      rescue Unsupported
        # What it does to the answer cannot be done here (a cookie taken off): then this answer is Rails' to give.
        back.call
        @now.went, @fn.depth, @fn.vars = went, depth, vars
        return super
      end
      back.call
      @fn.lines.concat(code)
      r.type == :never ? r : NIL
    end

    # keys.product(known).any? { secure_compare(*_1) }: every one with every other, without making the pairs.
    def show(t) = t == :pair_list ? "every pair of two lists" : super
    def typed_call(me, n, args, used)
      return super unless me.type == :pair_list
      b = n.block
      c = b.is_a?(Prism::BlockNode) && b.body.is_a?(Prism::StatementsNode) && b.body.body.size == 1 ? b.body.body[0] : nil
      name = b.is_a?(Prism::BlockNode) ? (b.parameters.is_a?(Prism::NumberedParametersNode) ? :_1 : b.parameters.is_a?(Prism::ItParametersNode) ? :it : b.parameters&.parameters&.requireds&.first&.then { _1.respond_to?(:name) ? _1.name : nil }) : nil
      star = c.is_a?(Prism::CallNode) && c.receiver && !c.block && c.arguments&.arguments&.size == 1 ? c.arguments.arguments[0] : nil
      whole = star.is_a?(Prism::SplatNode) && (star.expression.is_a?(Prism::LocalVariableReadNode) || star.expression.is_a?(Prism::ItLocalVariableReadNode)) && (star.expression.is_a?(Prism::ItLocalVariableReadNode) ? name == :it : star.expression.name == name)
      nope("`#{n.name}` on #{show(me.type)}", n) unless n.name == :any? && args.empty? && whole
      one, other = me.parts
      r = tmp
      emit "let #{r} = false"
      walk(held(one)) do |x, _|
        walk(held(other)) do |y, _|
          pair = [given(x, c), given(y, c)]
          v = typed_call(expr(c.receiver), Hashes::Rewritten.new(c, pair, nil), pair, true) or nope("`#{c.name}` of a pair", c)
          emit "if #{truth(v)} { #{r} = true }"
        end
      end
      V.new(r, :bool)
    end

    # After a guard that lets most requests through (`return answer unless page`), what `call` goes on to do may be
    # more than can be compiled: a request that comes that far is handed to Rails, which does it all itself.
    # In place of middleware.rb's, which it does all of besides.
    def mw_stmts(list, tail)
      r = NIL
      guard = ->(x) { (x.is_a?(Prism::IfNode) || x.is_a?(Prism::UnlessNode)) && (has = ->(y) { y.is_a?(Prism::ReturnNode) || y.compact_child_nodes.any?(&has) }).call(x) }
      list.each_with_index do |s, i|
        return mw_own(s) if tail && own_for_sure?(list[i..])
        mark, depth, vars, went = @fn.lines.size, @fn.depth, @fn.vars.dup, @now.went
        begin
          r = tail && i == list.size - 1 ? mw_answer(s) : mw_stmt(s)
        rescue Blocked, Refused
          raise
        rescue Unsupported => e
          raise if e.is_a?(StaticReturn) || !in_call? || list[0...i].none?(&guard)
          @fn.lines.slice!(mark..)
          @fn.depth, @fn.vars, @now.went = depth, vars, went
          why = "#{e.message.gsub(/\s+/, " ")[0, 120]} (#{e.at || @fn.file})"
          (@left ||= {})[why] = true
          note(:left, why)
          emit "if true { fail cx.rt.elsewhere(#{q(why)}) }"
          return V.new("0", :never)
        end
        return r if r.type == :never
      end
      nope("`call` ends without an answer", list.last) if tail && list.empty?
      r
    end

    # Lists in a middleware, beyond going through them: those made of the request's texts, sifted and changed.
    SIFTED = %i[filter_map map select filter reject partition compact uniq to_h]
    def arr_call(me, n, args, used)
      if n.name == :product && args.size == 1 && !n.block && @fn.kind == :middleware
        other = settle(expr(args[0]))
        nope("product of #{show(me.type)} and #{show(other.type)}", n) unless arr?(other.type) && bare(me.type[1]) == :str && bare(other.type[1]) == :str
        return V.new(nil, :pair_list, nil, [held(settle(me)), held(other)])
      end
      if @fn.kind == :middleware && SIFTED.include?(n.name) && bare(me.type[1]) == :str && (r = list_call(me, n, args, used)) then return r end
      super
    end

    # sub and gsub in a middleware: what it reads of the request is bytes to Ruby and text here, which is the same
    # thing while every letter is ASCII. Any other text is Rails' to cut.
    def more_text(me, n, args, used)
      # split by a pattern: the same way, as a page splits, once the text is known to be plain.
      if @fn.kind == :middleware && n.name == :split && args.size == 1 && !n.block && expr(args[0]).type == :regex
        me = held(settle(me))
        emit "cx.rt.plain(#{me.code})?"
        was, @fn.kind = @fn.kind, :module
        begin
          return super(me, n, args, used) || nope("split by this pattern, in a middleware", n)
        ensure
          @fn.kind = was
        end
      end
      # The first or last letters of a text that is plain: the same as its first or last bytes.
      if @fn.kind == :middleware && %i[first last].include?(n.name) && args.size <= 1 && !n.block
        me = held(settle(me))
        emit "cx.rt.plain(#{me.code})?"
        was, @fn.kind = @fn.kind, :module
        begin
          return super(me, n, args, used) || nope("`#{n.name}` of a text, in a middleware", n)
        ensure
          @fn.kind = was
        end
      end
      return super unless @fn.kind == :middleware && %i[sub gsub].include?(n.name) && args.size == 2 && !n.block
      me = held(settle(me))
      emit "cx.rt.plain(#{me.code})?"
      replaced(me, n, args)
    end
  end
  class Compiler
    prepend Gates
  end

  # A middleware that keeps whole pages (a page store): after the app it gathers the body into one text, looks at it,
  # keeps it, and gives the answer back with that text for its body, or says "not modified" itself.
  #
  #   parts = []
  #   body.each { parts << _1 }
  #   body.close if body.respond_to?(:close)
  #   html = parts.join
  #   ...
  #   [ status, headers, [ html ] ]        the answer as it is
  #   [ 304, headers.except("content-length", "content-type"), [] ]
  module Shelves
    NIL = V.new(".None", :nil).freeze
    def shelf = ((@shelves ||= {}.compare_by_identity)[@now] ||= { lists: {}, texts: {} })
    def body_var?(x) = x.is_a?(Prism::LocalVariableReadNode) && @now.parts[x.name] == :body
    def mw_stmt(n)
      return super unless in_call?
      # body.each { parts << _1 }
      if n.is_a?(Prism::CallNode) && n.name == :each && body_var?(n.receiver) && n.arguments.nil? && n.block.is_a?(Prism::BlockNode) && (to = gathers(n.block))
        shelf[:lists][to] = true
        return NIL
      end
      # body.close if body.respond_to?(:close): there is nothing to close here.
      if n.is_a?(Prism::IfNode) && n.subsequent.nil? && (c = n.predicate).is_a?(Prism::CallNode) && c.name == :respond_to? && body_var?(c.receiver) &&
         (b = n.statements&.body) && b.size == 1 && b[0].is_a?(Prism::CallNode) && b[0].name == :close && body_var?(b[0].receiver)
        return NIL
      end
      # html = parts.join
      if n.is_a?(Prism::LocalVariableWriteNode) && (v = n.value).is_a?(Prism::CallNode) && v.name == :join && v.arguments.nil? && !v.block &&
         v.receiver.is_a?(Prism::LocalVariableReadNode) && shelf[:lists][v.receiver.name]
        nope("the body before the app was called", n) unless @now.went
        # A page that was judged "not modified" has no body here; the whole of it is then Rails' to give.
        emit "if cx.mw.fresh { fail cx.rt.elsewhere(\"the whole body of an answer that was not sent whole\") }"
        @fn.vars[n.name] = hold("cx.mw.body_text(mut cx.rt)", :str)
        shelf[:texts][n.name] = true
        return NIL
      end
      super
    end
    # The name a block puts each piece of the body onto: { parts << _1 }, { |piece| parts << piece }.
    def gathers(blk)
      b = blk.body.is_a?(Prism::StatementsNode) && blk.body.body.size == 1 ? blk.body.body[0] : nil
      return unless b.is_a?(Prism::CallNode) && b.name == :<< && b.receiver.is_a?(Prism::LocalVariableReadNode) && b.arguments&.arguments&.size == 1
      v = @fn.vars[b.receiver.name]
      v && (v.type == [:arr, :nil] || (v.parts && v.parts[0] == :list && v.parts[1].empty?) || v.lit == []) ? b.receiver.name : nil
    end
    # Such an answer at the end of `call` is not "an answer of its own that Rails must give".
    def own_for_sure?(list)
      x = list.last
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body&.body&.size == 1
      return false if @now && x.is_a?(Prism::ArrayNode) && x.elements.size == 3 && (bd = x.elements[2]).is_a?(Prism::ArrayNode) &&
                      (bd.elements.empty? ? x.elements[0].is_a?(Prism::IntegerNode) && x.elements[0].value == 304 : bd.elements.size == 1 && bd.elements[0].is_a?(Prism::LocalVariableReadNode) && shelf[:texts][bd.elements[0].name])
      super
    end
    def mw_answer(n)
      x = n
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body&.body&.size == 1
      return super unless in_call? && @now.went && x.is_a?(Prism::ArrayNode) && x.elements.size == 3
      st, hs, bd = x.elements
      whole = bd.is_a?(Prism::ArrayNode) && bd.elements.size == 1 && bd.elements[0].is_a?(Prism::LocalVariableReadNode) && shelf[:texts][bd.elements[0].name]
      heads = hs.is_a?(Prism::LocalVariableReadNode) && @now.parts[hs.name] == :headers
      # [ status, headers, [ html ] ]: the answer as the app gave it.
      return NIL if whole && heads && st.is_a?(Prism::LocalVariableReadNode) && @now.parts[st.name] == :status
      # [ 304, headers.except("content-length", "content-type"), [] ]: "not modified", said here.
      if st.is_a?(Prism::IntegerNode) && st.value == 304 && bd.is_a?(Prism::ArrayNode) && bd.elements.empty?
        drop = heads ? [] : hs.is_a?(Prism::CallNode) && hs.name == :except && !hs.block && hs.receiver.is_a?(Prism::LocalVariableReadNode) && @now.parts[hs.receiver.name] == :headers &&
                             (hs.arguments&.arguments || []).all?(Prism::StringNode) ? hs.arguments.arguments.map { _1.unescaped.downcase } : nil
        if drop
          (drop - ["content-length"]).each { emit "cx.mw.del(#{q(_1)})" }
          emit "cx.mw.status = 304"
          return NIL
        end
      end
      super
    end
  end
  class Compiler
    prepend Shelves
  end
end
