// Minimal WP11 debug_info mock
EXP_INCLUDE      = 1
EXP_REGION_EMIT  = 2
EXP_REGION_PARAM = 3

push_exp:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end
pop_exp:
pop_frame_exp:
    do portable
        ret
    end
