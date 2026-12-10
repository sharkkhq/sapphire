#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${KYOGRE:-$ROOT/kyogre}"
STD_DIR="$ROOT/std"

TMP="$(mktemp -d /tmp/opencode/test_gex_lib.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Build Dual-Arch W^X ELF64 GEX Loader & Validator Harness (sysv_x64 & aapcs64) ==="
cat > "$TMP/gex_lib_runner.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/abi/gex.asm" as gex
import "std/abi/version.asm" as ver
import "std/hash/crc32c.asm" as crc
import "std/gex.asm" as sgex
import "std/gex_load.asm" as gload
import "std/os/vm.asm" as vm

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit crc.rodata
emit crc.text
emit sgex.text
emit sgex.text_dep0
emit gload.text
emit vm.text

contract sys_exit_group
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

contract read_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 64
	stack_net 0
end

contract map_gex_wx
	inputs    abi.arg0
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, abi.syscall_clobbers, flags
	stack_max 256
	stack_net 0
end

sys_exit_group:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// read_file(arg0=path_cstr, arg1=buf, arg2=cap) -> ret0=bytes_read_or_neg
read_file:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0
		let buf_s @ abi.s0, cap_s @ abi.s1, fd_s @ abi.s2, tot_s @ abi.s3

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			buf_s = a1
			cap_s = a2
			a1 = a0
			movi @a0, sys.AT_FDCWD
			a2 = sys.O_RDONLY
			if_arch x86
				xor r10d, r10d
			elseif_arch aarch64
				mov @a3, 0
			end
			sys_trap sys.SYS_OPENAT
			if r0 <s 0 then
				goto .rf_done
			end
			fd_s = r0
			tot_s = 0
			while tot_s <u cap_s do
				a0 = fd_s
				a1 = buf_s
				a1 += tot_s
				a2 = cap_s
				a2 -= tot_s
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				tot_s += r0
			end
			a0 = fd_s
			sys_trap sys.SYS_CLOSE
			r0 = tot_s
			.rf_done:
		end
		ret
	end

// map_gex_wx(arg0=gex_buf) -> (ret0=mapped_base_or_0, ret1=rorel_va_or_0)
// Strict W^X: maps image_span RW, copies file-backed bytes, then transitions:
//   SEG_RX     -> PROT_READ | PROT_EXEC
//   SEG_RO     -> PROT_READ
//   SEG_RO_REL -> stays RW during bind_imports, sealed PROT_READ before entry!
//   SEG_RW     -> stays PROT_READ | PROT_WRITE
// Zero RWX pages at any point in time.
map_gex_wx:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let buf_s @ abi.s0, base_s @ abi.s1, idx_s @ abi.s2, scnt_s @ abi.s3, seg_s @ abi.s4

		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rorel_va: u64), align 16
			buf_s = a0
			t0 = 0
			mem64[stack + frame.rorel_va] = t0

			a0 = mem64[buf_s + gex.GexHeader.image_span]
			if a0 == 0 then
				r0 = 0
				r1 = 0
				goto .mw_done
			end
			invoke vm.alloc_rw
			if r0 == 0 then
				r1 = 0
				goto .mw_done
			end
			base_s = r0

			scnt_s = mem8[buf_s + gex.GexHeader.seg_count]
			idx_s = 0
			while idx_s <u scnt_s do
				seg_s = idx_s
				seg_s <<= 5
				seg_s += buf_s
				seg_s += gex.GexHeader.SIZE

				a0 = mem64[seg_s + gex.GexSegment.vaddr_rva]
				a0 += base_s
				a1 = mem64[seg_s + gex.GexSegment.file_off]
				a1 += buf_s
				a2:32 = mem32[seg_s + gex.GexSegment.file_size]
				t1 = 0
				while t1 <u a2 do
					a3 = mem8[a1 + t1]
					mem8[a0 + t1] = a3
					t1 += 1
				end

				t1 = mem8[seg_s + gex.GexSegment.kind]
				if t1 == gex.SEG_RO_REL then
					a0 = mem64[seg_s + gex.GexSegment.vaddr_rva]
					a0 += base_s
					mem64[stack + frame.rorel_va] = a0
				elseif t1 == gex.SEG_RX then
					a0 = mem64[seg_s + gex.GexSegment.vaddr_rva]
					a0 += base_s
					a1 = mem64[seg_s + gex.GexSegment.mem_size]
					a2 = sys.PROT_READ | sys.PROT_EXEC
					invoke vm.protect
				elseif t1 == gex.SEG_RO then
					a0 = mem64[seg_s + gex.GexSegment.vaddr_rva]
					a0 += base_s
					a1 = mem64[seg_s + gex.GexSegment.mem_size]
					a2 = sys.PROT_READ
					invoke vm.protect
				end

				idx_s += 1
			end

			r0 = base_s
			r1 = mem64[stack + frame.rorel_va]
			.mw_done:
		end
		ret
	end

// Subcommands (argv[1][0]):
//   'v' <gex_file>                       -> sgex.validate + sgex.validate_dep0 + gload.validate_sym0 (exit 0 on pass)
//   'r' <app_gex> <arg_u8> <lib_gex>     -> map W^X, bind_imports, seal SEG_RO_REL PROT_READ, call entry(arg_u8) -> exit(ret0)
//                                           (on bind_imports error e < 0, exits with 200 - e)
//   'w' <app_gex> <lib_gex>              -> map W^X, bind_imports, seal SEG_RO_REL PROT_READ, attempt write to slot0 (expects SIGSEGV)
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
		let sp_s @ abi.s0, cmd_s @ abi.s1, app_len @ abi.s2, app_base @ abi.s3, rorel_va @ abi.s4

		if_arch x86
			mov @sp_s, rsp
		elseif_arch aarch64
			mov @sp_s, sp
		end

		frame locals(info: sgex.GexInfo, libs: gload.LoadedLib[1], rorel_sz: u64, call_x: u64, slot0_rva: u64), align 16
			t0 = mem64[sp_s]
			if t0 <u 3 then
				a0 = 99
				invoke sys_exit_group
			end
			a0 = mem64[sp_s + 16]
			cmd_s = mem8[a0]

			// 'v': full validation (GEX1 + DEP0 + SYM0)
			if cmd_s == 'v' then
				a0 = mem64[sp_s + 24]
				addr.near @a1, rw_app
				movi @a2, 131072
				invoke read_file
				if r0 <=s 0 then
					a0 = 98
					invoke sys_exit_group
				end
				app_len = r0

				addr.near @a0, rw_app
				a1 = app_len
				a2 = 0
				addr_stack @a3, frame.info
				invoke sgex.validate
				if r0 ~= 0 then
					a0 = 101
					invoke sys_exit_group
				end

				addr_stack @t1, frame.info
				a2:32 = mem32[t1 + sgex.GexInfo.dep0_off]
				a3:32 = mem32[t1 + sgex.GexInfo.dep0_size]
				if a2 == 0 then
					a0 = 102
					invoke sys_exit_group
				end
				addr.near @a0, rw_app
				a1 = app_len
				invoke sgex.validate_dep0
				if r0 ~= 0 then
					a0 = 103
					invoke sys_exit_group
				end

				addr_stack @t1, frame.info
				a2:32 = mem32[t1 + sgex.GexInfo.sym0_off]
				a3:32 = mem32[t1 + sgex.GexInfo.sym0_size]
				if a2 == 0 then
					a0 = 104
					invoke sys_exit_group
				end
				addr.near @a0, rw_app
				a1 = app_len
				invoke gload.validate_sym0
				if r0 ~= gload.LOAD_OK then
					t0 = 110
					t0 -= r0
					a0 = t0
					invoke sys_exit_group
				end

				a0 = 0
				invoke sys_exit_group
			end

			// 'r' or 'w': map app + lib, bind_imports, seal SEG_RO_REL PROT_READ
			t0 = 0
			mem64[stack + frame.call_x] = t0
			if cmd_s == 'r' then
				// argv: [0]=prog [1]='r' [2]=app [3]=arg_str [4]=lib
				a0 = mem64[sp_s + 32]
				t0 = 0
				t1 = mem8[a0]
				while t1 >=u '0' do
					if t1 >u '9' then
						break
					end
					a1 = t0
					t0 <<= 3
					a1 <<= 1
					t0 += a1
					t1 -= '0'
					t0 += t1
					a0 += 1
					t1 = mem8[a0]
				end
				mem64[stack + frame.call_x] = t0
				a0 = mem64[sp_s + 40]
			else
				// 'w': [0]=prog [1]='w' [2]=app [3]=lib
				a0 = mem64[sp_s + 32]
			end

			// Load library file into rw_lib
			addr.near @a1, rw_lib
			movi @a2, 131072
			invoke read_file
			if r0 <=s 0 then
				a0 = 96
				invoke sys_exit_group
			end
			addr_stack @t1, frame.libs
			addr.near @t0, rw_lib
			mem64[t1 + gload.LoadedLib.file_buf] = t0
			mem64[t1 + gload.LoadedLib.file_len] = r0

			// Load consumer app into rw_app
			a0 = mem64[sp_s + 24]
			addr.near @a1, rw_app
			movi @a2, 131072
			invoke read_file
			if r0 <=s 0 then
				a0 = 97
				invoke sys_exit_group
			end
			app_len = r0

			// Validate app to extract entry_rva, sym0_off, and SEG_RO_REL size
			addr.near @a0, rw_app
			a1 = app_len
			a2 = 0
			addr_stack @a3, frame.info
			invoke sgex.validate
			if r0 ~= 0 then
				a0 = 95
				invoke sys_exit_group
			end

			// Map consumer app W^X
			addr.near @a0, rw_app
			invoke map_gex_wx
			if r0 == 0 then
				a0 = 94
				invoke sys_exit_group
			end
			app_base = r0
			rorel_va = r1

			// Map library W^X
			addr.near @a0, rw_lib
			invoke map_gex_wx
			if r0 == 0 then
				a0 = 93
				invoke sys_exit_group
			end
			addr_stack @t1, frame.libs
			mem64[t1 + gload.LoadedLib.mapped_base] = r0

			// Eager 2-level bind_imports
			addr.near @a0, rw_app
			a1 = app_len
			a2 = app_base
			addr_stack @a3, frame.libs
			a4 = 1
			invoke gload.bind_imports
			if r0 ~= gload.LOAD_OK then
				t0 = 200
				t0 -= r0
				a0 = t0
				invoke sys_exit_group
			end

			// Find SEG_RO_REL mem_size and seal it PROT_READ before instruction 0
			t0 = 0
			mem64[stack + frame.rorel_sz] = t0
			addr.near @a0, rw_app
			t1 = mem8[a0 + gex.GexHeader.seg_count]
			a1 = 0
			while a1 <u t1 do
				a2 = a1
				a2 <<= 5
				a2 += a0
				a2 += gex.GexHeader.SIZE
				a3 = mem8[a2 + gex.GexSegment.kind]
				if a3 == gex.SEG_RO_REL then
					a3 = mem64[a2 + gex.GexSegment.mem_size]
					mem64[stack + frame.rorel_sz] = a3
					break
				end
				a1 += 1
			end
			if rorel_va ~= 0 then
				a1 = mem64[stack + frame.rorel_sz]
				if a1 ~= 0 then
					a0 = rorel_va
					a2 = sys.PROT_READ
					invoke vm.protect
					if r0 ~= 0 then
						a0 = 92
						invoke sys_exit_group
					end
				end
			end

			if cmd_s == 'w' then
				// Write into sealed SEG_RO_REL slot0 -> must trap with SIGSEGV!
				addr_stack @a0, frame.info
				t0:32 = mem32[a0 + sgex.GexInfo.sym0_off]
				addr.near @a1, rw_app
				a1 += t0
				t1:32 = mem32[a1 + gex.Sym0Header.imports_off]
				a1 += t1
				t0 = mem64[a1 + gex.Sym0Import.slot_rva]
				t0 += app_base
				movi @t1, 0xdeadbeef
				mem64[t0] = t1
				a0 = 88
				invoke sys_exit_group
			end

			// Invoke app.gex entry point (app_base + entry_rva) with arg0 = call_x
			addr_stack @a1, frame.info
			t0 = mem64[a1 + sgex.GexInfo.entry_rva]
			t0 += app_base
			a0 = mem64[stack + frame.call_x]
			invoke_ind @t0
			a0 := r0
			invoke sys_exit_group
		end
	end

text_end:
align 4096
region bss, nobits
rw_app:
	reserve u8[131072]
rw_lib:
	reserve u8[131072]
mem_end:
end
emit bss
EOF

for tgt in sysv_x64 aapcs64; do
	"$KY" build -S "$STD_DIR" --target "$tgt" "$TMP/gex_lib_runner.asm" -o "$TMP/runner_${tgt}"
	chmod +x "$TMP/runner_${tgt}"
done
echo "PASS: Built dual-arch W^X ELF64 GEX loader/validator harnesses (sysv_x64 & aapcs64)."

run_target() {
	local tgt="$1"
	local bin="$2"
	shift 2
	if [ "$tgt" = "sysv_x64" ]; then
		"$bin" "$@"
	else
		qemu-aarch64 "$bin" "$@"
	fi
}

echo "=== 2. Build Libraries (v1.0.0, v1.0.1, v2.0.0, bad_abi v1.0.1) & ONE Consumer (app.gex) ==="

# v1.0.0: built with --emit gex-lib (filename stem libmath.asm -> auto-derived library_id = "libmath")
cat > "$TMP/libmath.asm" <<'EOF'
module_version 1, 0, 0
export add_val

contract add_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

region text, exec, align=16
add_val:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 1
		ret
	end
end
EOF

# v1.0.1: patch upgrade returning arg0 + 2, with explicit `gex_kind lib, "libmath"` and different stack_max (32 != 0!)
cat > "$TMP/libmath_101.asm" <<'EOF'
gex_kind lib, "libmath"
module_version 1, 0, 1
export add_val

contract add_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 32
	stack_net 0
end

region text, exec, align=16
add_val:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 2
		ret
	end
end
EOF

# v2.0.0: breaking major version returning arg0 + 10, using `library_id "libmath"`
cat > "$TMP/libmath_200.asm" <<'EOF'
library_id "libmath"
module_version 2, 0, 0
export add_val

contract add_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
end

region text, exec, align=16
add_val:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 10
		ret
	end
end
EOF

# bad_abi v1.0.1: SAME library_id ("libmath") and SAME SemVer (1.0.1), DIFFERENT contract clobbers (abi.t0)!
cat > "$TMP/libmath_bad_abi.asm" <<'EOF'
gex_kind lib, "libmath"
module_version 1, 0, 1
export add_val

contract add_val
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.t0, flags
	stack_max 0
	stack_net 0
end

region text, exec, align=16
add_val:
	do
		let x @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		t0 = 2
		r0 := x
		r0 += t0
		ret
	end
end
EOF

# ONE binary-only consumer app.gex importing libmath ^1.0 and calling slot_add via SEG_RO_REL
cat > "$TMP/app.asm" <<'EOF'
import_lib "libmath" as lm require ^1.0

contract add_sig
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	callback
end

region relro, relro, align=16
	import_sym slot_add = lm.add_val, contract=add_sig
end

region text, exec, align=16
_start:
	do
		let x @ abi.arg0, r0 @ abi.ret0, fn_p @ abi.t0
		frame save abi.lr, align 16
			addr.near @fn_p, slot_add
			fn_p = mem64[fn_p]
			invoke_ind @fn_p
		end
		ret
	end
end
EOF

for tgt in sysv_x64 aapcs64; do
	echo "--- Target: $tgt ---"
	# Build v1.0.0 with --emit gex-lib (auto-derived lib_id = "libmath" from filename stem)
	"$KY" build --target "$tgt" --emit gex-lib "$TMP/libmath.asm" -o "$TMP/libmath.1.0.0.${tgt}.gex"
	# Build v1.0.1 with --emit gex + explicit `gex_kind lib, "libmath"`
	"$KY" build --target "$tgt" --emit gex "$TMP/libmath_101.asm" -o "$TMP/libmath.1.0.1.${tgt}.gex"
	# Build v2.0.0 with --emit gex-lib + `library_id "libmath"`
	"$KY" build --target "$tgt" --emit gex-lib "$TMP/libmath_200.asm" -o "$TMP/libmath.2.0.0.${tgt}.gex"
	# Build bad_abi v1.0.1
	"$KY" build --target "$tgt" --emit gex-lib "$TMP/libmath_bad_abi.asm" -o "$TMP/libmath_bad_abi.1.0.1.${tgt}.gex"
	# Build ONE binary-only consumer app.gex
	"$KY" build --target "$tgt" --emit gex "$TMP/app.asm" -o "$TMP/app.${tgt}.gex"

	# Verify contract proof on libmath.asm (0 violated, 0 unproven, 0 findings)
	OUT_CT=$("$KY" check --target "$tgt" --emit gex-lib --contracts "$TMP/libmath.asm" 2>&1)
	if ! printf '%s\n' "$OUT_CT" | grep -q '0 violated, 0 unproven, 0 findings'; then
		printf '%s\n' "$OUT_CT"
		echo "FAIL: libmath.asm contract check failed ($tgt)"
		exit 1
	fi

	# 3. Validate ALL built .gex files with std/gex.asm (validate + validate_dep0) & std/gex_load.asm (validate_sym0)
	for g in "libmath.1.0.0.${tgt}.gex" "libmath.1.0.1.${tgt}.gex" "libmath.2.0.0.${tgt}.gex" "libmath_bad_abi.1.0.1.${tgt}.gex" "app.${tgt}.gex"; do
		run_target "$tgt" "$TMP/runner_${tgt}" v "$TMP/$g"
	done
	echo "  PASS: All 5 GEX images passed sgex.validate + sgex.validate_dep0 + gload.validate_sym0 ($tgt)."

	# 4a. Structural wire audit (GEX_KIND_LIB=3, entry_rva=0, GEX_F_PIC, DEP0_KIND_GEX_LIB=6, contract_hash parity)
	python3 - "$TMP/libmath.1.0.0.${tgt}.gex" "$TMP/libmath.1.0.1.${tgt}.gex" "$TMP/libmath_bad_abi.1.0.1.${tgt}.gex" "$TMP/app.${tgt}.gex" <<'PY'
import struct, sys

def parse_gex(path):
    data = open(path, "rb").read()
    magic, arch, kind, pshift, scnt, ecnt = struct.unpack_from("<IBBBBB", data, 0)
    flags, abi_v, stack_b, base, entry_rva, span, fbytes = struct.unpack_from("<IIIQQQQ", data, 12)
    assert magic == 0x31584547, f"bad magic in {path}"
    exts = {}
    ext_base = 64 + scnt * 32
    prev_tag = 0
    for i in range(ecnt):
        tag, eflags, eoff, esz = struct.unpack_from("<IIII", data, ext_base + i * 16)
        assert tag > prev_tag, f"unsorted ext tags in {path}"
        prev_tag = tag
        exts[tag] = (eflags, eoff, esz, data[eoff:eoff+esz])
    return kind, flags, entry_rva, exts

GEX_EXT_SYM0 = 0x304D5953
GEX_EXT_DEP0 = 0x30504544

def parse_sym0(blob):
    ver, flg, lid_off, lid_len, pad0, maj, min_, pat, pre, ecnt, icnt, eoff, ioff, soff, slen, pad1 = struct.unpack_from("<HHIHHHHHHIIIIIII", blob, 0)
    assert ver == 1 and flg == 0 and pad0 == 0 and pad1 == 0
    strings = blob[soff:soff+slen]
    lid = strings[lid_off:lid_off+lid_len].decode() if lid_len else ""
    exps = []
    for i in range(ecnt):
        noff, nlen, sk, p, rva, ch = struct.unpack_from("<IHBBQQ", blob, eoff + i * 24)
        exps.append((strings[noff:noff+nlen].decode(), sk, rva, ch))
    imps = []
    for i in range(icnt):
        loff, noff, llen, nlen, p, rmaj, rmin, rpat, rpre, srva, ch = struct.unpack_from("<IIHHIHHHHQQ", blob, ioff + i * 40)
        imps.append((strings[loff:loff+llen].decode(), strings[noff:noff+nlen].decode(), (rmaj, rmin, rpat), srva, ch))
    return lid, (maj, min_, pat), exps, imps

k100, f100, e100, x100 = parse_gex(sys.argv[1])
k101, f101, e101, x101 = parse_gex(sys.argv[2])
kbad, fbad, ebad, xbad = parse_gex(sys.argv[3])
kapp, fapp, eapp, xapp = parse_gex(sys.argv[4])

assert (k100, f100, e100) == (3, 2, 0), f"bad lib100 header: {(k100, f100, e100)}"
assert (k101, f101, e101) == (3, 2, 0), f"bad lib101 header: {(k101, f101, e101)}"
assert (kbad, fbad, ebad) == (3, 2, 0), f"bad libbad header: {(kbad, fbad, ebad)}"
assert (kapp, fapp) == (2, 2), f"bad app header: {(kapp, fapp)}"

lid100, v100, ex100, im100 = parse_sym0(x100[GEX_EXT_SYM0][3])
lid101, v101, ex101, im101 = parse_sym0(x101[GEX_EXT_SYM0][3])
lidbad, vbad, exbad, imbad = parse_sym0(xbad[GEX_EXT_SYM0][3])
lidapp, vapp, exapp, imapp = parse_sym0(xapp[GEX_EXT_SYM0][3])

assert lid100 == "libmath" and v100 == (1, 0, 0) and len(ex100) == 1 and ex100[0][0] == "add_val" and ex100[0][1] == 1
assert lid101 == "libmath" and v101 == (1, 0, 1) and len(ex101) == 1 and ex101[0][0] == "add_val"
assert lidbad == "libmath" and vbad == (1, 0, 1) and len(exbad) == 1
assert lidapp == "" and len(exapp) == 0 and len(imapp) == 1
assert imapp[0][0] == "libmath" and imapp[0][1] == "add_val" and imapp[0][2] == (1, 0, 0)

# Contract hash invariance across stack_max change (v1.0.0 stack_max=0 vs v1.0.1 stack_max=32 vs app callback)
assert ex100[0][3] != 0
assert ex100[0][3] == ex101[0][3] == imapp[0][4], f"contract hash mismatch: {ex100[0][3]:#x} vs {ex101[0][3]:#x} vs {imapp[0][4]:#x}"
# Contract hash sensitivity to clobber change
assert exbad[0][3] != ex100[0][3], "bad ABI clobber change must alter contract_hash!"

# Verify DEP0 contains DEP0_KIND_GEX_LIB = 6 entry for lib:libmath
dep0 = xapp[GEX_EXT_DEP0][3]
in_cnt, def_cnt, in_off, def_off, str_off, str_len = struct.unpack_from("<IIIIII", dep0, 0xF0)
dstrings = dep0[str_off:str_off+str_len]
found_gex_lib = False
for i in range(in_cnt):
    poff, plen, kind, flg, vmaj, vmin, vpat, vpre = struct.unpack_from("<IHBBHHHH", dep0, in_off + i * 48)
    b3 = dep0[in_off + i * 48 + 16 : in_off + i * 48 + 48]
    p = dstrings[poff:poff+plen].decode()
    if kind == 6:
        assert p == "lib:libmath", f"unexpected DEP0_KIND_GEX_LIB path: {p}"
        assert (vmaj, vmin, vpat, vpre) == (1, 0, 0, 0), f"unexpected DEP0_KIND_GEX_LIB ver: {(vmaj, vmin, vpat, vpre)}"
        assert b3 == b"\x00" * 32, "DEP0_KIND_GEX_LIB blake3 must be zero"
        assert flg == 1, f"unexpected DEP0_KIND_GEX_LIB flags: {flg}"
        found_gex_lib = True
assert found_gex_lib, "DEP0 missing DEP0_KIND_GEX_LIB (kind=6) entry for import_lib"
PY
	echo "  PASS: Structural SYM0 + DEP0 + contract_hash wire audit passed ($tgt)."

	# 4b. Execute app.gex + libmath.1.0.0.gex -> 41 + 1 = 42!
	set +e
	run_target "$tgt" "$TMP/runner_${tgt}" r "$TMP/app.${tgt}.gex" 41 "$TMP/libmath.1.0.0.${tgt}.gex"
	rc=$?
	set -e
	if [ "$rc" -ne 42 ]; then
		echo "FAIL ($tgt): app.gex + libmath 1.0.0 returned $rc, expected 42"
		exit 1
	fi
	echo "  PASS: app.gex + libmath 1.0.0 executed W^X and returned 42 ($tgt)."

	# 4c. HOT-SWAP libmath.1.0.0.gex -> libmath.1.0.1.gex WITHOUT recompiling app.gex -> 41 + 2 = 43!
	set +e
	run_target "$tgt" "$TMP/runner_${tgt}" r "$TMP/app.${tgt}.gex" 41 "$TMP/libmath.1.0.1.${tgt}.gex"
	rc=$?
	set -e
	if [ "$rc" -ne 43 ]; then
		echo "FAIL ($tgt): app.gex + swapped libmath 1.0.1 returned $rc, expected 43"
		exit 1
	fi
	echo "  PASS: Binary-only swap (libmath 1.0.0 -> 1.0.1, ZERO recompile of app.gex) returned 43 ($tgt)."

	# 4d. Breaking major version libmath 2.0.0 -> fails closed with LOAD_ERR_VERSION_MISMATCH (-6 => exit 206)!
	set +e
	run_target "$tgt" "$TMP/runner_${tgt}" r "$TMP/app.${tgt}.gex" 41 "$TMP/libmath.2.0.0.${tgt}.gex"
	rc=$?
	set -e
	if [ "$rc" -ne 206 ]; then
		echo "FAIL ($tgt): app.gex + breaking libmath 2.0.0 returned $rc, expected 206 (LOAD_ERR_VERSION_MISMATCH)"
		exit 1
	fi
	echo "  PASS: Breaking major version (libmath 2.0.0) failed closed with LOAD_ERR_VERSION_MISMATCH ($tgt)."

	# 4e. Mismatched contract clobbers libmath_bad_abi 1.0.1 -> fails closed with LOAD_ERR_CONTRACT_MISMATCH (-7 => exit 207)!
	set +e
	run_target "$tgt" "$TMP/runner_${tgt}" r "$TMP/app.${tgt}.gex" 41 "$TMP/libmath_bad_abi.1.0.1.${tgt}.gex"
	rc=$?
	set -e
	if [ "$rc" -ne 207 ]; then
		echo "FAIL ($tgt): app.gex + bad ABI libmath 1.0.1 returned $rc, expected 207 (LOAD_ERR_CONTRACT_MISMATCH)"
		exit 1
	fi
	echo "  PASS: Mismatched contract fingerprint failed closed with LOAD_ERR_CONTRACT_MISMATCH ($tgt)."

	# 4f. Verify hardware PROT_READ seal on SEG_RO_REL traps any post-bind write (SIGSEGV = 139)!
	set +e
	run_target "$tgt" "$TMP/runner_${tgt}" w "$TMP/app.${tgt}.gex" "$TMP/libmath.1.0.0.${tgt}.gex" 2>/dev/null
	rc=$?
	set -e
	if [ "$rc" -ne 139 ]; then
		echo "FAIL ($tgt): post-seal write to SEG_RO_REL exited with $rc, expected 139 (SIGSEGV)"
		exit 1
	fi
	echo "  PASS: Post-bind SEG_RO_REL write trapped by hardware PROT_READ seal (SIGSEGV, $tgt)."
done

# Cross-ABI contract_hash isolation check (sysv_x64 vs aapcs64 must differ)
python3 - "$TMP/libmath.1.0.0.sysv_x64.gex" "$TMP/libmath.1.0.0.aapcs64.gex" <<'PY'
import struct, sys
def get_hash(p):
    d = open(p, "rb").read()
    scnt, ecnt = d[7], d[8]
    eb = 64 + scnt * 32
    for i in range(ecnt):
        tag, _, off, sz = struct.unpack_from("<IIII", d, eb + i * 16)
        if tag == 0x304D5953:
            eoff = struct.unpack_from("<I", d, off + 0x1C)[0]
            return struct.unpack_from("<Q", d, off + eoff + 16)[0]
    raise AssertionError("no SYM0")
hx = get_hash(sys.argv[1])
ha = get_hash(sys.argv[2])
assert hx != ha, f"cross-ABI contract_hash collision: {hx:#x}"
PY
echo "PASS: Cross-ABI contract fingerprints (sysv_x64 vs aapcs64) are strictly distinct."

echo "=== 5. Negative Compiler Diagnostics ==="

expect_err() {
	local desc="$1"
	local needle="$2"
	shift 2
	local out rc
	set +e
	out="$("$@" 2>&1)"
	rc=$?
	set -e
	if [ "$rc" -eq 0 ]; then
		echo "FAIL [$desc]: unexpectedly succeeded!"
		exit 1
	fi
	if ! printf '%s\n' "$out" | grep -qF "$needle"; then
		echo "FAIL [$desc]: expected '$needle' in output:"
		printf '%s\n' "$out"
		exit 1
	fi
	echo "  PASS [$desc]"
}

# 5a. Reject import_sym in writable SEG_RW region
cat > "$TMP/neg_slot_rw.asm" <<'EOF'
import_lib "libmath" as lm require ^1.0
region data, write
	import_sym slot_add = lm.add_val
end
region text, exec
_start:
	ret
end
EOF
expect_err "import_sym in SEG_RW rejected" "relro" "$KY" build --target sysv_x64 --emit gex "$TMP/neg_slot_rw.asm" -o "$TMP/neg.gex"

# 5b. Reject import_sym outside any region
cat > "$TMP/neg_slot_top.asm" <<'EOF'
import_lib "libmath" as lm require ^1.0
import_sym slot_add = lm.add_val
region text, exec
_start:
	ret
end
EOF
expect_err "import_sym outside region rejected" "relro" "$KY" build --target sysv_x64 --emit gex "$TMP/neg_slot_top.asm" -o "$TMP/neg.gex"

# 5c. Reject export inside SEG_RW in --emit gex-lib
cat > "$TMP/neg_exp_rw.asm" <<'EOF'
module_version 1, 0, 0
export mut_global
region data, write
mut_global:
	qword 0
end
region text, exec
helper:
	ret
end
EOF
expect_err "export inside SEG_RW rejected" "SEG_RX or SEG_RO" "$KY" build --target sysv_x64 --emit gex-lib "$TMP/neg_exp_rw.asm" -o "$TMP/neg.gex"

# 5d. Reject export inside SEG_RO_REL in --emit gex-lib
cat > "$TMP/neg_exp_relro.asm" <<'EOF'
module_version 1, 0, 0
export rel_slot
region relro, relro
rel_slot:
	qword 0
end
region text, exec
helper:
	ret
end
EOF
expect_err "export inside SEG_RO_REL rejected" "SEG_RX or SEG_RO" "$KY" build --target sysv_x64 --emit gex-lib "$TMP/neg_exp_relro.asm" -o "$TMP/neg.gex"

# 5e. Reject --emit gex-lib without module_version
cat > "$TMP/neg_no_ver.asm" <<'EOF'
export add_val
region text, exec
add_val:
	ret
end
EOF
expect_err "gex-lib without module_version rejected" "module_version" "$KY" build --target sysv_x64 --emit gex-lib "$TMP/neg_no_ver.asm" -o "$TMP/neg.gex"

# 5f. Reject --emit gex-lib with fixed org
cat > "$TMP/neg_org_lib.asm" <<'EOF'
org 0x400000
module_version 1, 0, 0
export add_val
region text, exec
add_val:
	ret
end
EOF
expect_err "gex-lib with fixed org rejected" "PIC" "$KY" build --target sysv_x64 --emit gex-lib "$TMP/neg_org_lib.asm" -o "$TMP/neg.gex"

# 5g. Reject duplicate import_lib alias
cat > "$TMP/neg_dup_alias.asm" <<'EOF'
import_lib "liba" as lm require ^1.0
import_lib "libb" as lm require ^1.0
region text, exec
_start:
	ret
end
EOF
expect_err "duplicate import_lib alias rejected" "duplicate" "$KY" build --target sysv_x64 --emit gex "$TMP/neg_dup_alias.asm" -o "$TMP/neg.gex"

# 5h. Reject empty library_id in import_lib
cat > "$TMP/neg_empty_id.asm" <<'EOF'
import_lib "" as lm require ^1.0
region text, exec
_start:
	ret
end
EOF
expect_err "empty import_lib library_id rejected" "non-empty" "$KY" build --target sysv_x64 --emit gex "$TMP/neg_empty_id.asm" -o "$TMP/neg.gex"

# 5i. Reject unknown contract= in import_sym
cat > "$TMP/neg_bad_ct.asm" <<'EOF'
import_lib "libmath" as lm require ^1.0
region relro, relro
	import_sym slot_add = lm.add_val, contract=missing_sig
end
region text, exec
_start:
	ret
end
EOF
expect_err "unknown contract in import_sym rejected" "unknown contract" "$KY" build --target sysv_x64 --emit gex "$TMP/neg_bad_ct.asm" -o "$TMP/neg.gex"

echo "ALL GEX_KIND_LIB + SYM0 + import_lib E2E TESTS PASSED (sysv_x64 & aapcs64)!"
