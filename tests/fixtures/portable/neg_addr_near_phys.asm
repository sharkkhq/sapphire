// Negative: physical register operand in addr.near
fn:
    do
        addr.near x0, sym
        ret
    end
sym:
    qword 0
