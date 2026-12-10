---
name: Sapphire Standard Library
description: Navigate, use, and extend Sapphire's freestanding and OS standard library (`std/`). Covers the complete prefix-free module catalog (Layers 0-2), unified cross-OS facades, zero-byte-on-import & pin-safety contracts, Hydro FFI annotations, and dual-arch test authoring.
---

# Sapphire Standard Library (`std/`)

Every module in `std/` is **zero bytes on import**, **prefix-free**, and **explicitly placed** via `emit <mod>.<region>`.

---

## 1. Quick Module Map (Clean, Prefix-Free Names)

### Layer 0 — ABI Constants, Structs & Wire Layouts (0 bytes emitted)
- `std/abi/{elf64,linux,pe64,win32,darwin,window,exe,drm,dxg,wayland,x11}.asm`
- `std/arch/{aarch64,x86_64}.asm`, `std/types.asm`
- `std/gfx/{dxgi,d3d12,vulkan,spirv}.asm`
- `std/gpu/types.asm`, `std/gpu/adreno/{pm4_regs,a7xx_cs_regs,a7xx_3d_regs}.asm`, `std/gpu/amd/{pm4_regs,gfx10_regs,gfx10_3d_regs}.asm`

### Layer 1 — Freestanding (Zero OS Dependencies, Zero Implicit Allocation)
- **Memory, strings, Unicode, formatting, parsing:**
	- `std/mem.asm`: `copy`, `set`, `zero`, `cmp`, `eq`, `ct_eq`, `secure_zero`
	- `std/str.asm`: `len`, `cmp`, `eq`, `find_byte`, `span_eq`, `copy_z`, `find_substr`, `eq_ci`, `ends_with_ci`, `contains_ci`, `path_join`
	- `std/unicode.asm`: `utf8_init`, `utf8_feed`, `utf8_encode`, `utf8_encode_bounded`, `display_width`, `utf16{le,be}_to_utf8`
	- `std/fmt.asm`: `u64_dec`, `i64_dec`, `u64_hex`
	- `std/fmt_float.asm`: `write_f64`, `write_f64_fixed`, `write_f32`, `write_f64_shortest`, `write_f32_shortest`
	- `std/parse.asm`: `skip_ws`, `skip_hws`, `tok_eq`, `scan_{u32,u64,i64,hex_u32,f64,f32,f64_bits,f32_bits}`
	- `std/parse/{asn1,pem}.asm`: `asn1.{next,expect_tag,read_u64,oid_equal,parse_time}`, `pem.decode_next`
	- `std/json.asm`: `parse`, `validate`, `object_{begin,key,step,get}`, `array_{begin,step,get}`, `as_{bool,u32,i64,f32,f64,f32_bits,f64_bits}`, `read_{bool,u32,i64,f32,f64,f32_bits,f64_bits}`, `writer_{init,raw,string,u64,i64,bool,null,f64_bits,f32_bits}`
	- `std/toml.asm`: `init`, `next`, `unescape`
	- `std/cli.asm`: `has_flag`, `find_flag`, `cmdline_has_flag`, `cmdline_find_flag`, `env_get`
- **Data structures, allocators, atomics, algorithms:**
	- `std/arena.asm`: `init`, `reset`, `remaining`, `alloc`
	- `std/slab.asm`: `buffer_size`, `init_buffer`, `alloc`, `free`, `capacity`, `in_use`, `stride` (+ `region linux` mmap helpers)
	- `std/atomic.asm`: `load_acquire_u{32,64}`, `store_release_u{32,64}`, `compare_exchange_u{32,64}`, `exchange_u{32,64}`, `fetch_{add,sub}_u{32,64}`, `fence_{acquire,release,seq_cst}`, `spin_hint`
	- `std/algo.asm`: `heapsort`, `bsearch`, `fnv1a_64`, `xorshift32`, `splitmix64`, `RingBuf`, `SlotBitmap`
	- `std/ds/hashmap.asm`: `init`, `get`, `put`, `remove`, `hash_u64`, `hash_bytes`
	- `std/ds/bytebuf.asm`: `init`, `reset`, `truncate`, `len`, `capacity`, `data`, `remaining`, `error`, `ensure_capacity`, `push_{bytes,u8,u16_le,u16_be,u32_le,u32_be,u64_le,u64_be,cstr,u64_dec,i64_dec}` (+ `region text_fmt`: `push_{f64,f32}_short`; `region linux`: `*_mmap`)
	- `std/ds/interner.asm`: `init`, `lookup`, `put`, `get`, `count`, `bytes_used`
	- `std/ds/spsc.asm`: `init`, `push`, `pop`, `len`, `capacity`, `is_empty`, `is_full`
	- `std/ds/seqlock.asm`: `init`, `write_{begin,end,copy}`, `read_{begin,retry,copy}`
- **Math & SIMD:**
	- `std/math.asm`, `std/math_ops.asm`, `std/math_f16.asm`, `std/math_f64.asm`
	- `std/math_f64_bits.asm`: 40 GP-bit `f64` ops (`add`, `sub`, `mul`, `div`, `sqrt`, `neg`, `abs`, `min`, `max`, `cmp_{lt,le,eq}`, `is_{nan,finite}`, `from/to_{i64,u64,f32}`, `floor`, `ceil`, `trunc`, `fmod`, `hypot`, `cbrt`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `exp2`, `log`, `log2`, `pow`, `tanh`, `sigmoid`) — import as `as fb` (`f64` is a reserved keyword!)
	- `std/simd/{cpu,mem,f16,f32,f64,gemm}.asm`: `f16.{to_f32,from_f32}`, `gemm.{matmul_f32,matmul_acc_f32,matvec_f32,matvec_q8}`
- **Crypto, compression, encoding, hashing:**
	- Hashes: `std/crypto/{sha256,sha512,blake2b,blake3}.asm` -> `init`, `update`, `finish`, `hash`, `hmac`, `hkdf_{extract,expand}`
	- AEADs: `std/crypto/{aes_gcm,chacha20_poly1305}.asm` -> `seal*`, `open*`
	- Curves/Sigs/Protocols: `std/crypto/{fe25519,x25519,ed25519,p256,p384,rsa_verify,argon2,csprng,noise,x509}.asm`
	- Compression/Encoding/Hash: `std/compress/{lz4,deflate,zstd}.asm`, `std/enc/codec.asm`, `std/hash/crc32c.asm`, `std/audio/wav.asm`
- **Networking (sans-IO Layer 1):**
	- `std/net/{dns,http,http_chunked,url,ws,tls13_record,tls13}.asm`
	- `http.{parse_request,parse_response,build_request,build_response,find_header,build_ws_upgrade,is_loopback_host,is_loopback_origin}`
	- `ws.{accept_key,decode_header,unmask,encode_frame,rx_shift,tx_init,tx_append,tx_advance,tx_pending}` (`TxQueue`)
- **Graphics, TUI, Executable Templates:**
	- `std/gfx/{ppm,png,qoi,font5x7,icon,blit,boxdraw,geom,sdf,ttf,image,material,gltf,math3d,math3d_f64,mesh,spirv_emit,vk_rt,d3d12_rt}.asm`
	- `std/tui/{ansi,term,vt}.asm` (`term.rgb_to_256` included)
	- `std/elf64_exe.asm` (`wx`, `wx_data`, `wx3`), `std/macho64_exe.asm` (`hdr_minimal`, `hdr_libsystem`, `hdr_metal`, `hdr_metal_cocoa`), `std/pe64.asm`, `std/pe64_exe.asm`, `exe/exe.asm`

### Layer 2 — OS Interfaces, Unified Cross-OS Façades & GPU Runtimes
- **Prefer unified zero-byte `alias` cross-OS façades** (auto-dispatch via `if_abi linux/darwin/win64`):
	- `std/os/fs.asm`, `std/os/net.asm`, `std/os/proc.asm`, `std/os/sync.asm`, `std/os/thread.asm`, `std/os/window.asm`, `std/crypto/random.asm`
- **OS-specific modules when targeting one OS directly:**
	- Linux: `std/os/{linux,linux_fs,linux_proc,epoll_linux,net_linux,sync_linux,thread_linux,pty_linux,wayland,x11,linux_window,sysfont,config_dir,xkb}.asm`, `std/io.asm`, `std/tui/term_linux.asm`, `std/storage/{wal,kkv}.asm`, `std/net/https.asm`
	- Linux `linux_fs` includes `read_file_jailed` / `read_file_jailed_buf`; `epoll_linux` includes `timerfd_{create,settime_ns,drain}`
	- macOS: `std/os/{darwin,darwin_fs,darwin_proc,kqueue_darwin,net_darwin,sync_darwin,thread_darwin,macos_window}.asm`
	- Win32: `std/os/{win32_io,win32_bufio,win32_fs,win32_proc,sync_win32,net_win32,win32_window,win32_csd}.asm` (all use `dll_import`)
- **Unified GPU backend:** `import "std/gpu/backend.asm" as gpu` (auto-selects `_gpuamd_rdna2`, `_gpuamd_rdna3`, `_gpuadreno_a7xx_abiaapcs64`, `_gpuadreno_a7xx_abiwin64_a64`, `_gpuapple_msl_abidarwin_a64`; all 5 expose `core`, `compute`, `text`, `gfx`) + `std/gpu/swapchain.asm`

---

## 2. Authoring a New `std/` Module

1. **Zero-byte-on-import:** Never place code or data outside a `region`.
2. **Layer purity:** Layer 1 modules must have zero OS imports and zero `sys_trap`/`syscall`/`svc`.
3. **Portable `do ... end` + unified `abi.*` contracts:** Avoid `if_arch` duplication. Use `abi.arg0..arg5`, `abi.ret0..ret1`, `abi.t0..t1`, `abi.s0..s4`, `abi.lr`, `abi.volatile_gp`, `abi.syscall_clobbers`.
4. **Pin-safety:** Never touch `abi.s5` (`r15`) or `x28`. Verify every new module under `pin rt @ sysv_x64:r15, aapcs64:x28` on both `sysv_x64` and `aapcs64`.
5. **Hydro FFI annotations:** Add `// hydro: function name(arg: type): ret` immediately above every public `contract`.
6. **Prefix-free plain-English names:** Never repeat the module filename in function or constant names.
7. **Dual-arch test script (`tests/test_std_<name>.sh`):**
	- Source `tests/test_common.sh` (use `run_x64` and `run_a64`).
	- Use `std/elf64_exe.asm` (`emit elf_exe.wx(...)`).
	- Test: (1) 0-byte import on `sysv_x64` & `aapcs64`, (2) `sapphire check --target sysv_x64,aapcs64 --contracts` with `pin rt @ sysv_x64:r15, aapcs64:x28`, (3) dual-arch runtime vectors + negative/bounds tests.
	- Register the suite in `tools/run_suites.py` (`_check_suites`) and document the module in `std/README.md`.
