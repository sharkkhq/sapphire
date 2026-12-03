// tests/defogger/fixtures/kfd/test_kfd_sig_driver.asm — Offline unit test for KFD signal-handler cleanup
// Pure Kyogre x86-64 assembly, zero libc, zero /dev/kfd access.
// Installs real Linux rt_sigaction + sigaltstack handlers, injects a mock KfdOpsVtable that
// records every ioctl/close call, raises a real SIGTERM (then SIGINT), and verifies the exact
// cleanup sequence: RESUME_QUEUES -> SET_WAVE_LAUNCH_MODE(NORMAL) -> DBG_TRAP DISABLE -> close fds.

bits 64
org 0x400000

import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.asm" as mem
import "std/str.asm" as str
import "std/fmt.asm" as fmt
import "std/crypto/sha256.asm" as sha
import "tools/defogger/platform/linux/sys.asm" as psys
import "tools/defogger/platform/linux/io.asm" as io
import "tools/defogger/target/kfd/abi.asm" as kabi
import "tools/defogger/target/kfd/sys.asm" as ksys
import "tools/defogger/target/kfd/cwsr.asm" as cwsr
import "tools/defogger/target/kfd/hazard.asm" as haz
import "tools/defogger/target/kfd/client.asm" as kfd
import "tools/defogger/target/kfd/signal.asm" as ksig

struct MockCall
    kind:  u32                  // +0  1=ioctl, 2=close
    fd:    i32                  // +4
    req:   u32                  // +8
    op:    u32                  // +12 KfdDbgTrapArgs.op
    arg0:  u64                  // +16 KfdDbgTrapArgs.u0
end
assert MockCall.SIZE == 24

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

contract mock_ioctl
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 16
    stack_net 0
end

contract mock_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 16
    stack_net 0
end

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    noreturn
end

// mock_ioctl(fd=edi, req=rsi, arg=rdx) -> rax = 0 (or 2 for RESUME_QUEUES)
mock_ioctl:
    mov ecx, dword [g_log_cnt]
    cmp ecx, 16
    jae .ret_ok
    imul r8, rcx, MockCall.SIZE
    lea r9, [g_log]
    add r9, r8
    mov dword [r9 + MockCall.kind], 1
    mov dword [r9 + MockCall.fd], edi
    mov dword [r9 + MockCall.req], esi
    mov eax, dword [rdx + kabi.KfdDbgTrapArgs.op]
    mov dword [r9 + MockCall.op], eax
    mov r10, qword [rdx + kabi.KfdDbgTrapArgs.u0]
    mov qword [r9 + MockCall.arg0], r10
    inc ecx
    mov dword [g_log_cnt], ecx
    cmp eax, kabi.KFD_IOC_DBG_TRAP_RESUME_QUEUES
    jne .ret_ok
    mov eax, 2
    ret
.ret_ok:
    xor eax, eax
    ret

// mock_close(fd=edi) -> rax = 0
mock_close:
    mov ecx, dword [g_log_cnt]
    cmp ecx, 16
    jae .ret_ok
    imul r8, rcx, MockCall.SIZE
    lea r9, [g_log]
    add r9, r8
    mov dword [r9 + MockCall.kind], 2
    mov dword [r9 + MockCall.fd], edi
    mov dword [r9 + MockCall.req], 0
    mov dword [r9 + MockCall.op], 0
    mov qword [r9 + MockCall.arg0], 0
    inc ecx
    mov dword [g_log_cnt], ecx
.ret_ok:
    xor eax, eax
    ret

_start:
    sub rsp, 32

    // 1. Initialize KfdSession with mock vtable and synthetic active state
    lea rdi, [g_sess]
    call kfd.kfd_session_init
    lea rdi, [g_sess]
    lea rsi, [rel mock_ops_vtable]
    call kfd.kfd_set_ops

    mov dword [g_sess + kfd.KfdSession.kfd_fd], 77
    mov dword [g_sess + kfd.KfdSession.pipe_r], 78
    mov dword [g_sess + kfd.KfdSession.pipe_w], 79
    mov dword [g_sess + kfd.KfdSession.pid], 4242
    mov dword [g_sess + kfd.KfdSession.attached], 1
    mov dword [g_sess + kfd.KfdSession.suspended], 1
    mov dword [g_sess + kfd.KfdSession.susp_count], 2
    mov dword [g_sess + kfd.KfdSession.susp_ids + 0], 10
    mov dword [g_sess + kfd.KfdSession.susp_ids + 4], 20
    mov dword [g_sess + kfd.KfdSession.launch_mode], kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_HALT
    mov dword [g_log_cnt], 0

    // 2. Install real signal handlers + alternate signal stack, enable offline test mode
    lea rdi, [g_sess]
    lea rsi, [g_altstack]
    mov edx, ksig.KFD_ALTSTACK_SIZE
    call ksig.kfd_sig_install
    test rax, rax
    js .fail_1

    mov edi, 1
    call ksig.kfd_sig_set_test_mode

    // 3. Deliver real SIGTERM to self (runs kfd_sig_handler on altstack, returns via rt_sigreturn)
    mov edi, ksig.KFD_SIGTERM
    call ksig.kfd_sig_raise_self
    test rax, rax
    js .fail_2

    // 4. Verify signal was handled and exact 6-step cleanup sequence was recorded
    call ksig.kfd_sig_get_last_signum
    cmp eax, ksig.KFD_SIGTERM
    jne .fail_3

    cmp dword [g_log_cnt], 6
    jne .fail_4

    // [0] ioctl(77, AMDKFD_IOC_DBG_TRAP, RESUME_QUEUES)
    lea r8, [g_log]
    cmp dword [r8 + MockCall.kind], 1
    jne .fail_5
    cmp dword [r8 + MockCall.fd], 77
    jne .fail_5
    cmp dword [r8 + MockCall.req], kabi.AMDKFD_IOC_DBG_TRAP
    jne .fail_5
    cmp dword [r8 + MockCall.op], kabi.KFD_IOC_DBG_TRAP_RESUME_QUEUES
    jne .fail_5

    // [1] ioctl(77, AMDKFD_IOC_DBG_TRAP, SET_WAVE_LAUNCH_MODE, mode=NORMAL)
    add r8, MockCall.SIZE
    cmp dword [r8 + MockCall.kind], 1
    jne .fail_6
    cmp dword [r8 + MockCall.op], kabi.KFD_IOC_DBG_TRAP_SET_WAVE_LAUNCH_MODE
    jne .fail_6
    cmp qword [r8 + MockCall.arg0], kabi.KFD_DBG_TRAP_WAVE_LAUNCH_MODE_NORMAL
    jne .fail_6

    // [2] ioctl(77, AMDKFD_IOC_DBG_TRAP, DISABLE)
    add r8, MockCall.SIZE
    cmp dword [r8 + MockCall.kind], 1
    jne .fail_7
    cmp dword [r8 + MockCall.op], kabi.KFD_IOC_DBG_TRAP_DISABLE
    jne .fail_7

    // [3] close(78) pipe_r, [4] close(79) pipe_w, [5] close(77) kfd_fd
    add r8, MockCall.SIZE
    cmp dword [r8 + MockCall.kind], 2
    jne .fail_8
    cmp dword [r8 + MockCall.fd], 78
    jne .fail_8

    add r8, MockCall.SIZE
    cmp dword [r8 + MockCall.kind], 2
    jne .fail_8
    cmp dword [r8 + MockCall.fd], 79
    jne .fail_8

    add r8, MockCall.SIZE
    cmp dword [r8 + MockCall.kind], 2
    jne .fail_8
    cmp dword [r8 + MockCall.fd], 77
    jne .fail_8

    // 5. Verify post-cleanup session state
    cmp dword [g_sess + kfd.KfdSession.attached], 0
    jne .fail_9
    cmp dword [g_sess + kfd.KfdSession.suspended], 0
    jne .fail_9
    cmp dword [g_sess + kfd.KfdSession.kfd_fd], -1
    jne .fail_9
    cmp dword [g_sess + kfd.KfdSession.pipe_r], -1
    jne .fail_9
    cmp dword [g_sess + kfd.KfdSession.pipe_w], -1
    jne .fail_9

    // 6. Deliver second signal (SIGINT) when already detached -> must be a clean no-op
    mov edi, ksig.KFD_SIGINT
    call ksig.kfd_sig_raise_self
    test rax, rax
    js .fail_10
    call ksig.kfd_sig_get_last_signum
    cmp eax, ksig.KFD_SIGINT
    jne .fail_10
    cmp dword [g_log_cnt], 6
    jne .fail_10

    lea rdi, [rel s_pass]
    call io.write_cstr
    xor edi, edi
    call linux.exit

.fail_1:
    mov edi, 11
    call linux.exit
.fail_2:
    mov edi, 12
    call linux.exit
.fail_3:
    mov edi, 13
    call linux.exit
.fail_4:
    mov edi, 14
    call linux.exit
.fail_5:
    mov edi, 15
    call linux.exit
.fail_6:
    mov edi, 16
    call linux.exit
.fail_7:
    mov edi, 17
    call linux.exit
.fail_8:
    mov edi, 18
    call linux.exit
.fail_9:
    mov edi, 19
    call linux.exit
.fail_10:
    mov edi, 20
    call linux.exit

emit linux.text
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit psys.text
emit io.text
emit ksys.text
emit cwsr.text
emit haz.text
emit kfd.text
emit ksig.text

emit ksys.rodata
emit haz.rodata
emit kfd.rodata
emit ksig.rodata

align 8
mock_ops_vtable:  // advise:vtable ksys.KfdOpsVtable
    qword mock_ioctl
    qword mock_close

s_pass: byte "KFD_SIG_OFFLINE_PASS calls=6 order=RESUME,MODE_NORMAL,DISABLE,CLOSE_PR,CLOSE_PW,CLOSE_KFD", 10, 0
text_end:

align 4096
rw_start:
    emit ksig.data
file_end:
region bss, nobits
    g_sess:     reserve kfd.KfdSession, align=16
    g_altstack: reserve u8[ksig.KFD_ALTSTACK_SIZE], align=16
    g_log:      reserve MockCall[16], align=8
    g_log_cnt:  reserve u32, align=4
end
emit bss
bss_end:
