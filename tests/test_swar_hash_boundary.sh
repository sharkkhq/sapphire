#!/usr/bin/env bash
set -euo pipefail

# Verify core.sym_hash / find_ordinary_sym page-boundary SWAR hash equivalence:
# 1. Allocates 2 contiguous pages (8192 B), protects page 1 as PROT_NONE guard.
# 2. Tests every length L in 0..64 placed at offsets ending at 4095 (including starts
#    at 4080..4095 where an unguarded 8-byte read would SIGSEGV into the guard page).
# 3. Verifies bit-identical 64-bit hashes against an aligned copy using the exact
#    page-safe SWAR algorithm used by core._symbol_slot and core_abi.ct_ht_lookup.

KY="${SAPPHIRE:-./sapphire}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/swar_hash.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/os/vm.asm" as vm

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)

align 4
_swar_hash:
	do
		let owner @ abi.arg0, name @ abi.arg1, hash @ abi.arg2
		let cursor @ abi.arg3, chunk @ abi.t0, scan @ abi.t1, tmp @ abi.ret0
		frame save abi.s0, abi.s1, align 16
			let sv_chunk @ abi.s0, sv_scan @ abi.s1
			cursor = name
			movi @hash, 0x811c9dc5
			hash:32 ~= owner:32
			movi @tmp, 0x9e3779b185ebca87
			hash *= tmp
			.words:
			tmp = cursor
			tmp &= 4095
			if tmp >u 4088 then
				sv_chunk = 0
				sv_scan = 0
				repeat
					tmp:32 = mem8[cursor + sv_scan]
					if tmp == 0 then
						goto .tail
					end
					sv_chunk >>= 8
					tmp <<= 56
					sv_chunk |= tmp
					sv_scan += 1
				until sv_scan == 8
				chunk = sv_chunk
			else
				chunk = mem64[cursor]
				sv_scan = chunk
				movi @tmp, 0x0101010101010101
				sv_scan -= tmp
				tmp = chunk
				tmp = ~tmp
				sv_scan &= tmp
				movi @tmp, 0x8080808080808080
				sv_scan &= tmp
				if sv_scan ~= 0 then
					goto .tail
				end
			end
			hash ~= chunk
			movi @tmp, 0x9e3779b185ebca87
			hash *= tmp
			cursor += 8
			goto .words
			.tail:
			movi @tmp, 0x9e3779b185ebca87
			chunk:32 = mem8[cursor]
			while chunk ~= 0 do
				hash ~= chunk
				hash *= tmp
				cursor += 1
				chunk:32 = mem8[cursor]
			end
			tmp = hash
			tmp >>= 32
			hash:32 ~= tmp:32
			tmp = hash
		end
		ret
	end

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let base @ abi.s0, aligned @ abi.s1, slen @ abi.s2, off @ abi.s3, ref_h @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cur_off: u64), align 16
			movi @a0, 8192
			invoke vm.alloc_rw
			if r0 == 0 then
				a0 = 2
				invoke sys_exit
			end
			base = r0
			a0 = base
			movi @t0, 4096
			a0 += t0
			movi @a1, 4096
			a2 = 0
			invoke vm.protect
			if r0 ~= 0 then
				a0 = 3
				invoke sys_exit
			end
			movi @a0, 4096
			invoke vm.alloc_rw
			if r0 == 0 then
				a0 = 4
				invoke sys_exit
			end
			aligned = r0

			slen = 0
			while slen <=u 64 do
				// Fill aligned copy with non-zero ASCII bytes + NUL
				off = 0
				while off <u slen do
					t0 = off
					t0 &= 31
					t0 += 'a'
					t1 = aligned
					t1 += off
					mem8[t1] = t0
					off += 1
				end
				t1 = aligned
				t1 += slen
				t0 = 0
				mem8[t1] = t0

				a0 = 7
				a1 = aligned
				invoke _swar_hash
				ref_h = r0

				// Test every end-of-page offset from max(4080, 4095-slen-15) up to 4095-slen
				off = 4095
				off -= slen
				if off >u 4080 then
					t0 = 4080
				else
					t0 = off
				end
				mem64[stack + frame.cur_off] = t0
				while t0 <=u off do
					// Copy string bytes + NUL into [base + cur_off .. base + cur_off + slen]
					a0 = 0
					while a0 <=u slen do
						a1:32 = mem8[aligned + a0]
						a2 = base
						t1 = mem64[stack + frame.cur_off]
						a2 += t1
						a2 += a0
						mem8[a2] = a1
						a0 += 1
					end
					a0 = 7
					a1 = base
					t1 = mem64[stack + frame.cur_off]
					a1 += t1
					invoke _swar_hash
					if r0 ~= ref_h then
						a0 = 1
						invoke sys_exit
					end
					t0 = mem64[stack + frame.cur_off]
					t0 += 1
					mem64[stack + frame.cur_off] = t0
				end
				slen += 1
			end
			a0 = 0
			invoke sys_exit
		end
	end

sys_exit:
	if_arch x86
		mov eax, 60
		syscall
	elseif_arch aarch64
		mov x8, 93
		svc 0
	end

emit host.start_main(entry_fn=_start)
emit vm.text
text_end:
align 4096
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
	"$KY" build --target "$tgt" "$TMP/swar_hash.asm" -o "$TMP/swar_${tgt}"
	chmod +x "$TMP/swar_${tgt}"
	if [ "$tgt" = "sysv_x64" ]; then
		"$TMP/swar_${tgt}"
	elif command -v qemu-aarch64 >/dev/null 2>&1; then
		qemu-aarch64 "$TMP/swar_${tgt}"
	fi
done
echo "PASS: SWAR hash page-boundary & address-independence (lengths 0..64, guard page PROT_NONE)"

# Live contract-table lookup parity before & after rehash (>512 contracts):
# catches stale FNV-1a readers (e.g. al_find_contract / find_contract_for_sym) on `foo`.
cat > "$TMP/ct_foo_small.asm" <<'EOF'
org 0x400000
contract foo
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
foo:
	do
		let r0 @ abi.ret0
		let sv0 @ abi.s0
		sv0 = 1
		r0 = sv0
		ret
	end
_start:
	do
		invoke foo
		ret
	end
EOF
if "$KY" check --target sysv_x64 "$TMP/ct_foo_small.asm" >"$TMP/ct_small.out" 2>&1; then
	echo "FAIL: small contract violation on foo missed (stale ST_CT_HT reader?)"
	exit 1
fi
grep -q "foo" "$TMP/ct_small.out"

python3 - "$TMP/ct_foo_rehash.asm" <<'PY'
import sys
with open(sys.argv[1], "w") as f:
    f.write("org 0x400000\n")
    for i in range(600):
        f.write(f"contract c_{i}\n\tinputs none\n\toutputs abi.ret0\n\tclobbers abi.ret0, flags\n\tstack_net 0\nend\nc_{i}:\n\tdo\n\t\tlet r0 @ abi.ret0\n\t\tr0 = {i}\n\t\tret\n\tend\n")
    f.write("contract foo\n\tinputs abi.arg0\n\toutputs abi.ret0\n\tclobbers abi.ret0, flags\n\tstack_net 0\nend\nfoo:\n\tdo\n\t\tlet a0 @ abi.arg0, r0 @ abi.ret0\n\t\tr0 = a0\n\t\tret\n\tend\n")
    f.write("_start:\n\tdo\n\t\tlet a0 @ abi.arg0, sv0 @ abi.s0\n\t\tsv0 = 7\n\t\ta0 = sv0\n\t\tinvoke foo\n\t\tret\n\tend\n")
PY
"$KY" check --target sysv_x64 "$TMP/ct_foo_rehash.asm" >"$TMP/ct_rehash.out" 2>&1
grep -q "601 proven, 0 violated" "$TMP/ct_rehash.out"
echo "PASS: live contract-table lookup & rehash parity (foo, 601 contracts)"
