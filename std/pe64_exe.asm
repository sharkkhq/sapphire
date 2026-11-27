// Kyogre Standard Library — Layer 1: Reusable PE32+ executable headers
// Emits 0 bytes on import. Instantiate `headers(...)` explicitly at file offset 0.
// This is a compile-time byte template: no allocator, linker, or implicit emission.

import "abi/pe64.asm" as pe

// Parameterized, deterministic header for one text/rdata/data PE32+ image.
region headers(machine, entry, text_start, text_end, rdata_start, rdata_end, data_start, data_vsize, import_rva, import_size, iat_rva, iat_size, image_base=pe.PE_IMAGE_BASE, subsystem=pe.IMAGE_SUBSYSTEM_WINDOWS_CUI, file_align=pe.PE_FILE_ALIGN, stack_reserve=0x200000, stack_commit=0x4000, heap_reserve=0x100000, heap_commit=0x1000, data_raw_size=file_align, characteristics=pe.IMAGE_FILE_EXECUTABLE_IMAGE | pe.IMAGE_FILE_LARGE_ADDRESS_AWARE)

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
    word subsystem, 0x8160
    qword stack_reserve, stack_commit, heap_reserve, heap_commit
    dword 0, 16
    dword 0, 0, import_rva, import_size
    fill 10 * 8, 0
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
