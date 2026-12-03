#!/usr/bin/env bash
# tests/defogger/test_khd.sh — Offline KHD v1 + PM4 Decoder Test Suite
# 100% offline: never touches /dev/dri, GPU debugfs, or display.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

KYOGRE="${KYOGRE:-./kyogre}"
if [[ ! -x "$KYOGRE" ]]; then
    echo "error: KYOGRE assembler not found or not executable at $KYOGRE" >&2
    exit 1
fi

SCRATCH="$ROOT/.khd_test_scratch_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== [1/6] Contract verification (kyogre advise --contracts) ==="
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --contracts -I "$ROOT" tools/defogger/desc/lookup.asm
nice -n 10 "$KYOGRE" advise --abi sysv_x64 --contracts -I "$ROOT" tools/defogger/decode/pm4.asm
echo "PASS: contracts verified with zero findings"

echo "=== [2/6] gpu-specgen unit tests & KHD table reproducibility ==="
if command -v go >/dev/null 2>&1; then
    nice -n 10 go -C tools/gpu-specgen test ./...
    nice -n 10 go -C tools/gpu-specgen run . -format khd-amd-asm -prefix amd_g_ \
        -in ../../std/gpu/amd/gfx10_regs.asm,../../std/gpu/amd/gfx10_3d_regs.asm \
        -out "$SCRATCH/amd_regs_gen.asm"
    diff -u tools/defogger/descriptions/amd_regs_gen.asm "$SCRATCH/amd_regs_gen.asm"
    nice -n 10 go -C tools/gpu-specgen run . -format khd-adreno-asm -prefix adr_g_ \
        -in ../../std/gpu/adreno/a7xx_cs_regs.asm,../../std/gpu/adreno/a7xx_3d_regs.asm \
        -out "$SCRATCH/adreno_regs_gen.asm"
    diff -u tools/defogger/descriptions/adreno_regs_gen.asm "$SCRATCH/adreno_regs_gen.asm"
    echo "PASS: gpu-specgen tests & byte-identical reproducibility"
else
    echo "SKIP: go not installed (using committed generated .asm tables)"
fi

echo "=== [3/6] Compile KHD v1 binary descriptions ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    tools/defogger/descriptions/amd_pm4.asm -o "$SCRATCH/amd_pm4.khd"
nice -n 10 "$KYOGRE" as --abi sysv_x64 --raw -I "$ROOT" \
    tools/defogger/descriptions/adreno_a7xx.asm -o "$SCRATCH/adreno_a7xx.khd"
echo "PASS: compiled amd_pm4.khd ($(wc -c < "$SCRATCH/amd_pm4.khd") B), adreno_a7xx.khd ($(wc -c < "$SCRATCH/adreno_a7xx.khd") B)"

echo "=== [4/6] Build native x86-64 test driver & run selftest + 512-stream fuzz ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" -I "$SCRATCH" \
    tools/defogger/decode/test_driver.asm -o "$SCRATCH/khd_driver"
chmod +x "$SCRATCH/khd_driver"
nice -n 10 "$SCRATCH/khd_driver" selftest

echo "=== [5/6] Offline AMD golden stream generation (std/gpu/amd/pm4.asm) & decode ==="
nice -n 10 "$KYOGRE" as --abi sysv_x64 -I "$ROOT" \
    tests/defogger/fixtures/packets/gen_amd_stream.asm -o "$SCRATCH/gen_amd"
chmod +x "$SCRATCH/gen_amd"
nice -n 10 "$SCRATCH/gen_amd" > "$SCRATCH/amd_golden.bin"

nice -n 10 "$SCRATCH/khd_driver" amd-all   < "$SCRATCH/amd_golden.bin" > "$SCRATCH/amd.all.txt"
nice -n 10 "$SCRATCH/khd_driver" amd-sym   < "$SCRATCH/amd_golden.bin" > "$SCRATCH/amd.sym.txt"
nice -n 10 "$SCRATCH/khd_driver" amd-raw   < "$SCRATCH/amd_golden.bin" > "$SCRATCH/amd.raw.txt"
nice -n 10 "$SCRATCH/khd_driver" amd-gfx11 < "$SCRATCH/amd_golden.bin" > "$SCRATCH/amd.gfx11.txt"

diff -u tests/defogger/fixtures/packets/amd_golden.all.txt   "$SCRATCH/amd.all.txt"
diff -u tests/defogger/fixtures/packets/amd_golden.sym.txt   "$SCRATCH/amd.sym.txt"
diff -u tests/defogger/fixtures/packets/amd_golden.raw.txt   "$SCRATCH/amd.raw.txt"
diff -u tests/defogger/fixtures/packets/amd_golden.gfx11.txt "$SCRATCH/amd.gfx11.txt"
echo "PASS: AMD golden streams match reviewed fixtures (all, sym, raw, gfx11)"

echo "=== [6/6] Offline Adreno A7xx golden stream generation (std/gpu/adreno/pm4.asm) & decode ==="
nice -n 10 "$KYOGRE" as --abi aapcs64 -I "$ROOT" \
    tests/defogger/fixtures/packets/gen_adreno_stream.asm -o "$SCRATCH/gen_adreno"
chmod +x "$SCRATCH/gen_adreno"
if command -v qemu-aarch64 >/dev/null 2>&1; then
    nice -n 10 qemu-aarch64 "$SCRATCH/gen_adreno" > "$SCRATCH/adreno_golden.bin"
else
    nice -n 10 "$SCRATCH/gen_adreno" > "$SCRATCH/adreno_golden.bin"
fi

nice -n 10 "$SCRATCH/khd_driver" adreno-all < "$SCRATCH/adreno_golden.bin" > "$SCRATCH/adreno.all.txt"
nice -n 10 "$SCRATCH/khd_driver" adreno-sym < "$SCRATCH/adreno_golden.bin" > "$SCRATCH/adreno.sym.txt"

diff -u tests/defogger/fixtures/packets/adreno_golden.all.txt "$SCRATCH/adreno.all.txt"
diff -u tests/defogger/fixtures/packets/adreno_golden.sym.txt "$SCRATCH/adreno.sym.txt"
echo "PASS: Adreno A7xx golden streams match reviewed fixtures (all, sym)"

echo "=== ALL KHD + PM4 TESTS PASSED ==="
