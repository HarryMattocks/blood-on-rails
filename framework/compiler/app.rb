require "prism"

module Bor
  # Code the compiler does not cover. Always names the place in the app.
  class Unsupported < StandardError
    attr_accessor :at
    def initialize(msg, at = nil) = (super(msg); @at = at)
  end

  # One address. `segs` are words, ":id" or, for "(:locale)", "?locale"; `needs` are patterns a part must match.
  Route = Struct.new(:verb, :segs, :controller, :action, :name, :needs, :defaults, :format, keyword_init: true) do
    def to_s = "#{verb} /#{segs.join("/")}"
  end
  Column = Struct.new(:name, :type, :null, :default)
  Def = Struct.new(:node, :file, :owner)
  View = Struct.new(:path, :format, :kind, :ast, :file)

  # The app, started once at build time and asked what it is: by then concerns, macros and gems have all had their say.
  # Nothing here runs again when the app serves.
  class App
    attr_reader :dir, :routes, :tables, :views

    def initialize(dir)
      @dir = File.expand_path(dir)
      Dir.chdir(@dir)
      ENV["SECRET_KEY_BASE_DUMMY"] ||= "1" unless ENV["SECRET_KEY_BASE"]
      ENV["RAILS_ENV"] ||= "production"
      require File.join(@dir, "config/environment")
      Rails.application.eager_load!
      require "action_view"
      @files, @defs = {}, {}
      @tables = Schema.read(path("db/schema.rb")).tables
      @routes = Rails.application.routes.routes.filter_map { route(_1) }
      @views = {}
      if defined?(Turbo::Engine) && File.exist?(f = Turbo::Engine.root.join("app/views/layouts/turbo_rails/frame.html.erb").to_s) then @views[["layouts/turbo_rails/frame", "html"]] = f end
      Dir[path("app/views/**/*.{erb,jbuilder}")].each { |f| m = f.delete_prefix(path("app/views/")).match(/\A(.+?)\.(\w+)\.(erb|jbuilder)\z/) and @views[[m[1], m[2]]] = f }
    end

    def path(*p) = File.join(@dir, *p)
    def rel(f) = f.to_s.delete_prefix(@dir + "/")
    def config = Rails.application.config
    def adapter = ActiveRecord::Base.connection_db_config.adapter.to_s.then { |a| a.start_with?("sqlite") ? :sqlite : a.match?(/postg/) ? :pg : raise(Unsupported.new("the database #{a}")) }
    def https? = !!(config.assume_ssl || config.force_ssl)
    def hsts? = !!config.force_ssl
    # Plain HTTP is answered with a redirect, which is Rails' to write.
    def redirects_http? = config.force_ssl && !config.assume_ssl
    def session_name = Rails.application.config.session_options[:key].to_s
    def cookie_sessions? = Rails.application.middleware.any? { _1.name == "ActionDispatch::Session::CookieStore" }
    def default_headers = (config.action_dispatch.default_headers || {}).to_h

    # What stands before every page in a plain Rails app. The compiled server does the work of each of these.
    PLAIN = %w[ActionDispatch::HostAuthorization ActionDispatch::AssumeSSL ActionDispatch::SSL Rack::Sendfile ActionDispatch::Static ActionDispatch::Executor ActiveSupport::Cache::Strategy::LocalCache
      Rack::Runtime Rack::MethodOverride ActionDispatch::RequestId ActionDispatch::RemoteIp Rails::Rack::SilenceRequest Rails::Rack::Logger ActionDispatch::ShowExceptions ActionDispatch::DebugExceptions
      ActionDispatch::Callbacks ActionDispatch::Cookies ActionDispatch::Session::CookieStore ActionDispatch::Flash ActionDispatch::ContentSecurityPolicy::Middleware ActionDispatch::PermissionsPolicy::Middleware
      Rack::Head Rack::ConditionalGet Rack::ETag Rack::TempfileReaper ActionDispatch::Reloader ActiveRecord::Migration::CheckPending Propshaft::Server Propshaft::QuietAssets]
    # Why no page of this app may be answered by compiled code, or nil. A middleware of the app's own may guard its pages,
    # and a page that went round it would be a hole, not a speed-up.
    def guarded
      own = Rails.application.middleware.map(&:name) - PLAIN
      return "the app's own middleware (#{own.join(", ")})" if own.any?
      return "config.hosts" if config.hosts.any?
      return "a content security policy" if config.content_security_policy
      return "a permissions policy" if config.permissions_policy
      return "sessions that are not in the cookie" unless cookie_sessions?
      d = config.action_dispatch
      # The front makes the cookie keys itself, the way Rails has since 7.0.
      plain = d.signed_cookie_salt == "signed cookie" && d.authenticated_encrypted_cookie_salt == "authenticated encrypted cookie" && d.signed_cookie_digest.nil? && d.use_authenticated_cookie_encryption &&
        d.cookies_serializer.to_s == "json" && ActiveSupport::KeyGenerator.hash_digest_class == OpenSSL::Digest::SHA256 && d.cookies_rotations.then { _1.signed.empty? && _1.encrypted.empty? }
      return "its own way of signing cookies" unless plain
      # What the compiled server fixes at build time must not come from the environment it is built in.
      files = ["config/application.rb", "config/environments/#{Rails.env}.rb", *Dir["config/initializers/*.rb"]]
      moving = files.flat_map { |f| File.exist?(path(f)) ? File.readlines(path(f)) : [] }.find { |l| l !~ /^\s*#/ && l.match?(/force_ssl|assume_ssl|session_store|default_headers|ssl_options/) && l.include?("ENV") }
      return "a setting read from the environment (#{moving.strip[0, 60]})" if moving
      return "a time zone other than UTC (#{config.time_zone})" unless [nil, "UTC", "Etc/UTC"].include?(config.time_zone)
      return "a language other than English (#{I18n.default_locale})" unless I18n.default_locale == :en
      words = { "errors.format" => "%{attribute} %{message}", "errors.messages.blank" => "can't be blank", "errors.messages.required" => "must exist", "errors.messages.taken" => "has already been taken",
                "errors.messages.inclusion" => "is not included in the list", "date.month_names" => [nil, *Date::MONTHNAMES.compact], "helpers.submit.create" => "Create %{model}", "helpers.submit.update" => "Update %{model}" }
      own = words.find { |k, v| I18n.t(k, raise: true) != v rescue true }
      return "its own wording of #{own[0]}" if own
      return "a relative_url_root" if config.relative_url_root.present?
      "engines mounted in the routes" if false
    end

    # ---------- classes ----------

    def const(name, from = nil)
      from = from.is_a?(String) ? Object.const_get(from) : from
      scopes = from ? from.name.to_s.split("::").then { |p| p.size.downto(1).map { |n| Object.const_get(p.first(n).join("::")) } } : []
      (scopes + [Object]).each { |s| return s.const_get(name) if s.const_defined?(name, s != Object ? true : true) }
      nil
    rescue NameError
      nil
    end
    # Whether a constant's value may differ between the machine that builds and the one that serves: then it is not fixed
    # in the compiled code. Follows the constants it is made from.
    OUTSIDE = /\bENV\b|credentials|Rails\.(application|configuration|root|env|cache)|\bconfig\b|Time\.|Date\.|Random|SecureRandom|rand\b|Socket|File\.|IO\.|Dir\b|Process|`/
    def varies?(name, from, seen = [])
      owner = from.is_a?(Module) ? from : Object
      return false if seen.include?([owner, name])
      seen << [owner, name]
      file, line = (owner.const_source_location(name) rescue nil)
      return true if file.nil? || line.to_i.zero? || !File.exist?(file)
      nodes(file)
      @consts ||= {}
      @consts[file] ||= (l = []; w = ->(n) { l << n if n.is_a?(Prism::ConstantWriteNode); n.compact_child_nodes.each(&w) }; w[Prism.parse_file(file).value]; l)
      node = @consts[file].find { _1.location.start_line == line && _1.name.to_s == name.to_s } or return true
      return true if OUTSIDE.match?(node.value.slice)
      used = []
      w = ->(n) { used << n.name if n.is_a?(Prism::ConstantReadNode); n.compact_child_nodes.each(&w) }
      w[node.value]
      used.any? { |u| c = const(u.to_s, from); !c.is_a?(Module) && !c.nil? && varies?(u, from, seen) }
    end
    def model?(c) = c.is_a?(Class) && c < ActiveRecord::Base && !c.abstract_class?
    def model(name) = Object.const_get(name)
    def table(c) = model(c).table_name
    def columns(c) = @tables[table(c)] || raise(Unsupported.new("#{c} has no table in db/schema.rb"))
    def enum(c, col) = model(c).defined_enums[col.to_s]
    def reflection(c, name) = model(c).reflect_on_association(name.to_sym)

    # The source of a method, wherever it was written. Nil for one the framework brings, or one made without source.
    def find_def(c, name, singleton: false)
      c = Object.const_get(c) if c.is_a?(String)
      @defs[[c, name, singleton]] ||= begin
        m = singleton ? c.method(name).unbind : c.instance_method(name)
        file, line = m.source_location
        file && !framework?(file) && (node = nodes(file)[[name, line]]) ? Def.new(node, rel(file), m.owner) : :none
      rescue NameError
        :none
      end
      r = @defs[[c, name, singleton]]
      r == :none ? nil : r
    end
    FRAMEWORK = %r{/gems/(action|active|rail)[a-z]*-\d}
    def framework?(file) = FRAMEWORK.match?(file) || file.start_with?("<", "(eval")
    # Every method and lambda of a file, by name and line.
    def nodes(file)
      @files[file] ||= begin
        found = {}
        walk = ->(n) {
          found[[n.name, n.location.start_line]] = n if n.is_a?(Prism::DefNode)
          (found[[:lambda, n.location.start_line]] ||= []) << n if n.is_a?(Prism::LambdaNode) || n.is_a?(Prism::BlockNode)
          n.compact_child_nodes.each(&walk)
        }
        walk[Prism.parse_file(file).value]
        found
      end
    end
    # The plain calls in a class's own body, for the few macros that leave no trace to ask about.
    def macros(c, name)
      file, line = Object.const_source_location(c.to_s)
      return [] unless file && File.exist?(file)
      nodes(file)
      (@bodies ||= {})[file] ||= (l = []; w = ->(n) { l << n if n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode); n.compact_child_nodes.each(&w) }; w[Prism.parse_file(file).value]; l)
      k = @bodies[file].find { _1.location.start_line == line } or return []
      (k.body&.body || []).select { _1.is_a?(Prism::CallNode) && _1.receiver.nil? && _1.name == name }
    end
    def lambda_node(proc)
      file, line = proc.source_location
      list = (nodes(file)[[:lambda, line]] if file && File.exist?(file)) || []
      raise Unsupported.new("a block whose source is not to be found", "#{rel(file)}:#{line}") if list.empty?
      raise Unsupported.new("two blocks on one line", "#{rel(file)}:#{line}") if list.size > 1 && list.map { _1.parameters&.slice }.uniq.size == list.size && proc.arity.zero? && list.none? { _1.parameters.nil? }
      [list.size > 1 ? (list.find { (_1.parameters&.parameters&.requireds&.size || 0) == proc.arity.abs } || list.first) : list.first, rel(file)]
    end

    # What runs around an action, in order: [:before, :set_article or a block].
    def callbacks(controller, action)
      probe = Struct.new(:action_name, :raise_on_missing_callback_actions).new(action.to_s, false)
      controller._process_action_callbacks.filter_map do |c|
        conds = c.instance_variable_get(:@if).map { [_1, true] } + c.instance_variable_get(:@unless).map { [_1, false] }
        left = []
        runs = conds.all? do |cond, want|
          if cond.is_a?(AbstractController::Callbacks::ActionFilter) then cond.match?(probe) == want
          else left << [cond, want]; true end
        end
        [c.kind, c.filter, left] if runs
      end
    end

    def view(name, format)
      f = @views[[name, format]] or return nil
      f = @views[[name, format]] = read_view(name, format, f) if f.is_a?(String)
      f
    end
    def view_names(name) = @views.keys.select { _1[0] == name }.map(&:last)

    private

    def route(r)
      return nil if r.internal
      c, a = r.defaults[:controller], r.defaults[:action]
      return nil unless c && a && r.app.respond_to?(:dispatcher?) && r.app.dispatcher?
      spec = r.path.spec.to_s
      format = spec.end_with?("(.:format)") ? true : nil
      spec = spec.delete_suffix("(.:format)")
      segs = spec.split("/").reject(&:empty?)
      if (i = spec.index("(/:"))
        name = spec[/\(\/:(\w+)\)/, 1]
        segs = ["?#{name}"] + spec.sub("(/:#{name})", "").split("/").reject(&:empty?) if i.zero?
      end
      Route.new(verb: r.verb, segs:, controller: c, action: a, name: r.name, needs: r.path.requirements.dup, defaults: r.defaults.except(:controller, :action), format:)
    end

    def read_view(path, format, file)
      src = File.read(file)
      src = Erb.new(src).src if file.end_with?(".erb")
      r = Prism.parse(src)
      wrong = r.errors.reject { _1.type == :invalid_yield } # a layout may yield
      raise Unsupported.new(wrong.first.message, "#{rel(file)}:#{wrong.first.location.start_line}") if wrong.any?
      View.new(path, format, file.end_with?(".erb") ? :erb : :jbuilder, r.value.statements, rel(file))
    end
  end

  # db/schema.rb is Ruby, so it is run. A build has no database to ask.
  class Schema
    attr_reader :tables
    def initialize = @tables = {}
    def self.read(file) = new.tap { |s| s.instance_eval(File.read(file).sub(/\A.*?ActiveRecord::Schema.*? do\n/m, "").sub(/end\s*\z/, ""), file) }
    def create_table(name, id: true, primary_key: "id", **)
      t = Table.new
      t.columns << Column.new(primary_key, id == :uuid || id == :string ? :str : :int, false, nil) unless id == false
      yield t
      @tables[name.to_s] = t.columns
    end
    def method_missing(*, **) = nil
    class Table
      attr_reader :columns
      def initialize = @columns = []
      TYPES = { string: :str, text: :str, integer: :int, bigint: :int, boolean: :bool, float: :float, datetime: :time, decimal: :decimal, date: :date, uuid: :str }
      # A type that is not known only matters when its column is used.
      def method_missing(type, *names, null: true, default: nil, **)
        return if %i[index check_constraint].include?(type)
        names.each { |n| @columns << Column.new(n.to_s, TYPES[type] || type, null, default) }
      end
    end
  end

  require "erubi"
  # The template language, as Action View compiles it: text, expressions and blocks become three plain calls.
  class Erb < Erubi::Engine
    BLOCK = /((\s|\))do|\{)(\s*\|[^|]*\|)?\s*\Z/
    def initialize(src) = super(src, trim: true, preamble: "", postamble: "", bufvar: "__b", freeze: false)
    private
    def add_text(text) = (@src << "__t(#{text.inspect});#{"\n" * text.count("\n")}" unless text.empty?)
    def add_expression(ind, code)
      word = ind == "==" ? "__r" : "__e"
      @src << (BLOCK.match?(code) ? "#{word} #{code}\n" : "#{word}((#{code}\n));")
    end
    def add_code(code) = (@src << code; @src << ";" unless code.end_with?("\n"))
    def add_postamble(_) = nil
  end
end
