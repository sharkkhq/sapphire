// Isolated ELF64 Relocatable Object (ET_REL) Serializer (written in AArch64 assembly)
// Matches src/elf64_obj.c byte-for-byte.

// Standard ELF64 AArch64 relocation types
R_AARCH64_NONE                  = 0
R_AARCH64_ABS64                 = 257
R_AARCH64_ABS32                 = 258
R_AARCH64_PREL32                = 261
R_AARCH64_LD_PREL_LO19          = 273
R_AARCH64_ADR_PREL_LO21         = 274
R_AARCH64_ADR_PREL_PG_HI21      = 275
R_AARCH64_ADD_ABS_LO12_NC       = 277
R_AARCH64_LDST8_ABS_LO12_NC     = 278
R_AARCH64_TSTBR14               = 279
R_AARCH64_CONDBR19              = 280
R_AARCH64_JUMP26                = 282
R_AARCH64_CALL26                = 283
R_AARCH64_LDST16_ABS_LO12_NC    = 284
R_AARCH64_LDST32_ABS_LO12_NC    = 285
R_AARCH64_LDST64_ABS_LO12_NC    = 286
R_AARCH64_LDST128_ABS_LO12_NC   = 299
R_AARCH64_ADR_GOT_PAGE          = 311
R_AARCH64_LD64_GOT_LO12_NC      = 312
R_AARCH64_TLSLE_ADD_TPREL_HI12  = 549
R_AARCH64_TLSLE_ADD_TPREL_LO12_NC = 551

// Standard ELF64 x86-64 relocation types
R_X86_64_NONE     = 0
R_X86_64_64       = 1
R_X86_64_PC32     = 2
R_X86_64_PLT32    = 4
R_X86_64_GOTPCREL = 9
R_X86_64_32       = 10
R_X86_64_32S      = 11
R_X86_64_TPOFF32  = 23

// Internal ELF64 constants
ET_REL       = 1
EM_X86_64    = 62
EM_AARCH64   = 183

SHT_NULL     = 0
SHT_PROGBITS = 1
SHT_SYMTAB   = 2
SHT_STRTAB   = 3
SHT_RELA     = 4
SHT_NOBITS   = 8

SHF_WRITE     = 1
SHF_ALLOC     = 2
SHF_EXECINSTR = 4
SHF_INFO_LINK = 0x40

SHN_UNDEF = 0
SHN_ABS   = 0xfff1

STB_LOCAL  = 0
STB_GLOBAL = 1
STB_WEAK   = 2

STT_NOTYPE  = 0
STT_OBJECT  = 1
STT_FUNC    = 2
STT_SECTION = 3

STV_DEFAULT = 0
STV_HIDDEN  = 2

// ElfSec layout (96 bytes)
ES_NAME    = 0
ES_TYPE    = 8
ES_FLAGS   = 16
ES_ADDR    = 24
ES_OFFSET  = 32
ES_SIZE_B  = 40
ES_LINK    = 48
ES_INFO    = 56
ES_ALIGN   = 64
ES_ENTSIZE = 72
ES_DATA    = 80
ES_DLEN    = 88
ES_STRUCT_SIZE = 96

// Simple growable buffer header (24 bytes): [0]=ptr, [8]=len, [16]=cap
BB_PTR  = 0
BB_LEN  = 8
BB_CAP  = 16
BB_SIZE = 24

align 4
// bb_init(x0=bb*, x1=cap)
bb_init:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, x1
    bl sys.alloc
    str x0,  [x19, BB_PTR]
    str xzr, [x19, BB_LEN]
    str x20, [x19, BB_CAP]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// bb_push_u8(x0=bb*, x1=val)
bb_push_u8:
    ldr x2, [x0, BB_PTR]
    ldr x3, [x0, BB_LEN]
    strb w1, [x2, x3]
    add x3, x3, 1
    str x3, [x0, BB_LEN]
    ret

// bb_push_u16(x0=bb*, x1=val)
bb_push_u16:
    ldr x2, [x0, BB_PTR]
    ldr x3, [x0, BB_LEN]
    strb w1, [x2, x3]
    lsr x4, x1, 8
    add x5, x3, 1
    strb w4, [x2, x5]
    add x3, x3, 2
    str x3, [x0, BB_LEN]
    ret

// bb_push_u32(x0=bb*, x1=val)
bb_push_u32:
    ldr x2, [x0, BB_PTR]
    ldr x3, [x0, BB_LEN]
    mov x4, 0
.b32_l:
    cmp x4, 4
    b.ge .b32_d
    add x5, x3, x4
    strb w1, [x2, x5]
    lsr x1, x1, 8
    add x4, x4, 1
    b .b32_l
.b32_d:
    add x3, x3, 4
    str x3, [x0, BB_LEN]
    ret

// bb_push_u64(x0=bb*, x1=val)
bb_push_u64:
    ldr x2, [x0, BB_PTR]
    ldr x3, [x0, BB_LEN]
    mov x4, 0
.b64_l:
    cmp x4, 8
    b.ge .b64_d
    add x5, x3, x4
    strb w1, [x2, x5]
    lsr x1, x1, 8
    add x4, x4, 1
    b .b64_l
.b64_d:
    add x3, x3, 8
    str x3, [x0, BB_LEN]
    ret

// strtab_add(x0=bb*, x1=cstr) -> x0=offset
strtab_add:
    cbz x1, .sa_z
    ldrb w2, [x1]
    cbz w2, .sa_z
    ldr x3, [x0, BB_PTR]
    ldr x4, [x0, BB_LEN]
    mov x5, x4                  // start off
.sa_l:
    ldrb w2, [x1], 1
    strb w2, [x3, x4]
    add x4, x4, 1
    cbnz w2, .sa_l
    str x4, [x0, BB_LEN]
    mov x0, x5
    ret
.sa_z:
    mov x0, 0
    ret

// strtab_add_dot(x0=bb*, x1=prefix_cstr, x2=name_cstr) -> x0=offset
// Appends prefix_cstr (if name doesn't already start with '.') followed by name_cstr + NUL
strtab_add_dot:
    ldr x3, [x0, BB_PTR]
    ldr x4, [x0, BB_LEN]
    mov x5, x4                  // start off
    // Copy prefix_cstr
.sad_p:
    ldrb w6, [x1], 1
    cbz w6, .sad_n
    strb w6, [x3, x4]
    add x4, x4, 1
    b .sad_p
.sad_n:
    ldrb w6, [x2], 1
    strb w6, [x3, x4]
    add x4, x4, 1
    cbnz w6, .sad_n
    str x4, [x0, BB_LEN]
    mov x0, x5
    ret

// push_sym(x0=bb*, x1=st_name, x2=st_info, x3=st_other, x4=st_shndx, x5=st_value, x6=st_size)
push_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x3
    mov x21, x4
    mov x22, x5
    str x6, [sp, -16]!
    str x2, [sp, 8]
    bl bb_push_u32              // st_name
    mov x0, x19
    ldr x1, [sp, 8]
    bl bb_push_u8               // st_info
    mov x0, x19
    mov x1, x20
    bl bb_push_u8               // st_other
    mov x0, x19
    mov x1, x21
    bl bb_push_u16              // st_shndx
    mov x0, x19
    mov x1, x22
    bl bb_push_u64              // st_value
    mov x0, x19
    ldr x1, [sp], 16
    bl bb_push_u64              // st_size
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// out_align(x0=align)
out_align:
    stp x29, x30, [sp, -16]!
    cmp x0, 1
    b.le .oa_d
    ldr x1, [x28, sapphire.ST_OUT_LEN]
    sub x2, x0, 1
    and x3, x1, x2
    cbz x3, .oa_d
    sub x1, x0, x3
    mov x0, 0
    bl sys.out_fill
.oa_d:
    ldp x29, x30, [sp], 16
    ret

// meta_to_info(x0=obj_meta, x1=force_local) -> x0=st_info, x1=st_other
meta_to_info:
    // obj_meta: bit0=exported, bits1..2=bind, bit3=vis, bits4..5=sym_type
    lsr x2, x0, 4
    and x2, x2, 3               // sym_type (0=NOTYPE,1=OBJECT,2=FUNC matches ELF STT_*!)
    mov x3, STB_LOCAL
    cbnz x1, .mti_v
    lsr x3, x0, 1
    and x3, x3, 3               // bind (0=LOCAL,1=GLOBAL,2=WEAK matches ELF STB_*!)
.mti_v:
    lsl x4, x3, 4
    orr x4, x4, x2              // st_info
    mov x5, STV_DEFAULT
    cbnz x1, .mti_ret
    tbz x0, 3, .mti_ret
    mov x5, STV_HIDDEN
.mti_ret:
    mov x0, x4
    mov x1, x5
    ret

// ---- Main Serializer: write_object() -> x0=ok(1/0) (writes ELF64 ET_REL into ST_OUT_BUF) ----
write_object:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Local frame (144 bytes):
    //   +0..23   : shstrtab (BB)
    //   +24..47  : strtab   (BB)
    //   +48..71  : symtab   (BB)
    //   +72      : secs_ptr (up to 512 sections * 96 = 49152)
    //   +80      : sec_len
    //   +88      : reg_to_shndx (u64[REG_MAX])
    //   +96      : reg_sec_sym  (u64[REG_MAX])
    //   +104     : sym_to_elf   (u64[sym_len+1])
    //   +112     : symtab_shndx
    //   +120     : sym_count
    //   +128     : first_nonlocal
    sub sp, sp, 144

    add x0, sp, 0
    mov x1, 65536
    bl bb_init
    add x0, sp, 24
    mov x1, 262144
    bl bb_init
    add x0, sp, 48
    mov x1, 524288
    bl bb_init
    // Leading NUL byte in shstrtab and strtab
    add x0, sp, 0
    mov x1, 0
    bl bb_push_u8
    add x0, sp, 24
    mov x1, 0
    bl bb_push_u8

    // Allocate secs array (512 * 96)
    mov x0, 512 * ES_STRUCT_SIZE
    bl sys.alloc
    str x0, [sp, 72]
    mov x1, 1                   // sec 0 = SHT_NULL (already zeroed by sys.alloc)
    str x1, [sp, 80]

    // Allocate index maps
    ldr x19, [x28, sapphire.ST_REG_LEN]
    add x0, x19, 1
    lsl x0, x0, 3
    bl sys.alloc
    str x0, [sp, 88]            // reg_to_shndx
    mov x1, 0
    mov x2, -1
.init_r2s:
    cmp x1, x19
    b.ge .init_r2s_d
    str x2, [x0, x1, lsl 3]
    add x1, x1, 1
    b .init_r2s
.init_r2s_d:
    add x0, x19, 1
    lsl x0, x0, 3
    bl sys.alloc
    str x0, [sp, 96]            // reg_sec_sym

    ldr x20, [x28, sapphire.ST_SYM_LEN]
    add x0, x20, 1
    lsl x0, x0, 3
    bl sys.alloc
    str x0, [sp, 104]           // sym_to_elf

    // ==== 1. User emitted regions -> ELF sections ====
    mov x21, 0                  // ri
.rsec_loop:
    cmp x21, x19
    b.ge .rsec_done
    mov x0, x21
    bl core.reg_ptr
    mov x22, x0                 // RegRec*
    ldr x4, [x22, sapphire.RG_EMITTED]
    cbz x4, .rsec_nx

    // Section name: r->name if starts with '.', else "." + r->name
    ldr x2, [x22, sapphire.RG_NAME]
    ldrb w5, [x2]
    cmp w5, '.'
    b.eq .rsec_raw_nm
    add x0, sp, 0
    adr x1, s_dot
    bl strtab_add_dot
    b .rsec_got_nm
.rsec_raw_nm:
    add x0, sp, 0
    mov x1, x2
    bl strtab_add
.rsec_got_nm:
    mov x23, x0                 // sh_name

    // Map explicit region attributes -> sh_flags (never infer from names!)
    ldr x5, [x22, sapphire.RG_ATTRS]
    mov x24, 0
    tbz x5, 1, .rf_a            // REG_ATTR_WRITE = 2 (bit 1)
    orr x24, x24, SHF_WRITE
.rf_a:
    tbz x5, 0, .rf_x            // REG_ATTR_ALLOC = 1 (bit 0)
    orr x24, x24, SHF_ALLOC
.rf_x:
    tbz x5, 2, .rf_nb           // REG_ATTR_EXEC  = 4 (bit 2)
    orr x24, x24, SHF_EXECINSTR
.rf_nb:
    mov x25, SHT_PROGBITS
    mov x6, SHT_NOBITS
    tst x5, sapphire.REG_ATTR_NOBITS
    csel x25, x6, x25, ne

    // Append ElfSec
    ldr x26, [sp, 80]           // shndx = sec_len
    add x7, x26, 1
    str x7, [sp, 80]
    ldr x7, [sp, 88]
    str x26, [x7, x21, lsl 3]   // reg_to_shndx[ri] = shndx

    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x26, x8, x7        // &secs[shndx]
    str x23, [x7, ES_NAME]
    str x25, [x7, ES_TYPE]
    str x24, [x7, ES_FLAGS]
    ldr x8, [x22, sapphire.RG_DATA_LEN]
    str x8,  [x7, ES_SIZE_B]
    ldr x8, [x22, sapphire.RG_ALIGN]
    mov x9, 1
    cmp x8, 0
    csel x8, x9, x8, eq
    str x8,  [x7, ES_ALIGN]
    ldr x8, [x22, sapphire.RG_DATA_BUF]
    str x8,  [x7, ES_DATA]
    ldr x8, [x22, sapphire.RG_DATA_LEN]
    str x8,  [x7, ES_DLEN]
.rsec_nx:
    add x21, x21, 1
    b .rsec_loop

.rsec_done:
    // ==== 2. .note.GNU-stack ====
    add x0, sp, 0
    adr x1, s_gnu_stack
    bl strtab_add
    ldr x26, [sp, 80]
    add x7, x26, 1
    str x7, [sp, 80]
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x26, x8, x7
    str x0,  [x7, ES_NAME]
    mov x8, SHT_PROGBITS
    str x8,  [x7, ES_TYPE]
    mov x8, 1
    str x8,  [x7, ES_ALIGN]

    // ==== 3. Build .symtab ====
    // Symbol 0: STN_UNDEF
    add x0, sp, 48
    mov x1, 0
    mov x2, 0
    mov x3, 0
    mov x4, 0
    mov x5, 0
    mov x6, 0
    bl push_sym
    mov x26, 1                  // sym_count = 1

    // Local STT_SECTION symbols for each emitted region
    mov x21, 0
.ssec_loop:
    cmp x21, x19
    b.ge .ssec_done
    ldr x7, [sp, 88]
    ldr x22, [x7, x21, lsl 3]   // shndx
    cmp x22, 0
    b.lt .ssec_nx
    ldr x7, [sp, 96]
    str x26, [x7, x21, lsl 3]   // reg_sec_sym[ri] = sym_count
    add x26, x26, 1
    add x0, sp, 48
    mov x1, 0
    mov x2, (STB_LOCAL << 4) | STT_SECTION
    mov x3, STV_DEFAULT
    mov x4, x22
    mov x5, 0
    mov x6, 0
    bl push_sym
.ssec_nx:
    add x21, x21, 1
    b .ssec_loop

.ssec_done:
    // Local defined ordinary labels (non-exported SYM_LABEL in emitted regions)
    mov x21, 0                  // si
.sloc_loop:
    cmp x21, x20
    b.ge .sloc_done
    mov x0, x21
    bl core.sym_ptr
    mov x22, x0
    ldr x4, [x22, sapphire.SM_KIND]
    cbnz x4, .sloc_nx           // SYM_LABEL == 0
    ldr x4, [x22, sapphire.SM_OBJ_META]
    tbnz x4, 0, .sloc_nx        // exported -> later
    ldr x5, [x22, sapphire.SM_REG_IDX]
    cmp x5, 0
    b.lt .sloc_nx
    ldr x7, [sp, 88]
    ldr x23, [x7, x5, lsl 3]    // shndx
    cmp x23, 0
    b.lt .sloc_nx
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0                 // st_name
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 1                   // force_local
    bl meta_to_info
    mov x2, x0
    mov x3, x1
    add x0, sp, 48
    mov x1, x24
    mov x4, x23
    ldr x5, [x22, sapphire.SM_ADDR]
    ldr x6, [x22, sapphire.SM_SYM_SIZE]
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
.sloc_nx:
    add x21, x21, 1
    b .sloc_loop

.sloc_done:
    str x26, [sp, 128]          // first_nonlocal

    // Exported defined symbols (SYM_LABEL, SYM_CONST, or SYM_ALIAS)
    mov x21, 0
.sexp_loop:
    cmp x21, x20
    b.ge .sexp_done
    mov x0, x21
    bl core.sym_ptr
    mov x22, x0
    ldr x4, [x22, sapphire.SM_OBJ_META]
    tbz x4, 0, .sexp_nx
    ldr x5, [x22, sapphire.SM_KIND]
    cmp x5, sapphire.SYM_ALIAS
    b.eq .sexp_alias
    cbz x5, .sexp_lbl           // SYM_LABEL == 0
    cmp x5, sapphire.SYM_CONST
    b.ne .sexp_nx
    // Exported SYM_CONST -> SHN_ABS
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 0
    bl meta_to_info
    mov x2, x0
    mov x3, x1
    add x0, sp, 48
    mov x1, x24
    mov x4, SHN_ABS
    ldr x5, [x22, sapphire.SM_CACHE_LO]
    mov x6, 0
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
    b .sexp_nx
.sexp_alias:
    // Exported SYM_ALIAS -> emit section-relative symbol using alias name/meta and canonical target's section/offset/size
    mov x0, x21
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .sexp_nx
    bl core.sym_ptr
    mov x25, x0                 // target Symbol*
    ldr x5, [x25, sapphire.SM_KIND]
    cmp x5, sapphire.SYM_CONST
    b.eq .sexp_alias_const
    cbnz x5, .sexp_nx           // must resolve to SYM_LABEL
    ldr x5, [x25, sapphire.SM_REG_IDX]
    cmp x5, 0
    b.lt .sexp_nx
    ldr x7, [sp, 88]
    ldr x23, [x7, x5, lsl 3]
    cmp x23, 0
    b.lt .sexp_nx
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 0
    bl meta_to_info
    mov x2, x0
    mov x3, x1
    add x0, sp, 48
    mov x1, x24
    mov x4, x23
    ldr x5, [x25, sapphire.SM_ADDR]
    ldr x6, [x25, sapphire.SM_SYM_SIZE]
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
    b .sexp_nx
.sexp_alias_const:
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 0
    bl meta_to_info
    mov x2, x0
    mov x3, x1
    add x0, sp, 48
    mov x1, x24
    mov x4, SHN_ABS
    ldr x5, [x25, sapphire.SM_CACHE_LO]
    mov x6, 0
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
    b .sexp_nx
.sexp_lbl:
    ldr x5, [x22, sapphire.SM_REG_IDX]
    cmp x5, 0
    b.lt .sexp_nx
    ldr x7, [sp, 88]
    ldr x23, [x7, x5, lsl 3]
    cmp x23, 0
    b.lt .sexp_nx
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 0
    bl meta_to_info
    mov x2, x0
    mov x3, x1
    add x0, sp, 48
    mov x1, x24
    mov x4, x23
    ldr x5, [x22, sapphire.SM_ADDR]
    ldr x6, [x22, sapphire.SM_SYM_SIZE]
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
.sexp_nx:
    add x21, x21, 1
    b .sexp_loop

.sexp_done:
    // External undefined symbols (SYM_EXTERN)
    mov x21, 0
.sext_loop:
    cmp x21, x20
    b.ge .sext_done
    mov x0, x21
    bl core.sym_ptr
    mov x22, x0
    ldr x4, [x22, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_EXTERN
    b.ne .sext_nx
    add x0, sp, 24
    ldr x1, [x22, sapphire.SM_NAME]
    bl strtab_add
    mov x24, x0
    ldr x0, [x22, sapphire.SM_OBJ_META]
    mov x1, 0
    bl meta_to_info
    mov x2, x0
    add x0, sp, 48
    mov x1, x24
    mov x3, STV_DEFAULT
    mov x4, SHN_UNDEF
    mov x5, 0
    mov x6, 0
    bl push_sym
    ldr x7, [sp, 104]
    str x26, [x7, x21, lsl 3]
    add x26, x26, 1
.sext_nx:
    add x21, x21, 1
    b .sext_loop

.sext_done:
    // Reserve .symtab and .strtab section headers
    ldr x25, [sp, 80]           // symtab_shndx
    str x25, [sp, 112]
    add x26, x25, 1             // strtab_shndx
    add x7, x25, 2
    str x7, [sp, 80]

    add x0, sp, 0
    adr x1, s_symtab
    bl strtab_add
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x25, x8, x7
    str x0,  [x7, ES_NAME]
    mov x8, SHT_SYMTAB
    str x8,  [x7, ES_TYPE]
    ldr x8, [sp, 48 + BB_LEN]
    str x8,  [x7, ES_SIZE_B]
    str x8,  [x7, ES_DLEN]
    ldr x8, [sp, 48 + BB_PTR]
    str x8,  [x7, ES_DATA]
    str x26, [x7, ES_LINK]
    ldr x8, [sp, 128]           // first_nonlocal
    str x8,  [x7, ES_INFO]
    mov x8, 8
    str x8,  [x7, ES_ALIGN]
    mov x8, 24
    str x8,  [x7, ES_ENTSIZE]

    add x0, sp, 0
    adr x1, s_strtab
    bl strtab_add
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x26, x8, x7
    str x0,  [x7, ES_NAME]
    mov x8, SHT_STRTAB
    str x8,  [x7, ES_TYPE]
    ldr x8, [sp, 24 + BB_LEN]
    str x8,  [x7, ES_SIZE_B]
    str x8,  [x7, ES_DLEN]
    ldr x8, [sp, 24 + BB_PTR]
    str x8,  [x7, ES_DATA]
    mov x8, 1
    str x8,  [x7, ES_ALIGN]

    // ==== 4. .rela.<sec> sections ====
    mov x21, 0                  // ri
.rel_rloop:
    cmp x21, x19
    b.ge .rel_done
    mov x0, x21
    bl core.reg_ptr
    mov x22, x0
    ldr x4, [x22, sapphire.RG_EMITTED]
    cbz x4, .rel_rnx
    ldr x23, [x22, sapphire.RG_RELOC_LEN]
    cbz x23, .rel_rnx

    // Allocate RELA buffer (reloc_len * 24 bytes)
    mov x4, 24
    mul x0, x23, x4
    bl sys.alloc
    mov x24, x0                 // rbuf_ptr
    mov x25, 0                  // rbuf_off
    mov x26, 0                  // k
.rel_kloop:
    cmp x26, x23
    b.ge .rel_kdone
    ldr x4, [x22, sapphire.RG_RELOCS]
    mov x5, sapphire.OR_SIZE
    madd x27, x26, x5, x4       // ObjReloc*
    ldr x0, [x27, sapphire.OR_SYM]
    bl core.sym_ptr
    mov x6, x0                  // Symbol*
    ldr x7, [x6, sapphire.SM_KIND]
    ldr x8, [x6, sapphire.SM_OBJ_META]
    ldr x9, [x27, sapphire.OR_ADDEND]
    cmp x7, sapphire.SYM_EXTERN
    b.eq .rel_direct
    tbnz x8, 0, .rel_direct     // exported
    cmp x7, sapphire.SYM_ALIAS
    b.ne .rel_local
    ldr x0, [x27, sapphire.OR_SYM]
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .rel_err_unpl
    bl core.sym_ptr
    mov x6, x0
.rel_local:
    // Local symbol -> STT_SECTION + (sym.addr + rel.addend)
    ldr x10, [x6, sapphire.SM_REG_IDX]
    cmp x10, 0
    b.lt .rel_err_unpl
    ldr x11, [sp, 96]
    ldr x12, [x11, x10, lsl 3]  // elf_sym = region_sec_sym[ts->region_idx]
    cbz x12, .rel_err_unpl
    ldr x13, [x6, sapphire.SM_ADDR]
    add x9, x9, x13             // adj_addend
    b .rel_emit
.rel_direct:
    ldr x10, [x27, sapphire.OR_SYM]
    ldr x11, [sp, 104]
    ldr x12, [x11, x10, lsl 3]  // sym_to_elf[rel->sym_idx]
.rel_emit:
    // Write 24-byte Elf64_Rela: r_offset, r_info=(elf_sym<<32)|r_type, r_addend
    ldr x10, [x27, sapphire.OR_OFFSET]
    ldr x11, [x27, sapphire.OR_TYPE]
    orr x11, x11, x12, lsl 32
    add x13, x24, x25
    str x10, [x13, 0]
    str x11, [x13, 8]
    str x9,  [x13, 16]
    add x25, x25, 24
    add x26, x26, 1
    b .rel_kloop

.rel_err_unpl:
    ldr x0, [x6, sapphire.SM_FILE]
    ldr x1, [x6, sapphire.SM_LINE]
    adr x2, m_unpl_rel
    bl sys.diag_err
    mov x0, 0
    b .ret

.rel_kdone:
    // Section name: ".rela" + name if name[0]=='.', else ".rela." + name
    ldr x2, [x22, sapphire.RG_NAME]
    ldrb w5, [x2]
    adr x1, s_rela_dot
    adr x4, s_rela
    cmp w5, '.'
    csel x1, x4, x1, eq
    add x0, sp, 0
    bl strtab_add_dot
    ldr x26, [sp, 80]
    add x7, x26, 1
    str x7, [sp, 80]
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x26, x8, x7
    str x0,  [x7, ES_NAME]
    mov x8, SHT_RELA
    str x8,  [x7, ES_TYPE]
    mov x8, SHF_INFO_LINK
    str x8,  [x7, ES_FLAGS]
    str x25, [x7, ES_SIZE_B]
    str x25, [x7, ES_DLEN]
    str x24, [x7, ES_DATA]
    ldr x8, [sp, 112]           // symtab_shndx
    str x8,  [x7, ES_LINK]
    ldr x8, [sp, 88]
    ldr x8, [x8, x21, lsl 3]    // target region shndx
    str x8,  [x7, ES_INFO]
    mov x8, 8
    str x8,  [x7, ES_ALIGN]
    mov x8, 24
    str x8,  [x7, ES_ENTSIZE]
.rel_rnx:
    add x21, x21, 1
    b .rel_rloop

.rel_done:
    // ==== 5. .shstrtab ====
    ldr x25, [sp, 80]           // shstrtab_shndx
    add x7, x25, 1
    str x7, [sp, 80]
    add x0, sp, 0
    adr x1, s_shstrtab
    bl strtab_add
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x7, x25, x8, x7
    str x0,  [x7, ES_NAME]
    mov x8, SHT_STRTAB
    str x8,  [x7, ES_TYPE]
    ldr x8, [sp, 0 + BB_LEN]
    str x8,  [x7, ES_SIZE_B]
    str x8,  [x7, ES_DLEN]
    ldr x8, [sp, 0 + BB_PTR]
    str x8,  [x7, ES_DATA]
    mov x8, 1
    str x8,  [x7, ES_ALIGN]

    // ==== 6. Emit ELF64 Header (64 bytes) into ST_OUT_BUF ====
    str xzr, [x28, sapphire.ST_OUT_LEN]
    adr x0, elf_ident
    mov x1, 16
    bl sys.out_bytes
    mov x0, ET_REL
    bl sys.out_push_u16
    ldr x4, [x28, sapphire.ST_ARCH]
    mov x0, EM_X86_64
    mov x1, EM_AARCH64
    cmp x4, sapphire.ARCH_AARCH64
    csel x0, x1, x0, eq
    bl sys.out_push_u16
    mov x0, 1                   // e_version
    bl sys.out_push_u32
    mov x0, 0                   // e_entry
    bl sys.out_push_u64
    mov x0, 0                   // e_phoff
    bl sys.out_push_u64
    mov x0, 0                   // e_shoff (patched below)
    bl sys.out_push_u64
    mov x0, 0                   // e_flags
    bl sys.out_push_u32
    mov x0, 64                  // e_ehsize
    bl sys.out_push_u16
    mov x0, 0                   // e_phentsize
    bl sys.out_push_u16
    mov x0, 0                   // e_phnum
    bl sys.out_push_u16
    mov x0, 64                  // e_shentsize
    bl sys.out_push_u16
    ldr x0, [sp, 80]            // e_shnum
    bl sys.out_push_u16
    mov x0, x25                 // e_shstrndx
    bl sys.out_push_u16

    // ==== 7. Emit Section Payloads ====
    ldr x20, [sp, 80]           // sec_len
    mov x21, 1
.pay_loop:
    cmp x21, x20
    b.ge .pay_done
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x22, x21, x8, x7       // ElfSec*
    ldr x4, [x22, ES_TYPE]
    cmp x4, SHT_NOBITS
    b.ne .pay_prog
    ldr x5, [x28, sapphire.ST_OUT_LEN]
    str x5, [x22, ES_OFFSET]
    b .pay_nx
.pay_prog:
    ldr x0, [x22, ES_ALIGN]
    bl out_align
    ldr x5, [x28, sapphire.ST_OUT_LEN]
    str x5, [x22, ES_OFFSET]
    ldr x1, [x22, ES_DLEN]
    cbz x1, .pay_nx
    ldr x0, [x22, ES_DATA]
    bl sys.out_bytes
.pay_nx:
    add x21, x21, 1
    b .pay_loop

.pay_done:
    // ==== 8. Align & Patch e_shoff, then write Section Header Table ====
    mov x0, 8
    bl out_align
    ldr x5, [x28, sapphire.ST_OUT_LEN] // shoff
    ldr x6, [x28, sapphire.ST_OUT_BUF]
    str x5, [x6, 40]            // little-endian u64 patch at e_shoff

    mov x21, 0
.shdr_loop:
    cmp x21, x20
    b.ge .shdr_done
    ldr x7, [sp, 72]
    mov x8, ES_STRUCT_SIZE
    madd x22, x21, x8, x7
    ldr x0, [x22, ES_NAME]
    bl sys.out_push_u32
    ldr x0, [x22, ES_TYPE]
    bl sys.out_push_u32
    ldr x0, [x22, ES_FLAGS]
    bl sys.out_push_u64
    ldr x0, [x22, ES_ADDR]
    bl sys.out_push_u64
    ldr x0, [x22, ES_OFFSET]
    bl sys.out_push_u64
    ldr x0, [x22, ES_SIZE_B]
    bl sys.out_push_u64
    ldr x0, [x22, ES_LINK]
    bl sys.out_push_u32
    ldr x0, [x22, ES_INFO]
    bl sys.out_push_u32
    ldr x0, [x22, ES_ALIGN]
    bl sys.out_push_u64
    ldr x0, [x22, ES_ENTSIZE]
    bl sys.out_push_u64
    add x21, x21, 1
    b .shdr_loop

.shdr_done:
    ldr x0, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x0, .shdr_ok
    ldr x0, [sp, 72]            // secs_ptr
    ldr x1, [sp, 80]            // sec_len
    ldr x2, [sp, 88]            // reg_to_shndx
    ldr x3, [x28, sapphire.ST_REG_LEN]
    ldr x4, [sp, 0]             // shstrtab.ptr
    ldr x5, [x28, sapphire.ST_OUT_BUF]
    ldr x5, [x5, 40]            // e_shoff
    ldr x6, [x28, sapphire.ST_OUT_LEN]
    bl debug_info.record_elf_layout
.shdr_ok:
    mov x0, 1
.ret:
    add sp, sp, 144
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

elf_ident:
    byte 0x7f, 'E', 'L', 'F', 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0
s_dot:       byte ".",0
s_gnu_stack: byte ".note.GNU-stack",0
s_symtab:    byte ".symtab",0
s_strtab:    byte ".strtab",0
s_shstrtab:  byte ".shstrtab",0
s_rela:      byte ".rela",0
s_rela_dot:  byte ".rela.",0
m_unpl_rel:  byte "relocation references unplaced symbol",0
