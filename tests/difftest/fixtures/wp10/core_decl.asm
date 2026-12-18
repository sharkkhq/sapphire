// WP10 stub for module core_decl
kf_asimd: byte "asimd", 0
kf_sse2:  byte "sse2", 0
kf_sse41: byte "sse4.1", 0
kf_avx:   byte "avx", 0
kf_avx2:  byte "avx2", 0
kf_fma3:  byte "fma3", 0
kf_shani: byte "sha-ni", 0

contract validate_asserts
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract emit_region_into_current
    inputs    state, abi.arg0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end
contract expand_region_emits
    inputs    state, abi.arg0
    clobbers  abi.volatile_gp, flags
    stack_max 64
    stack_net 0
end
align 4
validate_asserts:
    do
        ret
    end
align 4
emit_region_into_current:
expand_region_emits:
    do
        ret
    end
