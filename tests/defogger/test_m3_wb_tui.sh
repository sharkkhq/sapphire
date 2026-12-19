#!/usr/bin/env bash
# End-to-End Verification Suite for Milestone 3:
# Interactive Code-Intelligence TUI (`defogger-wb tui`)
# Verifies 3-pane adaptive layout (120x36 & 80x24), views 1..4 (Disas, Decomp C/Hydro, CFG, Doctor),
# live `/` filter, Enter jump + `b` back-history, inline rename/comment/retype + `s` atomic notes
# round-trip, PTY interactive smoke test, cross-ABI builds (sysv_x64/aapcs64/darwin_a64),
# dual-arch contract/pin proof, and <5ms frame render latency on `./sapphire`.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/test_m3_wb_tui.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

echo "=== 1. Dual-Arch Contract & Pin Proof (session.asm -> tui.asm) ==="
"$SAP" check --target aapcs64,sysv_x64 --check-unemitted --std-pin --pin-safe "$ROOT/tools/defogger/wb/session.asm"

echo "=== 2. Cross-ABI Builds (sysv_x64, aapcs64, darwin_a64) ==="
"$SAP" build --target sysv_x64   "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb-x64"
"$SAP" build --target aapcs64    "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb-a64"
"$SAP" build --target darwin_a64 "$ROOT/tools/defogger/wb/main.asm" -o "$TMP/defogger-wb-darwin"
if [ "$HOST_ABI" = "aapcs64" ]; then
    WB="$TMP/defogger-wb-a64"
else
    WB="$TMP/defogger-wb-x64"
fi
chmod +x "$WB"

echo "=== 3. Build Synthetic Probe Binary (+ .defogger Sidecar) ==="
cat > "$TMP/probe.asm" <<'ASM'
import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=dispatch_main)

fn_leaf_add:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 := a0
		r0 += a1
		r0 += 42
		ret
	end

fn_loop_sum:
	do
		let n @ abi.arg0, acc @ abi.ret0, t0 @ abi.t0
		acc = 0
		t0 = 0
		while t0 <u n do
			acc += t0
			t0 += 1
		end
		ret
	end

dispatch_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 10
			a1 = 20
			invoke fn_leaf_add
			a0 := r0
			invoke fn_loop_sum
		end
		ret
	end

_text_end:
align exe.PAGE_SIZE
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
ASM

"$SAP" build --target "$HOST_ABI" --defogger "$TMP/probe.defogger" "$TMP/probe.asm" -o "$TMP/probe"
chmod +x "$TMP/probe"

echo "=== 4. Run Headless Render, Navigation, Filter, Live Edit, PTY & Bench Checks ==="
python3 - "$WB" "$TMP/probe" "$TMP/probe.defogger" "$ROOT/sapphire" "$TMP" <<'PY'
import os, sys, pty, select, subprocess, re

WB, PROBE, SIDECAR, SAP, TMP = sys.argv[1:]

def run_tui(binary, wxh="120x36", keys=None, sidecar=None, notes=None, bench=False):
    cmd = [WB, "tui", binary, "--headless-render", wxh]
    if sidecar:
        cmd += ["-g", sidecar]
    if notes:
        cmd += ["-a", notes]
    if keys is not None:
        cmd += ["--keys", keys]
    if bench:
        cmd += ["--bench"]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
    assert res.returncode == 0, f"cmd failed ({res.returncode}): {cmd}\nstderr={res.stderr}"
    lines = res.stdout.splitlines()
    w, h = map(int, wxh.split("x"))
    assert len(lines) == h, f"expected {h} lines, got {len(lines)}"
    for i, ln in enumerate(lines):
        assert len(ln) == w, f"line {i}: expected {w} cols, got {len(ln)}: {ln!r}"
    return res.stdout, res.stderr, lines

# 4a. 120x36 3-pane adaptive layout
out120, _, lines120 = run_tui(PROBE, "120x36", sidecar=SIDECAR)
assert "[1]Disas [2]Decomp [3]CFG [4]Doctor" in lines120[0], lines120[0]
assert "Functions (" in lines120[1], lines120[1]
assert "Disas:" in lines120[1], lines120[1]
assert "Inspector" in lines120[1], lines120[1]
assert "fn_leaf_add" in out120 and "fn_loop_sum" in out120 and "dispatch_main" in out120
print("  [ok] 120x36 3-pane layout verified")

# 4b. 80x24 narrow adaptive layout (Right Inspector auto-hidden when cols < 100)
out80, _, lines80 = run_tui(PROBE, "80x24", sidecar=SIDECAR)
assert "Functions (" in lines80[1]
assert "Disas:" in lines80[1]
assert "Inspector" not in lines80[1], f"Inspector should be hidden at 80 cols: {lines80[1]}"
print("  [ok] 80x24 narrow layout (Inspector auto-hidden) verified")

# 4c. View switching 1..4 + H (C vs Hydro toggle)
out_c, _, _ = run_tui(PROBE, "120x36", keys="2", sidecar=SIDECAR)
assert "Decomp [C]:" in out_c, out_c[:400]
out_hy, _, _ = run_tui(PROBE, "120x36", keys="2H", sidecar=SIDECAR)
assert "Decomp [Hydro]:" in out_hy, out_hy[:400]
out_cfg, _, _ = run_tui(PROBE, "120x36", keys="3", sidecar=SIDECAR)
assert "CFG:" in out_cfg and "+--- BB#0" in out_cfg and "+->" in out_cfg, out_cfg[:800]
out_doc, _, _ = run_tui(SAP, "120x36", keys="4")
assert "Doctor: P:" in out_doc and ("PROVEN" in out_doc or "OBSERVED" in out_doc or "SUSPECTED" in out_doc)
print("  [ok] Views 1..4 (Disas, Decomp C/Hydro, CFG, Doctor) verified")

# 4d. Doctor Enter jump directly into Disas
out_djump, _, lines_dj = run_tui(SAP, "120x36", keys="4<CR>")
assert "Disas:" in lines_dj[1], lines_dj[1]
assert "Jumped to " in lines_dj[-1], lines_dj[-1]
print("  [ok] Doctor Enter -> Disas jump verified")

# 4e. Live `/` incremental filter + Esc clear
out_flt, _, lines_flt = run_tui(PROBE, "120x36", keys="/fn_loop<CR>", sidecar=SIDECAR)
assert "Functions (1/" in lines_flt[1] and "/fn_loop" in lines_flt[1], lines_flt[1]
out_clr, _, lines_clr = run_tui(PROBE, "120x36", keys="/fn_loop<ESC>", sidecar=SIDECAR)
assert "Filter cleared" in lines_clr[-1], lines_clr[-1]
assert "/fn_loop" not in lines_clr[1], lines_clr[1]
print("  [ok] Live `/` filter & Esc clear verified")

# 4f. Sidebar Enter jump + `b` back history
out_jmp, _, lines_jmp = run_tui(PROBE, "120x36", keys="/fn_loop<CR><CR>", sidecar=SIDECAR)
assert "Disas: fn_loop_sum" in lines_jmp[1], lines_jmp[1]
assert "Jumped to fn_loop_sum" in lines_jmp[-1], lines_jmp[-1]
out_back, _, lines_back = run_tui(PROBE, "120x36", keys="/fn_loop<CR><CR>b", sidecar=SIDECAR)
assert "Disas: fn_loop_sum" not in lines_back[1], lines_back[1]
assert "Returned via jump history" in lines_back[-1], lines_back[-1]
print("  [ok] Enter jump + `b` back-history stack verified")

# 4g. Inline rename (`n`), comment (`;`), retype (`t`), dirty `*`, atomic save (`s`) & reload round-trip
notes_file = os.path.join(TMP, "tui_saved.notes")
# Navigate to fn_leaf_add, check dirty `*` after rename, add comment, add type, save notes
out_dirty, _, lines_dirty = run_tui(PROBE, "120x36", keys="/fn_leaf<CR><CR>nmy_leaf_renamed<CR>", sidecar=SIDECAR, notes=notes_file)
assert "probe*" in lines_dirty[0], f"expected dirty * in top bar: {lines_dirty[0]}"
assert "Disas: my_leaf_renamed" in lines_dirty[1], lines_dirty[1]

out_edit, _, lines_edit = run_tui(
    PROBE, "120x36",
    keys="/fn_leaf<CR><CR>nmy_leaf_renamed<CR>;tui_comment_ok<CR>tu64(u64, u64)<CR>s",
    sidecar=SIDECAR, notes=notes_file
)
assert "probe*" not in lines_edit[0], f"dirty * should clear after save: {lines_edit[0]}"
assert "Saved notes to " in lines_edit[-1], lines_edit[-1]
assert "tui_comment_ok" in out_edit
assert "u64(u64, u64)" in out_edit
assert os.path.exists(notes_file), "notes file not created"
notes_txt = open(notes_file).read()
assert "DEFOGGER_ANNOT v1" in notes_txt
assert "my_leaf_renamed" in notes_txt
assert "tui_comment_ok" in notes_txt
assert "u64(u64, u64)" in notes_txt

# Reload in fresh TUI process using saved notes
out_reload, _, lines_reload = run_tui(PROBE, "120x36", keys="/my_leaf_renamed<CR><CR>", sidecar=SIDECAR, notes=notes_file)
assert "Disas: my_leaf_renamed" in lines_reload[1], lines_reload[1]
assert "tui_comment_ok" in out_reload, "reloaded comment not visible"
assert "u64(u64, u64)" in out_reload, "reloaded type not visible"
print("  [ok] Inline rename/comment/retype + atomic `s` save & reload round-trip verified")

# 4g2. `t` retype while sidebar focused targets selected sidebar function (not active_func)
notes_sb = os.path.join(TMP, "tui_sb_retype.notes")
# Filter `/fn_loop<CR>` focuses sidebar on fn_loop_sum without changing active_func, then `t` retypes it
out_sbr, _, lines_sbr = run_tui(
    PROBE, "120x36",
    keys="/fn_loop<CR>tu64(usize)<CR><CR>s",
    sidecar=SIDECAR, notes=notes_sb
)
assert "Disas: fn_loop_sum" in lines_sbr[1], lines_sbr[1]
assert "u64(usize)" in out_sbr, "sidebar-focused `t` retype did not apply to fn_loop_sum"
assert os.path.exists(notes_sb), "sidebar retype notes file not created"
assert "u64(usize)" in open(notes_sb).read()
print("  [ok] Sidebar-focused `t` retype targets selected sidebar function verified")

# 4g3. Invalid --headless-render arguments exit 2 (never fall back to raw TTY mode)
for bad_args in [
    [WB, "tui", PROBE, "--headless-render", "0x0"],
    [WB, "tui", PROBE, "--headless-render", "bad"],
    [WB, "tui", PROBE, "--headless-render"],
]:
    res = subprocess.run(bad_args, capture_output=True, text=True, timeout=5)
    assert res.returncode == 2, f"expected rc=2 for {bad_args}, got {res.returncode}\nstderr={res.stderr}"
    assert "error: invalid --headless-render" in res.stderr, f"missing error msg for {bad_args}: {res.stderr!r}"
print("  [ok] Invalid --headless-render exits 2 without entering TTY mode verified")

# 4h. PTY interactive smoke test + unrecognized CSI (mouse & bracketed paste) immunity
master_fd, slave_fd = pty.openpty()
proc = subprocess.Popen(
    [WB, "tui", PROBE, "-g", SIDECAR],
    stdin=slave_fd, stdout=slave_fd, stderr=slave_fd, close_fds=True
)
os.close(slave_fd)
buf = bytearray()
# Wait briefly for initial frame, then send mouse CSI, bracketed-paste CSI, view switch & quit
ready, _, _ = select.select([master_fd], [], [], 2.0)
if ready:
    buf.extend(os.read(master_fd, 65536))
# If CSI parsing leaked '[' or ';', sidebar would toggle or comment prompt would trap '2q'
os.write(master_fd, b"\x1b[<0;10;20M\x1b[200~\x1b[201~2q")
while True:
    r, _, _ = select.select([master_fd], [], [], 2.0)
    if not r:
        break
    try:
        chunk = os.read(master_fd, 65536)
        if not chunk:
            break
        buf.extend(chunk)
    except OSError:
        break
os.close(master_fd)
rc = proc.wait(timeout=5)
assert rc == 0, f"PTY exit code {rc}"
pty_out = bytes(buf)
assert b"\x1b[?1049h" in pty_out, "missing alt-screen enter sequence"
assert b"\x1b[?1049l" in pty_out, "missing alt-screen leave sequence"
assert b"\x1b[?25h" in pty_out, "missing show-cursor leave sequence"
assert b"Comment:" not in pty_out, "unrecognized mouse CSI leaked ';' into Comment prompt"
assert b"Rename:" not in pty_out, "unrecognized CSI leaked 'n' into Rename prompt"
print(f"  [ok] PTY interactive smoke test + mouse/paste CSI immunity verified ({len(pty_out)} bytes ANSI output, clean exit)")

# 4i. Frame render latency benchmark on `./sapphire` (must be < 5 ms = 5000 us)
_, bench_err, _ = run_tui(SAP, "120x36", keys="jjj2H31", bench=True)
m = re.search(r"tui_bench:\s+frames=(\d+)\s+last_us=(\d+)\s+max_us=(\d+)\s+grid=(\d+x\d+)", bench_err)
assert m, f"missing bench line: {bench_err!r}"
frames, last_us, max_us, grid = int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)
print(f"  [ok] Bench on ./sapphire ({grid}): frames={frames}, last_us={last_us}us, max_us={max_us}us")
assert max_us < 5000, f"frame render latency too high: {max_us}us >= 5000us"
PY

echo "PASS: test_m3_wb_tui.sh"
