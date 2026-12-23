import "std/host_exe.asm" as host
import "std/os/fs.asm" as osfs
import "std/os/vm.asm" as vm
import "std/str.asm" as strings
import "std/fmt.asm" as fmt
import "std/mem.asm" as mem
import "std/ds/writer.asm" as writer
import "std/hash/crc32c.asm" as crc
import "std/enc/codec.asm" as codec
import "std/draw2d/blit.asm" as blit
import "std/draw2d/color.asm" as color
import "std/draw2d/blur.asm" as blur
import "std/math/fixed.asm" as fixed
import "std/compress/deflate.asm" as deflate
import "std/image/png.asm" as png
import "std/vex/vex.asm" as vex
import "std/svg/document.asm" as svg
import "std/font/glyf3.asm" as font
import "std/font/glyf3_svg.asm" as glyph_svg
import "std/font/glyf3_meta.asm" as metadata
import "std/font/glyf3_pack.asm" as packs
import "std/font/glyf3_icon.asm" as icons
import "std/vex/filled.asm" as filled
import "std/vex/geometry.asm" as geo
import "std/font/glyf3_source.asm" as source
import "std/font/sfnt.asm" as sfnt
import "build/glyf/cli.asm" as cli

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=cli.main)
emit osfs.text
emit vm.text
emit strings.text
emit fmt.text
emit mem.text
emit writer.text
emit crc.text
emit crc.rodata
emit codec.text
emit codec.rodata
emit blit.text
emit color.text
emit color.rodata
emit blur.text
emit fixed.text
emit fixed.rodata
emit deflate.text
emit deflate.rodata
emit png.text
emit vex.text
emit vex.rodata
emit svg.text
emit svg.rodata
emit font.text
emit glyph_svg.text
emit glyph_svg.rodata
emit metadata.text
emit metadata.rodata
emit packs.text
emit icons.text
emit icons.rodata
emit geo.text
emit source.text
emit source.rodata
emit filled.text
emit filled.rodata
emit sfnt.text
emit cli.text
emit cli.rodata
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
