module Bor
  # json and jsonb columns. A value of one is the piece of the stored text that says it, looked into where it stands. What
  # it is (a hash, a list, a text, a number) is only known while the program runs: each use says what it needs, and a value
  # that is something else sends the request to Rails. null is nil.
  module Json
    NIL = V.new(".None", :nil).freeze
    def blood(t) = t == :json || t == :jsonx ? "rt.S" : super
    def show(t) = { json: "a JSON value", jsonx: "a JSON value" }[t] || super
    def json?(t) = t == :json || t == :jsonx
    # `:jsonx` came from with_indifferent_access or symbolize_keys: its hashes are asked by symbols.
    def json_key(node, me, n)
      k = settle(expr(node))
      return k if k.type == :int
      nope("a JSON value asked by #{show(k.type)}", n) unless %i[str sym].include?(k.type)
      # A hash from a column has texts for keys: a symbol finds nothing there.
      return nil if k.type == :sym && me.type == :json
      nope("a hash with symbols for keys, asked by a text", n) if k.type == :str && me.type == :jsonx && me.lit != :both
      k
    end
    def json_at(me, k)
      return NIL if k.nil?
      k.type == :int ? hold("cx.rt.json_at(#{me.code}, #{k.code})?", [:opt, me.type]) : hold("cx.rt.json_get(#{me.code}, #{k.code})?", [:opt, me.type])
    end
    JSON_KINDS = { "Hash" => "{", "Array" => "[", "String" => '"', "TrueClass" => "t", "FalseClass" => "f" }
    JSON_LIST = %i[map each each_with_index select filter reject sum flat_map filter_map group_by index_by sort_by find detect any? all? none? first last reverse zip partition min_by max_by each_slice each_cons take drop compact uniq to_set join max min inject reduce tally flatten
                   each_with_object find_index index collect one? sort count take_while drop_while each_entry to_h]
    def json_call(me, n, args, used)
      me = held(me)
      case n.name
      when :[] then return json_at(me, json_key(args[0], me, n)) if args.size == 1
      when :dig
        return args.reduce(me) do |v, a|
          next v if v.type == :nil
          k = json_key(a, me, n)
          next json_at(v, k) unless opt?(v.type)
          x, r = tmp, tmp
          code, y = lines { json_at(V.new(x, me.type), k) }
          emit "let #{r}: Option<rt.S> = .None"
          emit "if #{v.code} is .Some(#{x}) {"
          @fn.lines.concat(code)
          emit "#{r} = #{y.type == :nil ? ".None" : y.code}"
          emit "}"
          V.new(r, [:opt, me.type])
        end
      when :fetch
        k = json_key(args[0], me, n)
        nope("fetch of a JSON value by a symbol", n) if k.nil?
        v = json_at(me, k)
        # One that is there and null is nil, which these two cannot tell apart: Rails can.
        there = "cx.rt.json_has(#{me.code}, #{k.code})?"
        emit "if #{v.code} is .None && #{there} { fail cx.rt.elsewhere(\"fetch of a JSON null\") }" if k.type != :int
        other = args[1] ? expr(args[1]) : nil
        # What stands in for a missing part is a part itself when it is empty.
        other = other.type == :options && other.lit == {} ? V.new(text("{}"), me.type) : other.type == [:arr, :nil] ? V.new(text("[]"), me.type) : settle(other) if other
        if other.nil? && n.block.nil?
          t = tmp
          emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.elsewhere(\"a key a JSON value does not have\") }"
          return V.new(t, me.type)
        end
        code, other = lines { settle(call_block(blk_of(n.block), [k])) } unless other
        emit "if #{v.code} is .None {" if code
        @fn.lines.concat(code) if code
        t = join(me.type, other.type)
        r = tmp
        if code
          @fn.lines.pop(code.size + 1)
        end
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
        x = tmp
        emit "if #{v.code} is .Some(#{x}) { #{r} = #{coerce(V.new(x, me.type), t).code} } else {"
        @fn.lines.concat(code) if code
        emit "#{r} = #{coerce(other, t).code}" unless other.type == :never
        emit "}"
        return V.new(r, t)
      when :key?, :has_key?, :member? then k = json_key(args[0], me, n); return k ? V.new("cx.rt.json_has(#{me.code}, #{k.code})?", :bool) : from_ruby(false)
      when :include?
        # A text is asked for a piece of itself, a list for one of its things: which it is, is known when it is read.
        me = held(me)
        out = tmp
        emit "let #{out} = false"
        emit "if cx.rt.json_starts(#{me.code}, '\"') {"
        code, r = lines do
          @fn.depth += 1
          begin
            truth(settle(typed_call(hold("cx.rt.json_str(#{me.code})?", :str), n, args, used) || nope("include? of a text")))
          rescue Blocked, Refused
            raise
          rescue Unsupported
            nil
          ensure
            @fn.depth -= 1
          end
        end
        if r then @fn.lines.concat(code); emit "#{out} = #{r}"
        else emit "fail cx.rt.elsewhere(#{q("include? of a JSON value that is a text (#{where_now})")})" end
        emit "} else {"
        @fn.depth += 1
        l = truth(settle(typed_call(json_items(me), n, args, used)))
        @fn.depth -= 1
        emit "#{out} = #{l}"
        emit "}"
        return V.new(out, :bool)
      when :nil? then return from_ruby(false)
      when :blank? then return V.new("cx.rt.json_blank(#{me.code})", :bool)
      when :present? then return V.new("!cx.rt.json_blank(#{me.code})", :bool)
      when :presence then return hold("(if cx.rt.json_blank(#{me.code}) { Option<rt.S>.None } else { .Some(#{me.code}) })", [:opt, me.type])
      when :is_a?, :kind_of?, :instance_of?
        k = expr(args[0]).type.then { _1.is_a?(Array) && _1[0] == :class ? _1[1] : nope("is_a? of something", n) }
        return json_is(me, k, n)
      when :size, :length, :count then return hold("cx.rt.json_len(#{me.code})?", :int) if args.empty? && n.block.nil?
      when :empty? then return V.new("(#{hold("cx.rt.json_len(#{me.code})?", :int).code} == 0)", :bool)
      when :keys then return hold("#{list_from("json_keys", me, :str)}", [:arr, me.type == :jsonx ? :sym : :str])
      when :values then return hold(list_from("json_values", me, [:opt, me.type]), [:arr, [:opt, me.type]])
      when :deep_dup, :dup, :clone, :freeze, :itself, :as_json then return me if args.empty?
      # The keys of a hash from a column are texts already.
      when :stringify_keys, :deep_stringify_keys then return me if args.empty? && me.type == :json
      when :to_a then return json_items(me) if args.empty?
      when :to_h, :to_hash then return hold("cx.rt.json_only(#{me.code}, '{')?", me.type).then { |v| V.new(v.code, me.type) } if args.empty? && n.block.nil?
      when :with_indifferent_access then return V.new(hold("cx.rt.json_only(#{me.code}, '{')?", me.type).code, :jsonx, :both)
      when :symbolize_keys, :deep_symbolize_keys then return V.new(hold("cx.rt.json_only(#{me.code}, '{')?", me.type).code, :jsonx)
      when :to_s then return hold("cx.rt.json_text(#{me.code})?", :str) if args.empty?
      when :inspect then return hold("cx.rt.json_inspect(#{me.code})?", :str) if args.empty?
      when :to_i then return hold("cx.rt.json_to_i(#{me.code})?", :int) if args.empty?
      when :to_f then return hold("cx.rt.json_to_f(#{me.code})?", :float) if args.empty?
      when :slice
        return typed_call(json_pairs(me), n, args, used)
      when :except, :merge, :select, :filter, :reject, :transform_values, :any?, :each_pair, :sort_by, :sum, :map
        # As a hash of the program, whose values are still JSON.
        two = n.block.is_a?(Prism::BlockNode) && n.block.parameters.is_a?(Prism::BlockParametersNode) && n.block.parameters.parameters&.requireds.to_a.size == 2
        return typed_call(json_pairs(me), n, args, used) if %i[except merge transform_values each_pair].include?(n.name) || (two && %i[select filter reject].include?(n.name))
      end
      # With two names for the block it is a hash that is gone through; else a list.
      if JSON_LIST.include?(n.name)
        two = n.block.is_a?(Prism::BlockNode) && (ps = n.block.parameters).is_a?(Prism::BlockParametersNode) && ps.parameters&.requireds.to_a.size == 2 && !%i[each_with_index inject reduce each_with_object].include?(n.name)
        return typed_call(two ? json_pairs(me) : json_items(me), n, args, used)
      end
      return typed_call(json_as(me, :int), n, args, used) if Integer.method_defined?(n.name) && !String.method_defined?(n.name)
      return typed_call(json_as(me, :str), n, args, used) if String.method_defined?(n.name)
      nil
    end
    def ready(p)
      if p.is_a?(V) && !p.parts && any?(p.type) && (kinds_of(p.type).map { bare(_1) } & %i[json jsonx date ztime]).any?
        return fan(p) { |x| x.type == :nil ? from_ruby("") : settle(V.new(nil, :str, nil, [ready(x)])) }
      end
      return super unless p.is_a?(V) && !p.parts && opt?(p.type) && %i[json jsonx date ztime].include?(p.type[1])
      p = held(p)
      x, r = tmp, tmp
      code, t = lines { settle(to_text(V.new(x, p.type[1]))) }
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{p.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = .Some(#{t.code})"
      emit "}"
      V.new(r, [:opt, :str])
    end
    # What nil answers to as well: nil.to_i is 0.
    def typed_call(me, n, args, used)
      return super unless opt?(me.type) && json?(me.type[1]) && %i[to_i to_s to_f to_a to_h].include?(n.name) && args.empty? && n.block.nil?
      me = held(me)
      x = tmp
      code, v = lines { settle(json_call(V.new(x, me.type[1]), n, args, used)) }
      # nil.to_h is a hash with nothing in it: as a JSON value, the text of one.
      none = n.name == :to_h ? (json?(v.type) ? V.new(text("{}"), v.type) : nope("to_h of a JSON value that may be nil", n)) : from_ruby(nil.public_send(n.name))
      r = tmp
      emit "let #{r}: #{blood(v.type)} = #{n.name == :to_a ? "#{arrays(v.type[1])}_new([])" : none.code}"
      emit "if #{me.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = #{v.code}"
      emit "}"
      V.new(r, v.type)
    end
    def jsonx_call(me, n, args, used) = json_call(me, n, args, used)

    def list_from(f, me, t)
      l = tmp
      emit "let #{l} = cx.rt.#{f}(#{me.code})?"
      json_rows(l, t).code
    end
    def json_rows(l, t)
      list = new_list(t)
      emit "#{slot(arrays(t), list)}.append_copy(#{l})"
      list
    end
    def json_items(me) = hold(list_from("json_values", V.new(hold("cx.rt.json_list(#{me.code}, #{q(where_now)})?", me.type).code, me.type), [:opt, me.type]), [:arr, [:opt, me.type]])
    def json_pairs(me)
      h = hash_new(me.type == :jsonx ? :sym : :str, [:opt, me.type])
      emit "#{hkeys(h)}.append_copy(cx.rt.json_keys(#{me.code})?)"
      emit "#{hvals(h)}.append_copy(cx.rt.json_values(cx.rt.json_only(#{me.code}, '{')?)?)"
      h
    end
    # Array(x): a list as it is, nothing as an empty one, anything else as a list of one. Only a hash becomes pairs.
    def array_of(v, n)
      t = v.type
      return list_of([]) if t == :nil
      if opt?(t)
        out = tmp
        x = V.new(tmp, t[1])
        code, l = lines { real(array_of(x, n)) }
        emit "let #{out}: u32 = #{arrays(l.type[1])}_new([])"
        emit "if #{v.code} is .Some(#{x.code}) {"
        @fn.lines.concat(code)
        emit "#{out} = #{l.code}"
        emit "}"
        return V.new(out, l.type)
      end
      if json?(t)
        v = held(v)
        l = tmp
        emit "if cx.rt.json_starts(#{v.code}, '{') { fail cx.rt.elsewhere(\"Array of a hash from JSON\") }"
        emit "let #{l}: Vec<Option<rt.S>> = if cx.rt.json_starts(#{v.code}, '[') { cx.rt.json_values(#{v.code})? } else { [Option<rt.S>.Some(#{v.code})] }"
        return json_rows(l, [:opt, t])
      end
      return typed_call(v, Hashes::Rewritten.new(n, [], nil, :to_a), [], true) if arr?(t) || hash?(t) || tup?(t) || (t.is_a?(Array) && t[0] == :rel)
      # One of several kinds: each as it would be alone, where all come to lists of one kind.
      return fan(v) { |x| real(array_of(x, n)) } if any?(t) && !static?(v)
      nope("Array of #{show(t)}", n) if any?(t) || static?(v)
      list_of([v])
    end
    # The value as one of this kind, or Rails answers.
    def json_as(v, t)
      return v if json?(t)
      case t
      when :int then hold("cx.rt.json_int(#{v.code})?", :int)
      when :float then hold("cx.rt.json_float(#{v.code})?", :float)
      when :str then hold("cx.rt.json_str(#{v.code})?", :str)
      when :bool then hold("cx.rt.json_bool(#{v.code})?", :bool)
      else nope("a JSON value where #{show(t)} is wanted") end
    end
    def json_is(me, k, n)
      return from_ruby(true) if [Object, BasicObject, Kernel].include?(k)
      c = JSON_KINDS[App.name_of(k)]
      return V.new("cx.rt.json_starts(#{me.code}, #{c == '"' ? "'\"'" : "'#{c}'"})", :bool) if c
      return V.new("cx.rt.json_number(#{me.code}, #{{ "Integer" => 1, "Float" => 2, "Numeric" => 0 }[App.name_of(k)]})", :bool) if %w[Integer Float Numeric].include?(App.name_of(k))
      return from_ruby(false) if [NilClass, Symbol, Date, Time, Set].include?(k)
      nope("is_a?(#{k}) of a JSON value", n)
    end
    def kind_test(me, k, n)
      me = settle(me)
      return json_is(held(me), k, n) if json?(me.type)
      if opt?(me.type) && json?(me.type[1])
        return super if k == NilClass
        x = tmp
        return V.new("(match #{me.code} { .Some(#{x}) => #{json_is(V.new(x, me.type[1]), k, n).code}, .None => false })", :bool)
      end
      super
    end
    def coerce(v, t, node = nil)
      return super if v.type == t || !json?(bare(v.type)) || json?(bare(t)) || any?(t) || t == :never
      return json_as(v, t) if !opt?(v.type) && !opt?(t)
      if opt?(t)
        x, r = tmp, tmp
        return V.new(".Some(#{json_as(v, t[1]).code})", t) unless opt?(v.type)
        code, y = lines { json_as(V.new(x, v.type[1]), t[1]) }
        emit "let #{r}: #{blood(t)} = .None"
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = .Some(#{y.code})"
        emit "}"
        return V.new(r, t)
      end
      super
    end
    def truth(v)
      return "!cx.rt.json_starts(#{v.code}, 'f')" if json?(v.type)
      return "(match #{v.code} { .Some(x) => !cx.rt.json_starts(x, 'f'), .None => false })" if opt?(v.type) && json?(v.type[1])
      super
    end
    def json(v) = v.is_a?(V) && json?(v.type) && !v.parts && v.type != :options ? emit("cx.rt.json_again(#{settle(v).code})?") : super
    def blank(v) = json?(v.type) ? "cx.rt.json_blank(#{v.code})" : super
    def to_text(v, *more) = json?(v.type) ? hold("cx.rt.json_text(#{v.code})?", :str) : super
    def equal(a, b, no)
      a, b = b, a if json?(bare(b.type)) && !json?(bare(a.type))
      return super unless json?(bare(a.type)) && b.type != :nil
      # A value of several kinds is compared as the kind it is.
      if any?(b.type)
        a = held(a)
        r = fan(b) { |x| equal(a, x, false) }
        return no ? V.new("!#{r.code}", :bool) : r
      end
      if json?(bare(b.type))
        if opt?(a.type) || opt?(b.type)
          a, b = [a, b].map { |v| held(coerce(v, opt(v.type))) }
          x, y, r = tmp, tmp, tmp
          emit "let #{r} = #{a.code} is .None && #{b.code} is .None"
          emit "if #{a.code} is .Some(#{x}) { if #{b.code} is .Some(#{y}) { #{r} = cx.rt.json_same(#{x}, #{y})? } }"
          return V.new(no ? "!#{r}" : r, :bool)
        end
        r = hold("cx.rt.json_same(#{a.code}, #{b.code})?", :bool)
        return no ? V.new("!#{r.code}", :bool) : r
      end
      if hash?(bare(b.type)) && bare(b.type)[1] == :never && !opt?(a.type) && !opt?(b.type)
        r = V.new("(cx.rt.json_starts(#{a.code}, '{') && cx.rt.json_blank(#{a.code}))", :bool)
        return no ? V.new("!#{r.code}", :bool) : r
      end
      b = settle(b)
      nope("a JSON value and #{show(b.type)} compared") unless %i[int str bool sym].include?(bare(b.type))
      return from_ruby(no) if bare(b.type) == :sym
      same = ->(x, y, t) { t == :int ? "cx.rt.json_is_int(#{x}, #{y})" : t == :bool ? "cx.rt.json_starts(#{x}, if #{y} { 't' } else { 'f' })" : "cx.rt.json_is_str(#{x}, #{y})?" }
      t = bare(b.type)
      code = if opt?(a.type) && opt?(b.type) then "(match #{a.code} { .Some(x) => (match #{b.code} { .Some(y) => #{same.("x", "y", t)}, .None => false }), .None => #{b.code} is .None })"
             elsif opt?(a.type) then "(match #{a.code} { .Some(x) => #{same.("x", b.code, t)}, .None => false })"
             elsif opt?(b.type) then "(match #{b.code} { .Some(y) => #{same.(a.code, "y", t)}, .None => false })"
             else same.(a.code, b.code, t) end
      V.new(no ? "!#{code}" : code, :bool)
    end
    # Arithmetic takes a number, and a sum with a text a text.
    def binary(a, op, b, n)
      return super if %i[== !=].include?(op) || !([a, b].any? { json?(bare(_1.type)) })
      a, b = need(settle(a), op), need(settle(b), :coerce)
      other = [a, b].map(&:type).reject { json?(_1) }[0]
      t = %i[str safe].include?(other) ? :str : other == :float ? :float : :int
      a, b = [a, b].map { |v| json?(v.type) ? json_as(v, t) : v }
      super(a, op, b, n)
    end
  end
  class Compiler
    prepend Json
  end
end
