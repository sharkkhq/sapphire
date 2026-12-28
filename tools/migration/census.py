#!/usr/bin/env python3
"""
Reproducible census, call-graph, interface, and classification analyzer
for Sapphire's self-hosted AArch64 toolchain (src/*.asm + imported std/gpu/*.asm).

Usage:
    python3 tools/migration/census.py --json .cache/migration/census.json
    python3 tools/migration/census.py --summary
"""

import argparse
import json
import re
import subprocess
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path("/home/sky/Projects/sapphire")
SRC_FILES = sorted((ROOT / "src").glob("*.asm"))
GPU_FILES = [
    ROOT / "std/gpu/shader_ir.hydro",
    ROOT / "std/gpu/adreno/ir3.hydro",
    ROOT / "std/gpu/amd/rdna.hydro",
    ROOT / "std/gpu/spirv.hydro",
]

# Module alias -> file stem mapping from src/sapphire.asm
MOD_TO_FILE = {
    "sapphire": "src/sapphire.asm",
    "shdr": "src/shader.asm",
    "shir": "std/gpu/shader_ir.hydro",
    "gpu_ir3": "std/gpu/adreno/ir3.hydro",
    "gpu_spv": "std/gpu/spirv.hydro",
    "gpu_rdna": "std/gpu/amd/rdna.hydro",
}
for f in SRC_FILES:
    MOD_TO_FILE[f.stem] = str(f.relative_to(ROOT))

LEX_RE = re.compile(r'''"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|//[^\n]*|/\*[\s\S]*?\*/''')
LABEL_RE = re.compile(r'^\s*(\.?[A-Za-z_]\w*):\s*')
REG_RE = re.compile(r'(?<![\w.])([wx])(30|[12][0-9]|[0-9])(?!\w)', re.IGNORECASE)
SP_RE = re.compile(r'(?<![\w.])sp(?!\w)', re.IGNORECASE)
ZR_RE = re.compile(r'(?<![\w.])([wx]zr)(?!\w)', re.IGNORECASE)
VEC_RE = re.compile(r'(?<![\w.])([vqdshb])(3[01]|[12][0-9]|[0-9])(?:\.\w+)?(?!\w)', re.IGNORECASE)

# AArch64 instruction sets
ALU_3OP = {"add", "sub", "and", "orr", "eor", "mul", "lsl", "lsr", "asr"}
MEM_OPS = {"ldr", "ldrb", "ldrh", "ldrsb", "ldrsh", "ldrsw", "str", "strb", "strh", "ldur", "stur"}
MEM_SCALE = {"ldrb": 0, "ldrsb": 0, "strb": 0, "ldrh": 1, "ldrsh": 1, "strh": 1,
             "ldrsw": 2, "ldr": None, "str": None}  # ldr/str depend on w(2) vs x(3)
PAIR_OPS = {"ldp", "stp"}
BRANCH_OPS = {"b", "bl", "ret", "cbz", "cbnz", "tbz", "tbnz", "br", "blr"}
CMP_OPS = {"cmp", "cmn", "tst"}
MOV_OPS = {"mov", "movz", "movk", "movn", "movi"}
CSEL_OPS = {"csel", "cset", "csinc", "cinc", "cneg", "csinv", "csneg", "csetm"}
FLAG_WRITE_ALU = {"adds", "subs", "ands", "bics", "negs", "adc", "adcs", "sbc", "sbcs", "ngc", "ngcs"}
DIV_MULH_CLZ = {"udiv", "sdiv", "umulh", "smulh", "clz", "cls", "rbit", "rev", "rev16", "rev32"}
BITFIELD_OTHER = {"ubfx", "sbfx", "bfi", "bfxil", "bic", "orn", "eon", "ror", "extr",
                  "sxtb", "sxth", "sxtw", "uxtb", "uxth", "uxtw", "madd", "msub", "mneg",
                  "neg", "mvn", "lslv", "lsrv", "asrv", "rorv", "smull", "umull", "smaddl", "umaddl"}
ADR_OPS = {"adr", "adrp"}
SYS_OPS = {"svc", "nop", "dmb", "dsb", "isb", "brk", "hlt", "yield", "mrs", "msr"}
FP_OPS = {"fadd", "fsub", "fmul", "fdiv", "fmov", "fcmp", "fcmpe", "fcvt", "fcvtzs", "fcvtzu",
          "scvtf", "ucvtf", "fneg", "fabs", "fsqrt", "fmadd", "fmsub", "fcsel", "fmin", "fmax",
          "frintm", "frintp", "frintz", "frintn", "dup", "ins", "umov", "smov", "ld1", "st1",
          "cnt", "addv", "eor3", "ext", "uzp1", "uzp2", "zip1", "zip2", "trn1", "trn2"}

ALL_A64_OPS = (ALU_3OP | MEM_OPS | PAIR_OPS | BRANCH_OPS | CMP_OPS | MOV_OPS |
               CSEL_OPS | FLAG_WRITE_ALU | DIV_MULH_CLZ | BITFIELD_OTHER |
               ADR_OPS | SYS_OPS | FP_OPS)

DIRECTIVE_KW = {
    "byte", "word", "dword", "qword", "fill", "align", "padto", "org", "bits",
    "struct", "enum", "end", "assert", "import", "include", "emit", "region",
    "contract", "inputs", "outputs", "clobbers", "stack_max", "stack_net", "noreturn", "callback",
    "if_arch", "elseif_arch", "if_abi", "elseif_abi", "else", "frame", "pin",
}

BCOND_RE = re.compile(r'^b\.(eq|ne|cs|hs|cc|lo|mi|pl|vs|vc|hi|ls|ge|lt|gt|le|al|nv)$')
GP_SINGLE_RE = re.compile(r'^[wx](30|[12][0-9]|[0-9])$', re.IGNORECASE)
IMM_RE = re.compile(r'^#?(-?(?:0x[0-9a-f]+|[0-9]+))$', re.IGNORECASE)


def parse_imm(tok):
    m = IMM_RE.match(tok.strip())
    if not m:
        return None
    s = m.group(1)
    try:
        return int(s, 16) if s.lower().startswith(("0x", "-0x")) else int(s, 10)
    except ValueError:
        return None


def strip_comments_keep_lines(raw):
    def repl(m):
        s = m.group(0)
        if s.startswith("/"):
            return "\n" * s.count("\n")
        return "LITERAL"
    return LEX_RE.sub(repl, raw)


def is_a64_op(op):
    return op in ALL_A64_OPS or bool(BCOND_RE.match(op))


def extract_regs(text):
    """Return list of (width 'w'|'x', num int) for all GP register tokens."""
    return [(m.group(1).lower(), int(m.group(2))) for m in REG_RE.finditer(text)]


def parse_file(path: Path):
    rel = str(path.relative_to(ROOT))
    raw = path.read_text()
    raw_lines = raw.splitlines()
    stripped = strip_comments_keep_lines(raw)
    lines = stripped.splitlines()

    contracts = {}
    in_struct = False
    in_enum = False
    in_contract = None
    do_depth = 0
    do_aliases = {}  # alias -> reg num (within current do block)

    routines = []
    cur = None
    pending_comments = []

    def finalize_cur(end_line):
        nonlocal cur
        if cur is not None:
            cur["end_line"] = end_line
            if cur["insn_sites"] > 0:
                routines.append(cur)
            cur = None

    for idx, line in enumerate(lines, 1):
        raw_line = raw_lines[idx - 1]
        # Track preceding comment lines for signature extraction
        s_raw = raw_line.strip()
        if s_raw.startswith("//"):
            pending_comments.append(s_raw[2:].strip())
            if len(pending_comments) > 8:
                pending_comments.pop(0)

        s = line.strip()
        if not s:
            continue

        # Handle struct / enum / contract blocks
        first_tok = s.split()[0].lower()
        if in_struct:
            if first_tok == "end":
                in_struct = False
            continue
        if in_enum:
            if first_tok == "end":
                in_enum = False
            continue
        if in_contract is not None:
            if first_tok == "end":
                in_contract = None
            else:
                parts = s.split(None, 1)
                ckey = parts[0].lower()
                cval = parts[1].strip() if len(parts) > 1 else ""
                contracts[in_contract][ckey] = cval
            continue

        if first_tok == "struct":
            in_struct = True
            pending_comments.clear()
            continue
        if first_tok == "enum":
            in_enum = True
            pending_comments.clear()
            continue
        if first_tok in ("align", "padto"):
            continue
        if first_tok == "contract":
            parts = s.split()
            if len(parts) >= 2:
                cname = parts[1]
                in_contract = cname
                contracts[cname] = {"line": idx}
            pending_comments.clear()
            continue

        # Check for label at start of line
        m_lbl = LABEL_RE.match(line)
        rest_text = s
        if m_lbl:
            lbl = m_lbl.group(1)
            rest_text = line[m_lbl.end():].strip()
            if not lbl.startswith("."):
                finalize_cur(idx - 1)
                cur = {
                    "file": rel,
                    "name": lbl,
                    "start_line": idx,
                    "end_line": idx,
                    "doc_comments": list(pending_comments),
                    "insn_sites": 0,
                    "native_sites": 0,
                    "do_sites": 0,
                    "has_do": False,
                    "has_frame": False,
                    "regs": set(),         # ints 0..30
                    "w_regs": set(),       # ints 0..30 used as wN
                    "uses_sp": False,
                    "uses_zr": False,
                    "uses_vec": False,
                    "x29_nonpro": 0,
                    "x30_nonpro": 0,
                    "sp_pro_epi": 0,
                    "sp_tricks": 0,
                    "sp_trick_lines": [],
                    "constructs": Counter(),
                    "ops": Counter(),
                    "calls_out": [],       # (kind 'bl'|'tail_b'|'blr', target, line)
                    "syscalls": [],        # (line, syscall_name_or_unknown)
                    "ret_count": 0,
                    "prev_op": None,
                    "prev_line_was_cmp": False,
                    "prev_mov_x8": None,
                    "first_write_regs": set(),
                    "read_before_write": set(),
                    "written_before_ret": set(),
                    "last_writes": [],     # recent dst regs for return heuristic
                    "all_lines": [],       # for small post-passes
                    "local_data_labels": 0,
                }
                pending_comments.clear()
                do_depth = 0
                do_aliases = {}
            else:
                # Local label inside routine; reset cmp tracking
                if cur is not None:
                    cur["prev_line_was_cmp"] = False
                    if rest_text and rest_text.split()[0].lower() in ("byte", "word", "dword", "qword", "fill"):
                        cur["local_data_labels"] += 1
            if not rest_text:
                continue
        else:
            if not s_raw.startswith("//"):
                pending_comments.clear()

        if cur is None:
            continue

        toks = rest_text.split(None, 1)
        op = toks[0].lower()
        args = toks[1].strip() if len(toks) > 1 else ""

        # Track frame directive
        if op == "frame":
            cur["has_frame"] = True
            continue

        # Track do ... end blocks
        if op == "do":
            cur["has_do"] = True
            do_depth += 1
            continue
        if do_depth > 0:
            if op in ("if", "while", "repeat", "match"):
                do_depth += 1
                cur["insn_sites"] += 1
                cur["do_sites"] += 1
                if "flags." in rest_text.lower():
                    cur["constructs"]["flags_consumer"] += 1
                continue
            if op == "end":
                do_depth -= 1
                if do_depth == 0:
                    do_aliases = {}
                continue
            if op in ("elseif", "else", "until", "break", "continue", "when"):
                if "flags." in rest_text.lower():
                    cur["constructs"]["flags_consumer"] += 1
                if op in ("elseif", "until"):
                    cur["insn_sites"] += 1
                    cur["do_sites"] += 1
                continue
            if op == "let":
                # Parse `let name @ x19, name2 @ x20`
                for m_let in re.finditer(r'([A-Za-z_]\w*)\s*@\s*([wx])(30|[12][0-9]|[0-9])\b', args, re.I):
                    rnum = int(m_let.group(3))
                    do_aliases[m_let.group(1)] = rnum
                    cur["regs"].add(rnum)
                    if m_let.group(2).lower() == "w":
                        cur["w_regs"].add(rnum)
                continue
            # Scoped assignment (contains '=' and not a native op)
            if not is_a64_op(op) and "=" in rest_text:
                cur["insn_sites"] += 1
                cur["do_sites"] += 1
                # Record aliased regs
                for w, r in extract_regs(rest_text):
                    cur["regs"].add(r)
                    if w == "w":
                        cur["w_regs"].add(r)
                continue

        if op in DIRECTIVE_KW:
            continue

        if not is_a64_op(op):
            # Constant assignment or unknown directive
            continue

        # --- Native AArch64 instruction site ---
        cur["insn_sites"] += 1
        cur["native_sites"] += 1
        cur["ops"][op] += 1

        # Extract registers
        reg_list = extract_regs(args)
        for w, r in reg_list:
            cur["regs"].add(r)
            if w == "w":
                cur["w_regs"].add(r)
        if SP_RE.search(args):
            cur["uses_sp"] = True
        if ZR_RE.search(args):
            cur["uses_zr"] = True
            cur["constructs"]["zr_use"] += 1
        if op in FP_OPS or (op not in BRANCH_OPS and VEC_RE.search(args)):
            # Avoid false positive on labels/symbols like 'b0' in branch/adr/cmp
            if op in FP_OPS:
                cur["uses_vec"] = True
                cur["constructs"]["neon_fp"] += 1

        if any(w == "w" for w, _ in reg_list):
            cur["constructs"]["w_ops"] += 1

        # Track x8 for syscall identification
        if op == "mov" and re.match(r'^x8\s*,', args, re.I):
            cur["prev_mov_x8"] = args.split(",", 1)[1].strip()

        # Syscall
        if op == "svc":
            cur["constructs"]["svc"] += 1
            cur["syscalls"].append((idx, cur["prev_mov_x8"] or "unknown"))

        # Returns
        if op == "ret":
            cur["ret_count"] += 1

        # Calls & branches
        if op == "bl":
            cur["calls_out"].append(("bl", args.split()[0], idx))
        elif op == "b":
            tgt = args.split()[0]
            if not tgt.startswith("."):
                cur["calls_out"].append(("tail_b", tgt, idx))
        elif op == "blr":
            cur["constructs"]["computed_br"] += 1
            cur["calls_out"].append(("blr", args, idx))
        elif op == "br":
            cur["constructs"]["computed_br"] += 1
            cur["constructs"]["pc_rel_table"] += 1

        # Classify SP vs non-SP pairs and SP tricks
        is_sp_mem = bool(re.search(r'\[\s*sp\b', args, re.I))
        if op in PAIR_OPS:
            if is_sp_mem:
                cur["constructs"]["pairs_sp"] += 1
                cur["sp_pro_epi"] += 1
            else:
                cur["constructs"]["pairs_nonsp"] += 1
        elif SP_RE.search(args):
            # Check if standard prologue/epilogue SP use
            # Standard: sub sp, sp, #k / add sp, sp, #k / str/ldr xR, [sp, #k]
            if op in ("str", "ldr") and re.search(r'\[\s*sp\s*,\s*-?\d+\s*\]!', args, re.I):
                # Dynamic push/pop mid-function like str x2, [sp, -16]!
                cur["sp_tricks"] += 1
                cur["sp_trick_lines"].append((idx, rest_text))
            elif op in ("str", "ldr") and re.search(r'\[\s*sp\s*\]\s*,', args, re.I):
                cur["sp_tricks"] += 1
                cur["sp_trick_lines"].append((idx, rest_text))
            elif op in ("add", "sub") and re.match(r'^sp\s*,\s*sp\s*,', args, re.I):
                cur["sp_pro_epi"] += 1
            elif op in ("str", "ldr", "strb", "ldrb", "strh", "ldrh") and is_sp_mem:
                cur["sp_pro_epi"] += 1
            else:
                # e.g. add x2, sp, 56 (stack buffer address), mov x29, sp, mov sp, x29, etc.
                cur["sp_tricks"] += 1
                cur["sp_trick_lines"].append((idx, rest_text))

        # Check x29 / x30 usage outside prologue/epilogue pairs/saves
        for _, r in reg_list:
            if r == 29:
                if not (op in ("stp", "ldp", "str", "ldr") and is_sp_mem):
                    cur["x29_nonpro"] += 1
            elif r == 30:
                if not (op in ("stp", "ldp", "str", "ldr") and is_sp_mem):
                    cur["x30_nonpro"] += 1

        # Native-only construct checks
        if op in CSEL_OPS:
            cur["constructs"]["csel_cset"] += 1
            cur["constructs"]["flags_consumer"] += 1
        if op in FLAG_WRITE_ALU:
            cur["constructs"]["flags_consumer"] += 1
        if op in ("cmn", "tst"):
            cur["constructs"]["flags_consumer"] += 1
        if BCOND_RE.match(op):
            if not cur["prev_line_was_cmp"]:
                cur["constructs"]["flags_consumer"] += 1
        if op in ADR_OPS:
            cur["constructs"]["adr_adrp"] += 1
        if op in DIV_MULH_CLZ:
            cur["constructs"]["div_mulh_clz"] += 1
        if op in BITFIELD_OTHER:
            cur["constructs"]["bitfield_other"] += 1
        if op in ("tbz", "tbnz"):
            cur["constructs"]["tbz_tbnz"] += 1
        if op == "asr":
            cur["constructs"]["asr"] += 1
        if op in ("movz", "movk", "movn", "movi"):
            cur["constructs"]["large_imm"] += 1

        # Check pre/post-indexed non-SP memory ops
        if op in MEM_OPS and not is_sp_mem:
            if re.search(r'\]!|\],\s*[^,\s]', args):
                cur["constructs"]["pre_post_idx_nonsp"] += 1
            # Check shifted index in memory op
            m_sh = re.search(r'\[\s*[wx]\d+\s*,\s*([wx]\d+)\s*,\s*(lsl|lsr|asr|uxtw|sxtw)\s+#?(\d+)\s*\]', args, re.I)
            if m_sh:
                sh_op = m_sh.group(2).lower()
                sh_amt = int(m_sh.group(3))
                # Portable allows [base + idx * access_bytes]: lsl 1 for 16b, lsl 2 for 32b, lsl 3 for 64b
                dst_tok = args.split(",")[0].strip().lower()
                expected = MEM_SCALE.get(op)
                if expected is None:
                    expected = 2 if dst_tok.startswith("w") else 3
                if not (sh_op == "lsl" and sh_amt == expected):
                    cur["constructs"]["shifted_mem"] += 1

        # Check ALU shapes
        if op in ALU_3OP:
            parts = [p.strip() for p in args.split(",")]
            if len(parts) == 4:
                # Shifted register operand: add x0, x1, x2, lsl 3
                cur["constructs"]["shifted_alu"] += 1
            if len(parts) >= 3 and GP_SINGLE_RE.match(parts[0]) and GP_SINGLE_RE.match(parts[1]):
                same = parts[0].lower() == parts[1].lower()
                if not same:
                    cur["constructs"]["alu_3op_diff"] += 1
                    if GP_SINGLE_RE.match(parts[2]) and parts[0][1:] == parts[2][1:]:
                        cur["constructs"]["alu_3op_alias_rhs"] += 1
                # Check variable shift
                if op in ("lsl", "lsr", "asr") and GP_SINGLE_RE.match(parts[2]):
                    cur["constructs"]["var_shift"] += 1
                # Check immediate domain
                imm = parse_imm(parts[2])
                if imm is not None:
                    if op in ("add", "sub") and not (0 <= imm <= 4095):
                        cur["constructs"]["large_imm"] += 1
                    elif op in ("and", "orr", "eor"):
                        cur["constructs"]["logic_imm"] += 1
                elif not GP_SINGLE_RE.match(parts[2]):
                    # Symbolic constant or expression immediate (e.g., ~7, ST_SIZE, etc.)
                    if op in ("and", "orr", "eor"):
                        cur["constructs"]["logic_imm"] += 1
                    elif op in ("add", "sub") and parts[2].lower() != "sp":
                        cur["constructs"]["sym_imm"] += 1

        if op == "mov":
            parts = [p.strip() for p in args.split(",")]
            if len(parts) == 2:
                imm = parse_imm(parts[1])
                if imm is not None and not (-65536 <= imm <= 65535):
                    cur["constructs"]["large_imm"] += 1

        if op == "cmp":
            parts = [p.strip() for p in args.split(",")]
            if len(parts) >= 2:
                imm = parse_imm(parts[1])
                if imm is not None and not (0 <= imm <= 4095):
                    cur["constructs"]["large_imm"] += 1

        # Update cmp tracking for next instruction
        if op == "cmp":
            cur["prev_line_was_cmp"] = True
        elif op in BRANCH_OPS or BCOND_RE.match(op):
            # A second b.<cc> after a b.<cc> consumes the same cmp flags!
            # Keep prev_line_was_cmp False so chained b.cc is counted as a multi-branch flag consumer.
            cur["prev_line_was_cmp"] = False
        else:
            cur["prev_line_was_cmp"] = False

        cur["prev_op"] = op

    finalize_cur(len(lines))

    return {
        "file": rel,
        "loc": len(raw_lines),
        "contracts": contracts,
        "routines": routines,
    }


def resolve_call(src_file, target, routine_index):
    """Resolve a call target like 'sys.alloc' or 'local_fn' to (file, name) or None."""
    if "." in target:
        mod, fn = target.split(".", 1)
        f = MOD_TO_FILE.get(mod)
        if f and (f, fn) in routine_index:
            return (f, fn)
        return (f or mod, fn)
    else:
        if (src_file, target) in routine_index:
            return (src_file, target)
        # Check if defined in sapphire.asm or any other file
        for (f, fn) in routine_index:
            if fn == target:
                return (f, fn)
        return (src_file, target)


def parse_doc_sig(doc_comments, name):
    """Extract input/output register mentions from doc comments like // foo(x0=a, x6=b) -> x0=r, x1=r2."""
    text = " ".join(doc_comments)
    in_regs = set()
    out_regs = set()
    # Find balanced (...) after function name or first '('
    start = text.find("(")
    if start != -1:
        depth = 0
        end = -1
        for i in range(start, len(text)):
            if text[i] == "(":
                depth += 1
            elif text[i] == ")":
                depth -= 1
                if depth == 0:
                    end = i
                    break
        if end != -1:
            for _, r in extract_regs(text[start + 1:end]):
                in_regs.add(r)
            rest = text[end + 1:]
            m_out = re.search(r'->\s*(.*)$', rest)
            if m_out:
                for _, r in extract_regs(m_out.group(1)):
                    out_regs.add(r)
    return sorted(in_regs), sorted(out_regs)


def classify_routine(r, has_contract):
    """
    Mutually exclusive primary classification:
      (e) host_spine: _start, ELF header, or contains Linux svc syscall
      (d) native_arms: contains ISA-specific constructs that require native arms
          (udiv/sdiv/umulh/clz/rev, computed br/blr, NEON/FP, carry chains adds/subs/adc/sbc,
           or x29/x30 non-prologue use)
      (c) spills_or_paramrec: needs explicit stack spills (>5 callee-saved regs when state pinned,
          i.e., uses x24..x27 or >5 of x19..x27) OR >6 args (x6/x7 inputs) OR non-ABI arg regs
          OR non-trivial SP tricks (stack buffers / dynamic pushes)
      (b) register_remap: fits <=5 callee-saved regs and <=6 args and no hard native arms,
          but uses leftover volatile regs (x6..x8, x11..x18), or non-SP pairs, or csel/cset,
          or adr, or 3-op/shifted/bitfield/tbz/asr/large-imm rewrites that cause AArch64 byte delta
      (a) mechanical: fits portable roles (only x0..x5, x9..x10, x19..x23, x28, SP prologue/epilogue),
          no native-only constructs, no 3-op diff / shifted / bitfield / adr / csel / non-SP pairs / large imm;
          expected AArch64 byte-identical (or near-identical if frame save).
    """
    c = r["constructs"]
    regs = r["regs"]
    callee_used = sorted(x for x in regs if 19 <= x <= 27)
    uses_state = 28 in regs

    # Check (e) host spine
    if r["name"] == "_start" or c["svc"] > 0:
        return "e_host_spine"

    # Secondary flags for reporting
    hard_native = (
        c["div_mulh_clz"] > 0
        or c["neon_fp"] > 0
        or c["computed_br"] > 0
        or r["ops"]["adds"] > 0 or r["ops"]["subs"] > 0
        or r["ops"]["adc"] > 0 or r["ops"]["sbc"] > 0
        or r["ops"]["negs"] > 0
        or c["var_shift"] > 0
        or c["asr"] > 0
    )

    # Spills / param records needed?
    # With pin state @ sysv_x64:r15, sysv_x64 has 5 callee-saved GP roles: s0..s4 (rbx, rbp, r12, r13, r14).
    # Even if a routine doesn't touch state directly, in participating code r15 is pinned, so max 5 preserved regs.
    needs_spills = len(callee_used) > 5 or r["sp_tricks"] > 0
    doc_in = r["doc_in_regs"]
    needs_paramrec = any(x >= 6 for x in doc_in)

    if hard_native:
        return "d_native_arms"

    if needs_spills or needs_paramrec:
        return "c_spills_paramrec"

    # Check (b) needs register remap or rewrite with byte delta
    leftover_vol = sorted(x for x in regs if (6 <= x <= 8) or (11 <= x <= 18))
    needs_remap_or_rewrite = (
        bool(leftover_vol)
        or (24 in regs)  # x24 is abi.s5, unavailable on sysv_x64 when r15 is pinned -> remap to s0..s4
        or c["csel_cset"] > 0
        or c["flags_consumer"] > 0
        or c["pairs_nonsp"] > 0
        or c["adr_adrp"] > 0
        or c["bitfield_other"] > 0
        or c["tbz_tbnz"] > 0
        or c["shifted_alu"] > 0
        or c["shifted_mem"] > 0
        or c["pre_post_idx_nonsp"] > 0
        or c["alu_3op_diff"] > 0
        or c["large_imm"] > 0
        or c["logic_imm"] > 0
        or r["x29_nonpro"] > 0
        or r["x30_nonpro"] > 0
    )
    if needs_remap_or_rewrite:
        return "b_reg_remap"

    return "a_mechanical"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--json", help="Write full JSON output to path")
    ap.add_argument("--summary", action="store_true", help="Print concise summary to stdout")
    args = ap.parse_args()

    head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()

    all_files = SRC_FILES + GPU_FILES
    file_results = [parse_file(f) for f in all_files]

    # Build routine index
    routine_index = {}
    for fr in file_results:
        for r in fr["routines"]:
            routine_index[(fr["file"], r["name"])] = r

    # Resolve call graph & attach contracts & doc signatures
    callers_of = defaultdict(list)
    for fr in file_results:
        for r in fr["routines"]:
            r["has_contract"] = r["name"] in fr["contracts"]
            r["contract"] = fr["contracts"].get(r["name"])
            doc_in, doc_out = parse_doc_sig(r["doc_comments"], r["name"])
            r["doc_in_regs"] = doc_in
            r["doc_out_regs"] = doc_out
            resolved_out = []
            for kind, tgt, ln in r["calls_out"]:
                if kind == "blr":
                    resolved_out.append({"kind": kind, "target": tgt, "line": ln, "resolved": None})
                else:
                    res = resolve_call(fr["file"], tgt, routine_index)
                    resolved_out.append({"kind": kind, "target": tgt, "line": ln, "resolved": list(res)})
                    if res in routine_index:
                        callers_of[res].append({"caller": [fr["file"], r["name"]], "kind": kind, "line": ln})
            r["calls_resolved"] = resolved_out

    for fr in file_results:
        for r in fr["routines"]:
            r["callers"] = callers_of.get((fr["file"], r["name"]), [])
            r["class"] = classify_routine(r, r["has_contract"])

    # Convert sets/Counters for JSON
    out_data = {
        "git_head": head,
        "files": [],
    }
    for fr in file_results:
        f_out = {
            "file": fr["file"],
            "is_gpu": fr["file"].startswith("std/gpu/"),
            "loc": fr["loc"],
            "contract_count": len(fr["contracts"]),
            "routines": [],
        }
        for r in fr["routines"]:
            f_out["routines"].append({
                "file": r["file"],
                "name": r["name"],
                "start_line": r["start_line"],
                "end_line": r["end_line"],
                "insn_sites": r["insn_sites"],
                "native_sites": r["native_sites"],
                "do_sites": r["do_sites"],
                "has_do": r["has_do"],
                "has_frame": r["has_frame"],
                "has_contract": r["has_contract"],
                "contract": r["contract"],
                "doc_in_regs": r["doc_in_regs"],
                "doc_out_regs": r["doc_out_regs"],
                "regs": sorted(r["regs"]),
                "w_regs": sorted(r["w_regs"]),
                "uses_sp": r["uses_sp"],
                "uses_zr": r["uses_zr"],
                "uses_vec": r["uses_vec"],
                "x29_nonpro": r["x29_nonpro"],
                "x30_nonpro": r["x30_nonpro"],
                "sp_pro_epi": r["sp_pro_epi"],
                "sp_tricks": r["sp_tricks"],
                "sp_trick_lines": r["sp_trick_lines"][:10],
                "constructs": dict(r["constructs"]),
                "ops": dict(r["ops"]),
                "syscalls": r["syscalls"],
                "ret_count": r["ret_count"],
                "calls_out": r["calls_resolved"],
                "callers_count": len(r["callers"]),
                "callers": r["callers"],
                "class": r["class"],
            })
        out_data["files"].append(f_out)

    if args.json:
        Path(args.json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.json).write_text(json.dumps(out_data, indent=2))

    if args.summary or not args.json:
        for group_name, pred in [("src/*.asm", lambda f: not f["is_gpu"]), ("std/gpu/*.asm", lambda f: f["is_gpu"])]:
            fs = [f for f in out_data["files"] if pred(f)]
            tot_loc = sum(f["loc"] for f in fs)
            all_r = [r for f in fs for r in f["routines"]]
            tot_insns = sum(r["insn_sites"] for r in all_r)
            tot_contracts = sum(1 for r in all_r if r["has_contract"])
            cls_r = Counter(r["class"] for r in all_r)
            cls_i = Counter()
            for r in all_r:
                cls_i[r["class"]] += r["insn_sites"]
            c_tot = Counter()
            for r in all_r:
                c_tot.update(r["constructs"])
            print(f"=== {group_name} ({len(fs)} files, {tot_loc} LOC, {len(all_r)} routines, {tot_insns} insn sites, {tot_contracts} contracted) ===")
            for k in ["a_mechanical", "b_reg_remap", "c_spills_paramrec", "d_native_arms", "e_host_spine"]:
                pct = (100.0 * cls_i[k] / tot_insns) if tot_insns else 0.0
                print(f"  {k:20s}: {cls_r[k]:4d} routines, {cls_i[k]:6d} insns ({pct:5.1f}%)")
            print("  Top constructs:", dict(c_tot.most_common(20)))


if __name__ == "__main__":
    main()
