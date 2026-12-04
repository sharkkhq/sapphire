// std/os/win32_bufio.asm — Layer 2: Dual-Arch Buffered I/O over Win32 HANDLEs (WinBufWriter, WinBufReader)
// Targets: `win64_a64` and `win64_x64`.
// Dependencies: Layer 0 (std/abi/win32.asm). Zero hidden mutable globals, caller-owned buffers.
// Emits 0 bytes on import. Caller emits regions explicitly:
//   .text  -> emit wbio.text
//   IAT    -> emit wbio.iat
//   IDT    -> emit wbio.idt
//   .rdata -> emit wbio.rdata

import "../abi/win32.asm" as w32

if_arch x86
    bits 64
end

WBUF_ENOSPC = -28

struct WinBufWriter, layout=c
    handle: u64
    buf:    u64
    cap:    u64
    len:    u64
end
assert WinBufWriter.SIZE == 32
assert WinBufWriter.handle == 0
assert WinBufWriter.buf == 8
assert WinBufWriter.cap == 16
assert WinBufWriter.len == 24

struct WinBufReader, layout=c
    handle:  u64
    buf:     u64
    cap:     u64
    pos:     u64
    end_pos: u64
end
assert WinBufReader.SIZE == 40
assert WinBufReader.handle == 0
assert WinBufReader.buf == 8
assert WinBufReader.cap == 16
assert WinBufReader.pos == 24
assert WinBufReader.end_pos == 32

// ============================================================================
// Contracts
// ============================================================================
contract iat_WriteFile
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract iat_ReadFile
    callback
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract iat_GetLastError
    callback
    inputs    none
    outputs   abi.ret0
    clobbers  abi.volatile, flags
    stack_max 0
    stack_net 0
end

contract bw_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract bw_flush
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract bw_write
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

contract bw_write_byte
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 352
    stack_net 0
end

contract bw_write_cstr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 256
    stack_net 0
end

contract br_init
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   none
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract br_read
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 128
    stack_net 0
end

contract br_read_line
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.volatile, abi.lr, flags
    stack_max 160
    stack_net 0
end

// ============================================================================
// Implementation Region
// ============================================================================
region text, align=16

// bw_init(arg0=bw*, arg1=handle, arg2=buf, arg3=cap)
align 16
bw_init:
    do native
        let bw @ abi.arg0, h @ abi.arg1, buf @ abi.arg2, cap @ abi.arg3
        let z @ abi.t0
        mem64[bw + WinBufWriter.handle] = h
        mem64[bw + WinBufWriter.buf] = buf
        mem64[bw + WinBufWriter.cap] = cap
        z = 0
        mem64[bw + WinBufWriter.len] = z
    end
    ret

// br_init(arg0=br*, arg1=handle, arg2=buf, arg3=cap)
align 16
br_init:
    do native
        let br @ abi.arg0, h @ abi.arg1, buf @ abi.arg2, cap @ abi.arg3
        let z @ abi.t0
        mem64[br + WinBufReader.handle] = h
        mem64[br + WinBufReader.buf] = buf
        mem64[br + WinBufReader.cap] = cap
        z = 0
        mem64[br + WinBufReader.pos] = z
        mem64[br + WinBufReader.end_pos] = z
    end
    ret

if_arch aarch64

// bw_flush(x0=bw*) -> x0=0 on success, -1 on error (shifts unwritten bytes to buf[0..rem))
align 4
bw_flush:
    frame save x29, x30, x19..x22, locals(written: u32) align 16
        mov x19, x0
        ldr x22, [x19, WinBufWriter.len]
        cbz x22, .bf_ok
        ldr x20, [x19, WinBufWriter.buf]
        mov x21, 0                      // off
    .bf_lp:
        cbz x22, .bf_clr
        str wzr, [sp, frame.written]
        movi x9, 0x40000000
        cmp x22, x9
        csel x2, x22, x9, lo
        ldr x0, [x19, WinBufWriter.handle]
        add x1, x20, x21
        add x3, sp, frame.written
        mov x4, 0
        call [iat_WriteFile] using x8
        cbz w0, .bf_err
        ldr w9, [sp, frame.written]
        cbz w9, .bf_err
        add x21, x21, x9
        sub x22, x22, x9
        b .bf_lp
    .bf_err:
        cbz x21, .bf_fail
        mov x9, 0
    .bf_sh:
        cmp x9, x22
        b.hs .bf_sh_done
        add x10, x21, x9
        ldrb w11, [x20, x10]
        strb w11, [x20, x9]
        add x9, x9, 1
        b .bf_sh
    .bf_sh_done:
        str x22, [x19, WinBufWriter.len]
    .bf_fail:
        mov x0, -1
        b .bf_ret
    .bf_clr:
        str xzr, [x19, WinBufWriter.len]
    .bf_ok:
        mov x0, 0
    .bf_ret:
    end
    ret

// bw_write(x0=bw*, x1=src, x2=len) -> x0=len on success, -1 on error
align 4
bw_write:
    cbz x2, .bww_zero
    frame save x29, x30, x19..x24, locals(written: u32) align 16
        mov x19, x0                     // bw
        mov x20, x1                     // src
        mov x21, x2                     // total
        ldr x9,  [x19, WinBufWriter.len]
        ldr x10, [x19, WinBufWriter.cap]
        sub x11, x10, x9                // avail
        cmp x21, x11
        b.hi .bww_no_fit

        // Fast path: fits in remaining buffer space
        ldr x12, [x19, WinBufWriter.buf]
        add x12, x12, x9
        mov x13, 0
    .bww_cp1:
        cmp x13, x21
        b.hs .bww_cp1_d
        ldrb w14, [x20, x13]
        strb w14, [x12, x13]
        add x13, x13, 1
        b .bww_cp1
    .bww_cp1_d:
        add x9, x9, x21
        str x9, [x19, WinBufWriter.len]
        mov x0, x21
        b .bww_ret

    .bww_no_fit:
        cmp x21, x10
        b.hs .bww_direct
        // Fill remaining space, flush, buffer remainder
        ldr x12, [x19, WinBufWriter.buf]
        add x12, x12, x9
        mov x13, 0
    .bww_cp2:
        cmp x13, x11
        b.hs .bww_cp2_d
        ldrb w14, [x20, x13]
        strb w14, [x12, x13]
        add x13, x13, 1
        b .bww_cp2
    .bww_cp2_d:
        str x10, [x19, WinBufWriter.len]
        sub x22, x21, x11               // rem
        add x20, x20, x11
        mov x0, x19
        bl bw_flush
        cmp x0, 0
        b.lt .bww_ret
        ldr x12, [x19, WinBufWriter.buf]
        mov x13, 0
    .bww_cp3:
        cmp x13, x22
        b.hs .bww_cp3_d
        ldrb w14, [x20, x13]
        strb w14, [x12, x13]
        add x13, x13, 1
        b .bww_cp3
    .bww_cp3_d:
        str x22, [x19, WinBufWriter.len]
        mov x0, x21
        b .bww_ret

    .bww_direct:
        cbz x9, .bww_dgo
        mov x0, x19
        bl bw_flush
        cmp x0, 0
        b.lt .bww_ret
    .bww_dgo:
        mov x22, x21                    // rem
    .bww_dlp:
        cbz x22, .bww_dok
        str wzr, [sp, frame.written]
        movi x9, 0x40000000
        cmp x22, x9
        csel x2, x22, x9, lo
        ldr x0, [x19, WinBufWriter.handle]
        mov x1, x20
        add x3, sp, frame.written
        mov x4, 0
        call [iat_WriteFile] using x8
        cbz w0, .bww_derr
        ldr w9, [sp, frame.written]
        cbz w9, .bww_derr
        add x20, x20, x9
        sub x22, x22, x9
        b .bww_dlp
    .bww_derr:
        mov x0, -1
        b .bww_ret
    .bww_dok:
        mov x0, x21
    .bww_ret:
    end
    ret
.bww_zero:
    mov x0, 0
    ret

// bw_write_byte(x0=bw*, w1=byte) -> x0=1 or -1
align 4
bw_write_byte:
    ldr x9,  [x0, WinBufWriter.len]
    ldr x10, [x0, WinBufWriter.cap]
    cmp x9, x10
    b.hs .bwb_slow
    ldr x11, [x0, WinBufWriter.buf]
    strb w1, [x11, x9]
    add x9, x9, 1
    str x9, [x0, WinBufWriter.len]
    mov x0, 1
    ret
.bwb_slow:
    frame save x29, x30, x19, x20, locals(tmp_b: u8) align 16
        mov x19, x0
        mov w20, w1
        ldr x10, [x19, WinBufWriter.cap]
        cbnz x10, .bwb_fl
        strb w20, [sp, frame.tmp_b]
        mov x0, x19
        add x1, sp, frame.tmp_b
        mov x2, 1
        bl bw_write
        b .bwb_ret
    .bwb_fl:
        mov x0, x19
        bl bw_flush
        cmp x0, 0
        b.lt .bwb_ret
        ldr x11, [x19, WinBufWriter.buf]
        strb w20, [x11]
        mov x9, 1
        str x9, [x19, WinBufWriter.len]
        mov x0, 1
    .bwb_ret:
    end
    ret

// bw_write_cstr(x0=bw*, x1=cstr) -> x0=bytes_written or -1
align 4
bw_write_cstr:
    mov x2, 0
.bwc_lp:
    ldrb w9, [x1, x2]
    cbz w9, .bwc_go
    add x2, x2, 1
    b .bwc_lp
.bwc_go:
    b bw_write

// br_read(x0=br*, x1=dst, x2=len) -> x0=bytes_read, 0=EOF, -1=error
align 4
br_read:
    cbz x2, .brr_z
    frame save x29, x30, x19..x21, locals(nread: u32) align 16
        mov x19, x0                     // br
        mov x20, x1                     // dst
        mov x21, x2                     // want
        ldr x9,  [x19, WinBufReader.pos]
        ldr x10, [x19, WinBufReader.end_pos]
        cmp x9, x10
        b.hs .brr_refill
        sub x11, x10, x9                // avail
        cmp x21, x11
        csel x11, x21, x11, lo          // take = min(want, avail)
        ldr x12, [x19, WinBufReader.buf]
        add x12, x12, x9
        mov x13, 0
    .brr_cp1:
        cmp x13, x11
        b.hs .brr_cp1_d
        ldrb w14, [x12, x13]
        strb w14, [x20, x13]
        add x13, x13, 1
        b .brr_cp1
    .brr_cp1_d:
        add x9, x9, x11
        str x9, [x19, WinBufReader.pos]
        mov x0, x11
        b .brr_ret

    .brr_refill:
        str wzr, [sp, frame.nread]
        ldr x0, [x19, WinBufReader.handle]
        ldr x1, [x19, WinBufReader.buf]
        ldr x2, [x19, WinBufReader.cap]
        add x3, sp, frame.nread
        mov x4, 0
        call [iat_ReadFile] using x8
        cbnz w0, .brr_got
        call [iat_GetLastError] using x8
        cmp w0, w32.ERROR_BROKEN_PIPE
        b.eq .brr_eof
        b .brr_err
    .brr_got:
        ldr w10, [sp, frame.nread]
        cbz w10, .brr_eof
        cmp x21, x10
        csel x11, x21, x10, lo
        ldr x12, [x19, WinBufReader.buf]
        mov x13, 0
    .brr_cp2:
        cmp x13, x11
        b.hs .brr_cp2_d
        ldrb w14, [x12, x13]
        strb w14, [x20, x13]
        add x13, x13, 1
        b .brr_cp2
    .brr_cp2_d:
        str x11, [x19, WinBufReader.pos]
        str x10, [x19, WinBufReader.end_pos]
        mov x0, x11
        b .brr_ret
    .brr_eof:
        str xzr, [x19, WinBufReader.pos]
        str xzr, [x19, WinBufReader.end_pos]
        mov x0, 0
        b .brr_ret
    .brr_err:
        mov x0, -1
    .brr_ret:
    end
    ret
.brr_z:
    mov x0, 0
    ret

// br_read_line(x0=br*, x1=dst, x2=cap) -> x0=bytes_written (incl '\n'), 0=EOF, -28=ENOSPC, -1=error
align 4
br_read_line:
    frame save x29, x30, x19..x24, locals(nread: u32) align 16
        mov x19, x0                     // br
        mov x20, x1                     // dst
        mov x21, x2                     // cap
        mov x22, 0                      // written
        ldr x23, [x19, WinBufReader.pos]
        ldr x24, [x19, WinBufReader.end_pos]
    .brl_outer:
        cmp x23, x24
        b.lo .brl_scan
        str wzr, [sp, frame.nread]
        ldr x0, [x19, WinBufReader.handle]
        ldr x1, [x19, WinBufReader.buf]
        ldr x2, [x19, WinBufReader.cap]
        add x3, sp, frame.nread
        mov x4, 0
        call [iat_ReadFile] using x8
        cbnz w0, .brl_got
        call [iat_GetLastError] using x8
        cmp w0, w32.ERROR_BROKEN_PIPE
        b.eq .brl_eof
        b .brl_err
    .brl_got:
        ldr w24, [sp, frame.nread]
        cbz w24, .brl_eof
        mov x23, 0
    .brl_scan:
        ldr x9, [x19, WinBufReader.buf]
    .brl_in:
        cmp x23, x24
        b.hs .brl_outer
        cmp x22, x21
        b.hs .brl_nospc
        ldrb w10, [x9, x23]
        strb w10, [x20, x22]
        add x23, x23, 1
        add x22, x22, 1
        cmp w10, 10
        b.ne .brl_in
        str x23, [x19, WinBufReader.pos]
        str x24, [x19, WinBufReader.end_pos]
        mov x0, x22
        b .brl_ret
    .brl_nospc:
        str x23, [x19, WinBufReader.pos]
        str x24, [x19, WinBufReader.end_pos]
        mov x0, WBUF_ENOSPC
        b .brl_ret
    .brl_eof:
        str xzr, [x19, WinBufReader.pos]
        str xzr, [x19, WinBufReader.end_pos]
        mov x0, x22
        b .brl_ret
    .brl_err:
        str xzr, [x19, WinBufReader.pos]
        str xzr, [x19, WinBufReader.end_pos]
        mov x0, -1
    .brl_ret:
    end
    ret

elseif_arch x86_64

// bw_flush(rcx=bw*) -> rax=0 on success, -1 on error
align 16
bw_flush:
    frame save rbx, r12, r13, r14, outargs 48, locals(written: u32) align 16
        mov rbx, rcx
        mov r14, [rbx + WinBufWriter.len]
        test r14, r14
        jz .bf_ok
        mov r12, [rbx + WinBufWriter.buf]
        xor r13d, r13d                  // off
    .bf_lp:
        test r14, r14
        jz .bf_clr
        mov dword [rsp + frame.written], 0
        mov r8d, 0x40000000
        cmp r14, r8
        cmovb r8, r14
        mov rcx, [rbx + WinBufWriter.handle]
        lea rdx, [r12 + r13]
        lea r9, [rsp + frame.written]
        mov qword [rsp + 32], 0
        call [iat_WriteFile] // advise:contract iat_WriteFile
        test eax, eax
        jz .bf_err
        mov eax, [rsp + frame.written]
        test eax, eax
        jz .bf_err
        add r13, rax
        sub r14, rax
        jmp .bf_lp
    .bf_err:
        test r13, r13
        jz .bf_fail
        xor ecx, ecx
    .bf_sh:
        cmp rcx, r14
        jae .bf_sh_d
        lea rdx, [r13 + rcx]
        mov al, [r12 + rdx]
        mov [r12 + rcx], al
        add rcx, 1
        jmp .bf_sh
    .bf_sh_d:
        mov [rbx + WinBufWriter.len], r14
    .bf_fail:
        mov rax, -1
        jmp .bf_ret
    .bf_clr:
        mov qword [rbx + WinBufWriter.len], 0
    .bf_ok:
        xor eax, eax
    .bf_ret:
    end
    ret

// bw_write(rcx=bw*, rdx=src, r8=len) -> rax=len on success, -1 on error
align 16
bw_write:
    test r8, r8
    jz .bww_zero
    frame save rbx, rdi, rsi, r12, r13, r14, outargs 48, locals(written: u32) align 16
        mov rbx, rcx                    // bw
        mov r12, rdx                    // src
        mov r13, r8                     // total
        mov r9,  [rbx + WinBufWriter.len]
        mov r10, [rbx + WinBufWriter.cap]
        mov r11, r10
        sub r11, r9                     // avail
        cmp r13, r11
        ja .bww_no_fit

        mov rdi, [rbx + WinBufWriter.buf]
        add rdi, r9
        xor ecx, ecx
    .bww_cp1:
        cmp rcx, r13
        jae .bww_cp1_d
        mov al, [r12 + rcx]
        mov [rdi + rcx], al
        add rcx, 1
        jmp .bww_cp1
    .bww_cp1_d:
        add r9, r13
        mov [rbx + WinBufWriter.len], r9
        mov rax, r13
        jmp .bww_ret

    .bww_no_fit:
        cmp r13, r10
        jae .bww_direct
        mov rdi, [rbx + WinBufWriter.buf]
        add rdi, r9
        xor ecx, ecx
    .bww_cp2:
        cmp rcx, r11
        jae .bww_cp2_d
        mov al, [r12 + rcx]
        mov [rdi + rcx], al
        add rcx, 1
        jmp .bww_cp2
    .bww_cp2_d:
        mov [rbx + WinBufWriter.len], r10
        mov r14, r13
        sub r14, r11                    // rem
        add r12, r11
        mov rcx, rbx
        call bw_flush
        test rax, rax
        js .bww_ret
        mov rdi, [rbx + WinBufWriter.buf]
        xor ecx, ecx
    .bww_cp3:
        cmp rcx, r14
        jae .bww_cp3_d
        mov al, [r12 + rcx]
        mov [rdi + rcx], al
        add rcx, 1
        jmp .bww_cp3
    .bww_cp3_d:
        mov [rbx + WinBufWriter.len], r14
        mov rax, r13
        jmp .bww_ret

    .bww_direct:
        test r9, r9
        jz .bww_dgo
        mov rcx, rbx
        call bw_flush
        test rax, rax
        js .bww_ret
    .bww_dgo:
        mov r14, r13                    // rem
    .bww_dlp:
        test r14, r14
        jz .bww_dok
        mov dword [rsp + frame.written], 0
        mov r8d, 0x40000000
        cmp r14, r8
        cmovb r8, r14
        mov rcx, [rbx + WinBufWriter.handle]
        mov rdx, r12
        lea r9, [rsp + frame.written]
        mov qword [rsp + 32], 0
        call [iat_WriteFile] // advise:contract iat_WriteFile
        test eax, eax
        jz .bww_derr
        mov eax, [rsp + frame.written]
        test eax, eax
        jz .bww_derr
        add r12, rax
        sub r14, rax
        jmp .bww_dlp
    .bww_derr:
        mov rax, -1
        jmp .bww_ret
    .bww_dok:
        mov rax, r13
    .bww_ret:
    end
    ret
.bww_zero:
    xor eax, eax
    ret

// bw_write_byte(rcx=bw*, dl=byte) -> rax=1 or -1
align 16
bw_write_byte:
    mov r9,  [rcx + WinBufWriter.len]
    mov r10, [rcx + WinBufWriter.cap]
    cmp r9, r10
    jae .bwb_slow
    mov r11, [rcx + WinBufWriter.buf]
    mov [r11 + r9], dl
    add r9, 1
    mov [rcx + WinBufWriter.len], r9
    mov eax, 1
    ret
.bwb_slow:
    frame save rbx, r12, outargs 32, locals(tmp_b: u8) align 16
        mov rbx, rcx
        mov r12d, edx
        mov r10, [rbx + WinBufWriter.cap]
        test r10, r10
        jnz .bwb_fl
        mov [rsp + frame.tmp_b], r12b
        mov rcx, rbx
        lea rdx, [rsp + frame.tmp_b]
        mov r8d, 1
        call bw_write
        jmp .bwb_ret
    .bwb_fl:
        mov rcx, rbx
        call bw_flush
        test rax, rax
        js .bwb_ret
        mov r11, [rbx + WinBufWriter.buf]
        mov [r11], r12b
        mov qword [rbx + WinBufWriter.len], 1
        mov eax, 1
    .bwb_ret:
    end
    ret

// bw_write_cstr(rcx=bw*, rdx=cstr) -> rax=bytes_written or -1
align 16
bw_write_cstr:
    xor r8d, r8d
.bwc_lp:
    cmp byte [rdx + r8], 0
    je .bwc_go
    add r8, 1
    jmp .bwc_lp
.bwc_go:
    jmp bw_write

// br_read(rcx=br*, rdx=dst, r8=len) -> rax=bytes_read, 0=EOF, -1=error
align 16
br_read:
    test r8, r8
    jz .brr_z
    frame save rbx, rdi, rsi, r12, outargs 48, locals(nread: u32) align 16
        mov rbx, rcx                    // br
        mov rdi, rdx                    // dst
        mov r12, r8                     // want
        mov r9,  [rbx + WinBufReader.pos]
        mov r10, [rbx + WinBufReader.end_pos]
        cmp r9, r10
        jae .brr_refill
        mov r11, r10
        sub r11, r9                     // avail
        cmp r12, r11
        cmovb r11, r12                  // take = min(want, avail)
        mov rsi, [rbx + WinBufReader.buf]
        add rsi, r9
        xor ecx, ecx
    .brr_cp1:
        cmp rcx, r11
        jae .brr_cp1_d
        mov al, [rsi + rcx]
        mov [rdi + rcx], al
        add rcx, 1
        jmp .brr_cp1
    .brr_cp1_d:
        add r9, r11
        mov [rbx + WinBufReader.pos], r9
        mov rax, r11
        jmp .brr_ret

    .brr_refill:
        mov dword [rsp + frame.nread], 0
        mov rcx, [rbx + WinBufReader.handle]
        mov rdx, [rbx + WinBufReader.buf]
        mov r8,  [rbx + WinBufReader.cap]
        lea r9,  [rsp + frame.nread]
        mov qword [rsp + 32], 0
        call [iat_ReadFile] // advise:contract iat_ReadFile
        test eax, eax
        jnz .brr_got
        call [iat_GetLastError] // advise:contract iat_GetLastError
        cmp eax, w32.ERROR_BROKEN_PIPE
        je .brr_eof
        jmp .brr_err
    .brr_got:
        mov r10d, [rsp + frame.nread]
        test r10d, r10d
        jz .brr_eof
        mov r11, r10
        cmp r12, r11
        cmovb r11, r12
        mov rsi, [rbx + WinBufReader.buf]
        xor ecx, ecx
    .brr_cp2:
        cmp rcx, r11
        jae .brr_cp2_d
        mov al, [rsi + rcx]
        mov [rdi + rcx], al
        add rcx, 1
        jmp .brr_cp2
    .brr_cp2_d:
        mov [rbx + WinBufReader.pos], r11
        mov [rbx + WinBufReader.end_pos], r10
        mov rax, r11
        jmp .brr_ret
    .brr_eof:
        mov qword [rbx + WinBufReader.pos], 0
        mov qword [rbx + WinBufReader.end_pos], 0
        xor eax, eax
        jmp .brr_ret
    .brr_err:
        mov rax, -1
    .brr_ret:
    end
    ret
.brr_z:
    xor eax, eax
    ret

// br_read_line(rcx=br*, rdx=dst, r8=cap) -> rax=bytes_written, 0=EOF, -28=ENOSPC, -1=error
align 16
br_read_line:
    frame save rbx, rdi, rsi, r12, r13, r14, outargs 48, locals(nread: u32) align 16
        mov rbx, rcx                    // br
        mov rdi, rdx                    // dst
        mov r12, r8                     // cap
        xor r13d, r13d                  // written
        mov rsi, [rbx + WinBufReader.pos]
        mov r14, [rbx + WinBufReader.end_pos]
    .brl_outer:
        cmp rsi, r14
        jb .brl_scan
        mov dword [rsp + frame.nread], 0
        mov rcx, [rbx + WinBufReader.handle]
        mov rdx, [rbx + WinBufReader.buf]
        mov r8,  [rbx + WinBufReader.cap]
        lea r9,  [rsp + frame.nread]
        mov qword [rsp + 32], 0
        call [iat_ReadFile] // advise:contract iat_ReadFile
        test eax, eax
        jnz .brl_got
        call [iat_GetLastError] // advise:contract iat_GetLastError
        cmp eax, w32.ERROR_BROKEN_PIPE
        je .brl_eof
        jmp .brl_err
    .brl_got:
        mov r14d, [rsp + frame.nread]
        test r14d, r14d
        jz .brl_eof
        xor esi, esi
    .brl_scan:
        mov r9, [rbx + WinBufReader.buf]
    .brl_in:
        cmp rsi, r14
        jae .brl_outer
        cmp r13, r12
        jae .brl_nospc
        movzx eax, byte [r9 + rsi]
        mov [rdi + r13], al
        add rsi, 1
        add r13, 1
        cmp eax, 10
        jne .brl_in
        mov [rbx + WinBufReader.pos], rsi
        mov [rbx + WinBufReader.end_pos], r14
        mov rax, r13
        jmp .brl_ret
    .brl_nospc:
        mov [rbx + WinBufReader.pos], rsi
        mov [rbx + WinBufReader.end_pos], r14
        mov rax, WBUF_ENOSPC
        jmp .brl_ret
    .brl_eof:
        mov qword [rbx + WinBufReader.pos], 0
        mov qword [rbx + WinBufReader.end_pos], 0
        mov rax, r13
        jmp .brl_ret
    .brl_err:
        mov qword [rbx + WinBufReader.pos], 0
        mov qword [rbx + WinBufReader.end_pos], 0
        mov rax, -1
    .brl_ret:
    end
    ret

else
    assert 0
end

end

// ---- Composable PE32+ Import Regions for KERNEL32.dll ----
region iat, align=8
iat_wbio_start:
iat_WriteFile:    qword hn_WriteFile
iat_ReadFile:     qword hn_ReadFile
iat_GetLastError: qword hn_GetLastError
                  qword 0
end

region idt, align=4
    dword ilt_wbio, 0, 0, dll_wbio, iat_wbio_start
end

region rdata, align=8
ilt_wbio:
    qword hn_WriteFile, hn_ReadFile, hn_GetLastError, 0
dll_wbio: cstr "KERNEL32.dll"
align 2
hn_WriteFile: word 0
    cstr "WriteFile"
align 2
hn_ReadFile: word 0
    cstr "ReadFile"
align 2
hn_GetLastError: word 0
    cstr "GetLastError"
end
