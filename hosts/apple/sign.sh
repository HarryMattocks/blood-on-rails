#!/bin/bash
# sign.sh APP TEAM BUNDLE_ID PLATFORM WORK — called by build.sh only when --team is given
set -euo pipefail
app=$1 team=$2 id=$3 platform=$4 work=$5
die() { echo "sign.sh: $*" >&2; exit 1; }

identity=
while read -r sha; do
  subject=$(security find-certificate -a -Z -p | awk -v s="$sha" '/^SHA-1 hash:/ {on = ($3 == s)} on && /BEGIN CERT/ {p = 1} p {print} /END CERT/ && p {exit}' | openssl x509 -noout -subject 2>/dev/null || true)
  if [[ $subject =~ OU\ *=\ *$team ]]; then identity=$sha; break; fi
done < <(security find-identity -v -p codesigning | awk '/^ *[0-9]+\)/ {print $2}')
[ -n "$identity" ] || die "no signing identity for team $team in the keychain"

if [ "$platform" = macos ]; then
  codesign --force --options runtime --timestamp=none --sign "$identity" "$app"
  exit
fi

found=
for dir in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles" "$HOME/Library/MobileDevice/Provisioning Profiles"; do
  for p in "$dir"/*.mobileprovision; do
    [ -f "$p" ] || continue
    security cms -D -i "$p" >"$work/profile.plist" 2>/dev/null || continue
    want=$(/usr/libexec/PlistBuddy -c "Print :Entitlements:application-identifier" "$work/profile.plist" 2>/dev/null || true)
    if [ "$want" = "$team.$id" ]; then found=$p; break 2; fi
    [ "$want" != "$team.*" ] || found=$p
  done
done
[ -n "$found" ] || die "no provisioning profile for $team.$id; create one in Xcode first"
security cms -D -i "$found" >"$work/profile.plist"
plutil -extract Entitlements xml1 -o "$work/app.entitlements" "$work/profile.plist"
/usr/libexec/PlistBuddy -c "Set :application-identifier $team.$id" "$work/app.entitlements"
cp "$found" "$app/embedded.mobileprovision"
codesign --force --sign "$identity" --entitlements "$work/app.entitlements" "$app"
