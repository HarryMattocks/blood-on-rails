#!/bin/bash
set -euo pipefail
die() { echo "run.sh: $*" >&2; exit 1; }

app= device= launch=1
while [ $# -gt 0 ]; do
  case $1 in
    -h|--help) echo "usage: run.sh APP [--device NAME_OR_UDID] [--no-launch]"; exit 0 ;;
    --device) [ $# -ge 2 ] || die "--device needs a value"; device=$2; shift 2 ;;
    --no-launch) launch=; shift ;;
    -*) die "unknown option $1" ;;
    *) app=${1%/}; shift ;;
  esac
done
[ -d "$app" ] || die "no app at ${app:-(none given)}"

if [ -d "$app/Contents" ]; then
  [ -z "$launch" ] || open "$app"
  exit
fi

key() { plutil -extract "$1" raw "$app/Info.plist"; }
case $(key CFBundleSupportedPlatforms.0) in
  iPhoneSimulator) os=iOS ;;
  AppleTVSimulator) os=tvOS ;;
  WatchSimulator) os=watchOS ;;
  XRSimulator) os=xrOS ;;
  *) die "this is a device build; install it with: xcrun devicectl device install app --device ID '$app'" ;;
esac

udid=$(xcrun simctl list devices available --json | python3 -Ic '
import json, sys
os, want = sys.argv[1:]
found = [d for r, ds in json.load(sys.stdin)["devices"].items() if ".SimRuntime." + os + "-" in r for d in ds]
hits = [d for d in found if want in (d["udid"], d["name"]) or (not want and d["state"] == "Booted")]
print(hits[0]["udid"] if hits else "none" if found else "missing")' $os "$device")
case $udid in
  missing) die "no ${os/xrOS/visionOS} simulator is installed; add the runtime in Xcode > Settings > Components" ;;
  none) [ -n "$device" ] && die "no ${os/xrOS/visionOS} simulator called $device" || die "no ${os/xrOS/visionOS} simulator is booted; pass --device" ;;
esac

xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$app"
[ -z "$launch" ] || xcrun simctl launch --terminate-running-process "$udid" "$(key CFBundleIdentifier)"
