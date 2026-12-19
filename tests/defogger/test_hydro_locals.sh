#!/usr/bin/env bash
# tests/defogger/test_hydro_locals.sh — Targeted tests for DFGR table 15 (DFG_TBL_HYDRO_LOCALS)
# Verifies:
#   1. Contract proofs for tools/defogger/provenance/sidecar.asm on sysv_x64 and aapcs64
#   2. Synthetic DFGR v1 sidecar with table 15 (40-byte entries) + legacy sidecar without table 15
#      + malformed table 15 rejections on BOTH x86-64 (native) and AArch64 (qemu-aarch64)
#   3. Defogger CLI `locals` and `info locals` commands (with and without table 15)
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/hydro_locals_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== 1. Contract check on sidecar.asm (sysv_x64 + aapcs64) ==="
cat > "$SCRATCH/chk_sidecar.asm" <<'EOF'
import "defogger/provenance/sidecar.asm" as sidecar
emit sidecar.text
EOF
nice -n 10 "$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$SCRATCH/chk_sidecar.asm" >/dev/null
echo "PASS: sidecar.asm contracts PROVEN on sysv_x64 and aapcs64"

echo "=== 2. Generate synthetic DFGR v1 sidecars (with table 15, legacy, malformed) ==="
python3 - "$SCRATCH" <<'PY'
import os, struct, sys

out_dir = sys.argv[1]

DFG_MAGIC = 0x52474644
DFG_VERSION = 1
DFG_HDR_SIZE = 80
DFG_DIR_SIZE = 32
DFG_NONE = 0xFFFFFFFF
DFG_FLG_HAS_HYDRO_LOCALS = 64

def build_sidecar(include_locals=True, bad_esz=False, bad_sz=False):
    # String table: NUL-prefixed and NUL-terminated
    sbuf = bytearray(b"\x00")
    def add_str(s):
        off = len(sbuf)
        sbuf.extend(s.encode("utf-8") + b"\x00")
        return off

    s_file = add_str("demo.hydro")
    s_mod = add_str("demo")
    s_reg = add_str("text")
    s_compute = add_str("compute")
    s_q_compute = add_str("demo.compute")
    s_helper = add_str("helper")
    s_q_helper = add_str("demo.helper")
    s_arg_x = add_str("arg_x")
    s_acc = add_str("acc")
    s_tmp = add_str("tmp")
    s_n = add_str("n")
    s_i64 = add_str("i64")
    s_u32 = add_str("u32")
    s_u64 = add_str("u64")

    # Table 2: FILES (48 bytes each)
    files_tbl = struct.pack("<IIII", s_file, s_file, s_mod, 128) + (b"\x00" * 32)
    assert len(files_tbl) == 48

    # Table 3: REGIONS (40 bytes each)
    regions_tbl = struct.pack("<IIIIIIIIII", s_reg, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    assert len(regions_tbl) == 40

    # Table 4: EXPANSIONS (32 bytes each) — root node exp[0].parent == 0
    exps_tbl = struct.pack("<IHHIIIHHQ", 0, 0, 0, 0, 1, 0, 0, 0, 0)
    assert len(exps_tbl) == 32

    # Table 5: RANGES (56 bytes each) — covers [0, 32)
    ranges_tbl = struct.pack(
        "<QQIIIIHHIIIIBBH",
        0x400000, 0, 32, 0, 0, 10, 1, 1, 0, 0, 0, 0, 1, 64, 0,
    )
    assert len(ranges_tbl) == 56

    # Table 7: SYMBOLS (56 bytes each)
    sym0 = struct.pack("<QQIIIIIIIBBHII",
        0x400000, 16, s_compute, s_q_compute, 0, 0, 0, 0, 10, 0, 0, 0, DFG_NONE, DFG_NONE)
    sym1 = struct.pack("<QQIIIIIIIBBHII",
        0x400010, 16, s_helper, s_q_helper, 0, 0, 0, 0, 20, 0, 0, 0, DFG_NONE, DFG_NONE)
    syms_tbl = sym0 + sym1
    assert len(syms_tbl) == 112

    # Table 15: HYDRO_LOCALS (40 bytes each)
    #   +0x00 u32 sym_id
    #   +0x04 u32 name_str
    #   +0x08 u32 type_str
    #   +0x0C u32 file_id
    #   +0x10 u32 decl_line
    #   +0x14 u16 loc_kind (0=stack, 1=abi_reg, 2=arg_reg)
    #   +0x16 u16 reg_or_slot
    #   +0x18 i64 frame_off
    #   +0x20 u32 byte_size
    #   +0x24 u32 flags (1=param, 2=mut, 4=promoted)
    loc0 = struct.pack("<IIIIIHHqII", 0, s_arg_x, s_i64, 0, 10, 2, 0, 0, 8, 1)
    loc1 = struct.pack("<IIIIIHHqII", 0, s_acc,   s_i64, 0, 11, 1, 2, 0, 8, 2 | 4)
    loc2 = struct.pack("<IIIIIHHqII", 0, s_tmp,   s_u32, 0, 12, 0, 0, 16, 4, 0)
    loc3 = struct.pack("<IIIIIHHqII", 1, s_n,     s_u64, 0, 20, 0, 0, -8, 8, 1)
    hlocs_tbl = loc0 + loc1 + loc2 + loc3
    assert len(hlocs_tbl) == 160

    tables = [
        (1, bytes(sbuf), 0, 0),
        (2, files_tbl, 1, 48),
        (3, regions_tbl, 1, 40),
        (4, exps_tbl, 1, 32),
        (5, ranges_tbl, 1, 56),
        (7, syms_tbl, 2, 56),
    ]
    flags = 0
    if include_locals:
        flags |= DFG_FLG_HAS_HYDRO_LOCALS
        esz = 32 if bad_esz else 40
        payload = hlocs_tbl[:-8] if bad_sz else hlocs_tbl
        tables.append((15, payload, 4, esz))

    dir_off = DFG_HDR_SIZE
    cur_off = dir_off + len(tables) * DFG_DIR_SIZE
    dir_entries = bytearray()
    payloads = bytearray()
    for kind, data, cnt, esz in tables:
        # Align each payload to 8 bytes
        pad = (8 - (cur_off % 8)) % 8
        if pad:
            payloads.extend(b"\x00" * pad)
            cur_off += pad
        dir_entries.extend(struct.pack("<IIQQII", kind, 0, cur_off, len(data), cnt, esz))
        payloads.extend(data)
        cur_off += len(data)

    total_size = cur_off
    hdr = struct.pack(
        "<IHHIIBBBBIQQQ",
        DFG_MAGIC, DFG_VERSION, DFG_HDR_SIZE, flags, len(tables),
        1, 64, 1, 0, 0,
        0x400000, 32, total_size,
    ) + (b"\x00" * 32)
    assert len(hdr) == DFG_HDR_SIZE
    return hdr + bytes(dir_entries) + bytes(payloads)

with open(os.path.join(out_dir, "with_locals.defogger"), "wb") as f:
    f.write(build_sidecar(include_locals=True))
with open(os.path.join(out_dir, "legacy.defogger"), "wb") as f:
    f.write(build_sidecar(include_locals=False))
with open(os.path.join(out_dir, "bad_esz.defogger"), "wb") as f:
    f.write(build_sidecar(include_locals=True, bad_esz=True))
with open(os.path.join(out_dir, "bad_sz.defogger"), "wb") as f:
    f.write(build_sidecar(include_locals=True, bad_sz=True))
PY
echo "PASS: synthetic .defogger fixtures generated"

echo "=== 3. Build & run portable reader driver on x86-64 (native) and AArch64 (qemu-aarch64) ==="
cat > "$SCRATCH/driver.asm" <<'EOF'
org 0x400000

import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/os/fs.asm" as osfs
import "defogger/provenance/sidecar.asm" as sidecar

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

align 16
_start:
	if_arch aarch64
		ldr x0, [sp]
		add x1, sp, 8
		bl run_tests
		mov x8, lsys.SYS_EXIT_GROUP
		svc 0
		brk 0
	elseif_arch x86_64
		mov rdi, qword [rsp]
		lea rsi, [rsp + 8]
		and rsp, -16
		call run_tests
		mov rdi, rax
		mov eax, lsys.SYS_EXIT_GROUP
		syscall
		ud2
	end

contract run_tests
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 512
	stack_net 0
end

run_tests:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let s_argv @ abi.s0, s_view @ abi.s1, s_buf @ abi.s2, s_loc @ abi.s3
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(first_idx: u64), align 16
			if a0 <u 5 then
				res = 1
				goto .rt_done
			end
			s_argv := a1
			addr.near @s_view, g_view
			addr.near @s_buf, g_buf

			// 1. Load & parse with_locals.defogger (argv[1])
			a0 = mem64[s_argv + 8]
			a1 := s_buf
			a2 = 4096
			invoke osfs.read_file_buf
			if res <s 80 then
				res = 2
				goto .rt_done
			end
			a2 := res
			a0 := s_view
			a1 := s_buf
			invoke sidecar.parse
			if res ~= sidecar.DFG_OK then
				res = 3
				goto .rt_done
			end

			// Verify header flag and hydro_locals_cnt == 4
			t0 = mem32[s_view + sidecar.DefoggerView.flags]
			t0 &= sidecar.DFG_FLG_HAS_HYDRO_LOCALS
			if t0 == 0 then
				res = 4
				goto .rt_done
			end
			t0 = mem64[s_view + sidecar.DefoggerView.hydro_locals_cnt]
			if t0 ~= 4 then
				res = 5
				goto .rt_done
			end

			// Query sym_id == 0 -> count == 3, first_idx == 0
			a0 := s_view
			a1 = 0
			addr_stack @a2, frame.first_idx
			invoke sidecar.hydro_locals_for_sym
			if res ~= 3 then
				res = 6
				goto .rt_done
			end
			t0 = mem64[stack + frame.first_idx]
			if t0 ~= 0 then
				res = 7
				goto .rt_done
			end

			// Check entry 0 (arg_x: i64 @ abi.arg0, line 10, size 8, PARAM)
			a0 := s_view
			a1 = 0
			invoke sidecar.hydro_local_at
			if res == 0 then
				res = 8
				goto .rt_done
			end
			s_loc := res
			t0 = mem16[s_loc + sidecar.HLOC_LOC_KIND]
			if t0 ~= sidecar.HLOC_KIND_ARG_REG then
				res = 9
				goto .rt_done
			end
			t0 = mem32[s_loc + sidecar.HLOC_DECL_LINE]
			if t0 ~= 10 then
				res = 10
				goto .rt_done
			end
			t0 = mem32[s_loc + sidecar.HLOC_FLAGS]
			if t0 ~= sidecar.HLOC_FLG_PARAM then
				res = 11
				goto .rt_done
			end
			a0 := s_view
			a1 = mem32[s_loc + sidecar.HLOC_NAME_STR]
			invoke sidecar.get_string
			if res == 0 then
				res = 12
				goto .rt_done
			end
			t0 = mem8[res]
			if t0 ~= 97 then        // 'a' of "arg_x"
				res = 13
				goto .rt_done
			end

			// Check entry 1 (acc @ abi.s2, line 11, MUT|PROMOTED)
			a0 := s_view
			a1 = 1
			invoke sidecar.hydro_local_at
			s_loc := res
			t0 = mem16[s_loc + sidecar.HLOC_LOC_KIND]
			if t0 ~= sidecar.HLOC_KIND_ABI_REG then
				res = 14
				goto .rt_done
			end
			t0 = mem16[s_loc + sidecar.HLOC_REG_OR_SLOT]
			if t0 ~= 2 then
				res = 15
				goto .rt_done
			end
			t0 = mem32[s_loc + sidecar.HLOC_FLAGS]
			if t0 ~= 6 then
				res = 16
				goto .rt_done
			end

			// Check entry 2 (tmp @ [sp+16], line 12, size 4)
			a0 := s_view
			a1 = 2
			invoke sidecar.hydro_local_at
			s_loc := res
			t0 = mem16[s_loc + sidecar.HLOC_LOC_KIND]
			if t0 ~= sidecar.HLOC_KIND_STACK then
				res = 17
				goto .rt_done
			end
			t0 = mem64[s_loc + sidecar.HLOC_FRAME_OFF]
			if t0 ~= 16 then
				res = 18
				goto .rt_done
			end
			t0 = mem32[s_loc + sidecar.HLOC_BYTE_SIZE]
			if t0 ~= 4 then
				res = 19
				goto .rt_done
			end

			// Query sym_id == 1 -> count == 1, first_idx == 3, frame_off == -8
			a0 := s_view
			a1 = 1
			addr_stack @a2, frame.first_idx
			invoke sidecar.hydro_locals_for_sym
			if res ~= 1 then
				res = 20
				goto .rt_done
			end
			t0 = mem64[stack + frame.first_idx]
			if t0 ~= 3 then
				res = 21
				goto .rt_done
			end
			a0 := s_view
			a1 = 3
			invoke sidecar.hydro_local_at
			s_loc := res
			t0 = mem64[s_loc + sidecar.HLOC_FRAME_OFF]
			t1 = 0
			t1 -= 8
			if t0 ~= t1 then
				res = 22
				goto .rt_done
			end

			// Query missing sym_id == 99 -> count == 0, first_idx == DFG_NONE
			a0 := s_view
			a1 = 99
			addr_stack @a2, frame.first_idx
			invoke sidecar.hydro_locals_for_sym
			if res ~= 0 then
				res = 23
				goto .rt_done
			end
			t0 = mem64[stack + frame.first_idx]
			t1 = 1
			t1 <<= 32
			t1 -= 1
			if t0 ~= t1 then
				res = 24
				goto .rt_done
			end

			// OOB hydro_local_at(4) -> 0
			a0 := s_view
			a1 = 4
			invoke sidecar.hydro_local_at
			if res ~= 0 then
				res = 25
				goto .rt_done
			end

			// 2. Legacy sidecar without table 15 (argv[2])
			a0 = mem64[s_argv + 16]
			a1 := s_buf
			a2 = 4096
			invoke osfs.read_file_buf
			if res <s 80 then
				res = 26
				goto .rt_done
			end
			a2 := res
			a0 := s_view
			a1 := s_buf
			invoke sidecar.parse
			if res ~= sidecar.DFG_OK then
				res = 27
				goto .rt_done
			end
			t0 = mem64[s_view + sidecar.DefoggerView.hydro_locals_ptr]
			if t0 ~= 0 then
				res = 28
				goto .rt_done
			end
			t0 = mem64[s_view + sidecar.DefoggerView.hydro_locals_cnt]
			if t0 ~= 0 then
				res = 29
				goto .rt_done
			end
			a0 := s_view
			a1 = 0
			addr_stack @a2, frame.first_idx
			invoke sidecar.hydro_locals_for_sym
			if res ~= 0 then
				res = 30
				goto .rt_done
			end

			// 3. Malformed table 15: bad entry_size (argv[3]) -> DFG_ERR_DIR
			a0 = mem64[s_argv + 24]
			a1 := s_buf
			a2 = 4096
			invoke osfs.read_file_buf
			a2 := res
			a0 := s_view
			a1 := s_buf
			invoke sidecar.parse
			if res ~= sidecar.DFG_ERR_DIR then
				res = 31
				goto .rt_done
			end

			// 4. Malformed table 15: size != count * 40 (argv[4]) -> DFG_ERR_DIR
			a0 = mem64[s_argv + 32]
			a1 := s_buf
			a2 = 4096
			invoke osfs.read_file_buf
			a2 := res
			a0 := s_view
			a1 := s_buf
			invoke sidecar.parse
			if res ~= sidecar.DFG_ERR_DIR then
				res = 32
				goto .rt_done
			end

			res = 0
.rt_done:
		end
		ret
	end

emit osfs.text
emit sidecar.text

align 4096
text_end:
rw_start:
	qword 0
align 8
g_view:
	fill sidecar.DefoggerView.SIZE, 0
align 8
g_buf:
	fill 4096, 0
file_end:
bss_end:
EOF

nice -n 10 "$SAPPHIRE" build --target sysv_x64 "$SCRATCH/driver.asm" -o "$SCRATCH/driver_x64"
chmod +x "$SCRATCH/driver_x64"
nice -n 10 "$SCRATCH/driver_x64" \
	"$SCRATCH/with_locals.defogger" \
	"$SCRATCH/legacy.defogger" \
	"$SCRATCH/bad_esz.defogger" \
	"$SCRATCH/bad_sz.defogger"
echo "PASS: x86-64 native driver verified table 15, legacy sidecar, and malformed rejections"

nice -n 10 "$SAPPHIRE" build --target aapcs64 "$SCRATCH/driver.asm" -o "$SCRATCH/driver_a64"
chmod +x "$SCRATCH/driver_a64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	nice -n 10 qemu-aarch64 "$SCRATCH/driver_a64" \
		"$SCRATCH/with_locals.defogger" \
		"$SCRATCH/legacy.defogger" \
		"$SCRATCH/bad_esz.defogger" \
		"$SCRATCH/bad_sz.defogger"
	echo "PASS: AArch64 (qemu-aarch64) driver verified table 15, legacy sidecar, and malformed rejections"
else
	echo "SKIP: qemu-aarch64 not installed (AArch64 binary assembled cleanly)"
fi

echo "=== 4. Defogger CLI 'locals' and 'info locals' commands ==="
if [ ! -x "$DEFOGGER" ]; then
	nice -n 10 "$SAPPHIRE" build --target sysv_x64 "$ROOT/tools/defogger/linux_live.asm" -o "$SCRATCH/defogger"
	chmod +x "$SCRATCH/defogger"
	DEFOGGER="$SCRATCH/defogger"
fi

OUT_COMP="$(nice -n 10 "$DEFOGGER" -g "$SCRATCH/with_locals.defogger" -e "locals demo.compute" -e "quit")"
kdb_assert_grep "$OUT_COMP" "locals demo.compute (3):" "locals header" -F
kdb_assert_grep "$OUT_COMP" "arg_x: i64 [param] @ abi.arg0 (demo.hydro:10)" "arg_x local" -F
kdb_assert_grep "$OUT_COMP" "acc: i64 [mut] [promoted] @ abi.s2 (demo.hydro:11)" "acc local" -F
kdb_assert_grep "$OUT_COMP" "tmp: u32 @ [sp+16] (demo.hydro:12)" "tmp local" -F

OUT_HELP="$(nice -n 10 "$DEFOGGER" -g "$SCRATCH/with_locals.defogger" -e "info locals demo.helper" -e "quit")"
kdb_assert_grep "$OUT_HELP" "locals demo.helper (1):" "info locals header" -F
kdb_assert_grep "$OUT_HELP" "n: u64 [param] @ [sp-8] (demo.hydro:20)" "n local" -F

OUT_LEG="$(nice -n 10 "$DEFOGGER" -g "$SCRATCH/legacy.defogger" -e "locals demo.compute" -e "quit")"
kdb_assert_grep "$OUT_LEG" "no hydro locals in provenance" "legacy sidecar message" -F

echo "PASS: Defogger CLI locals / info locals verified"
echo "[PASS] ALL HYDRO LOCALS PROVENANCE TESTS PASSED"
