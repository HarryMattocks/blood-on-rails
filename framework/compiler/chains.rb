# x&.class&.name: a class is something only the compiler holds, so there is nothing to keep it in for the time the
# rest is asked. What is asked of it is worked out at once, where x is there.
module Bor
  module Chains
    def safe_call(n, used)
      r = n.receiver
      return super unless r.is_a?(Prism::CallNode) && r.safe_navigation? && r.name == :class && r.receiver && r.arguments.nil? && r.block.nil?
      safe_block(settle(expr(r.receiver))) do |x|
        k = typed_call(x, r, [], true) || nope("`class`", r)
        settle(typed_call(k, n, n.arguments&.arguments || [], used) || nope("`#{n.name}`", n))
      end
    end
    # A value, or Rails' where it is nil: what Ruby raises then is hers to say.
    def there_or_rails(v, why)
      v, t = held(v), tmp
      emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.elsewhere(#{q(why)}) }"
      V.new(t, v.type[1])
    end
    # Time.at(0) beside a time in a zone or nothing: a value of several kinds, one of them a moment.
    def unitable?(t) = t == :moment || super
    TIMES = %i[time moment ztime].freeze
    def compare(a, b, n)
      return super if a.type == b.type || !TIMES.include?(a.type) || !TIMES.include?(b.type)
      a, b = [a, b].map { |v| v.type == :ztime ? moment(held(v)) : v }
      super(V.new(a.code, :time), V.new(b.code, :time), n)
    end
    def equal(a, b, no)
      ks = [a, b].map { kinds_of(_1.type) }
      return super unless ks.all? { |k| (k & TIMES).any? && (k - TIMES - [:nil]).empty? } && ks.flatten.uniq.include?(:moment)
      # However it came to be, a time is the same as another at the same instant.
      a, b = [a, b].map do |v|
        next V.new(v.code, opt?(v.type) ? [:opt, :time] : :time) unless kinds_of(v.type).include?(:ztime) || any?(v.type)
        fan(v) { |x| x.type == :nil ? x : x.type == :ztime ? moment(held(x)) : V.new(x.code, :time) }
      end
      super(a, b, no)
    end
    def moment_call(me, n, args, used)
      return super unless n.name == :to_f && args.empty?
      V.new("(#{held(me).code}.to_f64() / 1000000.0)", :float)
    end
    # record.association(:pages).tap { _1.target = list }.loaded!: given what to hold, and with that it is loaded.
    # hash.each_value.find { ... }, hash.each_key.map(&:upcase), hash.each.with_index: with no block of its own such a
    # call stands for the values, the keys or the pairs, which whatever follows goes over.
    ALONE = { each_value: :values, each_key: :keys, each: :to_a, each_pair: :to_a }.freeze
    def typed_call(me, n, args, used)
      if n.block.nil? && args.empty? && used && ALONE.key?(n.name) && (hash?(bare(me.type)) || (me.type.is_a?(Array) && me.type[0] == :dhash) || me.type == :options)
        return super(me, Hashes::Rewritten.new(n, args, nil, ALONE[n.name]), args, used)
      end
      # nil.to_a is an empty list: of a list or a hash that may be nil, one of the same kind of things.
      if n.name == :to_a && args.empty? && n.block.nil? && opt?(me.type) && (arr?(me.type[1]) || hash?(me.type[1])) && !void?(me.type[1][1])
        me = held(me)
        x = tmp
        code, v = lines { @fn.depth += 1; r = held(settle(real(typed_call(V.new(x, me.type[1]), n, args, true)))); @fn.depth -= 1; r }
        if arr?(v.type)
          out = new_list(v.type[1])
          emit "if #{me.code} is .Some(#{x}) {"
          @fn.lines.concat(code)
          emit "#{out.code} = #{v.code}"
          emit "}"
          return out
        end
      end
      # "text".sum: the bytes of a text, added up.
      return hold("cx.rt.byte_sum(#{held(settle(me)).code})", :int) if n.name == :sum && args.empty? && n.block.nil? && %i[str safe].include?(me.type)
      return super unless n.name == :tap && me.type.is_a?(Array) && me.type[0] == :association_of && args.empty? && n.block
      call_block(blk_of(n.block), [me])
      me
    end
    def association_of_call(me, n, args, used)
      return me if n.name == :loaded! && args.empty? && n.receiver.is_a?(Prism::CallNode) && n.receiver.name == :tap && n.receiver.slice.match?(/\.target\s*=[^=]/)
      super
    end
    # SIZES.to_h { |name, width| [url_of(name), width] }, of a hash whose keys are known: once for each of them, so that
    # what is made of a key is made of one that is known.
    def options_call(me, n, args, used)
      if n.name == :to_h && n.block && args.empty? && me.lit && me.lit.size.between?(1, 8) && me.lit.none? { |k, v| maybe(v) || !k.is_a?(Symbol) }
        blk = blk_of(n.block)
        pairs = me.lit.map { |k, v| spread(call_block(blk, [list_of([from_ruby(k), v])]), 2).map { settle(real(_1)) } }
        kt, vt = [0, 1].map { |i| pairs.map { _1[i].type }.reduce { |a, b| join(a, b) } }
        out = hash_new(kt, vt)
        pairs.each { |k, v| hash_put(out, k, v) }
        return out
      end
      super
    end
    # nil || { a: 1 }, and a hash || anything: which it is, is known, and so its keys are.
    def both(n, stop_on_false)
      l = n.left
      # A local of a template that is named in its first line reads as a call.
      local = l.is_a?(Prism::LocalVariableReadNode) || (l.is_a?(Prism::CallNode) && l.receiver.nil? && l.arguments.nil? && l.block.nil? && @fn.vars.key?(l.name))
      if !stop_on_false && (local || l.is_a?(Prism::NilNode))
        a = expr(l)
        return a if a.type == :options && a.lit
        return expr(n.right) if a.type == :nil
      end
      super
    end
    def str_call(me, n, args, used)
      return super unless n.name == :rindex && args.size == 1 && !n.block && (by = expr(args[0])).type == :regex
      prog, = rx(by, n)
      hold("cx.rt.rx_last(#{text(prog)}, #{held(settle(me)).code}, [#{(by.parts || []).map(&:code).join(", ")}])?", [:opt, :int])
    end
    # @list -= other, a & b: as the method of that name.
    def binary(a, op, b, n)
      return super unless %i[- & |].include?(op) && arr?(bare(a.type)) && arr?(bare(b.type))
      a, b = need(settle(a), op), need(settle(b), :to_ary)
      list_call(a, Hashes::Rewritten.new(n, [given(b, n)], nil, op), [given(b, n)], true) || nope("`#{op}` between #{show(a.type)} and #{show(b.type)}", n)
    end
    def ruby_kind(t) = tup?(t) ? [Array] : super
    # a, b = value, where it is a list out of the cache or out of JSON: taken apart as the list it is.
    def spread(v, n, all = false)
      return super(from_cached(held(settle(v)).code, [:arr, cache_plain], nil), n, all) if v.type == :mvl
      if json?(bare(v.type)) && !v.parts && !all
        v = held(settle(v))
        kind = bare(v.type)
        return (0...n).map do |i|
          out, x = tmp, tmp
          emit "let #{out}: Option<rt.S> = .None"
          emit opt?(v.type) ? "if #{v.code} is .Some(#{x}) {" : "if true { let #{x} = #{v.code}"
          emit "if cx.rt.json_starts(#{x}, '[') { #{out} = cx.rt.json_at(#{x}, #{i})? }#{" else { #{out} = .Some(#{x}) }" if i.zero?}"
          emit "}"
          V.new(out, [:opt, kind])
        end
      end
      if any?(v.type) && kinds_of(v.type).include?(:mvl) && kinds_of(v.type).none? { |k| k.is_a?(Array) && %i[arr tup].include?(k[0]) }
        nope("a value of several kinds taken apart with a rest") if all
        v = held(settle(v))
        return (0...n).map { |i| settle(fan(v) { |x| spread(x, n)[i] || Compiler::NIL }) }
      end
      super
    end
    # A list of what never comes to be never comes to be itself.
    def settle(v) = v.is_a?(V) && v.code.nil? && v.parts && v.type == [:arr, :never] ? V.new("0", :never) : super
    # A list or a hash as a text ("#{list}", list.to_s) is what inspect says of it.
    INSPECT = Prism.parse("x.inspect").value.statements.body[0]
    def written_whole?(t) = arr?(t) || tup?(t) || hash?(t)
    def ready(p)
      return super unless p.is_a?(V) && !(p.parts && p.parts[0] != :list)
      p = real(p) if p.type == :options
      if any?(p.type) && kinds_of(p.type).any? { written_whole?(_1) }
        return fan(p) { |x| settle(V.new(nil, :str, nil, [x.type == :nil ? "" : ready(x)])) }
      end
      return super unless written_whole?(bare(p.type))
      safe_block(p) { |x| settle(typed_call(x, INSPECT, [], true) || nope("#{show(x.type)} inside a text")) }
    end
    def list_call(me, n, args, used)
      return typed_call(me, INSPECT, [], true) if n.name == :to_s && args.empty? && !n.block
      return from_ruby(false) if n.name == :html_safe? && args.empty?
      # Two lists that are known here are taken from each other here.
      if n.name == :- && args.size == 1 && me.lit.is_a?(Array) && me.lit.all?(String) && (o = expr(args[0]).lit).is_a?(Array) && o.all?(String) then return from_ruby(me.lit - o) end
      return super unless n.name == :rotate && args.size <= 1 && !n.block
      # The same things, begun that many places further on.
      me = held(as_list(me))
      return me if me.type[1] == :nil
      by = args[0] ? held(need(settle(expr(args[0])), :rotate)) : V.new("1i64", :int)
      nope("rotate(#{show(by.type)})", n) unless by.type == :int
      out, i = new_list(me.type[1]), tmp
      emit "for #{i} in 0..#{len(me)} { #{slot(arrays(me.type[1]), out)}.push(#{slot(arrays(me.type[1]), me)}[((#{i}.to_i64() + rt.modulo(#{by.code}, #{len(me)}.to_i64())) % #{len(me)}.to_i64()).to_u64()]) }"
      out
    end
    def hash_call(me, n, args, used) = n.name == :to_s && args.empty? && !n.block ? typed_call(me, INSPECT, [], true) : super
    # where(id: kept[:ids]), of a hash that holds things of several kinds: asked as the kind it turns out to be. So is
    # a condition on an association by a record of one of several models; one of another model is Rails' to judge.
    def where(me, opts, n, wrap = nil)
      k, v = opts.find do |k, v|
        next unless v.is_a?(V) && any?(v.type)
        r = @app.reflection(me.type[1], k.to_s)
        r ? r.macro == :belongs_to && !r.polymorphic? && !cols(me.type[1]).any? { _1.name == k.to_s } : kinds_of(v.type).any? { arr?(_1) }
      end if opts.is_a?(Hash)
      return super unless v
      to = @app.reflection(me.type[1], k.to_s)&.klass&.name
      me = held(me)
      fan(v) { |x| to && x.type != :nil && x.type != [:obj, to] ? nope("a condition on #{k} by #{show(x.type)}", n) : where(me, opts.merge(k => x), n, wrap) }
    end
    # url_for(hash.merge(only_path: true)): the page's own address with what the hash holds as its query.
    def free_call(n, args, used)
      return super unless n.receiver.nil? && n.name == :url_for && args.size == 1 && !n.block && %i[controller view].include?(@fn.kind)
      m = args[0]
      return super unless m.is_a?(Prism::CallNode) && m.name == :merge && m.receiver && m.block.nil? && !m.safe_navigation? && m.arguments&.arguments&.size == 1 && m.arguments.arguments[0].is_a?(Prism::KeywordHashNode)
      vals, o = arguments(m.arguments.arguments)
      return super unless vals.empty? && (o.keys - %i[only_path host protocol port]).empty?
      h = real(expr(m.receiver))
      hash?(h.type) ? page_address(n, o, h) : nope("url_for of #{show(h.type)}", n)
    end
    # The name a polymorphic association keeps for a model.
    # Scoping a setting of PostgreSQL to one transaction: connection.open_transactions tells whether there is one
    # already, connection.execute("SET LOCAL name = ...") sets it. The program keeps one transaction open for the
    # whole request, so the setting is put back where the app's own ends (in_transaction).
    LOCAL = /\ASET LOCAL ([a-z_][\w.]*) (?:=|TO) /i
    # form_with(**(ours ? { url: a } : { url: b, method: :get })), button_to with the same: a method that is there on one
    # path only makes two forms. One that is a word worked out is not known here, and is never taken for none.
    def write_tag_form_with(n, args, block) = by_method(n, args, 0) { |given| super(n, given, block) }
    def write_tag_button_to(n, args, block) = by_method(n, args, args.size - 1) { |given| super(n, given, block) }
    def by_method(n, args, at)
      return yield(args) unless args[at].is_a?(Prism::KeywordHashNode) || args[at].is_a?(Given)
      o = expr(args[at])
      return yield(args) unless o.is_a?(V) && o.type == :options && o.lit.is_a?(Hash) && (m = o.lit[:method])
      with = ->(h) { [*args[0...at], given(V.new(nil, :options, h), n), *args[at + 1..]] }
      m = from_ruby(@there_said[m]).tap { |w| @maybe[w] = maybe(m) } if maybe(m) && @there_said&.key?(m)
      # method: (set ? :delete : :post): one of two words the source spells out, by a name that is only read: two forms.
      if m.lit.nil? && m.type != :nil && (pick = either_word(args[at]))
        test, one, other = pick
        c = hold(truth(settle(expr(test))), :bool).code
        yes, = lines { @fn.depth += 1; yield(with.(o.lit.merge(method: from_ruby(one)))); @fn.depth -= 1 }
        no, = lines { @fn.depth += 1; yield(with.(o.lit.merge(method: from_ruby(other)))); @fn.depth -= 1 }
        emit "if #{c} {"
        @fn.lines.concat(yes)
        emit "} else {"
        @fn.lines.concat(no)
        emit "}"
        return
      end
      nope("a form whose method is worked out", n) unless m.type == :nil || m.lit.is_a?(Symbol) || m.lit.is_a?(String)
      there = maybe(m) or return yield(args)
      there = hold(there, :bool).code
      yes, = lines { @fn.depth += 1; yield(with.(o.lit.merge(method: V.new(m.code, m.type, m.lit)))); @fn.depth -= 1 }
      no, = lines { @fn.depth += 1; yield(with.(o.lit.except(:method))); @fn.depth -= 1 }
      emit "if #{there} {"
      @fn.lines.concat(yes)
      emit "} else {"
      @fn.lines.concat(no)
      emit "}"
    end
    # The `method:` of a hash of options where it is `name ? :one : :other`: the name's node and the two words.
    def either_word(hash)
      return nil unless hash.is_a?(Prism::KeywordHashNode)
      pair = hash.elements.find { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "method" } or return nil
      v = pair.value
      v = v.body.body[0] while v.is_a?(Prism::ParenthesesNode) && v.body.is_a?(Prism::StatementsNode) && v.body.body.size == 1
      return nil unless v.is_a?(Prism::IfNode)
      other = v.respond_to?(:subsequent) ? v.subsequent : v.consequent
      test = v.predicate
      plain = test.is_a?(Prism::LocalVariableReadNode) || test.is_a?(Prism::InstanceVariableReadNode) || (test.is_a?(Prism::CallNode) && test.variable_call? && @fn.vars.key?(test.name))
      return nil unless plain && other.is_a?(Prism::ElseNode)
      words = [v.statements, other.statements].map { |st| st && st.body.size == 1 && st.body[0].is_a?(Prism::SymbolNode) ? st.body[0].unescaped.to_sym : (return nil) }
      [test, *words]
    end
    # remove_instance_variable(:@name) in an object's own method: it is there no more, neither set nor asked.
    def own(n, args)
      return super unless @fn.kind == :object && n.name == :remove_instance_variable && n.receiver.nil? && args.size == 1 && (name = expr(args[0]).lit).is_a?(Symbol)
      learn([:ivar, @fn.me.type[1], :"#{name}_set"], :bool)
      emit "if !(#{get_field(@fn.me, :"#{name}_set").code} ?? false) { fail cx.rt.elsewhere(#{q("#{name} removed where it is not set")}) }"
      was = held(settle(get_field(@fn.me, name)))
      set_field(@fn.me, name, V.new(".None", :nil), n)
      set_field(@fn.me, :"#{name}_set", V.new("false", :bool), n)
      was
    end
    def connection_call(me, n, args, used)
      if n.name == :open_transactions && args.empty?
        emit "if cx.w.depth > 1 { fail cx.rt.elsewhere(\"how many transactions are open, within more than one\") }"
        return hold("cx.w.depth", :int)
      end
      return super unless n.name == :execute && args.size == 1 && n.block.nil? && pg?
      sql = settle(expr(args[0]))
      head = sql.lit.is_a?(String) ? sql.lit : (raw = args[0]).is_a?(Prism::InterpolatedStringNode) && raw.parts[0].is_a?(Prism::StringNode) ? raw.parts[0].unescaped : ""
      name = head[LOCAL, 1] or nope("execute of SQL other than SET LOCAL", n)
      nope("SET LOCAL of #{show(sql.type)}", n) unless %i[str sql sqlq].include?(sql.type)
      @sets_local = true
      emit "if cx.w.depth == 0 { fail cx.rt.elsewhere(\"SET LOCAL outside a transaction\") }"
      emit "rt.w_local(mut cx.rt, mut cx.w, #{sql.code}, #{text(name)})?"
      # What the driver gives back is a thing nothing can be asked of here.
      used ? V.new("0i64", :held_lock) : V.new(".None", :nil)
    end
    def in_transaction(n)
      v = super
      once_more if @sets_local && !@locals_known
      @locals_known ||= @sets_local
      emit "if cx.w.depth == 0 { rt.w_locals_end(mut cx.rt, mut cx.w)? }" if @sets_local
      v
    end
    def class_call(me, n, args, used)
      if me.type[1] == CGI && n.name == :escape && args.size == 1
        v = need(settle(expr(args[0])), :to_str)
        nope("CGI.escape of #{show(v.type)}", n) unless %i[str safe].include?(v.type)
        return hold("form_part(mut cx, #{v.code})", :str)
      end
      return super unless n.name == :polymorphic_name && args.empty? && me.type[1].is_a?(Class) && me.type[1] < ActiveRecord::Base
      from_ruby(me.type[1].polymorphic_name)
    end
  end
  class Compiler; prepend Chains; end
end
