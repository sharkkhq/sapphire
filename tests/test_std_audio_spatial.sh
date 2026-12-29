#!/usr/bin/env bash
# tests/test_std_audio_spatial.sh — Milestone 3: Spatial Audio, VBAP, FOA Ambisonics & Binaural Suite
# Module: std/audio/spatial.hydro
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_audio_spatial.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_audio_spatial.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"

echo "=== 1. Zero-Byte Import & Layer 1 Purity Across All 6 ABIs ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

for m in std/audio/spatial.hydro; do
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
		echo "FAIL: $m contains syscall/svc/sys_trap"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -q 'abi\.s5'; then
		echo "FAIL: $m touches abi.s5 (violates pin-safety)"
		exit 1
	fi
	if grep -vE '^[[:space:]]*//' "$m" | grep -qE 'import[[:space:]]+".*os/|import[[:space:]]+".*abi/'; then
		echo "FAIL: Layer 1 module $m has OS/ABI import"
		exit 1
	fi
done
echo "PASS: 0-byte import across all 6 ABIs; Layer 1 purity & pin-safety verified."

echo "=== 2. Direct 6-ABI --check-unemitted --std-pin --pin-safe --lint --fmt Proofs ==="
out=$("$SAPPHIRE" check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt std/audio/spatial.hydro 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 6 ]; then
	printf '%s\n' "$out"
	echo "FAIL: 6-ABI check failed on std/audio/spatial.hydro"
	exit 1
fi
echo "PASS: std/audio/spatial.hydro PROVEN with 0 findings across all 6 ABIs!"

if [ -x "$HYDRO" ]; then
	echo "=== 3. Hydro FFI Surface Check ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa

region text
export function check_spatial_core(
	lst: *spa.Listener3D,
	fwd: *f32,
	up: *f32,
	src: *spa.Source3D,
	lay: *spa.SpeakerLayout,
	spk: *spa.SpeakerDesc
): i32
	local e0: i32 = spa.listener_init(lst)
	local e1: i32 = spa.listener_set_basis(lst, fwd, up)
	local e2: i32 = spa.source_init(src)
	local e3: i32 = spa.layout_init_preset(lay, spk, 12, 7)
	return e0 + e1 + e2 + e3
end

export function check_spatial_compute(
	lst: *spa.Listener3D,
	src: *spa.Source3D,
	out: *spa.SpatialResult
): i32
	return spa.compute(lst, src, 1, out)
end

export function check_spatial_foa(
	lay: *spa.SpeakerLayout,
	dir: *f32,
	gains: *f32,
	mat: *f32
): i32
	local e0: i32 = spa.vbap_gains(lay, dir, 0, gains)
	local e1: i32 = spa.foa_encode_gains(dir, 0, gains)
	local e2: i32 = spa.foa_rotate_f32(gains, 4, mat)
	return e0 + e1 + e2
end

export function check_spatial_decode(lay: *spa.SpeakerLayout, gains: *f32): i32
	return spa.foa_decode_layout_f32(gains, gains, 4, lay)
end

export function check_spatial_lpf(lpf: *spa.OnePoleLpf, buf: *f32): i32
	local e0: i32 = spa.lpf_init(lpf, 48000, 0x445B8000)
	local e1: i32 = spa.lpf_set_cutoff(lpf, 0x445B8000)
	local e2: i32 = spa.lpf_process_f32(lpf, buf, 16)
	return e0 + e1 + e2
end

export function check_spatial_binaural(bin: *spa.BinauralFoa, delay: *f32, gains: *f32, stereo: *f32): i32
	local q: u32 = spa.binaural_query_floats(48000)
	local e0: i32 = spa.binaural_init(bin, delay, q, 48000)
	local e1: i32 = spa.binaural_process_foa_f32(bin, gains, stereo, 4)
	return e0 + e1
end
end
EOF
	hydro_out=$("$HYDRO" check "$TMP/check_hydro.hydro" 2>&1 || true)
	if ! printf '%s\n' "$hydro_out" | grep -q '^ok'; then
		echo "$hydro_out"
		echo "FAIL: ./hydro check failed"
		exit 1
	fi
	echo "PASS: ./hydro check verified all 15 public spatial FFI functions!"
fi

echo "=== 4. Generate Input Vectors & Build Dual-Arch Runtime Verification ==="
python3 - "$TMP" <<'PY'
import os, sys, struct, math

tmp = sys.argv[1]
def wf(name, vals):
    open(os.path.join(tmp, name), "wb").write(struct.pack(f"<{len(vals)}f", *vals))

# Listener basis inputs (6 cases)
basis_fwd = [
    (0.0, 0.0, 1.0),                     # unused placeholder for case 0 (listener_init default)
    (0.0, 1.0, 0.0),                     # 90 deg pitch up
    (0.0, 0.0, -1.0),                    # 90 deg roll
    (0.0, 1.0, 0.0),                     # collinear fwd == up
    (0.0, 0.0, 0.0),                     # zero fwd
    (float("nan"), 0.0, -1.0),           # NaN/Inf sanitization
]
basis_up = [
    (0.0, 1.0, 0.0),
    (0.0, 0.0, 1.0),
    (1.0, 0.0, 0.0),
    (0.0, 1.0, 0.0),
    (0.0, 1.0, 0.0),
    (0.0, float("inf"), 0.0),
]
wf("basis_fwd.bin", [c for v in basis_fwd for c in v])
wf("basis_up.bin", [c for v in basis_up for c in v])

# VBAP azimuth sweep: -180..180 in 5 deg steps + exact cardinal/wrap vectors (77 total)
sweep = []
for a in range(-180, 181, 5):
    r = math.radians(a)
    sweep.append((math.sin(r), 0.0, math.cos(r)))
sweep += [(0.0, 0.0, -1.0), (-0.0, 0.0, -1.0), (1.0, 0.0, 0.0), (-1.0, 0.0, 0.0)]
assert len(sweep) == 77
wf("sweep_dirs.bin", [c for v in sweep for c in v])

# Elevation tests
s45 = math.sqrt(0.5)
elev714 = [(0.0, 0.0, 1.0), (0.0, s45, s45), (0.0, 1.0, 0.0)]
wf("elev_dirs_714.bin", [c for v in elev714 for c in v])
elev51 = []
az = math.radians(30.0)
for el_deg in (0.0, 30.0, 60.0, 89.0, 90.0):
    el = math.radians(el_deg)
    ce = math.cos(el)
    elev51.append((ce * math.sin(az), math.sin(el), ce * math.cos(az)))
wf("elev_dirs_51.bin", [c for v in elev51 for c in v])

# FOA encode directions: front, right, left, up, back
foa_dirs = [
    (0.0, 0.0, 1.0),
    (1.0, 0.0, 0.0),
    (-1.0, 0.0, 0.0),
    (0.0, 1.0, 0.0),
    (0.0, 0.0, -1.0),
]
wf("foa_dirs.bin", [c for v in foa_dirs for c in v])

# 90 deg yaw rotation matrix on [X,Y,Z]^T: X'=-Y, Y'=X, Z'=Z
mat_yaw = [0.0, -1.0, 0.0,
           1.0,  0.0, 0.0,
           0.0,  0.0, 1.0]
wf("mat_yaw.bin", mat_yaw)
# NaN/Inf sanitization matrix: row0 NaN->0, row1 Inf->0, row2 [0,0,1]
mat_nan = [float("nan"), 0.0, 0.0,
           0.0, float("inf"), 0.0,
           0.0, 0.0, 1.0]
wf("mat_nan.bin", mat_nan)

# LPF input: 200 Hz + 12 kHz @ 48 kHz, 1024 samples
lpf_in = [0.5 * math.sin(2.0 * math.pi * 200.0 * i / 48000.0)
          + 0.5 * math.sin(2.0 * math.pi * 12000.0 * i / 48000.0)
          for i in range(1024)]
wf("lpf_in.f32", lpf_in)

# Binaural 8 kHz front/back FOA tones (256 frames)
front = []
back = []
for i in range(256):
    s = math.sin(2.0 * math.pi * 8000.0 * i / 48000.0)
    front.extend([s, 0.0, 0.0, s])
    back.extend([s, 0.0, 0.0, -s])
wf("foa_front8k.f32", front)
wf("foa_back8k.f32", back)

# Binaural block-size independence signal (128 frames, mixed FOA)
blk = []
for i in range(128):
    t = i / 48000.0
    b = math.sin(2.0 * math.pi * 440.0 * t)
    blk.extend([b, 0.5 * b, 0.25 * math.sin(2.0 * math.pi * 880.0 * t), 0.7 * b])
wf("block_sig.f32", blk)
PY

cat > "$TMP/test_spatial_rt.asm" <<EOF
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/math/f64_bits.hydro" as fb
import "std/audio/types.asm" as at
import "std/audio/spatial.hydro" as spa
import "std/audio/mixer.hydro" as mx
import "std/audio/pcm.hydro" as pcm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_fail:
	do
		sys_trap sys.SYS_EXIT
		ret
	end

_write_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let s_d @ abi.s0, s_l @ abi.s1, s_fd @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_d = a1
			s_l = a2
			a1 = a0
			a0 = sys.AT_FDCWD
			movi @a2, sys.O_WRCREAT
			movi @a3, 0x1A4
			sys_trap sys.SYS_OPENAT
			if r0 <s 0 then
				goto .wf_end
			end
			s_fd = r0
			a0 = s_fd
			a1 = s_d
			a2 = s_l
			sys_trap sys.SYS_WRITE
			a0 = s_fd
			sys_trap sys.SYS_CLOSE
		.wf_end:
		end
		ret
	end

_init_ls:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0, t0 @ abi.t0
		let sv_lst @ abi.s0, sv_src @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			sv_lst = a0
			sv_src = a1
			a0 = sv_lst
			invoke spa.listener_init
			if r0 ~= at.Status.OK then
				a0 = 900
				invoke _fail
			end
			a0 = sv_src
			invoke spa.source_init
			if r0 ~= at.Status.OK then
				a0 = 901
				invoke _fail
			end
			movi @t0, 0x447A0000 // 1000.0f sleep radius
			mem32[sv_src + spa.Source3D.sleep_radius] = t0:32
		end
		ret
	end

_compute_ok:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke spa.compute
			if r0 ~= at.Status.OK then
				a0 = 910
				invoke _fail
			end
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			invoke _test_basis
			invoke _test_compute
			invoke _test_vbap
			invoke _test_foa
			invoke _test_lpf
			invoke _test_binaural
			invoke _test_e2e
			invoke _test_adversarial
			a0 = 0
			invoke _fail
		end
		ret
	end

// ============================================================================
// A. Listener orthonormal basis
// ============================================================================
_test_basis:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			// Negative checks
			a0 = 0
			invoke spa.listener_init
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 100
				invoke _fail
			end
			a0 = 0
			invoke spa.source_init
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 101
				invoke _fail
			end
			a0 = 0
			addr.near @a1, basis_fwd
			addr.near @a2, basis_up
			invoke spa.listener_set_basis
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 102
				invoke _fail
			end

			addr.near @sv0, basis_out
			sv1 = 0
			while sv1 <u 6 do
				// slot = basis_out + i*72
				t0 = sv1
				movi @t1, 72
				t0 *= t1
				sv2 = sv0
				sv2 += t0
				a0 = sv2
				invoke spa.listener_init
				if r0 ~= at.Status.OK then
					a0 = 103
					invoke _fail
				end
				if sv1 ~= 0 then
					t0 = sv1
					movi @t1, 12
					t0 *= t1
					addr.near @a1, basis_fwd
					a1 += t0
					addr.near @a2, basis_up
					a2 += t0
					a0 = sv2
					invoke spa.listener_set_basis
					if r0 ~= at.Status.OK then
						a0 = 104
						invoke _fail
					end
				end
				sv1 += 1
			end
			addr.near @a0, path_basis
			addr.near @a1, basis_out
			movi @a2, 432 // 6 * 72
			invoke _write_file
		end
		ret
	end

// ============================================================================
// B. 3D Spatial compute (25 cases)
// ============================================================================
_test_compute:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0
		frame save abi.lr, abi.s0, locals(lst: spa.Listener3D, src: spa.Source3D), align 16
			addr.near @sv0, compute_out

			// 0: NONE attenuation, distance 4
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000 // 4.0
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000 // 2.0 ref
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000 // 10.0 max
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 1: INVERSE
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.INVERSE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 2: LINEAR
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.LINEAR
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 3: EXPONENTIAL
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.EXPONENTIAL
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 4: ref_dist min clamp (dist 0.5 < ref 2)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x3F000000 // 0.5
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.INVERSE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 5: max_dist clamp (dist 20 > max 10, LINEAR => 0)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41A00000 // 20.0
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.LINEAR
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 6: cone inside inner (1.0)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0xBF800000 // dir (-1,0,0) toward listener
			mem32[stack + frame.src + spa.Source3D.dir_x] = t0:32
			t0 = 0
			mem32[stack + frame.src + spa.Source3D.dir_y] = t0:32
			mem32[stack + frame.src + spa.Source3D.dir_z] = t0:32
			movi @t0, 0x3F4CCCCD // 0.8 inner
			mem32[stack + frame.src + spa.Source3D.inner_cone_cos] = t0:32
			movi @t0, 0x3ECCCCCD // 0.4 outer
			mem32[stack + frame.src + spa.Source3D.outer_cone_cos] = t0:32
			movi @t0, 0x3E4CCCCD // 0.2 outer gain
			mem32[stack + frame.src + spa.Source3D.outer_cone_gain] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 7: cone outside outer (0.2)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x3F800000 // dir (+1,0,0) away
			mem32[stack + frame.src + spa.Source3D.dir_x] = t0:32
			t0 = 0
			mem32[stack + frame.src + spa.Source3D.dir_y] = t0:32
			mem32[stack + frame.src + spa.Source3D.dir_z] = t0:32
			movi @t0, 0x3F4CCCCD
			mem32[stack + frame.src + spa.Source3D.inner_cone_cos] = t0:32
			movi @t0, 0x3ECCCCCD
			mem32[stack + frame.src + spa.Source3D.outer_cone_cos] = t0:32
			movi @t0, 0x3E4CCCCD
			mem32[stack + frame.src + spa.Source3D.outer_cone_gain] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 8: cone halfway interpolation (cos=0.6 -> gain 0.6)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0xBF19999A // dir_x = -0.6
			mem32[stack + frame.src + spa.Source3D.dir_x] = t0:32
			t0 = 0
			mem32[stack + frame.src + spa.Source3D.dir_y] = t0:32
			movi @t0, 0x3F4CCCCD // dir_z = 0.8
			mem32[stack + frame.src + spa.Source3D.dir_z] = t0:32
			movi @t0, 0x3F4CCCCD
			mem32[stack + frame.src + spa.Source3D.inner_cone_cos] = t0:32
			movi @t0, 0x3ECCCCCD
			mem32[stack + frame.src + spa.Source3D.outer_cone_cos] = t0:32
			movi @t0, 0x3E4CCCCD
			mem32[stack + frame.src + spa.Source3D.outer_cone_gain] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 9: approaching source (pitch > 1)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000 // pos_x = 10
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0xC2C80000 // vel_x = -100
			mem32[stack + frame.src + spa.Source3D.vel_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 10: receding source (pitch < 1)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x42C80000 // vel_x = +100
			mem32[stack + frame.src + spa.Source3D.vel_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 11: approaching listener (pitch > 1)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x42C80000 // listener vel_x = +100
			mem32[stack + frame.lst + spa.Listener3D.vel_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 12: perpendicular motion (pitch == 1)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x42C80000
			mem32[stack + frame.src + spa.Source3D.vel_y] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 13: supersonic approaching -> clamp 4.0
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0xC3C80000 // vel_x = -400
			mem32[stack + frame.src + spa.Source3D.vel_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 14: supersonic receding -> clamp 0.25
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x457A0000 // vel_x = +4000
			mem32[stack + frame.src + spa.Source3D.vel_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 15: doppler_factor == 0 -> pitch 1.0
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0xC2C80000
			mem32[stack + frame.src + spa.Source3D.vel_x] = t0:32
			t0 = 0
			mem32[stack + frame.lst + spa.Listener3D.doppler_factor] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 16: pure occlusion 0.5
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x3F000000
			mem32[stack + frame.src + spa.Source3D.occlusion] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 17: pure obstruction 0.5
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x3F000000
			mem32[stack + frame.src + spa.Source3D.obstruction] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 18: pure exclusion 0.5
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x3F000000
			mem32[stack + frame.src + spa.Source3D.exclusion] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 19: air absorption rolls off LPF with distance
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x3D4CCCCD // 0.05
			mem32[stack + frame.src + spa.Source3D.air_absorption] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 20: LFE gain + inverse attenuation + occlusion 0.4
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x40800000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x40000000
			mem32[stack + frame.src + spa.Source3D.ref_dist] = t0:32
			movi @t0, 0x41200000
			mem32[stack + frame.src + spa.Source3D.max_dist] = t0:32
			movi @t0, 0x3ECCCCCD // 0.4 occlusion
			mem32[stack + frame.src + spa.Source3D.occlusion] = t0:32
			movi @t0, 0x3F4CCCCD // 0.8 lfe_send
			mem32[stack + frame.src + spa.Source3D.lfe_send] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.INVERSE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 21-24: sleep hysteresis sequence (same src flags)
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			invoke _init_ls
			movi @t0, 0x41380000 // 11.5 = 1.15 * 10
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			movi @t0, 0x41200000 // radius 10
			mem32[stack + frame.src + spa.Source3D.sleep_radius] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 22: 12.5 = 1.25 * 10 -> sleep
			movi @t0, 0x41480000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 23: 11.5 -> stays asleep (wake threshold 11.0)
			movi @t0, 0x41380000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			// 24: 10.5 = 1.05 * 10 -> wake
			movi @t0, 0x41280000
			mem32[stack + frame.src + spa.Source3D.pos_x] = t0:32
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src
			a2 = at.AttenuationModel.NONE
			a3 = sv0
			invoke _compute_ok
			sv0 += 48

			addr.near @a0, path_compute
			addr.near @a1, compute_out
			movi @a2, 1200 // 25 * 48
			invoke _write_file
		end
		ret
	end

// ============================================================================
// C. VBAP
// ============================================================================
_test_vbap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp_lay: spa.SpeakerLayout), align 16
			// Negative / edge init checks
			addr_stack @a0, frame.tmp_lay
			addr.near @a1, vbap_speakers
			a2 = 0
			a3 = spa.SpeakerPreset.STEREO
			invoke spa.layout_init_preset
			t0 = at.Status.BUFFER
			if r0 ~= t0 then
				a0 = 920
				invoke _fail
			end
			addr_stack @a0, frame.tmp_lay
			addr.near @a1, vbap_speakers
			a2 = 12
			a3 = 8
			invoke spa.layout_init_preset
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 921
				invoke _fail
			end
			a0 = 0
			addr.near @a1, vbap_speakers
			a2 = 12
			a3 = 7
			invoke spa.layout_init_preset
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 922
				invoke _fail
			end

			// Init all 8 preset layouts (12-slot speaker buffers)
			addr.near @sv1, vbap_layouts
			addr.near @sv2, vbap_speakers
			sv3 = 0
			while sv3 <u 8 do
				a0 = sv1
				a1 = sv2
				a2 = 12
				a3 = sv3
				invoke spa.layout_init_preset
				if r0 ~= at.Status.OK then
					a0 = 923
					invoke _fail
				end
				sv1 += 16
				sv2 += 192 // 12 * 16
				sv3 += 1
			end

			// Sweep: p=0..7, spread_i=0..2, dir_i=0..76
			addr.near @sv0, vbap_sweep_out
			sv1 = 0
			while sv1 <u 8 do
				addr.near @t0, vbap_layouts
				t1 = sv1
				t1 <<= 4
				t0 += t1
				sv4 = mem32[t0 + spa.SpeakerLayout.count]

				sv2 = 0
				while sv2 <u 3 do
					sv3 = 0
					while sv3 <u 77 do
						addr.near @a0, vbap_layouts
						t0 = sv1
						t0 <<= 4
						a0 += t0
						addr.near @a1, sweep_dirs
						t0 = sv3
						movi @t1, 12
						t0 *= t1
						a1 += t0
						addr.near @a2, spreads
						t0 = sv2
						t0 <<= 2
						a2 = mem32[a2 + t0]
						a3 = sv0
						invoke spa.vbap_gains
						if r0 ~= at.Status.OK then
							a0 = 924
							invoke _fail
						end
						t0 = sv4
						t0 <<= 2
						sv0 += t0
						sv3 += 1
					end
					sv2 += 1
				end
				sv1 += 1
			end

			// Zero direction vector: all 8 presets x 3 spreads
			addr.near @sv0, vbap_zero_out
			sv1 = 0
			while sv1 <u 8 do
				addr.near @t0, vbap_layouts
				t1 = sv1
				t1 <<= 4
				t0 += t1
				sv4 = mem32[t0 + spa.SpeakerLayout.count]
				sv2 = 0
				while sv2 <u 3 do
					addr.near @a0, vbap_layouts
					t0 = sv1
					t0 <<= 4
					a0 += t0
					addr.near @a1, vec_zero
					addr.near @a2, spreads
					t0 = sv2
					t0 <<= 2
					a2 = mem32[a2 + t0]
					a3 = sv0
					invoke spa.vbap_gains
					if r0 ~= at.Status.OK then
						a0 = 925
						invoke _fail
					end
					t0 = sv4
					t0 <<= 2
					sv0 += t0
					sv2 += 1
				end
				sv1 += 1
			end

			// Elevation blending on ATMOS_7_1_4 (3 dirs)
			addr.near @sv0, vbap_elev714_out
			sv1 = 0
			while sv1 <u 3 do
				addr.near @a0, vbap_layouts
				a0 += 112 // 7 * 16
				addr.near @a1, elev_dirs_714
				t0 = sv1
				movi @t1, 12
				t0 *= t1
				a1 += t0
				a2 = 0 // spread 0
				a3 = sv0
				invoke spa.vbap_gains
				if r0 ~= at.Status.OK then
					a0 = 926
					invoke _fail
				end
				sv0 += 48 // 12 * 4
				sv1 += 1
			end

			// Zenith off-plane spread on SURROUND_5_1 (5 dirs)
			addr.near @sv0, vbap_elev51_out
			sv1 = 0
			while sv1 <u 5 do
				addr.near @a0, vbap_layouts
				a0 += 48 // 3 * 16
				addr.near @a1, elev_dirs_51
				t0 = sv1
				movi @t1, 12
				t0 *= t1
				a1 += t0
				a2 = 0
				a3 = sv0
				invoke spa.vbap_gains
				if r0 ~= at.Status.OK then
					a0 = 927
					invoke _fail
				end
				sv0 += 24 // 6 * 4
				sv1 += 1
			end

			addr.near @a0, path_vbap_sweep
			addr.near @a1, vbap_sweep_out
			movi @a2, 47124 // 77 * 3 * 51 * 4
			invoke _write_file
			addr.near @a0, path_vbap_zero
			addr.near @a1, vbap_zero_out
			movi @a2, 4896 // 8 * 3 * 51 * 4
			invoke _write_file
			addr.near @a0, path_vbap_elev714
			addr.near @a1, vbap_elev714_out
			movi @a2, 144 // 3 * 12 * 4
			invoke _write_file
			addr.near @a0, path_vbap_elev51
			addr.near @a1, vbap_elev51_out
			movi @a2, 120 // 5 * 6 * 4
			invoke _write_file
		end
		ret
	end

// ============================================================================
// D. FOA Encode / Rotate / Decode
// ============================================================================
_test_foa:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(lay: spa.SpeakerLayout), align 16
			// Encode: 5 dirs x 3 spreads
			addr.near @sv0, foa_enc_out
			sv1 = 0
			while sv1 <u 5 do
				sv2 = 0
				while sv2 <u 3 do
					addr.near @a0, foa_dirs
					t0 = sv1
					movi @t1, 12
					t0 *= t1
					a0 += t0
					addr.near @a1, spreads
					t0 = sv2
					t0 <<= 2
					a1 = mem32[a1 + t0]
					a2 = sv0
					invoke spa.foa_encode_gains
					if r0 ~= at.Status.OK then
						a0 = 940
						invoke _fail
					end
					sv0 += 16
					sv2 += 1
				end
				sv1 += 1
			end

			// Rotate normal: frame0 front [1,0,0,1], frame1 [0.5,0.25,-0.125,0.75]
			addr.near @t0, rot_buf
			movi @t1, 0x3F800000
			mem32[t0 + 0] = t1:32
			t1 = 0
			mem32[t0 + 4] = t1:32
			mem32[t0 + 8] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + 12] = t1:32
			movi @t1, 0x3F000000
			mem32[t0 + 16] = t1:32
			movi @t1, 0x3E800000
			mem32[t0 + 20] = t1:32
			movi @t1, 0xBE000000
			mem32[t0 + 24] = t1:32
			movi @t1, 0x3F400000
			mem32[t0 + 28] = t1:32
			addr.near @a0, rot_buf
			a1 = 2
			addr.near @a2, mat_yaw
			invoke spa.foa_rotate_f32
			if r0 ~= at.Status.OK then
				a0 = 941
				invoke _fail
			end
			addr.near @a0, path_foa_rot
			addr.near @a1, rot_buf
			movi @a2, 32
			invoke _write_file

			// Rotate with NaN/Inf matrix
			addr.near @t0, rot_buf
			movi @t1, 0x3F800000 // W=1
			mem32[t0 + 0] = t1:32
			movi @t1, 0x3E800000 // Y=0.25
			mem32[t0 + 4] = t1:32
			movi @t1, 0xBE000000 // Z=-0.125
			mem32[t0 + 8] = t1:32
			movi @t1, 0x3F400000 // X=0.75
			mem32[t0 + 12] = t1:32
			addr.near @a0, rot_buf
			a1 = 1
			addr.near @a2, mat_nan
			invoke spa.foa_rotate_f32
			if r0 ~= at.Status.OK then
				a0 = 942
				invoke _fail
			end
			addr.near @a0, path_foa_rot_nan
			addr.near @a1, rot_buf
			movi @a2, 16
			invoke _write_file

			// Decode source: 2 frames, frame0 front [1,0,0,1], frame1 left [1,1,0,0]
			addr.near @t0, dec_src
			movi @t1, 0x3F800000
			mem32[t0 + 0] = t1:32
			t1 = 0
			mem32[t0 + 4] = t1:32
			mem32[t0 + 8] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + 12] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + 16] = t1:32
			mem32[t0 + 20] = t1:32
			t1 = 0
			mem32[t0 + 24] = t1:32
			mem32[t0 + 28] = t1:32

			// Decode to SURROUND_5_1
			addr_stack @a0, frame.lay
			addr.near @a1, foa_speakers
			a2 = 12
			a3 = spa.SpeakerPreset.SURROUND_5_1
			invoke spa.layout_init_preset
			if r0 ~= at.Status.OK then
				a0 = 943
				invoke _fail
			end
			addr.near @a0, dec_src
			addr.near @a1, foa_dec51_out
			a2 = 2
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			if r0 ~= at.Status.OK then
				a0 = 944
				invoke _fail
			end
			addr.near @a0, path_foa_dec51
			addr.near @a1, foa_dec51_out
			movi @a2, 48 // 2 * 6 * 4
			invoke _write_file

			// Decode to ATMOS_7_1_4
			addr_stack @a0, frame.lay
			addr.near @a1, foa_speakers
			a2 = 12
			a3 = spa.SpeakerPreset.ATMOS_7_1_4
			invoke spa.layout_init_preset
			if r0 ~= at.Status.OK then
				a0 = 945
				invoke _fail
			end
			addr.near @a0, dec_src
			addr.near @a1, foa_dec714_out
			a2 = 2
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			if r0 ~= at.Status.OK then
				a0 = 946
				invoke _fail
			end
			addr.near @a0, path_foa_dec714
			addr.near @a1, foa_dec714_out
			movi @a2, 96 // 2 * 12 * 4
			invoke _write_file

			addr.near @a0, path_foa_enc
			addr.near @a1, foa_enc_out
			movi @a2, 240
			invoke _write_file
		end
		ret
	end

// ============================================================================
// E. Per-Voice 1-Pole LPF
// ============================================================================
_test_lpf:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(lpf1: spa.OnePoleLpf, lpf2: spa.OnePoleLpf), align 16
			// Negative checks
			a0 = 0
			movi @a1, 48000
			movi @a2, 0x44480000
			invoke spa.lpf_init
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 950
				invoke _fail
			end
			addr_stack @a0, frame.lpf1
			a1 = 0
			movi @a2, 0x44480000
			invoke spa.lpf_init
			t0 = at.Status.INVALID
			if r0 ~= t0 then
				a0 = 951
				invoke _fail
			end

			// lpf1: init at 20000 Hz then set_cutoff 800 Hz (tests set_cutoff path)
			addr_stack @a0, frame.lpf1
			movi @a1, 48000
			movi @a2, 0x469C4000 // 20000.0f
			invoke spa.lpf_init
			if r0 ~= at.Status.OK then
				a0 = 952
				invoke _fail
			end
			addr_stack @a0, frame.lpf1
			movi @a1, 0x44480000 // 800.0f
			invoke spa.lpf_set_cutoff
			if r0 ~= at.Status.OK then
				a0 = 953
				invoke _fail
			end
			// lpf2: direct init at 800 Hz; alphas must match bit-for-bit
			addr_stack @a0, frame.lpf2
			movi @a1, 48000
			movi @a2, 0x44480000
			invoke spa.lpf_init
			if r0 ~= at.Status.OK then
				a0 = 954
				invoke _fail
			end
			t0 = mem32[stack + frame.lpf1 + spa.OnePoleLpf.alpha_f32]
			t1 = mem32[stack + frame.lpf2 + spa.OnePoleLpf.alpha_f32]
			if t0:32 ~= t1:32 then
				a0 = 955
				invoke _fail
			end

			// Copy input from rodata to writable bss
			addr.near @sv0, lpf_in_vec
			addr.near @sv1, lpf_work
			t0 = 0
			while t0 <u 1024 do
				t1 = mem32[sv0]
				mem32[sv1] = t1:32
				sv0 += 4
				sv1 += 4
				t0 += 1
			end
			addr_stack @a0, frame.lpf1
			addr.near @a1, lpf_work
			movi @a2, 1024
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 956
				invoke _fail
			end
			addr.near @a0, path_lpf_out
			addr.near @a1, lpf_work
			movi @a2, 4096
			invoke _write_file

			// Denormal flush: impulse + 640 zeros; state must flush to exact +0.0 bits
			addr.near @sv1, lpf_dn_buf
			t0 = 0
			while t0 <u 641 do
				t1 = 0
				mem32[sv1] = t1:32
				sv1 += 4
				t0 += 1
			end
			addr.near @t0, lpf_dn_buf
			movi @t1, 0x3F800000
			mem32[t0] = t1:32
			addr_stack @a0, frame.lpf2
			movi @a1, 48000
			movi @a2, 0x44480000
			invoke spa.lpf_init
			addr_stack @a0, frame.lpf2
			addr.near @a1, lpf_dn_buf
			movi @a2, 641
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 957
				invoke _fail
			end
			t0 = mem32[stack + frame.lpf2 + spa.OnePoleLpf.z1_f32]
			if t0:32 ~= 0 then
				a0 = 958
				invoke _fail
			end
			// Write 8 bytes: [z1_bits=0, last_output_bits]
			addr.near @t0, lpf_dn_meta
			t1 = mem32[stack + frame.lpf2 + spa.OnePoleLpf.z1_f32]
			mem32[t0 + 0] = t1:32
			addr.near @t1, lpf_dn_buf
			t1 = mem32[t1 + 2560] // 640 * 4
			mem32[t0 + 4] = t1:32
			addr.near @a0, path_lpf_denorm
			addr.near @a1, lpf_dn_meta
			movi @a2, 8
			invoke _write_file
		end
		ret
	end

// ============================================================================
// F. Binaural FOA Renderer
// ============================================================================
_test_binaural:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(bin: spa.BinauralFoa, enc4: u32[4]), align 16
			// Query + meta
			movi @a0, 48000
			invoke spa.binaural_query_floats
			if r0 ~= 70 then
				a0 = 960
				invoke _fail
			end
			addr.near @t0, binaural_meta
			mem32[t0 + 0] = r0:32
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			if r0 ~= at.Status.OK then
				a0 = 961
				invoke _fail
			end
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.itd_samples]
			if t0 ~= 31 then
				a0 = 962
				invoke _fail
			end
			addr.near @t1, binaural_meta
			mem32[t1 + 4] = t0:32
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.delay_cap]
			mem32[t1 + 8] = t0:32
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.sample_rate]
			mem32[t1 + 12] = t0:32
			addr.near @a0, path_bin_meta
			addr.near @a1, binaural_meta
			movi @a2, 16
			invoke _write_file

			// Hard-left impulse: zero 512 floats, set first FOA frame from encode(-1,0,0)
			addr.near @sv0, foa_imp_buf
			t0 = 0
			while t0 <u 512 do
				t1 = 0
				mem32[sv0] = t1:32
				sv0 += 4
				t0 += 1
			end
			addr.near @a0, foa_dirs
			a0 += 24 // left dir index 2
			a1 = 0
			addr_stack @a2, frame.enc4
			invoke spa.foa_encode_gains
			if r0 ~= at.Status.OK then
				a0 = 963
				invoke _fail
			end
			addr.near @t0, foa_imp_buf
			t1 = mem32[stack + frame.enc4]
			mem32[t0 + 0] = t1:32
			t1 = mem32[stack + frame.enc4 + 4]
			mem32[t0 + 4] = t1:32
			t1 = mem32[stack + frame.enc4 + 8]
			mem32[t0 + 8] = t1:32
			t1 = mem32[stack + frame.enc4 + 12]
			mem32[t0 + 12] = t1:32
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @a0, frame.bin
			addr.near @a1, foa_imp_buf
			addr.near @a2, stereo_out
			a3 = 128
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 964
				invoke _fail
			end
			addr.near @a0, path_bin_left
			addr.near @a1, stereo_out
			movi @a2, 1024
			invoke _write_file

			// Hard-right impulse
			addr.near @a0, foa_dirs
			a0 += 12 // right dir index 1
			a1 = 0
			addr_stack @a2, frame.enc4
			invoke spa.foa_encode_gains
			if r0 ~= at.Status.OK then
				a0 = 965
				invoke _fail
			end
			addr.near @t0, foa_imp_buf
			t1 = mem32[stack + frame.enc4]
			mem32[t0 + 0] = t1:32
			t1 = mem32[stack + frame.enc4 + 4]
			mem32[t0 + 4] = t1:32
			t1 = mem32[stack + frame.enc4 + 8]
			mem32[t0 + 8] = t1:32
			t1 = mem32[stack + frame.enc4 + 12]
			mem32[t0 + 12] = t1:32
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @a0, frame.bin
			addr.near @a1, foa_imp_buf
			addr.near @a2, stereo_out
			a3 = 128
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 966
				invoke _fail
			end
			addr.near @a0, path_bin_right
			addr.near @a1, stereo_out
			movi @a2, 1024
			invoke _write_file

			// 8 kHz front tone
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @a0, frame.bin
			addr.near @a1, foa_front8k
			addr.near @a2, stereo_out
			a3 = 256
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 967
				invoke _fail
			end
			addr.near @a0, path_bin_front
			addr.near @a1, stereo_out
			movi @a2, 2048
			invoke _write_file

			// 8 kHz back tone
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @a0, frame.bin
			addr.near @a1, foa_back8k
			addr.near @a2, stereo_out
			a3 = 256
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 968
				invoke _fail
			end
			addr.near @a0, path_bin_back
			addr.near @a1, stereo_out
			movi @a2, 2048
			invoke _write_file

			// Block-size independence: 128 in one call
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @a0, frame.bin
			addr.near @a1, block_sig
			addr.near @a2, stereo_out
			a3 = 128
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 969
				invoke _fail
			end
			addr.near @a0, path_bin_whole
			addr.near @a1, stereo_out
			movi @a2, 1024
			invoke _write_file

			// Same 128 frames in chunks 1 + 7 + 19 + 101
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr.near @sv1, block_sig
			addr.near @sv2, stereo_out
			sv3 = 0
			while sv3 <u 4 do
				addr.near @t0, chunk_sizes
				t1 = sv3
				t1 <<= 2
				t0 += t1
				sv0 = mem32[t0]
				addr_stack @a0, frame.bin
				a1 = sv1
				a2 = sv2
				a3 = sv0
				invoke spa.binaural_process_foa_f32
				if r0 ~= at.Status.OK then
					a0 = 970
					invoke _fail
				end
				t0 = sv0
				t0 <<= 4
				sv1 += t0
				t0 = sv0
				t0 <<= 3
				sv2 += t0
				sv3 += 1
			end
			addr.near @a0, path_bin_chunks
			addr.near @a1, stereo_out
			movi @a2, 1024
			invoke _write_file
		end
		ret
	end

// ============================================================================
// G. E2E Spatial Mixer Scene (ATMOS_7_1_4 + FOA Binaural)
// ============================================================================
_test_e2e:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(lst: spa.Listener3D, src0: spa.Source3D, src1: spa.Source3D, res0: spa.SpatialResult, res1: spa.SpatialResult, lay: spa.SpeakerLayout, mcfg: at.MixerConfig, mixer: at.Mixer, pdesc: at.PlayPcmDesc, bin: spa.BinauralFoa), align 16
			// Listener + 2 sources
			addr_stack @a0, frame.lst
			invoke spa.listener_init
			if r0 ~= at.Status.OK then
				a0 = 980
				invoke _fail
			end
			addr_stack @a0, frame.src0
			invoke spa.source_init
			addr_stack @a0, frame.src1
			invoke spa.source_init
			// src0 world pos (1, 0, -1), occlusion 0.25
			addr_stack @t0, frame.src0
			movi @t1, 0x3F800000
			mem32[t0 + spa.Source3D.pos_x] = t1:32
			t1 = 0
			mem32[t0 + spa.Source3D.pos_y] = t1:32
			movi @t1, 0xBF800000
			mem32[t0 + spa.Source3D.pos_z] = t1:32
			movi @t1, 0x3E800000 // 0.25 occlusion
			mem32[t0 + spa.Source3D.occlusion] = t1:32
			movi @t1, 0x447A0000 // 1000 sleep radius
			mem32[t0 + spa.Source3D.sleep_radius] = t1:32
			// src1 world pos (-1, 1, 0)
			addr_stack @t0, frame.src1
			movi @t1, 0xBF800000
			mem32[t0 + spa.Source3D.pos_x] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + spa.Source3D.pos_y] = t1:32
			t1 = 0
			mem32[t0 + spa.Source3D.pos_z] = t1:32
			movi @t1, 0x447A0000
			mem32[t0 + spa.Source3D.sleep_radius] = t1:32

			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src0
			a2 = at.AttenuationModel.INVERSE
			addr_stack @a3, frame.res0
			invoke spa.compute
			if r0 ~= at.Status.OK then
				a0 = 981
				invoke _fail
			end
			addr_stack @a0, frame.lst
			addr_stack @a1, frame.src1
			a2 = at.AttenuationModel.INVERSE
			addr_stack @a3, frame.res1
			invoke spa.compute
			if r0 ~= at.Status.OK then
				a0 = 982
				invoke _fail
			end

			// Layout ATMOS_7_1_4
			addr_stack @a0, frame.lay
			addr.near @a1, e2e_spk_buf
			a2 = 12
			a3 = spa.SpeakerPreset.ATMOS_7_1_4
			invoke spa.layout_init_preset
			if r0 ~= at.Status.OK then
				a0 = 983
				invoke _fail
			end

			// VBAP gains per voice
			addr_stack @a0, frame.lay
			addr_stack @a1, frame.res0 // dir_x at offset 0
			a2 = 0
			addr.near @a3, e2e_gains0_12
			invoke spa.vbap_gains
			if r0 ~= at.Status.OK then
				a0 = 984
				invoke _fail
			end
			addr_stack @a0, frame.lay
			addr_stack @a1, frame.res1
			a2 = 0
			addr.near @a3, e2e_gains1_12
			invoke spa.vbap_gains
			if r0 ~= at.Status.OK then
				a0 = 985
				invoke _fail
			end

			// FOA encode per voice
			addr_stack @a0, frame.res0
			a1 = 0
			addr.near @a2, e2e_foa0_4
			invoke spa.foa_encode_gains
			if r0 ~= at.Status.OK then
				a0 = 986
				invoke _fail
			end
			addr_stack @a0, frame.res1
			a1 = 0
			addr.near @a2, e2e_foa1_4
			invoke spa.foa_encode_gains
			if r0 ~= at.Status.OK then
				a0 = 987
				invoke _fail
			end

			// PCM buffers: voice0 = all 1.0, voice1 = all 0.5
			addr.near @sv0, e2e_pcm0
			addr.near @sv1, e2e_pcm1
			t0 = 0
			while t0 <u 16 do
				movi @t1, 0x3F800000
				mem32[sv0] = t1:32
				movi @t1, 0x3F000000
				mem32[sv1] = t1:32
				sv0 += 4
				sv1 += 4
				t0 += 1
			end

			// ---- 12-channel ATMOS_7_1_4 mixer ----
			addr_stack @t0, frame.mcfg
			movi @t1, 48000
			mem32[t0 + at.MixerConfig.sample_rate] = t1:32
			movi @t1, 12
			mem32[t0 + at.MixerConfig.channels] = t1:32
			movi @t1, 4
			mem32[t0 + at.MixerConfig.voice_cap] = t1:32
			movi @t1, 2
			mem32[t0 + at.MixerConfig.bus_cap] = t1:32
			addr.near @t1, e2e_mx_voices
			mem64[t0 + at.MixerConfig.voices] = t1
			addr.near @t1, e2e_mx_buses
			mem64[t0 + at.MixerConfig.buses] = t1
			addr.near @t1, e2e_mx_work
			mem64[t0 + at.MixerConfig.work_buf] = t1
			movi @t1, 576 // (2+1) * 12 * 16
			mem64[t0 + at.MixerConfig.work_floats] = t1
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 988
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags

			// pdesc common fields
			addr_stack @t0, frame.pdesc
			addr.near @t1, e2e_pcm0
			mem64[t0 + at.PlayPcmDesc.data] = t1
			movi @t1, 16
			mem64[t0 + at.PlayPcmDesc.frames] = t1
			movi @t1, 48000
			mem32[t0 + at.PlayPcmDesc.sample_rate] = t1:32
			movi @t1, 1
			mem32[t0 + at.PlayPcmDesc.channels] = t1:32
			t1 = at.SampleFormat.F32
			mem32[t0 + at.PlayPcmDesc.format] = t1:32
			t1 = 0
			mem32[t0 + at.PlayPcmDesc.bus_id] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + at.PlayPcmDesc.gain_f32] = t1:32
			t1 = 0
			mem32[t0 + at.PlayPcmDesc.pan_f32] = t1:32
			movi @t1, 0x3F800000
			mem32[t0 + at.PlayPcmDesc.pitch_f32] = t1:32
			t1 = 0
			mem32[t0 + at.PlayPcmDesc.loop_count] = t1:32
			mem64[t0 + at.PlayPcmDesc.loop_start] = t1
			mem64[t0 + at.PlayPcmDesc.loop_end] = t1
			mem64[t0 + at.PlayPcmDesc.resampler] = t1

			// Voice 0
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 == 0 then
				a0 = 989
				invoke _fail
			end
			sv0 = r0
			t0 = mem32[stack + frame.res0 + spa.SpatialResult.dry_gain]
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = t0
			a3 = 0
			invoke mx.voice_set_gain
			if r0 ~= at.Status.OK then
				a0 = 990
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv0
			addr.near @a2, e2e_gains0_12
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 991
				invoke _fail
			end

			// Voice 1
			addr_stack @t0, frame.pdesc
			addr.near @t1, e2e_pcm1
			mem64[t0 + at.PlayPcmDesc.data] = t1
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 == 0 then
				a0 = 992
				invoke _fail
			end
			sv1 = r0
			t0 = mem32[stack + frame.res1 + spa.SpatialResult.dry_gain]
			addr_stack @a0, frame.mixer
			a1 = sv1
			a2 = t0
			a3 = 0
			invoke mx.voice_set_gain
			if r0 ~= at.Status.OK then
				a0 = 993
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv1
			addr.near @a2, e2e_gains1_12
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 994
				invoke _fail
			end

			addr_stack @a0, frame.mixer
			addr.near @a1, e2e_out714
			a2 = 16
			invoke mx.render_f32
			if r0 ~= 16 then
				a0 = 995
				invoke _fail
			end
			addr.near @a0, path_e2e_714
			addr.near @a1, e2e_out714
			movi @a2, 768 // 16 * 12 * 4
			invoke _write_file

			// ---- 4-channel FOA mixer -> binaural ----
			addr_stack @t0, frame.mcfg
			movi @t1, 4
			mem32[t0 + at.MixerConfig.channels] = t1:32
			movi @t1, 192 // (2+1) * 4 * 16
			mem64[t0 + at.MixerConfig.work_floats] = t1
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.mcfg
			invoke mx.init
			if r0 ~= at.Status.OK then
				a0 = 996
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = 0
			a2 = 0
			invoke mx.set_master_flags

			addr_stack @t0, frame.pdesc
			addr.near @t1, e2e_pcm0
			mem64[t0 + at.PlayPcmDesc.data] = t1
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 == 0 then
				a0 = 997
				invoke _fail
			end
			sv0 = r0
			t0 = mem32[stack + frame.res0 + spa.SpatialResult.dry_gain]
			addr_stack @a0, frame.mixer
			a1 = sv0
			a2 = t0
			a3 = 0
			invoke mx.voice_set_gain
			if r0 ~= at.Status.OK then
				a0 = 998
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv0
			addr.near @a2, e2e_foa0_4
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 999
				invoke _fail
			end

			addr_stack @t0, frame.pdesc
			addr.near @t1, e2e_pcm1
			mem64[t0 + at.PlayPcmDesc.data] = t1
			addr_stack @a0, frame.mixer
			addr_stack @a1, frame.pdesc
			invoke mx.play_pcm
			if r0 == 0 then
				a0 = 1000
				invoke _fail
			end
			sv1 = r0
			t0 = mem32[stack + frame.res1 + spa.SpatialResult.dry_gain]
			addr_stack @a0, frame.mixer
			a1 = sv1
			a2 = t0
			a3 = 0
			invoke mx.voice_set_gain
			if r0 ~= at.Status.OK then
				a0 = 1001
				invoke _fail
			end
			addr_stack @a0, frame.mixer
			a1 = sv1
			addr.near @a2, e2e_foa1_4
			a3 = 0
			invoke mx.voice_set_channel_gains
			if r0 ~= at.Status.OK then
				a0 = 1002
				invoke _fail
			end

			addr_stack @a0, frame.mixer
			addr.near @a1, e2e_foa_bus
			a2 = 16
			invoke mx.render_f32
			if r0 ~= 16 then
				a0 = 1003
				invoke _fail
			end
			addr.near @a0, path_e2e_foa_bus
			addr.near @a1, e2e_foa_bus
			movi @a2, 256
			invoke _write_file

			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			if r0 ~= at.Status.OK then
				a0 = 1004
				invoke _fail
			end
			addr_stack @a0, frame.bin
			addr.near @a1, e2e_foa_bus
			addr.near @a2, e2e_stereo
			a3 = 16
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 1005
				invoke _fail
			end
			addr.near @a0, path_e2e_binaural
			addr.near @a1, e2e_stereo
			movi @a2, 128
			invoke _write_file
		end
		ret
	end

// ============================================================================
// H. Adversarial Regression Tests (NaN/Inf state latching & in-place aliasing)
// ============================================================================
_test_adversarial:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(lpf: spa.OnePoleLpf, bin: spa.BinauralFoa, lay: spa.SpeakerLayout, spks: u8[192], buf_a: u8[64], buf_b: u8[64], foa_in: u8[128], st_out: u8[64]), align 16
			// 1. lpf_process_f32 NaN / +Inf / -Inf injection -> must recover finite in SAME call & NEXT call
			addr_stack @a0, frame.lpf
			movi @a1, 48000
			movi @a2, 0x447A0000 // 1000.0 Hz
			invoke spa.lpf_init
			if r0 ~= at.Status.OK then
				a0 = 1101
				invoke _fail
			end
			addr_stack @sv0, frame.buf_a
			movi @t0, 0x7FC00000 // NaN
			mem32[sv0 + 0] = t0:32
			movi @t0, 0x7F800000 // +Inf
			mem32[sv0 + 4] = t0:32
			movi @t0, 0xFF800000 // -Inf
			mem32[sv0 + 8] = t0:32
			movi @t0, 0x3F800000 // 1.0f
			mem32[sv0 + 12] = t0:32
			mem32[sv0 + 16] = t0:32
			mem32[sv0 + 20] = t0:32
			addr_stack @a0, frame.lpf
			a1 = sv0
			a2 = 6
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 1102
				invoke _fail
			end
			// Every output sample and z1 must be finite, and sample 5 must be strictly > 0
			sv1 = 0
			movi @a3, 0x7F800000
			while sv1 <u 24 do
				t0 = mem32[sv0 + sv1]
				t0 &= 0x7FFFFFFF
				if t0 >=u a3 then
					a0 = 1103
					invoke _fail
				end
				sv1 += 4
			end
			t0 = mem32[sv0 + 20]
			if t0 == 0 then
				a0 = 1104
				invoke _fail
			end
			// Second call with finite 1.0f must stay finite & > 0
			movi @t0, 0x3F800000
			mem32[sv0 + 0] = t0:32
			addr_stack @a0, frame.lpf
			a1 = sv0
			a2 = 1
			invoke spa.lpf_process_f32
			t0 = mem32[sv0 + 0]
			t1 = t0
			t1 &= 0x7FFFFFFF
			movi @a3, 0x7F800000
			if t1 >=u a3 then
				a0 = 1105
				invoke _fail
			end
			if t0 == 0 then
				a0 = 1106
				invoke _fail
			end

			// 2. binaural_process_foa_f32 NaN / Inf frame followed by finite left impulse -> no NaN latch
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			addr_stack @sv0, frame.foa_in
			// Frame 0: NaN, +Inf, -Inf, NaN
			movi @t0, 0x7FC00000
			mem32[sv0 + 0] = t0:32
			movi @t0, 0x7F800000
			mem32[sv0 + 4] = t0:32
			movi @t0, 0xFF800000
			mem32[sv0 + 8] = t0:32
			movi @t0, 0x7FC00000
			mem32[sv0 + 12] = t0:32
			// Frame 1: finite hard-left (W=1, Y=1, Z=0, X=0); Frames 2..7: 0
			movi @t0, 0x3F800000
			mem32[sv0 + 16] = t0:32
			mem32[sv0 + 20] = t0:32
			t0 = 0
			sv1 = 24
			while sv1 <u 128 do
				mem32[sv0 + sv1] = t0:32
				sv1 += 4
			end
			addr_stack @a0, frame.bin
			a1 = sv0
			addr_stack @a2, frame.st_out
			a3 = 8
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 1107
				invoke _fail
			end
			addr_stack @sv0, frame.st_out
			sv1 = 0
			movi @a3, 0x7F800000
			while sv1 <u 64 do
				t0 = mem32[sv0 + sv1]
				t0 &= 0x7FFFFFFF
				if t0 >=u a3 then
					a0 = 1108
					invoke _fail
				end
				sv1 += 4
			end
			// Frame 1 L output must be strictly non-zero finite
			t0 = mem32[sv0 + 8]
			if t0 == 0 then
				a0 = 1109
				invoke _fail
			end

			// 3. vbap_gains in-place aliasing: dir_xyz == out_gains on SURROUND_5_1
			addr_stack @a0, frame.lay
			addr_stack @a1, frame.spks
			a2 = 12
			a3 = spa.SpeakerPreset.SURROUND_5_1
			invoke spa.layout_init_preset
			// Put direction (+0.5, 0.0, +0.8660254) = FR (+30 deg) in both buf_a and buf_b
			addr_stack @sv0, frame.buf_a
			addr_stack @sv1, frame.buf_b
			movi @t0, 0x3F000000
			mem32[sv0 + 0] = t0:32
			mem32[sv1 + 0] = t0:32
			t0 = 0
			mem32[sv0 + 4] = t0:32
			mem32[sv1 + 4] = t0:32
			movi @t0, 0x3F5DB3D7
			mem32[sv0 + 8] = t0:32
			mem32[sv1 + 8] = t0:32
			// Reference non-aliased: dir=buf_b -> out=st_out
			addr_stack @a0, frame.lay
			a1 = sv1
			a2 = 0
			addr_stack @a3, frame.st_out
			invoke spa.vbap_gains
			// Aliased: dir=buf_a -> out=buf_a
			addr_stack @a0, frame.lay
			a1 = sv0
			a2 = 0
			a3 = sv0
			invoke spa.vbap_gains
			// Must match bit-for-bit across all 6 speakers
			addr_stack @sv1, frame.st_out
			a0 = 0
			while a0 <u 24 do
				t0 = mem32[sv0 + a0]
				t1 = mem32[sv1 + a0]
				if t0:32 ~= t1:32 then
					a0 = 1110
					invoke _fail
				end
				a0 += 4
			end

			// 4. foa_decode_layout_f32 in-place aliasing: src_wxyz == dst_out on QUAD (4ch)
			addr_stack @a0, frame.lay
			addr_stack @a1, frame.spks
			a2 = 12
			a3 = spa.SpeakerPreset.QUAD
			invoke spa.layout_init_preset
			// Put 2 FOA frames in buf_a and buf_b
			addr_stack @sv0, frame.buf_a
			addr_stack @sv1, frame.buf_b
			movi @t0, 0x3F800000 // W=1
			mem32[sv0 + 0] = t0:32
			mem32[sv1 + 0] = t0:32
			movi @t0, 0x3F000000 // Y=0.5
			mem32[sv0 + 4] = t0:32
			mem32[sv1 + 4] = t0:32
			t0 = 0 // Z=0
			mem32[sv0 + 8] = t0:32
			mem32[sv1 + 8] = t0:32
			movi @t0, 0xBF000000 // X=-0.5
			mem32[sv0 + 12] = t0:32
			mem32[sv1 + 12] = t0:32
			// Frame 1
			movi @t0, 0x3F400000 // W=0.75
			mem32[sv0 + 16] = t0:32
			mem32[sv1 + 16] = t0:32
			movi @t0, 0xBE800000 // Y=-0.25
			mem32[sv0 + 20] = t0:32
			mem32[sv1 + 20] = t0:32
			movi @t0, 0x3E800000 // Z=0.25
			mem32[sv0 + 24] = t0:32
			mem32[sv1 + 24] = t0:32
			movi @t0, 0x3F000000 // X=0.5
			mem32[sv0 + 28] = t0:32
			mem32[sv1 + 28] = t0:32
			// Reference non-aliased: src=buf_b -> dst=st_out
			a0 = sv1
			addr_stack @a1, frame.st_out
			a2 = 2
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			// Aliased in-place: src=buf_a -> dst=buf_a
			a0 = sv0
			a1 = sv0
			a2 = 2
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			// Must match bit-for-bit across all 8 floats
			addr_stack @sv1, frame.st_out
			a0 = 0
			while a0 <u 32 do
				t0 = mem32[sv0 + a0]
				t1 = mem32[sv1 + a0]
				if t0:32 ~= t1:32 then
					a0 = 1111
					invoke _fail
				end
				a0 += 4
			end

			// 5. lpf_process_f32 +-FLT_MAX convex overflow immunity: [-FLT_MAX, +FLT_MAX, +FLT_MAX]
			addr_stack @a0, frame.lpf
			movi @a1, 48000
			movi @a2, 0x457A0000 // 4000.0 Hz
			invoke spa.lpf_init
			if r0 ~= at.Status.OK then
				a0 = 1112
				invoke _fail
			end
			addr_stack @sv0, frame.buf_a
			movi @t0, 0xFF7FFFFF // -FLT_MAX
			mem32[sv0 + 0] = t0:32
			movi @t0, 0x7F7FFFFF // +FLT_MAX
			mem32[sv0 + 4] = t0:32
			mem32[sv0 + 8] = t0:32
			addr_stack @a0, frame.lpf
			a1 = sv0
			a2 = 3
			invoke spa.lpf_process_f32
			if r0 ~= at.Status.OK then
				a0 = 1113
				invoke _fail
			end
			movi @a3, 0x7F800000
			sv1 = 0
			while sv1 <u 12 do
				t0 = mem32[sv0 + sv1]
				t0 &= 0x7FFFFFFF
				if t0 >=u a3 then
					a0 = 1114
					invoke _fail
				end
				sv1 += 4
			end
			t0 = mem32[stack + frame.lpf + spa.OnePoleLpf.z1_f32]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1115
				invoke _fail
			end

			// 6. binaural_process_foa_f32 [+FLT_MAX; 4] + pre-loaded NaN state -> strictly finite outputs & states
			addr_stack @a0, frame.bin
			addr.near @a1, delay_buf
			a2 = 70
			movi @a3, 48000
			invoke spa.binaural_init
			if r0 ~= at.Status.OK then
				a0 = 1116
				invoke _fail
			end
			// Inject hostile pre-loaded NaN filter state to verify entry sanitization
			movi @t0, 0x7FC00000
			mem32[stack + frame.bin + spa.BinauralFoa.z_rear] = t0:32
			addr_stack @sv0, frame.foa_in
			movi @t0, 0x7F7FFFFF // +FLT_MAX
			sv1 = 0
			while sv1 <u 64 do
				mem32[sv0 + sv1] = t0:32
				sv1 += 4
			end
			addr_stack @a0, frame.bin
			a1 = sv0
			addr_stack @a2, frame.st_out
			a3 = 4
			invoke spa.binaural_process_foa_f32
			if r0 ~= at.Status.OK then
				a0 = 1117
				invoke _fail
			end
			addr_stack @sv0, frame.st_out
			movi @a3, 0x7F800000
			sv1 = 0
			while sv1 <u 32 do
				t0 = mem32[sv0 + sv1]
				t0 &= 0x7FFFFFFF
				if t0 >=u a3 then
					a0 = 1118
					invoke _fail
				end
				sv1 += 4
			end
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.z_shadow_l]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1119
				invoke _fail
			end
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.z_shadow_r]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1120
				invoke _fail
			end
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.z_rear]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1121
				invoke _fail
			end
			t0 = mem32[stack + frame.bin + spa.BinauralFoa.z_down]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1122
				invoke _fail
			end

			// 7. foa_decode_layout_f32: MONO with [+FLT_MAX, 0, 0, +FLT_MAX] + custom layout with NaN speaker coord
			addr_stack @a0, frame.lay
			addr_stack @a1, frame.spks
			a2 = 12
			a3 = spa.SpeakerPreset.MONO
			invoke spa.layout_init_preset
			if r0 ~= at.Status.OK then
				a0 = 1123
				invoke _fail
			end
			addr_stack @sv0, frame.buf_a
			movi @t0, 0x7F7FFFFF // +FLT_MAX
			mem32[sv0 + 0] = t0:32
			t1 = 0
			mem32[sv0 + 4] = t1:32
			mem32[sv0 + 8] = t1:32
			mem32[sv0 + 12] = t0:32
			a0 = sv0
			addr_stack @a1, frame.st_out
			a2 = 1
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			if r0 ~= at.Status.OK then
				a0 = 1124
				invoke _fail
			end
			addr_stack @sv1, frame.st_out
			movi @a3, 0x7F800000
			t0 = mem32[sv1 + 0]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1125
				invoke _fail
			end

			// Custom layout with NaN/Inf speaker coordinates
			addr_stack @sv1, frame.spks
			movi @t0, 0x7FC00000 // NaN x
			mem32[sv1 + spa.SpeakerDesc.x] = t0:32
			movi @t0, 0x7F800000 // +Inf y
			mem32[sv1 + spa.SpeakerDesc.y] = t0:32
			movi @t0, 0xFF800000 // -Inf z
			mem32[sv1 + spa.SpeakerDesc.z] = t0:32
			t0 = 0
			mem32[sv1 + spa.SpeakerDesc.flags] = t0:32
			movi @t0, 0x3F800000 // W=1, Y=1, Z=1, X=1
			mem32[sv0 + 0] = t0:32
			mem32[sv0 + 4] = t0:32
			mem32[sv0 + 8] = t0:32
			mem32[sv0 + 12] = t0:32
			a0 = sv0
			addr_stack @a1, frame.st_out
			a2 = 1
			addr_stack @a3, frame.lay
			invoke spa.foa_decode_layout_f32
			if r0 ~= at.Status.OK then
				a0 = 1126
				invoke _fail
			end
			addr_stack @sv1, frame.st_out
			movi @a3, 0x7F800000
			t0 = mem32[sv1 + 0]
			t0 &= 0x7FFFFFFF
			if t0 >=u a3 then
				a0 = 1127
				invoke _fail
			end
		end
		ret
	end

emit fb.text
emit spa.rodata
emit spa.text
emit mx.text
emit pcm.text

align 16
path_basis:        cstr "${TMP}/basis.bin"
path_compute:      cstr "${TMP}/compute.bin"
path_vbap_sweep:   cstr "${TMP}/vbap_sweep.bin"
path_vbap_zero:    cstr "${TMP}/vbap_zero.bin"
path_vbap_elev714:cstr "${TMP}/vbap_elev714.bin"
path_vbap_elev51: cstr "${TMP}/vbap_elev51.bin"
path_foa_enc:      cstr "${TMP}/foa_enc.bin"
path_foa_rot:      cstr "${TMP}/foa_rot.bin"
path_foa_rot_nan:  cstr "${TMP}/foa_rot_nan.bin"
path_foa_dec51:    cstr "${TMP}/foa_dec51.bin"
path_foa_dec714:   cstr "${TMP}/foa_dec714.bin"
path_lpf_out:      cstr "${TMP}/lpf_out.bin"
path_lpf_denorm:   cstr "${TMP}/lpf_denorm.bin"
path_bin_meta:     cstr "${TMP}/binaural_meta.bin"
path_bin_left:     cstr "${TMP}/bin_left_imp.bin"
path_bin_right:    cstr "${TMP}/bin_right_imp.bin"
path_bin_front:    cstr "${TMP}/bin_front8k.bin"
path_bin_back:     cstr "${TMP}/bin_back8k.bin"
path_bin_whole:    cstr "${TMP}/bin_whole.bin"
path_bin_chunks:   cstr "${TMP}/bin_chunks.bin"
path_e2e_714:      cstr "${TMP}/e2e_714.bin"
path_e2e_foa_bus:  cstr "${TMP}/e2e_foa_bus.bin"
path_e2e_binaural: cstr "${TMP}/e2e_binaural.bin"

align 16
spreads: dword 0, 0x3F000000, 0x3F800000
vec_zero: dword 0, 0, 0
chunk_sizes: dword 1, 7, 19, 101

align 16
basis_fwd: incbin "${TMP}/basis_fwd.bin"
align 16
basis_up: incbin "${TMP}/basis_up.bin"
align 16
sweep_dirs: incbin "${TMP}/sweep_dirs.bin"
align 16
elev_dirs_714: incbin "${TMP}/elev_dirs_714.bin"
align 16
elev_dirs_51: incbin "${TMP}/elev_dirs_51.bin"
align 16
foa_dirs: incbin "${TMP}/foa_dirs.bin"
align 16
mat_yaw: incbin "${TMP}/mat_yaw.bin"
align 16
mat_nan: incbin "${TMP}/mat_nan.bin"
align 16
lpf_in_vec: incbin "${TMP}/lpf_in.f32"
align 16
foa_front8k: incbin "${TMP}/foa_front8k.f32"
align 16
foa_back8k: incbin "${TMP}/foa_back8k.f32"
align 16
block_sig: incbin "${TMP}/block_sig.f32"

_text_end:

region bss_data, nobits, align=0x1000
basis_out:        reserve u8[512]
compute_out:      reserve u8[1536]
vbap_layouts:     reserve u8[256]
vbap_speakers:    reserve u8[2048]
vbap_sweep_out:   reserve u8[49152]
vbap_zero_out:    reserve u8[8192]
vbap_elev714_out: reserve u8[256]
vbap_elev51_out:  reserve u8[256]
foa_enc_out:      reserve u8[512]
foa_dec51_out:    reserve u8[128]
foa_dec714_out:   reserve u8[256]
foa_speakers:     reserve u8[256]
rot_buf:          reserve u8[128]
dec_src:          reserve u8[128]
lpf_work:         reserve u8[4096]
lpf_dn_buf:       reserve u8[4096]
lpf_dn_meta:      reserve u8[64]
binaural_meta:    reserve u8[64]
delay_buf:        reserve u8[1024]
foa_imp_buf:      reserve u8[4096]
stereo_out:       reserve u8[4096]
e2e_spk_buf:      reserve u8[512]
e2e_gains0_12:    reserve u8[64]
e2e_gains1_12:    reserve u8[64]
e2e_foa0_4:       reserve u8[64]
e2e_foa1_4:       reserve u8[64]
e2e_pcm0:         reserve u8[128]
e2e_pcm1:         reserve u8[128]
e2e_mx_voices:    reserve u8[1024]
e2e_mx_buses:     reserve u8[512]
e2e_mx_work:      reserve u8[4096]
e2e_out714:       reserve u8[1024]
e2e_foa_bus:      reserve u8[512]
e2e_stereo:       reserve u8[256]
_mem_end:
end

emit bss_data
EOF

OUT_NAMES=(
	basis.bin compute.bin vbap_sweep.bin vbap_zero.bin vbap_elev714.bin vbap_elev51.bin
	foa_enc.bin foa_rot.bin foa_rot_nan.bin foa_dec51.bin foa_dec714.bin
	lpf_out.bin lpf_denorm.bin
	binaural_meta.bin bin_left_imp.bin bin_right_imp.bin bin_front8k.bin bin_back8k.bin
	bin_whole.bin bin_chunks.bin
	e2e_714.bin e2e_foa_bus.bin e2e_binaural.bin
)

verify_outputs() {
	local tag="$1"
	python3 - "$TMP" "$tag" <<'PY'
import os, sys, struct, math

tmp, tag = sys.argv[1], sys.argv[2]

def f32(x):
    return struct.unpack('<f', struct.pack('<f', float(x)))[0]

def bits_to_f32(h):
    return struct.unpack('<f', struct.pack('<I', h))[0]

def read_bytes(name):
    return open(os.path.join(tmp, name), 'rb').read()

def read_f32(name):
    b = read_bytes(name)
    assert len(b) % 4 == 0, f"[{tag}] {name} length {len(b)} not multiple of 4"
    return list(struct.unpack(f"<{len(b)//4}f", b))

def read_u32(name):
    b = read_bytes(name)
    assert len(b) % 4 == 0
    return list(struct.unpack(f"<{len(b)//4}I", b))

def close(a, b, tol=1e-4, msg=""):
    assert math.isfinite(a) and math.isfinite(b), f"[{tag}] non-finite in {msg}: {a} vs {b}"
    assert abs(a - b) <= tol, f"[{tag}] {msg}: got {a}, want {b} (tol {tol})"

# ---- 1. Listener basis ----
bb = read_f32("basis.bin")
assert len(bb) == 6 * 72 // 4, f"[{tag}] basis.bin wrong size"
basis_expected = [
    ((0, 0, -1), (0, 1, 0), (1, 0, 0)),                      # default
    ((0, 1, 0), (0, 0, 1), (1, 0, 0)),                       # pitch up
    ((0, 0, -1), (1, 0, 0), (0, -1, 0)),                     # roll
    ((0, 1, 0), (0, 0, 1), (1, 0, 0)),                       # collinear fallback
    ((0, 0, -1), (0, 1, 0), (1, 0, 0)),                      # zero fwd fallback
    ((0, 0, -1), (0, 1, 0), (1, 0, 0)),                      # NaN/Inf sanitize
]
for i, (ef, eu, er) in enumerate(basis_expected):
    base = i * 18 + 6  # fwd_x starts at byte offset 24 (float index 6)
    f = tuple(bb[base + 0:base + 3])
    u = tuple(bb[base + 3:base + 6])
    r = tuple(bb[base + 6:base + 9])
    for vec in (f, u, r):
        assert all(math.isfinite(x) for x in vec), f"[{tag}] basis case {i} non-finite {vec}"
    def dot(a, b): return sum(x * y for x, y in zip(a, b))
    def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
    for name, got, want in (("fwd", f, ef), ("up", u, eu), ("right", r, er)):
        for k in range(3):
            close(got[k], want[k], 1e-5, f"basis case {i} {name}[{k}]")
    close(dot(f, f), 1.0, 1e-5, f"basis {i} |fwd|")
    close(dot(u, u), 1.0, 1e-5, f"basis {i} |up|")
    close(dot(r, r), 1.0, 1e-5, f"basis {i} |right|")
    close(dot(f, u), 0.0, 1e-5, f"basis {i} fwd.up")
    close(dot(f, r), 0.0, 1e-5, f"basis {i} fwd.right")
    close(dot(u, r), 0.0, 1e-5, f"basis {i} up.right")
    cr = cross(f, u)
    for k in range(3):
        close(r[k], cr[k], 1e-5, f"basis {i} right=cross(fwd,up)[{k}]")

# ---- 2. 3D compute (25 cases) ----
craw = read_bytes("compute.bin")
assert len(craw) == 25 * 48, f"[{tag}] compute.bin wrong size: {len(craw)}"
records = [struct.unpack_from("<11fI", craw, i * 48) for i in range(25)]
def field(rec, idx):
    # SpatialResult order: dir_x,dir_y,dir_z,distance,dry,wet,lfe,doppler,lpf,az,el,audible(u32)
    return rec[idx]

# Explicit structural checks
# 0..3 attenuation models at dist 4, ref 2, max 10, roll 1
close(field(records[0], 4), 1.0, 1e-5, "NONE dry")
close(field(records[1], 4), 0.5, 1e-5, "INVERSE dry")
close(field(records[2], 4), 0.75, 1e-5, "LINEAR dry")
close(field(records[3], 4), 0.5, 1e-5, "EXPONENTIAL dry")
# 4: min clamp
close(field(records[4], 3), 0.5, 1e-5, "ref clamp distance")
close(field(records[4], 4), 1.0, 1e-5, "ref clamp dry")
# 5: max clamp
close(field(records[5], 3), 20.0, 1e-5, "max clamp distance")
close(field(records[5], 4), 0.0, 1e-5, "max clamp dry")
# 6..8 cones
close(field(records[6], 4), 1.0, 1e-5, "cone inside")
close(field(records[7], 4), 0.2, 1e-5, "cone outside")
close(field(records[7], 5), 0.25, 1e-5, "cone wet unaffected")
close(field(records[8], 4), 0.6, 1e-4, "cone halfway")
# 9..15 doppler
close(field(records[9], 7), 343.0 / (343.0 - 100.0), 1e-4, "approaching src doppler")
assert field(records[9], 7) > 1.0
close(field(records[10], 7), 343.0 / (343.0 + 100.0), 1e-4, "receding src doppler")
assert field(records[10], 7) < 1.0
close(field(records[11], 7), (343.0 + 100.0) / 343.0, 1e-4, "approaching listener doppler")
close(field(records[12], 7), 1.0, 1e-5, "perpendicular doppler")
close(field(records[13], 7), 4.0, 1e-5, "supersonic clamp max")
close(field(records[14], 7), 0.25, 1e-5, "supersonic clamp min")
close(field(records[15], 7), 1.0, 1e-5, "doppler_factor=0")
# 16..20 occlusion / obstruction / exclusion / air / LFE
close(field(records[16], 4), 0.5, 1e-5, "occlusion dry")
close(field(records[16], 5), 0.125, 1e-5, "occlusion wet")
close(field(records[16], 8), 2000.0, 1e-2, "occlusion lpf")
close(field(records[17], 4), 0.5, 1e-5, "obstruction dry")
close(field(records[17], 5), 0.25, 1e-5, "obstruction wet preserved")
close(field(records[17], 8), 20000.0 * (100.0 ** -0.375), 1e-2, "obstruction lpf")
close(field(records[18], 4), 1.0, 1e-5, "exclusion dry preserved")
close(field(records[18], 5), 0.125, 1e-5, "exclusion wet cut")
close(field(records[18], 8), 20000.0, 1e-3, "exclusion lpf preserved")
assert field(records[19], 8) < 20000.0 and abs(field(records[19], 8) - 20000.0 * math.exp(-0.2)) < 0.1, f"[{tag}] air absorption lpf {field(records[19],8)}"
close(field(records[20], 4), 0.3, 1e-5, "lfe case dry")
close(field(records[20], 5), 0.075, 1e-5, "lfe case wet")
close(field(records[20], 6), 0.32, 1e-5, "lfe gain formula")
# 21..24 sleep hysteresis
assert field(records[21], 11) == 1.0, f"[{tag}] sleep 1.15 active expected 1, got {field(records[21],11)}"
assert field(records[22], 11) == 0.0, f"[{tag}] sleep 1.25 expected 0, got {field(records[22],11)}"
assert field(records[23], 11) == 0.0, f"[{tag}] sleep stay asleep at 1.15 expected 0, got {field(records[23],11)}"
assert field(records[24], 11) == 1.0, f"[{tag}] sleep wake at 1.05 expected 1, got {field(records[24],11)}"
# all finite
for i, rec in enumerate(records):
    assert all(math.isfinite(x) for x in rec[:11]), f"[{tag}] compute case {i} non-finite: {rec}"
    assert rec[11] in (0, 1), f"[{tag}] compute case {i} bad audible: {rec[11]}"

# ---- 3. VBAP oracle + sweep/zero/elevation checks ----
F = bits_to_f32
c30 = F(0x3F5DB3D7)
s45 = F(0x3F3504F3)
s110 = F(0x3F708FB2)
c110n = F(0xBEAF1D44)
c45s30 = F(0x3EB504F3)
c45c30 = F(0x3F1CC471)
presets = [
    [(0.0, 0.0, 1.0, 0)],
    [(-1.0, 0.0, 0.0, 0), (1.0, 0.0, 0.0, 0)],
    [(-s45, 0.0, s45, 0), (s45, 0.0, s45, 0), (-s45, 0.0, -s45, 0), (s45, 0.0, -s45, 0)],
    [(-0.5, 0.0, c30, 0), (0.5, 0.0, c30, 0), (0.0, 0.0, 1.0, 0), (0.0, 0.0, 1.0, 1),
     (-s110, 0.0, c110n, 0), (s110, 0.0, c110n, 0)],
    [(-0.5, 0.0, c30, 0), (0.5, 0.0, c30, 0), (0.0, 0.0, 1.0, 0), (0.0, 0.0, 1.0, 1),
     (-0.5, 0.0, -c30, 0), (0.5, 0.0, -c30, 0), (-1.0, 0.0, 0.0, 0), (1.0, 0.0, 0.0, 0)],
    [(-0.5, 0.0, c30, 0), (0.5, 0.0, c30, 0), (0.0, 0.0, 1.0, 0), (0.0, 0.0, 1.0, 1),
     (-s110, 0.0, c110n, 0), (s110, 0.0, c110n, 0),
     (-c45s30, s45, c45c30, 2), (c45s30, s45, c45c30, 2)],
    [(-0.5, 0.0, c30, 0), (0.5, 0.0, c30, 0), (0.0, 0.0, 1.0, 0), (0.0, 0.0, 1.0, 1),
     (-s110, 0.0, c110n, 0), (s110, 0.0, c110n, 0),
     (-0.5, s45, 0.5, 2), (0.5, s45, 0.5, 2),
     (-0.5, s45, -0.5, 2), (0.5, s45, -0.5, 2)],
    [(-0.5, 0.0, c30, 0), (0.5, 0.0, c30, 0), (0.0, 0.0, 1.0, 0), (0.0, 0.0, 1.0, 1),
     (-0.5, 0.0, -c30, 0), (0.5, 0.0, -c30, 0), (-1.0, 0.0, 0.0, 0), (1.0, 0.0, 0.0, 0),
     (-0.5, s45, 0.5, 2), (0.5, s45, 0.5, 2),
     (-0.5, s45, -0.5, 2), (0.5, s45, -0.5, 2)],
]

def clamp(x, lo, hi):
    return max(lo, min(hi, x))

def ring_pass(speakers, want_h, src_az, out):
    LFE = 1
    HEIGHT = 2
    tau = 2.0 * math.pi
    found = 0
    best_ccw_d = best_cw_d = 10.0
    best_ccw_i = best_cw_i = -1
    for i, (x, y, z, flags) in enumerate(speakers):
        if flags & LFE:
            continue
        is_h = (flags & HEIGHT) != 0
        if (want_h and is_h) or ((not want_h) and (not is_h)):
            found += 1
            spk_az = math.atan2(x, z)
            d = spk_az - src_az
            if d < 0.0:
                d += tau
            if d < best_ccw_d:
                best_ccw_d = d
                best_ccw_i = i
            d = src_az - spk_az
            if d < 0.0:
                d += tau
            if d < best_cw_d:
                best_cw_d = d
                best_cw_i = i
    if found == 1:
        out[best_ccw_i] = 1.0
    elif found >= 2:
        if best_ccw_i == best_cw_i:
            out[best_ccw_i] = 1.0
        else:
            span = best_cw_d + best_ccw_d
            if span < 1e-9:
                out[best_cw_i] = 1.0
            else:
                t = (best_cw_d / span) * (math.pi * 0.5)
                out[best_cw_i] = math.cos(t)
                out[best_ccw_i] = math.sin(t)
    return found

def vbap_ref(speakers, dir_xyz, spread):
    LFE = 1
    HEIGHT = 2
    n = len(speakers)
    out = [0.0] * n
    spread = clamp(spread, 0.0, 1.0)
    nact = sum(1 for s in speakers if not (s[3] & LFE))
    nh = sum(1 for s in speakers if not (s[3] & LFE) and not (s[3] & HEIGHT))
    nv = sum(1 for s in speakers if not (s[3] & LFE) and (s[3] & HEIGHT))
    if nact == 0:
        return out
    dx, dy, dz = dir_xyz
    ln = math.sqrt(dx*dx + dy*dy + dz*dz)
    if ln < 1e-9:
        g = math.sqrt(1.0 / nact)
        for i, s in enumerate(speakers):
            if not (s[3] & LFE):
                out[i] = g
        return out
    dx /= ln; dy /= ln; dz /= ln
    src_az = math.atan2(dx, dz)
    if nh != 0:
        if nv != 0:
            wh = clamp(dy, 0.0, 1.0)
            w_horiz = math.sqrt(max(1.0 - wh * wh, 0.0))
            w_height = wh
        else:
            w_horiz = 1.0
            w_height = 0.0
            spread = clamp(spread + (1.0 - spread) * dy * dy, 0.0, 1.0)
    else:
        w_horiz = 0.0
        w_height = 1.0
    ring = [0.0] * n
    if nh:
        ring_pass(speakers, False, src_az, ring)
    if nv:
        ring_pass(speakers, True, src_az, ring)
    omni2 = 1.0 / nact
    ret = [0.0] * n
    for i, s in enumerate(speakers):
        if s[3] & LFE:
            continue
        lw = w_height if (s[3] & HEIGHT) else w_horiz
        g = ring[i] * lw
        ret[i] = math.sqrt(max((1.0 - spread) * g * g + spread * omni2, 0.0))
    return ret

sweep_vals = read_f32("sweep_dirs.bin")
sweep = [tuple(sweep_vals[i*3:(i+1)*3]) for i in range(77)]
spreads = [0.0, 0.5, 1.0]
vbap_sweep = read_f32("vbap_sweep.bin")
assert len(vbap_sweep) == 77 * 3 * 51, f"[{tag}] vbap_sweep wrong size {len(vbap_sweep)}"
cur = 0
for p, speakers in enumerate(presets):
    n = len(speakers)
    for sp in spreads:
        for di, d in enumerate(sweep):
            got = vbap_sweep[cur:cur+n]
            cur += n
            ref = vbap_ref(speakers, d, sp)
            for i in range(n):
                assert math.isfinite(got[i]) and got[i] >= -1e-7, f"[{tag}] vbap p={p} sp={sp} d={di} ch={i} non-finite/neg {got[i]}"
            for i, s in enumerate(speakers):
                if s[3] & 1:
                    assert got[i] == 0.0, f"[{tag}] vbap LFE not zero p={p} sp={sp} d={di} ch={i}: {got[i]}"
            energy = sum(g * g for g in got)
            assert abs(energy - 1.0) < 2e-4, f"[{tag}] vbap constant power p={p} sp={sp} d={di}: sum g^2={energy}"
            for i in range(n):
                close(got[i], ref[i], 3e-3, f"vbap p={p} sp={sp} d={di} ch={i}")
assert cur == len(vbap_sweep)

# Zero direction vector -> equal omnidirectional energy across non-LFE
vbap_zero = read_f32("vbap_zero.bin")
assert len(vbap_zero) == 8 * 3 * 51, f"[{tag}] vbap_zero wrong size {len(vbap_zero)}"
cur = 0
for p, speakers in enumerate(presets):
    n = len(speakers)
    nact = sum(1 for s in speakers if not (s[3] & 1))
    exp_g = math.sqrt(1.0 / nact)
    for sp in spreads:
        got = vbap_zero[cur:cur+n]
        cur += n
        for i, s in enumerate(speakers):
            if s[3] & 1:
                assert got[i] == 0.0, f"[{tag}] vbap zero LFE not 0 p={p} ch={i}"
            else:
                close(got[i], exp_g, 1e-5, f"vbap zero p={p} ch={i} sp={sp}")
        assert abs(sum(g*g for g in got) - 1.0) < 1e-4, f"[{tag}] vbap zero energy p={p}"

# Elevation blending ATMOS_7_1_4
e714_vals = read_f32("elev_dirs_714.bin")
e714 = [tuple(e714_vals[i*3:(i+1)*3]) for i in range(3)]
got714 = read_f32("vbap_elev714.bin")
assert len(got714) == 36, f"[{tag}] vbap_elev714 size {len(got714)}"
for j, d in enumerate(e714):
    g = got714[j*12:(j+1)*12]
    ref = vbap_ref(presets[7], d, 0.0)
    for i in range(12):
        close(g[i], ref[i], 3e-3, f"elev714 dir {j} ch {i}")
    assert g[3] == 0.0, f"[{tag}] elev714 LFE not 0"
    assert abs(sum(x*x for x in g) - 1.0) < 2e-4, f"[{tag}] elev714 energy dir {j}"
# horizon -> height = 0
assert all(got714[8+i] == 0.0 for i in range(4)), f"[{tag}] horizon height not zero: {got714[8:12]}"
hE0 = sum(got714[i]*got714[i] for i in (0,1,2,4,5,6,7))
close(hE0, 1.0, 1e-4, "horizon horizontal energy")
# +45 -> smooth split
g45 = got714[12:24]
hE45 = sum(g45[i]*g45[i] for i in (0,1,2,4,5,6,7))
vE45 = sum(g45[i]*g45[i] for i in range(8, 12))
close(hE45, 0.5, 1e-3, "+45 horizontal energy")
close(vE45, 0.5, 1e-3, "+45 height energy")
# zenith -> 100% height, 0 horizontal
gz = got714[24:36]
assert all(gz[i] == 0.0 for i in (0,1,2,4,5,6,7)), f"[{tag}] zenith horizontal nonzero: {gz}"
close(sum(gz[i]*gz[i] for i in range(8, 12)), 1.0, 1e-4, "zenith height energy")

# SURROUND_5_1 zenith off-plane smooth spread
e51_vals = read_f32("elev_dirs_51.bin")
e51 = [tuple(e51_vals[i*3:(i+1)*3]) for i in range(5)]
got51 = read_f32("vbap_elev51.bin")
assert len(got51) == 30, f"[{tag}] vbap_elev51 size {len(got51)}"
for j, d in enumerate(e51):
    g = got51[j*6:(j+1)*6]
    ref = vbap_ref(presets[3], d, 0.0)
    for i in range(6):
        close(g[i], ref[i], 3e-3, f"elev51 dir {j} ch {i}")
    assert g[3] == 0.0, f"[{tag}] elev51 LFE not 0"
    assert abs(sum(x*x for x in g) - 1.0) < 2e-4, f"[{tag}] elev51 energy dir {j}"
gzen51 = got51[24:30]
for i in (0, 1, 2, 4, 5):
    close(gzen51[i], math.sqrt(0.2), 1e-5, f"elev51 zenith ch {i}")
assert gzen51[3] == 0.0
gnear = got51[18:24]
span_near = max(gnear[i] for i in (0,1,2,4,5)) - min(gnear[i] for i in (0,1,2,4,5))
assert span_near < 0.05, f"[{tag}] zenith off-plane snap detected: span {span_near}"

# ---- 4. FOA encode/rotate/decode ----
foa_enc = read_f32("foa_enc.bin")
assert len(foa_enc) == 60, f"[{tag}] foa_enc wrong len"
foa_dirs = [(0,0,1), (1,0,0), (-1,0,0), (0,1,0), (0,0,-1)]
cur = 0
for d in foa_dirs:
    nx, ny, nz = d
    ln = math.sqrt(nx*nx + ny*ny + nz*nz)
    nx /= ln; ny /= ln; nz /= ln
    for sp in spreads:
        got = foa_enc[cur:cur+4]; cur += 4
        want = [1.0, (1.0 - sp) * (-nx), (1.0 - sp) * ny, (1.0 - sp) * nz]
        for k in range(4):
            close(got[k], want[k], 1e-5, f"foa encode dir {d} sp {sp} ch {k}")

foa_rot = read_f32("foa_rot.bin")
assert len(foa_rot) == 8
exp0 = [1.0, 1.0, 0.0, 0.0]                 # front (1,0,0,1) -> left (1,1,0,0)
exp1 = [0.5, 0.75, -0.125, -0.25]           # yaw: X'=-Y=-0.25, Y'=X=0.75, Z'=Z=-0.125
for k in range(4):
    close(foa_rot[k], exp0[k], 1e-6, f"foa rot front frame ch {k}")
    close(foa_rot[4+k], exp1[k], 1e-6, f"foa rot mixed frame ch {k}")

foa_rot_nan = read_f32("foa_rot_nan.bin")
assert len(foa_rot_nan) == 4
assert all(math.isfinite(x) for x in foa_rot_nan), f"[{tag}] foa rot NaN matrix produced non-finite: {foa_rot_nan}"
exp_nan = [1.0, 0.0, -0.125, 0.0]
for k in range(4):
    close(foa_rot_nan[k], exp_nan[k], 1e-6, f"foa rot nan ch {k}")

# Decode oracle
def decode_ref(speakers, frames_wxyz):
    LFE = 1
    n = len(speakers)
    nact = sum(1 for s in speakers if not (s[3] & LFE))
    sw = 1.0 / math.sqrt(nact)
    sd = sw * (1.0 / math.sqrt(3.0))
    out = []
    for fr in frames_wxyz:
        W, Y, Z, X = fr
        for s in speakers:
            x, y, z, fl = s
            if fl & LFE:
                out.append(0.0)
            else:
                out.append(sw * W + sd * (-x * Y + y * Z + z * X))
    return out
dec_frames = [[1.0, 0.0, 0.0, 1.0], [1.0, 1.0, 0.0, 0.0]]
dec51 = read_f32("foa_dec51.bin")
assert len(dec51) == 12
ref51 = decode_ref(presets[3], dec_frames)
for i in range(12):
    close(dec51[i], ref51[i], 1e-5, f"foa dec51 [{i}]")
for f in range(2):
    assert dec51[f*6 + 3] == 0.0, f"[{tag}] dec51 LFE not 0 frame {f}"
# front-encoded frame 0 maximizes FC (index 2)
frame0 = dec51[0:6]
assert max(range(6), key=lambda i: frame0[i]) == 2, f"[{tag}] dec51 front FC not max: {frame0}"
dec714 = read_f32("foa_dec714.bin")
assert len(dec714) == 24
ref714 = decode_ref(presets[7], dec_frames)
for i in range(24):
    close(dec714[i], ref714[i], 1e-5, f"foa dec714 [{i}]")
for f in range(2):
    assert dec714[f*12 + 3] == 0.0, f"[{tag}] dec714 LFE not 0 frame {f}"
frame0 = dec714[0:12]
assert max(range(12), key=lambda i: frame0[i]) == 2, f"[{tag}] dec714 front FC not max: {frame0}"

# ---- 5. LPF ----
lpf_in = read_f32("lpf_in.f32")
lpf_out = read_f32("lpf_out.bin")
assert len(lpf_in) == len(lpf_out) == 1024
alpha = f32(1.0 - math.exp(-2.0 * math.pi * 800.0 / 48000.0))
z = 0.0
ref = []
for x in lpf_in:
    z += alpha * (x - z)
    ref.append(z)
max_err = max(abs(a - b) for a, b in zip(lpf_out, ref))
assert max_err < 5e-4, f"[{tag}] LPF reference mismatch max_err={max_err}"
# Spectral check on steady state
seg = lpf_out[128:]
n = len(seg)
def dft_mag(freq):
    re = sum(v * math.cos(2.0 * math.pi * freq * i / 48000.0) for i, v in enumerate(seg))
    im = sum(v * math.sin(2.0 * math.pi * freq * i / 48000.0) for i, v in enumerate(seg))
    return math.hypot(re, im) / n
m200 = dft_mag(200.0)
m12k = dft_mag(12000.0)
rej_db = 20.0 * math.log10(m200 / max(m12k, 1e-12))
assert m200 > 0.18, f"[{tag}] LPF 200 Hz too weak: {m200}"
assert rej_db > 18.0, f"[{tag}] LPF 12 kHz rejection too low: {rej_db:.2f} dB"
dn = read_u32("lpf_denorm.bin")
assert len(dn) == 2
assert dn[0] == 0, f"[{tag}] LPF denormal state not flushed to +0.0: 0x{dn[0]:08x}"
last_out = struct.unpack('<f', struct.pack('<I', dn[1]))[0]
assert math.isfinite(last_out) and abs(last_out) < 1e-20, f"[{tag}] LPF denormal tail too large: {last_out}"

# ---- 6. Binaural ----
meta = read_u32("binaural_meta.bin")
assert len(meta) == 4
assert meta[0] == 70, f"[{tag}] binaural_query_floats(48000)={meta[0]}"
assert meta[1] == 31, f"[{tag}] itd_samples={meta[1]}"
assert meta[2] == 35, f"[{tag}] delay_cap={meta[2]}"
assert meta[3] == 48000

a_sh = f32(1.0 - math.exp(-2.0 * math.pi * 1800.0 / 48000.0))
a_re = f32(1.0 - math.exp(-2.0 * math.pi * 4500.0 / 48000.0))
a_dn = f32(1.0 - math.exp(-2.0 * math.pi * 6000.0 / 48000.0))
def binaural_ref(frames_wxyz, k_common=0.125):
    itd = 31; dcap = 35
    ringl = [0.0] * dcap; ringr = [0.0] * dcap
    wpos = 0
    z_sl = z_sr = z_re = z_dn = 0.0
    out = []
    for W, Y, Z, X in frames_wxyz:
        rpos = (wpos - itd) % dcap
        s_l = 0.5 * (W + Y)
        s_r = 0.5 * (W - Y)
        ringl[wpos] = s_l
        ringr[wpos] = s_r
        s_f = 0.5 * (W + X)
        z_re += a_re * (0.5 * (W - X) - z_re)
        s_b = z_re * 0.75
        s_up = 0.5 * (W + Z)
        z_dn += a_dn * (0.5 * (W - Z) - z_dn)
        s_dn = z_dn
        z_sl += a_sh * (ringl[rpos] - z_sl)
        l_to_r = z_sl
        z_sr += a_sh * (ringr[rpos] - z_sr)
        r_to_l = z_sr
        common = k_common * (0.5 * (s_f + s_b) + 0.25 * (s_up + s_dn))
        L = 0.5 * (s_l + r_to_l * 0.35 + common)
        R = 0.5 * (s_r + l_to_r * 0.35 + common)
        out.append((L, R))
        wpos = (wpos + 1) % dcap
    return out

li = read_f32("bin_left_imp.bin")
ri = read_f32("bin_right_imp.bin")
assert len(li) == 256 and len(ri) == 256
assert all(math.isfinite(x) for x in li + ri), f"[{tag}] binaural impulse non-finite"
L_left = li[0::2]; R_left = li[1::2]
L_right = ri[0::2]; R_right = ri[1::2]
# Left impulse: L peak at t=0, R peak delayed to exact ITD=31
lp = max(range(128), key=lambda i: abs(L_left[i]))
rp = max(range(128), key=lambda i: abs(R_left[i]))
assert lp == 0, f"[{tag}] left impulse L peak {lp}, want 0"
assert rp == 31, f"[{tag}] left impulse R peak {rp}, want 31"
assert abs(L_left[0]) > abs(R_left[0]) and abs(L_left[0]) > abs(R_left[31]), f"[{tag}] left impulse L not louder: L0={L_left[0]} R0={R_left[0]} R31={R_left[31]}"
# Right impulse mirror
lp2 = max(range(128), key=lambda i: abs(L_right[i]))
rp2 = max(range(128), key=lambda i: abs(R_right[i]))
assert rp2 == 0, f"[{tag}] right impulse R peak {rp2}, want 0"
assert lp2 == 31, f"[{tag}] right impulse L peak {lp2}, want 31"
assert abs(R_right[0]) > abs(L_right[0]) and abs(R_right[0]) > abs(L_right[31]), f"[{tag}] right impulse R not louder"
for i in range(128):
    close(L_left[i], R_right[i], 2e-6, f"binaural mirror L_left[{i}] == R_right[{i}]")
    close(R_left[i], L_right[i], 2e-6, f"binaural mirror R_left[{i}] == L_right[{i}]")

# Front vs Back 8 kHz tone energy
fb = read_f32("bin_front8k.bin")
bb = read_f32("bin_back8k.bin")
assert len(fb) == 512 and len(bb) == 512
assert all(math.isfinite(x) for x in fb + bb), f"[{tag}] binaural tone non-finite"
E_front = sum(x*x for x in fb)
E_back = sum(x*x for x in bb)
assert E_front > E_back * 1.05, f"[{tag}] rear pinna cue failed: frontE={E_front}, backE={E_back}"

# Block-size independence bit-identical
bw = read_bytes("bin_whole.bin")
bc = read_bytes("bin_chunks.bin")
assert len(bw) == len(bc) == 1024
assert bw == bc, f"[{tag}] binaural block-size independence violated (not bit-identical)"

# Binaural reference checks (impulses, tones, blocks)
hard_left_frame = [(1.0, 1.0, 0.0, 0.0)] + [(0.0, 0.0, 0.0, 0.0)] * 127
ref_imp = binaural_ref(hard_left_frame)
for i in range(128):
    close(L_left[i], ref_imp[i][0], 5e-4, f"binaural ref impulse L[{i}]")
    close(R_left[i], ref_imp[i][1], 5e-4, f"binaural ref impulse R[{i}]")
front_frames = []
back_frames = []
for i in range(256):
    s = math.sin(2.0 * math.pi * 8000.0 * i / 48000.0)
    front_frames.append((s, 0.0, 0.0, s))
    back_frames.append((s, 0.0, 0.0, -s))
for name, got, frames in (("front", fb, front_frames), ("back", bb, back_frames)):
    ref = binaural_ref(frames)
    for i in range(256):
        close(got[i*2], ref[i][0], 1e-3, f"binaural {name} ref L[{i}]")
        close(got[i*2+1], ref[i][1], 1e-3, f"binaural {name} ref R[{i}]")

# ---- 7. E2E Spatial Mixer Scene ----
# Recompute reference for the two 3D voices (same params as assembly)
def compute_voice(pos, occ):
    # listener default: pos 0, fwd (0,0,-1), up (0,1,0), right (1,0,0)
    dx, dy, dz = pos[0], pos[1], pos[2]
    dist = math.sqrt(dx*dx + dy*dy + dz*dz)
    nx, ny, nz = dx/dist, dy/dist, dz/dist
    lx = nx
    ly = ny
    lz = -nz
    # INVERSE ref=1 max=100 roll=1 -> 1/(1 + (dist-1)) = 1/dist
    dist_g = 1.0 / dist
    dry = dist_g * (1.0 - occ)
    return dry, (lx, ly, lz)

dry0, dir0 = compute_voice((1.0, 0.0, -1.0), 0.25)
dry1, dir1 = compute_voice((-1.0, 1.0, 0.0), 0.0)
vb0 = vbap_ref(presets[7], dir0, 0.0)
vb1 = vbap_ref(presets[7], dir1, 0.0)

e714 = read_f32("e2e_714.bin")
assert len(e714) == 16 * 12
assert all(math.isfinite(x) for x in e714), f"[{tag}] E2E 7.1.4 non-finite (NaN/Inf!)"
for f in range(16):
    for c in range(12):
        got = e714[f*12 + c]
        want = 1.0 * dry0 * vb0[c] + 0.5 * dry1 * vb1[c]
        if c == 3:
            assert got == 0.0, f"[{tag}] E2E 7.1.4 LFE not zero: {got}"
        close(got, want, 2e-5, f"E2E 7.1.4 f={f} c={c}")

# FOA encode reference for each voice
def foa_enc_ref(dir_xyz):
    x, y, z = dir_xyz
    ln = math.sqrt(x*x + y*y + z*z)
    x /= ln; y /= ln; z /= ln
    return [1.0, -x, y, z]
foa0 = foa_enc_ref(dir0)
foa1 = foa_enc_ref(dir1)
fbus = read_f32("e2e_foa_bus.bin")
assert len(fbus) == 16 * 4
assert all(math.isfinite(x) for x in fbus), f"[{tag}] E2E FOA bus non-finite"
for f in range(16):
    for c in range(4):
        got = fbus[f*4 + c]
        want = 1.0 * dry0 * foa0[c] + 0.5 * dry1 * foa1[c]
        close(got, want, 2e-5, f"E2E FOA bus f={f} c={c}")

# Binaural output reference from FOA bus
bus_frames = [tuple(fbus[f*4:(f+1)*4]) for f in range(16)]
ref_bin = binaural_ref(bus_frames)
ebin = read_f32("e2e_binaural.bin")
assert len(ebin) == 16 * 2
assert all(math.isfinite(x) for x in ebin), f"[{tag}] E2E binaural non-finite"
for f in range(16):
    close(ebin[f*2], ref_bin[f][0], 2e-4, f"E2E binaural L f={f}")
    close(ebin[f*2+1], ref_bin[f][1], 2e-4, f"E2E binaural R f={f}")

print(f"PASS [{tag}]: basis=6, compute=25, VBAP=8 presets x 77 dirs x 3 spreads (constant-power/LFE=0), FOA enc/rot/dec, LPF 12kHz reject={rej_db:.1f}dB, binaural ITD=31 (L@{lp}/R@{rp}), front/back E ratio={E_front/E_back:.2f}x, block-identical, E2E=7.1.4+FOA->binaural!")
PY
}

"$SAPPHIRE" build --target aapcs64 "$TMP/test_spatial_rt.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
for n in "${OUT_NAMES[@]}"; do touch "$TMP/$n"; done
run_a64 "$TMP/test_a64"
verify_outputs "aapcs64"
for n in "${OUT_NAMES[@]}"; do rm -f "$TMP/$n"; touch "$TMP/$n"; done

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_spatial_rt.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"
verify_outputs "sysv_x64"

echo "ALL TESTS PASSED: tests/test_std_audio_spatial.sh"
