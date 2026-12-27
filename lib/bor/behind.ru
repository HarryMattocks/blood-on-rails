require_relative "behind"
run Bor::Behind.new(Rack::Builder.parse_file(ENV.fetch("BOR_CONFIG_RU")))
