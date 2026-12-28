#!/usr/bin/env python3
"""Empirical benchmark for Sapphire's compiler-native semantic CLI tools.

Measures concrete context-byte/token reduction, verification output compression,
stdlib symbol-search latency, and 1-step contract repair/synthesis accuracy
directly against the live repository (zero mocks, zero AI dependencies).
"""
import json
import os
import subprocess
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KY = os.path.join(ROOT, "sapphire")

SAMPLE_STD = [
    "std/ds/hashmap.hydro",
    "std/json.hydro",
    "std/parse.hydro",
    "std/crypto/sha256.hydro",
    "std/crypto/blake3.hydro",
    "std/crypto/ed25519.hydro",
    "std/hash/crc32c.hydro",
    "std/compress/lz4.hydro",
    "std/ds/bytebuf.asm",
    "std/os/fs.asm",
]


def run(args, stdin_data=None):
    t0 = time.perf_counter()
    p = subprocess.run(
        [KY] + args,
        input=stdin_data,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        cwd=ROOT,
    )
    dt_ms = (time.perf_counter() - t0) * 1000.0
    return p.returncode, p.stdout, p.stderr, dt_ms


def main():
    print("=== 1. Context Extraction Reduction (`sapphire api` vs full file read) ===")
    tot_raw = 0
    tot_api = 0
    tot_ms = 0.0
    for rel in SAMPLE_STD:
        raw_bytes = os.path.getsize(os.path.join(ROOT, rel))
        rc, out, err, ms = run(["api", rel])
        assert rc == 0, err.decode()
        api_bytes = len(out)
        tot_raw += raw_bytes
        tot_api += api_bytes
        tot_ms += ms
        ratio = raw_bytes / max(api_bytes, 1)
        print(f"  {rel:26s} raw={raw_bytes:7d}B  api={api_bytes:5d}B  reduction={ratio:5.1f}x  ({ms:4.1f} ms)")
    print(f"  TOTAL ({len(SAMPLE_STD)} modules): raw={tot_raw}B -> api={tot_api}B "
          f"({tot_raw / tot_api:.1f}x smaller, ~{(tot_raw - tot_api) // 4:,} tokens saved, avg {tot_ms / len(SAMPLE_STD):.1f} ms/mod)\n")

    print("=== 2. Full-Stdlib Live Symbol Search (`sapphire api --search`) ===")
    for q in ("hash_bytes", "sha256", "ed25519", "crc32"):
        rc, out, err, ms = run(["api", "--search", q, "--json"])
        assert rc == 0, err.decode()
        d = json.loads(out.decode())
        print(f"  query={q:12s} matches={len(d['matches']):3d}  out={len(out):6d}B  ({ms:5.1f} ms across 291 std/ modules)")
    print()

    print("=== 3. Verification Noise Compression (`--only` + `--failures-only` on src/sapphire.asm) ===")
    rc1, out_full, _, ms_full = run(["check", "--target", "sysv_x64", "--contracts", "src/sapphire.asm"])
    rc2, out_fo, _, ms_fo = run(["check", "--target", "sysv_x64", "--failures-only", "src/sapphire.asm"])
    rc3, out_only, _, ms_only = run(["check", "--target", "sysv_x64", "--only", "emit_json_asm_err", "--contracts", "--json", "src/sapphire.asm"])
    assert rc1 == 0 and rc2 == 0 and rc3 == 0
    print(f"  full --contracts:        {len(out_full):7d}B ({ms_full:5.1f} ms)")
    print(f"  --failures-only:         {len(out_fo):7d}B ({len(out_full) / max(len(out_fo), 1):6.0f}x smaller, {ms_fo:5.1f} ms)")
    print(f"  --only 1 sym (--json):   {len(out_only):7d}B ({len(out_full) / max(len(out_only), 1):6.0f}x smaller, {ms_only:5.1f} ms)\n")

    print("=== 4. 1-Step Contract Auto-Repair & Round-Trip Scaffold Verification ===")
    with tempfile.TemporaryDirectory(prefix="bench_sem_") as tmp:
        p = os.path.join(tmp, "drift.asm")
        with open(p, "w") as f:
            f.write(
                "region text\n"
                "contract f\n\tinputs abi.arg0\n\toutputs abi.ret0\n\tclobbers none\n\tstack_max 0\n\tstack_net 0\nend\n"
                "f:\n\tdo\n\t\tlet a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0\n"
                "\t\tframe save abi.lr, align 16\n\t\t\tt0 = 5\n\t\t\tr0 := a0\n\t\t\tr0 += t0\n\t\tend\n\t\tret\n\tend\nend\nemit text\n"
            )
        rc, _, _, ms1 = run(["advise", "--target", "sysv_x64", "--fix-contracts", "--fix", "--no-lint", "--no-fmt", p])
        assert rc == 0
        rc, _, _, ms2 = run(["advise", "--target", "aapcs64", "--fix-contracts", "--fix", "--no-lint", "--no-fmt", p])
        assert rc == 0
        rc, _, _, ms3 = run(["check", "--target", "sysv_x64,aapcs64", "--contracts", p])
        assert rc == 0
        print(f"  --fix-contracts convergence (sysv_x64 + aapcs64 -> 0 violated): PASS ({ms1 + ms2 + ms3:.1f} ms total)")

        rc, sc_code, _, ms_sc = run(["scaffold", "routine", "sum2", "--in", "2", "--out", "1", "--save", "2"])
        assert rc == 0
        rc, _, _, ms_chk = run(["check", "--target", "sysv_x64,aapcs64", "--contracts", "--pin-safe", "--lint", "--fmt", "-"], stdin_data=sc_code)
        assert rc == 0
        print(f"  scaffold routine -> strict dual-arch check --contracts --pin-safe --lint --fmt: PASS ({ms_sc + ms_chk:.1f} ms)")


if __name__ == "__main__":
    main()
