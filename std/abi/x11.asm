// std/abi/x11.asm — Layer 0: X11 Core Binary Wire Protocol Constants (0 bytes emitted)
// Dependencies: none (dual-arch, X11R6 Core Protocol Specification)

// ---- X11 Core Request Opcodes ----
X11_REQ_CREATE_WINDOW   = 1
X11_REQ_MAP_WINDOW      = 8
X11_REQ_DESTROY_WINDOW  = 4
X11_REQ_INTERN_ATOM     = 16
X11_REQ_CHANGE_PROPERTY = 18
X11_REQ_CREATE_GC       = 55
X11_REQ_FREE_GC         = 60
X11_REQ_PUT_IMAGE       = 72

// ---- X11 Window Classes & Masks ----
X11_CLASS_INPUT_OUTPUT  = 1
X11_CW_BACK_PIXEL       = 1 << 1
X11_CW_EVENT_MASK       = 1 << 11

X11_EV_KEY_PRESS_MASK       = 1 << 0
X11_EV_KEY_RELEASE_MASK     = 1 << 1
X11_EV_BUTTON_PRESS_MASK    = 1 << 2
X11_EV_BUTTON_RELEASE_MASK  = 1 << 3
X11_EV_POINTER_MOTION_MASK  = 1 << 6
X11_EV_EXPOSURE_MASK        = 1 << 15
X11_EV_STRUCTURE_NOTIFY_MASK = 1 << 17

X11_DEFAULT_EVENT_MASK = X11_EV_KEY_PRESS_MASK | X11_EV_KEY_RELEASE_MASK | X11_EV_BUTTON_PRESS_MASK | X11_EV_BUTTON_RELEASE_MASK | X11_EV_POINTER_MOTION_MASK | X11_EV_EXPOSURE_MASK | X11_EV_STRUCTURE_NOTIFY_MASK

// ---- X11 Predefined Atoms & Property Modes ----
X11_ATOM_ATOM           = 4
X11_ATOM_STRING         = 31
X11_ATOM_WM_NAME        = 39
X11_ATOM_WM_CLASS       = 67
X11_PROP_MODE_REPLACE   = 0

// ---- X11 PutImage Formats ----
X11_IMAGE_ZPIXMAP       = 2

// ---- X11 Core Event Types (ev[0] & 0x7f, all events are 32 bytes) ----
X11_EVENT_KEY_PRESS       = 2
X11_EVENT_KEY_RELEASE     = 3
X11_EVENT_BUTTON_PRESS    = 4
X11_EVENT_BUTTON_RELEASE  = 5
X11_EVENT_MOTION_NOTIFY   = 6
X11_EVENT_EXPOSE          = 12
X11_EVENT_CONFIGURE       = 22
X11_EVENT_CLIENT_MESSAGE  = 33

// ---- X11 Evdev Keycode Offset (X11 evdev keycode = Linux evdev keycode + 8) ----
X11_EVDEV_KEYCODE_OFFSET  = 8
