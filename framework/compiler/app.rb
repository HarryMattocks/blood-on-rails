require "prism"

module Bor
  # The app's files do not change while it is compiled: each is asked for once.
  THERE, LINES = {}, {}
  def self.there?(file) = THERE.fetch(file.to_s) { |f| THERE[f] = File.file?(f) }
  def self.lines_of(file) = LINES[file.to_s] ||= File.readlines(file)

  # Code the compiler does not cover. Always names the place in the app.
  class Unsupported < StandardError
    attr_accessor :at
    # It says itself what and where: the way there, thousands of calls deep, is not written down each time.
    def initialize(msg, at = nil)
      super(msg)
      @at = at
      set_backtrace([]) unless ENV["BOR_FAULTS"]
    end
  end

  # One address. `segs` are words, ":id" or, for "(:locale)", "?locale"; `needs` are patterns a part must match.
  Route = Struct.new(:verb, :segs, :controller, :action, :name, :needs, :defaults, :format, :shapes, :journey, keyword_init: true) do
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
      # The helper that asks the app at the server's start (start.rb) has the real secret, or none is to be had.
      ENV["SECRET_KEY_BASE_DUMMY"] ||= "1" unless ENV["SECRET_KEY_BASE"] || ENV["BOR_SERVING"]
      ENV["RAILS_ENV"] ||= "production"
      require File.join(@dir, "config/environment")
      Rails.application.eager_load!
      require "action_view"
      @files, @defs = {}, {}
      @tables = Schema.read(path("db/schema.rb")).tables
      @routes = Rails.application.routes.routes.filter_map { route(_1) }
      @views = {}
      if defined?(Turbo::Engine) && Bor.there?(f = Turbo::Engine.root.join("app/views/layouts/turbo_rails/frame.html.erb").to_s) then @views[["layouts/turbo_rails/frame", "html"]] = f end
      Dir[path("app/views/**/*.{erb,jbuilder}")].each { |f| m = f.delete_prefix(path("app/views/")).match(/\A(.+?)\.(\w+)\.(erb|jbuilder)\z/) and @views[[m[1], m[2]]] = f }
      # A template with no handler of its own (service_worker.js) is Rails' raw one: its text as it stands. One of
      # another handler (haml, builder) is there too, so no page takes itself for one without a template.
      Dir[path("app/views/**/*")].each do |f|
        next unless File.file?(f) && !f.end_with?(".erb", ".jbuilder")
        r = f.delete_prefix(path("app/views/"))
        if (m = r.match(/\A(.+?)\.(\w+)\z/)) && Mime::EXTENSION_LOOKUP.key?(m[2]) then @views[[m[1], m[2]]] ||= [:raw, f]
        elsif (m = r.match(/\A(.+?)\.(\w+)\.(\w+)\z/)) then @views[[m[1], m[2]]] ||= [:other, f]
        end
      end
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
    # Why no page of this app may be answered by compiled code, or nil. The app's own middleware, its host rules and its
    # policies are compiled around the pages (middleware.rb); what is asked here is asked again when the server starts.
    # The options of the session cookie beside its name. A store of another kind has its own (dbsessions.rb).
    def own_session_options = config.session_options.to_h.except(:key)
    def guarded
      return "sessions that are not in the cookie" unless cookie_sessions?
      # The session cookie is written as Rails writes it with no options of the app's own: for the whole site, not
      # for scripts, SameSite=Lax, and Secure where the site is HTTPS only. What says the same in other words may stay.
      own = own_session_options
      own.delete(:cookie_only) if own[:cookie_only] == true
      own.delete(:secure) if own[:secure] == true && config.force_ssl
      own.delete(:path) if own[:path] == "/"
      own.delete(:httponly) if own[:httponly] == true
      own.delete(:same_site) if own[:same_site].to_s == "lax"
      return "a session cookie with options of its own (#{own.keys.join(", ")})" if own.any?
      return "cookies whose SameSite is not Lax" unless config.action_dispatch.cookies_same_site_protection.to_s == "lax"
      # The compiled server writes the Strict-Transport-Security header of new Rails apps, and marks cookies secure.
      return "its own ssl_options" if config.force_ssl && (config.ssl_options.to_h[:secure_cookies] == false ||
        ActionDispatch::SSL.new(nil, **config.ssl_options.to_h.slice(:hsts)).instance_variable_get(:@hsts_header) != "max-age=63072000; includeSubDomains")
      d = config.action_dispatch
      # The keys are asked of the app at each start (Facts::Asks.cookie_key), so its salts and how its key generator
      # derives do not matter here; what the compiled code has only one way of is the signing (HMAC-SHA1), the
      # sealing (AES-256-GCM) and the writing (JSON). A cookie under a rotated key is Rails' to read (Rt.cookie_signed).
      plain = d.signed_cookie_digest.nil? && d.use_authenticated_cookie_encryption && d.cookies_serializer.to_s == "json" && [nil, "aes-256-gcm"].include?(d.encrypted_cookie_cipher)
      return "its own way of signing cookies" unless plain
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

    # `return { a: 1 } unless ready` and what follows is one hash or the other. Read as that choice, the keys of both
    # stay known, where a method that is left early gives a hash nobody knows the keys of.
    CHOICE = { Prism::IfNode => "if a\n1\nelse\n2\nend", Prism::UnlessNode => "unless a\n1\nelse\n2\nend" }.freeze
    def self.either_or(d)
      all = d.body.is_a?(Prism::StatementsNode) ? d.body.body : []
      early = lambda do |x|
        (x.is_a?(Prism::UnlessNode) ? x.else_clause : x.is_a?(Prism::IfNode) ? x.subsequent : true).nil? && x.statements&.body&.size == 1 && (r = x.statements.body[0]).is_a?(Prism::ReturnNode) &&
          r.arguments&.arguments&.size == 1 && r.arguments.arguments[0].is_a?(Prism::HashNode) && r.arguments.arguments[0]
      end
      i = all[0...-1].to_a.index { early[_1] } or return d
      guard, rest = all[i], all[(i + 1)..]
      # The rest may itself be left early in the same way.
      rest = either_or(d.copy(body: d.body.copy(body: rest))).body.body
      shape = Prism.parse(CHOICE[guard.class]).value.statements.body[0]
      other = guard.is_a?(Prism::IfNode) ? shape.subsequent : shape.else_clause
      other = other.copy(statements: other.statements.copy(body: rest, location: rest[0].location), location: rest[0].location)
      choice = shape.copy(predicate: guard.predicate, statements: shape.statements.copy(body: [early[guard]], location: guard.location), location: guard.location, **(guard.is_a?(Prism::IfNode) ? { subsequent: other } : { else_clause: other }))
      d.copy(body: d.body.copy(body: [*all[0...i], choice]))
    end

    # The name of a module, also of one with a `name` of its own.
    def self.name_of(m) = Module.instance_method(:name).bind_call(m)
    def const(name, from = nil)
      from = from.is_a?(String) ? Object.const_get(from) : from
      scopes = from ? App.name_of(from).to_s.split("::").then { |p| p.size.downto(1).map { |n| Object.const_get(p.first(n).join("::")) } } : []
      (scopes + [Object]).each { |s| return s.const_get(name) if s.const_defined?(name, s != Object ? true : true) }
      nil
    rescue NameError
      nil
    end
    # Whether a constant's value may differ between the machine that builds and the one that serves: then it is not fixed
    # in the compiled code. Follows the constants it is made from.
    OUTSIDE = /\bENV\b|credentials|Rails\.(application|configuration|root|env|cache)|\bconfig\b|Time\.(?!utc\(|at\(|gm\()|Date\.(?!new\(|civil\()|Random|SecureRandom|rand\b|Socket|File\.|IO\.|Dir\b|Process|`/
    def varies?(name, from, seen = nil)
      if seen.nil?
        return (@varies ||= {}).fetch([from, name]) { |k| @varies[k] = varies?(name, from, []) }
      end
      owner = from.is_a?(Module) ? from : Object
      return false if seen.include?([owner, name])
      seen << [owner, name]
      file, line = (owner.const_source_location(name) rescue nil)
      return true if file.nil? || line.to_i.zero? || !Bor.there?(file)
      nodes(file)
      @consts ||= {}
      @consts[file] ||= (l = []; w = ->(n) { l << n if n.is_a?(Prism::ConstantWriteNode) || (n.is_a?(Prism::CallNode) && n.name == :const_set && n.arguments&.arguments&.size == 2); n.compact_child_nodes.each(&w) }; w[Prism.parse_file(file).value]; l)
      node = @consts[file].find { |x| x.location.start_line == line && (x.is_a?(Prism::CallNode) ? x.arguments.arguments[0].then { _1.is_a?(Prism::SymbolNode) && _1.unescaped == name.to_s } : x.name.to_s == name.to_s) } or return true
      node = Prism::CallNode === node ? Struct.new(:value).new(node.arguments.arguments[1]) : node
      return true if OUTSIDE.match?(node.value.slice)
      used = []
      w = ->(n) { used << n.name if n.is_a?(Prism::ConstantReadNode); n.compact_child_nodes.each(&w) }
      w[node.value]
      used.any? { |u| c = const(u.to_s, from); !c.is_a?(Module) && !c.nil? && varies?(u, from, seen) }
    end
    # The module or class whose names code at this place sees first.
    def module_at((file, line))
      return unless file && Bor.there?(file)
      found = nil
      walk = lambda do |n, outer|
        if (n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode)) && n.location.start_line <= line && n.location.end_line >= line
          m = const([outer, n.constant_path.slice].compact.join("::"), nil) || const(n.constant_path.slice, nil)
          (found = m; outer = m.name) if m.is_a?(Module)
        end
        n.compact_child_nodes.each { walk[_1, outer] }
      end
      walk[tree(file), nil]
      found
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
    # Rails as gems (actionpack-8.1.2/), or taken from git, each of its gems a directory of rails-<commit>/.
    FRAMEWORK = %r{/gems/(?:(action|active|rail)[a-z]*-\d|rails-\h+/(action|active|rail)[a-z]*/)}
    def framework?(file) = FRAMEWORK.match?(file) || file.start_with?("<", "(eval")
    # Every method and lambda of a file, by name and line.
    def nodes(file)
      @files[file] ||= begin
        found = {}
        walk = ->(n) {
          found[[n.name, n.location.start_line]] = App.either_or(n) if n.is_a?(Prism::DefNode)
          (found[[:lambda, n.location.start_line]] ||= []) << n if n.is_a?(Prism::LambdaNode) || n.is_a?(Prism::BlockNode)
          n.compact_child_nodes.each(&walk)
        }
        walk[Prism.parse_file(file).value]
        found
      end
    end
    # The plain calls in a class's own body, and in the `included do` of the concerns it takes in, for the few macros
    # that leave no trace to ask about. The class itself comes first, then its concerns, then its parents.
    def macros(c, name)
      k = (Object.const_get(c.to_s) rescue nil) or return []
      ((@macros ||= {})[k] ||= k.ancestors.take_while { !_1.equal?(Object) }.flat_map { |m| m.name ? own_calls(m) : [] }).select { _1.name == name }
    end
    # Which word of which enum a method is named for: published? of `enum :status`, review_published? where it has a prefix.
    def enum_word(c, name)
      ((@enum_words ||= {})[c.to_s] ||= begin
        said = macros(c, :enum).to_h do |x|
          o = x.arguments.arguments.last
          named = o.is_a?(Prism::KeywordHashNode) ? o.elements.select { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }.to_h { [_1.key.unescaped.delete_prefix("_").to_sym, _1.value] } : {}
          e = x.arguments.arguments[0].respond_to?(:unescaped) ? x.arguments.arguments[0].unescaped : named.keys[0].to_s
          part = ->(v) { v.nil? || v.is_a?(Prism::FalseNode) || v.is_a?(Prism::NilNode) ? nil : v.is_a?(Prism::TrueNode) ? e : v.respond_to?(:unescaped) ? v.unescaped : :unknown }
          [e, [part[named[:prefix]], part[named[:suffix]]]]
        end
        model(c).defined_enums.flat_map do |e, words|
          pre, post = said[e] || [nil, nil]
          next [] if [pre, post].include?(:unknown)
          words.map { |w, i| [[pre, w, post].compact.join("_"), [e, i]] }
        end.to_h
      end)[name.to_s]
    end
    # The file a macro stands in.
    def macro_file(node) = @macro_files[node]
    def own_calls(m)
      file, line = Object.const_source_location(m.name)
      return [] unless file && Bor.there?(file) && !framework?(file)
      @macro_files ||= {}.compare_by_identity
      (@bodies ||= {})[file] ||= (l = []; w = ->(n) { l << n if n.is_a?(Prism::ClassNode) || n.is_a?(Prism::ModuleNode); n.compact_child_nodes.each(&w) }; w[Prism.parse_file(file).value]; l)
      # A class opened in more than one place.
      k = @bodies[file].find { _1.location.start_line == line } or return []
      body = k.body.is_a?(Prism::StatementsNode) ? k.body.body : k.body.respond_to?(:statements) ? k.body.statements&.body || [] : []
      calls = body.grep(Prism::CallNode).select { _1.receiver.nil? }
      calls = calls.select { _1.name == :included && _1.block.is_a?(Prism::BlockNode) }.flat_map { _1.block.body&.body || [] }.grep(Prism::CallNode).select { _1.receiver.nil? } unless m.is_a?(Class)
      calls.each { @macro_files[_1] = rel(file) }
    end
    def lambda_node(proc)
      file, line = proc.source_location
      list = (nodes(file)[[:lambda, line]] if file && Bor.there?(file)) || []
      raise Unsupported.new("a block whose source is not to be found", "#{rel(file)}:#{line}") if list.empty?
      # Two blocks on one line (a callback and its `if:`): Ruby knows where each one's body stands.
      if list.size > 1 && defined?(RubyVM::InstructionSequence) && (at = (RubyVM::InstructionSequence.of(proc)&.to_a&.dig(4, :code_location) rescue nil))
        around = list.select do |x|
          l = x.location
          (l.start_line < at[0] || (l.start_line == at[0] && l.start_column <= at[1])) && (l.end_line > at[2] || (l.end_line == at[2] && l.end_column >= at[3]))
        end
        return [around.min_by { _1.location.length }, rel(file)] if around.any?
      end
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
      f = @views[[name, format]] = read_view(name, format, f) if f.is_a?(String) || f.is_a?(Array)
      f
    end
    def view_names(name) = @views.keys.select { _1[0] == name }.map(&:last)

    private

    def read_view(path, format, file)
      if file.is_a?(Array)
        kind, file = file
        raise Unsupported.new("a template of a handler this program does not read", rel(file)) unless kind == :raw
        # Raw: the text, with nothing in it taken for ERB.
        src = Erb.new(File.read(file).gsub("<%", "<%%"), plain: true).src
        r = Prism.parse(src)
        raise Unsupported.new("a raw template that cannot be read", rel(file)) if r.errors.any?
        return View.new(path, format, :erb, r.value.statements, rel(file))
      end
      src = File.read(file)
      src = Erb.new(src, plain: ActionView::Template::Handlers::ERB.escape_ignore_list.include?(Mime[format].to_s)).src if file.end_with?(".erb")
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
      TYPES = { string: :str, text: :str, integer: :int, bigint: :int, boolean: :bool, float: :float, datetime: :time, decimal: :decimal, date: :date, uuid: :str, json: :json, jsonb: :json }
      # A type that is not known only matters when its column is used.
      def method_missing(type, *names, null: true, default: nil, array: false, **)
        return if %i[index check_constraint virtual].include?(type)
        t = TYPES[type] || type
        # A list column holds texts or whole numbers here; one of anything else is only counted.
        t = %i[str int].include?(t) ? [:arr, t] : :"list of #{t}" if array
        names.each { |n| @columns << Column.new(n.to_s, t, null, default) }
      end
    end
  end

  require "erubi"
  # The template language, as Action View compiles it: text, expressions and blocks become three plain calls.
  class Erb < Erubi::Engine
    BLOCK = /((\s|\))do|\{)(\s*\|[^|]*\|)?\s*\Z/
    # A template of plain text escapes nothing.
    def initialize(src, plain: false)
      @plain = plain
      super(src, trim: true, preamble: "", postamble: "", bufvar: "__b", freeze: false)
    end
    private
    def add_text(text) = (@src << "__t(#{text.inspect});#{"\n" * text.count("\n")}" unless text.empty?)
    def add_expression(ind, code)
      word = @plain || ind == "==" ? "__r" : "__e"
      @src << (BLOCK.match?(code) ? "#{word} #{code}\n" : "#{word}((#{code}\n));")
    end
    def add_code(code) = (@src << code; @src << ";" unless code.end_with?("\n"))
    def add_postamble(_) = nil
  end
end
