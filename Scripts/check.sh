#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/clang-cache}"
swift build "$@"
bin="$(swift build "$@" --show-bin-path)/wsb"
asm="${WSB_VASM:-.tools/vasm-2.0f/vasmm68k_mot}"
whd="${WSB_WHDLOAD_INCLUDE:-.tools/WHDLoad/Include}"
: "${WSB_NDK_INCLUDE:?Set WSB_NDK_INCLUDE to the Amiga NDK assembly include directory}"
WSB_VASM="$asm" WSB_WHDLOAD_INCLUDE="$whd" swift test "$@"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

"$bin" generate Examples/Blank.json "$tmp/Blank.s"
"$bin" generate Examples/Blank.json "$tmp/Repeat.s"
cmp "$tmp/Blank.s" "$tmp/Repeat.s"
if "$bin" generate Examples/Blank.json "$tmp/Blank.s"; then
    echo "Generation unexpectedly overwrote existing source" >&2
    exit 1
fi
cmp "$tmp/Blank.s" "$tmp/Repeat.s"

"$bin" build "$tmp/Blank.s" "$tmp/Blank.slave" "$asm" "$whd" "$WSB_NDK_INCLUDE"
"$bin" build "$tmp/Repeat.s" "$tmp/Repeat.slave" "$asm" "$whd" "$WSB_NDK_INCLUDE"
cmp "$tmp/Blank.slave" "$tmp/Repeat.slave"
LC_ALL=C grep -aq WHDLOADS "$tmp/Blank.slave"

printf '        invalid_opcode\n' > "$tmp/Broken.s"
if "$bin" build "$tmp/Broken.s" "$tmp/Blank.slave" "$asm" "$whd" "$WSB_NDK_INCLUDE"; then
    echo "Invalid assembly unexpectedly built" >&2
    exit 1
fi
cmp "$tmp/Blank.slave" "$tmp/Repeat.slave"
"$bin" generate Examples/AmigaDOS.json "$tmp/AmigaDOS.s"
"$bin" build "$tmp/AmigaDOS.s" "$tmp/AmigaDOS.slave" "$asm" "$whd" "$WSB_NDK_INCLUDE"
LC_ALL=C grep -aq WHDLOADS "$tmp/AmigaDOS.slave"
LC_ALL=C grep -aq 'SYS:Game' "$tmp/AmigaDOS.slave"
echo "Blank and AmigaDOS assembly smoke tests passed"
