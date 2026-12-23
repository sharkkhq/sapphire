// std/abi/window.asm — Layer 0: Platform-Neutral Desktop Window, Event FIFO, CSD & Blur ABI
// Targets: all 6 profiles (sysv_x64, aapcs64, win64_x64, win64_a64, darwin_x64, darwin_a64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
//
// Canonical layouts shared across Linux (Wayland/X11), Windows (Win32/DWM), and macOS (AppKit/Cocoa).
// Every public API taking these types fits <= 4 GP arguments for portable win64_x64 compatibility.

module_version 1, 0, 0

// ---- Return Status Codes (i64) ----
WIN_OK           = 0            // advise:ignore prefix-stutter
WIN_EINVAL       = -1           // advise:ignore prefix-stutter
WIN_EUNSUPPORTED = -2           // advise:ignore prefix-stutter
WIN_ECLOSED      = -3           // advise:ignore prefix-stutter
WIN_EAGAIN       = -4           // advise:ignore prefix-stutter
WIN_EIO          = -5           // advise:ignore prefix-stutter
WIN_ENOMEM       = -6           // advise:ignore prefix-stutter

// ---- Backend Identifiers (Window.backend_id) ----
WIN_BACKEND_NONE       = 0      // advise:ignore prefix-stutter enum-opportunity
WIN_BACKEND_WAYLAND    = 1      // advise:ignore prefix-stutter
WIN_BACKEND_X11        = 2      // advise:ignore prefix-stutter
WIN_BACKEND_WIN32      = 3      // advise:ignore prefix-stutter
WIN_BACKEND_MACOS      = 4      // advise:ignore prefix-stutter

// ---- InputEvent.kind (canonical, matches Rotom src/abi.asm) ----
EV_NONE           = 0           // advise:ignore enum-opportunity
EV_KEY            = 1           // a=evdev_key, b=mods, c=unicode_scalar_or_0, d=0; flags=EVF_*
EV_POINTER_MOTION = 2           // a=x_px, b=y_px, c=0(or signed dx if EVF_RELATIVE), d=mods(or signed dy if EVF_RELATIVE)
EV_POINTER_BUTTON = 3           // a=x_px, b=y_px, c=button(1=L,2=M,3=R,4=Back,5=Forward), d=mods; flags=EVF_PRESS|RELEASE
EV_POINTER_AXIS   = 4           // a=dy_120, b=dx_120, c=0, d=mods (signed, +down/+right, 120 = 1 detent)
EV_RESIZE         = 5           // a=width_px, b=height_px, c=backing_scale_q8(256=1.0x, 0=unknown), d=0
EV_FOCUS          = 6           // flags=1 focused / 0 unfocused
EV_CLOSE          = 7           // user requested close (does NOT auto-destroy)
EV_EXPOSE         = 8           // redraw requested
EV_STATE          = 9           // flags=complete new WIN_STATE_* mask
EV_TEXT           = 10          // a=unicode_scalar, b=mods (committed text / IME)
EV_POINTER_LEAVE  = 11          // pointer exited client surface
EV_APPEARANCE     = 12          // system light/dark theme or accent color changed
EV_IME_PREEDIT    = 13          // a=cursor_start_bytes, b=cursor_end_bytes, c=utf8_len, d=0
EV_DROP_FILES     = 14          // a=x_px, b=y_px, c=file_count, d=total_bytes (query via drop_paths)

// ---- InputEvent.flags ----
EVF_PRESS         = 1 << 0
EVF_RELEASE       = 1 << 1
EVF_REPEAT        = 1 << 2
EVF_RELATIVE      = 1 << 3      // EV_POINTER_MOTION carries signed relative dx, dy in c, d

// ---- Pointer Buttons (EV_POINTER_BUTTON.c) ----
BTN_LEFT          = 1           // advise:ignore enum-opportunity
BTN_MIDDLE        = 2
BTN_RIGHT         = 3
BTN_BACK          = 4           // X1 / side back button
BTN_FORWARD       = 5           // X2 / side forward button

// ---- HiDPI Backing Scale Fixed-Point Unit (Q24.8: 256 = 1.0x, 384 = 1.5x, 512 = 2.0x) ----
WIN_SCALE_1X      = 256         // advise:ignore prefix-stutter

// ---- Keyboard Modifiers (MOD_*) ----
MOD_SHIFT         = 1 << 0
MOD_CAPS          = 1 << 1
MOD_CTRL          = 1 << 2
MOD_ALT           = 1 << 3
MOD_SUPER         = 1 << 4

// ---- Window State Bitmask (win_state() & EV_STATE) ----
WIN_STATE_MAXIMIZED       = 1 << 0  // advise:ignore prefix-stutter
WIN_STATE_FULLSCREEN      = 1 << 1  // advise:ignore prefix-stutter
WIN_STATE_TILED           = 1 << 2  // advise:ignore prefix-stutter
WIN_STATE_FOCUSED         = 1 << 3  // advise:ignore prefix-stutter
WIN_STATE_CSD             = 1 << 4  // advise:ignore prefix-stutter
WIN_STATE_MINIMIZED       = 1 << 5  // advise:ignore prefix-stutter
WIN_STATE_CLOSE_REQUESTED = 1 << 6  // advise:ignore prefix-stutter

// ---- Window Operations (win_op(win, op, arg)) ----
WIN_OP_START_MOVE        = 1    // advise:ignore prefix-stutter enum-opportunity
WIN_OP_START_RESIZE      = 2    // advise:ignore prefix-stutter
WIN_OP_MINIMIZE          = 3    // advise:ignore prefix-stutter
WIN_OP_TOGGLE_MAX        = 4    // advise:ignore prefix-stutter
WIN_OP_SET_CURSOR        = 5    // advise:ignore prefix-stutter
WIN_OP_TOGGLE_FULLSCREEN = 6    // advise:ignore prefix-stutter
WIN_OP_SET_CURSOR_MODE   = 7    // advise:ignore prefix-stutter
WIN_OP_WARP_POINTER      = 8    // advise:ignore prefix-stutter
WIN_OP_SET_CURSOR_IMAGE  = 9    // advise:ignore prefix-stutter (arg = *const WinCursorImage or 0 to revert)
WIN_OP_SET_SIZE          = 10   // advise:ignore prefix-stutter (arg = (h << 32) | w; client size in px)
WIN_OP_SET_CAPTURE       = 11   // advise:ignore prefix-stutter (arg = 1 capture, 0 release)
WIN_OP_SET_IME_RECT      = 12   // advise:ignore prefix-stutter (arg = *const DamageRect caret anchor)

// ---- Pointer Cursor Modes (WIN_OP_SET_CURSOR_MODE arg) ----
CURSOR_MODE_NORMAL = 0          // advise:ignore enum-opportunity
CURSOR_MODE_HIDDEN = 1          // hidden while over client area
CURSOR_MODE_LOCKED = 2          // hidden & confined/locked; delivers EVF_RELATIVE motion deltas
CURSOR_MODE_COUNT  = 3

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
WIN_HIT_NONE      = 0           // advise:ignore prefix-stutter
WIN_HIT_CLIENT    = 16          // advise:ignore prefix-stutter
WIN_HIT_CAPTION   = 17          // advise:ignore prefix-stutter

// ---- Portable Cursor Shapes (WIN_OP_SET_CURSOR arg; all 24 standard CSS cursor keywords) ----
CURSOR_SHAPE_DEFAULT       = 0        // advise:ignore enum-opportunity
CURSOR_SHAPE_TEXT          = 1
CURSOR_SHAPE_POINTER       = 2
CURSOR_SHAPE_EW            = 3
CURSOR_SHAPE_NS            = 4
CURSOR_SHAPE_NWSE          = 5
CURSOR_SHAPE_NESW          = 6
CURSOR_SHAPE_CONTEXT_MENU  = 7
CURSOR_SHAPE_HELP          = 8
CURSOR_SHAPE_PROGRESS      = 9
CURSOR_SHAPE_WAIT          = 10
CURSOR_SHAPE_CELL          = 11
CURSOR_SHAPE_CROSSHAIR     = 12
CURSOR_SHAPE_VERTICAL_TEXT = 13
CURSOR_SHAPE_ALIAS         = 14
CURSOR_SHAPE_COPY          = 15
CURSOR_SHAPE_MOVE          = 16
CURSOR_SHAPE_NO_DROP       = 17
CURSOR_SHAPE_NOT_ALLOWED   = 18
CURSOR_SHAPE_GRAB          = 19
CURSOR_SHAPE_GRABBING      = 20
CURSOR_SHAPE_ALL_SCROLL    = 21
CURSOR_SHAPE_ZOOM_IN       = 22
CURSOR_SHAPE_ZOOM_OUT      = 23
CURSOR_SHAPE_COUNT         = 24
CURSOR_SHAPE_COL_RESIZE    = CURSOR_SHAPE_EW
CURSOR_SHAPE_ROW_RESIZE    = CURSOR_SHAPE_NS

// ---- System Appearance / Theme Preference (system_appearance + EV_APPEARANCE) ----
WIN_SCHEME_UNKNOWN = 0          // advise:ignore prefix-stutter enum-opportunity
WIN_SCHEME_DARK    = 1          // advise:ignore prefix-stutter
WIN_SCHEME_LIGHT   = 2          // advise:ignore prefix-stutter

struct WinAppearance, layout=c
	scheme:         u32         // +0  WIN_SCHEME_*
	accent_argb:    u32         // +4  0xAARRGGBB or 0 if unknown
	high_contrast:  u32         // +8  0 | 1
	reduced_motion: u32         // +12 0 | 1
end
assert WinAppearance.SIZE == 16
assert WinAppearance.scheme == 0
assert WinAppearance.accent_argb == 4
assert WinAppearance.high_contrast == 8
assert WinAppearance.reduced_motion == 12

// ---- Custom Hardware Cursor Image Descriptor (WIN_OP_SET_CURSOR_IMAGE arg) ----
// Pixels are premultiplied ARGB8888 (0xAARRGGBB = BGRA bytes on LE), matching Wayland & XRender natively.
struct WinCursorImage
	pixels: u64                 // +0  *const u32 premultiplied ARGB8888 (width * height * 4 bytes)
	width:  u32                 // +8  1..128
	height: u32                 // +12 1..128
	hot_x:  i32                 // +16 hotspot X (0..width-1)
	hot_y:  i32                 // +20 hotspot Y (0..height-1)
	_pad0:  u64                 // +24
end
assert WinCursorImage.SIZE == 32

// ---- Requested Backdrop Blur Mode (WinConfig.backdrop) ----
WIN_BLUR_NONE     = 0           // advise:ignore prefix-stutter enum-opportunity
WIN_BLUR_ACRYLIC  = 1           // advise:ignore prefix-stutter
WIN_BLUR_MICA     = 2           // advise:ignore prefix-stutter
WIN_BLUR_TABBED   = 3           // advise:ignore prefix-stutter

// ---- Window Creation Config Flags (WinConfig.flags) ----
WIN_CFG_SSD          = 1 << 0   // advise:ignore prefix-stutter
WIN_CFG_HIDDEN       = 1 << 1   // advise:ignore prefix-stutter
WIN_CFG_DARK_MODE    = 1 << 2   // advise:ignore prefix-stutter
WIN_CFG_ALLOW_LEGACY = 1 << 3   // advise:ignore prefix-stutter
WIN_CFG_NO_ESC_QUIT  = 1 << 4   // advise:ignore prefix-stutter
WIN_CFG_POPUP        = 1 << 5   // advise:ignore prefix-stutter (borderless floating popup window)

// ---- Present Flags (win_present flags arg) ----
WIN_PRESENT_DEFAULT  = 0        // advise:ignore prefix-stutter
WIN_PRESENT_OPAQUE   = 1 << 0   // advise:ignore prefix-stutter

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
WIN_EVQ_CAP  = 64               // advise:ignore prefix-stutter
WIN_EVQ_MASK = 63               // advise:ignore prefix-stutter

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

// ---- Native OS/WSI Handle Descriptor (32 bytes, populated by window.native_handle) ----
// Linux Wayland: backend_id=WIN_BACKEND_WAYLAND, display=wl_fd, window=wl_surface_id, extra=0
// Linux X11:     backend_id=WIN_BACKEND_X11,     display=x11_fd, window=X11 Window XID, extra=root_win
// Win32:         backend_id=WIN_BACKEND_WIN32,   display=HINSTANCE, window=HWND, extra=0
// macOS:         backend_id=WIN_BACKEND_MACOS,   display=NSWindow*, window=NSView*, extra=CALayer*
struct WinNativeHandle, layout=c
	backend_id: u32             // +0  WIN_BACKEND_*
	_pad0:      u32             // +4
	display:    u64             // +8  OS display / connection / HINSTANCE / NSWindow*
	window:     u64             // +16 OS surface / Window XID / HWND / NSView*
	extra:      u64             // +24 extra handle (root_win / CALayer* / 0)
end
assert WinNativeHandle.SIZE == 32
assert WinNativeHandle.backend_id == 0
assert WinNativeHandle.display == 8
assert WinNativeHandle.window == 16
assert WinNativeHandle.extra == 24

// ---- Floating Popup Window Specification (32 bytes, layout=c) ----
struct WinPopupSpec, layout=c
	parent_win: u64             // +0  *const Window parent handle (nullable)
	x:          i32             // +8  offset X relative to parent client origin (px)
	y:          i32             // +12 offset Y relative to parent client origin (px)
	width:      u32             // +16 popup width in pixels (> 0)
	height:     u32             // +20 popup height in pixels (> 0)
	flags:      u32             // +24 reserved (0)
	_pad0:      u32             // +28
end
assert WinPopupSpec.SIZE == 32
assert WinPopupSpec.parent_win == 0
assert WinPopupSpec.x == 8
assert WinPopupSpec.y == 12
assert WinPopupSpec.width == 16
assert WinPopupSpec.height == 20
assert WinPopupSpec.flags == 24
