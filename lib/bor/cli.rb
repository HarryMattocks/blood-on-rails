require "digest"
require_relative "probe"

module Bor
  class CLI
    class Failure < StandardError; end

    def initialize(options) = @o = options

    def build
      boot
      b = Builder.new(@app, dir).compile
      report(b)
      puts "Compiling #{b.native.size} of #{b.results.size} routes to Blood. A release build takes a minute or two." if b.native.any?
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
      require_relative "builder"
    end

    # Everything the compiled server was made from.
    def stamp
      files = Dir[*%w[app config lib public db/schema.rb Gemfile.lock].map { |x| File.join(@root, x, "**/*") }, File.join(@root, "db/schema.rb"), File.join(@root, "Gemfile.lock"), File.expand_path("../../{lib,runtime}/**/*", __dir__)]
      d = Digest::SHA256.new
      files.select { |f| File.file?(f) }.uniq.sort.each { |f| d << f << Digest::SHA256.file(f).digest }
      d << Rails.env << (@o[:dev] ? "dev" : "release")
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
