// Kyogre Standard Library — Layer 0: DXGI 1.4+ Constants, Structs & COM Vtables
// Emits 0 bytes on import. Zero dependencies.
// Verified against Windows 11 SDK 10.0.26100.0 (AArch64 / x86-64).

// ---- DXGI Formats ----
DXGI_FORMAT_UNKNOWN             = 0
DXGI_FORMAT_R32G32B32_FLOAT     = 6
DXGI_FORMAT_R32G32B32A32_FLOAT  = 2
DXGI_FORMAT_R8G8B8A8_UNORM      = 28
DXGI_FORMAT_R8G8B8A8_UNORM_SRGB = 29
DXGI_FORMAT_D32_FLOAT           = 40
DXGI_FORMAT_R16_UINT            = 57
DXGI_FORMAT_R32_UINT            = 42
DXGI_FORMAT_B8G8R8A8_UNORM      = 87

// ---- DXGI Usage, Swap Effects & Flags ----
DXGI_USAGE_RENDER_TARGET_OUTPUT = 0x20
DXGI_SCALING_STRETCH            = 0
DXGI_SWAP_EFFECT_FLIP_DISCARD   = 4
DXGI_ALPHA_MODE_UNSPECIFIED     = 0
DXGI_MWA_NO_ALT_ENTER           = 2

// ---- Structs ----

struct DxgiSwapChainDesc1
    width:        u32
    height:       u32
    format:       u32
    stereo:       u32
    sample_count: u32
    sample_qual:  u32
    buffer_usage: u32
    buffer_count: u32
    scaling:      u32
    swap_effect:  u32
    alpha_mode:   u32
    flags:        u32
end
assert DxgiSwapChainDesc1.SIZE == 48

// ---- COM Vtable Byte Offsets ----

// IUnknown
IUNKNOWN_QUERY_INTERFACE = 0x000
IUNKNOWN_ADD_REF         = 0x008
IUNKNOWN_RELEASE         = 0x010

// IDXGIFactory4 (IID: 1bc6ea02-ef36-464f-bf0c-21ca39e5168a)
IDXGIFACTORY4_MAKE_WINDOW_ASSOC       = 0x040
IDXGIFACTORY4_CREATE_SWAPCHAIN_HWND   = 0x078

// IDXGISwapChain3 (IID: 94d99bdb-f1f8-4ab0-b236-7da0170edab1)
IDXGISWAPCHAIN3_PRESENT               = 0x040
IDXGISWAPCHAIN3_GET_BUFFER            = 0x048
IDXGISWAPCHAIN3_GET_CUR_BACKBUF_IDX   = 0x120
