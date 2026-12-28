#!/bin/bash
# Captures genuine 9:41 dark-mode UI screenshots on App Store Connect display classes
# (iPhone 6.3", iPhone 6.9", and iPad 13") in Simplified Chinese and English,
# then composes framed marketing preview posters for all 5 display slots
# (iphone-6.3, iphone-6.5, iphone-6.9, ipad-13, ipad-11) into appstore/previews/.
#
#   tools/appstore-shots.sh                 # capture all devices and rebuild everything
#   tools/appstore-shots.sh iphone-6.3      # capture only iphone-6.3, preserving existing raw captures
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

DERIVED="build/DerivedData"
RAW_TMP="build/appstore-raw-tmp"
OUT="appstore"

rm -rf "$RAW_TMP"
if [ "$#" -eq 0 ]; then
  rm -rf "$OUT/previews" "$OUT/raw"
  TARGETS=("iphone-6.3" "iphone-6.9" "ipad-13")
else
  TARGETS=("$@")
fi
mkdir -p "$RAW_TMP" "$OUT"

echo "== Regenerating Xcode project"
xcodegen generate >/dev/null

echo "== Refreshing opaque 1024x1024 AppIcon"
swift -module-cache-path /tmp/swift-module-cache tools/make-icon.swift Heliograph/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
cp Heliograph/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png "$OUT/AppIcon-1024.png"

capture_device() {
  local label="$1"
  local pattern="$2"
  local udid
  udid="$(xcrun simctl list devices available | grep -m1 "$pattern" | sed -E 's/.*\(([0-9A-F-]+)\).*/\1/' || true)"
  if [ -z "$udid" ]; then
    echo "ERROR: No available simulator matching '$pattern'" >&2
    exit 1
  fi

  echo "== [$label] Booting $udid"
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b
  xcrun simctl ui "$udid" appearance dark
  xcrun simctl status_bar "$udid" override \
    --time "9:41" \
    --batteryState charged \
    --batteryLevel 100 \
    --wifiMode active \
    --wifiBars 3 \
    --cellularMode active \
    --cellularBars 4

  trap 'xcrun simctl status_bar "$udid" clear >/dev/null 2>&1 || true' RETURN

  echo "== [$label] Capturing zh-Hans and en-US App Store galleries"
  TEST_RUNNER_HELIO_APPSTORE=1 xcodebuild -project Heliograph.xcodeproj -scheme Heliograph \
    -destination "platform=iOS Simulator,id=$udid" \
    -derivedDataPath "$DERIVED" \
    -only-testing:HeliographUITests/HeliographUITests/testAppStoreGalleryZh \
    -only-testing:HeliographUITests/HeliographUITests/testAppStoreGalleryEn \
    test

  local result
  result="$(ls -dt "$DERIVED"/Logs/Test/*.xcresult | head -1)"
  local export_dir
  export_dir="$(mktemp -d)"
  xcrun xcresulttool export attachments --path "$result" --output-path "$export_dir" >/dev/null

  python3 - "$export_dir" "$RAW_TMP/$label" <<'PY'
import json, pathlib, re, shutil, sys
raw, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
count = 0
for test in json.load(open(raw / 'manifest.json')):
    for att in test.get('attachments', []):
        name = re.sub(r'_\d+_[0-9A-F-]+\.(png|jpg)$', '', att.get('suggestedHumanReadableName', ''))
        exported = att.get('exportedFileName', '')
        if re.fullmatch(r'9[01]-(zh|en)-\d\d-[a-z0-9-]+', name) and exported.endswith(('.png', '.jpg')):
            shutil.copy(raw / exported, out / f'{name}.png')
            count += 1
print(f"exported {count} screenshots to {out}")
if count != 12:
    raise SystemExit(f"expected 12 screenshots, got {count}")
PY
  rm -rf "$export_dir"
  xcrun simctl status_bar "$udid" clear >/dev/null 2>&1 || true
  trap - RETURN
}

for target in "${TARGETS[@]}"; do
  case "$target" in
    iphone-6.3) capture_device "iphone-6.3" "iPhone 17 Pro (" ;;
    iphone-6.9) capture_device "iphone-6.9" "iPhone 17 Pro Max (" ;;
    ipad-13)    capture_device "ipad-13" "iPad Pro 13-inch (M5) (" ;;
    *)
      echo "ERROR: Unknown target '$target' (expected iphone-6.3, iphone-6.9, or ipad-13)" >&2
      exit 1
      ;;
  esac
done

echo "== Composing marketing preview posters"
swift -module-cache-path /tmp/swift-module-cache tools/make-appstore-previews.swift "$RAW_TMP" "$OUT"
rm -rf "$RAW_TMP"

echo "== Done! Output written to $ROOT/$OUT/"
