module Bor
  # What a module or class keeps between requests in an instance variable of its own: `@top_bar = [value, until_at]`.
  # Every Ruby process has its own, and so has the compiled program. Only plain values are kept: texts, numbers, times,
  # lists and pairs of them. A request that may change something, and is answered by Rails, may change such a thing there:
  # so all of them are forgotten before it and after it (front.blood calls `forget`), and worked out again.
  module Kept
    NIL = V.new(".None", :nil).freeze
    PLAIN = { int: "i64", time: "i64", date: "i64", span: "i64", dspan: "i64", mspan: "i64", bool: "bool", float: "f64", str: "str", sym: "str", safe: "str" }
    def keep_blood(t)
      return PLAIN[t] if PLAIN[t]
      return "Option<#{keep_blood(t[1])}>" if opt?(t)
      return "Vec<#{keep_blood(t[1])}>" if arr?(t) && t[1] != :nil
      return "(#{t[1].map { keep_blood(_1) }.join(", ")})" if tup?(t)
      nope("#{show(t)} kept between requests by a module")
    end
    # The value as one that outlives the request, as code.
    def to_keep(v)
      t = v.type
      return "cx.rt.owned(#{v.code})" if %i[str sym safe].include?(t)
      return v.code if PLAIN[t]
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
      if arr?(t)
        r = tmp
        emit "let #{r}: #{keep_blood(t)} = []"
        walk(held(v)) { |x| k = to_keep(x); emit "#{r}.push(#{k})" }
        return r
      end
      nope("#{show(t)} kept between requests by a module")
    end
    # The kept value, back among those of the request.
    def from_keep(code, t)
      return hold("cx.rt.str(#{code})", t) if %i[str sym safe].include?(t)
      return hold(code, t) if PLAIN[t]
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
      list = new_list(t[1])
      x = tmp
      emit "for #{x} in #{code} {"
      emit "#{slot(arrays(t[1]), list)}.push(#{from_keep(x, t[1]).code})"
      emit "}"
      list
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

    def on_instance_variable_read_node(n)
      return super unless keeper && keeps?(n.name)
      t = @types[[:kept, keeper.name, n.name]] or return NIL
      f = keep_place(n.name)
      return V.new(for_now(n.name, t), opt(t)) unless keepable_kind?(t)
      (@kept_state ||= {})[f] = t
      x = tmp
      emit "let #{x} = cx.#{f}.clone()"
      from_keep(x, opt(t))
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
      (@kept_state ||= {})[f] = t
      emit "cx.#{f} = #{v.type == :nil ? ".None" : to_keep(held(coerce(v, opt(t), n)))}"
      v
    end
    def on_instance_variable_or_write_node(n)
      return super unless keeper
      if @fn.kind == :module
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
    def kept_fields = (@kept_state || {}).map { |f, t| [f, "Option<#{keep_blood(t)}>"] }
  end
  class Compiler
    prepend Kept
  end
end
