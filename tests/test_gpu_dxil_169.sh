#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"

KY="${SAPPHIRE:-$ROOT/sapphire}"
TMP="$(mktemp -d /tmp/opencode/gpu_dxil_169.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Zero-byte import & 6-ABI Pin-Safe Contract Proofs (std/gpu/dxil.hydro & std/abi/d3d12.asm) ==="
cat > "$TMP/chk_dxil.asm" << 'EOF'
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/dxil.hydro" as dxil
import "std/abi/d3d12.asm" as d3d

assert d3d.D3D_ROOT_SIGNATURE_VERSION_1_1 == 2
assert d3d.D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED == 0x400
assert d3d.D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED == 0x800

pin rt @ sysv_x64:r15, win64_x64:r15, darwin_x64:r15, aapcs64:x28, win64_a64:x28, darwin_a64:x28
emit dxil.text
EOF

for abi in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
	"$KY" check --target "$abi" --contracts "$TMP/chk_dxil.asm" >/dev/null \
		|| { echo "FAIL: dxil contracts failed on $abi"; exit 1; }
done
echo "  PASS: std/gpu/dxil.hydro + std/abi/d3d12.asm 100% PROVEN across all 6 ABIs"

echo "=== 2. Compiler --gpu dxil + emit ... as gpu.target / as dxil (Compute, Vertex, Fragment) ==="
cat > "$TMP/dxil_sh.asm" << 'EOF'
assert gpu.IS_DXIL == 1
assert gpu.SHADER_ALIGN == 4
assert gpu.TEX_PITCH_ALIGN == 256
if_gpu dxil
	DXIL_IF_GPU_OK = 1
else
	DXIL_IF_GPU_OK = 0
end
assert DXIL_IF_GPU_OK == 1

shader compute vadd, local=(64, 1, 1)
	buffer src @ 0
	buffer dst @ 1
	uniform count @ 0
	v0 = global_id.x
	v1 = load32 src[v0]
	v2 = v1 + 7
	store32 dst[v0], v2
	end_shader
end

shader vertex tri_vs
	v4 = in_pos.x
	v5 = in_pos.y
	v6 = in_pos.z
	v7 = 1.0
	end_shader
end

shader fragment tri_fs
	mrt 0, rgba
	v0 = 1.0
	v1 = 0.5
	v2 = 0.25
	v3 = 1.0
	end_shader
end

cs_blob:
	emit vadd as gpu.target
cs_end:
vs_blob:
	emit tri_vs as dxil
vs_end:
fs_blob:
	emit tri_fs as dxil
fs_end:
EOF

"$KY" build --target sysv_x64 --gpu dxil "$TMP/dxil_sh.asm" -o "$TMP/dxil_blobs.bin"
python3 - "$TMP/dxil_blobs.bin" << 'PY'
import struct, sys, math

data = open(sys.argv[1], "rb").read()
assert len(data) >= 128, f"too small: {len(data)}"

def dxbc_md5(payload: bytes) -> bytes:
    """Microsoft DXBC RetailHash MD5-variant."""
    S = [7,12,17,22]*4 + [5,9,14,20]*4 + [4,11,16,23]*4 + [6,10,15,21]*4
    K = [int(abs(math.sin(i + 1)) * (1 << 32)) & 0xFFFFFFFF for i in range(64)]
    a0, b0, c0, d0 = 0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476
    n = len(payload)
    full = (n // 64) * 64
    rem = n - full
    pad = bytearray(payload[:full])
    if rem < 56:
        blk = bytearray(64)
        struct.pack_into("<I", blk, 0, (n << 3) & 0xFFFFFFFF)
        blk[4:4+rem] = payload[full:]
        blk[4+rem] = 0x80
        struct.pack_into("<I", blk, 60, ((n << 1) | 1) & 0xFFFFFFFF)
        pad.extend(blk)
    else:
        blk1 = bytearray(64)
        blk1[:rem] = payload[full:]
        blk1[rem] = 0x80
        pad.extend(blk1)
        blk2 = bytearray(64)
        struct.pack_into("<I", blk2, 0, (n << 3) & 0xFFFFFFFF)
        struct.pack_into("<I", blk2, 60, ((n << 1) | 1) & 0xFFFFFFFF)
        pad.extend(blk2)
    for off in range(0, len(pad), 64):
        M = struct.unpack_from("<16I", pad, off)
        A, B, C, D = a0, b0, c0, d0
        for i in range(64):
            if i < 16:   F, g = (B & C) | ((~B & 0xFFFFFFFF) & D), i
            elif i < 32: F, g = (D & B) | ((~D & 0xFFFFFFFF) & C), (5*i + 1) % 16
            elif i < 48: F, g = B ^ C ^ D, (3*i + 5) % 16
            else:        F, g = C ^ (B | (~D & 0xFFFFFFFF)), (7*i) % 16
            F = (F + A + K[i] + M[g]) & 0xFFFFFFFF
            A, D, C = D, C, B
            B = (B + (((F << S[i]) | (F >> (32 - S[i]))) & 0xFFFFFFFF)) & 0xFFFFFFFF
        a0 = (a0 + A) & 0xFFFFFFFF
        b0 = (b0 + B) & 0xFFFFFFFF
        c0 = (c0 + C) & 0xFFFFFFFF
        d0 = (d0 + D) & 0xFFFFFFFF
    return struct.pack("<4I", a0, b0, c0, d0)

class BitReader:
    def __init__(self, b: bytes):
        self.b = b
        self.p = 0
    def bits(self, n: int) -> int:
        v = 0
        for i in range(n):
            v |= ((self.b[self.p >> 3] >> (self.p & 7)) & 1) << i
            self.p += 1
        return v
    def align32(self):
        r = self.p & 31
        if r: self.p += 32 - r
    def vbr(self, w: int) -> int:
        sh, m, c = w - 1, (1 << (w - 1)) - 1, 1 << (w - 1)
        v, s = 0, 0
        while True:
            ch = self.bits(w)
            v |= (ch & m) << s
            if not (ch & c): return v
            s += sh

def decode_llvm37(bc: bytes):
    assert bc[:4] == b"BC\xc0\xde", f"bad BC magic: {bc[:4]!r}"
    br = BitReader(bc[4:])
    blocks, ty_codes, fn_codes, vst_names, consts_i32 = [], [], [], {}, {}
    md_nodes, md_named = [], {}
    cur_md_name = None
    cur_val_id = 0
    cur_cst_ty = -1
    def walk(abw: int, end_bit: int, cur_bid: int = -1):
        nonlocal cur_md_name, cur_val_id, cur_cst_ty
        while br.p < end_bit:
            abv = br.bits(abw)
            if abv == 0:
                br.align32()
                return
            elif abv == 1:
                bid = br.vbr(8)
                nw = br.vbr(4)
                br.align32()
                nwords = br.bits(32)
                sub_end = br.p + nwords * 32
                blocks.append(bid)
                walk(nw, sub_end, bid)
                assert br.p == sub_end, f"block {bid}: {br.p} != {sub_end}"
            elif abv == 3:
                code = br.vbr(6)
                nops = br.vbr(6)
                ops = [br.vbr(6) for _ in range(nops)]
                bid = cur_bid
                if bid == 8 and code == 8:
                    cur_val_id += 1
                elif bid == 17:
                    ty_codes.append(code)
                elif bid == 11:
                    if code == 1:
                        cur_cst_ty = ops[0]
                    else:
                        if code == 4 and cur_cst_ty == 3:
                            consts_i32[cur_val_id] = ops[0] >> 1
                        cur_val_id += 1
                elif bid == 12:
                    fn_codes.append(code)
                elif bid == 14 and code == 1:
                    vst_names[ops[0]] = bytes(ops[1:]).decode("ascii")
                elif bid == 15:
                    if code == 1:
                        md_nodes.append(("str", bytes(ops).decode("ascii")))
                    elif code == 2:
                        md_nodes.append(("val", ops[0], ops[1]))
                    elif code == 3:
                        md_nodes.append(("node", ops))
                    elif code == 4:
                        cur_md_name = bytes(ops).decode("ascii")
                    elif code == 10:
                        md_named[cur_md_name] = ops
            else:
                raise AssertionError(f"bad abbrev {abv}")
    walk(2, len(bc[4:]) * 8)
    return blocks, ty_codes, fn_codes, vst_names, consts_i32, md_nodes, md_named

pos = 0
blobs = 0
while pos < len(data):
    assert data[pos:pos+4] == b"DXBC", f"bad magic at {pos}: {data[pos:pos+4]!r}"
    digest = data[pos+4:pos+20]
    ver, total_sz, part_cnt = struct.unpack_from("<III", data, pos + 20)
    assert ver == 1 and part_cnt == 5, (ver, part_cnt)
    blob = data[pos:pos+total_sz]
    assert digest == dxbc_md5(blob[20:]), f"DXBC RetailHash MD5 mismatch on blob {blobs}"
    offs = struct.unpack_from("<5I", blob, 32)
    tags = [blob[o:o+4] for o in offs]
    assert tags == [b"SFI0", b"ISG1", b"OSG1", b"PSV0", b"DXIL"], tags

    # Verify OSG1 Fragment SV_Target SystemValue == 64 (D3D_NAME_TARGET)
    osg1_sz = struct.unpack_from("<I", blob, offs[2] + 4)[0]
    osg1 = blob[offs[2] + 8 : offs[2] + 8 + osg1_sz]
    if blobs == 2:
        elem_cnt = struct.unpack_from("<I", osg1, 0)[0]
        assert elem_cnt >= 1
        sysval = struct.unpack_from("<I", osg1, 8 + 12)[0]
        assert sysval == 64, f"FS OSG1 SV_Target SystemValue expected 64, got {sysval}"

    # Verify PSV0 structure & PSV_RES_CBV=2
    psv0_sz = struct.unpack_from("<I", blob, offs[3] + 4)[0]
    psv0 = blob[offs[3] + 8 : offs[3] + 8 + psv0_sz]
    info_sz = struct.unpack_from("<I", psv0, 0)[0]
    assert info_sz == 48, info_sz
    res_cnt = struct.unpack_from("<I", psv0, 52)[0]
    if res_cnt > 0:
        rb_sz = struct.unpack_from("<I", psv0, 56)[0]
        assert rb_sz == 24, f"expected PSVResourceBindInfo1 (24B), got {rb_sz}"
        res_types = [struct.unpack_from("<I", psv0, 60 + i*24)[0] for i in range(res_cnt)]
        assert 1 not in res_types, f"unexpected sampler type 1 in {res_types}"

    # Verify LLVM 3.7 bitcode structure (+ real llvm-dis if available)
    dxil_sz = struct.unpack_from("<I", blob, offs[4] + 4)[0]
    bc = blob[offs[4] + 8 + 24 : offs[4] + 8 + dxil_sz]
    import shutil, subprocess, tempfile
    if shutil.which("llvm-dis"):
        r = subprocess.run(["llvm-dis", "-o", "-"], input=bc, capture_output=True, check=True)
        ir_txt = r.stdout.decode("utf-8")
        assert "define void @main()" in ir_txt and "!dx.shaderModel" in ir_txt, ir_txt[:200]
    blocks, ty_codes, fn_codes, vst_names, consts_i32, md_nodes, md_named = decode_llvm37(bc)
    assert blocks == [8, 17, 11, 12, 14, 15], blocks
    assert 8 in ty_codes and 11 not in ty_codes, f"TYPE_CODE_POINTER must be 8 (not 11): {ty_codes}"
    assert 44 in fn_codes and 24 not in fn_codes, f"FUNC_CODE_INST_STORE must be 44 (not 24): {fn_codes}"
    assert vst_names.get(0) == "main", vst_names
    assert vst_names.get(1) == "dx.op.createHandle", vst_names
    assert vst_names.get(2) == "dx.op.createHandleFromHeap", vst_names
    assert vst_names.get(3) == "dx.op.annotateHandle", vst_names
    # Verify !dx.version == (1, 0) and !dx.shaderModel == (stage, 6, 0)
    ver_ops = md_nodes[md_named["dx.version"][0]][1]
    assert [consts_i32[md_nodes[o - 1][2]] for o in ver_ops] == [1, 0]
    sm_ops = md_nodes[md_named["dx.shaderModel"][0]][1]
    assert [consts_i32[md_nodes[o - 1][2]] for o in sm_ops[1:]] == [6, 0]
    if blobs == 0:
        # Compute entry point must carry numthreads (64, 1, 1) under tag 4
        ep_ops = md_nodes[md_named["dx.entryPoints"][0]][1]
        props = md_nodes[ep_ops[4] - 1][1]
        assert consts_i32[md_nodes[props[0] - 1][2]] == 4
        nt = md_nodes[props[1] - 1][1]
        assert [consts_i32[md_nodes[o - 1][2]] for o in nt] == [64, 1, 1]

    pos += total_sz
    blobs += 1
assert blobs == 3, f"expected 3 DXBC containers (CS/VS/FS), got {blobs}"
print(f"  PASS: validated {blobs} signed DXBC/DXIL containers (CS, VS, FS) + RetailHash MD5 + PSV0 + OSG1 + strict LLVM 3.7 bitcode")
PY

echo "=== 3. Runtime SM 6.6 Bindless Lowering (sysv_x64 native + aapcs64 QEMU) ==="
cat > "$TMP/rt_dxil.asm" << 'EOF'
import "std/elf64_exe.asm" as elf
import "std/os/proc.asm" as osproc
import "std/gpu/shader_ir.hydro" as shir
import "std/gpu/dxil.hydro" as dxil

org 0x400000
emit elf.wx_data(entry=_start, text_end=text_end, data_end=file_end, mem_end=file_end)

_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, locals(ir2: shir.ShaderIr2, op: shir.ShaderIrOp2, art: shir.ShaderArtifact), align 16
			addr_stack @a0, frame.ir2
			addr.near @a1, ops_buf
			a2 = 16
			a3 = shir.SH_STAGE_COMPUTE
			invoke shir.init_v2

			// Emit SM 6.6 bindless load + store + end
			addr_stack @a1, frame.op
			t0 = shir.SH_OP_LOAD_BINDLESS_U32
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = shir.SH_FLG_NONUNIFORM
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			t0 = 2
			mem32[a1 + shir.ShaderIrOp2.dst] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.src0] = t0:32
			t0 = 1
			mem32[a1 + shir.ShaderIrOp2.src1] = t0:32
			t0 = 0
			mem32[a1 + shir.ShaderIrOp2.imm32] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			addr_stack @a1, frame.op
			t0 = shir.SH_OP_END
			mem16[a1 + shir.ShaderIrOp2.op] = t0:32
			t0 = 0
			mem16[a1 + shir.ShaderIrOp2.flags] = t0:32
			addr_stack @a0, frame.ir2
			invoke shir.emit_v2

			addr_stack @a0, frame.ir2
			addr.near @a1, out_buf
			movi @a2, 8192
			addr_stack @a3, frame.art
			invoke dxil.lower_sm66
			if r0 <=s 0 then
				a0 = 1
				invoke osproc.exit
			end
			// Verify DXBC magic + SFI0 SM 6.6 ResourceDescriptorHeap bit (1 << 21)
			addr.near @a0, out_buf
			t0:32 = mem32[a0]
			movi @a1, 0x43425844
			if t0 ~= a1 then
				a0 = 2
				invoke osproc.exit
			end
			a1:32 = mem32[a0 + 32]      // SFI0 chunk offset
			a0 += a1
			t0 = mem64[a0 + 8]          // SFI0 flags
			movi @a2, 1 << 21
			t0 &= a2
			if t0 == 0 then
				a0 = 3
				invoke osproc.exit
			end
			a0 = 42
			invoke osproc.exit
		end
	end

emit shir.text
emit dxil.text
emit osproc.text
align 4096
text_end:
align 8
ops_buf: fill 16 * 20, 0
out_buf: fill 8192, 0
file_end:
EOF

"$KY" build --target sysv_x64 "$TMP/rt_dxil.asm" -o "$TMP/rt_x64"
"$KY" build --target aapcs64 "$TMP/rt_dxil.asm" -o "$TMP/rt_a64"
chmod +x "$TMP/rt_x64" "$TMP/rt_a64"
set +e
run_x64 "$TMP/rt_x64"; rc_x64=$?
run_a64 "$TMP/rt_a64"; rc_a64=$?
set -e
if [ "$rc_x64" -ne 42 ] || [ "$rc_a64" -ne 42 ]; then
	echo "FAIL: DXIL SM 6.6 runtime failed (x64=$rc_x64, a64=$rc_a64)"
	exit 1
fi
echo "  PASS: SM 6.6 bindless DXIL runtime verified on sysv_x64 & aapcs64 (rc=42)"
echo "=== ALL ISSUE #169 DXIL BACKEND TESTS PASSED ==="
