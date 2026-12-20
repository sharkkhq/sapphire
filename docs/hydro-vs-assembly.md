# Writing Applications: Sapphire Assembly vs. Hydro

> **Status:** Language comparison (paired with [`hydro-language.md`](hydro-language.md), [`hydro-shaders.md`](hydro-shaders.md), and [`hydro-complexity-audit.md`](hydro-complexity-audit.md)). A Tier-0 CPU Hydro compiler (`./hydro`) is implemented and tested in [`tools/hydro/`](../tools/hydro/README.md) (`make hydro`, `make advise-hydro`, `make test-hydro`). The application examples below illustrate the **full target Hydro language**, including features specified for upcoming phases (`import`, `pin`, `:method` sugar, `match`, record literals `{ ..., ..0 }`, `const if`, typed inline `asm portable (...)`, and GPU `shader`/`emit`).  
> **Purpose:** Show concrete, real-world application code taken directly from this repository — written in **current Sapphire assembly** vs. **Hydro** — and highlight what disappears (register bookkeeping, duplicated per-arch contracts, manual struct-offset plumbing, argument shuffling) versus what stays identical (zero runtime, exact memory layout, `shader ... end`, `region`/`emit`, and `sapphire check --contracts` proofs).

---

## At a Glance

| Application Pattern | Current Sapphire Assembly | Hydro (`.hydro`) | Emitted Machine Code |
|---|---|---|---|
| **1. CLI Hex & Clock Helpers** (`examples/crypto/khash.asm`) | Hand-written x86-64 only; manual `contract`, `frame locals`, index math, `lea`/`movzx` | Single dual-arch source; typed `Timespec`, `for i in 0 ..< len`, auto-generated `contract` | Same `frame locals(...)` + `do portable`, zero heap, verified by `advise` |
| **2. HTTP Router & JSON Builder** (`examples/net/khttp_server.asm`) | 120+ lines of manual `rdi`/`rsi`/`rdx` argument setup, `path_eq` branches, `rbx`/`r12..r15` bookkeeping | Flat `if`/`elseif` router, `JsonBuf:str(...)` / `JsonBuf:u64(...)` method sugar, typed `HttpRequest` | Same zero-copy static `g_body_buf` writes, same `sha256_hash_shani` runtime dispatch |
| **3. Bump Arena Allocator** (`std/alloc/arena.asm`) | Duplicated `if_arch aarch64` + `elseif_arch x86_64` implementations and contracts | One 18-line `Arena.alloc8` returning `(*u8, bool)` in `abi.ret0, abi.ret1` | Frameless leaf (`stack_max 0`, `stack_net 0`) on both `aapcs64` and `sysv_x64` |
| **4. Compiler AST Parser** (`src/expr.asm`) | `do portable` with 12 `let @ abi.*` aliases, manual `frame save`, `mem64[stack + frame.tok_p]`, per-arch `contract`s | `pin state`, typed `*Token` / `*Expr`, `match tok.kind`, automatic frame & `contract` | Nearly byte-identical `do portable` output under Tier 1 linear scan |
| **5. Live-Silicon GPU Compute App** (`examples/gpu/adreno_shader_lang.asm`) | Manual `str w10, [x9, cs.CsDispatchDesc.local_x]` boilerplate + nested `w11`/`w12` verification loops | Identical `shader compute` payload + record literal `{ ... }` + `for y`/`for x` verification + inline `dsb sy` | Identical native `ir3` GPU binary (`k_xor.*`), identical PM4 dispatch, zero runtime |
| **6. Hardware Escape Hatch** (`bswap32`, raw SIMD/sys) | Raw `if_arch` native instructions | Explicit `asm portable (...) [=[ ... ]=]` (or `.asm` module import) | Exact 1:1 native instruction (`bswap` / `rev`) |

---

## 1. CLI Utility: Monotonic Clock & Hex Output

**Source basis:** `examples/crypto/khash.asm:33-130` (freestanding zero-libc crypto CLI & benchmark).

### Current Sapphire Assembly (x86-64 only)

```asm
contract now_ns
    inputs    none
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r11, flags
    stack_max 48
    stack_net 0
end

contract write_hex
    inputs    rdi, rsi
    outputs   none
    clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 160
    stack_net 0
end

align 16
now_ns:
    frame locals(ts: sys.Timespec), align 16
        mov edi, sys.CLOCK_MONOTONIC
        lea rsi, [rsp + frame.ts]
        call linux.clock_gettime
        mov rax, [rsp + frame.ts + sys.Timespec.tv_sec]
        imul rax, rax, 1000000000
        add rax, [rsp + frame.ts + sys.Timespec.tv_nsec]
    end
    ret

// write_hex(rdi=bytes, rsi=len <= 64)
align 16
write_hex:
    frame locals(buf: u8[128]), align 16
        lea r8, [rel hex_digits]
        lea r9, [rsp + frame.buf]
        xor ecx, ecx
    .lp:
        cmp rcx, rsi
        jae .go
        movzx eax, byte [rdi + rcx]
        mov edx, eax
        shr edx, 4
        mov dl, [r8 + rdx]
        mov [r9 + rcx * 2], dl
        and eax, 15
        mov al, [r8 + rax]
        mov [r9 + rcx * 2 + 1], al
        add rcx, 1
        jmp .lp
    .go:
        mov edi, sys.STDOUT
        mov rsi, r9
        lea rdx, [rcx * 2]
        call linux.write_all
    end
    ret
```

### Hydro (`.hydro`, compiles cleanly to both `sysv_x64` and `aapcs64`)

```lua
import "../../std/abi/linux.asm" as sys
import "../../std/os/linux.asm" as linux

extern "asm" function linux.clock_gettime(clk_id: u32, ts: *sys.Timespec): i64
extern "asm" function linux.write_all(fd: i32, buf: *const u8, len: usize): isize

const HEX_DIGITS: *const u8 = "0123456789abcdef"

function now_ns(): u64
    local ts: sys.Timespec
    linux.clock_gettime(sys.CLOCK_MONOTONIC, &ts)
    return (ts.tv_sec as u64) * 1_000_000_000 + (ts.tv_nsec as u64)
end

// Writes up to 64 bytes as lowercase ASCII hex to stdout (zero heap).
function write_hex(bytes: *const u8, len: usize)
    local buf: [128]u8
    for i in 0 ..< len do
        local b = bytes[i] as usize
        buf[i << 1]       = HEX_DIGITS[b >> 4]
        buf[(i << 1) + 1] = HEX_DIGITS[b & 15]
    end
    linux.write_all(sys.STDOUT, &buf[0], len << 1)
end
```

### What Changed (and What Didn't)

- **Gone:** 20 lines of hand-maintained `contract` headers, manual `frame locals(...)`, manual `[rsp + frame.ts + sys.Timespec.tv_sec]` offset arithmetic, x86-only `lea`/`movzx`/`shr`, and separate AArch64 porting work.
- **Unchanged:** `ts` and `buf` are still exact stack allocations in `frame locals(...)`, zero heap memory is touched, `1_000_000_000` is materialized deterministically via `movi`, and `sapphire check --contracts` proves both generated contracts on both architectures.

---

## 2. HTTP Server: Request Routing & Zero-Alloc JSON Building

**Source basis:** `examples/net/khttp_server.asm:192-345` (strict W^X epoll HTTP/1.1 + live crypto API server).

### Current Sapphire Assembly (x86-64 only)

```asm
// path_eq(rdi=buf_ptr, rsi=buf_len, rdx=cstr) -> rax=1 if equal else 0
align 16
path_eq:
    xor ecx, ecx
.lp:
    movzx r8d, byte [rdx + rcx]
    test r8d, r8d
    jz .end_c
    cmp rcx, rsi
    jae .no
    movzx eax, byte [rdi + rcx]
    cmp eax, r8d
    jne .no
    add rcx, 1
    jmp .lp
.end_c:
    cmp rcx, rsi
    jne .no
    mov eax, 1
    ret
.no:
    xor eax, eax
    ret

// handle_request(rdi=client_fd, rsi=rx_buf, rdx=HttpRequest*) -> rax=bytes_sent
align 16
handle_request:
    frame save rbx, r12, r13, r14, r15,
          locals(d_sha: u8[32], d_b2b: u8[32], d_b3: u8[32], a2p: a2.Argon2Params),
          align 16
        mov r12, rdi                    // fd
        mov r13, rsi                    // rx_buf
        mov r14, rdx                    // req*

        add qword [rel g_req_count], 1

        mov eax, [r14 + http.HttpRequest.path_off]
        lea rbx, [r13 + rax]            // path_ptr
        mov r15d, [r14 + http.HttpRequest.path_len]

        // 1. GET /health
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_health]
        call path_eq
        test eax, eax
        jnz .rt_health

        // 2. GET /metrics
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_metrics]
        call path_eq
        test eax, eax
        jnz .rt_metrics

        // 3. POST /hash
        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rel s_p_hash]
        call path_eq
        test eax, eax
        jnz .rt_hash

        // ... 404 fallback ...
        lea r8, [rel s_j_404]
        mov r9d, s_j_404_end - s_j_404
        mov edx, 404
        jmp .send_json

    .rt_health:
        lea r8, [rel s_j_health]
        mov r9d, s_j_health_end - s_j_health
        mov edx, 200
        jmp .send_json

    .rt_metrics:
        call now_ms
        sub rax, [rel g_start_ms]
        mov rbx, rax                    // uptime_ms
        lea rdi, [rel g_body_buf]
        xor esi, esi
        lea rdx, [rel s_m1]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_req_count]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m2]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_bytes_in]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m3]
        call app_cstr
        mov rsi, rax
        mov rdx, [rel g_bytes_out]
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_m4]
        call app_cstr
        mov rsi, rax
        mov rdx, rbx
        call app_u64
        mov rsi, rax
        lea rdx, [rel s_jend]
        call app_cstr
        lea r8, [rel g_body_buf]
        mov r9, rax
        mov edx, 200
        jmp .send_json

    .rt_hash:
        mov eax, [r14 + http.HttpRequest.body_off]
        lea rbx, [r13 + rax]
        mov r15d, [r14 + http.HttpRequest.body_len]

        mov rdi, rbx
        mov rsi, r15
        lea rdx, [rsp + frame.d_sha]
        cmp dword [rel g_has_shani], 0
        je .h_sha_sc
        call sha.sha256_hash_shani      // advise:ignore cpu-feature-mismatch
        jmp .h_b2b
    .h_sha_sc:
        call sha.sha256_hash
    .h_b2b:
        // ... blake2b, blake3, format JSON, send ...
```

### Hydro (`.hydro`, dual-arch `sysv_x64` + `aapcs64`)

```lua
struct JsonBuf
    ptr: *u8
    pos: usize
end

function JsonBuf.cstr(self: *JsonBuf, s: *const u8)
    local i: usize = 0
    while s[i] ~= 0 do
        self.ptr[self.pos] = s[i]
        self.pos += 1
        i += 1
    end
end

function JsonBuf.hex32(self: *JsonBuf, digest: *const u8)
    for i in 0 ..< 32 do
        local b = digest[i] as usize
        self.ptr[self.pos]     = HEX_DIGITS[b >> 4]
        self.ptr[self.pos + 1] = HEX_DIGITS[b & 15]
        self.pos += 2
    end
end

function path_eq(buf: *const u8, len: usize, cstr: *const u8): bool
    local i: usize = 0
    while cstr[i] ~= 0 do
        if i >= len or buf[i] ~= cstr[i] then
            return false
        end
        i += 1
    end
    return i == len
end

function handle_request(fd: i32, rx_buf: *const u8, req: *http.HttpRequest): isize
    g_req_count += 1

    local path = &rx_buf[req.path_off as usize]
    local plen = req.path_len as usize

    if path_eq(path, plen, "/health") then
        return send_json(fd, 200, JSON_HEALTH, JSON_HEALTH_LEN)

    elseif path_eq(path, plen, "/metrics") then
        local uptime = now_ms() - g_start_ms
        local out: JsonBuf = { ptr = &g_body_buf[0], pos = 0 }
        out:cstr("{\"requests\":")
        out:u64(g_req_count)
        out:cstr(",\"bytes_in\":")
        out:u64(g_bytes_in)
        out:cstr(",\"bytes_out\":")
        out:u64(g_bytes_out)
        out:cstr(",\"uptime_ms\":")
        out:u64(uptime)
        out:cstr("}\n")
        return send_json(fd, 200, out.ptr, out.pos)

    elseif path_eq(path, plen, "/hash") then
        local body = &rx_buf[req.body_off as usize]
        local blen = req.body_len as usize
        local d_sha: [32]u8
        local d_b2b: [32]u8
        local d_b3:  [32]u8

        const if target.arch == .x86 then
            if g_has_shani ~= 0 then
                sha.sha256_hash_shani(body, blen, &d_sha[0])
            else
                sha.sha256_hash(body, blen, &d_sha[0])
            end
        elseif target.arch == .aarch64 then
            sha.sha256_hash(body, blen, &d_sha[0])
        end
        b2b.blake2b_256(body, blen, &d_b2b[0])
        blake3.hash(body, blen, &d_b3[0])

        local out: JsonBuf = { ptr = &g_body_buf[0], pos = 0 }
        out:cstr("{\"sha256\":\"")
        out:hex32(&d_sha[0])
        out:cstr("\",\"blake2b\":\"")
        out:hex32(&d_b2b[0])
        out:cstr("\",\"blake3\":\"")
        out:hex32(&d_b3[0])
        out:cstr("\"}\n")
        return send_json(fd, 200, out.ptr, out.pos)
    end

    return send_json(fd, 404, JSON_404, JSON_404_LEN)
end
```

### Why This Reads Like Lua Yet Runs Like C/Assembly

- `out:cstr(...)`, `out:u64(...)`, `out:hex32(...)` look like idiomatic Lua method calls, yet desugar with **zero vtables, zero heap, and zero closures** directly to `JsonBuf__cstr(&out, ...)` writing into the static `g_body_buf` buffer.
- `path_eq` compiles as a **frameless leaf** (`stack_max 0`).
- `const if target.arch == .x86 ... elseif target.arch == .aarch64 ... end` handles hardware-specific SHA-NI dispatch cleanly at compile time with zero runtime cost on AArch64.

---

## 3. Freestanding Data Structure: Caller-Owned Bump Arena

**Source basis:** `std/alloc/arena.asm` (currently maintains two separate hand-written implementations — one for `aarch64`, one for `x86_64`, plus two separate `contract` blocks!).

### Current Sapphire Assembly (Dual-Arch Duplicated)

```asm
if_arch aarch64
    contract init
        inputs    x0, x1, x2
        outputs   none
        clobbers  x3
        stack_max 0
        stack_net 0
    end
    contract alloc
        inputs    x0, x1, x2
        outputs   x0, x1
        clobbers  x2..x6, flags
        stack_max 0
        stack_net 0
    end
elseif_arch x86_64
    contract init
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax
        stack_max 0
        stack_net 0
    end
    contract alloc
        inputs    rdi, rsi, rdx
        outputs   rax, rdx
        clobbers  rcx, r8, r9, flags
        stack_max 0
        stack_net 0
    end
end

region text
if_arch aarch64
    init:
        add x3, x1, x2
        str x1, [x0, types.Arena.cur]
        str x3, [x0, types.Arena.endp]
        str x1, [x0, types.Arena.base]
        ret

    alloc:
        // check power-of-two align (x2 != 0 && (x2 & (x2 - 1)) == 0)
        cbz x2, .fail
        sub x3, x2, 1
        tst x2, x3
        b.ne .fail
        ldr x4, [x0, types.Arena.cur]
        ldr x5, [x0, types.Arena.endp]
        adds x6, x4, x3
        b.cs .fail
        bic x4, x6, x3
        adds x6, x4, x1
        b.cs .fail
        cmp x6, x5
        b.hi .fail
        str x6, [x0, types.Arena.cur]
        mov x0, x4
        mov x1, 1
        ret
    .fail:
        mov x0, 0
        mov x1, 0
        ret
elseif_arch x86_64
    // ... complete second copy of init + alloc in x86-64 assembly ...
end
```

### Hydro (`.hydro`, single source for both architectures)

```lua
struct Arena
    cur:  *u8
    endp: *u8
    base: *u8
end

function Arena.init(self: *Arena, buf: *u8, size: usize)
    self.cur  = buf
    self.endp = &buf[size]
    self.base = buf
end

function Arena.reset(self: *Arena)
    self.cur = self.base
end

function Arena.remaining(self: *const Arena): usize
    return (self.endp as usize) - (self.cur as usize)
end

// Allocates `size` bytes aligned to power-of-two `align`. Never aborts.
// Returns (ptr, true) on success, or (nil, false) on invalid align / OOM.
function Arena.alloc(self: *Arena, size: usize, align: usize): (*u8, bool)
    if align == 0 or (align & (align - 1)) ~= 0 then
        return nil, false
    end

    local cur  = self.cur as usize
    local left = (self.endp as usize) - cur
    local mask = align - 1
    local pad  = (-cur) & mask

    if pad > left or size > left - pad then
        return nil, false
    end

    local start = cur + pad
    self.cur = (start + size) as *u8
    return start as *u8, true
end
```

### What This Proves

- **Multi-return `(ptr, bool)` maps 1:1 to Sapphire's existing `std/alloc/arena.asm` ABI** (`x0, x1` on `aapcs64`; `rax, rdx` on `sysv_x64`) — callers write `local p, ok = arena:alloc(64, 16)` with zero out-parameter ceremony and zero heap/tuple overhead.
- **Overflow-checked without reading hardware carry flags:** checking `pad > left or size > left - pad` before forming `start + size` is 100% portable across AArch64 and x86-64 without flag-sense divergence (`b.cs` vs `jc`).
- **Frameless leaf:** Every function in `Arena` lowers with `stack_max 0, stack_net 0`.

---

## 4. Compiler Internals: Recursive-Descent Parser (`do portable` vs. Hydro)

**Source basis:** `src/expr.asm:246-325` — already written in Sapphire's newest `do portable` notation! This shows the **exact delta** between `do portable` and Hydro.

### Current Sapphire Portable Assembly (`src/expr.asm`)

```asm
if_arch aarch64
    contract parse_primary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract parse_primary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
end

parse_primary:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let u0 @ abi.arg4, u1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2, s_file @ abi.s3, s_pos @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4,
              locals(tok_p: u64, tmp: u64), align 16
            s_toks = a0
            s_ntoks = a1
            s_posp = a2
            s_file = a3

            s_pos = mem64[s_posp]
            if s_pos >=s s_ntoks then
                goto .err_exp
            end
            a0 = s_toks
            a1 = s_pos
            invoke lexer.tok_ptr
            t0 = res
            mem64[stack + frame.tok_p] = t0
            u0 = mem64[t0 + sapphire.TK_KIND]
            u1 = mem64[t0 + sapphire.TK_LINE]

            if u0 == sapphire.TOK_INT then
                goto .p_int
            end
            if u0 == sapphire.TOK_DOLLAR then
                goto .p_dollar
            end
            if u0 == sapphire.TOK_DOT_IDENT then
                goto .p_local
            end
            if u0 == sapphire.TOK_IDENT then
                goto .p_ident
            end
            if u0 == sapphire.TOK_LPAREN then
                goto .p_paren
            end

            a0 = s_file
            a1 = u1
            addr.near @a2, .m_expect
            invoke sys.diag_err
            res = 0
            goto .ret

        .p_int:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = sapphire.EXPR_INT
            a1 = u1
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.tok_p]
            u0 = mem64[t0 + sapphire.TK_LO]
            u1 = mem64[t0 + sapphire.TK_HI]
            mem64[res + sapphire.EX_LO] = u0
            mem64[res + sapphire.EX_HI] = u1
            goto .ret

        .p_dollar:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = sapphire.EXPR_DOLLAR
            a1 = u1
            a2 = s_file
            invoke make_node
            goto .ret
        // ... .p_local, .p_ident, .p_paren, .err_exp, .ret ...
        end
        ret
    end
```

### Hydro (`.hydro`)

```lua
pin state: *AsmState @ sysv_x64:r15, aapcs64:x28

function parse_primary(toks: *Token, ntoks: i64, pos_ptr: *i64, file: u64): *Expr
    local pos = pos_ptr.*
    if pos >= ntoks then
        sys.diag_err(file, 0, "expected expression")
        return nil
    end

    local tok = lexer.tok_ptr(toks, pos as usize)
    local line = tok.line

    match tok.kind
    when TokKind.Int then
        pos_ptr.* = pos + 1
        local e = make_node(ExprKind.Int, line, file)
        e.lo = tok.lo
        e.hi = tok.hi
        return e
    when TokKind.Dollar then
        pos_ptr.* = pos + 1
        return make_node(ExprKind.Dollar, line, file)
    when TokKind.DotIdent then
        return parse_local_ident(toks, pos_ptr, tok, line, file)
    when TokKind.Ident then
        return parse_ident(toks, ntoks, pos_ptr, tok, line, file)
    when TokKind.LParen then
        return parse_paren(toks, ntoks, pos_ptr, line, file)
    else
        sys.diag_err(file, line, "expected primary expression")
        return nil
    end
end
```

### Why Hydro Exists Right Above `do portable`

Look at the bugs that become **structurally impossible** in Hydro while emitting the *exact same* `do portable` mechanics:
- **No accidental `s5` collision with `pin state`:** Hydro's allocator removes `r15` (`abi.s5`) on `sysv_x64` automatically and spills `tok` to `frame.tok` cleanly.
- **No `t0` clobber across `invoke make_node`:** In `src/expr.asm:268` and `:302`, the author had to manually spill `t0` to `frame.tok_p` and reload it after `invoke make_node`. Hydro tracks liveness across calls automatically.
- **No untyped offset mismatches:** Writing `e.lo = tok.lo` instead of `mem64[res + sapphire.EX_LO] = u0` catches width/struct-type errors at compile time instead of corrupting AST nodes at runtime.
- **No manual `contract` drift:** Hydro emits the `contract` block (including `state` in `inputs`) automatically.

---

## 5. Live-Silicon GPU Compute App: Shader + Dispatch + Verification

**Source basis:** `examples/gpu/adreno_shader_lang.asm:35-65, 472-546, 642-672` (first-class portable `shader compute` compiled at assembly time to native Qualcomm Adreno A7xx `ir3`, dispatched via PM4, and verified bit-for-bit across all 65,536 pixels).

### Current Sapphire Assembly (AArch64)

```asm
shader compute xor_rgba, local=(8, 8, 1)
    buffer fb @ 0
    uniform width @ 0
    let gx @ v0, gy @ v1, w @ v2, off @ v3, x @ v4, g8 @ v5, b16 @ v6, px @ v7
    gx  = global_id.x
    gy  = global_id.y
    w   = width
    off = gy * w
    off = off + gx
    off = off << 2
    x   = gx ^ gy
    g8  = gy << 8
    px  = gx | g8
    b16 = x << 16
    px  = px | b16
    px  = px | 0xff000000
    store32 fb[off], px
    end_shader
end

    // Copy pre-lowered ir3 binary & fill ShaderArtifact from k_xor.* metadata
    add x0, x26, OFF_SHADER
    addr x1, k_xor
    mov x2, k_xor.SIZE
    bl mem.copy

    addr x9, g_artifact
    mov x10, k_xor.SIZE
    str x10, [x9, shir.ShaderArtifact.code_bytes]
    mov w10, k_xor.INSTRLEN
    str w10, [x9, shir.ShaderArtifact.instr_units]
    mov w10, k_xor.FULLREGS
    str w10, [x9, shir.ShaderArtifact.full_regs]
    mov w10, k_xor.CONSTVEC4S
    str w10, [x9, shir.ShaderArtifact.const_vec4s]
    mov w10, k_xor.BUF_CBASE
    str w10, [x9, shir.ShaderArtifact.buf_cbase]
    mov w10, k_xor.USER_CBASE
    str w10, [x9, shir.ShaderArtifact.user_cbase]
    str wzr, [x9, shir.ShaderArtifact.flags]

    // Populate shader constants
    addr x9, g_consts
    add x10, x27, OFF_FB
    str w10, [x9, k_xor.BUF_CBASE * 4]
    lsr x11, x10, 32
    str w11, [x9, (k_xor.BUF_CBASE + 1) * 4]
    mov w11, IMG_W
    str w11, [x9, k_xor.USER_CBASE * 4]
    str wzr, [x9, (k_xor.USER_CBASE + 1) * 4]

    // Build CsDispatchDesc & emit PM4 IB1
    addr x9, g_desc
    add x10, x27, OFF_SHADER
    str x10, [x9, cs.CsDispatchDesc.shader_gpu_va]
    addr x10, g_consts
    str x10, [x9, cs.CsDispatchDesc.consts_ptr]
    addr x10, g_artifact
    str x10, [x9, cs.CsDispatchDesc.artifact_ptr]
    mov w10, k_xor.LOCAL_X
    str w10, [x9, cs.CsDispatchDesc.local_x]
    mov w10, k_xor.LOCAL_Y
    str w10, [x9, cs.CsDispatchDesc.local_y]
    mov w10, k_xor.LOCAL_Z
    str w10, [x9, cs.CsDispatchDesc.local_z]
    mov w10, GRID_X
    str w10, [x9, cs.CsDispatchDesc.grid_x]
    mov w10, GRID_Y
    str w10, [x9, cs.CsDispatchDesc.grid_y]
    mov w10, GRID_Z
    str w10, [x9, cs.CsDispatchDesc.grid_z]
    mov w10, 1
    str w10, [x9, cs.CsDispatchDesc.const_upload_vec4s]
    str wzr, [x9, cs.CsDispatchDesc._pad0]

    addr x0, g_pm4
    mov x1, x9
    bl cs.cs_emit_dispatch
    cbnz x0, .cs_ok
    adr x0, s_err_cs
    mov x1, 0
    mov x2, 15
    b fail_code
.cs_ok:
    dsb sy

    // Exhaustively verify all 65,536 RGBA8 pixels bit-for-bit
    add x9, x26, OFF_FB
    mov x10, 0
    mov w11, 0
.vy_lp:
    cmp w11, IMG_H
    b.hs .vy_done
    mov w12, 0
.vx_lp:
    cmp w12, IMG_W
    b.hs .vx_done
    eor w13, w12, w11
    movi w14, 0xff000000
    orr w14, w14, w13, lsl 16
    orr w14, w14, w11, lsl 8
    orr w14, w14, w12
    lsl w15, w11, 8
    add w15, w15, w12
    ldr w0, [x9, x15, lsl 2]
    cmp w0, w14
    b.eq .v_match
    add x10, x10, 1
.v_match:
    add w12, w12, 1
    b .vx_lp
.vx_done:
    add w11, w11, 1
    b .vy_lp
.vy_done:
```

### Hydro (`.hydro`)

```lua
const IMG_W: u32 = 256
const IMG_H: u32 = 256
const OFF_SHADER: usize = 0x1000
const OFF_FB:     usize = 0x10000

// Shared function: bit-identical across GPU compute kernel AND host CPU verifier!
function xor_pixel(x: u32, y: u32): u32
    return (x & 0xff) | ((y & 0xff) << 8) | (((x ^ y) & 0xff) << 16) | 0xff000000
end

// Shared uniform struct: verified 4-byte aligned, zero padding, zero CPU/GPU drift
struct XorUniforms
    width: u32
end
const assert(sizeof(XorUniforms) == 4)

// First-class Hydro compute shader lowering directly to Sapphire ShaderIrOp (see hydro-shaders.md)
shader compute xor_rgba, local=(8, 8, 1), max_vregs=16
    uniform u: XorUniforms @ 0
    buffer writeonly fb: [u32] @ 0

    local gx = global_id.x
    local gy = global_id.y
    fb[gy * u.width + gx] = xor_pixel(gx, gy)
end

region shaders
    align 128
    k_xor: emit xor_rgba as gpu.target   // AOT compilation only; emits static bytes + k_xor.* constants
end

function run_xor_dispatch(
    ctx: *GpuCtx,
    pm4_buf: *pm4.Pm4Buf,
    cpu_va: *u8,
    gpu_va: u64,
): bool
    // 1. Explicit transfer: upload pre-compiled native GPU shader binary
    mem.copy(&cpu_va[OFF_SHADER], &k_xor, k_xor.SIZE)

    // 2. Explicit descriptors populated from compile-time `k_xor.*` metadata (`..0` zeroes padding)
    local artifact: shir.ShaderArtifact = {
        code_bytes  = k_xor.SIZE,
        instr_units = k_xor.INSTRLEN as u32,
        full_regs   = k_xor.FULLREGS as u32,
        const_vec4s = k_xor.CONSTVEC4S as u32,
        buf_cbase   = k_xor.BUF_CBASE as u32,
        user_cbase  = k_xor.USER_CBASE as u32,
        ..0
    }

    local fb_va = gpu_va + (OFF_FB as u64)
    g_consts[k_xor.BUF_CBASE]     = fb_va as u32
    g_consts[k_xor.BUF_CBASE + 1] = (fb_va >> 32) as u32
    g_consts[k_xor.USER_CBASE]    = IMG_W

    local desc: cs.CsDispatchDesc = {
        shader_gpu_va      = gpu_va + (OFF_SHADER as u64),
        consts_ptr         = &g_consts[0],
        artifact_ptr       = &artifact,
        local_x            = k_xor.LOCAL_X as u32,
        local_y            = k_xor.LOCAL_Y as u32,
        local_z            = k_xor.LOCAL_Z as u32,
        grid_x             = IMG_W >> 3,
        grid_y             = IMG_H >> 3,
        grid_z             = 1,
        const_upload_vec4s = 1,
        ..0
    }

    // 3. Explicit command recording + CPU write-order fence before submission
    if cs.cs_emit_dispatch(pm4_buf, &desc) == 0 then
        return false
    end
    asm portable (in(), out(), clobber()) [=[
        if_arch aarch64
            dsb sy
        elseif_arch x86
            mfence
        end
    ]=]

    // 4. Explicit submission, GPU completion fence wait, and host cache invalidation
    local ib_bytes = pm4.pm4_len_bytes(pm4_buf)
    if dxgrt.dxg_submit_and_signal(ctx, gpu_va, ib_bytes, 1) < 0 then
        return false
    end
    if dxgrt.dxg_wait_fence_cpu(ctx.dxg_fd, ctx.device, ctx.sync_obj, 1) < 0 then
        return false
    end
    if dxgrt.dxg_invalidate_cache(ctx.dxg_fd, ctx.device, ctx.alloc, 0, GPU_ALLOC_BYTES) < 0 then
        return false
    end
    return true
end

function verify_xor_fb(fb: *const u32): u64
    local mismatches: u64 = 0

    // 1. Independent known-answer (golden) checks catch bugs in `xor_pixel` itself
    //    (e.g. x=45 (0x2d), y=123 (0x7b), x^y=86 (0x56) -> 0xff567b2d)
    if fb[(123 * IMG_W + 45) as usize] ~= 0xff567b2d then
        mismatches += 1
    end

    // 2. Full-image differential check against shared `xor_pixel` catches GPU/lowering divergence
    for y in 0 ..< IMG_H do
        for x in 0 ..< IMG_W do
            local actual = fb[((y << 8) + x) as usize]
            if actual ~= xor_pixel(x, y) then
                mismatches += 1
            end
        end
    end
    return mismatches
end
```

### Why This Pairing Works So Well for GPU & Graphics Apps

- **One language, two explicit domains:** Both the GPU compute kernel (`shader compute xor_rgba`) and the host CPU verifier (`verify_xor_fb`) call the **exact same `function xor_pixel(x, y)`** and share the verified `XorUniforms` struct — bit-exact for integer ops, zero duplicated formulas, zero `std140` drift, and `max_vregs=16` constraining the portable IR vreg footprint at compile time (while native hardware registers like Adreno `.FULLREGS` are reported per target at `emit`). Pairing the differential check with independent golden values ensures a shared bug in `xor_pixel` cannot silently pass both sides. (Raw hand-allocated `v0..v31` shaders remain in `.asm` modules and import with identical artifact metadata.)
- **Descriptor-filling boilerplate drops by ~70%:** Direct-destination record literals with explicit `..0` (`local desc: cs.CsDispatchDesc = { ..., ..0 }`) deterministically zero the entire struct including padding bytes and emit sequential field stores with **zero** temporary copies.
- **Zero "pretend homogeneous" magic:** `emit` is strictly AOT codegen; uploading the shader binary (`mem.copy`), recording PM4 commands, ordering CPU writes (`dsb sy`/`mfence`), submitting to the GPU, waiting on the completion fence (`dxg_wait_fence_cpu`), and invalidating host caches (`dxg_invalidate_cache`) all stay 100% explicit.

---

## 6. Dropping Down to Raw Metal When You Want Exact Instructions

Hydro is designed to **coexist** with Sapphire assembly in the same build — never replace it where instruction-level craft is the point.

### Rule of Thumb: Hydro vs. Sapphire `.asm`

| Stay in Sapphire `.asm` when... | Write Hydro (`.hydro`) when... |
|---|---|
| Writing boot sectors, ELF/PE headers, `_start` trampolines, or custom calling conventions | Writing application logic, CLIs, HTTP/network servers, parsers, allocators, GPU host drivers |
| Writing SIMD/crypto inner loops (`std/crypto/sha256.asm`, `std/simd/`) where exact vector scheduling & flag reuse matter | Writing control-flow-heavy glue, struct/descriptor setup, state machines, and multi-module libraries |
| You want byte-exact control over every individual opcode and flag | You want readable dual-arch (`sysv_x64` + `aapcs64`) code that still lowers 1:1 to contract-proven Sapphire `.asm` |

And when a Hydro module needs one native instruction inside an otherwise portable routine, it stays inline and explicit:

```lua
function bswap32(x: u32): u32
    local out: u32
    asm portable (in(v = x @ abi.arg0), out(r = out @ abi.ret0), clobber()) [=[
        if_arch x86
            bswap @v:32
            @r:32 = @v:32
        elseif_arch aarch64
            rev @r:32, @v:32
        end
    ]=]
    return out
end
```

Because Hydro compiles directly to `.asm` and imports `.asm` modules natively (`import "../../std/crypto/sha256.asm" as sha`), an application can keep its hand-tuned SIMD crypto kernels and ELF W^X headers in Sapphire `.asm` while writing 90% of the surrounding server, CLI, compiler, or GPU driver cleanly in Hydro — with **one unified `sapphire check --contracts` proof** across the entire binary.
