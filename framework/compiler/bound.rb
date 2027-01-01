# list.map { |v| v = v.split(",") if many?(v); ... }: a block's own name, or a local given to a partial, that is given
# another value on one path only. Such a name is a variable of the program from where it is bound, with room for both.
# Which names those are shows when the assignment is met, further down: the next pass binds them so.
module Bor
  module Bound
    def moved_key(name) = [:moves, @fn.key, :"#{@fn.prefix}#{@fn.renamed&.[](name) || name}"]
    # A name bound here to a value: as it is, or in a variable when it is given others later.
    def bind_name(name)
      v = @fn.vars[name]
      return unless v.is_a?(V) && v.type && !%i[nil never].include?(v.type) && !static?(v) && !v.code.to_s.start_with?("v_")
      @fn.bindings = @fn.bindings.to_i + 1
      @fn.renamed = (@fn.renamed || {}).merge(name => "#{name}_b#{@fn.bindings}")
      return (@bound_at ||= {})[moved_key(name)] = @fn.depth unless @types[moved_key(name)]
      v = @fn.vars[name] = settle(v)
      t = var(name, v.type)
      emit "#{t.code} = #{coerce(v, t.type).code}"
    end
    def var(name, type)
      old = @fn.vars[name]
      learn(moved_key(name), :bool) if old && !static?(old) && !old.code.to_s.start_with?("v_") && (at = @bound_at&.[](moved_key(name))) && @fn.depth > at
      super
    end
    # `anew: false`: the same name, of which more is known here (`if paths.is_a?(Symbol)`): what it is given in there it
    # is given for good.
    def scope(names, anew: true)
      was = @fn.renamed
      super do
        names.each_key { bind_name(_1) } if anew && @fn.kind != :middleware
        yield
      end
    ensure
      @fn.renamed = was
    end
    # to_h { |k, v| [k, v] }: a name and its value, each of its own kind, also where one of them may be several.
    def paired(blk)
      b = blk.is_a?(Blk) && blk.node.respond_to?(:body) && blk.node.body
      last = b.is_a?(Prism::StatementsNode) ? b.body.last : nil
      return blk unless last.is_a?(Prism::ArrayNode) && last.elements.size == 2 && last.elements.none?(Prism::SplatNode)
      node = (@paired ||= {}.compare_by_identity)[blk.node] ||= begin
        two = Thunk.new(-> { vs = last.elements.map { settle(real(expr(_1))) }; vs.any? { |v| any?(v.type) } && vs.none? { |v| %i[nil never].include?(v.type) } ? tuple(vs) : list_of(vs) }, last.location)
        blk.node.copy(body: b.copy(body: [*b.body[0...-1], two]))
      end
      Blk.new(node, blk.ctx, blk.native, blk.lambda, blk.brk)
    end
    def list_call(me, n, args, used)
      return super unless n.name == :to_h && n.block.is_a?(Prism::BlockNode) && args.empty?
      super(me, Hashes::Rewritten.new(n, args, paired(blk_of(n.block)), :to_h), args, used)
    end
  end
  class Compiler; prepend Bound; end
end
