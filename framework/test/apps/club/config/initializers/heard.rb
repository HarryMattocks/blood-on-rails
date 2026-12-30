# With CLUB_HEARD=1 something listens to Rails.error, as an error tracker would.
if ENV["CLUB_HEARD"] == "1"
  Rails.error.subscribe(Class.new { def report(error, handled:, severity:, context:, source: nil) = Rails.logger.info("heard #{error.class}") }.new)
end
