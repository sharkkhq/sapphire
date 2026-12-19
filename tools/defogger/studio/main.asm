// tools/defogger/studio/main.asm — Native Milotic + Defogger Studio Executable Spine
// Embeds styles/system.css, app.uiml, app.css + Milotic renderer, WB analysis engine & studio code.
// Builds on Linux ELF64 (sysv_x64 & aapcs64) with zero libc and zero dynamic heap.

import "std/host_exe.asm" as host
import "std/mem.asm" as mem
import "std/simd/mem.asm" as spmem
import "std/simd/scan.asm" as scan
import "std/simd/cpu.asm" as scpu
import "std/enc/codec.asm" as codec
import "std/compress/deflate.asm" as deflate
import "std/compress/lz4.asm" as lz4
import "std/gfx/png.asm" as png
import "std/image/png.asm" as imgpng
import "std/gfx/blit.asm" as blit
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
end
import "user/lib/gfx/math.asm" as math
import "user/lib/gfx/color.asm" as color
import "user/lib/gfx/motion.asm" as motion
import "user/lib/gfx/surface.asm" as surf
import "user/lib/gfx/blur_shadow.asm" as effects
import "user/lib/gfx/font.asm" as font
import "user/vex/vector.asm" as vec
import "types.asm" as mtypes
import "render_sink.asm" as msink
import "uiml.asm" as muiml
import "css.asm" as mcss
import "layout.asm" as mlay
import "desktop_preview.asm" as mprev
import "render.asm" as mren
import "milotic.asm" as milotic
import "c_api.asm" as capi
import "embedded_assets.asm" as eassets
import "host/sys_fonts.asm" as sysf
import "std/ir/semir.asm" as semir
import "defogger/wb/buf.asm" as wb
import "defogger/wb/loader.asm" as ldr
import "defogger/wb/decode.asm" as dec
import "defogger/wb/analysis.asm" as anal
import "defogger/wb/doctor.asm" as doc
import "defogger/wb/project.asm" as proj
import "defogger/wb/correlate.asm" as corr
import "defogger/wb/config.asm" as wbcfg
import "./cfg_render.asm" as cfgr
import "./studio.asm" as studio

org host.ORG_BASE

emit host.header_gui(entry=host._start, text_end=_text_end, data_start=_data_start, data_end=_data_end, mem_end=_mem_end)
emit host.start_main(entry_fn=_enter)

region text, align=16

// Entry wrapper: build StudioAssets on the stack and pass (argc, argv, envp, &assets).
_enter:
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

	emit mem.text
	emit spmem.text
	emit scan.text
	emit scan.text_simd
	emit scpu.text
	emit simd_ops.text
	if_arch x86_64
		emit simd_ops.text_dispatch
		emit simd_ops.text_avx2
	end
	emit blit.text
	emit ostime.text
	emit osvm.text
	emit osvm.text_jit
	emit osfs.text
	emit oswin.text
	if_abi linux
		emit lsys.text
		emit lsys.ipc
		emit lsys.net
		emit wl_os.text
		emit x11_os.text
		emit lwin.text
	end
	emit math.text
	emit color.text
	emit motion.text
	emit surf.text
	emit effects.text
	emit font.text
	emit vec.text
	emit mtypes.text
	emit msink.text
	emit muiml.text
	emit mcss.text
	emit mlay.text
	emit mprev.text
	emit mren.text
	emit milotic.text
	emit capi.text
	emit eassets.icons_text
	emit eassets.fonts_text
	emit sysf.text
	emit deflate.text
	emit lz4.text
	emit codec.text
	emit png.text
	emit imgpng.text
	emit semir.text
	emit wb.text
	emit ldr.text
	emit dec.text
	emit anal.text
	emit doc.text
	emit proj.text
	emit corr.text
	emit wbcfg.text
	emit cfgr.text
	emit studio.text
end

region rodata, align=16
	emit deflate.rodata
	emit codec.rodata
	emit png.rodata
	emit math.rodata
	emit color.rodata
	emit vec.rodata
	emit mtypes.rodata
	emit msink.rodata
	emit muiml.rodata
	emit mcss.rodata
	emit mlay.rodata
	emit mprev.rodata
	emit mren.rodata
	emit milotic.rodata
	emit eassets.icons_rodata
	emit eassets.fonts_rodata
	emit sysf.rodata
	emit simd_ops.rodata
	emit scan.rodata
	emit semir.rodata
	emit ldr.rodata
	emit dec.rodata
	emit anal.rodata
	emit doc.rodata
	emit proj.rodata
	emit corr.rodata
	emit wbcfg.rodata
	emit cfgr.rodata
	emit studio.rodata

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

emit text
emit rodata

align host.PAGE_SIZE
_text_end:
_data_start:
	qword 0
_data_end:
_mem_end:
emit host.footer
