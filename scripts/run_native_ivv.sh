#!/bin/bash
# Native macOS unit tests: mocked HID and LaunchAgent, real child processes.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
cleanup() { rc=$?; trap - EXIT; rm -rf "$work"; echo "NATIVE_IVV_RC=$rc"; exit "$rc"; }
trap cleanup EXIT
export ASAN_OPTIONS=detect_leaks=0:halt_on_error=1
export UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1
xcrun clang --version
flags=(-O1 -g -Wall -Wextra -Werror -fno-omit-frame-pointer -fno-sanitize-recover=all -fsanitize=address,undefined)
xcrun clang "${flags[@]}" -I. tests/test_hid_transactions.c keyrox_proto.c -framework IOKit -framework CoreFoundation -o "$work/hid"
"$work/hid"
xcrun clang "${flags[@]}" -fobjc-arc -I. tests/test_service.m -framework Foundation -o "$work/service"
"$work/service"
xcrun clang "${flags[@]}" -fobjc-arc -I. tests/test_lifecycle.m -framework Foundation -o "$work/lifecycle"
"$work/lifecycle"
# Clang analyzer covers production source, not a copied implementation.
xcrun clang --analyze -Xanalyzer -analyzer-output=text -Wall -Wextra -I. keyrox_hid.c -o "$work/hid.plist" 2>&1 | tee "$work/hid-analysis.log"
xcrun clang --analyze -Xanalyzer -analyzer-output=text -Wall -Wextra -fobjc-arc -I. keyrox_service.m -o "$work/service.plist" 2>&1 | tee "$work/service-analysis.log"
if grep -E 'warning:|error:' "$work/"*-analysis.log; then
  echo 'FAIL: native analyzer diagnostics require review'
  exit 1
fi
echo 'PASS: scoped native Clang analyzer (HID and service)'
