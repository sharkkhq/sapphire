// std/bifrost/drivers/shader_lower.asm — Layer 1: Freestanding On-Device ShaderIr Lowerer & Multi-ISA Bundle Resolver
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Zero OS imports, zero syscalls, zero hidden globals, 0 bytes emitted on import, pin-safe.
// Enables ship-one-binary portable GPU apps: callers supply either a native binary (`ProgramKind.NATIVE`),
// a multi-ISA fat bundle (`ProgramKind.BUNDLE`), or compact portable `ShaderIr` (`ProgramKind.SHADER_IR`)
// which lowers once on-device in microseconds to AMD RDNA 2/3, Intel Xe/Xe2, NVIDIA SM80, or Adreno A7xx!

module_version 1, 0, 0

import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/gpu/shader_ir.hydro" as shir

if_abi win64
	import "std/gpu/dxil.hydro" as dxil
else
	import "std/gpu/amd/rdna.hydro" as rdna
	import "std/gpu/intel/eu.hydro" as eu
	import "std/gpu/nvidia/sass.hydro" as sass
	import "std/gpu/nvidia/sass64.hydro" as sass64
	import "std/gpu/adreno/ir3.hydro" as ir3
	import "std/gpu/apple/msl.hydro" as msl
	import "std/gpu/dxil.hydro" as dxil
end

// Input descriptor for resolve_program (40 bytes, fits <= 4 GP args cleanly)
struct ResolveDesc, layout=c
	prog:          u64
	scratch_code:  u64
	scratch_cap:   u64
	target_kind:   u32
	target_subrev: u32 // 0=default; AMD: 3=RDNA3; Intel: 1..4=Gen9/Gen12/Xe/Xe2; NVIDIA: 30/35/50=SM30/35/50; Win64: 12=DXIL
	stage:         u32 // 0=SH_STAGE_COMPUTE, 1=SH_STAGE_VERTEX, 2=SH_STAGE_FRAGMENT
	_pad0:         u32
	slot_info:     u64 // optional 20-byte TextureSlotLimit (slot, limit, stage, backend, op)
end
assert ResolveDesc.SIZE == 48

// ---- Public Contracts (all 6 ABIs, <= 4 GP args, pin-safe) ----

// hydro: function resolve_program(desc: *const ResolveDesc, out_native: *bt.Program): i32
contract resolve_program
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 4096
	stack_net 0
end

contract _lower_ir_target
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 3840
	stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16
	emit_once shir.text

if_abi win64

	// Win64 6-ABI runtime lowering: supports D3D12 (dxil) natively!
	_lower_ir_target:
		do
			let ir_p @ abi.arg0, desc @ abi.arg1, art_p @ abi.arg2, tgt @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let s_sub @ abi.s0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, align 16
				s_sub:32 = mem32[desc + ResolveDesc.target_subrev]
				a0 := ir_p
				a3 := art_p
				a2 = mem64[desc + ResolveDesc.scratch_cap]
				a1 = mem64[desc + ResolveDesc.scratch_code]
				if s_sub:32 == 12 then
					invoke dxil.lower
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif tgt:32 == bt.BackendKind.INTEL then
					invoke dxil.lower
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				else
					r0 = bt.Status.UNSUPPORTED
				end
			end
			ret
		end

else

	// _lower_ir_target(ir: arg0, desc: arg1, out_art: arg2, tgt: arg3) -> Status.OK / -err
	_lower_ir_target:
		do
			let ir_p @ abi.arg0, desc @ abi.arg1, art_p @ abi.arg2, tgt @ abi.arg3
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
			let s_tgt @ abi.s0, s_sub @ abi.s1, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, align 16
				s_tgt:32 = tgt:32
				s_sub:32 = mem32[desc + ResolveDesc.target_subrev]
				a0 := ir_p
				a3 := art_p
				a2 = mem64[desc + ResolveDesc.scratch_cap]
				a1 = mem64[desc + ResolveDesc.scratch_code]
				if s_tgt:32 == bt.BackendKind.AMD then
					a2 >>= 2
					if s_sub:32 == 3 then
						invoke rdna.lower_rdna3
					else
						invoke rdna.lower
					end
					if r0 == 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif s_tgt:32 == bt.BackendKind.ADRENO then
					a2 >>= 3
					invoke ir3.lower
					if r0 == 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif s_tgt:32 == bt.BackendKind.INTEL then
					if s_sub:32 >=u 1 then
						if s_sub:32 <=u 4 then
							a4:32 = s_sub:32
							a4:32 -= 1
							invoke eu.lower_isa
							goto .chk_neg
						end
					end
					invoke eu.lower
					.chk_neg:
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif s_tgt:32 == bt.BackendKind.NVIDIA then
					if s_sub:32 == 30 then
						invoke sass64.lower_sm30
					elseif s_sub:32 == 35 then
						invoke sass64.lower_sm35
					elseif s_sub:32 == 50 then
						invoke sass64.lower_sm50
					else
						invoke sass.lower
					end
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif s_tgt:32 == bt.BackendKind.METAL then
					invoke msl.lower
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				elseif s_sub:32 == 12 then
					invoke dxil.lower
					if r0 <s 0 then
						r0 = bt.Status.INVALID
					else
						r0 = bt.Status.OK
					end
				else
					r0 = bt.Status.UNSUPPORTED
				end
			end
			ret
		end

end

// resolve_program(desc: arg0, out_native: arg1) -> Status.OK / -err
resolve_program:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let desc @ abi.s0, out @ abi.s1, prog @ abi.s2, kind @ abi.s3, tgt @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ir: shir.ShaderIr, art: shir.ShaderArtifact, ir_fb: u64), align 16
			if a0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if a1 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			desc := a0
			out := a1
			prog = mem64[desc + ResolveDesc.prog]
			if prog == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			tgt:32 = mem32[desc + ResolveDesc.target_kind]
			kind:32 = mem32[prog + bt.Program.kind]

			// Case 1: Already native ISA binary (or SIM passthrough) -> 0-cost copy
			if kind:32 == bt.ProgramKind.NATIVE then
				a0 := out
				a1 := prog
				a2 = bt.Program.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				goto .done
			end
			if tgt:32 == bt.BackendKind.SIM then
				a0 := out
				a1 := prog
				a2 = bt.Program.SIZE
				invoke core._copy
				r0 = bt.Status.OK
				goto .done
			end
			if tgt:32 == bt.BackendKind.CPU then
				if kind:32 == bt.ProgramKind.SHADER_IR then
					a0 := out
					a1 := prog
					a2 = bt.Program.SIZE
					invoke core._copy
					r0 = bt.Status.OK
					goto .done
				end
			end

			// Case 2: Multi-ISA fat bundle (code_ptr = ProgramEntry*, code_bytes = count)
			if kind:32 == bt.ProgramKind.BUNDLE then
				t0 = mem64[prog + bt.Program.code_ptr]
				t1 = mem64[prog + bt.Program.code_bytes]
				if t0 == 0 then
					r0 = bt.Status.INVALID
					goto .done
				end
				a2 = 0
				mem64[stack + frame.ir_fb] = a2
				.blp:
				if a2 >=u t1 then
					prog = mem64[stack + frame.ir_fb]
					if prog == 0 then
						r0 = bt.Status.UNSUPPORTED
						goto .done
					end
					if tgt:32 == bt.BackendKind.CPU then
						a0 := out
						a1 := prog
						a2 = bt.Program.SIZE
						invoke core._copy
						r0 = bt.Status.OK
						goto .done
					end
					goto .lower_ir
				end
				movi @r0, bt.ProgramEntry.SIZE
				r0 *= a2
				r0 += t0
				a3:32 = mem32[r0 + bt.ProgramEntry.isa_id]
				if a3:32 == tgt:32 then
					a1 = r0
					a1 += bt.ProgramEntry.prog
					a0 := out
					a2 = bt.Program.SIZE
					invoke core._copy
					t0 = bt.ProgramKind.NATIVE
					mem32[out + bt.Program.kind] = t0:32
					r0 = bt.Status.OK
					goto .done
				end
				a1 = r0
				a1 += bt.ProgramEntry.prog
				if a3:32 == bt.IsaId.SHADER_IR then
					r0 = mem64[stack + frame.ir_fb]
					if r0 == 0 then
						mem64[stack + frame.ir_fb] = a1
					end
				else
					a3:32 = mem32[a1 + bt.Program.kind]
					if a3:32 == bt.ProgramKind.SHADER_IR then
						r0 = mem64[stack + frame.ir_fb]
						if r0 == 0 then
							mem64[stack + frame.ir_fb] = a1
						end
					end
				end
				a2 += 1
				goto .blp
			end

			// Case 3: Portable ShaderIr -> lower once on-device in microseconds!
			if kind:32 ~= bt.ProgramKind.SHADER_IR then
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			.lower_ir:
			t0 = mem64[desc + ResolveDesc.scratch_code]
			t1 = mem64[desc + ResolveDesc.scratch_cap]
			if t0 == 0 then
				r0 = bt.Status.INVALID
				goto .done
			end
			if t1 <u 256 then
				r0 = bt.Status.OOM
				goto .done
			end

			addr_stack @a0, frame.ir
			a1 = shir.ShaderIr.SIZE
			invoke core._zero
			t0 = mem64[prog + bt.Program.code_ptr]
			mem64[stack + frame.ir + shir.ShaderIr.ops] = t0
			t0 = mem64[prog + bt.Program.code_bytes]
			t0 >>= 3
			mem64[stack + frame.ir + shir.ShaderIr.count] = t0
			mem64[stack + frame.ir + shir.ShaderIr.cap] = t0
			t0:32 = mem32[prog + bt.Program.local_x]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[stack + frame.ir + shir.ShaderIr.local_x] = t0:32
			t0:32 = mem32[prog + bt.Program.local_y]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[stack + frame.ir + shir.ShaderIr.local_y] = t0:32
			t0:32 = mem32[prog + bt.Program.local_z]
			if t0:32 == 0 then
				t0 = 1
			end
			mem32[stack + frame.ir + shir.ShaderIr.local_z] = t0:32
			t0:32 = mem32[prog + bt.Program.num_bufs]
			t1:32 = t0:32
			t1:32 >>= 8
			if t1:32 == 0 then
				t1:32 = mem32[desc + ResolveDesc.stage]
				if t1:32 == shir.SH_STAGE_VERTEX then
					t1:32 <<= 8
					t0:32 |= t1:32
				elseif t1:32 == shir.SH_STAGE_FRAGMENT then
					t1:32 <<= 8
					t0:32 |= t1:32
				end
			end
			mem32[stack + frame.ir + shir.ShaderIr.num_bufs] = t0:32

			a0 = mem64[stack + frame.ir + shir.ShaderIr.ops]
			a1 = mem64[stack + frame.ir + shir.ShaderIr.count]
			a2 = 16
			invoke shir.native_texture_slot
			if r0 ~= 0 then
				t0 = mem64[desc + ResolveDesc.slot_info]
				if t0 ~= 0 then
					mem32[t0] = r1:32
					t1 = 16
					mem32[t0 + 4] = t1:32
					t1:32 = mem32[desc + ResolveDesc.stage]
					mem32[t0 + 8] = t1:32
					mem32[t0 + 12] = tgt:32
					a0 = mem64[stack + frame.ir + shir.ShaderIr.ops]
					a1 = mem64[stack + frame.ir + shir.ShaderIr.count]
					a2 = 16
					invoke shir.native_texture_op
					t0 = mem64[desc + ResolveDesc.slot_info]
					mem32[t0 + 16] = r0:32
				end
				r0 = bt.Status.UNSUPPORTED
				goto .done
			end
			addr_stack @a0, frame.ir
			a1 := desc
			addr_stack @a2, frame.art
			a3:32 = tgt:32
			invoke _lower_ir_target
			if r0 ~= bt.Status.OK then
				goto .done
			end

			// Populate out_native bt.Program from lowered ShaderArtifact!
			t0 = bt.ProgramKind.NATIVE
			mem32[out + bt.Program.kind] = t0:32
			mem32[out + bt.Program.isa_id] = tgt:32
			t0 = mem64[desc + ResolveDesc.scratch_code]
			mem64[out + bt.Program.code_ptr] = t0
			t0 = mem64[stack + frame.art + shir.ShaderArtifact.code_bytes]
			mem64[out + bt.Program.code_bytes] = t0
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.instr_units]
			mem32[out + bt.Program.instr_units] = t0:32
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.full_regs]
			mem32[out + bt.Program.full_regs] = t0:32
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.const_vec4s]
			mem32[out + bt.Program.const_vec4s] = t0:32
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.buf_cbase]
			mem32[out + bt.Program.buf_cbase] = t0:32
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.user_cbase]
			mem32[out + bt.Program.user_cbase] = t0:32
			t0:32 = mem32[stack + frame.art + shir.ShaderArtifact.flags]
			if tgt:32 == bt.BackendKind.ADRENO then
				t1:32 = mem32[stack + frame.ir + shir.ShaderIr.num_bufs]
				t1:32 >>= 8
				if t1:32 ~= shir.SH_STAGE_COMPUTE then
					t0:32 &= 0x7f
				end
			end
			mem32[out + bt.Program.branchstack] = t0:32
			t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_x]
			mem32[out + bt.Program.local_x] = t0:32
			t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_y]
			mem32[out + bt.Program.local_y] = t0:32
			t0:32 = mem32[stack + frame.ir + shir.ShaderIr.local_z]
			mem32[out + bt.Program.local_z] = t0:32
			t0:32 = mem32[stack + frame.ir + shir.ShaderIr.num_bufs]
			t0:32 &= 0xff
			mem32[out + bt.Program.num_bufs] = t0:32
			r0 = bt.Status.OK
			.done:
		end
		ret
	end

end

// Composable freestanding lowerer region
region all_lowerers, exec, align=16
if_abi win64
	emit dxil.text
else
	emit rdna.text
	emit eu.text
	emit sass.text
	emit sass64.text
	emit ir3.text
	emit msl.text
	emit dxil.text
end
	emit text
end
