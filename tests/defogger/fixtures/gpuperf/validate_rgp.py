#!/usr/bin/env python3
"""Structural validator & Mesa RADV chunk-by-chunk comparator for RGP (.rgp) SQTT v1.6 files.
Test-only harness (zero runtime dependency for Defogger).
Matches Mesa src/amd/common/ac_rgp.c, ac_rgp_elf_object_pack.c, and ac_msgpack.c.
"""
import struct
import sys

MAGIC = 0x50303042
CHUNK_NAMES = {
    0: "ASIC_INFO",
    1: "SQTT_DESC",
    2: "SQTT_DATA",
    3: "API_INFO",
    4: "RESERVED",
    5: "QUEUE_EVENT_TIMINGS",
    6: "CLOCK_CALIBRATION",
    7: "CPU_INFO",
    8: "SPM_DB",
    9: "CODE_OBJECT_DATABASE",
    10: "CODE_OBJECT_LOADER_EVENTS",
    11: "PSO_CORRELATION",
    12: "INSTRUMENTATION_TABLE",
    128: "DERIVED_SPM_DB",
}


def decode_msgpack(buf, pos=0):
    b = buf[pos]
    pos += 1
    if b <= 0x7F:
        return b, pos
    if 0x80 <= b <= 0x8F:
        n = b & 0x0F
        d = {}
        for _ in range(n):
            k, pos = decode_msgpack(buf, pos)
            v, pos = decode_msgpack(buf, pos)
            d[k] = v
        return d, pos
    if 0x90 <= b <= 0x9F:
        n = b & 0x0F
        arr = []
        for _ in range(n):
            v, pos = decode_msgpack(buf, pos)
            arr.append(v)
        return arr, pos
    if 0xA0 <= b <= 0xBF:
        n = b & 0x1F
        return buf[pos:pos + n].decode("utf-8"), pos + n
    if b == 0xCC:
        return buf[pos], pos + 1
    if b == 0xCD:
        return struct.unpack_from(">H", buf, pos)[0], pos + 2
    if b == 0xCE:
        return struct.unpack_from(">I", buf, pos)[0], pos + 4
    if b == 0xCF:
        return struct.unpack_from(">Q", buf, pos)[0], pos + 8
    if b == 0xD9:
        n = buf[pos]
        return buf[pos + 1:pos + 1 + n].decode("utf-8"), pos + 1 + n
    if b == 0xDA:
        n = struct.unpack_from(">H", buf, pos)[0]
        return buf[pos + 2:pos + 2 + n].decode("utf-8"), pos + 2 + n
    if b == 0xDC:
        n = struct.unpack_from(">H", buf, pos)[0]
        pos += 2
        arr = []
        for _ in range(n):
            v, pos = decode_msgpack(buf, pos)
            arr.append(v)
        return arr, pos
    if b == 0xDE:
        n = struct.unpack_from(">H", buf, pos)[0]
        pos += 2
        d = {}
        for _ in range(n):
            k, pos = decode_msgpack(buf, pos)
            v, pos = decode_msgpack(buf, pos)
            d[k] = v
        return d, pos
    raise ValueError(f"Unsupported MsgPack opcode 0x{b:02x} at {pos - 1}")


def validate_code_object_elf(elf_bytes):
    assert len(elf_bytes) >= 64, "ELF too short"
    assert elf_bytes[:4] == b"\x7fELF", "bad ELF magic"
    assert elf_bytes[4] == 2 and elf_bytes[5] == 1, "expected ELF64 LSB"
    assert elf_bytes[7] == 65, f"expected ELFOSABI_AMDGPU_PAL (65), got {elf_bytes[7]}"
    e_type, e_machine, e_ver, _, _, e_shoff, e_flags, e_ehsize, _, _, e_shentsize, e_shnum, e_shstrndx = (
        struct.unpack_from("<HHIQQQIHHHHHH", elf_bytes, 16)
    )
    assert e_type == 1, f"expected ET_REL(1), got {e_type}"
    assert e_machine == 224, f"expected EM_AMDGPU(224), got {e_machine}"
    assert e_ver == 1
    assert e_shnum == 5 and e_shstrndx == 1 and e_shentsize == 64
    assert e_shoff + e_shnum * 64 <= len(elf_bytes)

    shdrs = []
    for i in range(e_shnum):
        shdrs.append(struct.unpack_from("<IIQQQQIIQQ", elf_bytes, e_shoff + i * 64))

    # shdr[1] = .strtab, shdr[2] = .text, shdr[3] = .symtab, shdr[4] = .note
    assert shdrs[1][1] == 3, "shdr[1] must be SHT_STRTAB"
    assert shdrs[2][1] == 1 and shdrs[2][5] > 0, "shdr[2] must be non-empty SHT_PROGBITS (.text)"
    assert shdrs[3][1] == 2 and shdrs[3][9] == 24, "shdr[3] must be SHT_SYMTAB"
    assert shdrs[4][1] == 7, "shdr[4] must be SHT_NOTE"

    note_off, note_sz = shdrs[4][4], shdrs[4][5]
    n_namesz, n_descsz, n_type = struct.unpack_from("<III", elf_bytes, note_off)
    assert n_type == 32, f"expected NT_AMDGPU_METADATA(32), got {n_type}"
    name = elf_bytes[note_off + 12:note_off + 12 + n_namesz]
    assert name == b"AMDGPU\x00", f"unexpected note name {name!r}"
    mp_off = note_off + 12 + ((n_namesz + 3) & ~3)
    mp_obj, _ = decode_msgpack(elf_bytes[mp_off:mp_off + n_descsz])
    assert mp_obj.get("amdpal.version") == [2, 1], f"bad amdpal.version: {mp_obj.get('amdpal.version')}"
    pipes = mp_obj.get("amdpal.pipelines", [])
    assert len(pipes) >= 1
    p0 = pipes[0]
    assert ".shaders" in p0 and ".hardware_stages" in p0 and ".internal_pipeline_hash" in p0
    return {
        "e_flags": e_flags,
        "text_size": shdrs[2][5],
        "pipeline_hash": p0[".internal_pipeline_hash"],
        "api": p0.get(".api"),
    }


def parse_rgp(path, strict_kdb=False):
    data = open(path, "rb").read()
    assert len(data) >= 56, f"RGP file too short: {len(data)}"
    hdr = struct.unpack_from("<IIIIi9i", data, 0)
    magic, v_maj, v_min, flags, chunk_off = hdr[:5]
    assert magic == MAGIC, f"bad magic 0x{magic:08x} != 0x{MAGIC:08x}"
    assert (v_maj, v_min) == (1, 6), f"expected v1.6, got v{v_maj}.{v_min}"
    assert chunk_off == 56, f"expected chunk_offset=56, got {chunk_off}"

    chunks = []
    asic = {}
    sqtt_descs = []
    sqtt_datas = []
    code_objs = []
    spm_info = None
    pos = chunk_off

    while pos < len(data):
        assert pos + 16 <= len(data), f"truncated chunk header at {pos}"
        chunk_id, minor, major, size, pad = struct.unpack_from("<IHHii", data, pos)
        ctype = chunk_id & 0xFF
        cidx = (chunk_id >> 8) & 0xFF
        assert size >= 16 and pos + size <= len(data), (
            f"invalid chunk size {size} at offset {pos} (file len {len(data)})"
        )
        if strict_kdb:
            assert pad == 0, f"non-zero chunk header padding {pad} at {pos}"
        cname = CHUNK_NAMES.get(ctype, f"UNKNOWN_{ctype}")
        chunks.append((ctype, cidx, major, minor, size, pos, cname))

        if ctype == 7:  # CPU_INFO
            assert size == 112 and (major, minor) == (0, 0)
            freq, clk, lcores, pcores, ram = struct.unpack_from("<QIIII", data, pos + 88)
            assert freq == 1000000000, f"bad cpu_timestamp_freq {freq}"
        elif ctype == 0:  # ASIC_INFO
            assert size == 768 and (major, minor) == (0, 5)
            a_flags, sclk, mclk = struct.unpack_from("<QQQ", data, pos + 16)
            dev_id, rev_id, vgpr, sgpr, se, cu_se, simd_cu, wf_simd = struct.unpack_from("<8i", data, pos + 40)
            gpu_type, gfxip = struct.unpack_from("<II", data, pos + 92)
            vram_sz = struct.unpack_from("<q", data, pos + 128)[0]
            vram_w, l2, l1, lds = struct.unpack_from("<4i", data, pos + 136)
            gpu_name = data[pos + 152:pos + 408].split(b"\x00", 1)[0].decode("ascii", "replace")
            ppc = struct.unpack_from("<f", data, pos + 416)[0]
            ts_freq, max_sclk, max_mclk = struct.unpack_from("<QQQ", data, pos + 424)
            mem_ops, mem_type, lds_gran = struct.unpack_from("<III", data, pos + 448)
            gl1, icache, scache, mall = struct.unpack_from("<4I", data, pos + 748)
            assert sclk > 0 and mclk > 0
            assert se >= 1 and cu_se >= 1 and simd_cu >= 1
            assert ts_freq > 0
            asic = {
                "flags": a_flags, "device_id": dev_id, "rev_id": rev_id,
                "vgprs_per_simd": vgpr, "sgprs_per_simd": sgpr,
                "se": se, "cu_per_se": cu_se, "simd_per_cu": simd_cu, "wf_per_simd": wf_simd,
                "gpu_type": gpu_type, "gfxip": gfxip, "vram_size": vram_sz,
                "vram_bus_width": vram_w, "l2": l2, "l1": l1, "lds": lds,
                "gpu_name": gpu_name, "prims_per_clock": ppc, "ts_freq": ts_freq,
                "mem_ops": mem_ops, "mem_type": mem_type, "lds_gran": lds_gran,
                "gl1": gl1, "icache": icache, "scache": scache, "mall": mall,
            }
        elif ctype == 3:  # API_INFO
            assert size == 560 and (major, minor) == (0, 2)
        elif ctype == 9:  # CODE_OBJECT_DATABASE
            assert (major, minor) == (0, 0)
            off, cflags, csz, rcnt = struct.unpack_from("<IIII", data, pos + 16)
            assert off == pos and csz == size and rcnt >= 1
            rpos = pos + 32
            for _ in range(rcnt):
                rsz = struct.unpack_from("<I", data, rpos)[0]
                rpos += 4
                assert rsz % 4 == 0 and rpos + rsz <= pos + size
                code_objs.append(validate_code_object_elf(data[rpos:rpos + rsz]))
                rpos += rsz
            assert rpos == pos + size
        elif ctype == 10:  # CODE_OBJECT_LOADER_EVENTS
            assert (major, minor) == (1, 0)
            off, cflags, rsz, rcnt = struct.unpack_from("<IIII", data, pos + 16)
            assert off == pos and rsz == 40 and size == 32 + rcnt * 40
        elif ctype == 11:  # PSO_CORRELATION
            assert (major, minor) == (0, 0)
            off, cflags, rsz, rcnt = struct.unpack_from("<IIII", data, pos + 16)
            assert off == pos and rsz == 88 and size == 32 + rcnt * 88
        elif ctype == 5:  # QUEUE_EVENT_TIMINGS
            assert (major, minor) == (1, 1)
            qi_cnt, qi_sz, qe_cnt, qe_sz = struct.unpack_from("<4I", data, pos + 16)
            assert qi_sz == qi_cnt * 24 and qe_sz == qe_cnt * 56
            assert size == 32 + qi_sz + qe_sz
        elif ctype == 6:  # CLOCK_CALIBRATION
            assert size == 40 and (major, minor) == (0, 0)
        elif ctype == 1:  # SQTT_DESC
            assert size == 32 and (major, minor) == (0, 2)
            se_idx, sqtt_ver, spec_v, api_v, cu_idx = struct.unpack_from("<iIhhi", data, pos + 16)
            assert spec_v == 1 and api_v == 5
            sqtt_descs.append((cidx, se_idx, sqtt_ver, cu_idx))
        elif ctype == 2:  # SQTT_DATA
            assert (major, minor) == (0, 0)
            d_off, d_sz = struct.unpack_from("<ii", data, pos + 16)
            assert d_off == pos + 24, f"SqttData.offset={d_off} != {pos + 24}"
            assert d_sz == size - 24
            sqtt_datas.append((cidx, d_sz))
        elif ctype == 8:  # SPM_DB
            assert (major, minor) == (2, 0)
            s_flags, pre_sz, n_ts, n_ci, ci_sz, s_int = struct.unpack_from("<6I", data, pos + 16)
            assert pre_sz == 40 and ci_sz == 20
            expected = 40 + n_ts * 8 + n_ci * 20 + n_ci * n_ts * 2
            assert size == expected, f"SPM_DB size {size} != expected {expected}"
            ts_list = struct.unpack_from(f"<{n_ts}Q", data, pos + 40)
            for i in range(1, len(ts_list)):
                assert ts_list[i] >= ts_list[i - 1], "SPM timestamps not monotonic"
            spm_info = {"num_timestamps": n_ts, "num_counters": n_ci, "interval": s_int}

        pos += size

    assert pos == len(data), f"trailing bytes: pos={pos} != len={len(data)}"
    if strict_kdb:
        types = {c[0] for c in chunks}
        for req in (7, 0, 3, 9, 10, 11, 5, 6, 1, 2):
            assert req in types, f"missing required chunk {CHUNK_NAMES[req]}"
        assert asic["gfxip"] == 9, f"expected GFX10.3 (9), got {asic['gfxip']}"
        assert all(d[2] == 7 for d in sqtt_descs), "expected SQTT_VERSION_2_4 (7)"
    return {
        "file_size": len(data),
        "chunks": chunks,
        "asic": asic,
        "sqtt_descs": sqtt_descs,
        "sqtt_datas": sqtt_datas,
        "code_objs": code_objs,
        "spm": spm_info,
    }


def main():
    args = sys.argv[1:]
    if not args:
        print("usage: validate_rgp.py <file.rgp> [--expect-spm] [--compare <mesa.rgp>]", file=sys.stderr)
        sys.exit(2)
    path = args[0]
    expect_spm = "--expect-spm" in args
    cmp_path = None
    if "--compare" in args:
        cmp_path = args[args.index("--compare") + 1]

    res = parse_rgp(path, strict_kdb=True)
    if expect_spm:
        assert res["spm"] is not None and res["spm"]["num_timestamps"] > 0, "expected non-empty SPM_DB"

    chunk_summary = ", ".join(f"{c[6]}(v{c[2]}.{c[3]},{c[4]}B)" for c in res["chunks"])
    print(f"RGP_VALID: {path} ({res['file_size']}B, {len(res['chunks'])} chunks: {chunk_summary})")
    print(f"  ASIC: {res['asic']['gpu_name']} dev=0x{res['asic']['device_id']:04x} "
          f"gfxip={res['asic']['gfxip']} SE={res['asic']['se']} CU/SE={res['asic']['cu_per_se']} "
          f"ts_freq={res['asic']['ts_freq']}Hz")
    if res["spm"]:
        print(f"  SPM_DB: {res['spm']['num_timestamps']} samples, {res['spm']['num_counters']} counters, "
              f"interval={res['spm']['interval']}")

    if cmp_path:
        mesa = parse_rgp(cmp_path, strict_kdb=False)
        kdb_by_type = {c[0]: (c[2], c[3]) for c in res["chunks"]}
        mesa_by_type = {c[0]: (c[2], c[3]) for c in mesa["chunks"]}
        common = sorted(set(kdb_by_type) & set(mesa_by_type))
        assert len(common) >= 8, f"too few common chunk types: {common}"
        for ct in common:
            assert kdb_by_type[ct] == mesa_by_type[ct], (
                f"chunk {CHUNK_NAMES[ct]} version mismatch: kdb={kdb_by_type[ct]} vs mesa={mesa_by_type[ct]}"
            )
        # Compare key ASIC hardware identity fields for same GPU
        for k in ("device_id", "gfxip", "se", "cu_per_se", "simd_per_cu", "wf_per_simd",
                  "vgprs_per_simd", "sgprs_per_simd", "gpu_type", "ts_freq"):
            assert res["asic"][k] == mesa["asic"][k], (
                f"ASIC.{k} mismatch: kdb={res['asic'][k]} vs mesa={mesa['asic'][k]}"
            )
        print(f"RGP_MESA_COMPARE_PASS: {len(common)} common chunk types match version/layout, "
              f"10/10 ASIC identity fields match Mesa RADV ({cmp_path})")


if __name__ == "__main__":
    main()
