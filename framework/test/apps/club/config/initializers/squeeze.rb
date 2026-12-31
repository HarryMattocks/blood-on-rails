# CLUB_SQUEEZE=1 packs the club's answers for a visitor who asks for it: gzip by Rack::Deflater, and Brotli by
# Rack::Brotli inside it. They stand after Rails' own middleware and before whatever the club adds at the end (Seen
# "inside"), so that something of the club's own stands inside them.
if ENV["CLUB_SQUEEZE"] == "1"
  require "rack/brotli"
  Rails.application.config.middleware.insert_after Rack::TempfileReaper, Rack::Deflater
  Rails.application.config.middleware.insert_after Rack::Deflater, Rack::Brotli
end
