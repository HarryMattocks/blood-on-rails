module Bor
  # `"session".inquiry`: a text that answers `session?` (ActiveSupport::StringInquirer), held as the text.
  module Inquiry
    def blood(t) = t == :inquiry ? "rt.S" : super
    # One of several kinds (`restore_authentication || bot_authentication || ...`): it is held as the text it is.
    def unitable?(t) = t == :inquiry || super
    def zero(t) = t == :inquiry ? zero(:str) : super
    def show(t) = t == :inquiry ? "a text that answers name?" : super
    def ruby_kind(t) = t == :inquiry ? [ActiveSupport::StringInquirer] : t == :session ? [session_class] : super
    # The request's session: ActionDispatch::Request::Session, or ActionDispatch::Http::Session in Rails 8.2.
    def session_class = %w[ActionDispatch::Http::Session ActionDispatch::Request::Session].lazy.map { Object.const_get(_1) rescue nil }.find(&:itself) || nope("the request's session in this Rails")
    def from_ruby(x) = x.instance_of?(ActiveSupport::StringInquirer) ? V.new(text(x.to_s), :inquiry, x.to_s) : super
    def str_call(me, n, args, used)
      return V.new(held(me).code, :inquiry) if n.name == :inquiry && args.empty? && !n.block && me.type == :str
      # rindex(text): where the last one begins, in letters (Rt.rindex_text).
      if n.name == :rindex && args.size == 1 && !n.block && !me.lit
        sub = need(settle(expr(args[0])), :rindex)
        if %i[str safe].include?(sub.type)
          return hold("cx.rt.rindex_text(#{held(me).code}, #{held(sub).code})", [:opt, :int])
        end
      end
      super
    end
    def inquiry_call(me, n, args, used)
      if n.name.end_with?("?") && args.empty? && !n.block && n.name.to_s.delete_suffix("?").match?(/\A\w+\z/)
        word = n.name.to_s.delete_suffix("?")
        return from_ruby(me.lit == word) if me.lit.is_a?(String)
        return V.new("cx.rt.same(#{me.code}, #{text(word)})", :bool)
      end
      return me if n.name == :inquiry && args.empty?
      typed_call(V.new(me.code, :str, me.lit), n, args, used)
    end
  end
  class Compiler
    prepend Inquiry
  end
end
