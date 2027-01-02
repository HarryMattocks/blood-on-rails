module Bor
  # A block as the compiler holds it: its source and the place it was written in (`ctx`), or a piece of the compiler
  # itself (`native`). A lambda keeps `return` to itself.
  Blk = Struct.new(:node, :ctx, :native, :lambda, :brk)
  # Where `return`, `next` or `break` lands when what it leaves was written out in place. Each leaving is a jump:
  # the place writes its value down and fails with the landing's number, and the landing catches only its own.
  Landing = Struct.new(:id, :vals)
  # A method gives back something only the compiler can hold.
  class StaticReturn < StandardError
    attr_reader :key
    def initialize(key) = (super("a method that gives back what only the compiler can hold"); @key = key)
  end

  class Fn
    attr_accessor :nxt, :brk, :def_node
    # The whole template, where the function is one.
    attr_accessor :tree
    # Names that a block or a partial bound anew, and what each is called in the program: two blocks may both have an `n`.
    attr_accessor :renamed, :bindings
  end

  # Blocks, and methods that are written out where they are called: those that take a block, and those given something
  # only the compiler can hold (options, a lambda, a class). Nothing here is a closure or a call when the program runs.
  module Blocks
    NIL = V.new(".None", :nil).freeze
    CTX = %i[vars me cls mod kind file prefix ret blk def_node tree renamed]
    # Kinds of value that exist only while compiling.
    STATIC = %i[options proc regex range bounds names tag format arel attached]

    def ctx_now = CTX.to_h { [_1, _1 == :cls ? @fn.raw_cls : @fn.send(_1)] }
    def with_ctx(c)
      old = ctx_now
      c.each { |k, v| @fn.send(:"#{k}=", v) }
      return yield unless c.key?(:vars)
      # A block or a method written out here has names of its own: those it gives a value only on some paths are
      # emptied each time it is gone into (core.rb var), since the code may be gone through more than once.
      fn, buf, at = @fn, @fn.lines, @fn.lines.size
      ((@fresh ||= {}.compare_by_identity)[fn] ||= []) << []
      deep = @fresh[fn].size
      r = yield
      mine = @fresh[fn].pop.uniq
      deep = nil
      nope("names of a block whose code stands somewhere else than where it began") if mine.any? && !buf.equal?(fn.lines)
      buf.insert(at, *mine.map { "\0empty #{_1}" }) if mine.any?
      r
    ensure
      # Left by a refusal: what was noted for this body, and for any inside it, goes with it. ($! would also be there
      # where the whole of this runs inside a rescue, as a block that is compiled a second way does.)
      @fresh[fn].pop(@fresh[fn].size - deep + 1) if deep && @fresh[fn].size >= deep
      old.each { |k, v| @fn.send(:"#{k}=", v) }
    end
    def function(key, name, args: {}, **opts, &block)
      node, @def_next = @def_next, nil
      outer, held = @fn, @pending
      super(key, name, args:, **opts) { @fn.def_node = node; block.call }
    rescue StandardError, SystemStackError
      # Whoever catches this finds the compiler where it was: no half-made function, and the one before it current.
      @fn, @pending = outer, held
      @fns.delete(key) if @fns.key?(key) && @fns[key].nil?
      raise
    end
    def landing = Landing.new(@jumps = (@jumps || 0) + 1, [])
    def static?(v) = STATIC.include?(v.type) || (v.type.is_a?(Array) && (v.type[0] == :class || (v.type[0] == :arr && v.parts && v.type[1] == :mixed)))

    # Leaves for a landing with a value.
    def leave(to, v)
      v = settle(v)
      emit "\u0001#{to.id}.#{to.vals.size}\u0001"
      to.vals << v
      emit "cx.rt.jump = #{to.id}"
      emit "if true { fail rt.Raise {} }"
      V.new("0", :never)
    end
    # Writes what was compiled for a landing, and gives the value that comes out of it one way or the other.
    def land(to, code, last)
      # What only the compiler can hold comes out as it is when there is one way out; with more, it becomes a value.
      if static?(last) && !(last.parts && last.parts[0] == :list)
        if to.vals.empty?
          @fn.lines.concat(code)
          return last
        end
        more, last = lines { real(last) }
        code += more
      end
      t = [last, *to.vals].map(&:type).reduce { |a, b| join(a, b) }
      r = nil
      unless t.nil? || %i[nil never].include?(t)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
      end
      mark = "\u0001#{to.id}."
      code = code.flat_map do |l|
        next [l] unless l.start_with?(mark)
        v = to.vals[l[mark.size..].to_i]
        next [] unless r && v.type != :never
        # What makes the value fit is done where it leaves.
        more, fit = lines { coerce(v, t) }
        [*more, "#{r} = #{fit.code}"]
      end
      emit "try {" if to.vals.any?
      @fn.lines.concat(code)
      emit "#{r} = #{coerce(last, t).code}" if r && last.type != :never
      emit "} catch { rt.Raise { .. } => { if cx.rt.jump == #{to.id} { cx.rt.jump = 0 } else { fail rt.Raise {} } } }" if to.vals.any?
      return V.new(r, t) if r
      t == :never && to.vals.empty? ? V.new("0", :never) : NIL
    end

    # ---------- blocks ----------

    def blk_of(b)
      case b
      when nil, Blk then b
      when Prism::BlockNode, Prism::LambdaNode then Blk.new(b, ctx_now, nil, b.is_a?(Prism::LambdaNode), @fn.brk_next)
      when Prism::BlockArgumentNode
        x = b.expression
        return (@fn.blk.is_a?(Blk) ? @fn.blk : nil) if x.nil?
        if x.is_a?(Prism::SymbolNode)
          call = Prism.parse("x.#{x.unescaped}").value.statements.body[0]
          return Blk.new(nil, nil, ->(*a) { typed_call(a[0] || NIL, call, [], true) || nope("`#{x.unescaped}` on #{show(a[0].type)}", b) })
        end
        if x.is_a?(Prism::CallNode) && x.name == :method && x.receiver.nil? && x.arguments&.arguments&.size == 1 && (name = expr(x.arguments.arguments[0]).lit)
          return Blk.new(nil, nil, ->(*a) { send_named(nil, name, a, b) })
        end
        v = expr(x)
        return nil if v.type == :nil
        # &values, where it is known which word that is.
        if v.type == :sym && v.lit.is_a?(Symbol)
          call = Prism.parse("x.#{v.lit}").value.statements.body[0]
          return Blk.new(nil, nil, ->(*a) { typed_call(a[0] || NIL, call, [], true) || nope("`#{v.lit}` on #{show(a[0].type)}", b) })
        end
        nope("&#{x.slice} as a block", b) unless v.type == :proc
        v.lit
      else nope("this block", b) end
    end

    def call_block(blk, args)
      nope("yield where no block was given") unless blk.is_a?(Blk)
      return blk.native.call(*args) if blk.native
      n = blk.node
      to = landing
      with_ctx(blk.ctx) do
        was = [@fn.nxt, @fn.brk]
        @fn.nxt, @fn.brk = to, blk.brk
        @fn.ret = to if blk.lambda
        before = @fn.vars.keys
        code, v = begin
          lines { scope(block_params(n, args, blk.lambda)) { settle(body(n.body)) } }
        rescue StandardError
          @fn.nxt, @fn.brk = was
          raise
        end
        # A name first used inside the block is new each time the block runs.
        fresh = (@fn.vars.keys - before).filter_map { |k| x = @fn.vars.delete(k); "#{x.code} = #{zero(x.type)}" if x.code&.start_with?("v_") && opt?(x.type) }
        @fn.nxt, @fn.brk = was
        land(to, fresh + code, v)
      end
    end

    # The names a block gives its arguments. One list given to a block of several names is taken apart, as in Ruby.
    def block_params(n, args, lambda = false)
      ps = n.parameters
      case ps
      when nil then {}
      when Prism::NumberedParametersNode
        args = spread(args[0], ps.maximum) if ps.maximum > 1 && args.size == 1
        (1..ps.maximum).to_h { [:"_#{_1}", args[_1 - 1] || NIL] }
      when Prism::ItParametersNode then { it: args[0] || NIL }
      else
        p = ps.parameters
        out = {}
        (ps.locals || []).each { out[_1.name] = NIL }
        return out unless p
        nope("a block with these parameters (#{ps.slice})", n) if p.keywords.any? || p.keyword_rest || p.block
        want = p.requireds.size + p.optionals.size + p.posts.size
        named_rest = p.rest.is_a?(Prism::RestParameterNode)
        args = spread(args[0], want, named_rest) if !lambda && args.size == 1 && (want > 1 || (named_rest && want.positive?) || p.rest.is_a?(Prism::ImplicitRestNode))
        args = args.dup
        tail = p.posts.any? ? args.pop(p.posts.size) : []
        p.requireds.each { |r| take(out, r, args.shift || NIL) }
        p.optionals.each { |o| out[o.name] = args.shift || settle(expr(o.value)) }
        out[p.rest.name] = list_of(args.map { settle(_1) }) if named_rest && p.rest.name
        p.posts.each { |r| take(out, r, tail.shift || NIL) }
        out
      end
    end
    # One parameter or target: a name, or names in brackets that take a list apart.
    def take(out, target, v)
      case target
      when Prism::RequiredParameterNode, Prism::LocalVariableTargetNode then out[target.name] = v
      when Prism::MultiTargetNode
        n = target.lefts.size + target.rights.size
        vs = spread(v, n, !target.rest.nil?)
        target.lefts.each { |l| take(out, l, vs.shift || NIL) }
        back = target.rights.any? ? vs.pop(target.rights.size) : []
        out[target.rest.expression.name] = list_of(vs.map { settle(_1) }) if target.rest.is_a?(Prism::SplatNode) && target.rest.expression
        target.rights.each { |r| take(out, r, back.shift || NIL) }
      else nope("this parameter (#{target.slice})", target) end
    end
    # The first `n` elements of a list, each on its own; with `all`, every one of a list the source spells out.
    def spread(v, n, all = false)
      return [v] if v.type == :nil
      return v.parts[1].dup if v.parts && v.parts[0] == :list
      return v.lit.map { from_ruby(_1) } if v.lit.is_a?(Array) && v.lit.all? { from_ruby(_1) }
      v = settle(v)
      if opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :arr && !all
        return Array.new(n) { NIL } if v.type[1][1] == :nil
        v = hold(v.code, v.type) unless v.code.match?(/\A[a-z_]\w*\z/)
        t = v.type[1][1]
        a = "#{arrays(t)}[x.to_u64()]"
        return (0...n).map { |i| hold("(match #{v.code} { .Some(x) => (if #{a}.len() > #{i} { #{opt?(t) || any?(t) ? "#{a}[#{i}]" : "Option.Some(#{a}[#{i}])"} } else { #{nothing(t)} }), .None => #{nothing(t)} })", opt(t)) }
      end
      nope("a list that may be nil taken apart with a rest") if all && opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :arr
      # A tuple or nothing: each name gets its part, or nothing.
      if opt?(v.type) && v.type[1].is_a?(Array) && v.type[1][0] == :tup
        v = hold(v.code, v.type) unless v.code.match?(/\A[a-z_]\w*\z/)
        return v.type[1][1].each_with_index.map do |t, i|
          next NIL if t == :nil
          at = "#{tuples(v.type[1][1])}[x.to_u64()].#{i}"
          hold("(match #{v.code} { .Some(x) => #{opt?(t) || any?(t) ? at : "Option.Some(#{at})"}, .None => #{nothing(t)} })", opt(t))
        end
      end
      if v.type.is_a?(Array) && v.type[0] == :tup
        return v.type[1].each_with_index.map { |t, i| t == :nil ? NIL : V.new("#{tuples(v.type[1])}[#{v.code}.to_u64()].#{i}", t) }
      end
      # One of several kinds, a list or a pair among them (`a, b = pair_or_empty`): taken apart as what it is when the
      # program runs. A kind that is no list goes to the first name whole, as Ruby has it.
      if any?(v.type) && kinds_of(v.type).any? { |k| k.is_a?(Array) && %i[arr tup].include?(k[0]) }
        nope("a value of several kinds taken apart with a rest") if all
        v = held(v)
        return (0...n).map { |i| settle(fan(v) { |x| spread(x, n)[i] || NIL }) }
      end
      return [v] unless v.type.is_a?(Array) && v.type[0] == :arr
      # A list nothing was ever put into: no name gets a thing, and there is no rest. (One of nils alone is Rails'.)
      if all && v.type[1] == :nil
        emit "if #{slot(arrays(:nil), v)}.len() > 0 { fail cx.rt.elsewhere(\"a list of nils taken apart with a rest\") }" unless v.code == "0u32"
        return Array.new(n) { NIL }
      end
      nope("a list of unknown length taken apart with a rest") if all
      t = v.type[1]
      v = hold(v.code, v.type) unless v.code.match?(/\A\w+\z/)
      return Array.new(n) { NIL } if t == :nil
      a = slot(arrays(t), v)
      # A thing that is one of several kinds is nil in its own way.
      return (0...n).map { |i| hold("(if #{a}.len() > #{i} { #{a}[#{i}] } else { Any.N })", opt(t)) } if any?(t)
      (0...n).map { |i| opt?(t) ? hold("(if #{a}.len() > #{i} { #{a}[#{i}] } else { .None })", t) : hold("(if #{a}.len() > #{i} { Option.Some(#{a}[#{i}]) } else { .None })", opt(t)) }
    end

    # What only the compiler can hold has no place in the program: its name stands for it while compiling.
    def on_local_variable_write_node(n)
      return super if @fn.kind == :middleware
      v = expr(n.value)
      # A hash or list that is changed later on is one of the program from the start.
      v = real(v) if (v.type == :options || (v.parts && v.parts[0] == :list)) && changed_later?(n.name)
      # Given on one path and read on every one: a hash of the program, too, where its values allow it.
      # Where the name stood for one before, the two are laid over each other key by key (asked.rb).
      stood = @fn.vars[n.name]&.then { |w| w.type == :options && w.lit && @static_at&.key?(w) }
      if v.type == :options && @fn.depth.positive? && !stood && read_outside?(n)
        begin
          v = real(v)
        rescue Unsupported
          # It stays with the compiler: reading it outside sends the request to Rails.
        end
      end
      if static?(v) && !(v.parts && v.parts[0] == :list)
        v = V.new(v.code, v.type, v.type == :options ? once(v.lit) : v.lit, v.parts)
        (@static_at ||= {}.compare_by_identity)[v] = (@scopes || []).dup
        @fn.vars[n.name] = v
        return v
      end
      v = settle(v)
      t = var(n.name, v.type)
      emit "#{t.code} = #{coerce(v, t.type, n).code}"
      V.new(t.code, t.type)
    end
    # What the compiler holds under a name is only there on the path that gave it.
    # `it` in a block that names nothing: what it was given first, from Ruby 3.4 (the app's Ruby is the compiler's);
    # before, it is a call of a method named it.
    def on_it_local_variable_read_node(n) = Gem::Version.new(RUBY_VERSION) >= Gem::Version.new("3.4") && @fn.vars.key?(:it) ? @fn.vars[:it] : nope("`it` here", n)
    def on_local_variable_read_node(n)
      v = @fn.vars[n.name]
      at = v && @static_at && @static_at[v]
      nope("#{n.name}, which is #{show(v.type)} only on one path", n) if at && (@scopes || [])[0, at.size] != at
      super
    end
    def lines(&b)
      (@scopes ||= []) << (@scope_n = (@scope_n || 0) + 1)
      super(&b)
    ensure
      @scopes.pop
    end
    # The lists inside a hash that gets a name are made once, so that every reading of them is the same list.
    def once(h) = h.transform_values { |x| x.type == :options && !maybe(x) ? V.new(nil, :options, once(x.lit)) : x.parts && x.parts[0] == :list && x.parts[1].none? { static?(_1) } ? settle(x) : x }
    CHANGERS = %i[[]= << push append concat unshift prepend insert pop shift delete delete_if delete_at clear merge! update store map! select! filter! reject! compact! uniq! sort! sort_by! keep_if replace
                  transform_values! transform_keys! flatten! reverse! shuffle! fill slice! collect! deep_merge! reverse_merge! with_defaults! except! slice! extract! compare_by_identity default=]
    # Whether the method being compiled changes what this name holds, in place.
    def changed_later?(name)
      root = @fn.def_node || @fn.tree or return true
      ((@changers ||= {}.compare_by_identity)[root] ||= begin
        found = {}
        walk = ->(x) do
          r = case x
              when Prism::CallNode then x.receiver if CHANGERS.include?(x.name)
              when Prism::IndexOrWriteNode, Prism::IndexAndWriteNode, Prism::IndexOperatorWriteNode, Prism::IndexTargetNode then x.receiver
              end
          found[r.name] = true if r.is_a?(Prism::LocalVariableReadNode)
          x.compact_child_nodes.each(&walk) if x.respond_to?(:compact_child_nodes)
        end
        walk[root.respond_to?(:lambda) ? root.lambda : root]
        found
      end)[name]
    end
    PATHS = [Prism::IfNode, Prism::UnlessNode, Prism::CaseNode, Prism::WhileNode, Prism::BlockNode, Prism::AndNode, Prism::OrNode, Prism::RescueNode, Prism::ElseNode, Prism::WhenNode]
    # Whether a name given inside a branch is read outside it.
    def read_outside?(n)
      root = @fn.def_node || @fn.tree or return false
      at = n.location.start_offset
      inner = nil
      reads = []
      walk = ->(x) do
        return if x.nil?
        inner = x if PATHS.any? { x.is_a?(_1) } && x.location.start_offset <= at && x.location.end_offset > at
        reads << x.location.start_offset if x.is_a?(Prism::LocalVariableReadNode) && x.name == n.name || (x.class.name.include?("LocalVariableOrWrite") && x.name == n.name && x.location.start_offset != at)
        x.compact_child_nodes.each(&walk)
      end
      (root.respond_to?(:body) && !root.body.is_a?(Array) ? root.body : root)&.then(&walk)
      inner && reads.any? { _1 < inner.location.start_offset || _1 >= inner.location.end_offset }
    end
    def on_lambda_node(n) = V.new(nil, :proc, Blk.new(n, ctx_now, nil, true, nil))
    def proc_call(me, n, args, _used)
      case n.name
      when :call, :[], :yield, :===
        vals, named = arguments(args)
        vals << V.new(nil, :options, named) if named.any?
        call_block(me.lit, vals)
      when :to_proc, :itself, :freeze then me
      when :lambda? then from_ruby(!!me.lit.lambda)
      # respond_to?(:call): a lambda answers what a Proc answers.
      when :respond_to? then (w = args.size.between?(1, 2) ? expr(args[0]).lit : nil; w.is_a?(Symbol) ? from_ruby(Proc.method_defined?(w)) : nil)
      when :arity then me.lit.node ? from_ruby((me.lit.node.parameters&.parameters&.requireds || []).size) : nil
      end
    end
    def on_next_node(n) = (@fn.nxt or nope("next here", n); leave(@fn.nxt, n.arguments ? settle(expr(n.arguments.arguments[0])) : NIL))
    def on_break_node(n) = (@fn.brk or nope("break here", n); leave(@fn.brk, n.arguments ? settle(expr(n.arguments.arguments[0])) : NIL))

    def on_yield_node(n)
      return super unless @fn.blk
      vals, named = arguments(n.arguments&.arguments || [])
      vals << V.new(nil, :options, named) if named.any?
      call_block(@fn.blk, vals)
    end

    # ---------- calls ----------

    def breaks?(node)
      return true if node.is_a?(Prism::BreakNode)
      return false if node.is_a?(Prism::BlockNode) || node.is_a?(Prism::LambdaNode) || node.is_a?(Prism::DefNode) || node.is_a?(Prism::WhileNode) || node.is_a?(Prism::UntilNode)
      node.compact_child_nodes.any? { breaks?(_1) }
    end
    # `break` in a block ends the call the block was given to, with its value.
    # `includes(*NAMES)`: a constant list of words, numbers or texts is written out where it is given, so that what
    # is called sees the words themselves.
    PLAIN_THINGS = [Symbol, String, Integer, Float, NilClass, TrueClass, FalseClass]
    def plain_thing?(x) = PLAIN_THINGS.include?(x.class) || (x.is_a?(Array) && x.all? { plain_thing?(_1) }) || (x.is_a?(Hash) && x.all? { |k, v| plain_thing?(k) && plain_thing?(v) })
    def unsplatted(n)
      (@unsplatted ||= {}.compare_by_identity)[n] ||= begin
        changed = false
        list = n.arguments.arguments.flat_map do |a|
          next [a] unless a.is_a?(Prism::SplatNode) && (a.expression.is_a?(Prism::ConstantReadNode) || a.expression.is_a?(Prism::ConstantPathNode))
          lit = begin; expr(a.expression).lit; rescue Unsupported; nil; end
          next [a] unless lit.is_a?(Array) && lit.frozen? && lit.all? { plain_thing?(_1) }
          changed = true
          lit.map { |x| Prism.parse(x.inspect).value.statements.body[0] }
        end
        changed ? n.copy(arguments: n.arguments.copy(arguments: list)) : n
      end
    end
    def on_call_node(n, used: true)
      n = unsplatted(n) if @fn.kind != :middleware && n.arguments&.arguments&.any?(Prism::SplatNode)
      return super unless n.block.is_a?(Prism::BlockNode) && n.block.body && breaks?(n.block.body)
      to = landing
      was, @fn.brk_next = @fn.brk_next, to
      code, v = lines { r = super; @fn.brk_next = was; used ? settle(r) : r }
      land(to, code, used ? v : NIL)
    ensure
      @fn.brk_next = was if to
    end

    def free_call(n, args, used)
      if n.receiver.nil?
        case n.name
        when :block_given? then return from_ruby(@fn.blk.is_a?(Blk)) if @fn.blk
        when :lambda, :proc then return V.new(nil, :proc, Blk.new(n.block, ctx_now, nil, n.name == :lambda, nil)) if n.block.is_a?(Prism::BlockNode) && args.empty?
        when :loop then return forever(n) if n.block.is_a?(Prism::BlockNode) && args.empty?
        end
      end
      super
    end
    def forever(n)
      to = landing
      blk = Blk.new(n.block, ctx_now, nil, false, to)
      code, = lines { @fn.depth += 1; call_block(blk, []); @fn.depth -= 1 }
      nope("a loop that never ends", n) if to.vals.empty?
      land(to, ["while true {", *code, "}"], V.new("0", :never))
    end
    def on_while_node(n) = while_loop(n, false)
    def on_until_node(n) = while_loop(n, true)
    def while_loop(n, flip)
      after = n.begin_modifier?
      to, each = landing, landing
      was = [@fn.nxt, @fn.brk]
      @fn.nxt, @fn.brk = each, to
      @fn.depth += 1
      test, c = lines { truth(settle(expr(n.predicate))) }
      inner, = lines { stmt_list(n.statements) }
      @fn.depth -= 1
      @fn.nxt, @fn.brk = was
      held, @fn.lines = @fn.lines, []
      land(each, inner, NIL)
      inner, @fn.lines = @fn.lines, held
      # `begin ... end while x` runs its body before it asks.
      stop = [*test, "if #{flip ? c : "!(#{c})"} { break }"]
      land(to, ["while true {", *(after ? inner + stop : stop + inner), "}"], NIL)
    end
    def stmt_list(node) = (node.is_a?(Prism::StatementsNode) ? node.body : [node].compact).each { stmt(_1) }

    def uses_block?(d)
      (@uses_block ||= {}).fetch(d.node) do
        ps = d.node.respond_to?(:parameters) ? d.node.parameters : nil
        ps = ps.parameters if ps.is_a?(Prism::BlockParametersNode)
        yields = ->(x) { x.is_a?(Prism::YieldNode) || (x.is_a?(Prism::CallNode) && x.receiver.nil? && x.name == :block_given?) || (x.is_a?(Prism::BlockArgumentNode) && x.expression.nil?) ||
          (!x.is_a?(Prism::DefNode) && x.compact_child_nodes.any?(&yields)) }
        @uses_block[d.node] = !!(ps&.block || (d.node.body && yields.(d.node.body)))
      end
    end
    def params_of(d)
      ps = d.node.parameters
      ps.is_a?(Prism::BlockParametersNode) ? ps.parameters : ps
    end

    # A method the app wrote. One that takes a block, or more or fewer arguments than it names, or is given something
    # only the compiler can hold, is written out in place; any other is a function of its own.
    def call_def(d, me, args, node, kind:, mod:, cls: @fn.raw_cls, named: {}, blk: :from_call)
      ps = params_of(d)
      blk = node.is_a?(Prism::CallNode) && !node.equal?(d.node) ? blk_of(node.block) : nil if blk == :from_call
      if args.any? && @kwsplat&.[](args.last) && (own = d.node.parameters) && own.keywords.any? && own.keyword_rest.nil? && hash?(args.last.type)
        # A hash nothing has been put into (as far as is known in this pass) gives no names.
        if void?(args.last.type[1]) || void?(args.last.type[2]) then args = args[0...-1]
        elsif args.last.type[1] == :sym
          named = named_by_hash(held(args.last), own.keywords, named, d.node.respond_to?(:name) ? d.node.name : "the lambda", node)
          args = args[0...-1]
        end
      end
      vals = args.map { |a| static?(a) ? a : settle(a) }
      # After something that always raises, nothing is called.
      return V.new("0", :never) if vals.any? { _1.type == :never } || named.values.any? { _1.type == :never }
      # What is given on one path only is what the method says it is without, on the other.
      if ps && named.any? { |_, v| v.is_a?(V) && maybe(v) }
        named = named.to_h { |k, v| (p = ps.keywords.find { _1.name == k }) ? [k, given_or_default(v, p, d.node.respond_to?(:name) ? d.node.name.to_s : "a lambda", node)] : [k, v] }
      end
      in_place = (@in_place ||= {}.compare_by_identity)[d.node] || uses_block?(d) || (ps && (ps.rest || ps.keyword_rest || ps.posts.any? || ps.requireds.any?(Prism::MultiTargetNode))) || vals.any? { static?(_1) } || named.values.any? { static?(_1) } ||
        (named.any? && (ps.nil? || ps.keywords.empty?))
      unless in_place
        was, @def_next = @def_next, d.node
        begin
          return super(d, me, vals, node, kind:, mod:, cls:, named:)
        rescue StaticReturn
          # Known from here on, in every pass.
          @in_place[d.node] = true
          @changed = true
        ensure
          @def_next = was
        end
      end
      inline(d, me, bind_args(ps, vals, named, node, d), blk, node, kind:, mod:, cls:)
    end

    def bind_args(ps, vals, named, node, d)
      name = d.node.respond_to?(:name) ? d.node.name : "the lambda"
      req, opts, posts, keys = ps&.requireds || [], ps&.optionals || [], ps&.posts || [], ps&.keywords || []
      rest, krest = ps&.rest, ps&.keyword_rest
      vals, named = vals.dup, named.dup
      # `**hash` of the program can only be the last thing a method takes as it is: its names are not known here.
      late = vals.pop if @kwsplat&.[](vals.last) && krest.is_a?(Prism::KeywordRestParameterNode) && krest.name && keys.empty? && named.empty?
      nope("** of a hash into #{name}, which names what it takes", node) if @kwsplat&.[](vals.last) && (keys.any? || krest || named.any? || opts.any?)
      # Without names for them, what was given by name is one hash, the last argument.
      if keys.empty? && !krest.is_a?(Prism::KeywordRestParameterNode) && named.any?
        # A name written as a text ("era" => 1) is a text in it.
        words = node.respond_to?(:arguments) && node.arguments.respond_to?(:arguments) ? node.arguments.arguments.last : nil
        texts = words.is_a?(Prism::KeywordHashNode) ? words.elements.filter_map { |e| e.key.unescaped.to_sym if e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::StringNode) } : []
        vals << V.new(nil, :options, named.to_h { |k, v| [texts.include?(k) ? k.to_s : k, v] })
        named = {}
      end
      least = req.size + posts.size
      more = vals.pop if vals.last && vals.last.type.is_a?(Array) && vals.last.type[0] == :splat_of
      nope("a splat of a list of unknown length into #{name}", node) if more && (!rest.is_a?(Prism::RestParameterNode) || rest.name.nil? || posts.any? || vals.size < req.size + opts.size)
      nope("wrong number of arguments for #{name} (given #{vals.size}, expected #{least}#{"+" if rest || opts.any?})", node) if vals.size < least || (!rest && vals.size > least + opts.size)
      given = {}
      tail = posts.any? ? vals.pop(posts.size) : []
      req.each { |r| take(given, r, vals.shift) }
      opts.each { |o| given[o.name] = vals.shift if vals.any? }
      if more
        l = V.new(more.code, more.type[1])
        if vals.any?
          t = join(l.type[1], vals.map(&:type).reduce { |a, b| join(a, b) })
          all = new_list(t)
          vals.each { |v| emit "#{slot(arrays(t), all)}.push(#{coerce(settle(v), t).code})" }
          walk(l) { |x| emit "#{slot(arrays(t), all)}.push(#{coerce(x, t).code})" }
          l = all
        end
        given[rest.name] = l
      elsif rest.is_a?(Prism::RestParameterNode) && rest.name then given[rest.name] = list_of(vals.map { settle(_1) }) end
      @fn_rest = vals if rest.is_a?(Prism::RestParameterNode) && rest.name.nil?
      posts.each { |r| take(given, r, tail.shift) }
      keys.each do |k|
        if named.key?(k.name) then given[k.name] = given_or_default(named.delete(k.name), k, name, node)
        elsif k.is_a?(Prism::RequiredKeywordParameterNode) then nope("missing keyword: :#{k.name}", node) end
      end
      if late then given[krest.name] = late
      elsif krest.is_a?(Prism::KeywordRestParameterNode) then given[krest.name || :"**"] = V.new(nil, :options, named)
      elsif named.any? then nope("unknown keyword: :#{named.keys.first}", node) end
      given
    end

    # `**hash` into a method that names what it takes: each name is looked up in it. One it has and the method does not
    # know, or one that is wanted and is not in it, is an error of Ruby's own.
    # Names given besides (`start!(content: on, user:, **rest)`) are those names; one that the hash holds as well is
    # given twice, and which of the two Ruby takes hangs on their order: Rails answers that.
    def named_by_hash(h, keys, named, whose, node)
      walk(h) { |k, _| emit "if !(#{keys.map { "cx.rt.reads(#{settle(k).code}, #{q(_1.name.to_s)})" }.join(" || ")}) { fail cx.rt.elsewhere(#{q("a name in ** that #{whose} does not take")}) }" }
      t = h.type[2]
      # (a name given besides that the method does not know stays among the names, and is refused as always)
      named.reject { |k, _| keys.any? { _1.name == k } }.merge(keys.to_h do |k|
        at = hold(hash_at(h, from_ruby(k.name)), :int).code
        if named.key?(k.name)
          emit "if #{at} >= 0 { fail cx.rt.elsewhere(#{q("#{k.name}: given to #{whose} by name and in ** as well")}) }"
          next [k.name, named[k.name]]
        end
        if k.is_a?(Prism::RequiredKeywordParameterNode)
          emit "if #{at} < 0 { fail cx.rt.elsewhere(#{q("#{k.name}: is not given to #{whose}")}) }"
          next [k.name, hold("#{hvals(h)}[#{at}.to_u64()]", t)]
        end
        v = hold("(if #{at} >= 0 { #{hvals(h)}[#{at}.to_u64()] } else { #{zero(t)} })", t)
        (@maybe ||= {}.compare_by_identity)[v] = "#{at} >= 0"
        [k.name, v]
      end)
    end

    PLAIN_DEFAULTS = [Prism::NilNode, Prism::TrueNode, Prism::FalseNode, Prism::IntegerNode, Prism::FloatNode, Prism::SymbolNode, Prism::StringNode].freeze
    # A value given by a name that is there on one path only (`**(big ? { size: 3 } : {})`): where it is not given, the
    # name has what it is without one, and not nil.
    def given_or_default(v, param, whose, node)
      on = v.is_a?(V) && maybe(v) or return v
      if param.is_a?(Prism::RequiredKeywordParameterNode)
        emit "if !(#{on}) { fail cx.rt.elsewhere(#{q("#{param.name}: is not given to #{whose}")}) }"
        return static?(v) ? V.new(v.code, v.type, v.lit, v.parts) : opt?(v.type) ? need(V.new(v.code, v.type), param.name) : V.new(v.code, v.type)
      end
      return V.new(v.code, v.type) if param.value.is_a?(Prism::NilNode) && opt?(v.type) && !static?(v)
      nope("#{param.name}: of #{whose}, given on one path only and with a default that is worked out", node) unless PLAIN_DEFAULTS.any? { param.value.is_a?(_1) }
      v = V.new(v.code, v.type, v.lit, v.parts)
      code, x = lines { settle(real(v)) }
      other, d = lines { settle(expr(param.value)) }
      t = join(x.type, d.type)
      out = tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}"
      [[on, code, x], ["!(#{on})", other, d]].each do |c, side, y|
        emit "if #{c} {"
        @fn.lines.concat(side)
        emit "#{out} = #{coerce(y, t, node).code}"
        emit "}"
      end
      V.new(out, t)
    end
    # The number a method written out in place has among this function's names: always the same for the first use of
    # that method here, the second and so on. What is learned of a local in one pass is then never taken in the next
    # for that of another method, which would leave it wider than it is.
    def frame_of(d)
      seen = ((@frames_seen ||= {}.compare_by_identity)[@fn] ||= Hash.new(0))
      at = [@fn.prefix, d.file, d.node.location.start_offset]
      (@frame_ids ||= {})[[@fn.key, *at, seen[at] += 1]] ||= @frame_ids.size + 1
    end
    def inline(d, me, given, blk, node, kind:, mod:, cls:)
      (@inlining ||= []).count { _1.equal?(d.node) } > 3 and nope("a method that calls itself and is written out in place (#{d.node.respond_to?(:name) ? d.node.name : "lambda"})", node)
      @inlining << d.node
      ps = params_of(d)
      to = landing
      @fn.frames += 1
      me = hold(me.code, me.type) if me && !static?(me) && !me.code.to_s.match?(/\A\w+\z/)
      ctx = { vars: {}, me:, cls:, mod:, kind:, file: d.file, prefix: "#{@fn.prefix}f#{frame_of(d)}_", ret: to, blk: blk || :none, def_node: d.node }
      depth = @fn.depth
      lent = kind == :middleware || @fn.kind == :middleware ? {} : lent_hashes(d.node, given, node)
      code, last = lines do
        with_ctx(ctx) do
          @fn.depth = 0
          # The block by its name: `&block`, `block.call`.
          @fn.vars[ps.block.name] = blk.is_a?(Blk) ? V.new(nil, :proc, blk) : NIL if ps&.block.is_a?(Prism::BlockParameterNode) && ps.block.name
          given.each do |k, v|
            if static?(v) && !(v.parts && v.parts[0] == :list)
              # Under its own name here, so that `options[:class] = ...` in this method changes this one only.
              v = V.new(v.code, v.type, v.lit, v.parts)
              (@static_at ||= {}.compare_by_identity)[v] = (@scopes || []).dup
            end
            next @fn.vars[k] = v if static?(v) || v.type == :nil || v.parts
            x = var(k, v.type)
            filled(d.node, k, v, x.type, node) if kind != :middleware
            emit "#{x.code} = #{coerce(v, x.type).code}"
            # A word or number the source spells out stays known in a method written out in place, as it is in one
            # compiled for that value (literals_for); not for a parameter the method gives another value.
            if kind != :middleware && @fn.kind != :middleware && x.type == v.type && (v.lit.is_a?(Symbol) || v.lit.is_a?(Integer) || (v.lit.is_a?(String) && v.type == :str) || v.lit == true || v.lit == false) && !given_deep(d.node).include?(k)
              @fn.vars[k] = V.new(x.code, x.type, v.lit)
            end
          end
          ((ps&.optionals || []) + (ps&.keywords || []).grep(Prism::OptionalKeywordParameterNode)).each do |o|
            next if given.key?(o.name)
            v = expr(o.value)
            next @fn.vars[o.name] = v if static?(v) || v.type == :nil
            v = settle(v)
            x = var(o.name, v.type)
            emit "#{x.code} = #{coerce(v, x.type).code}"
            # A default the source spells out is known in the method, as one that was given is.
            if kind != :middleware && x.type == v.type && [Symbol, Integer, String, TrueClass, FalseClass].any? { v.lit.is_a?(_1) } && !v.parts && !given_deep(d.node).include?(o.name)
              @fn.vars[o.name] = V.new(x.code, x.type, v.lit)
            end
          end
          b = d.node.body
          # A `return` that ends the method is its value.
          if b.is_a?(Prism::StatementsNode) && b.body.last.is_a?(Prism::ReturnNode)
            b.body[0..-2].each { stmt(_1) }
            r = b.body.last.arguments
            r ? settle(expr(r.arguments[0])) : NIL
          else settle(body(b)) end.tap { lent.each { |k, l| l.now = @fn.vars[k] } }
        end
      end
      returned_hashes(lent, to, node)
      @fn.depth = depth
      @inlining.pop
      land(to, code, last)
    rescue Exception # rubocop:disable Lint/RescueException
      # Whoever goes on after this finds the compiler as it was.
      @fn.depth = depth if depth
      @inlining.pop if @inlining&.last.equal?(d.node)
      raise
    end

    # A method of this class or module by its name, with values already made.
    def send_named(me, name, vals, node)
      d = if me then @app.find_def(me.type[1], name)
          elsif @fn.kind == :module then @app.find_def(@fn.mod, name, singleton: true)
          elsif @fn.kind == :controller then note(:own, name, :controller); @app.find_def(@fn.raw_cls, name)
          else @app.find_def(@fn.mod, name) end
      d or nope("`#{name}`", node)
      call_def(d, me || (@fn.kind == :model || @fn.kind == :object ? @fn.me : nil), vals, d.node, kind: @fn.kind, mod: d.owner, blk: nil)
    end

    # `x.then { |d| [d.year, d.month] }`: the list as the block spells it out, whose length is known.
    def written_list(e)
      b = e.is_a?(Prism::CallNode) && %i[then yield_self].include?(e.name) && e.receiver && e.arguments.nil? && !e.safe_navigation? && e.block.is_a?(Prism::BlockNode) && e.block.body
      return unless b.is_a?(Prism::StatementsNode) && b.body.size == 1 && b.body[0].is_a?(Prism::ArrayNode) && b.body[0].elements.none?(Prism::SplatNode)
      me = held(settle(expr(e.receiver)))
      return me if me.type == :never
      vs = b.body[0].elements.map { |x| held(settle(call_block(blk_of(e.block.copy(body: b.copy(body: [x]))), [me]))) }
      vs.find { _1.type == :never } || V.new(nil, [:arr, :mixed], nil, [:list, vs])
    end

    # Positional arguments and the named ones, as values. `*list` and `**hash` of what the source spells out are taken apart.
    def arguments(args)
      vals, named = [], {}
      later = nil
      args.each do |a|
        case a
        when Prism::SplatNode
          if a.expression.nil? then vals.concat(@fn_rest || nope("* here", a))
          else
            v = expr(a.expression)
            next if v.type == :nil || v.type == [:arr, :nil]
            # Never come to: nor is what it is given to.
            next vals << v if v.type == :never
            # A list of unknown length can only go to a method that takes the rest as a list (bind_args).
            if v.parts.nil? && !v.lit.is_a?(Array) && arr?(v.type) && a.equal?(args.reject { _1.is_a?(Prism::KeywordHashNode) || _1.is_a?(Prism::BlockArgumentNode) }.last)
              vals << V.new(settle(v).code, [:splat_of, v.type])
              next
            end
            nope("a splat of #{show(v.type)}", a) unless (v.parts && v.parts[0] == :list) || v.lit.is_a?(Array)
            vals.concat(spread(v, 0, true))
          end
        when Prism::KeywordHashNode
          # `facet => list`: names that are only known then make it a hash of the program, all of it.
          if a.elements.all?(Prism::AssocNode) && a.elements.any? { !_1.key.is_a?(Prism::SymbolNode) && !_1.key.is_a?(Prism::StringNode) }
            next (later ||= []) << real(expr(a))
          end
          a.elements.each do |e|
            if e.is_a?(Prism::AssocSplatNode)
              v = e.value ? expr(e.value) : nope("** here", e)
              next if v.type == :nil
              # A hash of the program: it goes along whole, as the last thing given (a link takes it for its query).
              v = need(v, :to_hash) if opt?(v.type) && hash?(v.type[1])
              next (later ||= []) << v if hash?(v.type)
              nope("** of #{show(v.type)}", e) unless v.type == :options
              named.merge!(v.lit.transform_keys { _1.is_a?(String) ? _1.to_sym : _1 })
            elsif e.key.is_a?(Prism::SymbolNode) || e.key.is_a?(Prism::StringNode) then named[e.key.unescaped.to_sym] = expr(e.value)
            # By a constant that is a word or a text.
            elsif [Prism::ConstantReadNode, Prism::ConstantPathNode].any? { e.key.is_a?(_1) } && [String, Symbol].any? { |t| (@key_lit = expr(e.key).lit).is_a?(t) } then named[@key_lit.to_sym] = expr(e.value)
            else nope("a named argument whose name is worked out", e) end
          end
        when Prism::BlockArgumentNode then nil
        else vals << expr(a) end
      end
      if later
        whole = later[0]
        if later.size > 1
          whole = hash_new(later.map { _1.type[1] }.reduce { |a, b| join(a, b) }, later.map { _1.type[2] }.reduce { |a, b| join(a, b) })
          later.each { hash_merge(whole, _1) }
        end
        (@kwsplat ||= {}.compare_by_identity)[whole] = true
        vals << whole
      end
      [vals, named]
    end
  end

  class Fn
    # The landing of a `break` in the block of the call being compiled.
    attr_accessor :brk_next
  end
  class Compiler
    prepend Blocks
  end
end
