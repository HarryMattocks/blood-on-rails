# The club's own middleware, of the kinds apps have: a lock in front of everything, a note one middleware leaves in the
# request for the others, a header written on the way out, and old addresses answered in the place of a 404.

# Only who knows the key comes in, when the house has a key (CLUB_KEY). Signing in and the health check stay open.
class FrontDoor
  OPEN = %w[/up /session/new].freeze

  def initialize(app, key: ENV["CLUB_KEY"].to_s)
    @app = app
    @key = key
  end

  def call(env)
    path = env["PATH_INFO"].to_s
    return @app.call(env) if @key.empty? || OPEN.include?(path) || path.start_with?("/passwords")
    return @app.call(env) if ActiveSupport::SecurityUtils.secure_compare(env["HTTP_X_CLUB_KEY"].to_s, @key)
    [ 403, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Members only" ] ]
  end
end

# Notes who is asking, for the middleware further in, and lets the club's own reader app pass for the browser it is built on.
class Visitor
  READER = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"

  def initialize(app) = @app = app

  def call(env)
    env["club.visitor"] = env["HTTP_X_VISITOR"].to_s.strip.downcase.presence || "guest"
    env["HTTP_USER_AGENT"] = READER if env["HTTP_USER_AGENT"].to_s.start_with?("ClubReader/")
    env.delete("HTTP_X_INTERNAL")
    @app.call(env)
  end
end

# Says in the answer what a middleware at this place of the stack sees of it: the status, the visitor, and which of
# the headers Rails writes are there already.
class Seen
  HEADERS = %w[etag cache-control set-cookie x-request-id content-security-policy feature-policy x-frame-options].freeze

  def initialize(app, place)
    @app = app
    @place = place
  end

  def call(env)
    status, headers, body = @app.call(env)
    there = HEADERS.select { headers.key?(_1) }
    headers["x-seen-#{@place}"] = "#{status} #{env["club.visitor"]} #{there.join(",")}"
    [ status, headers, body ]
  end
end

# An answer that sets a cookie is for one visitor: it must not be kept by a shared cache.
class OwnCookies
  def initialize(app) = @app = app

  def call(env)
    status, headers, body = @app.call(env)
    if headers["set-cookie"].present? && headers["cache-control"].to_s.match?(/\bpublic\b|s-maxage/)
      headers["cache-control"] = "private, no-store"
    end
    [ status, headers, body ]
  end
end

# A page of the old site that is not here any more is sent on, when the old site asks for it.
class OldLinks
  def initialize(app) = @app = app

  def call(env)
    status, headers, body = @app.call(env)
    return [ status, headers, body ] unless status == 404 && env["REQUEST_METHOD"].in?(%w[GET HEAD]) && env["HTTP_X_OLD_SITE"] == "1"

    body.close if body.respond_to?(:close)
    [ 301, { "location" => "/articles", "content-type" => "text/html" }, [] ]
  end
end

Rails.application.config.middleware.insert_before 0, FrontDoor
Rails.application.config.middleware.insert_before ActionDispatch::RemoteIp, Visitor
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, OldLinks
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, Seen, "outside"
Rails.application.config.middleware.insert_before ActionDispatch::Cookies, OwnCookies
Rails.application.config.middleware.insert_before ActionDispatch::Cookies, Seen, "cookies"
Rails.application.config.middleware.use Seen, "inside"
# A house that wants to see more adds one more: the stack is then not the one the app was built with.
Rails.application.config.middleware.use Seen, "extra" if ENV["CLUB_EXTRA"] == "1"
