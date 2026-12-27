#!/bin/sh
# Compare random patterns with CRuby on random text. Usage: spec/regexps.sh [HOW MANY]. BOR_OUT must hold a built engine.
cd "$(dirname "$0")/.." || exit 1
out=${BOR_OUT:-$HOME/.local/share/bor/out}; ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
t=$(mktemp -d "$out/regexps.XXXXXX"); trap 'rm -rf "$t"' EXIT
"$ruby" -W0 pack.rb "$t/img" spec/regexps.rb || exit 1
each=$((${1:-6000} / 4))
for seed in 1 2 3 4; do
  ( export SEED=$seed COUNT=$each; "$ruby" -W0 spec/regexps.rb > "$t/want$seed"; "$out/rb" "$t/img" "$PWD/spec/regexps.rb" > "$t/got$seed"
    if cmp -s "$t/want$seed" "$t/got$seed"; then echo "seed $seed: $(wc -l < "$t/got$seed") lines the same"
    else echo "seed $seed: different"; diff "$t/want$seed" "$t/got$seed" | head -6; fi ) &
done
wait
