#!/bin/sh
# Benchmark the Blood Ruby engine against CRuby (no YJIT and with YJIT).
# Usage: ./bench.sh [FILE...]   (default: bench/*.rb test/speed.rb)
cd "$(dirname "$0")" || exit 1
. ./snapshot.sh
out=${BOR_OUT:-$HOME/.local/share/bor/out}
ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
rb="$out/rb"
[ -x "$rb" ] || { echo "missing $rb (build with BOR_MODE=--release ./dev.sh build)" >&2; exit 1; }
mkdir -p "$out/bench"

[ $# -eq 0 ] && set -- bench/*.rb test/speed.rb

"$ruby" -W0 -e '
  ruby, rb, out = ARGV.shift(3)
  files = ARGV
  printf "%-20s %9s %9s %9s %8s %8s  %s\n", "benchmark", "CRuby", "YJIT", "Blood", "vs CRuby", "vs YJIT", "status"
  printf "%-20s %9s %9s %9s %8s %8s  %s\n", "-" * 20, "-" * 9, "-" * 9, "-" * 9, "-" * 8, "-" * 8, "-" * 6

  def time_cmd(*cmd, out_file)
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ok = system(*cmd, out: out_file, err: "#{out_file}.err")
    dt = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    [ok, dt]
  end

  tot_c = tot_y = tot_b = 0.0
  files.each do |f|
    name = File.basename(f, ".rb")
    img = File.join(out, "bench", "#{name}.img")
    want = File.join(out, "bench", "#{name}.want")
    got = File.join(out, "bench", "#{name}.got")
    yjit_out = File.join(out, "bench", "#{name}.yjit")
    abort "pack failed for #{f}" unless system(ruby, "-W0", "pack.rb", img, f)

    ok_c, dt_c = time_cmd(ruby, "-W0", f, want)
    ok_y, dt_y = time_cmd(ruby, "-W0", "--yjit", f, yjit_out)
    ok_b, dt_b = time_cmd(rb, img, File.expand_path(f), got)

    same = ok_c && ok_b && File.binread(want) == File.binread(got)
    status = same ? "ok" : "DIFF"
    tot_c += dt_c; tot_y += dt_y; tot_b += dt_b
    printf "%-20s %7.1fms %7.1fms %7.1fms %7.2fx %7.2fx  %s\n",
      name, dt_c * 1000, dt_y * 1000, dt_b * 1000, dt_b / dt_c, dt_b / dt_y, status
  end
  printf "%-20s %9s %9s %9s %8s %8s\n", "-" * 20, "-" * 9, "-" * 9, "-" * 9, "-" * 8, "-" * 8
  printf "%-20s %7.1fms %7.1fms %7.1fms %7.2fx %7.2fx\n",
    "TOTAL", tot_c * 1000, tot_y * 1000, tot_b * 1000, tot_b / tot_c, tot_b / tot_y
' "$ruby" "$rb" "$out" "$@"
