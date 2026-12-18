#!/usr/bin/env bash
set -euo pipefail

SAPPHIRE="${SAPPHIRE:-./sapphire}"
TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_sym_grow_reloc.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
HOST_ARCH="$(uname -m)"

echo "=== Test #238 (dynamic ST_SYMS growth >131072) + #239 (u64 XC_RL_S reloc sym_idx >= 65536) ==="

# 1. Generate a module with 140,000 constant symbols (> SYM_MAX=131072, > u16 max 65535)
python3 - "$TMP/big_syms.asm" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    for i in range(140000):
        f.write(f"C_{i} = {i & 0xFF}\n")
PY

# 2. Separate module declaring extern function & data (will receive sym_idx > 140000)
cat > "$TMP/ext_mod.asm" <<'EOF'
extern ext_add_magic, function
extern ext_secret_val, object
EOF

# 3. Caller module importing big_syms FIRST, then ext_mod (forcing ext_* sym_idx > 140000)
cat > "$TMP/main.asm" <<'EOF'
import "./big_syms.asm" as big
import "./ext_mod.asm" as ext

export call_ext_fn, function

region text, alloc, exec, align=16
call_ext_fn:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			addr @t0, ext.ext_secret_val
			a0 = mem64[t0]
			a0 += big.C_139999
			invoke ext.ext_add_magic
		end
		ret
	end
end
EOF

# 4. C harness defining ext_add_magic and ext_secret_val
cat > "$TMP/harness.c" <<'EOF'
#include <stdint.h>
#include <stdio.h>

uint64_t ext_secret_val = 1000;

uint64_t ext_add_magic(uint64_t x) {
    return x + 42;
}

extern uint64_t call_ext_fn(void);

int main(void) {
    uint64_t got = call_ext_fn();
    uint64_t want = 1000 + (139999 & 0xFF) + 42;
    if (got != want) {
        fprintf(stderr, "FAIL: got %llu, want %llu\n",
                (unsigned long long)got, (unsigned long long)want);
        return 1;
    }
    return 0;
}
EOF

# 5. Build & verify sysv_x64 ELF64 object (with and without --prune)
for flags in "" "--prune --opt safe"; do
    "$SAPPHIRE" build --emit obj --target sysv_x64 $flags "$TMP/main.asm" -o "$TMP/main_x64.o"
    readelf -r "$TMP/main_x64.o" | grep -q "R_X86_64_PLT32.*ext_add_magic" || {
        echo "FAIL (sysv_x64 $flags): missing R_X86_64_PLT32 for ext_add_magic"
        readelf -r "$TMP/main_x64.o"
        exit 1
    }
    readelf -r "$TMP/main_x64.o" | grep -q "R_X86_64_PC32.*ext_secret_val" || {
        echo "FAIL (sysv_x64 $flags): missing R_X86_64_PC32 for ext_secret_val"
        readelf -r "$TMP/main_x64.o"
        exit 1
    }
    if [ "$HOST_ARCH" = "x86_64" ] && command -v cc >/dev/null 2>&1; then
        cc -O2 -no-pie "$TMP/harness.c" "$TMP/main_x64.o" -o "$TMP/run_x64"
        "$TMP/run_x64"
    fi
done
echo "  sysv_x64 PASS (relocs + link + run with >140,000 symbols)"

# 6. Build & verify aapcs64 ELF64 object
for flags in "" "--prune --opt safe"; do
    "$SAPPHIRE" build --emit obj --target aapcs64 $flags "$TMP/main.asm" -o "$TMP/main_a64.o"
    readelf -Wr "$TMP/main_a64.o" | grep -q "R_AARCH64_CALL26.*ext_add_magic" || {
        echo "FAIL (aapcs64 $flags): missing R_AARCH64_CALL26 for ext_add_magic"
        readelf -Wr "$TMP/main_a64.o"
        exit 1
    }
    readelf -Wr "$TMP/main_a64.o" | grep -q "R_AARCH64_ADR_PREL_PG_HI21.*ext_secret_val" || {
        echo "FAIL (aapcs64 $flags): missing R_AARCH64_ADR_PREL_PG_HI21 for ext_secret_val"
        readelf -Wr "$TMP/main_a64.o"
        exit 1
    }
done
echo "  aapcs64 PASS (relocs with >140,000 symbols)"

echo "PASS: test_sym_grow_and_obj_reloc"
