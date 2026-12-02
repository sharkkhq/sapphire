// Shared WP15 portable test harness (exposes all src/x86_x87.asm + src/x86_dis.asm routines + wrappers)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp15_env.asm" as kyogre
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp15_mock_x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp15_mock_x86_simd.asm" as x86_simd
include once "src/x86_x87.asm" as x86_x87
include once "src/x86_dis.asm" as x86_dis

emit_fixed_x87  = x86_x87.emit_fixed_x87
emit_mem_x87    = x86_x87.emit_mem_x87
try_encode      = x86_x87.try_encode
out_st          = x86_x87.out_st
disasm_x87      = x86_x87.disasm_x87

gp_name          = x86_dis.gp_name
dec_u8           = x86_dis.dec_u8
dec_u16          = x86_dis.dec_u16
dec_u32          = x86_dis.dec_u32
dec_u64          = x86_dis.dec_u64
dec_osize        = x86_dis.dec_osize
dec_asize        = x86_dis.dec_asize
decode_modrm_str = x86_dis.decode_modrm_str
disasm_one       = x86_dis.disasm_one
disasm_buffer    = x86_dis.disasm_buffer

align 4
// Wrap gp_name(sz, idx, has_rex, out_buf[16]) -> ret0=len (copies cstr into out_buf for portable diff)
gp_name_wrap:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = a3
            invoke x86_dis.gp_name
            t0 = 0
            .cp:
                t1 = mem8[r0 + t0]
                mem8[s_out + t0] = t1
                if t1 == 0 then
                    goto .done
                end
                t0 += 1
                goto .cp
            .done:
            r0 = t0
        end
        ret
    end

// Wrap decode_modrm_str(dc*, rm_sz, show_sz, trail_imm, out_rec[80]) -> ret0=ok
// out_rec: +0=ok, +8=reg_idx, +16=dc.pos, +24..79=cstr (NUL-terminated)
modrm_wrap:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_out @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_dc = a0
            s_out = a4
            invoke x86_dis.decode_modrm_str
            mem64[s_out + 0] = r0
            mem64[s_out + 8] = a1
            t0 = mem64[s_dc + x86_dis.DC_POS]
            mem64[s_out + 16] = t0
            if r0 ~= 0 then
                s_out += 24
                t0 = 0
                .mcp:
                    t1 = mem8[a2 + t0]
                    mem8[s_out + t0] = t1
                    if t1 == 0 then
                        goto .mdone
                    end
                    t0 += 1
                    goto .mcp
                .mdone:
            end
        end
        ret
    end
