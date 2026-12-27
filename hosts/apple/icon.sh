#!/bin/bash
# icon.sh PLATFORM SDK MIN PNG RESOURCES PLIST WORK — called by build.sh
set -euo pipefail
platform=$1 sdk=$2 min=$3 png=$4 res=$5 plist=$6 work=$7
info='"info":{"author":"xcode","version":1}'

square() { sips -s format png -z "$1" "$1" "$png" --out "$2" >/dev/null 2>&1; }

if [ "$platform" = macos ]; then
  set="$work/AppIcon.iconset"
  mkdir -p "$set"
  for n in 16 32 128 256 512; do
    square $n "$set/icon_${n}x$n.png"
    square $((n * 2)) "$set/icon_${n}x$n@2x.png"
  done
  iconutil -c icns "$set" -o "$res/AppIcon.icns"
  plutil -insert CFBundleIconFile -string AppIcon "$plist"
  exit
fi

cat="$work/Icon.xcassets" name=AppIcon devices=()
mkdir -p "$cat"
echo "{$info}" >"$cat/Contents.json"

wide() { # HEIGHT WIDTH FILE
  square "$1" "$3"
  sips -p "$1" "$2" --padColor FFFFFF "$3" >/dev/null 2>&1
}
stack() { # DIR EXT HEIGHT WIDTH SCALES IDIOM
  mkdir -p "$1"
  local layers= layer s images
  for layer in Front Back; do
    local set="$1/$layer.$2layer/Content.imageset"
    mkdir -p "$set"
    images=
    for s in $5; do
      wide $(($3 * s)) $(($4 * s)) "$set/$s.png"
      images+="${images:+,}{\"idiom\":\"$6\",\"filename\":\"$s.png\",\"scale\":\"${s}x\"}"
    done
    echo "{\"images\":[$images],$info}" >"$set/Contents.json"
    echo "{$info}" >"$1/$layer.$2layer/Contents.json"
    layers+="${layers:+,}{\"filename\":\"$layer.$2layer\"}"
  done
  echo "{\"layers\":[$layers],$info}" >"$1/Contents.json"
}

case $platform in
  ios*|watchos*)
    os=ios; devices=(--target-device iphone --target-device ipad)
    [[ $platform == ios* ]] || { os=watchos; devices=(--target-device watch); }
    mkdir "$cat/AppIcon.appiconset"
    square 1024 "$cat/AppIcon.appiconset/icon.png"
    echo "{\"images\":[{\"idiom\":\"universal\",\"platform\":\"$os\",\"size\":\"1024x1024\",\"filename\":\"icon.png\"}],$info}" \
      >"$cat/AppIcon.appiconset/Contents.json" ;;
  tvos*)
    devices=(--target-device tv)
    b="$cat/AppIcon.brandassets"
    stack "$b/Small.imagestack" imagestack 240 400 "1 2" tv
    stack "$b/Large.imagestack" imagestack 768 1280 "1" tv
    for shelf in "Shelf 1920" "ShelfWide 2320"; do
      set -- $shelf
      mkdir -p "$b/$1.imageset"
      wide 720 "$2" "$b/$1.imageset/1.png"
      wide 1440 $(($2 * 2)) "$b/$1.imageset/2.png"
      echo "{\"images\":[{\"idiom\":\"tv\",\"filename\":\"1.png\",\"scale\":\"1x\"},{\"idiom\":\"tv\",\"filename\":\"2.png\",\"scale\":\"2x\"}],$info}" >"$b/$1.imageset/Contents.json"
    done
    echo "{\"assets\":[{\"idiom\":\"tv\",\"filename\":\"Large.imagestack\",\"role\":\"primary-app-icon\",\"size\":\"1280x768\"},{\"idiom\":\"tv\",\"filename\":\"Small.imagestack\",\"role\":\"primary-app-icon\",\"size\":\"400x240\"},{\"idiom\":\"tv\",\"filename\":\"Shelf.imageset\",\"role\":\"top-shelf-image\",\"size\":\"1920x720\"},{\"idiom\":\"tv\",\"filename\":\"ShelfWide.imageset\",\"role\":\"top-shelf-image-wide\",\"size\":\"2320x720\"}],$info}" >"$b/Contents.json" ;;
  visionos*)
    devices=(--target-device vision)
    stack "$cat/AppIcon.solidimagestack" solidimagestack 512 512 "2" vision ;;
esac

log="$work/actool.log"
if ! xcrun actool "$cat" --compile "$res" --platform "$sdk" --minimum-deployment-target "$min" "${devices[@]}" \
  --app-icon $name --output-partial-info-plist "$work/icon.plist" --errors --warnings --output-format human-readable-text >"$log" 2>&1 ||
  [ ! -f "$res/Assets.car" ]; then
  cat "$log" >&2
  exit 1
fi
/usr/libexec/PlistBuddy -c "Merge $work/icon.plist" "$plist" >/dev/null
