#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
if [[ "$SAP" != /* ]]; then SAP="$ROOT/$SAP"; fi
TMP="$ROOT/.m8-modules-test-$$"
mkdir -p "$TMP/dir_a" "$TMP/dir_b"
trap 'rm -rf "$TMP"' EXIT

# 1. Duplicate basenames across directories (lexical alias vs uniquified module name)
cat > "$TMP/dir_a/util.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function val(): u64
		return 11
	end
end
EOF

cat > "$TMP/dir_b/util.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function val(): u64
		return 29
	end
end
EOF

# 2. Re-export aliases (`export from "..." { ... }`) for both `.asm` and `.hydro` targets
cat > "$TMP/leaf_const.asm" <<'EOF'
LEAF_MAGIC = 0x5A3C
EOF

cat > "$TMP/leaf_fn.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function leaf_add(a: u64, b: u64): u64
		return a + b
	end
end
EOF

cat > "$TMP/facade.hydro" <<'EOF'
module_version 1, 0, 0
export from "./leaf_const.asm" { LEAF_MAGIC }
export from "./leaf_fn.hydro" { leaf_add }
region text
	export function facade_tag(): u64
		return 7
	end
end
EOF

# 3. Implicit jump-table rodata (no explicit `region rodata`, no string literals)
cat > "$TMP/jtab.hydro" <<'EOF'
module_version 1, 0, 0
region text
	export function dispatch(k: u64): u64
		match k
			when 0 then return 100
			when 1 then return 107
			when 2 then return 119
			when 3 then return 131
			when 4 then return 149
			when 5 then return 163
			when 6 then return 179
			when 7 then return 191
			when 8 then return 211
			else return 999
		end
	end
end
EOF

# 4. Region alignment preservation + AArch64 text alignment
cat > "$TMP/aligned.hydro" <<'EOF'
module_version 1, 0, 0
region aligned_data, align = 16
	export const PAD_TAG: u64 = 42
	asm [=[
		aligned_sym: qword 0x123456789ABCDEF0
	]=]
end
region text
	export function aligned_fn(): u64
		return 3
	end
end
EOF

# 5. Caller A: omits `emit jtab.rodata`, tests all module/re-export/alias/alignment/tls/webp features
cat > "$TMP/caller_no_rodata.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/net/tls.hydro" as tls
import "std/image/webp.hydro" as webp
import "./dir_a/util.hydro" as ua
import "./dir_b/util.hydro" as ub
import "./facade.hydro" as fac
import "./leaf_fn.hydro" as leaf
import "./jtab.hydro" as jtab
import "./aligned.hydro" as aln

assert tls.REC_BUF_CAP == 16640
assert fac.LEAF_MAGIC == 0x5A3C

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

align 4
main:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let acc @ abi.s0, tmp @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			invoke ua.val
			acc = r0
			invoke ub.val
			acc += r0
			if acc ~= 40 then
				r0 = 1
				goto .done
			end

			a0 = 15
			a1 = 27
			invoke fac.leaf_add
			if r0 ~= 42 then
				r0 = 2
				goto .done
			end

			invoke fac.facade_tag
			if r0 ~= 7 then
				r0 = 3
				goto .done
			end

			a0 = 6
			invoke jtab.dispatch
			if r0 ~= 179 then
				r0 = 4
				goto .done
			end

			a0 = 99
			invoke jtab.dispatch
			if r0 ~= 999 then
				r0 = 5
				goto .done
			end

			invoke aln.aligned_fn
			if r0 ~= 3 then
				r0 = 6
				goto .done
			end

			addr @tmp, aln.aligned_sym
			tmp &= 15
			if tmp ~= 0 then
				r0 = 7
				goto .done
			end

			r0 = 0
		.done:
		end
		ret
	end

// Odd byte before emitting Hydro text/aligned_data to exercise RG_ALIGN >= 4 (AArch64) and align = 16
odd_pad: byte 0x55
emit aln.text
emit ua.text
emit ub.text
emit fac.text
emit leaf.text
emit jtab.text
emit webp.text

odd_pad2: byte 0xAA
emit aln.aligned_data

align host.PAGE_SIZE
text_end:
emit host.footer
region bss, nobits
mem_end:
end
emit bss
EOF

# 6. Caller B: explicitly emits BOTH `jtab.text` AND `jtab.rodata` (must not error as already emitted)
cat > "$TMP/caller_with_rodata.asm" <<'EOF'
import "std/host_exe.asm" as host
import "./jtab.hydro" as jtab

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

contract main
	inputs abi.arg0, abi.arg1, abi.arg2
	outputs abi.ret0
	clobbers abi.volatile, flags
	stack_net 0
end

align 4
main:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		frame save abi.lr, align 16
			a0 = 8
			invoke jtab.dispatch
			if r0 ~= 211 then
				r0 = 1
				goto .done
			end
			r0 = 0
		.done:
		end
		ret
	end

emit jtab.text
emit jtab.rodata

align host.PAGE_SIZE
text_end:
emit host.footer
region bss, nobits
mem_end:
end
emit bss
EOF

# 7. Direct shader lowering: vector splat/ctor, nested struct field, sample2d, clamp, ddx/ddy, math aliases
cat > "$TMP/shader_vec.hydro" <<'EOF'
module_version 1, 0, 0

struct Inner
	scale: f32
	bias:  f32
end

struct Params
	inner: Inner
	tint:  f32x4
end

struct FragIn
	uv: f32x2
end

struct FragOut
	color: f32x4
end

export shader compute permutation, local=(1, 1, 1)
	buffer readonly incoming: [f32x4] @ 0
	buffer writeonly outgoing: [f32x4] @ 1
	local gid: u32 = global_id.x
	local lanes: f32x4 = incoming[gid]
	lanes = f32x4(lanes.y, lanes.x, lanes.w, lanes.z)
	outgoing[gid] = lanes
end

export shader fragment tint_fs
	uniform params: Params @ 0
	texture tex0: texture2d @ 0
	mrt 0, rgba
	input v: FragIn @ varyings
	output color: f32x4 @ mrt0

	local uv: f32x2 = v.uv
	local s: f32x4 = sample2d(tex0, uv)
	local dx: f32 = ddx(uv.x)
	local dy: f32 = ddy(uv.y)
	local k: f32 = clamp(abs(dx) + sqrt(abs(dy) + 1.0) + floor(params.inner.scale) + fract(params.inner.bias), 0.0, 1.0)
	local gain: f32x4 = f32x4(saturate(k))
	local t: f32x4 = params.tint
	color = f32x4(s.x * gain.x + t.x, s.y * gain.y + t.y, s.z * gain.z + t.z, 1.0)
end
EOF

cat > "$TMP/shader_emit.asm" <<'EOF'
import "./shader_vec.hydro" as sh
sh_rdna_start:
emit sh.tint_fs as amd_rdna3
sh_rdna_end:
assert (sh_rdna_end - sh_rdna_start) > 0
sh_spv_start:
emit sh.tint_fs as spirv10
sh_spv_end:
assert (sh_spv_end - sh_spv_start) > 0
EOF

for target in sysv_x64 aapcs64; do
	if [ "$target" = aapcs64 ] && [ "$(uname -m)" != aarch64 ] && ! command -v qemu-aarch64 >/dev/null; then continue; fi

	"$SAP" build --no-cache --target "$target" "$TMP/caller_no_rodata.asm" -o "$TMP/caller_no_rodata-$target"
	chmod +x "$TMP/caller_no_rodata-$target"
	if [ "$target" = aapcs64 ] && [ "$(uname -m)" != aarch64 ]; then
		qemu-aarch64 "$TMP/caller_no_rodata-$target"
	else
		"$TMP/caller_no_rodata-$target"
	fi

	"$SAP" build --no-cache --target "$target" "$TMP/caller_with_rodata.asm" -o "$TMP/caller_with_rodata-$target"
	chmod +x "$TMP/caller_with_rodata-$target"
	if [ "$target" = aapcs64 ] && [ "$(uname -m)" != aarch64 ]; then
		qemu-aarch64 "$TMP/caller_with_rodata-$target"
	else
		"$TMP/caller_with_rodata-$target"
	fi
done

"$SAP" build --no-cache --target sysv_x64 "$TMP/shader_emit.asm" -o "$TMP/shader_emit.bin"

printf 'import "%s/shader_vec.hydro" as sh\nemit sh.permutation as shader_ir\n' "$TMP" | "$SAP" build --no-cache -t sysv_x64 - -o "$TMP/lanes.ir"
python3 - "$TMP/lanes.ir" <<'PY'
import struct, sys
from pathlib import Path

# Execute the word operations for invocation 2, with distinct values in each lane.
registers = {}
source = list(range(12))
writes = {}
for op, dst, x, y, imm in struct.iter_unpack('<BBBBI', Path(sys.argv[1]).read_bytes()):
    if op == 0:
        break
    if op == 1:
        registers[dst] = imm
    elif op == 3:
        assert x == 6
        registers[dst] = 2
    elif op == 6:
        registers[dst] = registers[x] * registers[y]
    elif op == 12:
        registers[dst] = registers[x] + imm
    elif op == 15:
        assert dst == 1
        writes[registers[x]] = registers[y]
    elif op == 16:
        assert x == 0
        registers[dst] = source[registers[y] // 4]
    elif op == 17:
        registers[dst] = registers[x]
    else:
        raise AssertionError(op)
assert writes == {32: 9, 36: 8, 40: 11, 44: 10}, writes
PY

echo 'PASS: M8 module aliases, re-exports, region-local jump tables, region align, direct shader, and tls.REC_BUF_CAP'
