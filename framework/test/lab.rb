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
      reset = src[/\{\n((?:    .*\n)*?)\s*\/\/ The settings as the app has them/, 1] or raise "no reset in the program"
      blob = src[/r\.text\.push_str\((".*")\)\n/, 1]
      runs = names.map do |n|
        i = n.to_s[/\d+/]
        next "    let _ = try std.sys.Stdio.write_out(\"#{i} refused\\n\")" if refused[n]
        name, type = @fns[n]
        show = case c.blood(type)
               when "rt.S" then "cx.rt.owned(x)"
               when "Option<rt.S>" then "(match x { .Some(s) => cx.rt.owned(s), .None => \"nil\" })"
               when "Option<i64>", "Option<bool>", "Option<f64>" then "(match x { .Some(s) => \"$s\", .None => \"nil\" })"
               else "\"$x\"" end
        call = type == :nil ? "let _ = #{name}(mut cx)?\n \"#{i} nil\"" : "let x = #{name}(mut cx)?\nlet v = #{show}\n \"#{i} $v\""
        "    {\n#{reset}    let line = try { #{call} } catch { rt.Raise { .. } => \"#{i} raise\" }\n    let _ = try std.sys.Stdio.write_out(\"$line\\n\")\n    }"
      end
      head + <<~BLOOD
        pub fn main() -> u8 {
        provide { std.sys.Host, crypt.Ssl, std.tasks.PoolTasks, rt.Sqlite, front.Sys } {
            let r = rt.Rt.new(0)
            r.text.push_str(#{blob})
            r.keep = r.text.len()
            let conf = rt.Config { cookie_key: [], session_name: "", https: false, hsts: false, redirect_http: false, defaults: "", public_dir: "", log: false, engine: false }
            let cx = #{fresh}
        #{runs.join("\n")}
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
        if arr?(v.type) || tup?(v.type)
          at = tmp
          emit "let #{at} = cx.rt.begin()"
          emit "cx.rt.add(#{text("[")})"
          first = tmp
          emit "let #{first} = true"
          one = ->(x) { emit "if #{first} { #{first} = false } else { cx.rt.add(#{text(", ")}) }"; add_text(settle(V.new(nil, :str, nil, [lab_text(real(x))]))) }
          if tup?(v.type) then spread(v, 0).each { one.(_1) } elsif v.type[1] != :nil then walk(held(v)) { |x| one.(x) } end
          emit "cx.rt.add(#{text("]")})"
          return hold("cx.rt.done(#{at})", :str)
        end
        if hash?(v.type)
          at = tmp
          emit "let #{at} = cx.rt.begin()"
          emit "cx.rt.add(#{text("{")})"
          first = tmp
          emit "let #{first} = true"
          walk(held(v)) { |k, x| emit "if #{first} { #{first} = false } else { cx.rt.add(#{text(", ")}) }"; add_text(settle(V.new(nil, :str, nil, [lab_text(k), "=>", lab_text(real(x))]))) }
          emit "cx.rt.add(#{text("}")})"
          return hold("cx.rt.done(#{at})", :str)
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
  File.write("#{dir}/package.blood", format(File.read("#{Bor::Build::ROOT}/runtime/package.blood.in"), db: "sqlite3", url: "https://github.com/HarryMattocks/blood-engine", rev: ENV.fetch("BOR_REV") { File.read("#{Bor::Build::ROOT}/../ENGINE").strip }))
  File.write(ARGV[1], src)
  lab.refused.each { |n, why| $stderr.puts "#{n}: #{why}" }
end
