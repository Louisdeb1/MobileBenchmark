#!/bin/bash
# Builds one app for the iPad simulator, takes its screenshots and, for Tracé, runs the level check.
# Usage: simulator_shots.sh <App> <bundle id> <simulator udid> <output dir> <shot numbers...>
# Each shot launches the app with `-shot N`, waits for Documents/shot-ready, then captures the screen.
set -euo pipefail

APP="$1"; BUNDLE="$2"; UDID="$3"
mkdir -p "$4"
OUT="$(cd "$4" && pwd)"
shift 4
SHOTS=("$@")

cd "$(dirname "$0")/../$APP"
xcodegen generate --quiet

LOG="$OUT/$APP-simulator-build.log"
if ! xcodebuild \
    -project "$APP.xcodeproj" \
    -scheme "$APP" \
    -configuration Release \
    -destination "id=$UDID" \
    -derivedDataPath build-sim \
    CODE_SIGN_IDENTITY=- \
    CODE_SIGNING_REQUIRED=NO \
    build > "$LOG" 2>&1; then
  grep -E "(error|fatal error):" "$LOG" | sort -u | head -80 || true
  tail -30 "$LOG"
  exit 1
fi

APP_DIR="$(find build-sim/Build/Products/Release-iphonesimulator -maxdepth 1 -name '*.app' | head -1)"
xcrun simctl install "$UDID" "$APP_DIR"
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
mkdir -p "$DATA/Documents"

wait_for() {
  local file="$1" seconds="$2"
  for _ in $(seq 1 $((seconds * 2))); do
    [ -f "$file" ] && return 0
    sleep 0.5
  done
  return 1
}

for n in "${SHOTS[@]}"; do
  rm -f "$DATA/Documents/shot-ready"
  xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" -shot "$n" > /dev/null
  if wait_for "$DATA/Documents/shot-ready" 90; then
    sleep 1
  else
    echo "::warning title=$APP::shot $n never signalled ready, capturing anyway"
  fi
  xcrun simctl io "$UDID" screenshot "$OUT/$APP-$n.png" > /dev/null
  echo "$APP shot $n captured"
done
xcrun simctl terminate "$UDID" "$BUNDLE" 2> /dev/null || true

if [ -f Sources/TraceVerify.swift ]; then
  rm -f "$DATA/Documents/verify.txt"
  xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" -verify > /dev/null
  if ! wait_for "$DATA/Documents/verify.txt" 240; then
    echo "::error title=$APP::level check did not finish"
    exit 1
  fi
  cp "$DATA/Documents/verify.txt" "$OUT/$APP-verify.txt"
  cat "$OUT/$APP-verify.txt"
  xcrun simctl terminate "$UDID" "$BUNDLE" 2> /dev/null || true
  if ! grep -q "RESULT OK" "$OUT/$APP-verify.txt"; then
    echo "::error title=$APP::a sheet's reference solution does not reach three stars"
    exit 1
  fi
fi
