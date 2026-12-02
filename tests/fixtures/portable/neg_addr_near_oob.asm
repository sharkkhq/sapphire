// Negative: addr.near out of +/- 1 MiB range on AArch64 (no silent fallback to adrp+add)
fn:
    do portable
        let p @ abi.ret0
        addr.near @p, far_sym
        ret
    end
fill 0x100010, 0
far_sym:
    qword 0
