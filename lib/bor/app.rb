require "prism"
require_relative "probe"

module Bor
  # The booted Rails application, read after all of its metaprogramming has run.
  class App
    INERT_MIDDLEWARE = %w[
      Rack::Sendfile ActionDispatch::Static ActionDispatch::Executor Rack::Runtime Rack::MethodOverride
      ActionDispatch::RequestId ActionDispatch::RemoteIp Rails::Rack::SilenceRequest Rails::Rack::Logger
      ActionDispatch::ShowExceptions ActionDispatch::DebugExceptions ActionDispatch::ActionableExceptions
      ActionDispatch::Reloader ActionDispatch::Callbacks ActiveRecord::Migration::CheckPending
      ActionDispatch::Cookies ActionDispatch::Session::CookieStore ActionDispatch::Flash
      ActionDispatch::ContentSecurityPolicy::Middleware ActionDispatch::PermissionsPolicy::Middleware
      ActionDispatch::HostAuthorization ActionDispatch::SSL ActionDispatch::AssumeSSL ActionDispatch::ServerTiming
      Rack::Head Rack::ConditionalGet Rack::ETag Rack::TempfileReaper Propshaft::Server Propshaft::QuietAssets
      ActiveRecord::Middleware::DatabaseSelector ActiveSupport::Cache::Strategy::LocalCache
    ].freeze

    def self.boot(root)
      Dir.chdir(root)
      require File.join(root, "config/environment")
      Rails.application.eager_load! unless Rails.application.config.eager_load
      new
    end

    def app = Rails.application
    def config = app.config

    # Reasons the whole app has to stay on Rails, if any.
    def blockers
      out = []
      unknown = app.middleware.map { |m| m.klass.is_a?(String) ? m.klass : m.klass.name.to_s } - INERT_MIDDLEWARE
      out << "middleware not known to be inert: #{unknown.join(", ")}" if unknown.any?
      out << "session store #{config.session_store}" unless config.session_store.to_s == "ActionDispatch::Session::CookieStore"
      out << "cookies serializer #{config.action_dispatch.cookies_serializer.inspect}" unless config.action_dispatch.cookies_serializer.to_s.start_with?("json")
      out << "signed cookie digest #{config.action_dispatch.signed_cookie_digest}" unless [nil, "SHA1"].include?(config.action_dispatch.signed_cookie_digest)
      out << "cookie cipher" unless config.action_dispatch.use_authenticated_cookie_encryption
      odd = config.session_options.except(:key, :cookie_only)
      out << "session options #{odd.keys.join(", ")}" if odd.any?
      out << "database adapter #{ActiveRecord::Base.connection_db_config.adapter}" unless ActiveRecord::Base.connection_db_config.adapter == "sqlite3"
      out << "allowed hosts list" if config.hosts.any?
      out << "force_ssl without assume_ssl" if config.force_ssl && !config.assume_ssl
      out << "custom SSL options" if config.force_ssl && config.ssl_options.any?
      out << "content security policy" if config.content_security_policy
      out << "permissions policy" if config.permissions_policy
      out << "default time zone #{Time.zone.name}" unless Time.zone.name == "UTC"
      out
    end

    # `segments` is nil for a route native code cannot match itself; `prefix` is then the literal
    # start of its path, and everything below that goes to Rails.
    Route = Struct.new(:name, :verb, :spec, :segments, :controller, :action, :prefix)

    def routes
      app.routes.routes.reject(&:internal).map do |r|
        c, a = r.defaults.values_at(:controller, :action)
        spec = r.path.spec.to_s
        segs = spec.delete_suffix("(.:format)").split("/").reject(&:empty?)
        plain = c && r.constraints.empty? && r.defaults.keys.sort == %i[action controller] && r.path.requirements.empty? &&
          segs.all? { |s| s.match?(/\A:?[a-zA-Z_][\w-]*\z/) } && %w[GET POST PUT PATCH DELETE].include?(r.verb.to_s)
        Route.new(r.name, r.verb.to_s, spec, plain ? segs : nil, c, a, segs.take_while { |s| s.match?(/\A[\w-]+\z/) })
      end
    end

    # A file in public/ is served before any route is looked at.
    def public_file?(spec)
      base = Rails.public_path.join(spec.delete_suffix("(.:format)").delete_prefix("/")).to_s.delete_suffix("/")
      [base, "#{base}.html", "#{base}/index.html"].any? { |f| File.file?(f) }
    end

    def https? = !!config.assume_ssl

    def database = File.expand_path(ActiveRecord::Base.connection_db_config.database, Rails.root)

    # Source of a Ruby method as a Prism node, from wherever it was finally defined.
    def method_node(meth)
      file, line = meth.source_location
      raise Unsupported, "#{meth.name} has no Ruby source" unless file && File.file?(file)
      find(file) { |n| n.is_a?(Prism::DefNode) && n.name == meth.name && n.location.start_line == line } or
        raise Unsupported, "#{meth.name} was generated at boot"
    end

    def find(file, &want)
      tree = (@trees ||= {})[file] ||= Prism.parse_file(file).value
      stack = [tree]
      while (n = stack.pop)
        return n if want.(n)
        stack.concat(n.compact_child_nodes)
      end
    end

    # `delegate :a, to: :b` writes methods that point back at the delegate line itself.
    def delegation(meth)
      file, line = meth.source_location
      return unless file && File.file?(file) && in_app?(meth)
      call = find(file) { |n| n.is_a?(Prism::CallNode) && n.name == :delegate && (n.location.start_line..n.location.end_line).cover?(line) } or return
      names = call.arguments.arguments
      opts = names.last.is_a?(Prism::KeywordHashNode) ? names.last.elements.to_h { |e| [e.key.unescaped.to_sym, e.value] } : {}
      return unless opts[:to].is_a?(Prism::SymbolNode) && (opts.keys - %i[to allow_nil]).empty?
      return unless names.grep(Prism::SymbolNode).any? { |x| x.unescaped.to_sym == meth.name }
      { to: opts[:to].unescaped.to_sym, allow_nil: opts[:allow_nil].is_a?(Prism::TrueNode) }
    end

    def signed_key = app.key_generator.generate_key(config.action_dispatch.signed_cookie_salt).unpack1("H*")

    def in_app?(meth) = meth.source_location&.first.to_s.start_with?(Rails.root.join("app").to_s, Rails.root.join("lib").to_s)

    def view_for(controller)
      c = controller.new
      c.request = ActionDispatch::TestRequest.create("HTTP_HOST" => "borhost.test", "rack.url_scheme" => "http", "SERVER_PORT" => "80")
      c.response = ActionDispatch::Response.new
      seen = @csrf = []
      c.define_singleton_method(:form_authenticity_token) { |form_options: {}| seen << form_options; "borcsrf#{seen.size - 1}z" }
      c.define_singleton_method(:protect_against_forgery?) { true }
      v = c.view_context
      v.define_singleton_method(:protect_against_forgery?) { true }
      v.define_singleton_method(:form_authenticity_token) { |form_options: {}| c.send(:form_authenticity_token, form_options: form_options) }
      v
    end

    def csrf_log = @csrf

    def cookie_key = app.key_generator.generate_key(config.action_dispatch.authenticated_encrypted_cookie_salt, 32).unpack1("H*")
    def session_name = config.session_options.fetch(:key)

    # Default headers, minus the per-request ones the runtime writes.
    def default_headers
      h = config.action_dispatch.default_headers.to_h.transform_keys(&:downcase)
      h["strict-transport-security"] = "max-age=63072000; includeSubDomains" if config.force_ssl
      h.map { |k, v| "#{k}: #{v}\r\n" }.join
    end
  end
end
