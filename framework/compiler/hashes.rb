module Bor
  # Hashes, short lists of different things, and values that may be of more than one type.
  #
  # - A hash the source spells out with fixed keys stays with the compiler (`:options`) for as long as it can: asking it
  #   by a fixed key costs nothing. Any other hash is `[:hash, K, V]`: two lists side by side, in the order of
  #   insertion, searched from the front. That is slow for a large one, and right.
  # - `[a, b]` of different types is a tuple, `[:tup, [T1, T2]]`: a row in a pool of its own.
  # - `[:any, [T1, T2, ...]]` is one of several types, with a mark that says which. Whatever is asked of it is
  #   compiled once for each type and the mark picks one when the program runs.
  module Hashes
    NIL = V.new(".None", :nil).freeze

    def any?(t) = t.is_a?(Array) && t[0] == :any
    def hash?(t) = t.is_a?(Array) && t[0] == :hash
    def tup?(t) = t.is_a?(Array) && t[0] == :tup
    def arr?(t) = t.is_a?(Array) && t[0] == :arr
    # A name of the program; a bare number is not one, since Blood must be told its kind.
    def simple?(v) = v.code.to_s.match?(/\A[a-z_]\w*\z/)
    def held(v) = simple?(v) ? v : hold(v.code, v.type)

    # ---------- one of several types ----------

    UNITABLE = %i[int float bool str sym time date nil safe uri span dspan mspan ztime zone json jsonx]
    def unitable?(t) = UNITABLE.include?(t) || (t.is_a?(Array) && %i[arr inst obj hash tup enum rel].include?(t[0]))
    def kinds_of(t) = any?(t) ? t[1] : opt?(t) ? [*kinds_of(t[1]), :nil] : [t]
    def union(a, b)
      ms = (kinds_of(a) + kinds_of(b)).uniq
      return nil unless ms.all? { unitable?(_1) }
      # Lists of nothing yet are lists of whatever the other is.
      ms -= [[:arr, :nil]] if ms.count { arr?(_1) } > 1
      return ms[0] if ms.size == 1
      return [:opt, (ms - [:nil])[0]] if ms.size == 2 && ms.include?(:nil)
      [:any, ms.sort_by(&:inspect)]
    end
    def join(a, b, at = nil)
      return super unless a && b && a != b && a != :never && b != :never
      return union(a, b) || super if any?(a) || any?(b)
      if tup?(a) && tup?(b) && a[1].size == b[1].size
        return [:tup, a[1].zip(b[1]).map { |x, y| join(x, y, at) }]
      end
      if hash?(a) && hash?(b) then return [:hash, join(a[1], b[1], at), join(a[2], b[2], at)] end
      if arr?(a) && arr?(b) && a[1] != :nil && b[1] != :nil && a[1] != :mixed && b[1] != :mixed then return [:arr, join(a[1], b[1], at)] end
      super
    rescue Unsupported => e
      union(a, b) or raise
    end
    def opt(t) = any?(t) ? union(t, :nil) : super
    def kind_id(t) = (@kinds ||= {})[t] ||= @kinds.size + 1
    def blood(t) = any?(t) ? "Any" : super
    def zero(t) = any?(t) ? "Any.N" : super
    def show(t)
      return kinds_of(t).map { show(_1) }.join(" or ") if any?(t)
      return "[#{t[1].map { show(_1) }.join(", ")}]" if tup?(t)
      return "a hash of #{show(t[1])} to #{show(t[2])}" if hash?(t)
      t == :nil ? "nil" : super
    end
    def placed?(t) = arr?(t) || hash?(t) || tup?(t)
    def as_any(v, t)
      return V.new("Any.N", t) if v.type == :nil
      return V.new(v.code, t) if any?(v.type)
      if opt?(v.type)
        v = held(v)
        return V.new("(match #{v.code} { .Some(x) => Any.K#{kind_id(v.type[1])}(x), .None => Any.N })", t)
      end
      V.new("Any.K#{kind_id(v.type)}(#{v.code})", t)
    end
    # Whether a value of the one kind lies here as one of the other does. A list, a hash and a tuple are numbers of
    # places, and each kind has places of its own: a list of lists of texts is not one of lists of texts that may be
    # nil, though both are lists of numbers.
    def lies_as?(a, b)
      return true if a == b
      return false if a.nil? || b.nil?
      return any?(b) && (kinds_of(a) - kinds_of(b)).empty? if any?(a)
      return opt?(a) == opt?(b) && lies_as?(bare(a), bare(b)) if opt?(a) || opt?(b)
      return a[0] == b[0] && a[1] != :nil && b[1] != :nil && lies_as?(a[1], b[1]) if arr?(a) && arr?(b)
      return lies_as?(a[1], b[1]) && lies_as?(a[2], b[2]) if hash?(a) && hash?(b)
      return a[1].size == b[1].size && a[1].zip(b[1]).all? { |x, y| lies_as?(x, y) } if tup?(a) && tup?(b)
      !placed?(a) && !placed?(b) && blood(a) == blood(b)
    end
    def coerce(v, t, node = nil)
      return v if v.type == t
      # A list, hash or tuple of narrower things that may be nil, where one of wider things that may be nil is wanted: each
      # kind has a place of its own, so what is there is made to fit, and nil stays nil.
      if opt?(t) && placed?(t[1]) && v.type != :nil && placed?(bare(v.type)) && bare(v.type) != t[1] && !v.parts
        return V.new("Option.Some(#{coerce(v, t[1], node).code})", t) unless opt?(v.type)
        v = held(v)
        r, x = tmp, tmp
        code, y = lines { @fn.depth += 1; z = coerce(V.new(x, v.type[1]), t[1], node); @fn.depth -= 1; z }
        return V.new(v.code, t) if code.empty? && y.code == x
        emit "let #{r}: #{blood(t)} = .None"
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = Option.Some(#{y.code})"
        emit "}"
        return V.new(r, t)
      end
      return V.new(zero(t), t) if v.type == [:opt, :never] && (opt?(t) || any?(t))
      return as_any(settle(v), t) if any?(t) && v.type != :never && (kinds_of(v.type) - kinds_of(t)).empty?
      # The same kinds but for nil: nil goes to Rails, whose error it is.
      if any?(t) && any?(v.type) && kinds_of(v.type) - kinds_of(t) == [:nil]
        # `v` is the name of an entry already seen not to be nil (compact).
        return V.new(v.code, t) if v.code == "v"
        v = held(v)
        emit "if #{v.code} is .N { fail cx.rt.elsewhere(\"nil where a value is expected\") }"
        return V.new(v.code, t)
      end
      if any?(v.type) && !any?(t) && t != :never
        # Narrower than what it holds: right only for the kinds it names; any other is an error of ours.
        want = kinds_of(t)
        v = held(v)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
        other = "fail cx.rt.elsewhere(#{q("#{show(v.type)[0, 120]} where #{show(t)[0, 80]} is expected")})"
        # None of them: never go on with an empty one in its place.
        if (kinds_of(v.type) & want).empty?
          emit "if true { #{other} }"
          return V.new(r, t)
        end
        (kinds_of(v.type) & want).each_with_index do |m, i|
          x = tmp
          code, y = lines { m == :nil ? V.new(zero(t), t) : coerce(V.new(x, m), t, node) }
          emit "#{"else " if i.positive?}if #{v.code} is #{m == :nil ? ".N" : ".K#{kind_id(m)}(#{x})"} {"
          @fn.lines.concat(code)
          emit "#{r} = #{y.code}"
          emit "}"
        end
        emit "else { #{other} }" if (kinds_of(v.type) - want).any?
        return V.new(r, t)
      end
      return V.new(v.code, t) if tup?(t) && tup?(v.type) && lies_as?(v.type, t)
      # A pair of narrower things where a pair of wider things is wanted: a new pair, each thing made to fit.
      if tup?(t) && tup?(v.type) && t[1].size == v.type[1].size
        v = held(settle(v))
        return tuple(spread(v, 0).each_with_index.map { |x, i| coerce(x, t[1][i], node) })
      end
      return to_hash(v, t) if hash?(t) && v.type == :options
      return hash_new(t[1], t[2]) if hash?(t) && v.type == [:hash, :never, :never]
      return V.new(v.code, t) if hash?(t) && hash?(v.type) && lies_as?(v.type, t) && !any?(t[1]) && !any?(t[2])
      # A hash of narrower things where one of wider things is wanted: a new hash, each thing made to fit.
      return hash_copy(held(v), t[1], t[2]) if hash?(t) && hash?(v.type) && !void?(v.type[1])
      # An empty list of nothing known is not a list of this kind under another name: it has no place of its own yet.
      return V.new(v.code, t) if arr?(t) && arr?(v.type) && v.type[1] != :nil && lies_as?(v.type, t) && !v.parts && !any?(t[1])
      return coerce(settle(v), t, node) if v.parts && arr?(t)
      # A list of narrower things where one of wider things is wanted: a new list, each thing made to fit.
      if arr?(t) && arr?(v.type) && t[1] != :nil && v.type[1] != :nil && v.type[1] != :mixed
        out = hold("#{arrays(t[1])}_new([])", t)
        walk(held(v)) { |x| emit "#{slot(arrays(t[1]), out)}.push(#{coerce(x, t[1], node).code})" }
        return out
      end
      super
    end
    # Compiles the block once for each type the value may be of; the results join into one value.
    def fan(v, effect: false)
      v = settle(v)
      # Of one kind only, or that or nothing: no mark says which it is.
      unless any?(v.type)
        return yield(v).then { |x| effect ? NIL : x } unless opt?(v.type)
        v = coerce(held(v), [:any, [v.type[1], :nil].sort_by(&:inspect)]) if unitable?(v.type[1])
      end
      v = held(v)
      outs = kinds_of(v.type).map do |m|
        name = tmp
        depth = @fn.depth
        code, r = begin
          lines { @fn.depth += 1; x = yield(m == :nil ? NIL : V.new(name, m)); @fn.depth -= 1; effect ? NIL : real(x) }
        rescue Unsupported => e
          # What cannot be done with one of its kinds is only wrong when a value of that kind comes: then Rails answers.
          raise if e.is_a?(Blocked) || e.is_a?(Refused)
          @fn.depth = depth
          said = e.message.gsub(/\s+/, " ")[0, 80]
          said += " (#{where_now})" unless said.match?(/\(\S+:\d+\)/)
          [["if true { fail cx.rt.elsewhere(#{q("a value of a kind this was not compiled for: #{said}")}) }"], V.new("0", :never)]
        end
        [m, code, r, name]
      end
      raise Unsupported.new("nothing of what this value may be can be done here: #{outs[0][1][0][/compiled for: (.*?)"\)/, 1]}") if outs.all? { _3.type == :never && _2.size == 1 && _2[0].include?("a value of a kind this was not compiled for") }
      t = effect ? :nil : outs.map { _3.type }.reduce { |a, b| join(a, b) }
      r = nil
      unless t.nil? || %i[nil never].include?(t)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
      end
      outs.each_with_index do |(m, code, x, name), i|
        # The name the branch was compiled with is the one bound here.
        emit "#{"else " if i.positive?}if #{v.code} is #{m == :nil ? ".N" : ".K#{kind_id(m)}(#{name})"} {"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(x, t).code}" if r && x.type != :never
        emit "}"
      end
      r ? V.new(r, t) : t == :never && !effect ? V.new("0", :never) : NIL
    end

    WHOLE = %i[nil? is_a? kind_of? instance_of? == != ! then yield_self tap itself in? presence_in]
    def typed_call(me, n, args, used)
      if any?(me.type) && !WHOLE.include?(n.name)
        return fan(me) { |x| typed_call(x, n, args, used) || nope("`#{n.name}` on #{show(x.type)}", n) }
      end
      super
    end
    def binary(a, op, b, n)
      b = settle(b)
      return fan(b) { |y| binary(a, op, y, n) } if any?(b.type) && !%i[== !=].include?(op)
      super
    end
    def safe_call(n, used)
      me = settle(expr(n.receiver))
      return super unless any?(me.type)
      me = held(me)
      fan(me) { |x| x.type == :nil ? NIL : (typed_call(x, n, n.arguments&.arguments || [], used) || nope("`#{n.name}` on #{show(x.type)}", n)) }
    end
    def truth(v)
      return super unless any?(v.type)
      b = kinds_of(v.type).include?(:bool) ? ", .K#{kind_id(:bool)}(x) => x" : ""
      "(match #{v.code} { .N => false#{b}, _ => true })"
    end
    def nil_query(me) = any?(me.type) ? V.new(kinds_of(me.type).include?(:nil) ? "(#{settle(me).code} is .N)" : "false", :bool) : super
    def need(v, name)
      # A list the source spells out stays as it is: what is asked of it decides whether it must be written out.
      return v if v.parts && v.parts[0] == :list
      return super unless any?(v.type)
      v
    end
    def blank(v)
      return super unless any?(v.type)
      fan(v) { |x| V.new(blank(x), :bool) }.code
    end
    def add_text(p)
      return super unless p.is_a?(V) && !p.parts && any?(p.type)
      fan(p, effect: true) { |x| add_text(x); NIL }
    end
    def write(v)
      nope("a list on a page") if v.is_a?(V) && v.parts && v.parts[0] == :list
      return super unless v.is_a?(V) && !v.parts && any?(v.type)
      fan(v, effect: true) { |x| write(x); NIL }
    end
    def json(v)
      v = to_hash(v) if v.type == :options && v.lit.is_a?(Hash) && v.lit.values.any? { maybe(_1) }
      v = real(v) if v.parts && v.parts[0] == :list && (v.type[1] == :mixed || v.parts[1].any? { _1.type == :options })
      return super unless !v.parts && (any?(v.type) || hash?(v.type) || tup?(v.type))
      return fan(v, effect: true) { |x| x.type == :nil ? page("null") : json(x); NIL } if any?(v.type)
      if tup?(v.type)
        page "["
        spread(v, 0).each_with_index { |x, i| page "," if i.positive?; json(x) }
        return page "]"
      end
      # A hash with nothing in it has no kind of key yet.
      return page("{}") if void?(v.type[1])
      v = held(v)
      i = tmp
      page "{"
      emit "for #{i} in 0..#{hkeys(v)}.len() {"
      emit "if #{i} > 0 { cx.rt.lit(\",\") }"
      # A key is written as its text: a number as its digits, nothing as "".
      if %i[str sym].include?(v.type[1]) then emit "cx.rt.json(#{hkeys(v)}[#{i}])"
      else
        k = settle(V.new(nil, :str, nil, [hold("#{hkeys(v)}[#{i}]", v.type[1])]))
        emit "cx.rt.json(#{k.code})"
      end
      page ":"
      json(hold("#{hvals(v)}[#{i}]", v.type[2]))
      emit "}"
      page "}"
    end
    def equal(a, b, no)
      # Two values the source spells out are compared now.
      if [a, b].all? { |v| !v.lit.nil? && %i[int float str sym bool].include?(v.type) && [Integer, Float, String, Symbol, TrueClass, FalseClass].include?(v.lit.class) }
        return from_ruby((a.lit == b.lit) != no)
      end
      a, b = real(a), real(b)
      # A word kept as a number (an enum) is compared as its word, on whichever side it stands.
      enum = ->(v) { bare(v.type).is_a?(Array) && bare(v.type)[0] == :enum }
      return equal(b, a, no) if enum.(b) && !enum.(a)
      return fan(a) { |x| equal(x, b, no) } if any?(a.type)
      return fan(b) { |y| equal(a, y, no) } if any?(b.type)
      ta, tb = bare(a.type), bare(b.type)
      if (arr?(ta) || tup?(ta) || hash?(ta)) && a.type != :nil && b.type != :nil
        return from_ruby(no) unless (arr?(ta) || tup?(ta)) == (arr?(tb) || tup?(tb)) && hash?(ta) == hash?(tb)
        return some2(a, b, no) if opt?(a.type) || opt?(b.type)
        r = hold("#{deep_eq(ta, tb)}(mut cx, #{a.code}, #{b.code})?", :bool)
        return V.new(no ? "!#{r.code}" : r.code, :bool)
      end
      super
    end
    def some2(a, b, no)
      a, b = held(coerce(a, opt(a.type))), held(coerce(b, opt(b.type)))
      r = tmp
      emit "let #{r} = false"
      emit "if #{a.code} is .Some(p) { if #{b.code} is .Some(q) {"
      emit "#{r} = #{equal(V.new("p", bare(a.type)), V.new("q", bare(b.type)), false).code}"
      emit "} } else { #{r} = !#{b.code}.is_some() }"
      V.new(no ? "!#{r}" : r, :bool)
    end
    # Lists, tuples and hashes are the same when what they hold is.
    def deep_eq(ta, tb)
      name = "eq_#{fn_id([:eq, ta, tb])}"
      key = [:eq, ta, tb]
      return name if @fns.key?(key)
      function(key, name, args: { a: ta, b: tb }, file: @fn.file, mod: Object, kind: :module) do
        a, b = V.new("v_a", ta), V.new("v_b", tb)
        if hash?(ta)
          emit "if #{hkeys(a)}.len() != #{hkeys(b)}.len() { return false }"
          emit "for i in 0..#{hkeys(a)}.len() {"
          at = hash_at(b, V.new("#{hkeys(a)}[i]", ta[1]))
          emit "if #{at} < 0 { return false }"
          emit "if !(#{equal(hold("#{hvals(a)}[i]", ta[2]), hold("#{hvals(b)}[#{at}.to_u64()]", tb[2]), false).code}) { return false }"
          emit "}"
        else
          xs, ys = [a, b].map { |v| tup?(v.type) ? spread(v, 0) : nil }
          if xs && ys
            emit "if true { return false }" if xs.size != ys.size
            xs.zip(ys).each { |x, y| emit "if !(#{equal(x, y, false).code}) { return false }" } if xs.size == ys.size
          elsif xs || ys
            l, t = xs ? [b, xs] : [a, ys]
            emit "if #{slot(arrays(l.type[1]), l)}.len() != #{t.size} { return false }"
            t.each_with_index { |x, i| emit "if !(#{equal(hold("#{slot(arrays(l.type[1]), l)}[#{i}]", l.type[1]), x, false).code}) { return false }" }
          elsif ta[1] == :nil && tb[1] == :nil then nil # nothing in either
          elsif ta[1] == :nil || tb[1] == :nil
            emit "if #{[a, b].map { |v| v.type[1] == :nil ? "0" : "#{slot(arrays(v.type[1]), v)}.len()" }.join(" != ")} { return false }"
          else
            emit "if #{slot(arrays(ta[1]), a)}.len() != #{slot(arrays(tb[1]), b)}.len() { return false }"
            emit "for i in 0..#{slot(arrays(ta[1]), a)}.len() {"
            emit "if !(#{equal(hold("#{slot(arrays(ta[1]), a)}[i]", ta[1]), hold("#{slot(arrays(tb[1]), b)}[i]", tb[1]), false).code}) { return false }"
            emit "}"
          end
        end
        learn([:ret, key], :bool)
        V.new("true", :bool)
      end
      name
    end

    # Each list lives with the lists of its own kind. Two lists joined are gone through each in its own place.
    # In place of middleware.rb's: a pair too.
    def plus_lists(a, b, n)
      a, b = real(a), real(b)
      # What may be of several kinds is the list it is (one read back from the cache too); any other kind is Ruby's error.
      b = real(as_list(b)) if any?(b.type)
      nope("`+` between #{show(a.type)} and #{show(b.type)}", n) unless arr?(b.type) || tup?(b.type)
      list, code = gather { |add| walk(a) { |x| add.(x) } unless a.type[1] == :nil; walk(b) { |x| add.(x) } unless b.type[1] == :nil }
      splice(code)
      list
    end
    # A list of nothing known has no place to live in: asking for one is a fault of the compiler, said here and not
    # found by the program when it runs.
    def arrays(t) = t == :never ? nope("a list whose kind was never found") : super

    # ---------- tuples ----------

    # A name made of kinds may be longer than Blood takes (128 letters): then its beginning and a digest of the whole.
    def short_name(name) = name.bytesize > 100 ? "#{name[0, 80]}_#{Digest::SHA256.hexdigest(name)[0, 12]}" : name
    def tuples(ts)
      name = short_name("t_#{ts.map { blood(_1).gsub(/\W+/, "_").downcase }.join("__")}")
      @pools[name] = "(#{ts.map { blood(_1) }.join(", ")})"
      "cx.#{name}"
    end
    def tuple(vs)
      vs = vs.map { real(_1) }
      (bad = vs.find { _1.code.nil? || _1.code == "" }) and nope("a pair with #{show(bad.type)} in it, used as a value")
      ts = vs.map(&:type)
      emit "#{tuples(ts)}.push((#{vs.map(&:code).join(", ")}))"
      hold("(#{tuples(ts)}.len() - 1).to_u32()", [:tup, ts])
    end
    def tup_call(me, n, args, used)
      vs = spread(me, 0)
      case n.name
      when :[]
        at = args.size == 1 && !args[0].is_a?(Prism::RangeNode) ? expr(args[0]) : nil
        i = at && at.lit
        return vs[i] || NIL if i.is_a?(Integer)
        # A place known only when the program runs: whichever of its things stands there, or nil past the ends.
        if at && settle(at).type == :int && vs.any?
          at = held(settle(at))
          vs = vs.map { real(_1) }
          t = vs.map(&:type).reduce(:nil) { |a, b| union(a, b) or nope("an element of #{show(me.type)}, at a place that is worked out", n) }
          r, k = tmp, tmp
          emit "let #{r}: #{blood(t)} = #{coerce(NIL, t).code}"
          emit "let #{k}: i64 = if #{at.code} < 0 { #{vs.size} + #{at.code} } else { #{at.code} }"
          vs.each_with_index do |v, j|
            code, fit = lines { coerce(v, t) }
            emit "#{"else " if j.positive?}if #{k} == #{j} {"
            @fn.lines.concat(code)
            emit "#{r} = #{fit.code}"
            emit "}"
          end
          return V.new(r, t)
        end
      when :first then return vs.first if args.empty?
      when :last then return vs.last if args.empty?
      when :size, :length, :count then return from_ruby(vs.size) if args.empty? && !n.block
      when :to_a, :dup, :freeze, :itself then return me
      end
      list_call(list_of(vs), n, args, used)
    end

    # A value the program can keep: a hash or a list the compiler still held is written out.
    def real(v)
      v = settle(v)
      return to_hash(v) if v.type == :options
      v
    end
    # [a, *list, b]: a new list of them all. One the source spells out stays with the compiler.
    def spliced(n)
      parts = n.elements.map { |e| e.is_a?(Prism::SplatNode) ? [:all, expr(e.expression)] : [:one, expr(e)] }
      if parts.all? { |k, v| k == :one || v.type == :nil || (v.parts && v.parts[0] == :list) }
        vs = parts.flat_map { |k, v| k == :one ? [v.parts ? v : settle(v)] : v.type == :nil ? [] : v.parts[1] }
        return list_of(vs)
      end
      list, code = gather do |add|
        # `*x`: the things of a list, the pairs of a hash, nothing for nil, and anything else as itself. What may be
        # nil or of several kinds is taken as what it is when the program runs.
        all = lambda do |v|
          v = real(v)
          next if v.type == :nil
          if arr?(v.type) then walk(v) { |x| add.(x) } elsif tup?(v.type) then spread(v, 0).each { add.(_1) }
          elsif hash?(v.type) then items(v) { |x| add.(x) }
          elsif opt?(v.type) then some(held(v)) { |x| all.(x) }
          elsif any?(v.type) then fan(held(v), effect: true) { |x| all.(x); NIL }
          else add.(v) end
        end
        parts.each { |k, v| k == :one ? add.(v) : all.(v) }
      end
      splice(code)
      list
    end
    def settle(v)
      nope("a list of what only the compiler can hold (#{show(v.parts[1].find { static?(_1) && !_1.parts }.type)}), used as a value") if v.parts && v.parts[0] == :list && v.parts[1].any? { static?(_1) && !_1.parts && _1.type != :options }
      # A list of lists or tuples is settled from the inside out.
      if v.parts && v.parts[0] == :list && v.parts[1].any? { _1.parts && _1.parts[0] == :list } && arr?(v.type[1])
        vs = v.parts[1].map { real(_1) }
        t = vs.map(&:type).reduce { |a, b| join(a, b) }
        return hold("#{arrays(t)}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t])
      end
      if v.parts && v.parts[0] == :list && v.type[1] == :mixed
        vs = v.parts[1].map { real(_1) }
        return tuple(vs) if vs.size <= 6
        t = vs.map(&:type).reduce { |a, b| union(a, b) or nope("a list of different kinds of thing") }
        return hold("#{arrays(t)}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t])
      end
      if v.parts && v.parts[0] == :list && v.parts[1].any? { _1.type == :options }
        vs = v.parts[1].map { real(_1) }
        t = vs.map(&:type).reduce { |a, b| join(a, b) }
        return hold("#{arrays(t)}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t])
      end
      super
    end
    def list_of(vs, lit = nil)
      return super if vs.empty?
      t = begin; vs.map { _1.type == :options ? real_type(_1) : _1.type }.reduce { |a, b| a == b ? a : (plain_join(a, b) or raise Unsupported.new("mixed")) }; rescue Unsupported; :mixed; end
      # A list of nils is not an empty list: its things are nil, or whatever it is given later.
      t = [:opt, :never] if t == :nil
      # [members, nil]: a list and no name for it is a pair, as [members, name] is.
      t = :mixed if vs.size == 2 && vs[0].type.is_a?(Array) && arr?(vs[0].type) && vs[0].type[1] != :nil && vs[1].type == :nil
      V.new(nil, [:arr, t], lit, [:list, vs])
    end
    # Joins without making a value of several types: a list of those is a tuple instead.
    def plain_join(a, b)
      r = join(a, b)
      # One of several kinds beside one of another kind keeps its own place too: [entry, 1] is a pair, and its first an entry.
      mixed?(r) && r != a && r != b ? nil : r
    end
    def mixed?(t) = any?(t) || (t.is_a?(Array) && t.drop(1).flatten(1).any? { _1.is_a?(Array) && mixed?(_1) })
    def real_type(v)
      # A list of different kinds of thing will be a tuple, or a list of things of several kinds.
      if v.parts && v.parts[0] == :list && v.type[1] == :mixed
        ts = v.parts[1].map { real_type(_1) }
        return ts.size <= 6 ? [:tup, ts] : [:arr, ts.reduce { |a, b| union(a, b) || :mixed }]
      end
      plain_real_type(v)
    end
    def plain_real_type(v) = v.type == :options ? [:hash, key_type(v.lit.keys), v.lit.values.map { _1.type == :options || (_1.parts && _1.parts[0] == :list) ? real_type(_1) : _1.parts && !_1.type.is_a?(Array) ? :str : _1.type }.reduce { |a, b| join(a, b) } || :never] : v.type

    def give(v)
      # What only the compiler can hold cannot come out of a function: then the method is written out where it is called.
      raise StaticReturn.new(@fn.key) if (static?(v) && !(v.parts && v.parts[0] == :list)) && @fn.def_node && !@fn.ret && @fn.prefix == ""
      v = real(v) if v.type == :options || (v.parts && v.parts[0] == :list)
      super
    end
    def leave(to, v) = super(to, real(v))

    # ---------- hashes ----------

    def hkeys(h) = "#{arrays(h.type[1])}[cx.h_all[#{h.code}.to_u64()].0.to_u64()]"
    def hvals(h) = "#{arrays(h.type[2])}[cx.h_all[#{h.code}.to_u64()].1.to_u64()]"
    def key_type(keys)
      ts = keys.compact.map { |k| { Symbol => :sym, String => :str, Integer => :int }[k.class] || nope("a hash key that is a #{k.class}") }.uniq
      return keys.empty? ? :never : [:opt, :str] if ts.empty?
      t = ts.reduce { |a, b| union(a, b) }
      # nil is a key like any other.
      keys.include?(nil) ? opt(t) : t
    end
    # No key or value yet (:never), or values that are all nil: then there is no list of them.
    def void?(t) = t == :nil || t == :never
    # Nothing, said with its type: Blood cannot always tell which nothing is meant.
    def nothing(t) = bare(t) == :nil ? "Option<i64>.None" : any?(opt(t)) ? "Any.N" : "Option<#{blood(bare(t))}>.None"
    def hash_new(kt, vt)
      @pools["h_all"] = "(u32, u32)"
      ks = void?(kt) ? "0" : hold("#{arrays(kt)}_new([])", [:arr, kt]).code
      vs = void?(vt) ? "0" : hold("#{arrays(vt)}_new([])", [:arr, vt]).code
      emit "cx.h_all.push((#{ks}, #{vs}))"
      hold("(cx.h_all.len() - 1).to_u32()", [:hash, kt, vt])
    end
    # A hash the compiler held, as one of the program.
    def to_hash(v, t = nil)
      return v unless v.type == :options
      # A large one that a constant holds is made once, when the program starts (objects.rb).
      if (x = @of_const&.[](v)) && x.size > 12 && !unkept?(v) then return kept(v, x, t) end
      t ||= real_type(v)
      h = hash_new(t[1], t[2])
      v.lit.each do |k, x|
        on = maybe(x)
        next hash_put(h, from_ruby(k), real(x)) unless on
        emit "if #{on} {"
        x = settle(x)
        hash_put(h, from_ruby(k), opt?(x.type) && !opt?(t[2]) && !any?(t[2]) ? need(x, :[]) : real(x))
        emit "}"
      end
      h
    end
    # The function that finds a text or a number among a hash's keys.
    def place_fn(kt)
      t, pool = blood(kt), arrays(kt)
      f = "place_#{t.gsub(/\W/, "_")}"
      @fns[[:plain, f]] ||= ["fn #{f}(mut cx: Cx, h: u32, k: #{t}) -> i64 {", "let l = cx.h_all[h.to_u64()].0.to_u64()",
        "for i in 0..#{pool}[l].len() { if #{t == "i64" ? "#{pool}[l][i] == k" : "cx.rt.same(#{pool}[l][i], k)"} { return i.to_i64() } }", "0 - 1", "}"]
      f
    end
    # Where a key stands, or -1.
    def hash_at(h, k)
      return "(0i64 - 1)" if void?(h.type[1]) || (k.type == :nil && !opt?(h.type[1]) && !(any?(h.type[1]) && kinds_of(h.type[1]).include?(:nil)))
      k = V.new(zero(h.type[1]), h.type[1]) if k.type == :nil
      k = settle(k)
      k = to_text(k) if k.type.is_a?(Array) && k.type[0] == :enum
      k = held(k)
      # Texts and numbers for keys: one function looks for them all.
      if %i[str sym safe int].include?(h.type[1]) && %i[str sym safe int].include?(k.type) && (h.type[1] == :int) == (k.type == :int)
        r = tmp
        emit "let #{r}: i64 = #{place_fn(h.type[1])}(mut cx, #{h.code}, #{k.code})"
        return r
      end
      i, r = tmp, tmp
      emit "let #{r}: i64 = 0 - 1"
      emit "for #{i} in 0..#{hkeys(h)}.len() {"
      emit "if #{equal(hold("#{hkeys(h)}[#{i}]", h.type[1]), k, false).code} { #{r} = #{i}.to_i64()\nbreak }"
      emit "}"
      r
    end
    def hash_get(h, k)
      return NIL if void?(h.type[2]) || void?(h.type[1])
      at = hash_at(h, k)
      t = h.type[2]
      return hold("(if #{at} >= 0 { #{hvals(h)}[#{at}.to_u64()] } else { #{nothing(t)} })", opt(t)) if opt?(t) || any?(t)
      hold("(if #{at} >= 0 { Option.Some(#{hvals(h)}[#{at}.to_u64()]) } else { .None })", opt(t))
    end
    def hash_put(h, k, v)
      return if void?(h.type[1])
      k, v = coerce(settle(k), h.type[1]), coerce(real(v), h.type[2])
      k, v = held(k), held(v)
      if %i[str sym safe int].include?(h.type[1]) && !void?(h.type[2])
        ks, vs = arrays(h.type[1]), arrays(h.type[2])
        f = "put_#{ks[/a_(\w+)/, 1]}_#{vs[/a_(\w+)/, 1]}"
        @fns[[:plain, f]] ||= begin
          at = "#{place_fn(h.type[1])}(mut cx, h, k)"
          ["fn #{f}(mut cx: Cx, h: u32, k: #{blood(h.type[1])}, v: #{blood(h.type[2])}) {", "let at = #{at}", "let ks = cx.h_all[h.to_u64()].0.to_u64()", "let vs = cx.h_all[h.to_u64()].1.to_u64()",
           "if at >= 0 { #{vs}[vs][at.to_u64()] = v } else { #{ks}[ks].push(k)", "#{vs}[vs].push(v) }", "}"]
        end
        return emit("#{f}(mut cx, #{h.code}, #{k.code}, #{v.code})")
      end
      at = hash_at(h, k)
      return emit("if #{at} < 0 { #{hkeys(h)}.push(#{k.code}) }") if void?(h.type[2])
      emit "if #{at} >= 0 { #{hvals(h)}[#{at}.to_u64()] = #{v.code} } else { #{hkeys(h)}.push(#{k.code})\n#{hvals(h)}.push(#{v.code}) }"
    end

    def on_hash_node(n) = hash_literal(n, true)
    # `"a" => 1` among arguments has a text for its key, as in any hash; `"a": 1` a symbol.
    def on_keyword_hash_node(n) = hash_literal(n, true)
    def hash_literal(n, exact)
      fixed = {}
      parts = n.elements.map do |e|
        if e.is_a?(Prism::AssocSplatNode)
          v = expr(e.value)
          next nil if v.type == :nil
          v = need(v, :to_hash) if opt?(v.type) && hash?(v.type[1])
          # What may be of several kinds is the hash it is; any other kind is Ruby's own error, so Rails answers.
          v = fan(held(settle(v))) { |x| hash?(x.type) ? x : nope("** of #{show(x.type)}", e) } if any?(v.type) && kinds_of(v.type).any? { hash?(_1) }
          next [:all, v] if v.type == :options || hash?(v.type)
          nope("** of #{show(v.type)}", e)
        else
          k = e.key.is_a?(Prism::SymbolNode) ? from_ruby(e.key.unescaped.to_sym) : e.key.is_a?(Prism::StringNode) && !exact ? from_ruby(e.key.unescaped.to_sym) : expr(e.key)
          [k, expr(e.value)]
        end
      end.compact
      if parts.all? { |k, v| k == :all ? v.type == :options : !k.lit.nil? && [Symbol, String, Integer].include?(k.lit.class) }
        parts.each { |k, v| k == :all ? fixed = over(fixed, v.lit) : (fixed.delete(k.lit); fixed[k.lit] = v) }
        return V.new(nil, :options, fixed)
      end
      rows = parts.map { |k, v| k == :all ? [:all, real(v)] : [settle(k), real(v)] }
      kt = rows.map { |k, v| k == :all ? v.type[1] : k.type }.reduce { |a, b| join(a, b) }
      vt = rows.map { |k, v| k == :all ? v.type[2] : v.type }.reduce { |a, b| join(a, b) }
      # `{ nil => x }`: a key like any other, which may be a text.
      kt = [:opt, :str] if kt == :nil
      h = hash_new(kt, vt)
      rows.each { |k, v| k == :all ? hash_merge(h, v) : hash_put(h, k, v) }
      h
    end
    def hash_merge(into, from)
      return if void?(from.type[1])
      i = tmp
      emit "for #{i} in 0..#{hkeys(from)}.len() {"
      hash_put(into, hold("#{hkeys(from)}[#{i}]", from.type[1]), void?(from.type[2]) ? NIL : hold("#{hvals(from)}[#{i}]", from.type[2]))
      emit "}"
    end
    def hash_copy(h, kt = h.type[1], vt = h.type[2])
      out = hash_new(kt, vt)
      return out if void?(h.type[1])
      walk(h) do |k, v|
        emit "#{hkeys(out)}.push(#{coerce(k, kt).code})"
        # One in which every value is nil keeps none; where others may join it, its nils are written out.
        emit "#{hvals(out)}.push(#{coerce(void?(h.type[2]) ? NIL : v, vt).code})" unless void?(vt)
      end
      out
    end

    # `cond ? {a: 1} : {a: 2, b: 3}`: still a hash the compiler holds. A value both sides have is chosen when the
    # program runs; a key only one side has is there or not (`@maybe` says when).
    def maybe(v) = (@maybe ||= {}.compare_by_identity)[v]
    def either_options(c, a, x, b, y)
      test = tmp
      emit "let #{test} = #{c}"
      out = {}
      (x.lit.keys | y.lit.keys).each do |k|
        p, q = x.lit[k], y.lit[k]
        if p && q && !maybe(p) && !maybe(q)
          next out[k] = p if p.equal?(q) || (!p.lit.nil? && p.lit == q.lit && p.type == q.type && !p.type.is_a?(Array) && p.type != :options)
          p, q = real_in(a, p), real_in(b, q)
          t = join(p.type, q.type)
          r = tmp
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          [[a, p], [b, q]].each { |side, v| more, fit = lines { coerce(v, t) }; side.concat(more); side << "#{r} = #{fit.code}" }
          next out[k] = V.new(r, t)
        end
        # Both sides have it, one of them or each only sometimes: it is there when the side taken has it, with that
        # side's value. Both are said inside the sides and carried out of them.
        if p && q
          nope("a hash with a hash in it that is there only sometimes") if p.type == :options || q.type == :options
          there, r = tmp, tmp
          p, q = real_in(a, p), real_in(b, q)
          t = opt(join(p.type, q.type))
          emit "let #{there} = false"
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          [[a, p, x.lit[k]], [b, q, y.lit[k]]].each do |side, v, was|
            more, fit = lines { coerce(v, t) }
            side.concat(more)
            side << "#{r} = #{fit.code}"
            side << "#{there} = #{maybe(was) || "true"}"
          end
          v = V.new(r, t)
          @maybe[v] = there
          next out[k] = v
        end
        side, v, on = p ? [a, p, test] : [b, q, "!#{test}"]
        # A key that its own side has only sometimes is there when both conditions hold. What says so, and the value,
        # were made inside that side: they are carried out of it.
        if (inner = maybe(v))
          nope("a hash with a hash in it that is there on two conditions") if v.type == :options
          both = tmp
          emit "let #{both} = false"
          side << "#{both} = #{inner}"
          if static?(v)
            v = V.new(v.code, v.type, v.lit, v.parts)
          else
            r = tmp
            emit "let #{r}: #{blood(v.type)} = #{zero(v.type)}"
            side << "#{r} = #{v.code}"
            v = V.new(r, v.type)
          end
          @maybe[v] = both
          next out[k] = v
        end
        if static?(v)
          v = v.type == :options ? outward(side, v) : V.new(v.code, v.type, v.lit, v.parts)
        else
          word = v.lit
          v = real_in(side, v)
          r = tmp
          emit "let #{r}: #{blood(opt(v.type))} = #{zero(opt(v.type))}"
          more, fit = lines { coerce(v, opt(v.type)) }
          side.concat(more)
          side << "#{r} = #{fit.code}"
          v = V.new(r, opt(v.type))
          # Where it is there at all, it is this word, number or text.
          (@there_said ||= {}.compare_by_identity)[v] = word unless word.nil? || word.is_a?(Hash) || word.is_a?(Array)
        end
        @maybe[v] = on
        out[k] = v
      end
      emit "if #{test} {"
      @fn.lines.concat(a)
      if b.any? then emit "} else {"; @fn.lines.concat(b) end
      emit "}"
      V.new(nil, :options, out)
    end
    # Makes a value one of the program, writing what that takes into the lines of its own side.
    def real_in(side, v)
      code, r = lines { real(v) }
      side.concat(code)
      r
    end
    # One hash over another, as `merge` and `**` do it: a key that may not be there only wins when it is.
    def over(base, more)
      out = base.dup
      more.each do |k, v|
        if (on = maybe(v)) && out.key?(k)
          old = out[k]
          nope("a hash merged over a key that is there only sometimes") if static?(v) || static?(old) || maybe(old)
          v, old = settle(v), settle(old)
          t = join(bare(v.type), old.type)
          x = held(v)
          out[k] = hold("(if #{on} { #{opt?(x.type) && !opt?(t) && !any?(t) ? "(#{x.code} ?? #{zero(t)})" : coerce(x, t).code} } else { #{coerce(old, t).code} })", t)
        else out[k] = v end
      end
      out
    end

    # `a || b` and `a && b` where one side is something only the compiler holds: such a thing is always true, and
    # where it may be the outcome beside a value of the program it becomes one too.
    def both(n, stop_on_false)
      # x && y where y is a name that holds nothing: nothing, once x has been worked out.
      if stop_on_false && (n.right.is_a?(Prism::LocalVariableReadNode) || (n.right.is_a?(Prism::CallNode) && n.right.receiver.nil? && n.right.arguments.nil? && n.right.block.nil?)) && @fn.vars[n.right.name]&.type == :nil
        settle(expr(n.left))
        return NIL
      end
      a = expr(n.left)
      return (stop_on_false ? expr(n.right) : a) if static?(a) && !(a.parts && a.parts[0] == :list)
      at = Struct.new(:location).new(n.location)
      right = Thunk.new(-> { r = expr(n.right); static?(r) && !(r.parts && r.parts[0] == :list) ? real(r) : r }, n.location)
      super(Struct.new(:left, :right, :location).new(given(a, at), right, n.location), stop_on_false)
    end
    def one_record(v) = v.type.is_a?(Array) && v.type[0] == :obj ? super : nope("render of #{show(v.type)}")

    # A hash the compiler holds, asked by fixed keys.
    GONE_THROUGH = %i[keys values size length count empty? any? none? all? compact transform_values to_a each each_pair each_with_index each_with_object map flat_map filter_map sum select filter reject find detect
               min_by max_by sort_by group_by partition first inspect to_s to_json key values_at invert sort reduce inject zip each_slice].to_h { [_1, true] }.freeze
    def options_call(me, n, args, used)
      h = me.lit or nope("a hash the compiler lost hold of", n)
      key = ->(a) { v = expr(a); v.lit.nil? || ![Symbol, String, Integer].include?(v.lit.class) ? nil : v.lit }
      # With a key that is there only sometimes, whatever counts the keys or goes through them asks the hash itself.
      if h.values.any? { maybe(_1) }
        return hash_call(to_hash(me), n, args, used) if GONE_THROUGH[n.name]
        if %i[[] fetch dig].include?(n.name) && args.size == 1 && !(k = key.(args[0])).nil? && h[k] && (on = maybe(h[k]))
          nope("a part of a hash that is there only sometimes, and is itself a hash", n) if static?(h[k])
          v = h[k]
          if n.name == :fetch
            if n.block
              return hash_call(to_hash(me), n, args, used)
            end
            emit "if !(#{on}) { fail cx.rt.raise(.Error, #{q("key not found: #{k.inspect}")}) }"
            return v.lit.nil? && opt?(v.type) ? v : V.new(v.code, v.type, nil, v.parts)
          end
          return v if v.lit.nil? && opt?(v.type)
          x = settle(v)
          return hold("(if #{on} { Option.Some(#{x.code}) } else { Option<#{blood(x.type)}>.None })", opt(x.type)) unless opt?(x.type) || any?(x.type)
          return V.new("(if #{on} { #{x.code} } else { #{zero(x.type)} })", x.type)
        end
        return hash_call(to_hash(me), n, args, used) if n.name == :fetch && args.size == 2
      end
      case n.name
      when :[]=, :store
        # h[:k] = v on a hash the compiler holds under a name: from here on the name holds the hash with that key. Only
        # on the path where the name was given its hash; anywhere else the hash has to be one of the program.
        r = n.receiver
        if args.size == 2 && !(k = key.(args[0])).nil? && r.is_a?(Prism::LocalVariableReadNode) && @fn.vars[r.name].equal?(me) && @static_at && (at = @static_at[me]) && at == (@scopes || [])
          v = expr(args[1])
          v = settle(v) if v.parts && v.parts[0] == :list && v.parts[1].none? { static?(_1) }
          now = V.new(nil, :options, h.merge(k => v))
          @static_at[now] = at
          @fn.vars[r.name] = now
          return v
        end
        nope("a hash the compiler holds that is changed on only one path, or by a key that is worked out: #{r&.slice}", n)
      when :[], :fetch, :dig, :key?, :has_key?, :include?, :member?
        if args.size >= 1 && !(k = key.(args[0])).nil?
          case n.name
          when :[]
            nope("a part of a hash that is there only sometimes, and is itself a hash", n) if h[k] && maybe(h[k]) && static?(h[k])
            return h[k] || NIL if args.size == 1
          when :key?, :has_key?, :include?, :member? then return h[k] && maybe(h[k]) ? V.new(maybe(h[k]), :bool) : from_ruby(h.key?(k))
          when :fetch
            return h[k] if h.key?(k)
            return call_block(blk_of(n.block), [from_ruby(k)]) if n.block
            return expr(args[1]) if args.size == 2
            emit "if true { fail cx.rt.raise(.Error, #{q("key not found: #{k.inspect}")}) }"
            return V.new("0", :never)
          when :dig
            v = h[k] || NIL
            return v if args.size == 1
            return NIL if v.type == :nil
            return safe_on(v, Rewritten.new(n, args[1..], nil, :dig))
          end
        end
      when :merge
        if args.size == 1 && !n.block && (o = expr(args[0])).type == :options then return V.new(nil, :options, over(h, o.lit)) end
        return me if args.empty?
      when :slice then (ks = args.map { key.(_1) }; return V.new(nil, :options, h.slice(*ks)) if ks.none?(&:nil?))
      when :except
        # except(nil) leaves nothing out.
        args = args.reject { |a| !a.is_a?(Prism::SplatNode) && expr(a).type == :nil }
        ks = args.map { key.(_1) }
        return V.new(nil, :options, h.except(*ks)) if ks.none?(&:nil?)
      when :keys then return list_of(h.keys.map { from_ruby(_1) }, h.keys) if args.empty?
      when :values then return list_of(h.values) if args.empty?
      when :size, :length, :count then return from_ruby(h.size) if args.empty? && !n.block
      when :empty? then return from_ruby(h.empty?)
      when :any? then return from_ruby(!h.empty?) unless n.block
      when :to_h, :dup, :freeze, :itself, :symbolize_keys, :stringify_keys, :with_indifferent_access, :deep_symbolize_keys
        return me if args.empty? && !n.block && %i[to_h dup freeze itself].include?(n.name)
        return V.new(nil, :options, h.transform_keys { _1.is_a?(String) ? _1.to_sym : _1 }) if %i[symbolize_keys deep_symbolize_keys].include?(n.name) && h.values.none? { _1.type == :options }
        return V.new(nil, :options, h.transform_keys { _1.is_a?(Symbol) ? _1.to_s : _1 }) if n.name == :stringify_keys
        return list_call(me, n, args, used) if n.name == :to_h && n.block && args.empty? && written_out(me)
      when :compact
        return V.new(nil, :options, h.reject { |_, v| v.type == :nil }) if h.values.none? { opt?(_1.type) || any?(_1.type) }
        # What may be nil is there only where it is not.
        if args.empty? && h.size <= 12 && h.values.none? { any?(_1.type) }
          return V.new(nil, :options, h.reject { |_, v| v.type == :nil }.transform_values do |v|
            next v unless opt?(v.type)
            x = held(v)
            x = V.new(x.code, x.type) if x.equal?(v)
            @maybe[x] = "#{x.code}.is_some()"
            x
          end)
        end
      when :transform_values
        blk = blk_of(n.block)
        return V.new(nil, :options, h.transform_values { |v| call_block(blk, [v]) }) if blk && h.size <= 24
      when :to_a then return list_of(h.map { |k, v| list_of([from_ruby(k), v]) }) if h.size <= 24
      when :each, :each_pair
        return list_of(h.map { |k, v| list_of([from_ruby(k), v]) }) if n.block.nil? && args.empty?
        blk = blk_of(n.block)
        if blk && h.size <= 24
          h.each { |k, v| call_block(blk, [list_of([from_ruby(k), v])]) }
          return me
        end
      when :map, :flat_map, :filter_map, :sum, :select, :filter, :reject, :find, :detect, :count, :all?, :none?, :min_by, :max_by, :sort_by, :group_by, :partition, :each_with_object, :each_with_index, :to_set, :first, :sort, :index_by, :reduce, :inject, :zip, :uniq
        return list_call(list_of(h.map { |k, v| list_of([from_ruby(k), v]) }), n, args, used) if h.size <= 24 && !%i[select filter reject].include?(n.name)
      when :present?, :presence, :blank? then nil
      end
      # Asked by a key that is known only when the program runs: the keys are known, so it is a row of comparisons.
      if %i[[] fetch key? has_key? include? member? dig].include?(n.name) && args.size >= 1 && h.size <= 64 && h.values.none? { maybe(_1) || static?(_1) }
        k = settle(expr(args[0]))
        k = to_text(k) if k.type.is_a?(Array) && k.type[0] == :enum
        kt = bare(k.type).is_a?(Array) && bare(k.type)[0] == :enum ? :str : bare(k.type)
        if %i[str safe sym int].include?(kt) && !any?(k.type)
          rows = h.select { |key, _| key.is_a?({ str: String, safe: String, sym: Symbol, int: Integer }[kt]) }
          t = rows.values.map { real_type(_1) }.reduce { |a, b| join(a, b) }
          found, r = tmp, tmp
          emit "let #{found} = false"
          emit "let #{r}: #{blood(t)} = #{zero(t)}" unless t.nil? || t == :nil
          one = ->(x) do
            rows.each_with_index do |(key, v), i|
              code, v = lines { real(v) }
              emit "#{"else " if i.positive?}if #{kt == :int ? "#{x.code} == #{key}" : "cx.rt.same(#{x.code}, #{text(key)})"} {"
              @fn.lines.concat(code)
              emit "#{found} = true"
              emit "#{r} = #{coerce(v, t).code}" unless t.nil? || t == :nil || v.type == :nil
              emit "}"
            end
          end
          if opt?(k.type) then some(held(k)) { |x| one.(k.type[1].is_a?(Array) ? to_text(x) : x) } elsif k.type != :nil then one.(held(k)) end
          got = t.nil? || t == :nil ? NIL : hold("(if #{found} { #{coerce(V.new(r, t), opt(t)).code} } else { #{nothing(t)} })", opt(t))
          case n.name
          when :[] then return got if args.size == 1
          when :key?, :has_key?, :include?, :member? then return V.new(found, :bool)
          when :dig then return args.size == 1 ? got : safe_on(got, Rewritten.new(n, args[1..], nil, :dig))
          when :fetch
            if n.block || args.size == 2
              code, d = lines { @fn.depth += 1; x = n.block ? call_block(blk_of(n.block), [k]) : expr(args[1]); @fn.depth -= 1; real(x) }
              tt = join(t || :nil, d.type)
              out = tmp
              emit "let #{out}: #{blood(tt)} = #{zero(tt)}"
              emit "if #{found} { #{out} = #{coerce(V.new(r, t), tt).code} } else {" unless t.nil? || t == :nil
              emit "if !#{found} {" if t.nil? || t == :nil
              @fn.lines.concat(code)
              emit "#{out} = #{coerce(d, tt).code}" unless d.type == :never
              emit "}"
              return V.new(out, tt)
            end
            emit "if !#{found} { fail cx.rt.raise(.Error, \"key not found\") }"
            return t.nil? || t == :nil ? NIL : V.new(r, t)
          end
        end
      end
      hash_call(to_hash(me), n, args, used)
    end

    def hash_call(me, n, args, used)
      me = held(me)
      kt, vt = me.type[1], me.type[2]
      blk = n.block ? blk_of(n.block) : nil
      one = -> { args.size == 1 or nope("#{n.name} with #{args.size} arguments", n); settle(expr(args[0])) }
      case n.name
      when :[] then hash_get(me, one.())
      when :to_query, :to_param
        # Each pair as `name=value`, both written as a form writes them, in the order of the texts.
        return nil unless args.empty? && %i[str sym].include?(bare(kt)) && (void?(vt) || %i[int str sym nil bool].include?(bare(vt)))
        list = new_list(:str)
        to_s = Prism.parse("x.to_s").value.statements.body[0]
        walk(me) do |k, v|
          # A name that is nil is an error of Ruby's own.
          if opt?(k.type)
            name = tmp
            emit "let .Some(#{name}) = #{k.code} else { fail cx.rt.elsewhere(\"a query with a name that is nil\") }"
            k = V.new(name, :str)
          end
          # What this Rails writes for nil: the name alone, or the name and "=".
          v = held(v)
          none = nil.to_query("a").delete_prefix("a")
          eq = v.type == :nil ? none : opt?(v.type) && none != "=" ? V.new("(if #{v.code} is .None { #{text(none)} } else { #{text("=")} })", :str) : "="
          s = settle(typed_call(v, to_s, [], true))
          emit "#{slot(arrays(:str), list)}.push(#{settle(V.new(nil, :str, nil, [hold("form_part(mut cx, #{k.code})", :str), eq, hold("form_part(mut cx, #{s.code})", :str)])).code})"
        end
        hold("cx.rt.after_first(cx.rt.query_of(#{slot(arrays(:str), list)}.clone()))", :str)
      when :dig
        v = hash_get(me, settle(expr(args[0])))
        return v if args.size == 1
        safe_on(v, Rewritten.new(n, args[1..], nil, :dig))
      when :fetch
        k = held(settle(expr(args[0])))
        at = hash_at(me, k)
        # Nothing is known to be in it yet: only what is given instead counts.
        return blk ? real(call_block(blk, [k])) : real(expr(args[1])) if void?(vt) && (blk || args.size == 2)
        if blk || args.size == 2
          code, d = lines { @fn.depth += 1; x = blk ? call_block(blk, [k]) : expr(args[1]); @fn.depth -= 1; real(x) }
          t = join(vt, d.type)
          r = tmp
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          emit "if #{at} >= 0 { #{r} = #{coerce(V.new("#{hvals(me)}[#{at}.to_u64()]", vt), t).code} } else {"
          @fn.lines.concat(code)
          emit "#{r} = #{coerce(d, t).code}" unless d.type == :never
          emit "}"
          return V.new(r, t)
        end
        emit "if #{at} < 0 { fail cx.rt.raise(.Error, \"key not found\") }"
        void?(vt) ? NIL : hold("#{hvals(me)}[#{at}.to_u64()]", vt)
      when :key?, :has_key?, :include?, :member? then V.new("(#{hash_at(me, one.())} >= 0)", :bool)
      when :[]=, :store
        k, v = settle(expr(args[0])), real(expr(args[1]))
        put = begin
          widen(me, k.type, v.type, n)
        rescue Unsupported => e
          # A hash made elsewhere, whose values cannot be made wider from here, given what is one of several kinds: those
          # it has room for are put in it, and one of another kind is Rails'.
          raise if e.is_a?(Blocked) || e.is_a?(Refused) || join(me.type[1], k.type) != me.type[1] || !(any?(v.type) || opt?(v.type))
          room = ->(t) { join(me.type[2], t) == me.type[2] }
          raise unless kinds_of(v.type).any?(&room)
          v = held(fan(v) { |x| room.(x.type) ? x : nope("#{show(x.type)} put into a hash that has no room for it", n) })
          true
        end
        hash_put(me, k, v) if put
        v
      when :delete
        at = hash_at(me, one.())
        r = void?(vt) ? NIL : hold("(if #{at} >= 0 { #{opt?(vt) || any?(vt) ? "#{hvals(me)}[#{at}.to_u64()]" : "Option.Some(#{hvals(me)}[#{at}.to_u64()])"} } else { #{nothing(vt)} })", opt(vt))
        emit "if #{at} >= 0 { let _ = try #{hkeys(me)}.remove(#{at}.to_u64())\nlet _ = try #{hvals(me)}.remove(#{at}.to_u64()) }" unless void?(kt)
        r
      when :size, :length then V.new(void?(kt) ? "0" : "#{hkeys(me)}.len().to_i64()", :int)
      when :count then blk ? list_call(me, n, args, used) : V.new(void?(kt) ? "0" : "#{hkeys(me)}.len().to_i64()", :int)
      when :empty? then V.new(void?(kt) ? "true" : "(#{hkeys(me)}.len() == 0)", :bool)
      when :any? then blk ? list_call(me, n, args, used) : V.new(void?(kt) ? "false" : "(#{hkeys(me)}.len() > 0)", :bool)
      when :keys then void?(kt) ? list_of([]) : copy_list(V.new("cx.h_all[#{me.code}.to_u64()].0", [:arr, kt]))
      when :values then void?(vt) ? list_of([]) : copy_list(V.new("cx.h_all[#{me.code}.to_u64()].1", [:arr, vt]))
      when :to_h, :itself then blk ? list_call(me, n, args, used) : me
      when :freeze then me
      when :clear
        emit "#{hkeys(me)}.truncate(0)" unless void?(kt)
        emit "#{hvals(me)}.truncate(0)" unless void?(vt)
        me
      when :dup, :clone then hash_copy(me)
      when :merge, :update, :merge!
        nope("merge with a block", n) if blk
        out = n.name == :merge ? hash_copy(me, *merged_types(me, args)) : me
        args.each { |a| o = real(expr(a)); next if o.type == :nil; o = there_or_rails(o, "a hash merged with nil") if opt?(o.type); o = json_pairs(o) if json?(o.type); hash?(o.type) or nope("merge of #{show(o.type)}", n); hash_merge(out, o) if n.name == :merge || widen(out, o.type[1], o.type[2], n) }
        out
      when :slice, :except
        ks = args.map { held(settle(expr(_1))) }
        out = hash_new(kt, vt)
        return out if void?(kt)
        i = tmp
        emit "for #{i} in 0..#{hkeys(me)}.len() {"
        key = hold("#{hkeys(me)}[#{i}]", kt)
        hit = ks.empty? ? "false" : ks.map { |k| equal(key, k, false).code }.join(" || ")
        emit "if #{n.name == :slice ? "(#{hit})" : "!(#{hit})"} { let v = #{hvals(me)}[#{i}]\n#{hkeys(out)}.push(#{key.code})\n#{hvals(out)}.push(v) }"
        emit "}"
        # slice gives the keys in the order they were asked for.
        return out if n.name == :except || ks.size < 2
        out2 = hash_new(kt, vt)
        ks.each { |k| k = held(settle(k)); at = hash_at(out, k); had = hash_at(out2, k); emit "if #{at} >= 0 { let k = #{hkeys(out)}[#{at}.to_u64()]\nlet v = #{hvals(out)}[#{at}.to_u64()]\nif #{had} < 0 { #{hkeys(out2)}.push(k)\n#{hvals(out2)}.push(v) } }" }
        out2
      when :compact
        return me unless opt?(vt) || any?(vt)
        t = any?(vt) ? (union(*[(kinds_of(vt) - [:nil])].flatten(1).then { |ms| [ms[0], ms[1..].reduce(ms[0]) { |a, b| union(a, b) }] }) || vt) : vt[1]
        out = hash_new(kt, t)
        i = tmp
        emit "for #{i} in 0..#{hkeys(me)}.len() { let k = #{hkeys(me)}[#{i}]"
        if any?(vt) then emit "if !(#{hvals(me)}[#{i}] is .N) { let v = #{hvals(me)}[#{i}]\n#{hkeys(out)}.push(k)\n#{hvals(out)}.push(#{coerce(V.new("v", vt), t).code}) } }"
        else emit "if #{hvals(me)}[#{i}] is .Some(v) { #{hkeys(out)}.push(k)\n#{hvals(out)}.push(v) } }" end
        out
      when :transform_values
        out = nil
        code, = lines { walk(me) { |k, v| r = real(call_block(blk, [v])); (out ||= []) << r.type; emit "\u0003k #{k.code}"; emit "\u0003v #{r.type.inspect}\u0003#{r.code}" } }
        t = (out || [:nil]).reduce { |a, b| join(a, b) }
        h = hash_new(kt, t)
        @fn.lines.concat(code.map { |l| l.start_with?("\u0003k ") ? "#{hkeys(h)}.push(#{l[3..]})" : l.start_with?("\u0003v ") ? (ty, c = l[3..].split("\u0003", 2); "#{hvals(h)}.push(#{coerce(V.new(c, eval(ty)), t).code})") : l })
        h
      when :transform_keys
        out = nil
        code, = lines { walk(me) { |k, v| r = settle(call_block(blk, [k])); (out ||= []) << r.type; emit "\u0003p #{r.type.inspect}\u0003#{r.code}\u0003#{v.code}" } }
        t = (out || [:nil]).reduce { |a, b| join(a, b) }
        h = hash_new(t, vt)
        code.each do |l|
          next @fn.lines << l unless l.start_with?("\u0003p ")
          ty, c, v = l[3..].split("\u0003", 3)
          hash_put(h, coerce(V.new(c, eval(ty)), t), V.new(v, vt))
        end
        h
      when :each, :each_pair then walk(me) { |k, v| call_block(blk, [list_of([k, v])]) }; me
      when :each_key then walk(me) { |k, _| call_block(blk, [k]) }; me
      when :each_value then walk(me) { |_, v| call_block(blk, [v]) }; me
      when :select, :filter, :reject, :filter!, :select!, :reject!, :delete_if, :keep_if
        keep = %i[select filter filter! select! keep_if].include?(n.name)
        out = hash_new(kt, vt)
        walk(me) { |k, v| c = truth(settle(call_block(blk, [k, v]))); emit "if #{keep ? c : "!(#{c})"} { #{hkeys(out)}.push(#{k.code})\n#{hvals(out)}.push(#{v.code}) }" }
        return out unless n.name.end_with?("!") || %i[delete_if keep_if].include?(n.name)
        emit "cx.h_all[#{me.code}.to_u64()] = cx.h_all[#{out.code}.to_u64()]"
        me
      when :key
        x = held(one.())
        r = tmp
        emit "let #{r}: #{blood(opt(kt))} = #{zero(opt(kt))}"
        walk(me) { |k, v| emit "if #{equal(v, x, false).code} { #{r} = #{coerce(k, opt(kt)).code}\nbreak }" }
        V.new(r, opt(kt))
      when :values_at
        # values_at(*ids), for a list known only when the program runs.
        if args.size == 1 && args[0].is_a?(Prism::SplatNode) && (l = expr(args[0].expression)) && !(l.parts && l.parts[0] == :list)
          out = new_list(opt(vt))
          walk(as_list(l)) { |k| emit "#{slot(arrays(opt(vt)), out)}.push(#{coerce(hash_get(me, settle(k)), opt(vt)).code})" }
          return out
        end
        list_of(args.map { hash_get(me, settle(expr(_1))) })
      when :compact_blank
        out = hash_new(kt, vt)
        return out if void?(kt) || void?(vt)
        walk(me) do |k, v|
          emit "if !(#{blank(v)}) {"
          hash_put(out, k, v)
          emit "}"
        end
        out
      when :invert
        out = hash_new(vt, kt)
        walk(me) { |k, v| hash_put(out, v, k) }
        out
      when :to_a, :entries then list_call(me, n, args, used)
      when :symbolize_keys, :stringify_keys, :deep_symbolize_keys
        want = n.name == :stringify_keys ? :str : :sym
        return me if kt == want
        if any?(kt) || opt?(kt)
          # A key of another kind than a word is Rails' where there is one. Of two that become the same, the last stands.
          out = hash_new(want, vt)
          walk(me) do |k, v|
            word = fan(k) { |x| %i[str safe sym].include?(x.type) ? V.new(x.code, want) : nope("#{n.name} with a key that is #{show(x.type)}", n) }
            hash_put(out, word, v)
          end
          return out
        end
        nope("#{n.name} of #{show(me.type)}", n) unless %i[str sym].include?(kt)
        V.new(hash_copy(me).code, [:hash, want, vt])
      else list_call(me, n, args, used) end
    end
    def safe_on(me, call)
      return super unless call.instance_of?(Rewritten)
      return NIL if me.type == :nil
      inner = ->(x) { typed_call(x, call, call.args, true) || nope("`#{call.name}` on #{show(x.type)}") }
      return inner.(me) unless opt?(me.type)
      t = tmp
      code, v = lines { real(inner.(V.new(t, me.type[1]))) }
      r = opt(v.type)
      out = tmp
      emit "let #{out}: #{blood(r)} = #{zero(r)}"
      emit "if #{me.code} is .Some(#{t}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, r).code}" unless v.type == :nil
      emit "}"
      V.new(out, r)
    end
    def merged_types(me, args) = args.map { bare(real_type(expr(_1))) }.map { json?(_1) ? [:hash, :str, [:opt, _1]] : _1 }.select { hash?(_1) }.reduce([me.type[1], me.type[2]]) { |(k, v), t| [join(k, t[1]), join(v, t[2])] }
    # A hash takes what its type allows: a key or value of another kind is not turned away quietly.
    # True when it fits. When it does not, the name that holds the hash learns what it must take, and the program is
    # compiled again with a hash of that kind.
    def widen(h, kt, vt, n)
      k, v = join(h.type[1], kt), join(h.type[2], vt)
      return true if k == h.type[1] && v == h.type[2]
      grow(n, [:hash, k, v, *h.type[3..]]) or nope("a hash of #{show(h.type[1])} to #{show(h.type[2])} that is given #{show(kt)} and #{show(vt)}", n)
      false
    end
    # The instance variable a method of this class or helper hands out and nothing else, or nil.
    def accessor_of(name)
      d = @fn.kind == :view ? (note(:own, name, :view); @app.find_def(Object.const_get(@fn.raw_cls)._helpers, name) rescue nil) : @fn.kind == :object ? @app.find_def(klass(@fn.me.type), name) : @fn.kind == :controller ? (note(:own, name, :controller); @app.find_def(@fn.raw_cls, name)) : nil
      b = d && d.node.parameters.nil? && d.node.body
      b = b.body[0] if b.is_a?(Prism::StatementsNode) && b.body.size == 1
      b = b.body.body[0] if b.is_a?(Prism::ParenthesesNode) && b.body&.body&.size == 1
      b.is_a?(Prism::InstanceVariableOrWriteNode) || b.is_a?(Prism::InstanceVariableReadNode) ? b.name : nil
    end
    # The name a list or hash is held by learns that it holds more kinds of thing than was thought.
    def grow(n, type)
      r = n.receiver
      # list << a << b: the list is what the first << was asked of.
      r = r.receiver while r.is_a?(Prism::CallNode) && %i[<< push append concat add merge].include?(r.name) && r.receiver
      # (@crumbs ||= []) << crumb: the list is the instance variable's.
      r = r.body.body[0] while r.is_a?(Prism::ParenthesesNode) && r.body.is_a?(Prism::StatementsNode) && r.body.body.size == 1
      # A list reached through a method that only hands out an instance variable (`def items = (@items ||= [])`).
      if r.is_a?(Prism::CallNode) && r.receiver.nil? && r.arguments.nil? && (acc = accessor_of(r.name))
        learn([:ivar, @fn.kind == :object ? @fn.me.type[1] : record_here ? record_here.type[1] : asks_ivar(acc), acc], type)
        emit "if true { fail cx.rt.elsewhere(#{q("a thing that has no room for what it is given (#{@fn.file}:#{n.respond_to?(:location) ? n.location.start_line : 0})"[0, 200])}) }"
        return true
      end
      key = case r
            when Prism::LocalVariableReadNode then [:var, @fn.key, @fn.vars[r.name].code.delete_prefix("v_").to_sym] if @fn.vars[r.name]&.code.to_s.start_with?("v_")
            when Prism::InstanceVariableReadNode, Prism::InstanceVariableOrWriteNode then [:ivar, @fn.kind == :object ? @fn.me.type[1] : record_here ? record_here.type[1] : asks_ivar(r.name), r.name]
            end
      return false unless key
      learn(key, type)
      # The next pass has it as wide as this; where it never becomes so, what is given must not be left out unsaid.
      emit "if true { fail cx.rt.elsewhere(#{q("a thing that has no room for what it is given (#{@fn.file}:#{n.respond_to?(:location) ? n.location.start_line : 0})"[0, 200])}) }"
      true
    end
    def copy_list(l)
      out = hold("#{arrays(l.type[1])}_new([])", l.type)
      i = tmp
      emit "for #{i} in 0..#{slot(arrays(l.type[1]), l)}.len() { let x = #{slot(arrays(l.type[1]), l)}[#{i}]\n#{slot(arrays(l.type[1]), out)}.push(x) }"
      out
    end

    # ---------- going through lists and hashes ----------

    # Runs the block for each element inside a loop: an element of a list, or the key and value of a hash.
    # A list written inside a list is remembered thing by thing, so that a block compiled once for each of them
    # (`[[a, b], [c, d]].each { |x, y| }`, gone through one by one) is given each thing as it is.
    def on_array_node(n)
      return super if n.elements.any?(Prism::SplatNode) || n.elements.none?(Prism::ArrayNode)
      vs = n.elements.map do |e|
        v = expr(e)
        s = settle(v)
        (@shapes ||= {}.compare_by_identity)[s] = v.parts[1] if e.is_a?(Prism::ArrayNode) && v.parts && v.parts[0] == :list && !s.equal?(v)
        s
      end
      list_of(vs, vs.all? { !_1.lit.nil? } ? vs.map(&:lit) : nil)
    end
    def spread(v, n, all = false) = @shapes&.key?(v) ? @shapes[v].dup : super
    UNROLLED = %i[each each_with_index map collect flat_map filter_map to_h]
    def written_out(me)
      vs = me.type == :options && me.lit.is_a?(Hash) ? me.lit.map { |k, v| maybe(v) ? (return nil) : list_of([from_ruby(k) || (return nil), v]) } : me.parts && me.parts[0] == :list ? me.parts[1] : nil
      vs && vs.size.between?(1, 16) ? vs : nil
    end
    def walk(me, unroll: false)
      if unroll && me.parts && me.parts[0] == :list && me.parts[1].size <= 64 && (me.parts[1].any? { unkept?(_1) } || @unrolled&.[](me) == :each)
        return me.parts[1].each_with_index { |x, i| yield x, from_ruby(i) }
      end
      me = real(me)
      # A tuple is gone through as a list of whatever its parts are.
      if tup?(me.type)
        return spread(me, 0).each_with_index { |x, i| yield x, from_ruby(i) } if unroll
        vs = spread(me, 0)
        t = vs.map(&:type).reduce { |a, b| join(a, b) }
        me = hold("#{arrays(t)}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t])
      end
      nope("#{show(me.type)}, gone through as a list") if any?(me.type)
      me = held(me)
      i = tmp
      @fn.depth += 1
      if hash?(me.type)
        return @fn.depth -= 1 if void?(me.type[1])
        k, v = tmp, tmp
        inner, = lines { each_time { yield V.new(k, me.type[1]), (void?(me.type[2]) ? NIL : V.new(v, me.type[2])), V.new("#{i}.to_i64() - 1", :int) } }
        emit "let #{i}: u64 = 0"
        emit "while #{i} < #{hkeys(me)}.len() {"
        emit "let #{k} = #{hkeys(me)}[#{i}]"
        emit "let #{v} = #{hvals(me)}[#{i}]" unless void?(me.type[2])
      else
        return @fn.depth -= 1 if me.type[1] == :nil
        x = tmp
        inner, = lines { each_time { yield V.new(x, me.type[1]), V.new("(#{i}.to_i64() - 1)", :int) } }
        emit "let #{i}: u64 = 0"
        emit "while #{i} < #{slot(arrays(me.type[1]), me)}.len() {"
        emit "let #{x} = #{slot(arrays(me.type[1]), me)}[#{i}]"
      end
      emit "#{i} += 1"
      @fn.lines.concat(inner)
      emit "}"
      @fn.depth -= 1
    end
    # What is done with each thing of a list: a list with nothing in it asks for none of it, so what cannot be compiled
    # is Rails' only when there is a first thing.
    def each_time
      return yield if @other_way # there is another way to be tried
      or_rails(self) { yield; NIL }
    end
    # The same, with each element as the one argument a block is given: a pair for a hash.
    def items(me, unroll: false)
      if hash?(real_type(me)) || me.type == :options
        me = real(me)
        walk(me) { |k, v, i| yield list_of([k, v]), i }
      else walk(me, unroll:) { |x, i| yield x, i } end
    end
    # A list whose kind is known only when what goes into it has been compiled.
    def gather
      got = []
      mark = "\u0004#{tmp} "
      code, = lines { yield ->(v) { v = real(v); got << v; emit "#{mark}#{got.size - 1}" } }
      t = got.map(&:type).reduce { |a, b| join(a, b) }
      return [list_of([]), code.reject { _1.start_with?(mark) }] if t.nil? || t == :never
      list = hold("#{arrays(t)}_new([])", [:arr, t])
      # What it takes to make a thing the kind the list holds is written where the thing is put in.
      [list, code.flat_map { |l| next [l] unless l.start_with?(mark); made, v = lines { coerce(got[l[mark.size..].to_i], t) }; [*made, "#{slot(arrays(t), list)}.push(#{v.code})"] }]
    end
    def splice(code) = @fn.lines.concat(code)
    def push(list, v) = emit("#{slot(arrays(list.type[1]), list)}.push(#{coerce(real(v), list.type[1]).code})")
    def elem(me) = hash?(me.type) ? [:tup, [me.type[1], me.type[2]]] : me.type[1]
    def as_list(me)
      me = real(me)
      me = need(me, :to_ary) if opt?(me.type)
      if tup?(me.type)
        vs = spread(me, 0)
        t = vs.map(&:type).reduce { |a, b| join(a, b) }
        return hold("#{arrays(t)}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t])
      end
      nope("#{show(me.type)}, where a list is wanted") if any?(me.type)
      return me unless hash?(me.type)
      list, code = gather { |add| items(me) { |x| add.(x) } }
      splice(code)
      list
    end
    def len(me) = "#{slot(arrays(me.type[1]), me)}.len()"
    def at(me, i) = "#{slot(arrays(me.type[1]), me)}[#{i}]"

    ENUM = %i[each map collect flat_map collect_concat filter_map each_with_index each_with_object group_by index_by index_with sort_by sort min_by max_by uniq sum partition zip flatten compact first last take drop
              find detect find_index index select filter reject any? all? none? one? count reduce inject tally to_set to_a entries reverse include? member? min max join empty? size length push append << concat pop shift unshift prepend
              delete delete_at delete_if insert clear dup clone freeze itself each_slice each_cons to_h then tap take_while drop_while sum minmax reverse_each map! compact! uniq! flatten! select! reject! sort! sort_by! pluck
              values_at rotate sample shuffle cycle + - & | * <=> at dig fetch slice [] second third many? excluding without including in_groups_of exclude? compact_blank]
    def arr_call(me, n, args, used)
      return super if @fn.kind == :middleware || me.type[1] == :ipnet
      list_call(me, n, args, used) || super
    end
    # What this file does for lists; the rest is as it was.
    def mine?(me, n)
      return false if @fn.kind == :middleware || me.type[1] == :ipnet
      return true if n.block.is_a?(Prism::BlockArgumentNode) || (n.block && !n.block.parameters.nil? && !n.block.parameters.is_a?(Prism::NumberedParametersNode) && (n.block.parameters.is_a?(Prism::ItParametersNode) || block_shape(n.block) != 1))
      return true if n.block && (breaks?(n.block) || nexts?(n.block.body))
      !%i[length size count empty? none? any? first last max min join include? to_a << push each map select filter reject all? find detect sum grep compact reverse take_while []].include?(n.name) ||
        (%i[first last sum max min count any? none? compact].include?(n.name) && (n.arguments || (n.block && %i[max min].include?(n.name)))) || (me.parts && me.type[1] == :mixed) || any?(me.type[1]) || tup?(me.type[1]) || hash?(me.type[1])
    end
    def nexts?(node) = node && (node.is_a?(Prism::NextNode) || (!node.is_a?(Prism::BlockNode) && !node.is_a?(Prism::LambdaNode) && node.compact_child_nodes.any? { nexts?(_1) }))
    def block_shape(b)
      p = b.parameters.parameters
      return 0 unless p
      return 2 if p.requireds.any?(Prism::MultiTargetNode) || p.optionals.any? || p.rest || p.posts.any?
      p.requireds.size
    end

    WORDS_BETWEEN = { words_connector: ", ", two_words_connector: " and ", last_word_connector: ", and " }
    TEXT_KINDS = %i[str safe sym]
    def list_call(me, n, args, used)
      blk = n.block ? blk_of(n.block) : nil
      name = n.name
      # A short list or hash written in the source, gone through by a block that does not compile for a thing known
      # only when the page runs: the block is compiled once for each thing, which is then known.
      if blk && UNROLLED.include?(name) && !(@unrolled ||= {}.compare_by_identity)[me] && (vs = written_out(me))
        # What the page has written so far is put down first: it is not written again when the block is tried again.
        flush if view?
        size, depth, vars = @fn.lines.size, @fn.depth, @fn.vars.dup
        begin
          @unrolled[me] = :tried
          strict, @other_way = @other_way, true
          return list_call(me, n, args, used)
        rescue Blocked, Refused, StaticReturn
          raise
        rescue Unsupported
          raise if @fn.lines.size < size
          @other_way = strict
          @fn.lines.slice!(size..)
          @fn.depth, @fn.vars = depth, vars
          @pending = nil
          one = V.new(nil, [:arr, :mixed], nil, [:list, vs])
          @unrolled[one] = :each
          got = begin
            list_call(one, n, args, used)
          rescue Blocked, Refused, StaticReturn
            raise
          rescue Unsupported
            raise if @other_way || @fn.lines.size < size
            # Neither way: then as a loop whose inside is Rails', which a list with nothing in it never enters.
            @fn.lines.slice!(size..)
            @fn.depth, @fn.vars = depth, vars
            @pending = nil
            @unrolled[me] = :tried
            return list_call(me, n, args, used)
          end
          return %i[each each_with_index].include?(name) ? me : got
        ensure
          @other_way = strict
          @unrolled.delete(me)
        end
      end
      me = real(me) if me.type == :options
      arg = ->(i = 0) { settle(expr(args[i])) }
      int = ->(i = 0) { v = need(arg.(i), name); v.type == :int ? v : nope("#{name}(#{show(v.type)})", n) }
      case name
      when :each_with_index, :each_slice, :each_cons, :each_entry, :with_index, :each_with_object, :map, :collect, :each, :select, :filter, :reject, :filter_map, :flat_map, :find, :detect, :reverse_each, :group_by, :partition, :min_by, :max_by, :sort_by, :find_index, :each_index, :times, :take_while, :drop_while
        # Without a block these give something to go through later; what is asked of that decides.
        if blk.nil?
          case name
          when :each_with_index, :with_index
            off = name == :with_index && args[0] ? held(int.()) : nil
            list, code = gather { |add| items(me) { |x, i| add.(list_of([x, off ? hold("(#{i.code} + #{off.code})", :int) : hold(i.code, :int)])) } }
            splice(code)
            return list
          when :each_slice, :each_cons
            return slices(as_list(me), held(int.()), name == :each_cons)
          when :each_entry, :each then return as_list(me)
          when :map, :collect, :select, :filter, :reject, :filter_map, :flat_map
            return V.new(nil, :enumerator, [name, as_list(me)]) if args.empty?
          end
          nope("`#{name}` without a block", n) unless name == :find_index && args.size == 1 || name == :each_with_object
        end
      end
      # A list of things only the compiler can hold (patterns, lambdas) is asked thing by thing, while compiling.
      if blk && me.parts && me.parts[0] == :list && me.parts[1].any? { static?(_1) && !_1.parts && _1.type != :options } && me.parts[1].size <= 64 && %i[any? all? none? find detect count select filter reject find_index].include?(name)
        vs = me.parts[1]
        case name
        when :any?, :all?, :none?
          r = tmp
          emit "let #{r} = #{name != :any?}"
          vs.each do |x|
            code, c = lines { @fn.depth += 1; t = truth(settle(call_block(blk, [x]))); @fn.depth -= 1; t }
            emit "if #{r} == #{name != :any?} {"
            splice(code)
            emit "if #{name == :all? ? "!(#{c})" : c} { #{r} = #{name == :any?} }"
            emit "}"
          end
          return V.new(r, :bool)
        when :count
          r = tmp
          emit "let #{r}: i64 = 0"
          vs.each { |x| c = truth(settle(call_block(blk, [x]))); emit "if #{c} { #{r} += 1 }" }
          return V.new(r, :int)
        else nope("`#{name}` on a list of #{show(vs.find { static?(_1) }.type)}", n) end
      end
      # grep and grep_v with a pattern: the texts it is found in, or not.
      if %i[grep grep_v].include?(name) && args.size == 1 && !blk && (pat = expr(args[0])).type == :regex
        me = as_list(me)
        return me if me.type[1] == :nil
        out = hold("#{arrays(me.type[1])}_new([])", me.type)
        walk(me) { |x| c = match_test_quiet(x, pat, n); emit "if #{name == :grep ? c.code : "!#{c.code}"} { #{slot(arrays(me.type[1]), out)}.push(#{x.code}) }" }
        return out
      end
      case name
      when :each_slice, :each_cons
        parts = slices(as_list(me), held(int.()), name == :each_cons)
        walk(parts) { |x| call_block(blk, [x]) }
        return me
      when :each, :reverse_each
        me = reversed(me) if name == :reverse_each
        items(me, unroll: true) { |x| call_block(blk, [x]) }
        return me
      when :each_with_index then items(me, unroll: true) { |x, i| call_block(blk, [x, i]) }; return me
      # list.each.with_index(1) { |x, i| }: numbered from there.
      when :with_index
        return nil unless args.size <= 1 && n.receiver.is_a?(Prism::CallNode) && n.receiver.name == :each && n.receiver.block.nil?
        off = args[0] ? held(need(settle(expr(args[0])), :with_index)) : nil
        return nil unless off.nil? || off.type == :int
        items(me, unroll: true) { |x, i| call_block(blk, [x, off ? hold("(#{i.code} + #{off.code})", :int) : i]) }
        return me
      when :each_with_object
        # Under a name of its own, so that a list or hash that is filled can learn what it holds.
        memo = set_local(:"memo_#{n.location.start_offset}", real(expr(args[0])), n)
        items(me) { |x| call_block(blk, [x, memo]) }
        return memo
      when :map, :collect, :flat_map, :collect_concat, :filter_map, :map!
        if blk.nil? && name == :map then return as_list(me) end
        list, code = gather do |add|
          items(me, unroll: true) do |x, i|
            v = call_block(blk, name == :each_with_index ? [x, i] : [x])
            case name
            when :filter_map
              v = settle(v)
              if v.type == :nil || v.type == :never then nil
              elsif opt?(v.type) then some(v) { |y| add.(y) }
              elsif v.type == :bool then emit "if #{v.code} {"; add.(V.new("true", :bool)); emit "}"
              elsif any?(v.type) then fan(v, effect: true) { |y| add.(y) unless y.type == :nil; NIL }
              else add.(v) end
            when :flat_map, :collect_concat
              v = real(v)
              # What each record has (flat_map(&:stamps)): its rows, not the query for them.
              v = real(typed_call(v, Hashes::Rewritten.new(n, [], nil, :to_a), [], true) || nope("flat_map of #{show(v.type)}", n)) if v.type.is_a?(Array) && v.type[0] == :rel
              if arr?(v.type) then walk(v) { |y| add.(y) } elsif tup?(v.type) then spread(v, 0).each { add.(_1) }
              elsif opt?(v.type) && arr?(v.type[1]) then some(held(v), -> { emit "fail cx.rt.elsewhere(\"nil among the lists of flat_map\")" }) { |l| walk(l) { |y| add.(y) } }
              elsif any?(v.type) && kinds_of(v.type).any? { arr?(_1) } then fan(v, effect: true) { |l| arr?(l.type) ? (walk(l) { |y| add.(y) } unless l.type[1] == :nil) : add.(l); NIL }
              else add.(v) end
            else add.(v) end
          end
        end
        splice(code)
        return list
      when :select, :filter, :reject, :partition, :take_while, :drop_while, :delete_if, :select!, :reject!
        me = as_list(me)
        return name == :partition ? list_of([me, me]) : me if me.type[1] == :nil
        yes, no = [1, 2].map { hold("#{arrays(me.type[1])}_new([])", me.type) }
        gone = tmp
        emit "let #{gone} = false" if %i[take_while drop_while].include?(name)
        walk(me) do |x|
          if %i[take_while drop_while].include?(name)
            code, c = lines { truth(settle(call_block(blk, [x]))) }
            emit "if !#{gone} {"
            splice(code)
            emit "if !(#{c}) { #{gone} = true } }"
            emit "if #{name == :take_while ? "#{gone} { break }" : "!#{gone} { continue }"}"
            emit "#{slot(arrays(me.type[1]), yes)}.push(#{x.code})"
          else
            c = truth(settle(call_block(blk, [x])))
            emit "if #{c} { #{slot(arrays(me.type[1]), yes)}.push(#{x.code}) } else { #{slot(arrays(me.type[1]), no)}.push(#{x.code}) }"
          end
        end
        return list_of([yes, no]) if name == :partition
        out = %i[reject delete_if reject!].include?(name) ? no : yes
        emit "#{slot(arrays(me.type[1]), me)} = #{slot(arrays(me.type[1]), out)}.clone()" if %i[delete_if select! reject!].include?(name)
        return %i[delete_if select! reject!].include?(name) ? me : out
      when :find, :detect, :find_index, :any?, :all?, :none?, :one?, :count
        if blk.nil?
          me = as_list(me)
          case name
          when :count
            return V.new(me.type[1] == :nil ? "0" : "#{len(me)}.to_i64()", :int) if args.empty?
            x = held(arg.())
            r = tmp
            emit "let #{r}: i64 = 0"
            walk(me) { |y| emit "if #{equal(y, x, false).code} { #{r} += 1 }" }
            return V.new(r, :int)
          when :any?, :none?, :all?, :one?
            nope("#{name} with a pattern", n) if args.any?
            r = tmp
            emit "let #{r}: i64 = 0"
            emit "let n#{r}: i64 = 0"
            walk(me) { |y| emit "n#{r} += 1"; emit "if #{truth(y)} { #{r} += 1 }" }
            return V.new({ any?: "(#{r} > 0)", none?: "(#{r} == 0)", all?: "(#{r} == n#{r})", one?: "(#{r} == 1)" }[name], :bool)
          when :find_index
            x = held(arg.())
            r = tmp
            emit "let #{r}: Option<i64> = .None"
            walk(me) { |y, i| emit "if #{equal(y, x, false).code} { #{r} = .Some(#{i.code})\nbreak }" }
            return V.new(r, [:opt, :int])
          else nope("#{name} without a block", n) end
        end
        t = elem(real(me).then { |m| me = m })
        r = tmp
        case name
        when :find, :detect
          got = nil
          code, = lines { items(me) { |x| c = truth(settle(call_block(blk, [x]))); got = real(x); emit "if #{c} { \u0005\nbreak }" } }
          return NIL unless got
          rt = opt(got.type)
          emit "let #{r}: #{blood(rt)} = #{zero(rt)}"
          splice(code.map { |l| l.sub("\u0005", "#{r} = #{coerce(got, rt).code}") })
          return V.new(r, rt)
        when :find_index
          emit "let #{r}: Option<i64> = .None"
          items(me) { |x, i| c = truth(settle(call_block(blk, [x]))); emit "if #{c} { #{r} = .Some(#{i.code})\nbreak }" }
          return V.new(r, [:opt, :int])
        when :count, :one?
          emit "let #{r}: i64 = 0"
          items(me) { |x| c = truth(settle(call_block(blk, [x]))); emit "if #{c} { #{r} += 1 }" }
          return name == :count ? V.new(r, :int) : V.new("(#{r} == 1)", :bool)
        else
          emit "let #{r} = #{name != :any?}"
          items(me) { |x| c = truth(settle(call_block(blk, [x]))); emit "if #{name == :all? ? "!(#{c})" : c} { #{r} = #{name == :any?}\nbreak }" }
          _ = t
          return V.new(r, :bool)
        end
      when :sum
        init = args[0] ? arg.() : nil
        got = nil
        acc = tmp
        code, = lines do
          items(me) do |x|
            v = blk ? settle(call_block(blk, [x])) : settle(x)
            # Of several kinds: the numbers are added, and any other kind is an error, as in Ruby.
            if any?(v.type) && (kinds_of(v.type) & %i[int float]).any?
              nums = kinds_of(v.type) & %i[int float]
              v = fan(v) { |y| nums.include?(y.type) ? (nums.size > 1 ? coerce(y, :float) : y) : (emit "if true { fail cx.rt.raise(.Error, \"a sum of things that are not all numbers\") }"; V.new("0", :never)) }
            end
            v = need(v, :+)
            got = got ? join(got, v.type) : (init ? join(init.type, v.type) : v.type)
            emit "\u0006#{v.type.inspect}\u0006#{v.code}"
          end
        end
        return init || from_ruby(0) unless got
        nope("the sum of #{show(got)}", n) unless %i[int float str].include?(got) || arr?(got)
        if got == :str || arr?(got)
          init or nope("a sum of #{show(got)} without a start", n)
          return list_call(me, Prism.parse("x.reduce(y) { |a, b| a + b }").value.statements.body[0].then { |c| Rewritten.new(c, [args[0]], c.block) }, [args[0]], used) unless blk
          nope("a sum of #{show(got)} with a block", n)
        end
        emit "let #{acc}: #{blood(got)} = #{init ? coerce(init, got).code : zero(got)}"
        splice(code.map { |l| next l unless l.start_with?("\u0006"); ty, c = l[1..].split("\u0006", 2); v = coerce(V.new(c, eval(ty)), got); got == :int ? "#{acc} = cx.rt.iadd(#{acc}, #{v.code})?" : "#{acc} = #{acc} + #{v.code}" })
        return V.new(acc, got)
      when :reduce, :inject
        # reduce({}, :merge), inject(:+)
        if blk.nil? && args.last.is_a?(Prism::SymbolNode)
          op = args.last.unescaped.to_sym
          blk = Blk.new(nil, nil, ->(a, b, *) { typed_call(a, Rewritten.new(n, [given(b, n)], nil, op), [given(b, n)], true) || nope("`#{op}` on #{show(a.type)}", n) })
          args = args[0..-2]
          arg = -> { expr(args[0]) }
        end
        nope("#{name} without a block", n) if blk.nil?
        # A list of things only the compiler holds (lambdas, say) is gone through while compiling.
        if me.parts && me.parts[0] == :list && me.parts[1].any? { static?(_1) }
          vs = me.parts[1].dup
          acc = args[0] ? real(expr(args[0])) : vs.shift
          vs.each { |x| acc = real(call_block(blk, [acc, x])) }
          return acc || NIL
        end
        me = as_list(me)
        return args[0] ? arg.() : NIL if me.type[1] == :nil
        start = args[0] ? real(expr(args[0])) : nil
        # The kind of what is carried along is found by going round until it settles.
        t = start ? start.type : me.type[1]
        acc = tmp
        4.times do
          held_lines, @fn.lines = @fn.lines, []
          r = nil
          walk(me) { |x| r = real(call_block(blk, [V.new(acc, t), x])) }
          @fn.lines = held_lines
          nope("#{name} of a list of #{show(me.type[1])}", n) if r.nil?
          nt = join(t, r.type)
          break if nt == t
          t = nt
        end
        if start
          emit "let #{acc}: #{blood(t)} = #{coerce(start, t).code}"
          walk(me) { |x| r = real(call_block(blk, [V.new(acc, t), x])); emit "#{acc} = #{coerce(r, t).code}" unless r.type == :never }
          return V.new(acc, t)
        end
        emit "let #{acc}: #{blood(t)} = #{zero(t)}"
        first = tmp
        emit "let #{first} = true"
        walk(me) do |x|
          code, r = lines { real(call_block(blk, [V.new(acc, t), x])) }
          emit "if #{first} { #{first} = false\n#{acc} = #{coerce(x, t).code} } else {"
          splice(code)
          emit "#{acc} = #{coerce(r, t).code}" unless r.type == :never
          emit "}"
        end
        return hold("(if #{first} { #{nothing(t)} } else { #{coerce(V.new(acc, t), opt(t)).code} })", opt(t))
      when :group_by, :index_by, :index_with, :tally, :to_h, :each_slice, :each_cons
        return keyed(me, n, args, blk)
      when :sort_by, :min_by, :max_by, :sort, :min, :max, :minmax, :uniq, :sort!, :uniq!, :sort_by!
        return ordered(me, n, args, blk)
      when :to_set then return list_call(me, Rewritten.new(n, [], nil, :uniq), [], used)
      when :to_a, :entries then return as_list(me)
      when :zip
        me = as_list(me)
        others = args.map { held(as_list(expr(_1))) }
        list, code = gather do |add|
          walk(me) do |x, i|
            add.(list_of([x, *others.map { |o| o.type[1] == :nil ? NIL : (ii = tmp; emit("let #{ii}: u64 = (#{i.code}).to_u64()"); hold("(if #{ii} < #{len(o)} { #{opt?(o.type[1]) || any?(o.type[1]) ? at(o, ii) : "Option.Some(#{at(o, ii)})"} } else { #{nothing(o.type[1])} })", opt(o.type[1]))) }]))
          end
        end
        splice(code)
        return list
      when :flatten
        nope("flatten with a depth", n) if args.any?
        list, code = gather { |add| flatten_into(as_list(me), add) }
        splice(code)
        return list
      when :compact, :compact_blank, :compact!
        me = as_list(me)
        t = me.type[1]
        return me unless opt?(t) || any?(t) || name == :compact_blank
        list, code = gather do |add|
          walk(me) do |x|
            if name == :compact_blank && opt?(t) then some(x) { |y| emit "if !(#{blank(y)}) {"; add.(y); emit "}" }
            elsif name == :compact_blank then emit "if !(#{blank(x)}) {"; add.(x); emit "}"
            elsif opt?(t) then some(x) { |y| add.(y) }
            else fan(x, effect: true) { |y| add.(y) unless y.type == :nil; NIL } end
          end
        end
        splice(code)
        return list
      when :first, :take, :last, :drop
        return (name == :first ? me.parts[1].first : me.parts[1].last) || NIL if args.empty? && me.parts && me.parts[0] == :list && me.parts[1].any? { static?(_1) }
        me = as_list(me)
        t = me.type[1]
        if args.empty?
          return NIL if t == :nil
          at_i = name == :first ? "0" : "#{len(me)} - 1"
          return hold("(if #{len(me)} > 0 { #{opt?(t) || any?(t) ? at(me, at_i) : "Option.Some(#{at(me, at_i)})"} } else { #{nothing(t)} })", opt(t))
        end
        k = held(int.())
        emit "if #{k.code} < 0 { fail cx.rt.raise(.Argument, \"negative array size\") }"
        return me if t == :nil
        out = hold("#{arrays(t)}_new([])", me.type)
        i, from, to = tmp, tmp, tmp
        emit "let n#{i}: i64 = #{len(me)}.to_i64()"
        emit "let #{from}: i64 = #{{ first: "0", take: "0", last: "std.num.max(n#{i} - #{k.code}, 0)", drop: "std.num.min(#{k.code}, n#{i})" }[name]}"
        emit "let #{to}: i64 = #{{ first: "std.num.min(#{k.code}, n#{i})", take: "std.num.min(#{k.code}, n#{i})", last: "n#{i}", drop: "n#{i}" }[name]}"
        emit "for #{i} in #{from}.to_u64()..#{to}.to_u64() { let x = #{at(me, i)}\n#{slot(arrays(t), out)}.push(x) }"
        return out
      when :second, :third then return index_of(as_list(me), from_ruby(name == :second ? 1 : 2))
      when :[], :at, :dig, :slice, :fetch
        me2 = me
        if args.size == 1 && !args[0].is_a?(Prism::RangeNode)
          i = arg.()
          return (me.parts[1][i.lit] || NIL) if me.parts && me.parts[0] == :list && i.lit.is_a?(Integer) && name != :fetch
          if i.type == :int
            r = index_of(as_list(me2), i)
            if name == :fetch
              r = held(r)
              emit "if !#{r.code}.is_some() { fail cx.rt.raise(.Error, \"index outside of array bounds\") }" if opt?(r.type)
              return opt?(r.type) ? need(r, :fetch) : r
            end
            return r
          end
        end
        return part_of(as_list(me), n, args) if (args.size == 2 || (args.size == 1 && args[0].is_a?(Prism::RangeNode))) && %i[[] slice].include?(name)
        if name == :dig && args.size >= 1
          # A list is asked by a place: by anything else it is Ruby's own error.
          i = need(arg.(), :dig)
          nope("dig(#{show(i.type)}) of a list", n) unless i.type == :int
          v = index_of(as_list(me), i)
          return v if args.size == 1
          return safe_on(v, Rewritten.new(n, args[1..], nil, :dig))
        end
      when :values_at then return list_of(args.map { index_of(as_list(me), need(settle(expr(_1)), :values_at)) })
      when :reverse then return reversed(me)
      when :include?, :member?, :exclude?
        x = arg.()
        r = if me.parts && me.parts[0] == :list && me.parts[1].size <= 16 then in_list(me, x)
            else
              x = held(x)
              l = as_list(me)
              rr = tmp
              emit "let #{rr} = false"
              walk(l) { |y| emit "if #{equal(y, x, false).code} { #{rr} = true\nbreak }" }
              V.new(rr, :bool)
            end
        return name == :exclude? ? V.new("!(#{r.code})", :bool) : r
      when :index
        return list_call(me, Rewritten.new(n, args, n.block, :find_index), args, used)
      when :empty?, :size, :length, :many?
        return from_ruby(name == :empty? ? me.parts[1].empty? : name == :many? ? me.parts[1].size > 1 : me.parts[1].size) if me.parts && me.parts[0] == :list
        me = as_list(me)
        l = me.type[1] == :nil ? "0u64" : len(me)
        return V.new(name == :empty? ? "(#{l} == 0)" : name == :many? ? "(#{l} > 1)" : "#{l}.to_i64()", name == :size || name == :length ? :int : :bool)
      when :rindex
        # The last place a thing stands, or the last the block says yes to.
        return nil unless (blk && args.empty?) || (!blk && args.size == 1)
        x = blk ? nil : held(arg.())
        r = tmp
        emit "let #{r}: Option<i64> = .None"
        items(me) { |y, i| c = blk ? truth(settle(call_block(blk, [y]))) : equal(y, x, false).code; emit "if #{c} { #{r} = .Some(#{i.code}) }" }
        return V.new(r, [:opt, :int])
      when :[]=
        # list[i] = x, for a place the list has.
        return nil unless args.size == 2
        nope("`[]=` on #{n.receiver.slice}: a constant's list is not changed while the app serves", n) if n.receiver.is_a?(Prism::ConstantReadNode) || n.receiver.is_a?(Prism::ConstantPathNode)
        me = held(settle(me))
        return nil unless arr?(me.type)
        i = settle(expr(args[0]))
        return nil unless i.type == :int
        i = held(i)
        v = real(expr(args[1]))
        t = me.type[1]
        want = t == :nil ? v.type : join(t, v.type)
        if want != t
          grow(n, [:arr, want]) or nope("a list of #{show(t)} that is given #{show(v.type)}", n)
          return v
        end
        v = held(v)
        at_ = tmp
        emit "let #{at_}: i64 = if #{i.code} < 0 { #{len(me)}.to_i64() + #{i.code} } else { #{i.code} }"
        emit "if #{at_} < 0 || #{at_} >= #{len(me)}.to_i64() { fail cx.rt.elsewhere(\"a list given something past its end\") }"
        emit "#{slot(arrays(t), me)}[#{at_}.to_u64()] = #{coerce(v, t).code}"
        return v
      when :to_sentence
        # "a, b and c", with the words of the page's language between unless others are given.
        o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
        nope("to_sentence with #{(o.keys - WORDS_BETWEEN.keys - [:locale]).join(", ")}", n) unless args.size <= 1 && (args.empty? || args.last.is_a?(Prism::KeywordHashNode)) && (o.keys - WORDS_BETWEEN.keys - [:locale]).empty?
        named = o[:locale] && (o[:locale].lit.is_a?(Symbol) || o[:locale].lit.is_a?(String)) ? o[:locale].lit.to_sym : nil
        nope("to_sentence in a language that is worked out", n) if o[:locale] && !(named && langs.include?(named))
        # The words between are the language's own: the page's, or the one that is named.
        own = ->(k) { said = -> { from_ruby(WORDS_BETWEEN.merge(I18n.t(:"support.array", locale: t_lang, default: {}).slice(*WORDS_BETWEEN.keys))[k].to_s) }; held(named ? in_lang(named, &said) : by_lang(&said)) }
        words, two, last = WORDS_BETWEEN.keys.map { |k| w = o[k] ? held(settle(o[k])) : own.(k); TEXT_KINDS.include?(w.type) ? w : nope("#{k}: #{show(w.type)}", n) }
        l = as_list(me)
        return from_ruby("") if l.type[1] == :nil
        texts = held(list_call(l, Rewritten.new(n, [], Blk.new(nil, nil, ->(x, *) { settle(V.new(nil, :str, nil, [x])) }), :map), [], true))
        at_, i_ = tmp, tmp
        count = "#{slot(arrays(:str), texts)}.len()"
        emit "let #{at_} = cx.rt.begin()"
        emit "for #{i_} in 0..#{count} {"
        emit "if #{i_} > 0 { cx.rt.add(if #{i_} + 1 < #{count} { #{words.code} } else if #{count} == 2 { #{two.code} } else { #{last.code} }) }"
        emit "cx.rt.add(#{slot(arrays(:str), texts)}[#{i_}])"
        emit "}"
        return hold("cx.rt.done(#{at_})", :str)
      when :join
        sep = args[0] ? arg.() : from_ruby("")
        sep = sep.type == :nil ? from_ruby("") : opt?(sep.type) ? hold("(#{sep.code} ?? #{text("")})", :str) : sep
        at_ = tmp
        first = tmp
        me = list_call(me, Rewritten.new(n, [], Blk.new(nil, nil, ->(x, *) { worded(real(x)) }), :map), [], used) if wordy?(elem(real_type(me) == me.type ? me : real(me).then { |m| me = m }))
        # A JSON value's text may have to be made (a text written with \" in it), an address's always is: that cannot be done inside the text
        # being built, so the texts are made first and joined after.
        kinds = ->(t) { any?(t) ? kinds_of(t).flat_map { kinds[_1] } : opt?(t) ? kinds[t[1]] : arr?(t) ? kinds[t[1]] : tup?(t) ? t[1].flat_map { kinds[_1] } : [t] }
        if real_type(me).is_a?(Array) && kinds[real_type(me)].any? { |t| !Runs::AS_IT_LIES.include?(t) }
          texts = new_list(:str)
          gather_text = ->(x) do
            x = real(x)
            if arr?(x.type) then walk(x) { |y| gather_text.(y) }
            elsif tup?(x.type) then spread(x, 0).each { gather_text.(_1) }
            else emit "#{slot(arrays(:str), texts)}.push(#{settle(V.new(nil, :str, nil, [as_text(x)])).code})" end
          end
          items(me) { |x| gather_text.(x) }
          me = texts
        end
        emit "let #{at_} = cx.rt.begin()"
        emit "let #{first} = true"
        joiner = ->(x) do
          x = real(x)
          if arr?(x.type) then walk(x) { |y| joiner.(y) }
          elsif tup?(x.type) then spread(x, 0).each { joiner.(_1) }
          else
            emit "if #{first} { #{first} = false } else { cx.rt.add(#{sep.code}) }"
            # A number with a point is written straight into the text that is being built.
            x.type == :float ? emit("cx.rt.add_float(#{x.code})?") : add_text(as_text(x))
          end
        end
        items(me) { |x| joiner.(x) }
        return hold("cx.rt.done(#{at_})", :str)
      when :push, :append, :<<, :concat, :unshift, :prepend, :insert, :pop, :shift, :delete, :clear, :delete_if, :select!, :reject!, :map!, :uniq!, :sort!, :compact!
        # What a constant holds is there for every request: it may not be changed by one.
        nope("`#{name}` on #{n.receiver.slice}: a constant's list is not changed while the app serves", n) if n.receiver.is_a?(Prism::ConstantReadNode) || n.receiver.is_a?(Prism::ConstantPathNode)
      end
      case name
      when :push, :append, :<<, :concat, :unshift, :prepend, :insert
        me = held(settle(me))
        vals = name == :concat ? [] : (name == :insert ? args[1..] : args).map { real(expr(_1)) }
        t = me.type[1]
        vals += args.map { o = as_list(expr(_1)); !o.type.is_a?(Array) || o.type[1] == :nil ? nil : V.new("0", o.type[1]) }.compact if name == :concat
        want = vals.map(&:type).reduce(t == :nil ? nil : t) { |a, b| a.nil? ? b : join(a, b) }
        vals = [] if name == :concat
        if want && want != t
          grow(n, [:arr, want]) or nope("a list of #{show(t)} that is given #{show(want)}", n)
          return me
        end
        return me if t == :nil
        case name
        when :concat then args.each { |a| o = as_list(expr(a)); next unless o.type.is_a?(Array); walk(o) { |y| emit "#{slot(arrays(t), me)}.push(#{coerce(y, t).code})" } }
        when :unshift, :prepend then vals.reverse_each { |v| emit "let _ = try #{slot(arrays(t), me)}.insert(0, #{coerce(v, t).code})" }
        when :insert
          at_i = held(int.())
          emit "if #{at_i.code} < 0 || #{at_i.code}.to_u64() > #{len(me)} { fail cx.rt.elsewhere(\"insert outside a list\") }"
          vals.reverse_each { |v| emit "let _ = try #{slot(arrays(t), me)}.insert(#{at_i.code}.to_u64(), #{coerce(v, t).code})" }
        else vals.each { |v| emit "#{slot(arrays(t), me)}.push(#{coerce(v, t).code})" } end
        return me
      when :pop, :shift
        nope("#{name} with a count", n) if args.any?
        me = held(settle(me))
        t = me.type[1]
        return NIL if t == :nil
        r = tmp
        emit "let #{r}: #{blood(opt(t))} = #{zero(opt(t))}"
        emit "if #{len(me)} > 0 { let x = #{at(me, name == :pop ? "#{len(me)} - 1" : "0")}\nlet _ = try #{slot(arrays(t), me)}.remove(#{name == :pop ? "#{len(me)} - 1" : "0"})\n#{r} = #{coerce(V.new("x", t), opt(t)).code} }"
        return V.new(r, opt(t))
      when :delete
        me = held(settle(me))
        t = me.type[1]
        x = held(arg.())
        return NIL if t == :nil
        keep = hold("#{arrays(t)}_new([])", me.type)
        r = tmp
        emit "let #{r} = false"
        walk(me) { |y| emit "if #{equal(y, x, false).code} { #{r} = true } else { #{slot(arrays(t), keep)}.push(#{y.code}) }" }
        emit "if #{r} { #{slot(arrays(t), me)} = #{slot(arrays(t), keep)}.clone() }"
        return hold("(if #{r} { #{coerce(x, opt(x.type)).code} } else { #{nothing(x.type)} })", opt(x.type))
      when :clear then me = held(settle(me)); emit("#{slot(arrays(me.type[1]), me)}.truncate(0)") unless me.type[1] == :nil; return me
      when :dup, :clone then me = as_list(me); return me.type[1] == :nil ? me : copy_list(me)
      # A list of things that cannot be changed where they stand is copied through by copying the list.
      when :deep_dup
        me = as_list(me)
        return me.type[1] == :nil ? me : copy_list(me) if args.empty? && (%i[str safe sym int float bool time date json jsonx].include?(bare(me.type[1])) || (bare(me.type[1]).is_a?(Array) && bare(me.type[1])[0] == :enum))
      when :freeze, :itself then return me
      when :+, :-, :&, :|, :excluding, :without, :including
        me = as_list(me)
        o = name == :including || name == :excluding || name == :without ? (args.size == 1 && arr?(real_type(expr(args[0]))) ? as_list(expr(args[0])) : real(list_of(args.map { real(expr(_1)) }))) : as_list(expr(args[0]))
        o = held(o)
        list, code = gather do |add|
          case name
          when :+, :including then walk(me) { |x| add.(x) }; walk(o) { |x| add.(x) }
          when :-, :excluding, :without, :&
            walk(me) do |x|
              hit = tmp
              emit "let #{hit} = false"
              walk(o) { |y| emit "if #{equal(x, y, false).code} { #{hit} = true\nbreak }" }
              emit "if #{name == :& ? hit : "!#{hit}"} {"
              add.(x)
              emit "}"
            end
          when :| then walk(me) { |x| add.(x) }; walk(o) { |x| add.(x) }
          end
        end
        splice(code)
        return %i[& |].include?(name) ? ordered(list, Rewritten.new(n, [], nil, :uniq), [], nil) : list
      when :*
        s = arg.()
        return list_call(me, Rewritten.new(n, args, nil, :join), args, used) if %i[str safe].include?(s.type)
      when :then, :yield_self then return call_block(blk, [me])
      when :tap then call_block(blk, [me]); return me
      when :in_groups_of, :cycle, :sample, :shuffle, :rotate then nope("`#{name}` on a list", n)
      when :pluck
        keys = args.map { expr(_1).lit or nope("pluck with a name that is worked out", n) }
        list, code = gather { |add| items(me) { |x| vs = keys.map { |k| typed_call(x, Prism.parse("x[:#{k}]").value.statements.body[0].then { |c| Rewritten.new(c, c.arguments.arguments, nil) }, Prism.parse("x[#{k.inspect}]").value.statements.body[0].arguments.arguments, true) }; add.(vs.size == 1 ? vs[0] : list_of(vs)) } }
        splice(code)
        return list
      end
      nil
    end
    # The list cut into pieces of `k`, or every run of `k` neighbours.
    def slices(me, k, cons)
      emit "if #{k.code} <= 0 { fail cx.rt.raise(.Argument, \"invalid slice size\") }"
      t = me.type[1]
      return list_of([]) if t == :nil
      out = hold("#{arrays(me.type)}_new([])", [:arr, me.type])
      i, j = tmp, tmp
      emit "let #{i}: u64 = 0"
      emit "while #{i} #{cons ? "+ #{k.code}.to_u64() <=" : "<"} #{len(me)} {"
      part = hold("#{arrays(t)}_new([])", me.type)
      emit "for #{j} in #{i}..std.num.min(#{i} + #{k.code}.to_u64(), #{len(me)}) { let x = #{at(me, j)}\n#{slot(arrays(t), part)}.push(x) }"
      emit "#{slot(arrays(me.type), out)}.push(#{part.code})"
      emit "#{i} += #{cons ? "1" : "#{k.code}.to_u64()"}"
      emit "}"
      out
    end
    # `map.with_index(1) { |x, i| ... }`: the method named first, with each element and its place.
    def enumerator_call(me, n, args, used)
      op, list = me.lit
      case n.name
      when :with_index, :each_with_index
        off = n.name == :with_index && args[0] ? held(need(settle(expr(args[0])), :with_index)) : nil
        blk = blk_of(n.block) or nope("with_index without a block", n)
        pairs, code = gather { |add| walk(list) { |x, i| add.(list_of([x, off ? hold("(#{i.code} + #{off.code})", :int) : hold(i.code, :int)])) } }
        splice(code)
        r = list_call(pairs, Rewritten.new(n, [], blk, op), [], used)
        return r if %i[map collect filter_map flat_map].include?(op)
        list_call(r, Rewritten.new(n, [], Blk.new(nil, nil, ->(p, *) { spread(p, 2)[0] }), :map), [], used)
      when :to_a, :entries then list
      when :size, :count then list_call(list, Rewritten.new(n, [], nil, :size), [], used)
      when :with_object then nope("with_object", n)
      end
    end
    # A call the compiler makes of another: the same place in the source, another name or other arguments.
    Rewritten = Struct.new(:node, :args, :block, :as) do
      def name = as || node.name
      def arguments_nodes = args
      def arguments = args.empty? ? nil : Struct.new(:arguments).new(args)
      def slice = node.slice
      def location = node.location
      def receiver = node.receiver
      def safe_navigation? = false
      def is_a?(k) = k == Prism::CallNode || super
    end
    def some_of(x) = (t = tmp; emit("let .Some(#{t}) = #{x.code} else { continue }"); V.new(t, x.type[1]))
    def as_text(x) = x
    def reversed(me)
      me = as_list(me)
      return me if me.type[1] == :nil
      out = hold("#{arrays(me.type[1])}_new([])", me.type)
      i = tmp
      emit "let #{i} = #{len(me)}"
      emit "while #{i} > 0 { #{i} -= 1\nlet x = #{at(me, i)}\n#{slot(arrays(me.type[1]), out)}.push(x) }"
      out
    end
    def flatten_into(l, add)
      one = ->(x) do
        x = real(x)
        if arr?(x.type) then flatten_into(x, add) elsif tup?(x.type) then spread(x, 0).each { one.(_1) }
        elsif opt?(x.type) && (arr?(x.type[1]) || tup?(x.type[1])) then some(held(x), -> { emit "fail cx.rt.elsewhere(\"nil among the lists of flatten\")" }) { |l| one.(l) }
        elsif any?(x.type) && kinds_of(x.type).any? { arr?(_1) || tup?(_1) } then fan(x, effect: true) { |y| one.(y); NIL }
        else add.(x) end
      end
      walk(l) { |x| one.(x) }
    end
    def index_of(me, i)
      return NIL if me.type[1] == :nil
      me = held(me)
      t = me.type[1]
      i = held(i)
      nope("a list asked by #{show(i.type)}, which is no place in it") unless i.type == :int
      at_ = tmp
      emit "let #{at_}: i64 = if #{i.code} < 0 { #{len(me)}.to_i64() + #{i.code} } else { #{i.code} }"
      hold("(if #{at_} >= 0 && #{at_} < #{len(me)}.to_i64() { #{opt?(t) || any?(t) ? at(me, "#{at_}.to_u64()") : "Option.Some(#{at(me, "#{at_}.to_u64()")})"} } else { #{nothing(t)} })", opt(t))
    end
    # list[from, count] and list[a..b], as Ruby cuts them: nil when the start is past the end.
    def part_of(me, n, args)
      return NIL if me.type[1] == :nil
      me = held(me)
      t = me.type[1]
      ln = tmp
      emit "let #{ln}: i64 = #{len(me)}.to_i64()"
      from, count = tmp, tmp
      if args.size == 2
        a, c = args.map { held(need(settle(expr(_1)), :[])) }
        emit "let #{from}: i64 = if #{a.code} < 0 { #{ln} + #{a.code} } else { #{a.code} }"
        emit "let #{count}: i64 = #{c.code}"
      else
        r = args[0]
        a = r.left ? held(need(settle(expr(r.left)), :[])) : from_ruby(0)
        emit "let #{from}: i64 = if #{a.code} < 0 { #{ln} + #{a.code} } else { #{a.code} }"
        if r.right
          b = held(need(settle(expr(r.right)), :[]))
          emit "let #{count}: i64 = (if #{b.code} < 0 { #{ln} + #{b.code} } else { #{b.code} }) - #{from} + #{r.exclude_end? ? 0 : 1}"
        else emit "let #{count}: i64 = #{ln} - #{from}" end
      end
      out = tmp
      emit "let #{out}: Option<u32> = .None"
      emit "if #{from} >= 0 && #{from} <= #{ln} && #{count} >= 0 {"
      l = hold("#{arrays(t)}_new([])", me.type)
      i = tmp
      emit "for #{i} in #{from}.to_u64()..std.num.min(#{from} + #{count}, #{ln}).to_u64() { let x = #{at(me, i)}\n#{slot(arrays(t), l)}.push(x) }"
      emit "#{out} = .Some(#{l.code})"
      emit "}"
      emit "if #{from} >= 0 && #{from} <= #{ln} && #{count} < 0 && #{args.size == 1} { #{out} = .Some(#{arrays(t)}_new([])) }"
      V.new(out, [:opt, me.type])
    end

    # group_by, index_by, tally, to_h: a hash made from a list.
    def keyed(me, n, args, blk)
      name = n.name
      case name
      when :each_slice, :each_cons then nope("`#{name}`", n)
      when :to_h
        rows = []
        code, = lines do
          items(me, unroll: true) do |x|
            pair = blk ? call_block(blk, [x]) : x
            k, v = spread(pair, 2)
            k, v = settle(k || NIL), real(v || NIL)
            rows << [k, v]
            emit "\u0007#{rows.size - 1}"
          end
        end
        return V.new(nil, :options, {}) if rows.empty? && false
        # Pairs that are there already keep a key that is nil; one that a block makes is taken to be there, or it is Rails'.
        nils = blk.nil?
        kt = rows.map { nils ? _1[0].type : bare_some(_1[0].type) }.reduce { |a, b| join(a, b) } || :nil
        vt = rows.map { _1[1].type }.reduce { |a, b| join(a, b) } || :nil
        kt = [:opt, :str] if kt == :nil && rows.any?
        h = hash_new(kt, vt)
        code.each do |l|
          next @fn.lines << l unless l.start_with?("\u0007")
          k, v = rows[l[1..].to_i]
          # to_h { ... }.except(nil): a pair whose key is nil is left out, as it is in the end.
          if opt?(k.type) && @nil_keys_out && n.name == :to_h && n.location.end_offset == @nil_keys_out then some(k) { |y| hash_put(h, y, v) }; next end
          k = need(k, :to_h) if opt?(k.type) && !nils
          hash_put(h, k, v)
        end
        return h
      when :tally
        me = as_list(me)
        h = hash_new(me.type[1], :int)
        walk(me) { |x| at_ = hash_at(h, x); emit "if #{at_} >= 0 { #{hvals(h)}[#{at_}.to_u64()] += 1 } else { #{hkeys(h)}.push(#{x.code})\n#{hvals(h)}.push(1) }" } unless me.type[1] == :nil
        return h
      end
      rows = []
      code, = lines do
        items(me) do |x|
          k = settle(call_block(blk, [x]))
          rows << [k, real(x)]
          emit "\u0007#{rows.size - 1}"
        end
      end
      return hash_new(:nil, :nil) if rows.empty?
      if name == :index_with
        kt = rows.map { _1[1].type }.reduce { |a, b| join(a, b) }
        # index_with { {} }: each its own hash of the program, to be filled later.
        vt = rows.map { _1[0].type == :options ? real_type(_1[0]) : _1[0].type }.reduce { |a, b| join(a, b) }
        h = hash_new(kt, vt)
        code.each { |l| next @fn.lines << l unless l.start_with?("\u0007"); k, x = rows[l[1..].to_i]; hash_put(h, x, k) }
        return h
      end
      kt = rows.map { _1[0].type }.reduce { |a, b| join(a, b) }
      et = rows.map { _1[1].type }.reduce { |a, b| join(a, b) }
      h = hash_new(kt, name == :group_by ? [:arr, et] : et)
      code.each do |l|
        next @fn.lines << l unless l.start_with?("\u0007")
        k, x = rows[l[1..].to_i]
        next hash_put(h, k, x) if name == :index_by
        k = held(coerce(k, kt))
        at_ = hash_at(h, k)
        emit "if #{at_} < 0 {"
        fresh = hold("#{arrays(et)}_new([])", [:arr, et])
        emit "#{hkeys(h)}.push(#{k.code})\n#{hvals(h)}.push(#{fresh.code})\n#{at_} = #{hkeys(h)}.len().to_i64() - 1 }"
        emit "#{arrays(et)}[#{hvals(h)}[#{at_}.to_u64()].to_u64()].push(#{coerce(x, et).code})"
      end
      h
    end
    def bare_some(t) = t

    # sort, sort_by, min_by, max_by, uniq: the order of things. Sorting keeps equal things in the order they came.
    def ordered(me, n, args, blk)
      name = n.name.to_s.chomp("!").to_sym
      me0 = me
      me = held(as_list(me))
      t = me.type[1]
      return (%i[min max min_by max_by].include?(name) ? NIL : name == :minmax ? list_of([NIL, NIL]) : me) if t == :nil
      nope("`#{name}` with arguments", n) if args.any?
      keys = nil
      if blk && name != :sort
        ks = []
        code, = lines { walk(me) { |x| k = real(call_block(blk, [x])); ks << k; emit "\u0008#{ks.size - 1}" } }
        kt = ks.map(&:type).reduce { |a, b| join(a, b) }
        keys = hold("#{arrays(kt)}_new([])", [:arr, kt])
        splice(code.map { |l| l.start_with?("\u0008") ? "#{slot(arrays(kt), keys)}.push(#{coerce(ks[l[1..].to_i], kt).code})" : l })
      else
        nope("sort with a block", n) if blk
        keys = me
      end
      kt = keys.type[1]
      if name == :uniq
        out = hold("#{arrays(t)}_new([])", me.type)
        seen = hold("#{arrays(kt)}_new([])", keys.type)
        walk(me) do |x, i|
          k = hold("#{at(keys, "#{i.code}.to_u64()")}", kt)
          hit = tmp
          emit "let #{hit} = false"
          walk(seen) { |y| emit "if #{equal(y, k, false).code} { #{hit} = true\nbreak }" }
          emit "if !#{hit} { #{slot(arrays(kt), seen)}.push(#{k.code})\n#{slot(arrays(t), out)}.push(#{x.code}) }"
        end
        emit "#{slot(arrays(t), me)} = #{slot(arrays(t), out)}.clone()" if n.name == :uniq!
        return n.name == :uniq! ? me : out
      end
      less = order_fn(kt, n)
      case name
      when :min, :max, :min_by, :max_by, :minmax
        pick = ->(want_max) do
          best = tmp
          emit "let #{best}: i64 = 0 - 1"
          i = tmp
          emit "for #{i} in 0..#{len(keys)} {"
          emit "if #{best} < 0 { #{best} = #{i}.to_i64() } else {"
          a, b = at(keys, "#{best}.to_u64()"), at(keys, i)
          emit "let c = #{less}(mut cx, #{want_max ? "#{a}, #{b}" : "#{b}, #{a}"})?"
          emit "if c < 0 { #{best} = #{i}.to_i64() } }"
          emit "}"
          hold("(if #{best} >= 0 { #{opt?(t) || any?(t) ? at(me, "#{best}.to_u64()") : "Option.Some(#{at(me, "#{best}.to_u64()")})"} } else { #{nothing(t)} })", opt(t))
        end
        return list_of([pick.(false), pick.(true)]) if name == :minmax
        r = pick.(%i[max max_by].include?(name))
        sure = me0.parts && me0.parts[0] == :list && me0.parts[1].any? && !opt?(t) && !any?(t)
        return sure ? hold("(#{r.code} ?? #{zero(t)})", t) : r
      else
        # A merge sort over places, so that equal keys stay in their order.
        idx, buf, w = tmp, tmp, tmp
        out = hold("#{arrays(t)}_new([])", me.type)
        # In a scope of their own: a list that is still there has to be cleared away at every error that follows, and a
        # long method with a dozen of them took Blood more memory than a machine has.
        emit "{"
        emit "let #{idx}: Vec<u64> = []"
        emit "let #{buf}: Vec<u64> = []"
        emit "for i in 0..#{len(keys)} { #{idx}.push(i)\n#{buf}.push(i) }"
        emit "let #{w}: u64 = 1"
        emit "while #{w} < #{idx}.len() {"
        emit "let lo: u64 = 0"
        emit "while lo < #{idx}.len() {"
        emit "let mid = std.num.min(lo + #{w}, #{idx}.len())"
        emit "let hi = std.num.min(lo + 2 * #{w}, #{idx}.len())"
        emit "let i = lo"
        emit "let j = mid"
        emit "let k = lo"
        emit "while i < mid && j < hi {"
        emit "let c = #{less}(mut cx, #{at(keys, "#{idx}[j]")}, #{at(keys, "#{idx}[i]")})?"
        emit "if c < 0 { #{buf}[k] = #{idx}[j]\nj += 1 } else { #{buf}[k] = #{idx}[i]\ni += 1 }"
        emit "k += 1 }"
        emit "while i < mid { #{buf}[k] = #{idx}[i]\ni += 1\nk += 1 }"
        emit "while j < hi { #{buf}[k] = #{idx}[j]\nj += 1\nk += 1 }"
        emit "lo += 2 * #{w} }"
        emit "for i in 0..#{idx}.len() { #{idx}[i] = #{buf}[i] }"
        emit "#{w} = #{w} * 2 }"
        emit "for i in 0..#{idx}.len() { let x = #{at(me, "#{idx}[i]")}\n#{slot(arrays(t), out)}.push(x) }"
        emit "}"
        emit "#{slot(arrays(t), me)} = #{slot(arrays(t), out)}.clone()" if n.name.end_with?("!")
        n.name.end_with?("!") ? me : out
      end
    end
    # A function that compares two values of a kind as `<=>` does: below zero, zero or above. What cannot be compared
    # is an error, as in Ruby.
    def order_fn(t, n)
      name = "cmp_#{fn_id([:cmp, t])}"
      key = [:cmp, t]
      return name if @fns.key?(key)
      function(key, name, args: { a: t, b: t }, file: @fn.file, mod: Object, kind: :module) do
        a, b = V.new("v_a", t), V.new("v_b", t)
        learn([:ret, key], :int)
        compare(a, b, n)
      end
      name
    end
    def compare(a, b, n)
      t = a.type
      fail_ = -> { emit "if true { fail cx.rt.raise(.Argument, \"comparison failed\") }"; V.new("0", :never) }
      case t
      when :int, :time, :date then V.new("(if #{a.code} < #{b.code} { 0 - 1 } else if #{a.code} > #{b.code} { 1 } else { 0 })", :int)
      when :float then emit "if #{a.code} != #{a.code} || #{b.code} != #{b.code} { fail cx.rt.raise(.Argument, \"comparison of Float with Float failed\") }"; V.new("(if #{a.code} < #{b.code} { 0 - 1 } else if #{a.code} > #{b.code} { 1 } else { 0 })", :int)
      when :str, :sym, :safe then hold("text_cmp(mut cx, #{a.code}, #{b.code})", :int)
      when :bool then emit "if #{a.code} != #{b.code} { fail cx.rt.raise(.Argument, \"comparison of true with false failed\") }"; V.new("0", :int)
      else
        if opt?(t)
          a, b = held(a), held(b)
          r = tmp
          emit "let #{r}: i64 = 0"
          emit "if #{a.code} is .Some(p) { if #{b.code} is .Some(q) {"
          c = compare(V.new("p", t[1]), V.new("q", t[1]), n)
          emit "#{r} = #{c.code}"
          emit "} else { fail cx.rt.raise(.Argument, \"comparison with nil failed\") } } else if #{b.code}.is_some() { fail cx.rt.raise(.Argument, \"comparison of NilClass failed\") }"
          return V.new(r, :int)
        end
        if tup?(t) || arr?(t)
          r = tmp
          emit "let #{r}: i64 = 0"
          if tup?(t)
            xs, ys = spread(a, 0), spread(b, 0)
            xs.zip(ys).each { |x, y| emit "if #{r} == 0 {"; c = compare(x, y, n); emit "#{r} = #{c.code}"; emit "}" }
          else
            return V.new("0", :int) if t[1] == :nil
            i = tmp
            emit "let #{i}: u64 = 0"
            emit "while #{r} == 0 && #{i} < #{len(a)} && #{i} < #{len(b)} {"
            c = compare(hold(at(a, i), t[1]), hold(at(b, i), t[1]), n)
            emit "#{r} = #{c.code}"
            emit "#{i} += 1 }"
            emit "if #{r} == 0 { #{r} = if #{len(a)} < #{len(b)} { 0 - 1 } else if #{len(a)} > #{len(b)} { 1 } else { 0 } }"
          end
          return V.new(r, :int)
        end
        if any?(t)
          same_kind = kinds_of(t).map { |m| "(#{a.code} is #{m == :nil ? ".N" : ".K#{kind_id(m)}(_)"} && #{b.code} is #{m == :nil ? ".N" : ".K#{kind_id(m)}(_)"})" }
          nums = kinds_of(t) & %i[int float]
          return fan(a) { |x| fan(b) { |y| x.type == y.type && x.type != :nil ? compare(x, y, n) : (nums.include?(x.type) && nums.include?(y.type) ? compare(coerce(x, :float), coerce(y, :float), n) : %i[time moment ztime].include?(x.type) && %i[time moment ztime].include?(y.type) ? compare(x, y, n) : fail_.()) } }.then { |r| _ = same_kind; r }
        end
        if inst?(t) && (d = @app.find_def(klass(t), :<=>))
          r = call_def(d, a, [b], d.node, kind: :object, mod: d.owner, cls: t[1], blk: nil)
          r = need(r, :<=>)
          return r
        end
        nope("comparing #{show(t)}", n)
      end
    end
  end
  class Compiler
    prepend Hashes
  end
end
