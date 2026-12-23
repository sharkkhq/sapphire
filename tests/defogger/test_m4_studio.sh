#!/usr/bin/env bash
# tests/defogger/test_m4_studio.sh — Milestone 4 Defogger Studio (Milotic native GUI) Verification Suite
# Covers:
#   1. Clean build via tools/defogger/build.mk `defogger-studio` (sysv_x64/aapcs64 host)
#   2. Strict UIML v1 + CSS v1 parse (MILOTIC_OK; any parse error prints code:line:col & exits non-zero)
#   3. Headless deterministic PNG/PPM renders for ALL 5 tabs (Disassembly, Decompile, CFG Graph,
#      Doctor, Diff) on ./sapphire and a branching/looping probe with .defogger sidecar, dark+light
#   4. PNG dimension (1280x800) + non-blank pixel variance verification + <300ms startup/render timing
#   5. Cross-architecture aapcs64 cross-build + optional qemu-aarch64 bit-identical PPM verification
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
TMP="$(mktemp -d /tmp/opencode/test_m4_studio.XXXXXX)"
PREVIEW_DIR="${STUDIO_PREVIEW_DIR:-/tmp/opencode}"
mkdir -p "$PREVIEW_DIR" /tmp/opencode
trap 'rm -rf "$TMP"' EXIT

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
    HOST_ABI="aapcs64"
else
    HOST_ABI="sysv_x64"
fi

# Locate Milotic (auto-discovered by build.mk, allow env override)
if [ -z "${MILOTIC_DIR:-}" ]; then
    for cand in "$ROOT/../milotic" "$HOME/Projects/milotic" "$HOME/projects/milotic"; do
        if [ -f "$cand/c_api.asm" ]; then MILOTIC_DIR="$(cd "$cand" && pwd)"; break; fi
    done
fi
if [ -z "${MILOTIC_DIR:-}" ] || [ ! -f "$MILOTIC_DIR/c_api.asm" ]; then
    echo "FAIL: Milotic not found; set MILOTIC_DIR=/path/to/milotic" >&2
    exit 1
fi

# Optional external GLYF font pack for crisp text rendering (opt-in via STUDIO_FONTS)
STUDIO_FONT_ARGS=()
if [ -n "${STUDIO_FONTS:-}" ] && [ -f "$STUDIO_FONTS" ]; then
    STUDIO_FONT_ARGS=(--fonts "$STUDIO_FONTS")
fi

echo "=== 1. Build the integrated Studio frontend ==="
STUDIO="$TMP/defogger"
studio_flags=(-DDEFOGGER_STUDIO -I "$MILOTIC_DIR")
if [[ -f $MILOTIC_DIR/font_glyf.asm ]]; then studio_flags+=(-DMILOTIC_BUNDLED_GLYF); fi
"$SAP" build --opt safe --target "$HOST_ABI" "${studio_flags[@]}" "$ROOT/tools/defogger/main.asm" -o "$STUDIO"
chmod +x "$STUDIO"
test -x "$STUDIO" || { echo "FAIL: defogger-studio binary missing: $STUDIO" >&2; exit 1; }
python3 - "$ROOT/tools/defogger/studio/app.uiml" "$ROOT/tools/defogger/studio/app.css" <<'PY'
import sys
for p in sys.argv[1:]:
    b = open(p, "rb").read()
    assert not b.startswith(b"\xef\xbb\xbf"), f"UTF-8 BOM forbidden: {p}"
    assert b"\r" not in b, f"bare CR forbidden: {p}"
print("  PASS: app.uiml / app.css strict UTF-8 LF clean (no BOM/CR)")
PY
echo "  PASS: built $STUDIO ($(wc -c < "$STUDIO" | tr -d ' ') bytes)"

echo "=== 2. Build Branching/Looping Probes with .defogger Sidecars (v1 + v2) ==="
probe_asm() {
    local out="$1" variant="$2"
    cat > "$out" <<'EOF'
import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=probe_main)

region text, align=16
align 16
fn_sum:
	do
		let n @ abi.arg0, x @ abi.arg1, acc @ abi.ret0, cnt @ abi.s0
		frame save abi.lr, abi.s0, align 16
			acc = 0
			cnt := n
			.loop:
			if cnt <=s 0 then
				goto .done
			end
			acc += x
			cnt -= 1
			goto .loop
			.done:
		end
		ret
	end

align 16
fn_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 := a0
		if a0 >s a1 then
			goto .gt
		end
		if a0 == a1 then
			goto .eq
		end
		r0 = a1
		r0 -= DELTA_A
		ret
		.gt:
		r0 += DELTA_B
		ret
		.eq:
		r0 += 0x55
		ret
	end

align 16
probe_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 5
			a1 = 3
			invoke fn_sum
			a0 := r0
			a1 = 2
			invoke fn_branch
		end
		ret
	end
end

region rodata, align=16
	byte 0
end
emit text
emit rodata
align exe.PAGE_SIZE
_text_end:
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF
    if [ "$variant" = "v2" ]; then
        sed -i 's/DELTA_A/5/; s/DELTA_B/9/' "$out"
        python3 - "$out" <<'PY'
import sys
p=sys.argv[1]
s=open(p).read()
extra='''
align 16
fn_added:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		r0 := a0
		r0 += a1
		r0 += 11
		ret
	end
'''
s=s.replace('\nalign 16\nprobe_main:', extra+'\nalign 16\nprobe_main:')
s=s.replace('\t\t\tinvoke fn_branch\n\t\tend', '\t\t\tinvoke fn_branch\n\t\t\ta0 := r0\n\t\t\ta1 = 1\n\t\t\tinvoke fn_added\n\t\tend')
open(p,'w').write(s)
PY
    else
        sed -i 's/DELTA_A/3/; s/DELTA_B/7/' "$out"
    fi
}

probe_asm "$TMP/probe_v1.asm" v1
probe_asm "$TMP/probe_v2.asm" v2
"$SAP" build --opt safe --target "$HOST_ABI" -g "$TMP/probe_v1.defogger" -m "$TMP/probe_v1.map" "$TMP/probe_v1.asm" -o "$TMP/probe_v1"
"$SAP" build --opt safe --target "$HOST_ABI" -g "$TMP/probe_v2.defogger" "$TMP/probe_v2.asm" -o "$TMP/probe_v2"
FN_SUM_VA="$(awk '$NF ~ /(^|\.)fn_sum$/ { print $1; exit }' "$TMP/probe_v1.map")"
[ -n "$FN_SUM_VA" ] || { echo "FAIL: fn_sum missing from probe_v1.map" >&2; exit 1; }
cat > "$TMP/fn_sum.notes" <<EOF
TYPE 0 $FN_SUM_VA - u64 fn_sum(u64 n, u64 x)
CMT 0 $FN_SUM_VA - sums x into acc n times
EOF
echo "  PASS: built branching/looping v1+v2 probes + .defogger sidecars + fn_sum notes ($FN_SUM_VA)"

echo "=== 2b. Build Dynamic Trace Probe & JSONL Trace (indirect call + hot loop + cold BB) ==="
cat > "$TMP/trace_probe.asm" <<'EOF'
import "std/host_exe.asm" as exe
org exe.ORG_BASE
emit exe.header(entry=exe._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit exe.start_main(entry_fn=trace_main)

region text, align=16
align 16
trace_target:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		r0 := a0
		r0 += 7
		ret
	end

align 16
trace_dispatch:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, fptr @ abi.t0
		frame save abi.lr, align 16
			addr.near @fptr, trace_target
			invoke_ind @fptr
		end
		ret
	end

align 16
trace_hot:
	do
		let n @ abi.arg0, sel @ abi.arg1, r0 @ abi.ret0, cnt @ abi.s0
		frame save abi.lr, abi.s0, align 16
			r0 = 0
			cnt := n
			.loop_hdr:
			if cnt <=s 0 then
				goto .loop_done
			end
			r0 += 5
			cnt -= 1
			goto .loop_hdr
			.loop_done:
			if sel == 777 then
				// COLD_BEGIN
				r0 += 99
				goto .cold_done
				// COLD_END
			end
			r0 += 1
			.cold_done:
		end
		ret
	end

align 16
trace_main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 32
			a1 = 5
			invoke trace_hot
			a0 = 41
			invoke trace_dispatch
		end
		ret
	end
end

region rodata, align=16
	byte 0
end
emit text
emit rodata
align exe.PAGE_SIZE
_text_end:
_data_start:
	qword 0
_data_end:
_mem_end:
emit exe.footer
EOF
"$SAP" build --opt safe --target "$HOST_ABI" -g "$TMP/trace_probe.defogger" -m "$TMP/trace_probe.map" -l "$TMP/trace_probe.lst" "$TMP/trace_probe.asm" -o "$TMP/trace_probe"
python3 - "$TMP/trace_probe.asm" "$TMP/trace_probe.map" "$TMP/trace_probe.lst" "$TMP/probe.jsonl" <<'PY'
import json, re, sys

asm_path, map_path, lst_path, out_path = sys.argv[1:]

# Symbol VAs from the Sapphire map
syms = {}
for line in open(map_path):
    m = re.match(r"0x([0-9a-fA-F]+)\s+(\S+)", line)
    if m:
        name = m.group(2).split(".")[-1]
        syms[name] = int(m.group(1), 16)
sorted_vas = sorted(set(syms.values()))

def next_va(va):
    for v in sorted_vas:
        if v > va:
            return v
    return va + 0x10000

# Instruction VAs and source lines from the expanded listing
insns = []
rx_insn = re.compile(r"^([0-9a-fA-F]{16})\s+[0-9a-fA-F]{2}\s")
rx_src = re.compile(r"\(([^():\s]+):(\d+)\)\s*$")
for line in open(lst_path):
    if not rx_insn.match(line):
        continue
    m = rx_src.search(line)
    if not m:
        continue
    if m.group(1).split("/")[-1] != asm_path.split("/")[-1]:
        continue
    insns.append((int(line[:16], 16), int(m.group(2)), line.rstrip()))
insns.sort()

src_lines = open(asm_path).read().splitlines()
def find_line(substr):
    for idx, ln in enumerate(src_lines, 1):
        if substr in ln:
            return idx
    raise AssertionError(f"source marker not found: {substr}")

cold_begin = find_line("// COLD_BEGIN")
cold_end = find_line("// COLD_END")
loop_hdr = find_line(".loop_hdr:")
loop_done = find_line(".loop_done:")
cond_line = find_line("if cnt <=s 0 then")
body_line = find_line("r0 += 5")
invoke_line = find_line("invoke_ind @fptr")

def fn_insns(name):
    lo = syms[name]
    hi = next_va(lo)
    return [rec for rec in insns if lo <= rec[0] < hi]

hot_all = fn_insns("trace_hot")
hot_pre = [r for r in hot_all if r[1] < loop_hdr]
hot_loop = [r for r in hot_all if loop_hdr <= r[1] < loop_done]
hot_post = [r for r in hot_all if r[1] >= loop_done and not (cold_begin < r[1] < cold_end)]
assert hot_pre and hot_loop and hot_post, (len(hot_pre), len(hot_loop), len(hot_post))
assert hot_loop and any(r[1] == body_line for r in hot_loop)
cond_insns = [r for r in hot_all if r[1] == cond_line]
body_insns = [r for r in hot_loop if r[1] == body_line]
assert cond_insns and body_insns

events = []
def ev_insn(va):
    events.append({"kind": "insn", "pc": hex(va), "actor": 1})

LOOP_ITERS = 40
for r in hot_pre:
    ev_insn(r[0])
cond_branch_va = cond_insns[-1][0]
events.append({"kind": "branch", "pc": hex(cond_branch_va), "target": hex(body_insns[0][0]), "actor": 1})
for _ in range(LOOP_ITERS):
    for r in hot_loop:
        ev_insn(r[0])
for r in hot_post:
    ev_insn(r[0])

target_all = fn_insns("trace_target")
dispatch_all = fn_insns("trace_dispatch")
call_slice = [i for i, r in enumerate(dispatch_all) if r[1] == invoke_line]
assert call_slice, "invoke_ind instruction missing from listing"
call_pos = call_slice[-1]
disp_pre = dispatch_all[:call_pos + 1]
disp_post = dispatch_all[call_pos + 1:]
for _ in range(3):
    for r in disp_pre:
        ev_insn(r[0])
    for r in target_all:
        ev_insn(r[0])
    for r in disp_post:
        ev_insn(r[0])

# Observed memory type hint at trace_target entry
events.append({"kind": "mem", "pc": hex(target_all[0][0]), "addr": "0x0",
               "value": "0x12345678", "size": 8, "write": False, "actor": 1})

with open(out_path, "w") as f:
    for ev in events:
        f.write(json.dumps(ev, separators=(",", ":")) + "\n")
print(f"  PASS: wrote {len(events)} trace events (loop x{LOOP_ITERS}, indirect call x3, cold BB unexecuted)")
PY

echo "=== 3. Headless PNG Renders Across All 5 Tabs (Dark + Light) & Timing Gate ==="
LAST_MS=0
render_png() {
    local out="$1"; shift
    local err="$TMP/stderr.log"
    : > "$err"
    local t0 t1 rc
    t0="$(date +%s%N)"
    set +e
    "$STUDIO" gui "$@" "${STUDIO_FONT_ARGS[@]+"${STUDIO_FONT_ARGS[@]}"}" --headless-png "$out" 2>"$err"
    rc=$?
    set -e
    t1="$(date +%s%N)"
    LAST_MS=$(( (t1 - t0) / 1000000 ))
    if [ "$rc" -ne 0 ]; then
        echo "FAIL: render failed (rc=$rc): $STUDIO $*" >&2
        cat "$err" >&2 || true
        exit 1
    fi
    if [ -s "$err" ]; then
        echo "FAIL: unexpected stderr (UIML/CSS parse error or diagnostic):" >&2
        cat "$err" >&2
        exit 1
    fi
    [ -s "$out" ] || { echo "FAIL: empty PNG output: $out" >&2; exit 1; }
}

# All 5 tabs on the real ./sapphire binary (dark) — also assert <300ms startup+render
SAP_BIN="$ROOT/sapphire"
[ -x "$SAP_BIN" ] || SAP_BIN="$SAP"
render_png "$PREVIEW_DIR/studio_preview_disas.png"     "$SAP_BIN" --tab disas     --dark
MS_DISAS="$LAST_MS"
echo "  disas:     ${MS_DISAS}ms"
[ "$MS_DISAS" -lt 300 ] || { echo "FAIL: disas startup+render ${MS_DISAS}ms >= 300ms" >&2; exit 1; }

render_png "$PREVIEW_DIR/studio_preview_semir.png"     "$SAP_BIN" --tab disas --semir --dark
MS_SEMIR="$LAST_MS"
echo "  semir:     ${MS_SEMIR}ms"
[ "$MS_SEMIR" -lt 300 ] || { echo "FAIL: semir startup+render ${MS_SEMIR}ms >= 300ms" >&2; exit 1; }

render_png "$PREVIEW_DIR/studio_preview_decompile.png" "$SAP_BIN" --tab decompile --dark
MS_DECOMP="$LAST_MS"
echo "  decompile: ${MS_DECOMP}ms"
[ "$MS_DECOMP" -lt 300 ] || { echo "FAIL: decompile startup+render ${MS_DECOMP}ms >= 300ms" >&2; exit 1; }

render_png "$TMP/sap_cfg_dark.png" "$SAP_BIN" --tab cfg --dark
MS_CFG="$LAST_MS"
echo "  cfg:       ${MS_CFG}ms"
[ "$MS_CFG" -lt 300 ] || { echo "FAIL: cfg startup+render ${MS_CFG}ms >= 300ms" >&2; exit 1; }

render_png "$PREVIEW_DIR/studio_preview_doctor.png" "$SAP_BIN" --tab doctor --dark
MS_DOC="$LAST_MS"
echo "  doctor:    ${MS_DOC}ms"
[ "$MS_DOC" -lt 300 ] || { echo "FAIL: doctor startup+render ${MS_DOC}ms >= 300ms" >&2; exit 1; }

render_png "$PREVIEW_DIR/studio_preview_light.png" "$SAP_BIN" --tab disas --light
echo "  light:     ${LAST_MS}ms"

# Verify --system-fonts clean fallback (works whether or not a system .glyf pack is installed)
render_png "$TMP/sysfonts_fallback.png" "$SAP_BIN" --tab disas --dark --system-fonts
echo "  sysfonts:  ${LAST_MS}ms"

# Branching/looping probe with sidecar: disas, decomp, cfg (loop back-edge), doctor
render_png "$TMP/probe_disas.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab disas --func fn_sum --dark
render_png "$TMP/probe_decomp.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab decompile --func fn_sum --dark
render_png "$TMP/probe_disas_annot.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" -a "$TMP/fn_sum.notes" --tab disas --func fn_sum --dark
render_png "$TMP/probe_decomp_annot.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" -a "$TMP/fn_sum.notes" --tab decompile --func fn_sum --dark
cmp -s "$TMP/probe_disas.png" "$TMP/probe_disas_annot.png" && { echo "FAIL: annotated disas render identical to unannotated" >&2; exit 1; }
cmp -s "$TMP/probe_decomp.png" "$TMP/probe_decomp_annot.png" && { echo "FAIL: annotated decomp render identical to unannotated" >&2; exit 1; }
render_png "$PREVIEW_DIR/studio_preview_cfg.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab cfg --func fn_sum --dark
render_png "$TMP/probe_cfg_branch.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab cfg --func fn_branch --dark
render_png "$TMP/probe_doctor.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab doctor --dark
render_png "$TMP/probe_cfg_light.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab cfg --func fn_sum --light

# Diff tab: probe_v1 vs probe_v2 (exact + changed + added) with sidecars
render_png "$PREVIEW_DIR/studio_preview_diff.png" "$TMP/probe_v1" "$TMP/probe_v2" \
    -g "$TMP/probe_v1.defogger" --sidecar-b "$TMP/probe_v2.defogger" --tab diff --dark
render_png "$TMP/diff_light.png" "$TMP/probe_v1" "$TMP/probe_v2" \
    -g "$TMP/probe_v1.defogger" --sidecar-b "$TMP/probe_v2.defogger" --tab diff --light
# Diff tab with no second binary (clean prompt path)
render_png "$TMP/diff_empty.png" "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab diff --dark

# Dynamic-to-static trace overlay: hot loop BB hits + cold branch BB + indirect call target
render_png "$PREVIEW_DIR/studio_preview_cfg_trace.png" "$TMP/trace_probe" -g "$TMP/trace_probe.defogger" --trace "$TMP/probe.jsonl" --tab cfg --func trace_hot --dark
render_png "$TMP/trace_cfg_base.png" "$TMP/trace_probe" -g "$TMP/trace_probe.defogger" --tab cfg --func trace_hot --dark
cmp -s "$PREVIEW_DIR/studio_preview_cfg_trace.png" "$TMP/trace_cfg_base.png" && { echo "FAIL: trace CFG render identical to untraced CFG render" >&2; exit 1; }
render_png "$TMP/trace_disas.png" "$TMP/trace_probe" -g "$TMP/trace_probe.defogger" --trace "$TMP/probe.jsonl" --tab disas --func trace_dispatch --dark
render_png "$TMP/trace_disas_base.png" "$TMP/trace_probe" -g "$TMP/trace_probe.defogger" --tab disas --func trace_dispatch --dark
cmp -s "$TMP/trace_disas.png" "$TMP/trace_disas_base.png" && { echo "FAIL: trace disas render identical to untraced disas render" >&2; exit 1; }
render_png "$TMP/trace_target_disas.png" "$TMP/trace_probe" -g "$TMP/trace_probe.defogger" --trace "$TMP/probe.jsonl" --tab disas --func trace_target --dark
echo "  PASS: trace overlay CFG + disas renders distinct from untraced renders"

# Deterministic PPM output path
"$STUDIO" gui "$SAP_BIN" --tab disas --dark "${STUDIO_FONT_ARGS[@]+"${STUDIO_FONT_ARGS[@]}"}" --headless-ppm "$TMP/disas.ppm"
python3 - "$TMP/disas.ppm" <<'PY'
import sys
data = open(sys.argv[1], "rb").read()
hdr = b"P6\n1280 800\n255\n"
assert data.startswith(hdr), f"bad PPM header: {data[:20]!r}"
assert len(data) == len(hdr) + 1280 * 800 * 3, f"bad PPM payload size: {len(data)}"
# Non-blank color variance on sampled pixels
found = set()
for y in range(0, 800, 16):
    base = len(hdr) + y * 1280 * 3
    for x in range(0, 1280, 16):
        o = base + x * 3
        found.add((data[o], data[o+1], data[o+2]))
assert len(found) > 8, f"PPM appears blank: {len(found)} sampled colors"
print(f"  PASS: PPM P6 1280x800 verified ({len(found)} sampled colors)")
PY

echo "=== 4. PNG Dimension & Non-Blank Pixel Variance Gate ==="
python3 - "$PREVIEW_DIR/studio_preview_disas.png" \
          "$PREVIEW_DIR/studio_preview_semir.png" \
          "$PREVIEW_DIR/studio_preview_decompile.png" \
          "$PREVIEW_DIR/studio_preview_cfg.png" \
          "$PREVIEW_DIR/studio_preview_cfg_trace.png" \
          "$PREVIEW_DIR/studio_preview_doctor.png" \
          "$PREVIEW_DIR/studio_preview_light.png" \
          "$PREVIEW_DIR/studio_preview_diff.png" \
          "$TMP/sysfonts_fallback.png" \
          "$TMP/sap_cfg_dark.png" \
          "$TMP/probe_disas.png" "$TMP/probe_decomp.png" "$TMP/probe_doctor.png" \
          "$TMP/probe_disas_annot.png" "$TMP/probe_decomp_annot.png" \
          "$TMP/probe_cfg_branch.png" "$TMP/probe_cfg_light.png" \
          "$TMP/trace_cfg_base.png" "$TMP/trace_disas.png" "$TMP/trace_disas_base.png" \
          "$TMP/trace_target_disas.png" \
          "$TMP/diff_light.png" "$TMP/diff_empty.png" <<'PY'
import sys, struct, zlib, hashlib

def decode_png(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"{path}: bad PNG signature"
    pos = 8
    idat = b""
    w = h = bd = ct = inter = 0
    while pos < len(data):
        ln = struct.unpack(">I", data[pos:pos+4])[0]
        typ = data[pos+4:pos+8]
        chunk = data[pos+8:pos+8+ln]
        pos += 12 + ln
        if typ == b"IHDR":
            w, h, bd, ct, comp, filt, inter = struct.unpack(">IIBBBBB", chunk)
        elif typ == b"IDAT":
            idat += chunk
        elif typ == b"IEND":
            break
    assert bd == 8 and inter == 0, f"{path}: unsupported PNG format bd={bd} inter={inter}"
    bpp = 4 if ct == 6 else 3 if ct == 2 else 0
    assert bpp in (3, 4), f"{path}: unsupported color type {ct}"
    raw = zlib.decompress(idat)
    stride = w * bpp
    prev = bytearray(stride)
    p = 0
    sampled = set()
    changed = 0
    total = 0
    bg = None
    for y in range(h):
        ft = raw[p]; p += 1
        row = bytearray(raw[p:p+stride]); p += stride
        if ft == 1:
            for i in range(bpp, stride):
                row[i] = (row[i] + row[i-bpp]) & 255
        elif ft == 2:
            for i in range(stride):
                row[i] = (row[i] + prev[i]) & 255
        elif ft == 3:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                row[i] = (row[i] + ((a + prev[i]) >> 1)) & 255
        elif ft == 4:
            for i in range(stride):
                a = row[i-bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i-bpp] if i >= bpp else 0
                pp = a + b - c
                pa = abs(pp - a); pb = abs(pp - b); pc = abs(pp - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                row[i] = (row[i] + pr) & 255
        elif ft != 0:
            raise AssertionError(f"{path}: bad filter {ft}")
        if (y & 7) == 0:
            for x in range(0, w, 8):
                o = x * bpp
                col = (row[o] << 16) | (row[o+1] << 8) | row[o+2]
                sampled.add(col)
                if bg is None:
                    bg = col
                total += 1
                if col != bg:
                    changed += 1
        prev = row
    return w, h, len(sampled), (changed * 100) / total, hashlib.sha256(data).hexdigest()

digests = {}
for path in sys.argv[1:]:
    w, h, ncolors, pct, dg = decode_png(path)
    assert w == 1280 and h == 800, f"{path}: wrong dimensions {w}x{h}"
    assert ncolors >= 8, f"{path}: blank/low-variance image ({ncolors} sampled colors)"
    assert pct >= 2.0, f"{path}: low non-background variance ({pct:.1f}%)"
    digests[path] = dg
    print(f"  PASS: {path}: 1280x800, {ncolors} sampled colors, {pct:.1f}% non-bg")

# All 5 tabs + SemIR + light mode must actually differ
names = ["studio_preview_disas.png", "studio_preview_semir.png",
         "studio_preview_decompile.png",
         "studio_preview_cfg.png", "studio_preview_doctor.png",
         "studio_preview_light.png", "studio_preview_diff.png"]
base = None
for path in sys.argv[1:]:
    if path.endswith("/" + names[0]):
        base = digests[path]
seen = set()
for path in sys.argv[1:]:
    for n in names[1:]:
        if path.endswith("/" + n):
            assert digests[path] not in seen, f"duplicate render digest for {path}"
            seen.add(digests[path])
assert base is not None
assert base not in seen, "disas render identical to another tab/mode"
print("  PASS: all tabs and light/dark renders are distinct")
PY

echo "=== 5. Cross-Architecture aapcs64 Build + Optional QEMU Bit-Identical PPM Check ==="
"$SAP" build --opt safe --target aapcs64 "${studio_flags[@]}" -I "$MILOTIC_DIR/build/inc" \
    "$ROOT/tools/defogger/main.asm" -o "$TMP/defogger-studio-a64"
chmod +x "$TMP/defogger-studio-a64"
python3 - "$TMP/defogger-studio-a64" <<'PY'
import sys, struct
b = open(sys.argv[1], "rb").read()
assert b[:4] == b"\x7fELF", "aapcs64 output is not ELF"
e_machine = struct.unpack_from("<H", b, 18)[0]
assert e_machine == 183, f"expected EM_AARCH64 (183), got {e_machine}"
assert len(b) > 100000, f"aapcs64 binary too small: {len(b)}"
print(f"  PASS: aapcs64 ELF64 cross-build verified ({len(b)} bytes)")
PY

if command -v qemu-aarch64 >/dev/null 2>&1; then
    "$STUDIO" gui "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab cfg --func fn_sum --dark "${STUDIO_FONT_ARGS[@]+"${STUDIO_FONT_ARGS[@]}"}" --headless-ppm "$TMP/cfg_x64.ppm"
    qemu-aarch64 "$TMP/defogger-studio-a64" gui "$TMP/probe_v1" -g "$TMP/probe_v1.defogger" --tab cfg --func fn_sum --dark "${STUDIO_FONT_ARGS[@]+"${STUDIO_FONT_ARGS[@]}"}" --headless-ppm "$TMP/cfg_a64.ppm"
    cmp -s "$TMP/cfg_x64.ppm" "$TMP/cfg_a64.ppm" || { echo "FAIL: x86_64 vs aarch64 CFG PPM mismatch" >&2; exit 1; }
    echo "  PASS: qemu-aarch64 headless CFG render bit-identical to x86_64"
fi

echo "=== 6. CLI Robustness (--help, missing binary, strict validation) ==="
HELP_OUT="$("$STUDIO" gui --help 2>&1)"
printf '%s\n' "$HELP_OUT" | grep -q "Usage: defogger gui" || { echo "FAIL: --help missing usage" >&2; exit 1; }
if "$STUDIO" gui "/nonexistent/does_not_exist_bin" --headless-png "$TMP/nope.png" >/dev/null 2>&1; then
    echo "FAIL: missing binary should exit non-zero" >&2
    exit 1
fi
expect_cli_fail() {
    local err rc
    set +e
    err="$("$STUDIO" gui "$@" 2>&1 >/dev/null)"
    rc=$?
    set -e
    if [ "$rc" -ne 2 ]; then
        echo "FAIL: expected exit 2, got $rc for: $*" >&2
        exit 1
    fi
    if [ -z "$err" ]; then
        echo "FAIL: expected stderr diagnostic for: $*" >&2
        exit 1
    fi
}
expect_cli_fail "$SAP_BIN" --width 0 --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --height 100 --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --width 20000 --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --tab bogus --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --arch bogus --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --unknown-flag --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --headless-png
expect_cli_fail "$SAP_BIN" --headless-png -
expect_cli_fail "$SAP_BIN" --headless-ppm -
expect_cli_fail "$SAP_BIN" --headless-png ""
expect_cli_fail "$SAP_BIN" -a - --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --notes "" --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --fonts - --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --trace - --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --trace "" --headless-png "$TMP/bad.png"
expect_cli_fail "$SAP_BIN" --trace
echo "  PASS: CLI help, error exit codes, strict flag/path validation verified"

echo "[PASS] M4+M5 Defogger Studio: build, UIML/CSS, 5 tabs dark+light, probe+sidecar, diff, trace overlay (hot/cold CFG + dyn edges), timings (<300ms), PNG gate, aapcs64 cross-build"
