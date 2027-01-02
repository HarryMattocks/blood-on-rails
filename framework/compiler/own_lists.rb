# frozen_string_literal: true
module Bor
  # A class of the app's own that is an Array (class Page < Array): its object holds its items, given to Array's
  # initialize by `super(list)`, beside instance variables of its own. What it does not define itself is the list's
  # (each, map, size, +, ...); what would tell it from a list (class, is_a?, equal?, dup) is Rails'.
  #
  # Rails' renderer asks a collection that has preload_associations for it: a Page whose relation names what to load
  # beforehand loads it when it is rendered (after asking loaded?, which must say true, or the renderer would ask the
  # Page to skip_preloading!). relation.preload_associations(records) loads for those records what the query names,
  # whether or not its own preloading was skipped.
  module OwnLists
    NIL = V.new(".None", :nil).freeze
    ITEMS = :@__items
    NOT_THE_LIST = %i[class is_a? kind_of? instance_of? equal? eql? hash dup clone freeze frozen? object_id
                      instance_variable_get instance_variable_set instance_variables respond_to? method send public_send
                      __send__ singleton_class extend tap then yield_self itself].freeze

    def own_list?(t) = inst?(t) && (k = (Object.const_get(t[1]) rescue nil)).is_a?(Class) && k < Array
    def items_of(me, n = nil)
      me = held(me)
      v = get_field(me, ITEMS)
      nope("#{me.type[1]} whose items were never given to Array's initialize", n) if v.type == :nil
      hold("(#{v.code} ?? fail cx.rt.elsewhere(#{q("a #{me.type[1]} without its items")}))", v.type[1])
    end

    def up(n, args, block, keys = nil)
      name = @fn.def_node&.respond_to?(:name) ? @fn.def_node.name : nil
      if name == :initialize && @fn.kind == :object && @fn.me && own_list?(@fn.me.type)
        k = klass(@fn.me.type)
        above = k.ancestors.drop_while { !_1.equal?(@fn.mod) }.drop(1)
        owner = above.find { |a| a.instance_methods(false).include?(name) || a.private_instance_methods(false).include?(name) }
        if owner == Array
          vals, named = arguments(args)
          nope("Array's initialize with #{vals.size} arguments#{" and keywords" if named.any?}", n) unless vals.size == 1 && named.empty? && !block
          l = settle(vals[0])
          l = hold("#{model_fn(l.type[1], :rows)}(mut cx, #{l.code})?", [:arr, [:obj, l.type[1]]]) if l.type.is_a?(Array) && l.type[0] == :rel
          nope("Array's initialize with #{show(l.type)}", n) unless l.type.is_a?(Array) && l.type[0] == :arr
          # Array.new(list) holds a list of its own, with the same items.
          set_field(@fn.me, ITEMS, copy_list(l), n, init: true)
          return NIL
        end
      end
      super
    end

    # Klass.new or Klass.new(list) where the class has no initialize of its own: Array's makes it empty, or with the
    # items of the list given (a list of its own).
    def make(k, n, args)
      return super unless k.is_a?(Class) && k < Array && own_list?([:inst, App.name_of(k).to_s]) && !@app.find_def(k, :initialize)
      vals, named = arguments(args)
      nope("#{k.name}.new with #{named.any? ? "keywords" : "#{vals.size} arguments"}", n) if named.any? || vals.size > 1 || n.block
      c = App.name_of(k).to_s
      r = fresh(c)
      items = if vals.empty?
        t = @types[[:ivar, c, ITEMS]]
        t && arr?(t) && t[1] != :nil ? new_list(t[1]) : list_of([])
      else
        l = settle(vals[0])
        l = items_of(l, n) if own_list?(l.type)
        nope("#{k.name}.new of #{show(l.type)}", n) unless arr?(l.type)
        copy_list(l)
      end
      set_field(r, ITEMS, items, n, init: true)
      r
    end
    # list << item where the list is one of these objects: what it holds learns the item's kind (the next pass has it).
    def grow(n, type)
      r = n.receiver
      v = case r
          when Prism::LocalVariableReadNode then @fn.vars[r.name]
          when Prism::InstanceVariableReadNode then (@fn.kind == :object && @fn.me ? get_field(@fn.me, r.name) : nil)
          end
      t = v && bare(v.type)
      if t && own_list?(t) && arr?(type)
        learn([:ivar, t[1], ITEMS], type)
        emit "if true { fail cx.rt.elsewhere(#{q("a list of #{t[1]} that has no room yet for what it is given")}) }"
        return true
      end
      super
    end

    # Inside its own methods, a bare name it does not define itself is the list's (`def titles = map(&:title)`).
    def free_call(n, args, used)
      if @fn.kind == :object && @fn.me && own_list?(@fn.me.type) && n.receiver.nil? && !@fn.vars.key?(n.name) && !@app.find_def(klass(@fn.me.type), n.name)
        nope("`#{n.name}` of #{@fn.me.type[1]}, which tells it from a list", n) if NOT_THE_LIST.include?(n.name)
        return typed_call(items_of(@fn.me, n), n, args, used)
      end
      super
    end

    # list.all? { ... } (any?, none?) of a list written in the source: the block for each thing in turn, each behind the
    # test of those before it, as Ruby stops at the first that decides; each thing is what it is (`%i[room creator]
    # .all? { |name| message.association(name).loaded? }`).
    def tested_in_turn(me, n)
      vs = written_out(me) or return nil
      blk = blk_of(n.block)
      r = tmp
      emit "let #{r}: bool = #{n.name == :any? ? "false" : "true"}"
      opened = 0
      vs.each_with_index do |x, i|
        if i.positive?
          emit "if #{n.name == :any? ? "!#{r}" : r} {"
          opened += 1
        end
        got = truth(settle(call_block(blk, [x])))
        emit "#{r} = #{n.name == :none? ? "!(#{got})" : got}"
      end
      emit "}" * opened if opened.positive?
      V.new(r, :bool)
    end
    def typed_call(me, n, args, used)
      if %i[all? any? none?].include?(n.name) && args.empty? && n.block.is_a?(Prism::BlockNode) && me.parts && me.parts[0] == :list
        got = tested_in_turn(me, n)
        return got if got
      end
      t = me.type
      if own_list?(t)
        k = klass(t)
        return super if @app.find_def(k, n.name)
        nope("`#{n.name}` of #{t[1]}, which tells it from a list", n) if NOT_THE_LIST.include?(n.name)
        return typed_call(items_of(me, n), n, args, used)
      end
      if t.is_a?(Array) && t[0] == :rel && n.name == :preload_associations && args.size == 1 && !n.block
        l = settle(expr(args[0]))
        l = items_of(l, n) if own_list?(l.type)
        nope("preload_associations of #{show(l.type)}", n) unless l.type == [:arr, [:obj, t[1]]]
        emit "let _ = #{model_fn(t[1], :preloaded)}(mut cx, #{me.code}, #{l.code})?"
        return NIL
      end
      super
    end

    # Each of a collection, as Rails' renderer goes through it: a list of the app's own with preload_associations loads
    # beforehand what it says first.
    def need(v, name)
      return super unless %i[each to_partial_path].include?(name) && @own_list_render
      v = super(v, name) if opt?(v.type) && own_list?(v.type[1])
      return super unless own_list?(v.type)
      how, n = @own_list_render
      @own_list_render = nil
      k = klass(v.type)
      if (pre = @app.find_def(k, :preload_associations))
        nope("a cached collection of #{v.type[1]}, of which only what is not kept is loaded beforehand", n) if how == :cached
        l = @app.find_def(k, :loaded?) or nope("#{v.type[1]} to render, which has preload_associations and no loaded?", n)
        body = l.node.body
        body = body.body[0] if body.is_a?(Prism::StatementsNode) && body.body.size == 1
        nope("#{v.type[1]} to render, whose loaded? is not just true", n) unless l.node.parameters.nil? && body.is_a?(Prism::TrueNode)
        items = items_of(v, n)
        call_def(pre, held(v), [items], n, kind: :object, mod: pre.owner, cls: v.type[1], named: {})
        return items
      end
      items_of(v, n)
    end
    # A query rendered as a collection: Rails' renderer loads beforehand, for the records it renders, what the query
    # names, even where the query itself was told to skip that.
    def many(v, name = nil, as = nil)
      # A list or a query, whichever it is when the page runs (`loaded? ? sort_by(...) : ordered`): each as its records.
      if v.is_a?(V) && any?(v.type) && kinds_of(v.type).all? { |k| k.is_a?(Array) && %i[arr rel].include?(k[0]) }
        v = settle(fan(held(settle(v))) do |x|
          next x if arr?(x.type)
          rel = held(x)
          rows = hold("#{model_fn(rel.type[1], :rows)}(mut cx, #{rel.code})?", [:arr, [:obj, rel.type[1]]])
          emit "let _ = #{model_fn(rel.type[1], :preloaded)}(mut cx, #{rel.code}, #{rows.code})?"
          rows
        end)
        nope("a collection of several kinds of thing", nil) if any?(v.type)
      end
      @own_list_render = [:plain, nil]
      if v.type.is_a?(Array) && v.type[0] == :rel
        rel = held(v)
        v = hold("#{model_fn(v.type[1], :rows)}(mut cx, #{rel.code})?", [:arr, [:obj, v.type[1]]])
        emit "let _ = #{model_fn(rel.type[1], :preloaded)}(mut cx, #{rel.code}, #{v.code})?"
      end
      super
    ensure
      @own_list_render = nil
    end
    def write_tag_render(n, args, block)
      o = args.size == 1 && args[0].is_a?(Prism::KeywordHashNode) ? args[0].elements.filter_map { _1.key.unescaped.to_sym if _1.respond_to?(:key) && _1.key.respond_to?(:unescaped) } : []
      @own_list_render = [o.include?(:cached) ? :cached : :plain, n]
      super
    ensure
      @own_list_render = nil
    end

    # As JSON it is its items, as Array says them, unless it says itself.
    def json(v)
      if v.is_a?(V) && (own_list?(v.type) || (opt?(v.type) && own_list?(v.type[1])))
        k = klass(own_list?(v.type) ? v.type : v.type[1])
        nope("#{k.name} as JSON, which says it itself") if @app.find_def(k, :as_json) || @app.find_def(k, :to_json)
        return super(items_of(v)) if own_list?(v.type)
        v, x = held(v), tmp
        emit "if #{v.code} is .Some(#{x}) {"
        super(items_of(V.new(x, v.type[1])))
        emit "} else {"
        page "null"
        emit "}"
        return NIL
      end
      super
    end

    def write_preloaded(c, name)
      list = arrays([:obj, c])
      body = preloads(c, list).map { _1.gsub("cx.rt.preloads(q, ", "cx.rt.preload_named(q, ").gsub("cx.rt.rel_nests(q)", "cx.rt.nests_named(q)") }
      [sig(name, ", q: u32, a: u32", "u32"), *body, "a", "}"]
    end
  end
  class Compiler
    prepend OwnLists
  end
end
