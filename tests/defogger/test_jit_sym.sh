#!/usr/bin/env bash
# tests/defogger/test_jit_sym.sh — Verify Linux perf JIT symbol map (`jit-sym` / `perf-map`) & `disasm` alias
source "$(cd "$(dirname "$0")" && pwd)/common.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
DEFOGGER_LIVE="${DEFOGGER:-$ROOT/defogger}"
SCRATCH="$ROOT/build/defogger/test_jit_sym_$$"
TARGET_PID=""

cleanup() {
    if [ -n "$TARGET_PID" ]; then
        rm -f "/tmp/perf-${TARGET_PID}.map"
    fi
    rm -rf "$SCRATCH"
}
trap cleanup EXIT
mkdir -p "$SCRATCH"

if [ ! -x "$DEFOGGER_LIVE" ] || [ ! -x "$ROOT/defogger" ]; then
    make -C "$ROOT" defogger
fi

# 1. Build tiny live JIT test program (mmap RW -> write `mov eax, 0x1337; ret` -> mprotect RX -> write /tmp/perf-<pid>.map -> int3 -> call)
cat >"$SCRATCH/jit_target.asm" <<'ASM'
bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/fmt.hydro" as fmt

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

_start:
	and rsp, -16
	sub rsp, 256
	// 1. mmap_anon(4096, PROT_READ | PROT_WRITE)
	mov edi, 4096
	mov esi, sys.PROT_READ | sys.PROT_WRITE
	call linux.mmap_anon
	test rax, rax
	js .fail
	mov r12, rax                    // jit_addr

	// 2. Write x86-64 code: mov eax, 0x1337 (b8 37 13 00 00); ret (c3)
	mov byte [r12 + 0], 0xb8
	mov byte [r12 + 1], 0x37
	mov byte [r12 + 2], 0x13
	mov byte [r12 + 3], 0x00
	mov byte [r12 + 4], 0x00
	mov byte [r12 + 5], 0xc3

	// 3. Seal RX: mprotect(jit_addr, 4096, PROT_READ | PROT_EXEC)
	mov rdi, r12
	mov esi, 4096
	mov edx, sys.PROT_READ | sys.PROT_EXEC
	call linux.mprotect
	test rax, rax
	js .fail

	// 4. Build path "/tmp/perf-<pid>.map" at [rsp+0..63]
	call linux.getpid
	mov r13, rax                    // pid
	mov byte [rsp + 0], '/'
	mov byte [rsp + 1], 't'
	mov byte [rsp + 2], 'm'
	mov byte [rsp + 3], 'p'
	mov byte [rsp + 4], '/'
	mov byte [rsp + 5], 'p'
	mov byte [rsp + 6], 'e'
	mov byte [rsp + 7], 'r'
	mov byte [rsp + 8], 'f'
	mov byte [rsp + 9], '-'
	lea rdi, [rsp + 10]
	mov esi, 24
	mov rdx, r13
	call fmt.u64_dec
	lea r8, [rsp + 10 + rax]
	mov byte [r8 + 0], '.'
	mov byte [r8 + 1], 'm'
	mov byte [r8 + 2], 'a'
	mov byte [r8 + 3], 'p'
	mov byte [r8 + 4], 0

	// 5. Build content "<hex_addr> 6 jit_magic_fn\n" at [rsp+64..191]
	lea rdi, [rsp + 64]
	mov esi, 32
	mov rdx, r12
	call fmt.u64_hex
	lea r8, [rsp + 64 + rax]
	mov byte [r8 + 0], ' '
	mov byte [r8 + 1], '6'
	mov byte [r8 + 2], ' '
	mov byte [r8 + 3], 'j'
	mov byte [r8 + 4], 'i'
	mov byte [r8 + 5], 't'
	mov byte [r8 + 6], '_'
	mov byte [r8 + 7], 'm'
	mov byte [r8 + 8], 'a'
	mov byte [r8 + 9], 'g'
	mov byte [r8 + 10], 'i'
	mov byte [r8 + 11], 'c'
	mov byte [r8 + 12], '_'
	mov byte [r8 + 13], 'f'
	mov byte [r8 + 14], 'n'
	mov byte [r8 + 15], 10
	lea r14, [rax + 16]             // content_len

	// 6. Open & write /tmp/perf-<pid>.map
	mov rdi, sys.AT_FDCWD
	lea rsi, [rsp + 0]
	mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC
	mov ecx, 420
	call linux.openat
	test rax, rax
	js .fail
	mov r15, rax                    // fd
	mov rdi, r15
	lea rsi, [rsp + 64]
	mov rdx, r14
	call linux.write_all
	mov rdi, r15
	call linux.close

	// 7. Trap for debugger inspection, then call jit_magic_fn and exit 0
	int3
	call r12
	cmp eax, 0x1337
	jne .fail
	xor edi, edi
	call linux.exit

.fail:
	mov edi, 1
	call linux.exit

emit linux.text
emit fmt.text

align 4096
text_end:
rw_start:
	qword 0
file_end:
bss_end:
ASM

"$SAPPHIRE" build --target sysv_x64 "$SCRATCH/jit_target.asm" -o "$SCRATCH/jit_target"
chmod +x "$SCRATCH/jit_target"

# 2. Test explicit perf-map file with comments, blank lines, CRLF, leading/trailing spaces, and 0x/0X prefixes
cat >"$SCRATCH/explicit.map" <<'EOF'
# Leading comment line
   # Indented comment line

  0x00401000 0x20 jit_alpha_fn   
0X00402000 10 mod.jit_beta_fn
403000 0X8 jit_gamma_fn
malformed_line_only_one_token
zzzz 10 bad_hex_start
404000 zzz bad_hex_size
EOF

# 3. Live test: launch jit_target, continue to int3, auto-discover /tmp/perf-<pid>.map via `jit-sym`,
#    disassemble via `disasm jit_magic_fn 2` and `disas jit_magic_fn 2`, then append explicit map via `perf-map`.
OUT="$("$DEFOGGER_LIVE" \
    -e "run $SCRATCH/jit_target" \
    -e "handle 5 nopass" \
    -e "continue" \
    -e "jit-sym" \
    -e "sym jit_magic_fn" \
    -e "disasm jit_magic_fn 2" \
    -e "disas jit_magic_fn 2" \
    -e "perf-map $SCRATCH/explicit.map" \
    -e "sym jit_magic_fn" \
    -e "sym jit_alpha_fn" \
    -e "sym jit_beta_fn" \
    -e "sym jit_gamma_fn" \
    -e "continue" \
    -e "quit" 2>&1)"

# Extract launched PID to clean up /tmp/perf-<pid>.map
TARGET_PID="$(printf '%s\n' "$OUT" | sed -n 's/^launched pid \([0-9][0-9]*\).*/\1/p' | head -n 1)"
if [ -n "$TARGET_PID" ]; then
    rm -f "/tmp/perf-${TARGET_PID}.map"
fi

JIT_ADDR="$(printf '%s\n' "$OUT" | sed -n 's/^\(0x[0-9a-f][0-9a-f]*\) jit_magic_fn$/\1/p' | head -n 1)"
if [ -z "$JIT_ADDR" ]; then
    echo "FAIL: could not extract jit_magic_fn address" >&2
    printf '%s\n' "$OUT" >&2
    exit 1
fi

kdb_assert_grep "$OUT" "loaded 1 JIT symbols from /tmp/perf-${TARGET_PID}\.map" "auto-discovered perf-<pid>.map"
kdb_assert_grep "$OUT" "jit_magic_fn:" "disasm/disas symbol header"
kdb_assert_grep "$OUT" "${JIT_ADDR}: mov eax, 0x1337" "disassembled JIT address + mov eax, 0x1337"
kdb_assert_grep "$OUT" "ret" "disassembled ret"
kdb_assert_grep "$OUT" "loaded 3 JIT symbols from $SCRATCH/explicit\.map" "explicit perf-map load"
kdb_assert_grep "$OUT" "0x0000000000401000 jit_alpha_fn" "explicit 0x symbol resolved"
kdb_assert_grep "$OUT" "0x0000000000402000 jit_beta_fn" "explicit 0X bare suffix symbol resolved"
kdb_assert_grep "$OUT" "0x0000000000403000 jit_gamma_fn" "explicit plain hex symbol resolved"
kdb_assert_grep "$OUT" "exited with code 0" "jit_magic_fn executed and returned 0x1337"

# 4. Verify `jit-sym` without an attached target prints a clear error
NO_TGT_OUT="$("$DEFOGGER_LIVE" -e "jit-sym" -e "quit" 2>&1)"
kdb_assert_grep "$NO_TGT_OUT" "error: no stopped target" "jit-sym without target error"

echo "[PASS] test_jit_sym: auto /tmp/perf-<pid>.map, disasm/disas, explicit perf-map, and coexistence verified"
