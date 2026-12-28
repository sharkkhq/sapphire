#!/usr/bin/env python3
"""Focused raw layout retry and fixed-point data/label regressions."""

import os
from pathlib import Path
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent.parent
COMPILER = Path(os.environ.get("SAPPHIRE", ROOT / "sapphire")).resolve()
BASELINE = os.environ.get("BASELINE")


def build(source, output, target="sysv_x64", compiler=COMPILER, extra=()):
    command = [str(compiler), "build", "--no-cache", "-t", target, *extra,
               str(source), "-o", str(output)]
    return subprocess.run(command, cwd=ROOT, capture_output=True)


def case(directory, name, text, expected, target="sysv_x64", symbols=None):
    source = directory / (name + ".asm")
    source.write_text(text)
    output = directory / (name + ".bin")
    symbol_map = directory / (name + ".map")
    result = build(source, output, target, extra=("--map", str(symbol_map)))
    assert result.returncode == 0, result.stderr.decode()
    actual = output.read_bytes()
    assert actual == expected, (name, actual.hex(), expected.hex())
    for symbol, address in (symbols or {}).items():
        assert f"0x{address:016x}  {name}.{symbol}" in symbol_map.read_text().splitlines(), (name, symbol, symbol_map.read_text())
    if BASELINE:
        reference = directory / (name + ".reference")
        result = build(source, reference, target, compiler=Path(BASELINE).resolve())
        assert result.returncode == 0, result.stderr.decode()
        assert reference.read_bytes() == actual, name


def negative(directory):
    source = directory / "short_overflow.asm"
    source.write_text("bits 64\nroot:\n jmp short .end\n fill 128\n.end:\n ret\n")
    output = directory / "short_overflow.bin"
    for compiler in (COMPILER, Path(BASELINE).resolve() if BASELINE else COMPILER):
        result = build(source, output, compiler=compiler)
        assert result.returncode != 0
        assert b"branch" in result.stderr.lower(), result.stderr


def main():
    (ROOT / "build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="layout-retry-", dir=ROOT / "build") as temporary:
        directory = Path(temporary)
        for bits, near in ((16, b"\xe9\x80\x00"), (32, b"\xe9\x80\x00\x00\x00"),
                           (64, b"\xe9\x80\x00\x00\x00")):
            target = "x86" if bits != 64 else "sysv_x64"
            case(directory, f"private_{bits}", f"bits {bits}\nroot:\n jmp .end\n fill 128\n.end:\n ret\n",
                 near + bytes(128) + b"\xc3", target)
            case(directory, f"short_{bits}", f"bits {bits}\nroot:\n jmp short .end\n fill 127\n.end:\n ret\n",
                 b"\xeb\x7f" + bytes(127) + b"\xc3", target)
        case(directory, "conditional", "bits 64\nroot:\n jne .end\n fill 128\n.end:\n ret\n",
             b"\x0f\x85\x80\x00\x00\x00" + bytes(128) + b"\xc3")
        case(directory, "cascade", """bits 64
root:
 jmp .far
 jne .far
 jmp .middle
 fill 123
.middle:
 byte 0x11, "abc", 0x22, "D", 0x33
 fill 5
.far:
 ret
""", b"\xe9\x8f\x00\x00\x00\x0f\x85\x89\x00\x00\x00\xeb\x7b" + bytes(123) +
             b"\x11abc\x22D\x33" + bytes(5) + b"\xc3")
        case(directory, "data_alignment", """bits 64
org 0x400000
root:
 byte 0x11, "abc", 0x22, "D", 0x33
 align 16
middle:
 qword root, tail
 align 8
 padto 48, 0x5a
 tail:
 byte 0x99
""", b"\x11abc\x22D\x33" + bytes(9) + struct.pack("<QQ", 0x400000, 0x400030) +
             b"\x5a" * 16 + b"\x99", symbols={"root": 0x400000, "middle": 0x400010, "tail": 0x400030})
        case(directory, "empty_data", "bits 64\nroot:\n byte \"\"\n tail:\n byte 0x42\n",
             b"\x42", symbols={"root": 0, "tail": 0})
        case(directory, "global_fallback", """bits 64
root:
 jmp tail
 mov eax, 1
 mov eax, tail
 fill 128
 tail:
 ret
""", b"\xe9\x8a\x00\x00\x00\xb8\x01\x00\x00\x00\xb8\x8f\x00\x00\x00" + bytes(128) + b"\xc3")
        case(directory, "a64", "bits 64\nroot:\n nop\n b tail\n tail:\n ret\n byte 0x11, \"abc\", 0x22\n",
             b"\x1f\x20\x03\xd5\x01\x00\x00\x14\xc0\x03\x5f\xd6\x11abc\x22", "aapcs64",
             symbols={"root": 0, "tail": 8})
        # Retry plans: alignment absorbs a widening, so the later fixed gap is skipped.
        case(directory, "plan_align_absorbs", """bits 64
org 0x1000
root:
 jmp tail
 push tail - root
 fill 120
 align 16
mid:
 jne root
 fill 4
tail:
 ret
""", b"\xe9\x95\x00\x00\x00\x68\x9a\x00\x00\x00" + bytes(134) + b"\x0f\x85\x6a\xff\xff\xff" + bytes(4) + b"\xc3",
             symbols={"root": 0x1000, "mid": 0x1090, "tail": 0x109a})
        case(directory, "plan_dollar", """bits 64
root:
 jmp tail
 push mark - root
 fill 120
mark = $
here:
 push $ - root
 fill 2
tail:
 ret
""", b"\xe9\x84\x00\x00\x00\x68\x82\x00\x00\x00" + bytes(120) + b"\x68\x82\x00\x00\x00" + bytes(2) + b"\xc3",
             symbols={"here": 0x82, "tail": 0x89})
        case(directory, "plan_shifted_labels", """bits 64
org 0x2000
root:
 jmp tail
 fill 125
first:
 byte 1
second:
 word 0x2222
 align 16
third:
 qword first, second, third, tail
 jmp root
tail:
 ret
""", b"\xe9\xb0\x00\x00\x00" + bytes(125) + b"\x01\x22\x22" + bytes(11) +
             struct.pack("<QQQQ", 0x2082, 0x2083, 0x2090, 0x20b5) + b"\xe9\x4b\xff\xff\xff\xc3",
             symbols={"first": 0x2082, "second": 0x2083, "third": 0x2090, "tail": 0x20b5})
        case(directory, "plan_padto", """bits 64
root:
 jmp tail
 fill 126
 padto 192, 0xcc
after:
 push after - root
tail:
 ret
""", b"\xe9\xc0\x00\x00\x00" + bytes(126) + b"\xcc" * 61 + b"\x68\xc0\x00\x00\x00\xc3",
             symbols={"after": 0xc0, "tail": 0xc5})
        case(directory, "plan_reserve_label", """bits 64
org 0x3000
root:
 jmp done
 fill 125
first:
 mov rax, slot
 mov eax, [tail]
done:
 ret
region bss, nobits
head:
 reserve u8[1]
slot:
 reserve u64[2], align=16
tail:
 reserve u8[3]
end
emit bss
""", b"\xe9\x8d\x00\x00\x00" + bytes(125) + b"\x48\xb8" + struct.pack("<Q", 0x30a0) +
             b"\x8b\x05\x1e\x00\x00\x00\xc3",
             symbols={"done": 0x3092, "head": 0x3093, "slot": 0x30a0, "tail": 0x30b0})
        # A branch that fits after pass 0 and overflows once a later branch widens.
        case(directory, "plan_recheck", """bits 64
root:
 jmp near_label
 jmp far_label
 fill 123
near_label:
 ret
 fill 200
far_label:
 ret
""", b"\xe9\x80\x00\x00\x00\xe9\x44\x01\x00\x00" + bytes(123) + b"\xc3" + bytes(200) + b"\xc3")
        # Lowered control flow uses private labels, so retries take the raw displacement check.
        add = b"\x49\x83\xc2\x01"
        case(directory, "plan_recheck_lowered", "bits 64\nroot:\n\tdo\n\t\tlet t @ abi.t0\n\t\twhile t ~= 0 do\n" +
             "\t\tt += 1\n" * 30 + "\t\tif t == 2 then\n\t\t\tbreak\n\t\tend\n\t\tif t == 3 then\n\t\t\tcontinue\n\t\tend\n" +
             "\t\tt += 1\n" * 29 + "\t\tend\n\t\tret\n\tend\n",
             b"\x4d\x85\xd2\x0f\x84\x05\x01\x00\x00" + add * 30 + b"\x49\x83\xfa\x02\x0f\x84\x83\x00\x00\x00" +
             b"\x49\x83\xfa\x03\x0f\x84\x6b\xff\xff\xff" + add * 29 + b"\xe9\xf2\xfe\xff\xff\xc3")
        negative(directory)
    print("PASS: layout retry short/near, cascade, mixed data, alignment, retry plans, global fallback and AArch64")


if __name__ == "__main__":
    main()
