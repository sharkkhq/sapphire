import "std/host_exe.asm" as host
import "std/os/fs.asm" as osfs
import "std/os/vm.asm" as vm
import "std/str.hydro" as strings
import "std/fmt.hydro" as fmt
import "std/mem.hydro" as mem
import "std/ds/writer.hydro" as writer
import "std/hash/crc32c.hydro" as crc
import "std/enc/codec.hydro" as codec
import "std/bifrost/color.hydro" as color
import "std/math/fixed.hydro" as fixed
import "std/compress/deflate.hydro" as deflate
import "std/image/png.hydro" as png
import "std/vex/vex.hydro" as vex
import "std/svg/document.hydro" as svg
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_svg.hydro" as glyph_svg
import "std/font/glyf3_meta.hydro" as metadata
import "std/font/glyf3_pack.hydro" as packs
import "std/font/glyf3_icon.hydro" as icons
import "std/vex/filled.hydro" as filled
import "std/vex/geometry.hydro" as geo
import "std/font/glyf3_source.hydro" as source
import "std/font/sfnt.hydro" as sfnt
import "std/font/glyf3_convert.hydro" as conversion
import "cli.hydro" as cli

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
emit color.text
emit color.rodata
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
emit conversion.text
emit cli.text
emit cli.rodata
align host.PAGE_SIZE
text_end:
	emit host.footer
mem_end:
