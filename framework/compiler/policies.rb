module Bor
  # A source of the content security policy that is code and asks about the answer: what it took from where it was
  # written (`html = -> { ... }` beside it, a name given to the lambda that made it), `instance_exec(&html)`, and the
  # kind of the answer (`response.media_type`).
  module Policies
    NIL = V.new(".None", :nil).freeze
    def blood(t) = %i[held_proc answer].include?(t) ? "i64" : super
    def zero(t) = %i[held_proc answer].include?(t) ? zero(:int) : super
    def show(t) = { held_proc: "a block kept under a name", answer: "the answer" }[t] || super

    def policy_source(proc, k)
      was, @policy_of = @policy_of, [proc.binding, k]
      super
    ensure
      @policy_of = was
    end
    # A name the lambda took from where it was written. A plain value is what it was when the app started, and has to
    # be the same at every start; a block is kept to be run in place.
    def on_local_variable_read_node(n)
      return super unless @policy_of && @fn.kind == :policy && !@fn.vars.key?(n.name) && @policy_of[0].local_variable_defined?(n.name)
      v = @policy_of[0].local_variable_get(n.name)
      return V.new("0", :held_proc, v) if v.is_a?(Proc)
      nope("#{n.name}, taken from where the policy is written: #{v.class}", n) unless [Symbol, String, Integer, TrueClass, FalseClass, NilClass].any? { v.is_a?(_1) }
      facts.same(["policy_taken", @policy_of[1], n.name.to_s], "what a source of the policy took from its place")
      from_ruby(v)
    end
    def free_call(n, args, used)
      return super unless @policy_of && @fn.kind == :policy && n.receiver.nil?
      # instance_exec(&html): the block, run where it stands; in Rails too it runs on the same controller.
      if n.name == :instance_exec && args.empty? && n.block.is_a?(Prism::BlockArgumentNode) && n.block.expression
        b = expr(n.block.expression)
        nope("instance_exec of #{show(b.type)}", n) unless b.type == :held_proc
        node, = @app.lambda_node(b.lit)
        nope("instance_exec of a block that takes arguments", n) if node.parameters&.parameters
        return node.body ? body(node.body) : NIL
      end
      # try(:response) and response: of the controller that answered. A compiled answer always comes from one.
      if (n.name == :try && args.size == 1 && args[0].is_a?(Prism::SymbolNode) && args[0].unescaped == "response" && !n.block) || (n.name == :response && args.empty? && !n.block)
        return V.new("0", :answer)
      end
      super
    end
    def typed_call(me, n, args, used)
      return super unless me.type == :answer
      nope("`#{n.name}` on the answer, in a source of the policy", n) unless n.name == :media_type && args.empty?
      hold("cx.mw.answer_kind(mut cx.rt)?", [:opt, :str])
    end
  end
  class Facts
    module Asks
      # What the k-th source of the policy that is code took under a name from where it was written.
      def self.policy_taken(app, k, name)
        policy = app.config.content_security_policy or return nil
        proc = policy.directives.values.grep(Array).flatten.grep(Proc)[k] or return nil
        b = proc.binding
        b.local_variable_defined?(name.to_sym) ? b.local_variable_get(name.to_sym).inspect : nil
      end
    end
  end
  class Compiler
    prepend Policies
  end
end
