# 32-bit x86 Networking Library (`std/i386/net.asm`)

`std/i386/net.asm` is a reusable, zero-byte-on-import Sapphire listener library
for the two i386 C ABI profiles:

- `sysv_x86` — 32-bit Linux System V ABI, PIC ELF32 shared library.
- `win32_x86` — 32-bit Windows ABI, COFF object and PE32 DLL.

It exposes cdecl C procedures with 32-bit pointers and 32-bit results. Importing
the module emits nothing; callers emit `net.text` (or use `sapphire export`,
which wraps the region automatically). The module is self-contained and has no
dependency on another `std/` module.

## API

The Hydro annotations above the public contracts drive both `--header` and
`sapphire inspect api`:

```c
int32_t init(void);
int32_t cleanup(void);
int32_t tcp_listen(uint32_t ipv4_net, uint16_t port_host, int32_t backlog);
int32_t tcp_listen_shared(uint32_t ipv4_net, uint16_t port_host, int32_t backlog);
int32_t tcp_listen_ex(uint32_t ipv4_net, uint16_t port_host, int32_t backlog, uint32_t mode);
int32_t tcp_listen6(const uint8_t *addr, uint16_t port_host, int32_t backlog);
int32_t tcp_listen6_shared(const uint8_t *addr, uint16_t port_host, int32_t backlog);
int32_t tcp_listen6_ex(const uint8_t *addr, uint16_t port_host, int32_t backlog, uint32_t mode);
int32_t local_port(int32_t fd);
int32_t close(int32_t sock);
```

`ipv4_net` is the four-byte IPv4 address in network byte order interpreted as a
32-bit value (`127.0.0.1` is `0x0100007F` on little-endian x86). `port_host` is
the host-order port number and is encoded as big-endian in `sin_port`/`sin6_port`.
`backlog` is passed to `listen(2)`/`listen`.

`mode` is a 32-bit **flags mask**, matching the existing 64-bit public
`std/os/net.asm` listener contract (`mode & 1`): bit 0 (`TCP_LISTEN_SHARED`)
requests explicit port sharing, and all other bits are currently reserved and
ignored. Any even value (including `0`, `2`, `0x80000000`) selects the default
exclusive fast-restart listener; any odd value (including `1`, `3`,
`0x80000001`) selects the shared listener. Unknown values are not rejected as
an enum. The C fixtures exercise both canonical and non-canonical bit-mask
vectors for IPv4 and IPv6 on both targets.

`tcp_listen6*` takes a pointer to 16 raw IPv6 address bytes or `0` for the
wildcard address (`in6addr_any`). It does not need a C `struct in6_addr` header
layout.

`local_port(fd)` calls `getsockname` into a 28-byte `sockaddr_in6` buffer (large
enough for both IPv4 and IPv6) and returns the host-order port, or a negative
error.

## Listener policy

The behavior matches the listener policy in `std/os/net.asm`:

| Procedure / `mode` bit 0 | Linux (`sysv_x86`) | Windows (`win32_x86`) |
| --- | --- | --- |
| `tcp_listen*` / `mode & 1 == 0` | `SO_REUSEADDR` only (one owner plus fast restart) | `SO_EXCLUSIVEADDRUSE` |
| `*_shared` / `mode & 1 != 0` | `SO_REUSEADDR` + `SO_REUSEPORT` (explicit port sharing) | `SO_REUSEADDR` only |
| Bind conflict | negative errno (`EADDRINUSE` is `-98`) | `WSAEADDRINUSE` and `WSAEACCES` normalize to `-98` |
| Other socket/bind/listen failure | negative errno | `-1` |
| Socket cleanup | failed bind/listen closes the socket before returning | failed bind/listen calls `closesocket` before returning |

`ERR_ADDR_IN_USE = -98`, `TCP_LISTEN_EXCLUSIVE = 0`, `TCP_LISTEN_SHARED = 1` and
`SO_EXCLUSIVEADDRUSE = -5` are exported Sapphire constants. `TCP_LISTEN_EXCLUSIVE`
and `TCP_LISTEN_SHARED` are the canonical values for the mask's bit 0; they are
not an exhaustive enum. A conflicting bind returns `-98` on both operating
systems. On Windows, closing accepted sockets and draining clients before
restarting matters: `SO_EXCLUSIVEADDRUSE` can keep the port busy until
outstanding connections finish.

`init()`/`cleanup()` are present on both profiles. On Linux they return `0` as
no-ops. On Windows `init()` calls `WSAStartup(0x0202, ...)` and returns its
Winsock error code (`0` on success); `cleanup()` calls `WSACleanup()`.

## Implementation notes

- **Linux (`sysv_x86`)**: uses direct i386 `int 0x80` socket syscalls
  (`__NR_socket = 359`, `bind = 361`, `listen = 363`, `setsockopt = 366`,
  `getsockname = 367`, `close = 6`). It never calls libc, makes no external
  calls, emits no relocations and therefore links cleanly with `-Wl,-z,text`
  and `-nostdlib`. Both `sockaddr_in` and `sockaddr_in6` are built on the
  stack; `ebx`, `esi` and `edi` are preserved at every cdecl boundary.
- **Windows (`win32_x86`)**: `dll_import ws2, "WS2_32.dll"` declares the Winsock
  imports with their stdcall byte counts (`WSAStartup 8`, `WSACleanup 0`,
  `WSAGetLastError 0`, `socket 12`, `closesocket 4`, `setsockopt 20`, `bind 12`,
  `listen 8`, `getsockname 12`). In `--emit obj` mode these become undefined
  `__imp__<name>@N` COFF symbols and `iat_<name>` aliases. Exported C procedures
  are undecorated cdecl symbols (`_tcp_listen` in COFF, `tcp_listen` in the
  PE export table via `--def` or `--dllexport`).
- All ten public contracts are proven by `sapphire check --contracts
  --check-unemitted --emit obj` on both targets with zero findings.

## Building

### Linux PIC ELF32 shared library

```sh
syms=tcp_listen,tcp_listen_shared,tcp_listen_ex,tcp_listen6,tcp_listen6_shared,tcp_listen6_ex,local_port,close,init,cleanup
./sapphire export -t sysv_x86 --header net.h --def net.def \
  std/i386/net.asm::$syms -o net_sysv.o
gcc -m32 -shared -nostdlib -Wl,-z,text -Wl,-soname,libsap_i386_net.so \
  net_sysv.o -o libsap_i386_net.so
```

The resulting object has no relocations; the shared library has no `NEEDED`
entries or `TEXTREL`. It can be linked by a 32-bit C caller or loaded with
`dlopen`.

### Windows COFF32 / PE32 DLL

```sh
./sapphire export -t win32_x86 --header net.h --def net.def \
  std/i386/net.asm::$syms -o net_win.obj
llvm-dlltool -k -m i386 -d ws2_32.def -l ws2_32.lib
lld-link /dll /machine:x86 /noentry /out:net.dll /def:net.def \
  net_win.obj ws2_32.lib
```

For a C caller linked against the DLL, create an import library from the same
`EXPORTS` table with a `LIBRARY net.dll` header:

```sh
{ echo 'LIBRARY net.dll'; cat net.def; } > net_import.def
llvm-dlltool -m i386 -d net_import.def -l net.lib
clang --target=i686-pc-windows-msvc -ffreestanding -fno-builtin -O2 \
  -I. -c win32_caller.c -o win32_caller.obj
lld-link /entry:start /subsystem:console /nodefaultlib /machine:x86 \
  /out:win32_caller.exe win32_caller.obj net.lib ws2_32.lib kernel32.lib
```

## Native verification

Run `bash tests/test_i386_net.sh` for the module checks and Linux C caller.
`bash tests/windows/stage.sh` builds the Win32 DLL and caller under
`build/windows/i386-net/`. Copy the entire `build/windows` directory to
Windows and run `run.ps1` from there to exercise the native suite.
