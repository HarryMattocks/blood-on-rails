#!/bin/bash
# Builds a Blood on Rails app for 64-bit Windows, from Linux. See README.md.
set -euo pipefail
die() { echo "build.sh: $*" >&2; exit 1; }
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

core= entry= name= id= version= icon= assets= out=
while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "$1 needs a value"
    case $1 in
    --core-dir) core=$2 ;; --entry) entry=$2 ;; --name) name=$2 ;; --app-id) id=$2 ;;
    --version) version=$2 ;; --icon) icon=$2 ;; --assets) assets=$2 ;; --out) out=$2 ;;
    *) die "unknown option $1" ;;
    esac
    shift 2
done
for v in core entry name id version out; do [ -n "${!v}" ] || die "--${v/core/core-dir} is required"; done
[[ $id =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && $id != *. ]] || die "--app-id may hold letters, digits, dots, dashes and underscores"
[[ $version =~ ^[0-9]+(\.[0-9]+){0,3}$ ]] || die "--version must look like 1.2.3"
[[ $name != *[$'\n\r\t"\\']* ]] || die "--name may not hold quotes, backslashes or line breaks"
file=$(printf %s "$name" | tr -d '<>:/|?*' | sed 's/[. ]*$//')
[ -n "$file" ] || die "--name has no character a file name can use"
[ -f "$core/package.blood" ] || die "no package.blood in $core"
[ -z "$icon" ] || [ -f "$icon" ] || die "no icon at $icon"
[ -z "$assets" ] || [ -d "$assets" ] || die "no assets folder at $assets"

mingw=${BOR_MINGW:-$HOME/.local/share/bor/mingw}
[ -f "$mingw/include/windows.h" ] || die "no mingw-w64 headers in $mingw. Run $here/toolchain.sh"
lld=${BOR_LLD:-$HOME/.local/share/bor/lld/usr}
if [ -x "$lld/bin/lld-link" ]; then
    export PATH=$PATH:$lld/bin LD_LIBRARY_PATH=$lld/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
fi
export PATH=$PATH:$HOME/.blood/bin
tools=(blood clang ld.lld lld-link llvm-ar llvm-windres zip)
[ -z "$icon" ] || tools+=(magick)
for t in "${tools[@]}"; do command -v "$t" >/dev/null || die "$t is not installed"; done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out" "$work/lib" "$work/app"
out=$(cd "$out" && pwd)
cc=(clang --target=x86_64-w64-mingw32 -isystem "$mingw/include" -D_UCRT -D_WIN32_WINNT=0x0A00 -DWINVER=0x0A00
    -O2 -mno-stack-arg-probe -Wall -Wextra -Wno-missing-field-initializers -c)

# 1. The core. Blood links against Microsoft's import libraries by name; these stand in
#    for them. The CRT code itself is ucrtbase.dll, part of Windows 10 and later.
for l in kernel32 synchronization bcrypt ws2_32 ucrt; do cp "$mingw/lib/lib$l.a" "$work/lib/$l.lib"; done
for l in legacy_stdio_definitions vcruntime oldnames delayimp; do echo '!<arch>' >"$work/lib/$l.lib"; done
"${cc[@]}" "$here/src/corecrt.c" -o "$work/corecrt.o"
llvm-ar --format=coff rcs "$work/lib/msvcrt.lib" "$work/corecrt.o"
(cd "$core" && LIB="$work/lib" BLOOD_CPU=${BLOOD_CPU:-x86-64} \
    blood build "$entry" --target windows-x64 --emit cdylib -o "$work/app/core.dll")

# 2. The host.
c_string() { printf 'L"%s"' "$1"; }
{
    echo "#define APP_NAME $(c_string "$name")"
    echo "#define APP_ID $(c_string "$id")"
    echo "#define APP_VERSION $(c_string "$version")"
} >"$work/app.h"
IFS=. read -r a b c d <<<"$version"
{
    echo '#pragma code_page(65001)'
    echo '#include <windows.h>'
    if [ -n "$icon" ]; then
        magick "$icon" -background none -resize 256x256 -gravity center -extent 256x256 \
            -define icon:auto-resize=256,64,48,40,32,24,20,16 "$work/app.ico"
        echo "1 ICON \"$work/app.ico\""
    fi
    echo "1 RT_MANIFEST \"$here/src/app.manifest\""
    cat <<RC
1 VERSIONINFO
FILEVERSION $a,${b:-0},${c:-0},${d:-0}
PRODUCTVERSION $a,${b:-0},${c:-0},${d:-0}
FILETYPE VFT_APP
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904B0"
    BEGIN
      VALUE "FileDescription", "$name"
      VALUE "ProductName", "$name"
      VALUE "FileVersion", "$version"
      VALUE "ProductVersion", "$version"
      VALUE "OriginalFilename", "$file.exe"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
RC
} >"$work/app.rc"
llvm-windres --target=x86_64-w64-mingw32 -I "$mingw/include" "$work/app.rc" "$work/app.res.o"
objects=()
for s in main view io json; do
    "${cc[@]}" -I "$work" "$here/src/$s.c" -o "$work/$s.o"
    objects+=("$work/$s.o")
done
ld.lld -m i386pep --subsystem windows --entry WinMainCRTStartup --dynamicbase --high-entropy-va --nxcompat -s \
    -o "$work/app/$file.exe" "${objects[@]}" "$work/app.res.o" "$work/app/core.lib" -L "$mingw/lib" \
    -luser32 -lgdi32 -lcomctl32 -luxtheme -lwinhttp -lshell32 -lshlwapi -lole32 -loleacc -ladvapi32 -lucrt -lkernel32

# 3. The zip.
rm -f "$work/app/core.lib" "$work/app/core.pdb"
if [ -n "$assets" ]; then
    mkdir "$work/app/assets"
    cp -RL "$assets/." "$work/app/assets/"
fi
zip="$out/$file-$version-windows-x64.zip"
rm -f "$zip"
mkdir "$work/zip"
mv "$work/app" "$work/zip/$file"
(cd "$work/zip" && zip -qrX "$zip" "$file")
echo "$zip"
