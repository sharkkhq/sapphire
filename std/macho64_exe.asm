// std/macho64_exe.asm — Layer 1: Reusable macOS Mach-O 64-bit Executable & Chained-Fixups Templates
// Targets: `darwin_a64` (ARM64, 16 KiB pages) & `darwin_x64` (x86-64, 4 KiB pages).
// Dependencies: Layer 0 (std/abi/macho64.asm).
// Emits 0 bytes on import. Instantiate parameterized `region` templates explicitly at file offset 0 (`org 0x100000000`).
// Mirrors std/pe64_exe.asm's compile-time byte template philosophy: zero linker, zero C runtime, deterministic UUIDs,
// and 64-byte headerpad room so `codesign -s -` appends LC_CODE_SIGNATURE cleanly without shifting `_start`.

module_version 1, 0, 0

import "abi/macho64.asm" as mo
import "abi/darwin.asm" as dar

if_arch aarch64
	_MO_CPU_TYPE    = mo.CPU_TYPE_ARM64
	_MO_CPU_SUBTYPE = mo.CPU_SUBTYPE_ARM64_ALL
	_MO_PAGE_SIZE   = mo.ARM64_PAGE_SIZE
elseif_arch x86_64
	_MO_CPU_TYPE    = mo.CPU_TYPE_X86_64
	_MO_CPU_SUBTYPE = mo.CPU_SUBTYPE_X86_64_ALL
	_MO_PAGE_SIZE   = mo.X86_64_PAGE_SIZE
else
	_MO_CPU_TYPE    = mo.CPU_TYPE_ARM64
	_MO_CPU_SUBTYPE = mo.CPU_SUBTYPE_ARM64_ALL
	_MO_PAGE_SIZE   = mo.ARM64_PAGE_SIZE
end

PAGE_SIZE = _MO_PAGE_SIZE

// ---- Preset GOT Layout Offsets ----
COCOA_DARWIN_PROCS_OFF        = 0
COCOA_MAC_EXT_PROCS_OFF       = 112
METAL_PROCS_OFF               = 0
METAL_COCOA_DARWIN_PROCS_OFF  = 48
METAL_COCOA_MAC_EXT_PROCS_OFF = 160

// ---- 0. Composable Chained-Fixups Mach-O Primitives (Header, Dylibs, GOT Slots & Fixups) ----

// Opens a Mach-O 64 chained-fixups header: mach_header_64 (ncmds = 9 + num_dylibs),
// __PAGEZERO, __TEXT (__text), __DATA (__data [data_seg..data_end) + S_ZEROFILL __bss),
// __LINKEDIT (non-overlapping VM after __DATA+__bss), LC_DYLD_CHAINED_FIXUPS, LC_LOAD_DYLINKER.
// Follow with `num_dylibs` x `dylib_*` / `dylib_cmd_begin` regions, then `hdr_chained_end`.
region hdr_chained_begin(cmds_end, entry, base, text_end, data_seg, linkedit_seg, linkedit_end, num_dylibs, data_end=data_seg + _MO_PAGE_SIZE, bss_size=0)
_mo_ch_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 9 + num_dylibs, cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (__data [data_seg..data_end) + S_ZEROFILL __bss [data_end..data_end+bss_size))
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE * 2
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base)
	qword (((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	qword data_seg - base, data_end - data_seg
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 2, 0
	// Section 0: __data (file-backed)
	byte "__data", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), data_end - data_seg
	dword data_seg - base, 3, 0, 0, mo.S_REGULAR, 0, 0, 0
	// Section 1: __bss (S_ZEROFILL, offset=0)
	byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_end - base), bss_size
	dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

	// Seg 3: __LINKEDIT (non-overlapping VM right after __DATA; fileoff at linkedit_seg)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base) + ((((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword (((linkedit_end - linkedit_seg) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)) + ((((((linkedit_end - linkedit_seg) | -(linkedit_end - linkedit_seg)) >> 63) & 1) ^ 1) * _MO_PAGE_SIZE)
	qword linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0
end

// Standard macOS framework / dylib LC_LOAD_DYLIB load commands (8-byte aligned)
region dylib_libsystem
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0
end

region dylib_libobjc
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
	byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0
end

region dylib_appkit
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x0ad71485, 0x002d0000
	byte "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", 0, 0, 0
end

region dylib_coregraphics
	dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x08020106, 0x00400000
	byte "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics", 0, 0, 0, 0, 0, 0, 0
end

region dylib_metal
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
	byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0
end

region dylib_audiotoolbox
	dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x03e80000, 0x00010000
	byte "/System/Library/Frameworks/AudioToolbox.framework/Versions/A/AudioToolbox", 0, 0, 0, 0, 0, 0, 0
end

region dylib_coreaudio
	dword mo.LC_LOAD_DYLIB, 96, 24, 2, 0x00050000, 0x00010000
	byte "/System/Library/Frameworks/CoreAudio.framework/Versions/A/CoreAudio", 0, 0, 0, 0, 0
end

// Generic LC_LOAD_DYLIB prefix for arbitrary custom dylibs/frameworks.
// Caller follows with NUL-terminated path bytes, `align 8`, and `cmd_end:`.
region dylib_cmd_begin(cmd_end, cur_ver=0x00010000, compat_ver=0x00010000, timestamp=2)
	assert ((cmd_end - $) & 7) == 0
	assert (cmd_end - $) >= 32
	dword mo.LC_LOAD_DYLIB
	dword cmd_end - ($ - 4)
	dword 24, timestamp, cur_ver, compat_ver
end

// Closes a Mach-O 64 chained-fixups header: LC_BUILD_VERSION, LC_UUID, LC_MAIN,
// `cmds_end:` label, and 64-byte headerpad AFTER `cmds_end:` for `--sign-macho`.
region hdr_chained_end(entry, base, uuid0=0x676f796b, uuid1=0x63686169, uuid2=0x6e656436, uuid3=0x346d6f00, headerpad=64)
	assert headerpad == 64
	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
cmds_end:
	fill 64, 0
end

// Composable GOT bind slots (__DATA,__data)
region got_slot(imp, next_slot)
	assert (next_slot - $) >= 8
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | imp
end

region got_slot_last(imp)
	qword mo.DYLD_CHAINED_BIND64 | imp
end

// Composable unpadded MetalProcs GOT block (48B, 6 slots: imp_base..imp_base+5)
region got_metal_procs(imp_base, next_slot=$)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 0)   // _MTLCreateSystemDefaultDevice
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 1)   // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _sel_registerName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 3)   // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 4)   // _objc_autoreleasePoolPush
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 5)
end

// Composable unpadded DarwinProcs GOT block (112B, matches std/abi/darwin.asm DarwinProcs).
// Consumes imp_base+0..imp_base+10 on arm64, plus stret_imp (default imp_base+11) on x86_64.
region got_darwin_procs(imp_base, next_slot=$, stret_imp=imp_base + 11)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 0)   // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 1)   // _sel_registerName
if_arch x86_64
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | stret_imp        // _objc_msgSend_stret
else
	qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _objc_msgSend
	qword 0                                                                             // objc_msgSend_stret (unused on arm64)
end
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 3)   // _objc_autoreleasePoolPush
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 4)   // _objc_autoreleasePoolPop
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 5)   // _CGColorSpaceCreateDeviceRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 6)   // _CGColorSpaceRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 7)   // _CGDataProviderCreateWithData
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 8)   // _CGDataProviderRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 9)   // _CGImageCreate
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 10)
	qword 0                                                                             // ns_string_from_utf8 (optional)
	qword 0                                                                             // default_run_loop_mode (optional)
end

// Composable unpadded MacExtProcs GOT block (48B, 6 slots: matches std/os/macos_window.asm MacExtProcs)
region got_mac_ext_procs(imp_base, next_slot=$)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 0)   // _CGColorSpaceCreateWithName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 1)   // _kCGColorSpaceSRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _CGAssociateMouseAndMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 3)   // _CGWarpMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 4)   // _CGDisplayHideCursor
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 5)
end

// Composable unpadded DarwinAudioProcs GOT block (64B, matches std/os/audio.asm DarwinAudioProcs).
// Note: +0 is DARWIN_AUDIO_PROCS_MAGIC (not a bind slot); first bound slot is at +8 (`_AudioQueueNewOutput`).
region got_audio_procs(imp_base, next_slot=$)
	qword 0x4151554555453031                                                            // DARWIN_AUDIO_PROCS_MAGIC ("AQUEUE01")
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 0)   // _AudioQueueNewOutput
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 1)   // _AudioQueueAllocateBuffer
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _AudioQueueEnqueueBuffer
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 3)   // _AudioQueueStart
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 4)   // _AudioQueuePause
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 5)   // _AudioQueueStop
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 6)
end

// Composable unpadded DarwinAudioProcsV2 GOT block (72B, matches std/os/audio.asm DarwinAudioProcsV2).
// Note: +0 is DARWIN_AUDIO_PROCS_V2_MAGIC (not a bind slot); first bound slot is at +8 (`_AudioQueueNewOutput`).
// Consumes imp_base+0..imp_base+7 (8 chained slots: 7 AudioQueue calls + _AudioQueueSetProperty).
region got_audio_procs_v2(imp_base, next_slot=$)
	qword 0x4151554555453032                                                            // DARWIN_AUDIO_PROCS_V2_MAGIC ("AQUEUE02")
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 0)   // _AudioQueueNewOutput
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 1)   // _AudioQueueAllocateBuffer
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 2)   // _AudioQueueEnqueueBuffer
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 3)   // _AudioQueueStart
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 4)   // _AudioQueuePause
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 5)   // _AudioQueueStop
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 6)   // _AudioQueueDispose
	assert ((next_slot - $) & 3) == 0
	assert ((next_slot - $) >> 2) <= 0xFFF
	qword mo.DYLD_CHAINED_BIND64 | (((next_slot - $) >> 2) << mo.DYLD_CHAINED_NEXT_SHIFT) | (imp_base + 7)
end

// Composable LC_DYLD_CHAINED_FIXUPS header & import entry (__LINKEDIT)
region fixups_begin(base, data_seg, linkedit_seg, imports_lbl, syms_lbl, num_imports, first_slot_off=0)
_mo_cf_begin:
	dword 0, .starts - linkedit_seg, imports_lbl - linkedit_seg, syms_lbl - linkedit_seg
	dword num_imports, mo.DYLD_CHAINED_IMPORT, 0, 0
.starts:
	dword 4, 0, 0, .seg_data - .starts, 0, 0
.seg_data:
	dword 24
	word  _MO_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - base
	dword 0
	word  1, first_slot_off
end

region fixup_imp(ord, sym_lbl, syms_lbl, weak_imp=0)
	dword (ord & 0xFF) | ((weak_imp & 1) << 8) | ((sym_lbl - syms_lbl) << 9)
end

// Minimal PIEs have no rebases, binds or exports. Tell dyld explicitly;
// otherwise it tries to read legacy relocation tables from LC_DYSYMTAB.
region _empty_dyld_info
	dword mo.LC_DYLD_INFO_ONLY, mo.DYLD_INFO_CMD_SIZE
	fill mo.DYLD_INFO_CMD_SIZE - 8, 0
end

// ---- 1. Minimal Zero-Libc macOS Mach-O Header (9 load commands) ----
region hdr_minimal(entry, base, text_end, file_end, uuid0=0x676f796b, uuid1=0x34366172, uuid2=0x7261645f, uuid3=0x6e69776d)
_mo_min_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 9, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, file_end - base, 0, file_end - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __LINKEDIT (codesign appends LC_CODE_SIGNATURE here)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (file_end - base), _MO_PAGE_SIZE, file_end - base, 0
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0
	emit _empty_dyld_info

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	fill 64, 0
end

// ---- 1a. Minimal Zero-Libc macOS Mach-O Header with __DATA,__bss S_ZEROFILL (10 load commands) ----
// Preconditions:
//   - base is at org 0x100000000 (mo.TEXT_VMADDR); file_end is 16 KiB aligned (`align _MO_PAGE_SIZE`).
//   - bss_size > 0; __DATA,__bss is mapped RW zero-filled at:
//       bss_base = mo.TEXT_VMADDR + (((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
//     (which equals `file_end` directly when `base == mo.TEXT_VMADDR` and `file_end` is `align _MO_PAGE_SIZE`).
//   - __LINKEDIT follows __DATA in VM and __TEXT on disk, with 64-byte headerpad for `codesign -s -` / `sapphire_sign`.
region hdr_minimal_bss(entry, file_end, bss_size, base=mo.TEXT_VMADDR, text_end=file_end, uuid0=0x676f796b, uuid1=0x34366172, uuid2=0x7261645f, uuid3=0x6e69776d)
_mo_min_bss_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 10, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, ((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	qword 0, ((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA + __bss (S_ZEROFILL, fileoff=0, filesize=0)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword (bss_size + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	qword 0, 0
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 1, 0
	byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)), bss_size
	dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

	// Seg 3: __LINKEDIT (codesign / sapphire_sign appends LC_CODE_SIGNATURE here)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)) + ((bss_size + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword _MO_PAGE_SIZE
	qword ((file_end - base) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1), 0
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0
	emit _empty_dyld_info

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 2 + mo.DYLD_INFO_CMD_SIZE + 32 + 56 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
	fill 64, 0
end

// ---- 1b. libSystem Chained-Fixups macOS ARM64 Mach-O Header (10 load commands: __DATA + chained fixups + libSystem) ----
region hdr_libsystem(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, uuid0=0x676f796b, uuid1=0x7379736c, uuid2=0x346d6574, uuid3=0x6e69626d)
_mo_sys_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 10, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (16 KiB GOT page)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), _MO_PAGE_SIZE, data_seg - base, _MO_PAGE_SIZE
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

	// Seg 3: __LINKEDIT
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (linkedit_seg - base), _MO_PAGE_SIZE, linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1: libSystem.B.dylib
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	fill 64, 0
end

// ---- 1c. libSystem Chained-Fixups macOS ARM64 Mach-O Header with __DATA,__bss S_ZEROFILL (10 load commands) ----
// __DATA holds the 16 KiB file-backed GOT page (__data) followed by page-aligned S_ZEROFILL (__bss) at:
//   bss_base = mo.TEXT_VMADDR + (data_seg - base) + _MO_PAGE_SIZE
// __LINKEDIT follows __DATA + __bss in VM (non-overlapping) and follows data_seg on disk (`fileoff = linkedit_seg - base`).
region hdr_libsystem_bss(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, bss_size, uuid0=0x676f796b, uuid1=0x7379736c, uuid2=0x346d6574, uuid3=0x6e69626d)
_mo_sys_bss_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 10, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (16 KiB GOT page + S_ZEROFILL __bss)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE * 2
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base)
	qword _MO_PAGE_SIZE + ((bss_size + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword data_seg - base, _MO_PAGE_SIZE
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 2, 0
	// Section 0: __data (file-backed 16 KiB GOT page)
	byte "__data", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), _MO_PAGE_SIZE
	dword data_seg - base, 3, 0, 0, mo.S_REGULAR, 0, 0, 0
	// Section 1: __bss (S_ZEROFILL, offset=0)
	byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base) + _MO_PAGE_SIZE, bss_size
	dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

	// Seg 3: __LINKEDIT (non-overlapping VM after __DATA+__bss; fileoff at linkedit_seg)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base) + _MO_PAGE_SIZE + ((bss_size + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword _MO_PAGE_SIZE
	qword linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1: libSystem.B.dylib
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 3 + 16 + 32 + 56 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
	fill 64, 0
end

// ---- 2. Metal + libobjc Chained-Fixups Mach-O Header (12 load commands) ----
region hdr_metal(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, uuid0=0x676f796b, uuid1=0x346d6572, uuid2=0x6174656d, uuid3=0x6e69626c)
_mo_mtl_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 12, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (16 KiB GOT page)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), _MO_PAGE_SIZE, data_seg - base, _MO_PAGE_SIZE
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

	// Seg 3: __LINKEDIT
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (linkedit_seg - base), _MO_PAGE_SIZE, linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1: libSystem.B.dylib
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0

	// Ordinal 2: libobjc.A.dylib
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
	byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0

	// Ordinal 3: Metal.framework
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
	byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	fill 64, 0
end

// ---- 3. MetalProcs 6-Slot GOT Page (__DATA) & Matching LC_DYLD_CHAINED_FIXUPS (__LINKEDIT) ----
region got_metal
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // _MTLCreateSystemDefaultDevice
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2   // _sel_registerName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3   // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4   // _objc_autoreleasePoolPush
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5   // _objc_autoreleasePoolPop
align _MO_PAGE_SIZE
end

region fixups_metal(base, data_seg, linkedit_seg)
_mo_cf_mtl:
	dword 0, .starts - linkedit_seg, .imports - linkedit_seg, .syms - linkedit_seg
	dword 6, mo.DYLD_CHAINED_IMPORT, 0, 0
.starts:
	dword 4, 0, 0, .seg_data - .starts, 0, 0
.seg_data:
	dword 24
	word  _MO_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - base
	dword 0
	word  1, 0
.imports:
	dword 3 | ((.s0 - .syms) << 9)
	dword 2 | ((.s1 - .syms) << 9)
	dword 2 | ((.s2 - .syms) << 9)
	dword 2 | ((.s3 - .syms) << 9)
	dword 2 | ((.s4 - .syms) << 9)
	dword 2 | ((.s5 - .syms) << 9)
.syms:
	byte 0
.s0: byte "_MTLCreateSystemDefaultDevice", 0
.s1: byte "_objc_getClass", 0
.s2: byte "_sel_registerName", 0
.s3: byte "_objc_msgSend", 0
.s4: byte "_objc_autoreleasePoolPush", 0
.s5: byte "_objc_autoreleasePoolPop", 0
align 16
end

// ---- 4. Metal + AppKit + CoreGraphics + libobjc Chained-Fixups Header (14 load commands) ----
region hdr_metal_cocoa(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, uuid0=0x676f796b, uuid1=0x61757161, uuid2=0x6d346d72, uuid3=0x65727570)
_mo_mc_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 14, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), _MO_PAGE_SIZE, data_seg - base, _MO_PAGE_SIZE
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 0, 0

	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (linkedit_seg - base), _MO_PAGE_SIZE, linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1..5: libSystem, libobjc, Metal, AppKit, CoreGraphics
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
	byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
	byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x0ad71485, 0x002d0000
	byte "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x08020106, 0x00400000
	byte "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics", 0, 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	fill 64, 0
end

// Combined GOT: MetalProcs at +0 (48B), DarwinProcs at +48 (112B), MacExtProcs at +160 (48B) = 208B
region got_metal_cocoa
// MetalProcs (+0..+40)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0    // _MTLCreateSystemDefaultDevice
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1    // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2    // _sel_registerName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3    // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4    // _objc_autoreleasePoolPush
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5    // _objc_autoreleasePoolPop
// DarwinProcs (+48..+152)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1    // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2    // _sel_registerName
if_arch x86_64
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3    // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 18   // _objc_msgSend_stret
else
	qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3    // _objc_msgSend
	qword 0                                                                 // objc_msgSend_stret (unused on arm64)
end
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4    // _objc_autoreleasePoolPush
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5    // _objc_autoreleasePoolPop
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6    // _CGColorSpaceCreateDeviceRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7    // _CGColorSpaceRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 8    // _CGDataProviderCreateWithData
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 9    // _CGDataProviderRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 10   // _CGImageCreate
	qword mo.DYLD_CHAINED_BIND64 | (6 << mo.DYLD_CHAINED_NEXT_SHIFT) | 11   // _CGImageRelease
	qword 0                                                                 // ns_string_from_utf8 (optional)
	qword 0                                                                 // default_run_loop_mode (optional)
// MacExtProcs (+160..+200)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 12   // _CGColorSpaceCreateWithName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 13   // _kCGColorSpaceSRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 14   // _CGAssociateMouseAndMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 15   // _CGWarpMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 16   // _CGDisplayHideCursor
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 17   // _CGDisplayShowCursor
align _MO_PAGE_SIZE
end

region fixups_metal_cocoa(base, data_seg, linkedit_seg)
_mo_cf_mc:
	dword 0, .starts - linkedit_seg, .imports - linkedit_seg, .syms - linkedit_seg
	if_arch x86_64
		dword 19, mo.DYLD_CHAINED_IMPORT, 0, 0
	else
		dword 18, mo.DYLD_CHAINED_IMPORT, 0, 0
	end
.starts:
	dword 4, 0, 0, .seg_data - .starts, 0, 0
.seg_data:
	dword 24
	word  _MO_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - base
	dword 0
	word  1, 0
.imports:
	dword 3 | ((.s0 - .syms) << 9)
	dword 2 | ((.s1 - .syms) << 9)
	dword 2 | ((.s2 - .syms) << 9)
	dword 2 | ((.s3 - .syms) << 9)
	dword 2 | ((.s4 - .syms) << 9)
	dword 2 | ((.s5 - .syms) << 9)
	dword 5 | ((.s6 - .syms) << 9)
	dword 5 | ((.s7 - .syms) << 9)
	dword 5 | ((.s8 - .syms) << 9)
	dword 5 | ((.s9 - .syms) << 9)
	dword 5 | ((.s10 - .syms) << 9)
	dword 5 | ((.s11 - .syms) << 9)
	dword 5 | ((.s12 - .syms) << 9)
	dword 5 | ((.s13 - .syms) << 9)
	dword 5 | ((.s14 - .syms) << 9)
	dword 5 | ((.s15 - .syms) << 9)
	dword 5 | ((.s16 - .syms) << 9)
	dword 5 | ((.s17 - .syms) << 9)
	if_arch x86_64
		dword 2 | ((.s18 - .syms) << 9)
	end
.syms:
	byte 0
.s0:  byte "_MTLCreateSystemDefaultDevice", 0
.s1:  byte "_objc_getClass", 0
.s2:  byte "_sel_registerName", 0
.s3:  byte "_objc_msgSend", 0
.s4:  byte "_objc_autoreleasePoolPush", 0
.s5:  byte "_objc_autoreleasePoolPop", 0
.s6:  byte "_CGColorSpaceCreateDeviceRGB", 0
.s7:  byte "_CGColorSpaceRelease", 0
.s8:  byte "_CGDataProviderCreateWithData", 0
.s9:  byte "_CGDataProviderRelease", 0
.s10: byte "_CGImageCreate", 0
.s11: byte "_CGImageRelease", 0
.s12: byte "_CGColorSpaceCreateWithName", 0
.s13: byte "_kCGColorSpaceSRGB", 0
.s14: byte "_CGAssociateMouseAndMouseCursorPosition", 0
.s15: byte "_CGWarpMouseCursorPosition", 0
.s16: byte "_CGDisplayHideCursor", 0
.s17: byte "_CGDisplayShowCursor", 0
if_arch x86_64
	.s18: byte "_objc_msgSend_stret", 0
end
align 16
end

// ---- 5. AppKit + CoreGraphics + libobjc Chained-Fixups Header with __DATA,__bss S_ZEROFILL (13 load commands, NO Metal) ----
// __DATA holds the file-backed GOT/data pages (__data [data_seg..data_end)) followed by page-aligned S_ZEROFILL (__bss).
// __LINKEDIT follows __DATA + __bss in VM (non-overlapping) and follows data on disk (`fileoff = linkedit_seg - base`).
region hdr_cocoa_bss(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, bss_size, uuid0=0x676f796b, uuid1=0x6f636f63, uuid2=0x625f6163, uuid3=0x34367373, data_end=data_seg + _MO_PAGE_SIZE)
_mo_cocoa_bss_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 13, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (__data [data_seg..data_end) + S_ZEROFILL __bss)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE * 2
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base)
	qword (((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	qword data_seg - base, data_end - data_seg
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 2, 0
	// Section 0: __data (file-backed)
	byte "__data", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), data_end - data_seg
	dword data_seg - base, 3, 0, 0, mo.S_REGULAR, 0, 0, 0
	// Section 1: __bss (S_ZEROFILL, offset=0)
	byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_end - base), bss_size
	dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

	// Seg 3: __LINKEDIT (non-overlapping VM after __DATA+__bss; fileoff at linkedit_seg)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base) + ((((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword _MO_PAGE_SIZE
	qword linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1..4: libSystem, libobjc, AppKit, CoreGraphics (no Metal.framework)
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
	byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x0ad71485, 0x002d0000
	byte "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x08020106, 0x00400000
	byte "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics", 0, 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 3 + 16 + 32 + 56 + 56 + 88 + 104 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
	fill 64, 0
end

// Cocoa-only GOT: DarwinProcs at +0 (112B), full MacExtProcs at +112 (48B) = 160B
region got_cocoa
// DarwinProcs (+0..+104)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0    // _objc_getClass
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1    // _sel_registerName
if_arch x86_64
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2    // _objc_msgSend
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 17   // _objc_msgSend_stret
else
	qword mo.DYLD_CHAINED_BIND64 | (4 << mo.DYLD_CHAINED_NEXT_SHIFT) | 2    // _objc_msgSend
	qword 0                                                                 // objc_msgSend_stret (unused on arm64)
end
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 3    // _objc_autoreleasePoolPush
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 4    // _objc_autoreleasePoolPop
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 5    // _CGColorSpaceCreateDeviceRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 6    // _CGColorSpaceRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 7    // _CGDataProviderCreateWithData
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 8    // _CGDataProviderRelease
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 9    // _CGImageCreate
	qword mo.DYLD_CHAINED_BIND64 | (6 << mo.DYLD_CHAINED_NEXT_SHIFT) | 10   // _CGImageRelease
	qword 0                                                                 // ns_string_from_utf8 (optional)
	qword 0                                                                 // default_run_loop_mode (optional)
// MacExtProcs (+112..+152)
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 11   // _CGColorSpaceCreateWithName
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 12   // _kCGColorSpaceSRGB
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 13   // _CGAssociateMouseAndMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 14   // _CGWarpMouseCursorPosition
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 15   // _CGDisplayHideCursor
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 16   // _CGDisplayShowCursor
align _MO_PAGE_SIZE
end

region fixups_cocoa(base, data_seg, linkedit_seg)
_mo_cf_cocoa:
	dword 0, .starts - linkedit_seg, .imports - linkedit_seg, .syms - linkedit_seg
	if_arch x86_64
		dword 18, mo.DYLD_CHAINED_IMPORT, 0, 0
	else
		dword 17, mo.DYLD_CHAINED_IMPORT, 0, 0
	end
.starts:
	dword 4, 0, 0, .seg_data - .starts, 0, 0
.seg_data:
	dword 24
	word  _MO_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - base
	dword 0
	word  1, 0
.imports:
	dword 2 | ((.s0 - .syms) << 9)
	dword 2 | ((.s1 - .syms) << 9)
	dword 2 | ((.s2 - .syms) << 9)
	dword 2 | ((.s3 - .syms) << 9)
	dword 2 | ((.s4 - .syms) << 9)
	dword 4 | ((.s5 - .syms) << 9)
	dword 4 | ((.s6 - .syms) << 9)
	dword 4 | ((.s7 - .syms) << 9)
	dword 4 | ((.s8 - .syms) << 9)
	dword 4 | ((.s9 - .syms) << 9)
	dword 4 | ((.s10 - .syms) << 9)
	dword 4 | ((.s11 - .syms) << 9)
	dword 4 | ((.s12 - .syms) << 9)
	dword 4 | ((.s13 - .syms) << 9)
	dword 4 | ((.s14 - .syms) << 9)
	dword 4 | ((.s15 - .syms) << 9)
	dword 4 | ((.s16 - .syms) << 9)
	if_arch x86_64
		dword 2 | ((.s17 - .syms) << 9)
	end
.syms:
	byte 0
.s0:  byte "_objc_getClass", 0
.s1:  byte "_sel_registerName", 0
.s2:  byte "_objc_msgSend", 0
.s3:  byte "_objc_autoreleasePoolPush", 0
.s4:  byte "_objc_autoreleasePoolPop", 0
.s5:  byte "_CGColorSpaceCreateDeviceRGB", 0
.s6:  byte "_CGColorSpaceRelease", 0
.s7:  byte "_CGDataProviderCreateWithData", 0
.s8:  byte "_CGDataProviderRelease", 0
.s9:  byte "_CGImageCreate", 0
.s10: byte "_CGImageRelease", 0
.s11: byte "_CGColorSpaceCreateWithName", 0
.s12: byte "_kCGColorSpaceSRGB", 0
.s13: byte "_CGAssociateMouseAndMouseCursorPosition", 0
.s14: byte "_CGWarpMouseCursorPosition", 0
.s15: byte "_CGDisplayHideCursor", 0
.s16: byte "_CGDisplayShowCursor", 0
if_arch x86_64
	.s17: byte "_objc_msgSend_stret", 0
end
align 16
end

// ---- 6. Metal + AppKit + CoreGraphics + libobjc Chained-Fixups Header with __DATA,__bss S_ZEROFILL (14 load commands) ----
// Pairs with `got_metal_cocoa` and `fixups_metal_cocoa`.
region hdr_metal_cocoa_bss(entry, base, text_end, data_seg, linkedit_seg, linkedit_end, bss_size, uuid0=0x676f796b, uuid1=0x61757161, uuid2=0x6d346d72, uuid3=0x62737334, data_end=data_seg + _MO_PAGE_SIZE)
_mo_mc_bss_hdr:
	dword mo.MH_MAGIC_64, _MO_CPU_TYPE, _MO_CPU_SUBTYPE, mo.MH_EXECUTE
	dword 14, .cmds_end - .cmds_start
	dword mo.MH_NOUNDEFS | mo.MH_DYLDLINK | mo.MH_TWOLEVEL | mo.MH_PIE, 0
.cmds_start:
	// Seg 0: __PAGEZERO
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__PAGEZERO", 0, 0, 0, 0, 0, 0
	qword 0, mo.PAGEZERO_SIZE, 0, 0
	dword mo.VM_PROT_NONE, mo.VM_PROT_NONE, 0, 0

	// Seg 1: __TEXT + __text
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR, data_seg - base, 0, data_seg - base
	dword mo.VM_PROT_RX, mo.VM_PROT_RX, 1, 0
	byte "__text", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__TEXT", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (entry - base), text_end - entry
	dword entry - base, 2, 0, 0, mo.S_ATTR_TEXT, 0, 0, 0

	// Seg 2: __DATA (__data [data_seg..data_end) + S_ZEROFILL __bss)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE + mo.SECTION_64_SIZE * 2
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base)
	qword (((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1)
	qword data_seg - base, data_end - data_seg
	dword mo.VM_PROT_RW, mo.VM_PROT_RW, 2, 0
	// Section 0: __data (file-backed)
	byte "__data", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base), data_end - data_seg
	dword data_seg - base, 3, 0, 0, mo.S_REGULAR, 0, 0, 0
	// Section 1: __bss (S_ZEROFILL, offset=0)
	byte "__bss", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	byte "__DATA", 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_end - base), bss_size
	dword 0, 4, 0, 0, mo.S_ZEROFILL, 0, 0, 0

	// Seg 3: __LINKEDIT (non-overlapping VM after __DATA+__bss; fileoff at linkedit_seg)
	dword mo.LC_SEGMENT_64, mo.SEGMENT_CMD_64_SIZE
	byte "__LINKEDIT", 0, 0, 0, 0, 0, 0
	qword mo.TEXT_VMADDR + (data_seg - base) + ((((data_end - data_seg) + bss_size) + _MO_PAGE_SIZE - 1) & ~(_MO_PAGE_SIZE - 1))
	qword _MO_PAGE_SIZE
	qword linkedit_seg - base, linkedit_end - linkedit_seg
	dword mo.VM_PROT_READ, mo.VM_PROT_READ, 0, 0

	dword mo.LC_DYLD_CHAINED_FIXUPS, 16
	dword linkedit_seg - base, linkedit_end - linkedit_seg

	dword mo.LC_LOAD_DYLINKER, 32, 12
	byte "/usr/lib/dyld", 0, 0, 0, 0, 0, 0, 0

	// Ordinal 1..5: libSystem, libobjc, Metal, AppKit, CoreGraphics
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x054f2803, 0x00010000
	byte "/usr/lib/libSystem.B.dylib", 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 56, 24, 2, 0x00e40000, 0x00010000
	byte "/usr/lib/libobjc.A.dylib", 0, 0, 0, 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x017f0100, 0x00010000
	byte "/System/Library/Frameworks/Metal.framework/Versions/A/Metal", 0, 0, 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 88, 24, 2, 0x0ad71485, 0x002d0000
	byte "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit", 0, 0, 0
	dword mo.LC_LOAD_DYLIB, 104, 24, 2, 0x08020106, 0x00400000
	byte "/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics", 0, 0, 0, 0, 0, 0, 0

	dword mo.LC_BUILD_VERSION, mo.BUILD_VER_CMD_SIZE
	dword mo.PLATFORM_MACOS, 0x000e0000, 0x000e0000, 0

	dword mo.LC_UUID, mo.UUID_CMD_SIZE
	dword uuid0, uuid1, uuid2, uuid3

	dword mo.LC_MAIN, mo.ENTRY_POINT_CMD_SIZE
	qword entry - base, 0
.cmds_end:
	assert (.cmds_end - .cmds_start) == (mo.SEGMENT_CMD_64_SIZE * 4 + mo.SECTION_64_SIZE * 3 + 16 + 32 + 56 + 56 + 88 + 88 + 104 + mo.BUILD_VER_CMD_SIZE + mo.UUID_CMD_SIZE + mo.ENTRY_POINT_CMD_SIZE)
	fill 64, 0
end

// ---- 7. libSystem 2-Slot W^X JIT GOT (__DATA) & Matching LC_DYLD_CHAINED_FIXUPS (__LINKEDIT) ----
// Matches `std/os/vm.asm`'s `JitProcs` struct:
//   +0: _pthread_jit_write_protect_np
//   +8: _sys_icache_invalidate
// Pairs with `hdr_libsystem` / `hdr_libsystem_bss` (or any header where Ordinal 1 is libSystem.B.dylib).
region got_jit
	qword mo.DYLD_CHAINED_BIND64 | (2 << mo.DYLD_CHAINED_NEXT_SHIFT) | 0   // _pthread_jit_write_protect_np
	qword mo.DYLD_CHAINED_BIND64 | (0 << mo.DYLD_CHAINED_NEXT_SHIFT) | 1   // _sys_icache_invalidate
align _MO_PAGE_SIZE
end

region fixups_jit(base, data_seg, linkedit_seg)
_mo_cf_jit:
	dword 0, .starts - linkedit_seg, .imports - linkedit_seg, .syms - linkedit_seg
	dword 2, mo.DYLD_CHAINED_IMPORT, 0, 0
.starts:
	dword 4, 0, 0, .seg_data - .starts, 0, 0
.seg_data:
	dword 24
	word  _MO_PAGE_SIZE, mo.DYLD_CHAINED_PTR_64
	qword data_seg - base
	dword 0
	word  1, 0
.imports:
	dword 1 | ((.s0 - .syms) << 9)
	dword 1 | ((.s1 - .syms) << 9)
.syms:
	byte 0
.s0: byte "_pthread_jit_write_protect_np", 0
.s1: byte "_sys_icache_invalidate", 0
align 16
end

// ---- 8. Standard macOS `_start` Stub Calling `entry_fn(argc, argv, envp) -> exit_code` ----
// Emits `_start:` (accessible as `<alias>._start`), preserves dyld's LC_MAIN `(argc, argv, envp)`
// arguments, aligns SP to 16 bytes, calls `entry_fn(argc, argv, envp)` via PIE-safe PC-relative
// call/bl, and exits cleanly via XNU `SYS_EXIT` with `entry_fn`'s return value.
region start_main(entry_fn)
if_arch aarch64
	align 4
end
_start:
	if_arch x86_64
		and rsp, -16                    // 16-byte align stack before call (SysV / Darwin x86-64)
		call entry_fn
		mov rdi, rax                    // exit code = entry_fn return value
		mov eax, 0x2000000 | dar.SYS_EXIT
		syscall
	elseif_arch aarch64
		mov x9, sp
		and x9, x9, -16                 // 16-byte align stack (Darwin ARM64)
		mov sp, x9
		bl entry_fn
		mov x16, dar.SYS_EXIT           // XNU SYS_EXIT (x0 holds exit code)
		svc 0x80
	else
		assert 0
	end
end
