#!/bin/bash
# Builds one app of iPadApps/ into an unsigned iPad .ipa (macOS + Xcode + XcodeGen).
# Usage: build_app.sh <App> <output dir>
# Writes <output dir>/<App>.ipa and <output dir>/<App>-build.log.
set -euo pipefail

APP="$1"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
LOG="$OUT/$APP-build.log"

cd "$(dirname "$0")/../$APP"

if [ -x ci-check.sh ]; then
  ./ci-check.sh
fi

xcodegen generate --quiet

if ! xcodebuild \
    -project "$APP.xcodeproj" \
    -scheme "$APP" \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    build > "$LOG" 2>&1; then
  echo "---- $APP: compiler errors ----"
  grep -E "(error|fatal error):" "$LOG" | sort -u | head -150 || true
  echo "---- $APP: end of log ----"
  tail -40 "$LOG"
  exit 1
fi

echo "$APP: $(grep -c 'warning:' "$LOG" || true) warning(s)"
grep -E "warning:" "$LOG" | grep -v "appintentsmetadataprocessor" | sort -u | head -40 || true

APP_DIR="$(find build/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' | head -1)"
test -d "$APP_DIR"
plutil -p "$APP_DIR/Info.plist" | grep -E 'CFBundle(Identifier|DisplayName|ShortVersionString)|MinimumOSVersion|UIDeviceFamily' -A2 || true

rm -rf out && mkdir -p out/Payload
ditto "$APP_DIR" "out/Payload/$(basename "$APP_DIR")"
rm -f "$OUT/$APP.ipa"
(cd out && zip -qry "$OUT/$APP.ipa" Payload)
ls -lh "$OUT/$APP.ipa"
