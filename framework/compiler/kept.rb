module Bor
  # What a module or class keeps between requests in an instance variable of its own: `@top_bar = [value, until_at]`.
  # Every Ruby process has its own, and so has the compiled program. Only plain values are kept: texts, numbers, times,
  # lists and pairs of them. A request that may change something, and is answered by Rails, may change such a thing there:
  # so all of them are forgotten before it and after it (front.blood calls `forget`), and worked out again.
  module Kept
    NIL = V.new(".None", :nil).freeze
    PLAIN = { int: "i64", time: "i64", date: "i64", span: "i64", dspan: "i64", mspan: "i64", bool: "bool", float: "f64", str: "str", sym: "str", safe: "str" }
    # The kinds a value kept between requests may have, as owned values of their own: texts, numbers, times, lists,
    # sets, pairs, hashes (in their order) and objects of the app's own classes, Data and Struct among them, field by
    # field. A class that holds one of its own kind, a record, and what only the compiler can hold are refused where
    # such a value is kept.
    def keep_blood(t, seen = [])
      return PLAIN[t] if PLAIN[t]
      return "i64" if t == :held_lock || t == :own_db
      return "Option<#{keep_blood(t[1], seen)}>" if opt?(t)
      return "Vec<#{keep_blood(t[1], seen)}>" if (arr?(t) || set?(t)) && t[1] != :nil
      return "Vec<u8>" if (arr?(t) || set?(t)) && t[1] == :nil
      return "(#{t[1].map { keep_blood(_1, seen) }.join(", ")})" if tup?(t)
      return "Vec<(#{keep_blood(t[1], seen)}, #{keep_blood(t[2], seen)})>" if hash?(t) && !void?(t[1]) && !void?(t[2])
      return "Vec<u8>" if hash?(t) && (void?(t[1]) || void?(t[2]))
      if inst?(t)
        nope("#{t[1]} kept between requests, holding one of its own kind") if seen.include?(t[1])
        fs = fields(t[1])
        return "(bool, #{fs.map { keep_blood(opt(@types[[:ivar, t[1], _1]]), [*seen, t[1]]) }.join(", ")})" if fs.any?
        return "bool"
      end
      nope("#{show(t)} kept between requests")
    end
    # The value as one that outlives the request, as code.
    def to_keep(v)
      t = v.type
      return "cx.rt.owned(#{v.code})" if %i[str sym safe].include?(t)
      return v.code if PLAIN[t]
      return "0" if t == :held_lock
      return v.code if t == :own_db
      if opt?(t)
        v = held(v)
        r, x = tmp, tmp
        code, k = lines { to_keep(V.new(x, t[1])) }
        emit "let #{r}: #{keep_blood(t)} = .None"
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = .Some(#{k})"
        emit "}"
        return r
      end
      if tup?(t) then return "(#{spread(held(v), 0).map { |x| to_keep(settle(x)) }.join(", ")})" end
      if (arr?(t) || set?(t)) && t[1] == :nil then return "[]" end
      if hash?(t) && (void?(t[1]) || void?(t[2])) then return "[]" end
      if arr?(t) || set?(t)
        r = tmp
        emit "let #{r}: #{keep_blood(t)} = []"
        walk(held(set?(t) ? V.new(v.code, [:arr, t[1]]) : v)) { |x| k = to_keep(x); emit "#{r}.push(#{k})" }
        return r
      end
      if hash?(t)
        r = tmp
        emit "let #{r}: #{keep_blood(t)} = []"
        walk(held(v)) { |k, x| a = to_keep(settle(k)); b = to_keep(settle(x)); emit "#{r}.push((#{a}, #{b}))" }
        return r
      end
      if inst?(t)
        v = held(v)
        fs = fields(t[1])
        frozen = "#{opool(t[1])}[#{v.code}.to_u64()].fz"
        return frozen if fs.empty?
        parts = fs.map { |f| to_keep(V.new(field(v, f), opt(@types[[:ivar, t[1], f]]))) }
        return "(#{frozen}, #{parts.join(", ")})"
      end
      nope("#{show(t)} kept between requests")
    end
    # The kept value, back among those of the request.
    def from_keep(code, t)
      return hold("cx.rt.str(#{code})", t) if %i[str sym safe].include?(t)
      return hold(code, t) if PLAIN[t]
      return V.new("0", :held_lock) if t == :held_lock
      return hold(code, t) if t == :own_db
      if opt?(t)
        r, x = tmp, tmp
        lines, v = lines { from_keep(x, t[1]) }
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
        emit "if #{code} is .Some(#{x}) {"
        @fn.lines.concat(lines)
        emit "#{r} = .Some(#{v.code})"
        emit "}"
        return V.new(r, t)
      end
      if tup?(t)
        names = t[1].map { tmp }
        emit "let (#{names.join(", ")}) = #{code}"
        return tuple(names.zip(t[1]).map { |n, x| from_keep(n, x) })
      end
      return (set?(t) ? as_set(list_of([])) : list_of([])) if (arr?(t) || set?(t)) && t[1] == :nil
      return hash_new(t[1], t[2]) if hash?(t) && (void?(t[1]) || void?(t[2]))
      if hash?(t)
        h = hash_new(t[1], t[2])
        a, b = tmp, tmp
        emit "for (#{a}, #{b}) in #{code} {"
        k, x = from_keep(a, t[1]), from_keep(b, t[2])
        emit "#{hkeys(h)}.push(#{coerce(k, t[1]).code})"
        emit "#{hvals(h)}.push(#{coerce(x, t[2]).code})"
        emit "}"
        return h
      end
      if inst?(t)
        o = hold("o_new_#{flat(t[1])}(mut cx)", t)
        fs = fields(t[1])
        if fs.empty? then emit "#{opool(t[1])}[#{o.code}.to_u64()].fz = #{code}"
        else
          names = [tmp, *fs.map { tmp }]
          emit "let (#{names.join(", ")}) = #{code}"
          emit "#{opool(t[1])}[#{o.code}.to_u64()].fz = #{names[0]}"
          fs.each_with_index { |f, i| ft = opt(@types[[:ivar, t[1], f]]); x = from_keep(names[i + 1], ft); emit "#{field(o, f)} = #{coerce(x, ft).code}" }
        end
        return o
      end
      list = new_list(t[1])
      x = tmp
      emit "for #{x} in #{code} {"
      emit "#{slot(arrays(t[1]), list)}.push(#{from_keep(x, t[1]).code})"
      emit "}"
      set?(t) ? V.new(list.code, t) : list
    end
    # Whose variable `@x` is where self is a module or class: in a class method of a model, the model's.
    def keeper
      return @fn.mod if @fn.kind == :module
      return @app.model(@fn.me.type[1]) if @fn.kind == :relation && @fn.me && @fn.me.type.is_a?(Array) && @fn.me.type[0] == :rel
      nil
    end
    def keeps?(name)
      m = keeper or return false
      v = m.instance_variable_get(name)
      # A store in memory, a map or a lock that is there when the app starts is the process's own (stores.rb): it is
      # never another, only filled. Anything else that is there already and may be changed is refused.
      return false if v.instance_of?(ActiveSupport::Cache::MemoryStore) || held_map?(v) || lock?(v)
      # So is one the module makes the first time it is asked (`@store ||= MemoryStore.new`).
      return false if v.nil? && store_made_in(m, name)
      nope("#{name} of #{m}, set when the app started and changed later: a #{v.class}") unless v.nil?
      true
    end
    # A pair is kept as one, and what is a text or a text from JSON as a text.
    def keepable(v)
      return tuple(v.parts[1].map { keepable(settle(_1)) }) if v.parts && v.parts[0] == :list && v.parts[1].size.between?(1, 6)
      v = real(v)
      return hold("cx.rt.json_str(#{v.code})?", :str) if json?(v.type)
      if any?(v.type) && (kinds_of(v.type) - %i[str json nil]).empty?
        return kinds_of(v.type).include?(:nil) ? fan(v) { |x| x.type == :nil ? NIL : keepable(x) } : fan(v) { |x| keepable(x) }
      end
      v
    end
    # What cannot outlive a request here (an object, a record) is kept for the request: each finds the module as a process
    # that has just started has it.
    def keepable_kind?(t)
      keep_blood(opt(t))
      true
    rescue Unsupported
      false
    end
    def for_now(name, t)
      k = keeper.name
      @ivars[[k, name]] = t
      "cx.#{ivar_name(k, name)}"
    end
    def keep_place(name) = "k_#{flat(keeper.name)}_#{name.to_s.delete("@")}"

    # ---------- what lasts: one value for the whole request ----------
    # What is kept between requests is copied into the request at its first use there, and every use in the request
    # is of that one copy: what is changed in it in place (`@memo[k] = v`, `@entries.clear`) is changed for the rest of
    # the request. When the request is this program's to answer, every copy it used is kept again (kept_commit); a
    # request that Rails answers keeps nothing, and all of it is forgotten around it (front.blood).
    def run
      super do
        @kslots, @lasting = {}, {}
        yield
        kept_commit_fn
      end
    end
    def slot_of(f, t)
      (@kept_state ||= {})[f] = t
      @kslots[f] = t
      copy, v = lines { x = tmp; emit "let #{x} = cx.#{f}.clone()"; from_keep(x, opt(t)) }
      emit "if !cx.l_#{f} {"
      @fn.lines.concat(copy)
      emit "cx.s_#{f} = #{coerce(v, opt(t)).code}"
      emit "cx.l_#{f} = true"
      emit "}"
      V.new("cx.s_#{f}", opt(t))
    end

    # A constant's object whose variable is changed while the program serves: a place that lasts for each such object
    # (its row, below the first N of its class's pool), with the image it had at the start, which is what forgetting
    # brings back. `lasting?` says so once a write to it has been compiled.
    def lasting!(c, name)
      n = (@rows[c] || []).size
      return false if n.zero?
      nope("#{name} of #{c}, changed while serving, in more than 64 objects that constants hold") if n > 64
      learn([:lasting, c, name], :bool)
      true
    end
    def lasting?(c, name) = (@rows[c] || []).any? && @types[[:lasting, c, name]]
    def lasting_place(c, name) = "lo_#{flat(c)}_#{member_name(name)}"
    # Before the object's variable is used: where it is a constant's object, its value for this request.
    def lasting_in(me, name)
      c = me.type[1]
      t = @types[[:ivar, c, name]] or return
      keep_blood(opt(t))
      n = @rows[c].size
      f = lasting_place(c, name)
      @lasting[[c, name]] = t
      i = tmp; emit "let #{i}: u64 = #{me.code}.to_u64()"
      copy, v = lines { x = tmp; emit "let #{x} = match cx.k_#{f} { .Some(all) => all[#{i}].clone(), .None => cx.k0_#{f}[#{i}].clone() }"; from_keep(x, opt(t)) }
      emit "if #{i} < #{n} && (cx.u_#{f} >> #{i}) & 1 == 0 {"
      @fn.lines.concat(copy)
      emit "#{field(me, name)} = #{coerce(v, opt(t)).code}"
      emit "cx.u_#{f} = cx.u_#{f} | (1u64 << #{i})"
      emit "}"
    end
    def lasting_set(me, name)
      c = me.type[1]
      # Set where nothing read it first in this pass: it lasts all the same.
      (t = @types[[:ivar, c, name]]) && (@lasting[[c, name]] ||= t)
      f = lasting_place(c, name)
      i = tmp; emit "let #{i}: u64 = #{me.code}.to_u64()"
      emit "if #{i} < #{@rows[c].size} { cx.u_#{f} = cx.u_#{f} | (1u64 << #{i}) }"
    end
    # At the start, once the constants are made: their image.
    def lasting_image
      @lasting.each do |(c, name), t|
        f = lasting_place(c, name)
        @rows[c].size.times do |i|
          k = to_keep(V.new(field(V.new("#{i}u32", [:inst, c]), name), opt(t)))
          emit "cx.k0_#{f}.push(#{k}.clone())"
        end
      end
    end
    def kept_commit_fn
      return if @kslots.empty? && @lasting.empty?
      function([:kept_commit], "kept_commit", file: "kept", kind: :module, mod: Object) do
        @kslots.each do |f, t|
          code, = lines { k = to_keep(V.new("cx.s_#{f}", opt(t))); emit "cx.#{f} = #{k}" }
          emit "if cx.l_#{f} {"
          @fn.lines.concat(code)
          emit "}"
        end
        @lasting.each do |(c, name), t|
          f = lasting_place(c, name)
          i = tmp
          code, = lines { k = to_keep(V.new(field(V.new("#{i}.to_u32()", [:inst, c]), name), opt(t))); emit "all[#{i}] = #{k}" }
          emit "if cx.u_#{f} != 0 {"
          emit "let all = match cx.k_#{f} { .Some(x) => x.clone(), .None => cx.k0_#{f}.clone() }"
          emit "for #{i} in 0..#{@rows[c].size}u64 { if (cx.u_#{f} >> #{i}) & 1 == 1 {"
          @fn.lines.concat(code)
          emit "} }"
          emit "cx.k_#{f} = .Some(move all)"
          emit "}"
        end
        NIL
      end
    end
    def keeping(fields, fresh, reset)
      super
      @kslots.each do |f, t|
        fields << "s_#{f}: #{blood(opt(t))}" << "l_#{f}: bool"
        fresh << "s_#{f}: #{zero(opt(t))}" << "l_#{f}: false"
        reset << "cx.l_#{f} = false" << "cx.s_#{f} = #{zero(opt(t))}"
      end
      @lasting.each do |(c, name), t|
        f = lasting_place(c, name)
        fields << "k0_#{f}: Vec<#{keep_blood(opt(t))}>" << "u_#{f}: u64"
        fresh << "k0_#{f}: []" << "u_#{f}: 0"
        reset << "cx.u_#{f} = 0"
      end
    end
    # The request is this program's: what it used of what lasts is kept again, before its writes are.
    def main_for(main)
      return super if @kslots.empty? && @lasting.empty?
      super.sub("cx.rt.keep()?\n") { "let _ = kept_commit(mut cx)?\ncx.rt.keep()?\n" }
    end

    def on_instance_variable_read_node(n)
      return super unless keeper && keeps?(n.name)
      t = @types[[:kept, keeper.name, n.name]] or return NIL
      f = keep_place(n.name)
      return V.new(for_now(n.name, t), opt(t)) unless keepable_kind?(t)
      slot_of(f, t)
    end
    def on_instance_variable_write_node(n)
      return super unless keeper && keeps?(n.name)
      v = keepable(expr(n.value))
      key = [:kept, keeper.name, n.name]
      learn(key, bare(v.type)) unless v.type == :nil
      t = @types[key] or return v
      f = keep_place(n.name)
      unless keepable_kind?(t)
        emit "#{for_now(n.name, t)} = #{coerce(v, opt(t), n).code}"
        return v
      end
      slot_of(f, t)
      emit "cx.s_#{f} = #{coerce(v, opt(t), n).code}"
      emit "cx.l_#{f} = true"
      v
    end
    def on_instance_variable_or_write_node(n)
      return super unless keeper
      if @fn.kind == :module && !container?(n.value)
        begin
          return super
        rescue Unsupported => e
          raise if e.is_a?(Blocked) || e.is_a?(Refused) || !keeps?(n.name)
        end
      end
      keeps?(n.name)
      now = on_instance_variable_read_node(n)
      @fn.depth += 1
      code, = lines { on_instance_variable_write_node(n) }
      @fn.depth -= 1
      emit "if !(#{truth(now)}) {"
      @fn.lines.concat(code)
      emit "}"
      on_instance_variable_read_node(n)
    end
    # A module's attribute (mattr_accessor, cattr_accessor) that the app sets while serving: kept between requests as
    # the module's own @x is, from nil at the start (one set when the app started and changed later is refused).
    def mattr_place(mod, name) = "k_#{flat(mod.name)}__#{name}"
    def mattr_start(mod, name, n)
      x = mod.class_variable_get(:"@@#{name}")
      nope("#{mod.name}.#{name}, set when the app started and changed later: a #{x.class}", n) unless x.nil?
    end
    def mattr_read(mod, name, n)
      mattr_start(mod, name, n)
      t = @types[[:kept, mod.name, :"@@#{name}"]] or return NIL
      nope("#{mod.name}.#{name}, which holds #{show(t)}", n) unless keepable_kind?(t)
      slot_of(mattr_place(mod, name), t)
    end
    def mattr_write(mod, name, arg, n)
      mattr_start(mod, name, n)
      v = keepable(expr(arg))
      key = [:kept, mod.name, :"@@#{name}"]
      learn(key, bare(v.type)) unless v.type == :nil
      t = @types[key] or return v
      nope("#{mod.name}.#{name}= of #{show(t)}", n) unless keepable_kind?(t)
      f = mattr_place(mod, name)
      slot_of(f, t)
      emit "cx.s_#{f} = #{coerce(v, opt(t), n).code}"
      emit "cx.l_#{f} = true"
      v
    end
    # `@memo ||= {}`: a list, hash or set made empty, to be filled in place, is kept as it is filled.
    def container?(v)
      return true if v.is_a?(Prism::HashNode) || v.is_a?(Prism::ArrayNode)
      v.is_a?(Prism::CallNode) && v.name == :new && v.receiver.is_a?(Prism::ConstantReadNode) && %i[Hash Array Set].include?(v.receiver.name)
    end
    # `@memo[k] = v` where the module keeps @memo: what it holds is learned of what it keeps.
    def grow(n, type)
      r = n.receiver
      r = r.receiver while r.is_a?(Prism::CallNode) && %i[<< push append concat add merge].include?(r.name) && r.receiver
      r = r.body.body[0] while r.is_a?(Prism::ParenthesesNode) && r.body.is_a?(Prism::StatementsNode) && r.body.body.size == 1
      return super unless (r.is_a?(Prism::InstanceVariableReadNode) || r.is_a?(Prism::InstanceVariableOrWriteNode)) && keeper && keeps?(r.name)
      learn([:kept, keeper.name, r.name], type)
      true
    end
    def kept_fields = (@kept_state || {}).map { |f, t| [f, "Option<#{keep_blood(t)}>"] } + (@lasting || {}).map { |(c, name), t| ["k_#{lasting_place(c, name)}", "Option<Vec<#{keep_blood(opt(t))}>>"] }
  end
  class Compiler
    prepend Kept
  end
end
