#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$ROOT/sapphire"
# shellcheck source=tests/test_common.sh
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_atomic.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_atomic.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only 0-Byte Guarantee (all 6 ABIs) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/atomic.asm" as atom
EOF

for target in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
	sz=$(wc -c < "$TMP/imp_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: Import-only emits 0 bytes across all 6 ABIs."

echo "=== 2. Standalone Contract, Pin-Safe, Lint & Format Proof (all 6 ABIs) ==="
"$KY" check \
	--target sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 \
	--check-unemitted --std-pin --pin-safe --lint --fmt \
	"$ROOT/std/atomic.asm"
echo "PASS: std/atomic.asm passed standalone check across all 6 ABIs."

echo "=== 3. Build Dual-Arch Freestanding W^X ELF64 Test Fixture ==="
cat > "$TMP/test_atomic.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/atomic.asm" as atom

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit atom.text

contract sys_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract fail_code
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract _start
	inputs    none
	outputs   none
	clobbers  abi.volatile_gp, abi.callee_saved_gp, abi.lr, abi.syscall_clobbers, flags
	stack_max 256
	noreturn
end

align 4
sys_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

fail_code:
	do
		tail_invoke sys_exit
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0, res1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let p8 @ abi.s0, p16 @ abi.s1, p32 @ abi.s2, p64 @ abi.s3, base @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// Layout inside rw_buf (64 bytes, pre-filled with 0xA5 canary):
			//   p8  = rw_buf + 1   (canaries at +0 and +2..7)
			//   p16 = rw_buf + 10  (canaries at +8..9 and +12..15)
			//   p32 = rw_buf + 20  (canaries at +16..19 and +24..27)
			//   p64 = rw_buf + 32  (canaries at +24..31 and +40..47)
			addr.near @base, rw_buf
			p8 = base
			p8 += 1
			p16 = base
			p16 += 10
			p32 = base
			p32 += 20
			p64 = base
			p64 += 32

			// ================================================================
			// A. Fences & spin_hint (smoke test)
			// ================================================================
			invoke atom.fence_acquire
			invoke atom.fence_release
			invoke atom.fence_seq_cst
			invoke atom.spin_hint

			// ================================================================
			// B. u8: store_seq_cst, load_seq_cst, exchange, CAS, add/sub, bitwise
			// ================================================================

			// store_seq_cst_u8 with dirty upper bits -> 0x5A
			a0 = p8
			movi @a1, 0xDEADBEEF1234565A
			invoke atom.store_seq_cst_u8
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0x5A then
				a0 = 1
				invoke fail_code
			end

			// Verify adjacent u8 canary bytes (+0 and +2) are still 0xA5
			t0 = mem8[base + 0]
			if t0 ~= 0xA5 then
				a0 = 2
				invoke fail_code
			end
			t0 = mem8[base + 2]
			if t0 ~= 0xA5 then
				a0 = 3
				invoke fail_code
			end

			// exchange_u8: 0x5A -> 0xC3 (with dirty upper bits in val)
			a0 = p8
			movi @a1, 0xCAFEBABE000000C3
			invoke atom.exchange_u8
			if res ~= 0x5A then
				a0 = 4
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0xC3 then
				a0 = 5
				invoke fail_code
			end

			// compare_exchange_u8: success with clean expected (0xC3 -> 0x77)
			a0 = p8
			a1 = 0xC3
			a2 = 0x77
			invoke atom.compare_exchange_u8
			if res ~= 0xC3 then
				a0 = 6
				invoke fail_code
			end
			if res1 ~= 1 then
				a0 = 7
				invoke fail_code
			end

			// compare_exchange_u8: success with DIRTY upper bits in expected & desired (0x77 -> 0xFE)
			a0 = p8
			movi @a1, 0xFEEDFACE12345677
			movi @a2, 0xBAADF00D000000FE
			invoke atom.compare_exchange_u8
			if res ~= 0x77 then
				a0 = 8
				invoke fail_code
			end
			if res1 ~= 1 then
				a0 = 9
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0xFE then
				a0 = 10
				invoke fail_code
			end

			// compare_exchange_u8: mismatch (expected 0x77 != 0xFE)
			a0 = p8
			a1 = 0x77
			a2 = 0x11
			invoke atom.compare_exchange_u8
			if res ~= 0xFE then
				a0 = 11
				invoke fail_code
			end
			if res1 ~= 0 then
				a0 = 12
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0xFE then
				a0 = 13
				invoke fail_code
			end

			// fetch_add_u8: 0xFE + 1 -> 0xFF, then wraparound 0xFF + 1 -> 0x00
			a0 = p8
			a1 = 1
			invoke atom.fetch_add_u8
			if res ~= 0xFE then
				a0 = 14
				invoke fail_code
			end
			a0 = p8
			a1 = 1
			invoke atom.fetch_add_u8
			if res ~= 0xFF then
				a0 = 15
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0x00 then
				a0 = 16
				invoke fail_code
			end

			// fetch_sub_u8: wraparound 0x00 - 1 -> 0xFF, then 0xFF - 0x0F -> 0xF0
			a0 = p8
			a1 = 1
			invoke atom.fetch_sub_u8
			if res ~= 0x00 then
				a0 = 17
				invoke fail_code
			end
			a0 = p8
			a1 = 0x0F
			invoke atom.fetch_sub_u8
			if res ~= 0xFF then
				a0 = 18
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0xF0 then
				a0 = 19
				invoke fail_code
			end

			// fetch_and_u8: 0xF0 & 0x3C -> 0x30 (returns 0xF0)
			a0 = p8
			a1 = 0x3C
			invoke atom.fetch_and_u8
			if res ~= 0xF0 then
				a0 = 20
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0x30 then
				a0 = 21
				invoke fail_code
			end

			// fetch_or_u8: 0x30 | 0x05 -> 0x35 (returns 0x30)
			a0 = p8
			a1 = 0x05
			invoke atom.fetch_or_u8
			if res ~= 0x30 then
				a0 = 22
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0x35 then
				a0 = 23
				invoke fail_code
			end

			// fetch_xor_u8: 0x35 ^ 0xFF -> 0xCA (returns 0x35)
			a0 = p8
			a1 = 0xFF
			invoke atom.fetch_xor_u8
			if res ~= 0x35 then
				a0 = 24
				invoke fail_code
			end
			a0 = p8
			invoke atom.load_seq_cst_u8
			if res ~= 0xCA then
				a0 = 25
				invoke fail_code
			end

			// Re-verify u8 adjacent canary bytes (+0 and +2) untouched
			t0 = mem8[base + 0]
			if t0 ~= 0xA5 then
				a0 = 26
				invoke fail_code
			end
			t0 = mem8[base + 2]
			if t0 ~= 0xA5 then
				a0 = 27
				invoke fail_code
			end

			// ================================================================
			// C. u16: store_seq_cst, load_seq_cst, exchange, CAS, add/sub, bitwise
			// ================================================================

			// store_seq_cst_u16 with dirty upper bits -> 0xBEEF
			a0 = p16
			movi @a1, 0x123456789ABCBEEF
			invoke atom.store_seq_cst_u16
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0xBEEF
			if res ~= t0 then
				a0 = 28
				invoke fail_code
			end

			// Verify adjacent u16 canaries (+8..9 and +12..13)
			t0 = mem16[base + 8]
			movi @t1, 0xA5A5
			if t0 ~= t1 then
				a0 = 29
				invoke fail_code
			end
			t0 = mem16[base + 12]
			if t0 ~= t1 then
				a0 = 30
				invoke fail_code
			end

			// exchange_u16: 0xBEEF -> 0x1234 (with dirty upper bits)
			a0 = p16
			movi @a1, 0xDEADBEEF00001234
			invoke atom.exchange_u16
			movi @t0, 0xBEEF
			if res ~= t0 then
				a0 = 31
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0x1234
			if res ~= t0 then
				a0 = 32
				invoke fail_code
			end

			// compare_exchange_u16: success with DIRTY upper bits in expected & desired (0x1234 -> 0xFFFE)
			a0 = p16
			movi @a1, 0xCAFEBABE00001234
			movi @a2, 0xDEAD00000000FFFE
			invoke atom.compare_exchange_u16
			movi @t0, 0x1234
			if res ~= t0 then
				a0 = 33
				invoke fail_code
			end
			if res1 ~= 1 then
				a0 = 34
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0xFFFE
			if res ~= t0 then
				a0 = 35
				invoke fail_code
			end

			// compare_exchange_u16: mismatch
			a0 = p16
			movi @a1, 0x1234
			movi @a2, 0x5678
			invoke atom.compare_exchange_u16
			movi @t0, 0xFFFE
			if res ~= t0 then
				a0 = 36
				invoke fail_code
			end
			if res1 ~= 0 then
				a0 = 37
				invoke fail_code
			end

			// fetch_add_u16: 0xFFFE + 1 -> 0xFFFF, then wraparound 0xFFFF + 1 -> 0x0000
			a0 = p16
			a1 = 1
			invoke atom.fetch_add_u16
			movi @t0, 0xFFFE
			if res ~= t0 then
				a0 = 38
				invoke fail_code
			end
			a0 = p16
			a1 = 1
			invoke atom.fetch_add_u16
			movi @t0, 0xFFFF
			if res ~= t0 then
				a0 = 39
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			if res ~= 0 then
				a0 = 40
				invoke fail_code
			end

			// fetch_sub_u16: wraparound 0x0000 - 1 -> 0xFFFF, then 0xFFFF - 0x0F0F -> 0xF0F0
			a0 = p16
			a1 = 1
			invoke atom.fetch_sub_u16
			if res ~= 0 then
				a0 = 41
				invoke fail_code
			end
			a0 = p16
			movi @a1, 0x0F0F
			invoke atom.fetch_sub_u16
			movi @t0, 0xFFFF
			if res ~= t0 then
				a0 = 42
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0xF0F0
			if res ~= t0 then
				a0 = 43
				invoke fail_code
			end

			// fetch_and_u16: 0xF0F0 & 0x3C3C -> 0x3030
			a0 = p16
			movi @a1, 0x3C3C
			invoke atom.fetch_and_u16
			movi @t0, 0xF0F0
			if res ~= t0 then
				a0 = 44
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0x3030
			if res ~= t0 then
				a0 = 45
				invoke fail_code
			end

			// fetch_or_u16: 0x3030 | 0x050A -> 0x353A
			a0 = p16
			movi @a1, 0x050A
			invoke atom.fetch_or_u16
			movi @t0, 0x3030
			if res ~= t0 then
				a0 = 46
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0x353A
			if res ~= t0 then
				a0 = 47
				invoke fail_code
			end

			// fetch_xor_u16: 0x353A ^ 0xFFFF -> 0xCAC5
			a0 = p16
			movi @a1, 0xFFFF
			invoke atom.fetch_xor_u16
			movi @t0, 0x353A
			if res ~= t0 then
				a0 = 48
				invoke fail_code
			end
			a0 = p16
			invoke atom.load_seq_cst_u16
			movi @t0, 0xCAC5
			if res ~= t0 then
				a0 = 49
				invoke fail_code
			end

			// Re-verify adjacent u16 canaries (+8..9 and +12..13) untouched
			t0 = mem16[base + 8]
			movi @t1, 0xA5A5
			if t0 ~= t1 then
				a0 = 50
				invoke fail_code
			end
			t0 = mem16[base + 12]
			if t0 ~= t1 then
				a0 = 51
				invoke fail_code
			end

			// ================================================================
			// D. u32: acquire/release, seq_cst, exchange, CAS, add/sub, bitwise
			// ================================================================

			// store_release_u32 & load_acquire_u32
			a0 = p32
			movi @a1, 0x11223344
			invoke atom.store_release_u32
			a0 = p32
			invoke atom.load_acquire_u32
			movi @t0, 0x11223344
			if res ~= t0 then
				a0 = 52
				invoke fail_code
			end

			// store_seq_cst_u32 (with dirty upper 32 bits) & load_seq_cst_u32
			a0 = p32
			movi @a1, 0xDEADBEEF87654321
			invoke atom.store_seq_cst_u32
			a0 = p32
			invoke atom.load_seq_cst_u32
			movi @t0, 0x87654321
			if res ~= t0 then
				a0 = 53
				invoke fail_code
			end

			// exchange_u32
			a0 = p32
			movi @a1, 0xCAFEBABE
			invoke atom.exchange_u32
			movi @t0, 0x87654321
			if res ~= t0 then
				a0 = 54
				invoke fail_code
			end

			// compare_exchange_u32: success & mismatch
			a0 = p32
			movi @a1, 0xCAFEBABE
			movi @a2, 0xFFFFFFFF
			invoke atom.compare_exchange_u32
			movi @t0, 0xCAFEBABE
			if res ~= t0 then
				a0 = 55
				invoke fail_code
			end
			if res1 ~= 1 then
				a0 = 56
				invoke fail_code
			end
			a0 = p32
			movi @a1, 0xCAFEBABE
			a2 = 7
			invoke atom.compare_exchange_u32
			movi @t0, 0xFFFFFFFF
			if res ~= t0 then
				a0 = 57
				invoke fail_code
			end
			if res1 ~= 0 then
				a0 = 58
				invoke fail_code
			end

			// fetch_add_u32 wraparound: 0xFFFFFFFF + 1 -> 0
			a0 = p32
			a1 = 1
			invoke atom.fetch_add_u32
			movi @t0, 0xFFFFFFFF
			if res ~= t0 then
				a0 = 59
				invoke fail_code
			end
			a0 = p32
			invoke atom.load_seq_cst_u32
			if res ~= 0 then
				a0 = 60
				invoke fail_code
			end

			// fetch_sub_u32 wraparound: 0 - 1 -> 0xFFFFFFFF
			a0 = p32
			a1 = 1
			invoke atom.fetch_sub_u32
			if res ~= 0 then
				a0 = 61
				invoke fail_code
			end
			a0 = p32
			invoke atom.load_seq_cst_u32
			movi @t0, 0xFFFFFFFF
			if res ~= t0 then
				a0 = 62
				invoke fail_code
			end

			// fetch_and_u32: 0xFFFFFFFF & 0xF0F00F0F -> 0xF0F00F0F
			a0 = p32
			movi @a1, 0xF0F00F0F
			invoke atom.fetch_and_u32
			movi @t0, 0xFFFFFFFF
			if res ~= t0 then
				a0 = 63
				invoke fail_code
			end
			a0 = p32
			invoke atom.load_seq_cst_u32
			movi @t0, 0xF0F00F0F
			if res ~= t0 then
				a0 = 64
				invoke fail_code
			end

			// fetch_or_u32: 0xF0F00F0F | 0x0505A0A0 -> 0xF5F5AFAF
			a0 = p32
			movi @a1, 0x0505A0A0
			invoke atom.fetch_or_u32
			movi @t0, 0xF0F00F0F
			if res ~= t0 then
				a0 = 65
				invoke fail_code
			end
			a0 = p32
			invoke atom.load_seq_cst_u32
			movi @t0, 0xF5F5AFAF
			if res ~= t0 then
				a0 = 66
				invoke fail_code
			end

			// fetch_xor_u32: 0xF5F5AFAF ^ 0xFFFFFFFF -> 0x0A0A5050
			a0 = p32
			movi @a1, 0xFFFFFFFF
			invoke atom.fetch_xor_u32
			movi @t0, 0xF5F5AFAF
			if res ~= t0 then
				a0 = 67
				invoke fail_code
			end
			a0 = p32
			invoke atom.load_seq_cst_u32
			movi @t0, 0x0A0A5050
			if res ~= t0 then
				a0 = 68
				invoke fail_code
			end

			// Verify adjacent u32 canaries (+16..19 and +24..27) untouched
			t0 = mem32[base + 16]
			movi @t1, 0xA5A5A5A5
			if t0 ~= t1 then
				a0 = 69
				invoke fail_code
			end
			t0 = mem32[base + 24]
			if t0 ~= t1 then
				a0 = 70
				invoke fail_code
			end

			// ================================================================
			// E. u64: acquire/release, seq_cst, exchange, CAS, add/sub, bitwise
			// ================================================================

			// store_release_u64 & load_acquire_u64
			a0 = p64
			movi @a1, 0x0123456789ABCDEF
			invoke atom.store_release_u64
			a0 = p64
			invoke atom.load_acquire_u64
			movi @t0, 0x0123456789ABCDEF
			if res ~= t0 then
				a0 = 71
				invoke fail_code
			end

			// store_seq_cst_u64 & load_seq_cst_u64
			a0 = p64
			movi @a1, 0xFEDCBA9876543210
			invoke atom.store_seq_cst_u64
			a0 = p64
			invoke atom.load_seq_cst_u64
			movi @t0, 0xFEDCBA9876543210
			if res ~= t0 then
				a0 = 72
				invoke fail_code
			end

			// exchange_u64
			a0 = p64
			movi @a1, 0xDEADBEEFCAFEBABE
			invoke atom.exchange_u64
			movi @t0, 0xFEDCBA9876543210
			if res ~= t0 then
				a0 = 73
				invoke fail_code
			end

			// compare_exchange_u64: success & mismatch
			a0 = p64
			movi @a1, 0xDEADBEEFCAFEBABE
			movi @a2, 0xFFFFFFFFFFFFFFFF
			invoke atom.compare_exchange_u64
			movi @t0, 0xDEADBEEFCAFEBABE
			if res ~= t0 then
				a0 = 74
				invoke fail_code
			end
			if res1 ~= 1 then
				a0 = 75
				invoke fail_code
			end
			a0 = p64
			movi @a1, 0xDEADBEEFCAFEBABE
			a2 = 99
			invoke atom.compare_exchange_u64
			movi @t0, 0xFFFFFFFFFFFFFFFF
			if res ~= t0 then
				a0 = 76
				invoke fail_code
			end
			if res1 ~= 0 then
				a0 = 77
				invoke fail_code
			end

			// fetch_add_u64 wraparound: 0xFFFFFFFFFFFFFFFF + 1 -> 0
			a0 = p64
			a1 = 1
			invoke atom.fetch_add_u64
			movi @t0, 0xFFFFFFFFFFFFFFFF
			if res ~= t0 then
				a0 = 78
				invoke fail_code
			end
			a0 = p64
			invoke atom.load_seq_cst_u64
			if res ~= 0 then
				a0 = 79
				invoke fail_code
			end

			// fetch_sub_u64 wraparound: 0 - 1 -> 0xFFFFFFFFFFFFFFFF
			a0 = p64
			a1 = 1
			invoke atom.fetch_sub_u64
			if res ~= 0 then
				a0 = 80
				invoke fail_code
			end
			a0 = p64
			invoke atom.load_seq_cst_u64
			movi @t0, 0xFFFFFFFFFFFFFFFF
			if res ~= t0 then
				a0 = 81
				invoke fail_code
			end

			// fetch_and_u64: 0xFFFFFFFFFFFFFFFF & 0xF0F0F0F00F0F0F0F -> 0xF0F0F0F00F0F0F0F
			a0 = p64
			movi @a1, 0xF0F0F0F00F0F0F0F
			invoke atom.fetch_and_u64
			movi @t0, 0xFFFFFFFFFFFFFFFF
			if res ~= t0 then
				a0 = 82
				invoke fail_code
			end
			a0 = p64
			invoke atom.load_seq_cst_u64
			movi @t0, 0xF0F0F0F00F0F0F0F
			if res ~= t0 then
				a0 = 83
				invoke fail_code
			end

			// fetch_or_u64: 0xF0F0F0F00F0F0F0F | 0x05050505A0A0A0A0 -> 0xF5F5F5F5AFAFAFAF
			a0 = p64
			movi @a1, 0x05050505A0A0A0A0
			invoke atom.fetch_or_u64
			movi @t0, 0xF0F0F0F00F0F0F0F
			if res ~= t0 then
				a0 = 84
				invoke fail_code
			end
			a0 = p64
			invoke atom.load_seq_cst_u64
			movi @t0, 0xF5F5F5F5AFAFAFAF
			if res ~= t0 then
				a0 = 85
				invoke fail_code
			end

			// fetch_xor_u64: 0xF5F5F5F5AFAFAFAF ^ 0xFFFFFFFFFFFFFFFF -> 0x0A0A0A0A50505050
			a0 = p64
			movi @a1, 0xFFFFFFFFFFFFFFFF
			invoke atom.fetch_xor_u64
			movi @t0, 0xF5F5F5F5AFAFAFAF
			if res ~= t0 then
				a0 = 86
				invoke fail_code
			end
			a0 = p64
			invoke atom.load_seq_cst_u64
			movi @t0, 0x0A0A0A0A50505050
			if res ~= t0 then
				a0 = 87
				invoke fail_code
			end

			// Verify adjacent u64 canaries (+24..31 and +40..47) untouched
			t0 = mem64[base + 24]
			movi @t1, 0xA5A5A5A5A5A5A5A5
			if t0 ~= t1 then
				a0 = 88
				invoke fail_code
			end
			t0 = mem64[base + 40]
			if t0 ~= t1 then
				a0 = 89
				invoke fail_code
			end

			// All checks passed!
			a0 = 0
			invoke sys_exit
		end
	end

align 0x1000
text_end:
rw_start:
align 8
rw_buf: fill 64, 0xA5
file_end:
mem_end:
EOF

"$KY" build --target sysv_x64 "$TMP/test_atomic.asm" -o "$TMP/test_x64"
"$KY" build --target aapcs64 "$TMP/test_atomic.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_x64" "$TMP/test_a64"
echo "PASS: Built test_x64 ($(wc -c < "$TMP/test_x64")B) and test_a64 ($(wc -c < "$TMP/test_a64")B)."

echo "=== 4. Execute on x86-64 (run_x64) ==="
if [ "$X64_CAN_RUN" -eq 1 ]; then
	run_x64 "$TMP/test_x64"
	echo "PASS: sysv_x64 execution succeeded (exit 0)."
else
	echo "FAIL: cannot run x86-64 binary on this host"
	exit 1
fi

echo "=== 5. Execute on AArch64 (run_a64) ==="
if [ "$A64_CAN_RUN" -eq 1 ] || [ -n "$A64_QEMU" ]; then
	run_a64 "$TMP/test_a64"
	echo "PASS: aapcs64 execution succeeded (exit 0)."
else
	echo "FAIL: cannot run AArch64 binary on this host"
	exit 1
fi

echo "=== ALL STD/ATOMIC TESTS PASSED ==="
