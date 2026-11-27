#include "aarch64.h"
#include "advise.h"
#include "asm_core.h"
#include "common.h"
#include "x86.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void print_usage(FILE *out) {
    fprintf(out,
        "Kyogre Assembly Toolchain\n"
        "\n"
        "Usage:\n"
        "  kyogre as|asm [--arch x86|aarch64] [--format raw|elf64-obj] [-I <dir>]... [-D <NAME[=VAL]>]... [--raw] [--expand] [--map <file>] [--list <file>] <input.asm> [-o <output>]\n"
        "  kyogre dis    [--arch x86|aarch64] [--bits 16|32|64] [--org <addr>] [--source] <input.bin> [-o <output.asm>]\n"
        "  kyogre advise [--arch x86|aarch64] [-I <dir>]... [-D <NAME[=VAL]>]... [--intent] [--explain] [--contracts] [--hide <rule>]... <input.asm>\n"
        "\n"
        "Options:\n"
        "  -a, --arch <arch>   Target architecture: x86 (default, 16/32/64-bit) or aarch64\n"
        "  --format <fmt>      Output format: raw (default) or elf64-obj (as/asm)\n"
        "  -I <dir>            Add include search directory; repeatable (as, advise)\n"
        "  -D <NAME[=VAL]>     Define integer constant (default 1); repeatable (as, advise)\n"
        "  -b, --bits <16|32|64> Disassembler mode for x86 (default: 64)\n"
        "  --org <addr>        Base runtime address for disassembly (default: 0)\n"
        "  -s, --source        Emit re-assemblable assembly source instead of listing\n"
        "  --raw               Flat binary output (equivalent to --format raw)\n"
        "  --expand            Print scoped extension expansion listing (as)\n"
        "  --map <file>        Write byte-exact binary/region/symbol map ('-' for stdout) (as)\n"
        "  --list <file>       Write expanded source+bytes listing ('-' for stdout) (as)\n"
        "  --intent            Include narrowly defined intent questions (advise)\n"
        "  --explain           Show span, actual expansion, candidate, evidence, and cost scope (advise)\n"
        "  --contracts         Print full proven/violated/unproven contract verification table (advise)\n"
        "  --hide <rule>       Hide a rule ID for this invocation; repeatable (advise)\n"
        "  -o <file>           Output file (default: a.bin for raw, a.o for elf64-obj, stdout for dis)\n");
}

static bool parse_arch(const char *s, Arch *out) {
    if (ascii_strcasecmp(s, "x86") == 0 || ascii_strcasecmp(s, "x86_64") == 0 ||
        ascii_strcasecmp(s, "x86-64") == 0 || ascii_strcasecmp(s, "amd64") == 0) {
        *out = ARCH_X86;
        return true;
    }
    if (ascii_strcasecmp(s, "aarch64") == 0 || ascii_strcasecmp(s, "arm64") == 0) {
        *out = ARCH_AARCH64;
        return true;
    }
    return false;
}

static bool parse_u64_arg(const char *s, uint64_t *out) {
    char *end = NULL;
    errno = 0;
    unsigned long long v = strtoull(s, &end, 0);
    if (errno != 0 || !end || *end != '\0') return false;
    *out = (uint64_t)v;
    return true;
}

static bool parse_define_arg(const char *spec, char **out_name, I128 *out_val) {
    const char *eq = strchr(spec, '=');
    if (!eq) {
        if (!spec[0]) return false;
        *out_name = xstrdup(spec);
        *out_val = i128_from_i64(1);
        return true;
    }
    size_t nlen = (size_t)(eq - spec);
    if (nlen == 0 || eq[1] == '\0') return false;
    char *end = NULL;
    errno = 0;
    long long v = strtoll(eq + 1, &end, 0);
    if (errno != 0 || !end || *end != '\0') return false;
    *out_name = xstrndup(spec, nlen);
    *out_val = i128_from_i64((int64_t)v);
    return true;
}

static int cmd_as(int argc, char **argv) {
    Arch arch = ARCH_X86;
    OutputFormat fmt = FMT_RAW;
    bool show_expand = false;
    const char *in_path = NULL;
    const char *out_path = NULL;
    const char *map_path = NULL;
    const char *list_path = NULL;
    const char **inc_dirs = NULL;
    size_t inc_len = 0, inc_cap = 0;
    const char **def_specs = NULL;
    size_t def_len = 0, def_cap = 0;

    for (int i = 0; i < argc; i++) {
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            print_usage(stdout);
            free(inc_dirs); free(def_specs);
            return 0;
        } else if (strcmp(argv[i], "--raw") == 0) {
            fmt = FMT_RAW;
        } else if (strcmp(argv[i], "--format") == 0 && i + 1 < argc) {
            const char *fs = argv[++i];
            if (ascii_strcasecmp(fs, "raw") == 0) {
                fmt = FMT_RAW;
            } else if (ascii_strcasecmp(fs, "elf64-obj") == 0) {
                fmt = FMT_ELF64_OBJ;
            } else {
                fprintf(stderr, "error: unknown output format '%s' (expected 'raw' or 'elf64-obj')\n", fs);
                free(inc_dirs); free(def_specs);
                return 1;
            }
        } else if (strcmp(argv[i], "--expand") == 0) {
            show_expand = true;
        } else if (strcmp(argv[i], "--map") == 0 && i + 1 < argc) {
            map_path = argv[++i];
        } else if (strcmp(argv[i], "--list") == 0 && i + 1 < argc) {
            list_path = argv[++i];
        } else if ((strcmp(argv[i], "-a") == 0 || strcmp(argv[i], "--arch") == 0) && i + 1 < argc) {
            if (!parse_arch(argv[++i], &arch)) {
                fprintf(stderr, "error: unknown architecture '%s'\n", argv[i]);
                free(inc_dirs); free(def_specs);
                return 1;
            }
        } else if (strcmp(argv[i], "-I") == 0 && i + 1 < argc) {
            if (inc_len == inc_cap) {
                inc_cap = inc_cap ? inc_cap * 2 : 8;
                inc_dirs = xrealloc(inc_dirs, inc_cap * sizeof(const char *));
            }
            inc_dirs[inc_len++] = argv[++i];
        } else if (strncmp(argv[i], "-I", 2) == 0 && argv[i][2] != '\0') {
            if (inc_len == inc_cap) {
                inc_cap = inc_cap ? inc_cap * 2 : 8;
                inc_dirs = xrealloc(inc_dirs, inc_cap * sizeof(const char *));
            }
            inc_dirs[inc_len++] = argv[i] + 2;
        } else if (strcmp(argv[i], "-D") == 0 && i + 1 < argc) {
            if (def_len == def_cap) {
                def_cap = def_cap ? def_cap * 2 : 8;
                def_specs = xrealloc(def_specs, def_cap * sizeof(const char *));
            }
            def_specs[def_len++] = argv[++i];
        } else if (strncmp(argv[i], "-D", 2) == 0 && argv[i][2] != '\0') {
            if (def_len == def_cap) {
                def_cap = def_cap ? def_cap * 2 : 8;
                def_specs = xrealloc(def_specs, def_cap * sizeof(const char *));
            }
            def_specs[def_len++] = argv[i] + 2;
        } else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc) {
            out_path = argv[++i];
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "error: unknown option '%s'\n", argv[i]);
            free(inc_dirs); free(def_specs);
            return 1;
        } else if (!in_path) {
            in_path = argv[i];
        } else {
            fprintf(stderr, "error: unexpected argument '%s'\n", argv[i]);
            free(inc_dirs); free(def_specs);
            return 1;
        }
    }

    if (!in_path) {
        fprintf(stderr, "error: missing input source file\n");
        print_usage(stderr);
        free(inc_dirs); free(def_specs);
        return 1;
    }
    if (!out_path) out_path = (fmt == FMT_ELF64_OBJ) ? "a.o" : "a.bin";

    AsmContext ctx;
    asm_init(&ctx, arch);
    ctx.output_format = fmt;
    if (show_expand) ctx.expand_out = stdout;
    for (size_t i = 0; i < inc_len; i++) asm_add_include_dir(&ctx, inc_dirs[i]);
    for (size_t i = 0; i < def_len; i++) {
        char *dn = NULL;
        I128 dv;
        if (!parse_define_arg(def_specs[i], &dn, &dv) || !asm_add_define(&ctx, dn, dv)) {
            fprintf(stderr, "error: invalid -D define '%s'\n", def_specs[i]);
            free(dn);
            asm_free(&ctx);
            free(inc_dirs); free(def_specs);
            return 1;
        }
        free(dn);
    }
    free(inc_dirs);
    free(def_specs);
    ByteBuf bin;
    bytebuf_init(&bin);

    bool ok = asm_assemble_file(&ctx, in_path, &bin);
    if (!ok) {
        diag_print_all(&ctx.diags, stderr);
        bytebuf_free(&bin);
        asm_free(&ctx);
        return 1;
    }

    FILE *f = fopen(out_path, "wb");
    if (!f) {
        fprintf(stderr, "error: cannot open output file '%s': %s\n", out_path, strerror(errno));
        bytebuf_free(&bin);
        asm_free(&ctx);
        return 1;
    }
    if (bin.len > 0 && fwrite(bin.data, 1, bin.len, f) != bin.len) {
        fprintf(stderr, "error: failed writing '%s'\n", out_path);
        fclose(f);
        bytebuf_free(&bin);
        asm_free(&ctx);
        return 1;
    }
    fclose(f);

    if (map_path) {
        FILE *mf = (strcmp(map_path, "-") == 0) ? stdout : fopen(map_path, "w");
        if (!mf) {
            fprintf(stderr, "error: cannot open map file '%s': %s\n", map_path, strerror(errno));
            bytebuf_free(&bin);
            asm_free(&ctx);
            return 1;
        }
        asm_write_map(&ctx, &bin, mf);
        if (mf != stdout) fclose(mf);
    }

    if (list_path) {
        FILE *lf = (strcmp(list_path, "-") == 0) ? stdout : fopen(list_path, "w");
        if (!lf) {
            fprintf(stderr, "error: cannot open listing file '%s': %s\n", list_path, strerror(errno));
            bytebuf_free(&bin);
            asm_free(&ctx);
            return 1;
        }
        asm_write_listing(&ctx, &bin, lf);
        if (lf != stdout) fclose(lf);
    }

    bytebuf_free(&bin);
    asm_free(&ctx);
    return 0;
}

static int cmd_dis(int argc, char **argv) {
    Arch arch = ARCH_X86;
    int bits = 64;
    uint64_t org = 0;
    bool source_mode = false;
    const char *in_path = NULL;
    const char *out_path = NULL;

    for (int i = 0; i < argc; i++) {
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            print_usage(stdout);
            return 0;
        } else if ((strcmp(argv[i], "-a") == 0 || strcmp(argv[i], "--arch") == 0) && i + 1 < argc) {
            if (!parse_arch(argv[++i], &arch)) {
                fprintf(stderr, "error: unknown architecture '%s'\n", argv[i]);
                return 1;
            }
        } else if ((strcmp(argv[i], "-b") == 0 || strcmp(argv[i], "--bits") == 0) && i + 1 < argc) {
            uint64_t b = 0;
            if (!parse_u64_arg(argv[++i], &b) || (b != 16 && b != 32 && b != 64)) {
                fprintf(stderr, "error: --bits must be 16, 32, or 64\n");
                return 1;
            }
            bits = (int)b;
        } else if (strcmp(argv[i], "--org") == 0 && i + 1 < argc) {
            if (!parse_u64_arg(argv[++i], &org)) {
                fprintf(stderr, "error: invalid --org address '%s'\n", argv[i]);
                return 1;
            }
        } else if (strcmp(argv[i], "-s") == 0 || strcmp(argv[i], "--source") == 0) {
            source_mode = true;
        } else if (strcmp(argv[i], "-o") == 0 && i + 1 < argc) {
            out_path = argv[++i];
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "error: unknown option '%s'\n", argv[i]);
            return 1;
        } else if (!in_path) {
            in_path = argv[i];
        } else {
            fprintf(stderr, "error: unexpected argument '%s'\n", argv[i]);
            return 1;
        }
    }

    if (!in_path) {
        fprintf(stderr, "error: missing input binary file\n");
        print_usage(stderr);
        return 1;
    }

    size_t len = 0;
    char *buf = read_entire_file(in_path, &len);
    if (!buf) {
        fprintf(stderr, "error: cannot read '%s'\n", in_path);
        return 1;
    }

    FILE *out = stdout;
    if (out_path) {
        out = fopen(out_path, "w");
        if (!out) {
            fprintf(stderr, "error: cannot open '%s': %s\n", out_path, strerror(errno));
            free(buf);
            return 1;
        }
    }

    if (arch == ARCH_X86) {
        X86DisasmOpts opts = { .bits = bits, .org = org, .source_mode = source_mode };
        x86_disasm_buffer((const uint8_t *)buf, len, &opts, out);
    } else {
        A64DisasmOpts opts = { .org = org, .source_mode = source_mode };
        a64_disasm_buffer((const uint8_t *)buf, len, &opts, out);
    }

    if (out_path) fclose(out);
    free(buf);
    return 0;
}

static int cmd_advise(int argc, char **argv) {
    Arch arch = ARCH_X86;
    const char *in_path = NULL;
    AdviseOptions opts;
    memset(&opts, 0, sizeof(opts));
    const char **hides = NULL;
    size_t hide_len = 0, hide_cap = 0;
    const char **inc_dirs = NULL;
    size_t inc_len = 0, inc_cap = 0;
    const char **def_specs = NULL;
    size_t def_len = 0, def_cap = 0;

    for (int i = 0; i < argc; i++) {
        if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
            print_usage(stdout);
            free(hides); free(inc_dirs); free(def_specs);
            return 0;
        } else if ((strcmp(argv[i], "-a") == 0 || strcmp(argv[i], "--arch") == 0) && i + 1 < argc) {
            if (!parse_arch(argv[++i], &arch)) {
                fprintf(stderr, "error: unknown architecture '%s'\n", argv[i]);
                free(hides); free(inc_dirs); free(def_specs);
                return 1;
            }
        } else if (strcmp(argv[i], "-I") == 0 && i + 1 < argc) {
            if (inc_len == inc_cap) {
                inc_cap = inc_cap ? inc_cap * 2 : 8;
                inc_dirs = xrealloc(inc_dirs, inc_cap * sizeof(const char *));
            }
            inc_dirs[inc_len++] = argv[++i];
        } else if (strncmp(argv[i], "-I", 2) == 0 && argv[i][2] != '\0') {
            if (inc_len == inc_cap) {
                inc_cap = inc_cap ? inc_cap * 2 : 8;
                inc_dirs = xrealloc(inc_dirs, inc_cap * sizeof(const char *));
            }
            inc_dirs[inc_len++] = argv[i] + 2;
        } else if (strcmp(argv[i], "-D") == 0 && i + 1 < argc) {
            if (def_len == def_cap) {
                def_cap = def_cap ? def_cap * 2 : 8;
                def_specs = xrealloc(def_specs, def_cap * sizeof(const char *));
            }
            def_specs[def_len++] = argv[++i];
        } else if (strncmp(argv[i], "-D", 2) == 0 && argv[i][2] != '\0') {
            if (def_len == def_cap) {
                def_cap = def_cap ? def_cap * 2 : 8;
                def_specs = xrealloc(def_specs, def_cap * sizeof(const char *));
            }
            def_specs[def_len++] = argv[i] + 2;
        } else if (strcmp(argv[i], "--intent") == 0) {
            opts.include_intent = true;
        } else if (strcmp(argv[i], "--explain") == 0) {
            opts.explain = true;
        } else if (strcmp(argv[i], "--contracts") == 0) {
            opts.show_contracts = true;
        } else if (strcmp(argv[i], "--hide") == 0 && i + 1 < argc) {
            if (hide_len == hide_cap) {
                hide_cap = hide_cap ? hide_cap * 2 : 8;
                hides = xrealloc(hides, hide_cap * sizeof(const char *));
            }
            hides[hide_len++] = argv[++i];
        } else if (argv[i][0] == '-') {
            fprintf(stderr, "error: unknown or incomplete option '%s'\n", argv[i]);
            free(hides); free(inc_dirs); free(def_specs);
            return 1;
        } else if (!in_path) {
            in_path = argv[i];
        } else {
            fprintf(stderr, "error: unexpected argument '%s'\n", argv[i]);
            free(hides); free(inc_dirs); free(def_specs);
            return 1;
        }
    }

    if (!in_path) {
        fprintf(stderr, "error: missing input source file\n");
        print_usage(stderr);
        free(hides); free(inc_dirs); free(def_specs);
        return 1;
    }

    opts.hide_rules = hides;
    opts.hide_count = hide_len;

    AsmContext ctx;
    asm_init(&ctx, arch);
    ctx.collect_advise = true;
    for (size_t i = 0; i < inc_len; i++) asm_add_include_dir(&ctx, inc_dirs[i]);
    for (size_t i = 0; i < def_len; i++) {
        char *dn = NULL;
        I128 dv;
        if (!parse_define_arg(def_specs[i], &dn, &dv) || !asm_add_define(&ctx, dn, dv)) {
            fprintf(stderr, "error: invalid -D define '%s'\n", def_specs[i]);
            free(dn);
            asm_free(&ctx);
            free(hides); free(inc_dirs); free(def_specs);
            return 1;
        }
        free(dn);
    }
    free(inc_dirs);
    free(def_specs);
    ByteBuf bin;
    bytebuf_init(&bin);

    bool ok = asm_assemble_file(&ctx, in_path, &bin);
    if (!ok) {
        diag_print_all(&ctx.diags, stderr);
        bytebuf_free(&bin);
        asm_free(&ctx);
        free(hides);
        return 1;
    }

    AdviseReport rep;
    bool aok = advise_analyze(&ctx, &bin, &opts, &rep);
    if (!aok) {
        fprintf(stderr, "error: guidance analysis failed\n");
        advise_report_free(&rep);
        bytebuf_free(&bin);
        asm_free(&ctx);
        free(hides);
        return 1;
    }

    if (opts.show_contracts) {
        advise_print_contracts(&rep, stdout);
    }
    advise_print_report(&rep, opts.explain, stdout);

    advise_report_free(&rep);
    bytebuf_free(&bin);
    asm_free(&ctx);
    free(hides);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        print_usage(stderr);
        return 1;
    }
    if (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0) {
        print_usage(stdout);
        return 0;
    }
    if (strcmp(argv[1], "as") == 0 || strcmp(argv[1], "asm") == 0) {
        return cmd_as(argc - 2, argv + 2);
    }
    if (strcmp(argv[1], "dis") == 0) {
        return cmd_dis(argc - 2, argv + 2);
    }
    if (strcmp(argv[1], "advise") == 0) {
        return cmd_advise(argc - 2, argv + 2);
    }
    fprintf(stderr, "error: unknown subcommand '%s' (expected 'as', 'asm', 'dis', or 'advise')\n", argv[1]);
    print_usage(stderr);
    return 1;
}
