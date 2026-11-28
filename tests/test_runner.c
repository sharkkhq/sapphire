#include "aarch64.h"
#include "advise.h"
#include "asm_core.h"
#include "common.h"
#include "scoped_ext.h"
#include "x86.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#if defined(__aarch64__) && defined(__linux__)
#include <sys/mman.h>
#endif

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { g_pass++; } \
    else { \
        g_fail++; \
        fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); \
    } \
} while (0)

static bool asm_mem_expect_bytes(Arch arch, const char *src, const uint8_t *exp, size_t exp_len, const char *desc) {
    AsmContext ctx;
    asm_init(&ctx, arch);
    ByteBuf bin;
    bytebuf_init(&bin);
    bool ok = asm_assemble_memory(&ctx, "test.asm", src, strlen(src), &bin);
    if (!ok) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): unexpected assembly error:\n", desc);
        diag_print_all(&ctx.diags, stderr);
        bytebuf_free(&bin);
        asm_free(&ctx);
        return false;
    }
    if (bin.len != exp_len || (exp_len > 0 && memcmp(bin.data, exp, exp_len) != 0)) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): byte mismatch\n  got (%zu):", desc, bin.len);
        for (size_t i = 0; i < bin.len; i++) fprintf(stderr, " %02X", bin.data[i]);
        fprintf(stderr, "\n  exp (%zu):", exp_len);
        for (size_t i = 0; i < exp_len; i++) fprintf(stderr, " %02X", exp[i]);
        fprintf(stderr, "\n");
        bytebuf_free(&bin);
        asm_free(&ctx);
        return false;
    }
    g_pass++;
    bytebuf_free(&bin);
    asm_free(&ctx);
    return true;
}

static void asm_mem_expect_err(Arch arch, const char *src, const char *substr, const char *desc) {
    AsmContext ctx;
    asm_init(&ctx, arch);
    ByteBuf bin;
    bytebuf_init(&bin);
    bool ok = asm_assemble_memory(&ctx, "test.asm", src, strlen(src), &bin);
    if (ok) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): expected error containing '%s', but assembled successfully\n",
                desc, substr ? substr : "");
    } else if (substr) {
        bool found = false;
        for (size_t i = 0; i < ctx.diags.len; i++) {
            if (strstr(ctx.diags.items[i].message, substr)) { found = true; break; }
        }
        if (found) {
            g_pass++;
        } else {
            g_fail++;
            fprintf(stderr, "FAIL (%s): error did not contain '%s'; got:\n", desc, substr);
            diag_print_all(&ctx.diags, stderr);
        }
    } else {
        g_pass++;
    }
    bytebuf_free(&bin);
    asm_free(&ctx);
}

static void test_spec_acceptance(void) {
    /* 1. Single instruction hlt -> F4 */
    {
        const uint8_t exp[] = { 0xF4 };
        asm_mem_expect_bytes(ARCH_X86, "hlt\n", exp, sizeof(exp), "spec: hlt");
    }

    /* 2. first_set: bsf ecx, eax ; ret -> 0F BC C8 C3 */
    {
        const uint8_t exp[] = { 0x0F, 0xBC, 0xC8, 0xC3 };
        asm_mem_expect_bytes(ARCH_X86,
            "first_set:\n\tbsf ecx, eax\n\tret\n",
            exp, sizeof(exp), "spec: bitscan.first_set");
    }

    /* 3. mov byte [flag], 1 ; flag: byte 0 -> C6 05 00 00 00 00 01 00 */
    {
        const uint8_t exp[] = { 0xC6, 0x05, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00 };
        asm_mem_expect_bytes(ARCH_X86,
            "mov byte [flag], 1\nflag: byte 0\n",
            exp, sizeof(exp), "spec: RIP-rel trailing imm");
    }

    /* 4. jmp short next ; fill 127 ; next: ret -> EB 7F ... C3 */
    {
        AsmContext ctx;
        asm_init(&ctx, ARCH_X86);
        ByteBuf bin;
        bytebuf_init(&bin);
        const char *src = "jmp short next\nfill 127\nnext: ret\n";
        bool ok = asm_assemble_memory(&ctx, "t.asm", src, strlen(src), &bin);
        CHECK(ok && bin.len == 130 && bin.data[0] == 0xEB && bin.data[1] == 0x7F && bin.data[129] == 0xC3,
              "spec: jmp short fill 127 -> EB 7F");
        bytebuf_free(&bin);
        asm_free(&ctx);
    }

    /* 4b. fill 128 with jmp short -> range error */
    asm_mem_expect_err(ARCH_X86,
        "jmp short next\nfill 128\nnext: ret\n",
        "range", "spec: jmp short fill 128 error");

    /* 4c. Removing short permits widening -> E9 80 00 00 00 */
    {
        AsmContext ctx;
        asm_init(&ctx, ARCH_X86);
        ByteBuf bin;
        bytebuf_init(&bin);
        const char *src = "jmp next\nfill 128\nnext: ret\n";
        bool ok = asm_assemble_memory(&ctx, "t.asm", src, strlen(src), &bin);
        CHECK(ok && bin.len == 134 &&
              bin.data[0] == 0xE9 && bin.data[1] == 0x80 && bin.data[2] == 0x00 &&
              bin.data[3] == 0x00 && bin.data[4] == 0x00 && bin.data[133] == 0xC3,
              "spec: automatic jmp widening");
        bytebuf_free(&bin);
        asm_free(&ctx);
    }

    /* 5. Complete boot sector from spec */
    {
        AsmContext ctx;
        asm_init(&ctx, ARCH_X86);
        ByteBuf bin;
        bytebuf_init(&bin);
        bool ok = asm_assemble_file(&ctx, "tests/fixtures/boot.asm", &bin);
        if (!ok) diag_print_all(&ctx.diags, stderr);
        CHECK(ok, "spec: boot.asm assembles cleanly");
        CHECK(bin.len == 512, "spec: boot.asm produces 512 bytes");
        uint64_t msg_addr = 0, write_addr = 0;
        CHECK(asm_lookup_symbol(&ctx, "boot", "message", &msg_addr) && msg_addr == 0x7c1d,
              "spec: boot.message == 0x7c1d");
        CHECK(asm_lookup_symbol(&ctx, "console", "write", &write_addr) && write_addr == 0x7c20,
              "spec: console.write == 0x7c20");
        /* call console.write is at offset 23 (0x7c17): E8 06 00 */
        CHECK(bin.len == 512 && bin.data[23] == 0xE8 && bin.data[24] == 0x06 && bin.data[25] == 0x00,
              "spec: call console.write encodes E8 06 00");
        /* 41-byte prefix, 469 zeros, then 55 AA at 510..511 */
        bool zeros_ok = true;
        for (size_t i = 41; i < 510; i++) {
            if (bin.data[i] != 0) { zeros_ok = false; break; }
        }
        CHECK(zeros_ok, "spec: boot.asm 469 zero pad bytes");
        CHECK(bin.len == 512 && bin.data[510] == 0x55 && bin.data[511] == 0xAA,
              "spec: boot.asm signature 55 AA");
        bytebuf_free(&bin);
        asm_free(&ctx);
    }

    /* 6. Required diagnostics */
    asm_mem_expect_err(ARCH_X86, "mov [rdi], 1\n", "ambiguous", "spec: ambiguous store diagnostic");
    asm_mem_expect_err(ARCH_X86, "byte 256\n", "out of range", "spec: byte 256 overflow");
    asm_mem_expect_err(ARCH_X86, "fill 511\npadto 510\n", "overrun by 1 byte", "spec: padto 510 overrun");
}

static void test_lexer_and_exprs(void) {
    /* Bare semicolon is an error */
    asm_mem_expect_err(ARCH_X86, "nop ; comment\n", "unexpected ';'", "bare semicolon rejected");
    /* Unterminated block comment */
    asm_mem_expect_err(ARCH_X86, "/* unterminated\nnop\n", "unterminated block comment", "unterminated block comment");
    /* Comments inside string literals are ordinary text, escapes work */
    {
        const uint8_t exp[] = { '/', '/', '*', '\n', '\r', '\t', 0, 0xAB, 'A' };
        asm_mem_expect_bytes(ARCH_X86,
            "byte \"//*\\n\\r\\t\\0\\xab\", 'A'\n",
            exp, sizeof(exp), "string & char escapes");
    }
    /* Reserved name cannot be label or constant */
    asm_mem_expect_err(ARCH_X86, "rax:\n", "reserved", "register reserved as label");
    asm_mem_expect_err(ARCH_X86, "byte = 5\n", "reserved", "directive reserved as const");
    /* Local before ordinary label */
    asm_mem_expect_err(ARCH_X86, ".local:\nnop\n", "before first ordinary label", "local before ordinary");
    /* Duplicate label */
    asm_mem_expect_err(ARCH_X86, "foo:\nfoo:\n", "duplicate", "duplicate label");
    /* Constant cycle */
    asm_mem_expect_err(ARCH_X86, "A = B + 1\nB = A + 1\nbyte A\n", "cyclic", "constant cycle");
    /* Negative shift */
    asm_mem_expect_err(ARCH_X86, "byte 1 << -1\n", "nonnegative", "negative shift error");
    /* Expression precedence: *, +-, <<>>, &, ^, | */
    {
        /* 1 + 2 * 3 = 7; (1 + 2) << 2 = 12; 1 + 2 << 2 = (1+2)<<2 = 12 (since +- > <<) */
        const uint8_t exp[] = { 7, 12, 12, 0x05 };
        asm_mem_expect_bytes(ARCH_X86,
            "byte 1 + 2 * 3, (1 + 2) << 2, 1 + 2 << 2, (0x0f & 0x07) ^ 0x02\n",
            exp, sizeof(exp), "expression precedence");
    }
    /* Address arithmetic & bitwise yielding integer */
    {
        const uint8_t exp[] = { 0x34, 0x12, 0x03 };
        asm_mem_expect_bytes(ARCH_X86,
            "org 0x1234\nstart:\nword start & 0xffff\nbyte end - start\nend:\n",
            exp, sizeof(exp), "address bitwise and diff");
    }
    /* Signed / unsigned data bounds: byte -128..255 */
    {
        const uint8_t exp[] = { 0x80, 0xFF };
        asm_mem_expect_bytes(ARCH_X86, "byte -128, 255\n", exp, sizeof(exp), "byte min/max");
    }
    asm_mem_expect_err(ARCH_X86, "byte -129\n", "out of range", "byte -129 underflow");
    /* org after label is error */
    asm_mem_expect_err(ARCH_X86, "start:\norg 0x100\n", "before the first label", "org after label");
    /* align boundary non-power-of-2 */
    asm_mem_expect_err(ARCH_X86, "align 3\n", "power of two", "align non-power-of-two");
}

static void test_x86_encoding_rules(void) {
    /* add rax, -1 (imm8: 48 83 C0 FF) vs add rax, 255 (imm32 acc: 48 05 FF 00 00 00) */
    {
        const uint8_t exp[] = { 0x48, 0x83, 0xC0, 0xFF,  0x48, 0x05, 0xFF, 0x00, 0x00, 0x00 };
        asm_mem_expect_bytes(ARCH_X86, "add rax, -1\nadd rax, 255\n", exp, sizeof(exp), "add rax -1 vs 255");
    }
    /* mov rax, 0 retains 64-bit MOV (48 C7 C0 00 00 00 00) */
    {
        const uint8_t exp[] = { 0x48, 0xC7, 0xC0, 0x00, 0x00, 0x00, 0x00 };
        asm_mem_expect_bytes(ARCH_X86, "mov rax, 0\n", exp, sizeof(exp), "mov rax, 0 retains 64-bit");
    }
    /* mov rax, item uses full 64-bit immediate field (48 B8 <8 bytes>) */
    {
        const uint8_t exp[] = { 0x48, 0xB8, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
        asm_mem_expect_bytes(ARCH_X86, "mov rax, item\nitem:\n", exp, sizeof(exp), "mov rax, item imm64");
    }
    /* [item + rbx] in 64-bit mode is an error, [abs item + rbx] is legal */
    asm_mem_expect_err(ARCH_X86, "item:\nmov eax, [item + rbx]\n", "cannot combine image address", "[item+rbx] error in 64-bit");
    {
        const uint8_t exp[] = { 0x8B, 0x83, 0x00, 0x00, 0x00, 0x00 }; /* disp32 reserved for label-dep */
        asm_mem_expect_bytes(ARCH_X86, "item:\nmov eax, [abs item + rbx]\n", exp, sizeof(exp), "[abs item + rbx] disp32");
    }
    /* Pure number [0xb8000] uses absolute addressing in 64-bit mode (SIB 0x25) */
    {
        const uint8_t exp[] = { 0x8B, 0x04, 0x25, 0x00, 0x80, 0x0B, 0x00 };
        asm_mem_expect_bytes(ARCH_X86, "mov eax, [0xb8000]\n", exp, sizeof(exp), "[0xb8000] absolute in 64-bit");
    }
    /* [rdi + rcx*4] -> 89 04 8F */
    {
        const uint8_t exp[] = { 0x89, 0x04, 0x8F };
        asm_mem_expect_bytes(ARCH_X86, "mov [rdi + rcx*4], eax\n", exp, sizeof(exp), "SIB scale*4");
    }
    /* rep movsb -> F3 A4, lock add qword [rdi], 1 -> F0 48 83 07 01 */
    {
        const uint8_t exp[] = { 0xF3, 0xA4, 0xF0, 0x48, 0x83, 0x07, 0x01 };
        asm_mem_expect_bytes(ARCH_X86, "rep movsb\nlock add qword [rdi], 1\n", exp, sizeof(exp), "rep and lock prefixes");
    }
    /* Far jmp in 16-bit mode */
    {
        const uint8_t exp[] = { 0xEA, 0x00, 0x10, 0x08, 0x00 };
        asm_mem_expect_bytes(ARCH_X86, "bits 16\njmp 0x08:0x1000\n", exp, sizeof(exp), "far jmp 16-bit");
    }
    /* Multi-branch cascading relaxation */
    {
        AsmContext ctx;
        asm_init(&ctx, ARCH_X86);
        ByteBuf bin;
        bytebuf_init(&bin);
        /* First jz is 126 bytes away initially; second jmp widens from 2->5 (+3), pushing first jz to 129 -> widens to 0F 84! */
        const char *src =
            "jz far_end\n"
            "jmp after_pad\n"
            "fill 124\n"
            "far_end:\n"
            "fill 10\n"
            "after_pad:\n"
            "ret\n";
        bool ok = asm_assemble_memory(&ctx, "relax.asm", src, strlen(src), &bin);
        CHECK(ok && bin.data[0] == 0x0F && bin.data[1] == 0x84 && bin.data[6] == 0xE9,
              "cascading branch relaxation widens both jz and jmp");
        bytebuf_free(&bin);
        asm_free(&ctx);
    }
}

static void test_x86_disasm_roundtrip(void) {
    /* Assemble a rich 64-bit program, disassemble in source mode, re-assemble, and verify identical bytes! */
    const char *src64 =
        "bits 64\n"
        "org 0x400000\n"
        "start:\n"
        "\tpush rbp\n"
        "\tmov rbp, rsp\n"
        "\tsub rsp, 32\n"
        "\tmov eax, 0x28\n"
        "\tbsf ecx, eax\n"
        "\tlea rdx, [msg]\n"
        "\tmov qword [rbp - 8], rdx\n"
        "\tmovzx eax, byte [rdx + rcx*1]\n"
        "\tcmp eax, 0\n"
        "\tje done\n"
        "\tadd rax, -1\n"
        "\timul rax, rcx, 7\n"
        "\tshl rax, 3\n"
        "\tlock add dword [rdi + 4], 1\n"
        "\trep movsb\n"
        "\tcmovne rax, rdx\n"
        "\tsetne al\n"
        "\tbswap rax\n"
        "done:\n"
        "\tleave\n"
        "\tret\n"
        "msg:\n"
        "\tnop\n";

    AsmContext c1; asm_init(&c1, ARCH_X86);
    ByteBuf b1; bytebuf_init(&b1);
    bool ok1 = asm_assemble_memory(&c1, "rt64.asm", src64, strlen(src64), &b1);
    if (!ok1) diag_print_all(&c1.diags, stderr);
    CHECK(ok1, "x86-64 roundtrip initial assemble");

    /* Disassemble to tmp buffer via tmpfile() */
    FILE *tf = tmpfile();
    X86DisasmOpts dopts = { .bits = 64, .org = 0x400000, .source_mode = true };
    x86_disasm_buffer(b1.data, b1.len, &dopts, tf);
    long sz = ftell(tf);
    rewind(tf);
    char *dis_src = xmalloc((size_t)sz + 1);
    size_t nr = fread(dis_src, 1, (size_t)sz, tf);
    dis_src[nr] = '\0';
    fclose(tf);

    AsmContext c2; asm_init(&c2, ARCH_X86);
    ByteBuf b2; bytebuf_init(&b2);
    bool ok2 = asm_assemble_memory(&c2, "rt64_re.asm", dis_src, nr, &b2);
    if (!ok2) {
        fprintf(stderr, "Disassembled x86-64:\n%s\n", dis_src);
        diag_print_all(&c2.diags, stderr);
    }
    CHECK(ok2 && b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "x86-64 disasm -> re-assemble byte-identical roundtrip");

    free(dis_src);
    bytebuf_free(&b1); bytebuf_free(&b2);
    asm_free(&c1); asm_free(&c2);
}

static void test_aarch64(void) {
    /* Bitmask immediate round-trip */
    static const uint64_t masks64[] = {
        0x1, 0xFF, 0xFFFF, 0xFFFFFFFFULL, 0x00FF00FF00FF00FFULL,
        0x5555555555555555ULL, 0xAAAAAAAAAAAAAAAAULL, 0x8000000000000001ULL,
        0x00000000FFFFFF00ULL, 0xFFFFFFFFFFFFF000ULL,
    };
    for (size_t i = 0; i < sizeof(masks64) / sizeof(masks64[0]); i++) {
        uint32_t n = 0, r = 0, s = 0;
        uint64_t dec = 0;
        bool eok = a64_encode_bitmask_imm(masks64[i], 64, &n, &r, &s);
        bool dok = eok && a64_decode_bitmask_imm(n, r, s, 64, &dec);
        CHECK(dok && dec == masks64[i], "aarch64 bitmask imm roundtrip");
    }

    /* Known exact AArch64 encodings */
    {
        /* mov x0, #1 -> d2800020 (little endian: 20 00 80 D2) */
        const uint8_t exp[] = { 0x20, 0x00, 0x80, 0xD2 };
        asm_mem_expect_bytes(ARCH_AARCH64, "mov x0, #1\n", exp, sizeof(exp), "a64: mov x0, #1");
    }
    {
        /* nop -> d503201f; ret -> d65f03c0 */
        const uint8_t exp[] = { 0x1F, 0x20, 0x03, 0xD5,  0xC0, 0x03, 0x5F, 0xD6 };
        asm_mem_expect_bytes(ARCH_AARCH64, "nop\nret\n", exp, sizeof(exp), "a64: nop + ret");
    }
    {
        /* mrs x0, nzcv -> d53b4200 */
        const uint8_t exp[] = { 0x00, 0x42, 0x3B, 0xD5 };
        asm_mem_expect_bytes(ARCH_AARCH64, "mrs x0, nzcv\n", exp, sizeof(exp), "a64: mrs x0, nzcv");
    }

    /* AArch64 error checks */
    asm_mem_expect_err(ARCH_AARCH64, "bits 32\nnop\n", "only supports 'bits 64'", "a64: bits 32 error");
    asm_mem_expect_err(ARCH_AARCH64, "b target\nbyte 0\ntarget:\nnop\n", "aligned", "a64: misaligned branch");
    asm_mem_expect_err(ARCH_AARCH64, "mov x0, 0x12345678\n", "cannot be encoded", "a64: unencodable mov imm");

    /* Comprehensive AArch64 assemble -> disassemble -> re-assemble byte-identical round-trip! */
    const char *src_a64 =
        "bits 64\n"
        "org 0x80000\n"
        "entry:\n"
        "\tstp x29, x30, [sp, -16]!\n"
        "\tmov x29, sp\n"
        "\tadrp x0, table\n"
        "\tadr x1, table\n"
        "\tmovz x2, 0x1234\n"
        "\tmovk x2, 0x5678, lsl 16\n"
        "\tmov x3, -1\n"
        "\tmov x4, 0x00ff00ff00ff00ff\n"
        "\tadd x5, x2, 0x1000\n"
        "\tsubs x6, x5, x2, lsl 2\n"
        "\tcmp x6, 0\n"
        "\tb.eq .done\n"
        "\tand x7, x4, 0xff\n"
        "\torr x8, x7, x3, ror 4\n"
        "\teor x9, x8, x7\n"
        "\tmul x10, x8, x9\n"
        "\tmadd x11, x10, x2, x3\n"
        "\tudiv x12, x11, x2\n"
        "\tsdiv x13, x11, x2\n"
        "\tlsl x14, x12, 5\n"
        "\tlsr x15, x14, 3\n"
        "\tasr x16, x15, 1\n"
        "\tror x17, x16, 7\n"
        "\trbit x18, x17\n"
        "\tclz x19, x18\n"
        "\tcsel x0, x18, x19, gt\n"
        "\tcset x1, ne\n"
        "\tccmp x0, 5, 4, eq\n"
        "\tldr x20, [x29, 8]\n"
        "\tstr x20, [x29, 16]\n"
        "\tldr x21, [x29, x2, lsl 3]\n"
        "\tldur x22, [x29, -8]\n"
        "\tldr x23, [x29], 8\n"
        "\tstr x23, [x29, -8]!\n"
        "\tldr x24, table\n"
        "\tldaxr x25, [x29]\n"
        "\tstlxr w26, x25, [x29]\n"
        "\tldar x27, [x29]\n"
        "\tstlr x27, [x29]\n"
        "\tmrs x28, sctlr_el1\n"
        "\tmsr tpidr_el0, x28\n"
        "\tmsr daifclr, 0xf\n"
        "\tdmb ish\n"
        "\tdsb sy\n"
        "\tisb\n"
        "\tcbnz x0, .done\n"
        "\ttbz x1, 3, .done\n"
        "\tbl helper\n"
        ".done:\n"
        "\tldp x29, x30, [sp], 16\n"
        "\tret\n"
        "helper:\n"
        "\tsvc 0\n"
        "\tret\n"
        "align 8\n"
        "table:\n"
        "\tdword 0x11223344\n";

    AsmContext c1; asm_init(&c1, ARCH_AARCH64);
    ByteBuf b1; bytebuf_init(&b1);
    bool ok1 = asm_assemble_memory(&c1, "rt_a64.asm", src_a64, strlen(src_a64), &b1);
    if (!ok1) diag_print_all(&c1.diags, stderr);
    CHECK(ok1, "aarch64 roundtrip initial assemble");

    FILE *tf = tmpfile();
    A64DisasmOpts dopts = { .org = 0x80000, .source_mode = true };
    a64_disasm_buffer(b1.data, b1.len, &dopts, tf);
    long sz = ftell(tf);
    rewind(tf);
    char *dis_src = xmalloc((size_t)sz + 1);
    size_t nr = fread(dis_src, 1, (size_t)sz, tf);
    dis_src[nr] = '\0';
    fclose(tf);

    AsmContext c2; asm_init(&c2, ARCH_AARCH64);
    ByteBuf b2; bytebuf_init(&b2);
    bool ok2 = asm_assemble_memory(&c2, "rt_a64_re.asm", dis_src, nr, &b2);
    if (!ok2) {
        fprintf(stderr, "Disassembled AArch64:\n%s\n", dis_src);
        diag_print_all(&c2.diags, stderr);
    }
    CHECK(ok2 && b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "aarch64 disasm -> re-assemble byte-identical roundtrip");

    free(dis_src);
    bytebuf_free(&b1); bytebuf_free(&b2);
    asm_free(&c1); asm_free(&c2);
}

static void asm_mem_expect_same(Arch arch, const char *src_ext, const char *src_raw,
                                size_t expected_len, const char *desc) {
    AsmContext c1, c2;
    asm_init(&c1, arch);
    asm_init(&c2, arch);
    ByteBuf b1, b2;
    bytebuf_init(&b1);
    bytebuf_init(&b2);
    bool ok1 = asm_assemble_memory(&c1, "ext.asm", src_ext, strlen(src_ext), &b1);
    bool ok2 = asm_assemble_memory(&c2, "raw.asm", src_raw, strlen(src_raw), &b2);
    if (!ok1) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): ext assembly error:\n", desc);
        diag_print_all(&c1.diags, stderr);
    } else if (!ok2) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): raw assembly error:\n", desc);
        diag_print_all(&c2.diags, stderr);
    } else if (b1.len != b2.len || (b1.len > 0 && memcmp(b1.data, b2.data, b1.len) != 0)) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): byte mismatch vs handwritten expansion\n  ext (%zu):", desc, b1.len);
        for (size_t i = 0; i < b1.len; i++) fprintf(stderr, " %02X", b1.data[i]);
        fprintf(stderr, "\n  raw (%zu):", b2.len);
        for (size_t i = 0; i < b2.len; i++) fprintf(stderr, " %02X", b2.data[i]);
        fprintf(stderr, "\n");
    } else if (expected_len != (size_t)-1 && b1.len != expected_len) {
        g_fail++;
        fprintf(stderr, "FAIL (%s): expected %zu bytes, got %zu\n", desc, expected_len, b1.len);
    } else {
        g_pass++;
    }
    bytebuf_free(&b1);
    bytebuf_free(&b2);
    asm_free(&c1);
    asm_free(&c2);
}

#if defined(__aarch64__) && defined(__linux__)
static void *jit_a64(const char *src, size_t *out_len) {
    AsmContext ctx;
    asm_init(&ctx, ARCH_AARCH64);
    ByteBuf bin;
    bytebuf_init(&bin);
    bool ok = asm_assemble_memory(&ctx, "jit.asm", src, strlen(src), &bin);
    if (!ok) {
        diag_print_all(&ctx.diags, stderr);
        bytebuf_free(&bin);
        asm_free(&ctx);
        return NULL;
    }
    size_t map_sz = (bin.len + 4095) & ~(size_t)4095;
    if (map_sz == 0) map_sz = 4096;
    void *mem = mmap(NULL, map_sz, PROT_READ | PROT_WRITE | PROT_EXEC,
                     MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (mem == MAP_FAILED) {
        bytebuf_free(&bin);
        asm_free(&ctx);
        return NULL;
    }
    memcpy(mem, bin.data, bin.len);
    __builtin___clear_cache((char *)mem, (char *)mem + bin.len);
    if (out_len) *out_len = map_sz;
    bytebuf_free(&bin);
    asm_free(&ctx);
    return mem;
}
#endif

static void test_scoped_extensions(void) {
    /* 1. Contract completeness validation */
    CHECK(ext_validate_contracts(), "scoped_ext: all machine-effect contracts complete");

    /* 2. Spec exact example: add_bytes on x86-64 == 22 bytes, byte-identical to raw */
    asm_mem_expect_same(ARCH_X86,
        "add_bytes:\n"
        "\tdo\n"
        "\t\tlet p @ rsi\n"
        "\t\tlet n @ rcx\n"
        "\t\tlet sum @ rax\n"
        "\t\tlet b @ rdx\n"
        "\t\tif n ~= 0 then\n"
        "\t\t\trepeat\n"
        "\t\t\t\tb = mem8[p]\n"
        "\t\t\t\tsum = sum + b\n"
        "\t\t\t\tp = p + 1\n"
        "\t\t\t\tsub rcx, 1\n"
        "\t\t\tuntil flags.z\n"
        "\t\tend\n"
        "\tend\n"
        "\tret\n",
        "add_bytes:\n"
        "\ttest rcx, rcx\n"
        "\tjz .done\n"
        ".loop:\n"
        "\tmovzx edx, byte [rsi]\n"
        "\tadd rax, rdx\n"
        "\tadd rsi, 1\n"
        "\tsub rcx, 1\n"
        "\tjnz .loop\n"
        ".done:\n"
        "\tret\n",
        22, "scoped_ext: add_bytes x86-64 exact 22 bytes");

    /* 3. Spec exact example: add_bytes on AArch64 == 28 bytes (7 insns), byte-identical */
    asm_mem_expect_same(ARCH_AARCH64,
        "add_bytes:\n"
        "\tdo\n"
        "\t\tlet p @ x0\n"
        "\t\tlet n @ x1\n"
        "\t\tlet sum @ x2\n"
        "\t\tlet b @ x3\n"
        "\t\tif n ~= 0 then\n"
        "\t\t\trepeat\n"
        "\t\t\t\tb = mem8[p]\n"
        "\t\t\t\tsum = sum + b\n"
        "\t\t\t\tp = p + 1\n"
        "\t\t\t\tsubs x1, x1, #1\n"
        "\t\t\tuntil flags.z\n"
        "\t\tend\n"
        "\tend\n"
        "\tret\n",
        "add_bytes:\n"
        "\tcbz x1, .done\n"
        ".loop:\n"
        "\tldrb w3, [x0]\n"
        "\tadd x2, x2, x3\n"
        "\tadd x0, x0, #1\n"
        "\tsubs x1, x1, #1\n"
        "\tb.ne .loop\n"
        ".done:\n"
        "\tret\n",
        28, "scoped_ext: add_bytes AArch64 exact 28 bytes");

    /* 4. Empty do..end and let emit 0 bytes; do: and end: still work as raw labels */
    {
        const uint8_t empty[] = { 0x90 };
        asm_mem_expect_bytes(ARCH_X86,
            "do:\n\tdo\n\t\tlet n @ rcx\n\tend\nend:\n\tnop\n",
            empty, sizeof(empty), "scoped_ext: empty do..end + do:/end: labels");
    }

    /* 5. Stage 1 word ops, shifts (0,1,2,63), narrow mem (8/16/32/64), flag guards on x86-64 */
    asm_mem_expect_same(ARCH_X86,
        "s1_x64:\n"
        "\tdo\n"
        "\t\tlet a @ rax\n"
        "\t\tlet b @ rsi\n"
        "\t\tlet p @ r8\n"
        "\t\ta = a\n"
        "\t\ta = b\n"
        "\t\ta = a - b\n"
        "\t\ta = a - 7\n"
        "\t\ta = a & b\n"
        "\t\ta = a | b\n"
        "\t\ta = a ~ b\n"
        "\t\ta = a << 0\n"
        "\t\ta = a << 1\n"
        "\t\ta = a << 2\n"
        "\t\ta = a >> 63\n"
        "\t\ta = mem16[p]\n"
        "\t\tmem8[p] = b\n"
        "\t\tmem16[p] = b\n"
        "\t\ta = mem32[p]\n"
        "\t\tmem32[p] = b\n"
        "\t\ta = mem64[p]\n"
        "\t\tmem64[p] = b\n"
        "\t\tif flags.c then\n\t\t\tnop\n\t\tend\n"
        "\t\tif flags.n then\n\t\t\tnop\n\t\tend\n"
        "\t\tif flags.v then\n\t\t\tnop\n\t\tend\n"
        "\tend\n",
        "s1_x64:\n"
        "\tmov rax, rax\n"
        "\tmov rax, rsi\n"
        "\tsub rax, rsi\n"
        "\tsub rax, 7\n"
        "\tand rax, rsi\n"
        "\tor rax, rsi\n"
        "\txor rax, rsi\n"
        "\tshl rax, 0\n"
        "\tshl rax, 1\n"
        "\tshl rax, 2\n"
        "\tshr rax, 63\n"
        "\tmovzx eax, word [r8]\n"
        "\tmov byte [r8], sil\n"
        "\tmov word [r8], si\n"
        "\tmov eax, dword [r8]\n"
        "\tmov dword [r8], esi\n"
        "\tmov rax, qword [r8]\n"
        "\tmov qword [r8], rsi\n"
        "\tjnc .l1\n\tnop\n.l1:\n"
        "\tjns .l2\n\tnop\n.l2:\n"
        "\tjno .l3\n\tnop\n.l3:\n",
        (size_t)-1, "scoped_ext: stage1 all forms x86-64");

    /* 6. Stage 1 all forms on AArch64 */
    asm_mem_expect_same(ARCH_AARCH64,
        "s1_a64:\n"
        "\tdo\n"
        "\t\tlet a @ x0\n"
        "\t\tlet b @ x1\n"
        "\t\tlet p @ x2\n"
        "\t\ta = a\n"
        "\t\ta = b\n"
        "\t\ta = a - b\n"
        "\t\ta = a + 4096\n"
        "\t\ta = a & b\n"
        "\t\ta = a | b\n"
        "\t\ta = a ~ b\n"
        "\t\ta = a << 0\n"
        "\t\ta = a << 1\n"
        "\t\ta = a >> 63\n"
        "\t\ta = mem8[p]\n"
        "\t\tmem8[p] = b\n"
        "\t\ta = mem16[p]\n"
        "\t\tmem16[p] = b\n"
        "\t\ta = mem32[p]\n"
        "\t\tmem32[p] = b\n"
        "\t\ta = mem64[p]\n"
        "\t\tmem64[p] = b\n"
        "\t\tif flags.c then\n\t\t\tnop\n\t\tend\n"
        "\t\tif flags.n then\n\t\t\tnop\n\t\tend\n"
        "\t\tif flags.v then\n\t\t\tnop\n\t\tend\n"
        "\tend\n",
        "s1_a64:\n"
        "\tmov x0, x0\n"
        "\tmov x0, x1\n"
        "\tsub x0, x0, x1\n"
        "\tadd x0, x0, #4096\n"
        "\tand x0, x0, x1\n"
        "\torr x0, x0, x1\n"
        "\teor x0, x0, x1\n"
        "\tlsl x0, x0, #0\n"
        "\tlsl x0, x0, #1\n"
        "\tlsr x0, x0, #63\n"
        "\tldrb w0, [x2]\n"
        "\tstrb w1, [x2]\n"
        "\tldrh w0, [x2]\n"
        "\tstrh w1, [x2]\n"
        "\tldr w0, [x2]\n"
        "\tstr w1, [x2]\n"
        "\tldr x0, [x2]\n"
        "\tstr x1, [x2]\n"
        "\tb.cc .l1\n\tnop\n.l1:\n"
        "\tb.pl .l2\n\tnop\n.l2:\n"
        "\tb.vc .l3\n\tnop\n.l3:\n",
        (size_t)-1, "scoped_ext: stage1 all forms AArch64");

    /* 6b. Paired `let` binding lists: let a @ r1, b @ r2, ... */
    asm_mem_expect_same(ARCH_X86,
        "paired_let_x64:\n"
        "\tdo\n"
        "\t\tlet a @ rax, b @ rbx, c @ rcx\n"
        "\t\ta = b\n"
        "\t\ta = a + c\n"
        "\tend\n"
        "\tret\n",
        "paired_let_x64:\n"
        "\tmov rax, rbx\n"
        "\tadd rax, rcx\n"
        "\tret\n",
        7, "ext: paired let list on x86-64 matches raw assembly");
    asm_mem_expect_same(ARCH_AARCH64,
        "paired_let_a64:\n"
        "\tdo\n"
        "\t\tlet a @ x0, b @ x1, c @ x2\n"
        "\t\ta = b\n"
        "\t\ta = a + c\n"
        "\tend\n"
        "\tret\n",
        "paired_let_a64:\n"
        "\tmov x0, x1\n"
        "\tadd x0, x0, x2\n"
        "\tret\n",
        12, "ext: paired let list on AArch64 matches raw assembly");
    {
        ByteBuf eb;
        bytebuf_init(&eb);
        AsmContext ec;
        asm_init(&ec, ARCH_X86);
        const char *bad1 = "bits 64\ndo\nlet a @ rax, a @ rbx\nend\n";
        CHECK(!asm_assemble_memory(&ec, "p1.asm", bad1, strlen(bad1), &eb),
              "ext: reject duplicate alias within paired let list");
        asm_free(&ec);
        bytebuf_clear(&eb);
        asm_init(&ec, ARCH_X86);
        const char *bad2 = "bits 64\ndo\nlet a @ rax,\nend\n";
        CHECK(!asm_assemble_memory(&ec, "p2.asm", bad2, strlen(bad2), &eb),
              "ext: reject trailing comma in paired let list");
        asm_free(&ec);
        bytebuf_clear(&eb);
        asm_init(&ec, ARCH_AARCH64);
        const char *bad3 = "do\nlet a @ x0, b @ sp\nend\n";
        CHECK(!asm_assemble_memory(&ec, "p3.asm", bad3, strlen(bad3), &eb),
              "ext: reject ineligible register in second pair of let list");
        asm_free(&ec);
        bytebuf_free(&eb);
    }

    /* 7. Stage 2 & 3: if/elseif/elseif/else, while, repeat, break, continue, goto, private label scope preservation */
    asm_mem_expect_same(ARCH_X86,
        "s23_x64:\n"
        "\tdo\n"
        "\t\tlet x @ rax\n"
        "\t\tlet y @ rbx\n"
        "\t\tif x == 0 then\n"
        "\t\t\tret\n"
        "\t\telseif y ~= 0 then\n"
        "\t\t\ty = y - 1\n"
        "\t\telseif flags.z then\n"
        "\t\t\tx = x + 1\n"
        "\t\telse\n"
        "\t\t\tgoto .user_exit\n"
        "\t\tend\n"
        "\t\twhile x ~= 0 do\n"
        "\t\t\tif y == 0 then\n"
        "\t\t\t\tbreak\n"
        "\t\t\tend\n"
        "\t\t\tx = x - 1\n"
        "\t\t\tcontinue\n"
        "\t\tend\n"
        "\t\trepeat\n"
        "\t\t\tif x == 0 then\n"
        "\t\t\t\tcontinue\n"
        "\t\t\tend\n"
        "\t\t\ty = y + 1\n"
        "\t\tuntil flags.z\n"
        "\tend\n"
        ".user_exit:\n"
        "\tret\n",
        "s23_x64:\n"
        "\ttest rax, rax\n\tjnz .e1\n"
        "\tret\n\tjmp .ifend\n"
        ".e1:\n"
        "\ttest rbx, rbx\n\tjz .e2\n"
        "\tsub rbx, 1\n\tjmp .ifend\n"
        ".e2:\n"
        "\tjnz .el\n"
        "\tadd rax, 1\n\tjmp .ifend\n"
        ".el:\n"
        "\tjmp .user_exit\n"
        ".ifend:\n"
        ".wtest:\n"
        "\ttest rax, rax\n\tjz .wend\n"
        "\ttest rbx, rbx\n\tjnz .i2\n"
        "\tjmp .wend\n"
        ".i2:\n"
        "\tsub rax, 1\n"
        "\tjmp .wtest\n"
        "\tjmp .wtest\n"
        ".wend:\n"
        ".rhead:\n"
        "\ttest rax, rax\n\tjnz .i3\n"
        "\tjmp .rtest\n"
        ".i3:\n"
        "\tadd rbx, 1\n"
        ".rtest:\n"
        "\tjnz .rhead\n"
        ".user_exit:\n"
        "\tret\n",
        (size_t)-1, "scoped_ext: stage2/3 control flow & .local scope preservation");

    /* 8. Rejection fixtures */
    asm_mem_expect_err(ARCH_X86, "bits 32\ndo\nend\n", "64-bit", "ext: do in bits 32");
    asm_mem_expect_err(ARCH_X86, "do\nlet p @ rsp\nend\n", "eligible", "ext: rsp excluded");
    asm_mem_expect_err(ARCH_AARCH64, "do\nlet p @ sp\nend\n", "eligible", "ext: sp excluded");
    asm_mem_expect_err(ARCH_AARCH64, "do\nlet p @ xzr\nend\n", "eligible", "ext: xzr excluded");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax\nlet a @ rbx\nend\n", "already active", "ext: duplicate alias");
    asm_mem_expect_err(ARCH_X86, "do\nlet rax @ rbx\nend\n", "register name", "ext: alias named reg");
    asm_mem_expect_err(ARCH_X86, "do\nlet while @ rax\nend\n", "syntax word", "ext: alias named keyword");
    asm_mem_expect_err(ARCH_X86, "do\nif rax == 0 then\nlet t @ rbx\nelseif t == 0 then\nend\nend\n",
                       "not an eligible", "ext: elseif guard outside preceding arm scope");
    asm_mem_expect_err(ARCH_X86, "do\nrax = rbx - rax\nend\n", "repeat destination", "ext: a = b - a rejected");
    asm_mem_expect_err(ARCH_AARCH64, "do\nlet a @ x0\na = 0x12345678\nend\n", "cannot be encoded", "ext: a64 multi-insn imm load rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax, b @ rbx\nif a < b then\nend\nend\n", "signedness", "ext: bare < rejected on x64");
    asm_mem_expect_err(ARCH_AARCH64, "do\nlet a @ x0, b @ x1\nif a <= b then\nend\nend\n", "signedness", "ext: bare <= rejected on a64");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax\nif ~flags.x then\nend\nend\n", "unknown flag", "ext: ~flags.x rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax\na <<= 64\nend\n", "out of range", "ext: compound shift 64 rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax\nmatch a\nend\nend\n", "at least one 'when'", "ext: empty match rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet a @ rax\nmatch a\nelse\nend\nend\n", "expected 'when'", "ext: match without when rejected");
    asm_mem_expect_err(ARCH_X86, "do\nwhen 1 then\nend\n", "'when' without matching", "ext: bare when outside match rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet match @ rax\nend\n", "syntax word", "ext: alias named match rejected");
    asm_mem_expect_err(ARCH_X86, "do\nlet when @ rax\nend\n", "syntax word", "ext: alias named when rejected");
    asm_mem_expect_err(ARCH_X86, "fn:\ndo\nlet a @ rax\nmatch a\nwhen 1, 1 goto .t\nend\n.t:\nend\n",
                       "duplicate case constant", "ext: duplicate constant in same when rejected");
    asm_mem_expect_err(ARCH_AARCH64, "ZERO = 0\nfn:\ndo\nlet a @ x0\nmatch a\nwhen 0 goto .t\nwhen ZERO goto .t\nend\n.t:\nend\n",
                       "duplicate case constant", "ext: duplicate 0 and ZERO across arms rejected");
    asm_mem_expect_err(ARCH_X86, "lbl:\ndo\nlet a @ rax\nmatch a\nwhen lbl goto .t\nend\n.t:\nend\n",
                       "relocatable", "ext: relocatable match case constant rejected on x64");
    asm_mem_expect_err(ARCH_AARCH64, "lbl:\ndo\nlet a @ x0\nmatch a\nwhen lbl goto .t\nend\n.t:\nend\n",
                       "relocatable", "ext: relocatable match case constant rejected on a64");
    asm_mem_expect_err(ARCH_AARCH64, "fn:\ndo\nlet a @ x0\nmatch a\nwhen 4097 goto .t\nend\n.t:\nend\n",
                       "out of range", "ext: unencodable match constant rejected on a64");
    asm_mem_expect_err(ARCH_X86, "fn:\ndo\nlet a @ rax\nmatch a\nwhen 0x100000000 goto .t\nend\n.t:\nend\n",
                       "out of range", "ext: unencodable match constant rejected on x64");
    asm_mem_expect_err(ARCH_AARCH64, "fn:\ndo\nlet a @ x0\nmatch a\nwhen 1 goto .t\na = 2\nend\n.t:\nend\n",
                       "expected 'when', 'else', or 'end'", "ext: stray stmt after when goto rejected");
    asm_mem_expect_err(ARCH_AARCH64, "fn:\ndo\nlet a @ x0\nmatch a\nwhen 1 goto .t\nelse goto .t\na = 2\nend\n.t:\nend\n",
                       "expected 'end'", "ext: stray stmt after else goto rejected");
    asm_mem_expect_err(ARCH_X86, "do\nrax = rax << 64\nend\n", "out of range", "ext: shift by 64 rejected");
    asm_mem_expect_err(ARCH_AARCH64, "do\nx0 = x0 << 64\nend\n", "out of range", "ext: a64 shift 64 rejected");
    asm_mem_expect_err(ARCH_AARCH64, "do\nx0 = x0 + 4097\nend\n", "not directly encodable", "ext: a64 unencodable imm");
    asm_mem_expect_err(ARCH_X86, "do\nrax = rax + 0x80000000\nend\n", "not directly encodable", "ext: x64 unencodable imm");
    asm_mem_expect_err(ARCH_X86, "do\nbreak\nend\n", "outside of any enclosing loop", "ext: break outside loop");
    asm_mem_expect_err(ARCH_X86, "do\ncontinue\nend\n", "outside of any enclosing loop", "ext: continue outside loop");
    asm_mem_expect_err(ARCH_X86, "do\nbyte 1\nend\n", "not permitted", "ext: directive inside do");
    asm_mem_expect_err(ARCH_X86, "do\nrepeat\nnop\nend\nend\n", "until", "ext: repeat closed by end");
    asm_mem_expect_err(ARCH_X86, "do\nnop\n", "unterminated", "ext: unterminated do");

    /* 8b. Features #1-#5: mem offset, d = k, compound updates, comparison guards, ~flags.* */
    asm_mem_expect_same(ARCH_X86,
        "OFF = 16\n"
        "K = 42\n"
        "ergo_x64:\n"
        "\tdo\n"
        "\t\tlet a @ rax, b @ rcx, p @ rsi\n"
        "\t\ta = 0\n"
        "\t\ta = K\n"
        "\t\ta = -1\n"
        "\t\ta = mem8[p + 1]\n"
        "\t\tmem8[p + 1] = b\n"
        "\t\ta = mem16[p + 2]\n"
        "\t\tmem16[p - 2] = b\n"
        "\t\ta = mem32[p + 4]\n"
        "\t\tmem32[p - 4] = b\n"
        "\t\ta = mem64[p + OFF]\n"
        "\t\tmem64[p - 8] = b\n"
        "\t\ta += b\n"
        "\t\ta += 8\n"
        "\t\ta -= b\n"
        "\t\ta -= 1\n"
        "\t\ta &= b\n"
        "\t\ta |= b\n"
        "\t\ta ~= b\n"
        "\t\ta <<= 3\n"
        "\t\ta >>= 2\n"
        "\t\tif ~flags.z then\n"
        "\t\t\ta += 1\n"
        "\t\telseif ~flags.c then\n"
        "\t\t\ta += 2\n"
        "\t\telseif ~flags.n then\n"
        "\t\t\ta += 3\n"
        "\t\telseif ~flags.v then\n"
        "\t\t\ta += 4\n"
        "\t\tend\n"
        "\t\tif a == 0 then\n"
        "\t\t\ta += 1\n"
        "\t\tend\n"
        "\t\tif a == K then\n"
        "\t\t\ta += 1\n"
        "\t\telseif a ~= b then\n"
        "\t\t\ta += 2\n"
        "\t\telseif a <u b then\n"
        "\t\t\ta += 3\n"
        "\t\telseif a <=u 10 then\n"
        "\t\t\ta += 4\n"
        "\t\telseif a >u b then\n"
        "\t\t\ta += 5\n"
        "\t\telseif a >=u 1 then\n"
        "\t\t\ta += 6\n"
        "\t\telseif a <s b then\n"
        "\t\t\ta += 7\n"
        "\t\telseif a <=s 5 then\n"
        "\t\t\ta += 8\n"
        "\t\telseif a >s b then\n"
        "\t\t\ta += 9\n"
        "\t\telseif a >=s 0 then\n"
        "\t\t\ta += 10\n"
        "\t\tend\n"
        "\t\tret\n"
        "\tend\n",
        "OFF = 16\n"
        "K = 42\n"
        "ergo_x64:\n"
        "\tmov rax, 0\n"
        "\tmov rax, K\n"
        "\tmov rax, -1\n"
        "\tmovzx eax, byte [rsi + 1]\n"
        "\tmov byte [rsi + 1], cl\n"
        "\tmovzx eax, word [rsi + 2]\n"
        "\tmov word [rsi - 2], cx\n"
        "\tmov eax, dword [rsi + 4]\n"
        "\tmov dword [rsi - 4], ecx\n"
        "\tmov rax, qword [rsi + OFF]\n"
        "\tmov qword [rsi - 8], rcx\n"
        "\tadd rax, rcx\n"
        "\tadd rax, 8\n"
        "\tsub rax, rcx\n"
        "\tsub rax, 1\n"
        "\tand rax, rcx\n"
        "\tor rax, rcx\n"
        "\txor rax, rcx\n"
        "\tshl rax, 3\n"
        "\tshr rax, 2\n"
        "\tjz .nf1\n\tadd rax, 1\n\tjmp .nfe\n"
        ".nf1:\n\tjc .nf2\n\tadd rax, 2\n\tjmp .nfe\n"
        ".nf2:\n\tjs .nf3\n\tadd rax, 3\n\tjmp .nfe\n"
        ".nf3:\n\tjo .nfe\n\tadd rax, 4\n"
        ".nfe:\n"
        "\ttest rax, rax\n\tjnz .z0\n\tadd rax, 1\n.z0:\n"
        "\tcmp rax, K\n\tjnz .c1\n\tadd rax, 1\n\tjmp .ce\n"
        ".c1:\n\tcmp rax, rcx\n\tjz .c2\n\tadd rax, 2\n\tjmp .ce\n"
        ".c2:\n\tcmp rax, rcx\n\tjae .c3\n\tadd rax, 3\n\tjmp .ce\n"
        ".c3:\n\tcmp rax, 10\n\tja .c4\n\tadd rax, 4\n\tjmp .ce\n"
        ".c4:\n\tcmp rax, rcx\n\tjbe .c5\n\tadd rax, 5\n\tjmp .ce\n"
        ".c5:\n\tcmp rax, 1\n\tjb .c6\n\tadd rax, 6\n\tjmp .ce\n"
        ".c6:\n\tcmp rax, rcx\n\tjge .c7\n\tadd rax, 7\n\tjmp .ce\n"
        ".c7:\n\tcmp rax, 5\n\tjg .c8\n\tadd rax, 8\n\tjmp .ce\n"
        ".c8:\n\tcmp rax, rcx\n\tjle .c9\n\tadd rax, 9\n\tjmp .ce\n"
        ".c9:\n\tcmp rax, 0\n\tjl .ce\n\tadd rax, 10\n"
        ".ce:\n\tret\n",
        (size_t)-1, "ext #1-#5: x86-64 byte-identical to raw assembly");

    asm_mem_expect_same(ARCH_AARCH64,
        "OFF = 16\n"
        "K = 42\n"
        "ergo_a64:\n"
        "\tdo\n"
        "\t\tlet a @ x0, b @ x1, p @ x2\n"
        "\t\ta = 0\n"
        "\t\ta = K\n"
        "\t\ta = -1\n"
        "\t\ta = mem8[p + 1]\n"
        "\t\tmem8[p + 1] = b\n"
        "\t\ta = mem16[p + 2]\n"
        "\t\tmem16[p - 2] = b\n"
        "\t\ta = mem32[p + 4]\n"
        "\t\tmem32[p - 4] = b\n"
        "\t\ta = mem64[p + OFF]\n"
        "\t\tmem64[p - 8] = b\n"
        "\t\ta += b\n"
        "\t\ta += 8\n"
        "\t\ta -= b\n"
        "\t\ta -= 1\n"
        "\t\ta &= b\n"
        "\t\ta |= b\n"
        "\t\ta ~= b\n"
        "\t\ta <<= 3\n"
        "\t\ta >>= 2\n"
        "\t\tif ~flags.z then\n"
        "\t\t\ta += 1\n"
        "\t\telseif ~flags.c then\n"
        "\t\t\ta += 2\n"
        "\t\telseif ~flags.n then\n"
        "\t\t\ta += 3\n"
        "\t\telseif ~flags.v then\n"
        "\t\t\ta += 4\n"
        "\t\tend\n"
        "\t\tif a == 0 then\n"
        "\t\t\ta += 1\n"
        "\t\tend\n"
        "\t\tif a == K then\n"
        "\t\t\ta += 1\n"
        "\t\telseif a ~= b then\n"
        "\t\t\ta += 2\n"
        "\t\telseif a <u b then\n"
        "\t\t\ta += 3\n"
        "\t\telseif a <=u 10 then\n"
        "\t\t\ta += 4\n"
        "\t\telseif a >u b then\n"
        "\t\t\ta += 5\n"
        "\t\telseif a >=u 1 then\n"
        "\t\t\ta += 6\n"
        "\t\telseif a <s b then\n"
        "\t\t\ta += 7\n"
        "\t\telseif a <=s 5 then\n"
        "\t\t\ta += 8\n"
        "\t\telseif a >s b then\n"
        "\t\t\ta += 9\n"
        "\t\telseif a >=s 0 then\n"
        "\t\t\ta += 10\n"
        "\t\tend\n"
        "\t\tret\n"
        "\tend\n",
        "OFF = 16\n"
        "K = 42\n"
        "ergo_a64:\n"
        "\tmov x0, 0\n"
        "\tmov x0, K\n"
        "\tmov x0, -1\n"
        "\tldrb w0, [x2, 1]\n"
        "\tstrb w1, [x2, 1]\n"
        "\tldrh w0, [x2, 2]\n"
        "\tstrh w1, [x2, -2]\n"
        "\tldr w0, [x2, 4]\n"
        "\tstr w1, [x2, -4]\n"
        "\tldr x0, [x2, OFF]\n"
        "\tstr x1, [x2, -8]\n"
        "\tadd x0, x0, x1\n"
        "\tadd x0, x0, 8\n"
        "\tsub x0, x0, x1\n"
        "\tsub x0, x0, 1\n"
        "\tand x0, x0, x1\n"
        "\torr x0, x0, x1\n"
        "\teor x0, x0, x1\n"
        "\tlsl x0, x0, 3\n"
        "\tlsr x0, x0, 2\n"
        "\tb.eq .nf1\n\tadd x0, x0, 1\n\tb .nfe\n"
        ".nf1:\n\tb.cs .nf2\n\tadd x0, x0, 2\n\tb .nfe\n"
        ".nf2:\n\tb.mi .nf3\n\tadd x0, x0, 3\n\tb .nfe\n"
        ".nf3:\n\tb.vs .nfe\n\tadd x0, x0, 4\n"
        ".nfe:\n"
        "\tcbnz x0, .z0\n\tadd x0, x0, 1\n.z0:\n"
        "\tcmp x0, K\n\tb.ne .c1\n\tadd x0, x0, 1\n\tb .ce\n"
        ".c1:\n\tcmp x0, x1\n\tb.eq .c2\n\tadd x0, x0, 2\n\tb .ce\n"
        ".c2:\n\tcmp x0, x1\n\tb.hs .c3\n\tadd x0, x0, 3\n\tb .ce\n"
        ".c3:\n\tcmp x0, 10\n\tb.hi .c4\n\tadd x0, x0, 4\n\tb .ce\n"
        ".c4:\n\tcmp x0, x1\n\tb.ls .c5\n\tadd x0, x0, 5\n\tb .ce\n"
        ".c5:\n\tcmp x0, 1\n\tb.lo .c6\n\tadd x0, x0, 6\n\tb .ce\n"
        ".c6:\n\tcmp x0, x1\n\tb.ge .c7\n\tadd x0, x0, 7\n\tb .ce\n"
        ".c7:\n\tcmp x0, 5\n\tb.gt .c8\n\tadd x0, x0, 8\n\tb .ce\n"
        ".c8:\n\tcmp x0, x1\n\tb.le .c9\n\tadd x0, x0, 9\n\tb .ce\n"
        ".c9:\n\tcmp x0, 0\n\tb.lt .ce\n\tadd x0, x0, 10\n"
        ".ce:\n\tret\n",
        (size_t)-1, "ext #1-#5: AArch64 byte-identical to raw assembly");

    /* 8c. Feature #6: match / when (single & multi-value, literal 0 fast-path, else, arm scope) */
    asm_mem_expect_same(ARCH_X86,
        "K1 = 1\n"
        "K2 = 2\n"
        "K3 = 7\n"
        "match_x64:\n"
        "\tdo\n"
        "\t\tlet k @ rdi, r @ rax\n"
        "\t\tmatch k\n"
        "\t\twhen 0, K1 then\n"
        "\t\t\tr = 10\n"
        "\t\twhen K2 then\n"
        "\t\t\tr = 20\n"
        "\t\twhen K3, 9, 11 then\n"
        "\t\t\tr = 30\n"
        "\t\telse\n"
        "\t\t\tr = 99\n"
        "\t\tend\n"
        "\t\tret\n"
        "\tend\n",
        "K1 = 1\n"
        "K2 = 2\n"
        "K3 = 7\n"
        "match_x64:\n"
        "\ttest rdi, rdi\n\tjz .b1\n"
        "\tcmp rdi, K1\n\tjnz .w2\n"
        ".b1:\n\tmov rax, 10\n\tjmp .mend\n"
        ".w2:\n\tcmp rdi, K2\n\tjnz .w3\n"
        "\tmov rax, 20\n\tjmp .mend\n"
        ".w3:\n\tcmp rdi, K3\n\tjz .b3\n"
        "\tcmp rdi, 9\n\tjz .b3\n"
        "\tcmp rdi, 11\n\tjnz .wel\n"
        ".b3:\n\tmov rax, 30\n\tjmp .mend\n"
        ".wel:\n\tmov rax, 99\n"
        ".mend:\n\tret\n",
        (size_t)-1, "ext #6: match/when on x86-64 byte-identical to raw assembly");

    asm_mem_expect_same(ARCH_AARCH64,
        "K1 = 1\n"
        "K2 = 2\n"
        "K3 = 7\n"
        "match_a64:\n"
        "\tdo\n"
        "\t\tlet k @ x0, r @ x1\n"
        "\t\tmatch k\n"
        "\t\twhen 0, K1 then\n"
        "\t\t\tr = 10\n"
        "\t\twhen K2 then\n"
        "\t\t\tr = 20\n"
        "\t\twhen K3, 9, 11 then\n"
        "\t\t\tr = 30\n"
        "\t\telse\n"
        "\t\t\tr = 99\n"
        "\t\tend\n"
        "\t\tk = r\n"
        "\t\tret\n"
        "\tend\n",
        "K1 = 1\n"
        "K2 = 2\n"
        "K3 = 7\n"
        "match_a64:\n"
        "\tcbz x0, .b1\n"
        "\tcmp x0, K1\n\tb.ne .w2\n"
        ".b1:\n\tmov x1, 10\n\tb .mend\n"
        ".w2:\n\tcmp x0, K2\n\tb.ne .w3\n"
        "\tmov x1, 20\n\tb .mend\n"
        ".w3:\n\tcmp x0, K3\n\tb.eq .b3\n"
        "\tcmp x0, 9\n\tb.eq .b3\n"
        "\tcmp x0, 11\n\tb.ne .wel\n"
        ".b3:\n\tmov x1, 30\n\tb .mend\n"
        ".wel:\n\tmov x1, 99\n"
        ".mend:\n\tmov x0, x1\n\tret\n",
        (size_t)-1, "ext #6: match/when on AArch64 byte-identical to raw assembly");

    /* 8d. Direct dispatch: `when ... goto <label>` & `else goto <label>` exact zero-overhead match */
    asm_mem_expect_same(ARCH_AARCH64,
        "STMT_ANCHOR = 1\n"
        "STMT_DATA = 2\n"
        "STMT_FILL = 3\n"
        "direct_a64:\n"
        "\tdo\n"
        "\t\tlet kind @ x2\n"
        "\t\tmatch kind\n"
        "\t\twhen 0, STMT_ANCHOR goto .nx\n"
        "\t\twhen STMT_DATA goto .data\n"
        "\t\twhen STMT_FILL goto .fill\n"
        "\t\telse goto .insn\n"
        "\t\tend\n"
        "\t.nx:\n\t\tret\n"
        "\t.data:\n\t\tret\n"
        "\t.fill:\n\t\tret\n"
        "\t.insn:\n\t\tret\n"
        "\tend\n",
        "STMT_ANCHOR = 1\n"
        "STMT_DATA = 2\n"
        "STMT_FILL = 3\n"
        "direct_a64:\n"
        "\tcbz x2, .nx\n"
        "\tcmp x2, STMT_ANCHOR\n\tb.eq .nx\n"
        "\tcmp x2, STMT_DATA\n\tb.eq .data\n"
        "\tcmp x2, STMT_FILL\n\tb.eq .fill\n"
        "\tb .insn\n"
        ".nx:\n\tret\n"
        ".data:\n\tret\n"
        ".fill:\n\tret\n"
        ".insn:\n\tret\n",
        48, "ext #6: direct match/when goto on AArch64 matches exact handwritten 12 insns (48 bytes)");

    asm_mem_expect_same(ARCH_X86,
        "K1 = 1\n"
        "K2 = 2\n"
        "direct_x64:\n"
        "\tdo\n"
        "\t\tlet kind @ rdi\n"
        "\t\tmatch kind\n"
        "\t\twhen 0, K1 goto .nx\n"
        "\t\twhen K2 goto .data\n"
        "\t\telse goto .other\n"
        "\t\tend\n"
        "\t.nx:\n\t\tret\n"
        "\t.data:\n\t\tret\n"
        "\t.other:\n\t\tret\n"
        "\tend\n",
        "K1 = 1\n"
        "K2 = 2\n"
        "direct_x64:\n"
        "\ttest rdi, rdi\n\tjz .nx\n"
        "\tcmp rdi, K1\n\tjz .nx\n"
        "\tcmp rdi, K2\n\tjz .data\n"
        "\tjmp .other\n"
        ".nx:\n\tret\n"
        ".data:\n\tret\n"
        ".other:\n\tret\n",
        (size_t)-1, "ext #6: direct match/when goto on x86-64 matches exact handwritten sequence");

    /* 9. Native AArch64 execution tests for observable machine-effect contracts! */
#if defined(__aarch64__) && defined(__linux__)
    {
        /* 9a. add_bytes runtime test (x0=ptr, x1=n, x2=init_sum -> return in x0) */
        size_t msz = 0;
        void *fn = jit_a64(
            "add_bytes:\n"
            "\tdo\n"
            "\t\tlet p @ x0\n"
            "\t\tlet n @ x1\n"
            "\t\tlet sum @ x2\n"
            "\t\tlet b @ x3\n"
            "\t\tif n ~= 0 then\n"
            "\t\t\trepeat\n"
            "\t\t\t\tb = mem8[p]\n"
            "\t\t\t\tsum = sum + b\n"
            "\t\t\t\tp = p + 1\n"
            "\t\t\t\tsubs x1, x1, #1\n"
            "\t\t\tuntil flags.z\n"
            "\t\tend\n"
            "\t\tx0 = sum\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: add_bytes compiles");
        if (fn) {
            typedef uint64_t (*add_fn)(const uint8_t *, uint64_t, uint64_t);
            add_fn f;
            memcpy(&f, &fn, sizeof(f));
            /* Empty input with NULL pointer and initial sum 9 -> 9 without faulting! */
            CHECK(f(NULL, 0, 9) == 9, "jit a64: add_bytes(NULL, 0, 9) == 9");
            /* Initial all-ones (~0ULL) + {1, 2, 255} wraps modulo 2^64 to 257! */
            const uint8_t data[3] = { 1, 2, 255 };
            CHECK(f(data, 3, ~UINT64_C(0)) == 257, "jit a64: add_bytes({1,2,255}, 3, ~0) == 257");
            munmap(fn, msz);
        }
    }
    {
        /* 9b. flags.c with subs (0-1 -> C=0 false; 1-1 -> C=1 true) AND plain sub preserving seeded C! */
        size_t msz = 0;
        void *fn = jit_a64(
            "flag_test:\n"
            "\t// x0 = a, x1 = b, x2 = mode (0=subs, 1=seed C=1 then plain sub)\n"
            "\tdo\n"
            "\t\tlet a @ x0\n"
            "\t\tlet b @ x1\n"
            "\t\tlet mode @ x2\n"
            "\t\tlet res @ x3\n"
            "\t\tmov x3, 0\n"
            "\t\tif mode == 0 then\n"
            "\t\t\tsubs x0, x0, x1\n"
            "\t\telse\n"
            "\t\t\tmov x4, 1\n"
            "\t\t\tsubs xzr, x4, #1\n" /* sets C = 1 */
            "\t\t\ta = a - b\n"        /* plain AArch64 sub preserves C = 1! */
            "\t\tend\n"
            "\t\tif flags.c then\n"
            "\t\t\tres = res + 1\n"
            "\t\tend\n"
            "\t\tx0 = res\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: flags.c test compiles");
        if (fn) {
            typedef uint64_t (*fl_fn)(uint64_t, uint64_t, uint64_t);
            fl_fn f;
            memcpy(&f, &fn, sizeof(f));
            CHECK(f(0, 1, 0) == 0, "jit a64: subs 0-1 clears C -> flags.c false");
            CHECK(f(1, 1, 0) == 1, "jit a64: subs 1-1 sets C -> flags.c true");
            CHECK(f(0, 1, 1) == 1, "jit a64: plain sub 0-1 preserves seeded C=1");
            munmap(fn, msz);
        }
    }
    {
        /* 9c. Shifts by 0, 1, 2, 63 + narrow 16/32-bit loads zero-extend & sentinel stores! */
        size_t msz = 0;
        void *fn = jit_a64(
            "mem_shift:\n"
            "\t// x0 = ptr to 8-byte buffer filled with 0xAA; stores 16-bit 0x8000 at [x0], loads back\n"
            "\tdo\n"
            "\t\tlet p @ x0\n"
            "\t\tlet v @ x1\n"
            "\t\tlet out @ x2\n"
            "\t\tmem16[p] = v\n"
            "\t\tmov x2, -1\n"
            "\t\tout = mem16[p]\n"
            "\t\tout = out << 0\n"
            "\t\tout = out << 1\n"
            "\t\tout = out >> 1\n"
            "\t\tx0 = out\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: mem16 + shift compiles");
        if (fn) {
            typedef uint64_t (*ms_fn)(uint8_t *, uint64_t);
            ms_fn f;
            memcpy(&f, &fn, sizeof(f));
            uint8_t buf[8] = { 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA };
            uint64_t r = f(buf, 0xdeadbeef00008000ULL);
            CHECK(r == 0x8000ULL && buf[0] == 0x00 && buf[1] == 0x80 && buf[2] == 0xAA && buf[7] == 0xAA,
                  "jit a64: mem16 zero-extends 0x8000 and preserves sentinel bytes");
            munmap(fn, msz);
        }
    }
    {
        /* 9c2. 32-bit load of 0x80000000 zero-extends & preserves sentinel bytes */
        size_t msz = 0;
        void *fn = jit_a64(
            "mem32_test:\n"
            "\tdo\n"
            "\t\tlet p @ x0\n"
            "\t\tlet v @ x1\n"
            "\t\tlet out @ x2\n"
            "\t\tmem32[p] = v\n"
            "\t\tmov x2, -1\n"
            "\t\tout = mem32[p]\n"
            "\t\tx0 = out\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: mem32 compiles");
        if (fn) {
            typedef uint64_t (*ms_fn)(uint8_t *, uint64_t);
            ms_fn f;
            memcpy(&f, &fn, sizeof(f));
            uint8_t buf[8] = { 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA, 0xAA };
            uint64_t r = f(buf, 0xdeadbeef80000000ULL);
            CHECK(r == 0x80000000ULL && buf[3] == 0x80 && buf[4] == 0xAA && buf[7] == 0xAA,
                  "jit a64: mem32 zero-extends 0x80000000 and preserves sentinel bytes");
            munmap(fn, msz);
        }
    }
    {
        /* 9d. Nested while/repeat + elseif/else + break + both continue targets */
        size_t msz = 0;
        void *fn = jit_a64(
            "nested_cf:\n"
            "\t// x0 = n; returns sum of i in 1..n skipping i==2 via while-continue, stopping at i==5 via break\n"
            "\tdo\n"
            "\t\tlet n @ x0\n"
            "\t\tlet acc @ x1\n"
            "\t\tlet i @ x2\n"
            "\t\tmov x1, 0\n"
            "\t\tmov x2, 0\n"
            "\t\twhile n ~= 0 do\n"
            "\t\t\tn = n - 1\n"
            "\t\t\ti = i + 1\n"
            "\t\t\tcmp x2, #2\n"
            "\t\t\tif flags.z then\n"
            "\t\t\t\tcontinue\n"
            "\t\t\telseif flags.c then\n"
            "\t\t\t\tcmp x2, #5\n"
            "\t\t\t\tif flags.z then\n"
            "\t\t\t\t\tbreak\n"
            "\t\t\t\tend\n"
            "\t\t\t\tacc = acc + i\n"
            "\t\t\telse\n"
            "\t\t\t\tacc = acc + i\n"
            "\t\t\tend\n"
            "\t\tend\n"
            "\t\tx0 = acc\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: nested control flow compiles");
        if (fn) {
            typedef uint64_t (*cf_fn)(uint64_t);
            cf_fn f;
            memcpy(&f, &fn, sizeof(f));
            /* n=10: i=1 (+1), i=2 (continue), i=3 (+3), i=4 (+4), i=5 (break) -> 1+3+4 = 8! */
            CHECK(f(10) == 8, "jit a64: nested while/elseif/else/continue/break == 8");
            munmap(fn, msz);
        }
    }
    {
        /* 9e. Features #1-#5 runtime test: mem[p +- off], d = k, compound ops, signed/unsigned cmp, ~flags.z */
        size_t msz = 0;
        void *fn = jit_a64(
            "ergo_jit:\n"
            "\t// x0 = ptr to middle element (&arr[1]) of 3 uint64_t values; x1 = a, x2 = b\n"
            "\tdo\n"
            "\t\tlet p @ x0, a @ x1, b @ x2, acc @ x3, t @ x4\n"
            "\t\tacc = 0\n"
            "\t\tt = mem64[p - 8]\n"
            "\t\tacc += t\n"
            "\t\tt = mem64[p + 8]\n"
            "\t\tacc += t\n"
            "\t\tacc <<= 1\n"
            "\t\t// Signed vs unsigned comparison bitmask in low bits\n"
            "\t\tif a <s b then\n"
            "\t\t\tt = 1\n"
            "\t\t\tacc |= t\n"
            "\t\tend\n"
            "\t\tif a <u b then\n"
            "\t\t\tt = 2\n"
            "\t\t\tacc |= t\n"
            "\t\tend\n"
            "\t\tif a >u b then\n"
            "\t\t\tt = 4\n"
            "\t\t\tacc |= t\n"
            "\t\tend\n"
            "\t\tsubs xzr, x1, x2\n"
            "\t\tif ~flags.z then\n"
            "\t\t\tt = 8\n"
            "\t\t\tacc |= t\n"
            "\t\tend\n"
            "\t\tmem64[p + 0] = acc\n"
            "\t\tx0 = acc\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: features #1-#5 runtime test compiles");
        if (fn) {
            typedef uint64_t (*ej_fn)(uint64_t *, uint64_t, uint64_t);
            ej_fn f;
            memcpy(&f, &fn, sizeof(f));
            uint64_t arr[3] = { 16, 0, 32 };
            /* (16+32)<<1 = 96; a=-1, b=1 -> (-1 <s 1)=1, (-1 <u 1)=0, (-1 >u 1)=4, ~flags.z=8 -> 96|1|4|8 = 109 */
            uint64_t r1 = f(&arr[1], ~(uint64_t)0, 1);
            CHECK(r1 == 109 && arr[1] == 109, "jit a64: #1-#5 signed/unsigned cmp, mem[p+-8], ~flags.z -> 109");
            /* a=5, b=5 -> (16+32)<<1 = 96; none of <s/<u/>u/~flags.z true -> 96 */
            uint64_t r2 = f(&arr[1], 5, 5);
            CHECK(r2 == 96 && arr[1] == 96, "jit a64: #1-#5 equal operands -> ~flags.z false -> 96");
            munmap(fn, msz);
        }
    }
    {
        /* 9f. Feature #6 runtime test: match/when multi-value + literal 0 + else */
        size_t msz = 0;
        void *fn = jit_a64(
            "K1 = 1\n"
            "K2 = 2\n"
            "K7 = 7\n"
            "match_jit:\n"
            "\tdo\n"
            "\t\tlet k @ x0, out @ x1\n"
            "\t\tmatch k\n"
            "\t\twhen 0, K1 then\n"
            "\t\t\tout = 100\n"
            "\t\twhen K2 then\n"
            "\t\t\tout = 200\n"
            "\t\twhen K7, 9 then\n"
            "\t\t\tout = 300\n"
            "\t\telse\n"
            "\t\t\tout = 999\n"
            "\t\tend\n"
            "\t\tk = out\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: feature #6 match/when compiles");
        if (fn) {
            typedef uint64_t (*m_fn)(uint64_t);
            m_fn f;
            memcpy(&f, &fn, sizeof(f));
            CHECK(f(0) == 100 && f(1) == 100 && f(2) == 200 &&
                  f(7) == 300 && f(9) == 300 && f(42) == 999,
                  "jit a64: #6 match/when dispatches all arms and else accurately");
            munmap(fn, msz);
        }
    }
    {
        /* 9g. Feature #6 direct dispatch + nested match + selector mutation + no-else fallthrough */
        size_t msz = 0;
        void *fn = jit_a64(
            "match_direct_jit:\n"
            "\t// x0 = outer, x1 = inner\n"
            "\tdo\n"
            "\t\tlet k @ x0, sub @ x1\n"
            "\t\tmatch k\n"
            "\t\twhen 0, 1 goto .fast\n"
            "\t\twhen 2 then\n"
            "\t\t\tk = 20\n"
            "\t\t\tmatch sub\n"
            "\t\t\twhen 0 then\n"
            "\t\t\t\tk += 1\n"
            "\t\t\twhen 5 goto .sub5\n"
            "\t\t\tend\n"
            "\t\telse goto .other\n"
            "\t\tend\n"
            "\t\tret\n"
            "\t.fast:\n"
            "\t\tk = 10\n"
            "\t\tret\n"
            "\t.sub5:\n"
            "\t\tk = 25\n"
            "\t\tret\n"
            "\t.other:\n"
            "\t\tk = 99\n"
            "\t\tret\n"
            "\tend\n", &msz);
        CHECK(fn != NULL, "jit a64: #6 direct match/when + nested match compiles");
        if (fn) {
            typedef uint64_t (*md_fn)(uint64_t, uint64_t);
            md_fn f;
            memcpy(&f, &fn, sizeof(f));
            CHECK(f(0, 0) == 10 && f(1, 9) == 10 && f(2, 0) == 21 &&
                  f(2, 5) == 25 && f(2, 7) == 20 && f(99, 0) == 99,
                  "jit a64: #6 direct dispatch, nested match, selector mutation, no-else fallthrough");
            munmap(fn, msz);
        }
    }
#endif
}

/* ==== Kyogre Assembly Guidance System (`kyogre advise`) Acceptance Tests ==== */

static bool run_advise_mem(Arch arch, const char *vpath, const char *src,
                           const AdviseOptions *opts, AdviseReport *rep, ByteBuf *bin_out) {
    AsmContext ctx;
    asm_init(&ctx, arch);
    ctx.collect_advise = true;
    ByteBuf local_bin;
    bytebuf_init(&local_bin);
    bool ok = asm_assemble_memory(&ctx, vpath, src, strlen(src), &local_bin);
    if (ok) {
        ok = advise_analyze(&ctx, &local_bin, opts, rep);
    }
    if (bin_out) {
        *bin_out = local_bin;
    } else {
        bytebuf_free(&local_bin);
    }
    asm_free(&ctx);
    return ok;
}

static void test_assembly_guidance(void) {
    /* 1. Rule registry completeness (all 22 rules) */
    {
        size_t rc = 0;
        advise_get_rules(&rc);
        CHECK(advise_validate_rules() && rc == 22,
              "advise: all 22 rule definitions pass completeness validation");
    }

    /* 2. Independence: normal assembly with guidance unused produces byte-identical image */
    {
        const char *src =
            "bits 64\n"
            "entry:\n"
            "\tmov rax, 1\n"
            "\tdo\n"
            "\t\tlet n @ rcx\n"
            "\t\trepeat\n"
            "\t\t\tsub rcx, 1\n"
            "\t\tuntil n == 0\n"
            "\tend\n"
            "\tcmp rax, rdx\n"
            "\tret\n";
        ByteBuf b_plain, b_adv;
        bytebuf_init(&b_plain);
        AsmContext c_plain;
        asm_init(&c_plain, ARCH_X86);
        bool ok_plain = asm_assemble_memory(&c_plain, "scan.asm", src, strlen(src), &b_plain);

        AdviseOptions opts = { .include_intent = true, .explain = true };
        AdviseReport rep;
        advise_report_init(&rep);
        bool ok_adv = run_advise_mem(ARCH_X86, "scan.asm", src, &opts, &rep, &b_adv);
        CHECK(ok_plain && ok_adv && b_plain.len == b_adv.len &&
              memcmp(b_plain.data, b_adv.data, b_plain.len) == 0,
              "advise: default assembly and advise snapshot produce identical bytes");
        CHECK(rep.len == 2, "advise: scan.asm finds smaller-immediate + repeat-zero-test");
        if (rep.len == 2) {
            CHECK(strcmp(rep.items[0].rule_id, "smaller-immediate") == 0 &&
                  strcmp(rep.items[1].rule_id, "repeat-zero-test") == 0,
                  "advise: findings sorted in source order");
        }
        advise_report_free(&rep);
        bytebuf_free(&b_plain);
        bytebuf_free(&b_adv);
        asm_free(&c_plain);
    }

    /* 3. `smaller-immediate` (x86-64): mov rax, 1 (7->5) vs mov rax, -1 (silent) & exclusions */
    {
        const char *src =
            "bits 64\n"
            "lbl:\n"
            "\tmov rax, 1\n"
            "\tmov r8, 1\n"
            "\tmov rax, 0x80000000\n"
            "\tmov rax, -1\n"
            "\tmov rax, 0x100000000\n"
            "\tmov rsp, 1\n"
            "\tmov rax, lbl\n"
            "\to64 mov rax, 1\n"
            "\tret\n";
        AdviseOptions opts = { 0 };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "boot.asm", src, &opts, &rep, NULL),
              "advise: smaller-immediate fixture analyzes cleanly");
        CHECK(rep.len == 3, "advise: smaller-immediate fires on 3 valid cases and stays quiet on 5 exclusions");
        if (rep.len == 3) {
            CHECK(rep.items[0].loc.line == 3 && rep.items[0].local_bytes_saved == 2 &&
                  strstr(rep.items[0].message, "mov eax, 1") != NULL &&
                  strstr(rep.items[0].message, "RAX") != NULL &&
                  strstr(rep.items[0].message, "2 bytes") != NULL,
                  "advise: mov rax, 1 -> mov eax, 1 saves 2 bytes (7 -> 5)");
            CHECK(rep.items[1].loc.line == 4 && rep.items[1].local_bytes_saved == 1 &&
                  strstr(rep.items[1].message, "mov r8d, 1") != NULL,
                  "advise: mov r8, 1 -> mov r8d, 1 saves 1 byte (7 -> 6)");
            CHECK(rep.items[2].loc.line == 5 && rep.items[2].local_bytes_saved == 5 &&
                  strstr(rep.items[2].message, "mov eax, 0x80000000") != NULL,
                  "advise: mov rax, 0x80000000 -> mov eax, 0x80000000 saves 5 bytes (10 -> 5)");
        }
        advise_report_free(&rep);
    }

    /* 4. `repeat-zero-test` (x86-64): proven 2-successor case vs bare ret, live CF, second entry, continue */
    {
        const char *proven =
            "bits 64\n"
            "do\n"
            "\tlet n @ rcx\n"
            "\trepeat\n"
            "\t\tsub rcx, 1\n"
            "\tuntil n == 0\n"
            "end\n"
            "cmp rax, rdx\n"
            "ret\n";
        AdviseOptions opts = { 0 };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "scan.asm", proven, &opts, &rep, NULL) && rep.len == 1,
              "advise: repeat-zero-test proves worked example");
        if (rep.len == 1) {
            CHECK(strcmp(rep.items[0].rule_id, "repeat-zero-test") == 0 &&
                  rep.items[0].loc.line == 6 && rep.items[0].local_bytes_saved == 3 &&
                  strstr(rep.items[0].message, "`n`") != NULL &&
                  strstr(rep.items[0].message, "`until flags.z`") != NULL &&
                  strstr(rep.items[0].message, "3 bytes") != NULL,
                  "advise: repeat-zero-test names alias n, until flags.z, and 3 bytes");
        }
        advise_report_free(&rep);

        /* Bare ret: CF/OF/AF could escape to unknown caller -> MUST stay silent */
        const char *bare_ret =
            "bits 64\n"
            "do\n"
            "\tlet n @ rcx\n"
            "\trepeat\n"
            "\t\tsub rcx, 1\n"
            "\tuntil n == 0\n"
            "end\n"
            "ret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "scan.asm", bare_ret, &opts, &rep, NULL) && rep.len == 0,
              "advise: repeat-zero-test silent when bare ret lets CF/OF/AF escape");
        advise_report_free(&rep);

        /* Exit consumes CF via adc -> MUST stay silent */
        const char *live_cf =
            "bits 64\n"
            "do\n"
            "\tlet n @ rcx\n"
            "\trepeat\n"
            "\t\tsub rcx, 1\n"
            "\tuntil n == 0\n"
            "end\n"
            "adc rax, 0\n"
            "cmp rax, rdx\n"
            "ret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "scan.asm", live_cf, &opts, &rep, NULL) && rep.len == 0,
              "advise: repeat-zero-test silent when exit consumes CF");
        advise_report_free(&rep);

        /* Second entry (user label) or continue bypassing sub -> MUST stay silent */
        const char *second_entry =
            "bits 64\n"
            "do\n"
            "\tlet n @ rcx\n"
            "\trepeat\n"
            "\t\tsub rcx, 1\n"
            "\tmid:\n"
            "\tuntil n == 0\n"
            "end\n"
            "cmp rax, rdx\n"
            "ret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "scan.asm", second_entry, &opts, &rep, NULL) && rep.len == 0,
              "advise: repeat-zero-test silent when label bypasses sub");
        advise_report_free(&rep);

        const char *with_continue =
            "bits 64\n"
            "do\n"
            "\tlet n @ rcx\n"
            "\trepeat\n"
            "\t\tif n == 0 then\n"
            "\t\t\tcontinue\n"
            "\t\tend\n"
            "\t\tsub rcx, 1\n"
            "\tuntil n == 0\n"
            "end\n"
            "cmp rax, rdx\n"
            "ret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "scan.asm", with_continue, &opts, &rep, NULL) && rep.len == 0,
              "advise: repeat-zero-test silent when continue bypasses sub");
        advise_report_free(&rep);
    }

    /* 5. `zero-branch` (AArch64): dead NZCV proven vs carry-consuming successor & label entry */
    {
        const char *a64_proven =
            "fn:\n"
            "\tcmp x0, #0\n"
            "\tb.eq .zero\n"
            "\tmov x0, 1\n"
            "\tcmp x1, #0\n"
            "\tret\n"
            ".zero:\n"
            "\tmov x0, 2\n"
            "\tcmp x1, #0\n"
            "\tret\n";
        AdviseOptions opts = { 0 };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "zb.asm", a64_proven, &opts, &rep, NULL) && rep.len == 1,
              "advise: zero-branch proves AArch64 cmp #0 + b.eq when NZCV dead on both paths");
        if (rep.len == 1) {
            CHECK(strcmp(rep.items[0].rule_id, "zero-branch") == 0 &&
                  rep.items[0].loc.line == 2 && rep.items[0].local_bytes_saved == 4 &&
                  rep.items[0].local_insns_saved == 1 &&
                  strstr(rep.items[0].message, "cbz x0, .zero") != NULL,
                  "advise: zero-branch suggests `cbz x0, .zero` saving 4 bytes");
        }
        advise_report_free(&rep);

        /* Carry-consuming successor (`adc`) must suppress `zero-branch` */
        const char *a64_live_c =
            "fn:\n"
            "\tcmp x0, #0\n"
            "\tb.eq .zero\n"
            "\tadc x0, x0, xzr\n"
            "\tcmp x1, #0\n"
            "\tret\n"
            ".zero:\n"
            "\tmov x0, 2\n"
            "\tcmp x1, #0\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "zb.asm", a64_live_c, &opts, &rep, NULL) && rep.len == 0,
              "advise: zero-branch suppressed when fallthrough consumes carry flag");
        advise_report_free(&rep);

        /* Label between cmp and b.eq must suppress `zero-branch` */
        const char *a64_mid_lbl =
            "fn:\n"
            "\tcmp x0, #0\n"
            ".mid:\n"
            "\tb.eq .zero\n"
            "\tmov x0, 1\n"
            "\tcmp x1, #0\n"
            "\tret\n"
            ".zero:\n"
            "\tmov x0, 2\n"
            "\tcmp x1, #0\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "zb.asm", a64_mid_lbl, &opts, &rep, NULL) && rep.len == 0,
              "advise: zero-branch suppressed when label admits entry at b.eq");
        advise_report_free(&rep);
    }

    /* 6. `flag-source` (AArch64, --intent only) */
    {
        const char *a64_fs =
            "scan:\n"
            "\tdo\n"
            "\t\tlet n @ x1\n"
            "\t\trepeat\n"
            "\t\t\tsub x1, x1, #1\n"
            "\t\tuntil flags.z\n"
            "\tend\n"
            "\tret\n";
        AdviseOptions opts_def = { .include_intent = false };
        AdviseOptions opts_int = { .include_intent = true };
        AdviseReport rep;

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "scan.asm", a64_fs, &opts_def, &rep, NULL) && rep.len == 0,
              "advise: flag-source is silent by default");
        advise_report_free(&rep);

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "scan.asm", a64_fs, &opts_int, &rep, NULL) && rep.len == 1,
              "advise: flag-source reported under --intent");
        if (rep.len == 1) {
            CHECK(strcmp(rep.items[0].rule_id, "flag-source") == 0 &&
                  rep.items[0].kind == ADV_INTENT &&
                  rep.items[0].loc.line == 6 &&
                  strstr(rep.items[0].message, "until n == 0") != NULL,
                  "advise: flag-source names author alias `n` -> `until n == 0`");
        }
        advise_report_free(&rep);

        /* `subs` sets Z -> must stay silent even with --intent */
        const char *a64_subs =
            "scan:\n"
            "\tdo\n"
            "\t\tlet n @ x1\n"
            "\t\trepeat\n"
            "\t\t\tsubs x1, x1, #1\n"
            "\t\tuntil flags.z\n"
            "\tend\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "scan.asm", a64_subs, &opts_int, &rep, NULL) && rep.len == 0,
              "advise: flag-source silent when decrement is subs");
        advise_report_free(&rep);
    }

    /* 7. Suppression (`// advise:ignore`), quoted text immunity, --hide, alignment absorption, determinism */
    {
        const char *src =
            "bits 64\n"
            "\tmov rax, 1 // advise:ignore smaller-immediate\n"
            "\tmov rbx, 2\n"
            "\talign 16\n"
            "str:\n"
            "\tbyte \"// advise:ignore smaller-immediate\", 0\n";
        AdviseOptions opts = { .explain = true };
        AdviseReport r1, r2;
        advise_report_init(&r1);
        advise_report_init(&r2);
        CHECK(run_advise_mem(ARCH_X86, "sup.asm", src, &opts, &r1, NULL) && r1.len == 1,
              "advise: trailing // advise:ignore hides only that line");
        if (r1.len == 1) {
            CHECK(r1.items[0].loc.line == 3 && r1.items[0].local_bytes_saved == 2 &&
                  r1.items[0].alignment_absorbed && r1.items[0].image_bytes_saved == 0,
                  "advise: alignment absorbs local saving into image_bytes_saved == 0");
        }
        CHECK(run_advise_mem(ARCH_X86, "sup.asm", src, &opts, &r2, NULL),
              "advise: repeated run succeeds");
        StrBuf s1, s2;
        strbuf_init(&s1); strbuf_init(&s2);
        advise_format_report(&r1, true, &s1);
        advise_format_report(&r2, true, &s2);
        CHECK(s1.len > 0 && s1.len == s2.len && strcmp(s1.data, s2.data) == 0,
              "advise: repeated runs produce byte-identical report");
        CHECK(strstr(s1.data, "absorbed by alignment") != NULL,
              "advise: --explain reports alignment absorption in cost scope");
        strbuf_free(&s1); strbuf_free(&s2);
        advise_report_free(&r1);
        advise_report_free(&r2);

        /* --hide hides the rule globally for the invocation */
        const char *hide_list[1] = { "smaller-immediate" };
        AdviseOptions opts_hide = { .hide_rules = hide_list, .hide_count = 1 };
        AdviseReport rh;
        advise_report_init(&rh);
        CHECK(run_advise_mem(ARCH_X86, "sup.asm", src, &opts_hide, &rh, NULL) && rh.len == 0,
              "advise: --hide suppresses rule across invocation");
        advise_report_free(&rh);
    }

#if defined(__aarch64__) && defined(__linux__)
    /* 8. Native AArch64 JIT equivalence & intent-difference proofs */
    {
        /* 8a. zero-branch equivalence: cmp #0 + b.eq vs cbz across inputs */
        size_t s1 = 0, s2 = 0;
        void *f_orig = jit_a64(
            "fn:\n"
            "\tcmp x0, #0\n"
            "\tb.eq .z\n"
            "\tmov x0, 11\n"
            "\tcmp x1, #0\n"
            "\tret\n"
            ".z:\n"
            "\tmov x0, 22\n"
            "\tcmp x1, #0\n"
            "\tret\n", &s1);
        void *f_cand = jit_a64(
            "fn:\n"
            "\tcbz x0, .z\n"
            "\tmov x0, 11\n"
            "\tcmp x1, #0\n"
            "\tret\n"
            ".z:\n"
            "\tmov x0, 22\n"
            "\tcmp x1, #0\n"
            "\tret\n", &s2);
        CHECK(f_orig != NULL && f_cand != NULL, "jit advise a64: zero-branch pair compiles");
        if (f_orig && f_cand) {
            typedef uint64_t (*zb_fn)(uint64_t, uint64_t);
            zb_fn fo, fc;
            memcpy(&fo, &f_orig, sizeof(fo));
            memcpy(&fc, &f_cand, sizeof(fc));
            uint64_t inputs[4] = { 0, 1, 42, ~0ULL };
            bool all_eq = true;
            for (int k = 0; k < 4; k++) {
                if (fo(inputs[k], 7) != fc(inputs[k], 7)) all_eq = false;
            }
            CHECK(all_eq && fo(0, 7) == 22 && fo(42, 7) == 11,
                  "jit advise a64: zero-branch source and candidate match on all inputs");
            munmap(f_orig, s1);
            munmap(f_cand, s2);
        }
    }
    {
        /* 8b. flag-source intent distinction: seed Z both ways with fixed count=3!
         * x0 = seed_val (cmp x0, #0 sets Z=1 if x0==0 else Z=0), x1 = count (3).
         * With `until flags.z`: if Z=1, exits after 1 iteration (returns 2);
         * if Z=0, would loop infinitely unless bounded — so bound via x2=5 cap! */
        size_t s1 = 0, s2 = 0;
        void *f_flags = jit_a64(
            "fn:\n"
            "\tcmp x0, #0\n"
            "\tmov x2, 5\n"
            "\tdo\n"
            "\t\tlet n @ x1\n"
            "\t\tlet cap @ x2\n"
            "\t\trepeat\n"
            "\t\t\tsub x1, x1, #1\n"
            "\t\t\tcap = cap - 1\n"
            "\t\t\tif cap == 0 then\n"
            "\t\t\t\tbreak\n"
            "\t\t\tend\n"
            "\t\tuntil flags.z\n"
            "\tend\n"
            "\tmov x0, x1\n"
            "\tret\n", &s1);
        void *f_count = jit_a64(
            "fn:\n"
            "\tcmp x0, #0\n"
            "\tmov x2, 5\n"
            "\tdo\n"
            "\t\tlet n @ x1\n"
            "\t\tlet cap @ x2\n"
            "\t\trepeat\n"
            "\t\t\tsub x1, x1, #1\n"
            "\t\t\tcap = cap - 1\n"
            "\t\t\tif cap == 0 then\n"
            "\t\t\t\tbreak\n"
            "\t\t\tend\n"
            "\t\tuntil n == 0\n"
            "\tend\n"
            "\tmov x0, x1\n"
            "\tret\n", &s2);
        CHECK(f_flags != NULL && f_count != NULL, "jit advise a64: flag-source pair compiles");
        if (f_flags && f_count) {
            typedef uint64_t (*fs_fn)(uint64_t, uint64_t);
            fs_fn ff, fc;
            memcpy(&ff, &f_flags, sizeof(ff));
            memcpy(&fc, &f_count, sizeof(fc));
            /* Fixed count=3:
             * - `until flags.z` with Z=1 (x0=0) stops after 1 iter -> x1=2; with Z=0 (x0=1) hits cap -> x1=(uint64_t)-2!
             * - `until n == 0` stops at n==0 regardless of seeded Z -> x1=0 for both Z=1 and Z=0! */
            CHECK(ff(0, 3) == 2 && ff(1, 3) == (uint64_t)-2 &&
                  fc(0, 3) == 0 && fc(1, 3) == 0,
                  "jit advise a64: flag-source Z seeding demonstrates intentional behavior difference");
            munmap(f_flags, s1);
            munmap(f_count, s2);
        }
    }
#endif
}

static bool report_has_rule(const AdviseReport *rep, const char *rule_id) {
    for (size_t i = 0; i < rep->len; i++) {
        if (strcmp(rep->items[i].rule_id, rule_id) == 0) return true;
    }
    return false;
}

static const AdviseFinding *report_find_rule(const AdviseReport *rep, const char *rule_id) {
    for (size_t i = 0; i < rep->len; i++) {
        if (strcmp(rep->items[i].rule_id, rule_id) == 0) return &rep->items[i];
    }
    return NULL;
}

static void test_expanded_advise_rules(void) {
    AdviseOptions def_opts = { .include_intent = false, .explain = true };
    AdviseOptions int_opts = { .include_intent = true, .explain = true };
    AdviseReport rep;

    /* 1. redundant-move (x86-64 & AArch64; MUST stay silent on 32-bit zero-extending self-moves!) */
    {
        const char *x64_rm =
            "bits 64\n"
            "\tmov rax, rax\n"
            "\tmov eax, eax\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "rm.asm", x64_rm, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "redundant-move") == 0 &&
              rep.items[0].loc.line == 2 && rep.items[0].local_bytes_saved == 3,
              "advise: x86-64 redundant-move fires on mov rax, rax and stays silent on mov eax, eax");
        advise_report_free(&rep);

        const char *a64_rm =
            "fn:\n"
            "\tmov x0, x0\n"
            "\tmov w0, w0\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "rm.asm", a64_rm, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "redundant-move") == 0 &&
              rep.items[0].loc.line == 2 && rep.items[0].local_bytes_saved == 4,
              "advise: AArch64 redundant-move fires on mov x0, x0 and stays silent on mov w0, w0");
        advise_report_free(&rep);
    }

    /* 2. zero-idiom (x86-64: wins over smaller-immediate when flags dead; blocked when flags live) */
    {
        const char *dead_f =
            "bits 64\n"
            "\tmov rax, 0\n"
            "\tmov ebx, 0\n"
            "\tcmp rcx, rdx\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "zi.asm", dead_f, &def_opts, &rep, NULL) && rep.len == 2 &&
              strcmp(rep.items[0].rule_id, "zero-idiom") == 0 && rep.items[0].local_bytes_saved == 5 &&
              strcmp(rep.items[1].rule_id, "zero-idiom") == 0 && rep.items[1].local_bytes_saved == 3,
              "advise: zero-idiom fires with dead flags (7->2 beats smaller-immediate, 5->2 on eax)");
        advise_report_free(&rep);

        const char *live_f =
            "bits 64\n"
            "fn:\n"
            "\tmov rax, 0\n"
            "\tjz .done\n"
            ".done:\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "zi.asm", live_f, &def_opts, &rep, NULL) &&
              !report_has_rule(&rep, "zero-idiom") && report_has_rule(&rep, "smaller-immediate"),
              "advise: zero-idiom blocked when flags live; smaller-immediate still fires");
        advise_report_free(&rep);
    }

    /* 3. test-immediate-zero (x86-64: requires AF dead and byte saving) */
    {
        const char *ok_cmp =
            "bits 64\n"
            "fn:\n"
            "\tcmp rax, 0\n"
            "\tjz .out\n"
            "\tcmp al, 0\n"
            ".out:\n"
            "\tcmp rcx, rdx\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "tz.asm", ok_cmp, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "test-immediate-zero") == 0 &&
              rep.items[0].loc.line == 3 && rep.items[0].local_bytes_saved == 1,
              "advise: test-immediate-zero fires on cmp rax, 0 (4->3) and skips cmp al, 0 (no saving)");
        advise_report_free(&rep);

        const char *esc_af =
            "bits 64\n"
            "fn:\n"
            "\tcmp rax, 0\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "tz.asm", esc_af, &def_opts, &rep, NULL) &&
              !report_has_rule(&rep, "test-immediate-zero"),
              "advise: test-immediate-zero silent when AF could escape at ret");
        advise_report_free(&rep);
    }

    /* 4. branch-to-next (Both; skips explicit short/near hint) */
    {
        const char *x64_bn =
            "bits 64\n"
            "fn:\n"
            "\tjmp .next\n"
            ".next:\n"
            "\tjmp short .end\n"
            ".end:\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "bn.asm", x64_bn, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "branch-to-next") == 0 &&
              rep.items[0].loc.line == 3 && rep.items[0].local_bytes_saved == 2,
              "advise: x86-64 branch-to-next fires on jmp .next and skips explicit jmp short");
        advise_report_free(&rep);

        const char *a64_bn =
            "fn:\n"
            "\tcbz x0, .next\n"
            ".next:\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "bn.asm", a64_bn, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "branch-to-next") == 0 &&
              rep.items[0].local_bytes_saved == 4,
              "advise: AArch64 branch-to-next fires on cbz x0, .next");
        advise_report_free(&rep);
    }

    /* 5. multiply-add (AArch64: proven when tmp == dst or tmp dead; silent when tmp live!) */
    {
        const char *madd_ok =
            "fn:\n"
            "\tmul x4, x1, x2\n"
            "\tadd x0, x3, x4\n"
            "\tmov x4, 0\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "ma.asm", madd_ok, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "multiply-add") == 0 &&
              rep.items[0].local_bytes_saved == 4 &&
              strstr(rep.items[0].message, "madd x0, x1, x2, x3") != NULL,
              "advise: multiply-add fires when intermediate x4 is proven dead");
        advise_report_free(&rep);

        const char *madd_live =
            "fn:\n"
            "\tmul x4, x1, x2\n"
            "\tadd x0, x3, x4\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "ma.asm", madd_live, &def_opts, &rep, NULL) &&
              !report_has_rule(&rep, "multiply-add"),
              "advise: multiply-add silent when intermediate x4 is live at ret");
        advise_report_free(&rep);
    }

    /* 6. address-arithmetic (x86-64: LEA with dead flags; silent when flags live) */
    {
        const char *lea_ok =
            "bits 64\n"
            "\tmov rax, rdi\n"
            "\tadd rax, rsi\n"
            "\tmov rbx, rdi\n"
            "\tadd rbx, 16\n"
            "\tmov rdx, rdi\n"
            "\tshl rdx, 1\n"
            "\tcmp rcx, rdx\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "aa.asm", lea_ok, &def_opts, &rep, NULL) && rep.len == 3 &&
              strcmp(rep.items[0].rule_id, "address-arithmetic") == 0 &&
              strstr(rep.items[0].message, "lea rax, [rdi + rsi]") != NULL &&
              strstr(rep.items[1].message, "lea rbx, [rdi + 16]") != NULL &&
              strstr(rep.items[2].message, "lea rdx, [rdi + rdi]") != NULL,
              "advise: address-arithmetic proves LEA for reg+reg, reg+imm, and shl-by-1");
        advise_report_free(&rep);

        const char *lea_live =
            "bits 64\n"
            "fn:\n"
            "\tmov rax, rdi\n"
            "\tadd rax, rsi\n"
            "\tjz .out\n"
            ".out:\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "aa.asm", lea_live, &def_opts, &rep, NULL) &&
              !report_has_rule(&rep, "address-arithmetic"),
              "advise: address-arithmetic silent when flags are live");
        advise_report_free(&rep);
    }

    /* 7. constant-materialization (AArch64 movz+movk -> single mov; x86-64 mov+add -> shorter mov) */
    {
        const char *a64_cm =
            "fn:\n"
            "\tmovz x0, 0xffff\n"
            "\tmovk x0, 0xffff, lsl 16\n"
            "\tmovz x1, 0x1234\n"
            "\tmovk x1, 0x5678, lsl 16\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "cm.asm", a64_cm, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "constant-materialization") == 0 &&
              rep.items[0].local_bytes_saved == 4 &&
              strstr(rep.items[0].message, "0xffffffff") != NULL,
              "advise: AArch64 constant-materialization collapses encodable chain and skips non-encodable");
        advise_report_free(&rep);

        /* 7b. direct-match-dispatch (AArch64 & x86-64: proven rule) */
        const char *a64_dmd =
            "disp:\n"
            "\tdo\n"
            "\t\tlet k @ x0\n"
            "\t\tmatch k\n"
            "\t\twhen 0, 1 then\n"
            "\t\t\tgoto .a\n"
            "\t\twhen 2 goto .b\n"
            "\t\twhen 3 then\n"
            "\t\t.mid:\n"
            "\t\t\tgoto .b\n"
            "\t\twhen 4 then\n"
            "\t\t\tgoto .b\n"
            "\t\tend\n"
            "\t.a:\n\t\tret\n"
            "\t.b:\n\t\tret\n"
            "\tend\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "dmd.asm", a64_dmd, &def_opts, &rep, NULL) &&
              rep.len == 2 &&
              strcmp(rep.items[0].rule_id, "direct-match-dispatch") == 0 &&
              rep.items[0].loc.line == 5 && rep.items[0].local_bytes_saved == 8 && rep.items[0].local_insns_saved == 2 &&
              strcmp(rep.items[1].rule_id, "direct-match-dispatch") == 0 &&
              rep.items[1].loc.line == 11 && rep.items[1].local_bytes_saved == 4 && rep.items[1].local_insns_saved == 1,
              "advise: direct-match-dispatch fires on AArch64 when-then-goto (8B/4B), skips when-goto & labeled body");
        advise_report_free(&rep);

        const char *x64_dmd =
            "bits 64\n"
            "disp:\n"
            "\tdo\n"
            "\t\tlet k @ rdi\n"
            "\t\tmatch k\n"
            "\t\twhen 1 then\n"
            "\t\t\tgoto .a\n"
            "\t\twhen 2 goto .b\n"
            "\t\tend\n"
            "\t.a:\n\t\tret\n"
            "\t.b:\n\t\tret\n"
            "\tend\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "dmd_x64.asm", x64_dmd, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "direct-match-dispatch") == 0 &&
              rep.items[0].local_bytes_saved > 0 && rep.items[0].local_insns_saved == 2,
              "advise: direct-match-dispatch fires on x86-64 when-then-goto and skips when-goto");
        advise_report_free(&rep);

        const char *x64_cm =
            "bits 64\n"
            "\tmov rax, 0x100\n"
            "\tadd rax, 0x20\n"
            "\tcmp rcx, rdx\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "cm.asm", x64_cm, &def_opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "constant-materialization") == 0 &&
              rep.items[0].local_bytes_saved == 6 &&
              strstr(rep.items[0].message, "mov eax, 0x120") != NULL,
              "advise: x86-64 constant-materialization folds mov+add with dead flags (11->5 beats smaller-immediate)");
        advise_report_free(&rep);
    }

    /* 8. paired-memory & indexed-memory (AArch64, --intent only, CPU/MMIO/fault caveats) */
    {
        const char *mem_src =
            "fn:\n"
            "\tldr x1, [x0, #8]\n"
            "\tldr x2, [x0, #16]\n"
            "\tldr x3, [x4]\n"
            "\tadd x4, x4, #8\n"
            "\tsub x5, x5, #8\n"
            "\tstr x3, [x5]\n"
            "\tldr x6, [x6]\n"
            "\tadd x6, x6, #8\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "mem.asm", mem_src, &def_opts, &rep, NULL) && rep.len == 0,
              "advise: paired-memory and indexed-memory stay silent by default");
        advise_report_free(&rep);

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "mem.asm", mem_src, &int_opts, &rep, NULL),
              "advise: paired-memory and indexed-memory analyze under --intent");
        const AdviseFinding *pm = report_find_rule(&rep, "paired-memory");
        CHECK(pm != NULL && strstr(pm->message, "ldp x1, x2, [x0, #8]") != NULL &&
              strstr(pm->message, "CPU-dependent") != NULL,
              "advise: paired-memory suggests ldp with non-MMIO and CPU-dependent caveat");
        int im_cnt = 0;
        for (size_t i = 0; i < rep.len; i++) {
            if (strcmp(rep.items[i].rule_id, "indexed-memory") == 0) im_cnt++;
        }
        CHECK(im_cnt == 2,
              "advise: indexed-memory finds post-index + pre-index and rejects UNPREDICTABLE Rt==base");
        advise_report_free(&rep);
    }

    /* 9. tail-call & leaf-frame (Both, --intent only) */
    {
        const char *tc_lf_x64 =
            "bits 64\n"
            "leaf:\n"
            "\tpush rbp\n"
            "\tmov rbp, rsp\n"
            "\tadd rax, 1\n"
            "\tpop rbp\n"
            "\tret\n"
            "wrap:\n"
            "\tcall leaf\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "tf.asm", tc_lf_x64, &def_opts, &rep, NULL) && rep.len == 0,
              "advise: x86-64 leaf-frame and tail-call silent by default");
        advise_report_free(&rep);

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "tf.asm", tc_lf_x64, &int_opts, &rep, NULL) &&
              report_has_rule(&rep, "leaf-frame") && report_has_rule(&rep, "tail-call"),
              "advise: x86-64 leaf-frame and tail-call reported under --intent");
        advise_report_free(&rep);

        const char *tc_lf_a64 =
            "leaf:\n"
            "\tstp x29, x30, [sp, -16]!\n"
            "\tmov x29, sp\n"
            "\tadd x0, x0, 1\n"
            "\tldp x29, x30, [sp], 16\n"
            "\tret\n"
            "wrap:\n"
            "\tbl leaf\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "tf.asm", tc_lf_a64, &def_opts, &rep, NULL) && rep.len == 0,
              "advise: AArch64 leaf-frame and tail-call silent by default");
        advise_report_free(&rep);

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "tf.asm", tc_lf_a64, &int_opts, &rep, NULL) &&
              report_has_rule(&rep, "leaf-frame") && report_has_rule(&rep, "tail-call"),
              "advise: AArch64 leaf-frame and tail-call reported under --intent");
        advise_report_free(&rep);
    }

    /* 10. loop-backedge, accumulator-chain, and vectorization (Both, --intent only) */
    {
        const char *loops_a64 =
            "f_while:\n"
            "\tdo\n"
            "\t\tlet n @ x0\n"
            "\t\twhile n ~= 0 do\n"
            "\t\t\tn = n - 1\n"
            "\t\tend\n"
            "\tend\n"
            "\tret\n"
            "f_sum:\n"
            "\tdo\n"
            "\t\tlet dst @ x0\n"
            "\t\tlet ptr @ x1\n"
            "\t\tlet len @ x2\n"
            "\t\tlet t1 @ x3\n"
            "\t\tlet t2 @ x4\n"
            "\t\trepeat\n"
            "\t\t\tt1 = mem8[ptr]\n"
            "\t\t\tdst = dst + t1\n"
            "\t\t\tdst = dst + t2\n"
            "\t\t\tptr = ptr + 1\n"
            "\t\t\tlen = len - 1\n"
            "\t\tuntil len == 0\n"
            "\tend\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "lp.asm", loops_a64, &def_opts, &rep, NULL) && rep.len == 0,
              "advise: loop-backedge, accumulator-chain, vectorization silent by default");
        advise_report_free(&rep);

        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "lp.asm", loops_a64, &int_opts, &rep, NULL) &&
              report_has_rule(&rep, "loop-backedge") &&
              report_has_rule(&rep, "accumulator-chain") &&
              report_has_rule(&rep, "vectorization"),
              "advise: loop-backedge, accumulator-chain, and vectorization reported under --intent");
        advise_report_free(&rep);
    }

#if defined(__aarch64__) && defined(__linux__)
    /* 11. Native AArch64 JIT proofs for multiply-add and constant-materialization */
    {
        size_t s1 = 0, s2 = 0;
        void *f1 = jit_a64("fn:\n\tmul x4, x0, x1\n\tadd x0, x2, x4\n\tmov x4, 0\n\tret\n", &s1);
        void *f2 = jit_a64("fn:\n\tmadd x0, x0, x1, x2\n\tmov x4, 0\n\tret\n", &s2);
        CHECK(f1 != NULL && f2 != NULL, "jit advise a64: multiply-add pair compiles");
        if (f1 && f2) {
            typedef uint64_t (*ma_fn)(uint64_t, uint64_t, uint64_t);
            ma_fn a, b;
            memcpy(&a, &f1, sizeof(a));
            memcpy(&b, &f2, sizeof(b));
            CHECK(a(7, 13, 5) == b(7, 13, 5) && a(7, 13, 5) == 96 &&
                  a(~0ULL, 3, 10) == b(~0ULL, 3, 10),
                  "jit advise a64: mul+add and madd produce identical results including wrap-around");
            munmap(f1, s1);
            munmap(f2, s2);
        }
    }
    {
        size_t s1 = 0, s2 = 0;
        void *f1 = jit_a64("fn:\n\tmovz x0, 0xffff\n\tmovk x0, 0xffff, lsl 16\n\tret\n", &s1);
        void *f2 = jit_a64("fn:\n\tmov x0, 0xffffffff\n\tret\n", &s2);
        CHECK(f1 != NULL && f2 != NULL, "jit advise a64: constant-materialization pair compiles");
        if (f1 && f2) {
            typedef uint64_t (*cm_fn)(void);
            cm_fn a, b;
            memcpy(&a, &f1, sizeof(a));
            memcpy(&b, &f2, sizeof(b));
            CHECK(a() == 0xffffffffULL && b() == 0xffffffffULL,
                  "jit advise a64: movz+movk and single mov materialize identical 0xffffffff");
            munmap(f1, s1);
            munmap(f2, s2);
        }
    }
#endif
}

static void test_modules_and_data_decls(void) {
    /* 1. struct: primitives, arrays, pad, align, nested structs, memW[p + S.f], zero bytes emitted */
    asm_mem_expect_same(ARCH_AARCH64,
        "struct Inner\n"
        "\ta: u32\n"
        "\tb: u32\n"
        "end\n"
        "struct Outer\n"
        "\tflag: u8\n"
        "\tpad 3\n"
        "\tinner: Inner\n"
        "\talign 16\n"
        "\tvals: u64[2]\n"
        "end\n"
        "assert Inner.a == 0\n"
        "assert Inner.b == 4\n"
        "assert Inner.SIZE == 8\n"
        "assert Outer.flag == 0\n"
        "assert Outer.inner == 4\n"
        "assert Outer.vals == 16\n"
        "assert Outer.SIZE == 32\n"
        "fn:\n"
        "\tdo\n"
        "\t\tlet p @ x0, v @ x1\n"
        "\t\tv = mem8[p + Outer.flag]\n"
        "\t\tv = mem64[p + Outer.vals]\n"
        "\t\tmem64[p + Outer.vals + 8] = v\n"
        "\t\tv = Outer.SIZE\n"
        "\t\tret\n"
        "\tend\n",
        "fn:\n"
        "\tldrb w1, [x0, 0]\n"
        "\tldr x1, [x0, 16]\n"
        "\tstr x1, [x0, 24]\n"
        "\tmov x1, 32\n"
        "\tret\n",
        20, "phase2: struct layout, arrays, pad, align, nested struct, assert (AArch64)");

    /* 2. enum: auto-increment, explicit values, COUNT, match integration */
    asm_mem_expect_same(ARCH_X86,
        "enum Op\n"
        "\tNOP\n"
        "\tADD\n"
        "\tSUB = 10\n"
        "\tMUL\n"
        "end\n"
        "assert Op.NOP == 0\n"
        "assert Op.ADD == 1\n"
        "assert Op.SUB == 10\n"
        "assert Op.MUL == 11\n"
        "assert Op.COUNT == 4\n"
        "fn:\n"
        "\tdo\n"
        "\t\tlet k @ rdi\n"
        "\t\tmatch k\n"
        "\t\twhen Op.NOP, Op.ADD goto .fast\n"
        "\t\twhen Op.MUL goto .mul\n"
        "\t\tend\n"
        "\t.fast:\n\t\tret\n"
        "\t.mul:\n\t\tret\n"
        "\tend\n",
        "fn:\n"
        "\tcmp rdi, 0\n\tjz .fast\n"
        "\tcmp rdi, 1\n\tjz .fast\n"
        "\tcmp rdi, 11\n\tjz .mul\n"
        ".fast:\n\tret\n"
        ".mul:\n\tret\n",
        (size_t)-1, "phase2: enum auto-increment, explicit values, COUNT, match (x86-64)");

    /* 3. if_arch / if_const / elseif_arch / elseif_const / else / end + nested do/struct in inactive arm */
    {
        const char *portable =
            "if_arch aarch64\n"
            "\tstruct IgnoredX\n"
            "\t\ta: u64\n"
            "\tend\n"
            "\tdo\n"
            "\t\tlet r @ x0\n"
            "\t\tr = 7\n"
            "\t\tret\n"
            "\tend\n"
            "elseif_arch x86_64\n"
            "\tdo\n"
            "\t\tlet r @ rax\n"
            "\t\tr = 7\n"
            "\t\tret\n"
            "\tend\n"
            "else\n"
            "\tassert 0\n"
            "end\n";
        asm_mem_expect_same(ARCH_AARCH64, portable, "\tmov x0, 7\n\tret\n", 8,
                            "phase1: if_arch selects aarch64 & skips nested do/end in inactive x86_64 arm");
        asm_mem_expect_same(ARCH_X86, portable, "\tmov rax, 7\n\tret\n", 8,
                            "phase1: if_arch selects x86_64 & skips nested struct/do/end in inactive aarch64 arm");
    }

    /* 4. -D CLI defines + if_const comparisons */
    {
        const char *src =
            "if_const MODE == 2\n"
            "\tmov x0, 22\n"
            "elseif_const MODE > 2\n"
            "\tmov x0, 33\n"
            "else\n"
            "\tmov x0, 11\n"
            "end\n"
            "ret\n";
        AsmContext ctx;
        ByteBuf bin;
        bytebuf_init(&bin);
        asm_init(&ctx, ARCH_AARCH64);
        CHECK(asm_add_define(&ctx, "MODE", i128_from_i64(2)), "phase1: asm_add_define MODE=2");
        CHECK(asm_assemble_memory(&ctx, "def.asm", src, strlen(src), &bin) && bin.len == 8,
              "phase1: if_const MODE == 2 selects matching arm");
        ByteBuf ref;
        bytebuf_init(&ref);
        AsmContext rctx;
        asm_init(&rctx, ARCH_AARCH64);
        CHECK(asm_assemble_memory(&rctx, "ref.asm", "mov x0, 22\nret\n", 15, &ref) &&
              bin.len == ref.len && memcmp(bin.data, ref.data, bin.len) == 0,
              "phase1: -D MODE=2 emits exact mov x0, 22 + ret");
        asm_free(&rctx);
        bytebuf_free(&ref);
        asm_free(&ctx);
        bytebuf_free(&bin);
    }

    /* 5. Layout-dependent assert ($ - start) & failing assert diagnostics */
    asm_mem_expect_same(ARCH_AARCH64,
        "start:\n"
        "\tmov x0, 1\n"
        "\tret\n"
        "assert $ - start == 8\n",
        "start:\n\tmov x0, 1\n\tret\n", 8, "phase2: layout-dependent assert ($ - start == 8) passes");

    asm_mem_expect_err(ARCH_AARCH64, "assert 1 == 2\n", "assertion failed", "phase2: failing assert rejected");
    asm_mem_expect_err(ARCH_AARCH64, "start:\nmov x0, 1\nassert $ - start == 8\n",
                       "assertion failed", "phase2: failing layout assert rejected");
    asm_mem_expect_err(ARCH_AARCH64, "if_arch aarch64\nmov x0, 1\n",
                       "unterminated conditional", "phase1: unterminated if_arch rejected");
    asm_mem_expect_err(ARCH_AARCH64, "struct Bad\n\ta: u64\n",
                       "unterminated 'struct Bad'", "phase2: unterminated struct rejected");
    asm_mem_expect_err(ARCH_AARCH64, "enum Bad\n\tA\n",
                       "unterminated 'enum Bad'", "phase2: unterminated enum rejected");

    /* 6. Local regions, emit, appending same-name regions, nesting with if_arch, unemitted region = 0 bytes */
    asm_mem_expect_same(ARCH_AARCH64,
        "region helper\n"
        "f1:\n"
        "\tmov x0, 1\n"
        "\tret\n"
        "end\n"
        "region unused\n"
        "dead_fn:\n"
        "\tmov x0, 99\n"
        "\tret\n"
        "assert 0\n" /* never runs because region unused is never emitted */
        "end\n"
        "region helper\n" /* appends to helper */
        "f2:\n"
        "\tif_arch aarch64\n"
        "\t\tmov x0, 2\n"
        "\t\tret\n"
        "\telse\n"
        "\t\tassert 0\n"
        "\tend\n"
        "end\n"
        "org 0x400000\n" /* region definitions did NOT block org! */
        "entry:\n"
        "\tbl f1\n"
        "\tbl f2\n"
        "\tret\n"
        "emit helper\n"
        "assert $ - entry == 28\n",
        "org 0x400000\n"
        "entry:\n"
        "\tbl f1\n"
        "\tbl f2\n"
        "\tret\n"
        "f1:\n"
        "\tmov x0, 1\n"
        "\tret\n"
        "f2:\n"
        "\tmov x0, 2\n"
        "\tret\n",
        28, "phase3: local region/emit, org after region, append region, unemitted region = 0 bytes");

    /* 7. Region inside inactive if_arch skipped cleanly; active region with match + advise works */
    {
        const char *src =
            "if_arch x86_64\n"
            "\tregion text\n"
            "\tfoo:\n"
            "\t\tmov rax, 1\n"
            "\t\tret\n"
            "\tend\n"
            "elseif_arch aarch64\n"
            "\tregion text\n"
            "\tfoo:\n"
            "\t\tmov x0, 1\n"
            "\t\tret\n"
            "\tend\n"
            "end\n"
            "emit text\n";
        AdviseOptions opts = { 0 };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "reg_adv.asm", src, &opts, &rep, NULL) &&
              rep.len == 1 && strcmp(rep.items[0].rule_id, "smaller-immediate") == 0,
              "phase3: kyogre advise analyzes emitted region statements cleanly");
        advise_report_free(&rep);
    }

    /* 8. Negative region/emit diagnostics */
    asm_mem_expect_err(ARCH_AARCH64,
        "region r\nfoo:\n\tret\nend\nentry:\n\tbl foo\n",
        "unemitted region", "phase3: referencing symbol in unemitted region rejected");
    asm_mem_expect_err(ARCH_AARCH64,
        "region r\nfoo:\n\tret\nend\nemit r\nemit r\n",
        "already been emitted", "phase3: double emit of same region rejected");
    asm_mem_expect_err(ARCH_AARCH64,
        "region a\nregion b\nend\nend\n",
        "nested 'region'", "phase3: nested region rejected");
    asm_mem_expect_err(ARCH_AARCH64,
        "region a\n\tret\n",
        "unterminated 'region'", "phase3: unterminated region rejected");
    asm_mem_expect_err(ARCH_AARCH64,
        "emit nope\n",
        "unknown region", "phase3: emit unknown region rejected");

    /* 9. Priority 1: --map and --list byte accounting & provenance */
    {
        const char *src =
            "org 0x1000\n"
            "region helper\n"
            "add_one:\n"
            "\tdo\n"
            "\t\tlet a @ x0\n"
            "\t\ta += 1\n"
            "\t\tret\n"
            "\tend\n"
            "end\n"
            "region unused_reg\n"
            "never:\n\tret\n"
            "end\n"
            "entry:\n"
            "\tbl add_one\n"
            "\tret\n"
            "align 16\n"
            "emit helper\n"
            "padto 32\n";
        AsmContext ctx;
        ByteBuf bin;
        bytebuf_init(&bin);
        asm_init(&ctx, ARCH_AARCH64);
        CHECK(asm_assemble_memory(&ctx, "vis.asm", src, strlen(src), &bin) && bin.len == 32,
              "priority1: map/list fixture assembles to 32 bytes");
        FILE *mf = tmpfile();
        FILE *lf = tmpfile();
        CHECK(mf != NULL && lf != NULL, "priority1: tmpfile creation succeeds");
        if (mf && lf) {
            asm_write_map(&ctx, &bin, mf);
            asm_write_listing(&ctx, &bin, lf);
            rewind(mf);
            rewind(lf);
            char mbuf[4096], lbuf[4096];
            size_t mn = fread(mbuf, 1, sizeof(mbuf) - 1, mf);
            size_t ln = fread(lbuf, 1, sizeof(lbuf) - 1, lf);
            mbuf[mn] = '\0';
            lbuf[ln] = '\0';
            CHECK(strstr(mbuf, "total:      32 bytes (accounted: 32 bytes)") != NULL &&
                  strstr(mbuf, "code=16") != NULL &&
                  strstr(mbuf, "align-pad=8") != NULL &&
                  strstr(mbuf, "padto-pad=8") != NULL &&
                  strstr(mbuf, "[emitted]") != NULL &&
                  strstr(mbuf, "[unemitted]") != NULL,
                  "priority1: --map accounts for every byte including align-pad, padto-pad, and region state");
            CHECK(strstr(lbuf, "; === emit vis.helper") != NULL &&
                  strstr(lbuf, "[ext]") != NULL &&
                  strstr(lbuf, "[raw]") != NULL &&
                  strstr(lbuf, "[pad]") != NULL &&
                  strstr(lbuf, "a += 1") != NULL,
                  "priority1: --list exposes sugar [ext], raw [raw], pad [pad], region provenance, and source lines");
            fclose(mf);
            fclose(lf);
        }
        bytebuf_free(&bin);
        asm_free(&ctx);
    }

    /* 10. Priority 2: Machine-checkable contracts (PROVEN, VIOLATED, UNPROVEN) on AArch64 + x86-64 */
    {
        const char *a64_contracts =
            "contract good_leaf\n"
            "\tinputs x0, x1\n"
            "\toutputs x0\n"
            "\tclobbers x2, flags\n"
            "\tstack_max 0\n"
            "\tstack_net 0\n"
            "end\n"
            "good_leaf:\n"
            "\tadd x2, x0, x1\n"
            "\tadds x0, x2, 1\n"
            "\tret\n"
            "\n"
            "contract good_saved\n"
            "\tinputs x0\n"
            "\toutputs x0\n"
            "\tclobbers x1, x2, flags\n"
            "\tstack_max 32\n"
            "\tstack_net 0\n"
            "end\n"
            "good_saved:\n"
            "\tstp x29, x30, [sp, -32]!\n"
            "\tstp x19, x20, [sp, 16]\n"
            "\tmov x19, x0\n"
            "\tmov x20, 7\n"
            "\tmov x1, x20\n"
            "\tmov x0, x19\n"
            "\tbl good_leaf\n"
            "\tldp x19, x20, [sp, 16]\n"
            "\tldp x29, x30, [sp], 32\n"
            "\tret\n"
            "\n"
            "contract bad_clobber\n"
            "\tinputs x0\n"
            "\toutputs x0\n"
            "\tclobbers none\n"
            "\tstack_max 0\n"
            "end\n"
            "bad_clobber:\n"
            "\tmov x19, x0\n" /* violates: x19 not permitted! */
            "\tret\n"
            "\n"
            "contract bad_stack\n"
            "\toutputs x0\n"
            "\tclobbers none\n"
            "\tstack_max 16\n"
            "\tstack_net 0\n"
            "end\n"
            "bad_stack:\n"
            "\tsub sp, sp, 32\n" /* exceeds stack_max 16 AND leaks net 32 != 0 */
            "\tret\n"
            "\n"
            "uncontracted_helper:\n"
            "\tret\n"
            "\n"
            "contract unproven_callee\n"
            "\toutputs x0\n"
            "\tclobbers x30\n"
            "end\n"
            "unproven_callee:\n"
            "\tbl uncontracted_helper\n"
            "\tret\n";
        AdviseOptions opts = { .show_contracts = true };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "ct.asm", a64_contracts, &opts, &rep, NULL),
              "priority2: aarch64 contract suite analyzes cleanly");
        CHECK(rep.contract_len == 5, "priority2: all 5 aarch64 contracts evaluated");
        if (rep.contract_len == 5) {
            CHECK(rep.contracts[0].status == CONTRACT_PROVEN, "priority2: good_leaf PROVEN");
            CHECK(rep.contracts[1].status == CONTRACT_PROVEN &&
                  rep.contracts[1].actual_stack_max == 32 &&
                  rep.contracts[1].actual_stack_net == 0,
                  "priority2: good_saved PROVEN (stp/ldp x19/x20/x29/x30 + contracted bl)");
            CHECK(rep.contracts[2].status == CONTRACT_VIOLATED &&
                  (rep.contracts[2].actual_regs & (1u << 19)) != 0,
                  "priority2: bad_clobber VIOLATED (x19 unpermitted)");
            CHECK(rep.contracts[3].status == CONTRACT_VIOLATED &&
                  rep.contracts[3].actual_stack_max == 32 &&
                  rep.contracts[3].actual_stack_net == 32,
                  "priority2: bad_stack VIOLATED (stack_max=32>16 and net=32!=0)");
            CHECK(rep.contracts[4].status == CONTRACT_UNPROVEN,
                  "priority2: unproven_callee UNPROVEN (distinct from PROVEN & VIOLATED)");
        }
        advise_report_free(&rep);
    }
    {
        /* x86-64 push/pop restore PROVEN + indirect jmp UNPROVEN */
        const char *x64_contracts =
            "bits 64\n"
            "contract x64_saved\n"
            "\tinputs rdi\n"
            "\toutputs rax\n"
            "\tclobbers flags\n"
            "\tstack_max 16\n"
            "\tstack_net 0\n"
            "end\n"
            "x64_saved:\n"
            "\tpush rbx\n"
            "\tpush r12\n"
            "\tmov rbx, rdi\n"
            "\tlea r12, [rbx + 1]\n"
            "\tmov rax, r12\n"
            "\tadd rax, 2\n"
            "\tpop r12\n"
            "\tpop rbx\n"
            "\tret\n"
            "\n"
            "contract x64_ind\n"
            "\tinputs rdi\n"
            "\tclobbers none\n"
            "end\n"
            "x64_ind:\n"
            "\tjmp rdi\n";
        AdviseOptions opts = { .show_contracts = true };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "ct64.asm", x64_contracts, &opts, &rep, NULL) &&
              rep.contract_len == 2 &&
              rep.contracts[0].status == CONTRACT_PROVEN &&
              rep.contracts[0].actual_stack_max == 16 &&
              rep.contracts[1].status == CONTRACT_UNPROVEN,
              "priority2: x86-64 push/pop save-restore PROVEN and indirect jmp UNPROVEN");
        advise_report_free(&rep);
    }

    /* 11. Priority 3: Explicit stack frames (deterministic expansion + contract proof + JIT) */
    asm_mem_expect_same(ARCH_AARCH64,
        "fn:\n"
        "\tframe save x29, x30, x19, x20\n"
        "\t\tmov x19, x0\n"
        "\t\tadd x0, x19, 5\n"
        "\tend\n"
        "\tret\n",
        "fn:\n"
        "\tstp x29, x30, [sp, -32]!\n"
        "\tstp x19, x20, [sp, 16]\n"
        "\tmov x19, x0\n"
        "\tadd x0, x19, 5\n"
        "\tldp x19, x20, [sp, 16]\n"
        "\tldp x29, x30, [sp], 32\n"
        "\tret\n",
        28, "priority3: AArch64 frame save-only expands to exact stp/ldp pre/post-indexed sequence");

    asm_mem_expect_same(ARCH_AARCH64,
        "fn:\n"
        "\tframe save x19, x20 locals(a: u64, b: u64)\n"
        "\t\tassert frame.a == 0\n"
        "\t\tassert frame.b == 8\n"
        "\t\tassert frame.SIZE == 32\n"
        "\t\tstr x0, [sp, frame.a]\n"
        "\t\tldr x19, [sp, frame.a]\n"
        "\t\tmov x0, x19\n"
        "\tend\n"
        "\tret\n",
        "fn:\n"
        "\tsub sp, sp, 32\n"
        "\tstp x19, x20, [sp, 16]\n"
        "\tstr x0, [sp, 0]\n"
        "\tldr x19, [sp, 0]\n"
        "\tmov x0, x19\n"
        "\tldp x19, x20, [sp, 16]\n"
        "\tadd sp, sp, 32\n"
        "\tret\n",
        32, "priority3: AArch64 frame with locals expands deterministically and resolves frame.<field>");

    asm_mem_expect_same(ARCH_X86,
        "bits 64\n"
        "fn:\n"
        "\tframe save rbx, r12 locals(x: u64, y: u64) align 16\n"
        "\t\tassert frame.x == 0\n"
        "\t\tassert frame.y == 8\n"
        "\t\tassert frame.SIZE == 24\n"
        "\t\tmov qword [rsp + frame.x], rdi\n"
        "\t\tmov rbx, qword [rsp + frame.x]\n"
        "\t\tmov rax, rbx\n"
        "\tend\n"
        "\tret\n",
        "bits 64\n"
        "fn:\n"
        "\tpush rbx\n"
        "\tpush r12\n"
        "\tsub rsp, 24\n"
        "\tmov qword [rsp + 0], rdi\n"
        "\tmov rbx, qword [rsp + 0]\n"
        "\tmov rax, rbx\n"
        "\tadd rsp, 24\n"
        "\tpop r12\n"
        "\tpop rbx\n"
        "\tret\n",
        (size_t)-1, "priority3: x86-64 frame save + locals + align 16 expands deterministically");

    {
        /* Frame verified directly under Priority 2 contract! */
        const char *framed_ct =
            "contract framed_fn\n"
            "\tinputs x0\n"
            "\toutputs x0\n"
            "\tclobbers none\n"
            "\tstack_max 32\n"
            "\tstack_net 0\n"
            "end\n"
            "framed_fn:\n"
            "\tframe save x19, x20 locals(tmp: u64)\n"
            "\t\tstr x0, [sp, frame.tmp]\n"
            "\t\tldr x19, [sp, frame.tmp]\n"
            "\t\tadd x20, x19, 10\n"
            "\t\tmov x0, x20\n"
            "\tend\n"
            "\tret\n";
        AdviseOptions opts = { .show_contracts = true };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "fr.asm", framed_ct, &opts, &rep, NULL) &&
              rep.contract_len == 1 && rep.contracts[0].status == CONTRACT_PROVEN &&
              rep.contracts[0].actual_stack_max == 32 && rep.contracts[0].actual_stack_net == 0,
              "priority3: explicit frame passes Priority 2 contract verification as PROVEN");
        advise_report_free(&rep);
    }

#if defined(__aarch64__) && defined(__linux__)
    {
        size_t msz = 0;
        void *fn = jit_a64(
            "framed_jit:\n"
            "\tframe save x19, x20 locals(a: u64, b: u64)\n"
            "\t\tstr x0, [sp, frame.a]\n"
            "\t\tstr x1, [sp, frame.b]\n"
            "\t\tldr x19, [sp, frame.a]\n"
            "\t\tldr x20, [sp, frame.b]\n"
            "\t\tadd x0, x19, x20\n"
            "\tend\n"
            "\tret\n", &msz);
        CHECK(fn != NULL, "jit a64: explicit frame compiles");
        if (fn) {
            typedef uint64_t (*ffn)(uint64_t, uint64_t);
            ffn f;
            memcpy(&f, &fn, sizeof(f));
            CHECK(f(19, 23) == 42, "jit a64: explicit frame preserves x19/x20 and computes 19+23=42");
            munmap(fn, msz);
        }
    }
#endif
}

static bool assemble_raw_mem(Arch arch, const char *src, ByteBuf *out) {
    AsmContext ctx;
    asm_init(&ctx, arch);
    ctx.output_format = FMT_RAW;
    bool ok = asm_assemble_memory(&ctx, "raw_test.asm", src, strlen(src), out);
    asm_free(&ctx);
    return ok;
}

static bool assemble_obj_mem(Arch arch, const char *src, ByteBuf *out) {
    AsmContext ctx;
    asm_init(&ctx, arch);
    ctx.output_format = FMT_ELF64_OBJ;
    bool ok = asm_assemble_memory(&ctx, "obj_test.asm", src, strlen(src), out);
    asm_free(&ctx);
    return ok;
}

static void test_elf64_objects(void) {
    ByteBuf b1, b2;
    bytebuf_init(&b1);
    bytebuf_init(&b2);

    /* 1. Valid AArch64 and x86-64 ELF64 ET_REL objects + reproducibility */
    const char *a64_ok =
        "export foo, function\n"
        "export buf, object\n"
        "extern bar, function\n"
        "region bss, alloc, write, nobits, align=16\n"
        "buf:\n\tfill 32\n"
        "end\n"
        "region text, alloc, exec, align=16\n"
        "foo:\n"
        "\tadrp x0, got(buf)\n"
        "\tldr x0, [x0, got_lo12(buf)]\n"
        "\tb bar\n"
        "end\n";
    CHECK(assemble_obj_mem(ARCH_AARCH64, a64_ok, &b1) &&
          assemble_obj_mem(ARCH_AARCH64, a64_ok, &b2) &&
          b1.len >= 64 && memcmp(b1.data, "\x7f""ELF\x02\x01\x01", 7) == 0 &&
          b1.data[16] == 1 && b1.data[18] == 183 &&
          b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "priority4: AArch64 elf64-obj generates reproducible ET_REL EM_AARCH64 object");

    const char *x64_ok =
        "export foo, function\n"
        "extern bar, function\n"
        "region text, alloc, exec, align=16\n"
        "foo:\n"
        "\tmov rax, [rel gotpcrel(bar)]\n"
        "\tcall plt(bar)\n"
        "\tret\n"
        "end\n";
    CHECK(assemble_obj_mem(ARCH_X86, x64_ok, &b1) &&
          assemble_obj_mem(ARCH_X86, x64_ok, &b2) &&
          b1.len >= 64 && b1.data[16] == 1 && b1.data[18] == 62 &&
          b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "priority4: x86-64 elf64-obj generates reproducible ET_REL EM_X86_64 object");

    /* 2. Flat-binary (raw) rejects object-only directives & region attributes */
    CHECK(!assemble_raw_mem(ARCH_AARCH64, "export fn\nfn:\n\tret\n", &b1),
          "priority4: raw format rejects 'export'");
    CHECK(!assemble_raw_mem(ARCH_AARCH64, "extern fn\n\tbl fn\n", &b1),
          "priority4: raw format rejects 'extern'");
    CHECK(!assemble_raw_mem(ARCH_AARCH64, "region text, alloc, exec\nfn:\n\tret\nend\nemit text\n", &b1),
          "priority4: raw format rejects ELF region attributes (alloc/exec)");
    CHECK(!assemble_raw_mem(ARCH_AARCH64, "x:\n\tadrp x0, got(x)\n", &b1),
          "priority4: raw format rejects relocation operator got()");

    /* 3. Object mode rejects org, unplaced code, undefined export, export/extern conflicts */
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "org 0x400000\nregion text, alloc, exec\n\tret\nend\n", &b1),
          "priority4: elf64-obj rejects 'org'");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "fn:\n\tret\n", &b1),
          "priority4: elf64-obj rejects placed statements outside a region");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "export missing_sym, function\nregion text, alloc, exec\n\tret\nend\n", &b1),
          "priority4: elf64-obj rejects undefined export");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "extern dup_s\nexport dup_s\nregion text, alloc, exec\n\tret\nend\n", &b1),
          "priority4: elf64-obj rejects export+extern conflict");
    CHECK(!assemble_obj_mem(ARCH_AARCH64,
                            "export f, function\nexport f, object\nregion text, alloc, exec\nf:\n\tret\nend\n", &b1),
          "priority4: elf64-obj rejects conflicting repeated export attributes");
    CHECK(!assemble_obj_mem(ARCH_AARCH64,
                            "extern f, function\nextern f, object\nregion text, alloc, exec\n\tbl f\nend\n", &b1),
          "priority4: elf64-obj rejects conflicting repeated extern attributes");
    CHECK(!assemble_obj_mem(ARCH_AARCH64,
                            "region data, alloc, write\nend\nregion data, alloc\nend\n", &b1),
          "priority4: elf64-obj rejects conflicting attributes on reopened region");

    /* 4. nobits region rejects initialized data, instructions, and non-zero fill */
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "region bss, alloc, write, nobits\n\tqword 0\nend\n", &b1),
          "priority4: nobits region rejects qword initialized data");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "region bss, alloc, write, nobits\n\tnop\nend\n", &b1),
          "priority4: nobits region rejects instructions");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "region bss, alloc, write, nobits\n\tfill 16, 0xFF\nend\n", &b1),
          "priority4: nobits region rejects non-zero fill byte");
    CHECK(assemble_obj_mem(ARCH_AARCH64, "region bss, alloc, write, nobits, align=16\nbuf:\n\tfill 64\n\talign 16\nend\n", &b1),
          "priority4: nobits region accepts zero fill and align");

    /* 5. Architecture-specific relocation operator & width rejections */
    CHECK(!assemble_obj_mem(ARCH_X86, "extern f\nregion text, alloc, exec\n\tlea rax, [rel lo12(f)]\nend\n", &b1),
          "priority4: x86-64 rejects AArch64 lo12() relocation operator");
    CHECK(!assemble_obj_mem(ARCH_AARCH64, "extern f\nregion text, alloc, exec\n\tadrp x0, gotpcrel(f)\nend\n", &b1),
          "priority4: AArch64 rejects x86-64 gotpcrel() relocation operator");
    CHECK(!assemble_obj_mem(ARCH_X86, "extern f\nregion text, alloc, exec\n\tjmp short f\nend\n", &b1),
          "priority4: x86-64 rejects short branch to relocatable extern symbol");
    CHECK(!assemble_obj_mem(ARCH_X86, "bits 32\nregion text, alloc, exec\n\tnop\nend\n", &b1),
          "priority4: elf64-obj rejects 32-bit x86 instructions");

    bytebuf_free(&b1);
    bytebuf_free(&b2);
}

static void test_fp_and_simd(void) {
    ByteBuf b;
    bytebuf_init(&b);

    /* 1. IEEE-754 f32 / f64 data directives (including -0.0, hex float, inf, nan) */
    {
        const char *src =
            "f32 0.0, -0.0, 1.5, 0x1.8p+1, inf\n"
            "f64 -2.5, 0x1.4p+2, -inf\n";
        CHECK(assemble_raw_mem(ARCH_AARCH64, src, &b) && b.len == 5 * 4 + 3 * 8,
              "fp_simd: f32/f64 directives emit exact IEEE-754 byte counts");
        if (b.len == 44) {
            uint32_t f0, f1, f2, f3, f4;
            uint64_t d0, d1, d2;
            memcpy(&f0, b.data + 0, 4);
            memcpy(&f1, b.data + 4, 4);
            memcpy(&f2, b.data + 8, 4);
            memcpy(&f3, b.data + 12, 4);
            memcpy(&f4, b.data + 16, 4);
            memcpy(&d0, b.data + 20, 8);
            memcpy(&d1, b.data + 28, 8);
            memcpy(&d2, b.data + 36, 8);
            CHECK(f0 == 0x00000000u && f1 == 0x80000000u &&
                  f2 == 0x3FC00000u && f3 == 0x40400000u && f4 == 0x7F800000u,
                  "fp_simd: f32 bit patterns exact (0.0, -0.0, 1.5, 3.0, +inf)");
            CHECK(d0 == UINT64_C(0xC004000000000000) &&
                  d1 == UINT64_C(0x4014000000000000) &&
                  d2 == UINT64_C(0xFFF0000000000000),
                  "fp_simd: f64 bit patterns exact (-2.5, 5.0, -inf)");
        }
        CHECK(!assemble_obj_mem(ARCH_AARCH64, "region bss, alloc, write, nobits\n\tf64 0.0\nend\n", &b),
              "fp_simd: nobits region rejects f64 initialized data");
    }

    /* 2. AArch64 frame save d8, d9 + contract FP/SIMD proof & violation detection */
    {
        const char *good_fp =
            "contract fp_framed\n"
            "\tinputs d0, d1\n"
            "\toutputs d0\n"
            "\tclobbers d2\n"
            "\tstack_max 16\n"
            "\tstack_net 0\n"
            "end\n"
            "fp_framed:\n"
            "\tframe save d8, d9\n"
            "\t\tfadd d8, d0, d1\n"
            "\t\tfmov d9, 2.0\n"
            "\t\tfmul d2, d8, d9\n"
            "\t\tfmov d0, d2\n"
            "\tend\n"
            "\tret\n";
        AdviseOptions opts = { .show_contracts = true };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "fp_ok.asm", good_fp, &opts, &rep, NULL) &&
              rep.contract_len == 1 && rep.contracts[0].status == CONTRACT_PROVEN &&
              rep.contracts[0].actual_stack_max == 16 && rep.contracts[0].actual_stack_net == 0,
              "fp_simd: AArch64 frame save d8, d9 proves FP contract with d8/d9 restored");
        advise_report_free(&rep);

        const char *bad_fp =
            "contract fp_bad\n"
            "\tinputs d0\n"
            "\toutputs d0\n"
            "\tclobbers none\n"
            "end\n"
            "fp_bad:\n"
            "\tfadd d8, d0, d0\n"
            "\tfmov d0, d8\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_AARCH64, "fp_bad.asm", bad_fp, &opts, &rep, NULL) &&
              rep.contract_len == 1 && rep.contracts[0].status == CONTRACT_VIOLATED &&
              (rep.contracts[0].actual_vecs & (1u << 8)) != 0,
              "fp_simd: AArch64 contract verifier catches unpermitted v8/d8 clobber");
        advise_report_free(&rep);
    }

    /* 3. x86-64 AVX2/FMA3 contract proof (flags preserved, ymm/xmm tracked) */
    {
        const char *x64_avx =
            "bits 64\n"
            "contract avx_fma\n"
            "\tinputs ymm0, ymm1, ymm2\n"
            "\toutputs ymm0\n"
            "\tclobbers ymm3\n"
            "\tstack_max 0\n"
            "\tstack_net 0\n"
            "end\n"
            "avx_fma:\n"
            "\tvmovaps ymm3, ymm0\n"
            "\tvfmadd231ps ymm3, ymm1, ymm2\n"
            "\tvmovaps ymm0, ymm3\n"
            "\tvzeroupper\n"
            "\tret\n";
        AdviseOptions opts = { .show_contracts = true };
        AdviseReport rep;
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "avx.asm", x64_avx, &opts, &rep, NULL) &&
              rep.contract_len == 1 && rep.contracts[0].status == CONTRACT_PROVEN &&
              !rep.contracts[0].actual_flags,
              "fp_simd: x86-64 AVX2/FMA3 contract PROVEN (ymm3 tracked, flags preserved)");
        advise_report_free(&rep);

        const char *x64_bad =
            "bits 64\n"
            "contract avx_bad\n"
            "\tinputs xmm0\n"
            "\toutputs xmm0\n"
            "\tclobbers none\n"
            "end\n"
            "avx_bad:\n"
            "\tvaddsd xmm5, xmm0, xmm0\n"
            "\tvmovsd xmm0, xmm0, xmm5\n"
            "\tret\n";
        advise_report_init(&rep);
        CHECK(run_advise_mem(ARCH_X86, "avx_bad.asm", x64_bad, &opts, &rep, NULL) &&
              rep.contract_len == 1 && rep.contracts[0].status == CONTRACT_VIOLATED &&
              (rep.contracts[0].actual_vecs & (1u << 5)) != 0,
              "fp_simd: x86-64 contract verifier catches unpermitted xmm5 clobber");
        advise_report_free(&rep);
    }

    /* 4. Region explicit CPU feature requirements, --map output & cpu-feature-mismatch advisor */
    {
        const char *good_req =
            "bits 64\n"
            "region custom_fast, requires=avx2\n"
            "\tvpxor ymm0, ymm0, ymm0\n"
            "\tvzeroupper\n"
            "\tret\n"
            "end\n"
            "region custom_fma, requires=avx2+fma3\n"
            "\tvfmadd231ps ymm0, ymm1, ymm2\n"
            "\tvzeroupper\n"
            "\tret\n"
            "end\n"
            "emit custom_fast\n"
            "emit custom_fma\n";
        AsmContext ctx;
        asm_init(&ctx, ARCH_X86);
        ByteBuf out_b;
        bytebuf_init(&out_b);
        bool ok = asm_assemble_memory(&ctx, "req_ok.asm", good_req, strlen(good_req), &out_b);
        CHECK(ok && ctx.diags.len == 0, "fp_simd: region requires=avx2 and requires=avx2+fma3 assemble cleanly");
        FILE *mf = tmpfile();
        asm_write_map(&ctx, &out_b, mf);
        rewind(mf);
        char mbuf[4096];
        size_t nread = fread(mbuf, 1, sizeof(mbuf) - 1, mf);
        mbuf[nread] = '\0';
        fclose(mf);
        CHECK(strstr(mbuf, "requires:   avx2+fma3") != NULL &&
              strstr(mbuf, "requires=avx2\n") != NULL &&
              strstr(mbuf, "requires=avx2+fma3\n") != NULL,
              "fp_simd: --map exposes aggregated and per-region CPU feature requirements");
        AdviseOptions aopts = { 0 };
        AdviseReport rep;
        advise_report_init(&rep);
        advise_analyze(&ctx, &out_b, &aopts, &rep);
        CHECK(rep.len == 0, "fp_simd: valid requires=avx2 and requires=avx2+fma3 produce 0 advise findings");
        advise_report_free(&rep);
        bytebuf_free(&out_b);
        asm_free(&ctx);

        /* FMA3 inside AVX2-only region MUST trigger cpu-feature-mismatch */
        const char *bad_fma =
            "bits 64\n"
            "region mem_only, requires=avx2\n"
            "\tvfmadd231ps ymm0, ymm1, ymm2\n"
            "\tvzeroupper\n"
            "\tret\n"
            "end\n"
            "emit mem_only\n";
        AdviseReport rep2;
        advise_report_init(&rep2);
        CHECK(run_advise_mem(ARCH_X86, "bad_fma.asm", bad_fma, &aopts, &rep2, NULL) &&
              rep2.len >= 1 && strcmp(rep2.items[0].rule_id, "cpu-feature-mismatch") == 0,
              "fp_simd: advisor flags FMA3 instruction inside AVX2-only region");
        advise_report_free(&rep2);

        /* Transitive call from requires=sse2 -> unannotated helper -> requires=avx2 MUST trigger cpu-feature-mismatch */
        const char *bad_trans =
            "bits 64\n"
            "region base_sse2, requires=sse2\n"
            "entry:\n"
            "\tcall mid_helper\n"
            "\tret\n"
            "end\n"
            "region mid_region\n"
            "mid_helper:\n"
            "\tcall fast_avx2\n"
            "\tret\n"
            "end\n"
            "region avx2_region, requires=avx2\n"
            "fast_avx2:\n"
            "\tvpxor ymm0, ymm0, ymm0\n"
            "\tvzeroupper\n"
            "\tret\n"
            "end\n"
            "emit base_sse2\n"
            "emit mid_region\n"
            "emit avx2_region\n";
        AdviseReport rep3;
        advise_report_init(&rep3);
        CHECK(run_advise_mem(ARCH_X86, "bad_trans.asm", bad_trans, &aopts, &rep3, NULL) &&
              rep3.len >= 1 && strcmp(rep3.items[0].rule_id, "cpu-feature-mismatch") == 0,
              "fp_simd: advisor flags transitive call from requires=sse2 into AVX2 region");
        advise_report_free(&rep3);

        /* Cross-architecture feature name must be rejected */
        const char *bad_arch_feat =
            "region text, requires=avx2\n"
            "\tret\n"
            "end\n"
            "emit text\n";
        AsmContext ctx_bad;
        asm_init(&ctx_bad, ARCH_AARCH64);
        ByteBuf ob2;
        bytebuf_init(&ob2);
        CHECK(!asm_assemble_memory(&ctx_bad, "bad_af.asm", bad_arch_feat, strlen(bad_arch_feat), &ob2) && ctx_bad.diags.len > 0,
              "fp_simd: x86 feature 'avx2' rejected on aarch64 target");
        bytebuf_free(&ob2);
        asm_free(&ctx_bad);
    }

    bytebuf_free(&b);
}

static void test_portable_shaders(void) {
    ByteBuf b1, b2;
    bytebuf_init(&b1);
    bytebuf_init(&b2);

    /* 1. Portable compute shader lowers identically under AArch64 and x86-64 hosts */
    const char *sh_ok =
        "shader compute xor_k, local=(8, 8, 1)\n"
        "\tbuffer fb @ 0\n"
        "\tuniform width @ 0\n"
        "\tlet gx @ v0\n"
        "\tlet gy @ v1\n"
        "\tlet w  @ v2\n"
        "\tlet off @ v3\n"
        "\tlet x  @ v4\n"
        "\tlet px @ v5\n"
        "\tgx = global_id.x\n"
        "\tgy = global_id.y\n"
        "\tw = width\n"
        "\toff = gy * w\n"
        "\toff = off + gx\n"
        "\toff = off << 2\n"
        "\tx = gx ^ gy\n"
        "\tpx = x | 0xff000000\n"
        "\tstore32 fb[off], px\n"
        "\tend_shader\n"
        "end\n"
        "if_const 0\n"
        "shader compute skipped_k, local=(1, 1, 1)\n"
        "\tend_shader\n"
        "end\n"
        "end\n"
        "k_gpu:\n"
        "\temit xor_k as adreno_a7xx\n"
        "k_ir:\n"
        "\temit xor_k as shader_ir\n"
        "\temit xor_k as adreno_a7xx, meta=km\n"
        "assert k_gpu.SIZE == 512\n"
        "assert k_gpu.INSTRLEN == 4\n"
        "assert k_gpu.FULLREGS == 6\n"
        "assert k_gpu.CONSTVEC4S == 4\n"
        "assert k_gpu.BUF_CBASE == 0\n"
        "assert k_gpu.USER_CBASE == 2\n"
        "assert k_gpu.LOCAL_X == 8\n"
        "assert k_gpu.LOCAL_Y == 8\n"
        "assert k_gpu.LOCAL_Z == 1\n"
        "assert k_gpu.NUM_BUFS == 1\n"
        "assert k_ir.OP_COUNT == 10\n"
        "assert k_ir.SIZE == 80\n"
        "assert km.SIZE == 512\n";
    CHECK(assemble_raw_mem(ARCH_AARCH64, sh_ok, &b1) &&
          assemble_raw_mem(ARCH_X86, sh_ok, &b2) &&
          b1.len == 512 + 80 + 512 &&
          b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "phase2.5: shader compute lowers identically under AArch64 and x86 hosts (adreno_a7xx + shader_ir)");

    /* 2. Sparse buffer binding computes NUM_BUFS = max(id) + 1 and USER_CBASE = NUM_BUFS * 2 */
    const char *sh_sparse =
        "shader compute sp_k, local=(4, 2, 1)\n"
        "\tbuffer out2 @ 2\n"
        "\tuniform u0 @ 0\n"
        "\tv0 = local_id.x\n"
        "\tv1 = wg_id.y\n"
        "\tv2 = v0 + v1\n"
        "\tv3 = u0\n"
        "\tv4 = v2 - v3\n"
        "\tv5 = v4\n"
        "\tstore32 out2[v0], v5\n"
        "\tend_shader\n"
        "end\n"
        "k_sp:\n"
        "\temit sp_k as adreno_a7xx\n"
        "assert k_sp.NUM_BUFS == 3\n"
        "assert k_sp.USER_CBASE == 6\n"
        "assert k_sp.LOCAL_X == 4\n"
        "assert k_sp.LOCAL_Y == 2\n";
    CHECK(assemble_raw_mem(ARCH_AARCH64, sh_sparse, &b1) && b1.len > 0 && (b1.len & 127) == 0,
          "phase2.5: sparse buffer binding sets NUM_BUFS=3 and USER_CBASE=6");

    /* 3. elf64-obj accepts emit ... as in alloc region and rejects in nobits */
    const char *sh_obj =
        "shader compute obj_k, local=(1, 1, 1)\n"
        "\tend_shader\n"
        "end\n"
        "region rodata, alloc, align=128\n"
        "k_obj:\n"
        "\temit obj_k as adreno_a7xx\n"
        "end\n";
    CHECK(assemble_obj_mem(ARCH_AARCH64, sh_obj, &b1) && b1.len >= 128,
          "phase2.5: elf64-obj emits shader binary cleanly inside alloc region");

    const char *sh_nobits =
        "shader compute nb_k, local=(1, 1, 1)\n"
        "\tend_shader\n"
        "end\n"
        "region bss, alloc, write, nobits\n"
        "\temit nb_k as adreno_a7xx\n"
        "end\n";
    CHECK(!assemble_obj_mem(ARCH_AARCH64, sh_nobits, &b1),
          "phase2.5: emit ... as rejected inside nobits region");

    /* 4. Negative diagnostics: unknown target, duplicate shader, missing end_shader, bad local */
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tend_shader\nend\nemit s as bad_target\n", &b1),
          "phase2.5: unknown shader target rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tend_shader\nend\n"
                            "shader compute s, local=(1,1,1)\n\tend_shader\nend\n", &b1),
          "phase2.5: duplicate shader name rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tv32 = 1\n\tend_shader\nend\n", &b1),
          "phase2.5: out-of-range virtual register v32 rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(0,1,1)\n\tend_shader\nend\n", &b1),
          "phase2.5: local_x=0 rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "width = 99\nshader compute s, local=(1,1,1)\n\tuniform width @ 0\n"
                            "\tv0 = v0 + width\n\tend_shader\nend\n", &b1),
          "phase2.5: shader uniform shadows outer host constant in constant expression");
    CHECK(assemble_raw_mem(ARCH_AARCH64,
                           "if_const 0\nshader compute sk, local=(1,1,1)\n\tlet frame @ v0\n"
                           "\tframe = 1\n\tend_shader\nend\nend\n"
                           "shader compute ok, local=(1,1,1)\n\tlet v01 @ v1\n\tv01 = 5\n\tend_shader\nend\n"
                           "k:\n\temit ok as shader_ir\nassert k.OP_COUNT == 2\n", &b1),
          "phase2.5: inactive if_const skips shader with `frame = 1` and `v01` alias matches selfhost");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tend_shader\nend\n"
                            "if_const 1\nlbl:\nend\n\temit s as adreno_a7xx\nassert lbl.SIZE > 0\n", &b1),
          "phase2.5: prev_nonlocal_lbl does not bleed across conditional 'end'");

    /* 5. Phase 3: f32 literals, SFU/math/conv builtins, v0..v31 two-tier scratch, nested if/else/while */
    const char *sh_p3 =
        "shader compute p3_k, local=(8, 8, 1)\n"
        "\tbuffer fb @ 0\n"
        "\tlet x @ v0\n"
        "\tlet f @ v20\n"
        "\tlet c @ v21\n"
        "\tlet i @ v22\n"
        "\tx = global_id.x\n"
        "\tf = u32_to_f32(x)\n"
        "\tc = -1.5\n"
        "\tf = fma(f, c, c)\n"
        "\tf = fsqrt(fabs(f))\n" /* invalid nested call tested separately below */
        "\tend_shader\n"
        "end\n";
    (void)sh_p3;
    const char *sh_p3_ok =
        "shader compute p3_k, local=(8, 8, 1)\n"
        "\tbuffer fb @ 0\n"
        "\tlet x @ v0\n"
        "\tlet f @ v20\n"
        "\tlet c @ v21\n"
        "\tlet i @ v22\n"
        "\tx = global_id.x\n"
        "\tf = u32_to_f32(x)\n"
        "\tc = -1.5\n"
        "\tf = fma(f, c, c)\n"
        "\tf = fabs(f)\n"
        "\tf = fsqrt(f)\n"
        "\tf = frcp(f)\n"
        "\tf = frsq(f)\n"
        "\tf = ffloor(f)\n"
        "\tf = fneg(f)\n"
        "\tf = fadd(f, c)\n"
        "\tf = fsub(f, c)\n"
        "\tf = fmul(f, c)\n"
        "\tf = fmin(f, c)\n"
        "\tf = fmax(f, c)\n"
        "\ti = f32_to_s32(f)\n"
        "\tf = s32_to_f32(i)\n"
        "\ti = f32_to_u32(f)\n"
        "\tif f32 f < c then\n"
        "\t\twhile u32 i ~= x do\n"
        "\t\t\ti = i + 1\n"
        "\t\tend\n"
        "\telse\n"
        "\t\ti = 0\n"
        "\tend\n"
        "\tstore32 fb[x], i\n"
        "\tend_shader\n"
        "end\n"
        "k3:\n"
        "\temit p3_k as adreno_a7xx\n"
        "assert k3.FULLREGS == 10\n"
        "assert k3.BRANCHSTACK == 4\n"
        "assert (k3.SIZE & 127) == 0\n";
    CHECK(assemble_raw_mem(ARCH_AARCH64, sh_p3_ok, &b1) &&
          assemble_raw_mem(ARCH_X86, sh_p3_ok, &b2) &&
          b1.len == b2.len && memcmp(b1.data, b2.data, b1.len) == 0,
          "phase3: f32/SFU/conv + v0..v31 + nested if/else/while lowers identically on AArch64 and x86");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tif u32 v0 < v1 then\n\t\tend_shader\n\tend\nend\n", &b1),
          "phase3: end_shader inside open if block rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\telse\n\tend_shader\nend\n", &b1),
          "phase3: stray else inside shader rejected");
    CHECK(!assemble_raw_mem(ARCH_AARCH64,
                            "shader compute s, local=(1,1,1)\n\tlet fadd @ v0\n\tend_shader\nend\n", &b1),
          "phase3: reserved math builtin name rejected as shader alias");
    {
        const char *flt_bits_src =
            "shader compute flt_k, local=(1, 1, 1)\n"
            "\tv0 = -0.0\n"
            "\tv1 = 0x1.8p+1\n"
            "\tend_shader\n"
            "end\n"
            "emit flt_k as shader_ir\n";
        CHECK(assemble_raw_mem(ARCH_AARCH64, flt_bits_src, &b1) && b1.len == 24,
              "phase3: -0.0 and hex float literal emit exact 3-op shader_ir");
        if (b1.len == 24) {
            uint32_t imm0 = 0, imm1 = 0;
            memcpy(&imm0, b1.data + 4, 4);
            memcpy(&imm1, b1.data + 12, 4);
            CHECK(imm0 == 0x80000000u && imm1 == 0x40400000u,
                  "phase3: -0.0 preserves 0x80000000 sign bit and 0x1.8p+1 == 0x40400000 (3.0f)");
        }
    }

    bytebuf_free(&b1);
    bytebuf_free(&b2);
}

int main(void) {
    test_spec_acceptance();
    test_lexer_and_exprs();
    test_x86_encoding_rules();
    test_x86_disasm_roundtrip();
    test_aarch64();
    test_scoped_extensions();
    test_modules_and_data_decls();
    test_assembly_guidance();
    test_expanded_advise_rules();
    test_elf64_objects();
    test_fp_and_simd();
    test_portable_shaders();

    printf("C17 test suite: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
