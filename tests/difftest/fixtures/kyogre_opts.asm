// Portable parse_arch_arg, lookup_abi_tag, finalize_abi_opt, lookup_gpu_tag, finalize_gpu_opt
// (from src/kyogre.asm) for difftest + dual-ABI strict contract verification.
pin state @ sysv_x64:r15, aapcs64:x28
import "tests/difftest/fixtures/sys_env.asm" as kyogre

ARCH_X86     = 0
ARCH_AARCH64 = 1

ABI_NONE       = 0
ABI_SYSV_X64   = 1
ABI_WIN64_X64  = 2
ABI_AAPCS64    = 3
ABI_WIN64_A64  = 4
ABI_DARWIN_A64 = 5
ABI_DARWIN_X64 = 6

GPU_NONE        = 0
GPU_ADRENO_A7XX = 1
GPU_AMD_RDNA2   = 2
GPU_AMD_RDNA3   = 3
GPU_SPIRV10     = 4
GPU_SHADER_IR   = 5

ST_ARCH          = 0
ST_ARCH_EXPLICIT = 8
ST_ABI           = 16
ST_ABI_NAME      = 24
ST_GPU           = 32
ST_GPU_NAME      = 40

include "tests/difftest/fixtures/sys_strcaseeq.asm" as sys

contract parse_arch_arg
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 48
    stack_net 0
end

align 4
parse_arch_arg:
    do portable
        let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let saved_s @ abi.s0
        frame save abi.lr, abi.s0, align 16
            saved_s = s_in
            addr.near @a1, str_x86
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_X86
                goto .pa_done
            end
            a0 = saved_s
            addr.near @a1, str_x86_64
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_X86
                goto .pa_done
            end
            a0 = saved_s
            addr.near @a1, str_x86d64
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_X86
                goto .pa_done
            end
            a0 = saved_s
            addr.near @a1, str_amd64
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_X86
                goto .pa_done
            end
            a0 = saved_s
            addr.near @a1, str_aarch64
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_AARCH64
                goto .pa_done
            end
            a0 = saved_s
            addr.near @a1, str_arm64
            invoke sys.strcaseeq
            if res ~= 0 then
                res = ARCH_AARCH64
                goto .pa_done
            end
            res = -1
        .pa_done:
        end
        ret
    end

contract lookup_abi_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 48
    stack_net 0
end

align 4
lookup_abi_tag:
    do portable
        let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let saved_s @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            saved_s = s_in
            addr.near @tbl, abi_name_tbl
            repeat
                a1 = mem64[tbl]
                if a1 == 0 then
                    res = -1
                    break
                end
                a0 = saved_s
                invoke sys.strcaseeq
                if res ~= 0 then
                    res = mem64[tbl + 8]
                    break
                end
                tbl += 16
            until tbl == 0
        end
        ret
    end

contract finalize_abi_opt
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 80
    stack_net 0
end

align 4
finalize_abi_opt:
    do portable
        let a0 @ abi.arg0, res @ abi.ret0
        let tbl @ abi.arg1, idx @ abi.arg2, cname @ abi.arg3, req_arch @ abi.arg4
        let t0 @ abi.t0
        let cur_arch @ abi.s0, arch_exp @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            a0 = mem64[state + ST_ABI_NAME]
            if a0 == 0 then
                res = 1
                goto .fao_done
            end
            cur_arch = mem64[state + ST_ARCH]
            arch_exp = mem64[state + ST_ARCH_EXPLICIT]
            invoke lookup_abi_tag
            if res <s 0 then
                res = 0
                goto .fao_done
            end
            if res == 0 then
                t0 = 0
                mem64[state + ST_ABI] = t0
                mem64[state + ST_ABI_NAME] = t0
                res = 1
                goto .fao_done
            end
            if res >s 6 then
                if res == 10 then
                    if cur_arch == ARCH_AARCH64 then
                        res = ABI_AAPCS64
                    else
                        res = ABI_SYSV_X64
                    end
                elseif res == 11 then
                    if cur_arch == ARCH_AARCH64 then
                        res = ABI_WIN64_A64
                    else
                        res = ABI_WIN64_X64
                    end
                elseif res == 12 then
                    if cur_arch == ARCH_AARCH64 then
                        res = ABI_DARWIN_A64
                    else
                        res = ABI_DARWIN_X64
                    end
                else
                    res = 0
                    goto .fao_done
                end
            end
            addr.near @tbl, abi_canon_tbl
            idx = res
            idx -= 1
            idx <<= 4
            tbl += idx
            cname = mem64[tbl]
            req_arch = mem64[tbl + 8]
            if arch_exp ~= 0 then
                if cur_arch ~= req_arch then
                    res = 0
                    goto .fao_done
                end
            end
            mem64[state + ST_ARCH] = req_arch
            mem64[state + ST_ABI] = res
            mem64[state + ST_ABI_NAME] = cname
            res = 1
        .fao_done:
        end
        ret
    end

contract lookup_gpu_tag
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 48
    stack_net 0
end

align 4
lookup_gpu_tag:
    do portable
        let s_in @ abi.arg0, a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0
        let saved_s @ abi.s0, tbl @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            saved_s = s_in
            addr.near @tbl, gpu_name_tbl
            repeat
                a1 = mem64[tbl]
                if a1 == 0 then
                    res = -1
                    break
                end
                a0 = saved_s
                invoke sys.strcaseeq
                if res ~= 0 then
                    res = mem64[tbl + 8]
                    break
                end
                tbl += 16
            until tbl == 0
        end
        ret
    end

contract finalize_gpu_opt
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 80
    stack_net 0
end

align 4
finalize_gpu_opt:
    do portable
        let a0 @ abi.arg0, res @ abi.ret0
        let tbl @ abi.arg1, idx @ abi.arg2, cname @ abi.arg3, t0 @ abi.t0
        frame save abi.lr, align 16
            a0 = mem64[state + ST_GPU_NAME]
            if a0 == 0 then
                res = 1
                goto .fgo_done
            end
            invoke lookup_gpu_tag
            if res <s 0 then
                res = 0
                goto .fgo_done
            end
            if res == 0 then
                t0 = 0
                mem64[state + ST_GPU] = t0
                mem64[state + ST_GPU_NAME] = t0
                res = 1
                goto .fgo_done
            end
            if res >s 5 then
                res = 0
                goto .fgo_done
            end
            addr.near @tbl, gpu_canon_tbl
            idx = res
            idx -= 1
            cname = mem64[tbl + idx * 8]
            mem64[state + ST_GPU] = res
            mem64[state + ST_GPU_NAME] = cname
            res = 1
        .fgo_done:
        end
        ret
    end

// Difftest wrapper: w_finalize_abi_opt(abi_str_or_empty, cur_arch, arch_exp, out_name_buf) -> (ok<<16)|(ST_ARCH<<8)|ST_ABI
// If abi_str[0] == 0, sets ST_ABI_NAME = 0 (no --abi given).
align 4
w_finalize_abi_opt:
    do portable
        let s @ abi.arg0, cur_a @ abi.arg1, a_exp @ abi.arg2, outp @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = outp
            mem64[state + ST_ARCH] = cur_a
            mem64[state + ST_ARCH_EXPLICIT] = a_exp
            t0 = 0
            mem64[state + ST_ABI] = t0
            t1 = mem8[s]
            if t1:32 == 0 then
                mem64[state + ST_ABI_NAME] = t0
            else
                mem64[state + ST_ABI_NAME] = s
            end
            invoke finalize_abi_opt
            r0 <<= 16
            t0 = mem64[state + ST_ARCH]
            t0 <<= 8
            r0 |= t0
            t0 = mem64[state + ST_ABI]
            r0 |= t0
            // Copy resulting ST_ABI_NAME cstr (or "") into s_out (max 31 bytes + NUL)
            t0 = mem64[state + ST_ABI_NAME]
            if t0 ~= 0 then
                repeat
                    t1 = mem8[t0]
                    mem8[s_out] = t1:32
                    t0 += 1
                    s_out += 1
                until t1:32 == 0
            else
                t1 = 0
                mem8[s_out] = t1:32
            end
        end
        ret
    end

// Difftest wrapper: w_finalize_gpu_opt(gpu_str_or_empty, out_name_buf) -> (ok<<8)|ST_GPU
align 4
w_finalize_gpu_opt:
    do portable
        let s @ abi.arg0, outp @ abi.arg1
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = outp
            t0 = 0
            mem64[state + ST_GPU] = t0
            t1 = mem8[s]
            if t1:32 == 0 then
                mem64[state + ST_GPU_NAME] = t0
            else
                mem64[state + ST_GPU_NAME] = s
            end
            invoke finalize_gpu_opt
            r0 <<= 8
            t0 = mem64[state + ST_GPU]
            r0 |= t0
            t0 = mem64[state + ST_GPU_NAME]
            if t0 ~= 0 then
                repeat
                    t1 = mem8[t0]
                    mem8[s_out] = t1:32
                    t0 += 1
                    s_out += 1
                until t1:32 == 0
            else
                t1 = 0
                mem8[s_out] = t1:32
            end
        end
        ret
    end

str_x86:         byte "x86", 0
str_x86_64:      byte "x86_64", 0
str_x86d64:      byte "x86-64", 0
str_amd64:       byte "amd64", 0
str_aarch64:     byte "aarch64", 0
str_arm64:       byte "arm64", 0
str_gpu_a7xx:    byte "adreno_a7xx", 0
str_gpu_adreno:  byte "adreno", 0
str_gpu_a7:      byte "a7xx", 0
str_gpu_rdna2:   byte "amd_rdna2", 0
str_gpu_r2:      byte "rdna2", 0
str_gpu_g1030:   byte "gfx1030", 0
str_gpu_rdna3:   byte "amd_rdna3", 0
str_gpu_r3:      byte "rdna3", 0
str_gpu_g1100:   byte "gfx1100", 0
str_gpu_spv:     byte "spirv10", 0
str_gpu_spirv:   byte "spirv", 0
str_gpu_vk:      byte "vulkan", 0
str_gpu_ir:      byte "shader_ir", 0
str_gpu_amd:     byte "amd", 0
str_gpu_rdna:    byte "rdna", 0
str_abi_none:          byte "none", 0
str_abi_sysv:          byte "sysv", 0
str_abi_linux:         byte "linux", 0
str_abi_win64:         byte "win64", 0
str_abi_windows:       byte "windows", 0
str_abi_darwin:        byte "darwin", 0
str_abi_macos:         byte "macos", 0
str_abi_sysv_x64:      byte "sysv_x64", 0
str_abi_linux_x86_64:  byte "linux_x86_64", 0
str_abi_sysv_amd64:    byte "sysv_amd64", 0
str_abi_win64_x64:     byte "win64_x64", 0
str_abi_windows_x86_64: byte "windows_x86_64", 0
str_abi_darwin_x64:    byte "darwin_x64", 0
str_abi_macos_x86_64:  byte "macos_x86_64", 0
str_abi_aapcs64:       byte "aapcs64", 0
str_abi_linux_a64:     byte "linux_aarch64", 0
str_abi_sysv_a64:      byte "sysv_aarch64", 0
str_abi_win64_a64:     byte "win64_a64", 0
str_abi_windows_a64:   byte "windows_aarch64", 0
str_abi_win_arm64:     byte "win_arm64", 0
str_abi_darwin_a64:    byte "darwin_a64", 0
str_abi_macos_a64:     byte "macos_aarch64", 0
str_abi_lp64:          byte "lp64", 0
str_abi_llp64:         byte "llp64", 0
align 8
abi_name_tbl:
    qword str_abi_none, 0
    qword str_abi_sysv_x64, ABI_SYSV_X64
    qword str_abi_linux_x86_64, ABI_SYSV_X64
    qword str_abi_sysv_amd64, ABI_SYSV_X64
    qword str_abi_win64_x64, ABI_WIN64_X64
    qword str_abi_windows_x86_64, ABI_WIN64_X64
    qword str_abi_aapcs64, ABI_AAPCS64
    qword str_abi_linux_a64, ABI_AAPCS64
    qword str_abi_sysv_a64, ABI_AAPCS64
    qword str_abi_win64_a64, ABI_WIN64_A64
    qword str_abi_windows_a64, ABI_WIN64_A64
    qword str_abi_win_arm64, ABI_WIN64_A64
    qword str_abi_darwin_a64, ABI_DARWIN_A64
    qword str_abi_macos_a64, ABI_DARWIN_A64
    qword str_abi_darwin_x64, ABI_DARWIN_X64
    qword str_abi_macos_x86_64, ABI_DARWIN_X64
    qword str_abi_sysv, 10
    qword str_abi_linux, 10
    qword str_abi_win64, 11
    qword str_abi_windows, 11
    qword str_abi_darwin, 12
    qword str_abi_macos, 12
    qword str_abi_lp64, 13
    qword str_abi_llp64, 14
    qword 0, 0
abi_canon_tbl:
    qword str_abi_sysv_x64, ARCH_X86
    qword str_abi_win64_x64, ARCH_X86
    qword str_abi_aapcs64, ARCH_AARCH64
    qword str_abi_win64_a64, ARCH_AARCH64
    qword str_abi_darwin_a64, ARCH_AARCH64
    qword str_abi_darwin_x64, ARCH_X86
gpu_name_tbl:
    qword str_abi_none, 0
    qword str_gpu_a7xx, GPU_ADRENO_A7XX
    qword str_gpu_adreno, GPU_ADRENO_A7XX
    qword str_gpu_a7, GPU_ADRENO_A7XX
    qword str_gpu_rdna2, GPU_AMD_RDNA2
    qword str_gpu_r2, GPU_AMD_RDNA2
    qword str_gpu_g1030, GPU_AMD_RDNA2
    qword str_gpu_rdna3, GPU_AMD_RDNA3
    qword str_gpu_r3, GPU_AMD_RDNA3
    qword str_gpu_g1100, GPU_AMD_RDNA3
    qword str_gpu_spv, GPU_SPIRV10
    qword str_gpu_spirv, GPU_SPIRV10
    qword str_gpu_vk, GPU_SPIRV10
    qword str_gpu_ir, GPU_SHADER_IR
    qword str_gpu_amd, 10
    qword str_gpu_rdna, 10
    qword 0, 0
gpu_canon_tbl:
    qword str_gpu_a7xx, str_gpu_rdna2, str_gpu_rdna3, str_gpu_spv, str_gpu_ir
