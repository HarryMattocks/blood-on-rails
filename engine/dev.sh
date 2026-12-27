#!/bin/sh
# Build the engine and run test files on it and on CRuby, showing any difference.
# BOR_GC=1 collects garbage at every chance, and BOR_DEBUG=1 shows the engine's own Ruby in backtraces. Usage: dev.sh [build] [FILE...]
cd "$(dirname "$0")" || exit 1
. ./snapshot.sh
out=${BOR_OUT:-$HOME/.local/share/bor/out}
ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
mkdir -p "$out"
if [ "$1" = build ]; then
  shift
  # One build at a time on this machine: each needs a lot of memory.
  "$ruby" natives.rb && flock "${TMPDIR:-/tmp}/blood-build.lock" "$HOME/.blood/bin/blood" build ${BOR_MODE:---dev} -o "$out/rb" || exit 1
fi
[ $# -eq 0 ] && set -- test/*.rb
pass=0; fail=0
for f; do
  "$ruby" -W0 pack.rb "$out/t.img" "$f" || exit 1
  "$ruby" -W0 "$f" > "$out/want" 2> "$out/want.err"; want=$?
  timeout 20 "$out/rb" "$out/t.img" "$(realpath "$f")" > "$out/got" 2> "$out/got.err"; got=$?
  if cmp -s "$out/want" "$out/got" && [ $want = $got ]; then pass=$((pass + 1)); else
    fail=$((fail + 1)); echo "== $f (exit $want, engine $got)"; diff "$out/want" "$out/got" | head -${LINES_MAX:-12}; head -12 "$out/got.err"
  fi
done
echo "$pass the same, $fail different"
