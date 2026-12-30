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
      super
    end
    # record.association(:tournament).target = other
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
