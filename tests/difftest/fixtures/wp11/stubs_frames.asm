// Minimal WP11 frames mock
FR_ACTIVE = 0
FR_CDEPTH = 8
FR_LINE   = 16
FR_SIZE   = 184

POA_MOD        = 0
POA_SCOPE      = 8
POA_BITS       = 16
POA_TOKS       = 24
POA_NTOKS      = 32
POA_POS_PTR    = 40
POA_FILE       = 48
POA_KW_LINE    = 56
POA_COND_DEPTH = 64
POA_OUT_FR     = 72
POA_PORTABLE   = 80
POA_SIZE       = 88

MA_TOKS    = 0
MA_NTOKS   = 8
MA_POS_PTR = 16
MA_FILE    = 24
MA_MOD     = 32
MA_SCOPE   = 40
MA_BITS    = 48
MA_SIZE    = 56

lookup_const:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        frame save abi.lr, align 16
            a0 = a1
            addr.near @a1, _fr_k_x
            invoke sys.streq
            if r0 ~= 0 then
                r0 = 42
                r1 = 1
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end
_fr_k_x: byte "x", 0
align 4

emit_epilogue:
    do portable
        ret
    end

try_expand_mech_insn:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

parse_open:
    do portable
        let r0 @ abi.ret0
        r0 = 1
        ret
    end
