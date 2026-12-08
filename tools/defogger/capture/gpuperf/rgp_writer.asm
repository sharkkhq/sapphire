// tools/defogger/capture/gpuperf/rgp_writer.asm — Layer 1/2: Pure-Assembly RGP (.rgp) Exporter
// Writes deterministic Radeon GPU Profiler SQTT v1.6 files matching Mesa src/amd/common/ac_rgp.c
// and ac_rgp_elf_object_pack.c for AMD RDNA2 (GFX10.3).
// Zero libc, zero external runtime dependencies.
//
// Chunk order (exact Mesa ac_rgp.c:ac_sqtt_dump_data, lines 982-1075):
//   1. RgpFileHeader (56B, magic=0x50303042, v1.6)
//   2. CpuInfo (type=7, v0.0, 112B)
//   3. AsicInfo (type=0, v0.5, 768B, real AMDGPU_INFO or GFX10.3 preset)
//   4. ApiInfo (type=3, v0.2, 560B)
//   5. CodeObjectDatabase (type=9, v0.0, embedded AMDGPU PAL ELF64 with .strtab/.text/.symtab/.note MsgPack)
//   6. CodeObjectLoaderEvents (type=10, v1.0, 32B + 40B record)
//   7. PsoCorrelation (type=11, v0.0, 32B + 88B record)
//   8. QueueEventTimings (type=5, v1.1, 32B + 24B info + 56B event)
//   9. ClockCalibration (type=6, v0.0, 40B)
//  10. Per-SE SqttDesc (type=1, v0.2, 32B) + SqttData (type=2, v0.0, 24B + raw SQTT stream)
//  11. SpmDb (type=8, v2.0, 40B + timestamps + counter_info + values) if SPM ring provided

import "std/abi/drm.asm" as drm
import "defogger/capture/gpuperf/abi.asm" as gpabi
import "defogger/capture/gpuperf/rgp_fmt.asm" as rgpf

if_arch x86
    bits 64
end

RGP_SYS_IOCTL         = 16
RGP_SYS_CLOCK_GETTIME = 228

// Offsets inside Linux struct drm_amdgpu_info_device (verified against <drm/amdgpu_drm.h>)
AMDGPU_DEVINFO_SIZE           = 440
AMDGPU_DEVINFO_DEVICE_ID      = 0
AMDGPU_DEVINFO_PCI_REV        = 12
AMDGPU_DEVINFO_FAMILY         = 16
AMDGPU_DEVINFO_NUM_SE         = 20
AMDGPU_DEVINFO_NUM_SA_PER_SE  = 24
AMDGPU_DEVINFO_GPU_CNT_FREQ   = 28
AMDGPU_DEVINFO_MAX_ENG_CLK    = 32
AMDGPU_DEVINFO_MAX_MEM_CLK    = 40
AMDGPU_DEVINFO_CU_BITMAP      = 56
AMDGPU_DEVINFO_IDS_FLAGS      = 136
AMDGPU_DEVINFO_VRAM_TYPE      = 176
AMDGPU_DEVINFO_VRAM_BIT_WIDTH = 180
AMDGPU_DEVINFO_NUM_CU_PER_SH  = 248
AMDGPU_DEVINFO_NUM_TCC        = 252

if_arch x86_64
    contract _rgp_zero_mem
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract _rgp_copy_mem
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rcx, rsi, rdi, flags
        stack_max 0
        stack_net 0
    end
    contract _rgp_copy_cstr
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _rgp_msgpack_u64
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end
    contract _rgp_msgpack_str
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, flags
        stack_max 0
        stack_net 0
    end
    contract _rgp_build_code_object_elf
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract rgp_fill_asic_preset_gfx103
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, flags
        stack_max 32
        stack_net 0
    end
    contract rgp_query_asic_info
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 592
        stack_net 0
    end
    contract rgp_write_file
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 240
        stack_net 0
    end
end

region rodata, align=8
s_rgp_cpu_vendor:   byte "AuthenticAMD", 0
s_rgp_cpu_brand:    byte "x86_64 (defogger deterministic)", 0
s_rgp_name_1032:    byte "NAVI22", 0
s_rgp_name_1036:    byte "RAPHAEL_MENDOCINO", 0
s_rgp_name_gfx103:  byte "GFX10_3", 0
s_rgp_def_shader:   byte "kdb_compute", 0

// Exact Mesa ac_rgp_elf_object_pack.c:218-246 string table (141 bytes)
rgp_elf_strtab:
    byte 0
    byte ".strtab", 0
    byte ".text", 0
    byte ".symtab", 0
    byte ".note", 0
    byte "_amdgpu_vs_main", 0
    byte "_amdgpu_ls_main", 0
    byte "_amdgpu_hs_main", 0
    byte "_amdgpu_es_main", 0
    byte "_amdgpu_gs_main", 0
    byte "_amdgpu_ps_main", 0
    byte "_amdgpu_cs_main", 0
rgp_elf_strtab_end:

RGP_ELF_STRTAB_SIZE     = rgp_elf_strtab_end - rgp_elf_strtab
RGP_ELF_OFF_STRTAB      = 1
RGP_ELF_OFF_TEXT        = 9
RGP_ELF_OFF_SYMTAB      = 15
RGP_ELF_OFF_NOTE        = 23
RGP_ELF_OFF_CS_MAIN     = 125   // 1+8+6+8+6 + 6*16 = 29 + 96 = 125

// Exact Mesa ac_rgp_elf_object_pack.c:304 ELF64 ident (ELFOSABI_AMDGPU_PAL = 65)
rgp_elf_ident:
    byte 0x7f, "E", "L", "F", 2, 1, 1, 65, 0, 0, 0, 0, 0, 0, 0, 0

// MsgPack keys matching Mesa ac_rgp_elf_object_pack.c:94-182
s_mp_amdpal_ver:    byte "amdpal.version", 0
s_mp_amdpal_pipe:   byte "amdpal.pipelines", 0
s_mp_spill:         byte ".spill_threshold", 0
s_mp_udata:         byte ".user_data_limit", 0
s_mp_shaders:       byte ".shaders", 0
s_mp_compute:       byte ".compute", 0
s_mp_api_hash:      byte ".api_shader_hash", 0
s_mp_hw_map:        byte ".hardware_mapping", 0
s_mp_cs:            byte ".cs", 0
s_mp_hw_stages:     byte ".hardware_stages", 0
s_mp_entry:         byte ".entry_point", 0
s_mp_cs_sym:        byte "_amdgpu_cs_main", 0
s_mp_sgpr:          byte ".sgpr_count", 0
s_mp_vgpr:          byte ".vgpr_count", 0
s_mp_scratch:       byte ".scratch_memory_size", 0
s_mp_wave:          byte ".wavefront_size", 0
s_mp_lds:           byte ".lds_size", 0
s_mp_int_hash:      byte ".internal_pipeline_hash", 0
s_mp_api:           byte ".api", 0
s_mp_vulkan:        byte "Vulkan", 0

// Note name "AMDGPU\0" + 1 pad byte (sizeof(ac_rgp_elf_note_msgpack_hdr) == 20)
s_note_amdgpu:      byte "AMDGPU", 0, 0
end

region text, align=16
if_arch x86_64

// _rgp_zero_mem(rdi=dst, rsi=len)
_rgp_zero_mem:
    xor eax, eax
    mov rcx, rsi
    rep stosb
    ret

// _rgp_copy_mem(rdi=dst, rsi=src, rdx=len)
_rgp_copy_mem:
    mov rcx, rdx
    rep movsb
    ret

// _rgp_copy_cstr(rdi=dst, rsi=src, rdx=max_bytes)
_rgp_copy_cstr:
    test rdx, rdx
    jz .cc_done
    test rsi, rsi
    jz .cc_done
    dec rdx
    xor ecx, ecx
.cc_lp:
    cmp rcx, rdx
    jae .cc_term
    mov al, byte [rsi + rcx]
    mov byte [rdi + rcx], al
    test al, al
    jz .cc_done
    inc rcx
    jmp .cc_lp
.cc_term:
    mov byte [rdi + rcx], 0
.cc_done:
    ret

// _rgp_msgpack_u64(rdi=dst, rsi=val) -> rax=bytes_written (Mesa ac_msgpack.c:130-163)
_rgp_msgpack_u64:
    cmp rsi, 0x7f
    ja .mu_u8
    mov byte [rdi], sil
    mov eax, 1
    ret
.mu_u8:
    cmp rsi, 0xff
    ja .mu_u16
    mov byte [rdi], 0xcc
    mov byte [rdi + 1], sil
    mov eax, 2
    ret
.mu_u16:
    cmp rsi, 0xffff
    ja .mu_u32
    mov byte [rdi], 0xcd
    mov eax, esi
    shr eax, 8
    mov byte [rdi + 1], al
    mov byte [rdi + 2], sil
    mov eax, 3
    ret
.mu_u32:
    mov ecx, 0xffffffff
    cmp rsi, rcx
    ja .mu_u64
    mov byte [rdi], 0xce
    mov eax, esi
    bswap eax
    mov dword [rdi + 1], eax
    mov eax, 5
    ret
.mu_u64:
    mov byte [rdi], 0xcf
    mov rax, rsi
    bswap rax
    mov qword [rdi + 1], rax
    mov eax, 9
    ret

// _rgp_msgpack_str(rdi=dst, rsi=cstr) -> rax=bytes_written (Mesa ac_msgpack.c:96-128)
_rgp_msgpack_str:
    xor ecx, ecx
.ms_len:
    cmp byte [rsi + rcx], 0
    je .ms_got
    inc rcx
    jmp .ms_len
.ms_got:
    cmp rcx, 31
    ja .ms_str8
    lea eax, [ecx + 0xa0]
    mov byte [rdi], al
    mov r8d, 1
    jmp .ms_copy
.ms_str8:
    mov byte [rdi], 0xd9
    mov byte [rdi + 1], cl
    mov r8d, 2
.ms_copy:
    xor edx, edx
.ms_clp:
    cmp rdx, rcx
    jae .ms_done
    mov al, byte [rsi + rdx]
    mov byte [rdi + r8], al
    inc rdx
    inc r8
    jmp .ms_clp
.ms_done:
    mov rax, r8
    ret

// _rgp_build_code_object_elf(rdi=RgpCaptureDesc*, rsi=out_buf, rdx=out_cap) -> rax=aligned4_size or -1
// Builds 64-bit AMDGPU PAL ELF matching Mesa ac_rgp_elf_object_pack.c:295-375.
_rgp_build_code_object_elf:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    // [rsp+0]  = desc*
    // [rsp+8]  = out_buf*
    // [rsp+16] = out_cap
    // [rsp+24] = text_size (256B aligned)
    // [rsp+32] = note_off (relative to out_buf)
    // [rsp+40] = msgpack_size (4B aligned)
    // [rsp+48] = sh_off (relative to out_buf)
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov r12, rdi                    // desc
    mov r13, rsi                    // out_buf

    // Compute aligned text_size = align256(shader_code_size)
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.shader_code_size]
    test eax, eax
    jz .be_fail
    add eax, 255
    and eax, -256
    mov qword [rsp + 24], rax

    // Upper-bound capacity check: 64(ehdr) + 141(strtab) + text_size + 48(symtab) + 512(note) + 320(shdr)
    lea rcx, [rax + 1200]
    cmp rcx, rdx
    ja .be_fail

    // Zero ehdr (64B)
    mov rdi, r13
    mov esi, 64
    call _rgp_zero_mem

    // Populate Elf64_Ehdr
    mov rdi, r13
    lea rsi, [rel rgp_elf_ident]
    mov edx, 16
    call _rgp_copy_mem
    mov word [r13 + 16], 1                          // e_type = ET_REL
    mov word [r13 + 18], rgpf.RGP_EM_AMDGPU         // e_machine = 224
    mov dword [r13 + 20], 1                         // e_version = EV_CURRENT
    mov dword [r13 + 48], rgpf.RGP_ELF_MACH_AMDGCN_GFX1030
    mov word [r13 + 52], 64                         // e_ehsize
    mov word [r13 + 58], 64                         // e_shentsize
    mov word [r13 + 60], 5                          // e_shnum
    mov word [r13 + 62], 1                          // e_shstrndx = 1

    mov r14d, 64                                    // cur offset

    // Section 1: .strtab (141 bytes)
    lea rdi, [r13 + r14]
    lea rsi, [rel rgp_elf_strtab]
    mov edx, RGP_ELF_STRTAB_SIZE
    call _rgp_copy_mem
    add r14, RGP_ELF_STRTAB_SIZE

    // Section 2: .text (shader_code_size copied, padded with 0 to text_size)
    lea rdi, [r13 + r14]
    mov rsi, qword [rsp + 24]
    call _rgp_zero_mem
    lea rdi, [r13 + r14]
    mov rsi, qword [r12 + rgpf.RgpCaptureDesc.shader_code_ptr]
    mov edx, dword [r12 + rgpf.RgpCaptureDesc.shader_code_size]
    call _rgp_copy_mem
    add r14, qword [rsp + 24]

    // Section 3: .symtab (2 * 24 = 48 bytes: null sym + _amdgpu_cs_main)
    lea rdi, [r13 + r14]
    mov esi, 48
    call _rgp_zero_mem
    mov dword [r13 + r14 + 24 + 0], RGP_ELF_OFF_CS_MAIN // st_name
    mov byte  [r13 + r14 + 24 + 4], 2                   // st_info = STT_FUNC
    mov word  [r13 + r14 + 24 + 6], 2                   // st_shndx = .text (2)
    mov qword [r13 + r14 + 24 + 8], 0                   // st_value = 0
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.shader_code_size]
    mov qword [r13 + r14 + 24 + 16], rax                // st_size
    add r14, 48

    // Section 4: .note (20B note header + MsgPack amdpal metadata, 4B aligned)
    mov qword [rsp + 32], r14
    lea rdi, [r13 + r14]
    mov esi, 20
    call _rgp_zero_mem
    mov dword [r13 + r14 + 0], 7                        // n_namesz = sizeof("AMDGPU")
    mov dword [r13 + r14 + 8], rgpf.RGP_NT_AMDGPU_METADATA
    lea rdi, [r13 + r14 + 12]
    lea rsi, [rel s_note_amdgpu]
    mov edx, 8
    call _rgp_copy_mem
    add r14, 20

    // Encode MsgPack at r13 + r14 (exact Mesa ac_rgp_elf_object_pack.c:94-182)
    mov r15, r14                                        // msgpack_start
    mov byte [r13 + r14], 0x82                          // fixmap(2)
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_amdpal_ver]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x92                          // fixarray(2)
    mov byte [r13 + r14 + 1], 2                         // major = 2
    mov byte [r13 + r14 + 2], 1                         // minor = 1
    add r14, 3

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_amdpal_pipe]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x91                          // fixarray(1)
    mov byte [r13 + r14 + 1], 0x86                      // fixmap(6)
    add r14, 2

    // 1. .spill_threshold = 0xffff
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_spill]
    call _rgp_msgpack_str
    add r14, rax
    lea rdi, [r13 + r14]
    mov esi, 0xffff
    call _rgp_msgpack_u64
    add r14, rax

    // 2. .user_data_limit = 32
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_udata]
    call _rgp_msgpack_str
    add r14, rax
    lea rdi, [r13 + r14]
    mov esi, 32
    call _rgp_msgpack_u64
    add r14, rax

    // 3. .shaders = { ".compute": { ".api_shader_hash": [hash_lo, 0], ".hardware_mapping": [".cs"] } }
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_shaders]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x81                          // fixmap(1)
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_compute]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x82                          // fixmap(2)
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_api_hash]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x92                          // fixarray(2)
    inc r14
    lea rdi, [r13 + r14]
    mov rsi, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_lo]
    call _rgp_msgpack_u64
    add r14, rax
    mov byte [r13 + r14], 0                             // uint 0
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_hw_map]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x91                          // fixarray(1)
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_cs]
    call _rgp_msgpack_str
    add r14, rax

    // 4. .hardware_stages = { ".cs": { .entry_point, .sgpr_count, .vgpr_count, .scratch_memory_size, .wavefront_size, .lds_size } }
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_hw_stages]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x81                          // fixmap(1)
    inc r14
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_cs]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x86                          // fixmap(6)
    inc r14

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_entry]
    call _rgp_msgpack_str
    add r14, rax
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_cs_sym]
    call _rgp_msgpack_str
    add r14, rax

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_sgpr]
    call _rgp_msgpack_str
    add r14, rax
    mov esi, dword [r12 + rgpf.RgpCaptureDesc.shader_sgpr_count]
    test esi, esi
    jnz .be_sgpr_ok
    mov esi, 32
.be_sgpr_ok:
    lea rdi, [r13 + r14]
    call _rgp_msgpack_u64
    add r14, rax

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_vgpr]
    call _rgp_msgpack_str
    add r14, rax
    mov esi, dword [r12 + rgpf.RgpCaptureDesc.shader_vgpr_count]
    test esi, esi
    jnz .be_vgpr_ok
    mov esi, 16
.be_vgpr_ok:
    lea rdi, [r13 + r14]
    call _rgp_msgpack_u64
    add r14, rax

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_scratch]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0                             // scratch_memory_size = 0
    inc r14

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_wave]
    call _rgp_msgpack_str
    add r14, rax
    mov esi, dword [r12 + rgpf.RgpCaptureDesc.shader_wave_size]
    test esi, esi
    jnz .be_wv_ok
    mov esi, 32
.be_wv_ok:
    lea rdi, [r13 + r14]
    call _rgp_msgpack_u64
    add r14, rax

    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_lds]
    call _rgp_msgpack_str
    add r14, rax
    mov esi, dword [r12 + rgpf.RgpCaptureDesc.shader_lds_size]
    lea rdi, [r13 + r14]
    call _rgp_msgpack_u64
    add r14, rax

    // 5. .internal_pipeline_hash = [lo, hi]
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_int_hash]
    call _rgp_msgpack_str
    add r14, rax
    mov byte [r13 + r14], 0x92                          // fixarray(2)
    inc r14
    lea rdi, [r13 + r14]
    mov rsi, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_lo]
    call _rgp_msgpack_u64
    add r14, rax
    lea rdi, [r13 + r14]
    mov rsi, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_hi]
    call _rgp_msgpack_u64
    add r14, rax

    // 6. .api = "Vulkan"
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_api]
    call _rgp_msgpack_str
    add r14, rax
    lea rdi, [r13 + r14]
    lea rsi, [rel s_mp_vulkan]
    call _rgp_msgpack_str
    add r14, rax

    // Pad MsgPack payload to 4-byte boundary with zero bytes
    mov rax, r14
    sub rax, r15                                        // raw msgpack_size
.be_mp_pad:
    test rax, 3
    jz .be_mp_aligned
    mov byte [r13 + r14], 0
    inc r14
    inc rax
    jmp .be_mp_pad
.be_mp_aligned:
    mov qword [rsp + 40], rax                           // msgpack_size (4B aligned)
    mov rbx, qword [rsp + 32]                           // note_off
    mov dword [r13 + rbx + 4], eax                      // note_hdr.n_descsz = msgpack_size

    // Section headers (5 * 64 = 320 bytes) at r14
    mov qword [rsp + 48], r14
    mov qword [r13 + 40], r14                           // ehdr.e_shoff = sh_off
    lea rdi, [r13 + r14]
    mov esi, 320
    call _rgp_zero_mem

    // shdr[1]: .strtab (SHT_STRTAB = 3)
    lea rbx, [r13 + r14 + 64]
    mov dword [rbx + 0], RGP_ELF_OFF_STRTAB
    mov dword [rbx + 4], 3
    mov qword [rbx + 24], 64
    mov qword [rbx + 32], RGP_ELF_STRTAB_SIZE

    // shdr[2]: .text (SHT_PROGBITS = 1, SHF_ALLOC|SHF_EXECINSTR = 6)
    lea rbx, [r13 + r14 + 128]
    mov dword [rbx + 0], RGP_ELF_OFF_TEXT
    mov dword [rbx + 4], 1
    mov qword [rbx + 8], 6
    mov eax, 64 + RGP_ELF_STRTAB_SIZE
    mov qword [rbx + 24], rax
    mov rcx, qword [rsp + 24]
    mov qword [rbx + 32], rcx
    mov qword [rbx + 48], 256

    // shdr[3]: .symtab (SHT_SYMTAB = 2, sh_link = 1, sh_entsize = 24)
    lea rbx, [r13 + r14 + 192]
    mov dword [rbx + 0], RGP_ELF_OFF_SYMTAB
    mov dword [rbx + 4], 2
    add rax, rcx
    mov qword [rbx + 24], rax
    mov qword [rbx + 32], 48
    mov dword [rbx + 40], 1
    mov qword [rbx + 48], 8
    mov qword [rbx + 56], 24

    // shdr[4]: .note (SHT_NOTE = 7)
    lea rbx, [r13 + r14 + 256]
    mov dword [rbx + 0], RGP_ELF_OFF_NOTE
    mov dword [rbx + 4], 7
    mov rax, qword [rsp + 32]
    mov qword [rbx + 24], rax
    mov rax, qword [rsp + 40]
    add rax, 20
    mov qword [rbx + 32], rax
    mov qword [rbx + 48], 4

    add r14, 320

    // Align total ELF size to 4 bytes per RGP spec (ac_rgp.c:1012)
.be_elf_pad:
    test r14, 3
    jz .be_done
    mov byte [r13 + r14], 0
    inc r14
    jmp .be_elf_pad

.be_done:
    mov rax, r14
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.be_fail:
    mov rax, -1
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// rgp_fill_asic_preset_gfx103(rdi=RgpAsicInfo*, esi=is_gfx1036)
// Deterministic GFX10.3 ASIC preset for offline fixture export (gfx1032 Navi22 vs gfx1036 Raphael).
rgp_fill_asic_preset_gfx103:
    push rbx
    push r12
    mov rbx, rdi
    mov r12d, esi

    mov rdi, rbx
    mov esi, rgpf.RgpAsicInfo.SIZE
    call _rgp_zero_mem

    // Common GFX10.3 fields
    mov dword [rbx + rgpf.RgpAsicInfo.gfxip_level], rgpf.RGP_GFXIP_LEVEL_GFX10_3
    mov dword [rbx + rgpf.RgpAsicInfo.l1_cache_size], 16384             // TCP L0 16 KiB
    mov dword [rbx + rgpf.RgpAsicInfo.gl1_cache_size], 131072           // GL1 128 KiB
    mov dword [rbx + rgpf.RgpAsicInfo.inst_cache_size], 32768           // SQC I$ 32 KiB
    mov dword [rbx + rgpf.RgpAsicInfo.scalar_cache_size], 16384         // SQC K$ 16 KiB
    mov eax, 100000000
    mov qword [rbx + rgpf.RgpAsicInfo.gpu_timestamp_freq], rax          // 100 MHz

    test r12d, r12d
    jnz .fp_1036

    // gfx1032 (Navi 22, discrete)
    mov dword [rbx + rgpf.RgpAsicInfo.device_id], 0x73df
    mov dword [rbx + rgpf.RgpAsicInfo.pci_rev_id], 0xc1
    mov dword [rbx + rgpf.RgpAsicInfo.shader_engines], 2
    mov dword [rbx + rgpf.RgpAsicInfo.sa_per_se], 2
    mov dword [rbx + rgpf.RgpAsicInfo.cu_per_se], 20
    mov dword [rbx + rgpf.RgpAsicInfo.gpu_type], rgpf.RGP_GPU_TYPE_DISCRETE
    mov dword [rbx + rgpf.RgpAsicInfo.vram_bus_width], 192
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_GDDR6
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 16
    mov dword [rbx + rgpf.RgpAsicInfo.l2_cache_size], 3145728           // 3 MiB
    mov dword [rbx + rgpf.RgpAsicInfo.mall_cache_size], 100663296       // 96 MiB
    mov rax, 12884901888                                                // 12 GiB
    mov qword [rbx + rgpf.RgpAsicInfo.vram_size], rax
    mov eax, 2581000000
    mov qword [rbx + rgpf.RgpAsicInfo.max_shader_core_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_shader_clock], rax
    mov eax, 1000000000
    mov qword [rbx + rgpf.RgpAsicInfo.max_memory_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_memory_clock], rax
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + 0], 0x03ff
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + 2], 0x03ff
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + 4], 0x03ff
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + 6], 0x03ff
    lea rdi, [rbx + rgpf.RgpAsicInfo.gpu_name]
    lea rsi, [rel s_rgp_name_1032]
    mov edx, 64
    call _rgp_copy_cstr
    jmp .fp_done

.fp_1036:
    // gfx1036 (Raphael iGPU, integrated)
    mov dword [rbx + rgpf.RgpAsicInfo.device_id], 0x164e
    mov dword [rbx + rgpf.RgpAsicInfo.pci_rev_id], 0xc9
    mov dword [rbx + rgpf.RgpAsicInfo.shader_engines], 1
    mov dword [rbx + rgpf.RgpAsicInfo.sa_per_se], 1
    mov dword [rbx + rgpf.RgpAsicInfo.cu_per_se], 2
    mov dword [rbx + rgpf.RgpAsicInfo.gpu_type], rgpf.RGP_GPU_TYPE_INTEGRATED
    mov dword [rbx + rgpf.RgpAsicInfo.vram_bus_width], 128
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_DDR5
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 2
    mov dword [rbx + rgpf.RgpAsicInfo.l2_cache_size], 262144            // 256 KiB
    mov dword [rbx + rgpf.RgpAsicInfo.mall_cache_size], 0
    mov eax, 536870912                                                  // 512 MiB
    mov qword [rbx + rgpf.RgpAsicInfo.vram_size], rax
    mov eax, 2200000000
    mov qword [rbx + rgpf.RgpAsicInfo.max_shader_core_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_shader_clock], rax
    mov eax, 2400000000
    mov qword [rbx + rgpf.RgpAsicInfo.max_memory_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_memory_clock], rax
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + 0], 0x0003
    lea rdi, [rbx + rgpf.RgpAsicInfo.gpu_name]
    lea rsi, [rel s_rgp_name_1036]
    mov edx, 64
    call _rgp_copy_cstr

.fp_done:
    pop r12
    pop rbx
    ret

// rgp_query_asic_info(edi=drm_fd, rsi=RgpAsicInfo*) -> rax=0 ok, <0 err
// Queries real hardware ASIC properties via DRM_IOCTL_AMDGPU_INFO:
//   - AMDGPU_INFO_DEV_INFO (0x16)
//   - AMDGPU_INFO_VRAM_GTT (0x14)
//   - AMDGPU_INFO_SENSOR (0x1d: SCLK, MCLK)
//   - AMDGPU_INFO_TIMESTAMP (0x05) bracketed by CLOCK_MONOTONIC
rgp_query_asic_info:
    push rbx
    push r12
    push r13
    sub rsp, 528
    // [rsp+0..32):    struct drm_amdgpu_info (32B)
    // [rsp+32..480):  struct drm_amdgpu_info_device (440B)
    // [rsp+480..504): struct drm_amdgpu_info_vram_gtt (24B) / sensor u32 / timestamp u64
    // [rsp+504..520): struct timespec (16B)
    mov r12d, edi                   // drm_fd
    mov rbx, rsi                    // RgpAsicInfo*

    // Initialize with GFX10.3 defaults first
    mov rdi, rbx
    mov esi, 1
    call rgp_fill_asic_preset_gfx103

    // 1. AMDGPU_INFO_DEV_INFO (0x16)
    lea rdi, [rsp + 32]
    mov esi, AMDGPU_DEVINFO_SIZE
    call _rgp_zero_mem
    lea rax, [rsp + 32]
    mov qword [rsp + 0], rax
    mov dword [rsp + 8], AMDGPU_DEVINFO_SIZE
    mov dword [rsp + 12], drm.AMDGPU_INFO_DEV_INFO
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov eax, RGP_SYS_IOCTL
    mov edi, r12d
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    mov rdx, rsp
    syscall
    test rax, rax
    js .qa_ret

    // Extract fields from drm_amdgpu_info_device
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_DEVICE_ID]
    mov dword [rbx + rgpf.RgpAsicInfo.device_id], eax
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_PCI_REV]
    mov dword [rbx + rgpf.RgpAsicInfo.pci_rev_id], eax

    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_NUM_SE]
    test eax, eax
    jnz .qa_se_ok
    mov eax, 1
.qa_se_ok:
    mov dword [rbx + rgpf.RgpAsicInfo.shader_engines], eax

    mov ecx, dword [rsp + 32 + AMDGPU_DEVINFO_NUM_SA_PER_SE]
    test ecx, ecx
    jnz .qa_sa_ok
    mov ecx, 1
.qa_sa_ok:
    mov dword [rbx + rgpf.RgpAsicInfo.sa_per_se], ecx

    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_NUM_CU_PER_SH]
    imul eax, ecx
    mov dword [rbx + rgpf.RgpAsicInfo.cu_per_se], eax

    // gpu_timestamp_freq = gpu_counter_freq (KHz) * 1000
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_GPU_CNT_FREQ]
    imul rax, rax, 1000
    test rax, rax
    jz .qa_tsf_skip
    mov qword [rbx + rgpf.RgpAsicInfo.gpu_timestamp_freq], rax
.qa_tsf_skip:
    // max_engine_clock & max_memory_clock (KHz -> Hz)
    mov rax, qword [rsp + 32 + AMDGPU_DEVINFO_MAX_ENG_CLK]
    imul rax, rax, 1000
    mov qword [rbx + rgpf.RgpAsicInfo.max_shader_core_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_shader_clock], rax

    mov rax, qword [rsp + 32 + AMDGPU_DEVINFO_MAX_MEM_CLK]
    imul rax, rax, 1000
    mov qword [rbx + rgpf.RgpAsicInfo.max_memory_clock], rax
    mov qword [rbx + rgpf.RgpAsicInfo.trace_memory_clock], rax

    // gpu_type from ids_flags & AMDGPU_IDS_FLAGS_FUSION
    mov rax, qword [rsp + 32 + AMDGPU_DEVINFO_IDS_FLAGS]
    test rax, rgpf.RGP_AMDGPU_IDS_FLAGS_FUSION
    jnz .qa_integ
    mov dword [rbx + rgpf.RgpAsicInfo.gpu_type], rgpf.RGP_GPU_TYPE_DISCRETE
    jmp .qa_vram_t
.qa_integ:
    mov dword [rbx + rgpf.RgpAsicInfo.gpu_type], rgpf.RGP_GPU_TYPE_INTEGRATED

.qa_vram_t:
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_VRAM_BIT_WIDTH]
    mov dword [rbx + rgpf.RgpAsicInfo.vram_bus_width], eax

    // Map kernel AMDGPU_VRAM_TYPE_* to RGP sqtt_memory_type + memory_ops_per_clock
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_VRAM_TYPE]
    cmp eax, 9                      // GDDR6
    je .qa_vt_gddr6
    cmp eax, 10                     // DDR5
    je .qa_vt_ddr5
    cmp eax, 8                      // DDR4
    je .qa_vt_ddr4
    cmp eax, 12                     // LPDDR5
    je .qa_vt_lpddr5
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_UNKNOWN
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 2
    jmp .qa_tcc
.qa_vt_gddr6:
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_GDDR6
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 16
    jmp .qa_tcc
.qa_vt_ddr5:
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_DDR5
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 2
    jmp .qa_tcc
.qa_vt_ddr4:
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_DDR4
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 2
    jmp .qa_tcc
.qa_vt_lpddr5:
    mov dword [rbx + rgpf.RgpAsicInfo.vram_type], rgpf.RGP_MEM_TYPE_LPDDR5
    mov dword [rbx + rgpf.RgpAsicInfo.memory_ops_per_clock], 2

.qa_tcc:
    // L2 cache size: num_tcc_blocks * 256 KiB (GFX10.3)
    mov eax, dword [rsp + 32 + AMDGPU_DEVINFO_NUM_TCC]
    test eax, eax
    jz .qa_cumask
    shl eax, 18                     // * 262144
    mov dword [rbx + rgpf.RgpAsicInfo.l2_cache_size], eax

.qa_cumask:
    // Copy cu_bitmap[4][4] (u32) -> cu_mask[se][sa] (u16) for se=0..3, sa=0..1
    xor ecx, ecx
.qa_se_lp:
    cmp ecx, 4
    jae .qa_name
    mov eax, ecx
    shl eax, 4                      // se * 16 bytes (4 u32s)
    mov edx, dword [rsp + 32 + AMDGPU_DEVINFO_CU_BITMAP + rax + 0]
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + rcx*4 + 0], dx
    mov edx, dword [rsp + 32 + AMDGPU_DEVINFO_CU_BITMAP + rax + 4]
    mov word [rbx + rgpf.RgpAsicInfo.cu_mask + rcx*4 + 2], dx
    inc ecx
    jmp .qa_se_lp

.qa_name:
    // Pick ASIC name from PCI device_id
    mov eax, dword [rbx + rgpf.RgpAsicInfo.device_id]
    lea rsi, [rel s_rgp_name_1036]
    cmp eax, 0x164e
    je .qa_set_nm
    lea rsi, [rel s_rgp_name_1032]
    cmp eax, 0x73df
    je .qa_set_nm
    lea rsi, [rel s_rgp_name_gfx103]
.qa_set_nm:
    lea rdi, [rbx + rgpf.RgpAsicInfo.gpu_name]
    mov edx, 64
    call _rgp_copy_cstr

    // 2. AMDGPU_INFO_VRAM_GTT (0x14) -> vram_size
    lea rax, [rsp + 480]
    mov qword [rsp + 0], rax
    mov dword [rsp + 8], 24
    mov dword [rsp + 12], rgpf.RGP_AMDGPU_INFO_VRAM_GTT
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov eax, RGP_SYS_IOCTL
    mov edi, r12d
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    mov rdx, rsp
    syscall
    test rax, rax
    js .qa_sclk
    mov rax, qword [rsp + 480]
    mov qword [rbx + rgpf.RgpAsicInfo.vram_size], rax

.qa_sclk:
    // 3. AMDGPU_INFO_SENSOR GFX_SCLK (MHz -> Hz; optional)
    mov dword [rsp + 480], 0
    lea rax, [rsp + 480]
    mov qword [rsp + 0], rax
    mov dword [rsp + 8], 4
    mov dword [rsp + 12], rgpf.RGP_AMDGPU_INFO_SENSOR
    mov dword [rsp + 16], rgpf.RGP_AMDGPU_SENSOR_GFX_SCLK
    mov dword [rsp + 20], 0
    mov eax, RGP_SYS_IOCTL
    mov edi, r12d
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    mov rdx, rsp
    syscall
    test rax, rax
    js .qa_mclk
    mov eax, dword [rsp + 480]
    test eax, eax
    jz .qa_mclk
    imul rax, rax, 1000000
    mov qword [rbx + rgpf.RgpAsicInfo.trace_shader_clock], rax

.qa_mclk:
    // 4. AMDGPU_INFO_SENSOR GFX_MCLK (MHz -> Hz; optional)
    mov dword [rsp + 480], 0
    lea rax, [rsp + 480]
    mov qword [rsp + 0], rax
    mov dword [rsp + 8], 4
    mov dword [rsp + 12], rgpf.RGP_AMDGPU_INFO_SENSOR
    mov dword [rsp + 16], rgpf.RGP_AMDGPU_SENSOR_GFX_MCLK
    mov dword [rsp + 20], 0
    mov eax, RGP_SYS_IOCTL
    mov edi, r12d
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    mov rdx, rsp
    syscall
    test rax, rax
    js .qa_cal
    mov eax, dword [rsp + 480]
    test eax, eax
    jz .qa_cal
    imul rax, rax, 1000000
    mov qword [rbx + rgpf.RgpAsicInfo.trace_memory_clock], rax

.qa_cal:
    // 5. Clock calibration: CLOCK_MONOTONIC + AMDGPU_INFO_TIMESTAMP
    mov eax, RGP_SYS_CLOCK_GETTIME
    mov edi, 1                      // CLOCK_MONOTONIC
    lea rsi, [rsp + 504]
    syscall
    mov rax, qword [rsp + 504]
    imul rax, rax, 1000000000
    add rax, qword [rsp + 512]
    mov qword [rbx + rgpf.RgpAsicInfo.cal_cpu_timestamp], rax

    mov qword [rsp + 480], 0
    lea rax, [rsp + 480]
    mov qword [rsp + 0], rax
    mov dword [rsp + 8], 8
    mov dword [rsp + 12], drm.AMDGPU_INFO_TIMESTAMP
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 0
    mov eax, RGP_SYS_IOCTL
    mov edi, r12d
    mov esi, drm.DRM_IOCTL_AMDGPU_INFO
    mov rdx, rsp
    syscall
    test rax, rax
    js .qa_ok
    mov rax, qword [rsp + 480]
    mov qword [rbx + rgpf.RgpAsicInfo.cal_gpu_timestamp], rax

.qa_ok:
    xor eax, eax
.qa_ret:
    add rsp, 528
    pop r13
    pop r12
    pop rbx
    ret

// rgp_write_file(rdi=RgpCaptureDesc*, rsi=out_buf, rdx=out_cap) -> rax=total_bytes or -1
// Pure-assembly deterministic RGP SQTT v1.6 file writer (zero syscalls).
rgp_write_file:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 64
    // [rsp+0]  = desc*
    // [rsp+8]  = out_buf*
    // [rsp+16] = out_cap
    // [rsp+24] = asic*
    // [rsp+32] = spm_num_samples
    // [rsp+40] = spm_sample_size
    // [rsp+48] = spm_num_counters
    mov qword [rsp + 0], rdi
    mov qword [rsp + 8], rsi
    mov qword [rsp + 16], rdx
    mov r12, rdi                    // desc
    mov r13, rsi                    // out_buf
    xor r14d, r14d                  // file_offset = 0

    mov rax, qword [r12 + rgpf.RgpCaptureDesc.asic_ptr]
    test rax, rax
    jz .wf_fail
    mov qword [rsp + 24], rax

    // Require at least header + cpu + asic + api = 56+112+768+560 = 1496 bytes
    cmp rdx, 1496
    jb .wf_fail

    // ---- 1. RgpFileHeader (56 bytes, ac_rgp.c:83-102) ----
    mov rdi, r13
    mov esi, rgpf.RgpFileHeader.SIZE
    call _rgp_zero_mem
    mov dword [r13 + rgpf.RgpFileHeader.magic_number], rgpf.RGP_FILE_MAGIC_NUMBER
    mov dword [r13 + rgpf.RgpFileHeader.version_major], rgpf.RGP_FILE_VERSION_MAJOR
    mov dword [r13 + rgpf.RgpFileHeader.version_minor], rgpf.RGP_FILE_VERSION_MINOR
    mov dword [r13 + rgpf.RgpFileHeader.flags], rgpf.RGP_HEADER_FLAG_SEM_ETW
    mov dword [r13 + rgpf.RgpFileHeader.chunk_offset], rgpf.RgpFileHeader.SIZE
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.day_in_month]
    mov dword [r13 + rgpf.RgpFileHeader.day_in_month], eax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.month_0_11]
    mov dword [r13 + rgpf.RgpFileHeader.month], eax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.year_since_1900]
    mov dword [r13 + rgpf.RgpFileHeader.year], eax
    add r14, rgpf.RgpFileHeader.SIZE

    // ---- 2. CpuInfo Chunk (type=7, v0.0, 112 bytes, ac_rgp.c:130-143) ----
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, rgpf.RgpChunkCpuInfo.SIZE
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_CPU_INFO
    mov word  [rbx + 4], 0                          // minor
    mov word  [rbx + 6], 0                          // major
    mov dword [rbx + 8], rgpf.RgpChunkCpuInfo.SIZE
    lea rdi, [rbx + rgpf.RgpChunkCpuInfo.vendor_id]
    lea rsi, [rel s_rgp_cpu_vendor]
    mov edx, 16
    call _rgp_copy_cstr
    lea rdi, [rbx + rgpf.RgpChunkCpuInfo.processor_brand]
    lea rsi, [rel s_rgp_cpu_brand]
    mov edx, 48
    call _rgp_copy_cstr
    mov eax, 1000000000
    mov qword [rbx + rgpf.RgpChunkCpuInfo.cpu_timestamp_freq], rax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.cpu_clock_mhz]
    mov dword [rbx + rgpf.RgpChunkCpuInfo.clock_speed], eax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.cpu_cores_logical]
    test eax, eax
    jnz .wf_lc_ok
    mov eax, 1
.wf_lc_ok:
    mov dword [rbx + rgpf.RgpChunkCpuInfo.num_logical_cores], eax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.cpu_cores_physical]
    test eax, eax
    jnz .wf_pc_ok
    mov eax, 1
.wf_pc_ok:
    mov dword [rbx + rgpf.RgpChunkCpuInfo.num_physical_cores], eax
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.system_ram_mb]
    mov dword [rbx + rgpf.RgpChunkCpuInfo.system_ram_size], eax
    add r14, rgpf.RgpChunkCpuInfo.SIZE

    // ---- 3. AsicInfo Chunk (type=0, v0.5, 768 bytes, ac_rgp.c:258-315, 369-449) ----
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, rgpf.RgpChunkAsicInfo.SIZE
    call _rgp_zero_mem
    mov r15, qword [rsp + 24]                       // asic*
    mov dword [rbx + 0], rgpf.RGP_CHUNK_ASIC_INFO
    mov word  [rbx + 4], 5                          // minor = 5
    mov word  [rbx + 6], 0                          // major = 0
    mov dword [rbx + 8], rgpf.RgpChunkAsicInfo.SIZE
    mov qword [rbx + rgpf.RgpChunkAsicInfo.flags], rgpf.RGP_ASIC_FLAG_PS1_EVENT_TOKENS

    mov rax, qword [r15 + rgpf.RgpAsicInfo.trace_shader_clock]
    test rax, rax
    jnz .wf_sclk_ok
    mov eax, 1300000000                             // Mesa ac_rgp.c:391 fallback
.wf_sclk_ok:
    mov qword [rbx + rgpf.RgpChunkAsicInfo.trace_shader_core_clock], rax

    mov rax, qword [r15 + rgpf.RgpAsicInfo.trace_memory_clock]
    test rax, rax
    jnz .wf_mclk_ok
    mov eax, 687000000                              // Mesa ac_rgp.c:393 fallback
.wf_mclk_ok:
    mov qword [rbx + rgpf.RgpChunkAsicInfo.trace_memory_clock], rax

    mov eax, dword [r15 + rgpf.RgpAsicInfo.device_id]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.device_id], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.pci_rev_id]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.device_revision_id], eax

    // GFX10.3 architectural constants (Mesa ac_gpu_info.c + ac_rgp.c:396-411)
    mov dword [rbx + rgpf.RgpChunkAsicInfo.vgprs_per_simd], 1024        // 512 wave64 * 2 (wave32)
    mov dword [rbx + rgpf.RgpChunkAsicInfo.sgprs_per_simd], 1728        // 108 * 16 (GFX10.3 RDNA2)
    mov eax, dword [r15 + rgpf.RgpAsicInfo.shader_engines]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.shader_engines], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.cu_per_se]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.compute_unit_per_shader_engine], eax
    mov dword [rbx + rgpf.RgpChunkAsicInfo.simd_per_compute_unit], 2
    mov dword [rbx + rgpf.RgpChunkAsicInfo.wavefronts_per_simd], 16
    mov dword [rbx + rgpf.RgpChunkAsicInfo.minimum_vgpr_alloc], 4
    mov dword [rbx + rgpf.RgpChunkAsicInfo.vgpr_alloc_granularity], 8
    mov dword [rbx + rgpf.RgpChunkAsicInfo.minimum_sgpr_alloc], 128
    mov dword [rbx + rgpf.RgpChunkAsicInfo.sgpr_alloc_granularity], 128
    mov dword [rbx + rgpf.RgpChunkAsicInfo.hardware_contexts], 8
    mov eax, dword [r15 + rgpf.RgpAsicInfo.gpu_type]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.gpu_type], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.gfxip_level]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.gfxip_level], eax

    mov rax, qword [r15 + rgpf.RgpAsicInfo.vram_size]
    mov qword [rbx + rgpf.RgpChunkAsicInfo.vram_size], rax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.vram_bus_width]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.vram_bus_width], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.l2_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.l2_cache_size], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.l1_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.l1_cache_size], eax
    mov dword [rbx + rgpf.RgpChunkAsicInfo.lds_size], 65536

    lea rdi, [rbx + rgpf.RgpChunkAsicInfo.gpu_name]
    lea rsi, [r15 + rgpf.RgpAsicInfo.gpu_name]
    mov edx, 256
    call _rgp_copy_cstr

    // prims_per_clock = (float)shader_engines (pure GPR IEEE-754 conversion, zero XMM clobber)
    mov eax, dword [r15 + rgpf.RgpAsicInfo.shader_engines]
    test eax, eax
    jz .wf_ppc_store
    bsr edx, eax
    mov ecx, 23
    sub ecx, edx
    shl eax, cl
    and eax, 0x7fffff
    add edx, 127
    shl edx, 23
    or eax, edx
.wf_ppc_store:
    mov dword [rbx + rgpf.RgpChunkAsicInfo.prims_per_clock], eax

    mov rax, qword [r15 + rgpf.RgpAsicInfo.gpu_timestamp_freq]
    mov qword [rbx + rgpf.RgpChunkAsicInfo.gpu_timestamp_frequency], rax
    mov rax, qword [r15 + rgpf.RgpAsicInfo.max_shader_core_clock]
    mov qword [rbx + rgpf.RgpChunkAsicInfo.max_shader_core_clock], rax
    mov rax, qword [r15 + rgpf.RgpAsicInfo.max_memory_clock]
    mov qword [rbx + rgpf.RgpChunkAsicInfo.max_memory_clock], rax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.memory_ops_per_clock]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.memory_ops_per_clock], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.vram_type]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.memory_chip_type], eax
    mov dword [rbx + rgpf.RgpChunkAsicInfo.lds_granularity], 512

    // Copy cu_mask[8][2] (32 bytes)
    lea rdi, [rbx + rgpf.RgpChunkAsicInfo.cu_mask]
    lea rsi, [r15 + rgpf.RgpAsicInfo.cu_mask]
    mov edx, 32
    call _rgp_copy_mem

    mov eax, dword [r15 + rgpf.RgpAsicInfo.gl1_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.gl1_cache_size], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.inst_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.instruction_cache_size], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.scalar_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.scalar_cache_size], eax
    mov eax, dword [r15 + rgpf.RgpAsicInfo.mall_cache_size]
    mov dword [rbx + rgpf.RgpChunkAsicInfo.mall_cache_size], eax
    add r14, rgpf.RgpChunkAsicInfo.SIZE

    // ---- 4. ApiInfo Chunk (type=3, v0.2, 560 bytes, ac_rgp.c:503-534) ----
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, rgpf.RgpChunkApiInfo.SIZE
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_API_INFO
    mov word  [rbx + 4], 2                          // minor = 2
    mov word  [rbx + 6], 0                          // major = 0
    mov dword [rbx + 8], rgpf.RgpChunkApiInfo.SIZE
    mov dword [rbx + rgpf.RgpChunkApiInfo.api_type], rgpf.RGP_API_TYPE_VULKAN
    mov dword [rbx + rgpf.RgpChunkApiInfo.profiling_mode], rgpf.RGP_PROF_MODE_PRESENT
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.inst_trace_se_mask]
    test eax, eax
    jz .wf_api_done
    mov dword [rbx + rgpf.RgpChunkApiInfo.instruction_trace_mode], rgpf.RGP_INST_TRACE_FULL_FRAME
    mov qword [rbx + rgpf.RgpChunkApiInfo.instruction_trace_data], rax
.wf_api_done:
    add r14, rgpf.RgpChunkApiInfo.SIZE

    // ---- 5/6/7. CodeObjectDatabase + LoaderEvents + PsoCorrelation (if shader provided) ----
    cmp qword [r12 + rgpf.RgpCaptureDesc.shader_code_ptr], 0
    je .wf_queue_timings
    cmp dword [r12 + rgpf.RgpCaptureDesc.shader_code_size], 0
    je .wf_queue_timings

    // 5. CodeObjectDatabase (type=9, v0.0, 32B hdr + 4B rec_size + ELF)
    mov rbx, r14                                    // chunk start offset
    mov rdx, qword [rsp + 16]
    sub rdx, r14
    cmp rdx, 64
    jb .wf_fail
    lea rdi, [r13 + r14]
    mov esi, rgpf.RgpChunkCodeObjectDb.SIZE
    call _rgp_zero_mem
    add r14, rgpf.RgpChunkCodeObjectDb.SIZE
    mov r15, r14                                    // rec_size field offset
    add r14, 4                                      // space for u32 code_object_record.size

    mov rdi, r12
    lea rsi, [r13 + r14]
    mov rdx, qword [rsp + 16]
    sub rdx, r14
    call _rgp_build_code_object_elf
    test rax, rax
    js .wf_fail
    mov dword [r13 + r15], eax                      // code_object_record.size = align4(elf_size)
    add r14, rax

    // Patch CodeObjectDatabase header
    mov rax, r14
    sub rax, rbx                                    // chunk_size
    mov dword [r13 + rbx + 0], rgpf.RGP_CHUNK_CODE_OBJECT_DATABASE
    mov word  [r13 + rbx + 4], 0
    mov word  [r13 + rbx + 6], 0
    mov dword [r13 + rbx + 8], eax
    mov dword [r13 + rbx + rgpf.RgpChunkCodeObjectDb.offset], ebx
    mov dword [r13 + rbx + rgpf.RgpChunkCodeObjectDb.flags], 0
    mov dword [r13 + rbx + rgpf.RgpChunkCodeObjectDb.size], eax
    mov dword [r13 + rbx + rgpf.RgpChunkCodeObjectDb.record_count], 1

    // 6. CodeObjectLoaderEvents (type=10, v1.0, 32B + 40B = 72B, ac_rgp.c:563-595)
    lea rax, [r14 + 72]
    cmp rax, qword [rsp + 16]
    ja .wf_fail
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, 72
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_CODE_OBJECT_LOADER_EVENTS
    mov word  [rbx + 4], 0                          // minor = 0
    mov word  [rbx + 6], 1                          // major = 1
    mov dword [rbx + 8], 72
    mov dword [rbx + rgpf.RgpChunkCodeObjectLoaderEvents.offset], r14d
    mov dword [rbx + rgpf.RgpChunkCodeObjectLoaderEvents.record_size], rgpf.RgpLoaderEventRecord.SIZE
    mov dword [rbx + rgpf.RgpChunkCodeObjectLoaderEvents.record_count], 1
    lea r15, [rbx + 32]
    mov dword [r15 + rgpf.RgpLoaderEventRecord.loader_event_type], rgpf.RGP_LOADER_LOAD_TO_GPU
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.shader_base_va]
    mov qword [r15 + rgpf.RgpLoaderEventRecord.base_address], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_lo]
    mov qword [r15 + rgpf.RgpLoaderEventRecord.code_object_hash0], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_hi]
    mov qword [r15 + rgpf.RgpLoaderEventRecord.code_object_hash1], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.queue_cpu_ts]
    mov qword [r15 + rgpf.RgpLoaderEventRecord.time_stamp], rax
    add r14, 72

    // 7. PsoCorrelation (type=11, v0.0, 32B + 88B = 120B, ac_rgp.c:597-625)
    lea rax, [r14 + 120]
    cmp rax, qword [rsp + 16]
    ja .wf_fail
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, 120
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_PSO_CORRELATION
    mov word  [rbx + 4], 0
    mov word  [rbx + 6], 0
    mov dword [rbx + 8], 120
    mov dword [rbx + rgpf.RgpChunkPsoCorrelation.offset], r14d
    mov dword [rbx + rgpf.RgpChunkPsoCorrelation.record_size], rgpf.RgpPsoCorrelationRecord.SIZE
    mov dword [rbx + rgpf.RgpChunkPsoCorrelation.record_count], 1
    lea r15, [rbx + 32]
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.api_pso_hash]
    mov qword [r15 + rgpf.RgpPsoCorrelationRecord.api_pso_hash], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_lo]
    mov qword [r15 + rgpf.RgpPsoCorrelationRecord.pipeline_hash0], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.pipeline_hash_hi]
    mov qword [r15 + rgpf.RgpPsoCorrelationRecord.pipeline_hash1], rax
    mov rsi, qword [r12 + rgpf.RgpCaptureDesc.shader_name_ptr]
    test rsi, rsi
    jnz .wf_pso_nm
    lea rsi, [rel s_rgp_def_shader]
.wf_pso_nm:
    lea rdi, [r15 + rgpf.RgpPsoCorrelationRecord.api_level_obj_name]
    mov edx, 64
    call _rgp_copy_cstr
    add r14, 120

.wf_queue_timings:
    // ---- 8. QueueEventTimings (type=5, v1.1, 32 + 24 + 56 = 112B, ac_rgp.c:695-749) ----
    lea rax, [r14 + 112]
    cmp rax, qword [rsp + 16]
    ja .wf_fail
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, 112
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_QUEUE_EVENT_TIMINGS
    mov word  [rbx + 4], 1                          // minor = 1
    mov word  [rbx + 6], 1                          // major = 1
    mov dword [rbx + 8], 112
    mov dword [rbx + rgpf.RgpChunkQueueEventTimings.queue_info_table_record_count], 1
    mov dword [rbx + rgpf.RgpChunkQueueEventTimings.queue_info_table_size], rgpf.RgpQueueInfoRecord.SIZE
    mov dword [rbx + rgpf.RgpChunkQueueEventTimings.queue_event_table_record_count], 1
    mov dword [rbx + rgpf.RgpChunkQueueEventTimings.queue_event_table_size], rgpf.RgpQueueEventRecord.SIZE

    lea r15, [rbx + 32]
    mov qword [r15 + rgpf.RgpQueueInfoRecord.queue_id], 1
    mov qword [r15 + rgpf.RgpQueueInfoRecord.queue_context], 1
    mov dword [r15 + rgpf.RgpQueueInfoRecord.hardware_info], rgpf.RGP_QUEUE_TYPE_COMPUTE | (rgpf.RGP_ENGINE_TYPE_COMPUTE << 8)

    lea r15, [rbx + 56]
    mov dword [r15 + rgpf.RgpQueueEventRecord.event_type], rgpf.RGP_QEVENT_CMDBUF_SUBMIT
    mov dword [r15 + rgpf.RgpQueueEventRecord.sqtt_cb_id], 1
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.queue_cpu_ts]
    mov qword [r15 + rgpf.RgpQueueEventRecord.cpu_timestamp], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.queue_gpu_ts_begin]
    mov qword [r15 + rgpf.RgpQueueEventRecord.gpu_timestamp0], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.queue_gpu_ts_end]
    mov qword [r15 + rgpf.RgpQueueEventRecord.gpu_timestamp1], rax
    add r14, 112

    // ---- 9. ClockCalibration (type=6, v0.0, 40B, ac_rgp.c:751-771) ----
    lea rax, [r14 + 40]
    cmp rax, qword [rsp + 16]
    ja .wf_fail
    lea rbx, [r13 + r14]
    mov rdi, rbx
    mov esi, 40
    call _rgp_zero_mem
    mov dword [rbx + 0], rgpf.RGP_CHUNK_CLOCK_CALIBRATION
    mov word  [rbx + 4], 0
    mov word  [rbx + 6], 0
    mov dword [rbx + 8], 40
    mov r15, qword [rsp + 24]
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.cal_cpu_ts]
    test rax, rax
    jnz .wf_cal_c
    mov rax, qword [r15 + rgpf.RgpAsicInfo.cal_cpu_timestamp]
.wf_cal_c:
    mov qword [rbx + rgpf.RgpChunkClockCalibration.cpu_timestamp], rax
    mov rax, qword [r12 + rgpf.RgpCaptureDesc.cal_gpu_ts]
    test rax, rax
    jnz .wf_cal_g
    mov rax, qword [r15 + rgpf.RgpAsicInfo.cal_gpu_timestamp]
.wf_cal_g:
    mov qword [rbx + rgpf.RgpChunkClockCalibration.gpu_timestamp], rax
    add r14, 40

    // ---- 10. Per-SE SqttDesc (32B, v0.2) + SqttData (24B + data, v0.0) (ac_rgp.c:1048-1068) ----
    xor r15d, r15d                                  // se idx = 0
.wf_se_lp:
    cmp r15d, dword [r12 + rgpf.RgpCaptureDesc.num_se_traces]
    jae .wf_spm
    mov rbx, qword [r12 + rgpf.RgpCaptureDesc.se_traces_ptr]
    imul rax, r15, rgpf.RgpSeTrace.SIZE
    add rbx, rax                                    // RgpSeTrace*

    mov ecx, dword [rbx + rgpf.RgpSeTrace.data_len]
    lea rax, [r14 + 56]
    add rax, rcx
    cmp rax, qword [rsp + 16]
    ja .wf_fail

    // SqttDesc (32B)
    lea rdi, [r13 + r14]
    mov esi, 32
    call _rgp_zero_mem
    mov eax, r15d
    shl eax, 8
    or eax, rgpf.RGP_CHUNK_SQTT_DESC
    mov dword [r13 + r14 + 0], eax
    mov word  [r13 + r14 + 4], 2                    // minor = 2
    mov word  [r13 + r14 + 6], 0                    // major = 0
    mov dword [r13 + r14 + 8], 32
    mov eax, dword [rbx + rgpf.RgpSeTrace.shader_engine_index]
    mov dword [r13 + r14 + rgpf.RgpChunkSqttDesc.shader_engine_index], eax
    mov dword [r13 + r14 + rgpf.RgpChunkSqttDesc.sqtt_version], rgpf.RGP_SQTT_VERSION_2_4
    mov word  [r13 + r14 + rgpf.RgpChunkSqttDesc.instrumentation_spec_version], 1
    mov word  [r13 + r14 + rgpf.RgpChunkSqttDesc.instrumentation_api_version], 5
    mov eax, dword [rbx + rgpf.RgpSeTrace.compute_unit_index]
    mov dword [r13 + r14 + rgpf.RgpChunkSqttDesc.compute_unit_index], eax
    add r14, 32

    // SqttData (24B + data_len)
    lea rdi, [r13 + r14]
    mov esi, 24
    call _rgp_zero_mem
    mov eax, r15d
    shl eax, 8
    or eax, rgpf.RGP_CHUNK_SQTT_DATA
    mov dword [r13 + r14 + 0], eax
    mov word  [r13 + r14 + 4], 0
    mov word  [r13 + r14 + 6], 0
    mov ecx, dword [rbx + rgpf.RgpSeTrace.data_len]
    lea eax, [ecx + 24]
    mov dword [r13 + r14 + 8], eax                  // size_in_bytes = 24 + data_len
    lea eax, [r14 + 24]
    mov dword [r13 + r14 + rgpf.RgpChunkSqttData.offset], eax // file_offset + 24 (ac_rgp.c:691)
    mov dword [r13 + r14 + rgpf.RgpChunkSqttData.size], ecx
    add r14, 24

    // Copy raw SQTT bytes
    test ecx, ecx
    jz .wf_se_nxt
    lea rdi, [r13 + r14]
    mov rsi, qword [rbx + rgpf.RgpSeTrace.data_ptr]
    mov edx, ecx
    call _rgp_copy_mem
    mov ecx, dword [rbx + rgpf.RgpSeTrace.data_len]
    add r14, rcx

.wf_se_nxt:
    inc r15d
    jmp .wf_se_lp

.wf_spm:
    // ---- 11. SpmDb (type=8, v2.0, ac_rgp.c:795-883) if SPM ring provided ----
    mov rbx, qword [r12 + rgpf.RgpCaptureDesc.spm_ring_ptr]
    test rbx, rbx
    jz .wf_done
    mov ecx, dword [r12 + rgpf.RgpCaptureDesc.spm_ring_len]
    cmp ecx, 64
    jb .wf_done

    mov eax, dword [r12 + rgpf.RgpCaptureDesc.spm_sample_size]
    test eax, eax
    jnz .wf_ss_ok
    mov eax, 32
.wf_ss_ok:
    mov qword [rsp + 40], rax                       // sample_size
    // num_samples = min(ring[0], spm_ring_len - 32) / sample_size
    mov edx, dword [rbx]                            // bytes_written from ring[0]
    sub ecx, 32
    cmp edx, ecx
    jbe .wf_bw_ok
    mov edx, ecx
.wf_bw_ok:
    mov eax, edx
    xor edx, edx
    mov ecx, dword [rsp + 40]
    div ecx                                         // eax = num_samples
    test eax, eax
    jz .wf_done
    mov qword [rsp + 32], rax                       // num_samples

    mov ecx, dword [r12 + rgpf.RgpCaptureDesc.spm_num_counters]
    test ecx, ecx
    jnz .wf_nc_ok
    mov ecx, 1
.wf_nc_ok:
    cmp ecx, 4
    jbe .wf_nc_cap
    mov ecx, 4
.wf_nc_cap:
    mov qword [rsp + 48], rcx                       // num_counters

    // chunk_size = 40 + num_samples*8 + num_counters*20 + num_counters*num_samples*2
    mov rax, qword [rsp + 32]
    shl rax, 3                                      // num_samples * 8
    imul rdx, rcx, 20                               // num_counters * 20
    add rax, rdx
    mov rdx, qword [rsp + 32]
    imul rdx, rcx
    shl rdx, 1                                      // num_counters * num_samples * 2
    add rax, rdx
    add rax, 40                                     // + preamble (40B)
    lea rdx, [r14 + rax]
    cmp rdx, qword [rsp + 16]
    ja .wf_fail

    // Write RgpChunkSpmDb header (40B)
    mov r15, rax                                    // save chunk_size
    lea rdi, [r13 + r14]
    mov esi, 40
    call _rgp_zero_mem
    mov dword [r13 + r14 + 0], rgpf.RGP_CHUNK_SPM_DB
    mov word  [r13 + r14 + 4], 0                    // minor = 0
    mov word  [r13 + r14 + 6], 2                    // major = 2
    mov dword [r13 + r14 + 8], r15d                 // size_in_bytes
    mov dword [r13 + r14 + rgpf.RgpChunkSpmDb.preamble_size], 40
    mov eax, dword [rsp + 32]
    mov dword [r13 + r14 + rgpf.RgpChunkSpmDb.num_timestamps], eax
    mov eax, dword [rsp + 48]
    mov dword [r13 + r14 + rgpf.RgpChunkSpmDb.num_spm_counter_info], eax
    mov dword [r13 + r14 + rgpf.RgpChunkSpmDb.spm_counter_info_size], rgpf.RgpSpmCounterInfo.SIZE
    mov eax, dword [r12 + rgpf.RgpCaptureDesc.spm_sample_interval]
    test eax, eax
    jnz .wf_si_ok
    mov eax, 64
.wf_si_ok:
    mov dword [r13 + r14 + rgpf.RgpChunkSpmDb.sample_interval], eax
    add r14, 40

    // Write timestamps[num_samples] from ring + 32 + s*sample_size
    lea rsi, [rbx + 32]
    mov rcx, qword [rsp + 32]
    mov rdx, qword [rsp + 40]
.wf_ts_lp:
    mov rax, qword [rsi]
    mov qword [r13 + r14], rax
    add r14, 8
    add rsi, rdx
    dec rcx
    jnz .wf_ts_lp

    // Write RgpSpmCounterInfo[num_counters] (ac_rgp.c:851-866)
    // counter_values_offset = num_samples*8 + num_counters*20
    mov r8, qword [rsp + 32]
    shl r8, 3
    imul rax, qword [rsp + 48], 20
    add r8, rax                                     // data_offset
    mov r9, qword [rsp + 32]
    shl r9, 1                                       // counter_values_size = num_samples * 2
    xor ecx, ecx
.wf_ci_lp:
    cmp rcx, qword [rsp + 48]
    jae .wf_cv_start
    mov dword [r13 + r14 + rgpf.RgpSpmCounterInfo.block], rgpf.RGP_SPM_BLOCK_GRBM
    mov dword [r13 + r14 + rgpf.RgpSpmCounterInfo.instance], ecx
    mov dword [r13 + r14 + rgpf.RgpSpmCounterInfo.event_index], gpabi.GRBM_SEL_GUI_ACTIVE
    mov dword [r13 + r14 + rgpf.RgpSpmCounterInfo.data_offset], r8d
    mov dword [r13 + r14 + rgpf.RgpSpmCounterInfo.data_size], 2
    add r8, r9
    add r14, 20
    inc rcx
    jmp .wf_ci_lp

.wf_cv_start:
    // Write counter values u16[num_counters][num_samples] from ring + 32 + s*sample_size + 8 + c*2
    xor ecx, ecx                                    // c = 0
.wf_cv_c:
    cmp rcx, qword [rsp + 48]
    jae .wf_done
    lea rsi, [rbx + 32 + 8 + rcx*2]
    mov r8, qword [rsp + 32]                        // s count
    mov rdx, qword [rsp + 40]                       // sample_size
.wf_cv_s:
    mov ax, word [rsi]
    mov word [r13 + r14], ax
    add r14, 2
    add rsi, rdx
    dec r8
    jnz .wf_cv_s
    inc rcx
    jmp .wf_cv_c

.wf_done:
    mov rax, r14
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.wf_fail:
    mov rax, -1
    add rsp, 64
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
end
end
