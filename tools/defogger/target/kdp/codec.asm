// tools/defogger/target/kdp/codec.asm — Pure dual-arch KDP v1 CRC32C, COBS, and frame codec
// Zero OS calls, allocation-free; shared by host client and bare-metal stubs (x86-64 & AArch64).
// Dependencies: tools/defogger/target/kdp/proto.asm
// Regions: text

import "defogger/target/kdp/proto.asm" as proto

if_arch x86
    bits 64
end

if_arch x86_64
    contract crc32c
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8, flags
        stack_max 0
        stack_net 0
    end
    contract cobs_encode
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract cobs_decode
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract frame_encode
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 32
        stack_net 0
    end
    contract frame_validate
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
        stack_max 16
        stack_net 0
    end
elseif_arch aarch64
    contract crc32c
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x6, flags
        stack_max 0
        stack_net 0
    end
    contract cobs_encode
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x10, flags
        stack_max 0
        stack_net 0
    end
    contract cobs_decode
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x10, flags
        stack_max 0
        stack_net 0
    end
    contract frame_encode
        inputs    x0, x1, x2, x3
        outputs   x0
        clobbers  x1..x10, x30, flags
        stack_max 48
        stack_net 0
    end
    contract frame_validate
        inputs    x0, x1
        outputs   x0
        clobbers  x1..x10, x30, flags
        stack_max 32
        stack_net 0
    end
end

region text
if_arch x86_64
    // crc32c(buf=rdi, len=rsi) -> eax (Castagnoli reflected poly 0x82F63B78)
    crc32c:
        mov eax, 0xFFFFFFFF
        mov r8d, 0x82F63B78
        test rsi, rsi
        jz .done
    .byte_lp:
        movzx edx, byte [rdi]
        inc rdi
        xor eax, edx
        mov ecx, 8
    .bit_lp:
        shr eax, 1
        jnc .no_xor
        xor eax, r8d
    .no_xor:
        dec ecx
        jnz .bit_lp
        dec rsi
        jnz .byte_lp
    .done:
        not eax
        ret

    // cobs_encode(src=rdi, src_len=rsi, dst=rdx, dst_cap=rcx) -> rax (encoded len incl 0x00, or -1)
    cobs_encode:
        cmp rcx, 2
        jb .fail
        lea r8, [rdx + rcx]         // dst_end
        mov r9, rdx                 // code_ptr
        lea r10, [rdx + 1]          // write_ptr
        mov r11d, 1                 // code = 1
        test rsi, rsi
        jz .finish
    .lp:
        cmp r11d, 0xFF
        jne .chk_byte
        mov byte [r9], 0xFF
        mov r9, r10
        inc r10
        cmp r10, r8
        jae .fail
        mov r11d, 1
    .chk_byte:
        movzx eax, byte [rdi]
        inc rdi
        test al, al
        jnz .nonzero
        mov byte [r9], r11b
        mov r9, r10
        inc r10
        cmp r10, r8
        jae .fail
        mov r11d, 1
        jmp .next
    .nonzero:
        cmp r10, r8
        jae .fail
        mov byte [r10], al
        inc r10
        inc r11d
    .next:
        dec rsi
        jnz .lp
    .finish:
        mov byte [r9], r11b
        cmp r10, r8
        jae .fail
        mov byte [r10], 0
        inc r10
        mov rax, r10
        sub rax, rdx
        ret
    .fail:
        mov rax, -1
        ret

    // cobs_decode(src=rdi, src_len=rsi, dst=rdx, dst_cap=rcx) -> rax (decoded len, or -1)
    cobs_decode:
        lea r8, [rdi + rsi]         // src_end
        lea r9, [rdx + rcx]         // dst_end
        mov r10, rdx                // wp
    .blk:
        cmp rdi, r8
        jae .done
        movzx eax, byte [rdi]       // code
        inc rdi
        test eax, eax
        jz .fail
        mov ecx, eax
        dec ecx                     // count = code - 1
        // check src remaining >= count
        mov r11, r8
        sub r11, rdi
        cmp r11, rcx
        jb .fail
        // check dst remaining >= count
        mov r11, r9
        sub r11, r10
        cmp r11, rcx
        jb .fail
        test ecx, ecx
        jz .after_copy
    .copy_lp:
        movzx r11d, byte [rdi]
        test r11b, r11b
        jz .fail                    // unexpected 0x00 inside COBS payload
        mov byte [r10], r11b
        inc rdi
        inc r10
        dec ecx
        jnz .copy_lp
    .after_copy:
        cmp eax, 0xFF
        je .blk
        cmp rdi, r8
        jae .done
        cmp r10, r9
        jae .fail
        mov byte [r10], 0
        inc r10
        jmp .blk
    .done:
        mov rax, r10
        sub rax, rdx
        ret
    .fail:
        mov rax, -1
        ret

    // frame_encode(hdr=rdi, payload=rsi, out_buf=rdx, out_cap=rcx) -> rax (total frame bytes, or -1)
    // Writes KdpHeader(40) + payload into out_buf, zeroes crc32c, computes and stores crc32c.
    frame_encode:
        push rbx
        push r12
        push r13
        mov r12, rdx                // out_buf
        mov eax, dword [rdi + proto.KdpHeader.payload_bytes]
        mov r13d, eax               // payload_bytes (zero-ext)
        lea rbx, [r13 + proto.KDP_HEADER_BYTES]
        cmp rbx, rcx
        ja .fail
        // Copy 40-byte header
        mov r8, rdi
        mov r9, r12
        mov ecx, 5
    .hdr_lp:
        mov rax, qword [r8]
        mov qword [r9], rax
        add r8, 8
        add r9, 8
        dec ecx
        jnz .hdr_lp
        // Force canonical magic, header_bytes, major, crc=0
        mov dword [r12 + proto.KdpHeader.magic], proto.KDP_MAGIC
        mov word  [r12 + proto.KdpHeader.header_bytes], proto.KDP_HEADER_BYTES
        mov byte  [r12 + proto.KdpHeader.major], proto.KDP_VERSION_MAJOR
        mov dword [r12 + proto.KdpHeader.crc32c], 0
        // Copy payload if payload_bytes > 0
        test r13, r13
        jz .do_crc
        mov r8, rsi
        lea r9, [r12 + proto.KDP_HEADER_BYTES]
        mov rcx, r13
    .pay_lp:
        movzx eax, byte [r8]
        mov byte [r9], al
        inc r8
        inc r9
        dec rcx
        jnz .pay_lp
    .do_crc:
        mov rdi, r12
        mov rsi, rbx
        call crc32c
        mov dword [r12 + proto.KdpHeader.crc32c], eax
        mov rax, rbx
        pop r13
        pop r12
        pop rbx
        ret
    .fail:
        mov rax, -1
        pop r13
        pop r12
        pop rbx
        ret

    // frame_validate(buf=rdi, len=rsi) -> rax (0 = KDP_OK, else KDP_ERR_*)
    // Temporarily zeroes crc32c field in buf during check and restores it.
    frame_validate:
        push rbx
        cmp rsi, proto.KDP_HEADER_BYTES
        jb .err_len
        cmp dword [rdi + proto.KdpHeader.magic], proto.KDP_MAGIC
        jne .err_magic
        cmp word [rdi + proto.KdpHeader.header_bytes], proto.KDP_HEADER_BYTES
        jne .err_magic
        cmp byte [rdi + proto.KdpHeader.major], proto.KDP_VERSION_MAJOR
        jne .err_magic
        mov eax, dword [rdi + proto.KdpHeader.payload_bytes]
        add rax, proto.KDP_HEADER_BYTES
        cmp rax, rsi
        jne .err_len
        // Verify CRC32C
        mov r9, rdi
        mov r10, rsi
        mov ebx, dword [r9 + proto.KdpHeader.crc32c]
        mov dword [r9 + proto.KdpHeader.crc32c], 0
        mov rdi, r9
        mov rsi, r10
        call crc32c
        mov dword [r9 + proto.KdpHeader.crc32c], ebx
        cmp eax, ebx
        jne .err_crc
        xor eax, eax
        pop rbx
        ret
    .err_magic:
        mov eax, proto.KDP_ERR_BAD_MAGIC
        pop rbx
        ret
    .err_len:
        mov eax, proto.KDP_ERR_BAD_LEN
        pop rbx
        ret
    .err_crc:
        mov eax, proto.KDP_ERR_BAD_CRC
        pop rbx
        ret

elseif_arch aarch64
    // crc32c(buf=x0, len=x1) -> w0 (Castagnoli reflected poly 0x82F63B78)
    crc32c:
        mov w2, #0xFFFFFFFF
        movz w3, #0x3B78
        movk w3, #0x82F6, lsl #16
        cbz x1, .done
    .byte_lp:
        ldrb w4, [x0], #1
        eor w2, w2, w4
        mov w5, #8
    .bit_lp:
        and w6, w2, #1
        lsr w2, w2, #1
        cbz w6, .no_xor
        eor w2, w2, w3
    .no_xor:
        subs w5, w5, #1
        b.ne .bit_lp
        subs x1, x1, #1
        b.ne .byte_lp
    .done:
        mvn w0, w2
        ret

    // cobs_encode(src=x0, src_len=x1, dst=x2, dst_cap=x3) -> x0 (encoded len incl 0x00, or -1)
    cobs_encode:
        cmp x3, #2
        b.lo .fail
        add x4, x2, x3              // dst_end
        mov x5, x2                  // code_ptr
        add x6, x2, #1              // write_ptr
        mov w7, #1                  // code = 1
        cbz x1, .finish
    .lp:
        cmp w7, #0xFF
        b.ne .chk_byte
        strb w7, [x5]
        mov x5, x6
        add x6, x6, #1
        cmp x6, x4
        b.hs .fail
        mov w7, #1
    .chk_byte:
        ldrb w8, [x0], #1
        cbnz w8, .nonzero
        strb w7, [x5]
        mov x5, x6
        add x6, x6, #1
        cmp x6, x4
        b.hs .fail
        mov w7, #1
        b .next
    .nonzero:
        cmp x6, x4
        b.hs .fail
        strb w8, [x6], #1
        add w7, w7, #1
    .next:
        subs x1, x1, #1
        b.ne .lp
    .finish:
        strb w7, [x5]
        cmp x6, x4
        b.hs .fail
        strb wzr, [x6], #1
        sub x0, x6, x2
        ret
    .fail:
        mov x0, #-1
        ret

    // cobs_decode(src=x0, src_len=x1, dst=x2, dst_cap=x3) -> x0 (decoded len, or -1)
    cobs_decode:
        add x4, x0, x1              // src_end
        add x5, x2, x3              // dst_end
        mov x6, x2                  // wp
    .blk:
        cmp x0, x4
        b.hs .done
        ldrb w7, [x0], #1           // code
        cbz w7, .fail
        sub x8, x7, #1              // count = code - 1
        sub x9, x4, x0
        cmp x9, x8
        b.lo .fail
        sub x9, x5, x6
        cmp x9, x8
        b.lo .fail
        cbz x8, .after_copy
    .copy_lp:
        ldrb w10, [x0], #1
        cbz w10, .fail
        strb w10, [x6], #1
        subs x8, x8, #1
        b.ne .copy_lp
    .after_copy:
        cmp w7, #0xFF
        b.eq .blk
        cmp x0, x4
        b.hs .done
        cmp x6, x5
        b.hs .fail
        strb wzr, [x6], #1
        b .blk
    .done:
        sub x0, x6, x2
        ret
    .fail:
        mov x0, #-1
        ret

    // frame_encode(hdr=x0, payload=x1, out_buf=x2, out_cap=x3) -> x0 (total frame bytes, or -1)
    frame_encode:
        stp x29, x30, [sp, #-48]!
        stp x19, x20, [sp, #16]
        stp x21, x22, [sp, #32]
        mov x19, x2                 // out_buf
        ldr w20, [x0, #proto.KdpHeader.payload_bytes]
        add x21, x20, #proto.KDP_HEADER_BYTES
        cmp x21, x3
        b.hi .fail
        // Copy 40-byte header
        mov x4, x0
        mov x5, x19
        mov w6, #5
    .hdr_lp:
        ldr x7, [x4], #8
        str x7, [x5], #8
        subs w6, w6, #1
        b.ne .hdr_lp
        // Canonical magic, header_bytes, major, crc=0
        movz w7, #0x444B
        movk w7, #0x3150, lsl #16
        str w7, [x19, #proto.KdpHeader.magic]
        mov w7, #proto.KDP_HEADER_BYTES
        strh w7, [x19, #proto.KdpHeader.header_bytes]
        mov w7, #proto.KDP_VERSION_MAJOR
        strb w7, [x19, #proto.KdpHeader.major]
        str wzr, [x19, #proto.KdpHeader.crc32c]
        // Copy payload
        cbz x20, .do_crc
        mov x4, x1
        add x5, x19, #proto.KDP_HEADER_BYTES
        mov x6, x20
    .pay_lp:
        ldrb w7, [x4], #1
        strb w7, [x5], #1
        subs x6, x6, #1
        b.ne .pay_lp
    .do_crc:
        mov x0, x19
        mov x1, x21
        bl crc32c
        str w0, [x19, #proto.KdpHeader.crc32c]
        mov x0, x21
        ldp x21, x22, [sp, #32]
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #48
        ret
    .fail:
        mov x0, #-1
        ldp x21, x22, [sp, #32]
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #48
        ret

    // frame_validate(buf=x0, len=x1) -> x0 (0 = KDP_OK, else KDP_ERR_*)
    frame_validate:
        stp x29, x30, [sp, #-32]!
        stp x19, x20, [sp, #16]
        cmp x1, #proto.KDP_HEADER_BYTES
        b.lo .err_len
        ldr w2, [x0, #proto.KdpHeader.magic]
        movz w3, #0x444B
        movk w3, #0x3150, lsl #16
        cmp w2, w3
        b.ne .err_magic
        ldrh w2, [x0, #proto.KdpHeader.header_bytes]
        cmp w2, #proto.KDP_HEADER_BYTES
        b.ne .err_magic
        ldrb w2, [x0, #proto.KdpHeader.major]
        cmp w2, #proto.KDP_VERSION_MAJOR
        b.ne .err_magic
        ldr w2, [x0, #proto.KdpHeader.payload_bytes]
        add x2, x2, #proto.KDP_HEADER_BYTES
        cmp x2, x1
        b.ne .err_len
        mov x19, x0
        ldr w20, [x19, #proto.KdpHeader.crc32c]
        str wzr, [x19, #proto.KdpHeader.crc32c]
        bl crc32c
        str w20, [x19, #proto.KdpHeader.crc32c]
        cmp w0, w20
        b.ne .err_crc
        mov x0, #0
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #32
        ret
    .err_magic:
        mov x0, #proto.KDP_ERR_BAD_MAGIC
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #32
        ret
    .err_len:
        mov x0, #proto.KDP_ERR_BAD_LEN
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #32
        ret
    .err_crc:
        mov x0, #proto.KDP_ERR_BAD_CRC
        ldp x19, x20, [sp, #16]
        ldp x29, x30, [sp], #32
        ret
end
end
