// std/abi/window.asm — Layer 0: Platform-Neutral Desktop Window, Event FIFO, CSD & Blur ABI
// Targets: all 6 profiles (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
//
// Canonical layouts shared across Linux (Wayland/X11), Windows (Win32/DWM), and macOS (AppKit/Cocoa).
// Every public API taking these types fits <= 4 GP arguments for portable win64_x64 compatibility.

// ---- Return Status Codes (i64) ----
WIN_OK           = 0
WIN_EINVAL       = -1           // null pointer, bad dimensions/stride, unknown op
WIN_EUNSUPPORTED = -2           // unsupported on active platform/backend (e.g. win_poll_fd on Win32/macOS)
WIN_ECLOSED      = -3           // window is closed / not opened
WIN_EAGAIN       = -4           // stale or absent interactive trigger / retry
WIN_EIO          = -5           // OS/compositor I/O failure
WIN_ENOMEM       = -6           // insufficient backend storage or OS allocation failure

// ---- Backend Identifiers (Window.backend_id) ----
WIN_BACKEND_NONE       = 0
WIN_BACKEND_WAYLAND    = 1
WIN_BACKEND_X11        = 2
WIN_BACKEND_WIN32      = 3
WIN_BACKEND_MACOS      = 4

// ---- InputEvent.kind (canonical, matches Rotom src/abi.asm) ----
EV_NONE           = 0
EV_KEY            = 1           // a=evdev_key, b=mods, c=unicode_scalar_or_0, d=0; flags=EVF_*
EV_POINTER_MOTION = 2           // a=x_px, b=y_px, c=0, d=mods (top-left client coords)
EV_POINTER_BUTTON = 3           // a=x_px, b=y_px, c=button(1=L,2=M,3=R), d=mods; flags=EVF_PRESS|RELEASE
EV_POINTER_AXIS   = 4           // a=dy_steps, b=dx_steps, c=0, d=mods (signed, +down/+right)
EV_RESIZE         = 5           // a=width_px, b=height_px, c=backing_scale(0=unknown), d=0
EV_FOCUS          = 6           // flags=1 focused / 0 unfocused
EV_CLOSE          = 7           // user requested close (does NOT auto-destroy)
EV_EXPOSE         = 8           // redraw requested
EV_STATE          = 9           // flags=complete new WIN_STATE_* mask
EV_TEXT           = 10          // a=unicode_scalar, b=mods (committed text / IME)

// ---- InputEvent.flags ----
EVF_PRESS         = 1 << 0
EVF_RELEASE       = 1 << 1
EVF_REPEAT        = 1 << 2

// ---- Keyboard Modifiers (MOD_*) ----
MOD_SHIFT         = 1 << 0
MOD_CAPS          = 1 << 1
MOD_CTRL          = 1 << 2
MOD_ALT           = 1 << 3
MOD_SUPER         = 1 << 4

// ---- Window State Bitmask (win_state() & EV_STATE) ----
WIN_STATE_MAXIMIZED       = 1 << 0
WIN_STATE_FULLSCREEN      = 1 << 1
WIN_STATE_TILED           = 1 << 2
WIN_STATE_FOCUSED         = 1 << 3
WIN_STATE_CSD             = 1 << 4
WIN_STATE_MINIMIZED       = 1 << 5
WIN_STATE_CLOSE_REQUESTED = 1 << 6

// ---- Window Operations (win_op(win, op, arg)) ----
WIN_OP_START_MOVE   = 1         // interactive drag move (arg unused)
WIN_OP_START_RESIZE = 2         // interactive resize (arg = EDGE_*)
WIN_OP_MINIMIZE     = 3         // minimize/iconize window
WIN_OP_TOGGLE_MAX   = 4         // toggle maximized <-> restored
WIN_OP_SET_CURSOR   = 5         // set cursor shape (arg = CURSOR_SHAPE_*)

// ---- Interactive Resize Edges (matches Wayland xdg_toplevel_resize_edge bitmask!) ----
EDGE_NONE         = 0
EDGE_TOP          = 1
EDGE_BOTTOM       = 2
EDGE_LEFT         = 4
EDGE_TOP_LEFT     = 5
EDGE_BOTTOM_LEFT  = 6
EDGE_RIGHT        = 8
EDGE_TOP_RIGHT    = 9
EDGE_BOTTOM_RIGHT = 10

// ---- CSD Hit-Test Regions (returned by win_csd_hit_test) ----
// Values 1..10 directly equal EDGE_* so callers can pass resize hits straight to WIN_OP_START_RESIZE!
WIN_HIT_NONE      = 0
WIN_HIT_CLIENT    = 16
WIN_HIT_CAPTION   = 17

// ---- Portable Cursor Shapes (WIN_OP_SET_CURSOR arg) ----
CURSOR_SHAPE_DEFAULT = 0
CURSOR_SHAPE_TEXT    = 1
CURSOR_SHAPE_POINTER = 2
CURSOR_SHAPE_EW      = 3
CURSOR_SHAPE_NS      = 4
CURSOR_SHAPE_NWSE    = 5
CURSOR_SHAPE_NESW    = 6
CURSOR_SHAPE_COUNT   = 7

// ---- Requested Backdrop Blur Mode (WinConfig.backdrop) ----
WIN_BLUR_NONE     = 0
WIN_BLUR_ACRYLIC  = 1           // Win11 DWMSBT_TRANSIENTWINDOW / macOS HUDWindow / Wayland blur
WIN_BLUR_MICA     = 2           // Win11 DWMSBT_MAINWINDOW / macOS UnderWindowBackground
WIN_BLUR_TABBED   = 3           // Win11 DWMSBT_TABBEDWINDOW / macOS Sidebar

// ---- Window Creation Config Flags (WinConfig.flags) ----
WIN_CFG_SSD          = 1 << 0   // prefer server-side decorations instead of CSD
WIN_CFG_HIDDEN       = 1 << 1   // create initially hidden
WIN_CFG_DARK_MODE    = 1 << 2   // request dark chrome / titlebar
WIN_CFG_ALLOW_LEGACY = 1 << 3   // Linux x64: allow degraded fallback over legacy linux_window.asm

// ---- Present Flags (win_present flags arg) ----
WIN_PRESENT_DEFAULT  = 0
WIN_PRESENT_OPAQUE   = 1 << 0   // hint: surface alpha is 0xFF everywhere (allows XRGB fast-path)

// ---- Canonical 32-Byte Ordered Input Event ----
struct InputEvent, layout=c
    kind:    u32                // +0  EV_*
    flags:   u32                // +4  EVF_* or WIN_STATE_* or focus 0/1
    a:       i32                // +8
    b:       i32                // +12
    c:       i32                // +16
    d:       i32                // +20
    time_ms: u64                // +24 monotonic ms
end
assert InputEvent.SIZE == 32
assert InputEvent.kind == 0
assert InputEvent.flags == 4
assert InputEvent.a == 8
assert InputEvent.b == 12
assert InputEvent.c == 16
assert InputEvent.d == 20
assert InputEvent.time_ms == 24

// ---- Fixed-Capacity Power-of-2 Ordered Event FIFO (2064 bytes, 64 usable slots) ----
WIN_EVQ_CAP  = 64
WIN_EVQ_MASK = 63

struct WinEventQueue, layout=c
    head:       u32             // +0  wrapping u32 write counter (producer)
    tail:       u32             // +4  wrapping u32 read counter (consumer)
    mask:       u32             // +8  WIN_EVQ_MASK (63)
    drop_count: u32             // +12 saturating overflow counter
    events:     u8[2048]        // +16..2063 (64 * 32B InputEvent)
end
assert WinEventQueue.SIZE == 2064
assert WinEventQueue.head == 0
assert WinEventQueue.tail == 4
assert WinEventQueue.mask == 8
assert WinEventQueue.drop_count == 12
assert WinEventQueue.events == 16

// ---- Canonical Premultiplied 0xAARRGGBB Software Surface (32 bytes) ----
// Pixel format: little-endian u32 = 0xAARRGGBB (memory bytes B, G, R, A), top-down scanlines.
struct Surface, layout=c
    pixels:       u64           // +0  pointer to top-left pixel (4-byte aligned)
    width:        u32           // +8  width in pixels (> 0)
    height:       u32           // +12 height in pixels (> 0)
    stride_bytes: u32           // +16 row stride in bytes (>= width * 4, multiple of 4)
    _reserved:    u32           // +20 must be 0
    byte_len:     u64           // +24 backing buffer length in bytes
end
assert Surface.SIZE == 32
assert Surface.pixels == 0
assert Surface.width == 8
assert Surface.height == 12
assert Surface.stride_bytes == 16
assert Surface.byte_len == 24

// ---- Optional Damage Rectangle (16 bytes) ----
struct DamageRect, layout=c
    x: i32                      // +0
    y: i32                      // +4
    w: i32                      // +8
    h: i32                      // +12
end
assert DamageRect.SIZE == 16

// ---- Caller-Supplied Window Creation Configuration (48 bytes) ----
struct WinConfig, layout=c
    size:          u32          // +0  must be WinConfig.SIZE (48)
    flags:         u32          // +4  WIN_CFG_*
    width:         u32          // +8  initial client width in pixels (> 0)
    height:        u32          // +12 initial client height in pixels (> 0)
    title_utf8_z:  u64          // +16 NUL-terminated UTF-8 title (nullable)
    app_id_utf8_z: u64          // +24 NUL-terminated UTF-8 app_id / class (nullable)
    platform_ctx:  u64          // +32 Linux: envp; Win32: Win32CsdProcs*; macOS: DarwinProcs*
    backdrop:      u32          // +40 WIN_BLUR_*
    titlebar_h:    u32          // +44 CSD titlebar height hint in pixels (0 = default 36px)
end
assert WinConfig.SIZE == 48
assert WinConfig.flags == 4
assert WinConfig.width == 8
assert WinConfig.height == 12
assert WinConfig.title_utf8_z == 16
assert WinConfig.platform_ctx == 32
assert WinConfig.backdrop == 40
assert WinConfig.titlebar_h == 44

// ---- Caller-Owned Unified Window Handle (48 bytes) ----
// Caller supplies stable backend_storage (sized >= WIN_BACKEND_BYTES) before win_open().
struct Window, layout=c
    backend_storage: u64        // +0  caller-owned backend storage pointer
    backend_bytes:   u64        // +8  capacity of backend_storage in bytes
    queue_ptr:       u64        // +16 caller-owned WinEventQueue*
    client_w:        u32        // +24 current client width in pixels
    client_h:        u32        // +28 current client height in pixels
    state:           u32        // +32 current WIN_STATE_* bitmask
    backend_id:      u32        // +36 WIN_BACKEND_*
    blur_active:     u32        // +40 1 if native backdrop blur is active & usable, else 0
    cfg_flags:       u32        // +44 saved WIN_CFG_* flags
end
assert Window.SIZE == 48
assert Window.backend_storage == 0
assert Window.backend_bytes == 8
assert Window.queue_ptr == 16
assert Window.client_w == 24
assert Window.client_h == 28
assert Window.state == 32
assert Window.backend_id == 36
assert Window.blur_active == 40
assert Window.cfg_flags == 44
