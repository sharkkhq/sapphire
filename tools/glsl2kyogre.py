#!/usr/bin/env python3
"""
tools/glsl2kyogre.py — Optional GLSL ES 3.00 & VFX.LAB -> Kyogre Portable Shader IR Frontend.

Keeps Kyogre's Shader IR clean and hardware-native: all GLSL constructs (vec2/3/4,
mat2/3/4, structs, swizzles, overloaded functions, in/out/inout, smoothstep/mix/pow/
atan/reflect/refract, loops, break/continue) are lowered down to Kyogre's minimal
scalar GPU IR (v0..v31 + automatic per-thread LDS spilling when needed, plus native
hardware SFUs: fsin, fcos, fexp2, flog2, ffract, fsqrt, frsq, frcp, ffloor).

Output is pure backend-agnostic Kyogre `shader compute ... end` assembly that lowers
identically via `emit <name> as gpu.target` to AMD RDNA 2/3, Adreno A7xx, or SPIR-V 1.0.

Usage:
  python3 tools/glsl2kyogre.py single <input.glsl> <shader_name> -o <out.asm>
  python3 tools/glsl2kyogre.py batch-aquarium <glsl_studies_dir> <vfxlab_dir> -o <out_dir>
"""

import argparse
import glob
import math
import os
import re
import struct
import sys
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple, Any, Set

# ============================================================================
# IEEE-754 Bit Helpers
# ============================================================================

def f32_to_u32(val: float) -> int:
    try:
        return struct.unpack('<I', struct.pack('<f', float(val)))[0]
    except OverflowError:
        return 0x7f800000 if val > 0 else 0xff800000

def u32_to_f32(bits: int) -> float:
    return struct.unpack('<f', struct.pack('<I', bits & 0xFFFFFFFF))[0]

def i32_to_u32(val: int) -> int:
    return int(val) & 0xFFFFFFFF

def u32_to_i32(bits: int) -> int:
    bits &= 0xFFFFFFFF
    return bits - 0x100000000 if bits >= 0x80000000 else bits

# ============================================================================
# Stage 1: GLSL Preprocessor & Lexer
# ============================================================================

def preprocess_glsl(src: str) -> str:
    # Strip block and line comments
    src = re.sub(r'/\*.*?\*/', ' ', src, flags=re.S)
    src = re.sub(r'//[^\n]*', '', src)
    # Join line continuations
    src = src.replace('\\\n', ' ')
    lines = src.splitlines()
    obj_macros: Dict[str, str] = {}
    fn_macros: Dict[str, Tuple[List[str], str]] = {}
    out_lines: List[str] = []
    cond_stack: List[bool] = [True]

    for line in lines:
        s = line.strip()
        if s.startswith('#'):
            m = re.match(r'#\s*(\w+)\s*(.*)', s)
            if not m:
                continue
            directive, rest = m.group(1), m.group(2).strip()
            if directive in ('version', 'precision', 'extension', 'pragma', 'line'):
                continue
            elif directive == 'ifdef':
                active = cond_stack[-1] and (rest.split()[0] in obj_macros or rest.split()[0] in fn_macros)
                cond_stack.append(active)
            elif directive == 'ifndef':
                active = cond_stack[-1] and not (rest.split()[0] in obj_macros or rest.split()[0] in fn_macros)
                cond_stack.append(active)
            elif directive == 'if':
                cond_stack.append(cond_stack[-1] and rest not in ('0', 'false'))
            elif directive == 'else':
                if len(cond_stack) > 1:
                    cond_stack[-1] = cond_stack[-2] and not cond_stack[-1]
            elif directive == 'endif':
                if len(cond_stack) > 1:
                    cond_stack.pop()
            elif directive == 'define' and cond_stack[-1]:
                mf = re.match(r'(\w+)\(([^)]*)\)\s*(.*)', rest)
                if mf:
                    params = [p.strip() for p in mf.group(2).split(',') if p.strip()]
                    fn_macros[mf.group(1)] = (params, mf.group(3))
                else:
                    mo = re.match(r'(\w+)\s*(.*)', rest)
                    if mo:
                        obj_macros[mo.group(1)] = mo.group(2)
            elif directive == 'undef' and cond_stack[-1]:
                name = rest.split()[0]
                obj_macros.pop(name, None)
                fn_macros.pop(name, None)
            continue
        if not cond_stack[-1]:
            continue
        out_lines.append(line)

    code = '\n'.join(out_lines)
    # Strip precision qualifiers
    code = re.sub(r'\b(highp|mediump|lowp)\b', '', code)

    # Expand macros (up to 6 passes for nested macros)
    for _ in range(6):
        changed = False
        for name, (params, body) in fn_macros.items():
            pat = re.compile(r'\b' + re.escape(name) + r'\s*\(')
            pos = 0
            new_code = []
            while True:
                m = pat.search(code, pos)
                if not m:
                    new_code.append(code[pos:])
                    break
                new_code.append(code[pos:m.start()])
                # Parse balanced args
                i = m.end()
                depth = 1
                args = []
                cur = []
                while i < len(code) and depth > 0:
                    ch = code[i]
                    if ch == '(':
                        depth += 1
                        cur.append(ch)
                    elif ch == ')':
                        depth -= 1
                        if depth == 0:
                            args.append(''.join(cur).strip())
                        else:
                            cur.append(ch)
                    elif ch == ',' and depth == 1:
                        args.append(''.join(cur).strip())
                        cur = []
                    else:
                        cur.append(ch)
                    i += 1
                if len(args) == len(params):
                    rep = body
                    for p, a in zip(params, args):
                        rep = re.sub(r'\b' + re.escape(p) + r'\b', lambda _, _a=a: f'({_a})', rep)
                    new_code.append(f'({rep})')
                    changed = True
                else:
                    new_code.append(code[m.start():i])
                pos = i
            code = ''.join(new_code)
        for name, body in obj_macros.items():
            if not body:
                continue
            new_c = re.sub(r'\b' + re.escape(name) + r'\b', lambda _, _b=body: f'({_b})', code)
            if new_c != code:
                code = new_c
                changed = True
        if not changed:
            break
    return code


TOKEN_RE = re.compile(r'''
    (?P<WS>\s+)
  | (?P<FLOAT>(?:\d+\.\d*|\.\d+)(?:[eE][+-]?\d+)?[fF]?|\d+[eE][+-]?\d+[fF]?)
  | (?P<HEX>0[xX][0-9a-fA-F]+[uU]?)
  | (?P<INT>\d+[uU]?)
  | (?P<IDENT>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<OP><<=|>>=|<=|>=|==|!=|&&|\|\||\+\+|--|\+=|-=|\*=|/=|%=|&=|\|=|\^=|<<|>>|[+\-*/%&|^~!<>?:=.,;()\[\]{}])
''', re.VERBOSE)

@dataclass
class Tok:
    kind: str
    val: str
    pos: int

def tokenize(src: str) -> List[Tok]:
    toks: List[Tok] = []
    pos = 0
    n = len(src)
    while pos < n:
        m = TOKEN_RE.match(src, pos)
        if not m:
            raise SyntaxError(f"Unexpected char {src[pos]!r} near {src[max(0,pos-20):pos+20]!r}")
        kind = m.lastgroup
        if kind != 'WS':
            toks.append(Tok(kind, m.group(), pos))
        pos = m.end()
    toks.append(Tok('EOF', '', n))
    return toks

# ============================================================================
# Stage 2: GLSL ES 3.00 AST & Recursive-Descent Parser
# ============================================================================

BUILTIN_TYPES = {
    'void', 'bool', 'int', 'uint', 'float',
    'vec2', 'vec3', 'vec4',
    'ivec2', 'ivec3', 'ivec4',
    'uvec2', 'uvec3', 'uvec4',
    'bvec2', 'bvec3', 'bvec4',
    'mat2', 'mat3', 'mat4',
}

QUALIFIERS = {'const', 'in', 'out', 'inout', 'uniform', 'flat', 'smooth', 'centroid', 'layout'}

class Parser:
    def __init__(self, toks: List[Tok]):
        self.toks = toks
        self.i = 0
        self.structs: Dict[str, List[Tuple[str, str, Optional[int]]]] = {}
        self.const_ints: Dict[str, int] = {}

    def peek(self, off: int = 0) -> Tok:
        idx = self.i + off
        return self.toks[idx] if idx < len(self.toks) else self.toks[-1]

    def eat(self, val: Optional[str] = None, kind: Optional[str] = None) -> Tok:
        t = self.peek()
        if val is not None and t.val != val:
            raise SyntaxError(f"Expected {val!r}, got {t.val!r} ({t.kind}) at pos {t.pos}")
        if kind is not None and t.kind != kind:
            raise SyntaxError(f"Expected {kind}, got {t.kind} ({t.val!r}) at pos {t.pos}")
        self.i += 1
        return t

    def match(self, val: str) -> bool:
        if self.peek().val == val:
            self.i += 1
            return True
        return False

    def is_type_name(self, name: str) -> bool:
        return name in BUILTIN_TYPES or name in self.structs

    def parse_translation_unit(self) -> List[Any]:
        decls = []
        while self.peek().kind != 'EOF':
            if self.match(';'):
                continue
            d = self.parse_top_decl()
            if d is not None:
                decls.append(d)
        return decls

    def skip_layout(self):
        if self.peek().val == 'layout':
            self.eat('layout')
            if self.match('('):
                depth = 1
                while depth > 0 and self.peek().kind != 'EOF':
                    if self.peek().val == '(': depth += 1
                    elif self.peek().val == ')': depth -= 1
                    self.i += 1

    def parse_qualifiers(self) -> List[str]:
        quals = []
        while True:
            if self.peek().val == 'layout':
                self.skip_layout()
                continue
            if self.peek().kind == 'IDENT' and self.peek().val in QUALIFIERS:
                quals.append(self.eat().val)
                continue
            break
        return quals

    def parse_struct_def(self) -> Any:
        self.eat('struct')
        name = self.eat(kind='IDENT').val
        self.eat('{')
        fields = []
        while not self.match('}'):
            self.parse_qualifiers()
            ftype = self.eat(kind='IDENT').val
            while True:
                fname = self.eat(kind='IDENT').val
                arr_len = None
                if self.match('['):
                    arr_expr = self.parse_expr()
                    self.eat(']')
                    arr_len = eval_const_int(arr_expr, self.const_ints)
                fields.append((ftype, fname, arr_len))
                if not self.match(','):
                    break
            self.eat(';')
        self.structs[name] = fields
        return ('struct', name, fields)

    def parse_top_decl(self) -> Any:
        quals = self.parse_qualifiers()
        if self.peek().val == 'struct':
            st = self.parse_struct_def()
            if self.match(';'):
                return st
            # struct Name varname;
            sname = st[1]
            vdecl = self.parse_var_decl_rest(quals, sname)
            return ('multi', [st, vdecl])
        tname = self.eat(kind='IDENT').val
        # Array type syntax e.g. float[4] name
        type_arr = None
        if self.match('['):
            if self.peek().val != ']':
                type_arr = eval_const_int(self.parse_expr(), self.const_ints)
            self.eat(']')
        name = self.eat(kind='IDENT').val
        if self.peek().val == '(':
            # Function definition or prototype
            self.eat('(')
            params = []
            if not self.match(')'):
                while True:
                    pquals = self.parse_qualifiers()
                    ptype = self.eat(kind='IDENT').val
                    if ptype == 'void' and self.peek().val == ')':
                        self.eat(')')
                        break
                    pname = ''
                    parr = None
                    if self.peek().kind == 'IDENT':
                        pname = self.eat(kind='IDENT').val
                    if self.match('['):
                        if self.peek().val != ']':
                            parr = eval_const_int(self.parse_expr(), self.const_ints)
                        self.eat(']')
                    params.append((pquals, ptype, pname, parr))
                    if self.match(')'):
                        break
                    self.eat(',')
            if self.match(';'):
                return ('fn_proto', tname, name, params)
            body = self.parse_block()
            return ('fn_def', tname, name, params, body)
        else:
            # Global variable declaration(s)
            items = []
            cur_name = name
            cur_arr = type_arr
            while True:
                if self.match('['):
                    if self.peek().val != ']':
                        cur_arr = eval_const_int(self.parse_expr(), self.const_ints)
                    else:
                        cur_arr = -1
                    self.eat(']')
                init = None
                if self.match('='):
                    init = self.parse_initializer()
                if 'const' in quals and tname in ('int', 'uint') and cur_arr is None and init is not None:
                    try:
                        self.const_ints[cur_name] = eval_const_int(init, self.const_ints)
                    except Exception:
                        pass
                items.append((cur_name, cur_arr, init))
                if not self.match(','):
                    break
                cur_name = self.eat(kind='IDENT').val
                cur_arr = type_arr
            self.eat(';')
            return ('gvar', quals, tname, items)

    def parse_var_decl_rest(self, quals: List[str], tname: str) -> Any:
        items = []
        while True:
            name = self.eat(kind='IDENT').val
            arr = None
            if self.match('['):
                if self.peek().val != ']':
                    arr = eval_const_int(self.parse_expr(), self.const_ints)
                else:
                    arr = -1
                self.eat(']')
            init = None
            if self.match('='):
                init = self.parse_initializer()
            if 'const' in quals and tname in ('int', 'uint') and arr is None and init is not None:
                try:
                    self.const_ints[name] = eval_const_int(init, self.const_ints)
                except Exception:
                    pass
            items.append((name, arr, init))
            if not self.match(','):
                break
        self.eat(';')
        return ('var', quals, tname, items)

    def parse_initializer(self) -> Any:
        if self.match('{'):
            elems = []
            if not self.match('}'):
                while True:
                    elems.append(self.parse_initializer())
                    if self.match('}'):
                        break
                    self.eat(',')
                    if self.match('}'):
                        break
            return ('init_list', elems)
        return self.parse_assign()

    def parse_block(self) -> Any:
        self.eat('{')
        stmts = []
        while not self.match('}'):
            if self.peek().kind == 'EOF':
                raise SyntaxError("Unterminated block")
            stmts.append(self.parse_stmt())
        return ('block', stmts)

    def is_var_decl_start(self) -> bool:
        t0 = self.peek(0)
        if t0.kind != 'IDENT':
            return False
        if t0.val in QUALIFIERS or t0.val == 'struct':
            return True
        if self.is_type_name(t0.val):
            t1 = self.peek(1)
            # Distinguish `vec3 x = ...` vs constructor `vec3(...)`
            if t1.kind == 'IDENT':
                return True
            if t1.val == '[':
                # Could be `float[4] a = ...` vs `float[4](...)`
                # Scan past matching ]
                j = 2
                depth = 1
                while depth > 0 and self.peek(j).kind != 'EOF':
                    if self.peek(j).val == '[': depth += 1
                    elif self.peek(j).val == ']': depth -= 1
                    j += 1
                return self.peek(j).kind == 'IDENT'
        return False

    def parse_stmt(self) -> Any:
        if self.match(';'):
            return ('empty',)
        if self.peek().val == '{':
            return self.parse_block()
        if self.peek().val == 'if':
            self.eat('if')
            self.eat('(')
            cond = self.parse_expr()
            self.eat(')')
            then_s = self.parse_stmt()
            else_s = None
            if self.match('else'):
                else_s = self.parse_stmt()
            return ('if', cond, then_s, else_s)
        if self.peek().val == 'for':
            self.eat('for')
            self.eat('(')
            if self.match(';'):
                init = None
            elif self.is_var_decl_start():
                quals = self.parse_qualifiers()
                tname = self.eat(kind='IDENT').val
                init = self.parse_var_decl_rest(quals, tname)
            else:
                init = ('expr', self.parse_expr())
                self.eat(';')
            cond = None if self.peek().val == ';' else self.parse_expr()
            self.eat(';')
            step = None if self.peek().val == ')' else self.parse_expr()
            self.eat(')')
            body = self.parse_stmt()
            return ('for', init, cond, step, body)
        if self.peek().val == 'while':
            self.eat('while')
            self.eat('(')
            cond = self.parse_expr()
            self.eat(')')
            body = self.parse_stmt()
            return ('while', cond, body)
        if self.peek().val == 'do':
            self.eat('do')
            body = self.parse_stmt()
            self.eat('while')
            self.eat('(')
            cond = self.parse_expr()
            self.eat(')')
            self.eat(';')
            return ('do_while', body, cond)
        if self.peek().val == 'return':
            self.eat('return')
            val = None if self.peek().val == ';' else self.parse_expr()
            self.eat(';')
            return ('return', val)
        if self.peek().val == 'break':
            self.eat('break')
            self.eat(';')
            return ('break',)
        if self.peek().val == 'continue':
            self.eat('continue')
            self.eat(';')
            return ('continue',)
        if self.peek().val == 'discard':
            self.eat('discard')
            self.eat(';')
            return ('discard',)
        if self.is_var_decl_start():
            quals = self.parse_qualifiers()
            tname = self.eat(kind='IDENT').val
            type_arr = None
            if self.match('['):
                if self.peek().val != ']':
                    type_arr = eval_const_int(self.parse_expr(), self.const_ints)
                self.eat(']')
            items = []
            while True:
                name = self.eat(kind='IDENT').val
                arr = type_arr
                if self.match('['):
                    if self.peek().val != ']':
                        arr = eval_const_int(self.parse_expr(), self.const_ints)
                    else:
                        arr = -1
                    self.eat(']')
                init = None
                if self.match('='):
                    init = self.parse_initializer()
                if 'const' in quals and tname in ('int', 'uint') and arr is None and init is not None:
                    try:
                        self.const_ints[name] = eval_const_int(init, self.const_ints)
                    except Exception:
                        pass
                items.append((name, arr, init))
                if not self.match(','):
                    break
            self.eat(';')
            return ('var', quals, tname, items)
        e = self.parse_expr()
        self.eat(';')
        return ('expr', e)

    # Expression precedence hierarchy
    def parse_expr(self) -> Any:
        e = self.parse_assign()
        while self.match(','):
            r = self.parse_assign()
            e = ('comma', e, r)
        return e

    def parse_assign(self) -> Any:
        lhs = self.parse_ternary()
        if self.peek().val in ('=', '+=', '-=', '*=', '/=', '%=', '&=', '|=', '^=', '<<=', '>>='):
            op = self.eat().val
            rhs = self.parse_assign()
            return ('assign', op, lhs, rhs)
        return lhs

    def parse_ternary(self) -> Any:
        c = self.parse_lor()
        if self.match('?'):
            t = self.parse_expr()
            self.eat(':')
            f = self.parse_ternary()
            return ('ternary', c, t, f)
        return c

    def parse_lor(self) -> Any:
        e = self.parse_land()
        while self.match('||'):
            e = ('bin', '||', e, self.parse_land())
        return e

    def parse_land(self) -> Any:
        e = self.parse_bitor()
        while self.match('&&'):
            e = ('bin', '&&', e, self.parse_bitor())
        return e

    def parse_bitor(self) -> Any:
        e = self.parse_bitxor()
        while self.match('|'):
            e = ('bin', '|', e, self.parse_bitxor())
        return e

    def parse_bitxor(self) -> Any:
        e = self.parse_bitand()
        while self.match('^'):
            e = ('bin', '^', e, self.parse_bitand())
        return e

    def parse_bitand(self) -> Any:
        e = self.parse_eq()
        while self.match('&'):
            e = ('bin', '&', e, self.parse_eq())
        return e

    def parse_eq(self) -> Any:
        e = self.parse_rel()
        while self.peek().val in ('==', '!='):
            op = self.eat().val
            e = ('bin', op, e, self.parse_rel())
        return e

    def parse_rel(self) -> Any:
        e = self.parse_shift()
        while self.peek().val in ('<', '<=', '>', '>='):
            op = self.eat().val
            e = ('bin', op, e, self.parse_shift())
        return e

    def parse_shift(self) -> Any:
        e = self.parse_add()
        while self.peek().val in ('<<', '>>'):
            op = self.eat().val
            e = ('bin', op, e, self.parse_add())
        return e

    def parse_add(self) -> Any:
        e = self.parse_mul()
        while self.peek().val in ('+', '-'):
            op = self.eat().val
            e = ('bin', op, e, self.parse_mul())
        return e

    def parse_mul(self) -> Any:
        e = self.parse_unary()
        while self.peek().val in ('*', '/', '%'):
            op = self.eat().val
            e = ('bin', op, e, self.parse_unary())
        return e

    def parse_unary(self) -> Any:
        if self.peek().val in ('+', '-', '!', '~', '++', '--'):
            op = self.eat().val
            return ('unary', op, self.parse_unary())
        return self.parse_postfix()

    def parse_postfix(self) -> Any:
        e = self.parse_primary()
        while True:
            if self.match('('):
                args = []
                if not self.match(')'):
                    while True:
                        args.append(self.parse_assign())
                        if self.match(')'):
                            break
                        self.eat(',')
                e = ('call', e, args)
            elif self.match('['):
                if self.match(']'):
                    # Array constructor e.g. float[](a, b)
                    e = ('arr_type', e, -1)
                else:
                    idx = self.parse_expr()
                    self.eat(']')
                    # Check if followed by '(' -> sized array constructor float[4](...)
                    if isinstance(e, tuple) and e[0] == 'ident' and self.is_type_name(e[1]) and self.peek().val == '(':
                        e = ('arr_type', e, eval_const_int(idx, self.const_ints))
                    else:
                        e = ('index', e, idx)
            elif self.match('.'):
                fld = self.eat(kind='IDENT').val
                e = ('field', e, fld)
            elif self.peek().val in ('++', '--'):
                op = self.eat().val
                e = ('post', op, e)
            else:
                break
        return e

    def parse_primary(self) -> Any:
        t = self.peek()
        if t.kind == 'FLOAT':
            self.i += 1
            return ('float', float(t.val.rstrip('fF')))
        if t.kind == 'HEX':
            self.i += 1
            s = t.val.rstrip('uU')
            return ('uint' if t.val.endswith(('u', 'U')) else 'int', int(s, 16))
        if t.kind == 'INT':
            self.i += 1
            s = t.val.rstrip('uU')
            return ('uint' if t.val.endswith(('u', 'U')) else 'int', int(s, 10))
        if t.kind == 'IDENT':
            self.i += 1
            if t.val == 'true': return ('bool', True)
            if t.val == 'false': return ('bool', False)
            return ('ident', t.val)
        if self.match('('):
            e = self.parse_expr()
            self.eat(')')
            return e
        raise SyntaxError(f"Unexpected token {t.val!r} ({t.kind}) at pos {t.pos}")


def eval_const_int(e: Any, env: Optional[Dict[str, int]] = None) -> int:
    k = e[0]
    if k in ('int', 'uint'): return int(e[1])
    if k == 'float': return int(e[1])
    if k == 'ident' and env and e[1] in env:
        return env[e[1]]
    if k == 'unary':
        v = eval_const_int(e[2], env)
        if e[1] == '-': return -v
        if e[1] == '+': return v
    if k == 'bin':
        a, b = eval_const_int(e[2], env), eval_const_int(e[3], env)
        if e[1] == '+': return a + b
        if e[1] == '-': return a - b
        if e[1] == '*': return a * b
        if e[1] == '/': return a // b
    raise ValueError(f"Non-constant array size: {e}")

# ============================================================================
# Stage 3: Scalarized Virtual-IR Representation & Lowering
# ============================================================================

# Each Virtual IR op is a tuple:
#   ('imm', dst, u32_bits)
#   ('unif', dst, unif_slot)
#   ('sys', dst, sys_name)
#   ('mov', dst, src)
#   ('uop', op_name, dst, src)      # fneg, fabs, frcp, frsq, fsqrt, ffloor, fsin, fcos, fexp2, flog2, ffract, u2f, f2u, s2f, f2s
#   ('bop', op_name, dst, s0, s1)   # add, sub, mul, and, or, xor, fadd, fsub, fmul, fmin, fmax
#   ('bop_imm', op_name, dst, s0, imm) # add_imm, shl_imm, shr_imm, and_imm, or_imm
#   ('fma', dst, s0, s1, s2)
#   ('load', dst, buf_id, off_reg)
#   ('store', buf_id, off_reg, val_reg)
#   ('if', cmptype, cmp_op, s0, s1)
#   ('else',)
#   ('endif',)
#   ('while_begin',)
#   ('while_cond', cmptype, cmp_op, s0, s1)
#   ('while_end',)

TYPE_INFO = {
    'float': ('f', 1), 'vec2': ('f', 2), 'vec3': ('f', 3), 'vec4': ('f', 4),
    'int':   ('i', 1), 'ivec2': ('i', 2), 'ivec3': ('i', 3), 'ivec4': ('i', 4),
    'uint':  ('u', 1), 'uvec2': ('u', 2), 'uvec3': ('u', 3), 'uvec4': ('u', 4),
    'bool':  ('b', 1), 'bvec2': ('b', 2), 'bvec3': ('b', 3), 'bvec4': ('b', 4),
    'mat2':  ('f', 4), 'mat3': ('f', 9), 'mat4': ('f', 16),
}

SWIZZLE_MAPS = [
    {'x': 0, 'y': 1, 'z': 2, 'w': 3},
    {'r': 0, 'g': 1, 'b': 2, 'a': 3},
    {'s': 0, 't': 1, 'p': 2, 'q': 3},
]

@dataclass
class Val:
    """Scalarized GLSL value: either a list of virtual temp IDs or a struct/array."""
    ty: str              # GLSL type name (e.g. 'float', 'vec3', 'mat2', 'MyStruct', 'arr:float:4')
    regs: List[int] = field(default_factory=list)
    fields: Optional[Dict[str, 'Val']] = None   # for structs
    elems: Optional[List['Val']] = None         # for arrays

    def clone_meta(self) -> 'Val':
        if self.fields is not None:
            return Val(self.ty, fields={k: v.clone_meta() for k, v in self.fields.items()})
        if self.elems is not None:
            return Val(self.ty, elems=[e.clone_meta() for e in self.elems])
        return Val(self.ty, regs=list(self.regs))

def scalar_base(ty: str) -> str:
    if ty in TYPE_INFO:
        return TYPE_INFO[ty][0]
    return 'f'

def type_width(ty: str) -> int:
    if ty in TYPE_INFO:
        return TYPE_INFO[ty][1]
    return 1

def make_vec_type(base: str, n: int) -> str:
    if n == 1:
        return {'f': 'float', 'i': 'int', 'u': 'uint', 'b': 'bool'}[base]
    return {'f': 'vec', 'i': 'ivec', 'u': 'uvec', 'b': 'bvec'}[base] + str(n)


class Lowerer:
    """Lowers parsed GLSL ES 3.00 AST into scalarized Virtual IR."""

    def __init__(self, decls: List[Any], mode: str = 'auto', stage: str = 'compute', n_params: int = 2):
        self.decls = decls
        self.mode = mode  # 'auto', '2d', '3d'
        self.stage = stage  # 'compute', 'vertex', 'fragment'
        self.n_params = n_params  # 1..3 vec4 varyings for vertex/fragment
        self.ops: List[Tuple] = []
        self.next_reg = 0
        self.consts: Dict[int, Tuple[str, Any]] = {}  # reg -> ('f', float) | ('i', int) | ('u', int)
        self.structs: Dict[str, List[Tuple[str, str, Optional[int]]]] = {}
        self.funcs: Dict[str, List[Any]] = {}
        self.scopes: List[Dict[str, Val]] = [{}]
        self.cf_depth = 0
        self.max_cf_depth = 0
        self.in_loop = 0
        self.loop_break_stack: List[Optional[int]] = []   # bool reg: 1 while active, 0 after break
        self.loop_cont_stack: List[Optional[int]] = []    # bool reg: 1 while not continued
        self.fn_ret_val_stack: List[Optional[Val]] = []
        self.fn_ret_flag_stack: List[Optional[int]] = []  # bool reg: 1 while not returned
        self.has_early_ret_stack: List[bool] = []
        self.detected_3d = False
        self.camera_injected = False
        self.inline_depth = 0
        self.used_unifs: Set[int] = set()
        self.used_tex: Set[int] = set()
        self.stage_out_regs: Dict[str, List[int]] = {}

        # Pre-cached UBO uniform registers (loaded once in prologue)
        self.u_res: Optional[Val] = None
        self.u_time: Optional[Val] = None
        self.u_open: Optional[Val] = None
        self.u_light_mode: Optional[Val] = None
        self.u_cam_mode: Optional[Val] = None
        self.u_frag_coord: Optional[Val] = None
        self.u_yaw: int = -1
        self.u_pitch: int = -1
        self.u_dist: int = -1
        self.u_cos_y: int = -1
        self.u_sin_y: int = -1
        self.u_cos_p: int = -1
        self.u_sin_p: int = -1

    def new_reg(self) -> int:
        r = self.next_reg
        self.next_reg += 1
        return r

    def emit(self, op: Tuple):
        self.ops.append(op)
        k = op[0]
        if k in ('if', 'while_begin'):
            self.cf_depth += 1
            if self.cf_depth > self.max_cf_depth:
                self.max_cf_depth = self.cf_depth
        elif k in ('endif', 'while_end'):
            self.cf_depth -= 1

    def const_f(self, v: float) -> int:
        r = self.new_reg()
        bits = f32_to_u32(v)
        self.emit(('imm', r, bits))
        self.consts[r] = ('f', u32_to_f32(bits))
        return r

    def const_i(self, v: int) -> int:
        r = self.new_reg()
        bits = i32_to_u32(v)
        self.emit(('imm', r, bits))
        self.consts[r] = ('i', u32_to_i32(bits))
        return r

    def const_u(self, v: int) -> int:
        r = self.new_reg()
        bits = v & 0xFFFFFFFF
        self.emit(('imm', r, bits))
        self.consts[r] = ('u', bits)
        return r

    def is_const(self, r: int) -> Optional[Tuple[str, Any]]:
        # Literal SSA registers from const_f/const_i/const_u are strictly immutable even inside if/while!
        return self.consts.get(r)

    def copy_reg(self, src: int) -> int:
        r = self.new_reg()
        self.emit(('mov', r, src))
        return r

    def u_op(self, name: str, s: int) -> int:
        c = self.is_const(s)
        if c is not None and c[0] == 'f':
            x = c[1]
            try:
                if name == 'fneg': return self.const_f(-x)
                if name == 'fabs': return self.const_f(abs(x))
                if name == 'frcp' and x != 0.0: return self.const_f(1.0 / x)
                if name == 'fsqrt' and x >= 0.0: return self.const_f(math.sqrt(x))
                if name == 'frsq' and x > 0.0: return self.const_f(1.0 / math.sqrt(x))
                if name == 'ffloor': return self.const_f(math.floor(x))
                if name == 'ffract': return self.const_f(x - math.floor(x))
                if name == 'fsin': return self.const_f(math.sin(x))
                if name == 'fcos': return self.const_f(math.cos(x))
                if name == 'fexp2': return self.const_f(2.0 ** max(-126.0, min(127.0, x)))
                if name == 'flog2' and x > 0.0: return self.const_f(math.log2(x))
                if name == 'f2s': return self.const_i(int(x))
                if name == 'f2u': return self.const_u(max(0, int(x)))
            except Exception:
                pass
        if c is not None and c[0] in ('i', 'u'):
            if name == 's2f': return self.const_f(float(c[1]))
            if name == 'u2f': return self.const_f(float(c[1] & 0xFFFFFFFF))
        r = self.new_reg()
        self.emit(('uop', name, r, s))
        return r

    def b_op(self, name: str, a: int, b: int) -> int:
        ca, cb = self.is_const(a), self.is_const(b)
        if ca is not None and cb is not None:
            if name.startswith('f') and ca[0] == 'f' and cb[0] == 'f':
                x, y = ca[1], cb[1]
                if name == 'fadd': return self.const_f(x + y)
                if name == 'fsub': return self.const_f(x - y)
                if name == 'fmul': return self.const_f(x * y)
                if name == 'fmin': return self.const_f(min(x, y))
                if name == 'fmax': return self.const_f(max(x, y))
            elif not name.startswith('f') and ca[0] in ('i', 'u') and cb[0] in ('i', 'u'):
                x, y = ca[1], cb[1]
                if name == 'add': return self.const_i(x + y)
                if name == 'sub': return self.const_i(x - y)
                if name == 'mul': return self.const_i(x * y)
                if name == 'and': return self.const_i(x & y)
                if name == 'or':  return self.const_i(x | y)
                if name == 'xor': return self.const_i(x ^ y)
        # Algebraic identities (safe only outside NaN-sensitive paths, fast & exact)
        if name == 'fadd':
            if ca and ca[0] == 'f' and ca[1] == 0.0: return b
            if cb and cb[0] == 'f' and cb[1] == 0.0: return a
        if name == 'fsub':
            if cb and cb[0] == 'f' and cb[1] == 0.0: return a
        if name == 'fmul':
            if ca and ca[0] == 'f' and ca[1] == 1.0: return b
            if cb and cb[0] == 'f' and cb[1] == 1.0: return a
            if ca and ca[0] == 'f' and ca[1] == 0.0: return self.const_f(0.0)
            if cb and cb[0] == 'f' and cb[1] == 0.0: return self.const_f(0.0)
        r = self.new_reg()
        self.emit(('bop', name, r, a, b))
        return r

    def fma_op(self, a: int, b: int, c: int) -> int:
        ca, cb, cc = self.is_const(a), self.is_const(b), self.is_const(c)
        if ca and cb and cc and ca[0] == 'f' and cb[0] == 'f' and cc[0] == 'f':
            return self.const_f(ca[1] * cb[1] + cc[1])
        r = self.new_reg()
        self.emit(('fma', r, a, b, c))
        return r

    def fdiv_op(self, a: int, b: int) -> int:
        cb = self.is_const(b)
        if cb and cb[0] == 'f' and cb[1] != 0.0:
            return self.b_op('fmul', a, self.const_f(1.0 / cb[1]))
        return self.b_op('fmul', a, self.u_op('frcp', b))

    def load_ubo(self, byte_off: int) -> int:
        off_r = self.const_u(byte_off)
        dst = self.new_reg()
        self.emit(('load', dst, 1, off_r))
        return dst

    def alloc_var(self, ty: str, arr_len: Optional[int] = None) -> Val:
        if arr_len is not None and arr_len > 0:
            return Val(f'arr:{ty}:{arr_len}', elems=[self.alloc_var(ty) for _ in range(arr_len)])
        if ty in self.structs:
            flds = {}
            for ft, fn, fal in self.structs[ty]:
                flds[fn] = self.alloc_var(ft, fal)
            return Val(ty, fields=flds)
        w = type_width(ty)
        regs = [self.new_reg() for _ in range(w)]
        z = 0
        for r in regs:
            self.emit(('imm', r, z))
        return Val(ty, regs=regs)

    def assign_val(self, dst: Val, src: Val):
        if dst.fields is not None:
            for k, dv in dst.fields.items():
                self.assign_val(dv, src.fields[k])
            return
        if dst.elems is not None:
            for de, se in zip(dst.elems, src.elems):
                self.assign_val(de, se)
            return
        src = self.coerce_val(src, dst.ty)
        for dr, sr in zip(dst.regs, src.regs):
            if dr != sr:
                self.emit(('mov', dr, sr))
                self.consts.pop(dr, None)

    def copy_val(self, v: Val) -> Val:
        if v.fields is not None:
            return Val(v.ty, fields={k: self.copy_val(fv) for k, fv in v.fields.items()})
        if v.elems is not None:
            return Val(v.ty, elems=[self.copy_val(e) for e in v.elems])
        return Val(v.ty, regs=[self.copy_reg(r) for r in v.regs])

    def lookup_var(self, name: str) -> Optional[Val]:
        for sc in reversed(self.scopes):
            if name in sc:
                return sc[name]
        return None

    def define_var(self, name: str, val: Val):
        self.scopes[-1][name] = val

    def coerce_scalar(self, r: int, from_b: str, to_b: str) -> int:
        if from_b == to_b:
            return r
        if to_b == 'f':
            if from_b == 'i': return self.u_op('s2f', r)
            if from_b in ('u', 'b'): return self.u_op('u2f', r)
        elif to_b == 'i':
            if from_b == 'f': return self.u_op('f2s', r)
            return r
        elif to_b == 'u':
            if from_b == 'f': return self.u_op('f2u', r)
            return r
        elif to_b == 'b':
            z = self.const_f(0.0) if from_b == 'f' else self.const_u(0)
            ct = 'f32' if from_b == 'f' else 'u32'
            return self.cmp_to_bool(ct, '!=', r, z)
        return r

    def coerce_val(self, v: Val, target_ty: str) -> Val:
        if v.ty == target_ty:
            return v
        if target_ty not in TYPE_INFO or v.ty not in TYPE_INFO:
            return v
        fb, fw = TYPE_INFO[v.ty]
        tb, tw = TYPE_INFO[target_ty]
        if fw == 1 and tw > 1:
            sr = self.coerce_scalar(v.regs[0], fb, tb)
            if target_ty in ('mat2', 'mat3', 'mat4'):
                n = int(math.isqrt(tw))
                z = self.const_f(0.0)
                regs = [sr if (c == r) else z for c in range(n) for r in range(n)]
                return Val(target_ty, regs=regs)
            return Val(target_ty, regs=[sr] * tw)
        if fw == tw:
            return Val(target_ty, regs=[self.coerce_scalar(r, fb, tb) for r in v.regs])
        raise TypeError(f"Cannot coerce {v.ty} to {target_ty}")

    def cmp_to_bool(self, cmptype: str, op: str, a: int, b: int) -> int:
        # Constant fold if possible
        ca, cb = self.is_const(a), self.is_const(b)
        if ca and cb:
            x, y = ca[1], cb[1]
            res = {'<': x < y, '<=': x <= y, '>': x > y, '>=': x >= y, '==': x == y, '!=': x != y}[op]
            return self.const_u(1 if res else 0)
        # Hardware branchless SH_OP_CMP -> 2 cycles, ZERO branches, ZERO exec-mask stalls!
        dst = self.new_reg()
        self.emit(('cmp', cmptype, op, dst, a, b))
        return dst

    def select_reg(self, cond_b: int, t_r: int, f_r: int) -> int:
        cc = self.is_const(cond_b)
        if cc is not None:
            return t_r if cc[1] != 0 else f_r
        dst = self.new_reg()
        self.emit(('sel', dst, cond_b, t_r, f_r))
        return dst

    def select_val(self, cond_b: int, tv: Val, fv: Val) -> Val:
        if tv.fields is not None:
            return Val(tv.ty, fields={k: self.select_val(cond_b, tv.fields[k], fv.fields[k]) for k in tv.fields})
        if tv.elems is not None:
            return Val(tv.ty, elems=[self.select_val(cond_b, a, b) for a, b in zip(tv.elems, fv.elems)])
        fv = self.coerce_val(fv, tv.ty)
        return Val(tv.ty, regs=[self.select_reg(cond_b, a, b) for a, b in zip(tv.regs, fv.regs)])

    # ---- Camera / Orbit / Pan Detection & Injection ----

    def detect_3d(self, src_text: str) -> bool:
        if self.mode == '3d': return True
        if self.mode == '2d': return False
        # Detect 3D raymarching/camera patterns
        has_cam = bool(re.search(r'\b(cameraRay|raymarch|march|trace|lookAt|camPos|rayDir)\b', src_text))
        has_ro_rd = bool(re.search(r'\bvec3\s+ro\b', src_text) and re.search(r'\bvec3\s+rd\b', src_text))
        has_eye = bool(re.search(r'\bvec3\s+eye\b', src_text) and re.search(r'\bvec3\s+target\b', src_text))
        return has_cam or has_ro_rd or has_eye

    def orbit_vec3(self, v: Val, is_pos: bool, target: Optional[Val] = None) -> Val:
        """Rotate 3D vector around target by (yaw, pitch) and scale pos distance by u_dist."""
        x, y, z = v.regs
        if is_pos and target is not None:
            x = self.b_op('fsub', x, target.regs[0])
            y = self.b_op('fsub', y, target.regs[1])
            z = self.b_op('fsub', z, target.regs[2])
        if is_pos:
            x = self.b_op('fmul', x, self.u_dist)
            y = self.b_op('fmul', y, self.u_dist)
            z = self.b_op('fmul', z, self.u_dist)
        # Pitch around X: y' = y*cp - z*sp, z' = y*sp + z*cp
        y1 = self.b_op('fsub', self.b_op('fmul', y, self.u_cos_p), self.b_op('fmul', z, self.u_sin_p))
        z1 = self.fma_op(y, self.u_sin_p, self.b_op('fmul', z, self.u_cos_p))
        # Yaw around Y: x' = x*cy + z1*sy, z2 = -x*sy + z1*cy
        x2 = self.fma_op(x, self.u_cos_y, self.b_op('fmul', z1, self.u_sin_y))
        z2 = self.b_op('fsub', self.b_op('fmul', z1, self.u_cos_y), self.b_op('fmul', x, self.u_sin_y))
        if is_pos and target is not None:
            x2 = self.b_op('fadd', x2, target.regs[0])
            y1 = self.b_op('fadd', y1, target.regs[1])
            z2 = self.b_op('fadd', z2, target.regs[2])
        return Val('vec3', regs=[x2, y1, z2])

    # ---- Top-Level Compilation Entry ----

    def compile(self, raw_src: str) -> Tuple[List[Tuple], bool]:
        if self.stage in ('vertex', 'fragment'):
            return self._compile_gfx(raw_src)
        self.detected_3d = self.detect_3d(raw_src)

        # Register structs & functions first
        top_gvars = []
        for d in self.decls:
            if d[0] == 'multi':
                for sub in d[1]:
                    self._reg_top(sub, top_gvars)
            else:
                self._reg_top(d, top_gvars)

        # Compute shader prologue:
        #   gx = global_id.x; gy = global_id.y (bounds check guards only final store32 -> saves 2 CF levels & avoids huge outer branches!)
        gx = self.new_reg(); self.emit(('sys', gx, 'global_id.x'))
        gy = self.new_reg(); self.emit(('sys', gy, 'global_id.y'))
        uw = self.new_reg(); self.emit(('unif', uw, 0))
        uh = self.new_reg(); self.emit(('unif', uh, 1))

        # Load standard Aquarium uniforms from UBO (buf1)
        res_x = self.load_ubo(0)
        res_y = self.load_ubo(4)
        u_t   = self.load_ubo(8)
        self.u_yaw   = self.load_ubo(12)
        self.u_pitch = self.load_ubo(16)
        self.u_dist  = self.load_ubo(20)
        self.u_cos_y = self.load_ubo(24)
        self.u_sin_y = self.load_ubo(28)
        self.u_cos_p = self.load_ubo(32)
        self.u_sin_p = self.load_ubo(36)
        u_lm  = self.load_ubo(40)
        u_op  = self.load_ubo(44)
        u_cm  = self.load_ubo(48)

        self.u_res = Val('vec2', regs=[res_x, res_y])
        self.u_time = Val('float', regs=[u_t])
        self.u_open = Val('float', regs=[u_op])
        self.u_light_mode = Val('int', regs=[u_lm])
        self.u_cam_mode = Val('int', regs=[u_cm])

        # Compute GLSL gl_FragCoord (bottom-up Y, +0.5 pixel center)
        half = self.const_f(0.5)
        fx = self.b_op('fadd', self.u_op('u2f', gx), half)
        # fy = (h - 1 - gy) + 0.5
        one_u = self.const_u(1)
        inv_y = self.b_op('sub', self.b_op('sub', uh, one_u), gy)
        fy = self.b_op('fadd', self.u_op('u2f', inv_y), half)

        if not self.detected_3d:
            # 2D interactive pan + zoom injected transparently into gl_FragCoord!
            cx = self.b_op('fmul', res_x, half)
            cy = self.b_op('fmul', res_y, half)
            fx = self.fma_op(self.b_op('fsub', fx, cx), self.u_dist, cx)
            fy = self.fma_op(self.b_op('fsub', fy, cy), self.u_dist, cy)
            fx = self.fma_op(self.u_yaw, res_y, fx)
            fy = self.fma_op(self.u_pitch, res_y, fy)

        self.u_frag_coord = Val('vec4', regs=[fx, fy, self.const_f(0.0), self.const_f(1.0)])

        # Register built-in uniforms & outputs in global scope
        self.define_var('uResolution', self.u_res)
        self.define_var('iResolution', Val('vec3', regs=[res_x, res_y, self.const_f(1.0)]))
        self.define_var('uTime', self.u_time)
        self.define_var('iTime', self.u_time)
        self.define_var('uOpen', self.u_open)
        self.define_var('uLightMode', self.u_light_mode)
        self.define_var('uCamMode', self.u_cam_mode)
        self.define_var('uCamYaw', Val('float', regs=[self.u_yaw]))
        self.define_var('uCamPitch', Val('float', regs=[self.u_pitch]))
        self.define_var('uCamDist', Val('float', regs=[self.u_dist]))
        self.define_var('uCosYaw', Val('float', regs=[self.u_cos_y]))
        self.define_var('uSinYaw', Val('float', regs=[self.u_sin_y]))
        self.define_var('uCosPitch', Val('float', regs=[self.u_cos_p]))
        self.define_var('uSinPitch', Val('float', regs=[self.u_sin_p]))
        self.define_var('gl_FragCoord', self.u_frag_coord)

        frag_out = self.alloc_var('vec4')
        self.define_var('fragColor', frag_out)
        self.define_var('gl_FragColor', frag_out)
        self.define_var('outColor', frag_out)

        # Initialize global variables
        for quals, tname, items in top_gvars:
            if 'uniform' in quals:
                for nm, arr, init in items:
                    if self.lookup_var(nm) is None:
                        self.define_var(nm, self.alloc_var(tname, arr))
                continue
            if 'out' in quals:
                for nm, arr, init in items:
                    if self.lookup_var(nm) is None:
                        self.define_var(nm, frag_out)
                continue
            for nm, arr, init in items:
                if init is not None:
                    v = self.lower_init(tname, arr, init)
                    if 'const' not in quals:
                        v = self.copy_val(v)
                    self.define_var(nm, v)
                else:
                    self.define_var(nm, self.alloc_var(tname, arr))

        # Lower main()
        if 'main' not in self.funcs:
            raise ValueError("No main() function found")
        main_fn = self.funcs['main'][-1]
        self.lower_fn_body(main_fn[4], ret_ty='void')

        # Pack fragColor -> XRGB8888 (0xFF_RR_GG_BB) and store to fb[(gy * uw + gx) * 4]
        z = self.const_f(0.0)
        one = self.const_f(1.0)
        c255 = self.const_f(255.0)
        half_f = self.const_f(0.5)
        r_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[0], z), one), c255, half_f)
        g_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[1], z), one), c255, half_f)
        b_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[2], z), one), c255, half_f)
        ri = self.u_op('f2u', r_f)
        gi = self.u_op('f2u', g_f)
        bi = self.u_op('f2u', b_f)

        t_g = self.new_reg(); self.emit(('bop_imm', 'shl_imm', t_g, gi, 8))
        t_r = self.new_reg(); self.emit(('bop_imm', 'shl_imm', t_r, ri, 16))
        px = self.b_op('or', bi, t_g)
        px = self.b_op('or', px, t_r)
        alpha = self.const_u(0xFF000000)
        px = self.b_op('or', px, alpha)

        row = self.b_op('mul', gy, uw)
        idx = self.b_op('add', row, gx)
        off = self.new_reg(); self.emit(('bop_imm', 'shl_imm', off, idx, 2))
        self.emit(('if', 'u32', '<', gx, uw))
        self.emit(('if', 'u32', '<', gy, uh))
        self.emit(('store', 0, off, px))
        self.emit(('endif',))
        self.emit(('endif',))
        return self.ops, self.detected_3d

    def _compile_gfx(self, raw_src: str) -> Tuple[List[Tuple], bool]:
        """Compile GLSL vertex or fragment shader directly to portable Kyogre VS/FS IR."""
        top_gvars = []
        for d in self.decls:
            if d[0] == 'multi':
                for sub in d[1]: self._reg_top(sub, top_gvars)
            else:
                self._reg_top(d, top_gvars)

        # u0..u63 scalar uniforms are rematerialized at point of use in lower_expr to minimize VGPR pressure!

        if self.stage == 'vertex':
            for attr, pfx in [('in_pos', 'in_pos'), ('in_col', 'in_col'), ('in_uv', 'in_uv')]:
                if re.search(r'\b' + attr + r'\b', raw_src):
                    rs = []
                    for c in ('x', 'y', 'z', 'w'):
                        r = self.new_reg()
                        self.emit(('sys', r, f'{pfx}.{c}'))
                        rs.append(r)
                    self.define_var(attr, Val('vec4', regs=rs))
            if re.search(r'\bgl_InstanceID\b', raw_src):
                r = self.new_reg()
                self.emit(('sys', r, 'instance_id'))
                self.define_var('gl_InstanceID', Val('int', regs=[r]))
            gl_pos = self.alloc_var('vec4')
            vp0 = self.alloc_var('vec4')
            vp1 = self.alloc_var('vec4')
            vp2 = self.alloc_var('vec4')
            self.define_var('gl_Position', gl_pos)
            self.define_var('vParam0', vp0)
            self.define_var('vParam1', vp1)
            self.define_var('vParam2', vp2)
        else:
            # Fragment stage: interpolate bary(0..n_params*4-1) with bary_last on final slot!
            total_b = self.n_params * 4
            bregs = []
            for b in range(total_b):
                r = self.new_reg()
                self.emit(('bary_last' if b == total_b - 1 else 'bary', r, b))
                bregs.append(r)
            self.define_var('vParam0', Val('vec4', regs=bregs[0:4]))
            if self.n_params >= 2:
                self.define_var('vParam1', Val('vec4', regs=bregs[4:8]))
            if self.n_params >= 3:
                self.define_var('vParam2', Val('vec4', regs=bregs[8:12]))
            frag_out = self.alloc_var('vec4')
            self.define_var('fragColor', frag_out)
            self.define_var('gl_FragColor', frag_out)

        # Initialize global const/vars
        for quals, tname, items in top_gvars:
            if 'uniform' in quals or 'in' in quals or 'out' in quals:
                for nm, arr, init in items:
                    if self.lookup_var(nm) is None:
                        self.define_var(nm, self.alloc_var(tname, arr))
                continue
            for nm, arr, init in items:
                if init is not None:
                    v = self.lower_init(tname, arr, init)
                    if 'const' not in quals: v = self.copy_val(v)
                    self.define_var(nm, v)
                else:
                    self.define_var(nm, self.alloc_var(tname, arr))

        main_fn = self.funcs['main'][-1]
        self.lower_fn_body(main_fn[4], ret_ty='void')

        if self.stage == 'vertex':
            self.stage_out_regs['pos'] = gl_pos.regs
            self.stage_out_regs['p0'] = vp0.regs
            if self.n_params >= 2: self.stage_out_regs['p1'] = vp1.regs
            if self.n_params >= 3: self.stage_out_regs['p2'] = vp2.regs
            # Emit explicit pinned exports at end of ops
            for k_idx, r in enumerate(gl_pos.regs): self.emit(('pin_out', 4 + k_idx, r))
            for k_idx, r in enumerate(vp0.regs): self.emit(('pin_out', 8 + k_idx, r))
            if self.n_params >= 2:
                for k_idx, r in enumerate(vp1.regs): self.emit(('pin_out', 12 + k_idx, r))
            if self.n_params >= 3:
                for k_idx, r in enumerate(vp2.regs): self.emit(('pin_out', 16 + k_idx, r))
        else:
            for k_idx, r in enumerate(frag_out.regs): self.emit(('pin_out', k_idx, r))
        return self.ops, True

    def _reg_top(self, d: Any, top_gvars: List):
        k = d[0]
        if k == 'struct':
            self.structs[d[1]] = d[2]
        elif k == 'fn_def':
            self.funcs.setdefault(d[2], []).append(d)
        elif k == 'gvar':
            top_gvars.append((d[1], d[2], d[3]))

    # ---- Statement Lowering ----

    def lower_fn_body(self, block: Any, ret_ty: str) -> Optional[Val]:
        has_ret = self._contains_early_return(block)
        # Fast SSA path: if no early return and body ends with `return expr;`, return expr directly
        # without allocating & zero-initializing temporary return registers!
        if not has_ret and ret_ty != 'void' and block is not None and block[0] == 'block' and block[1] and block[1][-1][0] == 'return' and block[1][-1][1] is not None:
            self.fn_ret_val_stack.append(None)
            self.fn_ret_flag_stack.append(None)
            self.has_early_ret_stack.append(False)
            self.scopes.append({})
            self._lower_stmt_list(block[1][:-1])
            rv = self.coerce_val(self.lower_expr(block[1][-1][1]), ret_ty)
            self.scopes.pop()
            self.fn_ret_val_stack.pop()
            self.fn_ret_flag_stack.pop()
            self.has_early_ret_stack.pop()
            return rv
        ret_val = None if ret_ty == 'void' else self.alloc_var(ret_ty)
        ret_flag = None
        if has_ret:
            ret_flag = self.new_reg()
            self.emit(('imm', ret_flag, 1))
        self.fn_ret_val_stack.append(ret_val)
        self.fn_ret_flag_stack.append(ret_flag)
        self.has_early_ret_stack.append(has_ret)
        self.scopes.append({})
        self.lower_stmt(block)
        self.scopes.pop()
        self.fn_ret_val_stack.pop()
        self.fn_ret_flag_stack.pop()
        self.has_early_ret_stack.pop()
        return ret_val

    def _contains_early_return(self, stmt: Any) -> bool:
        """True if block has a return statement anywhere other than as the final statement."""
        if stmt is None: return False
        if stmt[0] == 'block':
            stmts = stmt[1]
            for i, s in enumerate(stmts):
                if i == len(stmts) - 1 and s[0] == 'return':
                    continue
                if self._has_node(s, 'return'):
                    return True
            return False
        return self._has_node(stmt, 'return')

    def _has_node(self, node: Any, kind: str) -> bool:
        if not isinstance(node, tuple): return False
        if node[0] == kind: return True
        for x in node[1:]:
            if isinstance(x, tuple) and self._has_node(x, kind): return True
            if isinstance(x, list):
                for e in x:
                    if self._has_node(e, kind): return True
        return False

    def lower_stmt(self, s: Any):
        if s is None: return
        k = s[0]
        if k == 'empty' or k == 'discard':
            return
        if k == 'block':
            self.scopes.append({})
            self._lower_stmt_list(s[1])
            self.scopes.pop()
            return
        if k == 'var':
            quals, tname, items = s[1], s[2], s[3]
            for nm, arr, init in items:
                if init is not None:
                    v = self.lower_init(tname, arr, init)
                    if 'const' not in quals:
                        v = self.copy_val(v)
                    # Auto-inject 3D orbit into main()'s camera ray (ro/rd) if detected
                    if self.detected_3d and self.inline_depth == 0 and not self.camera_injected and tname == 'vec3':
                        if nm in ('ro', 'camPos', 'eye') and self.lookup_var('_aq_saved_ro') is None:
                            self.define_var('_aq_saved_ro', v)
                        elif nm in ('rd', 'rayDir') and self.lookup_var('_aq_saved_ro') is not None:
                            ro_v = self.lookup_var('_aq_saved_ro')
                            tgt_v = self.lookup_var('target') or self.lookup_var('ta') or self.lookup_var('lookAt')
                            if tgt_v is None or tgt_v.ty != 'vec3':
                                tgt_v = Val('vec3', regs=[self.const_f(0.0)] * 3)
                            new_ro = self.orbit_vec3(ro_v, True, tgt_v)
                            self.assign_val(ro_v, new_ro)
                            v = self.orbit_vec3(v, False)
                            self.camera_injected = True
                    self.define_var(nm, v)
                else:
                    self.define_var(nm, self.alloc_var(tname, arr))
            return
        if k == 'expr':
            self.lower_expr(s[1])
            return
        if k == 'return':
            if s[1] is not None and self.fn_ret_val_stack[-1] is not None:
                rv = self.lower_expr(s[1])
                self.assign_val(self.fn_ret_val_stack[-1], rv)
            rf = self.fn_ret_flag_stack[-1]
            if rf is not None:
                self.emit(('imm', rf, 0))
            return
        if k == 'break':
            if self.loop_break_stack and self.loop_break_stack[-1] is not None:
                self.emit(('imm', self.loop_break_stack[-1], 0))
            return
        if k == 'continue':
            if self.loop_cont_stack and self.loop_cont_stack[-1] is not None:
                self.emit(('imm', self.loop_cont_stack[-1], 0))
            return
        if k == 'if':
            cond_v = self.lower_expr(s[1])
            cb = self.coerce_scalar(cond_v.regs[0], scalar_base(cond_v.ty), 'b')
            cc = self.is_const(cb)
            if cc is not None:
                if cc[1] != 0:
                    self.lower_stmt(s[2])
                elif s[3] is not None:
                    self.lower_stmt(s[3])
                return
            # Branchless if-conversion for tiny pure single-assignment `if (cond) lv = expr;` (e.g. `if (d < hit.x) hit = vec2(d, id);`)!
            if s[3] is None:
                then_st = s[2]
                if then_st[0] == 'block' and len(then_st[1]) == 1:
                    then_st = then_st[1][0]
                if (then_st[0] == 'expr' and then_st[1][0] == 'assign' and then_st[1][1] == '='
                        and then_st[1][2][0] == 'ident' and not self._has_user_call(then_st[1][3])):
                    lv = self.lookup_var(then_st[1][2][1])
                    if lv is not None and lv.elems is None and lv.fields is None:
                        rv = self.coerce_val(self.lower_expr(then_st[1][3]), lv.ty)
                        self.assign_val(lv, self.select_val(cb, rv, lv))
                        return
            z = self.const_u(0)
            self.emit(('if', 'u32', '!=', cb, z))
            self.lower_stmt(s[2])
            if s[3] is not None:
                self.emit(('else',))
                self.lower_stmt(s[3])
            self.emit(('endif',))
            return
        if k == 'for':
            self._lower_for(s[1], s[2], s[3], s[4])
            return
        if k == 'while':
            self._lower_while(s[1], s[2])
            return
        if k == 'do_while':
            self.lower_stmt(s[1])
            self._lower_while(s[2], s[1])
            return
        raise NotImplementedError(f"Unsupported stmt: {k}")

    def _lower_stmt_list(self, stmts: List[Any]):
        """Emit statements, guarding subsequent statements after any potential break/continue/return."""
        rf = self.fn_ret_flag_stack[-1] if self.fn_ret_flag_stack else None
        bf = self.loop_break_stack[-1] if self.loop_break_stack else None
        cf = self.loop_cont_stack[-1] if self.loop_cont_stack else None
        guard_opened = 0
        for idx, st in enumerate(stmts):
            self.lower_stmt(st)
            if idx == len(stmts) - 1:
                break
            # If this statement could have set break/continue/return, guard the rest of this block!
            need_g = []
            if rf is not None and self._has_node(st, 'return'):
                need_g.append(rf)
            if bf is not None and self._has_node(st, 'break'):
                need_g.append(bf)
            if cf is not None and self._has_node(st, 'continue'):
                need_g.append(cf)
            if need_g:
                g = need_g[0]
                for extra in need_g[1:]:
                    g = self.b_op('and', g, extra)
                z = self.const_u(0)
                self.emit(('if', 'u32', '!=', g, z))
                guard_opened += 1
        for _ in range(guard_opened):
            self.emit(('endif',))

    def _has_user_call(self, node: Any) -> bool:
        if not isinstance(node, tuple): return False
        if node[0] == 'call' and node[1][0] == 'ident' and node[1][1] in self.funcs:
            return True
        for x in node[1:]:
            if isinstance(x, tuple) and self._has_user_call(x): return True
            if isinstance(x, list):
                for e in x:
                    if self._has_user_call(e): return True
        return False

    def _try_unroll_for(self, init, cond, step, body) -> Optional[bool]:
        """Try to statically unroll tiny leaf constant-bound loops (no nested loops or user calls, <= 4 iters)."""
        if init is None or cond is None or step is None:
            return False
        if (self._has_node(body, 'break') or self._has_node(body, 'continue') or
            self._has_node(body, 'return') or self._has_node(body, 'for') or
            self._has_node(body, 'while') or self._has_node(body, 'do_while') or
            self._has_user_call(body)):
            return False
        if self.in_loop > 0 or self.inline_depth > 2:
            return False
        # Pattern: int i = start; i < end; i++ (or ++i / i += 1)
        if init[0] != 'var' or init[2] != 'int' or len(init[3]) != 1:
            return False
        vname, arr, vinit = init[3][0]
        if arr is not None or vinit is None:
            return False
        try:
            start = eval_const_int(vinit)
        except Exception:
            return False
        if cond[0] != 'bin' or cond[1] not in ('<', '<=') or cond[2] != ('ident', vname):
            return False
        try:
            bound = eval_const_int(cond[3])
        except Exception:
            return False
        if cond[1] == '<=':
            bound += 1
        delta = 0
        if step[0] in ('post', 'unary') and step[1] == '++' and step[2] == ('ident', vname):
            delta = 1
        elif step[0] == 'assign' and step[1] == '+=' and step[2] == ('ident', vname):
            try: delta = eval_const_int(step[3])
            except Exception: return False
        else:
            return False
        if delta <= 0:
            return False
        iters = (bound - start + delta - 1) // delta
        if iters < 0 or iters > 4:
            return False
        self.scopes.append({})
        for k_idx in range(iters):
            iv = start + k_idx * delta
            self.define_var(vname, Val('int', regs=[self.const_i(iv)]))
            self.lower_stmt(body)
        self.scopes.pop()
        return True

    def _lower_for(self, init, cond, step, body):
        if self._try_unroll_for(init, cond, step, body):
            return
        self.scopes.append({})
        if init is not None:
            self.lower_stmt(init)
        has_brk = self._has_node(body, 'break')
        has_cnt = self._has_node(body, 'continue')
        has_ret = bool(self.fn_ret_flag_stack and self.fn_ret_flag_stack[-1] is not None and self._has_node(body, 'return'))
        bf = self.new_reg() if has_brk else None
        if bf is not None:
            self.emit(('imm', bf, 1))
        cf = self.new_reg() if has_cnt else None
        self.loop_break_stack.append(bf)
        self.loop_cont_stack.append(cf)
        self.in_loop += 1

        self.emit(('while_begin',))
        if cond is not None:
            cv = self.lower_expr(cond)
            cb = self.coerce_scalar(cv.regs[0], scalar_base(cv.ty), 'b')
        else:
            cb = self.const_u(1)
        if bf is not None:
            cb = self.b_op('and', cb, bf)
        if has_ret:
            cb = self.b_op('and', cb, self.fn_ret_flag_stack[-1])
        z = self.const_u(0)
        self.emit(('while_cond', 'u32', '!=', cb, z))
        if cf is not None:
            self.emit(('imm', cf, 1))
        self.lower_stmt(body)
        if step is not None:
            if bf is not None:
                self.emit(('if', 'u32', '!=', bf, z))
                self.lower_expr(step)
                self.emit(('endif',))
            else:
                self.lower_expr(step)
        self.emit(('while_end',))

        self.in_loop -= 1
        self.loop_break_stack.pop()
        self.loop_cont_stack.pop()
        self.scopes.pop()

    def _lower_while(self, cond, body):
        has_brk = self._has_node(body, 'break')
        has_cnt = self._has_node(body, 'continue')
        has_ret = bool(self.fn_ret_flag_stack and self.fn_ret_flag_stack[-1] is not None and self._has_node(body, 'return'))
        bf = self.new_reg() if has_brk else None
        if bf is not None:
            self.emit(('imm', bf, 1))
        cf = self.new_reg() if has_cnt else None
        self.loop_break_stack.append(bf)
        self.loop_cont_stack.append(cf)
        self.in_loop += 1

        self.emit(('while_begin',))
        cv = self.lower_expr(cond)
        cb = self.coerce_scalar(cv.regs[0], scalar_base(cv.ty), 'b')
        if bf is not None:
            cb = self.b_op('and', cb, bf)
        if has_ret:
            cb = self.b_op('and', cb, self.fn_ret_flag_stack[-1])
        z = self.const_u(0)
        self.emit(('while_cond', 'u32', '!=', cb, z))
        if cf is not None:
            self.emit(('imm', cf, 1))
        self.lower_stmt(body)
        self.emit(('while_end',))

        self.in_loop -= 1
        self.loop_break_stack.pop()
        self.loop_cont_stack.pop()

    def lower_init(self, tname: str, arr_len: Optional[int], init: Any) -> Val:
        if init[0] == 'init_list':
            elems = [self.coerce_val(self.lower_expr(e), tname) for e in init[1]]
            return Val(f'arr:{tname}:{len(elems)}', elems=elems)
        v = self.lower_expr(init)
        if arr_len is None:
            return self.coerce_val(v, tname)
        return v

    # ---- Lvalue Resolution ----

    def resolve_lvalue(self, e: Any) -> Val:
        k = e[0]
        if k == 'ident':
            v = self.lookup_var(e[1])
            if v is None:
                raise NameError(f"Undefined variable: {e[1]}")
            return v
        if k == 'field':
            base = self.resolve_lvalue(e[1])
            fld = e[2]
            if base.fields is not None:
                return base.fields[fld]
            # Vector swizzle lvalue (e.g. p.xz = ...)
            idxs = self._parse_swizzle(fld, len(base.regs))
            return Val(make_vec_type(scalar_base(base.ty), len(idxs)), regs=[base.regs[i] for i in idxs])
        if k == 'index':
            base = self.resolve_lvalue(e[1])
            idx_v = self.lower_expr(e[2])
            ic = self.is_const(idx_v.regs[0])
            if ic is None:
                raise ValueError("Dynamic lvalue indexing not supported")
            idx = int(ic[1])
            if base.elems is not None:
                return base.elems[idx]
            if base.ty in ('mat2', 'mat3', 'mat4'):
                n = int(math.isqrt(len(base.regs)))
                return Val(f'vec{n}', regs=base.regs[idx * n:(idx + 1) * n])
            return Val(make_vec_type(scalar_base(base.ty), 1), regs=[base.regs[idx]])
        raise ValueError(f"Unsupported lvalue: {e}")

    def _parse_swizzle(self, swiz: str, max_w: int) -> List[int]:
        for m in SWIZZLE_MAPS:
            if all(ch in m for ch in swiz):
                idxs = [m[ch] for ch in swiz]
                if all(i < max_w for i in idxs):
                    return idxs
        raise ValueError(f"Invalid swizzle .{swiz} on width {max_w}")

    # ---- Expression Lowering ----

    def lower_expr(self, e: Any) -> Val:
        k = e[0]
        if k == 'float': return Val('float', regs=[self.const_f(e[1])])
        if k == 'int':   return Val('int', regs=[self.const_i(e[1])])
        if k == 'uint':  return Val('uint', regs=[self.const_u(e[1])])
        if k == 'bool':  return Val('bool', regs=[self.const_u(1 if e[1] else 0)])
        if k == 'ident':
            v = self.lookup_var(e[1])
            if v is None:
                if self.stage != 'compute' and len(e[1]) >= 2 and e[1][0] == 'u' and e[1][1:].isdigit():
                    slot = int(e[1][1:])
                    if 0 <= slot < 64:
                        r = self.new_reg()
                        self.emit(('unif', r, slot))
                        self.used_unifs.add(slot)
                        return Val('float', regs=[r])
                raise NameError(f"Undefined identifier: {e[1]}")
            return v
        if k == 'comma':
            self.lower_expr(e[1])
            return self.lower_expr(e[2])
        if k == 'field':
            base = self.lower_expr(e[1])
            fld = e[2]
            if base.fields is not None:
                return base.fields[fld]
            idxs = self._parse_swizzle(fld, len(base.regs))
            return Val(make_vec_type(scalar_base(base.ty), len(idxs)), regs=[base.regs[i] for i in idxs])
        if k == 'index':
            base = self.lower_expr(e[1])
            idx_v = self.lower_expr(e[2])
            ic = self.is_const(idx_v.regs[0])
            if base.elems is not None:
                if ic is not None:
                    return base.elems[max(0, min(len(base.elems) - 1, int(ic[1])))]
                # Dynamic array read via select chain
                res = base.elems[0]
                for j in range(1, len(base.elems)):
                    eq = self.cmp_to_bool('s32', '==', idx_v.regs[0], self.const_i(j))
                    res = self.select_val(eq, base.elems[j], res)
                return res
            if base.ty in ('mat2', 'mat3', 'mat4'):
                n = int(math.isqrt(len(base.regs)))
                if ic is not None:
                    j = max(0, min(n - 1, int(ic[1])))
                    return Val(f'vec{n}', regs=base.regs[j * n:(j + 1) * n])
                res = Val(f'vec{n}', regs=base.regs[0:n])
                for j in range(1, n):
                    eq = self.cmp_to_bool('s32', '==', idx_v.regs[0], self.const_i(j))
                    res = self.select_val(eq, Val(f'vec{n}', regs=base.regs[j * n:(j + 1) * n]), res)
                return res
            # Vector dynamic/static component index
            st = make_vec_type(scalar_base(base.ty), 1)
            if ic is not None:
                return Val(st, regs=[base.regs[max(0, min(len(base.regs) - 1, int(ic[1])))]])
            r = base.regs[0]
            for j in range(1, len(base.regs)):
                eq = self.cmp_to_bool('s32', '==', idx_v.regs[0], self.const_i(j))
                r = self.select_reg(eq, base.regs[j], r)
            return Val(st, regs=[r])
        if k == 'unary':
            op = e[1]
            if op in ('++', '--'):
                lv = self.resolve_lvalue(e[2])
                one = self.const_f(1.0) if scalar_base(lv.ty) == 'f' else self.const_i(1)
                bop = ('fadd' if op == '++' else 'fsub') if scalar_base(lv.ty) == 'f' else ('add' if op == '++' else 'sub')
                nv = Val(lv.ty, regs=[self.b_op(bop, r, one) for r in lv.regs])
                self.assign_val(lv, nv)
                return lv
            v = self.lower_expr(e[2])
            if op == '+': return v
            if op == '-':
                if scalar_base(v.ty) == 'f':
                    return Val(v.ty, regs=[self.u_op('fneg', r) for r in v.regs])
                z = self.const_i(0)
                return Val(v.ty, regs=[self.b_op('sub', z, r) for r in v.regs])
            if op == '!':
                one = self.const_u(1)
                return Val('bool', regs=[self.b_op('xor', self.coerce_scalar(v.regs[0], scalar_base(v.ty), 'b'), one)])
            if op == '~':
                all1 = self.const_u(0xFFFFFFFF)
                return Val(v.ty, regs=[self.b_op('xor', r, all1) for r in v.regs])
        if k == 'post':
            op = e[1]
            lv = self.resolve_lvalue(e[2])
            old = self.copy_val(lv)
            one = self.const_f(1.0) if scalar_base(lv.ty) == 'f' else self.const_i(1)
            bop = ('fadd' if op == '++' else 'fsub') if scalar_base(lv.ty) == 'f' else ('add' if op == '++' else 'sub')
            nv = Val(lv.ty, regs=[self.b_op(bop, r, one) for r in lv.regs])
            self.assign_val(lv, nv)
            return old
        if k == 'assign':
            op, lhs_e, rhs_e = e[1], e[2], e[3]
            # Handle dynamic array/vector element assignment: arr[idx] op= rhs
            if lhs_e[0] == 'index':
                base = self.resolve_lvalue(lhs_e[1])
                idx_v = self.lower_expr(lhs_e[2])
                ic = self.is_const(idx_v.regs[0])
                if ic is None:
                    rv = self.lower_expr(rhs_e)
                    n_elems = len(base.elems) if base.elems is not None else len(base.regs)
                    for j in range(n_elems):
                        eq = self.cmp_to_bool('s32', '==', idx_v.regs[0], self.const_i(j))
                        slot = base.elems[j] if base.elems is not None else Val(make_vec_type(scalar_base(base.ty), 1), regs=[base.regs[j]])
                        val_j = rv if op == '=' else self.lower_bin_vals(op[:-1], slot, rv)
                        self.assign_val(slot, self.select_val(eq, val_j, slot))
                    return rv
            lv = self.resolve_lvalue(lhs_e)
            if op == '=':
                rv = self.lower_expr(rhs_e)
                self.assign_val(lv, rv)
                return lv
            bop = op[:-1]
            rv = self.lower_expr(rhs_e)
            res = self.lower_bin_vals(bop, lv, rv)
            self.assign_val(lv, res)
            return lv
        if k == 'ternary':
            cv = self.lower_expr(e[1])
            cb = self.coerce_scalar(cv.regs[0], scalar_base(cv.ty), 'b')
            cc = self.is_const(cb)
            if cc is not None:
                return self.lower_expr(e[2] if cc[1] != 0 else e[3])
            # Evaluate both branches conditionally to avoid side effects/NaNs & save work
            tv = self.lower_expr(e[2])
            fv = self.lower_expr(e[3])
            return self.select_val(cb, tv, fv)
        if k == 'bin':
            op = e[1]
            if op == '&&':
                av = self.lower_expr(e[2])
                ab = self.coerce_scalar(av.regs[0], scalar_base(av.ty), 'b')
                if not (self._has_node(e[3], 'assign') or self._has_node(e[3], 'post') or self._has_user_call(e[3])):
                    bv = self.lower_expr(e[3])
                    bb = self.coerce_scalar(bv.regs[0], scalar_base(bv.ty), 'b')
                    return Val('bool', regs=[self.b_op('and', ab, bb)])
                dst = self.new_reg(); self.emit(('imm', dst, 0))
                z = self.const_u(0)
                self.emit(('if', 'u32', '!=', ab, z))
                bv = self.lower_expr(e[3])
                bb = self.coerce_scalar(bv.regs[0], scalar_base(bv.ty), 'b')
                self.emit(('mov', dst, bb))
                self.emit(('endif',))
                return Val('bool', regs=[dst])
            if op == '||':
                av = self.lower_expr(e[2])
                ab = self.coerce_scalar(av.regs[0], scalar_base(av.ty), 'b')
                if not (self._has_node(e[3], 'assign') or self._has_node(e[3], 'post') or self._has_user_call(e[3])):
                    bv = self.lower_expr(e[3])
                    bb = self.coerce_scalar(bv.regs[0], scalar_base(bv.ty), 'b')
                    return Val('bool', regs=[self.b_op('or', ab, bb)])
                dst = self.new_reg(); self.emit(('imm', dst, 1))
                z = self.const_u(0)
                self.emit(('if', 'u32', '==', ab, z))
                bv = self.lower_expr(e[3])
                bb = self.coerce_scalar(bv.regs[0], scalar_base(bv.ty), 'b')
                self.emit(('mov', dst, bb))
                self.emit(('endif',))
                return Val('bool', regs=[dst])
            lv = self.lower_expr(e[2])
            rv = self.lower_expr(e[3])
            return self.lower_bin_vals(op, lv, rv)
        if k == 'call':
            return self.lower_call(e[1], e[2])
        raise NotImplementedError(f"Unsupported expr: {e}")

    def lower_bin_vals(self, op: str, lv: Val, rv: Val) -> Val:
        # Matrix * Vector / Vector * Matrix / Matrix * Matrix
        if op == '*' and (lv.ty in ('mat2', 'mat3', 'mat4') or rv.ty in ('mat2', 'mat3', 'mat4')):
            return self.lower_mat_mul(lv, rv)

        # Broadcast scalar <-> vector
        lb, lw = TYPE_INFO[lv.ty]
        rb, rw = TYPE_INFO[rv.ty]
        base = 'f' if ('f' in (lb, rb)) else ('u' if 'u' in (lb, rb) else ('i' if 'i' in (lb, rb) else 'b'))
        w = max(lw, rw)
        lregs = [self.coerce_scalar(r, lb, base) for r in lv.regs]
        rregs = [self.coerce_scalar(r, rb, base) for r in rv.regs]
        if lw == 1 and w > 1: lregs = lregs * w
        if rw == 1 and w > 1: rregs = rregs * w

        if op in ('<', '<=', '>', '>=', '==', '!='):
            ct = {'f': 'f32', 'i': 's32', 'u': 'u32', 'b': 'u32'}[base]
            if op in ('==', '!=') and w > 1:
                acc = self.cmp_to_bool(ct, '==', lregs[0], rregs[0])
                for a, b in zip(lregs[1:], rregs[1:]):
                    acc = self.b_op('and', acc, self.cmp_to_bool(ct, '==', a, b))
                if op == '!=':
                    acc = self.b_op('xor', acc, self.const_u(1))
                return Val('bool', regs=[acc])
            return Val('bool', regs=[self.cmp_to_bool(ct, op, lregs[0], rregs[0])])

        out_ty = lv.ty if lv.ty in ('mat2', 'mat3', 'mat4') else (rv.ty if rv.ty in ('mat2', 'mat3', 'mat4') else make_vec_type(base, w))
        out = []
        for a, b in zip(lregs, rregs):
            if base == 'f':
                if op == '+': out.append(self.b_op('fadd', a, b))
                elif op == '-': out.append(self.b_op('fsub', a, b))
                elif op == '*': out.append(self.b_op('fmul', a, b))
                elif op == '/': out.append(self.fdiv_op(a, b))
                elif op == '%':
                    q = self.u_op('ffloor', self.fdiv_op(a, b))
                    out.append(self.b_op('fsub', a, self.b_op('fmul', b, q)))
                else: raise NotImplementedError(f"float binop {op}")
            else:
                if op == '+': out.append(self.b_op('add', a, b))
                elif op == '-': out.append(self.b_op('sub', a, b))
                elif op == '*': out.append(self.b_op('mul', a, b))
                elif op == '&': out.append(self.b_op('and', a, b))
                elif op == '|': out.append(self.b_op('or', a, b))
                elif op == '^': out.append(self.b_op('xor', a, b))
                elif op == '<<':
                    cb = self.is_const(b)
                    r = self.new_reg()
                    self.emit(('bop_imm', 'shl_imm', r, a, int(cb[1]) & 31 if cb else 0))
                    out.append(r)
                elif op == '>>':
                    cb = self.is_const(b)
                    r = self.new_reg()
                    self.emit(('bop_imm', 'shr_imm', r, a, int(cb[1]) & 31 if cb else 0))
                    out.append(r)
                elif op == '/':
                    fa = self.u_op('s2f', a); fb = self.u_op('s2f', b)
                    out.append(self.u_op('f2s', self.fdiv_op(fa, fb)))
                elif op == '%':
                    fa = self.u_op('s2f', a); fb = self.u_op('s2f', b)
                    q = self.u_op('f2s', self.fdiv_op(fa, fb))
                    out.append(self.b_op('sub', a, self.b_op('mul', q, b)))
                else: raise NotImplementedError(f"int binop {op}")
        return Val(out_ty, regs=out)

    def lower_mat_mul(self, lv: Val, rv: Val) -> Val:
        # Column-major GLSL matrices: M[col][row] = regs[col*n + row]
        if lv.ty in ('mat2', 'mat3', 'mat4') and rv.ty == 'float':
            return Val(lv.ty, regs=[self.b_op('fmul', r, rv.regs[0]) for r in lv.regs])
        if rv.ty in ('mat2', 'mat3', 'mat4') and lv.ty == 'float':
            return Val(rv.ty, regs=[self.b_op('fmul', lv.regs[0], r) for r in rv.regs])
        if lv.ty in ('mat2', 'mat3', 'mat4') and rv.ty in ('vec2', 'vec3', 'vec4'):
            n = int(lv.ty[3])
            out = []
            for row in range(n):
                acc = self.b_op('fmul', lv.regs[0 * n + row], rv.regs[0])
                for col in range(1, n):
                    acc = self.fma_op(lv.regs[col * n + row], rv.regs[col], acc)
                out.append(acc)
            return Val(f'vec{n}', regs=out)
        if lv.ty in ('vec2', 'vec3', 'vec4') and rv.ty in ('mat2', 'mat3', 'mat4'):
            n = int(rv.ty[3])
            out = []
            for col in range(n):
                acc = self.b_op('fmul', lv.regs[0], rv.regs[col * n + 0])
                for row in range(1, n):
                    acc = self.fma_op(lv.regs[row], rv.regs[col * n + row], acc)
                out.append(acc)
            return Val(f'vec{n}', regs=out)
        if lv.ty == rv.ty and lv.ty in ('mat2', 'mat3', 'mat4'):
            n = int(lv.ty[3])
            out = []
            for col in range(n):
                for row in range(n):
                    acc = self.b_op('fmul', lv.regs[0 * n + row], rv.regs[col * n + 0])
                    for k in range(1, n):
                        acc = self.fma_op(lv.regs[k * n + row], rv.regs[col * n + k], acc)
                    out.append(acc)
            return Val(lv.ty, regs=out)
        raise TypeError(f"Incompatible mat mul: {lv.ty} * {rv.ty}")

    # ---- Calls: Constructors, GLSL Builtins, User Functions ----

    def lower_call(self, callee: Any, arg_exprs: List[Any]) -> Val:
        if callee[0] == 'arr_type':
            et = callee[1][1]
            elems = [self.coerce_val(self.lower_expr(a), et) for a in arg_exprs]
            return Val(f'arr:{et}:{len(elems)}', elems=elems)
        if callee[0] != 'ident':
            raise ValueError(f"Unsupported callee: {callee}")
        name = callee[1]

        # 1. Built-in type constructors (float, int, vec2/3/4, mat2/3/4, etc.)
        if name in BUILTIN_TYPES:
            args = [self.lower_expr(a) for a in arg_exprs]
            return self.lower_ctor(name, args)

        # 2. Struct constructors
        if name in self.structs:
            args = [self.lower_expr(a) for a in arg_exprs]
            flds = {}
            for (ft, fn, fal), av in zip(self.structs[name], args):
                flds[fn] = self.coerce_val(av, ft) if fal is None else av
            return Val(name, fields=flds)

        # 3. User-defined functions (check before builtins in case shader overrides)
        if name in self.funcs:
            # Intercept cameraRay(uv, eye, target, scale) for 3D orbit!
            if self.detected_3d and not self.camera_injected and name == 'cameraRay' and len(arg_exprs) == 4:
                self.camera_injected = True
                uv_v = self.lower_expr(arg_exprs[0])
                eye_v = self.lower_expr(arg_exprs[1])
                tgt_v = self.lower_expr(arg_exprs[2])
                scl_v = self.lower_expr(arg_exprs[3])
                orb_eye = self.orbit_vec3(eye_v, True, tgt_v)
                if arg_exprs[1][0] == 'ident':
                    self.assign_val(self.resolve_lvalue(arg_exprs[1]), orb_eye)
                return self._call_user_fn_vals(name, [uv_v, orb_eye, tgt_v, scl_v], arg_exprs)
            return self.lower_user_call(name, arg_exprs)

        # 4. GLSL built-in math functions (lowered to hardware-native Kyogre IR)
        args = [self.lower_expr(a) for a in arg_exprs]
        return self.lower_builtin(name, args)

    def lower_ctor(self, ty: str, args: List[Val]) -> Val:
        tb, tw = TYPE_INFO[ty]
        # Matrix constructor
        if ty in ('mat2', 'mat3', 'mat4'):
            n = int(ty[3])
            if len(args) == 1 and len(args[0].regs) == 1:
                s = self.coerce_scalar(args[0].regs[0], scalar_base(args[0].ty), 'f')
                z = self.const_f(0.0)
                return Val(ty, regs=[s if c == r else z for c in range(n) for r in range(n)])
            if len(args) == 1 and args[0].ty in ('mat2', 'mat3', 'mat4'):
                m = int(args[0].ty[3])
                z, one = self.const_f(0.0), self.const_f(1.0)
                regs = []
                for c in range(n):
                    for r in range(n):
                        if c < m and r < m:
                            regs.append(args[0].regs[c * m + r])
                        else:
                            regs.append(one if c == r else z)
                return Val(ty, regs=regs)
            flat = []
            for a in args:
                ab = scalar_base(a.ty)
                flat.extend(self.coerce_scalar(r, ab, 'f') for r in a.regs)
            return Val(ty, regs=flat[:tw])

        # Scalar / Vector constructor
        if len(args) == 1 and len(args[0].regs) == 1:
            sr = self.coerce_scalar(args[0].regs[0], scalar_base(args[0].ty), tb)
            return Val(ty, regs=[sr] * tw)
        flat = []
        for a in args:
            ab = scalar_base(a.ty)
            flat.extend(self.coerce_scalar(r, ab, tb) for r in a.regs)
        return Val(ty, regs=flat[:tw])

    def _match_overload(self, name: str, arg_tys: List[str]) -> Any:
        cands = self.funcs[name]
        if len(cands) == 1:
            return cands[0]
        # Exact type match first
        for fn in cands:
            params = fn[3]
            if len(params) == len(arg_tys) and all(p[1] == at for p, at in zip(params, arg_tys)):
                return fn
        # Same arity match
        for fn in cands:
            if len(fn[3]) == len(arg_tys):
                return fn
        return cands[0]

    def lower_user_call(self, name: str, arg_exprs: List[Any]) -> Val:
        # Evaluate args; keep lvalue references for out/inout params
        prelim_vals = []
        prelim_lvs = []
        for ae in arg_exprs:
            prelim_vals.append(self.lower_expr(ae))
        fn = self._match_overload(name, [v.ty for v in prelim_vals])
        return self._call_user_fn_vals(name, prelim_vals, arg_exprs, fn_override=fn)

    def _call_user_fn_vals(self, name: str, arg_vals: List[Val], arg_exprs: List[Any], fn_override: Any = None) -> Val:
        fn = fn_override or self._match_overload(name, [v.ty for v in arg_vals])
        ret_ty, _, params, body = fn[1], fn[2], fn[3], fn[4]
        if self.inline_depth > 16:
            raise RecursionError(f"Function recursion too deep: {name}")
        self.inline_depth += 1
        out_bindings = []
        self.scopes.append({})
        for (pquals, ptype, pname, parr), av, ae in zip(params, arg_vals, arg_exprs):
            if 'out' in pquals or 'inout' in pquals:
                dyn_out = None
                if ae[0] == 'index':
                    idx_v = self.lower_expr(ae[2])
                    if self.is_const(idx_v.regs[0]) is None:
                        base_v = self.resolve_lvalue(ae[1])
                        dyn_out = (base_v, idx_v.regs[0])
                if dyn_out is not None:
                    pv = self.copy_val(av) if 'inout' in pquals else self.alloc_var(ptype, parr)
                    self.define_var(pname, pv)
                    out_bindings.append((('dyn', dyn_out), pv))
                else:
                    lv = self.resolve_lvalue(ae)
                    pv = self.copy_val(lv) if 'inout' in pquals else self.alloc_var(ptype, parr)
                    self.define_var(pname, pv)
                    out_bindings.append((('lv', lv), pv))
            else:
                pv = self.copy_val(self.coerce_val(av, ptype) if parr is None else av)
                self.define_var(pname, pv)
        rv = self.lower_fn_body(body, ret_ty)
        self.scopes.pop()
        for (bk, target), pv in out_bindings:
            if bk == 'lv':
                self.assign_val(target, pv)
            else:
                base_v, idx_r = target
                n_elems = len(base_v.elems) if base_v.elems is not None else len(base_v.regs)
                for j in range(n_elems):
                    eq = self.cmp_to_bool('s32', '==', idx_r, self.const_i(j))
                    slot = base_v.elems[j] if base_v.elems is not None else Val(make_vec_type(scalar_base(base_v.ty), 1), regs=[base_v.regs[j]])
                    self.assign_val(slot, self.select_val(eq, pv, slot))
        self.inline_depth -= 1
        return rv if rv is not None else Val('void')

    def _vec_map1(self, v: Val, fn) -> Val:
        v = self.coerce_val(v, make_vec_type('f', len(v.regs)))
        return Val(v.ty, regs=[fn(r) for r in v.regs])

    def _vec_map2(self, a: Val, b: Val, fn) -> Val:
        w = max(len(a.regs), len(b.regs))
        a = self.coerce_val(a, make_vec_type('f', w))
        b = self.coerce_val(b, make_vec_type('f', w))
        return Val(a.ty, regs=[fn(x, y) for x, y in zip(a.regs, b.regs)])

    def _vec_map3(self, a: Val, b: Val, c: Val, fn) -> Val:
        w = max(len(a.regs), len(b.regs), len(c.regs))
        a = self.coerce_val(a, make_vec_type('f', w))
        b = self.coerce_val(b, make_vec_type('f', w))
        c = self.coerce_val(c, make_vec_type('f', w))
        return Val(a.ty, regs=[fn(x, y, z) for x, y, z in zip(a.regs, b.regs, c.regs)])

    def _atan1(self, x: int) -> int:
        # High-precision minimax atan(x) for all real x (max error < 1.5e-6 rad, 6 FMAs on |z| <= 1)
        ax = self.u_op('fabs', x)
        one = self.const_f(1.0)
        hpi = self.const_f(1.57079632679)
        zero = self.const_f(0.0)
        c0 = self.const_f(0.99997726)
        c1 = self.const_f(-0.33262347)
        c2 = self.const_f(0.19354346)
        c3 = self.const_f(-0.11643287)
        c4 = self.const_f(0.05265332)
        c5 = self.const_f(-0.01172120)
        gt1 = self.cmp_to_bool('f32', '>', ax, one)
        z = self.select_reg(gt1, self.u_op('frcp', ax), ax)
        z2 = self.b_op('fmul', z, z)
        p = self.fma_op(c5, z2, c4)
        p = self.fma_op(p, z2, c3)
        p = self.fma_op(p, z2, c2)
        p = self.fma_op(p, z2, c1)
        p = self.fma_op(p, z2, c0)
        a = self.b_op('fmul', z, p)
        a = self.select_reg(gt1, self.b_op('fsub', hpi, a), a)
        neg = self.cmp_to_bool('f32', '<', x, zero)
        return self.select_reg(neg, self.u_op('fneg', a), a)

    def _atan2(self, y: int, x: int) -> int:
        # 100% branchless, quad-exact minimax atan2(y, x) (max error < 1.5e-6 rad, ZERO if/else branches!)
        ax = self.u_op('fabs', x)
        ay = self.u_op('fabs', y)
        mn = self.b_op('fmin', ax, ay)
        mx = self.b_op('fmax', ax, ay)
        z = self.fdiv_op(mn, self.b_op('fmax', mx, self.const_f(1e-12)))
        z2 = self.b_op('fmul', z, z)
        p = self.fma_op(self.const_f(-0.01172120), z2, self.const_f(0.05265332))
        p = self.fma_op(p, z2, self.const_f(-0.11643287))
        p = self.fma_op(p, z2, self.const_f(0.19354346))
        p = self.fma_op(p, z2, self.const_f(-0.33262347))
        p = self.fma_op(p, z2, self.const_f(0.99997726))
        a = self.b_op('fmul', z, p)
        sw = self.cmp_to_bool('f32', '>', ay, ax)
        a = self.select_reg(sw, self.b_op('fsub', self.const_f(1.57079632679), a), a)
        zero = self.const_f(0.0)
        xneg = self.cmp_to_bool('f32', '<', x, zero)
        a = self.select_reg(xneg, self.b_op('fsub', self.const_f(3.14159265359), a), a)
        yneg = self.cmp_to_bool('f32', '<', y, zero)
        return self.select_reg(yneg, self.u_op('fneg', a), a)

    def _acos1(self, x: int) -> int:
        # Abramowitz & Stegun fast acos(x) (max error < 7e-5)
        ax = self.u_op('fabs', x)
        c1 = self.const_f(-0.0187293)
        c2 = self.const_f(0.0742610)
        c3 = self.const_f(-0.2121144)
        c4 = self.const_f(1.5707288)
        one = self.const_f(1.0)
        zero = self.const_f(0.0)
        pi = self.const_f(3.14159265359)
        p = self.fma_op(c1, ax, c2)
        p = self.fma_op(p, ax, c3)
        p = self.fma_op(p, ax, c4)
        s = self.u_op('fsqrt', self.b_op('fmax', self.b_op('fsub', one, ax), zero))
        r = self.b_op('fmul', p, s)
        neg = self.cmp_to_bool('f32', '<', x, zero)
        return self.select_reg(neg, self.b_op('fsub', pi, r), r)

    def lower_builtin(self, name: str, args: List[Val]) -> Val:
        # 1-arg hardware SFU & scalar/vec builtins
        if name == 'sin': return self._vec_map1(args[0], lambda r: self.u_op('fsin', r))
        if name == 'cos': return self._vec_map1(args[0], lambda r: self.u_op('fcos', r))
        if name == 'tan': return self._vec_map1(args[0], lambda r: self.fdiv_op(self.u_op('fsin', r), self.u_op('fcos', r)))
        if name == 'exp2': return self._vec_map1(args[0], lambda r: self.u_op('fexp2', r))
        if name == 'log2': return self._vec_map1(args[0], lambda r: self.u_op('flog2', self.b_op('fmax', r, self.const_f(1e-12))))
        if name == 'exp':
            l2e = self.const_f(1.44269504089)
            return self._vec_map1(args[0], lambda r: self.u_op('fexp2', self.b_op('fmul', r, l2e)))
        if name == 'log':
            ln2 = self.const_f(0.69314718056)
            return self._vec_map1(args[0], lambda r: self.b_op('fmul', self.u_op('flog2', self.b_op('fmax', r, self.const_f(1e-12))), ln2))
        if name == 'sqrt':
            z = self.const_f(0.0)
            return self._vec_map1(args[0], lambda r: self.u_op('fsqrt', self.b_op('fmax', r, z)))
        if name == 'inversesqrt':
            eps = self.const_f(1e-12)
            return self._vec_map1(args[0], lambda r: self.u_op('frsq', self.b_op('fmax', r, eps)))
        if name == 'abs':
            if scalar_base(args[0].ty) == 'f':
                return self._vec_map1(args[0], lambda r: self.u_op('fabs', r))
            z = self.const_i(0)
            return Val(args[0].ty, regs=[self.select_reg(self.cmp_to_bool('s32', '<', r, z), self.b_op('sub', z, r), r) for r in args[0].regs])
        if name == 'floor': return self._vec_map1(args[0], lambda r: self.u_op('ffloor', r))
        if name == 'ceil': return self._vec_map1(args[0], lambda r: self.u_op('fneg', self.u_op('ffloor', self.u_op('fneg', r))))
        if name == 'fract': return self._vec_map1(args[0], lambda r: self.u_op('ffract', r))
        if name == 'round':
            h = self.const_f(0.5)
            return self._vec_map1(args[0], lambda r: self.u_op('ffloor', self.b_op('fadd', r, h)))
        if name == 'sign':
            z, p1, m1 = self.const_f(0.0), self.const_f(1.0), self.const_f(-1.0)
            def _sgn(r):
                gt = self.cmp_to_bool('f32', '>', r, z)
                lt = self.cmp_to_bool('f32', '<', r, z)
                return self.select_reg(gt, p1, self.select_reg(lt, m1, z))
            return self._vec_map1(args[0], _sgn)
        if name == 'radians':
            k = self.const_f(math.pi / 180.0)
            return self._vec_map1(args[0], lambda r: self.b_op('fmul', r, k))
        if name == 'degrees':
            k = self.const_f(180.0 / math.pi)
            return self._vec_map1(args[0], lambda r: self.b_op('fmul', r, k))
        if name == 'atan':
            if len(args) == 1:
                return self._vec_map1(args[0], self._atan1)
            return self._vec_map2(args[0], args[1], self._atan2)
        if name == 'acos': return self._vec_map1(args[0], self._acos1)
        if name == 'asin':
            hpi = self.const_f(1.57079632679)
            return self._vec_map1(args[0], lambda r: self.b_op('fsub', hpi, self._acos1(r)))
        if name == 'tanh':
            def _th(r):
                cl = self.b_op('fmin', self.b_op('fmax', r, self.const_f(-8.0)), self.const_f(8.0))
                e2 = self.u_op('fexp2', self.b_op('fmul', cl, self.const_f(2.0 * 1.44269504)))
                one = self.const_f(1.0)
                return self.fdiv_op(self.b_op('fsub', e2, one), self.b_op('fadd', e2, one))
            return self._vec_map1(args[0], _th)
        if name == 'sinh':
            def _sh(r):
                cl = self.b_op('fmin', self.b_op('fmax', r, self.const_f(-12.0)), self.const_f(12.0))
                l2e = self.const_f(1.44269504)
                ep = self.u_op('fexp2', self.b_op('fmul', cl, l2e))
                em = self.u_op('fexp2', self.b_op('fmul', self.u_op('fneg', cl), l2e))
                return self.b_op('fmul', self.b_op('fsub', ep, em), self.const_f(0.5))
            return self._vec_map1(args[0], _sh)
        if name == 'cosh':
            def _ch(r):
                cl = self.b_op('fmin', self.b_op('fmax', r, self.const_f(-12.0)), self.const_f(12.0))
                l2e = self.const_f(1.44269504)
                ep = self.u_op('fexp2', self.b_op('fmul', cl, l2e))
                em = self.u_op('fexp2', self.b_op('fmul', self.u_op('fneg', cl), l2e))
                return self.b_op('fmul', self.b_op('fadd', ep, em), self.const_f(0.5))
            return self._vec_map1(args[0], _ch)

        # 2-arg & 3-arg builtins
        if name == 'min':
            if scalar_base(args[0].ty) == 'f' or scalar_base(args[1].ty) == 'f':
                return self._vec_map2(args[0], args[1], lambda a, b: self.b_op('fmin', a, b))
            w = max(len(args[0].regs), len(args[1].regs))
            a = self.coerce_val(args[0], make_vec_type('i', w))
            b = self.coerce_val(args[1], make_vec_type('i', w))
            return Val(a.ty, regs=[self.select_reg(self.cmp_to_bool('s32', '<', x, y), x, y) for x, y in zip(a.regs, b.regs)])
        if name == 'max':
            if scalar_base(args[0].ty) == 'f' or scalar_base(args[1].ty) == 'f':
                return self._vec_map2(args[0], args[1], lambda a, b: self.b_op('fmax', a, b))
            w = max(len(args[0].regs), len(args[1].regs))
            a = self.coerce_val(args[0], make_vec_type('i', w))
            b = self.coerce_val(args[1], make_vec_type('i', w))
            return Val(a.ty, regs=[self.select_reg(self.cmp_to_bool('s32', '>', x, y), x, y) for x, y in zip(a.regs, b.regs)])
        if name == 'pow':
            eps = self.const_f(1e-12)
            def _pw(a, b):
                cb = self.is_const(b)
                if cb and cb[0] == 'f':
                    e = cb[1]
                    if e == 0.0: return self.const_f(1.0)
                    if e == 1.0: return a
                    if e == 0.5: return self.u_op('fsqrt', self.b_op('fmax', a, self.const_f(0.0)))
                    if e == 0.25:
                        z = self.const_f(0.0)
                        return self.u_op('fsqrt', self.u_op('fsqrt', self.b_op('fmax', a, z)))
                    if e == -0.5: return self.u_op('frsq', self.b_op('fmax', a, eps))
                    if e == -1.0: return self.u_op('frcp', a)
                    # Exact binary exponentiation for small positive integer powers 2..32 (zero SFU stalls!)
                    n = int(round(e))
                    if 2 <= n <= 32 and abs(e - n) < 1e-6:
                        res = None
                        base = a
                        k = n
                        while k > 0:
                            if k & 1:
                                res = base if res is None else self.b_op('fmul', res, base)
                            k >>= 1
                            if k > 0:
                                base = self.b_op('fmul', base, base)
                        return res
                return self.u_op('fexp2', self.b_op('fmul', b, self.u_op('flog2', self.b_op('fmax', a, eps))))
            return self._vec_map2(args[0], args[1], _pw)
        if name == 'mod':
            return self._vec_map2(args[0], args[1], lambda a, b: self.b_op('fsub', a, self.b_op('fmul', b, self.u_op('ffloor', self.fdiv_op(a, b)))))
        if name == 'clamp':
            return self._vec_map3(args[0], args[1], args[2], lambda x, lo, hi: self.b_op('fmin', self.b_op('fmax', x, lo), hi))
        if name == 'mix':
            if scalar_base(args[2].ty) == 'b':
                w = max(len(args[0].regs), len(args[1].regs))
                a = self.coerce_val(args[0], make_vec_type('f', w))
                b = self.coerce_val(args[1], make_vec_type('f', w))
                c = args[2].regs if len(args[2].regs) == w else args[2].regs * w
                return Val(a.ty, regs=[self.select_reg(cc, y, x) for x, y, cc in zip(a.regs, b.regs, c)])
            return self._vec_map3(args[0], args[1], args[2], lambda a, b, t: self.fma_op(self.b_op('fsub', b, a), t, a))
        if name == 'step':
            z, one = self.const_f(0.0), self.const_f(1.0)
            return self._vec_map2(args[0], args[1], lambda e, x: self.select_reg(self.cmp_to_bool('f32', '<', x, e), z, one))
        if name == 'smoothstep':
            z, one, three, two = self.const_f(0.0), self.const_f(1.0), self.const_f(3.0), self.const_f(2.0)
            def _ss(e0, e1, x):
                t = self.fdiv_op(self.b_op('fsub', x, e0), self.b_op('fsub', e1, e0))
                t = self.b_op('fmin', self.b_op('fmax', t, z), one)
                return self.b_op('fmul', self.b_op('fmul', t, t), self.b_op('fsub', three, self.b_op('fmul', two, t)))
            return self._vec_map3(args[0], args[1], args[2], _ss)

        # Geometric builtins
        if name == 'dot':
            a = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            b = self.coerce_val(args[1], a.ty)
            acc = self.b_op('fmul', a.regs[0], b.regs[0])
            for x, y in zip(a.regs[1:], b.regs[1:]):
                acc = self.fma_op(x, y, acc)
            return Val('float', regs=[acc])
        if name == 'length':
            a = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            acc = self.b_op('fmul', a.regs[0], a.regs[0])
            for x in a.regs[1:]:
                acc = self.fma_op(x, x, acc)
            return Val('float', regs=[self.u_op('fsqrt', acc)])
        if name == 'distance':
            d = self.lower_bin_vals('-', args[0], args[1])
            return self.lower_builtin('length', [d])
        if name == 'normalize':
            a = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            acc = self.b_op('fmul', a.regs[0], a.regs[0])
            for x in a.regs[1:]:
                acc = self.fma_op(x, x, acc)
            inv = self.u_op('frsq', self.b_op('fmax', acc, self.const_f(1e-12)))
            return Val(a.ty, regs=[self.b_op('fmul', x, inv) for x in a.regs])
        if name == 'cross':
            a = self.coerce_val(args[0], 'vec3')
            b = self.coerce_val(args[1], 'vec3')
            ax, ay, az = a.regs
            bx, by, bz = b.regs
            cx = self.b_op('fsub', self.b_op('fmul', ay, bz), self.b_op('fmul', az, by))
            cy = self.b_op('fsub', self.b_op('fmul', az, bx), self.b_op('fmul', ax, bz))
            cz = self.b_op('fsub', self.b_op('fmul', ax, by), self.b_op('fmul', ay, bx))
            return Val('vec3', regs=[cx, cy, cz])
        if name == 'reflect':
            I = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            N = self.coerce_val(args[1], I.ty)
            d = self.lower_builtin('dot', [N, I]).regs[0]
            s = self.b_op('fmul', self.const_f(-2.0), d)
            return Val(I.ty, regs=[self.fma_op(s, nr, ir) for ir, nr in zip(I.regs, N.regs)])
        if name == 'faceforward':
            N = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            I = self.coerce_val(args[1], N.ty)
            Nref = self.coerce_val(args[2], N.ty)
            d = self.lower_builtin('dot', [Nref, I]).regs[0]
            neg = self.cmp_to_bool('f32', '<', d, self.const_f(0.0))
            neg_N = Val(N.ty, regs=[self.u_op('fneg', r) for r in N.regs])
            return self.select_val(neg, N, neg_N)
        if name == 'refract':
            I = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            N = self.coerce_val(args[1], I.ty)
            eta = self.coerce_val(args[2], 'float').regs[0]
            ndi = self.lower_builtin('dot', [N, I]).regs[0]
            one, z = self.const_f(1.0), self.const_f(0.0)
            k = self.b_op('fsub', one, self.b_op('fmul', self.b_op('fmul', eta, eta), self.b_op('fsub', one, self.b_op('fmul', ndi, ndi))))
            ok = self.cmp_to_bool('f32', '>=', k, z)
            sk = self.u_op('fsqrt', self.b_op('fmax', k, z))
            fac = self.fma_op(eta, ndi, sk)
            regs = [self.select_reg(ok, self.b_op('fsub', self.b_op('fmul', eta, ir), self.b_op('fmul', fac, nr)), z) for ir, nr in zip(I.regs, N.regs)]
            return Val(I.ty, regs=regs)
        if name in ('dFdx', 'dFdy', 'fwidth'):
            if self.stage in ('fragment', 'compute'):
                # In compute stage, global_id.y goes top-down while GLSL gl_FragCoord.y goes bottom-up -> negate ddy!
                dy_fn = (lambda r: self.u_op('fneg', self.u_op('ddy', r))) if self.stage == 'compute' else (lambda r: self.u_op('ddy', r))
                if name == 'dFdx':
                    return self._vec_map1(args[0], lambda r: self.u_op('ddx', r))
                if name == 'dFdy':
                    return self._vec_map1(args[0], dy_fn)
                return self._vec_map1(args[0], lambda r: self.b_op('fadd', self.u_op('fabs', self.u_op('ddx', r)), self.u_op('fabs', self.u_op('ddy', r))))
            px = self.fdiv_op(self.const_f(2.0), self.b_op('fmin', self.u_res.regs[0], self.u_res.regs[1]))
            return Val(args[0].ty, regs=[px] * len(args[0].regs))
        if name == 'floatBitsToUint':
            return Val(make_vec_type('u', len(args[0].regs)), regs=list(args[0].regs))
        if name == 'uintBitsToFloat':
            return Val(make_vec_type('f', len(args[0].regs)), regs=list(args[0].regs))
        if name == 'transpose':
            m = args[0]
            n = int(m.ty[3])
            return Val(m.ty, regs=[m.regs[r * n + c] for c in range(n) for r in range(n)])
        if name in ('lessThan', 'lessThanEqual', 'greaterThan', 'greaterThanEqual', 'equal', 'notEqual'):
            op_map = {'lessThan': '<', 'lessThanEqual': '<=', 'greaterThan': '>', 'greaterThanEqual': '>=', 'equal': '==', 'notEqual': '!='}
            w = len(args[0].regs)
            ct = {'f': 'f32', 'i': 's32', 'u': 'u32', 'b': 'u32'}[scalar_base(args[0].ty)]
            return Val(make_vec_type('b', w), regs=[self.cmp_to_bool(ct, op_map[name], x, y) for x, y in zip(args[0].regs, args[1].regs)])
        if name == 'any':
            acc = args[0].regs[0]
            for r in args[0].regs[1:]: acc = self.b_op('or', acc, r)
            return Val('bool', regs=[acc])
        if name == 'sampleRamp':
            # Hardware sample2d(tex0, u, v) -> vec4
            u_r = self.coerce_val(args[0], 'float').regs[0]
            v_r = self.coerce_val(args[1], 'float').regs[0]
            r0, r1, r2, r3 = self.new_reg(), self.new_reg(), self.new_reg(), self.new_reg()
            self.used_tex.add(0)
            self.emit(('sample2d', r0, r1, r2, r3, 0, u_r, v_r))
            return Val('vec4', regs=[r0, r1, r2, r3])
        if name == 'all':
            acc = args[0].regs[0]
            for r in args[0].regs[1:]: acc = self.b_op('and', acc, r)
            return Val('bool', regs=[acc])
        if name == 'isnan':
            a = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            return Val(make_vec_type('b', len(a.regs)), regs=[self.cmp_to_bool('f32', '!=', r, r) for r in a.regs])
        if name == 'isinf':
            a = self.coerce_val(args[0], make_vec_type('f', len(args[0].regs)))
            inf_r = self.const_f(float('inf'))
            return Val(make_vec_type('b', len(a.regs)), regs=[self.cmp_to_bool('f32', '==', self.u_op('fabs', r), inf_r) for r in a.regs])
        raise NotImplementedError(f"Unsupported GLSL builtin: {name}")

# ============================================================================
# Stage 4: DCE, Live-Range Register Allocation & Automatic Per-Thread LDS Spill
# ============================================================================

def op_defs_uses(op: Tuple) -> Tuple[List[int], List[int]]:
    k = op[0]
    if k in ('imm', 'unif', 'sys'): return [op[1]], []
    if k == 'mov': return [op[1]], [op[2]]
    if k == 'uop': return [op[2]], [op[3]]
    if k == 'bop': return [op[2]], [op[3], op[4]]
    if k == 'cmp': return [op[3]], [op[4], op[5]]
    if k in ('bop_imm', 'fop_imm'): return [op[2]], [op[3]]
    if k in ('fmamk', 'fmaak'): return [op[1]], [op[2], op[3]]
    if k == 'fma': return [op[1]], [op[2], op[3], op[4]]
    if k == 'sel': return [op[1]], [op[2], op[3], op[4]]
    if k in ('bary', 'bary_last'): return [op[1]], []
    if k == 'sample2d': return [op[1], op[2], op[3], op[4]], [op[6], op[7]]
    if k == 'pin_out': return [], [op[2]]
    if k == 'load': return [op[1]], [op[3]]
    if k == 'store': return [], [op[2], op[3]]
    if k in ('if', 'while_cond'): return [], [op[3], op[4]]
    return [], []

def _subst_op(op: Tuple, alias: Dict[int, int]) -> Optional[Tuple]:
    def s(r: int) -> int:
        return alias.get(r, r)
    k = op[0]
    if k == 'mov' and op[1] in alias:
        return None
    if k == 'mov': return ('mov', op[1], s(op[2]))
    if k == 'uop': return ('uop', op[1], op[2], s(op[3]))
    if k == 'bop': return ('bop', op[1], op[2], s(op[3]), s(op[4]))
    if k == 'cmp': return ('cmp', op[1], op[2], op[3], s(op[4]), s(op[5]))
    if k in ('bop_imm', 'fop_imm'): return (k, op[1], op[2], s(op[3]), op[4])
    if k in ('fmamk', 'fmaak'): return (k, op[1], s(op[2]), s(op[3]), op[4])
    if k == 'fma': return ('fma', op[1], s(op[2]), s(op[3]), s(op[4]))
    if k == 'sel': return ('sel', op[1], s(op[2]), s(op[3]), s(op[4]))
    if k == 'sample2d': return ('sample2d', op[1], op[2], op[3], op[4], op[5], s(op[6]), s(op[7]))
    if k == 'pin_out': return ('pin_out', op[1], s(op[2]))
    if k == 'load': return ('load', op[1], op[2], s(op[3]))
    if k == 'store': return ('store', op[1], s(op[2]), s(op[3]))
    if k in ('if', 'while_cond'): return (k, op[1], op[2], s(op[3]), s(op[4]))
    return op

def _run_copy_prop(ops: List[Tuple]) -> List[Tuple]:
    def_cnt: Dict[int, int] = {}
    for op in ops:
        for d in op_defs_uses(op)[0]:
            def_cnt[d] = def_cnt.get(d, 0) + 1
    alias: Dict[int, int] = {}
    for op in ops:
        if op[0] == 'mov':
            d, s = op[1], op[2]
            if def_cnt.get(d, 0) == 1 and def_cnt.get(s, 0) == 1 and d != s:
                while s in alias:
                    s = alias[s]
                alias[d] = s
    if not alias:
        return ops
    out = []
    for op in ops:
        no = _subst_op(op, alias)
        if no is not None:
            out.append(no)
    return out

def _run_dce(ops: List[Tuple]) -> List[Tuple]:
    for _ in range(6):
        used: Set[int] = set()
        for op in ops:
            used.update(op_defs_uses(op)[1])
        new_ops = []
        changed = False
        for op in ops:
            ds, _ = op_defs_uses(op)
            is_impure = (op[0] in ('store', 'pin_out', 'bary_last', 'sample2d')) or (op[0] == 'load' and op[2] == 0)
            if ds and not is_impure and all(d not in used for d in ds):
                changed = True
                continue
            new_ops.append(op)
        ops = new_ops
        if not changed:
            break
    return ops

def _is_pure_cse_op(op: Tuple) -> bool:
    k = op[0]
    if k in ('unif', 'sys', 'bop', 'bop_imm', 'fop_imm', 'fmamk', 'fmaak', 'cmp', 'fma', 'sel'):
        return True
    if k == 'uop' and op[1] not in ('ddx', 'ddy'):
        return True
    if k == 'load' and op[2] == 1:  # UBO read
        return True
    return False

def _op_cse_key(op: Tuple) -> Tuple:
    k = op[0]
    if k == 'unif': return ('unif', op[2])
    if k == 'sys':  return ('sys', op[2])
    if k == 'uop':  return ('uop', op[1], op[3])
    if k == 'bop':
        a, b = op[3], op[4]
        if op[1] in ('fadd', 'fmul', 'fmin', 'fmax', 'add', 'mul', 'and', 'or', 'xor') and a > b:
            a, b = b, a
        return ('bop', op[1], a, b)
    if k in ('bop_imm', 'fop_imm'): return (k, op[1], op[3], op[4])
    if k == 'fmamk': return ('fmamk', op[2], op[3], op[4])
    if k == 'fmaak':
        a, b = op[2], op[3]
        if a > b: a, b = b, a
        return ('fmaak', a, b, op[4])
    if k == 'cmp': return ('cmp', op[1], op[2], op[4], op[5])
    if k == 'fma':
        a, b, c = op[2], op[3], op[4]
        if a > b: a, b = b, a
        return ('fma', a, b, c)
    if k == 'sel': return ('sel', op[2], op[3], op[4])
    if k == 'load': return ('load', op[2], op[3])
    return ('none',)

def _run_scoped_cse(ops: List[Tuple]) -> List[Tuple]:
    """Dominator-scoped CSE over pure single-def SSA operations."""
    def_cnt: Dict[int, int] = {}
    for op in ops:
        for d in op_defs_uses(op)[0]:
            def_cnt[d] = def_cnt.get(d, 0) + 1
    scopes: List[Dict[Tuple, int]] = [{}]
    out: List[Tuple] = []
    for op in ops:
        k = op[0]
        if k in ('if', 'while_begin'):
            out.append(op)
            scopes.append({})
            continue
        if k == 'else':
            scopes.pop()
            scopes.append({})
            out.append(op)
            continue
        if k in ('endif', 'while_end'):
            scopes.pop()
            out.append(op)
            continue
        ds, us = op_defs_uses(op)
        if _is_pure_cse_op(op) and len(ds) == 1 and def_cnt.get(ds[0], 0) == 1 and all(def_cnt.get(u, 0) == 1 for u in us):
            key = _op_cse_key(op)
            hit = None
            for sc in reversed(scopes):
                if key in sc:
                    hit = sc[key]
                    break
            if hit is not None:
                out.append(('mov', ds[0], hit))
                continue
            scopes[-1][key] = ds[0]
        out.append(op)
    return out

def _run_licm(ops: List[Tuple]) -> List[Tuple]:
    """Hoist unconditional pure loop-invariant ops (and chains!) outside enclosing while loops."""
    for _pass in range(4):
        def_cnt: Dict[int, int] = {}
        def_pos: Dict[int, int] = {}
        for idx, op in enumerate(ops):
            for d in op_defs_uses(op)[0]:
                def_cnt[d] = def_cnt.get(d, 0) + 1
                def_pos[d] = idx

        # Find innermost-first while loops: (ws, we)
        lstack: List[int] = []
        loops: List[Tuple[int, int]] = []
        for idx, op in enumerate(ops):
            if op[0] == 'while_begin':
                lstack.append(idx)
            elif op[0] == 'while_end' and lstack:
                loops.append((lstack.pop(), idx))
        if not loops:
            break

        # Hoist from each loop: collect moves as dict[loop_start] -> list of ops, plus skip indices
        hoisted_at: Dict[int, List[Tuple]] = {}
        skip_idx: Set[int] = set()
        moved_any = False
        # Process innermost loops first (smallest span)
        loops.sort(key=lambda x: x[1] - x[0])
        claimed_regs: Set[int] = set()
        for ws, we in loops:
            # Identify every op strictly inside (ws, we) at relative if_depth == 0 and relative while_depth == 0
            rel_if = 0
            rel_wh = 0
            hoist_list: List[Tuple] = []
            hoist_regs: Set[int] = set()
            for idx in range(ws + 1, we):
                if idx in skip_idx:
                    continue
                op = ops[idx]
                k = op[0]
                if k == 'while_begin': rel_wh += 1; continue
                if k == 'while_end':   rel_wh -= 1; continue
                if k == 'if':          rel_if += 1; continue
                if k == 'endif':       rel_if -= 1; continue
                if k == 'else':        continue
                if rel_if != 0 or rel_wh != 0:
                    continue
                if not _is_pure_cse_op(op):
                    continue
                ds, us = op_defs_uses(op)
                if len(ds) != 1 or def_cnt.get(ds[0], 0) != 1 or ds[0] in claimed_regs:
                    continue
                # Every operand must be single-def AND defined strictly before ws (or already hoisted from this loop!)
                ok = True
                for u in us:
                    if def_cnt.get(u, 0) != 1:
                        ok = False; break
                    if u not in hoist_regs and def_pos.get(u, ws) >= ws:
                        ok = False; break
                if ok:
                    hoist_list.append(op)
                    hoist_regs.add(ds[0])
                    claimed_regs.add(ds[0])
                    skip_idx.add(idx)
                    moved_any = True
            if hoist_list:
                hoisted_at.setdefault(ws, []).extend(hoist_list)

        if not moved_any:
            break
        new_ops: List[Tuple] = []
        for idx, op in enumerate(ops):
            if idx in hoisted_at:
                new_ops.extend(hoisted_at[idx])
            if idx not in skip_idx:
                new_ops.append(op)
        ops = new_ops
    return ops

def _run_imm_fold(ops: List[Tuple]) -> List[Tuple]:
    """Fold single-def immediate operands directly into hardware F*_IMM / U32_IMM VOP2 instructions!"""
    def_cnt: Dict[int, int] = {}
    imm_val: Dict[int, int] = {}
    for op in ops:
        for d in op_defs_uses(op)[0]:
            def_cnt[d] = def_cnt.get(d, 0) + 1
    for op in ops:
        if op[0] == 'imm' and def_cnt.get(op[1], 0) == 1:
            imm_val[op[1]] = op[2] & 0xFFFFFFFF

    out: List[Tuple] = []
    for op in ops:
        if op[0] == 'bop':
            fn, d, a, b = op[1], op[2], op[3], op[4]
            if fn in ('fadd', 'fmul', 'fmin', 'fmax'):
                if b in imm_val:
                    out.append(('fop_imm', fn, d, a, imm_val[b]))
                    continue
                if a in imm_val:
                    out.append(('fop_imm', fn, d, b, imm_val[a]))
                    continue
            elif fn == 'fsub':
                if b in imm_val:
                    out.append(('fop_imm', 'fsub', d, a, imm_val[b]))
                    continue
                if a in imm_val:
                    if imm_val[a] == 0:
                        out.append(('uop', 'fneg', d, b))
                    else:
                        out.append(('fop_imm', 'frsub', d, b, imm_val[a]))
                    continue
            elif fn in ('add', 'and', 'or'):
                if b in imm_val:
                    out.append(('bop_imm', fn + '_imm', d, a, imm_val[b]))
                    continue
                if a in imm_val:
                    out.append(('bop_imm', fn + '_imm', d, b, imm_val[a]))
                    continue
        elif op[0] == 'fma':
            d, a, b, c = op[1], op[2], op[3], op[4]
            if c in imm_val and a not in imm_val and b not in imm_val:
                out.append(('fmaak', d, a, b, imm_val[c]))
                continue
            if b in imm_val and a not in imm_val and c not in imm_val:
                out.append(('fmamk', d, a, c, imm_val[b]))
                continue
            if a in imm_val and b not in imm_val and c not in imm_val:
                out.append(('fmamk', d, b, c, imm_val[a]))
                continue
        out.append(op)
    return out

def _run_fmak_fuse(ops: List[Tuple]) -> List[Tuple]:
    """Fuse adjacent single-use fmul_imm + fadd/fsub -> v_fmamk_f32 and fmul + fadd_imm/fsub_imm -> v_fmaak_f32!"""
    use_tot: Dict[int, int] = {}
    def_tot: Dict[int, int] = {}
    for op in ops:
        ds, us = op_defs_uses(op)
        for d in ds: def_tot[d] = def_tot.get(d, 0) + 1
        for u in us: use_tot[u] = use_tot.get(u, 0) + 1
    out: List[Tuple] = []
    i = 0
    n = len(ops)
    while i < n:
        op = ops[i]
        if i + 1 < n and op[0] == 'fop_imm' and op[1] == 'fmul' and def_tot.get(op[2], 0) == 1 and use_tot.get(op[2], 0) == 1:
            t, a, K = op[2], op[3], op[4]
            nxt = ops[i + 1]
            if nxt[0] == 'bop' and nxt[1] == 'fadd':
                if nxt[3] == t and nxt[4] != t:
                    out.append(('fmamk', nxt[2], a, nxt[4], K)); i += 2; continue
                if nxt[4] == t and nxt[3] != t:
                    out.append(('fmamk', nxt[2], a, nxt[3], K)); i += 2; continue
            elif nxt[0] == 'bop' and nxt[1] == 'fsub' and nxt[4] == t and nxt[3] != t:
                # c - a * K == a * (-K) + c -> single-cycle v_fmamk_f32!
                out.append(('fmamk', nxt[2], a, nxt[3], K ^ 0x80000000)); i += 2; continue
        elif i + 1 < n and op[0] == 'bop' and op[1] == 'fmul' and def_tot.get(op[2], 0) == 1 and use_tot.get(op[2], 0) == 1:
            t, a, b = op[2], op[3], op[4]
            nxt = ops[i + 1]
            if nxt[0] == 'fop_imm' and nxt[3] == t:
                if nxt[1] == 'fadd':
                    out.append(('fmaak', nxt[2], a, b, nxt[4])); i += 2; continue
                if nxt[1] == 'fsub':
                    out.append(('fmaak', nxt[2], a, b, nxt[4] ^ 0x80000000)); i += 2; continue
        out.append(op)
        i += 1
    return out

def _run_dse(ops: List[Tuple]) -> List[Tuple]:
    """Basic-block backward Dead-Store Elimination: drop pure writes overwritten before any read."""
    out: List[Tuple] = []
    # Process basic blocks separated by any control-flow op
    cf_ops = {'if', 'else', 'endif', 'while_begin', 'while_cond', 'while_end'}
    i = 0
    n = len(ops)
    while i < n:
        if ops[i][0] in cf_ops:
            out.append(ops[i])
            i += 1
            continue
        j = i
        while j < n and ops[j][0] not in cf_ops:
            j += 1
        # Backward scan over straight-line block ops[i:j]
        overwritten: Set[int] = set()
        kept: List[Tuple] = []
        for k_idx in range(j - 1, i - 1, -1):
            op = ops[k_idx]
            ds, us = op_defs_uses(op)
            is_impure = (op[0] in ('store', 'pin_out', 'bary_last', 'sample2d')) or (op[0] == 'load' and op[2] == 0)
            if not is_impure and len(ds) == 1 and ds[0] in overwritten:
                continue
            kept.append(op)
            for d in ds:
                overwritten.add(d)
            for u in us:
                overwritten.discard(u)
        kept.reverse()
        out.extend(kept)
        i = j
    return out

def _run_cmp_branch_fuse(ops: List[Tuple]) -> List[Tuple]:
    """Fuse `t = cmp <ct> a <op> b` + `if u32 t != 0` directly into `if <ct> a <op> b` (cuts branch setup in half!)."""
    def_cnt: Dict[int, int] = {}
    use_cnt: Dict[int, int] = {}
    imm_zero: Set[int] = set()
    cmp_def: Dict[int, Tuple] = {}
    for op in ops:
        ds, us = op_defs_uses(op)
        for d in ds: def_cnt[d] = def_cnt.get(d, 0) + 1
        for u in us: use_cnt[u] = use_cnt.get(u, 0) + 1
    for op in ops:
        if op[0] == 'imm' and def_cnt.get(op[1], 0) == 1 and (op[2] & 0xFFFFFFFF) == 0:
            imm_zero.add(op[1])
        elif op[0] == 'cmp' and def_cnt.get(op[3], 0) == 1 and use_cnt.get(op[3], 0) == 1:
            if def_cnt.get(op[4], 0) == 1 and def_cnt.get(op[5], 0) == 1:
                cmp_def[op[3]] = op
    inv_op = {'<': '>=', '<=': '>', '>': '<=', '>=': '<', '==': '!=', '!=': '=='}
    out: List[Tuple] = []
    for op in ops:
        if op[0] == 'if' and op[1] == 'u32' and op[2] in ('!=', '=='):
            a, b = op[3], op[4]
            if b in imm_zero and a in cmp_def:
                c = cmp_def[a]
                cop = c[2] if op[2] == '!=' else inv_op[c[2]]
                out.append(('if', c[1], cop, c[4], c[5]))
                continue
            if a in imm_zero and b in cmp_def:
                c = cmp_def[b]
                cop = c[2] if op[2] == '!=' else inv_op[c[2]]
                out.append(('if', c[1], cop, c[4], c[5]))
                continue
        out.append(op)
    return out

def optimize_vir(ops: List[Tuple]) -> List[Tuple]:
    """Full compounding optimization pipeline: DSE -> CopyProp -> Smart FMA -> ImmFold -> CSE -> LICM -> CmpFuse -> DCE."""
    ops = _run_dse(ops)
    ops = _run_copy_prop(ops)

    # Smart FMA fusion: fuse fmul(a, b) + fadd(t, c) -> fma(a, b, c) ONLY when operands are NOT
    # single-use immediates (otherwise fmul_imm + fadd_imm is 2 insns / 0 VGPRs vs 3 insns / 2 VGPRs for v_mov+v_mov+v_fma!).
    use_tot: Dict[int, int] = {}
    def_tot: Dict[int, int] = {}
    imm_regs: Set[int] = set()
    for op in ops:
        ds, us = op_defs_uses(op)
        for d in ds: def_tot[d] = def_tot.get(d, 0) + 1
        for u in us: use_tot[u] = use_tot.get(u, 0) + 1
    for op in ops:
        if op[0] == 'imm' and def_tot.get(op[1], 0) == 1:
            imm_regs.add(op[1])

    def _is_su_imm(r: int) -> bool:
        return r in imm_regs and use_tot.get(r, 0) <= 1

    fused: List[Tuple] = []
    i = 0
    n_ops = len(ops)
    while i < n_ops:
        op = ops[i]
        if (i + 1 < n_ops and op[0] == 'bop' and op[1] == 'fmul'
                and def_tot.get(op[2], 0) == 1 and use_tot.get(op[2], 0) == 1):
            nxt = ops[i + 1]
            if nxt[0] == 'bop' and nxt[1] == 'fadd':
                t, a, b = op[2], op[3], op[4]
                if nxt[3] == t and nxt[4] != t:
                    c = nxt[4]
                    if not (_is_su_imm(a) or _is_su_imm(b) or _is_su_imm(c)):
                        fused.append(('fma', nxt[2], a, b, c))
                        i += 2
                        continue
                if nxt[4] == t and nxt[3] != t:
                    c = nxt[3]
                    if not (_is_su_imm(a) or _is_su_imm(b) or _is_su_imm(c)):
                        fused.append(('fma', nxt[2], a, b, c))
                        i += 2
                        continue
        fused.append(op)
        i += 1
    ops = fused

    ops = _run_imm_fold(ops)
    ops = _run_fmak_fuse(ops)
    ops = _run_dce(ops)
    ops = _run_scoped_cse(ops)
    ops = _run_dse(ops)
    ops = _run_copy_prop(ops)
    ops = _run_licm(ops)
    ops = _run_scoped_cse(ops)
    ops = _run_dse(ops)
    ops = _run_copy_prop(ops)
    ops = _run_fmak_fuse(ops)
    ops = _run_cmp_branch_fuse(ops)
    ops = _run_dce(ops)
    return ops

def allocate_and_emit_kyogre(ops: List[Tuple], shader_name: str, local_x: int = 8, local_y: int = 4, max_vregs: int = 96,
                             stage: str = 'compute', used_unifs: Optional[Set[int]] = None, used_tex: Optional[Set[int]] = None) -> Tuple[str, Dict[str, int]]:
    """
    Linear-scan live-range allocator targeting Kyogre's portable v0..v31.
    If simultaneous live temps exceed physical register budget, spills cold temps
    to per-thread on-chip LDS (`shared` memory, 100% portable across RDNA2/3/Adreno/SPIR-V).
    """
    ops = optimize_vir(ops)
    n = len(ops)

    # Track while-loop spans so any reg live across a loop stays live until while_end
    loop_stack: List[int] = []
    loop_spans: List[Tuple[int, int]] = []
    for i, op in enumerate(ops):
        if op[0] == 'while_begin':
            loop_stack.append(i)
        elif op[0] == 'while_end' and loop_stack:
            loop_spans.append((loop_stack.pop(), i))

    # Compute live intervals [first_def, last_use] and loop-depth-weighted use counts!
    # Weighting inner-loop uses by 16^depth keeps raymarch hot vars in VGPRs instead of LDS spills!
    first_def: Dict[int, int] = {}
    last_use: Dict[int, int] = {}
    use_cnt: Dict[int, int] = {}

    cur_ldepth = 0
    for i, op in enumerate(ops):
        if op[0] == 'while_begin': cur_ldepth += 1
        elif op[0] == 'while_end': cur_ldepth = max(0, cur_ldepth - 1)
        w = 1 << (min(cur_ldepth, 4) * 4)
        ds, us = op_defs_uses(op)
        for r in ds:
            if r not in first_def: first_def[r] = i
            last_use[r] = max(last_use.get(r, i), i)
            use_cnt[r] = use_cnt.get(r, 0) + w
        for r in us:
            if r not in first_def: first_def[r] = 0
            last_use[r] = max(last_use.get(r, i), i)
            use_cnt[r] = use_cnt.get(r, 0) + w

    # Extend intervals across any enclosing while loop!
    # If a var is defined before loop_start and used inside [loop_start, loop_end], extend last_use to loop_end.
    # If a var is defined AND used inside a loop (or reassigned), extend [first_def, last_use] to cover back-edge.
    changed = True
    while changed:
        changed = False
        for ls, le in loop_spans:
            for r in list(first_def.keys()):
                s, e = first_def[r], last_use[r]
                if s <= ls and e >= ls and e < le:
                    last_use[r] = le
                    changed = True

    # Identify single-def immediate constants that can be rematerialized in 1 ALU cycle instead of spilling to LDS!
    def_cnt_all: Dict[int, int] = {}
    for op in ops:
        ds, _ = op_defs_uses(op)
        for d in ds:
            def_cnt_all[d] = def_cnt_all.get(d, 0) + 1
    remat_imm: Dict[int, int] = {}
    for op in ops:
        if op[0] == 'imm' and def_cnt_all.get(op[1], 0) == 1:
            remat_imm[op[1]] = op[2] & 0xFFFFFFFF

    # Pin all while_cond operands to physical registers (never spilled!) so loop back-edge
    # always compares live physical registers directly without needing reloads inside the header.
    pinned_regs: Set[int] = set()
    for op in ops:
        if op[0] == 'while_cond':
            pinned_regs.add(op[3])
            pinned_regs.add(op[4])

    # Also extend if a reg is defined inside an `if`/`else` and also defined/used outside (already covered by first_def..last_use!)
    intervals = sorted(((first_def[r], last_use[r], r) for r in first_def), key=lambda x: (x[0], x[1]))

    # Reserve hardware output/scratch slots for VS (v4..v19 outputs, v20..v23 sample2d scratch if used)
    # and FS (v0..v3 outputs, v4..v7 sample2d scratch)
    min_phys = 0
    tex_scr_base = 4
    if stage == 'vertex':
        if used_tex:
            tex_scr_base = 20
            min_phys = 24
        else:
            min_phys = 20
    elif stage == 'fragment':
        min_phys = 8

    # Copy-coalescing hints: prefer allocating mov destinations to their source's freed VGPR!
    copy_hint: Dict[int, int] = {}
    for op in ops:
        if op[0] == 'mov' and op[1] not in copy_hint:
            copy_hint[op[1]] = op[2]

    # Pass 1: linear-scan register allocation; Pass 2: exact interference-free interval coloring for spilled regs!
    # Rematerializable immediates NEVER take LDS slots and are evicted before any computed value!
    def spill_key(vreg: int, end_pos: int):
        # Lower key = preferred to KEEP in VGPR; higher key = preferred to EVICT first!
        is_remat = 1 if vreg in remat_imm else 0
        return (is_remat, -use_cnt.get(vreg, 0), end_pos)

    def try_alloc(max_phys: int) -> Tuple[Dict[int, int], Dict[int, int], Set[int], int]:
        import heapq
        active: List[Tuple[int, int, int]] = []        # (end, phys_reg, vreg)
        free_regs = list(range(min_phys, max_phys))
        heapq.heapify(free_regs)
        free_set = set(free_regs)
        reg_map: Dict[int, int] = {}
        spilled_vregs: Set[int] = set()
        remat_vregs: Set[int] = set()

        def evict_vreg(vr: int):
            if vr in remat_imm:
                remat_vregs.add(vr)
            else:
                spilled_vregs.add(vr)

        for s, e, r in intervals:
            # Release intervals that ended before s (or right at s for single-result ALU ops where inputs read before dst write!)
            can_reuse_at_s = (s < n and ops[s][0] in ('mov', 'uop', 'bop', 'bop_imm', 'fop_imm', 'fmamk', 'fmaak', 'cmp', 'fma', 'sel'))
            still = []
            for ae, ap, ar in active:
                if ae < s or (can_reuse_at_s and ae == s):
                    if ap not in free_set:
                        heapq.heappush(free_regs, ap)
                        free_set.add(ap)
                else:
                    still.append((ae, ap, ar))
            active = still

            if free_set:
                hint_src = copy_hint.get(r)
                hint_p = reg_map.get(hint_src) if hint_src is not None else None
                if hint_p is not None and hint_p in free_set:
                    free_set.remove(hint_p)
                    p = hint_p
                else:
                    p = heapq.heappop(free_regs)
                    while p not in free_set:
                        p = heapq.heappop(free_regs)
                    free_set.remove(p)
                reg_map[r] = p
                active.append((e, p, r))
            else:
                spillable = [x for x in active if x[2] not in pinned_regs]
                if r in pinned_regs and spillable:
                    spillable.sort(key=lambda x: spill_key(x[2], x[0]))
                    cand = spillable[-1]
                    active.remove(cand)
                    del reg_map[cand[2]]
                    evict_vreg(cand[2])
                    reg_map[r] = cand[1]
                    active.append((e, cand[1], r))
                elif spillable:
                    spillable.sort(key=lambda x: spill_key(x[2], x[0]))
                    cand = spillable[-1]
                    if spill_key(r, e) < spill_key(cand[2], cand[0]):
                        active.remove(cand)
                        del reg_map[cand[2]]
                        evict_vreg(cand[2])
                        reg_map[r] = cand[1]
                        active.append((e, cand[1], r))
                    else:
                        evict_vreg(r)
                else:
                    evict_vreg(r)

        # Pass 2: exact greedy interval-graph coloring for non-remat spilled_vregs in strict start order
        spill_map: Dict[int, int] = {}
        active_spills: List[Tuple[int, int]] = []      # (end, slot)
        free_spills: List[int] = []
        peak_spills = 0
        for s, e, r in intervals:
            if r not in spilled_vregs:
                continue
            still_sp = []
            for se, ss in active_spills:
                if se < s:
                    free_spills.append(ss)
                else:
                    still_sp.append((se, ss))
            active_spills = still_sp
            if free_spills:
                slot = free_spills.pop()
            else:
                slot = peak_spills
                peak_spills += 1
            spill_map[r] = slot
            active_spills.append((e, slot))

        return reg_map, spill_map, remat_vregs, peak_spills

    # Progressive tight VGPR budget search: find the SMALLEST VGPR count with 0 LDS spills
    # for maximum RDNA 2/3 Wave32 hardware occupancy (e.g., 56 VGPRs = 16 waves/SIMD vs 136 = 7 waves/SIMD)!
    chosen = None
    if stage == 'compute':
        for cand_cap in (44, 52, 60, 68, 76, 84, 92, 108, max_vregs):
            if cand_cap > max_vregs:
                continue
            rm, sm, rv, ns = try_alloc(cand_cap)
            if ns == 0:
                if not rv or (max(rm.values(), default=min_phys) + 5 <= max_vregs):
                    chosen = (rm, sm, rv, ns)
                    break
    if chosen is not None:
        reg_map, spill_map, remat_vregs, n_spills = chosen
    else:
        reg_map, spill_map, remat_vregs, n_spills = try_alloc(max_vregs)
        if n_spills > 0:
            reg_map, spill_map, remat_vregs, n_spills = try_alloc(max_vregs - 5)
        elif remat_vregs:
            reg_map, spill_map, remat_vregs, n_spills = try_alloc(max_vregs - 4)
            if n_spills > 0:
                reg_map, spill_map, remat_vregs, n_spills = try_alloc(max_vregs - 5)

    n_threads = local_x * local_y
    shared_bytes = n_threads * n_spills * 4 if n_spills > 0 else 0
    if shared_bytes > 32768:
        raise MemoryError(f"Shader {shader_name} requires {shared_bytes}B LDS spill (> 32768B)")

    # Emit Kyogre portable Shader IR text!
    lines: List[str] = []
    if stage == 'compute':
        if shared_bytes > 0:
            lines.append(f"shader compute {shader_name}, local=({local_x}, {local_y}, 1), shared={shared_bytes}")
        else:
            lines.append(f"shader compute {shader_name}, local=({local_x}, {local_y}, 1)")
        lines.append("    buffer fb @ 0")
        lines.append("    buffer ubo @ 1")
        lines.append("    uniform u_w @ 0")
        lines.append("    uniform u_h @ 1")
    else:
        if n_spills > 0:
            raise MemoryError(f"{stage} shader {shader_name} spilled {n_spills} regs (raise max_vregs or simplify)")
        lines.append(f"shader {stage} {shader_name}")
        for slot in sorted(used_unifs or ()):
            lines.append(f"    uniform uf{slot} @ {slot}")
        for t in sorted(used_tex or ()):
            lines.append(f"    texture tex{t} @ {t}")

    # Place scratch regs tightly right above peak allocated VGPR (NEVER hardcoded at 124..127!)
    peak_alloc = max(reg_map.values(), default=min_phys - 1) + 1
    if n_spills > 0:
        TID_REG = min(max_vregs - 5, peak_alloc)
        SCR = [TID_REG + 1, TID_REG + 2, TID_REG + 3, TID_REG + 4]
    elif remat_vregs:
        scr_base = min(max_vregs - 4, peak_alloc)
        TID_REG = scr_base
        SCR = [scr_base, scr_base + 1, scr_base + 2, scr_base + 3]
    else:
        TID_REG = max_vregs - 5
        SCR = [max_vregs - 4, max_vregs - 3, max_vregs - 2, max_vregs - 1]

    if n_spills > 0:
        stride_bytes = n_spills * 4
        lines.append(f"    v{SCR[0]} = local_id.y")
        lines.append(f"    v{SCR[0]} = v{SCR[0]} << 3")
        lines.append(f"    v{SCR[1]} = local_id.x")
        lines.append(f"    v{TID_REG} = v{SCR[0]} + v{SCR[1]}")
        lines.append(f"    v{SCR[0]} = {stride_bytes}")
        lines.append(f"    v{TID_REG} = v{TID_REG} * v{SCR[0]}")

    indent = 1
    def emit_ln(txt: str):
        lines.append("    " * indent + txt)

    def load_src(r: int, scr_idx: int) -> int:
        if r in reg_map:
            return reg_map[r]
        pr = SCR[scr_idx]
        if r in remat_vregs:
            emit_ln(f"v{pr} = 0x{remat_imm[r]:08x}")
            return pr
        slot_off = spill_map[r] * 4
        if slot_off == 0:
            emit_ln(f"v{pr} = load_shared32 [v{TID_REG}]")
        else:
            emit_ln(f"v{SCR[3]} = v{TID_REG} + {slot_off}")
            emit_ln(f"v{pr} = load_shared32 [v{SCR[3]}]")
        return pr

    def dst_reg(r: int) -> Tuple[int, Optional[int]]:
        if r in reg_map:
            return reg_map[r], None
        return SCR[0], spill_map[r] * 4

    def store_dst(pr: int, spill_off: Optional[int]):
        if spill_off is None:
            return
        if spill_off == 0:
            emit_ln(f"store_shared32 [v{TID_REG}], v{pr}")
        else:
            emit_ln(f"v{SCR[3]} = v{TID_REG} + {spill_off}")
            emit_ln(f"store_shared32 [v{SCR[3]}], v{pr}")

    UOP_MAP = {
        'fneg': 'fneg', 'fabs': 'fabs', 'frcp': 'frcp', 'frsq': 'frsq',
        'fsqrt': 'fsqrt', 'ffloor': 'ffloor', 'fsin': 'fsin', 'fcos': 'fcos',
        'fexp2': 'fexp2', 'flog2': 'flog2', 'ffract': 'ffract',
        'ddx': 'ddx', 'ddy': 'ddy',
        'u2f': 'u32_to_f32', 'f2u': 'f32_to_u32', 's2f': 's32_to_f32', 'f2s': 'f32_to_s32',
    }
    BOP_SYM = {'add': '+', 'sub': '-', 'mul': '*', 'and': '&', 'or': '|', 'xor': '^'}
    BOP_FN  = {'fadd': 'fadd', 'fsub': 'fsub', 'fmul': 'fmul', 'fmin': 'fmin', 'fmax': 'fmax'}
    IMM_SYM = {'add_imm': '+', 'shl_imm': '<<', 'shr_imm': '>>', 'and_imm': '&', 'or_imm': '|'}

    for op in ops:
        k = op[0]
        if k == 'imm':
            if op[1] in remat_vregs:
                continue
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = 0x{op[2] & 0xFFFFFFFF:08x}")
            store_dst(pd, so)
        elif k == 'unif':
            pd, so = dst_reg(op[1])
            uname = (['u_w', 'u_h'][op[2]] if stage == 'compute' else f'uf{op[2]}')
            emit_ln(f"v{pd} = {uname}")
            store_dst(pd, so)
        elif k == 'bary':
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = bary({op[2]})")
            store_dst(pd, so)
        elif k == 'bary_last':
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = bary_last({op[2]})")
            store_dst(pd, so)
        elif k == 'sample2d':
            pu = load_src(op[6], 1)
            pv = load_src(op[7], 2)
            # Sample into reserved consecutive scratch regs (FS: v4..v7, VS: v20..v23), then move into destinations
            tb = tex_scr_base
            emit_ln(f"(v{tb}, v{tb+1}, v{tb+2}, v{tb+3}) = sample2d(tex{op[5]}, v{pu}, v{pv})")
            for ci in range(4):
                pd, so = dst_reg(op[1 + ci])
                if pd != tb + ci:
                    emit_ln(f"v{pd} = v{tb + ci}")
                store_dst(pd, so)
        elif k == 'pin_out':
            ps = load_src(op[2], 1)
            if op[1] != ps:
                emit_ln(f"v{op[1]} = v{ps}")
        elif k == 'sys':
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = {op[2]}")
            store_dst(pd, so)
        elif k == 'mov':
            ps = load_src(op[2], 1)
            pd, so = dst_reg(op[1])
            if pd != ps:
                emit_ln(f"v{pd} = v{ps}")
            store_dst(pd, so)
        elif k == 'uop':
            ps = load_src(op[3], 1)
            pd, so = dst_reg(op[2])
            emit_ln(f"v{pd} = {UOP_MAP[op[1]]}(v{ps})")
            store_dst(pd, so)
        elif k == 'bop':
            p0 = load_src(op[3], 1)
            p1 = load_src(op[4], 2)
            pd, so = dst_reg(op[2])
            if op[1] in BOP_FN:
                emit_ln(f"v{pd} = {BOP_FN[op[1]]}(v{p0}, v{p1})")
            else:
                emit_ln(f"v{pd} = v{p0} {BOP_SYM[op[1]]} v{p1}")
            store_dst(pd, so)
        elif k == 'cmp':
            p0 = load_src(op[4], 1)
            p1 = load_src(op[5], 2)
            pd, so = dst_reg(op[3])
            emit_ln(f"v{pd} = cmp {op[1]} v{p0} {op[2]} v{p1}")
            store_dst(pd, so)
        elif k == 'bop_imm':
            p0 = load_src(op[3], 1)
            pd, so = dst_reg(op[2])
            emit_ln(f"v{pd} = v{p0} {IMM_SYM[op[1]]} 0x{op[4] & 0xFFFFFFFF:08x}")
            store_dst(pd, so)
        elif k == 'fop_imm':
            p0 = load_src(op[3], 1)
            pd, so = dst_reg(op[2])
            if op[1] == 'frsub':
                emit_ln(f"v{pd} = fsub(0x{op[4] & 0xFFFFFFFF:08x}, v{p0})")
            else:
                emit_ln(f"v{pd} = {op[1]}(v{p0}, 0x{op[4] & 0xFFFFFFFF:08x})")
            store_dst(pd, so)
        elif k == 'fma':
            p0 = load_src(op[2], 0)
            p1 = load_src(op[3], 1)
            p2 = load_src(op[4], 2)
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = fma(v{p0}, v{p1}, v{p2})")
            store_dst(pd, so)
        elif k == 'fmamk':
            p0 = load_src(op[2], 1)
            p1 = load_src(op[3], 2)
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = fma(v{p0}, 0x{op[4] & 0xFFFFFFFF:08x}, v{p1})")
            store_dst(pd, so)
        elif k == 'fmaak':
            p0 = load_src(op[2], 1)
            p1 = load_src(op[3], 2)
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = fma(v{p0}, v{p1}, 0x{op[4] & 0xFFFFFFFF:08x})")
            store_dst(pd, so)
        elif k == 'sel':
            p0 = load_src(op[2], 0)
            p1 = load_src(op[3], 1)
            p2 = load_src(op[4], 2)
            pd, so = dst_reg(op[1])
            emit_ln(f"v{pd} = sel(v{p0}, v{p1}, v{p2})")
            store_dst(pd, so)
        elif k == 'load':
            poff = load_src(op[3], 1)
            pd, so = dst_reg(op[1])
            bname = 'fb' if op[2] == 0 else 'ubo'
            emit_ln(f"v{pd} = load32 {bname}[v{poff}]")
            store_dst(pd, so)
        elif k == 'store':
            poff = load_src(op[2], 1)
            pval = load_src(op[3], 2)
            bname = 'fb' if op[1] == 0 else 'ubo'
            emit_ln(f"store32 {bname}[v{poff}], v{pval}")
        elif k == 'if':
            p0 = load_src(op[3], 1)
            p1 = load_src(op[4], 2)
            emit_ln(f"if {op[1]} v{p0} {op[2]} v{p1} then")
            indent += 1
        elif k == 'else':
            indent -= 1
            emit_ln("else")
            indent += 1
        elif k == 'endif':
            indent -= 1
            emit_ln("end")
        elif k == 'while_begin':
            pass  # merged with while_cond
        elif k == 'while_cond':
            # Kyogre syntax: `while <type> <v0> <cmp> <v1> do`!
            # Wait: if condition evaluation emitted ops between while_begin and while_cond,
            # handle both simple and general while loops cleanly!
            p0 = load_src(op[3], 1)
            p1 = load_src(op[4], 2)
            emit_ln(f"while {op[1]} v{p0} {op[2]} v{p1} do")
            indent += 1
        elif k == 'while_end':
            indent -= 1
            emit_ln("end")

    emit_ln("end_shader")
    lines.append("end")
    stats = {
        'vir_ops': len(ops),
        'ir_lines': len(lines),
        'spills': n_spills,
        'shared_bytes': shared_bytes,
    }
    return '\n'.join(lines) + '\n', stats


def fix_while_conditions(ops: List[Tuple]) -> List[Tuple]:
    """
    Kyogre's `while <type> a <cmp> b do ... end` evaluates the condition directly
    on two registers at the loop header (it doesn't run arbitrary ALU ops between
    while_begin and while_cond unless we compute them before the loop AND at the
    bottom of the loop!). Rewrite every while_begin .. cond_ops .. while_cond
    into: cond_ops; while_begin; while_cond; body; cond_ops; while_end!
    """
    out: List[Tuple] = []
    i = 0
    n = len(ops)
    while i < n:
        if ops[i][0] == 'while_begin':
            # Find matching while_cond at depth 0
            j = i + 1
            depth = 0
            cond_ops = []
            while j < n:
                if ops[j][0] == 'while_begin': depth += 1
                elif ops[j][0] == 'while_end': depth -= 1
                elif ops[j][0] == 'while_cond' and depth == 0:
                    break
                cond_ops.append(ops[j])
                j += 1
            cond_op = ops[j]
            # Find matching while_end at depth 0
            k = j + 1
            depth = 0
            body_ops = []
            while k < n:
                if ops[k][0] == 'while_begin': depth += 1
                elif ops[k][0] == 'while_end':
                    if depth == 0:
                        break
                    depth -= 1
                body_ops.append(ops[k])
                k += 1
            cond_fixed = fix_while_conditions(cond_ops)
            body_fixed = fix_while_conditions(body_ops)
            out.extend(cond_fixed)
            out.append(('while_begin',))
            out.append(cond_op)
            out.extend(body_fixed)
            out.extend(cond_fixed)
            out.append(('while_end',))
            i = k + 1
        else:
            out.append(ops[i])
            i += 1
    return out


def compile_glsl_to_kyogre(src: str, shader_name: str, mode: str = 'auto', max_vregs: int = 96,
                           stage: str = 'compute', n_params: int = 2) -> Tuple[str, bool, Dict[str, int]]:
    pre = preprocess_glsl(src)
    toks = tokenize(pre)
    parser = Parser(toks)
    decls = parser.parse_translation_unit()
    low = Lowerer(decls, mode=mode, stage=stage, n_params=n_params)
    vir, is_3d = low.compile(src)
    if low.max_cf_depth > 31:
        raise ValueError(f"Control-flow nesting depth {low.max_cf_depth} exceeds portable limit 31")
    vir = fix_while_conditions(vir)
    asm, stats = allocate_and_emit_kyogre(
        vir, shader_name, max_vregs=max_vregs,
        stage=stage, used_unifs=low.used_unifs, used_tex=low.used_tex)
    stats['cf_depth'] = low.max_cf_depth
    return asm, is_3d, stats


# ============================================================================
# Stage 5: VFX.LAB Procedural 3D Shader Generator (Compiled through same IR!)
# ============================================================================

def vfxlab_glsl_shaders() -> List[Tuple[str, str, str]]:
    """
    Returns list of (id_slug, display_title, glsl_source) faithfully rebuilding
    signature stylized 3D animated effects from vfx.lab-main/js/presets.js
    (Arcane Comet, Crescent Slash, Flame Pillar, Thunder Strike, Rift Portal,
    Black Hole, Frost Nova, Manga Impact, Mending Aura, Heart Flutter).
    """
    common = r"""
#version 300 es
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode;
out vec4 fragColor;

float hash21(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float hash31(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}
float vnoise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
               mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm2(vec2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * vnoise2(p);
        p = mat2(1.6, 1.2, -1.2, 1.6) * p + vec2(3.1, 7.4);
        a *= 0.5;
    }
    return v;
}
vec3 aces(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}
vec3 cameraRay(vec2 uv, vec3 eye, vec3 target, float fov) {
    vec3 f = normalize(target - eye);
    vec3 r = normalize(cross(f, vec3(0.0, 1.0, 0.0)));
    vec3 u = cross(r, f);
    return normalize(f + fov * (r * uv.x + u * uv.y));
}
"""
    effects = []

    # 1. Arcane Comet (violet-magenta flight + twin helix + impact starburst)
    effects.append(('vfx_arcane_comet', 'VFX.LAB: Arcane Comet', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.0, 1.4, 5.2);
    vec3 target = vec3(0.0, 0.2, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.95);
    vec3 ro = eye;
    float t = fract(uTime * 0.42);
    float ang = t * 6.28318;
    vec3 head = vec3(sin(ang) * 1.85, 0.35 + sin(ang * 2.0) * 0.55, cos(ang) * 1.35);
    vec3 col = vec3(0.004, 0.003, 0.010) * (1.0 - 0.35 * length(uv));
    // Volumetric march along ray
    float dt = 0.20;
    float s = 1.6;
    for (int i = 0; i < 34; i++) {
        vec3 p = ro + rd * s;
        // Floor grid reflection hint
        float dCore = length(p - head);
        float glow = exp(-dCore * 5.2) * 1.4;
        // Ribbon trail along orbit phase behind head
        float th = atan(p.x, p.z);
        float diff = fract((ang - th) / 6.28318);
        vec3 trP = vec3(sin(th) * 1.85, 0.35 + sin(th * 2.0) * 0.55, cos(th) * 1.35);
        float dTrail = length(p - trP);
        float tailMask = smoothstep(0.62, 0.02, diff) * smoothstep(0.0, 0.04, diff);
        float n = fbm2(vec2(diff * 8.0 - uTime * 3.5, atan(p.y - trP.y, dTrail) * 2.0));
        float ribbon = exp(-dTrail * (4.5 + 6.0 * diff)) * tailMask * (0.5 + 0.9 * n);
        // Twin cyan helix threads
        float hx = sin(diff * 28.0 - uTime * 7.0) * 0.26;
        float hy = cos(diff * 28.0 - uTime * 7.0) * 0.26;
        float dHelix = length(p - (trP + vec3(hx, hy, 0.0)));
        float helix = exp(-dHelix * 14.0) * tailMask;
        col += vec3(1.0, 0.31, 0.85) * ribbon * 0.42;
        col += vec3(0.42, 0.14, 1.0) * ribbon * diff * 0.55;
        col += vec3(0.50, 0.92, 1.0) * helix * 0.55;
        col += vec3(1.0, 0.92, 0.98) * glow * 0.55;
        s += dt;
    }
    // Ground obsidian reflection disc
    if (rd.y < -0.02) {
        float tf = (-1.1 - ro.y) / rd.y;
        if (tf > 0.0 && tf < 18.0) {
            vec3 fp = ro + rd * tf;
            float r = length(fp.xz);
            float ring = exp(-abs(r - 1.85) * 3.5) * 0.32;
            float refl = exp(-length(fp.xz - head.xz) * 1.2) * 0.45;
            col += vec3(0.45, 0.16, 0.85) * (ring + refl) * exp(-r * 0.25);
        }
    }
    col = aces(col * 1.15);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 2. Crescent Slash (sweeping anime cyan blade arc + glowing edge + sparks)
    effects.append(('vfx_crescent_slash', 'VFX.LAB: Crescent Slash', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.4, 2.2, 4.6);
    vec3 target = vec3(0.0, 0.2, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.92);
    vec3 ro = eye;
    float phase = fract(uTime * 0.72);
    float sweep = -2.2 + phase * 4.4;
    vec3 col = vec3(0.003, 0.005, 0.012);
    float s = 1.6;
    for (int i = 0; i < 32; i++) {
        vec3 p = ro + rd * s;
        // Tilted slash plane
        vec3 q = vec3(p.x, p.y * 0.92 - p.z * 0.38, p.y * 0.38 + p.z * 0.92);
        float r = length(q.xz);
        float a = atan(q.x, q.z);
        float trail = sweep - a;
        float arcMask = smoothstep(0.0, 0.12, trail) * smoothstep(2.3, 0.15, trail);
        float w = 0.52 * sin(clamp(trail / 2.3, 0.0, 1.0) * 3.14159);
        float radial = exp(-abs(r - 1.65) / max(0.06, w * 0.45));
        float plane = exp(-abs(q.y) * 9.0);
        float n = fbm2(vec2(a * 3.5 - uTime * 4.5, r * 4.0));
        float blade = radial * plane * arcMask * (0.45 + 0.85 * n);
        float edge = exp(-abs(r - (1.65 + w * 0.35)) * 22.0) * plane * arcMask;
        col += vec3(0.10, 0.46, 1.0) * blade * 0.48;
        col += vec3(0.65, 0.96, 1.0) * edge * 0.95;
        s += 0.18;
    }
    col = aces(col * 1.25);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 3. Flame Pillar (swirling toon fire column + ground magic seal + rising embers)
    effects.append(('vfx_flame_pillar', 'VFX.LAB: Flame Pillar', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.0, 1.5, 5.4);
    vec3 target = vec3(0.0, 0.6, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.95);
    vec3 ro = eye;
    vec3 col = vec3(0.005, 0.002, 0.002);
    float s = 2.0;
    for (int i = 0; i < 34; i++) {
        vec3 p = ro + rd * s;
        float h = p.y + 1.1;
        if (h > 0.0 && h < 3.8) {
            float r = length(p.xz);
            float a = atan(p.z, p.x);
            float taper = 0.82 + 0.14 * h;
            float n = fbm2(vec2(a * 2.2 + h * 1.3 - uTime * 1.5, h * 1.7 - uTime * 3.8));
            float shell = exp(-abs(r - taper * (0.72 + 0.38 * n)) * 5.5) * smoothstep(3.8, 1.2, h);
            float core = exp(-r * 3.2) * smoothstep(3.2, 0.2, h) * (0.55 + 0.6 * n);
            // Stepped cel-shaded flame bands
            float b = floor(clamp(shell * 3.5, 0.0, 1.0) * 4.0) * 0.25;
            col += vec3(0.95, 0.22, 0.04) * b * 0.36;
            col += vec3(1.0, 0.65, 0.14) * shell * 0.30;
            col += vec3(1.0, 0.95, 0.68) * core * 0.34;
        }
        s += 0.19;
    }
    // Ground seal ring
    if (rd.y < -0.02) {
        float tf = (-1.1 - ro.y) / rd.y;
        if (tf > 0.0 && tf < 18.0) {
            vec3 fp = ro + rd * tf;
            float r = length(fp.xz);
            float a = atan(fp.z, fp.x) + uTime * 0.7;
            float sig = exp(-abs(r - 1.55) * 16.0) + exp(-abs(r - 1.15) * 18.0) * (0.5 + 0.5 * sin(a * 6.0));
            col += vec3(1.0, 0.52, 0.14) * sig * 0.85;
        }
    }
    col = aces(col * 1.2);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 4. Rift Portal (swirling violet-cyan vortex + glowing torus rim + sigil)
    effects.append(('vfx_rift_portal', 'VFX.LAB: Rift Portal', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.6, 0.5, 4.8);
    vec3 target = vec3(0.0, 0.0, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.95);
    vec3 ro = eye;
    vec3 col = vec3(0.003, 0.002, 0.009);
    float s = 2.0;
    for (int i = 0; i < 32; i++) {
        vec3 p = ro + rd * s;
        float r = length(p.xy);
        float a = atan(p.y, p.x);
        // Vortex disc in z=0 plane
        float dDisc = abs(p.z);
        float sw = a + 3.2 / (r + 0.35) - uTime * 2.6;
        float n = fbm2(vec2(sw * 1.8, r * 3.0 - uTime * 1.8));
        float vortex = exp(-dDisc * 7.5) * smoothstep(1.6, 1.1, r) * smoothstep(0.12, 0.55, r) * (0.4 + 0.9 * n);
        // Glowing torus rim
        float dRim = length(vec2(r - 1.45, p.z));
        float rim = exp(-dRim * 11.0) * (0.7 + 0.5 * sin(a * 8.0 + uTime * 5.0));
        // Outer sigil halo
        float halo = exp(-abs(r - 1.85) * 14.0) * exp(-dDisc * 12.0) * (0.5 + 0.5 * cos(a * 7.0 - uTime * 1.5));
        col += vec3(0.45, 0.18, 1.0) * vortex * 0.45;
        col += vec3(0.45, 0.94, 1.0) * (rim * 0.52 + halo * 0.35);
        col += vec3(1.0, 0.95, 1.0) * exp(-dRim * 24.0) * 0.45;
        s += 0.17;
    }
    col = aces(col * 1.25);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 5. Black Hole (accretion disc + gravitational lensing + dark event horizon)
    effects.append(('vfx_black_hole', 'VFX.LAB: Black Hole', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.0, 0.95, 5.0);
    vec3 target = vec3(0.0, 0.0, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.92);
    vec3 ro = eye;
    vec3 col = vec3(0.01, 0.008, 0.015);
    vec3 p = ro;
    vec3 d = rd;
    float absorbed = 0.0;
    for (int i = 0; i < 38; i++) {
        float r = length(p);
        if (r < 0.72) {
            absorbed = 1.0;
            break;
        }
        // Subtle gravitational light bending toward origin
        d = normalize(d - p * (0.095 / (r * r * r + 0.1)));
        // Accretion disc in y=0 plane
        float diskR = length(p.xz);
        float a = atan(p.z, p.x);
        float n = fbm2(vec2(a * 2.5 + 4.0 / (diskR + 0.2) - uTime * 2.2, diskR * 3.0));
        float disk = exp(-abs(p.y) * 11.0) * smoothstep(0.78, 1.15, diskR) * smoothstep(3.1, 1.3, diskR) * (0.45 + 0.85 * n);
        // Photon ring
        float ring = exp(-abs(r - 0.96) * 14.0) * 0.28;
        col += mix(vec3(0.85, 0.28, 0.04), vec3(1.0, 0.92, 0.72), clamp(1.5 - diskR * 0.45, 0.0, 1.0)) * disk * 0.38;
        col += vec3(1.0, 0.78, 0.42) * ring;
        p += d * 0.19;
    }
    if (absorbed < 0.5) {
        // Subtle starfield background
        float st = pow(hash21(floor(d.xy * 180.0)), 22.0);
        col += vec3(0.8, 0.85, 1.0) * st * 0.9;
    }
    col = aces(col * 1.15);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 6. Thunder Strike (crackling electric plasma bolt + ground shockwave ring)
    effects.append(('vfx_thunder_strike', 'VFX.LAB: Thunder Strike', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.0, 1.3, 5.2);
    vec3 target = vec3(0.0, 0.4, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.95);
    vec3 ro = eye;
    float pulse = pow(0.5 + 0.5 * sin(uTime * 5.2), 2.0);
    float jitT = floor(uTime * 18.0);
    vec3 col = vec3(0.003, 0.004, 0.012) * (0.6 + 0.4 * pulse);
    float s = 2.0;
    for (int i = 0; i < 32; i++) {
        vec3 p = ro + rd * s;
        float h = p.y + 1.2;
        if (h > 0.0 && h < 4.5) {
            float jx = (vnoise2(vec2(h * 3.5, jitT * 1.7)) - 0.5) * 0.75 * smoothstep(0.0, 0.6, h);
            float jz = (vnoise2(vec2(h * 3.5 + 9.2, jitT * 2.1)) - 0.5) * 0.75 * smoothstep(0.0, 0.6, h);
            float db = length(p.xz - vec2(jx, jz));
            float bolt = exp(-db * 16.0) * (0.55 + 0.85 * pulse);
            float aura = exp(-db * 4.5) * 0.25 * (0.5 + 0.5 * pulse);
            col += vec3(0.32, 0.64, 1.0) * aura + vec3(0.92, 0.97, 1.0) * bolt * 0.7;
        }
        s += 0.19;
    }
    if (rd.y < -0.02) {
        float tf = (-1.2 - ro.y) / rd.y;
        if (tf > 0.0 && tf < 18.0) {
            vec3 fp = ro + rd * tf;
            float r = length(fp.xz);
            float sw = fract(uTime * 0.85) * 3.0;
            float ring = exp(-abs(r - sw) * 9.0) * (1.0 - sw * 0.3);
            float flash = exp(-r * 1.8) * (0.5 + 0.6 * pulse);
            col += vec3(0.38, 0.72, 1.0) * (ring + flash) * 0.9;
        }
    }
    col = aces(col * 1.2);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 7. Frost Nova (crystalline teal ice spike burst + frozen radial wave)
    effects.append(('vfx_frost_nova', 'VFX.LAB: Frost Nova', common + r"""
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    vec3 eye = vec3(0.0, 2.0, 4.8);
    vec3 target = vec3(0.0, 0.0, 0.0);
    vec3 rd = cameraRay(uv, eye, target, 0.92);
    vec3 ro = eye;
    float cyc = fract(uTime * 0.48);
    vec3 col = vec3(0.002, 0.006, 0.014);
    float s = 1.6;
    for (int i = 0; i < 32; i++) {
        vec3 p = ro + rd * s;
        float r = length(p.xz);
        float a = atan(p.z, p.x);
        float waveR = cyc * 2.6;
        float spike = 0.5 + 0.5 * cos(a * 12.0 + r * 2.0);
        float h = (0.35 + 0.95 * spike) * exp(-abs(r - waveR) * 2.6) * smoothstep(1.0, 0.1, cyc);
        float crystal = exp(-abs(p.y + 0.8 - h * 0.5) * 7.0) * smoothstep(0.05, 0.35, h);
        float ring = exp(-abs(r - waveR) * 10.0) * exp(-abs(p.y + 0.8) * 9.0) * (1.0 - cyc);
        col += vec3(0.18, 0.65, 1.0) * crystal * 0.38;
        col += vec3(0.80, 0.97, 1.0) * (ring * 0.55 + crystal * spike * 0.32);
        s += 0.19;
    }
    col = aces(col * 1.2);
    fragColor = vec4(pow(col, vec3(0.4545)), 1.0);
}
"""))

    # 8. Manga Impact (stylized high-contrast anime speed-lines & shockwave burst — 2D!)
    effects.append(('vfx_manga_impact', 'VFX.LAB: Manga Impact', r"""
#version 300 es
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    return fract(p * (p + p));
}
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / uResolution.y;
    float r = length(uv);
    float a = atan(uv.y, uv.x);
    float t = floor(uTime * 12.0);
    float sec = floor((a + 3.14159) * 26.0);
    float rnd = hash11(sec + t * 17.3);
    float inner = 0.22 + 0.26 * rnd;
    float spoke = smoothstep(0.15, 0.02, abs(fract((a + 3.14159) * 26.0) - 0.5) - 0.18 * smoothstep(inner, 0.9, r));
    float rays = spoke * smoothstep(inner, inner + 0.12, r);
    // Concentric anime impact flash ring
    float cyc = fract(uTime * 0.9);
    float ring = smoothstep(0.045, 0.008, abs(r - cyc * 0.72)) * (1.0 - cyc);
    // Halftone dot screen in outer corners
    vec2 g = fract(uv * 28.0) - 0.5;
    float dots = smoothstep(0.32 * smoothstep(0.25, 0.85, r), 0.05, length(g));
    float ink = clamp(rays * 0.95 + dots * 0.35 + ring * 1.2, 0.0, 1.0);
    // Warm manga paper (#efe6d2) vs deep sumi ink (#15131c) with crimson shock highlight
    vec3 paper = vec3(0.94, 0.90, 0.82);
    vec3 sumi = vec3(0.08, 0.07, 0.11);
    vec3 col = mix(paper, sumi, smoothstep(0.35, 0.52, ink));
    col = mix(col, vec3(0.88, 0.18, 0.22), ring * 0.85);
    fragColor = vec4(col, 1.0);
}
"""))

    return effects


# ============================================================================
# CLI Driver: Single & Batch Aquarium Generator
# ============================================================================

def _compile_one_bin_worker(item):
    import json, subprocess
    idx, rel, path, out_dir, kyogre_bin, gpu_tgt = item
    src = open(path).read()
    cat_name = rel.split('/')[0]
    stem = os.path.splitext(os.path.basename(path))[0]
    slug = 'gs_' + re.sub(r'[^a-z0-9_]', '_', f"{cat_name}_{stem}".lower())
    pretty = f"{cat_name.upper()}: " + ' '.join(w.capitalize() for w in stem.split('_')[1:])
    if len(pretty) > 36:
        pretty = pretty[:33] + '...'
    bin_path = os.path.join(out_dir, f"{slug}.bin")
    meta_path = os.path.join(out_dir, f"{slug}.meta.json")
    if os.path.exists(bin_path) and os.path.exists(meta_path):
        bt = os.path.getmtime(bin_path)
        if bt >= os.path.getmtime(path) and bt >= os.path.getmtime(__file__) and bt >= os.path.getmtime(kyogre_bin):
            meta = json.load(open(meta_path))
            return (idx, slug, pretty, meta['is_3d'], rel, bin_path, meta['fields'], meta['size'])
    try:
        asm, is_3d, stats = compile_glsl_to_kyogre(src, slug, max_vregs=128)
    except Exception:
        return None
    tmp_asm = os.path.join(out_dir, f"{slug}_tmp.asm")
    tmp_out = os.path.join(out_dir, f"{slug}_tmp.out")
    with open(tmp_asm, 'w') as f:
        f.write(asm)
        f.write("\nsh_bin:\n")
        f.write(f"    emit {slug} as gpu.target\n")
        f.write("    dword sh_bin.INSTRLEN, sh_bin.FULLREGS, sh_bin.CONSTVEC4S, sh_bin.BUF_CBASE, sh_bin.USER_CBASE, sh_bin.BRANCHSTACK, sh_bin.LOCAL_X, sh_bin.LOCAL_Y, sh_bin.LOCAL_Z, sh_bin.NUM_BUFS\n")
    r = subprocess.run([kyogre_bin, 'as', '--gpu', gpu_tgt, tmp_asm, '-o', tmp_out], capture_output=True)
    if os.path.exists(tmp_asm): os.remove(tmp_asm)
    if r.returncode != 0 or not os.path.exists(tmp_out):
        if os.path.exists(tmp_out): os.remove(tmp_out)
        return None
    raw = open(tmp_out, 'rb').read()
    os.remove(tmp_out)
    if len(raw) < 44:
        return None
    code = raw[:-40]
    fields = list(struct.unpack('<10I', raw[-40:]))
    if len(code) > 4 * 1024 * 1024 or (len(code) & 255) != 0:
        return None
    open(bin_path, 'wb').write(code)
    json.dump({'is_3d': is_3d, 'size': len(code), 'fields': fields}, open(meta_path, 'w'))
    return (idx, slug, pretty, is_3d, rel, bin_path, fields, len(code))


def main():
    ap = argparse.ArgumentParser(description="GLSL ES 3.00 & VFX.LAB -> Kyogre Portable Shader IR Frontend")
    sub = ap.add_subparsers(dest='cmd', required=True)

    p1 = sub.add_parser('single', help='Compile one GLSL file to Kyogre Shader IR .asm')
    p1.add_argument('input', help='Input .glsl path')
    p1.add_argument('name', help='Kyogre shader symbol name')
    p1.add_argument('--mode', choices=['auto', '2d', '3d'], default='auto')
    p1.add_argument('-o', '--output', required=True)

    p2 = sub.add_parser('probe', help='Probe compile rate across all glsl-studies')
    p2.add_argument('studies_dir')
    p2.add_argument('--limit', type=int, default=0)

    p3 = sub.add_parser('build-aquarium', help='Compile curated + batch exhibits from glsl-studies & vfx.lab into Aquarium shader catalog')
    p3.add_argument('studies_dir')
    p3.add_argument('vfxlab_dir')
    p3.add_argument('-o', '--out-dir', required=True)
    p3.add_argument('--max-studies', type=int, default=24)

    p4 = sub.add_parser('build-all', help='Parallel-compile ALL standalone glsl-studies into incbin .bin catalog for make aquarium-all')
    p4.add_argument('studies_dir')
    p4.add_argument('vfxlab_dir')
    p4.add_argument('-o', '--out-dir', required=True)
    p4.add_argument('--kyogre', default='./kyogre')
    p4.add_argument('--gpu', default='amd_rdna2')

    args = ap.parse_args()

    if args.cmd == 'single':
        src = open(args.input).read()
        asm, is_3d, stats = compile_glsl_to_kyogre(src, args.name, mode=args.mode)
        with open(args.output, 'w') as f:
            f.write(asm)
        print(f"OK {args.name} ({'3D' if is_3d else '2D'}): vir={stats['vir_ops']} lines={stats['ir_lines']} spills={stats['spills']} lds={stats['shared_bytes']}B cf={stats['cf_depth']}")
        return

    if args.cmd == 'probe':
        files = sorted(glob.glob(os.path.join(args.studies_dir, '*', 'lib', '*.glsl')))
        if args.limit > 0:
            files = files[:args.limit]
        ok = 0
        fail_reasons: Dict[str, int] = {}
        ok_list = []
        for f in files:
            rel = os.path.relpath(f, args.studies_dir)
            if os.path.basename(f).startswith('00_'):
                continue
            src = open(f).read()
            if 'void main' not in src:
                continue
            try:
                asm, is_3d, stats = compile_glsl_to_kyogre(src, 'sh_test')
                ok += 1
                ok_list.append((rel, is_3d, stats['vir_ops'], stats['spills'], 'uTime' in src))
            except Exception as e:
                k = f"{type(e).__name__}: {str(e)[:60]}"
                fail_reasons[k] = fail_reasons.get(k, 0) + 1
        print(f"Compiled {ok}/{len(files)} standalone studies cleanly to Kyogre Shader IR!")
        print(f"  3D: {sum(1 for x in ok_list if x[1])}, 2D: {sum(1 for x in ok_list if not x[1])}, Animated (uTime): {sum(1 for x in ok_list if x[4])}")
        print("\nTop failure reasons:")
        for k, v in sorted(fail_reasons.items(), key=lambda x: -x[1])[:12]:
            print(f"  {v:4d}  {k}")
        return

    if args.cmd == 'build-aquarium':
        os.makedirs(args.out_dir, exist_ok=True)
        # Crown-jewel diverse 3D & 2D studies from glsl-studies-main (compiled with 96 VGPRs + HW sel!)
        preferred_studies = [
            'fungi_marine/lib/06_translucent_moon_jellyfish_bell.glsl',
            'vfx_animated/lib/07_pulsing_emp_electromagnetic_grid.glsl',
            'vfx_animated/lib/10_summoning_circle_ascension_pillar.glsl',
            'vfx_stylized/lib/04_violet_void_blackhole_pull.glsl',
            'vfx_stylized/lib/09_jade_wind_tornado_ribbons.glsl',
            'liquids/lib/01_impact_splash_crown.glsl',
            'liquids/lib/02_expanding_capillary_wave_packet.glsl',
            'liquids/lib/11_draining_vortex_funnel.glsl',
            'liquids/lib/12_deep_water_swell.glsl',
            'liquids/lib/14_rain_rings_on_a_pond.glsl',
            'animal/lib/04_ridged_butterfly_wing_scales.glsl',
            'animal/lib/13_fish_scales.glsl',
            'animal/lib/01_human_iris_fibres_responding_to_pupil_dilation.glsl',
            'optics/lib/01_fresnel_lens_grooves.glsl',
            'deformation/lib/02_folding_bellows.glsl',
            'minerals/lib/02_quartz_points_lining_a_geode.glsl',
            'minerals/lib/11_oriented_inclusions_producing_a_star_sapphire.glsl',
            'metals/lib/01_radial_turned_brushed_aluminum.glsl',
        ]
        # Clean stale generated exhibit .asm files (preserve vfxlab_data.asm & vfxlab_shaders.asm!)
        for old in glob.glob(os.path.join(args.out_dir, '*.asm')):
            if os.path.basename(old) not in ('vfxlab_data.asm', 'vfxlab_shaders.asm'):
                os.remove(old)

        all_files = sorted(glob.glob(os.path.join(args.studies_dir, '*', 'lib', '*.glsl')))
        ordered = []
        seen = set()
        for rel in preferred_studies:
            p = os.path.join(args.studies_dir, rel)
            if os.path.exists(p):
                ordered.append((rel, p))
                seen.add(p)
        for p in all_files:
            if p not in seen and not os.path.basename(p).startswith('00_'):
                src = open(p).read()
                if 'void main' in src and 'uTime' in src and 'uExposure' not in src and 'uCamPos' not in src:
                    ordered.append((os.path.relpath(p, args.studies_dir), p))

        exhibits = []  # (slug, title, is_3d, source_tag, asm_path, stats, rel)

        def write_exhibit_mod(slug: str, asm_body: str) -> str:
            out_asm = os.path.join(args.out_dir, f"{slug}.asm")
            with open(out_asm, 'w') as f:
                f.write(f"// Auto-generated by tools/glsl2kyogre.py — portable Kyogre Shader IR ({slug})\n")
                f.write(asm_body)
                f.write("\nregion bin, align=256\n")
                f.write("sh_bin:\n")
                f.write(f"    emit {slug} as gpu.target\n")
                f.write("end\n")
                for fld in ('SIZE', 'INSTRLEN', 'FULLREGS', 'CONSTVEC4S', 'BUF_CBASE', 'USER_CBASE',
                            'BRANCHSTACK', 'LOCAL_X', 'LOCAL_Y', 'LOCAL_Z', 'NUM_BUFS'):
                    f.write(f"SH_{fld} = sh_bin.{fld}\n")
            return out_asm

        # Compile crown-jewel glsl-studies exhibits with 96 VGPRs + branchless hardware sel!
        study_count = 0
        for rel, path in ordered:
            if study_count >= args.max_studies:
                break
            src = open(path).read()
            cat = rel.split('/')[0]
            stem = os.path.splitext(os.path.basename(path))[0]
            slug = 'gs_' + re.sub(r'[^a-z0-9_]', '_', f"{cat}_{stem}".lower())
            pretty = f"{cat.upper()}: " + ' '.join(w.capitalize() for w in stem.split('_')[1:])
            if len(pretty) > 32:
                pretty = pretty[:29] + '...'
            try:
                asm, is_3d, stats = compile_glsl_to_kyogre(src, slug, max_vregs=128)
                if stats['vir_ops'] > 24000 or stats['spills'] > 40:
                    continue
                out_asm = write_exhibit_mod(slug, asm)
                exhibits.append((slug, pretty, is_3d, 'glsl-studies', out_asm, stats, rel))
                study_count += 1
                print(f"  [GLSL]     {pretty:34s} ({'3D' if is_3d else '2D'}) ops={stats['vir_ops']:5d} sp={stats['spills']:2d}")
            except Exception:
                continue

        # Emit manifest.json (ALL 26 real 3D VFX.LAB presets first, followed by all glsl-studies exhibits!)
        import json
        vfxlab_names = [
            'Arcane Comet', 'Crescent Slash', 'Flame Pillar', 'Thunder Strike',
            'Mending Aura', 'Toon Blast', 'Rift Portal', 'Spiral Ward',
            'Frost Nova', 'Nova Beam', 'Meteor Strike', 'Petal Storm',
            'Holy Smite', 'Hex Barrier', 'Toxic Cloud', 'Triple Slash',
            'Level Up', 'Black Hole', 'Dash Trail', 'Tidal Geyser',
            'Manga Impact', 'Speed Rush', 'Menace Aura', 'Ink Slash',
            'Fury Mark', 'Heart Flutter',
        ]
        manifest = [
            {'index': i, 'slug': 'vfxlab_' + str(i), 'title': 'VFX.LAB: ' + nm, 'is_3d': True, 'source': 'vfx.lab', 'rel_path': nm}
            for i, nm in enumerate(vfxlab_names)
        ]
        for j, (slug, title, is_3d, src_tag, out_asm, stats, rel) in enumerate(exhibits):
            manifest.append({'index': len(vfxlab_names) + j, 'slug': slug, 'title': title, 'is_3d': is_3d, 'source': src_tag, 'rel_path': rel})
        with open(os.path.join(args.out_dir, 'manifest.json'), 'w') as mf:
            json.dump(manifest, mf, indent=2)

        # Emit catalog module: aquarium_catalog.asm (glsl-studies compute exhibits)
        cat_path = os.path.join(args.out_dir, 'aquarium_catalog.asm')
        with open(cat_path, 'w') as f:
            f.write("// Auto-generated by tools/glsl2kyogre.py — Portable Kyogre Shader IR Exhibit Catalog\n")
            f.write("// Emits 0 bytes on import. Caller places cat.bins and cat.rodata in RX segment.\n")
            f.write('import "../../../std/gpu/types.asm" as gt\n')
            for i, (slug, title, is_3d, src_tag, out_asm, stats, rel) in enumerate(exhibits):
                f.write(f'import "{os.path.basename(out_asm)}" as ex{i}\n')
            f.write(f"\nGLSL_COUNT = {len(exhibits)}\n\n")
            f.write("region bins, align=256\n")
            for i in range(len(exhibits)):
                f.write(f"    emit ex{i}.bin\n")
            f.write("end\n\n")
            f.write("region rodata, align=8\n")
            f.write("aquarium_descs:\n")
            for i in range(len(exhibits)):
                f.write(f"    qword ex{i}.sh_bin, ex{i}.SH_SIZE\n")
                f.write(f"    dword ex{i}.SH_INSTRLEN, ex{i}.SH_FULLREGS, ex{i}.SH_CONSTVEC4S, ex{i}.SH_BUF_CBASE, ex{i}.SH_USER_CBASE, ex{i}.SH_BRANCHSTACK, ex{i}.SH_LOCAL_X, ex{i}.SH_LOCAL_Y, ex{i}.SH_LOCAL_Z, ex{i}.SH_NUM_BUFS\n")
            f.write("aquarium_descs_end:\n")
            f.write("assert (aquarium_descs_end - aquarium_descs) == GLSL_COUNT * gt.GpuShaderDesc.SIZE\n")
            f.write("\nalign 8\n")
            f.write("aquarium_meta:\n")
            for i, (slug, title, is_3d, src_tag, out_asm, stats, rel) in enumerate(exhibits):
                f.write(f"    qword sh_title_{i}, {1 if is_3d else 0}\n")
            for i, (slug, title, is_3d, src_tag, out_asm, stats, rel) in enumerate(exhibits):
                safe = title.replace('"', "'")
                f.write(f'sh_title_{i}: byte "{safe}", 0\n')
            f.write("end\n")
        print(f"\nGenerated {len(vfxlab_names)} VFX.LAB + {len(exhibits)} GLSL-Studies = {len(manifest)} total exhibits -> {cat_path}")
        return

    if args.cmd == 'build-all':
        import json, subprocess, time, multiprocessing as mp
        from concurrent.futures import ProcessPoolExecutor
        t_start = time.time()
        os.makedirs(args.out_dir, exist_ok=True)
        preferred_studies = [
            'fungi_marine/lib/06_translucent_moon_jellyfish_bell.glsl',
            'vfx_animated/lib/07_pulsing_emp_electromagnetic_grid.glsl',
            'vfx_animated/lib/10_summoning_circle_ascension_pillar.glsl',
            'vfx_stylized/lib/04_violet_void_blackhole_pull.glsl',
            'vfx_stylized/lib/09_jade_wind_tornado_ribbons.glsl',
            'liquids/lib/01_impact_splash_crown.glsl',
            'liquids/lib/02_expanding_capillary_wave_packet.glsl',
            'liquids/lib/11_draining_vortex_funnel.glsl',
            'liquids/lib/12_deep_water_swell.glsl',
            'liquids/lib/14_rain_rings_on_a_pond.glsl',
            'animal/lib/04_ridged_butterfly_wing_scales.glsl',
            'animal/lib/13_fish_scales.glsl',
            'animal/lib/01_human_iris_fibres_responding_to_pupil_dilation.glsl',
            'optics/lib/01_fresnel_lens_grooves.glsl',
            'deformation/lib/02_folding_bellows.glsl',
            'minerals/lib/02_quartz_points_lining_a_geode.glsl',
            'minerals/lib/11_oriented_inclusions_producing_a_star_sapphire.glsl',
            'metals/lib/01_radial_turned_brushed_aluminum.glsl',
        ]
        all_files = sorted(glob.glob(os.path.join(args.studies_dir, '*', 'lib', '*.glsl')))
        ordered = []
        seen = set()
        for rel in preferred_studies:
            p = os.path.join(args.studies_dir, rel)
            if os.path.exists(p):
                ordered.append((rel, p))
                seen.add(p)
        for p in all_files:
            if p not in seen and not os.path.basename(p).startswith('00_'):
                src = open(p).read()
                if 'void main' in src:
                    ordered.append((os.path.relpath(p, args.studies_dir), p))

        work = [(i, rel, p, args.out_dir, args.kyogre, args.gpu) for i, (rel, p) in enumerate(ordered)]
        ctx = mp.get_context('fork')
        with ProcessPoolExecutor(mp_context=ctx) as ex:
            results = [r for r in ex.map(_compile_one_bin_worker, work, chunksize=2) if r is not None]
        results.sort(key=lambda x: x[0])

        vfxlab_names = [
            'Arcane Comet', 'Crescent Slash', 'Flame Pillar', 'Thunder Strike',
            'Mending Aura', 'Toon Blast', 'Rift Portal', 'Spiral Ward',
            'Frost Nova', 'Nova Beam', 'Meteor Strike', 'Petal Storm',
            'Holy Smite', 'Hex Barrier', 'Toxic Cloud', 'Triple Slash',
            'Level Up', 'Black Hole', 'Dash Trail', 'Tidal Geyser',
            'Manga Impact', 'Speed Rush', 'Menace Aura', 'Ink Slash',
            'Fury Mark', 'Heart Flutter',
        ]
        manifest = [
            {'index': i, 'slug': 'vfxlab_' + str(i), 'title': 'VFX.LAB: ' + nm, 'is_3d': True, 'source': 'vfx.lab', 'rel_path': nm}
            for i, nm in enumerate(vfxlab_names)
        ]
        for j, (_, slug, pretty, is_3d, rel, bin_path, fields, sz) in enumerate(results):
            manifest.append({'index': len(vfxlab_names) + j, 'slug': slug, 'title': pretty, 'is_3d': is_3d, 'source': 'glsl-studies', 'rel_path': rel})
        with open(os.path.join(args.out_dir, 'manifest.json'), 'w') as mf:
            json.dump(manifest, mf, indent=2)

        # Emit incbin-backed aquarium_catalog.asm (links ALL 356+ shaders in < 0.5s!)
        cat_path = os.path.join(args.out_dir, 'aquarium_catalog.asm')
        rel_types = os.path.relpath(os.path.abspath('std/gpu/types.asm'), os.path.abspath(args.out_dir))
        with open(cat_path, 'w') as f:
            f.write("// Auto-generated by tools/glsl2kyogre.py build-all — Full incbin GPU Shader Catalog\n")
            f.write(f'import "{rel_types}" as gt\n\n')
            f.write(f"GLSL_COUNT = {len(results)}\n\n")
            f.write("region bins, align=256\n")
            for j, (_, slug, pretty, is_3d, rel, bin_path, fields, sz) in enumerate(results):
                f.write(f"sh_bin_{j}:\n")
                f.write(f'    incbin "{os.path.basename(bin_path)}"\n')
            f.write("end\n\n")
            f.write("region rodata, align=8\n")
            f.write("aquarium_descs:\n")
            for j, (_, slug, pretty, is_3d, rel, bin_path, fields, sz) in enumerate(results):
                f.write(f"    qword sh_bin_{j}, {sz}\n")
                f.write(f"    dword {', '.join(str(v) for v in fields)}\n")
            f.write("aquarium_descs_end:\n")
            f.write("assert (aquarium_descs_end - aquarium_descs) == GLSL_COUNT * gt.GpuShaderDesc.SIZE\n")
            f.write("\nalign 8\n")
            f.write("aquarium_meta:\n")
            for j, (_, slug, pretty, is_3d, rel, bin_path, fields, sz) in enumerate(results):
                f.write(f"    qword sh_title_{j}, {1 if is_3d else 0}\n")
            for j, (_, slug, pretty, is_3d, rel, bin_path, fields, sz) in enumerate(results):
                safe = pretty.replace('"', "'")
                f.write(f'sh_title_{j}: byte "{safe}", 0\n')
            f.write("end\n")
        tot_mb = sum(r[7] for r in results) / (1024 * 1024)
        print(f"Built ALL {len(vfxlab_names)} VFX.LAB + {len(results)} GLSL-Studies = {len(manifest)} TOTAL EXHIBITS ({tot_mb:.1f} MiB RDNA2 ISA) in {time.time()-t_start:.1f}s -> {cat_path}")


if __name__ == '__main__':
    main()
