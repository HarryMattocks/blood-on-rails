# lab.rb FILE OUT: compiles the methods `case_0`, `case_1`, ... of the module Lab in FILE, each on its own, and writes a
# Blood program to OUT that prints what each gives, one line a case. `ruby FILE` prints the same lines from CRuby, so
# the two can be compared. Run inside an app's bundle (any app will do: the cases use plain Ruby only).
#
# A line is `N value`. A case the compiler refuses prints `N refused`, and one that fails while running `N raise`.
require_relative "../compiler/build"

module Bor
  class Lab
    def initialize(app, file) = (@app, @file = app, File.expand_path(file))

    def source
      load @file
      names = ::Lab.singleton_methods(false).grep(/\Acase_\d+\z/).sort_by { _1.to_s[/\d+/].to_i }
      refused = {}
      c = nil
      begin
        c = Compiler.new(@app)
        @fns = {}
        c.run { names.each { |n| next if refused[n]; @at = n; @fns[n] = c.lab_case(n) }; @at = nil; c.around([], nil) }
      rescue Unsupported, StandardError, SystemStackError => e
        raise if @at.nil? || refused[@at]
        refused[@at] = "#{e.class == Unsupported ? "" : "#{e.class}: "}#{e.message.gsub(/\s+/, " ")[0, 140]} (#{e.respond_to?(:at) && e.at ? e.at.to_s.split("/").last : e.backtrace.grep(/compiler/).first.to_s[/\w+\.rb:\d+/]})"
        retry
      end
      @refused = refused
      src = c.program([])
      head = src[0, src.index("pub fn main() -> u8 {")]
      fresh = src[/let state = std\.sync\.Shared\.new_mutex\((Cx \{ .*? \})\)\n/m, 1] or raise "no state in the program"
      reset = src[/^fn answer\(mut cx: Cx[^\n]*\{\n(.*?\n)\s*\/\/ The settings as the app has them/m, 1] or raise "no reset in the program"
      blob = src[/r\.text\.push_str\((".*")\)\n/, 1]
      runs = names.map do |n|
        i = n.to_s[/\d+/]
        next "fn lab_run_#{i}(mut cx: Cx) needs { #{Compiler::NEEDS}, std.sys.Stdio } {\n    let _ = try std.sys.Stdio.write_out(\"#{i} refused\\n\")\n}" if refused[n]
        name, type = @fns[n]
        # Two cases that read the same are one function in the program (merge.rb).
        name = (c.instance_variable_get(:@merged) || {}).fetch(name, name)
        show = case c.blood(type)
               when "rt.S" then "cx.rt.owned(x)"
               when "Option<rt.S>" then "(match x { .Some(s) => cx.rt.owned(s), .None => \"nil\" })"
               when "Option<i64>", "Option<bool>", "Option<f64>" then "(match x { .Some(s) => \"$s\", .None => \"nil\" })"
               else "\"$x\"" end
        call = type == :nil ? "let _ = #{name}(mut cx)?\n \"#{i} nil\"" : "let x = #{name}(mut cx)?\nlet v = #{show}\n \"#{i} $v\""
        "fn lab_run_#{i}(mut cx: Cx) needs { #{Compiler::NEEDS}, std.sys.Stdio } {\n    lab_reset(mut cx)\n    let line = try { #{call} } catch { rt.Raise { .. } => \"#{i} raise\" }\n    let _ = try std.sys.Stdio.write_out(\"$line\\n\")\n}"
      end
      # Each case is a function of its own, so that none of them is large.
      head + <<~BLOOD
        fn lab_reset(mut cx: Cx) needs { #{Compiler::NEEDS} } {
        #{reset}
        }
        #{runs.join("\n")}
        pub fn main() -> u8 {
        provide { std.sys.Host, crypt.Ssl, std.tasks.PoolTasks, rt.Sqlite, front.Sys } {
            let r = rt.Rt.new(0)
            r.text.push_str(#{blob})
            r.keep = r.text.len()
            let conf = rt.Config { cookie_key: [], session_name: "", https: false, hsts: false, redirect_http: false, defaults: "", public_dir: "", log: false, engine: false }
            let cx = #{fresh}
        #{names.map { "    lab_run_#{_1.to_s[/\d+/]}(mut cx)" }.join("\n")}
            0u8
        }
        }
      BLOOD
    end
    attr_reader :refused
  end

  class Compiler
    # A value as the text lab_want.rb prints for it.
    def lab_text(v)
      return from_ruby("nil") if v.type == :nil
      return from_ruby("") if v.type == :never
      return fan(v) { |x| settle(V.new(nil, :str, nil, [lab_text(x)])) } if any?(v.type)
      if opt?(v.type)
        v = held(v)
        r = tmp
        emit "let #{r}: rt.S = #{text("nil")}"
        code, x = lines { settle(V.new(nil, :str, nil, [lab_text(V.new("y#{r}", v.type[1]))])) }
        emit "if #{v.code} is .Some(y#{r}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{x.code}"
        emit "}"
        return V.new(r, :str)
      end
      case v.type
      when :str, :safe, :int, :bool then v
      when :sym then V.new(nil, :str, nil, [":", v])
      when :float then nope("a float as the result of a case")
      else
        # The text of each part is made before the whole is begun: one text is never made inside another.
        if arr?(v.type) || tup?(v.type)
          parts, code = gather do |add|
            if tup?(v.type) then spread(v, 0).each { add.(settle(V.new(nil, :str, nil, [lab_text(real(_1))]))) }
            elsif v.type[1] != :nil then walk(held(v)) { |x| add.(settle(V.new(nil, :str, nil, [lab_text(real(x))]))) } end
          end
          splice(code)
          return settle(V.new(nil, :str, nil, ["[", list_call(parts, Hashes::Rewritten.new(nil, [given(from_ruby(", "), Struct.new(:location).new(nil))], nil, :join), [given(from_ruby(", "), Struct.new(:location).new(nil))], true), "]"]))
        end
        if hash?(v.type)
          parts, code = gather { |add| walk(held(v)) { |k, x| add.(settle(V.new(nil, :str, nil, [settle(V.new(nil, :str, nil, [lab_text(k)])), "=>", settle(V.new(nil, :str, nil, [lab_text(real(x))]))]))) } }
          splice(code)
          return settle(V.new(nil, :str, nil, ["{", list_call(parts, Hashes::Rewritten.new(nil, [given(from_ruby(", "), Struct.new(:location).new(nil))], nil, :join), [given(from_ruby(", "), Struct.new(:location).new(nil))], true), "}"]))
        end
        nope("#{show(v.type)} as the result of a case")
      end
    end
    # One case as a function of its own.
    def lab_case(name)
      d = @app.find_def(::Lab, name, singleton: true) or raise Unsupported.new("no source for #{name}")
      key = [:lab, name]
      function(key, "lab_#{name}", file: d.file, kind: :module, mod: ::Lab) { @fn.def_node = d.node; settle(V.new(nil, :str, nil, [lab_text(real(body(d.node.body)))])) }
      ["lab_#{name}", ret(key)]
    end
  end
end

if $0 == __FILE__
  lab = Bor::Lab.new(Bor::App.new("."), ARGV[0])
  src = lab.source
  dir = File.dirname(File.expand_path(ARGV[1]))
  FileUtils.mkdir_p(dir)
  FileUtils.cp(Dir["#{Bor::Build::ROOT}/runtime/*.{blood,c}"], dir)
  FileUtils.rm_f("#{dir}/db_pg.c")
  File.write("#{dir}/package.blood", format(File.read("#{Bor::Build::ROOT}/runtime/package.blood.in"), more_c: "", more_libs: "", db: "sqlite3", macos: Bor::Build.macos(dir, ["openssl"]), url: "https://github.com/HarryMattocks/blood-engine", rev: ENV.fetch("BOR_REV") { File.read("#{Bor::Build::ROOT}/../ENGINE_REV").strip }))
  File.write(ARGV[1], src)
  lab.refused.each { |n, why| $stderr.puts "#{n}: #{why}" }
end
