module Bor
  # Times written with a format that is known only when the page is asked for, and lengths of time built from seconds.
  module Clocks
    def blood(t) = t == :built ? "i64" : super
    def zero(t) = t == :built ? zero(:int) : super
    def show(t) = t == :built ? "a length of time built from seconds" : super

    # Every text of the app that reads as a format for a time: in its language files and written in its code. A format
    # worked out while the program runs is nearly always one of them; any other is Rails' to write.
    def time_formats
      @time_formats ||= begin
        found = {}
        look = ->(x) { x.is_a?(Hash) ? x.each_value(&look) : x.is_a?(Array) ? x.each(&look) : (found[x] = true if x.is_a?(String) && x.match?(/%[-^_0]?[a-zA-Z]/) && !x.include?("%{") && x.size <= 40) }
        langs.each do |l|
          look.(I18n.t(:".", locale: l, default: {})) rescue nil
          %w[time.formats date.formats].each { |k| look.(in_lang(l) { raw_text(k) }) }
        end
        Dir[Rails.root.join("app/**/*.{rb,erb}").to_s].sort.each do |f|
          File.read(f).scan(/"([^"\\\n#]*%[-^_0]?[A-Za-z][^"\\\n#]*)"|'([^'\\\n]*%[-^_0]?[A-Za-z][^'\\\n]*)'/) { |a, b| found[a || b] = true if (a || b).size <= 40 }
        end
        found.keys.sort
      end
    end
    # `given` is one of `known`: each is written as if it stood there, and the one that is the same when the program
    # runs is taken. What cannot be written at all is left out, and with it or with any other the answer is Rails'.
    def one_of_few(given, known, what)
      given = held(given)
      out = tmp
      emit "let #{out}: rt.S = #{zero(:str)}"
      any = false
      known.each do |k|
        depth = @fn.depth
        code, r = begin
          lines { @fn.depth += 1; x = settle(yield(k)); @fn.depth -= 1; x }
        rescue Unsupported => e
          raise if e.is_a?(Blocked) || e.is_a?(Refused)
          @fn.depth = depth
          next
        end
        emit "#{"} else " if any}if cx.rt.same(#{given.code}, #{text(k.to_s)}) {"
        any = true
        @fn.lines.concat(code)
        @fn.depth += 1
        emit "#{out} = #{r.code}"
        @fn.depth -= 1
      end
      nope("#{what}, and the app has none that can be written here") unless any
      emit "} else { fail cx.rt.elsewhere(#{q("#{what} that is none of the app's")}) }"
      V.new(out, :str)
    end

    def kinds(v, &b) = (v = settle(v)).then { any?(v.type) || opt?(v.type) ? fan(v, &b) : b.call(v) }

    # l(time, format: f) with f worked out, and l of a time in a zone.
    def do_l(n, args)
      v = need(expr(args[0]), :l)
      return v if v.type == :never
      o = args[1] ? expr(args[1]).lit : {}
      nope("l with options that are worked out", n) unless o
      nope("l with #{(o.keys - [:format]).join(", ")}", n) if (o.keys - [:format]).any?
      # A value of several kinds: each is written its own way, and what l cannot take is Rails' to refuse.
      return fan(v) { |x| l_of(x, o, n) } if any?(v.type) || (opt?(v.type) && any?(v.type[1]))
      l_of(v, o, n)
    end
    def l_of(v, o, n)
      kind = { time: "time", ztime: "time", date: "date" }[v.type] or nope("l(#{show(v.type)})", n)
      v = held(v)
      names = { "B" => "date.month_names", "b" => "date.abbr_month_names", "A" => "date.day_names", "a" => "date.abbr_day_names" }
      plain = { "B" => Date::MONTHNAMES, "b" => Date::ABBR_MONTHNAMES, "A" => Date::DAYNAMES, "a" => Date::ABBR_DAYNAMES }
      written = ->(x, f) { kind == "date" ? date_call(x, Prism.parse("x.strftime(#{f.dump})").value.statements.body[0], [Prism.parse(f.dump).value.statements.body[0]], true) : clock(x, f, n) }
      # Each language has its own formats and its own names for the months and the days.
      work = lambda do |x, asked|
        by_lang do |f = asked|
          f = raw_text("#{kind}.formats.#{f}") if f.is_a?(Symbol)
          nope("a format for l that is not a text", n) unless f.is_a?(String)
          own = names.any? { |c, k| f.match?(/%[-^]?#{c}/) && raw_text(k)&.compact != plain[c].compact }
          # Morning and afternoon are texts of the language too (time.am, time.pm), for a time: English's are the clock's.
          own ||= kind == "time" && f.match?(/%\^?[pP]/) && [raw_text("time.am").to_s.upcase, raw_text("time.pm").to_s.upcase] != %w[AM PM]
          own ? l_named(x, kind, f, n, names) { |g| written.(x, g) } : written.(x, f)
        end
      end
      one = lambda do |asked|
        # Where the languages differ, what each writes stands once in the program, in a function of its own, and
        # not again wherever a date is written that way.
        said = langs.size > 1 && !@lang_now && langs.map { |l| in_lang(l) { [asked.is_a?(Symbol) ? raw_text("#{kind}.formats.#{asked}") : asked, *names.values.map { raw_text(_1) }, raw_text("time.am"), raw_text("time.pm")] } }
        next work.(v, asked) unless said && said.uniq.size > 1
        key = [:l_by_lang, kind, asked, v.type]
        f = "l_lang_#{fn_id(key)}"
        function(key, f, args: { at: v.type }, file: @fn.file, cls: @fn.cls, mod: @fn.mod, kind: @fn.kind) { settle(work.(@fn.vars[:at], asked)) }
        hold("#{f}(mut cx, #{v.code})?", :str)
      end
      f = o[:format]
      return one.(f ? f.lit : :default) if f.nil? || !f.lit.nil?
      kinds(f) do |x|
        case x.type
        when :sym then one_of_few(x, langs.flat_map { |l| (in_lang(l) { raw_text("#{kind}.formats") } || {}).select { _2.is_a?(String) }.keys }.uniq.sort, "l with a format by a name", &one)
        when :str, :safe then one_of_few(x, time_formats, "l with a format", &one)
        else nope("l with a format that is #{show(x.type)}", n) end
      end
    end
    # As I18n writes a date: the names it has for %a %A %b %B (and %p for a time) are put into the format first, each
    # written large when asked (%^a); what is left of the format is the clock's own.
    def l_named(v, kind, f, n, names, &written)
      nope("%% in a format with names of the language's own", n) if f.include?("%%")
      nope("a name with a flag in a format (#{f})", n) if f.match?(/%[-_0#:]+[aAbBpP]/)
      number = ->(of) { x = settle(of == :hour ? clock(v, "%-H", n) : written.(of == :month ? "%-m" : "%w")); hold("(cx.rt.cast_int(#{x.code}) ?? 0)", :int) }
      parts = f.split(/(%\^?[aAbBpP])/).reject(&:empty?).map do |piece|
        c = piece[/\A%\^?([aAbBpP])\z/, 1] or next(piece.include?("%") ? settle(written.(piece)) : piece)
        up = piece.include?("^")
        if c == "p" || c == "P"
          next settle(written.(piece)) unless kind == "time"
          # I18n writes %p large and %P small, and knows no %^p.
          nope("%^p in a format", n) if up
          am, pm = %w[am pm].map { |k| t = raw_text("time.#{k}"); t.is_a?(String) or nope("the text time.#{k}", n); c == "P" ? t.downcase : t.upcase }
          h = number.(:hour)
          next hold("(if #{h.code} < 12 { #{text(am)} } else { #{text(pm)} })", :str)
        end
        list = raw_text(names[c])
        nope("the names #{names[c]}", n) unless list.is_a?(Array) && list.all? { _1.nil? || (_1.is_a?(String) && !_1.include?("\n")) }
        list = list.map { |x| up ? x.to_s.upcase : x.to_s }
        hold("cx.rt.line_of(#{text(list.join("\n"))}, #{number.(%w[b B].include?(c) ? :month : :wday).code})", :str)
      end
      parts = squeeze(parts)
      parts.all?(String) ? from_ruby(parts.join) : V.new(nil, :str, nil, parts)
    end
    alias do_localize do_l

    def typed_call(me, n, args, used)
      if me.type == :built
        return hold("cx.rt.built_iso(#{me.code})", :str) if n.name == :iso8601 && args.empty?
        return V.new(me.code, :int) if %i[to_i in_seconds seconds].include?(n.name) && args.empty?
        nope("`#{n.name}` on #{show(me.type)}", n)
      end
      # The last moment of its minute or hour, to the millionth of a second as the end of a day is here.
      if %i[end_of_minute end_of_hour].include?(n.name) && args.empty? && %i[time ztime].include?(me.type)
        per = n.name == :end_of_minute ? "60_000_000" : "3_600_000_000"
        return V.new("((rt.floor_div(#{me.code}, #{per}) + 1) * #{per} - 1)", :time) if me.type == :time
        me = held(me)
        return from_wall("(rt.floor_div(#{wall(me).code}, #{per}) + 1) * #{per} - 1", "#{me.code}.z")
      end
      return V.new("rt.modulo(#{me.code}, 1_000_000)", :int) if me.type == :time && n.name == :usec && args.empty?
      # Time.now.to_f: the seconds, with what the clock has past them.
      # As Ruby works it out: the moment's nanoseconds made a Float, then divided (not its microseconds by a million,
      # which is now and then another Float in the last place).
      if %i[time ztime].include?(me.type) && n.name == :to_f && args.empty?
        at = me.type == :ztime ? moment(held(me)) : me
        return hold("((#{at.code} * 1000).to_f64() / 1000000000.0)", :float)
      end
      if n.name == :strftime && args.size == 1 && %i[time ztime date].include?(me.type) && !n.is_a?(Hashes::Rewritten) && (f = expr(args[0])).lit.nil?
        me = held(me)
        return kinds(f) do |x|
          nope("strftime with a format that is #{show(x.type)}", n) unless %i[str safe].include?(x.type)
          one_of_few(x, time_formats, "strftime with a format") do |k|
            next clock(me, k, n) unless me.type == :date
            date_call(me, Prism.parse("x.strftime(#{k.dump})").value.statements.body[0], [Prism.parse(k.dump).value.statements.body[0]], true)
          end
        end
      end
      super
    end

    # A date has no zone: Ruby writes %Z of one as "+00:00", where a time in UTC says "UTC".
    def date_call(me, n, args, used)
      return super unless n.name == :strftime && args.size == 1 && (f = expr(args[0]).lit).is_a?(String) && f.include?("%Z")
      me = held(me)
      ps = f.split(/(%%|%Z)/).reject(&:empty?).map do |x|
        next "+00:00" if x == "%Z"
        next "%" if x == "%%"
        settle(super(me, Prism.parse("x.strftime(#{x.dump})").value.statements.body[0], [Prism.parse(x.dump).value.statements.body[0]], true))
      end
      V.new(nil, :str, nil, squeeze(ps))
    end

    def class_call(me, n, args, used)
      if me.type[1] == ActiveSupport::Duration && n.name == :build && args.size == 1
        x = need(settle(expr(args[0])), :build)
        nope("Duration.build(#{show(x.type)})", n) unless x.type == :int
        return V.new(held(x).code, :built)
      end
      super
    end
  end
  class Compiler
    prepend Clocks
  end
end
