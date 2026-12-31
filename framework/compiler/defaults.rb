# frozen_string_literal: true
# Hashes with a default: `Hash.new(0)` and `Hash.new { |h, k| h[k] = ... }`.
#
# What `h[k]` gives for a key that is not there is part of the hash's type, `[:dhash, K, V, default]`, so that every
# place that asks knows it: a value the source spells out (a number, true or false, a symbol), or the block. The hash
# itself is kept as any hash is. Whatever does not look at the default (each, keys, sum, sort_by, to_json, ...) is
# asked of it as a plain hash; what would have to carry the default further in a way not written here is not compiled.
#
# A block is compiled where the key is asked for, so it may use nothing but what it is given: its hash, its key and
# what it makes itself. One that puts the value in (`h[k] = ...`) is read back out of the hash, so that the list or
# hash that was put in is the one that is filled afterwards.
module Bor
  module Defaults
    BLOCKS = {}
    # What reads the default, or would hand the hash on without it.
    DENIED = %i[values_at default= default_proc default_proc= to_proc compare_by_identity presence merge! update compact! transform_values! transform_keys! replace clear shift
                deep_merge deep_merge! reverse_merge reverse_merge! with_defaults with_defaults! with_indifferent_access deep_dup try try!]
    # What answers with the hash it was asked of.
    ITSELF = %i[each each_pair each_key each_value freeze delete_if keep_if select! filter! reject!]
    # What answers with a new hash that keeps the default.
    KEPT = %i[dup clone merge compact]

    def dhash?(t) = t.is_a?(Array) && t[0] == :dhash
    # The same hash, asked as a plain one; one that may be nil stays one that may be nil.
    def plain(v)
      return V.new(v.code, [:hash, v.type[1], v.type[2]], nil, nil, v.root) if dhash?(v.type)
      opt?(v.type) && dhash?(v.type[1]) ? V.new(v.code, [:opt, [:hash, v.type[1][1], v.type[1][2]]], nil, nil, v.root) : v
    end
    def dhash_in?(t) = dhash?(t) || (opt?(t) && dhash?(t[1]))
    def with_default(v, d) = V.new(v.code, [:dhash, v.type[1], v.type[2], d])
    def show(t) = dhash?(t) ? "#{show([:hash, t[1], t[2]])} with a default" : super
    def ruby_kind(t) = dhash?(t) ? [Hash] : super
    def join(a, b, at = nil)
      return super unless dhash?(a) && dhash?(b) && a != b && a[3] == b[3]
      [:dhash, join(a[1], b[1], at), join(a[2], b[2], at), a[3]]
    end
    def coerce(v, t, node = nil)
      return super unless dhash?(t) && dhash?(v.type) && v.type != t && v.type[3] == t[3]
      # No key was ever put in it: it is empty, and a new one of the wider kind stands for it.
      return with_default(hash_new(t[1], t[2]), t[3]) if void?(v.type[1]) || void?(v.type[2])
      with_default(super(plain(v), [:hash, t[1], t[2]], node), t[3])
    end
    def json(v) = dhash_in?(v.type) && !v.parts ? super(plain(v)) : super
    def blank(v) = dhash?(v.type) ? (void?(v.type[1]) ? "true" : "(#{hkeys(plain(v))}.len() == 0)") : super
    def equal(a, b, no) = dhash_in?(a.type) || dhash_in?(b.type) ? super(plain(a), plain(b), no) : super
    def walk(me, unroll: false, &b) = dhash?(me.type) ? super(plain(me), unroll:, &b) : super
    def items(me, unroll: false, &b) = dhash?(me.type) ? super(plain(me), unroll:, &b) : super
    def as_list(me) = dhash?(me.type) ? super(plain(me)) : super

    # ---------- Hash.new ----------

    def class_call(me, n, args, used)
      return super unless me.type[1] == Hash && n.name == :new && (args.size == 1) != !n.block.nil? && args.size <= 1
      if n.block
        nope("Hash.new with this block", n) unless n.block.is_a?(Prism::BlockNode)
        d = default_block(n.block)
        return with_default(hash_new(:never, :never), d)
      end
      nope("Hash.new with these arguments", n) if args[0].is_a?(Prism::KeywordHashNode) || args[0].is_a?(Prism::SplatNode)
      v = expr(args[0])
      return V.new(nil, :options, {}) if v.type == :nil
      ok = !v.parts && !v.lit.nil? && [Integer, Float, Symbol, TrueClass, FalseClass].any? { v.lit.is_a?(_1) } && %i[int float sym bool].include?(v.type)
      nope("a hash whose default is #{show(v.type)}#{" worked out when the program runs" if v.lit.nil?}", n) unless ok
      with_default(hash_new(:never, v.type), [:v, v.lit])
    end
    # The block of Hash.new, looked at once: its names, that it is closed, and whether it puts its value in.
    def default_block(b)
      ps = b.parameters
      names = case ps
              when nil then []
              when Prism::BlockParametersNode
                p = ps.parameters
                nope("a default block with these parameters (#{ps.slice})", b) unless p.nil? || (p.requireds.size <= 2 && p.requireds.all? { _1.is_a?(Prism::RequiredParameterNode) } && p.optionals.empty? && p.rest.nil? && p.posts.empty? && p.keywords.empty? && p.keyword_rest.nil? && p.block.nil?)
                (p&.requireds || []).map(&:name)
              else nope("a default block with these parameters", b) end
      nope("a default block that gives nothing", b) if b.body.nil?
      closed(b.body, 0, b)
      stmts = b.body.is_a?(Prism::StatementsNode) ? b.body.body : [b.body]
      s = stmts.size == 1 ? stmts[0] : nil
      own = ->(x, name, depth = 0) { x.is_a?(Prism::LocalVariableReadNode) && x.name == name && x.depth == depth }
      storing = names.size == 2 && s.is_a?(Prism::CallNode) && s.name == :[]= && s.block.nil? && own.(s.receiver, names[0]) && (as = s.arguments&.arguments)&.size == 2 && own.(as[0], names[1])
      # Its hash is used for nothing else: what it gives is the value put in.
      nope("a default block that does more with its hash than put the value in (#{b.slice[0, 60]})", b) if !storing && names[0] && reads?(b.body, names[0], 0)
      nope("a default block that reads its own hash while it makes the value (#{b.slice[0, 60]})", b) if storing && reads?(as[1], names[0], 0)
      BLOCKS[b.slice] ||= b
      [:b, b.slice, storing]
    end
    def reads?(x, name, level)
      return true if (x.is_a?(Prism::LocalVariableReadNode) || x.is_a?(Prism::LocalVariableWriteNode) || x.is_a?(Prism::LocalVariableTargetNode) || x.class.name.start_with?("Prism::LocalVariable")) && x.name == name && x.depth == level
      inner = x.is_a?(Prism::BlockNode) || x.is_a?(Prism::LambdaNode) ? level + 1 : level
      x.compact_child_nodes.any? { reads?(_1, name, inner) }
    end
    # Nothing of the place the block was written in: it is compiled wherever a key is asked for.
    def closed(x, level, b)
      case x
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableTargetNode,
           Prism::ClassVariableReadNode, Prism::ClassVariableWriteNode, Prism::GlobalVariableReadNode, Prism::GlobalVariableWriteNode, Prism::SelfNode, Prism::YieldNode, Prism::ReturnNode, Prism::BreakNode,
           Prism::SuperNode, Prism::ForwardingSuperNode, Prism::DefNode, Prism::BlockArgumentNode
        nope("a default block that uses `#{x.slice[0, 30]}` of the place it was written in (#{b.slice[0, 60]})", b)
      when Prism::CallNode
        nope("a default block that calls `#{x.name}` of the place it was written in (#{b.slice[0, 60]})", b) if x.receiver.nil?
      end
      nope("a default block that uses `#{x.name}` of the place it was written in (#{b.slice[0, 60]})", b) if x.class.name.start_with?("Prism::LocalVariable") && x.depth > level
      inner = x.is_a?(Prism::BlockNode) || x.is_a?(Prism::LambdaNode) ? level + 1 : level
      x.compact_child_nodes.each { closed(_1, inner, b) }
    end

    # ---------- what is asked of it ----------

    def dhash_call(me, n, args, used)
      me = held(me)
      d = me.type[3]
      h = plain(me)
      name = n.name
      case name
      when :[]
        nope("[] with #{args.size} arguments", n) unless args.size == 1
        default_get(me, default_key(args[0]), n)
      when :dig
        nope("dig with no key", n) if args.empty?
        v = default_get(me, default_key(args[0]), n)
        args.size == 1 ? v : safe_on(v, Hashes::Rewritten.new(n, args[1..], nil, :dig))
      when :[]=, :store
        nope("#{name} with #{args.size} arguments", n) unless args.size == 2
        k, v = default_key(args[0]), real(expr(args[1]))
        hash_put(h, k, v) if default_widen(me, k.type, v.type, n)
        v
      when :default
        nope("the default of a hash that has a block for it", n) unless args.empty? && d[0] == :v
        from_ruby(d[1])
      when :to_h, :itself
        return me if n.block.nil? && args.empty?
        typed_call(h, n, args, used)
      when *DENIED then nope("`#{name}` on a hash with a default", n)
      when *ITSELF
        return nil if typed_call(h, n, args, used).nil?
        me
      when *KEPT
        r = typed_call(h, n, args, used)
        r && hash?(r.type) ? with_default(r, d) : r && nope("`#{name}` on a hash with a default", n)
      else typed_call(h, n, args, used) end
    end
    # A key as Ruby has it: an enum's value is its word.
    def default_key(a)
      k = settle(expr(a))
      k = to_text(k) if k.type.is_a?(Array) && k.type[0] == :enum
      if opt?(k.type) && k.type[1].is_a?(Array) && k.type[1][0] == :enum
        k = held(k)
        r = tmp
        emit "let #{r}: Option<rt.S> = .None"
        emit "if #{k.code} is .Some(x) {"
        emit "#{r} = .Some(#{to_text(V.new("x", k.type[1])).code})"
        emit "}"
        return V.new(r, [:opt, :str])
      end
      held(k)
    end
    # The hash learns what it holds, and keeps its default.
    def default_widen(h, kt, vt, n)
      k, v = join(h.type[1], kt), join(h.type[2], vt)
      return true if k == h.type[1] && v == h.type[2]
      # Inside its own block the hash is known by the block's name for it: the place that asked for the key holds it.
      site = @default_sites&.reverse_each&.find { |m, _| m.code == h.code }
      grow(site ? site[1] : n, [:dhash, k, v, h.type[3]]) or nope("#{show(h.type)} that is given #{show(kt)} and #{show(vt)}", n)
      false
    end
    def default_get(me, k, n)
      h, d, vt = plain(me), me.type[3], me.type[2]
      if d[0] == :v
        dv = from_ruby(d[1])
        return dv if void?(me.type[1])
        at = hash_at(h, k)
        return hold("(if #{at} >= 0 { #{hvals(h)}[#{at}.to_u64()] } else { #{coerce(dv, vt).code} })", vt)
      end
      blk = Blk.new(BLOCKS.fetch(d[1]), ctx_now, nil, false, @fn.brk_next)
      at = hash_at(h, k)
      depth = @fn.depth
      (@default_sites ||= []) << [me, n]
      code, v = begin
        lines { @fn.depth += 1; x = call_block(blk, [me, k]); real(x) }
      ensure
        @default_sites.pop
        @fn.depth = depth
      end
      nope("a default block that gives nothing", n) if v.type == :nil
      # What it gives is not yet what the hash holds: the hash learns it (a block that puts its value in has told it
      # already), and the program is compiled again.
      unless d[2] || v.type == :never || join(vt, v.type) == vt
        grow(n, [:dhash, me.type[1], join(vt, v.type), d]) or nope("#{show(me.type)} whose block gives #{show(v.type)}", n)
        vt = :never
      end
      if void?(vt)
        splice(code)
        return v
      end
      r = tmp
      emit "let #{r}: #{blood(vt)} = #{zero(vt)}"
      if void?(me.type[1]) then emit "if true {" else emit "if #{at} >= 0 { #{r} = #{hvals(h)}[#{at}.to_u64()] } else {" end
      splice(code)
      if d[2]
        # It put the value in: the one that stands in the hash is the one handed out.
        unless void?(me.type[1])
          now = hash_at(h, k)
          emit "if #{now} >= 0 { #{r} = #{hvals(h)}[#{now}.to_u64()] }"
        end
      elsif v.type != :never
        emit "#{r} = #{coerce(v, vt).code}"
      end
      emit "}"
      V.new(r, vt)
    end
    # `h[k] << x`, `h[a][b] += 1`: what is asked of the value of a key tells the hash what its values are.
    def grow(n, type)
      r = n.receiver
      r = r.receiver while r.is_a?(Prism::CallNode) && %i[<< push append concat add merge].include?(r.name) && r.receiver
      r = r.body.body[0] while r.is_a?(Prism::ParenthesesNode) && r.body.is_a?(Prism::StatementsNode) && r.body.body.size == 1
      if r.is_a?(Prism::CallNode) && r.name == :[] && r.receiver && r.arguments&.arguments&.size == 1 && r.block.nil? && !r.safe_navigation?
        inside = r.receiver
        if inside.is_a?(Prism::LocalVariableReadNode) || inside.is_a?(Prism::InstanceVariableReadNode) || (inside.is_a?(Prism::CallNode) && (inside.name == :[] || (inside.receiver.nil? && inside.arguments.nil?)))
          t = begin
            bare(lines { expr(inside) }[1].type)
          rescue Unsupported
            nil
          end
          return grow(Hashes::Rewritten.new(r, [], nil, :[]), [:dhash, t[1], join(t[2], type), t[3]]) if dhash?(t)
          # counts[name][value] = n: the hash under a name learns, so the hash of them does.
          return grow(Hashes::Rewritten.new(r, [], nil, :[]), [:hash, t[1], join(t[2], type)]) if hash?(t) && (hash?(type) || arr?(type)) && !void?(t[1])
        end
      end
      super
    end
  end
  class Compiler
    prepend Defaults
  end
end
