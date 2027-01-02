module Bor
  # A value the compiler already has, standing where the source would have an expression.
  Given = Struct.new(:v, :location) do
    def type = :given_node
    def slice = "..."
    def compact_child_nodes = []
  end
  # Code to be compiled later, standing where the source would have statements.
  Thunk = Struct.new(:fn, :location) do
    def type = :thunk_node
    def slice = "..."
    def compact_child_nodes = []
  end
  Write = Struct.new(:name, :value, :location)
  # begin ... rescue ... end put together by the compiler, for `x rescue y` and for a begin with an ensure.
  Begun = Struct.new(:statements, :rescue_clause, :ensure_clause, :else_clause, :location) do
    def compact_child_nodes = [statements, rescue_clause, ensure_clause, else_clause].compact
  end
  Arm = Struct.new(:exceptions, :reference, :statements, :subsequent, :location) do
    def compact_child_nodes = [*exceptions, statements, subsequent].compact
  end

  # The rest of plain Ruby: assignment in all its forms, case, errors, formats, and what every value answers to.
  module Ruby
    NIL = V.new(".None", :nil).freeze
    TEXTS = %i[str safe sym]

    # Callbacks of gems that do nothing for the answer, each read by hand and known by the digest of its source, so that
    # another version is not taken for it.
    QUIET_CALLBACKS = {
      "e89cfbf9e6b1ecc0dd55292a" => "anycable-rails-core 1.6: keeps the X-Socket-ID header for broadcasts made while the action runs; compiled code makes none",
      "da7d4f6e834fadc514b76a88" => "tells Rails.error who is signed in, for reports of errors; an error is Rails' to answer",
      "d9a72dbed27cebe7784876f3" => "sentry-rails 6.2: the same as 7.1 below but for what it notes on the span of a followed request (the path and the parameters by send_default_pii)",
      "ff07948f9dc59fe28229ba9f" => "sentry-rails 7.1 and 7.2: names the request for Sentry and notes the action on its span; what it reads it only reads, and nothing of it is sent unless Sentry follows requests, when the compiled routes are off",
    }
    def action(r)
      @acting = @app.const("#{r.controller.camelize}Controller")
      super
    end
    def beside_the_answer?(f)
      return true if super
      return false unless f.is_a?(Symbol) && @acting && (d = @app.find_def(@acting, f))
      QUIET_CALLBACKS.key?(Digest::SHA256.hexdigest(d.node.slice.gsub(/\s+/, " "))[0, 24])
    end

    def on_given_node(n) = n.v
    # `x rescue y`
    def on_rescue_modifier_node(n)
      on_begin_node(Begun.new(n.expression, Arm.new([], nil, n.rescue_expression, nil, n.location), nil, nil, n.location))
    end
    def int_call(me, n, args, used)
      blk = n.block ? blk_of(n.block) : nil
      case n.name
      when :<<, :>>
        # Bits moved: within what a number here can hold, or the page is Rails'.
        return nil unless args.size == 1
        by = settle(expr(args[0]))
        return nil unless by.type == :int
        a, by = held(me), held(by)
        emit "if #{a.code} < 0 || #{by.code} < 0 || #{by.code} > 62#{" || #{a.code} > (4611686018427387903i64 >> #{by.code})" if n.name == :<<} { fail cx.rt.elsewhere(\"bits moved past what a number holds here\") }"
        return V.new("(#{a.code} #{n.name} #{by.code})", :int)
      when :bit_length then return hold("rt.bit_length(#{me.code})", :int) if args.empty?
      when :times, :upto, :downto
        me = held(me)
        to = n.name == :times ? nil : held(need(settle(expr(args[0])), n.name))
        nope("#{n.name}(#{show(to.type)})", n) if to && to.type != :int
        unless blk
          list = hold("#{arrays(:int)}_new([])", [:arr, :int])
          i = tmp
          emit(n.name == :times ? "for #{i} in 0..std.num.max(#{me.code}, 0) { #{slot(arrays(:int), list)}.push(#{i}) }" :
               n.name == :upto ? "let #{i} = #{me.code}\nwhile #{i} <= #{to.code} { #{slot(arrays(:int), list)}.push(#{i})\n#{i} += 1 }" : "let #{i} = #{me.code}\nwhile #{i} >= #{to.code} { #{slot(arrays(:int), list)}.push(#{i})\n#{i} -= 1 }")
          return list
        end
        i = tmp
        @fn.depth += 1
        code, = lines { call_block(blk, [V.new("x#{i}", :int)]) }
        @fn.depth -= 1
        emit "let #{i}: i64 = #{n.name == :times ? "0" : me.code}"
        emit "while #{n.name == :times ? "#{i} < #{me.code}" : n.name == :upto ? "#{i} <= #{to.code}" : "#{i} >= #{to.code}"} {"
        emit "let x#{i} = #{i}"
        emit "#{i} #{n.name == :downto ? "-" : "+"}= 1"
        @fn.lines.concat(code)
        emit "}"
        return me
      when :-@ then return hold("cx.rt.isub(0, #{me.code})?", :int) if args.empty?
      when :+@ then return me if args.empty?
      when :abs then return V.new("(if #{me.code} < 0 { 0 - #{me.code} } else { #{me.code} })", :int) if args.empty?
      when :succ, :next then return binary(me, :+, from_ruby(1), n) if args.empty?
      when :pred then return binary(me, :-, from_ruby(1), n) if args.empty?
      when :between? then (a, b = args.map { need(settle(expr(_1)), :between?) }; return V.new("(#{me.code} >= #{a.code} && #{me.code} <= #{b.code})", :bool) if [a, b].all? { _1.type == :int }) if args.size == 2
      when :<=> then (o = settle(expr(args[0])); return o.type == :int ? V.new("(if #{me.code} < #{o.code} { 0 - 1 } else if #{me.code} > #{o.code} { 1 } else { 0 })", :int) : nil) if args.size == 1
      when :min, :max then nil
      when :to_s then return super if args.any?
      when :chr, :ord, :digits, :pow, :divmod, :fdiv, :gcd, :lcm then return nil
      end
      super
    end
    def float_call(me, n, args, used)
      return V.new("(0.0 - #{me.code})", :float) if n.name == :-@ && args.empty?
      if n.name == :round && args.size == 1
        d = settle(expr(args[0]))
        nope("round(#{show(d.type)})", n) unless d.type == :int
        return hold("cx.rt.round_to(#{me.code}, #{d.code})?", :float)
      end
      if args.empty?
        case n.name
        when :to_s, :inspect then return hold("float_str(mut cx, #{me.code})?", :str)
        when :abs, :magnitude then return V.new("std.f64.abs(#{me.code})", :float)
        when :zero? then return V.new("(#{me.code} == 0.0)", :bool)
        when :positive? then return V.new("(#{me.code} > 0.0)", :bool)
        when :negative? then return V.new("(#{me.code} < 0.0)", :bool)
        when :nonzero? then x = held(me); return hold("(if #{x.code} == 0.0 { Option<f64>.None } else { .Some(#{x.code}) })", [:opt, :float])
        end
      end
      super
    end
    # A length of time in days, months or years, as Rails counts them (a month is a twelfth of a year of 365.2425 days).
    IN = { in_seconds: 1, in_minutes: 60, in_hours: 3600, in_days: 86_400, in_weeks: 604_800, in_months: 2_629_746, in_years: 31_556_952 }
    def span_call(me, n, args, used)
      if IN.key?(n.name) && args.empty? && n.name != :in_seconds
        t = tmp
        emit "let #{t}: i64 = #{me.code}"
        return V.new("(#{t}.to_f64() / #{IN[n.name] * 1_000_000}.0)", :float)
      end
      return V.new("(#{me.code} / 1000000)", :int) if %i[to_i in_seconds seconds].include?(n.name) && args.empty?
      super
    end
    # "#{error.class}": a class inside a text is its name, a number with a point is written as Ruby writes it.
    def ready(p)
      return super unless p.is_a?(V) && !p.parts
      return from_ruby(p.type[1].name) if p.type.is_a?(Array) && p.type[0] == :class && p.type[1].is_a?(Module) && p.type[1].name
      return hold("float_str(mut cx, #{p.code})?", :str) if p.type == :float
      super
    end
    # A moment and a whole number of seconds.
    def binary(a, op, b, n)
      return super unless %i[time moment].include?(a.type) && %i[+ -].include?(op) && bare(b.type) == :int
      b = need(settle(b), op)
      V.new("(#{a.code} #{op} #{b.code} * 1_000_000)", a.type)
    end
    # A number of months in another measure: Rails counts its seconds first, 2,629,746 to the month.
    def mspan_call(me, n, args, used)
      if IN.key?(n.name) && args.empty?
        t = tmp
        emit "let #{t}: i64 = #{me.code} * #{IN[:in_months]}"
        return V.new(t, :int) if n.name == :in_seconds
        return V.new("(#{t}.to_f64() / #{IN[n.name]}.0)", :float)
      end
      return V.new("(#{me.code} * #{IN[:in_months]})", :int) if %i[to_i seconds].include?(n.name) && args.empty?
      defined?(super) ? super : nil
    end
    def on_thunk_node(n) = n.fn.call
    def given(v, at) = Given.new(v, at.location)

    # What Ruby works out the same way every time, for values the source spells out: done while compiling, by Ruby.
    FOLD = { String => %i[upcase downcase capitalize swapcase strip lstrip rstrip chomp chop chars size length bytesize reverse squish titleize camelize underscore dasherize humanize pluralize singularize parameterize
                          tableize classify demodulize deconstantize foreign_key to_i to_f to_sym to_s to_str + * % == != < > <= >= <=> eql? start_with? end_with? include? empty? blank? present? presence center ljust rjust
                          delete delete_prefix delete_suffix tr squeeze sub gsub index rindex count first last [] slice split lines succ next ord hex oct casecmp casecmp? between? truncate truncate_words match? =~
                          upcase_first downcase_first indent strip_heredoc inquiry at from to remove],
             Symbol => %i[to_s to_sym to_proc size length upcase downcase capitalize == != <=> empty? start_with? end_with? inspect name blank? present? presence],
             Integer => %i[+ - * / % ** abs succ pred to_s to_i to_f to_r zero? positive? negative? even? odd? == != < > <= >= <=> between? clamp divmod fdiv gcd lcm digits bit_length ordinalize ordinal chr
                           floor ceil round truncate times_ blank? present? presence minutes_ multiple_of? pow],
             Float => %i[+ - * / % ** abs to_s to_i to_f zero? positive? negative? == != < > <= >= <=> between? clamp floor ceil round truncate nan? infinite? finite? divmod blank? present? presence],
             NilClass => %i[to_s to_a to_i to_f inspect blank? present? presence == !=],
             TrueClass => %i[to_s & | ^ ! == != blank? present? presence], FalseClass => %i[to_s & | ^ ! == != blank? present? presence] }
    def fold(me, n, args)
      return nil if me.parts && !me.lit.is_a?(String)
      names = FOLD[me.lit.class] or return nil
      return nil unless names.include?(n.name) && !n.block && (me.type != :safe)
      return nil if me.lit.nil? && me.type != :nil
      # A pattern leaves the last match behind, which is not there when Ruby did the work while compiling.
      return nil if n.name != :match? && args.any? { _1.is_a?(Prism::RegularExpressionNode) || (!_1.is_a?(Prism::KeywordHashNode) && expr(_1).type == :regex) }
      vals = args.map { |a| a.is_a?(Prism::KeywordHashNode) ? (o = expr(a); o.lit.all? { |_, v| !v.lit.nil? || v.type == :nil } ? o.lit.transform_values(&:lit) : (return nil)) : (v = expr(a); v.lit.nil? && v.type != :nil || v.type == :safe || v.parts && !v.lit.is_a?(String) ? (return nil) : v.lit) }
      return nil if vals.any? { |x| !plain_value?(x) }
      kw = vals.last.is_a?(Hash) && args.last.is_a?(Prism::KeywordHashNode) ? vals.pop : {}
      r = begin; me.lit.public_send(n.name, *vals, **kw); rescue StandardError; return nil; end
      r = r.to_a if r.is_a?(MatchData)
      plain_value?(r) ? from_ruby(r) : nil
    end
    def plain_value?(x)
      case x
      when String, Symbol, Float, true, false, nil then !x.is_a?(ActiveSupport::SafeBuffer)
      when Integer then x.bit_length < 63
      when Regexp then true
      when Array then x.all? { plain_value?(_1) }
      when Hash then x.all? { |k, v| plain_value?(k) && plain_value?(v) }
      else false end
    end

    # ---------- what every value answers to ----------

    def typed_call(me, n, args, used)
      name = n.name
      return V.new("0", :never) if me.type == :never
      blk = -> { blk_of(n.block) }
      case name
      when :then, :yield_self then return call_block(blk.(), [me]) if n.block
      when :tap then (call_block(blk.(), [me = held(real(me))]); return me) if n.block
      when :itself then return me if args.empty?
      when :is_a?, :kind_of?, :instance_of?
        if args.size == 1 && !(me.type.is_a?(Array) && %i[class required].include?(me.type[0]))
          k = expr(args[0])
          nope("#{name}(#{args[0].slice})", n) unless k.type.is_a?(Array) && k.type[0] == :class
          return kind_test(me, k.type[1], n)
        end
      when :respond_to?
        if args.size >= 1 && (s = expr(args[0]).lit).is_a?(Symbol) || s.is_a?(String)
          return responds(me, s.to_sym, n)
        end
      when :public_send, :send, :__send__
        if args.size >= 1 && ((s = expr(args[0]).lit).is_a?(Symbol) || s.is_a?(String))
          return typed_call(me, Hashes::Rewritten.new(n, args[1..], n.block, s.to_sym), args[1..], used) || nope("`#{s}` on #{show(me.type)}", n)
        end
        nope("#{name} with a name that is worked out", n)
      when :try, :try!
        return try_call(me, n, args, used)
      when :in?
        if args.size == 1 && !(@fn.kind == :middleware)
          # A word that is known, among words that are: the answer is known too, and what hangs on it.
          if !me.parts && (me.lit.is_a?(Symbol) || me.lit.is_a?(String)) && args[0].is_a?(Prism::ArrayNode) && args[0].elements.all? { |e| e.instance_of?(Prism::SymbolNode) || e.instance_of?(Prism::StringNode) }
            return from_ruby(args[0].elements.any? { |e| e.unescaped == me.lit.to_s && e.is_a?(Prism::SymbolNode) == me.lit.is_a?(Symbol) })
          end
          me = held(real(me))
          return typed_call(expr(args[0]), Hashes::Rewritten.new(n, [given(me, n)], nil, :include?), [given(me, n)], used)
        end
      when :presence_in
        if args.size == 1
          me = held(real(me))
          hit = typed_call(expr(args[0]), Hashes::Rewritten.new(n, [given(me, n)], nil, :include?), [given(me, n)], used)
          return hold("(if #{truth(hit)} { #{coerce(me, opt(me.type)).code} } else { #{nothing(me.type)} })", opt(me.type))
        end
      when :class
        if args.empty?
          ks = ruby_kind(me.type)
          return V.new(nil, [:class, ks[0]]) if ks && ks.size == 1 && !any?(me.type)
        end
      when :to_json
        # As JSON: what `render json:` would write, as a text.
        if args.empty? && !(me.type.is_a?(Array) && %i[obj rel class].include?(me.type[0]))
          s = capture { json(me.type == :options ? me : real(me)) }
          return V.new(s.code, :str)
        end
      when :frozen? then return from_ruby(true) if %i[int float sym bool nil time date].include?(me.type)
      when :freeze, :dup, :clone, :+@ then return me if args.empty? && (%i[int float sym bool nil time date str safe range regex proc].include?(me.type) || me.type == :options && name == :freeze)
      when :instance_variable_set, :instance_eval, :instance_exec, :method, :define_singleton_method, :extend, :singleton_class
        nope("`#{name}` on an object", n) if inst?(me.type)
      end
      if !me.lit.nil? || me.type == :nil
        r = fold(me, n, args) and return r
      end
      # What core.rb takes for arithmetic but is asked of a text or a list.
      if args.size == 1 && Compiler::BINARY.include?(name) && !%i[== !=].include?(name)
        t = bare(me.type)
        if TEXTS.include?(t) && !(name == :+ ) then (r = str_call(need(me, name), n, args, used)) and return r end
        if (arr?(t) || tup?(t)) && name != :+ then (r = (tup?(t) ? tup_call(need(me, name), n, args, used) : list_call(need(me, name), n, args, used))) and return r end
      end
      return match_call(me, n, args, used) if %i[=~ !~ match].include?(name) && args.size == 1 && (%i[str safe sym regex nil].include?(bare(me.type)))
      super
    end

    def kind_test(me, k, n)
      me = settle(me)
      if any?(me.type)
        # Where every kind it may be answers alike, the answer is known, and the other branch is not one of the program.
        said = kinds_of(me.type).map { |m| (lines { kind_test(m == :nil ? V.new(".None", :nil) : V.new("x", m), k, n) }[1].lit rescue (break [nil])) }.uniq
        return from_ruby(said[0]) if said.size == 1 && [true, false].include?(said[0])
        return fan(me) { |x| kind_test(x, k, n) }
      end
      if opt?(me.type)
        inner = kind_test(V.new("x", me.type[1]), k, n)
        on_nil = k == NilClass || k == Object || k == BasicObject || k == Kernel || k == Comparable && false
        return from_ruby(on_nil) if inner.lit == on_nil
        return V.new(inner.lit ? "#{held(me).code}.is_some()" : "!#{held(me).code}.is_some()", :bool)
      end
      return from_ruby(!!(NilClass <= k)) if me.type == :nil
      return from_ruby(k == TrueClass || k == FalseClass ? nil : (TrueClass <= k)) .then { |r| r.type == :nil ? V.new(k == TrueClass ? me.code : "!#{me.code}", :bool) : r } if me.type == :bool
      ks = ruby_kind(me.type) or nope("is_a?(#{k}) of #{show(me.type)}", n)
      from_ruby(ks.all? { _1 <= k })
    end
    def responds(me, name, n)
      me = settle(me)
      return fan(me) { |x| responds(x, name, n) } if any?(me.type)
      if opt?(me.type)
        inner = responds(V.new("x", me.type[1]), name, n)
        on_nil = nil.respond_to?(name)
        return from_ruby(on_nil) if inner.lit == on_nil
        return V.new(inner.lit ? "#{held(me).code}.is_some()" : "!#{held(me).code}.is_some()", :bool)
      end
      return from_ruby(nil.respond_to?(name)) if me.type == :nil
      return from_ruby(true.respond_to?(name)) if me.type == :bool
      ks = ruby_kind(me.type) or nope("respond_to?(:#{name}) of #{show(me.type)}", n)
      # What a record answers to depends on its columns; the app has run, so Ruby knows.
      from_ruby(ks.all? { |k| k.public_method_defined?(name) || column_method?(k, name) })
    end
    # The readers and questions Active Record makes of a table's columns once it has a database, which it has not at the build.
    def column_method?(k, name)
      return false unless k.is_a?(Class) && k < ActiveRecord::Base && !k.abstract_class?
      known = @app.columns(k.name).map(&:name) - k.ignored_columns
      known.include?(name.to_s) || known.include?(name.to_s.sub(/(?:=|\?|_was|_changed\?|_change|_will_change!|_before_type_cast|_came_from_user\?|_for_database|_in_database|_previously_changed\?|_previously_was|_previous_change|_before_last_save)\z/, "")) || known.include?(name.to_s[/\A(?:saved_change_to|will_save_change_to|restore|clear)_(\w+?)[?!]?\z/, 1])
    end
    # `x.try(:name)`: nothing for nil, and nothing when the value does not answer to the name.
    def try_call(me, n, args, used)
      me = settle(me)
      return NIL if me.type == :nil
      if args.empty? && n.block
        return safe_block(me) { |x| call_block(blk_of(n.block), [x]) }
      end
      s = args[0] && expr(args[0]).lit
      nope("try with a name that is worked out", n) unless s.is_a?(Symbol) || s.is_a?(String)
      call = Hashes::Rewritten.new(n, args[1..], n.block, s.to_sym)
      safe_block(me) do |x|
        r = responds(x, s.to_sym, n)
        nope("try(:#{s}) on #{show(x.type)}, which may or may not answer to it", n) if r.lit.nil?
        next NIL unless r.lit || n.name == :try!
        typed_call(x, call, args[1..], used) || nope("`#{s}` on #{show(x.type)}", n)
      end
    end
    def safe_block(me)
      return fan(me) { |x| x.type == :nil ? NIL : yield(x) } if any?(me.type)
      return yield(me) unless opt?(me.type)
      me = held(me)
      t = tmp
      code, v = lines { @fn.depth += 1; r = real(yield(V.new(t, me.type[1]))); @fn.depth -= 1; r }
      r = opt(v.type)
      return NIL if v.type == :nil && code.empty?
      out = tmp
      emit "let #{out}: #{blood(r)} = #{zero(r)}" unless r == :nil
      emit "if #{me.code} is .Some(#{t}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, r).code}" unless r == :nil || v.type == :never
      emit "}"
      r == :nil ? NIL : V.new(out, r)
    end

    def free_call(n, args, used)
      if n.receiver.nil?
        case n.name
        when :raise then return raise_now(n, args)
        when :format, :sprintf then return formatted(expr(args[0]), args[1..], n) if args.any?
        when :Integer, :Float, :String, :Array
          # Integer(x, exception: false): nothing where it is no number.
          # (Integer(x, 10, exception: false) as well: in base ten a plain number reads the same, and what Ruby reads
          # in a way of its own, a 0 in front among them, is Rails' in either form.)
          if (args.size == 2 || (args.size == 3 && n.name == :Integer && args[1].is_a?(Prism::IntegerNode) && args[1].value == 10)) && %i[Integer Float].include?(n.name) && args[-1].is_a?(Prism::KeywordHashNode) && args[-1].elements.size == 1 && (q = expr(args[-1]).lit).is_a?(Hash) && q[:exception]&.lit == false
            v = settle(expr(args[0]))
            return NIL if v.type == :nil
            own = n.name == :Integer ? :int : :float
            return opt?(v.type) ? v : V.new("Option.Some(#{v.code})", opt(own)) if bare(v.type) == own
            nope("#{n.name}(#{show(v.type)}, exception: false)", n) unless %i[str safe].include?(bare(v.type))
            read = ->(x) { "cx.rt.#{own == :int ? "whole" : "float"}_strict(#{x})?" }
            return hold(opt?(v.type) ? "(match #{v.code} { .Some(x) => #{read.("x")}, .None => .None })" : read.(v.code), opt(own))
          end
          v = settle(expr(args[0])) if args.size == 1
          case v && [n.name, bare(v.type)]
          when [:String, :str], [:Integer, :int], [:Float, :float] then return v unless opt?(v.type)
          when [:String, :int], [:String, :sym], [:String, :float] then return V.new(nil, :str, nil, [v]) unless opt?(v.type)
          when [:Integer, :str]
            unless opt?(v.type)
              r = held(hold("cx.rt.whole_strict(#{v.code})?", [:opt, :int]))
              emit "if !#{r.code}.is_some() { fail cx.rt.raise(.Argument, \"invalid value for Integer()\") }"
              return need(r, :Integer)
            end
          end
          return array_of(v, n) if n.name == :Array && v
        when :respond_to?
          # Of the controller or module itself: Ruby knows, since the app has run.
          if @fn.me.nil? && args.size.between?(1, 2) && (s = expr(args[0]).lit).is_a?(Symbol) && !own_method?(:respond_to?)
            k = %i[controller view].include?(@fn.kind) ? (note(:answers, s); Object.const_get(@fn.raw_cls)) : @fn.mod
            all = args[1] && expr(args[1]).lit
            return from_ruby(@fn.kind == :module ? k.respond_to?(s, !!all) : (k.method_defined?(s) || column_method?(k, s) || (!!all && k.private_method_defined?(s)))) if k.is_a?(Module) && @fn.kind != :view
            # A page answers to its helpers and to what its controller hands it as helpers.
            if @fn.kind == :view && k.respond_to?(:_helpers)
              return from_ruby(k._helpers.method_defined?(s) || ActionView::Base.method_defined?(s) || (!!all && (k._helpers.private_method_defined?(s) || ActionView::Base.private_method_defined?(s))))
            end
          end
        when :try
          # try(:name) of the page or controller itself: the method if it is there, nothing if not.
          if @fn.me.nil? && args.size >= 1 && (s = expr(args[0]).lit).is_a?(Symbol) && !own_method?(:try)
            k = %i[controller view].include?(@fn.kind) ? (note(:answers, s); Object.const_get(@fn.raw_cls)) : nil
            there = k && (@fn.kind == :view ? (k._helpers.public_method_defined?(s) || ActionView::Base.public_method_defined?(s)) : k.public_method_defined?(s))
            return NIL if k && !there
            return free_call(Hashes::Rewritten.new(n, args[1..], n.block, s), args[1..], used) || nope("`#{s}`", n) if k
          end
        when :freeze, :dup, :itself, :then, :tap, :is_a?, :kind_of?, :public_send, :send, :instance_of?, :class, :frozen?, :presence, :present?, :blank?, :in?, :nil?
          me = @fn.me || (@fn.kind == :module ? V.new(nil, [:class, @fn.mod]) : nil)
          if me && !(args.empty? && @fn.vars.key?(n.name)) && !own_method?(n.name)
            return nil_query(me) if n.name == :nil?
            return typed_call(me, n, args, used)
          end
        when :puts, :print, :p, :pp, :warn then nope("`#{n.name}`: nothing is printed by compiled code", n)
        when :catch, :throw, :binding, :eval, :instance_eval, :class_eval, :define_method, :method_missing, :require, :load, :sleep, :fork, :system, :exit, :abort, :at_exit, :callcc
          nope("`#{n.name}`", n) unless own_method?(n.name)
        when :__method__ then return from_ruby(@fn.key[2].is_a?(Integer) ? nil : nil) if false
        end
      end
      super
    end
    def own_method?(name)
      k = @fn.kind == :controller ? @fn.cls : @fn.mod
      k && !!@app.find_def(k, name, singleton: @fn.kind == :module)
    rescue StandardError
      false
    end

    # ---------- assignment ----------

    def set_local(name, v, at) = on_local_variable_write_node(Write.new(name, given(v, at), at.location))
    # Any place a value can be put: a name, an instance variable, `x.y`, `x[k]`, or names in brackets.
    def assign_to(target, v, at)
      case target
      when Prism::LocalVariableTargetNode then set_local(target.name, v, at)
      when Prism::InstanceVariableTargetNode then on_instance_variable_write_node(Write.new(target.name, given(v, at), at.location))
      when Prism::CallTargetNode
        me = expr(target.receiver)
        typed_call(me, Hashes::Rewritten.new(target, [given(v, at)], nil, target.name), [given(v, at)], false) || nope("`#{target.name}` on #{show(me.type)}", target)
      when Prism::IndexTargetNode
        me = expr(target.receiver)
        as = [*(target.arguments&.arguments || []), given(v, at)]
        typed_call(me, Hashes::Rewritten.new(target, as, nil, :[]=), as, false) || nope("`[]=` on #{show(me.type)}", target)
      when Prism::MultiTargetNode
        vs = spread(v, target.lefts.size + target.rights.size, !target.rest.nil?)
        many_to(target.lefts, target.rest, target.rights, vs, at)
      else nope("an assignment to #{target.slice}", target) end
    end
    def many_to(lefts, rest, rights, vs, at)
      vs = vs.map { |x| static?(x) ? x : held(real(x)) }
      lefts.each { |l| assign_to(l, vs.shift || NIL, at) }
      back = rights.any? ? vs.pop([rights.size, vs.size].min) : []
      assign_to(rest.expression, list_of(vs), at) if rest.is_a?(Prism::SplatNode) && rest.expression
      rights.each { |r| assign_to(r, back.shift || NIL, at) }
    end
    def on_multi_write_node(n)
      # Every value on the right is taken before any name on the left is given one: `a, b = b, a`.
      v = n.value.is_a?(Prism::ArrayNode) && n.value.elements.none?(Prism::SplatNode) ? list_of(n.value.elements.map { |e| x = expr(e); static?(x) ? x : (x = real(x); hold(x.code, x.type)) }) : expr(n.value)
      v = held(real(v)) unless v.parts
      # `a, b, = list`: the comma at the end only says that the list is taken apart.
      more = n.rest unless n.rest.is_a?(Prism::ImplicitRestNode)
      # Of a list that may be nil, nil gives nothing to any name.
      if more && !v.parts && opt?(v.type) && arr?(v.type[1]) && v.type[1][1] != :nil
        t = v.type[1]
        v = hold("(match #{v.code} { .Some(x) => x, .None => #{arrays(t[1])}_new([]) })", t)
      end
      # first, *rest = a list made when the program runs: the first ones by their places, the rest as a new list.
      if more && !v.parts && arr?(v.type) && v.type[1] != :nil
        firsts = n.lefts.each_index.map { |i| index_of(v, from_ruby(i)) }
        t = v.type[1]
        tail = hold("#{arrays(t)}_new([])", v.type)
        i = tmp
        np, nq = n.lefts.size, n.rights.size
        # The names after the rest take the last things; where there are too few for them all, they are given what
        # is there in its order and the rest is empty.
        to = len(v)
        lasts = []
        if nq.positive?
          size, from = tmp, tmp
          emit "let #{size}: u64 = #{len(v)}"
          emit "let #{from}: u64 = if #{size} >= #{np + nq}u64 { #{size} - #{nq}u64 } else { #{np}u64 }"
          lasts = n.rights.each_index.map { |j| index_of(v, V.new("(#{from} + #{j}u64).to_i64()", :int)) }
          to = from
        end
        emit "for #{i} in #{np}u64..std.num.max(#{to}, #{np}u64) { let x = #{at(v, i)}\n#{slot(arrays(t), tail)}.push(x) }"
        n.lefts.each_with_index { |l, k| assign_to(l, firsts[k], n) }
        assign_to(n.rest.expression, tail, n) if n.rest.is_a?(Prism::SplatNode) && n.rest.expression
        n.rights.each_with_index { |r, k| assign_to(r, lasts[k], n) }
        return v
      end
      vs = spread(v, n.lefts.size + n.rights.size, !more.nil?)
      many_to(n.lefts, more, n.rights, vs, n)
      v
    end

    # `a ||= b`, `a &&= b` and `a += b` for names.
    def on_local_variable_or_write_node(n) = or_and(n, @fn.vars[n.name] || NIL, false) { |v| set_local(n.name, v, n) }
    def on_local_variable_and_write_node(n) = or_and(n, @fn.vars[n.name] || NIL, true) { |v| set_local(n.name, v, n) }
    def on_instance_variable_and_write_node(n) = or_and(n, on_instance_variable_read_node(n), true) { |v| on_instance_variable_write_node(Write.new(n.name, given(v, n), n.location)) }
    def on_instance_variable_operator_write_node(n)
      v = binary(on_instance_variable_read_node(n), n.binary_operator, expr(n.value), n)
      on_instance_variable_write_node(Write.new(n.name, given(v, n), n.location))
    end
    def or_and(n, now, both)
      now = settle(now)
      return (both ? now : yield(expr(n.value))) if now.type == :nil
      nope("`#{n.slice[0, 40]}` on #{show(now.type)}", n) if static?(now)
      now = held(now)
      c = truth(now)
      @fn.depth += 1
      code, v = lines { r = yield(expr(n.value)); real(r) }
      @fn.depth -= 1
      return now if c == (both ? "false" : "true")
      # What it holds afterwards: its own value, or the new one.
      t = join(both ? now.type : (opt?(now.type) && now.type[1] != :bool ? now.type[1] : now.type), v.type)
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}"
      emit "if #{both ? c : "!(#{c})"} {"
      @fn.lines.concat(code)
      emit "#{r} = #{coerce(v, t).code}" unless v.type == :never
      emit "} else {"
      if !both && opt?(now.type) && now.type[1] != :bool then there_as(now, t, r)
      else emit "#{r} = #{coerce(now, t).code}" end
      emit "}"
      V.new(r, t)
    end
    # `x[k] ||= v`, `x[k] += v`, `x.y ||= v`, `x.y += v`: the place is read, then written.
    def on_index_or_write_node(n) = index_write(n) { |now, set| or_and(n, now, false) { |v| set.(v) } }
    def on_index_and_write_node(n) = index_write(n) { |now, set| or_and(n, now, true) { |v| set.(v) } }
    def on_index_operator_write_node(n) = index_write(n) { |now, set| set.(binary(now, n.binary_operator, expr(n.value), n)) }
    def index_write(n)
      inside = n.receiver
      inside = inside.body.body[0] while inside.is_a?(Prism::ParenthesesNode) && inside.body.is_a?(Prism::StatementsNode) && inside.body.body.size == 1
      was = expr(inside)
      me = held(real(was))
      me.root ||= was.root
      keys = (n.arguments&.arguments || []).map { |a| x = expr(a); given([String, Symbol, Integer].any? { x.lit.is_a?(_1) } && !x.parts ? x : held(real(x)), n) }
      now = typed_call(me, Hashes::Rewritten.new(n, keys, nil, :[]), keys, true) || nope("`[]` on #{show(me.type)}", n)
      yield settle(now), ->(v) { v = held(real(v)); as = [*keys, given(v, n)]; typed_call(me, Hashes::Rewritten.new(n, as, nil, :[]=), as, false) || nope("`[]=` on #{show(me.type)}", n); v }
    end
    def on_call_or_write_node(n)
      me = expr(n.receiver)
      return super if me.type.is_a?(Array) && %i[class obj].include?(me.type[0])
      call_write(n, me) { |now, set| or_and(n, now, false) { |v| set.(v) } }
    end
    def on_call_and_write_node(n) = call_write(n, expr(n.receiver)) { |now, set| or_and(n, now, true) { |v| set.(v) } }
    def on_call_operator_write_node(n) = call_write(n, expr(n.receiver)) { |now, set| set.(binary(now, n.binary_operator, expr(n.value), n)) }
    def call_write(n, me)
      me = held(real(me))
      now = typed_call(me, Hashes::Rewritten.new(n, [], nil, n.read_name), [], true) || nope("`#{n.read_name}` on #{show(me.type)}", n)
      yield settle(now), ->(v) { v = held(real(v)); as = [given(v, n)]; typed_call(me, Hashes::Rewritten.new(n, as, nil, n.write_name), as, false) || nope("`#{n.write_name}` on #{show(me.type)}", n); v }
    end
    def on_local_variable_operator_write_node(n)
      now = @fn.vars[n.name] || NIL
      v = binary(now, n.binary_operator, expr(n.value), n)
      set_local(n.name, v, n)
    end

    # ---------- case ----------

    def on_case_node(n, used: true)
      subject = n.predicate && held(real(expr(n.predicate)))
      chain = ->(i) do
        w = n.conditions[i]
        next (n.else_clause ? body(n.else_clause.statements) : NIL) unless w
        nope("case ... in", w) unless w.is_a?(Prism::WhenNode)
        # What is known while compiling decides here, so that a branch for another kind of value is never compiled.
        test = -> do
          ask = ->(c) { subject ? truth(case_test(c, subject, n)) : truth(settle(expr(c))) }
          first, *more = w.conditions
          cs = [ask.(first)]
          # The next one is asked only where those before it were not so: what a pattern matched ($1) is of the one
          # that did.
          more.each do |c|
            next if cs.include?("true")
            code, t = lines { @fn.depth += 1; x = ask.(c); @fn.depth -= 1; x }
            next cs << t if code.empty?
            so = tmp
            emit "let #{so} = #{cs.reject { _1 == "false" }.map { "(#{_1})" }.join(" || ").then { _1.empty? ? "false" : _1 }}"
            emit "if !#{so} {"
            @fn.lines.concat(code)
            emit "#{so} = #{t}"
            emit "}"
            cs = [so]
          end
          next "true" if cs.include?("true")
          cs = cs.reject { _1 == "false" }
          cs.empty? ? "false" : cs.map { "(#{_1})" }.join(" || ")
        end
        only = subject && n.predicate.is_a?(Prism::LocalVariableReadNode) ? w.conditions.map { |c| x = (@app.const(c.slice.delete_prefix("::"), @fn.mod) if c.is_a?(Prism::ConstantReadNode) || c.is_a?(Prism::ConstantPathNode)); x if x.is_a?(Module) } : [nil]
        yes = only.all? ? Thunk.new(-> { narrowed(n.predicate.name, only, n) { body(w.statements) } }, n.location) : w.statements
        branch(test, yes, Thunk.new(-> { chain.(i + 1) }, n.location), used)
      end
      chain.(0)
    end
    # `case hash in { kind: "hls", provider: "dam", provider_id: String => id } then … else … end`: a hash of the
    # program with words for keys, matched against patterns that name keys with a text written out, one of several
    # such texts, or `String => name`. A pattern holds where the hash has every key it names and each fits; the hash
    # may have more. Any other shape of pattern is Rails'; so is a match with no else (Ruby raises there).
    def on_case_match_node(n, used: true)
      h = held(real(expr(n.predicate)))
      # (nil fits no pattern of a hash: the else is taken)
      there = "true"
      if opt?(h.type) && hash?(h.type[1])
        inner, has = tmp, tmp
        emit "let #{inner}: #{blood(h.type[1])} = #{zero(h.type[1])}"
        emit "let #{has} = false"
        emit "if #{h.code} is .Some(x) { #{inner} = x\n#{has} = true }"
        h, there = V.new(inner, h.type[1]), has
      end
      nope("`case … in` of #{show(h.type)[0, 60]}", n) unless hash?(h.type) && h.type[1] == :sym && !void?(h.type[2])
      words = ->(p) { p.is_a?(Prism::StringNode) ? [p.unescaped] : p.is_a?(Prism::AlternationPatternNode) ? (a, b = words.(p.left), words.(p.right); a && b ? a + b : nil) : nil }
      named = ->(p) { p.is_a?(Prism::CapturePatternNode) && p.value.is_a?(Prism::ConstantReadNode) && p.value.name == :String && p.target.is_a?(Prism::LocalVariableTargetNode) }
      n.conditions.each do |c|
        pt = c.pattern
        fits = pt.is_a?(Prism::HashPatternNode) && pt.constant.nil? && pt.rest.nil? && pt.elements.any? &&
               pt.elements.all? { |e| e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) && (words.(e.value) || named.(e.value)) }
        nope("`in #{pt.slice[0, 60]}`: a pattern of this shape", c) unless fits
      end
      nope("`case … in` with no else", n) unless n.else_clause
      chain = lambda do |i|
        c = n.conditions[i] or next body(n.else_clause.statements)
        test = lambda do
          ok = tmp
          emit "let #{ok} = #{there}"
          c.pattern.elements.each do |e|
            at = hold(hash_at(h, from_ruby(e.key.unescaped.to_sym)), :int)
            emit "if #{ok} {"
            emit "if #{at.code} < 0 { #{ok} = false } else {"
            val = V.new("#{hvals(h)}[#{at.code}.to_u64()]", h.type[2])
            if (ws = words.(e.value))
              emit "if !(#{ws.map { |w| equal(val, from_ruby(w), false).code }.join(" || ")}) { #{ok} = false }"
            else
              is = kind_test(val, String, n)
              emit "if !(#{is.lit.nil? ? is.code : is.lit}) { #{ok} = false } else {"
              text = coerce(held(val), :str, n)
              to = var(e.value.target.name, :str)
              emit "#{to.code} = #{text.code}"
              emit "}"
            end
            emit "}"
            emit "}"
          end
          ok
        end
        branch(test, c.statements, Thunk.new(-> { chain.(i + 1) }, n.location), used)
      end
      chain.(0)
    end
    # Where a variable is known to be of these classes, it is of a narrower kind.
    def narrowed(name, classes, n)
      v = @fn.vars[name]
      ks = v && any?(v.type) ? kinds_of(v.type) : v && opt?(v.type) ? [v.type[1], :nil] : []
      fit = ks.select { |t| classes.any? { |c| kind_test(V.new("x", t), c, n).lit == true } }
      return yield if fit.empty? || fit.size == ks.size || fit == [:nil]
      # Several kinds of hash, of list or of number that all are one class: each stays what it is, and is the very thing
      # and no copy of it, so that what is put into it here is in it afterwards.
      t = fit.size == 1 ? fit[0] : (fit - %i[str safe]).empty? ? :str : any?(v.type) ? [:any, fit.sort_by(&:inspect)] : fit.reduce { |a, b| join(a, b) }
      x = if any?(v.type) && any?(t) then hold(v.code, t)
          elsif opt?(v.type)
            y = tmp
            emit "let .Some(#{y}) = #{v.code} else { fail cx.rt.elsewhere(\"a value that is nil after all\") }"
            V.new(y, t)
          else hold(coerce(v, t, n).code, t) end
      scope({ name => x }, anew: false) { yield }
    end
    def on_if_node(n, used: true)
      c = n.predicate
      return super unless c.is_a?(Prism::CallNode) && %i[is_a? kind_of? instance_of?].include?(c.name) && c.receiver.is_a?(Prism::LocalVariableReadNode) && c.arguments&.arguments&.size == 1 && n.statements
      k = @app.const(c.arguments.arguments[0].slice.delete_prefix("::"), @fn.mod)
      return super unless k.is_a?(Module)
      yes = Thunk.new(-> { narrowed(c.receiver.name, [k], n) { body(n.statements) } }, n.location)
      branch(-> { truth(expr(c)) }, yes, n.subsequent.is_a?(Prism::ElseNode) ? n.subsequent.statements : n.subsequent, used)
    end
    # `pattern === subject`, as `when` asks.
    def case_test(c, subject, n)
      if c.is_a?(Prism::SplatNode)
        list = expr(c.expression)
        return typed_call(list, Hashes::Rewritten.new(n, [given(subject, n)], nil, :include?), [given(subject, n)], true) || nope("when *#{c.expression.slice}", c)
      end
      p = expr(c)
      case p.type
      when :range then typed_call(p, Hashes::Rewritten.new(n, [given(subject, n)], nil, :cover?), [given(subject, n)], true)
      when :regex then %i[str safe sym].include?(bare(subject.type)) || any?(subject.type) ? match_test(subject, p, n) : from_ruby(false)
      when :proc then call_block(p.lit, [subject])
      else
        return kind_test(subject, p.type[1], n) if p.type.is_a?(Array) && p.type[0] == :class
        equal(p, subject, false)
      end
    end

    # ---------- errors ----------

    # Every class of error the compiled code may raise by its own `raise`, with a number.
    def error_id(k)
      @errors ||= {}
      return @errors[k] if @errors.key?(k)
      @changed = true
      @errors[k] = @errors.size + 1
    end
    BUILT_IN = Compiler::RAISED.invert
    def raise_now(n, args)
      if args.empty?
        e = @fn.rescued or nope("raise with nothing to raise again", n)
        emit "cx.rt.err = #{e[:err]}"
        emit "cx.rt.app_err = #{e[:app]}"
        emit "cx.rt.err_msg = cx.rt.owned(#{e[:msg]})"
        emit "if true { fail rt.Raise {} }"
        return V.new("0", :never)
      end
      vals, = arguments(args)
      first = vals[0]
      k, msg = if first.type == :exception then first.lit
               elsif first.type.is_a?(Array) && first.type[0] == :class && first.type[1].is_a?(Class) && first.type[1] <= Exception then [first.type[1], vals[1] ? settle(vals[1]) : from_ruby(first.type[1].name)]
               elsif %i[str safe].include?(first.type) then [RuntimeError, settle(first)]
               elsif first.type == :caught then return raise_now(n, [])
               else nope("raise of #{show(first.type)}", n) end
      nope("raise of #{k} with a message that is #{show(msg.type)}", n) unless %i[str safe sym].include?(msg.type)
      nope("raise of #{k}, which is not an ordinary error", n) unless k <= StandardError
      nope("raise of #{k}, which has an initialize or message of its own", n) if %i[initialize message to_s full_message].any? { |m| (f = k.instance_method(m).source_location&.first) && !f.start_with?("<") && !@app.framework?(f) && !f.include?("/lib/ruby/") }
      err = BUILT_IN[k.name]
      emit "cx.rt.app_err = #{error_id(k)}"
      emit "if true { fail cx.rt.raise(.#{err || "Error"}, cx.rt.owned(#{msg.code})) }"
      V.new("0", :never)
    end

    def on_begin_node(n)
      return super unless n.rescue_clause || n.ensure_clause || n.else_clause
      return ensured(n) if n.ensure_clause
      tries = retries(n)
      return super unless rescue_mine?(n) || tries.any?
      nope("else after rescue", n) if n.else_clause
      @fn.depth += 1
      a, x = lines { real(body(n.statements)) }
      # Nothing in it can fail: there is nothing to catch, and Blood refuses a catch that nothing reaches.
      unless a.any? { _1.match?(/\)\?(?!\?)|\bfail /) }
        @fn.depth -= 1
        @fn.lines.concat(a)
        return x
      end
      arms = []
      c = n.rescue_clause
      msg = tmp
      while c
        kinds = c.exceptions.empty? ? [StandardError] : c.exceptions.flat_map { |e| rescued(e, c) }
        test = -> do
          errs = Compiler::RAISED.select { |_, k| kinds.any? { Object.const_get(k) <= _1 } }.keys.map { "cx.rt.err is .#{_1}" }
          apps = (@errors || {}).select { |k, _| kinds.any? { |want| k <= want } }.values.map { "cx.rt.app_err == #{_1}" }
          (apps.any? ? [*errs.map { "(#{_1} && cx.rt.app_err == 0)" }, *apps] : errs) + far_tests(kinds, msg)
        end
        # The error a rescue names is still there after the rescue in Ruby; here the name only lives inside it, so a
        # read of it further on would find nothing: that is Rails' to run.
        if c.reference && @fn.def_node
          named = target_name(c.reference)
          later = false
          # (a block or a lambda with a name of its own spelled the same, and another rescue that names its error so,
          # have their own; and what is read after the name was given something else in the same run of statements
          # is that something else)
          look = lambda do |x, again|
            next if (x.is_a?(Prism::BlockNode) || x.is_a?(Prism::LambdaNode)) && x.locals.include?(named) && !(x.location.start_offset <= c.location.start_offset && c.location.end_offset <= x.location.end_offset)
            next if x.is_a?(Prism::DefNode) && !x.equal?(@fn.def_node)
            if x.is_a?(Prism::RescueNode) && !x.equal?(c) && x.reference.is_a?(Prism::LocalVariableTargetNode) && x.reference.name == named
              look[x.subsequent, again] if x.subsequent
              next
            end
            later = true if !again && x.is_a?(Prism::LocalVariableReadNode) && x.name == named && x.location.start_offset > c.location.end_offset
            if x.is_a?(Prism::StatementsNode)
              x.body.each do |st|
                look[st, again]
                again = true if st.is_a?(Prism::LocalVariableWriteNode) && st.name == named && st.location.start_offset > c.location.end_offset
              end
            else
              x.compact_child_nodes.each { look[_1, again] }
            end
          end
          look[@fn.def_node, false]
          nope("the error a rescue names (#{named}), read outside the rescue", c) if later
        end
        was = @fn.rescued
        @fn.rescued = { err: "e#{msg}", app: "a#{msg}", msg: }
        again_was, @again = @again, (tries.any? ? [again ||= tmp, tries] : nil)
        code, y = lines do
          scope(c.reference ? { target_name(c.reference) => V.new(msg, :caught, kinds) } : {}) { or_rails(c.statements) { real(body(c.statements)) } }
        end
        @again = again_was
        @fn.rescued = was
        arms << [test.(), code, y]
        c = c.subsequent
      end
      @fn.depth -= 1
      t = [x, *arms.map { _1[2] }].map(&:type).reduce { |p, q| join(p, q) }
      r = nil
      unless t.nil? || %i[nil never].include?(t)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
      end
      # `retry` in a rescue: what stands between begin and rescue is gone through again, for as long as a rescue says so.
      if again
        emit "let #{again} = true"
        emit "while #{again} {"
        emit "#{again} = false"
      end
      emit "try {"
      @fn.lines.concat(a)
      emit "#{r} = #{coerce(x, t).code}" if r && x.type != :never
      emit "} catch { rt.Raise { .. } => {"
      emit "let e#{msg} = cx.rt.err"
      emit "let a#{msg} = cx.rt.app_err"
      emit "let #{msg} = cx.rt.str(cx.rt.err_msg.clone())"
      first = true
      arms.each do |tests, code, y|
        next if tests.empty?
        emit "#{"} else " unless first}if cx.rt.jump == 0 && (#{tests.join(" || ")}) {"
        emit "cx.rt.err = .None"
        emit "cx.rt.app_err = 0"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(y, t).code}" if r && y.type != :never
        first = false
      end
      emit(first ? "if true { fail rt.Raise {} }" : "} else { fail rt.Raise {} }")
      emit "} }"
      emit "}" if again
      r ? V.new(r, t) : t == :never ? V.new("0", :never) : NIL
    end
    # The `retry`s of a begin's own rescues: those that stand in no block or loop of their own, which would be what a
    # jump back here goes round instead.
    def retries(n)
      found = []
      look = lambda do |x|
        next if x.nil? || x.is_a?(Prism::BlockNode) || x.is_a?(Prism::LambdaNode) || x.is_a?(Prism::DefNode) || x.is_a?(Prism::WhileNode) || x.is_a?(Prism::UntilNode) || x.is_a?(Prism::ForNode) || (x.is_a?(Prism::BeginNode) && x.rescue_clause)
        found << x if x.is_a?(Prism::RetryNode)
        x.compact_child_nodes.each(&look)
      end
      c = n.rescue_clause
      while c
        look[c.statements]
        c = c.subsequent
      end
      found
    end
    def on_retry_node(n)
      flag, mine = @again
      nope("`retry` inside a block or a loop of the rescue", n) unless flag && mine.any? { _1.equal?(n) }
      emit "if true { #{flag} = true\ncontinue }"
      V.new("0", :never)
    end
    # Errors that come from outside compiled code and a rescue of these classes takes (names.rb: a call the app's Ruby makes).
    def far_tests(_kinds, _msg) = []
    def target_name(ref) = ref.is_a?(Prism::LocalVariableTargetNode) ? ref.name : nope("rescue => #{ref.slice}", ref)
    # Whether a rescue needs what this file adds: the error by name, or errors the app raises itself.
    def rescue_mine?(n)
      return false if @fn.kind == :middleware
      c = n.rescue_clause
      while c
        return true if c.reference || (@errors || {}).any? || c.exceptions.any? { |e| e = e.expression if e.is_a?(Prism::SplatNode) && e.expression; !e.is_a?(Prism::ConstantReadNode) && !e.is_a?(Prism::ConstantPathNode) }
        c = c.subsequent
      end
      uses_raise?(n)
    end
    def uses_raise?(n) = (n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == :raise) || n.compact_child_nodes.any? { uses_raise?(_1) }
    # An error that was caught. Its message is known for errors the app raised itself; for one that came from
    # compiled code the wording may not be Ruby's, so then Rails answers.
    def caught_call(me, n, args, _used)
      own = -> { emit "if a#{me.code} == 0 { fail cx.rt.elsewhere(\"the message of an error that compiled code raised\") }" }
      case n.name
      when :message, :to_s then own.(); V.new(me.code, :str)
      when :full_message, :backtrace, :backtrace_locations, :cause, :detailed_message then nope("`#{n.name}` of an error", n)
      when :class
        ks = (@errors || {}).select { |k, _| me.lit.any? { |want| k <= want } }
        own.()
        # Only compiled code can have raised it, and that went to Rails just above.
        if ks.empty?
          emit "if true { fail cx.rt.elsewhere(\"the class of an error that compiled code raised\") }"
          return V.new(nil, [:class, me.lit.first])
        end
        return V.new(nil, [:class, ks.keys[0]]) if ks.size == 1
        V.new("a#{me.code}", :caught_class, ks)
      when :is_a?, :kind_of?
        k = expr(args[0]).type[1]
        ks = (@errors || {}).select { |c, _| me.lit.any? { |want| c <= want } }
        own.()
        V.new(ks.select { |c, _| c <= k }.then { |hit| hit.empty? ? "false" : "(#{hit.values.map { "a#{me.code} == #{_1}" }.join(" || ")})" }, :bool)
      end
    end

    # The class of an error that was caught, when it may be one of several: known by its number.
    def caught_class_call(me, n, args, _used)
      case n.name
      when :name, :to_s then me.lit.empty? ? from_ruby("") : hold("(match #{me.code} { #{me.lit.map { |k, i| "#{i} => #{text(k.name)}" }.join(", ")}, _ => #{text("")} })", :str)
      when :==, :<= then (k = expr(args[0]).type[1]; V.new("(#{me.lit.select { |c, _| n.name == :== ? c == k : c <= k }.values.map { "#{me.code} == #{_1}" }.join(" || ").then { _1.empty? ? "false" : _1 }})", :bool))
      end
    end
    # begin ... ensure ... end: the last part runs whichever way the first is left.
    def ensured(n)
      to = landing
      kept = [@fn.ret, @fn.nxt, @fn.brk, @fn.depth]
      ensured_in(n, to)
    rescue StandardError
      @fn.ret, @fn.nxt, @fn.brk, @fn.depth = kept
      raise
    end
    def ensured_in(n, to)
      inner = n.rescue_clause ? BeginLike.new(n) : n.statements
      was = [@fn.ret, @fn.nxt, @fn.brk]
      # Leaving by return, next or break is caught here first, the ensure runs, and then it goes on its way.
      outs = { ret: (@fn.ret || :real), nxt: @fn.nxt, brk: @fn.brk }
      left = {}
      catch_ = ->(kind) { outs[kind] && (left[kind] ||= landing) }
      @fn.ret = catch_.(:ret)
      @fn.nxt = catch_.(:nxt) if outs[:nxt]
      @fn.brk = catch_.(:brk) if outs[:brk]
      @fn.depth += 1
      code, v = lines { real(inner.is_a?(BeginLike) ? rescued_only(n) : body(inner)) }
      @fn.ret, @fn.nxt, @fn.brk = was
      fin, = lines { stmt_list(n.ensure_clause.statements) }
      @fn.depth -= 1
      used = left.select { |_, l| l.vals.any? }
      fails = code.any? { _1.match?(/\)\?(?!\?)|\bfail /) }
      t = v.type
      r = nil
      unless %i[nil never].include?(t)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
      end
      marks = used.to_h { |kind, l| [kind, [tmp, tmp]] }
      used.each do |kind, l|
        lt = l.vals.map(&:type).reduce { |a, b| join(a, b) }
        emit "let #{marks[kind][0]} = false"
        emit "let #{marks[kind][1]}: #{blood(lt)} = #{zero(lt)}" unless %i[nil never].include?(lt)
        mark = "\u0001#{l.id}."
        code = code.flat_map do |line|
          next [line] unless line.start_with?(mark)
          x = l.vals[line[mark.size..].to_i]
          next ["#{marks[kind][0]} = true"] if %i[nil never].include?(lt) || x.type == :never
          more, fit = lines { coerce(x, lt) }
          [*more, "#{marks[kind][0]} = true", "#{marks[kind][1]} = #{fit.code}"]
        end
      end
      if fails
        failed = tmp
        emit "let #{failed} = false"
        emit "try {"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(v, t).code}" if r
        emit "} catch { rt.Raise { .. } => { #{failed} = true } }"
        # What was on its way is put aside while the ensure runs, and goes on afterwards.
        emit "let j#{failed} = cx.rt.jump"
        emit "let e#{failed} = cx.rt.err"
        emit "let a#{failed} = cx.rt.app_err"
        emit "let m#{failed} = cx.rt.err_msg.clone()"
        emit "cx.rt.jump = 0"
        emit "cx.rt.err = .None"
        @fn.lines.concat(fin)
        emit "if #{failed} {"
        used.each do |kind, l|
          lt = l.vals.map(&:type).reduce { |a, b| join(a, b) }
          emit "if j#{failed} == #{l.id} {"
          go_on(kind, outs[kind], %i[nil never].include?(lt) ? NIL : V.new(marks[kind][1], lt))
          emit "}"
        end
        emit "cx.rt.jump = j#{failed}"
        emit "cx.rt.err = e#{failed}"
        emit "cx.rt.app_err = a#{failed}"
        emit "cx.rt.err_msg = m#{failed}"
        emit "fail rt.Raise {}"
        emit "}"
      else
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(v, t).code}" if r
        @fn.lines.concat(fin)
      end
      _ = to
      r ? V.new(r, t) : t == :never ? V.new("0", :never) : NIL
    end
    BeginLike = Struct.new(:node)
    def rescued_only(n)
      on_begin_node(Begun.new(n.statements, n.rescue_clause, nil, n.else_clause, n.location))
    end
    def go_on(kind, to, v)
      if to == :real then give_real(v)
      elsif kind == :ret || to.is_a?(Landing) then leave(to, v) end
    end
    def give_real(v)
      was, @fn.ret = @fn.ret, nil
      give(v)
    ensure
      @fn.ret = was
    end

    # ---------- formats ----------

    # format("%05d %s", a, b) and "..." % [a, b], for a format the source spells out.
    def formatted(f, args, n)
      text = f.lit.is_a?(String) ? f.lit : nope("a format that is worked out", n)
      vals = args.flat_map { |a| a.is_a?(Given) ? (a.v.parts && a.v.parts[0] == :list ? a.v.parts[1] : [a.v]) : [expr(a)] }
      named = vals.size == 1 && vals[0].type == :options ? vals[0].lit : nil
      parts = []
      i = 0
      text.scan(/%(?:([-+0 ]*)(\d+)?(?:\.(\d+))?([sdifxX%])|\{(\w+)\}|<(\w+)>([-+0 ]*)(\d+)?(?:\.(\d+))?([sdifxX]))|([^%]+)|(%)/) do |flags, width, prec, kind, plain_name, name, nflags, nwidth, nprec, nkind, lit, bad|
        next parts << lit if lit
        nope("the format #{text.inspect}", n) if bad
        next parts << "%" if kind == "%"
        if plain_name
          v = named&.[](plain_name.to_sym) or nope("the format needs #{plain_name}", n)
          next parts << settle(v)
        end
        flags, width, prec, kind = nflags, nwidth, nprec, nkind if name
        v = name ? (named&.[](name.to_sym) or nope("the format needs #{name}", n)) : (vals[i] or nope("too few arguments for the format", n))
        i += 1 unless name
        v = need(settle(v), :format) unless kind == "s"
        v = settle(v)
        case kind
        when "s"
          nope("%#{flags}#{width}s", n) if width || !flags.to_s.empty?
          parts << v
        when "d", "i"
          nope("%d of #{show(v.type)}", n) unless v.type == :int
          nope("%#{flags}#{width}d", n) unless flags.to_s.delete("0").empty? && prec.nil?
          parts << (width ? hold("cx.rt.padded(#{v.code}, #{width.to_i}, #{flags.to_s.include?("0")})", :str) : v)
        when "f"
          nope("%f of #{show(v.type)}", n) unless %i[float int].include?(v.type)
          nope("%#{flags}#{width}f", n) unless flags.to_s.empty? && width.nil?
          parts << hold("cx.rt.fixed(#{coerce(v, :float).code}, #{(prec || 6).to_i})?", :str)
        else nope("%#{kind} in a format", n) end
      end
      V.new(nil, :str, nil, parts)
    end
    def str_call(me, n, args, used)
      return formatted(me, [given(expr(args[0]), n)], n) if n.name == :% && args.size == 1 && me.lit.is_a?(String)
      r = more_text(me, n, args, used) and return r
      super
    end
    alias sym_call str_call
  end

  class Fn
    # The error being handled, for a bare `raise`.
    attr_accessor :rescued
  end
  class Compiler
    prepend Ruby
  end
end

require_relative "text"
