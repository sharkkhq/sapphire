// Contrast fixture: `d = s` self-copy MUST still emit `mov` and trigger `[redundant-move]` in advise.
self_eq:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        r0 = a0
        ret
    end
