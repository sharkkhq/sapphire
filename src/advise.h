#ifndef KYOGRE_ADVISE_H
#define KYOGRE_ADVISE_H

#include "asm_core.h"

/* Advice kind per assembly-guidance.md */
typedef enum {
    ADV_PROVEN = 0, /* default: proven synchronous architectural equivalence + measured local benefit */
    ADV_INTENT = 1, /* opt-in (--intent): certain source fact + intentional behavior difference */
} AdviseKind;

/* Architecture applicability bitmask for rules */
enum {
    ADV_ARCH_X86     = 1u << 0,
    ADV_ARCH_AARCH64 = 1u << 1,
    ADV_ARCH_BOTH    = ADV_ARCH_X86 | ADV_ARCH_AARCH64,
};

/* Declarative rule definition record ("Adding a rule" section) */
typedef struct {
    const char *id;
    uint32_t arch_mask;
    int bits;
    AdviseKind kind;
    const char *pattern;
    const char *required_facts;
    const char *observation_points;
    const char *proof_or_intent;
    const char *exclusions;
    const char *benefit_metric;
} AdviseRuleDef;

/* Options for `kyogre advise` */
typedef struct {
    bool include_intent;    /* --intent */
    bool explain;           /* --explain */
    bool show_contracts;    /* --contracts: print full proven/violated/unproven contract table */
    const char **hide_rules;/* --hide RULE (repeatable) */
    size_t hide_count;
} AdviseOptions;

/* Contract verification status */
typedef enum {
    CONTRACT_PROVEN = 0,
    CONTRACT_VIOLATED = 1,
    CONTRACT_UNPROVEN = 2,
} ContractStatus;

typedef struct {
    int module_idx;
    char *mod_name;
    char *sym_name;
    SrcLoc loc;
    char *file_owned;
    ContractStatus status;
    uint32_t permitted_regs;
    uint32_t actual_regs;
    uint32_t permitted_vecs;
    uint32_t actual_vecs;
    bool permitted_flags;
    bool actual_flags;
    bool has_stack_max;
    uint64_t permitted_stack_max;
    uint64_t actual_stack_max;
    int64_t expected_stack_net;
    int64_t actual_stack_net;
    bool stack_known;
    char *detail; /* violation or unproven reason, or proof summary */
} ContractResult;

/* One reported finding */
typedef struct {
    const char *rule_id;
    AdviseKind kind;
    int module_idx;
    SrcLoc loc;
    char *file_owned;       /* owned copy of loc.file so report outlives AsmContext */
    size_t stmt_start;
    size_t stmt_end;        /* inclusive statement range */
    int64_t local_bytes_saved;
    int64_t local_insns_saved;
    int64_t image_bytes_saved;
    bool alignment_absorbed;

    char *message;          /* 1-line author-facing observation + choice */
    char *actual_text;      /* --explain: actual expansion & bytes */
    char *candidate_text;   /* --explain: candidate spelling or alternative intent */
    char *evidence_text;    /* --explain: proof or intent evidence */
    char *cost_scope_text;  /* --explain: local vs image cost scope */
} AdviseFinding;

typedef struct {
    AdviseFinding *items;
    size_t len;
    size_t cap;
    ContractResult *contracts;
    size_t contract_len;
    size_t contract_cap;
} AdviseReport;

/* Rule registry & build/test validation */
const AdviseRuleDef *advise_get_rules(size_t *out_count);
bool advise_validate_rules(void);

/* Report lifecycle */
void advise_report_init(AdviseReport *r);
void advise_report_free(AdviseReport *r);

/* Run read-only guidance analysis on an already-assembled AsmContext (with ctx->collect_advise=true) */
bool advise_analyze(const AsmContext *ctx, const ByteBuf *bin,
                    const AdviseOptions *opts, AdviseReport *out);

/* Format report to output stream (stdout for CLI, or StrBuf for tests) */
void advise_print_report(const AdviseReport *r, bool explain, FILE *out);
void advise_format_report(const AdviseReport *r, bool explain, StrBuf *sb);
void advise_print_contracts(const AdviseReport *r, FILE *out);
void advise_format_contracts(const AdviseReport *r, StrBuf *sb);

#endif /* KYOGRE_ADVISE_H */
