#!/usr/bin/env bash
# tests/test_std_corphish.sh — Dual-Arch E2E Verification Suite for Corphish Umbrella & Endeavor
# Modules:
#   std/compress/corphish/endeavor.hydro
#   std/compress/corphish.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_corphish.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_corphish.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULES=(
	std/compress/corphish/endeavor.hydro
	std/compress/corphish.hydro
)

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/corphish/endeavor.hydro" as endv
import "std/compress/corphish.hydro" as crph
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in "${MODULES[@]}"; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64/win64_x64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for m in "${MODULES[@]}"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$m" 2>&1)
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct check failed on $m"
		exit 1
	fi
	echo "  PASS $m"
done
echo "PASS: both modules passed direct 4-ABI proof + lint + fmt with 0 findings."

echo "=== 3. Combined Pin-Safe Contract Proofs Across Full Corphish Stack ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/compress/corphish.hydro" as crph

org 0x400000

emit crph.rodata
emit crph.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing Corphish & Endeavor ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/corphish.hydro" as crph
import "std/compress/corphish/endeavor.hydro" as endv

region text
export function check_ffi(
	src: *const u8,
	ep: *const crph.CorphishEncParams,
	dp: *const crph.CorphishDecParams,
	fh: *crph.FrameHeader,
	si: *crph.SeekInfo,
	enp: *const endv.EndeavorParams
): usize
	local b: usize = crph.compress_bound(65536, 17)
	local ds: usize = crph.decompress_scratch_size(17)
	local es: usize = crph.enc_scratch_size(6, 17)
	local ees: usize = endv.enc_scratch_size(131072)
	local clen, cok = crph.compress(ep)
	local dlen, dok = crph.decompress(dp)
	local qlen, qok = crph.decompress_quantum(dp, 0)
	local fi: bool = crph.frame_info(src, 0, fh)
	local sq: bool = crph.seek_quantum(src, 0, 0, si)
	local elen, eok = endv.encode_quantum(enp)
	if cok and dok and qok and fi and sq and eok then
		return b + ds + es + ees + clen + dlen + qlen + elen
	end
	return 0
end
end
EOF
	if ! "$HYDRO" check "$TMP/check_hydro.hydro"; then
		echo "FAIL: Hydro FFI check failed"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed."
fi

echo "=== 5. Build Dual-Arch Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/corphish.hydro" as crph

BASE = 0x400000
org BASE

IN_CAP      = 524288
COMP_CAP    = 655360
OUT_CAP     = 524288
SCRATCH_CAP = 4194304
BSS_TOTAL   = IN_CAP + COMP_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit crph.rodata
emit crph.text

_parse_dec:
	do
		let s_in @ abi.arg0, s @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		s := s_in
		r0 = 0
		if s == 0 then
			ret
		end
		while s ~= 0 do
			t0 = mem8[s]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			t0 -= 48
			r0 += t0
			s += 1
		end
		ret
	end

_read_all:
	do
		let buf_in @ abi.arg0, cap_in @ abi.arg1
		let buf @ abi.s0, cap @ abi.s1, total @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			cap := cap_in
			total = 0
			while total <u cap do
				a0 = 0
				a1 := buf
				a1 += total
				a2 := cap
				a2 -= total
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				total += r0
			end
			r0 := total
		end
		ret
	end

_write_all:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1
		let buf @ abi.s0, len @ abi.s1, off @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			len := len_in
			off = 0
			while off <u len do
				a0 = 1
				a1 := buf
				a1 += off
				a2 := len
				a2 -= off
				sys_trap sys.SYS_WRITE
				if r0 <=s 0 then
					break
				end
				off += r0
			end
		end
		ret
	end

_exit:
	do
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let argc @ abi.s0, argv @ abi.s1, mode @ abi.s2, in_len @ abi.s3, base @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if_abi sysv_x64
			mov rbx, qword [rsp]
			lea rbp, [rsp + 8]
		elseif_abi aapcs64
			ldr x19, [sp]
			add x20, sp, 8
		end

		if argc <u 2 then
			a0 = 1
			invoke _exit
		end

		frame save abi.lr, locals(ep: u8[72], dp: u8[48], tier: u64, effort: u64, flg: u64, qlog: u64, fmode: u64, lam: u64), align 16
			addr.near @base, bss_base
			t0 = mem64[argv + 8]
			mode = mem8[t0]

			if mode == 83 then
				// 'S': scratch & bound sanity check
				movi @a0, 65536
				a1 = 17
				invoke crph.compress_bound
				movi @t0, 65536
				if r0 <u t0 then
					a0 = 2
					invoke _exit
				end
				a0 = 17
				invoke crph.decompress_scratch_size
				movi @t0, 294912
				if r0 ~= t0 then
					a0 = 3
					invoke _exit
				end
				a0 = 6
				a1 = 17
				invoke crph.enc_scratch_size
				if r0 == 0 then
					a0 = 4
					invoke _exit
				end
				a0 = 0
				invoke _exit
			end

			// Read stdin into bss_base (IN_CAP)
			a0 := base
			movi @a1, IN_CAP
			invoke _read_all
			in_len := r0

			if mode == 67 then
				// 'C' <tier> <effort> <flags> <qlog> <facade_mode> <lambda>
				a0 = mem64[argv + 16]
				invoke _parse_dec
				mem64[stack + frame.tier] = r0
				a0 = mem64[argv + 24]
				invoke _parse_dec
				mem64[stack + frame.effort] = r0
				a0 = mem64[argv + 32]
				invoke _parse_dec
				mem64[stack + frame.flg] = r0
				a0 = mem64[argv + 40]
				invoke _parse_dec
				mem64[stack + frame.qlog] = r0
				a0 = mem64[argv + 48]
				invoke _parse_dec
				mem64[stack + frame.fmode] = r0
				a0 = mem64[argv + 56]
				invoke _parse_dec
				mem64[stack + frame.lam] = r0

				addr_stack @a0, frame.ep
				mem64[a0 + crph.CorphishEncParams.src] = base
				mem64[a0 + crph.CorphishEncParams.src_len] = in_len
				t0 := base
				movi @t1, IN_CAP
				t0 += t1
				mem64[a0 + crph.CorphishEncParams.dst] = t0
				movi @t1, COMP_CAP
				mem64[a0 + crph.CorphishEncParams.dst_cap] = t1
				t0 := base
				movi @t1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += t1
				mem64[a0 + crph.CorphishEncParams.scratch] = t0
				movi @t1, SCRATCH_CAP
				mem64[a0 + crph.CorphishEncParams.scratch_len] = t1
				t0 = mem64[stack + frame.tier]
				mem32[a0 + crph.CorphishEncParams.tier] = t0
				t0 = mem64[stack + frame.effort]
				mem32[a0 + crph.CorphishEncParams.effort] = t0
				t0 = mem64[stack + frame.flg]
				mem32[a0 + crph.CorphishEncParams.flags] = t0
				t0 = mem64[stack + frame.qlog]
				mem32[a0 + crph.CorphishEncParams.quantum_log] = t0
				t0 = mem64[stack + frame.fmode]
				mem32[a0 + crph.CorphishEncParams.facade_mode] = t0
				t0 = mem64[stack + frame.lam]
				mem32[a0 + crph.CorphishEncParams.lambda] = t0
				invoke crph.compress
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				a1 := r0
				a0 := base
				movi @t1, IN_CAP
				a0 += t1
				invoke _write_all
				a0 = 0
				invoke _exit
			end

			if mode == 68 then
				// 'D' [scratch_override]
				movi @t0, SCRATCH_CAP
				if argc >=u 3 then
					a0 = mem64[argv + 16]
					invoke _parse_dec
					if r0 ~= 0 then
						t0 := r0
					end
				end
				mem64[stack + frame.lam] = t0

				addr_stack @a0, frame.dp
				mem64[a0 + crph.CorphishDecParams.src] = base
				mem64[a0 + crph.CorphishDecParams.src_len] = in_len
				t0 := base
				movi @t1, IN_CAP + COMP_CAP
				t0 += t1
				mem64[a0 + crph.CorphishDecParams.dst] = t0
				movi @t1, OUT_CAP
				mem64[a0 + crph.CorphishDecParams.dst_cap] = t1
				t0 := base
				movi @t1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += t1
				mem64[a0 + crph.CorphishDecParams.scratch] = t0
				t1 = mem64[stack + frame.lam]
				mem64[a0 + crph.CorphishDecParams.scratch_len] = t1
				invoke crph.decompress
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				a1 := r0
				a0 := base
				movi @t1, IN_CAP + COMP_CAP
				a0 += t1
				invoke _write_all
				a0 = 0
				invoke _exit
			end

			if mode == 81 then
				// 'Q' <q_idx>
				a0 = mem64[argv + 16]
				invoke _parse_dec
				mem64[stack + frame.tier] = r0

				addr_stack @a0, frame.dp
				mem64[a0 + crph.CorphishDecParams.src] = base
				mem64[a0 + crph.CorphishDecParams.src_len] = in_len
				t0 := base
				movi @t1, IN_CAP + COMP_CAP
				t0 += t1
				mem64[a0 + crph.CorphishDecParams.dst] = t0
				movi @t1, OUT_CAP
				mem64[a0 + crph.CorphishDecParams.dst_cap] = t1
				t0 := base
				movi @t1, IN_CAP + COMP_CAP + OUT_CAP
				t0 += t1
				mem64[a0 + crph.CorphishDecParams.scratch] = t0
				movi @t1, SCRATCH_CAP
				mem64[a0 + crph.CorphishDecParams.scratch_len] = t1
				a1 = mem64[stack + frame.tier]
				invoke crph.decompress_quantum
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				a1 := r0
				a0 := base
				movi @t1, IN_CAP + COMP_CAP
				a0 += t1
				invoke _write_all
				a0 = 0
				invoke _exit
			end

			a0 = 1
			invoke _exit
		end
	end

file_end:
align 0x1000
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"

if [ "$A64_CAN_RUN" -eq 1 ]; then
	"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
	chmod +x "$TMP/harness_a64"
fi

echo "=== 6. Run Comprehensive E2E Round-Trip, Endeavor Selection, Seek & Adversarial Tests ==="
run_suite() {
	local arch="$1"
	local runner="$2"
	local bin="$3"
	echo "--- Running E2E suite on $arch ---"
	python3 - "$runner" "$bin" <<'PYEOF'
import os, random, struct, subprocess, sys

runner = sys.argv[1]
bin_path = sys.argv[2]

def invoke(args, data=b""):
    cmd = ([runner, bin_path] if runner != "direct" else [bin_path]) + [str(a) for a in args]
    return subprocess.run(cmd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

# 1. Sanity check
r = invoke(["S"])
assert r.returncode == 0, f"S failed: rc={r.returncode}"

def compress(data, tier=6, effort=5, flags=0, qlog=17, facade=0, lam=0):
    r = invoke(["C", tier, effort, flags, qlog, facade, lam], data)
    assert r.returncode == 0, f"compress failed tier={tier} effort={effort} flags={flags} qlog={qlog} fac={facade}: rc={r.returncode}"
    return r.stdout

def decompress(comp, scratch_override=0):
    args = ["D"] + ([scratch_override] if scratch_override else [])
    r = invoke(args, comp)
    return r.returncode, r.stdout

def decompress_q(comp, qidx):
    r = invoke(["Q", qidx], comp)
    return r.returncode, r.stdout

def parse_quanta(comp):
    magic, ver, flags, qlog, rsv, uncomp = struct.unpack_from("<IBBBBQ", comp, 0)
    assert magic == 0x48505243 and ver == 1 and rsv == 0
    qsize = 1 << qlog
    nq = (uncomp + qsize - 1) // qsize if uncomp > 0 else 0
    has_qcrc = bool(flags & 8)
    pos = 16
    out = []
    for _ in range(nq):
        mb, qf, clen = struct.unpack_from("<BBI", comp, pos)
        tier = mb >> 4
        fac = mb & 0x0F
        out.append((tier, fac, qf, clen, pos))
        pos += 6 + (4 if has_qcrc else 0) + clen
    return flags, qlog, uncomp, out

# Build diverse test payloads
rng = random.Random(1337)
prose_unit = (
    b"Sapphire is a self-hosted portable bare-metal assembler. "
    b"Corphish spans AquaJet, WaterGun, ViceGrip, CrabHammer, and Endeavor "
    b"with a single unified framing format and decompressor! "
)
prose = (prose_unit * 120)[:16384]

# RGBA4 smooth gradient (16 KiB = 4096 pixels)
rgba4 = bytearray(16384)
for i in range(4096):
    rgba4[4*i+0] = (i * 3) & 0xFF
    rgba4[4*i+1] = (i * 5 + 17) & 0xFF
    rgba4[4*i+2] = ((i >> 2) * 7) & 0xFF
    rgba4[4*i+3] = 255
rgba4 = bytes(rgba4)

# Synthetic x86-64 code with near CALL/JMPs
x86_code = bytearray()
for i in range(512):
    x86_code += b"\x55\x48\x89\xe5\x48\x83\xec\x20\xe8"
    rel = (0x1000 - i * 32) & 0xFFFFFFFF
    x86_code += struct.pack("<I", rel)
    x86_code += b"\x48\x83\xc4\x20\x5d\xc3\x90\x90\x48\x89\xf8\xe9"
    rel2 = (0x0040 + i * 8) & 0xFFFFFFFF
    x86_code += struct.pack("<I", rel2)
    x86_code += b"\x90\x90\x90"
x86_code = bytes(x86_code[:16384])

# Synthetic BC1 8-byte block texture (smooth endpoints in bytes 0..3, selector bits in 4..7)
bc1 = bytearray()
for i in range(2048):
    c0 = ((i >> 4) & 0x1F) | (((i >> 2) & 0x3F) << 5) | (((i >> 5) & 0x1F) << 11)
    c1 = (c0 + 0x0841) & 0xFFFF
    sel = ((i * 0x55555555) ^ (i << 7)) & 0xFFFFFFFF
    bc1 += struct.pack("<HHI", c0, c1, sel)
bc1 = bytes(bc1)

# Synthetic BC7 16-byte block texture
bc7 = bytearray()
for i in range(1024):
    lo = ((i * 0x01010101) & 0xFFFFFFFF) | (((i >> 2) * 0x02010301 & 0xFFFFFFFF) << 32)
    hi = ((i * 0x11223344) & 0xFFFFFFFF) | (0x55AA55AA << 32)
    bc7 += struct.pack("<QQ", lo, hi)
bc7 = bytes(bc7)

incomp = bytes(rng.getrandbits(8) for _ in range(16384))
const_4k = b"\x5A" * 4096

vectors = [
    ("empty", b""),
    ("1B", b"Z"),
    ("const4k", const_4k),
    ("prose", prose),
    ("rgba4", rgba4),
    ("x86", x86_code),
    ("bc1", bc1),
    ("bc7", bc7),
    ("incomp", incomp),
]

# 2. All 7 tiers round-trip on every vector
ALL_FLAGS = 1 | 2 | 4 | 8
for name, data in vectors:
    for tier in range(7):
        fac = 255 if tier == 6 else 0
        eff = 5 if tier in (4, 5, 6) else 0
        comp = compress(data, tier=tier, effort=eff, flags=ALL_FLAGS, qlog=15, facade=fac, lam=0)
        rc, dec = decompress(comp)
        assert rc == 0 and dec == data, f"round-trip failed: vec={name} tier={tier} rc={rc} len={len(dec)}/{len(data)}"
print(f"  PASS: all 7 tiers x {len(vectors)} vectors round-tripped byte-exact.")

# 3. Multi-quantum (> 256 KiB) with and without FLAG_INDEPENDENT / checksums / seek table
multi_q = (prose * 8) + (rgba4 * 6) + (bc1 * 4) + incomp[:12345] # 307,200 + 12,345 = 319,545 B (> 256 KiB)
for flg in (0, 1 | 2 | 8, 1 | 2 | 4 | 8):
    for tier in (2, 3, 4, 5, 6):
        fac = 255 if tier == 6 else 0
        comp = compress(multi_q, tier=tier, effort=5, flags=flg, qlog=17, facade=fac, lam=0)
        rc, dec = decompress(comp)
        assert rc == 0 and dec == multi_q, f"multi-quantum failed: tier={tier} flg={flg}"
print(f"  PASS: multi-quantum ({len(multi_q)} B) cross-quantum & independent round-trips passed.")

# 4. Heterogeneous 5-quantum mixed payload (qlog=15 => 32 KiB per quantum, 160 KiB total)
q0 = b"\xAA" * 32768
q1 = (prose_unit * 240)[:32768]
q2 = bytearray(32768)
for i in range(8192):
    q2[4*i+0] = (i * 2) & 0xFF
    q2[4*i+1] = (i * 3 + 5) & 0xFF
    q2[4*i+2] = ((i >> 3) * 5) & 0xFF
    q2[4*i+3] = 255
q2 = bytes(q2)
q3 = bytearray()
for i in range(4096):
    c0 = ((i >> 5) & 0x1F) | (((i >> 3) & 0x3F) << 5) | (((i >> 6) & 0x1F) << 11)
    c1 = (c0 + 0x0841) & 0xFFFF
    sel = ((i * 0x12345678) ^ (i << 5)) & 0xFFFFFFFF
    q3 += struct.pack("<HHI", c0, c1, sel)
q3 = bytes(q3)
q4 = bytes(rng.getrandbits(8) for _ in range(32768))
quanta_raw = [q0, q1, q2, q3, q4]
hetero = b"".join(quanta_raw)

comp_endv = compress(hetero, tier=6, effort=5, flags=ALL_FLAGS, qlog=15, facade=255, lam=0)
rc, dec = decompress(comp_endv)
assert rc == 0 and dec == hetero, "hetero Endeavor round-trip failed"

_, _, _, qmeta = parse_quanta(comp_endv)
tiers_used = {q[0] for q in qmeta}
facs_used = {q[1] for q in qmeta}
print(f"  Endeavor hetero 5-quantum choices: {[(q[0], q[1], q[3]) for q in qmeta]} total={len(comp_endv)} B")
assert qmeta[0][0] == 1, f"Q0 constant should pick RLE (1), got {qmeta[0][0]}"
assert qmeta[4][0] == 0, f"Q4 PRNG should pick RAW (0), got {qmeta[4][0]}"
assert len(tiers_used) >= 3, f"Expected >= 3 distinct tiers, got {tiers_used}"
assert len(facs_used) >= 2, f"Expected >= 2 distinct facades, got {facs_used}"

for t_id, t_name in ((2, "AquaJet"), (3, "WaterGun"), (4, "ViceGrip"), (5, "CrabHammer")):
    c_single = compress(hetero, tier=t_id, effort=5, flags=ALL_FLAGS, qlog=15, facade=0, lam=0)
    assert len(comp_endv) < len(c_single), f"Endeavor ({len(comp_endv)}) did not beat {t_name} ({len(c_single)})!"
    print(f"    vs {t_name:10s}: {len(c_single)} B (Endeavor saves {len(c_single) - len(comp_endv)} B)")

# 5. O(1) decompress_quantum on Q0..Q4 via SEEK table
for qi, expected in enumerate(quanta_raw):
    rc, qdec = decompress_q(comp_endv, qi)
    assert rc == 0 and qdec == expected, f"decompress_quantum Q{qi} failed: rc={rc} len={len(qdec)}"
print("  PASS: O(1) decompress_quantum verified on Q0..Q4 via SEEK table.")

# 6. Adversarial tampering suite
# 6a. 1-bit flip in frame checksum (4 bytes before SEEK table)
comp_chk = compress(prose, tier=4, effort=5, flags=1 | 8, qlog=15, facade=0, lam=0)
bad = bytearray(comp_chk)
bad[-1] ^= 0x01
rc, _ = decompress(bytes(bad))
assert rc != 0, "1-bit flip in frame checksum was NOT rejected!"

# 6b. 1-bit flip in quantum header (caught by quantum_crc32c)
bad = bytearray(comp_chk)
bad[16] ^= 0x01
rc, _ = decompress(bytes(bad))
assert rc != 0, "1-bit flip in quantum header was NOT rejected!"

# 6c. 1-bit flip in payload
bad = bytearray(comp_chk)
bad[32] ^= 0x80
rc, _ = decompress(bytes(bad))
assert rc != 0, "1-bit flip in payload was NOT rejected!"

# 6d. Illegal facade_id != 0 with FLAG_INDEPENDENT == 0 and QFLAG_RESET_HISTORY == 0
comp_fac = compress(rgba4, tier=3, effort=5, flags=0, qlog=15, facade=3, lam=0)
bad = bytearray(comp_fac)
# Clear QFLAG_RESET_HISTORY (bit 4) in quantum 0 qflags (byte 17)
assert (bad[16] & 0x0F) == 3 and (bad[17] & 16) == 16
bad[17] &= ~16
rc, _ = decompress(bytes(bad))
assert rc != 0, "Illegal facade_id!=0 with RESET_HISTORY==0 was NOT rejected!"

# 6e. Attacker quantum_log = 20 with only 128 KiB scratch -> rejected cleanly!
comp_q20 = compress(prose, tier=2, effort=1, flags=1, qlog=20, facade=0, lam=0)
rc, _ = decompress(comp_q20, scratch_override=131072)
assert rc != 0, "Attacker qlog=20 with 128 KiB scratch was NOT rejected!"
# Verify it succeeds with full scratch
rc, dec = decompress(comp_q20)
assert rc == 0 and dec == prose

# 6f. Trailing garbage byte -> rejected cleanly!
rc, _ = decompress(comp_chk + b"\x00")
assert rc != 0, "Trailing garbage byte was NOT rejected!"

# 6g. Truncated frame -> rejected cleanly!
rc, _ = decompress(comp_chk[:-1])
assert rc != 0, "Truncated frame was NOT rejected!"

print("  PASS: all 7 adversarial tampering cases rejected cleanly!")
PYEOF
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_suite "x86_64 (native)" "direct" "$TMP/harness_x64"
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	if [ -n "$A64_QEMU" ]; then
		run_suite "aarch64 (QEMU)" "$A64_QEMU" "$TMP/harness_a64"
	else
		run_suite "aarch64 (native)" "direct" "$TMP/harness_a64"
	fi
fi

echo "ALL CORPHISH E2E TESTS PASSED!"
