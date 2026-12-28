#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
cd "$ROOT"

KY="./sapphire"
HOST_ARCH="$(uname -m)"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/hydro_alias_interop.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# Detect native / qemu runners for both architectures
A64_RUNNER=()
A64_MODE=""
if [ "$HOST_ARCH" = "aarch64" ]; then
    A64_MODE="NATIVE"
else
    QEMU_A64="$(command -v qemu-aarch64 || command -v qemu-aarch64-static || true)"
    if [ -n "$QEMU_A64" ]; then
        A64_RUNNER=("$QEMU_A64")
        A64_MODE="EMULATED"
    fi
fi

X64_RUNNER=()
X64_MODE=""
if [ "$HOST_ARCH" = "x86_64" ]; then
    X64_MODE="NATIVE"
else
    QEMU_X64=""
    if [ -x /usr/local/bin/qemu-x86_64 ]; then
        QEMU_X64="/usr/local/bin/qemu-x86_64"
    else
        QEMU_X64="$(command -v qemu-x86_64 || command -v qemu-x86_64-static || true)"
    fi
    if [ -n "$QEMU_X64" ]; then
        X64_RUNNER=("$QEMU_X64")
        X64_MODE="EMULATED"
    fi
fi

run_a64() {
    if [ "${#A64_RUNNER[@]}" -gt 0 ]; then
        "${A64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

run_x64() {
    if [ "${#X64_RUNNER[@]}" -gt 0 ]; then
        "${X64_RUNNER[@]}" "$@"
    else
        "$@"
    fi
}

if [ -z "$A64_MODE" ] || [ -z "$X64_MODE" ]; then
    echo "FAIL: need both aarch64 and x86_64 runners (host=$HOST_ARCH, a64=$A64_MODE, x64=$X64_MODE)"
    exit 1
fi

echo "=== 1. Build hydro_a64 & hydro_x64 ==="
HYDRO_A64="$TMP/hydro_a64"
HYDRO_X64="$TMP/hydro_x64"
"$KY" build --target aapcs64 tools/hydro/hydro.asm -o "$HYDRO_A64"
"$KY" build --target sysv_x64 tools/hydro/hydro.asm -o "$HYDRO_X64"
chmod +x "$HYDRO_A64" "$HYDRO_X64"

if [ "$HOST_ARCH" = "aarch64" ]; then
    HYDRO_HOST="$HYDRO_A64"
else
    HYDRO_HOST="$HYDRO_X64"
fi

echo "=== 2. Layer 2 OS & Crypto Alias Facades (io, fs, net, sync, thread, proc, random, time) ==="
cat > "$TMP/layer2_app.hydro" << 'EOF'
import "std/os/io.asm" as osio
import "std/os/fs.asm" as osfs
import "std/os/net.asm" as net
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "std/os/proc.asm" as proc
import "std/crypto/random.asm" as rng
import "std/os/time.asm" as ostime

region text
    export function run_layer2(): u64
        // 1. std/os/io.asm constants (and unannotated Linux aliases do not crash)
        if osio.STDIN_FD ~= 0 then
            return 1
        end
        if osio.STDOUT_FD ~= 1 then
            return 2
        end
        if osio.STDERR_FD ~= 2 then
            return 3
        end

        // 2. std/os/fs.asm aliases: getcwd -> impl.getcwd, exists -> impl.file_exists
        local cwd: [256]u8
        local cwd_len: isize = osfs.getcwd(&cwd[0], 256 as usize)
        if cwd_len <= 0 then
            return 4
        end
        local ex: u64 = osfs.exists(&cwd[0] as *const u8)
        if ex == 0 then
            return 5
        end

        // 3. std/os/net.asm aliases: udp_socket -> impl.udp_socket, close -> impl.close
        local sock: i32 = net.udp_socket()
        if sock < 0 then
            return 6
        end
        local cl: i32 = net.close(sock)
        if cl < 0 then
            return 7
        end

        // 4. std/os/sync.asm alias: futex_wake -> impl.futex_wake
        local word: u32 = 0
        local woke: i32 = sync.futex_wake(&word, 1 as u32)
        if woke < 0 then
            return 8
        end

        // 5. std/os/thread.asm alias: self -> impl.self
        local tid: i32 = thr.self()
        if tid <= 0 then
            return 9
        end

        // 6. std/os/proc.asm aliases: getppid -> impl.getppid, pipe_create -> impl.pipe_create
        local ppid: i32 = proc.getppid()
        if ppid <= 0 then
            return 10
        end
        local fds: [2]i32
        local pr: i32 = proc.pipe_create(&fds[0])
        if pr < 0 then
            return 11
        end
        local c0: i32 = net.close(fds[0])
        local c1: i32 = net.close(fds[1])
        if c0 < 0 or c1 < 0 then
            return 12
        end

        // 7. std/crypto/random.asm aliases: fill_bytes -> impl.fill_bytes, u64 -> impl.u64
        local rbuf: [16]u8
        local fr: isize = rng.fill_bytes(&rbuf[0], 16 as usize)
        if fr < 0 then
            return 13
        end
        local rv: u64, ok: bool = rng.u64()
        if not ok then
            return 14
        end
        // Touch rv to keep it live without assuming non-zero
        local _keep: u64 = rv ^ rv

        // 8. std/os/time.asm (if_abi linux active branch, no darwin/win64 dup collision)
        local t0: u64 = ostime.clock_monotonic_ns()
        if t0 == 0 then
            return 15
        end

        return 42 + _keep
    end
end
EOF

run_a64 "$HYDRO_A64" compile "$TMP/layer2_app.hydro" -o "$TMP/layer2_a64.asm"
run_x64 "$HYDRO_X64" compile "$TMP/layer2_app.hydro" -o "$TMP/layer2_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/layer2_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/layer2_x64.asm")
echo "  PASS: hydro_a64 ($A64_MODE) and hydro_x64 ($X64_MODE) emitted byte-identical layer2_app.asm"

cat > "$TMP/layer2_harness.asm" << 'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "std/atomic.asm" as atom
import "std/net/http.hydro" as http
import "std/net/dns.hydro" as dns
import "std/os/linux.asm" as oslinux
import "std/os/io.asm" as osio
import "std/os/fs.asm" as osfs
import "std/os/net.asm" as net
import "std/os/sync.asm" as sync
import "std/os/thread.asm" as thr
import "std/os/proc.asm" as proc
import "std/crypto/random.asm" as rng
import "std/os/time.asm" as ostime
import "layer2_x64.asm" as app

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		invoke app.run_layer2
		let code @ abi.arg0, res @ abi.ret0
		code := res
		sys_trap lsys.SYS_EXIT_GROUP
	end

emit app.text
emit atom.text
emit http.text
emit dns.text
emit oslinux.ipc
emit oslinux.net
emit osio.text
emit osfs.text
emit net.text
emit sync.text
emit thr.text
emit proc.text
emit rng.text
emit ostime.text
_text_end:
align 0x1000
_mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP" "$TMP/layer2_harness.asm" >/dev/null
echo "  PASS: layer2_harness.asm strict contracts proven on sysv_x64 and aapcs64"

"$KY" build --target aapcs64 -I "$TMP" "$TMP/layer2_harness.asm" -o "$TMP/layer2_a64_bin"
"$KY" build --target sysv_x64 -I "$TMP" "$TMP/layer2_harness.asm" -o "$TMP/layer2_x64_bin"
chmod +x "$TMP/layer2_a64_bin" "$TMP/layer2_x64_bin"

set +e
run_a64 "$TMP/layer2_a64_bin"
RC_A64=$?
run_x64 "$TMP/layer2_x64_bin"
RC_X64=$?
set -e
if [ "$RC_A64" -ne 42 ] || [ "$RC_X64" -ne 42 ]; then
    echo "  FAIL: layer2_harness exited with a64=$RC_A64, x64=$RC_X64 (expected 42)"
    exit 1
fi
echo "  PASS: Layer 2 OS & Crypto alias facades executed cleanly (exit 42 on aapcs64 $A64_MODE & sysv_x64 $X64_MODE)"

echo "=== 3. Verify GPU Backend Chained & Region-Scoped Aliases (AMD RDNA2 + Adreno A7xx aapcs64) ==="
cat > "$TMP/gpu_check.hydro" << 'EOF'
import "std/gpu/backend_gpuamd_rdna2.asm" as gpu

region text
    export function ok(): u64
        return 1
    end
end
EOF
"$HYDRO_HOST" check "$TMP/gpu_check.hydro"
echo "  PASS: std/gpu/backend_gpuamd_rdna2.asm chained unannotated contract aliases accepted cleanly"

cat > "$TMP/gpu_adreno_check.hydro" << 'EOF'
import "std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm" as gpu

region text
    export function ok(): u64
        return 1
    end
end
EOF
"$HYDRO_HOST" compile --target aapcs64 "$TMP/gpu_adreno_check.hydro" -o "$TMP/gpu_adreno_check.asm"
echo "  PASS: std/gpu/backend_gpuadreno_a7xx_abiaapcs64.asm region-scoped aliases accepted under --target aapcs64"

echo "=== 4. Chained Cross-Module + Local + Forward + Const + Conditional Aliases ==="
mkdir -p "$TMP/chain"
cat > "$TMP/chain/leaf.asm" << 'EOF'
MAGIC = 17

// hydro: function add_nums(a: i64, b: i64): i64
contract add_nums
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

region text, align=16
add_nums:
	do
		let a @ abi.arg0, b @ abi.arg1, res @ abi.ret0
		res := a
		res += b
		ret
	end
end
EOF

cat > "$TMP/chain/mid.asm" << 'EOF'
import "leaf.asm" as lf

alias MID_MAGIC = lf.MAGIC
alias fwd_add   = late_add
alias late_add  = lf.add_nums

region text, align=16
	emit lf.text
end
EOF

cat > "$TMP/chain/top.asm" << 'EOF'
if_abi linux
	import "mid.asm" as m

	alias TOP_MAGIC = m.MID_MAGIC
	alias top_add   = m.fwd_add

	region text, align=16
		emit m.text
	end
elseif_abi win64
	alias top_add = nonexistent_win64_mod.bad_sym
end
EOF

cat > "$TMP/chain/app.hydro" << 'EOF'
import "top.asm" as top

region text
    export function run_chain(): u64
        local sum: i64 = top.top_add(10, 15)
        return (sum as u64) + (top.TOP_MAGIC as u64)
    end
end
EOF

run_a64 "$HYDRO_A64" compile "$TMP/chain/app.hydro" -o "$TMP/chain/app_a64.asm"
run_x64 "$HYDRO_X64" compile "$TMP/chain/app.hydro" -o "$TMP/chain/app_x64.asm"
cmp <(grep -v '^// @hydro-tool ' "$TMP/chain/app_a64.asm") <(grep -v '^// @hydro-tool ' "$TMP/chain/app_x64.asm")
echo "  PASS: chained alias fixture emitted byte-identical .asm across hydro_a64 & hydro_x64"

cat > "$TMP/chain/harness.asm" << 'EOF'
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as lsys
import "top.asm" as top
import "app_x64.asm" as app

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

_start:
	do
		invoke app.run_chain
		let code @ abi.arg0, res @ abi.ret0
		code := res
		sys_trap lsys.SYS_EXIT_GROUP
	end

emit app.text
emit top.text
_text_end:
align 0x1000
_mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts -I "$TMP/chain" "$TMP/chain/harness.asm" >/dev/null
"$KY" build --target aapcs64 -I "$TMP/chain" "$TMP/chain/harness.asm" -o "$TMP/chain/bin_a64"
"$KY" build --target sysv_x64 -I "$TMP/chain" "$TMP/chain/harness.asm" -o "$TMP/chain/bin_x64"
chmod +x "$TMP/chain/bin_a64" "$TMP/chain/bin_x64"

set +e
run_a64 "$TMP/chain/bin_a64"
RC_A64=$?
run_x64 "$TMP/chain/bin_x64"
RC_X64=$?
set -e
if [ "$RC_A64" -ne 42 ] || [ "$RC_X64" -ne 42 ]; then
    echo "  FAIL: chained alias harness exited with a64=$RC_A64, x64=$RC_X64 (expected 42)"
    exit 1
fi
echo "  PASS: chained aliases (cross-module, local forward, struct, const, if_abi) executed (exit 42 on aapcs64 & sysv_x64)"

echo "=== 5. Target-Specific if_arch / if_abi Branch Selection (--target sysv_x64 vs aapcs64) ==="
cat > "$TMP/chain/arch_sel.asm" << 'EOF'
if_arch aarch64
	VAL = 64
elseif_arch x86
	VAL = 86
end
alias PICKED = VAL
EOF
cat > "$TMP/chain/arch_app.hydro" << 'EOF'
import "arch_sel.asm" as sel
region text
    export function get_val(): u64
        const if sel.PICKED == 64 then
            return 64
        else
            return 86
        end
    end
end
EOF
"$HYDRO_HOST" compile --target aapcs64 "$TMP/chain/arch_app.hydro" -o "$TMP/chain/arch_a64.asm"
"$HYDRO_HOST" compile --target sysv_x64 "$TMP/chain/arch_app.hydro" -o "$TMP/chain/arch_x64.asm"
grep -q '= 64' "$TMP/chain/arch_a64.asm"
grep -q '= 86' "$TMP/chain/arch_x64.asm"
echo "  PASS: --target aapcs64 selected if_arch aarch64 (64) and --target sysv_x64 selected elseif_arch x86 (86)"

echo "=== 6. Negative Diagnostic Checks (Cyclic & Unresolved Aliases) ==="
expect_fail() {
    local label="$1"
    local file="$2"
    local want="$3"
    set +e
    OUT="$("$HYDRO_HOST" check "$file" 2>&1)"
    RC=$?
    set -e
    if [ "$RC" -eq 0 ]; then
        echo "  FAIL: $label unexpectedly succeeded"
        exit 1
    fi
    if ! echo "$OUT" | grep -q "$want"; then
        echo "  FAIL: $label missing expected diagnostic '$want'; got: $OUT"
        exit 1
    fi
    echo "  PASS (neg): $label -> $(echo "$OUT" | head -n 1)"
}

mkdir -p "$TMP/neg"

cat > "$TMP/neg/self_cyc.asm" << 'EOF'
alias a = a
EOF
cat > "$TMP/neg/self_cyc.hydro" << 'EOF'
import "self_cyc.asm" as m
EOF
expect_fail "self_cyclic_alias" "$TMP/neg/self_cyc.hydro" "cyclic alias declaration"

cat > "$TMP/neg/two_cyc.asm" << 'EOF'
alias a = b
alias b = a
EOF
cat > "$TMP/neg/two_cyc.hydro" << 'EOF'
import "two_cyc.asm" as m
EOF
expect_fail "two_cyclic_alias" "$TMP/neg/two_cyc.hydro" "cyclic alias declaration"

cat > "$TMP/neg/three_cyc.asm" << 'EOF'
alias a = b
alias b = c
alias c = a
EOF
cat > "$TMP/neg/three_cyc.hydro" << 'EOF'
import "three_cyc.asm" as m
EOF
expect_fail "three_cyclic_alias" "$TMP/neg/three_cyc.hydro" "cyclic alias declaration"

cat > "$TMP/neg/bad_sub.asm" << 'EOF'
alias bad = no_such_mod.foo
EOF
cat > "$TMP/neg/bad_sub.hydro" << 'EOF'
import "bad_sub.asm" as m
EOF
expect_fail "unknown_submod_alias" "$TMP/neg/bad_sub.hydro" "unresolved alias target"

cat > "$TMP/neg/bad_sym.asm" << 'EOF'
import "../chain/leaf.asm" as lf
alias bad = lf.no_such_sym
EOF
cat > "$TMP/neg/bad_sym.hydro" << 'EOF'
import "bad_sym.asm" as m
EOF
expect_fail "missing_submod_sym_alias" "$TMP/neg/bad_sym.hydro" "unresolved alias target"

cat > "$TMP/neg/bad_local.asm" << 'EOF'
alias bad = no_such_local_sym
EOF
cat > "$TMP/neg/bad_local.hydro" << 'EOF'
import "bad_local.asm" as m
EOF
expect_fail "missing_local_sym_alias" "$TMP/neg/bad_local.hydro" "unresolved alias target"

echo "=== 7. Regression Checks: enum/bitfield/if_const Nesting, Block Comments, Inactive Contracts & Rodata Labels ==="
mkdir -p "$TMP/reg"

# 7a. enum / bitfield / if_const inside if_abi linux must NOT pop cond_sp and activate elseif_abi win64
cat > "$TMP/reg/blocks_mod.asm" << 'EOF'
if_abi linux
	enum Color
		RED = 1
		BLUE = 2
	end
	bitfield Flags, u32
		low: 0..7
	end
	if_const 1
		INNER_OK = 7
	end
	GOOD_CONST = 42
elseif_abi win64
	alias bad_from_win64 = nonexistent_win64.sym
end
EOF
cat > "$TMP/reg/blocks_app.hydro" << 'EOF'
import "blocks_mod.asm" as bm
region text
    export function f(): u64
        return bm.GOOD_CONST as u64
    end
end
EOF
"$HYDRO_HOST" check "$TMP/reg/blocks_app.hydro"
echo "  PASS: enum/bitfield/if_const inside if_abi linux kept elseif_abi win64 inactive"

# 7b. Block comments containing `if_abi win64` or `// hydro: function` must NOT corrupt cond_stk or register funcs
cat > "$TMP/reg/blkcmt_mod.asm" << 'EOF'
/*
if_abi win64
// hydro: function commented_out(): u64
*/
// hydro: function real_fn(): u64
contract real_fn
	inputs    none
	outputs   abi.ret0
	clobbers  abi.ret0
	stack_max 0
	stack_net 0
end
EOF
cat > "$TMP/reg/blkcmt_app.hydro" << 'EOF'
import "blkcmt_mod.asm" as cm
region text
    export function f(): u64
        return cm.real_fn()
    end
end
EOF
"$HYDRO_HOST" check "$TMP/reg/blkcmt_app.hydro"
echo "  PASS: /* if_abi win64 */ block comment did not drop subsequent // hydro: function real_fn"

cat > "$TMP/reg/blkcmt_neg.hydro" << 'EOF'
import "blkcmt_mod.asm" as cm
region text
    export function f(): u64
        return cm.commented_out()
    end
end
EOF
expect_fail "commented_out_hydro_func" "$TMP/reg/blkcmt_neg.hydro" "unknown imported function"

# 7c. Inactive `if_abi win64` contract must NOT be recorded on Linux (aliasing it must fail as unresolved)
cat > "$TMP/reg/win_contract_sub.asm" << 'EOF'
if_abi win64
	contract win_only_fn
		inputs    none
		outputs   abi.ret0
		clobbers  abi.volatile
		stack_max 0
		stack_net 0
	end
end
EOF
cat > "$TMP/reg/win_contract_top.asm" << 'EOF'
import "win_contract_sub.asm" as sub
alias win_only_fn = sub.win_only_fn
EOF
cat > "$TMP/reg/win_contract_neg.hydro" << 'EOF'
import "win_contract_top.asm" as m
EOF
expect_fail "inactive_win64_contract_alias" "$TMP/reg/win_contract_neg.hydro" "unresolved alias target"

# 7d. Valid `alias` to a `region rodata` data label in a submodule must NOT fail `hydro check`
cat > "$TMP/reg/rodata_sub.asm" << 'EOF'
region rodata, align=8
lut_table:
	qword 1, 2, 3, 4
end
EOF
cat > "$TMP/reg/rodata_top.asm" << 'EOF'
import "rodata_sub.asm" as sub
alias lut_table = sub.lut_table
EOF
cat > "$TMP/reg/rodata_app.hydro" << 'EOF'
import "rodata_top.asm" as m
region text
    export function ok(): u64
        return 1
    end
end
EOF
"$HYDRO_HOST" check "$TMP/reg/rodata_app.hydro"
echo "  PASS: alias to region rodata label in submodule accepted cleanly"

echo "=== ALL HYDRO ALIAS INTEROP TESTS PASSED ==="
