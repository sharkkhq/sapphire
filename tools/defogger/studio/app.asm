// Native Milotic frontend for Defogger.
// Embeds styles/system.css, app.uiml, app.css + Milotic renderer, WB analysis engine & studio code.

import "std/storage/atomic_file.asm" as atomic
import "std/mem.hydro" as mem
import "std/mem_simd.hydro" as spmem
import "std/scan.hydro" as scan
import "std/arch/cpu.asm" as scpu
import "std/enc/codec.hydro" as codec
import "std/compress/deflate.hydro" as deflate
import "std/compress/lz4.hydro" as lz4
import "std/image/png.hydro" as imgpng
import "std/draw2d/blit.hydro" as blit
import "simd_ops.asm" as simd_ops
import "std/abi/window.asm" as wabi
import "std/os/window.asm" as oswin
import "std/os/time.asm" as ostime
import "std/os/vm.asm" as osvm
import "std/os/fs.asm" as osfs
if_abi linux
	import "std/os/linux.asm" as lsys
	import "std/os/wayland.asm" as wl_os
	import "std/os/x11.asm" as x11_os
	import "std/os/linux_window.asm" as lwin
elseif_abi darwin
	import "std/os/macos_window.asm" as mac
end
import "std/math/fixed.hydro" as math
import "ui_color.asm" as color
import "ui_motion.asm" as motion
import "ui_surface.asm" as surf
import "ui_effects.asm" as effects
// Emit the same module that Milotic's generated renderer imports.
if_const cli_defined(MILOTIC_BUNDLED_GLYF)
	import "font_glyf.asm" as font
else
	import "std/font/glyf.hydro" as font
end
import "std/hash/crc32c.hydro" as crc32c
import "std/vex/vex.hydro" as vec
import "std/unicode.hydro" as uprops
import "types.hydro" as mtypes
import "signals.hydro" as msignals
import "render_sink.hydro" as msink
import "uiml.hydro" as muiml
import "css.hydro" as mcss
import "layout.hydro" as mlay
import "desktop_preview.hydro" as mprev
import "render.hydro" as mren
import "milotic.hydro" as milotic
import "c_api.hydro" as capi
import "embedded_assets.asm" as eassets
import "host/sys_fonts.hydro" as sysf
import "std/ir/semir.hydro" as semir
import "defogger/wb/buf.hydro" as wb
import "defogger/wb/loader.hydro" as ldr
import "defogger/wb/decode.hydro" as dec
import "defogger/wb/analysis.hydro" as anal
import "defogger/wb/doctor.hydro" as doc
import "defogger/wb/project.hydro" as proj
import "defogger/wb/correlate.hydro" as corr
import "defogger/wb/config.hydro" as wbcfg
import "cfg_render.hydro" as cfgr
import "studio.hydro" as studio

region text, align=16

// Entry wrapper: build StudioAssets on the stack and pass (argc, argv, envp, &assets).
run:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
		let t0 @ abi.t0
		frame save abi.lr, locals(assets: u8[studio.StudioAssets.SIZE]), align 16
			addr @t0, studio_title_z
			mem64[stack + frame.assets + studio.StudioAssets.title] = t0
			addr @t0, studio_app_id_z
			mem64[stack + frame.assets + studio.StudioAssets.app_id] = t0
			addr @t0, _sys_css_start
			mem64[stack + frame.assets + studio.StudioAssets.sys_css] = t0
			movi @t0, _sys_css_end - _sys_css_start
			mem64[stack + frame.assets + studio.StudioAssets.sys_css_len] = t0
			addr @t0, _uiml_start
			mem64[stack + frame.assets + studio.StudioAssets.uiml] = t0
			movi @t0, _uiml_end - _uiml_start
			mem64[stack + frame.assets + studio.StudioAssets.uiml_len] = t0
			addr @t0, _css_start
			mem64[stack + frame.assets + studio.StudioAssets.css] = t0
			movi @t0, _css_end - _css_start
			mem64[stack + frame.assets + studio.StudioAssets.css_len] = t0
			addr_stack @a3, frame.assets
			invoke studio.studio_main
		end
		ret
	end

	emit_once atomic.all_text
	emit_once mem.text
	emit_once spmem.text
	emit_once scan.text
	emit_once scan.text_simd
	emit_once scpu.text
	emit_once simd_ops.text
if_arch x86_64
	emit_once simd_ops.text_dispatch
	emit_once simd_ops.text_avx2
end
	emit_once blit.text
	emit_once ostime.text
	emit_once osvm.text
	emit_once osvm.text_jit
	emit_once osfs.text
	emit_once oswin.text
if_abi linux
	emit_once lsys.text
	emit_once lsys.ipc
	emit_once lsys.net
	emit_once wl_os.text
	emit_once x11_os.text
	emit_once lwin.text
elseif_abi darwin
	emit_once mac.text
end
	emit_once math.text
	emit_once color.text
	emit_once motion.text
	emit_once surf.text
	emit_once effects.text
	emit_once crc32c.text
	emit_once font.text
	emit_once vec.text
	emit_once uprops.text_props
	emit_once mtypes.text
	emit_once msignals.text
	emit_once msink.text
	emit_once muiml.text
	emit_once mcss.text
	emit_once mlay.text
	emit_once mprev.text
	emit_once mren.text
	emit_once milotic.text
	emit_once capi.text
	emit_once eassets.icons_text
	emit_once eassets.fonts_text
	emit_once sysf.text
	emit_once deflate.text
	emit_once lz4.text
	emit_once codec.text
	emit_once imgpng.text
	emit_once semir.text
	emit_once wb.text
	emit_once ldr.text
	emit_once dec.text
	emit_once anal.text
	emit_once doc.text
	emit_once proj.text
	emit_once corr.text
	emit_once wbcfg.text
	emit_once cfgr.text
	emit_once studio.text
end

region rodata, align=16
	emit_once deflate.rodata
	emit_once crc32c.rodata
	emit_once codec.rodata
	emit_once math.rodata
	emit_once color.rodata
	emit_once vec.rodata
	emit_once uprops.rodata_props
	emit_once mtypes.rodata
	emit_once msignals.rodata
	emit_once msink.rodata
	emit_once muiml.rodata
	emit_once mcss.rodata
	emit_once mlay.rodata
	emit_once mprev.rodata
	emit_once mren.rodata
	emit_once milotic.rodata
	emit_once eassets.icons_rodata
	emit_once eassets.fonts_rodata
	emit_once sysf.rodata
	emit_once simd_ops.rodata
	emit_once scan.rodata
	emit_once semir.rodata
	emit_once ldr.rodata
	emit_once dec.rodata
	emit_once anal.rodata
	emit_once doc.rodata
	emit_once proj.rodata
	emit_once corr.rodata
	emit_once wbcfg.rodata
	emit_once cfgr.rodata
	emit_once studio.rodata

align 16
studio_title_z:
	byte "Defogger Studio", 0
studio_app_id_z:
	byte "com.sharkkhq.defogger.studio", 0
	align 16
_sys_css_start:
	incbin "styles/system.css"
_sys_css_end:
	byte 0
	align 16
_uiml_start:
	incbin "./app.uiml"
_uiml_end:
	byte 0
	align 16
_css_start:
	incbin "./app.css"
_css_end:
	byte 0
end
