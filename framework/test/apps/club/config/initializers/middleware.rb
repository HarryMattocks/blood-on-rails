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
    # A body that says it is packed is unpacked here: reading the body is more than compiled code does, so such a
    # request is Rails' as a whole.
    if env["HTTP_CONTENT_ENCODING"].to_s.downcase == "gzip" && env["PATH_INFO"].to_s.start_with?("/packed/")
      env["rack.input"] = StringIO.new(Zlib::GzipReader.new(env["rack.input"]).read)
      env.delete("HTTP_CONTENT_ENCODING")
    end
    @app.call(env)
  rescue Zlib::Error
    # an error no page of the club raises: this answer is never given
    [ 400, { "content-type" => "text/plain" }, [ "Not packed as it says" ] ]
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
    # What Rack itself makes of the request: the host without its port, and whether the body is a form.
    headers["x-asked-#{@place}"] = asked(env)
    [ status, headers, body ]
  end
end

class Seen
  NO_ADDRESS = [ URI::InvalidURIError, ArgumentError ].freeze

  private
    def asked(env)
      request = Rack::Request.new(env)
      "#{request.host} #{request.form_data?} #{request.parseable_data?}"
    rescue *NO_ADDRESS
      "no address"
    rescue StandardError
      "unasked"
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

# Turns away what no page of the club can mean: a null byte, or bytes that are no text, in the address, the query, a
# form or a JSON body. Rails shows its page for a bad request. What a browser says of itself is only tidied.
class Tidy
  NUL = "\0"
  SAID = %w[HTTP_USER_AGENT HTTP_REFERER].freeze
  WRITTEN_NUL = /(?<!\\)(?:\\\\)*\\u0000/i

  def initialize(app) = @app = app

  def call(env)
    where = untidy(env)
    raise ActionController::BadRequest, "not text: the #{where}" if where
    SAID.each do |name|
      said = env[name]
      env[name] = said.dup.force_encoding(Encoding::UTF_8).scrub("").delete(NUL) if said.is_a?(String) && odd?(said)
    end
    @app.call(env)
  end

  private
    def untidy(env)
      if odd?(plain(env["PATH_INFO"]) { Rack::Utils.unescape_path(_1) }) then "address"
      elsif odd?(plain(env["QUERY_STRING"]) { Rack::Utils.unescape(_1) }) then "query"
      elsif fields(env).any? { odd?(_1) } then "form"
      elsif json_with_nul?(env) then "body"
      end
    end

    def odd?(text) = text.include?(NUL) || !text.dup.force_encoding(Encoding::UTF_8).valid_encoding?

    # An escape that cannot be undone is Rails' to refuse.
    def plain(text)
      text.to_s.empty? ? "" : yield(text.to_s)
    rescue ArgumentError
      ""
    end

    def fields(env)
      request = Rack::Request.new(env)
      return [] unless request.media_type == "application/x-www-form-urlencoded"
      request.form_pairs.flat_map { |name, value| [ name, value ] }.grep(String)
    rescue StandardError
      []
    end

    def json_with_nul?(env)
      request = ActionDispatch::Request.new(env)
      return false unless Mime::Type.lookup(request.media_type.to_s).symbol == :json
      body = request.raw_post.to_s
      body.include?(NUL) || body.match?(WRITTEN_NUL)
    rescue StandardError
      false
    end
end

# The club's own proxy adds itself to X-Forwarded-For. When the one before it is the visitor the proxy names
# (X-Real-Visitor), the proxy's own entry is taken off again, so that Rails sees the visitor. Client-IP is never believed.
class Hops
  def initialize(app) = @app = app

  def call(env)
    env.delete("HTTP_CLIENT_IP")
    shorten(env)
    status, headers, body = @app.call(env)
    headers["x-hops"] = env["HTTP_X_FORWARDED_FOR"].to_s
    [ status, headers, body ]
  end

  private
    def shorten(env)
      visitor = address(env["HTTP_X_REAL_VISITOR"])
      hops = env["HTTP_X_FORWARDED_FOR"].to_s.split(",").map(&:strip)
      inside = hops.reverse.take_while { near?(_1) }.reverse
      outside = hops[0...(hops.size - inside.size)]
      return if visitor.nil? || outside.size < 2 || address(outside[-2]) != visitor
      env["HTTP_X_FORWARDED_FOR"] = (outside[0..-2] + inside).join(", ")
    end

    def address(text)
      IPAddr.new(text.to_s.strip)
    rescue IPAddr::Error
      nil
    end

    def near?(hop) = (it = address(hop)) && ActionDispatch::RemoteIp::TRUSTED_PROXIES.any? { _1.include?(it) }
end

# A television app asks before it posts. The answer to that question is always the same, and is given here.
class AskFirst
  ASKED = %r{\A/(?:articles/\d+/comments|preferences)\z}

  def initialize(app) = @app = app

  def call(env)
    return @app.call(env) unless env["REQUEST_METHOD"] == "OPTIONS" && env["PATH_INFO"].to_s.match?(ASKED)
    [ 204, { "access-control-allow-origin" => "*", "access-control-allow-methods" => "POST", "cache-control" => "no-store" }, [] ]
  end
end

Rails.application.config.middleware.insert_before 0, FrontDoor
Rails.application.config.middleware.insert_before ActionDispatch::RemoteIp, Hops
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, AskFirst
Rails.application.config.middleware.insert_after ActionDispatch::ShowExceptions, Tidy
Rails.application.config.middleware.insert_before ActionDispatch::RemoteIp, Visitor
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, OldLinks
Rails.application.config.middleware.insert_before ActionDispatch::ShowExceptions, Seen, "outside"
Rails.application.config.middleware.insert_before ActionDispatch::Cookies, OwnCookies
Rails.application.config.middleware.insert_before ActionDispatch::Cookies, Seen, "cookies"
Rails.application.config.middleware.use Seen, "inside"
# A house that wants to see more adds one more: the stack is then not the one the app was built with.
Rails.application.config.middleware.use Seen, "extra" if ENV["CLUB_EXTRA"] == "1"

# A guard before anyone else reads the form: it reads the whole form only to see whether that can be done, and
# refuses one that cannot. What Rails answers by itself is left to Rails.
class FormGuard
  LEFT_TO_RAILS = [ Rack::Utils::InvalidParameterError, Rack::Utils::ParameterTypeError, Rack::QueryParser::ParamsTooDeepError, EOFError ].freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    return [ 400, { "content-type" => "text/plain" }, [ "A form that cannot be read.\n" ] ] unless reads?(env)

    @app.call(env)
  end

  private

  def reads?(env)
    request = Rack::Request.new(env)
    return true unless request.post? && (request.form_data? || request.parseable_data?)

    request.POST
    true
  rescue *LEFT_TO_RAILS
    true
  rescue StandardError
    false
  end
end
Rails.application.config.middleware.insert_before Rack::MethodOverride, FormGuard
