#!/bin/sh
# Benchmark the Blood Ruby engine against CRuby (no YJIT and with YJIT).
# Reports self-timed monotonic seconds without process start-up (BENCH_SEC on stderr).
# Usage: ./bench.sh [FILE...]   (default: bench/*.rb)
cd "$(dirname "$0")" || exit 1
. ./snapshot.sh
out=${BOR_OUT:-$HOME/.local/share/bor/out}
ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
rb="$out/rb"
[ -x "$rb" ] || { echo "missing $rb (build with BOR_MODE=--release ./dev.sh build)" >&2; exit 1; }
mkdir -p "$out/bench"

[ $# -eq 0 ] && set -- bench/*.rb

"$ruby" -W0 -e '
  ruby, rb, out = ARGV.shift(3)
  files = ARGV
  printf "%-22s %9s %9s %9s %8s %8s  %s\n", "benchmark", "CRuby", "YJIT", "Blood", "vs CRuby", "vs YJIT", "status"
  printf "%-22s %9s %9s %9s %8s %8s  %s\n", "-" * 22, "-" * 9, "-" * 9, "-" * 9, "-" * 8, "-" * 8, "-" * 6

  def run_bench(*cmd, out_file)
    err_file = "#{out_file}.err"
    ok = system(*cmd, out: out_file, err: err_file)
    dt = nil
    if File.exist?(err_file)
      File.read(err_file).each_line do |line|
        if line =~ /\ABENCH_SEC\s+([0-9.]+)/
          dt = $1.to_f
        end
      end
    end
    [ok, dt]
  end

  tot_c = tot_y = tot_b = 0.0
  ratios_c = []
  ratios_y = []
  files.each do |f|
    name = File.basename(f, ".rb")
    img = File.join(out, "bench", "#{name}.img")
    want = File.join(out, "bench", "#{name}.want")
    got = File.join(out, "bench", "#{name}.got")
    yjit_out = File.join(out, "bench", "#{name}.yjit")
    abort "pack failed for #{f}" unless system(ruby, "-W0", "pack.rb", img, f)

    ok_c, dt_c = run_bench(ruby, "-W0", f, want)
    ok_y, dt_y = run_bench(ruby, "-W0", "--yjit", f, yjit_out)
    ok_b, dt_b = run_bench(rb, img, File.expand_path(f), got)

    same = ok_c && ok_y && ok_b && File.binread(want) == File.binread(got) && File.binread(want) == File.binread(yjit_out)
    if !same
      status = "DIFF"
    elsif dt_c.nil? || dt_y.nil? || dt_b.nil?
      status = "NO_TIME"
    else
      status = "ok"
    end
    if dt_c && dt_y && dt_b && dt_c > 0 && dt_y > 0
      tot_c += dt_c; tot_y += dt_y; tot_b += dt_b
      rc = dt_b / dt_c
      ry = dt_b / dt_y
      ratios_c << rc
      ratios_y << ry
      printf "%-22s %8.3fs %8.3fs %8.3fs %7.2fx %7.2fx  %s\n",
        name, dt_c, dt_y, dt_b, rc, ry, status
    else
      printf "%-22s %9s %9s %9s %8s %8s  %s\n",
        name, dt_c ? format("%.3fs", dt_c) : "ERR", dt_y ? format("%.3fs", dt_y) : "ERR",
        dt_b ? format("%.3fs", dt_b) : "ERR", "-", "-", status
    end
  end
  printf "%-22s %9s %9s %9s %8s %8s\n", "-" * 22, "-" * 9, "-" * 9, "-" * 9, "-" * 8, "-" * 8
  if tot_c > 0 && tot_y > 0
    g_c = Math.exp(ratios_c.sum { |r| Math.log(r) } / ratios_c.length)
    g_y = Math.exp(ratios_y.sum { |r| Math.log(r) } / ratios_y.length)
    printf "%-22s %8.3fs %8.3fs %8.3fs %7.2fx %7.2fx  (total)\n",
      "TOTAL", tot_c, tot_y, tot_b, tot_b / tot_c, tot_b / tot_y
    printf "%-22s %9s %9s %9s %7.2fx %7.2fx  (geomean)\n",
      "GEOMEAN", "", "", "", g_c, g_y
  end
' "$ruby" "$rb" "$out" "$@"
