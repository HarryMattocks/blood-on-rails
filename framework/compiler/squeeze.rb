# frozen_string_literal: true
module Bor
  # Rack::Deflater (rack 3.2.9, lib/rack/deflater.rb) and Rack::Brotli (rack-brotli 2.0.0, lib/rack/brotli/deflater.rb),
  # with no options of their own: Deflater alone, Brotli alone, or Brotli somewhere inside Deflater. Both do the same
  # with their own encoding ("gzip", "br") to the answer that comes out of what stands inside them:
  #
  # - An answer with no body (1xx, 204, 304), one whose Cache-Control says no-transform, one that has a
  #   Content-Encoding other than identity, or one whose Content-Length is "0" is left alone.
  # - Otherwise the Vary header is given Accept-Encoding (its names parted anew by commas alone), unless it has it or "*".
  # - Of [its encoding, "identity"] the one the request's Accept-Encoding wants most is taken
  #   (Rack::Utils.select_best_encoding). Its own: the body is packed part by part with a flush after each (gzip by
  #   Zlib::GzipWriter at the default level, its time the answer's Last-Modified or now; Brotli at quality 5),
  #   Content-Encoding is set and Content-Length taken off. identity: nothing more. Neither: 406 with a text.
  #
  # The compiled server does this at each packer's own place on the way out (runtime/facts.blood, Mw.squeeze), with the
  # same libraries, on a body that is one part. What the request takes is settled as it comes in
  # (runtime/web.blood, squeeze_asked), so that a request neither can answer acceptably goes to Rails before anything
  # is done: Brotli, standing inside, has the first say, and where it packs Deflater finds the answer packed.
  module Squeeze
    NAMES = %w[Rack::Deflater Rack::Brotli].freeze
    def hand_squeeze(e)
      brotli = e.name == "Rack::Brotli"
      read!(brotli ? ::Rack::Brotli::Deflater : ::Rack::Deflater)
      shape = Facts::Asks.squeeze(@app, e.at)
      blocked("#{e.name} with options of its own (#{shape})", e.name) unless shape == "plain"
      facts.same(["squeeze", e.at], "the options of #{e.name}")
      packers = @app.stack.select { NAMES.include?(_1.name) }
      blocked("#{e.name}: more than one of it, or Rack::Deflater inside Rack::Brotli", e.name) unless packers.map(&:name).uniq.size == packers.size && packers.map(&:name) != %w[Rack::Brotli Rack::Deflater]
      # The outer of the two asks once what the request takes.
      asks = packers[0].at == e.at ? ["cx.rt.squeeze_asked(cx.mw.env(mut cx.rt, #{env_at("HTTP_ACCEPT_ENCODING")})?)?"] : []
      [*asks, :go, "cx.mw.squeeze(mut cx.rt, #{brotli ? 2 : 1})?"]
    end
    def main_for(main)
      bits = (Rails.application.middleware.any? { _1.name == "Rack::Deflater" } ? 1 : 0) | (Rails.application.middleware.any? { _1.name == "Rack::Brotli" } ? 2 : 0)
      bits.zero? ? super : super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.squeeze = #{bits}" }
    end
  end
  class Compiler
    prepend Squeeze
  end
  class Facts
    module Asks
      # "plain" for a packer as it comes, or what it was given of its own.
      def self.squeeze(app, at)
        x = Stack.of(app)[at]&.instance
        return "it cannot be found" unless x
        own = []
        own << "if" unless x.instance_variable_get(:@condition).nil?
        own << "include" unless x.instance_variable_get(:@compressible_types).nil?
        own << "sync" unless x.instance_variable_get(:@sync) == true
        own << "deflater" if x.instance_variable_defined?(:@deflater_options) && x.instance_variable_get(:@deflater_options) != { quality: 5 }
        own.empty? ? "plain" : own.join(", ")
      end
    end
  end
end
