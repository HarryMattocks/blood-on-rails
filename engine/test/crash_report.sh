#!/bin/sh
# What a fault in the engine itself looks like from outside. Usage: test/crash_report.sh [FOLDER with rb and an image of the ruby command]
# Needs a test build: only there does the hidden Kernel method exist that fails on purpose, and only with BOR_TRAP set.
# With a second argument, the path of Puma's command, it also shows that Puma's cluster replaces a worker that fails so.
d=${1:-${BOR_OUT:-$HOME/.local/share/bor/out}}; img=$d/cmd.img; [ -e "$img" ] || img=$d/ruby.img
run() { "$d/rb" "$img" ruby "$@"; }
bad=0; say() { echo "$1"; bad=1; }
out=$(BOR_TRAP=1 run -e 'at_exit { puts "AT_EXIT RAN" }; __send__(:"\u0001trap!")' 2>&1); status=$?
[ $status = 134 ] || say "a trap should end the process by SIGABRT (134), not $status"
echo "$out" | grep -q "^\[BUG\] the Blood engine stopped itself" || say "no report"
echo "$out" | grep -q "blood trap: assertion_failed" || say "the report does not say what failed"
echo "$out" | grep -q "blood-on-rails/issues" || say "the report does not ask to be sent"
echo "$out" | grep -q "AT_EXIT RAN" && say "at_exit ran after a trap"
out=$(BOR_TRAP=1 run -e 'Thread.new { __send__(:"\u0001trap!") }.join; puts "WENT ON"' 2>&1); status=$?
[ $status = 134 ] || say "a trap in another thread should end the process by SIGABRT, not $status"
echo "$out" | grep -q "WENT ON" && say "the process went on after a trap in a thread"
run -e 'exit!(101)'; [ $? = 101 ] || say "exit!(101) is not a trap"
# Out of memory is no fault of the engine: the line CRuby prints when it cannot go on, and status 1. Under a limit, always.
out=$( (ulimit -v 1500000; run -e 'a = []; loop { a << ("x" * 100_000) }' 2>&1) ); status=$?
[ $status = 1 ] || say "running out of memory should end with status 1, not $status"
echo "$out" | grep -q "^\[FATAL\] failed to allocate memory" || say "running out of memory does not say so"
echo "$out" | grep -q "^\[BUG\]" && say "running out of memory is reported as a fault of the engine"
[ "$(run -e 'p __send__(:"\u0001trap!")' 2>&1)" = nil ] || say "without BOR_TRAP nothing should fail"
if [ -n "$2" ]; then
  work=$(mktemp -d); port=$((43000 + $$ % 2000))
  echo 'run ->(env) { __send__(:"\u0001trap!") if env["PATH_INFO"] == "/trap"; [200, {}, ["ok"]] }' > "$work/config.ru"
  (cd "$work" && BOR_TRAP=1 BOOTSNAP_CACHE_DIR=$work/cache exec "$d/rb" "$img" ruby -W0 "$2" -w 2 -t 1:2 -b tcp://127.0.0.1:$port --pidfile "$work/pid" config.ru > "$work/log" 2>&1) &
  for t in $(seq 60); do curl -sfo /dev/null "http://127.0.0.1:$port/" && break; sleep .5; done
  master=$(cat "$work/pid"); before=$(pgrep -P "$master" | sort | tr '\n' ' ')
  curl -s -o /dev/null --max-time 5 "http://127.0.0.1:$port/trap"; sleep 4
  [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port/")" = 200 ] || say "the server does not answer after a worker's trap"
  after=$(pgrep -P "$master" | sort | tr '\n' ' ')
  [ "$(echo $after | wc -w)" = 2 ] && [ "$before" != "$after" ] || say "Puma did not replace the worker: [$before] then [$after]"
  grep -q "^\[BUG\]" "$work/log" || say "the worker's report is not in the server's log"
  kill "$master"; rm -rf "$work"
fi
[ $bad = 0 ] && echo "crash report: as it should be"
exit $bad
