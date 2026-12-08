// tools/defogger/ui/term_linux.asm — Zero-byte compatibility shim forwarding to std/tui/term_linux.asm
import "std/tui/term_linux.asm" as impl

struct TermLinuxCtx, layout=c
    _raw: u8[impl.TermLinuxCtx.SIZE]
end
assert TermLinuxCtx.SIZE == impl.TermLinuxCtx.SIZE

alias term_linux_enter       = impl.enter
alias term_linux_leave       = impl.leave
alias term_linux_winsize     = impl.winsize
alias term_linux_poll_read   = impl.poll_read
alias term_linux_take_winch  = impl.take_winch
alias term_linux_write_frame = impl.write_frame

region rodata, align=8
    emit impl.rodata
end

region data, align=8
    emit impl.data
end

region text, align=16
    emit impl.text
end
