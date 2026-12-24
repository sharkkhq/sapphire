// std/os/tun_types.asm — Shared ABI of the portable L3 TUN facade.
// No emitted regions. Zero OS imports.

module_version 1, 0, 0

// Normalized portable result codes. POSIX backends map their errno to these
// values; Windows maps Win32/Wintun errors to the same set.
OK             = 0
ERR_IO         = -5
ERR_CLOSED     = -9
ERR_AGAIN      = -11
ERR_NOMEM      = -12
ERR_ACCESS     = -13
ERR_STATE      = -16
ERR_NO_DEVICE  = -19
ERR_INVAL      = -22
ERR_RANGE      = -34
ERR_UNSUPPORTED = -38

// Caller-owned handle state. `STATE_OPEN` is a nonzero sentinel so a
// zero-initialized Tun is a closed handle.
STATE_CLOSED = 0
STATE_OPEN   = 0x54554E31

// Backend identifiers recorded in Tun.backend.
BACKEND_LINUX  = 1
BACKEND_DARWIN = 2
BACKEND_WINTUN = 3

// TunConfig.flags bits.
TUN_NONBLOCK = 1 << 0

// Public sizing limits.
TUN_NAME_MAX        = 63
TUN_MAX_PACKET      = 65535
TUN_DEFAULT_RING    = 0x400000

// IP version values returned by packet_family().
TUN_IPV4 = 4
TUN_IPV6 = 6

// Caller-owned open configuration. `name` and `tunnel_type` are UTF-8 byte
// slices; null pointers are allowed only with a zero length. On Linux and
// Darwin an empty name asks the kernel to choose the interface name. On
// Darwin a non-empty name must be "utun" or "utun<unit>". Windows requires a
// non-empty name for Wintun; `tunnel_type` defaults to "Sapphire" when empty.
// `ring_capacity` is the Wintun ring size (0 selects TUN_DEFAULT_RING) and is
// ignored on other backends.
struct TunConfig, layout=c
	name:            ptr             // +0
	tunnel_type:     ptr             // +8
	name_len:        u32             // +16
	tunnel_type_len: u32             // +20
	flags:           u32             // +24
	ring_capacity:   u32             // +28
end
assert TunConfig.SIZE == 32
assert TunConfig.ALIGN == 8
assert TunConfig.name == 0
assert TunConfig.tunnel_type == 8
assert TunConfig.name_len == 16
assert TunConfig.tunnel_type_len == 20
assert TunConfig.flags == 24
assert TunConfig.ring_capacity == 28

// Caller-owned TUN handle. Zero-initialize before the first open(). `handle`
// holds the POSIX fd or Wintun adapter, `session` and `event` hold Wintun
// session state, `name` is the NUL-terminated assigned interface name.
// `native` is backend-private storage (Linux/Darwin leave it zero; Windows
// keeps the resolved Wintun entry points). Caller must not mutate fields.
struct Tun, layout=c
	handle:    i64                  // +0
	session:   u64                  // +8
	event:     u64                  // +16
	name:      u8[64]               // +24
	flags:     u32                  // +88
	state:     u32                  // +92
	backend:   u32                  // +96
	reserved0: u32                  // +100
	native:    u64[12]              // +104
end
assert Tun.SIZE == 200
assert Tun.ALIGN == 8
assert Tun.handle == 0
assert Tun.session == 8
assert Tun.event == 16
assert Tun.name == 24
assert Tun.flags == 88
assert Tun.state == 92
assert Tun.backend == 96
assert Tun.reserved0 == 100
assert Tun.native == 104
