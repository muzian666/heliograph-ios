#!/bin/bash
# Walks every page of the app on the simulator with the UI tests and leaves a
# picture of each page in build/shots/.
#
#   tools/ui-shots.sh [simulator, default: iPhone 17 Pro]
#
# The pictures are the screenshots the UI tests attach to their results; they
# are exported from the newest result bundle and named as the tests named them.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
NAME="${1:-iPhone 17 Pro}"
DERIVED=build/DerivedData
mkdir -p build/shots
find build/shots -name '*.png' -delete
xcodegen generate >/dev/null
xcodebuild -project Heliograph.xcodeproj -scheme Heliograph \
  -destination "platform=iOS Simulator,name=$NAME" -derivedDataPath "$DERIVED" \
  -only-testing:HeliographUITests test 2>&1 \
  | grep -E "error:|Test Case.*(passed|failed|skipped)|Executed|TEST (SUCCEEDED|FAILED)|!! " | sort -u

RESULT="$(ls -dt "$DERIVED"/Logs/Test/*.xcresult | head -1)"
RAW="$(mktemp -d)"
trap 'rm -rf "$RAW"' EXIT
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$RAW" >/dev/null
python3 - "$RAW" build/shots <<'PY'
import json, pathlib, re, shutil, sys
raw, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
for test in json.load(open(raw / 'manifest.json')):
    for attachment in test.get('attachments', []):
        name = re.sub(r'_\d+_[0-9A-F-]+\.(png|jpg)$', '', attachment.get('suggestedHumanReadableName', ''))
        exported = attachment.get('exportedFileName', '')
        if re.fullmatch(r'\d\d-[a-z0-9-]+', name) and exported.endswith(('.png', '.jpg')):
            shutil.copy(raw / exported, out / f'{name}.png')
print(sorted(p.name for p in out.glob('*.png')))
PY
echo "pictures: $ROOT/build/shots"
