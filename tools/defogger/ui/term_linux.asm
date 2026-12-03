// tools/defogger/ui/term_linux.asm — Layer 2: Linux x86-64 Terminal Raw Mode, SIGWINCH, Winsize & I/O
// Dependencies: std/abi/linux.asm, std/os/linux.asm
// Regions: rodata, bss, text

if_arch x86_64
else
    assert 0
end

bits 64

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux

// ---- Linux Terminal ioctl & signal constants (x86-64) ----
TCGETS            = 0x5401
TCSETS            = 0x5402
TIOCGWINSZ        = 0x5413

// termios flags (x86-64 Linux)
IGNBRK            = 0x0001
BRKINT            = 0x0002
PARMRK            = 0x0008
ISTRIP            = 0x0020
INLCR             = 0x0040
IGNCR             = 0x0080
ICRNL             = 0x0100
IXON              = 0x0400
OPOST             = 0x0001
ECHO              = 0x0008
ECHONL            = 0x0040
ICANON            = 0x0002
ISIG              = 0x0001
IEXTEN            = 0x8000
CSIZE             = 0x0030
PARENB            = 0x0100
CS8               = 0x0030
VMIN_IDX          = 6
VTIME_IDX         = 5

SYS_RT_SIGACTION  = 13
SYS_RT_SIGRETURN  = 15
SIGWINCH          = 28
SA_RESTORER       = 0x04000000

struct Termios
    c_iflag: u32        // +0
    c_oflag: u32        // +4
    c_cflag: u32        // +8
    c_lflag: u32        // +12
    c_line:  u8         // +16
    c_cc:    u8[32]     // +17
    _pad0:   u8[3]      // +49
    c_ispeed: u32       // +52
    c_ospeed: u32       // +56
end
assert Termios.SIZE == 60

struct Winsize
    ws_row:    u16      // +0
    ws_col:    u16      // +2
    ws_xpixel: u16      // +4
    ws_ypixel: u16      // +6
end
assert Winsize.SIZE == 8

struct KernelSigaction
    sa_handler:  u64    // +0
    sa_flags:    u64    // +8
    sa_restorer: u64    // +16
    sa_mask:     u64    // +24
end
assert KernelSigaction.SIZE == 32

struct TermLinuxCtx
    fd_in:      i32         // +0
    fd_out:     i32         // +4
    is_raw:     u32         // +8
    is_tty:     u32         // +12
    orig_tios:  u8[60]      // +16
    _pad0:      u32         // +76
end
assert TermLinuxCtx.SIZE == 80

// ---- Contracts ----
contract term_linux_sigwinch_handler
    inputs    rdi
    outputs   none
    clobbers  none
    stack_max 0
    stack_net 0
end

contract term_linux_sigreturn
    inputs    none
    outputs   none
    clobbers  rax
    stack_max 0
    noreturn
end

contract term_linux_enter
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

contract term_linux_leave
    inputs    rdi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract term_linux_winsize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 40
    stack_net 0
end

contract term_linux_poll_read
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract term_linux_take_winch
    inputs    none
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract term_linux_write_frame
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 0
    stack_net 0
end

region rodata, align=8
// Enter: alt screen, hide cursor, SGR 1006 mouse, bracketed paste, clear+home
seq_term_enter:
    byte 0x1B, "[?1049h"
    byte 0x1B, "[?25l"
    byte 0x1B, "[?1000h"
    byte 0x1B, "[?1006h"
    byte 0x1B, "[?2004h"
    byte 0x1B, "[2J", 0x1B, "[H"
SEQ_TERM_ENTER_LEN = $ - seq_term_enter

// Leave: disable bracketed paste, disable mouse, show cursor, reset SGR, leave alt screen
seq_term_leave:
    byte 0x1B, "[?2004l"
    byte 0x1B, "[?1006l"
    byte 0x1B, "[?1000l"
    byte 0x1B, "[?25h"
    byte 0x1B, "[0m"
    byte 0x1B, "[?1049l"
SEQ_TERM_LEAVE_LEN = $ - seq_term_leave
end

region data, align=8
g_sigwinch_pending:
    qword 0
end

region text, align=16

term_linux_sigwinch_handler:
    mov qword [rel g_sigwinch_pending], 1
    ret

term_linux_sigreturn:
    mov eax, SYS_RT_SIGRETURN
    syscall
    ud2

// term_linux_take_winch() -> rax = 1 if SIGWINCH occurred since last check, else 0
term_linux_take_winch:
    mov rax, qword [rel g_sigwinch_pending]
    test rax, rax
    jz .tltw_ret
    mov qword [rel g_sigwinch_pending], 0
.tltw_ret:
    ret

// term_linux_enter(rdi=TermLinuxCtx*, rsi=fd_in, rdx=fd_out) -> rax = 0 on ok
term_linux_enter:
    push rbx
    push r12
    sub rsp, 128                    // [rsp+0..59]=raw termios, [rsp+64..95]=KernelSigaction
    mov rbx, rdi
    mov dword [rbx + TermLinuxCtx.fd_in], esi
    mov dword [rbx + TermLinuxCtx.fd_out], edx
    mov dword [rbx + TermLinuxCtx.is_raw], 0
    mov dword [rbx + TermLinuxCtx.is_tty], 0

    // Save original termios via ioctl(fd_in, TCGETS, &orig_tios)
    mov edi, esi
    mov esi, TCGETS
    lea rdx, [rbx + TermLinuxCtx.orig_tios]
    call linux.ioctl
    test rax, rax
    js .tle_not_tty

    mov dword [rbx + TermLinuxCtx.is_tty], 1

    // Copy orig_tios (60 bytes) to stack raw_tios
    xor ecx, ecx
.tle_cp:
    cmp ecx, Termios.SIZE
    jae .tle_raw
    mov al, byte [rbx + TermLinuxCtx.orig_tios + rcx]
    mov byte [rsp + rcx], al
    inc ecx
    jmp .tle_cp

.tle_raw:
    // Configure raw mode (cfmakeraw equivalent)
    mov eax, dword [rsp + Termios.c_iflag]
    and eax, ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON)
    mov dword [rsp + Termios.c_iflag], eax

    mov eax, dword [rsp + Termios.c_oflag]
    and eax, ~OPOST
    mov dword [rsp + Termios.c_oflag], eax

    mov eax, dword [rsp + Termios.c_lflag]
    and eax, ~(ECHO | ECHONL | ICANON | ISIG | IEXTEN)
    mov dword [rsp + Termios.c_lflag], eax

    mov eax, dword [rsp + Termios.c_cflag]
    and eax, ~(CSIZE | PARENB)
    or eax, CS8
    mov dword [rsp + Termios.c_cflag], eax

    mov byte [rsp + Termios.c_cc + VMIN_IDX], 1
    mov byte [rsp + Termios.c_cc + VTIME_IDX], 0

    mov edi, dword [rbx + TermLinuxCtx.fd_in]
    mov esi, TCSETS
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .tle_not_tty
    mov dword [rbx + TermLinuxCtx.is_raw], 1

.tle_not_tty:
    // Install SIGWINCH handler via rt_sigaction(SIGWINCH, &sa, 0, 8)
    lea rax, [rel term_linux_sigwinch_handler]
    mov qword [rsp + 64 + KernelSigaction.sa_handler], rax
    mov qword [rsp + 64 + KernelSigaction.sa_flags], SA_RESTORER
    lea rax, [rel term_linux_sigreturn]
    mov qword [rsp + 64 + KernelSigaction.sa_restorer], rax
    mov qword [rsp + 64 + KernelSigaction.sa_mask], 0

    mov eax, SYS_RT_SIGACTION
    mov edi, SIGWINCH
    lea rsi, [rsp + 64]
    xor edx, edx
    mov r10d, 8
    syscall

    // Emit terminal enter escape sequence in one write
    mov edi, dword [rbx + TermLinuxCtx.fd_out]
    lea rsi, [rel seq_term_enter]
    mov edx, SEQ_TERM_ENTER_LEN
    call linux.write

    xor eax, eax
    add rsp, 128
    pop r12
    pop rbx
    ret

// term_linux_leave(rdi=TermLinuxCtx*)
term_linux_leave:
    push rbx
    sub rsp, 16
    mov rbx, rdi

    mov edi, dword [rbx + TermLinuxCtx.fd_out]
    lea rsi, [rel seq_term_leave]
    mov edx, SEQ_TERM_LEAVE_LEN
    call linux.write

    cmp dword [rbx + TermLinuxCtx.is_raw], 0
    je .tll_done
    mov edi, dword [rbx + TermLinuxCtx.fd_in]
    mov esi, TCSETS
    lea rdx, [rbx + TermLinuxCtx.orig_tios]
    call linux.ioctl
    mov dword [rbx + TermLinuxCtx.is_raw], 0

.tll_done:
    add rsp, 16
    pop rbx
    ret

// term_linux_winsize(rdi=TermLinuxCtx*, rsi=u32* out_cols, rdx=u32* out_rows) -> rax=0 ok, -1 fallback (80x24)
term_linux_winsize:
    push rbx
    push r12
    sub rsp, 16                     // Winsize at [rsp+0]
    mov rbx, rsi
    mov r12, rdx

    mov edi, dword [rdi + TermLinuxCtx.fd_out]
    mov esi, TIOCGWINSZ
    mov rdx, rsp
    call linux.ioctl
    test rax, rax
    js .tlw_fallback
    movzx eax, word [rsp + Winsize.ws_col]
    movzx ecx, word [rsp + Winsize.ws_row]
    test eax, eax
    jz .tlw_fallback
    test ecx, ecx
    jz .tlw_fallback
    mov dword [rbx], eax
    mov dword [r12], ecx
    xor eax, eax
    add rsp, 16
    pop r12
    pop rbx
    ret
.tlw_fallback:
    mov dword [rbx], 80
    mov dword [r12], 24
    mov rax, -1
    add rsp, 16
    pop r12
    pop rbx
    ret

// term_linux_poll_read(rdi=fd_in, rsi=buf, rdx=cap, rcx=timeout_ms) -> rax = bytes_read (>0), 0=timeout/EINTR, <0=EOF/err
term_linux_poll_read:
    push rbx
    push r12
    push r13
    sub rsp, 16                     // PollFd at [rsp+0]
    mov ebx, edi
    mov r12, rsi
    mov r13, rdx

    mov dword [rsp + sys.PollFd.fd], ebx
    mov word [rsp + sys.PollFd.events], sys.POLLIN
    mov word [rsp + sys.PollFd.revents], 0

    mov rdi, rsp
    mov esi, 1
    mov rdx, rcx
    call linux.poll
    test rax, rax
    jz .tlpr_zero                   // timeout
    jns .tlpr_ready
    // EINTR (-4) -> return 0 so caller checks SIGWINCH
    cmp rax, -sys.EINTR
    je .tlpr_zero
    jmp .tlpr_done
.tlpr_ready:
    movzx eax, word [rsp + sys.PollFd.revents]
    test eax, sys.POLLIN
    jnz .tlpr_read
    test eax, sys.POLLHUP | sys.POLLERR
    jnz .tlpr_eof
    jmp .tlpr_zero
.tlpr_read:
    mov edi, ebx
    mov rsi, r12
    mov rdx, r13
    call linux.read
    test rax, rax
    jz .tlpr_eof                    // EOF on stdin -> -1
    cmp rax, -sys.EINTR
    je .tlpr_zero
    jmp .tlpr_done
.tlpr_eof:
    mov rax, -1
    jmp .tlpr_done
.tlpr_zero:
    xor eax, eax
.tlpr_done:
    add rsp, 16
    pop r13
    pop r12
    pop rbx
    ret

// term_linux_write_frame(rdi=fd_out, rsi=buf, rdx=len) -> rax = bytes written or -errno
// Single write() syscall per frame (as required by architecture §8.3).
term_linux_write_frame:
    test rdx, rdx
    jz .tlwf_zero
    mov eax, sys.SYS_WRITE
    syscall
    ret
.tlwf_zero:
    xor eax, eax
    ret

end
