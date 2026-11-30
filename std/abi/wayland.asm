// std/abi/wayland.asm — Layer 0: Wayland 1.x & xdg-shell Binary Wire Protocol Constants (0 bytes emitted)
// Dependencies: none (dual-arch, verified against /usr/share/wayland/wayland.xml & xdg-shell.xml)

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
XDG_TOPLEVEL_REQ_SET_MAX_SIZE       = 7
XDG_TOPLEVEL_REQ_SET_MIN_SIZE       = 8

// ---- zxdg_decoration_manager_v1 & zxdg_toplevel_decoration_v1 ----
ZXDG_DECOR_MGR_REQ_DESTROY          = 0
ZXDG_DECOR_MGR_REQ_GET_TOPLEVEL     = 1
ZXDG_TOPLEVEL_DECOR_REQ_DESTROY     = 0
ZXDG_TOPLEVEL_DECOR_REQ_SET_MODE    = 1
ZXDG_TOPLEVEL_DECOR_MODE_CLIENT     = 1
ZXDG_TOPLEVEL_DECOR_MODE_SERVER     = 2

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
WL_SEAT_EV_CAPABILITIES     = 0
WL_SEAT_CAP_POINTER         = 1
WL_SEAT_CAP_KEYBOARD        = 2

WL_POINTER_EV_ENTER         = 0
WL_POINTER_EV_LEAVE         = 1
WL_POINTER_EV_MOTION        = 2
WL_POINTER_EV_BUTTON        = 3

WL_KEYBOARD_EV_KEYMAP       = 0
WL_KEYBOARD_EV_ENTER        = 1
WL_KEYBOARD_EV_LEAVE        = 2
WL_KEYBOARD_EV_KEY          = 3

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
