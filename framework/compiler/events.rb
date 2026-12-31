# ActiveSupport::Notifications.instrument("built.pages", size: 3) { ... }: with nobody listening it only runs its block.
# Whether somebody listens is asked when the app starts; where somebody does, the request is Rails', who tells them.
module Bor
  module Events
    def class_call(me, n, args, used)
      return super unless me.type[1] == ActiveSupport::Notifications && n.name == :instrument && [1, 2].include?(args.size)
      name = expr(args[0])
      nope("instrument with a name that is worked out", n) unless name.lit.is_a?(String)
      blk = n.block ? blk_of(n.block) : nil
      nope("instrument with a block that takes what is told", n) if n.block.is_a?(Prism::BlockArgumentNode) || (n.block && n.block.parameters)
      heard = fact(["heard", name.lit.to_s], "whether somebody listens to #{name.lit}")
      emit "if #{heard.code} { fail cx.rt.elsewhere(#{q("somebody listens to #{name.lit}")}) }"
      # What is told is worked out even so.
      expr(args[1]) if args[1]
      blk ? call_block(blk, []) : Compiler::NIL
    end
  end
  class Compiler; prepend Events; end
  module Facts::Asks
    module_function
    def heard(_app, name) = ActiveSupport::Notifications.notifier.listening?(name)
  end
end
