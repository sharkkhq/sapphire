#!/usr/bin/env bash
# tests/test_mixed_hydro.sh — Verify direct .hydro imports, .hydro roots, GLYF single-command build,
# diamond imports, cycles, colliding package filenames, and generated companion conflict checks.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAPPHIRE="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"

TMP="$(mktemp -d /tmp/opencode/sapphire_mixed_hydro.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
ok() { PASS=$((PASS + 1)); echo "  PASS: $1"; }
fail() { echo "  FAIL: $1"; exit 1; }

echo "=== 1. GLYF single-command build parity ==="
"$SAPPHIRE" build --prune --target sysv_x64 "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_one"
chmod +x "$TMP/glyf_one"
GLYF_OUT="$("$TMP/glyf_one" --help 2>&1 || true)"
if ! printf '%s\n' "$GLYF_OUT" | grep -q "usage: glyf"; then
	fail "single-command glyf --help output unexpected"
fi
ok "single-command GLYF build (tools/glyf/main.asm importing cli.hydro) works"

echo "=== 2. Direct .hydro root build & sapphire run ==="
mkdir -p "$TMP/root_app"
cat > "$TMP/root_app/main.hydro" <<'EOF'
region text

export function main(): i64
	return 42
end

end
EOF
set +e
(cd "$TMP/root_app" && "$SAPPHIRE" run main.hydro)
RC=$?
set -e
if [ "$RC" -ne 42 ]; then
	fail "sapphire run main.hydro returned $RC, expected 42"
fi
ok "direct .hydro root build and sapphire run propagate exit code 42"

echo "=== 3. Diamond .hydro import (interned once by canonical path) ==="
mkdir -p "$TMP/diamond"
cat > "$TMP/diamond/leaf.hydro" <<'EOF'
region text

export function seven(): i64
	return 7
end

end
EOF
cat > "$TMP/diamond/left.asm" <<'EOF'
import "leaf.hydro" as leaf
region text, exec
get_left:
	do
		frame save abi.lr, align 16
			invoke leaf.seven
		end
		ret
	end
end
EOF
cat > "$TMP/diamond/right.asm" <<'EOF'
import "leaf.hydro" as leaf
region text, exec
get_right:
	do
		frame save abi.lr, align 16
			invoke leaf.seven
		end
		ret
	end
end
EOF
cat > "$TMP/diamond/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "left.asm" as left
import "right.asm" as right
import "leaf.hydro" as leaf

region text
entry_main:
	do
		let sv0 @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke left.get_left
			sv0 = r0
			invoke right.get_right
			r0 += sv0
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit left.text
emit right.text
emit leaf.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
set +e
(cd "$TMP/diamond" && "$SAPPHIRE" run main.asm)
RC=$?
set -e
if [ "$RC" -ne 14 ]; then
	fail "diamond .hydro import returned $RC, expected 14"
fi
ok "diamond .hydro import interns one canonical module and returns 14"

echo "=== 4. Two packages with the same .hydro filename ==="
mkdir -p "$TMP/twopkg/pkg_a" "$TMP/twopkg/pkg_b"
cat > "$TMP/twopkg/sapphire.toml" <<'EOF'
[packages]
pkga = "pkg_a"
pkgb = "pkg_b"
EOF
cat > "$TMP/twopkg/pkg_a/sapphire.toml" <<'EOF'
[package]
entry = "mod.hydro"
EOF
cat > "$TMP/twopkg/pkg_b/sapphire.toml" <<'EOF'
[package]
entry = "mod.hydro"
EOF
cat > "$TMP/twopkg/pkg_a/mod.hydro" <<'EOF'
region text

export function val(): i64
	return 10
end

end
EOF
cat > "$TMP/twopkg/pkg_b/mod.hydro" <<'EOF'
region text

export function val(): i64
	return 23
end

end
EOF
cat > "$TMP/twopkg/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "pkga" as pa
import "pkgb" as pb

region text
entry_main:
	do
		let sv0 @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke pa.val
			sv0 = r0
			invoke pb.val
			r0 += sv0
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit pa.text
emit pb.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
set +e
(cd "$TMP/twopkg" && "$SAPPHIRE" run main.asm)
RC=$?
set -e
if [ "$RC" -ne 33 ]; then
	fail "two packages with same mod.hydro filename returned $RC, expected 33"
fi
ok "two packages with same mod.hydro filename and [package].entry return 33"

echo "=== 5. Generated .asm companion conflict detection ==="
mkdir -p "$TMP/conflict"
cat > "$TMP/conflict/lib.hydro" <<'EOF'
region text

export function val(): i64
	return 1
end

end
EOF
"$HYDRO" compile "$TMP/conflict/lib.hydro" --reproducible -o "$TMP/conflict/lib.asm"
cat > "$TMP/conflict/main.asm" <<'EOF'
import "lib.hydro" as hlib
import "lib.asm" as alib
nop
EOF
if (cd "$TMP/conflict" && "$SAPPHIRE" build --target sysv_x64 main.asm -o out.bin 2>"$TMP/conflict/err.txt"); then
	fail "accepted conflicting generated .asm companion alongside .hydro source"
fi
if ! grep -Fq "conflicting import" "$TMP/conflict/err.txt"; then
	fail "missing conflict diagnostic: $(cat "$TMP/conflict/err.txt")"
fi
# Reverse import order: generated .asm BEFORE .hydro must also be rejected!
cat > "$TMP/conflict/rev.asm" <<'EOF'
import "lib.asm" as alib
import "lib.hydro" as hlib
nop
EOF
if (cd "$TMP/conflict" && "$SAPPHIRE" build --target sysv_x64 rev.asm -o out.bin 2>"$TMP/conflict/rev_err.txt"); then
	fail "accepted conflicting generated .asm companion imported BEFORE .hydro source"
fi
if ! grep -Fq "conflicting import" "$TMP/conflict/rev_err.txt"; then
	fail "missing reverse-order conflict diagnostic: $(cat "$TMP/conflict/rev_err.txt")"
fi
ok "generated .asm companion imported alongside .hydro source rejected in both import orders"

echo "=== 6. --deps depfile records direct and transitive .hydro inputs ==="
"$SAPPHIRE" build --prune --target sysv_x64 --deps "$TMP/glyf.d" "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_dep"
if ! grep -Fq "cli.hydro" "$TMP/glyf.d"; then
	fail "--deps depfile missing cli.hydro: $(cat "$TMP/glyf.d")"
fi
mkdir -p "$TMP/deps_chain"
cat > "$TMP/deps_chain/leaf.hydro" <<'EOF'
region text

export inline function seven(): i64
	return 7
end

end
EOF
cat > "$TMP/deps_chain/mid.hydro" <<'EOF'
import "leaf.hydro" as leaf

region text

export function fourteen(): i64
	return leaf.seven() + leaf.seven()
end

end
EOF
cat > "$TMP/deps_chain/main.asm" <<'EOF'
import "mid.hydro" as mid
region text
entry_fn:
	do
		frame save abi.lr, align 16
			invoke mid.fourteen
		end
		ret
	end
end
org 0x1000
emit text
emit mid.text
EOF
(cd "$TMP/deps_chain" && "$SAPPHIRE" build --no-cache --target sysv_x64 --deps "$TMP/deps_chain/out.d" main.asm -o "$TMP/deps_chain/out.bin")
if ! grep -Fq "mid.hydro" "$TMP/deps_chain/out.d"; then
	fail "--deps depfile missing direct mid.hydro: $(cat "$TMP/deps_chain/out.d")"
fi
if ! grep -Fq "leaf.hydro" "$TMP/deps_chain/out.d"; then
	fail "--deps depfile missing transitive leaf.hydro: $(cat "$TMP/deps_chain/out.d")"
fi
ok "--deps depfile records direct (cli.hydro, mid.hydro) and transitive (leaf.hydro) .hydro sources"

echo "=== 7. Zero-hydro-binary, empty-cache (--no-cache) isolated builds ==="
mkdir -p "$TMP/isolated_bin" "$TMP/isolated_cwd"
cp "$SAPPHIRE" "$TMP/isolated_bin/sapphire"
chmod +x "$TMP/isolated_bin/sapphire"
ln -s "$ROOT/std" "$TMP/isolated_bin/std"
ISO_SAP="$TMP/isolated_bin/sapphire"
# Verify no hydro binary exists in isolated_bin or isolated_cwd
if [ -e "$TMP/isolated_bin/hydro" ] || [ -e "$TMP/isolated_cwd/hydro" ]; then
	fail "unexpected hydro binary in isolated environment"
fi

# 7a. Typed .hydro root with zero hydro binary & --no-cache
mkdir -p "$TMP/iso_root"
cat > "$TMP/iso_root/main.hydro" <<'EOF'
struct Pair
	a: i64
	b: i64
end

region text

export function main(): i64
	local p: Pair = { a = 19, b = 23 }
	return p.a + p.b
end

end
EOF
(cd "$TMP/iso_root" && PATH=/usr/bin:/bin "$ISO_SAP" build --no-cache main.hydro -o "$TMP/iso_root/app")
chmod +x "$TMP/iso_root/app"
set +e
"$TMP/iso_root/app"
RC=$?
set -e
if [ "$RC" -ne 42 ]; then
	fail "isolated typed .hydro root returned $RC, expected 42"
fi

# 7b. Mixed package graph (.asm + .hydro + [package].entry + re-export + target variant)
mkdir -p "$TMP/iso_mix/app" "$TMP/iso_mix/pkg/src" "$TMP/iso_mix/shared"
cat > "$TMP/iso_mix/app/sapphire.toml" <<'EOF'
[packages]
mpkg = "../pkg"
EOF
cat > "$TMP/iso_mix/pkg/sapphire.toml" <<'EOF'
[package]
entry = "src/entry.hydro"
EOF
cat > "$TMP/iso_mix/shared/base.hydro" <<'EOF'
region text

export inline function base_val(): i64
	return 15
end

end
EOF
cat > "$TMP/iso_mix/pkg/src/entry.hydro" <<'EOF'
import "../../shared/base.hydro" as base
export from "../../shared/base.hydro" { base_val }

region text

export noinline function compute(): i64
	return base.base_val() + 5
end

end
EOF
cat > "$TMP/iso_mix/app/plat.asm" <<'EOF'
contract plat_val
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
region text
plat_val:
	do
		let r0 @ abi.ret0
		r0 = 1
		ret
	end
end
EOF
cat > "$TMP/iso_mix/app/plat_abisysv_x64.asm" <<'EOF'
contract plat_val
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
region text
plat_val:
	do
		let r0 @ abi.ret0
		r0 = 22
		ret
	end
end
EOF
cat > "$TMP/iso_mix/app/plat_abiaapcs64.asm" <<'EOF'
contract plat_val
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
region text
plat_val:
	do
		let r0 @ abi.ret0
		r0 = 22
		ret
	end
end
EOF
cat > "$TMP/iso_mix/app/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "mpkg" as mp
import "plat.asm" as plat

region text
entry_main:
	do
		let sv0 @ abi.s0, r0 @ abi.ret0
		frame save abi.lr, abi.s0, align 16
			invoke mp.compute
			sv0 = r0
			invoke plat.plat_val
			r0 += sv0
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit mp.text
emit plat.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
(cd "$TMP/iso_mix/app" && PATH=/usr/bin:/bin "$ISO_SAP" build --no-cache --target sysv_x64 main.asm -o "$TMP/iso_mix/app/mix_bin")
chmod +x "$TMP/iso_mix/app/mix_bin"
set +e
"$TMP/iso_mix/app/mix_bin"
RC=$?
set -e
if [ "$RC" -ne 42 ]; then
	fail "isolated mixed package graph returned $RC, expected 42"
fi

# 7c. Isolated GLYF build (tools/glyf/main.asm) with --prune --no-cache --target sysv_x64
(cd "$TMP/isolated_cwd" && PATH=/usr/bin:/bin "$ISO_SAP" build --prune --no-cache --target sysv_x64 "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_iso")
chmod +x "$TMP/glyf_iso"
GLYF_ISO_OUT="$("$TMP/glyf_iso" --help 2>&1 || true)"
if ! printf '%s\n' "$GLYF_ISO_OUT" | grep -q "usage: glyf"; then
	fail "isolated glyf --help output unexpected"
fi
ok "zero-hydro-binary --no-cache builds (typed .hydro root, mixed package graph, GLYF) pass"

echo "=== 8. Child-process trace check (zero hydro execve calls) ==="
if command -v strace >/dev/null 2>&1; then
	(cd "$TMP/isolated_cwd" && PATH=/usr/bin:/bin strace -f -e trace=execve -o "$TMP/glyf_strace.log" \
		"$ISO_SAP" build --prune --no-cache --target sysv_x64 "$ROOT/tools/glyf/main.asm" -o "$TMP/glyf_traced")
	if grep -E 'execve\("[^"]*hydro' "$TMP/glyf_strace.log" >/dev/null 2>&1; then
		fail "strace detected external hydro execve during embedded build: $(grep -E 'execve\("[^"]*hydro' "$TMP/glyf_strace.log")"
	fi
	ok "strace verified zero hydro child-process execve calls during GLYF --no-cache build"
elif [ "$(uname -s)" = "Linux" ]; then
	python3 - "$ISO_SAP" "$ROOT/tools/glyf/main.asm" "$TMP/glyf_traced" "$TMP/isolated_cwd" <<'PY'
import ctypes, os, signal, sys

iso_sap, glyf_main, out_bin, cwd = sys.argv[1:5]
libc = ctypes.CDLL("libc.so.6", use_errno=True)
libc.ptrace.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p]
libc.ptrace.restype = ctypes.c_long

PTRACE_TRACEME = 0
PTRACE_CONT = 7
PTRACE_SETOPTIONS = 0x4200
PTRACE_O_TRACEFORK = 0x00000002
PTRACE_O_TRACEVFORK = 0x00000004
PTRACE_O_TRACECLONE = 0x00000008
PTRACE_O_TRACEEXEC = 0x00000010
PTRACE_EVENT_FORK = 1
PTRACE_EVENT_VFORK = 2
PTRACE_EVENT_CLONE = 3
PTRACE_EVENT_EXEC = 4

pid = os.fork()
if pid == 0:
    os.chdir(cwd)
    os.environ["PATH"] = "/usr/bin:/bin"
    if libc.ptrace(PTRACE_TRACEME, 0, None, None) != 0:
        os._exit(126)
    os.execv(iso_sap, [iso_sap, "build", "--prune", "--no-cache", "--target", "sysv_x64", glyf_main, "-o", out_bin])
    os._exit(127)

_, status = os.waitpid(pid, 0)
assert os.WIFSTOPPED(status), f"unexpected initial wait status: {status:#x}"
opts = PTRACE_O_TRACEFORK | PTRACE_O_TRACEVFORK | PTRACE_O_TRACECLONE | PTRACE_O_TRACEEXEC
if libc.ptrace(PTRACE_SETOPTIONS, pid, None, ctypes.c_void_p(opts)) != 0:
    raise SystemExit(f"PTRACE_SETOPTIONS failed: errno={ctypes.get_errno()}")
libc.ptrace(PTRACE_CONT, pid, None, None)

child_events = []
while True:
    wpid, st = os.waitpid(-1, 0)
    if os.WIFEXITED(st):
        if wpid == pid:
            rc = os.WEXITSTATUS(st)
            if rc != 0:
                raise SystemExit(f"traced GLYF build exited with {rc}")
            break
    elif os.WIFSIGNALED(st):
        if wpid == pid:
            raise SystemExit(f"traced GLYF build died with signal {os.WTERMSIG(st)}")
    elif os.WIFSTOPPED(st):
        sig = os.WSTOPSIG(st)
        ev = (st >> 16) & 0xffff
        if sig == signal.SIGTRAP and ev in (PTRACE_EVENT_FORK, PTRACE_EVENT_VFORK, PTRACE_EVENT_CLONE, PTRACE_EVENT_EXEC):
            child_events.append((wpid, ev))
            libc.ptrace(PTRACE_CONT, wpid, None, None)
        else:
            deliver = 0 if sig == signal.SIGTRAP else sig
            libc.ptrace(PTRACE_CONT, wpid, None, ctypes.c_void_p(deliver))

if child_events:
    raise SystemExit(f"ptrace detected unexpected child fork/clone/execve events during GLYF --no-cache build: {child_events}")
PY
	ok "ptrace verified zero child fork/clone/execve calls during GLYF --no-cache build"
else
	echo "  SKIP: strace not available"
fi

echo "=== 9. 6-ABI byte-for-byte parity (embedded vs legacy [tools].hydro) ==="
mkdir -p "$TMP/parity/embedded" "$TMP/parity/legacy"
cat > "$TMP/parity/lib.hydro" <<'EOF'
region text

export function mix(a: i64, b: i64): i64
	if a > b then
		return (a - b) * 3 + 1
	end
	return (b - a) * 2 + 5
end

end
EOF
cat > "$TMP/parity/main.asm" <<'EOF'
import "lib.hydro" as lib

region text
entry_fn:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		frame save abi.lr, align 16
			a0 = 17
			a1 = 9
			invoke lib.mix
		end
		ret
	end
end

org 0x1000
emit text
emit lib.text
EOF
cp "$TMP/parity/lib.hydro" "$TMP/parity/main.asm" "$TMP/parity/embedded/"
cp "$TMP/parity/lib.hydro" "$TMP/parity/main.asm" "$TMP/parity/legacy/"
cat > "$TMP/parity/legacy/sapphire.toml" <<EOF
[tools]
hydro = "$HYDRO"
EOF
for ABI in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	(cd "$TMP/parity/embedded" && PATH=/usr/bin:/bin "$ISO_SAP" build --no-cache --target "$ABI" main.asm -o "$TMP/parity/emb_${ABI}.bin")
	(cd "$TMP/parity/legacy" && "$SAPPHIRE" build --no-cache --target "$ABI" main.asm -o "$TMP/parity/leg_${ABI}.bin")
	if ! cmp -s "$TMP/parity/emb_${ABI}.bin" "$TMP/parity/leg_${ABI}.bin"; then
		fail "6-ABI parity mismatch between embedded and legacy [tools].hydro on $ABI"
	fi
done
ok "6-ABI byte-for-byte parity verified (embedded vs legacy [tools].hydro)"

echo "=== 10. inspect plan reports embedded vs legacy [tools].hydro ==="
PLAN_EMB_HUMAN="$(cd "$TMP/parity/embedded" && PATH=/usr/bin:/bin "$ISO_SAP" inspect plan main.asm)"
PLAN_EMB_JSON="$(cd "$TMP/parity/embedded" && PATH=/usr/bin:/bin "$ISO_SAP" inspect plan --json main.asm)"
if ! printf '%s\n' "$PLAN_EMB_HUMAN" | grep -Fq "hydro_frontend: embedded"; then
	fail "inspect plan (human) missing embedded hydro_frontend: $PLAN_EMB_HUMAN"
fi
if ! printf '%s\n' "$PLAN_EMB_JSON" | grep -Fq '"hydro_frontend":"embedded"'; then
	fail "inspect plan (--json) missing embedded hydro_frontend: $PLAN_EMB_JSON"
fi
PLAN_LEG_HUMAN="$(cd "$TMP/parity/legacy" && "$SAPPHIRE" inspect plan main.asm)"
PLAN_LEG_JSON="$(cd "$TMP/parity/legacy" && "$SAPPHIRE" inspect plan --json main.asm)"
if ! printf '%s\n' "$PLAN_LEG_HUMAN" | grep -Fq "hydro_frontend: external"; then
	fail "inspect plan (human) missing external hydro_frontend: $PLAN_LEG_HUMAN"
fi
if ! printf '%s\n' "$PLAN_LEG_JSON" | grep -Fq '"hydro_frontend":"external"'; then
	fail "inspect plan (--json) missing external hydro_frontend: $PLAN_LEG_JSON"
fi
if ! printf '%s\n' "$PLAN_LEG_JSON" | grep -Fq '"hydro_legacy_tool"'; then
	fail "inspect plan (--json) missing hydro_legacy_tool: $PLAN_LEG_JSON"
fi
ok "inspect plan (human & --json) reports embedded by default and external + hydro_legacy_tool when [tools].hydro is set"

echo "=== 11. Order-independent .asm -> .hydro -> .asm cycle rejection ==="
mkdir -p "$TMP/mcycle"
cat > "$TMP/mcycle/clean.asm" <<'EOF'
CONST_OK = 1
EOF
cat > "$TMP/mcycle/cyc_h.hydro" <<'EOF'
import "cyc_a.asm" as ca
region text
export function fh(): i64
	return ca.fa()
end
end
EOF
cat > "$TMP/mcycle/cyc_a.asm" <<'EOF'
// hydro: function fa(): i64
import "cyc_h.hydro" as cyh
contract fa
	inputs none
	outputs abi.ret0
	clobbers abi.ret0, flags
	stack_net 0
end
region text
fa:
	do
		frame save abi.lr, align 16
			invoke cyh.fh
		end
		ret
	end
end
EOF
cat > "$TMP/mcycle/order1.asm" <<'EOF'
import "clean.asm" as cl_mod
import "cyc_a.asm" as ca
nop
EOF
cat > "$TMP/mcycle/order2.asm" <<'EOF'
import "cyc_h.hydro" as cyh
import "clean.asm" as cl_mod
nop
EOF
if (cd "$TMP/mcycle" && "$SAPPHIRE" build --target sysv_x64 order1.asm -o out1.bin 2>"$TMP/mcycle/err1.txt"); then
	fail "accepted .asm -> .hydro -> .asm cycle (order1)"
fi
if ! grep -iq "cycl" "$TMP/mcycle/err1.txt"; then
	fail "missing cycle diagnostic (order1): $(cat "$TMP/mcycle/err1.txt")"
fi
if (cd "$TMP/mcycle" && "$SAPPHIRE" build --target sysv_x64 order2.asm -o out2.bin 2>"$TMP/mcycle/err2.txt"); then
	fail "accepted .asm -> .hydro -> .asm cycle (order2)"
fi
if ! grep -iq "cycl" "$TMP/mcycle/err2.txt"; then
	fail "missing cycle diagnostic (order2): $(cat "$TMP/mcycle/err2.txt")"
fi
ok ".asm -> .hydro -> .asm cycle rejected in both import orders"

echo "=== 12. Located diagnostics for imported .hydro error ==="
mkdir -p "$TMP/locdiag"
cat > "$TMP/locdiag/bad_imp.hydro" <<'EOF'
region text

export function broken(): i64
	return undefined_symbol_xyz
end

end
EOF
cat > "$TMP/locdiag/main.asm" <<'EOF'
import "bad_imp.hydro" as bad
nop
EOF
if (cd "$TMP/locdiag" && PATH=/usr/bin:/bin "$ISO_SAP" build --no-cache --target sysv_x64 main.asm -o out.bin 2>"$TMP/locdiag/err.txt"); then
	fail "expected error for undefined symbol in imported bad_imp.hydro"
fi
if ! grep -Fq "bad_imp.hydro" "$TMP/locdiag/err.txt" || ! grep -Fq ":4:" "$TMP/locdiag/err.txt"; then
	fail "located diagnostic missing bad_imp.hydro:4: $(cat "$TMP/locdiag/err.txt")"
fi
ok "located diagnostic reports exact imported .hydro filename and line number (bad_imp.hydro:4)"

echo "=== 13. Warm-cache invalidation when .hydro imports an edited .asm file & --deps parity ==="
mkdir -p "$TMP/asm_dep_cache" "$TMP/asm_dep_cdir"
cat > "$TMP/asm_dep_cache/consts.asm" <<'EOF'
VAL = 11
EOF
cat > "$TMP/asm_dep_cache/use_consts.hydro" <<'EOF'
import "consts.asm" as c

region text

export function get_val(): i64
	return c.VAL
end

end
EOF
cat > "$TMP/asm_dep_cache/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "use_consts.hydro" as uc

region text
entry_main:
	do
		frame save abi.lr, align 16
			invoke uc.get_val
		end
		ret
	end
end

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=entry_main)
emit text
emit uc.text
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
EOF
(cd "$TMP/asm_dep_cache" && PATH=/usr/bin:/bin "$ISO_SAP" build --cache-dir "$TMP/asm_dep_cdir" --deps "$TMP/asm_dep_cache/warm.d" --target sysv_x64 main.asm -o "$TMP/asm_dep_cache/app1")
chmod +x "$TMP/asm_dep_cache/app1"
set +e
"$TMP/asm_dep_cache/app1"
RC1=$?
set -e
if [ "$RC1" -ne 11 ]; then
	fail "initial .hydro->.asm import returned $RC1, expected 11"
fi
if ! grep -Fq "consts.asm" "$TMP/asm_dep_cache/warm.d"; then
	fail "warm --deps missing transitive consts.asm: $(cat "$TMP/asm_dep_cache/warm.d")"
fi
cat > "$TMP/asm_dep_cache/consts.asm" <<'EOF'
VAL = 29
EOF
(cd "$TMP/asm_dep_cache" && PATH=/usr/bin:/bin "$ISO_SAP" build --cache-dir "$TMP/asm_dep_cdir" --target sysv_x64 main.asm -o "$TMP/asm_dep_cache/app2")
chmod +x "$TMP/asm_dep_cache/app2"
set +e
"$TMP/asm_dep_cache/app2"
RC2=$?
set -e
if [ "$RC2" -ne 29 ]; then
	fail "warm-cache rebuild after editing imported consts.asm returned $RC2, expected 29 (stale cache hit)"
fi
ok "warm cache invalidates when .asm imported by .hydro changes and --deps records transitive .asm"

echo "PASS: test_mixed_hydro ($PASS checks)"
