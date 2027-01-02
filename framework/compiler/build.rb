require "erb"
require "etc"
require "fileutils"
require "openssl"
require_relative "core"
require_relative "models"
require_relative "web"
require_relative "routes"
require_relative "i18n"
require_relative "zones"
require_relative "headers"
require_relative "middleware"
require_relative "relations"
require_relative "settings"
require_relative "timezones"
require_relative "writes"
require_relative "forms"
require_relative "gather"
require_relative "reports"
require_relative "selves"
require_relative "json"
require_relative "jsonwrites"
require_relative "signed"
require_relative "secure"
require_relative "jobs"
require_relative "gids"
require_relative "defaults"
require_relative "records"
require_relative "kept"
require_relative "merge"
require_relative "share"
require_relative "cache"
require_relative "cachetimes"
require_relative "grouped"
require_relative "sgids"
require_relative "asked"
require_relative "owners"
require_relative "names"
require_relative "upserts"
require_relative "recalled"
require_relative "storage"
require_relative "sqltext"
require_relative "links"
require_relative "clocks"
require_relative "streams"
require_relative "answers"
require_relative "policies"
require_relative "gates"
require_relative "quiet"
require_relative "dbsessions"
require_relative "squeeze"
require_relative "stores"
require_relative "own_db"
require_relative "inquiry"
require_relative "csp_blocks"
require_relative "controller_config"
require_relative "browser_gate"
require_relative "forgery82"
require_relative "pathnames"
require_relative "direct_routes"
require_relative "encodings"
require_relative "uri_join"
require_relative "http_auths"
require_relative "config_ru"
require_relative "current_supers"
require_relative "targets"
require_relative "known"
require_relative "plain"
require_relative "carried"
require_relative "filled"
require_relative "assets"
require_relative "steady"
require_relative "rich"
require_relative "overrides"
require_relative "values"
require_relative "ranges"
require_relative "openranges"
require_relative "decimals"
require_relative "chains"
require_relative "events"
require_relative "memos"
require_relative "bound"
require_relative "fragments"
require_relative "cookieless"
require_relative "orders"
require_relative "cookie_ends"
require_relative "tongues"
require_relative "batches"
require_relative "told_loaded"
require_relative "runs"
require_relative "kept_ranges"
require_relative "strict_loads"
require_relative "own_lists"
require_relative "identity_hashes"
require_relative "time_formats"
require_relative "schema_json"
require_relative "rendered_strings"
require_relative "posted"

module Bor
  # Writes the Blood package for an app.
  class Build
    ROOT = File.expand_path("..", __dir__)
    attr_reader :skipped, :table, :left, :partly
    def initialize(app) = @app = app

    def source
      c = Compiler.new(@app)
      table = nil
      @skipped = {}
      if (why = @app.guarded)
        @app.routes.each { |r| @skipped[r] = Unsupported.new("not compiled, so that nothing goes round it: #{why}", "config") }
      end
      if (only = ENV["BOR_ONLY"]) # for work on the compiler
        @app.routes.each { |r| @skipped[r] ||= Unsupported.new("left out by BOR_ONLY") unless "#{r} #{r.controller}##{r.action}".match?(Regexp.new(only)) }
      end
      @partly = {}
      probe
      # A route that does not compile is left to the engine, with the reason kept for `bor check`.
      begin
        c.run do
          table = @app.routes.filter_map do |r|
            next if @skipped.key?(r)
            @trying = r
            r.controller == "rails/health" ? [r, nil] : [r, c.action(r)]
          rescue Blocked, Refused
            raise
          rescue Unsupported, StandardError, SystemStackError => e
            raise if !e.is_a?(Unsupported) && ENV["BOR_FAULTS"]
            # Left out at its place; the next pass is without it. A fault in the compiler costs the route it was at.
            @skipped[r] = e.is_a?(Unsupported) ? e : Unsupported.new("a fault in the compiler: #{e.class}: #{e.message.lines.first.to_s.strip[0, 100]}", e.backtrace.to_a.first.to_s[/\w+\.rb:\d+/])
            File.write(ENV["BOR_PASSES"], "  left out: #{r} #{@skipped[r].message[0, 150]} #{@skipped[r].at}\n", mode: "a") if ENV["BOR_PASSES"]
            c.once_more
            nil
          end
          # What comes now belongs to no route: a fault in it is not laid at the door of the last one.
          @trying = nil
          c.around(table, @blocked)
        end
      rescue Blocked => e
        # Something that stands before every page cannot be compiled: then no page is.
        @app.routes.each { |r| @skipped[r] = Unsupported.new("not compiled, so that nothing goes round it: #{e.message}", e.at || "config") }
        @blocked = e
        c = Compiler.new(@app)
        retry
      rescue Refused => e
        File.write(ENV["BOR_PASSES"], "  refused: #{e.message[0, 200]} #{e.at}, #{e.routes.size} routes\n", mode: "a") if ENV["BOR_PASSES"]
        e.routes.each { |r| @skipped[r] = e }
        c = Compiler.new(@app)
        retry
      rescue Unsupported, StandardError, SystemStackError => e
        File.write(ENV["BOR_PASSES"], "  started over: #{e.class} #{e.message[0, 200]} #{e.at if e.respond_to?(:at)} #{(e.backtrace || [])[0, 4].join(" ")}\n", mode: "a") if ENV["BOR_PASSES"]
        # A fault in the compiler costs the route it was at, not the build.
        unless e.is_a?(Unsupported)
          raise if @trying.nil? || @skipped.key?(@trying) || ENV["BOR_FAULTS"]
          e = Unsupported.new("a fault in the compiler: #{e.class}: #{e.message.lines.first.to_s.strip[0, 100]}", e.backtrace.to_a.first.to_s[/\w+\.rb:\d+/])
        end
        raise e if @trying.nil?
        @skipped[@trying] = e
        c = Compiler.new(@app)
        retry
      end
      @table = table
      @partly.select! { |r, _| table.any? { |x, _| x.equal?(r) } }
      @left = c.left
      c.program(table)
    end

    # A large app: each route is tried on its own first, several at a time, so that the ones that do not compile are
    # known before the ones that do are compiled together.
    # Nothing in the compiler rescues this one.
    class TooLong < Exception; end # rubocop:disable Lint/InheritException
    # Runs the block for so many seconds of this process's own work: a machine that is busy with something else must not
    # decide which routes are compiled.
    def self.at_most(seconds)
      clock = -> { Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) }
      from, here, over, lock = clock.call, Thread.current, false, Mutex.new
      watch = Thread.new do
        sleep 0.2 until over || clock.call - from > seconds
        lock.synchronize { here.raise(TooLong) unless over }
      end
      yield
    ensure
      lock.synchronize { over = true }
      watch.kill
    end
    LONGEST = Integer(ENV["BOR_LONGEST"] || 240)
    # A share of the routes is tried by one compiler, controllers whole, so that what they have in common (the layout,
    # the helpers, the models) is compiled once for all of them. One that does not compile is left out at its place, and
    # the next pass goes on without it.
    def probe
      left = @app.routes.reject { @skipped.key?(_1) || _1.controller == "rails/health" }
      n = Integer(ENV.fetch("BOR_JOBS") { [Etc.nprocessors - 1, 1].max.clamp(1, 4).to_s })
      parts = Array.new(n) { [] }
      left.group_by(&:controller).values.sort_by { -_1.size }.each { |rs| parts.min_by(&:size).concat(rs) }
      parts.reject(&:empty?).map { |part|
        out, into = IO.pipe
        out.binmode
        pid = fork do
          out.close
          into.binmode
          Marshal.dump(try_together(part).map { |r, why| [@app.routes.index(r), why] }, into)
          into.close
          exit!(0)
        end
        into.close
        [pid, out]
      }.each do |pid, out|
        Marshal.load(out).each do |i, why|
          if why && why[0] == :partly then @partly[@app.routes[i]] = why[1]
          elsif why
            @skipped[@app.routes[i]] = Unsupported.new(*why)
            File.write(ENV["BOR_PASSES"], "  left out: #{@app.routes[i]} #{why[0].to_s[0, 200]} #{why[1]}\n", mode: "a") if ENV["BOR_PASSES"]
          end
        end
        Process.wait(pid)
      end
    end
    # { route => why not, [:partly, what is left to Rails], or nil }
    def try_together(part)
      no, said = {}, {}
      begin
        c = Compiler.new(@app)
        c.run do
          said.clear
          part.each do |r|
            next if no.key?(r)
            began = Process.clock_gettime(Process::CLOCK_MONOTONIC)
            Build.at_most(LONGEST) { c.action(r) }
            left = c.left_by(r)
            said[r] = left.any? ? [:partly, left] : nil
            File.write(ENV["BOR_TIMES"], "#{(Process.clock_gettime(Process::CLOCK_MONOTONIC) - began).round(1)} #{r} #{r.controller}##{r.action}\n", mode: "a") if ENV["BOR_TIMES"]
          rescue Unsupported => e
            no[r] = [e.message, e.at]
            c.once_more
          rescue StandardError, SystemStackError => e
            no[r] = ["a fault in the compiler: #{e.class}: #{e.message.lines.first.to_s.strip[0, 100]}", e.backtrace.to_a.first.to_s[/\w+\.rb:\d+/]]
            c.once_more
          rescue TooLong
            no[r] = ["more than #{LONGEST} seconds to compile", r.controller]
            raise
          end
        end
      rescue TooLong
        # It was stopped anywhere: that compiler is not to be used again.
        retry
      rescue Unsupported => e
        # Together their kinds never settle: each by itself, then.
        raise if part.size == 1
        return part.each_slice([part.size / 2, 1].max).map { |half| try_together(half - no.keys) }.reduce(no) { |a, b| a.merge(b) }
      end
      said.merge(no)
    rescue Unsupported => e
      part.to_h { |r| [r, no[r] || [e.message, e.at]] }
    end
    FILE = 1024 * 1024
    def in_files(s)
      files = [+""]
      s.split(/^(?=(?:pub )?fn )/).each do |f|
        files << +"/// Written by the compiler. Change the app, not this file.\nnamespace app\n\n" if files.last.bytesize + f.bytesize > FILE && files.last.bytesize > 200
        files.last << f
      end
      files
    end
    # Brotli's own library is linked only where the app's stack packs answers with it (squeeze.rb).
    def brotli_linked? = Rails.application.middleware.any? { _1.name == "Rack::Brotli" }
    # On macOS the headers of the libraries not in the system's own SDK are Homebrew's, and Blood reads only a package's
    # own files: they are copied in, and the package links from Homebrew's folder. Nothing on Linux.
    def self.macos(dir, headers)
      return "" unless RUBY_PLATFORM.include?("darwin")
      FileUtils.mkdir_p("#{dir}/include")
      headers.each do |h|
        from = "/opt/homebrew/include/#{h}"
        raise "#{h} is not in /opt/homebrew/include: brew install the library it is of" unless File.exist?(from)
        FileUtils.cp_r(File.realpath(from), "#{dir}/include/#{h}", dereference_root: true)
      end
      %(\n        macos: Link { include_dirs: ["include"], ld_flags: ["-L/opt/homebrew/lib"] })
    end
    def write(dir)
      FileUtils.mkdir_p(dir)
      FileUtils.cp(Dir["#{ROOT}/runtime/*.{blood,c}"], dir)
      # One of the two database layers; both have the same calls.
      FileUtils.mv("#{dir}/db_pg.c", "#{dir}/db.c") if @app.adapter == :pg
      FileUtils.rm_f("#{dir}/db_pg.c")
      File.write("#{dir}/package.blood", format(File.read("#{ROOT}/runtime/package.blood.in"), more_c: brotli_linked? ? ', "brotli.c"' : "", more_libs: brotli_linked? ? ', "brotlienc"' : "", db: @app.adapter == :pg ? "pq" : "sqlite3", macos: Build.macos(dir, ["openssl", *(%w[libpq-fe.h postgres_ext.h pg_config_ext.h] if @app.adapter == :pg), *("brotli" if brotli_linked?)]), url: "https://github.com/HarryMattocks/blood-engine", rev: ENV.fetch("BOR_REV") { File.read("#{ROOT}/../ENGINE_REV").strip }))
      Secure.sources(dir) if defined?(Secure)
      @app.asks_at = File.expand_path("#{dir}/facts.json")
      # The program is one namespace in as many files as it takes: Blood reads none longer than 16 MiB.
      FileUtils.rm_f(Dir["#{dir}/app*.blood"])
      in_files(source).each_with_index { |s, i| File.write("#{dir}/app#{"_#{i + 1}" if i.positive?}.blood", s) }
      # What the program asks the app when it starts: questions only, never an answer.
      File.write("#{dir}/facts.json", @app.facts.to_json)
    end
  end

  class Compiler
    def program(table)
      models = (@models_used || {}).keys
      arrays([:obj, "x"])
      arrays(:str)
      arrays([:opt, :str])
      fields = ["rt: rt.Rt", "inner: std.bytes.Bytes"]
      fresh = ["rt: move r", "inner: std.bytes.Bytes.new()"]
      reset = ["cx.rt.reset()", "cx.inner.clear()"]
      fields.push("facts: rt.Facts", "mw: rt.Mw")
      fresh.push("facts: rt.Facts.new(conf.clone())", "mw: rt.Mw.new()")
      models.each { |m| fields << "r_#{flat(m).underscore}: Vec<R_#{flat(m)}>"; fresh << "r_#{flat(m).underscore}: []"; reset << "cx.r_#{flat(m).underscore}.truncate(0)" }
      @arrays.each { |n, b| fields << "a_#{n}: Vec<Vec<#{b}>>"; fresh << "a_#{n}: []"; reset << "cx.a_#{n}.truncate(0)" }
      places = {}
      @ivars.each { |(cls, n), t| next unless t; f = ivar_name(cls, n); next if places[f]; places[f] = true; fields << "#{f}: #{blood(opt(t))}"; fresh << "#{f}: #{zero(opt(t))}"; reset << "cx.#{f} = #{zero(opt(t))}" }
      kept_fields.each { |f, t| fields << "#{f}: #{t}"; fresh << "#{f}: .None" }
      # Pools of objects, tuples and hashes, and what the constants made of them, which stays (objects.rb).
      more = state
      fields.concat(more[0]); fresh.concat(more[1]); reset.concat(more[2]); keeping(fields, fresh, reset)
      out = ["/// Written by the compiler. Change the app, not this file.", "namespace app", "", "pub struct Cx { #{fields.join(", ")} }", ""]
      models.each { out.concat(struct(_1)) }
      out.concat(more[3])
      @arrays.each { |n, b| out << "fn Vec_new_#{n}(mut a: Vec<Vec<#{b}>>, xs: [#{b}]) -> u32 { a.push(xs.to_vec())" << "(a.len() - 1).to_u32() }" }
      @field_kinds = fields.to_h { _1.split(": ", 2) }
      code, renamed = merged(@fns.values.compact.map(&:flatten).reject(&:empty?))
      texts_in_place!(code)
      code = code.gsub(/cx\.a_(\w+?)_new\(\[/) { "Vec_new_#{$1}(mut cx.a_#{$1}, [" }
      out << code
      out.concat(here_function)
      out.concat(page_parts(renamed))
      out << HELPERS
      out.concat(dispatch(table.map { |r, f| [r, f && renamed.fetch(f, f)] }))
      hdr = "x-frame-options: SAMEORIGIN\r\nx-xss-protection: 0\r\nx-content-type-options: nosniff\r\nx-permitted-cross-domain-policies: none\r\nreferrer-policy: strict-origin-when-cross-origin\r\n"
      out << learned
      out << "fn forget(mut cx: Cx) needs { rt.Sqlite } { #{kept_fields.map { |f, _| "cx.#{f} = .None" }.join("\n")}\ncx.rt.cache_forget()\ncx.rt.own_forget() }"
      out << main_for(MAIN).sub("%PG%", pg?.to_s).sub("%STAGED%", chained?.to_s).sub("%STATIC%", Rails.application.middleware.any? { _1.name == "ActionDispatch::Static" }.to_s).sub("%REPORTS%", (respond_to?(:reports, true) ? reports : 0).to_s).sub("%KINDS%") { "[#{Mime::EXTENSION_LOOKUP.keys.map { |k| q(k.to_s) }.join(", ")}]" }.sub("%WANTED%") { "[#{(@headers || {}).keys.map { |h| q(h) }.join(", ")}]" }.sub("%ROUTES%", table.size.to_s).sub("%HEALTH%") { health(table) }.sub("%FRESH%", fresh.join(", ")).sub("%RESET%", reset.join("\n    ")).sub("%SESSION%") { q(@app.session_name) }.sub("%HTTPS%", @app.https?.to_s).sub("%HSTS%", @app.hsts?.to_s).sub("%REDIRECT%", @app.redirects_http?.to_s).sub("%DEFAULTS%") { q(hdr) }.sub("%WORDS%") { words_start }.sub("%BLOB%") { q(blob) }.sub("%DB_FILE%") { q(db_file_default) }.sub("%KEEPS_ALL%") { keeps_all_formats?.to_s }
      indent(out.join("\n"))
    end
    # Every literal text in the program is one that this pass put in its place. A place out of an earlier pass (code that
    # was remembered) would show some other text: then there is no program, and Rails answers everything.
    def texts_in_place!(code)
      right = @literals.values.to_h { [_1, true] }
      code.scan(/\brt\.S \{ v: (\d+) \}/) do |(v)|
        next if v == "0" || right.key?(v.to_i)
        at = code[0, $~.begin(0)].rindex(/^(?:pub )?fn (\w+)/) && $1
        raise "a text that is not in its place, in #{at}: the compiler remembered code from an earlier pass"
      end
    end
    # Whether a request is for a health page, as a test in Blood.
    def health(table)
      paths = table.filter_map { |r, _| "/#{r.segs.join("/")}" if r.controller == "rails/health" }
      paths.empty? ? "false" : paths.map { "std.bytes.eq(req.path(), #{q(_1)})" }.join(" || ")
    end
    # Easier to read when something has to be looked up.
    def indent(s)
      d = 0
      s.lines.map { |l| t = l.strip; o = t.gsub(/"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])+'/, ""); d -= 1 if o.start_with?("}"); r = "  " * d.clamp(0, 12) + t; d += o.count("{") - o.count("}") + (o.start_with?("}") ? 1 : 0); r }.join("\n") + "\n"
    end

    HELPERS = <<~BLOOD
      fn join_texts(mut cx: Cx, list: u32, by: rt.S) -> rt.S {
      let at = cx.rt.begin()
      for i in 0..cx.a_rt_s[list.to_u64()].len() {
      if i > 0 { cx.rt.add(by) }
      cx.rt.add(cx.a_rt_s[list.to_u64()][i])
      }
      cx.rt.done(at)
      }
      fn texts_there(mut cx: Cx, list: u32) -> u32 {
      let out = Vec_new_rt_s(mut cx.a_rt_s, [])
      for i in 0..cx.a_option_rt_s[list.to_u64()].len() {
      if cx.a_option_rt_s[list.to_u64()][i] is .Some(x) { cx.a_rt_s[out.to_u64()].push(x) }
      }
      out
      }
      fn human(mut cx: Cx, s: rt.S) {
      let at = cx.rt.begin()
      cx.rt.add(s)
      let end = cx.rt.begin()
      for i in at..end { if cx.rt.text.byte(i) == '_' { cx.rt.text.set(i, ' ') } }
      if end > at { let c = cx.rt.text.byte(at)
      if c >= 'a' && c <= 'z' { cx.rt.text.set(at, c - 32) } }
      }
      fn url_part(mut cx: Cx, s: rt.S) -> rt.S { cx.rt.path_part(s) }
      fn form_part(mut cx: Cx, s: rt.S) -> rt.S { cx.rt.query_part(s) }
      fn split_words(mut cx: Cx, s: rt.S, into: u32) {
      let i = s.from()
      let end = i + s.len()
      while i < end {
      while i < end && (cx.rt.text.byte(i) == ' ' || (cx.rt.text.byte(i) >= 9 && cx.rt.text.byte(i) <= 13) || cx.rt.text.byte(i) == 0) { i += 1 }
      let from = i
      while i < end && !(cx.rt.text.byte(i) == ' ' || (cx.rt.text.byte(i) >= 9 && cx.rt.text.byte(i) <= 13) || cx.rt.text.byte(i) == 0) { i += 1 }
      if i > from { cx.a_rt_s[into.to_u64()].push(rt.S.at(from, i - from)) }
      }
      }
      fn split_on(mut cx: Cx, s: rt.S, by: rt.S, into: u32) {
      if by.len() == 1 && cx.rt.text.byte(by.from()) == ' ' { return split_words(mut cx, s, into) }
      let i = s.from()
      let end = i + s.len()
      while i <= end && by.len() > 0 {
      let k = cx.rt.find(s, by, i)
      cx.a_rt_s[into.to_u64()].push(rt.S.at(i, k - i))
      if k >= end { break }
      i = k + by.len()
      if i == end { break }
      }
      // Empty ones at the end are dropped, as in Ruby.
      while cx.a_rt_s[into.to_u64()].len() > 0 && cx.a_rt_s[into.to_u64()][cx.a_rt_s[into.to_u64()].len() - 1].len() == 0 { let _ = try cx.a_rt_s[into.to_u64()].pop() }
      }
      // Float#to_s. Very large and very small ones Ruby writes with an exponent of its own: those are Rails'.
      fn float_str(mut cx: Cx, f: f64) -> rt.S fails { rt.Raise } {
      let a = std.f64.abs(f)
      if !(a < 1.0e15) || (a < 0.0001 && a != 0.0) { fail cx.rt.elsewhere("a number written with an exponent") }
      let s = "$f"
      cx.rt.str(if s.contains(".") { s } else { "$s.0" })
      }
      fn float_text(mut cx: Cx, f: f64) {
      let s = "$f"
      cx.rt.lit(s)
      if !s.contains(".") && !s.contains("e") && !s.contains("n") { cx.rt.lit(".0") }
      }
    BLOOD

    MAIN = <<~'BLOOD'
      fn answer(mut cx: Cx, req: http.Request, _first: rt.Config) -> http.Response needs { rt.Sqlite, crypt.Ssl, std.sys.Clock, std.sys.Fs, std.sys.Stdio } {
      %RESET%
      // The settings as the app has them where it is served.
      let conf = cx.facts.conf.clone()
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
      let a = cx.rt.finish(conf)?
      // 0 is how the front is told "Rails'": an action never means to answer with it. One that does has worked out
      // a status this program took for none; Rails answers, and the log says which action it was.
      if a.status == 0 { cx.rt.err_msg = "an answer with no status"
      cx.rt.place = "(${cx.rt.action})" }
      cx.rt.keep()?
      // The request is this program's to answer: what it wrote to the cache is written now.
      cx.rt.cache_keep()
      rt.w_jobs_keep(mut cx.rt, mut cx.w)
      a
      } catch { rt.Raise { .. } => {
      cx.rt.undo_tx()
      // What the request did to the cache at once is taken back, for Rails to do again.
      cx.rt.cache_undo()
      // With the engine behind us, what is not ours is handed over: status 0 says so to the front.
      cx.rt.passed()
      if conf.engine && cx.rt.passes() { http.Response { status: 0, content_type: "", headers: "", body: .Empty } } else { cx.rt.failed_answer(conf) }
      } }
      rt.Sqlite.leave()
      if conf.log { std.sys.Stdio.eprintln("${cx.rt.method} ${cx.rt.path} ${done.status} ${(std.sys.Clock.now() - cx.rt.started) / 1000}us${if done.status == 0 { " to Rails: ${cx.rt.err_msg} ${cx.rt.place}" } else { "" }}") }
      done
      }

      layer Web(state: std.sync.Shared<std.sync.Mutex<Cx>>, conf: rt.Config): http.Exchange needs { rt.Sqlite, crypt.Ssl, std.sys.Clock, std.sys.Fs, std.sys.Stdio } {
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

      layer Compiled(state: std.sync.Shared<std.sync.Mutex<Cx>>, conf: rt.Config, usable: bool): front.App needs { rt.Sqlite, crypt.Ssl, std.sys.Clock, std.sys.Fs, std.sys.Stdio } {
      fn answer(mut req: http.Request) -> http.Response {
      // The health page says that the whole app is up, so the engine gives it.
      if %HEALTH% { return http.Response { status: 0, content_type: "", headers: "", body: .Empty } }
      // A file in public/ comes before any route, as Rails has it: the engine gives it.
      if %STATIC% && (req.method() is .Get || req.method() is .Head) && rt.public_shadows(req.path(), conf) { return http.Response { status: 0, content_type: "", headers: "", body: .Empty } }
      state.with_mutex { mut cx => answer(mut cx, req, conf) }
      }
      fn any() -> bool { usable && state.with_mutex { mut cx => cx.facts.on } }
      fn forget() { if usable { state.with_mutex { mut cx => forget(mut cx) } } }
      fn learn(facts: [u8]) -> str { if usable { state.with_mutex { mut cx => learn(mut cx, facts) } } else { "-" } }
      }

      pub fn main() -> u8 {
      provide { std.sys.Host, crypt.Ssl, std.tasks.PoolTasks, rt.Sqlite, front.Sys } {
      // `server COMMAND` keeps the front and the app's own server running; `front` is the front; no word is this program alone.
      let role = front.role()
      if role == front.SUPERVISE { return front.supervise() }
      let engine = role == front.FRONT
      let port = std.num.parse_i64(std.sys.Env.var("PORT") ?? "3000") ?? return fatal("PORT is not a number")
      let hex = std.sys.Env.var("BOR_COOKIE_KEY") ?? ""
      if hex.is_empty() && !engine { return fatal("BOR_COOKIE_KEY is not set") }
      let path = std.sys.Env.var("DATABASE_PATH") ?? std.sys.Env.var("DATABASE_URL") ?? %DB_FILE%
      let db = rt.Sqlite.open(path)
      if db == 0 && !engine { return fatal("cannot open the database $path") }
      // Beside the engine nothing here is fatal: without the database or the keys, the engine answers everything.
      let usable = db != 0 && !hex.is_empty() && %ROUTES%u64 > 0 && (std.sys.Env.var("BOR_COMPILED") ?? "1") != "0"
      let r = rt.Rt.new(db)
      r.pg = %PG%
      r.whole = engine
      r.wanted = %WANTED%
      r.kinds = %KINDS%
      r.keeps_all = %KEEPS_ALL%
      r.staged = %STAGED%
      r.reports = %REPORTS%
      if std.sys.Env.var("BOR_SIGNED_KEY") is .Some(k) { r.signed_key = std.enc.hex_decode_vec(k) ?? return fatal("BOR_SIGNED_KEY is not hex") }
      r.text.push_str(%BLOB%)
      r.keep = r.text.len()
      %WORDS%
      let conf = rt.Config { cookie_key: std.enc.hex_decode_vec(hex) ?? return fatal("BOR_COOKIE_KEY is not hex"), session_name: %SESSION%, https: %HTTPS%, hsts: %HSTS%, redirect_http: %REDIRECT%, defaults: %DEFAULTS%,
      public_dir: std.sys.Env.var("PUBLIC_DIR") ?? "public", log: std.sys.Env.var("BOR_LOG") is .Some(_), engine }
      let state = std.sync.Shared.new_mutex(Cx { %FRESH% })
      if engine {
      let ended = provide { Compiled(state, conf, usable) } { front.worker() }
      std.sync.Shared.release_mutex(move state)
      return ended
      }
      // Alone, nothing is served before the app has been asked what it is here.
      if std.sys.Env.var("BOR_FACTS") is .None { front.Sys.setenv("BOR_FACTS", %ASK%) }
      let sent = front.Sys.facts_poll(0, 1)
      let facts = std.bytes.Bytes.zeroed(std.num.max(sent, 0).to_u64()).into_vec()
      if sent > 0 { front.Sys.facts_take(mut facts) }
      let why = if sent >= 0 { state.with_mutex { mut cx => learn(mut cx, facts) } } else { "the command in BOR_FACTS, which asks the app, gave nothing" }
      if !why.is_empty() { std.sync.Shared.release_mutex(move state)
      return fatal("the compiled routes cannot be used: $why") }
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

# build.rb APP OUT: run with the app's own bundle
if $0 == __FILE__
  # Minutes of the same work over and over: what Ruby's own compiler is for.
  RubyVM::YJIT.enable if defined?(RubyVM::YJIT) && RubyVM::YJIT.respond_to?(:enable)
  b = Bor::Build.new(Bor::App.new(ARGV[0]))
  b.write(ARGV[1])
  puts "compiled #{b.table.size} of #{b.table.size + b.skipped.size} routes#{", #{b.partly.size} of them with branches that are Rails'" if b.partly&.any?}"
  b.left.each_key { puts "  in part: #{_1}" } if ENV["BOR_LEFT"]
  b.skipped.group_by { |r, e| [e.message, e.at] }.sort_by { -_2.size }.first(Integer(ENV.fetch("TOP", 25))).each { |(m, at), rs| puts "#{rs.size.to_s.rjust(4)}  #{m}  (#{at}) e.g. #{rs[0][0]}" }
end
