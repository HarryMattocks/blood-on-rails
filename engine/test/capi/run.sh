#!/bin/bash
# Compile extensions for CRuby and for the engine, run their scripts on both and show any difference.
# Usage: test/capi/run.sh [NAME...], with the engine built in BOR_OUT.
cd "$(dirname "$0")/../.." || exit 1
out=${BOR_OUT:-$HOME/.local/share/bor/out}; r=$HOME/.local/share/mise/installs/ruby/3.3.14; h=$r/include/ruby-3.3.0
names=("$@"); [ $# = 0 ] && names=($(cd test/capi && ls *.c | sed 's/\.c$//'))
# The core library must be the one the engine was built with.
pack=$PWD/pack.rb; [ -n "$BOR_OUT" ] && [ -f "$BOR_OUT/tree/pack.rb" ] && pack=$BOR_OUT/tree/pack.rb
one() { n=$1; d=$out/capi-test/$n; mkdir -p "$d/c" "$d/e"; w="-O2 -g -fPIC -shared -Wall -Wno-unused-function"
  gcc $w -I"$h" -I"$h/x86_64-linux" "test/capi/$n.c" -o "$d/c/$n.so" && gcc $w -Iinclude -I"$h/x86_64-linux" "test/capi/$n.c" -o "$d/e/$n.so" || return 1
  "$r/bin/ruby" -W0 "$pack" "$d/t.img" "$PWD/test/capi/$n.rb" || return 1
  "$r/bin/ruby" -W0 -I"$d/c" "test/capi/$n.rb" >"$d/want" 2>"$d/want.err"; a=$?
  for gc in "" 1; do
    env ${gc:+BOR_GC=1} RUBYLIB="$d/e" timeout -k 1 ${BOR_LIMIT:-60} "$out/rb" "$d/t.img" "$PWD/test/capi/$n.rb" >"$d/got" 2>"$d/got.err"; b=$?
    if cmp -s "$d/want" "$d/got" && [ $a = $b ]; then echo "ok $n${gc:+ (collecting always)}"; else echo "== $n${gc:+ (collecting always)}: exit $a, engine $b"; diff "$d/want" "$d/got" | head -${LINES_MAX:-14}; head -5 "$d/got.err"; fi
  done; }
for n in "${names[@]}"; do one "$n" & done; wait
