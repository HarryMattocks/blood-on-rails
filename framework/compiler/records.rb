module Bor
  # What a record remembers beside its columns: `@replay ||= ...` in a model, attr_accessor, an association given by hand.
  # Each record has its own.
  module Records
    NIL = V.new(".None", :nil).freeze
    def record_here = @fn.kind == :model && @fn.me && @fn.me.type.is_a?(Array) && @fn.me.type[0] == :obj ? @fn.me : nil
    def ivar(name)
      me = record_here or return super
      "#{rec(me)}.i_#{name.to_s.delete("@")}"
    end
    # defined?(@x) in an object of the app's own: marked when it is given a value, nil included.
    def set_field(me, name, v, n = nil, **more)
      r = super
      mark = [:ivar, me.type[1], :"#{name}_set"]
      super(me, :"#{name}_set", V.new("true", :bool), n) if @types[mark] && !name.end_with?("_set")
      r
    end
    # The kinds of what records remember are kept by model, not by the controller that happens to ask.
    def as_record
      me = record_here or return yield
      was, @fn.cls = @fn.raw_cls, me.type[1]
      yield
    ensure
      @fn.cls = was if me
    end
    def on_instance_variable_read_node(n) = as_record { super }
    def on_defined_node(n)
      x = n.value
      x = x.body.body[0] if x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      if @fn.kind == :object && x.is_a?(Prism::InstanceVariableReadNode)
        learn([:ivar, @fn.me.type[1], :"#{x.name}_set"], :bool)
        return V.new("(#{get_field(@fn.me, :"#{x.name}_set").code} ?? false)", :bool)
      end
      n.value.is_a?(Prism::InstanceVariableReadNode) || (n.value.is_a?(Prism::ParenthesesNode)) ? as_record { super } : super
    end
    def on_instance_variable_write_node(n)
      return super unless record_here
      v = expr(n.value)
      v = real(v) if v.type == :options
      as_record { super(Write.new(n.name, given(v, n), n.location)) }
    end
    def on_instance_variable_or_write_node(n)
      return super unless record_here
      cls = @fn.raw_cls
      late = Thunk.new(-> { was, @fn.cls = @fn.raw_cls, cls; begin; v = expr(n.value); v.type == :options ? real(v) : v; ensure; @fn.cls = was; end }, n.location)
      as_record { super(Write.new(n.name, late, n.location)) }
    end

    def remembered(c) = @types.filter_map { |k, t| [k[2].to_s.delete("@"), t] if k[0] == :ivar && k[1] == c && t && t != :never }.uniq(&:first)
    def given_attr?(c, name, kind) = [:attr_accessor, kind].any? { |m| @app.macros(c, m).any? { |x| x.arguments&.arguments&.any? { |a| a.is_a?(Prism::SymbolNode) && a.unescaped == name } } }

    def obj_call(me, n, args, used)
      c = me.type[1]
      name = n.name.to_s
      if !@app.find_def(c, n.name) && !cols(c).any? { _1.name == name.chomp("=") }
        if args.empty? && given_attr?(c, name, :attr_reader)
          t = @types[[:ivar, c, :"@#{name}"]] or return NIL
          return V.new("#{rec(held(me))}.i_#{name}", opt(t))
        end
        if name.end_with?("=") && args.size == 1 && given_attr?(c, name.chomp("="), :attr_writer)
          me = held(me)
          v = real(expr(args[0]))
          key = [:ivar, c, :"@#{name.chomp("=")}"]
          learn(key, bare(v.type)) unless v.type == :nil
          t = @types[key] or return v
          emit "#{rec(me)}.i_#{name.chomp("=")} = #{coerce(v, opt(t), n).code}"
          emit "#{rec(me)}.i_#{name.chomp("=")}_set = .Some(true)" if @types[[:ivar, c, :"@#{name.chomp("=")}_set"]]
          return v
        end
      end
      return super if @app.find_def(c, n.name) || cols(c).any? { _1.name == name.chomp("?") }
      by_delegate(me, c, n, args, used) || super
    end
    # delegate :title, :live?, to: :match, prefix: ..., allow_nil: true
    def delegated(c, name)
      m = @app.macros(c, :delegate).find do |x|
        as = x.arguments&.arguments || []
        o = as.grep(Prism::KeywordHashNode)[0] or next
        pre = o.elements.find { _1.key.slice == "prefix:" }&.value
        to = o.elements.find { _1.key.slice == "to:" }&.value
        next unless to.is_a?(Prism::SymbolNode)
        front = pre.nil? || pre.is_a?(Prism::FalseNode) ? "" : pre.is_a?(Prism::TrueNode) ? "#{to.unescaped}_" : "#{pre.unescaped}_"
        as.grep(Prism::SymbolNode).any? { "#{front}#{_1.unescaped}" == name.to_s }
      end or return
      o = m.arguments.arguments.grep(Prism::KeywordHashNode)[0].elements
      to = o.find { _1.key.slice == "to:" }.value.unescaped
      pre = o.find { _1.key.slice == "prefix:" }&.value
      plain = pre.nil? || pre.is_a?(Prism::FalseNode) ? name.to_s : name.to_s.delete_prefix(pre.is_a?(Prism::TrueNode) ? "#{to}_" : "#{pre.unescaped}_")
      [to, plain, o.any? { _1.key.slice == "allow_nil:" && _1.value.is_a?(Prism::TrueNode) }]
    end
    def by_delegate(me, c, n, args, used)
      to, name, maybe = delegated(c, n.name)
      return unless to && to != "class"
      # delegate :user, to: :@order: what the object holds under that name.
      it = if to.start_with?("@") then me.type[0] == :inst ? get_field(me, to.to_sym) : nope("delegate to #{to}", n)
      else typed_call(me, Hashes::Rewritten.new(n, [], nil, to.to_sym), [], true) or return end
      it = settle(it)
      call = Hashes::Rewritten.new(n, args, n.block, name.to_sym)
      return typed_call(need(it, name), call, args, used) unless maybe && (opt?(it.type) || it.type == :nil)
      return NIL if it.type == :nil
      it = held(it)
      x, r = tmp, tmp
      code, v = lines { settle(typed_call(V.new(x, it.type[1]), call, args, used) || nope("`#{name}` on #{show(it.type)}", n)) }
      return NIL if v.type == :nil
      emit "let #{r}: #{blood(opt(v.type))} = #{zero(opt(v.type))}"
      emit "if #{it.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = #{coerce(v, opt(v.type)).code}" unless v.type == :never
      emit "}"
      V.new(r, opt(v.type))
    end
    def inst_call(me, n, args, used)
      c = me.type[1]
      return super if @app.find_def(Object.const_get(c), n.name)
      by_delegate(me, c, n, args, used) || super
    end

    # record.association(:tournament).target = other
    # In a refusal such a value is named by what it is, not written out whole.
    def show(t) = t.is_a?(Array) && t[0] == :association_of ? "the association #{t[2]} of #{show(t[1].type)}" : super
    def association_of_call(me, n, args, used)
      _, owner, name = me.type
      r = @app.reflection(owner.type[1], name.to_s) or return super
      if n.name == :target= && args.size == 1 && r.macro == :belongs_to && !r.polymorphic? && r.scope.nil?
        v = settle(expr(args[0]))
        nope("the target of #{name} as #{show(v.type)}", n) unless bare(v.type) == [:obj, r.klass.name] || v.type == :nil
        emit "#{rec(held(owner))}.a_#{name} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
        return v
      end
      super
    end
  end
  class Compiler
    prepend Records
  end
end
