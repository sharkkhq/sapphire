#!/usr/bin/env bash
set -euo pipefail
ulimit -c 0 2>/dev/null || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tests/test_common.sh"
cd "$ROOT"
TMP="$(mktemp -d /tmp/opencode/test_std_mex_vextra.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

./sapphire check --target sysv_x64,aapcs64 --contracts --failures-only --check-unemitted std/scene/mex.hydro

cat > "$TMP/suite.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/mem.hydro" as smem
import "std/crypto/blake3.hydro" as blake3
import "std/math/f16.hydro" as half
import "std/scene/mex.hydro" as mex

region text

function put16(p: *u8, off: usize, value: u16)
    p[off] = (value & 0xFF) as u8
    p[off + 1] = (value >> 8) as u8
end

function put32(p: *u8, off: usize, value: u32)
    put16(p, off, (value & 0xFFFF) as u16)
    put16(p, off + 2, (value >> 16) as u16)
end

function get32(p: *const u8, off: usize): u32
    return (p[off] as u32) | ((p[off + 1] as u32) << 8) | ((p[off + 2] as u32) << 16) | ((p[off + 3] as u32) << 24)
end

function reseal(p: *u8, n: usize)
    local hdr: mex.MexHeader
    local _p = smem.copy((&hdr) as *u8, p, sizeof(mex.MexHeader))
    blake3.hash(((p as usize) + 128) as *const u8, n - 128, &hdr.payload_blake3[0], 32)
    hdr.header_crc32c = mex.mex_header_crc32c(&hdr)
    _p = smem.copy(p, (&hdr) as *const u8, sizeof(mex.MexHeader))
end

function fixture(p: *u8, cap: usize, flags: u32, stride: u32, count: u32, present: bool): usize
    local opts: mex.MexBuildOpts
    local _p = smem.zero((&opts) as *u8, sizeof(mex.MexBuildOpts))
    opts.kind = mex.MEX_KIND_MESH
    opts.flags = mex.MEX_HDR_F_STATIC_MESH
    opts.vertex_count = count
    opts.vchunk_count = 0
    if count > 0 then opts.vchunk_count = 1 end
    local ch: mex.MexVertexChunk
    _p = smem.zero((&ch) as *u8, sizeof(mex.MexVertexChunk))
    ch.vertex_count = count
    local pos: [3]mex.MexVpos
    _p = smem.zero((&pos[0]) as *u8, sizeof(mex.MexVpos) * 3)
    pos[0].xy_u16x2 = 0
    pos[1].xy_u16x2 = 1
    pos[2].xy_u16x2 = 2
    local secs: [3]mex.MexBuildSection
    _p = smem.zero((&secs[0]) as *u8, sizeof(mex.MexBuildSection) * 3)
    secs[0].kind = mex.MEX_SEC_VCHUNKS
    secs[0].data = (&ch) as *const u8
    secs[0].byte_len = (opts.vchunk_count as u64) * 32
    secs[0].elem_count = opts.vchunk_count
    secs[0].elem_stride = sizeof(mex.MexVertexChunk) as u32
    secs[1].kind = mex.MEX_SEC_VPOS
    secs[1].data = (&pos[0]) as *const u8
    secs[1].byte_len = (count as u64) * 8
    secs[1].elem_count = count
    secs[1].elem_stride = 8
    local payload: [128]u8
    _p = smem.zero(&payload[0], 128)
    local v: u32 = 0
    while v < count do
        local base: usize = (v as usize) * (stride as usize)
        if (flags & mex.MEX_SEC_F_VEXTRA_SWAY) ~= 0 then
            put32(&payload[0], base, 0x3F800000 + v * 0x00800000)
            put32(&payload[0], base + 4, 0xC0000000 - v * 0x00800000)
            base += 8
        end
        if (flags & (mex.MEX_SEC_F_VEXTRA_UV4_F32 | mex.MEX_SEC_F_VEXTRA_UV4_F16)) ~= 0 then
            local j: u32 = 0
            while j < 8 do
                local value: u32 = 0x3F000000 + (v * 8 + j) * 0x00800000
                if j == 1 then value = 0xBF000000 - v * 0x00800000 end
                if j == 2 then value = 0 end
                if j == 3 then value = 0x80000000 end
                if j == 4 then value = 0x3F400000 end
                if j == 5 then value = 0x3E800000 end
                if j == 6 then value = 0x38800000 end
                if j == 7 then value = 0x3F800000 + v * 0x00800000 end
                if (flags & mex.MEX_SEC_F_VEXTRA_UV4_F16) ~= 0 then
                    put16(&payload[0], base + (j as usize) * 2, half.f32_to_f16_bits(value))
                else
                    put32(&payload[0], base + (j as usize) * 4, value)
                end
                j += 1
            end
        end
        v += 1
    end
    local nsec: u32 = 2
    if present then
        secs[2].kind = mex.MEX_SEC_VEXTRA
        secs[2].flags = flags
        secs[2].data = &payload[0]
        secs[2].byte_len = (count as u64) * (stride as u64)
        secs[2].elem_count = count
        secs[2].elem_stride = stride
        nsec = 3
    end
    local n, rc = mex.mex_build_mexb(&opts, &secs[0], nsec, p, cap)
    if rc ~= mex.MEX_OK then return 0 end
    return n
end

function expected(v: u32, j: u32): u32
    local value: u32 = 0x3F000000 + (v * 8 + j) * 0x00800000
    if j == 1 then value = 0xBF000000 - v * 0x00800000 end
    if j == 2 then value = 0 end
    if j == 3 then value = 0x80000000 end
    if j == 4 then value = 0x3F400000 end
    if j == 5 then value = 0x3E800000 end
    if j == 6 then value = 0x38800000 end
    if j == 7 then value = 0x3F800000 + v * 0x00800000 end
    return value
end

function uv_equal(p: *const u8, v: u32, j: u32): bool
    return get32(p, ((v * 8 + j) as usize) * 4) == expected(v, j)
end

function check_layout(p: *u8, n: usize, flags: u32, stride: u32): i32
    local view: mex.VextraView
    local rc: i32 = mex.mex_vextra_view(p, n, &view)
    if rc ~= mex.MEX_OK then return 10 end
    if view.vertex_count ~= 3 or view.stride ~= stride or view.byte_len ~= (3 * stride) as u64 then return 11 end
    local d: mex.MexSectionDesc
    rc = mex.mex_find_section(p, n, mex.MEX_SEC_VEXTRA, &d)
    if rc ~= mex.MEX_OK or view.data ~= ((p as usize) + (d.byte_off as usize)) as *const u8 then return 12 end
    local sway: bool = (flags & mex.MEX_SEC_F_VEXTRA_SWAY) ~= 0
    local uv: bool = (flags & (mex.MEX_SEC_F_VEXTRA_UV4_F32 | mex.MEX_SEC_F_VEXTRA_UV4_F16)) ~= 0
    local f32: bool = (flags & mex.MEX_SEC_F_VEXTRA_UV4_F32) ~= 0
    if sway and view.sway_offset ~= 0 then return 13 end
    if not sway and view.sway_offset ~= mex.MEX_VEXTRA_OFFSET_NONE then return 14 end
    if uv then
        if sway and view.uv4_offset ~= 8 then return 15 end
        if not sway and view.uv4_offset ~= 0 then return 16 end
        if f32 and view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_F32 then return 17 end
        if not f32 and view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_F16 then return 18 end
    elseif view.uv4_offset ~= mex.MEX_VEXTRA_OFFSET_NONE or view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_NONE then
        return 19
    end
    local borrowed: *const f32 = mex.mex_vextra_borrow_uv4(&view)
    if uv and f32 and not sway then
        if borrowed as *const u8 ~= view.data then return 20 end
        if get32(borrowed as *const u8, 0) ~= expected(0, 0) then return 21 end
        put32(p, (d.byte_off as usize) + 4, 0x40000000)
        if get32(borrowed as *const u8, 4) ~= 0x40000000 then return 22 end
        put32(p, (d.byte_off as usize) + 4, expected(0, 1))
    elseif borrowed ~= (0 as *const f32) then
        return 23
    end
    local u: [25]u32
    local s: [7]u32
    local _p = smem.set((&u[0]) as *u8, 0xA5, 100)
    _p = smem.set((&s[0]) as *u8, 0xA5, 28)
    local rc2: i32 = 0
    if sway and uv then
        rc2 = mex.mex_vextra_unpack(&view, &s[0] as *f32, 5, &u[0] as *f32, 24)
        if rc2 ~= mex.MEX_ERR_NOSPACE then return 24 end
    end
    if u[0] ~= 0xA5A5A5A5 or s[0] ~= 0xA5A5A5A5 then return 25 end
    if uv then
        rc2 = mex.mex_vextra_unpack_uv4(&view, &u[0] as *f32, 23)
        if rc2 ~= mex.MEX_ERR_NOSPACE or u[0] ~= 0xA5A5A5A5 then return 26 end
    end
    if sway then
        rc2 = mex.mex_vextra_unpack_sway(&view, &s[0] as *f32, 5)
        if rc2 ~= mex.MEX_ERR_NOSPACE or s[0] ~= 0xA5A5A5A5 then return 27 end
    end
    if uv and sway then
        rc2 = mex.mex_vextra_unpack(&view, &s[0] as *f32, 6, &u[0] as *f32, 23)
        if rc2 ~= mex.MEX_ERR_NOSPACE or s[0] ~= 0xA5A5A5A5 or u[0] ~= 0xA5A5A5A5 then return 28 end
        rc2 = mex.mex_vextra_unpack(&view, &s[0] as *f32, 6, &u[0] as *f32, 24)
        if rc2 ~= mex.MEX_OK then return 29 end
    elseif uv then
        rc2 = mex.mex_vextra_unpack_uv4(&view, &u[0] as *f32, 24)
        if rc2 ~= mex.MEX_OK then return 30 end
        rc2 = mex.mex_vextra_unpack_sway(&view, &s[0] as *f32, 6)
        if rc2 ~= mex.MEX_ERR_ABSENT then return 31 end
    else
        rc2 = mex.mex_vextra_unpack_sway(&view, &s[0] as *f32, 6)
        if rc2 ~= mex.MEX_OK then return 32 end
        rc2 = mex.mex_vextra_unpack_uv4(&view, &u[0] as *f32, 24)
        if rc2 ~= mex.MEX_ERR_ABSENT then return 33 end
    end
    if u[24] ~= 0xA5A5A5A5 or s[6] ~= 0xA5A5A5A5 then return 34 end
    local v: u32 = 0
    while v < 3 do
        if sway then
            if s[v * 2] ~= 0x3F800000 + v * 0x00800000 then return 35 end
            if s[v * 2 + 1] ~= 0xC0000000 - v * 0x00800000 then return 36 end
        end
        if uv then
            local j: u32 = 0
            while j < 8 do
                if not uv_equal((&u[0]) as *const u8, v, j) then return 37 end
                j += 1
            end
        end
        v += 1
    end
    return 0
end

function desc(p: *u8, index: usize): *u8
    return ((p as usize) + 128 + index * 32) as *u8
end

function invalid(p: *u8, n: usize): i32
    local view: mex.VextraView
    local rc: i32 = mex.mex_vextra_view(p, n, &view)
    if rc ~= mex.MEX_ERR_INVAL or view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_MALFORMED or view.data ~= (0 as *const u8) then return 1 end
    if mex.mex_vextra_borrow_uv4(&view) ~= (0 as *const f32) then return 2 end
    if mex.mex_vextra_unpack_uv4(&view, 0 as *f32, 0) ~= mex.MEX_ERR_INVAL then return 3 end
    return 0
end

export function run(arena: *u8): i32
    local p: *u8 = ((arena as usize) + 1) as *u8
    local cap: usize = 4096
    local n: usize = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK then return 1 end
    if check_layout(p, n, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32) ~= 0 then return 2 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    local f32_view: mex.VextraView
    local f32_out: [24]u32
    if mex.mex_vextra_view(p, n, &f32_view) ~= mex.MEX_OK or mex.mex_vextra_unpack_uv4(&f32_view, (&f32_out[0]) as *f32, 24) ~= mex.MEX_OK then return 23 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F16, 16, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK or check_layout(p, n, mex.MEX_SEC_F_VEXTRA_UV4_F16, 16) ~= 0 then return 3 end
    local f16_out: [24]u32
    if mex.mex_vextra_view(p, n, &f32_view) ~= mex.MEX_OK or mex.mex_vextra_unpack_uv4(&f32_view, (&f16_out[0]) as *f32, 24) ~= mex.MEX_OK then return 24 end
    if not smem.eq((&f32_out[0]) as *const u8, (&f16_out[0]) as *const u8, 96) then return 25 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_SWAY | mex.MEX_SEC_F_VEXTRA_UV4_F16, 24, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK or check_layout(p, n, mex.MEX_SEC_F_VEXTRA_SWAY | mex.MEX_SEC_F_VEXTRA_UV4_F16, 24) ~= 0 then return 4 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_SWAY | mex.MEX_SEC_F_VEXTRA_UV4_F32, 40, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK or check_layout(p, n, mex.MEX_SEC_F_VEXTRA_SWAY | mex.MEX_SEC_F_VEXTRA_UV4_F32, 40) ~= 0 then return 5 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_SWAY, 8, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK or check_layout(p, n, mex.MEX_SEC_F_VEXTRA_SWAY, 8) ~= 0 then return 6 end
    n = fixture(p, cap, 0, 0, 3, false)
    local view: mex.VextraView
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK then return 7 end
    if mex.mex_vextra_view(p, n, &view) ~= mex.MEX_ERR_ABSENT or view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_NONE or view.data ~= (0 as *const u8) then return 8 end
    if mex.mex_vextra_unpack_uv4(&view, 0 as *f32, 0) ~= mex.MEX_ERR_ABSENT then return 9 end
    n = fixture(p, cap, 0, 8, 3, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK then return 10 end
    if mex.mex_vextra_view(p, n, &view) ~= mex.MEX_ERR_UNSUPPORTED or view.uv4_encoding ~= mex.MEX_VEXTRA_UV4_UNSUPPORTED or view.data ~= (0 as *const u8) or view.sway_offset ~= mex.MEX_VEXTRA_OFFSET_NONE then return 11 end
    if mex.mex_vextra_borrow_uv4(&view) ~= (0 as *const f32) or mex.mex_vextra_unpack_sway(&view, 0 as *f32, 0) ~= mex.MEX_ERR_UNSUPPORTED then return 12 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    local d: *u8 = desc(p, 2)
    put32(d, 4, mex.MEX_SEC_F_VEXTRA_UV4_F32 | mex.MEX_SEC_F_VEXTRA_UV4_F16)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 13 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 2)
    put32(d, 28, 16)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 14 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_SWAY | mex.MEX_SEC_F_VEXTRA_UV4_F16, 24, 3, true)
    d = desc(p, 2)
    put32(d, 28, 16)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 15 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 2)
    put32(d, 16, 95)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 16 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 2)
    put32(d, 24, 2)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 17 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 2)
    put32(d, 8, (n as u32) + 1)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 18 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    if invalid(p, n - 1) ~= 0 then return 19 end
    put32(p, 0x20, (n - 1) as u32)
    local hdr: mex.MexHeader
    local _p = smem.copy((&hdr) as *u8, p, sizeof(mex.MexHeader))
    hdr.payload_bytes -= 1
    _p = smem.copy(p, (&hdr) as *const u8, sizeof(mex.MexHeader))
    reseal(p, n - 1)
    if mex.mex_validate_mexb(p, n - 1, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n - 1) ~= 0 then return 26 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 2)
    put32(d, 4, mex.MEX_SEC_F_VEXTRA_UV4_F32 | 0x80000000)
    reseal(p, n)
    if mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_ERR_INVAL or invalid(p, n) ~= 0 then return 27 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 3, true)
    d = desc(p, 1)
    put32(d, 0, mex.MEX_SEC_VATTR)
    reseal(p, n)
    if invalid(p, n) ~= 0 then return 28 end
    n = fixture(p, cap, 0, 0, 3, true)
    d = desc(p, 2)
    put32(d, 16, 1)
    put32(p, 0x20, (n + 1) as u32)
    put32(p, 0x38, (n + 1 - 224) as u32)
    reseal(p, n + 1)
    if mex.mex_validate_mexb(p, n + 1, 0 as *u8, 0) ~= mex.MEX_OK or mex.mex_vextra_view(p, n + 1, &view) ~= mex.MEX_ERR_UNSUPPORTED then return 29 end
    n = fixture(p, cap, 0, 8, 3, true)
    d = desc(p, 2)
    put32(d, 16, 23)
    reseal(p, n)
    if invalid(p, n) ~= 0 then return 30 end
    n = fixture(p, cap, mex.MEX_SEC_F_VEXTRA_UV4_F32, 32, 0, true)
    if n == 0 or mex.mex_validate_mexb(p, n, 0 as *u8, 0) ~= mex.MEX_OK or mex.mex_vextra_view(p, n, &view) ~= mex.MEX_OK then return 20 end
    if view.stride ~= 32 or view.vertex_count ~= 0 or mex.mex_vextra_unpack_uv4(&view, 0 as *f32, 0) ~= mex.MEX_OK then return 21 end
    if mex.mex_vextra_view(0 as *const u8, 0, &view) ~= mex.MEX_ERR_INVAL or mex.mex_vextra_view(p, n, 0 as *mex.VextraView) ~= mex.MEX_ERR_INVAL then return 22 end
    return 0
end
end
HYDRO
./hydro compile --reproducible "$TMP/suite.hydro" -o "$TMP/suite.asm"
cat > "$TMP/main.asm" <<'EOF'
import "std/host_exe.asm" as host
import "std/mem.hydro" as smem
import "std/math/f16.hydro" as half
import "std/hash/crc32c.hydro" as crc32c
import "std/crypto/blake3.hydro" as blake3
import "std/scene/mex.hydro" as mex
import "std/scene/mex_mat.hydro" as mmat
import "./suite.asm" as suite
pin rt @ sysv_x64:r15, aapcs64:x28
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)
main:
    do
        let a0 @ abi.arg0, result @ abi.ret0
        frame save abi.lr, align 16
            addr @a0, arena
            invoke suite.run
            a0 := result
        end
        ret
    end
emit smem.text
emit half.text
emit crc32c.text
emit blake3.text
emit mmat.text
emit mex.text
emit suite.text
emit crc32c.rodata
text_end:
align host.PAGE_SIZE
data_start:
data_end:
region bss, address=data_end
arena: reserve u8[8192], align=16
mem_end:
end
EOF
for target in sysv_x64 aapcs64; do
    ./sapphire build --target "$target" "$TMP/main.asm" -o "$TMP/$target"
    chmod +x "$TMP/$target"
done
run_x64 "$TMP/sysv_x64"
run_a64 "$TMP/aapcs64"
echo 'PASS: MEX VEXTRA view/borrow/unpack and adversarial layout (sysv_x64 + aapcs64)'
