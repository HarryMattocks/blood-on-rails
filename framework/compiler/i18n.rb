module Bor
  # Translations. A compiled page is in the app's first language; any other goes to Rails. So a text is looked up while
  # building and stands in the page as if it had been written there.
  class Compiler
    def t_lang = I18n.default_locale
    def do_t(n, args) = translate(n, args, view?)
    alias do_translate do_t

    def translate(n, args, html_helper)
      opts = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit.dup : {}
      key = expr(args[0])
      scope = opts.delete(:scope)
      fallback = opts.delete(:default)
      # `raise: true` only matters for a text that is missing, and one that is missing does not compile.
      opts.delete(:raise) if opts.key?(:raise) && (opts[:raise].lit == true || opts[:raise].lit == false)
      opts.delete(:locale) if opts[:locale]&.lit.to_s == t_lang.to_s
      nope("t with raise: or locale:", n) if opts.key?(:raise) || opts.key?(:locale)
      pre = scope ? (scope.lit or nope("a computed scope:", n)).then { Array(_1).join(".") + "." } : ""
      if key.lit
        k = key.lit.to_s
        k = lazy(n) + k if k.start_with?(".")
        return one_text(n, pre + k, opts, fallback, html_helper)
      end
      key = V.new(nil, :str, nil, [settle(key)]) if key.parts.nil? && pre != ""
      nope("t with a key that is worked out", n) unless key.parts && (pre != "" || key.parts.any?(String))
      # A part that is known here (a method compiled for the one word it was called with) is written into the key.
      ps = squeeze([pre, *key.parts].map { |p| p.is_a?(V) && !p.parts && (p.lit.is_a?(Symbol) || p.lit.is_a?(String)) ? p.lit.to_s : p }).reject { _1 == "" }
      return one_text(n, ps[0].start_with?(".") ? lazy(n) + ps[0] : ps[0], opts, fallback, html_helper) if ps.size == 1 && ps[0].is_a?(String)
      ps[0] = lazy(n) + ps[0] if ps[0].is_a?(String) && ps[0].start_with?(".")
      choice(n, ps, opts, html_helper, fallback)
    end

    # t("status.#{status}"): the texts such a key can name are known, so the page picks among them.
    def choice(n, ps, opts, html_helper, fallback = nil)
      ps = ps.map { |p| p.is_a?(String) ? p : settle(to_text(need(p, :to_s))) }
      ps = ps.map { |p| p.is_a?(V) && p.type == :int ? hold("cx.rt.digits_str(#{p.code}, 1)", :str) : p }
      # A part that is one of several kinds (a word, a kind of a record, nothing) is the text it makes in a text.
      ps = ps.map { |p| p.is_a?(V) && any?(p.type) ? settle(V.new(nil, :str, nil, [p])) : p }
      nope("a key with #{ps.grep(V).map { show(_1.type) }.join(", ")} in it", n) unless ps.grep(V).all? { %i[str sym].include?(_1.type) }
      re = /\A#{ps.map { _1.is_a?(String) ? Regexp.escape(_1) : "(.+)" }.join}\z/
      keys = known_texts.select { re.match?(_1) }
      keys = keys.reject { |k| ps.grep(V).size == 1 && k[re, 1].include?(".") }
      # `I18n.t(key, default: nil)`: a text that is missing is nil.
      missing_is_nil = fallback && fallback.type == :nil && !html_helper
      return NIL if missing_is_nil && keys.empty?
      nope("a key that fits #{keys.size} texts", n) unless keys.size.between?(1, 600)
      html = html_helper && keys.any? { _1.match?(/(\b|_|\.)html\z/) }
      nope("a key that names HTML and plain texts", n) if html && !keys.all? { _1.match?(/(\b|_|\.)html\z/) }
      whole = settle(V.new(nil, :str, nil, squeeze(ps)))
      out = tmp
      arms = keys.map { |k| [k, lines { settle(one_text(n, k, opts, nil, html_helper)) }] }
      if missing_is_nil
        emit "let #{out}: Option<rt.S> = .None"
        arms.each_with_index { |(k, (code, v)), i| emit "#{"} else " if i.positive?}if cx.rt.same(#{whole.code}, #{text(k)}) {"; @fn.lines.concat(code); emit "#{out} = .Some(#{v.code})" }
        emit "}"
        return V.new(out, [:opt, :str])
      end
      # A text to fall back on, worked out by the page: what is found takes its place.
      if fallback && fallback.type != :nil && !html
        d = settle(fallback)
        nope("t with a default of #{show(d.type)}", n) unless %i[str sym].include?(bare(d.type))
        d = coerce(V.new(d.code, opt?(d.type) ? [:opt, :str] : :str), [:opt, :str])
        emit "let #{out}: Option<rt.S> = #{d.code}"
        arms.each { |k, (code, v)| emit "if cx.rt.same(#{whole.code}, #{text(k)}) {"; @fn.lines.concat(code); emit "#{out} = .Some(#{v.code}) }" }
        return V.new(out, [:opt, :str])
      end
      nope("a key that fits #{keys.size} texts", n) if keys.size > 120
      emit "let #{out}: rt.S = #{zero(:str)}"
      arms.each_with_index { |(k, (code, v)), i| emit "#{"} else " if i.positive?}if cx.rt.same(#{whole.code}, #{text(k)}) {"; @fn.lines.concat(code); emit(%i[str safe].include?(v.type) && !v.code.to_s.empty? ? "#{out} = #{v.code}" : v.type == :str && v.lit == "" ? "#{out} = #{zero(:str)}" : "fail cx.rt.elsewhere(\"a text that is no text\")") }
      emit "} else { fail cx.rt.elsewhere(\"a text that is missing\") }"
      V.new(out, html ? :safe : :str)
    end
    # Every key of the first language that holds a text, or the forms of one for one and many.
    def known_texts
      @@known_texts ||= begin
        I18n.backend.send(:init_translations) if I18n.backend.respond_to?(:init_translations, true)
        out = []
        walk = ->(h, at) { h.each { |k, v| v.is_a?(Hash) ? (v.key?(:other) ? out << "#{at}#{k}" : walk[v, "#{at}#{k}."]) : out << "#{at}#{k}" } }
        walk[I18n.backend.send(:translations)[t_lang] || {}, ""]
        out
      end
    end

    # `.title` in posts/_form is posts.form.title.
    def lazy(n)
      return @app_view_path.gsub(%r{/_?}, ".") if view? && (@app_view_path = @fn.file[%r{app/views/(.+?)\.\w+\.\w+\z}, 1])
      return "#{Object.const_get(@fn.cls).controller_path.tr("/", ".")}.#{@fn.action}" if @fn.kind == :controller
      nope("a key that starts with a dot here", n)
    end

    def raw_text(key) = I18n.t(key, locale: t_lang, default: nil)

    def one_text(n, key, opts, fallback, html_helper)
      v = raw_text(key)
      if v.nil?
        return fallback if fallback && !fallback.type.is_a?(Array) && fallback.type != :sym
        nope("the text #{key}, which is missing", n)
      end
      html = html_helper && key.match?(/(\b|_|\.)html\z/)
      if v.is_a?(Hash) && opts.key?(:count) then return plural(n, v, key, opts, html) end
      # A whole branch of the texts (a hash or a list of them), as I18n gives it: what the compiler holds like a constant.
      if (v.is_a?(Hash) || v.is_a?(Array)) && opts.except(:default).empty? && (r = (from_ruby(v) rescue nil)) then return r end
      nope("the text #{key}, which is a #{v.class.name.downcase}", n) unless v.is_a?(String)
      filled_text(n, v, opts, html)
    end

    def plural(n, forms, key, opts, html)
      count = need(opts[:count], :count)
      nope("a count that is #{show(count.type)}", n) unless count.type == :int
      nope("the forms #{forms.keys.join(", ")} of #{key}", n) unless (forms.keys - %i[zero one other]).empty? && forms.values.all?(String) && forms.key?(:other)
      opts = opts.merge(count:)
      pick = ->(c) { c.zero? && forms.key?(:zero) ? :zero : c == 1 && forms.key?(:one) ? :one : :other }
      return filled_text(n, forms[pick.(count.lit)], opts, html) if count.lit
      type = html ? :safe : :str
      out = tmp
      arms = [[:zero, 0], [:one, 1]].select { forms.key?(_1[0]) }.map { |f, c| ["#{count.code} == #{c}", lines { settle(filled_text(n, forms[f], opts, html)) }] }
      last = lines { settle(filled_text(n, forms[:other], opts, html)) }
      emit "let #{out}: rt.S = #{zero(:str)}"
      arms.each_with_index { |(test, (code, v)), i| emit "#{"} else " if i.positive?}if #{test} {"; @fn.lines.concat(code); emit "#{out} = #{v.code}" }
      emit arms.any? ? "} else {" : "if true {"
      @fn.lines.concat(last[0])
      emit "#{out} = #{last[1].code}"
      emit "}"
      V.new(out, type)
    end

    # Puts the values where the text names them. In an _html text a value is escaped, unless it is HTML already.
    def filled_text(n, s, opts, html)
      type = html ? :safe : :str
      # Without a value to put in, a text is left as it is.
      return V.new(text(s), type, s) if opts.empty?
      nope("%% or %<...> in a text", n) if s.match?(/%%|%</)
      parts = s.split(/(%\{\w+\})/).reject(&:empty?).map do |p|
        name = p[/\A%\{(\w+)\}\z/, 1] or next p
        v = opts[name.to_sym] or nope("the text needs %{#{name}}", n)
        v = settle(v)
        next v.lit.to_s if !html && v.lit && %i[str sym int].include?(v.type)
        # Into HTML, everything but HTML and a number is escaped: of a value of several kinds, each as what it is.
        if html && any?(v.type)
          next fan(v) { |x| x.type == :nil ? V.new(text(""), :safe) : x.type == :safe ? x : hold("cx.rt.escaped(#{settle(V.new(nil, :str, nil, [x])).code})", :safe) }
        end
        next v unless html && !%i[safe int float bool nil].include?(bare(v.type))
        nope("%{#{name}} of #{show(v.type)} in a text that is HTML", n) unless %i[str sym].include?(bare(v.type))
        v = V.new("(#{v.code} ?? #{zero(:str)})", :str) if opt?(v.type)
        hold("cx.rt.escaped(#{v.code})", :safe)
      end
      parts = squeeze(parts)
      parts.all?(String) ? V.new(text(parts.join), type, parts.join) : V.new(nil, type, nil, parts)
    end

    # l(date, format: "%b"), l(time, format: :short)
    def do_l(n, args)
      v = need(expr(args[0]), :l)
      o = args[1] ? expr(args[1]).lit : {}
      nope("l with #{(o.keys - [:format]).join(", ")}", n) if (o.keys - [:format]).any?
      kind = { time: "time", date: "date" }[v.type] or nope("l(#{show(v.type)})", n)
      f = o[:format] ? (o[:format].lit or nope("l with a format that is worked out", n)) : :default
      f = raw_text("#{kind}.formats.#{f}") if f.is_a?(Symbol)
      nope("the format #{o[:format]&.lit.inspect}", n) unless f.is_a?(String)
      names = { "B" => "date.month_names", "b" => "date.abbr_month_names", "A" => "date.day_names", "a" => "date.abbr_day_names" }
      own = names.any? { |c, k| f.match?(/%-?#{c}/) && raw_text(k)&.compact != { "B" => Date::MONTHNAMES, "b" => Date::ABBR_MONTHNAMES, "A" => Date::DAYNAMES, "a" => Date::ABBR_DAYNAMES }[c].compact }
      nope("month or day names of the app's own", n) if own
      v.type == :time ? clock(v, f, n) : date_call(v, Prism.parse("x.strftime(#{f.dump})").value.statements.body[0], [Prism.parse(f.dump).value.statements.body[0]], true)
    end
    alias do_localize do_l

    # I18n itself.
    def i18n_call(n, args)
      case n.name
      when :t, :translate then translate(n, args, false)
      when :l, :localize then do_l(n, args)
      when :locale, :default_locale then from_ruby(t_lang)
      when :with_locale
        # A compiled page is in the app's first language. A part in another is Rails'.
        v = args[0] ? settle(expr(args[0])) : NIL
        nope("with_locale without a block", n) unless n.block
        same = v.type == :nil ? "true" : if v.lit then (v.lit.to_s == t_lang.to_s).to_s else "cx.rt.same(#{opt?(v.type) ? "#{v.code} ?? #{text(t_lang)}" : v.code}, #{text(t_lang)})" end
        nope("a page in another language", n) if same == "false"
        emit "if !#{same} { fail cx.rt.elsewhere(\"another language\") }" unless same == "true"
        call_block(blk_of(n.block), [])
      end
    end
  end
end
