module Bor
  # Set: a list in which nothing stands twice, in the order things were put in, as Ruby keeps it. It lives where
  # lists live; what differs is what `<<`, `|`, `==` and their like mean.
  module Sets
    def set?(t) = t.is_a?(Array) && t[0] == :set
    def blood(t) = set?(t) ? blood([:arr, t[1]]) : super
    def zero(t) = set?(t) ? zero([:arr, t[1]]) : super
    def show(t) = set?(t) ? (t[1] == :nil ? "an empty set" : "a set of #{show(t[1])}") : super
    def join(a, b, at = nil)
      return super unless set?(a) && set?(b) && a != b
      return b if a[1] == :nil
      return a if b[1] == :nil
      [:set, join([:arr, a[1]], [:arr, b[1]], at)[1]]
    end
    def coerce(v, t, node = nil)
      return super unless set?(v.type) && set?(t) && v.type != t
      V.new(super(listed(v), [:arr, t[1]], node).code, t)
    end
    # The set as the list it is kept as, and a list known to hold nothing twice as a set.
    def listed(v) = V.new(v.code, [:arr, v.type[1]], v.lit, v.parts)
    def as_set(l)
      l = settle(real(l))
      nope("a set of #{show(l.type)}") unless arr?(l.type)
      V.new(l.code, [:set, l.type[1]])
    end
    def settle(v) = set?(v.type) && v.code.nil? ? as_set(listed(v)) : super
    def real(v) = set?(v.type) && v.code.nil? ? as_set(listed(v)) : super
    def from_ruby(x)
      return super unless defined?(Set) && x.is_a?(Set)
      l = super(x.to_a) or return nil
      V.new(l.code, [:set, l.type[1]], l.lit, l.parts)
    end
    def to_text(v) = set?(v.type) ? nope("a set inside a text") : super
    # A set is never the same as what is no set: `cached == :nothing_kept`.
    def equal(a, b, no)
      return super unless set?(a.type) != set?(b.type) && [a, b].none? { _1.type.is_a?(Array) && %i[any opt].include?(_1.type[0]) }
      V.new(no ? "true" : "false", :bool)
    end
    def blank(v) = set?(v.type) ? (v.type[1] == :nil ? "true" : "(#{len(listed(v))} == 0)") : super

    def asked(l, n, name, *vals) = list_call(l, Hashes::Rewritten.new(n, vals.map { given(_1, n) }, nil, name), vals.map { given(_1, n) }, true)
    def unique(l, n) = as_set(asked(l, n, :uniq))
    # Whatever can be gone through, as a list: the other side of `|`, `&`, `subset?`.
    def other_list(v, n)
      v = real(v)
      return listed(v) if set?(v.type)
      nope("a set and #{show(v.type)}", n) unless arr?(v.type) || tup?(v.type)
      as_list(v)
    end

    def class_call(me, n, args, used)
      if defined?(Set) && me.type[1] == Set && !n.block
        return V.new("0", [:set, :nil]) if n.name == :new && args.empty?
        return unique(other_list(expr(args[0]), n), n) if n.name == :new && args.size == 1
        return unique(list_of(args.map { settle(expr(_1)) }), n) if n.name == :[]
      end
      super
    end

    def typed_call(me, n, args, used)
      return set_call(me, n, args, used) if set?(me.type)
      if n.name == :to_set && args.empty? && (arr?(real_type(me)) || tup?(real_type(me)))
        return unique(n.block ? list_call(me, Hashes::Rewritten.new(n, [], n.block, :map), [], true) : as_list(me), n)
      end
      return super unless me.type.is_a?(Array) && me.type[0] == :opt && me.type[1] != :never && !nil.respond_to?(n.name) && @fn.kind != :middleware
      # A method nil does not have, asked of what may be nil: as in Ruby, the thing itself answers, and nil is an
      # error (need). What was written while trying it the other way is dropped.
      depth, vars = @fn.depth, @fn.vars.dup
      code, r = begin
        lines { super }
      rescue Blocked, Refused, StaticReturn
        raise
      rescue Unsupported
        @pending = nil
        @fn.depth, @fn.vars = depth, vars
        [nil, nil]
      end
      return (splice(code); r) unless r.nil?
      typed_call(need(me, n.name), n, args, used)
    end
    def binary(a, op, b, n)
      return super unless set?(a.type) && %i[== !=].include?(op)
      b = settle(b)
      return V.new(op == :== ? "false" : "true", :bool) unless set?(b.type)
      a, b = held(listed(settle(a))), held(listed(b))
      return V.new("(#{len(a)} #{op} #{len(b)})", :bool) if a.type[1] == :nil || b.type[1] == :nil
      rest = asked(a, n, :-, b)
      V.new("(#{"!" if op == :!=}(#{len(a)} == #{len(b)} && #{len(held(rest))} == 0))", :bool)
    end

    KEPT_SETS = %i[select filter reject dup clone each reverse_each freeze]
    def set_call(me, n, args, used)
      me = settle(me)
      l = listed(me)
      name = n.name
      one = -> { args.size == 1 or nope("#{name} with #{args.size} arguments", n); real(expr(args[0])) }
      case name
      when :<<, :add, :add?
        v = held(one.())
        t = me.type[1]
        want = t == :nil ? v.type : join(t, v.type)
        if want != t
          grow(n, [:set, want]) or nope("#{show(me.type)} that is given #{show(v.type)}", n)
          return name == :add? ? V.new("Option.Some(#{me.code})", [:opt, [:set, want]]) : me
        end
        l = held(l)
        there = asked(l, n, :include?, v)
        emit "if !(#{there.code}) { #{slot(arrays(t), l)}.push(#{coerce(v, t).code}) }"
        return me unless name == :add?
        hold("(if #{there.code} { Option<u32>.None } else { Option.Some(#{me.code}) })", [:opt, me.type])
      when :merge
        o = held(other_list(one.(), n))
        return me if o.type[1] == :nil
        want = me.type[1] == :nil ? o.type[1] : join(me.type[1], o.type[1])
        if want != me.type[1]
          grow(n, [:set, want]) or nope("#{show(me.type)} that is given #{show(o.type)}", n)
          return me
        end
        l = held(l)
        walk(o) do |x|
          there = asked(l, n, :include?, x)
          emit "if !(#{there.code}) { #{slot(arrays(want), l)}.push(#{coerce(x, want).code}) }"
        end
        me
      when :|, :+, :union then as_set(asked(l, n, :|, other_list(one.(), n)))
      when :&, :intersection then as_set(asked(l, n, :&, other_list(one.(), n)))
      when :-, :difference then as_set(asked(l, n, :-, other_list(one.(), n)))
      when :subset?, :<= then V.new("(#{len(held(asked(l, n, :-, other_list(one.(), n))))} == 0)", :bool)
      when :superset?, :>= then V.new("(#{len(held(asked(other_list(one.(), n), n, :-, l)))} == 0)", :bool)
      when :intersect?, :disjoint? then V.new("(#{len(held(asked(l, n, :&, other_list(one.(), n))))} #{name == :intersect? ? ">" : "=="} 0)", :bool)
      when :==, :!= then binary(me, name, one.(), n)
      when :present?, :blank?
        b = l.type[1] == :nil ? "true" : "(#{len(held(l))} == 0)"
        V.new(name == :blank? ? b : "!(#{b})", :bool)
      when :===, :contain? then asked(l, n, :include?, one.())
      when :to_set then args.empty? && !n.block ? me : nil
      when :to_a, :entries then args.empty? ? asked(l, n, :dup) : nil
      when :delete then (list_call(l, n, args, used); me)
      when :is_a?, :kind_of?, :instance_of? then nil
      else
        r = list_call(l, n, args, used) or return nil
        KEPT_SETS.include?(name) && arr?(real_type(r)) ? as_set(r) : r
      end
    end
    # In place of hashes.rb's: an empty list of nothing too.
    def len(l) = l.type[1] == :nil ? "0u64" : "#{slot(arrays(l.type[1]), l)}.len()"
  end
  Compiler.prepend(Sets)
end
