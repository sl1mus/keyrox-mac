#!/bin/bash
# Fixed release digests recorded from GitHub REST API on 2026-12-15.
# Only inspect files on a disposable runner. Do not execute or install release binaries.
set -euo pipefail
export LC_ALL=C
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
mount="$tmp/mount"
mkdir "$mount"
attached=0
cleanup() {
  local rc=$?
  trap - EXIT
  if [[ "$attached" == 1 ]]; then
    hdiutil detach "$mount" >/dev/null || { echo "FAIL: detach"; exit 1; }
  fi
  rm -rf "$tmp"
  echo "RC=$rc"
  echo '=== END KR-HISTORICAL-DMG-001 ==='
  exit "$rc"
}
trap cleanup EXIT
echo '=== BEGIN KR-HISTORICAL-DMG-001 ==='
python3 "$root/scripts/font_name_table.py" "$root/gui/assets/OpenSans.ttf" || true
inspected=0
while IFS=$'\t' read -r tag digest bytes; do
  [[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
  [[ "$digest" =~ ^[a-f0-9]{64}$ ]]
  dmg="$tmp/Keyrox-$tag.dmg"
  echo "RELEASE=$tag EXPECTED_BYTES=$bytes"
  curl --proto '=https' --proto-redir '=https' --fail --location --silent --show-error --max-time 60 \
    "https://github.com/sl1mus/keyrox-mac/releases/download/$tag/Keyrox-macOS.dmg" --output "$dmg"
  test "$(stat -f %z "$dmg")" = "$bytes"
  printf '%s  %s\n' "$digest" "$dmg" | shasum -a 256 -c -
  hdiutil verify "$dmg" >/dev/null
  hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
  attached=1
  app="$mount/Keyrox.app"
  test -d "$app" && test ! -L "$app"
  # Do not dereference untrusted bundle symlinks.
  if [[ -n "$(find "$app" -type l -print -quit)" ]]; then
    echo "FINDING: bundle contains symlinks; manual inspection required"
    exit 2
  fi
  plist="$app/Contents/Info.plist"
  plutil -lint "$plist"
  printf 'BUNDLE_VERSION='
  plutil -extract CFBundleShortVersionString raw -o - "$plist"
  echo
  if codesign --verify --deep --strict --verbose=2 "$app"; then echo 'SIGNATURE_INTEGRITY=PASS'; else echo 'SIGNATURE_INTEGRITY=FAIL'; fi
  codesign -dv --verbose=4 "$app" 2>&1 | grep -E '^(Signature|TeamIdentifier|Authority|Identifier)=' || true
  for name in Keyrox keyrox-watchdog; do
    exe="$app/Contents/MacOS/$name"
    if [[ -f "$exe" ]]; then
      printf '%s_ARCHS=' "$name"
      lipo -archs "$exe" || true
      shasum -a 256 "$exe"
    else
      echo "$name=absent"
    fi
  done
  echo 'RESOURCES:'
  (cd "$app/Contents/Resources" && find . -type f | sort)
  font="$app/Contents/Resources/ui/assets/OpenSans.ttf"
  if [[ -f "$font" ]]; then python3 "$root/scripts/font_name_table.py" "$font" || true; fi
  hdiutil detach "$mount" >/dev/null
  attached=0
  rm -f "$dmg"
  inspected=$((inspected+1))
  echo "INSPECTED=$tag"
done < "$root/scripts/historical_dmgs.tsv"
test "$inspected" -eq 5
echo "PASS: $inspected published DMGs inventoried; signature findings reported separately; not a malware scan"
