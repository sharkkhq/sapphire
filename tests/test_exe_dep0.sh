#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_exe_dep0.XXXXXX")"
DIR_A="$(mktemp -d "$TMP_BASE/dep0_a.XXXXXX")"
DIR_B="$(mktemp -d "$TMP_BASE/dep0_bbbb_longer.XXXXXX")"
trap 'rm -rf "$TMP" "$DIR_A" "$DIR_B"' EXIT

echo "=== 1. Build Native std/exe/exe.hydro + std/compress/lz4.hydro DEP0 Validator & Capsule Unpacker ==="
cat > "$TMP/dep0_tool.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/abi/exe.asm" as exe
import "std/hash/crc32c.hydro" as crc
import "std/exe/exe.hydro" as exefmt
import "std/compress/lz4.hydro" as lz4

org 0x400000

ehdr:
	emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit crc.rodata
emit crc.text
emit exefmt.text
emit exefmt.text_dep0
emit lz4.text

contract sys_exit_group
	inputs    abi.arg0
	outputs   none
	clobbers  abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

sys_exit_group:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

// CLI:
//   dep0_tool validate <in.exe>             -> runs exe.validate + exe.validate_dep0; exits 0 or (100 - err)
//   dep0_tool uncapped <in.exe> <out_raw>   -> validates + decompresses RBY1 LZ4 capsule into <out_raw>
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4

		if_arch x86
			mov @sv0, rsp
		elseif_arch aarch64
			mov @sv0, sp
		end

		frame locals(pol: exefmt.ExePolicy, info: exefmt.ExeInfo, mode: u64, out_path: u64, raw_len: u64), align 16
			t0 = mem64[sv0]
			if t0 <u 3 then
				a0 = 90
				invoke sys_exit_group
			end
			a0 = mem64[sv0 + 8]
			a1 = mem64[sv0 + 16]
			t1 = mem8[a1]
			mem64[stack + frame.mode] = t1
			if t1 == 'u' then
				if t0 <u 4 then
					a0 = 90
					invoke sys_exit_group
				end
				a2 = mem64[sv0 + 32]
				mem64[stack + frame.out_path] = a2
			end

			// Zero policy (accepts any valid arch/kind/isa)
			t0 = 0
			mem64[stack + frame.pol + 0] = t0
			mem64[stack + frame.pol + 8] = t0
			t0 = 12
			mem8[stack + frame.pol + exefmt.ExePolicy.host_page_shift] = t0
			t0:32 = exefmt.EXE_VAL_F_ALL
			mem32[stack + frame.pol + exefmt.ExePolicy.flags] = t0:32
			t0 = -1
			mem64[stack + frame.pol + exefmt.ExePolicy.host_isa_mask] = t0

			// Open argv[2] (<in.exe>)
			movi @a0, sys.AT_FDCWD
			a1 = mem64[sv0 + 24]
			a2 = sys.O_RDONLY
			if_arch x86
				xor r10d, r10d
				sys_trap sys.SYS_OPENAT
			elseif_arch aarch64
				mov @a3, 0
				sys_trap sys.SYS_OPENAT
			end
			if r0 <s 0 then
				a0 = 91
				invoke sys_exit_group
			end
			sv1 = r0
			sv2 = 0
			movi @sv3, rw_in
			movi @a3, 2097152
			while sv2 <u a3 do
				a0 = sv1
				a1 = sv3
				a1 += sv2
				a2 = a3
				a2 -= sv2
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				sv2 += r0
			end
			a0 = sv1
			sys_trap sys.SYS_CLOSE
			if sv2 == 0 then
				a0 = 92
				invoke sys_exit_group
			end

			// 1. Validate EXE1 image
			a0 = sv3
			a1 = sv2
			addr_stack @a2, frame.pol
			addr_stack @a3, frame.info
			invoke exefmt.validate
			if r0 ~= exe.EXE_OK then
				a0 = 100
				a0 -= r0
				invoke sys_exit_group
			end

			// 2. Require DEP0 present and validate_dep0 == EXE_OK
			a2:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_off]
			a3:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_size]
			if a2:32 == 0 then
				a0 = 80
				invoke sys_exit_group
			end
			if a3:32 == 0 then
				a0 = 81
				invoke sys_exit_group
			end
			a0 = sv3
			a1 = sv2
			invoke exefmt.validate_dep0
			if r0 ~= exe.EXE_OK then
				a0 = 100
				a0 -= r0
				invoke sys_exit_group
			end

			t0 = mem64[stack + frame.mode]
			if t0 ~= 'u' then
				a0 = 0
				invoke sys_exit_group
			end

			// 3. Decompress RBY1 LZ4 capsule and write raw stream to argv[3]
			sv4:32 = mem32[stack + frame.info + exefmt.ExeInfo.dep0_off]
			sv4 += sv3
			t0:32 = mem32[sv4 + exe.Dep0Header.flags]
			t0:32 &= exe.DEP0_F_HAS_SRC_CAPSULE
			if t0:32 == 0 then
				a0 = 82
				invoke sys_exit_group
			end
			t0:32 = mem32[sv4 + exe.Dep0Header.src_capsule_off]
			sv4 += t0
			a1:32 = mem32[sv4 + exe.Dep0CapsuleHeader.comp_bytes]
			a3:32 = mem32[sv4 + exe.Dep0CapsuleHeader.raw_bytes]
			mem64[stack + frame.raw_len] = a3
			movi @t1, 1048576
			if a3 >u t1 then
				a0 = 83
				invoke sys_exit_group
			end
			a0 = sv4
			a0 += exe.Dep0CapsuleHeader.SIZE
			movi @a2, rw_out
			invoke lz4.decompress
			if r1 == 0 then
				a0 = 84
				invoke sys_exit_group
			end
			t0 = mem64[stack + frame.raw_len]
			if r0 ~= t0 then
				a0 = 85
				invoke sys_exit_group
			end

			// Write raw stream to argv[3]
			movi @a0, sys.AT_FDCWD
			a1 = mem64[stack + frame.out_path]
			movi @a2, sys.O_WRCREAT
			if_arch x86
				mov r10d, 0x1a4
				sys_trap sys.SYS_OPENAT
			elseif_arch aarch64
				mov @a3, 0x1a4
				sys_trap sys.SYS_OPENAT
			end
			if r0 <s 0 then
				a0 = 86
				invoke sys_exit_group
			end
			sv1 = r0
			a0 = sv1
			movi @a1, rw_out
			a2 = mem64[stack + frame.raw_len]
			sys_trap sys.SYS_WRITE
			a0 = sv1
			sys_trap sys.SYS_CLOSE
			a0 = 0
			invoke sys_exit_group
		end
	end

align 4096
text_end:
rw_in = text_end
rw_out = text_end + 2097152
mem_end = text_end + 3145728
EOF

"$KY" build --target sysv_x64 -S "$ROOT/std" "$TMP/dep0_tool.asm" -o "$TMP/dep0_tool_x64"
"$KY" build --target aapcs64  -S "$ROOT/std" "$TMP/dep0_tool.asm" -o "$TMP/dep0_tool_a64"
chmod +x "$TMP/dep0_tool_x64" "$TMP/dep0_tool_a64"
echo "PASS: Built dual-arch std/exe/exe.hydro + std/compress/lz4.hydro DEP0 validator & capsule unpacker."

echo "=== 2. Create Realistic Project in Two Different-Length Directories (std, pkg, local, incbin, hydro-prov) ==="
create_project() {
	local pdir="$1"
	mkdir -p "$pdir/sub" "$pdir/assets" "$pdir/pkgs/mylib"

	cat > "$pdir/sapphire.toml" <<'EOF'
[packages]
mylib = "pkgs/mylib"
EOF

	cat > "$pdir/pkgs/mylib/math.asm" <<'EOF'
module_version 2, 3, 4

region text, exec, align=16
add_ten:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		r += 10
		ret
	end
end
EOF

	cat > "$pdir/sub/helper.asm" <<'EOF'
module_version 1, 2, 0

region text, exec, align=16
live_helper:
	do
		let a @ abi.arg0, r @ abi.ret0
		r := a
		r += 1
		ret
	end
end
EOF

	cat > "$pdir/sub/dead_mod.asm" <<'EOF'
module_version 0, 5, 0

region dead_text, exec, align=16
unused_fn:
	do
		let r @ abi.ret0
		r = 99
		ret
	end
end
EOF

	printf 'BINARY-ASSET-PAYLOAD-0123456789\x00\xff\xfe' > "$pdir/assets/blob.bin"

	cat > "$pdir/app.hydro" <<'EOF'
// Synthetic Hydro source for --embed-source capsule recovery test
function main(): i64 {
	return 42
}
EOF

	cat > "$pdir/main.asm" <<'EOF'
// @hydro-provenance v1
// @hydro-tool ver=0.2.1 commit=h123abc blake3=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef target=sysv_x64
// @hydro-input kind=hydro path=app.hydro ver=0.9.1 blake3=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
// @hydro-input kind=asm path=std/hash/crc32c.hydro ver=1.0.0 blake3=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
// @hydro-provenance-end

module_version 1, 0, 0
import "std/hash/crc32c.hydro" as crc
import "mylib/math.asm" as mymath
import "sub/helper.asm" as helper
import "sub/dead_mod.asm" as dead

export _start

region text, exec, align=16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		a0 = FOO
		invoke helper.live_helper
		a0 := r0
		invoke mymath.add_ten
		a0 := r0
		addr @a1, asset_blob
		a0 += BAR
		ret
	end
emit helper.text
emit mymath.text
emit dead.dead_text
emit crc.text
end

region rodata, alloc, align=16
emit crc.rodata
asset_blob:
	incbin "assets/blob.bin"
end

region relro, relro, align=16
entry_tbl:
	qword _start
	qword asset_blob
end
EOF
}

create_project "$DIR_A/proj"
create_project "$DIR_B/proj"

echo "=== 3. Build EXE1 (sysv_x64 & aapcs64), With & Without --embed-source, Across Both Directories ==="
for tgt in sysv_x64 aapcs64; do
	# Dir A: without --embed-source (defines in order -DBAR=7 -DFOO=35, relative input path)
	(cd "$DIR_A/proj" && "$KY" build --emit exe --prune --target "$tgt" -S "$ROOT/std" -DBAR=7 -DFOO=35 main.asm -o "$TMP/a_plain_${tgt}.exe")
	# Dir B: without --embed-source (defines in REVERSED order -DFOO=35 -DBAR=7, absolute input path!)
	(cd "$DIR_B/proj" && "$KY" build --emit exe --prune --target "$tgt" -S "$ROOT/std" -DFOO=35 -DBAR=7 "$DIR_B/proj/main.asm" -o "$TMP/b_plain_${tgt}.exe")

	# Dir A & B: WITH --embed-source
	(cd "$DIR_A/proj" && "$KY" build --emit exe --prune --embed-source --target "$tgt" -S "$ROOT/std" -DFOO=35 -DBAR=7 main.asm -o "$TMP/a_embed_${tgt}.exe")
	(cd "$DIR_B/proj" && "$KY" build --emit exe --prune --embed-source --target "$tgt" -S "$ROOT/std" -DBAR=7 -DFOO=35 "$DIR_B/proj/main.asm" -o "$TMP/b_embed_${tgt}.exe")

	# Directory-independence + define-order-independence byte-identical check!
	cmp "$TMP/a_plain_${tgt}.exe" "$TMP/b_plain_${tgt}.exe"
	cmp "$TMP/a_embed_${tgt}.exe" "$TMP/b_embed_${tgt}.exe"
	echo "  PASS [$tgt]: Dir A vs Dir B (plain AND --embed-source, reversed -D order) are 100% BYTE-IDENTICAL!"
done

echo "=== 4. Validate Emitted EXE1 + DEP0 + LZ4 RBY1 Capsule on Native (and qemu-aarch64 if present) ==="
run_tool_suite() {
	local tool_cmd="$1"
	local label="$2"
	for tgt in sysv_x64 aapcs64; do
		$tool_cmd v "$TMP/a_plain_${tgt}.exe"
		$tool_cmd v "$TMP/a_embed_${tgt}.exe"
		$tool_cmd u "$TMP/a_embed_${tgt}.exe" "$TMP/unpacked_${label}_${tgt}.raw"
	done
	# Also build and validate sapphire_exe.asm itself (DEP0 present & valid)
	"$KY" build --target sysv_x64 --emit exe -S "$ROOT/std" "$ROOT/src/sapphire_exe.asm" -o "$TMP/sapphire_exe_x64.exe"
	$tool_cmd v "$TMP/sapphire_exe_x64.exe"
	echo "  PASS [$label]: std/exe/exe.hydro validate + validate_dep0 + lz4.decompress passed on all images (including sapphire_exe)!"
}

if [ "$HOST_ARCH" = "x86_64" ]; then
	run_tool_suite "$TMP/dep0_tool_x64" "native-x64"
	QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
	if [ -n "$QEMU_A64" ]; then
		run_tool_suite "$QEMU_A64 $TMP/dep0_tool_a64" "qemu-a64"
	else
		echo "  INFO: qemu-aarch64 not found; skipping emulated a64 run."
	fi
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	run_tool_suite "$TMP/dep0_tool_a64" "native-a64"
fi

echo "=== 5. Deep Wire-Format, Invariance, Capsule Recovery, Hydro Provenance & Negative Mutation Checks ==="
python3 - "$TMP" "$DIR_A/proj" "$ROOT" "$KY" "$HOST_ARCH" <<'PYEOF'
import os, struct, subprocess, sys, tomllib

tmp, proj_dir, root_dir, ky_path, host_arch = sys.argv[1:6]
with open(os.path.join(root_dir, 'version.toml'), 'rb') as f:
    expected_version = tuple(map(int, tomllib.load(f)['toolchain']['sapphire'].split('.'))) + (0,)
tool = os.path.join(tmp, "dep0_tool_x64" if host_arch == "x86_64" else "dep0_tool_a64")

TAG_ISA0 = 0x30415349
TAG_DBG0 = 0x30474244
TAG_REL0 = 0x304C4552
TAG_DEP0 = 0x30504544

def parse_exe(path):
    data = open(path, "rb").read()
    magic, arch, kind, pshift, scnt, ecnt = struct.unpack_from("<IBBBBB", data, 0)
    assert magic == 0x31455845
    segs = [struct.unpack_from("<QQQIBBH", data, 64 + i * 32) for i in range(scnt)]
    exts = [struct.unpack_from("<IIII", data, 64 + scnt * 32 + i * 16) for i in range(ecnt)]
    seg_end = max([4096] + [s[2] + ((s[3] + 4095) & ~4095) for s in segs if s[3] > 0])
    ext_map = {e[0]: e for e in exts}
    return data, arch, segs, exts, ext_map, seg_end

def parse_dep0(data, ext_desc):
    tag, flags, fo, sz = ext_desc
    assert tag == TAG_DEP0
    assert flags == 0, f"DEP0 must be unmapped & optional (flags=0), got {flags}"
    assert (fo & 7) == 0
    d = data[fo:fo+sz]
    ver, arch, abi_id, dflags = struct.unpack_from("<HBBI", d, 0x00)
    kver = struct.unpack_from("<HHHH", d, 0x08)
    hver = struct.unpack_from("<HHHH", d, 0x10)
    kcommit = d[0x18:0x28].rstrip(b"\x00").decode("ascii")
    hcommit = d[0x28:0x38].rstrip(b"\x00").decode("ascii")
    kb3 = d[0x38:0x58]
    hb3 = d[0x58:0x78]
    org, stack_b, isa_lo, isa_hi = struct.unpack_from("<QIIQ", d, 0x78)
    recipe_dig = d[0x90:0xB0]
    std_merkle = d[0xB0:0xD0]
    in_merkle = d[0xD0:0xF0]
    in_cnt, def_cnt, in_off, def_off, str_off, str_len, cap_off, cap_len = struct.unpack_from("<IIIIIIII", d, 0xF0)
    strings = d[str_off:str_off+str_len]
    inputs = []
    for i in range(in_cnt):
        poff, plen, ikind, iflags = struct.unpack_from("<IHBB", d, in_off + i * 48)
        iver = struct.unpack_from("<HHHH", d, in_off + i * 48 + 8)
        ib3 = d[in_off + i * 48 + 16:in_off + i * 48 + 48]
        p = strings[poff:poff+plen].decode("utf-8")
        inputs.append((p, ikind, iflags, iver, ib3))
    defines = []
    for i in range(def_cnt):
        noff, nlen, hval, val = struct.unpack_from("<IHHq", d, def_off + i * 16)
        n = strings[noff:noff+nlen].decode("utf-8")
        defines.append((n, hval, val))
    return {
        "raw": d, "ver": ver, "arch": arch, "abi_id": abi_id, "flags": dflags,
        "kver": kver, "hver": hver, "kcommit": kcommit, "hcommit": hcommit,
        "kb3": kb3, "hb3": hb3, "org": org, "stack_b": stack_b,
        "isa_lo": isa_lo, "isa_hi": isa_hi, "recipe_dig": recipe_dig,
        "std_merkle": std_merkle, "in_merkle": in_merkle,
        "inputs": inputs, "defines": defines,
        "cap_off": cap_off, "cap_len": cap_len,
    }

# Read expected stdlib_merkle from std/manifest.toml
exp_std_merkle = None
for line in open(os.path.join(root_dir, "std/manifest.toml"), "r"):
    if line.startswith("stdlib_merkle"):
        exp_std_merkle = bytes.fromhex(line.split('"')[1])
        break
assert exp_std_merkle is not None and len(exp_std_merkle) == 32

for tgt, exp_arch, exp_abi in [("sysv_x64", 1, 1), ("aapcs64", 2, 3)]:
    p_data, p_arch, p_segs, p_exts, p_emap, p_seg_end = parse_exe(os.path.join(tmp, f"a_plain_{tgt}.exe"))
    e_data, e_arch, e_segs, e_exts, e_emap, e_seg_end = parse_exe(os.path.join(tmp, f"a_embed_{tgt}.exe"))

    # 1. Zero host absolute paths anywhere in plain or embedded EXE1 images
    for needle in (b"/tmp/", b"/home/", b"dep0_a", b"dep0_bbbb_longer"):
        assert needle not in p_data, f"host path {needle} leaked into plain {tgt} EXE1!"
        assert needle not in e_data, f"host path {needle} leaked into embed {tgt} EXE1!"

    # 2. Extension order strictly ascending raw u32 & 0 extra ExeExt slots for --embed-source
    p_tags = [e[0] for e in p_exts]
    e_tags = [e[0] for e in e_exts]
    assert p_tags == sorted(p_tags) and len(set(p_tags)) == len(p_tags)
    assert p_tags == e_tags, f"ext tags changed with --embed-source: {p_tags} vs {e_tags}"
    assert TAG_DEP0 in p_emap and TAG_DBG0 in p_emap

    # 3. --embed-source invariance: mapped segments [4096..seg_end) & DBG0.build_id 100% BYTE-IDENTICAL!
    assert p_seg_end == e_seg_end
    assert p_data[4096:p_seg_end] == e_data[4096:e_seg_end], f"mapped segments changed with --embed-source ({tgt})!"
    p_dbg_fo = p_emap[TAG_DBG0][2]
    e_dbg_fo = e_emap[TAG_DBG0][2]
    assert p_data[p_dbg_fo:p_dbg_fo+32] == e_data[e_dbg_fo:e_dbg_fo+32], f"DBG0.build_id changed with --embed-source ({tgt})!"

    # 4. Inspect DEP0 contents
    pd = parse_dep0(p_data, p_emap[TAG_DEP0])
    ed = parse_dep0(e_data, e_emap[TAG_DEP0])

    assert pd["ver"] == 1 and pd["arch"] == exp_arch and pd["abi_id"] == exp_abi
    assert pd["kver"] == expected_version and pd["kcommit"] == "dev", (pd["kver"], expected_version)
    assert pd["kb3"] != b"\x00" * 32, "sapphire_blake3 should be populated on Linux"
    assert pd["std_merkle"] == exp_std_merkle, "stdlib_merkle mismatch vs std/manifest.toml"

    # Flags: PRUNED(1) | PIC(4) | HAS_HYDRO(16) = 21; embed adds HAS_SRC_CAPSULE(32) = 53
    assert pd["flags"] == (1 | 4 | 16), f"unexpected plain flags: {pd['flags']:#x}"
    assert ed["flags"] == (1 | 4 | 16 | 32), f"unexpected embed flags: {ed['flags']:#x}"
    assert pd["cap_off"] == 0 and pd["cap_len"] == 0
    assert ed["cap_off"] > 0 and ed["cap_len"] >= 16

    # recipe_digest and inputs_merkle must be 100% invariant to --embed-source!
    assert pd["recipe_dig"] == ed["recipe_dig"], "recipe_digest changed with --embed-source!"
    assert pd["in_merkle"] == ed["in_merkle"], "inputs_merkle changed with --embed-source!"

    # Hydro provenance fields
    assert pd["hver"] == (0, 2, 1, 0), f"hydro_ver mismatch: {pd['hver']}"
    assert pd["hcommit"] == "h123abc", f"hydro_commit mismatch: {pd['hcommit']}"
    assert pd["hb3"] == bytes.fromhex("0123456789abcdef" * 4)

    # Defines sorted canonically: BAR=7, FOO=35
    assert pd["defines"] == [("BAR", 1, 7), ("FOO", 1, 35)], f"unexpected defines: {pd['defines']}"

    # Inputs sorted strictly ascending, deduplicated, correct kinds, versions, SURVIVED_PRUNE!
    in_paths = [x[0] for x in pd["inputs"]]
    assert in_paths == sorted(in_paths) and len(set(in_paths)) == len(in_paths)
    in_map = {x[0]: x for x in pd["inputs"]}
    expected_paths = {
        "app.hydro",
        "assets/blob.bin",
        "main.asm",
        "pkg:mylib/math.asm",
        "std/hash/crc32c.hydro",
        "sub/dead_mod.asm",
        "sub/helper.asm",
    }
    assert set(in_paths) == expected_paths, f"unexpected input paths: {in_paths}"

    assert in_map["app.hydro"][1] == 4 and in_map["app.hydro"][3] == (0, 9, 1, 0)
    assert in_map["app.hydro"][4] == bytes.fromhex("aa" * 32)
    assert in_map["assets/blob.bin"][1] == 5 and in_map["assets/blob.bin"][2] == 1
    assert in_map["main.asm"][1] == 3 and in_map["main.asm"][2] == 1 and in_map["main.asm"][3] == (1, 0, 0, 0)
    assert in_map["pkg:mylib/math.asm"][1] == 2 and in_map["pkg:mylib/math.asm"][2] == 1 and in_map["pkg:mylib/math.asm"][3] == (2, 3, 4, 0)
    assert in_map["std/hash/crc32c.hydro"][1] == 1 and in_map["std/hash/crc32c.hydro"][3] == (1, 0, 0, 0)
    # std/hash/crc32c.hydro was deduplicated against loaded module (NOT replaced by fake bbbb... hydro-input hash!)
    assert in_map["std/hash/crc32c.hydro"][4] != bytes.fromhex("bb" * 32)
    # sub/dead_mod.asm was pruned by --prune -> SURVIVED_PRUNE == 0!
    assert in_map["sub/dead_mod.asm"][1] == 3 and in_map["sub/dead_mod.asm"][2] == 0
    assert in_map["sub/helper.asm"][1] == 3 and in_map["sub/helper.asm"][2] == 1 and in_map["sub/helper.asm"][3] == (1, 2, 0, 0)

    # 5. Verify unpacked RBY1 LZ4 capsule recovers exact non-std/ files in canonical sorted order!
    lbl = "native-x64" if host_arch == "x86_64" else "native-a64"
    raw_stream = open(os.path.join(tmp, f"unpacked_{lbl}_{tgt}.raw"), "rb").read()
    pos = 0
    recovered = {}
    rec_order = []
    while pos < len(raw_stream):
        plen, clen = struct.unpack_from("<HI", raw_stream, pos)
        pos += 6
        p = raw_stream[pos:pos+plen].decode("utf-8")
        pos += plen
        c = raw_stream[pos:pos+clen]
        pos += clen
        rec_order.append(p)
        recovered[p] = c
    assert pos == len(raw_stream)
    assert rec_order == sorted(rec_order)
    assert "std/hash/crc32c.hydro" not in recovered, "std/ module must NOT be embedded in RBY1 capsule!"
    expected_capsule = {
        "app.hydro": open(os.path.join(proj_dir, "app.hydro"), "rb").read(),
        "assets/blob.bin": open(os.path.join(proj_dir, "assets/blob.bin"), "rb").read(),
        "main.asm": open(os.path.join(proj_dir, "main.asm"), "rb").read(),
        "pkg:mylib/math.asm": open(os.path.join(proj_dir, "pkgs/mylib/math.asm"), "rb").read(),
        "sub/dead_mod.asm": open(os.path.join(proj_dir, "sub/dead_mod.asm"), "rb").read(),
        "sub/helper.asm": open(os.path.join(proj_dir, "sub/helper.asm"), "rb").read(),
    }
    assert recovered == expected_capsule, f"capsule contents mismatch: keys={list(recovered.keys())}"
    print(f"  PASS [{tgt}]: DEP0 header/inputs/defines/hydro/prune/merkle + RBY1 LZ4 capsule 100% verified!")

# 6. Negative mutation tests proving validate_dep0 actually rejects malformed DEP0
e_data, _, _, _, e_emap, _ = parse_exe(os.path.join(tmp, "a_embed_sysv_x64.exe"))
dep0_fo = e_emap[TAG_DEP0][2]
str_off = struct.unpack_from("<I", e_data, dep0_fo + 0x100)[0]
cap_off = struct.unpack_from("<I", e_data, dep0_fo + 0x108)[0]

# (a) Leading '/' in first input path -> EXE_ERR_INVAL (101)
mut1 = bytearray(e_data)
mut1[dep0_fo + str_off] = ord('/')
p1 = os.path.join(tmp, "mut_abs_path.exe")
open(p1, "wb").write(mut1)
rc1 = subprocess.run([tool, "v", p1]).returncode
assert rc1 == 101, f"expected EXE_ERR_INVAL (101) for leading '/', got {rc1}"

# (b) Corrupt RBY1 magic -> EXE_ERR_INVAL (101)
mut2 = bytearray(e_data)
mut2[dep0_fo + cap_off] ^= 0xff
p2 = os.path.join(tmp, "mut_bad_cap.exe")
open(p2, "wb").write(mut2)
rc2 = subprocess.run([tool, "v", p2]).returncode
assert rc2 == 101, f"expected EXE_ERR_INVAL (101) for bad RBY1 magic, got {rc2}"

print("  PASS: Negative DEP0 mutation checks (leading '/' & bad RBY1 magic -> EXE_ERR_INVAL=101) passed!")
PYEOF

echo "=== ALL EXE1 DEP0 PROVENANCE & --embed-source (#91) TESTS PASSED ==="
