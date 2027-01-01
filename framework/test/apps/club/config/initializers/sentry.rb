# Where a house reports to Sentry (CLUB_SENTRY=1): nothing is sent from here, the address is nobody's. Each request
# then has a trace of its own, which a page names in two tags so that what the browser reports goes with it.
if defined?(Sentry)
  Sentry.init do |config|
    config.dsn = "http://club@127.0.0.1:9/1"
    config.enabled_environments = %w[production]
    config.breadcrumbs_logger = []
    config.release = "club-1"
  end
end
