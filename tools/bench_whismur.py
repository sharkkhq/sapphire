"""Native Linux Whismur worker benchmark. Run from the Sapphire root."""
import argparse
import os
import platform
import re
import resource
import statistics
import struct
import subprocess
import tempfile
from pathlib import Path


TARGET = {"x86_64": "sysv_x64", "aarch64": "aapcs64"}[platform.machine()]
FIXTURE = Path("tests/test_whismur_player.asm").read_text()


def run(folder, voices, block, mode):
    period = round(block * 1e9 / 48000)
    duration = 500_000_000 if mode == "fast" else 2_000_000_000
    probes = 128 if mode == "commands" else 0
    values = dict(VOICES=voices, BLOCK=block, RING=block if mode == "fast" else 2 * block,
                  PERIOD=period if mode in ("paced", "commands") else 0, DURATION=duration,
                  LIMIT=524288, PROBES=probes,
                  NATIVE=int(mode == "native"))
    source = folder / "bench.asm"
    binary = folder / "bench"
    source.write_text(re.sub(r"^(\w+) = (\d+)$",
                             lambda m: f"{m[1]} = {values.get(m[1], m[2])}", FIXTURE, flags=re.M))
    subprocess.run([os.getenv("SAPPHIRE", "./sapphire"), "build", "-t", TARGET,
                    source, "-o", binary], check=True)
    binary.chmod(0o700)
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    data = subprocess.check_output([binary], timeout=10)
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    if probes:
        delays = sorted(struct.unpack(f"<{probes}Q", data))
        print(f"commands {block=} submit-to-observed-ack (us): "
              f"median={statistics.median(delays)/1000:.1f} p99={delays[int(.99*probes)]/1000:.1f} "
              f"max={delays[-1]/1000:.1f}")
        return
    cpu = (after.ru_utime - before.ru_utime + after.ru_stime - before.ru_stime) * 1e11 / duration
    consumed, n, rendered = struct.unpack_from("<3Q", data)
    if mode == "native":
        ratio = rendered / (48000 * duration / 1e9)
        print(f"native {block=} {rendered=} {ratio:.3f}x realtime, {cpu:.2f}% CPU")
        if not 0.9 < ratio < 1.1:
            raise RuntimeError("device did not pace playback near 48 kHz")
        return
    stamps = struct.unpack(f"<3Q{n}Q", data)[3:]
    if consumed != n * block or n < 10:
        raise RuntimeError(f"unexpected delivery: {consumed=} {block=} {n=}")
    if mode == "paced":
        # A late credit is not a hardware underrun: the sink is simulated.
        samples = [t - stamps[0] - i * period for i, t in enumerate(stamps)]
    else:
        samples = [b - a for a, b in zip(stamps, stamps[1:])]
    samples.sort()
    rate = period * (n - 1) / (stamps[-1] - stamps[0])
    over = sum(x > period for x in samples)
    print(f"{mode:5} {voices:3} {block:4} {n:6} {statistics.median(samples)/1000:8.1f} "
          f"{samples[int(.99*len(samples))]/1000:8.1f} {samples[-1]/1000:9.1f} "
          f"{over:5} {rate:7.2f} {cpu:6.2f}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--native", action="store_true", help="also send silence to the default audio device")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        print("Fast: delivery interval; paced: lateness vs simulated 48 kHz credits (microseconds)")
        print("mode   vox  blk blocks   median      p99       max  >blk    xRT   CPU%")
        for block in (64, 128, 256, 512):
            for voices in (1, 8, 32, 64, 128, 256):
                run(Path(tmp), voices, block, "fast")
            for voices in (32, 128):
                run(Path(tmp), voices, block, "paced")
            run(Path(tmp), 32, block, "commands")
            if args.native:
                run(Path(tmp), 32, block, "native")
