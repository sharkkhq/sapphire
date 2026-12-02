// Negative fixture: physical register in portable frame save
f:
    do portable
        frame save x19, align 16
        end
        ret
    end
