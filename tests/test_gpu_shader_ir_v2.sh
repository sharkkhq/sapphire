#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
KY="${SAPPHIRE:-$ROOT/sapphire}"
HOST_ARCH="$(uname -m)"

TMP="$(mktemp -d /tmp/opencode/test_gpu_shir_v2.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Multi-Target Contract Verification for std/gpu/{shader_ir,amd/rdna,adreno/ir3,spirv}.asm ==="
cat > "$TMP/chk_gpu.asm" <<'EOF'
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/amd/rdna.hydro" as rdna
import "std/gpu/adreno/ir3.hydro" as ir3
import "std/gpu/spirv.hydro" as spv
org 0x400000
emit shir.text
emit rdna.text
emit ir3.text
emit spv.text
EOF
OUT=$("$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/chk_gpu.asm" 2>&1)
if printf '%s\n' "$OUT" | grep -qE '^\[(VIOLATED|UNPROVEN)'; then
    printf '%s\n' "$OUT"
    echo "FAIL: contract violation or unproven"
    exit 1
fi
OK_CNT=$(printf '%s\n' "$OUT" | grep -c '0 violated, 0 unproven, 0 findings' || true)
if [ "$OK_CNT" -ne 2 ]; then
    printf '%s\n' "$OUT"
    echo "FAIL: expected 0 violated, 0 unproven, 0 findings on BOTH sysv_x64 and aapcs64"
    exit 1
fi
echo "PASS: std/gpu/{shader_ir,amd/rdna,adreno/ir3,spirv} -> 100% PROVEN, 0 findings on sysv_x64 & aapcs64."

echo "=== 2. Compile All 4 New ShaderIr Features Across All 4 GPU Targets (aarch64 == x86) ==="
cat > "$TMP/shaders_v2.asm" <<'EOF'
// 1. Visibility-buffer FS: R32U single MRT + fragment prim_id + VS export_prim_id
shader vertex vis_vs
    export_prim_id
    v4 = in_pos.x
    v5 = in_pos.y
    v6 = in_pos.z
    v7 = in_pos.w
    v8 = in_col.x
    v9 = in_col.y
    v10 = in_col.z
    v11 = in_col.w
    end_shader
end

shader fragment vis_fs
    mrt 0, r32u
    let pid @ v16
    let tag @ v17
    pid = prim_id
    tag = 0x80000000
    v0 = pid | tag
    end_shader
end

// 2. Deferred G-buffer FS: mixed 4-MRT (MRT0=r32u, MRT1=rgba, MRT2=rgba32f, MRT3=r32u) + prim_id
shader fragment gbuf_fs
    mrt 0, r32u
    mrt 1, rgba
    mrt 2, rgba32f
    mrt 3, r32u
    v16 = bary(0)
    v17 = bary_last(1)
    v18 = prim_id
    v0  = v18
    v4  = v16
    v5  = v17
    v6  = 0.5
    v7  = 1.0
    v8  = v16
    v9  = v17
    v10 = 2.0
    v11 = 3.0
    v12 = v18 + 1
    end_shader
end

// 3. Compute-stage sample2d (slot 2) + buffer + uniform + wg_id + f16 (tests no ID_T_FVEC2 dup & no SGPR clash!)
shader compute cs_sample, local=(8, 8, 1)
    buffer dst @ 0
    buffer aux @ 1
    uniform scale @ 0
    texture env @ 2
    let gx @ v0
    let gy @ v1
    let wx @ v2
    let u  @ v4
    let v  @ v5
    let sc @ v6
    let off @ v7
    gx = global_id.x
    gy = global_id.y
    wx = wg_id.x
    sc = scale
    u = u32_to_f32(gx)
    v = u32_to_f32(gy)
    (v8, v9, v10, v11) = sample2d(env, u, v)
    v8 = fmul(v8, sc)
    v12 = f16_lo(wx)
    v8 = fadd(v8, v12)
    off = gx << 2
    store32 dst[off], v8
    end_shader
end

// 4. Storage-buffer atomic_cas32 + atomic_add_f32 (path-tracer radiance accumulation + CAS)
shader compute cs_atomics, local=(64, 1, 1)
    buffer rad @ 0
    buffer lock @ 1
    let idx @ v0
    let off @ v1
    let exp @ v2
    let des @ v3
    let old @ v4
    let val @ v5
    idx = global_id.x
    off = idx << 2
    exp = 0
    des = 1
    old = atomic_cas32 lock[off], exp, des
    val = 0.25
    // Intentionally alias dst == val to test RDNA2 CAS loop & SPIR-V aliasing safety!
    val = atomic_add_f32 rad[off], val
    store32 rad[off], old
    end_shader
end
EOF

for sh in vis_vs vis_fs gbuf_fs cs_sample cs_atomics; do
    for tgt in amd_rdna2 amd_rdna3 adreno_a7xx spirv10 shader_ir; do
        cat > "$TMP/emit_${sh}_${tgt}.asm" <<EOF
import "$TMP/shaders_v2.asm" as m
emit m.${sh} as ${tgt}
EOF
        "$KY" build --target sysv_x64 "$TMP/emit_${sh}_${tgt}.asm" -o "$TMP/${sh}_${tgt}_x64.bin"
        "$KY" build --target aapcs64  "$TMP/emit_${sh}_${tgt}.asm" -o "$TMP/${sh}_${tgt}_a64.bin"
        cmp "$TMP/${sh}_${tgt}_x64.bin" "$TMP/${sh}_${tgt}_a64.bin"
        test "$(wc -c < "$TMP/${sh}_${tgt}_x64.bin")" -gt 0
    done
done
echo "PASS: All 5 shaders lowered cleanly across all 5 targets (x64 == a64 byte-identical)."

# RDNA2-only operations: classic and V2 load dependencies and in-place updates.
cat > "$TMP/dots.asm" <<'EOF'
shader compute dots, local=(1,1,1)
	buffer input @ 0
	v39 = load32 input[v0]
	v0 = dot4_i8(v1, v2, v39)
	v39 = dot4_u8(v1, v2, v39)
	end_shader
end
shader compute dots_bda, local=(1,1,1)
	v3 = load32_bda v6, v7, 0
	v0 = dot4_i8(v1, v2, v3)
	v3 = dot4_u8(v1, v2, v3)
	end_shader
end
shader compute waves, local=(17,1,1)
	buffer input @ 0
	v39 = load32 input[v0]
	v38 = subgroup_ballot(v39)
	v38 = subgroup_broadcast_first(v38)
	end_shader
end
shader compute waves_bda, local=(17,1,1)
	v3 = load32_bda v6, v7, 0
	v3 = subgroup_broadcast_first(v3)
	v0 = subgroup_ballot(v3)
	end_shader
end
shader compute counts, local=(17,1,1)
	buffer input @ 0
	v39 = load32 input[v0]
	v38 = subgroup_count(v39)
	v39 = subgroup_exclusive_count(v39)
	end_shader
end
shader compute counts_bda, local=(17,1,1)
	v3 = load32_bda v6, v7, 0
	v0 = subgroup_exclusive_count(v3)
	v3 = subgroup_count(v3)
	end_shader
end
shader compute shuffle, local=(17,1,1)
	buffer input @ 0
	v39 = load32 input[v0]
	v39 = subgroup_shuffle(v39, v0)
	v0 = v39 + v0
	end_shader
end
shader compute shuffle_bda, local=(17,1,1)
	v3 = load32_bda v6, v7, 0
	v3 = subgroup_shuffle(v6, v3)
	v0 = v3 + v6
	end_shader
end
EOF
# In ShaderIr opcode order, 99..122.
reductions=(subgroup_add subgroup_inclusive_add subgroup_exclusive_add
            subgroup_fadd subgroup_inclusive_fadd subgroup_exclusive_fadd
            subgroup_umin subgroup_inclusive_umin subgroup_exclusive_umin
            subgroup_umax subgroup_inclusive_umax subgroup_exclusive_umax
            subgroup_smin subgroup_inclusive_smin subgroup_exclusive_smin
            subgroup_smax subgroup_inclusive_smax subgroup_exclusive_smax
            subgroup_fmin subgroup_inclusive_fmin subgroup_exclusive_fmin
            subgroup_fmax subgroup_inclusive_fmax subgroup_exclusive_fmax)
reduction_shaders=()
for op in "${reductions[@]}"; do
    reduction_shaders+=("${op}_classic" "${op}_bda")
    cat >> "$TMP/dots.asm" <<EOF
shader compute ${op}_classic, local=(17,1,1)
	buffer input @ 0
	v39 = load32 input[v0]
	v39 = $op(v39)
	end_shader
end
shader compute ${op}_bda, local=(17,1,1)
	v3 = load32_bda v6, v7, 0
	v0 = $op(v3)
	end_shader
end
EOF
done
# Dense scans must fit without borrowing the prologue/alignment allowance.
for input in 'global_id.x' 'load32_bda v6, v7, 0'; do
    for op in subgroup_exclusive_smin subgroup_exclusive_fmin; do
        {
            printf 'shader compute chain, local=(32,1,1)\n\tv0 = %s\n' "$input"
            for _ in {1..64}; do printf '\tv0 = %s(v0)\n' "$op"; done
            printf '\tend_shader\nend\nemit chain as amd_rdna2\n'
        } | "$KY" build - -o "$TMP/chain.bin"
    done
done
for op in subgroup_ballot subgroup_broadcast_first subgroup_shuffle subgroup_count subgroup_exclusive_count "${reductions[@]}"; do
    args=v1
    if [[ $op == subgroup_shuffle ]]; then args='v1, v2'; fi
    for stage in vertex fragment 'compute bad, local=(1,1,1)'; do
        target=shader_ir
        diagnostic='invalid statement inside'
        if [[ $stage == compute* ]]; then
            target=amd_rdna3
            diagnostic='require amd_rdna2'
        else
            stage="$stage bad"
        fi
        if printf 'shader %s\n v0 = %s(%s)\n end_shader\nend\nemit bad as %s\n' "$stage" "$op" "$args" "$target" | "$KY" build - -o "$TMP/bad.bin" 2>"$TMP/wave.err"; then
            echo "FAIL: $stage accepted $op for $target"
            exit 1
        fi
        grep -q "$diagnostic" "$TMP/wave.err"
    done
done
for sh in dots dots_bda waves waves_bda shuffle shuffle_bda counts counts_bda "${reduction_shaders[@]}"; do
    for tgt in shader_ir amd_rdna2 amd_rdna3 spirv10 cpu_x64_avx2; do
        printf 'import "%s/dots.asm" as m\nemit m.%s as %s\n' "$TMP" "$sh" "$tgt" > "$TMP/dots_emit.asm"
        if [[ $tgt != shader_ir && $tgt != amd_rdna2 ]]; then
            if "$KY" build "$TMP/dots_emit.asm" -o "$TMP/bad.bin" > "$TMP/dot.err" 2>&1; then
                echo "FAIL: $tgt accepted $sh"
                exit 1
            fi
            grep -q 'require amd_rdna2' "$TMP/dot.err"
            continue
        fi
        for host in sysv_x64 aapcs64; do
            "$KY" build -t "$host" "$TMP/dots_emit.asm" -o "$TMP/${sh}_${tgt}_$host.bin"
        done
        cmp "$TMP/${sh}_${tgt}_sysv_x64.bin" "$TMP/${sh}_${tgt}_aapcs64.bin"
    done
done
python3 - "$TMP" "${reductions[@]}" <<'PYEOF'
from pathlib import Path
import struct, sys
root = Path(sys.argv[1])
ir = (root / 'waves_shader_ir_sysv_x64.bin').read_bytes()
assert list(struct.iter_unpack('<4BI', ir))[1:3] == [(94, 38, 39, 0, 0), (95, 38, 38, 0, 0)]
ir = (root / 'shuffle_shader_ir_sysv_x64.bin').read_bytes()
assert struct.unpack_from('<4BI', ir, 8) == (96, 39, 39, 0, 0)
for name, ops, compare, first, second in (
    ('counts', [(97, 38, 39, 0, 0), (98, 39, 39, 0, 0)], 0x7d8a5680, 0xd764002a, 0xd765002b),
    ('counts_bda', [(98, 0, 3, 0, 0), (97, 3, 3, 0, 0)], 0x7d8a0880, 0xd7650005, 0xd7640004),
):
    ir = (root / f'{name}_shader_ir_sysv_x64.bin').read_bytes()
    assert list(struct.iter_unpack('<4BI', ir))[1:3] == ops, name
    code = (root / f'{name}_amd_rdna2_sysv_x64.bin').read_bytes()
    # gfx1030: cmp_ne_u32(0, predicate) then bcnt/mbcnt_lo(VCC_LO, 0).
    assert struct.pack('<6I', compare, first, 0x0201006a, compare, second, 0x0201006a) in code, name
for opcode, op in enumerate(sys.argv[2:], 99):
    for suffix, dst, src in (('classic', 39, 39), ('bda', 0, 3)):
        name = f'{op}_{suffix}'
        ir = (root / f'{name}_shader_ir_sysv_x64.bin').read_bytes()
        assert struct.unpack_from('<4BI', ir, 8) == (opcode, dst, src, 0, 0), name
        code = (root / f'{name}_amd_rdna2_sysv_x64.bin').read_bytes()
        words = [w for w, in struct.iter_unpack('<I', code)]
        # gfx1030: integer extrema use unsigned max; float extrema use native min/max.
        kind = op.rsplit('_', 1)[1]
        dpp = {'add': 0x4a0000fa, 'fadd': 0x060000fa, 'umin': 0x280000fa, 'umax': 0x280000fa,
               'smin': 0x280000fa, 'smax': 0x280000fa, 'fmin': 0x1e0000fa, 'fmax': 0x200000fa}[kind]
        identity = {'fmin': 0x7f800000, 'fmax': 0xff800000}.get(kind)
        bias = {'smin': 0x7fffffff, 'smax': 0x80000000}.get(kind)
        pairs = list(zip(words, words[1:]))
        shifts = [(i, (hi >> 8) & 0x1ff) for i, (lo, hi) in enumerate(pairs)
                  if lo & 0xfe0001ff == dpp]
        assert [ctrl for _, ctrl in shifts] == [0x111, 0x112, 0x114, 0x118], name
        start = shifts[0][0]
        reg = words[start+1] & 255
        source, dest = (43, 43) if suffix == 'classic' else (4, 5)
        inactive = 0x80
        if identity is not None:
            # Fold singleton NaNs before widening EXEC, then mask inactive lanes with infinity.
            fold = 0x1e00006a if kind == 'fmin' else 0x2000006a
            assert words[start-6:start-2] == [0xbeea03ff, identity, fold | reg << 17 | source << 9, 0xbe933dc1], name
            source, inactive = reg, 0x6a
            for i, ctrl in shifts:
                assert pairs[i] == (dpp | reg << 17 | reg << 9, 0xff000000 | ctrl << 8 | reg), name
        elif kind == 'umin':
            assert words[start-4:start-2] == [0x7e006f00 | reg << 17 | source, 0xbe933dc1], name
            source = reg
        elif bias is not None:
            assert words[start-5:start-2] == [0x3a0000ff | reg << 17 | source << 9, bias, 0xbe933dc1], name
            source = reg
        assert pairs[start-2] == (0xd5010000 | reg, 0x004e0000 | source << 9 | inactive), name
        carry = shifts[-1][0] + 2
        assert pairs[carry] == (0xd760006a, 0x02011f00 | reg), name
        tail = carry + 2
        if kind == 'add':
            continue
        if op == f'subgroup_{kind}':
            assert words[tail:tail+3] == [0xbefe0313, 0xd7600013, 0x02013f00 | reg], name
            if kind == 'umin':
                assert pairs[tail+3] == (0x84ea136a, 0x7e006e6a | dest << 17), name
            elif bias is not None:
                assert pairs[tail+3] == (0xd5140000 | reg, 0x0200266a), name
                assert pairs[tail+5] == (0x3a0000ff | dest << 17 | reg << 9, bias), name
            else:
                combine = {'fadd': 0xd5030000, 'fmin': 0xd50f0000, 'fmax': 0xd5100000}.get(kind, 0xd5140000)
                assert pairs[tail+3] == (combine | dest, 0x0200266a), name
        else:
            if op.startswith('subgroup_exclusive_'):
                shift = 0xff011100 if identity is not None else 0xff091100
                assert pairs[tail] == (0x7e0002fa | reg << 17, shift | reg), name
                tail += 2
                if identity is not None:
                    # Seed lanes 0 and 16 before combining the upper row with lane 15.
                    assert words[tail:tail+4] == [0xbefe03ff, 0x10001, 0x7e0002ff | reg << 17, identity], name
                    tail += 4
            assert pairs[tail] == (0x877eff13, 0xffff0000), name
            combine = {'fadd': 0x0600006a, 'fmin': 0x1e00006a, 'fmax': 0x2000006a}.get(kind, 0x2800006a)
            assert words[tail+2] == combine | reg << 17 | reg << 9, name
            assert words[tail+3] == 0xbefe0313, name
            if bias is not None:
                assert pairs[tail+4] == (0x3a0000ff | dest << 17 | reg << 9, bias), name
            else:
                finish = 0x7e006f00 if kind == 'umin' else 0x7e000300
                assert words[tail+4] == finish | dest << 17 | reg, name
ir = (root / 'dots_shader_ir_sysv_x64.bin').read_bytes()
assert list(struct.iter_unpack('<4BI', ir))[1:3] == [(92, 0, 1, 2, 39), (93, 39, 1, 2, 39)]
code = (root / 'dots_amd_rdna2_sysv_x64.bin').read_bytes()
# gfx1030: s_waitcnt vmcnt(0), v_dot4_i32_i8 v4,v5,v6,v43, v_dot4_u32_u8 v43,v5,v6,v43
assert struct.unpack_from('<5I', code, 8) == (0xbf8c3f70, 0xcc164004, 0x1cae0d05, 0xcc17402b, 0x1cae0d05)
for name in ('dots', 'dots_bda'):
    code = (root / f'{name}_amd_rdna2_sysv_x64.bin').read_bytes()
    words = [w for w, in struct.iter_unpack('<I', code)]
    dots = [(w, words[i+1]) for i, w in enumerate(words) if w >> 16 in (0xcc16, 0xcc17)]
    assert len(dots) == 2
    # Execute the emitted VOP3P operand fields against signed extrema and wraparound.
    for x, y, acc, expected in [(0x80808080, 0x01010101, 1, (0xfffffe01, 513)),
                                (0xffffffff, 0xffffffff, 0xffffffff, (3, 260099)),
                                (0x04030201, 0x08070605, 10, (80, 80))]:
        regs = {5: x, 6: y, 43: acc} if name == 'dots' else {6: x, 7: y, 4: acc}
        results = []
        for lo, hi in dots:
            a, b, c = (regs[(hi >> shift) & 255] for shift in (0, 9, 18))
            fmt = '<4b' if lo >> 16 == 0xcc16 else '<4B'
            lanes = lambda v: struct.unpack(fmt, v.to_bytes(4, 'little'))
            regs[lo & 255] = (c + sum(i*j for i, j in zip(lanes(a), lanes(b)))) & 0xffffffff
            results.append(regs[lo & 255])
        assert tuple(results) == expected, (name, results)
PYEOF

echo "=== Classic RDNA2 tuple texture operations (offline) ==="
python3 - "$KY" "$TMP" <<'PYEOF'
from pathlib import Path
import struct, subprocess, sys

compiler, root = sys.argv[1:]
output = Path(root) / 'tuple.bin'
fragment = 'fragment tex_test'
compute = 'compute tex_test, local=(1,1,1)'

def build(call, target, stage=fragment, diagnostic=None, dst='v45,v46,v47,v48'):
    source = f'''env = 2
shader {stage}
    texture env @ 15
    ({dst}) = {call}
    end_shader
end
emit tex_test as {target}
'''
    result = subprocess.run([compiler, 'build', '-', '-o', output], input=source,
                            text=True, capture_output=True)
    if diagnostic:
        assert result.returncode > 0 and diagnostic in result.stderr, (source, result.stderr)
        return
    assert result.returncode == 0, (source, result.stderr)
    return output.read_bytes()

# gfx1030: slot 15 uses descriptor offsets 15*48 and 15*48+32. The last
# tuple register v48 crosses a scratch boundary; MIMG writes v49:v52.
comparisons = {'sample2d_c': 126, 'sample2d_c_lz': 127, 'gather2d_c': 128, 'gather2d_c_lz': 129}
operations = {'sample2d': 46, 'sample2d_lz': 125, 'gather2d': 123, 'gather2d_lz': 124}
for op, opcode in {**operations, **comparisons}.items():
    gather = op.startswith('gather')
    compare = op in comparisons
    for component in range(4 if gather and not compare else 1):
        args = 'env,v6,v4'
        if compare:
            args += ',v37'
        elif gather:
            args += f',{component}'
        call = f'{op}({args})'
        ir = build(call, 'shader_ir')
        imm = 15 | ((37 << 8) if compare else (component << 4))
        assert struct.unpack_from('<4BI', ir) == (opcode, 45, 6, 4, imm), call
        for stage in (fragment, compute):
            code = build(call, 'amd_rdna2', stage)
            lz = stage == compute or op.endswith('_lz')
            address = (0x7e78030a, 0x7e7a0308)
            if compare:
                # v37,v6,v4 map to hardware v41,v10,v8, copied to v60:v62.
                address = (0x7e780329, 0x7e7a030a, 0x7e7c0308)
                if gather:
                    image = 0xf13c0108 if lz else 0xf1200108
                else:
                    image = 0xf0bc0f08 if lz else 0xf0a00f08
            elif gather:
                image = (0xf11c0008 if lz else 0xf1000008) | (0x100 << component)
            else:
                image = 0xf09c0f08 if lz else 0xf0800f08
            if stage == fragment:
                resource, sampler, operands = 0xf40c0200, 0xf4080400, 0x0082313c
            else:
                resource, sampler, operands = 0xf40c0e03, 0xf4081003, 0x020e313c
            expected = struct.pack(f'<{7 + len(address)}I', resource, 0xfa0002d0, sampler,
                                   0xfa0002f0, 0xbf8cc07f, *address, image, operands)
            assert expected in code, (stage, call, code.hex())
    if op != 'sample2d':
        for target in ('amd_rdna3', 'spirv10', 'adreno_a7xx', 'cpu_x64_avx2'):
            build(call, target, diagnostic='amd_rdna2')

# The reference alone selects the scratch tier and must wait for a pending load.
code = build('sample2d_c(env,v6,v4,v127)', 'amd_rdna2')
assert struct.pack('<3I', 0x7f080383, 0x7f0a030a, 0x7f0c0308) in code
for ref in (48, 49):
    code = build(f'sample2d(env,v6,v4)\n    (v0,v1,v2,v3) = gather2d_c(env,v6,v4,v{ref})', 'amd_rdna2')
    first = code.index(struct.pack('<I', 0xf0800f08))
    second = code.index(struct.pack('<I', 0xf1200108))
    assert (struct.pack('<I', 0xbf8c3f70) in code[first:second]) == (ref == 48)

# A tuple starting at v10 writes v12/v13, so the VS must also export PARAM1.
for call in ('sample2d(env,v6,v4)', 'gather2d(env,v6,v4,3)', 'sample2d_lz(env,v6,v4)',
             *(f'{op}(env,v6,v4,v37)' for op in comparisons)):
    code = build(call, 'amd_rdna2', 'vertex tex_test', dst='v10,v11,v12,v13')
    assert struct.pack('<2I', 0xf800021f, 0x13121110) in code, call

invalid = 'invalid statement inside'
for op in comparisons:
    for suffix in ('', ',0', ',env', ',v37,1'):
        build(f'{op}(env,v6,v4{suffix})', 'shader_ir', diagnostic=invalid)
    build(f'{op}(missing,v6,v4,v37)', 'shader_ir', diagnostic=invalid)
    build(f'{op}(env,v6,v4,v37)', 'shader_ir', diagnostic=invalid, dst='v8,v9,v11,v12')
for op in ('gather2d', 'gather2d_lz'):
    for suffix in ('', ',-1', ',4', ',v2', ',env', ',1,2'):
        build(f'{op}(env,v6,v4{suffix})', 'shader_ir', diagnostic=invalid)
for call in ('sample2d_lz(env,v6,v4,0)', 'sample2d_lz(env,v6)',
             'gather2d(missing,v6,v4,0)', 'gather2d_lz(env,0,v4,2)'):
    build(call, 'shader_ir', diagnostic=invalid)
build('sample2d_lz(env,v6,v4)', 'shader_ir', diagnostic=invalid, dst='v8,v9,v11,v12')
PYEOF

echo "=== 3. Khronos spirv-val --target-env vulkan1.0 & spirv-dis Structural Oracle ==="
if command -v spirv-val >/dev/null 2>&1; then
    for sh in vis_vs vis_fs gbuf_fs cs_sample cs_atomics; do
        spirv-val --target-env vulkan1.0 "$TMP/${sh}_spirv10_x64.bin"
    done
    # Verify exact SPIR-V semantics via spirv-dis
    spirv-dis "$TMP/vis_fs_spirv10_x64.bin" > "$TMP/vis_fs.spvasm"
    grep -q 'OpCapability Geometry' "$TMP/vis_fs.spvasm"
    grep -q 'BuiltIn PrimitiveId' "$TMP/vis_fs.spvasm"
    grep -q 'Decorate .* Flat' "$TMP/vis_fs.spvasm"
    grep -q 'OpTypePointer Output %uint' "$TMP/vis_fs.spvasm"

    spirv-dis "$TMP/gbuf_fs_spirv10_x64.bin" > "$TMP/gbuf_fs.spvasm"
    for loc in 0 1 2 3; do
        grep -q "Location ${loc}\$" "$TMP/gbuf_fs.spvasm"
    done

    spirv-dis "$TMP/cs_sample_spirv10_x64.bin" > "$TMP/cs_sample.spvasm"
    grep -q 'OpImageSampleExplicitLod' "$TMP/cs_sample.spvasm"
    grep -q 'Binding 6' "$TMP/cs_sample.spvasm"

    spirv-dis "$TMP/cs_atomics_spirv10_x64.bin" > "$TMP/cs_atomics.spvasm"
    grep -q 'OpAtomicCompareExchange' "$TMP/cs_atomics.spvasm"
    grep -q 'OpLoopMerge' "$TMP/cs_atomics.spvasm"
    echo "PASS: spirv-val --target-env vulkan1.0 & spirv-dis verified all 5 SPIR-V 1.0 modules!"
else
    echo "INFO: spirv-val not installed; skipping Khronos validator."
fi

echo "=== 4. LLVM llvm-mc RDNA2 (gfx1030) & RDNA3 (gfx1100) Disassembly Oracle ==="
if command -v llvm-mc >/dev/null 2>&1; then
    python3 - "$TMP" "${reductions[@]}" <<'PYEOF'
import os, re, subprocess, sys
tmp = sys.argv[1]

def disasm(cpu, path):
    data = open(path, "rb").read()
    assert len(data) > 0 and len(data) % 4 == 0
    hex_bytes = " ".join(f"0x{b:02x}" for b in data)
    p = subprocess.run(["llvm-mc", "-disassemble", "-arch=amdgcn", f"-mcpu={cpu}"],
                       input=hex_bytes + "\n", text=True, capture_output=True)
    assert p.returncode == 0, f"llvm-mc {cpu} failed on {path}:\n{p.stderr}"
    assert "warning:" not in p.stderr.lower() and "error:" not in p.stderr.lower(), f"llvm-mc diag on {path}:\n{p.stderr}"
    return p.stdout

# RDNA2 (gfx1030) checks
for suffix, src, dst in (('classic', 'v43', 'v43'), ('bda', 'v4', 'v5')):
    for op in sys.argv[2:]:
        kind = op.rsplit('_', 1)[1]
        combine = {'add': 'v_add_nc_u32', 'fadd': 'v_add_f32', 'umin': 'v_max_u32', 'umax': 'v_max_u32',
                   'smin': 'v_max_u32', 'smax': 'v_max_u32', 'fmin': 'v_min_f32', 'fmax': 'v_max_f32'}[kind]
        identity = {'fmin': '0x7f800000', 'fmax': '0xff800000'}.get(kind)
        bias = {'smin': '0x7fffffff', 'smax': '0x80000000'}.get(kind)
        transformed = kind == 'umin' or bias is not None or identity is not None
        wave = disasm('gfx1030', os.path.join(tmp, f'{op}_{suffix}_amd_rdna2_sysv_x64.bin'))
        lines = [' '.join(line.split()) for line in wave.splitlines()]
        start = lines.index('s_or_saveexec_b32 s19, -1')
        prefix = 2 if identity is not None else int(transformed)
        assert 'vmcnt(0)' in lines[start-prefix-1], wave
        mask = start + 1
        inactive = 'vcc_lo' if identity is not None else '0'
        scratch = re.fullmatch(rf'v_cndmask_b32_e64 (v\d+), {inactive}, (v\d+), s19', lines[mask])
        assert scratch and scratch[1] not in (src, dst), wave
        reg = scratch[1]
        if identity is not None:
            assert lines[start-2:start] == [f's_mov_b32 vcc_lo, {identity}', f'{combine}_e32 {reg}, vcc_lo, {src}'], wave
        elif kind == 'umin':
            assert lines[start-1] == f'v_not_b32_e32 {reg}, {src}', wave
        elif bias is not None:
            assert lines[start-1] == f'v_xor_b32_e32 {reg}, {bias}, {src}', wave
        assert scratch[2] == (reg if transformed else src), wave
        masks = 'row_mask:0xf bank_mask:0xf'
        if identity is None:
            masks += ' bound_ctrl:1'
        scan = [f'{combine}_dpp {reg}, {reg}, {reg} row_shr:{n} {masks}'
                for n in (1, 2, 4, 8)]
        scan.append(f'v_readlane_b32 vcc_lo, {reg}, 15')
        if op == f'subgroup_{kind}':
            scan += ['s_mov_b32 exec_lo, s19', f'v_readlane_b32 s19, {reg}, 31']
            if kind == 'add':
                scan += ['s_add_u32 vcc_lo, vcc_lo, s19', f'v_mov_b32_e32 {dst}, vcc_lo']
            elif kind == 'umin':
                scan += ['s_max_u32 vcc_lo, vcc_lo, s19', f'v_not_b32_e32 {dst}, vcc_lo']
            elif bias is not None:
                scan += [f'v_max_u32_e64 {reg}, vcc_lo, s19', f'v_xor_b32_e32 {dst}, {bias}, {reg}']
            else:
                scan.append(f'{combine}_e64 {dst}, vcc_lo, s19')
        else:
            if op.startswith('subgroup_exclusive_') and kind != 'add':
                scan.append(f'v_mov_b32_dpp {reg}, {reg} row_shr:1 {masks}')
                if identity is not None:
                    scan += ['s_mov_b32 exec_lo, 0x10001', f'v_mov_b32_e32 {reg}, {identity}']
            scan += ['s_and_b32 exec_lo, s19, 0xffff0000', f'{combine}_e32 {reg}, vcc_lo, {reg}',
                     's_mov_b32 exec_lo, s19']
            if op == 'subgroup_exclusive_add':
                scan.append(f'v_sub_nc_u32_e32 {dst}, {reg}, {src}')
            elif bias is not None:
                scan.append(f'v_xor_b32_e32 {dst}, {bias}, {reg}')
            else:
                finish = 'v_not_b32' if kind == 'umin' else 'v_mov_b32'
                scan.append(f'{finish}_e32 {dst}, {reg}')
        assert lines[mask+1:mask+1+len(scan)] == scan, wave
for name in ('waves', 'waves_bda'):
    wave = disasm('gfx1030', os.path.join(tmp, name + '_amd_rdna2_sysv_x64.bin'))
    ballot = wave.index('v_cmp_ne_u32')
    first = wave.index('v_readfirstlane_b32')
    assert wave.index('vmcnt(0)') < min(ballot, first), wave
    assert (ballot < first) == (name == 'waves'), wave
    assert 'exec_lo' not in wave, wave
    if name == 'waves':
        assert 'v_cmp_ne_u32_e32 vcc_lo, 0, v43' in wave, wave
        assert 'v_mov_b32_e32 v42, vcc_lo' in wave and 'v_readfirstlane_b32 vcc_lo, v42' in wave, wave
    else:
        assert 'v_cmp_ne_u32_e32 vcc_lo, 0, v4' in wave and 'v_mov_b32_e32 v5, vcc_lo' in wave, wave
for name, src, counts in (
    ('counts', 'v43', ('v_bcnt_u32_b32 v42', 'v_mbcnt_lo_u32_b32 v43')),
    ('counts_bda', 'v4', ('v_mbcnt_lo_u32_b32 v5', 'v_bcnt_u32_b32 v4')),
):
    wave = disasm('gfx1030', os.path.join(tmp, name + '_amd_rdna2_sysv_x64.bin'))
    # Compare under EXEC before each count, including when dst aliases the predicate.
    pos = wave.index('vmcnt(0)')
    for count in counts:
        pos = wave.index(f'v_cmp_ne_u32_e32 vcc_lo, 0, {src}', pos)
        pos = wave.index(f'{count}, vcc_lo, 0', pos)
    assert 'exec_lo' not in wave, wave
for name in ('shuffle', 'shuffle_bda'):
    wave = disasm('gfx1030', os.path.join(tmp, name + '_amd_rdna2_sysv_x64.bin'))
    shift = wave.index('v_lshlrev_b32')
    exchange = wave.index('ds_bpermute_b32')
    wait = wave.index('lgkmcnt(0)', exchange)
    assert wave.index('vmcnt(0)') < shift < exchange < wait < wave.index('v_add'), wave
    dst, value, lane = ('v43', 'v43', 'v4') if name == 'shuffle' else ('v4', 'v5', 'v4')
    shifted = re.search(rf'v_lshlrev_b32_e32 (v\d+), 2, {lane}\b', wave)
    assert shifted, wave
    address = shifted.group(1)
    assert address != value and f'ds_bpermute_b32 {dst}, {address}, {value}' in wave, wave
    assert 'exec_lo' not in wave, wave
dots = disasm("gfx1030", os.path.join(tmp, "dots_amd_rdna2_sysv_x64.bin"))
assert "v_dot4_i32_i8 v4, v5, v6, v43" in dots, dots
assert "v_dot4_u32_u8 v43, v5, v6, v43" in dots, dots
dots_bda = disasm("gfx1030", os.path.join(tmp, "dots_bda_amd_rdna2_sysv_x64.bin"))
assert "v_dot4_i32_i8" in dots_bda and "v_dot4_u32_u8" in dots_bda, dots_bda
r2_vs = disasm("gfx1030", os.path.join(tmp, "vis_vs_amd_rdna2_x64.bin"))
assert "exp param4, v2, off, off, off" in r2_vs, r2_vs

r2_vis = disasm("gfx1030", os.path.join(tmp, "vis_fs_amd_rdna2_x64.bin"))
assert "v_interp_mov_f32_e32" in r2_vis and "attr4.x" in r2_vis, r2_vis
assert "exp mrt0, v4, off, off, off done vm" in r2_vis, r2_vis
assert "v_cvt_pkrtz_f16_f32" not in r2_vis, "R32U MRT must NOT run v_cvt_pkrtz_f16_f32!"

r2_gbuf = disasm("gfx1030", os.path.join(tmp, "gbuf_fs_amd_rdna2_x64.bin"))
assert "exp mrt0, v4, off, off, off vm" in r2_gbuf, r2_gbuf
assert "exp mrt1, v8, v8, v9, v9 compr vm" in r2_gbuf, r2_gbuf
assert "exp mrt2, v12, v13, v14, v15 vm" in r2_gbuf, r2_gbuf
assert "exp mrt3, v16, off, off, off done vm" in r2_gbuf, r2_gbuf
assert r2_gbuf.count(" done ") == 1, "DONE bit must appear ONLY on final MRT!"

r2_cs = disasm("gfx1030", os.path.join(tmp, "cs_sample_amd_rdna2_x64.bin"))
assert "s_load_dwordx8 s[56:63], s[6:7]" in r2_cs, r2_cs
assert "s_load_dwordx4 s[64:67], s[6:7]" in r2_cs, r2_cs
assert "image_sample_lz" in r2_cs and "s[56:63], s[64:67]" in r2_cs, r2_cs

r2_at = disasm("gfx1030", os.path.join(tmp, "cs_atomics_amd_rdna2_x64.bin"))
assert r2_at.count("global_atomic_cmpswap ") == 2, r2_at
assert "s_mov_b32 s19, exec_lo" in r2_at and "s_andn2_b32 exec_lo, exec_lo, vcc_lo" in r2_at and "s_cbranch_execnz" in r2_at, r2_at

# RDNA3 (gfx1100) checks
r3_vis = disasm("gfx1100", os.path.join(tmp, "vis_fs_amd_rdna3_x64.bin"))
assert "lds_param_load" in r3_vis and "attr4.x" in r3_vis and "s_waitcnt expcnt(0)" in r3_vis, r3_vis
assert "exp mrt0, v4, off, off, off done" in r3_vis, r3_vis

r3_gbuf = disasm("gfx1100", os.path.join(tmp, "gbuf_fs_amd_rdna3_x64.bin"))
assert "exp mrt0, v4, off, off, off" in r3_gbuf and "exp mrt3, v16, off, off, off done" in r3_gbuf, r3_gbuf
assert r3_gbuf.count(" done") == 1, r3_gbuf

r3_cs = disasm("gfx1100", os.path.join(tmp, "cs_sample_amd_rdna3_x64.bin"))
assert "s_load_b256 s[56:63], s[6:7]" in r3_cs and "image_sample_lz" in r3_cs, r3_cs

r3_at = disasm("gfx1100", os.path.join(tmp, "cs_atomics_amd_rdna3_x64.bin"))
assert "global_atomic_cmpswap_b32" in r3_at, r3_at
assert "global_atomic_add_f32" in r3_at, r3_at
print("PASS: llvm-mc disassembly oracle verified EVERY RDNA2 (gfx1030) and RDNA3 (gfx1100) binary cleanly!")
PYEOF
else
    echo "INFO: llvm-mc not installed; skipping RDNA disassembly check."
fi

echo "=== 5. Adreno A7xx ir3 Instruction Word Decoder Oracle ==="
python3 - "$TMP" <<'PYEOF'
import os, struct, sys
tmp = sys.argv[1]

def words(name):
    d = open(os.path.join(tmp, name), "rb").read()
    assert len(d) > 0 and len(d) % 128 == 0
    return struct.unpack(f"<{len(d)//8}Q", d)

# vis_fs: mov r{dst}, r0.z (cat1, opc=0, src=2)
w_vis = words("vis_fs_adreno_a7xx_x64.bin")
assert any(((x >> 61) == 1) and ((x & 0xff) == 2) for x in w_vis), "expected mov from r0.z (prim_id)"

# cs_sample: saml.f32 (cat5, opc=5, tex=2, samp=2)
w_cs = words("cs_sample_adreno_a7xx_x64.bin")
assert any(((x >> 61) == 5) and (((x >> 54) & 0x1f) == 5) and (((x >> 21) & 0xf) == 2) and (((x >> 25) & 0x7f) == 2) for x in w_cs), "expected cat5 saml.f32 for CS sample2d"

# cs_atomics: 2x atomic.g.cmpxchg (cat6, opc=21) + 1x backward br p0.x (cat0, opc=1, inv1=0, negative off)
w_at = words("cs_atomics_adreno_a7xx_x64.bin")
cmpxchgs = [x for x in w_at if ((x >> 61) == 6) and (((x >> 54) & 0x1f) == 21)]
assert len(cmpxchgs) == 2, f"expected 2 atomic.g.cmpxchg, got {len(cmpxchgs)}"
back_brs = [x for x in w_at if ((x >> 61) == 0) and (((x >> 55) & 0xf) == 1) and (((x >> 52) & 1) == 0) and ((x & 0x80000000) != 0)]
assert len(back_brs) == 1, f"expected 1 backward CAS br p0.x, got {len(back_brs)}"
print("PASS: Adreno A7xx ir3 decoder oracle verified prim_id, saml.f32, atomic.g.cmpxchg, and CAS loop!")
PYEOF

echo "=== 6. Branchstack Metadata & Negative Diagnostics Oracle ==="
cat > "$TMP/meta_chk.asm" <<EOF
import "$TMP/shaders_v2.asm" as m
k_at:
    emit m.cs_atomics as adreno_a7xx
assert k_at.BRANCHSTACK >= 2
EOF
"$KY" build --target aapcs64 "$TMP/meta_chk.asm" -o "$TMP/meta_chk.bin"

for neg in \
    $'shader compute bad_mrt, local=(1,1,1)\n mrt 0, r32u\n end_shader\nend\nemit bad_mrt as spirv10' \
    $'shader fragment dup_mrt\n mrt 1, r32u\n mrt 1, rgba\n end_shader\nend\nemit dup_mrt as spirv10' \
    $'shader vertex bad_pid\n v0 = prim_id\n end_shader\nend\nemit bad_pid as spirv10' \
    $'shader compute bad_pid2, local=(1,1,1)\n v0 = prim_id\n end_shader\nend\nemit bad_pid2 as spirv10' \
    $'shader fragment bad_exp\n export_prim_id\n end_shader\nend\nemit bad_exp as amd_rdna2' \
    $'shader compute bad_4buf_tex, local=(8,8,1)\n buffer b0 @ 0\n buffer b1 @ 1\n buffer b2 @ 2\n buffer b3 @ 3\n texture t0 @ 0\n (v0,v1,v2,v3) = sample2d(t0, v4, v5)\n end_shader\nend\nemit bad_4buf_tex as amd_rdna2'
do
    printf '%s\n' "$neg" > "$TMP/neg.asm"
    if "$KY" build --target sysv_x64 "$TMP/neg.asm" -o "$TMP/neg.bin" 2>/dev/null; then
        echo "FAIL: expected invalid shader to be rejected:"
        cat "$TMP/neg.asm"
        exit 1
    fi
done
echo "PASS: Branchstack metadata (BRANCHSTACK >= 2) and all 6 negative diagnostics verified!"

echo "=== 7. Portable <=6-Arg init / set_num_bufs / init_desc (Zero if_arch + Pin-Safe Dual-Arch) ==="
if grep -nE '^[[:space:]]*(if_arch|elseif_arch)\b' "$ROOT/std/gpu/shader_ir.hydro"; then
    echo "FAIL: found forbidden if_arch/elseif_arch escape in std/gpu/shader_ir.hydro"
    exit 1
fi
"$KY" check --target sysv_x64,aapcs64,darwin_a64 --fmt --contracts "$ROOT/std/gpu/shader_ir.hydro"

cat > "$TMP/test_shir_init.asm" <<'EOF'
import "std/abi/linux.asm" as sys
import "std/elf64_exe.asm" as elf_exe
import "std/gpu/shader_ir.hydro" as shir

pin rt @ sysv_x64:r15, aapcs64:x28

org 0x400000
emit elf_exe.wx(entry=_start, text_end=_text_end, mem_end=_mem_end)

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
		let r0 @ abi.ret0
		let ir_p @ abi.s0, ops_p @ abi.s1, desc_p @ abi.s2, t0 @ abi.s3, code @ abi.s4
		frame save abi.lr, locals(ir_slot: u8[40], desc_slot: u8[32], ops_slot: u8[256], upgraded: shir.ShaderIr2, tuple_op: shir.ShaderIrOp2), align 16
			rt = 0x5a5a
			addr_stack @ir_p, frame.ir_slot
			addr_stack @desc_p, frame.desc_slot
			addr_stack @ops_p, frame.ops_slot

			// 1. init() validation failures
			a0 = 0
			a1 = ops_p
			a2 = 16
			a3 = 8
			a4 = 4
			a5 = 2
			invoke shir.init
			if r0 ~= 0 then
				code = 1
				goto .fail
			end

			a0 = ir_p
			a1 = ops_p
			a2 = 16
			a3 = 0
			a4 = 4
			a5 = 2
			invoke shir.init
			if r0 ~= 0 then
				code = 2
				goto .fail
			end

			a0 = ir_p
			a1 = ops_p
			a2 = 16
			a3 = 8
			a4 = 0
			a5 = 2
			invoke shir.init
			if r0 ~= 0 then
				code = 3
				goto .fail
			end

			a0 = ir_p
			a1 = ops_p
			a2 = 16
			a3 = 8
			a4 = 4
			a5 = 0
			invoke shir.init
			if r0 ~= 0 then
				code = 4
				goto .fail
			end

			// 2. Valid 6-arg init() sets num_bufs = 0 and all fields
			a0 = ir_p
			a1 = ops_p
			a2 = 16
			a3 = 8
			a4 = 4
			a5 = 2
			invoke shir.init
			if r0 ~= 1 then
				code = 5
				goto .fail
			end

			t0 = mem64[ir_p + shir.ShaderIr.ops]
			if t0 ~= ops_p then
				code = 6
				goto .fail
			end
			t0 = mem64[ir_p + shir.ShaderIr.count]
			if t0 ~= 0 then
				code = 7
				goto .fail
			end
			t0 = mem64[ir_p + shir.ShaderIr.cap]
			if t0 ~= 16 then
				code = 8
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_x]
			if t0:32 ~= 8 then
				code = 9
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_y]
			if t0:32 ~= 4 then
				code = 10
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_z]
			if t0:32 ~= 2 then
				code = 11
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
			if t0:32 ~= 0 then
				code = 12
				goto .fail
			end

			// num_bufs=0 rejects store_u32(buf=0)
			a0 = ir_p
			a1 = 0
			a2 = 0
			a3 = 1
			invoke shir.store_u32
			if r0 ~= 0 then
				code = 13
				goto .fail
			end

			// 3. set_num_bufs() validation + preserves stage in bits[15:8]
			a0 = 0
			a1 = 1
			invoke shir.set_num_bufs
			if r0 ~= 0 then
				code = 14
				goto .fail
			end

			a0 = ir_p
			a1 = 5
			invoke shir.set_num_bufs
			if r0 ~= 0 then
				code = 15
				goto .fail
			end

			a0 = ir_p
			a1 = shir.SH_STAGE_FRAGMENT
			invoke shir.set_stage
			if r0 ~= 1 then
				code = 16
				goto .fail
			end

			a0 = ir_p
			a1 = 2
			invoke shir.set_num_bufs
			if r0 ~= 1 then
				code = 17
				goto .fail
			end

			t0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
			if t0:32 ~= 0x0202 then
				code = 18
				goto .fail
			end
			a0 = ir_p
			a1 = 0
			a2 = 1
			invoke shir.subgroup_ballot
			if r0 ~= 0 then
				code = 43
				goto .fail
			end

			a0 = ir_p
			a1 = 1
			a2 = 0
			a3 = 1
			invoke shir.store_u32
			if r0 ~= 1 then
				code = 19
				goto .fail
			end

			a0 = ir_p
			a1 = 2
			a2 = 0
			a3 = 1
			invoke shir.store_u32
			if r0 ~= 0 then
				code = 20
				goto .fail
			end

			// 4. init_desc() validation & full initialization
			mem64[desc_p + shir.ShaderIrDesc.ops_buf] = ops_p
			t0:32 = 32
			mem32[desc_p + shir.ShaderIrDesc.cap] = t0:32
			t0:32 = 16
			mem32[desc_p + shir.ShaderIrDesc.local_x] = t0:32
			t0:32 = 8
			mem32[desc_p + shir.ShaderIrDesc.local_y] = t0:32
			t0:32 = 1
			mem32[desc_p + shir.ShaderIrDesc.local_z] = t0:32
			t0:32 = 5
			mem32[desc_p + shir.ShaderIrDesc.num_bufs] = t0:32
			t0:32 = 0
			mem32[desc_p + shir.ShaderIrDesc._pad] = t0:32

			a0 = 0
			a1 = desc_p
			invoke shir.init_desc
			if r0 ~= 0 then
				code = 21
				goto .fail
			end

			a0 = ir_p
			a1 = 0
			invoke shir.init_desc
			if r0 ~= 0 then
				code = 22
				goto .fail
			end

			// num_bufs=5 rejected
			a0 = ir_p
			a1 = desc_p
			invoke shir.init_desc
			if r0 ~= 0 then
				code = 23
				goto .fail
			end

			// local_x=0 rejected
			t0:32 = 3
			mem32[desc_p + shir.ShaderIrDesc.num_bufs] = t0:32
			t0:32 = 0
			mem32[desc_p + shir.ShaderIrDesc.local_x] = t0:32
			a0 = ir_p
			a1 = desc_p
			invoke shir.init_desc
			if r0 ~= 0 then
				code = 24
				goto .fail
			end

			// Valid init_desc
			t0:32 = 16
			mem32[desc_p + shir.ShaderIrDesc.local_x] = t0:32
			a0 = ir_p
			a1 = desc_p
			invoke shir.init_desc
			if r0 ~= 1 then
				code = 25
				goto .fail
			end

			t0 = mem64[ir_p + shir.ShaderIr.ops]
			if t0 ~= ops_p then
				code = 26
				goto .fail
			end
			t0 = mem64[ir_p + shir.ShaderIr.count]
			if t0 ~= 0 then
				code = 27
				goto .fail
			end
			t0 = mem64[ir_p + shir.ShaderIr.cap]
			if t0 ~= 32 then
				code = 28
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_x]
			if t0:32 ~= 16 then
				code = 29
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_y]
			if t0:32 ~= 8 then
				code = 30
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.local_z]
			if t0:32 ~= 1 then
				code = 31
				goto .fail
			end
			t0:32 = mem32[ir_p + shir.ShaderIr.num_bufs]
			if t0:32 ~= 3 then
				code = 32
				goto .fail
			end

			a0 = ir_p
			a1 = 2
			a2 = 0
			a3 = 1
			invoke shir.store_u32
			if r0 ~= 1 then
				code = 33
				goto .fail
			end

			a0 = ir_p
			a1 = 3
			a2 = 0
			a3 = 1
			invoke shir.store_u32
			if r0 ~= 0 then
				code = 34
				goto .fail
			end

			// A rejected accumulator must not consume an op slot.
			a0 = ir_p
			a1 = 0
			a2 = 1
			a3 = 2
			a4 = shir.VREG_MAX
			invoke shir.dot4_u8
			if r0 ~= 0 then
				code = 36
				goto .fail
			end
			a0 = ir_p
			a1 = 0
			a2 = 1
			a3 = 2
			a4 = 127
			invoke shir.dot4_i8
			if r0 ~= 1 then
				code = 37
				goto .fail
			end
			t0 = mem64[ops_p + shir.ShaderIrOp.SIZE]
			movi @a1, 0x0000007f0201005c
			if t0 ~= a1 then
				code = 38
				goto .fail
			end

			a0 = ir_p
			a1 = 0
			a2 = shir.VREG_MAX
			invoke shir.subgroup_ballot
			if r0 ~= 0 then
				code = 39
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_broadcast_first
			if r0 ~= 1 then
				code = 40
				goto .fail
			end
			t0 = mem64[ops_p + 2 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f5f
			if t0 ~= a1 then
				code = 41
				goto .fail
			end

			a0 = ir_p
			a1 = shir.SH_STAGE_VERTEX
			invoke shir.set_stage
			if r0 ~= 0 then
				code = 42
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = 126
			a3 = shir.VREG_MAX
			invoke shir.subgroup_shuffle
			if r0 ~= 0 then
				code = 43
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			a3 = 127
			invoke shir.subgroup_shuffle
			if r0 ~= 1 then
				code = 44
				goto .fail
			end
			t0 = mem64[ops_p + 3 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x7f7e7f60
			if t0 ~= a1 then
				code = 45
				goto .fail
			end

			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_count
			if r0 ~= 1 then
				code = 46
				goto .fail
			end
			t0 = mem64[ops_p + 4 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e61
			if t0 ~= a1 then
				code = 47
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_exclusive_count
			if r0 ~= 1 then
				code = 48
				goto .fail
			end
			t0 = mem64[ops_p + 5 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f62
			if t0 ~= a1 then
				code = 49
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_add
			if r0 ~= 0 then
				code = 50
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_add
			if r0 ~= 1 then
				code = 51
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_add
			if r0 ~= 1 then
				code = 52
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_add
			if r0 ~= 1 then
				code = 53
				goto .fail
			end
			t0 = mem64[ops_p + 6 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f63
			if t0 ~= a1 then
				code = 54
				goto .fail
			end
			t0 = mem64[ops_p + 7 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f64
			if t0 ~= a1 then
				code = 55
				goto .fail
			end
			t0 = mem64[ops_p + 8 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e65
			if t0 ~= a1 then
				code = 56
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_fadd
			if r0 ~= 0 then
				code = 57
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_fadd
			if r0 ~= 1 then
				code = 58
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_fadd
			if r0 ~= 1 then
				code = 59
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_fadd
			if r0 ~= 1 then
				code = 60
				goto .fail
			end
			t0 = mem64[ops_p + 9 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f66
			if t0 ~= a1 then
				code = 61
				goto .fail
			end
			t0 = mem64[ops_p + 10 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f67
			if t0 ~= a1 then
				code = 62
				goto .fail
			end
			t0 = mem64[ops_p + 11 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e68
			if t0 ~= a1 then
				code = 63
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_umin
			if r0 ~= 0 then
				code = 64
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_umin
			if r0 ~= 1 then
				code = 65
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_umin
			if r0 ~= 1 then
				code = 66
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_umin
			if r0 ~= 1 then
				code = 67
				goto .fail
			end
			t0 = mem64[ops_p + 12 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f69
			if t0 ~= a1 then
				code = 68
				goto .fail
			end
			t0 = mem64[ops_p + 13 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f6a
			if t0 ~= a1 then
				code = 69
				goto .fail
			end
			t0 = mem64[ops_p + 14 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e6b
			if t0 ~= a1 then
				code = 70
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_umax
			if r0 ~= 0 then
				code = 71
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_umax
			if r0 ~= 1 then
				code = 72
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_umax
			if r0 ~= 1 then
				code = 73
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_umax
			if r0 ~= 1 then
				code = 74
				goto .fail
			end
			t0 = mem64[ops_p + 15 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f6c
			if t0 ~= a1 then
				code = 75
				goto .fail
			end
			t0 = mem64[ops_p + 16 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f6d
			if t0 ~= a1 then
				code = 76
				goto .fail
			end
			t0 = mem64[ops_p + 17 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e6e
			if t0 ~= a1 then
				code = 77
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_smin
			if r0 ~= 0 then
				code = 78
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_smin
			if r0 ~= 1 then
				code = 79
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_smin
			if r0 ~= 1 then
				code = 80
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_smin
			if r0 ~= 1 then
				code = 81
				goto .fail
			end
			t0 = mem64[ops_p + 18 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f6f
			if t0 ~= a1 then
				code = 82
				goto .fail
			end
			t0 = mem64[ops_p + 19 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f70
			if t0 ~= a1 then
				code = 83
				goto .fail
			end
			t0 = mem64[ops_p + 20 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e71
			if t0 ~= a1 then
				code = 84
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_smax
			if r0 ~= 0 then
				code = 85
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_smax
			if r0 ~= 1 then
				code = 86
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_smax
			if r0 ~= 1 then
				code = 87
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_smax
			if r0 ~= 1 then
				code = 88
				goto .fail
			end
			t0 = mem64[ops_p + 21 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f72
			if t0 ~= a1 then
				code = 89
				goto .fail
			end
			t0 = mem64[ops_p + 22 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f73
			if t0 ~= a1 then
				code = 90
				goto .fail
			end
			t0 = mem64[ops_p + 23 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e74
			if t0 ~= a1 then
				code = 91
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_fmin
			if r0 ~= 0 then
				code = 92
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_fmin
			if r0 ~= 1 then
				code = 93
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_fmin
			if r0 ~= 1 then
				code = 94
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_fmin
			if r0 ~= 1 then
				code = 95
				goto .fail
			end
			t0 = mem64[ops_p + 24 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f75
			if t0 ~= a1 then
				code = 96
				goto .fail
			end
			t0 = mem64[ops_p + 25 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f76
			if t0 ~= a1 then
				code = 97
				goto .fail
			end
			t0 = mem64[ops_p + 26 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e77
			if t0 ~= a1 then
				code = 98
				goto .fail
			end

			a0 = ir_p
			a1 = 127
			a2 = shir.VREG_MAX
			invoke shir.subgroup_fmax
			if r0 ~= 0 then
				code = 99
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 126
			invoke shir.subgroup_fmax
			if r0 ~= 1 then
				code = 100
				goto .fail
			end
			a0 = ir_p
			a1 = 127
			a2 = 127
			invoke shir.subgroup_inclusive_fmax
			if r0 ~= 1 then
				code = 101
				goto .fail
			end
			a0 = ir_p
			a1 = 126
			a2 = 127
			invoke shir.subgroup_exclusive_fmax
			if r0 ~= 1 then
				code = 102
				goto .fail
			end
			t0 = mem64[ops_p + 27 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007e7f78
			if t0 ~= a1 then
				code = 103
				goto .fail
			end
			t0 = mem64[ops_p + 28 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7f79
			if t0 ~= a1 then
				code = 104
				goto .fail
			end
			t0 = mem64[ops_p + 29 * shir.ShaderIrOp.SIZE]
			movi @a1, 0x007f7e7a
			if t0 ~= a1 then
				code = 105
				goto .fail
			end

			// Invalid tuples must not consume an op or alias a different texture.
			t0 = 0
			mem64[ir_p + shir.ShaderIr.count] = t0
			a0 = ir_p
			a1 = shir.SH_OP_SAMPLE_C_TEX2D
			a2 = 124
			a3 = 0
			a4 = 1
			a5 = 128 << 8
			invoke shir.emit_op
			if r0 ~= 0 then
				code = 113
				goto .fail
			end
			a0 = ir_p
			a1 = shir.SH_OP_GATHER_C_TEX2D_LZ
			a2 = 124
			a3 = 0
			a4 = 1
			a5 = (128 << 8) | 16
			invoke shir.emit_op
			if r0 ~= 0 then
				code = 114
				goto .fail
			end
			a0 = ir_p
			a1 = shir.SH_OP_SAMPLE_TEX2D_LZ
			a2 = 124
			a3 = 0
			a4 = 1
			a5 = shir.TEX_MAX
			invoke shir.emit_op
			if r0 ~= 0 then
				code = 115
				goto .fail
			end
			a0 = ir_p
			a1 = 124
			a2 = 127
			a3 = 126
			a4 = 16
			a5 = 0
			invoke shir.gather_tex2d
			if r0 ~= 0 then
				code = 106
				goto .fail
			end
			a0 = ir_p
			a1 = 124
			a2 = 127
			a3 = 126
			a4 = 15
			a5 = 4
			invoke shir.gather_tex2d_lz
			if r0 ~= 0 then
				code = 107
				goto .fail
			end
			a0 = ir_p
			a1 = 125
			a2 = 127
			a3 = 126
			a4 = 15
			invoke shir.sample_tex2d_lz
			if r0 ~= 0 then
				code = 108
				goto .fail
			end
			a0 = ir_p
			a1 = 124
			a2 = 124
			a3 = 123
			a4 = 15
			a5 = 3
			invoke shir.gather_tex2d_lz
			if r0 ~= 1 then
				code = 109
				goto .fail
			end
			t0 = mem64[ops_p]
			movi @a1, 0x3f7b7c7c7c
			if t0 ~= a1 then
				code = 110
				goto .fail
			end

			a0 = ir_p
			addr_stack @a1, frame.upgraded
			addr_stack @a2, frame.tuple_op
			a3 = 1
			invoke shir.upgrade_v1_to_v2
			if r0 ~= 0 then
				code = 111
				goto .fail
			end
			t0 = mem64[stack + frame.upgraded + shir.ShaderIr2.count]
			if t0 ~= 0 then
				code = 112
				goto .fail
			end

			// 5. Verify pinned register rt was never clobbered
			t0 = 0x5a5a
			if rt ~= t0 then
				code = 35
				goto .fail
			end

			code = 0
		.fail:
			a0 = code
			sys_trap sys.SYS_EXIT
		end
	end
emit shir.text
_text_end:
align 0x1000
_mem_end:
EOF

"$KY" check --target sysv_x64,aapcs64 --contracts "$TMP/test_shir_init.asm"
"$KY" build --target sysv_x64 "$TMP/test_shir_init.asm" -o "$TMP/test_shir_init_x64"
"$KY" build --target aapcs64  "$TMP/test_shir_init.asm" -o "$TMP/test_shir_init_a64"
chmod +x "$TMP/test_shir_init_x64" "$TMP/test_shir_init_a64"
if [ "$X64_CAN_RUN" -eq 1 ]; then
    run_x64 "$TMP/test_shir_init_x64"
fi
if [ "$A64_CAN_RUN" -eq 1 ]; then
    run_a64 "$TMP/test_shir_init_a64"
fi
echo "PASS: Zero if_arch escapes + portable init/set_num_bufs/init_desc verified on sysv_x64 & aapcs64 under pin rt!"
echo "=== ALL STD/GPU SHADER_IR V2 (#13) TESTS PASSED ==="
