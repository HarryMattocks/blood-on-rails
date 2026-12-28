#!/bin/sh
# Puts the engine together in a folder that can be moved: package.sh DIR RUBY_SOURCE. RUBY_SOURCE is an unpacked release of Ruby.
# It runs wherever the C library is at least as new as here.
cd "$(dirname "$0")" || exit 1
dir=${1:?a folder}; source=${2:?a release of Ruby}; mkdir -p "$dir/bin" "$dir/build" && dir=$(cd "$dir" && pwd) || exit 1
export BOR_RUBY="$(command -v "${BOR_RUBY:-ruby}")"
export BOR_ARCHHDR="${BOR_ARCHHDR:-$("$BOR_RUBY" -rrbconfig -e 'print RbConfig::CONFIG["rubyarchhdrdir"]')}"
# A release is laid out by a profile of real work: the engine is built once to count what runs, run on the repo's own
# benchmarks (bench/, the last of them a small web application), and built again with those counts. That takes one
# more build of the engine and half a minute of training. BOR_PGO=0 leaves it out; so does a missing tool, which is said.
# What only tests need is left out of a package: the second instruction loop and the switches that change behaviour.
export BOR_PACKAGE=1
mode=${BOR_MODE:---release}; profdata=${LLVM_PROFDATA:-llvm-profdata}; profile="$dir/profile"; plain=
if [ "${BOR_PGO:-1}" = 0 ]; then plain="BOR_PGO=0"
elif ! echo "$mode" | grep -q -e --release; then plain="not a release build"
elif ! command -v "$profdata" > /dev/null 2>&1; then plain="$profdata is not installed"
fi
first=$mode; [ -z "$plain" ] && { rm -rf "$profile"; first="$mode --pgo generate=$profile"; }
# The engine and what is written in C do not wait for each other.
(BOR_OUT="$dir" BOR_MODE="$first" ./dev.sh build test/hello.rb > "$dir/engine.log" 2>&1) & engine=$!
sh capi_build.sh "$dir" && "$BOR_RUBY" -W0 extensions.rb "$dir" ruby "$source"; libraries=$?
wait $engine; engine=$?; tail -3 "$dir/engine.log"
if [ $engine != 0 ] && [ -z "$plain" ]; then
  plain="the build that counts failed"
  BOR_OUT="$dir" BOR_MODE="$mode" ./dev.sh build test/hello.rb > "$dir/engine.log" 2>&1; engine=$?; tail -3 "$dir/engine.log"
fi
[ $engine = 0 ] && [ $libraries = 0 ] && [ -x "$dir/rb" ] && "$BOR_RUBY" -W0 pack.rb "$dir/ruby.img" --command || exit 1
cp bin/ruby bin/bor "$dir/bin/"
if [ -z "$plain" ]; then
  began=$(date +%s)
  for f in bench/*.rb; do LLVM_PROFILE_FILE="$profile/%p.profraw" timeout 120 "$dir/bin/ruby" "$f" > /dev/null 2>&1; done
  if ! ls "$profile"/*.profraw > /dev/null 2>&1; then plain="the training runs left no counts"
  elif ! "$profdata" merge -o "$dir/bor.profdata" "$profile"/*.profraw 2> "$dir/profile.log"; then
    plain="$profdata could not read the counts ($(head -1 "$dir/profile.log")): it must be the version of the compiler's LLVM"
  elif ! BOR_OUT="$dir" BOR_MODE="$mode --pgo use=$dir/bor.profdata" ./dev.sh build test/hello.rb > "$dir/engine.log" 2>&1; then
    plain="the build with the counts failed ($(grep -m1 -e error -e rejected "$dir/engine.log"))"
  else echo "package.sh: profile-guided build, $(( $(date +%s) - began )) s for training and the second build"
  fi
  # Whatever went wrong, the binary that counts is not the one that ships.
  if [ -n "$plain" ]; then BOR_OUT="$dir" BOR_MODE="$mode" ./dev.sh build test/hello.rb > "$dir/engine.log" 2>&1 || { tail -3 "$dir/engine.log"; exit 1; }; fi
  rm -rf "$profile" "$dir/bor.profdata" "$dir/profile.log"
fi
[ -n "$plain" ] && echo "package.sh: no profile-guided build ($plain); this is a plain build"
rm -rf "$dir/build"; mkdir -p "$dir/build"
cp -r extensions.rb extension_setup.rb include ext "$dir/build/"
rm -f "$dir"/t.img "$dir"/want* "$dir"/got* "$dir/engine.log"; rm -rf "$dir/capi" "$dir/source"
