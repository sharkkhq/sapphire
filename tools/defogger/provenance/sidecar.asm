// tools/defogger/provenance/sidecar.asm — Native DFGR (.defogger) v1 Sidecar Reader Library
// Pure freestanding Sapphire assembly. Zero OS calls, caller-owned buffers.
// Matches docs/defogger/defogger-format.md byte-for-byte.

if_arch x86_64
	bits 64
elseif_arch aarch64
else
	assert 0
end

// ---- Format Constants ----
DFG_MAGIC       = 0x52474644    // "DFGR" little-endian
DFG_VERSION     = 1
DFG_HDR_SIZE   = 80
DFG_DIR_SIZE   = 32
DFG_NONE       = 0xFFFFFFFF

// Error codes
DFG_OK            = 0
DFG_ERR_TRUNC     = 1
DFG_ERR_MAGIC     = 2
DFG_ERR_DIR       = 3
DFG_ERR_REQUIRED  = 4
DFG_ERR_STRINGS   = 5
DFG_ERR_EXPANSION = 6
DFG_ERR_RANGES    = 7
DFG_ERR_SHADERS   = 8

// Header flags
DFG_FLG_ELF_SECTIONS     = 1
DFG_FLG_GC_ENABLED       = 2
DFG_FLG_HAS_CONTRACTS    = 4
DFG_FLG_HAS_FRAMES       = 8
DFG_FLG_HAS_RELOCS       = 16
DFG_FLG_HAS_SHADERS      = 32
DFG_FLG_HAS_HYDRO_LOCALS = 64

// Internal DefoggerView.flags bit (masked off raw header flags in parse)
DFG_VFLG_SYMS_SORTED  = 0x80000000

// Table kind IDs
DFG_TBL_STRINGS        = 1
DFG_TBL_FILES          = 2
DFG_TBL_REGIONS        = 3
DFG_TBL_EXPANSIONS     = 4
DFG_TBL_RANGES         = 5
DFG_TBL_RESERVATIONS   = 6
DFG_TBL_SYMBOLS        = 7
DFG_TBL_CONTRACTS      = 8
DFG_TBL_FRAMES         = 9
DFG_TBL_SECTIONS       = 10
DFG_TBL_SHADERS        = 11
DFG_TBL_SHADER_RANGES  = 12
DFG_TBL_SHADER_REGS    = 13
DFG_TBL_SHADER_ORIGINS = 14
DFG_TBL_HYDRO_LOCALS   = 15

// Fixed entry sizes
DFG_FILE_SZ        = 48
DFG_REGION_SZ      = 40
DFG_EXP_SZ         = 32
DFG_RANGE_SZ       = 56
DFG_RESV_SZ        = 48
DFG_SYM_SZ         = 56
DFG_CONTRACT_SZ    = 96
DFG_FRAME_SZ       = 48
DFG_SECTION_SZ     = 48
DFG_SHADER_SZ      = 80
DFG_SHRANGE_SZ     = 48
DFG_SHREG_SZ       = 32
DFG_SHORIG_SZ      = 24
DFG_HYDRO_LOCAL_SZ = 40

// HydroLocal loc_kind & flags
HLOC_KIND_STACK   = 0
HLOC_KIND_ABI_REG = 1
HLOC_KIND_ARG_REG = 2
HLOC_FLG_PARAM    = 1
HLOC_FLG_MUT      = 2
HLOC_FLG_PROMOTED = 4

// GPU target IDs
DFG_GPU_SHADER_IR = 1
DFG_GPU_IR3       = 2
DFG_GPU_RDNA2     = 3
DFG_GPU_RDNA3     = 4
DFG_GPU_SPIRV10   = 5

// ShaderRange flags
SHRNG_FLG_GENERATED    = 1
SHRNG_FLG_MERGED       = 2
SHRNG_FLG_DUPLICATED   = 4
SHRNG_FLG_CONTROL_FLOW = 8
SHRNG_FLG_HAZARD_SYNC  = 16
SHRNG_FLG_PADDING      = 32

// ShaderReg hw_class & flags
SHREG_CLS_VGPR         = 0
SHREG_CLS_SGPR         = 1
SHREG_CLS_IR3_FULL     = 2
SHREG_CLS_IR3_CONST    = 3
SHREG_CLS_SPV_VAR      = 4
SHREG_FLG_LIVE_RANGE   = 1
SHREG_FLG_SCRATCH      = 2
SHREG_FLG_UNIFORM      = 4
SHREG_FLG_CF_SAVE      = 8
SHREG_VREG_NONE        = 0xFFFF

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

// Frame offsets (48 bytes)
FRM_ID         = 0x00
FRM_FILE_ID    = 0x04
FRM_OPEN_LINE  = 0x08
FRM_SYM_ID     = 0x0C
FRM_SIZE       = 0x10
FRM_LOCALS_SZ  = 0x14
FRM_SAVE_AREA  = 0x18
FRM_SAVE_BASE  = 0x1C
FRM_GP_MASK    = 0x20
FRM_VEC_MASK   = 0x28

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

// Shader offsets (80 bytes)
SH_ID          = 0x00
SH_NAME_STR    = 0x04
SH_MOD_ID      = 0x08
SH_EMIT_FILE   = 0x0C
SH_EMIT_LINE   = 0x10
SH_EMIT_EXP    = 0x14
SH_HOST_RNG    = 0x18
SH_STAGE       = 0x1C
SH_GPU_TARGET  = 0x1D
SH_FLAGS       = 0x1E
SH_CODE_SIZE   = 0x20
SH_OP_COUNT    = 0x24
SH_FULL_REGS   = 0x28
SH_CONST_VEC4S = 0x2C
SH_LOCAL_X     = 0x30
SH_LOCAL_Y     = 0x34
SH_LOCAL_Z     = 0x38
SH_RNG_START   = 0x3C
SH_RNG_COUNT   = 0x40
SH_REG_START   = 0x44
SH_REG_COUNT   = 0x48
SH_BSTACK      = 0x4C

// ShaderRange offsets (48 bytes)
SHRNG_SHADER_ID = 0x00
SHRNG_BYTE_OFF  = 0x04
SHRNG_BYTE_LEN  = 0x08
SHRNG_IR_OP     = 0x0C
SHRNG_FILE_ID   = 0x10
SHRNG_LINE      = 0x14
SHRNG_COL       = 0x18
SHRNG_END_COL   = 0x1A
SHRNG_EXP_ID    = 0x1C
SHRNG_FLAGS     = 0x20
SHRNG_OSET_ST   = 0x24
SHRNG_OSET_CNT  = 0x28

// ShaderReg offsets (32 bytes)
SHREG_SHADER_ID = 0x00
SHREG_START_OFF = 0x04
SHREG_END_OFF   = 0x08
SHREG_VREG      = 0x0C
SHREG_HW_CLASS  = 0x0E
SHREG_FLAGS     = 0x0F
SHREG_HW_REG    = 0x10
SHREG_ALIAS_STR = 0x14
SHREG_FIRST_OP  = 0x18
SHREG_LAST_OP   = 0x1C

// ShaderOrigin offsets (24 bytes)
SHORIG_IR_OP    = 0x00
SHORIG_FILE_ID  = 0x04
SHORIG_LINE     = 0x08
SHORIG_COL      = 0x0C
SHORIG_END_COL  = 0x0E
SHORIG_EXP_ID   = 0x10

// HydroLocal offsets (40 bytes)
HLOC_SYM_ID      = 0x00
HLOC_NAME_STR    = 0x04
HLOC_TYPE_STR    = 0x08
HLOC_FILE_ID     = 0x0C
HLOC_DECL_LINE   = 0x10
HLOC_LOC_KIND    = 0x14
HLOC_REG_OR_SLOT = 0x16
HLOC_FRAME_OFF   = 0x18
HLOC_BYTE_SIZE   = 0x20
HLOC_FLAGS       = 0x24

// Caller-owned validated view struct (280 bytes)
struct DefoggerView
    base:             u64
    len:              u64
    flags:            u32
    arch:             u8
    bits:             u8
    abi:              u8
    out_fmt:          u8
    image_org:        u64
    image_size:       u64
    strings_ptr:      u64
    strings_size:     u64
    files_ptr:        u64
    files_cnt:        u64
    regions_ptr:      u64
    regions_cnt:      u64
    exps_ptr:         u64
    exps_cnt:         u64
    ranges_ptr:       u64
    ranges_cnt:       u64
    resv_ptr:         u64
    resv_cnt:         u64
    syms_ptr:         u64
    syms_cnt:         u64
    contracts_ptr:    u64
    contracts_cnt:    u64
    frames_ptr:       u64
    frames_cnt:       u64
    secs_ptr:         u64
    secs_cnt:         u64
    shaders_ptr:      u64
    shaders_cnt:      u64
    sh_ranges_ptr:    u64
    sh_ranges_cnt:    u64
    sh_regs_ptr:      u64
    sh_regs_cnt:      u64
    sh_origins_ptr:   u64
    sh_origins_cnt:   u64
    hydro_locals_ptr: u64
    hydro_locals_cnt: u64
end
assert DefoggerView.SIZE == 280

// ---- Contracts for all exported routines ----

contract hydro_local_at
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract hydro_locals_for_sym
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

contract frame_get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract frame_for_sym
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 32
	stack_net 0
end

if_arch x86_64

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

contract frame_for_addr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 48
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

contract shader_get
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, flags
    stack_max 0
    stack_net 0
end

contract shader_by_name
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 32
    stack_net 0
end

contract shader_by_host_addr
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 16
    stack_net 0
end

contract gpu_addr_to_origin
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract origin_to_gpu_offsets
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  r10, r11, flags
    stack_max 32
    stack_net 0
end

contract gpu_reg_lookup
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end

contract gpu_origin_set_get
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

elseif_arch aarch64

contract parse
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end

contract get_string
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract file_get
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

end

region text

if_arch x86_64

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
// parse(rdi=DefoggerView*, rsi=buf*, rdx=buf_len) -> rax=DFG_OK (0) or DFG_ERR_*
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

    // Zero DefoggerView (200 bytes = 25 qwords)
    xor eax, eax
    xor ecx, ecx
.z_lp:
    mov qword [r12 + rcx], rax
    add rcx, 8
    cmp rcx, DefoggerView.SIZE
    jb .z_lp

    // Check minimum header size
    cmp r14, DFG_HDR_SIZE
    jb .err_trunc

    // Validate magic, version, header_size, reserved0
    mov eax, dword [r13 + HDR_MAGIC]
    cmp eax, DFG_MAGIC
    jne .err_magic
    movzx eax, word [r13 + HDR_VERSION]
    cmp eax, DFG_VERSION
    jne .err_magic
    movzx eax, word [r13 + HDR_SIZE_F]
    cmp eax, DFG_HDR_SIZE
    jne .err_magic
    mov eax, dword [r13 + HDR_RESERVED0]
    test eax, eax
    jnz .err_magic

    // Validate total_size: header_size <= total_size <= buf_len
    mov r15, qword [r13 + HDR_TOTAL_SIZE]
    cmp r15, DFG_HDR_SIZE
    jb .err_trunc
    cmp r15, r14
    ja .err_trunc

    // Store header metadata into view
    mov qword [r12 + DefoggerView.base], r13
    mov qword [r12 + DefoggerView.len], r15
	mov eax, dword [r13 + HDR_FLAGS]
	and eax, 0x7FFFFFFF
	mov dword [r12 + DefoggerView.flags], eax
    mov al, byte [r13 + HDR_ARCH]
    mov byte [r12 + DefoggerView.arch], al
    mov al, byte [r13 + HDR_BITS]
    mov byte [r12 + DefoggerView.bits], al
    mov al, byte [r13 + HDR_ABI]
    mov byte [r12 + DefoggerView.abi], al
    mov al, byte [r13 + HDR_OUT_FMT]
    mov byte [r12 + DefoggerView.out_fmt], al
    mov rax, qword [r13 + HDR_IMAGE_ORG]
    mov qword [r12 + DefoggerView.image_org], rax
    mov rax, qword [r13 + HDR_IMAGE_SIZE]
    mov qword [r12 + DefoggerView.image_size], rax

    // Validate table_count and directory bounds
    mov ebx, dword [r13 + HDR_TBL_CNT]
    cmp ebx, 64
    ja .err_dir
    mov rax, rbx
    shl rax, 5                  // table_count * 32
    add rax, DFG_HDR_SIZE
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
    lea r10, [r13 + rax + DFG_HDR_SIZE] // DirEntry*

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
    cmp eax, 15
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

    cmp eax, DFG_TBL_STRINGS
    je .t_strings
    cmp eax, DFG_TBL_FILES
    je .t_files
    cmp eax, DFG_TBL_REGIONS
    je .t_regions
    cmp eax, DFG_TBL_EXPANSIONS
    je .t_exps
    cmp eax, DFG_TBL_RANGES
    je .t_ranges
    cmp eax, DFG_TBL_RESERVATIONS
    je .t_resv
    cmp eax, DFG_TBL_SYMBOLS
    je .t_syms
    cmp eax, DFG_TBL_CONTRACTS
    je .t_contracts
    cmp eax, DFG_TBL_FRAMES
    je .t_frames
    cmp eax, DFG_TBL_SECTIONS
    je .t_secs
    cmp eax, DFG_TBL_SHADERS
    je .t_shaders
    cmp eax, DFG_TBL_SHADER_RANGES
    je .t_sh_ranges
    cmp eax, DFG_TBL_SHADER_REGS
    je .t_sh_regs
    cmp eax, DFG_TBL_SHADER_ORIGINS
    je .t_sh_origins
    // DFG_TBL_HYDRO_LOCALS (15)
    cmp ecx, DFG_HYDRO_LOCAL_SZ
    jne .err_dir
    imul rcx, rsi, DFG_HYDRO_LOCAL_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.hydro_locals_ptr], r11
    mov qword [r12 + DefoggerView.hydro_locals_cnt], rsi
    jmp .dir_nx

.t_sh_origins:
    cmp ecx, DFG_SHORIG_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SHORIG_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.sh_origins_ptr], r11
    mov qword [r12 + DefoggerView.sh_origins_cnt], rsi
    jmp .dir_nx

.t_secs:
    cmp ecx, DFG_SECTION_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SECTION_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.secs_ptr], r11
    mov qword [r12 + DefoggerView.secs_cnt], rsi
    jmp .dir_nx

.t_shaders:
    cmp ecx, DFG_SHADER_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SHADER_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.shaders_ptr], r11
    mov qword [r12 + DefoggerView.shaders_cnt], rsi
    jmp .dir_nx

.t_sh_ranges:
    cmp ecx, DFG_SHRANGE_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SHRANGE_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.sh_ranges_ptr], r11
    mov qword [r12 + DefoggerView.sh_ranges_cnt], rsi
    jmp .dir_nx

.t_sh_regs:
    cmp ecx, DFG_SHREG_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SHREG_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.sh_regs_ptr], r11
    mov qword [r12 + DefoggerView.sh_regs_cnt], rsi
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
    mov qword [r12 + DefoggerView.strings_ptr], r11
    mov qword [r12 + DefoggerView.strings_size], rdx
    jmp .dir_nx

.t_files:
    cmp ecx, DFG_FILE_SZ
    jne .err_dir
    imul rcx, rsi, DFG_FILE_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.files_ptr], r11
    mov qword [r12 + DefoggerView.files_cnt], rsi
    jmp .dir_nx

.t_regions:
    cmp ecx, DFG_REGION_SZ
    jne .err_dir
    imul rcx, rsi, DFG_REGION_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.regions_ptr], r11
    mov qword [r12 + DefoggerView.regions_cnt], rsi
    jmp .dir_nx

.t_exps:
    cmp ecx, DFG_EXP_SZ
    jne .err_dir
    imul rcx, rsi, DFG_EXP_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.exps_ptr], r11
    mov qword [r12 + DefoggerView.exps_cnt], rsi
    jmp .dir_nx

.t_ranges:
    cmp ecx, DFG_RANGE_SZ
    jne .err_dir
    imul rcx, rsi, DFG_RANGE_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.ranges_ptr], r11
    mov qword [r12 + DefoggerView.ranges_cnt], rsi
    jmp .dir_nx

.t_resv:
    cmp ecx, DFG_RESV_SZ
    jne .err_dir
    imul rcx, rsi, DFG_RESV_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.resv_ptr], r11
    mov qword [r12 + DefoggerView.resv_cnt], rsi
    jmp .dir_nx

.t_syms:
    cmp ecx, DFG_SYM_SZ
    jne .err_dir
    imul rcx, rsi, DFG_SYM_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.syms_ptr], r11
    mov qword [r12 + DefoggerView.syms_cnt], rsi
    jmp .dir_nx

.t_contracts:
    cmp ecx, DFG_CONTRACT_SZ
    jne .err_dir
    imul rcx, rsi, DFG_CONTRACT_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.contracts_ptr], r11
    mov qword [r12 + DefoggerView.contracts_cnt], rsi
    jmp .dir_nx

.t_frames:
    cmp ecx, DFG_FRAME_SZ
    jne .err_dir
    imul rcx, rsi, DFG_FRAME_SZ
    cmp rcx, rdx
    jne .err_dir
    mov qword [r12 + DefoggerView.frames_ptr], r11
    mov qword [r12 + DefoggerView.frames_cnt], rsi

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
    mov rax, qword [r12 + DefoggerView.strings_size]
    test rax, rax
    jz .err_strings
    mov rcx, qword [r12 + DefoggerView.strings_ptr]
    cmp byte [rcx], 0
    jne .err_strings
    cmp byte [rcx + rax - 1], 0
    jne .err_strings

    // Validate EXPANSIONS DAG: exp[0].parent == 0, exp[i].parent < i
    mov rcx, qword [r12 + DefoggerView.exps_cnt]
    test rcx, rcx
    jz .chk_ranges
    mov rdx, qword [r12 + DefoggerView.exps_ptr]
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
    mov rcx, qword [r12 + DefoggerView.ranges_cnt]
    mov rdx, qword [r12 + DefoggerView.ranges_ptr]
    xor r8d, r8d                // cursor = 0
    xor r9d, r9d                // i = 0
.rng_lp:
    cmp r9, rcx
    jae .rng_done
    imul rax, r9, DFG_RANGE_SZ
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
    cmp r8, qword [r12 + DefoggerView.image_size]
    jne .err_ranges

    // Validate optional GPU shader tables (SHADERS, SHADER_RANGES, SHADER_REGS)
    mov rcx, qword [r12 + DefoggerView.shaders_cnt]
    test rcx, rcx
    jz .chk_sh_empty
    mov rdx, qword [r12 + DefoggerView.shaders_ptr]
    xor r9d, r9d                // i = 0
.sh_lp:
    cmp r9, rcx
    jae .sh_ok
    imul rax, r9, DFG_SHADER_SZ
    lea r10, [rdx + rax]        // Shader*
    mov eax, dword [r10 + SH_ID]
    cmp rax, r9
    jne .err_shaders
    // Check range_start + range_count <= sh_ranges_cnt
    mov esi, dword [r10 + SH_RNG_START]
    mov r8d, dword [r10 + SH_RNG_COUNT]
    mov r11, rsi
    add r11, r8
    jc .err_shaders
    cmp r11, qword [r12 + DefoggerView.sh_ranges_cnt]
    ja .err_shaders
    // Check reg_start + reg_count <= sh_regs_cnt
    mov eax, dword [r10 + SH_REG_START]
    mov ebx, dword [r10 + SH_REG_COUNT]
    add rax, rbx
    jc .err_shaders
    cmp rax, qword [r12 + DefoggerView.sh_regs_cnt]
    ja .err_shaders
    // Validate this shader's SHADER_RANGES slice: ascending non-overlapping within [0, code_size]
    mov r13d, dword [r10 + SH_CODE_SIZE]
    xor r14d, r14d              // prev_end = 0
    mov r15, qword [r12 + DefoggerView.sh_ranges_ptr]
    // j from rsi to r11
.shr_lp:
    cmp rsi, r11
    jae .sh_nx
    imul rax, rsi, DFG_SHRANGE_SZ
    lea rbx, [r15 + rax]        // ShaderRange*
    mov eax, dword [rbx + SHRNG_SHADER_ID]
    cmp rax, r9
    jne .err_shaders
    mov eax, dword [rbx + SHRNG_BYTE_OFF]
    cmp rax, r14
    jb .err_shaders
    mov r8d, dword [rbx + SHRNG_BYTE_LEN]
    test r8d, r8d
    jz .err_shaders
    add rax, r8
    jc .err_shaders
    cmp rax, r13
    ja .err_shaders
    mov r14, rax                // prev_end = byte_off + byte_len
    // Validate origin_set bounds
    mov eax, dword [rbx + SHRNG_OSET_ST]
    mov r8d, dword [rbx + SHRNG_OSET_CNT]
    add rax, r8
    jc .err_shaders
    cmp rax, qword [r12 + DefoggerView.sh_origins_cnt]
    ja .err_shaders
    inc rsi
    jmp .shr_lp
.sh_nx:
    inc r9
    jmp .sh_lp
.chk_sh_empty:
    // If SHADERS is absent, SHADER_RANGES and SHADER_REGS must also be empty
    mov rax, qword [r12 + DefoggerView.sh_ranges_cnt]
    or rax, qword [r12 + DefoggerView.sh_regs_cnt]
    jnz .err_shaders
.sh_ok:
	// Check whether SYMBOLS is non-decreasing by SYM_ADDR for O(log S) lookup
	mov rcx, qword [r12 + DefoggerView.syms_cnt]
	test rcx, rcx
	jz .syms_sort_done
	mov rdx, qword [r12 + DefoggerView.syms_ptr]
	mov r8, qword [rdx + SYM_ADDR]
	mov r9d, 1
.syms_sort_lp:
	cmp r9, rcx
	jae .syms_is_sorted
	add rdx, DFG_SYM_SZ
	mov r10, qword [rdx + SYM_ADDR]
	cmp r10, r8
	jb .syms_sort_done
	mov r8, r10
	inc r9
	jmp .syms_sort_lp
.syms_is_sorted:
	or dword [r12 + DefoggerView.flags], DFG_VFLG_SYMS_SORTED
.syms_sort_done:
	xor eax, eax                // DFG_OK
	jmp .p_ret

.err_trunc:
    mov eax, DFG_ERR_TRUNC
    jmp .p_ret
.err_magic:
    mov eax, DFG_ERR_MAGIC
    jmp .p_ret
.err_dir:
    mov eax, DFG_ERR_DIR
    jmp .p_ret
.err_required:
    mov eax, DFG_ERR_REQUIRED
    jmp .p_ret
.err_strings:
    mov eax, DFG_ERR_STRINGS
    jmp .p_ret
.err_exp:
    mov eax, DFG_ERR_EXPANSION
    jmp .p_ret
.err_ranges:
    mov eax, DFG_ERR_RANGES
    jmp .p_ret
.err_shaders:
    mov eax, DFG_ERR_SHADERS
.p_ret:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// get_string(rdi=DefoggerView*, rsi=str_off) -> rax=cstr_ptr or 0 if out-of-bounds
// ============================================================================
get_string:
    mov rcx, qword [rdi + DefoggerView.strings_size]
    cmp rsi, rcx
    jae .gs_oob
    mov rax, qword [rdi + DefoggerView.strings_ptr]
    add rax, rsi
    ret
.gs_oob:
    xor eax, eax
    ret

// ============================================================================
// addr_to_range(rdi=DefoggerView*, rsi=section_id, rdx=addr) -> rax=Range* or 0
// Uses O(log N) binary search in raw mode (out_fmt==0 && section_id==0);
// scans section-matched entries in elf64-obj mode.
// ============================================================================
addr_to_range:
    mov r8, qword [rdi + DefoggerView.ranges_cnt]
    test r8, r8
    jz .atr_nf
    mov r9, qword [rdi + DefoggerView.ranges_ptr]

    // Raw & EXE1 flat-VA fast path: binary search over sorted addr (only out_fmt==1 is ELF64 obj)
    cmp byte [rdi + DefoggerView.out_fmt], 1
    je .atr_obj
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
    imul rax, rcx, DFG_RANGE_SZ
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
    imul rax, r10, DFG_RANGE_SZ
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
// line_to_addrs(rdi=DefoggerView*, rsi=file_id, rdx=line, rcx=out_u64*, r8=max_out) -> rax=written
// ============================================================================
line_to_addrs:
    xor eax, eax                // written = 0
    mov r9, qword [rdi + DefoggerView.ranges_cnt]
    test r9, r9
    jz .lta_ret
    mov r10, qword [rdi + DefoggerView.ranges_ptr]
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
    add r10, DFG_RANGE_SZ
    inc r11
    jmp .lta_lp
.lta_ret:
    ret

// ============================================================================
// find_sym_by_name(rdi=DefoggerView*, rsi=name_cstr) -> rax=Symbol* or 0
// Matches either qual_name_str ("mod.name") or short name_str ("name").
// ============================================================================
find_sym_by_name:
    push rbx
    push r12
    push r13
    mov r12, rdi                // view*
    mov r13, rsi                // name_cstr
    mov r8, qword [r12 + DefoggerView.syms_cnt]
    mov r9, qword [r12 + DefoggerView.syms_ptr]
    mov r10, qword [r12 + DefoggerView.strings_ptr]
    mov r11, qword [r12 + DefoggerView.strings_size]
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
    add r9, DFG_SYM_SZ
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
// find_sym_by_addr(rdi=DefoggerView*, rsi=section_id, rdx=addr) -> rax=Symbol* or 0
// Returns symbol in section_id with largest sym.addr <= addr (within size if nonzero).
// Uses O(log S) upper-bound binary search when SYMBOLS is sorted by addr;
// falls back to linear scan with identical tie/range semantics when unsorted.
// ============================================================================
find_sym_by_addr:
	push rbx
	mov r8, qword [rdi + DefoggerView.syms_cnt]
	test r8, r8
	jz .fsa_nf
	mov r9, qword [rdi + DefoggerView.syms_ptr]
	test dword [rdi + DefoggerView.flags], DFG_VFLG_SYMS_SORTED
	jz .fsa_linear

	// Sorted fast path: upper-bound binary search (first index with sym.addr > addr)
	xor r10d, r10d
	mov r11, r8
.fsa_bs:
	cmp r10, r11
	jae .fsa_bs_done
	mov rcx, r11
	sub rcx, r10
	shr rcx, 1
	add rcx, r10
	imul rax, rcx, DFG_SYM_SZ
	add rax, r9
	cmp qword [rax + SYM_ADDR], rdx
	ja .fsa_bs_left
	lea r10, [rcx + 1]
	jmp .fsa_bs
.fsa_bs_left:
	mov r11, rcx
	jmp .fsa_bs

.fsa_bs_done:
	// Walk backward from ub - 1; first match has max sym.addr <= addr and max index on ties
	test r10, r10
	jz .fsa_nf
	lea rbx, [r10 - 1]
	imul r8, rbx, DFG_SYM_SZ
	add r8, r9
.fsa_bk:
	movzx ecx, byte [r8 + SYM_KIND]
	cmp ecx, 2                  // skip CONST
	je .fsa_bk_nx
	cmp ecx, 4                  // skip EXTERN
	je .fsa_bk_nx
	mov ecx, dword [r8 + SYM_SEC_ID]
	cmp rcx, rsi
	jne .fsa_bk_nx
	mov r11, qword [r8 + SYM_ADDR]
	mov rcx, qword [r8 + SYM_SIZE]
	test rcx, rcx
	jz .fsa_bk_eq
	add rcx, r11
	cmp rdx, rcx
	jae .fsa_bk_nx
	jmp .fsa_bk_hit
.fsa_bk_eq:
	cmp r11, rdx
	jne .fsa_bk_nx
.fsa_bk_hit:
	mov rax, r8
	pop rbx
	ret
.fsa_bk_nx:
	test rbx, rbx
	jz .fsa_nf
	dec rbx
	sub r8, DFG_SYM_SZ
	jmp .fsa_bk

.fsa_linear:
	xor eax, eax                // best* = 0
	xor r10d, r10d              // best_addr = 0
	xor ebx, ebx                // i = 0
.fsa_lp:
	cmp rbx, r8
	jae .fsa_ret
	mov r11, qword [r9 + SYM_ADDR]
	cmp r11, rdx
	ja .fsa_nx
	cmp r11, r10
	jb .fsa_nx
	// Only labels (kind 0, 1, 3, 5)
	movzx ecx, byte [r9 + SYM_KIND]
	cmp ecx, 2                  // skip CONST
	je .fsa_nx
	cmp ecx, 4                  // skip EXTERN
	je .fsa_nx
	mov ecx, dword [r9 + SYM_SEC_ID]
	cmp rcx, rsi
	jne .fsa_nx
	// If sym.size > 0, require addr < sym.addr + sym.size
	mov rcx, qword [r9 + SYM_SIZE]
	test rcx, rcx
	jz .fsa_chk_eq
	add rcx, r11
	cmp rdx, rcx
	jae .fsa_nx
	jmp .fsa_take
.fsa_chk_eq:
	cmp r11, rdx
	jne .fsa_nx
.fsa_take:
	mov rax, r9
	mov r10, r11
.fsa_nx:
	add r9, DFG_SYM_SZ
	inc rbx
	jmp .fsa_lp
.fsa_nf:
	xor eax, eax
.fsa_ret:
	pop rbx
	ret

// ============================================================================
// contract_by_sym(rdi=DefoggerView*, rsi=Symbol*) -> rax=Contract* or 0
// ============================================================================
contract_by_sym:
    test rsi, rsi
    jz .cbs_none
    mov eax, dword [rsi + SYM_CONTRACT_ID]
    cmp eax, DFG_NONE
    je .cbs_none
    mov rcx, qword [rdi + DefoggerView.contracts_cnt]
    cmp rax, rcx
    jae .cbs_none
    imul rax, rax, DFG_CONTRACT_SZ
    add rax, qword [rdi + DefoggerView.contracts_ptr]
    ret
.cbs_none:
    xor eax, eax
    ret

// ============================================================================
// contract_by_name(rdi=DefoggerView*, rsi=name_cstr) -> rax=Contract* or 0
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
    mov r8, qword [r12 + DefoggerView.contracts_cnt]
    mov r9, qword [r12 + DefoggerView.contracts_ptr]
    mov r10, qword [r12 + DefoggerView.strings_ptr]
    mov r11, qword [r12 + DefoggerView.strings_size]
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
    add r9, DFG_CONTRACT_SZ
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
// file_get(rdi=DefoggerView*, rsi=file_id) -> rax=File* or 0 if out-of-bounds
// ============================================================================
file_get:
    mov rcx, qword [rdi + DefoggerView.files_cnt]
    cmp rsi, rcx
    jae .fg_oob
    imul rax, rsi, DFG_FILE_SZ
    add rax, qword [rdi + DefoggerView.files_ptr]
    ret
.fg_oob:
    xor eax, eax
    ret

// ============================================================================
// expansion_get(rdi=DefoggerView*, rsi=exp_id) -> rax=Expansion* or 0
// ============================================================================
expansion_get:
    mov rcx, qword [rdi + DefoggerView.exps_cnt]
    cmp rsi, rcx
    jae .eg_oob
    mov rax, rsi
    shl rax, 5                  // * 32
    add rax, qword [rdi + DefoggerView.exps_ptr]
    ret
.eg_oob:
    xor eax, eax
    ret

// ============================================================================
// shader_get(rdi=DefoggerView*, rsi=shader_id) -> rax=Shader* or 0
// ============================================================================
shader_get:
    mov rcx, qword [rdi + DefoggerView.shaders_cnt]
    cmp rsi, rcx
    jae .shg_oob
    imul rax, rsi, DFG_SHADER_SZ
    add rax, qword [rdi + DefoggerView.shaders_ptr]
    ret
.shg_oob:
    xor eax, eax
    ret

// ============================================================================
// shader_by_name(rdi=DefoggerView*, rsi=name_cstr) -> rax=Shader* or 0
// ============================================================================
shader_by_name:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov r8, qword [r12 + DefoggerView.shaders_cnt]
    mov r9, qword [r12 + DefoggerView.shaders_ptr]
    mov r10, qword [r12 + DefoggerView.strings_ptr]
    mov r11, qword [r12 + DefoggerView.strings_size]
    xor ebx, ebx
.sbn_lp:
    cmp rbx, r8
    jae .sbn_nf
    mov eax, dword [r9 + SH_NAME_STR]
    cmp rax, r11
    jae .sbn_nx
    lea rdi, [r10 + rax]
    mov rsi, r13
    call _cstr_eq
    test eax, eax
    jnz .sbn_hit
.sbn_nx:
    add r9, DFG_SHADER_SZ
    inc rbx
    jmp .sbn_lp
.sbn_hit:
    mov rax, r9
    jmp .sbn_ret
.sbn_nf:
    xor eax, eax
.sbn_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// shader_by_host_addr(rdi=DefoggerView*, rsi=section_id, rdx=host_addr) -> rax=Shader* or 0
// Resolves a host binary address inside an emitted shader blob to its Shader*.
// ============================================================================
shader_by_host_addr:
    push rbx
    mov rbx, rdi                // view*
    call addr_to_range
    test rax, rax
    jz .sbha_nf
    // Compute host_range_idx = (Range* - ranges_ptr) / DFG_RANGE_SZ
    sub rax, qword [rbx + DefoggerView.ranges_ptr]
    mov r8, qword [rbx + DefoggerView.shaders_cnt]
    mov r9, qword [rbx + DefoggerView.shaders_ptr]
    xor r10d, r10d
.sbha_lp:
    cmp r10, r8
    jae .sbha_nf
    mov ecx, dword [r9 + SH_HOST_RNG]
    imul r11, rcx, DFG_RANGE_SZ
    cmp r11, rax
    je .sbha_hit
    add r9, DFG_SHADER_SZ
    inc r10
    jmp .sbha_lp
.sbha_hit:
    mov rax, r9
    pop rbx
    ret
.sbha_nf:
    xor eax, eax
    pop rbx
    ret

// ============================================================================
// gpu_addr_to_origin(rdi=DefoggerView*, rsi=shader_id, rdx=byte_off) -> rax=ShaderRange* or 0
// O(log N) binary search over shader_id's sorted SHADER_RANGES slice.
// ============================================================================
gpu_addr_to_origin:
    mov rcx, qword [rdi + DefoggerView.shaders_cnt]
    cmp rsi, rcx
    jae .gto_nf
    imul rax, rsi, DFG_SHADER_SZ
    add rax, qword [rdi + DefoggerView.shaders_ptr]
    mov r8d, dword [rax + SH_RNG_COUNT]
    test r8, r8
    jz .gto_nf
    mov r10d, dword [rax + SH_RNG_START]    // lo = range_start
    lea r11, [r10 + r8]                     // hi = range_start + range_count
    mov r9, qword [rdi + DefoggerView.sh_ranges_ptr]
.gto_bs:
    cmp r10, r11
    jae .gto_nf
    mov rcx, r11
    sub rcx, r10
    shr rcx, 1
    add rcx, r10                            // mid
    imul rax, rcx, DFG_SHRANGE_SZ
    add rax, r9                             // ShaderRange*
    mov r8d, dword [rax + SHRNG_BYTE_OFF]
    cmp rdx, r8
    jb .gto_left
    mov ecx, dword [rax + SHRNG_BYTE_LEN]
    add r8, rcx                             // end = byte_off + byte_len
    cmp rdx, r8
    jb .gto_hit
    // byte_off >= end -> lo = mid + 1
    mov rcx, r11
    sub rcx, r10
    shr rcx, 1
    add r10, rcx
    inc r10
    jmp .gto_bs
.gto_left:
    mov r11, rcx
    jmp .gto_bs
.gto_hit:
    ret
.gto_nf:
    xor eax, eax
    ret

// ============================================================================
// origin_to_gpu_offsets(rdi=DefoggerView*, rsi=shader_id_or_NONE, rdx=file_id, rcx=line,
//                       r8=out_u32*, r9=max_out) -> rax=written
// ============================================================================
origin_to_gpu_offsets:
    push rbx
    push r12
    push r13
    xor eax, eax                            // written = 0
    cmp esi, DFG_NONE
    je .otg_all
    mov r10, qword [rdi + DefoggerView.shaders_cnt]
    cmp rsi, r10
    jae .otg_ret
    imul r10, rsi, DFG_SHADER_SZ
    add r10, qword [rdi + DefoggerView.shaders_ptr]
    mov r11d, dword [r10 + SH_RNG_START]    // cur = range_start
    mov ebx, dword [r10 + SH_RNG_COUNT]
    add rbx, r11                            // end = range_start + range_count
    jmp .otg_scan
.otg_all:
    xor r11d, r11d
    mov rbx, qword [rdi + DefoggerView.sh_ranges_cnt]
.otg_scan:
    mov r12, qword [rdi + DefoggerView.sh_ranges_ptr]
.otg_lp:
    cmp r11, rbx
    jae .otg_ret
    cmp rax, r9
    jae .otg_ret
    imul r13, r11, DFG_SHRANGE_SZ
    add r13, r12
    cmp dword [r13 + SHRNG_FILE_ID], edx
    jne .otg_nx
    cmp dword [r13 + SHRNG_LINE], ecx
    jne .otg_nx
    mov r10d, dword [r13 + SHRNG_BYTE_OFF]
    mov dword [r8 + rax * 4], r10d
    inc rax
.otg_nx:
    inc r11
    jmp .otg_lp
.otg_ret:
    pop r13
    pop r12
    pop rbx
    ret

// ============================================================================
// gpu_reg_lookup(rdi=DefoggerView*, rsi=shader_id, rdx=byte_off, rcx=vreg) -> rax=ShaderReg* or 0
// ============================================================================
gpu_reg_lookup:
    mov r8, qword [rdi + DefoggerView.shaders_cnt]
    cmp rsi, r8
    jae .grl_nf
    imul rax, rsi, DFG_SHADER_SZ
    add rax, qword [rdi + DefoggerView.shaders_ptr]
    mov r8d, dword [rax + SH_REG_START]
    mov r9d, dword [rax + SH_REG_COUNT]
    add r9, r8                              // end index
    mov r10, qword [rdi + DefoggerView.sh_regs_ptr]
.grl_lp:
    cmp r8, r9
    jae .grl_nf
    mov rax, r8
    shl rax, 5                              // * 32 (DFG_SHREG_SZ)
    add rax, r10
    movzx r11d, word [rax + SHREG_VREG]
    cmp r11, rcx
    jne .grl_nx
    mov r11d, dword [rax + SHREG_START_OFF]
    cmp rdx, r11
    jb .grl_nx
    mov r11d, dword [rax + SHREG_END_OFF]
    cmp rdx, r11
    jb .grl_hit
.grl_nx:
    inc r8
    jmp .grl_lp
.grl_hit:
    ret
.grl_nf:
    xor eax, eax
    ret

// ============================================================================
// gpu_origin_set_get(rdi=DefoggerView*, rsi=origin_idx) -> rax=ShaderOrigin* or 0
// ============================================================================
gpu_origin_set_get:
    mov rcx, qword [rdi + DefoggerView.sh_origins_cnt]
    cmp rsi, rcx
    jae .gos_oob
    imul rax, rsi, DFG_SHORIG_SZ
    add rax, qword [rdi + DefoggerView.sh_origins_ptr]
    ret
.gos_oob:
    xor eax, eax
    ret

// ============================================================================
// frame_for_addr(rdi=DefoggerView*, rsi=section_id, rdx=addr) -> rax=Frame* or 0
// Maps current PC to its DFG_TBL_FRAMES record ONLY via an active RANGES
// expansion chain containing EXP_FRAME (kind 9, detail = frame_id).
// ============================================================================
frame_for_addr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi                // view*
    call addr_to_range          // (view, sec, addr) -> Range*
    test rax, rax
    jz .ffa_nf
    mov eax, dword [rax + RNG_EXP_ID]
    mov r13d, eax               // exp_id
    xor r14d, r14d              // depth counter
.ffa_exp_lp:
    test r13, r13
    jz .ffa_nf
    cmp r14, 64
    jae .ffa_nf
    mov rax, qword [r12 + DefoggerView.exps_cnt]
    cmp r13, rax
    jae .ffa_nf
    mov rax, r13
    shl rax, 5                  // * 32 (DFG_EXP_SZ)
    add rax, qword [r12 + DefoggerView.exps_ptr]
    cmp word [rax + EXP_KIND], 9    // EXP_FRAME
    jne .ffa_exp_up
    mov rdx, qword [rax + EXP_DETAIL] // frame_id
    mov r8, qword [r12 + DefoggerView.frames_ptr]
    mov r9, qword [r12 + DefoggerView.frames_cnt]
.ffa_fid_lp:
    test r9, r9
    jz .ffa_nf
    mov eax, dword [r8 + FRM_ID]
    cmp rax, rdx
    je .ffa_hit
    add r8, DFG_FRAME_SZ
    dec r9
    jmp .ffa_fid_lp
.ffa_exp_up:
    mov r13d, dword [rax + EXP_PARENT]
    inc r14
    jmp .ffa_exp_lp
.ffa_hit:
    mov rax, r8
    jmp .ffa_out
.ffa_nf:
    xor eax, eax
.ffa_out:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret


elseif_arch aarch64

// ============================================================================
// Portable AArch64 sidecar reader: parse, get_string, file_get
// ============================================================================
parse:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let res @ abi.ret0
		let view @ abi.s0, buf @ abi.s1, total @ abi.s2, tcnt @ abi.s3, seen @ abi.s4
		let t0 @ abi.t0, t1 @ abi.t1
		let r3 @ abi.arg3, r4 @ abi.arg4, r5 @ abi.arg5
		frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sv_len: u64, sv_i: u64, sv_off: u64, sv_sz: u64), align 16
			view := a0
			buf := a1
			mem64[stack + frame.sv_len] = a2

			// Zero DefoggerView
			t0 = 0
			t1 = 0
			while t0 <u DefoggerView.SIZE do
				r3 = view
				r3 += t0
				mem64[r3] = t1
				t0 += 8
			end

			// Check minimum header size
			t0 = mem64[stack + frame.sv_len]
			if t0 <u DFG_HDR_SIZE then
				res = DFG_ERR_TRUNC
				goto .a64_p_ret
			end

			// Validate magic, version, header_size, reserved0
			t0 = mem32[buf + HDR_MAGIC]
			t1 = 0x5247
			t1 <<= 16
			r3 = 0x4644
			t1 |= r3                    // DFG_MAGIC = 0x52474644
			if t0 ~= t1 then
				res = DFG_ERR_MAGIC
				goto .a64_p_ret
			end
			t0 = mem16[buf + HDR_VERSION]
			if t0 ~= DFG_VERSION then
				res = DFG_ERR_MAGIC
				goto .a64_p_ret
			end
			t0 = mem16[buf + HDR_SIZE_F]
			if t0 ~= DFG_HDR_SIZE then
				res = DFG_ERR_MAGIC
				goto .a64_p_ret
			end
			t0 = mem32[buf + HDR_RESERVED0]
			if t0 ~= 0 then
				res = DFG_ERR_MAGIC
				goto .a64_p_ret
			end

			// Validate total_size: header_size <= total_size <= buf_len
			total = mem64[buf + HDR_TOTAL_SIZE]
			if total <u DFG_HDR_SIZE then
				res = DFG_ERR_TRUNC
				goto .a64_p_ret
			end
			t0 = mem64[stack + frame.sv_len]
			if total >u t0 then
				res = DFG_ERR_TRUNC
				goto .a64_p_ret
			end

			// Store header metadata
			mem64[view + DefoggerView.base] = buf
			mem64[view + DefoggerView.len] = total
			t0 = mem32[buf + HDR_FLAGS]
			t1 = 1
			t1 <<= 31
			t1 -= 1                     // 0x7FFFFFFF
			t0 &= t1
			mem32[view + DefoggerView.flags] = t0
			t0 = mem8[buf + HDR_ARCH]
			mem8[view + DefoggerView.arch] = t0
			t0 = mem8[buf + HDR_BITS]
			mem8[view + DefoggerView.bits] = t0
			t0 = mem8[buf + HDR_ABI]
			mem8[view + DefoggerView.abi] = t0
			t0 = mem8[buf + HDR_OUT_FMT]
			mem8[view + DefoggerView.out_fmt] = t0
			t0 = mem64[buf + HDR_IMAGE_ORG]
			mem64[view + DefoggerView.image_org] = t0
			t0 = mem64[buf + HDR_IMAGE_SIZE]
			mem64[view + DefoggerView.image_size] = t0

			// Validate table_count and directory bounds
			tcnt = mem32[buf + HDR_TBL_CNT]
			if tcnt >u 64 then
				res = DFG_ERR_DIR
				goto .a64_p_ret
			end
			t0 = tcnt
			t0 <<= 5
			t0 += DFG_HDR_SIZE
			if t0 >u total then
				res = DFG_ERR_DIR
				goto .a64_p_ret
			end

			// Walk directory entries
			seen = 0
			t0 = 0
			mem64[stack + frame.sv_i] = t0
			while t0 <u tcnt do
				t1 = t0
				t1 <<= 5
				t1 += DFG_HDR_SIZE
				r3 = buf
				r3 += t1                    // DirEntry*
				r4 = mem64[r3 + DIR_OFFSET]
				r5 = mem64[r3 + DIR_SIZE]
				mem64[stack + frame.sv_off] = r4
				mem64[stack + frame.sv_sz] = r5
				// Overflow-safe bounds check: off + sz <= total
				t0 = r4
				t0 += r5
				if t0 <u r4 then
					res = DFG_ERR_DIR
					goto .a64_p_ret
				end
				if t0 >u total then
					res = DFG_ERR_DIR
					goto .a64_p_ret
				end
				t0 = mem32[r3 + DIR_KIND]
				if t0 == 0 then
					res = DFG_ERR_DIR
					goto .a64_p_ret
				end
				if t0 >u 15 then
					t1 = mem32[r3 + DIR_FLAGS]
					if t1 ~= 0 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					goto .a64_dir_nx
				end
				// Duplicate kind check: t1 = 1 << kind (kind in 1..15)
				t1 = 1
				r4 = 0
				while r4 <u t0 do
					t1 <<= 1
					r4 += 1
				end
				r4 = seen
				r4 &= t1
				if r4 ~= 0 then
					res = DFG_ERR_DIR
					goto .a64_p_ret
				end
				seen |= t1

				// r4 = payload_ptr, r5 = count, t1 = entry_size, r3 = size
				r4 = mem64[stack + frame.sv_off]
				r4 += buf
				r5 = mem32[r3 + DIR_COUNT]
				t1 = mem32[r3 + DIR_ENTRY_SIZE]
				r3 = mem64[stack + frame.sv_sz]

				match t0
				when DFG_TBL_STRINGS then
					if t1 ~= 0 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.strings_ptr] = r4
					mem64[view + DefoggerView.strings_size] = r3
				when DFG_TBL_FILES then
					if t1 ~= DFG_FILE_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.files_ptr] = r4
					mem64[view + DefoggerView.files_cnt] = r5
				when DFG_TBL_REGIONS then
					if t1 ~= DFG_REGION_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.regions_ptr] = r4
					mem64[view + DefoggerView.regions_cnt] = r5
				when DFG_TBL_EXPANSIONS then
					if t1 ~= DFG_EXP_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.exps_ptr] = r4
					mem64[view + DefoggerView.exps_cnt] = r5
				when DFG_TBL_RANGES then
					if t1 ~= DFG_RANGE_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.ranges_ptr] = r4
					mem64[view + DefoggerView.ranges_cnt] = r5
				when DFG_TBL_RESERVATIONS then
					if t1 ~= DFG_RESV_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.resv_ptr] = r4
					mem64[view + DefoggerView.resv_cnt] = r5
				when DFG_TBL_SYMBOLS then
					if t1 ~= DFG_SYM_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.syms_ptr] = r4
					mem64[view + DefoggerView.syms_cnt] = r5
				when DFG_TBL_CONTRACTS then
					if t1 ~= DFG_CONTRACT_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.contracts_ptr] = r4
					mem64[view + DefoggerView.contracts_cnt] = r5
				when DFG_TBL_FRAMES then
					if t1 ~= DFG_FRAME_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.frames_ptr] = r4
					mem64[view + DefoggerView.frames_cnt] = r5
				when DFG_TBL_SECTIONS then
					if t1 ~= DFG_SECTION_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.secs_ptr] = r4
					mem64[view + DefoggerView.secs_cnt] = r5
				when DFG_TBL_SHADERS then
					if t1 ~= DFG_SHADER_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.shaders_ptr] = r4
					mem64[view + DefoggerView.shaders_cnt] = r5
				when DFG_TBL_SHADER_RANGES then
					if t1 ~= DFG_SHRANGE_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.sh_ranges_ptr] = r4
					mem64[view + DefoggerView.sh_ranges_cnt] = r5
				when DFG_TBL_SHADER_REGS then
					if t1 ~= DFG_SHREG_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.sh_regs_ptr] = r4
					mem64[view + DefoggerView.sh_regs_cnt] = r5
				when DFG_TBL_SHADER_ORIGINS then
					if t1 ~= DFG_SHORIG_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.sh_origins_ptr] = r4
					mem64[view + DefoggerView.sh_origins_cnt] = r5
				when DFG_TBL_HYDRO_LOCALS then
					if t1 ~= DFG_HYDRO_LOCAL_SZ then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					t0 = r5
					t0 *= t1
					if t0 ~= r3 then
						res = DFG_ERR_DIR
						goto .a64_p_ret
					end
					mem64[view + DefoggerView.hydro_locals_ptr] = r4
					mem64[view + DefoggerView.hydro_locals_cnt] = r5
				end
.a64_dir_nx:
				t0 = mem64[stack + frame.sv_i]
				t0 += 1
				mem64[stack + frame.sv_i] = t0
			end

			// Required tables mask: bits 1,2,3,4,5,7 = 0xBE
			t0 = seen
			t1 = 0xBE
			t0 &= t1
			if t0 ~= 0xBE then
				res = DFG_ERR_REQUIRED
				goto .a64_p_ret
			end

			// Validate STRINGS: size >= 1, first byte == 0, last byte == 0
			t0 = mem64[view + DefoggerView.strings_size]
			if t0 == 0 then
				res = DFG_ERR_STRINGS
				goto .a64_p_ret
			end
			r3 = mem64[view + DefoggerView.strings_ptr]
			t1 = mem8[r3]
			if t1 ~= 0 then
				res = DFG_ERR_STRINGS
				goto .a64_p_ret
			end
			r4 = r3
			r4 += t0
			r4 -= 1
			t1 = mem8[r4]
			if t1 ~= 0 then
				res = DFG_ERR_STRINGS
				goto .a64_p_ret
			end

			// Validate EXPANSIONS DAG: exp[0].parent == 0, exp[i].parent < i
			r3 = mem64[view + DefoggerView.exps_cnt]
			if r3 ~= 0 then
				r4 = mem64[view + DefoggerView.exps_ptr]
				t0 = mem32[r4 + EXP_PARENT]
				if t0 ~= 0 then
					res = DFG_ERR_EXPANSION
					goto .a64_p_ret
				end
				t0 = 1
				while t0 <u r3 do
					t1 = t0
					t1 <<= 5
					r5 = r4
					r5 += t1
					t1 = mem32[r5 + EXP_PARENT]
					if t1 >=u t0 then
						res = DFG_ERR_EXPANSION
						goto .a64_p_ret
					end
					t0 += 1
				end
			end

			// Validate RANGES: contiguous partition of [0, image_size), size > 0
			r3 = mem64[view + DefoggerView.ranges_cnt]
			r4 = mem64[view + DefoggerView.ranges_ptr]
			r5 = 0                          // cursor
			t0 = 0                          // i
			while t0 <u r3 do
				t1 = mem64[r4 + RNG_FOFF]
				if t1 ~= r5 then
					res = DFG_ERR_RANGES
					goto .a64_p_ret
				end
				t1 = mem32[r4 + RNG_SIZE]
				if t1 == 0 then
					res = DFG_ERR_RANGES
					goto .a64_p_ret
				end
				t1 += r5
				if t1 <u r5 then
					res = DFG_ERR_RANGES
					goto .a64_p_ret
				end
				r5 = t1
				r4 += DFG_RANGE_SZ
				t0 += 1
			end
			t0 = mem64[view + DefoggerView.image_size]
			if r5 ~= t0 then
				res = DFG_ERR_RANGES
				goto .a64_p_ret
			end

			// Validate optional GPU shader tables consistency (if SHADERS empty, SHADER_RANGES & SHADER_REGS must be empty)
			r3 = mem64[view + DefoggerView.shaders_cnt]
			if r3 == 0 then
				t0 = mem64[view + DefoggerView.sh_ranges_cnt]
				t1 = mem64[view + DefoggerView.sh_regs_cnt]
				t0 |= t1
				if t0 ~= 0 then
					res = DFG_ERR_SHADERS
					goto .a64_p_ret
				end
			end

			// Check whether SYMBOLS is sorted by SYM_ADDR
			r3 = mem64[view + DefoggerView.syms_cnt]
			if r3 ~= 0 then
				r4 = mem64[view + DefoggerView.syms_ptr]
				r5 = mem64[r4 + SYM_ADDR]
				t0 = 1
				while t0 <u r3 do
					r4 += DFG_SYM_SZ
					t1 = mem64[r4 + SYM_ADDR]
					if t1 <u r5 then
						goto .a64_syms_unsorted
					end
					r5 = t1
					t0 += 1
				end
				t0 = mem32[view + DefoggerView.flags]
				t1 = 1
				t1 <<= 31                   // DFG_VFLG_SYMS_SORTED = 0x80000000
				t0 |= t1
				mem32[view + DefoggerView.flags] = t0
.a64_syms_unsorted:
			end

			res = DFG_OK
.a64_p_ret:
		end
		ret
	end

get_string:
	do
		let view @ abi.arg0, str_off @ abi.arg1, res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[view + DefoggerView.strings_size]
		if str_off >=u t0 then
			res = 0
			ret
		end
		t1 = mem64[view + DefoggerView.strings_ptr]
		res := t1
		res += str_off
		ret
	end

file_get:
	do
		let view @ abi.arg0, fid @ abi.arg1, res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[view + DefoggerView.files_cnt]
		if fid >=u t0 then
			res = 0
			ret
		end
		t0 = fid
		t0 <<= 5                    // * 32
		t1 = fid
		t1 <<= 4                    // * 16
		t0 += t1                    // * 48 (DFG_FILE_SZ)
		t1 = mem64[view + DefoggerView.files_ptr]
		res := t1
		res += t0
		ret
	end

end

// ============================================================================
// Portable Hydro local variable provenance queries (x86-64 + AArch64)
// ============================================================================

// hydro_local_at(view: DefoggerView*, idx: u64) -> HydroLocal* or 0
hydro_local_at:
	do
		let view @ abi.arg0, idx @ abi.arg1, res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[view + DefoggerView.hydro_locals_cnt]
		if idx >=u t0 then
			res = 0
			ret
		end
		t0 = idx
		t0 <<= 5                    // * 32
		t1 = idx
		t1 <<= 3                    // * 8
		t0 += t1                    // * 40 (DFG_HYDRO_LOCAL_SZ)
		t1 = mem64[view + DefoggerView.hydro_locals_ptr]
		res := t1
		res += t0
		ret
	end

// hydro_locals_for_sym(view: DefoggerView*, sym_id: u32, out_first_idx: u64*) -> count: u64
// Counts all HydroLocal entries owned by sym_id. If out_first_idx ~= 0, writes the
// first matching table index (or DFG_NONE if count == 0).
hydro_locals_for_sym:
	do
		let view @ abi.arg0, sym_id @ abi.arg1, out_first @ abi.arg2
		let res @ abi.ret0
		let cur @ abi.s0, cnt @ abi.s1
		let idx @ abi.t0, found @ abi.t1, first @ abi.arg3
		frame save abi.s0, abi.s1, align 16
			cur = mem64[view + DefoggerView.hydro_locals_ptr]
			cnt = mem64[view + DefoggerView.hydro_locals_cnt]
			idx = 0
			found = 0
			first = 1
			first <<= 32
			first -= 1                  // DFG_NONE (0xFFFFFFFF)
			while idx <u cnt do
				res = mem32[cur + HLOC_SYM_ID]
				if res == sym_id then
					if found == 0 then
						first = idx
					end
					found += 1
				end
				cur += DFG_HYDRO_LOCAL_SZ
				idx += 1
			end
			if out_first ~= 0 then
				mem64[out_first] = first
			end
			res := found
		end
		ret
	end


// ============================================================================
// Portable static frame metadata queries (x86-64 + AArch64)
// ============================================================================

// frame_get(view: DefoggerView*, idx: u64) -> Frame* or 0
frame_get:
	do
		let view @ abi.arg0, idx @ abi.arg1, res @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		t0 = mem64[view + DefoggerView.frames_cnt]
		if idx >=u t0 then
			res = 0
			ret
		end
		t0 = idx
		t0 <<= 5
		t1 = idx
		t1 <<= 4
		t0 += t1                    // * 48 (DFG_FRAME_SZ)
		t1 = mem64[view + DefoggerView.frames_ptr]
		res := t1
		res += t0
		ret
	end

// frame_for_sym(view: DefoggerView*, sym_id: u32) -> Frame* or 0
frame_for_sym:
	do
		let view @ abi.arg0, sym_id @ abi.arg1, res @ abi.ret0
		let cur @ abi.s0, cnt @ abi.s1, idx @ abi.s2
		let t0 @ abi.t0
		frame save abi.s0, abi.s1, abi.s2, align 16
			cur = mem64[view + DefoggerView.frames_ptr]
			cnt = mem64[view + DefoggerView.frames_cnt]
			idx = 0
			res = 0
			while idx <u cnt do
				t0 = mem32[cur + FRM_SYM_ID]
				if t0 == sym_id then
					res = cur
					goto .ffs_done
				end
				cur += DFG_FRAME_SZ
				idx += 1
			end
		.ffs_done:
		end
		ret
	end


end
