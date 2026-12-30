# frozen_string_literal: true
# self.class: in a controller it is the controller the route names, in an object or a record the class the compiler
# already holds the value as. In a page it is a class Rails makes for the page, and stays Rails'.
module Bor
  module Selves
    def free_call(n, args, used)
      if n.name == :class && args.empty? && n.block.nil? && n.receiver.is_a?(Prism::SelfNode)
        return V.new(nil, [:class, Object.const_get(@fn.raw_cls)]) if @fn.kind == :controller && @fn.raw_cls
        r = (typed_call(@fn.me, n, args, used) if @fn.me && %i[object model].include?(@fn.kind)) and return r
      end
      super
    end
    # self.class::LIMIT: the constant as that class sees it.
    def on_constant_path_node(n)
      p = n.parent
      return super unless p.is_a?(Prism::CallNode) && p.name == :class && p.receiver.is_a?(Prism::SelfNode) && n.name
      k = expr(p).type[1]
      nope("the constant #{n.slice}", n) unless k.is_a?(Module) && k.const_defined?(n.name)
      x = k.const_get(n.name)
      return V.new(nil, [:class, x]) if x.is_a?(Module)
      nope("the constant #{n.slice}, whose value may change where the app is served", n) if @app.varies?(n.name.to_s, k)
      from_ruby(x) || nope("the constant #{n.slice} (#{x.class})", n)
    end
  end
  class Compiler
    prepend Selves
  end
end
