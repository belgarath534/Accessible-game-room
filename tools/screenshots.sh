#!/bin/bash
# Takes the App Store screenshots on the newest big iPhone and iPad simulators.
# Usage: tools/screenshots.sh <output folder>. Needs AccessibleGameRoom.xcodeproj (xcodegen generate).
set -euo pipefail
OUT="${1:-shots}"
mkdir -p "$OUT"
BUNDLE=com.accessiblegameroom.app
SHOTS="home chess werewolf dominoes spades farkle"

# The newest phone with "Pro Max" in its name, and the newest 13 inch iPad Pro.
device() { xcrun simctl list devices available -j | python3 -c "
import json, sys, re
want = sys.argv[1]
found = []
for runtime, devs in json.load(sys.stdin)['devices'].items():
    if 'iOS' not in runtime: continue
    ver = [int(x) for x in re.findall(r'\d+', runtime.split('iOS')[-1])]
    for d in devs:
        if re.search(want, d['name']): found.append((ver, d['name'], d['udid']))
found.sort()
print(found[-1][2] if found else '')
" "$1"; }

IPHONE=$(device 'iPhone \d+ Pro Max')
IPAD=$(device 'iPad Pro 13')
echo "iPhone: $IPHONE  iPad: $IPAD"
[ -n "$IPHONE" ] && [ -n "$IPAD" ] || { xcrun simctl list devices available; exit 1; }

xcodebuild build -project AccessibleGameRoom.xcodeproj -scheme AccessibleGameRoom -configuration Release \
  -destination "id=$IPHONE" -derivedDataPath "$RUNNER_TEMP/dd" CODE_SIGNING_ALLOWED=NO \
  | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
APP=$(ls -d "$RUNNER_TEMP"/dd/Build/Products/Release-iphonesimulator/*.app)

for pair in "iphone:$IPHONE" "ipad:$IPAD"; do
  kind=${pair%%:*}; udid=${pair#*:}
  xcrun simctl boot "$udid" || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl status_bar "$udid" override --time "9:41" --batteryState charged --batteryLevel 100 \
    --cellularMode active --cellularBars 4 --wifiBars 3 || true
  xcrun simctl ui "$udid" appearance dark || true
  xcrun simctl install "$udid" "$APP"
  n=1
  for shot in $SHOTS; do
    xcrun simctl terminate "$udid" "$BUNDLE" 2>/dev/null || true
    if [ "$shot" = home ]; then
      xcrun simctl launch "$udid" "$BUNDLE"
    else
      xcrun simctl launch "$udid" "$BUNDLE" -shot "$shot"
    fi
    sleep 8
    xcrun simctl io "$udid" screenshot "$OUT/$kind-$n-$shot.png"
    n=$((n + 1))
  done
  xcrun simctl shutdown "$udid" || true
done
ls -l "$OUT"
