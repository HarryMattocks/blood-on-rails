module Bor
  # A lambda that is put away and called later: `share(picture: -> { picture_of(event) })` keeps it in a hash that an
  # instance variable holds, and the layout calls it. What the program keeps of it is where it was written, which is
  # its kind, and the values it took with it from there. Where it is called its code is written out for each place it
  # may come from.
  module Carried
    NIL = V.new(".None", :nil).freeze
    Late = Struct.new(:blk, :names, :types, :me)

    def late?(t) = t.is_a?(Array) && t[0] == :late
    def unitable?(t) = late?(t) || super
    def show(t) = late?(t) ? "a lambda" : super
    def ruby_kind(t) = late?(t) ? [Proc] : super

    # The names a lambda reads and does not make itself.
    def taken_along(node)
      used = []
      w = ->(x) { used << x.name if x.is_a?(Prism::LocalVariableReadNode) || x.is_a?(Prism::LocalVariableWriteNode) || x.is_a?(Prism::LocalVariableTargetNode) || x.class.name.match?(/LocalVariable\w+WriteNode/); x.compact_child_nodes.each(&w) }
      w[node.body] if node.body
      used.uniq - node.locals
    end
    # A lambda sees a name change after it was written; what is kept here does not. So each name must be given its
    # value once, before the lambda.
    def steady_names(node, names, from, file)
      root = from || @app.views.values.find { !_1.is_a?(String) && !_1.is_a?(Array) && _1.file == file }&.ast
      nope("a lambda that is kept, from here", node) unless root || names.empty?
      return if names.empty?
      writes = Hash.new { |h, k| h[k] = [] }
      loops = false
      w = lambda do |x|
        writes[x.name] << x.location.start_offset if x.is_a?(Prism::LocalVariableTargetNode) || x.class.name.match?(/LocalVariable\w*WriteNode/)
        loops ||= x.is_a?(Prism::WhileNode) || x.is_a?(Prism::UntilNode)
        x.compact_child_nodes.each(&w)
      end
      w[root]
      bad = names.find { |k| writes[k].size > 1 || writes[k].any? { _1 >= node.location.start_offset } }
      nope("a lambda that is kept and reads #{bad}, which is given its value more than once", node) if bad
      nope("a lambda that is kept, written in a method with a loop", node) if loops
    end
    # What of a lambda the program keeps, and its kind. Nothing is written yet.
    def late_of(v)
      blk = v.lit
      nope("a block of another kind, kept as a value") unless blk.is_a?(Blk) && blk.node && !blk.brk
      node, ctx = blk.node, blk.ctx
      names = taken_along(node).select { ctx[:vars].key?(_1) }
      steady_names(node, names, ctx[:def_node], ctx[:file])
      vs = names.map { |k| ctx[:vars][k] }
      me = ctx[:me]
      vs << me if me && !static?(me)
      vs = vs.map { |x| static?(x) && x.type != :options ? nope("a lambda that is kept and takes #{show(x.type)} with it", node) : x }
      types = vs.map { real_type(_1) }
      return [nil, nil] if types.any? { _1 == :never }
      key = [node.object_id, names, types, me && static?(me) ? me.type : nil, ctx[:mod]]
      all = (@lates ||= {})
      id = (all[key] ||= [all.size + 1, Late.new(blk, names, types, me && !static?(me))])[0]
      (@late_by ||= {})[id] = all[key][1]
      [[:late, id], vs]
    end
    def real_type(v) = v.type == :proc ? late_of(v)[0] || :never : super
    # Two places at least, as a tuple has.
    def late_pool(types) = tuples(types + [:bool] * [2 - types.size, 0].max)
    def carry(v)
      t, vs = late_of(v)
      return V.new("0", :never) unless t
      return V.new("0", t) if vs.empty?
      types = @late_by[t[1]].types
      pool = late_pool(types)
      codes = vs.zip(types).map { |x, want| coerce(real(x), want).code } + ["false"] * [2 - types.size, 0].max
      emit "#{pool}.push((#{codes.join(", ")}))"
      hold("(#{pool}.len() - 1).to_u32()", t)
    end
    def to_hash(v, t = nil)
      return super unless v.type == :options && v.lit&.values&.any? { _1.type == :proc }
      lit = v.lit.transform_values do |x|
        next x unless x.type == :proc
        y = carry(x)
        if (on = maybe(x)) then (@maybe ||= {}.compare_by_identity)[y] = on end
        y
      end
      super(V.new(nil, :options, lit), t)
    end
    def plain_real_type(v)
      return super unless v.type == :options && v.lit&.values&.any? { _1.type == :proc }
      super(V.new(nil, :options, v.lit.transform_values { |x| x.type == :proc ? V.new("0", real_type(x)) : x }))
    end

    def late_call(me, n, args, used)
      l = @late_by[me.type[1]]
      case n.name
      when :lambda? then return from_ruby(!!l.blk.lambda)
      when :respond_to? then (w = args.size.between?(1, 2) ? expr(args[0]).lit : nil; return w.is_a?(Symbol) ? from_ruby(Proc.method_defined?(w)) : nil)
      when :to_proc, :itself, :freeze then return me
      when :call, :[], :yield, :=== then nil
      else return nil end
      proc_call(V.new(nil, :proc, late_block(me)), n, args, used)
    end
    # The lambda as a block of this function: its code, and what it took with it.
    def late_block(me)
      l = @late_by[me.type[1]]
      node, ctx = l.blk.node, l.blk.ctx
      vars = {}
      self_ = ctx[:me]
      if l.types.any?
        at = tmp
        emit "let #{at} = #{late_pool(l.types)}[#{me.code}.to_u64()]"
        vs = l.types.each_with_index.map { |t, i| hold("#{at}.#{i}", t) }
        self_ = vs.pop if l.me
        l.names.zip(vs) { |k, v| vars[k] = v }
      end
      @fn.frames += 1
      # It is called for the same request it was made in, so for the same controller.
      # (called from inside an object's method, "here" is that object's class, not a controller: the lambda keeps the
      # controller it was written in, whose methods it calls)
      here = @fn.raw_cls
      here = ctx[:cls] if ctx[:kind] == :controller && ctx[:cls] && !(Object.const_get(here.to_s) <= ActionController::Metal rescue false)
      Blk.new(node, ctx.merge(vars:, me: self_, cls: here, prefix: "#{@fn.prefix}l#{@fn.frames}_", ret: nil, blk: nil), nil, l.blk.lambda, nil)
    end

    # ---------- a lambda that calls itself ----------

    # `walk = ->(id) { [id, *children[id].flat_map(&walk)] }`: a function of its own, given what the lambda reads from
    # around it beside what it is called with.
    def call_block(blk, args)
      own = blk.is_a?(Blk) && blk.lambda && blk.node.is_a?(Prism::LambdaNode) && @fn.kind != :middleware && own_name(blk) or return super
      node, ctx = blk.node, blk.ctx
      ps = node.parameters.is_a?(Prism::BlockParametersNode) ? node.parameters.parameters : nil
      plain = ps && ps.requireds.all?(Prism::RequiredParameterNode) && ps.optionals.empty? && ps.rest.nil? && ps.posts.empty? && ps.keywords.empty? && ps.keyword_rest.nil? && ps.block.nil? && node.parameters.locals.empty?
      nope("a lambda that calls itself, with these parameters", node) unless plain && ps.requireds.size == args.size
      names = taken_along(node).select { ctx[:vars].key?(_1) } - [own]
      steady_names(node, names, ctx[:def_node], ctx[:file])
      nope("a lambda that calls itself and gives its parameters other values", node) if (given_deep(node) & ps.requireds.map(&:name)).any?
      me = ctx[:me]
      nope("a lambda that calls itself, inside #{show(me.type)}", node) if me && static?(me)
      given = ps.requireds.map(&:name).zip(args).to_h.merge(names.to_h { [_1, ctx[:vars][_1]] })
      given = given.transform_values { |v| static?(v) && !(v.parts && v.parts[0] == :list) ? nope("a lambda that calls itself and takes #{show(v.type)} with it", node) : real(v) }
      return V.new("0", :never) if given.values.any? { _1.type == :never }
      types = given.transform_values(&:type)
      types = { self: me.type }.merge(types) if me
      cls, where = @fn.raw_cls, @fn
      key = shared_key([:lambda, node.object_id, ctx[:kind], where.format, types], cls, where.raw_action)
      name = "l_#{own}_#{fn_id(key)}"
      function(key, name, args: types, file: ctx[:file], cls:, mod: ctx[:mod], kind: ctx[:kind], action: where.raw_action, format: where.format, me: me && V.new("me", me.type)) do
        @fn.vars[own] = V.new(nil, :proc, Blk.new(node, ctx_now.merge(def_node: ctx[:def_node]), nil, true, nil))
        body(node.body)
      end
      filled_by(key, node, given, node)
      t = @types[[:ret, key]]
      # What it gives is not known while it is compiled for the first time: the next pass knows.
      return V.new("0", :never) if t.nil? && @fns.key?(key) && @fns[key].nil?
      code = "#{name}(#{["mut cx", *(me ? [me.code] : []), *given.values.map(&:code)].join(", ")})?"
      if t.nil? || %i[nil never].include?(t) then emit "let _ = #{code}"; return NIL end
      hold(code, t)
    end
    # The name a lambda has where it was written, when it reads that name itself.
    def own_name(blk)
      reads = taken_along(blk.node)
      blk.ctx[:vars].find { |k, v| v&.type == :proc && v.lit.is_a?(Blk) && v.lit.node.equal?(blk.node) && reads.include?(k) }&.first
    end
  end
  class Compiler
    prepend Carried
  end
end
