#!/bin/sh
# Puts `bor`, the front server and the route compiler in a folder that can be moved: package.sh DIR.
# That is all an app needs whose other routes run on Ruby. For the Blood engine too, make DIR with engine/package.sh first.
# DIR/front is the front with no compiled route; DIR/framework is what `bor build` compiles an app's routes with.
cd "$(dirname "$0")" || exit 1
dir=${1:?a folder}; mkdir -p "$dir/bin" && cp ../engine/bin/bor "$dir/bin/bor" || exit 1; dir=$(cd "$dir" && pwd) || exit 1
blood=${BLOOD:-$(command -v blood || echo "$HOME/.blood/bin/blood")}
rev=${BOR_REV:-$(cat ../ENGINE_REV)}
rm -rf "$dir/framework" && mkdir -p "$dir/framework" && cp -r compiler runtime "$dir/framework/" && echo "$rev" > "$dir/framework/ENGINE_REV" || exit 1
work="$dir/front-src"; rm -rf "$work"; mkdir -p "$work" || exit 1
# On macOS, OpenSSL's headers are Homebrew's, and Blood reads only a package's own files: they are copied in.
macos=; if [ "$(uname)" = Darwin ]; then
  mkdir -p "$work/include" && cp -RL /opt/homebrew/include/openssl "$work/include/" || { echo "framework/package.sh: OpenSSL's headers are not in /opt/homebrew/include (brew install openssl)" >&2; exit 1; }
  macos='\n        macos: Link { include_dirs: ["include"], ld_flags: ["-L/opt/homebrew/lib"] }'
fi
cp runtime/front*.blood runtime/crypt.blood runtime/front.c runtime/crypt.c "$work/" && sed -e "s|%{url}|https://github.com/HarryMattocks/blood-engine|" -e "s|%{rev}|$rev|" -e "s|%{macos}|$macos|" runtime/front_package.blood.in > "$work/package.blood" || exit 1
(cd "$work" && "$blood" pkg lock > lock.log 2>&1 && "$blood" build ${BOR_MODE:---release} -o "$dir/front" > build.log 2>&1) || { cat "$work/lock.log" "$work/build.log" 2>/dev/null | tail -20; echo "framework/package.sh: the front could not be built" >&2; exit 1; }
rm -rf "$work"; echo "framework/package.sh: $dir/front"
