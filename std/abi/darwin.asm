// std/abi/darwin.asm — Layer 0: macOS / Darwin AppKit, CoreGraphics & ObjC Runtime ABI Constants & Structs
// Targets: `darwin_a64` (Apple Silicon ARM64) & `darwin_x64` (macOS x86-64).
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).

// ---- CoreGraphics Geometry (C ABI layout; CGFloat = f64 on 64-bit Darwin) ----
struct CGPoint, layout=c
    x: f64
    y: f64
end
assert CGPoint.SIZE == 16
assert CGPoint.x == 0
assert CGPoint.y == 8

struct CGSize, layout=c
    width:  f64
    height: f64
end
assert CGSize.SIZE == 16
assert CGSize.width == 0
assert CGSize.height == 8

struct CGRect, layout=c
    x:      f64
    y:      f64
    width:  f64
    height: f64
end
assert CGRect.SIZE == 32
assert CGRect.x == 0
assert CGRect.y == 8
assert CGRect.width == 16
assert CGRect.height == 24

// ---- AppKit NSWindow Style Masks & Constants ----
NS_WINDOW_STYLE_BORDERLESS             = 0
NS_WINDOW_STYLE_TITLED                 = 1 << 0
NS_WINDOW_STYLE_CLOSABLE               = 1 << 1
NS_WINDOW_STYLE_MINIATURIZABLE         = 1 << 2
NS_WINDOW_STYLE_RESIZABLE              = 1 << 3
NS_WINDOW_STYLE_FULL_SCREEN            = 1 << 14
NS_WINDOW_STYLE_FULL_SIZE_CONTENT_VIEW = 1 << 15
NS_WINDOW_STYLE_CSD_DEFAULT            = NS_WINDOW_STYLE_TITLED | NS_WINDOW_STYLE_CLOSABLE | NS_WINDOW_STYLE_MINIATURIZABLE | NS_WINDOW_STYLE_RESIZABLE | NS_WINDOW_STYLE_FULL_SIZE_CONTENT_VIEW

NS_BACKING_STORE_BUFFERED              = 2
NS_WINDOW_TITLE_VISIBLE                = 0
NS_WINDOW_TITLE_HIDDEN                 = 1

NS_APP_ACTIVATION_POLICY_REGULAR       = 0
NS_APP_ACTIVATION_POLICY_ACCESSORY     = 1

NS_WINDOW_BUTTON_CLOSE                 = 0
NS_WINDOW_BUTTON_MINIATURIZE           = 1
NS_WINDOW_BUTTON_ZOOM                  = 2

// NSView autoresizing mask
NS_VIEW_WIDTH_SIZABLE                  = 1 << 1
NS_VIEW_HEIGHT_SIZABLE                 = 1 << 4

// ---- AppKit NSVisualEffectView (Native macOS Backdrop Blur) ----
NS_VISUAL_EFFECT_BLENDING_BEHIND_WINDOW = 0
NS_VISUAL_EFFECT_BLENDING_WITHIN_WINDOW = 1

NS_VISUAL_EFFECT_STATE_FOLLOWS_ACTIVE  = 0
NS_VISUAL_EFFECT_STATE_ACTIVE          = 1
NS_VISUAL_EFFECT_STATE_INACTIVE        = 2

NS_VISUAL_EFFECT_MATERIAL_SIDEBAR      = 7
NS_VISUAL_EFFECT_MATERIAL_HUD_WINDOW   = 13
NS_VISUAL_EFFECT_MATERIAL_UNDER_WINDOW = 21

// ---- AppKit NSEvent Types & Modifier Flags ----
NS_EVENT_LEFT_MOUSE_DOWN               = 1
NS_EVENT_LEFT_MOUSE_UP                 = 2
NS_EVENT_RIGHT_MOUSE_DOWN              = 3
NS_EVENT_RIGHT_MOUSE_UP                = 4
NS_EVENT_MOUSE_MOVED                   = 5
NS_EVENT_LEFT_MOUSE_DRAGGED            = 6
NS_EVENT_RIGHT_MOUSE_DRAGGED           = 7
NS_EVENT_MOUSE_ENTERED                 = 8
NS_EVENT_MOUSE_EXITED                  = 9
NS_EVENT_KEY_DOWN                      = 10
NS_EVENT_KEY_UP                        = 11
NS_EVENT_FLAGS_CHANGED                 = 12
NS_EVENT_SCROLL_WHEEL                  = 22
NS_EVENT_OTHER_MOUSE_DOWN              = 25
NS_EVENT_OTHER_MOUSE_UP                = 26
NS_EVENT_OTHER_MOUSE_DRAGGED           = 27
NS_EVENT_MASK_ANY                      = -1

NS_MOD_CAPS_LOCK                       = 1 << 16
NS_MOD_SHIFT                           = 1 << 17
NS_MOD_CONTROL                         = 1 << 18
NS_MOD_OPTION                          = 1 << 19
NS_MOD_COMMAND                         = 1 << 20

// ---- CoreGraphics Bitmap & Image Constants ----
// Canonical Kyogre Surface = little-endian premultiplied 0xAARRGGBB (bytes B,G,R,A).
// Matches kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst with ZERO swizzling!
CG_IMAGE_ALPHA_PREMULTIPLIED_FIRST     = 2
CG_IMAGE_ALPHA_NONE_SKIP_FIRST         = 6
CG_BITMAP_BYTE_ORDER_32_LITTLE         = 0x2000
CG_BITMAP_ARGB8888_PREMUL              = CG_BITMAP_BYTE_ORDER_32_LITTLE | CG_IMAGE_ALPHA_PREMULTIPLIED_FIRST
CG_BITMAP_XRGB8888                     = CG_BITMAP_BYTE_ORDER_32_LITTLE | CG_IMAGE_ALPHA_NONE_SKIP_FIRST
CG_COLOR_RENDERING_INTENT_DEFAULT      = 0

// ---- Caller-Provided macOS Host Function Table (112 bytes, 14 slots) ----
// Passed via WinConfig.platform_ctx so std/os/macos_window.asm stays 100% PIC,
// verifies statically across darwin_a64 & darwin_x64 without requiring a Mach-O linker
// on Linux, and binds directly to AppKit/CoreGraphics/libobjc on macOS.
struct DarwinProcs, layout=c
    objc_get_class:              u64    // +0   Class (*)(const char *name)
    sel_register_name:           u64    // +8   SEL   (*)(const char *name)
    objc_msg_send:               u64    // +16  id    (*)(id, SEL, ...)
    objc_msg_send_stret:         u64    // +24  void  (*)(void *sret, id, SEL, ...) [darwin_x64 only; 0 on darwin_a64]
    autorelease_pool_push:       u64    // +32  void *(*)(void)
    autorelease_pool_pop:        u64    // +40  void  (*)(void *pool)
    cg_color_space_device_rgb:   u64    // +48  CGColorSpaceRef (*)(void)
    cg_color_space_release:      u64    // +56  void (*)(CGColorSpaceRef)
    cg_data_provider_with_data:  u64    // +64  CGDataProviderRef (*)(void*, const void*, size_t, void*)
    cg_data_provider_release:    u64    // +72  void (*)(CGDataProviderRef)
    cg_image_create:             u64    // +80  CGImageRef (*)(w,h,bpc,bpp,bpr,cs,bi,prov,dec,interp,intent)
    cg_image_release:            u64    // +88  void (*)(CGImageRef)
    ns_string_from_utf8:         u64    // +96  id (*)(const char *utf8) [optional helper; if 0 uses NSString stringWithUTF8String:]
    default_run_loop_mode:       u64    // +104 id NSDefaultRunLoopMode [optional; if 0 uses NSString "kCFRunLoopDefaultMode"]
end
assert DarwinProcs.SIZE == 112
assert DarwinProcs.objc_msg_send == 16
assert DarwinProcs.objc_msg_send_stret == 24
assert DarwinProcs.cg_image_create == 80
assert DarwinProcs.default_run_loop_mode == 104
