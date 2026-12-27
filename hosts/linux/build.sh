#!/usr/bin/env bash
# Builds a GTK 4 app from a Blood on Rails core. See README.md.
set -euo pipefail

fail() { echo "build.sh: $*" >&2; exit 1; }
usage="usage: build.sh --core-dir DIR --entry NAME --name NAME --version VERSION --icon PNG [--assets DIR] --out DIR --app-id ID [--arch x64|arm64]"
here=$(cd "$(dirname "$0")" && pwd)
case $(uname -m) in aarch64) machine=arm64 ;; *) machine=x64 ;; esac
core_dir='' entry='' name='' version='' icon='' assets='' out='' app_id='' arch=$machine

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
    --app-id) app_id=$2 ;;
    --arch) arch=$2 ;;
    *) fail "unknown option $1. $usage" ;;
  esac
  shift 2
done
for value in "$core_dir" "$entry" "$name" "$version" "$icon" "$out" "$app_id"; do [ -n "$value" ] || fail "$usage"; done
[ -d "$core_dir" ] || fail "no core folder $core_dir"
[ -f "$icon" ] || fail "no icon $icon"
[ -z "$assets" ] || [ -d "$assets" ] || fail "no assets folder $assets"
[[ $app_id =~ ^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*)+$ ]] || fail "--app-id must look like com.example.App"
[[ $name$version != *$'\n'* ]] || fail "--name and --version must be one line"

case $arch in
  x64) target=x86_64-linux-gnu ;;
  arm64) target=aarch64-linux-gnu ;;
  *) fail "--arch must be x64 or arm64" ;;
esac
if [ "$arch" = "$machine" ]; then
  cc=${CC:-cc} pkg=${PKG_CONFIG:-pkg-config}
else
  cc=${CC:-$target-gcc} pkg=${PKG_CONFIG:-$target-pkg-config}
  command -v "$cc" >/dev/null || fail "cannot build $arch here: no $cc. Install a cross compiler, or build on an $arch machine"
  command -v "$pkg" >/dev/null || fail "cannot build $arch here: no $pkg with $arch GTK 4, json-glib and libsoup 3. Set PKG_CONFIG, or build on an $arch machine"
fi
libs=(gtk4 json-glib-1.0 libsoup-3.0)
"$pkg" --exists 'gtk4 >= 4.12' "${libs[@]}" || fail "needs the $arch development files of GTK 4.12 or later, json-glib and libsoup 3"
blood=${BLOOD:-$(command -v blood || echo "$HOME/.blood/bin/blood")}
[ -x "$blood" ] || fail "Blood not found. Install it from https://blood-lang.org or set BLOOD"

work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
cross=()
[ "$arch" = "$machine" ] || cross=(--target "$target")
(cd "$core_dir" && "$blood" build "$entry" --release --emit staticlib "${cross[@]}" --emit-header "$work/core.h" -o "$work/core.a") >&2

quote() { local s=$1; s=${s//\\/\\\\}; printf '"%s"' "${s//\"/\\\"}"; }
printf '#define BOR_%s %s\n' APP_ID "$(quote "$app_id")" NAME "$(quote "$name")" VERSION "$(quote "$version")" > "$work/config.h"
read -ra cflags <<< "$("$pkg" --cflags "${libs[@]}")"
read -ra ldflags <<< "$("$pkg" --libs "${libs[@]}")"
"$cc" -std=gnu17 -O2 -Wall -Wextra -Wno-unused-parameter -include "$work/config.h" -I"$work" "${cflags[@]}" \
  "$here"/{main,draw,match,box}.c "$work/core.a" "${ldflags[@]}" -lm -o "$work/app"

mkdir -p "$out"
install -m755 "$work/app" "$out/$app_id"
install -m644 "$icon" "$out/$app_id.png"
[ -z "$assets" ] || { mkdir -p "$out/assets"; cp -RL "$assets/." "$out/assets/"; }
label=${name//\\/\\\\}
cat > "$out/$app_id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=$label
Exec=$app_id
Icon=$app_id
Terminal=false
StartupWMClass=$app_id
DESKTOP
echo "$out"
