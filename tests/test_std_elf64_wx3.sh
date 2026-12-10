#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
KY="$ROOT/sapphire"
BOOT="$ROOT/bootstrap/sapphire"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_elf64_wx3.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import & Constant Assertions (selfhost == bootstrap) ==="
cat > "$TMP/imp.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/elf64_exe.asm" as elf_exe
assert elf.ELF64_WX_HEADER_SIZE == 232
assert elf.ELF64_WX3_HEADER_SIZE == 288
assert elf_exe.WX_HEADER_SIZE == 232
assert elf_exe.WX3_HEADER_SIZE == 288
EOF
for tgt in sysv_x64 aapcs64; do
    "$KY"   build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_sh_${tgt}.bin"
    "$BOOT" build --target "$tgt" "$TMP/imp.asm" -o "$TMP/imp_c_${tgt}.bin"
    cmp "$TMP/imp_sh_${tgt}.bin" "$TMP/imp_c_${tgt}.bin"
    test "$(wc -c < "$TMP/imp_sh_${tgt}.bin")" -eq 0
done
echo "PASS: 0-byte import & header size constants verified on sysv_x64 & aapcs64."

echo "=== 2. Build 3-Segment Strict W^X ELF64 Binaries (4 KiB default + 64 KiB override) ==="
cat > "$TMP/wx3_prog.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys

org 0x400000

ehdr:
    emit elf.elf64_wx3_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, ro_off=ro_start - ehdr, ro_vaddr=ro_start, ro_size=ro_end - ro_start, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)
ehdr_end:
assert ehdr_end - ehdr == elf.ELF64_WX3_HEADER_SIZE

_start:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1

        // 1. Read immutable .rodata constant (0x12345678)
        addr.near @a0, ro_magic
        t0:32 = mem32[a0]
        movi @t1:32, 0x12345678
        if t0:32 ~= t1:32 then
            a0 = 10
            goto .exit
        end

        // 2. Read initialized .data (0xAABBCCDD) and mutate .data + .bss
        addr.near @a0, rw_init_val
        t0:32 = mem32[a0]
        movi @t1:32, 0xAABBCCDD
        if t0:32 ~= t1:32 then
            a0 = 11
            goto .exit
        end
        movi @t1:32, 0x55667788
        mem32[a0] = t1:32
        addr.near @a1, rw_bss_val
        t0:32 = mem32[a1]
        if t0:32 ~= 0 then
            a0 = 12
            goto .exit
        end
        mem32[a1] = t1:32
        t0:32 = mem32[a1]
        if t0:32 ~= t1:32 then
            a0 = 13
            goto .exit
        end

        // 3. Read /proc/self/maps and print to stdout so harness verifies exact kernel VMA permissions!
        movi @a0, sys.AT_FDCWD
        addr.near @a1, ro_maps_path
        a2 = sys.O_RDONLY
        if_arch x86
            xor r10d, r10d
            sys_trap sys.SYS_OPENAT
        elseif_arch aarch64
            mov @a3, 0
            sys_trap sys.SYS_OPENAT
        end
        if r0 <s 0 then
            a0 = 14
            goto .exit
        end
        a3 = r0
        a0 = a3
        addr.near @a1, rw_maps_buf
        movi @a2, 4096
        if_arch x86
            sys_trap sys.SYS_READ
        elseif_arch aarch64
            sys_trap sys.SYS_READ
        end
        if r0 <=s 0 then
            a0 = 15
            goto .exit
        end
        a2 = r0
        a0 = 1
        addr.near @a1, rw_maps_buf
        if_arch x86
            sys_trap sys.SYS_WRITE
        elseif_arch aarch64
            sys_trap sys.SYS_WRITE
        end
        a0 = 0
    .exit:
        if_arch x86
            sys_trap sys.SYS_EXIT_GROUP
        elseif_arch aarch64
            sys_trap sys.SYS_EXIT_GROUP
        end
    end

align 0x1000
text_end:
ro_start:
ro_magic:     dword 0x12345678
ro_maps_path: byte "/proc/self/maps", 0
align 0x1000
ro_end:
rw_start:
rw_init_val:  dword 0xAABBCCDD
file_end:
align 16
rw_bss_val:   fill 16, 0
rw_maps_buf:  fill 4096, 0
mem_end:
EOF

cat > "$TMP/wx3_64k.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
org 0x400000
ehdr:
    emit elf.elf64_wx3_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, ro_off=ro_start - ehdr, ro_vaddr=ro_start, ro_size=ro_end - ro_start, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start, page_align=0x10000)
_start:
    nop
align 0x10000
text_end:
ro_start:
    dword 0xdeadbeef
align 0x10000
ro_end:
rw_start:
    dword 1
file_end:
    fill 64, 0
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
    "$KY"   build --target "$tgt" "$TMP/wx3_prog.asm" -o "$TMP/wx3_${tgt}_sh"
    "$BOOT" build --target "$tgt" "$TMP/wx3_prog.asm" -o "$TMP/wx3_${tgt}_c"
    cmp "$TMP/wx3_${tgt}_sh" "$TMP/wx3_${tgt}_c"
    chmod +x "$TMP/wx3_${tgt}_sh"
    "$KY"   build --target "$tgt" "$TMP/wx3_64k.asm" -o "$TMP/wx3_64k_${tgt}"
done

echo "=== 3. Structural ELF64 Program Header Oracle ==="
python3 - "$TMP" <<'PYEOF'
import os, struct, sys
tmp = sys.argv[1]

def check_elf(path, exp_machine, exp_align):
    d = open(path, "rb").read()
    assert len(d) >= 288
    mag, cls, data, ver, osabi = struct.unpack_from("<4sBBBB", d, 0)
    assert mag == b"\x7fELF" and cls == 2 and data == 1 and ver == 1
    e_type, e_mach, e_ver, e_entry, e_phoff, e_shoff, e_flags, e_ehsz, e_phent, e_phnum = struct.unpack_from("<HHIQQQIHHH", d, 16)
    assert e_type == 2 and e_mach == exp_machine and e_phoff == 64 and e_ehsz == 64 and e_phent == 56 and e_phnum == 4
    phdrs = [struct.unpack_from("<IIQQQQQQ", d, 64 + i * 56) for i in range(4)]
    # PT_LOAD[0] RX, PT_LOAD[1] RO, PT_LOAD[2] RW, PT_GNU_STACK RW
    assert phdrs[0][0] == 1 and phdrs[0][1] == 5 and phdrs[0][2] == 0 and phdrs[0][7] == exp_align
    assert phdrs[1][0] == 1 and phdrs[1][1] == 4 and phdrs[1][5] == phdrs[1][6] and phdrs[1][7] == exp_align
    assert phdrs[2][0] == 1 and phdrs[2][1] == 6 and phdrs[2][5] <= phdrs[2][6] and phdrs[2][7] == exp_align
    assert phdrs[3][0] == 0x6474e551 and phdrs[3][1] == 6 and phdrs[3][7] == 16
    # Strict ascending non-overlapping page-aligned VAs
    assert phdrs[0][3] < phdrs[1][3] < phdrs[2][3]
    for p in phdrs[:3]:
        assert (p[2] % exp_align) == (p[3] % exp_align)
    assert phdrs[0][3] <= e_entry < phdrs[0][3] + phdrs[0][6]

check_elf(os.path.join(tmp, "wx3_sysv_x64_sh"), 62, 0x1000)
check_elf(os.path.join(tmp, "wx3_aapcs64_sh"), 183, 0x1000)
check_elf(os.path.join(tmp, "wx3_64k_sysv_x64"), 62, 0x10000)
check_elf(os.path.join(tmp, "wx3_64k_aapcs64"), 183, 0x10000)
print("PASS: ELF64 Ehdr + 4 Phdrs (RX/RO/RW/PT_GNU_STACK) verified for 4 KiB & 64 KiB on x86_64 & AArch64.")
PYEOF

echo "=== 4. Live Kernel W^X VMA Permission Verification ==="
if [ "$HOST_ARCH" = "x86_64" ]; then
    MAPS="$("$TMP/wx3_sysv_x64_sh")"
elif [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    MAPS="$("$TMP/wx3_aapcs64_sh")"
else
    echo "FAIL: unsupported host arch $HOST_ARCH"
    exit 1
fi
printf '%s\n' "$MAPS" | grep -qE '^0*400000-0*401000 r-xp '
printf '%s\n' "$MAPS" | grep -qE '^0*401000-0*402000 r--p '
printf '%s\n' "$MAPS" | grep -qE '^0*402000-0*40[34]000 rw-p '
printf '%s\n' "$MAPS" | grep -qE ' rw-p .*\[stack\]'
echo "PASS: Live Linux kernel mapped RX=r-xp (0x400000), RO=r--p (0x401000), RW=rw-p (0x402000), and NX [stack]=rw-p!"

echo "=== 5. Dual-Arch std/elf64_exe.asm start_main(entry_fn) Verification (#81) ==="
cat > "$TMP/start_main_prog.asm" <<'EOF'
import "std/elf64_exe.asm" as elf_exe

org 0x400000

emit elf_exe.wx(entry=elf_exe._start, text_end=text_end, mem_end=mem_end)
emit elf_exe.start_main(entry_fn=main_fn)

align 16
main_fn:
	do
		let argc @ abi.arg0, argv @ abi.arg1, envp @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0

		frame save abi.lr, align 16
			// Expect argc >= 1 (invoked with 2 extra args -> argc == 3)
			if argc <u 1 then
				r0 = 10
				goto .done
			end
			if argc ~= 3 then
				r0 = 11
				goto .done
			end
			if argv == 0 then
				r0 = 12
				goto .done
			end
			t0 = mem64[argv]
			if t0 == 0 then
				r0 = 13
				goto .done
			end
			t1 = mem8[t0]
			if t1 == 0 then
				r0 = 14
				goto .done
			end
			// argv[argc] must be NULL
			t0 = mem64[argv + argc * 8]
			if t0 ~= 0 then
				r0 = 15
				goto .done
			end
			if envp == 0 then
				r0 = 16
				goto .done
			end
			r0 = 42
			.done:
		end
		ret
	end

align 0x1000
text_end:
mem_end:
EOF

for tgt in sysv_x64 aapcs64; do
    "$KY"   build --target "$tgt" "$TMP/start_main_prog.asm" -o "$TMP/start_main_${tgt}_sh"
    "$BOOT" build --target "$tgt" "$TMP/start_main_prog.asm" -o "$TMP/start_main_${tgt}_c"
    cmp "$TMP/start_main_${tgt}_sh" "$TMP/start_main_${tgt}_c"
    chmod +x "$TMP/start_main_${tgt}_sh"
done

set +e
run_x64 "$TMP/start_main_sysv_x64_sh" arg1 arg2
rc_x64=$?
run_a64 "$TMP/start_main_aapcs64_sh" arg1 arg2
rc_a64=$?
set -e

if [ "$rc_x64" -ne 42 ]; then
    echo "FAIL: start_main sysv_x64 exited with $rc_x64 (expected 42)"
    exit 1
fi
if [ "$rc_a64" -ne 42 ]; then
    echo "FAIL: start_main aapcs64 exited with $rc_a64 (expected 42)"
    exit 1
fi
echo "PASS: elf64_exe.start_main(main_fn) verified on both sysv_x64 (rc=42) and aapcs64 (rc=42)!"
echo "=== ALL STD/ABI/ELF64 WX3 (#31) & START_MAIN (#81) TESTS PASSED ==="
