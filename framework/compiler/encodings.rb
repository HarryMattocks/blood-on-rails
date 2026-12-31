module Bor
  # Rack::Utils.select_best_encoding(available, Rack::Utils.q_values(header)): the encoding to answer in, as Rack
  # chooses it (Rt.best_encoding), of encodings written out in the source.
  module Encodings
    def class_call(me, n, args, used)
      k = me.type[1]
      if defined?(Rack::Utils) && k == Rack::Utils && n.name == :select_best_encoding && args.size == 2
        list = args[0]
        nope("select_best_encoding of encodings that are worked out", n) unless list.is_a?(Prism::ArrayNode) && list.elements.all?(Prism::StringNode)
        q = args[1]
        nope("select_best_encoding of what q_values did not give", n) unless q.is_a?(Prism::CallNode) && q.name == :q_values && q.receiver && expr(q.receiver).type == me.type && q.arguments&.arguments&.size == 1
        h = settle(expr(q.arguments.arguments[0]))
        h = held(h) unless h.type == :nil
        header = case h.type
                 when :nil then "Option<rt.S>.None"
                 when :str, :safe then "Option<rt.S>.Some(#{h.code})"
                 when [:opt, :str] then h.code
                 else nope("q_values of #{show(h.type)}", n)
                 end
        names = list.elements.map { q(_1.unescaped) }
        return hold("cx.rt.best_encoding([#{names.join(", ")}], #{header})?", [:opt, :str])
      end
      super
    end
  end
  class Compiler
    prepend Encodings
  end
end
