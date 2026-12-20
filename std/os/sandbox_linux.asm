// std/os/sandbox_linux.asm — Layer 2: Linux seccomp-bpf & Landlock Process Sandboxing
// Targets: `sysv_x64`, `aapcs64`.
// Emits 0 bytes on import. Pin-safe (never touches abi.s5 / r15 / x28).
// Regions: text (zero transitive emits; caller-owned SeccompProgram storage).

module_version 1, 0, 0

import "../abi/linux.asm" as sys
import "../abi/sandbox.asm" as sbx

SECCOMP_MAX_INSNS = 64
SECCOMP_MAX_ALLOW = 56

struct SeccompProgram, layout=c
	count: u32
	_pad:  u32
	insns: sbx.SockFilter[64]
end
assert SeccompProgram.SIZE == 520
assert SeccompProgram.insns == 8

// hydro: function build_strict_filter(prog: *SeccompProgram, audit_arch: u32, allow_nrs: *const u32, allow_count: u32): bool
contract build_strict_filter
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

// hydro: function install_seccomp(prog: *const SeccompProgram): i64
contract install_seccomp
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

// hydro: function install_landlock_deny_fs(handled_fs: u64): i64
contract install_landlock_deny_fs
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

region text, align=16

align 4
build_strict_filter:
	do
		let prog @ abi.arg0, arch @ abi.arg1, nrs @ abi.arg2, cnt @ abi.arg3
		let t0 @ abi.t0, t1 @ abi.t1, rv0 @ abi.ret0
		let sprog @ abi.s0, sarch @ abi.s1, snrs @ abi.s2, scnt @ abi.s3, idx @ abi.s4

		if prog == 0 then
			rv0 = 0
			ret
		end
		movi @t0, 0xFFFFFFFF
		cnt &= t0
		if cnt >u SECCOMP_MAX_ALLOW then
			rv0 = 0
			ret
		end
		if cnt ~= 0 then
			if nrs == 0 then
				rv0 = 0
				ret
			end
		end
		arch &= t0
		movi @t1, sbx.AUDIT_ARCH_X86_64
		if arch ~= t1 then
			movi @t1, sbx.AUDIT_ARCH_AARCH64
			if arch ~= t1 then
				rv0 = 0
				ret
			end
		end

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			sprog = prog
			sarch = arch
			snrs = nrs
			scnt = cnt

			// Reject x32 ABI syscall numbers (bit 30 set) on x86-64
			movi @t0, sbx.AUDIT_ARCH_X86_64
			if sarch == t0 then
				idx = 0
				while idx <u scnt do
					t0 = idx
					t0 <<= 2
					t0 += snrs
					t1 = mem32[t0]
					movi @t0, 0x40000000
					t1 &= t0
					if t1 ~= 0 then
						rv0 = 0
						goto .bf_done
					end
					idx += 1
				end
			end

			// Zero header + instructions
			idx = 0
			t1 = 0
			while idx <u SeccompProgram.SIZE do
				t0 = sprog
				t0 += idx
				mem64[t0] = t1
				idx += 8
			end

			// [0] LD W ABS seccomp_data.arch
			t0 = sbx.BPF_LD | sbx.BPF_W | sbx.BPF_ABS
			mem16[sprog + SeccompProgram.insns + 0] = t0
			t0 = sbx.SECCOMP_DATA_ARCH_OFF
			mem32[sprog + SeccompProgram.insns + 4] = t0

			// [1] JEQ K audit_arch ? +1 : +0
			t0 = sbx.BPF_JMP | sbx.BPF_JEQ | sbx.BPF_K
			mem16[sprog + SeccompProgram.insns + 8] = t0
			t0 = 1
			mem8[sprog + SeccompProgram.insns + 10] = t0
			mem32[sprog + SeccompProgram.insns + 12] = sarch

			// [2] RET KILL_PROCESS on arch mismatch
			t0 = sbx.BPF_RET | sbx.BPF_K
			mem16[sprog + SeccompProgram.insns + 16] = t0
			movi @t0, sbx.SECCOMP_RET_KILL_PROCESS
			mem32[sprog + SeccompProgram.insns + 20] = t0

			// [3] LD W ABS seccomp_data.nr
			t0 = sbx.BPF_LD | sbx.BPF_W | sbx.BPF_ABS
			mem16[sprog + SeccompProgram.insns + 24] = t0
			t0 = sbx.SECCOMP_DATA_NR_OFF
			mem32[sprog + SeccompProgram.insns + 28] = t0

			// [4 .. 4+scnt-1] Allow list jumps to [5+scnt]
			idx = 0
			while idx <u scnt do
				t0 = idx
				t0 <<= 2
				t0 += snrs
				t1 = mem32[t0]

				t0 = idx
				t0 += 4
				t0 <<= 3
				t0 += sprog
				t0 += SeccompProgram.insns

				prog = sbx.BPF_JMP | sbx.BPF_JEQ | sbx.BPF_K
				mem16[t0 + 0] = prog
				prog = scnt
				prog -= idx
				mem8[t0 + 2] = prog
				prog = 0
				mem8[t0 + 3] = prog
				mem32[t0 + 4] = t1
				idx += 1
			end

			// [4 + scnt] Default deny: KILL_PROCESS
			t0 = scnt
			t0 += 4
			t0 <<= 3
			t0 += sprog
			t0 += SeccompProgram.insns
			t1 = sbx.BPF_RET | sbx.BPF_K
			mem16[t0 + 0] = t1
			movi @t1, sbx.SECCOMP_RET_KILL_PROCESS
			mem32[t0 + 4] = t1

			// [5 + scnt] Allow target: RET ALLOW
			t0 += 8
			t1 = sbx.BPF_RET | sbx.BPF_K
			mem16[t0 + 0] = t1
			movi @t1, sbx.SECCOMP_RET_ALLOW
			mem32[t0 + 4] = t1

			t0 = scnt
			t0 += 6
			mem32[sprog + SeccompProgram.count] = t0
			rv0 = 1
			.bf_done:
		end
		ret
	end

align 4
install_seccomp:
	do
		let prog @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, rv0 @ abi.ret0
		let sprog @ abi.s0, cnt @ abi.s1

		if prog == 0 then
			rv0 = -1
			ret
		end
		t0 = mem32[prog + SeccompProgram.count]
		if t0 == 0 then
			rv0 = -1
			ret
		end
		if t0 >u SECCOMP_MAX_INSNS then
			rv0 = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(fprog: sbx.SockFprog), align 16
			sprog = prog
			cnt = t0

			// prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)
			prog = sbx.PR_SET_NO_NEW_PRIVS
			a1 = 1
			a2 = 0
			a4 = 0
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_PRCTL
			if rv0 <s 0 then
				goto .is_done
			end

			// Build SockFprog on stack & call seccomp(SECCOMP_SET_MODE_FILTER, 0, &fprog)
			mem16[stack + frame.fprog + sbx.SockFprog.len] = cnt
			t0 = 0
			mem16[stack + frame.fprog + sbx.SockFprog.pad0] = t0
			mem32[stack + frame.fprog + sbx.SockFprog.pad1] = t0
			t0 = sprog
			t0 += SeccompProgram.insns
			mem64[stack + frame.fprog + sbx.SockFprog.filter] = t0

			prog = sbx.SECCOMP_SET_MODE_FILTER
			a1 = 0
			addr_stack @a2, frame.fprog
			sys_trap sys.SYS_SECCOMP
			.is_done:
		end
		ret
	end

align 4
install_landlock_deny_fs:
	do
		let hfs @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, rv0 @ abi.ret0
		let rfd @ abi.s0, rc @ abi.s1

		if hfs == 0 then
			rv0 = -1
			ret
		end

		frame save abi.lr, abi.s0, abi.s1, locals(attr: sbx.LandlockRulesetAttr), align 16
			mem64[stack + frame.attr + sbx.LandlockRulesetAttr.handled_access_fs] = hfs
			t0 = 0
			mem64[stack + frame.attr + sbx.LandlockRulesetAttr.handled_access_net] = t0
			mem64[stack + frame.attr + sbx.LandlockRulesetAttr.scoped] = t0

			// prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0)
			hfs = sbx.PR_SET_NO_NEW_PRIVS
			a1 = 1
			a2 = 0
			a4 = 0
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_PRCTL
			if rv0 <s 0 then
				goto .ll_done
			end

			// fd = landlock_create_ruleset(&attr, 8, 0)  (ABI v1 size = 8 bytes for handled_access_fs)
			addr_stack @hfs, frame.attr
			a1 = 8
			a2 = 0
			sys_trap sys.SYS_LANDLOCK_CREATE_RULESET
			if rv0 <s 0 then
				goto .ll_done
			end
			rfd = rv0

			// landlock_restrict_self(fd, 0)
			hfs = rfd
			a1 = 0
			sys_trap sys.SYS_LANDLOCK_RESTRICT_SELF
			rc = rv0

			hfs = rfd
			sys_trap sys.SYS_CLOSE
			rv0 = rc
			.ll_done:
		end
		ret
	end
end
