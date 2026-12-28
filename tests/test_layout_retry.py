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
        negative(directory)
    print("PASS: layout retry short/near, cascade, mixed data, alignment, global fallback and AArch64")


if __name__ == "__main__":
    main()
