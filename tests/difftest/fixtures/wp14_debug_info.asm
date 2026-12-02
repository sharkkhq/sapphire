// Minimal portable debug_info stub for WP14 difftest & standalone contract verification

SEA_DATA_ITEM = 0
SEA_DECL      = 8
SEA_TARGET    = 16
SEA_META      = 24
SEA_PROV      = 32
SEA_EMIT_FILE = 40
SEA_EMIT_LINE = 48
SEA_EMIT_EXP  = 56
SEA_SIZE      = 64

contract record_shader_emit
    inputs    abi.arg0, state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

record_shader_emit:
    do portable
        let sea @ abi.arg0, t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + kyogre.ST_PROV_CALLS]
        t0 += 1
        mem64[state + kyogre.ST_PROV_CALLS] = t0
        t1 = mem64[sea + SEA_TARGET]
        mem64[state + kyogre.ST_PROV_LAST_TGT] = t1
        ret
    end
