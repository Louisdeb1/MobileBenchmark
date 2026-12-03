#!/usr/bin/env bash
# Compiles every built-in shader exactly like the app does at runtime
# (header + preset + footer), so a broken example never ships.
set -euo pipefail
cd "$(dirname "$0")/Resources/Shaders"

if ! xcrun -sdk iphoneos -f metal >/dev/null 2>&1; then
  xcodebuild -downloadComponent MetalToolchain >/dev/null 2>&1 || true
fi
if ! xcrun -sdk iphoneos -f metal >/dev/null 2>&1; then
  echo "::warning::Metal compiler not found, shader presets not validated"
  exit 0
fi

tmp="$(mktemp -d)"
status=0
for f in preset-*.txt template-new.txt; do
  src="$tmp/${f%.txt}.metal"
  { printf '%s\n' "$(cat header.txt)"; cat "$f"; printf '\n'; cat footer.txt; } > "$src"
  if xcrun -sdk iphoneos metal -std=metal3.1 -c "$src" -o "$tmp/out.air" 2> "$tmp/err.log"; then
    echo "OK    $f"
  else
    echo "FAIL  $f"; cat "$tmp/err.log"; status=1
  fi
done
exit $status
