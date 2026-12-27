#!/bin/bash
# Unpacks the mingw-w64 headers and import libraries from signed Arch packages into a
# user folder. Nothing from Microsoft is downloaded. Usage: toolchain.sh [DIR]
set -euo pipefail
dir=${1:-${BOR_MINGW:-$HOME/.local/share/bor/mingw}}
repo=https://geo.mirror.pkgbuild.com/extra/os/x86_64
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
index=$(curl -fsSL "$repo/")
for name in mingw-w64-headers mingw-w64-crt; do
    file=$(grep -oE "\"$name-[0-9][^\"]*-any\.pkg\.tar\.zst\"" <<<"$index" | tr -d '"' | sort -V | tail -1)
    [ -n "$file" ] || { echo "toolchain.sh: $name is not on the mirror" >&2; exit 1; }
    curl -fsSL -o "$tmp/$file" "$repo/$file"
    curl -fsSL -o "$tmp/$file.sig" "$repo/$file.sig"
    pacman-key --verify "$tmp/$file.sig" "$tmp/$file" >/dev/null 2>&1 || { echo "toolchain.sh: bad signature on $file" >&2; exit 1; }
    mkdir -p "$dir"
    tar --zstd -xf "$tmp/$file" -C "$dir" --strip-components=2 usr/x86_64-w64-mingw32
done
echo "$dir"
