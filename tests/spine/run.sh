#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="${SAPPHIRE:-./sapphire}"
SEED="${SAPPHIRE_SEED:-./bootstrap/sapphire}"
if [ ! -x "$SEED" ]; then
    MAIN_REPO="$(cd "$(git rev-parse --git-common-dir 2>/dev/null)/.." 2>/dev/null && pwd || true)"
    if [ -n "$MAIN_REPO" ] && [ -x "$MAIN_REPO/bootstrap/sapphire" ]; then
        SEED="$MAIN_REPO/bootstrap/sapphire"
    fi
fi

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/ky_spine.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
EXPECTED_OUT="spine-ok argc=2 hex=0x1a2b"

run_target() {
    local abi="$1"
    local expect_machine="$2"
    local bin="$TMP/spine_${abi}"
    local bin_seed="$TMP/spine_${abi}_seed"
    local outfile="$TMP/out_${abi}.txt"

    "$KY"   build --target "$abi" tests/spine/sapphire.asm -o "$bin"
    "$SEED" build --target "$abi" tests/spine/sapphire.asm -o "$bin_seed"
    cmp -s "$bin" "$bin_seed" || {
        echo "FAIL [$abi]: ./sapphire and ./bootstrap/sapphire produced different spine binaries"
        exit 1
    }
    chmod +x "$bin"

    if command -v readelf >/dev/null 2>&1; then
        local mach
        mach="$(readelf -h "$bin" | grep -E 'Machine:' || true)"
        if ! printf '%s\n' "$mach" | grep -qi "$expect_machine"; then
            echo "FAIL [$abi]: unexpected ELF machine: $mach (expected $expect_machine)"
            exit 1
        fi
    fi

    local runner=()
    local mode="NATIVE"
    if [ "$abi" = "sysv_x64" ]; then
        if [ "$HOST_ARCH" != "x86_64" ]; then
            runner=(qemu-x86_64)
            mode="EMULATED"
        fi
    else
        if [ "$HOST_ARCH" != "aarch64" ]; then
            runner=(qemu-aarch64)
            mode="EMULATED"
        fi
    fi

    local got
    got="$("${runner[@]}" "$bin" "$outfile")"
    if [ "$got" != "$EXPECTED_OUT" ]; then
        echo "FAIL [$abi $mode]: stdout mismatch: got '$got', expected '$EXPECTED_OUT'"
        exit 1
    fi
    local file_got
    file_got="$(cat "$outfile")"
    if [ "$file_got" != "$EXPECTED_OUT" ]; then
        echo "FAIL [$abi $mode]: file mismatch: got '$file_got', expected '$EXPECTED_OUT'"
        exit 1
    fi

    set +e
    "${runner[@]}" "$bin" --exit-code
    local rc=$?
    set -e
    if [ "$rc" -ne 42 ]; then
        echo "FAIL [$abi $mode]: --exit-code returned $rc, expected 42"
        exit 1
    fi

    local ovf_err
    set +e
    ovf_err="$("${runner[@]}" "$bin" --out-overflow 2>&1 >/dev/null)"
    rc=$?
    set -e
    if [ "$rc" -ne 2 ] || [ "$ovf_err" != "fatal: output buffer capacity exceeded" ]; then
        echo "FAIL [$abi $mode]: --out-overflow returned rc=$rc err='$ovf_err'"
        exit 1
    fi

    local sz
    sz="$(wc -c < "$bin")"
    echo "  PASS [$abi $mode]: size=${sz}B (seed==selfhost), stdout='$got', file verified, exit-code=42, out-overflow=2"
}

echo "=== 1. Host spine end-to-end (x86-64 native + AArch64) ==="
run_target sysv_x64 "X86-64"
run_target aapcs64  "AArch64"

echo "=== 2. Strict contracts on src/sys.asm (both ABIs) ==="
cat > "$TMP/sys_env.asm" << 'EOF'
import "std/abi/linux.asm" as lsys
SYS_OPENAT     = lsys.SYS_OPENAT
SYS_CLOSE      = lsys.SYS_CLOSE
SYS_READ       = lsys.SYS_READ
SYS_WRITE      = lsys.SYS_WRITE
SYS_EXIT       = lsys.SYS_EXIT
SYS_MMAP       = lsys.SYS_MMAP
SYS_MUNMAP     = lsys.SYS_MUNMAP
SYS_GETCWD     = lsys.SYS_GETCWD
SYS_READLINKAT = lsys.SYS_READLINKAT
SYS_FACCESSAT  = lsys.SYS_FACCESSAT
SYS_GETDENTS64 = lsys.SYS_GETDENTS64
AT_FDCWD         = lsys.AT_FDCWD
O_RDONLY         = lsys.O_RDONLY
O_DIRECTORY      = lsys.O_DIRECTORY
DIRENT_DTYPE_OFF = 18
DIRENT_NAME_OFF  = 19
O_WRCREAT        = lsys.O_WRCREAT
PROT_RW        = 3
MAP_PRIV_ANON  = 0x22
ARENA_SLAB_MIN = 8 * 1024 * 1024
SLAB_HDR_SIZE  = 24
OUT_INIT_CAP   = 512 * 1024
ST_ARENA_CUR       = 0
ST_ARENA_END       = 8
ST_ERR_COUNT       = 48
ST_OUT_BUF         = 56
ST_OUT_LEN         = 64
ST_OUT_CAP         = 72
ST_DEP_PATH        = 80
ST_DEP_LIST        = 88
ST_DEP_LEN         = 96
ST_DEP_CAP         = 104
ST_DIAG_QUIET      = 112
ST_SLAB_HEAD       = 120
ST_TOOLS_UNOWN     = 128
ST_OUT_MMAP        = 128
ST_CWD_CACHE       = 136
ST_LEX_SCRATCH     = 144
ST_LEX_SCRATCH_CAP = 152
ST_STDIN_BUF       = 160
ST_STDIN_LEN       = 168
ST_LAST_ERR_FILE   = 176
ST_LAST_ERR_LINE   = 184
ST_LAST_ERR_MSG    = 192
MOD_FLAGS          = 48
MODF_HAS_VER       = 2
EOF
cat > "$TMP/check_sys.asm" << EOF
pin state @ sysv_x64:r15, aapcs64:x28
import "$TMP/sys_env.asm" as sapphire
include "src/sys.asm"
EOF

for abi in aapcs64 sysv_x64; do
    out="$("$KY" check --target "$abi" --contracts "$TMP/check_sys.asm")"
    summary="$(printf '%s\n' "$out" | grep '^# check summary:' || true)"
    if ! printf '%s\n' "$summary" | grep -q '112 proven, 0 violated, 0 unproven, 0 findings'; then
        echo "FAIL [check $abi src/sys.asm]: unexpected summary: $summary"
        printf '%s\n' "$out" | tail -n 30
        exit 1
    fi
    echo "  PASS [check $abi src/sys.asm]: $summary"

    out_tags="$("$KY" check --target "$abi" --contracts tests/difftest/fixtures/sapphire_tags.asm)"
    sum_tags="$(printf '%s\n' "$out_tags" | grep '^# check summary:' || true)"
    if ! printf '%s\n' "$sum_tags" | grep -q '3 proven, 0 violated, 0 unproven, 0 findings'; then
        echo "FAIL [check $abi sapphire_tags.asm]: unexpected summary: $sum_tags"
        printf '%s\n' "$out_tags" | tail -n 30
        exit 1
    fi
    echo "  PASS [check $abi sapphire_tags.asm]: $sum_tags"
done

echo "PASS: spine test passed on both targets!"
