# Shared toolchain and cross-execution helper for Sapphire test scripts.
# Supports running both native AArch64 tests (directly on aarch64 hosts or via
# aarch64-linux-gnu-* + qemu-aarch64 on x86_64 hosts) and native x86-64 tests.

HOST_ARCH="$(uname -m)"

# Some checked-in Hydro outputs predate the callback indentation fix. Check
# their style independently, then compare both sides with today's formatter.
compare_hydro_assembly() {
    local compiler=$1 checked=$2 generated=$3
    local expected="${generated%.asm}.expected.asm"
    cp "$checked" "$expected" || return 1
    "$compiler" fix --fmt-only --write -t sysv_x64 "$expected" >/dev/null || return 1
    "$compiler" fix --fmt-only --write -t sysv_x64 "$generated" >/dev/null || return 1
    cmp "$expected" "$generated"
}

_ky_probe_clang() {
    local tmp_o
    tmp_o="$(mktemp "${TMPDIR:-/tmp}/ky_clang_probe.XXXXXX")"
    if clang -x c -c /dev/null -o "$tmp_o" 2>/dev/null; then
        CLANG="clang"
        CLANG_FLAGS=""
    else
        CLANG="clang --no-default-config"
        CLANG_FLAGS="--no-default-config"
    fi
    rm -f "$tmp_o"
}
_ky_probe_clang

A64_CAN_RUN=0
A64_SYSROOT=""
A64_QEMU=""

if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_CC="gcc"
    A64_CLANG="$CLANG"
    A64_AS="as"
    A64_OBJCOPY="objcopy"
    A64_CAN_RUN=1
else
    A64_CC="$(command -v aarch64-linux-gnu-gcc || true)"
    A64_AS="$(command -v aarch64-linux-gnu-as || true)"
    A64_OBJCOPY="$(command -v aarch64-linux-gnu-objcopy || command -v llvm-objcopy || command -v objcopy || true)"
    A64_QEMU="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"

    if [ -n "$A64_CC" ]; then
        _sr="$("$A64_CC" -print-sysroot 2>/dev/null || true)"
        if [ -n "$_sr" ] && [ -d "$_sr" ]; then
            A64_SYSROOT="$_sr"
        elif [ -d /usr/aarch64-linux-gnu/lib ]; then
            A64_SYSROOT="/usr/aarch64-linux-gnu"
        fi
    fi

    if [ -n "$A64_SYSROOT" ] && command -v clang >/dev/null 2>&1; then
        A64_CLANG="$CLANG --target=aarch64-linux-gnu --sysroot=$A64_SYSROOT"
    elif command -v clang >/dev/null 2>&1; then
        A64_CLANG="$CLANG --target=aarch64-linux-gnu"
    else
        A64_CLANG=""
    fi

    if [ -n "$A64_CC" ] && [ -n "$A64_QEMU" ] && [ -n "$A64_SYSROOT" ]; then
        A64_CAN_RUN=1
    fi
fi

run_a64() {
    if [ "$HOST_ARCH" = "aarch64" ]; then
        "$@"
    elif [ -n "$A64_QEMU" ] && [ -n "$A64_SYSROOT" ]; then
        "$A64_QEMU" -L "$A64_SYSROOT" "$@"
    elif [ -n "$A64_QEMU" ]; then
        "$A64_QEMU" "$@"
    else
        "$@"
    fi
}

X64_CAN_RUN=0
X64_QEMU=""

if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_CAN_RUN=1
else
    X64_QEMU="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || ([ -x /usr/local/bin/qemu-x86_64 ] && echo /usr/local/bin/qemu-x86_64) || true)"
    if [ -n "$X64_QEMU" ]; then
        X64_CAN_RUN=1
    fi
fi

run_x64() {
    if [ "$HOST_ARCH" = "x86_64" ]; then
        "$@"
    elif [ -n "$X64_QEMU" ]; then
        "$X64_QEMU" "$@"
    else
        "$@"
    fi
}

# Lazy WSL2 Windows interop detector (called by Win32/PE suites).
# Sets WIN64_X64_CAN_RUN (1 on x86_64 or Windows 11 ARM64 Prism) and
# WIN64_A64_CAN_RUN (1 on ARM64 Windows WSL2), plus WIN64_TEMP_UNIX.
WIN64_X64_CAN_RUN=0
WIN64_A64_CAN_RUN=0
WIN64_TEMP_UNIX=""

win64_detect() {
    WIN64_X64_CAN_RUN=0
    WIN64_A64_CAN_RUN=0
    WIN64_TEMP_UNIX=""
    if [ -r /proc/version ] && grep -qi microsoft /proc/version 2>/dev/null; then
        if [ -e /proc/sys/fs/binfmt_misc/WSLInterop ] || [ -e /proc/sys/fs/binfmt_misc/WSLInterop-late ]; then
            if command -v wslpath >/dev/null 2>&1 && command -v cmd.exe >/dev/null 2>&1; then
                local wtmp
                wtmp="$(cmd.exe /c 'echo %TEMP%' 2>/dev/null | tr -d '\r\n' || true)"
                if [ -n "$wtmp" ]; then
                    WIN64_TEMP_UNIX="$(wslpath -u "$wtmp" 2>/dev/null || true)"
                fi
                if [ -z "$WIN64_TEMP_UNIX" ] || [ ! -d "$WIN64_TEMP_UNIX" ]; then
                    if [ -d /mnt/c/Users/Public ]; then
                        WIN64_TEMP_UNIX="/mnt/c/Users/Public"
                    fi
                fi
                if [ -n "$WIN64_TEMP_UNIX" ] && [ -d "$WIN64_TEMP_UNIX" ]; then
                    WIN64_X64_CAN_RUN=1
                    if [ "$HOST_ARCH" = "aarch64" ]; then
                        WIN64_A64_CAN_RUN=1
                    fi
                fi
            fi
        fi
    fi
}

win64_mktemp_dir() {
    local pfx="${1:-sapphire_win}"
    local base="${WIN64_TEMP_UNIX:-/tmp/opencode}"
    mktemp -d "${base}/${pfx}.XXXXXX"
}

# ---------------------------------------------------------------------------
# Freestanding Hydro library gates. Run from the repository root.
SIX_ABI_LIST="sysv_x64 aapcs64 darwin_x64 darwin_a64 win64_a64 win64_x64"

sapphire_zero_import() {
    local sapphire=$1 module=$2 work=$3 abi
    printf 'import "%s" as mod\n' "$module" > "$work/import_only.asm"
    for abi in $SIX_ABI_LIST; do
        "$sapphire" build --target "$abi" "$work/import_only.asm" -o "$work/$abi.bin" || return 1
        if [[ ! -f "$work/$abi.bin" || -s "$work/$abi.bin" ]]; then
            echo "FAIL: expected zero-byte import of $module on $abi" >&2
            return 1
        fi
    done
}

sapphire_six_abi_check() {
    local sapphire=$1 module=$2 out
    shift 2
    out=$("$sapphire" check --target "${SIX_ABI_LIST// /,}" --check-unemitted \
        --std-pin --pin-safe --no-simd --fmt --failures-only "$@" "$module" 2>&1) || {
        printf '%s\n' "$out" >&2
        return 1
    }
    if [[ $(grep -c '^# check summary: [0-9]* proven, 0 violated, 0 unproven, 0 findings$' <<< "$out") != 6 ]]; then
        printf 'FAIL: expected six clean summaries for %s\n%s\n' "$module" "$out" >&2
        return 1
    fi
}

sapphire_hydro_parity() {
    local hydro=$1 sapphire=$2 src=$3 asm=$4 work=$5
    "$hydro" compile --reproducible "$src" -o "$work/repro.asm" || return 1
    compare_hydro_assembly "$sapphire" "$asm" "$work/repro.asm"
}
