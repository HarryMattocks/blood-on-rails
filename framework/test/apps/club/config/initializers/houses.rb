# Houses of the club that have a name of their own, and what stands at their doors: gates by host, a door only the
# club's own reader passes, a lock that only the edge in front of the club opens, and a shelf that keeps whole pages.
require "uri"
require "active_support/security_utils"

module MainHouse
  def self.url = ENV.fetch("CLUB_MAIN_URL", "https://blog.test")
end

# The side house serves a few pages itself. Anything else asked under its name is sent on to the main house, or is not there.
module SideHouse
  DEFAULT = "side.club.test".freeze
  def self.host(env = ENV) = env["CLUB_SIDE_HOST"].to_s.strip.downcase.presence || DEFAULT

  class Gate
    PAGES = %r{\A/(\z|up\z|about\z|library/guide\z|assets/)}
    KNOCK = %r{\A/library/[^/]+\z}

    def initialize(app, host: SideHouse.host, target: nil)
      @app = app
      @host = host
      @target = target
    end

    def call(env)
      return @app.call(env) unless mine?(env)
      return cookieless(*@app.call(env)) if served?(env)
      env["REQUEST_METHOD"].in?(%w[GET HEAD]) && redirects? ? redirect(env) : not_found
    end

    private
      def target = @target ||= MainHouse.url.to_s

      def mine?(env)
        [ env["HTTP_HOST"], *env["HTTP_X_FORWARDED_HOST"].to_s.split(",") ].any? do
          _1.to_s.strip.downcase.sub(/:\d+\z/, "") == @host
        end
      end

      def served?(env)
        method, path = env["REQUEST_METHOD"], env["PATH_INFO"].to_s
        method.in?(%w[GET HEAD]) ? path.match?(PAGES) : method == "POST" && path.match?(KNOCK)
      end

      def redirects? = target.present? && URI(target).host != @host

      def redirect(env)
        query = env["QUERY_STRING"].to_s.empty? ? "" : "?#{env['QUERY_STRING']}"
        [ 302, { "location" => target + env["PATH_INFO"].to_s + query, "cache-control" => "no-store", "content-type" => "text/html" }, [] ]
      end

      def not_found = [ 404, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Not Found" ] ]

      def cookieless(status, headers, body)
        headers.delete("set-cookie")
        [ status, headers, body ]
      end
  end
end

# The screen house keeps what a screen on the wall asks for; every other page asked there moves to the main house.
module ScreenHouse
  DEFAULT = "screen.club.test".freeze
  def self.host(env = ENV) = env["CLUB_SCREEN_HOST"].to_s.strip.downcase.presence || DEFAULT

  class Move
    KEEP = %r{\A/(up\z|library/(colours|ring)(/|\z)|assets/)}
    FRONT = "/about".freeze

    def initialize(app, host: ScreenHouse.host, target: nil)
      @app = app
      @host = host
      @target = target
    end

    def call(env)
      return @app.call(env) unless moves?(env)
      path = env["PATH_INFO"].to_s.then { _1.empty? || _1 == "/" ? FRONT : _1 }
      [ 302, { "location" => target + path + query(env), "cache-control" => "no-store", "content-type" => "text/html" }, [] ]
    end

    private
      def target = @target ||= MainHouse.url.to_s

      def moves?(env)
        env["HTTP_HOST"].to_s.downcase.split(":").first == @host &&
          env["REQUEST_METHOD"].in?(%w[GET HEAD]) &&
          !env["PATH_INFO"].to_s.match?(KEEP) &&
          target.present? && URI(target).host != @host
      end

      def query(env) = env["QUERY_STRING"].to_s.empty? ? "" : "?#{env['QUERY_STRING']}"
  end
end

# Only the edge in front of the club knows the word. A request that has it is marked as the edge's; one that has not
# loses the headers only the edge may set, and is turned away from the houses that stand behind the edge.
class EdgeLock
  WORD = "HTTP_X_EDGE_WORD"
  EDGE = "club.from_edge"
  EDGE_HEADERS = %w[HTTP_X_EDGE_COUNTRY HTTP_X_EDGE_VISITOR].freeze
  OPEN_PATHS = %w[/up].freeze
  OPEN_PREFIXES = %w[/library/colours].freeze

  def self.hosts(value = ENV.fetch("CLUB_EDGE_HOSTS", "edge.club.test")) = value.to_s.split(",").map { _1.strip.downcase }.reject(&:empty?)

  def initialize(app, word: ENV.fetch("CLUB_EDGE_WORD", "open-sesame").to_s, hosts: self.class.hosts)
    @app = app
    @word = word
    @hosts = hosts
  end

  def call(env)
    return @app.call(env) if @word.empty?
    if ActiveSupport::SecurityUtils.secure_compare(env.delete(WORD).to_s, @word)
      env[EDGE] = true
    else
      EDGE_HEADERS.each { env.delete(_1) }
      return forbidden if locked?(env)
    end
    @app.call(env)
  end

  private
    def forbidden = [ 403, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Forbidden" ] ]

    def locked?(env)
      path = env["PATH_INFO"].to_s
      return false if OPEN_PATHS.include?(path) || OPEN_PREFIXES.any? { path.start_with?(_1) }
      requested_hosts(env).any? { @hosts.include?(_1) }
    end

    def requested_hosts(env)
      [ env["HTTP_HOST"], *env["HTTP_X_FORWARDED_HOST"].to_s.split(",") ].filter_map do
        _1.to_s.strip.downcase.sub(/:\d+\z/, "").presence
      end
    end
end

# A shelf for whole pages: a controller that wants its page kept says so in the request (SHELF), and the page is kept
# on the way out. No controller of the club says so yet, so every answer passes as it is, but for the shelf's own header.
class PageShelf
  SHELF = "club.page_shelf"
  OFFER = "X-Shelf-Offer"
  KNOWN = "club.known_reader"
  ASIDE = "club.page_shelf.aside"
  HELD = "club.page_shelf.held"
  NEAR_FOR = 15.seconds
  # The pages kept last are also at hand in the process itself, for a short while.
  mattr_accessor :near, default: ActiveSupport::Cache::MemoryStore.new(size: 1.megabyte)

  def initialize(app) = @app = app

  def call(env)
    status, headers, body = @app.call(env)
    headers.delete(OFFER) if env[KNOWN] || headers["set-cookie"].present?
    page = env[SHELF]
    return [ status, headers, body ] unless page && storable?(status, headers)

    parts = []
    body.each { parts << _1 }
    body.close if body.respond_to?(:close)
    html = parts.join
    return [ status, headers, [ html ] ] if html.include?("authenticity_token")

    headers["etag"] ||= %(W/"#{Digest::SHA256.hexdigest(html).first(32)}")
    # The headers the page asked to have kept with it, those of them the answer has.
    kept = page[:headers].to_h { [ _1, headers[_1] ] }.compact
    fresh_until = Time.now.to_f + page[:fresh].to_f
    entry = { body: html, headers: kept, etag: headers["etag"], fresh_until:, stale_until: fresh_until + page[:stale].to_f, made_at: page[:made_at] }.compact
    Rails.cache.write(page[:key], entry, expires_in: [ page[:fresh].to_f + page[:stale].to_f, 1.0 ].max)
    self.class.keep_near(page[:key], entry)
    # Whoever has this very page already is told so here: the controller put the request's mark aside for that.
    asked = env[ASIDE] || env["HTTP_IF_NONE_MATCH"]
    return [ 304, headers.except("content-length", "content-type"), [] ] if asked.present? && asked == headers["etag"]
    [ status, headers, [ html ] ]
  ensure
    # What a controller put aside of the request for the time of the page comes back, whatever became of it.
    if (aside = env.delete(ASIDE))
      env["HTTP_IF_NONE_MATCH"] = aside
    end
    self.class.let_go(env[HELD]) if env[HELD]
  end

  def self.keep_near(key, entry)
    left = entry[:fresh_until].to_f - Time.now.to_f
    return unless left.positive?
    near.write(key, entry, expires_in: [ left, NEAR_FOR ].min)
  end

  # The page at hand, if it is still fresh.
  def self.at_hand(key)
    entry = near.read(key)
    entry if entry && entry[:fresh_until].to_f > Time.now.to_f
  end

  # A page that waits for another to fill the shelf holds a place there, and lets it go when it is done.
  def self.let_go(place) = Rails.cache.delete(place)

  private
    def storable?(status, headers)
      status == 200 && headers["set-cookie"].blank? && headers["content-type"].to_s.start_with?("text/html") &&
        !headers["cache-control"].to_s.include?("no-store")
    end
end

# The reading room is for the club's own reader app, which shows a key in a header or a cookie. The key is taken out
# of the request, so no page sees it; with the right one the request is marked and its answer is kept out of shared
# caches. Without it a page asked for is sent to the main house, and anything else is refused.
module ReadingRoom
  HEADER = "HTTP_X_CLUB_READER"
  COOKIE = "club_reader"
  OPEN = %r{\A/(up\z|assets/|library/colours(/|\z))}
  SHARED = "x-shared-cache-control"
  MARK = "club.reader_key"

  def self.hosts(env = ENV) = [ env.fetch("CLUB_READING_HOST", "reading.club.test").strip.downcase ]

  class Door
    def initialize(app, key: ENV.fetch("CLUB_READER_KEYS", "quiet-please, shh").to_s, hosts: ReadingRoom.hosts, target: nil)
      @app = app
      @keys = key.split(",").map(&:strip).reject(&:empty?)
      @hosts = hosts
      @target = target
    end

    def call(env)
      given = take_keys(env)
      return @app.call(env) if @keys.empty? || !gated?(env) || open?(env)
      if given.product(@keys).any? { ActiveSupport::SecurityUtils.secure_compare(*_1) }
        env[MARK] = true
        return unshared(*@app.call(env))
      end
      page?(env) ? redirect(env) : forbidden
    end

    private
      def target = @target ||= MainHouse.url.to_s

      # Removes the header and every reader cookie, and returns their values.
      def take_keys(env)
        given = [ env.delete(HEADER) ]
        cookies = env["HTTP_COOKIE"].to_s.split(/;\s*/)
        return given.compact if cookies.none? { _1.start_with?("#{COOKIE}=") }
        mine, rest = cookies.partition { _1.start_with?("#{COOKIE}=") }
        rest.empty? ? env.delete("HTTP_COOKIE") : env["HTTP_COOKIE"] = rest.join("; ")
        given.compact + mine.map { _1.delete_prefix("#{COOKIE}=") }
      end

      def gated?(env)
        [ env["HTTP_HOST"], *env["HTTP_X_FORWARDED_HOST"].to_s.split(",") ].any? do
          @hosts.include?(_1.to_s.strip.downcase.sub(/:\d+\z/, ""))
        end
      end

      def open?(env) = env["REQUEST_METHOD"] == "OPTIONS" || env["PATH_INFO"].to_s.match?(OPEN)

      def page?(env)
        env["REQUEST_METHOD"].in?(%w[GET HEAD]) && env["HTTP_ACCEPT"].to_s.include?("text/html") &&
          target.present? && !@hosts.include?(URI(target).host)
      end

      def redirect(env)
        query = env["QUERY_STRING"].to_s.empty? ? "" : "?#{env['QUERY_STRING']}"
        [ 302, { "location" => target + env["PATH_INFO"].to_s + query, "cache-control" => "no-store", "content-type" => "text/html" }, [] ]
      end

      def forbidden = [ 403, { "content-type" => "text/plain", "cache-control" => "no-store" }, [ "Forbidden" ] ]

      def unshared(status, headers, body)
        headers.delete(SHARED)
        control = headers["cache-control"].to_s
        if control.match?(/\bpublic\b|s-maxage/)
          headers["cache-control"] = control.split(/,\s*/).reject { _1.start_with?("s-maxage") }.map { _1 == "public" ? "private" : _1 }.join(", ")
        end
        [ status, headers, body ]
      end
  end
end

Rails.application.config.middleware.insert_before 0, EdgeLock
Rails.application.config.middleware.insert_before ActionDispatch::Static, ReadingRoom::Door
Rails.application.config.middleware.insert_before ActionDispatch::Cookies, PageShelf
Rails.application.config.middleware.insert_before ActionDispatch::Static, SideHouse::Gate
Rails.application.config.middleware.insert_before ActionDispatch::Static, ScreenHouse::Move
