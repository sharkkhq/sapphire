#!/usr/bin/env bash
# tests/test_defogger_ct.sh — Defogger Side-Channel (3-Secret PC+MemAddr CT),
# Stack/Scratch Secret-Residue Scrubbing, Runtime Contract Verification & Hardware PMU Suite
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GROUP="${1:-all}"
case "$GROUP" in
	all|ct-1|ct-2|ct-3|ct-4) ;;
	*) echo "Unknown CT group: $GROUP" >&2; exit 2 ;;
esac
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
DEFOGGER="${DEFOGGER:-$ROOT/defogger}"
# Trace files can exceed the free space on a tmpfs. Honor the runner's
# scratch directory, including when /tmp/opencode already exists.
SCRATCH="$(mktemp -d "${TMPDIR:-/tmp/opencode}/test_defogger_ct.XXXXXX" 2>/dev/null || mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

if [ ! -x "$SAPPHIRE" ]; then
	echo "ERROR: sapphire binary not found at $SAPPHIRE" >&2
	exit 1
fi
if [ ! -x "$DEFOGGER" ]; then
	echo "ERROR: defogger binary not found at $DEFOGGER" >&2
	exit 1
fi

echo "=== [0/4] Building QEMU TCG plugin (libkdb_tcg.so), defogger-check, CT & Corphish harnesses ==="
"$SAPPHIRE" build --target sysv_x64 --emit obj "$ROOT/tools/defogger/adapters/qemu/plugin.asm" -o "$SCRATCH/libkdb_tcg.o"
ld -shared "$SCRATCH/libkdb_tcg.o" -o "$SCRATCH/libkdb_tcg.so"
"$SAPPHIRE" build --target sysv_x64 "$ROOT/tools/defogger/contract/check_driver.asm" -o "$SCRATCH/defogger-check"
chmod +x "$SCRATCH/defogger-check"

cat > "$SCRATCH/ct_harness.asm" <<'ASM'
// ct_harness.asm — Static ELF64 Constant-Time, Stack-Scrub, Contract & PMU Harness
org 0x400000

import "std/elf64_exe.asm" as exe
import "std/abi/linux.asm" as sys
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes.hydro" as aes
import "std/crypto/aes_gcm.hydro" as agcm
import "std/crypto/sm4.hydro" as sm4
import "std/crypto/camellia.hydro" as cam
import "std/crypto/kuznyechik.hydro" as kuz
import "std/crypto/twofish.hydro" as tfish
import "std/crypto/serpent.hydro" as serp
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/chacha20_poly1305.hydro" as cc20
import "std/crypto/xchacha20.hydro" as xcc20
import "std/crypto/salsa20.hydro" as salsa
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as b2s
import "std/crypto/sha256.hydro" as s256
import "std/crypto/sha512.hydro" as s512
import "std/crypto/pbkdf2.hydro" as pbkdf2
import "std/crypto/sss.hydro" as sss
import "std/crypto/fe25519.hydro" as fe
import "std/crypto/x25519.hydro" as x25519
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/curve448.hydro" as c448
import "std/crypto/secp256k1.hydro" as secp
import "std/crypto/p256.hydro" as p256
import "std/crypto/p384.hydro" as p384
import "std/crypto/p521.hydro" as p521
import "std/crypto/mlkem.hydro" as mlkem
import "std/crypto/scrypt.hydro" as scrypt
import "std/crypto/legacy/blowfish.hydro" as bfish
import "std/crypto/bcrypt.hydro" as bcrypt

emit exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// ---- Emitted crypto library regions ----
emit aes.rodata
emit agcm.rodata
emit sm4.rodata
emit cam.rodata
emit kuz.rodata
emit tfish.rodata
emit s512.rodata
emit ed25519.rodata
emit c448.rodata
emit secp.rodata
emit p256.rodata
emit p384.rodata
emit p521.rodata
emit scrypt.rodata
emit bfish.rodata
emit bcrypt.rodata

emit ct.text
emit aes.text
emit agcm.text
emit sm4.text
emit cam.text
emit kuz.text
emit tfish.text
emit serp.text
emit ascon.text
emit cc20.text
emit xcc20.text
emit salsa.text
emit sha3.text
emit b2s.text
emit s256.text
emit s512.text
emit pbkdf2.text
emit sss.text
emit fe.text
emit x25519.text
emit ed25519.text
emit c448.text
emit secp.text
emit p256.text
emit p384.text
emit p521.text
emit mlkem.text
emit scrypt.text
emit bfish.text
emit bcrypt.text

// ---- Read-only test secrets & fixed public inputs ----
align 16
// Secret A: all-zero (or 1 for ECC scalars)
ro_sec_a:
	fill 128, 0x00

// Secret B: all-FF (high Hamming weight)
ro_sec_b:
	fill 128, 0xFF

// Secret C: 16 unique non-zero high-entropy 64-bit words (byte 0 = 0x5E < 0xFF for ECC < n)
ro_sec_c:
	byte 0x5E, 0x37, 0x79, 0xB9, 0x7F, 0x4A, 0x7C, 0x15
	byte 0xD1, 0xB5, 0x4A, 0x32, 0xD1, 0x92, 0xED, 0x03
	byte 0xA0, 0x76, 0x1D, 0x64, 0x78, 0xBD, 0x64, 0x2F
	byte 0xE7, 0x03, 0x7E, 0xD1, 0xA0, 0xB4, 0x28, 0xDB
	byte 0x8E, 0xBC, 0x6A, 0xF0, 0x9C, 0x88, 0xC6, 0xE3
	byte 0x58, 0x99, 0x65, 0xCC, 0x75, 0x37, 0x4C, 0xC3
	byte 0x1D, 0x8E, 0x4E, 0x27, 0xC4, 0x7D, 0x12, 0x4F
	byte 0x3A, 0x6C, 0x9F, 0x21, 0xB4, 0xE8, 0x57, 0xC2
	byte 0x6B, 0x19, 0xD4, 0x83, 0xF2, 0x4E, 0xA7, 0x39
	byte 0xC5, 0x72, 0x1E, 0x9B, 0x48, 0xD6, 0x23, 0xAF
	byte 0x91, 0x3F, 0xE4, 0x5C, 0x87, 0x2A, 0xD9, 0x64
	byte 0x4D, 0xB8, 0x73, 0x16, 0xE9, 0x52, 0xCA, 0x3B
	byte 0x77, 0x2C, 0xF5, 0x8A, 0x13, 0x6E, 0xB9, 0x44
	byte 0xE2, 0x95, 0x38, 0x6F, 0xC4, 0x1B, 0x8E, 0x53
	byte 0x29, 0xD7, 0x4A, 0xB1, 0x76, 0xE3, 0x5C, 0x8F
	byte 0xB6, 0x41, 0x9E, 0x27, 0xD8, 0x63, 0xFA, 0x1C

// Fixed public nonce / salt / AAD / message / peer / ML-KEM keygen seed
ro_nonce:
	byte 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88
	byte 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x10
	byte 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98
	byte 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F, 0x1E

ro_aad:
	byte "DefoggerCT-AAD16"

ro_msg:
	byte "DefoggerCT-Message-32-Bytes-Test"

ro_x25519_u:
	byte 9
	fill 31, 0

ro_x448_u:
	byte 5
	fill 55, 0

ro_mlkem_kg_seed:
	byte 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08
	byte 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10
	byte 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18
	byte 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x20
	byte 0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28
	byte 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F, 0x30
	byte 0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38
	byte 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F, 0x40

// Valid extremal ECC scalars in [1, n-1]
// secp256k1: A = 1, B = n - 1
ro_secp_a:
	fill 31, 0x00
	byte 0x01
ro_secp_b:
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE
	byte 0xBA, 0xAE, 0xDC, 0xE6, 0xAF, 0x48, 0xA0, 0x3B
	byte 0xBF, 0xD2, 0x5E, 0x8C, 0xD0, 0x36, 0x41, 0x40

// P-256: A = 1, B = n - 1
ro_p256_a:
	fill 31, 0x00
	byte 0x01
ro_p256_b:
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17, 0x9E, 0x84
	byte 0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x50

// P-384: A = 1, B = n - 1
ro_p384_a:
	fill 47, 0x00
	byte 0x01
ro_p384_b:
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xC7, 0x63, 0x4D, 0x81, 0xF4, 0x37, 0x2D, 0xDF
	byte 0x58, 0x1A, 0x0D, 0xB2, 0x48, 0xB0, 0xA7, 0x7A
	byte 0xEC, 0xEC, 0x19, 0x6A, 0xCC, 0xC5, 0x29, 0x72

// P-521: A = 1, B = n - 1, C = 0x00 || 0x00 || ro_sec_c[0..64)
ro_p521_a:
	fill 65, 0x00
	byte 0x01
ro_p521_b:
	byte 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF
	byte 0xFF, 0xFA, 0x51, 0x86, 0x87, 0x83, 0xBF, 0x2F
	byte 0x96, 0x6B, 0x7F, 0xCC, 0x01, 0x48, 0xF7, 0x09
	byte 0xA5, 0xD0, 0x3B, 0xB5, 0xC9, 0xB8, 0x89, 0x9C
	byte 0x47, 0xAE, 0xBB, 0x6F, 0xB7, 0x1E, 0x91, 0x38
	byte 0x64, 0x08

ro_s_leak:
	byte "SCRUB_LEAK case=", 0
ro_s_cnt:
	byte " words=", 0
ro_s_nl:
	byte 10, 0
ro_s_scrub_ok:
	byte "SCRUB_ALL_OK", 10, 0

// ---- ROI marker functions (1-byte ret, exact symbols in --map) ----
align 16
_ct_roi_begin:
	ret

align 16
_ct_roi_end:
	ret

// ---- Helpers ----
// _memcpy(rdi=dst, rsi=src, rdx=len)
_memcpy:
	mov rcx, rdx
	rep movsb
	ret

// _select_sec(rdi=secret_idx 0|1|2) -> rax=ptr to 128B secret
_select_sec:
	cmp rdi, 0
	je .ss0
	cmp rdi, 1
	je .ss1
	lea rax, [rel ro_sec_c]
	ret
.ss0:
	lea rax, [rel ro_sec_a]
	ret
.ss1:
	lea rax, [rel ro_sec_b]
	ret

// _load_sec_to_key(rdi=secret_idx, rsi=len)
_load_sec_to_key:
	push rsi
	call _select_sec
	pop rdx
	mov rsi, rax
	lea rdi, [rel g_key]
	call _memcpy
	ret

// _clear_below_rsp(): zero [rsp - 4096, rsp) without touching return address
_clear_below_rsp:
	lea rdi, [rsp - 4096]
	xor eax, eax
	mov ecx, 512
	rep stosq
	ret

// _scan_below_rsp(rdi=secret_words_ptr, rsi=num_words, rdx=extra_ptr, rcx=extra_len) -> rax=leak_count
// Pure leaf function — ZERO stack pushes! Scans [rsp - 4096, rsp) and optional extra buffer.
_scan_below_rsp:
	xor eax, eax
	lea r8, [rsp - 4096]
	xor r9d, r9d
.sb_stack_loop:
	cmp r9, 4088
	ja .sb_extra
	mov r10, qword [r8 + r9]
	xor r11d, r11d
.sb_w_loop:
	cmp r11, rsi
	jae .sb_stack_next
	cmp r10, qword [rdi + r11 * 8]
	jne .sb_w_next
	inc rax
.sb_w_next:
	inc r11
	jmp .sb_w_loop
.sb_stack_next:
	inc r9
	jmp .sb_stack_loop

.sb_extra:
	test rdx, rdx
	jz .sb_done
	cmp rcx, 8
	jb .sb_done
	sub rcx, 8
	xor r9d, r9d
.sb_ex_loop:
	cmp r9, rcx
	ja .sb_done
	mov r10, qword [rdx + r9]
	xor r11d, r11d
.sb_ex_w:
	cmp r11, rsi
	jae .sb_ex_next
	cmp r10, qword [rdi + r11 * 8]
	jne .sb_ex_wn
	inc rax
.sb_ex_wn:
	inc r11
	jmp .sb_ex_w
.sb_ex_next:
	inc r9
	jmp .sb_ex_loop
.sb_done:
	ret

// _write_cstr(rdi=cstr)
_write_cstr:
	mov rsi, rdi
	xor edx, edx
.wc_len:
	cmp byte [rsi + rdx], 0
	je .wc_go
	inc rdx
	jmp .wc_len
.wc_go:
	mov edi, 1
	mov eax, sys.SYS_WRITE
	syscall
	ret

// _write_u64(rdi=val)
_write_u64:
	sub rsp, 32
	lea rsi, [rsp + 31]
	mov byte [rsi], 0
	mov rax, rdi
	mov ecx, 10
.wu_loop:
	xor edx, edx
	div rcx
	add dl, '0'
	dec rsi
	mov byte [rsi], dl
	test rax, rax
	jnz .wu_loop
	mov rdi, rsi
	call _write_cstr
	add rsp, 32
	ret

// _parse_u64(rdi=cstr) -> rax
_parse_u64:
	xor eax, eax
.pu_l:
	movzx ecx, byte [rdi]
	cmp cl, '0'
	jb .pu_d
	cmp cl, '9'
	ja .pu_d
	sub cl, '0'
	imul rax, rax, 10
	add rax, rcx
	inc rdi
	jmp .pu_l
.pu_d:
	ret

// _exit(rdi=code)
_exit:
	mov eax, sys.SYS_EXIT
	syscall

// ============================================================================
// _run_case_once(rdi=case_id 0..55, rsi=secret_idx 0|1|2, rdx=do_scrub_scan 0|1) -> rax=leaks
// ============================================================================
_run_case_once:
	push rbx
	push r12
	push r13
	push r14
	push r15
	mov r12, rdi		// case_id
	mov r13, rsi		// secret_idx
	mov r14, rdx		// do_scrub_scan
	xor r15d, r15d		// extra_ptr = 0
	xor ebx, ebx		// extra_len = 0

	// Dispatch by case_id (0..55)
	cmp r12, 0
	je .c0_ct_eq
	cmp r12, 1
	je .c1_ct_eq64
	cmp r12, 2
	je .c2_ct_lt64
	cmp r12, 3
	je .c3_ct_sel64
	cmp r12, 4
	je .c4_ct_cmov
	cmp r12, 5
	je .c5_aes_init128
	cmp r12, 6
	je .c6_aes_init256
	cmp r12, 7
	je .c7_aes_enc
	cmp r12, 8
	je .c8_aes_dec
	cmp r12, 9
	je .c9_aes_gcmsiv
	cmp r12, 10
	je .c10_aes_ocb3
	cmp r12, 11
	je .c11_agcm_seal
	cmp r12, 12
	je .c12_agcm_open
	cmp r12, 13
	je .c13_sm4_init
	cmp r12, 14
	je .c14_sm4_enc
	cmp r12, 15
	je .c15_sm4_dec
	cmp r12, 16
	je .c16_cam_init
	cmp r12, 17
	je .c17_cam_enc
	cmp r12, 18
	je .c18_cam_dec
	cmp r12, 19
	je .c19_kuz_init
	cmp r12, 20
	je .c20_kuz_enc
	cmp r12, 21
	je .c21_kuz_dec
	cmp r12, 22
	je .c22_tfish_init
	cmp r12, 23
	je .c23_tfish_enc
	cmp r12, 24
	je .c24_tfish_dec
	cmp r12, 25
	je .c25_serp_init
	cmp r12, 26
	je .c26_serp_enc
	cmp r12, 27
	je .c27_serp_dec
	cmp r12, 28
	je .c28_ascon_seal
	cmp r12, 29
	je .c29_ascon_open
	cmp r12, 30
	je .c30_cc20_seal
	cmp r12, 31
	je .c31_cc20_open
	cmp r12, 32
	je .c32_xcc20_seal
	cmp r12, 33
	je .c33_xcc20_open
	cmp r12, 34
	je .c34_salsa_seal
	cmp r12, 35
	je .c35_salsa_open
	cmp r12, 36
	je .c36_sha3_256
	cmp r12, 37
	je .c37_kmac256
	cmp r12, 38
	je .c38_b2s_mac
	cmp r12, 39
	je .c39_pbkdf2
	cmp r12, 40
	je .c40_sss_split
	cmp r12, 41
	je .c41_sss_combine
	cmp r12, 42
	je .c42_x25519
	cmp r12, 43
	je .c43_ed25519_pub
	cmp r12, 44
	je .c44_ed25519_sign
	cmp r12, 45
	je .c45_x448
	cmp r12, 46
	je .c46_ed448_sign
	cmp r12, 47
	je .c47_secp_pub
	cmp r12, 48
	je .c48_secp_schnorr
	cmp r12, 49
	je .c49_p256_pub
	cmp r12, 50
	je .c50_p384_pub
	cmp r12, 51
	je .c51_p521_pub
	cmp r12, 52
	je .c52_mlkem_encaps
	cmp r12, 53
	je .c53_mlkem_decaps
	cmp r12, 54
	je .c54_scrypt
	cmp r12, 55
	je .c55_bcrypt
	mov rdi, 99
	call _exit

// ---- 0: ct.eq ----
.c0_ct_eq:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rdi, [rel g_in]
	lea rsi, [rel ro_sec_a]
	mov edx, 32
	call _memcpy
	test r14, r14
	jz .c0_go
	call _clear_below_rsp
.c0_go:
	call _ct_roi_begin
	lea rdi, [rel g_key]
	lea rsi, [rel g_in]
	mov edx, 32
	call ct.eq
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 1: ct.eq_u64 ----
.c1_ct_eq64:
	test r14, r14
	jz .c1_go
	call _clear_below_rsp
.c1_go:
	mov rdi, r13
	call _select_sec
	mov rdi, qword [rax]
	mov rsi, qword [rel ro_sec_a]
	call _ct_roi_begin
	call ct.eq_u64
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 2: ct.lt_u64 ----
.c2_ct_lt64:
	test r14, r14
	jz .c2_go
	call _clear_below_rsp
.c2_go:
	mov rdi, r13
	call _select_sec
	mov rdi, qword [rax]
	mov rsi, 0x7FFFFFFFFFFFFFFF
	call _ct_roi_begin
	call ct.lt_u64
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 3: ct.select_u64 ----
.c3_ct_sel64:
	test r14, r14
	jz .c3_go
	call _clear_below_rsp
.c3_go:
	mov rdi, r13
	call _select_sec
	mov rsi, qword [rax]
	mov rdx, qword [rax + 8]
	xor edi, edi
	cmp r13, 1
	jne .c3_m0
	mov rdi, -1
.c3_m0:
	call _ct_roi_begin
	call ct.select_u64
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 4: ct.cmov ----
.c4_ct_cmov:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rdi, [rel g_out]
	lea rsi, [rel ro_sec_a]
	mov edx, 32
	call _memcpy
	test r14, r14
	jz .c4_go
	call _clear_below_rsp
.c4_go:
	mov rcx, r13
	and rcx, 1
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	mov edx, 32
	call ct.cmov
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 5: aes.init_128 ----
.c5_aes_init128:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	test r14, r14
	jz .c5_go
	call _clear_below_rsp
.c5_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_128
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 6: aes.init_256 ----
.c6_aes_init256:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	test r14, r14
	jz .c6_go
	call _clear_below_rsp
.c6_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_256
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 7: aes.encrypt_block ----
.c7_aes_enc:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_128
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c7_go
	call _clear_below_rsp
.c7_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call aes.encrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 8: aes.decrypt_block ----
.c8_aes_dec:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_128
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c8_go
	call _clear_below_rsp
.c8_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call aes.decrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 9: aes.gcm_siv_seal ----
.c9_aes_gcmsiv:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_128
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	lea rdi, [rel g_in + 16]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	lea rax, [rel g_params]
	lea rcx, [rel g_ctx]
	mov qword [rax + aes.AesAeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + aes.AesAeadParams.nonce], rcx
	mov qword [rax + aes.AesAeadParams.nonce_len], 12
	lea rcx, [rel ro_aad]
	mov qword [rax + aes.AesAeadParams.aad], rcx
	mov qword [rax + aes.AesAeadParams.aad_len], 16
	lea rcx, [rel g_in]
	mov qword [rax + aes.AesAeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + aes.AesAeadParams.dst], rcx
	mov qword [rax + aes.AesAeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + aes.AesAeadParams.tag], rcx
	mov qword [rax + aes.AesAeadParams.tag_len], 16
	test r14, r14
	jz .c9_go
	call _clear_below_rsp
.c9_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call aes.gcm_siv_seal
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 10: aes.ocb3_seal ----
.c10_aes_ocb3:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call aes.init_128
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	lea rdi, [rel g_in + 16]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	lea rax, [rel g_params]
	lea rcx, [rel g_ctx]
	mov qword [rax + aes.AesAeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + aes.AesAeadParams.nonce], rcx
	mov qword [rax + aes.AesAeadParams.nonce_len], 12
	lea rcx, [rel ro_aad]
	mov qword [rax + aes.AesAeadParams.aad], rcx
	mov qword [rax + aes.AesAeadParams.aad_len], 16
	lea rcx, [rel g_in]
	mov qword [rax + aes.AesAeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + aes.AesAeadParams.dst], rcx
	mov qword [rax + aes.AesAeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + aes.AesAeadParams.tag], rcx
	mov qword [rax + aes.AesAeadParams.tag_len], 16
	test r14, r14
	jz .c10_go
	call _clear_below_rsp
.c10_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call aes.ocb3_seal
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 11: aes_gcm.seal_128 ----
.c11_agcm_seal:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + agcm.AesGcmParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + agcm.AesGcmParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + agcm.AesGcmParams.aad], rcx
	mov qword [rax + agcm.AesGcmParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + agcm.AesGcmParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + agcm.AesGcmParams.dst], rcx
	mov qword [rax + agcm.AesGcmParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + agcm.AesGcmParams.tag], rcx
	test r14, r14
	jz .c11_go
	call _clear_below_rsp
.c11_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call agcm.seal_128
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 12: aes_gcm.open_128 (valid) ----
.c12_agcm_open:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + agcm.AesGcmParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + agcm.AesGcmParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + agcm.AesGcmParams.aad], rcx
	mov qword [rax + agcm.AesGcmParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + agcm.AesGcmParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + agcm.AesGcmParams.dst], rcx
	mov qword [rax + agcm.AesGcmParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + agcm.AesGcmParams.tag], rcx
	lea rdi, [rel g_params]
	call agcm.seal_128
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + agcm.AesGcmParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + agcm.AesGcmParams.dst], rcx
	test r14, r14
	jz .c12_go
	call _clear_below_rsp
.c12_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call agcm.open_128
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 13: sm4.init ----
.c13_sm4_init:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	test r14, r14
	jz .c13_go
	call _clear_below_rsp
.c13_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call sm4.init
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 14: sm4.encrypt_block ----
.c14_sm4_enc:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call sm4.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c14_go
	call _clear_below_rsp
.c14_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call sm4.encrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 15: sm4.decrypt_block ----
.c15_sm4_dec:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call sm4.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c15_go
	call _clear_below_rsp
.c15_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call sm4.decrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 16: camellia.init ----
.c16_cam_init:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	test r14, r14
	jz .c16_go
	call _clear_below_rsp
.c16_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call cam.init
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 17: camellia.encrypt_block ----
.c17_cam_enc:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call cam.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c17_go
	call _clear_below_rsp
.c17_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call cam.encrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 18: camellia.decrypt_block ----
.c18_cam_dec:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call cam.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c18_go
	call _clear_below_rsp
.c18_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call cam.decrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 19: kuznyechik.init ----
.c19_kuz_init:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	test r14, r14
	jz .c19_go
	call _clear_below_rsp
.c19_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call kuz.init
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 20: kuznyechik.encrypt_block ----
.c20_kuz_enc:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call kuz.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c20_go
	call _clear_below_rsp
.c20_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call kuz.encrypt_block
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 21: kuznyechik.decrypt_block ----
.c21_kuz_dec:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	call kuz.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c21_go
	call _clear_below_rsp
.c21_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call kuz.decrypt_block
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 22: twofish.init ----
.c22_tfish_init:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	test r14, r14
	jz .c22_go
	call _clear_below_rsp
.c22_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call tfish.init
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 23: twofish.encrypt_block ----
.c23_tfish_enc:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call tfish.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c23_go
	call _clear_below_rsp
.c23_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call tfish.encrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 24: twofish.decrypt_block ----
.c24_tfish_dec:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call tfish.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c24_go
	call _clear_below_rsp
.c24_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call tfish.decrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 25: serpent.init ----
.c25_serp_init:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	test r14, r14
	jz .c25_go
	call _clear_below_rsp
.c25_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call serp.init
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 26: serpent.encrypt_block ----
.c26_serp_enc:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call serp.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c26_go
	call _clear_below_rsp
.c26_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call serp.encrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 27: serpent.decrypt_block ----
.c27_serp_dec:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_key]
	mov edx, 16
	call serp.init
	lea rdi, [rel g_in]
	lea rsi, [rel g_key]
	mov edx, 16
	call _memcpy
	test r14, r14
	jz .c27_go
	call _clear_below_rsp
.c27_go:
	call _ct_roi_begin
	lea rdi, [rel g_ctx]
	lea rsi, [rel g_in]
	lea rdx, [rel g_out]
	call serp.decrypt_block
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 28: ascon.aead128_seal ----
.c28_ascon_seal:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + ascon.AsconAeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + ascon.AsconAeadParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + ascon.AsconAeadParams.aad], rcx
	mov qword [rax + ascon.AsconAeadParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + ascon.AsconAeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + ascon.AsconAeadParams.dst], rcx
	mov qword [rax + ascon.AsconAeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + ascon.AsconAeadParams.tag], rcx
	test r14, r14
	jz .c28_go
	call _clear_below_rsp
.c28_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call ascon.aead128_seal
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 29: ascon.aead128_open (valid) ----
.c29_ascon_open:
	mov rdi, r13
	mov rsi, 16
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + ascon.AsconAeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + ascon.AsconAeadParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + ascon.AsconAeadParams.aad], rcx
	mov qword [rax + ascon.AsconAeadParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + ascon.AsconAeadParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + ascon.AsconAeadParams.dst], rcx
	mov qword [rax + ascon.AsconAeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + ascon.AsconAeadParams.tag], rcx
	lea rdi, [rel g_params]
	call ascon.aead128_seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + ascon.AsconAeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + ascon.AsconAeadParams.dst], rcx
	test r14, r14
	jz .c29_go
	call _clear_below_rsp
.c29_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call ascon.aead128_open
	call _ct_roi_end
	jmp .case_scan_2w

// ---- 30: chacha20_poly1305.seal ----
.c30_cc20_seal:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + cc20.AeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + cc20.AeadParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + cc20.AeadParams.aad], rcx
	mov qword [rax + cc20.AeadParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + cc20.AeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + cc20.AeadParams.dst], rcx
	mov qword [rax + cc20.AeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + cc20.AeadParams.tag], rcx
	test r14, r14
	jz .c30_go
	call _clear_below_rsp
.c30_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call cc20.seal
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 31: chacha20_poly1305.open (valid) ----
.c31_cc20_open:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + cc20.AeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + cc20.AeadParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + cc20.AeadParams.aad], rcx
	mov qword [rax + cc20.AeadParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + cc20.AeadParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + cc20.AeadParams.dst], rcx
	mov qword [rax + cc20.AeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + cc20.AeadParams.tag], rcx
	lea rdi, [rel g_params]
	call cc20.seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + cc20.AeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + cc20.AeadParams.dst], rcx
	test r14, r14
	jz .c31_go
	call _clear_below_rsp
.c31_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call cc20.open
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 32: xchacha20.seal ----
.c32_xcc20_seal:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + xcc20.XChaChaParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + xcc20.XChaChaParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + xcc20.XChaChaParams.aad], rcx
	mov qword [rax + xcc20.XChaChaParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + xcc20.XChaChaParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + xcc20.XChaChaParams.dst], rcx
	mov qword [rax + xcc20.XChaChaParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + xcc20.XChaChaParams.tag], rcx
	test r14, r14
	jz .c32_go
	call _clear_below_rsp
.c32_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call xcc20.seal
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 33: xchacha20.open (valid) ----
.c33_xcc20_open:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + xcc20.XChaChaParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + xcc20.XChaChaParams.nonce], rcx
	lea rcx, [rel ro_aad]
	mov qword [rax + xcc20.XChaChaParams.aad], rcx
	mov qword [rax + xcc20.XChaChaParams.aad_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + xcc20.XChaChaParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + xcc20.XChaChaParams.dst], rcx
	mov qword [rax + xcc20.XChaChaParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + xcc20.XChaChaParams.tag], rcx
	lea rdi, [rel g_params]
	call xcc20.seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + xcc20.XChaChaParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + xcc20.XChaChaParams.dst], rcx
	test r14, r14
	jz .c33_go
	call _clear_below_rsp
.c33_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call xcc20.open
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 34: salsa20.secretbox_seal ----
.c34_salsa_seal:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + salsa.SecretboxParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + salsa.SecretboxParams.nonce], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + salsa.SecretboxParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + salsa.SecretboxParams.dst], rcx
	mov qword [rax + salsa.SecretboxParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + salsa.SecretboxParams.tag], rcx
	test r14, r14
	jz .c34_go
	call _clear_below_rsp
.c34_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call salsa.secretbox_seal
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 35: salsa20.secretbox_open (valid) ----
.c35_salsa_open:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + salsa.SecretboxParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + salsa.SecretboxParams.nonce], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + salsa.SecretboxParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + salsa.SecretboxParams.dst], rcx
	mov qword [rax + salsa.SecretboxParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + salsa.SecretboxParams.tag], rcx
	lea rdi, [rel g_params]
	call salsa.secretbox_seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + salsa.SecretboxParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + salsa.SecretboxParams.dst], rcx
	test r14, r14
	jz .c35_go
	call _clear_below_rsp
.c35_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call salsa.secretbox_open
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 36: sha3.sha3_256 ----
.c36_sha3_256:
	mov rdi, r13
	mov rsi, 64
	call _load_sec_to_key
	test r14, r14
	jz .c36_go
	call _clear_below_rsp
.c36_go:
	call _ct_roi_begin
	lea rdi, [rel g_key]
	mov esi, 64
	lea rdx, [rel g_out]
	call sha3.sha3_256
	call _ct_roi_end
	jmp .case_scan_8w

// ---- 37: sha3.kmac256 ----
.c37_kmac256:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + sha3.KmacParams.key], rcx
	mov qword [rax + sha3.KmacParams.key_len], 32
	lea rcx, [rel ro_aad]
	mov qword [rax + sha3.KmacParams.custom], rcx
	mov qword [rax + sha3.KmacParams.custom_len], 16
	lea rcx, [rel ro_msg]
	mov qword [rax + sha3.KmacParams.msg], rcx
	mov qword [rax + sha3.KmacParams.msg_len], 32
	lea rcx, [rel g_out]
	mov qword [rax + sha3.KmacParams.out], rcx
	mov qword [rax + sha3.KmacParams.out_len], 32
	test r14, r14
	jz .c37_go
	call _clear_below_rsp
.c37_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call sha3.kmac256
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 38: blake2s.mac ----
.c38_b2s_mac:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + b2s.MacParams.key], rcx
	mov qword [rax + b2s.MacParams.key_len], 32
	lea rcx, [rel ro_msg]
	mov qword [rax + b2s.MacParams.data], rcx
	mov qword [rax + b2s.MacParams.len], 32
	lea rcx, [rel g_out]
	mov qword [rax + b2s.MacParams.out], rcx
	mov qword [rax + b2s.MacParams.out_len], 32
	test r14, r14
	jz .c38_go
	call _clear_below_rsp
.c38_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call b2s.mac
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 39: pbkdf2.derive_sha256 ----
.c39_pbkdf2:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + pbkdf2.Pbkdf2Params.password], rcx
	mov qword [rax + pbkdf2.Pbkdf2Params.password_len], 32
	lea rcx, [rel ro_nonce]
	mov qword [rax + pbkdf2.Pbkdf2Params.salt], rcx
	mov qword [rax + pbkdf2.Pbkdf2Params.salt_len], 16
	mov dword [rax + pbkdf2.Pbkdf2Params.iterations], 2
	mov dword [rax + pbkdf2.Pbkdf2Params._pad], 0
	lea rcx, [rel g_out]
	mov qword [rax + pbkdf2.Pbkdf2Params.out], rcx
	mov qword [rax + pbkdf2.Pbkdf2Params.out_len], 32
	test r14, r14
	jz .c39_go
	call _clear_below_rsp
.c39_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call pbkdf2.derive_sha256
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 40: sss.split ----
.c40_sss_split:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + sss.SssSplitParams.secret], rcx
	mov qword [rax + sss.SssSplitParams.secret_len], 32
	lea rcx, [rel g_out]
	mov qword [rax + sss.SssSplitParams.shares_out], rcx
	mov dword [rax + sss.SssSplitParams.threshold], 2
	mov dword [rax + sss.SssSplitParams.num_shares], 3
	lea rcx, [rel ro_nonce]
	mov qword [rax + sss.SssSplitParams.rand_bytes], rcx
	mov qword [rax + sss.SssSplitParams.rand_len], 32
	test r14, r14
	jz .c40_go
	call _clear_below_rsp
.c40_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call sss.split
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 41: sss.combine ----
.c41_sss_combine:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + sss.SssSplitParams.secret], rcx
	mov qword [rax + sss.SssSplitParams.secret_len], 32
	lea rcx, [rel g_ct]
	mov qword [rax + sss.SssSplitParams.shares_out], rcx
	mov dword [rax + sss.SssSplitParams.threshold], 2
	mov dword [rax + sss.SssSplitParams.num_shares], 3
	lea rcx, [rel ro_nonce]
	mov qword [rax + sss.SssSplitParams.rand_bytes], rcx
	mov qword [rax + sss.SssSplitParams.rand_len], 32
	lea rdi, [rel g_params]
	call sss.split
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + sss.SssCombineParams.shares], rcx
	mov dword [rax + sss.SssCombineParams.num_shares], 2
	mov dword [rax + sss.SssCombineParams._pad], 0
	mov qword [rax + sss.SssCombineParams.secret_len], 32
	lea rcx, [rel g_out]
	mov qword [rax + sss.SssCombineParams.secret_out], rcx
	test r14, r14
	jz .c41_go
	call _clear_below_rsp
.c41_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call sss.combine
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 42: x25519.shared_secret ----
.c42_x25519:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	cmp r13, 0
	jne .c42_r
	mov byte [rel g_key], 1
.c42_r:
	test r14, r14
	jz .c42_go
	call _clear_below_rsp
.c42_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	lea rdx, [rel ro_x25519_u]
	call x25519.shared_secret
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 43: ed25519.pubkey ----
.c43_ed25519_pub:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	test r14, r14
	jz .c43_go
	call _clear_below_rsp
.c43_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	call ed25519.pubkey
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 44: ed25519.sign ----
.c44_ed25519_sign:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rdi, [rel g_pub]
	lea rsi, [rel g_key]
	call ed25519.pubkey
	lea rax, [rel g_params]
	lea rcx, [rel g_out]
	mov qword [rax + ed25519.SignParams.sig], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + ed25519.SignParams.msg], rcx
	mov qword [rax + ed25519.SignParams.msg_len], 32
	lea rcx, [rel g_key]
	mov qword [rax + ed25519.SignParams.seed], rcx
	lea rcx, [rel g_pub]
	mov qword [rax + ed25519.SignParams.pub], rcx
	test r14, r14
	jz .c44_go
	call _clear_below_rsp
.c44_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call ed25519.sign
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 45: curve448.x448_shared_secret ----
.c45_x448:
	mov rdi, r13
	mov rsi, 56
	call _load_sec_to_key
	cmp r13, 0
	jne .c45_r
	mov byte [rel g_key], 1
.c45_r:
	test r14, r14
	jz .c45_go
	call _clear_below_rsp
.c45_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	lea rdx, [rel ro_x448_u]
	call c448.x448_shared_secret
	call _ct_roi_end
	jmp .case_scan_7w

// ---- 46: curve448.ed448_sign ----
.c46_ed448_sign:
	mov rdi, r13
	mov rsi, 57
	call _load_sec_to_key
	lea rdi, [rel g_pub]
	lea rsi, [rel g_key]
	call c448.ed448_pubkey
	lea rax, [rel g_params]
	lea rcx, [rel g_out]
	mov qword [rax + c448.Ed448SignParams.sig114], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + c448.Ed448SignParams.msg], rcx
	mov qword [rax + c448.Ed448SignParams.msg_len], 32
	lea rcx, [rel g_key]
	mov qword [rax + c448.Ed448SignParams.seed57], rcx
	lea rcx, [rel g_pub]
	mov qword [rax + c448.Ed448SignParams.pub57], rcx
	mov qword [rax + c448.Ed448SignParams.ctx], 0
	mov qword [rax + c448.Ed448SignParams.ctx_len], 0
	test r14, r14
	jz .c46_go
	call _clear_below_rsp
.c46_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call c448.ed448_sign
	call _ct_roi_end
	jmp .case_scan_7w

// ---- 47: secp256k1.pubkey ----
.c47_secp_pub:
	lea rsi, [rel ro_sec_c]
	cmp r13, 0
	jne .c47_nb
	lea rsi, [rel ro_secp_a]
	jmp .c47_cp
.c47_nb:
	cmp r13, 1
	jne .c47_cp
	lea rsi, [rel ro_secp_b]
.c47_cp:
	lea rdi, [rel g_key]
	mov edx, 32
	call _memcpy
	test r14, r14
	jz .c47_go
	call _clear_below_rsp
.c47_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	call secp.pubkey
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 48: secp256k1.schnorr_sign ----
.c48_secp_schnorr:
	lea rsi, [rel ro_sec_c]
	cmp r13, 0
	jne .c48_nb
	lea rsi, [rel ro_secp_a]
	jmp .c48_cp
.c48_nb:
	cmp r13, 1
	jne .c48_cp
	lea rsi, [rel ro_secp_b]
.c48_cp:
	lea rdi, [rel g_key]
	mov edx, 32
	call _memcpy
	lea rax, [rel g_params]
	lea rcx, [rel g_out]
	mov qword [rax + secp.SchnorrSignParams.sig64], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + secp.SchnorrSignParams.msg], rcx
	mov qword [rax + secp.SchnorrSignParams.msg_len], 32
	lea rcx, [rel g_key]
	mov qword [rax + secp.SchnorrSignParams.priv32], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + secp.SchnorrSignParams.aux32], rcx
	test r14, r14
	jz .c48_go
	call _clear_below_rsp
.c48_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call secp.schnorr_sign
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 49: p256.pubkey ----
.c49_p256_pub:
	lea rsi, [rel ro_sec_c]
	cmp r13, 0
	jne .c49_nb
	lea rsi, [rel ro_p256_a]
	jmp .c49_cp
.c49_nb:
	cmp r13, 1
	jne .c49_cp
	lea rsi, [rel ro_p256_b]
.c49_cp:
	lea rdi, [rel g_key]
	mov edx, 32
	call _memcpy
	test r14, r14
	jz .c49_go
	call _clear_below_rsp
.c49_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	call p256.pubkey
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 50: p384.pubkey (NOTE: arg0=priv48, arg1=pub97_out!) ----
.c50_p384_pub:
	lea rsi, [rel ro_sec_c]
	cmp r13, 0
	jne .c50_nb
	lea rsi, [rel ro_p384_a]
	jmp .c50_cp
.c50_nb:
	cmp r13, 1
	jne .c50_cp
	lea rsi, [rel ro_p384_b]
.c50_cp:
	lea rdi, [rel g_key]
	mov edx, 48
	call _memcpy
	test r14, r14
	jz .c50_go
	call _clear_below_rsp
.c50_go:
	call _ct_roi_begin
	lea rdi, [rel g_key]
	lea rsi, [rel g_out]
	call p384.pubkey
	call _ct_roi_end
	jmp .case_scan_6w

// ---- 51: p521.pubkey ----
.c51_p521_pub:
	cmp r13, 0
	je .c51_a
	cmp r13, 1
	je .c51_b
	// Secret C: 0x00, 0x00 || ro_sec_c[0..64)
	mov word [rel g_key], 0
	lea rdi, [rel g_key + 2]
	lea rsi, [rel ro_sec_c]
	mov edx, 64
	call _memcpy
	jmp .c51_r
.c51_a:
	lea rdi, [rel g_key]
	lea rsi, [rel ro_p521_a]
	mov edx, 66
	call _memcpy
	jmp .c51_r
.c51_b:
	lea rdi, [rel g_key]
	lea rsi, [rel ro_p521_b]
	mov edx, 66
	call _memcpy
.c51_r:
	test r14, r14
	jz .c51_go
	call _clear_below_rsp
.c51_go:
	call _ct_roi_begin
	lea rdi, [rel g_out]
	lea rsi, [rel g_key]
	call p521.pubkey
	call _ct_roi_end
	jmp .case_scan_8w

// ---- 52: mlkem.encaps_derand (fixed ek, 3 distinct m secrets) ----
.c52_mlkem_encaps:
	// Fixed keygen outside ROI
	lea rax, [rel g_params]
	mov dword [rax + mlkem.MlkemParams.level], 512
	mov dword [rax + mlkem.MlkemParams._pad], 0
	lea rcx, [rel g_mlkem_ek]
	mov qword [rax + mlkem.MlkemParams.ek], rcx
	lea rcx, [rel g_mlkem_dk]
	mov qword [rax + mlkem.MlkemParams.dk], rcx
	lea rcx, [rel g_mlkem_ct]
	mov qword [rax + mlkem.MlkemParams.ct_buf], rcx
	lea rcx, [rel g_out]
	mov qword [rax + mlkem.MlkemParams.ss], rcx
	lea rcx, [rel ro_mlkem_kg_seed]
	mov qword [rax + mlkem.MlkemParams.seed], rcx
	lea rcx, [rel g_mlkem_scratch]
	mov qword [rax + mlkem.MlkemParams.scratch], rcx
	mov qword [rax + mlkem.MlkemParams.scratch_len], mlkem.SCRATCH_SIZE
	lea rdi, [rel g_params]
	call mlkem.keygen_derand

	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + mlkem.MlkemParams.seed], rcx
	lea r15, [rel g_mlkem_scratch]
	mov rbx, mlkem.SCRATCH_SIZE
	test r14, r14
	jz .c52_go
	call _clear_below_rsp
.c52_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call mlkem.encaps_derand
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 53: mlkem.decaps (fixed dk; (i) valid ct1, (ii) 1-bit flipped ct1, (iii) valid ct2) ----
.c53_mlkem_decaps:
	lea rax, [rel g_params]
	mov dword [rax + mlkem.MlkemParams.level], 512
	mov dword [rax + mlkem.MlkemParams._pad], 0
	lea rcx, [rel g_mlkem_ek]
	mov qword [rax + mlkem.MlkemParams.ek], rcx
	lea rcx, [rel g_mlkem_dk]
	mov qword [rax + mlkem.MlkemParams.dk], rcx
	lea rcx, [rel g_mlkem_ct]
	mov qword [rax + mlkem.MlkemParams.ct_buf], rcx
	lea rcx, [rel g_out]
	mov qword [rax + mlkem.MlkemParams.ss], rcx
	lea rcx, [rel ro_mlkem_kg_seed]
	mov qword [rax + mlkem.MlkemParams.seed], rcx
	lea rcx, [rel g_mlkem_scratch]
	mov qword [rax + mlkem.MlkemParams.scratch], rcx
	mov qword [rax + mlkem.MlkemParams.scratch_len], mlkem.SCRATCH_SIZE
	lea rdi, [rel g_params]
	call mlkem.keygen_derand

	// Encapsulate m1 (for s=0,1) or m2 (for s=2 = Secret C)
	lea rcx, [rel ro_sec_a]
	cmp r13, 2
	jne .c53_enc
	lea rcx, [rel ro_sec_c]
.c53_enc:
	lea rax, [rel g_params]
	mov qword [rax + mlkem.MlkemParams.seed], rcx
	lea rdi, [rel g_params]
	call mlkem.encaps_derand

	// If s==1, flip 1 bit in ct1 to trigger FO implicit rejection!
	cmp r13, 1
	jne .c53_r
	xor byte [rel g_mlkem_ct + 17], 0x01
.c53_r:
	lea r15, [rel g_mlkem_scratch]
	mov rbx, mlkem.SCRATCH_SIZE
	test r14, r14
	jz .c53_go
	call _clear_below_rsp
.c53_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call mlkem.decaps
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 54: scrypt.derive (N=16, r=1, p=1) ----
.c54_scrypt:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	mov rdi, 16
	mov esi, 1
	mov edx, 1
	call scrypt.work_size
	mov rbx, rax
	lea r15, [rel g_scrypt_work]
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + scrypt.ScryptParams.password], rcx
	mov qword [rax + scrypt.ScryptParams.password_len], 32
	lea rcx, [rel ro_nonce]
	mov qword [rax + scrypt.ScryptParams.salt], rcx
	mov qword [rax + scrypt.ScryptParams.salt_len], 16
	mov qword [rax + scrypt.ScryptParams.n_cost], 16
	mov dword [rax + scrypt.ScryptParams.r], 1
	mov dword [rax + scrypt.ScryptParams.p], 1
	lea rcx, [rel g_out]
	mov qword [rax + scrypt.ScryptParams.out], rcx
	mov qword [rax + scrypt.ScryptParams.out_len], 32
	mov qword [rax + scrypt.ScryptParams.work], r15
	mov qword [rax + scrypt.ScryptParams.work_len], rbx
	test r14, r14
	jz .c54_go
	call _clear_below_rsp
.c54_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call scrypt.derive
	call _ct_roi_end
	jmp .case_scan_4w

// ---- 55: bcrypt.hash_mcf (cost=4) ----
.c55_bcrypt:
	mov rdi, r13
	mov rsi, 32
	call _load_sec_to_key
	lea rax, [rel g_params]
	lea rcx, [rel g_key]
	mov qword [rax + bcrypt.BcryptParams.password], rcx
	mov qword [rax + bcrypt.BcryptParams.password_len], 32
	lea rcx, [rel ro_nonce]
	mov qword [rax + bcrypt.BcryptParams.salt16], rcx
	mov dword [rax + bcrypt.BcryptParams.cost], 4
	mov dword [rax + bcrypt.BcryptParams._pad], 0
	lea rcx, [rel g_out]
	mov qword [rax + bcrypt.BcryptParams.out60], rcx
	test r14, r14
	jz .c55_go
	call _clear_below_rsp
.c55_go:
	call _ct_roi_begin
	lea rdi, [rel g_params]
	call bcrypt.hash_mcf
	call _ct_roi_end
	jmp .case_scan_4w

.case_scan_2w:
	mov esi, 2
	jmp .case_do_scan
.case_scan_4w:
	mov esi, 4
	jmp .case_do_scan
.case_scan_6w:
	mov esi, 6
	jmp .case_do_scan
.case_scan_7w:
	mov esi, 7
	jmp .case_do_scan
.case_scan_8w:
	mov esi, 8
.case_do_scan:
	xor eax, eax
	test r14, r14
	jz .case_ret
	lea rdi, [rel ro_sec_c]
	mov rdx, r15
	mov rcx, rbx
	call _scan_below_rsp
.case_ret:
	pop r15
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

// ---- Entrypoint ----
// Usage: ct_harness <mode>
//   0..55 : run that case across Secret A (0), Secret B (1), Secret C (2) with ROI markers
//   99    : Part B — run ALL 56 cases with Secret C + stack/scratch residue scanner
//   100   : Part C — run fast representative crypto primitives once for runtime contract check
//   101   : Part D — run crypto PMU benchmark workload (50 iterations of AES+ChaCha+SHA3+X25519)
_start:
	// Pre-fault 16 KiB of stack below rsp so [rsp - 4096, rsp) is always mapped
	sub rsp, 16384
	mov qword [rsp], 0
	mov qword [rsp + 4096], 0
	mov qword [rsp + 8192], 0
	mov qword [rsp + 12288], 0
	add rsp, 16384

	mov rax, qword [rsp]		// argc
	cmp rax, 2
	jb .bad_usage
	mov r15, -1					// optional single secret_idx (-1 = run all 3)
	cmp rax, 3
	jb .no_arg2
	mov rdi, qword [rsp + 24]	// argv[2]
	call _parse_u64
	mov r15, rax
.no_arg2:
	mov rdi, qword [rsp + 16]	// argv[1]
	call _parse_u64
	mov r12, rax

	// Align stack to 16 bytes for calls
	and rsp, -16

	cmp r12, 99
	je .mode_scrub
	cmp r12, 100
	je .mode_contract
	cmp r12, 101
	je .mode_pmu
	cmp r12, 56
	jae .bad_usage

	cmp r15, 0
	jl .run_all3
	mov rdi, r12
	mov rsi, r15
	xor edx, edx
	call _run_case_once
	xor edi, edi
	call _exit

.run_all3:
	// Single case across Secret A, B, C
	mov rdi, r12
	xor esi, esi
	xor edx, edx
	call _run_case_once

	mov rdi, r12
	mov esi, 1
	xor edx, edx
	call _run_case_once

	mov rdi, r12
	mov esi, 2
	xor edx, edx
	call _run_case_once

	xor edi, edi
	call _exit

.mode_scrub:
	xor r13d, r13d		// case = 0
	xor r14d, r14d		// total_fail_cases = 0
.ms_loop:
	cmp r13, 56
	jae .ms_done
	mov rdi, r13
	mov esi, 2			// Secret C
	mov edx, 1			// do_scrub_scan = 1
	call _run_case_once
	test rax, rax
	jz .ms_next
	inc r14
	push rax
	lea rdi, [rel ro_s_leak]
	call _write_cstr
	mov rdi, r13
	call _write_u64
	lea rdi, [rel ro_s_cnt]
	call _write_cstr
	pop rdi
	call _write_u64
	lea rdi, [rel ro_s_nl]
	call _write_cstr
.ms_next:
	inc r13
	jmp .ms_loop
.ms_done:
	test r14, r14
	jnz .ms_fail
	lea rdi, [rel ro_s_scrub_ok]
	call _write_cstr
	xor edi, edi
	call _exit
.ms_fail:
	mov edi, 1
	call _exit

.mode_contract:
	// Run key crypto primitives once for Defogger live runtime contract verification
	xor r13d, r13d
.mc_loop:
	cmp r13, 42			// cases 0..41 (all symmetric, hash, KDF, SSS) + x25519(42) + mlkem(52,53)
	jae .mc_extra
	mov rdi, r13
	mov esi, 2
	xor edx, edx
	call _run_case_once
	inc r13
	jmp .mc_loop
.mc_extra:
	mov edi, 42
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 52
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 53
	mov esi, 2
	xor edx, edx
	call _run_case_once
	xor edi, edi
	call _exit

.mode_pmu:
	// Run crypto workload loop for hardware PMU profiling
	mov r13d, 30
.mp_loop:
	mov edi, 9			// aes.gcm_siv_seal
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 11			// aes_gcm.seal_128
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 30			// chacha20_poly1305.seal
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 36			// sha3.sha3_256
	mov esi, 2
	xor edx, edx
	call _run_case_once
	mov edi, 42			// x25519.shared_secret
	mov esi, 2
	xor edx, edx
	call _run_case_once
	dec r13d
	jnz .mp_loop
	xor edi, edi
	call _exit

.bad_usage:
	mov edi, 2
	call _exit

text_end:

align 0x1000
g_key:
	fill 128, 0
g_in:
	fill 128, 0
g_out:
	fill 256, 0
g_ct:
	fill 256, 0
g_pub:
	fill 128, 0
g_tag:
	fill 64, 0
g_params:
	fill 256, 0
g_ctx:
	fill 1024, 0
g_mlkem_ek:
	fill 1600, 0
g_mlkem_dk:
	fill 3200, 0
g_mlkem_ct:
	fill 1600, 0
g_mlkem_scratch:
	fill 8192, 0
g_scrypt_work:
	fill 16384, 0
bss_end:
ASM

"$SAPPHIRE" build --target sysv_x64 \
	-g "$SCRATCH/ct_harness.defogger" \
	--map "$SCRATCH/ct_harness.map" \
	"$SCRATCH/ct_harness.asm" -o "$SCRATCH/ct_harness"
chmod +x "$SCRATCH/ct_harness"

cat > "$SCRATCH/corphish_harness.asm" <<'ASM'
// corphish_harness.asm — Static ELF64 Corphish workload for Runtime Contract & PMU checks
org 0x400000

import "std/elf64_exe.asm" as exe
import "std/abi/linux.asm" as sys
import "std/compress/corphish.hydro" as corphish

emit exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)

emit corphish.rodata
emit corphish.text

_parse_u64:
	xor eax, eax
.pu_l:
	movzx ecx, byte [rdi]
	cmp cl, '0'
	jb .pu_d
	cmp cl, '9'
	ja .pu_d
	sub cl, '0'
	imul rax, rax, 10
	add rax, rcx
	inc rdi
	jmp .pu_l
.pu_d:
	ret

_start:
	mov r12d, 1
	mov rax, qword [rsp]
	cmp rax, 2
	jb .go
	mov rdi, qword [rsp + 16]
	call _parse_u64
	mov r12, rax
.go:
	and rsp, -16

	// Fill 4096 bytes of structured compressible input
	lea rdi, [rel g_src]
	xor ecx, ecx
.fill:
	cmp ecx, 4096
	jae .run
	mov eax, ecx
	and eax, 31
	add eax, 'A'
	mov byte [rdi + rcx], al
	inc ecx
	jmp .fill

.run:
	// Compress + decompress r12 times (tier=2 AquaJet, qlog=15 -> 32 KiB quantum)
	lea rax, [rel g_enc]
	lea rcx, [rel g_src]
	mov qword [rax + corphish.CorphishEncParams.src], rcx
	mov qword [rax + corphish.CorphishEncParams.src_len], 4096
	lea rcx, [rel g_comp]
	mov qword [rax + corphish.CorphishEncParams.dst], rcx
	mov qword [rax + corphish.CorphishEncParams.dst_cap], 8192
	lea rcx, [rel g_scratch]
	mov qword [rax + corphish.CorphishEncParams.scratch], rcx
	mov qword [rax + corphish.CorphishEncParams.scratch_len], 262144
	mov dword [rax + corphish.CorphishEncParams.tier], 2
	mov dword [rax + corphish.CorphishEncParams.effort], 1
	mov dword [rax + corphish.CorphishEncParams.flags], 0
	mov dword [rax + corphish.CorphishEncParams.quantum_log], 15
	mov dword [rax + corphish.CorphishEncParams.facade_mode], 0
	mov dword [rax + corphish.CorphishEncParams.lambda], 0

.loop:
	lea rdi, [rel g_enc]
	call corphish.compress
	test rdx, rdx
	jz .fail
	mov r13, rax		// comp_len

	lea rax, [rel g_dec]
	lea rcx, [rel g_comp]
	mov qword [rax + corphish.CorphishDecParams.src], rcx
	mov qword [rax + corphish.CorphishDecParams.src_len], r13
	lea rcx, [rel g_out]
	mov qword [rax + corphish.CorphishDecParams.dst], rcx
	mov qword [rax + corphish.CorphishDecParams.dst_cap], 4096
	lea rcx, [rel g_scratch]
	mov qword [rax + corphish.CorphishDecParams.scratch], rcx
	mov qword [rax + corphish.CorphishDecParams.scratch_len], 262144
	lea rdi, [rel g_dec]
	call corphish.decompress
	test rdx, rdx
	jz .fail
	cmp rax, 4096
	jne .fail

	dec r12
	jnz .loop

	xor edi, edi
	mov eax, sys.SYS_EXIT
	syscall

.fail:
	mov edi, 1
	mov eax, sys.SYS_EXIT
	syscall

text_end:

align 0x1000
g_enc:
	fill 128, 0
g_dec:
	fill 128, 0
g_src:
	fill 4096, 0
g_comp:
	fill 8192, 0
g_out:
	fill 4096, 0
g_scratch:
	fill 262144, 0
bss_end:
ASM

"$SAPPHIRE" build --target sysv_x64 \
	-g "$SCRATCH/corphish_harness.defogger" \
	--map "$SCRATCH/corphish_harness.map" \
	"$SCRATCH/corphish_harness.asm" -o "$SCRATCH/corphish_harness"
chmod +x "$SCRATCH/corphish_harness"
"$SCRATCH/corphish_harness" 1

# Focused <1 MiB .defogger binaries for live runtime contract verification (defogger-check DFG_MAX_SIZE=1MiB)
cat > "$SCRATCH/crypto_contract_live.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as exe
import "std/abi/linux.asm" as sys
import "std/crypto/ct.hydro" as ct
import "std/crypto/aes_gcm.hydro" as agcm
import "std/crypto/ascon.hydro" as ascon
import "std/crypto/chacha20_poly1305.hydro" as cc20
import "std/crypto/sha3.hydro" as sha3
import "std/crypto/blake2s.hydro" as b2s

emit exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)
emit agcm.rodata
emit ct.text
emit agcm.text
emit ascon.text
emit cc20.text
emit sha3.text
emit b2s.text

ro_key:
	byte 0x5E, 0x37, 0x79, 0xB9, 0x7F, 0x4A, 0x7C, 0x15
	byte 0xD1, 0xB5, 0x4A, 0x32, 0xD1, 0x92, 0xED, 0x03
	byte 0xA0, 0x76, 0x1D, 0x64, 0x78, 0xBD, 0x64, 0x2F
	byte 0xE7, 0x03, 0x7E, 0xD1, 0xA0, 0xB4, 0x28, 0xDB
ro_nonce:
	byte 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
ro_msg:
	byte "Defogger-Runtime-Contract-Verify"

_start:
	and rsp, -16
	lea rdi, [rel ro_key]
	lea rsi, [rel ro_key]
	mov edx, 32
	call ct.eq
	lea rdi, [rel ro_msg]
	mov esi, 32
	lea rdx, [rel g_out]
	call sha3.sha3_256
	lea rdi, [rel ro_msg]
	mov esi, 32
	lea rdx, [rel g_out]
	mov ecx, 32
	call b2s.hash
	lea rax, [rel g_params]
	lea rcx, [rel ro_key]
	mov qword [rax + ascon.AsconAeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + ascon.AsconAeadParams.nonce], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + ascon.AsconAeadParams.aad], rcx
	mov qword [rax + ascon.AsconAeadParams.aad_len], 16
	mov qword [rax + ascon.AsconAeadParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + ascon.AsconAeadParams.dst], rcx
	mov qword [rax + ascon.AsconAeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + ascon.AsconAeadParams.tag], rcx
	lea rdi, [rel g_params]
	call ascon.aead128_seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + ascon.AsconAeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + ascon.AsconAeadParams.dst], rcx
	lea rdi, [rel g_params]
	call ascon.aead128_open
	lea rax, [rel g_params]
	lea rcx, [rel ro_key]
	mov qword [rax + cc20.AeadParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + cc20.AeadParams.nonce], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + cc20.AeadParams.aad], rcx
	mov qword [rax + cc20.AeadParams.aad_len], 16
	mov qword [rax + cc20.AeadParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + cc20.AeadParams.dst], rcx
	mov qword [rax + cc20.AeadParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + cc20.AeadParams.tag], rcx
	lea rdi, [rel g_params]
	call cc20.seal
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + cc20.AeadParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + cc20.AeadParams.dst], rcx
	lea rdi, [rel g_params]
	call cc20.open
	lea rax, [rel g_params]
	lea rcx, [rel ro_key]
	mov qword [rax + agcm.AesGcmParams.key], rcx
	lea rcx, [rel ro_nonce]
	mov qword [rax + agcm.AesGcmParams.nonce], rcx
	lea rcx, [rel ro_msg]
	mov qword [rax + agcm.AesGcmParams.aad], rcx
	mov qword [rax + agcm.AesGcmParams.aad_len], 16
	mov qword [rax + agcm.AesGcmParams.src], rcx
	lea rcx, [rel g_ct]
	mov qword [rax + agcm.AesGcmParams.dst], rcx
	mov qword [rax + agcm.AesGcmParams.len], 32
	lea rcx, [rel g_tag]
	mov qword [rax + agcm.AesGcmParams.tag], rcx
	lea rdi, [rel g_params]
	call agcm.seal_128
	lea rax, [rel g_params]
	lea rcx, [rel g_ct]
	mov qword [rax + agcm.AesGcmParams.src], rcx
	lea rcx, [rel g_out]
	mov qword [rax + agcm.AesGcmParams.dst], rcx
	lea rdi, [rel g_params]
	call agcm.open_128
	xor edi, edi
	mov eax, sys.SYS_EXIT
	syscall
text_end:
align 0x1000
g_params:
	fill 256, 0
g_ct:
	fill 128, 0
g_out:
	fill 128, 0
g_tag:
	fill 64, 0
bss_end:
ASM

cat > "$SCRATCH/corphish_contract_live.asm" <<'ASM'
org 0x400000
import "std/elf64_exe.asm" as exe
import "std/abi/linux.asm" as sys
import "std/compress/corphish/aquajet.hydro" as aj

emit exe.wx(entry=_start, text_end=text_end, mem_end=bss_end)
emit aj.text

_start:
	and rsp, -16
	lea rdi, [rel g_src]
	xor ecx, ecx
.fill:
	cmp ecx, 2048
	jae .go
	mov eax, ecx
	and eax, 31
	add eax, 'A'
	mov byte [rdi + rcx], al
	inc ecx
	jmp .fill
.go:
	call aj.enc_scratch_size
	mov r12, rax

	lea rax, [rel g_rep]
	mov dword [rax + 0], 1
	mov dword [rax + 4], 4
	mov dword [rax + 8], 8

	lea rax, [rel g_prm]
	lea rcx, [rel g_src]
	mov qword [rax + aj.AquaJetParams.src], rcx
	mov qword [rax + aj.AquaJetParams.src_len], 2048
	lea rcx, [rel g_comp]
	mov qword [rax + aj.AquaJetParams.dst], rcx
	mov qword [rax + aj.AquaJetParams.dst_cap], 4096
	lea rcx, [rel g_scratch]
	mov qword [rax + aj.AquaJetParams.scratch], rcx
	mov qword [rax + aj.AquaJetParams.scratch_len], r12
	lea rcx, [rel g_src]
	mov qword [rax + aj.AquaJetParams.hist_base], rcx
	mov qword [rax + aj.AquaJetParams.hist_pos], 0
	lea rcx, [rel g_rep]
	mov qword [rax + aj.AquaJetParams.rep_ptr], rcx
	lea rdi, [rel g_prm]
	call aj.encode_quantum
	test rdx, rdx
	jz .fail
	mov r13, rax

	lea rax, [rel g_rep]
	mov dword [rax + 0], 1
	mov dword [rax + 4], 4
	mov dword [rax + 8], 8

	lea rax, [rel g_prm]
	lea rcx, [rel g_comp]
	mov qword [rax + aj.AquaJetParams.src], rcx
	mov qword [rax + aj.AquaJetParams.src_len], r13
	lea rcx, [rel g_out]
	mov qword [rax + aj.AquaJetParams.dst], rcx
	mov qword [rax + aj.AquaJetParams.dst_cap], 2048
	lea rcx, [rel g_scratch]
	mov qword [rax + aj.AquaJetParams.scratch], rcx
	mov qword [rax + aj.AquaJetParams.scratch_len], r12
	lea rcx, [rel g_out]
	mov qword [rax + aj.AquaJetParams.hist_base], rcx
	mov qword [rax + aj.AquaJetParams.hist_pos], 0
	lea rcx, [rel g_rep]
	mov qword [rax + aj.AquaJetParams.rep_ptr], rcx
	lea rdi, [rel g_prm]
	call aj.decode_quantum
	test rdx, rdx
	jz .fail
	cmp rax, 2048
	jne .fail

	xor edi, edi
	mov eax, sys.SYS_EXIT
	syscall
.fail:
	mov edi, 1
	mov eax, sys.SYS_EXIT
	syscall
text_end:
align 0x1000
g_prm:
	fill 128, 0
g_rep:
	fill 16, 0
g_src:
	fill 2048, 0
g_comp:
	fill 4096, 0
g_out:
	fill 2048, 0
g_scratch:
	fill 131072, 0
bss_end:
ASM

"$SAPPHIRE" build --target sysv_x64 -g "$SCRATCH/crypto_contract_live.defogger" "$SCRATCH/crypto_contract_live.asm" -o "$SCRATCH/crypto_contract_live"
"$SAPPHIRE" build --target sysv_x64 -g "$SCRATCH/corphish_contract_live.defogger" "$SCRATCH/corphish_contract_live.asm" -o "$SCRATCH/corphish_contract_live"
chmod +x "$SCRATCH/crypto_contract_live" "$SCRATCH/corphish_contract_live"
echo "[PASS] Built libkdb_tcg.so, defogger-check, ct_harness, corphish_harness & live contract binaries"

echo ""
echo "=== [1/4] Part A — Defogger QEMU TCG 3-Secret Constant-Time Proof (PC + MemAddr) ==="
python3 - "$SCRATCH/ct_harness" "$SCRATCH/ct_harness.map" "$SCRATCH/libkdb_tcg.so" "$SCRATCH/trace.bin" "$GROUP" <<'PY'
import hashlib, os, struct, subprocess, sys

harness, map_path, plugin_so, trace_path = sys.argv[1:5]

# Parse symbol map for _ct_roi_begin, _ct_roi_end, and reverse lookup for diagnostics
syms = {}
sym_list = []
with open(map_path) as f:
    for line in f:
        parts = line.strip().split()
        if len(parts) >= 2:
            try:
                addr = int(parts[0], 16)
            except ValueError:
                continue
            name = parts[1]
            syms[name] = addr
            sym_list.append((addr, name))
sym_list.sort()

def resolve_pc(pc):
    lo, hi = 0, len(sym_list) - 1
    best = None
    while lo <= hi:
        mid = (lo + hi) // 2
        if sym_list[mid][0] <= pc:
            best = sym_list[mid]
            lo = mid + 1
        else:
            hi = mid - 1
    if best is None:
        return f"0x{pc:x}"
    return f"{best[1]}+0x{pc - best[0]:x} (0x{pc:x})"

roi_begin = next(v for k, v in syms.items() if k == "_ct_roi_begin" or k.endswith("._ct_roi_begin"))
roi_end = next(v for k, v in syms.items() if k == "_ct_roi_end" or k.endswith("._ct_roi_end"))

CASES = [
    (0,  "ct.eq",                       True),
    (1,  "ct.eq_u64",                   True),
    (2,  "ct.lt_u64",                   True),
    (3,  "ct.select_u64",               True),
    (4,  "ct.cmov",                     True),
    (5,  "aes.init_128",                True),
    (6,  "aes.init_256",                True),
    (7,  "aes.encrypt_block",           True),
    (8,  "aes.decrypt_block",           True),
    (9,  "aes.gcm_siv_seal",            True),
    (10, "aes.ocb3_seal",               True),
    (11, "aes_gcm.seal_128",            True),
    (12, "aes_gcm.open_128",            True),
    (13, "sm4.init",                    True),
    (14, "sm4.encrypt_block",           True),
    (15, "sm4.decrypt_block",           True),
    (16, "camellia.init",               True),
    (17, "camellia.encrypt_block",      True),
    (18, "camellia.decrypt_block",      True),
    (19, "kuznyechik.init",             True),
    (20, "kuznyechik.encrypt_block",    True),
    (21, "kuznyechik.decrypt_block",    True),
    (22, "twofish.init",                True),
    (23, "twofish.encrypt_block",       True),
    (24, "twofish.decrypt_block",       True),
    (25, "serpent.init",                True),
    (26, "serpent.encrypt_block",       True),
    (27, "serpent.decrypt_block",       True),
    (28, "ascon.aead128_seal",          True),
    (29, "ascon.aead128_open",          True),
    (30, "chacha20_poly1305.seal",      True),
    (31, "chacha20_poly1305.open",      True),
    (32, "xchacha20.seal",              True),
    (33, "xchacha20.open",              True),
    (34, "salsa20.secretbox_seal",      True),
    (35, "salsa20.secretbox_open",      True),
    (36, "sha3.sha3_256",               True),
    (37, "sha3.kmac256",                True),
    (38, "blake2s.mac",                 True),
    (39, "pbkdf2.derive_sha256",        True),
    (40, "sss.split",                   True),
    (41, "sss.combine",                 True),
    (42, "x25519.shared_secret",        True),
    (43, "ed25519.pubkey",              True),
    (44, "ed25519.sign",                True),
    (45, "curve448.x448_shared_secret", True),
    (46, "curve448.ed448_sign",         True),
    (47, "secp256k1.pubkey",            True),
    (48, "secp256k1.schnorr_sign",      True),
    (49, "p256.pubkey",                 True),
    (50, "p384.pubkey",                 True),
    (51, "p521.pubkey",                 True),
    (52, "mlkem.encaps_derand",         True),
    (53, "mlkem.decaps",                True),
    (54, "scrypt.derive",               False),  # Memory-hard: PC-CT only
    (55, "bcrypt.hash_mcf",             False),  # Memory-hard: PC-CT only
]

# Balance by measured trace-processing time. Keep all three inputs for a
# primitive together; new primitives automatically join the first group.
def trace_group(cid):
    if cid in (45, 46):
        return "ct-2"
    if cid in (47, 48, 49, 50):
        return "ct-3"
    if cid == 51:
        return "ct-4"
    return "ct-1"

if sys.argv[5] != "all":
    CASES = [case for case in CASES if trace_group(case[0]) == sys.argv[5]]
    if not CASES:
        sys.exit("no CT cases selected")

MAX_EVENTS = 150_000_000
HEAVY_CASES = {45, 46, 48, 50, 51}
EVT_STRUCT = struct.Struct("<IHHIIQQQQ")
PACK_PC = struct.Struct("<Q")
PACK_MEM = struct.Struct("<QQH")
QEMU_EVT_MAGIC = 0x47435451
QEMU_EV_INSN = 1
QEMU_EV_MEM = 2

def stream_hash_single_secret(cid, s_idx, check_mem):
    if os.path.exists(trace_path):
        os.remove(trace_path)
    cmd = [
        "qemu-x86_64",
        "-plugin", f"{plugin_so},out={trace_path},max={MAX_EVENTS}",
        harness, str(cid), str(s_idx)
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        return None, f"harness rc={res.returncode}: {res.stderr.strip()}"
    sz = os.path.getsize(trace_path)
    n_ev = sz // 48
    if n_ev >= MAX_EVENTS:
        os.remove(trace_path)
        return None, f"trace hit MAX_EVENTS={MAX_EVENTS} (truncated!)"

    h_pc = hashlib.sha256()
    h_mem = hashlib.sha256()
    n_insns = 0
    n_mem = 0
    in_roi = False
    roi_count = 0
    entry_rsp = None
    chunk_bytes = 48 * 65536
    with open(trace_path, "rb") as f:
        while True:
            buf = f.read(chunk_bytes)
            if not buf:
                break
            n = (len(buf) // 48) * 48
            pc_ba = bytearray()
            mem_ba = bytearray()
            for magic, kind, flags, _vcpu, _res, pc, addr, _paddr, _val in EVT_STRUCT.iter_unpack(buf[:n]):
                if magic != QEMU_EVT_MAGIC:
                    continue
                if kind == QEMU_EV_INSN:
                    if pc == roi_begin:
                        in_roi = True
                        entry_rsp = None
                        continue
                    elif pc == roi_end:
                        if in_roi:
                            roi_count += 1
                            in_roi = False
                        continue
                    if in_roi:
                        n_insns += 1
                        pc_ba += PACK_PC.pack(pc)
                elif kind == QEMU_EV_MEM and in_roi:
                    if pc == roi_begin and entry_rsp is None:
                        entry_rsp = addr
                        continue
                    if check_mem:
                        n_mem += 1
                        norm_addr = ((addr - entry_rsp) & 0xFFFFFFFFFFFFFFFF) if (entry_rsp is not None and addr >= 0x100000000) else addr
                        mem_ba += PACK_MEM.pack(pc, norm_addr, flags & 0xF1)
            if pc_ba:
                h_pc.update(pc_ba)
            if mem_ba:
                h_mem.update(mem_ba)
    os.remove(trace_path)
    if roi_count != 1:
        return None, f"expected 1 ROI for secret {s_idx}, got {roi_count}"
    return (n_insns, n_mem, h_pc.hexdigest(), h_mem.hexdigest()), None

failures = []

for cid, name, check_mem in CASES:
    mode = "PC+MEM" if check_mem else "PC-ONLY"
    if cid in HEAVY_CASES:
        res_list = []
        err = None
        for s_idx in (0, 1, 2):
            info, e = stream_hash_single_secret(cid, s_idx, check_mem)
            if e:
                err = e
                break
            res_list.append(info)
        if not err:
            n0, m0, p0, mem0 = res_list[0]
            for s_idx, s_lbl in ((1, "B"), (2, "C")):
                ns, ms, ps, mems = res_list[s_idx]
                if (n0, p0) != (ns, ps):
                    err = f"PC DIVERGENCE A vs {s_lbl} (insns A={n0} {s_lbl}={ns}, sha256 A={p0[:16]} {s_lbl}={ps[:16]})"
                    break
                if check_mem and (m0, mem0) != (ms, mems):
                    err = f"MEM-ADDR DIVERGENCE A vs {s_lbl} (mem A={m0} {s_lbl}={ms}, sha256 A={mem0[:16]} {s_lbl}={mems[:16]})"
                    break
        if err:
            failures.append((cid, name, err))
            print(f"  [FAIL] #{cid:02d} {name:28s} [{mode:7s}] {err}")
        else:
            print(f"  [PASS] #{cid:02d} {name:28s} [{mode:7s}] insns={res_list[0][0]:8d} mem={res_list[0][1]:8d} (A==B==C)")
        continue

    if os.path.exists(trace_path):
        os.remove(trace_path)
    cmd = [
        "qemu-x86_64",
        "-plugin", f"{plugin_so},out={trace_path},max={MAX_EVENTS}",
        harness, str(cid)
    ]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        failures.append((cid, name, f"harness exited rc={res.returncode}: {res.stderr.strip()}"))
        print(f"  [FAIL] #{cid:02d} {name:28s} harness rc={res.returncode}")
        continue

    data = open(trace_path, "rb").read()
    os.remove(trace_path)
    n_ev = len(data) // 48
    if n_ev >= MAX_EVENTS:
        failures.append((cid, name, f"trace hit MAX_EVENTS={MAX_EVENTS} (truncated!)"))
        print(f"  [FAIL] #{cid:02d} {name:28s} TRUNCATED at {n_ev}")
        continue

    # Extract 3 ROIs (between _ct_roi_begin and _ct_roi_end)
    rois_pc = []
    rois_mem = []
    in_roi = False
    cur_pc = []
    cur_mem = []

    for magic, kind, flags, _vcpu, _res, pc, addr, _paddr, _val in EVT_STRUCT.iter_unpack(data[:n_ev * 48]):
        if magic != QEMU_EVT_MAGIC:
            continue
        if kind == QEMU_EV_INSN:
            if pc == roi_begin:
                in_roi = True
                cur_pc = []
                cur_mem = []
                continue
            elif pc == roi_end:
                if in_roi:
                    rois_pc.append(cur_pc)
                    rois_mem.append(cur_mem)
                    in_roi = False
                continue
            if in_roi:
                cur_pc.append(pc)
        elif kind == QEMU_EV_MEM and in_roi and check_mem:
            cur_mem.append((pc, addr, flags & 0xF1))

    if len(rois_pc) != 3:
        failures.append((cid, name, f"expected 3 ROIs, got {len(rois_pc)}"))
        print(f"  [FAIL] #{cid:02d} {name:28s} expected 3 ROIs, got {len(rois_pc)}")
        continue

    # Compare Secret A vs B and Secret A vs C
    err = None
    for s_idx, s_lbl in ((1, "B"), (2, "C")):
        pc0, pcs = rois_pc[0], rois_pc[s_idx]
        if pc0 != pcs:
            # Find first divergence
            mlen = min(len(pc0), len(pcs))
            div_i = next((i for i in range(mlen) if pc0[i] != pcs[i]), mlen)
            p0 = resolve_pc(pc0[div_i]) if div_i < len(pc0) else "EOF"
            ps = resolve_pc(pcs[div_i]) if div_i < len(pcs) else "EOF"
            prev = resolve_pc(pc0[div_i - 1]) if div_i > 0 else "START"
            err = f"PC DIVERGENCE A vs {s_lbl} at insn #{div_i} (lenA={len(pc0)} len{s_lbl}={len(pcs)}): prev={prev} A={p0} {s_lbl}={ps}"
            break
        if check_mem:
            m0, ms = rois_mem[0], rois_mem[s_idx]
            if m0 != ms:
                mlen = min(len(m0), len(ms))
                div_i = next((i for i in range(mlen) if m0[i] != ms[i]), mlen)
                a0 = m0[div_i] if div_i < len(m0) else None
                as_ = ms[div_i] if div_i < len(ms) else None
                pc_str = resolve_pc(a0[0]) if a0 else "EOF"
                err = f"MEM-ADDR DIVERGENCE A vs {s_lbl} at mem #{div_i} (lenA={len(m0)} len{s_lbl}={len(ms)}): pc={pc_str} A={a0} {s_lbl}={as_}"
                break

    mode = "PC+MEM" if check_mem else "PC-ONLY"
    if err:
        failures.append((cid, name, err))
        print(f"  [FAIL] #{cid:02d} {name:28s} [{mode:7s}] {err}")
    else:
        print(f"  [PASS] #{cid:02d} {name:28s} [{mode:7s}] insns={len(rois_pc[0]):8d} mem={len(rois_mem[0]):8d} (A==B==C)")

if failures:
    print(f"\nPART A FAILED: {len(failures)}/{len(CASES)} primitives had divergences!")
    for cid, name, err in failures:
        print(f"  - #{cid:02d} {name}: {err}")
    sys.exit(1)

print(f"\n[PASS] Part A ({sys.argv[5]}): primitives={len(CASES)}, inputs per primitive=3, trace divergences=0")
PY

# The remaining checks cover the entire harness once, regardless of sharding.
if [[ $GROUP != all && $GROUP != ct-1 ]]; then exit 0; fi

echo ""
echo "=== [2/4] Part B — Post-Call Stack [rsp-4096, rsp) & Scratch Secret-Residue Scanner ==="
SCRUB_OUT="$("$SCRATCH/ct_harness" 99 2>&1 || true)"
echo "$SCRUB_OUT"
if ! echo "$SCRUB_OUT" | grep -q '^SCRUB_ALL_OK$'; then
	echo "[FAIL] Part B: secret residue detected on stack or scratch buffer!" >&2
	exit 1
fi
echo "[PASS] Part B: 0 secret-residue words across all 56 primitives (stack + scrypt work + mlkem scratch)"

echo ""
echo "=== [3/4] Part C — Defogger Live Runtime Contract Verification (defogger-check live --poison 512) ==="
for sym in eq sha3_256 hash aead128_seal aead128_open seal open seal_128 open_128; do
	OUT="$("$SCRATCH/defogger-check" live --sym "$sym" --poison 512 "$SCRATCH/crypto_contract_live.defogger" "$SCRATCH/crypto_contract_live" 2>&1)"
	SUM="$(echo "$OUT" | grep '^contract summary:' || true)"
	if ! echo "$SUM" | grep -qE 'activations=[1-9][0-9]* ok=[1-9][0-9]* violations=0 inconclusive=0'; then
		echo "  [FAIL] crypto contract live --sym $sym: $OUT" >&2
		exit 1
	fi
	echo "  [PASS] crypto::$sym — $SUM"
done
for sym in enc_scratch_size encode_quantum decode_quantum; do
	OUT="$("$SCRATCH/defogger-check" live --sym "$sym" --poison 512 "$SCRATCH/corphish_contract_live.defogger" "$SCRATCH/corphish_contract_live" 2>&1)"
	SUM="$(echo "$OUT" | grep '^contract summary:' || true)"
	if ! echo "$SUM" | grep -qE 'activations=[1-9][0-9]* ok=[1-9][0-9]* violations=0 inconclusive=0'; then
		echo "  [FAIL] corphish contract live --sym $sym: $OUT" >&2
		exit 1
	fi
	echo "  [PASS] corphish::$sym — $SUM"
done
echo "[PASS] Part C: 0 runtime contract violations, 0 inconclusive across all 12 crypto & Corphish routines"

echo ""
echo "=== [4/4] Part D — Defogger Live Hardware PMU Profile (perf stat) ==="
# Probe the OS independently of Defogger. Containers can deny perf_event_open
# and hosted VMs may expose no hardware counters. Never ignore a tool failure.
PMU_UNAVAILABLE=$(python3 - <<'PY'
import ctypes, errno, os, struct

libc = ctypes.CDLL(None, use_errno=True)
for event in (0, 1):  # PERF_TYPE_HARDWARE: cycles, instructions
    attr = ctypes.create_string_buffer(64)
    struct.pack_into('=IIQ', attr, 0, 0, len(attr), event)
    struct.pack_into('=Q', attr, 40, (1 << 5) | (1 << 6))  # exclude kernel and hypervisor
    fd = libc.syscall(298, attr, 0, -1, -1, 0)  # Linux x86-64 perf_event_open
    if fd < 0:
        err = ctypes.get_errno()
        if err in (errno.EPERM, errno.EACCES, errno.ENOENT, errno.ENODEV, errno.ENOSYS, errno.EOPNOTSUPP):
            print(os.strerror(err))
            break
        raise OSError(err, os.strerror(err))
    os.close(fd)
PY
)
if [ -n "$PMU_UNAVAILABLE" ]; then
	echo "[SKIP] Part D: hardware counters unavailable: $PMU_UNAVAILABLE"
	exit 0
fi
PMU_CRYPTO="$("$DEFOGGER" -e "perf stat -- $SCRATCH/ct_harness 101" 2>&1)"
PMU_CORPHISH="$("$DEFOGGER" -e "perf stat -- $SCRATCH/corphish_harness 50" 2>&1)"
python3 - "$PMU_CRYPTO" "$PMU_CORPHISH" <<'PY'
import re, sys

for label, out in (("crypto", sys.argv[1]), ("corphish", sys.argv[2])):
    assert "PERF_STAT:" in out, f"missing PERF_STAT in {label}:\n{out}"
    vals = {}
    for m in re.finditer(r"^\s*(\d+)=(\d+)\s*$", out, re.M):
        vals[int(m.group(1))] = int(m.group(2))
    cyc = vals.get(0, 0)
    ins = vals.get(1, 0)
    br  = vals.get(2, 0)
    bm  = vals.get(3, 0)
    assert cyc > 0 and ins > 0, f"zero PMU counters for {label}: {vals}\n{out}"
    ipc = ins / cyc
    bmr = (100.0 * bm / br) if br > 0 else 0.0
    print(f"  [PASS] {label:8s}: cycles={cyc:,}  insns={ins:,}  IPC={ipc:.2f}  branches={br:,}  branch_misses={bm:,} ({bmr:.2f}%)")
PY
echo "[PASS] Part D: Clean hardware PMU capture on crypto & Corphish workloads"
echo ""
echo "=== ALL 4 PARTS PASSED: 100% CT, 0 Stack/Scratch Leaks, 0 Contract Violations, Clean PMU ==="
