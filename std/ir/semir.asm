// std/ir/semir.asm — Shared Semantic IR, Normalized Register Roles, SSA Folding & Cross-Arch Equivalence
// Layer 1 freestanding, 0-byte import, 6-ABI pin-safe (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64).
// Shared canonical machine-effect layer between Sapphire, Defogger, static analyzers, and decompilers.
// Regions: rodata, text

module_version 1, 0, 0

// ============================================================================
// Architecture & ABI Identifiers
// ============================================================================

// Expose these IDs as scalar constants to Hydro as well as enum members.
ARCH_I386 = 7
ABI_WIN32 = 7

enum ArchId
	NONE       = 0
	X86_64     = 1
	AARCH64    = 2
	ADRENO_IR3 = 3
	AMD_RDNA2  = 4
	AMD_RDNA3  = 5
	SPIRV      = 6
	X86_32     = ARCH_I386
end

enum AbiId
	NONE       = 0
	SYSV_X64   = 1
	WIN64_X64  = 2
	DARWIN_X64 = 3
	AAPCS64    = 4
	WIN64_A64  = 5
	DARWIN_A64 = 6
	WIN32_X86  = ABI_WIN32
	SYSV_X86   = 8
end

// ============================================================================
// Canonical Normalized Register Roles (Arch-Independent ABI Semantics)
// ============================================================================

enum RegRole
	NONE     = 0
	ARG0     = 1
	ARG1     = 2
	ARG2     = 3
	ARG3     = 4
	ARG4     = 5
	ARG5     = 6
	RET0     = 7
	RET1     = 8
	SP       = 9
	FP       = 10
	LR       = 11
	FLAGS    = 12
	S0       = 13
	S1       = 14
	S2       = 15
	S3       = 16
	S4       = 17
	S5       = 18
	T0       = 19
	T1       = 20
	T2       = 21
	T3       = 22
	T4       = 23
	T5       = 24
	T6       = 25
	T7       = 26
	ZERO     = 27
	RAW_BASE = 32
end

// ============================================================================
// Control-Flow & Condition Classes
// ============================================================================

enum CfKind
	NONE     = 0
	JMP      = 1
	JCC      = 2
	CALL     = 3
	CALL_IND = 4
	JMP_IND  = 5
	RET      = 6
	TRAP     = 7
	SYSCALL  = 8
end

enum CondKind
	NONE     = 0
	EQ       = 1
	NE       = 2
	ULT      = 3
	ULE      = 4
	UGT      = 5
	UGE      = 6
	SLT      = 7
	SLE      = 8
	SGT      = 9
	SGE      = 10
	OVERFLOW = 11
	NO_OVERFLOW = 12
	SIGN     = 13
	NO_SIGN  = 14
	PARITY   = 15
	NO_PARITY = 16
end

// DecInsn.mem_rw bit flags
MEM_READ      = 1
MEM_WRITE     = 2
MEM_STACK_REL = 4
MEM_PC_REL    = 8
MEM_POST_IDX  = 16
MEM_ABS       = 32

// DecInsn.gpu_flags bit flags
GPUF_SY        = 1
GPUF_SS        = 2
GPUF_JP        = 4
GPUF_SAT       = 8
GPUF_END       = 16
GPUF_WAIT_VM   = 32
GPUF_WAIT_LGKM = 64
GPUF_NEEDS_SY  = 128

// ============================================================================
// Semantic IR Opcodes (Canonical Typed Machine Effects)
// ============================================================================

enum IrOp
	NOP         = 0
	CONST       = 1
	MOV         = 2
	ADD         = 3
	SUB         = 4
	MUL         = 5
	UDIV        = 6
	SDIV        = 7
	UREM        = 8
	SREM        = 9
	NEG         = 10
	AND         = 11
	OR          = 12
	XOR         = 13
	NOT         = 14
	SHL         = 15
	SHR         = 16
	SAR         = 17
	ROL         = 18
	ROR         = 19
	ZEXT        = 20
	SEXT        = 21
	TRUNC       = 22
	EQ          = 23
	NE          = 24
	ULT         = 25
	ULE         = 26
	SLT         = 27
	SLE         = 28
	SELECT      = 29
	LOAD        = 30
	STORE       = 31
	ADDR_STACK  = 32
	ADDR_GLOBAL = 33
	CALL        = 34
	CALL_IND    = 35
	BR          = 36
	CBR         = 37
	RET         = 38
	TRAP        = 39
	SYSCALL     = 40
	PHI         = 41
	ARG         = 42
	WAIT        = 43
	BARRIER     = 44
	TEX         = 45
	ATOMIC      = 46
	UNKNOWN     = 47
	UNSUPPORTED = 48
end

// IrInsn.flags bit flags
IRF_DEAD     = 1
IRF_VOLATILE = 2
IRF_SIGNED   = 4
IRF_SYNTH    = 8
IRF_GPU_SY   = 16
IRF_GPU_SS   = 32

// ============================================================================
// Diagnostic Confidence Tiers & Equivalence Verdicts
// ============================================================================

enum ConfTier
	PROVEN    = 1
	OBSERVED  = 2
	SUSPECTED = 3
end

enum EquivStatus
	EXACT        = 0
	NORMALIZED   = 1
	DIVERGENT    = 2
	INCONCLUSIVE = 3
end

// ============================================================================
// Core Cache-Aligned Data Structures
// ============================================================================

// Unified decoded instruction (64 bytes = 1 cache line)
struct DecInsn, layout=c
	va:          u64 // +0  virtual address
	target:      u64 // +8  resolved branch/call/PC-rel target VA (0 if none)
	imm:         u64 // +16 immediate / displacement
	reads_mask:  u64 // +24 bitmask of read GP/canonical regs
	writes_mask: u64 // +32 bitmask of written GP/canonical regs
	len:         u8  // +40 byte length (1..15 x86, 4 a64, 8 ir3, 4/8 rdna)
	arch:        u8  // +41 ArchId
	cf:          u8  // +42 CfKind
	mem_rw:      u8  // +43 MEM_* bitmask
	cond:        u8  // +44 CondKind
	width:       u8  // +45 operand width in bytes (1, 2, 4, 8, 16)
	gpu_flags:   u8  // +46 GPUF_* bitmask
	op_kind:     u8  // +47 IrOp hint
	rd:          i16 // +48 dst reg (-1 none)
	rn:          i16 // +50 src0 reg (-1 none)
	rm:          i16 // +52 src1 reg (-1 none)
	ra:          i16 // +54 src2/aux reg (-1 none)
	raw0:        u32 // +56 raw encoding bytes 0..3
	raw1:        u32 // +60 raw encoding bytes 4..7
end
assert DecInsn.SIZE == 64

// Compact Semantic IR instruction (48 bytes)
struct IrInsn, layout=c
	va:    u64 // +0  originating machine VA
	imm:   u64 // +8  immediate, global VA, stack offset, or GPU wait mask
	op:    u16 // +16 IrOp
	width: u16 // +18 bit width (8, 16, 32, 64, 128)
	flags: u16 // +20 IRF_*
	block: u16 // +22 owning basic block index
	dst:   i32 // +24 dst SSA value / reg id (-1 none)
	src0:  i32 // +28 operand 0 (-1 none)
	src1:  i32 // +32 operand 1 (-1 none)
	src2:  i32 // +36 operand 2 (-1 none)
	aux0:  u32 // +40 target block / true block / phi pred0
	aux1:  u32 // +44 false block / arg count / phi pred1
end
assert IrInsn.SIZE == 48

// Cross-architecture semantic equivalence report (64 bytes)
struct EquivReport, layout=c
	status:      u64 // +0  EquivStatus
	hash_a:      u64 // +8  canonical semantic DAG hash of A
	hash_b:      u64 // +16 canonical semantic DAG hash of B
	matched_ops: u64 // +24 count of normalized live ops matched before divergence
	total_a:     u64 // +32 normalized live ops in A
	total_b:     u64 // +40 normalized live ops in B
	div_va_a:    u64 // +48 originating VA of divergence in A (0 if equivalent)
	div_va_b:    u64 // +56 originating VA of divergence in B (0 if equivalent)
end
assert EquivReport.SIZE == 64

// ============================================================================
// Portable Contracts (6-ABI Pin-Safe, <= 4 GP Args for win64_x64)
// ============================================================================

// hydro: function reg_to_role(arch: u64, abi: u64, raw_reg: u64): u64
contract reg_to_role
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function is_callee_saved(arch: u64, abi: u64, raw_reg: u64): u64
contract is_callee_saved
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.ret0, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

// hydro: function op_has_side_effects(op: u64): u64
contract op_has_side_effects
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

// hydro: function op_is_commutative(op: u64): u64
contract op_is_commutative
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

// hydro: function normalize_ir(insns: *IrInsn, count: u64): u64
contract normalize_ir
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 928
	stack_net 0
end

// hydro: function semantic_hash(insns: *const IrInsn, count: u64): u64
contract semantic_hash
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 64
	stack_net 0
end

// hydro: function compare_ir(insns_a: *const IrInsn, cnt_a: u64, insns_b: *const IrInsn, cnt_b: u64): u64
contract compare_ir
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 304
	stack_net 0
end

// hydro: function compare_ir_detail(insns_a: *const IrInsn, insns_b: *const IrInsn, counts_packed: u64, out_rep: *EquivReport): u64
contract compare_ir_detail
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
	stack_max 192
	stack_net 0
end

// ============================================================================
// Read-Only Lookup Tables (0-byte import until caller emits rodata)
// ============================================================================

region rodata, align=8

// x86-64 physical GP index (0=rax,1=rcx,2=rdx,3=rbx,4=rsp,5=rbp,6=rsi,7=rdi,8..15=r8..r15)
// Mapped to RegRole for SysV/Darwin x86-64
_x64_sysv_roles:
	byte RegRole.RET0, RegRole.ARG3, RegRole.ARG2, RegRole.S0
	byte RegRole.SP,   RegRole.FP,   RegRole.ARG1, RegRole.ARG0
	byte RegRole.ARG4, RegRole.ARG5, RegRole.T0,   RegRole.T1
	byte RegRole.S1,   RegRole.S2,   RegRole.S3,   RegRole.S4

	// Mapped to RegRole for Win64 x86-64
_x64_win64_roles:
	byte RegRole.RET0, RegRole.ARG0, RegRole.ARG1, RegRole.S0
	byte RegRole.SP,   RegRole.FP,   RegRole.S1,   RegRole.S2
	byte RegRole.ARG2, RegRole.ARG3, RegRole.T0,   RegRole.T1
	byte RegRole.S3,   RegRole.S4,   RegRole.S5,   RegRole.T2

	// i386 C arguments are stack-resident. ECX/EDX reads are not evidence of
	// incoming arguments. EBP can be used as the frame pointer.
_i386_roles:
	byte RegRole.RET0, RegRole.T0, RegRole.RET1, RegRole.S0
	byte RegRole.SP, RegRole.FP, RegRole.S3, RegRole.S2

	// AArch64 physical GP index (0..31: x0..x30, 31=sp/xzr)
_a64_roles:
	byte RegRole.ARG0, RegRole.ARG1, RegRole.ARG2, RegRole.ARG3
	byte RegRole.ARG4, RegRole.ARG5, RegRole.T0,   RegRole.T1
	byte RegRole.T2,   RegRole.T3,   RegRole.T4,   RegRole.T5
	byte RegRole.T6,   RegRole.T7,   RegRole.RAW_BASE + 14, RegRole.RAW_BASE + 15
	byte RegRole.RAW_BASE + 16, RegRole.RAW_BASE + 17, RegRole.RAW_BASE + 18, RegRole.S0
	byte RegRole.S1,   RegRole.S2,   RegRole.S3,   RegRole.S4
	byte RegRole.S5,   RegRole.RAW_BASE + 25, RegRole.RAW_BASE + 26, RegRole.RAW_BASE + 27
	byte RegRole.RAW_BASE + 28, RegRole.FP,   RegRole.LR,   RegRole.SP

	align 8
	// 1 << k lookup table (0..63) — zero variable-shift rcx clobber, 100% portable across 6 ABIs
_bit64_tbl:
	qword 1<<0,  1<<1,  1<<2,  1<<3,  1<<4,  1<<5,  1<<6,  1<<7
	qword 1<<8,  1<<9,  1<<10, 1<<11, 1<<12, 1<<13, 1<<14, 1<<15
	qword 1<<16, 1<<17, 1<<18, 1<<19, 1<<20, 1<<21, 1<<22, 1<<23
	qword 1<<24, 1<<25, 1<<26, 1<<27, 1<<28, 1<<29, 1<<30, 1<<31
	qword 1<<32, 1<<33, 1<<34, 1<<35, 1<<36, 1<<37, 1<<38, 1<<39
	qword 1<<40, 1<<41, 1<<42, 1<<43, 1<<44, 1<<45, 1<<46, 1<<47
	qword 1<<48, 1<<49, 1<<50, 1<<51, 1<<52, 1<<53, 1<<54, 1<<55
	qword 1<<56, 1<<57, 1<<58, 1<<59, 1<<60, 1<<61, 1<<62, 1<<63

end

// ============================================================================
// Text Region
// ============================================================================

region text, align=16

// reg_to_role(arch, abi, raw_reg) -> RegRole
reg_to_role:
	do
		let arch @ abi.arg0, abid @ abi.arg1, reg @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if arch == ArchId.X86_64 then
			if reg <u 16 then
				if abid == AbiId.WIN64_X64 then
					addr @t0, _x64_win64_roles
				else
					addr @t0, _x64_sysv_roles
				end
				r0:32 = mem8[t0 + reg]
				ret
			end
		elseif arch == ArchId.X86_32 then
			if reg <u 8 then
				addr @t0, _i386_roles
				r0:32 = mem8[t0 + reg]
				ret
			end
		elseif arch == ArchId.AARCH64 then
			if reg <u 32 then
				addr @t0, _a64_roles
				r0:32 = mem8[t0 + reg]
				ret
			end
		end
		t1 = RegRole.RAW_BASE
		t1 += reg
		r0 := t1
		ret
	end

// is_callee_saved(arch, abi, raw_reg) -> 1 if callee-saved, else 0
is_callee_saved:
	do
		let arch @ abi.arg0, abid @ abi.arg1, reg @ abi.arg2
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		if arch == ArchId.X86_64 then
			if reg >=u 16 then
				r0 = 0
				ret
			end
			if abid == AbiId.WIN64_X64 then
				// Win64 callee-saved: rbx(3), rbp(5), rsi(6), rdi(7), r12(12), r13(13), r14(14), r15(15)
				movi @t0, 0xf0e8
			else
				// SysV/Darwin x64 callee-saved: rbx(3), rbp(5), r12(12), r13(13), r14(14), r15(15)
				movi @t0, 0xf028
			end
			addr @t1, _bit64_tbl
			t1 = mem64[t1 + reg * 8]
			t0 &= t1
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			ret
		elseif arch == ArchId.X86_32 then
			if reg >=u 8 then
				r0 = 0
				ret
			end
			// i386 callee-saved: ebx(3), ebp(5), esi(6), edi(7)
			movi @t0, 0xe8
			addr @t1, _bit64_tbl
			t1 = mem64[t1 + reg * 8]
			t0 &= t1
			if t0 ~= 0 then
				r0 = 1
			else
				r0 = 0
			end
			ret
		elseif arch == ArchId.AARCH64 then
			// AAPCS64/Win64/Darwin A64 callee-saved GP: x19..x29
			if reg >=u 19 then
				if reg <=u 29 then
					r0 = 1
					ret
				end
			end
		end
		r0 = 0
		ret
	end

// op_has_side_effects(op) -> 1 if op must never be DCE'd
op_has_side_effects:
	do
		let op @ abi.arg0, r0 @ abi.ret0
		if op == IrOp.STORE then
			r0 = 1
			ret
		end
		if op >=u IrOp.CALL then
			if op <=u IrOp.SYSCALL then
				r0 = 1
				ret
			end
		end
		if op >=u IrOp.WAIT then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// op_is_commutative(op) -> 1 if op(a,b) == op(b,a)
op_is_commutative:
	do
		let op @ abi.arg0, r0 @ abi.ret0
		if op == IrOp.ADD then
			r0 = 1
			ret
		elseif op == IrOp.MUL then
			r0 = 1
			ret
		elseif op == IrOp.AND then
			r0 = 1
			ret
		elseif op == IrOp.OR then
			r0 = 1
			ret
		elseif op == IrOp.XOR then
			r0 = 1
			ret
		elseif op == IrOp.EQ then
			r0 = 1
			ret
		elseif op == IrOp.NE then
			r0 = 1
			ret
		end
		r0 = 0
		ret
	end

// normalize_ir(insns: *IrInsn, count: u64) -> live_count
// Performs algebraic normalization, basic-block copy propagation, return-copy coalescing, and backward DCE.
normalize_ir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let base @ abi.s0, cnt @ abi.s1, idx @ abi.s2, cur @ abi.s3, used_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(alias: u32[64], const_val: u64[64], const_width: u8[64], prev_block: u32), align 16
			base = a0
			cnt = a1
			if base == 0 then
				r0 = 0
				goto .nir_ret
			end
			if cnt == 0 then
				r0 = 0
				goto .nir_ret
			end

			// Pass 1: Canonical algebraic simplification & identity folding
			idx = 0
			while idx <u cnt do
				cur = idx
				cur <<= 4
				t0 = cur
				t0 <<= 1
				cur += t0
				cur += base
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 ~= 0 then
					idx += 1
					continue
				end
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_VOLATILE
				if t0 ~= 0 then
					idx += 1
					continue
				end
				t0:32 = mem16[cur + IrInsn.op]
				if t0 == IrOp.NOP then
					t1:32 = mem16[cur + IrInsn.flags]
					t1 |= IRF_DEAD
					mem16[cur + IrInsn.flags] = t1:32
					idx += 1
					continue
				end
				// MOV.64 x, x -> DEAD (narrower MOV zero-extends, so never dead!)
				if t0 == IrOp.MOV then
					a2:32 = mem32[cur + IrInsn.dst]
					a3:32 = mem32[cur + IrInsn.src0]
					if a2:32 == a3:32 then
						t1:32 = mem16[cur + IrInsn.width]
						if t1:32 == 64 then
							t1:32 = mem16[cur + IrInsn.flags]
							t1 |= IRF_DEAD
							mem16[cur + IrInsn.flags] = t1:32
							idx += 1
							continue
						end
					end
				end
				// Algebraic identities for immediate forms (src1 < 0 uses imm)
				a2:32 = mem32[cur + IrInsn.src1]
				if a2:32 <s 0 then
					t1 = mem64[cur + IrInsn.imm]
					if t1 == 0 then
						if t0 == IrOp.MUL then
							goto .p1_to_const0
						end
						if t0 == IrOp.AND then
							a3:32 = mem32[cur + IrInsn.dst]
							if a3:32 >=s 0 then
								goto .p1_to_const0
							end
						end
					end
					a3:32 = mem32[cur + IrInsn.src0]
					if a3:32 >=s 0 then
						if t1 == 0 then
							if t0 == IrOp.ADD then
								goto .p1_to_mov
							end
							if t0 == IrOp.SUB then
								goto .p1_to_mov
							end
							if t0 == IrOp.OR then
								goto .p1_to_mov
							end
							if t0 == IrOp.XOR then
								goto .p1_to_mov
							end
							if t0 == IrOp.SHL then
								goto .p1_to_mov
							end
							if t0 == IrOp.SHR then
								goto .p1_to_mov
							end
							if t0 == IrOp.SAR then
								goto .p1_to_mov
							end
						elseif t1 == 1 then
							if t0 == IrOp.MUL then
								goto .p1_to_mov
							end
						end
					end
				end
				// XOR r, r (with src0 == src1 >= 0) -> CONST 0
				if t0 == IrOp.XOR then
					a2:32 = mem32[cur + IrInsn.src0]
					a3:32 = mem32[cur + IrInsn.src1]
					if a2:32 >=s 0 then
						if a2:32 == a3:32 then
							t1 = IrOp.CONST
							mem16[cur + IrInsn.op] = t1:32
							t1 = 0
							mem64[cur + IrInsn.imm] = t1
							t1 = -1
							mem32[cur + IrInsn.src0] = t1:32
							mem32[cur + IrInsn.src1] = t1:32
							mem32[cur + IrInsn.src2] = t1:32
							idx += 1
							continue
						end
					end
				end
				// SUB r, r (with src0 == src1 >= 0) -> CONST 0
				if t0 == IrOp.SUB then
					a2:32 = mem32[cur + IrInsn.src0]
					a3:32 = mem32[cur + IrInsn.src1]
					if a2:32 >=s 0 then
						if a2:32 == a3:32 then
							t1 = IrOp.CONST
							mem16[cur + IrInsn.op] = t1:32
							t1 = 0
							mem64[cur + IrInsn.imm] = t1
							t1 = -1
							mem32[cur + IrInsn.src0] = t1:32
							mem32[cur + IrInsn.src1] = t1:32
							mem32[cur + IrInsn.src2] = t1:32
							idx += 1
							continue
						end
					end
				end
				// Canonicalize commutative binary ops: enforce src0 <= src1 when both >= 0
				a0 = t0
				invoke op_is_commutative
				if r0 ~= 0 then
					a2:32 = mem32[cur + IrInsn.src0]
					a3:32 = mem32[cur + IrInsn.src1]
					if a2:32 >=s 0 then
						if a3:32 >=s 0 then
							if a2:32 >s a3:32 then
								mem32[cur + IrInsn.src0] = a3:32
								mem32[cur + IrInsn.src1] = a2:32
							end
						end
					end
				end
				idx += 1
				continue
				.p1_to_mov:
				t1 = IrOp.MOV
				mem16[cur + IrInsn.op] = t1:32
				t1 = 0
				mem64[cur + IrInsn.imm] = t1
				t1 = -1
				mem32[cur + IrInsn.src1] = t1:32
				mem32[cur + IrInsn.src2] = t1:32
				a2:32 = mem32[cur + IrInsn.dst]
				a3:32 = mem32[cur + IrInsn.src0]
				if a2:32 == a3:32 then
					t1:32 = mem16[cur + IrInsn.width]
					if t1:32 == 64 then
						t1:32 = mem16[cur + IrInsn.flags]
						t1 |= IRF_DEAD
						mem16[cur + IrInsn.flags] = t1:32
					end
				end
				idx += 1
				continue
				.p1_to_const0:
				t1 = IrOp.CONST
				mem16[cur + IrInsn.op] = t1:32
				t1 = 0
				mem64[cur + IrInsn.imm] = t1
				t1 = -1
				mem32[cur + IrInsn.src0] = t1:32
				mem32[cur + IrInsn.src1] = t1:32
				mem32[cur + IrInsn.src2] = t1:32
				idx += 1
				continue
			end

			// Pass 1b: Basic-block-local forward copy + constant propagation, folding & commutative re-sort
			addr_stack @a0, frame.alias
			a1 = 0
			while a1 <u 64 do
				mem32[a0 + a1 * 4] = a1:32
				a1 += 1
			end
			addr_stack @a0, frame.const_width
			a3 = 0
			a1 = 0
			while a1 <u 64 do
				mem8[a0 + a1] = a3
				a1 += 1
			end
			movi @t0, 0xffffffff
			mem32[stack + frame.prev_block] = t0:32
			idx = 0
			while idx <u cnt do
				cur = idx
				cur <<= 4
				t0 = cur
				t0 <<= 1
				cur += t0
				cur += base
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 ~= 0 then
					idx += 1
					continue
				end
				// Reset alias/const state at basic-block boundaries
				a1:32 = mem16[cur + IrInsn.block]
				a2:32 = mem32[stack + frame.prev_block]
				if a1:32 ~= a2:32 then
					mem32[stack + frame.prev_block] = a1:32
					addr_stack @a0, frame.alias
					a1 = 0
					while a1 <u 64 do
						mem32[a0 + a1 * 4] = a1:32
						a1 += 1
					end
					addr_stack @a0, frame.const_width
					a3 = 0
					a1 = 0
					while a1 <u 64 do
						mem8[a0 + a1] = a3
						a1 += 1
					end
				end
				// Volatile ops: preserve, but conservatively kill dst aliases/const facts
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_VOLATILE
				if t0 ~= 0 then
					goto .p1b_volatile
				end
				t0:32 = mem16[cur + IrInsn.op]
				// Reset aliases & constants across control flow / calls / syscalls / phi / WAIT..UNKNOWN
				if t0 >=u IrOp.CALL then
					if t0 <=u IrOp.PHI then
						addr_stack @a0, frame.alias
						a1 = 0
						while a1 <u 64 do
							mem32[a0 + a1 * 4] = a1:32
							a1 += 1
						end
						addr_stack @a0, frame.const_width
						a3 = 0
						a1 = 0
						while a1 <u 64 do
							mem8[a0 + a1] = a3
							a1 += 1
						end
						idx += 1
						continue
					end
					if t0 >=u IrOp.WAIT then
						addr_stack @a0, frame.alias
						a1 = 0
						while a1 <u 64 do
							mem32[a0 + a1 * 4] = a1:32
							a1 += 1
						end
						addr_stack @a0, frame.const_width
						a3 = 0
						a1 = 0
						while a1 <u 64 do
							mem8[a0 + a1] = a3
							a1 += 1
						end
						idx += 1
						continue
					end
				end
				// Substitute src0, src1, src2 through alias[]
				addr_stack @a0, frame.alias
				a2:32 = mem32[cur + IrInsn.src0]
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						a3:32 = mem32[a0 + a2 * 4]
						mem32[cur + IrInsn.src0] = a3:32
					end
				end
				a2:32 = mem32[cur + IrInsn.src1]
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						a3:32 = mem32[a0 + a2 * 4]
						mem32[cur + IrInsn.src1] = a3:32
					end
				end
				a2:32 = mem32[cur + IrInsn.src2]
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						a3:32 = mem32[a0 + a2 * 4]
						mem32[cur + IrInsn.src2] = a3:32
					end
				end
				// Re-canonicalize commutative ops after substitution
				a0 = t0
				invoke op_is_commutative
				if r0 ~= 0 then
					a2:32 = mem32[cur + IrInsn.src0]
					a3:32 = mem32[cur + IrInsn.src1]
					if a2:32 >=s 0 then
						if a3:32 >=s 0 then
							if a2:32 >s a3:32 then
								mem32[cur + IrInsn.src0] = a3:32
								mem32[cur + IrInsn.src1] = a2:32
							end
						end
					end
				end
				// Gate on supported scalar widths 8/16/32/64 (never 0 or 128)
				a3:32 = mem16[cur + IrInsn.width]
				t1 = 0
				if a3:32 == 8 then
					t1 = 1
				elseif a3:32 == 16 then
					t1 = 1
				elseif a3:32 == 32 then
					t1 = 1
				elseif a3:32 == 64 then
					t1 = 1
				end
				if t1 == 0 then
					goto .p1b_update_dst
				end
				// Constant propagation & folding (basic-block-local)
				t0:32 = mem16[cur + IrInsn.op]
				if t0 == IrOp.CONST then
					goto .p1b_update_dst
				end
				if t0 == IrOp.MOV then
					a2:32 = mem32[cur + IrInsn.src0]
					if a2:32 >s 0 then
						if a2:32 <s 64 then
							addr_stack @a0, frame.const_width
							t1:32 = mem8[a0 + a2]
							if t1:32 ~= 0 then
								a0:32 = mem16[cur + IrInsn.width]
								if t1:32 >=u a0:32 then
									// Mask to dst width (e.g. MOV.32 of CONST.64)
									addr_stack @a0, frame.const_val
									t1 = mem64[a0 + a2 * 8]
									a0:32 = mem16[cur + IrInsn.width]
									if a0:32 == 8 then
										movi @a3, 0xff
										t1 &= a3
									elseif a0:32 == 16 then
										movi @a3, 0xffff
										t1 &= a3
									elseif a0:32 == 32 then
										movi @a3, 0xffffffff
										t1 &= a3
									end
									mem64[cur + IrInsn.imm] = t1
									t1 = IrOp.CONST
									mem16[cur + IrInsn.op] = t1:32
									t1 = -1
									mem32[cur + IrInsn.src0] = t1:32
									mem32[cur + IrInsn.src1] = t1:32
									mem32[cur + IrInsn.src2] = t1:32
									goto .p1b_update_dst
								end
							end
						end
					end
					// Alias-substituted self MOV.64 -> DEAD (narrower widths zero-extend)
					a2:32 = mem32[cur + IrInsn.src0]
					a3:32 = mem32[cur + IrInsn.dst]
					if a2:32 == a3:32 then
						t1:32 = mem16[cur + IrInsn.width]
						if t1:32 == 64 then
							t1:32 = mem16[cur + IrInsn.flags]
							t1 |= IRF_DEAD
							mem16[cur + IrInsn.flags] = t1:32
							idx += 1
							continue
						end
					end
					goto .p1b_update_dst
				end
				if t0 == IrOp.NEG then
					a2:32 = mem32[cur + IrInsn.src0]
					t1 = 0
					if a2:32 >s 0 then
						if a2:32 <s 64 then
							addr_stack @a0, frame.const_width
							t1:32 = mem8[a0 + a2]
							if t1:32 ~= 0 then
								a0:32 = mem16[cur + IrInsn.width]
								if t1:32 <u a0:32 then
									t1 = 0
								end
							end
						end
					end
					if t1:32 ~= 0 then
						addr_stack @a0, frame.const_val
						t1 = mem64[a0 + a2 * 8]
						t1 = -t1
						goto .p1b_store_const
					end
					goto .p1b_update_dst
				end
				if t0 == IrOp.NOT then
					a2:32 = mem32[cur + IrInsn.src0]
					t1 = 0
					if a2:32 >s 0 then
						if a2:32 <s 64 then
							addr_stack @a0, frame.const_width
							t1:32 = mem8[a0 + a2]
							if t1:32 ~= 0 then
								a0:32 = mem16[cur + IrInsn.width]
								if t1:32 <u a0:32 then
									t1 = 0
								end
							end
						end
					end
					if t1:32 ~= 0 then
						addr_stack @a0, frame.const_val
						t1 = mem64[a0 + a2 * 8]
						t1 = ~t1
						goto .p1b_store_const
					end
					goto .p1b_update_dst
				end
				// Binary pure ALU ops: ADD SUB MUL AND OR XOR SHL SHR SAR
				if t0 >=u IrOp.ADD then
					if t0 <=u IrOp.SAR then
						if t0 <=u IrOp.MUL then
							goto .p1b_bin
						end
						if t0 >=u IrOp.AND then
							if t0 <=u IrOp.XOR then
								goto .p1b_bin
							end
							if t0 >=u IrOp.SHL then
								goto .p1b_bin
							end
						end
					end
				end
				goto .p1b_update_dst

				.p1b_bin:
				a2:32 = mem32[cur + IrInsn.src0]
				t1 = 0
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						addr_stack @a0, frame.const_width
						t1:32 = mem8[a0 + a2]
						if t1:32 ~= 0 then
							a0:32 = mem16[cur + IrInsn.width]
							if t1:32 <u a0:32 then
								t1 = 0
							end
						end
					end
				end
				if t1:32 ~= 0 then
					addr_stack @a0, frame.const_val
					a3 = mem64[a0 + a2 * 8]
					// Mask src0 constant to op width
					a0:32 = mem16[cur + IrInsn.width]
					if a0:32 == 8 then
						movi @t1, 0xff
						a3 &= t1
					elseif a0:32 == 16 then
						movi @t1, 0xffff
						a3 &= t1
					elseif a0:32 == 32 then
						movi @t1, 0xffffffff
						a3 &= t1
					end
					a1:32 = mem32[cur + IrInsn.src1]
					if a1:32 <s 0 then
						// Immediate operand: width-mask and normalize imm
						a1 = mem64[cur + IrInsn.imm]
						a0:32 = mem16[cur + IrInsn.width]
						if a0:32 == 8 then
							movi @t1, 0xff
							a1 &= t1
						elseif a0:32 == 16 then
							movi @t1, 0xffff
							a1 &= t1
						elseif a0:32 == 32 then
							movi @t1, 0xffffffff
							a1 &= t1
						end
						mem64[cur + IrInsn.imm] = a1
						goto .p1b_fold2
					end
					t1 = 0
					if a1:32 >s 0 then
						if a1:32 <s 64 then
							addr_stack @a0, frame.const_width
							t1:32 = mem8[a0 + a1]
							if t1:32 ~= 0 then
								a0:32 = mem16[cur + IrInsn.width]
								if t1:32 <u a0:32 then
									t1 = 0
								end
							end
						end
					end
					if t1:32 ~= 0 then
						addr_stack @a0, frame.const_val
						a1 = mem64[a0 + a1 * 8]
						a0:32 = mem16[cur + IrInsn.width]
						if a0:32 == 8 then
							movi @t1, 0xff
							a1 &= t1
						elseif a0:32 == 16 then
							movi @t1, 0xffff
							a1 &= t1
						elseif a0:32 == 32 then
							movi @t1, 0xffffffff
							a1 &= t1
						end
						goto .p1b_fold2
					end
					if t0 == IrOp.ADD then
						goto .p1b_swap
					end
					if t0 == IrOp.MUL then
						goto .p1b_swap
					end
					if t0 == IrOp.AND then
						goto .p1b_swap
					end
					if t0 == IrOp.OR then
						goto .p1b_swap
					end
					if t0 == IrOp.XOR then
						goto .p1b_swap
					end
					goto .p1b_update_dst
				end
				if a2:32 >=s 0 then
					a1:32 = mem32[cur + IrInsn.src1]
					// Immediate operand: width-mask and test identities
					if a1:32 <s 0 then
						a1 = mem64[cur + IrInsn.imm]
						a0:32 = mem16[cur + IrInsn.width]
						if a0:32 == 8 then
							movi @t1, 0xff
							a1 &= t1
						elseif a0:32 == 16 then
							movi @t1, 0xffff
							a1 &= t1
						elseif a0:32 == 32 then
							movi @t1, 0xffffffff
							a1 &= t1
						end
						mem64[cur + IrInsn.imm] = a1
						goto .p1b_ident
					end
					t1 = 0
					if t0 <=u IrOp.MUL then
						t1 = 1
					elseif t0 >=u IrOp.AND then
						if t0 <=u IrOp.XOR then
							t1 = 1
						elseif t0 >=u IrOp.SHL then
							if t0 <=u IrOp.SAR then
								t1 = 1
							end
						end
					end
					if t1 ~= 0 then
						if a1:32 >s 0 then
							if a1:32 <s 64 then
								addr_stack @a0, frame.const_width
								t1:32 = mem8[a0 + a1]
								if t1:32 ~= 0 then
									a0:32 = mem16[cur + IrInsn.width]
									if t1:32 <u a0:32 then
										t1 = 0
									end
								end
								if t1:32 ~= 0 then
									addr_stack @a0, frame.const_val
									a3 = mem64[a0 + a1 * 8]
									a0:32 = mem16[cur + IrInsn.width]
									if a0:32 == 8 then
										movi @t1, 0xff
										a3 &= t1
									elseif a0:32 == 16 then
										movi @t1, 0xffff
										a3 &= t1
									elseif a0:32 == 32 then
										movi @t1, 0xffffffff
										a3 &= t1
									end
									a0 = -1
									mem32[cur + IrInsn.src1] = a0:32
									mem64[cur + IrInsn.imm] = a3
									goto .p1b_ident
								end
							end
						end
					end
				end
				goto .p1b_update_dst

				.p1b_swap:
				a0:32 = mem16[cur + IrInsn.width]
				if a0:32 == 8 then
					movi @t1, 0xff
					a3 &= t1
				elseif a0:32 == 16 then
					movi @t1, 0xffff
					a3 &= t1
				elseif a0:32 == 32 then
					movi @t1, 0xffffffff
					a3 &= t1
				end
				mem32[cur + IrInsn.src0] = a1:32
				a0 = -1
				mem32[cur + IrInsn.src1] = a0:32
				mem64[cur + IrInsn.imm] = a3
				goto .p1b_ident

				.p1b_fold2:
				t1 = a3
				if t0 == IrOp.ADD then
					t1 += a1
				elseif t0 == IrOp.SUB then
					t1 -= a1
				elseif t0 == IrOp.MUL then
					t1 *= a1
				elseif t0 == IrOp.AND then
					t1 &= a1
				elseif t0 == IrOp.OR then
					t1 |= a1
				elseif t0 == IrOp.XOR then
					t1 ^= a1
				elseif t0 == IrOp.SHL then
					if a1 >=u 64 then
						goto .p1b_update_dst
					end
					a0:32 = mem16[cur + IrInsn.width]
					if a1:32 >=u a0:32 then
						goto .p1b_update_dst
					end
					a2 = a1
					a2 &= 32
					if a2 ~= 0 then
						t1 <<= 32
					end
					a2 = a1
					a2 &= 16
					if a2 ~= 0 then
						t1 <<= 16
					end
					a2 = a1
					a2 &= 8
					if a2 ~= 0 then
						t1 <<= 8
					end
					a2 = a1
					a2 &= 4
					if a2 ~= 0 then
						t1 <<= 4
					end
					a2 = a1
					a2 &= 2
					if a2 ~= 0 then
						t1 <<= 2
					end
					a2 = a1
					a2 &= 1
					if a2 ~= 0 then
						t1 <<= 1
					end
				elseif t0 == IrOp.SHR then
					if a1 >=u 64 then
						goto .p1b_update_dst
					end
					a0:32 = mem16[cur + IrInsn.width]
					if a1:32 >=u a0:32 then
						goto .p1b_update_dst
					end
					if a0:32 == 8 then
						movi @a2, 0xff
						t1 &= a2
					elseif a0:32 == 16 then
						movi @a2, 0xffff
						t1 &= a2
					elseif a0:32 == 32 then
						movi @a2, 0xffffffff
						t1 &= a2
					end
					a2 = a1
					a2 &= 32
					if a2 ~= 0 then
						t1 >>= 32
					end
					a2 = a1
					a2 &= 16
					if a2 ~= 0 then
						t1 >>= 16
					end
					a2 = a1
					a2 &= 8
					if a2 ~= 0 then
						t1 >>= 8
					end
					a2 = a1
					a2 &= 4
					if a2 ~= 0 then
						t1 >>= 4
					end
					a2 = a1
					a2 &= 2
					if a2 ~= 0 then
						t1 >>= 2
					end
					a2 = a1
					a2 &= 1
					if a2 ~= 0 then
						t1 >>= 1
					end
				elseif t0 == IrOp.SAR then
					if a1 >=u 64 then
						goto .p1b_update_dst
					end
					a0:32 = mem16[cur + IrInsn.width]
					if a1:32 >=u a0:32 then
						goto .p1b_update_dst
					end
					if a0:32 == 8 then
						t1 = sext8(t1)
					elseif a0:32 == 16 then
						t1 = sext16(t1)
					elseif a0:32 == 32 then
						t1 = sext32(t1)
					end
					a2 = a1
					a2 &= 32
					if a2 ~= 0 then
						t1 >>>= 32
					end
					a2 = a1
					a2 &= 16
					if a2 ~= 0 then
						t1 >>>= 16
					end
					a2 = a1
					a2 &= 8
					if a2 ~= 0 then
						t1 >>>= 8
					end
					a2 = a1
					a2 &= 4
					if a2 ~= 0 then
						t1 >>>= 4
					end
					a2 = a1
					a2 &= 2
					if a2 ~= 0 then
						t1 >>>= 2
					end
					a2 = a1
					a2 &= 1
					if a2 ~= 0 then
						t1 >>>= 1
					end
				else
					goto .p1b_update_dst
				end
				goto .p1b_store_const

				.p1b_store_const:
				a0:32 = mem16[cur + IrInsn.width]
				if a0:32 == 8 then
					movi @a2, 0xff
					t1 &= a2
				elseif a0:32 == 16 then
					movi @a2, 0xffff
					t1 &= a2
				elseif a0:32 == 32 then
					movi @a2, 0xffffffff
					t1 &= a2
				end
				mem64[cur + IrInsn.imm] = t1
				a0 = IrOp.CONST
				mem16[cur + IrInsn.op] = a0:32
				a0 = -1
				mem32[cur + IrInsn.src0] = a0:32
				mem32[cur + IrInsn.src1] = a0:32
				mem32[cur + IrInsn.src2] = a0:32
				goto .p1b_update_dst

				.p1b_ident:
				t0:32 = mem16[cur + IrInsn.op]
				t1 = mem64[cur + IrInsn.imm]
				if t1 == 0 then
					if t0 == IrOp.MUL then
						goto .p1b_to_const0
					end
					if t0 == IrOp.AND then
						goto .p1b_to_const0
					end
					if t0 == IrOp.ADD then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.SUB then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.OR then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.XOR then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.SHL then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.SHR then
						goto .p1b_ident_mov
					end
					if t0 == IrOp.SAR then
						goto .p1b_ident_mov
					end
				elseif t1 == 1 then
					if t0 == IrOp.MUL then
						goto .p1b_ident_mov
					end
				end
				goto .p1b_update_dst

				.p1b_ident_mov:
				a2:32 = mem32[cur + IrInsn.src0]
				if a2:32 <s 0 then
					goto .p1b_update_dst
				end
				goto .p1b_to_mov

				.p1b_to_mov:
				a0 = IrOp.MOV
				mem16[cur + IrInsn.op] = a0:32
				a0 = 0
				mem64[cur + IrInsn.imm] = a0
				a0 = -1
				mem32[cur + IrInsn.src1] = a0:32
				mem32[cur + IrInsn.src2] = a0:32
				a2:32 = mem32[cur + IrInsn.dst]
				a3:32 = mem32[cur + IrInsn.src0]
				if a2:32 == a3:32 then
					t1:32 = mem16[cur + IrInsn.width]
					if t1:32 == 64 then
						t1:32 = mem16[cur + IrInsn.flags]
						t1 |= IRF_DEAD
						mem16[cur + IrInsn.flags] = t1:32
						idx += 1
						continue
					end
				end
				goto .p1b_update_dst

				.p1b_to_const0:
				a0 = IrOp.CONST
				mem16[cur + IrInsn.op] = a0:32
				a0 = 0
				mem64[cur + IrInsn.imm] = a0
				a0 = -1
				mem32[cur + IrInsn.src0] = a0:32
				mem32[cur + IrInsn.src1] = a0:32
				mem32[cur + IrInsn.src2] = a0:32
				goto .p1b_update_dst

				.p1b_volatile:
				// Volatile instruction: conservatively invalidate dst alias & const state
				a2:32 = mem32[cur + IrInsn.dst]
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						addr_stack @a0, frame.alias
						a1 = 1
						while a1 <u 64 do
							a3:32 = mem32[a0 + a1 * 4]
							if a3:32 == a2:32 then
								mem32[a0 + a1 * 4] = a1:32
							end
							a1 += 1
						end
						mem32[a0 + a2 * 4] = a2:32
						addr_stack @a0, frame.const_width
						a3 = 0
						mem8[a0 + a2] = a3
					end
				end
				idx += 1
				continue

				.p1b_update_dst:
				// Normalize CONST immediates to width (8/16/32; 64 unchanged)
				t0:32 = mem16[cur + IrInsn.op]
				if t0 == IrOp.CONST then
					a3:32 = mem16[cur + IrInsn.width]
					t1 = mem64[cur + IrInsn.imm]
					if a3:32 == 8 then
						movi @a0, 0xff
						t1 &= a0
						mem64[cur + IrInsn.imm] = t1
					elseif a3:32 == 16 then
						movi @a0, 0xffff
						t1 &= a0
						mem64[cur + IrInsn.imm] = t1
					elseif a3:32 == 32 then
						movi @a0, 0xffffffff
						t1 &= a0
						mem64[cur + IrInsn.imm] = t1
					end
				end
				// Update alias[] and const state for dst
				a2:32 = mem32[cur + IrInsn.dst]
				if a2:32 >s 0 then
					if a2:32 <s 64 then
						addr_stack @a0, frame.alias
						// Invalidate any k where alias[k] == dst
						a1 = 1
						while a1 <u 64 do
							a3:32 = mem32[a0 + a1 * 4]
							if a3:32 == a2:32 then
								mem32[a0 + a1 * 4] = a1:32
							end
							a1 += 1
						end
						t0:32 = mem16[cur + IrInsn.op]
						if t0 == IrOp.MOV then
							a3:32 = mem32[cur + IrInsn.src0]
							if a3:32 >s 0 then
								if a3:32 <s 64 then
									mem32[a0 + a2 * 4] = a3:32
								else
									mem32[a0 + a2 * 4] = a2:32
								end
							else
								mem32[a0 + a2 * 4] = a2:32
							end
						else
							mem32[a0 + a2 * 4] = a2:32
						end
						addr_stack @a0, frame.const_width
						t0 = 0
						mem8[a0 + a2] = t0
						t0:32 = mem16[cur + IrInsn.op]
						if t0 == IrOp.CONST then
							a3:32 = mem16[cur + IrInsn.width]
							t1 = 0
							if a3:32 == 8 then
								t1 = 1
							elseif a3:32 == 16 then
								t1 = 1
							elseif a3:32 == 32 then
								t1 = 1
							elseif a3:32 == 64 then
								t1 = 1
							end
							if t1 ~= 0 then
								mem8[a0 + a2] = a3:32
								addr_stack @t0, frame.const_val
								t1 = mem64[cur + IrInsn.imm]
								mem64[t0 + a2 * 8] = t1
							end
						end
					end
				end
				idx += 1
			end

			// Pass 1c: Coalesce `op R, ...; MOV RET0, R; RET` -> `op RET0, ...; RET` (unifies aapcs64 & sysv_x64!)
			idx = 1
			while idx <u cnt do
				cur = idx
				cur <<= 4
				t0 = cur
				t0 <<= 1
				cur += t0
				cur += base
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_DEAD
				t1:32 = mem16[cur + IrInsn.flags]
				t1 &= IRF_VOLATILE
				t0 |= t1
				if t0 == 0 then
					t0:32 = mem16[cur + IrInsn.op]
					if t0 == IrOp.MOV then
						a2:32 = mem32[cur + IrInsn.dst]
						if a2:32 == RegRole.RET0 then
							a3:32 = mem32[cur + IrInsn.src0]
							if a3:32 >s 0 then
								if a3:32 ~= RegRole.RET0 then
									// Check if next insn is RET and prev insn wrote dst == a3
									a0 = idx
									a0 += 1
									if a0 <u cnt then
										a1 = a0
										a1 <<= 4
										t0 = a1
										t0 <<= 1
										a1 += t0
										a1 += base
										t1:32 = mem16[a1 + IrInsn.op]
										if t1 == IrOp.RET then
											a0 = idx
											a0 -= 1
											a1 = a0
											a1 <<= 4
											t0 = a1
											t0 <<= 1
											a1 += t0
											a1 += base
											t1:32 = mem16[a1 + IrInsn.flags]
											t0:32 = t1:32
											t1 &= IRF_DEAD
											t0 &= IRF_VOLATILE
											t1 |= t0
											if t1 == 0 then
												t1:32 = mem32[a1 + IrInsn.dst]
												if t1:32 == a3:32 then
													t0 = RegRole.RET0
													mem32[a1 + IrInsn.dst] = t0:32
													t0:32 = mem16[cur + IrInsn.flags]
													t0 |= IRF_DEAD
													mem16[cur + IrInsn.flags] = t0:32
												end
											end
										end
									end
								end
							end
						end
					end
				end
				idx += 1
			end

			// Pass 2: Backward liveness & dead-flag/dead-def elimination (for canonical roles 1..63)
			// RET0(7), RET1(8), SP(9) are live at exit by ABI convention
			movi @used_mask, (1 << RegRole.RET0) | (1 << RegRole.RET1) | (1 << RegRole.SP)
			idx = cnt
			while idx >u 0 do
				idx -= 1
				cur = idx
				cur <<= 4
				t0 = cur
				t0 <<= 1
				cur += t0
				cur += base
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 ~= 0 then
					continue
				end
				t0:32 = mem16[cur + IrInsn.op]
				a0 = t0
				invoke op_has_side_effects
				a2 = r0
				t1:32 = mem16[cur + IrInsn.flags]
				t1 &= IRF_VOLATILE
				a2 |= t1
				// Check if dst is pure and dead (only for tracked canonical roles 1..63)
				if a2 == 0 then
					a3:32 = mem32[cur + IrInsn.dst]
					if a3:32 >s 0 then
						if a3:32 <s 64 then
							addr @t0, _bit64_tbl
							t0 = mem64[t0 + a3 * 8]
							t1 = used_mask
							t1 &= t0
							if t1 == 0 then
								// Dead pure write (e.g. dead flags or dead scratch)!
								t1:32 = mem16[cur + IrInsn.flags]
								t1 |= IRF_DEAD
								mem16[cur + IrInsn.flags] = t1:32
								continue
							end
							// Clear dst bit (overwritten here before earlier instructions)
							t0 = ~t0
							used_mask &= t0
						end
					end
				else
					// Side-effecting CALL kills RET0/RET1 before call and reads ARG0..ARG5
					t0:32 = mem16[cur + IrInsn.op]
					if t0 == IrOp.CALL then
						movi @t1, (1 << RegRole.ARG0) | (1 << RegRole.ARG1) | (1 << RegRole.ARG2) | (1 << RegRole.ARG3) | (1 << RegRole.ARG4) | (1 << RegRole.ARG5) | (1 << RegRole.SP)
						used_mask |= t1
					elseif t0 == IrOp.CALL_IND then
						movi @t1, (1 << RegRole.ARG0) | (1 << RegRole.ARG1) | (1 << RegRole.ARG2) | (1 << RegRole.ARG3) | (1 << RegRole.ARG4) | (1 << RegRole.ARG5) | (1 << RegRole.SP)
						used_mask |= t1
					elseif t0 == IrOp.CBR then
						t1 = 1 << RegRole.FLAGS
						used_mask |= t1
					end
				end
				// Mark src0, src1, src2 as live
				a3:32 = mem32[cur + IrInsn.src0]
				if a3:32 >s 0 then
					if a3:32 <s 64 then
						addr @t0, _bit64_tbl
						t0 = mem64[t0 + a3 * 8]
						used_mask |= t0
					end
				end
				a3:32 = mem32[cur + IrInsn.src1]
				if a3:32 >s 0 then
					if a3:32 <s 64 then
						addr @t0, _bit64_tbl
						t0 = mem64[t0 + a3 * 8]
						used_mask |= t0
					end
				end
				a3:32 = mem32[cur + IrInsn.src2]
				if a3:32 >s 0 then
					if a3:32 <s 64 then
						addr @t0, _bit64_tbl
						t0 = mem64[t0 + a3 * 8]
						used_mask |= t0
					end
				end
			end

			// Count live non-dead ops
			r0 = 0
			idx = 0
			while idx <u cnt do
				cur = idx
				cur <<= 4
				t0 = cur
				t0 <<= 1
				cur += t0
				cur += base
				t0:32 = mem16[cur + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 == 0 then
					r0 += 1
				end
				idx += 1
			end
			.nir_ret:
		end
		ret
	end

// semantic_hash(insns: *const IrInsn, count: u64) -> u64 FNV-1a canonical hash of live normalized ops
// Invariant to machine VAs and dead instructions!
semantic_hash:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let base @ abi.s0, cnt @ abi.s1, idx @ abi.s2, h @ abi.s3, prime @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			base = a0
			cnt = a1
			movi @h, 0xcbf29ce484222325
			movi @prime, 0x100000001b3
			idx = 0
			while idx <u cnt do
				a2 = idx
				a2 <<= 4
				t0 = a2
				t0 <<= 1
				a2 += t0
				a2 += base
				t0:32 = mem16[a2 + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 ~= 0 then
					idx += 1
					continue
				end
				// Mix op, width, dst, src0, src1, src2, imm (deliberately excluding machine VA!)
				t0:32 = mem16[a2 + IrInsn.op]
				h ^= t0
				h *= prime
				t0:32 = mem16[a2 + IrInsn.width]
				h ^= t0
				h *= prime
				a3:32 = mem32[a2 + IrInsn.dst]
				h ^= a3
				h *= prime
				a3:32 = mem32[a2 + IrInsn.src0]
				h ^= a3
				h *= prime
				a3:32 = mem32[a2 + IrInsn.src1]
				h ^= a3
				h *= prime
				a3:32 = mem32[a2 + IrInsn.src2]
				h ^= a3
				h *= prime
				t1 = mem64[a2 + IrInsn.imm]
				h ^= t1
				h *= prime
				idx += 1
			end
			r0 = h
		end
		ret
	end

// compare_ir(insns_a, cnt_a, insns_b, cnt_b) -> EquivStatus
compare_ir:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(rep: u8[EquivReport.SIZE]), align 16
			// Pack counts: low32 = cnt_a, high32 = cnt_b
			t0 = a3
			t0 <<= 32
			a1:32 = a1:32
			t0 |= a1
			a1 = a2
			a2 = t0
			addr_stack @a3, frame.rep
			invoke compare_ir_detail
		end
		ret
	end

// compare_ir_detail(insns_a, insns_b, counts_packed=(cnt_b<<32)|cnt_a, out_rep: *EquivReport) -> EquivStatus
compare_ir_detail:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let ptr_a @ abi.s0, ptr_b @ abi.s1, rep @ abi.s2, ia @ abi.s3, ib @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt_a: u64, cnt_b: u64, live_a: u64, live_b: u64, matched: u64, has_unk: u64), align 16
			ptr_a = a0
			ptr_b = a1
			rep = a3
			t0:32 = a2:32
			mem64[stack + frame.cnt_a] = t0
			t1 = a2
			t1 >>= 32
			mem64[stack + frame.cnt_b] = t1

			// Compute canonical hashes of both normalized streams
			a0 = ptr_a
			a1 = t0
			invoke semantic_hash
			mem64[rep + EquivReport.hash_a] = r0
			a0 = ptr_b
			a1 = mem64[stack + frame.cnt_b]
			invoke semantic_hash
			mem64[rep + EquivReport.hash_b] = r0

			t0 = 0
			mem64[stack + frame.live_a] = t0
			mem64[stack + frame.live_b] = t0
			mem64[stack + frame.matched] = t0
			mem64[stack + frame.has_unk] = t0
			mem64[rep + EquivReport.div_va_a] = t0
			mem64[rep + EquivReport.div_va_b] = t0

			// Count live ops & detect IR_UNKNOWN (honest INCONCLUSIVE if unknown op present!)
			ia = 0
			t1 = mem64[stack + frame.cnt_a]
			while ia <u t1 do
				a0 = ia
				a0 <<= 4
				t0 = a0
				t0 <<= 1
				a0 += t0
				a0 += ptr_a
				t0:32 = mem16[a0 + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 == 0 then
					a1 = mem64[stack + frame.live_a]
					a1 += 1
					mem64[stack + frame.live_a] = a1
					t0:32 = mem16[a0 + IrInsn.op]
					if t0 == IrOp.UNKNOWN then
						a1 = 1
						mem64[stack + frame.has_unk] = a1
					end
				end
				ia += 1
			end
			ib = 0
			t1 = mem64[stack + frame.cnt_b]
			while ib <u t1 do
				a0 = ib
				a0 <<= 4
				t0 = a0
				t0 <<= 1
				a0 += t0
				a0 += ptr_b
				t0:32 = mem16[a0 + IrInsn.flags]
				t0 &= IRF_DEAD
				if t0 == 0 then
					a1 = mem64[stack + frame.live_b]
					a1 += 1
					mem64[stack + frame.live_b] = a1
					t0:32 = mem16[a0 + IrInsn.op]
					if t0 == IrOp.UNKNOWN then
						a1 = 1
						mem64[stack + frame.has_unk] = a1
					end
				end
				ib += 1
			end

			t0 = mem64[stack + frame.live_a]
			mem64[rep + EquivReport.total_a] = t0
			t0 = mem64[stack + frame.live_b]
			mem64[rep + EquivReport.total_b] = t0

			// Lockstep live-op comparison to locate first exact semantic divergence
			ia = 0
			ib = 0
			.cid_lp:
			a3 = mem64[stack + frame.cnt_a]
			while ia <u a3 do
				a0 = ia
				a0 <<= 4
				t0 = a0
				t0 <<= 1
				a0 += t0
				a0 += ptr_a
				t1:32 = mem16[a0 + IrInsn.flags]
				t1 &= IRF_DEAD
				if t1 == 0 then
					break
				end
				ia += 1
			end
			t1 = mem64[stack + frame.cnt_b]
			while ib <u t1 do
				a1 = ib
				a1 <<= 4
				t0 = a1
				t0 <<= 1
				a1 += t0
				a1 += ptr_b
				a2:32 = mem16[a1 + IrInsn.flags]
				a2 &= IRF_DEAD
				if a2 == 0 then
					break
				end
				ib += 1
			end
			t0 = mem64[stack + frame.cnt_a]
			if ia >=u t0 then
				if ib >=u t1 then
					// Both streams exhausted with 100% live-op match!
					a2 = mem64[stack + frame.matched]
					mem64[rep + EquivReport.matched_ops] = a2
					a2 = mem64[stack + frame.has_unk]
					if a2 ~= 0 then
						r0 = EquivStatus.INCONCLUSIVE
					else
						r0 = EquivStatus.NORMALIZED
					end
					mem64[rep + EquivReport.status] = r0
					goto .cid_ret
				end
				// Extra live op in B
				a1 = ib
				a1 <<= 4
				t0 = a1
				t0 <<= 1
				a1 += t0
				a1 += ptr_b
				t0 = mem64[a1 + IrInsn.va]
				mem64[rep + EquivReport.div_va_b] = t0
				a2 = mem64[stack + frame.matched]
				mem64[rep + EquivReport.matched_ops] = a2
				r0 = EquivStatus.DIVERGENT
				mem64[rep + EquivReport.status] = r0
				goto .cid_ret
			end
			if ib >=u t1 then
				// Extra live op in A
				a0 = ia
				a0 <<= 4
				t0 = a0
				t0 <<= 1
				a0 += t0
				a0 += ptr_a
				t0 = mem64[a0 + IrInsn.va]
				mem64[rep + EquivReport.div_va_a] = t0
				a2 = mem64[stack + frame.matched]
				mem64[rep + EquivReport.matched_ops] = a2
				r0 = EquivStatus.DIVERGENT
				mem64[rep + EquivReport.status] = r0
				goto .cid_ret
			end

			// Compare live op A[ia] vs B[ib] (op, width, dst, src0, src1, src2, imm)
			a0 = ia
			a0 <<= 4
			t0 = a0
			t0 <<= 1
			a0 += t0
			a0 += ptr_a
			a1 = ib
			a1 <<= 4
			t0 = a1
			t0 <<= 1
			a1 += t0
			a1 += ptr_b
			t0:32 = mem16[a0 + IrInsn.op]
			t1:32 = mem16[a1 + IrInsn.op]
			if t0 ~= t1 then
				goto .cid_div
			end
			t0:32 = mem16[a0 + IrInsn.width]
			t1:32 = mem16[a1 + IrInsn.width]
			if t0 ~= t1 then
				goto .cid_div
			end
			t0:32 = mem32[a0 + IrInsn.dst]
			t1:32 = mem32[a1 + IrInsn.dst]
			if t0:32 ~= t1:32 then
				goto .cid_div
			end
			t0:32 = mem32[a0 + IrInsn.src0]
			t1:32 = mem32[a1 + IrInsn.src0]
			if t0:32 ~= t1:32 then
				goto .cid_div
			end
			t0:32 = mem32[a0 + IrInsn.src1]
			t1:32 = mem32[a1 + IrInsn.src1]
			if t0:32 ~= t1:32 then
				goto .cid_div
			end
			t0:32 = mem32[a0 + IrInsn.src2]
			t1:32 = mem32[a1 + IrInsn.src2]
			if t0:32 ~= t1:32 then
				goto .cid_div
			end
			t0 = mem64[a0 + IrInsn.imm]
			t1 = mem64[a1 + IrInsn.imm]
			if t0 ~= t1 then
				goto .cid_div
			end

			t0 = mem64[stack + frame.matched]
			t0 += 1
			mem64[stack + frame.matched] = t0
			ia += 1
			ib += 1
			goto .cid_lp

			.cid_div:
			t0 = mem64[a0 + IrInsn.va]
			mem64[rep + EquivReport.div_va_a] = t0
			t1 = mem64[a1 + IrInsn.va]
			mem64[rep + EquivReport.div_va_b] = t1
			a2 = mem64[stack + frame.matched]
			mem64[rep + EquivReport.matched_ops] = a2
			r0 = EquivStatus.DIVERGENT
			mem64[rep + EquivReport.status] = r0
			.cid_ret:
		end
		ret
	end

end
