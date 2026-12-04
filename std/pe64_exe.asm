// Kyogre Standard Library — Layer 1: Reusable PE32+ Executable, DLL, Relocation & Unwind Templates
// Emits 0 bytes on import. Instantiate `headers(...)` / `dll_headers(...)` explicitly at file offset 0.
// Compile-time byte templates: no allocator, linker, or implicit emission.
// Uses identity layout (RVA == FileOffset across sections aligned to 0x1000) so flat Kyogre labels
// work directly in RIP-relative / ADRP / IAT / IDT / Export / Reloc / PDATA references.

import "abi/pe64.asm" as pe

// Parameterized, deterministic 3-section (.text/.rdata/.data) PE32+ EXE header.
// Backwards-compatible with all existing callers; optional export/exception/reloc directories
// and dll_chars may be supplied via named arguments.
region headers(machine, entry, text_start, text_end, rdata_start, rdata_end, data_start, data_vsize, import_rva, import_size, iat_rva, iat_size, image_base=pe.PE_IMAGE_BASE, subsystem=pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, file_align=pe.PE_FILE_ALIGN, stack_reserve=0x200000, stack_commit=0x4000, heap_reserve=0x100000, heap_commit=0x1000, data_raw_size=file_align, characteristics=pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE, export_rva=0, export_size=0, except_rva=0, except_size=0, reloc_rva=0, reloc_size=0, dll_chars=pe.PE_DLLCHAR_DEFAULT)

dos_hdr:
    word pe.IMAGE_DOS_SIGNATURE
    fill 58, 0
    dword pe_hdr
pe_hdr:
    dword pe.IMAGE_NT_SIGNATURE
    word machine, 3
    dword 0, 0, 0
    word pe.IMAGE_OPT_HDR64_SIZE
    word characteristics
opt_hdr:
    word pe.IMAGE_NT_OPTIONAL_PE32P
    byte 14, 0
    dword text_end - text_start, rdata_end - rdata_start, data_vsize
    dword entry, text_start
    qword image_base
    dword 0x1000, file_align
    word 6, 0, 0, 0, 6, 0
    dword 0, data_start + data_vsize, 0x1000, 0
    word subsystem, dll_chars
    qword stack_reserve, stack_commit, heap_reserve, heap_commit
    dword 0, 16
    dword export_rva, export_size
    dword import_rva, import_size
    dword 0, 0
    dword except_rva, except_size
    dword 0, 0
    dword reloc_rva, reloc_size
    fill 6 * 8, 0
    dword iat_rva, iat_size
    fill 3 * 8, 0
    byte ".text", 0, 0, 0
    dword text_end - text_start, text_start, text_end - text_start, text_start, 0, 0
    word 0, 0
    dword pe.SCN_TEXT
    byte ".rdata", 0, 0
    dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
    word 0, 0
    dword pe.SCN_RDATA
    byte ".data", 0, 0, 0
    dword data_vsize, data_start, data_raw_size, data_start, 0, 0
    word 0, 0
    dword pe.SCN_DATA
padto 0x1000

end

// Parameterized 4-section (.text/.rdata/.data/.reloc) PE32+ header for ASLR EXEs and DLLs.
// Note: data_start..data_end must be 0x1000-aligned so .reloc starts on a page boundary,
// and reloc_vsize is the section-aligned virtual size (typically 0x1000) while reloc_dir_size
// is the exact used byte length of base relocation blocks (excluding file padding).
region headers_4sec(entry, text_start, text_end, rdata_start, rdata_end, data_start, data_end, reloc_start, reloc_raw_size, reloc_vsize, reloc_dir_size, import_rva=0, import_size=0, iat_rva=0, iat_size=0, export_rva=0, export_size=0, except_rva=0, except_size=0, machine=pe.PE_HOST_MACHINE, image_base=pe.PE_IMAGE_BASE, subsystem=pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, file_align=pe.PE_FILE_ALIGN, stack_reserve=0x200000, stack_commit=0x4000, heap_reserve=0x100000, heap_commit=0x1000, characteristics=pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE, dll_chars=pe.PE_DLLCHAR_DEFAULT)

dos_hdr_4sec:
    word pe.IMAGE_DOS_SIGNATURE
    fill 58, 0
    dword pe_hdr_4sec
pe_hdr_4sec:
    dword pe.IMAGE_NT_SIGNATURE
    word machine, 4
    dword 0, 0, 0
    word pe.IMAGE_OPT_HDR64_SIZE
    word characteristics
opt_hdr_4sec:
    word pe.IMAGE_NT_OPTIONAL_PE32P
    byte 14, 0
    dword text_end - text_start, (rdata_end - rdata_start) + (data_end - data_start) + reloc_raw_size, 0
    dword entry, text_start
    qword image_base
    dword 0x1000, file_align
    word 6, 0, 0, 0, 6, 0
    dword 0, reloc_start + reloc_vsize, 0x1000, 0
    word subsystem, dll_chars
    qword stack_reserve, stack_commit, heap_reserve, heap_commit
    dword 0, 16
    dword export_rva, export_size
    dword import_rva, import_size
    dword 0, 0
    dword except_rva, except_size
    dword 0, 0
    dword reloc_start, reloc_dir_size
    fill 6 * 8, 0
    dword iat_rva, iat_size
    fill 3 * 8, 0
    byte ".text", 0, 0, 0
    dword text_end - text_start, text_start, text_end - text_start, text_start, 0, 0
    word 0, 0
    dword pe.SCN_TEXT
    byte ".rdata", 0, 0
    dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
    word 0, 0
    dword pe.SCN_RDATA
    byte ".data", 0, 0, 0
    dword data_end - data_start, data_start, data_end - data_start, data_start, 0, 0
    word 0, 0
    dword pe.SCN_DATA
    byte ".reloc", 0, 0
    dword reloc_vsize, reloc_start, reloc_raw_size, reloc_start, 0, 0
    word 0, 0
    dword pe.SCN_RELOC
padto 0x1000

end

// Parameterized 4-section PE32+ DLL header (.text/.rdata/.data/.reloc).
// Sets IMAGE_FILE_DLL and defaults image_base to PE_DLL_BASE (0x180000000).
// Pass entry=0 if no DllMain is needed, or entry=dll_main (must return 1 on DLL_PROCESS_ATTACH).
region dll_headers(entry, text_start, text_end, rdata_start, rdata_end, data_start, data_end, reloc_start, reloc_raw_size, reloc_vsize, reloc_dir_size, export_rva=0, export_size=0, import_rva=0, import_size=0, iat_rva=0, iat_size=0, except_rva=0, except_size=0, machine=pe.PE_HOST_MACHINE, image_base=pe.PE_DLL_BASE, subsystem=pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, file_align=pe.PE_FILE_ALIGN, dll_chars=pe.PE_DLLCHAR_DEFAULT)

dos_hdr_dll:
    word pe.IMAGE_DOS_SIGNATURE
    fill 58, 0
    dword pe_hdr_dll
pe_hdr_dll:
    dword pe.IMAGE_NT_SIGNATURE
    word machine, 4
    dword 0, 0, 0
    word pe.IMAGE_OPT_HDR64_SIZE
    word pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE | pe.IMAGE_FILE_DLL
opt_hdr_dll:
    word pe.IMAGE_NT_OPTIONAL_PE32P
    byte 14, 0
    dword text_end - text_start, (rdata_end - rdata_start) + (data_end - data_start) + reloc_raw_size, 0
    dword entry, text_start
    qword image_base
    dword 0x1000, file_align
    word 6, 0, 0, 0, 6, 0
    dword 0, reloc_start + reloc_vsize, 0x1000, 0
    word subsystem, dll_chars
    qword 0x100000, 0x1000, 0x100000, 0x1000
    dword 0, 16
    dword export_rva, export_size
    dword import_rva, import_size
    dword 0, 0
    dword except_rva, except_size
    dword 0, 0
    dword reloc_start, reloc_dir_size
    fill 6 * 8, 0
    dword iat_rva, iat_size
    fill 3 * 8, 0
    byte ".text", 0, 0, 0
    dword text_end - text_start, text_start, text_end - text_start, text_start, 0, 0
    word 0, 0
    dword pe.SCN_TEXT
    byte ".rdata", 0, 0
    dword rdata_end - rdata_start, rdata_start, rdata_end - rdata_start, rdata_start, 0, 0
    word 0, 0
    dword pe.SCN_RDATA
    byte ".data", 0, 0, 0
    dword data_end - data_start, data_start, data_end - data_start, data_start, 0, 0
    word 0, 0
    dword pe.SCN_DATA
    byte ".reloc", 0, 0
    dword reloc_vsize, reloc_start, reloc_raw_size, reloc_start, 0, 0
    word 0, 0
    dword pe.SCN_RELOC
padto 0x1000

end

// ---- Base Relocation Helpers (.reloc) ----

// 12-byte base relocation block containing one DIR64 fixup + one ABSOLUTE pad.
// Target qword at (page_rva + off_in_page) must initially hold (image_base + target_rva).
region reloc_block_dir64(page_rva, off_in_page)
    dword page_rva
    dword 12
    word (pe.IMAGE_REL_BASED_DIR64 << 12) | (off_in_page & 0x0FFF)
    word 0
end

// 12-byte minimal base relocation block with two ABSOLUTE no-ops (for 100% PIC DLLs).
region reloc_block_empty(page_rva)
    dword page_rva
    dword 12
    word 0
    word 0
end

// ---- Export Directory Helper (.edata inside .rdata) ----
// Emits a 40-byte IMAGE_EXPORT_DIRECTORY header pointing to caller-emitted EAT/ENPT/EOT/Name RVAs.
region export_directory(dll_name_rva, num_funcs, num_names, eat_rva, enpt_rva, eot_rva, ord_base=1)
    dword 0, 0
    word 0, 0
    dword dll_name_rva
    dword ord_base
    dword num_funcs
    dword num_names
    dword eat_rva
    dword enpt_rva
    dword eot_rva
end

// ---- Unwind / Exception Directory Helpers (.pdata / .xdata) ----

// AMD64 12-byte RUNTIME_FUNCTION entry
region pdata_amd64(begin_rva, end_rva, unwind_info_rva)
    dword begin_rva, end_rva, unwind_info_rva
end

// AMD64 4-byte UNWIND_INFO for a frameless leaf / simple function (ver=1, flags=0, prolog=0, codes=0)
region xdata_amd64_leaf
    byte 0x01, 0x00, 0x00, 0x00
end

// AMD64 8-byte UNWIND_INFO for `sub rsp, alloc_bytes` where alloc_bytes in {8, 16, ..., 128}
// prolog_size = byte length of `sub rsp, imm8` (4 bytes for imm8 <= 127, 7 bytes for imm32)
region xdata_amd64_alloc_small(prolog_size, alloc_bytes)
    byte 0x01, prolog_size, 1, 0
    byte prolog_size, (((alloc_bytes >> 3) - 1) << 4) | 2
    word 0
end

// ARM64 8-byte packed IMAGE_ARM64_RUNTIME_FUNCTION_ENTRY (Flag=1, single prolog/epilog)
// func_len_bytes: byte length of function (must be multiple of 4, <= 8188)
// frame_bytes:    total stack frame in bytes (must be multiple of 16, <= 8176)
// cr_mode:        0 = unchained/no LR, 1 = unchained w/ LR, 3 = chained (stp x29, x30 + mov x29, sp)
// reg_i:          count of saved X19..X28 (0..10)
// reg_f_enc:      raw 3-bit RegF field per Microsoft ARM64 unwind spec (0 = none; 1..7 = reg_f_enc + 1 regs D8..D15)
region pdata_arm64_packed(begin_rva, func_len_bytes, frame_bytes=0, cr_mode=0, reg_i=0, reg_f_enc=0)
    dword begin_rva
    dword 1 | ((func_len_bytes & 0x1FFC)) | ((reg_f_enc & 7) << 13) | ((reg_i & 15) << 16) | ((cr_mode & 3) << 21) | (((frame_bytes >> 4) & 0x1FF) << 23)
end
