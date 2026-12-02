// Negative: physical register operand in addr.near
fn:
    do portable
        addr.near x0, sym
        ret
    end
sym:
    qword 0
