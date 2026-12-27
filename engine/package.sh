#!/bin/sh
# Puts the engine together in a folder that can be moved: package.sh DIR RUBY_SOURCE. RUBY_SOURCE is an unpacked release of Ruby.
cd "$(dirname "$0")" || exit 1
dir=${1:?a folder}; source=${2:?a release of Ruby}; mkdir -p "$dir/bin" "$dir/build" && dir=$(cd "$dir" && pwd) || exit 1
ruby=${BOR_RUBY:-ruby}
BOR_OUT="$dir" BOR_RUBY="$(command -v "$ruby")" BOR_MODE=${BOR_MODE:---release} ./dev.sh build test/hello.rb && sh capi_build.sh "$dir" &&
  "$ruby" -W0 pack.rb "$dir/ruby.img" --command && "$ruby" -W0 extensions.rb "$dir" ruby "$source" || exit 1
cp bin/ruby bin/bor "$dir/bin/"; rm -rf "$dir/build"; mkdir -p "$dir/build"
cp -r extensions.rb extension_setup.rb include ext "$dir/build/"
rm -f "$dir"/t.img "$dir"/want* "$dir"/got*; rm -rf "$dir/capi" "$dir/source"
