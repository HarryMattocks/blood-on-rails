module Bor
  # Text and patterns: `=~`, `match`, `$1`, `text[/pattern/]`, sub and gsub, and the smaller ways with text. Also what
  # code reads of the place it runs in: ENV and Rails.env, asked for at the start like every other fact.
  module Text
    NIL = V.new(".None", :nil).freeze
    TEXT = %i[str safe sym]

    # ---------- patterns ----------

    # A pattern with texts put into it: each must be made plain by Regexp.escape, or be known already.
    def on_interpolated_regular_expression_node(n)
      src = +""
      slots = []
      n.parts.each do |p|
        next src << p.unescaped if p.is_a?(Prism::StringNode)
        x = p.statements&.body&.first
        nope("a pattern made of nothing", n) unless x && p.statements.body.size == 1
        if x.is_a?(Prism::CallNode) && %i[escape quote].include?(x.name) && x.receiver&.slice&.delete_prefix("::") == "Regexp" && x.arguments&.arguments&.size == 1
          v = need(settle(expr(x.arguments.arguments[0])), :escape)
          if v.lit.is_a?(String) then src << Regexp.escape(v.lit)
          else
            nope("more than 10 texts put into a pattern", n) if slots.size >= 10
            nope("Regexp.escape of #{show(v.type)}", n) unless TEXT.include?(v.type)
            src << "\u0001#{slots.size}"
            slots << held(v)
          end
        else
          v = expr(x)
          if v.type == :regex && v.lit.is_a?(Regexp) then src << v.lit.to_s
          elsif v.lit.is_a?(String) || v.lit.is_a?(Symbol) || v.lit.is_a?(Integer) then src << v.lit.to_s
          else nope("a pattern with `#{x.slice[0, 40]}` put into it: only Regexp.escape(...) of a text, or something the source spells out", n) end
        end
      end
      o = (n.ignore_case? ? Regexp::IGNORECASE : 0) | (n.multi_line? ? Regexp::MULTILINE : 0) | (n.extended? ? Regexp::EXTENDED : 0)
      V.new(nil, :regex, Regexp.new(src, o), slots.empty? ? nil : slots)
    end
    def on_match_last_line_node(n) = nope("a pattern on its own as a test", n)

    def rx(re_v, n)
      re = re_v.lit
      nope("a pattern that is worked out", n) unless re.is_a?(Regexp)
      (@rx ||= {})[re] ||= Rx.groups(re)
    rescue Unsupported => e
      nope(e.message, n)
    end
    # The first place the pattern is found at or after `from`: a match, or nothing. Remembered as the last match.
    def find_match(text, re_v, n, from = nil)
      prog, _count, names = rx(re_v, n)
      text = settle(text)
      return NIL if text.type == :nil
      if opt?(text.type) && TEXT.include?(text.type[1])
        # nil is found by no pattern.
        text = held(text)
        x, m = tmp, tmp
        code, v = lines { find_match(V.new(x, text.type[1]), re_v, n, from) }
        emit "let #{m}: Option<u32> = .None"
        emit "if #{text.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{m} = #{v.code}"
        emit "}"
        return V.new(m, v.type)
      end
      nope("a pattern on #{show(text.type)}", n) unless TEXT.include?(text.type)
      arrays(:int)
      @uses_rx = true
      text = held(text)
      c, m = tmp, tmp
      emit "let #{m}: Option<u32> = .None"
      emit "{"
      emit "let #{c} = cx.rt.rx_caps(#{text(prog)}, #{text.code}, #{from || "0"}, [#{(re_v.parts || []).map(&:code).join(", ")}])?"
      emit "if #{c}.len() > 0 { cx.a_i64.push(#{c})\n#{m} = .Some((cx.a_i64.len() - 1).to_u32()) }"
      emit "}"
      t = [:opt, names.empty? ? :match : [:match, names.to_a]]
      v = V.new(m, t)
      unless @quiet_match
        set_local(:__match, V.new(m, [:opt, :match]), n)
        # The names of the groups of the pattern last matched in this method, for $~[:name].
        (@last_names ||= {}.compare_by_identity)[@fn] = names
      end
      v
    end
    def match_test(text, re_v, n) = V.new("#{find_match(text, re_v, n).code}.is_some()", :bool)
    def blood(t) = t == :match || (t.is_a?(Array) && t[0] == :match) ? "u32" : super
    def group(m, i) = hold("rx_group(mut cx, #{m.code}, #{i})", [:opt, :str])
    def match_call(me, n, args, _used)
      other = expr(args[0])
      text, re = me.type == :regex ? [other, me] : [me, other]
      if re.type != :regex
        return nil unless n.name == :match && TEXT.include?(re.type) && re.lit.is_a?(String)
        re = V.new(nil, :regex, Regexp.new(Regexp.escape(re.lit)))
      end
      text = settle(text)
      return (n.name == :!~ ? from_ruby(true) : NIL) if text.type == :nil
      if opt?(text.type)
        nope("`#{n.name}` on #{show(text.type)}", n) unless me.type == :regex
        text = held(text)
        got = tmp
        emit "let #{got}: Option<u32> = .None"
        code, m = lines { @fn.depth += 1; r = find_match(V.new("x#{got}", text.type[1]), re, n); @fn.depth -= 1; r }
        emit "if #{text.code} is .Some(x#{got}) {"
        @fn.lines.concat(code)
        emit "#{got} = #{m.code}"
        emit "}"
        m = V.new(got, m.type)
      else m = find_match(text, re, n) end
      case n.name
      when :match then m
      when :!~ then V.new("!#{m.code}.is_some()", :bool)
      else hold("(match #{m.code} { .Some(m) => Option.Some(rx_chars(mut cx, m, 0)), .None => .None })", [:opt, :int])
      end
    end
    def on_match_write_node(n) = nope("a pattern that sets names by itself (`=~` with named groups)", n)
    def on_numbered_reference_read_node(n)
      m = @fn.vars[:__match] or return NIL
      safe_block(settle(m)) { |x| group(x, n.number) }
    end
    def on_back_reference_read_node(n)
      m = @fn.vars[:__match] or return NIL
      case n.name
      when :$~ then m
      when :$& then safe_block(settle(m)) { |x| group(x, 0) }
      else nope(n.name.to_s, n) end
    end
    def on_global_variable_read_node(n) = n.name == :$~ ? (@fn.vars[:__match] || NIL) : nope("the global #{n.name}", n)
    def match_call_on(me, n, args, _used)
      names = me.type.is_a?(Array) ? me.type[1].to_h : (@last_names && @last_names[@fn]) || {}
      whole = "cx.a_i64[#{me.code}.to_u64()]"
      subject = "rt.S { v: #{whole}[#{whole}.len() - 1].to_u64() }"
      case n.name
      when :[]
        k = expr(args[0])
        i = k.lit.is_a?(Integer) ? k.lit : names[k.lit.to_s]
        if i.nil? && k.type == :int && k.lit.nil?
          k = held(k)
          emit "if #{k.code} < 0 { fail cx.rt.elsewhere(\"a group counted from the end\") }"
          return hold("rx_group(mut cx, #{me.code}, #{k.code}.to_u64())", [:opt, :str])
        end
        nope("the group #{args[0].slice} of a match", n) unless i.is_a?(Integer) && i >= 0
        group(me, i)
      when :to_s then need(group(me, 0), :to_s)
      when :pre_match then hold("rt.S.at(#{subject}.from(), #{whole}[0].to_u64())", :str)
      when :post_match then hold("rt.S.at(#{subject}.from() + #{whole}[1].to_u64(), #{subject}.len() - #{whole}[1].to_u64())", :str)
      when :begin, :end
        i = expr(args[0]).lit
        nope("#{n.name}(#{args[0].slice})", n) unless i == 0
        hold("rx_chars(mut cx, #{me.code}, #{n.name == :begin ? 0 : 1})", :int)
      when :captures, :to_a
        list = hold("#{arrays([:opt, :str])}_new([])", [:arr, [:opt, :str]])
        i = tmp
        emit "for #{i} in #{n.name == :captures ? 1 : 0}..(#{whole}.len() - 1) / 2 { let g = rx_group(mut cx, #{me.code}, #{i})\n#{slot(arrays([:opt, :str]), list)}.push(g) }"
        list
      when :names then from_ruby(names.keys)
      end
    end
    def typed_call(me, n, args, used)
      # text =~ pattern where the text may be nil: nil =~ anything is nil (NilClass#=~), and leaves the last match be.
      if n.name == :=~ && args.size == 1 && !n.safe_navigation? && opt?(me.type) && TEXT.include?(me.type[1])
        return safe_block(settle(me)) { |x| typed_call(x, n, args, used) }
      end
      t = bare(me.type)
      if t == :match || (t.is_a?(Array) && t[0] == :match)
        return match_call_on(need(me, n.name), n, args, used) if !%i[nil? present? blank? presence then tap itself].include?(n.name)
      end
      super
    end
    def truth(v) = bare(v.type) == :match || (bare(v.type).is_a?(Array) && bare(v.type)[0] == :match) ? (opt?(v.type) ? "#{v.code}.is_some()" : "true") : super
    def regex_call(me, n, args, used)
      case n.name
      when :match? then (return match_test_quiet(expr(args[0]), me, n) if args.size == 1 && @fn.kind != :middleware)
      when :===
        if args.size == 1
          x = settle(expr(args[0]))
          return TEXT.include?(bare(x.type)) ? match_call(me, Hashes::Rewritten.new(n, args, nil, :=~), [given(x, n)], used).then { |r| V.new("#{r.code}.is_some()", :bool) } : from_ruby(false)
        end
      when :source then return from_ruby(me.lit.source) if me.lit && !me.parts
      when :to_s, :inspect then return from_ruby(me.lit.public_send(n.name)) if me.lit && !me.parts
      when :freeze then return me
      end
      super
    end
    # match? leaves the last match alone.
    def match_test_quiet(text, re_v, n)
      text = settle(text)
      return from_ruby(false) if text.type == :nil
      return safe_block(text) { |x| match_test_quiet(x, re_v, n) }.then { |r| V.new("(#{r.code} ?? false)", :bool) } if opt?(text.type)
      was, @quiet_match = @quiet_match, true
      match_test(text, re_v, n)
    ensure
      @quiet_match = was
    end

    # ---------- text ----------

    def more_text(me, n, args, used)
      name = n.name
      return nil if @fn.kind == :middleware
      arg = ->(i = 0) { settle(expr(args[i])) }
      text = ->(i = 0) { v = need(arg.(i), name); TEXT.include?(v.type) ? v : nope("#{name}(#{show(v.type)})", n) }
      int = ->(i = 0) { v = need(arg.(i), name); v.type == :int ? v : nope("#{name}(#{show(v.type)})", n) }
      case name
      when :match?
        return nil unless args.size == 1
        p = expr(args[0])
        return match_test_quiet(me, p, n) if p.type == :regex
      when :[], :slice
        # text[2..]: from there to the end.
        if args.size == 1 && args[0].is_a?(Prism::RangeNode) && args[0].right.nil? && args[0].left
          from = held(need(settle(expr(args[0].left)), name))
          me = held(settle(me))
          nope("a part of a text from #{show(from.type)}", n) unless from.type == :int
          return hold("cx.rt.chars_at(#{me.code}, #{from.code}, 4611686018427387904)", [:opt, :str])
        end
        a = args[0] && expr(args[0])
        return nil unless a
        if a.type == :regex
          m = find_match(me, a, n)
          i = args[1] ? (expr(args[1]).lit.then { |g| g.is_a?(Integer) ? g : rx(a, n)[2][g.to_s] } or nope("this group", n)) : 0
          return safe_block(m) { |x| group(x, i) }
        end
        me = held(settle(me))
        if a.type == :range
          from = a.parts[0]
          to = a.parts[1]
          nope("a part of a text by a range that is not of whole numbers", n) unless from && to
          f, t = held(from), held(to)
          ln = tmp
          emit "let #{ln} = cx.rt.chars(#{me.code})"
          emit "let f#{ln}: i64 = if #{f.code} < 0 { #{ln} + #{f.code} } else { #{f.code} }"
          emit "let t#{ln}: i64 = if #{t.code} < 0 { #{ln} + #{t.code} } else { #{t.code} }"
          return hold("cx.rt.chars_at(#{me.code}, f#{ln}, std.num.max(t#{ln} - f#{ln} + 1, 0))", [:opt, :str])
        end
        a = need(settle(a), name)
        if a.type == :int
          return hold("cx.rt.chars_at(#{me.code}, #{a.code}, #{int.(1).code})", [:opt, :str]) if args.size == 2
          a = held(a)
          r = held(hold("cx.rt.chars_at(#{me.code}, #{a.code}, 1)", [:opt, :str]))
          return hold("(match #{r.code} { .Some(x) => (if x.len() == 0 { Option<rt.S>.None } else { .Some(x) }), .None => .None })", [:opt, :str])
        end
        return hold("(if cx.rt.include(#{me.code}, #{a.code}) { Option.Some(#{a.code}) } else { .None })", [:opt, :str]) if TEXT.include?(a.type) && args.size == 1
      when :first, :last
        me = held(settle(me))
        k = args[0] ? held(int.()) : from_ruby(1)
        emit "if #{k.code} < 0 { fail cx.rt.raise(.Argument, \"negative limit\") }" unless k.lit
        return need(hold(name == :first ? "cx.rt.chars_at(#{me.code}, 0, #{k.code})" : "cx.rt.chars_at(#{me.code}, std.num.max(cx.rt.chars(#{me.code}) - #{k.code}, 0), #{k.code})", [:opt, :str]), name)
      when :sub, :gsub
        return replaced(me, n, args) if args.size == 2 || (args.size == 1 && n.block)
      when :delete_prefix, :delete_suffix
        me, x = held(settle(me)), held(text.())
        return hold(name == :delete_prefix ? "(if cx.rt.start_with(#{me.code}, #{x.code}) { rt.S.at(#{me.code}.from() + #{x.code}.len(), #{me.code}.len() - #{x.code}.len()) } else { #{me.code} })"
                                           : "(if cx.rt.end_with(#{me.code}, #{x.code}) { rt.S.at(#{me.code}.from(), #{me.code}.len() - #{x.code}.len()) } else { #{me.code} })", :str)
      when :start_with?, :end_with?
        if args.size != 1 || expr(args[0]).type == :regex
          me = held(settle(me))
          tests = args.map do |a|
            v = expr(a)
            if v.type == :regex
              nope("end_with? with a pattern", n) if name == :end_with?
              m = find_match_quiet(me, V.new(nil, :regex, Regexp.new("\\A(?:#{v.lit.source})", v.lit.options), v.parts), n)
              next "#{m.code}.is_some()"
            end
            v = need(settle(v), name)
            "cx.rt.#{name.to_s.chomp("?")}(#{me.code}, #{v.code})"
          end
          return V.new(tests.empty? ? "false" : "(#{tests.join(" || ")})", :bool)
        end
      when :lstrip, :rstrip then return hold("cx.rt.#{name}(#{settle(me).code})", :str) if args.empty?
      when :tr
        a, b = text.(0), text.(1)
        nope("tr with sets that are worked out, or with ranges", n) unless [a, b].all? { _1.lit.is_a?(String) && !_1.lit.empty? && !_1.lit.match?(/\\|\A\^.|.-./m) }
        return hold("cx.rt.tr(#{settle(me).code}, #{a.code}, #{b.code})", :str)
      when :reverse then return hold("cx.rt.reversed(#{settle(me).code})", :str) if args.empty?
      when :dasherize then return hold("cx.rt.tr(#{settle(me).code}, #{text("_")}, #{text("-")})", :str) if args.empty?
      when :squish then return hold("cx.rt.squish(#{settle(me).code})?", :str) if args.empty?
      when :underscore
        nope("underscore with the app's own acronyms", n) unless ActiveSupport::Inflector.inflections.acronyms.empty?
        return hold("cx.rt.underscore(#{settle(me).code})?", :str) if args.empty?
      when :chomp
        me = held(settle(me))
        if args.empty?
          return hold("(if cx.rt.end_with(#{me.code}, #{text("\r\n")}) { rt.S.at(#{me.code}.from(), #{me.code}.len() - 2) } else if cx.rt.end_with(#{me.code}, #{text("\n")}) || cx.rt.end_with(#{me.code}, #{text("\r")}) { rt.S.at(#{me.code}.from(), #{me.code}.len() - 1) } else { #{me.code} })", :str)
        end
        x = text.()
        nope("chomp with a text that is worked out", n) unless x.lit.is_a?(String) && !x.lit.empty? && x.lit != "\n"
        return hold("(if cx.rt.end_with(#{me.code}, #{x.code}) { rt.S.at(#{me.code}.from(), #{me.code}.len() - #{x.lit.bytesize}) } else { #{me.code} })", :str)
      when :index
        return hold("cx.rt.index_of(#{settle(me).code}, #{text.().code})", [:opt, :int]) if args.size == 1 && expr(args[0]).type != :regex
      when :*
        return hold("cx.rt.times(#{settle(me).code}, #{int.().code})?", :str) if args.size == 1
      when :casecmp?
        me = held(settle(me))
        o = held(text.())
        return V.new("cx.rt.same(#{hold("cx.rt.downcase(#{me.code})?", :str).code}, #{hold("cx.rt.downcase(#{o.code})?", :str).code})", :bool)
      when :eql?, :equal? then return equal(me, arg.(), false) if args.size == 1 && name == :eql?
      when :<=>
        o = arg.()
        return TEXT.include?(o.type) ? hold("text_cmp(mut cx, #{settle(me).code}, #{o.code})", :int) : NIL
      when :<, :>, :<=, :>=
        o = need(arg.(), name)
        return V.new("(text_cmp(mut cx, #{settle(me).code}, #{o.code}) #{name} 0)", :bool) if TEXT.include?(o.type)
      when :between?
        me = held(settle(me))
        return V.new("(text_cmp(mut cx, #{me.code}, #{text.(0).code}) >= 0 && text_cmp(mut cx, #{me.code}, #{text.(1).code}) <= 0)", :bool) if args.size == 2
      when :bytesize then return V.new("#{settle(me).code}.len().to_i64()", :int)
      when :chars
        me = held(settle(me))
        list = hold("#{arrays(:str)}_new([])", [:arr, :str])
        i = tmp
        emit "let #{i}: i64 = 0"
        emit "let n#{i} = cx.rt.chars(#{me.code})"
        emit "while #{i} < n#{i} { if cx.rt.chars_at(#{me.code}, #{i}, 1) is .Some(c) { #{slot(arrays(:str), list)}.push(c) }\n#{i} += 1 }"
        return list
      when :scan
        re = expr(args[0])
        return scanned(me, re, n) if re.type == :regex && !n.block
      when :rpartition, :partition
        sep = text.()
        me = held(settle(me))
        sep = held(sep)
        at = tmp
        emit "let #{at} = cx.rt.#{name == :rpartition ? "rfind_at" : "find_at"}(#{me.code}, #{sep.code})"
        a = hold("(if #{at} >= 0 { rt.S.at(#{me.code}.from(), #{at}.to_u64()) } else { #{name == :rpartition ? text("") : me.code} })", :str)
        b = hold("(if #{at} >= 0 { #{sep.code} } else { #{text("")} })", :str)
        c = hold("(if #{at} >= 0 { rt.S.at(#{me.code}.from() + #{at}.to_u64() + #{sep.code}.len(), #{me.code}.len() - #{at}.to_u64() - #{sep.code}.len()) } else { #{name == :rpartition ? me.code : text("")} })", :str)
        return list_of([a, b, c])
      when :unicode_normalize, :unicode_normalized?
        # A text that is already as the form would leave it stays as it is; any other is Rails' to change.
        form = args.empty? ? :nfc : expr(args[0]).lit
        nope("unicode_normalize(#{args[0]&.slice})", n) unless args.size <= 1 && %i[nfc nfd nfkc nfkd].include?(form)
        me = held(settle(me))
        ok = "cx.rt.normal(#{me.code}, #{text(Rx.changed_by(form))})"
        return V.new(ok, :bool) if n.name == :unicode_normalized?
        emit "if !#{ok} { fail cx.rt.elsewhere(\"unicode_normalize of a text it changes\") }"
        return me
      when :parameterize then return hold("cx.rt.parameterize(#{me.code})?", :str) if args.empty?
      when :upcase_first then return hold("cx.rt.upcase_first(#{settle(me).code})?", me.type == :safe ? :str : :str) if args.empty?
      when :split
        return nil unless args.size == 1 || args.size == 2
        by = expr(args[0])
        lim = args[1] ? need(settle(expr(args[1])), :split) : from_ruby(0)
        nope("split with a limit that is #{show(lim.type)}", n) unless lim.type == :int
        if args.size == 2 && by.type != :regex
          nope("split by this, with a limit", n) unless TEXT.include?(by.type) && by.lit != "" && by.lit != " "
          me, by = held(settle(me)), settle(by)
          arrays(:str)
          return hold("Vec_new_rt_s(mut cx.a_rt_s, cx.rt.split_limit(#{me.code}, #{by.code}, #{lim.code})?)", [:arr, :str])
        end
        if by.type == :regex
          prog, count, = rx(by, n)
          me = held(settle(me))
          arrays(:str)
          return hold("Vec_new_rt_s(mut cx.a_rt_s, cx.rt.rx_split(#{text(prog)}, #{me.code}, [#{(by.parts || []).map(&:code).join(", ")}], #{lim.code})?)", [:arr, :str])
        end
        # By nothing, a text falls into its characters.
        return more_text(me, Hashes::Rewritten.new(n, [], nil, :chars), [], used) if by.lit == ""
        if by.lit.nil? && TEXT.include?(by.type)
          me, by = held(settle(me)), held(settle(by))
          out = tmp
          emit "let #{out}: u32 = 0"
          a, x = lines { more_text(me, Hashes::Rewritten.new(n, [], nil, :chars), [], used) }
          b, y = lines { l = hold("#{arrays(:str)}_new([])", [:arr, :str]); emit "split_on(mut cx, #{me.code}, #{by.code}, #{l.code})"; l }
          emit "if #{by.code}.len() == 0 {"
          @fn.lines.concat(a)
          emit "#{out} = #{x.code}"
          emit "} else {"
          @fn.lines.concat(b)
          emit "#{out} = #{y.code}"
          emit "}"
          return V.new(out, [:arr, :str])
        end
        return nil
      when :to_sym then return V.new(settle(me).code, :sym)
      when :<<, :concat, :prepend, :insert, :replace, :clear, :upcase!, :downcase!, :capitalize!, :strip!, :gsub!, :sub!, :squish!, :chomp!, :squeeze!, :tr!, :delete!, :force_encoding, :encode, :unpack, :unpack1
        nope("`#{name}` on a text: text is not changed in place here", n) unless @fn.kind == :middleware
      when :inspect, :dump then nope("`#{name}` of a text that is worked out", n)
      when :html_safe?, :to_param then return name == :to_param ? me : from_ruby(me.type == :safe)
      when :center, :ljust, :rjust
        me = held(settle(me))
        w = held(int.())
        pad = args[1] ? text.(1) : from_ruby(" ")
        nope("#{name} with a filling of more than one character", n) unless pad.lit.is_a?(String) && pad.lit.bytesize == 1
        emit "cx.rt.plain(#{me.code})?"
        fill = hold("cx.rt.times(#{pad.code}, std.num.max(#{w.code} - #{me.code}.len().to_i64(), 0))?", :str)
        return V.new(nil, :str, nil, name == :ljust ? [me, fill] : name == :rjust ? [fill, me] : nope("center", n))
      end
      nil
    end
    def find_match_quiet(text, re, n, from = nil)
      was, @quiet_match = @quiet_match, true
      find_match(text, re, n, from)
    ensure
      @quiet_match = was
    end

    # sub and gsub. The new text may name groups (\1) only when the source spells it out.
    def replaced(me, n, args)
      all = n.name == :gsub
      what = expr(args[0])
      me = held(settle(me))
      blk = n.block ? blk_of(n.block) : nil
      if what.type != :regex
        what = need(settle(what), n.name)
        nope("#{n.name}(#{show(what.type)})", n) unless TEXT.include?(what.type)
        nope("#{n.name} of a text with a block", n) if blk
        with = expr(args[1])
        return nope("#{n.name} with a hash", n) if with.type == :options
        with = need(settle(with), n.name)
        nope("#{n.name} with #{show(with.type)}", n) unless TEXT.include?(with.type)
        if with.lit.is_a?(String) then nope("#{n.name} with \\ in the new text", n) if with.lit.include?("\\")
        else emit "if cx.rt.include(#{with.code}, #{text("\\")}) { fail cx.rt.elsewhere(\"a new text with a backslash in it\") }" end
        return hold("cx.rt.replace(#{me.code}, #{held(what).code}, #{held(with).code}, #{all})", :str)
      end
      pieces = table = nil
      unless blk
        with = expr(args[1])
        if with.type == :options
          # gsub(/[013]/, "0" => "o", ...): what was found is looked up, and what the hash does not name is taken out.
          # Only a hash that is written out, texts to texts: nothing in it is worked out.
          h = with.lit
          nope("#{n.name} with a hash that is not written out as texts", n) unless h.is_a?(Hash) && h.any? && h.keys.all?(String) && h.values.all? { _1.is_a?(V) && _1.lit.is_a?(String) }
          table = h.transform_values(&:lit)
        elsif with.lit.is_a?(String)
          pieces = with.lit.split(/(\\(?:\d|k<\w+>|\\|&|0))/).reject(&:empty?).map do |p|
            next p unless p.start_with?("\\")
            next "\\" if p == "\\\\"
            next 0 if p == "\\&" || p == "\\0"
            next p[1].to_i if p[1].match?(/\d/)
            rx(what, n)[2][p[3..-2]] or nope("the group #{p}", n)
          end
          nope("#{n.name} with #{with.lit.inspect} as the new text", n) if pieces.any? { _1.is_a?(String) && _1.include?("\\") && _1 != "\\" }
        else
          with = held(need(settle(with), n.name))
          nope("#{n.name} with #{show(with.type)}", n) unless TEXT.include?(with.type)
          emit "if cx.rt.include(#{with.code}, #{text("\\")}) { fail cx.rt.elsewhere(\"a new text with a backslash in it\") }"
          pieces = [with]
        end
      end
      at, from, out = tmp, tmp, tmp
      emit "let #{out} = cx.rt.begin()"
      emit "let #{from}: u64 = 0"
      emit "let #{at}: u64 = 0"
      inner, = lines do
        @fn.depth += 1
        m = find_match(me, what, n, at)
        emit "let .Some(m#{at}) = #{m.code} else { break }"
        mm = V.new("m#{at}", :match)
        whole = "cx.a_i64[m#{at}.to_u64()]"
        emit "let s#{at} = #{whole}[0].to_u64()"
        emit "let e#{at} = #{whole}[1].to_u64()"
        new = if table
                found, r = held(need(group(mm, 0), :sub)), tmp
                emit "let #{r}: rt.S = #{text("")}"
                emit table.map { |k, v| "if cx.rt.same(#{found.code}, #{text(k)}) { #{r} = #{text(v)} }" }.join(" else ")
                V.new(r, :str)
              elsif blk then need(settle(call_block(blk, [need(group(mm, 0), :sub)])), n.name)
              else V.new(nil, :str, nil, pieces.map { |p| p.is_a?(Integer) ? group(mm, p) : p }) end
        new = settle(new)
        # What is written is put together elsewhere first, so that it does not land in the middle of the answer.
        never = new.type == :never
        new = never ? V.new("rt.S { v: 0 }", :never) : held(new)
        # A block that never comes to its end has no text to give: only its kind is wanted here.
        emit "\u0009#{new.type == :never ? "rt.S { v: 0 }" : new.code}"
        @fn.depth -= 1
      end
      # The parts between the matches and the new texts are gathered as a list of pieces, and joined at the end.
      parts = hold("#{arrays(:str)}_new([])", [:arr, :str])
      emit "while #{at} <= #{me.code}.len() {"
      inner.each do |l|
        next @fn.lines << l unless l.start_with?("\u0009")
        emit "#{slot(arrays(:str), parts)}.push(rt.S.at(#{me.code}.from() + #{from}, s#{at} - #{from}))"
        emit "#{slot(arrays(:str), parts)}.push(#{l[1..]})"
        emit "#{from} = e#{at}"
        # An empty match moves on by one, so that the search ends.
        emit "#{at} = if e#{at} == s#{at} { e#{at} + 1 } else { e#{at} }"
        emit "if !#{all} { break }"
      end
      emit "}"
      _ = out
      emit "#{slot(arrays(:str), parts)}.push(rt.S.at(#{me.code}.from() + #{from}, #{me.code}.len() - #{from}))"
      i, o = tmp, tmp
      emit "let #{o} = cx.rt.begin()"
      emit "for #{i} in 0..#{slot(arrays(:str), parts)}.len() { let x = #{slot(arrays(:str), parts)}[#{i}]\ncx.rt.add(x) }"
      hold("cx.rt.done(#{o})", :str)
    end
    def scanned(me, re, n)
      _, count, = rx(re, n)
      me = held(settle(me))
      et = count.zero? ? :str : [:arr, [:opt, :str]]
      list = hold("#{arrays(et)}_new([])", [:arr, et])
      at = tmp
      emit "let #{at}: u64 = 0"
      inner, = lines do
        @fn.depth += 1
        m = find_match_quiet(me, re, n, at)
        emit "let .Some(m#{at}) = #{m.code} else { break }"
        mm = V.new("m#{at}", :match)
        whole = "cx.a_i64[m#{at}.to_u64()]"
        if count.zero? then emit "#{slot(arrays(et), list)}.push(#{need(group(mm, 0), :scan).code})"
        else
          row = hold("#{arrays([:opt, :str])}_new([])", et)
          (1..count).each { |g| emit "#{slot(arrays([:opt, :str]), row)}.push(#{group(mm, g).code})" }
          emit "#{slot(arrays(et), list)}.push(#{row.code})"
        end
        emit "#{at} = if #{whole}[1] == #{whole}[0] { #{whole}[1].to_u64() + 1 } else { #{whole}[1].to_u64() }"
        @fn.depth -= 1
      end
      emit "while #{at} <= #{me.code}.len() {"
      @fn.lines.concat(inner)
      emit "}"
      list
    end

    # ---------- the place the app runs in ----------

    def class_call(me, n, args, used)
      k = me.type[1]
      if k.equal?(ENV)
        key = args[0] && expr(args[0]).lit
        nope("ENV with a name that is worked out", n) unless key.is_a?(String)
        now = env(key, n)
        case n.name
        when :[] then return now if args.size == 1
        when :key?, :has_key?, :include?, :member? then return V.new("#{now.code}.is_some()", :bool)
        when :fetch
          if args.size == 2 || n.block
            code, d = lines { @fn.depth += 1; r = n.block ? call_block(blk_of(n.block), [from_ruby(key)]) : expr(args[1]); @fn.depth -= 1; settle(r) }
            t = join(:str, d.type)
            r = tmp
            emit "let #{r}: #{blood(t)} = #{zero(t)}"
            emit "if #{now.code} is .Some(x) { #{r} = #{coerce(V.new("x", :str), t).code} } else {"
            @fn.lines.concat(code)
            emit "#{r} = #{coerce(d, t).code}" unless d.type == :never
            emit "}"
            return V.new(r, t)
          end
          t = tmp
          emit "let .Some(#{t}) = #{now.code} else { fail cx.rt.raise(.Error, #{q("key not found: #{key.inspect}")}) }"
          return V.new(t, :str)
        end
        nope("ENV.#{n.name}", n)
      end
      if k.equal?(Rails) && args.empty?
        case n.name
        when :env then return V.new(fact_text(["rails", "env"], "Rails.env").code, :rails_env)
        when :root then return V.new(nil, :rails_root, [])
        when :logger then return V.new(nil, :logger)
        when :configuration then return V.new(nil, :rails_conf, [])
        end
      end
      if k.equal?(Regexp)
        case n.name
        when :escape, :quote
          v = need(settle(expr(args[0])), n.name)
          return from_ruby(Regexp.escape(v.lit)) if v.lit.is_a?(String)
          return hold("cx.rt.regexp_escape(#{v.code})", :str) if %i[str safe sym].include?(v.type)
        when :new
          v = expr(args[0])
          return V.new(nil, :regex, Regexp.new(v.lit, *args[1..].map { expr(_1).lit })) if v.lit.is_a?(String) && args[1..].all? { !expr(_1).lit.nil? }
          return v if v.type == :regex && args.size == 1
        # Regexp.last_match is `$~`: what the pattern last matched in this method; with a number, that part of it.
        when :last_match
          m = @fn.vars[:__match] || NIL
          return m if args.empty?
          i = args.size == 1 ? expr(args[0]).lit : nil
          return m.equal?(NIL) ? NIL : safe_block(settle(m)) { |x| group(x, i) } if i.is_a?(Integer)
        when :union
          vs = args.size == 1 ? expr(args[0]).lit : args.map { expr(_1).lit }
          return V.new(nil, :regex, Regexp.union(*vs)) if vs.is_a?(Array) && vs.all? { _1.is_a?(String) || _1.is_a?(Regexp) }
        end
        nope("Regexp.#{n.name} of something that is worked out", n)
      end
      super
    end
    def on_constant_read_node(n) = n.name == :ENV ? V.new(nil, [:class, ENV]) : super
    def on_constant_path_node(n) = n.slice == "::ENV" ? V.new(nil, [:class, ENV]) : super
    # A variable of the environment, as it is where the app is served: a text or nothing.
    def env(key, n)
      i = facts.value(["env", key], "ENV[#{key.inspect}]", "O") or nope("ENV[#{key.inspect}]", n)
      V.new("cx.facts.opt(#{i})", [:opt, :str])
    end
    def fact_text(ask, name)
      i = facts.value(ask, name) or nope(name)
      V.new("cx.facts.text(#{i})", :str)
    end
    def rails_env_call(me, n, args, used)
      s = V.new(me.code, :str)
      return V.new("cx.rt.same(#{me.code}, #{text(n.name.to_s.chomp("?"))})", :bool) if n.name.end_with?("?") && args.empty? && n.name != :local?
      return V.new("(cx.rt.same(#{me.code}, #{text("development")}) || cx.rt.same(#{me.code}, #{text("test")}))", :bool) if n.name == :local?
      typed_call(s, n, args, used)
    end
    # What is logged is not part of the answer. The words are still worked out, since working them out may do something.
    def logger_call(_me, n, args, _used)
      return nil unless %i[debug info warn error fatal unknown].include?(n.name)
      args.each { |a| settle(expr(a)) }
      NIL
    end
    # A file of the app, by its place under Rails.root: whether it is there, and what is in it, are asked at the start.
    def rails_root_call(me, n, args, _used)
      case n.name
      when :join, :+, :/
        parts = args.map { v = expr(_1); v.lit.is_a?(String) ? v.lit : nope("a file whose name is worked out", n) }
        nope("a file outside the app", n) if parts.any? { _1.start_with?("/") || _1.split("/").include?("..") }
        V.new(nil, :rails_root, [*me.lit, *parts])
      when :exist?, :file? then me.lit.any? ? fact(["file", "there", me.lit.join("/")], "whether #{me.lit.join("/")} is there", n) : from_ruby(true)
      when :read
        nope("the file #{me.lit.join("/")}, which is large", n) if (File.size(Rails.root.join(*me.lit)) rescue 0) > 65_536
        fact(["file", "text", me.lit.join("/")], "what is in #{me.lit.join("/")}", n)
      when :to_s then nope("Rails.root as a text: it is another place where the app is served", n)
      end
    end
    def rails_app_call(me, n, args, used)
      return V.new(nil, :rails_conf, []) if %i[config configuration].include?(n.name) && args.empty?
      super
    end
    # A setting of the app, asked for at the start: `config.x.anything`, and the plain settings of Rails. A setting
    # that is code (a nonce generator, say) is no value the program can take and is refused; one that is nothing at
    # the build and code where the app is served keeps the compiled routes off.
    SETTINGS = %i[x force_ssl assume_ssl time_zone relative_url_root eager_load consider_all_requests_local assets
                  content_security_policy_nonce_generator content_security_policy_report_only]
    def rails_conf_call(me, n, args, _used)
      path = [*me.lit, n.name]
      nope("Rails.configuration.#{path.join(".")}", n) unless args.empty? && (SETTINGS.include?(path[0]) || path == %i[action_cable] || path == %i[action_cable url] || own_setting?(path)) && path.all? { _1.match?(/\A\w+\z/) }
      now = Facts::Asks.setting(@app, path.join("."))
      return V.new(nil, :rails_conf, path) if now.is_a?(ActiveSupport::OrderedOptions) || path == [:x]
      fact(["setting", path.join(".")], "config.#{path.join(".")}", n)
    end
    # One the app made itself (`config.app_version = ENV["APP_VERSION"] || "0"`): a plain value, not a gem's options.
    def own_setting?(path)
      return false unless path.size == 1 && defined?(Rails::Railtie::Configuration)
      opts = Rails::Railtie::Configuration.class_variable_get(:@@options) rescue {}
      opts.key?(path[0]) && !opts[path[0]].is_a?(ActiveSupport::OrderedOptions) && !opts[path[0]].is_a?(Rails::Railtie::Configuration)
    end
    def ruby_kind(t) = t == :rails_env ? [String] : t == :match || (t.is_a?(Array) && t[0] == :match) ? [MatchData] : super
  end

  class Facts
    module Asks
      def self.env(_app, name) = ENV[name]
      def self.rails(_app, what) = what == "env" ? Rails.env.to_s : nil
      # What a module keeps: an instance variable set at the start, or by its own method when that is called.
      def self.state(_app, mod, ivar, by = nil)
        m = Object.const_get(mod)
        m.send(by) if by
        dump(m.instance_variable_get(ivar), 0)
      end
      def self.dump(x, depth)
        raise "too deep" if depth > 12
        case x
        when String, Integer, Float, true, false, nil then x
        when Symbol then ":#{x}"
        when Array then x.map { dump(_1, depth + 1) }
        when Hash then x.map { |k, v| [dump(k, depth + 1), dump(v, depth + 1)] }
        when Proc then "code at #{x.source_location&.join(":")}"
        when Module then x.name
        when Regexp then x.inspect
        when Data, Struct then [x.class.name, dump(x.to_h, depth + 1)]
        else [x.class.name, x.instance_variables.sort.map { |i| [i.to_s, dump(x.instance_variable_get(i), depth + 1)] }]
        end
      end
      def self.helper(_app, cls, meth, ivar)
        h = Object.const_get(cls).helpers
        h.send(meth)
        dump(h.instance_variable_get(ivar), 0)
      end
      def self.helper_table(_app, cls, meth, src)
        h = Object.const_get(cls).helpers
        dump(h.send(src).keys.to_h { |k| [k, h.send(meth, k)] }, 0)
      end
      def self.sheets(_app)
        h = ActionController::Base.helpers
        Rails.application.assets.load_path.assets.select { _1.logical_path.to_s.end_with?(".css") }.map { |a| h.path_to_stylesheet(a.logical_path.to_s.delete_suffix(".css")) }.sort
      end
      def self.pictures(_app)
        h = ActionController::Base.helpers
        Rails.application.assets.load_path.assets.map { |a| [a.logical_path.to_s, h.path_to_image(a.logical_path.to_s)] }.sort
      end
      def self.hidden(_app) = ActionView::Base.remove_hidden_field_autocomplete
      def self.exfiltration(_app) = defined?(ActionView::Helpers::ContentExfiltrationPreventionHelper) && ActionView::Helpers::ContentExfiltrationPreventionHelper.respond_to?(:prepend_content_exfiltration_prevention) ? !!ActionView::Helpers::ContentExfiltrationPreventionHelper.prepend_content_exfiltration_prevention : false
      def self.file(_app, what, path)
        f = Rails.root.join(path)
        what == "there" ? f.exist? : (f.file? ? f.read : nil)
      end
      def self.setting(_app, path) = path.split(".").reduce(Rails.configuration) { |o, m| o.public_send(m) }
    end
  end
  class Compiler
    prepend Text
  end
end
