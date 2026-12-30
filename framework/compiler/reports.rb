# frozen_string_literal: true
# Rails.error: reporting an error the app has caught. A report is heard only by those who subscribed (an error
# tracker, say) and by the code that adds to its context; where nobody listens it does nothing at all. Who listens is
# a fact of the place the app is served in, asked for at the start: with a listener the branch is Rails', which then
# meets the same error and reports it itself.
module Bor
  module Reports
    def class_call(me, n, args, used)
      return V.new("0", :rails_error) if me.type[1] == Rails && n.name == :error && args.empty? && n.block.nil?
      super
    end
    def rails_error_call(_me, n, args, _used)
      case n.name
      when :report
        nope("Rails.error.report with a block", n) if n.block
        nope("Rails.error.report of nothing", n) if args.empty?
        args.each { |a| settle(expr(a)) }
        unheard!(n)
        V.new("0", :nil)
      when :handle then handled(n, args)
      end
    end
    # Nobody listens, or Rails answers.
    def unheard!(n)
      i = facts.value(["error_heard"], "whether anything listens to Rails.error") or nope("Rails.error here", n)
      emit "if cx.facts.flag(#{i}) { fail cx.rt.elsewhere(\"an error to report to those who listen to Rails.error\") }"
    end
    # Rails.error.handle(Kind, fallback: -> { x }) { work }: the work, and what Rails does when it fails, written out
    # as Rails has it.
    def handled(n, args)
      blk = n.block
      nope("Rails.error.handle without a block of its own", n) unless blk.is_a?(Prism::BlockNode) && blk.parameters.nil?
      opts = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      kinds = (opts ? args[0..-2] : args).map(&:slice)
      given = {}
      opts&.elements&.each do |e|
        nope("this option of Rails.error.handle", n) unless e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode)
        given[e.key.unescaped.to_sym] = e.value
      end
      nope("Rails.error.handle with #{(given.keys - %i[severity context fallback source]).join(", ")}", n) unless (given.keys - %i[severity context fallback source]).empty?
      back = given[:fallback]
      nope("a fallback that is not written here", n) if back && !(back.is_a?(Prism::LambdaNode) && back.parameters.nil?)
      more = given.slice(:severity, :context, :source).map { |k, v| ", #{k}: #{v.slice}" }.join
      src = +"\n" * (n.location.start_line - 1)
      src << "begin; #{blk.body&.slice}\nrescue #{kinds.empty? ? "StandardError" : kinds.join(", ")} => bor_failed\n"
      src << "Rails.error.report(bor_failed, handled: true#{more})\n#{back&.body ? "(#{back.body.slice})" : "nil"}\nend"
      r = Prism.parse(src)
      nope("this Rails.error.handle", n) unless r.success?
      expr(r.value.statements.body[0])
    end
  end
  class Compiler
    prepend Reports
  end
  module Facts::Asks
    module_function
    def error_heard(_app)
      e = Rails.error
      !e.instance_variable_get(:@subscribers).to_a.empty? || !e.instance_variable_get(:@context_middlewares)&.instance_variable_get(:@stack).to_a.empty?
    end
  end
end
