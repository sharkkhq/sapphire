#!/usr/bin/env bash
set -euo pipefail

KY="${SAPPHIRE:-./sapphire}"
SCRATCH=".privisa_test_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== Privileged/System ISA Oracle & Round-Trip Suite ==="

python3 - "$KY" "$SCRATCH" <<'PY'
import os, subprocess, sys

ky = sys.argv[1]
scratch = sys.argv[2]

def check_x86(bits, triple, pairs, mattr=None):
    asm_p = os.path.join(scratch, f"x{bits}.asm")
    bin_p = os.path.join(scratch, f"x{bits}.bin")
    rt_asm = os.path.join(scratch, f"x{bits}_rt.asm")
    rt_bin = os.path.join(scratch, f"x{bits}_rt.bin")
    with open(asm_p, "w") as f:
        f.write(f"bits {bits}\n")
        for k_s, _ in pairs:
            f.write("    " + k_s + "\n")
    subprocess.check_call([ky, "build", "--target", "x86", asm_p, "-o", bin_p])
    k_bytes = open(bin_p, "rb").read()

    cmd = ["llvm-mc", f"--triple={triple}", "--show-encoding"]
    if mattr:
        cmd.append(f"-mattr={mattr}")
    l_src = ".intel_syntax noprefix\n" + (".code16\n" if bits == 16 else "") + "\n".join(l_s for _, l_s in pairs) + "\n"
    out = subprocess.check_output(cmd, input=l_src, text=True)
    l_bytes = bytearray()
    for line in out.splitlines():
        if "encoding: [" in line:
            enc_str = line.split("encoding: [")[1].split("]")[0]
            l_bytes.extend(int(x, 16) for x in enc_str.split(","))
    if k_bytes != bytes(l_bytes):
        print(f"FAIL x86 bits={bits} oracle mismatch!")
        for k_s, l_s in pairs:
            one_a = os.path.join(scratch, "one.asm")
            one_b = os.path.join(scratch, "one.bin")
            with open(one_a, "w") as f:
                f.write(f"bits {bits}\n    {k_s}\n")
            subprocess.check_call([ky, "build", "--target", "x86", one_a, "-o", one_b])
            kb = open(one_b, "rb").read()
            o2 = subprocess.check_output(cmd, input=f".intel_syntax noprefix\n{'.code16' if bits==16 else ''}\n{l_s}\n", text=True)
            lb = bytes(int(x,16) for x in [l.split("encoding: [")[1].split("]")[0] for l in o2.splitlines() if "encoding:" in l][0].split(","))
            if kb != lb:
                print(f"  DIFF ({k_s}): sapphire={kb.hex()} llvm={lb.hex()}")
        sys.exit(1)

    subprocess.check_call([ky, "disasm", "--target", "x86", "--bits", str(bits), "--format", "asm", bin_p, "-o", rt_asm])
    subprocess.check_call([ky, "build", "--target", "x86", rt_asm, "-o", rt_bin])
    rt_bytes = open(rt_bin, "rb").read()
    if rt_bytes != k_bytes:
        print(f"FAIL x86 bits={bits} round-trip mismatch!")
        print(open(rt_asm).read())
        sys.exit(1)
    print(f"PASS x86-{bits}: {len(pairs)} forms oracle + round-trip OK")

# 1. x86-64: privileged, far, XSAVE/FXSAVE, AVX-512 EVEX + kmov, inc/dec mem, imul, bt*, crc32, popcnt/lzcnt/tzcnt
x64_pairs = [
    ("mov rax, cr0", "mov rax, cr0"), ("mov cr0, rax", "mov cr0, rax"),
    ("mov r8, cr2", "mov r8, cr2"), ("mov cr3, r9", "mov cr3, r9"),
    ("mov r10, cr4", "mov r10, cr4"), ("mov cr4, r11", "mov cr4, r11"),
    ("mov rax, cr8", "mov rax, cr8"), ("mov cr8, r15", "mov cr8, r15"),
    ("mov rax, dr0", "mov rax, dr0"), ("mov dr1, rbx", "mov dr1, rbx"),
    ("mov rcx, dr2", "mov rcx, dr2"), ("mov dr3, rdx", "mov dr3, rdx"),
    ("mov r12, dr6", "mov r12, dr6"), ("mov dr7, r13", "mov dr7, r13"),
    ("mov ds, word [rdi]", "mov ds, word ptr [rdi]"),
    ("mov word [rdi], es", "mov word ptr [rdi], es"),
    ("mov rax, gs", "mov rax, gs"), ("mov eax, fs", "mov eax, fs"),
    ("lgdt [rdi]", "lgdt [rdi]"), ("lidt [rsi + 8]", "lidt [rsi + 8]"),
    ("sgdt [rdi]", "sgdt [rdi]"), ("sidt [rdi]", "sidt [rdi]"),
    ("lldt ax", "lldt ax"), ("lldt word [rdi]", "lldt word ptr [rdi]"),
    ("ltr ax", "ltr ax"), ("ltr word [rdi]", "ltr word ptr [rdi]"),
    ("sldt ax", "sldt ax"), ("sldt eax", "sldt eax"), ("sldt rax", "sldt rax"), ("sldt word [rdi]", "sldt word ptr [rdi]"),
    ("str ax", "str ax"), ("str eax", "str eax"), ("str rax", "str rax"), ("str word [rdi]", "str word ptr [rdi]"),
    ("verr ax", "verr ax"), ("verr word [rdi]", "verr word ptr [rdi]"),
    ("verw ax", "verw ax"), ("verw word [rdi]", "verw word ptr [rdi]"),
    ("lar ax, bx", "lar ax, bx"), ("lar eax, ebx", "lar eax, ebx"), ("lar rax, rbx", "lar rax, rbx"), ("lar eax, word [rdi]", "lar eax, word ptr [rdi]"),
    ("lsl ax, bx", "lsl ax, bx"), ("lsl eax, ebx", "lsl eax, ebx"), ("lsl rax, rbx", "lsl rax, rbx"), ("lsl eax, word [rdi]", "lsl eax, word ptr [rdi]"),
    ("rdmsr", "rdmsr"), ("wrmsr", "wrmsr"), ("rdtsc", "rdtsc"), ("rdtscp", "rdtscp"), ("rdpmc", "rdpmc"), ("cpuid", "cpuid"),
    ("in al, 0x60", "in al, 0x60"), ("in ax, 0x60", "in ax, 0x60"), ("in eax, 0x60", "in eax, 0x60"),
    ("in al, dx", "in al, dx"), ("in ax, dx", "in ax, dx"), ("in eax, dx", "in eax, dx"),
    ("out 0x60, al", "out 0x60, al"), ("out 0x60, ax", "out 0x60, ax"), ("out 0x60, eax", "out 0x60, eax"),
    ("out dx, al", "out dx, al"), ("out dx, ax", "out dx, ax"), ("out dx, eax", "out dx, eax"),
    ("insb", "insb"), ("insw", "insw"), ("insd", "insd"),
    ("outsb", "outsb"), ("outsw", "outsw"), ("outsd", "outsd"),
    ("rep insb", "rep insb"), ("rep outsw", "rep outsw"),
    ("cli", "cli"), ("sti", "sti"), ("hlt", "hlt"), ("pause", "pause"),
    ("invlpg [rdi]", "invlpg [rdi]"), ("wbinvd", "wbinvd"), ("invd", "invd"), ("clts", "clts"),
    ("swapgs", "swapgs"), ("sysret", "sysret"), ("sysretq", "sysretq"),
    ("sysenter", "sysenter"), ("sysexit", "sysexit"), ("sysexitq", "sysexitq"),
    ("iretd", "iretd"), ("iretq", "iretq"), ("int3", "int3"), ("int 0x80", "int 0x80"),
    ("xgetbv", "xgetbv"), ("xsetbv", "xsetbv"),
    ("rdfsbase eax", "rdfsbase eax"), ("rdfsbase rax", "rdfsbase rax"), ("rdfsbase r8", "rdfsbase r8"),
    ("rdgsbase r9", "rdgsbase r9"), ("wrfsbase eax", "wrfsbase eax"), ("wrfsbase rax", "wrfsbase rax"),
    ("wrgsbase r10", "wrgsbase r10"),
    ("fxsave [rdi]", "fxsave [rdi]"), ("fxsave64 [rdi]", "fxsave64 [rdi]"),
    ("fxrstor [rdi]", "fxrstor [rdi]"), ("fxrstor64 [rdi]", "fxrstor64 [rdi]"),
    ("xsave [rdi]", "xsave [rdi]"), ("xsave64 [rdi]", "xsave64 [rdi]"),
    ("xrstor [rdi]", "xrstor [rdi]"), ("xrstor64 [rdi]", "xrstor64 [rdi]"),
    ("xsaveopt [rdi]", "xsaveopt [rdi]"), ("xsaveopt64 [rdi]", "xsaveopt64 [rdi]"),
    ("xsavec [rdi]", "xsavec [rdi]"), ("xsavec64 [rdi]", "xsavec64 [rdi]"),
    ("xsaves [rdi]", "xsaves [rdi]"), ("xsaves64 [rdi]", "xsaves64 [rdi]"),
    ("xrstors [rdi]", "xrstors [rdi]"), ("xrstors64 [rdi]", "xrstors64 [rdi]"),
    ("retf", "retf"), ("retfq", "retfq"), ("retf 8", "retf 8"),
    ("jmp far [rdi]", "jmp fword ptr [rdi]"),
    ("jmp far qword [rdi]", "rex64 jmp fword ptr [rdi]"),
    ("jmp fword [rdi]", "jmp fword ptr [rdi]"),
    ("ljmp [rdi]", "jmp fword ptr [rdi]"),
    ("call far [rdi]", "call fword ptr [rdi]"),
    ("call far qword [rdi]", "rex64 call fword ptr [rdi]"),
    ("lcall [rdi]", "call fword ptr [rdi]"),
    ("vmovdqu64 zmm0, zmm1", "vmovdqu64 zmm0, zmm1"),
    ("vmovdqu64 zmm16, zmm31", "vmovdqu64 zmm16, zmm31"),
    ("vmovdqu64 zmm16, [rdi]", "vmovdqu64 zmm16, [rdi]"),
    ("vmovdqu64 zmm31, [rdi + 64]", "vmovdqu64 zmm31, [rdi + 64]"),
    ("vmovdqu64 zmm3, [rdi + 8]", "vmovdqu64 zmm3, [rdi + 8]"),
    ("vmovdqu64 [r8 + r9*8 + 192], zmm19", "vmovdqu64 [r8 + r9*8 + 192], zmm19"),
    ("vmovdqa64 zmm2, [rsi + 128]", "vmovdqa64 zmm2, [rsi + 128]"),
    ("vmovdqa64 [rsi], zmm17", "vmovdqa64 [rsi], zmm17"),
    ("vmovups zmm0, [rdi]", "vmovups zmm0, [rdi]"),
    ("vmovups [rdi + 64], zmm20", "vmovups [rdi + 64], zmm20"),
    ("vmovaps zmm25, [rdi + 512]", "vmovaps zmm25, [rdi + 512]"),
    ("vmovaps [rdi + 12], zmm26", "vmovaps [rdi + 12], zmm26"),
    ("kmovw k0, k7", "kmovw k0, k7"),
    ("kmovw k1, word [rdi]", "kmovw k1, word ptr [rdi]"),
    ("kmovw word [rdi + 4], k2", "kmovw word ptr [rdi + 4], k2"),
    ("kmovw k3, eax", "kmovw k3, eax"), ("kmovw r9d, k6", "kmovw r9d, k6"),
    ("kmovq k3, k4", "kmovq k3, k4"),
    ("kmovq k3, qword [rdi]", "kmovq k3, qword ptr [rdi]"),
    ("kmovq qword [rdi + 8], k5", "kmovq qword ptr [rdi + 8], k5"),
    ("kmovq k3, r8", "kmovq k3, r8"), ("kmovq r9, k3", "kmovq r9, k3"),
    ("inc byte [rdi]", "inc byte ptr [rdi]"), ("inc word [rdi]", "inc word ptr [rdi]"),
    ("inc dword [rdi]", "inc dword ptr [rdi]"), ("inc qword [rdi]", "inc qword ptr [rdi]"),
    ("dec byte [rdi]", "dec byte ptr [rdi]"), ("dec word [rdi]", "dec word ptr [rdi]"),
    ("dec dword [rdi]", "dec dword ptr [rdi]"), ("dec qword [rdi]", "dec qword ptr [rdi]"),
    ("lock inc qword [rdi]", "lock inc qword ptr [rdi]"),
    ("imul ax, bx", "imul ax, bx"), ("imul eax, ebx", "imul eax, ebx"), ("imul rax, rbx", "imul rax, rbx"),
    ("imul eax, [rdi]", "imul eax, dword ptr [rdi]"),
    ("imul rax, qword [rdi + 8]", "imul rax, qword ptr [rdi + 8]"),
    ("imul eax, dword [rdi], 5", "imul eax, dword ptr [rdi], 5"),
    ("imul rax, qword [rdi], 0x123456", "imul rax, qword ptr [rdi], 0x123456"),
    ("imul rax, 7", "imul rax, 7"),
    ("bt eax, ecx", "bt eax, ecx"), ("bt rax, rcx", "bt rax, rcx"),
    ("bt dword [rdi], ecx", "bt dword ptr [rdi], ecx"), ("bt qword [rdi], rcx", "bt qword ptr [rdi], rcx"),
    ("bts ax, cx", "bts ax, cx"), ("btr qword [rdi], r8", "btr qword ptr [rdi], r8"),
    ("btc dword [rsi + 4], eax", "btc dword ptr [rsi + 4], eax"),
    ("bt eax, 3", "bt eax, 3"), ("bt rax, 63", "bt rax, 63"),
    ("bt dword [rdi], 5", "bt dword ptr [rdi], 5"), ("bt qword [rdi], 12", "bt qword ptr [rdi], 12"),
    ("bts word [rdi], 1", "bts word ptr [rdi], 1"),
    ("btr dword [rdi], 7", "btr dword ptr [rdi], 7"),
    ("btc qword [rdi], 31", "btc qword ptr [rdi], 31"),
    ("lock bts qword [rdi], 0", "lock bts qword ptr [rdi], 0"),
    ("crc32 eax, bl", "crc32 eax, bl"), ("crc32 eax, byte [rdi]", "crc32 eax, byte ptr [rdi]"),
    ("crc32 eax, bx", "crc32 eax, bx"), ("crc32 eax, word [rdi]", "crc32 eax, word ptr [rdi]"),
    ("crc32 eax, ebx", "crc32 eax, ebx"), ("crc32 eax, dword [rdi]", "crc32 eax, dword ptr [rdi]"),
    ("crc32 rax, bl", "crc32 rax, bl"), ("crc32 rax, byte [rdi]", "crc32 rax, byte ptr [rdi]"),
    ("crc32 rax, rbx", "crc32 rax, rbx"), ("crc32 rax, qword [rdi]", "crc32 rax, qword ptr [rdi]"),
    ("crc32 r8d, r9b", "crc32 r8d, r9b"), ("crc32 r10, r11", "crc32 r10, r11"),
    ("popcnt ax, bx", "popcnt ax, bx"), ("popcnt eax, ebx", "popcnt eax, ebx"), ("popcnt rax, qword [rdi]", "popcnt rax, qword ptr [rdi]"),
    ("lzcnt ax, bx", "lzcnt ax, bx"), ("lzcnt eax, dword [rdi]", "lzcnt eax, dword ptr [rdi]"), ("lzcnt rax, rbx", "lzcnt rax, rbx"),
    ("tzcnt ax, bx", "tzcnt ax, bx"), ("tzcnt eax, ebx", "tzcnt eax, ebx"), ("tzcnt rax, qword [rdi]", "tzcnt rax, qword ptr [rdi]"),
    ("prefetchw [rdi]", "prefetchw byte ptr [rdi]"),
    ("prefetchw [r8 + r9*4 + 0x10]", "prefetchw byte ptr [r8 + r9*4 + 0x10]"),
    ("prefetchw byte [rsi + 0x40]", "prefetchw byte ptr [rsi + 0x40]"),
]
check_x86(64, "x86_64", x64_pairs, mattr="+avx512f,+avx512bw,+avx512dq")

# Verify icebp / int1 == 0xF1 + round-trip
p_ice = os.path.join(scratch, "ice.asm")
b_ice = os.path.join(scratch, "ice.bin")
r_ice = os.path.join(scratch, "ice_rt.asm")
rb_ice = os.path.join(scratch, "ice_rt.bin")
open(p_ice, "w").write("bits 64\n    icebp\n    int1\n")
subprocess.check_call([ky, "build", "--target", "x86", p_ice, "-o", b_ice])
assert open(b_ice, "rb").read() == b"\xf1\xf1"
subprocess.check_call([ky, "disasm", "--target", "x86", "--bits", "64", "--format", "asm", b_ice, "-o", r_ice])
subprocess.check_call([ky, "build", "--target", "x86", r_ice, "-o", rb_ice])
assert open(rb_ice, "rb").read() == b"\xf1\xf1"
print("PASS x86-64: icebp/int1 (0xF1) + round-trip OK")

# 2. x86-32
x32_pairs = [
    ("mov eax, cr0", "mov eax, cr0"), ("mov cr3, ebx", "mov cr3, ebx"),
    ("mov ecx, dr0", "mov ecx, dr0"), ("mov dr7, edx", "mov dr7, edx"),
    ("lgdt [eax]", "lgdt [eax]"), ("lidt [ebx + 4]", "lidt [ebx + 4]"),
    ("sgdt [ecx]", "sgdt [ecx]"), ("sidt [edx]", "sidt [edx]"),
    ("lldt ax", "lldt ax"), ("ltr bx", "ltr bx"),
    ("sldt ax", "sldt ax"), ("sldt eax", "sldt eax"),
    ("str ax", "str ax"), ("str eax", "str eax"),
    ("verr ax", "verr ax"), ("verw bx", "verw bx"),
    ("lar eax, ebx", "lar eax, ebx"), ("lsl eax, word [ecx]", "lsl eax, word ptr [ecx]"),
    ("rdmsr", "rdmsr"), ("wrmsr", "wrmsr"), ("rdtsc", "rdtsc"), ("rdtscp", "rdtscp"), ("rdpmc", "rdpmc"), ("cpuid", "cpuid"),
    ("in al, 0x64", "in al, 0x64"), ("in ax, 0x64", "in ax, 0x64"), ("in eax, 0x64", "in eax, 0x64"),
    ("in al, dx", "in al, dx"), ("in ax, dx", "in ax, dx"), ("in eax, dx", "in eax, dx"),
    ("out 0x64, al", "out 0x64, al"), ("out dx, eax", "out dx, eax"),
    ("insb", "insb"), ("insw", "insw"), ("insd", "insd"),
    ("outsb", "outsb"), ("outsw", "outsw"), ("outsd", "outsd"),
    ("pause", "pause"), ("invlpg [eax]", "invlpg [eax]"), ("wbinvd", "wbinvd"), ("invd", "invd"), ("clts", "clts"),
    ("sysenter", "sysenter"), ("sysexit", "sysexit"), ("iretd", "iretd"), ("into", "into"),
    ("fxsave [eax]", "fxsave [eax]"), ("fxrstor [eax]", "fxrstor [eax]"),
    ("xsave [eax]", "xsave [eax]"), ("xrstor [eax]", "xrstor [eax]"),
    ("xsaveopt [eax]", "xsaveopt [eax]"), ("xsavec [eax]", "xsavec [eax]"),
    ("xsaves [eax]", "xsaves [eax]"), ("xrstors [eax]", "xrstors [eax]"),
    ("retf", "retf"), ("retf 4", "retf 4"),
    ("jmp 0x08:0x100000", "ljmp 0x08, 0x100000"),
    ("ljmp 0x10:0x200000", "ljmp 0x10, 0x200000"),
    ("call 0x08:0x100000", "lcall 0x08, 0x100000"),
    ("jmp far [eax]", "jmp fword ptr [eax]"), ("call far [eax]", "call fword ptr [eax]"),
    ("inc byte [eax]", "inc byte ptr [eax]"), ("inc dword [eax]", "inc dword ptr [eax]"),
    ("dec dword [ebx]", "dec dword ptr [ebx]"),
    ("imul eax, ebx", "imul eax, ebx"), ("imul eax, [ecx], 9", "imul eax, dword ptr [ecx], 9"),
    ("bt eax, ecx", "bt eax, ecx"), ("bts dword [eax], 3", "bts dword ptr [eax], 3"),
    ("crc32 eax, dword [esi]", "crc32 eax, dword ptr [esi]"),
    ("popcnt eax, ebx", "popcnt eax, ebx"), ("lzcnt eax, ebx", "lzcnt eax, ebx"), ("tzcnt eax, ebx", "tzcnt eax, ebx"),
    ("prefetchw [eax]", "prefetchw byte ptr [eax]"),
    ("prefetchw byte [ecx + 0x40]", "prefetchw byte ptr [ecx + 0x40]"),
]
check_x86(32, "i386", x32_pairs)

# 3. x86-16 (oracle via llvm-mc + explicit far-transfer byte check)
x16_pairs = [
    ("mov eax, cr0", "mov eax, cr0"), ("mov cr0, eax", "mov cr0, eax"),
    ("mov eax, dr0", "mov eax, dr0"), ("mov dr7, eax", "mov dr7, eax"),
    ("lgdt [bx]", "lgdt [bx]"), ("lidt [si + 4]", "lidt [si + 4]"),
    ("in al, 0x60", "in al, 0x60"), ("in ax, 0x60", "in ax, 0x60"), ("in eax, 0x60", "in eax, 0x60"),
    ("in al, dx", "in al, dx"), ("in ax, dx", "in ax, dx"), ("in eax, dx", "in eax, dx"),
    ("out 0x60, al", "out 0x60, al"), ("out dx, ax", "out dx, ax"),
    ("insb", "insb"), ("insw", "insw"), ("insd", "insd"),
    ("outsb", "outsb"), ("outsw", "outsw"), ("outsd", "outsd"),
    ("cli", "cli"), ("sti", "sti"), ("hlt", "hlt"), ("pause", "pause"),
    ("iret", "iret"), ("iretd", "iretd"), ("into", "into"), ("int 0x10", "int 0x10"),
    ("inc byte [bx]", "inc byte ptr [bx]"), ("inc word [bx]", "inc word ptr [bx]"),
    ("dec word [si]", "dec word ptr [si]"),
    ("imul ax, bx", "imul ax, bx"), ("bt ax, cx", "bt ax, cx"), ("bts word [bx], 2", "bts word ptr [bx], 2"),
    ("prefetchw [bx]", "prefetchw byte ptr [bx]"),
]
check_x86(16, "i386", x16_pairs)

# 16-bit mode-switch far jumps/calls/retf exact bytes + round-trip
p16f = os.path.join(scratch, "x16_far.asm")
b16f = os.path.join(scratch, "x16_far.bin")
r16f = os.path.join(scratch, "x16_far_rt.asm")
rb16f = os.path.join(scratch, "x16_far_rt.bin")
open(p16f, "w").write("""bits 16
    retf
    retf 2
    jmp 0x08:0x1234
    jmp dword 0x08:0x100000
    call 0x08:0x1234
    jmp far [bx]
    jmp far fword [bx]
    call far [bx]
""")
subprocess.check_call([ky, "build", "--target", "x86", p16f, "-o", b16f])
expected_16f = bytes.fromhex("cb ca0200 ea34120800 66ea000010000800 9a34120800 ff2f 66ff2f ff1f")
assert open(b16f, "rb").read() == expected_16f
subprocess.check_call([ky, "disasm", "--target", "x86", "--bits", "16", "--format", "asm", b16f, "-o", r16f])
subprocess.check_call([ky, "build", "--target", "x86", r16f, "-o", rb16f])
assert open(rb16f, "rb").read() == expected_16f
print("PASS x86-16: far mode-switch ptr16:16/32 + m16:16/32 + retf exact bytes + round-trip OK")

# 4. Negative x86 checks
for bad_desc, src in [
    ("into in 64-bit", "bits 64\n    into\n"),
    ("cr8 in 32-bit", "bits 32\n    mov eax, cr8\n"),
    ("mov eax, cr0 in 64-bit", "bits 64\n    mov eax, cr0\n"),
    ("rdfsbase in 32-bit", "bits 32\n    rdfsbase eax\n"),
    ("xsave64 in 32-bit", "bits 32\n    xsave64 [eax]\n"),
    ("vmovdqu64 in 32-bit", "bits 32\n    vmovdqu64 zmm0, [eax]\n"),
    ("inc [rdi] ambiguous", "bits 64\n    inc [rdi]\n"),
    ("reg on prefetchw", "bits 64\n    prefetchw rax\n"),
]:
    bp = os.path.join(scratch, "bad.asm")
    bo = os.path.join(scratch, "bad.bin")
    open(bp, "w").write(src)
    r = subprocess.run([ky, "build", "--target", "x86", bp, "-o", bo], capture_output=True)
    if r.returncode == 0:
        print(f"FAIL: expected rejection for {bad_desc}")
        sys.exit(1)
print("PASS x86 negative mode/size checks OK")

# 5. AArch64: all debug/ID/PMU/EL1-3/timer/PSTATE sysregs, indexed DBGBVR/BCR/WVR/WCR & PMEVCNTR/TYPER,
#    generic S<op0>_<op1>_C<n>_C<m>_<op2>, HVC/SMC/ERET/DRPS/HLT/DCPS1-3, barriers, IC/DC/TLBI/AT
a64_pairs = []
sysregs_ro = [
    "mdscr_el1", "oslsr_el1", "osdlr_el1",
    "mdccsr_el0", "dbgdtr_el0", "dbgdtrrx_el0",
    "dbgprcr_el1", "dbgclaimset_el1", "dbgclaimclr_el1", "dbgauthstatus_el1",
    "id_aa64dfr0_el1", "id_aa64dfr1_el1",
    "id_aa64pfr0_el1", "id_aa64pfr1_el1",
    "id_aa64isar0_el1", "id_aa64isar1_el1", "id_aa64isar2_el1",
    "id_aa64mmfr0_el1", "id_aa64mmfr1_el1", "id_aa64mmfr2_el1",
    "midr_el1", "mpidr_el1", "revidr_el1", "ctr_el0",
    "cntfrq_el0", "cntpct_el0", "cntvct_el0",
    "pmcr_el0", "pmcntenset_el0", "pmcntenclr_el0", "pmccntr_el0",
    "pmselr_el0", "pmxevcntr_el0", "pmxevtyper_el0", "pmuserenr_el0",
    "pmovsclr_el0", "pmovsset_el0",
    "spsr_el1", "spsr_el2", "spsr_el3",
    "elr_el1", "elr_el2", "elr_el3",
    "esr_el1", "esr_el2", "esr_el3",
    "far_el1", "far_el2", "far_el3",
    "vbar_el1", "vbar_el2", "vbar_el3",
    "sctlr_el1", "sctlr_el2", "sctlr_el3",
    "tcr_el1", "tcr_el2", "tcr_el3",
    "mair_el1", "mair_el2", "mair_el3",
    "ttbr0_el1", "ttbr1_el1", "ttbr0_el2", "ttbr1_el2", "ttbr0_el3",
    "hcr_el2", "mdcr_el2", "mdcr_el3", "scr_el3",
    "sp_el0", "sp_el1", "sp_el2",
    "tpidr_el0", "tpidr_el1", "tpidr_el2", "tpidr_el3", "tpidrro_el0",
    "currentel", "daif", "spsel", "nzcv", "fpcr", "fpsr",
    "cnthctl_el2", "cntvoff_el2", "cptr_el2",
    "cntkctl_el1", "cpacr_el1", "pan",
    "cntv_ctl_el0", "cntv_cval_el0", "cntv_tval_el0",
    "cntp_ctl_el0", "cntp_cval_el0", "cntp_tval_el0",
    "icc_sre_el1", "icc_pmr_el1", "icc_bpr1_el1", "icc_igrpen1_el1", "icc_iar1_el1",
    "par_el1", "clidr_el1", "ccsidr_el1", "csselr_el1", "dczid_el0",
    "vtcr_el2", "vttbr_el2", "hpfar_el2", "vmpidr_el2", "vpidr_el2",
    "cnthp_ctl_el2", "cnthp_cval_el2", "cnthp_tval_el2",
    "icc_ctlr_el1", "icc_rpr_el1", "icc_hppir1_el1",
]
for i, r in enumerate(sysregs_ro):
    a64_pairs.append((f"mrs x{i%29}, {r}", f"mrs x{i%29}, {r}"))
for i, r in enumerate([
    "oslar_el1", "dbgdtrtx_el0", "mdscr_el1", "vbar_el1", "vbar_el2", "vbar_el3", "hcr_el2", "mdcr_el2", "mdcr_el3", "scr_el3",
    "cnthctl_el2", "cntvoff_el2", "cptr_el2", "cntkctl_el1", "cpacr_el1", "pan",
    "cntv_ctl_el0", "cntv_cval_el0", "cntv_tval_el0", "cntp_ctl_el0", "cntp_cval_el0", "cntp_tval_el0",
    "icc_sre_el1", "icc_pmr_el1", "icc_bpr1_el1", "icc_igrpen1_el1", "icc_eoir1_el1", "icc_sgi1r_el1",
    "par_el1", "csselr_el1",
    "vtcr_el2", "vttbr_el2", "hpfar_el2", "vmpidr_el2", "vpidr_el2",
    "cnthp_ctl_el2", "cnthp_cval_el2", "cnthp_tval_el2",
    "icc_dir_el1", "icc_ctlr_el1", "icc_asgi1r_el1", "icc_sgi0r_el1",
]):
    a64_pairs.append((f"msr {r}, x{(i+2)%29}", f"msr {r}, x{(i+2)%29}"))
for n in range(16):
    for pfx in ("dbgbvr", "dbgbcr", "dbgwvr", "dbgwcr"):
        a64_pairs.append((f"mrs x{n}, {pfx}{n}_el1", f"mrs x{n}, {pfx}{n}_el1"))
        a64_pairs.append((f"msr {pfx}{n}_el1, x{n+1}", f"msr {pfx}{n}_el1, x{n+1}"))
for n in (0, 1, 7, 8, 15, 30):
    a64_pairs.append((f"mrs x5, pmevcntr{n}_el0", f"mrs x5, pmevcntr{n}_el0"))
    a64_pairs.append((f"msr pmevtyper{n}_el0, x6", f"msr pmevtyper{n}_el0, x6"))
for s in ("S3_0_C15_C2_7", "s2_0_c0_c3_1", "S3_4_C11_C12_5"):
    a64_pairs.append((f"mrs x10, {s}", f"mrs x10, {s}"))
    a64_pairs.append((f"msr {s}, x11", f"msr {s}, x11"))
a64_pairs += [
    ("msr spsel, 1", "msr spsel, #1"),
    ("msr pan, 0", "msr pan, #0"),
    ("msr pan, 1", "msr pan, #1"),
    ("msr pan, 0xf", "msr pan, #0xf"),
    ("msr daifset, 0xf", "msr daifset, #0xf"),
    ("msr daifclr, 0x2", "msr daifclr, #0x2"),
    ("hvc 0", "hvc #0"), ("hvc 0x1234", "hvc #0x1234"),
    ("smc 0", "smc #0"), ("smc 0xabcd", "smc #0xabcd"),
    ("hlt 0xf000", "hlt #0xf000"), ("brk 0x10", "brk #0x10"),
    ("eret", "eret"), ("drps", "drps"),
    ("dcps1", "dcps1"), ("dcps1 0x42", "dcps1 #0x42"),
    ("dcps2", "dcps2"), ("dcps2 5", "dcps2 #5"),
    ("dcps3", "dcps3"), ("dcps3 0xffff", "dcps3 #0xffff"),
]
for b in ("oshld", "oshst", "osh", "nshld", "nshst", "nsh", "ishld", "ishst", "ish", "ld", "st", "sy"):
    a64_pairs.append((f"dmb {b}", f"dmb {b}"))
    a64_pairs.append((f"dsb {b}", f"dsb {b}"))
a64_pairs += [("isb", "isb"), ("isb sy", "isb sy")]
for s in [
    "ic ialluis", "ic iallu", "ic ivau, x3",
    "dc zva, x4", "dc ivac, x5", "dc isw, x6", "dc cvac, x7", "dc csw, x8",
    "dc cvau, x9", "dc civac, x10", "dc cisw, x11",
    "dc cvap, x12", "dc cvadp, x13",
    "tlbi vmalle1", "tlbi vmalle1is", "tlbi vmalle1os",
    "tlbi alle1", "tlbi alle1is", "tlbi alle2", "tlbi alle2is", "tlbi alle3", "tlbi alle3is",
    "tlbi vmalls12e1", "tlbi vmalls12e1is",
    "tlbi vae1, x0", "tlbi vae1is, x1", "tlbi aside1, x2", "tlbi aside1is, x3",
    "tlbi vaae1, x4", "tlbi vaae1is, x5", "tlbi vale1, x6", "tlbi vale1is, x7",
    "tlbi vaale1, x8", "tlbi vaale1is, x9",
    "tlbi vae2, x10", "tlbi vae2is, x11", "tlbi vale2, x12", "tlbi vale2is, x13",
    "tlbi vae3, x14", "tlbi vae3is, x15", "tlbi vale3, x16", "tlbi vale3is, x17",
    "tlbi ipas2e1, x18", "tlbi ipas2e1is, x19", "tlbi ipas2le1, x20", "tlbi ipas2le1is, x21",
    "at s1e1r, x0", "at s1e1w, x1", "at s1e0r, x2", "at s1e0w, x3",
    "at s1e2r, x4", "at s1e2w, x5", "at s12e1r, x6", "at s12e1w, x7",
    "at s12e0r, x8", "at s12e0w, x9", "at s1e3r, x10", "at s1e3w, x11",
]:
    a64_pairs.append((s, s))

a_asm = os.path.join(scratch, "a64.asm")
a_bin = os.path.join(scratch, "a64.bin")
a_rt_asm = os.path.join(scratch, "a64_rt.asm")
a_rt_bin = os.path.join(scratch, "a64_rt.bin")
with open(a_asm, "w") as f:
    f.write("bits 64\n")
    for k_s, _ in a64_pairs:
        f.write("    " + k_s + "\n")
subprocess.check_call([ky, "build", "--target", "aarch64", a_asm, "-o", a_bin])
ak_bytes = open(a_bin, "rb").read()

out = subprocess.check_output(["llvm-mc", "--triple=aarch64", "-mattr=+v8.7a", "--show-encoding"],
    input="\n".join(l_s for _, l_s in a64_pairs) + "\n", text=True)
al_bytes = bytearray()
for line in out.splitlines():
    if "encoding: [" in line:
        enc_str = line.split("encoding: [")[1].split("]")[0]
        al_bytes.extend(int(x, 16) for x in enc_str.split(","))
assert ak_bytes == bytes(al_bytes), "AArch64 oracle mismatch!"

subprocess.check_call([ky, "disasm", "--target", "aarch64", "--format", "asm", a_bin, "-o", a_rt_asm])
subprocess.check_call([ky, "build", "--target", "aarch64", a_rt_asm, "-o", a_rt_bin])
assert open(a_rt_bin, "rb").read() == ak_bytes, "AArch64 round-trip mismatch!"
print(f"PASS AArch64: {len(a64_pairs)} forms oracle + round-trip OK")
PY

echo "=== ALL PRIVILEGED/SYSTEM ISA ORACLE & ROUND-TRIP CHECKS PASSED ==="
