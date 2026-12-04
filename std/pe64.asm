// std/pe64.asm — Layer 1: Freestanding PE32+ Parser, Validator, Export/Import Inspector & CheckSum
// Dependencies: Layer 0 (std/abi/pe64.asm) ONLY — zero OS dependencies, 0 bytes emitted on import.
// Portable 4-ABI support: `aapcs64`, `sysv_x64`, `win64_a64`, `win64_x64`.
// Regions: text

import "abi/pe64.asm" as pe

if_arch x86
    bits 64
end

// Caller-owned parsed PE32+ summary (96 bytes, 8-byte aligned)
struct PeInfo, layout=c
    e_lfanew:            u32    // +0
    machine:             u16    // +4
    num_sections:        u16    // +6
    characteristics:     u16    // +8
    subsystem:           u16    // +10
    dll_characteristics: u16    // +12
    _pad0:               u16    // +14
    image_base:          u64    // +16
    entry_rva:           u32    // +24
    size_of_image:       u32    // +28
    size_of_headers:     u32    // +32
    section_align:       u32    // +36
    file_align:          u32    // +40
    checksum:            u32    // +44
    sect_table_off:      u32    // +48  (file offset of ImageSectionHeader[0])
    num_data_dirs:       u32    // +52  (clamped to available bytes & 16)
    export_rva:          u32    // +56
    export_size:         u32    // +60
    import_rva:          u32    // +64
    import_size:         u32    // +68
    except_rva:          u32    // +72
    except_size:         u32    // +76
    reloc_rva:           u32    // +80
    reloc_size:          u32    // +84
    iat_rva:             u32    // +88
    iat_size:            u32    // +92
end
assert PeInfo.SIZE == 96
assert PeInfo.image_base == 16
assert PeInfo.sect_table_off == 48
assert PeInfo.export_rva == 56
assert PeInfo.iat_size == 92

// ============================================================================
// Contracts (4-ABI: aapcs64, sysv_x64, win64_a64, win64_x64)
// ============================================================================

// hydro: function pe_parse(buf: *const u8, len: usize, out: *PeInfo): bool
contract pe_parse
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function pe_rva_to_off(buf: *const u8, len: usize, info: *const PeInfo, rva: u32): i64
contract pe_rva_to_off
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function pe_find_section(buf: *const u8, len: usize, info: *const PeInfo, name: *const u8): i64
contract pe_find_section
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 80
    stack_net 0
end

// hydro: function pe_count_import_dlls(buf: *const u8, len: usize, info: *const PeInfo): u64
contract pe_count_import_dlls
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.lr, flags
    stack_max 192
    stack_net 0
end

// hydro: function pe_find_export(buf: *const u8, len: usize, info: *const PeInfo, sym: *const u8): i64
contract pe_find_export
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, abi.lr, flags
    stack_max 256
    stack_net 0
end

// hydro: function pe_checksum(buf: *const u8, len: usize): u32
contract pe_checksum
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

// ============================================================================
// Implementation Region
// ============================================================================
region text, align=16

// pe_parse(arg0=buf, arg1=len, arg2=out: PeInfo*) -> ret0=1 if valid PE32+, 0 otherwise
align 16
pe_parse:
    frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5 align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, flen @ abi.s1, out @ abi.s2
            let opt @ abi.s3, opt_sz @ abi.s4, ndirs @ abi.s5

            buf = a0
            flen = a1
            out = a2

            if buf == 0 then
                goto .pp_fail
            end
            if out == 0 then
                goto .pp_fail
            end
            if flen <u 64 then
                goto .pp_fail
            end

            // Zero PeInfo (96 bytes = 12 qwords)
            t0 = 0
            t1 = 0
            while t0 <u PeInfo.SIZE do
                mem64[out + t0] = t1
                t0 += 8
            end

            // Check DOS "MZ" signature
            t0 = mem16[buf]
            t1 = pe.IMAGE_DOS_SIGNATURE
            if t0 ~= t1 then
                goto .pp_fail
            end

            // Read & bounds-check e_lfanew (need 4B sig + 20B COFF = 24B)
            t0 = mem32[buf + pe.ImageDosHeader.e_lfanew]
            if t0 <u 64 then
                goto .pp_fail
            end
            t1 = flen
            t1 -= 24
            if t0 >u t1 then
                goto .pp_fail
            end
            mem32[out + PeInfo.e_lfanew] = t0

            // Check "PE\0\0" signature
            a0 = buf
            a0 += t0
            t1 = mem32[a0]
            a1 = pe.IMAGE_NT_SIGNATURE
            if t1 ~= a1 then
                goto .pp_fail
            end

            // COFF FileHeader at a0 + 4
            a1 = a0
            a1 += 4
            t1 = mem16[a1 + pe.ImageFileHeader.machine]
            mem16[out + PeInfo.machine] = t1
            a2 = mem16[a1 + pe.ImageFileHeader.num_sections]
            mem16[out + PeInfo.num_sections] = a2
            opt_sz = mem16[a1 + pe.ImageFileHeader.size_opt_header]
            t1 = mem16[a1 + pe.ImageFileHeader.characteristics]
            mem16[out + PeInfo.characteristics] = t1

            // OptionalHeader64 starts at opt = e_lfanew + 24; need at least 112B (fixed PE32+ fields)
            if opt_sz <u 112 then
                goto .pp_fail
            end
            opt = t0
            opt += 24
            if opt >u flen then
                goto .pp_fail
            end
            t1 = flen
            t1 -= opt
            if opt_sz >u t1 then
                goto .pp_fail
            end

            // Section table offset = opt + opt_sz; bounds-check num_sections * 40
            // Note: a2 * 40 = (a2 << 5) + (a2 << 3)
            a3 = opt
            a3 += opt_sz
            t1 = a2
            t1 <<= 5
            t0 = a2
            t0 <<= 3
            t1 += t0
            if a3 >u flen then
                goto .pp_fail
            end
            a0 = 0xFFFFFFFF
            if a3 >u a0 then
                goto .pp_fail
            end
            a0 = flen
            a0 -= a3
            if t1 >u a0 then
                goto .pp_fail
            end
            mem32[out + PeInfo.sect_table_off] = a3

            // Validate PE32+ optional magic == 0x020B
            a0 = buf
            a0 += opt
            t0 = mem16[a0 + pe.ImageOptionalHeader64.magic]
            t1 = pe.IMAGE_NT_OPTIONAL_PE32P
            if t0 ~= t1 then
                goto .pp_fail
            end

            // Alignments must be non-zero
            t0 = mem32[a0 + pe.ImageOptionalHeader64.section_alignment]
            t1 = mem32[a0 + pe.ImageOptionalHeader64.file_alignment]
            if t0 == 0 then
                goto .pp_fail
            end
            if t1 == 0 then
                goto .pp_fail
            end
            mem32[out + PeInfo.section_align] = t0
            mem32[out + PeInfo.file_align] = t1

            // Extract optional header fields
            t0 = mem64[a0 + pe.ImageOptionalHeader64.image_base]
            mem64[out + PeInfo.image_base] = t0
            t0 = mem32[a0 + pe.ImageOptionalHeader64.addr_of_entry_point]
            mem32[out + PeInfo.entry_rva] = t0
            t0 = mem32[a0 + pe.ImageOptionalHeader64.size_of_image]
            mem32[out + PeInfo.size_of_image] = t0
            t0 = mem32[a0 + pe.ImageOptionalHeader64.size_of_headers]
            mem32[out + PeInfo.size_of_headers] = t0
            t0 = mem32[a0 + pe.ImageOptionalHeader64.checksum]
            mem32[out + PeInfo.checksum] = t0
            t0 = mem16[a0 + pe.ImageOptionalHeader64.subsystem]
            mem16[out + PeInfo.subsystem] = t0
            t0 = mem16[a0 + pe.ImageOptionalHeader64.dll_characteristics]
            mem16[out + PeInfo.dll_characteristics] = t0

            // Clamp num_rva_and_sizes to min(declared, (opt_sz - 112) / 8, 16)
            ndirs = mem32[a0 + pe.ImageOptionalHeader64.num_rva_and_sizes]
            t0 = opt_sz
            t0 -= 112
            t0 >>= 3
            if ndirs >u t0 then
                ndirs = t0
            end
            if ndirs >u 16 then
                ndirs = 16
            end
            mem32[out + PeInfo.num_data_dirs] = ndirs

            // Data directories start at a0 + 112
            a1 = a0
            a1 += pe.ImageOptionalHeader64.data_dirs
            if ndirs >u pe.IMAGE_DIR_EXPORT then
                t0 = mem32[a1 + pe.IMAGE_DIR_EXPORT * 8]
                t1 = mem32[a1 + pe.IMAGE_DIR_EXPORT * 8 + 4]
                mem32[out + PeInfo.export_rva] = t0
                mem32[out + PeInfo.export_size] = t1
            end
            if ndirs >u pe.IMAGE_DIR_IMPORT then
                t0 = mem32[a1 + pe.IMAGE_DIR_IMPORT * 8]
                t1 = mem32[a1 + pe.IMAGE_DIR_IMPORT * 8 + 4]
                mem32[out + PeInfo.import_rva] = t0
                mem32[out + PeInfo.import_size] = t1
            end
            if ndirs >u pe.IMAGE_DIR_EXCEPTION then
                t0 = mem32[a1 + pe.IMAGE_DIR_EXCEPTION * 8]
                t1 = mem32[a1 + pe.IMAGE_DIR_EXCEPTION * 8 + 4]
                mem32[out + PeInfo.except_rva] = t0
                mem32[out + PeInfo.except_size] = t1
            end
            if ndirs >u pe.IMAGE_DIR_BASERELOC then
                t0 = mem32[a1 + pe.IMAGE_DIR_BASERELOC * 8]
                t1 = mem32[a1 + pe.IMAGE_DIR_BASERELOC * 8 + 4]
                mem32[out + PeInfo.reloc_rva] = t0
                mem32[out + PeInfo.reloc_size] = t1
            end
            if ndirs >u pe.IMAGE_DIR_IAT then
                t0 = mem32[a1 + pe.IMAGE_DIR_IAT * 8]
                t1 = mem32[a1 + pe.IMAGE_DIR_IAT * 8 + 4]
                mem32[out + PeInfo.iat_rva] = t0
                mem32[out + PeInfo.iat_size] = t1
            end

            rv = 1
            goto .pp_done
        .pp_fail:
            rv = 0
        .pp_done:
        end
    end
    ret

// pe_rva_to_off(arg0=buf, arg1=len, arg2=info: PeInfo*, arg3=rva_u32) -> ret0=file_off >= 0 or -1
// Rejects unmapped RVAs and zero-fill BSS tails (delta >= raw_size or offset >= len).
align 16
pe_rva_to_off:
    frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5 align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, flen @ abi.s1, info @ abi.s2, rva @ abi.s3
            let sh @ abi.s4, cnt @ abi.s5

            buf = a0
            flen = a1
            info = a2
            // Zero-extend 32-bit RVA argument cleanly
            rva = a3
            t0 = 0xFFFFFFFF
            rva &= t0

            if buf == 0 then
                goto .pr_fail
            end
            if info == 0 then
                goto .pr_fail
            end

            // Headers map 1:1 when rva < size_of_headers && rva < len
            t0 = mem32[info + PeInfo.size_of_headers]
            if rva <u t0 then
                if rva <u flen then
                    rv = rva
                    goto .pr_done
                end
            end

            cnt = mem16[info + PeInfo.num_sections]
            t0 = mem32[info + PeInfo.sect_table_off]
            if t0 >u flen then
                goto .pr_fail
            end
            a0 = cnt
            a0 <<= 5
            a1 = cnt
            a1 <<= 3
            a0 += a1
            t1 = flen
            t1 -= t0
            if a0 >u t1 then
                goto .pr_fail
            end
            sh = buf
            sh += t0

            while cnt ~= 0 do
                a0 = mem32[sh + pe.ImageSectionHeader.virtual_addr]
                if rva >=u a0 then
                    a1 = rva
                    a1 -= a0
                    t0 = mem32[sh + pe.ImageSectionHeader.raw_size]
                    t1 = mem32[sh + pe.ImageSectionHeader.virtual_size]
                    if t1 ~= 0 then
                        if t1 <u t0 then
                            t0 = t1
                        end
                    end
                    if a1 <u t0 then
                        a2 = mem32[sh + pe.ImageSectionHeader.raw_ptr]
                        a2 += a1
                        if a2 <u flen then
                            rv = a2
                            goto .pr_done
                        end
                    end
                end
                sh += pe.ImageSectionHeader.SIZE
                cnt -= 1
            end
        .pr_fail:
            rv = -1
        .pr_done:
        end
    end
    ret

// pe_find_section(arg0=buf, arg1=len, arg2=info: PeInfo*, arg3=name8_cstr) -> ret0=section_idx >= 0 or -1
align 16
pe_find_section:
    frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5 align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, info @ abi.s1, target @ abi.s2
            let sh @ abi.s3, idx @ abi.s4, cnt @ abi.s5

            buf = a0
            info = a2
            target = a3

            if buf == 0 then
                goto .pfs_fail
            end
            if info == 0 then
                goto .pfs_fail
            end
            if target == 0 then
                goto .pfs_fail
            end

            cnt = mem16[info + PeInfo.num_sections]
            t0 = mem32[info + PeInfo.sect_table_off]
            if t0 >u a1 then
                goto .pfs_fail
            end
            a0 = cnt
            a0 <<= 5
            t1 = cnt
            t1 <<= 3
            a0 += t1
            t1 = a1
            t1 -= t0
            if a0 >u t1 then
                goto .pfs_fail
            end
            sh = buf
            sh += t0
            idx = 0

            while idx <u cnt do
                a0 = 0
                a1 = 1
                while a0 <u 8 do
                    t0 = mem8[sh + a0]
                    t1 = mem8[target + a0]
                    if t0 ~= t1 then
                        a1 = 0
                        break
                    end
                    if t1 == 0 then
                        break
                    end
                    a0 += 1
                end
                if a1 ~= 0 then
                    if a0 == 8 then
                        t1 = mem8[target + 8]
                        if t1 == 0 then
                            rv = idx
                            goto .pfs_done
                        end
                    else
                        rv = idx
                        goto .pfs_done
                    end
                end
                sh += pe.ImageSectionHeader.SIZE
                idx += 1
            end
        .pfs_fail:
            rv = -1
        .pfs_done:
        end
    end
    ret

// pe_count_import_dlls(arg0=buf, arg1=len, arg2=info: PeInfo*) -> ret0=count of IDT descriptors
align 16
pe_count_import_dlls:
    frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, outargs abi.SHADOW_SIZE align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, flen @ abi.s1, info @ abi.s2
            let cur @ abi.s3, lim @ abi.s4, cnt @ abi.s5

            buf = a0
            flen = a1
            info = a2
            cnt = 0

            if buf == 0 then
                goto .pci_done
            end
            if info == 0 then
                goto .pci_done
            end

            t0 = mem32[info + PeInfo.import_rva]
            t1 = mem32[info + PeInfo.import_size]
            if t0 == 0 then
                goto .pci_done
            end
            if t1 <u pe.ImageImportDescriptor.SIZE then
                goto .pci_done
            end

            a0 = buf
            a1 = flen
            a2 = info
            a3 = t0
            invoke pe_rva_to_off
            if rv <s 0 then
                goto .pci_done
            end

            cur = rv
            t1 = mem32[info + PeInfo.import_size]
            lim = cur
            lim += t1
            if lim >u flen then
                lim = flen
            end

            while cur <u lim do
                t0 = lim
                t0 -= cur
                if t0 <u pe.ImageImportDescriptor.SIZE then
                    break
                end
                a0 = buf
                a0 += cur
                t0 = mem32[a0 + pe.ImageImportDescriptor.name_rva]
                t1 = mem32[a0 + pe.ImageImportDescriptor.first_thunk]
                if t0 == 0 then
                    if t1 == 0 then
                        break
                    end
                end
                cnt += 1
                cur += pe.ImageImportDescriptor.SIZE
            end

        .pci_done:
            rv = cnt
        end
    end
    ret

// pe_find_export(arg0=buf, arg1=len, arg2=info: PeInfo*, arg3=sym_cstr) -> ret0=fn_rva >= 0, -1=not found, -2=forwarder
align 16
pe_find_export:
    frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, abi.s5, outargs abi.SHADOW_SIZE align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, flen @ abi.s1, info @ abi.s2, sym @ abi.s3
            let idx @ abi.s4, ed_off @ abi.s5

            buf = a0
            flen = a1
            info = a2
            sym = a3
            rv = -1

            if buf == 0 then
                goto .pfe_done
            end
            if info == 0 then
                goto .pfe_done
            end
            if sym == 0 then
                goto .pfe_done
            end

            t0 = mem32[info + PeInfo.export_rva]
            t1 = mem32[info + PeInfo.export_size]
            if t0 == 0 then
                goto .pfe_done
            end
            if t1 <u pe.ImageExportDirectory.SIZE then
                goto .pfe_done
            end

            // Locate ImageExportDirectory
            a0 = buf
            a1 = flen
            a2 = info
            a3 = t0
            invoke pe_rva_to_off
            if rv <s 0 then
                rv = -1
                goto .pfe_done
            end
            t0 = flen
            t0 -= rv
            if t0 <u pe.ImageExportDirectory.SIZE then
                rv = -1
                goto .pfe_done
            end
            ed_off = rv

            // Validate num_names > 0
            a0 = buf
            a0 += ed_off
            t0 = mem32[a0 + pe.ImageExportDirectory.num_names]
            if t0 == 0 then
                rv = -1
                goto .pfe_done
            end

            idx = 0
            repeat
                // Reload num_names & check loop bound
                a0 = buf
                a0 += ed_off
                t1 = mem32[a0 + pe.ImageExportDirectory.num_names]
                if idx >=u t1 then
                    rv = -1
                    goto .pfe_done
                end

                // Resolve ENPT base and read enpt[idx]
                a3 = mem32[a0 + pe.ImageExportDirectory.addr_of_names]
                a0 = buf
                a1 = flen
                a2 = info
                invoke pe_rva_to_off
                if rv <s 0 then
                    rv = -1
                    goto .pfe_done
                end
                t0 = idx
                t0 <<= 2
                t0 += rv
                t1 = flen
                t1 -= 4
                if t0 >u t1 then
                    rv = -1
                    goto .pfe_done
                end

                // Resolve name string RVA -> file offset
                a3 = mem32[buf + t0]
                a0 = buf
                a1 = flen
                a2 = info
                invoke pe_rva_to_off
                if rv >=s 0 then
                    a3 = rv
                    a1 = 0
                    a2 = 1
                    repeat
                        if a3 >=u flen then
                            a2 = 0
                            break
                        end
                        t0 = mem8[buf + a3]
                        t1 = mem8[sym + a1]
                        if t0 ~= t1 then
                            a2 = 0
                            break
                        end
                        if t1 == 0 then
                            break
                        end
                        a3 += 1
                        a1 += 1
                    until a3 == 0

                    if a2 ~= 0 then
                        // Found name at `idx`! Resolve EOT -> ord_idx = u16[eot + idx*2]
                        a0 = buf
                        a0 += ed_off
                        a3 = mem32[a0 + pe.ImageExportDirectory.addr_of_name_ordinals]
                        a0 = buf
                        a1 = flen
                        a2 = info
                        invoke pe_rva_to_off
                        if rv <s 0 then
                            rv = -1
                            goto .pfe_done
                        end
                        t0 = idx
                        t0 <<= 1
                        t0 += rv
                        t1 = flen
                        t1 -= 2
                        if t0 >u t1 then
                            rv = -1
                            goto .pfe_done
                        end
                        idx = mem16[buf + t0]               // reuse idx = ord_idx

                        // Check ord_idx < num_functions & resolve EAT
                        a0 = buf
                        a0 += ed_off
                        t1 = mem32[a0 + pe.ImageExportDirectory.num_functions]
                        if idx >=u t1 then
                            rv = -1
                            goto .pfe_done
                        end
                        a3 = mem32[a0 + pe.ImageExportDirectory.addr_of_functions]
                        a0 = buf
                        a1 = flen
                        a2 = info
                        invoke pe_rva_to_off
                        if rv <s 0 then
                            rv = -1
                            goto .pfe_done
                        end
                        t0 = idx
                        t0 <<= 2
                        t0 += rv
                        t1 = flen
                        t1 -= 4
                        if t0 >u t1 then
                            rv = -1
                            goto .pfe_done
                        end
                        rv = mem32[buf + t0]                // fn_rva
                        if rv == 0 then
                            rv = -1                         // unused EAT slot
                            goto .pfe_done
                        end
                        // Forwarder check: fn_rva inside [export_rva, export_rva + export_size)
                        t0 = mem32[info + PeInfo.export_rva]
                        t1 = mem32[info + PeInfo.export_size]
                        if rv >=u t0 then
                            a3 = rv
                            a3 -= t0
                            if a3 <u t1 then
                                rv = -2
                            end
                        end
                        goto .pfe_done
                    end
                end

                idx += 1
            until idx == 0

            rv = -1
        .pfe_done:
        end
    end
    ret

// pe_checksum(arg0=buf, arg1=len) -> ret0=32-bit Windows PE CheckSum (matches CheckSumMappedFile)
align 16
pe_checksum:
    frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4 align 16
        do native
            let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
            let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
            let buf @ abi.s0, flen @ abi.s1, ck_off @ abi.s2, acc @ abi.s3, pos @ abi.s4

            buf = a0
            flen = a1
            rv = 0
            if buf == 0 then
                goto .pck_done
            end
            if flen == 0 then
                goto .pck_done
            end

            // Locate optional-header checksum field offset (e_lfanew + 24 + 64) if valid PE32+
            ck_off = -1
            if flen >=u 64 then
                t0 = mem16[buf]
                t1 = pe.IMAGE_DOS_SIGNATURE
                if t0 == t1 then
                    t0 = mem32[buf + pe.ImageDosHeader.e_lfanew]
                    if t0 >=u 64 then
                        t1 = t0
                        t1 += 92
                        if t1 <=u flen then
                            a0 = buf
                            a0 += t0
                            a1 = mem32[a0]
                            a2 = pe.IMAGE_NT_SIGNATURE
                            if a1 == a2 then
                                a2 = mem16[a0 + 24]
                                a1 = pe.IMAGE_NT_OPTIONAL_PE32P
                                if a2 == a1 then
                                    ck_off = t0
                                    ck_off += 88
                                end
                            end
                        end
                    end
                end
            end

            // Sum 16-bit LE words, skipping [ck_off, ck_off+4), folding carries into 16 bits
            acc = 0
            pos = 0
            a3 = flen
            t0 = -2
            a3 &= t0
            a2 = 0xFFFF
            while pos <u a3 do
                a0 = 0
                if pos == ck_off then
                    a0 = 1
                else
                    t0 = ck_off
                    t0 += 2
                    if pos == t0 then
                        a0 = 1
                    end
                end
                if a0 == 0 then
                    t0 = mem16[buf + pos]
                    acc += t0
                    t1 = acc
                    t1 >>= 16
                    acc &= a2
                    acc += t1
                end
                pos += 2
            end

            // Trailing odd byte (zero-extended)
            if pos <u flen then
                t0 = mem8[buf + pos]
                acc += t0
                t1 = acc
                t1 >>= 16
                acc &= a2
                acc += t1
            end

            // Final 16-bit fold + 32-bit file length
            t1 = acc
            t1 >>= 16
            acc &= a2
            acc += t1
            t1 = acc
            t1 >>= 16
            acc &= a2
            acc += t1

            acc += flen
            t0 = 0xFFFFFFFF
            acc &= t0
            rv = acc
        .pck_done:
        end
    end
    ret

end
