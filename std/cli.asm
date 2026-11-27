// std/cli.asm — Layer 1: Freestanding Command-Line Flag Parser (AArch64)
// Dependencies: none (genuinely freestanding, OS-independent)
// Regions: text (0 bytes on import)

if_arch aarch64

contract find_flag_value
    inputs    x0, x1, x2, x3
    outputs   x0
    clobbers  x1..x7, flags
    stack_max 0
    stack_net 0
end

contract has_flag
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// find_flag_value(x0=cmdline_cstr, x1=flag_cstr, x2=out_buf, x3=out_cap) -> x0=out_buf or 0
// Scans cmdline_cstr for flag_cstr followed by whitespace (or '='), then copies the next
// token (supports double-quoted paths with spaces) into out_buf (NUL-terminated, bounded by out_cap).
// Returns out_buf on match, 0 if flag not found or value missing or out_cap < 2.
align 4
find_flag_value:
    cmp x3, 2
    b.lo .ffv_none
.ffv_scan:
    ldrb w4, [x0]
    cbz w4, .ffv_none
    mov x5, 0
.ffv_cmp:
    ldrb w6, [x1, x5]
    cbz w6, .ffv_hit
    ldrb w7, [x0, x5]
    cmp w6, w7
    b.ne .ffv_nx
    add x5, x5, 1
    b .ffv_cmp
.ffv_nx:
    add x0, x0, 1
    b .ffv_scan
.ffv_hit:
    add x0, x0, x5
    // Require delimiter (' ', '\t', or '=') right after flag
    ldrb w4, [x0]
    cmp w4, ' '
    b.eq .ffv_ws
    cmp w4, 9
    b.eq .ffv_ws
    cmp w4, '='
    b.ne .ffv_scan
    add x0, x0, 1
.ffv_ws:
    ldrb w4, [x0]
    cbz w4, .ffv_none
    cmp w4, ' '
    b.eq .ffv_skip_ws
    cmp w4, 9
    b.ne .ffv_copy
.ffv_skip_ws:
    add x0, x0, 1
    b .ffv_ws
.ffv_copy:
    mov x5, x2                  // dst cursor
    sub x6, x3, 1               // max payload bytes (reserve 1 for NUL)
    cmp w4, '"'
    b.ne .ffv_uq
    add x0, x0, 1
.ffv_q:
    ldrb w4, [x0], 1
    cbz w4, .ffv_done
    cmp w4, '"'
    b.eq .ffv_done
    cbz x6, .ffv_done
    strb w4, [x5], 1
    sub x6, x6, 1
    b .ffv_q
.ffv_uq:
    ldrb w4, [x0], 1
    cbz w4, .ffv_done
    cmp w4, ' '
    b.le .ffv_done
    cbz x6, .ffv_done
    strb w4, [x5], 1
    sub x6, x6, 1
    b .ffv_uq
.ffv_done:
    strb wzr, [x5]
    cmp x5, x2
    b.eq .ffv_none
    mov x0, x2
    ret
.ffv_none:
    mov x0, 0
    ret

// has_flag(x0=cmdline_cstr, x1=flag_cstr) -> x0=1 if found as whole token, else 0
align 4
has_flag:
.hf_scan:
    ldrb w2, [x0]
    cbz w2, .hf_no
    mov x3, 0
.hf_cmp:
    ldrb w4, [x1, x3]
    cbz w4, .hf_end
    ldrb w5, [x0, x3]
    cmp w4, w5
    b.ne .hf_nx
    add x3, x3, 1
    b .hf_cmp
.hf_end:
    ldrb w5, [x0, x3]
    cbz w5, .hf_yes
    cmp w5, ' '
    b.le .hf_yes
.hf_nx:
    add x0, x0, 1
    b .hf_scan
.hf_yes:
    mov x0, 1
    ret
.hf_no:
    mov x0, 0
    ret

end

end
