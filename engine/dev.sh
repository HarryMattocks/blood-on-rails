#!/bin/sh
# Build the engine and run test files on it and on CRuby, showing any difference.
# BOR_GC=1 collects garbage at every chance, BOR_DEBUG=1 shows the engine's own Ruby in backtraces, BOR_LIMIT=N gives a file N seconds (20). Usage: dev.sh check | [build] [FILE...]
cd "$(dirname "$0")" || exit 1
. ./snapshot.sh
out=${BOR_OUT:-$HOME/.local/share/bor/out}
ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
mkdir -p "$out"
if [ "$1" = check ]; then
  export BLOOD_STD_STORE="${BLOOD_STD_STORE:-$HOME/.local/share/bor/std-store}"
  "$ruby" natives.rb && "$ruby" loop.rb > /dev/null && exec "$HOME/.blood/bin/blood" check --all-errors
fi
if [ "$1" = build ]; then
  shift
  # The engine uses our fork's standard library.
  export BLOOD_STD_STORE="${BLOOD_STD_STORE:-$HOME/.local/share/bor/std-store}"
  [ -d "$BLOOD_STD_STORE/k2-std" ] || { echo "build the fork's standard library first, at the commit in ../ENGINE_REV: see docs/DEPLOY.md, Making the base image (github.com/HarryMattocks/blood-engine, FORK.md)"; exit 1; }
  # One build at a time on this machine: each needs a lot of memory.
  [ -x "$HOME/.blood/bin/blood" ] || { echo "Blood is not installed: ~/.blood/bin/blood is missing (see docs/DEPLOY.md, Making the base image)"; exit 1; }
  "$ruby" natives.rb && "$ruby" loop.rb > /dev/null && flock "${TMPDIR:-/tmp}/blood-build.lock" "$HOME/.blood/bin/blood" build ${BOR_MODE:---dev} -o "$out/rb" || exit 1
fi
[ $# -eq 0 ] && set -- test/*.rb
pass=0; fail=0
for f; do
  "$ruby" -W0 pack.rb "$out/t.img" "$f" || exit 1
  "$ruby" -W0 "$f" > "$out/want" 2> "$out/want.err"; want=$?
  timeout -k 1 "${BOR_LIMIT:-20}" "$out/rb" "$out/t.img" "$f" > "$out/got" 2> "$out/got.err"; got=$?
  if cmp -s "$out/want" "$out/got" && [ $want = $got ]; then pass=$((pass + 1)); else
    fail=$((fail + 1)); echo "== $f (exit $want, engine $got)"; diff "$out/want" "$out/got" | head -${LINES_MAX:-12}; head -12 "$out/got.err"
  fi
done
echo "$pass the same, $fail different"
