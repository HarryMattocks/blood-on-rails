# frozen_string_literal: true
module Bor
  # Lists taken apart and put together in ways of their own: list.push(*maybe), list.slice_before { ... },
  # list.lazy.filter_map { ... }.first, and whether an association of a record of one of several models is loaded.
  module Runs
    LAZY = %i[map collect filter_map select filter reject].freeze

    def on_call_node(n, used: true)
      lazy_first(n) || loaded_of_several(n) || super
    end

    # record.public_send(READERS[key]): each name the constant hash holds is compiled, and the one it says is asked.
    def typed_call(me, n, args, used)
      # bits | flag, where bits may be nil: an error of Ruby's own when it is.
      return typed_call(need(me, n.name), n, args, used) if me.type == [:opt, :int] && %i[| & ^ << >> ~ []].include?(n.name)
      return super unless %i[public_send send __send__].include?(n.name) && args.any?
      # public_send(reply ? :append : :prepend, ...): one of two, by a test.
      if (two = one_of_two(args[0]))
        me = held(me) if me.code && !static?(me)
        ways = two[1].map { |w| -> { typed_call(me, Hashes::Rewritten.new(n, args[1..], n.block, w), args[1..], used) || nope("`#{w}` on #{show(me.type)}", n) } }
        return branch(-> { truth(settle(expr(two[0]))) }, *ways, used)
      end
      return super unless (words = words_of(args[0]))
      v = held(settle(expr(args[0])))
      return super unless %i[sym str].include?(bare(v.type)) && v.lit.nil?
      me = held(settle(me))
      pick = lambda do |at|
        next nope("#{n.name} with a name that is not in #{args[0].slice}", n) if at == words.size
        name = words[at].to_sym
        mine = -> { typed_call(me, Hashes::Rewritten.new(n, args[1..], n.block, name), args[1..], used) || nope("`#{name}` on #{show(me.type)}", n) }
        said = opt?(v.type) ? "(match #{v.code} { .Some(x) => cx.rt.same(x, #{text(name.to_s)}), .None => false })" : "cx.rt.same(#{v.code}, #{text(name.to_s)})"
        branch(-> { said }, mine, -> { pick.(at + 1) }, used)
      end
      pick.(0)
    end
    def one_of_two(a)
      a = a.body.body[0] if a.is_a?(Prism::ParenthesesNode) && a.body.is_a?(Prism::StatementsNode) && a.body.body.size == 1
      return unless a.is_a?(Prism::IfNode) && a.statements&.body&.size == 1 && a.subsequent.is_a?(Prism::ElseNode) && a.subsequent.statements&.body&.size == 1
      ws = [a.statements.body[0], a.subsequent.statements.body[0]]
      [a.predicate, ws.map { _1.unescaped.to_sym }] if ws.all? { _1.instance_of?(Prism::SymbolNode) }
    end
    def words_of(a)
      return unless a.is_a?(Prism::CallNode) && %i[[] fetch].include?(a.name) && a.block.nil? && a.arguments&.arguments&.size == 1 && (a.receiver.is_a?(Prism::ConstantReadNode) || a.receiver.is_a?(Prism::ConstantPathNode))
      h = expr(a.receiver)
      ws = h.type == :options && h.lit.is_a?(Hash) ? h.lit.values.map(&:lit).uniq : []
      ws if ws.size.between?(1, 12) && ws.all? { _1.is_a?(Symbol) || _1.is_a?(String) }
    end

    # What is put into a text that is being built as it lies. Anything else has its words made before that text is
    # begun: made in the middle, they would be written into it as well, and stand there twice.
    AS_IT_LIES = %i[str safe sym int nil bool float never].freeze
    def lies_plain?(t) = any?(t) ? kinds_of(t).all? { lies_plain?(_1) } : AS_IT_LIES.include?(bare(t))
    def ready(p)
      r = super
      return r if !r.is_a?(V) || r.parts || r.code.nil? || lies_plain?(r.type)
      return fan(held(r)) { |x| x.type == :nil ? from_ruby("") : settle(V.new(nil, :str, nil, [ready(x)])) } if any?(r.type)
      said = ->(x) { w = to_text(x); w.type == x.type && !w.parts ? nil : settle(w) }
      return said.(r) || r unless opt?(r.type)
      r = held(r)
      x, out = tmp, tmp
      code, w = lines { @fn.depth += 1; z = said.(V.new(x, r.type[1])); @fn.depth -= 1; z }
      return r if w.nil?
      emit "let #{out}: Option<rt.S> = .None"
      emit "if #{r.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{out} = .Some(#{w.code})"
      emit "}"
      V.new(out, [:opt, :str])
    end

    # picked(params[:ids]), where `picked` is the app's own and begins with Array.wrap(value) or Array(value): what is
    # handed on is whatever the request sent under the name, nothing, a text or a list of texts.
    def free_call(n, args, used)
      return super unless n.receiver.nil? && @fn.kind == :controller && args.any? { param_by_name(_1) } && (d = def_of_page(n.name))
      names = d.node.parameters&.requireds.to_a
      given_ = args.each_with_index.map { |a, i| (k = param_by_name(a)) && names[i].is_a?(Prism::RequiredParameterNode) && wraps?(d.node.body, names[i].name) ? given(param_thing(k), a) : a }
      given_ == args ? super : super(Hashes::Rewritten.new(n, given_, n.block, n.name), given_, used)
    end
    def def_of_page(name) = (@app.find_def(Object.const_get(@fn.raw_cls), name) if @fn.raw_cls)
    def param_by_name(a)
      return unless a.is_a?(Prism::CallNode) && a.name == :[] && a.arguments&.arguments&.size == 1 && a.arguments.arguments[0].is_a?(Prism::SymbolNode)
      a.arguments.arguments[0].unescaped if (r = a.receiver).is_a?(Prism::CallNode) && r.name == :params && r.receiver.nil? && r.arguments.nil? && !@fn.vars.key?(:params)
    end
    def wraps?(node, name)
      return false if node.nil?
      if node.is_a?(Prism::CallNode) && node.arguments&.arguments&.size == 1 && (x = node.arguments.arguments[0]).is_a?(Prism::LocalVariableReadNode) && x.name == name
        return true if node.name == :Array && node.receiver.nil? || node.name == :wrap && node.receiver.is_a?(Prism::ConstantReadNode) && node.receiver.name == :Array
      end
      node.compact_child_nodes.any? { wraps?(_1, name) }
    end
    def param_thing(key)
      me = expr(Prism.parse("params").value.statements.body[0])
      t = union(union(:str, [:arr, :str]), :nil)
      k = text(key)
      r, s = tmp, hold("rt.w_shape(mut cx.rt, #{me.code}, #{k})?", :int)
      list = new_list(:str)
      emit "let #{r}: #{blood(t)} = #{zero(t)}"
      emit "if #{s.code} == 1 { if rt.w_plain(mut cx.rt, #{me.code}, #{k})? is .Some(x) { #{r} = #{as_any(V.new("x", :str), t).code} } }"
      emit "if #{s.code} == 2 {"
      emit "let k = cx.rt.params[cx.rt.param(#{me.code}, #{k}).to_u64()].first"
      emit "while k != 0 { #{slot(arrays(:str), list)}.push(cx.rt.params[k.to_u64()].val)\nk = cx.rt.params[k.to_u64()].next }"
      emit "#{r} = #{as_any(list, t).code}"
      emit "}"
      V.new(r, t)
    end

    # def host(env = ENV), called with nothing: the environment is handed on as it is, since it is no value of the program.
    def call_def(d, me, args, node, named: {}, **rest)
      ps = d.node.respond_to?(:parameters) ? d.node.parameters : nil
      if ps.is_a?(Prism::ParametersNode) && ps.rest.nil? && ps.posts.empty? && (left = ps.optionals[[args.size - ps.requireds.size, 0].max..]).is_a?(Array) && left.any? &&
         args.size >= ps.requireds.size && left.all? { |o| (o.value.is_a?(Prism::ConstantReadNode) || o.value.is_a?(Prism::ConstantPathNode)) && o.value.slice.delete_prefix("::") == "ENV" }
        args += left.map { V.new(nil, [:class, ENV]) }
      end
      super(d, me, args, node, named:, **rest)
    end
    # request.authorization: what the browser sent under that name.
    def request_call(me, n, args, used)
      return super unless n.name == :authorization && args.empty? && n.block.nil?
      (@headers ||= {})["authorization"] = true
      hold("cx.rt.header(\"authorization\")", [:opt, :str])
    end
    # bits | flag, bits & flag, bits ^ flag.
    def int_call(me, n, args, used)
      return super unless %i[| & ^].include?(n.name) && args.size == 1 && n.block.nil? && me.type == :int
      b = need(settle(expr(args[0])), n.name)
      nope("`#{n.name}` of an Integer and #{show(b.type)}", n) unless b.type == :int
      a, b = hold(me.code, :int), hold(b.code, :int)
      hold("(#{a.code} #{n.name} #{b.code})", :int)
    end
    # (1..5).reduce(bits) { |b, n| b | (1 << n) }: as its list.
    def range_call(me, n, args, used)
      return super unless %i[reduce inject each_with_object].include?(n.name)
      list = typed_call(me, Hashes::Rewritten.new(n, [], nil, :to_a), [], true) or return super
      list_call(settle(list), n, args, used)
    end

    def list_call(me, n, args, used)
      case n.name
      when :push, :append
        return pushed(me, n, args) if n.block.nil? && args.any? { _1.is_a?(Prism::SplatNode) && _1.expression }
      when :slice_before, :slice_after
        return sliced(me, n) if args.empty? && n.block
      end
      super
    end

    private

    # push(*x): each of a list, the one thing that is no list, and nothing for nil. All are worked out before any is put in.
    def pushed(me, n, args)
      vals = args.map { |a| a.is_a?(Prism::SplatNode) ? [true, held(settle(expr(a.expression)))] : [false, held(real(expr(a)))] }
      vals.each do |all, v|
        one = ->(x) { list_call(me, Hashes::Rewritten.new(n, [given(x, n)], nil, :push), [given(x, n)], true) }
        next one.(v) unless all
        next if v.type == :nil
        nope("push(*#{show(v.type)})", n) if any?(v.type) || hash?(bare(v.type))
        many = ->(x) { arr?(x.type) || tup?(x.type) ? walk(as_list(x)) { |y| one.(held(y)) } : one.(x) }
        opt?(v.type) ? some(v) { |x| many.(x) } : many.(v)
      end
      me
    end

    # A list of the runs of the list: a run ends before (or after) what the block says yes to.
    def sliced(me, n)
      blk = blk_of(n.block)
      me = as_list(me)
      return list_of([]) if me.type[1] == :nil
      t = me.type[1]
      run = hold(new_list(t).code, [:arr, t])
      runs = new_list([:arr, t])
      close = lambda do
        emit "if #{len(run)} > 0 {"
        emit "#{slot(arrays([:arr, t]), runs)}.push(#{run.code})"
        emit "#{run.code} = #{arrays(t)}_new([])"
        emit "}"
      end
      walk(me) do |x|
        x = held(x)
        c = truth(settle(call_block(blk, [x])))
        emit "let ends = #{c}"
        if n.name == :slice_before
          emit "if ends {"
          close.()
          emit "}"
        end
        emit "#{slot(arrays(t), run)}.push(#{coerce(x, t, n).code})"
        if n.name == :slice_after
          emit "if ends {"
          close.()
          emit "}"
        end
      end
      close.()
      runs
    end

    # list.lazy.filter_map { ... }.first: no more of the list is asked than it takes to find one.
    def lazy_first(n)
      # list.lazy.map { ... }.find { ... }: the same, with what the block says yes to.
      seek = %i[find detect].include?(n.name) && n.block
      return unless (n.name == :first || seek) && n.arguments.nil? && (n.block.nil? || seek) && !n.safe_navigation?
      steps = seek ? [Hashes::Rewritten.new(n, [], n.block, :select)] : []
      r = n.receiver
      while r.is_a?(Prism::CallNode) && LAZY.include?(r.name) && r.arguments.nil? && r.block && !r.safe_navigation?
        steps.unshift(r)
        r = r.receiver
      end
      return unless steps.any? && r.is_a?(Prism::CallNode) && r.name == :lazy && r.arguments.nil? && r.block.nil? && r.receiver && !r.safe_navigation?
      me = settle(expr(r.receiver))
      return unless arr?(bare(me.type)) || tup?(bare(me.type))
      me = need(me, :lazy) if opt?(me.type)
      done = tmp
      emit "let #{done} = false"
      found, code = gather do |add|
        on = lambda do |v, left|
          step = left[0]
          next (add.(v); emit("#{done} = true")) if step.nil?
          out = list_call(list_of([held(v)]), Hashes::Rewritten.new(step, [], step.block, step.name), [], true)
          walk(out) { |y| on.(y, left.drop(1)) }
        end
        walk(as_list(me)) do |x|
          emit "if !#{done} {"
          @fn.depth += 1
          on.(x, steps)
          @fn.depth -= 1
          emit "}"
        end
      end
      splice(code)
      list_call(found, Hashes::Rewritten.new(n, [], nil, :first), [], true)
    end

    # record.association(:profile).loaded? where the record is of one of several models.
    def loaded_of_several(n)
      r = n.receiver
      return unless n.name == :loaded? && n.arguments.nil? && n.block.nil? && r.is_a?(Prism::CallNode) && r.name == :association && r.receiver && r.block.nil? &&
                    !r.safe_navigation? && r.arguments&.arguments&.size == 1 && r.arguments.arguments[0].is_a?(Prism::SymbolNode)
      return unless r.receiver.is_a?(Prism::LocalVariableReadNode) || r.receiver.is_a?(Prism::InstanceVariableReadNode)
      me = settle(expr(r.receiver))
      return unless any?(me.type)
      fan(held(me)) do |x|
        whose = typed_call(x, r, r.arguments.arguments, true) || nope("`association` on #{show(x.type)}", n)
        typed_call(whose, n, [], true) || nope("whether the association #{r.arguments.slice} of #{show(x.type)} is loaded", n)
      end
    end
  end
  class Compiler
    prepend Runs
  end
end
