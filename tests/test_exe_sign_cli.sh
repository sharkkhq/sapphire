#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
STD_DIR="$ROOT/std"

mkdir -p /tmp/opencode
TMP="$(mktemp -d /tmp/opencode/test_exe_sign_cli.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Generate Standalone Dual-Arch Driver (src/spine.asm + src/sys.asm + src/exe_sign_cli.asm) ==="
cat > "$TMP/sapphire.asm" <<EOF
if_abi darwin_a64
	org 0x100000000
else
	org 0x400000
end

include once "$ROOT/src/spine.asm"

if_abi darwin_a64
	import "std/abi/darwin.asm" as dsys
else
	import "std/abi/linux.asm" as lsys
end
import "std/abi/exe.asm" as exe
import "std/exe/exe.hydro" as exefmt
import "std/exe/signer.hydro" as exe_sign
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/fe25519.hydro" as fe25519
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/blake3.hydro" as blake3

// ---- Host OS Syscalls (matching src/sapphire.asm) ----
if_abi darwin_a64
	SYS_OPENAT          = dsys.SYS_OPENAT
	SYS_CLOSE           = dsys.SYS_CLOSE
	SYS_READ            = dsys.SYS_READ
	SYS_WRITE           = dsys.SYS_WRITE
	SYS_EXIT            = dsys.SYS_EXIT
	SYS_MMAP            = dsys.SYS_MMAP
	SYS_MUNMAP          = dsys.SYS_MUNMAP
	SYS_FCNTL           = dsys.SYS_FCNTL
	SYS_GETPID          = dsys.SYS_GETPID
	SYS_PROC_INFO       = dsys.SYS_PROC_INFO
	SYS_FACCESSAT       = dsys.SYS_FACCESSAT
	SYS_GETDIRENTRIES64 = dsys.SYS_GETDIRENTRIES64

	AT_FDCWD            = dsys.AT_FDCWD
	O_RDONLY            = dsys.O_RDONLY
	O_DIRECTORY         = 0x100000
	DIRENT_DTYPE_OFF    = 20
	DIRENT_NAME_OFF     = 21
	O_WRCREAT           = dsys.O_WRCREAT
	PROT_RW             = dsys.PROT_READ | dsys.PROT_WRITE
	MAP_PRIV_ANON       = dsys.MAP_PRIV_ANON
	F_GETPATH           = dsys.F_GETPATH
	PROC_INFO_CALL_PIDINFO = dsys.PROC_INFO_CALL_PIDINFO
	PROC_PIDPATHINFO       = dsys.PROC_PIDPATHINFO
else
	SYS_OPENAT          = lsys.SYS_OPENAT
	SYS_CLOSE           = lsys.SYS_CLOSE
	SYS_READ            = lsys.SYS_READ
	SYS_WRITE           = lsys.SYS_WRITE
	SYS_EXIT            = lsys.SYS_EXIT
	SYS_MMAP            = lsys.SYS_MMAP
	SYS_MUNMAP          = lsys.SYS_MUNMAP
	SYS_GETCWD          = lsys.SYS_GETCWD
	SYS_READLINKAT      = lsys.SYS_READLINKAT
	SYS_FACCESSAT       = lsys.SYS_FACCESSAT
	SYS_GETDENTS64      = lsys.SYS_GETDENTS64

	AT_FDCWD            = lsys.AT_FDCWD
	O_RDONLY            = lsys.O_RDONLY
	O_DIRECTORY         = lsys.O_DIRECTORY
	DIRENT_DTYPE_OFF    = 18
	DIRENT_NAME_OFF     = 19
	O_WRCREAT           = lsys.O_WRCREAT
	PROT_RW             = 3
	MAP_PRIV_ANON       = 0x22
end

ARENA_SLAB_INIT = 4 * 1024 * 1024
ARENA_SLAB_MIN  = 8 * 1024 * 1024
SLAB_HDR_SIZE   = 24
OUT_INIT_CAP    = 512 * 1024

// Minimal State layout matching offsets referenced by src/spine.asm & src/sys.asm
struct State
	arena_cur:       u64
	arena_end:       u64
	err_count:       u64
	out_buf:         u64
	out_len:         u64
	out_cap:         u64
	tmp_buf:         u64
	diag_quiet:      u64
	eval_region:     i64
	dep_path:        u64
	dep_list:        u64
	dep_len:         u64
	dep_cap:         u64
	slab_head:       u64
	out_mmap:        u64
	cwd_cache:       u64
	lex_scratch:     u64
	lex_scratch_cap: u64
	stdin_buf:       u64
	stdin_len:       u64
	last_err_file:   u64
	last_err_line:   u64
	last_err_msg:    u64
	tools_unown:     u64
end

ST_ARENA_CUR       = State.arena_cur
ST_ARENA_END       = State.arena_end
ST_ERR_COUNT       = State.err_count
ST_OUT_BUF         = State.out_buf
ST_OUT_LEN         = State.out_len
ST_OUT_CAP         = State.out_cap
ST_TMP_BUF         = State.tmp_buf
ST_DIAG_QUIET      = State.diag_quiet
ST_EVAL_REGION     = State.eval_region
ST_DEP_PATH        = State.dep_path
ST_DEP_LIST        = State.dep_list
ST_DEP_LEN         = State.dep_len
ST_DEP_CAP         = State.dep_cap
ST_SLAB_HEAD       = State.slab_head
ST_OUT_MMAP        = State.out_mmap
ST_CWD_CACHE       = State.cwd_cache
ST_LEX_SCRATCH     = State.lex_scratch
ST_LEX_SCRATCH_CAP = State.lex_scratch_cap
ST_STDIN_BUF       = State.stdin_buf
ST_STDIN_LEN       = State.stdin_len
ST_LAST_ERR_FILE   = State.last_err_file
ST_LAST_ERR_LINE   = State.last_err_line
ST_LAST_ERR_MSG    = State.last_err_msg
ST_TOOLS_UNOWN     = State.tools_unown
ST_SIZE            = State.SIZE

MOD_FLAGS          = 48
MODF_HAS_VER       = 2

// Driver CLI:
//   sign   <in_path|-> <out_path|-> <key_path|-> <trust|->
//   verify <in_path|-> <pubkey_path|-> [req_trust|-]
//   pubkey <key_path> <out_pub32>
align 4
host_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
		let s_argc @ abi.s0, s_argv @ abi.s1, s_cmd @ abi.s2

		frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(seed32: u8[32], pub32: u8[32]), align 16
			s_argc = a0
			s_argv = a1
			if s_argc <s 2 then
				r0 = 2
				goto .hm_exit
			end
			s_cmd = mem64[s_argv + 8]

			// "sign"
			a0 = s_cmd
			addr.near @a1, s_cmd_sign
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 0
				if s_argc >s 2 then
					a0 = mem64[s_argv + 16]
					t0 = mem8[a0]
					if t0 == '-' then
						t0 = mem8[a0 + 1]
						if t0 == 0 then
							a0 = 0
						end
					end
				end
				a1 = 0
				if s_argc >s 3 then
					a1 = mem64[s_argv + 24]
					t0 = mem8[a1]
					if t0 == '-' then
						t0 = mem8[a1 + 1]
						if t0 == 0 then
							a1 = 0
						end
					end
				end
				a2 = 0
				if s_argc >s 4 then
					a2 = mem64[s_argv + 32]
					t0 = mem8[a2]
					if t0 == '-' then
						t0 = mem8[a2 + 1]
						if t0 == 0 then
							a2 = 0
						end
					end
				end
				a3 = 0
				if s_argc >s 5 then
					a3 = mem64[s_argv + 40]
					t0 = mem8[a3]
					if t0 == '-' then
						t0 = mem8[a3 + 1]
						if t0 == 0 then
							a3 = 0
						end
					end
				end
				invoke exe_sign_cli.run_sign
				goto .hm_exit
			end

			// "verify"
			a0 = s_cmd
			addr.near @a1, s_cmd_verify
			invoke sys.streq
			if r0 ~= 0 then
				a0 = 0
				if s_argc >s 2 then
					a0 = mem64[s_argv + 16]
					t0 = mem8[a0]
					if t0 == '-' then
						t0 = mem8[a0 + 1]
						if t0 == 0 then
							a0 = 0
						end
					end
				end
				a1 = 0
				if s_argc >s 3 then
					a1 = mem64[s_argv + 24]
					t0 = mem8[a1]
					if t0 == '-' then
						t0 = mem8[a1 + 1]
						if t0 == 0 then
							a1 = 0
						end
					end
				end
				a2 = 0
				if s_argc >s 4 then
					a2 = mem64[s_argv + 32]
					t0 = mem8[a2]
					if t0 == '-' then
						t0 = mem8[a2 + 1]
						if t0 == 0 then
							a2 = 0
						end
					end
				end
				invoke exe_sign_cli.run_verify
				goto .hm_exit
			end

			// "pubkey" <key_path> <out_pub32>
			a0 = s_cmd
			addr.near @a1, s_cmd_pubkey
			invoke sys.streq
			if r0 ~= 0 then
				if s_argc <s 4 then
					r0 = 2
					goto .hm_exit
				end
				a0 = mem64[s_argv + 16]
				invoke sys.read_file
				if r0 == 0 then
					r0 = 1
					goto .hm_exit
				end
				a0 := r0
				a1 := r1
				addr_stack @a2, frame.seed32
				invoke exe_sign_cli.parse_key32
				if r0 == 0 then
					r0 = 1
					goto .hm_exit
				end
				addr_stack @a0, frame.pub32
				addr_stack @a1, frame.seed32
				invoke ed25519.pubkey
				a0 = mem64[s_argv + 24]
				addr_stack @a1, frame.pub32
				a2 = 32
				invoke sys.write_file
				if r0 ~= 0 then
					r0 = 1
					goto .hm_exit
				end
				r0 = 0
				goto .hm_exit
			end

			r0 = 2
			.hm_exit:
		end
		a0 := r0
		invoke sys.exit
	end

s_cmd_sign:   byte "sign", 0
s_cmd_verify: byte "verify", 0
s_cmd_pubkey: byte "pubkey", 0

align 4
include once "$ROOT/src/sys.asm"
align 4
include once "$ROOT/src/exe_sign_cli.asm"
align 4

emit crc32c.rodata
emit sha512.rodata
emit ed25519.rodata
emit crc32c.text
emit blake3.text
emit fe25519.text
emit sha512.text
emit ed25519.text
emit exefmt.text
emit exefmt.text_sig0
emit exe_sign.text

align 8
if_abi darwin_a64
	align 0x4000
end
file_end:
EOF

echo "=== 2. Contract Gates (sysv_x64, aapcs64, darwin_a64) & Formatting / Lint Gates ==="
for tgt in sysv_x64 aapcs64 darwin_a64; do
	OUT_CHK=$("$KY" check -S "$STD_DIR" --target "$tgt" --contracts "$TMP/sapphire.asm" 2>&1) || {
		printf '%s\n' "$OUT_CHK"
		echo "FAIL: contracts check failed on $tgt"
		exit 1
	}
	if printf '%s\n' "$OUT_CHK" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
		printf '%s\n' "$OUT_CHK"
		echo "FAIL: contracts on $tgt had VIOLATED or UNPROVEN"
		exit 1
	fi
	if ! printf '%s\n' "$OUT_CHK" | grep -q 'proven, 0 violated, 0 unproven, 0 findings'; then
		printf '%s\n' "$OUT_CHK"
		echo "FAIL: expected '0 violated, 0 unproven, 0 findings' on $tgt"
		exit 1
	fi
	echo "PASS: contracts verified on $tgt (0 violated, 0 unproven, 0 findings)."
done

# Formatting & lint check specifically on src/exe_sign_cli.asm (via --all-files on real driver AND direct root check)
for tgt in sysv_x64 aapcs64; do
	FMT_ALL=$("$KY" advise -S "$STD_DIR" --target "$tgt" --fmt --lint --all-files "$TMP/sapphire.asm" 2>&1 || true)
	if printf '%s\n' "$FMT_ALL" | grep -q 'exe_sign_cli\.asm'; then
		printf '%s\n' "$FMT_ALL" | grep -A 3 'exe_sign_cli\.asm'
		echo "FAIL: advise --fmt --lint reported finding(s) in src/exe_sign_cli.asm on $tgt"
		exit 1
	fi
done

# Also verify `sapphire check --target sysv_x64,aapcs64 --fmt` on a root-wrapped copy of src/exe_sign_cli.asm
# (src/exe_sign_cli.asm is an include-unit relying on spine.asm's `pin state` and sapphire.asm's imports)
cat > "$TMP/fmt_root.asm" <<EOF
pin state @ sysv_x64:r15, aapcs64:x28, darwin_a64:x28
import "std/abi/exe.asm" as exe
import "std/exe/exe.hydro" as exefmt
import "std/exe/signer.hydro" as exe_sign
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/ed25519.hydro" as ed25519
import "std/crypto/fe25519.hydro" as fe25519
import "std/crypto/sha512.hydro" as sha512
import "std/crypto/blake3.hydro" as blake3
org 0x400000
emit crc32c.rodata
emit sha512.rodata
emit ed25519.rodata
emit crc32c.text
emit blake3.text
emit fe25519.text
emit sha512.text
emit ed25519.text
emit exefmt.text
emit exefmt.text_sig0
emit exe_sign.text
EOF
cat > "$TMP/sys.asm" <<'EOF'
contract read_file
	inputs    abi.arg0, state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract write_file
	inputs    abi.arg0, abi.arg1, abi.arg2
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_net 0
end
contract alloc
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_net 0
end
contract write_cstr
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 96
	stack_net 0
end
contract write_dec
	inputs    abi.arg0, abi.arg1
	clobbers  abi.volatile_gp, flags
	stack_max 128
	stack_net 0
end
contract streq
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end
align 4
read_file:
	do
		let r0 @ abi.ret0, r1 @ abi.ret1
		r0 = 0
		r1 = 0
		ret
	end
write_file:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
alloc:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
write_cstr:
	ret
write_dec:
	ret
streq:
	do
		let r0 @ abi.ret0
		r0 = 0
		ret
	end
EOF
printf 'include once "%s/sys.asm"\nalign 4\n' "$TMP" >> "$TMP/fmt_root.asm"
cat "$ROOT/src/exe_sign_cli.asm" >> "$TMP/fmt_root.asm"

OUT_FMT=$("$KY" check -S "$STD_DIR" --no-simd --target sysv_x64,aapcs64 --fmt "$TMP/fmt_root.asm" 2>&1) || {
	printf '%s\n' "$OUT_FMT"
	echo "FAIL: check --no-simd --target sysv_x64,aapcs64 --fmt failed on src/exe_sign_cli.asm"
	exit 1
}
OK_FMT=$(printf '%s\n' "$OUT_FMT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_FMT" -ne 2 ]; then
	printf '%s\n' "$OUT_FMT"
	echo "FAIL: check --target sysv_x64,aapcs64 --fmt failed on src/exe_sign_cli.asm"
	exit 1
fi
echo "PASS: src/exe_sign_cli.asm passed --fmt and --lint with 0 findings on sysv_x64 & aapcs64."

echo "=== 3. Build Dual-Arch Sign/Verify Driver & Real EXE1 Binaries ==="
"$KY" build -S "$STD_DIR" --target sysv_x64 "$TMP/sapphire.asm" -o "$TMP/sign_cli_x64"
"$KY" build -S "$STD_DIR" --target aapcs64  "$TMP/sapphire.asm" -o "$TMP/sign_cli_a64"
"$KY" build -S "$STD_DIR" --target darwin_a64 "$TMP/sapphire.asm" -o "$TMP/sign_cli_darwin_a64"
chmod +x "$TMP/sign_cli_x64" "$TMP/sign_cli_a64"

# Static aapcs64 disassembly audit on exe_sign_cli_only build (guards against x0 alias self-clobber)
"$KY" build -S "$STD_DIR" --target aapcs64 "$TMP/fmt_root.asm" -o "$TMP/gsc_a64.bin"
"$KY" disasm --target aarch64 --org 0x400000 "$TMP/gsc_a64.bin" > "$TMP/gsc_a64.dis"
if grep -qE '\b(cmp\s+[xw]0,\s*[xw]0|add\s+x0,\s*x0,\s*x0|sub\s+x0,\s*x0,\s*x0)\b' "$TMP/gsc_a64.dis"; then
	grep -nE '\b(cmp\s+[xw]0,\s*[xw]0|add\s+x0,\s*x0,\s*x0|sub\s+x0,\s*x0,\s*x0)\b' "$TMP/gsc_a64.dis"
	echo "FAIL: aapcs64 disassembly contains x0 self-clobber instruction!"
	exit 1
fi

# Build real EXE1 binaries via `sapphire build --emit exe`
cat > "$TMP/sample_app.asm" <<'EOF'
export _start

region text, exec, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		addr @a0, ro_msg
		r0 = mem8[a0]
		ret
	end
end

region rodata, alloc, align=16
ro_msg:
	byte "Sapphire-EXE1-Signed-Payload", 0
end

region data, write, align=16
rw_counter:
	qword 0x0123456789abcdef
end
EOF

"$KY" build -S "$STD_DIR" --target sysv_x64 --emit exe "$TMP/sample_app.asm" -o "$TMP/sample_x64.exe"
"$KY" build -S "$STD_DIR" --target aapcs64  --emit exe "$TMP/sample_app.asm" -o "$TMP/sample_a64.exe"
echo "PASS: Built sign/verify driver (sysv_x64, aapcs64, darwin_a64) and real EXE1 images."

echo "=== 4. Dual-Arch End-to-End Runtime Tests (Native x86_64 & qemu-aarch64) ==="
run_driver_suite() {
	local runner_cmd="$1"
	local label="$2"
	local out_dir="$3"
	mkdir -p "$out_dir"
	python3 - "$runner_cmd" "$out_dir" "$label" "$TMP/sample_x64.exe" "$TMP/sample_a64.exe" <<'PYEOF'
import os, shlex, struct, subprocess, sys

runner = shlex.split(sys.argv[1])
out_dir = sys.argv[2]
label = sys.argv[3]
exe_x64 = sys.argv[4]
exe_a64 = sys.argv[5]

def run_cmd(*args):
    r = subprocess.run(runner + list(args), capture_output=True, text=True)
    return r.returncode, r.stdout, r.stderr

def crc32c(data):
    c = 0xffffffff
    for b in data:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (0x82f63b78 if (c & 1) else 0)
    return c ^ 0xffffffff

def fix_crc(buf):
    scnt, ecnt = buf[7], buf[8]
    mend = 64 + scnt * 32 + ecnt * 16
    buf[60:64] = b"\x00\x00\x00\x00"
    struct.pack_into("<I", buf, 60, crc32c(buf[:mend]))

def find_ext(buf, tag):
    scnt, ecnt = buf[7], buf[8]
    base = 64 + scnt * 32
    for i in range(ecnt):
        t, fl, fo, sz = struct.unpack_from("<IIII", buf, base + i * 16)
        if t == tag:
            return (t, fl, fo, sz)
    return None

TAG_DBG0 = 0x30474244
TAG_SIG0 = 0x30474953

# Inspect original EXE1 DBG0.build_id
orig_bytes = open(exe_x64, "rb").read()
assert orig_bytes[:4] == b"EXE1", "input is not EXE1"
orig_dbg0 = find_ext(orig_bytes, TAG_DBG0)
assert orig_dbg0 is not None, "sapphire --emit exe did not emit DBG0!"
orig_build_id = orig_bytes[orig_dbg0[2]:orig_dbg0[2] + 32]
assert any(b != 0 for b in orig_build_id), "DBG0.build_id unexpectedly all zero"
assert find_ext(orig_bytes, TAG_SIG0) is None, "unsigned EXE1 should not have SIG0"

# Prepare RFC 8032 Ed25519 keys in raw 32B AND 64-char hex formats (with whitespace variants)
seed_vendor_hex = "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
seed_local_hex  = "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb"
# Extra raw 32B seed whose final byte is 0x0a ('\n') to ensure raw 32B is checked BEFORE whitespace trimming!
seed_nl_bytes   = bytes(range(1, 32)) + b"\n"

seed_vendor_raw_p = os.path.join(out_dir, "seed_vendor.raw")
seed_vendor_hex_p = os.path.join(out_dir, "seed_vendor.hex")
seed_local_raw_p  = os.path.join(out_dir, "seed_local.raw")
seed_local_hex_p  = os.path.join(out_dir, "seed_local.hex")
seed_nl_raw_p     = os.path.join(out_dir, "seed_nl.raw")

open(seed_vendor_raw_p, "wb").write(bytes.fromhex(seed_vendor_hex))
open(seed_vendor_hex_p, "wb").write((seed_vendor_hex.upper() + "  \r\n").encode("ascii"))
open(seed_local_raw_p,  "wb").write(bytes.fromhex(seed_local_hex))
open(seed_local_hex_p,  "wb").write((seed_local_hex + "\n").encode("ascii"))
open(seed_nl_raw_p,     "wb").write(seed_nl_bytes)

pub_vendor_raw_p = os.path.join(out_dir, "pub_vendor.raw")
pub_vendor_hex_p = os.path.join(out_dir, "pub_vendor.hex")
pub_local_raw_p  = os.path.join(out_dir, "pub_local.raw")
pub_local_hex_p  = os.path.join(out_dir, "pub_local.hex")
pub_nl_raw_p     = os.path.join(out_dir, "pub_nl.raw")

rc, _, err = run_cmd("pubkey", seed_vendor_raw_p, pub_vendor_raw_p)
assert rc == 0, f"pubkey vendor failed: {err}"
rc, _, err = run_cmd("pubkey", seed_local_hex_p, pub_local_raw_p)
assert rc == 0, f"pubkey local failed: {err}"
rc, _, err = run_cmd("pubkey", seed_nl_raw_p, pub_nl_raw_p)
assert rc == 0, f"pubkey nl-ending raw seed failed: {err}"

pub_vendor_bytes = open(pub_vendor_raw_p, "rb").read()
pub_local_bytes  = open(pub_local_raw_p, "rb").read()
assert pub_vendor_bytes.hex() == "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"
assert pub_local_bytes.hex()  == "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c"
open(pub_vendor_hex_p, "wb").write((pub_vendor_bytes.hex() + "\n").encode("ascii"))
open(pub_local_hex_p,  "wb").write((pub_local_bytes.hex().upper() + "\t \r\n").encode("ascii"))

# 1. Sign with raw 32B seed AND 64-hex seed (--trust vendor and --trust local)
signed_v_raw = os.path.join(out_dir, "signed_vendor_raw.exe")
signed_v_hex = os.path.join(out_dir, "signed_vendor_hex.exe")
signed_l_raw = os.path.join(out_dir, "signed_local_raw.exe")
signed_l_hex = os.path.join(out_dir, "signed_local_hex.exe")
signed_nl    = os.path.join(out_dir, "signed_nl.exe")
signed_a64   = os.path.join(out_dir, "signed_a64_vendor.exe")

rc, out, err = run_cmd("sign", exe_x64, signed_v_raw, seed_vendor_raw_p, "vendor")
assert rc == 0, f"[{label}] sign vendor raw failed: rc={rc} err={err}"
sz_v = os.path.getsize(signed_v_raw)
assert out.strip() == f"signed {signed_v_raw} (trust=vendor, {sz_v} bytes)", f"unexpected sign stdout: {out!r}"

rc, out, err = run_cmd("sign", exe_x64, signed_v_hex, seed_vendor_hex_p, "vendor")
assert rc == 0, f"[{label}] sign vendor hex failed: rc={rc} err={err}"
assert open(signed_v_raw, "rb").read() == open(signed_v_hex, "rb").read(), "raw vs hex seed produced different output!"

rc, out, err = run_cmd("sign", exe_x64, signed_l_raw, seed_local_raw_p, "local")
assert rc == 0, f"[{label}] sign local raw failed: rc={rc} err={err}"
sz_l = os.path.getsize(signed_l_raw)
assert out.strip() == f"signed {signed_l_raw} (trust=local, {sz_l} bytes)", f"unexpected sign stdout: {out!r}"

rc, out, err = run_cmd("sign", exe_x64, signed_l_hex, seed_local_hex_p, "local")
assert rc == 0, f"[{label}] sign local hex failed: rc={rc} err={err}"
assert open(signed_l_raw, "rb").read() == open(signed_l_hex, "rb").read(), "raw vs hex local seed differed!"

# Raw 32B seed ending in 0x0a ('\n')
rc, out, err = run_cmd("sign", exe_x64, signed_nl, seed_nl_raw_p, "vendor")
assert rc == 0, f"[{label}] sign with 0x0a-terminated raw seed failed: {err}"
rc, out, err = run_cmd("verify", signed_nl, pub_nl_raw_p)
assert rc == 0 and "trust=vendor" in out, f"[{label}] verify 0x0a-terminated seed failed: {out} {err}"

# Also sign & verify AArch64 EXE1 image
rc, out, err = run_cmd("sign", exe_a64, signed_a64, seed_vendor_hex_p, "vendor")
assert rc == 0, f"[{label}] sign a64 exe failed: {err}"
rc, out, err = run_cmd("verify", signed_a64, pub_vendor_raw_p, "vendor")
assert rc == 0 and f"verified {signed_a64} (trust=vendor)" in out, f"[{label}] verify a64 exe failed: {out} {err}"

# 2. Verify DBG0.build_id preserved verbatim before vs after signing
signed_v_bytes = open(signed_v_raw, "rb").read()
signed_l_bytes = open(signed_l_raw, "rb").read()
for name, b in [("vendor", signed_v_bytes), ("local", signed_l_bytes)]:
    dbg0 = find_ext(b, TAG_DBG0)
    assert dbg0 is not None, f"DBG0 missing after {name} signing!"
    assert b[dbg0[2]:dbg0[2] + 32] == orig_build_id, f"DBG0.build_id changed after {name} signing!"
    sig0 = find_ext(b, TAG_SIG0)
    assert sig0 is not None and sig0[3] == 136, f"SIG0 missing or wrong size after {name} signing!"

# 2b. Re-sign vendor -> local (out-of-place AND in-place out_path == in_path) and verify DBG0.build_id preserved
resigned_l = os.path.join(out_dir, "resigned_local.exe")
rc, out, err = run_cmd("sign", signed_v_raw, resigned_l, seed_local_hex_p, "local")
assert rc == 0, f"[{label}] re-sign vendor->local failed: rc={rc} err={err}"
assert open(resigned_l, "rb").read() == signed_l_bytes, "re-signed vendor->local differed from direct local sign!"
inplace_exe = os.path.join(out_dir, "inplace.exe")
open(inplace_exe, "wb").write(orig_bytes)
rc, out, err = run_cmd("sign", inplace_exe, inplace_exe, seed_vendor_raw_p, "vendor")
assert rc == 0, f"[{label}] in-place sign failed: rc={rc} err={err}"
assert open(inplace_exe, "rb").read() == signed_v_bytes, "in-place sign differed from out-of-place sign!"

# 3. Verify with raw 32B pubkey AND 64-hex pubkey (with and without --require-trust)
for gpath, pub_r, pub_h, tier in [
    (signed_v_raw, pub_vendor_raw_p, pub_vendor_hex_p, "vendor"),
    (signed_l_raw, pub_local_raw_p,  pub_local_hex_p,  "local"),
]:
    for pub_p in (pub_r, pub_h):
        # No req_trust (NULL)
        rc, out, err = run_cmd("verify", gpath, pub_p)
        assert rc == 0, f"[{label}] verify {gpath} failed: rc={rc} err={err}"
        assert out.strip() == f"verified {gpath} (trust={tier})", f"bad verify stdout: {out!r}"
        # Empty req_trust ("")
        rc, out, err = run_cmd("verify", gpath, pub_p, "")
        assert rc == 0 and f"(trust={tier})" in out, f"[{label}] verify empty req_trust failed: {err}"
        # Matching req_trust
        rc, out, err = run_cmd("verify", gpath, pub_p, tier)
        assert rc == 0 and f"(trust={tier})" in out, f"[{label}] verify matching req_trust failed: {err}"

# 4. Wrong --require-trust MUST fail with exit code 1 + diagnostic
rc, out, err = run_cmd("verify", signed_v_raw, pub_vendor_raw_p, "local")
assert rc == 1 and "trust tier mismatch" in err, f"[{label}] wrong req_trust vendor->local: rc={rc} err={err!r}"
rc, out, err = run_cmd("verify", signed_l_raw, pub_local_hex_p, "vendor")
assert rc == 1 and "trust tier mismatch" in err, f"[{label}] wrong req_trust local->vendor: rc={rc} err={err!r}"

# 5. Wrong pubkey MUST fail with exit code 1 + diagnostic
rc, out, err = run_cmd("verify", signed_v_raw, pub_local_raw_p)
assert rc == 1 and ("key mismatch" in err or "signature" in err), f"[{label}] wrong pubkey raw: rc={rc} err={err!r}"
rc, out, err = run_cmd("verify", signed_v_raw, pub_local_hex_p, "vendor")
assert rc == 1 and ("key mismatch" in err or "signature" in err), f"[{label}] wrong pubkey hex: rc={rc} err={err!r}"

# 6. Unsigned EXE1 MUST fail with exit code 1 + missing SIG0 diagnostic
rc, out, err = run_cmd("verify", exe_x64, pub_vendor_raw_p)
assert rc == 1 and "missing SIG0" in err, f"[{label}] unsigned verify: rc={rc} err={err!r}"

# 7. Flipping 1 byte in signed .exe MUST fail with exit code 1
# 7a. Flip 1 byte in header without recomputing CRC -> invalid EXE1
tamper_hdr = bytearray(signed_v_bytes)
tamper_hdr[32] ^= 1
p_th = os.path.join(out_dir, "tamper_hdr.exe")
open(p_th, "wb").write(tamper_hdr)
rc, out, err = run_cmd("verify", p_th, pub_vendor_raw_p)
assert rc == 1 and "invalid EXE1" in err, f"[{label}] tamper hdr nocrc: rc={rc} err={err!r}"

# 7b. Flip 1 byte in code segment (SEG_RX) -> content digest mismatch
tamper_rx = bytearray(signed_v_bytes)
tamper_rx[4096] ^= 0x01
p_trx = os.path.join(out_dir, "tamper_rx.exe")
open(p_trx, "wb").write(tamper_rx)
rc, out, err = run_cmd("verify", p_trx, pub_vendor_raw_p)
assert rc == 1 and "digest mismatch" in err, f"[{label}] tamper SEG_RX: rc={rc} err={err!r}"

# 7c. Flip 1 byte in header WITH recomputed CRC32C -> content digest mismatch
tamper_recrc = bytearray(signed_v_bytes)
tamper_recrc[32] ^= 1
fix_crc(tamper_recrc)
p_trc = os.path.join(out_dir, "tamper_recrc.exe")
open(p_trc, "wb").write(tamper_recrc)
rc, out, err = run_cmd("verify", p_trc, pub_vendor_raw_p)
assert rc == 1 and "digest mismatch" in err, f"[{label}] tamper recrc: rc={rc} err={err!r}"

# 7d. Flip 1 byte in SIG0 signature -> key mismatch or invalid Ed25519 signature
sig0_desc = find_ext(signed_v_bytes, TAG_SIG0)
tamper_sig = bytearray(signed_v_bytes)
tamper_sig[sig0_desc[2] + 0x48] ^= 0x80
p_tsig = os.path.join(out_dir, "tamper_sig.exe")
open(p_tsig, "wb").write(tamper_sig)
rc, out, err = run_cmd("verify", p_tsig, pub_vendor_raw_p)
assert rc == 1 and ("signature" in err or "key mismatch" in err), f"[{label}] tamper sig: rc={rc} err={err!r}"

# 8. Invalid input EXE1 passed to sign MUST fail closed (exit 1, no output written)
bad_exe_out = os.path.join(out_dir, "should_not_exist.exe")
rc, out, err = run_cmd("sign", p_th, bad_exe_out, seed_vendor_raw_p, "vendor")
assert rc == 1 and not os.path.exists(bad_exe_out), f"[{label}] sign accepted corrupt EXE1! rc={rc} err={err!r}"

# 9. Invalid key lengths, invalid hex, invalid trust strings, missing/empty args -> exit 1
bad_keys = [
    ("empty", b""),
    ("len31", b"A" * 31),
    ("len33_nl", bytes.fromhex(seed_vendor_hex) + b"\n"),
    ("hex63", seed_vendor_hex[:63].encode("ascii")),
    ("hex65", (seed_vendor_hex + "0").encode("ascii")),
    ("bad_hex", ("z" + seed_vendor_hex[1:]).encode("ascii")),
]
for bname, bdata in bad_keys:
    kp = os.path.join(out_dir, f"badkey_{bname}")
    open(kp, "wb").write(bdata)
    rc, _, err = run_cmd("sign", exe_x64, bad_exe_out, kp, "vendor")
    assert rc == 1 and "invalid Ed25519 key" in err, f"[{label}] sign accepted bad key {bname}: rc={rc} err={err!r}"
    rc, _, err = run_cmd("verify", signed_v_raw, kp)
    assert rc == 1 and "invalid Ed25519 public key" in err, f"[{label}] verify accepted bad pubkey {bname}: rc={rc} err={err!r}"

for bad_tier in ("VENDOR", "root", "trusted", "", "-"):
    rc, _, err = run_cmd("sign", exe_x64, bad_exe_out, seed_vendor_raw_p, bad_tier)
    assert rc == 1, f"[{label}] sign accepted bad trust {bad_tier!r}: rc={rc} err={err!r}"

for bad_req in ("VENDOR", "root", "any"):
    rc, _, err = run_cmd("verify", signed_v_raw, pub_vendor_raw_p, bad_req)
    assert rc == 1 and "invalid required trust tier" in err, f"[{label}] verify accepted bad req_trust {bad_req!r}: rc={rc} err={err!r}"

# Missing required args (NULL / empty)
for bad_args in [
    ("sign", "-", bad_exe_out, seed_vendor_raw_p, "vendor"),
    ("sign", exe_x64, "-", seed_vendor_raw_p, "vendor"),
    ("sign", exe_x64, bad_exe_out, "-", "vendor"),
    ("sign", exe_x64, bad_exe_out, seed_vendor_raw_p, "-"),
    ("verify", "-", pub_vendor_raw_p),
    ("verify", signed_v_raw, "-"),
    ("sign", os.path.join(out_dir, "no_such.exe"), bad_exe_out, seed_vendor_raw_p, "vendor"),
    ("sign", exe_x64, bad_exe_out, os.path.join(out_dir, "no_such.key"), "vendor"),
    ("verify", os.path.join(out_dir, "no_such.exe"), pub_vendor_raw_p),
    ("verify", signed_v_raw, os.path.join(out_dir, "no_such.pub")),
]:
    rc, _, _ = run_cmd(*bad_args)
    assert rc == 1, f"[{label}] expected rc=1 for {bad_args}, got rc={rc}"

print(f"PASS [{label}]: all sign/verify, raw+hex keys, DBG0.build_id, tamper, and negative checks passed!")
PYEOF
}

RAN_X64=0
RAN_A64=0
if [ "$X64_CAN_RUN" -eq 1 ]; then
	if [ "$HOST_ARCH" = "x86_64" ]; then
		run_driver_suite "$TMP/sign_cli_x64" "native-x86_64" "$TMP/out_x64"
	else
		run_driver_suite "$X64_QEMU $TMP/sign_cli_x64" "qemu-x86_64" "$TMP/out_x64"
	fi
	RAN_X64=1
fi
if [ "$HOST_ARCH" = "aarch64" ]; then
	run_driver_suite "$TMP/sign_cli_a64" "native-aarch64" "$TMP/out_a64"
	RAN_A64=1
elif [ -n "$A64_QEMU" ]; then
	run_driver_suite "$A64_QEMU $TMP/sign_cli_a64" "qemu-aarch64" "$TMP/out_a64"
	RAN_A64=1
fi

if [ "$RAN_X64" -eq 0 ] && [ "$RAN_A64" -eq 0 ]; then
	echo "FAIL: neither x86_64 nor aarch64 runtime driver could execute!"
	exit 1
fi

if [ "$RAN_X64" -eq 1 ] && [ "$RAN_A64" -eq 1 ]; then
	cmp -s "$TMP/out_x64/signed_vendor_raw.exe" "$TMP/out_a64/signed_vendor_raw.exe"
	cmp -s "$TMP/out_x64/signed_local_hex.exe"  "$TMP/out_a64/signed_local_hex.exe"
	echo "PASS: x86_64 and aarch64 produced BYTE-FOR-BYTE IDENTICAL signed EXE1 binaries!"
fi

echo "=== 5. Integrated Host CLI Checks (sapphire sign / sapphire verify & Privilege Separation) ==="
if "$KY" --help 2>&1 | grep -qE '(^|[[:space:]])sign([[:space:]]|$)' && "$KY" --help 2>&1 | grep -qE '(^|[[:space:]])verify([[:space:]]|$)'; then
	CLI_DIR="$TMP/cli_e2e"
	mkdir -p "$CLI_DIR"
	SEED_V="$TMP/out_x64/seed_vendor.raw"
	SEED_L="$TMP/out_x64/seed_local.hex"
	PUB_V="$TMP/out_x64/pub_vendor.hex"
	PUB_L="$TMP/out_x64/pub_local.raw"
	if [ ! -f "$SEED_V" ]; then
		SEED_V="$TMP/out_a64/seed_vendor.raw"
		SEED_L="$TMP/out_a64/seed_local.hex"
		PUB_V="$TMP/out_a64/pub_vendor.hex"
		PUB_L="$TMP/out_a64/pub_local.raw"
	fi

	# End-to-end `sapphire sign` and `sapphire verify`
	"$KY" sign --key "$SEED_V" --trust vendor -o "$CLI_DIR/vendor.exe" "$TMP/sample_x64.exe"
	"$KY" sign --key "$SEED_L" --trust local  -o "$CLI_DIR/local.exe"  "$TMP/sample_x64.exe"
	"$KY" verify --pubkey "$PUB_V" "$CLI_DIR/vendor.exe"
	"$KY" verify --pubkey "$PUB_V" --require-trust vendor "$CLI_DIR/vendor.exe"
	"$KY" verify --pubkey "$PUB_L" --require-trust local  "$CLI_DIR/local.exe"

	# Wrong --require-trust / wrong --pubkey / tampered byte MUST fail
	if "$KY" verify --pubkey "$PUB_V" --require-trust local "$CLI_DIR/vendor.exe" >/dev/null 2>&1; then
		echo "FAIL: sapphire verify accepted wrong --require-trust!"
		exit 1
	fi
	if "$KY" verify --pubkey "$PUB_L" "$CLI_DIR/vendor.exe" >/dev/null 2>&1; then
		echo "FAIL: sapphire verify accepted wrong --pubkey!"
		exit 1
	fi
	python3 -c 'import sys; b=bytearray(open(sys.argv[1],"rb").read()); b[4096]^=1; open(sys.argv[2],"wb").write(b)' \
		"$CLI_DIR/vendor.exe" "$CLI_DIR/tampered.exe"
	if "$KY" verify --pubkey "$PUB_V" "$CLI_DIR/tampered.exe" >/dev/null 2>&1; then
		echo "FAIL: sapphire verify accepted tampered binary!"
		exit 1
	fi

	# Privilege separation by construction: `sapphire build --key ...` MUST be rejected!
	if "$KY" build -S "$STD_DIR" --target sysv_x64 --emit exe --key "$SEED_V" "$TMP/sample_app.asm" -o "$CLI_DIR/bad.exe" >/dev/null 2>&1; then
		echo "FAIL: privilege separation violated — sapphire build accepted --key!"
		exit 1
	fi
	if "$KY" build -S "$STD_DIR" --target sysv_x64 --emit exe --trust vendor "$TMP/sample_app.asm" -o "$CLI_DIR/bad.exe" >/dev/null 2>&1; then
		echo "FAIL: privilege separation violated — sapphire build accepted --trust!"
		exit 1
	fi
	echo "PASS: Integrated sapphire sign/verify CLI & build --key privilege separation verified!"
else
	echo "INFO: $KY does not yet wire 'sign'/'verify' verbs; standalone module suite passed (integrated CLI checks activate automatically post-wiring)."
fi

echo "=== ALL EXE SIGN/VERIFY CLI (#94 Part 3) TESTS PASSED ==="
