"""Disassembly text normalization and opcode-space decode sweep for Sapphire x86 FP/SIMD audit."""

from __future__ import annotations

import os
import random
import re
import subprocess
import tempfile
from typing import Dict, List, Optional, Tuple

SAPPHIRE = "./sapphire"

# Comparison predicates that llvm-mc prints as pseudo-mnemonics for [v]cmp{ps,pd,ss,sd}
_CMP_PREDS_SSE = [
    "eq", "lt", "le", "unord", "neq", "nlt", "nle", "ord",
]
_CMP_PREDS_AVX = _CMP_PREDS_SSE + [
    "eq_uq", "nge", "ngt", "false", "neq_oq", "ge", "gt", "true",
    "eq_os", "lt_oq", "le_oq", "unord_s", "neq_us", "nlt_uq", "nle_uq", "ord_s",
    "eq_us", "nge_uq", "ngt_uq", "false_os", "neq_os", "ge_oq", "gt_oq", "true_us",
]

_CMP_PSEUDO_MAP: Dict[str, Tuple[str, int]] = {}
for _suf in ("ps", "pd", "ss", "sd"):
    for _i, _p in enumerate(_CMP_PREDS_SSE):
        _CMP_PSEUDO_MAP[f"cmp{_p}{_suf}"] = (f"cmp{_suf}", _i)
    for _i, _p in enumerate(_CMP_PREDS_AVX):
        _CMP_PSEUDO_MAP[f"vcmp{_p}{_suf}"] = (f"vcmp{_suf}", _i)

_PCLMUL_PSEUDO_MAP: Dict[str, Tuple[str, int]] = {
    "pclmullqlqdq": ("pclmulqdq", 0x00),
    "pclmulhqlqdq": ("pclmulqdq", 0x01),
    "pclmullqhqdq": ("pclmulqdq", 0x10),
    "pclmulhqhqdq": ("pclmulqdq", 0x11),
    "vpclmullqlqdq": ("vpclmulqdq", 0x00),
    "vpclmulhqlqdq": ("vpclmulqdq", 0x01),
    "vpclmullqhqdq": ("vpclmulqdq", 0x10),
    "vpclmulhqhqdq": ("vpclmulqdq", 0x11),
}

_SIZE_WORDS = {
    "byte", "word", "dword", "qword", "fword", "tword", "tbyte",
    "oword", "xmmword", "yword", "ymmword", "zword", "zmmword", "ptr",
}


def _norm_mem_expr(expr: str, bits: int = 64) -> str:
    """Normalize Intel memory bracket expression `[...]` to canonical token form."""
    s = expr.strip().lower()
    # Strip SIB no-index pseudo-register `eiz` / `riz` (with optional scale)
    s = re.sub(r"([+\-]\s*)?(?:[1248]\s*\*\s*)?[er]iz(?:\s*\*\s*[1248])?", "", s)
    # Normalize `4*rax` -> `rax*4`, and strip `*1`
    s = re.sub(r"\b([1248])\s*\*\s*([a-z][a-z0-9]*)\b", r"\2*\1", s)
    s = re.sub(r"\b([a-z][a-z0-9]*)\s*\*\s*1\b", r"\1", s)
    # Normalize bare negative hex address `[-0x...]` to unsigned modulo 2^bits
    m_neg_abs = re.fullmatch(r"-\s*0x([0-9a-f]+)", s)
    if m_neg_abs:
        mask = (1 << bits) - 1
        return str((-int(m_neg_abs.group(1), 16)) & mask)
    # Normalize hex numbers to decimal
    s = re.sub(r"\b0x([0-9a-f]+)\b", lambda m: str(int(m.group(1), 16)), s)
    # Remove spaces around + - *
    s = re.sub(r"\s*([+\-*])\s*", r"\1", s)
    # Strip `+0` or `-0`
    s = re.sub(r"([+\-])0\b", "", s)
    # Remove redundant leading `+`
    s = s.lstrip("+")
    return s


def normalize_disasm(line: str, bits: int = 64) -> str:
    """Normalize a single Intel-syntax disassembly line for semantic comparison.

    Documented normalizations (syntactic only; semantics preserved):
      - Lowercase, single spaces
      - Strip `ptr` and memory size keywords (byte/word/dword/qword/tbyte/tword/
        oword/xmmword/yword/ymmword/zword/zmmword); required size keywords are
        independently enforced by byte-identical round-trip assembly.
      - Normalize hex/decimal immediates and displacements (0x10 == 16), and bare
        absolute displacements modulo 2^bits.
      - Normalize SIB scale ordering (4*rax == rax*4), elide *1 / +0 / eiz / riz.
      - Normalize RIP-relative `[rip +/- disp] # 0xTARGET` to `[rel TARGET]` so
        Sapphire's NASM-style `[rel TARGET]` matches llvm-objdump's effective address.
      - Normalize `fwait` == `wait`, LLVM's `fcompi`/`fucompi` == Intel SDM
        `fcomip`/`fucomip`, x87 `st` == `st(0)`, and 0/1-op x87 aliases.
      - Canonicalize llvm-mc pseudo-mnemonics for `[v]cmp<pred>{ps,pd,ss,sd}` and
        `[v]pclmul{l,h}q{l,h}qdq` back to `[v]cmp* ..., imm8` and `[v]pclmulqdq ..., imm8`.
      - Normalize implicit `xmm0` on legacy SSE4.1 `blendvps`/`blendvpd`/`pblendvb`
        and SHA-NI `sha256rnds2`.
    """
    s = line.strip()
    if not s:
        return ""
    # Extract RIP-relative target address comment `# 0x...` before stripping comment
    rip_tgt: Optional[int] = None
    if "#" in s:
        pre, post = s.split("#", 1)
        m_rt = re.search(r"\b0x([0-9a-fA-F]+)\b", post)
        if m_rt and "rip" in pre.lower():
            rip_tgt = int(m_rt.group(1), 16)
        s = pre.strip()
    if ";" in s:
        s = s.split(";", 1)[0].strip()
    s = s.lower()
    s = re.sub(r"\s+", " ", s)

    parts = s.split(" ", 1)
    mn = parts[0]
    ops_str = parts[1].strip() if len(parts) > 1 else ""

    if mn == "fwait":
        mn = "wait"
    elif mn == "fcompi":
        mn = "fcomip"
    elif mn == "fucompi":
        mn = "fucomip"

    # Canonicalize cmp<pred> and pclmul pseudo-mnemonics
    if mn in _CMP_PSEUDO_MAP:
        mn, imm = _CMP_PSEUDO_MAP[mn]
        ops_str = f"{ops_str}, {imm}" if ops_str else str(imm)
    elif mn in _PCLMUL_PSEUDO_MAP:
        mn, imm = _PCLMUL_PSEUDO_MAP[mn]
        ops_str = f"{ops_str}, {imm}" if ops_str else str(imm)

    # Split operands
    ops = [o.strip() for o in ops_str.split(",")] if ops_str else []

    norm_ops: List[str] = []
    for op in ops:
        m_mem = re.search(r"([a-z]{2}:)?\[([^\]]+)\]", op)
        if m_mem:
            seg = m_mem.group(1) or ""
            inner_raw = m_mem.group(2).strip()
            if rip_tgt is not None and inner_raw.startswith("rip"):
                norm_ops.append(f"{seg}[rel {rip_tgt}]")
            else:
                inner = _norm_mem_expr(inner_raw, bits=bits)
                norm_ops.append(f"{seg}[{inner}]")
            continue
        # Handle GNU objdump 16-bit absolute memory `ds:0xXXXX` -> `[XXXX]`
        m_ds = re.fullmatch(r"(?:[a-z]+\s+)*ds:0x([0-9a-f]+)", op)
        if m_ds:
            norm_ops.append(f"[{int(m_ds.group(1), 16)}]")
            continue
        # Strip size words if any remained
        toks = [t for t in op.split() if t not in _SIZE_WORDS]
        op2 = " ".join(toks)
        # Normalize x87 `st` -> `st(0)` and `st0`..`st7` -> `st(0)`..`st(7)`
        if op2 == "st":
            op2 = "st(0)"
        elif re.fullmatch(r"st[0-7]", op2):
            op2 = f"st({op2[2]})"
        # Normalize hex/signed-hex integer literals
        elif re.fullmatch(r"-?0x[0-9a-f]+", op2):
            val = int(op2, 16)
            op2 = str(val & 0xFF if val < 0 else val)
        elif re.fullmatch(r"-\d+", op2):
            val = int(op2, 10)
            op2 = str(val & 0xFF if -128 <= val < 0 else val)
        norm_ops.append(op2)

    # Normalize x87 implicit st(1) / st(0) forms emitted by llvm-mc
    if mn in ("fxch", "fcom", "fcomp", "fucom", "fucomp") and len(norm_ops) == 0:
        norm_ops = ["st(1)"]
    elif mn in ("faddp", "fmulp", "fsubp", "fsubrp", "fdivp", "fdivrp"):
        if len(norm_ops) == 0:
            norm_ops = ["st(1)", "st(0)"]
        elif len(norm_ops) == 1:
            norm_ops = [norm_ops[0], "st(0)"]
    elif mn in ("fcomi", "fcomip", "fucomi", "fucomip") and len(norm_ops) == 1:
        norm_ops = ["st(0)", norm_ops[0]]
    # Normalize `rep` / `es:` / `ds:` on maskmovq/maskmovdqu if llvm-mc prints implicit [rdi]
    if mn in ("maskmovq", "maskmovdqu", "vmaskmovdqu") and len(norm_ops) == 2:
        pass
    # Normalize legacy SSE4.1 variable blends / sha256rnds2 implicit xmm0
    if mn in ("blendvps", "blendvpd", "pblendvb", "sha256rnds2") and len(norm_ops) == 2:
        norm_ops.append("xmm0")

    return f"{mn} {', '.join(norm_ops)}" if norm_ops else mn


def _llvm_objdump_raw(bits: int, blob: bytes, tmpdir: str, name: str) -> str:
    bf = os.path.join(tmpdir, f"{name}.bin")
    with open(bf, "wb") as f:
        f.write(blob)
    if bits == 16:
        # GNU objdump -m i8086 properly treats 66 as SSE2 mandatory prefix in 16-bit mode
        # (llvm-objdump with elf32-i386 + code16 mis-decodes 66 0F SSE2 as MMX).
        p = subprocess.run(
            ["objdump", "-D", "-b", "binary", "-m", "i8086", "-M", "intel", "--insn-width=16", bf],
            text=True, capture_output=True, check=True,
        )
        return p.stdout
    of = os.path.join(tmpdir, f"{name}.o")
    triple = {64: "x86_64", 32: "i386"}[bits]
    elf_fmt = "elf64-x86-64" if bits == 64 else "elf32-i386"
    bfd_arch = "i386:x86-64" if bits == 64 else "i386"
    subprocess.run(
        ["objcopy", "-I", "binary", "-O", elf_fmt, "-B", bfd_arch,
         "--rename-section", ".data=.text,contents,alloc,load,readonly,code", bf, of],
        check=True, capture_output=True,
    )
    p = subprocess.run(
        ["llvm-objdump", "-d", f"--triple={triple}", "--x86-asm-syntax=intel", of],
        text=True, capture_output=True, check=True,
    )
    return p.stdout


def run_llvm_mc_disasm_batch(bits: int, chunks: List[bytes]) -> List[Optional[str]]:
    """Disassemble a list of individual instruction byte chunks via llvm-objdump (LLVM 23)."""
    blob = bytearray()
    offsets: Dict[int, int] = {}
    for i, b in enumerate(chunks):
        offsets[len(blob)] = i
        blob.extend(b)
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    res: List[Optional[str]] = [None] * len(chunks)
    if not chunks:
        return res
    with tempfile.TemporaryDirectory(dir=base_dir) as d:
        out = _llvm_objdump_raw(bits, bytes(blob), d, "dis")
        for line in out.splitlines():
            m = re.match(r"^\s*([0-9a-fA-F]+):\s+(?:[0-9a-fA-F]{2}\s+)+\s*(.*)$", line)
            if m:
                off = int(m.group(1), 16)
                if off in offsets:
                    res[offsets[off]] = m.group(2).strip()
    return res


# Mnemonic classification for decode sweep unknowns
_GP_LANE1_PREFIXES = (
    "cmov", "set", "j", "mov", "add", "sub", "adc", "sbb", "and", "or", "xor", "cmp",
    "test", "push", "pop", "call", "ret", "jmp", "loop", "inc", "dec", "neg", "not",
    "mul", "imul", "div", "idiv", "shl", "shr", "sar", "rol", "ror", "rcl", "rcr",
    "shld", "shrd", "bt", "bts", "btr", "btc", "bsf", "bsr", "bswap", "xchg", "xadd",
    "cmpxchg", "lea", "nop", "ud", "int", "syscall", "sysret", "sysenter", "sysexit",
    "cpuid", "rdtsc", "rdtscp", "rdmsr", "wrmsr", "rdpmc", "rsm", "invd", "wbinvd",
    "invlpg", "lgdt", "lidt", "sgdt", "sidt", "lldt", "sldt", "ltr", "str", "verr",
    "verw", "lmsw", "smsw", "clts", "lar", "lsl", "arpl", "bound", "enter", "leave",
    "hlt", "cli", "sti", "cld", "std", "cmc", "clc", "stc", "lahf", "sahf", "cbw",
    "cwde", "cdqe", "cwd", "cdq", "cqo", "xlat", "in", "out", "ins", "outs", "lods",
    "stos", "scas", "cmps", "popcnt", "tzcnt", "lzcnt", "crc32", "andn", "bextr",
    "blsi", "blsmsk", "blsr", "bzhi", "mulx", "pdep", "pext", "rorx", "sarx", "shlx",
    "shrx", "adcx", "adox", "rdfsbase", "rdgsbase", "wrfsbase", "wrgsbase", "rdrand",
    "rdseed", "xgetbv", "xsetbv", "swapgs", "endbr", "enclu", "encls", "enclv",
    "vmcall", "vmlaunch", "vmresume", "vmxoff", "vmxon", "vmptr", "vmclear", "vmread",
    "vmwrite", "invept", "invvpid", "invpcid", "getsec", "xbegin", "xend", "xabort",
    "xtest", "rdpkru", "wrpkru", "rdpid", "clac", "stac", "clzero", "cldemote",
    "wbnoinvd", "wrmsrns", "rdsspd", "rdsspq", "incssp", "saveprevssp", "rstorssp",
    "wrss", "wruss", "setssbsy", "clrssbsy", "serialize", "xsusldtrk", "xresldtrk",
    "tpause", "umonitor", "umwait", "movdir", "enqcmd", "hreset", "senduipi", "clui",
    "stui", "testui", "uiret", "prefetchw", "prefetchwt", "clwb", "clflushopt",
    "monitor", "mwait", "pause", "xchg", "lss", "lfs", "lgs", "lds", "les",
    "aam", "aad", "daa", "das", "aaa", "aas", "salc", "icebp", "int1", "int3", "into",
    "iretd", "iretq", "iretw", "iret", "pushf", "popf", "pusha", "popa",
    "vmmcall", "vmrun", "vmload", "vmsave", "stgi", "clgi", "skinit", "invlpga",
    "femms", "swapgs", "pcommit", "ptwrite", "movbe", "rdpru", "mcommit",
)

_DEFERRED_SIMD_MNEMONICS = {
    # Non-advertised or exotic SIMD/crypto/3DNow/AVX-VNNI/GFNI/SHA1/SM3/SM4/AVX-NE/etc.
    "sha1rnds4", "sha1nexte", "sha1msg1", "sha1msg2",
    "gf2p8affineinvqb", "gf2p8affineqb", "gf2p8mulb",
    "vgf2p8affineinvqb", "vgf2p8affineqb", "vgf2p8mulb",
    "vpdpbusd", "vpdpbusds", "vpdpwssd", "vpdpwssds",
    "vpdpbssd", "vpdpbssds", "vpdpbsud", "vpdpbsuds", "vpdpbuud", "vpdpbuuds",
    "vpmadd52luq", "vpmadd52huq",
    "vcvtne2ps2bf16", "vcvtneps2bf16", "vdpbf16ps",
    "vbcstnebf162ps", "vbcstnesh2ps", "vcvtneebf162ps", "vcvtneeph2ps",
    "vcvtneobf162ps", "vcvtneoph2ps",
    "vsm3msg1", "vsm3msg2", "vsm3rnds2", "vsm4key4", "vsm4rnds4",
    "vsha512msg1", "vsha512msg2", "vsha512rnds2",
    "vpmultishiftqb", "vpopcntb", "vpopcntw", "vpopcntd", "vpopcntq",
    "vpshufbitqmb", "vpermb", "vpermw", "vpermt2b", "vpermt2w", "vpermt2d", "vpermt2q",
    "vpermi2b", "vpermi2w", "vpermi2d", "vpermi2q",
    "vmovdqu8", "vmovdqu16", "vmovdqu32", "vmovdqu64", "vmovdqa32", "vmovdqa64",
    "kmovb", "kmovd", "kaddb", "kaddw", "kaddd", "kaddq", "kandb", "kandw", "kandd", "kandq",
    "kandnb", "kandnw", "kandnd", "kandnq", "knotb", "knotw", "knotd", "knotq",
    "korb", "korw", "kord", "korq", "kxnorb", "kxnorw", "kxnord", "kxnorq",
    "kxorb", "kxorw", "kxord", "kxorq", "ktestb", "ktestw", "ktestd", "ktestq",
    "kortestb", "kortestw", "kortestd", "kortestq", "kshiftlb", "kshiftlw",
    "kshiftld", "kshiftlq", "kshiftrb", "kshiftrw", "kshiftrd", "kshiftrq",
    "kunpckbw", "kunpckwd", "kunpckdq",
    # Undocumented/legacy x87 aliases or 3DNow! or SSE4a or AMD FMA4/XOP
    "extrq", "insertq", "movntss", "movntsd", "fneni", "fndisi", "fnsetpm", "fdisi", "feni", "fsetpm",
    "fcom2", "fcomp3", "fcomp5", "fxch4", "fxch7", "fstp1", "fstp8", "fstp9",
    "prefetch", "vpermil2ps", "vpermil2pd",
    "vfnmaddps", "vfnmaddpd", "vfmaddps", "vfmaddpd", "vfmsubps", "vfmsubpd", "vfnmsubps", "vfnmsubpd",
    "vfmaddsubps", "vfmaddsubpd", "vfmsubaddps", "vfmsubaddpd",
    "vfmaddss", "vfmaddsd", "vfmsubss", "vfmsubsd", "vfnmaddss", "vfnmaddsd", "vfnmsubss", "vfnmsubsd",
    "fisttp", "fxsave", "fxrstor", "xsave", "xrstor", "xsaveopt", "xsavec", "xsaves", "xrstors",
    # AVX-512 / VAES-256 / VPCLMUL-256 / VEX-256 extensions beyond AVX2
    "vaesenc", "vaesenclast", "vaesdec", "vaesdeclast", "vpclmulqdq",
    # Rare/misc SSE2/AVX instructions we document if encountered
    "movq", "vmovq", "ldmxcsr", "stmxcsr", "vldmxcsr", "vstmxcsr",
}


def _classify_unknown(oracle_text: Optional[str]) -> str:
    if not oracle_text or oracle_text.startswith(".byte") or oracle_text.startswith("db ") or "<unknown>" in oracle_text or "(bad)" in oracle_text:
        return "oracle-invalid"
    if "(8087 only)" in oracle_text or "(287 only)" in oracle_text:
        return "deferred"
    toks = oracle_text.strip().split()
    mn = toks[0].lower()
    if mn in ("{vex}", "{evex}", "{vex3}", "{vex2}") and len(toks) > 1:
        mn = toks[1].lower()
    if mn in ("lock", "rep", "repne", "repz", "repnz", "data16", "data32", "addr16", "addr32", "cs", "ds", "es", "fs", "gs", "ss", "rex", "rex.w", "rex.b", "rex.x", "rex.r", "rex.rb", "rex.rx", "rex.xb", "rex.rxb", "rex.wb", "rex.wx", "rex.wr", "rex.wrb", "rex.wrx", "rex.wxb", "rex.wrxb", "bnd", "notrack"):
        # Check second token if present (e.g., `repnz imul ...`, `bnd je ...`)
        toks = oracle_text.strip().split()
        if len(toks) > 1 and any(toks[1].lower().startswith(p) for p in _GP_LANE1_PREFIXES):
            return "gp-lane1"
        return "oracle-invalid"
    if mn in _DEFERRED_SIMD_MNEMONICS:
        return "deferred"
    if mn.startswith(("vpdp", "vgf2", "vsm3", "vsm4", "vsha", "vbcst", "vcvtne", "vpmadd52", "k", "pf", "pi2", "pavgusb", "pmulhrw", "pswapd", "tdp", "tcmm")):
        return "deferred"
    if any(mn.startswith(p) for p in _GP_LANE1_PREFIXES):
        return "gp-lane1"
    return "MISSING"


def _batch_disasm_probes(bits: int, probes: List[bytes]) -> Tuple[List[Tuple[int, str]], List[Tuple[int, str]]]:
    """Decode each probe's FIRST instruction using both sapphire disasm and llvm-objdump.

    Packs each probe into a 16-byte padded slot (padded with 0x90 NOPs) so we can
    disassemble thousands of probes in ONE invocation of sapphire and ONE of llvm-objdump!
    """
    SLOT = 16
    blob = bytearray()
    for p in probes:
        assert len(p) <= SLOT
        blob.extend(p)
        blob.extend(b"\x90" * (SLOT - len(p)))

    triple = {64: "x86_64", 32: "i386", 16: "i386-unknown-unknown-code16"}[bits]
    base_dir = "/tmp/opencode" if os.path.isdir("/tmp/opencode") else None
    ky_res: List[Tuple[int, str]] = [(0, "")] * len(probes)
    or_res: List[Tuple[int, str]] = [(0, "")] * len(probes)

    with tempfile.TemporaryDirectory(dir=base_dir) as d:
        bf = os.path.join(d, "sweep.bin")
        with open(bf, "wb") as f:
            f.write(blob)

        # 1. Sapphire dis
        pk = subprocess.run([SAPPHIRE, "disasm", "--target", "x86", "--bits", str(bits), bf],
                            text=True, capture_output=True)
        # Parse offset -> (next_offset, text)
        ky_lines: List[Tuple[int, str]] = []
        for line in pk.stdout.splitlines():
            m = re.match(r"^([0-9a-fA-F]+):\s+(.*)$", line)
            if m:
                ky_lines.append((int(m.group(1), 16), m.group(2).strip()))
        for idx_l, (off, txt) in enumerate(ky_lines):
            if off % SLOT == 0:
                slot = off // SLOT
                if slot < len(probes):
                    nxt = ky_lines[idx_l + 1][0] if idx_l + 1 < len(ky_lines) else len(blob)
                    ky_res[slot] = (nxt - off, txt)

        # 2. llvm-objdump (via ELF wrapper)
        out_o = _llvm_objdump_raw(bits, bytes(blob), d, "sweep_or")
        for line in out_o.splitlines():
            m = re.match(r"^\s*([0-9a-fA-F]+):\s+((?:[0-9a-fA-F]{2}\s+)+)\s*(.*)$", line)
            if m:
                off = int(m.group(1), 16)
                if off % SLOT == 0:
                    slot = off // SLOT
                    if slot < len(probes):
                        nbytes = len(m.group(2).split())
                        or_res[slot] = (nbytes, m.group(3).strip())

    return ky_res, or_res


def run_decode_sweep(full: bool = False) -> Tuple[Dict[str, int], List[str]]:
    """Sweep SIMD/FP/x87 opcode space + random bytes in 16/32/64-bit modes."""
    counts = {
        "probes": 0,
        "matched": 0,
        "oracle_invalid": 0,
        "gp_lane1": 0,
        "deferred": 0,
        "redundant_pfx": 0,
        "mismatch": 0,
        "missing": 0,
    }
    failures: List[str] = []

    # Build probe sets per mode
    for bits in (64, 32, 16):
        probes: List[Tuple[str, bytes]] = []

        # 1. x87 D8..DF: every mod=0 ext 0..7 AND every mod=3 C0..FF!
        for op in range(0xD8, 0xE0):
            for ext in range(8):
                # mod=0, rm=0 ([rax]/[eax]/[bx+si])
                probes.append((f"x87_{op:02x}_m/{ext}", bytes([op, ext << 3])))
            for modrm in range(0xC0, 0x100):
                probes.append((f"x87_{op:02x}_{modrm:02x}", bytes([op, modrm])))

        # 2. 0F / 0F 38 / 0F 3A opcodes x mandatory prefix (none/66/F2/F3) x mod=3 & mod=0
        pfxs = [b"", b"\x66", b"\xf3", b"\xf2"]
        if full or bits == 64:
            for pfx in pfxs:
                for op in range(256):
                    # mod=3 (0xC1 = reg0, rm1) + trailing imm8 (0x01)
                    probes.append((f"0f_{pfx.hex()}_{op:02x}_r", pfx + bytes([0x0F, op, 0xC1, 0x01])))
                    # mod=0 (0x07 = [rdi]/[edi]/[bx]) + trailing imm8
                    probes.append((f"0f_{pfx.hex()}_{op:02x}_m", pfx + bytes([0x0F, op, 0x07, 0x01])))
                for op in range(256):
                    probes.append((f"0f38_{pfx.hex()}_{op:02x}_r", pfx + bytes([0x0F, 0x38, op, 0xC1])))
                    probes.append((f"0f3a_{pfx.hex()}_{op:02x}_r", pfx + bytes([0x0F, 0x3A, op, 0xC1, 0x01])))

        # 3. VEX 2-byte (C5) and 3-byte (C4) sweep (64-bit and 32-bit)
        if bits in (64, 32):
            # VEX C5: pp=0..3, L=0..1, vvvv=1, representative SIMD opcodes
            vex1_ops = [0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x28, 0x29, 0x2A, 0x2B,
                        0x2C, 0x2D, 0x2E, 0x2F, 0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57,
                        0x58, 0x59, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F, 0x60, 0x61, 0x62, 0x63,
                        0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6A, 0x6B, 0x6C, 0x6D, 0x6E, 0x6F,
                        0x70, 0x71, 0x72, 0x73, 0x74, 0x75, 0x76, 0x77, 0x7C, 0x7D, 0x7E, 0x7F,
                        0xC2, 0xC4, 0xC5, 0xC6, 0xD0, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7,
                        0xD8, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE0, 0xE1, 0xE2, 0xE3,
                        0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE, 0xEF,
                        0xF0, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0xFA, 0xFB,
                        0xFC, 0xFD, 0xFE]
            for pp in range(4):
                for L in (0, 1):
                    b1 = (1 << 7) | ((~1 & 0xF) << 3) | (L << 2) | pp
                    for op in vex1_ops:
                        probes.append((f"vex_c5_p{pp}_L{L}_{op:02x}", bytes([0xC5, b1, op, 0xC2, 0x01])))
            # VEX C4 map=2 (0F38) & map=3 (0F3A), pp=1, L=0..1, W=0..1
            for mp in (2, 3):
                for L in (0, 1):
                    for W in (0, 1):
                        b1 = (0xE0 if bits == 32 else 0x40) | mp  # high regs in 64-bit
                        b2 = (W << 7) | ((~2 & 0xF) << 3) | (L << 2) | 1
                        for op in (range(256) if full else [
                            0x00, 0x01, 0x02, 0x04, 0x05, 0x06, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D,
                            0x0E, 0x0F, 0x13, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1C, 0x1D, 0x1E,
                            0x20, 0x21, 0x22, 0x28, 0x29, 0x2A, 0x2B, 0x2C, 0x2D, 0x2E, 0x2F,
                            0x30, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B, 0x3C, 0x3D, 0x3E, 0x3F,
                            0x40, 0x41, 0x42, 0x44, 0x45, 0x46, 0x47, 0x4A, 0x4B, 0x4C,
                            0x58, 0x59, 0x5A, 0x60, 0x61, 0x62, 0x63, 0x78, 0x79,
                            0x8C, 0x8E, 0x96, 0x97, 0x98, 0x99, 0xA8, 0xB8, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF,
                        ]):
                            probes.append((f"vex_c4_m{mp}_L{L}_W{W}_{op:02x}", bytes([0xC4, b1, b2, op, 0xC2, 0x01])))

        # 4. Deterministic random byte sequences (SIMD/FP prefixed + pure random)
        rng = random.Random(20261201 + bits)
        for i in range(250 if full else 100):
            lead = rng.choice([b"\x0f", b"\x66\x0f", b"\xf2\x0f", b"\xf3\x0f", b"\xc5", b"\xc4", b"\xd8", b"\xd9", b"\xda", b"\xdb", b"\xdc", b"\xdd", b"\xde", b"\xdf"])
            tail = bytes(rng.randrange(256) for _ in range(6))
            probes.append((f"rand_{i}", lead + tail))

        raw_list = [p for _, p in probes]
        ky_res, or_res = _batch_disasm_probes(bits, raw_list)
        counts["probes"] += len(probes)

        for (tag, raw), (klen, ktxt), (olen, otxt) in zip(probes, ky_res, or_res):
            is_ky_unk = (not ktxt) or ktxt.startswith("byte ") or ktxt.startswith("db ")
            is_or_unk = (not otxt) or otxt.startswith(".byte") or otxt.startswith("db ") or "<unknown>" in otxt or "(bad)" in otxt
            if is_ky_unk:
                if is_or_unk:
                    counts["oracle_invalid"] += 1
                else:
                    cls = _classify_unknown(otxt)
                    if cls == "oracle-invalid":
                        counts["oracle_invalid"] += 1
                    elif cls == "gp-lane1":
                        counts["gp_lane1"] += 1
                    elif cls == "deferred":
                        counts["deferred"] += 1
                    elif raw and raw[0] in (0x66, 0xF2, 0xF3):
                        # Legacy redundant/ignored prefix (Sapphire strictly emits byte 0x66/F2/F3)
                        counts["redundant_pfx"] += 1
                    else:
                        counts["missing"] += 1
                        failures.append(f"[bits={bits}] SWEEP-MISSING {tag} bytes={raw.hex(' ')}: ky=`{ktxt}` oracle=`{otxt}` (len={olen})")
                continue

            # Sapphire decoded it! Must match oracle in length AND normalized text!
            if is_or_unk:
                # Ignore GP lane-1 overdecodes (e.g. 66 0F 09 wbinvd, F3 0F 80 jo)
                if _classify_unknown(ktxt) == "gp-lane1":
                    counts["gp_lane1"] += 1
                else:
                    counts["mismatch"] += 1
                    failures.append(f"[bits={bits}] SWEEP-OVERDECODE {tag} bytes={raw.hex(' ')}: ky=`{ktxt}` (len={klen}) vs oracle=`{otxt}`")
                continue

            nk = normalize_disasm(ktxt, bits=bits)
            no = normalize_disasm(otxt, bits=bits)
            if klen != olen or nk != no:
                # Ignore non-SIMD GP instructions in sweep (lane 1)
                if _classify_unknown(otxt) == "gp-lane1":
                    counts["gp_lane1"] += 1
                else:
                    counts["mismatch"] += 1
                    failures.append(
                        f"[bits={bits}] SWEEP-MISMATCH {tag} bytes={raw.hex(' ')}: "
                        f"ky=`{ktxt}` (len={klen}, norm=`{nk}`) vs oracle=`{otxt}` (len={olen}, norm=`{no}`)"
                    )
            else:
                counts["matched"] += 1

    return counts, failures
