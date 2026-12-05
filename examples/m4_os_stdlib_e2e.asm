// examples/m4_os_stdlib_e2e.asm — Zero-C macOS ARM64 OS Stdlib Parity E2E Proof!
// Built with ONLY `./kyogre build --target darwin_a64` + `kyogre_sign` (NO C, NO libc headers, NO codesign!).
// Exercises LIVE on Apple M4:
//   1. std/os/darwin_fs.asm   — mkdir, openat, pwrite64, pread64, lseek, fsync, stat64, file_size, ftruncate, rename, getdirentries64, unlink, rmdir
//   2. std/os/darwin_proc.asm — pipe_create, fork_proc (XNU x1!=0 normalization!), pipe IPC, wait4, exit status 42
//   3. std/os/thread_darwin.asm + std/os/sync_darwin.asm — 4 real OS threads (pthread_create/join via LC_DYLD_CHAINED_FIXUPS),
//      reusable Barrier (4 threads), and contended XNU ulock Mutex (4 x 10,000 = 40,000 exact increments!)
//   4. std/os/net_darwin.asm  — net_resolve_ipv4 ("localhost" & dotted-quad IPv4)

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
import "std/atomic.asm" as atom
import "std/net/http.asm" as http
import "std/net/dns.asm" as dns
import "std/os/darwin.asm" as dos
import "std/os/darwin_fs.asm" as dfs
import "std/os/darwin_proc.asm" as dproc
import "std/os/sync_darwin.asm" as sync
import "std/os/thread_darwin.asm" as dth
import "std/os/kqueue_darwin.asm" as kq
import "std/os/net_darwin.asm" as net

// Shared 4-thread test context (allocated on stack by main thread, passed as void* arg)
struct ThrCtx, layout=c
    bar:     dth.Barrier                // +0..15  (16B)
    mtx:     sync.Mutex                 // +16..23 (8B)
    counter: u64                        // +24..31 (8B non-atomic counter protected by Mutex!)
    serials: u32                        // +32..35 (count of barrier_wait == 1 returns)
    _pad0:   u32                        // +36..39
end
assert ThrCtx.SIZE == 40

// ============================================================================
// Mach-O 64-bit Header (10 Load Commands: libSystem.B.dylib for pthread_create/join!)
// ============================================================================
mach_hdr:
    dword mo.MH_MAGIC_64, mo.CPU_TYPE_ARM64, mo.CPU_SUBTYPE_ARM64_ALL, mo.MH_EXECUTE
    dword 10, cmds_end - cmds_start
    dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
cmds_start:
    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
    qword 0, mo.PAGEZERO_SIZE, 0, 0
    dword 0, 0, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR, data_seg - mach_hdr, 0, data_seg - mach_hdr
    dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
    byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (_start - mach_hdr), text_end - _start
    dword _start - mach_hdr, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (data_seg - mach_hdr), mo.ARM64_PAGE_SIZE, data_seg - mach_hdr, mo.ARM64_PAGE_SIZE
    dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

    dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
    byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
    qword mo.TEXT_VMADDR + (linkedit_seg - mach_hdr), mo.ARM64_PAGE_SIZE, linkedit_seg - mach_hdr, linkedit_end - linkedit_seg
    dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

    dword mo.LC_DYLD_CHAINED_FIXUPS, 16
    dword linkedit_seg - mach_hdr, linkedit_end - linkedit_seg

    dword mo.LC_LOAD_DYLINKER, 32, 12
    byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

    dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
    byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

    dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
    dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

    dword mo.LC_UUID, mo.UUID_CMD_SIZE
    dword 0x676f796b, 0x6f647473, 0x73346d73, 0x636e7973

    dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
    qword _start - mach_hdr, 0
cmds_end:
    fill 64, 0

// ============================================================================
// Worker Thread: barrier_wait + 10,000 Mutex-protected non-atomic increments!
// ============================================================================
align 4
worker_fn:
    frame save x19, x20, x29, x30, align 16
        mov x19, x0                     // ThrCtx*

        // Synchronize all 4 threads at barrier (max contention!)
        add x0, x19, ThrCtx.bar
        bl dth.barrier_wait
        cbz x0, .w_not_ser
        add x0, x19, ThrCtx.serials
        mov w1, 1
        bl atom.atomic_fetch_add_u32
    .w_not_ser:

        // 10,000 contended mutex_lock -> counter++ -> mutex_unlock iterations
        mov x20, 10000
    .w_lp:
        add x0, x19, ThrCtx.mtx
        bl sync.mutex_lock
        ldr x9, [x19, ThrCtx.counter]
        add x9, x9, 1
        str x9, [x19, ThrCtx.counter]
        add x0, x19, ThrCtx.mtx
        bl sync.mutex_unlock
        subs x20, x20, 1
        b.ne .w_lp

        mov x0, 0
    end
    ret

// ============================================================================
// Main Entry Point
// ============================================================================
align 4
_start:
    frame save x19..x24, x29, x30, locals(fds: u32[2], wstatus: u32, _p0: u32, dpos: u64, st: u8[144], rbuf: u8[32], dbuf: u8[512], tctx: ThrCtx, tids: u64[4]), align 16
        // ---- 1. std/os/darwin_fs: mkdir, pwrite64, pread64, lseek, fsync, stat64, file_size, ftruncate, rename, getdirentries64, unlink, rmdir ----
        // Clean any stale temp path first (ignore errors)
        adr x0, s_f2
        bl dfs.unlink
        adr x0, s_f1
        bl dfs.unlink
        adr x0, s_dir
        bl dfs.rmdir

        adr x0, s_dir
        mov x1, 0x1ed                   // 0755
        bl dfs.mkdir
        cbnz x0, .fail

        mov x0, dar.AT_FDCWD
        adr x1, s_f1
        mov x2, dar.O_RDWR | dar.O_CREAT | dar.O_TRUNC
        mov x3, 0x1a4                   // 0644
        bl dos.openat
        cmp x0, 0
        b.lt .fail
        mov x19, x0                     // fd

        // Write "WORLD!!!" at offset 8, then "HELLO___" at offset 0 via pwrite64
        mov x0, x19
        adr x1, s_hi8
        mov x2, 8
        mov x3, 8
        bl dfs.pwrite64
        cmp x0, 8
        b.ne .fail

        mov x0, x19
        adr x1, s_lo8
        mov x2, 8
        mov x3, 0
        bl dfs.pwrite64
        cmp x0, 8
        b.ne .fail

        mov x0, x19
        bl dfs.fsync
        cbnz x0, .fail

        // pread64(fd, rbuf, 16, 0) -> "HELLO___WORLD!!!"
        mov x0, x19
        add x1, sp, frame.rbuf
        mov x2, 16
        mov x3, 0
        bl dfs.pread64
        cmp x0, 16
        b.ne .fail
        ldr x9, [sp, frame.rbuf + 8]
        adr x10, s_hi8
        ldr x11, [x10]
        cmp x9, x11
        b.ne .fail

        // lseek(fd, 0, SEEK_END) == 16 & fstat64 size == 16
        mov x0, x19
        mov x1, 0
        mov x2, dar.SEEK_END
        bl dfs.lseek
        cmp x0, 16
        b.ne .fail

        mov x0, x19
        add x1, sp, frame.st
        bl dfs.fstat64
        cbnz x0, .fail
        ldr x9, [sp, frame.st + dar.STAT64_OFF_SIZE]
        cmp x9, 16
        b.ne .fail

        // ftruncate(fd, 8) -> close -> file_size(s_f1) == 8
        mov x0, x19
        mov x1, 8
        bl dfs.ftruncate
        cbnz x0, .fail
        mov x0, x19
        bl dos.close

        adr x0, s_f1
        bl dfs.file_size
        cmp x0, 8
        b.ne .fail

        // rename(s_f1, s_f2) & getdirentries64 on s_dir
        adr x0, s_f1
        adr x1, s_f2
        bl dfs.rename
        cbnz x0, .fail

        mov x0, dar.AT_FDCWD
        adr x1, s_dir
        mov x2, dar.O_RDONLY
        mov x3, 0
        bl dos.openat
        cmp x0, 0
        b.lt .fail
        mov x19, x0
        str xzr, [sp, frame.dpos]
        add x1, sp, frame.dbuf
        mov x2, 512
        add x3, sp, frame.dpos
        bl dfs.getdirentries64
        cmp x0, 0
        b.le .fail
        mov x0, x19
        bl dos.close

        // Cleanup temp file & dir
        adr x0, s_f2
        bl dfs.unlink
        cbnz x0, .fail
        adr x0, s_dir
        bl dfs.rmdir
        cbnz x0, .fail

        // ---- 2. std/os/darwin_proc: pipe_create + fork_proc (XNU x1!=0 norm) + pipe IPC + wait4 ----
        add x0, sp, frame.fds
        bl dproc.pipe_create
        cbnz x0, .fail
        ldr w19, [sp, frame.fds + 0]    // rfd
        ldr w20, [sp, frame.fds + 4]    // wfd

        bl dproc.fork_proc
        cmp x0, 0
        b.lt .fail
        cbnz x0, .parent

        // Child process: close rfd, write 14 bytes to wfd, close wfd, exit(42)
        mov x0, x19
        bl dos.close
        mov x0, x20
        adr x1, s_pipe_msg
        mov x2, 14
        bl dos.write_all
        mov x0, x20
        bl dos.close
        mov x0, 42
        bl dos.exit

    .parent:
        mov x21, x0                     // child_pid
        mov x0, x20
        bl dos.close
        mov x0, x19
        add x1, sp, frame.rbuf
        mov x2, 14
        bl dos.read
        cmp x0, 14
        b.ne .fail
        mov x0, x19
        bl dos.close

        // Verify pipe message matches "KYOGRE_FORK_OK" (first 8 bytes)
        ldr x9, [sp, frame.rbuf + 0]
        adr x10, s_pipe_msg
        ldr x11, [x10]
        cmp x9, x11
        b.ne .fail

        // Reap child via wait4 & verify exit code == 42
        mov x0, x21
        add x1, sp, frame.wstatus
        mov x2, 0
        mov x3, 0
        bl dproc.wait4
        cmp x0, x21
        b.ne .fail
        ldr w9, [sp, frame.wstatus]
        lsr w9, w9, 8
        and w9, w9, 0xff
        cmp w9, 42
        b.ne .fail

        // ---- 3. std/os/thread_darwin + std/os/sync_darwin: 4 OS threads + Barrier + contended ulock Mutex ----
        add x0, sp, frame.tctx + ThrCtx.bar
        mov w1, 4
        bl dth.barrier_init
        add x0, sp, frame.tctx + ThrCtx.mtx
        bl sync.mutex_init
        str xzr, [sp, frame.tctx + ThrCtx.counter]
        str wzr, [sp, frame.tctx + ThrCtx.serials]

        adrp x22, got_pthreads          // DarwinThreadProcs*
        mov x23, 0
    .sp_lp:
        mov x0, x22
        add x1, sp, frame.tids
        add x1, x1, x23, lsl 3
        adr x2, worker_fn
        add x3, sp, frame.tctx
        bl dth.thread_spawn
        cbnz x0, .fail
        add x23, x23, 1
        cmp x23, 4
        b.lt .sp_lp

        mov x23, 0
    .jn_lp:
        mov x0, x22
        add x1, sp, frame.tids
        ldr x1, [x1, x23, lsl 3]
        mov x2, 0
        bl dth.thread_join
        cbnz x0, .fail
        add x23, x23, 1
        cmp x23, 4
        b.lt .jn_lp

        // Verify counter == 40,000 (0x9c40) & exactly 1 thread returned serial=1 from Barrier!
        ldr x9, [sp, frame.tctx + ThrCtx.counter]
        mov w10, 40000
        cmp x9, x10
        b.ne .fail
        ldr w9, [sp, frame.tctx + ThrCtx.serials]
        cmp w9, 1
        b.ne .fail

        // ---- 4. std/os/net_darwin: net_resolve_ipv4 ("localhost" & dotted-quad "192.0.2.42") ----
        adr x0, s_localhost
        bl net.net_resolve_ipv4
        movz w10, 0x007f
        movk w10, 0x0100, lsl 16
        cmp w0, w10
        b.ne .fail

        adr x0, s_ip4
        bl net.net_resolve_ipv4
        movz w10, 0x00c0
        movk w10, 0x2a02, lsl 16        // 192.0.2.42 in network byte order (LE u32)
        cmp w0, w10
        b.ne .fail

        mov x0, 1
        adr x1, s_pass
        mov x2, s_pass_end - s_pass
        bl dos.write_all
        mov x0, 0
        bl dos.exit

    .fail:
        mov x0, 2
        adr x1, s_fail
        mov x2, s_fail_end - s_fail
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

align 8
s_lo8:       byte "HELLO___"
s_hi8:       byte "WORLD!!!"
s_pipe_msg:  byte "KYOGRE_FORK_OK"
s_dir:       byte "/tmp/kyogre_m4_fs_test_dir", 0
s_f1:        byte "/tmp/kyogre_m4_fs_test_dir/a.bin", 0
s_f2:        byte "/tmp/kyogre_m4_fs_test_dir/b.bin", 0
s_localhost: byte "localhost", 0
s_ip4:       byte "192.0.2.42", 0
s_pass:      byte "PASS: Zero-C M4 darwin_fs + darwin_proc (fork/pipe/wait4) + 4-thread ulock Barrier/Mutex (40,000 exact) + DNS!\n"
s_pass_end:
s_fail:      byte "FAIL: M4 OS stdlib parity E2E test failed!\n"
s_fail_end:

emit atom.text
emit http.text
emit dns.text
emit dos.text
emit dfs.text
emit dproc.text
emit sync.text
emit dth.text
emit kq.text
emit net.text
emit net.dns_text

text_end:
align 0x4000

data_seg:
got_pthreads:
    qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // +0 _pthread_create
    qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // +8 _pthread_join
align 0x4000

linkedit_seg:
    dword 0, cf_starts - linkedit_seg, cf_imports - linkedit_seg, cf_syms - linkedit_seg
    dword 2, mo.DYLD_CHAINED_IMPORT, 0, 0
cf_starts:
    dword 4, 0, 0, cf_seg_data - cf_starts, 0, 0
cf_seg_data:
    dword 24
    word  mo.ARM64_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
    qword data_seg - mach_hdr
    dword 0
    word  1, 0
cf_imports:
    dword 1 | ((sym_pcr - cf_syms) << 9)
    dword 1 | ((sym_pjn - cf_syms) << 9)
cf_syms:
    byte 0
sym_pcr: byte "_pthread_create", 0
sym_pjn: byte "_pthread_join", 0
align 16
linkedit_end:
