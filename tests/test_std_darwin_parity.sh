#!/usr/bin/env bash
# Regression & parity test suite for Issue #107:
#   macOS Darwin parity across std/abi/darwin.asm, std/os/fs.asm, std/os/proc.asm,
#   std/os/net.asm, std/os/time.asm, and std/io.asm.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"
source "$ROOT/tests/test_common.sh"

TMP="$(mktemp -d /tmp/opencode/test_std_darwin_parity.XXXXXX 2>/dev/null || mktemp -d /tmp/test_std_darwin_parity.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-Byte Import Guarantee & Darwin ABI Constant Assertions ==="
cat > "$TMP/imp_unified.asm" <<'EOF'
import "std/abi/darwin.asm" as dar
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/net.asm" as os_net
import "std/os/time.asm" as os_time

assert dar.SYS_CHDIR == 12
assert dar.SYS_FCHDIR == 13
assert dar.SYS_RECVFROM == 29
assert dar.SYS_FLOCK == 131
assert dar.SYS_MKFIFO == 132
assert dar.SYS_SENDTO == 133
assert dar.SYS_SHUTDOWN == 134
assert dar.SYS_SETSID == 147
assert dar.SYS_FDATASYNC == 187
assert dar.SYS_RENAMEAT == 465
assert dar.SYS_FSTATAT64 == 470
assert dar.SYS_UNLINKAT == 472
assert dar.SYS_READLINKAT == 473
assert dar.SYS_SYMLINKAT == 474
assert dar.SYS_MKDIRAT == 475
assert dar.O_APPEND == 0x0008
assert dar.O_NOFOLLOW == 0x0100
assert dar.O_EXCL == 0x0800
assert dar.O_DIRECTORY == 0x100000
assert dar.O_CLOEXEC == 0x1000000
assert dar.AT_SYMLINK_NOFOLLOW == 0x0020
assert dar.AT_REMOVEDIR == 0x0080
assert dar.S_IFIFO == 0x1000
assert dar.S_IFLNK == 0xa000
assert dar.SOCK_DGRAM == 2
assert dar.SHUT_RD == 0
assert dar.SHUT_WR == 1
assert dar.SHUT_RDWR == 2
EOF

for target in sysv_x64 aapcs64 darwin_a64 win64_x64 win64_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_unified.asm" -o "$TMP/imp_u_${target}.bin"
	sz=$(wc -c < "$TMP/imp_u_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: unified std/os/* import emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done

cat > "$TMP/imp_io.asm" <<'EOF'
import "std/io.asm" as io
EOF

for target in sysv_x64 aapcs64 darwin_a64; do
	"$SAPPHIRE" build --target "$target" "$TMP/imp_io.asm" -o "$TMP/imp_io_${target}.bin"
	sz=$(wc -c < "$TMP/imp_io_${target}.bin")
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: std/io.asm import emitted $sz bytes on $target (expected 0)"
		exit 1
	fi
done
echo "PASS: 0 bytes emitted on import across all 5 OS ABIs & all Darwin ABI constants asserted."

echo "=== 2. Direct --contracts --lint --fmt --pin-safe on Modified/New Modules ==="
"$SAPPHIRE" check --target darwin_a64,darwin_x64 --contracts --lint --fmt --pin-safe "$ROOT/std/abi/darwin.asm"
"$SAPPHIRE" check --target darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/darwin.asm"
"$SAPPHIRE" check --target darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/darwin_fs.asm"
"$SAPPHIRE" check --target darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/darwin_proc.asm"
"$SAPPHIRE" check --target darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_darwin.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net_linux.asm"
"$SAPPHIRE" check --target aapcs64,darwin_a64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/fs.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/proc.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/net.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64,win64_x64,win64_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/os/time.asm"
"$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts --lint --fmt --pin-safe "$ROOT/std/io.asm"
echo "PASS: All direct --contracts --lint --fmt --pin-safe gates passed with 0 findings."

echo "=== 3. Emitted Pin-Safe Contract Proofs on darwin_a64 & win64 (x64, a64) ==="
cat > "$TMP/darwin_pin_all.asm" <<'EOF'
pin rt @ darwin_a64:x28
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/time.asm" as os_time
import "std/os/kqueue_darwin.asm" as kq
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/net.asm" as os_net
import "std/io.asm" as io

org 0x100000000
emit os_fs.text
emit os_proc.text
emit os_time.text
emit kq.text
emit http.text
emit dns.text
emit os_net.text
emit os_net.dns_text
emit io.text
EOF

"$SAPPHIRE" check --target darwin_a64 --contracts "$TMP/darwin_pin_all.asm" > "$TMP/darwin_pin.out"
grep '# check summary:' "$TMP/darwin_pin.out"
echo "PASS: All darwin_a64 emitted contracts proven under pin rt @ darwin_a64:x28."

cat > "$TMP/win64_time_check.asm" <<'EOF'
import "std/os/time.asm" as os_time
org 0x1000
emit os_time.text
emit os_time.iat
emit os_time.idt
emit os_time.rdata
EOF

"$SAPPHIRE" check --target win64_x64,win64_a64 --contracts "$TMP/win64_time_check.asm" > "$TMP/win64_time.out"
grep '# check summary:' "$TMP/win64_time.out"
echo "PASS: std/os/time.asm 0-arg clock_monotonic_ns proven on win64_x64 & win64_a64."

echo "=== 4. Dual-Arch Linux Runtime Suite (time, net UDP, fs/proc parity, std/io) ==="
cat > "$TMP/runtime_parity.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/time.asm" as os_time
import "std/os/fs.asm" as os_fs
import "std/os/proc.asm" as os_proc
import "std/os/net.asm" as os_net
import "std/io.asm" as io

if_arch x86
	SYS_GETSOCKNAME = 51
elseif_arch aarch64
	SYS_GETSOCKNAME = 204
end

org 0x400000

emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

emit linux.text
emit linux.ipc
emit linux.net
emit http.text
emit dns.text
emit os_time.text
emit os_fs.text
emit os_proc.text
emit os_net.text
emit io.text

contract fail_exit
	inputs    abi.arg0
	outputs   none
	clobbers  abi.ret0, abi.syscall_clobbers, flags
	stack_max 0
	noreturn
end

align 16
fail_exit:
	do
		sys_trap sys.SYS_EXIT_GROUP
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let rv @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let fd_a @ abi.s0, fd_b @ abi.s1, cnt @ abi.s2

		frame locals(sa: sys.SockAddrIn, src_sa: sys.SockAddrIn, slen: u32, fds: i32[2], cwd: u8[256], bw: io.BufWriter, br: io.BufReader, wbuf: u8[32], rbuf: u8[32], line: u8[64], rx: u8[32], dw: os_fs.DirWalker, de: os_fs.DirWalkEntry, dw_scratch: u8[2048]), align 16

			// --- Test 1: std/os/time.asm clock_monotonic_ns ---
			invoke os_time.clock_monotonic_ns
			if rv == 0 then
				a0 = 10
				invoke fail_exit
			end
			fd_a = rv
			invoke os_time.clock_monotonic_ns
			if rv <u fd_a then
				a0 = 11
				invoke fail_exit
			end

			// --- Test 2: std/os/net.asm loopback UDP ---
			invoke os_net.udp_socket
			if rv <s 0 then
				a0 = 20
				invoke fail_exit
			end
			fd_a = rv                               // srv_fd

			a0 = fd_a
			movi @a1, 0x0100007f                    // 127.0.0.1
			a2 = 0                                  // ephemeral port
			invoke os_net.udp_bind
			if rv ~= 0 then
				a0 = 21
				invoke fail_exit
			end

			t0 = sys.SockAddrIn.SIZE
			mem32[stack + frame.slen] = t0:32
			a0 = fd_a
			addr_stack @a1, frame.sa
			addr_stack @a2, frame.slen
			sys_trap SYS_GETSOCKNAME
			if rv ~= 0 then
				a0 = 22
				invoke fail_exit
			end

			invoke os_net.udp_socket
			if rv <s 0 then
				a0 = 23
				invoke fail_exit
			end
			fd_b = rv                               // cli_fd

			a0 = fd_b
			addr.near @a1, s_ping
			a2 = 4
			addr_stack @a3, frame.sa
			invoke os_net.udp_sendto
			if rv ~= 4 then
				a0 = 24
				invoke fail_exit
			end

			a0 = fd_a
			addr_stack @a1, frame.rx
			a2 = 32
			addr_stack @a3, frame.src_sa
			invoke os_net.udp_recvfrom
			if rv ~= 4 then
				a0 = 25
				invoke fail_exit
			end
			t0:32 = mem32[stack + frame.rx]
			movi @t1, 0x474e4950                    // "PING" LE
			if t0:32 ~= t1:32 then
				a0 = 26
				invoke fail_exit
			end

			a0 = fd_b
			a1 = sys.SHUT_RDWR
			invoke os_net.shutdown
			a0 = fd_b
			invoke os_net.close
			if rv ~= 0 then
				a0 = 27
				invoke fail_exit
			end
			a0 = fd_a
			invoke os_net.close
			if rv ~= 0 then
				a0 = 28
				invoke fail_exit
			end

			// --- Test 3: std/os/fs.asm unified parity (mkdir, write, file_size, rename, DirWalker, unlink, rmdir) ---
			addr.near @a0, s_tmp
			invoke os_fs.exists
			if rv ~= 1 then
				a0 = 30
				invoke fail_exit
			end
			addr.near @a0, s_noexist
			invoke os_fs.exists
			if rv ~= 0 then
				a0 = 31
				invoke fail_exit
			end
			addr_stack @a0, frame.cwd
			a1 = 256
			invoke os_fs.getcwd
			if rv <=s 1 then
				a0 = 32
				invoke fail_exit
			end
			t0 = mem8[stack + frame.cwd]
			if t0 ~= '/' then
				a0 = 33
				invoke fail_exit
			end
			addr.near @a0, s_dot
			invoke os_fs.chdir
			if rv ~= 0 then
				a0 = 34
				invoke fail_exit
			end

			addr.near @a0, s_dir
			a1 = 0x1ed                              // 0755
			invoke os_fs.mkdir
			if rv ~= 0 then
				a0 = 35
				invoke fail_exit
			end

			addr.near @a0, s_f1
			addr.near @a1, s_hello
			a2 = 5
			invoke os_fs.write_file_all
			if rv ~= 0 then
				a0 = 36
				invoke fail_exit
			end

			addr.near @a0, s_f1
			invoke os_fs.file_size
			if rv ~= 5 then
				a0 = 37
				invoke fail_exit
			end

			addr.near @a0, s_f1
			addr.near @a1, s_f2
			invoke os_fs.rename
			if rv ~= 0 then
				a0 = 38
				invoke fail_exit
			end

			addr_stack @a0, frame.dw
			addr.near @a1, s_dir
			addr_stack @a2, frame.dw_scratch
			movi @a3, 2048
			a4 = 2
			invoke os_fs.dir_walk_init
			if rv ~= 0 then
				a0 = 39
				invoke fail_exit
			end
			cnt = 0
			repeat
				addr_stack @a0, frame.dw
				addr_stack @a1, frame.de
				invoke os_fs.dir_walk_next
				if rv == 1 then
					cnt += 1
				end
			until rv <=s 0
			addr_stack @a0, frame.dw
			invoke os_fs.dir_walk_close
			if cnt ~= 1 then
				a0 = 60
				invoke fail_exit
			end

			addr.near @a0, s_f2
			invoke os_fs.unlink
			if rv ~= 0 then
				a0 = 61
				invoke fail_exit
			end
			addr.near @a0, s_dir
			invoke os_fs.rmdir
			if rv ~= 0 then
				a0 = 62
				invoke fail_exit
			end

			// --- Test 4: std/os/proc.asm pipe_create + std/io.asm buffered I/O ---
			addr_stack @a0, frame.fds
			invoke os_proc.pipe_create
			if rv ~= 0 then
				a0 = 40
				invoke fail_exit
			end
			fd_a:32 = mem32[stack + frame.fds + 0]
			fd_b:32 = mem32[stack + frame.fds + 4]

			addr_stack @a0, frame.bw
			a1 = fd_b
			addr_stack @a2, frame.wbuf
			a3 = 32
			invoke io.writer_init

			addr_stack @a0, frame.bw
			addr.near @a1, s_hello
			a2 = 5
			invoke io.writer_write
			if rv ~= 5 then
				a0 = 41
				invoke fail_exit
			end

			addr_stack @a0, frame.bw
			a1 = 10
			invoke io.writer_write_byte
			if rv ~= 1 then
				a0 = 42
				invoke fail_exit
			end

			addr_stack @a0, frame.bw
			addr.near @a1, s_world
			invoke io.writer_write_cstr
			if rv ~= 6 then
				a0 = 43
				invoke fail_exit
			end

			addr_stack @a0, frame.bw
			invoke io.writer_flush
			if rv ~= 0 then
				a0 = 44
				invoke fail_exit
			end

			a0 = fd_b
			invoke linux.close

			addr_stack @a0, frame.br
			a1 = fd_a
			addr_stack @a2, frame.rbuf
			a3 = 32
			invoke io.reader_init

			addr_stack @a0, frame.br
			addr_stack @a1, frame.line
			a2 = 64
			invoke io.reader_read_line
			if rv ~= 6 then
				a0 = 45
				invoke fail_exit
			end
			t0 = mem8[stack + frame.line + 0]
			if t0 ~= 'h' then
				a0 = 46
				invoke fail_exit
			end
			t0 = mem8[stack + frame.line + 5]
			if t0 ~= 10 then
				a0 = 47
				invoke fail_exit
			end

			addr_stack @a0, frame.br
			addr_stack @a1, frame.line
			a2 = 64
			invoke io.reader_read
			if rv ~= 6 then
				a0 = 48
				invoke fail_exit
			end
			t0 = mem8[stack + frame.line + 0]
			if t0 ~= 'w' then
				a0 = 49
				invoke fail_exit
			end
			t0 = mem8[stack + frame.line + 5]
			if t0 ~= '!' then
				a0 = 50
				invoke fail_exit
			end

			a0 = fd_a
			invoke linux.close

		end

		a0 = 0
		sys_trap sys.SYS_EXIT_GROUP
	end

s_ping:    byte "PING"
s_tmp:     byte "/tmp", 0
s_noexist: byte "/nonexistent_sapphire_issue_107", 0
s_dot:     byte ".", 0
s_dir:     byte "$TMP/fs_parity_dir", 0
s_f1:      byte "$TMP/fs_parity_dir/a.txt", 0
s_f2:      byte "$TMP/fs_parity_dir/b.txt", 0
s_hello:   byte "hello"
s_world:   byte "world!", 0

text_end:
align 0x1000
mem_end:
EOF

"$SAPPHIRE" check --target sysv_x64,aapcs64 --contracts "$TMP/runtime_parity.asm" > "$TMP/rt_check.out"
grep '# check summary:' "$TMP/rt_check.out"

"$SAPPHIRE" build --target sysv_x64 "$TMP/runtime_parity.asm" -o "$TMP/rt_x64"
chmod +x "$TMP/rt_x64"
"$TMP/rt_x64"
echo "PASS: sysv_x64 native runtime parity suite passed (exit 0)."

"$SAPPHIRE" build --target aapcs64 "$TMP/runtime_parity.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/rt_a64"
	echo "PASS: aapcs64 runtime parity suite passed (exit 0)."
else
	echo "SKIP: qemu-aarch64 not available for aapcs64 execution."
fi

echo "=== 5. XNU svc 0x80 Behavioral Harness (dir_walk_next d_seekoff=0 + udp EINTR x1-clobber) ==="
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	# Step 5a: Assemble real darwin_a64 code from std/os/darwin_fs.asm and std/os/net_darwin.asm at 0x402000
	cat > "$TMP/darwin_payload.asm" <<'EOF'
import "std/os/darwin.asm" as dos
import "std/os/darwin_fs.asm" as dfs
import "std/os/net_darwin.asm" as dnet

org 0x402000
qword dfs.dir_walk_init
qword dfs.dir_walk_next
qword dfs.dir_walk_close
qword dnet.udp_sendto
qword dnet.udp_recvfrom
emit dos.text
emit dfs.text
emit dnet.text
EOF
	"$SAPPHIRE" build --target darwin_a64 "$TMP/darwin_payload.asm" -o "$TMP/darwin_payload.bin"

	# Step 5b: Patch every `svc #0x80` (0xd4001001) -> `b stub_i` calling xnu_shim at 0x401000 without clobbering x30 or flags
	python3 - "$TMP/darwin_payload.bin" "$TMP/darwin_patched.bin" <<'PYEOF'
import struct, sys
data = bytearray(open(sys.argv[1], "rb").read())
BASE = 0x402000
SHIM = 0x401000
orig_len = len(data)
stubs = bytearray()
for off in range(40, orig_len, 4):
    insn, = struct.unpack_from("<I", data, off)
    if insn == 0xd4001001:  # svc #0x80
        pc = BASE + off
        stub_addr = BASE + orig_len + len(stubs)
        # Replace svc #0x80 with: b stub_addr
        b_disp = (stub_addr - pc) >> 2
        struct.pack_into("<I", data, off, 0x14000000 | (b_disp & 0x03ffffff))
        # Emit 4-insn stub: stp x29, x30, [sp, -16]!; bl SHIM; ldp x29, x30, [sp], 16; b (pc+4)
        bl_disp = (SHIM - (stub_addr + 4)) >> 2
        ret_disp = ((pc + 4) - (stub_addr + 12)) >> 2
        stubs += struct.pack("<IIII",
            0xa9bf7bfd,
            0x94000000 | (bl_disp & 0x03ffffff),
            0xa8c17bfd,
            0x14000000 | (ret_disp & 0x03ffffff),
        )
open(sys.argv[2], "wb").write(data + stubs)
PYEOF

	# Step 5c: Assemble Linux aapcs64 ELF64 harness embedding darwin_patched.bin at 0x402000 + xnu_shim at 0x401000
	cat > "$TMP/xnu_harness.asm" <<EOF
import "std/elf64_exe.asm" as elf_exe
import "std/abi/darwin.asm" as dar
import "std/os/fs.asm" as os_fs

org 0x400000
emit elf_exe.wx(entry=_start, text_end=text_end, mem_end=mem_end)

// Place xnu_shim at exact address 0x401000
align 0x1000
xnu_shim:
assert xnu_shim == 0x401000
	// Simulates XNU svc #0x80: x16 = syscall#, x0..x5 = args.
	// Preserves x9..x15 (like real XNU kernel), ALWAYS zeroes x1 (modeling XNU x1 clobber),
	// and sets Carry C=1 on error, C=0 on success.
	stp x9, x10, [sp, -32]!
	str x11, [sp, 16]
	cmp x16, dar.SYS_OPENAT
	b.eq .sys_openat
	cmp x16, dar.SYS_CLOSE
	b.eq .sys_close
	cmp x16, dar.SYS_LSEEK
	b.eq .sys_lseek
	cmp x16, dar.SYS_GETDIRENTRIES64
	b.eq .sys_getdirentries64
	cmp x16, dar.SYS_SENDTO
	b.eq .sys_sendto
	cmp x16, dar.SYS_RECVFROM
	b.eq .sys_recvfrom
	mov x0, dar.EINVAL
	b .ret_err

.sys_openat:
	// If dirfd == AT_FDCWD (-2) -> root fd 10; else -> child "sub" fd 11
	mov x9, dar.AT_FDCWD
	cmp x0, x9
	b.ne .oa_child
	mov x0, 10
	adr x9, g_pos10
	str xzr, [x9]
	b .ret_ok
.oa_child:
	mov x0, 11
	b .ret_ok

.sys_close:
	mov x0, 0
	b .ret_ok

.sys_lseek:
	cmp x0, 10
	b.ne .lsk_done
	adr x9, g_pos10
	str x1, [x9]
.lsk_done:
	mov x0, x1
	b .ret_ok

.sys_getdirentries64:
	// x0=fd, x1=buf, x2=cap, x3=basep_ptr
	cmp x0, 10
	b.ne .gd_eof
	adr x9, g_pos10
	ldr x10, [x9]
	cbnz x10, .gd_eof
	// Write *basep = 0, advance g_pos10 = 56
	str xzr, [x3]
	mov x10, 56
	str x10, [x9]
	// Entry 0 (offset 0, reclen 32): d_ino=101, d_seekoff=0, d_type=DT_DIR(4), name="sub\0"
	mov x10, 101
	str x10, [x1, 0]
	str xzr, [x1, 8]                        // d_seekoff = 0!
	mov w10, 32
	strh w10, [x1, 16]
	mov w10, 3
	strh w10, [x1, 18]
	mov w10, dar.DT_DIR
	strb w10, [x1, 20]
	mov w10, 's'
	strb w10, [x1, 21]
	mov w10, 'u'
	strb w10, [x1, 22]
	mov w10, 'b'
	strb w10, [x1, 23]
	strb wzr, [x1, 24]
	// Entry 1 (offset 32, reclen 24): d_ino=102, d_seekoff=0, d_type=DT_REG(8), name="b\0"
	add x11, x1, 32
	mov x10, 102
	str x10, [x11, 0]
	str xzr, [x11, 8]                       // d_seekoff = 0!
	mov w10, 24
	strh w10, [x11, 16]
	mov w10, 1
	strh w10, [x11, 18]
	mov w10, dar.DT_REG
	strb w10, [x11, 20]
	mov w10, 'b'
	strb w10, [x11, 21]
	strb wzr, [x11, 22]
	mov x0, 56
	b .ret_ok
.gd_eof:
	mov x0, 0
	b .ret_ok

.sys_sendto:
	adr x9, g_send_calls
	ldr x10, [x9]
	add x11, x10, 1
	str x11, [x9]
	cbnz x10, .st_second
	mov x0, dar.EINTR
	b .ret_err
.st_second:
	// Verify x1 was reloaded (matches s_udp_msg, NOT 0!)
	adr x10, s_udp_msg
	cmp x1, x10
	b.ne .bad_x1
	mov x0, 4
	b .ret_ok

.sys_recvfrom:
	adr x9, g_recv_calls
	ldr x10, [x9]
	add x11, x10, 1
	str x11, [x9]
	cbnz x10, .rf_second
	mov x0, dar.EINTR
	b .ret_err
.rf_second:
	// Verify x1 was reloaded (non-zero buffer pointer!)
	cbz x1, .bad_x1
	mov x0, 4
	b .ret_ok

.bad_x1:
	mov x0, 99
	b .ret_err

.ret_ok:
	mov x1, 0                               // XNU always clobbers x1!
	mov x9, 0
	cmp x9, 1                               // 0 - 1 -> borrow -> C=0 (success)
	ldr x11, [sp, 16]
	ldp x9, x10, [sp], 32
	ret
.ret_err:
	mov x1, 0                               // XNU always clobbers x1!
	mov x9, 0
	cmp x9, 0                               // 0 - 0 -> no borrow -> C=1 (error)
	ldr x11, [sp, 16]
	ldp x9, x10, [sp], 32
	ret

_start:
	// --- Test A: darwin_fs dir_walk_next with d_seekoff=0 on ["sub"(DT_DIR), "b"(DT_REG)] ---
	adr x19, darwin_tbl
	adr x0, g_walker
	adr x1, s_mock_root
	adr x2, g_scratch
	mov x3, 4096
	mov x4, 4
	ldr x8, [x19, 0]                        // dfs.dir_walk_init
	blr x8
	cbnz x0, .fail1

	mov x20, 0                              // entry count
	mov x21, 0                              // iteration guard (max 8)
.walk_lp:
	cmp x21, 8
	b.hs .fail2                             // infinite loop guard!
	add x21, x21, 1
	adr x0, g_walker
	adr x1, g_entry
	ldr x8, [x19, 8]                        // dfs.dir_walk_next
	blr x8
	cmp x0, 0
	b.lt .fail3
	cbz x0, .walk_done
	add x20, x20, 1
	b .walk_lp
.walk_done:
	adr x0, g_walker
	ldr x8, [x19, 16]                       // dfs.dir_walk_close
	blr x8
	cmp x20, 2                              // must visit "sub" and "b" exactly once each!
	b.ne .fail4

	// --- Test B: net_darwin udp_sendto & udp_recvfrom survive EINTR with x1=0 ---
	mov x0, 7
	adr x1, s_udp_msg
	mov x2, 4
	adr x3, g_sa
	ldr x8, [x19, 24]                       // dnet.udp_sendto
	blr x8
	cmp x0, 4
	b.ne .fail5

	mov x0, 7
	adr x1, g_rxbuf
	mov x2, 4
	mov x3, 0
	ldr x8, [x19, 32]                       // dnet.udp_recvfrom
	blr x8
	cmp x0, 4
	b.ne .fail6

	mov x0, 0
	b .do_exit
.fail1: mov x0, 11
	b .do_exit
.fail2: mov x0, 12
	b .do_exit
.fail3: mov x0, 13
	b .do_exit
.fail4: mov x0, 14
	b .do_exit
.fail5: mov x0, 15
	b .do_exit
.fail6: mov x0, 16
.do_exit:
	mov x8, 94                              // Linux aarch64 SYS_EXIT_GROUP
	svc 0

s_mock_root: byte "/mock", 0
s_udp_msg:   byte "PING"

// Embed patched darwin_a64 binary at exact address 0x402000
align 0x1000
darwin_tbl:
assert darwin_tbl == 0x402000
incbin "$TMP/darwin_patched.bin"

text_end:
align 0x1000
region bss, nobits
g_pos10:      reserve u64
g_send_calls: reserve u64
g_recv_calls: reserve u64
g_walker:     reserve os_fs.DirWalker
g_entry:      reserve os_fs.DirWalkEntry
g_sa:         reserve u8[16]
g_rxbuf:      reserve u8[16]
g_scratch:    reserve u8[4096]
end
emit bss
mem_end:
EOF
	"$SAPPHIRE" build --target aapcs64 "$TMP/xnu_harness.asm" -o "$TMP/xnu_harness"
	chmod +x "$TMP/xnu_harness"
	run_a64 "$TMP/xnu_harness"
	echo "PASS: XNU svc 0x80 behavioral harness passed (dir_walk_next d_seekoff=0 terminated with 2 entries; udp_sendto/recvfrom survived EINTR + x1=0)."
else
	echo "SKIP: qemu-aarch64 not available for XNU svc 0x80 behavioral harness."
fi

echo "=== ALL DARWIN PARITY & CROSS-OS TESTS PASSED ==="
