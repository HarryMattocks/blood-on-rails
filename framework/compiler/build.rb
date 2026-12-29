require "erb"
require "fileutils"
require "openssl"
require_relative "core"
require_relative "models"
require_relative "web"

module Bor
  # Writes the Blood package for an app.
  class Build
    ROOT = File.expand_path("..", __dir__)
    def initialize(app) = @app = app

    def source
      c = Compiler.new(@app)
      table = nil
      c.run { table = @app.routes.map { |r| r.controller == "rails/health" ? [r, nil] : [r, c.action(r)] } }
      c.program(table)
    end

    def write(dir)
      FileUtils.mkdir_p(dir)
      FileUtils.cp(Dir["#{ROOT}/runtime/*.{blood,c}"], dir)
      File.write("#{dir}/package.blood", format(File.read("#{ROOT}/runtime/package.blood.in"), url: "https://github.com/HarryMattocks/blood-engine", rev: ENV.fetch("BOR_REV") { File.read("#{ROOT}/../ENGINE").strip }))
      File.write("#{dir}/app.blood", source)
    end
  end

  class Compiler
    def program(table)
      models = (@models_used || {}).keys
      arrays([:obj, "x"])
      fields = ["rt: rt.Rt", "inner: std.bytes.Bytes"]
      fresh = ["rt: move r", "inner: std.bytes.Bytes.new()"]
      reset = ["cx.rt.reset()", "cx.inner.clear()"]
      models.each { |m| fields << "r_#{Words.under(m)}: Vec<R_#{m}>"; fresh << "r_#{Words.under(m)}: []"; reset << "cx.r_#{Words.under(m)}.truncate(0)" }
      @arrays.each { |n, b| fields << "a_#{n}: Vec<Vec<#{b}>>"; fresh << "a_#{n}: []"; reset << "cx.a_#{n}.truncate(0)" }
      @ivars.each { |(cls, n), t| next unless t; f = "iv_#{cls.gsub(/\W/, "")}_#{n.to_s.delete("@")}"; fields << "#{f}: #{blood(opt(t))}"; fresh << "#{f}: .None"; reset << "cx.#{f} = .None" }
      out = ["/// Written by the compiler. Change the app, not this file.", "namespace app", "", "pub struct Cx { #{fields.join(", ")} }", ""]
      models.each { out.concat(struct(_1)) }
      @arrays.each { |n, b| out << "fn Vec_new_#{n}(mut a: Vec<Vec<#{b}>>, xs: [#{b}]) -> u32 { a.push(xs.to_vec())" << "(a.len() - 1).to_u32() }" }
      code = @fns.values.compact.flatten.join("\n")
      code = code.gsub(/cx\.a_(\w+?)_new\(\[/) { "Vec_new_#{$1}(mut cx.a_#{$1}, [" }
      out << code
      out << HELPERS
      out << "fn dispatch(mut cx: Cx) -> Option<i64> needs { #{NEEDS} } fails { rt.Raise } {" << "let n = cx.rt.segs.len()"
      table.each do |r, f|
        tests = r.segs.each_with_index.filter_map { |s, i| "cx.rt.is(#{i}, #{q(s)})" unless s.start_with?(":") }
        out << "if n == #{r.segs.size} && cx.rt.method == #{q(r.verb)}#{tests.map { " && #{_1}" }.join} {"
        r.segs.each_with_index { |s, i| out << "cx.rt.path_param(#{text(s[1..])}, #{i})" if s.start_with?(":") }
        out << (f ? "return #{f}(mut cx)?" : "cx.rt.lit(#{q(%(<!DOCTYPE html><html><body style="background-color: green"></body></html>))})\ncx.rt.ctype = \"text/html; charset=utf-8\"\nreturn .None") << "}"
      end
      out << "fail cx.rt.raise(.NotFound, \"no route\")" << "}"
      hdr = "x-frame-options: SAMEORIGIN\r\nx-xss-protection: 0\r\nx-content-type-options: nosniff\r\nx-permitted-cross-domain-policies: none\r\nreferrer-policy: strict-origin-when-cross-origin\r\n"
      out << MAIN.sub("%FRESH%", fresh.join(", ")).sub("%RESET%", reset.join("\n    ")).sub("%SESSION%") { q(@app.session_name) }.sub("%HTTPS%", @app.https?.to_s).sub("%DEFAULTS%") { q(hdr) }.sub("%BLOB%") { q(blob) }
      indent(out.join("\n"))
    end
    # Easier to read when something has to be looked up.
    def indent(s)
      d = 0
      s.lines.map { |l| t = l.strip; o = t.gsub(/"(\\.|[^"\\])*"/, ""); d -= 1 if o.start_with?("}"); r = "    " * [d, 0].max + t; d += o.count("{") - o.count("}") + (o.start_with?("}") ? 1 : 0); r }.join("\n") + "\n"
    end

    HELPERS = <<~BLOOD
      fn human(mut cx: Cx, s: rt.S) {
      let at = cx.rt.begin()
      cx.rt.add(s)
      let end = cx.rt.begin()
      for i in at..end { if cx.rt.text.byte(i) == '_' { cx.rt.text.set(i, ' ') } }
      if end > at { let c = cx.rt.text.byte(at)
      if c >= 'a' && c <= 'z' { cx.rt.text.set(at, c - 32) } }
      }
      fn url_part(mut cx: Cx, s: rt.S) -> rt.S {
      let t = cx.rt.owned(s)
      let o = ""
      std.enc.push_percent(mut o, t, .Component)
      cx.rt.str(o)
      }
      fn float_text(mut cx: Cx, f: f64) {
      let s = "$f"
      cx.rt.lit(s)
      if !s.contains(".") && !s.contains("e") && !s.contains("n") { cx.rt.lit(".0") }
      }
    BLOOD

    MAIN = <<~'BLOOD'
      fn answer(mut cx: Cx, req: http.Request, conf: rt.Config) -> http.Response needs { rt.Sqlite, std.sys.Random, std.sys.Clock, std.sys.Fs, std.sys.Stdio } {
      %RESET%
      cx.rt.started = std.sys.Clock.now()
      cx.rt.now = std.sys.Clock.wall().ns / 1000
      let done = try {
      cx.rt.open(req, conf)?
      // A browser that is too old gets the page in public/.
      if dispatch(mut cx)? is .Some(s) {
      cx.rt.status = s.to_u16()
      cx.rt.ctype = "text/html; charset=utf-8"
      let page = std.sys.Fs.read_text("${conf.public_dir}/406-unsupported-browser.html") ?? ""
      cx.rt.out.clear()
      cx.rt.lit(page)
      }
      cx.rt.finish(conf)?
      } catch { rt.Raise { .. } => cx.rt.failed_answer(conf) }
      if conf.log { std.sys.Stdio.eprintln("${cx.rt.method} ${cx.rt.path} ${done.status} ${(std.sys.Clock.now() - cx.rt.started) / 1000}us") }
      done
      }

      layer Web(state: std.sync.Shared<std.sync.Mutex<Cx>>, conf: rt.Config): http.Exchange needs { rt.Sqlite, std.sys.Clock, std.sys.Random, std.sys.Fs, std.sys.Stdio } {
      fn routes(mut _b: http.RouterBuilder) fails { http.RouteConflict } {}
      fn handle(_meta: http.RequestMeta, mut req: http.Request, _body: http.CompletedBody) -> http.Outcome {
      if rt.public_file(req.path(), conf) is .Some(f) { return .Reply(f) }
      .Reply(state.with_mutex { mut cx => answer(mut cx, req, conf) })
      }
      }

      fn fatal(why: str) -> u8 needs { std.sys.Stdio } {
      std.sys.Stdio.eprintln("blood on rails: $why")
      1
      }

      pub fn main() -> u8 {
      provide { std.sys.Host, std.tasks.PoolTasks, rt.Sqlite } {
      let port = std.num.parse_i64(std.sys.Env.var("PORT") ?? "3000") ?? return fatal("PORT is not a number")
      let .Some(hex) = std.sys.Env.var("BOR_COOKIE_KEY") else { return fatal("BOR_COOKIE_KEY is not set") }
      let path = std.sys.Env.var("DATABASE_PATH") ?? "storage/production.sqlite3"
      let db = rt.Sqlite.open(path)
      if db == 0 { return fatal("cannot open the database $path") }
      let r = rt.Rt.new(db)
      r.text.push_str(%BLOB%)
      r.keep = r.text.len()
      let conf = rt.Config { cookie_key: std.enc.hex_decode_vec(hex) ?? return fatal("BOR_COOKIE_KEY is not hex"), session_name: %SESSION%, https: %HTTPS%, defaults: %DEFAULTS%,
      public_dir: std.sys.Env.var("PUBLIC_DIR") ?? "public", log: std.sys.Env.var("BOR_LOG") is .Some(_) }
      let state = std.sync.Shared.new_mutex(Cx { %FRESH% })
      let code = try {
      provide { http.LiteralLookup, http.SseHub.None, http.WorkerLane.None, http.Ticker.None, http.PipeLane.None, Web(state, conf) } {
      let listener = http.listen_reuseport_on(if std.sys.Env.var("BOR_BIND") is .Some(_) { http.ANY_ADDR } else { http.LOOPBACK }, port.to_u16())?
      defer std.sys.Net.close_quiet(move listener)
      http.serve_exchange_on(listener, http.ServeOptions { config: http.Config { max_body: 268_435_456 } })?
      }
      0u8
      } catch { _ => fatal("cannot listen on port $port") }
      std.sync.Shared.release_mutex(move state)
      code
      }
      }
    BLOOD
  end
end

if $0 == __FILE__
  begin
    Bor::Build.new(Bor::App.new(ARGV[0])).write(ARGV[1])
    puts "compiled"
  rescue Bor::Unsupported => e
    abort "#{e.at}: not supported yet: #{e.message}"
  end
end
