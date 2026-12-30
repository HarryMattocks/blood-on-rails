module Bor
  # A hash kept in an instance variable of a page, a helper or a controller and filled as the request goes:
  # `@seen ||= {}` then `@seen[key] ||= ...`, `@errors = {}` then `@errors[:name] = ...`. A hash the source spells
  # out costs nothing while the compiler holds it, but an instance variable can only hold one of the program.
  module Gather
    def gathered(n)
      return nil unless %i[controller view].include?(@fn.kind) && !record_here
      x = n.value
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      x.is_a?(Prism::HashNode) ? x : nil
    end
    # JSON.parse(text): the text itself, once it is known to be JSON. What is not is JSON::ParserError, as in Ruby.
    def class_call(me, n, args, used)
      return super unless me.type[1] == JSON && n.name == :parse && args.size == 1 && n.block.nil?
      v = need(settle(expr(args[0])), :parse)
      nope("JSON.parse of #{show(v.type)}", n) unless %i[str safe].include?(v.type)
      hold("rt.w_json_parse(mut cx.rt, #{v.code}, #{error_id(JSON::ParserError)})?", [:opt, :json])
    end
    def on_instance_variable_write_node(n)
      h = gathered(n) or return super
      v = expr(h)
      v = begin real(v) rescue (return super(Write.new(n.name, given(v, n), n.location))) end if v.type == :options
      super(Write.new(n.name, given(v, n), n.location))
    end
    def on_instance_variable_or_write_node(n)
      h = gathered(n)
      return super unless h && h.elements.empty?
      super(Write.new(n.name, Thunk.new(-> { real(expr(h)) }, n.location), n.location))
    end
  end
  class Compiler
    prepend Gather
  end
end
