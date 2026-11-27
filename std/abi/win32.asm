// Kyogre Standard Library — Layer 0: Windows Win32 API Constants & Structs (64-bit)
// Emits 0 bytes on import. Zero dependencies.

// ---- Standard Handles ----
STD_INPUT_HANDLE  = -10
STD_OUTPUT_HANDLE = -11
STD_ERROR_HANDLE  = -12

// ---- File I/O (CreateFileA) ----
GENERIC_READ          = 0x80000000
GENERIC_WRITE         = 0x40000000
FILE_SHARE_READ       = 1
CREATE_ALWAYS         = 2
OPEN_EXISTING         = 3
FILE_ATTRIBUTE_NORMAL = 0x80
INVALID_HANDLE_VALUE  = -1

// ---- VirtualAlloc ----
MEM_COMMIT     = 0x1000
MEM_RESERVE    = 0x2000
MEM_RELEASE    = 0x8000
PAGE_READWRITE = 0x04

// ---- WaitForSingleObject ----
INFINITE      = 0xFFFFFFFF
WAIT_OBJECT_0 = 0

// ---- Window Class & Window Styles ----
CS_VREDRAW = 0x0001
CS_HREDRAW = 0x0002

WS_OVERLAPPED       = 0x00000000
WS_CAPTION          = 0x00C00000
WS_SYSMENU          = 0x00080000
WS_THICKFRAME       = 0x00040000
WS_MINIMIZEBOX      = 0x00020000
WS_MAXIMIZEBOX      = 0x00010000
WS_VISIBLE          = 0x10000000
WS_OVERLAPPEDWINDOW = WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX

CW_USEDEFAULT = 0x80000000

SW_SHOW    = 5
SW_HIDE    = 0
IDC_ARROW  = 32512

// ---- Window Messages & Extra Data ----
WM_DESTROY     = 0x0002
WM_SIZE        = 0x0005
WM_CLOSE       = 0x0010
WM_QUIT        = 0x0012
WM_KEYDOWN     = 0x0100
WM_KEYUP       = 0x0101
WM_MOUSEMOVE   = 0x0200
WM_LBUTTONDOWN = 0x0201
WM_LBUTTONUP   = 0x0202
WM_RBUTTONDOWN = 0x0204
WM_RBUTTONUP   = 0x0205

GWLP_USERDATA  = -21

// ---- Common Virtual Key Codes ----
VK_ESCAPE = 0x1B
VK_SPACE  = 0x20
VK_LEFT   = 0x25
VK_UP     = 0x26
VK_RIGHT  = 0x27
VK_DOWN   = 0x28
VK_A      = 0x41
VK_D      = 0x44
VK_R      = 0x52
VK_S      = 0x53
VK_W      = 0x57

PM_NOREMOVE = 0x0000
PM_REMOVE   = 0x0001

// ---- Struct Layouts (64-bit Windows ABI) ----

struct Rect
    left:   i32
    top:    i32
    right:  i32
    bottom: i32
end
assert Rect.SIZE == 16

struct Point
    x: i32
    y: i32
end
assert Point.SIZE == 8

struct WndClassExA
    cb_size:         u32
    style:           u32
    lpfn_wnd_proc:   u64
    cb_cls_extra:    i32
    cb_wnd_extra:    i32
    h_instance:      u64
    h_icon:          u64
    h_cursor:        u64
    h_br_background: u64
    lpsz_menu_name:  u64
    lpsz_class_name: u64
    h_icon_sm:       u64
end
assert WndClassExA.SIZE == 80

struct Msg
    hwnd:      u64
    message:   u32
    _pad0:     u32
    w_param:   u64
    l_param:   u64
    time:      u32
    pt_x:      i32
    pt_y:      i32
    l_private: u32
end
assert Msg.SIZE == 48
