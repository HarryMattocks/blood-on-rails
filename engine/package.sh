#!/bin/sh
# Puts the engine together in a folder that can be moved: package.sh DIR RUBY_SOURCE. RUBY_SOURCE is an unpacked release of Ruby.
# It runs wherever the C library is at least as new as here.
cd "$(dirname "$0")" || exit 1
dir=${1:?a folder}; source=${2:?a release of Ruby}; mkdir -p "$dir/bin" "$dir/build" && dir=$(cd "$dir" && pwd) || exit 1
export BOR_RUBY="$(command -v "${BOR_RUBY:-ruby}")"
export BOR_ARCHHDR="${BOR_ARCHHDR:-$("$BOR_RUBY" -rrbconfig -e 'print RbConfig::CONFIG["rubyarchhdrdir"]')}"
# The engine and what is written in C do not wait for each other.
(BOR_OUT="$dir" BOR_MODE=${BOR_MODE:---release} ./dev.sh build test/hello.rb > "$dir/engine.log" 2>&1) & engine=$!
sh capi_build.sh "$dir" && "$BOR_RUBY" -W0 extensions.rb "$dir" ruby "$source"; libraries=$?
wait $engine; engine=$?; tail -3 "$dir/engine.log"
[ $engine = 0 ] && [ $libraries = 0 ] && [ -x "$dir/rb" ] && "$BOR_RUBY" -W0 pack.rb "$dir/ruby.img" --command || exit 1
cp bin/ruby bin/bor "$dir/bin/"; rm -rf "$dir/build"; mkdir -p "$dir/build"
cp -r extensions.rb extension_setup.rb include ext "$dir/build/"
rm -f "$dir"/t.img "$dir"/want* "$dir"/got* "$dir/engine.log"; rm -rf "$dir/capi" "$dir/source"
