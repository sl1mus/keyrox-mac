#!/bin/bash
# CI-only packaging verification. Does not launch the app, install it, or publish a release.
set -euo pipefail
export LC_ALL=C
test "$#" -eq 1
dmg="$1"
root="$(cd "$(dirname "$0")/.." && pwd)"
dmg="$(cd "$(dirname "$dmg")" && pwd)/$(basename "$dmg")"
test -f "$dmg"
echo '=== BEGIN KR-CANDIDATE-DMG-001 ==='
mount="$(mktemp -d)"
attached=0
cleanup() {
  local rc=$?
  trap - EXIT
  if [[ "$attached" == 1 ]]; then
    hdiutil detach "$mount" >/dev/null || rc=1
  fi
  rmdir "$mount" 2>/dev/null || rc=1
  echo "RC=$rc"
  echo '=== END KR-CANDIDATE-DMG-001 ==='
  exit "$rc"
}
trap cleanup EXIT
hdiutil verify "$dmg" >/dev/null
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg" >/dev/null
attached=1
app="$mount/Keyrox.app"
res="$app/Contents/Resources"
test -d "$app"
codesign --verify --deep --strict --verbose=2 "$app"
for exe in "$app/Contents/MacOS/Keyrox" "$app/Contents/MacOS/keyrox-watchdog" "$root/keyrox-ctl" "$root/daemon/keyrox-watchdog"; do
  test -f "$exe"
  lipo "$exe" -verify_arch arm64 x86_64
  lipo -archs "$exe"
  echo "PASS: universal $(basename "$exe")"
done
plutil -lint "$app/Contents/Info.plist"
plutil -lint "$res/io.github.sl1mus.keyrox-watchdog.plist"
expected="$(printf '%s\n' ASSET_PROVENANCE.md Keyrox.icns LICENSE io.github.sl1mus.keyrox-watchdog.plist ui/app.js ui/assets/logo.svg ui/index.html ui/keys.js ui/style.css | sort)"
actual="$(cd "$res" && find . -type f | sed 's|^\./||' | sort)"
test "$actual" = "$expected"
test -z "$(find "$res" -type l -print)"
for rel in app.js index.html keys.js style.css; do
  cmp "$res/ui/$rel" "$root/gui/ui/$rel"
done
cmp "$res/ui/assets/logo.svg" "$root/gui/assets/logo.svg"
cmp "$res/Keyrox.icns" "$root/gui/assets/Keyrox.icns"
cmp "$res/LICENSE" "$root/LICENSE"
cmp "$res/ASSET_PROVENANCE.md" "$root/docs/ASSET_PROVENANCE.md"
echo 'PASS: resource allowlist and source byte comparisons'
echo 'NOTE: ad-hoc signature integrity only; no Developer ID or notarization claim'
shasum -a 256 "$dmg"
echo 'PASS: read-only candidate DMG verification (not published)'
