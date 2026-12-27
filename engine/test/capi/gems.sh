#!/bin/bash
# Run small programs on real extensions on CRuby and on the engine, and show any difference. Usage: test/capi/gems.sh [NAME...]
# BOR_RB is the engine as a `ruby` command, with the extensions built by extensions.rb beside it.
cd "$(dirname "$0")/gems" || exit 1
out=${BOR_OUT:-$HOME/.local/share/bor/out}/gems-test; mkdir -p "$out"; r=$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby
names=("$@"); [ $# = 0 ] && names=($(ls *.rb | sed 's/\.rb$//'))
one() { n=$1
  "$r" -W0 "$n.rb" >"$out/$n.want" 2>"$out/$n.want.err" & (timeout -k 1 ${LIMIT:-100} "$BOR_RB" -W0 "$n.rb" >"$out/$n.got" 2>"$out/$n.err"; echo $? >"$out/$n.code") & wait
  bad=$(diff "$out/$n.want" "$out/$n.got" | grep -c '^<'); echo "$n: $(($(wc -l <"$out/$n.want") - bad)) of $(wc -l <"$out/$n.want") lines (exit $(cat "$out/$n.code"))"
  diff "$out/$n.want" "$out/$n.got" | cut -c1-${WIDTH:-260} | head -${LINES_MAX:-40}; head -5 "$out/$n.err" | cut -c1-300; }
for n in "${names[@]}"; do one "$n" >"$out/$n.log" 2>&1 & done; wait; for n in "${names[@]}"; do cat "$out/$n.log"; done
