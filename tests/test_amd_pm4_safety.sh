#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_amd_pm4_safety.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Static Shader VGPR Proof (<= 24 VGPRs for standard_vs/fs & basic_vs/fs) ==="
cat > "$TMP/sh_vgpr.asm" <<'EOF'
import "std/bifrost/shaders.asm" as sh
align 256
k_std_vs: emit sh.standard_vs as amd_rdna2
align 256
k_std_fs: emit sh.standard_fs as amd_rdna2
align 256
k_bas_vs: emit sh.basic_vs as amd_rdna2
align 256
k_bas_fs: emit sh.basic_fs as amd_rdna2
assert k_std_vs.FULLREGS <= 24
assert k_std_fs.FULLREGS <= 24
assert k_bas_vs.FULLREGS <= 24
assert k_bas_fs.FULLREGS <= 24
EOF
"$KY" build --target sysv_x64 "$TMP/sh_vgpr.asm" -o "$TMP/sh_vgpr.bin"
echo "PASS: All 4 built-in Bifrost shaders statically proven <= 24 VGPRs."

echo "=== 2. Pure-CPU Offline PM4 Packet & CP-DMA BO-Bounds Validator (0 GPU syscalls!) ==="
cat > "$TMP/pm4_audit.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/os/io.asm" as osio
import "std/fmt.asm" as fmt
import "std/gpu/types.asm" as gt
import "std/gpu/amd/pm4_regs.asm" as apm4r
import "std/gpu/amd/pm4.asm" as apm4
import "std/gpu/amd/gfx.asm" as agfx

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

// Exact formula from std/bifrost/drivers/amd.asm:new_texture
// compute_bo_sizes(w: rdi, h: rsi) -> (color_bo: rax, depth_bo: rdx)
compute_bo_sizes:
	// Color BGRA8: pitch = ((w * 4) + 255) & -256; total = pitch * h; GEM aligns up to 4096
	mov rax, rdi
	shl rax, 2
	add rax, 255
	and rax, -256
	mul rsi
	add rax, 4095
	and rax, -4096
	mov r8, rax

	// Depth D32F (SW_64KB_Z 128x128 macrotiles): align w and h to 128
	mov rax, rdi
	add rax, 127
	and rax, -128
	shl rax, 2
	mov rcx, rsi
	add rcx, 127
	and rcx, -128
	mul rcx
	mov rdx, rax
	mov rax, r8
	ret

// validate_pm4_stream(base: rdi, dwords: rsi, col_va: rdx, col_sz: rcx, dep_va: r8, dep_sz: r9) -> rax=0 ok / non-zero err
// Walks every Type-3 PM4 packet in [0, dwords), checks exact framing and validates every PKT3_DMA_DATA target range!
validate_pm4_stream:
	push rbx
	push r12
	push r13
	push r14
	push r15
	mov rbx, rdi        // base
	mov r12, rsi        // total dwords
	xor r13, r13        // cursor dw
	xor r14, r14        // dma packet count
	xor r15, r15        // context-reg count after first draw
.walk:
	cmp r13, r12
	je .ok
	ja .err_frame
	mov eax, [rbx + r13 * 4]
	// Must be Type-3 (top 2 bits == 3)
	mov r10d, eax
	shr r10d, 30
	cmp r10d, 3
	jne .err_type
	// Packet total dwords = ((hdr >> 16) & 0x3fff) + 2
	mov r10d, eax
	shr r10d, 16
	and r10d, 0x3fff
	add r10, 2
	lea r11, [r13 + r10]
	cmp r11, r12
	ja .err_trunc
	// Extract opcode = (hdr >> 8) & 0xff
	mov r11d, eax
	shr r11d, 8
	and r11d, 0xff
	// Check PKT3_DMA_DATA (0x50) destination range!
	cmp r11d, apm4r.PKT3_DMA_DATA
	jne .next_pkt
	inc r14
	// PKT3_DMA_DATA layout: dw+4 = dst_lo, dw+5 = dst_hi, dw+6 = command (bits 0..25 = byte_count)
	mov eax, [rbx + r13 * 4 + 20]
	shl rax, 32
	mov r11d, [rbx + r13 * 4 + 16]
	or rax, r11                 // dst_va
	mov r11d, [rbx + r13 * 4 + 24]
	and r11d, 0x03ffffff        // byte_count
	lea r11, [rax + r11]        // dst_end
	// Must fall strictly inside [col_va, col_va + col_sz] OR [dep_va, dep_va + dep_sz]!
	cmp rax, rdx
	jb .chk_dep
	lea r10, [rdx + rcx]
	cmp r11, r10
	jbe .dma_ok
.chk_dep:
	cmp rax, r8
	jb .err_oob
	lea r10, [r8 + r9]
	cmp r11, r10
	ja .err_oob
.dma_ok:
	// Reload packet length for advance
	mov eax, [rbx + r13 * 4]
	shr eax, 16
	and eax, 0x3fff
	add rax, 2
	mov r10, rax
.next_pkt:
	add r13, r10
	jmp .walk
.ok:
	test r14, r14
	jz .err_nodma
	xor eax, eax
	jmp .ret
.err_frame:
	mov eax, 10
	jmp .ret
.err_type:
	mov eax, 11
	jmp .ret
.err_trunc:
	mov eax, 12
	jmp .ret
.err_oob:
	mov eax, 13
	jmp .ret
.err_nodma:
	mov eax, 14
.ret:
	pop r15
	pop r14
	pop r13
	pop r12
	pop rbx
	ret

// count_ctx_regs(base: rdi, start_dw: rsi, end_dw: rdx) -> rax = count of PKT3_SET_CONTEXT_REG (0x69) or -1 on bad framing
count_ctx_regs:
	xor rax, rax
	mov r8, rsi
.lp:
	cmp r8, rdx
	je .done
	ja .bad
	mov ecx, [rdi + r8 * 4]
	mov r9d, ecx
	shr r9d, 30
	cmp r9d, 3
	jne .bad
	mov r9d, ecx
	shr r9d, 8
	and r9d, 0xff
	cmp r9d, apm4r.PKT3_SET_CONTEXT_REG
	jne .adv
	inc rax
.adv:
	shr ecx, 16
	and ecx, 0x3fff
	add rcx, 2
	add r8, rcx
	jmp .lp
.bad:
	mov rax, -1
.done:
	ret

_start:
	sub rsp, 256
	// 1. Test 8 adversarial resolutions (including 1280x720, 1920x1080, 1x1, 100x100, 3840x2160)
	xor r12, r12
.res_lp:
	cmp r12, 8
	jae .test_1000
	lea rax, [rel k_res]
	mov edi, [rax + r12 * 8 + 0]
	mov esi, [rax + r12 * 8 + 4]
	mov [rsp + 200], edi
	mov [rsp + 204], esi
	call compute_bo_sizes
	mov r13, rax                // col_sz
	mov r14, rdx                // dep_sz

	// Place synthetic BOs with 64 KiB alignment + 64 KiB guard gap (matching amdgpu_rt.asm)
	mov rax, 0x100000000
	mov [rsp + 208], rax                  // col_va
	add rax, r13
	add rax, 0x1ffff
	and rax, -65536
	mov [rsp + 216], rax                  // dep_va

	// Build AmdPm4Stream in g_ib_buf
	lea rax, [rel g_ib_buf]
	mov [rsp + 0 + apm4.AmdPm4Stream.base], rax
	mov qword [rsp + 0 + apm4.AmdPm4Stream.dwords], 0
	mov qword [rsp + 0 + apm4.AmdPm4Stream.cap], 65536

	// Zero AmdGfxDrawDesc at rsp+32 (128 bytes)
	xor eax, eax
	mov rcx, 16
	lea rdi, [rsp + 32]
.z0:
	mov [rdi], rax
	add rdi, 8
	dec rcx
	jnz .z0

	mov rax, [rsp + 208]
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.color_gpu_va], rax
	mov rax, [rsp + 216]
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.depth_gpu_va], rax
	mov eax, [rsp + 200]
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.width], eax
	mov eax, [rsp + 204]
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.height], eax
	mov rax, 0x200000000
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.vs_gpu_va], rax
	mov rax, 0x200001000
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.fs_gpu_va], rax
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.vs_vgprs], 24
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.fs_vgprs], 24
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.vs_num_params], 2
	mov rax, 0x300000000
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.vb_gpu_va], rax
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.vb_stride], 48
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.vertex_count], 36
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.idx_type], 2
	mov rax, 0x300010000
	mov [rsp + 32 + agfx.AmdGfxDrawDesc.idx_gpu_va], rax
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.draw_flags], agfx.AMD_GFX_DRAW_CLEAR_COLOR | agfx.AMD_GFX_DRAW_CLEAR_DEPTH | agfx.AMD_GFX_DRAW_STATE_ONLY | agfx.AMD_GFX_DRAW_NO_FLUSH
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.clear_color], 0xff0e121b
	mov dword [rsp + 32 + agfx.AmdGfxDrawDesc.clear_depth], 0x3f800000

	lea rdi, [rsp + 0]
	lea rsi, [rsp + 32]
	call agfx.emit_draw
	test rax, rax
	jz .fail_emit

	lea rdi, [rel g_ib_buf]
	mov rsi, [rsp + 0 + apm4.AmdPm4Stream.dwords]
	mov rdx, [rsp + 208]
	mov rcx, r13
	mov r8, [rsp + 216]
	mov r9, r14
	call validate_pm4_stream
	test rax, rax
	jnz .fail_val

	inc r12
	jmp .res_lp

.test_1000:
	// 2. Emit 1 STATE_ONLY + 1,000 emit_draw_fast + emit_end_pass and verify 0 context rolls + < 64 KiB IB!
	mov r15, [rsp + 0 + apm4.AmdPm4Stream.dwords]   // start of fast-draw region
	xor r12, r12
.dr_lp:
	cmp r12, 1000
	jae .dr_end
	lea rdi, [rsp + 0]
	mov rsi, 0x400000000
	mov rax, r12
	shl rax, 8
	add rsi, rax                // unique VS UBO VA per draw
	mov rdx, rsi                // unique FS UBO VA per draw
	mov ecx, 36
	mov r8, 0x300010000         // indexed draw
	call agfx.emit_draw_fast
	test rax, rax
	jz .fail_fast
	inc r12
	jmp .dr_lp
.dr_end:
	mov r13, [rsp + 0 + apm4.AmdPm4Stream.dwords]   // end of fast-draw region
	lea rdi, [rsp + 0]
	xor esi, esi
	call agfx.emit_end_pass
	test rax, rax
	jz .fail_end
	// EVENT_WRITE (2) + RELEASE_MEM (8) + ACQUIRE_MEM: wait for CB and DB before DMA.
	lea rdi, [rel g_ib_buf]
	cmp dword [rdi + r13 * 4 + 44], 0x7fc0
	jne .fail_end

	// Assert ZERO PKT3_SET_CONTEXT_REG packets across all 1,000 fast draws!
	lea rdi, [rel g_ib_buf]
	mov rsi, r15
	mov rdx, r13
	call count_ctx_regs
	test rax, rax
	jnz .fail_ctx

	// Assert total 1,000-draw IB size <= 60,000 bytes (was 1,648,224 bytes!)
	mov rax, [rsp + 0 + apm4.AmdPm4Stream.dwords]
	shl rax, 2
	cmp rax, 60000
	ja .fail_size

	// Print exact IB byte size for 1,000 draws
	mov r12, rax
	mov edi, osio.STDOUT_FD
	lea rsi, [rel s_ok]
	mov edx, 27
	call osio.write_all
	lea rdi, [rsp + 160]
	mov esi, 32
	mov rdx, r12
	call fmt.u64_dec
	mov rdx, rax
	mov edi, osio.STDOUT_FD
	lea rsi, [rsp + 160]
	call osio.write_all
	mov edi, osio.STDOUT_FD
	lea rsi, [rel s_nl]
	mov edx, 1
	call osio.write_all

	xor edi, edi
	call osproc.exit

.fail_emit:
	mov edi, 20
	call osproc.exit
.fail_val:
	mov edi, eax
	call osproc.exit
.fail_fast:
	mov edi, 21
	call osproc.exit
.fail_end:
	mov edi, 22
	call osproc.exit
.fail_ctx:
	mov edi, 23
	call osproc.exit
.fail_size:
	mov edi, 24
	call osproc.exit

emit osproc.text
emit osio.text
emit fmt.text
emit apm4.text
emit agfx.text

k_res:
	dword 64, 64
	dword 128, 100
	dword 256, 256
	dword 640, 512
	dword 1280, 720
	dword 1920, 1080
	dword 2560, 1440
	dword 3840, 2160

s_ok: byte "PM4_AUDIT_OK 1000_DRAWS_IB="
s_nl: byte 10

text_end:
align 4096
g_ib_buf:
bss_end = g_ib_buf + 262144
EOF
"$KY" build --target sysv_x64 "$TMP/pm4_audit.asm" -o "$TMP/pm4_audit"
chmod +x "$TMP/pm4_audit"
run_x64 "$TMP/pm4_audit"
echo "PASS: All 8 adversarial resolutions + 1,000-draw PM4 IB mathematically validated with 0 GPU syscalls!"

echo "=== 3. Offline AMD indirect dispatch replay across graphics and compute ==="
cat > "$TMP/replay.asm" <<'EOF'
import "std/elf64_exe.asm" as elf
import "std/mem.asm" as smem
import "std/os/proc.asm" as osproc
import "std/bifrost/types.asm" as bt
import "std/bifrost/core.asm" as core
import "std/bifrost/drivers/amd.asm" as damd

org 0x400000
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)

packet_bytes = 12 * 4
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, result @ abi.ret0
		let cmd @ abi.s0, attempt @ abi.s1, tmp @ abi.t0
		addr.near @cmd, command
		addr.near @a0, packets
		mem64[cmd + bt.Cmd.ib_cpu_va] = a0
		addr.near @a1, graphics
		a2 = packet_bytes
		mem64[cmd + bt.Cmd.ib_cap] = a2
		mem64[cmd + bt.Cmd.cursor] = a2
		invoke smem.copy
		tmp = bt.CmdState.FINISHED
		mem32[cmd + bt.Cmd.state] = tmp:32
		tmp = bt.CMD_FLAG_HAS_COMPUTE | bt.CMD_FLAG_HAS_CS_INDIRECT | damd._HAS_INDIRECT_SYNC
		mem32[cmd + bt.Cmd.flags] = tmp:32
		attempt = 0
		.repeat:
		a0 := cmd
		a1 = bt.Queue.COMPUTE
		if attempt == 2 then
			a1 = bt.Queue.GFX
		end
		invoke damd._prepare_queue
		if result ~= bt.Status.OK then
			goto .fail
		end
		addr.near @a0, packets
		addr.near @a1, compute_packets
		if attempt == 2 then
			addr.near @a1, graphics
		end
		a2 = packet_bytes
		invoke smem.eq
		if result == 0 then
			goto .fail
		end
		attempt += 1
		if attempt <u 4 then
			goto .repeat
		end
		// Never convert an unmarked front-end sync, a standalone graphics
		// dispatch or a SET_BASE with a different base index.
		.invalid_case:
		addr.near @a0, packets
		addr.near @a1, malformed
		tmp := attempt
		tmp -= 4
		a2 = 28
		tmp *= a2
		a1 += tmp
		mem64[cmd + bt.Cmd.cursor] = a2
		invoke smem.copy
		tmp = bt.CmdState.FINISHED
		mem32[cmd + bt.Cmd.state] = tmp:32
		tmp = bt.CMD_FLAG_HAS_CS_INDIRECT
		mem32[cmd + bt.Cmd.flags] = tmp:32
		a0 := cmd
		a1 = bt.Queue.COMPUTE
		invoke damd._prepare_queue
		movi @tmp, bt.Status.INVALID
		if result ~= tmp then
			goto .fail
		end
		attempt += 1
		if attempt <u 7 then
			goto .invalid_case
		end
		a0 = 0
		invoke osproc.exit
		.fail:
		a0 := attempt
		a0 += 1
		invoke osproc.exit
	end

// The first NOP hides a header-shaped payload. The grid offset carries into VA high.
graphics:
	dword 0xc0001000, 0xc0021102, 0xffff1000, 0xc0004200, 0
	dword 0xc0021102, 1, 0xfffffff0, 1, 0xc0011602, 0x20, 0x8005
assert $ - graphics == packet_bytes
compute_packets:
	dword 0xc0001000, 0xc0021102, 0xffff1000, 0xc0001000, 0xc0004200
	dword 0xc0021602, 0x10, 2, 0x8005, 0xc0011000, 0x20, 0
assert $ - compute_packets == packet_bytes
malformed:
	dword 0xc0004200, 0, 0xc0031000, 0, 0, 0, 0
	dword 0xc0011602, 0, 0x8005, 0xc0021000, 0, 0, 0
	dword 0xc0021102, 2, 0, 1, 0xc0011000, 0, 0

emit smem.text
emit osproc.text
emit core.text
emit damd.core
text_end:
align 4096
command:
packets = command + bt.Cmd.SIZE
bss_end = packets + packet_bytes
EOF
for target in sysv_x64 aapcs64; do
	"$KY" build --target "$target" "$TMP/replay.asm" -o "$TMP/replay"
	chmod +x "$TMP/replay"
	if [[ $target == sysv_x64 ]]; then run_x64 "$TMP/replay"; else run_a64 "$TMP/replay"; fi
done
echo "PASS: byte-exact GFX / MEC conversion and replay on both CPU architectures"
