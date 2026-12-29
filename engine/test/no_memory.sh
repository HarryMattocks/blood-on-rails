#!/bin/sh
# What a program sees when memory runs out, on CRuby and on the engine: the same lines. Usage: test/no_memory.sh [FOLDER with rb and an image]
# Every program in test/memory grows something until the system refuses. They run one at a time under an address-space
# limit of 2 GB (ulimit -v), never without: unlimited, they would take the machine's memory.
cd "$(dirname "$0")" || exit 1
d=${1:-${BOR_OUT:-$HOME/.local/share/bor/out}}; img=$d/cmd.img; [ -e "$img" ] || img=$d/ruby.img
cruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}; bad=0
for f in memory/*.rb; do
  want=$( (ulimit -v 2000000; timeout 120 "$cruby" "$f" 2>&1) )
  got=$( (ulimit -v 2000000; timeout 120 "$d/rb" "$img" ruby "$f" 2>&1) )
  [ "$want" = "$got" ] || { bad=1; echo "== $f"; echo "CRuby: $want" | head -3; echo "engine: $got" | grep -v "^  #" | head -4; }
done
[ $bad = 0 ] && echo "out of memory: as on CRuby"
exit $bad
