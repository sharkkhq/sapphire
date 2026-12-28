#!/usr/bin/env bash
# tests/test_std_corphish_mid.sh — Dual-Arch Verification Suite for WaterGun (Tier 3) & ViceGrip (Tier 4)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
WG_MOD="std/compress/corphish/watergun.hydro"
VG_MOD="std/compress/corphish/vicegrip.hydro"
TMP="$(mktemp -d /tmp/opencode/test_std_corphish_mid.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_corphish_mid.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/compress/corphish/watergun.hydro" as wg
import "std/compress/corphish/vicegrip.hydro" as vg
EOF

for abi in sysv_x64 aapcs64 darwin_a64 win64_x64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for mod in "$WG_MOD" "$VG_MOD"; do
	if grep -vE '^[[:space:]]*//' "$mod" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $mod contains svc/syscall/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$mod" | grep -q 'abi\.s5'; then
		echo "FAIL: $mod touches abi.s5 (violates pin-safety)"
		exit 1
	fi
done
echo "PASS: 0-byte import on all 4 ABIs; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct 4-ABI --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt Check ==="
for mod in "$WG_MOD" "$VG_MOD"; do
	out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --check-unemitted --std-pin --pin-safe --lint --fmt "$mod" 2>&1)
	echo "--- $mod ---"
	printf '%s\n' "$out" | grep -E '^(# target:|# check summary:)'
	if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
		printf '%s\n' "$out"
		echo "FAIL: direct 4-ABI check failed on $mod"
		exit 1
	fi
done
echo "PASS: direct 4-ABI proof + lint + fmt passed with 0 findings for both modules."

echo "=== 3. Combined Pin-Safe Contract Proofs (rans + format + entropy + watergun + vicegrip) ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, win64_x64:r15

import "std/enc/rans.hydro" as rans
import "std/compress/corphish/format.hydro" as fmt
import "std/compress/corphish/entropy.hydro" as ent
import "std/compress/corphish/watergun.hydro" as wg
import "std/compress/corphish/vicegrip.hydro" as vg

org 0x400000

emit rans.text
emit fmt.text
emit ent.text
emit wg.text
emit vg.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
printf '%s\n' "$check_out" | grep -E '^(# target:|# check summary:)'
if [ "$(printf '%s\n' "$check_out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 4 ]; then
	printf '%s\n' "$check_out"
	echo "FAIL: combined pin-safe check failed"
	exit 1
fi
echo "PASS: combined pin-safe proofs passed on all 4 ABIs with 0 findings."

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/compress/corphish/watergun.hydro" as wg
import "std/compress/corphish/vicegrip.hydro" as vg

region text
export function check_mid_ffi(
	wp: *const wg.WaterGunParams,
	vp: *const vg.ViceGripParams
): usize
	local wes: usize = wg.enc_scratch_size(131072)
	local wds: usize = wg.dec_scratch_size(131072)
	local ves: usize = vg.enc_scratch_size(131072)
	local vds: usize = vg.dec_scratch_size(131072)
	local n1, ok1 = wg.encode_quantum(wp)
	local n2, ok2 = wg.decode_quantum(wp)
	local n3, ok3 = vg.encode_quantum(vp)
	local n4, ok4 = vg.decode_quantum(vp)
	if ok1 and ok2 and ok3 and ok4 then
		return wes + wds + ves + vds + n1 + n2 + n3 + n4
	end
	return 0
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	echo "hydro check: $hydro_out"
	if ! printf '%s\n' "$hydro_out" | grep -q 'ok'; then
		echo "FAIL: hydro check did not report ok"
		exit 1
	fi
	echo "PASS: Hydro FFI check passed."
fi

echo "=== 5. Build Dual-Arch Runtime Harness (sysv_x64 + aapcs64) ==="
cat > "$TMP/harness.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/enc/rans.hydro" as rans
import "std/compress/corphish/format.hydro" as fmt
import "std/compress/corphish/entropy.hydro" as ent
import "std/compress/corphish/watergun.hydro" as wg
import "std/compress/corphish/vicegrip.hydro" as vg

BASE = 0x400000
org BASE

// BSS layout:
//   in_buf  : 1572864 (1.5 MiB — supports >1 MiB history + 128 KiB quantum!)
//   out_buf : 1572864 (1.5 MiB — supports >1 MiB history + decoded quantum!)
//   scr_buf : 2621440 (2.5 MiB — > ViceGrip enc_scratch_size(131072) = 1.93 MiB!)
IN_CAP      = 1572864
OUT_CAP     = 1572864
SCRATCH_CAP = 2621440
BSS_TOTAL   = IN_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit rans.text
emit fmt.text
emit ent.text
emit wg.text
emit vg.text

// Stdin protocol: 16-byte header:
//   [0..4)  u32 dst_cap  (for enc: max dst_cap; for dec: exact q_raw_len)
//   [4..8)  u32 effort   (1..9)
//   [8..12) u32 qflags   (input qflags)
//   [12..16) u32 hist_pos (number of history bytes preceding quantum payload)
//   [16 .. 16+hist_pos) prior history bytes
//   [16+hist_pos .. in_n) quantum payload bytes
//
// Stdout protocol: 8-byte header:
//   [0..4) u32 ok (0 or 1)
//   [4..8) u32 out_qflags
//   [8 .. 8+out_len) output bytes
//
// Modes (argv[1][0]):
//   'S' : verify scratch sizes for qlog 15..20 (exit 0 on pass)
//   'W' : watergun.encode_quantum
//   'w' : watergun.decode_quantum
//   'V' : vicegrip.encode_quantum
//   'v' : vicegrip.decode_quantum
//   'X' : cross-quantum 2-quantum roundtrip with persistent rep_ptr (effort in hdr[4..8), tier in hdr[8..12): 0=WG, 1=VG)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let in_p @ abi.s0, in_n @ abi.s1, out_p @ abi.s2, scr_p @ abi.s3, mch @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if_arch x86_64
			mov @in_p, rsp
		elseif_arch aarch64
			mov @in_p, sp
		end
		t0 = mem64[in_p]
		if t0 <u 2 then
			a0 = 2
			sys_trap sys.SYS_EXIT
		end
		in_p = mem64[in_p + 16]
		mch = mem8[in_p]

		// Mode 'S': check dec_scratch_size(1<<qlog) <= format.decompress_scratch_size(qlog) for qlog 15..20
		if mch == 'S' then
			in_n = 15
			while in_n <=u 20 do
				a0 := in_n
				invoke fmt.decompress_scratch_size
				out_p := r0
				if out_p == 0 then
					a0 = 10
					sys_trap sys.SYS_EXIT
				end
				// qsize = 1 << in_n
				a0 = 1
				t0 := in_n
				while t0 >u 0 do
					a0 <<= 1
					t0 -= 1
				end
				scr_p := a0
				invoke wg.dec_scratch_size
				if r0 >u out_p then
					a0 = 11
					sys_trap sys.SYS_EXIT
				end
				a0 := scr_p
				invoke vg.dec_scratch_size
				if r0 >u out_p then
					a0 = 12
					sys_trap sys.SYS_EXIT
				end
				in_n += 1
			end
			a0 = 0
			sys_trap sys.SYS_EXIT
		end

		// Read all of stdin into in_buf
		addr.near @in_p, bss_base
		in_n = 0
		movi @out_p, IN_CAP
		while in_n <u out_p do
			a0 = 0
			a1 := in_p
			a1 += in_n
			a2 := out_p
			a2 -= in_n
			sys_trap sys.SYS_READ
			if r0 <=s 0 then
				break
			end
			in_n += r0
		end

		if in_n <u 16 then
			a0 = 3
			sys_trap sys.SYS_EXIT
		end

		frame locals(wp: u64[11], vp: u64[11], hdr_out: u64, qfout: u64, rep_e: u64[2], rep_d: u64[2], dcap: u64, eff: u64, qf: u64, hpos: u64, out_len: u64, q0_len: u64, q1_len: u64, q0_qf: u64, q1_qf: u64), align 16
			addr.near @out_p, bss_base
			movi @t0, IN_CAP
			out_p += t0
			scr_p := out_p
			movi @t0, OUT_CAP
			scr_p += t0

			t0 = mem32[in_p]
			mem64[stack + frame.dcap] = t0
			t0 = mem32[in_p + 4]
			mem64[stack + frame.eff] = t0
			t0 = mem32[in_p + 8]
			mem64[stack + frame.qf] = t0
			t0 = mem32[in_p + 12]
			mem64[stack + frame.hpos] = t0

			t1 = 0
			mem64[stack + frame.qfout] = t1
			mem64[stack + frame.out_len] = t1

			if mch == 'W' then
				// WaterGun encode
				t0 = mem64[stack + frame.hpos]
				t1 := in_n
				t1 -= 16
				if t0 >u t1 then
					a0 = 4
					sys_trap sys.SYS_EXIT
				end
				t1 -= t0

				addr_stack @a0, frame.wp
				a1 := in_p
				a1 += 16
				a2 := a1
				a2 += t0
				mem64[a0 + wg.WaterGunParams.src] = a2
				mem64[a0 + wg.WaterGunParams.src_len] = t1
				mem64[a0 + wg.WaterGunParams.dst] = out_p
				a3 = mem64[stack + frame.dcap]
				mem64[a0 + wg.WaterGunParams.dst_cap] = a3
				mem64[a0 + wg.WaterGunParams.scratch] = scr_p
				movi @a3, SCRATCH_CAP
				mem64[a0 + wg.WaterGunParams.scratch_len] = a3
				if t0 >u 0 then
					mem64[a0 + wg.WaterGunParams.hist_base] = a1
					mem64[a0 + wg.WaterGunParams.hist_pos] = t0
				else
					a3 = 0
					mem64[a0 + wg.WaterGunParams.hist_base] = a3
					mem64[a0 + wg.WaterGunParams.hist_pos] = a3
				end
				a3 = 0
				mem64[a0 + wg.WaterGunParams.rep_ptr] = a3
				a3 = mem64[stack + frame.eff]
				mem32[a0 + wg.WaterGunParams.effort] = a3
				addr_stack @a3, frame.qfout
				mem64[a0 + wg.WaterGunParams.qflags_out] = a3

				invoke wg.encode_quantum
				mem32[stack + frame.hdr_out] = r1
				t0 = mem32[stack + frame.qfout]
				mem32[stack + frame.hdr_out + 4] = t0
				mem64[stack + frame.out_len] = r0

			elseif mch == 'w' then
				// WaterGun decode: copy hist_pos prior bytes to out_p[0..hpos), decode to out_p + hpos
				t0 = mem64[stack + frame.hpos]
				t1 := in_n
				t1 -= 16
				if t0 >u t1 then
					a0 = 4
					sys_trap sys.SYS_EXIT
				end
				t1 -= t0

				a1 := in_p
				a1 += 16
				a2 = 0
				while a2 <u t0 do
					a3 = mem8[a1 + a2]
					mem8[out_p + a2] = a3
					a2 += 1
				end

				addr_stack @a0, frame.wp
				a2 := a1
				a2 += t0
				mem64[a0 + wg.WaterGunParams.src] = a2
				mem64[a0 + wg.WaterGunParams.src_len] = t1
				a2 := out_p
				a2 += t0
				mem64[a0 + wg.WaterGunParams.dst] = a2
				a3 = mem64[stack + frame.dcap]
				mem64[a0 + wg.WaterGunParams.dst_cap] = a3
				mem64[a0 + wg.WaterGunParams.scratch] = scr_p
				movi @a3, SCRATCH_CAP
				mem64[a0 + wg.WaterGunParams.scratch_len] = a3
				if t0 >u 0 then
					mem64[a0 + wg.WaterGunParams.hist_base] = out_p
					mem64[a0 + wg.WaterGunParams.hist_pos] = t0
				else
					a3 = 0
					mem64[a0 + wg.WaterGunParams.hist_base] = a3
					mem64[a0 + wg.WaterGunParams.hist_pos] = a3
				end
				a3 = 0
				mem64[a0 + wg.WaterGunParams.rep_ptr] = a3
				mem32[a0 + wg.WaterGunParams.effort] = a3
				mem64[a0 + wg.WaterGunParams.qflags_out] = a3

				invoke wg.decode_quantum
				mem32[stack + frame.hdr_out] = r1
				t0 = 0
				mem32[stack + frame.hdr_out + 4] = t0
				mem64[stack + frame.out_len] = r0
				// Shift out_p to point to decoded quantum
				t0 = mem64[stack + frame.hpos]
				out_p += t0

			elseif mch == 'V' then
				// ViceGrip encode
				t0 = mem64[stack + frame.hpos]
				t1 := in_n
				t1 -= 16
				if t0 >u t1 then
					a0 = 4
					sys_trap sys.SYS_EXIT
				end
				t1 -= t0

				addr_stack @a0, frame.vp
				a1 := in_p
				a1 += 16
				a2 := a1
				a2 += t0
				mem64[a0 + vg.ViceGripParams.src] = a2
				mem64[a0 + vg.ViceGripParams.src_len] = t1
				mem64[a0 + vg.ViceGripParams.dst] = out_p
				a3 = mem64[stack + frame.dcap]
				mem64[a0 + vg.ViceGripParams.dst_cap] = a3
				mem64[a0 + vg.ViceGripParams.scratch] = scr_p
				movi @a3, SCRATCH_CAP
				mem64[a0 + vg.ViceGripParams.scratch_len] = a3
				if t0 >u 0 then
					mem64[a0 + vg.ViceGripParams.hist_base] = a1
					mem64[a0 + vg.ViceGripParams.hist_pos] = t0
				else
					a3 = 0
					mem64[a0 + vg.ViceGripParams.hist_base] = a3
					mem64[a0 + vg.ViceGripParams.hist_pos] = a3
				end
				a3 = 0
				mem64[a0 + vg.ViceGripParams.rep_ptr] = a3
				a3 = mem64[stack + frame.eff]
				mem32[a0 + vg.ViceGripParams.effort] = a3
				a3 = mem64[stack + frame.qf]
				mem32[a0 + vg.ViceGripParams.qflags] = a3
				addr_stack @a3, frame.qfout
				mem64[a0 + vg.ViceGripParams.qflags_out] = a3

				invoke vg.encode_quantum
				mem32[stack + frame.hdr_out] = r1
				t0 = mem32[stack + frame.qfout]
				mem32[stack + frame.hdr_out + 4] = t0
				mem64[stack + frame.out_len] = r0

			elseif mch == 'v' then
				// ViceGrip decode
				t0 = mem64[stack + frame.hpos]
				t1 := in_n
				t1 -= 16
				if t0 >u t1 then
					a0 = 4
					sys_trap sys.SYS_EXIT
				end
				t1 -= t0

				a1 := in_p
				a1 += 16
				a2 = 0
				while a2 <u t0 do
					a3 = mem8[a1 + a2]
					mem8[out_p + a2] = a3
					a2 += 1
				end

				addr_stack @a0, frame.vp
				a2 := a1
				a2 += t0
				mem64[a0 + vg.ViceGripParams.src] = a2
				mem64[a0 + vg.ViceGripParams.src_len] = t1
				a2 := out_p
				a2 += t0
				mem64[a0 + vg.ViceGripParams.dst] = a2
				a3 = mem64[stack + frame.dcap]
				mem64[a0 + vg.ViceGripParams.dst_cap] = a3
				mem64[a0 + vg.ViceGripParams.scratch] = scr_p
				movi @a3, SCRATCH_CAP
				mem64[a0 + vg.ViceGripParams.scratch_len] = a3
				if t0 >u 0 then
					mem64[a0 + vg.ViceGripParams.hist_base] = out_p
					mem64[a0 + vg.ViceGripParams.hist_pos] = t0
				else
					a3 = 0
					mem64[a0 + vg.ViceGripParams.hist_base] = a3
					mem64[a0 + vg.ViceGripParams.hist_pos] = a3
				end
				a3 = 0
				mem64[a0 + vg.ViceGripParams.rep_ptr] = a3
				mem32[a0 + vg.ViceGripParams.effort] = a3
				a3 = mem64[stack + frame.qf]
				mem32[a0 + vg.ViceGripParams.qflags] = a3
				a3 = 0
				mem64[a0 + vg.ViceGripParams.qflags_out] = a3

				invoke vg.decode_quantum
				mem32[stack + frame.hdr_out] = r1
				t0 = 0
				mem32[stack + frame.hdr_out + 4] = t0
				mem64[stack + frame.out_len] = r0
				t0 = mem64[stack + frame.hpos]
				out_p += t0

			elseif mch == 'X' then
				// Cross-quantum 2-quantum roundtrip with persistent rep_ptr:
				// Payload = Q0[0..half) || Q1[half..total), half = hpos, qf = tier (0=WG, 1=VG)
				t0 = 1
				mem32[stack + frame.rep_e] = t0
				mem32[stack + frame.rep_d] = t0
				t0 = 4
				mem32[stack + frame.rep_e + 4] = t0
				mem32[stack + frame.rep_d + 4] = t0
				t0 = 8
				mem32[stack + frame.rep_e + 8] = t0
				mem32[stack + frame.rep_d + 8] = t0

				t0 = mem64[stack + frame.hpos]
				t1 := in_n
				t1 -= 16
				t1 -= t0
				mem64[stack + frame.q0_len] = t0
				mem64[stack + frame.q1_len] = t1

				// Store compressed Q0 at out_p[0..262144), Q1 at out_p[262144..524288),
				// decoded Q0||Q1 at out_p[524288..524288+total)
				a3 = mem64[stack + frame.qf]
				if a3 == 0 then
					// WaterGun Q0
					addr_stack @a0, frame.wp
					a1 := in_p
					a1 += 16
					mem64[a0 + wg.WaterGunParams.src] = a1
					mem64[a0 + wg.WaterGunParams.src_len] = t0
					mem64[a0 + wg.WaterGunParams.dst] = out_p
					movi @a2, 262144
					mem64[a0 + wg.WaterGunParams.dst_cap] = a2
					mem64[a0 + wg.WaterGunParams.scratch] = scr_p
					movi @a2, SCRATCH_CAP
					mem64[a0 + wg.WaterGunParams.scratch_len] = a2
					mem64[a0 + wg.WaterGunParams.hist_base] = a1
					a2 = 0
					mem64[a0 + wg.WaterGunParams.hist_pos] = a2
					addr_stack @a2, frame.rep_e
					mem64[a0 + wg.WaterGunParams.rep_ptr] = a2
					a2 = 0
					mem64[a0 + wg.WaterGunParams.qflags_out] = a2
					invoke wg.encode_quantum
					if r1 == 0 then
						a0 = 20
						sys_trap sys.SYS_EXIT
					end
					mem64[stack + frame.q0_qf] = r0

					// WaterGun Q1 (hist_pos = q0_len)
					addr_stack @a0, frame.wp
					a1 := in_p
					a1 += 16
					t0 = mem64[stack + frame.q0_len]
					a2 := a1
					a2 += t0
					mem64[a0 + wg.WaterGunParams.src] = a2
					t1 = mem64[stack + frame.q1_len]
					mem64[a0 + wg.WaterGunParams.src_len] = t1
					a2 := out_p
					movi @a3, 262144
					a2 += a3
					mem64[a0 + wg.WaterGunParams.dst] = a2
					mem64[a0 + wg.WaterGunParams.dst_cap] = a3
					mem64[a0 + wg.WaterGunParams.hist_base] = a1
					mem64[a0 + wg.WaterGunParams.hist_pos] = t0
					addr_stack @a2, frame.rep_e
					mem64[a0 + wg.WaterGunParams.rep_ptr] = a2
					invoke wg.encode_quantum
					if r1 == 0 then
						a0 = 21
						sys_trap sys.SYS_EXIT
					end
					mem64[stack + frame.q1_qf] = r0

					// Decode Q0 into out_p + 524288
					addr_stack @a0, frame.wp
					mem64[a0 + wg.WaterGunParams.src] = out_p
					t0 = mem64[stack + frame.q0_qf]
					mem64[a0 + wg.WaterGunParams.src_len] = t0
					a1 := out_p
					movi @a2, 524288
					a1 += a2
					mem64[a0 + wg.WaterGunParams.dst] = a1
					t0 = mem64[stack + frame.q0_len]
					mem64[a0 + wg.WaterGunParams.dst_cap] = t0
					mem64[a0 + wg.WaterGunParams.hist_base] = a1
					a2 = 0
					mem64[a0 + wg.WaterGunParams.hist_pos] = a2
					addr_stack @a2, frame.rep_d
					mem64[a0 + wg.WaterGunParams.rep_ptr] = a2
					invoke wg.decode_quantum
					if r1 == 0 then
						a0 = 22
						sys_trap sys.SYS_EXIT
					end

					// Decode Q1 into out_p + 524288 + q0_len
					addr_stack @a0, frame.wp
					a1 := out_p
					movi @a2, 262144
					a1 += a2
					mem64[a0 + wg.WaterGunParams.src] = a1
					t0 = mem64[stack + frame.q1_qf]
					mem64[a0 + wg.WaterGunParams.src_len] = t0
					a1 := out_p
					movi @a2, 524288
					a1 += a2
					t0 = mem64[stack + frame.q0_len]
					a2 := a1
					a2 += t0
					mem64[a0 + wg.WaterGunParams.dst] = a2
					t1 = mem64[stack + frame.q1_len]
					mem64[a0 + wg.WaterGunParams.dst_cap] = t1
					mem64[a0 + wg.WaterGunParams.hist_base] = a1
					mem64[a0 + wg.WaterGunParams.hist_pos] = t0
					addr_stack @a2, frame.rep_d
					mem64[a0 + wg.WaterGunParams.rep_ptr] = a2
					invoke wg.decode_quantum
					if r1 == 0 then
						a0 = 23
						sys_trap sys.SYS_EXIT
					end
				else
					// ViceGrip Q0
					addr_stack @a0, frame.vp
					a1 := in_p
					a1 += 16
					mem64[a0 + vg.ViceGripParams.src] = a1
					mem64[a0 + vg.ViceGripParams.src_len] = t0
					mem64[a0 + vg.ViceGripParams.dst] = out_p
					movi @a2, 262144
					mem64[a0 + vg.ViceGripParams.dst_cap] = a2
					mem64[a0 + vg.ViceGripParams.scratch] = scr_p
					movi @a2, SCRATCH_CAP
					mem64[a0 + vg.ViceGripParams.scratch_len] = a2
					mem64[a0 + vg.ViceGripParams.hist_base] = a1
					a2 = 0
					mem64[a0 + vg.ViceGripParams.hist_pos] = a2
					addr_stack @a2, frame.rep_e
					mem64[a0 + vg.ViceGripParams.rep_ptr] = a2
					a2 = mem64[stack + frame.eff]
					mem32[a0 + vg.ViceGripParams.effort] = a2
					a2 = 0
					mem32[a0 + vg.ViceGripParams.qflags] = a2
					addr_stack @a2, frame.q0_qf
					mem64[a0 + vg.ViceGripParams.qflags_out] = a2
					invoke vg.encode_quantum
					if r1 == 0 then
						a0 = 30
						sys_trap sys.SYS_EXIT
					end
					mem64[stack + frame.dcap] = r0

					// ViceGrip Q1
					addr_stack @a0, frame.vp
					a1 := in_p
					a1 += 16
					t0 = mem64[stack + frame.q0_len]
					a2 := a1
					a2 += t0
					mem64[a0 + vg.ViceGripParams.src] = a2
					t1 = mem64[stack + frame.q1_len]
					mem64[a0 + vg.ViceGripParams.src_len] = t1
					a2 := out_p
					movi @a3, 262144
					a2 += a3
					mem64[a0 + vg.ViceGripParams.dst] = a2
					mem64[a0 + vg.ViceGripParams.dst_cap] = a3
					mem64[a0 + vg.ViceGripParams.hist_base] = a1
					mem64[a0 + vg.ViceGripParams.hist_pos] = t0
					addr_stack @a2, frame.rep_e
					mem64[a0 + vg.ViceGripParams.rep_ptr] = a2
					a2 = mem64[stack + frame.eff]
					mem32[a0 + vg.ViceGripParams.effort] = a2
					a2 = 0
					mem32[a0 + vg.ViceGripParams.qflags] = a2
					addr_stack @a2, frame.q1_qf
					mem64[a0 + vg.ViceGripParams.qflags_out] = a2
					invoke vg.encode_quantum
					if r1 == 0 then
						a0 = 31
						sys_trap sys.SYS_EXIT
					end
					mem64[stack + frame.qfout] = r0

					// Decode Q0
					addr_stack @a0, frame.vp
					mem64[a0 + vg.ViceGripParams.src] = out_p
					t0 = mem64[stack + frame.dcap]
					mem64[a0 + vg.ViceGripParams.src_len] = t0
					a1 := out_p
					movi @a2, 524288
					a1 += a2
					mem64[a0 + vg.ViceGripParams.dst] = a1
					t0 = mem64[stack + frame.q0_len]
					mem64[a0 + vg.ViceGripParams.dst_cap] = t0
					mem64[a0 + vg.ViceGripParams.hist_base] = a1
					a2 = 0
					mem64[a0 + vg.ViceGripParams.hist_pos] = a2
					addr_stack @a2, frame.rep_d
					mem64[a0 + vg.ViceGripParams.rep_ptr] = a2
					a2 = mem32[stack + frame.q0_qf]
					mem32[a0 + vg.ViceGripParams.qflags] = a2
					invoke vg.decode_quantum
					if r1 == 0 then
						a0 = 32
						sys_trap sys.SYS_EXIT
					end

					// Decode Q1
					addr_stack @a0, frame.vp
					a1 := out_p
					movi @a2, 262144
					a1 += a2
					mem64[a0 + vg.ViceGripParams.src] = a1
					t0 = mem64[stack + frame.qfout]
					mem64[a0 + vg.ViceGripParams.src_len] = t0
					a1 := out_p
					movi @a2, 524288
					a1 += a2
					t0 = mem64[stack + frame.q0_len]
					a2 := a1
					a2 += t0
					mem64[a0 + vg.ViceGripParams.dst] = a2
					t1 = mem64[stack + frame.q1_len]
					mem64[a0 + vg.ViceGripParams.dst_cap] = t1
					mem64[a0 + vg.ViceGripParams.hist_base] = a1
					mem64[a0 + vg.ViceGripParams.hist_pos] = t0
					addr_stack @a2, frame.rep_d
					mem64[a0 + vg.ViceGripParams.rep_ptr] = a2
					a2 = mem32[stack + frame.q1_qf]
					mem32[a0 + vg.ViceGripParams.qflags] = a2
					invoke vg.decode_quantum
					if r1 == 0 then
						a0 = 33
						sys_trap sys.SYS_EXIT
					end
				end

				// Verify persistent rep_e == rep_d and decoded bytes == input bytes
				t0 = mem32[stack + frame.rep_e]
				t1 = mem32[stack + frame.rep_d]
				if t0 ~= t1 then
					a0 = 40
					sys_trap sys.SYS_EXIT
				end
				t0 = mem32[stack + frame.rep_e + 4]
				t1 = mem32[stack + frame.rep_d + 4]
				if t0 ~= t1 then
					a0 = 41
					sys_trap sys.SYS_EXIT
				end
				t0 = mem32[stack + frame.rep_e + 8]
				t1 = mem32[stack + frame.rep_d + 8]
				if t0 ~= t1 then
					a0 = 42
					sys_trap sys.SYS_EXIT
				end

				t0 = 1
				mem32[stack + frame.hdr_out] = t0
				t0 = 0
				mem32[stack + frame.hdr_out + 4] = t0
				t0 = mem64[stack + frame.q0_len]
				t1 = mem64[stack + frame.q1_len]
				t0 += t1
				mem64[stack + frame.out_len] = t0
				movi @a2, 524288
				out_p += a2
			else
				a0 = 99
				sys_trap sys.SYS_EXIT
			end

			// Write 8-byte hdr_out
			a0 = 1
			addr_stack @a1, frame.hdr_out
			a2 = 8
			sys_trap sys.SYS_WRITE

			// Write out_len bytes from out_p (use s1/s3 across sys_trap!)
			in_n = 0
			scr_p = mem64[stack + frame.out_len]
			while in_n <u scr_p do
				a0 = 1
				a1 := out_p
				a1 += in_n
				a2 := scr_p
				a2 -= in_n
				sys_trap sys.SYS_WRITE
				if r0 <=s 0 then
					break
				end
				in_n += r0
			end
		end

		a0 = 0
		sys_trap sys.SYS_EXIT
	end

file_end:
align 4096
bss_base:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/harness.asm" -o "$TMP/harness_x64"
chmod +x "$TMP/harness_x64"
"$SAPPHIRE" build --target aapcs64 "$TMP/harness.asm" -o "$TMP/harness_a64"
chmod +x "$TMP/harness_a64"
echo "PASS: Built both x86_64 and AArch64 runtime harnesses."

echo "=== 6. Run Dual-Arch Functional, Ratio Progression & Adversarial Matrix ==="
cat > "$TMP/run_matrix.py" <<'PYEOF'
import os, struct, subprocess, sys

BIN = sys.argv[1]
ARCH = sys.argv[2]
RUNNER = sys.argv[3:] if len(sys.argv) > 3 else []

def run_cmd(mode, payload=b"", dst_cap=262144, effort=5, qflags=0, hist=b""):
    cmd = RUNNER + [BIN, mode]
    if mode == "S":
        r = subprocess.run(cmd, capture_output=True)
        assert r.returncode == 0, f"[{ARCH}] mode S failed rc={r.returncode}"
        return True, 0, b""
    hdr = struct.pack("<IIII", dst_cap, effort, qflags, len(hist))
    r = subprocess.run(cmd, input=hdr + hist + payload, capture_output=True)
    assert r.returncode == 0, f"[{ARCH}] mode {mode} crashed rc={r.returncode} stderr={r.stderr}"
    assert len(r.stdout) >= 8, f"[{ARCH}] mode {mode} short stdout len={len(r.stdout)}"
    ok, out_qf = struct.unpack("<II", r.stdout[:8])
    return bool(ok), out_qf, r.stdout[8:]

# 1. Scratch size verification (qlog 15..20)
run_cmd("S")
print(f"  [{ARCH}] PASS: dec_scratch_size(1<<qlog) <= format.decompress_scratch_size(qlog) for qlog 15..20")

# Helper payloads
def make_prose(n):
    base = (
        b"The quick brown fox jumps over the lazy dog. "
        b"Corphish is a clean-room multi-tier compression family for Sapphire bare-metal assembly. "
        b"WaterGun uses planar streams with canonical Huffman while ViceGrip upgrades to interleaved rANS, "
        b"sub-literal delta coding, and horizon-chunked forward arrival dynamic programming. "
        b"Every byte, register write, stack frame, and instruction is explicit and statically verified. "
    )
    out = bytearray()
    i = 0
    while len(out) < n:
        # Add mild variation so it's realistic prose, not pure periodic RLE
        tag = f"[sec:{i%37:02d},blk:{i%13:02d}] ".encode()
        out.extend(tag)
        out.extend(base[(i * 19) % len(base):])
        out.extend(base[:(i * 19) % len(base)])
        i += 1
    return bytes(out[:n])

def make_structured_rgba(n):
    # 16-byte structs (RGBA + smoothly incrementing fields) where SUB_LITERAL shines!
    out = bytearray()
    for i in range((n + 15) // 16):
        r = (i * 3) & 0xFF
        g = (i * 5 + 40) & 0xFF
        b = (i * 7 + 80) & 0xFF
        a = 255
        # Add repeated 4-byte pattern + slowly varying 12 bytes
        out.extend(bytes([
            r, g, b, a,
            (r + 1) & 0xFF, (g + 2) & 0xFF, (b + 1) & 0xFF, a,
            (i >> 2) & 0xFF, (i >> 3) & 0xFF, (i * 2) & 0xFF, 0x3F,
            0x00, 0x00, 0x80, 0x3F
        ]))
    return bytes(out[:n])

def make_rep_overlap(stride, n):
    pat = bytes([(i * 37 + 11) & 0xFF for i in range(stride)])
    return (pat * ((n + stride - 1) // stride))[:n]

# 2. Empty (0 bytes)
for enc_m, dec_m in [("W", "w"), ("V", "v")]:
    ok, qf, comp = run_cmd(enc_m, b"", dst_cap=1024)
    assert ok and comp == b"", f"[{ARCH}] empty encode failed for {enc_m}"
    ok, _, dec = run_cmd(dec_m, b"", dst_cap=0)
    assert ok and dec == b"", f"[{ARCH}] empty decode failed for {dec_m}"
print(f"  [{ARCH}] PASS: empty 0B roundtrip (WaterGun & ViceGrip)")

# 3. Small 1..32B payloads
# 3a. Incompressible 1..15B cleanly falls back (ok=False)
for n in [1, 5, 12]:
    raw = bytes([(i * 73 + 17) & 0xFF for i in range(n)])
    ok, _, _ = run_cmd("W", raw, dst_cap=1024)
    assert not ok, f"[{ARCH}] WG should fallback on incompressible {n}B"
    ok, _, _ = run_cmd("V", raw, dst_cap=1024, effort=5)
    assert not ok, f"[{ARCH}] VG should fallback on incompressible {n}B"

# 3b. Compressible 24B & 32B RLE roundtrips
for n in [24, 32]:
    raw = b"Z" * n
    ok, _, comp = run_cmd("W", raw, dst_cap=1024)
    assert ok and len(comp) < n, f"[{ARCH}] WG failed on {n}B RLE"
    ok, _, dec = run_cmd("w", comp, dst_cap=n)
    assert ok and dec == raw
    for eff in [1, 5, 9]:
        ok, qf, comp = run_cmd("V", raw, dst_cap=1024, effort=eff)
        assert ok and len(comp) < n, f"[{ARCH}] VG(e={eff}) failed on {n}B RLE"
        ok, _, dec = run_cmd("v", comp, dst_cap=n, qflags=qf)
        assert ok and dec == raw

# 3c. Hand-crafted valid 1-byte planar stream decode (both WG & VG)
# 7 sub-streams: tokens=[0x20], lits=['A'], olo=[], ohi=[], ext=[], lex=[], mex=[]
def ent_raw(b):
    assert len(b) < 128
    return bytes([0, len(b)]) + b
one_byte_stream = (
    ent_raw(bytes([0x20])) + ent_raw(b"A") +
    ent_raw(b"") + ent_raw(b"") + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
ok, _, dec = run_cmd("w", one_byte_stream, dst_cap=1)
assert ok and dec == b"A", f"[{ARCH}] WG 1B hand-crafted decode failed"
ok, _, dec = run_cmd("v", one_byte_stream, dst_cap=1, qflags=0)
assert ok and dec == b"A", f"[{ARCH}] VG 1B hand-crafted decode failed"
ok, _, dec = run_cmd("v", one_byte_stream, dst_cap=1, qflags=1)  # SUB_LITERAL prefix split (hist_pos=0 < rep0=1)
assert ok and dec == b"A", f"[{ARCH}] VG 1B SUB_LITERAL prefix decode failed"
print(f"  [{ARCH}] PASS: 1..32B fallback, RLE roundtrip & 1B decode")

# 4. RLE overlap (offsets 1, 2, 3, 5, 7, 13, 16) + forced SUB_LITERAL (rep0 < 16 AND rep0 >= 16!)
for stride in [1, 2, 3, 5, 7, 13, 16]:
    raw = make_rep_overlap(stride, 4096)
    ok, _, comp = run_cmd("W", raw, dst_cap=8192)
    assert ok and len(comp) < len(raw)
    ok, _, dec = run_cmd("w", comp, dst_cap=len(raw))
    assert ok and dec == raw, f"[{ARCH}] WG overlap stride={stride} mismatch"
    for qf_in in [0, 1, 2]:  # auto, force SUB_LITERAL, force raw
        ok, qf_out, comp = run_cmd("V", raw, dst_cap=8192, effort=5, qflags=qf_in)
        assert ok and len(comp) < len(raw)
        if qf_in == 1:
            assert qf_out == 1
        ok, _, dec = run_cmd("v", comp, dst_cap=len(raw), qflags=qf_out)
        assert ok and dec == raw, f"[{ARCH}] VG overlap stride={stride} qf={qf_in} mismatch"
print(f"  [{ARCH}] PASS: RLE overlap & SUB_LITERAL (rep0 < 16 and rep0 >= 16)")

# 5. English prose & Structured binary + Compression Ratio Progression
prose = make_prose(16384)
ok, _, wg_prose = run_cmd("W", prose, dst_cap=32768)
assert ok
ok, _, dec = run_cmd("w", wg_prose, dst_cap=len(prose))
assert ok and dec == prose

vg_prose = {}
for eff in [1, 5, 9]:
    ok, qf, comp = run_cmd("V", prose, dst_cap=32768, effort=eff)
    assert ok, f"[{ARCH}] VG(e={eff}) prose failed"
    ok, _, dec = run_cmd("v", comp, dst_cap=len(prose), qflags=qf)
    assert ok and dec == prose, f"[{ARCH}] VG(e={eff}) prose decode mismatch"
    vg_prose[eff] = len(comp)

print(f"  [{ARCH}] Prose (16384B): WG={len(wg_prose)}, VG(e=1)={vg_prose[1]}, VG(e=5)={vg_prose[5]}, VG(e=9)={vg_prose[9]}")
assert vg_prose[9] <= vg_prose[5] <= len(wg_prose), f"[{ARCH}] prose ratio regression: VG9={vg_prose[9]} VG5={vg_prose[5]} WG={len(wg_prose)}"

struct_bin = make_structured_rgba(16384)
ok, _, wg_struct = run_cmd("W", struct_bin, dst_cap=32768)
assert ok
ok, _, dec = run_cmd("w", wg_struct, dst_cap=len(struct_bin))
assert ok and dec == struct_bin

# Verify SUB_LITERAL beats raw literals on structured RGBA!
ok, qf_raw, vg_s_raw = run_cmd("V", struct_bin, dst_cap=32768, effort=5, qflags=2)
assert ok and qf_raw == 0
ok, _, dec = run_cmd("v", vg_s_raw, dst_cap=len(struct_bin), qflags=0)
assert ok and dec == struct_bin

ok, qf_sub, vg_s_sub = run_cmd("V", struct_bin, dst_cap=32768, effort=5, qflags=1)
assert ok and qf_sub == 1
ok, _, dec = run_cmd("v", vg_s_sub, dst_cap=len(struct_bin), qflags=1)
assert ok and dec == struct_bin
assert len(vg_s_sub) < len(vg_s_raw), f"[{ARCH}] SUB_LITERAL did not beat raw on structured RGBA: sub={len(vg_s_sub)} vs raw={len(vg_s_raw)}"

vg_struct = {}
for eff in [1, 5, 9]:
    ok, qf, comp = run_cmd("V", struct_bin, dst_cap=32768, effort=eff, qflags=0)
    assert ok
    ok, _, dec = run_cmd("v", comp, dst_cap=len(struct_bin), qflags=qf)
    assert ok and dec == struct_bin
    vg_struct[eff] = len(comp)

print(f"  [{ARCH}] StructRGBA (16384B): WG={len(wg_struct)}, VG5_raw={len(vg_s_raw)}, VG5_sub={len(vg_s_sub)}, VG(e=1)={vg_struct[1]}, VG(e=5)={vg_struct[5]}, VG(e=9)={vg_struct[9]}")
assert vg_struct[9] <= vg_struct[5] <= len(wg_struct), f"[{ARCH}] struct ratio regression: VG9={vg_struct[9]} VG5={vg_struct[5]} WG={len(wg_struct)}"

# 6. Full 128 KiB quantum (WaterGun + ViceGrip effort 1, 5, 9)
big = make_prose(65536) + make_structured_rgba(65536)
assert len(big) == 131072
ok, _, wg_big = run_cmd("W", big, dst_cap=262144)
assert ok and len(wg_big) < len(big)
ok, _, dec = run_cmd("w", wg_big, dst_cap=len(big))
assert ok and dec == big
for eff in [1, 5, 9]:
    ok, qf, comp = run_cmd("V", big, dst_cap=262144, effort=eff)
    assert ok and len(comp) < len(big)
    ok, _, dec = run_cmd("v", comp, dst_cap=len(big), qflags=qf)
    assert ok and dec == big
print(f"  [{ARCH}] PASS: 128 KiB quantum roundtrip (WG={len(wg_big)}, VG9={len(comp)})")

# 7. Cross-quantum history with persistent rep_ptr (both WG and VG)
q_pair = make_prose(8192) + make_prose(8192)
for tier_id, name in [(0, "WaterGun"), (1, "ViceGrip")]:
    ok, _, dec = run_cmd("X", q_pair[8192:], dst_cap=0, effort=5, qflags=tier_id, hist=q_pair[:8192])
    assert ok and dec == q_pair, f"[{ARCH}] cross-quantum persistent rep_ptr failed for {name}"
print(f"  [{ARCH}] PASS: cross-quantum history + persistent rep_ptr (WG & VG)")

# 8. Large offsets >= 65536 (0xF0..0xFE 1B ext) AND >= 1044480 (0xFF 2B ext!)
# Place unique needle at offset 0 of history, pad with pseudorandom bytes, then repeat needle in quantum!
needle = b"CORPHISH_LARGE_OFFSET_NEEDLE_0123456789_ABCDEFGHIJKLMNOPQRSTUVWXYZ!" * 8
# 8a. Offset ~70,000 (hits 0xF0..0xFE 1-byte offsets_ext!)
rng_pad = bytes([(i * 131 + (i >> 3) * 17 + 5) & 0xFF for i in range(70000 - len(needle))])
hist_70k = needle + rng_pad
q_70k = needle + b"tail_data_pad" * 4
for enc_m, dec_m in [("W", "w"), ("V", "v")]:
    ok, qf, comp = run_cmd(enc_m, q_70k, dst_cap=8192, effort=5, hist=hist_70k)
    assert ok and len(comp) < len(q_70k), f"[{ARCH}] {enc_m} 70K offset encode failed"
    ok, _, dec = run_cmd(dec_m, comp, dst_cap=len(q_70k), qflags=qf, hist=hist_70k)
    assert ok and dec == q_70k, f"[{ARCH}] {dec_m} 70K offset decode mismatch"

# 8b. Hand-crafted stream with offset = 1,060,000 (>= 1,044,480 -> hits 0xFF 2-byte offsets_ext!)
off_big = 1060000
lo_b = off_big & 0xFF
w_big = (off_big >> 8) - 0xFF0
assert w_big >= 0
hist_1m = bytearray(off_big)
hist_1m[0:16] = b"HUGE_1M_OFFSET!!"
# Single token: lit_code=0, off_code=3 (explicit), ml_code=7 (9 + ml_extra=7 => 16 bytes)
big_off_stream = (
    ent_raw(bytes([(0 << 5) | (3 << 3) | 7])) +
    ent_raw(b"") +
    ent_raw(bytes([lo_b])) +
    ent_raw(bytes([0xFF])) +
    bytes([2]) + struct.pack("<H", w_big) +
    ent_raw(b"") +
    ent_raw(bytes([7]))
)
for dec_m in ["w", "v"]:
    ok, _, dec = run_cmd(dec_m, big_off_stream, dst_cap=16, qflags=0, hist=bytes(hist_1m))
    assert ok and dec == b"HUGE_1M_OFFSET!!", f"[{ARCH}] {dec_m} 1M+ offset (0xFF 2B ext) decode failed"
print(f"  [{ARCH}] PASS: large offsets >= 65536 (1B ext) & >= 1044480 (2B ext)")

# 9. Negative / Adversarial Tests
def expect_reject(stream, dst_cap, label, modes=("w", "v"), qf=0):
    for m in modes:
        ok, _, _ = run_cmd(m, stream, dst_cap=dst_cap, qflags=qf)
        assert not ok, f"[{ARCH}] adversarial '{label}' was NOT rejected by {m}!"

# 9a. off == 0
s_off0 = (
    ent_raw(bytes([(1 << 5) | (3 << 3) | 1])) + ent_raw(b"X") +
    ent_raw(bytes([0])) + ent_raw(bytes([0])) + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_off0, 4, "off == 0")

# 9b. off > hist_pos + dst_pos (1 literal emitted, offset = 5 > 1)
s_off_oob = (
    ent_raw(bytes([(1 << 5) | (3 << 3) | 1])) + ent_raw(b"X") +
    ent_raw(bytes([5])) + ent_raw(bytes([0])) + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_off_oob, 4, "off > hist_pos + dst_pos")

# 9c. ml_code == 0 mid-stream (2 tokens, first has ml_code=0)
s_mid_ml0 = (
    ent_raw(bytes([0x20, 0x20])) + ent_raw(b"AB") +
    ent_raw(b"") + ent_raw(b"") + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_mid_ml0, 2, "ml_code == 0 mid-stream")

# 9d. ml_code == 0 with off_code != 0
s_ml0_oc = (
    ent_raw(bytes([(1 << 5) | (1 << 3) | 0])) + ent_raw(b"A") +
    ent_raw(b"") + ent_raw(b"") + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_ml0_oc, 1, "ml_code == 0 with off_code != 0")

# 9e. Excess trailing bytes after 7th sub-stream
expect_reject(one_byte_stream + b"\x00", 1, "trailing garbage byte")

# 9f. Excess unconsumed literal byte
s_excess_lit = (
    ent_raw(bytes([0x20])) + ent_raw(b"AB") +
    ent_raw(b"") + ent_raw(b"") + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_excess_lit, 1, "unconsumed literal byte")

# 9g. Truncated sub-stream
expect_reject(one_byte_stream[:-1], 1, "truncated sub-stream")

# 9h. dst_cap too small / mismatch
expect_reject(one_byte_stream, 2, "dst_cap mismatch (too large)")
s_2b = (
    ent_raw(bytes([0x40])) + ent_raw(b"AB") +
    ent_raw(b"") + ent_raw(b"") + bytes([0]) +
    ent_raw(b"") + ent_raw(b"")
)
expect_reject(s_2b, 1, "dst_cap too small")

# 9i. WaterGun rejects ENT_RANS4 (mode 3) sub-stream
s_rans_in_wg = bytes([3, 4, 1, 0]) + ent_raw(b"") * 6
expect_reject(s_rans_in_wg, 4, "WaterGun rejects ENT_RANS4", modes=("w",))

# 9j. ViceGrip rejects reserved qflags bits
expect_reject(one_byte_stream, 1, "ViceGrip reserved qflags", modes=("v",), qf=2)

print(f"  [{ARCH}] PASS: all 10 adversarial/negative checks rejected cleanly!")
PYEOF

echo "--- Running on x86_64 (native) ---"
python3 "$TMP/run_matrix.py" "$TMP/harness_x64" "x86_64"

echo "--- Running on AArch64 (QEMU) ---"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	python3 "$TMP/run_matrix.py" "$TMP/harness_a64" "aapcs64" qemu-aarch64
elif command -v qemu-aarch64-static >/dev/null 2>&1; then
	python3 "$TMP/run_matrix.py" "$TMP/harness_a64" "aapcs64" qemu-aarch64-static
else
	echo "FAIL: qemu-aarch64 not found for dual-arch test"
	exit 1
fi

echo "ALL CORPHISH MID-TIER (WATERGUN & VICEGRIP) TESTS PASSED!"
