require "json"
require "digest"
require "securerandom"

module Bor
  # What the compiled program takes from the place where the app is served, and what has to be there as it was at the
  # build. The compiler writes down every such thing it used and how to ask for it again. When the server starts, a
  # short-lived Ruby process with the server's own environment starts the app, asks again, and hands the answers to
  # the compiled program through a pipe. No value is ever written to a file or a log: a value may be a secret.
  #
  # A fact is asked for with a small list, such as ["const", "Shop::CURRENCY"] or ["ivar", 0, "Gate", "@secret"].
  # Its kind says what the compiled code takes: T text, N nothing, B true or false, I a whole number, F a float,
  # L a list of texts. A fact that `must` be as at the build (the order of the middleware, say) is kept as a digest
  # and checked by the helper; when one differs, the compiled routes stay off and one line says why.
  class Facts
    Fact = Struct.new(:ask, :kind, :must, :name, :shown)
    attr_reader :list, :id

    def initialize(app)
      @app, @list, @at = app, [], {}
      @id = SecureRandom.hex(8)
    end

    def self.kind(v)
      case v
      when String then "T"
      when nil then "N"
      when true, false then "B"
      when Integer then v.bit_length < 63 ? "I" : nil
      when Float then "F"
      when Array then v.all?(String) ? "L" : nil
      end
    end
    def self.digest(v) = Digest::SHA256.hexdigest(JSON.generate(v))[0, 24]

    # The place of a value the compiled code reads, or nil when it is of no kind the program can take.
    # With `kind` "O" it is a text or nothing, whichever it is where the app is served.
    def value(ask, name, kind = nil)
      return @at[ask] if @at.key?(ask)
      k = self.class.kind(Ask.new(@app).answer(ask)) or return nil
      if kind == "O" then %w[T N].include?(k) ? k = "O" : (return nil) end
      @list << Fact.new(ask, k, nil, name)
      @at[ask] = values.size - 1
    end
    # Something that has to be at the start as it is now.
    def same(ask, name)
      return if @at.key?(ask)
      v = Ask.new(@app).answer(ask)
      @list << Fact.new(ask, "M", self.class.digest(v), name, self.class.shown(ask, v))
      @at[ask] = true
    end
    def values = @list.reject { _1.kind == "M" }
    def kinds = values.map(&:kind).join
    def answer(ask) = Ask.new(@app).answer(ask)

    def to_json(*) = JSON.pretty_generate({ "id" => @id, "facts" => @list.map { |f| { "ask" => f.ask, "kind" => f.kind, "must" => f.must, "name" => f.name, "shown" => f.shown }.compact } })

    # What the helper writes to the pipe: every value in order, or why the compiled routes have to stay off.
    def self.reply(app, data)
      id = data["id"]
      out = +"".b
      n = 0
      ask = Ask.new(app)
      data["facts"].each do |f|
        v = ask.answer(f["ask"])
        if f["kind"] == "M"
          unless digest(v) == f["must"]
            # What it was and is, where that is the shape of something and nothing read from the credentials or ENV.
            seen = shown(f["ask"], v)
            return off(id, "#{f["name"]} is not as it was when the app was built#{" (built #{f["must"]} #{f["shown"]}, here #{digest(v)} #{seen})" if f["shown"] && seen}")
          end
          next
        end
        fits = kind(v) == f["kind"] || (f["kind"] == "O" && %w[T N].include?(kind(v)))
        return off(id, "#{f["name"]} was #{WORDS[f["kind"]]} when the app was built and is #{WORDS[kind(v)] || "something else"} now") unless fits
        n += 1
        out << wire(v)
      end
      "bor-facts #{id} #{n}\n".b << out
    end
    WORDS = { "O" => "a text or nothing", "T" => "a text", "N" => "nothing", "B" => "true or false", "I" => "a whole number", "F" => "a number", "L" => "a list of texts" }
    # A short printed form of what a fact that must stay was, for the few that are shapes and names of code: where it
    # differs at a start, the log says how. A text shows in full only where it names code; elsewhere it is its length.
    NAMES_CODE = %w[stack guarded cookie_ways sanitizer session_rows quiet_store gid_app sgid_shape signed_shape token_shape verifier_shape verifier_kind].freeze
    SHAPES = %w[ssl csp permissions hosts_set packages storage_shape storage_kinds stream_rule hidden file_hidden fragments_in app_zone].freeze
    def self.shown(ask, v)
      name = ask[0].to_s
      return nil unless NAMES_CODE.include?(name) || SHAPES.include?(name)
      text = NAMES_CODE.include?(name)
      put = lambda do |x|
        case x
        when Hash then "{#{x.map { |k, y| "#{put.(k)}: #{put.(y)}" }.join(", ")}}"
        # A pair whose first is the name of an option: that name in full.
        when Array then x.size == 2 && x[0].is_a?(String) && x[0].match?(/\A[a-z_]{1,40}\z/) ? "#{x[0]}: #{put.(x[1])}" : "[#{x.map { put.(_1) }.join(", ")}]"
        when String then text ? x.inspect : "text(#{x.bytesize})"
        when nil, true, false, Integer, Float, Symbol then x.inspect
        else x.class.name
        end
      end
      s = put.(v)
      s.size > 300 ? "#{s[0, 300]}..." : s
    end
    def self.off(id, why) = "bor-facts #{id} off #{why.gsub(/\s+/, " ")}\n".b
    def self.wire(v)
      case v
      when String then "T#{v.bytesize}\n".b << v.b << "\n"
      when nil then "N\n".b
      when true then "B1\n".b
      when false then "B0\n".b
      when Integer then "I#{v}\n".b
      when Float then "F#{[v].pack("G").unpack1("Q>")}\n".b
      when Array then "L#{v.size}\n".b << v.map { wire(_1) }.join.b
      end
    end

    # The answers. The same code runs at the build and in the helper at the start.
    class Ask
      def initialize(app) = @app = app
      def answer(ask) = send(:"ask_#{ask[0]}", *ask[1..])

      def ask_const(name) = Object.const_get(name)
      # An instance variable of the middleware at this place of the stack.
      def ask_ivar(at, cls, name)
        m = Stack.of(@app)[at]
        raise "the middleware at #{at} is not #{cls}" unless m && m.name == cls && m.instance
        m.instance.instance_variable_get(name)
      end
      def ask_stack = Stack.of(@app).map(&:name)
      def ask_guarded = @app.guarded
      def ask_conf(name)
        case name
        when "session" then @app.session_name
        when "https" then @app.https?
        when "hsts" then @app.hsts?
        when "redirect" then !!@app.redirects_http?
        when "defaults" then @app.default_headers.map { |k, v| "#{k.to_s.downcase}: #{v}\r\n" }.join
        end
      end
      # What ActionDispatch::SSL was given: only its plain form is compiled.
      def ask_ssl = plain(@app.config.ssl_options.to_h)
      # A setting as something that reads the same at every start: code in it is only "code".
      def plain(x)
        case x
        when Hash then x.map { |k, v| [k.to_s, plain(v)] }.sort_by(&:first)
        when Array then x.map { plain(_1) }
        when String, Symbol, Integer, Float, true, false, nil then x.is_a?(Symbol) ? x.to_s : x
        else x.respond_to?(:call) ? "code" : x.class.name
        end
      end
      # Any other fact: a middleware, a policy or a gem names its own in middleware.rb.
      def method_missing(name, *args)
        return super unless name.start_with?("ask_") && Asks.respond_to?(name.to_s.delete_prefix("ask_"))
        Asks.send(name.to_s.delete_prefix("ask_"), @app, *args)
      end
      def respond_to_missing?(name, all = false) = name.start_with?("ask_") || super
    end
    # More kinds of question, added where they are used.
    module Asks; end
  end

  # The app's middleware in order, each with the object Rails made of it.
  class Stack
    Entry = Struct.new(:at, :name, :klass, :args, :block, :instance)
    def self.of(app) = app.instance_variable_get(:@stack) || app.instance_variable_set(:@stack, read)
    def self.read
      at = Rails.application.app
      Rails.application.middleware.each_with_index.map do |m, i|
        klass = m.klass
        here = at
        # Rails wraps each one when somebody listens to "process_middleware.action_dispatch".
        here = here.instance_variable_get(:@middleware) if defined?(ActionDispatch::MiddlewareStack::InstrumentationProxy) && here.is_a?(ActionDispatch::MiddlewareStack::InstrumentationProxy)
        # Some leave no object of their own in the chain (ActionDispatch::Flash): then the next one stands here.
        # Not always a class: the local cache hands Rails an object that stands in the chain itself.
        # Rack::Brotli.new makes a Rack::Brotli::Deflater.
        found = (klass.is_a?(Module) ? here.instance_of?(klass) || here.class.name.to_s.start_with?("#{klass.name}::") : here.equal?(klass)) ? here : nil
        at = (here.instance_variable_get(:@app) if here.instance_variable_defined?(:@app)) if found
        Entry.new(i, m.name.to_s, klass, m.args, m.block, found)
      end
    end
  end

  class App
    def facts = @facts ||= Facts.new(self)
  end
end
