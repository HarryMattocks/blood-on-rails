module Bor
  # Translations. A text is looked up while building and stands in the page as if it had been written there. An app
  # with one language has one of each. With more, the page's language is a number the request carries (cx.rt.lang, the
  # place of the language in `langs`), and whatever differs between languages is worked out once for each and picked
  # by that number when the page is made: a text, the form for a number, a format.
  class Compiler
    # The app's languages, its first one first.
    def langs = @@langs ||= [I18n.default_locale, *(I18n.available_locales - [I18n.default_locale])]
    # The language being worked out for: one of them inside `by_lang`, the app's first otherwise.
    # Whatever asks for it outside `by_lang` works out one language only, the app's first: a page in another is
    # Rails' from there on, so that no text of the wrong language is ever written.
    def t_lang
      return @lang_now if @lang_now
      if langs.size > 1 && @fn
        by = caller_locations(1, 6).find { !%w[t_lang raw_text].include?(_1.base_label) }
        emit "if cx.rt.lang != 0 { fail cx.rt.elsewhere(#{q("what is compiled for the app's first language only (#{by && "#{File.basename(by.path)}:#{by.lineno}"})")}) }"
      end
      I18n.default_locale
    end
    def in_lang(l)
      was, @lang_now = @lang_now, l
      yield
    ensure
      @lang_now = was
    end
    # What the block gives in each language. Where all agree it is what it would be for one language. Otherwise the
    # request's language picks; a language in which it cannot be compiled is Rails' there, and only there.
    def by_lang
      return yield if @lang_now || langs.size == 1
      flush
      at = @tmp
      top = at
      arms = langs.map do |l|
        @tmp = at
        begin
          code, v = in_lang(l) { lines { yield } }
          [l, code, v]
        rescue Unsupported => e
          raise if e.is_a?(Blocked) || e.is_a?(Refused)
          [l, nil, e]
        ensure
          top = [top, @tmp].max
        end
      end
      @tmp = top
      good = arms.select { _2 }
      raise arms[0][2] if good.empty?
      if good.size == arms.size && arms.map { [_2, _3] }.uniq.size == 1
        @fn.lines.concat(arms[0][1])
        return arms[0][2]
      end
      is = ->(ls) { ls.map { "cx.rt.lang == #{langs.index(_1)}" }.join(" || ") }
      groups = arms.group_by { |_, code, v| code ? [code, v] : v.message }.values
      # Texts that are written out, nothing to work out: one look into the table of the program's words, which has
      # a row for each such text and a place in it for each language.
      if good.size == arms.size && arms.all? { |_, code, v| code.empty? && ((v.lit.is_a?(String) && %i[str safe].include?(v.type)) || (v.lit.is_a?(Symbol) && v.type == :sym)) } && arms.map { _3.type }.uniq.size == 1
        return V.new("cx.rt.word(#{word_row(arms.map { _3.lit.to_s })})", arms[0][2].type)
      end
      settled = groups.map { |g| g[0][1] ? [g, *lines { @fn.lines.concat(g[0][1]); real(g[0][2]) }] : [g, nil, g[0][2]] }
      t = settled.select { _2 }.map { _3.type }.reject { _1 == :never }.reduce { |a, b| join(a, b) } || :nil
      out = tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}" unless t == :nil
      settled.each_with_index do |(g, code, v), i|
        emit "#{"} else " if i.positive?}if #{is.(g.map(&:first))} {"
        if code
          @fn.lines.concat(code)
          fit = v.type == :never || t == :nil ? nil : coerce(v, t)
          emit "#{out} = #{fit.code}" if fit
        else
          emit "fail cx.rt.elsewhere(#{q("in this language: #{v.message}"[0, 160])})"
        end
      end
      emit "}"
      t == :nil ? NIL : V.new(out, t)
    end
    # The row of a text that differs between languages, in the table the program fills when it starts.
    def word_row(texts) = (@word_rows ||= {})[texts] ||= @word_rows.size
    # The table itself, as the start of the program reads it: for each row and language where the text lies among
    # the program's texts, sixteen letters each.
    def words_start
      return "" if (@word_rows || {}).empty?
      table = @word_rows.keys.flat_map { |row| row.map { |t| format("%016x", text(t)[/v: (\d+)/, 1].to_i) } }.join
      "r.words_load(#{text(table)}, #{langs.size})"
    end
    # The page's language becomes the one named: a language the app has, or the request is Rails' (which raises).
    def lang_set(v, n)
      return if v.type == :nil
      return fan(v) { |x| lang_set(x, n); NIL } if any?(v.type)
      if v.lit.is_a?(Symbol) || v.lit.is_a?(String)
        i = langs.index(v.lit.to_sym) or nope("the language #{v.lit}, which the app does not have", n)
        return emit("cx.rt.lang = #{i}")
      end
      nope("a language that is #{show(v.type)}", n) unless %i[str sym].include?(bare(v.type))
      v = held(v)
      x = opt?(v.type) ? "x" : v.code
      emit "if #{v.code} is .Some(x) {" if opt?(v.type)
      langs.each_with_index { |l, i| emit "#{"} else " if i.positive?}if cx.rt.same(#{x}, #{text(l.to_s)}) { cx.rt.lang = #{i}" }
      emit "} else { fail cx.rt.elsewhere(\"a language the app does not have\") }"
      emit "}" if opt?(v.type)
    end
    def do_t(n, args) = translate(n, args, view?)
    alias do_translate do_t

    def translate(n, args, html_helper)
      opts = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit.dup : {}
      key = expr(args[0])
      scope = opts.delete(:scope)
      fallback = opts.delete(:default)
      # `raise: true` only matters for a text that is missing, and one that is missing does not compile.
      opts.delete(:raise) if opts.key?(:raise) && (opts[:raise].lit == true || opts[:raise].lit == false)
      # `locale: :fr`: the text of that language, whatever the page's is.
      if (named = opts[:locale]) && (named.lit.is_a?(Symbol) || named.lit.is_a?(String)) && langs.include?(named.lit.to_sym) && args.last.is_a?(Prism::KeywordHashNode)
        rest = args.last.elements.reject { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "locale" }
        if rest.size == args.last.elements.size - 1
          less = rest.empty? ? args[0..-2] : [*args[0..-2], args.last.copy(elements: rest)]
          return in_lang(named.lit.to_sym) { translate(n, less, html_helper) }
        end
      end
      nope("t with raise: or locale:", n) if opts.key?(:raise) || opts.key?(:locale)
      # What a text is given is worked out once, whichever language then places it.
      opts = opts.transform_values { |v| v.is_a?(V) && v.lit.nil? && v.type != :options && !static?(v) ? held(settle(v)) : v } if langs.size > 1 && !@lang_now
      pre = scope ? (scope.lit or nope("a computed scope:", n)).then { Array(_1).join(".") + "." } : ""
      if key.lit
        k = key.lit.to_s
        k = lazy(n) + k if k.start_with?(".")
        return lang_filled(n, pre + k, opts, html_helper) || by_lang { one_text(n, pre + k, opts, fallback, html_helper) }
      end
      key = V.new(nil, :str, nil, [settle(key)]) if key.parts.nil? && pre != ""
      nope("t with a key that is worked out", n) unless key.parts && (pre != "" || key.parts.any?(String))
      # A part that is known here (a method compiled for the one word it was called with) is written into the key.
      ps = squeeze([pre, *key.parts].map { |p| p.is_a?(V) && !p.parts && (p.lit.is_a?(Symbol) || p.lit.is_a?(String)) ? p.lit.to_s : p }).reject { _1 == "" }
      return by_lang { one_text(n, ps[0].start_with?(".") ? lazy(n) + ps[0] : ps[0], opts, fallback, html_helper) } if ps.size == 1 && ps[0].is_a?(String)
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
      if keys.empty? && fallback.nil? && opts.empty? && (subs = branch_words(re)) && ps.grep(V).size == 1
        # Every key it can name is a whole branch with the same words in it: a hash of them, each picked by the key.
        ps = ps.map { |p| p.is_a?(V) ? held(p) : p }
        return V.new(nil, :options, subs.to_h { |s| [s, held(choice(n, squeeze([*ps, ".#{s}"]), {}, false))] })
      end
      nope("a key that fits #{keys.size} texts", n) unless keys.size.between?(1, 600)
      html = html_helper && keys.any? { _1.match?(/(\b|_|\.)html\z/) }
      nope("a key that names HTML and plain texts", n) if html && !keys.all? { _1.match?(/(\b|_|\.)html\z/) }
      whole = settle(V.new(nil, :str, nil, squeeze(ps)))
      # I18n drops the empty parts of a key: "kinds." is the whole branch `kinds`. Rails says what that is.
      emit "if cx.rt.key_gap(#{whole.code}) { fail cx.rt.elsewhere(\"a key of a text with an empty part\") }"
      out = tmp
      arms = keys.map { |k| [k, lines { settle(by_lang { one_text(n, k, opts, nil, html_helper) }) }] }
      if missing_is_nil
        emit "let #{out}: Option<rt.S> = .None"
        arms.each_with_index { |(k, (code, v)), i| emit "#{"} else " if i.positive?}if cx.rt.same(#{whole.code}, #{text(k)}) {"; @fn.lines.concat(code); emit "#{out} = .Some(#{v.code})" }
        emit "}"
        return V.new(out, [:opt, :str])
      end
      # A text to fall back on, worked out by the page: what is found takes its place.
      if fallback && fallback.type != :nil && !html
        d = settle(fallback)
        nope("t with a default that has places for values", n) if opts.any? && d.lit.to_s.include?("%")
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
    # The names under every branch such a key can name, where all of them hold the same names, each a text, in every
    # language; nil where they do not.
    def branch_words(re)
      at = known_texts.filter_map { |k| (head, _, last = k.rpartition(".")) && re.match?(head) && !head[re, 1].to_s.include?(".") ? [head, last.to_sym] : nil }
      heads = at.map(&:first).uniq
      return if heads.empty? || heads.size > 40
      sets = heads.flat_map { |h| langs.map { |l| I18n.t(h, locale: l, default: nil) } }
      return unless sets.all? { |s| s.is_a?(Hash) && s.any? && s.values.all?(String) && s.keys == sets[0].keys }
      sets[0].keys
    end
    # Every key that holds a text in one of the app's languages, or the forms of one for one and many.
    def known_texts
      @@known_texts ||= begin
        I18n.backend.send(:init_translations) if I18n.backend.respond_to?(:init_translations, true)
        out = []
        # Counted forms are one text; a branch that only has a text named `other` among others is a branch.
        counted = ->(v) { v.key?(:other) && (v.keys - %i[zero one two few many other]).empty? }
        walk = ->(h, at) { h.each { |k, v| v.is_a?(Hash) ? (counted[v] ? out << "#{at}#{k}" : walk[v, "#{at}#{k}."]) : out << "#{at}#{k}" } }
        langs.each { |l| walk[I18n.backend.send(:translations)[l] || {}, ""] }
        out.uniq
      end
    end

    # `.title` in posts/_form is posts.form.title.
    def lazy(n)
      return for_all_tongues(@app_view_path).gsub(%r{/_?}, ".") if view? && (@app_view_path = @fn.file[%r{app/views/(.+?)\.\w+\.\w+\z}, 1])
      return "#{Object.const_get(@fn.cls).controller_path.tr("/", ".")}.#{@fn.action}" if @fn.kind == :controller
      nope("a key that starts with a dot here", n)
    end

    def raw_text(key) = I18n.t(key, locale: t_lang, default: nil)

    def one_text(n, key, opts, fallback, html_helper)
      v = raw_text(key)
      if v.nil?
        # The text given in its place has its places filled with the values as they are, and is plain text, under an _html
        # key too: a page escapes it whole.
        if fallback && !fallback.type.is_a?(Array) && fallback.type != :sym
          return filled_text(n, fallback.lit, opts, false) if fallback.lit.is_a?(String) && fallback.type == :str && opts.any?
          if opts.any? && fallback.type != :nil
            fallback = held(settle(fallback))
            emit "if cx.rt.include(#{fallback.code}, #{text("%")}) { fail cx.rt.elsewhere(\"a default with places for values, worked out by the page\") }"
          end
          return fallback
        end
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
      return by_rule(n, forms, key, opts.merge(count:), html, count) if plural_rule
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

    # A text with values, where the languages differ: one template for each, with numbered places, picked by the
    # page's language; the values are worked out once and one call puts them in. nil where that does not fit (a text
    # that is missing somewhere, forms for a number), and each language is then worked out by itself.
    def lang_filled(n, key, opts, html_helper)
      return nil if langs.size == 1 || @lang_now || opts.empty? || opts.key?(:count)
      texts = langs.map { |l| in_lang(l) { raw_text(key) } }
      return nil unless texts.all?(String) && texts.uniq.size > 1 && texts.none? { _1.match?(/%%|%<|\uE000/) }
      names = texts.flat_map { _1.scan(/%\{(\w+)\}/).flatten }.uniq
      return nil if names.empty? || names.size > 60 || !names.all? { opts.key?(_1.to_sym) }
      html = html_helper && key.match?(/(\b|_|\.)html\z/)
      # Each value as the text it is in such a text: escaped in HTML unless it is HTML or a number.
      vals = names.map { |nm| settle(filled_text(n, "%{#{nm}}", opts.slice(nm.to_sym), html)) }
      pick = by_lang { t = texts[langs.index(t_lang)].gsub(/%\{(\w+)\}/) { "\uE000#{(48 + names.index($1) + 1).chr}" }; V.new(text(t), :str, t) }
      hold("cx.rt.filled(#{pick.code}, [#{vals.map(&:code).join(", ")}])", html ? :safe : :str)
    end

    # The language's own rule for the form a number takes (i18n's pluralization backend), when the app has one for it.
    PLURAL_MOST = 2000
    def plural_rule
      return nil unless I18n.backend.class.include?(I18n::Backend::Pluralization)
      r = I18n.t(:"i18n.plural.rule", locale: t_lang, resolve: false, default: nil)
      r.respond_to?(:call) ? r : nil
    end
    # The form for each number from 0 to PLURAL_MOST, as the rule itself says it: a letter each. A larger number, and
    # one below nothing, is asked of Rails.
    def plural_table(rule)
      names = []
      table = (0..PLURAL_MOST).map { |c| k = rule.call(c); k.is_a?(Symbol) or return nil; (names.index(k) || (names << k).size - 1) }
      names.size <= 26 ? [names, table.map { (97 + _1).chr }.join] : nil
    end
    def by_rule(n, forms, key, opts, html, count)
      rule = plural_rule
      nope("the forms of #{key}", n) unless forms.keys.all?(Symbol) && forms.values.all?(String)
      # As the backend picks: nothing has its own form when the text gives one; then the rule's; then `other`.
      form = ->(k) { forms.key?(k) ? k : forms.key?(:other) ? :other : nil }
      if count.lit
        k = count.lit.zero? && forms.key?(:zero) ? :zero : form.(rule.call(count.lit))
        nope("no form of #{key} for #{count.lit}", n) unless k
        return filled_text(n, forms[k], opts, html)
      end
      names, table = plural_table(rule) || nope("the rule for one and many of #{t_lang}", n)
      c = held(count)
      at = tmp
      emit "let #{at}: i64 = cx.rt.plural_form(#{text(table)}, #{c.code})"
      emit "if #{at} < 0 { fail cx.rt.elsewhere(\"a number past the forms that are kept here\") }"
      opts = opts.merge(count: c)
      type = html ? :safe : :str
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      arms = names.each_with_index.group_by { |k, _| form.(k) }.map { |k, ks| [ks.map { "#{at} == #{_2}" }.join(" || "), k] }
      arms.unshift(["#{c.code} == 0", :zero]) if forms.key?(:zero)
      arms.each_with_index do |(test, k), i|
        emit "#{"} else " if i.positive?}if #{test} {"
        if k
          v = settle(filled_text(n, forms[k], opts, html))
          emit "#{out} = #{v.code}"
        else
          emit "fail cx.rt.elsewhere(\"a number the text has no form for\")"
        end
      end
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
      when :default_locale then from_ruby(I18n.default_locale)
      when :locale then by_lang { from_ruby(t_lang) }
      when :available_locales then from_ruby(I18n.available_locales)
      when :with_locale
        v = args[0] ? settle(expr(args[0])) : NIL
        nope("with_locale without a block", n) unless n.block
        if langs.size > 1
          # The language is the page's until the block is left, whichever way it is left.
          was = tmp
          emit "let #{was} = cx.rt.lang"
          lang_set(v, n)
          run = Thunk.new(-> { call_block(blk_of(n.block), []) }, n.location)
          back = Thunk.new(-> { emit "cx.rt.lang = #{was}"; NIL }, n.location)
          return ensured(Begun.new(run, nil, Struct.new(:statements, :location).new(back, n.location), nil, n.location))
        end
        # An app with one language: a part in another is Rails'.
        same = v.type == :nil ? "true" : if v.lit then (v.lit.to_s == t_lang.to_s).to_s else "cx.rt.same(#{opt?(v.type) ? "#{v.code} ?? #{text(t_lang)}" : v.code}, #{text(t_lang)})" end
        nope("a page in another language", n) if same == "false"
        emit "if !#{same} { fail cx.rt.elsewhere(\"another language\") }" unless same == "true"
        call_block(blk_of(n.block), [])
      end
    end
  end
end
