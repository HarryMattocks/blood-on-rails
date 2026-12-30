module Bor
  # A list, a set or a hash is one thing however many names it has: made empty in one method, filled in another. The
  # program keeps each in a place for its kind, so when what is put in makes it a list of something wider, every name it
  # goes by must know. A method that puts more into what it was given tells the variable it was given from; where there
  # is no such variable to tell, the page is Rails', for a copy would be filled and the thing itself not.
  module Filled
    PUTS = %i[<< push append concat unshift prepend insert []= store add add? merge! update merge replace fill delete delete_if reject! select! keep_if map! compact! uniq! sort! sort_by! subtract clear pop shift transform_values! default=].freeze

    # What has no code of its own cannot be handed to a function: whatever kind it is, the method is written out in place.
    VALUES = %i[str safe sym int bool float time date nil never].freeze
    def static?(v)
      super || v.type == :cookies || (v.code.nil? && v.parts.nil? && (v.type.is_a?(Symbol) ? !VALUES.include?(v.type) : v.type.is_a?(Array) && %i[engine form association_of].include?(v.type[0])))
    end

    # A range is held here with its two ends: on one path only, or with nil on the other, it has nowhere to be.
    def coerce(v, t, node = nil)
      nope("a range that is there only sometimes") if %i[range bounds].include?(bare(v.type)) && t != v.type
      super
    end

    def kept_together?(t) = t.is_a?(Array) && (%i[arr set hash].include?(t[0]))
    # Whether a method changes what this name stands for in place: it calls something on it that does, or hands it on.
    def puts_into?(node, name)
      ((@puts_into ||= {}.compare_by_identity)[node] ||= {}).fetch(name) do |k|
        mine = ->(x) { x.is_a?(Prism::LocalVariableReadNode) && x.name == name }
        w = lambda do |x|
          case x
          when Prism::CallNode
            next true if x.receiver && mine.(x.receiver) && (PUTS.include?(x.name) || x.name.end_with?("!"))
            # Handed on, it may be filled there.
            next true if !PUTS.include?(x.name) && x.arguments&.arguments&.any? { |a| mine.(a) } && (x.receiver.nil? || x.receiver.is_a?(Prism::SelfNode) || x.receiver.is_a?(Prism::ConstantReadNode))
          when Prism::IndexOperatorWriteNode, Prism::IndexOrWriteNode, Prism::IndexAndWriteNode then next true if mine.(x.receiver)
          end
          x.compact_child_nodes.any?(&w)
        end
        @puts_into[node][k] = w.(node.body || node)
      end
    end
    # What was given under `name` as `v` is of the kind `t` where it was given to.
    def filled(node, name, v, t, at)
      return if t.nil? || t == v.type || !kept_together?(bare(v.type)) || !puts_into?(node, name)
      have, want = bare(v.type), bare(t)
      return if have == want || !kept_together?(want)
      # Made on the spot: nobody else has it.
      return if v.parts || v.lit
      if (full = v.code.to_s[/\Av_(\w+)\z/, 1]) && @types.key?(key = [:var, @fn.key, full.to_sym])
        learn(key, opt?(@types[key]) ? opt(want) : want)
      elsif @types[key || 0].nil?
        nope("#{show(have)} that a method makes #{show(want)}", at)
      end
    end
    # The same, all at once, for a function that has been compiled; `given` is what it was handed.
    def filled_by(key, node, given, at)
      given.each { |k, v| filled(node, k, v, @types[[:var, key, k]], at) unless k == :self }
    end
    # Made on the spot, for a function that fills it: with a place of its own.
    def handed(key, node, given)
      given.to_h do |k, v|
        t = @types[[:var, key, k]]
        fresh = t && kept_together?(v.type) && t != v.type && kept_together?(bare(t)) && (v.lit || v.parts) && puts_into?(node, k)
        [k, fresh ? coerce(v, bare(t)) : v]
      end
    end

    # A hash the compiler holds has no place at all: a method written out in place gets it under a name of its own.
    # When that method puts more into it, the name it was given from stands for the changed hash afterwards.
    Lent = Struct.new(:from, :was, :now)
    def lent_hashes(node, given, at)
      given.each_with_object({}) do |(k, v), out|
        next unless v.type == :options && v.lit.is_a?(Hash) && puts_into?(node, k)
        name = @fn.vars.find { |_, x| x.equal?(v) }&.first
        if name.nil?
          # One inside another hash that has a name.
          nope("a hash inside a hash, given to a method that changes it", at) if @fn.vars.any? { |_, x| x&.type == :options && x.lit.is_a?(Hash) && x.lit.each_value.any? { _1.equal?(v) } }
          next
        end
        out[k] = Lent.new(name, v, nil)
      end
    end
    def returned_hashes(lent, to, at)
      lent.each_value do |l|
        next if l.now.nil? || (l.now.type == :options && l.now.lit.equal?(l.was.lit))
        nope("a hash that a method changes and leaves in more than one way", at) if to.vals.any? || l.now.type != :options || l.now.lit.nil?
        nope("a hash that a method changes, given on one path only", at) unless on_the_path?(l.was)
        v = V.new(nil, :options, l.now.lit)
        @static_at[v] = (@scopes || []).dup
        @fn.vars[l.from] = v
      end
    end

    # Rack::Utils.parse_query(text): a hash of texts.
    def class_call(me, n, args, used)
      return super unless me.type[1] == Rack::Utils && n.name == :parse_query && args.size == 1 && !n.block && Rack::Utils.default_query_parser.instance_of?(Rack::QueryParser)
      s = settle(expr(args[0]))
      return s if s.type == :never
      h = hash_new(:str, [:opt, :str])
      return h if s.type == :nil
      nope("parse_query of #{show(s.type)}", n) unless %i[str safe].include?(bare(s.type))
      s = opt?(s.type) ? hold("(#{s.code} ?? #{zero(:str)})", :str) : held(s)
      emit "cx.rt.parse_query(#{s.code}, mut #{hkeys(h)}, mut #{hvals(h)})?"
      h
    end
  end
  class Compiler
    prepend Filled
  end
end
