// Negative: physical register operand in invoke_ind
fn:
    do portable
        invoke_ind rax
        ret
    end
