require "digest"
require_relative "probe"

module Bor
  class CLI
    class Failure < StandardError; end

    def initialize(options) = @o = options

    # A plain `rails new`, plus bin/bor and a way to run the production build without HTTPS.
    def create(name = nil, *rails_options)
      raise Failure, "give the app a name: bor new my_app" unless name
      raise Failure, "#{name} already exists" if File.exist?(name)
      system("rails", "new", name, *rails_options) or raise Failure, "rails new failed"
      Dir.chdir(name) do
        File.write("bin/bor", "#!/usr/bin/env ruby\nexec File.join(ENV.fetch(\"BLOOD_ON_RAILS\", #{File.expand_path("../..", __dir__).inspect}), \"bin/bor\"), *ARGV\n")
        File.chmod(0o755, "bin/bor")
        local = File.read("config/environments/production.rb")
        local = local.sub("  config.assume_ssl = true", "  # LOCAL=1 tries the production build on this machine, without HTTPS.\n  config.assume_ssl = !ENV.key?(\"LOCAL\")")
        File.write("config/environments/production.rb", local.sub("  config.force_ssl = true", "  config.force_ssl = !ENV.key?(\"LOCAL\")"))
        File.write("AGENTS.md", AGENTS)
      end
    end

    AGENTS = <<~TEXT
      # Agents

      This is a normal Rails app. Write Rails; do not write Blood, and do not edit `tmp/bor`.

      - Develop with `bin/rails server`, as in any Rails app.
      - `bin/bor routes` shows which routes compile to Blood, and why the others stay on Rails.
      - `bin/bor verify` compares the compiled app with Rails. Run it after changing controllers, models or views.
      - `LOCAL=1 bin/bor server` runs the production build on this machine.
    TEXT

    def build
      boot
      b = Builder.new(@app, dir).compile
      report(b)
      raise Failure, "no route compiles yet, so there is nothing to build" if b.native.empty?
      puts "Compiling #{b.native.size} of #{b.results.size} routes to Blood. A release build takes a minute or two."
      b.write.build(dev: @o[:dev])
      File.write(File.join(dir, "stamp"), stamp)
      b
    end

    def routes
      boot
      report(Builder.new(@app, dir).compile)
    end

    def verify
      boot
      ready
      require_relative "verify"
      v = Verify.new(@app, Builder.new(@app, dir).compile, File.join(dir, "server")).run
      v.differences.first(20).each { |d| puts d }
      puts "#{v.same} answers identical to Rails, #{v.punted} handed to Rails, #{v.differences.size} different"
      puts "Handed over because: #{v.reasons.map { |r, n| "#{r} (#{n})" }.join(", ")}" if v.reasons.any?
      exit 1 if v.differences.any?
    end

    def server
      boot
      ready
      require_relative "server"
      Server.new(@app, File.join(dir, "server"), port: @o[:port], workers: @o[:workers], public: @o[:public], trace: @o[:trace]).run
    end

    private

    def ready
      current = File.join(dir, "stamp")
      build unless File.exist?(current) && File.read(current) == stamp && File.exist?(File.join(dir, "server"))
    end

    def dir = File.join(@root, "tmp/bor")

    def boot
      return if @app
      @root = Dir.pwd
      raise Failure, "no Rails app here (config/environment.rb is missing)" unless File.exist?("config/environment.rb")
      ENV["RAILS_ENV"] ||= "production"
      require_relative "app"
      @app = App.boot(@root)
      raise Failure, "Prism 1.0 or newer is needed; this app loads #{Prism::VERSION}. Add `gem \"prism\"` to its Gemfile." if Gem::Version.new(Prism::VERSION) < Gem::Version.new("1.0")
      require_relative "builder"
    end

    # Everything the compiled server was made from.
    def stamp
      files = Dir[*%w[app config lib public db/schema.rb Gemfile.lock].map { |x| File.join(@root, x, "**/*") }, File.join(@root, "db/schema.rb"), File.join(@root, "Gemfile.lock"), File.expand_path("../../{lib,runtime}/**/*", __dir__)]
      d = Digest::SHA256.new
      files.select { |f| File.file?(f) }.uniq.sort.each { |f| d << f << Digest::SHA256.file(f).digest }
      d << @app.https?.to_s << @app.default_headers << Rails.env << (@o[:dev] ? "dev" : "release")
      d.hexdigest
    end

    def report(b)
      inside, b_results = b.results.partition { |x| x.route.spec.start_with?("/rails/") || x.route.spec.end_with?("_historical_location(.:format)") }
      wide = b_results.map { |x| x.route.spec.delete_suffix("(.:format)").size }.max.to_i
      b_results.each do |x|
        puts format("%-7s %-6s %-#{wide}s  %s", x.source ? "native" : "rails", x.route.verb, x.route.spec.delete_suffix("(.:format)"), x.reason || (x.partial&.any? ? "except: #{x.partial.join("; ")}" : "")).rstrip
      end
      puts "rails   #{inside.size} routes of Rails' own, under /rails" if inside.any?
    end
  end
end
