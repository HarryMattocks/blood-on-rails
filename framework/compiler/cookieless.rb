module Bor
  # An app with no cookies at all (`rails new --api`: neither ActionDispatch::Cookies nor a session store in its
  # stack). Rails reads no cookie of a request there and writes none, and its controllers have no session, cookies or
  # flash: a page that would use one is Rails' (which raises), and the compiled server reads no session cookie.
  module Cookieless
    def self.app? = Rails.application.middleware.none? { |m| m.name == "ActionDispatch::Cookies" || m.name.to_s.start_with?("ActionDispatch::Session::") }
    %i[session cookies flash notice alert].each do |name|
      define_method(:"do_#{name}") { |n, a| Cookieless.app? ? nope("`#{name}` in an app without cookies", n) : super(n, a) }
    end
    def notices(o)
      nope("a flash message in an app without cookies") if Cookieless.app? && (o[:notice] || o[:alert] || o[:flash])
      super
    end
  end
  class App
    prepend(Module.new do
      def cookie_sessions? = super || Cookieless.app?
      # No cookie is the session's: none is read.
      def session_name = Cookieless.app? ? "" : super
    end)
  end
  class Compiler
    prepend Cookieless
  end
end
