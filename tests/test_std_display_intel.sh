#!/usr/bin/env bash
# tests/test_std_display_intel.sh — Dual-Arch Verification Suite for Issue #119
# Module: std/display/intel.hydro (Intel Gen9–Xe3 Display Engine Core)
set -euo pipefail
source "$(dirname "$0")/test_common.sh"
ulimit -c 0 2>/dev/null || true

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_display_intel.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_display_intel.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

MODULE="std/display/intel.hydro"

echo "=== 1. Zero-Byte-on-Import & Layer 1 Freestanding Purity ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/display/intel.hydro" as intel
EOF

for abi in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$abi" "$TMP/import_only.asm" -o "$TMP/imp_${abi}.bin"
	sz=$(wc -c < "$TMP/imp_${abi}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $abi (expected 0)"
		exit 1
	fi
done

if grep -vE '^[[:space:]]*//' "$MODULE" | grep -qE '\b(svc|syscall|sys_trap)\b'; then
	echo "FAIL: $MODULE contains svc/syscall/sys_trap"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MODULE" | grep -qE 'import[[:space:]]+"std/(os/|abi/(linux|darwin|win32))'; then
	echo "FAIL: $MODULE imports an OS module"
	exit 1
fi
if grep -vE '^[[:space:]]*//' "$MODULE" | grep -q 'abi\.s5'; then
	echo "FAIL: $MODULE touches abi.s5 (violates pin-safety)"
	exit 1
fi
echo "PASS: 0-byte import on sysv_x64/aapcs64/darwin_a64; 100% Layer 1 freestanding & pin-safe."

echo "=== 2. Direct Per-Module --no-simd --contracts --lint --fmt --pin-safe Check ==="
out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt --pin-safe "$MODULE" 2>&1)
if [ "$(printf '%s\n' "$out" | grep -c '0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	printf '%s\n' "$out"
	echo "FAIL: direct check failed on $MODULE"
	exit 1
fi
echo "PASS: $MODULE passed direct --no-simd --contracts --lint --fmt --pin-safe with 0 findings on all 3 targets."

echo "=== 3. Combined Pin-Safe Contract Proofs Across intel + edid + dpcd + mem ==="
cat > "$TMP/check_all.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28

import "std/mem.hydro" as mem
import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/display/intel.hydro" as intel

org 0x400000

emit edid.rodata
emit mem.text
emit edid.text
emit dpcd.text
emit intel.text
EOF

check_out=$("$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --no-simd --contracts --lint --fmt "$TMP/check_all.asm" 2>&1)
echo "$check_out"
# Include the generated Hydro helper contracts in the combined proof.
if [ "$(printf '%s\n' "$check_out" | grep -c '^# check summary: 50 proven, 0 violated, 0 unproven, 0 findings')" -ne 3 ]; then
	echo "FAIL: expected '50 proven, 0 violated, 0 unproven, 0 findings' on all 3 targets"
	exit 1
fi
echo "PASS: 50/50 contracts PROVEN (150/150 across 3 targets) with 0 violated, 0 unproven, 0 findings!"

if [ -x "$HYDRO" ]; then
	echo "=== 4. Hydro FFI Check Importing std/display/intel.hydro ==="
	cat > "$TMP/check_hydro.hydro" <<'EOF'
import "std/display/intel.hydro" as intel

region text
export function check_ffi(
	st: *intel.IntelState,
	out_edid: *u8,
	out_dpcd: *u8
): i64
	local gen: u32 = intel.classify_device(0x8086, 0x7d55)
	local sup: bool = intel.is_supported_device(0x8086, 0x46a6, 0x03)
	local e1: i64 = intel.discover_gop_pipe(st)
	local e2: i64 = intel.flip_surface(st, 0x00400000)
	local g_len, g_err = intel.gmbus_read_edid(st, 5, out_edid, 256)
	local a_len, a_err = intel.dp_aux_xfer(st, 0, 0x900000, out_dpcd, 16, true)
	local e_len, e_err = intel.dp_aux_read_edid(st, 0, out_edid, 256)
	local e3: i64 = intel.dp_aux_read_dpcd(st, 0, out_dpcd)
	local e4: i64 = intel.probe_edid(st)
	if sup then
		return (gen as i64) + e1 + e2 + (g_len as i64) + g_err + (a_len as i64) + a_err + (e_len as i64) + e_err + e3 + e4
	end
	return 0
end
end
EOF
	"$HYDRO" check "$TMP/check_hydro.hydro"
	echo "PASS: ./hydro check succeeded importing & type-checking all 9 public intel functions!"
fi

echo "=== 5. Dual-Arch Runtime MMIO Simulator Suite ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/abi/pci.asm" as pci
import "std/mem.hydro" as mem
import "std/display/edid.hydro" as edid
import "std/display/dpcd.hydro" as dpcd
import "std/display/intel.hydro" as intel

org 0x400000

struct SimPipe, layout=c
	pipeconf: u32
	pipesrc: u32
	frmcount: u32
	plane_ctl: u32
	plane_stride: u32
	plane_surf: u32
	plane_surflive: u32
	vblank_countdown: u32
end
assert SimPipe.SIZE == 32

struct SimDisp, layout=c
	pipes: u8[SimPipe.SIZE * 4]
	plane_surf_writes: u32
	sleep_cnt: u32
	sleep_ns_total: u64
	gmbus0: u32
	gmbus1: u32
	gmbus2: u32
	gmbus4: u32
	gmbus5: u32
	gmbus_conn_pin: u32
	gmbus_pos: u32
	gmbus_rem: u32
	gmbus_stops: u32
	gmbus_naks: u32
	aux_conn_port: u32
	aux_ctl: u32
	aux_data: u32[5]
	aux_i2c_off: u32
	aux_native_defers: u32
	aux_i2c_defers: u32
	aux_i2c_stops: u32
	aux_xfers: u32
	pipe_d_reads: u32
	_pad_ec: u32
	gmbus_edid: u8[256]
	aux_edid: u8[256]
	dpcd_rom: u8[16]
end
assert SimDisp.SIZE == 0x300

struct SimArena, layout=c
	ops: u8[intel.IntelOps.SIZE]
	state: u8[intel.IntelState.SIZE]
	sim: u8[SimDisp.SIZE]
	edid_buf: u8[256]
	edid_info: u8[edid.EdidInfo.SIZE]
	dpcd_buf: u8[16]
	fail_buf: u8[16]
end

BSS_SIZE = SimArena.SIZE
PIN_SENTINEL = 0x13579bdf2468ace0
MSG_PASS_LEN = 130
MSG_FAIL_LEN = 33

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=file_end + BSS_SIZE)

contract host_write
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
end

contract host_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	stack_net 0
	noreturn
end

contract fail_step
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, abi.s0, abi.lr, flags
	stack_max 64
	stack_net 0
	noreturn
end

contract sim_read32
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

contract sim_aux_execute
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract sim_write32
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 192
	stack_net 0
end

contract sim_sleep_ns
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract sim_barrier
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract finalize_edid_checksum
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 0
	stack_net 0
end

contract sim_init_arena
	inputs    abi.arg0, abi.arg1
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract test_pci_classification
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 256
	stack_net 0
end

contract test_gen9_gop_and_flip
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract test_gen12_gmbus_edid
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract test_xe_dp_aux_and_dpcd
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract test_xe2_pipe_d_gop_and_flip
	inputs    abi.arg0
	outputs   none
	clobbers  abi.volatile_gp, flags
	stack_max 1024
	stack_net 0
end

contract run_all_tests
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 1280
	stack_net 0
end

align 4
_start:
if_arch aarch64
	mov x9, sp
	and x9, x9, -16
	mov sp, x9
	movz x28, 0xace0
	movk x28, 0x2468, lsl 16
	movk x28, 0x9bdf, lsl 32
	movk x28, 0x1357, lsl 48
	bl run_all_tests
	movz x9, 0xace0
	movk x9, 0x2468, lsl 16
	movk x9, 0x9bdf, lsl 32
	movk x9, 0x1357, lsl 48
	cmp x28, x9
	b.eq .pin_ok_a64
	mov x0, 99
.pin_ok_a64:
	b host_exit
else
	and rsp, -16
	mov r15, PIN_SENTINEL
	call run_all_tests
	mov rcx, PIN_SENTINEL
	cmp r15, rcx
	je .pin_ok_x64
	mov rax, 99
.pin_ok_x64:
	mov rdi, rax
	call host_exit
end

align 4
host_write:
	do
		sys_trap lsys.SYS_WRITE
		ret
	end

align 4
host_exit:
	do
		sys_trap lsys.SYS_EXIT_GROUP
		ret
	end

align 4
fail_step:
	do
		let code_s @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, align 16
			code_s := a0
			a0 = 2
			addr @a1, msg_fail
			a2 = MSG_FAIL_LEN
			invoke host_write

			addr @t0, bss_base
			movi @t1, SimArena.fail_buf
			t0 += t1

			t1 = 0
			while code_s >=u 100 do
				code_s -= 100
				t1 += 1
			end
			t1 += '0'
			mem8[t0 + 0] = t1

			t1 = 0
			while code_s >=u 10 do
				code_s -= 10
				t1 += 1
			end
			t1 += '0'
			mem8[t0 + 1] = t1

			code_s += '0'
			mem8[t0 + 2] = code_s
			t1 = 10
			mem8[t0 + 3] = t1

			a0 = 2
			a1 := t0
			a2 = 4
			invoke host_write
		end
		a0 = 1
		tail_invoke host_exit
	end

align 4
sim_read32:
	do
		let sim @ abi.arg0, off @ abi.arg1, r0 @ abi.ret0
		let a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, t0 @ abi.t0, t1 @ abi.t1

		// 1. Pipe & Primary Plane Registers (Pipes 0, 1, 2, 3)
		a2 = 0
		while a2 <u 4 do
			a3 := a2
			a3 <<= 12
			t0 := a2
			t0 <<= 5
			t0 += sim

			movi @t1, intel.REG_PIPECONF_BASE
			t1 += a3
			if off == t1 then
				if a2 == 3 then
					t1:32 = mem32[sim + SimDisp.pipe_d_reads]
					t1 += 1
					mem32[sim + SimDisp.pipe_d_reads] = t1:32
				end
				r0:32 = mem32[t0 + SimPipe.pipeconf]
				ret
			end

			movi @t1, intel.REG_PIPESRC_BASE
			t1 += a3
			if off == t1 then
				r0:32 = mem32[t0 + SimPipe.pipesrc]
				ret
			end

			movi @t1, intel.REG_PIPE_FRMCOUNT_BASE
			t1 += a3
			if off == t1 then
				r0:32 = mem32[t0 + SimPipe.frmcount]
				ret
			end

			movi @t1, intel.REG_PLANE_CTL_BASE
			t1 += a3
			if off == t1 then
				r0:32 = mem32[t0 + SimPipe.plane_ctl]
				ret
			end

			movi @t1, intel.REG_PLANE_STRIDE_BASE
			t1 += a3
			if off == t1 then
				r0:32 = mem32[t0 + SimPipe.plane_stride]
				ret
			end

			movi @t1, intel.REG_PLANE_SURF_BASE
			t1 += a3
			if off == t1 then
				r0:32 = mem32[t0 + SimPipe.plane_surf]
				ret
			end

			movi @t1, intel.REG_PLANE_SURFLIVE_BASE
			t1 += a3
			if off == t1 then
				t1:32 = mem32[t0 + SimPipe.vblank_countdown]
				if t1 ~= 0 then
					t1 -= 1
					mem32[t0 + SimPipe.vblank_countdown] = t1:32
					if t1 == 0 then
						a3:32 = mem32[t0 + SimPipe.plane_surf]
						mem32[t0 + SimPipe.plane_surflive] = a3:32
						a3:32 = mem32[t0 + SimPipe.frmcount]
						a3 += 1
						mem32[t0 + SimPipe.frmcount] = a3:32
					end
				end
				r0:32 = mem32[t0 + SimPipe.plane_surflive]
				ret
			end

			a2 += 1
		end

		// 2. PCH GMBUS Registers (0xC5100..0xC5120)
		movi @t0, intel.REG_GMBUS0
		if off == t0 then
			r0:32 = mem32[sim + SimDisp.gmbus0]
			ret
		end
		movi @t0, intel.REG_GMBUS1
		if off == t0 then
			r0:32 = mem32[sim + SimDisp.gmbus1]
			ret
		end
		movi @t0, intel.REG_GMBUS2
		if off == t0 then
			r0:32 = mem32[sim + SimDisp.gmbus2]
			ret
		end
		movi @t0, intel.REG_GMBUS3
		if off == t0 then
			a2:32 = mem32[sim + SimDisp.gmbus_pos]
			a3:32 = mem32[sim + SimDisp.gmbus_rem]
			a4 = 0
			t0 = 0
			while t0 <u 4 do
				if a3 == 0 then
					break
				end
				if a2 <u 256 then
					movi @t1, SimDisp.gmbus_edid
					t1 += sim
					t1 = mem8[t1 + a2]
					match t0
						when 1 then
							t1 <<= 8
						when 2 then
							t1 <<= 16
						when 3 then
							t1 <<= 24
					end
					a4 |= t1
				end
				a2 += 1
				a3 -= 1
				t0 += 1
			end
			mem32[sim + SimDisp.gmbus_pos] = a2:32
			mem32[sim + SimDisp.gmbus_rem] = a3:32
			if a3 == 0 then
				movi @t0, intel.GMBUS_ACTIVE | intel.GMBUS_HW_WAIT_PHASE
				mem32[sim + SimDisp.gmbus2] = t0:32
			end
			r0 := a4
			ret
		end
		movi @t0, intel.REG_GMBUS4
		if off == t0 then
			r0:32 = mem32[sim + SimDisp.gmbus4]
			ret
		end

		// 3. DisplayPort AUX Registers (0x64010 + port * 0x100)
		a2:32 = mem32[sim + SimDisp.aux_conn_port]
		if a2 <u intel.DP_AUX_MAX_PORTS then
			a3 := a2
			a3 <<= 8
			movi @t0, intel.REG_DP_AUX_CTL_BASE
			t0 += a3
			if off == t0 then
				r0:32 = mem32[sim + SimDisp.aux_ctl]
				ret
			end
			t1 := t0
			t1 += 4
			if off >=u t1 then
				t0 := off
				t0 -= t1
				if t0 <u 20 then
					t1 := sim
					t1 += SimDisp.aux_data
					r0:32 = mem32[t1 + t0]
					ret
				end
			end
		end

		// Unconnected DP AUX port CTL reads back timeout error after send
		movi @t0, intel.REG_DP_AUX_CTL_BASE
		movi @t1, intel.REG_DP_AUX_CTL_BASE + 0x500
		if off >=u t0 then
			if off <u t1 then
				a2 := off
				a2 &= 0xff
				if a2 == 0x10 then
					movi @r0, intel.DP_AUX_CTL_DONE | intel.DP_AUX_CTL_TIMEOUT_ERR
					ret
				end
			end
		end

		r0 = 0
		ret
	end

align 4
sim_aux_execute:
	do
		let sim_s @ abi.s0, tx_len @ abi.s1, cmd_s @ abi.s2, addr_s @ abi.s3, req_len @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tx: u8[24], rx: u8[24], rx_len: u64), align 16
			sim_s := a0
			tx_len := a1
			movi @t0, intel.DP_AUX_CTL_MSG_SZ_MASK
			tx_len &= t0
			tx_len >>= intel.DP_AUX_CTL_MSG_SZ_SHIFT

			t0:32 = mem32[sim_s + SimDisp.aux_xfers]
			t0 += 1
			mem32[sim_s + SimDisp.aux_xfers] = t0:32

			// Unpack DATA1..DATA5 big-endian into frame.tx[0..19]
			t0 = 0
			while t0 <u 20 do
				t1 := sim_s
				t1 += SimDisp.aux_data
				a2:32 = mem32[t1 + t0]
				addr_stack @t1, frame.tx
				t1 += t0
				a0 := a2
				a0 >>= 24
				mem8[t1 + 0] = a0
				a0 := a2
				a0 >>= 16
				mem8[t1 + 1] = a0
				a0 := a2
				a0 >>= 8
				mem8[t1 + 2] = a0
				mem8[t1 + 3] = a2
				t0 += 4
			end

			addr_stack @a0, frame.rx
			a1 = 24
			invoke mem.zero

			addr_stack @t1, frame.tx
			cmd_s = mem8[t1 + 0]
			cmd_s >>= 4
			cmd_s &= 0x0f

			addr_s = mem8[t1 + 0]
			addr_s &= 0x0f
			addr_s <<= 16
			t0 = mem8[t1 + 1]
			t0 <<= 8
			addr_s |= t0
			t0 = mem8[t1 + 2]
			addr_s |= t0

			if tx_len >=u 4 then
				req_len = mem8[t1 + 3]
				req_len += 1
			else
				req_len = 0
			end

			// Dispatch Native Read (DPCD)
			if cmd_s == dpcd.AUX_NATIVE_READ then
				t0:32 = mem32[sim_s + SimDisp.aux_native_defers]
				if t0 ~= 0 then
					t0 -= 1
					mem32[sim_s + SimDisp.aux_native_defers] = t0:32
					addr_stack @t1, frame.rx
					t0 = dpcd.AUX_DEFER << 4
					mem8[t1 + 0] = t0
					t0 = 1
					mem64[stack + frame.rx_len] = t0
					goto .pack_reply
				end

				addr_stack @t1, frame.rx
				t0 = dpcd.AUX_ACK << 4
				mem8[t1 + 0] = t0
				t0 = 0
				while t0 <u req_len do
					a0 := addr_s
					a0 += t0
					if a0 <u 16 then
						movi @a1, SimDisp.dpcd_rom
						a1 += sim_s
						a2 = mem8[a1 + a0]
					else
						a2 = 0
					end
					addr_stack @t1, frame.rx
					a0 := t0
					a0 += 1
					mem8[t1 + a0] = a2
					t0 += 1
				end
				t0 := req_len
				t0 += 1
				mem64[stack + frame.rx_len] = t0
				goto .pack_reply
			end

			// Dispatch I2C-over-AUX (DDC 0x50)
			if addr_s ~= dpcd.DDC_EDID_ADDR then
				addr_stack @t1, frame.rx
				t0 = dpcd.AUX_NACK << 6
				mem8[t1 + 0] = t0
				t0 = 1
				mem64[stack + frame.rx_len] = t0
				goto .pack_reply
			end

			if req_len == 0 then
				t0:32 = mem32[sim_s + SimDisp.aux_i2c_stops]
				t0 += 1
				mem32[sim_s + SimDisp.aux_i2c_stops] = t0:32
				addr_stack @t1, frame.rx
				t0 = 0
				mem8[t1 + 0] = t0
				t0 = 1
				mem64[stack + frame.rx_len] = t0
				goto .pack_reply
			end

			t0 := cmd_s
			t0 &= 1
			if t0 == 0 then
				addr_stack @t1, frame.tx
				t0 = mem8[t1 + 4]
				mem32[sim_s + SimDisp.aux_i2c_off] = t0:32
				addr_stack @t1, frame.rx
				t0 = 0
				mem8[t1 + 0] = t0
				t0 = 1
				mem64[stack + frame.rx_len] = t0
				goto .pack_reply
			else
				t0:32 = mem32[sim_s + SimDisp.aux_i2c_defers]
				if t0 ~= 0 then
					t0 -= 1
					mem32[sim_s + SimDisp.aux_i2c_defers] = t0:32
					addr_stack @t1, frame.rx
					t0 = dpcd.AUX_DEFER << 6
					mem8[t1 + 0] = t0
					t0 = 1
					mem64[stack + frame.rx_len] = t0
					goto .pack_reply
				end

				addr_stack @t1, frame.rx
				t0 = 0
				mem8[t1 + 0] = t0

				a2:32 = mem32[sim_s + SimDisp.aux_i2c_off]
				t0 = 0
				while t0 <u req_len do
					if a2 <u 256 then
						movi @a1, SimDisp.aux_edid
						a1 += sim_s
						a0 = mem8[a1 + a2]
					else
						a0 = 0
					end
					addr_stack @t1, frame.rx
					a1 := t0
					a1 += 1
					mem8[t1 + a1] = a0
					a2 += 1
					t0 += 1
				end
				mem32[sim_s + SimDisp.aux_i2c_off] = a2:32
				t0 := req_len
				t0 += 1
				mem64[stack + frame.rx_len] = t0
			end

		.pack_reply:
			t0 = 0
			while t0 <u 20 do
				addr_stack @t1, frame.rx
				t1 += t0
				a2 = mem8[t1 + 0]
				a2 <<= 24
				a0 = mem8[t1 + 1]
				a0 <<= 16
				a2 |= a0
				a0 = mem8[t1 + 2]
				a0 <<= 8
				a2 |= a0
				a0 = mem8[t1 + 3]
				a2 |= a0

				t1 := sim_s
				t1 += SimDisp.aux_data
				mem32[t1 + t0] = a2:32
				t0 += 4
			end

			movi @t0, intel.DP_AUX_CTL_DONE
			t1 = mem64[stack + frame.rx_len]
			t1 <<= intel.DP_AUX_CTL_MSG_SZ_SHIFT
			t0 |= t1
			mem32[sim_s + SimDisp.aux_ctl] = t0:32
		end
		ret
	end

align 4
sim_write32:
	do
		let sim_s @ abi.s0
		let sim @ abi.arg0, off @ abi.arg1, val @ abi.arg2
		let a3 @ abi.arg3, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, align 16
			sim_s := sim
			movi @t0, 0xffffffff
			val &= t0

			// 1. Pipe PLANE_SURF writes (Pipes 0, 1, 2, 3)
			a3 = 0
			while a3 <u 4 do
				t0 := a3
				t0 <<= 12
				movi @t1, intel.REG_PLANE_SURF_BASE
				t1 += t0
				if off == t1 then
					t0 := a3
					t0 <<= 5
					t0 += sim_s
					movi @t1, intel.PLANE_SURF_ADDR_MASK
					val &= t1
					mem32[t0 + SimPipe.plane_surf] = val:32
					t1 = 3
					mem32[t0 + SimPipe.vblank_countdown] = t1:32
					t1:32 = mem32[sim_s + SimDisp.plane_surf_writes]
					t1 += 1
					mem32[sim_s + SimDisp.plane_surf_writes] = t1:32
					goto .done
				end
				a3 += 1
			end

			// 2. PCH GMBUS Registers
			movi @t0, intel.REG_GMBUS0
			if off == t0 then
				mem32[sim_s + SimDisp.gmbus0] = val:32
				if val == 0 then
					t0 = 0
					mem32[sim_s + SimDisp.gmbus2] = t0:32
				end
				goto .done
			end
			movi @t0, intel.REG_GMBUS4
			if off == t0 then
				mem32[sim_s + SimDisp.gmbus4] = val:32
				goto .done
			end
			movi @t0, intel.REG_GMBUS5
			if off == t0 then
				mem32[sim_s + SimDisp.gmbus5] = val:32
				goto .done
			end
			movi @t0, intel.REG_GMBUS1
			if off == t0 then
				mem32[sim_s + SimDisp.gmbus1] = val:32

				movi @t0, intel.GMBUS_SW_CLR_INT
				t0 &= val
				if t0 ~= 0 then
					t0 = 0
					mem32[sim_s + SimDisp.gmbus2] = t0:32
					goto .done
				end

				movi @t0, intel.GMBUS_CYCLE_STOP
				t0 &= val
				if t0 ~= 0 then
					t0 = 0
					mem32[sim_s + SimDisp.gmbus2] = t0:32
					t0:32 = mem32[sim_s + SimDisp.gmbus_stops]
					t0 += 1
					mem32[sim_s + SimDisp.gmbus_stops] = t0:32
					goto .done
				end

				movi @t0, intel.GMBUS_SW_RDY | intel.GMBUS_CYCLE_INDEX
				t1 := val
				t1 &= t0
				if t1 == t0 then
					t0:32 = mem32[sim_s + SimDisp.gmbus0]
					t0 &= intel.GMBUS_PIN_MASK
					t1:32 = mem32[sim_s + SimDisp.gmbus_conn_pin]
					a3 := val
					a3 >>= 1
					a3 &= 0x7f
					if t0 ~= t1 then
						movi @t0, intel.GMBUS_SATOER
						mem32[sim_s + SimDisp.gmbus2] = t0:32
						t0:32 = mem32[sim_s + SimDisp.gmbus_naks]
						t0 += 1
						mem32[sim_s + SimDisp.gmbus_naks] = t0:32
						goto .done
					end
					if a3 ~= dpcd.DDC_EDID_ADDR then
						movi @t0, intel.GMBUS_SATOER
						mem32[sim_s + SimDisp.gmbus2] = t0:32
						t0:32 = mem32[sim_s + SimDisp.gmbus_naks]
						t0 += 1
						mem32[sim_s + SimDisp.gmbus_naks] = t0:32
						goto .done
					end

					t0 := val
					t0 >>= 8
					t0 &= 0xff
					mem32[sim_s + SimDisp.gmbus_pos] = t0:32

					t0 := val
					t0 >>= 16
					t0 &= 0x1ff
					mem32[sim_s + SimDisp.gmbus_rem] = t0:32

					movi @t0, intel.GMBUS_ACTIVE | intel.GMBUS_HW_RDY
					mem32[sim_s + SimDisp.gmbus2] = t0:32
				end
				goto .done
			end

			// 3. DisplayPort AUX Channel Writes
			a3:32 = mem32[sim_s + SimDisp.aux_conn_port]
			if a3 <u intel.DP_AUX_MAX_PORTS then
				t0 := a3
				t0 <<= 8
				movi @t1, intel.REG_DP_AUX_CTL_BASE
				t1 += t0
				if off == t1 then
					movi @t0, intel.DP_AUX_CTL_SEND_BUSY
					t0 &= val
					if t0 ~= 0 then
						sim := sim_s
						off := val
						invoke sim_aux_execute
					else
						t0:32 = mem32[sim_s + SimDisp.aux_ctl]
						t1 := val
						t1:32 = ~t1:32
						t0 &= t1
						mem32[sim_s + SimDisp.aux_ctl] = t0:32
					end
					goto .done
				end

				t1 += 4
				if off >=u t1 then
					t0 := off
					t0 -= t1
					if t0 <u 20 then
						t1 := sim_s
						t1 += SimDisp.aux_data
						mem32[t1 + t0] = val:32
					end
				end
			end
		.done:
		end
		ret
	end

align 4
sim_sleep_ns:
	do
		let sim @ abi.arg0, dt @ abi.arg1, t0 @ abi.t0
		t0:32 = mem32[sim + SimDisp.sleep_cnt]
		t0 += 1
		mem32[sim + SimDisp.sleep_cnt] = t0:32
		t0 = mem64[sim + SimDisp.sleep_ns_total]
		t0 += dt
		mem64[sim + SimDisp.sleep_ns_total] = t0
		ret
	end

align 4
sim_barrier:
	do
		ret
	end

align 4
finalize_edid_checksum:
	do
		let blk @ abi.arg0, i @ abi.arg1, sum @ abi.arg2, b @ abi.arg3
		sum = 0
		i = 0
		while i <u 127 do
			b = mem8[blk + i]
			sum += b
			i += 1
		end
		b = 0
		b -= sum
		b &= 0xff
		mem8[blk + 127] = b
		ret
	end

align 4
sim_init_arena:
	do
		let arena_s @ abi.s0, dev_s @ abi.s1
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, align 16
			arena_s := a0
			dev_s := a1

			a0 := arena_s
			movi @a1, SimArena.SIZE
			invoke mem.zero

			t0 := arena_s
			addr @t1, sim_read32
			mem64[t0 + intel.IntelOps.read32] = t1
			addr @t1, sim_write32
			mem64[t0 + intel.IntelOps.write32] = t1
			addr @t1, sim_sleep_ns
			mem64[t0 + intel.IntelOps.sleep_ns] = t1
			addr @t1, sim_barrier
			mem64[t0 + intel.IntelOps.barrier] = t1

			t0 := arena_s
			movi @t1, SimArena.sim
			t0 += t1
			t1 = 0xff
			mem32[t0 + SimDisp.aux_conn_port] = t1:32

			t0 := arena_s
			movi @t1, SimArena.state
			t0 += t1
			mem64[t0 + intel.IntelState.ops] = arena_s
			t1 := arena_s
			movi @a0, SimArena.sim
			t1 += a0
			mem64[t0 + intel.IntelState.io_ctx] = t1
			movi @a0, intel.PCI_VENDOR_ID
			mem16[t0 + intel.IntelState.vendor_id] = a0
			mem16[t0 + intel.IntelState.device_id] = dev_s

			movi @a0, intel.PCI_VENDOR_ID
			a1 := dev_s
			invoke intel.classify_device
			t0 := arena_s
			movi @t1, SimArena.state
			t0 += t1
			mem32[t0 + intel.IntelState.gen] = r0:32
		end
		ret
	end

// Suite 0: PCI Device ID Generation Classification (Gen9 / Gen11 / Gen12 / Xe / Xe2 / Xe3)
align 4
test_pci_classification:
	do
		let i_s @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, align 16
			i_s = 0
			while i_s <u 28 do
				addr @t0, pci_test_vectors
				t1 := i_s
				t1 <<= 2
				movi @a0, intel.PCI_VENDOR_ID
				a1 = mem16[t0 + t1]
				invoke intel.classify_device
				addr @t0, pci_test_vectors
				t1 := i_s
				t1 <<= 2
				t1 += 2
				a2 = mem16[t0 + t1]
				if r0 ~= a2 then
					a0 = 10
					a0 += i_s
					invoke fail_step
				end

				addr @t0, pci_test_vectors
				t1 := i_s
				t1 <<= 2
				movi @a0, intel.PCI_VENDOR_ID
				a1 = mem16[t0 + t1]
				a2 = pci.CLASS_DISPLAY
				invoke intel.is_supported_device
				if r0 ~= 1 then
					a0 = 60
					a0 += i_s
					invoke fail_step
				end
				i_s += 1
			end

			movi @a0, 0x10de
			movi @a1, 0x1912
			invoke intel.classify_device
			if r0 ~= intel.GEN_UNKNOWN then
				a0 = 50
				invoke fail_step
			end

			movi @a0, 0x1002
			movi @a1, 0x7d55
			a2 = pci.CLASS_DISPLAY
			invoke intel.is_supported_device
			if r0 ~= 0 then
				a0 = 51
				invoke fail_step
			end

			movi @a0, intel.PCI_VENDOR_ID
			movi @a1, 0x1234
			invoke intel.classify_device
			if r0 ~= intel.GEN_UNKNOWN then
				a0 = 52
				invoke fail_step
			end

			movi @a0, intel.PCI_VENDOR_ID
			movi @a1, 0x46a6
			a2 = pci.CLASS_NETWORK
			invoke intel.is_supported_device
			if r0 ~= 0 then
				a0 = 53
				invoke fail_step
			end

			// Broadwell (0x1616) uses legacy byte stride, below Gen9 Universal Plane floor
			movi @a0, intel.PCI_VENDOR_ID
			movi @a1, 0x1616
			invoke intel.classify_device
			if r0 ~= intel.GEN_UNKNOWN then
				a0 = 54
				invoke fail_step
			end
		end
		ret
	end

// Suite 1: Intel Gen9 (Skylake 0x1912) GOP Pipe A Discovery & Atomic Page-Flip
align 4
test_gen9_gop_and_flip:
	do
		let arena_s @ abi.s0, st_s @ abi.s1, sim_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			arena_s := a0
			st_s := arena_s
			movi @t0, SimArena.state
			st_s += t0
			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			// Negative check: zeroed IntelState (ops == 0) must return ERR_INVALID without crashing
			a0 := st_s
			movi @a1, intel.IntelState.SIZE
			invoke mem.zero
			t0 = 1
			mem32[st_s + intel.IntelState.pipe_active] = t0:32

			a0 := st_s
			movi @a1, 0x00400000
			invoke intel.flip_surface
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 90
				invoke fail_step
			end

			a0 := st_s
			a1 = 0
			movi @a2, (dpcd.AUX_NATIVE_READ << 20) | dpcd.DPCD_REV
			a3 := arena_s
			movi @t0, SimArena.dpcd_buf
			a3 += t0
			a4 = 16
			a5 = 1
			invoke intel.dp_aux_xfer
			t0 = intel.ERR_INVALID
			if r1 ~= t0 then
				a0 = 91
				invoke fail_step
			end

			a0 := st_s
			invoke intel.discover_gop_pipe
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 92
				invoke fail_step
			end

			a0 := st_s
			a1 = 5
			a2 := arena_s
			movi @t0, SimArena.edid_buf
			a2 += t0
			a3 = 256
			invoke intel.gmbus_read_edid
			t0 = intel.ERR_INVALID
			if r1 ~= t0 then
				a0 = 93
				invoke fail_step
			end

			a0 := st_s
			a1 = 0
			a2 := arena_s
			movi @t0, SimArena.edid_buf
			a2 += t0
			a3 = 256
			invoke intel.dp_aux_read_edid
			t0 = intel.ERR_INVALID
			if r1 ~= t0 then
				a0 = 94
				invoke fail_step
			end

			a0 := st_s
			a1 = 0
			a2 := arena_s
			movi @t0, SimArena.dpcd_buf
			a2 += t0
			invoke intel.dp_aux_read_dpcd
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 95
				invoke fail_step
			end

			a0 := st_s
			invoke intel.probe_edid
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 96
				invoke fail_step
			end

			// Negative check: ops.read32 == 0 and ops.write32 == 0 must return ERR_INVALID
			a0 := arena_s
			movi @a1, 0x1912
			invoke sim_init_arena
			t0 = 1
			mem32[st_s + intel.IntelState.pipe_active] = t0:32

			t0 = 0
			mem64[arena_s + intel.IntelOps.read32] = t0
			a0 := st_s
			movi @a1, 0x00400000
			invoke intel.flip_surface
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 97
				invoke fail_step
			end

			a0 := st_s
			a1 = 0
			movi @a2, (dpcd.AUX_NATIVE_READ << 20) | dpcd.DPCD_REV
			a3 := arena_s
			movi @t0, SimArena.dpcd_buf
			a3 += t0
			a4 = 16
			a5 = 1
			invoke intel.dp_aux_xfer
			t0 = intel.ERR_INVALID
			if r1 ~= t0 then
				a0 = 88
				invoke fail_step
			end

			addr @t0, sim_read32
			mem64[arena_s + intel.IntelOps.read32] = t0
			t0 = 0
			mem64[arena_s + intel.IntelOps.write32] = t0
			a0 := st_s
			movi @a1, 0x00400000
			invoke intel.flip_surface
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 89
				invoke fail_step
			end

			a0 := arena_s
			movi @a1, 0x1912
			invoke sim_init_arena

			t0:32 = mem32[st_s + intel.IntelState.gen]
			if t0 ~= intel.GEN_9 then
				a0 = 100
				invoke fail_step
			end

			// Negative check: discover_gop_pipe on empty pipes -> ERR_NOT_FOUND
			// Also verify Gen9 never touches Pipe D MMIO (pipe_d_reads == 0)
			a0 := st_s
			invoke intel.discover_gop_pipe
			t0 = intel.ERR_NOT_FOUND
			if r0 ~= t0 then
				a0 = 98
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimDisp.pipe_d_reads]
			if t0 ~= 0 then
				a0 = 87
				invoke fail_step
			end

			// Negative check: flip_surface with inactive pipe -> ERR_INVALID
			a0 := st_s
			movi @a1, 0x00400000
			invoke intel.flip_surface
			t0 = intel.ERR_INVALID
			if r0 ~= t0 then
				a0 = 99
				invoke fail_step
			end

			// Configure UEFI GOP live Pipe A: 2560x1600, stride=160*64=10240, surf=0x00400000, frm=42
			movi @t0, intel.PIPECONF_ENABLE | intel.PIPECONF_STATE
			mem32[sim_s + SimPipe.pipeconf] = t0:32
			movi @t0, ((2560 - 1) << 16) | (1600 - 1)
			mem32[sim_s + SimPipe.pipesrc] = t0:32
			t0 = 42
			mem32[sim_s + SimPipe.frmcount] = t0:32
			movi @t0, intel.PLANE_CTL_ENABLE | (4 << 24)
			mem32[sim_s + SimPipe.plane_ctl] = t0:32
			t0 = 160
			mem32[sim_s + SimPipe.plane_stride] = t0:32
			movi @t0, 0x00400000
			mem32[sim_s + SimPipe.plane_surf] = t0:32
			mem32[sim_s + SimPipe.plane_surflive] = t0:32

			a0 := st_s
			invoke intel.discover_gop_pipe
			if r0 ~= intel.OK then
				a0 = 101
				invoke fail_step
			end

			t0:32 = mem32[st_s + intel.IntelState.pipe_active]
			if t0 ~= 1 then
				a0 = 102
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.active_pipe]
			if t0 ~= 0 then
				a0 = 103
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.width]
			movi @t1, 2560
			if t0 ~= t1 then
				a0 = 104
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.height]
			movi @t1, 1600
			if t0 ~= t1 then
				a0 = 105
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.stride_bytes]
			movi @t1, 10240
			if t0 ~= t1 then
				a0 = 106
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.surf_addr]
			movi @t1, 0x00400000
			if t0 ~= t1 then
				a0 = 107
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 42 then
				a0 = 108
				invoke fail_step
			end

			// Atomic VBlank Page-Flip #1: 0x00400000 -> 0x01800000 (masking low 12 bits)
			a0 := st_s
			movi @a1, 0x01800123
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 109
				invoke fail_step
			end

			t0:32 = mem32[st_s + intel.IntelState.surf_addr]
			movi @t1, 0x01800000
			if t0 ~= t1 then
				a0 = 110
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimPipe.plane_surflive]
			movi @t1, 0x01800000
			if t0 ~= t1 then
				a0 = 111
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 43 then
				a0 = 112
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.flip_count]
			if t0 ~= 1 then
				a0 = 113
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimDisp.sleep_cnt]
			if t0 <u 2 then
				a0 = 114
				invoke fail_step
			end

			// Atomic VBlank Page-Flip #2 (back-buffer swap) & #3 (same-buffer VBlank sync)
			a0 := st_s
			movi @a1, 0x02400000
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 115
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 44 then
				a0 = 116
				invoke fail_step
			end

			a0 := st_s
			movi @a1, 0x02400000
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 117
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 45 then
				a0 = 118
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.flip_count]
			if t0 ~= 3 then
				a0 = 119
				invoke fail_step
			end

			// Reject >32-bit GGTT surface address with ERR_RANGE
			a0 := st_s
			movi @a1, 0x100400000
			invoke intel.flip_surface
			t0 = intel.ERR_RANGE
			if r0 ~= t0 then
				a0 = 120
				invoke fail_step
			end
		end
		ret
	end

// Suite 2: Intel Gen12 (Alder Lake 0x46A6) Pipe B Flip + GMBUS I2C EDID Read
align 4
test_gen12_gmbus_edid:
	do
		let arena_s @ abi.s0, st_s @ abi.s1, sim_s @ abi.s2, info_s @ abi.s3
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			arena_s := a0
			st_s := arena_s
			movi @t0, SimArena.state
			st_s += t0
			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			a0 := arena_s
			movi @a1, 0x46a6
			invoke sim_init_arena

			t0:32 = mem32[st_s + intel.IntelState.gen]
			if t0 ~= intel.GEN_12 then
				a0 = 200
				invoke fail_step
			end

			// Configure active Pipe B (1) on Gen12: 1920x1080, stride=120*64=7680, surf=0x03000000
			t1 := sim_s
			t1 += SimPipe.SIZE
			movi @t0, intel.PIPECONF_ENABLE | intel.PIPECONF_STATE
			mem32[t1 + SimPipe.pipeconf] = t0:32
			movi @t0, ((1920 - 1) << 16) | (1080 - 1)
			mem32[t1 + SimPipe.pipesrc] = t0:32
			t0 = 100
			mem32[t1 + SimPipe.frmcount] = t0:32
			movi @t0, intel.PLANE_CTL_ENABLE | (4 << 24)
			mem32[t1 + SimPipe.plane_ctl] = t0:32
			t0 = 120
			mem32[t1 + SimPipe.plane_stride] = t0:32
			movi @t0, 0x03000000
			mem32[t1 + SimPipe.plane_surf] = t0:32
			mem32[t1 + SimPipe.plane_surflive] = t0:32

			a0 := st_s
			invoke intel.discover_gop_pipe
			if r0 ~= intel.OK then
				a0 = 201
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.active_pipe]
			if t0 ~= 1 then
				a0 = 202
				invoke fail_step
			end

			a0 := st_s
			movi @a1, 0x04000000
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 203
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 101 then
				a0 = 204
				invoke fail_step
			end

			// Load 128-byte VESA EDID 1.4 ("SAPH-GMBUS", 2560x1600 @ 60.000 Hz) onto GMBUS pin pair 5
			a0 := sim_s
			movi @t0, SimDisp.gmbus_edid
			a0 += t0
			addr @a1, edid_gmbus_tmpl
			a2 = 128
			invoke mem.copy

			a0 := sim_s
			movi @t0, SimDisp.gmbus_edid
			a0 += t0
			invoke finalize_edid_checksum

			t0 = 5
			mem32[sim_s + SimDisp.gmbus_conn_pin] = t0:32

			// 1. Unconnected pin pair 4 MUST return ERR_IO (GMBUS NAK) and recover cleanly
			a0 := st_s
			a1 = 4
			a2 := arena_s
			movi @t0, SimArena.edid_buf
			a2 += t0
			a3 = 256
			invoke intel.gmbus_read_edid
			t0 = intel.ERR_IO
			if r1 ~= t0 then
				a0 = 205
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimDisp.gmbus_naks]
			if t0 ~= 1 then
				a0 = 206
				invoke fail_step
			end

			// 2. Connected pin pair 5 MUST read 128 bytes cleanly & issue CYCLE_STOP
			a0 := st_s
			a1 = 5
			a2 := arena_s
			movi @t0, SimArena.edid_buf
			a2 += t0
			a3 = 256
			invoke intel.gmbus_read_edid
			if r1 ~= intel.OK then
				a0 = 207
				invoke fail_step
			end
			if r0 ~= 128 then
				a0 = 208
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimDisp.gmbus_stops]
			if t0 ~= 1 then
				a0 = 209
				invoke fail_step
			end

			// 3. Parse harvested EDID via std/display/edid.hydro
			info_s := arena_s
			movi @t0, SimArena.edid_info
			info_s += t0

			a0 := arena_s
			movi @t0, SimArena.edid_buf
			a0 += t0
			a1 = 128
			a2 := info_s
			a3 = 0
			a4 = 0
			invoke edid.parse
			if r0 ~= 1 then
				a0 = 210
				invoke fail_step
			end

			t0 = mem8[info_s + edid.EdidInfo.valid]
			if t0 ~= 1 then
				a0 = 211
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.width]
			movi @t1, 2560
			if t0 ~= t1 then
				a0 = 212
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.height]
			movi @t1, 1600
			if t0 ~= t1 then
				a0 = 213
				invoke fail_step
			end
			t0:32 = mem32[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.refresh_mhz]
			movi @t1, 60000
			if t0 ~= t1 then
				a0 = 214
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.width_mm]
			movi @t1, 300
			if t0 ~= t1 then
				a0 = 215
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.height_mm]
			movi @t1, 188
			if t0 ~= t1 then
				a0 = 216
				invoke fail_step
			end

			a0 := info_s
			a0 += edid.EdidInfo.name
			addr @a1, name_gmbus
			a2 = 11
			invoke mem.eq
			if r0 ~= 1 then
				a0 = 217
				invoke fail_step
			end

			// 4. End-to-end probe_edid falls back cleanly to GMBUS pin 5 and clears stale has_dpcd
			t0 = 1
			mem32[st_s + intel.IntelState.has_dpcd] = t0:32
			a0 := st_s
			invoke intel.probe_edid
			if r0 ~= intel.OK then
				a0 = 218
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.edid_source]
			if t0 ~= intel.EDID_SRC_GMBUS then
				a0 = 219
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.edid_port]
			if t0 ~= 5 then
				a0 = 220
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.has_dpcd]
			if t0 ~= 0 then
				a0 = 221
				invoke fail_step
			end
		end
		ret
	end

// Suite 3: Intel Xe (Meteor Lake 0x7D55) DP AUX EDID (DEFER retry) + DPCD Read
align 4
test_xe_dp_aux_and_dpcd:
	do
		let arena_s @ abi.s0, st_s @ abi.s1, sim_s @ abi.s2, info_s @ abi.s3, dpcd_s @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			arena_s := a0
			st_s := arena_s
			movi @t0, SimArena.state
			st_s += t0
			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			a0 := arena_s
			movi @a1, 0x7d55
			invoke sim_init_arena

			t0:32 = mem32[st_s + intel.IntelState.gen]
			if t0 ~= intel.GEN_XE then
				a0 = 300
				invoke fail_step
			end

			// Configure active Pipe C (2): 3840x2160, stride=240*64=15360, surf=0x08000000
			t1 := sim_s
			t1 += SimPipe.SIZE * 2
			movi @t0, intel.PIPECONF_ENABLE | intel.PIPECONF_STATE
			mem32[t1 + SimPipe.pipeconf] = t0:32
			movi @t0, ((3840 - 1) << 16) | (2160 - 1)
			mem32[t1 + SimPipe.pipesrc] = t0:32
			t0 = 7
			mem32[t1 + SimPipe.frmcount] = t0:32
			movi @t0, intel.PLANE_CTL_ENABLE | (4 << 24)
			mem32[t1 + SimPipe.plane_ctl] = t0:32
			t0 = 240
			mem32[t1 + SimPipe.plane_stride] = t0:32
			movi @t0, 0x08000000
			mem32[t1 + SimPipe.plane_surf] = t0:32
			mem32[t1 + SimPipe.plane_surflive] = t0:32

			a0 := st_s
			invoke intel.discover_gop_pipe
			if r0 ~= intel.OK then
				a0 = 301
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.active_pipe]
			if t0 ~= 2 then
				a0 = 302
				invoke fail_step
			end
			a0 := st_s
			movi @a1, 0x0a000000
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 303
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 8 then
				a0 = 304
				invoke fail_step
			end

			// Connect DP AUX Port A (0) with DP 1.4 HBR3 4-lane DPCD + "SAPH-DPAUX" 4K60 EDID
			t0 = 0
			mem32[sim_s + SimDisp.aux_conn_port] = t0:32

			// Inject 1 native DEFER + 2 I2C-over-AUX DEFERs
			t0 = 1
			mem32[sim_s + SimDisp.aux_native_defers] = t0:32
			t0 = 2
			mem32[sim_s + SimDisp.aux_i2c_defers] = t0:32

			a0 := sim_s
			movi @t0, SimDisp.dpcd_rom
			a0 += t0
			addr @a1, dpcd_hbr3_4lane
			a2 = 16
			invoke mem.copy

			a0 := sim_s
			movi @t0, SimDisp.aux_edid
			a0 += t0
			addr @a1, edid_dpaux_tmpl
			a2 = 128
			invoke mem.copy

			a0 := sim_s
			movi @t0, SimDisp.aux_edid
			a0 += t0
			invoke finalize_edid_checksum

			// 1. Read DPCD 0x0000..0x000F via native DP AUX (surviving 1 DEFER + dirty upper u32 port bits)
			dpcd_s := arena_s
			movi @t0, SimArena.dpcd_buf
			dpcd_s += t0

			a0 := st_s
			movi @a1, 0xdeadbeef00000000
			a2 := dpcd_s
			invoke intel.dp_aux_read_dpcd
			if r0 ~= intel.OK then
				a0 = 305
				invoke fail_step
			end

			t0 = mem8[dpcd_s + dpcd.DPCD_REV]
			if t0 ~= 0x14 then
				a0 = 306
				invoke fail_step
			end
			t0 = mem8[dpcd_s + dpcd.MAX_LINK_RATE]
			if t0 ~= dpcd.RATE_HBR3 then
				a0 = 307
				invoke fail_step
			end
			t0 = mem8[dpcd_s + dpcd.MAX_LANE_COUNT]
			t0 &= 0x1f
			if t0 ~= 4 then
				a0 = 308
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.dpcd_link_kbps]
			movi @t1, 8100000
			if t0 ~= t1 then
				a0 = 309
				invoke fail_step
			end

			// 2. Read 128-byte EDID via DP AUX I2C-over-AUX (surviving 2 I2C DEFER retries + dirty upper u32 port bits)
			a0 := st_s
			movi @a1, 0x1234567800000000
			a2 := arena_s
			movi @t0, SimArena.edid_buf
			a2 += t0
			a3 = 256
			invoke intel.dp_aux_read_edid
			if r1 ~= intel.OK then
				a0 = 310
				invoke fail_step
			end
			if r0 ~= 128 then
				a0 = 311
				invoke fail_step
			end

			t0:32 = mem32[st_s + intel.IntelState.aux_defer_count]
			if t0 ~= 3 then
				a0 = 312
				invoke fail_step
			end
			t0:32 = mem32[sim_s + SimDisp.aux_i2c_stops]
			if t0 ~= 1 then
				a0 = 313
				invoke fail_step
			end

			// 3. Parse harvested DP AUX EDID via std/display/edid.hydro
			info_s := arena_s
			movi @t0, SimArena.edid_info
			info_s += t0

			a0 := arena_s
			movi @t0, SimArena.edid_buf
			a0 += t0
			a1 = 128
			a2 := info_s
			a3 = 0
			a4 = 0
			invoke edid.parse
			if r0 ~= 1 then
				a0 = 314
				invoke fail_step
			end

			t0 = mem16[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.width]
			movi @t1, 3840
			if t0 ~= t1 then
				a0 = 315
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.height]
			movi @t1, 2160
			if t0 ~= t1 then
				a0 = 316
				invoke fail_step
			end
			t0:32 = mem32[info_s + edid.EdidInfo.pref_mode + edid.EdidMode.refresh_mhz]
			movi @t1, 60000
			if t0 ~= t1 then
				a0 = 317
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.width_mm]
			movi @t1, 597
			if t0 ~= t1 then
				a0 = 318
				invoke fail_step
			end
			t0 = mem16[info_s + edid.EdidInfo.height_mm]
			movi @t1, 336
			if t0 ~= t1 then
				a0 = 319
				invoke fail_step
			end

			a0 := info_s
			a0 += edid.EdidInfo.name
			addr @a1, name_dpaux
			a2 = 11
			invoke mem.eq
			if r0 ~= 1 then
				a0 = 320
				invoke fail_step
			end

			// 4. End-to-end probe_edid on Xe Meteor Lake selects DP AUX Port A directly
			a0 := st_s
			invoke intel.probe_edid
			if r0 ~= intel.OK then
				a0 = 321
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.edid_source]
			if t0 ~= intel.EDID_SRC_DP_AUX then
				a0 = 322
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.edid_port]
			if t0 ~= 0 then
				a0 = 323
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.has_edid]
			if t0 ~= 1 then
				a0 = 324
				invoke fail_step
			end
		end
		ret
	end

// Suite 4: Intel Xe2 (Arc Battlemage 0xE20B) Pipe D GOP Takeover & Atomic Flip
align 4
test_xe2_pipe_d_gop_and_flip:
	do
		let arena_s @ abi.s0, st_s @ abi.s1, sim_s @ abi.s2
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1

		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			arena_s := a0
			st_s := arena_s
			movi @t0, SimArena.state
			st_s += t0
			sim_s := arena_s
			movi @t0, SimArena.sim
			sim_s += t0

			a0 := arena_s
			movi @a1, 0xe20b
			invoke sim_init_arena

			t0:32 = mem32[st_s + intel.IntelState.gen]
			if t0 ~= intel.GEN_XE2 then
				a0 = 400
				invoke fail_step
			end

			// Configure UEFI GOP live Pipe D (3): 3440x1440, stride=220*64=14080, surf=0x0c000000, frm=19
			t1 := sim_s
			t1 += SimPipe.SIZE * 3
			movi @t0, intel.PIPECONF_ENABLE | intel.PIPECONF_STATE
			mem32[t1 + SimPipe.pipeconf] = t0:32
			movi @t0, ((3440 - 1) << 16) | (1440 - 1)
			mem32[t1 + SimPipe.pipesrc] = t0:32
			t0 = 19
			mem32[t1 + SimPipe.frmcount] = t0:32
			movi @t0, intel.PLANE_CTL_ENABLE | (4 << 24)
			mem32[t1 + SimPipe.plane_ctl] = t0:32
			t0 = 220
			mem32[t1 + SimPipe.plane_stride] = t0:32
			movi @t0, 0x0c000000
			mem32[t1 + SimPipe.plane_surf] = t0:32
			mem32[t1 + SimPipe.plane_surflive] = t0:32

			a0 := st_s
			invoke intel.discover_gop_pipe
			if r0 ~= intel.OK then
				a0 = 401
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.pipe_active]
			if t0 ~= 1 then
				a0 = 402
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.active_pipe]
			if t0 ~= 3 then
				a0 = 403
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.width]
			movi @t1, 3440
			if t0 ~= t1 then
				a0 = 404
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.height]
			movi @t1, 1440
			if t0 ~= t1 then
				a0 = 405
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.stride_bytes]
			movi @t1, 14080
			if t0 ~= t1 then
				a0 = 406
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.surf_addr]
			movi @t1, 0x0c000000
			if t0 ~= t1 then
				a0 = 407
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 19 then
				a0 = 408
				invoke fail_step
			end

			// Atomic VBlank Page-Flip on Pipe D: 0x0c000000 -> 0x0e000000
			a0 := st_s
			movi @a1, 0x0e000000
			invoke intel.flip_surface
			if r0 ~= intel.OK then
				a0 = 409
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.surf_addr]
			movi @t1, 0x0e000000
			if t0 ~= t1 then
				a0 = 410
				invoke fail_step
			end
			t1 := sim_s
			t1 += SimPipe.SIZE * 3
			t0:32 = mem32[t1 + SimPipe.plane_surflive]
			movi @t1, 0x0e000000
			if t0 ~= t1 then
				a0 = 411
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.frame_count]
			if t0 ~= 20 then
				a0 = 412
				invoke fail_step
			end
			t0:32 = mem32[st_s + intel.IntelState.flip_count]
			if t0 ~= 1 then
				a0 = 413
				invoke fail_step
			end
		end
		ret
	end

align 4
run_all_tests:
	do
		let arena_s @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0

		frame save abi.lr, abi.s0, align 16
			addr @arena_s, bss_base

			invoke test_pci_classification

			a0 := arena_s
			invoke test_gen9_gop_and_flip

			a0 := arena_s
			invoke test_gen12_gmbus_edid

			a0 := arena_s
			invoke test_xe_dp_aux_and_dpcd

			a0 := arena_s
			invoke test_xe2_pipe_d_gop_and_flip

			a0 = 1
			addr @a1, msg_pass
			a2 = MSG_PASS_LEN
			invoke host_write

			r0 = 0
		end
		ret
	end

emit intel.text
emit edid.text
emit dpcd.text
emit mem.text

align 16
emit edid.rodata

align 4
pci_test_vectors:
	word 0x1912, intel.GEN_9
	word 0x5912, intel.GEN_9
	word 0x3e92, intel.GEN_9
	word 0x9bc8, intel.GEN_9
	word 0x5a84, intel.GEN_9
	word 0x3184, intel.GEN_9
	word 0x0a84, intel.GEN_9
	word 0x1a84, intel.GEN_9
	word 0x87c0, intel.GEN_9
	word 0x87ca, intel.GEN_9
	word 0x8a52, intel.GEN_11
	word 0x4551, intel.GEN_11
	word 0x4e55, intel.GEN_11
	word 0x9a49, intel.GEN_12
	word 0x4c8a, intel.GEN_12
	word 0x46a6, intel.GEN_12
	word 0xa780, intel.GEN_12
	word 0x4905, intel.GEN_12
	word 0x56a0, intel.GEN_XE
	word 0x7d55, intel.GEN_XE
	word 0x7d67, intel.GEN_XE
	word 0xb640, intel.GEN_XE
	word 0x64a0, intel.GEN_XE2
	word 0xe20b, intel.GEN_XE2
	word 0xe202, intel.GEN_XE2
	word 0xb080, intel.GEN_XE3
	word 0xfd80, intel.GEN_XE3
	word 0xd740, intel.GEN_XE3

dpcd_hbr3_4lane:
	byte 0x14, dpcd.RATE_HBR3, 0x84, 0x01, 0x01, 0x00, 0x01, 0x80
	byte 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

// VESA EDID 1.4 Template #1 (GMBUS): 2560x1600 @ 60.000 Hz, 300x188 mm, "SAPH-GMBUS"
edid_gmbus_tmpl:
	byte 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00
	byte 0x4c, 0x20, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00
	byte 0x01, 0x24, 0x01, 0x04
	byte 0xa5, 0x1e, 0x13, 0x78, 0x02
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x30, 0x69, 0x00, 0xa0, 0xa0, 0x40, 0x32, 0x60, 0x30, 0x20, 0x36, 0x00, 0x2c, 0xbc, 0x10, 0x00, 0x00, 0x1e
	byte 0x00, 0x00, 0x00, 0xfc, 0x00, 'S', 'A', 'P', 'H', '-', 'G', 'M', 'B', 'U', 'S', 0x0a, 0x20, 0x20
	byte 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00
edid_gmbus_tmpl_end:
assert (edid_gmbus_tmpl_end - edid_gmbus_tmpl) == 128

// VESA EDID 1.4 Template #2 (DP AUX): 3840x2160 @ 60.000 Hz, 597x336 mm, "SAPH-DPAUX"
edid_dpaux_tmpl:
	byte 0x00, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00
	byte 0x4c, 0x20, 0x02, 0x00, 0x02, 0x00, 0x00, 0x00
	byte 0x01, 0x24, 0x01, 0x04
	byte 0xb5, 0x3c, 0x22, 0x78, 0x02
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01, 0x01
	byte 0xf0, 0xd2, 0x00, 0xa0, 0xf0, 0x70, 0x5a, 0x80, 0x30, 0x20, 0x36, 0x00, 0x55, 0x50, 0x21, 0x00, 0x00, 0x1e
	byte 0x00, 0x00, 0x00, 0xfc, 0x00, 'S', 'A', 'P', 'H', '-', 'D', 'P', 'A', 'U', 'X', 0x0a, 0x20, 0x20
	byte 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
	byte 0x00, 0x00
edid_dpaux_tmpl_end:
assert (edid_dpaux_tmpl_end - edid_dpaux_tmpl) == 128

name_gmbus:
	byte "SAPH-GMBUS", 0
name_dpaux:
	byte "SAPH-DPAUX", 0

msg_pass:
	byte "[STD_DISPLAY_INTEL] ALL 5 SUITES PASSED (PCI Gen9-Xe3, Gen9 GOP/Flip, Gen12 GMBUS EDID, Xe DP AUX EDID+DEFER & DPCD, Xe2 Pipe D)!\n"
msg_pass_end:
assert (msg_pass_end - msg_pass) == MSG_PASS_LEN

msg_fail:
	byte "[STD_DISPLAY_INTEL] FAIL at step "
msg_fail_end:
assert (msg_fail_end - msg_fail) == MSG_FAIL_LEN

align 0x1000
file_end:
bss_base:
EOF

rt_chk=$("$SAPPHIRE" check --target sysv_x64,aapcs64 --no-simd --contracts "$TMP/runtime_test.asm" 2>&1 || true)
if [ "$(printf '%s\n' "$rt_chk" | grep -c '0 violated, 0 unproven')" -ne 2 ]; then
	printf '%s\n' "$rt_chk"
	echo "FAIL: runtime_test.asm contract check failed"
	exit 1
fi

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
run_x64 "$TMP/rt_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
run_a64 "$TMP/rt_a64"

echo "PASS: std/display/intel.hydro verified on sysv_x64 (native) & aapcs64 (qemu-aarch64) with pin-safety preserved!"
