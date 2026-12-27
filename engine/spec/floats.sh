#!/bin/sh
# Compare random doubles with CRuby in many formats. Usage: spec/floats.sh [HOW MANY]. BOR_OUT must hold a built engine.
cd "$(dirname "$0")/.." || exit 1
out=${BOR_OUT:-$HOME/.local/share/bor/out}; ruby=${BOR_RUBY:-$HOME/.local/share/mise/installs/ruby/3.3.14/bin/ruby}
t=$(mktemp -d "$out/floats.XXXXXX"); trap 'rm -rf "$t"' EXIT
"$ruby" -W0 pack.rb "$t/img" spec/floats.rb || exit 1
each=$((${1:-120000} / 4))
for seed in 1 2 3 4; do
  ( export SEED=$seed COUNT=$each; "$ruby" -W0 spec/floats.rb > "$t/want$seed"; "$out/rb" "$t/img" "$PWD/spec/floats.rb" > "$t/got$seed"
    if cmp -s "$t/want$seed" "$t/got$seed"; then echo "seed $seed: $(wc -l < "$t/got$seed") numbers the same"
    else echo "seed $seed: different"; diff "$t/want$seed" "$t/got$seed" | head -6; fi ) &
done
wait
