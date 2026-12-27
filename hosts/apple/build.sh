#!/bin/bash
set -euo pipefail

die() { echo "build.sh: $*" >&2; exit 1; }
usage() {
  cat <<'U'
usage: build.sh --core-dir DIR --entry NAME --platform PLATFORM --name NAME --bundle-id ID --version X.Y.Z --out DIR
                [--icon PNG] [--assets DIR] [--team ID] [--debug]
platforms: macos ios ios-sim tvos tvos-sim watchos watchos-sim visionos visionos-sim
U
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
core= entry= platform= name= id= version= icon= out= team= assets= debug=
while [ $# -gt 0 ]; do
  case $1 in
    -h|--help) usage; exit 0 ;;
    --debug) debug=1; shift; continue ;;
  esac
  [ $# -ge 2 ] || die "$1 needs a value"
  case $1 in
    --core-dir) core=$2 ;; --entry) entry=$2 ;; --platform) platform=$2 ;; --name) name=$2 ;;
    --bundle-id) id=$2 ;; --version) version=$2 ;; --icon) icon=$2 ;; --out) out=$2 ;;
    --team) team=$2 ;; --assets) assets=$2 ;; *) die "unknown option $1" ;;
  esac
  shift 2
done

for v in core:core-dir entry:entry platform:platform name:name id:bundle-id version:version out:out; do
  var=${v%%:*}; [ -n "${!var}" ] || die "--${v#*:} is required"
done
[ -f "$core/package.blood" ] || die "no package.blood in $core"
[ -z "$icon" ] || [ -f "$icon" ] || die "no icon at $icon"
[ -z "$assets" ] || [ -d "$assets" ] || die "no assets directory at $assets"
[[ $id =~ ^[A-Za-z0-9.-]+$ ]] || die "invalid bundle id $id"
[[ $version =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || die "invalid version $version"
[[ $name != */* && $name != .* ]] || die "invalid name $name"

case $platform in
  macos)        sdk=macosx            blood=macos-arm64        triple=arm64-apple-macosx15.0               min=15.0 plat=MacOSX ;;
  ios)          sdk=iphoneos          blood=ios-arm64          triple=arm64-apple-ios17.4                  min=17.4 plat=iPhoneOS ;;
  ios-sim)      sdk=iphonesimulator   blood=ios-sim-arm64      triple=arm64-apple-ios17.4-simulator        min=17.4 plat=iPhoneSimulator ;;
  tvos)         sdk=appletvos         blood=tvos-arm64         triple=arm64-apple-tvos17.4                 min=17.4 plat=AppleTVOS ;;
  tvos-sim)     sdk=appletvsimulator  blood=tvos-sim-arm64     triple=arm64-apple-tvos17.4-simulator       min=17.4 plat=AppleTVSimulator ;;
  watchos)      sdk=watchos           blood=watchos-arm64      triple=arm64-apple-watchos26.0              min=26.0 plat=WatchOS ;;
  watchos-sim)  sdk=watchsimulator    blood=watchos-sim-arm64  triple=arm64-apple-watchos10.4-simulator    min=10.4 plat=WatchSimulator ;;
  visionos)     sdk=xros              blood=visionos-arm64     triple=arm64-apple-xros1.1                  min=1.1  plat=XROS ;;
  visionos-sim) sdk=xrsimulator       blood=visionos-sim-arm64 triple=arm64-apple-xros1.1-simulator        min=1.1  plat=XRSimulator ;;
  *) die "unknown platform $platform" ;;
esac

[ "$(uname -m)" = arm64 ] || die "an Apple silicon Mac is required"
sdkpath=$(xcrun --sdk $sdk --show-sdk-path 2>/dev/null) || die "the $sdk SDK is missing; add it in Xcode > Settings > Components"
bloodc=$(command -v blood || true)
[ -n "$bloodc" ] || bloodc=$HOME/.blood/bin/blood
[ -x "$bloodc" ] || die "blood is not installed; see https://blood-lang.org"

mkdir -p "$out"
out=$(cd "$out" && pwd)
app="$out/$name.app"
work=$(mktemp -d "${TMPDIR:-/tmp}/bor-apple.XXXXXX")
trap 'rm -rf "$work"' EXIT

(cd "$core" && "$bloodc" build "$entry" --emit staticlib --target "$blood" -o "$work/libcore.a") >"$work/blood.log" 2>&1 ||
  { cat "$work/blood.log" >&2; die "the core did not build for $blood"; }

rm -rf "$app"
if [ $platform = macos ]; then
  bin="$app/Contents/MacOS" res="$app/Contents/Resources" plist="$app/Contents/Info.plist"
else
  bin=$app res=$app plist="$app/Info.plist"
fi
mkdir -p "$bin" "$res"

flags=(-O -whole-module-optimization)
[ -z "$debug" ] || flags=(-Onone -D DEBUG)
xcrun --sdk $sdk swiftc "${flags[@]}" -swift-version 6 -parse-as-library -module-name BorHost \
  -target $triple -sdk "$sdkpath" -import-objc-header "$here/host/bor.h" -module-cache-path "$work/modules" \
  "$here"/host/*.swift "$work/libcore.a" -o "$bin/$name" || die "the host did not compile for $platform"
[ -n "$debug" ] || xcrun strip -x "$bin/$name" 2>/dev/null

put() { plutil -insert "$1" "-$2" "$3" "$plist"; }
plutil -create xml1 "$plist"
put CFBundleDevelopmentRegion string en
put CFBundleExecutable string "$name"
put CFBundleIdentifier string "$id"
put CFBundleInfoDictionaryVersion string 6.0
put CFBundleName string "$name"
put CFBundleDisplayName string "$name"
put CFBundlePackageType string APPL
put CFBundleShortVersionString string "$version"
put CFBundleVersion string "$version"
put CFBundleSupportedPlatforms json "[\"$plat\"]"
put DTPlatformName string $sdk
put DTSDKName string "$sdk$(xcrun --sdk $sdk --show-sdk-version)"
put NSAppTransportSecurity json '{"NSAllowsLocalNetworking":true}'
families=
case $platform in
  macos) put LSMinimumSystemVersion string $min; put NSHighResolutionCapable bool true ;;
  ios*)
    families='[1,2]'
    put UILaunchScreen json '{}'
    put UIApplicationSceneManifest json '{"UIApplicationSupportsMultipleScenes":false,"UISceneConfigurations":{}}'
    all='["UIInterfaceOrientationPortrait","UIInterfaceOrientationPortraitUpsideDown","UIInterfaceOrientationLandscapeLeft","UIInterfaceOrientationLandscapeRight"]'
    put UISupportedInterfaceOrientations json "$all" ;;
  tvos*) families='[3]'; put UILaunchScreen json '{}' ;;
  watchos*) families='[4]'; put WKApplication bool true; put WKWatchOnly bool true ;;
  visionos*) families='[7]'
    put UIApplicationSceneManifest json '{"UIApplicationSupportsMultipleScenes":false,"UISceneConfigurations":{}}' ;;
esac
if [ -n "$families" ]; then
  put MinimumOSVersion string $min
  put UIDeviceFamily json "$families"
  case $platform in *-sim|watchos) ;; *) put UIRequiredDeviceCapabilities json '["arm64"]' ;; esac
fi

[ -z "$assets" ] || cp -R "$assets" "$res/assets"
[ -z "$icon" ] || "$here/icon.sh" $platform $sdk $min "$icon" "$res" "$plist" "$work" || die "the icon did not build for $platform"

case $platform in
  macos|*-sim) [ -n "$team" ] && [ $platform = macos ] || codesign --force --sign - "$app" 2>/dev/null || die "ad-hoc signing failed" ;;
esac
if [ -n "$team" ]; then
  case $platform in *-sim) ;; *) "$here/sign.sh" "$app" "$team" "$id" $platform "$work" || { rm -rf "$app"; die "signing failed"; } ;; esac
elif [[ $platform != macos && $platform != *-sim ]]; then
  echo "build.sh: unsigned device build; pass --team to sign it" >&2
fi
echo "$app"
