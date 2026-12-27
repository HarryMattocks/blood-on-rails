#!/usr/bin/env bash
# Builds a static web app from a Blood on Rails core. See README.md.
set -euo pipefail
shopt -u patsub_replacement 2>/dev/null || true

fail() { echo "build.sh: $*" >&2; exit 1; }
usage="usage: build.sh --core-dir DIR --entry NAME --name NAME --version VERSION --icon PNG [--assets DIR] --out DIR"
here=$(cd "$(dirname "$0")" && pwd)
core_dir='' entry='' name='' version='' icon='' assets='' out=''

while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || fail "$usage"
  case $1 in
    --core-dir) core_dir=$2 ;;
    --entry) entry=$2 ;;
    --name) name=$2 ;;
    --version) version=$2 ;;
    --icon) icon=$2 ;;
    --assets) assets=$2 ;;
    --out) out=$2 ;;
    *) fail "unknown option $1. $usage" ;;
  esac
  shift 2
done
for value in "$core_dir" "$entry" "$name" "$version" "$icon" "$out"; do [ -n "$value" ] || fail "$usage"; done
[ -d "$core_dir" ] || fail "no core folder $core_dir"
[ -f "$icon" ] || fail "no icon $icon"
[ -z "$assets" ] || [ -d "$assets" ] || fail "no assets folder $assets"
[ "$(od -An -tx1 -N8 "$icon" | tr -d ' \n')" = 89504e470d0a1a0a ] || fail "$icon is not a PNG"
if [ -e "$out" ] && [ -n "$(ls -A "$out")" ] && [ ! -f "$out/sw.js" ]; then
  fail "$out is not empty and is not a web build"
fi

blood=${BLOOD:-$(command -v blood || echo "$HOME/.blood/bin/blood")}
[ -x "$blood" ] || fail "Blood not found. Install it from https://blood-lang.org or set BLOOD"
lld=$HOME/.local/share/bor/lld/usr
if [ -z "${BLOOD_WASM_LD:-}" ] && [ -x "$lld/bin/wasm-ld" ]; then
  export BLOOD_WASM_LD=$lld/bin/wasm-ld LD_LIBRARY_PATH=$lld/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
fi

sha() { if command -v sha256sum >/dev/null; then sha256sum; else shasum -a 256; fi; }
html() { local s=$1; s=${s//&/&amp;}; s=${s//</&lt;}; s=${s//>/&gt;}; printf %s "${s//\"/&quot;}"; }
json() { local s=$1; s=${s//\\/\\\\}; printf %s "${s//\"/\\\"}"; }
path() { local s=$1; s=${s//%/%25}; s=${s//\?/%3F}; printf %s "${s//#/%23}"; }
fill() { # FILE KEY VALUE: writes VALUE over {{KEY}} in FILE.
  local text; text=$(cat "$1"); printf '%s\n' "${text//"{{$2}}"/$3}" > "$1"
}

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
mkdir "$work/site" "$work/build"
(cd "$core_dir" && "$blood" build "$entry" --release --target wasm32-unknown-unknown --emit cdylib -o "$work/build/core.wasm") >&2
cp "$here"/{main,core,draw,match,effects}.js "$here/host.css" "$work/build/"
[ -z "$assets" ] || cp -RL "$assets" "$work/build/assets"

cp "$here"/{index.html,sw.js,manifest.webmanifest} "$work/site/"
cp "$icon" "$work/site/icon.png"
hex=$(od -An -tx1 -j16 -N8 "$icon" | tr -d ' \n')
fill "$work/site/index.html" NAME "$(html "$name")"
fill "$work/site/manifest.webmanifest" NAME "$(json "$name")"
fill "$work/site/manifest.webmanifest" SIZES "$((16#${hex:0:8}))x$((16#${hex:8:8}))"

hash=$( (printf '%s\0' "$version"; cd "$work"; find . -type f | LC_ALL=C sort | while IFS= read -r file; do
  printf '%s\0' "$file"; sha < "$file"
done) | sha | cut -c1-16)
build=build-$hash
mv "$work/build" "$work/site/$build"
fill "$work/site/index.html" BUILD "$build"
files="  './',"$'\n'
while IFS= read -r file; do
  files+="  \"$(json "$(path "$file")")\","$'\n'
done < <(cd "$work/site" && find . -type f ! -path ./sw.js ! -path ./index.html | LC_ALL=C sort)
fill "$work/site/sw.js" BUILD "$build"
fill "$work/site/sw.js" FILES "$files"

mkdir -p "$out"
rm -rf "${out:?}"/build-*
cp -R "$work/site/." "$out/"
echo "$out"
