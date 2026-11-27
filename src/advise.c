#include "advise.h"
#include "aarch64.h"
#include "x86.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ==== Rule Registry ("Adding a rule") ==== */

static const AdviseRuleDef ADVISE_RULES[] = {
    /* ---- Original 4 spec rules ---- */
    {
        .id = "smaller-immediate",
        .arch_mask = ADV_ARCH_X86,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "mov r64, k (unsigned 32-bit literal, eligible data register)",
        .required_facts = "0 <= k <= 0xffffffff, non-relocated, no explicit encoding prefix/constraint, r64 != rsp",
        .observation_points = "entry and exit of the single mov instruction",
        .proof_or_intent = "In x86-64, writing r32 zero-extends to full r64 and preserves all flags identically to mov r64, k.",
        .exclusions = "negative literal, >32-bit literal, rsp, label/relocation operand, explicit prefix override, or no byte saving",
        .benefit_metric = "measured local instruction byte reduction via active x86 encoder",
    },
    {
        .id = "repeat-zero-test",
        .arch_mask = ADV_ARCH_X86,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "64-bit register sub immediately before repeat's `until n == 0`",
        .required_facts = "single entry through sub (no user label or continue bypassing sub); same full-width physical register; CF, OF, AF dead on both loop back-edge and exit",
        .observation_points = "entry of sub and both outgoing edges of `until n == 0`",
        .proof_or_intent = "64-bit sub sets ZF, SF, PF identically to `test n, n`; differing CF/OF/AF are proven dead on every successor.",
        .exclusions = "bypassing entry/continue, mismatched width/register, live or escaping CF/OF/AF, unmodeled successor",
        .benefit_metric = "eliminates redundant `test r, r` instruction and measures local byte saving",
    },
    {
        .id = "zero-branch",
        .arch_mask = ADV_ARCH_AARCH64,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "raw `cmp Xn/Wn, #0` immediately followed by `b.eq L` or `b.ne L`",
        .required_facts = "single entry through cmp; NZCV completely dead on both taken and fallthrough paths; cbz/cbnz target reachable after disposable layout",
        .observation_points = "entry of cmp and both outgoing edges of b.eq/b.ne",
        .proof_or_intent = "cbz/cbnz branches on Xn/Wn ==/!= 0 identically to cmp #0 + b.eq/b.ne while leaving dead NZCV unmodified.",
        .exclusions = "entry label at branch, live/escaping NZCV on either successor, out-of-range target, sp/xzr base, already scoped cbz/cbnz",
        .benefit_metric = "replaces 2 instructions (8 bytes) with 1 instruction (4 bytes)",
    },
    {
        .id = "flag-source",
        .arch_mask = ADV_ARCH_AARCH64,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "plain flag-preserving `sub Xn, ...` immediately before repeat's `until flags.z`",
        .required_facts = "every path into `until flags.z` passes the plain `sub`; `sub` preserves NZCV; Xn is eligible for `until n == 0`",
        .observation_points = "the `until flags.z` guard immediately after the flag-preserving decrement",
        .proof_or_intent = "Plain `sub` leaves Z unchanged so `until flags.z` tests an earlier flag rather than the updated count; switching to `until n == 0` intentionally changes behavior to test the new count.",
        .exclusions = "decrement is `subs`, guard already tests count, bypassing entry/continue, ineligible register",
        .benefit_metric = "intent clarification only (--intent)",
    },

    /* ---- Tier 1-2 Expanded Proven Rules (code-size / static instruction count only) ---- */
    {
        .id = "redundant-move",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "register self-copy `mov r, r` preserving all bits and flags",
        .required_facts = "same source and destination physical register; width does not zero-extend upper bits (excludes x86-64 r32 and AArch64 Wd); no explicit prefix override",
        .observation_points = "entry and exit of the mov instruction",
        .proof_or_intent = "Self-copy on full-width (or x86 sub-16/8-bit) register leaves all architectural registers and flags unchanged.",
        .exclusions = "x86-64 32-bit mov r32, r32 (zero-extends upper 32 bits), AArch64 mov Wd, Wn (zero-extends upper 32 bits), explicit encoding prefixes",
        .benefit_metric = "removes 1 redundant instruction and its exact local byte size",
    },
    {
        .id = "zero-idiom",
        .arch_mask = ADV_ARCH_X86,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "`mov r64, 0` or `mov r32, 0` with all RFLAGS dead",
        .required_facts = "literal 0 (non-relocated), eligible data register (not rsp), all arithmetic flags (CF/PF/AF/ZF/SF/OF) proven dead on exit",
        .observation_points = "entry and exit of the mov instruction",
        .proof_or_intent = "`xor r32, r32` writes 0 to the full 64-bit register identically to `mov r64/r32, 0`, and its modified flags are dead.",
        .exclusions = "any live or escaping flag, rsp, relocation, explicit prefix override, or no local byte saving",
        .benefit_metric = "measured local instruction byte reduction via active x86 encoder",
    },
    {
        .id = "test-immediate-zero",
        .arch_mask = ADV_ARCH_X86,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "`cmp r, 0` where AF is dead and `test r, r` is shorter",
        .required_facts = "register operand compared to literal 0 (non-relocated), AF proven dead after instruction, `test r, r` encodes shorter",
        .observation_points = "entry and exit of the cmp instruction",
        .proof_or_intent = "`test r, r` computes identical ZF, SF, PF, CF(=0), and OF(=0) to `cmp r, 0`; the only differing flag (AF) is dead.",
        .exclusions = "live or escaping AF, relocation, explicit prefix override, or no byte saving (e.g. cmp al, 0)",
        .benefit_metric = "measured local instruction byte reduction via active x86 encoder",
    },
    {
        .id = "branch-to-next",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "raw direct branch targeting the immediately following instruction",
        .required_facts = "raw flag- and register-preserving direct branch whose resolved target offset equals branch_offset + branch_size with only zero-byte labels between",
        .observation_points = "entry of branch and entry of immediately following instruction",
        .proof_or_intent = "Both taken and fallthrough edges reach the exact same next instruction without changing any register or flag.",
        .exclusions = "extension-generated branches, explicit branch size hints (short/near), branches that modify registers (loop), indirect branches",
        .benefit_metric = "removes 1 no-op branch instruction and its measured local bytes",
    },
    {
        .id = "multiply-add",
        .arch_mask = ADV_ARCH_AARCH64,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "raw `mul tmp, a, b` followed by `add dst, acc, tmp` (or `add dst, tmp, acc`)",
        .required_facts = "single entry through mul; matching 64- or 32-bit width; tmp == dst or tmp proven dead after add; no shift/extend modifier; dst != sp",
        .observation_points = "entry of mul and exit of add",
        .proof_or_intent = "`madd dst, a, b, acc` computes identical modular (a*b + acc) and preserves NZCV; dead intermediate register is unobserved.",
        .exclusions = "entry label between mul and add, live tmp register when tmp != dst, width mismatch, shifted add, sp destination",
        .benefit_metric = "local code size: replaces 2 instructions (8 bytes) with 1 instruction (4 bytes); runtime speed is CPU-dependent",
    },
    {
        .id = "address-arithmetic",
        .arch_mask = ADV_ARCH_X86,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "raw `mov d, a` + `add d, b|k` / `sub d, k` / `shl d, 1` with dead flags",
        .required_facts = "single entry through mov; 64-bit registers; all RFLAGS dead after second instruction; candidate `lea` encodes strictly shorter",
        .observation_points = "entry of mov and exit of second instruction",
        .proof_or_intent = "`lea` computes identical 64-bit modular sum without affecting dead flags.",
        .exclusions = "entry label between instructions, live or escaping RFLAGS, relocation, unencodable rsp index, or no local byte saving",
        .benefit_metric = "local code size: measured instruction and byte reduction via active x86 encoder",
    },
    {
        .id = "constant-materialization",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "multi-instruction constant build collapsible into a single encodable `mov`",
        .required_facts = "single-entry chain (`movz`+`movk` on AArch64; `mov`+`add`/`or`/`xor` imm with dead flags on x86-64) whose combined constant encodes in a single shorter `mov`",
        .observation_points = "entry and exit of the constant-building sequence",
        .proof_or_intent = "Single native `mov` establishes the exact same register value with identical observable flags.",
        .exclusions = "intervening label, live flags on x86 ALU combine, non-encodable constant, or no local byte saving",
        .benefit_metric = "local code size: measured instruction and byte reduction via active encoder",
    },
    {
        .id = "direct-match-dispatch",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "`when <vals> then` arm inside `match` whose sole body statement is `goto <label>`",
        .required_facts = "single-entry arm body containing only one direct `goto <label>` (no intervening labels); inverted conditional branch reaches <label> on target ISA and saves local bytes",
        .observation_points = "entry of the `when` comparisons, entry of `<label>`, and fallthrough to the next arm or match exit",
        .proof_or_intent = "Replacing `when <vals> then / goto <label>` with `when <vals> goto <label>` branches directly on match, eliminating the body jump and unreachable exit jump while preserving identical register and flag state at both `<label>` and fallthrough.",
        .exclusions = "intervening label inside arm body, non-trivial arm body, out-of-range conditional branch target, or no local byte saving",
        .benefit_metric = "local code size: eliminates 1-2 branch instructions and measures exact local byte saving",
    },

    /* ---- Tier 3 Conditional / Intent Rules (--intent only) ---- */
    {
        .id = "paired-memory",
        .arch_mask = ADV_ARCH_AARCH64,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "adjacent raw `ldr`+`ldr` or `str`+`str` on same base at consecutive offsets",
        .required_facts = "single entry, same base and width (X/W), offset2 == offset1 + width, offset1 fits ldp/stp imm7, distinct load targets and Rt1 != base",
        .observation_points = "the adjacent load or store pair",
        .proof_or_intent = "Merging into `ldp`/`stp` saves 1 instruction (4 bytes) for normal memory, but changes device/MMIO access granularity and alignment/fault behavior; runtime speed is CPU-dependent.",
        .exclusions = "non-adjacent offsets, out-of-range imm7, Rt1 == Rt2 or Rt1 == base on load, entry label between accesses",
        .benefit_metric = "local code size option (-1 instruction / -4 bytes) under normal-memory assumption (--intent)",
    },
    {
        .id = "indexed-memory",
        .arch_mask = ADV_ARCH_AARCH64,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "raw zero-offset load/store paired with immediate `add`/`sub` on the same base",
        .required_facts = "single entry, Rt != base, offset fits signed 9-bit writeback [-256, 255], writeback form encodes cleanly",
        .observation_points = "the load/store and adjacent base update",
        .proof_or_intent = "Combining into pre- or post-indexed addressing saves 1 instruction (4 bytes), but alters fault-time base register state on synchronous exception; runtime speed is CPU-dependent.",
        .exclusions = "Rt == base (UNPREDICTABLE), non-zero existing offset, out-of-range imm9, entry label between pair",
        .benefit_metric = "local code size option (-1 instruction / -4 bytes) under fault-model assumption (--intent)",
    },
    {
        .id = "tail-call",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "direct `call`/`bl target` immediately followed by `ret`",
        .required_facts = "single entry into `ret` from direct `call`/`bl` with no intervening instructions or labels",
        .observation_points = "the call and immediately following return",
        .proof_or_intent = "Converting `call`/`bl` + `ret` to `jmp`/`b` depends on ABI, stack alignment, and return-address/LR expectations.",
        .exclusions = "indirect call, label between call and ret, non-empty epilogue before ret",
        .benefit_metric = "intent question about ABI-compatible tail transfer (--intent)",
    },
    {
        .id = "leaf-frame",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "standard frame-pointer prologue/epilogue in a call-free function that does not use the frame",
        .required_facts = "ordinary label entry with `push rbp; mov rbp, rsp` ... `pop rbp; ret` (x86-64) or `stp x29, x30, [sp, #-N]!` ... `ldp x29, x30, [sp], #N; ret` (AArch64) with no calls, syscalls, or frame uses in body",
        .observation_points = "function entry prologue and matching epilogue",
        .proof_or_intent = "Omitting a leaf frame saves prologue/epilogue instructions, but frame pointers may be deliberately kept for unwinding, profiling, or ABI rules.",
        .exclusions = "any call/bl/svc/syscall, any frame-register or stack access in body, indirect control transfer, or mismatched epilogue",
        .benefit_metric = "intent question about leaf frame-pointer retention (--intent)",
    },
    {
        .id = "loop-backedge",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "unconditional backward jump to a loop header whose first action is a conditional exit test",
        .required_facts = "direct unconditional backward `jmp`/`b` targeting an earlier header that immediately tests and branches past the backedge (2 branches per iteration)",
        .observation_points = "loop header test and unconditional backedge jump",
        .proof_or_intent = "Guarded bottom-tested (`repeat ... until`) loops execute 1 branch per iteration instead of 2, trading an entry guard (code size/layout) against per-iteration branch count.",
        .exclusions = "already bottom-tested loop, opaque/unmodeled header, forward jump",
        .benefit_metric = "intent question about branch-count vs. code-size tradeoff (--intent)",
    },
    {
        .id = "accumulator-chain",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "tight call-free loop carrying >= 2 serial associative updates into the same accumulator register",
        .required_facts = "backward loop (<= 32 instructions, no calls) containing >= 2 non-pointer associative updates (`add`/`xor`/`or`/`and`) targeting the same physical register",
        .observation_points = "loop body carrying the serial dependency chain",
        .proof_or_intent = "Breaking a serial accumulator across multiple registers requires free scratch registers, changes intermediate state, and depends on target CPU ILP/out-of-order width.",
        .exclusions = "loop with calls, single update, pointer/counter increment only",
        .benefit_metric = "intent question about microarchitectural ILP vs. register pressure (--intent)",
    },
    {
        .id = "vectorization",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_INTENT,
        .pattern = "straight-line scalar unit-stride memory loop with pointer bump and counter decrement",
        .required_facts = "backward loop (<= 24 instructions) with no internal branches or calls, at least one memory load/store, a scalar pointer increment, and a loop counter decrement",
        .observation_points = "loop head through backedge",
        .proof_or_intent = "SIMD vectorization (SSE/AVX or NEON) depends on non-aliasing buffers, alignment/tail strategy, SIMD register conventions, and target CPU support.",
        .exclusions = "internal branches, calls, syscalls, or non-memory loops",
        .benefit_metric = "intent question identifying a candidate SIMD workload (--intent)",
    },
    {
        .id = "contract-violation",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "routine violates its declared `contract` (clobbers, flags, stack_max, stack_net, or noreturn)",
        .required_facts = "reachable execution path from contracted entry label modifies an unpermitted register/flag, violates stack balance/max, or returns from noreturn",
        .observation_points = "contract declaration and all reachable exit paths of the routine",
        .proof_or_intent = "Contracts are declarative, zero-byte specifications verified against emitted instructions without mutating code.",
        .exclusions = "unemitted routines (verified only when placed in the assembled image)",
        .benefit_metric = "contract violation detection (correctness)",
    },
    {
        .id = "contract-unproven",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "routine `contract` cannot be statically proven along all reachable paths",
        .required_facts = "reachable path contains an indirect branch/call, call to an uncontracted routine, dynamic stack adjustment, stack-depth merge conflict, or unmodeled instruction",
        .observation_points = "contract declaration and the statement where static proof terminates",
        .proof_or_intent = "Distinguishes unproven contracts from proven and violated contracts instead of silently assuming compliance.",
        .exclusions = "unemitted routines",
        .benefit_metric = "sound verification transparency (distinguishes unproven from proven)",
    },
    {
        .id = "cpu-feature-mismatch",
        .arch_mask = ADV_ARCH_BOTH,
        .bits = 64,
        .kind = ADV_PROVEN,
        .pattern = "instruction requires a CPU feature not declared in its enclosing region's `requires=` attribute",
        .required_facts = "enclosing region has an explicit `requires=...` feature mask and instruction belongs to an extension (e.g. AVX, AVX2, FMA3, SSE4.1) absent from that mask",
        .observation_points = "emitted instruction and its enclosing region declaration",
        .proof_or_intent = "Enforces explicit CPU feature hygiene (e.g. preventing FMA3 instructions inside an AVX2-only region or VEX instructions inside an SSE2-only region).",
        .exclusions = "regions without an explicit `requires=` attribute",
        .benefit_metric = "prevents illegal-instruction faults on CPUs lacking undeclared extensions",
    },
};

const AdviseRuleDef *advise_get_rules(size_t *out_count) {
    if (out_count) *out_count = sizeof(ADVISE_RULES) / sizeof(ADVISE_RULES[0]);
    return ADVISE_RULES;
}

bool advise_validate_rules(void) {
    size_t n = sizeof(ADVISE_RULES) / sizeof(ADVISE_RULES[0]);
    for (size_t i = 0; i < n; i++) {
        const AdviseRuleDef *r = &ADVISE_RULES[i];
        if (!r->id || !r->id[0] || r->arch_mask == 0 ||
            !r->pattern || !r->pattern[0] ||
            !r->required_facts || !r->required_facts[0] ||
            !r->observation_points || !r->observation_points[0] ||
            !r->proof_or_intent || !r->proof_or_intent[0] ||
            !r->exclusions || !r->exclusions[0] ||
            !r->benefit_metric || !r->benefit_metric[0]) {
            return false;
        }
        for (size_t j = i + 1; j < n; j++) {
            if (strcmp(r->id, ADVISE_RULES[j].id) == 0) return false;
        }
    }
    return true;
}

/* ==== Report Lifecycle ==== */

void advise_report_init(AdviseReport *r) {
    memset(r, 0, sizeof(*r));
}

void advise_report_free(AdviseReport *r) {
    for (size_t i = 0; i < r->len; i++) {
        free(r->items[i].file_owned);
        free(r->items[i].message);
        free(r->items[i].actual_text);
        free(r->items[i].candidate_text);
        free(r->items[i].evidence_text);
        free(r->items[i].cost_scope_text);
    }
    free(r->items);
    for (size_t i = 0; i < r->contract_len; i++) {
        free(r->contracts[i].mod_name);
        free(r->contracts[i].sym_name);
        free(r->contracts[i].file_owned);
        free(r->contracts[i].detail);
    }
    free(r->contracts);
    memset(r, 0, sizeof(*r));
}

static void report_push(AdviseReport *r, AdviseFinding f) {
    if (f.loc.file) {
        f.file_owned = xstrdup(f.loc.file);
        f.loc.file = f.file_owned;
    }
    if (r->len == r->cap) {
        r->cap = r->cap ? r->cap * 2 : 16;
        r->items = xrealloc(r->items, r->cap * sizeof(AdviseFinding));
    }
    r->items[r->len++] = f;
}

/* ==== Suppression & Hiding ==== */

static bool is_rule_hidden(const AdviseOptions *opts, const char *rule_id) {
    if (!opts) return false;
    for (size_t i = 0; i < opts->hide_count; i++) {
        if (opts->hide_rules[i] && strcmp(opts->hide_rules[i], rule_id) == 0) {
            return true;
        }
    }
    return false;
}

static bool comment_ignores_rule(const char *text, const char *rule_id) {
    if (!text || !rule_id) return false;
    const char *p = text;
    while (*p == ' ' || *p == '\t' || *p == '\r') p++;
    const char *prefix = "advise:ignore";
    size_t plen = strlen(prefix);
    if (strncmp(p, prefix, plen) != 0) return false;
    p += plen;
    if (*p != ' ' && *p != '\t') return false;

    size_t rlen = strlen(rule_id);
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == ',' || *p == '\r') p++;
        if (!*p) break;
        const char *start = p;
        while (*p && *p != ' ' && *p != '\t' && *p != ',' && *p != '\r' && *p != '\n') p++;
        size_t len = (size_t)(p - start);
        if (len == rlen && strncmp(start, rule_id, rlen) == 0) {
            return true;
        }
    }
    return false;
}

static bool is_suppressed_at(const AsmContext *ctx, int module_idx, int line, const char *rule_id) {
    if (module_idx < 0 || (size_t)module_idx >= ctx->mod_len) return false;
    const CommentList *cl = &ctx->modules[module_idx].comments;
    for (size_t i = 0; i < cl->len; i++) {
        if (cl->items[i].is_line_comment && cl->items[i].line == line) {
            if (comment_ignores_rule(cl->items[i].text, rule_id)) return true;
        }
    }
    return false;
}

/* ==== Register Naming Helpers ==== */

static const char *x64_reg64_lower(int num) {
    static const char *const n[16] = {
        "rax", "rcx", "rdx", "rbx", "rsp", "rbp", "rsi", "rdi",
        "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"
    };
    return (num >= 0 && num < 16) ? n[num] : "?";
}

static const char *x64_reg64_upper(int num) {
    static const char *const n[16] = {
        "RAX", "RCX", "RDX", "RBX", "RSP", "RBP", "RSI", "RDI",
        "R8", "R9", "R10", "R11", "R12", "R13", "R14", "R15"
    };
    return (num >= 0 && num < 16) ? n[num] : "?";
}

static const char *x64_reg32_name(int num) {
    static const char *const n[16] = {
        "eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi",
        "r8d", "r9d", "r10d", "r11d", "r12d", "r13d", "r14d", "r15d"
    };
    return (num >= 0 && num < 16) ? n[num] : "?";
}

static const char *x64_reg16_name(int num) {
    static const char *const n[16] = {
        "ax", "cx", "dx", "bx", "sp", "bp", "si", "di",
        "r8w", "r9w", "r10w", "r11w", "r12w", "r13w", "r14w", "r15w"
    };
    return (num >= 0 && num < 16) ? n[num] : "?";
}

static const char *x64_reg8_name(int num) {
    static const char *const n[16] = {
        "al", "cl", "dl", "bl", "spl", "bpl", "sil", "dil",
        "r8b", "r9b", "r10b", "r11b", "r12b", "r13b", "r14b", "r15b"
    };
    return (num >= 0 && num < 16) ? n[num] : "?";
}

static const char *x64_reg8h_name(int num) {
    static const char *const n[4] = { "ah", "ch", "dh", "bh" };
    return (num >= 4 && num < 8) ? n[num - 4] : "?";
}

static const char *x64_reg_name(X86Reg r) {
    switch (r.cls) {
    case X86_REG_GP64: return x64_reg64_lower(r.num);
    case X86_REG_GP32: return x64_reg32_name(r.num);
    case X86_REG_GP16: return x64_reg16_name(r.num);
    case X86_REG_GP8:  return x64_reg8_name(r.num);
    case X86_REG_GP8H: return x64_reg8h_name(r.num);
    default:           return "?";
    }
}

static void a64_reg_name(A64Reg r, char *buf, size_t cap) {
    if (r.cls == A64_REG_SP) { snprintf(buf, cap, "sp"); return; }
    if (r.cls == A64_REG_WSP) { snprintf(buf, cap, "wsp"); return; }
    if (r.cls == A64_REG_X) {
        if (r.num == 31) snprintf(buf, cap, "xzr");
        else snprintf(buf, cap, "x%u", r.num);
        return;
    }
    if (r.cls == A64_REG_W) {
        if (r.num == 31) snprintf(buf, cap, "wzr");
        else snprintf(buf, cap, "w%u", r.num);
        return;
    }
    snprintf(buf, cap, "?");
}

/* ==== Symbol / Branch Target Resolution ==== */

static int find_ordinary_sym_ro(const AsmContext *ctx, int mod_idx, const char *name) {
    for (size_t i = 0; i < ctx->sym_len; i++) {
        const Symbol *s = &ctx->syms[i];
        if (s->module_idx == mod_idx &&
            (s->kind == SYM_LABEL || s->kind == SYM_CONST) &&
            s->name && strcmp(s->name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static int find_local_sym_ro(const AsmContext *ctx, int parent_sym_idx, const char *name) {
    if (parent_sym_idx < 0) return -1;
    for (size_t i = 0; i < ctx->sym_len; i++) {
        const Symbol *s = &ctx->syms[i];
        if (s->kind == SYM_LOCAL_LABEL && s->parent_sym_idx == parent_sym_idx &&
            s->name && strcmp(s->name, name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static int find_mod_ro(const AsmContext *ctx, const char *mod_name) {
    for (size_t i = 0; i < ctx->mod_len; i++) {
        if (ctx->modules[i].mod_name && strcmp(ctx->modules[i].mod_name, mod_name) == 0) {
            return (int)i;
        }
    }
    return -1;
}

static int resolve_expr_to_label_sym(const AsmContext *ctx, const Stmt *st, const Expr *e) {
    if (!e) return -1;
    if (e->kind == EXPR_PRIV_SYM) {
        int sid = e->priv_sym_idx;
        if (sid >= 0 && (size_t)sid < ctx->sym_len && ctx->syms[sid].kind == SYM_PRIVATE_LABEL) {
            return sid;
        }
        return -1;
    }
    if (e->kind == EXPR_SYM) {
        int sid = find_ordinary_sym_ro(ctx, st->module_idx, e->sym_name);
        if (sid >= 0 && ctx->syms[sid].kind == SYM_LABEL) return sid;
        return -1;
    }
    if (e->kind == EXPR_LOCAL) {
        int sid = find_local_sym_ro(ctx, st->scope_label_idx, e->sym_name);
        if (sid >= 0 && ctx->syms[sid].kind == SYM_LOCAL_LABEL) return sid;
        return -1;
    }
    if (e->kind == EXPR_QUAL) {
        int mid = find_mod_ro(ctx, e->mod_name);
        if (mid < 0) return -1;
        int sid = find_ordinary_sym_ro(ctx, mid, e->sym_name);
        if (sid >= 0 && ctx->syms[sid].kind == SYM_LABEL) return sid;
        return -1;
    }
    return -1;
}

static void format_target_expr(const Expr *e, char *buf, size_t cap) {
    if (!e) {
        snprintf(buf, cap, "<target>");
        return;
    }
    if (e->kind == EXPR_SYM || e->kind == EXPR_LOCAL) {
        snprintf(buf, cap, "%s", e->sym_name ? e->sym_name : "<label>");
    } else if (e->kind == EXPR_QUAL) {
        snprintf(buf, cap, "%s.%s",
                 e->mod_name ? e->mod_name : "?",
                 e->sym_name ? e->sym_name : "?");
    } else if (e->kind == EXPR_PRIV_SYM) {
        snprintf(buf, cap, ".L%d", e->priv_sym_idx);
    } else {
        snprintf(buf, cap, "<target>");
    }
}

/* ==== Per-Instruction Flag & GPR Effect Models ==== */

enum {
    XF_CF  = 1u << 0,
    XF_PF  = 1u << 1,
    XF_AF  = 1u << 2,
    XF_ZF  = 1u << 3,
    XF_SF  = 1u << 4,
    XF_OF  = 1u << 5,
    XF_ALL = 0x3Fu,
};

enum {
    AF_N   = 1u << 0,
    AF_Z   = 1u << 1,
    AF_C   = 1u << 2,
    AF_V   = 1u << 3,
    AF_ALL = 0x0Fu,
};

static const uint32_t XREG_ALL = 0x0000FFFFu; /* rax..r15 */
static const uint32_t AREG_ALL = 0xFFFFFFFFu; /* x0..x30 + sp(bit 31) */

typedef struct {
    uint32_t read_flags;
    uint32_t write_def;
    uint32_t write_undef;
    uint32_t reg_read;       /* physical GP registers read */
    uint32_t reg_write_full; /* physical GP registers fully overwritten (killed) */
    bool escapes;            /* unknown call, return, syscall, indirect branch, or unmodeled */
    bool is_uncond_branch;
    bool is_cond_branch;
    bool is_call;
    bool is_ret;
    bool is_mem_load;
    bool is_mem_store;
    const Expr *branch_target;
} InsnEffect;

static uint32_t x86_reg_bit(X86Reg r) {
    if (r.cls == X86_REG_GP64 || r.cls == X86_REG_GP32 ||
        r.cls == X86_REG_GP16 || r.cls == X86_REG_GP8) {
        return (r.num >= 0 && r.num < 16) ? (1u << r.num) : 0u;
    }
    if (r.cls == X86_REG_GP8H) {
        /* ah=4->rax(0), ch=5->rcx(1), dh=6->rdx(2), bh=7->rbx(3) */
        return (r.num >= 4 && r.num < 8) ? (1u << (r.num - 4)) : 0u;
    }
    return 0u;
}

static bool x86_is_full_write(X86Reg r) {
    /* In 64-bit mode, writing GP64 or GP32 writes all 64 bits (zero-extending GP32) */
    return r.cls == X86_REG_GP64 || r.cls == X86_REG_GP32;
}

static uint32_t x86_op_read_regs(const X86Operand *op) {
    if (op->kind == X86_OP_REG) return x86_reg_bit(op->reg);
    if (op->kind == X86_OP_MEM) {
        return x86_reg_bit(op->base) | x86_reg_bit(op->index);
    }
    return 0u;
}

static uint32_t x86_cc_read_flags(const char *cc) {
    if (strcmp(cc, "z") == 0 || strcmp(cc, "e") == 0 ||
        strcmp(cc, "nz") == 0 || strcmp(cc, "ne") == 0) return XF_ZF;
    if (strcmp(cc, "c") == 0 || strcmp(cc, "b") == 0 || strcmp(cc, "nae") == 0 ||
        strcmp(cc, "nc") == 0 || strcmp(cc, "ae") == 0 || strcmp(cc, "nb") == 0) return XF_CF;
    if (strcmp(cc, "s") == 0 || strcmp(cc, "ns") == 0) return XF_SF;
    if (strcmp(cc, "o") == 0 || strcmp(cc, "no") == 0) return XF_OF;
    if (strcmp(cc, "p") == 0 || strcmp(cc, "pe") == 0 ||
        strcmp(cc, "np") == 0 || strcmp(cc, "po") == 0) return XF_PF;
    if (strcmp(cc, "be") == 0 || strcmp(cc, "na") == 0 ||
        strcmp(cc, "a") == 0 || strcmp(cc, "nbe") == 0) return XF_CF | XF_ZF;
    if (strcmp(cc, "l") == 0 || strcmp(cc, "nge") == 0 ||
        strcmp(cc, "ge") == 0 || strcmp(cc, "nl") == 0) return XF_SF | XF_OF;
    if (strcmp(cc, "le") == 0 || strcmp(cc, "ng") == 0 ||
        strcmp(cc, "g") == 0 || strcmp(cc, "nle") == 0) return XF_ZF | XF_SF | XF_OF;
    return 0;
}

static bool is_x86_cc_name(const char *cc) {
    return x86_cc_read_flags(cc) != 0;
}

static InsnEffect analyze_x86_effect(const X86Insn *ins) {
    InsnEffect ef;
    memset(&ef, 0, sizeof(ef));
    if (!ins || !ins->mnemonic) {
        ef.escapes = true;
        ef.read_flags = XF_ALL;
        ef.reg_read = XREG_ALL;
        return ef;
    }
    const char *m = ins->mnemonic;

    if (strcmp(m, "ret") == 0) {
        ef.escapes = true;
        ef.is_ret = true;
        ef.read_flags = XF_ALL;
        ef.reg_read = XREG_ALL;
        return ef;
    }
    if (strcmp(m, "call") == 0) {
        ef.escapes = true;
        ef.is_call = true;
        ef.read_flags = XF_ALL;
        ef.reg_read = XREG_ALL;
        if (ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM) {
            ef.branch_target = ins->ops[0].imm;
        }
        return ef;
    }

    /* Unconditional direct jump */
    if (strcmp(m, "jmp") == 0) {
        if (ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM) {
            ef.is_uncond_branch = true;
            ef.branch_target = ins->ops[0].imm;
            return ef;
        }
        ef.escapes = true;
        ef.read_flags = XF_ALL;
        ef.reg_read = XREG_ALL;
        return ef;
    }

    /* Conditional direct jump jcc */
    if (m[0] == 'j' && is_x86_cc_name(m + 1) && ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM) {
        ef.is_cond_branch = true;
        ef.branch_target = ins->ops[0].imm;
        ef.read_flags = x86_cc_read_flags(m + 1);
        return ef;
    }

    /* setcc / cmovcc */
    if (strncmp(m, "set", 3) == 0 && is_x86_cc_name(m + 3)) {
        ef.read_flags = x86_cc_read_flags(m + 3);
        if (ins->op_count == 1) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]);
            if (ins->ops[0].kind == X86_OP_MEM) ef.is_mem_store = true;
        }
        return ef;
    }
    if (strncmp(m, "cmov", 4) == 0 && is_x86_cc_name(m + 4)) {
        ef.read_flags = x86_cc_read_flags(m + 4);
        if (ins->op_count == 2) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]) | x86_op_read_regs(&ins->ops[1]);
            if (ins->ops[1].kind == X86_OP_MEM) ef.is_mem_load = true;
        }
        return ef;
    }

    /* Moves / loads / stores / lea */
    if (strcmp(m, "mov") == 0 || strcmp(m, "movzx") == 0 ||
        strcmp(m, "movsx") == 0 || strcmp(m, "movsxd") == 0 ||
        strcmp(m, "lea") == 0) {
        if (ins->op_count == 2) {
            ef.reg_read = x86_op_read_regs(&ins->ops[1]);
            if (ins->ops[1].kind == X86_OP_MEM && strcmp(m, "lea") != 0) ef.is_mem_load = true;
            if (ins->ops[0].kind == X86_OP_MEM) {
                ef.reg_read |= x86_op_read_regs(&ins->ops[0]);
                ef.is_mem_store = true;
            } else if (ins->ops[0].kind == X86_OP_REG) {
                if (x86_is_full_write(ins->ops[0].reg)) {
                    ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
                } else {
                    ef.reg_read |= x86_reg_bit(ins->ops[0].reg);
                }
            }
        }
        return ef;
    }

    if (strcmp(m, "push") == 0) {
        ef.reg_read = (1u << 4); /* rsp */
        if (ins->op_count == 1) ef.reg_read |= x86_op_read_regs(&ins->ops[0]);
        ef.is_mem_store = true;
        return ef;
    }
    if (strcmp(m, "pop") == 0) {
        ef.reg_read = (1u << 4);
        ef.is_mem_load = true;
        if (ins->op_count == 1 && ins->ops[0].kind == X86_OP_REG && x86_is_full_write(ins->ops[0].reg)) {
            ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
        } else if (ins->op_count == 1) {
            ef.reg_read |= x86_op_read_regs(&ins->ops[0]);
        }
        return ef;
    }

    if (strcmp(m, "nop") == 0) return ef;

    if (strcmp(m, "not") == 0 || strcmp(m, "bswap") == 0) {
        if (ins->op_count == 1) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]);
            if (ins->ops[0].kind == X86_OP_REG && x86_is_full_write(ins->ops[0].reg)) {
                ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
            }
        }
        return ef;
    }

    if (strcmp(m, "xchg") == 0) {
        if (ins->op_count == 2) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]) | x86_op_read_regs(&ins->ops[1]);
        }
        return ef;
    }

    if (strcmp(m, "cmp") == 0 || strcmp(m, "test") == 0) {
        if (ins->op_count == 2) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]) | x86_op_read_regs(&ins->ops[1]);
            if (ins->ops[0].kind == X86_OP_MEM || ins->ops[1].kind == X86_OP_MEM) ef.is_mem_load = true;
        }
        if (strcmp(m, "cmp") == 0) {
            ef.write_def = XF_ALL;
        } else {
            ef.write_def = XF_CF | XF_PF | XF_ZF | XF_SF | XF_OF;
            ef.write_undef = XF_AF;
        }
        return ef;
    }

    /* Binary read-modify-write ALU */
    if (strcmp(m, "add") == 0 || strcmp(m, "sub") == 0 ||
        strcmp(m, "adc") == 0 || strcmp(m, "sbb") == 0 ||
        strcmp(m, "and") == 0 || strcmp(m, "or") == 0 || strcmp(m, "xor") == 0) {
        bool is_xor_self = (strcmp(m, "xor") == 0 && ins->op_count == 2 &&
                            ins->ops[0].kind == X86_OP_REG && ins->ops[1].kind == X86_OP_REG &&
                            ins->ops[0].reg.cls == ins->ops[1].reg.cls &&
                            ins->ops[0].reg.num == ins->ops[1].reg.num &&
                            x86_is_full_write(ins->ops[0].reg));
        if (ins->op_count == 2) {
            if (!is_xor_self) {
                ef.reg_read = x86_op_read_regs(&ins->ops[0]) | x86_op_read_regs(&ins->ops[1]);
            }
            if (ins->ops[0].kind == X86_OP_MEM) {
                ef.is_mem_load = true;
                ef.is_mem_store = true;
            } else if (ins->ops[1].kind == X86_OP_MEM) {
                ef.is_mem_load = true;
            }
            if (ins->ops[0].kind == X86_OP_REG && x86_is_full_write(ins->ops[0].reg)) {
                ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
            }
        }
        if (strcmp(m, "adc") == 0 || strcmp(m, "sbb") == 0) ef.read_flags = XF_CF;
        if (strcmp(m, "and") == 0 || strcmp(m, "or") == 0 || strcmp(m, "xor") == 0) {
            ef.write_def = XF_CF | XF_PF | XF_ZF | XF_SF | XF_OF;
            ef.write_undef = XF_AF;
        } else {
            ef.write_def = XF_ALL;
        }
        return ef;
    }

    if (strcmp(m, "inc") == 0 || strcmp(m, "dec") == 0 || strcmp(m, "neg") == 0) {
        if (ins->op_count == 1) {
            ef.reg_read = x86_op_read_regs(&ins->ops[0]);
            if (ins->ops[0].kind == X86_OP_REG && x86_is_full_write(ins->ops[0].reg)) {
                ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
            }
        }
        ef.write_def = (strcmp(m, "neg") == 0) ? XF_ALL : (XF_PF | XF_AF | XF_ZF | XF_SF | XF_OF);
        return ef;
    }

    if (strcmp(m, "clc") == 0 || strcmp(m, "stc") == 0) {
        ef.write_def = XF_CF;
        return ef;
    }
    if (strcmp(m, "cmc") == 0) {
        ef.read_flags = XF_CF;
        ef.write_def = XF_CF;
        return ef;
    }

    if ((strcmp(m, "shl") == 0 || strcmp(m, "sal") == 0 ||
         strcmp(m, "shr") == 0 || strcmp(m, "sar") == 0) &&
        ins->op_count == 2 && ins->ops[1].kind == X86_OP_IMM &&
        ins->ops[1].imm && ins->ops[1].imm->kind == EXPR_INT) {
        ef.reg_read = x86_op_read_regs(&ins->ops[0]);
        if (ins->ops[0].kind == X86_OP_REG && x86_is_full_write(ins->ops[0].reg)) {
            ef.reg_write_full = x86_reg_bit(ins->ops[0].reg);
        }
        uint64_t k = i128_to_u64(ins->ops[1].imm->int_val) & 63u;
        if (k != 0) {
            ef.write_def = XF_CF | XF_PF | XF_ZF | XF_SF;
            ef.write_undef = XF_AF | XF_OF;
        }
        return ef;
    }

    /* Anything else (syscall, int, hlt, unmodeled): conservatively escapes */
    ef.escapes = true;
    ef.read_flags = XF_ALL;
    ef.reg_read = XREG_ALL;
    return ef;
}

static uint32_t a64_reg_bit(A64Reg r) {
    if (r.cls == A64_REG_SP || r.cls == A64_REG_WSP) return 1u << 31;
    if ((r.cls == A64_REG_X || r.cls == A64_REG_W) && r.num <= 30) return 1u << r.num;
    return 0u; /* xzr / wzr */
}

static uint32_t a64_op_read_regs(const A64Operand *op) {
    if (op->kind == A64_OP_REG) return a64_reg_bit(op->reg);
    if (op->kind == A64_OP_MEM) {
        uint32_t m = a64_reg_bit(op->base);
        if (op->mem_mode == A64_MEM_REG) m |= a64_reg_bit(op->index);
        return m;
    }
    return 0u;
}

static uint32_t a64_cond_read_flags(int cond) {
    switch (cond) {
    case 0: case 1:   return AF_Z;                 /* eq, ne */
    case 2: case 3:   return AF_C;                 /* cs/hs, cc/lo */
    case 4: case 5:   return AF_N;                 /* mi, pl */
    case 6: case 7:   return AF_V;                 /* vs, vc */
    case 8: case 9:   return AF_C | AF_Z;          /* hi, ls */
    case 10: case 11: return AF_N | AF_V;          /* ge, lt */
    case 12: case 13: return AF_Z | AF_N | AF_V;   /* gt, le */
    case 14: case 15: return 0;                    /* al, nv */
    default:          return AF_ALL;
    }
}

static InsnEffect analyze_a64_effect(const A64Insn *ins) {
    InsnEffect ef;
    memset(&ef, 0, sizeof(ef));
    if (!ins || !ins->mnemonic) {
        ef.escapes = true;
        ef.read_flags = AF_ALL;
        ef.reg_read = AREG_ALL;
        return ef;
    }
    const char *m = ins->mnemonic;

    if (strcmp(m, "ret") == 0) {
        ef.escapes = true;
        ef.is_ret = true;
        ef.read_flags = AF_ALL;
        ef.reg_read = AREG_ALL;
        return ef;
    }
    if (strcmp(m, "bl") == 0) {
        ef.escapes = true;
        ef.is_call = true;
        ef.read_flags = AF_ALL;
        ef.reg_read = AREG_ALL;
        if (ins->op_count == 1 && ins->ops[0].kind == A64_OP_IMM) {
            ef.branch_target = ins->ops[0].imm;
        }
        return ef;
    }

    if (strcmp(m, "b") == 0 && ins->op_count == 1 && ins->ops[0].kind == A64_OP_IMM) {
        ef.is_uncond_branch = true;
        ef.branch_target = ins->ops[0].imm;
        return ef;
    }
    if (strncmp(m, "b.", 2) == 0 && ins->op_count == 1 && ins->ops[0].kind == A64_OP_IMM) {
        int cc = a64_parse_cond(m + 2);
        if (cc >= 0) {
            ef.is_cond_branch = true;
            ef.branch_target = ins->ops[0].imm;
            ef.read_flags = a64_cond_read_flags(cc);
            return ef;
        }
    }
    if ((strcmp(m, "cbz") == 0 || strcmp(m, "cbnz") == 0) &&
        ins->op_count == 2 && ins->ops[1].kind == A64_OP_IMM) {
        ef.is_cond_branch = true;
        ef.branch_target = ins->ops[1].imm;
        ef.reg_read = a64_op_read_regs(&ins->ops[0]);
        return ef;
    }
    if ((strcmp(m, "tbz") == 0 || strcmp(m, "tbnz") == 0) &&
        ins->op_count == 3 && ins->ops[2].kind == A64_OP_IMM) {
        ef.is_cond_branch = true;
        ef.branch_target = ins->ops[2].imm;
        ef.reg_read = a64_op_read_regs(&ins->ops[0]);
        return ef;
    }

    /* Compare / test (no destination register written) */
    if (strcmp(m, "cmp") == 0 || strcmp(m, "cmn") == 0 || strcmp(m, "tst") == 0) {
        for (int k = 0; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        ef.write_def = AF_ALL;
        return ef;
    }
    if (strcmp(m, "ccmp") == 0 || strcmp(m, "ccmn") == 0) {
        int last = ins->op_count - 1;
        if (last >= 0 && ins->ops[last].kind == A64_OP_COND) {
            for (int k = 0; k < last; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
            ef.read_flags = a64_cond_read_flags(ins->ops[last].cond);
            ef.write_def = AF_ALL;
            return ef;
        }
    }

    /* Flag-setting ALU with Rd = op0 */
    if (strcmp(m, "adds") == 0 || strcmp(m, "subs") == 0 ||
        strcmp(m, "ands") == 0 || strcmp(m, "bics") == 0 ||
        strcmp(m, "negs") == 0 ||
        strcmp(m, "adcs") == 0 || strcmp(m, "sbcs") == 0 || strcmp(m, "ngcs") == 0) {
        if (ins->op_count >= 1) ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
        for (int k = 1; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        if (strcmp(m, "adcs") == 0 || strcmp(m, "sbcs") == 0 || strcmp(m, "ngcs") == 0) {
            ef.read_flags = AF_C;
        }
        ef.write_def = AF_ALL;
        return ef;
    }

    if (strcmp(m, "adc") == 0 || strcmp(m, "sbc") == 0 || strcmp(m, "ngc") == 0) {
        if (ins->op_count >= 1) ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
        for (int k = 1; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        ef.read_flags = AF_C;
        return ef;
    }

    /* Conditional select / set */
    if (strcmp(m, "csel") == 0 || strcmp(m, "csinc") == 0 ||
        strcmp(m, "csinv") == 0 || strcmp(m, "csneg") == 0 ||
        strcmp(m, "cset") == 0 || strcmp(m, "csetm") == 0 ||
        strcmp(m, "cinc") == 0 || strcmp(m, "cinv") == 0 ||
        strcmp(m, "cneg") == 0) {
        int last = ins->op_count - 1;
        if (last >= 0 && ins->ops[last].kind == A64_OP_COND) {
            ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
            for (int k = 1; k < last; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
            ef.read_flags = a64_cond_read_flags(ins->ops[last].cond);
            return ef;
        }
    }

    /* movk reads and preserves other 48 bits of Rd */
    if (strcmp(m, "movk") == 0) {
        if (ins->op_count >= 1) ef.reg_read = a64_op_read_regs(&ins->ops[0]);
        return ef;
    }

    /* Pure flag-preserving ALU / mov / shift / mul / div / bitops with Rd = op0 */
    if (strcmp(m, "add") == 0 || strcmp(m, "sub") == 0 ||
        strcmp(m, "and") == 0 || strcmp(m, "orr") == 0 || strcmp(m, "eor") == 0 ||
        strcmp(m, "bic") == 0 || strcmp(m, "orn") == 0 || strcmp(m, "eon") == 0 ||
        strcmp(m, "mvn") == 0 || strcmp(m, "neg") == 0 ||
        strcmp(m, "mov") == 0 || strcmp(m, "movz") == 0 || strcmp(m, "movn") == 0 ||
        strcmp(m, "adr") == 0 || strcmp(m, "adrp") == 0 ||
        strcmp(m, "lsl") == 0 || strcmp(m, "lsr") == 0 ||
        strcmp(m, "asr") == 0 || strcmp(m, "ror") == 0 ||
        strcmp(m, "mul") == 0 || strcmp(m, "mneg") == 0 ||
        strcmp(m, "madd") == 0 || strcmp(m, "msub") == 0 ||
        strcmp(m, "udiv") == 0 || strcmp(m, "sdiv") == 0 ||
        strcmp(m, "rbit") == 0 || strcmp(m, "rev") == 0 ||
        strcmp(m, "rev16") == 0 || strcmp(m, "rev32") == 0 ||
        strcmp(m, "clz") == 0 || strcmp(m, "cls") == 0 ||
        strcmp(m, "sxtb") == 0 || strcmp(m, "sxth") == 0 || strcmp(m, "sxtw") == 0 ||
        strcmp(m, "uxtb") == 0 || strcmp(m, "uxth") == 0) {
        if (ins->op_count >= 1) ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
        for (int k = 1; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        return ef;
    }

    /* Loads */
    if (strcmp(m, "ldr") == 0 || strcmp(m, "ldrb") == 0 || strcmp(m, "ldrh") == 0 ||
        strcmp(m, "ldrsb") == 0 || strcmp(m, "ldrsh") == 0 || strcmp(m, "ldrsw") == 0 ||
        strcmp(m, "ldur") == 0) {
        ef.is_mem_load = true;
        if (ins->op_count >= 2) {
            ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
            ef.reg_read = a64_op_read_regs(&ins->ops[1]);
        }
        return ef;
    }
    if (strcmp(m, "ldp") == 0) {
        ef.is_mem_load = true;
        if (ins->op_count >= 3) {
            ef.reg_write_full = a64_op_read_regs(&ins->ops[0]) | a64_op_read_regs(&ins->ops[1]);
            ef.reg_read = a64_op_read_regs(&ins->ops[2]);
        }
        return ef;
    }

    /* Stores */
    if (strcmp(m, "str") == 0 || strcmp(m, "strb") == 0 || strcmp(m, "strh") == 0 ||
        strcmp(m, "stur") == 0) {
        ef.is_mem_store = true;
        for (int k = 0; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        return ef;
    }
    if (strcmp(m, "stp") == 0) {
        ef.is_mem_store = true;
        for (int k = 0; k < ins->op_count; k++) ef.reg_read |= a64_op_read_regs(&ins->ops[k]);
        return ef;
    }

    if (strcmp(m, "nop") == 0) return ef;

    if (strcmp(m, "mrs") == 0 && ins->op_count == 2 &&
        ins->ops[1].kind == A64_OP_REG && ins->ops[1].reg.cls == A64_REG_SYS) {
        ef.reg_write_full = a64_op_read_regs(&ins->ops[0]);
        if (ins->ops[1].reg.num == 0xDA10u) ef.read_flags = AF_ALL;
        return ef;
    }
    if (strcmp(m, "msr") == 0 && ins->op_count == 2 &&
        ins->ops[0].kind == A64_OP_REG && ins->ops[0].reg.cls == A64_REG_SYS) {
        ef.reg_read = a64_op_read_regs(&ins->ops[1]);
        if (ins->ops[0].reg.num == 0xDA10u) ef.write_def = AF_ALL;
        return ef;
    }

    /* blr, br, svc, eret, brk, hlt, atomics, barriers, unmodeled: escape */
    ef.escapes = true;
    ef.read_flags = AF_ALL;
    ef.reg_read = AREG_ALL;
    return ef;
}

/* ==== CFG, Flag Liveness & GPR Liveness ==== */

typedef struct {
    size_t n;
    uint32_t all_flags;
    uint32_t all_regs;
    int *sym_to_stmt;       /* [ctx->sym_len] -> stmt_idx or -1 */
    InsnEffect *effects;    /* [n] */
    int *succ0;             /* [n] -> primary successor stmt_idx or -1 */
    int *succ1;             /* [n] -> branch target stmt_idx or -1 */
    int *in_branches;       /* [n] -> count of direct branches targeting stmt i */
    uint32_t *live_in;      /* [n] flags live in */
    uint32_t *live_out;     /* [n] flags live out */
    uint32_t *reg_live_in;  /* [n] GPRs live in */
    uint32_t *reg_live_out; /* [n] GPRs live out */
    bool converged;
} CfgInfo;

static void cfg_free(CfgInfo *cfg) {
    free(cfg->sym_to_stmt);
    free(cfg->effects);
    free(cfg->succ0);
    free(cfg->succ1);
    free(cfg->in_branches);
    free(cfg->live_in);
    free(cfg->live_out);
    free(cfg->reg_live_in);
    free(cfg->reg_live_out);
    memset(cfg, 0, sizeof(*cfg));
}

static void cfg_build(const AsmContext *ctx, CfgInfo *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    size_t n = ctx->stmt_len;
    cfg->n = n;
    cfg->all_flags = (ctx->arch == ARCH_X86) ? XF_ALL : AF_ALL;
    cfg->all_regs = (ctx->arch == ARCH_X86) ? XREG_ALL : AREG_ALL;

    cfg->sym_to_stmt = xmalloc((ctx->sym_len ? ctx->sym_len : 1) * sizeof(int));
    for (size_t i = 0; i < ctx->sym_len; i++) cfg->sym_to_stmt[i] = -1;
    for (size_t i = 0; i < n; i++) {
        if (ctx->stmts[i].kind == STMT_LABEL) {
            int sid = ctx->stmts[i].sym_idx;
            if (sid >= 0 && (size_t)sid < ctx->sym_len) {
                cfg->sym_to_stmt[sid] = (int)i;
            }
        }
    }

    size_t alloc_n = n ? n : 1;
    cfg->effects = xcalloc(alloc_n, sizeof(InsnEffect));
    cfg->succ0 = xmalloc(alloc_n * sizeof(int));
    cfg->succ1 = xmalloc(alloc_n * sizeof(int));
    cfg->in_branches = xcalloc(alloc_n, sizeof(int));
    cfg->live_in = xcalloc(alloc_n, sizeof(uint32_t));
    cfg->live_out = xcalloc(alloc_n, sizeof(uint32_t));
    cfg->reg_live_in = xcalloc(alloc_n, sizeof(uint32_t));
    cfg->reg_live_out = xcalloc(alloc_n, sizeof(uint32_t));

    for (size_t i = 0; i < n; i++) {
        cfg->succ0[i] = -1;
        cfg->succ1[i] = -1;

        const Stmt *st = &ctx->stmts[i];
        if (st->kind == STMT_LABEL || st->kind == STMT_CONST_ANCHOR) {
            if (i + 1 < n) cfg->succ0[i] = (int)(i + 1);
            continue;
        }
        if (st->kind != STMT_INSN) {
            cfg->effects[i].escapes = true;
            cfg->effects[i].read_flags = cfg->all_flags;
            cfg->effects[i].reg_read = cfg->all_regs;
            continue;
        }

        InsnEffect ef = (ctx->arch == ARCH_X86)
                            ? analyze_x86_effect((const X86Insn *)st->insn_data)
                            : analyze_a64_effect((const A64Insn *)st->insn_data);
        cfg->effects[i] = ef;

        if (ef.escapes) continue;

        if (ef.is_uncond_branch) {
            int sid = resolve_expr_to_label_sym(ctx, st, ef.branch_target);
            int tgt = (sid >= 0) ? cfg->sym_to_stmt[sid] : -1;
            if (tgt >= 0) {
                cfg->succ0[i] = tgt;
                cfg->in_branches[tgt]++;
            } else {
                cfg->effects[i].escapes = true;
                cfg->effects[i].read_flags = cfg->all_flags;
                cfg->effects[i].reg_read = cfg->all_regs;
            }
        } else if (ef.is_cond_branch) {
            if (i + 1 < n) cfg->succ0[i] = (int)(i + 1);
            int sid = resolve_expr_to_label_sym(ctx, st, ef.branch_target);
            int tgt = (sid >= 0) ? cfg->sym_to_stmt[sid] : -1;
            if (tgt >= 0) {
                cfg->succ1[i] = tgt;
                cfg->in_branches[tgt]++;
            } else {
                cfg->effects[i].escapes = true;
                cfg->effects[i].read_flags = cfg->all_flags;
                cfg->effects[i].reg_read = cfg->all_regs;
            }
        } else {
            if (i + 1 < n) cfg->succ0[i] = (int)(i + 1);
        }
    }

    /* Backward fixed-point flag + GPR liveness */
    bool changed = true;
    int iter = 0;
    while (changed && iter < 128) {
        changed = false;
        iter++;
        for (size_t ri = n; ri > 0; ri--) {
            size_t i = ri - 1;
            const Stmt *st = &ctx->stmts[i];
            uint32_t out_f = 0, in_f = 0;
            uint32_t out_r = 0, in_r = 0;

            if (st->kind == STMT_LABEL || st->kind == STMT_CONST_ANCHOR) {
                out_f = (cfg->succ0[i] >= 0) ? cfg->live_in[cfg->succ0[i]] : cfg->all_flags;
                out_r = (cfg->succ0[i] >= 0) ? cfg->reg_live_in[cfg->succ0[i]] : cfg->all_regs;
                in_f = out_f;
                in_r = out_r;
            } else if (st->kind != STMT_INSN || cfg->effects[i].escapes) {
                out_f = cfg->all_flags;
                in_f = cfg->all_flags;
                out_r = cfg->all_regs;
                in_r = cfg->all_regs;
            } else {
                const InsnEffect *ef = &cfg->effects[i];
                if (ef->is_uncond_branch) {
                    out_f = (cfg->succ0[i] >= 0) ? cfg->live_in[cfg->succ0[i]] : cfg->all_flags;
                    out_r = (cfg->succ0[i] >= 0) ? cfg->reg_live_in[cfg->succ0[i]] : cfg->all_regs;
                } else if (ef->is_cond_branch) {
                    uint32_t f0 = (cfg->succ0[i] >= 0) ? cfg->live_in[cfg->succ0[i]] : cfg->all_flags;
                    uint32_t f1 = (cfg->succ1[i] >= 0) ? cfg->live_in[cfg->succ1[i]] : cfg->all_flags;
                    out_f = f0 | f1;
                    uint32_t r0 = (cfg->succ0[i] >= 0) ? cfg->reg_live_in[cfg->succ0[i]] : cfg->all_regs;
                    uint32_t r1 = (cfg->succ1[i] >= 0) ? cfg->reg_live_in[cfg->succ1[i]] : cfg->all_regs;
                    out_r = r0 | r1;
                } else {
                    out_f = (cfg->succ0[i] >= 0) ? cfg->live_in[cfg->succ0[i]] : cfg->all_flags;
                    out_r = (cfg->succ0[i] >= 0) ? cfg->reg_live_in[cfg->succ0[i]] : cfg->all_regs;
                }
                uint32_t kill_f = ef->write_def | ef->write_undef;
                in_f = ef->read_flags | (out_f & ~kill_f);
                in_r = ef->reg_read | (out_r & ~ef->reg_write_full);
            }

            if (out_f != cfg->live_out[i] || in_f != cfg->live_in[i] ||
                out_r != cfg->reg_live_out[i] || in_r != cfg->reg_live_in[i]) {
                cfg->live_out[i] = out_f;
                cfg->live_in[i] = in_f;
                cfg->reg_live_out[i] = out_r;
                cfg->reg_live_in[i] = in_r;
                changed = true;
            }
        }
    }

    cfg->converged = !changed;
    if (!cfg->converged) {
        for (size_t i = 0; i < n; i++) {
            cfg->live_in[i] = cfg->all_flags;
            cfg->live_out[i] = cfg->all_flags;
            cfg->reg_live_in[i] = cfg->all_regs;
            cfg->reg_live_out[i] = cfg->all_regs;
        }
    }
}

static int find_single_entry_prev_insn(const AsmContext *ctx, const CfgInfo *cfg, size_t idx) {
    if (idx == 0) return -1;
    if (cfg->in_branches[idx] > 0) return -1;
    for (size_t i = idx; i > 0; i--) {
        size_t p = i - 1;
        const Stmt *st = &ctx->stmts[p];
        if (st->kind == STMT_CONST_ANCHOR) {
            if (cfg->in_branches[p] > 0) return -1;
            continue;
        }
        if (st->kind == STMT_LABEL) {
            int sid = st->sym_idx;
            if (sid < 0 || (size_t)sid >= ctx->sym_len) return -1;
            if (ctx->syms[sid].kind != SYM_PRIVATE_LABEL) return -1;
            if (cfg->in_branches[p] > 0) return -1;
            continue;
        }
        if (st->kind == STMT_INSN) {
            if (cfg->effects[p].is_uncond_branch || cfg->effects[p].escapes) return -1;
            return (int)p;
        }
        return -1;
    }
    return -1;
}

static int next_insn_idx(const AsmContext *ctx, size_t start) {
    for (size_t i = start; i < ctx->stmt_len; i++) {
        if (ctx->stmts[i].kind == STMT_LABEL || ctx->stmts[i].kind == STMT_CONST_ANCHOR) continue;
        if (ctx->stmts[i].kind == STMT_INSN) return (int)i;
        return -1;
    }
    return -1;
}

/* ==== Disposable Layout Simulator ==== */

typedef struct {
    size_t idx0;
    uint64_t size0;
    size_t idx1;
    uint64_t size1;
    size_t zero_from; /* optional inclusive range to set to 0 */
    size_t zero_to;
} LayoutOverride;

static LayoutOverride ov_one(size_t idx, uint64_t sz) {
    return (LayoutOverride){ idx, sz, (size_t)-1, 0, (size_t)-1, 0 };
}

static LayoutOverride ov_two(size_t i0, uint64_t s0, size_t i1, uint64_t s1) {
    return (LayoutOverride){ i0, s0, i1, s1, (size_t)-1, 0 };
}

static bool simulate_disposable_layout(const AsmContext *ctx, const LayoutOverride *ov,
                                       uint64_t *out_offsets, uint64_t *out_total) {
    uint64_t cur = 0;
    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (out_offsets) out_offsets[i] = cur;
        uint64_t sz = st->size;
        if (st->kind == STMT_ALIGN) {
            uint64_t addr = ctx->org + cur;
            uint64_t rem = addr & (st->layout_arg - 1);
            sz = rem ? (st->layout_arg - rem) : 0;
        } else if (st->kind == STMT_PADTO) {
            if (cur > st->layout_arg) return false;
            sz = st->layout_arg - cur;
        } else if (ov) {
            if (i == ov->idx0) sz = ov->size0;
            else if (i == ov->idx1) sz = ov->size1;
            else if (ov->zero_from != (size_t)-1 && i >= ov->zero_from && i <= ov->zero_to &&
                     st->kind == STMT_INSN) {
                sz = 0;
            }
        }
        cur += sz;
    }
    if (out_total) *out_total = cur;
    return true;
}

static void format_cost_scope(StrBuf *cs, int64_t insns_saved, int64_t local_saved,
                              uint64_t orig_sz, uint64_t cand_sz, int64_t img_saved) {
    if (insns_saved > 0) {
        strbuf_printf(cs, "local: -%lld %s, -%lld %s (%llu -> %llu); ",
                      (long long)insns_saved, insns_saved == 1 ? "instruction" : "instructions",
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes",
                      (unsigned long long)orig_sz, (unsigned long long)cand_sz);
    } else {
        strbuf_printf(cs, "local: -%lld %s (%llu -> %llu); ",
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes",
                      (unsigned long long)orig_sz, (unsigned long long)cand_sz);
    }
    if (img_saved == 0) {
        strbuf_append(cs, "image: 0 bytes (absorbed by alignment or padding)");
    } else {
        strbuf_printf(cs, "image: -%lld %s",
                      (long long)img_saved, img_saved == 1 ? "byte" : "bytes");
    }
}

/* Private encoder measurement helpers */
static bool measure_x86_private(const AsmContext *ctx, const Stmt *ref_st,
                                const X86Insn *cand, uint64_t sim_offset,
                                bool relaxed_wide, uint64_t *out_len) {
    ByteBuf priv_buf;
    bytebuf_init(&priv_buf);
    uint64_t sz = 0;
    bool needs_widen = false;
    AsmContext priv_ctx;
    asm_init(&priv_ctx, ARCH_X86);
    priv_ctx.org = ctx->org;
    Stmt tmp_st = *ref_st;
    tmp_st.offset = sim_offset;
    bool ok = x86_encode_insn(&priv_ctx, &tmp_st, cand, relaxed_wide, false,
                              &priv_buf, &sz, &needs_widen);
    if (!ok && needs_widen && !relaxed_wide) {
        bytebuf_clear(&priv_buf);
        ok = x86_encode_insn(&priv_ctx, &tmp_st, cand, true, false,
                             &priv_buf, &sz, &needs_widen);
    }
    uint64_t len = priv_buf.len;
    if (out_len) *out_len = len;
    bytebuf_free(&priv_buf);
    asm_free(&priv_ctx);
    return ok && len > 0;
}

static bool measure_a64_private(const AsmContext *ctx, const Stmt *ref_st,
                                const A64Insn *cand, uint64_t sim_offset,
                                uint64_t *out_len) {
    ByteBuf priv_buf;
    bytebuf_init(&priv_buf);
    AsmContext priv_ctx;
    asm_init(&priv_ctx, ARCH_AARCH64);
    priv_ctx.org = ctx->org;
    Stmt tmp_st = *ref_st;
    tmp_st.offset = sim_offset;
    bool ok = a64_encode_insn(&priv_ctx, &tmp_st, cand, false, &priv_buf);
    uint64_t len = priv_buf.len;
    if (out_len) *out_len = len;
    bytebuf_free(&priv_buf);
    asm_free(&priv_ctx);
    return ok && len > 0;
}

/* Helper to evaluate a pure non-relocated integer Expr */
static bool eval_pure_int(const AsmContext *ctx, const Stmt *st, const Expr *e, I128 *out_val) {
    if (!e) return false;
    EvalResult ev;
    bool had_unres = false;
    AsmContext *mctx = (AsmContext *)ctx;
    int saved_fid = mctx->eval_frame_id;
    mctx->eval_frame_id = st->frame_id;
    bool ok = asm_eval_expr(mctx, e, st->module_idx, st->scope_label_idx,
                            ctx->org + st->offset, false, &had_unres, &ev);
    mctx->eval_frame_id = saved_fid;
    if (!ok || had_unres) {
        return false;
    }
    if (ev.kind == VAL_ADDR || ev.label_dep) return false;
    *out_val = ev.val;
    return true;
}

/* ==== Rule 1: `smaller-immediate` (x86-64, proven) ==== */

static void check_smaller_immediate(const AsmContext *ctx, const ByteBuf *bin,
                                    const AdviseOptions *opts, AdviseReport *out) {
    if (ctx->arch != ARCH_X86) return;
    if (is_rule_hidden(opts, "smaller-immediate")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || st->bits != 64 || !st->insn_data) continue;
        if (st->adv.origin != EXT_ORIG_RAW) continue;

        const X86Insn *ins = (const X86Insn *)st->insn_data;
        if (!ins->mnemonic || strcmp(ins->mnemonic, "mov") != 0) continue;
        if (ins->op_count != 2) continue;
        if (ins->pfx_lock || ins->pfx_rep || ins->pfx_osize || ins->pfx_asize) continue;
        if (ins->ops[0].kind != X86_OP_REG || ins->ops[0].reg.cls != X86_REG_GP64) continue;
        int rnum = ins->ops[0].reg.num;
        if (rnum == 4) continue; /* exclude rsp */
        if (ins->ops[1].kind != X86_OP_IMM || ins->ops[1].size_hint != 0) continue;

        I128 iv;
        if (!eval_pure_int(ctx, st, ins->ops[1].imm, &iv)) continue;
        if (i128_is_neg(iv) || !i128_fits_unsigned(iv, 32)) continue;

        uint64_t val = i128_to_u64(iv);
        uint64_t orig_size = st->size;

        Expr *cand_imm = expr_make_int(iv, ins->ops[1].loc);
        X86Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = ins->loc;
        cand.mnemonic = "mov";
        cand.op_count = 2;
        cand.ops[0].kind = X86_OP_REG;
        cand.ops[0].loc = ins->ops[0].loc;
        cand.ops[0].reg = (X86Reg){ X86_REG_GP32, rnum };
        cand.ops[1].kind = X86_OP_IMM;
        cand.ops[1].loc = ins->ops[1].loc;
        cand.ops[1].imm = cand_imm;

        uint64_t measured_cand = 0;
        bool enc_ok = measure_x86_private(ctx, st, &cand, st->offset, false, &measured_cand);
        expr_free(cand_imm);
        if (!enc_ok || measured_cand >= orig_size) continue;

        LayoutOverride ov = ov_one(i, measured_cand);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "smaller-immediate")) continue;

        int64_t local_saved = (int64_t)(orig_size - measured_cand);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;

        char vstr[32];
        if (val > 0xffffu) snprintf(vstr, sizeof(vstr), "0x%llx", (unsigned long long)val);
        else snprintf(vstr, sizeof(vstr), "%llu", (unsigned long long)val);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`mov %s, %s` also sets all of %s to %s and preserves flags. It saves %lld %s here.",
                      x64_reg32_name(rnum), vstr, x64_reg64_upper(rnum), vstr,
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "mov %s, %s (%llu bytes)", x64_reg64_lower(rnum), vstr, (unsigned long long)orig_size);
        strbuf_printf(&can, "mov %s, %s (%llu bytes)", x64_reg32_name(rnum), vstr, (unsigned long long)measured_cand);
        strbuf_printf(&evs, "32-bit write to %s zero-extends to 64-bit %s and leaves RFLAGS unchanged; literal %s fits unsigned 32-bit without relocation",
                      x64_reg32_name(rnum), x64_reg64_upper(rnum), vstr);
        format_cost_scope(&cs, 0, local_saved, orig_size, measured_cand, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "smaller-immediate",
            .kind = ADV_PROVEN,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = i,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 0,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 2: `repeat-zero-test` (x86-64, proven) ==== */

static void check_repeat_zero_test(const AsmContext *ctx, const ByteBuf *bin,
                                   const CfgInfo *cfg, const AdviseOptions *opts,
                                   AdviseReport *out) {
    if (ctx->arch != ARCH_X86 || !cfg->converged) return;
    if (is_rule_hidden(opts, "repeat-zero-test")) return;

    for (size_t i = 0; i + 1 < ctx->stmt_len; i++) {
        const Stmt *ts = &ctx->stmts[i];
        const Stmt *bs = &ctx->stmts[i + 1];
        if (ts->kind != STMT_INSN || bs->kind != STMT_INSN) continue;
        if (ts->bits != 64 || bs->bits != 64) continue;
        if (ts->adv.origin != EXT_ORIG_REPEAT_UNTIL_TEST ||
            bs->adv.origin != EXT_ORIG_REPEAT_UNTIL_BRANCH) continue;
        if (bs->adv.guard_kind != 2 || bs->adv.guard_reg < 0) continue;
        if (cfg->in_branches[i + 1] > 0) continue;

        int reg = bs->adv.guard_reg;
        int pi = find_single_entry_prev_insn(ctx, cfg, i);
        if (pi < 0) continue;

        const Stmt *ps = &ctx->stmts[pi];
        if (ps->bits != 64 || !ps->insn_data) continue;
        const X86Insn *pins = (const X86Insn *)ps->insn_data;
        if (!pins->mnemonic || strcmp(pins->mnemonic, "sub") != 0 || pins->op_count != 2) continue;
        if (pins->pfx_lock || pins->pfx_rep || pins->pfx_osize || pins->pfx_asize) continue;
        if (pins->ops[0].kind != X86_OP_REG ||
            pins->ops[0].reg.cls != X86_REG_GP64 ||
            pins->ops[0].reg.num != reg) continue;

        uint32_t diff_flags = XF_CF | XF_OF | XF_AF;
        if ((cfg->live_out[i + 1] & diff_flags) != 0) continue;

        uint64_t *sim_off = xmalloc((ctx->stmt_len ? ctx->stmt_len : 1) * sizeof(uint64_t));
        LayoutOverride ov = ov_one(i, 0);
        uint64_t new_total = 0;
        bool lay_ok = simulate_disposable_layout(ctx, &ov, sim_off, &new_total);
        int head_stmt = (bs->adv.repeat_head_sym >= 0 && (size_t)bs->adv.repeat_head_sym < ctx->sym_len)
                            ? cfg->sym_to_stmt[bs->adv.repeat_head_sym] : -1;
        if (!lay_ok || head_stmt < 0) { free(sim_off); continue; }

        uint64_t head_addr = ctx->org + sim_off[head_stmt];
        Expr *tgt_e = expr_make_int(i128_from_u64(head_addr), bs->loc);
        X86Insn cand_j;
        memset(&cand_j, 0, sizeof(cand_j));
        cand_j.loc = bs->loc;
        cand_j.mnemonic = "jnz";
        cand_j.op_count = 1;
        cand_j.ops[0].kind = X86_OP_IMM;
        cand_j.ops[0].loc = bs->loc;
        cand_j.ops[0].imm = tgt_e;

        uint64_t measured_j = 0;
        bool enc_ok = measure_x86_private(ctx, bs, &cand_j, sim_off[i + 1], bs->relaxed_wide, &measured_j);
        expr_free(tgt_e);
        free(sim_off);

        uint64_t orig_pair = ts->size + bs->size;
        if (!enc_ok || measured_j >= orig_pair) continue;

        SrcLoc anchor = bs->adv.construct_loc.file ? bs->adv.construct_loc : bs->loc;
        if (is_suppressed_at(ctx, bs->module_idx, anchor.line, "repeat-zero-test")) continue;

        int64_t local_saved = (int64_t)(orig_pair - measured_j);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        const char *alias = bs->adv.guard_alias ? bs->adv.guard_alias : x64_reg64_lower(reg);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "The decrement already sets ZF from `%s`. `until flags.z` saves one test (%lld %s here).",
                      alias, (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "test %s, %s + jnz (%llu bytes)",
                      x64_reg64_lower(reg), x64_reg64_lower(reg), (unsigned long long)orig_pair);
        strbuf_printf(&can, "until flags.z -> jnz (%llu bytes)", (unsigned long long)measured_j);
        strbuf_printf(&evs, "single entry from 64-bit `sub %s, ...` sets ZF identically to `test %s, %s`; differing CF/OF/AF are proven dead on both back-edge and loop exit",
                      x64_reg64_lower(reg), x64_reg64_lower(reg), x64_reg64_lower(reg));
        format_cost_scope(&cs, 1, local_saved, orig_pair, measured_j, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "repeat-zero-test",
            .kind = ADV_PROVEN,
            .module_idx = bs->module_idx,
            .loc = anchor,
            .stmt_start = i,
            .stmt_end = i + 1,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 3: `zero-branch` (AArch64, proven) ==== */

static void check_zero_branch(const AsmContext *ctx, const ByteBuf *bin,
                              const CfgInfo *cfg, const AdviseOptions *opts,
                              AdviseReport *out) {
    if (ctx->arch != ARCH_AARCH64 || !cfg->converged) return;
    if (is_rule_hidden(opts, "zero-branch")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *bs = &ctx->stmts[i];
        if (bs->kind != STMT_INSN || !bs->insn_data || bs->adv.origin != EXT_ORIG_RAW) continue;

        const A64Insn *bins = (const A64Insn *)bs->insn_data;
        if (!bins->mnemonic) continue;
        bool is_eq = (strcmp(bins->mnemonic, "b.eq") == 0);
        bool is_ne = (strcmp(bins->mnemonic, "b.ne") == 0);
        if (!is_eq && !is_ne) continue;
        if (bins->op_count != 1 || bins->ops[0].kind != A64_OP_IMM || !bins->ops[0].imm) continue;

        int ci = find_single_entry_prev_insn(ctx, cfg, i);
        if (ci < 0) continue;
        const Stmt *cs_st = &ctx->stmts[ci];
        if (cs_st->adv.origin != EXT_ORIG_RAW || !cs_st->insn_data) continue;

        const A64Insn *cins = (const A64Insn *)cs_st->insn_data;
        if (!cins->mnemonic || strcmp(cins->mnemonic, "cmp") != 0 || cins->op_count != 2) continue;
        if (cins->ops[0].kind != A64_OP_REG) continue;
        A64RegClass rcls = cins->ops[0].reg.cls;
        uint32_t rnum = cins->ops[0].reg.num;
        if ((rcls != A64_REG_X && rcls != A64_REG_W) || rnum > 30) continue;
        if (cins->ops[1].kind != A64_OP_IMM) continue;

        I128 iv;
        if (!eval_pure_int(ctx, cs_st, cins->ops[1].imm, &iv) || !i128_is_zero(iv)) continue;
        if ((cfg->live_out[i] & AF_ALL) != 0) continue;

        int tgt_sym = resolve_expr_to_label_sym(ctx, bs, bins->ops[0].imm);
        int tgt_stmt = (tgt_sym >= 0 && (size_t)tgt_sym < ctx->sym_len)
                           ? cfg->sym_to_stmt[tgt_sym] : -1;
        if (tgt_stmt < 0) continue;

        uint64_t *sim_off = xmalloc((ctx->stmt_len ? ctx->stmt_len : 1) * sizeof(uint64_t));
        LayoutOverride ov = ov_two((size_t)ci, 4, i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, sim_off, &new_total)) { free(sim_off); continue; }

        uint64_t cand_pc = ctx->org + sim_off[ci];
        uint64_t tgt_addr = ctx->org + sim_off[tgt_stmt];
        int64_t disp = (int64_t)(tgt_addr - cand_pc);
        if ((disp & 3) != 0 || disp < -(1 << 20) || disp > ((1 << 20) - 4)) { free(sim_off); continue; }

        const char *cand_mn = is_eq ? "cbz" : "cbnz";
        Expr *tgt_e = expr_make_int(i128_from_u64(tgt_addr), bs->loc);
        A64Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = cs_st->loc;
        cand.mnemonic = (char *)cand_mn;
        cand.op_count = 2;
        cand.ops[0].kind = A64_OP_REG;
        cand.ops[0].loc = cins->ops[0].loc;
        cand.ops[0].reg = cins->ops[0].reg;
        cand.ops[1].kind = A64_OP_IMM;
        cand.ops[1].loc = bins->ops[0].loc;
        cand.ops[1].imm = tgt_e;

        uint64_t measured_sz = 0;
        bool enc_ok = measure_a64_private(ctx, cs_st, &cand, sim_off[ci], &measured_sz);
        expr_free(tgt_e);
        free(sim_off);

        uint64_t orig_pair = cs_st->size + bs->size;
        if (!enc_ok || measured_sz >= orig_pair) continue;
        if (is_suppressed_at(ctx, cs_st->module_idx, cs_st->loc.line, "zero-branch")) continue;

        int64_t local_saved = (int64_t)(orig_pair - measured_sz);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        char rname[16], tname[64];
        a64_reg_name(cins->ops[0].reg, rname, sizeof(rname));
        format_target_expr(bins->ops[0].imm, tname, sizeof(tname));

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`%s %s, %s` replaces `cmp %s, #0` + `%s %s` when NZCV is unused. It saves 1 instruction (%lld bytes here).",
                      cand_mn, rname, tname, rname, bins->mnemonic, tname, (long long)local_saved);
        strbuf_printf(&act, "cmp %s, #0 + %s %s (%llu bytes)", rname, bins->mnemonic, tname, (unsigned long long)orig_pair);
        strbuf_printf(&can, "%s %s, %s (%llu bytes)", cand_mn, rname, tname, (unsigned long long)measured_sz);
        strbuf_printf(&evs, "single entry through cmp; NZCV is proven dead on both taken (%s) and fallthrough paths; %s target fits 19-bit PC-relative range after disposable layout",
                      tname, cand_mn);
        format_cost_scope(&cs, 1, local_saved, orig_pair, measured_sz, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "zero-branch",
            .kind = ADV_PROVEN,
            .module_idx = cs_st->module_idx,
            .loc = cs_st->loc,
            .stmt_start = (size_t)ci,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 4: `flag-source` (AArch64, intent only) ==== */

static int find_known_z_producer_before(const AsmContext *ctx, const CfgInfo *cfg, size_t start_idx) {
    size_t cur = start_idx;
    for (int steps = 0; steps < 64; steps++) {
        int pi = find_single_entry_prev_insn(ctx, cfg, cur);
        if (pi < 0) return -1;
        if ((cfg->effects[pi].write_def & AF_Z) != 0) return pi;
        if (cfg->effects[pi].is_cond_branch || cfg->effects[pi].is_uncond_branch) return -1;
        cur = (size_t)pi;
    }
    return -1;
}

static void check_flag_source(const AsmContext *ctx, const CfgInfo *cfg,
                              const AdviseOptions *opts, AdviseReport *out) {
    if (ctx->arch != ARCH_AARCH64) return;
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "flag-source")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *bs = &ctx->stmts[i];
        if (bs->kind != STMT_INSN || !bs->insn_data) continue;
        if (bs->adv.origin != EXT_ORIG_REPEAT_UNTIL_BRANCH || bs->adv.guard_kind != 3) continue;

        int pi = find_single_entry_prev_insn(ctx, cfg, i);
        if (pi < 0) continue;

        const Stmt *ps = &ctx->stmts[pi];
        if (!ps->insn_data) continue;
        const A64Insn *pins = (const A64Insn *)ps->insn_data;
        if (!pins->mnemonic || strcmp(pins->mnemonic, "sub") != 0) continue;
        if (pins->op_count < 2 || pins->ops[0].kind != A64_OP_REG) continue;
        if (pins->ops[0].reg.cls != A64_REG_X || pins->ops[0].reg.num > 30) continue;

        uint32_t rnum = pins->ops[0].reg.num;
        char fallback_reg[16];
        snprintf(fallback_reg, sizeof(fallback_reg), "x%u", rnum);
        const char *authored_name = (bs->adv.active_aliases && bs->adv.active_aliases[rnum])
                                        ? bs->adv.active_aliases[rnum] : fallback_reg;

        SrcLoc anchor = bs->adv.construct_loc.file ? bs->adv.construct_loc : bs->loc;
        if (is_suppressed_at(ctx, bs->module_idx, anchor.line, "flag-source")) continue;

        int z_prod = find_known_z_producer_before(ctx, cfg, (size_t)pi);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        if (z_prod >= 0) {
            const Stmt *zst = &ctx->stmts[z_prod];
            const A64Insn *zins = (const A64Insn *)zst->insn_data;
            strbuf_printf(&msg, "The decrement leaves Z alone, so this tests Z from `%s` at line %d. If you meant to test the new count, use `until %s == 0`.",
                          zins->mnemonic, zst->loc.line, authored_name);
            strbuf_printf(&evs, "every path into `until flags.z` passes plain `sub x%u, ...`, which preserves NZCV; Z comes from `%s` at line %d (testing `%s == 0` changes behavior when Z differs from `%s == 0`)",
                          rnum, zins->mnemonic, zst->loc.line, authored_name, authored_name);
        } else {
            strbuf_printf(&msg, "The decrement leaves Z alone, so this tests an earlier flag. If you meant to test the new count, use `until %s == 0`.",
                          authored_name);
            strbuf_printf(&evs, "every path into `until flags.z` passes plain `sub x%u, ...`, which preserves NZCV; Z producer is outside this straight-line block (testing `%s == 0` changes behavior when Z differs from `%s == 0`)",
                          rnum, authored_name, authored_name);
        }
        strbuf_printf(&act, "sub x%u, ... + b.ne (tests existing Z flag)", rnum);
        strbuf_printf(&can, "until %s == 0 -> cbnz x%u, head (tests updated `%s`, preserves NZCV)",
                      authored_name, rnum, authored_name);
        strbuf_printf(&cs, "intent question: no equivalence claimed; same 4-byte branch instruction size");

        report_push(out, (AdviseFinding){
            .rule_id = "flag-source",
            .kind = ADV_INTENT,
            .module_idx = bs->module_idx,
            .loc = anchor,
            .stmt_start = (size_t)pi,
            .stmt_end = i,
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 5: `redundant-move` (Both, proven) ==== */

static void check_redundant_move(const AsmContext *ctx, const ByteBuf *bin,
                                 const AdviseOptions *opts, AdviseReport *out) {
    if (is_rule_hidden(opts, "redundant-move")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || st->bits != 64 || !st->insn_data || st->size == 0) continue;

        char rname[32] = { 0 };
        bool matched = false;

        if (ctx->arch == ARCH_X86) {
            const X86Insn *ins = (const X86Insn *)st->insn_data;
            if (ins->mnemonic && strcmp(ins->mnemonic, "mov") == 0 && ins->op_count == 2 &&
                !ins->pfx_lock && !ins->pfx_rep && !ins->pfx_osize && !ins->pfx_asize &&
                ins->ops[0].kind == X86_OP_REG && ins->ops[1].kind == X86_OP_REG &&
                ins->ops[0].reg.cls == ins->ops[1].reg.cls &&
                ins->ops[0].reg.num == ins->ops[1].reg.num) {
                /* CRITICAL: exclude X86_REG_GP32 because mov r32, r32 zero-extends bits [63:32]! */
                X86RegClass c = ins->ops[0].reg.cls;
                if (c == X86_REG_GP64 || c == X86_REG_GP16 || c == X86_REG_GP8 || c == X86_REG_GP8H) {
                    snprintf(rname, sizeof(rname), "%s", x64_reg_name(ins->ops[0].reg));
                    matched = true;
                }
            }
        } else {
            const A64Insn *ins = (const A64Insn *)st->insn_data;
            if (ins->mnemonic && strcmp(ins->mnemonic, "mov") == 0 && ins->op_count == 2 &&
                ins->ops[0].kind == A64_OP_REG && ins->ops[1].kind == A64_OP_REG &&
                ins->ops[0].reg.cls == ins->ops[1].reg.cls &&
                ins->ops[0].reg.num == ins->ops[1].reg.num) {
                /* CRITICAL: exclude A64_REG_W because mov Wd, Wn zero-extends bits [63:32]! */
                if ((ins->ops[0].reg.cls == A64_REG_X && ins->ops[0].reg.num <= 30) ||
                    ins->ops[0].reg.cls == A64_REG_SP) {
                    a64_reg_name(ins->ops[0].reg, rname, sizeof(rname));
                    matched = true;
                }
            }
        }

        if (!matched) continue;

        LayoutOverride ov = ov_one(i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "redundant-move")) continue;

        int64_t local_saved = (int64_t)st->size;
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`mov %s, %s` copies `%s` to itself and preserves %s. Removing it saves 1 instruction (%lld %s here).",
                      rname, rname, rname, ctx->arch == ARCH_X86 ? "flags" : "NZCV",
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "mov %s, %s (%llu bytes)", rname, rname, (unsigned long long)st->size);
        strbuf_append(&can, "(remove self-copy, 0 bytes)");
        strbuf_printf(&evs, "full-width self-move leaves `%s` and all architectural flags unchanged", rname);
        format_cost_scope(&cs, 1, local_saved, st->size, 0, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "redundant-move",
            .kind = ADV_PROVEN,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = i,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 6: `zero-idiom` (x86-64, proven) ==== */

static void check_zero_idiom(const AsmContext *ctx, const ByteBuf *bin,
                             const CfgInfo *cfg, const AdviseOptions *opts,
                             AdviseReport *out) {
    if (ctx->arch != ARCH_X86 || !cfg->converged) return;
    if (is_rule_hidden(opts, "zero-idiom")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || st->bits != 64 || !st->insn_data) continue;
        if (st->adv.origin != EXT_ORIG_RAW) continue;

        const X86Insn *ins = (const X86Insn *)st->insn_data;
        if (!ins->mnemonic || strcmp(ins->mnemonic, "mov") != 0 || ins->op_count != 2) continue;
        if (ins->pfx_lock || ins->pfx_rep || ins->pfx_osize || ins->pfx_asize) continue;
        if (ins->ops[0].kind != X86_OP_REG) continue;
        X86RegClass rcls = ins->ops[0].reg.cls;
        if (rcls != X86_REG_GP64 && rcls != X86_REG_GP32) continue;
        int rnum = ins->ops[0].reg.num;
        if (rnum == 4) continue; /* exclude rsp/esp */
        if (ins->ops[1].kind != X86_OP_IMM || ins->ops[1].size_hint != 0) continue;

        I128 iv;
        if (!eval_pure_int(ctx, st, ins->ops[1].imm, &iv) || !i128_is_zero(iv)) continue;

        /* xor clobbers all arithmetic flags -> require ALL flags proven dead */
        if ((cfg->live_out[i] & XF_ALL) != 0) continue;

        X86Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = ins->loc;
        cand.mnemonic = "xor";
        cand.op_count = 2;
        cand.ops[0].kind = X86_OP_REG;
        cand.ops[0].loc = ins->ops[0].loc;
        cand.ops[0].reg = (X86Reg){ X86_REG_GP32, rnum };
        cand.ops[1] = cand.ops[0];

        uint64_t measured_cand = 0;
        if (!measure_x86_private(ctx, st, &cand, st->offset, false, &measured_cand)) continue;
        if (measured_cand >= st->size) continue;

        LayoutOverride ov = ov_one(i, measured_cand);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "zero-idiom")) continue;

        int64_t local_saved = (int64_t)(st->size - measured_cand);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        const char *r32 = x64_reg32_name(rnum);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`xor %s, %s` zeroes all of %s and RFLAGS are dead here. It saves %lld %s here.",
                      r32, r32, x64_reg64_upper(rnum),
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "mov %s, 0 (%llu bytes)", x64_reg_name(ins->ops[0].reg), (unsigned long long)st->size);
        strbuf_printf(&can, "xor %s, %s (%llu bytes)", r32, r32, (unsigned long long)measured_cand);
        strbuf_printf(&evs, "32-bit `xor %s, %s` sets all 64 bits of %s to 0; all modified RFLAGS (CF/PF/AF/ZF/SF/OF) are proven dead",
                      r32, r32, x64_reg64_upper(rnum));
        format_cost_scope(&cs, 0, local_saved, st->size, measured_cand, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "zero-idiom",
            .kind = ADV_PROVEN,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = i,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 0,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 7: `test-immediate-zero` (x86-64, proven) ==== */

static void check_test_immediate_zero(const AsmContext *ctx, const ByteBuf *bin,
                                      const CfgInfo *cfg, const AdviseOptions *opts,
                                      AdviseReport *out) {
    if (ctx->arch != ARCH_X86 || !cfg->converged) return;
    if (is_rule_hidden(opts, "test-immediate-zero")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || st->bits != 64 || !st->insn_data) continue;
        if (st->adv.origin != EXT_ORIG_RAW) continue;

        const X86Insn *ins = (const X86Insn *)st->insn_data;
        if (!ins->mnemonic || strcmp(ins->mnemonic, "cmp") != 0 || ins->op_count != 2) continue;
        if (ins->pfx_lock || ins->pfx_rep || ins->pfx_osize || ins->pfx_asize) continue;
        if (ins->ops[0].kind != X86_OP_REG) continue;
        X86RegClass rcls = ins->ops[0].reg.cls;
        if (rcls != X86_REG_GP64 && rcls != X86_REG_GP32 &&
            rcls != X86_REG_GP16 && rcls != X86_REG_GP8) continue;
        if (ins->ops[1].kind != X86_OP_IMM || ins->ops[1].size_hint != 0) continue;

        I128 iv;
        if (!eval_pure_int(ctx, st, ins->ops[1].imm, &iv) || !i128_is_zero(iv)) continue;

        /* cmp r, 0 clears AF=0 whereas test r, r leaves AF undefined -> require AF dead */
        if ((cfg->live_out[i] & XF_AF) != 0) continue;

        X86Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = ins->loc;
        cand.mnemonic = "test";
        cand.op_count = 2;
        cand.ops[0] = ins->ops[0];
        cand.ops[1] = ins->ops[0];

        uint64_t measured_cand = 0;
        if (!measure_x86_private(ctx, st, &cand, st->offset, false, &measured_cand)) continue;
        if (measured_cand >= st->size) continue;

        LayoutOverride ov = ov_one(i, measured_cand);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "test-immediate-zero")) continue;

        int64_t local_saved = (int64_t)(st->size - measured_cand);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        const char *rn = x64_reg_name(ins->ops[0].reg);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`test %s, %s` sets identical ZF/SF/PF/CF/OF to `cmp %s, 0` (AF is dead). It saves %lld %s here.",
                      rn, rn, rn, (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "cmp %s, 0 (%llu bytes)", rn, (unsigned long long)st->size);
        strbuf_printf(&can, "test %s, %s (%llu bytes)", rn, rn, (unsigned long long)measured_cand);
        strbuf_printf(&evs, "`test %s, %s` agrees with `cmp %s, 0` on ZF, SF, PF, CF(=0), and OF(=0); AF is proven dead on exit",
                      rn, rn, rn);
        format_cost_scope(&cs, 0, local_saved, st->size, measured_cand, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "test-immediate-zero",
            .kind = ADV_PROVEN,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = i,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 0,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 8: `branch-to-next` (Both, proven) ==== */

static void check_branch_to_next(const AsmContext *ctx, const ByteBuf *bin,
                                 const CfgInfo *cfg, const AdviseOptions *opts,
                                 AdviseReport *out) {
    if (is_rule_hidden(opts, "branch-to-next")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || st->bits != 64 || !st->insn_data || st->size == 0) continue;
        if (st->adv.origin != EXT_ORIG_RAW) continue;

        const InsnEffect *ef = &cfg->effects[i];
        if ((!ef->is_uncond_branch && !ef->is_cond_branch) || !ef->branch_target) continue;

        if (ctx->arch == ARCH_X86) {
            const X86Insn *ins = (const X86Insn *)st->insn_data;
            if (ins->pfx_lock || ins->pfx_rep || ins->pfx_osize || ins->pfx_asize) continue;
            if (ins->op_count == 1 && ins->ops[0].br_hint != X86_BR_AUTO) continue;
        }

        int sid = resolve_expr_to_label_sym(ctx, st, ef->branch_target);
        int tgt_stmt = (sid >= 0 && (size_t)sid < ctx->sym_len) ? cfg->sym_to_stmt[sid] : -1;
        if (tgt_stmt <= (int)i) continue;

        /* Check that ONLY zero-byte STMT_LABEL / STMT_CONST_ANCHOR lie between i and tgt_stmt */
        bool fallthrough_same = true;
        for (size_t k = i + 1; k < (size_t)tgt_stmt; k++) {
            if (ctx->stmts[k].kind != STMT_LABEL && ctx->stmts[k].kind != STMT_CONST_ANCHOR) {
                fallthrough_same = false;
                break;
            }
        }
        if (!fallthrough_same) continue;

        LayoutOverride ov = ov_one(i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "branch-to-next")) continue;

        const char *mn = (ctx->arch == ARCH_X86)
                             ? ((const X86Insn *)st->insn_data)->mnemonic
                             : ((const A64Insn *)st->insn_data)->mnemonic;
        char tname[64];
        format_target_expr(ef->branch_target, tname, sizeof(tname));

        int64_t local_saved = (int64_t)st->size;
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`%s %s` targets the immediately following instruction and preserves %s. Removing it saves 1 instruction (%lld %s here).",
                      mn, tname, ctx->arch == ARCH_X86 ? "flags" : "NZCV",
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "%s %s (%llu bytes)", mn, tname, (unsigned long long)st->size);
        strbuf_append(&can, "(fall through directly, 0 bytes)");
        strbuf_printf(&evs, "resolved target `%s` lies at the exact fallthrough address with no intervening code or data; branch modifies no registers or flags",
                      tname);
        format_cost_scope(&cs, 1, local_saved, st->size, 0, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "branch-to-next",
            .kind = ADV_PROVEN,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = i,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 9: `multiply-add` (AArch64, proven) ==== */

static void check_multiply_add(const AsmContext *ctx, const ByteBuf *bin,
                               const CfgInfo *cfg, const AdviseOptions *opts,
                               AdviseReport *out) {
    if (ctx->arch != ARCH_AARCH64 || !cfg->converged) return;
    if (is_rule_hidden(opts, "multiply-add")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *as = &ctx->stmts[i];
        if (as->kind != STMT_INSN || !as->insn_data || as->adv.origin != EXT_ORIG_RAW) continue;

        const A64Insn *ains = (const A64Insn *)as->insn_data;
        if (!ains->mnemonic || strcmp(ains->mnemonic, "add") != 0 || ains->op_count != 3) continue;
        if (ains->ops[0].kind != A64_OP_REG || ains->ops[1].kind != A64_OP_REG ||
            ains->ops[2].kind != A64_OP_REG) continue;

        A64Reg dst = ains->ops[0].reg;
        A64Reg a1 = ains->ops[1].reg;
        A64Reg a2 = ains->ops[2].reg;
        if ((dst.cls != A64_REG_X && dst.cls != A64_REG_W) || dst.num > 30) continue;
        if (a1.cls != dst.cls || a2.cls != dst.cls || a1.num > 30 || a2.num > 30) continue;

        int mi = find_single_entry_prev_insn(ctx, cfg, i);
        if (mi < 0) continue;
        const Stmt *ms = &ctx->stmts[mi];
        if (ms->adv.origin != EXT_ORIG_RAW || !ms->insn_data) continue;

        const A64Insn *mins = (const A64Insn *)ms->insn_data;
        if (!mins->mnemonic || strcmp(mins->mnemonic, "mul") != 0 || mins->op_count != 3) continue;
        if (mins->ops[0].kind != A64_OP_REG || mins->ops[1].kind != A64_OP_REG ||
            mins->ops[2].kind != A64_OP_REG) continue;

        A64Reg tmp = mins->ops[0].reg;
        A64Reg mn1 = mins->ops[1].reg;
        A64Reg mn2 = mins->ops[2].reg;
        if (tmp.cls != dst.cls || tmp.num > 30 ||
            mn1.cls != dst.cls || mn1.num > 30 ||
            mn2.cls != dst.cls || mn2.num > 30) continue;

        /* Exactly one of a1, a2 must be tmp (not both: tmp+tmp != a*b+acc) */
        A64Reg acc;
        if (a1.num == tmp.num && a2.num != tmp.num) acc = a2;
        else if (a2.num == tmp.num && a1.num != tmp.num) acc = a1;
        else continue;

        /* Dead-temp proof: either tmp == dst, or tmp is proven dead after `add` */
        if (tmp.num != dst.num && (cfg->reg_live_out[i] & (1u << tmp.num)) != 0) continue;

        /* Verify `madd dst, mn1, mn2, acc` encodes cleanly via active AArch64 encoder */
        A64Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = ms->loc;
        cand.mnemonic = "madd";
        cand.op_count = 4;
        cand.ops[0] = (A64Operand){ .kind = A64_OP_REG, .loc = ains->ops[0].loc, .reg = dst };
        cand.ops[1] = (A64Operand){ .kind = A64_OP_REG, .loc = mins->ops[1].loc, .reg = mn1 };
        cand.ops[2] = (A64Operand){ .kind = A64_OP_REG, .loc = mins->ops[2].loc, .reg = mn2 };
        cand.ops[3] = (A64Operand){ .kind = A64_OP_REG, .loc = ains->ops[1].loc, .reg = acc };

        uint64_t measured_sz = 0;
        if (!measure_a64_private(ctx, ms, &cand, ms->offset, &measured_sz)) continue;

        uint64_t orig_pair = ms->size + as->size;
        if (measured_sz >= orig_pair) continue;

        LayoutOverride ov = ov_two((size_t)mi, measured_sz, i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, ms->module_idx, ms->loc.line, "multiply-add")) continue;

        int64_t local_saved = (int64_t)(orig_pair - measured_sz);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        char sd[16], sn1[16], sn2[16], sa[16], stmp[16];
        a64_reg_name(dst, sd, sizeof(sd));
        a64_reg_name(mn1, sn1, sizeof(sn1));
        a64_reg_name(mn2, sn2, sizeof(sn2));
        a64_reg_name(acc, sa, sizeof(sa));
        a64_reg_name(tmp, stmp, sizeof(stmp));

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`madd %s, %s, %s, %s` computes the same result and preserves NZCV. It saves 1 instruction (%lld bytes here).",
                      sd, sn1, sn2, sa, (long long)local_saved);
        strbuf_printf(&act, "mul %s, %s, %s + add %s, ... (%llu bytes)",
                      stmp, sn1, sn2, sd, (unsigned long long)orig_pair);
        strbuf_printf(&can, "madd %s, %s, %s, %s (%llu bytes)", sd, sn1, sn2, sa, (unsigned long long)measured_sz);
        if (tmp.num == dst.num) {
            strbuf_printf(&evs, "single entry through mul; `%s` is overwritten by add; `madd` computes identical modular product-sum and preserves NZCV",
                          stmp);
        } else {
            strbuf_printf(&evs, "single entry through mul; intermediate `%s` is proven dead after add; `madd` computes identical modular product-sum and preserves NZCV",
                          stmp);
        }
        format_cost_scope(&cs, 1, local_saved, orig_pair, measured_sz, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "multiply-add",
            .kind = ADV_PROVEN,
            .module_idx = ms->module_idx,
            .loc = ms->loc,
            .stmt_start = (size_t)mi,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 10: `address-arithmetic` (x86-64, proven) ==== */

static void check_address_arithmetic(const AsmContext *ctx, const ByteBuf *bin,
                                     const CfgInfo *cfg, const AdviseOptions *opts,
                                     AdviseReport *out) {
    if (ctx->arch != ARCH_X86 || !cfg->converged) return;
    if (is_rule_hidden(opts, "address-arithmetic")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st2 = &ctx->stmts[i];
        if (st2->kind != STMT_INSN || st2->bits != 64 || !st2->insn_data) continue;
        if (st2->adv.origin != EXT_ORIG_RAW) continue;

        /* `lea` preserves RFLAGS; second op writes RFLAGS -> require ALL flags dead */
        if ((cfg->live_out[i] & XF_ALL) != 0) continue;

        const X86Insn *ins2 = (const X86Insn *)st2->insn_data;
        if (!ins2->mnemonic || ins2->op_count != 2) continue;
        if (ins2->pfx_lock || ins2->pfx_rep || ins2->pfx_osize || ins2->pfx_asize) continue;
        if (ins2->ops[0].kind != X86_OP_REG || ins2->ops[0].reg.cls != X86_REG_GP64) continue;
        int dst = ins2->ops[0].reg.num;

        int p1 = find_single_entry_prev_insn(ctx, cfg, i);
        if (p1 < 0) continue;
        const Stmt *st1 = &ctx->stmts[p1];
        if (st1->bits != 64 || st1->adv.origin != EXT_ORIG_RAW || !st1->insn_data) continue;

        const X86Insn *ins1 = (const X86Insn *)st1->insn_data;
        if (!ins1->mnemonic || strcmp(ins1->mnemonic, "mov") != 0 || ins1->op_count != 2) continue;
        if (ins1->pfx_lock || ins1->pfx_rep || ins1->pfx_osize || ins1->pfx_asize) continue;
        if (ins1->ops[0].kind != X86_OP_REG || ins1->ops[0].reg.cls != X86_REG_GP64 ||
            ins1->ops[0].reg.num != dst) continue;
        if (ins1->ops[1].kind != X86_OP_REG || ins1->ops[1].reg.cls != X86_REG_GP64) continue;
        int base = ins1->ops[1].reg.num;

        X86Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = ins1->loc;
        cand.mnemonic = "lea";
        cand.op_count = 2;
        cand.ops[0].kind = X86_OP_REG;
        cand.ops[0].loc = ins1->ops[0].loc;
        cand.ops[0].reg = (X86Reg){ X86_REG_GP64, dst };
        cand.ops[1].kind = X86_OP_MEM;
        cand.ops[1].loc = ins2->loc;
        cand.ops[1].seg_override = -1;
        cand.ops[1].addr_mode = X86_ADDR_MODE_AUTO;
        cand.ops[1].scale = 1;

        Expr *disp_e = NULL;
        char cand_spell[96] = { 0 };
        char act_spell[96] = { 0 };
        bool ok_pat = false;

        if (strcmp(ins2->mnemonic, "add") == 0 && ins2->ops[1].kind == X86_OP_REG &&
            ins2->ops[1].reg.cls == X86_REG_GP64) {
            int idx = ins2->ops[1].reg.num;
            if (idx == dst) idx = base; /* mov d, a; add d, d -> a + a */
            if (idx == 4 && base != 4) { int t = base; base = idx; idx = t; }
            if (idx != 4) {
                cand.ops[1].base = (X86Reg){ X86_REG_GP64, base };
                cand.ops[1].index = (X86Reg){ X86_REG_GP64, idx };
                snprintf(cand_spell, sizeof(cand_spell), "lea %s, [%s + %s]",
                         x64_reg64_lower(dst), x64_reg64_lower(base), x64_reg64_lower(idx));
                snprintf(act_spell, sizeof(act_spell), "mov %s, %s + add %s, %s",
                         x64_reg64_lower(dst), x64_reg64_lower(ins1->ops[1].reg.num),
                         x64_reg64_lower(dst), x64_reg64_lower(ins2->ops[1].reg.num));
                ok_pat = true;
            }
        } else if ((strcmp(ins2->mnemonic, "add") == 0 || strcmp(ins2->mnemonic, "sub") == 0) &&
                   ins2->ops[1].kind == X86_OP_IMM) {
            I128 iv;
            if (eval_pure_int(ctx, st2, ins2->ops[1].imm, &iv)) {
                I128 dval = (strcmp(ins2->mnemonic, "sub") == 0) ? i128_neg(iv) : iv;
                if (i128_fits_signed(dval, 32) && !i128_is_zero(dval)) {
                    int64_t disp = i128_to_i64(dval);
                    disp_e = expr_make_int(dval, ins2->ops[1].loc);
                    cand.ops[1].base = (X86Reg){ X86_REG_GP64, base };
                    cand.ops[1].disp = disp_e;
                    if (disp > 0) {
                        snprintf(cand_spell, sizeof(cand_spell), "lea %s, [%s + %lld]",
                                 x64_reg64_lower(dst), x64_reg64_lower(base), (long long)disp);
                    } else {
                        snprintf(cand_spell, sizeof(cand_spell), "lea %s, [%s - %lld]",
                                 x64_reg64_lower(dst), x64_reg64_lower(base), (long long)(-disp));
                    }
                    snprintf(act_spell, sizeof(act_spell), "mov %s, %s + %s %s, %lld",
                             x64_reg64_lower(dst), x64_reg64_lower(base), ins2->mnemonic,
                             x64_reg64_lower(dst), (long long)i128_to_i64(iv));
                    ok_pat = true;
                }
            }
        } else if (strcmp(ins2->mnemonic, "shl") == 0 && ins2->ops[1].kind == X86_OP_IMM) {
            I128 iv;
            if (eval_pure_int(ctx, st2, ins2->ops[1].imm, &iv) &&
                !i128_is_neg(iv) && i128_to_u64(iv) == 1 && base != 4) {
                cand.ops[1].base = (X86Reg){ X86_REG_GP64, base };
                cand.ops[1].index = (X86Reg){ X86_REG_GP64, base };
                snprintf(cand_spell, sizeof(cand_spell), "lea %s, [%s + %s]",
                         x64_reg64_lower(dst), x64_reg64_lower(base), x64_reg64_lower(base));
                snprintf(act_spell, sizeof(act_spell), "mov %s, %s + shl %s, 1",
                         x64_reg64_lower(dst), x64_reg64_lower(base), x64_reg64_lower(dst));
                ok_pat = true;
            }
        }

        if (!ok_pat) { expr_free(disp_e); continue; }

        uint64_t measured_sz = 0;
        bool enc_ok = measure_x86_private(ctx, st1, &cand, st1->offset, false, &measured_sz);
        expr_free(disp_e);

        uint64_t orig_pair = st1->size + st2->size;
        if (!enc_ok || measured_sz >= orig_pair) continue;

        LayoutOverride ov = ov_two((size_t)p1, measured_sz, i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, st1->module_idx, st1->loc.line, "address-arithmetic")) continue;

        int64_t local_saved = (int64_t)(orig_pair - measured_sz);
        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`%s` computes the same 64-bit result (RFLAGS are dead after). It saves 1 instruction (%lld %s here).",
                      cand_spell, (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "%s (%llu bytes)", act_spell, (unsigned long long)orig_pair);
        strbuf_printf(&can, "%s (%llu bytes)", cand_spell, (unsigned long long)measured_sz);
        strbuf_append(&evs, "single entry through mov; all RFLAGS are proven dead after the arithmetic instruction; `lea` produces identical 64-bit result");
        format_cost_scope(&cs, 1, local_saved, orig_pair, measured_sz, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "address-arithmetic",
            .kind = ADV_PROVEN,
            .module_idx = st1->module_idx,
            .loc = st1->loc,
            .stmt_start = (size_t)p1,
            .stmt_end = i,
            .local_bytes_saved = local_saved,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Rule 11: `constant-materialization` (Both, proven) ==== */

static bool a64_extract_movzk_lane(const AsmContext *ctx, const Stmt *st, const A64Insn *ins,
                                   uint64_t *out_imm16, uint32_t *out_shift) {
    if (ins->op_count < 2 || ins->op_count > 3) return false;
    if (ins->ops[1].kind != A64_OP_IMM) return false;
    I128 iv;
    if (!eval_pure_int(ctx, st, ins->ops[1].imm, &iv)) return false;
    if (i128_is_neg(iv) || !i128_fits_unsigned(iv, 16)) return false;
    uint32_t sh = 0;
    if (ins->op_count == 3) {
        if (ins->ops[2].kind != A64_OP_MOD || ins->ops[2].mod_kind != A64_SHIFT_LSL) return false;
        I128 sv;
        if (!eval_pure_int(ctx, st, ins->ops[2].mod_amt, &sv) || i128_is_neg(sv)) return false;
        uint64_t su = i128_to_u64(sv);
        if (su != 0 && su != 16 && su != 32 && su != 48) return false;
        sh = (uint32_t)su;
    }
    *out_imm16 = i128_to_u64(iv);
    *out_shift = sh;
    return true;
}

static void check_constant_materialization(const AsmContext *ctx, const ByteBuf *bin,
                                           const CfgInfo *cfg, const AdviseOptions *opts,
                                           AdviseReport *out) {
    if (!cfg->converged) return;
    if (is_rule_hidden(opts, "constant-materialization")) return;

    if (ctx->arch == ARCH_AARCH64) {
        for (size_t i = 0; i < ctx->stmt_len; i++) {
            const Stmt *st0 = &ctx->stmts[i];
            if (st0->kind != STMT_INSN || !st0->insn_data || st0->adv.origin != EXT_ORIG_RAW) continue;
            const A64Insn *ins0 = (const A64Insn *)st0->insn_data;
            if (!ins0->mnemonic || strcmp(ins0->mnemonic, "movz") != 0) continue;
            if (ins0->op_count < 2 || ins0->ops[0].kind != A64_OP_REG) continue;
            A64Reg dst = ins0->ops[0].reg;
            if ((dst.cls != A64_REG_X && dst.cls != A64_REG_W) || dst.num > 30) continue;

            uint64_t imm16 = 0;
            uint32_t sh = 0;
            if (!a64_extract_movzk_lane(ctx, st0, ins0, &imm16, &sh)) continue;
            uint64_t val = imm16 << sh;

            /* Collect consecutive single-entry `movk dst, ...` instructions */
            size_t end_idx = i;
            size_t count = 1;
            uint64_t orig_bytes = st0->size;
            for (;;) {
                int nx = next_insn_idx(ctx, end_idx + 1);
                if (nx < 0 || find_single_entry_prev_insn(ctx, cfg, (size_t)nx) != (int)end_idx) break;
                const Stmt *stn = &ctx->stmts[nx];
                if (stn->adv.origin != EXT_ORIG_RAW || !stn->insn_data) break;
                const A64Insn *insn = (const A64Insn *)stn->insn_data;
                if (!insn->mnemonic || strcmp(insn->mnemonic, "movk") != 0) break;
                if (insn->ops[0].kind != A64_OP_REG ||
                    insn->ops[0].reg.cls != dst.cls || insn->ops[0].reg.num != dst.num) break;
                uint64_t k16 = 0;
                uint32_t ksh = 0;
                if (!a64_extract_movzk_lane(ctx, stn, insn, &k16, &ksh)) break;
                val = (val & ~(0xFFFFULL << ksh)) | (k16 << ksh);
                end_idx = (size_t)nx;
                count++;
                orig_bytes += stn->size;
            }
            if (count < 2) continue;
            if (dst.cls == A64_REG_W) val &= 0xFFFFFFFFULL;

            /* Check if combined value `val` encodes in a single 4-byte `mov dst, #val` */
            Expr *ve = expr_make_int(i128_from_u64(val), st0->loc);
            A64Insn cand;
            memset(&cand, 0, sizeof(cand));
            cand.loc = st0->loc;
            cand.mnemonic = "mov";
            cand.op_count = 2;
            cand.ops[0] = (A64Operand){ .kind = A64_OP_REG, .loc = ins0->ops[0].loc, .reg = dst };
            cand.ops[1] = (A64Operand){ .kind = A64_OP_IMM, .loc = st0->loc, .imm = ve };

            uint64_t measured_sz = 0;
            bool enc_ok = measure_a64_private(ctx, st0, &cand, st0->offset, &measured_sz);
            expr_free(ve);

            if (!enc_ok || measured_sz >= orig_bytes) { i = end_idx; continue; }

            LayoutOverride ov = { .idx0 = i, .size0 = measured_sz, .idx1 = (size_t)-1, .size1 = 0,
                                  .zero_from = i + 1, .zero_to = end_idx };
            uint64_t new_total = 0;
            if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) { i = end_idx; continue; }
            if (is_suppressed_at(ctx, st0->module_idx, st0->loc.line, "constant-materialization")) {
                i = end_idx;
                continue;
            }

            int64_t local_saved = (int64_t)(orig_bytes - measured_sz);
            int64_t insns_saved = (int64_t)(count - 1);
            int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
            char rname[16];
            a64_reg_name(dst, rname, sizeof(rname));

            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

            strbuf_printf(&msg, "`mov %s, 0x%llx` materializes the same constant in 1 instruction and preserves NZCV. It saves %lld %s (%lld bytes here).",
                          rname, (unsigned long long)val,
                          (long long)insns_saved, insns_saved == 1 ? "instruction" : "instructions",
                          (long long)local_saved);
            strbuf_printf(&act, "%zu-instruction movz/movk chain for %s (%llu bytes)",
                          count, rname, (unsigned long long)orig_bytes);
            strbuf_printf(&can, "mov %s, 0x%llx (%llu bytes)",
                          rname, (unsigned long long)val, (unsigned long long)measured_sz);
            strbuf_printf(&evs, "single-entry movz/movk sequence builds 0x%llx, which is directly encodable by a single native AArch64 `mov` (movz/movn/bitmask orr)",
                          (unsigned long long)val);
            format_cost_scope(&cs, insns_saved, local_saved, orig_bytes, measured_sz, img_saved);

            report_push(out, (AdviseFinding){
                .rule_id = "constant-materialization",
                .kind = ADV_PROVEN,
                .module_idx = st0->module_idx,
                .loc = st0->loc,
                .stmt_start = i,
                .stmt_end = end_idx,
                .local_bytes_saved = local_saved,
                .local_insns_saved = insns_saved,
                .image_bytes_saved = img_saved,
                .alignment_absorbed = (img_saved == 0),
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
            i = end_idx;
        }
    } else {
        /* x86-64: mov r64/r32, k1 + add/sub/or/xor r64/r32, k2 with dead flags -> shorter single mov */
        for (size_t i = 0; i < ctx->stmt_len; i++) {
            const Stmt *st2 = &ctx->stmts[i];
            if (st2->kind != STMT_INSN || st2->bits != 64 || !st2->insn_data) continue;
            if (st2->adv.origin != EXT_ORIG_RAW) continue;
            if ((cfg->live_out[i] & XF_ALL) != 0) continue;

            const X86Insn *ins2 = (const X86Insn *)st2->insn_data;
            if (!ins2->mnemonic || ins2->op_count != 2) continue;
            if (ins2->pfx_lock || ins2->pfx_rep || ins2->pfx_osize || ins2->pfx_asize) continue;
            bool is_add = (strcmp(ins2->mnemonic, "add") == 0);
            bool is_sub = (strcmp(ins2->mnemonic, "sub") == 0);
            bool is_or  = (strcmp(ins2->mnemonic, "or") == 0);
            bool is_xor = (strcmp(ins2->mnemonic, "xor") == 0);
            if (!is_add && !is_sub && !is_or && !is_xor) continue;
            if (ins2->ops[0].kind != X86_OP_REG || ins2->ops[1].kind != X86_OP_IMM) continue;
            X86Reg dst = ins2->ops[0].reg;
            if (dst.cls != X86_REG_GP64 && dst.cls != X86_REG_GP32) continue;
            if (dst.num == 4) continue;

            int p1 = find_single_entry_prev_insn(ctx, cfg, i);
            if (p1 < 0) continue;
            const Stmt *st1 = &ctx->stmts[p1];
            if (st1->bits != 64 || st1->adv.origin != EXT_ORIG_RAW || !st1->insn_data) continue;
            const X86Insn *ins1 = (const X86Insn *)st1->insn_data;
            if (!ins1->mnemonic || strcmp(ins1->mnemonic, "mov") != 0 || ins1->op_count != 2) continue;
            if (ins1->pfx_lock || ins1->pfx_rep || ins1->pfx_osize || ins1->pfx_asize) continue;
            if (ins1->ops[0].kind != X86_OP_REG ||
                ins1->ops[0].reg.cls != dst.cls || ins1->ops[0].reg.num != dst.num) continue;
            if (ins1->ops[1].kind != X86_OP_IMM) continue;

            I128 v1, v2;
            if (!eval_pure_int(ctx, st1, ins1->ops[1].imm, &v1) ||
                !eval_pure_int(ctx, st2, ins2->ops[1].imm, &v2)) continue;

            uint64_t u1 = i128_to_u64(v1);
            uint64_t u2 = i128_to_u64(v2);
            uint64_t comb = is_add ? (u1 + u2) : is_sub ? (u1 - u2) : is_or ? (u1 | u2) : (u1 ^ u2);
            if (dst.cls == X86_REG_GP32) comb &= 0xFFFFFFFFULL;

            /* Prefer 32-bit mov if combined value fits unsigned 32-bit */
            X86Reg cand_reg = (comb <= 0xFFFFFFFFULL)
                                  ? (X86Reg){ X86_REG_GP32, dst.num }
                                  : (X86Reg){ X86_REG_GP64, dst.num };
            Expr *ce = expr_make_int(i128_from_u64(comb), st1->loc);
            X86Insn cand;
            memset(&cand, 0, sizeof(cand));
            cand.loc = st1->loc;
            cand.mnemonic = "mov";
            cand.op_count = 2;
            cand.ops[0] = (X86Operand){ .kind = X86_OP_REG, .loc = ins1->ops[0].loc, .reg = cand_reg };
            cand.ops[1] = (X86Operand){ .kind = X86_OP_IMM, .loc = st1->loc, .imm = ce };

            uint64_t measured_sz = 0;
            bool enc_ok = measure_x86_private(ctx, st1, &cand, st1->offset, false, &measured_sz);
            expr_free(ce);

            uint64_t orig_pair = st1->size + st2->size;
            if (!enc_ok || measured_sz >= orig_pair) continue;

            LayoutOverride ov = ov_two((size_t)p1, measured_sz, i, 0);
            uint64_t new_total = 0;
            if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
            if (is_suppressed_at(ctx, st1->module_idx, st1->loc.line, "constant-materialization")) continue;

            int64_t local_saved = (int64_t)(orig_pair - measured_sz);
            int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;

            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

            strbuf_printf(&msg, "`mov %s, 0x%llx` materializes the combined constant directly (RFLAGS are dead). It saves 1 instruction (%lld %s here).",
                          x64_reg_name(cand_reg), (unsigned long long)comb,
                          (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
            strbuf_printf(&act, "mov %s, ... + %s %s, ... (%llu bytes)",
                          x64_reg_name(dst), ins2->mnemonic, x64_reg_name(dst), (unsigned long long)orig_pair);
            strbuf_printf(&can, "mov %s, 0x%llx (%llu bytes)",
                          x64_reg_name(cand_reg), (unsigned long long)comb, (unsigned long long)measured_sz);
            strbuf_printf(&evs, "single-entry constant pair evaluates to 0x%llx; all RFLAGS are proven dead after `%s`",
                          (unsigned long long)comb, ins2->mnemonic);
            format_cost_scope(&cs, 1, local_saved, orig_pair, measured_sz, img_saved);

            report_push(out, (AdviseFinding){
                .rule_id = "constant-materialization",
                .kind = ADV_PROVEN,
                .module_idx = st1->module_idx,
                .loc = st1->loc,
                .stmt_start = (size_t)p1,
                .stmt_end = i,
                .local_bytes_saved = local_saved,
                .local_insns_saved = 1,
                .image_bytes_saved = img_saved,
                .alignment_absorbed = (img_saved == 0),
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
        }
    }
}

/* ==== Tier 3 Intent / Conditional Rules (`--intent` only) ==== */

/* Rule 12: `paired-memory` (AArch64, intent — normal-memory & CPU-dependent performance) */
static void check_paired_memory(const AsmContext *ctx, const ByteBuf *bin,
                                const CfgInfo *cfg, const AdviseOptions *opts,
                                AdviseReport *out) {
    if (ctx->arch != ARCH_AARCH64) return;
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "paired-memory")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *s2 = &ctx->stmts[i];
        if (s2->kind != STMT_INSN || !s2->insn_data || s2->adv.origin != EXT_ORIG_RAW) continue;
        const A64Insn *ins2 = (const A64Insn *)s2->insn_data;
        if (!ins2->mnemonic || ins2->op_count != 2) continue;
        bool is_ldr = (strcmp(ins2->mnemonic, "ldr") == 0);
        bool is_str = (strcmp(ins2->mnemonic, "str") == 0);
        if (!is_ldr && !is_str) continue;
        if (ins2->ops[0].kind != A64_OP_REG || ins2->ops[1].kind != A64_OP_MEM) continue;
        if (ins2->ops[1].mem_mode != A64_MEM_OFFSET) continue;

        int p1 = find_single_entry_prev_insn(ctx, cfg, i);
        if (p1 < 0) continue;
        const Stmt *s1 = &ctx->stmts[p1];
        if (s1->adv.origin != EXT_ORIG_RAW || !s1->insn_data) continue;
        const A64Insn *ins1 = (const A64Insn *)s1->insn_data;
        if (!ins1->mnemonic || strcmp(ins1->mnemonic, ins2->mnemonic) != 0 || ins1->op_count != 2) continue;
        if (ins1->ops[0].kind != A64_OP_REG || ins1->ops[1].kind != A64_OP_MEM) continue;
        if (ins1->ops[1].mem_mode != A64_MEM_OFFSET) continue;

        A64Reg r1 = ins1->ops[0].reg, r2 = ins2->ops[0].reg;
        A64Reg b1 = ins1->ops[1].base, b2 = ins2->ops[1].base;
        if (r1.cls != r2.cls || (r1.cls != A64_REG_X && r1.cls != A64_REG_W)) continue;
        if (r1.num > 30 || r2.num > 30) continue;
        if (b1.cls != b2.cls || b1.num != b2.num) continue;
        if (is_ldr && r1.num == r2.num) continue; /* ldp Rt1==Rt2 is UNPREDICTABLE */
        if (is_ldr && b1.cls == A64_REG_X && r1.num == b1.num) continue; /* first load clobbers base */

        I128 o1 = i128_from_i64(0), o2 = i128_from_i64(0);
        if (ins1->ops[1].offset && !eval_pure_int(ctx, s1, ins1->ops[1].offset, &o1)) continue;
        if (ins2->ops[1].offset && !eval_pure_int(ctx, s2, ins2->ops[1].offset, &o2)) continue;
        if (!i128_fits_i64(o1) || !i128_fits_i64(o2)) continue;
        int64_t off1 = i128_to_i64(o1);
        int64_t off2 = i128_to_i64(o2);
        int64_t elem = (r1.cls == A64_REG_X) ? 8 : 4;
        if (off2 != off1 + elem) continue;
        if ((off1 % elem) != 0) continue;
        int64_t scaled = off1 / elem;
        if (scaled < -64 || scaled > 63) continue;

        /* Verify `ldp`/`stp` encodes via active AArch64 encoder */
        Expr *oe = (off1 != 0) ? expr_make_int(i128_from_i64(off1), s1->loc) : NULL;
        A64Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = s1->loc;
        cand.mnemonic = is_ldr ? "ldp" : "stp";
        cand.op_count = 3;
        cand.ops[0] = (A64Operand){ .kind = A64_OP_REG, .loc = ins1->ops[0].loc, .reg = r1 };
        cand.ops[1] = (A64Operand){ .kind = A64_OP_REG, .loc = ins2->ops[0].loc, .reg = r2 };
        cand.ops[2] = (A64Operand){ .kind = A64_OP_MEM, .loc = ins1->ops[1].loc,
                                    .mem_mode = A64_MEM_OFFSET, .base = b1, .offset = oe };

        uint64_t measured_sz = 0;
        bool enc_ok = measure_a64_private(ctx, s1, &cand, s1->offset, &measured_sz);
        expr_free(oe);
        if (!enc_ok) continue;

        LayoutOverride ov = ov_two((size_t)p1, measured_sz, i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, s1->module_idx, s1->loc.line, "paired-memory")) continue;

        char sr1[16], sr2[16], sb[16], mems[48];
        a64_reg_name(r1, sr1, sizeof(sr1));
        a64_reg_name(r2, sr2, sizeof(sr2));
        a64_reg_name(b1, sb, sizeof(sb));
        if (off1 == 0) snprintf(mems, sizeof(mems), "[%s]", sb);
        else snprintf(mems, sizeof(mems), "[%s, #%lld]", sb, (long long)off1);

        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "Adjacent %s at `%s` and `[%s, #%lld]` can be written `%s %s, %s, %s` to save 1 instruction (4 bytes here) if this is normal (non-MMIO) memory; performance is CPU-dependent.",
                      is_ldr ? "loads" : "stores", mems, sb, (long long)off2,
                      is_ldr ? "ldp" : "stp", sr1, sr2, mems);
        strbuf_printf(&act, "%s %s, %s + %s %s, [%s, #%lld] (8 bytes)",
                      ins1->mnemonic, sr1, mems, ins2->mnemonic, sr2, sb, (long long)off2);
        strbuf_printf(&can, "%s %s, %s, %s (4 bytes, code-size choice)", is_ldr ? "ldp" : "stp", sr1, sr2, mems);
        strbuf_append(&evs, "single-entry adjacent accesses on same base; merging changes access/fault granularity and is only valid on normal memory (microarchitectural throughput varies by CPU)");
        format_cost_scope(&cs, 1, 4, 8, 4, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "paired-memory",
            .kind = ADV_INTENT,
            .module_idx = s1->module_idx,
            .loc = s1->loc,
            .stmt_start = (size_t)p1,
            .stmt_end = i,
            .local_bytes_saved = 4,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* Rule 13: `indexed-memory` (AArch64, intent — fault-time base state & CPU-dependent performance) */
static bool is_a64_basic_mem_mnem(const char *m) {
    return m && (strcmp(m, "ldr") == 0 || strcmp(m, "str") == 0 ||
                 strcmp(m, "ldrb") == 0 || strcmp(m, "strb") == 0 ||
                 strcmp(m, "ldrh") == 0 || strcmp(m, "strh") == 0);
}

static bool a64_extract_base_bump(const AsmContext *ctx, const Stmt *st, const A64Insn *ins,
                                  A64Reg *out_base, int64_t *out_delta) {
    if (!ins->mnemonic || ins->op_count != 3) return false;
    bool is_add = (strcmp(ins->mnemonic, "add") == 0);
    bool is_sub = (strcmp(ins->mnemonic, "sub") == 0);
    if (!is_add && !is_sub) return false;
    if (ins->ops[0].kind != A64_OP_REG || ins->ops[1].kind != A64_OP_REG ||
        ins->ops[2].kind != A64_OP_IMM) return false;
    A64Reg b = ins->ops[0].reg;
    if (b.cls != ins->ops[1].reg.cls || b.num != ins->ops[1].reg.num) return false;
    if (!((b.cls == A64_REG_X && b.num <= 30) || b.cls == A64_REG_SP)) return false;

    I128 iv;
    if (!eval_pure_int(ctx, st, ins->ops[2].imm, &iv) || !i128_fits_i64(iv)) return false;
    int64_t d = i128_to_i64(iv);
    if (is_sub) d = -d;
    if (d == 0 || d < -256 || d > 255) return false;
    *out_base = b;
    *out_delta = d;
    return true;
}

static void check_indexed_memory(const AsmContext *ctx, const ByteBuf *bin,
                                 const CfgInfo *cfg, const AdviseOptions *opts,
                                 AdviseReport *out) {
    if (ctx->arch != ARCH_AARCH64) return;
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "indexed-memory")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *s2 = &ctx->stmts[i];
        if (s2->kind != STMT_INSN || !s2->insn_data || s2->adv.origin != EXT_ORIG_RAW) continue;
        int p1 = find_single_entry_prev_insn(ctx, cfg, i);
        if (p1 < 0) continue;
        const Stmt *s1 = &ctx->stmts[p1];
        if (s1->adv.origin != EXT_ORIG_RAW || !s1->insn_data) continue;

        const A64Insn *ins1 = (const A64Insn *)s1->insn_data;
        const A64Insn *ins2 = (const A64Insn *)s2->insn_data;

        bool is_post = false;
        const A64Insn *mem_ins = NULL;
        const Stmt *mem_st = NULL;
        A64Reg bump_base;
        int64_t delta = 0;

        if (is_a64_basic_mem_mnem(ins1->mnemonic) && ins1->op_count == 2 &&
            a64_extract_base_bump(ctx, s2, ins2, &bump_base, &delta)) {
            is_post = true;
            mem_ins = ins1;
            mem_st = s1;
        } else if (is_a64_basic_mem_mnem(ins2->mnemonic) && ins2->op_count == 2 &&
                   a64_extract_base_bump(ctx, s1, ins1, &bump_base, &delta)) {
            is_post = false;
            mem_ins = ins2;
            mem_st = s2;
        } else {
            continue;
        }

        if (mem_ins->ops[0].kind != A64_OP_REG || mem_ins->ops[1].kind != A64_OP_MEM) continue;
        if (mem_ins->ops[1].mem_mode != A64_MEM_OFFSET) continue;
        if (mem_ins->ops[1].base.cls != bump_base.cls || mem_ins->ops[1].base.num != bump_base.num) continue;
        if (mem_ins->ops[1].offset) {
            I128 ov0;
            if (!eval_pure_int(ctx, mem_st, mem_ins->ops[1].offset, &ov0) || !i128_is_zero(ov0)) continue;
        }
        /* Writeback with Rt == base is UNPREDICTABLE on AArch64 */
        if (bump_base.cls == A64_REG_X && mem_ins->ops[0].reg.num == bump_base.num &&
            (mem_ins->ops[0].reg.cls == A64_REG_X || mem_ins->ops[0].reg.cls == A64_REG_W)) {
            continue;
        }

        Expr *de = expr_make_int(i128_from_i64(delta), s1->loc);
        A64Insn cand;
        memset(&cand, 0, sizeof(cand));
        cand.loc = s1->loc;
        cand.mnemonic = mem_ins->mnemonic;
        cand.op_count = 2;
        cand.ops[0] = mem_ins->ops[0];
        cand.ops[1] = (A64Operand){
            .kind = A64_OP_MEM,
            .loc = mem_ins->ops[1].loc,
            .mem_mode = is_post ? A64_MEM_POST : A64_MEM_PRE,
            .base = bump_base,
            .offset = de,
        };
        uint64_t measured_sz = 0;
        bool enc_ok = measure_a64_private(ctx, s1, &cand, s1->offset, &measured_sz);
        expr_free(de);
        if (!enc_ok) continue;

        LayoutOverride ov = ov_two((size_t)p1, measured_sz, i, 0);
        uint64_t new_total = 0;
        if (!simulate_disposable_layout(ctx, &ov, NULL, &new_total)) continue;
        if (is_suppressed_at(ctx, s1->module_idx, s1->loc.line, "indexed-memory")) continue;

        char srt[16], sb[16], cspell[64];
        a64_reg_name(mem_ins->ops[0].reg, srt, sizeof(srt));
        a64_reg_name(bump_base, sb, sizeof(sb));
        if (is_post) {
            snprintf(cspell, sizeof(cspell), "%s %s, [%s], #%lld",
                     mem_ins->mnemonic, srt, sb, (long long)delta);
        } else {
            snprintf(cspell, sizeof(cspell), "%s %s, [%s, #%lld]!",
                     mem_ins->mnemonic, srt, sb, (long long)delta);
        }

        int64_t img_saved = (int64_t)bin->len - (int64_t)new_total;
        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "Pointer update and `%s` can be written `%s` to save 1 instruction (4 bytes here) if fault-time base state is not relied on; performance is CPU-dependent.",
                      mem_ins->mnemonic, cspell);
        strbuf_printf(&act, "%s + %s on base `%s` (8 bytes)", ins1->mnemonic, ins2->mnemonic, sb);
        strbuf_printf(&can, "%s (4 bytes, code-size choice)", cspell);
        strbuf_append(&evs, "single-entry base update + zero-offset access within imm9 [-256, 255]; writeback alters exception-time register state and varies across microarchitectures");
        format_cost_scope(&cs, 1, 4, 8, 4, img_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "indexed-memory",
            .kind = ADV_INTENT,
            .module_idx = s1->module_idx,
            .loc = s1->loc,
            .stmt_start = (size_t)p1,
            .stmt_end = i,
            .local_bytes_saved = 4,
            .local_insns_saved = 1,
            .image_bytes_saved = img_saved,
            .alignment_absorbed = (img_saved == 0),
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* Rule 14: `tail-call` (Both, intent — ABI & stack/LR assumptions) */
static void check_tail_call(const AsmContext *ctx, const CfgInfo *cfg,
                            const AdviseOptions *opts, AdviseReport *out) {
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "tail-call")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *rs = &ctx->stmts[i];
        if (rs->kind != STMT_INSN || !rs->insn_data || !cfg->effects[i].is_ret) continue;
        if (rs->adv.origin != EXT_ORIG_RAW) continue;

        /* Check preceding statement directly (calls have escapes=true so scan labels manually) */
        if (i == 0 || cfg->in_branches[i] > 0) continue;
        int ci = -1;
        for (size_t k = i; k > 0; k--) {
            size_t p = k - 1;
            const Stmt *st = &ctx->stmts[p];
            if (st->kind == STMT_CONST_ANCHOR) continue;
            if (st->kind == STMT_LABEL) {
                int sid = st->sym_idx;
                if (sid < 0 || ctx->syms[sid].kind != SYM_PRIVATE_LABEL || cfg->in_branches[p] > 0) break;
                continue;
            }
            if (st->kind == STMT_INSN) { ci = (int)p; break; }
            break;
        }
        if (ci < 0) continue;

        const Stmt *cs_st = &ctx->stmts[ci];
        if (!cfg->effects[ci].is_call || !cfg->effects[ci].branch_target) continue;
        if (cs_st->adv.origin != EXT_ORIG_RAW) continue;
        if (is_suppressed_at(ctx, cs_st->module_idx, cs_st->loc.line, "tail-call")) continue;

        char tname[64];
        format_target_expr(cfg->effects[ci].branch_target, tname, sizeof(tname));

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        if (ctx->arch == ARCH_X86) {
            strbuf_printf(&msg, "`call %s` is immediately followed by `ret`. If `%s` shares this ABI and stack alignment, `jmp %s` avoids the return hop and saves `ret` (%llu byte here).",
                          tname, tname, tname, (unsigned long long)rs->size);
            strbuf_printf(&act, "call %s + ret (%llu bytes)", tname, (unsigned long long)(cs_st->size + rs->size));
            strbuf_printf(&can, "jmp %s (requires compatible ABI and stack state)", tname);
            strbuf_append(&evs, "direct `call` immediately precedes `ret` with no intervening label; replacing with `jmp` changes stack return-address slot and ABI behavior");
            strbuf_printf(&cs, "intent question: removes `ret` (%llu byte) and return hop if ABI permits", (unsigned long long)rs->size);
        } else {
            strbuf_printf(&msg, "`bl %s` is immediately followed by `ret`. If `x30` already holds the caller's return address and `%s` shares this ABI, `b %s` saves 1 instruction (4 bytes here).",
                          tname, tname, tname);
            strbuf_printf(&act, "bl %s + ret (8 bytes)", tname);
            strbuf_printf(&can, "b %s (4 bytes, requires compatible ABI and live caller LR)", tname);
            strbuf_append(&evs, "direct `bl` immediately precedes `ret` with no intervening label; replacing with `b` preserves caller `x30` instead of overwriting it");
            strbuf_append(&cs, "intent question: removes `ret` (4 bytes) and return hop if ABI permits");
        }

        report_push(out, (AdviseFinding){
            .rule_id = "tail-call",
            .kind = ADV_INTENT,
            .module_idx = cs_st->module_idx,
            .loc = cs_st->loc,
            .stmt_start = (size_t)ci,
            .stmt_end = i,
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* Rule 15: `leaf-frame` (Both, intent — unwinding/ABI frame-pointer retention) */
static void check_leaf_frame(const AsmContext *ctx, const CfgInfo *cfg,
                             const AdviseOptions *opts, AdviseReport *out) {
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "leaf-frame")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *lbl = &ctx->stmts[i];
        if (lbl->kind != STMT_LABEL) continue;
        int sid = lbl->sym_idx;
        if (sid < 0 || (size_t)sid >= ctx->sym_len || ctx->syms[sid].kind != SYM_LABEL) continue;

        int first = next_insn_idx(ctx, i + 1);
        if (first < 0) continue;
        const Stmt *f0 = &ctx->stmts[first];
        if (f0->bits != 64 || f0->adv.origin != EXT_ORIG_RAW || !f0->insn_data) continue;

        if (ctx->arch == ARCH_X86) {
            /* Match: push rbp; mov rbp, rsp ... pop rbp; ret */
            const X86Insn *p0 = (const X86Insn *)f0->insn_data;
            if (!p0->mnemonic || strcmp(p0->mnemonic, "push") != 0 || p0->op_count != 1 ||
                p0->ops[0].kind != X86_OP_REG || p0->ops[0].reg.cls != X86_REG_GP64 ||
                p0->ops[0].reg.num != 5) continue;
            int second = next_insn_idx(ctx, (size_t)first + 1);
            if (second < 0 || find_single_entry_prev_insn(ctx, cfg, (size_t)second) != first) continue;
            const Stmt *f1 = &ctx->stmts[second];
            if (f1->adv.origin != EXT_ORIG_RAW || !f1->insn_data) continue;
            const X86Insn *p1 = (const X86Insn *)f1->insn_data;
            if (!p1->mnemonic || strcmp(p1->mnemonic, "mov") != 0 || p1->op_count != 2 ||
                p1->ops[0].kind != X86_OP_REG || p1->ops[0].reg.cls != X86_REG_GP64 || p1->ops[0].reg.num != 5 ||
                p1->ops[1].kind != X86_OP_REG || p1->ops[1].reg.cls != X86_REG_GP64 || p1->ops[1].reg.num != 4) {
                continue;
            }

            /* Scan bounded leaf body (<= 48 statements) up to matching `pop rbp; ret` */
            bool clean_leaf = false;
            size_t epi_idx = 0;
            uint64_t frame_bytes = f0->size + f1->size;
            for (size_t k = (size_t)second + 1; k < ctx->stmt_len && k < (size_t)second + 48; k++) {
                const Stmt *sk = &ctx->stmts[k];
                if (sk->kind == STMT_LABEL) {
                    if (sk->sym_idx >= 0 && ctx->syms[sk->sym_idx].kind == SYM_LABEL) break;
                    continue;
                }
                if (sk->kind == STMT_CONST_ANCHOR) continue;
                if (sk->kind != STMT_INSN || !sk->insn_data) break;

                const X86Insn *ik = (const X86Insn *)sk->insn_data;
                if (ik->mnemonic && strcmp(ik->mnemonic, "pop") == 0 && ik->op_count == 1 &&
                    ik->ops[0].kind == X86_OP_REG && ik->ops[0].reg.cls == X86_REG_GP64 &&
                    ik->ops[0].reg.num == 5) {
                    int nx = next_insn_idx(ctx, k + 1);
                    if (nx >= 0 && cfg->effects[nx].is_ret &&
                        find_single_entry_prev_insn(ctx, cfg, (size_t)nx) == (int)k) {
                        clean_leaf = true;
                        epi_idx = (size_t)nx;
                        frame_bytes += sk->size;
                    }
                    break;
                }
                /* Reject calls, returns, escapes, or any rbp(5)/rsp(4) use in body */
                if (cfg->effects[k].escapes || cfg->effects[k].is_call || cfg->effects[k].is_ret) break;
                if ((cfg->effects[k].reg_read & ((1u << 4) | (1u << 5))) != 0) break;
                if ((cfg->effects[k].reg_write_full & ((1u << 4) | (1u << 5))) != 0) break;
            }
            if (!clean_leaf) continue;
            if (is_suppressed_at(ctx, f0->module_idx, f0->loc.line, "leaf-frame")) continue;

            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);
            strbuf_printf(&msg, "Leaf function `%s` sets up `rbp` without making calls or touching the stack frame. If frame-pointer unwinding is not required, omitting prologue/epilogue saves 3 instructions (%llu bytes here).",
                          ctx->syms[sid].name, (unsigned long long)frame_bytes);
            strbuf_printf(&act, "push rbp; mov rbp, rsp ... pop rbp (%llu bytes)", (unsigned long long)frame_bytes);
            strbuf_append(&can, "omit leaf frame pointer setup/teardown if ABI/unwinding allows");
            strbuf_append(&evs, "bounded scan from function entry to `pop rbp; ret` found no calls, syscalls, or `rbp`/`rsp` uses");
            strbuf_printf(&cs, "intent question: -3 instructions (-%llu bytes) if frame pointer is not required", (unsigned long long)frame_bytes);

            report_push(out, (AdviseFinding){
                .rule_id = "leaf-frame",
                .kind = ADV_INTENT,
                .module_idx = f0->module_idx,
                .loc = f0->loc,
                .stmt_start = (size_t)first,
                .stmt_end = epi_idx,
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
        } else {
            /* AArch64: stp x29, x30, [sp, #-N]! (+ optional mov x29, sp) ... ldp x29, x30, [sp], #N; ret */
            const A64Insn *p0 = (const A64Insn *)f0->insn_data;
            if (!p0->mnemonic || strcmp(p0->mnemonic, "stp") != 0 || p0->op_count != 3) continue;
            if (p0->ops[0].kind != A64_OP_REG || p0->ops[0].reg.cls != A64_REG_X || p0->ops[0].reg.num != 29 ||
                p0->ops[1].kind != A64_OP_REG || p0->ops[1].reg.cls != A64_REG_X || p0->ops[1].reg.num != 30 ||
                p0->ops[2].kind != A64_OP_MEM || p0->ops[2].mem_mode != A64_MEM_PRE ||
                p0->ops[2].base.cls != A64_REG_SP) continue;
            I128 pro_off;
            if (!eval_pure_int(ctx, f0, p0->ops[2].offset, &pro_off) || !i128_fits_i64(pro_off)) continue;
            int64_t frame_sz = -i128_to_i64(pro_off);
            if (frame_sz <= 0) continue;

            size_t body_start = (size_t)first + 1;
            int frame_insns = 2; /* stp + ldp */
            int nx1 = next_insn_idx(ctx, body_start);
            if (nx1 >= 0 && find_single_entry_prev_insn(ctx, cfg, (size_t)nx1) == first) {
                const A64Insn *p1 = (const A64Insn *)ctx->stmts[nx1].insn_data;
                if (p1 && p1->mnemonic && strcmp(p1->mnemonic, "mov") == 0 && p1->op_count == 2 &&
                    p1->ops[0].kind == A64_OP_REG && p1->ops[0].reg.cls == A64_REG_X && p1->ops[0].reg.num == 29 &&
                    p1->ops[1].kind == A64_OP_REG && p1->ops[1].reg.cls == A64_REG_SP) {
                    body_start = (size_t)nx1 + 1;
                    frame_insns = 3;
                }
            }

            bool clean_leaf = false;
            size_t epi_idx = 0;
            uint32_t frame_regs = (1u << 29) | (1u << 30) | (1u << 31);
            for (size_t k = body_start; k < ctx->stmt_len && k < body_start + 48; k++) {
                const Stmt *sk = &ctx->stmts[k];
                if (sk->kind == STMT_LABEL) {
                    if (sk->sym_idx >= 0 && ctx->syms[sk->sym_idx].kind == SYM_LABEL) break;
                    continue;
                }
                if (sk->kind == STMT_CONST_ANCHOR) continue;
                if (sk->kind != STMT_INSN || !sk->insn_data) break;

                const A64Insn *ik = (const A64Insn *)sk->insn_data;
                if (ik->mnemonic && strcmp(ik->mnemonic, "ldp") == 0 && ik->op_count == 3 &&
                    ik->ops[0].kind == A64_OP_REG && ik->ops[0].reg.cls == A64_REG_X && ik->ops[0].reg.num == 29 &&
                    ik->ops[1].kind == A64_OP_REG && ik->ops[1].reg.cls == A64_REG_X && ik->ops[1].reg.num == 30 &&
                    ik->ops[2].kind == A64_OP_MEM && ik->ops[2].mem_mode == A64_MEM_POST &&
                    ik->ops[2].base.cls == A64_REG_SP) {
                    I128 ep_off;
                    if (eval_pure_int(ctx, sk, ik->ops[2].offset, &ep_off) &&
                        i128_fits_i64(ep_off) && i128_to_i64(ep_off) == frame_sz) {
                        int nret = next_insn_idx(ctx, k + 1);
                        if (nret >= 0 && cfg->effects[nret].is_ret &&
                            find_single_entry_prev_insn(ctx, cfg, (size_t)nret) == (int)k) {
                            clean_leaf = true;
                            epi_idx = (size_t)nret;
                        }
                    }
                    break;
                }
                if (cfg->effects[k].escapes || cfg->effects[k].is_call || cfg->effects[k].is_ret) break;
                if ((cfg->effects[k].reg_read & frame_regs) != 0) break;
                if ((cfg->effects[k].reg_write_full & frame_regs) != 0) break;
            }
            if (!clean_leaf) continue;
            if (is_suppressed_at(ctx, f0->module_idx, f0->loc.line, "leaf-frame")) continue;

            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);
            strbuf_printf(&msg, "Leaf function `%s` saves `x29`/`x30` without making calls or using the stack frame. If frame-pointer unwinding is not required, omitting the frame saves %d instructions (%d bytes here).",
                          ctx->syms[sid].name, frame_insns, frame_insns * 4);
            strbuf_printf(&act, "stp x29, x30, [sp, #-%lld]! ... ldp x29, x30, [sp], #%lld (%d bytes)",
                          (long long)frame_sz, (long long)frame_sz, frame_insns * 4);
            strbuf_append(&can, "omit leaf frame setup/teardown if ABI/unwinding allows");
            strbuf_append(&evs, "bounded scan from function entry to matching `ldp x29, x30` + `ret` found no calls, syscalls, or `x29`/`x30`/`sp` uses");
            strbuf_printf(&cs, "intent question: -%d instructions (-%d bytes) if frame pointer is not required",
                          frame_insns, frame_insns * 4);

            report_push(out, (AdviseFinding){
                .rule_id = "leaf-frame",
                .kind = ADV_INTENT,
                .module_idx = f0->module_idx,
                .loc = f0->loc,
                .stmt_start = (size_t)first,
                .stmt_end = epi_idx,
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
        }
    }
}

/* Rule 16: `loop-backedge` (Both, intent — 2 branches/iter top-tested loop vs guarded bottom-tested) */
static void check_loop_backedge(const AsmContext *ctx, const CfgInfo *cfg,
                                const AdviseOptions *opts, AdviseReport *out) {
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "loop-backedge")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || !cfg->effects[i].is_uncond_branch) continue;
        int head = cfg->succ0[i];
        if (head < 0 || (size_t)head >= i) continue; /* must be backward jump */

        /* Check if header starts with (optional test/cmp +) conditional branch exiting past i */
        int h0 = next_insn_idx(ctx, (size_t)head);
        if (h0 < 0 || (size_t)h0 >= i) continue;
        int br = -1;
        if (cfg->effects[h0].is_cond_branch) {
            br = h0;
        } else {
            int h1 = next_insn_idx(ctx, (size_t)h0 + 1);
            if (h1 >= 0 && (size_t)h1 < i && cfg->effects[h1].is_cond_branch) {
                br = h1;
            }
        }
        if (br < 0) continue;
        int exit_tgt = cfg->succ1[br];
        if (exit_tgt <= (int)i) continue; /* conditional branch exits past backedge */

        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "loop-backedge")) continue;

        int hdr_line = ctx->stmts[h0].loc.line;
        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "Loop backedge jumps unconditionally back to the header test at line %d (2 branches per iteration). If this loop is hot, guarding entry and using a bottom-tested `repeat ... until` executes 1 branch per iteration.",
                      hdr_line);
        strbuf_printf(&act, "top-tested loop: header exit branch (line %d) + unconditional backedge (line %d)",
                      ctx->stmts[br].loc.line, st->loc.line);
        strbuf_append(&can, "guarded bottom-tested loop (`if ... then repeat ... until ... end`)");
        strbuf_append(&evs, "unconditional backward branch targets a loop header whose exit test branches past this jump");
        strbuf_append(&cs, "intent question: trades duplicated entry guard (code size) for 1 fewer executed branch per iteration");

        report_push(out, (AdviseFinding){
            .rule_id = "loop-backedge",
            .kind = ADV_INTENT,
            .module_idx = st->module_idx,
            .loc = st->loc,
            .stmt_start = (size_t)head,
            .stmt_end = i,
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* Helper: identify a simple backward loop (head..backedge, <= max_insns, no calls) */
static bool is_simple_loop_region(const AsmContext *ctx, const CfgInfo *cfg,
                                  size_t head, size_t backedge, int max_insns,
                                  bool allow_internal_branches, int *out_insn_count) {
    if (head >= backedge) return false;
    int icount = 0;
    for (size_t k = head; k <= backedge; k++) {
        const Stmt *sk = &ctx->stmts[k];
        if (sk->kind == STMT_LABEL || sk->kind == STMT_CONST_ANCHOR) continue;
        if (sk->kind != STMT_INSN) return false;
        icount++;
        if (icount > max_insns) return false;
        const InsnEffect *ef = &cfg->effects[k];
        if (ef->is_call || ef->is_ret || ef->escapes) return false;
        if (k < backedge && !allow_internal_branches && (ef->is_cond_branch || ef->is_uncond_branch)) {
            return false;
        }
    }
    if (out_insn_count) *out_insn_count = icount;
    return icount >= 2;
}

/* Rule 17: `accumulator-chain` (Both, intent — serial arithmetic dependency across loop) */
static void check_accumulator_chain(const AsmContext *ctx, const CfgInfo *cfg,
                                    const AdviseOptions *opts, AdviseReport *out) {
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "accumulator-chain")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *be = &ctx->stmts[i];
        if (be->kind != STMT_INSN) continue;
        int head = -1;
        if (cfg->effects[i].is_cond_branch && cfg->succ1[i] >= 0 && (size_t)cfg->succ1[i] < i) {
            head = cfg->succ1[i];
        } else if (cfg->effects[i].is_uncond_branch && cfg->succ0[i] >= 0 && (size_t)cfg->succ0[i] < i) {
            head = cfg->succ0[i];
        }
        if (head < 0) continue;

        int icount = 0;
        if (!is_simple_loop_region(ctx, cfg, (size_t)head, i, 32, true, &icount)) continue;

        /* Count non-immediate associative updates (reg-reg add/xor/or/and) per destination reg */
        int counts[31] = { 0 };
        const char *op_name[31] = { 0 };
        size_t first_line_idx[31] = { 0 };
        bool clobbered_non_acc[31] = { 0 };

        for (size_t k = (size_t)head; k < i; k++) {
            const Stmt *sk = &ctx->stmts[k];
            if (sk->kind != STMT_INSN || !sk->insn_data) continue;
            if (ctx->arch == ARCH_X86) {
                const X86Insn *ins = (const X86Insn *)sk->insn_data;
                if (!ins->mnemonic) continue;
                bool is_assoc = (strcmp(ins->mnemonic, "add") == 0 || strcmp(ins->mnemonic, "xor") == 0 ||
                                 strcmp(ins->mnemonic, "or") == 0 || strcmp(ins->mnemonic, "and") == 0);
                if (is_assoc && ins->op_count == 2 &&
                    ins->ops[0].kind == X86_OP_REG && ins->ops[0].reg.cls == X86_REG_GP64 &&
                    ins->ops[0].reg.num != 4 &&
                    (ins->ops[1].kind == X86_OP_REG || ins->ops[1].kind == X86_OP_MEM)) {
                    int r = ins->ops[0].reg.num;
                    if (!op_name[r]) { op_name[r] = ins->mnemonic; first_line_idx[r] = k; }
                    if (strcmp(op_name[r], ins->mnemonic) == 0) counts[r]++;
                    else clobbered_non_acc[r] = true;
                } else {
                    uint32_t w = cfg->effects[k].reg_write_full;
                    for (int r = 0; r < 16; r++) if (w & (1u << r)) clobbered_non_acc[r] = true;
                }
            } else {
                const A64Insn *ins = (const A64Insn *)sk->insn_data;
                if (!ins->mnemonic) continue;
                bool is_assoc = (strcmp(ins->mnemonic, "add") == 0 || strcmp(ins->mnemonic, "eor") == 0 ||
                                 strcmp(ins->mnemonic, "orr") == 0 || strcmp(ins->mnemonic, "and") == 0);
                if (is_assoc && ins->op_count == 3 &&
                    ins->ops[0].kind == A64_OP_REG && ins->ops[0].reg.cls == A64_REG_X && ins->ops[0].reg.num <= 30 &&
                    ins->ops[1].kind == A64_OP_REG && ins->ops[1].reg.cls == A64_REG_X &&
                    ins->ops[1].reg.num == ins->ops[0].reg.num &&
                    ins->ops[2].kind == A64_OP_REG) {
                    int r = (int)ins->ops[0].reg.num;
                    if (!op_name[r]) { op_name[r] = ins->mnemonic; first_line_idx[r] = k; }
                    if (strcmp(op_name[r], ins->mnemonic) == 0) counts[r]++;
                    else clobbered_non_acc[r] = true;
                } else {
                    uint32_t w = cfg->effects[k].reg_write_full;
                    for (int r = 0; r < 31; r++) if (w & (1u << r)) clobbered_non_acc[r] = true;
                }
            }
        }

        int max_r = (ctx->arch == ARCH_X86) ? 16 : 31;
        for (int r = 0; r < max_r; r++) {
            if (counts[r] >= 2 && !clobbered_non_acc[r]) {
                const Stmt *fs = &ctx->stmts[first_line_idx[r]];
                if (is_suppressed_at(ctx, fs->module_idx, fs->loc.line, "accumulator-chain")) continue;
                char rname[16];
                if (ctx->arch == ARCH_X86) snprintf(rname, sizeof(rname), "%s", x64_reg64_lower(r));
                else snprintf(rname, sizeof(rname), "x%d", r);

                StrBuf msg, act, can, evs, cs;
                strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

                strbuf_printf(&msg, "Register `%s` carries a %d-step serial `%s` dependency chain in this loop. On out-of-order CPUs, splitting across independent accumulators can expose ILP if spare registers are available.",
                              rname, counts[r], op_name[r]);
                strbuf_printf(&act, "%d serial `%s` updates into `%s` per iteration", counts[r], op_name[r], rname);
                strbuf_printf(&can, "accumulate into 2+ independent registers and combine after the loop (requires spare register and CPU benefit check)");
                strbuf_printf(&evs, "call-free backward loop carries %d `%s` updates on `%s` without resetting it",
                              counts[r], op_name[r], rname);
                strbuf_append(&cs, "intent question: microarchitectural ILP vs. register pressure and code size");

                report_push(out, (AdviseFinding){
                    .rule_id = "accumulator-chain",
                    .kind = ADV_INTENT,
                    .module_idx = fs->module_idx,
                    .loc = fs->loc,
                    .stmt_start = first_line_idx[r],
                    .stmt_end = i,
                    .message = msg.data,
                    .actual_text = act.data,
                    .candidate_text = can.data,
                    .evidence_text = evs.data,
                    .cost_scope_text = cs.data,
                });
                break; /* report primary chain per loop */
            }
        }
    }
}

/* Rule 18: `vectorization` (Both, intent — straight-line scalar unit-stride memory loop) */
static void check_vectorization(const AsmContext *ctx, const CfgInfo *cfg,
                                const AdviseOptions *opts, AdviseReport *out) {
    if (!opts || !opts->include_intent) return;
    if (is_rule_hidden(opts, "vectorization")) return;

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *be = &ctx->stmts[i];
        if (be->kind != STMT_INSN) continue;
        int head = -1;
        if (cfg->effects[i].is_cond_branch && cfg->succ1[i] >= 0 && (size_t)cfg->succ1[i] < i) {
            head = cfg->succ1[i];
        } else {
            continue; /* bottom-tested straight-line loop */
        }

        int icount = 0;
        if (!is_simple_loop_region(ctx, cfg, (size_t)head, i, 24, false, &icount)) continue;

        bool has_mem = false;
        bool has_ptr_bump = false;
        bool has_cnt_dec = false;
        uint32_t mem_bases = 0;

        for (size_t k = (size_t)head; k < i; k++) {
            const Stmt *sk = &ctx->stmts[k];
            if (sk->kind != STMT_INSN || !sk->insn_data) continue;
            if (cfg->effects[k].is_mem_load || cfg->effects[k].is_mem_store) {
                has_mem = true;
                if (ctx->arch == ARCH_X86) {
                    const X86Insn *ins = (const X86Insn *)sk->insn_data;
                    for (int op = 0; op < ins->op_count; op++) {
                        if (ins->ops[op].kind == X86_OP_MEM) mem_bases |= x86_reg_bit(ins->ops[op].base);
                    }
                } else {
                    const A64Insn *ins = (const A64Insn *)sk->insn_data;
                    for (int op = 0; op < ins->op_count; op++) {
                        if (ins->ops[op].kind == A64_OP_MEM) mem_bases |= a64_reg_bit(ins->ops[op].base);
                    }
                }
            }
            /* Check for pointer increment (add base, small imm) and counter decrement (sub/subs cnt, 1) */
            if (ctx->arch == ARCH_X86) {
                const X86Insn *ins = (const X86Insn *)sk->insn_data;
                if (ins->mnemonic && ins->op_count == 2 && ins->ops[0].kind == X86_OP_REG &&
                    ins->ops[1].kind == X86_OP_IMM) {
                    I128 iv;
                    if (eval_pure_int(ctx, sk, ins->ops[1].imm, &iv) && !i128_is_neg(iv)) {
                        uint64_t u = i128_to_u64(iv);
                        uint32_t rb = x86_reg_bit(ins->ops[0].reg);
                        if (strcmp(ins->mnemonic, "add") == 0 && (rb & mem_bases) && u >= 1 && u <= 16) {
                            has_ptr_bump = true;
                        }
                        if (strcmp(ins->mnemonic, "sub") == 0 && !(rb & mem_bases) && u == 1) {
                            has_cnt_dec = true;
                        }
                    }
                } else if (ins->mnemonic && strcmp(ins->mnemonic, "dec") == 0 && ins->op_count == 1) {
                    has_cnt_dec = true;
                }
            } else {
                const A64Insn *ins = (const A64Insn *)sk->insn_data;
                if (ins->mnemonic && ins->op_count == 3 && ins->ops[0].kind == A64_OP_REG &&
                    ins->ops[1].kind == A64_OP_REG && ins->ops[2].kind == A64_OP_IMM &&
                    ins->ops[0].reg.num == ins->ops[1].reg.num) {
                    I128 iv;
                    if (eval_pure_int(ctx, sk, ins->ops[2].imm, &iv) && !i128_is_neg(iv)) {
                        uint64_t u = i128_to_u64(iv);
                        uint32_t rb = a64_reg_bit(ins->ops[0].reg);
                        if (strcmp(ins->mnemonic, "add") == 0 && (rb & mem_bases) && u >= 1 && u <= 16) {
                            has_ptr_bump = true;
                        }
                        if ((strcmp(ins->mnemonic, "sub") == 0 || strcmp(ins->mnemonic, "subs") == 0) &&
                            !(rb & mem_bases) && u == 1) {
                            has_cnt_dec = true;
                        }
                    }
                }
            }
        }

        if (!has_mem || !has_ptr_bump || !has_cnt_dec) continue;

        int h0 = next_insn_idx(ctx, (size_t)head);
        if (h0 < 0) continue;
        const Stmt *hs = &ctx->stmts[h0];
        if (is_suppressed_at(ctx, hs->module_idx, hs->loc.line, "vectorization")) continue;

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "Straight-line scalar memory loop (%d instructions) steps a base pointer and counter without internal branches or calls. If buffers do not alias and %s is available, vectorizing multiple elements per iteration is a candidate optimization.",
                      icount, ctx->arch == ARCH_X86 ? "SSE/AVX" : "NEON/SVE");
        strbuf_printf(&act, "scalar loop over memory (%d instructions, lines %d..%d)",
                      icount, hs->loc.line, be->loc.line);
        strbuf_printf(&can, "vectorize loop body with %s plus scalar tail handling (requires non-aliasing guarantee)",
                      ctx->arch == ARCH_X86 ? "SSE/AVX" : "NEON/SVE");
        strbuf_append(&evs, "single-block loop with memory access, fixed-stride base increment, and unit counter decrement; no internal branches or calls");
        strbuf_append(&cs, "intent question: SIMD throughput depends on trip count, alignment, aliasing, and target CPU");

        report_push(out, (AdviseFinding){
            .rule_id = "vectorization",
            .kind = ADV_INTENT,
            .module_idx = hs->module_idx,
            .loc = hs->loc,
            .stmt_start = (size_t)h0,
            .stmt_end = i,
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Sorting & Competing-Alternative Resolution ==== */

static int cmp_findings(const void *pa, const void *pb) {
    const AdviseFinding *a = (const AdviseFinding *)pa;
    const AdviseFinding *b = (const AdviseFinding *)pb;
    if (a->module_idx != b->module_idx) return (a->module_idx < b->module_idx) ? -1 : 1;
    if (a->loc.line != b->loc.line) return (a->loc.line < b->loc.line) ? -1 : 1;
    if (a->loc.col != b->loc.col) return (a->loc.col < b->loc.col) ? -1 : 1;
    return strcmp(a->rule_id, b->rule_id);
}

static bool spans_overlap(const AdviseFinding *a, const AdviseFinding *b) {
    return a->stmt_start <= b->stmt_end && b->stmt_start <= a->stmt_end;
}

static void deduplicate_competing(AdviseReport *r) {
    if (r->len <= 1) return;
    bool *drop = xcalloc(r->len, sizeof(bool));
    for (size_t i = 0; i < r->len; i++) {
        if (drop[i]) continue;
        /* Only deduplicate competing ADV_PROVEN alternatives on overlapping instruction spans;
         * distinct intent observations (e.g. loop-backedge + vectorization) represent separate author questions. */
        if (r->items[i].kind != ADV_PROVEN) continue;
        for (size_t j = i + 1; j < r->len; j++) {
            if (drop[j] || r->items[j].kind != ADV_PROVEN) continue;
            if (!spans_overlap(&r->items[i], &r->items[j])) continue;
            const AdviseFinding *a = &r->items[i];
            const AdviseFinding *b = &r->items[j];
            bool b_better = false;
            if (b->local_bytes_saved != a->local_bytes_saved) {
                b_better = b->local_bytes_saved > a->local_bytes_saved;
            } else if (b->local_insns_saved != a->local_insns_saved) {
                b_better = b->local_insns_saved > a->local_insns_saved;
            } else {
                b_better = strcmp(b->rule_id, a->rule_id) < 0;
            }
            if (b_better) {
                drop[i] = true;
                break;
            } else {
                drop[j] = true;
            }
        }
    }

    size_t w = 0;
    for (size_t i = 0; i < r->len; i++) {
        if (drop[i]) {
            free(r->items[i].file_owned);
            free(r->items[i].message);
            free(r->items[i].actual_text);
            free(r->items[i].candidate_text);
            free(r->items[i].evidence_text);
            free(r->items[i].cost_scope_text);
        } else {
            if (w != i) r->items[w] = r->items[i];
            w++;
        }
    }
    r->len = w;
    free(drop);
}

/* ==== Rule 11 (Proven): `direct-match-dispatch` (Both) ==== */

static void check_direct_match_dispatch(const AsmContext *ctx, const ByteBuf *bin,
                                        const AdviseOptions *opts, AdviseReport *out) {
    (void)bin;
    if (is_rule_hidden(opts, "direct-match-dispatch")) return;

    for (size_t ai = 0; ai < ctx->match_arm_len; ai++) {
        const MatchWhenArmMeta *arm = &ctx->match_arms[ai];
        if (is_suppressed_at(ctx, arm->module_idx, arm->when_loc.line, "direct-match-dispatch")) continue;

        /* Verify arm body [body_start, body_end) has NO labels and EXACTLY ONE direct unconditional jump */
        size_t insn_count = 0;
        size_t body_idx = 0;
        bool valid_body = true;
        for (size_t k = arm->body_start; k < arm->body_end; k++) {
            const Stmt *st = &ctx->stmts[k];
            if (st->kind == STMT_LABEL || st->kind == STMT_DATA || st->kind == STMT_FILL ||
                st->kind == STMT_ALIGN || st->kind == STMT_PADTO) {
                valid_body = false;
                break;
            }
            if (st->kind == STMT_INSN) {
                insn_count++;
                body_idx = k;
                if (insn_count > 1) {
                    valid_body = false;
                    break;
                }
            }
        }
        if (!valid_body || insn_count != 1) continue;

        const Stmt *bst = &ctx->stmts[body_idx];
        if (!bst->insn_data) continue;
        const Expr *tgt_expr = NULL;
        if (ctx->arch == ARCH_X86) {
            const X86Insn *xi = (const X86Insn *)bst->insn_data;
            if (!xi->mnemonic || strcmp(xi->mnemonic, "jmp") != 0 ||
                xi->op_count != 1 || xi->ops[0].kind != X86_OP_IMM) continue;
            tgt_expr = xi->ops[0].imm;
        } else {
            const A64Insn *ai_ins = (const A64Insn *)bst->insn_data;
            if (!ai_ins->mnemonic || strcmp(ai_ins->mnemonic, "b") != 0 ||
                ai_ins->op_count != 1 || ai_ins->ops[0].kind != A64_OP_IMM) continue;
            tgt_expr = ai_ins->ops[0].imm;
        }
        if (!tgt_expr || (tgt_expr->kind != EXPR_SYM && tgt_expr->kind != EXPR_LOCAL &&
                          tgt_expr->kind != EXPR_QUAL)) continue;

        EvalResult ev;
        if (!asm_eval_expr((AsmContext *)ctx, tgt_expr, bst->module_idx, bst->scope_label_idx,
                           ctx->org + bst->offset, false, NULL, &ev)) continue;
        uint64_t target_addr = i128_to_u64(ev.val);

        char tname[128];
        if (tgt_expr->kind == EXPR_QUAL && tgt_expr->mod_name && tgt_expr->sym_name) {
            snprintf(tname, sizeof(tname), "%s.%s", tgt_expr->mod_name, tgt_expr->sym_name);
        } else {
            snprintf(tname, sizeof(tname), "%s", tgt_expr->sym_name ? tgt_expr->sym_name : "label");
        }

        size_t span_end = arm->has_exit_jump ? arm->exit_jmp_idx
                                             : (arm->body_end > 0 ? arm->body_end - 1 : arm->cmp_start);
        int64_t insns_saved = 1 + (arm->has_exit_jump ? 1 : 0);

        uint64_t orig_bytes = 0;
        for (size_t k = arm->cmp_start; k <= span_end && k < ctx->stmt_len; k++) {
            orig_bytes += ctx->stmts[k].size;
        }

        uint64_t cand_bytes = 0;
        if (ctx->arch == ARCH_AARCH64) {
            /* Check 19-bit signed PC-relative range (+-1 MiB) for every comparison branch */
            bool in_range = true;
            uint64_t cur_addr = ctx->org + ctx->stmts[arm->cmp_start].offset;
            for (size_t k = arm->cmp_start; k < arm->body_start; k++) {
                const Stmt *st = &ctx->stmts[k];
                if (st->kind != STMT_INSN || !st->insn_data) continue;
                const A64Insn *ins = (const A64Insn *)st->insn_data;
                if (ins->mnemonic && (strcmp(ins->mnemonic, "cbz") == 0 || strcmp(ins->mnemonic, "cbnz") == 0 ||
                                      strcmp(ins->mnemonic, "b.eq") == 0 || strcmp(ins->mnemonic, "b.ne") == 0)) {
                    int64_t delta = (int64_t)target_addr - (int64_t)cur_addr;
                    if ((delta & 3) != 0 || delta < -1048576LL || delta > 1048572LL) {
                        in_range = false;
                        break;
                    }
                }
                cur_addr += st->size;
            }
            if (!in_range) continue;
            if (orig_bytes <= (uint64_t)(insns_saved * 4)) continue;
            cand_bytes = orig_bytes - (uint64_t)(insns_saved * 4);
        } else {
            /* x86-64: measure exact encoded size of direct-dispatch comparisons + jz <target> */
            uint64_t base_addr = ctx->org + ctx->stmts[arm->cmp_start].offset;
            for (size_t k = arm->cmp_start; k < arm->body_start; k++) {
                const Stmt *st = &ctx->stmts[k];
                if (st->kind != STMT_INSN || !st->insn_data) continue;
                const X86Insn *ins = (const X86Insn *)st->insn_data;
                if (ins->mnemonic && (strcmp(ins->mnemonic, "jz") == 0 || strcmp(ins->mnemonic, "jnz") == 0)) {
                    int64_t rel_short = (int64_t)target_addr - (int64_t)(base_addr + cand_bytes + 2);
                    cand_bytes += (rel_short >= -128 && rel_short <= 127) ? 2 : 6;
                } else {
                    cand_bytes += st->size;
                }
            }
        }

        if (cand_bytes >= orig_bytes) continue;
        int64_t local_saved = (int64_t)(orig_bytes - cand_bytes);

        StrBuf msg, act, can, evs, cs;
        strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);

        strbuf_printf(&msg, "`when ... goto %s` branches directly without an intermediate %sjump. It saves %lld %s (%lld %s here).",
                      tname,
                      arm->has_exit_jump ? "skip and exit " : "skip ",
                      (long long)insns_saved, insns_saved == 1 ? "instruction" : "instructions",
                      (long long)local_saved, local_saved == 1 ? "byte" : "bytes");
        strbuf_printf(&act, "`when ... then` arm dispatching via `goto %s`%s (%llu bytes)",
                      tname, arm->has_exit_jump ? " + unreachable exit jump" : "",
                      (unsigned long long)orig_bytes);
        strbuf_printf(&can, "`when ... goto %s` direct dispatch (%llu bytes)",
                      tname, (unsigned long long)cand_bytes);
        strbuf_printf(&evs, "single-entry `when` arm body contains only direct `goto %s`; inverted conditional branch reaches `%s` with identical registers and flags at both `%s` and fallthrough",
                      tname, tname, tname);
        format_cost_scope(&cs, insns_saved, local_saved, orig_bytes, cand_bytes, local_saved);

        report_push(out, (AdviseFinding){
            .rule_id = "direct-match-dispatch",
            .kind = ADV_PROVEN,
            .module_idx = arm->module_idx,
            .loc = arm->when_loc,
            .stmt_start = arm->cmp_start,
            .stmt_end = span_end,
            .local_bytes_saved = local_saved,
            .local_insns_saved = insns_saved,
            .image_bytes_saved = local_saved,
            .alignment_absorbed = false,
            .message = msg.data,
            .actual_text = act.data,
            .candidate_text = can.data,
            .evidence_text = evs.data,
            .cost_scope_text = cs.data,
        });
    }
}

/* ==== Priority 2: Machine-Checkable Contract Verification ==== */

static void contract_result_push(AdviseReport *r, ContractResult cr) {
    if (cr.loc.file) {
        cr.file_owned = xstrdup(cr.loc.file);
        cr.loc.file = cr.file_owned;
    }
    if (r->contract_len == r->contract_cap) {
        r->contract_cap = r->contract_cap ? r->contract_cap * 2 : 16;
        r->contracts = xrealloc(r->contracts, r->contract_cap * sizeof(ContractResult));
    }
    r->contracts[r->contract_len++] = cr;
}

static void format_reg_mask(Arch arch, uint32_t mask, uint32_t vec_mask, bool flags, StrBuf *sb) {
    bool first = true;
    int max_r = (arch == ARCH_AARCH64) ? 31 : 16;
    for (int r = 0; r < max_r; r++) {
        if (!(mask & (1u << r))) continue;
        if (!first) strbuf_append(sb, ", ");
        first = false;
        if (arch == ARCH_AARCH64) strbuf_printf(sb, "x%d", r);
        else strbuf_append(sb, x64_reg64_lower(r));
    }
    int max_v = (arch == ARCH_AARCH64) ? 32 : 16;
    for (int v = 0; v < max_v; v++) {
        if (!(vec_mask & (1u << v))) continue;
        if (!first) strbuf_append(sb, ", ");
        first = false;
        if (arch == ARCH_AARCH64) strbuf_printf(sb, "v%d", v);
        else strbuf_printf(sb, "xmm%d", v);
    }
    if (flags) {
        if (!first) strbuf_append(sb, ", ");
        first = false;
        strbuf_append(sb, "flags");
    }
    if (first) strbuf_append(sb, "none");
}

static const ContractDecl *find_contract_for_sym(const AsmContext *ctx, int mod_idx, const char *sym_name) {
    for (size_t i = 0; i < ctx->contract_len; i++) {
        if (ctx->contracts[i].module_idx == mod_idx &&
            strcmp(ctx->contracts[i].sym_name, sym_name) == 0) {
            return &ctx->contracts[i];
        }
    }
    return NULL;
}

typedef struct {
    int64_t frame_off; /* positive bytes below entry sp/rsp */
    int reg_num;       /* 0..30=GPR, 100..131=FP/SIMD vec reg */
} SavedSlot;

typedef struct {
    bool visited;
    int64_t stack_depth; /* entry sp - current sp (>= 0 for normal pushes/sub sp) */
    uint32_t mod_regs;
    uint32_t mod_vecs;
    bool mod_flags;
    uint32_t value_regs;       /* definitely defined or preserved from a declared input */
    uint32_t preserved_regs;   /* still exactly the incoming value */
    uint32_t unspecified_regs; /* clobbered or otherwise unknown value */
    uint32_t value_vecs;
    uint32_t preserved_vecs;
    uint32_t unspecified_vecs;
    SavedSlot slots[32];
    int nslots;
} ContractState;

static void cstate_save_slot(ContractState *st, int64_t frame_off, int reg_num) {
    /* Invalidate any existing entry at frame_off */
    for (int i = 0; i < st->nslots; i++) {
        if (st->slots[i].frame_off == frame_off) {
            st->slots[i] = st->slots[--st->nslots];
            break;
        }
    }
    /* Only record if reg currently still holds its entry value */
    bool unmodified = false;
    if (reg_num >= 100 && reg_num < 132) {
        unmodified = !(st->mod_vecs & (1u << (reg_num - 100)));
    } else if (reg_num >= 0 && reg_num < 32) {
        unmodified = !(st->mod_regs & (1u << reg_num));
    }
    if (unmodified && st->nslots < 32) {
        st->slots[st->nslots++] = (SavedSlot){ .frame_off = frame_off, .reg_num = reg_num };
    }
}

static void cstate_invalidate_slot(ContractState *st, int64_t frame_off) {
    for (int i = 0; i < st->nslots; i++) {
        if (st->slots[i].frame_off == frame_off) {
            st->slots[i] = st->slots[--st->nslots];
            break;
        }
    }
}

static bool cstate_try_restore(ContractState *st, int64_t frame_off, int reg_num) {
    for (int i = 0; i < st->nslots; i++) {
        if (st->slots[i].frame_off == frame_off && st->slots[i].reg_num == reg_num) {
            if (reg_num >= 100 && reg_num < 132) {
                uint32_t b = 1u << (reg_num - 100);
                st->mod_vecs &= ~b;
                st->value_vecs |= b;
                st->preserved_vecs |= b;
                st->unspecified_vecs &= ~b;
            } else {
                uint32_t b = 1u << reg_num;
                st->mod_regs &= ~b;
                st->value_regs |= b;
                st->preserved_regs |= b;
                st->unspecified_regs &= ~b;
            }
            return true;
        }
    }
    return false;
}

static void cstate_intersect_slots(ContractState *dst, const ContractState *src) {
    int out = 0;
    for (int i = 0; i < dst->nslots; i++) {
        bool keep = false;
        for (int j = 0; j < src->nslots; j++) {
            if (dst->slots[i].frame_off == src->slots[j].frame_off &&
                dst->slots[i].reg_num == src->slots[j].reg_num) {
                keep = true;
                break;
            }
        }
        if (keep) dst->slots[out++] = dst->slots[i];
    }
    dst->nslots = out;
}

static void cstate_define_regs(ContractState *st, uint32_t regs, uint32_t vecs) {
    st->value_regs |= regs;
    st->value_vecs |= vecs;
    st->preserved_regs &= ~regs;
    st->preserved_vecs &= ~vecs;
    st->unspecified_regs &= ~regs;
    st->unspecified_vecs &= ~vecs;
}

static void cstate_clobber_regs(ContractState *st, uint32_t regs, uint32_t vecs) {
    st->value_regs &= ~regs;
    st->value_vecs &= ~vecs;
    st->preserved_regs &= ~regs;
    st->preserved_vecs &= ~vecs;
    st->unspecified_regs |= regs;
    st->unspecified_vecs |= vecs;
}

static uint32_t cstate_apply_callee(ContractState *st, const ContractDecl *callee,
                                    uint32_t *missing_vecs) {
    uint32_t missing = callee->inputs_mask & ~st->value_regs;
    *missing_vecs = callee->inputs_vec_mask & ~st->value_vecs;
    uint32_t clob_gp = callee->clobbers_mask & ~callee->outputs_mask;
    uint32_t clob_vec = callee->clobbers_vec_mask & ~callee->outputs_vec_mask;
    cstate_clobber_regs(st, clob_gp, clob_vec);
    cstate_define_regs(st, callee->outputs_mask, callee->outputs_vec_mask);
    return missing;
}

static bool cstate_merge(ContractState *dst, const ContractState *src, bool *stack_conflict) {
    if (!dst->visited) {
        *dst = *src;
        dst->visited = true;
        return true;
    }
    if (dst->stack_depth != src->stack_depth) {
        *stack_conflict = true;
        return false;
    }
    uint32_t new_regs = dst->mod_regs | src->mod_regs;
    uint32_t new_vecs = dst->mod_vecs | src->mod_vecs;
    bool new_flags = dst->mod_flags || src->mod_flags;
    uint32_t new_value_regs = dst->value_regs & src->value_regs;
    uint32_t new_preserved_regs = dst->preserved_regs & src->preserved_regs;
    uint32_t new_unspecified_regs = dst->unspecified_regs | src->unspecified_regs;
    uint32_t new_value_vecs = dst->value_vecs & src->value_vecs;
    uint32_t new_preserved_vecs = dst->preserved_vecs & src->preserved_vecs;
    uint32_t new_unspecified_vecs = dst->unspecified_vecs | src->unspecified_vecs;
    int old_ns = dst->nslots;
    cstate_intersect_slots(dst, src);
    bool changed = (new_regs != dst->mod_regs) || (new_vecs != dst->mod_vecs) ||
                   (new_flags != dst->mod_flags) || (dst->nslots != old_ns) ||
                   (new_value_regs != dst->value_regs) ||
                   (new_preserved_regs != dst->preserved_regs) ||
                   (new_unspecified_regs != dst->unspecified_regs) ||
                   (new_value_vecs != dst->value_vecs) ||
                   (new_preserved_vecs != dst->preserved_vecs) ||
                   (new_unspecified_vecs != dst->unspecified_vecs);
    dst->mod_regs = new_regs;
    dst->mod_vecs = new_vecs;
    dst->mod_flags = new_flags;
    dst->value_regs = new_value_regs;
    dst->preserved_regs = new_preserved_regs;
    dst->unspecified_regs = new_unspecified_regs;
    dst->value_vecs = new_value_vecs;
    dst->preserved_vecs = new_preserved_vecs;
    dst->unspecified_vecs = new_unspecified_vecs;
    return changed;
}

static uint32_t x86_contract_writes(const X86Insn *ins) {
    if (!ins || !ins->mnemonic || ins->op_count < 1) return 0;
    const char *m = ins->mnemonic;
    if (strcmp(m, "cmp") == 0 || strcmp(m, "test") == 0 ||
        strcmp(m, "nop") == 0 || strcmp(m, "cld") == 0 || strcmp(m, "std") == 0 ||
        strcmp(m, "push") == 0 || strcmp(m, "ret") == 0 || strcmp(m, "call") == 0 ||
        (m[0] == 'j') || (strcmp(m, "stmxcsr") == 0)) return 0;
    const X86Operand *o = &ins->ops[0];
    if (o->kind != X86_OP_REG) return 0;
    uint32_t b = x86_reg_bit(o->reg);
    if ((o->reg.cls == X86_REG_GP64 || o->reg.cls == X86_REG_GP32) && b) return b;
    /* pmovmskb/setcc and other scalar writes through a narrow GP view are not read-before-write. */
    if (strncmp(m, "set", 3) == 0 || strcmp(m, "pmovmskb") == 0) return b;
    return 0;
}

static uint32_t a64_contract_gp_writes(const A64Insn *ins) {
    if (!ins || !ins->mnemonic || ins->op_count < 1) return 0;
    const char *m = ins->mnemonic;
    static const char *const non_write[] = {
        "cmp", "cmn", "tst", "ccmp", "ccmn", "fcmp", "fcmpe",
        "b", "br", "bl", "blr", "ret", "cbz", "cbnz", "tbz", "tbnz",
        "str", "strb", "strh", "stur", "stp", "stnp", "st1", "nop",
        "dmb", "dsb", "isb", "svc", "hvc", "smc", "brk", "hlt"
    };
    for (size_t i = 0; i < sizeof(non_write) / sizeof(non_write[0]); i++) {
        if (strcmp(m, non_write[i]) == 0 || strncmp(m, "b.", 2) == 0) return 0;
    }
    uint32_t mask = 0;
    const A64Operand *o = &ins->ops[0];
    if (o->kind == A64_OP_REG) mask |= a64_op_read_regs(o) & ~(1u << 31);
    if ((strcmp(m, "ldp") == 0 || strcmp(m, "ldnp") == 0) && ins->op_count >= 2 &&
        ins->ops[1].kind == A64_OP_REG) {
        mask |= a64_op_read_regs(&ins->ops[1]) & ~(1u << 31);
    }
    return mask;
}

static uint32_t a64_contract_vec_writes(const A64Insn *ins) {
    if (!ins || !ins->mnemonic || ins->op_count < 1) return 0;
    const char *m = ins->mnemonic;
    if (strcmp(m, "stp") == 0 || strcmp(m, "stnp") == 0 ||
        strcmp(m, "str") == 0 || strcmp(m, "strb") == 0 ||
        strcmp(m, "strh") == 0 || strcmp(m, "stur") == 0 ||
        strcmp(m, "st1") == 0 || strcmp(m, "cmp") == 0 ||
        strcmp(m, "cmn") == 0 || strcmp(m, "tst") == 0 ||
        strcmp(m, "fcmp") == 0 || strcmp(m, "fcmpe") == 0) return 0;
    const A64Operand *o = &ins->ops[0];
    if (o->kind == A64_OP_VLIST) {
        uint32_t mask = 0;
        if (strcmp(m, "ld1") == 0) {
            for (int i = 0; i < o->vlist_count; i++) mask |= 1u << ((o->vlist_first + (uint32_t)i) & 31u);
        }
        return mask;
    }
    uint32_t mask = 0;
    int lim = ((strcmp(m, "ldp") == 0 || strcmp(m, "ldnp") == 0) && ins->op_count >= 2) ? 2 : 1;
    for (int i = 0; i < lim; i++) {
        const A64Operand *op = &ins->ops[i];
        if (op->kind != A64_OP_REG) continue;
        switch (op->reg.cls) {
        case A64_REG_B: case A64_REG_H: case A64_REG_S:
        case A64_REG_D: case A64_REG_Q: case A64_REG_V:
            if (op->reg.num < 32) mask |= (1u << op->reg.num);
            break;
        default: break;
        }
    }
    return mask;
}

static int find_label_stmt_idx(const AsmContext *ctx, int sym_idx) {
    for (size_t i = 0; i < ctx->stmt_len; i++) {
        if (ctx->stmts[i].kind == STMT_LABEL && ctx->stmts[i].sym_idx == sym_idx) {
            return (int)i;
        }
    }
    return -1;
}

static bool eval_const_i64(const AsmContext *ctx, const Stmt *st, const Expr *e, int64_t *out) {
    if (!e) { *out = 0; return true; }
    I128 v;
    if (!eval_pure_int(ctx, st, e, &v) || !i128_fits_i64(v)) return false;
    *out = i128_to_i64(v);
    return true;
}

static void check_contracts(const AsmContext *ctx, const AdviseOptions *opts, AdviseReport *out) {
    if (ctx->contract_len == 0) return;

    for (size_t ci = 0; ci < ctx->contract_len; ci++) {
        const ContractDecl *cd = &ctx->contracts[ci];
        int sym_idx = find_ordinary_sym_ro(ctx, cd->module_idx, cd->sym_name);
        if (sym_idx < 0 || ctx->syms[sym_idx].kind != SYM_LABEL || !ctx->syms[sym_idx].addr_defined) {
            /* Unemitted region or undeclared label: skip silently if in an unemitted region */
            if (sym_idx >= 0 && ctx->syms[sym_idx].region_idx >= 0 &&
                !ctx->regions[ctx->syms[sym_idx].region_idx].emitted) {
                continue;
            }
            StrBuf det;
            strbuf_init(&det);
            strbuf_printf(&det, "contract target label '%s' is not placed in the assembled image", cd->sym_name);
            contract_result_push(out, (ContractResult){
                .module_idx = cd->module_idx,
                .mod_name = xstrdup(ctx->modules[cd->module_idx].mod_name),
                .sym_name = xstrdup(cd->sym_name),
                .loc = cd->loc,
                .status = CONTRACT_UNPROVEN,
                .permitted_regs = cd->outputs_mask | cd->clobbers_mask,
                .permitted_flags = cd->clobbers_flags,
                .has_stack_max = cd->has_stack_max,
                .permitted_stack_max = cd->stack_max,
                .expected_stack_net = cd->has_stack_net ? cd->stack_net : 0,
                .detail = det.data,
            });
            continue;
        }

        int entry_idx = find_label_stmt_idx(ctx, sym_idx);
        if (entry_idx < 0) continue;

        ContractState *states = xcalloc(ctx->stmt_len, sizeof(ContractState));
        size_t *wl = xcalloc(ctx->stmt_len * 4 + 16, sizeof(size_t));
        size_t wl_head = 0, wl_tail = 0, wl_cap = ctx->stmt_len * 4 + 16;

        states[entry_idx].visited = true;
        states[entry_idx].value_regs = cd->inputs_mask;
        states[entry_idx].preserved_regs = cd->inputs_mask;
        states[entry_idx].value_vecs = cd->inputs_vec_mask;
        states[entry_idx].preserved_vecs = cd->inputs_vec_mask;
        wl[wl_tail++] = (size_t)entry_idx;

        uint32_t actual_regs = 0;
        uint32_t actual_vecs = 0;
        bool actual_flags = false;
        uint64_t peak_stack = 0;
        bool saw_ret = false;
        bool net_mismatch = false;
        int64_t actual_net = 0;
        bool any_unproven = false;
        char unproven_reason[256] = "";
        size_t unproven_stmt = (size_t)entry_idx;
        bool ret_in_noreturn = false;
        bool value_violation = false;
        char value_violation_reason[256] = "";
        uint32_t output_missing = 0;
        uint32_t output_vec_missing = 0;
        size_t violation_stmt = (size_t)entry_idx;

        uint32_t permitted_regs = cd->outputs_mask | cd->clobbers_mask;
        uint32_t permitted_vecs = cd->outputs_vec_mask | cd->clobbers_vec_mask;
        int64_t expected_net = cd->has_stack_net ? cd->stack_net : 0;

        size_t steps = 0;
        const size_t MAX_STEPS = 8192;

        while (wl_head != wl_tail && steps < MAX_STEPS) {
            size_t idx = wl[wl_head++];
            if (wl_head == wl_cap) wl_head = 0;
            steps++;

            ContractState cur = states[idx];
            uint32_t prior_mod_regs = cur.mod_regs;
            uint32_t prior_mod_vecs = cur.mod_vecs;
            const Stmt *st = &ctx->stmts[idx];

            if (cur.stack_depth >= 0 && (uint64_t)cur.stack_depth > peak_stack) {
                peak_stack = (uint64_t)cur.stack_depth;
            }

            if (st->kind != STMT_INSN || !st->insn_data) {
                if (st->kind == STMT_DATA || st->kind == STMT_FILL || st->kind == STMT_PADTO) {
                    if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason),
                                 "control flow falls into non-instruction data/padding");
                    }
                    continue;
                }
                if (idx + 1 < ctx->stmt_len) {
                    bool conflict = false;
                    if (cstate_merge(&states[idx + 1], &cur, &conflict)) {
                        wl[wl_tail++] = idx + 1;
                        if (wl_tail == wl_cap) wl_tail = 0;
                    }
                    if (conflict && !any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx + 1;
                        snprintf(unproven_reason, sizeof(unproven_reason),
                                 "inconsistent stack depth at control-flow merge");
                    }
                }
                continue;
            }

            bool falls_through = true;
            int branch_target_idx = -1;

            InsnEffect callsite_ef = (ctx->arch == ARCH_AARCH64)
                ? analyze_a64_effect((const A64Insn *)st->insn_data)
                : analyze_x86_effect((const X86Insn *)st->insn_data);
            bool skip_value_read = callsite_ef.is_call || callsite_ef.is_ret || callsite_ef.escapes;
            if (ctx->arch == ARCH_AARCH64) {
                const A64Insn *ai = (const A64Insn *)st->insn_data;
                if (ai->mnemonic && (strcmp(ai->mnemonic, "stp") == 0 ||
                                     strcmp(ai->mnemonic, "ldp") == 0 ||
                                     strcmp(ai->mnemonic, "str") == 0 ||
                                     strcmp(ai->mnemonic, "stnp") == 0 ||
                                     strcmp(ai->mnemonic, "ldnp") == 0)) {
                    skip_value_read = true; /* register save/store, including ABI callee-save prologues */
                }
            } else {
                const X86Insn *xi = (const X86Insn *)st->insn_data;
                if (xi->mnemonic && (strcmp(xi->mnemonic, "push") == 0 ||
                                     strcmp(xi->mnemonic, "pop") == 0)) {
                    skip_value_read = true; /* stack save/restore */
                }
            }
            if (!skip_value_read) {
                uint32_t ignored_implicit = (ctx->arch == ARCH_AARCH64) ? (1u << 31) : (1u << 4);
                uint32_t bad_read = callsite_ef.reg_read & ~(cur.value_regs | ignored_implicit);
                if (bad_read && !value_violation) {
                    value_violation = true;
                    violation_stmt = idx;
                    StrBuf rb; strbuf_init(&rb);
                    format_reg_mask(ctx->arch, bad_read, 0, false, &rb);
                    snprintf(value_violation_reason, sizeof(value_violation_reason),
                             "meaningful read of undefined or unspecified register %s", rb.data);
                    strbuf_free(&rb);
                }
            }

            if (ctx->arch == ARCH_AARCH64) {
                const A64Insn *ins = (const A64Insn *)st->insn_data;
                const char *m = ins->mnemonic ? ins->mnemonic : "";

                if (strcmp(m, "ret") == 0) {
                    saw_ret = true;
                    actual_regs |= cur.mod_regs;
                    actual_vecs |= cur.mod_vecs;
                    actual_flags = actual_flags || cur.mod_flags;
                    if (cd->noreturn) {
                        ret_in_noreturn = true;
                        violation_stmt = idx;
                    }
                    output_missing |= cd->outputs_mask & ~cur.value_regs;
                    output_vec_missing |= cd->outputs_vec_mask & ~cur.value_vecs;
                    if (output_missing || output_vec_missing) violation_stmt = idx;
                    if (cur.stack_depth != expected_net) {
                        net_mismatch = true;
                        actual_net = cur.stack_depth;
                        violation_stmt = idx;
                    } else if (!net_mismatch) {
                        actual_net = cur.stack_depth;
                    }
                    falls_through = false;
                } else if (strcmp(m, "svc") == 0) {
                    cur.mod_regs |= (1u << 0); /* Linux AArch64 syscall returns in x0 */
                    if (cd->noreturn) {
                        falls_through = false;
                    }
                } else if ((strcmp(m, "br") == 0 || strcmp(m, "blr") == 0) &&
                           st->adv.mechanical_call_target) {
                    int tsid = resolve_expr_to_label_sym(ctx, st, st->adv.mechanical_call_target);
                    const ContractDecl *callee = (tsid >= 0)
                        ? find_contract_for_sym(ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name) : NULL;
                    if (!callee) {
                        if (!any_unproven) {
                            any_unproven = true;
                            unproven_stmt = idx;
                            snprintf(unproven_reason, sizeof(unproven_reason),
                                     "mechanical call target has no contract");
                        }
                    } else {
                        uint32_t miss_vecs = 0;
                        uint32_t miss_regs = cstate_apply_callee(&cur, callee, &miss_vecs);
                        if ((miss_regs || miss_vecs) && !value_violation) {
                            value_violation = true;
                            violation_stmt = idx;
                            StrBuf rb; strbuf_init(&rb);
                            format_reg_mask(ctx->arch, miss_regs, miss_vecs, false, &rb);
                            snprintf(value_violation_reason, sizeof(value_violation_reason),
                                     "mechanical call to `%s` reads unavailable contract input %s",
                                     callee->sym_name, rb.data);
                            strbuf_free(&rb);
                        }
                        cur.mod_regs |= callee->outputs_mask | callee->clobbers_mask;
                        cur.mod_vecs |= callee->outputs_vec_mask | callee->clobbers_vec_mask;
                        cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                        if (st->adv.mechanical_call_kind == 1) cur.mod_regs |= 1u << 30;
                        if (callee->has_stack_max && cur.stack_depth >= 0) {
                            uint64_t sub_peak = (uint64_t)cur.stack_depth + callee->stack_max;
                            if (sub_peak > peak_stack) peak_stack = sub_peak;
                        }
                        if (callee->has_stack_net) cur.stack_depth += callee->stack_net;
                        falls_through = st->adv.mechanical_call_kind == 1 && !callee->noreturn;
                        if (st->adv.mechanical_call_kind == 2 && !callee->noreturn) {
                            saw_ret = true;
                            actual_regs |= cur.mod_regs;
                            actual_vecs |= cur.mod_vecs;
                            actual_flags = actual_flags || cur.mod_flags;
                            if (cur.stack_depth != expected_net) {
                                net_mismatch = true;
                                actual_net = cur.stack_depth;
                                violation_stmt = idx;
                            }
                        }
                    }
                    if (st->adv.mechanical_call_kind == 2) falls_through = false;
                } else if (strcmp(m, "br") == 0 || strcmp(m, "blr") == 0) {
                    if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason),
                                 "indirect control transfer `%s` cannot be statically verified", m);
                    }
                    falls_through = false;
                } else if (strcmp(m, "bl") == 0) {
                    cur.mod_regs |= (1u << 30); /* LR clobbered */
                    int tsid = (ins->op_count == 1 && ins->ops[0].kind == A64_OP_IMM)
                                   ? resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm) : -1;
                    const ContractDecl *callee = (tsid >= 0)
                        ? find_contract_for_sym(ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name) : NULL;
                    if (!callee) {
                        if (!any_unproven) {
                            any_unproven = true;
                            unproven_stmt = idx;
                            char tname[64];
                            format_target_expr(ins->op_count == 1 ? ins->ops[0].imm : NULL, tname, sizeof(tname));
                            snprintf(unproven_reason, sizeof(unproven_reason),
                                     "calls uncontracted routine `%s`", tname);
                        }
                    } else {
                        uint32_t miss_vecs = 0;
                        uint32_t miss_regs = cstate_apply_callee(&cur, callee, &miss_vecs);
                        if ((miss_regs || miss_vecs) && !value_violation) {
                            value_violation = true;
                            violation_stmt = idx;
                            StrBuf rb; strbuf_init(&rb);
                            format_reg_mask(ctx->arch, miss_regs, miss_vecs, false, &rb);
                            snprintf(value_violation_reason, sizeof(value_violation_reason),
                                     "call to `%s` reads unavailable contract input %s",
                                     callee->sym_name, rb.data);
                            strbuf_free(&rb);
                        }
                        cur.mod_regs |= (callee->outputs_mask | callee->clobbers_mask);
                        cur.mod_vecs |= (callee->outputs_vec_mask | callee->clobbers_vec_mask);
                        cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                        if (callee->has_stack_max && cur.stack_depth >= 0) {
                            uint64_t sub_peak = (uint64_t)cur.stack_depth + callee->stack_max;
                            if (sub_peak > peak_stack) peak_stack = sub_peak;
                        }
                        if (callee->has_stack_net) cur.stack_depth += callee->stack_net;
                        if (callee->noreturn) falls_through = false;
                    }
                } else if (strcmp(m, "b") == 0) {
                    falls_through = false;
                    int tsid = (ins->op_count == 1 && ins->ops[0].kind == A64_OP_IMM)
                                   ? resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm) : -1;
                    if (tsid >= 0 && ctx->syms[tsid].kind == SYM_LABEL && tsid != sym_idx) {
                        const ContractDecl *callee = find_contract_for_sym(
                            ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name);
                        if (callee) {
                            cur.mod_regs |= (callee->outputs_mask | callee->clobbers_mask);
                            cur.mod_vecs |= (callee->outputs_vec_mask | callee->clobbers_vec_mask);
                            cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                            if (callee->has_stack_max && cur.stack_depth >= 0) {
                                uint64_t sub_peak = (uint64_t)cur.stack_depth + callee->stack_max;
                                if (sub_peak > peak_stack) peak_stack = sub_peak;
                            }
                            if (!callee->noreturn) {
                                saw_ret = true;
                                actual_regs |= cur.mod_regs;
                                actual_vecs |= cur.mod_vecs;
                                actual_flags = actual_flags || cur.mod_flags;
                                if (cd->noreturn) { ret_in_noreturn = true; violation_stmt = idx; }
                                if (cur.stack_depth != expected_net) {
                                    net_mismatch = true;
                                    actual_net = cur.stack_depth;
                                    violation_stmt = idx;
                                }
                            }
                        } else {
                            branch_target_idx = find_label_stmt_idx(ctx, tsid);
                        }
                    } else if (tsid >= 0) {
                        branch_target_idx = find_label_stmt_idx(ctx, tsid);
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "unresolvable branch target");
                    }
                } else if (strncmp(m, "b.", 2) == 0 || strcmp(m, "cbz") == 0 || strcmp(m, "cbnz") == 0 ||
                           strcmp(m, "tbz") == 0 || strcmp(m, "tbnz") == 0) {
                    int opi = ins->op_count - 1;
                    int tsid = (opi >= 0 && ins->ops[opi].kind == A64_OP_IMM)
                                   ? resolve_expr_to_label_sym(ctx, st, ins->ops[opi].imm) : -1;
                    if (tsid >= 0) {
                        branch_target_idx = find_label_stmt_idx(ctx, tsid);
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "unresolvable conditional branch target");
                    }
                } else if (strcmp(m, "stp") == 0 && ins->op_count == 3 &&
                           ins->ops[2].kind == A64_OP_MEM && ins->ops[2].base.cls == A64_REG_SP) {
                    int64_t off = 0;
                    if (!eval_const_i64(ctx, st, ins->ops[2].offset, &off)) {
                        if (!any_unproven) { any_unproven = true; unproven_stmt = idx; snprintf(unproven_reason, sizeof(unproven_reason), "non-constant stack offset in stp"); }
                    } else {
                        int64_t eff_depth = cur.stack_depth;
                        if (ins->ops[2].mem_mode == A64_MEM_PRE) {
                            eff_depth -= off;
                            cur.stack_depth = eff_depth;
                            off = 0;
                        }
                        int r0 = -1, r1 = -1;
                        int step = 8;
                        if (ins->ops[0].kind == A64_OP_REG) {
                            if (ins->ops[0].reg.cls == A64_REG_X && ins->ops[0].reg.num < 31) r0 = (int)ins->ops[0].reg.num;
                            else if (ins->ops[0].reg.cls == A64_REG_D) r0 = 100 + (int)ins->ops[0].reg.num;
                            else if (ins->ops[0].reg.cls == A64_REG_Q) { r0 = 100 + (int)ins->ops[0].reg.num; step = 16; }
                        }
                        if (ins->ops[1].kind == A64_OP_REG) {
                            if (ins->ops[1].reg.cls == A64_REG_X && ins->ops[1].reg.num < 31) r1 = (int)ins->ops[1].reg.num;
                            else if (ins->ops[1].reg.cls == A64_REG_D) r1 = 100 + (int)ins->ops[1].reg.num;
                            else if (ins->ops[1].reg.cls == A64_REG_Q) { r1 = 100 + (int)ins->ops[1].reg.num; step = 16; }
                        }
                        cstate_save_slot(&cur, eff_depth - off, r0);
                        cstate_save_slot(&cur, eff_depth - off - step, r1);
                        if (ins->ops[2].mem_mode == A64_MEM_POST) cur.stack_depth -= off;
                    }
                } else if (strcmp(m, "ldp") == 0 && ins->op_count == 3 &&
                           ins->ops[2].kind == A64_OP_MEM && ins->ops[2].base.cls == A64_REG_SP) {
                    int64_t off = 0;
                    if (!eval_const_i64(ctx, st, ins->ops[2].offset, &off)) {
                        if (!any_unproven) { any_unproven = true; unproven_stmt = idx; snprintf(unproven_reason, sizeof(unproven_reason), "non-constant stack offset in ldp"); }
                    } else {
                        int64_t access_depth = cur.stack_depth;
                        int64_t access_off = off;
                        if (ins->ops[2].mem_mode == A64_MEM_PRE) {
                            access_depth -= off;
                            cur.stack_depth = access_depth;
                            access_off = 0;
                        } else if (ins->ops[2].mem_mode == A64_MEM_POST) {
                            access_off = 0;
                        }
                        int step = (ins->ops[0].kind == A64_OP_REG && ins->ops[0].reg.cls == A64_REG_Q) ? 16 : 8;
                        for (int k = 0; k < 2; k++) {
                            if (ins->ops[k].kind == A64_OP_REG) {
                                A64RegClass rc = ins->ops[k].reg.cls;
                                if ((rc == A64_REG_X || rc == A64_REG_W) && ins->ops[k].reg.num < 31) {
                                    int rn = (int)ins->ops[k].reg.num;
                                    if (!(rc == A64_REG_X && cstate_try_restore(&cur, access_depth - access_off - k * step, rn))) {
                                        cur.mod_regs |= (1u << rn);
                                    }
                                } else if (rc == A64_REG_S || rc == A64_REG_D || rc == A64_REG_Q) {
                                    int vn = (int)ins->ops[k].reg.num;
                                    if (!((rc == A64_REG_D || rc == A64_REG_Q) &&
                                          cstate_try_restore(&cur, access_depth - access_off - k * step, 100 + vn))) {
                                        cur.mod_vecs |= (1u << vn);
                                    }
                                }
                            }
                        }
                        if (ins->ops[2].mem_mode == A64_MEM_POST) cur.stack_depth -= off;
                    }
                } else if ((strcmp(m, "str") == 0 || strcmp(m, "strb") == 0 || strcmp(m, "strh") == 0 || strcmp(m, "stur") == 0) &&
                           ins->op_count == 2 && ins->ops[1].kind == A64_OP_MEM) {
                    if (ins->ops[1].base.cls == A64_REG_SP) {
                        int64_t off = 0;
                        if (!eval_const_i64(ctx, st, ins->ops[1].offset, &off)) {
                            if (!any_unproven) { any_unproven = true; unproven_stmt = idx; snprintf(unproven_reason, sizeof(unproven_reason), "non-constant stack offset in %s", m); }
                        } else {
                            int64_t eff_depth = cur.stack_depth;
                            int64_t eff_off = off;
                            if (ins->ops[1].mem_mode == A64_MEM_PRE) { eff_depth -= off; cur.stack_depth = eff_depth; eff_off = 0; }
                            if (strcmp(m, "str") == 0 && ins->ops[0].kind == A64_OP_REG && ins->ops[0].reg.cls == A64_REG_X && ins->ops[0].reg.num < 31) {
                                cstate_save_slot(&cur, eff_depth - eff_off, (int)ins->ops[0].reg.num);
                            } else if (strcmp(m, "str") == 0 && ins->ops[0].kind == A64_OP_REG &&
                                       (ins->ops[0].reg.cls == A64_REG_D || ins->ops[0].reg.cls == A64_REG_Q)) {
                                cstate_save_slot(&cur, eff_depth - eff_off, 100 + (int)ins->ops[0].reg.num);
                            } else {
                                cstate_invalidate_slot(&cur, eff_depth - eff_off);
                            }
                            if (ins->ops[1].mem_mode == A64_MEM_POST) cur.stack_depth -= off;
                        }
                    } else if ((ins->ops[1].mem_mode == A64_MEM_PRE || ins->ops[1].mem_mode == A64_MEM_POST) &&
                               ins->ops[1].base.cls == A64_REG_X && ins->ops[1].base.num < 31) {
                        cur.mod_regs |= (1u << ins->ops[1].base.num);
                    }
                } else if ((strcmp(m, "ldr") == 0 || strcmp(m, "ldrb") == 0 || strcmp(m, "ldrh") == 0 ||
                            strcmp(m, "ldrsw") == 0 || strcmp(m, "ldur") == 0) &&
                           ins->op_count == 2 && ins->ops[1].kind == A64_OP_MEM) {
                    int rn = (ins->ops[0].kind == A64_OP_REG && (ins->ops[0].reg.cls == A64_REG_X || ins->ops[0].reg.cls == A64_REG_W) && ins->ops[0].reg.num < 31)
                                 ? (int)ins->ops[0].reg.num : -1;
                    int vn = (ins->ops[0].kind == A64_OP_REG &&
                              (ins->ops[0].reg.cls == A64_REG_B || ins->ops[0].reg.cls == A64_REG_H ||
                               ins->ops[0].reg.cls == A64_REG_S || ins->ops[0].reg.cls == A64_REG_D ||
                               ins->ops[0].reg.cls == A64_REG_Q)) ? (int)ins->ops[0].reg.num : -1;
                    bool restored = false;
                    if (ins->ops[1].base.cls == A64_REG_SP) {
                        int64_t off = 0;
                        if (!eval_const_i64(ctx, st, ins->ops[1].offset, &off)) {
                            if (!any_unproven) { any_unproven = true; unproven_stmt = idx; snprintf(unproven_reason, sizeof(unproven_reason), "non-constant stack offset in %s", m); }
                        } else {
                            int64_t access_depth = cur.stack_depth;
                            int64_t access_off = off;
                            if (ins->ops[1].mem_mode == A64_MEM_PRE) { access_depth -= off; cur.stack_depth = access_depth; access_off = 0; }
                            else if (ins->ops[1].mem_mode == A64_MEM_POST) { access_off = 0; }
                            if (strcmp(m, "ldr") == 0 && rn >= 0 && ins->ops[0].reg.cls == A64_REG_X) {
                                restored = cstate_try_restore(&cur, access_depth - access_off, rn);
                            } else if (strcmp(m, "ldr") == 0 && vn >= 0 &&
                                       (ins->ops[0].reg.cls == A64_REG_D || ins->ops[0].reg.cls == A64_REG_Q)) {
                                restored = cstate_try_restore(&cur, access_depth - access_off, 100 + vn);
                            }
                            if (ins->ops[1].mem_mode == A64_MEM_POST) cur.stack_depth -= off;
                        }
                    } else if ((ins->ops[1].mem_mode == A64_MEM_PRE || ins->ops[1].mem_mode == A64_MEM_POST) &&
                               ins->ops[1].base.cls == A64_REG_X && ins->ops[1].base.num < 31) {
                        cur.mod_regs |= (1u << ins->ops[1].base.num);
                    }
                    if (rn >= 0 && !restored) cur.mod_regs |= (1u << rn);
                    if (vn >= 0 && !restored) cur.mod_vecs |= (1u << vn);
                } else if ((strcmp(m, "ld1") == 0 || strcmp(m, "st1") == 0) && ins->op_count == 2 &&
                           ins->ops[0].kind == A64_OP_VLIST && ins->ops[1].kind == A64_OP_MEM) {
                    if (strcmp(m, "ld1") == 0) {
                        for (int k = 0; k < ins->ops[0].vlist_count; k++) {
                            cur.mod_vecs |= (1u << ((ins->ops[0].vlist_first + (uint32_t)k) & 31u));
                        }
                    }
                    if ((ins->ops[1].mem_mode == A64_MEM_POST || ins->ops[1].mem_mode == A64_MEM_POST_REG) &&
                        ins->ops[1].base.cls == A64_REG_X && ins->ops[1].base.num < 31) {
                        cur.mod_regs |= (1u << ins->ops[1].base.num);
                    }
                } else if ((strcmp(m, "add") == 0 || strcmp(m, "sub") == 0) && ins->op_count == 3 &&
                           ins->ops[0].kind == A64_OP_REG && ins->ops[0].reg.cls == A64_REG_SP) {
                    int64_t imm = 0;
                    if (ins->ops[1].kind == A64_OP_REG && ins->ops[1].reg.cls == A64_REG_SP &&
                        ins->ops[2].kind == A64_OP_IMM && eval_const_i64(ctx, st, ins->ops[2].imm, &imm)) {
                        if (strcmp(m, "sub") == 0) cur.stack_depth += imm;
                        else cur.stack_depth -= imm;
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "dynamic stack pointer adjustment `%s sp, ...`", m);
                    }
                } else {
                    /* General AArch64 data/flag/FP/NEON instruction */
                    if (strcmp(m, "cmp") == 0 || strcmp(m, "cmn") == 0 || strcmp(m, "tst") == 0 ||
                        strcmp(m, "adds") == 0 || strcmp(m, "subs") == 0 || strcmp(m, "ands") == 0 ||
                        strcmp(m, "negs") == 0 || strcmp(m, "ccmp") == 0 ||
                        strcmp(m, "fcmp") == 0 || strcmp(m, "fcmpe") == 0) {
                        cur.mod_flags = true;
                    }
                    if (strcmp(m, "cmp") != 0 && strcmp(m, "cmn") != 0 && strcmp(m, "tst") != 0 &&
                        strcmp(m, "ccmp") != 0 && strcmp(m, "fcmp") != 0 && strcmp(m, "fcmpe") != 0 &&
                        strcmp(m, "nop") != 0 && strcmp(m, "dmb") != 0 &&
                        strcmp(m, "dsb") != 0 && strcmp(m, "isb") != 0 &&
                        strcmp(m, "stp") != 0 && strcmp(m, "stnp") != 0 &&
                        ins->op_count >= 1 && ins->ops[0].kind == A64_OP_REG) {
                        A64RegClass rc = ins->ops[0].reg.cls;
                        if (rc == A64_REG_SP || rc == A64_REG_WSP) {
                            if (!any_unproven) {
                                any_unproven = true;
                                unproven_stmt = idx;
                                snprintf(unproven_reason, sizeof(unproven_reason), "unmodeled write to stack pointer in `%s`", m);
                            }
                        } else if ((rc == A64_REG_X || rc == A64_REG_W) && ins->ops[0].reg.num < 31) {
                            cur.mod_regs |= (1u << ins->ops[0].reg.num);
                        } else if (rc == A64_REG_B || rc == A64_REG_H || rc == A64_REG_S ||
                                   rc == A64_REG_D || rc == A64_REG_Q || rc == A64_REG_V) {
                            cur.mod_vecs |= (1u << ins->ops[0].reg.num);
                        }
                    }
                    if (strcmp(m, "stp") == 0 || strcmp(m, "ldp") == 0 || strcmp(m, "ldnp") == 0) {
                        if (ins->op_count == 3 && ins->ops[2].kind == A64_OP_MEM &&
                            (ins->ops[2].mem_mode == A64_MEM_PRE || ins->ops[2].mem_mode == A64_MEM_POST) &&
                            ins->ops[2].base.cls == A64_REG_X && ins->ops[2].base.num < 31) {
                            cur.mod_regs |= (1u << ins->ops[2].base.num);
                        }
                        if ((strcmp(m, "ldp") == 0 || strcmp(m, "ldnp") == 0) && ins->op_count >= 2 &&
                            ins->ops[1].kind == A64_OP_REG) {
                            A64RegClass rc = ins->ops[1].reg.cls;
                            if ((rc == A64_REG_X || rc == A64_REG_W) && ins->ops[1].reg.num < 31) {
                                cur.mod_regs |= (1u << ins->ops[1].reg.num);
                            } else if (rc == A64_REG_S || rc == A64_REG_D || rc == A64_REG_Q) {
                                cur.mod_vecs |= (1u << ins->ops[1].reg.num);
                            }
                        }
                    }
                }
            } else {
                /* x86-64 */
                const X86Insn *ins = (const X86Insn *)st->insn_data;
                const char *m = ins->mnemonic ? ins->mnemonic : "";

                if (strcmp(m, "ret") == 0) {
                    saw_ret = true;
                    actual_regs |= cur.mod_regs;
                    actual_vecs |= cur.mod_vecs;
                    actual_flags = actual_flags || cur.mod_flags;
                    if (cd->noreturn) { ret_in_noreturn = true; violation_stmt = idx; }
                    output_missing |= cd->outputs_mask & ~cur.value_regs;
                    output_vec_missing |= cd->outputs_vec_mask & ~cur.value_vecs;
                    if (output_missing || output_vec_missing) violation_stmt = idx;
                    if (cur.stack_depth != expected_net) {
                        net_mismatch = true;
                        actual_net = cur.stack_depth;
                        violation_stmt = idx;
                    } else if (!net_mismatch) {
                        actual_net = cur.stack_depth;
                    }
                    falls_through = false;
                } else if (strcmp(m, "syscall") == 0) {
                    cur.mod_regs |= (1u << 0) | (1u << 1) | (1u << 11); /* rax, rcx, r11 */
                    cur.mod_flags = true;
                    if (cd->noreturn) falls_through = false;
                } else if (strcmp(m, "call") == 0 && st->adv.mechanical_call_target) {
                    int tsid = resolve_expr_to_label_sym(ctx, st, st->adv.mechanical_call_target);
                    const ContractDecl *callee = (tsid >= 0)
                        ? find_contract_for_sym(ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name) : NULL;
                    if (!callee) {
                        if (!any_unproven) {
                            any_unproven = true;
                            unproven_stmt = idx;
                            snprintf(unproven_reason, sizeof(unproven_reason),
                                     "mechanical call target has no contract");
                        }
                    } else {
                        uint32_t miss_vecs = 0;
                        uint32_t miss_regs = cstate_apply_callee(&cur, callee, &miss_vecs);
                        if ((miss_regs || miss_vecs) && !value_violation) {
                            value_violation = true;
                            violation_stmt = idx;
                            StrBuf rb; strbuf_init(&rb);
                            format_reg_mask(ctx->arch, miss_regs, miss_vecs, false, &rb);
                            snprintf(value_violation_reason, sizeof(value_violation_reason),
                                     "mechanical call to `%s` reads unavailable contract input %s",
                                     callee->sym_name, rb.data);
                            strbuf_free(&rb);
                        }
                        cur.mod_regs |= callee->outputs_mask | callee->clobbers_mask;
                        cur.mod_vecs |= callee->outputs_vec_mask | callee->clobbers_vec_mask;
                        cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                        if (callee->has_stack_max && cur.stack_depth >= 0) {
                            uint64_t sub_peak = (uint64_t)cur.stack_depth + 8 + callee->stack_max;
                            if (sub_peak > peak_stack) peak_stack = sub_peak;
                        }
                        if (callee->has_stack_net) cur.stack_depth += callee->stack_net;
                        if (callee->noreturn) falls_through = false;
                    }
                } else if (strcmp(m, "call") == 0) {
                    if (ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM) {
                        int tsid = resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm);
                        const ContractDecl *callee = (tsid >= 0)
                            ? find_contract_for_sym(ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name) : NULL;
                        if (!callee) {
                            if (!any_unproven) {
                                any_unproven = true;
                                unproven_stmt = idx;
                                char tname[64];
                                format_target_expr(ins->ops[0].imm, tname, sizeof(tname));
                                snprintf(unproven_reason, sizeof(unproven_reason), "calls uncontracted routine `%s`", tname);
                            }
                        } else {
                            uint32_t miss_vecs = 0;
                            uint32_t miss_regs = cstate_apply_callee(&cur, callee, &miss_vecs);
                            if ((miss_regs || miss_vecs) && !value_violation) {
                                value_violation = true;
                                violation_stmt = idx;
                                StrBuf rb; strbuf_init(&rb);
                                format_reg_mask(ctx->arch, miss_regs, miss_vecs, false, &rb);
                                snprintf(value_violation_reason, sizeof(value_violation_reason),
                                         "call to `%s` reads unavailable contract input %s",
                                         callee->sym_name, rb.data);
                                strbuf_free(&rb);
                            }
                            cur.mod_regs |= (callee->outputs_mask | callee->clobbers_mask);
                            cur.mod_vecs |= (callee->outputs_vec_mask | callee->clobbers_vec_mask);
                            cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                            if (callee->has_stack_max && cur.stack_depth >= 0) {
                                uint64_t sub_peak = (uint64_t)cur.stack_depth + 8 + callee->stack_max;
                                if (sub_peak > peak_stack) peak_stack = sub_peak;
                            }
                            if (callee->has_stack_net) cur.stack_depth += callee->stack_net;
                            if (callee->noreturn) falls_through = false;
                        }
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "indirect `call` cannot be statically verified");
                        falls_through = false;
                    }
                } else if (strcmp(m, "jmp") == 0 && st->adv.mechanical_call_target) {
                    falls_through = false;
                    int tsid = resolve_expr_to_label_sym(ctx, st, st->adv.mechanical_call_target);
                    const ContractDecl *callee = (tsid >= 0)
                        ? find_contract_for_sym(ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name) : NULL;
                    if (!callee) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason),
                                 "mechanical tail target has no contract");
                    } else {
                        uint32_t miss_vecs = 0;
                        uint32_t miss_regs = cstate_apply_callee(&cur, callee, &miss_vecs);
                        if ((miss_regs || miss_vecs) && !value_violation) {
                            value_violation = true;
                            violation_stmt = idx;
                            StrBuf rb; strbuf_init(&rb);
                            format_reg_mask(ctx->arch, miss_regs, miss_vecs, false, &rb);
                            snprintf(value_violation_reason, sizeof(value_violation_reason),
                                     "mechanical tail to `%s` reads unavailable contract input %s",
                                     callee->sym_name, rb.data);
                            strbuf_free(&rb);
                        }
                        cur.mod_regs |= callee->outputs_mask | callee->clobbers_mask;
                        cur.mod_vecs |= callee->outputs_vec_mask | callee->clobbers_vec_mask;
                        cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                        if (callee->has_stack_max && cur.stack_depth >= 0) {
                            uint64_t sub_peak = (uint64_t)cur.stack_depth + callee->stack_max;
                            if (sub_peak > peak_stack) peak_stack = sub_peak;
                        }
                        if (callee->has_stack_net) cur.stack_depth += callee->stack_net;
                        if (!callee->noreturn) {
                            saw_ret = true;
                            actual_regs |= cur.mod_regs;
                            actual_vecs |= cur.mod_vecs;
                            actual_flags = actual_flags || cur.mod_flags;
                            if (cur.stack_depth != expected_net) {
                                net_mismatch = true;
                                actual_net = cur.stack_depth;
                                violation_stmt = idx;
                            }
                        }
                    }
                } else if (strcmp(m, "jmp") == 0) {
                    falls_through = false;
                    if (ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM) {
                        int tsid = resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm);
                        if (tsid >= 0 && ctx->syms[tsid].kind == SYM_LABEL && tsid != sym_idx) {
                            const ContractDecl *callee = find_contract_for_sym(
                                ctx, ctx->syms[tsid].module_idx, ctx->syms[tsid].name);
                            if (callee) {
                                cur.mod_regs |= (callee->outputs_mask | callee->clobbers_mask);
                                cur.mod_vecs |= (callee->outputs_vec_mask | callee->clobbers_vec_mask);
                                cur.mod_flags = cur.mod_flags || callee->clobbers_flags;
                                if (callee->has_stack_max && cur.stack_depth >= 0) {
                                    uint64_t sub_peak = (uint64_t)cur.stack_depth + callee->stack_max;
                                    if (sub_peak > peak_stack) peak_stack = sub_peak;
                                }
                                if (!callee->noreturn) {
                                    saw_ret = true;
                                    actual_regs |= cur.mod_regs;
                                    actual_vecs |= cur.mod_vecs;
                                    actual_flags = actual_flags || cur.mod_flags;
                                    if (cd->noreturn) { ret_in_noreturn = true; violation_stmt = idx; }
                                    if (cur.stack_depth != expected_net) {
                                        net_mismatch = true;
                                        actual_net = cur.stack_depth;
                                        violation_stmt = idx;
                                    }
                                }
                            } else {
                                branch_target_idx = find_label_stmt_idx(ctx, tsid);
                            }
                        } else if (tsid >= 0) {
                            branch_target_idx = find_label_stmt_idx(ctx, tsid);
                        } else if (!any_unproven) {
                            any_unproven = true;
                            unproven_stmt = idx;
                            snprintf(unproven_reason, sizeof(unproven_reason), "unresolvable jump target");
                        }
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "indirect `jmp` cannot be statically verified");
                    }
                } else if (m[0] == 'j' && is_x86_cc_name(m + 1)) {
                    int tsid = (ins->op_count == 1 && ins->ops[0].kind == X86_OP_IMM)
                                   ? resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm) : -1;
                    if (tsid >= 0) {
                        branch_target_idx = find_label_stmt_idx(ctx, tsid);
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "unresolvable conditional jump target");
                    }
                } else if (strcmp(m, "push") == 0 && ins->op_count == 1) {
                    cur.stack_depth += 8;
                    if (ins->ops[0].kind == X86_OP_REG && ins->ops[0].reg.cls == X86_REG_GP64 && ins->ops[0].reg.num != 4) {
                        cstate_save_slot(&cur, cur.stack_depth, ins->ops[0].reg.num);
                    }
                } else if (strcmp(m, "pop") == 0 && ins->op_count == 1) {
                    if (ins->ops[0].kind == X86_OP_REG && ins->ops[0].reg.cls == X86_REG_GP64) {
                        int rn = ins->ops[0].reg.num;
                        if (rn == 4) {
                            if (!any_unproven) { any_unproven = true; unproven_stmt = idx; snprintf(unproven_reason, sizeof(unproven_reason), "pop into rsp"); }
                        } else if (!cstate_try_restore(&cur, cur.stack_depth, rn)) {
                            cur.mod_regs |= (1u << rn);
                        }
                    }
                    cur.stack_depth -= 8;
                } else if ((strcmp(m, "sub") == 0 || strcmp(m, "add") == 0) && ins->op_count == 2 &&
                           ins->ops[0].kind == X86_OP_REG && ins->ops[0].reg.cls == X86_REG_GP64 && ins->ops[0].reg.num == 4) {
                    cur.mod_flags = true;
                    int64_t imm = 0;
                    if (ins->ops[1].kind == X86_OP_IMM && eval_const_i64(ctx, st, ins->ops[1].imm, &imm)) {
                        if (strcmp(m, "sub") == 0) cur.stack_depth += imm;
                        else cur.stack_depth -= imm;
                    } else if (!any_unproven) {
                        any_unproven = true;
                        unproven_stmt = idx;
                        snprintf(unproven_reason, sizeof(unproven_reason), "dynamic stack pointer adjustment `%s rsp, ...`", m);
                    }
                } else if (strcmp(m, "movsb") == 0) {
                    cur.mod_regs |= (1u << 6) | (1u << 7); /* rsi, rdi */
                    if (ins->pfx_rep) cur.mod_regs |= (1u << 1); /* rcx */
                } else if (strcmp(m, "stosb") == 0) {
                    cur.mod_regs |= (1u << 7); /* rdi */
                    if (ins->pfx_rep) cur.mod_regs |= (1u << 1); /* rcx */
                } else if (strcmp(m, "cpuid") == 0) {
                    cur.mod_regs |= (1u << 0) | (1u << 1) | (1u << 2) | (1u << 3); /* rax, rcx, rdx, rbx */
                } else if (strcmp(m, "xgetbv") == 0) {
                    cur.mod_regs |= (1u << 0) | (1u << 2); /* rax, rdx */
                } else if (strcmp(m, "div") == 0 || strcmp(m, "idiv") == 0 || (strcmp(m, "mul") == 0 && ins->op_count == 1)) {
                    cur.mod_regs |= (1u << 0) | (1u << 2); /* rax, rdx */
                    cur.mod_flags = true;
                } else if (strcmp(m, "xchg") == 0 && ins->op_count == 2) {
                    if (ins->ops[0].kind == X86_OP_REG) cur.mod_regs |= x86_reg_bit(ins->ops[0].reg);
                    if (ins->ops[1].kind == X86_OP_REG) cur.mod_regs |= x86_reg_bit(ins->ops[1].reg);
                } else if (strcmp(m, "mov") == 0 && ins->op_count == 2 &&
                           ins->ops[0].kind == X86_OP_MEM && ins->ops[0].base.cls == X86_REG_GP64 &&
                           ins->ops[0].base.num == 4 && ins->ops[0].index.cls == X86_REG_NONE) {
                    int64_t off = 0;
                    if (eval_const_i64(ctx, st, ins->ops[0].disp, &off)) {
                        if (ins->ops[1].kind == X86_OP_REG && ins->ops[1].reg.cls == X86_REG_GP64) {
                            cstate_save_slot(&cur, cur.stack_depth - off, ins->ops[1].reg.num);
                        } else {
                            cstate_invalidate_slot(&cur, cur.stack_depth - off);
                        }
                    }
                } else if (strcmp(m, "mov") == 0 && ins->op_count == 2 &&
                           ins->ops[0].kind == X86_OP_REG && ins->ops[0].reg.cls == X86_REG_GP64 &&
                           ins->ops[1].kind == X86_OP_MEM && ins->ops[1].base.cls == X86_REG_GP64 &&
                           ins->ops[1].base.num == 4 && ins->ops[1].index.cls == X86_REG_NONE) {
                    int rn = ins->ops[0].reg.num;
                    int64_t off = 0;
                    bool restored = false;
                    if (eval_const_i64(ctx, st, ins->ops[1].disp, &off)) {
                        restored = cstate_try_restore(&cur, cur.stack_depth - off, rn);
                    }
                    if (!restored) cur.mod_regs |= (1u << rn);
                } else {
                    /* General x86 / SSE / AVX / FMA instruction */
                    bool is_simd = (m[0] == 'v');
                    for (int k = 0; !is_simd && k < ins->op_count; k++) {
                        if (ins->ops[k].kind == X86_OP_REG &&
                            (ins->ops[k].reg.cls == X86_REG_XMM || ins->ops[k].reg.cls == X86_REG_YMM)) {
                            is_simd = true;
                        }
                    }
                    if (is_simd) {
                        const char *bm = (m[0] == 'v') ? (m + 1) : m;
                        bool simd_flags = (strcmp(bm, "ucomiss") == 0 || strcmp(bm, "ucomisd") == 0 ||
                                           strcmp(bm, "comiss") == 0 || strcmp(bm, "comisd") == 0 ||
                                           strcmp(bm, "ptest") == 0);
                        if (simd_flags) cur.mod_flags = true;
                        if (strcmp(m, "vzeroall") == 0) {
                            cur.mod_vecs |= 0xFFFFu;
                        } else if (!simd_flags && strcmp(m, "vzeroupper") != 0 &&
                                   ins->op_count >= 1 && ins->ops[0].kind == X86_OP_REG) {
                            if (ins->ops[0].reg.cls == X86_REG_XMM || ins->ops[0].reg.cls == X86_REG_YMM) {
                                cur.mod_vecs |= (1u << ins->ops[0].reg.num);
                            } else {
                                cur.mod_regs |= x86_reg_bit(ins->ops[0].reg);
                            }
                        }
                    } else {
                        bool writes_flags = !(strcmp(m, "mov") == 0 || strcmp(m, "movzx") == 0 ||
                                              strcmp(m, "movsx") == 0 || strcmp(m, "movsxd") == 0 ||
                                              strcmp(m, "lea") == 0 || strcmp(m, "nop") == 0 ||
                                              strcmp(m, "bswap") == 0 || strncmp(m, "cmov", 4) == 0 ||
                                              strncmp(m, "set", 3) == 0);
                        if (writes_flags) cur.mod_flags = true;
                        bool writes_dst = !(strcmp(m, "cmp") == 0 || strcmp(m, "test") == 0 ||
                                            strcmp(m, "nop") == 0 || strcmp(m, "cld") == 0 ||
                                            strcmp(m, "std") == 0);
                        if (writes_dst && ins->op_count >= 1 && ins->ops[0].kind == X86_OP_REG) {
                            uint32_t b = x86_reg_bit(ins->ops[0].reg);
                            if (b == (1u << 4)) {
                                if (!any_unproven) {
                                    any_unproven = true;
                                    unproven_stmt = idx;
                                    snprintf(unproven_reason, sizeof(unproven_reason), "unmodeled write to rsp in `%s`", m);
                                }
                            } else {
                                cur.mod_regs |= b;
                            }
                        }
                    }
                }
            }

            if (!callsite_ef.is_call && !callsite_ef.is_ret) {
                uint32_t gp_written = (cur.mod_regs & ~prior_mod_regs) |
                                     (skip_value_read ? 0 : callsite_ef.reg_write_full);
                uint32_t vec_written = cur.mod_vecs & ~prior_mod_vecs;
                if (ctx->arch == ARCH_AARCH64) {
                    gp_written |= a64_contract_gp_writes((const A64Insn *)st->insn_data);
                    vec_written |= a64_contract_vec_writes((const A64Insn *)st->insn_data);
                    gp_written &= ~(1u << 31);
                } else {
                    gp_written |= x86_contract_writes((const X86Insn *)st->insn_data);
                }
                cstate_define_regs(&cur, gp_written, vec_written);
            }

            if (cur.stack_depth >= 0 && (uint64_t)cur.stack_depth > peak_stack) {
                peak_stack = (uint64_t)cur.stack_depth;
            }

            if (branch_target_idx >= 0 && (size_t)branch_target_idx < ctx->stmt_len) {
                bool conflict = false;
                if (cstate_merge(&states[branch_target_idx], &cur, &conflict)) {
                    wl[wl_tail++] = (size_t)branch_target_idx;
                    if (wl_tail == wl_cap) wl_tail = 0;
                }
                if (conflict && !any_unproven) {
                    any_unproven = true;
                    unproven_stmt = (size_t)branch_target_idx;
                    snprintf(unproven_reason, sizeof(unproven_reason),
                             "inconsistent stack depth at branch target");
                }
            }
            if (falls_through && idx + 1 < ctx->stmt_len) {
                bool conflict = false;
                if (cstate_merge(&states[idx + 1], &cur, &conflict)) {
                    wl[wl_tail++] = idx + 1;
                    if (wl_tail == wl_cap) wl_tail = 0;
                }
                if (conflict && !any_unproven) {
                    any_unproven = true;
                    unproven_stmt = idx + 1;
                    snprintf(unproven_reason, sizeof(unproven_reason),
                             "inconsistent stack depth at fallthrough merge");
                }
            }
        }

        if (steps >= MAX_STEPS && !any_unproven) {
            any_unproven = true;
            snprintf(unproven_reason, sizeof(unproven_reason), "analysis step limit reached");
        }

        /* For noreturn routines, accumulate modified state from all visited statements */
        if (cd->noreturn && !saw_ret) {
            for (size_t k = 0; k < ctx->stmt_len; k++) {
                if (states[k].visited) {
                    actual_regs |= states[k].mod_regs;
                    actual_vecs |= states[k].mod_vecs;
                    actual_flags = actual_flags || states[k].mod_flags;
                }
            }
        }

        uint32_t bad_regs = actual_regs & ~permitted_regs;
        uint32_t bad_vecs = actual_vecs & ~permitted_vecs;
        bool bad_flags = actual_flags && !cd->clobbers_flags;
        bool bad_stack_max = cd->has_stack_max && (peak_stack > cd->stack_max);
        bool violated = (bad_regs != 0) || (bad_vecs != 0) || bad_flags || bad_stack_max ||
                        net_mismatch || ret_in_noreturn ||
                        (!any_unproven && (value_violation || output_missing || output_vec_missing));

        ContractStatus status = CONTRACT_PROVEN;
        StrBuf det;
        strbuf_init(&det);

        if (violated) {
            status = CONTRACT_VIOLATED;
            if (bad_regs != 0 || bad_vecs != 0) {
                StrBuf rb;
                strbuf_init(&rb);
                format_reg_mask(ctx->arch, bad_regs, bad_vecs, false, &rb);
                strbuf_printf(&det, "unpermitted register clobber (%s)", rb.data);
                strbuf_free(&rb);
            }
            if (bad_flags) {
                if (det.len > 0) strbuf_append(&det, "; ");
                strbuf_append(&det, "unpermitted flags clobber");
            }
            if (value_violation) {
                if (det.len > 0) strbuf_append(&det, "; ");
                strbuf_append(&det, value_violation_reason);
            }
            if (output_missing || output_vec_missing) {
                if (det.len > 0) strbuf_append(&det, "; ");
                StrBuf rb; strbuf_init(&rb);
                format_reg_mask(ctx->arch, output_missing, output_vec_missing, false, &rb);
                strbuf_printf(&det, "contract output lacks a defined or preserved value on return (%s)", rb.data);
                strbuf_free(&rb);
            }
            if (bad_stack_max) {
                if (det.len > 0) strbuf_append(&det, "; ");
                strbuf_printf(&det, "peak stack %llu exceeds stack_max %llu",
                              (unsigned long long)peak_stack, (unsigned long long)cd->stack_max);
            }
            if (net_mismatch) {
                if (det.len > 0) strbuf_append(&det, "; ");
                strbuf_printf(&det, "net stack displacement %lld != expected %lld on ret",
                              (long long)actual_net, (long long)expected_net);
            }
            if (ret_in_noreturn) {
                if (det.len > 0) strbuf_append(&det, "; ");
                strbuf_append(&det, "noreturn routine reaches `ret`");
            }
        } else if (any_unproven || (!cd->noreturn && !saw_ret)) {
            status = CONTRACT_UNPROVEN;
            if (any_unproven) {
                strbuf_append(&det, unproven_reason);
            } else {
                strbuf_append(&det, "no reachable `ret` observed along modeled paths");
            }
        } else {
            status = CONTRACT_PROVEN;
            StrBuf act_sb, perm_sb;
            strbuf_init(&act_sb); strbuf_init(&perm_sb);
            format_reg_mask(ctx->arch, actual_regs, actual_vecs, actual_flags, &act_sb);
            format_reg_mask(ctx->arch, permitted_regs, permitted_vecs, cd->clobbers_flags, &perm_sb);
            strbuf_printf(&det, "actual clobbers {%s} subset of permitted {%s}; stack peak=%llu, net=%lld",
                          act_sb.data, perm_sb.data,
                          (unsigned long long)peak_stack, (long long)actual_net);
            strbuf_free(&act_sb); strbuf_free(&perm_sb);
        }

        contract_result_push(out, (ContractResult){
            .module_idx = cd->module_idx,
            .mod_name = xstrdup(ctx->modules[cd->module_idx].mod_name),
            .sym_name = xstrdup(cd->sym_name),
            .loc = cd->loc,
            .status = status,
            .permitted_regs = permitted_regs,
            .actual_regs = actual_regs,
            .permitted_vecs = permitted_vecs,
            .actual_vecs = actual_vecs,
            .permitted_flags = cd->clobbers_flags,
            .actual_flags = actual_flags,
            .has_stack_max = cd->has_stack_max,
            .permitted_stack_max = cd->stack_max,
            .actual_stack_max = peak_stack,
            .expected_stack_net = expected_net,
            .actual_stack_net = actual_net,
            .stack_known = !any_unproven,
            .detail = xstrdup(det.data),
        });

        /* Emit default advisor finding for VIOLATED or UNPROVEN contracts */
        if (status == CONTRACT_VIOLATED && !is_rule_hidden(opts, "contract-violation") &&
            !is_suppressed_at(ctx, cd->module_idx, cd->loc.line, "contract-violation")) {
            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);
            strbuf_printf(&msg, "Contract VIOLATED for `%s.%s`: %s.",
                          ctx->modules[cd->module_idx].mod_name, cd->sym_name, det.data);
            format_reg_mask(ctx->arch, actual_regs, actual_vecs, actual_flags, &act);
            format_reg_mask(ctx->arch, permitted_regs, permitted_vecs, cd->clobbers_flags, &can);
            strbuf_printf(&evs, "reachable path from `%s` violated declared contract (%s)", cd->sym_name, det.data);
            strbuf_append(&cs, "contract verification: VIOLATED (0 bytes emitted)");
            report_push(out, (AdviseFinding){
                .rule_id = "contract-violation",
                .kind = ADV_PROVEN,
                .module_idx = cd->module_idx,
                .loc = cd->loc,
                .stmt_start = (size_t)entry_idx,
                .stmt_end = violation_stmt,
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
        } else if (status == CONTRACT_UNPROVEN && !is_rule_hidden(opts, "contract-unproven") &&
                   !is_suppressed_at(ctx, cd->module_idx, cd->loc.line, "contract-unproven")) {
            StrBuf msg, act, can, evs, cs;
            strbuf_init(&msg); strbuf_init(&act); strbuf_init(&can); strbuf_init(&evs); strbuf_init(&cs);
            strbuf_printf(&msg, "Contract UNPROVEN for `%s.%s`: %s.",
                          ctx->modules[cd->module_idx].mod_name, cd->sym_name, det.data);
            strbuf_printf(&act, "static proof stopped at %s:%d",
                          ctx->stmts[unproven_stmt].loc.file ? ctx->stmts[unproven_stmt].loc.file : "<mem>",
                          ctx->stmts[unproven_stmt].loc.line);
            strbuf_append(&can, "add contracts to direct callees or simplify dynamic stack/indirect transfers");
            strbuf_printf(&evs, "reason: %s", det.data);
            strbuf_append(&cs, "contract verification: UNPROVEN (distinct from PROVEN and VIOLATED)");
            report_push(out, (AdviseFinding){
                .rule_id = "contract-unproven",
                .kind = ADV_PROVEN,
                .module_idx = cd->module_idx,
                .loc = cd->loc,
                .stmt_start = (size_t)entry_idx,
                .stmt_end = unproven_stmt,
                .message = msg.data,
                .actual_text = act.data,
                .candidate_text = can.data,
                .evidence_text = evs.data,
                .cost_scope_text = cs.data,
            });
        }

        strbuf_free(&det);
        free(states);
        free(wl);
    }
}

void advise_format_contracts(const AdviseReport *r, StrBuf *sb) {
    if (!r || r->contract_len == 0) return;
    strbuf_append(sb, "# Kyogre Contract Verification\n");
    for (size_t i = 0; i < r->contract_len; i++) {
        const ContractResult *c = &r->contracts[i];
        const char *st = (c->status == CONTRACT_PROVEN) ? "PROVEN" :
                         (c->status == CONTRACT_VIOLATED) ? "VIOLATED" : "UNPROVEN";
        strbuf_printf(sb, "[%-8s] %s.%s (%s:%d) — %s\n",
                      st,
                      c->mod_name ? c->mod_name : "?",
                      c->sym_name ? c->sym_name : "?",
                      c->loc.file ? c->loc.file : "<mem>",
                      c->loc.line,
                      c->detail ? c->detail : "");
    }
}

void advise_print_contracts(const AdviseReport *r, FILE *out) {
    StrBuf sb;
    strbuf_init(&sb);
    advise_format_contracts(r, &sb);
    if (sb.len > 0) fwrite(sb.data, 1, sb.len, out);
    strbuf_free(&sb);
}

/* ==== Region CPU Feature Enforcement ==== */

static uint32_t x86_insn_required_features(const X86Insn *ins) {
    const char *m = ins->mnemonic;
    uint32_t req = 0;
    bool has_ymm = false;
    for (int k = 0; k < ins->op_count; k++) {
        if (ins->ops[k].kind == X86_OP_REG && ins->ops[k].reg.cls == X86_REG_YMM) {
            has_ymm = true;
            break;
        }
    }
    if (strncmp(m, "vfmadd", 6) == 0 || strncmp(m, "vfmsub", 6) == 0 ||
        strncmp(m, "vfnmadd", 7) == 0 || strncmp(m, "vfnmsub", 7) == 0) {
        req |= CPU_FEAT_FMA3 | CPU_FEAT_AVX;
    } else if (strncmp(m, "vpbroadcast", 11) == 0 ||
               strcmp(m, "vpermq") == 0 || strcmp(m, "vpermd") == 0 ||
               strcmp(m, "vperm2i128") == 0 || strcmp(m, "vinserti128") == 0 ||
               strcmp(m, "vextracti128") == 0 ||
               (has_ymm && strncmp(m, "vp", 2) == 0)) {
        req |= CPU_FEAT_AVX2;
    } else if (m[0] == 'v') {
        req |= CPU_FEAT_AVX;
    } else if (strcmp(m, "pmulld") == 0 || strcmp(m, "pcmpeqq") == 0 ||
               strcmp(m, "pcmpgtq") == 0 || strcmp(m, "ptest") == 0 ||
               strcmp(m, "packusdw") == 0 || strncmp(m, "pblend", 6) == 0 ||
               strncmp(m, "blend", 5) == 0 || strncmp(m, "round", 5) == 0 ||
               strcmp(m, "dpps") == 0 || strcmp(m, "dppd") == 0 ||
               strcmp(m, "pminsb") == 0 || strcmp(m, "pminsd") == 0 ||
               strcmp(m, "pminuw") == 0 || strcmp(m, "pminud") == 0 ||
               strcmp(m, "pmaxsb") == 0 || strcmp(m, "pmaxsd") == 0 ||
               strcmp(m, "pmaxuw") == 0 || strcmp(m, "pmaxud") == 0) {
        req |= CPU_FEAT_SSE41;
    }
    return req;
}

static uint32_t expand_cpu_features(uint32_t mask) {
    if (mask & CPU_FEAT_AVX2)  mask |= CPU_FEAT_AVX | CPU_FEAT_SSE41 | CPU_FEAT_SSE2;
    if (mask & CPU_FEAT_AVX)   mask |= CPU_FEAT_SSE41 | CPU_FEAT_SSE2;
    if (mask & CPU_FEAT_SSE41) mask |= CPU_FEAT_SSE2;
    return mask;
}

static const char *first_missing_feat_name(uint32_t missing) {
    if (missing & CPU_FEAT_FMA3)  return "fma3";
    if (missing & CPU_FEAT_AVX2)  return "avx2";
    if (missing & CPU_FEAT_AVX)   return "avx";
    if (missing & CPU_FEAT_SSE41) return "sse41";
    if (missing & CPU_FEAT_SSE2)  return "sse2";
    if (missing & CPU_FEAT_ASIMD) return "asimd";
    return "unknown";
}

static int stmt_direct_target_sym(const AsmContext *ctx, const Stmt *st) {
    if (st->kind != STMT_INSN || !st->insn_data) return -1;
    if (ctx->arch == ARCH_X86) {
        const X86Insn *ins = (const X86Insn *)st->insn_data;
        const char *m = ins->mnemonic;
        bool is_ctrl = (strcmp(m, "call") == 0 || strcmp(m, "jmp") == 0 ||
                        (m[0] == 'j' && m[1] != '\0'));
        if (!is_ctrl || ins->op_count != 1 || ins->ops[0].kind != X86_OP_IMM) return -1;
        return resolve_expr_to_label_sym(ctx, st, ins->ops[0].imm);
    } else if (ctx->arch == ARCH_AARCH64) {
        const A64Insn *ins = (const A64Insn *)st->insn_data;
        const char *m = ins->mnemonic;
        int op_idx = -1;
        if (strcmp(m, "bl") == 0 || strcmp(m, "b") == 0 || strncmp(m, "b.", 2) == 0) op_idx = 0;
        else if (strcmp(m, "cbz") == 0 || strcmp(m, "cbnz") == 0) op_idx = 1;
        else if (strcmp(m, "tbz") == 0 || strcmp(m, "tbnz") == 0) op_idx = 2;
        if (op_idx < 0 || op_idx >= ins->op_count || ins->ops[op_idx].kind != A64_OP_IMM) return -1;
        return resolve_expr_to_label_sym(ctx, st, ins->ops[op_idx].imm);
    }
    return -1;
}

static void check_region_features(const AsmContext *ctx, const AdviseOptions *opts, AdviseReport *out) {
    if (is_rule_hidden(opts, "cpu-feature-mismatch")) return;
    if (ctx->region_len == 0) return;

    /* Compute transitive effective CPU feature requirements per region */
    uint32_t *eff_req = xcalloc(ctx->region_len, sizeof(uint32_t));
    for (size_t r = 0; r < ctx->region_len; r++) {
        eff_req[r] = ctx->regions[r].req_features;
    }
    if (ctx->arch == ARCH_X86) {
        for (size_t i = 0; i < ctx->stmt_len; i++) {
            const Stmt *st = &ctx->stmts[i];
            if (st->kind != STMT_INSN || !st->insn_data) continue;
            if (st->source_region_idx < 0 || (size_t)st->source_region_idx >= ctx->region_len) continue;
            eff_req[st->source_region_idx] |= x86_insn_required_features((const X86Insn *)st->insn_data);
        }
    }
    bool changed = true;
    while (changed) {
        changed = false;
        for (size_t i = 0; i < ctx->stmt_len; i++) {
            const Stmt *st = &ctx->stmts[i];
            if (st->source_region_idx < 0 || (size_t)st->source_region_idx >= ctx->region_len) continue;
            int tsym = stmt_direct_target_sym(ctx, st);
            if (tsym < 0) continue;
            int treg = ctx->syms[tsym].region_idx;
            if (treg < 0 || (size_t)treg >= ctx->region_len) continue;
            uint32_t merged = eff_req[st->source_region_idx] | eff_req[treg];
            if (merged != eff_req[st->source_region_idx]) {
                eff_req[st->source_region_idx] = merged;
                changed = true;
            }
        }
    }

    for (size_t i = 0; i < ctx->stmt_len; i++) {
        const Stmt *st = &ctx->stmts[i];
        if (st->kind != STMT_INSN || !st->insn_data) continue;
        if (st->source_region_idx < 0 || (size_t)st->source_region_idx >= ctx->region_len) continue;
        const Region *reg = &ctx->regions[st->source_region_idx];
        if ((reg->attrs & REG_ATTR_HAS_REQUIRES) == 0) continue;
        if (is_suppressed_at(ctx, st->module_idx, st->loc.line, "cpu-feature-mismatch")) continue;

        uint32_t avail = expand_cpu_features(reg->req_features);

        /* 1. Direct instruction feature check */
        if (ctx->arch == ARCH_X86) {
            const X86Insn *ins = (const X86Insn *)st->insn_data;
            uint32_t missing = x86_insn_required_features(ins) & ~avail;
            if (missing != 0) {
                const char *miss_name = first_missing_feat_name(missing);
                char msg[256];
                snprintf(msg, sizeof(msg),
                         "instruction '%s' requires CPU feature '%s', which is not declared in region '%s'",
                         ins->mnemonic, miss_name, reg->name);
                AdviseFinding f;
                memset(&f, 0, sizeof(f));
                f.rule_id = "cpu-feature-mismatch";
                f.kind = ADV_PROVEN;
                f.loc = st->loc;
                f.message = xstrdup(msg);
                f.actual_text = xstrdup(ins->mnemonic);
                f.candidate_text = xstrdup("move instruction to a region declaring the required feature or add it to `requires=`");
                f.evidence_text = xstrdup("enclosing region has explicit `requires=` without the required CPU extension");
                f.cost_scope_text = xstrdup("correctness (prevents #UD on CPUs without the extension)");
                report_push(out, f);
                continue;
            }
        }

        /* 2. Transitive direct call/branch target check */
        int tsym = stmt_direct_target_sym(ctx, st);
        if (tsym >= 0) {
            int treg_idx = ctx->syms[tsym].region_idx;
            if (treg_idx >= 0 && (size_t)treg_idx < ctx->region_len &&
                treg_idx != st->source_region_idx) {
                uint32_t missing = eff_req[treg_idx] & ~avail;
                if (missing != 0) {
                    const Region *treg = &ctx->regions[treg_idx];
                    const char *miss_name = first_missing_feat_name(missing);
                    const char *sym_name = ctx->syms[tsym].name ? ctx->syms[tsym].name : "<target>";
                    char msg[256];
                    snprintf(msg, sizeof(msg),
                             "call/branch to '%s' (region '%s') transitively requires CPU feature '%s', which is not declared in region '%s'",
                             sym_name, treg->name, miss_name, reg->name);
                    AdviseFinding f;
                    memset(&f, 0, sizeof(f));
                    f.rule_id = "cpu-feature-mismatch";
                    f.kind = ADV_PROVEN;
                    f.loc = st->loc;
                    f.message = xstrdup(msg);
                    f.actual_text = xstrdup(sym_name);
                    f.candidate_text = xstrdup("guard dispatch outside `requires=` baseline regions, add the feature to `requires=`, or annotate with `// advise:ignore cpu-feature-mismatch`");
                    f.evidence_text = xstrdup("callee region transitively requires a CPU extension absent from caller region's `requires=`");
                    f.cost_scope_text = xstrdup("correctness (prevents #UD via unguarded cross-tier call)");
                    report_push(out, f);
                }
            }
        }
    }

    free(eff_req);
}

/* ==== Top-Level Entry & Formatting ==== */

bool advise_analyze(const AsmContext *ctx, const ByteBuf *bin,
                    const AdviseOptions *opts, AdviseReport *out) {
    if (!ctx || !bin || !out) return false;
    advise_report_init(out);

    CfgInfo cfg;
    cfg_build(ctx, &cfg);

    /* Machine-checkable contracts & explicit CPU feature hygiene */
    check_contracts(ctx, opts, out);
    check_region_features(ctx, opts, out);

    /* Proven rules (default on) */
    check_smaller_immediate(ctx, bin, opts, out);
    check_repeat_zero_test(ctx, bin, &cfg, opts, out);
    check_zero_branch(ctx, bin, &cfg, opts, out);
    check_redundant_move(ctx, bin, opts, out);
    check_zero_idiom(ctx, bin, &cfg, opts, out);
    check_test_immediate_zero(ctx, bin, &cfg, opts, out);
    check_branch_to_next(ctx, bin, &cfg, opts, out);
    check_multiply_add(ctx, bin, &cfg, opts, out);
    check_address_arithmetic(ctx, bin, &cfg, opts, out);
    check_constant_materialization(ctx, bin, &cfg, opts, out);
    check_direct_match_dispatch(ctx, bin, opts, out);

    /* Conditional / intent rules (--intent only) */
    check_flag_source(ctx, &cfg, opts, out);
    check_paired_memory(ctx, bin, &cfg, opts, out);
    check_indexed_memory(ctx, bin, &cfg, opts, out);
    check_tail_call(ctx, &cfg, opts, out);
    check_leaf_frame(ctx, &cfg, opts, out);
    check_loop_backedge(ctx, &cfg, opts, out);
    check_accumulator_chain(ctx, &cfg, opts, out);
    check_vectorization(ctx, &cfg, opts, out);

    if (out->len > 1) {
        qsort(out->items, out->len, sizeof(AdviseFinding), cmp_findings);
        deduplicate_competing(out);
    }

    cfg_free(&cfg);
    return true;
}

void advise_format_report(const AdviseReport *r, bool explain, StrBuf *sb) {
    for (size_t i = 0; i < r->len; i++) {
        const AdviseFinding *f = &r->items[i];
        const char *file = f->loc.file ? f->loc.file : "<input>";
        if (i > 0) strbuf_append(sb, "\n");
        strbuf_printf(sb, "%s:%d:%d [%s]\n%s\n",
                      file, f->loc.line, f->loc.col, f->rule_id, f->message);
        if (explain) {
            strbuf_printf(sb, "  span: %s:%d:%d\n", file, f->loc.line, f->loc.col);
            strbuf_printf(sb, "  actual: %s\n", f->actual_text ? f->actual_text : "");
            strbuf_printf(sb, "  %s: %s\n",
                          f->kind == ADV_INTENT ? "alternative intent" : "candidate",
                          f->candidate_text ? f->candidate_text : "");
            strbuf_printf(sb, "  evidence: %s\n", f->evidence_text ? f->evidence_text : "");
            strbuf_printf(sb, "  cost scope: %s\n", f->cost_scope_text ? f->cost_scope_text : "");
        }
    }
}

void advise_print_report(const AdviseReport *r, bool explain, FILE *out) {
    StrBuf sb;
    strbuf_init(&sb);
    advise_format_report(r, explain, &sb);
    if (sb.len > 0) {
        fwrite(sb.data, 1, sb.len, out);
    }
    strbuf_free(&sb);
}
