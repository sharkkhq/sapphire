#!/usr/bin/env bash
# tests/test_milestone6_migration.sh — Milestone 6 acceptance suite:
#   1. Assembly-only boot fixture (raw x86-64 + AArch64 byte-for-byte verification, zero Hydro)
#   2. Abra-style spans, nominal distinct types, contracts & inspect cost (--json)
#   3. Chai/Espresso-style JIT emission via std/jit/{codebuf,x64}.asm
#   4. Regigigas-style shared struct layout across .asm and .hydro with offset parity
#   5. Milotic/Bifrost-style portable GPU shader lowering (SPIR-V + AMD RDNA2)
#   6. Six-target corpus build (.asm + .hydro across all 6 ABIs, header checks + execution)
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"

SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/test_m6_migration.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Helper: read first N bytes as lowercase hex (no spaces)
hex_head() {
	python3 -c 'import sys; d=open(sys.argv[1],"rb").read(int(sys.argv[2])); print(d.hex())' "$1" "$2"
}

echo "=== 1. Assembly-Only Boot Fixture (Raw x86-64 & AArch64, Zero Hydro) ==="
cat > "$TMP/boot_x64.asm" <<'EOF'
xor eax, eax
mov ecx, 0x12345678
add eax, ecx
ret
EOF
"$SAP" build --target x86 --emit bin "$TMP/boot_x64.asm" -o "$TMP/boot_x64.bin"
got_x64="$(hex_head "$TMP/boot_x64.bin" 64)"
exp_x64="31c0b97856341201c8c3"
if [ "$got_x64" != "$exp_x64" ]; then
	echo "FAIL: x86-64 boot stub bytes mismatch: got=$got_x64 expected=$exp_x64"
	exit 1
fi

cat > "$TMP/boot_a64.asm" <<'EOF'
movz x0, 0x1234
add x0, x0, 1
ret
EOF
"$SAP" build --target aarch64 --emit bin "$TMP/boot_a64.asm" -o "$TMP/boot_a64.bin"
got_a64="$(hex_head "$TMP/boot_a64.bin" 64)"
exp_a64="804682d200040091c0035fd6"
if [ "$got_a64" != "$exp_a64" ]; then
	echo "FAIL: AArch64 boot stub bytes mismatch: got=$got_a64 expected=$exp_a64"
	exit 1
fi
echo "  PASS: Raw x86-64 ($exp_x64) and AArch64 ($exp_a64) assembly-only boot stubs match byte-for-byte"

echo "=== 2. Abra-Style Spans, Nominal distinct Types, Contracts & inspect cost ==="
cat > "$TMP/abra_spans.hydro" <<'EOF'
module_version 1, 0, 0

export type TokenId = distinct u32
export type ByteOffset = distinct u64

region text
	export function checksum_span(data: []const u8, seed: TokenId): TokenId
		calls none
		local acc: u32 = seed as u32
		local i: usize = 0
		while i < data.len do
			acc = (acc * 31) + (data[i] as u32)
			i += 1
		end
		return acc as TokenId
	end

	export function advance_offset(off: ByteOffset, delta: usize): ByteOffset
		stack_max 0
		spills 0
		calls none
		return ((off as u64) + (delta as u64)) as ByteOffset
	end

	export function main(): i64
		local buf: [4]u8
		buf[0] = 65
		buf[1] = 66
		buf[2] = 67
		buf[3] = 68
		local sp: []const u8 = span(&buf[0], 4)
		local seed: TokenId = 1 as TokenId
		local sum: TokenId = checksum_span(sp, seed)
		// (((1*31+65)*31+66)*31+67)*31+68 = 2925507
		if (sum as u32) ~= 2925507 then
			return 1
		end
		local o0: ByteOffset = 100 as ByteOffset
		local o1: ByteOffset = advance_offset(o0, sp.len)
		if (o1 as u64) ~= 104 then
			return 2
		end
		return 0
	end
end
EOF

"$SAP" check --contracts --target sysv_x64 "$TMP/abra_spans.hydro" >/dev/null
"$SAP" inspect cost --json --target sysv_x64 "$TMP/abra_spans.hydro" > "$TMP/abra_cost.json"
python3 - "$TMP/abra_cost.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
by_sym = {r["symbol"]: r for r in doc["routines"]}
cs = by_sym["checksum_span"]
assert cs["budget"] == "proven", f"checksum_span budget not proven: {cs}"
assert cs["calls"] == 0, f"checksum_span calls != 0: {cs}"
ao = by_sym["advance_offset"]
assert ao["budget"] == "proven", f"advance_offset budget not proven: {ao}"
assert ao["stack_peak"] == 0, f"advance_offset stack_peak != 0: {ao}"
assert ao["spills"] == 0, f"advance_offset spills != 0: {ao}"
assert ao["calls"] == 0, f"advance_offset calls != 0: {ao}"
PY

"$SAP" build --target sysv_x64 "$TMP/abra_spans.hydro" -o "$TMP/abra_x64"
chmod +x "$TMP/abra_x64"
run_x64 "$TMP/abra_x64"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 "$TMP/abra_spans.hydro" -o "$TMP/abra_a64"
	chmod +x "$TMP/abra_a64"
	run_a64 "$TMP/abra_a64"
	echo "  PASS: Abra-style spans + distinct types + contracts + inspect cost verified (sysv_x64 + aapcs64)"
else
	echo "  PASS: Abra-style spans + distinct types + contracts + inspect cost verified (sysv_x64)"
fi

echo "=== 3. Chai/Espresso-Style JIT Emission (std/jit/codebuf + std/jit/x64) ==="
cat > "$TMP/jit_emit.hydro" <<'EOF'
module_version 1, 0, 0

import "std/jit/codebuf.hydro" as cb
import "std/jit/x64.hydro" as x64

region text
	export function main(): i64
		local mem: [64]u8
		local buf: cb.CodeBuf
		cb.init(&buf, &mem[0], 64)

		// Emit: mov rax, rdi (48 89 f8); add rax, 7 (48 83 c0 07); ret (c3)
		x64.mov_rr64(&buf, 0, 7)
		x64.add_ri64(&buf, 0, 7)
		cb.write_u8(&buf, 0xc3)

		local total, ok = cb.finalize(&buf)
		if not ok then
			return 1
		end
		if total ~= 8 then
			return 2
		end
		if mem[0] ~= 0x48 or mem[1] ~= 0x89 or mem[2] ~= 0xf8 then
			return 3
		end
		if mem[3] ~= 0x48 or mem[4] ~= 0x83 or mem[5] ~= 0xc0 or mem[6] ~= 0x07 then
			return 4
		end
		if mem[7] ~= 0xc3 then
			return 5
		end
		return 0
	end
end
EOF

"$SAP" build --target sysv_x64 "$TMP/jit_emit.hydro" -o "$TMP/jit_x64"
chmod +x "$TMP/jit_x64"
run_x64 "$TMP/jit_x64"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 "$TMP/jit_emit.hydro" -o "$TMP/jit_a64"
	chmod +x "$TMP/jit_a64"
	run_a64 "$TMP/jit_a64"
	echo "  PASS: Chai/Espresso-style JIT emission verified exact x86-64 bytes (sysv_x64 + aapcs64)"
else
	echo "  PASS: Chai/Espresso-style JIT emission verified exact x86-64 bytes (sysv_x64)"
fi

echo "=== 4. Regigigas-Style Shared Struct Layout (.asm <-> .hydro Offset Parity) ==="
cat > "$TMP/shared_layout.asm" <<'EOF'
module_version 1, 0, 0

struct PacketHdr, layout=c
	magic: u32
	flags: u16
	version: u16
	payload_len: u64
	checksum: u64
end
assert PacketHdr.SIZE == 24
assert PacketHdr.magic == 0
assert PacketHdr.flags == 4
assert PacketHdr.version == 6
assert PacketHdr.payload_len == 8
assert PacketHdr.checksum == 16
EOF

cat > "$TMP/regi_hydro.hydro" <<EOF
module_version 1, 0, 0
import "$TMP/shared_layout.asm" as hdr

const assert(sizeof(hdr.PacketHdr) == 24)

region text
	export function fill_header(p: *hdr.PacketHdr, payload_len: u64)
		stack_max 0
		spills 0
		calls none
		p.magic = 0x52454749
		p.flags = 0x0005
		p.version = 0x0002
		p.payload_len = payload_len
		p.checksum = (payload_len ^ 0xA5A5A5A5) + 7
	end
end
EOF

cat > "$TMP/regi_main.asm" <<EOF
import "std/host_exe.asm" as host
import "$TMP/shared_layout.asm" as hdr
import "$TMP/regi_hydro.hydro" as rh

assert hdr.PacketHdr.SIZE == 24
assert hdr.PacketHdr.magic == 0
assert hdr.PacketHdr.flags == 4
assert hdr.PacketHdr.version == 6
assert hdr.PacketHdr.payload_len == 8
assert hdr.PacketHdr.checksum == 16

org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=data_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let hp @ abi.s0
		frame save abi.lr, abi.s0, locals(pkt: u8[24]), align 16
			addr_stack @hp, frame.pkt
			a0 = hp
			a1 = 4096
			invoke rh.fill_header

			t0:32 = mem32[hp + hdr.PacketHdr.magic]
			movi @t1, 0x52454749
			if t0 ~= t1 then
				r0 = 1
				goto .done
			end
			t0:32 = mem16[hp + hdr.PacketHdr.flags]
			if t0 ~= 5 then
				r0 = 2
				goto .done
			end
			t0:32 = mem16[hp + hdr.PacketHdr.version]
			if t0 ~= 2 then
				r0 = 3
				goto .done
			end
			t0 = mem64[hp + hdr.PacketHdr.payload_len]
			movi @t1, 4096
			if t0 ~= t1 then
				r0 = 4
				goto .done
			end
			t0 = mem64[hp + hdr.PacketHdr.checksum]
			movi @t1, 0xA5A5B5AC
			if t0 ~= t1 then
				r0 = 5
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

emit rh.text
text_end:
align host.PAGE_SIZE
data_start:
data_end:
EOF

"$SAP" build --target sysv_x64 "$TMP/regi_main.asm" -o "$TMP/regi_x64"
chmod +x "$TMP/regi_x64"
run_x64 "$TMP/regi_x64"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	"$SAP" build --target aapcs64 "$TMP/regi_main.asm" -o "$TMP/regi_a64"
	chmod +x "$TMP/regi_a64"
	run_a64 "$TMP/regi_a64"
	echo "  PASS: Regigigas-style shared struct layout parity verified across .asm <-> .hydro (sysv_x64 + aapcs64)"
else
	echo "  PASS: Regigigas-style shared struct layout parity verified across .asm <-> .hydro (sysv_x64)"
fi

echo "=== 5. Milotic/Bifrost-Style Portable GPU Shader Lowering (SPIR-V + AMD RDNA2) ==="
cat > "$TMP/shader_spirv.asm" <<'EOF'
shader compute vec_scale, local=(64, 1, 1)
	buffer out_buf @ 0
	v0 = global_id.x
	v1 = v0 + v0
	v2 = v0 << 2
	store32 out_buf[v2], v1
	end_shader
end

emit vec_scale as spirv10
EOF

cat > "$TMP/shader_rdna2.asm" <<'EOF'
shader compute vec_scale, local=(64, 1, 1)
	buffer out_buf @ 0
	v0 = global_id.x
	v1 = v0 + v0
	v2 = v0 << 2
	store32 out_buf[v2], v1
	end_shader
end

emit vec_scale as amd_rdna2
EOF

"$SAP" build --target sysv_x64 --emit bin "$TMP/shader_spirv.asm" -o "$TMP/vec_scale.spv"
"$SAP" build --target sysv_x64 --emit bin "$TMP/shader_rdna2.asm" -o "$TMP/vec_scale.rdna2"

python3 - "$TMP/vec_scale.spv" "$TMP/vec_scale.rdna2" <<'PY'
import struct, sys
spv = open(sys.argv[1], "rb").read()
assert len(spv) >= 20 and len(spv) % 4 == 0, f"invalid SPIR-V size: {len(spv)}"
magic = struct.unpack_from("<I", spv, 0)[0]
assert magic == 0x07230203, f"bad SPIR-V magic: 0x{magic:08x}"

rdna = open(sys.argv[2], "rb").read()
assert len(rdna) >= 8 and len(rdna) % 4 == 0, f"invalid RDNA2 size: {len(rdna)}"
print(f"  PASS: Portable compute shader lowered to SPIR-V ({len(spv)} B, magic=0x{magic:08x}) & AMD RDNA2 ({len(rdna)} B)")
PY

echo "=== 6. Six-Target Corpus Build (.asm + .hydro Across All 6 ABI Profiles) ==="
cat > "$TMP/corpus_asm.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/types.asm" as types
import "std/alloc/arena.hydro" as arena

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0, r1 @ abi.ret1
		let pa @ abi.s0, pb @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(ar: u8[24], backing: u8[256]), align 16
			addr_stack @pa, frame.ar
			addr_stack @pb, frame.backing
			a0 = pa
			a1 = pb
			a2 = 256
			invoke arena.init
			a0 = pa
			a1 = 32
			a2 = 16
			invoke arena.alloc
			if r1 ~= 1 then
				r0 = 1
				goto .done
			end
			if r0 == 0 then
				r0 = 11
				goto .done
			end
			a0 = pa
			invoke arena.remaining
			if r0 >u 224 then
				r0 = 2
				goto .done
			end
			if r0 <u 208 then
				r0 = 12
				goto .done
			end
			r0 = 0
			.done:
		end
		ret
	end

emit arena.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF

cat > "$TMP/corpus_hydro.hydro" <<'EOF'
module_version 1, 0, 0

import "std/types.asm" as types
import "std/alloc/arena.hydro" as arena

region text
	export function main(): i64
		local ar: types.Arena
		local backing: [128]u8
		arena.init(&ar, &backing[0], 128)
		local p, ok = arena.alloc(&ar, 24, 8)
		if not ok or p == nil then
			return 1
		end
		local rem: usize = arena.remaining(&ar)
		if rem > 104 or rem < 96 then
			return 2
		end
		return 0
	end
end
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAP" build --target "$abi" "$TMP/corpus_asm.asm" -o "$TMP/corpus_asm_${abi}"
	"$SAP" build --target "$abi" "$TMP/corpus_hydro.hydro" -o "$TMP/corpus_hydro_${abi}"
done

python3 - "$TMP" <<'PY'
import os, struct, sys

tmp = sys.argv[1]
checks = {
    "sysv_x64":   ("elf64", 0x3E),
    "aapcs64":    ("elf64", 0xB7),
    "win64_x64":  ("pe64",  0x8664),
    "win64_a64":  ("pe64",  0xAA64),
    "darwin_x64": ("macho", 0x01000007),
    "darwin_a64": ("macho", 0x0100000C),
}
for kind in ("corpus_asm", "corpus_hydro"):
    for abi, (fmt, exp_mach) in checks.items():
        path = os.path.join(tmp, f"{kind}_{abi}")
        data = open(path, "rb").read()
        assert len(data) >= 64, f"{kind}_{abi}: too small ({len(data)} B)"
        if fmt == "elf64":
            assert data[:4] == b"\x7fELF", f"{kind}_{abi}: bad ELF magic"
            assert data[4] == 2, f"{kind}_{abi}: not ELF64"
            mach = struct.unpack_from("<H", data, 18)[0]
            assert mach == exp_mach, f"{kind}_{abi}: e_machine=0x{mach:x} != 0x{exp_mach:x}"
        elif fmt == "pe64":
            assert data[:2] == b"MZ", f"{kind}_{abi}: bad MZ magic"
            pe_off = struct.unpack_from("<I", data, 0x3C)[0]
            assert data[pe_off:pe_off+4] == b"PE\x00\x00", f"{kind}_{abi}: bad PE sig"
            mach = struct.unpack_from("<H", data, pe_off + 4)[0]
            assert mach == exp_mach, f"{kind}_{abi}: PE machine=0x{mach:x} != 0x{exp_mach:x}"
        elif fmt == "macho":
            magic, cputype = struct.unpack_from("<II", data, 0)
            assert magic == 0xFEEDFACF, f"{kind}_{abi}: bad Mach-O64 magic 0x{magic:08x}"
            assert cputype == exp_mach, f"{kind}_{abi}: cputype=0x{cputype:x} != 0x{exp_mach:x}"
print("  PASS: All 12 corpus binaries (.asm + .hydro x 6 ABIs) have valid ELF64/PE64/Mach-O64 headers")
PY

chmod +x "$TMP/corpus_asm_sysv_x64" "$TMP/corpus_hydro_sysv_x64"
run_x64 "$TMP/corpus_asm_sysv_x64"
run_x64 "$TMP/corpus_hydro_sysv_x64"

if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "${A64_QEMU:-}" ]; then
	chmod +x "$TMP/corpus_asm_aapcs64" "$TMP/corpus_hydro_aapcs64"
	run_a64 "$TMP/corpus_asm_aapcs64"
	run_a64 "$TMP/corpus_hydro_aapcs64"
	echo "  PASS: Six-target corpus executed cleanly on sysv_x64 (native) + aapcs64 (QEMU)"
else
	echo "  PASS: Six-target corpus executed cleanly on sysv_x64 (native)"
fi

echo "ALL MILESTONE 6 MIGRATION ACCEPTANCE TESTS PASSED!"
