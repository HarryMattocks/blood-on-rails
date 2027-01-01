module Bor
  # config.ru: what stands around the Rails app when a server runs it. `use X` is middleware outside all of Rails',
  # so it stands first in the stack here (Rack::Deflater: squeeze.rb); `require`, `require_relative`,
  # `run Rails.application` and `Rails.application.load_server` are what rails new writes. Anything else there is
  # code this program does not run: it stands in the stack as a middleware of its own, which nothing compiles.
  # config.ru must be the same where the app is served.
  module ConfigRu
    def self.conds = @conds || []
    def self.entries(app)
      file = File.join(app.dir, "config.ru")
      return [] unless File.file?(file)
      body = Prism.parse_file(file).value.statements.body
      body.each_with_index.filter_map do |n, i|
        next if n.is_a?(Prism::CallNode) && n.receiver.nil? && %i[require require_relative].include?(n.name)
        next if n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == :run && n.arguments&.arguments&.size == 1 && %w[Rails.application Rails.application.app].include?(n.arguments.arguments[0].slice)
        next if n.is_a?(Prism::CallNode) && n.slice == "Rails.application.load_server"
        at = "config.ru:#{n.location.start_line}"
        # `use X if ENV["..."] == "..."`: as the condition is where the app is built, and must be where it is served.
        if n.is_a?(Prism::IfNode) && !n.subsequent && n.statements&.body&.size == 1 && (u = n.statements.body[0]).is_a?(Prism::CallNode) && u.name == :use
          held = (eval(n.predicate.slice, TOPLEVEL_BINDING) rescue :error)
          if [true, false, nil].include?(held) || held.is_a?(String)
            (@conds ||= []) << n.predicate.slice
            next unless held
            n = u
          end
        end
        if n.is_a?(Prism::CallNode) && n.receiver.nil? && n.name == :use && (k = n.arguments&.arguments&.first) && (k.is_a?(Prism::ConstantReadNode) || k.is_a?(Prism::ConstantPathNode))
          klass = Object.const_get(k.slice.delete_prefix("::")) rescue nil
          next Stack::Entry.new(at, k.slice.delete_prefix("::"), klass, n.arguments.arguments[1..], n.block, nil)
        end
        Stack::Entry.new(at, "#{at} #{n.slice[0, 60]}", nil, [], nil, nil)
      end
    end
  end
  class App
    prepend(Module.new do
      def stack = @with_config_ru ||= [*ConfigRu.entries(self), *super]
    end)
  end
  module Squeeze
    prepend(Module.new do
      def hand_squeeze(e)
        return super unless e.at.is_a?(String)
        blocked("#{e.name} with options of its own, in config.ru", e.name) unless e.args.empty? && e.block.nil?
        facts.same(["config_ru"], "config.ru")
        ConfigRu.conds.each { facts.same(["config_ru_if", _1], "the condition #{_1} in config.ru") }
        read!(e.name == "Rack::Brotli" ? ::Rack::Brotli::Deflater : ::Rack::Deflater)
        packers = @app.stack.select { Squeeze::NAMES.include?(_1.name) }
        blocked("#{e.name}: more than one of it, or Rack::Deflater inside Rack::Brotli", e.name) unless packers.map(&:name).uniq.size == packers.size && packers.map(&:name) != %w[Rack::Brotli Rack::Deflater]
        asks = packers[0].at == e.at ? ["cx.rt.squeeze_asked(cx.mw.env(mut cx.rt, #{env_at("HTTP_ACCEPT_ENCODING")})?)?"] : []
        [*asks, :go, "cx.mw.squeeze(mut cx.rt, #{e.name == "Rack::Brotli" ? 2 : 1})?"]
      end
      def main_for(main)
        own = @app.stack.select { _1.at.is_a?(String) }.map(&:name)
        bits = (own.include?("Rack::Deflater") ? 1 : 0) | (own.include?("Rack::Brotli") ? 2 : 0)
        return super if bits.zero? || Rails.application.middleware.any? { Squeeze::NAMES.include?(_1.name) }
        super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.squeeze = #{bits}" }
      end
    end)
  end
  class Facts
    module Asks
      def self.config_ru(app) = (File.read(File.join(app.dir, "config.ru")) rescue nil)
      def self.config_ru_if(_app, cond) = (eval(cond, TOPLEVEL_BINDING) ? true : false)
    end
  end
end
