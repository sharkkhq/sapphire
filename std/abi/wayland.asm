// std/abi/wayland.asm — Layer 0: Wayland 1.x & xdg-shell Binary Wire Protocol Constants (0 bytes emitted)
// Dependencies: none (dual-arch, verified against /usr/share/wayland/wayland.xml & xdg-shell.xml)

module_version 1, 0, 0

// ---- Wayland Wire Message Header (8 bytes, little-endian) ----
// word0 = object_id (u32)
// word1 = (size_bytes << 16) | opcode  (size_bytes includes 8B header, always 4B aligned)

// ---- Static Initial Client Object IDs (subsequent IDs allocated strictly monotonically) ----
WL_ID_DISPLAY    = 1
WL_ID_REGISTRY   = 2
WL_ID_SYNC_CB    = 3
WL_ID_COMPOSITOR = 4
WL_ID_SHM        = 5
WL_ID_XDG_WM     = 6
WL_ID_SURFACE    = 7
WL_ID_XDG_SURF   = 8
WL_ID_TOPLEVEL   = 9
WL_ID_SHM_POOL   = 10
WL_ID_BUFFER0    = 11
WL_ID_BUFFER1    = 12
WL_ID_FIRST_DYN  = 13           // dynamic IDs for optional wl_seat, wl_keyboard, wl_pointer, region, decor, buffers

// ---- wl_compositor & wl_region ----
WL_COMPOSITOR_REQ_CREATE_SURFACE = 0
WL_COMPOSITOR_REQ_CREATE_REGION  = 1
WL_REGION_REQ_DESTROY            = 0
WL_REGION_REQ_ADD                = 1

// ---- wl_surface extra requests ----
WL_SURFACE_REQ_SET_OPAQUE_REGION = 4

// ---- xdg_surface & xdg_toplevel extra requests ----
XDG_SURFACE_REQ_SET_WINDOW_GEOMETRY = 3
XDG_TOPLEVEL_REQ_MOVE               = 5
XDG_TOPLEVEL_REQ_RESIZE             = 6
XDG_TOPLEVEL_REQ_SET_MAX_SIZE       = 7
XDG_TOPLEVEL_REQ_SET_MIN_SIZE       = 8
XDG_TOPLEVEL_REQ_SET_MAXIMIZED      = 9
XDG_TOPLEVEL_REQ_UNSET_MAXIMIZED    = 10
XDG_TOPLEVEL_REQ_SET_FULLSCREEN     = 11
XDG_TOPLEVEL_REQ_UNSET_FULLSCREEN   = 12
XDG_TOPLEVEL_REQ_SET_MINIMIZED      = 13

// ---- xdg_toplevel resize edges ----
XDG_TOPLEVEL_RESIZE_EDGE_NONE         = 0
XDG_TOPLEVEL_RESIZE_EDGE_TOP          = 1
XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM       = 2
XDG_TOPLEVEL_RESIZE_EDGE_LEFT         = 4
XDG_TOPLEVEL_RESIZE_EDGE_TOP_LEFT     = 5
XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_LEFT  = 6
XDG_TOPLEVEL_RESIZE_EDGE_RIGHT        = 8
XDG_TOPLEVEL_RESIZE_EDGE_TOP_RIGHT    = 9
XDG_TOPLEVEL_RESIZE_EDGE_BOTTOM_RIGHT = 10

// ---- xdg_toplevel.configure state enum ----
XDG_TOPLEVEL_STATE_MAXIMIZED    = 1
XDG_TOPLEVEL_STATE_FULLSCREEN   = 2
XDG_TOPLEVEL_STATE_RESIZING     = 3
XDG_TOPLEVEL_STATE_ACTIVATED    = 4
XDG_TOPLEVEL_STATE_TILED_LEFT   = 5
XDG_TOPLEVEL_STATE_TILED_RIGHT  = 6
XDG_TOPLEVEL_STATE_TILED_TOP    = 7
XDG_TOPLEVEL_STATE_TILED_BOTTOM = 8

// ---- zxdg_decoration_manager_v1 & zxdg_toplevel_decoration_v1 ----
ZXDG_DECOR_MGR_REQ_DESTROY          = 0
ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL     = 1
ZXDG_TOPLEVEL_DECOR_REQ_DESTROY     = 0
ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE    = 1
ZXDG_TOPLEVEL_DECOR_EV_CONFIGURE    = 0
ZXDG_TOPLEVEL_DECOR_MODE_CLIENT     = 1
ZXDG_TOPLEVEL_DECOR_MODE_SERVER     = 2

// ---- wp_cursor_shape_manager_v1 & wp_cursor_shape_device_v1 ----
WP_CURSOR_SHAPE_MGR_REQ_DESTROY     = 0
WP_CURSOR_SHAPE_MGR_REQ_GET_POINTER = 1
WP_CURSOR_SHAPE_DEV_REQ_DESTROY     = 0
WP_CURSOR_SHAPE_DEV_REQ_SET_SHAPE   = 1

WP_CURSOR_SHAPE_DEFAULT        = 1
WP_CURSOR_SHAPE_CONTEXT_MENU   = 2
WP_CURSOR_SHAPE_HELP           = 3
WP_CURSOR_SHAPE_POINTER        = 4
WP_CURSOR_SHAPE_PROGRESS       = 5
WP_CURSOR_SHAPE_WAIT           = 6
WP_CURSOR_SHAPE_CELL           = 7
WP_CURSOR_SHAPE_CROSSHAIR      = 8
WP_CURSOR_SHAPE_TEXT           = 9
WP_CURSOR_SHAPE_VERTICAL_TEXT  = 10
WP_CURSOR_SHAPE_ALIAS          = 11
WP_CURSOR_SHAPE_COPY           = 12
WP_CURSOR_SHAPE_MOVE           = 13
WP_CURSOR_SHAPE_NO_DROP        = 14
WP_CURSOR_SHAPE_NOT_ALLOWED    = 15
WP_CURSOR_SHAPE_GRAB           = 16
WP_CURSOR_SHAPE_GRABBING       = 17
WP_CURSOR_SHAPE_E_RESIZE       = 18
WP_CURSOR_SHAPE_N_RESIZE       = 19
WP_CURSOR_SHAPE_NE_RESIZE      = 20
WP_CURSOR_SHAPE_NW_RESIZE      = 21
WP_CURSOR_SHAPE_S_RESIZE       = 22
WP_CURSOR_SHAPE_SE_RESIZE      = 23
WP_CURSOR_SHAPE_SW_RESIZE      = 24
WP_CURSOR_SHAPE_W_RESIZE       = 25
WP_CURSOR_SHAPE_EW_RESIZE      = 26
WP_CURSOR_SHAPE_NS_RESIZE      = 27
WP_CURSOR_SHAPE_NESW_RESIZE    = 28
WP_CURSOR_SHAPE_NWSE_RESIZE    = 29
WP_CURSOR_SHAPE_COL_RESIZE     = 30
WP_CURSOR_SHAPE_ROW_RESIZE     = 31
WP_CURSOR_SHAPE_ALL_SCROLL     = 32
WP_CURSOR_SHAPE_ZOOM_IN        = 33
WP_CURSOR_SHAPE_ZOOM_OUT       = 34

// ---- org_kde_kwin_blur_manager & org_kde_kwin_blur ----
KDE_BLUR_MGR_REQ_CREATE        = 0
KDE_BLUR_MGR_REQ_UNSET         = 1
KDE_BLUR_REQ_COMMIT            = 0
KDE_BLUR_REQ_SET_REGION        = 1
KDE_BLUR_REQ_RELEASE           = 2

// ---- wl_display (id=1) ----
WL_DISPLAY_REQ_SYNC         = 0
WL_DISPLAY_REQ_GET_REGISTRY = 1
WL_DISPLAY_EV_ERROR         = 0
WL_DISPLAY_EV_DELETE_ID     = 1

// ---- wl_registry ----
WL_REGISTRY_REQ_BIND        = 0
WL_REGISTRY_EV_GLOBAL       = 0
WL_REGISTRY_EV_GLOBAL_REM   = 1

// ---- wl_callback ----
WL_CALLBACK_EV_DONE         = 0

// ---- wl_compositor ----
// (WL_COMPOSITOR_REQ_CREATE_SURFACE / CREATE_REGION defined above)

// ---- wl_shm & wl_shm_pool & wl_buffer ----
WL_SHM_REQ_CREATE_POOL      = 0
WL_SHM_POOL_REQ_CREATE_BUF  = 0
WL_SHM_POOL_REQ_DESTROY     = 1
WL_BUFFER_REQ_DESTROY       = 0
WL_BUFFER_EV_RELEASE        = 0

WL_SHM_FORMAT_ARGB8888      = 0
WL_SHM_FORMAT_XRGB8888      = 1

// ---- wl_surface ----
WL_SURFACE_REQ_DESTROY      = 0
WL_SURFACE_REQ_ATTACH       = 1
WL_SURFACE_REQ_DAMAGE       = 2
WL_SURFACE_REQ_FRAME        = 3
WL_SURFACE_REQ_COMMIT       = 6

// ---- xdg_wm_base / xdg_surface / xdg_toplevel ----
XDG_WM_BASE_REQ_DESTROY         = 0
XDG_WM_BASE_REQ_GET_XDG_SURFACE = 2
XDG_WM_BASE_REQ_PONG            = 3
XDG_WM_BASE_EV_PING             = 0

XDG_SURFACE_REQ_DESTROY         = 0
XDG_SURFACE_REQ_GET_TOPLEVEL    = 1
XDG_SURFACE_REQ_ACK_CONFIGURE   = 4
XDG_SURFACE_EV_CONFIGURE        = 0

XDG_TOPLEVEL_REQ_DESTROY        = 0
XDG_TOPLEVEL_REQ_SET_TITLE      = 2
XDG_TOPLEVEL_REQ_SET_APP_ID     = 3
XDG_TOPLEVEL_EV_CONFIGURE       = 0
XDG_TOPLEVEL_EV_CLOSE           = 1

// ---- zwp_linux_dmabuf_v1 & zwp_linux_buffer_params_v1 ----
ZWP_DMABUF_REQ_DESTROY          = 0
ZWP_DMABUF_REQ_CREATE_PARAMS    = 1
ZWP_PARAMS_REQ_DESTROY          = 0
ZWP_PARAMS_REQ_ADD              = 1
ZWP_PARAMS_REQ_CREATE           = 2
ZWP_PARAMS_REQ_CREATE_IMMED     = 3

// ---- wl_seat / wl_pointer / wl_keyboard ----
WL_SEAT_REQ_GET_POINTER     = 0
WL_SEAT_REQ_GET_KEYBOARD    = 1
WL_SEAT_REQ_RELEASE         = 3
WL_SEAT_EV_CAPABILITIES     = 0
WL_SEAT_CAP_POINTER         = 1
WL_SEAT_CAP_KEYBOARD        = 2

WL_POINTER_REQ_SET_CURSOR   = 0
WL_POINTER_REQ_RELEASE      = 1
WL_POINTER_EV_ENTER         = 0
WL_POINTER_EV_LEAVE         = 1
WL_POINTER_EV_MOTION        = 2
WL_POINTER_EV_BUTTON        = 3
WL_POINTER_EV_AXIS          = 4
WL_POINTER_EV_FRAME         = 5
WL_POINTER_EV_AXIS_VALUE120 = 8
WL_POINTER_AXIS_VERTICAL    = 0
WL_POINTER_AXIS_HORIZONTAL  = 1

WL_KEYBOARD_REQ_RELEASE     = 0
WL_KEYBOARD_EV_KEYMAP       = 0
WL_KEYBOARD_EV_ENTER        = 1
WL_KEYBOARD_EV_LEAVE        = 2
WL_KEYBOARD_EV_KEY          = 3
WL_KEYBOARD_EV_MODIFIERS    = 4
WL_KEYBOARD_EV_REPEAT_INFO  = 5
WL_KEYBOARD_KEYMAP_NO_MAP   = 0
WL_KEYBOARD_KEYMAP_XKB_V1   = 1

// ---- Linux evdev keycodes & mouse buttons (matches Wayland wl_keyboard.key & X11 keycode-8!) ----
LINUX_KEY_ESC   = 1
LINUX_KEY_1     = 2
LINUX_KEY_2     = 3
LINUX_KEY_3     = 4
LINUX_KEY_4     = 5
LINUX_KEY_5     = 6
LINUX_KEY_Q     = 16
LINUX_KEY_W     = 17
LINUX_KEY_E     = 18
LINUX_KEY_R     = 19
LINUX_KEY_A     = 30
LINUX_KEY_S     = 31
LINUX_KEY_D     = 32
LINUX_KEY_C     = 46
LINUX_KEY_V     = 47
LINUX_KEY_B     = 48
LINUX_KEY_M     = 50
LINUX_KEY_SPACE = 57
LINUX_KEY_UP    = 103
LINUX_KEY_LEFT  = 105
LINUX_KEY_RIGHT = 106
LINUX_KEY_DOWN  = 108

LINUX_BTN_LEFT   = 0x110
LINUX_BTN_RIGHT  = 0x111
LINUX_BTN_MIDDLE = 0x112

// ---- Shared Caller-Owned Linux Window Input State (288 bytes, matches WinInput layout!) ----
// key_down[256] starts at offset 32 (indexed by Linux evdev keycode 0..255).
struct LinuxInput
	quit_req:      u32          // +0   nonzero when Escape pressed or WM close requested
	resized:       u32          // +4   set to 1 on configure/resize event
	client_w:      u32          // +8   latest client width
	client_h:      u32          // +12  latest client height
	mouse_x:       i32          // +16  pointer X in window pixels
	mouse_y:       i32          // +20  pointer Y in window pixels
	mouse_buttons: u32          // +24  bit 0 = LMB, bit 1 = RMB, bit 2 = MMB
	_pad0:         u32          // +28
	key_down:      u8[256]      // +32..287 (1 byte per Linux evdev keycode)
end
assert LinuxInput.SIZE == 288
assert LinuxInput.key_down == 32

// ---- Desktop Windowing Configuration Flags (passed to win_set_config / wl_set_config / x11_set_config) ----
WIN_CFG_NO_ESC_QUIT   = 1 << 0   // Escape is delivered as a normal key event (does not set quit_req)
WIN_CFG_ALPHA         = 1 << 1   // Request premultiplied ARGB8888 transparency (null opaque region / X11 32-bit visual)
WIN_CFG_CSD           = 1 << 2   // Client-side decorations (ZXDG_TOPLEVEL_DECOR_MODE_CLIENT / _MOTIF_WM_HINTS borderless)
WIN_CFG_BLUR          = 1 << 3   // Request backdrop blur (org_kde_kwin_blur / _KDE_NET_WM_BLUR_BEHIND_REGION)
WIN_CFG_DEFERRED_ACK  = 1 << 4   // Defer xdg_surface.ack_configure until explicit ACK_CONFIGURE or resize
WIN_CFG_MAXIMIZED     = 1 << 5   // Request initial xdg_toplevel.set_maximized before first wl_surface.commit
WIN_CFG_LOGICAL_SIZE  = 1 << 6   // Initial dimensions are logical points
WIN_CFG_DESKTOP       = WIN_CFG_NO_ESC_QUIT | WIN_CFG_ALPHA | WIN_CFG_CSD | WIN_CFG_BLUR

// ---- Live Window State Bitmask (returned by win_state / wl_state / x11_state) ----
WIN_STATE_ACTIVATED   = 1 << 0
WIN_STATE_MAXIMIZED   = 1 << 1
WIN_STATE_FULLSCREEN  = 1 << 2
WIN_STATE_RESIZING    = 1 << 3
WIN_STATE_FOCUSED     = 1 << 4
WIN_STATE_ALPHA       = 1 << 5
WIN_STATE_CSD         = 1 << 6
WIN_STATE_BLUR        = 1 << 7
WIN_STATE_TILED_L     = 1 << 8
WIN_STATE_TILED_R     = 1 << 9
WIN_STATE_TILED_T     = 1 << 10
WIN_STATE_TILED_B     = 1 << 11

// ---- Unified Window Operations (win_op / wl_op / x11_op) ----
WIN_OP_MOVE           = 1        // interactive move (uses latest button press serial/root pos)
WIN_OP_RESIZE         = 2        // arg0 = XDG_TOPLEVEL_RESIZE_EDGE_* (1..10)
WIN_OP_MINIMIZE       = 3
WIN_OP_MAXIMIZE       = 4        // arg0 = 1 (set), 0 (unset), 2 (toggle)
WIN_OP_FULLSCREEN     = 5        // arg0 = 1 (set), 0 (unset), 2 (toggle)
WIN_OP_SET_CURSOR     = 6        // arg0 = WP_CURSOR_SHAPE_*
WIN_OP_SET_BLUR       = 7        // arg0 = 1 (enable), 0 (disable)
WIN_OP_SET_TITLE      = 8        // arg0 = title_cstr
WIN_OP_SET_MIN_SIZE   = 9        // arg0 = min_w, arg1 = min_h
WIN_OP_ACK_CONFIGURE  = 10       // ack pending Wayland xdg_surface.configure serial

// ---- Ordered Desktop InputEvent FIFO Types & Struct (24 bytes, layout=c) ----
WIN_EV_NONE           = 0
WIN_EV_KEY            = 1        // code=evdev, val=1(down)/0(up)/2(repeat), mods=modmask, time=ms
WIN_EV_BUTTON         = 2        // code=btn_bit(1/2/4) or raw, val=1(down)/0(up), aux=x/y in x/y? -> mods=mods, time=ms
WIN_EV_MOTION         = 3        // val=x, aux=y, mods=mods, time=ms
WIN_EV_SCROLL         = 4        // code=axis(0=vert,1=horiz), val=signed_delta (24.8 fixed on WL, +/-256 step on X11)
WIN_EV_ENTER          = 5        // val=x, aux=y, time=serial
WIN_EV_LEAVE          = 6        // time=serial
WIN_EV_FOCUS          = 7        // val=1(in)/0(out)
WIN_EV_CONFIGURE      = 8        // val=w, aux=h, code=WIN_STATE_*
WIN_EV_CLOSE          = 9
WIN_EV_EXPOSE         = 10       // val=w, aux=h
WIN_EV_KEYMAP         = 11       // code=format, val=size_bytes
WIN_EV_REPEAT_INFO    = 12       // val=rate, aux=delay
WIN_EV_MODIFIERS      = 13       // mods=depressed, code=latched, val=locked, aux=group

WIN_EV_FIFO_CAP       = 64
WIN_EV_FIFO_MASK      = 63

struct InputEvent, layout=c
	type:  u32                   // +0  WIN_EV_*
	code:  u32                   // +4  key/button/axis/format/state
	val:   i32                   // +8  press/delta/x/w/locked/rate
	aux:   i32                   // +12 y/h/group/delay
	mods:  u32                   // +16 modifier mask
	time:  u32                   // +20 timestamp ms or serial
end
assert InputEvent.SIZE == 24
assert InputEvent.ALIGN == 4
assert InputEvent.type == 0
assert InputEvent.code == 4
assert InputEvent.val == 8
assert InputEvent.aux == 12
assert InputEvent.mods == 16
assert InputEvent.time == 20
