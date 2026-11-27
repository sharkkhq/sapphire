#include "elf64_obj.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ELF64 constants (isolated inside this serializer) */
enum {
    ET_REL      = 1,
    EM_X86_64   = 62,
    EM_AARCH64  = 183,

    SHT_NULL     = 0,
    SHT_PROGBITS = 1,
    SHT_SYMTAB   = 2,
    SHT_STRTAB   = 3,
    SHT_RELA     = 4,
    SHT_NOBITS   = 8,

    SHF_WRITE     = 0x1,
    SHF_ALLOC     = 0x2,
    SHF_EXECINSTR = 0x4,
    SHF_INFO_LINK = 0x40,

    SHN_UNDEF = 0,
    SHN_ABS   = 0xFFF1,

    STB_LOCAL  = 0,
    STB_GLOBAL = 1,
    STB_WEAK   = 2,

    STT_NOTYPE  = 0,
    STT_OBJECT  = 1,
    STT_FUNC    = 2,
    STT_SECTION = 3,

    STV_DEFAULT = 0,
    STV_HIDDEN  = 2,
};

typedef struct {
    uint32_t sh_name;
    uint32_t sh_type;
    uint64_t sh_flags;
    uint64_t sh_addr;
    uint64_t sh_offset;
    uint64_t sh_size;
    uint32_t sh_link;
    uint32_t sh_info;
    uint64_t sh_addralign;
    uint64_t sh_entsize;
    ByteBuf  content; /* owned for synthetic sections; empty for user PROGBITS (references Region.data) */
    int      user_region_idx; /* >= 0 if backed by ctx->regions[idx], else -1 */
} ElfSec;

typedef struct {
    uint32_t st_name;
    uint8_t  st_info;
    uint8_t  st_other;
    uint16_t st_shndx;
    uint64_t st_value;
    uint64_t st_size;
} ElfSym;

static uint32_t strtab_add(ByteBuf *tab, const char *s) {
    if (!s || !s[0]) return 0;
    uint32_t off = (uint32_t)tab->len;
    bytebuf_append(tab, s, strlen(s) + 1);
    return off;
}

static uint8_t elf_st_info(uint8_t bind, uint8_t type) {
    return (uint8_t)((bind << 4) | (type & 0x0Fu));
}

static uint8_t map_sym_type(SymType t) {
    switch (t) {
    case SYM_TYPE_FUNC:   return STT_FUNC;
    case SYM_TYPE_OBJECT: return STT_OBJECT;
    default:              return STT_NOTYPE;
    }
}

static uint8_t map_sym_bind(SymBind b) {
    switch (b) {
    case SYM_BIND_GLOBAL: return STB_GLOBAL;
    case SYM_BIND_WEAK:   return STB_WEAK;
    default:              return STB_LOCAL;
    }
}

static uint8_t map_sym_vis(SymVis v) {
    return (v == SYM_VIS_HIDDEN) ? STV_HIDDEN : STV_DEFAULT;
}

static void push_sym(ByteBuf *buf, const ElfSym *s) {
    bytebuf_push_u32_le(buf, s->st_name);
    bytebuf_push(buf, s->st_info);
    bytebuf_push(buf, s->st_other);
    bytebuf_push_u16_le(buf, s->st_shndx);
    bytebuf_push_u64_le(buf, s->st_value);
    bytebuf_push_u64_le(buf, s->st_size);
}

static void push_rela(ByteBuf *buf, uint64_t r_offset, uint32_t sym_idx,
                      uint32_t r_type, int64_t r_addend) {
    uint64_t r_info = ((uint64_t)sym_idx << 32) | (uint64_t)r_type;
    bytebuf_push_u64_le(buf, r_offset);
    bytebuf_push_u64_le(buf, r_info);
    bytebuf_push_u64_le(buf, (uint64_t)r_addend);
}

static void align_buf(ByteBuf *buf, uint64_t align) {
    if (align <= 1) return;
    uint64_t rem = buf->len & (align - 1);
    if (rem != 0) bytebuf_fill(buf, 0, (size_t)(align - rem));
}

static uint32_t add_section(ElfSec **secs, size_t *len, size_t *cap, ElfSec s) {
    if (*len == *cap) {
        *cap = *cap ? *cap * 2 : 16;
        *secs = xrealloc(*secs, *cap * sizeof(ElfSec));
    }
    uint32_t idx = (uint32_t)(*len)++;
    (*secs)[idx] = s;
    return idx;
}

bool elf64_write_object(AsmContext *ctx, ByteBuf *out_bin) {
    bytebuf_clear(out_bin);

    ByteBuf shstrtab, strtab;
    bytebuf_init(&shstrtab);
    bytebuf_init(&strtab);
    bytebuf_push(&shstrtab, 0);
    bytebuf_push(&strtab, 0);

    ElfSec *secs = NULL;
    size_t sec_len = 0, sec_cap = 0;

    /* Section 0: SHT_NULL */
    {
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.user_region_idx = -1;
        bytebuf_init(&s.content);
        add_section(&secs, &sec_len, &sec_cap, s);
    }

    int *region_to_shndx = xmalloc((ctx->region_len ? ctx->region_len : 1) * sizeof(int));
    uint32_t *region_sec_sym = xcalloc(ctx->region_len ? ctx->region_len : 1, sizeof(uint32_t));
    uint32_t *sym_to_elf = xcalloc(ctx->sym_len ? ctx->sym_len : 1, sizeof(uint32_t));
    for (size_t i = 0; i < ctx->region_len; i++) region_to_shndx[i] = -1;

    /* 1. User regions -> ELF sections (flags strictly from explicit attributes, never inferred from names) */
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        const Region *r = &ctx->regions[ri];
        if (!r->emitted) continue;

        char sec_name[256];
        if (r->name[0] == '.') {
            snprintf(sec_name, sizeof(sec_name), "%s", r->name);
        } else {
            snprintf(sec_name, sizeof(sec_name), ".%s", r->name);
        }

        uint64_t flags = 0;
        if (r->attrs & REG_ATTR_WRITE) flags |= SHF_WRITE;
        if (r->attrs & REG_ATTR_ALLOC) flags |= SHF_ALLOC;
        if (r->attrs & REG_ATTR_EXEC)  flags |= SHF_EXECINSTR;

        bool is_nobits = (r->attrs & REG_ATTR_NOBITS) != 0;
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, sec_name);
        s.sh_type = is_nobits ? SHT_NOBITS : SHT_PROGBITS;
        s.sh_flags = flags;
        s.sh_size = is_nobits ? r->nobits_size : (uint64_t)r->data.len;
        s.sh_addralign = r->align ? r->align : 1;
        s.user_region_idx = (int)ri;
        bytebuf_init(&s.content);

        uint32_t shndx = add_section(&secs, &sec_len, &sec_cap, s);
        region_to_shndx[ri] = (int)shndx;
    }

    /* 2. .note.GNU-stack (non-executable stack marker) */
    {
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, ".note.GNU-stack");
        s.sh_type = SHT_PROGBITS;
        s.sh_flags = 0;
        s.sh_size = 0;
        s.sh_addralign = 1;
        s.user_region_idx = -1;
        bytebuf_init(&s.content);
        add_section(&secs, &sec_len, &sec_cap, s);
    }

    /* 3. Build .symtab (all STB_LOCAL first, then STB_GLOBAL / STB_WEAK) */
    ByteBuf symtab_buf;
    bytebuf_init(&symtab_buf);
    uint32_t sym_count = 0;

    /* Symbol 0: STN_UNDEF */
    {
        ElfSym z;
        memset(&z, 0, sizeof(z));
        push_sym(&symtab_buf, &z);
        sym_count++;
    }

    /* Local STT_SECTION symbols for each emitted region */
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        if (region_to_shndx[ri] < 0) continue;
        ElfSym s = {
            .st_name = 0,
            .st_info = elf_st_info(STB_LOCAL, STT_SECTION),
            .st_other = STV_DEFAULT,
            .st_shndx = (uint16_t)region_to_shndx[ri],
            .st_value = 0,
            .st_size = 0,
        };
        region_sec_sym[ri] = sym_count++;
        push_sym(&symtab_buf, &s);
    }

    /* Local defined ordinary labels (non-exported SYM_LABEL in emitted regions) */
    for (size_t si = 0; si < ctx->sym_len; si++) {
        const Symbol *sym = &ctx->syms[si];
        if (sym->kind != SYM_LABEL || sym->exported) continue;
        if (sym->region_idx < 0 || region_to_shndx[sym->region_idx] < 0) continue;
        ElfSym es = {
            .st_name = strtab_add(&strtab, sym->name),
            .st_info = elf_st_info(STB_LOCAL, map_sym_type(sym->sym_type)),
            .st_other = STV_DEFAULT,
            .st_shndx = (uint16_t)region_to_shndx[sym->region_idx],
            .st_value = sym->addr,
            .st_size = sym->sym_size,
        };
        sym_to_elf[si] = sym_count++;
        push_sym(&symtab_buf, &es);
    }

    uint32_t first_nonlocal = sym_count;

    /* Exported defined symbols (SYM_LABEL or SYM_CONST) */
    for (size_t si = 0; si < ctx->sym_len; si++) {
        const Symbol *sym = &ctx->syms[si];
        if (!sym->exported) continue;
        if (sym->kind == SYM_LABEL) {
            if (sym->region_idx < 0 || region_to_shndx[sym->region_idx] < 0) continue;
            ElfSym es = {
                .st_name = strtab_add(&strtab, sym->name),
                .st_info = elf_st_info(map_sym_bind(sym->bind), map_sym_type(sym->sym_type)),
                .st_other = map_sym_vis(sym->vis),
                .st_shndx = (uint16_t)region_to_shndx[sym->region_idx],
                .st_value = sym->addr,
                .st_size = sym->sym_size,
            };
            sym_to_elf[si] = sym_count++;
            push_sym(&symtab_buf, &es);
        } else if (sym->kind == SYM_CONST) {
            ElfSym es = {
                .st_name = strtab_add(&strtab, sym->name),
                .st_info = elf_st_info(map_sym_bind(sym->bind), map_sym_type(sym->sym_type)),
                .st_other = map_sym_vis(sym->vis),
                .st_shndx = SHN_ABS,
                .st_value = i128_to_u64(sym->cached_val.val),
                .st_size = 0,
            };
            sym_to_elf[si] = sym_count++;
            push_sym(&symtab_buf, &es);
        }
    }

    /* External undefined symbols (SYM_EXTERN) */
    for (size_t si = 0; si < ctx->sym_len; si++) {
        const Symbol *sym = &ctx->syms[si];
        if (sym->kind != SYM_EXTERN) continue;
        ElfSym es = {
            .st_name = strtab_add(&strtab, sym->name),
            .st_info = elf_st_info(map_sym_bind(sym->bind), map_sym_type(sym->sym_type)),
            .st_other = STV_DEFAULT,
            .st_shndx = SHN_UNDEF,
            .st_value = 0,
            .st_size = 0,
        };
        sym_to_elf[si] = sym_count++;
        push_sym(&symtab_buf, &es);
    }

    /* Reserve .symtab and .strtab section indices */
    uint32_t symtab_shndx = (uint32_t)sec_len;
    uint32_t strtab_shndx = symtab_shndx + 1;

    {
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, ".symtab");
        s.sh_type = SHT_SYMTAB;
        s.sh_size = symtab_buf.len;
        s.sh_link = strtab_shndx;
        s.sh_info = first_nonlocal;
        s.sh_addralign = 8;
        s.sh_entsize = 24;
        s.content = symtab_buf;
        s.user_region_idx = -1;
        add_section(&secs, &sec_len, &sec_cap, s);
    }
    {
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, ".strtab");
        s.sh_type = SHT_STRTAB;
        s.sh_size = strtab.len;
        s.sh_addralign = 1;
        s.content = strtab;
        s.user_region_idx = -1;
        add_section(&secs, &sec_len, &sec_cap, s);
    }

    /* 4. .rela.<sec> sections for every emitted region with relocations */
    for (size_t ri = 0; ri < ctx->region_len; ri++) {
        const Region *r = &ctx->regions[ri];
        if (!r->emitted || r->reloc_len == 0) continue;

        ByteBuf rbuf;
        bytebuf_init(&rbuf);
        for (size_t k = 0; k < r->reloc_len; k++) {
            const ObjReloc *rel = &r->relocs[k];
            const Symbol *ts = &ctx->syms[rel->sym_idx];
            uint32_t elf_sym = 0;
            int64_t adj_addend = rel->addend;

            if (ts->kind == SYM_EXTERN || ts->exported) {
                elf_sym = sym_to_elf[rel->sym_idx];
            } else if (ts->region_idx >= 0 && region_sec_sym[ts->region_idx] != 0) {
                elf_sym = region_sec_sym[ts->region_idx];
                adj_addend = (int64_t)ts->addr + rel->addend;
            } else {
                diag_error(&ctx->diags, ts->loc,
                           "relocation references unplaced symbol '%s'", ts->name);
                bytebuf_free(&rbuf);
                goto cleanup_fail;
            }
            push_rela(&rbuf, rel->offset, elf_sym, rel->r_type, adj_addend);
        }

        char rname[280];
        if (r->name[0] == '.') {
            snprintf(rname, sizeof(rname), ".rela%s", r->name);
        } else {
            snprintf(rname, sizeof(rname), ".rela.%s", r->name);
        }

        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, rname);
        s.sh_type = SHT_RELA;
        s.sh_flags = SHF_INFO_LINK;
        s.sh_size = rbuf.len;
        s.sh_link = symtab_shndx;
        s.sh_info = (uint32_t)region_to_shndx[ri];
        s.sh_addralign = 8;
        s.sh_entsize = 24;
        s.content = rbuf;
        s.user_region_idx = -1;
        add_section(&secs, &sec_len, &sec_cap, s);
    }

    /* 5. .shstrtab section */
    uint32_t shstrtab_shndx = (uint32_t)sec_len;
    {
        ElfSec s;
        memset(&s, 0, sizeof(s));
        s.sh_name = strtab_add(&shstrtab, ".shstrtab");
        s.sh_type = SHT_STRTAB;
        s.sh_size = shstrtab.len;
        s.sh_addralign = 1;
        s.content = shstrtab;
        s.user_region_idx = -1;
        add_section(&secs, &sec_len, &sec_cap, s);
    }

    /* 6. Serialize ELF64 header (64 bytes, e_shoff patched after section payloads) */
    {
        static const uint8_t ident[16] = {
            0x7F, 'E', 'L', 'F',
            2, /* ELFCLASS64 */
            1, /* ELFDATA2LSB */
            1, /* EV_CURRENT */
            0, /* ELFOSABI_NONE */
            0, 0, 0, 0, 0, 0, 0, 0
        };
        uint16_t e_machine = (ctx->arch == ARCH_AARCH64) ? EM_AARCH64 : EM_X86_64;
        bytebuf_append(out_bin, ident, 16);
        bytebuf_push_u16_le(out_bin, ET_REL);         /* e_type */
        bytebuf_push_u16_le(out_bin, e_machine);      /* e_machine */
        bytebuf_push_u32_le(out_bin, 1);              /* e_version */
        bytebuf_push_u64_le(out_bin, 0);              /* e_entry */
        bytebuf_push_u64_le(out_bin, 0);              /* e_phoff */
        bytebuf_push_u64_le(out_bin, 0);              /* e_shoff (patched below) */
        bytebuf_push_u32_le(out_bin, 0);              /* e_flags */
        bytebuf_push_u16_le(out_bin, 64);             /* e_ehsize */
        bytebuf_push_u16_le(out_bin, 0);              /* e_phentsize */
        bytebuf_push_u16_le(out_bin, 0);              /* e_phnum */
        bytebuf_push_u16_le(out_bin, 64);             /* e_shentsize */
        bytebuf_push_u16_le(out_bin, (uint16_t)sec_len); /* e_shnum */
        bytebuf_push_u16_le(out_bin, (uint16_t)shstrtab_shndx); /* e_shstrndx */
    }

    /* 7. Serialize section payloads */
    for (size_t i = 1; i < sec_len; i++) {
        ElfSec *s = &secs[i];
        if (s->sh_type == SHT_NOBITS) {
            s->sh_offset = out_bin->len;
            continue;
        }
        align_buf(out_bin, s->sh_addralign);
        s->sh_offset = out_bin->len;
        if (s->user_region_idx >= 0) {
            const ByteBuf *rb = &ctx->regions[s->user_region_idx].data;
            if (rb->len > 0) bytebuf_append(out_bin, rb->data, rb->len);
        } else if (s->content.len > 0) {
            bytebuf_append(out_bin, s->content.data, s->content.len);
        }
    }

    /* 8. Align and write Section Header Table */
    align_buf(out_bin, 8);
    uint64_t shoff = out_bin->len;
    for (int b = 0; b < 8; b++) {
        out_bin->data[40 + b] = (uint8_t)((shoff >> (b * 8)) & 0xFFu);
    }

    for (size_t i = 0; i < sec_len; i++) {
        const ElfSec *s = &secs[i];
        bytebuf_push_u32_le(out_bin, s->sh_name);
        bytebuf_push_u32_le(out_bin, s->sh_type);
        bytebuf_push_u64_le(out_bin, s->sh_flags);
        bytebuf_push_u64_le(out_bin, s->sh_addr);
        bytebuf_push_u64_le(out_bin, s->sh_offset);
        bytebuf_push_u64_le(out_bin, s->sh_size);
        bytebuf_push_u32_le(out_bin, s->sh_link);
        bytebuf_push_u32_le(out_bin, s->sh_info);
        bytebuf_push_u64_le(out_bin, s->sh_addralign);
        bytebuf_push_u64_le(out_bin, s->sh_entsize);
    }

    for (size_t i = 0; i < sec_len; i++) bytebuf_free(&secs[i].content);
    free(secs);
    free(region_to_shndx);
    free(region_sec_sym);
    free(sym_to_elf);
    return true;

cleanup_fail:
    for (size_t i = 0; i < sec_len; i++) bytebuf_free(&secs[i].content);
    free(secs);
    bytebuf_free(&shstrtab);
    free(region_to_shndx);
    free(region_sec_sym);
    free(sym_to_elf);
    return false;
}
