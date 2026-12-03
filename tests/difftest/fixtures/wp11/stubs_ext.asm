// Minimal WP11 ext / shdr / enc / dbg mocks
// (ext.asm)
PDOA_TOKS      = 0
PDOA_NTOKS     = 8
PDOA_POS_PTR   = 16
PDOA_MOD       = 24
PDOA_SCOPE_PTR = 32
PDOA_BITS      = 40
PDOA_FILE      = 48
PDOA_SIZE      = 56

parse_do_block:
    do portable
        ret
    end
