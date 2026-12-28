#!/usr/bin/env python3
import json, math, os, shutil, struct, subprocess, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SAP = os.environ.get("SAPPHIRE", str(ROOT / "sapphire"))

def f32(x):
    return struct.unpack("!f", struct.pack("!I", x))[0]

def f64(x):
    return struct.unpack("!d", struct.pack("!Q", x))[0]

def exact_float_to_int(value, low, high):
    return math.isfinite(value) and value >= low and value < high and value.is_integer() and int(value) == value

def int_to_float(value, bits, signed):
    fmt = "f" if bits == 32 else "d"
    packed = struct.pack("!" + fmt, value)
    back = struct.unpack("!" + fmt, packed)[0]
    ok = int(back) == value and (math.isfinite(back))
    raw = struct.unpack("!I" if bits == 32 else "!Q", packed)[0]
    return raw, ok

f32_bits = [
    0, 0x80000000, 1, 0x80000001, 0x007fffff, 0x00800000,
    0x3f000000, 0x3f800000, 0x40000000, 0xbf800000,
    0x4b7fffff, 0x4b800000, 0x4b800001, 0x4f000000,
    0x5effffff, 0x5f000000, 0x5f7fffff, 0x5f800000,
    0xdf000000, 0xdf800000, 0x7f800000, 0xff800000,
    0x7f800001, 0x7fc00000, 0xffc00001,
]
f64_bits = [
    0, 0x8000000000000000, 1, 0x8000000000000001,
    0x000fffffffffffff, 0x0010000000000000,
    0x3fe0000000000000, 0x3ff0000000000000, 0x4000000000000000,
    0xbff0000000000000, 0x432fffffffffffff, 0x4330000000000000,
    0x4330000000000001, 0x43dfffffffffffff, 0x43e0000000000000,
    0x43efffffffffffff, 0x43f0000000000000, 0xc3e0000000000000,
    0xc3f0000000000000, 0x7ff0000000000000, 0xfff0000000000000,
    0x7ff0000000000001, 0x7ff8000000000000, 0xfff8000000000001,
]
# Deterministic varied tails plus the high-value boundary families.
for base in (0x4b800000, 0x5f000000, 0xdf000000, 0x7f800000):
    for d in range(-24, 24): f32_bits.append((base + d) & 0xffffffff)
for base in (0x4330000000000000, 0x43e0000000000000, 0xc3e0000000000000, 0x7ff0000000000000):
    for d in range(-24, 24): f64_bits.append((base + d) & 0xffffffffffffffff)
f32_bits = list(dict.fromkeys(f32_bits))
for i in range(332):
    f32_bits.append(((i * 0x9e3779b9) ^ 0x3f800000) & 0xffffffff)
f32_bits = list(dict.fromkeys(f32_bits))[:332]
f64_bits = list(dict.fromkeys(f64_bits))
for i in range(332):
    f64_bits.append(((i * 0x9e3779b185ebca87) ^ 0x3ff0000000000000) & 0xffffffffffffffff)
f64_bits = list(dict.fromkeys(f64_bits))[:332]
ints = list(dict.fromkeys([0, 1, 2, 3, -1, -2, 16777215, 16777216, 16777217,
    16777218, 16777219, 9007199254740991, 9007199254740992, 9007199254740993,
    (1 << 53), (1 << 53) + 2, (1 << 63) - 1, 1 << 63, (1 << 63) + 1,
    (1 << 64) - 1, -(1 << 63), -(1 << 63) + 1]))
for i in range(400):
    v = ((i * 0x9e3779b185ebca87) ^ (i << 37) ^ (i * 0xbf58476d1ce4e5b9)) & ((1 << 64) - 1)
    ints.append(v)
ints = list(dict.fromkeys(ints))[:332]
while len(ints) < 332:
    ints.append(len(ints))

vectors = []
for raw in f32_bits:
    v = f32(raw)
    vectors.append(("f32_to_i64_checked", raw, int(v) if exact_float_to_int(v, -(1<<63), 1<<63) else 0, int(exact_float_to_int(v, -(1<<63), 1<<63))))
    vectors.append(("f32_to_u64_checked", raw, int(v) if exact_float_to_int(v, 0, 1<<64) else 0, int(exact_float_to_int(v, 0, 1<<64))))
for raw in f64_bits:
    v = f64(raw)
    vectors.append(("f64_to_i64_checked", raw, int(v) if exact_float_to_int(v, -(1<<63), 1<<63) else 0, int(exact_float_to_int(v, -(1<<63), 1<<63))))
    vectors.append(("f64_to_u64_checked", raw, int(v) if exact_float_to_int(v, 0, 1<<64) else 0, int(exact_float_to_int(v, 0, 1<<64))))
for value in ints:
    v = value & ((1 << 64) - 1)
    sv = value if -1 << 63 <= value < 1 << 63 else v - (1 << 64)
    for name, arg, bits, signed in (("i64_to_f32_checked", sv, 32, True), ("u64_to_f32_checked", v, 32, False), ("i64_to_f64_checked", sv, 64, True), ("u64_to_f64_checked", v, 64, False)):
        raw, ok = int_to_float(arg, bits, signed)
        vectors.append((name, arg & ((1<<64)-1), raw if ok else 0, int(ok)))

# Keep the requested 332-vector model per conversion and avoid a monolithic host table.
by_name = {}
for name in ("f32_to_i64_checked", "f32_to_u64_checked", "f64_to_i64_checked", "f64_to_u64_checked",
             "i64_to_f32_checked", "u64_to_f32_checked", "i64_to_f64_checked", "u64_to_f64_checked"):
    rows = [v for v in vectors if v[0] == name]
    assert len(rows) >= 332, f"{name}: expected 332 vectors, got {len(rows)}"
    by_name[name] = rows[:332]

header = r'''import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as linux
import "std/math/ops.hydro" as m
org 0x400000
ehdr:
 emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end-ehdr, rw_off=rw_start-ehdr, rw_vaddr=rw_start, rw_filesz=file_end-rw_start, rw_memsz=mem_end-rw_start)
emit m.text
contract exit_code
 inputs abi.arg0
 clobbers abi.syscall_clobbers
 noreturn
end
exit_code:
 do
  let code @ abi.arg0
  if_arch aarch64
   mov x8, linux.SYS_EXIT_GROUP
   svc 0
  elseif_arch x86
   mov eax, linux.SYS_EXIT_GROUP
   syscall
  end
 end
_start:
 do
  let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, p @ abi.s0, endp @ abi.s1, i @ abi.s2
  frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
   addr.near @p, VECTORS
   addr.near @endp, VECTORS_END
   .loop:
   if p >=u endp then
    goto .pass
   end
   a0 = mem64[p]
   invoke FUNCTION
   i = mem64[p + 8]
   if r0 ~= i then
    a0 = 1
    invoke exit_code
   end
   i = mem64[p + 16]
   if r1 ~= i then
    a0 = 2
    invoke exit_code
   end
   p += 24
   goto .loop
   .pass:
  end
  a0 = 0
  invoke exit_code
 end
VECTORS:
'''

tmp = Path(tempfile.mkdtemp(prefix="checked_model_296_", dir="/tmp/opencode"))
try:
    for target, runner in (("sysv_x64", None), ("aapcs64", ["qemu-aarch64", "-L", "/usr/aarch64-linux-gnu"])):
        for name, rows in by_name.items():
            asm = tmp / f"{name}_{target}.asm"
            with asm.open("w") as out:
                out.write(header.replace("FUNCTION", "m." + name))
                for _, value, expected, ok in rows:
                    out.write(f" qword 0x{value & ((1<<64)-1):016x}, 0x{expected & ((1<<64)-1):016x}, {ok}\n")
                out.write("VECTORS_END:\n align 4096\ntext_end:\nrw_start:\n qword 0\nfile_end:\nmem_end:\n")
            exe = tmp / f"{name}_{target}"
            subprocess.run([SAP, "build", "--target", target, asm, "-o", exe], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
            os.chmod(exe, 0o755)
            cmd = [str(exe)] if runner is None else runner + [str(exe)]
            subprocess.run(cmd, check=True)
    print(f"checked conversion model passed: {sum(map(len, by_name.values()))} vectors across x86/AArch64")
finally:
    shutil.rmtree(tmp)
