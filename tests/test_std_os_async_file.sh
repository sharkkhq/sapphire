#!/usr/bin/env bash
# tests/test_std_os_async_file.sh — Issue #292 verification:
#   std/os/async_file.asm: 0-byte import across 6 ABIs, 6-ABI contracts/lint/fmt/pin-safe,
#   dual-arch (sysv_x64 native + aapcs64 qemu) runtime suite with negative tests,
#   protected/freed caller memory (no post-start/post-release use), >64 KiB result growth,
#   stuck FIFO wait-timeout/abandon/late-completion race, fd cleanup count, and Win64 PE
#   fixture compile + optional live Windows run commands.
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_os_async_file.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_os_async_file.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee Across All 6 ABIs ==="
cat > "$TMP/imp_only.asm" <<'EOF'
import "std/os/async_file.asm" as af

assert af.AsyncFileJob.SIZE == 64
assert af.AsyncFileJob.ALIGN == 8
assert af.AsyncFileJob.op == 0
assert af.AsyncFileJob.result == 16
assert af.AsyncFileJob.data == 24
assert af.AsyncFileJob.thr_procs == 48
assert af.KIND_READ == 1
assert af.KIND_WRITE == 2
assert af.KIND_COPY == 3
assert af.STATE_RUNNING == 1
assert af.STATE_DONE == 2
assert af.WAIT_FOREVER == 0xffffffffffffffff
assert af.ERR_INVALID == -1000
assert af.ERR_NOSPACE == -1004
EOF
for target in sysv_x64 aapcs64 darwin_a64 darwin_x64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_only.asm" -o "$TMP/imp_${target}.bin"
	sz="$(wc -c < "$TMP/imp_${target}.bin" | tr -d ' ')"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 6 ABIs."

echo "=== 2. Direct 6-ABI --contracts --lint --fmt --pin-safe Gate ==="
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/async_file.asm"
echo "PASS: Direct 6-ABI check passed with 0 findings."

echo "=== 3. Combined 6-ABI Emitted Pin-Safe Contract Proofs ==="
cat > "$TMP/pin_6abi.asm" <<'EOF'
pin rt @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28, darwin_x64:r15, win64_x64:r15, win64_a64:x28
import "std/os/async_file.asm" as af

if_abi darwin
	org 0x100000000
elseif_abi win64
	org 0x1000
else
	org 0x400000
end

emit af.all_text
if_abi win64
	emit af.pe_iat
	emit af.pe_idt
	emit af.pe_rdata
end
EOF
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,darwin_x64,win64_x64,win64_a64 --contracts "$TMP/pin_6abi.asm" > "$TMP/pin_6abi.out"
grep -E '^(# target:|# check summary:)' "$TMP/pin_6abi.out"
if grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)' "$TMP/pin_6abi.out"; then
	cat "$TMP/pin_6abi.out"
	echo "FAIL: combined 6-ABI pin-safe proof had violations/unproven/findings"
	exit 1
fi
echo "PASS: Combined 6-ABI pin-safe proof clean (0 violated, 0 unproven, 0 findings)."

echo "=== 4. Dual-Arch Runtime + Negative + Stuck-Pipe Abandon Test (sysv_x64 + aapcs64) ==="
FIFO="$TMP/stuck.fifo"
rm -f "$FIFO"
mkfifo "$FIFO"

cat > "$TMP/runtime.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/async_file.asm" as af
import "std/os/fs.asm" as osfs
import "std/os/vm.asm" as vm
import "std/os/time.asm" as tm

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)
emit af.all_text

contract fail_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract count_fds
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile, abi.lr, flags
	stack_max 5120
	stack_net 0
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 2048
	noreturn
end

align 16
fail_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// count_fds() -> number of entries in /proc/self/fd
align 16
count_fds:
	do
		let res @ abi.ret0, rv @ abi.t0, cnt @ abi.s0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		frame save abi.lr, abi.s0, locals(dw: osfs.DirWalker, de: osfs.DirWalkEntry, scratch: u8[4096]), align 16
			addr_stack @a0, frame.dw
			addr.near @a1, s_procfd
			addr_stack @a2, frame.scratch
			movi @a3, 4096
			a4 = 1
			invoke osfs.dir_walk_init
			if res ~= 0 then
				movi @res, -1
				goto .cf_done
			end
			cnt = 0
			.cf_loop:
			addr_stack @a0, frame.dw
			addr_stack @a1, frame.de
			invoke osfs.dir_walk_next
			if res == 1 then
				cnt += 1
				goto .cf_loop
			end
			addr_stack @a0, frame.dw
			invoke osfs.dir_walk_close
			res = cnt
			.cf_done:
		end
		ret
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let job @ abi.s0, p @ abi.s1, i @ abi.s2, n @ abi.s3, base @ abi.s4
		frame locals(j: af.AsyncFileJob, rjob: af.AsyncFileJob, jobpage: u64, pathpage: u64, fdpage: u64, bigp: u64, tmp: u64), align 16
			// ---- 1. negative validation ----
			a0 = 0
			invoke af.init
			a0 = 0
			addr.near @a1, s_src
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 10
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = 0
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 11
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			addr.near @a1, s_empty
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 12
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			addr.near @a1, s_src
			a2 = 0
			a3 = 5
			invoke af.write_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 13
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			addr.near @a1, s_src
			a2 = 0
			invoke af.copy_start
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 14
				invoke fail_exit
			end
			a0 = 0
			invoke af.poll
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 15
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.poll
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 16
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			a1 = 0
			invoke af.wait
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 17
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release
			if res ~= 0 then
				a0 = 18
				invoke fail_exit
			end

			// baseline fd count
			invoke count_fds
			if res <s 0 then
				a0 = 19
				invoke fail_exit
			end
			mem64[stack + frame.tmp] = res

			// ---- 2. write job with caller path/payload pages protected immediately ----
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 20
				invoke fail_exit
			end
			mem64[stack + frame.pathpage] = res
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 21
				invoke fail_exit
			end
			mem64[stack + frame.fdpage] = res
			// copy path + payload into caller pages
			addr.near @p, s_src
			base = mem64[stack + frame.pathpage]
			i = 0
			repeat
				t0 = mem8[p + i]
				mem8[base + i] = t0
				i += 1
			until t0 == 0
			addr.near @p, s_payload
			base = mem64[stack + frame.fdpage]
			i = 0
			repeat
				t0 = mem8[p + i]
				mem8[base + i] = t0
				i += 1
			until t0 == 0
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			a1 = mem64[stack + frame.pathpage]
			a2 = mem64[stack + frame.fdpage]
			movi @a3, 17
			invoke af.write_start
			if res ~= 0 then
				a0 = 22
				invoke fail_exit
			end
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			a0 = mem64[stack + frame.fdpage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 23
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 24
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.length]
			if t0 ~= 17 then
				a0 = 25
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release
			if res ~= 0 then
				a0 = 26
				invoke fail_exit
			end
			// restore + free caller pages
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			a2 = vm.PROT_READ | vm.PROT_WRITE
			invoke vm.protect
			a0 = mem64[stack + frame.pathpage]
			movi @a1, 4096
			invoke vm.free
			a0 = mem64[stack + frame.fdpage]
			movi @a1, 4096
			a2 = vm.PROT_READ | vm.PROT_WRITE
			invoke vm.protect
			a0 = mem64[stack + frame.fdpage]
			movi @a1, 4096
			invoke vm.free

			// ---- 3. read job + result ownership ----
			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_src
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 30
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 31
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 32
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.length]
			if t0 ~= 17 then
				a0 = 33
				invoke fail_exit
			end
			p = mem64[stack + frame.rjob + af.AsyncFileJob.data]
			if p == 0 then
				a0 = 34
				invoke fail_exit
			end
			addr.near @base, s_payload
			i = 0
			while i <u 17 do
				t0 = mem8[p + i]
				t1 = mem8[base + i]
				if t0 ~= t1 then
					a0 = 35
					invoke fail_exit
				end
				i += 1
			end
			addr_stack @a0, frame.rjob
			invoke af.poll
			if res ~= 1 then
				a0 = 36
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			invoke af.release

			// ---- 4. copy job + read-back ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_src
			addr.near @a2, s_dst
			invoke af.copy_start
			if res ~= 0 then
				a0 = 40
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 41
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 42
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.length]
			if t0 ~= 17 then
				a0 = 43
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release
			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_dst
			a2 = 0
			invoke af.read_start
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 44
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 45
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			invoke af.release

			// ---- 4b. copy same file / hardlink / symlink preserves source ----
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_src
			addr.near @a2, s_src
			invoke af.copy_start
			if res ~= 0 then
				a0 = 46
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 47
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 48
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_hsrc
			addr.near @a2, s_hdst
			invoke af.copy_start
			if res ~= 0 then
				a0 = 49
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 54
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 55
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_ssrc
			addr.near @a2, s_sdst
			invoke af.copy_start
			if res ~= 0 then
				a0 = 56
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 57
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 58
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// copy to missing parent directory must fail and leave no scratch file
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_src
			addr.near @a2, s_baddst
			invoke af.copy_start
			if res ~= 0 then
				a0 = 59
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 67
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 >=s 0 then
				a0 = 68
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// copy missing source and write to missing parent must surface failures
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_missing
			addr.near @a2, s_dst
			invoke af.copy_start
			if res ~= 0 then
				a0 = 101
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 102
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 >=s 0 then
				a0 = 103
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_baddst
			addr.near @a2, s_payload
			movi @a3, 17
			invoke af.write_start
			if res ~= 0 then
				a0 = 104
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 105
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			if t0 >=s 0 then
				a0 = 106
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// ---- 5. max_bytes truncation + missing-file errors ----
			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_src
			a2 = 4
			invoke af.read_start
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 50
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			movi @t1, af.ERR_NOSPACE
			if t0 ~= t1 then
				a0 = 51
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			invoke af.release
			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_missing
			a2 = 0
			invoke af.read_start
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 52
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			if t0 >=s 0 then
				a0 = 53
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			invoke af.release

			// ---- 6. large 150000-byte write (caller payload freed immediately), read/remap, copy ----
			movi @a0, 150000
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 60
				invoke fail_exit
			end
			mem64[stack + frame.bigp] = res
			base = res
			i = 0
			movi @t1, 150000
			while i <u t1 do
				t0 = i
				t0 &= 255
				mem8[base + i] = t0
				i += 1
			end
			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_big
			a2 = mem64[stack + frame.bigp]
			movi @a3, 150000
			invoke af.write_start
			if res ~= 0 then
				a0 = 61
				invoke fail_exit
			end
			// free caller payload immediately; worker owns copied payload
			a0 = mem64[stack + frame.bigp]
			movi @a1, 150000
			invoke vm.free
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 62
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 63
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_big
			a2 = 0
			invoke af.read_start
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 64
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 65
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.length]
			if t0 ~= t1 then
				a0 = 66
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.capacity]
			if t0 <u t1 then
				a0 = 67
				invoke fail_exit
			end
			p = mem64[stack + frame.rjob + af.AsyncFileJob.data]
			i = 0
			while i <u t1 do
				t0 = i
				t0 &= 255
				t1 = mem8[p + i]
				if t1 ~= t0 then
					a0 = 68
					invoke fail_exit
				end
				i += 997
				movi @t1, 150000
			end
			addr_stack @a0, frame.rjob
			invoke af.release

			addr_stack @a0, frame.j
			invoke af.init
			addr_stack @a0, frame.j
			addr.near @a1, s_big
			addr.near @a2, s_bigcopy
			invoke af.copy_start
			if res ~= 0 then
				a0 = 69
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 70
				invoke fail_exit
			end
			t0 = mem64[stack + frame.j + af.AsyncFileJob.result]
			movi @t1, 150000
			if t0 ~= t1 then
				a0 = 71
				invoke fail_exit
			end
			addr_stack @a0, frame.j
			invoke af.release

			// fd count unchanged after normal jobs
			invoke count_fds
			t1 = mem64[stack + frame.tmp]
			if res ~= t1 then
				a0 = 72
				invoke fail_exit
			end

			// ---- 7. stuck FIFO: poll/wait timeout, busy, abandon, protect job, late completion ----
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 80
				invoke fail_exit
			end
			mem64[stack + frame.jobpage] = res
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 81
				invoke fail_exit
			end
			mem64[stack + frame.fdpage] = res
			addr.near @p, s_stuck
			base = mem64[stack + frame.fdpage]
			i = 0
			repeat
				t0 = mem8[p + i]
				mem8[base + i] = t0
				i += 1
			until t0 == 0
			job = mem64[stack + frame.jobpage]
			a0 = job
			invoke af.init
			a0 = job
			a1 = mem64[stack + frame.fdpage]
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 82
				invoke fail_exit
			end
			// worker owns copied path; protect caller path page
			a0 = mem64[stack + frame.fdpage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			a0 = job
			invoke af.poll
			if res ~= 0 then
				a0 = 83
				invoke fail_exit
			end
			a0 = job
			movi @a1, 20000000
			invoke af.wait
			if res ~= 0 then
				a0 = 84
				invoke fail_exit
			end
			// busy job check while stuck
			a0 = job
			addr.near @a1, s_src
			a2 = 0
			invoke af.read_start
			movi @t0, af.ERR_BUSY
			if res ~= t0 then
				a0 = 85
				invoke fail_exit
			end
			// abandon: returns immediately; caller job page can be protected
			a0 = job
			invoke af.abandon
			if res ~= 0 then
				a0 = 86
				invoke fail_exit
			end
			a0 = job
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			// late completion: open FIFO O_RDWR, write, close
			addr.near @a0, s_stuck
			invoke osfs.open_rw_create
			if res <s 0 then
				a0 = 87
				invoke fail_exit
			end
			p = res
			a0 = p
			addr.near @a1, s_late
			a2 = 5
			invoke osfs.write
			if res ~= 5 then
				a0 = 88
				invoke fail_exit
			end
			a0 = p
			invoke osfs.close
			// allow late worker to read EOF, close fd, free mappings, self-exit
			movi @a0, 200000000
			invoke tm.sleep_ns
			// fd count unchanged after abandoned late completion
			invoke count_fds
			t1 = mem64[stack + frame.tmp]
			if res ~= t1 then
				a0 = 89
				invoke fail_exit
			end
			// process still healthy
			addr_stack @a0, frame.rjob
			invoke af.init
			addr_stack @a0, frame.rjob
			addr.near @a1, s_src
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 90
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			movi @a1, 2000000000
			invoke af.wait
			if res ~= 1 then
				a0 = 91
				invoke fail_exit
			end
			t0 = mem64[stack + frame.rjob + af.AsyncFileJob.result]
			if t0 ~= 17 then
				a0 = 92
				invoke fail_exit
			end
			addr_stack @a0, frame.rjob
			invoke af.release

			// ---- 8. immediate abandon before worker completes (late-completion safety) ----
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 93
				invoke fail_exit
			end
			mem64[stack + frame.jobpage] = res
			movi @a0, 4096
			invoke vm.alloc_rw
			if res == 0 then
				a0 = 94
				invoke fail_exit
			end
			mem64[stack + frame.fdpage] = res
			addr.near @p, s_stuck
			base = mem64[stack + frame.fdpage]
			i = 0
			repeat
				t0 = mem8[p + i]
				mem8[base + i] = t0
				i += 1
			until t0 == 0
			job = mem64[stack + frame.jobpage]
			a0 = job
			invoke af.init
			a0 = job
			a1 = mem64[stack + frame.fdpage]
			a2 = 0
			invoke af.read_start
			if res ~= 0 then
				a0 = 95
				invoke fail_exit
			end
			a0 = job
			invoke af.abandon
			if res ~= 0 then
				a0 = 96
				invoke fail_exit
			end
			// abandoned job handle is cleared; poll is invalid, release is idempotent
			a0 = job
			invoke af.poll
			movi @t0, af.ERR_INVALID
			if res ~= t0 then
				a0 = 97
				invoke fail_exit
			end
			a0 = job
			invoke af.release
			if res ~= 0 then
				a0 = 98
				invoke fail_exit
			end
			a0 = mem64[stack + frame.fdpage]
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			a0 = job
			movi @a1, 4096
			a2 = vm.PROT_NONE
			invoke vm.protect
			addr.near @a0, s_stuck
			invoke osfs.open_rw_create
			if res <s 0 then
				a0 = 99
				invoke fail_exit
			end
			p = res
			a0 = p
			addr.near @a1, s_late
			a2 = 5
			invoke osfs.write
			a0 = p
			invoke osfs.close
			movi @a0, 100000000
			invoke tm.sleep_ns
			invoke count_fds
			t1 = mem64[stack + frame.tmp]
			if res ~= t1 then
				a0 = 100
				invoke fail_exit
			end

			a0 = 0
			invoke fail_exit
		end
	end

s_procfd: cstr "/proc/self/fd"
s_src: cstr "$TMP/src.bin"
s_dst: cstr "$TMP/dst.bin"
s_big: cstr "$TMP/big.bin"
s_bigcopy: cstr "$TMP/bigcopy.bin"
s_hsrc: cstr "$TMP/hsrc.bin"
s_hdst: cstr "$TMP/hdst.bin"
s_ssrc: cstr "$TMP/ssrc.bin"
s_sdst: cstr "$TMP/sdst.bin"
s_baddst: cstr "$TMP/nodir/dst.bin"
s_stuck: cstr "$FIFO"
s_missing: cstr "$TMP/missing.bin"
s_empty: cstr ""
s_payload: byte "hello async file", 10, 0
s_late: byte "late!", 0
align 0x1000
text_end:
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/runtime.asm" -o "$TMP/runtime_${tgt}"
	chmod +x "$TMP/runtime_${tgt}"
done
echo "PASS: runtime fixture built for sysv_x64 and aapcs64."

prepare_runtime() {
	rm -f "$FIFO" "$TMP/src.bin" "$TMP/dst.bin" "$TMP/big.bin" "$TMP/bigcopy.bin" "$TMP/missing.bin" \
		"$TMP/hsrc.bin" "$TMP/hdst.bin" "$TMP/ssrc.bin" "$TMP/sdst.bin" "$TMP/expected.bin"
	rm -rf "$TMP/nodir"
	mkfifo "$FIFO"
	printf 'hello async file\n' > "$TMP/hsrc.bin"
	ln -f "$TMP/hsrc.bin" "$TMP/hdst.bin"
	printf 'hello async file\n' > "$TMP/ssrc.bin"
	ln -s "$TMP/ssrc.bin" "$TMP/sdst.bin"
	printf 'hello async file\n' > "$TMP/expected.bin"
}

verify_runtime() {
	local tag="$1"
	cmp "$TMP/src.bin" "$TMP/expected.bin"
	cmp "$TMP/dst.bin" "$TMP/expected.bin"
	cmp "$TMP/hsrc.bin" "$TMP/expected.bin"
	cmp "$TMP/hdst.bin" "$TMP/expected.bin"
	cmp "$TMP/ssrc.bin" "$TMP/expected.bin"
	cmp "$TMP/sdst.bin" "$TMP/expected.bin"
	if [ -L "$TMP/sdst.bin" ]; then
		echo "FAIL ($tag): symlink destination was not replaced by copied regular file"
		exit 1
	fi
	if find "$TMP" -maxdepth 1 -name '*.aftmp-*' | grep -q .; then
		echo "FAIL ($tag): scratch .aftmp file left behind"
		find "$TMP" -maxdepth 1 -name '*.aftmp-*'
		exit 1
	fi
}

if [ "$X64_CAN_RUN" -eq 1 ]; then
	prepare_runtime
	run_x64 "$TMP/runtime_sysv_x64"
	verify_runtime sysv_x64
	echo "PASS: sysv_x64 runtime suite (read/write/copy, same-file/hardlink/symlink preservation, >64KiB remap, protected caller pages, stuck FIFO abandon + late completion, fd cleanup)."
else
	echo "INFO: sysv_x64 execution unavailable; skipped."
fi

if [ "$A64_CAN_RUN" -eq 1 ]; then
	prepare_runtime
	run_a64 "$TMP/runtime_aapcs64"
	verify_runtime aapcs64
	echo "PASS: aapcs64 runtime suite (read/write/copy, same-file/hardlink/symlink preservation, >64KiB remap, protected caller pages, stuck FIFO abandon + late completion, fd cleanup)."
else
	echo "INFO: aapcs64 execution unavailable; skipped."
fi

echo "=== 5. Win64 PE Fixture Build + Optional Live Windows Run ==="
WIN_FIXTURE="$ROOT/tests/fixtures/async_file_win64.asm"
"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$WIN_FIXTURE" >/dev/null
for tgt in win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$tgt" "$WIN_FIXTURE" -o "$TMP/async_file_${tgt}.exe"
done
echo "PASS: Win64 PE fixture built for win64_x64 & win64_a64 (0 findings)."
echo "Native execution: use tests/windows/stage.sh and tests/windows/run.ps1."
echo "ALL ASYNC_FILE TESTS PASSED!"
