#!/usr/bin/env python3
"""Exhaustive-ish verification of portable logical immediates (&=, |=, ~=, 64-bit & :32).

Checks a generated matrix of constants covering all 4 quadrants:
  1. Both AArch64-bitmask & x86-64 imm32 encodable -> ACCEPT, verify self == seed == llvm-mc
  2. AArch64-only encodable                         -> REJECT naming x86-64 (exact parity)
  3. x86-64-only encodable                          -> REJECT naming AArch64 (exact parity)
  4. Neither encodable                              -> REJECT naming x86-64 or AArch64 (exact parity)
"""

import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SELF = os.path.join(ROOT, "kyogre")
SEED = os.path.join(ROOT, "bootstrap", "kyogre")
LLVM_MC = shutil.which("llvm-mc")


def is_a64_bitmask(val: int, bits: int) -> bool:
    full = (1 << bits) - 1
    u = val & full
    if u == 0 or u == full:
        return False
    e = bits
    size = 2
    while size <= bits:
        emask = (1 << size) - 1
        pat = u & emask
        rep = 0
        for sh in range(0, bits, size):
            rep |= pat << sh
        if (rep & full) == u:
            e = size
            break
        size <<= 1
    emask = (1 << e) - 1
    elem = u & emask
    ones = bin(elem).count("1")
    if ones == 0 or ones == e:
        return False
    canon = (1 << ones) - 1
    for r in range(e):
        rot = ((canon >> r) | (canon << (e - r))) & emask
        if rot == elem:
            return True
    return False


def classify(val: int, w32: bool):
    """Returns (x86_ok, a64_ok) matching the portable logical immediate contract."""
    if w32:
        fits32 = -(1 << 31) <= val <= (1 << 32) - 1
        if not fits32:
            return (False, False)
        return (True, is_a64_bitmask(val, 32))
    else:
        fits64 = -(1 << 63) <= val <= (1 << 64) - 1
        if not fits64:
            return (False, False)
        u64 = val & ((1 << 64) - 1)
        s32 = u64 & 0xFFFFFFFF
        if s32 & 0x80000000:
            s32 -= 1 << 32
        x86_ok = (s32 & ((1 << 64) - 1)) == u64
        a64_ok = is_a64_bitmask(u64, 64)
        return (x86_ok, a64_ok)


def expected_diag(x86_ok: bool, a64_ok: bool) -> str:
    if not x86_ok and not a64_ok:
        return "logical immediate cannot be encoded on x86-64 or AArch64 (use movi + register op)"
    if not x86_ok:
        return "logical immediate cannot be encoded on x86-64 (use movi + register op)"
    return "logical immediate cannot be encoded on AArch64 (use movi + register op)"


def format_lit(val: int) -> str:
    if val < 0:
        return f"-0x{-val:x}"
    return f"0x{val:x}"


def llvm_mc_bytes(triple: str, asm_lines) -> bytes:
    proc = subprocess.run(
        [LLVM_MC, f"-triple={triple}", "--show-encoding"],
        input="\n".join(asm_lines) + "\n",
        text=True,
        capture_output=True,
        check=True,
    )
    out = bytearray()
    for line in proc.stdout.splitlines():
        m = re.search(r"encoding:\s*\[([^\]]+)\]", line)
        if m:
            for tok in m.group(1).split(","):
                out.append(int(tok.strip(), 16))
    return bytes(out)


def first_err(stderr: str) -> str:
    line = stderr.splitlines()[0] if stderr.splitlines() else ""
    m = re.search(r"error:\s*(.*)$", line)
    return m.group(1).strip() if m else line.strip()


def generate_cases():
    cases_64 = [
        # Both encodable (positive & negative & unsigned-64 high forms)
        1, 2, 3, 4, 7, 8, 15, 16, 31, 63, 64, 127, 128, 255, 256,
        0x3FF, 0xFFF, 0xFFFF, 0x7FFFFFFF, 0x7FFFFFF0, 0x7FFFFF00,
        0x40000000, 0x00FF0000, 0x0000FF00, 0x000000F0,
        -2, -4, -8, -16, -64, -128, -256, -4096, -0x10000, -0x80000000,
        0xFFFFFFFFFFFFFFF8, 0xFFFFFFFFFFFFFF00, 0xFFFFFFFF80000000,
        # x86-only (not A64 64-bit bitmask)
        0, -1, 5, 6, 9, 10, 11, 13, 0x15, 0x55, 0xAA, 0x1234, 0x55555555,
        0x12345678, -3, -5, -6, -9, -0x1234, 0x7FFFFFF5,
        # A64-only (not x86 sign-extended imm32)
        0x80000000, 0xFFFFFFFF, 1 << 32, 1 << 63,
        0x5555555555555555, 0xAAAAAAAAAAAAAAAA, 0x0F0F0F0F0F0F0F0F,
        0x00FF00FF00FF00FF, 0xFFFFFFFF00000000, 0x7FFFFFFFFFFFFFFF,
        0x8000000000000001, 0xFFFFFFFEFFFFFFFF,
        # Neither
        0x123456789, 0x100000005, 0xDEADBEEF00000001, 0x80000005,
        -(1 << 32) - 5, (1 << 64), -(1 << 63) - 1,
    ]
    cases_32 = [
        # Both encodable
        1, 2, 3, 4, 7, 8, 15, 31, 63, 127, 128, 255, 0xFFF, 0xFFFF,
        0x7FFFFFFF, 0x80000000, 0xFFFF0000, 0xFFFFFFF8, 0xFFFFFF00,
        0x55555555, 0xAAAAAAAA, 0x33333333, 0x0F0F0F0F, 0x00FF00FF,
        0x80000001, 0xC0000003, -2, -8, -16, -128, -0x80000000,
        # x86-only (not A64 32-bit bitmask)
        0, -1, 0xFFFFFFFF, 5, 6, 9, 10, 0x1234, 0x12345678, -3, -5, 0x80000005,
        # Neither (out of 32-bit width)
        0x100000000, 0x100000001, 0x123456789, -(1 << 31) - 1, -(1 << 32),
    ]
    return cases_64, cases_32


def main():
    tmp_base = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else "/tmp"
    with tempfile.TemporaryDirectory(prefix="ky_log_imm_", dir=tmp_base) as tmp:
        cases_64, cases_32 = generate_cases()
        counts = {"both": 0, "x64_only": 0, "a64_only": 0, "neither": 0}

        for w32, vals in [(False, cases_64), (True, cases_32)]:
            width_tag = "32" if w32 else "64"
            sfx = ":32" if w32 else ""
            acc_vals = []
            rej_vals = []
            for v in vals:
                x_ok, a_ok = classify(v, w32)
                if x_ok and a_ok:
                    counts["both"] += 1
                    acc_vals.append(v)
                else:
                    if x_ok and not a_ok:
                        counts["x64_only"] += 1
                    elif a_ok and not x_ok:
                        counts["a64_only"] += 1
                    else:
                        counts["neither"] += 1
                    rej_vals.append((v, expected_diag(x_ok, a_ok)))

            # Batch-assemble all accepted values for &=, |=, ~= on both targets & both assemblers
            port_lines = ["f:", "    do portable", "        let a @ abi.arg0"]
            a64_mc_lines = []
            x64_mc_lines = []
            for v in acc_vals:
                lit = format_lit(v)
                u = v & ((1 << 32) - 1) if w32 else v & ((1 << 64) - 1)
                s32 = u & 0xFFFFFFFF
                if s32 & 0x80000000:
                    s32 -= 1 << 32
                for op, a64_mn, x64_mn in [("&=", "and", "and"), ("|=", "orr", "or"), ("~=", "eor", "xor")]:
                    port_lines.append(f"        a{sfx} {op} {lit}")
                    if w32:
                        a64_mc_lines.append(f"{a64_mn} w0, w0, #{u}")
                        x64_mc_lines.append(f"{x64_mn}l ${s32}, %edi")
                    else:
                        a64_mc_lines.append(f"{a64_mn} x0, x0, #{u}")
                        x64_mc_lines.append(f"{x64_mn}q ${s32}, %rdi")
            port_lines.append("        ret")
            port_lines.append("    end")
            a64_mc_lines.append("ret")
            x64_mc_lines.append("retq")

            src_path = os.path.join(tmp, f"acc_{width_tag}.asm")
            with open(src_path, "w") as f:
                f.write("\n".join(port_lines) + "\n")

            for abi, triple, mc_lines in [
                ("aapcs64", "aarch64-linux-gnu", a64_mc_lines),
                ("sysv_x64", "x86_64-linux-gnu", x64_mc_lines),
            ]:
                self_out = os.path.join(tmp, f"self_{width_tag}_{abi}.bin")
                seed_out = os.path.join(tmp, f"seed_{width_tag}_{abi}.bin")
                for exe, outp, tag in [(SELF, self_out, "self"), (SEED, seed_out, "seed")]:
                    r = subprocess.run([exe, "build", "--target", abi, src_path, "-o", outp],
                                       capture_output=True, text=True)
                    if r.returncode != 0:
                        sys.stderr.write(f"FAIL ({tag} {abi} w{width_tag}): unexpected error:\n{r.stderr}\n")
                        sys.exit(1)
                with open(self_out, "rb") as f:
                    b_self = f.read()
                with open(seed_out, "rb") as f:
                    b_seed = f.read()
                if b_self != b_seed:
                    sys.stderr.write(f"FAIL (w{width_tag} {abi}): self != seed ({len(b_self)} vs {len(b_seed)} bytes)\n")
                    sys.exit(1)
                if LLVM_MC:
                    b_mc = llvm_mc_bytes(triple, mc_lines)
                    if b_self != b_mc:
                        sys.stderr.write(f"FAIL (w{width_tag} {abi}): bytes != llvm-mc ({len(b_self)} vs {len(b_mc)} bytes)\n")
                        sys.exit(1)

            # Verify every rejected value on both assemblers and both ABIs
            for idx, (v, exp_msg) in enumerate(rej_vals):
                lit = format_lit(v)
                rsrc = os.path.join(tmp, f"rej_{width_tag}_{idx}.asm")
                with open(rsrc, "w") as f:
                    f.write(f"f:\n    do portable\n        let a @ abi.arg0\n        a{sfx} &= {lit}\n        ret\n    end\n")
                for abi in ("aapcs64", "sysv_x64"):
                    for exe, tag in [(SELF, "self"), (SEED, "seed")]:
                        r = subprocess.run([exe, "build", "--target", abi, rsrc, "-o", os.path.join(tmp, "out.bin")],
                                           capture_output=True, text=True)
                        if r.returncode == 0:
                            sys.stderr.write(f"FAIL ({tag} {abi} w{width_tag} {lit}): unexpectedly accepted\n")
                            sys.exit(1)
                        got = first_err(r.stderr)
                        if got != exp_msg:
                            sys.stderr.write(
                                f"FAIL ({tag} {abi} w{width_tag} {lit}): diag mismatch\n"
                                f"  want: {exp_msg}\n  got:  {got}\n"
                            )
                            sys.exit(1)

        mc_note = "verified vs llvm-mc" if LLVM_MC else "llvm-mc not found (skipped)"
        print(
            f"  PASS: logical-immediate matrix ({mc_note}): "
            f"both={counts['both']} (x3 ops x2 ABIs), "
            f"x64_only={counts['x64_only']}, a64_only={counts['a64_only']}, neither={counts['neither']}"
        )


if __name__ == "__main__":
    main()
