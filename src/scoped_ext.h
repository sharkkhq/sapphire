#ifndef KYOGRE_SCOPED_EXT_H
#define KYOGRE_SCOPED_EXT_H

#include "asm_core.h"

/* Complete machine-effect contract record (8 required fields per spec) */
typedef struct {
    const char *id;
    const char *stage;
    const char *form_target;
    const char *expansion_and_count;
    const char *regs_rw;
    const char *flags_rw;
    const char *memory;
    const char *scratch;
    const char *stack;
    const char *control_flow;
} ExtContract;

/* Build/test-time contract completeness check (returns true iff every contract field is populated) */
bool ext_validate_contracts(void);
const ExtContract *ext_get_contracts(size_t *out_count);

/* Parse and expand a `do ... end` scoped extension block.
 * Assumes `toks[*pos]` is the opening bare `do` identifier. */
bool ext_parse_do_block(AsmContext *ctx, int mod_idx, int *cur_scope, int cur_bits,
                        const Token *toks, size_t ntoks, size_t *pos);

#endif /* KYOGRE_SCOPED_EXT_H */
