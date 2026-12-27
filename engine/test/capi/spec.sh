#!/bin/bash
# Run ruby-spec's optional/capi on the engine and on CRuby. Usage: test/capi/spec.sh [-v] [array hash ...]
# Prints for each file how many of the examples that pass on CRuby pass here; -v adds those that do not, and why.
export BOR_OUT=${BOR_OUT:-$HOME/.local/share/bor/out} BOR_SPECS=${BOR_SPECS:-$HOME/.local/share/bor/ref/ruby-spec} LC_ALL=C.UTF-8
here=$(cd "$(dirname "$0")/../.." && pwd); tree=$here; [ -f "$BOR_OUT/tree/pack.rb" ] && tree=$BOR_OUT/tree
r=$HOME/.local/share/mise/installs/ruby/3.3.14; h=$r/include/ruby-3.3.0; ext=$BOR_SPECS/optional/capi/ext
export BOR_CEXT=$BOR_OUT/capi-spec BOR_RUBY=$r/bin/ruby BOR_EXE=$tree/spec/exe
if [ "$1" = --one ]; then
  n=$2; t=$BOR_CEXT/run/$n; rm -rf "$t"; mkdir -p "$t" "$BOR_CEXT/c" "$BOR_CEXT/e"; export BOR_TMP=$t; f=$BOR_SPECS/optional/capi/${n}_spec.rb
  # Some specs load the extension of another.
  for x in $(cat "$f" "$BOR_SPECS/optional/capi/fixtures/$n.rb" 2>/dev/null | grep -oE "(load|compile)_extension\(?[ ]*['\"]\w+" | grep -oE '\w+$'); do for side in c e; do
    so=$BOR_CEXT/$side/${x}_spec.so; inc=$h; [ $side = e ] && inc=$here/include
    if [ ! -f "$so" ] || [ "$ext/${x}_spec.c" -nt "$so" ] || { [ $side = e ] && [ -n "$(find "$here/include" -newer "$so" -print -quit)" ]; }; then
      gcc -O2 -g -fPIC -shared -w -I"$inc" -I"$h/x86_64-linux" -I"$ext" "$ext/${x}_spec.c" -o "$so.$n" 2>"$t/gcc" && mv "$so.$n" "$so" || { echo "!! $n: $x does not compile ($side): $(grep -m1 error "$t/gcc")"; [ $side = e ] && bad=1; }
    fi
  done; done
  "$r/bin/ruby" -W0 "$tree/test/capi/spec_pack.rb" "$t/img" "$f" 2>"$t/pack" || { echo "!! $n: cannot pack: $(head -1 "$t/pack")"; echo "#0 0 0"; exit; }
  (cd "$t" && BOR_SIDE=c timeout -k 1 30 "$r/bin/ruby" -W0 -r "$tree/spec/ruby.rb" -r "$here/test/capi/spec_ruby.rb" "$f" 2>want.err | grep -a '^ok ' | LC_ALL=C sort -u >want) &
  (cd "$t" && timeout -k 1 30 "$BOR_OUT/rb" img "$f" 2>err >all; echo $? >code; grep -a '^ok ' all | LC_ALL=C sort -u >got); wait
  want=$(wc -l <"$t/want"); both=$(LC_ALL=C comm -12 "$t/want" "$t/got" | wc -l); code=$(cat "$t/code")
  text="$n: $both of $want$([ "$code" -gt 1 ] && echo " (exit $code)")"
  [ -n "$BOR_VERBOSE" ] && [ "$both" != "$want" ] && text="$text
$(LC_ALL=C comm -23 "$t/want" "$t/got" | cut -c1-180 | head -"${LINES_MAX:-30}")
$(head -"${LINES_MAX:-30}" "$t/err" | cut -c1-260)"
  printf '%s\n#%s %s %s\n' "$text" "$both" "$want" "$([ "$both" = "$want" ] && echo 1 || echo 0)"
  exit
fi
[ "$1" = -v ] && { export BOR_VERBOSE=1; shift; }
names=("$@"); [ $# = 0 ] && names=($(cd "$BOR_SPECS/optional/capi" && ls *_spec.rb | sed 's/_spec.rb$//'))
printf '%s\n' "${names[@]}" | xargs -P "${BOR_JOBS:-4}" -n 1 "$0" --one |
  awk '/^#[0-9]+ [0-9]+ [01]$/ { sub("#", "", $1); good += $1; all += $2; whole += $3; n++; next } { print }
       END { print good + 0 " of " all + 0 " examples, " whole + 0 " of " n + 0 " files complete" }'
