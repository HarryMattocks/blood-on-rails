module Bor
  # What an association is given to hold: record.association(:name).target = other, for a belongs_to with a rule or a
  # key of its own, which asks the database each time it is read; and whether one is loaded, asked of a record that
  # may be nothing.
  module Targets
    def given_target?(r) = r.macro == :belongs_to && !r.polymorphic? && (r.scope || key_of_other(r) != "id")

    # Such an association is read from what it was given, when it was given something, and from the database when not.
    def association(me, r, n)
      return super unless given_target?(r)
      me = held(me)
      out = tmp
      emit "let #{out}: Option<u32> = #{rec(me)}.a_#{r.name}"
      code, v = lines { @fn.depth += 1; x = settle(super(me, r, n)); @fn.depth -= 1; x }
      emit "if #{out}.is_none() {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      emit "}"
      V.new(out, [:opt, [:obj, r.klass.name]])
    end
    def association_of_call(me, n, args, used)
      _, owner, name = me.type
      r = owner.type.is_a?(Array) ? @app.reflection(owner.type[1], name.to_s) : nil
      return super unless r && n.name == :target= && args.size == 1 && given_target?(r)
      v = settle(expr(args[0]))
      nope("the target of #{name} as #{show(v.type)}", n) unless bare(v.type) == [:obj, r.klass.name]
      v = held(v)
      # Given nothing, Rails has it loaded and empty; here nothing means "ask the database", so that is Rails' to keep.
      emit "if #{v.code}.is_none() { fail cx.rt.elsewhere(\"an association given nothing to hold\") }" if opt?(v.type)
      emit "#{rec(held(owner))}.a_#{name} = #{coerce(v, [:opt, [:obj, r.klass.name]], n).code}"
      v
    end
    # record&.association(:name)&.loaded?: nothing for no record, and for a record what loaded? says here (no).
    def on_call_node(n, used: true)
      r = n.receiver
      asked = n.name == :loaded? && n.arguments.nil? && !n.block && r.is_a?(Prism::CallNode) && r.name == :association && !r.block &&
              r.arguments&.arguments&.size == 1 && r.arguments.arguments[0].is_a?(Prism::SymbolNode) && r.receiver && r.safe_navigation?
      return super unless asked
      whose = settle(expr(r.receiver))
      return NIL if whose.type == :nil
      return V.new("false", :bool, false) unless opt?(whose.type)
      hold("(match #{whose.code} { .Some(_) => Option.Some(false), .None => Option<bool>.None })", [:opt, :bool])
    end
    NIL = V.new(".None", :nil).freeze
  end
  class Compiler
    prepend Targets
  end
end
