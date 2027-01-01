# This file is used by Rack-based servers to start the application.

require_relative "config/environment"

# CLUB_RU=deflater: answers packed around the whole app, as Rack::Deflater in config.ru packs them.
use Rack::Deflater if ENV["CLUB_RU"] == "deflater"

run Rails.application
Rails.application.load_server
