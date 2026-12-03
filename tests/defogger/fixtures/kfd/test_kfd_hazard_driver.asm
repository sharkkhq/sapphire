// tests/defogger/fixtures/kfd/test_kfd_hazard_driver.asm — Pure-Kyogre Offline KFD Hazard Guard Unit Test
// Verifies the declarative device/kernel hazard table, uname parsing, mock-vtable SUSPEND_QUEUES
// refusal on gfx1032 (100301) under Linux 7.2.x, allow on gfx1036 (100306) & Linux 7.3.0,
// batch-mode refusal of --unsafe-known-kernel-bug, one-shot override, and SIGKILL hazard detection.
// Zero /dev/kfd access; 100% offline.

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
import "tools/defogger/arch/gpu/rdna/types.asm" as rt
import "tools/defogger/arch/gpu/rdna/tables.asm" as rdnatbl
import "tools/defogger/arch/gpu/rdna/decode.asm" as rd
import "tools/defogger/arch/gpu/rdna/format.asm" as rf
import "tools/defogger/provenance/sidecar.asm" as sidecar
import "tools/defogger/target/kfd/abi.asm" as kabi
import "tools/defogger/target/kfd/sys.asm" as ksys
import "tools/defogger/target/kfd/cwsr.asm" as cwsr
import "tools/defogger/target/kfd/hazard.asm" as haz
import "tools/defogger/target/kfd/client.asm" as kfd
import "tools/defogger/target/kfd/commands.asm" as kcmd

ehdr:
    emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=bss_end - rw_start)

// Mock KFD ioctl: handles GET_QUEUE_SNAPSHOT (returns g_mock_qcnt) and SUSPEND_QUEUES (increments counter)
contract mock_ioctl
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end
mock_ioctl:
    cmp esi, kabi.AMDKFD_IOC_DBG_TRAP
    jne .ok
    mov eax, dword [rdx + kabi.KfdDbgTrapArgs.op]
    cmp eax, kabi.KFD_IOC_DBG_TRAP_GET_QUEUE_SNAPSHOT
    je .qsnap
    cmp eax, kabi.KFD_IOC_DBG_TRAP_SUSPEND_QUEUES
    je .susp
.ok:
    xor eax, eax
    ret
.qsnap:
    mov ecx, dword [g_mock_qcnt]
    mov dword [rdx + kabi.KfdDbgTrapArgs.u2_lo], ecx
    xor eax, eax
    ret
.susp:
    inc dword [g_susp_calls]
    mov eax, dword [rdx + kabi.KfdDbgTrapArgs.u2_lo]
    ret

contract mock_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8, r9, r10, r11, flags
    stack_max 0
    stack_net 0
end
mock_close:
    xor eax, eax
    ret

contract _start
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r15, flags
    noreturn
end
_start:
    sub rsp, 64

    // 1. Test kfd_parse_uname_release
    lea rdi, [rel s_rel_7215]
    lea rsi, [rsp]
    call haz.kfd_parse_uname_release
    cmp eax, 1
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.major], 7
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.minor], 2
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.patch], 15
    jne .fail1

    lea rdi, [rel s_rel_73]
    lea rsi, [rsp]
    call haz.kfd_parse_uname_release
    cmp eax, 1
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.major], 7
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.minor], 3
    jne .fail1
    cmp dword [rsp + haz.KfdKernelVer.patch], 0
    jne .fail1

    lea rdi, [rel s_rel_bad]
    lea rsi, [rsp]
    call haz.kfd_parse_uname_release
    test eax, eax
    jnz .fail1

    // 2. Initialize mock KfdSession with both gfx1032 (57311/100301) and gfx1036 (6471/100306)
    lea rdi, [g_sess]
    call kfd.kfd_session_init
    lea rdi, [g_sess]
    lea rsi, [rel mock_ops_vtable]
    call kfd.kfd_set_ops

    mov dword [g_sess + kfd.KfdSession.attached], 1
    mov dword [g_sess + kfd.KfdSession.kfd_fd], 99
    mov dword [g_sess + kfd.KfdSession.pid], 12345
    mov dword [g_sess + kfd.KfdSession.dev_count], 2
    mov dword [g_sess + kfd.KfdSession.queue_count], 2
    mov dword [g_mock_qcnt], 2
    mov dword [g_susp_calls], 0

    // Device 0: gfx1032 (gpu_id=57311, gfx_target=100301)
    mov dword [g_sess + kfd.KfdSession.devices + kabi.KfdDbgDeviceInfoEntry.gpu_id], 57311
    mov dword [g_sess + kfd.KfdSession.devices + kabi.KfdDbgDeviceInfoEntry.gfx_target_version], 100301
    // Device 1: gfx1036 (gpu_id=6471, gfx_target=100306)
    mov dword [g_sess + kfd.KfdSession.devices + 128 + kabi.KfdDbgDeviceInfoEntry.gpu_id], 6471
    mov dword [g_sess + kfd.KfdSession.devices + 128 + kabi.KfdDbgDeviceInfoEntry.gfx_target_version], 100306

    // Queue 0 on gfx1032 (gpu_id=57311), Queue 1 on gfx1036 (gpu_id=6471)
    mov dword [g_sess + kfd.KfdSession.queues + kabi.KfdQueueSnapshotEntry.queue_id], 0
    mov dword [g_sess + kfd.KfdSession.queues + kabi.KfdQueueSnapshotEntry.gpu_id], 57311
    mov dword [g_sess + kfd.KfdSession.queues + 64 + kabi.KfdQueueSnapshotEntry.queue_id], 1
    mov dword [g_sess + kfd.KfdSession.queues + 64 + kabi.KfdQueueSnapshotEntry.gpu_id], 6471

    // Set mocked kernel release = 7.2.15-4-omarchy
    lea rdi, [g_sess]
    lea rsi, [rel s_rel_7215]
    call kfd.kfd_set_kernel_ver
    cmp eax, 1
    jne .fail2

    // 3. Direct kfd_suspend_queues(ALL) MUST be refused (-EPERM) with 0 ioctl calls
    lea rdi, [g_sess]
    mov esi, kfd.KFD_ALL_QUEUES
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, -sys.EPERM
    jne .fail3
    cmp dword [g_susp_calls], 0
    jne .fail3
    cmp qword [g_sess + kfd.KfdSession.last_hazard], 0
    je .fail3

    // 4. Direct kfd_suspend_queues(qid=0 on gfx1032) MUST be refused (-EPERM)
    lea rdi, [g_sess]
    xor esi, esi
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, -sys.EPERM
    jne .fail4
    cmp dword [g_susp_calls], 0
    jne .fail4

    // 5. Direct kfd_suspend_queues(qid=1 on gfx1036) MUST succeed (1 ioctl call)
    lea rdi, [g_sess]
    mov esi, 1
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, 1
    jne .fail5
    cmp dword [g_susp_calls], 1
    jne .fail5

    // 6. CLI dispatch in batch_mode=1: "suspend" and "suspend --unsafe-known-kernel-bug" MUST BOTH be refused
    lea rdi, [g_sess]
    mov esi, 12345
    lea rdx, [rel s_cmd_susp]
    mov ecx, s_cmd_susp_end - s_cmd_susp
    xor r8d, r8d
    mov r9d, 1
    call kcmd.kfd_cmd_dispatch
    cmp dword [g_susp_calls], 1
    jne .fail6

    lea rdi, [g_sess]
    mov esi, 12345
    lea rdx, [rel s_cmd_unsafe]
    mov ecx, s_cmd_unsafe_end - s_cmd_unsafe
    xor r8d, r8d
    mov r9d, 1
    call kcmd.kfd_cmd_dispatch
    cmp dword [g_susp_calls], 1
    jne .fail6

    // 7. One-shot unsafe_override=1 allows SUSPEND_QUEUES once, then auto-clears
    mov dword [g_sess + kfd.KfdSession.unsafe_override], 1
    lea rdi, [g_sess]
    xor esi, esi
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, 1
    jne .fail7
    cmp dword [g_susp_calls], 2
    jne .fail7
    cmp dword [g_sess + kfd.KfdSession.unsafe_override], 0
    jne .fail7

    // 8. On Linux 7.3.0 (outside 7.2.x), gfx1032 suspend MUST succeed
    lea rdi, [g_sess]
    lea rsi, [rel s_rel_73]
    call kfd.kfd_set_kernel_ver
    lea rdi, [g_sess]
    xor esi, esi
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, 1
    jne .fail8
    cmp dword [g_susp_calls], 3
    jne .fail8

    // 9. Test SIGKILL hazard detection: 7.2.15 attached -> hazard; 7.3 -> none; detached -> none
    lea rdi, [g_sess]
    call kfd.kfd_check_kill_hazard
    test rax, rax
    jnz .fail9

    lea rdi, [g_sess]
    lea rsi, [rel s_rel_7215]
    call kfd.kfd_set_kernel_ver
    lea rdi, [g_sess]
    call kfd.kfd_check_kill_hazard
    test rax, rax
    jz .fail9

    mov dword [g_sess + kfd.KfdSession.attached], 0
    lea rdi, [g_sess]
    call kfd.kfd_check_kill_hazard
    test rax, rax
    jnz .fail9

    // 10. Late-attach without complete observation -> MUST REFUSE (-EPERM), even if gpu_ids are present
    mov dword [g_sess + kfd.KfdSession.attached], 1
    mov dword [g_sess + kfd.KfdSession.kfd_obs_complete], 0
    mov dword [g_sess + kfd.KfdSession.kfd_acq_count], 2
    mov dword [g_sess + kfd.KfdSession.kfd_acq_gpu_ids + 0], 57311
    mov dword [g_sess + kfd.KfdSession.kfd_acq_gpu_ids + 4], 6471
    lea rdi, [g_sess]
    xor esi, esi                    // qid=0 on gfx1032
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, -sys.EPERM
    jne .fail10
    cmp dword [g_susp_calls], 3
    jne .fail10

    // 11. Complete observation, missing one node (only 57311 observed, 6471 missing) -> MUST REFUSE (-EPERM)
    lea rdi, [g_sess]
    mov esi, 12345
    call kfd.kfd_begin_vm_observation
    lea rdi, [g_sess]
    mov esi, 57311
    xor edx, edx                    // ret == 0
    call kfd.kfd_record_acquire_vm
    cmp eax, 1
    jne .fail11
    lea rdi, [g_sess]
    xor esi, esi
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, -sys.EPERM
    jne .fail11
    cmp dword [g_susp_calls], 3
    jne .fail11

    // 12. ACQUIRE_VM failure on second node (ret == -EINVAL) -> MUST NOT record, MUST REFUSE (-EPERM)
    lea rdi, [g_sess]
    mov esi, 6471
    mov rdx, -sys.EINVAL
    call kfd.kfd_record_acquire_vm
    test eax, eax
    jnz .fail12
    cmp dword [g_sess + kfd.KfdSession.kfd_acq_fail_cnt], 1
    jne .fail12
    lea rdi, [g_sess]
    xor esi, esi
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, -sys.EPERM
    jne .fail12
    cmp dword [g_susp_calls], 3
    jne .fail12

    // 13. Launched-and-observed ACQUIRE_VM == 0 on ALL nodes (57311 + 6471) -> MUST ALLOW without unsafe_override
    lea rdi, [g_sess]
    mov esi, 6471
    xor edx, edx                    // ret == 0
    call kfd.kfd_record_acquire_vm
    cmp eax, 1
    jne .fail13
    lea rdi, [g_sess]
    xor esi, esi                    // qid=0 on gfx1032
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, 1
    jne .fail13
    cmp dword [g_susp_calls], 4
    jne .fail13

    // Also verify kfd_sync_vm_evidence transfers observed ids cleanly
    mov dword [rsp + 0], 57311
    mov dword [rsp + 4], 6471
    mov dword [g_sess + kfd.KfdSession.kfd_obs_complete], 0
    mov dword [g_sess + kfd.KfdSession.kfd_acq_count], 0
    lea rdi, [g_sess]
    mov esi, 12345
    mov edx, 1
    lea rcx, [rsp]
    mov r8d, 2
    xor r9d, r9d
    call kfd.kfd_sync_vm_evidence
    lea rdi, [g_sess]
    mov esi, kfd.KFD_ALL_QUEUES
    xor edx, edx
    call kfd.kfd_suspend_queues
    cmp rax, 2
    jne .fail13
    cmp dword [g_susp_calls], 5
    jne .fail13

    lea rdi, [rel s_pass]
    call io.write_cstr
    xor edi, edi
    call linux.exit

.fail10:
    mov edi, 10
    call linux.exit
.fail11:
    mov edi, 11
    call linux.exit
.fail12:
    mov edi, 12
    call linux.exit
.fail13:
    mov edi, 13
    call linux.exit

.fail1:
    mov edi, 1
    call linux.exit
.fail2:
    mov edi, 2
    call linux.exit
.fail3:
    mov edi, 3
    call linux.exit
.fail4:
    mov edi, 4
    call linux.exit
.fail5:
    mov edi, 5
    call linux.exit
.fail6:
    mov edi, 6
    call linux.exit
.fail7:
    mov edi, 7
    call linux.exit
.fail8:
    mov edi, 8
    call linux.exit
.fail9:
    mov edi, 9
    call linux.exit

emit linux.text
emit mem.text
emit str.text
emit fmt.text
emit sha.text
emit psys.text
emit io.text
emit rd.text
emit rf.text
emit sidecar.text
emit ksys.text
emit cwsr.text
emit haz.text
emit kfd.text
emit kcmd.text

emit rdnatbl.rodata
emit rf.rodata
emit ksys.rodata
emit haz.rodata
emit kfd.rodata
emit kcmd.rodata

align 8
mock_ops_vtable:  // advise:vtable ksys.KfdOpsVtable
    qword mock_ioctl
    qword mock_close

s_rel_7215:     byte "7.2.15-4-omarchy", 0
s_rel_73:       byte "7.3.0-rc1", 0
s_rel_bad:      byte "invalid", 0
s_cmd_susp:     byte "suspend"
s_cmd_susp_end:
s_cmd_unsafe:   byte "suspend --unsafe-known-kernel-bug"
s_cmd_unsafe_end:
s_pass:         byte "KFD_HAZARD_OFFLINE_PASS checks=13", 10, 0
text_end:

align 4096
rw_start:
file_end:
region bss, nobits
    g_sess:       reserve kfd.KfdSession, align=16
    g_mock_qcnt:  reserve u32, align=4
    g_susp_calls: reserve u32, align=4
end
emit bss
bss_end:
