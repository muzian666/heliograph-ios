#!/bin/bash
# Puts a Release build of the app into App Store Connect.
#
#   tools/archive-and-upload.sh            archive for devices, check it, then upload it
#   tools/archive-and-upload.sh --export   the same, but stop at an .ipa next to the archive
#
# Signing is automatic with the Team that is in the project, and the upload is authenticated
# by the Apple ID signed in to Xcode: there is no key and no password in this repository.
# The project is used as it is and never regenerated — a regeneration drops the Team picked in
# Xcode (see README.md).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ARCHIVE="build/archive/Heliograph.xcarchive"
PRODUCTS="build/DerivedData-archive"
MODE="upload"
for argument in "$@"; do
  case "$argument" in
    --export) MODE="export" ;;
    *) echo "usage: tools/archive-and-upload.sh [--export]" >&2; exit 2 ;;
  esac
done

if [ ! -d Heliograph.xcodeproj ]; then
  echo "Heliograph.xcodeproj is missing: run 'make gen', then pick the Team in Xcode." >&2
  exit 1
fi
TEAM="$(sed -nE 's/^[[:space:]]*DEVELOPMENT_TEAM = ([A-Z0-9]+);[[:space:]]*$/\1/p' Heliograph.xcodeproj/project.pbxproj | sort -u | head -1)"
if [ -z "$TEAM" ]; then
  echo "No signing Team in Heliograph.xcodeproj: open it in Xcode and pick the Team first." >&2
  exit 1
fi
if [ "$TEAM" != "$(/usr/libexec/PlistBuddy -c 'Print :teamID' tools/UploadOptions.plist)" ]; then
  echo "The Team in the project ($TEAM) is not the one in tools/UploadOptions.plist." >&2
  exit 1
fi

echo "== archiving a Release build for devices"
rm -rf "$ARCHIVE" build/archive/upload build/archive/export
xcodebuild -project Heliograph.xcodeproj -scheme Heliograph -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" -derivedDataPath "$PRODUCTS" \
  -allowProvisioningUpdates archive 2>&1 \
  | grep -E "error:|warning: .*(deployment|icon|privacy)|ARCHIVE (SUCCEEDED|FAILED)|!! "

echo "== checking what was built"
tools/audit.sh "$ARCHIVE/Products/Applications/Heliograph.app"

OPTIONS="tools/UploadOptions.plist"
if [ "$MODE" = "export" ]; then
  # The same options, with the destination changed to a file instead of an upload.
  OPTIONS="build/archive/ExportOptions.plist"
  cp tools/UploadOptions.plist "$OPTIONS"
  /usr/libexec/PlistBuddy -c "Set :destination export" "$OPTIONS"
fi

echo "== $MODE"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OPTIONS" \
  -exportPath "build/archive/$MODE" -allowProvisioningUpdates 2>&1 \
  | grep -E "error|EXPORT (SUCCEEDED|FAILED)|Upload succeeded|Uploaded|!! "

if [ "$MODE" = "export" ]; then
  echo "ipa: $ROOT/build/archive/export/Heliograph.ipa"
else
  echo "uploaded to App Store Connect; it shows up under TestFlight after processing"
fi
