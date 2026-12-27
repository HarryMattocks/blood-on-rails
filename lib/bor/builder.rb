require "fileutils"
require "open3"
require "json"
require_relative "app"
require_relative "compiler"

module Bor
  # Turns a booted Rails app into one native server, route by route.
  class Builder
    # Our fork of Blood: v0.0.25 plus what a Rails server needs. BOR_ENGINE points at a local
    # checkout instead (`file:///path`), for work on the fork.
    ENGINE = ENV.fetch("BOR_ENGINE", "https://github.com/HarryMattocks/blood-engine")
    ENGINE_REV = File.read(File.expand_path("../../ENGINE", __dir__)).strip

    PACKAGE = <<~BLOOD
      Package {
          name: "app"
          entry: "app.main"
          deps: [
              Dep { name: "sql", source: .Blood, caps: [.Clock] }
              Dep { name: "sql.sqlite", source: .Blood, caps: [.Clock, .Fs, .Stdio] }
              Dep { name: "http", source: .Git { url: "%<url>s", rev: "%<rev>s", path: "pkg/http" }, caps: [.Clock, .Fs, .Net, .Process, .Random, .Scheduler] }
          ]
          grants: [
              Grant { via: ["sql.sqlite", "bsqlite"], caps: [.Clock, .Fs, .Stdio] }
              Grant { via: ["http", "schedule"], caps: [.Clock] }
              Grant { via: ["http", "tls"], caps: [.Fs] }
              Grant { via: ["http", "tls.io"], caps: [.Fs, .Net] }
          ]
      }
    BLOOD

    # `partial` lists why some paths through a native route go to Rails.
    Result = Struct.new(:route, :source, :reason, :partial)

    attr_reader :results

    def initialize(app, dir)
      @app, @dir = app, dir
      @models = {}
    end

    def compile
      whole = @app.blockers.first
      @results = @app.routes.each_with_index.map do |r, i|
        next Result.new(r, nil, whole) if whole
        next Result.new(r, nil, "a redirect or a mounted app") unless r.controller && r.action
        c = RouteCompiler.new(@app, r, i, @models)
        Result.new(r, c.compile, nil, c.partial)
      rescue Unsupported => e
        at = e.node.respond_to?(:location) && !e.message.include?(".erb") ? " (line #{e.node.location.start_line})" : ""
        Result.new(r, nil, e.message + at)
      rescue StandardError, NotImplementedError => e
        # A gap in this compiler must cost one route, not the build.
        Result.new(r, nil, "compiler error: #{e.class}: #{e.message.lines.first.to_s.strip[0, 160]} (#{File.basename(e.backtrace.to_a.first.to_s)[/\A[^:]+:\d+/]})")
      end
      self
    end

    def native = @results.select(&:source)

    # Writes the Blood package and checks it. A route Blood refuses goes back to Rails.
    def write(root: File.expand_path("../..", __dir__))
      FileUtils.mkdir_p(@dir)
      FileUtils.cp(Dir[File.join(root, "runtime/*.blood")], @dir)
      put("package.blood", format(PACKAGE, url: ENGINE, rev: ENGINE_REV))
      lock = File.join(@dir, "package.lock")
      if !File.exist?(lock) || File.mtime(lock) < File.mtime(File.join(@dir, "package.blood"))
        out, ok = blood("pkg", "lock")
        raise "Blood could not resolve its packages:\n#{out}" unless ok
        FileUtils.touch(lock)
      end
      loop do
        save
        out, ok = blood("check", "--all-errors")
        return self if ok
        bad = out.scan(/\(app\.route_(\d+)\)/).flatten.uniq.map(&:to_i).select { |i| @results[i].source }
        raise "Blood refused the generated server:\n#{out[0, 4000]}" if bad.empty?
        bad.each { |i| @results[i] = Result.new(@results[i].route, nil, "Blood refused the generated code: #{out[/rejected (.*?) \(app\.route_#{i}\)/, 1]}") }
      end
    end

    def binary = File.join(@dir, "server")

    def build(dev: false)
      out, ok = blood("build", dev ? "--dev" : "--release", "-o", binary)
      raise "Blood could not build the server:\n#{out[-4000..] || out}" unless ok
      self
    end

    private

    def blood(*args)
      exe = [ENV["BLOOD"], File.expand_path("~/.blood/bin/blood")].compact.find { |f| File.executable?(f) } || "blood"
      env = ENGINE.start_with?("file:") ? { "BLOOD_PKG_ALLOW_LOCAL" => "1" } : {}
      out, st = Open3.capture2e(env, exe, *args, chdir: @dir)
      [out, st.success?]
    end

    def save
      put("app.blood", main)
      put("m.blood", "/// The app's models, written by `bor build`.\nnamespace m\n\n@derive(sql.Row)\npub struct NewId { id: i64 }\n\n" + model_source)
    end

    # Writing one model can bring in others it depends on.
    def model_source
      done = {}
      while (k = (@models.keys - done.keys).first)
        done[k] = @models[k].source
      end
      done.values.join
    end

    def put(name, text)
      f = File.join(@dir, name)
      File.write(f, text) unless File.exist?(f) && File.read(f) == text
    end

    # Rails takes the first route that matches, so every route is listed, native or not.
    def dispatch
      out = +"fn dispatch(mut cx: bor.Cx) needs { sql.Db, std.sys.Clock, std.sys.Random } fails { bor.Punt, sql.Error } {\n    let n = cx.segs.len()\n"
      @results.each_with_index do |x, i|
        r = x.route
        segs = r.segments || r.prefix
        tests = segs.each_with_index.filter_map { |s, k| "cx.segs[#{k}] == #{Bor.str(s)}" unless s.start_with?(":") }
        size = r.segments ? "n == #{segs.size}" : "n >= #{segs.size}"
        verb = r.segments || %w[GET POST PUT PATCH DELETE].include?(r.verb) ? ["cx.method == #{Bor.str(r.verb)}"] : []
        act = x.source ? "return route_#{i}(mut cx)?" : "fail bor.Punt { why: \"on Rails\" }"
        out << "    if #{(verb + [size] + tests).join(" && ")} { #{act} }\n"
      end
      out << "    fail bor.Punt { why: \"no route\" }\n}\n"
    end

    def main
      <<~BLOOD
        /// Written by `bor build`. Change the Rails app, not this file.
        namespace app

        #{native.map(&:source).join("\n")}
        #{dispatch}
        layer Web(keys: bor.Keys, rails: u16, trace: bool, tunnels: bor.Tunnels): http.Exchange needs { sql.Db, std.sys.Clock, std.sys.Net, std.sys.Random, std.sys.Stdio } {
            fn routes(mut _b: http.RouterBuilder) fails { http.RouteConflict } {}

            fn handle(_meta: http.RequestMeta, mut req: http.Request, _body: http.CompletedBody) -> http.Outcome {
                // A WebSocket: Rails answers it, over a connection of its own.
                if req.head.is_upgrade() { return .Detach {} }
                let cx = try { bor.Cx.open(req, keys)? } catch { e => {
                    if trace { std.sys.Stdio.eprintln("rails: ${e.why}") }
                    return bor.forward(req, rails)
                } }
                let why = try {
                    dispatch(mut cx)?
                    let r = cx.finish()?
                    if trace { std.sys.Stdio.eprintln("native") }
                    return .Reply(r)
                } catch {
                    bor.Punt { why } => why,
                    _ => "database",
                }
                if trace { std.sys.Stdio.eprintln("rails: $why") }
                // After a write, running the request again would write twice.
                if cx.wrote { return .Reply(http.Response.text(500, "Internal Server Error")) }
                bor.forward(req, rails)
            }

            fn on_upgrade(_meta: http.RequestMeta, _flight: http.FlightId, move conn: http.DetachedConn) -> Option<http.DetachedConn> {
                tunnels.add(move conn)
                .None
            }
        }

        fn number(name: str) -> Option<u16> needs { std.sys.Env } {
            let n = std.num.parse_i64(std.sys.Env.var(name) ?? return .None) ?? return .None
            if n < 1 || n > 65535 { return .None }
            .Some(n.to_u16())
        }

        fn fatal(why: str) -> u8 needs { std.sys.Stdio } {
            std.sys.Stdio.eprintln("bor: $why")
            1
        }

        pub fn main() -> u8 {
            provide { std.sys.Host, std.tasks.PoolTasks } {
                let .Some(port) = number("BOR_PORT") else { return fatal("BOR_PORT is not set. Start this with `bor server`.") }
                let .Some(rails) = number("BOR_RAILS_PORT") else { return fatal("BOR_RAILS_PORT is not set") }
                let .Some(hex) = std.sys.Env.var("BOR_COOKIE_KEY") else { return fatal("BOR_COOKIE_KEY is not set") }
                let .Some(signed) = std.sys.Env.var("BOR_SIGNED_KEY") else { return fatal("BOR_SIGNED_KEY is not set") }
                let .Some(db) = std.sys.Env.var("BOR_DATABASE") else { return fatal("BOR_DATABASE is not set") }
                let public = std.sys.Env.var("BOR_BIND") is .Some(_)
                let keys = bor.Keys {
                    cookie_key: std.enc.hex_decode_vec(hex) ?? return fatal("BOR_COOKIE_KEY is not hex"),
                    signed_key: std.enc.hex_decode_vec(signed) ?? return fatal("BOR_SIGNED_KEY is not hex"),
                    session_name: #{Bor.str(@app.session_name)}, https: #{@app.https?},
                    defaults: #{Bor.str(@app.default_headers)},
                }
                let client = http.ClientReactorConfig.default().with_allow_http(true).with_allow_private_ips(true)
                let options = http.ServeOptions { config: http.Config { max_body: 268_435_456 } }
                let tunnels = bor.Tunnels.new()
                defer tunnels.release()
                scope {
                    let relay = fork { tunnels.run(rails) ?? std.sys.Stdio.eprintln("bor: WebSockets stopped working") }
                    defer tunnels.close()
                    let code = try {
                        provide {
                            sql.sqlite.Open(db, .{ busy_ms: 250 }), http.LiteralLookup, http.SseHub.None, http.WorkerLane.None, http.Ticker.None,
                        } {
                            provide { http.PipeLane.Live(http.PipeConfig { client }), Web(keys, rails, std.sys.Env.var("BOR_TRACE") is .Some(_), tunnels) } {
                                let listener = http.listen_reuseport_on(if public { http.ANY_ADDR } else { http.LOOPBACK }, port)?
                                defer std.sys.Net.close_quiet(move listener)
                                http.serve_exchange_on(listener, options)?
                            }
                        }
                        0u8
                    } catch {
                        std.sys.IoError { .. } => fatal("cannot listen on port $port"),
                        _ => fatal("cannot open the database $db"),
                    }
                    tunnels.close()
                    relay.join_ok()
                    code
                }
            }
        }
      BLOOD
    end
  end
end
