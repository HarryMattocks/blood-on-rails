#!/usr/bin/env ruby
# frozen_string_literal: true

# Per-feature memory soak for Blood-on-Rails vs CRuby.
# Usage:
#   ruby engine/fuzz/soak.rb --cruby /path/to/ruby --engine /path/to/bor/bin/ruby [--n 2000] [--only cat1,cat2]
# Or worker mode (invoked internally):
#   SOAK_ONLY=tracepoint SOAK_N=2000 ruby engine/fuzz/soak.rb

def rss_kb
  File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1].to_i
rescue StandardError
  0
end

CASES = {
  "eval_def_locals" => ->(i) { eval("a = #{i}; b = a + 1; def __f; #{i}; end; __f") },
  "eval_same_str" => ->(_i) { eval("a = 1; b = a + 1; def __f; 42; end; __f") },
  "module_extend_self" => ->(i) { m = Module.new; m.extend(m); m.module_eval("def f; #{i}; end; f") },
  "module_extend_plain" => ->(_i) { m = Module.new; m.extend(m) },
  "refinements" => ->(i) {
    m = Module.new { refine(String) { define_method(:__r) { i } } }
    c = Class.new { using m; def go; "x".__r; end }
    c.new.go
  },
  "prepend_include" => ->(_i) {
    m = Module.new { def x; 1; end }
    c = Class.new { prepend m; include Module.new { def y; 2; end } }
    c.new.x + c.new.y
  },
  "tracepoint" => ->(_i) {
    tp = TracePoint.new(:call) { |_| }
    tp.enable { 1 + 1 }
  },
  "redef_op" => ->(_i) {
    c = Class.new { def +(o); o; end }
    o = c.new
    o + 1
    c.define_method(:+) { |x| x + 2 }
    o + 1
  },
  "struct_data" => ->(i) {
    s = Struct.new(:a, :b).new(i, i + 1)
    d = Data.define(:x, :y).new(i, i + 2)
    s.a + d.x
  },
  "const_anon_mod" => ->(i) {
    m = Module.new
    m.const_set(:C1, i)
    m.const_set(:C2, "v#{i}")
    m::C1
  },
  "method_missing" => ->(i) {
    c = Class.new { def method_missing(_m, *a); a[0]; end }
    c.new.send(:"mm_#{i % 50}", i)
  },
  "define_method_closure" => ->(i) {
    x = i
    c = Class.new { define_method(:go) { |y| x + y } }
    c.new.go(1)
  },
  "callcc" => ->(_i) {
    require "continuation"
    cc = nil; done = false
    callcc { |c| cc = c }
    unless done
      done = true
      cc.call
    end
  },
  "fiber_finished" => ->(i) {
    f = Fiber.new { Fiber.yield(i); i + 1 }
    f.resume; f.resume
  },
  "fiber_unfinished" => ->(_i) {
    f = Fiber.new { x = "abc" * 10; Fiber.yield(x); x }
    f.resume
  },
  "thread_finished" => ->(i) {
    return if i >= 200
    Thread.new { i + 1 }.value
  },
  "thread_unfinished" => ->(i) {
    return if i >= 50
    t = Thread.new { sleep 60 }
    t.kill
    t.join rescue nil
  },
  "symbols_to_sym" => ->(i) { "dyn_to_sym_#{i}".to_sym },
  "symbols_dsym" => ->(i) { :"dyn_dsym_#{i}" },
  "symbols_marshal" => ->(i) { Marshal.load(Marshal.dump("dyn_mar_#{i}".to_sym)) },
  "warnings" => ->(_i) { eval("a = 1; a = 2") },
  "object_id_weakmap" => ->(i) {
    o = Object.new
    id = o.object_id
    wm = ObjectSpace::WeakMap.new
    wm[o] = "v#{i}"
    id
  },
  "catch_tables" => ->(_i) { eval("begin; raise 'e'; rescue => e; e.message; ensure; 1; end") },
  "call_sites_eval" => ->(i) { eval("a = #{i}; a.to_s.size + a.abs + a.even?.to_s.size + a.odd?.to_s.size") },
  "autoload_anon" => ->(i) {
    m = Module.new
    m.autoload(:MissingConst, "/nonexistent_#{i}.rb")
  },
  "cref_scopes" => ->(i) {
    m = Module.new
    m.module_eval("module A; module B; X = #{i}; end; end; A::B::X")
  },
  "at_exit_not_run" => ->(i) {
    return if i >= 200
    at_exit { }
  },
}

if ENV["SOAK_ONLY"]
  cat = ENV["SOAK_ONLY"]
  n = (ENV["SOAK_N"] || 2000).to_i
  step = [n / 4, 1].max
  fn = CASES.fetch(cat)
  GC.start
  r0 = rss_kb
  samples = [r0]
  n.times do |i|
    fn.call(i)
    if (i + 1) % step == 0
      GC.start
      samples << rss_kb
    end
  end
  puts "#{cat}\t#{samples.join("\t")}\t#{samples.last - samples.first}"
  exit 0
end

# Orchestrator mode: run every category on CRuby and BOR, print comparison table.
require "optparse"
require "open3"

opts = {
  cruby: "/home/harry/.local/share/mise/installs/ruby/3.3.14/bin/ruby",
  engine: "/home/harry/.local/share/bor/out-neon/bin_leakfix/bin/ruby",
  n: 2000,
  only: nil,
  go: "1",
}
OptionParser.new do |o|
  o.on("--cruby PATH") { |v| opts[:cruby] = v }
  o.on("--engine PATH") { |v| opts[:engine] = v }
  o.on("--n NUM", Integer) { |v| opts[:n] = v }
  o.on("--only LIST") { |v| opts[:only] = v.split(",") }
  o.on("--go VAL") { |v| opts[:go] = v }
end.parse!

cats = opts[:only] || CASES.keys
me = File.expand_path(__FILE__)

puts format("%-22s | %-26s | %-26s | %s", "category", "CRuby start->end (deltaKB)", "BOR start->end (deltaKB)", "BOR 500/1000/1500/2000 KB")
puts "-" * 116

cats.each do |cat|
  run_one = lambda do |bin, extra_env, args|
    env = { "SOAK_ONLY" => cat, "SOAK_N" => opts[:n].to_s }.merge(extra_env)
    out, _err, st = Open3.capture3(env, bin, *args, me)
    return nil unless st.success?
    line = out.lines.find { |l| l.start_with?("#{cat}\t") }
    return nil unless line
    line.strip.split("\t")[1..].map(&:to_i)
  end

  c = run_one.call(opts[:cruby], {}, ["--disable-yjit", "-W0"])
  b = run_one.call(opts[:engine], { "BOR_GO" => opts[:go] }, ["-W0"])
  if c && b
    cs = format("%6d->%6d (%+7d)", c[0], c[4], c[5])
    bs = format("%6d->%6d (%+7d)", b[0], b[4], b[5])
    prog = "#{b[1]}/#{b[2]}/#{b[3]}/#{b[4]}"
    flag = (b[5] - c[5]) > 1500 ? " <-- GROW" : ""
    puts format("%-22s | %26s | %26s | %s%s", cat, cs, bs, prog, flag)
  else
    puts format("%-22s | c=%p b=%p", cat, c, b)
  end
  $stdout.flush
end
