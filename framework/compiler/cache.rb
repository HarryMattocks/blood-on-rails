module Bor
  # Rails.cache as Rails keeps it (runtime/cache.blood): Solid Cache in its table, MemoryStore in a store of the
  # program's own, NullStore nowhere. What kind of store it is and how it is set is asked of Rails at the build and
  # must be the same at every start; where Solid Cache's database is, is asked at the start.
  #
  # A value goes into the cache as Marshal writes it and comes out as the kind the code at that place makes: the block
  # of `fetch` says what kind that is. `read` alone cannot know, so it takes a text, a number, true, false, a symbol
  # or nil; anything else there is Rails' to read. A value of a kind Marshal is not written for here (a record, HTML)
  # does not compile.
  module Cached
    STORES = { "solid" => 1, "memory" => 2, "null" => 3 }
    PLAIN = %i[nil bool int float str sym safe]

    def cache_store
      @cache_store ||= begin
        how = facts.answer(["cache", "store"])
        facts.same(["cache", "store"], "how Rails.cache is kept")
        how
      end
    end
    def cache_kept?(n = nil)
      how = cache_store
      nope("Rails.cache kept by #{how["class"]}#{": #{how["why"]}" if how["why"]}", n) unless STORES.key?(how["kind"])
      # Rails.cache in memory is kept as MemoryStore keeps it: its size, pruned as it prunes, uncompressed.
      nope("Rails.cache in memory that compresses what it keeps", n) if how["kind"] == "memory" && how["compress"]
      true
    end
    # Sets the store up once, where a request first asks for it.
    def cache_ready
      cache_kept?
      @cache_used = true
      emit "cache_ready(mut cx)"
    end
    def cache_ready_fn
      how = cache_store
      place = how["own_db"] ? facts.value(["cache", "place"], "where the cache's database is", "O") : nil
      nope("the place of the cache's database") if how["own_db"] && place.nil?
      lines = ["fn cache_ready(mut cx: Cx) {", "if cx.rt.cache.kind != 0 { return }", "cx.rt.cache.kind = #{STORES.fetch(how["kind"])}"]
      lines << "cx.rt.cache.prefix = #{q(how["namespace"].to_s)}"
      lines << "cx.rt.cache.compress = #{how["compress"] ? "true" : "false"}" << "cx.rt.cache.threshold = #{how["threshold"].to_i}"
      lines << "cx.rt.cache.expires_in = #{how["expires_in"] ? how["expires_in"].to_f : "0.0 - 1.0"}"
      if how["kind"] == "memory"
        # Rails.cache in memory is kept as MemoryStore keeps it: its size, pruned as it prunes, uncompressed.
        lines << "cx.rt.own_limit_of(0 - 1, #{how["size"].to_i})" << "cx.rt.own_prune_time_of(0 - 1, #{how["prune"].to_f})"
      end
      if how["kind"] == "solid"
        lines << "cx.rt.cache.max_key = #{how["max_key"].to_i}" << "cx.rt.cache.sha_keys = #{how["sha_keys"] ? "true" : "false"}"
        lines << "cx.rt.cache.table = #{q(how["table"])}" << "cx.rt.cache.pg = #{how["adapter"] == "pg" ? "true" : "false"}"
        lines << "cx.rt.cache.own_db = true" << "cx.rt.cache.place = match cx.facts.opt(#{place}) { .Some(s) => cx.rt.owned(s), .None => \"\" }" if how["own_db"]
      end
      (lines << "}").join("\n")
    end
    def state
      r = super
      r[3] << cache_ready_fn if @cache_used
      r
    end
    def keeping(fields, fresh, reset)
      super
      reset << "cx.rt.cache_fresh()"
    end

    # ---------- keys ----------

    # The key as ActiveSupport expands it: a list's things with / between, anything else as to_param has it.
    def cache_name(v, n)
      v = real(v) unless v.parts && v.parts[0] == :list
      if v.parts && v.parts[0] == :list
        return cache_name(v.parts[1][0], n) if v.parts[1].size == 1
        nope("an empty list as a cache key", n) if v.parts[1].empty?
        return V.new(nil, :str, nil, squeeze(v.parts[1].flat_map.with_index { |x, i| [*("/" if i.positive?), cache_part(x, n, true)] }))
      end
      if tup?(v.type)
        return V.new(nil, :str, nil, squeeze(spread(v, 0).flat_map.with_index { |x, i| [*("/" if i.positive?), cache_part(x, n, true)] }))
      end
      cache_part(v, n, false).then { _1.is_a?(String) ? from_ruby(_1) : _1 }
    end
    def cache_part(v, n, inside)
      v = settle(v)
      return v.lit.to_s if v.lit.is_a?(String) || v.lit.is_a?(Symbol) || v.lit.is_a?(Integer)
      return (inside ? "" : nope("nil as a cache key", n)) if v.type == :nil
      case v.type
      when :str, :sym, :int then V.new(v.code, v.type == :sym ? :str : v.type)
      when :bool then V.new(nil, :str, nil, [v])
      else
        # Nil inside a list is nothing between its strokes; alone it is no key.
        return hold("(#{v.code} ?? #{text("")})", :str) if inside && [[:opt, :str], [:opt, :sym]].include?(v.type)
        return hold("(match #{v.code} { .Some(x) => cx.rt.digits_str(x, 1), .None => #{text("")} })", :str) if inside && v.type == [:opt, :int]
        # A moment as it is written, and a list within the list with the same strokes between.
        return v.type == :time ? time_words(v) : settle(to_text(v)) if %i[time ztime date].include?(v.type)
        return settle(V.new(nil, :str, nil, squeeze(spread(v, 0).flat_map.with_index { |x, i| [*("/" if i.positive?), cache_part(x, n, true)] }))) if inside && tup?(v.type)
        return fan(v) { |x| z = cache_part(x, n, inside); z.is_a?(String) ? from_ruby(z) : settle(V.new(nil, :str, nil, [z])) } if any?(v.type)
        if inside && opt?(v.type)
          v = held(v)
          r, x = hold(text(""), :str), tmp
          code, y = lines { z = cache_part(V.new(x, v.type[1]), n, true); z.is_a?(String) ? from_ruby(z) : settle(V.new(nil, :str, nil, [z])) }
          emit "if #{v.code} is .Some(#{x}) {"
          @fn.lines.concat(code)
          emit "#{r.code} = #{y.code}"
          emit "}"
          return r
        end
        # A text or a word that may be nil, alone, as the key of a map the process keeps.
        if @mem_key && [[:opt, :str], [:opt, :sym]].include?(v.type)
          x = tmp
          emit "let .Some(#{x}) = #{held(v).code} else { fail cx.rt.elsewhere(\"nil as the key of what the process keeps\") }"
          return V.new(x, :str)
        end
        nope("#{show(v.type)} as a cache key", n)
      end
    end
    # The key for the store, its name before the namespace, and whether it is a list as Ruby has it: a list's
    # version is the versions of its things, which for plain things is the empty text.
    def cache_keyed(node, n)
      v = expr(node)
      # A key that is one of several kinds, a list among them: which it is, is known when the program runs, and so is
      # whether it has a list's version.
      if !v.parts && any?(t = real_type(v)) && kinds_of(t).any? { tup?(_1) || arr?(_1) }
        v = held(settle(v))
        flag = tmp
        emit "let #{flag} = false"
        name = held(settle(fan(v) { |x| emit "#{flag} = true" if tup?(x.type) || arr?(x.type); settle(V.new(nil, :str, nil, [settle(cache_name(x, n))])) }))
        return [hold("cx.rt.cache_key(#{name.code})?", :str), name, flag]
      end
      listed = (v.parts && v.parts[0] == :list) || tup?(real_type(v)) || arr?(real_type(v))
      name = held(settle(cache_name(v, n)))
      [hold("cx.rt.cache_key(#{name.code})?", :str), name, listed]
    end
    def cache_key(node, n) = cache_keyed(node, n)[0]

    # ---------- options ----------

    def cache_options(args, n, allowed)
      o = args.last.is_a?(Prism::KeywordHashNode) ? expr(args.last).lit : {}
      extra = o.keys - allowed
      nope("Rails.cache.#{n.name} with #{extra.join(", ")}", n) if extra.any?
      nope("Rails.cache.#{n.name} with a namespace of its own", n) if o.key?(:namespace)
      o
    end
    # A length of time as seconds; -1 when none is given, which leaves it to the store.
    def cache_seconds(v, n)
      return "0.0 - 1.0" if v.nil? || v.type == :nil
      v = in_span(settle(v)) if respond_to?(:in_span, true)
      # A time that may not be given, or is one of several kinds: none for nil, and what each kind says.
      if opt?(v.type) || any?(v.type)
        v = held(v)
        out = tmp
        emit "let #{out}: f64 = 0.0 - 1.0"
        one = ->(x) { emit "#{out} = #{cache_seconds(x, n)}" unless x.type == :nil; Compiler::NIL }
        any?(v.type) ? fan(v, effect: true, &one) : some(v) { |x| one.(x) }
        return out
      end
      v = need(v, :to_f)
      case v.type
      when :span then "(#{held(v).code}.to_f64() / 1000000.0)"
      when :int then "#{held(v).code}.to_f64()"
      when :float then held(v).code
      else nope("expires_in: #{show(v.type)}", n) end
    end
    # The version an entry is written and asked for with, and whether there is one.
    def cache_version(o, n, listed = false)
      v = o[:version] && settle(o[:version])
      if v.nil? || v.type == :nil
        return "(if #{listed} { cx.rt.cache_list_version() } else { rt.S { v: 0 } }), #{listed}" if listed.is_a?(String)
        return listed ? "#{hold("cx.rt.cache_list_version()", :str).code}, true" : "rt.S { v: 0 }, false"
      end
      nope("version: #{show(v.type)}", n) unless %i[str sym int].include?(v.type)
      "#{held(settle(V.new(nil, :str, nil, [v]))).code}, true"
    end
    def cache_packing(o, n)
      c = o[:compress] && settle(o[:compress])
      nope("compress: #{show(c.type)}", n) if c && c.type != :bool
      t = o[:compress_threshold] && need(settle(o[:compress_threshold]), :to_i)
      nope("compress_threshold: #{show(t.type)}", n) if t && t.type != :int
      [c ? "(if #{c.code} { 1u8 } else { 0u8 })" : "2u8", t ? t.code : "0 - 1"]
    end

    # ---------- values ----------

    def cacheable?(t)
      return true if PLAIN.include?(t) || kept_whole?(t)
      return t[1].all? { cacheable?(_1) } if any?(t) || tup?(t)
      return t[1] == :never || cacheable?(t[1]) if opt?(t)
      return t[1] == :nil || cacheable?(t[1]) if arr?(t)
      return (void?(t[1]) || cacheable?(t[1])) && (void?(t[2]) || cacheable?(t[2])) if hash?(t)
      false
    end
    # A value as the runtime's Marshal takes it: the number of its node.
    # For a `write` (not a `fetch`, which works a value out again when it cannot keep it): a value of several kinds
    # of which some can be kept is kept kind by kind, and one of another kind is Rails' to keep when it comes.
    def kept_in_part?(t)
      return true if cacheable?(t)
      return t[1].any? { kept_in_part?(_1) } if any?(t)
      return kept_in_part?(t[1]) if opt?(t) || arr?(t)
      return (void?(t[1]) || cacheable?(t[1])) && (void?(t[2]) || kept_in_part?(t[2])) if hash?(t)
      false
    end
    def to_cached(v, n)
      v = real(v)
      nope("#{show(v.type)} in the cache", n) unless cacheable?(v.type) || (@written_whole && kept_in_part?(v.type))
      t = v.type
      return "cx.rt.mv_nil()" if t == :nil || t == [:opt, :never]
      return "cx.rt.mv_#{t}(#{settle(v).code})" if PLAIN.include?(t)
      nope("#{show(t)} in the cache", n) if t == :mvhs
      return settle(v).code if kept_whole?(t) # as it was read, so as it is written
      out = tmp
      emit "let #{out}: u32 = 0"
      v = held(v)
      if opt?(t)
        some(v, -> { emit "#{out} = cx.rt.mv_nil()" }) { |x| emit "#{out} = #{to_cached(x, n)}" }
      elsif any?(t)
        fan(v, effect: true) { |x| emit "#{out} = #{to_cached(x, n)}"; Compiler::NIL }
      elsif tup?(t)
        emit "#{out} = cx.rt.mv_list()"
        spread(v, 0).each { |x| emit "cx.rt.mv_push(#{out}, #{to_cached(x, n)})" }
      elsif arr?(t)
        emit "#{out} = cx.rt.mv_list()"
        walk(v) { |x| emit "cx.rt.mv_push(#{out}, #{to_cached(x, n)})" } unless t[1] == :nil
      else
        emit "#{out} = cx.rt.mv_hash()"
        walk(v) { |k, x| emit "cx.rt.mv_push(#{out}, #{to_cached(k, n)})"; emit "cx.rt.mv_push(#{out}, #{to_cached(x, n)})" } unless void?(t[1])
      end
      out
    end
    # Which of Marshal's kinds a kind here is read from.
    def cached_kinds(t)
      case t
      when :nil then [0]
      when :bool then [1, 2]
      when :int then [3]
      when :float then [4]
      when :str then [5]
      when :sym then [6]
      when :safe then [14]
      when :mvl then [7]
      when :mvs then [13]
      when :mvh then [8]
      else arr?(t) || tup?(t) ? [7] : hash?(t) ? [8] : opt?(t) ? [0, *cached_kinds(t[1])] : any?(t) ? t[1].flat_map { cached_kinds(_1) }.uniq : nope("#{show(t)} out of the cache")
      end
    end
    # The value a node holds, as the kind `t`. A node of another kind is Rails' to read.
    def from_cached(x, t, n)
      k = tmp
      emit "let #{k} = cx.rt.mv_kind(#{x})"
      other = "fail cx.rt.mv_other()"
      case
      when t == :nil || t == [:opt, :never]
        emit "if #{k} != 0 { #{other} }"
        Compiler::NIL
      when t == :bool
        emit "if #{k} != 1 && #{k} != 2 { #{other} }"
        V.new("(#{k} == 1)", :bool)
      when t == :int
        emit "if #{k} != 3 { #{other} }"
        hold("cx.rt.mv_n(#{x})", :int)
      when t == :float
        emit "if #{k} != 4 { #{other} }"
        hold("cx.rt.mv_f(#{x})", :float)
      when t == :str || t == :sym || t == :safe
        emit "if #{k} != #{{ str: 5, sym: 6, safe: 14 }[t]} { #{other} }"
        hold("cx.rt.mv_s(#{x})", t)
      when kept_whole?(t)
        emit "if #{k} != #{t == :mvl ? 7 : t == :mvs ? 13 : 8} { #{other} }"
        hold(x, t)
      when opt?(t)
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        code, v = lines { @fn.depth += 1; r = held(from_cached(x, t[1], n)); @fn.depth -= 1; r }
        emit "if #{k} != 0 {"
        @fn.lines.concat(code)
        emit "#{out} = #{coerce(v, t).code}"
        emit "}"
        V.new(out, t)
      when any?(t)
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        first = true
        kinds_of(t).each do |m|
          ks = cached_kinds(m)
          code, v = lines { @fn.depth += 1; r = held(from_cached(x, m, n)); @fn.depth -= 1; r }
          # Two kinds of list in one value are told apart by what the first thing of the kept list is (a pair by its
          # length); a list with nothing in it is the first kind that may be one.
          told = if tup?(m) then " && cx.rt.mv_len(#{x}) == #{m[1].size}"
                 elsif arr?(m) && m[1] != :nil && kinds_of(t).count { arr?(_1) || tup?(_1) } > 1
                   inner = (cached_kinds(m[1]) rescue nil)
                   inner ? " && (cx.rt.mv_len(#{x}) == 0 || #{inner.map { "cx.rt.mv_kind(cx.rt.mv_at(#{x}, 0)) == #{_1}" }.join(" || ")})" : ""
                 else "" end
          emit "#{"} else " unless first}if (#{ks.map { "#{k} == #{_1}" }.join(" || ")})#{told} {"
          first = false
          @fn.lines.concat(code)
          emit "#{out} = #{coerce(v, t).code}" unless m == :nil
        end
        emit "} else { #{other} }"
        V.new(out, t)
      when tup?(t)
        emit "if #{k} != 7 || cx.rt.mv_len(#{x}) != #{t[1].size} { #{other} }"
        tuple(t[1].each_with_index.map { |m, i| kid = tmp; emit "let #{kid} = cx.rt.mv_at(#{x}, #{i})"; coerce(held(from_cached(kid, m, n)), m) })
      when arr?(t)
        emit "if #{k} != 7#{" || cx.rt.mv_len(#{x}) != 0" if t[1] == :nil} { #{other} }"
        return list_of([]) if t[1] == :nil
        out = hold("#{arrays(t[1])}_new([])", t)
        i, kid = tmp, tmp
        code, v = lines { @fn.depth += 1; r = held(from_cached(kid, t[1], n)); @fn.depth -= 1; r }
        emit "let #{i}: u64 = 0"
        emit "while #{i} < cx.rt.mv_len(#{x}) {"
        emit "let #{kid} = cx.rt.mv_at(#{x}, #{i})"
        emit "#{i} += 1"
        @fn.lines.concat(code)
        emit "#{slot(arrays(t[1]), out)}.push(#{coerce(v, t[1]).code})"
        emit "}"
        out
      when hash?(t)
        emit "if #{k} != 8#{" || cx.rt.mv_len(#{x}) != 0" if void?(t[1])} { #{other} }"
        out = hash_new(t[1], t[2])
        return out if void?(t[1])
        i, a, b = tmp, tmp, tmp
        code, = lines do
          @fn.depth += 1
          key = held(from_cached(a, t[1], n))
          val = void?(t[2]) ? Compiler::NIL : held(from_cached(b, t[2], n))
          hash_put(out, key, val)
          @fn.depth -= 1
        end
        emit "let #{i}: u64 = 0"
        emit "while #{i} + 1 < cx.rt.mv_len(#{x}) {"
        emit "let #{a} = cx.rt.mv_at(#{x}, #{i})"
        emit "let #{b} = cx.rt.mv_at(#{x}, #{i} + 1)"
        emit "#{i} += 2"
        @fn.lines.concat(code)
        emit "}"
        out
      else nope("#{show(t)} out of the cache", n) end
    end
    # What `read` gives when nothing says what kind was kept: one of the plain kinds, or a hash or a list as it
    # stands in what was read (`:mvh`, `:mvl`): looked into where it stands, each thing in it again one of these.
    def cache_plain = (PLAIN + %i[mvh mvl mvs]).reduce { |a, b| union(a, b) }
    # `:mvhs` is such a hash after symbolize_keys: asked by a word, it answers for the word and for the text of it.
    def kept_whole?(t) = t == :mvh || t == :mvl || t == :mvhs || t == :mvs
    def blood(t) = kept_whole?(t) ? "u32" : super
    def unitable?(t) = kept_whole?(t) || super
    def ruby_kind(t) = t == :mvh || t == :mvhs ? [Hash] : t == :mvl ? [Array] : t == :mvs ? [Set] : super
    def show(t) = t == :mvh ? "a hash out of the cache" : t == :mvl ? "a list out of the cache" : t == :mvs ? "a set out of the cache" : t == :mvhs ? "a hash out of the cache, asked by words" : super
    # A hash out of the cache is asked by a key where it stands; for anything else it is made the hash or list it is.
    # Array(cached): the list it is, made a list of the program; nothing for nil, as ever.
    def array_of(v, n)
      return from_cached(held(v).code, [:arr, cache_plain], n) if v.type == :mvl
      return super unless any?(v.type) && kinds_of(v.type).any? { kept_whole?(_1) }
      settle(fan(held(v)) { |x| x.type == :mvl ? array_of(x, n) : x.type == :nil ? from_cached_none : arr?(x.type) ? x : nope("Array() of #{show(x.type)}, out of the cache", n) })
    end
    def from_cached_none = hold("#{arrays(cache_plain)}_new([])", [:arr, cache_plain])
    def kept_call(me, n, args, used)
      me = held(me)
      return V.new(me.code, :mvhs) if me.type == :mvh && n.name == :symbolize_keys && args.empty? && !n.block
      if me.type == :mvhs
        return me if n.name == :symbolize_keys && args.empty?
        nope("`#{n.name}` on #{show(me.type)}", n) unless %i[[] dig key? has_key? include? member?].include?(n.name) && args.size == 1 && !n.block
        k = settle(expr(args[0]))
        nope("a hash out of the cache asked by #{show(k.type)}", n) unless %i[str sym].include?(k.type)
        # a text finds nothing among words
        return (%i[[] dig].include?(n.name) ? Compiler::NIL : V.new("false", :bool)) if k.type == :str
        k = held(k)
        a, b = hold("cx.rt.mv_find(#{me.code}, #{k.code}, 6)", :int), hold("cx.rt.mv_find(#{me.code}, #{k.code}, 5)", :int)
        # Under a word and under its text at once, the later one would win: Rails' to say which.
        emit "if #{a.code} >= 0 && #{b.code} >= 0 { fail cx.rt.elsewhere(\"a kept hash with a key as a word and as a text\") }"
        at = hold("(if #{a.code} >= 0 { #{a.code} } else { #{b.code} })", :int)
        return V.new("(#{at.code} >= 0)", :bool) unless %i[[] dig].include?(n.name)
        t = cache_plain
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        code, v = lines { @fn.depth += 1; r = from_cached("#{at.code}.to_u32()", t, n); @fn.depth -= 1; r }
        emit "if #{at.code} >= 0 {"
        @fn.lines.concat(code)
        emit "#{out} = #{v.code}"
        emit "}"
        return V.new(out, t)
      end
      if me.type == :mvh && %i[[] dig key? has_key? include? member?].include?(n.name) && args.size == 1 && !n.block
        k = settle(expr(args[0]))
        # Asked by a number: it is a hash kept by numbers, or Rails answers. A number that is nil finds nothing there.
        if (opt?(k.type) ? k.type[1] : k.type) == :int
          h = held(from_cached(me.code, [:hash, :int, cache_plain], n))
          ask = ->(x) { held(settle(typed_call(h, Hashes::Rewritten.new(n, [given(x, args[0])], nil, n.name), [given(x, args[0])], true))) }
          return ask[k] unless opt?(k.type)
          k = held(k)
          x = tmp
          body, r = lines { @fn.depth += 1; v = ask[V.new(x, :int)]; @fn.depth -= 1; v }
          t = %i[[] dig].include?(n.name) ? join(r.type, :nil) : :bool
          out = tmp
          emit "let #{out}: #{blood(t)} = #{zero(t)}"
          emit "if #{k.code} is .Some(#{x}) {"
          @fn.lines.concat(body)
          emit "#{out} = #{coerce(r, t).code}"
          emit "}"
          return V.new(out, t)
        end
        nope("a hash out of the cache asked by #{show(k.type)}", n) unless %i[str sym].include?(k.type)
        at = hold("cx.rt.mv_find(#{me.code}, #{k.code}, #{k.type == :sym ? 6 : 5})", :int)
        return V.new("(#{at.code} >= 0)", :bool) unless %i[[] dig].include?(n.name)
        t = cache_plain
        out = tmp
        emit "let #{out}: #{blood(t)} = #{zero(t)}"
        code, v = lines { @fn.depth += 1; r = from_cached("#{at.code}.to_u32()", t, n); @fn.depth -= 1; r }
        emit "if #{at.code} >= 0 {"
        @fn.lines.concat(code)
        emit "#{out} = #{v.code}"
        emit "}"
        return V.new(out, t)
      end
      # slice(*numbers) of a hash read back: it is one kept by numbers, or Rails answers.
      if me.type == :mvh && n.name == :slice && args.size == 1 && args[0].is_a?(Prism::SplatNode) && !n.block
        ks = as_list(expr(args[0].expression))
        # (names of several kinds: it is taken for a hash kept by numbers when a name may be a number; one that is
        # kept by texts after all is Rails' to read)
        el = opt?(ks.type[1]) ? ks.type[1][1] : ks.type[1]
        by = (any?(el) ? kinds_of(el) : [el]).include?(:int) ? :int : union(:str, :sym)
        return slice_by(held(from_cached(me.code, [:hash, by, cache_plain], n)), ks, n)
      end
      as = me.type == :mvh ? [:hash, union(:str, :sym), cache_plain] : me.type == :mvs ? [:set, cache_plain] : [:arr, cache_plain]
      typed_call(held(from_cached(me.code, as, n)), n, args, used)
    end

    # ---------- Rails.cache.x ----------

    def rails_cache_call(me, n, args, used)
      # Rails.cache.object_id: which store this process has, as a number. It differs from process to process in
      # Rails too, so it can only be part of a key the process keeps for itself: here it is always the same one.
      return from_ruby(8) if n.name == :object_id && args.empty? && !n.block
      return super unless %i[read exist? write delete fetch increment decrement read_multi write_multi].include?(n.name)
      cache_kept?(n)
      case n.name
      when :fetch
        return cache_read(n, args, cache_options(args, n, %i[expires_in version raw]), 0) unless n.block
        cache_fetch(n, args)
      when :read then cache_read(n, args, cache_options(args, n, %i[version raw expires_in]), 0)
      when :exist? then cache_read(n, args, cache_options(args, n, %i[version]), 1)
      when :write then cache_write(n, args)
      when :delete
        nope("Rails.cache.delete with options", n) unless args.size == 1
        cache_ready
        hold("cx.rt.cache_delete(#{cache_key(args[0], n).code})?", :bool)
      when :increment, :decrement then cache_count(n, args)
      when :read_multi then cache_read_multi(n, args)
      # write_multi(hash, options): each of them written, with the same options.
      when :write_multi
        more = args[1..]
        nope("Rails.cache.write_multi with these arguments", n) unless args.any? && !args[0].is_a?(Prism::KeywordHashNode) && more.size <= 1
        h = real(expr(args[0]))
        nope("write_multi of #{show(h.type)}", n) unless hash?(h.type)
        walk(held(h)) { |k, v| cache_write(Hashes::Rewritten.new(n, [given(k, args[0]), given(v, args[0]), *more], nil, :write), [given(k, args[0]), given(v, args[0]), *more]) }
        h
      end
    end
    def cache_args(args, n, count)
      plain = args.reject { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::BlockArgumentNode) }
      nope("Rails.cache.#{n.name} with #{plain.size} arguments", n) unless count.include?(plain.size)
      plain
    end
    # mode 0: read; 1: exist?
    def cache_read(n, args, o, mode)
      name, = cache_args(args, n, [1])
      cache_ready
      key, _, listed = cache_keyed(name, n)
      hit = hold("cx.rt.cache_read(#{key.code}, #{cache_version(o, n, listed)}, 0, #{mode})?", :int)
      return V.new("(#{hit.code} >= 0)", :bool) if mode == 1
      t = cache_plain
      out = tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}"
      code, v = lines { @fn.depth += 1; r = from_cached("#{hit.code}.to_u32()", t, n); @fn.depth -= 1; r }
      emit "if #{hit.code} >= 0 {"
      @fn.lines.concat(code)
      emit "#{out} = #{v.code}"
      emit "}"
      V.new(out, t)
    end
    def cache_fetch(n, args)
      o = cache_options(args, n, %i[expires_in race_condition_ttl version force skip_nil compress compress_threshold raw])
      name, = cache_args(args, n, [1])
      cache_ready
      key, key_name, listed = cache_keyed(name, n)
      # The block says what kind of value is kept under this key.
      @fn.depth += 1
      made, v = lines { real(settle(call_block(blk_of(n.block), [key_name]))) }
      @fn.depth -= 1
      return (@fn.lines.concat(made); v) if v.type == :never
      t = v.type
      # What the cache's own format has no compiled form for is worked out each time: a cache may be empty at any time.
      return (@fn.lines.concat(made); v) unless cacheable?(t)
      force = o[:force] ? truth(settle(o[:force])) : "false"
      skip = o[:skip_nil] ? truth(settle(o[:skip_nil])) : "false"
      race = o[:race_condition_ttl] ? "(#{cache_seconds(o[:race_condition_ttl], n)}).to_i64()" : "0"
      version = cache_version(o, n, listed)
      until_ = cache_seconds(o[:expires_in], n)
      compress, threshold = cache_packing(o, n)
      hit = hold("(if #{force} { 0 - 1 } else { cx.rt.cache_read(#{key.code}, #{version}, #{race}, 2)? })", :int)
      out = tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}" unless t == :nil
      found, got = lines { @fn.depth += 1; r = from_cached("#{hit.code}.to_u32()", t, n); @fn.depth -= 1; r }
      emit "if #{hit.code} >= 0 {"
      @fn.lines.concat(found)
      emit "#{out} = #{coerce(got, t).code}" unless t == :nil
      emit "} else {"
      @fn.lines.concat(made)
      emit "#{out} = #{v.code}" unless t == :nil
      now = t == :nil ? Compiler::NIL : V.new(out, t)
      keeps, = lines { @fn.depth += 1; emit "let _ = cx.rt.cache_write(#{key.code}, #{to_cached(now, n)}, #{until_}, #{version}, #{compress}, #{threshold})?"; @fn.depth -= 1 }
      if skip == "false" then @fn.lines.concat(keeps)
      elsif t == :nil then (emit "if !(#{skip}) {"; @fn.lines.concat(keeps); emit "}")
      elsif opt?(t) || (any?(t) && kinds_of(t).include?(:nil))
        emit "if !((#{skip}) && #{blood(t) == "Any" ? "#{out} is .N" : "#{out} is .None"}) {"
        @fn.lines.concat(keeps)
        emit "}"
      else @fn.lines.concat(keeps) end
      emit "}"
      now
    end
    def cache_write(n, args)
      o = cache_options(args, n, %i[expires_in version unless_exist compress compress_threshold raw])
      name, value = cache_args(args, n, [2])
      cache_ready
      key, _, listed = cache_keyed(name, n)
      was, @written_whole = @written_whole, true
      node = begin
        to_cached(expr(value), n)
      ensure
        @written_whole = was
      end
      version = cache_version(o, n, listed)
      compress, threshold = cache_packing(o, n)
      fresh = o[:unless_exist] ? settle(o[:unless_exist]) : from_ruby(false)
      nope("unless_exist: that is worked out", n) unless [true, false].include?(fresh.lit)
      in_process!("write(unless_exist: true)", n) if fresh.lit
      hold("cx.rt.cache_write#{"_new" if fresh.lit}(#{key.code}, #{node}, #{cache_seconds(o[:expires_in], n)}, #{version}, #{compress}, #{threshold})?", :bool)
    end
    # A count, or a mark set once, in a store that lives in this process is one Rails has not seen: whatever the app
    # refuses on the strength of it would be refused by one process and let through by the other. Such a request is
    # Rails', which then counts every one of them itself.
    def in_process!(what, n)
      nope("#{what} on a store in the process's own memory: a count or a mark Rails would not see", n) if @cache_at || cache_store["kind"] == "memory"
    end
    def cache_count(n, args)
      in_process!(n.name.to_s, n)
      o = cache_options(args, n, %i[expires_in raw])
      name, amount = cache_args(args, n, [1, 2])
      cache_ready
      key = cache_key(name, n)
      by = amount ? need(settle(expr(amount)), n.name) : from_ruby(1)
      nope("Rails.cache.#{n.name} by #{show(by.type)}", n) unless by.type == :int
      hold("cx.rt.cache_add(#{key.code}, #{"0 - " if n.name == :decrement}#{by.code}, #{cache_seconds(o[:expires_in], n)})?", [:opt, :int])
    end
    # read_multi("a", "b"): a hash of the names that were found to what is kept under them.
    def cache_read_multi(n, args)
      o = cache_options(args, n, %i[version raw])
      names = cache_args(args, n, (1..32))
      cache_ready
      t = cache_plain
      # Asked by a list of fragments' keys, what is found is a hash by those keys (fragments.rb).
      lists = names.to_h { |a| [a, (held(settle(expr(a.expression))) if a.is_a?(Prism::SplatNode) && a.expression)] }
      framed = lists.values.all? { |l| l && arr?(bare(l.type)) && bare(l.type)[1] == :frag_key }
      out = hash_new(framed ? :frag_said : :str, t)
      spelt = false
      ask = lambda do |a|
        key, name, listed = cache_keyed(a, n)
        spelt ||= listed
        hit = hold("cx.rt.cache_read(#{key.code}, #{cache_version(o, n, listed)}, 0, 0)?", :int)
        code, = lines { @fn.depth += 1; hash_put(out, framed ? V.new(name.code, :frag_said) : name, from_cached("#{hit.code}.to_u32()", t, n)); @fn.depth -= 1 }
        emit "if #{hit.code} >= 0 {"
        @fn.lines.concat(code)
        emit "}"
      end
      names.each do |a|
        next ask.(a) unless a.is_a?(Prism::SplatNode) && a.expression
        list = lists[a]
        nope("read_multi of #{show(list.type)}", n) unless arr?(bare(list.type))
        # `*nil` is no key at all.
        opt?(list.type) ? some(list) { |l| walk(l) { |x| ask.(given(x, a)) } } : walk(list) { |x| ask.(given(x, a)) }
      end
      # Asked by names that are plain texts, it is the hash Rails gives; with a key that is a list among them it is
      # only asked by its keys.
      found!(out, spelt ? :spelt : :plain) unless framed
      out
    end
    # What read_multi found is asked by the keys it was given (found[key], found.key?(["lock", *key])): here it is
    # kept under each key's name as the cache spells it, so a key it is asked by is spelt the same way first.
    def found!(v, how) = ((@found ||= {}.compare_by_identity)[@fn] ||= {})[v.code] = how
    def found?(v) = v.code && @found&.dig(@fn, v.code)
    def on_local_variable_write_node(n)
      v = super
      at = @fn.vars[n.name]
      if at&.code && @found&.key?(@fn)
        # the name holds what a read_multi just found, or no longer does
        from = n.value.is_a?(Given) ? n.value.v : v
        how = from.is_a?(V) && found?(from)
        how ? found!(at, how) : @found[@fn].delete(at.code)
      end
      v
    end
    ASKS_FOUND = %i[[] key? has_key? include? member? fetch dig].freeze
    def typed_call(me, n, args, used)
      return kept_call(me, n, args, used) if kept_whole?(me.type)
      return super unless hash?(me.type) && found?(me) && !n.is_a?(Hashes::Rewritten)
      if ASKS_FOUND.include?(n.name) && args.size == 1 && !n.block
        name = held(settle(cache_name(expr(args[0]), n)))
        return super(me, Hashes::Rewritten.new(n, [given(name, args[0])], nil, n.name), [given(name, args[0])], used)
      end
      plain = found?(me) == :plain || (%i[size length count empty? any? none? blank? present? values].include?(n.name) && args.empty? && !n.block)
      nope("`#{n.name}` on what read_multi found for keys that are lists", n) unless plain
      super
    end

    # ---------- rate_limit ----------

    # `rate_limit to: 10, within: 1.minute` on a controller: the count is kept in the cache under Rails' own key, so
    # that requests answered here and by Rails are counted together. `rule` is the callback Rails made of it, which
    # holds what was given. Past the limit, `with:` answers; left to Rails' own (an error it turns into 429), the
    # request goes to Rails, and the count this request added is taken back first so that Rails counts it once.
    def rate_limited(rule, k)
      b = rule.binding
      to, within, by, with, store, name, under = %i[to within by with store name scope].map { b.local_variable_get(_1) }
      # Which store each limit of this controller counts in is settled when the app starts: the same at every start.
      facts.same(["cache", "limits", k.name], "the stores #{k.name} counts its rate limits in")
      own = ->(what, word) do
        next (d = @app.find_def(k, what) or nope("rate_limit #{word}: #{what}, which is not found"); call_def(d, nil, [], d.node, kind: :controller, mod: d.owner)) if what.is_a?(Symbol)
        node, at = @app.lambda_node(what)
        with_ctx({ file: at, mod: @app.module_at(what.source_location) || k }) { scope(closed_over(what, node)) { body(node.body) } }
      end
      if store.instance_of?(ActiveSupport::OrderedOptions)
        # Not a store at all: the controller was loaded before Rails gave controllers their cache, and what stands in
        # its place answers nil to `increment`. Rails then counts nothing and lets every request through; so does this.
        own.(by, "by")
        return Compiler::NIL
      end
      # A store in memory that a constant of the controller holds (stores.rb): the count is kept there.
      at = nil
      unless store.equal?(Rails.cache)
        held = respond_to?(:mem_store, true) && store.instance_of?(ActiveSupport::Cache::MemoryStore) ? k.ancestors.lazy.select { _1.name }.flat_map { |m| m.constants(false).lazy.map { |c| [m, c] } }.find { |m, c| !m.autoload?(c) && m.const_get(c).equal?(store) } : nil
        nope("rate_limit with a store of its own") unless held
        at = mem_store(store, "constant #{held[0].name}::#{held[1]}", counting: true).type[1]
      end
      nope("rate_limit with to: #{to.class} and within: #{within.class}") unless to.is_a?(Integer) && (within.is_a?(Numeric) || within.is_a?(ActiveSupport::Duration))
      cache_kept?
      cache_ready
      who = settle(own.(by, "by"))
      parts = ["rate-limit", under || Object.const_get(@fn.cls).controller_path, name].compact.map(&:to_s).join(":")
      # A `by` that is nil is left out of the key.
      key = case who.type
            when :nil then from_ruby(parts)
            when :str, :sym, :int then settle(V.new(nil, :str, nil, ["#{parts}:", who]))
            when ->(t) { any?(t) && (kinds_of(t) - %i[str sym int nil]).empty? }
              fan(who) { |x| x.type == :nil ? from_ruby(parts) : settle(V.new(nil, :str, nil, ["#{parts}:", x])) }
            else
              nope("rate_limit by #{show(who.type)}") unless opt?(who.type) && %i[str sym int].include?(who.type[1])
              who = held(who)
              x = tmp
              hold("(match #{who.code} { .Some(#{x}) => #{V.new(nil, :str, nil, ["#{parts}:", V.new(x, who.type[1])]).then { |v| settled_inline(v) }}, .None => #{text(parts)} })", :str)
            end
      count = hold("cx.rt.cache_add(#{at ? "cx.rt.cache_named(#{at}, #{key.code})?" : "cx.rt.cache_key(#{key.code})?"}, 1, #{within.to_f})?", [:opt, :int])
      n = tmp
      # A count kept in this process's memory is one Rails has not seen. Were the "no" past the limit Rails' to write,
      # the request would go to a process that counts from its own beginning and lets it through: a limit that never
      # bites. So the "no" is written here, all of it, or the action is Rails' altogether and Rails counts every request.
      inside = !at.nil? || cache_store["kind"] == "memory"
      seen = nil
      outer = @fn.deps.dup
      @fn.deps.clear
      code, = lines do
        @fn.depth += 1
        if with.is_a?(Proc) && with.source_location[0].end_with?("metal/rate_limiting.rb")
          nope("rate_limit counted in the process's own memory, with Rails' own answer past the limit") if inside
          emit "if true { fail cx.rt.elsewhere(\"over a rate limit that Rails answers itself\") }"
        else own.(with, "with") end
        @fn.depth -= 1
      ensure
        seen = @fn.deps.dup
        @fn.deps.replace(outer.merge(seen))
      end
      left = seen.keys.filter_map { |d| d[1] if d.is_a?(Array) && d[0] == :left }
      nope("rate_limit counted in the process's own memory, with an answer past the limit that is Rails' (#{left.first})") if inside && left.any?
      emit "if #{count.code} is .Some(#{n}) {"
      emit "if #{n} > #{to} {"
      @fn.lines.concat(code)
      emit "}"
      emit "}"
      Compiler::NIL
    end
    # A text of pieces as one expression, for use inside a match arm.
    def settled_inline(v)
      at = tmp
      pieces = v.parts.map { |p| p.is_a?(String) ? "cx.rt.add(#{text(p)})" : p.type == :int ? "cx.rt.text.push_i64(#{p.code})" : "cx.rt.add(#{p.code})" }
      "{ let #{at} = cx.rt.begin()\n#{pieces.join("\n")}\ncx.rt.done(#{at}) }"
    end

    # What IPAddr answers about an address (IPAddr.new(text) is middleware.rb's): which family, the range it lies in,
    # and how it is written.
    def ip_call(me, n, args, used)
      me = held(settle(me))
      case n.name
      when :ipv4?, :ipv6? then args.empty? ? V.new("(cx.rt.ip_family(#{me.code}) == #{n.name == :ipv4? ? 4 : 6})", :bool) : nil
      when :ipv4_mapped? then args.empty? ? V.new("cx.rt.ip_mapped(#{me.code})", :bool) : nil
      when :native then args.empty? ? hold("cx.rt.ip_native(#{me.code})", :ip) : nil
      when :mask
        return nil unless args.size == 1
        bits = need(settle(expr(args[0])), :mask)
        nope("mask(#{show(bits.type)})", n) unless bits.type == :int
        hold("cx.rt.ip_mask(#{me.code}, #{bits.code})?", :ip)
      when :to_s then args.empty? ? hold("cx.rt.ip_text(#{me.code})", :str) : nil
      else super end
    end
    def to_text(p, *more) = p.is_a?(V) && p.type == :ip ? hold("cx.rt.ip_text(#{p.code})", :str) : super
    def ready(p) = p.is_a?(V) && !p.parts && p.type == :ip ? to_text(p) : super

    # request.remote_ip, as ActionDispatch::RemoteIp works it out from what the front hands on (runtime/cache.blood).
    def request_call(me, n, args, used)
      return super unless n.name == :remote_ip && args.empty?
      how = facts.answer(["cache", "remote_ip"])
      facts.same(["cache", "remote_ip"], "how Rails finds the client's address")
      nope("request.remote_ip: #{how}", n) unless how.match?(/\A(?:[46]\h{34})*\z/)
      %w[x-forwarded-for client-ip forwarded].each { (@headers ||= {})[_1] = true }
      hold("cx.rt.remote_ip(#{text(how)})?", :str)
    end
  end
  class Compiler
    prepend Cached
  end

  module Facts::Asks
    module_function
    # Where a database is, as the program's own client opens it: a file, an address, or what stands in its place.
    def place_of(cf)
      h = cf.configuration_hash
      return File.expand_path(cf.database.to_s, Rails.root) if cf.adapter.to_s.start_with?("sqlite")
      return h[:url].to_s if h[:url]
      { host: h[:host], port: h[:port], dbname: cf.database, user: h[:username], password: h[:password] }.compact.map { |k, v| "#{k}='#{v.to_s.gsub(/[\\']/) { "\\#{_1}" }}'" }.join(" ")
    end
    # How Rails.cache is kept, and where.
    def cache(_app, what, _app_arg = nil)
      c = Rails.cache
      case what
      when "limits"
        # For each rate limit of a controller, in order: what it counts in.
        k = Object.const_get(_app_arg)
        k._process_action_callbacks.select { |cb| cb.filter.is_a?(Proc) && cb.filter.source_location[0].end_with?("metal/rate_limiting.rb") }.map do |cb|
          st = cb.filter.binding.local_variable_get(:store)
          st.equal?(c) ? "Rails.cache" : st.class.name
        end
      when "remote_ip"
        # The ranges Rails takes for proxies, as the program's table of them; or why it cannot be one.
        d = Rails.application.config.action_dispatch
        list = d.trusted_proxies.blank? ? ActionDispatch::RemoteIp::TRUSTED_PROXIES : d.trusted_proxies
        if d.ip_spoofing_check == false then "the check for spoofed addresses is off"
        elsif !list.respond_to?(:all?) || !list.all? { _1.instance_of?(IPAddr) } then "trusted proxies that are not all ranges of addresses"
        # Rails is asked from this machine: a compiled page takes that for a proxy, as every list does that holds it.
        elsif list.none? { _1.include?(IPAddr.new("127.0.0.1")) } then "trusted proxies without this machine"
        else list.map { |a| format("%s%02x%s", a.ipv4? ? "4" : "6", a.prefix, a.ipv4? ? format("%08x", a.to_i).ljust(32, "0") : format("%032x", a.to_i)) }.join end
      when "place"
        place_of(SolidCache::Record.connection_db_config)
      when "store"
        o = c.options
        coder = c.instance_variable_get(:@coder)
        out = { "class" => c.class.name, "namespace" => o[:namespace], "compress" => o[:compress] != false, "threshold" => o[:compress_threshold] || 1024,
                "expires_in" => o[:expires_in]&.to_f }
        why = nil
        why ||= "a namespace that is worked out" if o[:namespace].respond_to?(:call)
        why ||= "a version for every key" if o[:version]
        kind = case c.class.name
               when "ActiveSupport::Cache::NullStore" then "null"
               when "ActiveSupport::Cache::MemoryStore"
                 out.merge!("size" => c.instance_variable_get(:@max_size).to_i, "prune" => c.instance_variable_get(:@max_prune_time).to_f)
                 "memory"
               when "SolidCache::Store"
                 serial = coder.instance_variable_get(:@serializer)
                 why ||= "entries that are not in the format of Rails 7.1 with Marshal" unless coder.instance_of?(ActiveSupport::Cache::Coder) && !coder.instance_variable_get(:@legacy_serializer) &&
                                                                                             serial.equal?(ActiveSupport::Cache::SerializerWithFallback[:marshal_7_1]) && coder.instance_variable_get(:@compressor) == Zlib
                 why ||= "encrypted entries" if SolidCache.configuration.encrypt?
                 why ||= "more than one shard" if SolidCache.configuration.shard_keys.size > 1
                 cf = SolidCache::Record.connection_db_config
                 main = ActiveRecord::Base.connection_db_config
                 adapter = cf.adapter.to_s.start_with?("sqlite") ? "sqlite" : cf.adapter.to_s.start_with?("postg") ? "pg" : cf.adapter.to_s
                 why ||= "a database of another kind than the app's" unless cf.adapter == main.adapter && %w[sqlite pg].include?(adapter)
                 out.merge!("max_key" => c.max_key_bytesize, "table" => SolidCache::Entry.table_name, "adapter" => adapter, "own_db" => !(cf.name == main.name || place_of(cf) == place_of(main)),
                            "sha_keys" => ActiveSupport::Digest.hash_digest_class == OpenSSL::Digest::SHA256)
                 "solid"
               else "other" end
        out.merge("kind" => why ? "other" : kind, "why" => why).compact
      end
    end
  end
end
