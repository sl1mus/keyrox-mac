#!/usr/bin/env bash
# Portable production code only. No HID, launchctl, install or release access.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
cleanup() { rc=$?; trap - EXIT; rm -rf "$work"; echo "IVV_RC=$rc"; exit "$rc"; }
trap cleanup EXIT
cc="$CC"
profdata="$LLVM_PROFDATA"
cov="$LLVM_COV"
"$cc" --version | head -n 1
"$profdata" --version
"$cov" --version
flags=(-std=c11 -g -O1 -Wall -Wextra -Werror -fno-omit-frame-pointer -fno-sanitize-recover=all)
export ASAN_OPTIONS=detect_leaks=1:halt_on_error=1
export UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1
for t in test_proto test_parse test_recovery; do
  src=("tests/$t.c")
  if [[ "$t" == test_proto ]]; then src+=(keyrox_proto.c); fi
  "$cc" "${flags[@]}" -fsanitize=address,undefined "${src[@]}" -o "$work/$t"
  "$work/$t"
done
"$cc" --analyze -Xanalyzer -analyzer-output=text -Werror keyrox_proto.c -o "$work/proto.plist"
echo 'PASS: scoped Clang static analyzer'
mkdir "$work/corpus"
python3 - "$work/corpus" <<'PY'
import pathlib,sys
p=pathlib.Path(sys.argv[1])
seeds=[b"",b"0",b"4",b"19",b"20",b"+1",b"-0",b" 1",b"2147483647",b"2147483648",b"999999999999999999999",b"#00ff88",b"abcDEF",b"255,0,17",b"1,2,",b"1,2,3,4",b"wave",b"STATIC",b"rainbow",b"multizone",b"ripple"]
for i,s in enumerate(seeds): (p/str(i)).write_bytes(b"\x00"+s)
for i,s in enumerate([bytes([1]),b"\x01"+bytes(range(256))*2,b"\x01"+b"\xff"*512,b"\x01"+b"\x00"*512]): (p/("packet"+str(i))).write_bytes(s)
for n in (0,1,511,512,513,65535):
    for use in (0,1):
        for count in (0,1,87,88,255):
            payload=bytes([n>>8,n&255,0,0,0,0,use,4,0,count,use,128])
            (p/("boundary-%d-%d-%d"%(n,use,count))).write_bytes(b"\x01"+payload)
PY
"$cc" "${flags[@]}" -fsanitize=fuzzer,address,undefined -fprofile-instr-generate -fcoverage-mapping \
  tests/fuzz_portable.c keyrox_proto.c -o "$work/fuzz"
export LLVM_PROFILE_FILE="$work/fuzz.profraw"
"$work/fuzz" "$work/corpus" -runs=100000 -seed=12345 -max_len=1024 -timeout=5 -print_final_stats=1 -artifact_prefix="$work/"
"$profdata" merge -sparse "$work/fuzz.profraw" -o "$work/fuzz.profdata"
"$cov" report "$work/fuzz" -instr-profile="$work/fuzz.profdata" keyrox_proto.c keyrox_parse.h
echo 'PASS: portable fuzzing and scoped coverage report'
node tests/test_profile_mutations.js
