#!/usr/bin/env python3
"""Pareto benchmark for Corphish (CRPH) v1.0 vs host compressors (lz4, zstd, gzip, bzip2, brotli, xz)."""

import math
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import time

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SAPPHIRE = os.path.join(REPO_ROOT, "sapphire")
TMP_BASE = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else tempfile.gettempdir()

BENCH_ASM = r"""
import "std/elf64_exe.asm" as elf_exe
import "std/abi/linux.asm" as sys
import "std/compress/corphish.hydro" as crph

BASE = 0x400000
org BASE

IN_CAP      = 2097152
COMP_CAP    = 2359296
OUT_CAP     = 2097152
SCRATCH_CAP = 4194304
BSS_TOTAL   = IN_CAP + COMP_CAP + OUT_CAP + SCRATCH_CAP

emit elf_exe.wx(entry=_start, text_end=file_end, mem_end=bss_base + BSS_TOTAL)

emit crph.rodata
emit crph.text

_parse_dec:
	do
		let s_in @ abi.arg0, s @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		s := s_in
		r0 = 0
		if s == 0 then
			ret
		end
		while s ~= 0 do
			t0 = mem8[s]
			if t0 <u 48 then
				break
			end
			if t0 >u 57 then
				break
			end
			t1 := r0
			t1 <<= 3
			r0 <<= 1
			r0 += t1
			t0 -= 48
			r0 += t0
			s += 1
		end
		ret
	end

_read_all:
	do
		let buf_in @ abi.arg0, cap_in @ abi.arg1
		let buf @ abi.s0, cap @ abi.s1, total @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			cap := cap_in
			total = 0
			while total <u cap do
				a0 = 0
				a1 := buf
				a1 += total
				a2 := cap
				a2 -= total
				sys_trap sys.SYS_READ
				if r0 <=s 0 then
					break
				end
				total += r0
			end
			r0 := total
		end
		ret
	end

_write_all:
	do
		let buf_in @ abi.arg0, len_in @ abi.arg1
		let buf @ abi.s0, len @ abi.s1, off @ abi.s2
		let r0 @ abi.ret0
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2

		frame save abi.s0, abi.s1, abi.s2, align 16
			buf := buf_in
			len := len_in
			off = 0
			while off <u len do
				a0 = 1
				a1 := buf
				a1 += off
				a2 := len
				a2 -= off
				sys_trap sys.SYS_WRITE
				if r0 <=s 0 then
					break
				end
				off += r0
			end
		end
		ret
	end

_now_ns:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		frame locals(ts: u64[2]), align 16
			a0 = 1
			addr_stack @a1, frame.ts
			sys_trap sys.SYS_CLOCK_GETTIME
			r0 = mem64[stack + frame.ts]
			movi @t0, 1000000000
			r0 *= t0
			t0 = mem64[stack + frame.ts + 8]
			r0 += t0
		end
		ret
	end

_memeq:
	do
		let p1 @ abi.arg0, p2 @ abi.arg1, len @ abi.arg2
		let i @ abi.t0, c1 @ abi.t1, c2 @ abi.arg3, r0 @ abi.ret0
		i = 0
		while i <u len do
			c1 = mem8[p1 + i]
			c2 = mem8[p2 + i]
			if c1 ~= c2 then
				r0 = 0
				ret
			end
			i += 1
		end
		r0 = 1
		ret
	end

_exit:
	do
		sys_trap sys.SYS_EXIT
	end

_start:
	do
		let argc @ abi.s0, argv @ abi.s1, in_len @ abi.s2, comp_len @ abi.s3, base @ abi.s4
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1

		if_abi sysv_x64
			mov rbx, qword [rsp]
			lea rbp, [rsp + 8]
		elseif_abi aapcs64
			ldr x19, [sp]
			add x20, sp, 8
		end

		if argc <u 9 then
			a0 = 1
			invoke _exit
		end

		frame save abi.lr, locals(ep: u8[72], dp: u8[48], tier: u64, effort: u64, flg: u64, qlog: u64, fmode: u64, lam: u64, enc_it: u64, dec_it: u64, t_start: u64, iter: u64, out_rec: u64[3]), align 16
			addr.near @base, bss_base

			a0 = mem64[argv + 8]
			invoke _parse_dec
			mem64[stack + frame.tier] = r0
			a0 = mem64[argv + 16]
			invoke _parse_dec
			mem64[stack + frame.effort] = r0
			a0 = mem64[argv + 24]
			invoke _parse_dec
			mem64[stack + frame.flg] = r0
			a0 = mem64[argv + 32]
			invoke _parse_dec
			mem64[stack + frame.qlog] = r0
			a0 = mem64[argv + 40]
			invoke _parse_dec
			mem64[stack + frame.fmode] = r0
			a0 = mem64[argv + 48]
			invoke _parse_dec
			mem64[stack + frame.lam] = r0
			a0 = mem64[argv + 56]
			invoke _parse_dec
			mem64[stack + frame.enc_it] = r0
			a0 = mem64[argv + 64]
			invoke _parse_dec
			mem64[stack + frame.dec_it] = r0

			a0 := base
			movi @a1, IN_CAP
			invoke _read_all
			in_len := r0

			// Populate EncParams
			addr_stack @a0, frame.ep
			mem64[a0 + crph.CorphishEncParams.src] = base
			mem64[a0 + crph.CorphishEncParams.src_len] = in_len
			t0 := base
			movi @t1, IN_CAP
			t0 += t1
			mem64[a0 + crph.CorphishEncParams.dst] = t0
			movi @t1, COMP_CAP
			mem64[a0 + crph.CorphishEncParams.dst_cap] = t1
			t0 := base
			movi @t1, IN_CAP + COMP_CAP + OUT_CAP
			t0 += t1
			mem64[a0 + crph.CorphishEncParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[a0 + crph.CorphishEncParams.scratch_len] = t1
			t0 = mem64[stack + frame.tier]
			mem32[a0 + crph.CorphishEncParams.tier] = t0
			t0 = mem64[stack + frame.effort]
			mem32[a0 + crph.CorphishEncParams.effort] = t0
			t0 = mem64[stack + frame.flg]
			mem32[a0 + crph.CorphishEncParams.flags] = t0
			t0 = mem64[stack + frame.qlog]
			mem32[a0 + crph.CorphishEncParams.quantum_log] = t0
			t0 = mem64[stack + frame.fmode]
			mem32[a0 + crph.CorphishEncParams.facade_mode] = t0
			t0 = mem64[stack + frame.lam]
			mem32[a0 + crph.CorphishEncParams.lambda] = t0

			// Warmup compress
			invoke crph.compress
			if r1 == 0 then
				a0 = 2
				invoke _exit
			end
			comp_len := r0
			mem64[stack + frame.out_rec] = comp_len

			// Populate DecParams
			addr_stack @a0, frame.dp
			t0 := base
			movi @t1, IN_CAP
			t0 += t1
			mem64[a0 + crph.CorphishDecParams.src] = t0
			mem64[a0 + crph.CorphishDecParams.src_len] = comp_len
			t0 := base
			movi @t1, IN_CAP + COMP_CAP
			t0 += t1
			mem64[a0 + crph.CorphishDecParams.dst] = t0
			movi @t1, OUT_CAP
			mem64[a0 + crph.CorphishDecParams.dst_cap] = t1
			t0 := base
			movi @t1, IN_CAP + COMP_CAP + OUT_CAP
			t0 += t1
			mem64[a0 + crph.CorphishDecParams.scratch] = t0
			movi @t1, SCRATCH_CAP
			mem64[a0 + crph.CorphishDecParams.scratch_len] = t1

			// Warmup decompress + exact verification
			invoke crph.decompress
			if r1 == 0 then
				a0 = 3
				invoke _exit
			end
			if r0 ~= in_len then
				a0 = 4
				invoke _exit
			end
			a0 := base
			a1 := base
			movi @t1, IN_CAP + COMP_CAP
			a1 += t1
			a2 := in_len
			invoke _memeq
			if r0 == 0 then
				a0 = 4
				invoke _exit
			end

			// Timed compress loop
			invoke _now_ns
			mem64[stack + frame.t_start] = r0
			t0 = 0
			mem64[stack + frame.iter] = t0
			t0 = 1
			while t0 ~= 0 do
				t0 = mem64[stack + frame.iter]
				t1 = mem64[stack + frame.enc_it]
				if t0 >=u t1 then
					break
				end
				t0 += 1
				mem64[stack + frame.iter] = t0
				addr_stack @a0, frame.ep
				invoke crph.compress
				if r1 == 0 then
					a0 = 2
					invoke _exit
				end
				t0 = 1
			end
			invoke _now_ns
			t0 = mem64[stack + frame.t_start]
			r0 -= t0
			mem64[stack + frame.out_rec + 8] = r0

			// Timed decompress loop
			invoke _now_ns
			mem64[stack + frame.t_start] = r0
			t0 = 0
			mem64[stack + frame.iter] = t0
			t0 = 1
			while t0 ~= 0 do
				t0 = mem64[stack + frame.iter]
				t1 = mem64[stack + frame.dec_it]
				if t0 >=u t1 then
					break
				end
				t0 += 1
				mem64[stack + frame.iter] = t0
				addr_stack @a0, frame.dp
				invoke crph.decompress
				if r1 == 0 then
					a0 = 3
					invoke _exit
				end
				t0 = 1
			end
			invoke _now_ns
			t0 = mem64[stack + frame.t_start]
			r0 -= t0
			mem64[stack + frame.out_rec + 16] = r0

			addr_stack @a0, frame.out_rec
			a1 = 24
			invoke _write_all
			a0 = 0
			invoke _exit
		end
	end

file_end:
align 0x1000
bss_base:
"""


def build_bench_binary(work_dir: str) -> str:
    asm_path = os.path.join(work_dir, "bench_corphish.asm")
    bin_path = os.path.join(work_dir, "bench_corphish")
    with open(asm_path, "w") as f:
        f.write(BENCH_ASM)
    subprocess.run(
        [SAPPHIRE, "build", "--target", "sysv_x64", asm_path, "-o", bin_path],
        cwd=REPO_ROOT,
        check=True,
    )
    os.chmod(bin_path, 0o755)
    return bin_path


def make_corpus():
    items = []
    for rel in ("src/core_decl.asm", "sapphire", "std/manifest.toml"):
        p = os.path.join(REPO_ROOT, rel)
        with open(p, "rb") as f:
            items.append((rel, f.read()))

    # Synthetic 256x256 RGBA8 image (262,144 B): smooth sky/terrain gradient + procedural detail
    rgba = bytearray(256 * 256 * 4)
    for y in range(256):
        for x in range(256):
            idx = (y * 256 + x) * 4
            r = (x + (y >> 1) + ((x ^ y) & 15)) & 0xFF
            g = (y + ((x * 3) >> 2) + (((x + y) >> 2) & 7)) & 0xFF
            b = (200 - (y >> 1) + ((x & 31) >> 2)) & 0xFF
            a = 255
            rgba[idx] = r
            rgba[idx + 1] = g
            rgba[idx + 2] = b
            rgba[idx + 3] = a
    rgba_bytes = bytes(rgba)
    items.append(("synth_rgba8", rgba_bytes))

    # Synthetic BC1 texture (262,144 B = 32,768 8-byte blocks)
    bc1 = bytearray()
    for i in range(32768):
        bx = i & 127
        by = i >> 7
        c0 = ((bx >> 2) & 0x1F) | (((by >> 2) & 0x3F) << 5) | ((((bx + by) >> 3) & 0x1F) << 11)
        c1 = (c0 + 0x0841) & 0xFFFF
        sel = ((bx * 0x11111111) ^ (by * 0x05050505) ^ ((i & 7) << 3)) & 0xFFFFFFFF
        bc1 += struct.pack("<HHI", c0, c1, sel)
    bc1_bytes = bytes(bc1)
    items.append(("synth_bc1", bc1_bytes))

    # Mixed bundle (all 5 combined)
    mixed = b"".join(d for _, d in items)
    items.append(("mixed_bundle", mixed))
    return items


def bench_corphish_one(bin_path, data, tier, effort, flags, qlog, facade, lam, enc_iters, dec_iters):
    cmd = [
        bin_path,
        str(tier),
        str(effort),
        str(flags),
        str(qlog),
        str(facade),
        str(lam),
        str(enc_iters),
        str(dec_iters),
    ]
    res = subprocess.run(cmd, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if res.returncode != 0 or len(res.stdout) != 24:
        raise RuntimeError(f"bench_corphish failed rc={res.returncode} tier={tier} eff={effort}")
    comp_len, enc_ns, dec_ns = struct.unpack("<QQQ", res.stdout)
    raw = len(data)
    enc_mbs = (raw * enc_iters) / (enc_ns / 1e9) / (1024 * 1024) if enc_ns > 0 else 0.0
    dec_mbs = (raw * dec_iters) / (dec_ns / 1e9) / (1024 * 1024) if dec_ns > 0 else 0.0
    return comp_len, enc_mbs, dec_mbs


def bench_host_tool(name, enc_cmd, dec_cmd, data, work_dir, repeats=3):
    in_path = os.path.join(work_dir, "in.bin")
    comp_path = os.path.join(work_dir, "comp.bin")
    out_path = os.path.join(work_dir, "out.bin")
    with open(in_path, "wb") as f:
        f.write(data)

    best_enc = float("inf")
    for _ in range(repeats):
        t0 = time.perf_counter()
        with open(in_path, "rb") as fin, open(comp_path, "wb") as fout:
            subprocess.run(enc_cmd, stdin=fin, stdout=fout, stderr=subprocess.DEVNULL, check=True)
        dt = time.perf_counter() - t0
        if dt < best_enc:
            best_enc = dt

    comp_len = os.path.getsize(comp_path)

    best_dec = float("inf")
    for _ in range(repeats):
        t0 = time.perf_counter()
        with open(comp_path, "rb") as fin, open(out_path, "wb") as fout:
            subprocess.run(dec_cmd, stdin=fin, stdout=fout, stderr=subprocess.DEVNULL, check=True)
        dt = time.perf_counter() - t0
        if dt < best_dec:
            best_dec = dt

    with open(out_path, "rb") as f:
        assert f.read() == data, f"Host tool {name} round-trip mismatch!"

    raw = len(data)
    enc_mbs = (raw / best_enc) / (1024 * 1024) if best_enc > 0 else 0.0
    dec_mbs = (raw / best_dec) / (1024 * 1024) if best_dec > 0 else 0.0
    return comp_len, enc_mbs, dec_mbs


def main():
    work_dir = tempfile.mkdtemp(prefix="bench_corphish_", dir=TMP_BASE)
    try:
        bin_path = build_bench_binary(work_dir)
        corpus = make_corpus()

        corphish_configs = [
            # (label, tier, effort, flags, qlog, facade, lam, enc_iters, dec_iters)
            ("AquaJet",      2, 1, 1, 17, 0,   0, 10, 40),
            ("WaterGun",     3, 3, 1, 17, 0,   0,  6, 25),
            ("ViceGrip-5",   4, 5, 1, 17, 0,   0,  3, 20),
            ("ViceGrip-9",   4, 9, 1, 17, 0,   0,  1, 20),
            ("CrabHammer-9", 5, 9, 1, 17, 0,   0,  1, 15),
            ("Endeavor",     6, 5, 1, 17, 255, 0,  1, 20),
        ]

        host_configs = []
        if shutil.which("lz4"):
            host_configs.append(("lz4",       ["lz4", "-1", "-c"],       ["lz4", "-d", "-c"]))
        if shutil.which("zstd"):
            host_configs.append(("zstd -1",   ["zstd", "-1", "-c"],      ["zstd", "-d", "-c"]))
            host_configs.append(("zstd -3",   ["zstd", "-3", "-c"],      ["zstd", "-d", "-c"]))
            host_configs.append(("zstd -19",  ["zstd", "-19", "-c"],     ["zstd", "-d", "-c"]))
        if shutil.which("gzip"):
            host_configs.append(("gzip",      ["gzip", "-6", "-c"],      ["gzip", "-d", "-c"]))
        if shutil.which("bzip2"):
            host_configs.append(("bzip2",     ["bzip2", "-9", "-c"],     ["bzip2", "-d", "-c"]))
        if shutil.which("brotli"):
            host_configs.append(("brotli -6", ["brotli", "-q", "6", "-c"], ["brotli", "-d", "-c"]))
        if shutil.which("xz"):
            host_configs.append(("xz",        ["xz", "-6", "-c"],        ["xz", "-d", "-c"]))

        for cname, data in corpus:
            raw = len(data)
            print(f"\n=== {cname} ({raw:,} bytes) ===")
            print(f"{'Codec':<14} {'Ratio (%)':>10} {'Comp Bytes':>12} {'Enc MB/s':>10} {'Dec MB/s':>10}")
            print("-" * 60)

            for label, tier, eff, flg, qlog, fac, lam, eit, dit in corphish_configs:
                # Scale iterations down for large inputs so benchmark finishes quickly
                scale = max(1, raw // 262144)
                e_it = max(1, eit // scale)
                d_it = max(4, dit // scale)
                clen, embs, dmbs = bench_corphish_one(
                    bin_path, data, tier, eff, flg, qlog, fac, lam, e_it, d_it
                )
                ratio = 100.0 * clen / raw
                print(f"{label:<14} {ratio:>9.2f}% {clen:>12,} {embs:>10.1f} {dmbs:>10.1f}")

            for label, enc_cmd, dec_cmd in host_configs:
                reps = 1 if (label in ("zstd -19", "xz") and raw > 500000) else 3
                clen, embs, dmbs = bench_host_tool(label, enc_cmd, dec_cmd, data, work_dir, repeats=reps)
                ratio = 100.0 * clen / raw
                print(f"{label:<14} {ratio:>9.2f}% {clen:>12,} {embs:>10.1f} {dmbs:>10.1f}")

        print("\nAll Corphish & host round-trips verified 100% byte-exact.")
    finally:
        shutil.rmtree(work_dir, ignore_errors=True)


if __name__ == "__main__":
    main()
