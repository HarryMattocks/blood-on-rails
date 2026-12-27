require "net/http"
require "nokogiri"
require "puma"
require "puma/server"
require "socket"
require "fileutils"
require_relative "behind"

module Bor
  # Sends the same requests to the native server and to Rails, each on its own copy of the
  # database, and compares everything a browser could notice.
  class Verify
    HOST = "bor.test"
    IGNORED = %w[date x-runtime x-request-id connection keep-alive transfer-encoding content-length server x-bor-rails].freeze
    CHROME = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36"
    BROWSER = { "accept" => "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "user-agent" => CHROME }.freeze
    HEADERS = [
      {}, BROWSER, { "accept" => "*/*" }, { "accept" => "text/html" }, { "accept" => "application/json" },
      { "accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "user-agent" => CHROME },
      { "accept" => "text/html, application/xhtml+xml", "x-requested-with" => "XMLHttpRequest" },
      { "user-agent" => CHROME.sub("140", "80") }, { "user-agent" => CHROME.sub("140", "119") }, { "user-agent" => CHROME.sub("140", "120") },
      { "user-agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.1 Safari/605.1.15" },
      { "user-agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.2 Safari/605.1.15" },
      { "user-agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1" },
      { "user-agent" => "Mozilla/5.0 (X11; Linux x86_64; rv:120.0) Gecko/20100101 Firefox/120.0" },
      { "user-agent" => "Mozilla/5.0 (X11; Linux x86_64; rv:121.0) Gecko/20100101 Firefox/121.0" },
      { "user-agent" => CHROME + " OPR/105.0.0.0" }, { "user-agent" => CHROME + " Edg/140.0.0.0" },
      { "user-agent" => "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)" },
      { "user-agent" => "curl/8.9.1" }, { "x-forwarded-proto" => "https" }, { "cookie" => "other=1" },
      { "x-request-id" => "abc-123" }, { "host" => "bor.test:80" }, { "host" => "bor.test:8080" }
    ].freeze
    VALUES = ["", " ", "Plain", "<b>&\"'</b> $x ${y}", "Zażółć 🚂", "0", "12z", "-5", "007", "9.999", "10.50", "+3", ".5", "5.", "-0", "1e3", "1_000", " 7 ", "line one\r\nline two", "x" * 300, "99999999999999999999", "off", "false", "true"].freeze

    Reply = Struct.new(:status, :headers, :body, :native)

    attr_reader :same, :punted, :differences, :reasons

    def initialize(app, builder, binary)
      @app, @builder, @binary = app, builder, binary
      @same, @punted, @differences = 0, 0, []
      @jar = [{}, {}]
    end

    def run
      dir = File.join(File.dirname(@binary), "verify")
      FileUtils.rm_rf(dir)
      FileUtils.mkdir_p(dir)
      @dbs = %w[native rails].map { |n| File.join(dir, "#{n}.sqlite3").tap { |f| ActiveRecord::Base.connection.execute("VACUUM INTO #{ActiveRecord::Base.connection.quote(f)}") } }
      sign_in = signed_in_cookie
      ActiveRecord::Base.connection_handler.clear_all_connections!
      behind, plain, front = Array.new(3) { TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] } }
      pids = [rails(behind, @dbs[0], true), rails(plain, @dbs[1], false)]
      env = { "BOR_PORT" => front.to_s, "BOR_RAILS_PORT" => behind.to_s, "BOR_COOKIE_KEY" => @app.cookie_key, "BOR_SIGNED_KEY" => @app.signed_key, "BOR_DATABASE" => @dbs[0], "BOR_TRACE" => "1" }
      trace = File.join(dir, "trace")
      pids << Process.spawn(env, @binary, err: trace)
      @ports = [front, plain]
      [behind, plain, front].each { |p| wait(p) }
      pages
      forms
      if sign_in
        @prefix = "signed in: "
        @jar = Array.new(2) { sign_in.dup }
        pages
        forms
      end
      tables
      @reasons = File.readlines(trace, chomp: true).filter_map { |l| l[/\Arails: (.*)/, 1] }.tally.sort_by { |_, n| -n }
      self
    ensure
      pids&.each { |p| Process.kill(:TERM, p); Process.wait(p) rescue nil }
    end

    private

    # With Rails 8's own login (`bin/rails g authentication`), a cookie for the first user, whose
    # session is added to both copies of the database.
    def signed_in_cookie
      return unless defined?(::Session) && ::Session < ActiveRecord::Base && ::Session.reflect_on_association(:user) && (user = ::User.first)
      id = 900_000_001
      now = Time.now.utc.strftime("%F %T.%6N")
      @dbs.each { |f| SQLite3::Database.new(f) { |d| d.execute("INSERT INTO sessions (id, user_id, created_at, updated_at) VALUES (?, ?, ?, ?)", [id, user.id, now, now]) } }
      jar = ActionDispatch::Request.new(Rails.application.env_config.dup).cookie_jar
      jar.signed.permanent[:session_id] = id
      { "session_id" => CGI.escape(jar[:session_id]) }
    end

    def rails(port, db, marked)
      fork do
        $stdout.reopen(File::NULL)
        config = ActiveRecord::Base.connection_db_config.configuration_hash
        ActiveRecord::Base.establish_connection(config.merge(database: db))
        app = marked ? Behind.new(->(env) { s, h, b = @app.app.call(env); [s, h.merge("x-bor-rails" => "1"), b] }) : @app.app
        server = Puma::Server.new(app, nil, min_threads: 1, max_threads: 3)
        server.add_tcp_listener("127.0.0.1", port)
        trap(:TERM) { exit!(0) }
        server.run.join
      end
    end

    def wait(port)
      200.times { TCPSocket.new("127.0.0.1", port).close; return } rescue (sleep 0.05; (@tries = @tries.to_i + 1) < 200 ? retry : raise("port #{port} never opened"))
    end

    def call(side, method, path, headers = {}, form = nil)
      req = Net::HTTPGenericRequest.new(method, !form.nil?, method != "HEAD", path)
      %w[accept accept-encoding user-agent host].each { |h| req.delete(h) }
      req["host"] = HOST
      headers.each { |k, v| req[k] = v }
      jar = @jar[side]
      req["cookie"] ||= jar.map { |k, v| "#{k}=#{v}" }.join("; ") if jar.any?
      if form
        req["content-type"] ||= "application/x-www-form-urlencoded"
        req["origin"] ||= "http://#{headers["host"] || HOST}"
        req.body = form.is_a?(String) ? form : URI.encode_www_form(form)
      end
      res = Net::HTTP.start("127.0.0.1", @ports[side], read_timeout: 20) { |h| h.request(req) }
      res.get_fields("set-cookie")&.each { |c| k, v = c.split(";")[0].split("=", 2); jar[k] = v }
      Reply.new(res.code.to_i, res.to_hash.transform_values { |v| v.join("\n") }, res.body.to_s.dup.force_encoding("UTF-8"), res["x-bor-rails"].nil?)
    end

    def compare(what, a, b)
      x, y = face(a), face(b)
      if x == y
        a.native ? @same += 1 : @punted += 1
      else
        k = x.keys.find { |n| x[n] != y[n] }
        @differences << "#{@prefix}#{what} (#{a.native ? "native" : "handed to Rails"}): #{k}\n    got  #{clip(x[k], y[k])}\n    want #{clip(y[k], x[k])}"
      end
    end

    def clip(v, other)
      return v.inspect unless v.is_a?(String) && other.is_a?(String)
      at = (0...v.size).find { |i| v[i] != other[i] } || v.size
      "…#{v[[at - 60, 0].max, 160].inspect}"
    end

    # A reply with the parts that are random by design reduced to their form.
    def face(r)
      h = r.headers.except(*IGNORED)
      h["etag"] = h["etag"].sub(/\h{32}/, "<32 hex>") if h["etag"]
      h["set-cookie"] = h["set-cookie"].split("\n").map { |c| cookie(c) }.sort if h["set-cookie"]
      h["x-runtime?"] = r.headers["x-runtime"].to_s.match?(/\A\d+\.\d{6}\z/)
      h["x-request-id?"] = r.headers["x-request-id"].to_s.gsub(/\h/, "0")
      h["content-type"] = h["content-type"]
      { status: r.status, body: r.body.gsub(/[\w-]{86}(?=")/, "<token>") }.merge(h.sort.to_h)
    end

    def cookie(line)
      pair, attrs = line.split(";", 2)
      name, value = pair.split("=", 2)
      return line unless name == @app.session_name
      jar = ActionDispatch::Request.new(Rails.application.env_config.merge("HTTP_COOKIE" => "#{name}=#{value}")).cookie_jar
      data = jar.encrypted[name] or return "#{name}: unreadable"
      data = data.to_h { |k, v| [k, %w[session_id _csrf_token].include?(k) ? "#{v.size} chars" : v] }
      "#{name}=#{data.sort.to_h};#{attrs}"
    end

    def both(what, method, path, headers = {}, forms = [nil, nil])
      replies = [0, 1].map { |s| call(s, method, path, headers, forms[s]) }
      compare(what, *replies)
      replies
    end

    def ids(route)
      klass = route.controller.classify.safe_constantize
      klass.respond_to?(:pluck) ? klass.order(:id).ids.values_at(0, -1).compact.uniq : [1]
    end

    def paths(route)
      return [] unless route.segments
      return ["/" + route.segments.join("/")] if route.segments.none? { |s| s.start_with?(":") }
      (ids(route) + ["987654321", "abc", "1-x"]).map { |id| "/" + route.segments.map { |s| s.start_with?(":") ? id : s }.join("/") }
    end

    def gets = @builder.native.map(&:route).select { |r| r.verb == "GET" }

    # A look at a page, by both sides so that their sessions stay alike.
    def scout(path) = [0, 1].map { |s| call(s, "GET", path, BROWSER) }.last

    def pages
      gets.each do |r|
        paths(r).each do |p|
          HEADERS.each { |h| both("GET #{p} #{h}", "GET", p, h) }
          ["?a=1&b=%E2%9C%93", "?x[]=1", "?x=%FF", "?format=json", "?a", "/", ".json"].each { |q| both("GET #{p}#{q}", "GET", p + q, BROWSER) }
          both("HEAD #{p}", "HEAD", p, BROWSER)
          tag = scout(p).headers["etag"]
          both("GET #{p} with a stale tag", "GET", p, BROWSER.merge("if-none-match" => 'W/"0"')) if tag
          both("GET #{p} with a broken cookie", "GET", p, BROWSER.merge("cookie" => "#{@app.session_name}=abc--def--ghi"))
        end
      end
    end

    # Submits every form the pages show, as a browser would, with each awkward value in turn.
    def forms
      gets.each do |r|
        paths(r).first(1).each do |p|
          count = form_nodes(scout(p)).size
          count.times { |i| submit_all(p, i) }
        end
      end
    end

    def form_nodes(reply) = reply.status == 200 ? Nokogiri::HTML5(reply.body).css("form") : []

    def submit_all(page, index)
      fields = form_fields(form_nodes(scout(page))[index]).map(&:first).uniq.grep(/\[/)
      changes = fields.any? ? [{}] + VALUES.map { |v| fields.to_h { |f| [f, v] } } + fields.flat_map { |f| ["", "Odd <i>"].map { |v| { f => v } } } : [{}]
      changes.each { |c| submit(page, index, c) || break }
      return if fields.empty?
      submit(page, index, {}, tamper: ->(f) { f.map { |k, v| k == "authenticity_token" ? [k, v.reverse] : [k, v] } })
      submit(page, index, {}, tamper: ->(f) { f.reject { |k, _| k == "authenticity_token" } })
      submit(page, index, {}, tamper: ->(f) { f.reject { |k, _| k == fields.first } + [["extra[deep][x]", "1"]] })
      submit(page, index, {}, tamper: ->(f) { f.reject { |k, _| k.include?("[") } })
      submit(page, index, {}, headers: { "origin" => "http://evil.test" })
      # Native cookies and tokens have to satisfy Rails itself: a Range header sends this one there.
      submit(page, index, {}, headers: { "range" => "bytes=0-" })
    end

    def submit(page, index, change, tamper: nil, headers: {})
      nodes = [0, 1].map { |s| form_nodes(call(s, "GET", page, BROWSER))[index] }
      return false if nodes.any?(&:nil?)
      data = nodes.map { |n| f = form_fields(n).map { |k, v| [k, change.fetch(k, v)] }; tamper ? tamper.(f) : f }
      what = "POST #{nodes[1]["action"]} from #{page} #{change.transform_values { |v| v[0, 24] }}"
      replies = both(what, "POST", nodes[1]["action"], BROWSER.merge(headers), data)
      if (to = replies[1].headers["location"])
        path = URI(to).request_uri
        2.times { |i| both("#{what}, then page #{i + 1}", "GET", path, BROWSER) }
      end
      true
    end

    def form_fields(form)
      form.css("input, textarea, select, button").filter_map do |n|
        next if n["name"].nil? || n["disabled"]
        case n.name
        when "textarea" then [n["name"], n.text.gsub(/\r?\n/, "\r\n")]
        when "select" then [n["name"], (n.at_css("option[selected]") || n.at_css("option"))&.[]("value").to_s]
        else [n["name"], n["value"].to_s] unless %w[checkbox radio].include?(n["type"]) && !n["checked"] || n["type"] == "submit" && n != form.at_css("[type=submit]")
        end
      end
    end

    # Both databases must have ended up the same.
    def tables
      ActiveRecord::Base.connection.tables.each do |t|
        a, b = @dbs.map { |f| rows(f, t) }
        next if a == b
        x, y = a.zip(b).find { |p, q| p != q } || [a.last, b.last]
        @differences << "table #{t}: #{a.size} rows against #{b.size}\n    got  #{x.inspect}\n    want #{y.inspect}"
      end
    end

    def rows(file, table)
      db = SQLite3::Database.new(file, readonly: true)
      names = db.table_info(table).map { |c| c["name"] }
      types = names.map { |n| %(typeof("#{n}")) }.join(", ")
      db.execute(%(SELECT *, #{types} FROM "#{table}" ORDER BY 1)).map do |r|
        r.each_with_index.map { |v, i| i < names.size && names[i].end_with?("_at") && v ? v.gsub(/\d/, "0") : v }
      end
    ensure
      db&.close
    end
  end
end
