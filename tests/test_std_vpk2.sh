#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

source "$SCRIPT_DIR/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_std_vpk2.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 0-Byte Import, Layer 1 Freestanding, and Pin-Safe Contract Gate ==="

cat > "$TMP/import_only.asm" <<'EOF'
import "std/vex/vpk2.hydro" as vpk2
EOF

for target in aapcs64 sysv_x64; do
    "$SAPPHIRE" build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz="$(wc -c < "$TMP/imp_${target}.bin")"
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: importing std/vex/vpk2.hydro emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "  PASS: 0-byte import on aapcs64 and sysv_x64"

if grep -nE '(os/linux|abi/linux|sys_trap|syscall|\bsvc\b|^\s*pin\b|region\s+(data|bss))' std/vex/vpk2.hydro; then
    echo "FAIL: std/vex/vpk2.hydro violates Layer 1 freestanding boundary"
    exit 1
fi
if grep -nE '(import "std/os/|import "std/io\.asm"|sys_trap|syscall)' std/vex/vpk2.hydro; then
    echo "FAIL: std/vex/vpk2.hydro violates Layer 1 freestanding boundary"
    exit 1
fi
if grep -n 'user/vex' std/vex/vpk2.hydro std/vex/vpk2.hydro tools/svg_to_vex.py; then
    echo "FAIL: stale user/vex path found"
    exit 1
fi
if ! grep -qE '^[[:space:]]*module_version 1, 0, 0$' std/vex/vpk2.hydro; then
    echo "FAIL: std/vex/vpk2.hydro missing top-level module_version"
    exit 1
fi
if ! grep -qE '^[[:space:]]*module_version 1, 0, 0$' std/vex/vpk2.hydro; then
    echo "FAIL: std/vex/vpk2.hydro missing top-level module_version"
    exit 1
fi
echo "  PASS: Layer 1 freestanding boundary + module_version + no stale paths"

set +e
CHECK_OUT="$("$SAPPHIRE" check --target sysv_x64,aapcs64 --no-simd --check-unemitted --std-pin --pin-safe --failures-only --contracts --fmt std/vex/vpk2.hydro 2>&1)"
CHECK_RC=$?
set -e
if [ "$CHECK_RC" -ne 0 ]; then
    printf '%s\n' "$CHECK_OUT"
    echo "FAIL: sapphire check on std/vex/vpk2.hydro failed (exit $CHECK_RC)"
    exit 1
fi
printf '%s\n' "$CHECK_OUT"
CLEAN_SUMMARIES="$(printf '%s\n' "$CHECK_OUT" | grep -cE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$' || true)"
if [ "$CLEAN_SUMMARIES" -ne 2 ]; then
    echo "FAIL: expected 2 clean check summaries (sysv_x64 + aapcs64), got $CLEAN_SUMMARIES"
    exit 1
fi
echo "  PASS: contracts proven on sysv_x64 + aapcs64 (0 violated, 0 unproven, 0 findings)"

echo "=== 2. SVG -> VEX Converter Smoke Test & VEX v1 Validation ==="

python3 tools/svg_to_vex.py --help >/dev/null 2>&1

cat > "$TMP/icon-svg.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32">
  <defs>
    <linearGradient id="lg" x1="0%" y1="0%" x2="100%" y2="100%">
      <stop offset="0%" stop-color="#FF2020"/>
      <stop offset="100%" stop-color="#2020FF"/>
    </linearGradient>
  </defs>
  <rect x="1" y="1" width="18" height="18" fill="url(#lg)"/>
  <circle cx="21" cy="21" r="8" fill="#00C853"/>
  <path d="M 4 28 L 12 14 L 20 28 Z" fill="#FFFFFF" stroke="#000000" stroke-width="1"/>
</svg>
EOF

python3 tools/svg_to_vex.py "$TMP/icon-svg.svg" -o "$TMP/icon-svg.vex" > "$TMP/svg_conv.log"
cat "$TMP/svg_conv.log"
python3 tools/svg_to_vex.py --validate "$TMP/icon-svg.vex" | tee "$TMP/vex_validate.log"

if ! grep -q '^vex 1$' "$TMP/icon-svg.vex"; then
    echo "FAIL: converted SVG missing 'vex 1' header"
    exit 1
fi
for tok in '^linear ' 'rect ' 'circle '; do
    if ! grep -qE "$tok" "$TMP/icon-svg.vex"; then
        echo "FAIL: converted SVG missing expected construct: $tok"
        exit 1
    fi
done
if ! grep -qE 'path|move ' "$TMP/icon-svg.vex"; then
    echo "FAIL: converted SVG missing path output"
    exit 1
fi
if ! grep -q '\[VEX1 OK\]' "$TMP/vex_validate.log"; then
    echo "FAIL: VEX v1 validator did not accept converted SVG"
    exit 1
fi
echo "  PASS: SVG (rect + circle + path + linear gradient) converted to valid VEX v1"

echo "=== 3. Dual-Arch Runtime Verification (pack/find/render/determinism/corruption) ==="

cat > "$TMP/icon-cursor.vex" <<'EOF'
vex 1
canvas 16 16
hotspot 2 2
loop infinite

frame 100
    fill #FF0000
    rect 1 1 14 14
end

frame 100
    fill #00FF00
    circle 8 8 6
end
EOF

cat > "$TMP/icon-sym.vex" <<'EOF'
vex 1
canvas 16 16
fill current
rect 2 2 12 12
EOF

python3 tools/svg_to_vex.py --validate "$TMP/icon-cursor.vex"
python3 tools/svg_to_vex.py --validate "$TMP/icon-sym.vex"

cat > "$TMP/aliases.toml" <<'EOF'
# VPK2 alias table for test pack
[symbolic]
"alias-sym" = "icon-sym"

[color]
alias-cursor = "icon-cursor"
"alias-svg" = "icon-svg"
EOF

echo "  Entries (canonical + aliases):"
printf '    %s = %s\n' "icon-svg" "$(wc -c < "$TMP/icon-svg.vex") B"
printf '    %s = %s\n' "icon-cursor" "$(wc -c < "$TMP/icon-cursor.vex") B"
printf '    %s = %s\n' "icon-sym" "$(wc -c < "$TMP/icon-sym.vex") B"

python3 - "$TMP" <<'PYEOF'
import sys
from pathlib import Path

tmp = Path(sys.argv[1])

items = [
    ("fx_svg", tmp / "icon-svg.vex"),
    ("fx_cursor", tmp / "icon-cursor.vex"),
    ("fx_sym", tmp / "icon-sym.vex"),
    ("fx_alias", tmp / "aliases.toml"),
]

out = ["// Generated VPK2 fixture byte arrays", "region rodata, align=16"]
for label, path in items:
    data = path.read_bytes()
    out.append(f"{label}_start:")
    for i in range(0, len(data), 16):
        chunk = data[i:i + 16]
        out.append("\tbyte " + ", ".join(str(b) for b in chunk))
    out.append(f"{label}_end:")
out.append("end")
(tmp / "fx.asm").write_text("\n".join(out) + "\n")
PYEOF

cat > "$TMP/driver.asm" <<EOF
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as lsys
import "std/os/linux.asm" as linux
import "std/hash/crc32c.hydro" as crc32c
import "std/compress/deflate.hydro" as deflate
import "std/draw2d/blit.hydro" as blit
import "std/math/fixed.hydro" as math
import "std/draw2d/color.hydro" as color
import "std/draw2d/blur.hydro" as blur
import "std/enc/codec.hydro" as codec
import "std/image/png.hydro" as png
import "std/vex/vex.hydro" as vec
import "std/vex/vpk2.hydro" as vpk2
import "$TMP/fx.asm" as fx

org 0x400000
ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

align 16
emit vpk2.text
align 16
emit vec.text
align 16
emit crc32c.text
align 16
emit deflate.text
align 16
emit blit.text
align 16
emit math.text
align 16
emit color.text
align 16
emit blur.text
align 16
emit codec.text
align 16
emit png.text
align 16
emit linux.text
align 16
emit vpk2.rodata
emit vec.rodata
emit crc32c.rodata
emit deflate.rodata
emit math.rodata
emit color.rodata
emit codec.rodata
align 16
emit fx.rodata
align 16

// ---- Helpers ----

align 16
fail_exit:
	do
		tail_invoke linux.exit
	end

// append_u32(p: arg0, v: arg1) -> new_p: ret0
align 16
append_u32:
	do
		let p @ abi.arg0, v @ abi.arg1
		let r0 @ abi.ret0
		mem32[p] = v:32
		r0 := p
		r0 += 4
		ret
	end

// append_bytes(p: arg0, src: arg1, n: arg2) -> new_p: ret0
align 16
append_bytes:
	do
		let p @ abi.arg0, src @ abi.arg1, n @ abi.arg2
		let r0 @ abi.ret0
		let t0 @ abi.t0
		while n ~= 0 do
			t0 = mem8[src]
			mem8[p] = t0
			p += 1
			src += 1
			n -= 1
		end
		r0 := p
		ret
	end

// append_section(p: arg0, buf: arg1, len: arg2) -> new_p: ret0 (writes u32 len + bytes)
align 16
append_section:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let cur @ abi.s0, bk @ abi.s1, ln @ abi.s2
			cur = a0
			bk = a1
			ln = a2
			a0 = cur
			a1 = ln
			invoke append_u32
			cur := r0
			a0 = cur
			a1 = bk
			a2 = ln
			invoke append_bytes
		end
		ret
	end

// fix_crc(buf: arg0, len: arg1)
align 16
fix_crc:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, align 16
			let bk @ abi.s0, ln @ abi.s1
			bk = a0
			ln = a1
			a0 = bk
			a1 = ln
			invoke vpk2.compute_vpk2_crc32c
			mem32[bk + 28] = r0:32
		end
		ret
	end

// verify_expect(buf: arg0, len: arg1, expected: arg2) -> 0 match else 1
align 16
verify_expect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			let bk @ abi.s0, ln @ abi.s1, ex @ abi.s2
			bk = a0
			ln = a1
			ex = a2
			a0 = bk
			a1 = ln
			addr @a2, scratch_buf
			movi @a3, 2097152
			addr @a4, statsV
			invoke vpk2.verify_vpk2
			if r0 == ex then
				r0 = 0
			else
				r0 = 1
			end
		end
		ret
	end

// lookup_expect(box: arg0, len: arg1, name: arg2, name_len: arg3, expected: arg4) -> 0 match else 1
align 16
lookup_expect:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let bk @ abi.s0, ln @ abi.s1, np @ abi.s2, nl @ abi.s3, ex @ abi.s4
			bk = a0
			ln = a1
			np = a2
			nl = a3
			ex = a4
			a0 = bk
			a1 = ln
			a2 = np
			a3 = nl
			addr @a4, tmp_entry
			invoke vec.pack_find
			if r0 == ex then
				r0 = 0
			else
				r0 = 1
			end
		end
		ret
	end

// check_one_lookup(box: arg0, len: arg1, desc: arg2, entry_out: arg3) -> 0 ok else error
align 16
check_one_lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let bk @ abi.s0, ln @ abi.s1, desc @ abi.s2, ent @ abi.s3, res @ abi.s4
			bk = a0
			ln = a1
			desc = a2
			ent = a3
			res = 0
			a0 = bk
			a1 = ln
			a2 = mem64[desc + 0]
			a3 = mem64[desc + 8]
			a4 = ent
			invoke vec.pack_find
			if r0 ~= vec.ERR_OK then
				res = 101
				goto .done
			end
			t0 = mem8[ent + 16]
			if t0 ~= 1 then
				res = 102
				goto .done
			end
			t0 = mem8[ent + 17]
			t1 = mem64[desc + 16]
			if t0 ~= t1 then
				res = 103
				goto .done
			end
			t0 = mem16[ent + 18]
			t1 = mem64[desc + 40]
			if t0 ~= t1 then
				res = 104
				goto .done
			end
			t0 = mem32[ent + 12]
			t1 = mem64[desc + 32]
			if t0 ~= t1 then
				res = 105
				goto .done
			end
			t0 = mem32[ent + 8]
			t1 = mem64[desc + 32]
			if t0 ~= t1 then
				res = 106
				goto .done
			end
			a0 = mem64[ent + 0]
			a1 = mem32[ent + 12]
			a2 = mem64[desc + 24]
			a3 = mem64[desc + 32]
			invoke vpk2.bytes_eq
			if r0 == 0 then
				res = 107
				goto .done
			end
		.done:
			r0 = res
		end
		ret
	end

// render_one(entry: arg0, tint_argb: arg1, pixels: arg2, meta: arg3) -> 0 ok else nonzero
align 16
render_one:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let a4 @ abi.arg4
		let r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			let ent @ abi.s0, tint @ abi.s1, pix @ abi.s2, meta @ abi.s3, cnt @ abi.s4
			ent = a0
			tint = a1
			pix = a2
			meta = a3

			a0 = pix
			movi @a1, 1024
			invoke vpk2.zero_bytes

			addr @t0, rend_surf
			mem64[t0 + 0] = pix
			t1 = 16
			mem32[t0 + 8] = t1:32
			mem32[t0 + 12] = t1:32
			mem32[t0 + 16] = t1:32
			t1 = 0
			mem32[t0 + 20] = t1:32
			mem32[t0 + 24] = t1:32
			mem32[t0 + 28] = t1:32
			t1 = 16
			mem32[t0 + 32] = t1:32
			mem32[t0 + 36] = t1:32

			addr @t0, rend_spec
			t1 = mem64[ent + 0]
			mem64[t0 + 0] = t1
			t1 = mem32[ent + 12]
			mem64[t0 + 8] = t1
			addr @t1, scratch_buf
			mem64[t0 + 16] = t1
			movi @t1, 2097152
			mem64[t0 + 24] = t1
			t1 = 0
			mem32[t0 + 32] = t1:32
			mem32[t0 + 36] = t1:32
			t1 = 16
			mem32[t0 + 40] = t1:32
			mem32[t0 + 44] = t1:32
			mem32[t0 + 48] = tint:32
			t1 = 0
			mem32[t0 + 52] = t1:32
			mem64[t0 + 56] = t1

			addr @a0, rend_surf
			addr @a1, rend_spec
			invoke vec.render
			if r0 ~= 0 then
				goto .fail
			end

			cnt = 0
			t0 = 0
		.ploop:
			t1 = mem32[pix + t0]
			if t1 ~= 0 then
				cnt += 1
			end
			t0 += 4
			if t0 <u 1024 then
				goto .ploop
			end
			if cnt == 0 then
				goto .fail
			end

			a0 = pix
			movi @a1, 1024
			invoke crc32c.hash
			mem32[meta + 0] = r0:32
			mem32[meta + 4] = cnt:32
			t0 = mem32[pix + 544]
			mem32[meta + 8] = t0:32
			t1 = mem32[pix + 0]
			mem32[meta + 12] = t1:32
			t0 = 16
			mem32[meta + 16] = t0:32
			mem32[meta + 20] = t0:32
			r0 = 0
			goto .done
		.fail:
			r0 = 201
		.done:
		end
		ret
	end

// ---- Static Data ----

align 4
name_svg:        byte "icon-svg"
name_svg_end:
name_cursor:     byte "icon-cursor"
name_cursor_end:
name_sym:        byte "icon-sym"
name_sym_end:
name_alias_svg:  byte "alias-svg"
name_alias_svg_end:
name_alias_cursor: byte "alias-cursor"
name_alias_cursor_end:
name_alias_sym:  byte "alias-sym"
name_alias_sym_end:
name_missing:    byte "no-such-icon"
name_missing_end:

align 8
lookup_desc:
	qword name_svg, name_svg_end - name_svg, vpk2.FLAG_COLOR, fx.fx_svg_start, fx.fx_svg_end - fx.fx_svg_start, 32
	qword name_cursor, name_cursor_end - name_cursor, vpk2.FLAG_COLOR, fx.fx_cursor_start, fx.fx_cursor_end - fx.fx_cursor_start, 16
	qword name_sym, name_sym_end - name_sym, vpk2.FLAG_SYMBOLIC, fx.fx_sym_start, fx.fx_sym_end - fx.fx_sym_start, 16
	qword name_alias_svg, name_alias_svg_end - name_alias_svg, vpk2.FLAG_COLOR, fx.fx_svg_start, fx.fx_svg_end - fx.fx_svg_start, 32
	qword name_alias_cursor, name_alias_cursor_end - name_alias_cursor, vpk2.FLAG_COLOR, fx.fx_cursor_start, fx.fx_cursor_end - fx.fx_cursor_start, 16
	qword name_alias_sym, name_alias_sym_end - name_alias_sym, vpk2.FLAG_SYMBOLIC, fx.fx_sym_start, fx.fx_sym_end - fx.fx_sym_start, 16

align 16
_start:
if_arch x86
	and rsp, -16
end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let u0 @ abi.s0, u1 @ abi.s1, u2 @ abi.s2, u3 @ abi.s3, u4 @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			// ---- Build IconInput[3] ----
			addr @u0, items
			addr @t0, name_svg
			mem64[u0 + 0] = t0
			addr @t1, name_svg_end
			t1 -= t0
			mem32[u0 + 8] = t1:32
			movi @t1, vpk2.FLAG_COLOR
			mem8[u0 + 12] = t1
			addr @t0, fx.fx_svg_start
			mem64[u0 + 16] = t0
			addr @t1, fx.fx_svg_end
			t1 -= t0
			mem32[u0 + 24] = t1:32

			u0 += 32
			addr @t0, name_cursor
			mem64[u0 + 0] = t0
			addr @t1, name_cursor_end
			t1 -= t0
			mem32[u0 + 8] = t1:32
			movi @t1, vpk2.FLAG_COLOR
			mem8[u0 + 12] = t1
			addr @t0, fx.fx_cursor_start
			mem64[u0 + 16] = t0
			addr @t1, fx.fx_cursor_end
			t1 -= t0
			mem32[u0 + 24] = t1:32

			u0 += 32
			addr @t0, name_sym
			mem64[u0 + 0] = t0
			addr @t1, name_sym_end
			t1 -= t0
			mem32[u0 + 8] = t1:32
			movi @t1, vpk2.FLAG_SYMBOLIC
			mem8[u0 + 12] = t1
			addr @t0, fx.fx_sym_start
			mem64[u0 + 16] = t0
			addr @t1, fx.fx_sym_end
			t1 -= t0
			mem32[u0 + 24] = t1:32

			// ---- Fill PackParams template (COMPRESS_NONE) ----
			addr @u0, params
			addr @t0, items
			mem64[u0 + 0] = t0
			t1 = 3
			mem32[u0 + 8] = t1:32
			movi @t1, vpk2.COMPRESS_NONE
			mem32[u0 + 12] = t1:32
			addr @t0, fx.fx_alias_start
			mem64[u0 + 16] = t0
			addr @t1, fx.fx_alias_end
			t1 -= t0
			mem64[u0 + 24] = t1
			t1 = 0
			mem64[u0 + 32] = t1
			mem32[u0 + 40] = t1:32
			mem32[u0 + 44] = t1:32
			addr @t0, packA_buf
			mem64[u0 + 48] = t0
			movi @t1, 65536
			mem64[u0 + 56] = t1
			addr @t0, packA_len
			mem64[u0 + 64] = t0
			addr @t0, scratch_buf
			mem64[u0 + 72] = t0
			movi @t1, 2097152
			mem64[u0 + 80] = t1
			addr @t0, statsA
			mem64[u0 + 88] = t0

			// ---- Pack A ----
			addr @a0, params
			invoke vpk2.pack_vpk2
			if r0 ~= 0 then
				a0 = 10
				invoke fail_exit
			end
			addr @t0, packA_len
			u2 = mem64[t0]
			if u2 <u 32 then
				a0 = 11
				invoke fail_exit
			end

			// ---- Verify A ----
			addr @a0, packA_buf
			a1 = u2
			addr @a2, scratch_buf
			movi @a3, 2097152
			addr @a4, statsV
			invoke vpk2.verify_vpk2
			if r0 ~= 0 then
				a0 = 12
				invoke fail_exit
			end

			// ---- Check Vpk2Stats (pack A) ----
			addr @u0, statsA
			t0 = mem32[u0 + 0]  // entry_count
			if t0 ~= 6 then
				a0 = 13
				invoke fail_exit
			end
			t0 = mem32[u0 + 4]  // unique_payloads
			if t0 ~= 3 then
				a0 = 14
				invoke fail_exit
			end
			t0 = mem32[u0 + 8]  // alias_count
			if t0 ~= 3 then
				a0 = 15
				invoke fail_exit
			end
			t0 = mem32[u0 + 12] // dedup_hits
			if t0 ~= 3 then
				a0 = 16
				invoke fail_exit
			end
			t0 = mem32[u0 + 16] // symbolic_count
			if t0 ~= 2 then
				a0 = 17
				invoke fail_exit
			end
			t0 = mem32[u0 + 20] // color_count
			if t0 ~= 4 then
				a0 = 18
				invoke fail_exit
			end
			t0 = mem32[u0 + 24] // compressed_count
			if t0 ~= 0 then
				a0 = 19
				invoke fail_exit
			end
			t0 = mem64[u0 + 40] // pack_bytes
			t1 = u2
			if t0 ~= t1 then
				a0 = 20
				invoke fail_exit
			end
			t0 = mem32[u0 + 28] // stats crc32c
			addr @u1, statsV
			t1 = mem32[u1 + 28]
			if t0 ~= t1 then
				a0 = 21
				invoke fail_exit
			end
			addr @t1, packA_buf
			t0 = mem32[t1 + 28] // header stored crc
			t1 = mem32[u0 + 28]
			if t0 ~= t1 then
				a0 = 22
				invoke fail_exit
			end
			addr @a0, packA_buf
			a1 = u2
			invoke vpk2.compute_vpk2_crc32c
			t0 = mem32[u0 + 28]
			if r0 ~= t0 then
				a0 = 23
				invoke fail_exit
			end
			// verify stats from verify_vpk2
			addr @u1, statsV
			t0 = mem32[u1 + 0]
			t1 = mem32[u0 + 0]
			if t0 ~= t1 then
				a0 = 24
				invoke fail_exit
			end
			t0 = mem64[u1 + 40]
			t1 = mem64[u0 + 40]
			if t0 ~= t1 then
				a0 = 25
				invoke fail_exit
			end

			// ---- Pack B (determinism) ----
			addr @u0, params
			addr @t0, packB_buf
			mem64[u0 + 48] = t0
			addr @t0, packB_len
			mem64[u0 + 64] = t0
			addr @t0, statsB
			mem64[u0 + 88] = t0
			addr @a0, params
			invoke vpk2.pack_vpk2
			if r0 ~= 0 then
				a0 = 30
				invoke fail_exit
			end
			addr @t0, packB_len
			u3 = mem64[t0]
			if u2 ~= u3 then
				a0 = 31
				invoke fail_exit
			end
			addr @a0, packA_buf
			a1 = u2
			addr @a2, packB_buf
			a3 = u3
			invoke vpk2.bytes_eq
			if r0 == 0 then
				a0 = 32
				invoke fail_exit
			end

			// ---- Pack C (deflate threshold 0) ----
			addr @u0, params
			t1 = 0
			mem32[u0 + 12] = t1:32
			addr @t0, packC_buf
			mem64[u0 + 48] = t0
			addr @t0, packC_len
			mem64[u0 + 64] = t0
			addr @t0, statsC
			mem64[u0 + 88] = t0
			addr @a0, params
			invoke vpk2.pack_vpk2
			if r0 ~= 0 then
				a0 = 33
				invoke fail_exit
			end
			addr @t0, packC_len
			u4 = mem64[t0]
			addr @a0, packC_buf
			a1 = u4
			addr @a2, scratch_buf
			movi @a3, 2097152
			addr @a4, statsV
			invoke vpk2.verify_vpk2
			if r0 ~= 0 then
				a0 = 34
				invoke fail_exit
			end
			addr @u0, statsC
			t0 = mem32[u0 + 0]
			if t0 ~= 6 then
				a0 = 35
				invoke fail_exit
			end

			// ---- Lookup all 6 entries (icons + aliases) and assert payloads ----
			u3 = 0
			.lookup_loop:
			addr @a0, packA_buf
			a1 = u2
			addr @a2, lookup_desc
			t0 = u3
			movi @t1, 48
			t0 *= t1
			a2 += t0
			addr @a3, entries_buf
			movi @t1, 24
			t0 = u3
			t0 *= t1
			a3 += t0
			invoke check_one_lookup
			if r0 ~= 0 then
				a0 = 40
				a0 += r0
				invoke fail_exit
			end
			u3 += 1
			if u3 <u 6 then
				goto .lookup_loop
			end

			// Missing name rejected cleanly
			addr @a0, packA_buf
			a1 = u2
			addr @a2, name_missing
			a3 = 12
			movi @a4, vec.ERR_NOT_FOUND
			invoke lookup_expect
			if r0 ~= 0 then
				a0 = 50
				invoke fail_exit
			end

			// ---- Render unpacked icons from archive entries via vec.render ----
			// entry index 0 = icon-svg, 1 = icon-cursor, 2 = icon-sym
			addr @a0, entries_buf
			a1 = 0
			addr @a2, render_px
			addr @a3, render_meta
			invoke render_one
			if r0 ~= 0 then
				a0 = 60
				invoke fail_exit
			end

			addr @a0, entries_buf
			a0 += 24
			a1 = 0
			addr @a2, render_px
			a2 += 1024
			addr @a3, render_meta
			a3 += 24
			invoke render_one
			if r0 ~= 0 then
				a0 = 61
				invoke fail_exit
			end

			addr @a0, entries_buf
			a0 += 48
			movi @a1, 0xFF00AAFF
			addr @a2, render_px
			a2 += 2048
			addr @a3, render_meta
			a3 += 48
			invoke render_one
			if r0 ~= 0 then
				a0 = 62
				invoke fail_exit
			end

			// ---- Negative corruption checks ----
			// 1) Header magic flip -> verify ERR_BAD_MAGIC, pack_find ERR_SYNTAX
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @t1, corrupt_buf
			t0 = mem8[t1 + 0]
			t0 ^= 1
			mem8[t1 + 0] = t0
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_BAD_MAGIC
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 70
				invoke fail_exit
			end
			addr @a0, corrupt_buf
			a1 = u2
			addr @a2, name_svg
			a3 = 8
			movi @a4, vec.ERR_SYNTAX
			invoke lookup_expect
			if r0 ~= 0 then
				a0 = 71
				invoke fail_exit
			end

			// 2) Header CRC32C field flip -> verify ERR_BAD_CRC
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @t1, corrupt_buf
			t0 = mem8[t1 + 28]
			t0 ^= 1
			mem8[t1 + 28] = t0
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_BAD_CRC
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 72
				invoke fail_exit
			end

			// 2b) Payload byte flip without CRC patch -> verify ERR_BAD_CRC
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @t1, corrupt_buf
			t0 = mem32[t1 + 20] // payloads_off
			t0 += 100 // inside payload area (pack is > 100 B)
			t1 += t0
			t0 = mem8[t1]
			t0 ^= 1
			mem8[t1] = t0
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_BAD_CRC
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 73
				invoke fail_exit
			end

			// 3) Entry count flip (6 -> 1) -> verify ERR_BAD_HEADER, pack_find NOT_FOUND
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @t1, corrupt_buf
			t0 = 1
			mem32[t1 + 8] = t0:32
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_BAD_HEADER
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 74
				invoke fail_exit
			end
			addr @a0, corrupt_buf
			a1 = u2
			addr @a2, name_svg
			a3 = 8
			movi @a4, vec.ERR_NOT_FOUND
			invoke lookup_expect
			if r0 ~= 0 then
				a0 = 75
				invoke fail_exit
			end

			// 4) Bad payload offset in entry 0 (with valid CRC) -> verify ERR_BAD_ENTRY, pack_find ERR_SYNTAX
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @t1, corrupt_buf
			movi @t0, 0x7FFFFFF0
			mem32[t1 + 40] = t0:32 // entry 0 payload_off (+32+8)
			addr @a0, corrupt_buf
			a1 = u2
			invoke fix_crc
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_BAD_ENTRY
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 76
				invoke fail_exit
			end
			addr @a0, corrupt_buf
			a1 = u2
			addr @a2, name_alias_cursor
			a3 = 12
			movi @a4, vec.ERR_SYNTAX
			invoke lookup_expect
			if r0 ~= 0 then
				a0 = 77
				invoke fail_exit
			end

			// 5) Unsorted entries (swap entries 0 and 1) + valid CRC -> verify ERR_UNSORTED, pack_find NOT_FOUND
			addr @a0, corrupt_buf
			addr @a1, packA_buf
			a2 = u2
			invoke vpk2.copy_bytes
			addr @a0, tmp_entry
			addr @a1, corrupt_buf
			a1 += 32
			a2 = 24
			invoke vpk2.copy_bytes
			addr @a0, corrupt_buf
			a0 += 32
			addr @a1, corrupt_buf
			a1 += 56
			a2 = 24
			invoke vpk2.copy_bytes
			addr @a0, corrupt_buf
			a0 += 56
			addr @a1, tmp_entry
			a2 = 24
			invoke vpk2.copy_bytes
			addr @a0, corrupt_buf
			a1 = u2
			invoke fix_crc
			addr @a0, corrupt_buf
			a1 = u2
			movi @a2, vpk2.ERR_UNSORTED
			invoke verify_expect
			if r0 ~= 0 then
				a0 = 78
				invoke fail_exit
			end
			addr @a0, corrupt_buf
			a1 = u2
			addr @a2, name_alias_svg
			a3 = 9
			movi @a4, vec.ERR_NOT_FOUND
			invoke lookup_expect
			if r0 ~= 0 then
				a0 = 79
				invoke fail_exit
			end

			// 6) Truncated archive rejected
			addr @a0, packA_buf
			a1 = 16
			addr @a2, scratch_buf
			movi @a3, 2097152
			addr @a4, statsV
			invoke vpk2.verify_vpk2
			movi @t0, vpk2.ERR_TRUNCATED
			if r0 ~= t0 then
				a0 = 80
				invoke fail_exit
			end

			// ---- Sanitize looked-up payload pointers to archive-relative offsets ----
			u1 = 0
		.sanitize_entries:
			addr @u0, entries_buf
			t0 = u1
			movi @t1, 24
			t0 *= t1
			u0 += t0
			addr @t0, packA_buf
			t1 = mem64[u0]
			t1 -= t0
			mem64[u0] = t1
			u1 += 1
			if u1 <u 6 then
				goto .sanitize_entries
			end

			// ---- Emit framed binary result blob to stdout ----
			addr @u0, out_blob
			a0 = u0
			movi @a1, 0x54504B56 // "VKPT"
			invoke append_u32
			u0 := r0

			a0 = u0
			addr @a1, packA_buf
			addr @t0, packA_len
			t0 = mem64[t0]
			a2 = t0
			invoke append_section
			u0 := r0

			a0 = u0
			addr @a1, packB_buf
			addr @t0, packB_len
			t0 = mem64[t0]
			a2 = t0
			invoke append_section
			u0 := r0

			a0 = u0
			addr @a1, packC_buf
			addr @t0, packC_len
			t0 = mem64[t0]
			a2 = t0
			invoke append_section
			u0 := r0

			a0 = u0
			a1 = 3
			invoke append_u32
			u0 := r0

			u3 = 0
			.emit_renders:
			a0 = u0
			addr @a1, render_meta
			t0 = u3
			movi @t1, 24
			t0 *= t1
			a1 += t0
			a2 = 24
			invoke append_bytes
			u0 := r0

			a0 = u0
			addr @a1, render_px
			t0 = u3
			t0 <<= 10
			a1 += t0
			a2 = 1024
			invoke append_bytes
			u0 := r0
			u3 += 1
			if u3 <u 3 then
				goto .emit_renders
			end

			a0 = u0
			addr @a1, statsA
			a2 = 64
			invoke append_bytes
			u0 := r0

			a0 = u0
			addr @a1, statsC
			a2 = 64
			invoke append_bytes
			u0 := r0

			a0 = u0
			addr @a1, entries_buf
			a2 = 144
			invoke append_bytes
			u0 := r0

			// write(1, out_blob, u0 - out_blob)
			a0 = 1
			addr @a1, out_blob
			a2 := u0
			addr @t0, out_blob
			a2 -= t0
			invoke linux.write_all

			a0 = 0
			invoke linux.exit
		end
	end

align 4096
text_end:

rw_start:
	qword 0
file_end:

region bss, nobits, align=16
items:       reserve u8[96]
params:      reserve u8[96]
statsA:      reserve u8[64]
statsB:      reserve u8[64]
statsC:      reserve u8[64]
statsV:      reserve u8[64]
tmp_entry:   reserve u8[32]
entries_buf: reserve u8[192]
render_px:   reserve u8[3072]
render_meta: reserve u8[96]
rend_surf:   reserve u8[64]
rend_spec:   reserve u8[96]
packA_len:   reserve u8[8]
packB_len:   reserve u8[8]
packC_len:   reserve u8[8]
packA_buf:   reserve u8[65536]
packB_buf:   reserve u8[65536]
packC_buf:   reserve u8[65536]
corrupt_buf: reserve u8[65536]
scratch_buf: reserve u8[2097152]
out_blob:    reserve u8[262144]
end
emit bss
mem_end:
EOF

build_and_run() {
    local target="$1"
    local bin="$TMP/driver_${target}"
    "$SAPPHIRE" build --target "$target" "$TMP/driver.asm" -o "$bin"
    chmod +x "$bin"
}

build_and_run sysv_x64
if [ "$X64_CAN_RUN" -eq 1 ]; then
    if run_x64 "$TMP/driver_sysv_x64" > "$TMP/out_sysv_x64.bin"; then
        echo "  PASS: sysv_x64 runtime (pack/verify/find/render/determinism/corruption)"
    else
        rc=$?
        echo "FAIL: sysv_x64 runtime exited $rc"
        exit 1
    fi
else
    echo "  SKIP: sysv_x64 runtime unavailable"
fi

build_and_run aapcs64
if [ "$A64_CAN_RUN" -eq 1 ]; then
    if run_a64 "$TMP/driver_aapcs64" > "$TMP/out_aapcs64.bin"; then
        echo "  PASS: aapcs64 runtime (pack/verify/find/render/determinism/corruption)"
    else
        rc=$?
        echo "FAIL: aapcs64 runtime exited $rc"
        exit 1
    fi
else
    echo "  SKIP: aapcs64 runtime unavailable"
fi

if [ -f "$TMP/out_sysv_x64.bin" ] && [ -f "$TMP/out_aapcs64.bin" ]; then
    if ! cmp -s "$TMP/out_sysv_x64.bin" "$TMP/out_aapcs64.bin"; then
        echo "FAIL: sysv_x64 and aapcs64 produced different VPK2 archives/rendered pixels"
        exit 1
    fi
    echo "  PASS: sysv_x64 and aapcs64 outputs are byte-for-byte identical"
fi

verify_output() {
    local out_file="$1"
    local src_vex="$2"
    local cursor_vex="$3"
    local sym_vex="$4"
    python3 - "$out_file" "$src_vex" "$cursor_vex" "$sym_vex" <<'PYEOF'
import struct
import sys
import zlib

out_path, src_vex, cursor_vex, sym_vex = sys.argv[1:5]
blob = open(out_path, "rb").read()
pos = 0

def take(n):
    global pos
    assert pos + n <= len(blob), f"truncated blob at {pos}, need {n}"
    b = blob[pos:pos + n]
    pos += n
    return b

def take_u32():
    return struct.unpack("<I", take(4))[0]

def crc32c(data: bytes) -> int:
    crc = 0xFFFFFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0x82F63B78 if (crc & 1) else 0)
    return crc ^ 0xFFFFFFFF

assert take_u32() == 0x54504B56, "bad output blob magic"

def take_section():
    n = take_u32()
    return take(n)

pack_a = take_section()
pack_b = take_section()
pack_c = take_section()

assert pack_a == pack_b, "pack twice is not byte-for-byte deterministic"

fixtures = {
    "icon-svg": open(src_vex, "rb").read(),
    "icon-cursor": open(cursor_vex, "rb").read(),
    "icon-sym": open(sym_vex, "rb").read(),
}
alias_target = {
    "alias-svg": "icon-svg",
    "alias-cursor": "icon-cursor",
    "alias-sym": "icon-sym",
}
expected_flags = {
    "icon-svg": 2, "icon-cursor": 2, "icon-sym": 1,
    "alias-svg": 2, "alias-cursor": 2, "alias-sym": 1,
}
expected_nominal = {
    "icon-svg": 32, "icon-cursor": 16, "icon-sym": 16,
    "alias-svg": 32, "alias-cursor": 16, "alias-sym": 16,
}
expected_names = sorted(list(fixtures.keys()) + list(alias_target.keys()))

def parse_pack(data: bytes, allow_deflate: bool):
    assert len(data) == struct.unpack_from("<I", data, 24)[0], "total_bytes mismatch"
    magic, ver, flags, count, str_off, str_len, pay_off, total, stored_crc = struct.unpack_from("<IHHIIIIII", data, 0)
    assert magic == 0x324B5056, "bad VPK2 magic"
    assert ver == 1 and flags == 0, "bad VPK2 version/flags"
    assert total == len(data), "pack total != length"
    assert count == 6, f"expected 6 entries, got {count}"
    assert str_off == 32 + count * 24, "strings_off mismatch"
    assert pay_off % 4 == 0, "payloads_off not 4-byte aligned"
    assert str_off + str_len <= pay_off <= total, "section ordering invalid"
    zeroed = bytearray(data)
    zeroed[28:32] = b"\x00\x00\x00\x00"
    assert crc32c(bytes(zeroed)) == stored_crc, "header CRC32C mismatch"
    names = []
    entries = []
    for i in range(count):
        ent = data[32 + i * 24:32 + (i + 1) * 24]
        name_off, name_len, kind, eflags, p_off, p_len, raw_len, nominal, reserved = struct.unpack("<IHBBIIIHH", ent)
        assert reserved == 0, "entry reserved != 0"
        assert p_off % 4 == 0, "entry payload_off not aligned"
        assert name_off + name_len < str_len, "name out of bounds"
        name = data[str_off + name_off:str_off + name_off + name_len].decode("ascii")
        assert data[str_off + name_off + name_len] == 0, "missing NUL"
        assert eflags == expected_flags[name], f"flags mismatch for {name}"
        assert nominal == expected_nominal[name], f"nominal mismatch for {name}"
        assert kind in (1, 3) and (allow_deflate or kind == 1), f"bad kind {kind} for {name}"
        pstart = pay_off + p_off
        pend = pstart + p_len
        assert pay_off <= pstart <= pend <= total, "payload out of bounds"
        payload = data[pstart:pend]
        target = alias_target.get(name, name)
        if kind == 1:
            assert p_len == raw_len, "raw entry length mismatch"
            raw = payload
        else:
            assert p_len < len(fixtures[target]) or raw_len > 0
            raw = zlib.decompress(payload, -15)
            assert len(raw) == raw_len, "inflated length mismatch"
        assert raw == fixtures[target], f"payload mismatch for {name}"
        names.append(name)
        entries.append((name, kind, eflags, raw_len))
    assert names == sorted(names) and len(set(names)) == 6, "names not strictly sorted"
    assert names == expected_names, f"unexpected names {names}"
    return count, stored_crc, entries

cnt_a, crc_a, entries_a = parse_pack(pack_a, False)
cnt_c, crc_c, entries_c = parse_pack(pack_c, True)

render_count = take_u32()
assert render_count == 3, f"expected 3 rendered icons, got {render_count}"
renders = []
for i in range(3):
    crc, nonzero, center_px, corner_px, width, height = struct.unpack("<6I", take(24))
    pixels = take(width * height * 4)
    u32s = struct.unpack(f"<{width * height}I", pixels)
    actual_nonzero = sum(1 for p in u32s if p != 0)
    assert width == 16 and height == 16, "unexpected render dimensions"
    assert nonzero == actual_nonzero and nonzero > 0, "nonzero pixel count mismatch/zero"
    assert crc32c(pixels) == crc, "rendered pixel CRC32C mismatch"
    assert u32s[8 * width + 8] == center_px, "center pixel mismatch"
    assert u32s[0] == corner_px, "corner pixel mismatch"
    renders.append({"crc": crc, "nonzero": nonzero, "center": center_px, "corner": corner_px, "u32s": u32s})

stats_a = take(64)
stats_c = take(64)
entries_out = take(144)
assert pos == len(blob), f"trailing bytes in output blob: {len(blob) - pos}"

(entry_count, unique_payloads, alias_count, dedup_hits, symbolic_count, color_count,
 compressed_count, stats_crc, unique_raw_bytes, pack_bytes, diag_line, diag_col,
 failed_index, reserved) = struct.unpack("<8I2Q4I", stats_a)
assert entry_count == 6 and unique_payloads == 3 and alias_count == 3 and dedup_hits == 3
assert symbolic_count == 2 and color_count == 4 and compressed_count == 0
assert stats_crc == crc_a and pack_bytes == len(pack_a)
assert unique_raw_bytes == sum(len(v) for v in fixtures.values())
assert diag_line == 0 and diag_col == 0 and failed_index == 0 and reserved == 0

(c_entries, c_unique, c_alias, c_dedup, c_sym, c_col, c_comp, c_crc, c_raw, c_bytes,
 c_dl, c_dc, c_fi, c_res) = struct.unpack("<8I2Q4I", stats_c)
assert c_entries == 6 and c_unique == 3 and c_alias == 3 and c_dedup == 3
assert c_sym == 2 and c_col == 4 and c_crc == crc_c and c_bytes == len(pack_c)

lookup_order = [
    ("icon-svg", 2, 32, fixtures["icon-svg"]),
    ("icon-cursor", 2, 16, fixtures["icon-cursor"]),
    ("icon-sym", 1, 16, fixtures["icon-sym"]),
    ("alias-svg", 2, 32, fixtures["icon-svg"]),
    ("alias-cursor", 2, 16, fixtures["icon-cursor"]),
    ("alias-sym", 1, 16, fixtures["icon-sym"]),
]
pack_a_start = None
for idx, (name, flags, nominal, raw) in enumerate(lookup_order):
    payload_off, payload_len, raw_len, kind, eflags, enom, pad = struct.unpack("<QIIBBHI", entries_out[idx * 24:(idx + 1) * 24])
    assert kind == 1 and eflags == flags and enom == nominal and pad == 0, f"lookup entry mismatch for {name}"
    assert payload_len == len(raw) and raw_len == len(raw), f"lookup length mismatch for {name}"
    assert payload_off <= len(pack_a) - len(raw), f"lookup payload offset out of bounds for {name}"
    assert pack_a[payload_off:payload_off + len(raw)] == raw, f"lookup payload bytes mismatch for {name}"

# Exact rendered pixel expectations
# icon-svg: rect starts at x=1,y=1 (scaled 0.5 -> 25% coverage at pixel 0); center is circle fill #00C853
svg = renders[0]
assert svg["nonzero"] == 180, f"svg nonzero pixel count: {svg['nonzero']}"
assert svg["corner"] == 0x40FF2020, f"svg corner expected 0x40FF2020, got 0x{svg['corner']:08X}"
assert svg["center"] == 0xFF00C853, f"svg center expected 0xFF00C853, got 0x{svg['center']:08X}"

# icon-cursor frame 0: opaque red #FF0000 rect over center, transparent corner
cur = renders[1]
assert cur["nonzero"] == 196, f"cursor nonzero pixel count: {cur['nonzero']}"
assert cur["corner"] == 0, f"cursor corner not transparent: 0x{cur['corner']:08X}"
assert cur["center"] == 0xFFFF0000, f"cursor center expected 0xFFFF0000, got 0x{cur['center']:08X}"

# icon-sym with tint_argb 0xFF00AAFF: opaque tinted rect over center, transparent corner
sym = renders[2]
assert sym["nonzero"] == 144, f"sym nonzero pixel count: {sym['nonzero']}"
assert sym["corner"] == 0, f"sym corner not transparent: 0x{sym['corner']:08X}"
assert sym["center"] == 0xFF00AAFF, f"sym center expected 0xFF00AAFF, got 0x{sym['center']:08X}"

print(
    f"    VPK2 pack={len(pack_a)}B crc=0x{crc_a:08X} entries={cnt_a} "
    f"compressed={c_comp}/{cnt_c} (packC={len(pack_c)}B) "
    f"renders=[svg 0x{svg['center']:08X} n={svg['nonzero']}, "
    f"cursor 0x{cur['center']:08X} n={cur['nonzero']}, "
    f"sym 0x{sym['center']:08X} n={sym['nonzero']}]"
)
PYEOF
}

if [ -f "$TMP/out_sysv_x64.bin" ]; then
    echo "  Verifying sysv_x64 output..."
    verify_output "$TMP/out_sysv_x64.bin" "$TMP/icon-svg.vex" "$TMP/icon-cursor.vex" "$TMP/icon-sym.vex"
fi
if [ -f "$TMP/out_aapcs64.bin" ]; then
    echo "  Verifying aapcs64 output..."
    verify_output "$TMP/out_aapcs64.bin" "$TMP/icon-svg.vex" "$TMP/icon-cursor.vex" "$TMP/icon-sym.vex"
fi

echo "ALL std/vex/vpk2 TESTS PASSED!"
