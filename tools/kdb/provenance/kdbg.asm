// tools/kdb/provenance/kdbg.asm — Native x86-64 KDBG v1 Sidecar Reader Library
// Pure freestanding Kyogre assembly. Zero OS calls, caller-owned buffers.
// Matches docs/kdb/kdbg-format.md byte-for-byte.

if_arch x86_64
else
    assert 0
end

bits 64

// ---- Format Constants ----
KDBG_MAGIC      = 0x4742444B
KDBG_VERSION    = 1
KDBG_HDR_SIZE   = 80
KDBG_DIR_SIZE   = 32
KDBG_NONE       = 0xFFFFFFFF

// Error codes
KDBG_OK            = 0
KDBG_ERR_TRUNC     = 1
KDBG_ERR_MAGIC     = 2
KDBG_ERR_DIR       = 3
KDBG_ERR_REQUIRED  = 4
KDBG_ERR_STRINGS   = 5
KDBG_ERR_EXPANSION = 6
KDBG_ERR_RANGES    = 7

// Table kind IDs
KDBG_TBL_STRINGS      = 1
KDBG_TBL_FILES        = 2
KDBG_TBL_REGIONS      = 3
KDBG_TBL_EXPANSIONS   = 4
KDBG_TBL_RANGES       = 5
KDBG_TBL_RESERVATIONS = 6
KDBG_TBL_SYMBOLS      = 7
KDBG_TBL_CONTRACTS    = 8
KDBG_TBL_FRAMES       = 9
KDBG_TBL_SECTIONS     = 10

// Fixed entry sizes
KDBG_FILE_SZ     = 48
KDBG_REGION_SZ   = 40
KDBG_EXP_SZ      = 32
KDBG_RANGE_SZ    = 56
KDBG_RESV_SZ     = 48
KDBG_SYM_SZ      = 56
KDBG_CONTRACT_SZ = 96
KDBG_FRAME_SZ    = 48
KDBG_SECTION_SZ  = 48

// Header offsets
HDR_MAGIC      = 0x00
HDR_VERSION    = 0x04
HDR_SIZE_F     = 0x06
HDR_FLAGS      = 0x08
HDR_TBL_CNT    = 0x0C
HDR_ARCH       = 0x10
HDR_BITS       = 0x11
HDR_ABI        = 0x12
HDR_OUT_FMT    = 0x13
HDR_RESERVED0  = 0x14
HDR_IMAGE_ORG  = 0x18
HDR_IMAGE_SIZE = 0x20
HDR_TOTAL_SIZE = 0x28
HDR_IMAGE_HASH = 0x30

// DirEntry offsets
DIR_KIND       = 0x00
DIR_FLAGS      = 0x04
DIR_OFFSET     = 0x08
DIR_SIZE       = 0x10
DIR_COUNT      = 0x18
DIR_ENTRY_SIZE = 0x1C

// File offsets (48 bytes)
FILE_PATH_STR  = 0x00
FILE_NORM_STR  = 0x04
FILE_MOD_STR   = 0x08
FILE_SRC_SIZE  = 0x0C
FILE_HASH      = 0x10

// Range offsets (56 bytes)
RNG_ADDR       = 0x00
RNG_FOFF       = 0x08
RNG_SIZE       = 0x10
RNG_SEC_ID     = 0x14
RNG_FILE_ID    = 0x18
RNG_LINE       = 0x1C
RNG_COL        = 0x20
RNG_END_COL    = 0x22
RNG_MOD_ID     = 0x24
RNG_REG_ID     = 0x28
RNG_EXP_ID     = 0x2C
RNG_SCOPE_SYM  = 0x30
RNG_STMT_KIND  = 0x34
RNG_ISA_BITS   = 0x35
RNG_FLAGS      = 0x36

// Expansion offsets (32 bytes)
EXP_PARENT     = 0x00
EXP_KIND       = 0x04
EXP_COL        = 0x06
EXP_FILE_ID    = 0x08
EXP_LINE       = 0x0C
EXP_NAME_STR   = 0x10
EXP_END_COL    = 0x14
EXP_FLAGS      = 0x16
EXP_DETAIL     = 0x18

// Symbol offsets (56 bytes)
SYM_ADDR       = 0x00
SYM_SIZE       = 0x08
SYM_NAME_STR   = 0x10
SYM_QUAL_STR   = 0x14
SYM_MOD_ID     = 0x18
SYM_REG_ID     = 0x1C
SYM_SEC_ID     = 0x20
SYM_FILE_ID    = 0x24
SYM_LINE       = 0x28
SYM_KIND       = 0x2C
SYM_FLAGS      = 0x2D
SYM_PARENT_ID  = 0x30
SYM_CONTRACT_ID = 0x34

// Contract offsets (96 bytes)
CT_SYM_ID      = 0x00
CT_MOD_ID      = 0x04
CT_NAME_STR    = 0x08
CT_FILE_ID     = 0x0C
CT_LINE        = 0x10
CT_FLAGS       = 0x14
CT_IN_GP       = 0x18
CT_IN_VEC      = 0x20
CT_OUT_GP      = 0x28
CT_OUT_VEC     = 0x30
CT_CLOB_GP     = 0x38
CT_CLOB_VEC    = 0x40
CT_STACK_MAX   = 0x48
CT_STACK_NET   = 0x50
CT_REQ_TIER    = 0x58

// Caller-owned validated view struct (208 bytes)
struct KdbgView
    base:          u64
    len:           u64
    flags:         u32
    arch:          u8
    bits:          u8
    abi:           u8
    out_fmt:       u8
    image_org:     u64
    image_size:    u64
    strings_ptr:   u64
    strings_size:  u64
    files_ptr:     u64
    files_cnt:     u64
    regions_ptr:   u64
    regions_cnt:   u64
    exps_ptr:      u64
    exps_cnt:      u64
    ranges_ptr:    u64
    ranges_cnt:    u64
    resv_ptr:      u64
    resv_cnt:      u64
    syms_ptr:      u64
    syms_cnt:      u64
    contracts_ptr: u64
    contracts_cnt: u64
    frames_ptr:    u64
    frames_cnt:    u64
    secs_ptr:      u64
    secs_cnt:      u64
end
assert KdbgView.SIZE == 200

// ---- Contracts for all exported routines ----

contract parse
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8, r9, r10, r11, flags
    stack_max 48
    stack_net 0
end

contract get_string
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract file_get
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract addr_to_range
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract line_to_addrs
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rdi, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract find_sym_by_name
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 32
    stack_net 0
end

contract find_sym_by_addr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 8
    stack_net 0
end

contract contract_by_sym
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract contract_by_name
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 64
    stack_net 0
end

contract expansion_get
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract _cstr_eq
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

region text

// Internal helper: _cstr_eq(rdi=a, rsi=b) -> eax=1 if equal else 0
_cstr_eq:
    xor ecx, ecx
.ceq_lp:
    movzx eax, byte [rdi + rcx]
    movzx edx, byte [rsi + rcx]
    cmp eax, edx
    jne .ceq_no
    test eax, eax
    jz .ceq_yes
    inc rcx
    jmp .ceq_lp
.ceq_yes:
    mov eax, 1
    ret
.ceq_no:
    xor eax, eax
    ret

// ============================================================================
// parse(rdi=KdbgView*, rsi=buf*, rdx=buf_len) -> rax=KDBG_OK (0) or KDBG_ERR_*
// Strictly bounds-checked; rejects truncated, malformed, or cyclic sidecars.
// ============================================================================
parse:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                // view*
    mov r13, rsi                // buf*
    mov r14, rdx                // buf_len

    // Zero KdbgView (200 bytes = 25 qwords)
    xor eax, eax
    xor ecx, ecx
.z_lp:
    mov qword [r12 + rcx], rax
    add rcx, 8
    cmp rcx, KdbgView.SIZE
    jb .z_lp

    // Check minimum header size
    cmp r14, KDBG_HDR_SIZE
    jb .err_trunc

    // Validate magic, version, header_size, reserved0
    mov eax, dword [r13 + HDR_MAGIC]
    cmp eax, KDBG_MAGIC
    jne .err_magic
    movzx eax, word [r13 + HDR_VERSION]
    cmp eax, KDBG_VERSION
    jne .err_magic
    movzx eax, word [r13 + HDR_SIZE_F]
    cmp eax, KDBG_HDR_SIZE
    jne .err_magic
    mov eax, dword [r13 + HDR_RESERVED0]
    test eax, eax
    jnz .err_magic

    // Validate total_size: header_size <= total_size <= buf_len
    mov r15, qword [r13 + HDR_TOTAL_SIZE]
    cmp r15, KDBG_HDR_SIZE
    jb .err_trunc
    cmp r15, r14
    ja .err_trunc

    // Store header metadata into view
    mov qword [r12 + KdbgView.base], r13
    mov qword [r12 + KdbgView.len], r15
    mov eax, dword [r13 + HDR_FLAGS]
    mov dword [r12 + KdbgView.flags], eax
    mov al, byte [r13 + HDR_ARCH]
    mov byte [r12 + KdbgView.arch], al
    mov al, byte [r13 + HDR_BITS]
    mov byte [r12 + KdbgView.bits], al
    mov al, byte [r13 + HDR_ABI]
    mov byte [r12 + KdbgView.abi], al
    mov al, byte [r13 + HDR_OUT_FMT]
    mov byte [r12 + KdbgView.out_fmt], al
    mov rax, qword [r13 + HDR_IMAGE_ORG]
    mov qword [r12 + KdbgView.image_org], rax
    mov rax, qword [r13 + HDR_IMAGE_SIZE]
    mov qword [r12 + KdbgView.image_size], rax

    // Validate table_count and directory bounds
    mov ebx, dword [r13 + HDR_TBL_CNT]
    cmp ebx, 64
    ja .err_dir
    mov rax, rbx
    shl rax, 5                  // table_count * 32
    add rax, KDBG_HDR_SIZE
    cmp rax, r15
    ja .err_dir

    // Walk directory entries
    xor r8d, r8d                // seen_mask (bit per kind 1..10)
    xor r9d, r9d                // i = 0
.dir_lp:
    cmp r9, rbx
    jae .dir_done
    mov rax, r9
    shl rax, 5
    lea r10, [r13 + rax + KDBG_HDR_SIZE] // DirEntry*

    mov eax, dword [r10 + DIR_KIND]
    mov rcx, qword [r10 + DIR_OFFSET]
    mov rdx, qword [r10 + DIR_SIZE]

    // Bounds check offset + size (overflow-safe)
    mov r11, rcx
    add r11, rdx
    jc .err_dir
    cmp r11, r15
    ja .err_dir

    // Check kind
    cmp eax, 0
    je .err_dir
    cmp eax, 10
    ja .dir_unknown

    // Duplicate kind check
    mov esi, 1
    push rcx
    mov ecx, eax
    shl esi, cl
    pop rcx
    test r8d, esi
    jnz .err_dir
    or r8d, esi

    // Compute payload pointer = r13 + rcx
    lea r11, [r13 + rcx]
    mov esi, dword [r10 + DIR_COUNT]
    mov ecx, dword [r10 + DIR_ENTRY_SIZE]

    cmp eax, KDBG_TBL_STRINGS
    je .t_strings
    cmp eax, KDBG_TBL_FILES
    je .t_files
    cmp eax, KDBG_TBL_REGIONS
    je .t_regions
    cmp eax, KDBG_TBL_EXPANSIONS
    je .t_exps
    cmp eax, KDBG_TBL_RANGES
    je .t_ranges
    cmp eax, KDBG_TBL_RESERVATIONS
    je .t_resv
    cmp eax, KDBG_TBL_SYMBOLS
    je .t_syms
    cmp eax, KDBG_TBL_CONTRACTS
    je .t_contracts
    cmp eax, KDBG_TBL_FRAMES
    je .t_frames
    // KDBG_TBL_SECTIONS (10)
    cmp ecx, KDBG_SECTION_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_SECTION_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.secs_ptr], r11
    mov qword [r12 + KdbgView.secs_cnt], rsi
    jmp .dir_nx

.dir_unknown:
    // Reject unknown table with nonzero mandatory flags
    mov esi, dword [r10 + DIR_FLAGS]
    test esi, esi
    jnz .err_dir
    jmp .dir_nx

.t_strings:
    test ecx, ecx
    jnz .err_dir
    mov qword [r12 + KdbgView.strings_ptr], r11
    mov qword [r12 + KdbgView.strings_size], rdx
    jmp .dir_nx

.t_files:
    cmp ecx, KDBG_FILE_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_FILE_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.files_ptr], r11
    mov qword [r12 + KdbgView.files_cnt], rsi
    jmp .dir_nx

.t_regions:
    cmp ecx, KDBG_REGION_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_REGION_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.regions_ptr], r11
    mov qword [r12 + KdbgView.regions_cnt], rsi
    jmp .dir_nx

.t_exps:
    cmp ecx, KDBG_EXP_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_EXP_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.exps_ptr], r11
    mov qword [r12 + KdbgView.exps_cnt], rsi
    jmp .dir_nx

.t_ranges:
    cmp ecx, KDBG_RANGE_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_RANGE_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.ranges_ptr], r11
    mov qword [r12 + KdbgView.ranges_cnt], rsi
    jmp .dir_nx

.t_resv:
    cmp ecx, KDBG_RESV_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_RESV_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.resv_ptr], r11
    mov qword [r12 + KdbgView.resv_cnt], rsi
    jmp .dir_nx

.t_syms:
    cmp ecx, KDBG_SYM_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_SYM_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.syms_ptr], r11
    mov qword [r12 + KdbgView.syms_cnt], rsi
    jmp .dir_nx

.t_contracts:
    cmp ecx, KDBG_CONTRACT_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_CONTRACT_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.contracts_ptr], r11
    mov qword [r12 + KdbgView.contracts_cnt], rsi
    jmp .dir_nx

.t_frames:
    cmp ecx, KDBG_FRAME_SZ
    jne .err_dir
    imul rcx, rsi, KDBG_FRAME_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + KdbgView.frames_ptr], r11
    mov qword [r12 + KdbgView.frames_cnt], rsi

.dir_nx:
    inc r9
    jmp .dir_lp

.dir_done:
    // Required tables mask: bits 1,2,3,4,5,7 = 0b10111110 = 0xBE
    mov eax, r8d
    and eax, 0xBE
    cmp eax, 0xBE
    jne .err_required

    // Validate STRINGS: size >= 1, first byte == 0, last byte == 0
    mov rax, qword [r12 + KdbgView.strings_size]
    test rax, rax
    jz .err_strings
    mov rcx, qword [r12 + KdbgView.strings_ptr]
    cmp byte [rcx], 0
    jne .err_strings
    cmp byte [rcx + rax - 1], 0
    jne .err_strings

    // Validate EXPANSIONS DAG: exp[0].parent == 0, exp[i].parent < i
    mov rcx, qword [r12 + KdbgView.exps_cnt]
    test rcx, rcx
    jz .chk_ranges
    mov rdx, qword [r12 + KdbgView.exps_ptr]
    mov eax, dword [rdx + EXP_PARENT]
    test eax, eax
    jnz .err_exp
    mov r9d, 1
.exp_lp:
    cmp r9, rcx
    jae .chk_ranges
    mov rax, r9
    shl rax, 5                  // * 32
    mov esi, dword [rdx + rax + EXP_PARENT]
    cmp rsi, r9
    jae .err_exp
    inc r9
    jmp .exp_lp

.chk_ranges:
    // Validate RANGES: contiguous partition of [0, image_size), size > 0, no overflow
    mov rcx, qword [r12 + KdbgView.ranges_cnt]
    mov rdx, qword [r12 + KdbgView.ranges_ptr]
    xor r8d, r8d                // cursor = 0
    xor r9d, r9d                // i = 0
.rng_lp:
    cmp r9, rcx
    jae .rng_done
    imul rax, r9, KDBG_RANGE_SZ
    lea r10, [rdx + rax]
    mov r11, qword [r10 + RNG_FOFF]
    cmp r11, r8
    jne .err_ranges
    mov esi, dword [r10 + RNG_SIZE]
    test esi, esi
    jz .err_ranges
    add r8, rsi
    jc .err_ranges
    inc r9
    jmp .rng_lp
.rng_done:
    cmp r8, qword [r12 + KdbgView.image_size]
    jne .err_ranges

    xor eax, eax                // KDBG_OK
    jmp .p_ret

.err_trunc:
    mov eax, KDBG_ERR_TRUNC
    jmp .p_ret
.err_magic:
    mov eax, KDBG_ERR_MAGIC
    jmp .p_ret
.err_dir:
    mov eax, KDBG_ERR_DIR
    jmp .p_ret
.err_required:
    mov eax, KDBG_ERR_REQUIRED
    jmp .p_ret
.err_strings:
    mov eax, KDBG_ERR_STRINGS
    jmp .p_ret
.err_exp:
    mov eax, KDBG_ERR_EXPANSION
    jmp .p_ret
.err_ranges:
    mov eax, KDBG_ERR_RANGES
.p_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// get_string(rdi=KdbgView*, rsi=str_off) -> rax=cstr_ptr or 0 if out-of-bounds
// ============================================================================
get_string:
    mov rcx, qword [rdi + KdbgView.strings_size]
    cmp rsi, rcx
    jae .gs_oob
    mov rax, qword [rdi + KdbgView.strings_ptr]
    add rax, rsi
    ret
.gs_oob:
    xor eax, eax
    ret

// ============================================================================
// addr_to_range(rdi=KdbgView*, rsi=section_id, rdx=addr) -> rax=Range* or 0
// Uses O(log N) binary search in raw mode (out_fmt==0 && section_id==0);
// scans section-matched entries in elf64-obj mode.
// ============================================================================
addr_to_range:
    mov r8, qword [rdi + KdbgView.ranges_cnt]
    test r8, r8
    jz .atr_nf
    mov r9, qword [rdi + KdbgView.ranges_ptr]

    // Raw mode fast path: binary search over sorted addr
    cmp byte [rdi + KdbgView.out_fmt], 0
    jne .atr_obj
    test rsi, rsi
    jnz .atr_nf

    xor r10d, r10d              // lo = 0
    mov r11, r8                 // hi = count
.atr_bs:
    cmp r10, r11
    jae .atr_nf
    mov rcx, r11
    sub rcx, r10
    shr rcx, 1
    add rcx, r10                // mid = lo + (hi - lo)/2
    imul rax, rcx, KDBG_RANGE_SZ
    add rax, r9                 // Range*
    mov r8, qword [rax + RNG_ADDR]
    cmp rdx, r8
    jb .atr_left
    mov ecx, dword [rax + RNG_SIZE]
    add r8, rcx                 // end = start + size
    cmp rdx, r8
    jb .atr_hit                 // start <= addr < end
    // addr >= end -> lo = mid + 1
    mov rcx, r11
    sub rcx, r10
    shr rcx, 1
    add r10, rcx
    inc r10
    jmp .atr_bs
.atr_left:
    mov r11, rcx
    jmp .atr_bs
.atr_hit:
    ret

.atr_obj:
    // ELF64-obj mode: match section_id and addr in [start, start + size)
    xor r10d, r10d
.atr_olp:
    cmp r10, r8
    jae .atr_nf
    imul rax, r10, KDBG_RANGE_SZ
    add rax, r9
    mov ecx, dword [rax + RNG_SEC_ID]
    cmp rcx, rsi
    jne .atr_onx
    mov r11, qword [rax + RNG_ADDR]
    cmp rdx, r11
    jb .atr_onx
    mov ecx, dword [rax + RNG_SIZE]
    add r11, rcx
    cmp rdx, r11
    jb .atr_hit
.atr_onx:
    inc r10
    jmp .atr_olp
.atr_nf:
    xor eax, eax
    ret

// ============================================================================
// line_to_addrs(rdi=KdbgView*, rsi=file_id, rdx=line, rcx=out_u64*, r8=max_out) -> rax=written
// ============================================================================
line_to_addrs:
    xor eax, eax                // written = 0
    mov r9, qword [rdi + KdbgView.ranges_cnt]
    test r9, r9
    jz .lta_ret
    mov r10, qword [rdi + KdbgView.ranges_ptr]
    xor r11d, r11d              // i = 0
.lta_lp:
    cmp r11, r9
    jae .lta_ret
    cmp rax, r8
    jae .lta_ret
    cmp dword [r10 + RNG_FILE_ID], esi
    jne .lta_nx
    cmp dword [r10 + RNG_LINE], edx
    jne .lta_nx
    mov rdi, qword [r10 + RNG_ADDR]
    mov qword [rcx + rax * 8], rdi
    inc rax
.lta_nx:
    add r10, KDBG_RANGE_SZ
    inc r11
    jmp .lta_lp
.lta_ret:
    ret

// ============================================================================
// find_sym_by_name(rdi=KdbgView*, rsi=name_cstr) -> rax=Symbol* or 0
// Matches either qual_name_str ("mod.name") or short name_str ("name").
// ============================================================================
find_sym_by_name:
    push rbx
    push r12
    push r13
    mov r12, rdi                // view*
    mov r13, rsi                // name_cstr
    mov r8, qword [r12 + KdbgView.syms_cnt]
    mov r9, qword [r12 + KdbgView.syms_ptr]
    mov r10, qword [r12 + KdbgView.strings_ptr]
    mov r11, qword [r12 + KdbgView.strings_size]
    xor ebx, ebx                // i = 0
.fsn_lp:
    cmp rbx, r8
    jae .fsn_nf
    // Check qual_name_str
    mov eax, dword [r9 + SYM_QUAL_STR]
    cmp rax, r11
    jae .fsn_chk_short
    lea rdi, [r10 + rax]
    mov rsi, r13
    call _cstr_eq
    test eax, eax
    jnz .fsn_hit
.fsn_chk_short:
    mov eax, dword [r9 + SYM_NAME_STR]
    cmp rax, r11
    jae .fsn_nx
    lea rdi, [r10 + rax]
    mov rsi, r13
    call _cstr_eq
    test eax, eax
    jnz .fsn_hit
.fsn_nx:
    add r9, KDBG_SYM_SZ
    inc rbx
    jmp .fsn_lp
.fsn_hit:
    mov rax, r9
    jmp .fsn_ret
.fsn_nf:
    xor eax, eax
.fsn_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// find_sym_by_addr(rdi=KdbgView*, rsi=section_id, rdx=addr) -> rax=Symbol* or 0
// Returns symbol in section_id with largest sym.addr <= addr (within size if nonzero).
// ============================================================================
find_sym_by_addr:
    push rbx
    mov r8, qword [rdi + KdbgView.syms_cnt]
    mov r9, qword [rdi + KdbgView.syms_ptr]
    xor eax, eax                // best* = 0
    xor r10d, r10d              // best_addr = 0
    xor ebx, ebx                // i = 0
.fsa_lp:
    cmp rbx, r8
    jae .fsa_ret
    // Only labels (kind 0, 1, 3, 5)
    movzx ecx, byte [r9 + SYM_KIND]
    cmp ecx, 2                  // skip CONST
    je .fsa_nx
    cmp ecx, 4                  // skip EXTERN
    je .fsa_nx
    mov ecx, dword [r9 + SYM_SEC_ID]
    cmp rcx, rsi
    jne .fsa_nx
    mov r11, qword [r9 + SYM_ADDR]
    cmp r11, rdx
    ja .fsa_nx
    // If sym.size > 0, require addr < sym.addr + sym.size
    mov rcx, qword [r9 + SYM_SIZE]
    test rcx, rcx
    jz .fsa_chk_eq
    add rcx, r11
    cmp rdx, rcx
    jae .fsa_nx
    jmp .fsa_cand
.fsa_chk_eq:
    cmp r11, rdx
    jne .fsa_nx
.fsa_cand:
    test rax, rax
    jz .fsa_take
    cmp r11, r10
    jb .fsa_nx
.fsa_take:
    mov rax, r9
    mov r10, r11
.fsa_nx:
    add r9, KDBG_SYM_SZ
    inc rbx
    jmp .fsa_lp
.fsa_ret:
    pop rbx
    ret

// ============================================================================
// contract_by_sym(rdi=KdbgView*, rsi=Symbol*) -> rax=Contract* or 0
// ============================================================================
contract_by_sym:
    test rsi, rsi
    jz .cbs_none
    mov eax, dword [rsi + SYM_CONTRACT_ID]
    cmp eax, KDBG_NONE
    je .cbs_none
    mov rcx, qword [rdi + KdbgView.contracts_cnt]
    cmp rax, rcx
    jae .cbs_none
    imul rax, rax, KDBG_CONTRACT_SZ
    add rax, qword [rdi + KdbgView.contracts_ptr]
    ret
.cbs_none:
    xor eax, eax
    ret

// ============================================================================
// contract_by_name(rdi=KdbgView*, rsi=name_cstr) -> rax=Contract* or 0
// ============================================================================
contract_by_name:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    call find_sym_by_name
    test rax, rax
    jz .cbn_scan
    mov rdi, r12
    mov rsi, rax
    call contract_by_sym
    test rax, rax
    jnz .cbn_ret
.cbn_scan:
    mov r8, qword [r12 + KdbgView.contracts_cnt]
    mov r9, qword [r12 + KdbgView.contracts_ptr]
    mov r10, qword [r12 + KdbgView.strings_ptr]
    mov r11, qword [r12 + KdbgView.strings_size]
    xor ebx, ebx
.cbn_lp:
    cmp rbx, r8
    jae .cbn_none
    mov eax, dword [r9 + CT_NAME_STR]
    cmp rax, r11
    jae .cbn_nx
    lea rdi, [r10 + rax]
    mov rsi, r13
    call _cstr_eq
    test eax, eax
    jnz .cbn_hit
.cbn_nx:
    add r9, KDBG_CONTRACT_SZ
    inc rbx
    jmp .cbn_lp
.cbn_hit:
    mov rax, r9
    jmp .cbn_ret
.cbn_none:
    xor eax, eax
.cbn_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// file_get(rdi=KdbgView*, rsi=file_id) -> rax=File* or 0 if out-of-bounds
// ============================================================================
file_get:
    mov rcx, qword [rdi + KdbgView.files_cnt]
    cmp rsi, rcx
    jae .fg_oob
    imul rax, rsi, KDBG_FILE_SZ
    add rax, qword [rdi + KdbgView.files_ptr]
    ret
.fg_oob:
    xor eax, eax
    ret

// ============================================================================
// expansion_get(rdi=KdbgView*, rsi=exp_id) -> rax=Expansion* or 0
// ============================================================================
expansion_get:
    mov rcx, qword [rdi + KdbgView.exps_cnt]
    cmp rsi, rcx
    jae .eg_oob
    mov rax, rsi
    shl rax, 5                  // * 32
    add rax, qword [rdi + KdbgView.exps_ptr]
    ret
.eg_oob:
    xor eax, eax
    ret

end
