// Sapphire Standard Library — Layer 0: Windows Win32 API Constants & Structs (64-bit)
// Emits 0 bytes on import. Zero dependencies.

module_version 1, 0, 0

// ---- Standard Handles ----
STD_INPUT_HANDLE  = -10
STD_OUTPUT_HANDLE = -11
STD_ERROR_HANDLE  = -12

// ---- File I/O (CreateFileA/W, SetFilePointerEx, MoveFileExA/W) ----
GENERIC_ALL                = 0x10000000
GENERIC_EXECUTE            = 0x20000000
GENERIC_WRITE              = 0x40000000
GENERIC_READ               = 0x80000000
FILE_SHARE_READ            = 0x00000001
FILE_SHARE_WRITE           = 0x00000002
FILE_SHARE_DELETE          = 0x00000004
CREATE_NEW                 = 1
CREATE_ALWAYS              = 2
OPEN_EXISTING              = 3
OPEN_ALWAYS                = 4
TRUNCATE_EXISTING          = 5
FILE_ATTRIBUTE_READONLY    = 0x00000001
FILE_ATTRIBUTE_HIDDEN      = 0x00000002
FILE_ATTRIBUTE_SYSTEM      = 0x00000004
FILE_ATTRIBUTE_DIRECTORY   = 0x00000010
FILE_ATTRIBUTE_ARCHIVE     = 0x00000020
FILE_ATTRIBUTE_NORMAL      = 0x00000080
FILE_FLAG_WRITE_THROUGH    = 0x80000000
FILE_FLAG_OVERLAPPED       = 0x40000000
FILE_FLAG_NO_BUFFERING     = 0x20000000
FILE_FLAG_RANDOM_ACCESS    = 0x10000000
FILE_FLAG_SEQUENTIAL_SCAN  = 0x08000000
FILE_FLAG_DELETE_ON_CLOSE  = 0x04000000
FILE_FLAG_BACKUP_SEMANTICS = 0x02000000
FILE_FLAG_OPEN_REPARSE_POINT = 0x00200000
FILE_READ_ATTRIBUTES = 0x80
FILE_BASIC_INFO = 0
FILE_ATTRIBUTE_TAG_INFO = 9
FSCTL_GET_REPARSE_POINT = 0x900a8
MAXIMUM_REPARSE_DATA_BUFFER_SIZE = 16384
IO_REPARSE_TAG_SYMLINK = 0xa000000c
IO_REPARSE_TAG_MOUNT_POINT = 0xa0000003
SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE = 2
CP_UTF8 = 65001
MB_ERR_INVALID_CHARS = 8
WC_ERR_INVALID_CHARS = 128
INVALID_HANDLE_VALUE       = -1
INVALID_FILE_ATTRIBUTES    = 0xFFFFFFFF
INVALID_SET_FILE_POINTER   = 0xFFFFFFFF

FILE_BEGIN   = 0
FILE_CURRENT = 1
FILE_END     = 2

MOVEFILE_REPLACE_EXISTING = 0x00000001
MOVEFILE_COPY_ALLOWED     = 0x00000002
MOVEFILE_WRITE_THROUGH    = 0x00000008

// ---- Directory Change Notification (ReadDirectoryChangesW) ----
FILE_LIST_DIRECTORY           = 0x00000001
FILE_NOTIFY_CHANGE_FILE_NAME  = 0x00000001
FILE_NOTIFY_CHANGE_DIR_NAME   = 0x00000002
FILE_NOTIFY_CHANGE_ATTRIBUTES = 0x00000004
FILE_NOTIFY_CHANGE_SIZE       = 0x00000008
FILE_NOTIFY_CHANGE_LAST_WRITE = 0x00000010

FILE_ACTION_ADDED            = 0x00000001
FILE_ACTION_REMOVED          = 0x00000002
FILE_ACTION_MODIFIED         = 0x00000003
FILE_ACTION_RENAMED_OLD_NAME = 0x00000004
FILE_ACTION_RENAMED_NEW_NAME = 0x00000005

// ---- Common Win32 Error Codes (GetLastError) ----
ERROR_SUCCESS             = 0
ERROR_FILE_NOT_FOUND      = 2
ERROR_PATH_NOT_FOUND      = 3
ERROR_TOO_MANY_OPEN_FILES = 4
ERROR_ACCESS_DENIED       = 5
ERROR_INVALID_HANDLE      = 6
ERROR_NOT_ENOUGH_MEMORY   = 8
ERROR_INVALID_DATA        = 13
ERROR_NO_MORE_FILES       = 18
ERROR_HANDLE_EOF          = 38
ERROR_FILE_EXISTS         = 80
ERROR_INVALID_PARAMETER   = 87
ERROR_BROKEN_PIPE         = 109
ERROR_INSUFFICIENT_BUFFER = 122
ERROR_DIR_NOT_EMPTY       = 145
ERROR_ALREADY_EXISTS      = 183
ERROR_ENVVAR_NOT_FOUND    = 203
ERROR_MORE_DATA           = 234
ERROR_NO_DATA             = 232
ERROR_WAIT_NO_CHILDREN    = 128
ERROR_IO_PENDING          = 997
ERROR_TIMEOUT             = 1460
ERROR_SHARING_VIOLATION   = 32

// ---- VirtualAlloc / VirtualProtect / Heap ----
MEM_COMMIT             = 0x00001000
MEM_RESERVE            = 0x00002000
MEM_DECOMMIT           = 0x00004000
MEM_RELEASE            = 0x00008000
MEM_RESET              = 0x00080000
PAGE_NOACCESS          = 0x01
PAGE_READONLY          = 0x02
PAGE_READWRITE         = 0x04
PAGE_WRITECOPY         = 0x08
PAGE_EXECUTE           = 0x10
PAGE_EXECUTE_READ      = 0x20
PAGE_EXECUTE_READWRITE = 0x40
PAGE_GUARD             = 0x100
HEAP_ZERO_MEMORY       = 0x00000008

// ---- Wait / Sync / Process / Thread / Pipe Constants ----
INFINITE             = 0xFFFFFFFF
WAIT_OBJECT_0        = 0x00000000
WAIT_ABANDONED       = 0x00000080
WAIT_TIMEOUT         = 0x00000102
WAIT_FAILED          = 0xFFFFFFFF
STILL_ACTIVE         = 259
STARTF_USESHOWWINDOW = 0x00000001
STARTF_USESTDHANDLES = 0x00000100
CREATE_SUSPENDED     = 0x00000004
CREATE_NEW_CONSOLE   = 0x00000010
CREATE_NO_WINDOW     = 0x08000000
CREATE_UNICODE_ENV   = 0x00000400
HANDLE_FLAG_INHERIT  = 0x00000001
DUPLICATE_SAME_ACCESS = 0x00000002
MAX_PATH             = 260

// ---- Console Modes (GetConsoleMode / SetConsoleMode) ----
ENABLE_PROCESSED_INPUT             = 0x0001
ENABLE_LINE_INPUT                  = 0x0002
ENABLE_ECHO_INPUT                  = 0x0004
ENABLE_WINDOW_INPUT                = 0x0008
ENABLE_MOUSE_INPUT                 = 0x0010
ENABLE_EXTENDED_FLAGS              = 0x0080
ENABLE_VIRTUAL_TERMINAL_INPUT      = 0x0200
ENABLE_PROCESSED_OUTPUT            = 0x0001
ENABLE_WRAP_AT_EOL_OUTPUT          = 0x0002
ENABLE_VIRTUAL_TERMINAL_PROCESSING = 0x0004
DISABLE_NEWLINE_AUTO_RETURN        = 0x0008

// ---- DLL Entry Reasons ----
DLL_PROCESS_DETACH = 0
DLL_PROCESS_ATTACH = 1
DLL_THREAD_ATTACH  = 2
DLL_THREAD_DETACH  = 3

// ---- BCrypt (bcrypt.dll) ----
STATUS_SUCCESS                  = 0
BCRYPT_USE_SYSTEM_PREFERRED_RNG = 0x00000002

// ---- Winsock2 (ws2_32.dll) ----
WINSOCK_VERSION_2_2 = 0x0202
INVALID_SOCKET      = -1
SOCKET_ERROR        = -1
AF_INET             = 2
AF_INET6            = 23
SOCK_STREAM         = 1
SOCK_DGRAM          = 2
IPPROTO_TCP         = 6
IPPROTO_UDP         = 17
SOL_SOCKET          = 0xFFFF
SO_REUSEADDR        = 0x0004
SO_RCVTIMEO         = 0x1006
SO_SNDTIMEO         = 0x1005
TCP_NODELAY         = 0x0001
SD_RECEIVE          = 0
SD_SEND             = 1
SD_BOTH             = 2
FIONBIO             = 0x8004667E
POLLRDNORM          = 0x0100
POLLRDBAND          = 0x0200
POLLIN              = POLLRDNORM | POLLRDBAND
POLLWRNORM          = 0x0010
POLLOUT             = POLLWRNORM
POLLERR             = 0x0001
POLLHUP             = 0x0002
POLLNVAL            = 0x0004
WSAEWOULDBLOCK      = 10035
WSAEINPROGRESS      = 10036
WSAEADDRINUSE       = 10048
WSAECONNRESET       = 10054
WSAETIMEDOUT        = 10060
WSAECONNREFUSED     = 10061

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
WM_CREATE      = 0x0001
WM_DESTROY     = 0x0002
WM_SIZE        = 0x0005
WM_SETFOCUS    = 0x0007
WM_KILLFOCUS   = 0x0008
WM_PAINT       = 0x000F
WM_CLOSE       = 0x0010
WM_QUIT        = 0x0012
WM_NCCREATE    = 0x0081
WM_NCDESTROY   = 0x0082
WM_KEYDOWN     = 0x0100
WM_KEYUP       = 0x0101
WM_CHAR        = 0x0102
WM_MOUSEMOVE   = 0x0200
WM_LBUTTONDOWN = 0x0201
WM_LBUTTONUP   = 0x0202
WM_RBUTTONDOWN = 0x0204
WM_RBUTTONUP   = 0x0205
WM_MOUSEWHEEL  = 0x020A
WM_USER        = 0x0400

GWLP_USERDATA  = -21

// ---- Common Virtual Key Codes ----
VK_BACK    = 0x08
VK_TAB     = 0x09
VK_RETURN  = 0x0D
VK_SHIFT   = 0x10
VK_CONTROL = 0x11
VK_MENU    = 0x12
VK_ESCAPE  = 0x1B
VK_SPACE   = 0x20
VK_PRIOR   = 0x21
VK_NEXT    = 0x22
VK_END     = 0x23
VK_HOME    = 0x24
VK_LEFT    = 0x25
VK_UP      = 0x26
VK_RIGHT   = 0x27
VK_DOWN    = 0x28
VK_DELETE  = 0x2E
VK_A       = 0x41
VK_D       = 0x44
VK_R       = 0x52
VK_S       = 0x53
VK_W       = 0x57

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

struct CreateStructA
	lp_create_params: u64
	h_instance:       u64
	h_menu:           u64
	hwnd_parent:      u64
	cy:               i32
	cx:               i32
	y:                i32
	x:                i32
	style:            i32
	_pad0:            u32
	lpsz_name:        u64
	lpsz_class:       u64
	dw_ex_style:      u32
	_pad1:            u32
end
assert CreateStructA.SIZE == 80
assert CreateStructA.lp_create_params == 0

struct FileTime
	low_date_time:  u32
	high_date_time: u32
end
assert FileTime.SIZE == 8

struct SystemTime
	year:         u16
	month:        u16
	day_of_week:  u16
	day:          u16
	hour:         u16
	minute:       u16
	second:       u16
	milliseconds: u16
end
assert SystemTime.SIZE == 16

struct Overlapped
	internal:      u64
	internal_high: u64
	offset:        u32
	offset_high:   u32
	h_event:       u64
end
assert Overlapped.SIZE == 32
assert Overlapped.offset == 16
assert Overlapped.offset_high == 20
assert Overlapped.h_event == 24

struct FileNotifyInformation, layout=c
	next_entry_offset: u32
	action:            u32
	file_name_length:  u32
end
assert FileNotifyInformation.SIZE == 12
assert FileNotifyInformation.next_entry_offset == 0
assert FileNotifyInformation.action == 4
assert FileNotifyInformation.file_name_length == 8

struct SecurityAttributes
	n_length:               u32
	_pad0:                  u32
	lp_security_descriptor: u64
	b_inherit_handle:       u32
	_pad1:                  u32
end
assert SecurityAttributes.SIZE == 24
assert SecurityAttributes.b_inherit_handle == 16

struct Win32FindDataA
	file_attributes:  u32
	creation_time:    FileTime
	last_access_time: FileTime
	last_write_time:  FileTime
	file_size_high:   u32
	file_size_low:    u32
	reserved0:        u32
	reserved1:        u32
	file_name:        u8[260]
	alt_file_name:    u8[14]
	_pad0:            u16
end
assert Win32FindDataA.SIZE == 320
assert Win32FindDataA.file_size_high == 28
assert Win32FindDataA.file_size_low == 32
assert Win32FindDataA.file_name == 44

struct FileBasicInfo, layout=c
	creation_time: i64
	last_access_time: i64
	last_write_time: i64
	change_time: i64
	attributes: u32
end
assert FileBasicInfo.SIZE == 40
assert FileBasicInfo.change_time == 24

struct FileAttributeTagInfo, layout=c
	attributes: u32
	tag: u32
end
assert FileAttributeTagInfo.SIZE == 8

// Common prefix; symlinks add a flags DWORD before the UTF-16 names.
struct ReparseNames, layout=c
	tag: u32
	data_length: u16
	reserved: u16
	substitute_offset: u16
	substitute_length: u16
	print_offset: u16
	print_length: u16
end
assert ReparseNames.SIZE == 16
assert ReparseNames.substitute_offset == 8

struct ByHandleFileInformation
	file_attributes:  u32
	creation_time:    FileTime
	last_access_time: FileTime
	last_write_time:  FileTime
	vol_serial_num:   u32
	file_size_high:   u32
	file_size_low:    u32
	num_links:        u32
	file_index_high:  u32
	file_index_low:   u32
end
assert ByHandleFileInformation.SIZE == 52
assert ByHandleFileInformation.file_size_high == 32
assert ByHandleFileInformation.file_size_low == 36

struct Coord
	x: i16
	y: i16
end
assert Coord.SIZE == 4

struct SmallRect
	left:   i16
	top:    i16
	right:  i16
	bottom: i16
end
assert SmallRect.SIZE == 8

struct ConsoleScreenBufferInfo
	size:         Coord
	cursor_pos:   Coord
	attributes:   u16
	window:       SmallRect
	max_win_size: Coord
end
assert ConsoleScreenBufferInfo.SIZE == 22
assert ConsoleScreenBufferInfo.window == 10

struct StartupInfoA
	cb:               u32
	_pad0:            u32
	lp_reserved:      u64
	lp_desktop:       u64
	lp_title:         u64
	dw_x:             u32
	dw_y:             u32
	dw_x_size:        u32
	dw_y_size:        u32
	dw_x_count_chars: u32
	dw_y_count_chars: u32
	dw_fill_attr:     u32
	dw_flags:         u32
	w_show_window:    u16
	cb_reserved2:     u16
	_pad1:            u32
	lp_reserved2:     u64
	h_std_input:      u64
	h_std_output:     u64
	h_std_error:      u64
end
assert StartupInfoA.SIZE == 104
assert StartupInfoA.dw_flags == 60
assert StartupInfoA.h_std_input == 80
assert StartupInfoA.h_std_output == 88
assert StartupInfoA.h_std_error == 96

struct ProcessInformation
	h_process:     u64
	h_thread:      u64
	dw_process_id: u32
	dw_thread_id:  u32
end
assert ProcessInformation.SIZE == 24
assert ProcessInformation.dw_process_id == 16

struct SrwLock
	ptr: u64
end
assert SrwLock.SIZE == 8

struct ConditionVariable
	ptr: u64
end
assert ConditionVariable.SIZE == 8

struct CriticalSection
	debug_info:      u64
	lock_count:      i32
	recursion_count: i32
	owning_thread:   u64
	lock_semaphore:  u64
	spin_count:      u64
end
assert CriticalSection.SIZE == 40

// Win64 WSADATA (_WIN64 layout: iMaxSockets/iMaxUdpDg/lpVendorInfo precede szDescription)
struct WsaData
	w_version:        u16
	w_high_version:   u16
	i_max_sockets:    u16
	i_max_udp_dg:     u16
	lp_vendor_info:   u64
	sz_description:   u8[257]
	sz_system_status: u8[129]
	_pad0:            u8[6]
end
assert WsaData.SIZE == 408
assert WsaData.lp_vendor_info == 8
assert WsaData.sz_description == 16

// Win64 WSAPOLLFD (SOCKET is 64-bit)
struct WsaPollFd
	fd:      u64
	events:  i16
	revents: i16
	_pad0:   u32
end
assert WsaPollFd.SIZE == 16
assert WsaPollFd.events == 8
assert WsaPollFd.revents == 10

// Win64 SOCKADDR_IN (identical wire layout to POSIX sockaddr_in)
struct SockAddrIn
	sin_family: u16
	sin_port:   u16
	sin_addr:   u32
	sin_zero:   u8[8]
end
assert SockAddrIn.SIZE == 16
assert SockAddrIn.sin_port == 2
assert SockAddrIn.sin_addr == 4

// ---- Win32 Desktop CSD, DWM Backdrop Blur & GDI DIB Constants (#24) ----
SW_MAXIMIZE    = 3
SW_MINIMIZE    = 6
SW_RESTORE     = 9

WM_ACTIVATE      = 0x0006
WM_SETTINGCHANGE = 0x001A
WM_SETCURSOR     = 0x0020
WM_NCCALCSIZE    = 0x0083
WM_NCHITTEST     = 0x0084
WM_NCLBUTTONDOWN = 0x00A1
WM_SYSCOMMAND    = 0x0112
WM_MBUTTONDOWN   = 0x0207
WM_MBUTTONUP     = 0x0208
WM_MOUSEHWHEEL   = 0x020E
WM_MOUSELEAVE    = 0x02A3

QS_ALLINPUT      = 0x04FF
TME_LEAVE        = 0x00000002

HKEY_CURRENT_USER = 0x80000001
RRF_RT_REG_DWORD  = 0x00000010

// Hit-test return codes (WM_NCHITTEST)
HTCLIENT      = 1
HTCAPTION     = 2
HTLEFT        = 10
HTRIGHT       = 11
HTTOP         = 12
HTTOPLEFT     = 13
HTTOPRIGHT    = 14
HTBOTTOM      = 15
HTBOTTOMLEFT  = 16
HTBOTTOMRIGHT = 17

// System commands (WM_SYSCOMMAND)
SC_SIZE       = 0xF000
SC_MOVE       = 0xF010
SC_MINIMIZE   = 0xF020
SC_MAXIMIZE   = 0xF030
SC_RESTORE    = 0xF120

// Resize edge suffixes for SC_SIZE | WMSZ_*
WMSZ_LEFT        = 1
WMSZ_RIGHT       = 2
WMSZ_TOP         = 3
WMSZ_TOPLEFT     = 4
WMSZ_TOPRIGHT    = 5
WMSZ_BOTTOM      = 6
WMSZ_BOTTOMLEFT  = 7
WMSZ_BOTTOMRIGHT = 8

// Standard Win32 cursor resource IDs (MAKEINTRESOURCEA)
IDC_IBEAM       = 32513
IDC_WAIT        = 32514
IDC_CROSS       = 32515
IDC_SIZENWSE    = 32642
IDC_SIZENESW    = 32643
IDC_SIZEWE      = 32644
IDC_SIZENS      = 32645
IDC_SIZEALL     = 32646
IDC_NO          = 32648
IDC_HAND        = 32649
IDC_APPSTARTING = 32650
IDC_HELP        = 32651

// System metrics for maximized CSD frame insets
SM_CXFRAME        = 32
SM_CYFRAME        = 33
SM_CXPADDEDBORDER = 92

// DWM Window Attributes & Backdrop Types (dwmapi.dll, Windows 10/11)
DWMWA_USE_IMMERSIVE_DARK_MODE  = 20
DWMWA_WINDOW_CORNER_PREFERENCE = 33
DWMWA_SYSTEMBACKDROP_TYPE      = 38

DWMWCP_DEFAULT    = 0
DWMWCP_DONOTROUND = 1
DWMWCP_ROUND      = 2
DWMWCP_ROUNDSMALL = 3

DWMSBT_AUTO            = 0
DWMSBT_NONE            = 1
DWMSBT_MAINWINDOW      = 2      // Mica
DWMSBT_TRANSIENTWINDOW = 3      // Acrylic
DWMSBT_TABBEDWINDOW    = 4      // Tabbed Mica

// GDI DIB constants
BI_RGB         = 0
DIB_RGB_COLORS = 0

struct Margins, layout=c
	cx_left_width:    i32
	cx_right_width:   i32
	cy_top_height:    i32
	cy_bottom_height: i32
end
assert Margins.SIZE == 16

struct TrackMouseEvent, layout=c
	cb_size:       u32          // +0  24
	dw_flags:      u32          // +4  TME_LEAVE
	hwnd_track:    u64          // +8  HWND
	dw_hover_time: u32          // +16 0
	_pad0:         u32          // +20
end
assert TrackMouseEvent.SIZE == 24
assert TrackMouseEvent.hwnd_track == 8

struct IconInfo, layout=c
	f_icon:    u32              // +0  0 for cursor, 1 for icon
	x_hotspot: u32              // +4
	y_hotspot: u32              // +8
	_pad0:     u32              // +12
	hbm_mask:  u64              // +16 HBITMAP
	hbm_color: u64              // +24 HBITMAP
end
assert IconInfo.SIZE == 32
assert IconInfo.hbm_mask == 16
assert IconInfo.hbm_color == 24

struct BitmapInfoHeader, layout=c
	bi_size:          u32       // +0  40
	bi_width:         i32       // +4
	bi_height:        i32       // +8  negative = top-down scanlines
	bi_planes:        u16       // +12 1
	bi_bit_count:     u16       // +14 32
	bi_compression:   u32       // +16 BI_RGB (0)
	bi_size_image:    u32       // +20
	bi_x_pels:        i32       // +24
	bi_y_pels:        i32       // +28
	bi_clr_used:      u32       // +32
	bi_clr_important: u32       // +36
end
assert BitmapInfoHeader.SIZE == 40
assert BitmapInfoHeader.bi_width == 4
assert BitmapInfoHeader.bi_height == 8
assert BitmapInfoHeader.bi_bit_count == 14

// Optional caller/runtime-resolved Win32 DWM/GDI/USER32-ext function table (128 bytes, 16 slots).
// Keeps existing std/os/win32_window.asm USER32-only IDT/IAT 100% untouched while enabling
// DWM CSD, Mica/Acrylic backdrop blur, cursor shapes, interactive move/resize, and DIB present.
struct Win32CsdProcs, layout=c
	dwm_set_window_attr:     u64    // +0   HRESULT (*)(HWND, DWORD, const void*, DWORD) [nullable]
	dwm_extend_frame:        u64    // +8   HRESULT (*)(HWND, const MARGINS*) [nullable]
	release_capture:         u64    // +16  BOOL (*)(void)
	send_message_a:          u64    // +24  LRESULT (*)(HWND, UINT, WPARAM, LPARAM)
	show_window:             u64    // +32  BOOL (*)(HWND, int)
	is_zoomed:               u64    // +40  BOOL (*)(HWND)
	load_cursor_a:           u64    // +48  HCURSOR (*)(HINSTANCE, LPCSTR)
	set_cursor:              u64    // +56  HCURSOR (*)(HCURSOR)
	set_window_text_a:       u64    // +64  BOOL (*)(HWND, LPCSTR)
	get_dc:                  u64    // +72  HDC (*)(HWND)
	release_dc:              u64    // +80  int (*)(HWND, HDC)
	set_di_bits_to_device:   u64    // +88  int (*)(HDC, xD,yD,w,h,xS,yS,scan,lines,bits,bmi,use)
	create_window_ex_a:      u64    // +96  HWND (*)(...) [optional when using win32_csd open]
	destroy_window:          u64    // +104 BOOL (*)(HWND)
	peek_message_a:          u64    // +112 BOOL (*)(MSG*, HWND, UINT, UINT, UINT)
	translate_dispatch_msg:  u64    // +120 void (*)(MSG*) or DispatchMessageA
end
assert Win32CsdProcs.SIZE == 128
assert Win32CsdProcs.dwm_set_window_attr == 0
assert Win32CsdProcs.set_di_bits_to_device == 88
assert Win32CsdProcs.peek_message_a == 112
