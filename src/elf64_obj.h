#ifndef KYOGRE_ELF64_OBJ_H
#define KYOGRE_ELF64_OBJ_H

#include "asm_core.h"

/* Standard ELF64 AArch64 relocation types */
enum {
    R_AARCH64_NONE                 = 0,
    R_AARCH64_ABS64                = 257,
    R_AARCH64_ABS32                = 258,
    R_AARCH64_PREL32               = 261,
    R_AARCH64_LD_PREL_LO19         = 273,
    R_AARCH64_ADR_PREL_LO21        = 274,
    R_AARCH64_ADR_PREL_PG_HI21     = 275,
    R_AARCH64_ADD_ABS_LO12_NC      = 277,
    R_AARCH64_LDST8_ABS_LO12_NC    = 278,
    R_AARCH64_TSTBR14              = 279,
    R_AARCH64_CONDBR19             = 280,
    R_AARCH64_JUMP26               = 282,
    R_AARCH64_CALL26               = 283,
    R_AARCH64_LDST16_ABS_LO12_NC   = 284,
    R_AARCH64_LDST32_ABS_LO12_NC   = 285,
    R_AARCH64_LDST64_ABS_LO12_NC   = 286,
    R_AARCH64_LDST128_ABS_LO12_NC  = 299,
    R_AARCH64_ADR_GOT_PAGE         = 311,
    R_AARCH64_LD64_GOT_LO12_NC     = 312,
    R_AARCH64_TLSLE_ADD_TPREL_HI12 = 549,
    R_AARCH64_TLSLE_ADD_TPREL_LO12_NC = 551,
};

/* Standard ELF64 x86-64 relocation types */
enum {
    R_X86_64_NONE     = 0,
    R_X86_64_64       = 1,
    R_X86_64_PC32     = 2,
    R_X86_64_GOT32    = 3,
    R_X86_64_PLT32    = 4,
    R_X86_64_GOTPCREL = 9,
    R_X86_64_32       = 10,
    R_X86_64_32S      = 11,
    R_X86_64_TPOFF32  = 23,
};

/*
 * Serialize assembled regions, symbols, and RELA relocations into a deterministic
 * ELF64 ET_REL relocatable object file.
 */
bool elf64_write_object(AsmContext *ctx, ByteBuf *out_bin);

#endif /* KYOGRE_ELF64_OBJ_H */
