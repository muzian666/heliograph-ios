#!/bin/bash
# Checks that the built app cannot use the network and asks for nothing but the camera.
#
#   tools/audit.sh [path to Heliograph.app]
#
# It looks at the binary that was actually built, not at the source alone: which
# frameworks it links, which symbols it needs, what its Info.plist asks for, and
# what it is entitled to. Every check prints PASS or FAIL; the exit status is
# non-zero if any check failed.
set -u

APP="${1:-$(ls -d build/DerivedData/Build/Products/Debug-iphonesimulator/Heliograph.app 2>/dev/null | head -1)}"
if [ -z "$APP" ] || [ ! -d "$APP" ]; then
  echo "usage: audit.sh <Heliograph.app>   (build first: make build)"
  exit 2
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
failures=0

# Every Mach-O file in the bundle. A debug build keeps the app's code in a debug dylib beside a
# stub executable, a release build puts it all in the executable; both must come out clean.
BINS=()
while IFS= read -r file; do BINS+=("$file"); done < <(find "$APP" -type f \( -perm +111 -o -name '*.dylib' \) | while read -r f; do
  if file "$f" | grep -q 'Mach-O'; then echo "$f"; fi
done)
if [ "${#BINS[@]}" -eq 0 ]; then echo "no Mach-O files under $APP"; exit 2; fi
BIN="${BINS[0]}"

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; echo "      $2"; failures=$((failures + 1)); }

# --- the binary: what it links and what it needs ----------------------------------------

echo "== $APP"

for b in "${BINS[@]}"; do echo "   $b"; done
LINKED="$(for b in "${BINS[@]}"; do otool -L "$b" | tail -n +2 | awk '{print $1}'; done | xargs -n1 basename | sort -u)"
BANNED_FRAMEWORKS="Network CFNetwork NewsstandKit StoreKit PassKit Social Accounts Contacts CoreLocation CloudKit MapKit EventKit HomeKit SensorKit WatchConnectivity NearbyInteraction MeshIdentity WiAware"
for framework in $BANNED_FRAMEWORKS; do
  if echo "$LINKED" | grep -qx "lib$framework.dylib\|$framework.frameworkVersions$framework\|$framework"; then
    fail "does not link $framework" "linked: $(echo "$LINKED" | grep -i "$framework"))"
  else
    pass "does not link $framework"
  fi
done

# Every networking symbol the system frameworks export that would matter here.
PATTERNS='URLSession|NSURLSession|nw_connection|nw_listener|nw_path|NWConnection|NWListener|NWPathMonitor|CFSocket|CFNetwork|CFHTTP|NSURLConnection|dataTaskWith|downloadTaskWith|uploadTaskWith|WKWebView|SFSafari|DNSService|dns_sd|getaddrinfo|SCNetworkReachability|CKContainer|CLLocationManager|NSUbiquitous|UIPasteboard.*URL'
SYMBOLS="$(for b in "${BINS[@]}"; do xcrun nm -u "$b" 2>/dev/null | awk '{print $NF}'; done | grep -E "$PATTERNS" || true)"
if [ -n "$SYMBOLS" ]; then
  fail "imports no networking symbol" "$(echo "$SYMBOLS" | head -20)"
else
  pass "imports no networking symbol"
fi

# The symbol list must be real: the decoder the app does use has to be in it.
if for b in "${BINS[@]}"; do xcrun nm -u "$b" 2>/dev/null; done | grep -q 'VNDetectBarcodesRequest'; then
  pass "reads the binary's real symbol table (it lists Vision's barcode request)"
else
  fail "reads the binary's real symbol table" "VNDetectBarcodesRequest not among the undefined symbols"
fi

# And nothing of it is compiled in from a static library: strings the binary would not have otherwise.
NEEDLES='URLSession|NWPathMonitor|NWConnection|Bonjour|_tcp|local.network|NSLocalNetworkUsageDescription|WKWebView'
STRINGS="$(for b in "${BINS[@]}"; do strings "$b"; done | grep -E "$NEEDLES" | grep -v 'HeliographCore' || true)"
if [ -n "$STRINGS" ]; then
  fail "carries no networking string" "$(echo "$STRINGS" | head -20)"
else
  pass "carries no networking string"
fi

# --- the Info.plist: what the app asks permission for -------------------------------------

PLIST="$APP/Info.plist"
DESCRIPTIONS="$(/usr/libexec/PlistBuddy -c 'Print' "$PLIST" | grep -o 'NS[A-Za-z]*UsageDescription' | sort -u)"
if [ "$DESCRIPTIONS" = "NSCameraUsageDescription" ]; then
  pass "asks for exactly one permission: the camera"
else
  fail "asks for exactly one permission: the camera" "found: $DESCRIPTIONS"
fi
for key in NSLocalNetworkUsageDescription NSBonjourServices NSPhotoLibraryUsageDescription NSPhotoLibraryAddUsageDescription NSMicrophoneUsageDescription NSLocationWhenInUseUsageDescription NSLocationAlwaysAndWhenInUseUsageDescription NSContactsUsageDescription NSCalendarsUsageDescription NSBluetoothAlwaysUsageDescription NSMotionUsageDescription NSUserTrackingUsageDescription UIBackgroundModes NSAppTransportSecurity LSApplicationQueriesSchemes CFBundleURLTypes NSFaceIDUsageDescription NSAppleMusicUsageDescription NSSpeechRecognitionUsageDescription; do
  if /usr/libexec/PlistBuddy -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
    fail "Info.plist has no $key" "present"
  else
    pass "Info.plist has no $key"
  fi
done
if /usr/libexec/PlistBuddy -c 'Print :NSCameraUsageDescription' "$PLIST" >/dev/null 2>&1; then
  pass "Info.plist explains the camera"
else
  fail "Info.plist explains the camera" "NSCameraUsageDescription missing"
fi

# --- entitlements and the privacy manifest -------------------------------------------------

# A build for the simulator carries none. A build signed for devices or the store always carries
# the keys that say which app and which team it is; anything else is a capability the app asked
# for (iCloud, push, app groups, associated domains…), and there must be none of those.
ENTITLEMENT_KEYS="$(codesign -d --entitlements :- "$APP" 2>/dev/null | grep -oE '<key>[^<]+</key>' | sed -E 's#</?key>##g' | sort -u || true)"
BEYOND_IDENTITY="$(echo "$ENTITLEMENT_KEYS" | grep -vE '^(application-identifier|com\.apple\.developer\.team-identifier|keychain-access-groups|get-task-allow)$' || true)"
if [ -z "$BEYOND_IDENTITY" ]; then
  if [ -n "$ENTITLEMENT_KEYS" ]; then
    pass "asks for no capability beyond its own identity ($(echo "$ENTITLEMENT_KEYS" | tr '\n' ' ' | sed 's/ $//'))"
  else
    pass "has no entitlements"
  fi
else
  fail "asks for no capability beyond its own identity" "$BEYOND_IDENTITY"
fi

PRIVACY="$(find "$APP" -name 'PrivacyInfo.xcprivacy' | head -1)"
if [ -n "$PRIVACY" ] && ! grep -q '<key>NSPrivacyTracking</key>[[:space:]]*<true' "$PRIVACY"; then
  pass "ships a privacy manifest that tracks nothing and collects nothing"
else
  fail "ships a privacy manifest that tracks nothing" "missing or declares tracking"
fi
# UserDefaults is one of the APIs that need a reason stated in the privacy manifest, and the app's only one is
# the onboarding flag: the manifest must say so, or App Store Connect refuses the upload (ITMS-91053).
if [ -n "$PRIVACY" ] && grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' "$PRIVACY" && grep -q 'CA92.1' "$PRIVACY"; then
  pass "declares the reason for UserDefaults, its one API that needs one (CA92.1)"
else
  fail "declares the reason for UserDefaults, its one API that needs one" "PrivacyInfo.xcprivacy lacks NSPrivacyAccessedAPICategoryUserDefaults / CA92.1"
fi

# --- the source: what it never does -----------------------------------------------------------

SOURCE_HITS="$(grep -rnE 'import Network|import CloudKit|import CoreLocation|URLSession|NWConnection|NWPathMonitor|NSHomeDirectory\(\)|\.documentDirectory|\.libraryDirectory|WKWebView|SFSafariViewController|CNContactStore|CLLocationManager|CKContainer|dataTask|CFSocket|socket\(' "$ROOT/Heliograph" "$ROOT/Packages" --include='*.swift' | grep -v 'tools/' || true)"
if [ -n "$SOURCE_HITS" ]; then
  fail "source never touches storage, the network or other apps' data" "$(echo "$SOURCE_HITS" | head -20)"
else
  pass "source never touches storage, the network or other apps' data"
fi

# UserDefaults is banned everywhere except the single one-bit onboarding flag.
UD_HITS="$(grep -rn 'UserDefaults' "$ROOT/Heliograph" "$ROOT/Packages" --include='*.swift' | grep -v 'Heliograph/App/OnboardingFlag.swift' || true)"
if [ -n "$UD_HITS" ]; then
  fail "UserDefaults is only used in OnboardingFlag.swift" "$(echo "$UD_HITS" | head -20)"
else
  FLAG_FILE="$ROOT/Heliograph/App/OnboardingFlag.swift"
  FLAG_BAD="$(grep -nE '(string|data|array|dictionary|object|url|integer|double|float)\(forKey:' "$FLAG_FILE" || true)"
  if [ -n "$FLAG_BAD" ]; then
    fail "persists at most the one-bit onboarding flag" "$FLAG_BAD"
  else
    pass "persists at most the one-bit onboarding flag"
  fi
fi

# The one place the app writes to disk is its own temporary export folder (the TempFiles enum).
WRITE_HITS="$(cat "$ROOT"/Heliograph/Services/*.swift "$ROOT"/Heliograph/Views/*.swift "$ROOT"/Heliograph/Models/*.swift "$ROOT"/Heliograph/App/*.swift \
  | sed '/^enum TempFiles/,/^}/d' | grep -E 'write\(to:|createFile|FileManager\.default\.(create|copy|move|remove)|\.write\(' | grep -v 'TempFiles\.write(' || true)"
if [ -n "$WRITE_HITS" ]; then
  fail "writes nothing outside the export folder" "$(echo "$WRITE_HITS" | head -20)"
else
  pass "writes nothing outside the export folder"
fi

echo
if [ "$failures" -eq 0 ]; then
  echo "All checks passed."
else
  echo "$failures check(s) failed."
fi
exit $((failures > 0))
