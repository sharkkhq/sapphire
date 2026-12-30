#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_glyf_shaped_mtsdf.sh"
check_modules std/bifrost/glyph_{atlas,batch,outline}.hydro
cat > "$TMP/extra.asm" <<'EOF'
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/surface.hydro" as blit
import "std/bifrost/color.hydro" as color
import "std/bifrost/glyf_draw.hydro" as reference
import "std/bifrost/glyph_atlas.hydro" as atlas
import "std/bifrost/glyph_batch.hydro" as batch
import "std/bifrost/glyph_outline.hydro" as outline
import "std/vex/rast.hydro" as rast
import "std/math/fixed.hydro" as fixed
emit fixed.rodata
emit fixed.text
emit rast.rodata
emit rast.text
emit outline.text
emit bf.core
emit ui.text
emit blit.text
emit color.text
emit color.rodata
emit reference.text
emit atlas.text
emit batch.text
EOF
cat > "$TMP/test.hydro" <<'EOF'
import "std/font/glyf3.hydro" as font
import "std/font/glyf3_run.hydro" as runs
import "std/bifrost/glyph_atlas.hydro" as atlas
import "std/bifrost/glyph_batch.hydro" as batch
import "std/bifrost/glyf_draw.hydro" as reference
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/types.asm" as bt
import "std/bifrost/surface.hydro" as blit
import "std/bifrost/glyph_outline.hydro" as outline
import "std/vex/rast.hydro" as rast
region text
	function compare(req: *const runs.Request, a: *atlas.Atlas, line: *runs.Run, paint: *atlas.Paint, list: *atlas.Quad): u32
		local output: [2048]u32
		local expected: [2048]u32
		local dst: blit.BlitSurface
		local ref: blit.BlitSurface
		if blit.surface_init(&dst, &output[0], 64, 32, 64) ~= 0 or blit.surface_init(&ref, &expected[0], 64, 32, 64) ~= 0 then return 30 end
		blit.fill_rect(&dst, 0, 0, 64, 32, 0)
		blit.fill_rect(&ref, 0, 0, 64, 32, 0)
		blit.set_clip(&dst, 5, 3, 48, 29)
		blit.set_clip(&ref, 5, 3, 48, 29)
		if batch.draw(&dst, 8192, a, line, paint, list, 3) ~= 0 then return 31 end
		local direct: [3]atlas.Quad
		if batch.draw(&ref, 8192, nil, line, paint, &direct[0], 3) ~= 0 then return 32 end
		local i: u32 = 0
		local ink: u32 = 0
		while i < 2048 do
			if output[i] ~= expected[i] then return 33 end
			if output[i] ~= 0 then
				if i % 64 < 5 or i % 64 >= 48 or i / 64 < 3 or i / 64 >= 29 then return 34 end
				if (output[i] & 0xffffff) ~= (paint.argb & 0xffffff) or (output[i] >> 24) > (paint.argb >> 24) then return 35 end
				ink += output[i] >> 24
			end
			i += 1
		end
		if ink == 0 then return 36 end
		if line.ppem == 1024 then
			local one: font.Placement = { glyph = line.items[0].glyph, ..0 }
			local legacy: font.Run = { items = &one, capacity = 1, count = 1, ..0 }
			local target: reference.Target = { surface = &ref, bytes = 8192, x = 0, baseline = 24, argb = paint.argb }
			blit.fill_rect(&ref, 0, 0, 64, 32, 0)
			i = 0
			while i < line.count do
				one.glyph = line.items[i].glyph
				target.x = (paint.x + (line.items[i].x as i32)) / 64
				if reference.draw_run(&target, paint.pages[0].coverage, &legacy) ~= 0 then return 37 end
				i += 1
			end
		else
			local masks: [2]atlas.Pages
			masks[0] = { coverage = paint.pages[0].coverage, ..0 }
			masks[1] = masks[0]
			local small = paint[0]
			small.pages = &masks[0]
			blit.fill_rect(&ref, 0, 0, 64, 32, 0)
			if batch.draw(&ref, 8192, nil, line, &small, &direct[0], 3) ~= 0 then return 38 end
			if direct[0].x ~= list[0].x or direct[1].y ~= list[1].y then return 39 end
		end
		local error: u32 = 0
		i = 0
		while i < 2048 do
			local x = output[i] >> 24
			local y = expected[i] >> 24
			if x > y then error += x - y else error += y - x end
			i += 1
		end
		if error > 2048 * 10 then return 40 end
		local nodes: [4]outline.Node
		local points: [64]rast.VecPoint
		local contours: [64]rast.Contour
		local edges: [64]rast.Edge
		local arena: [1024]u64
		local storage: outline.Scratch = { nodes = &nodes[0], depth = 4, points = &points[0], contours = &contours[0], edges = &edges[0], capacity = 64, arena = &arena[0] as *u8, bytes = 8192 }
		blit.fill_rect(&ref, 0, 0, 64, 32, 0)
		i = 0
		while i < line.count do
			if outline.draw(&ref, 8192, req, &line.items[i], paint.x, paint.baseline, paint.argb, &storage) ~= 0 then return 41 end
			i += 1
		end
		local total: u32 = 0
		error = 0
		i = 0
		while i < 2048 do
			local x = output[i] >> 24
			local y = expected[i] >> 24
			total += y
			if x > y then error += x - y else error += y - x end
			i += 1
		end
		if total == 0 or error > 2048 * 10 then return 42 end
		blit.fill_rect(&dst, 0, 0, 64, 32, 0x60402010)
		blit.fill_rect(&ref, 0, 0, 64, 32, 0x60402010)
		if batch.draw(&dst, 8192, a, line, paint, list, 3) ~= 0 or batch.draw(&ref, 8192, nil, line, paint, &direct[0], 3) ~= 0 then return 43 end
		i = 0
		while i < 2048 do
			if output[i] ~= expected[i] then return 44 end
			i += 1
		end
		return 0
	end

	export function run(data: *const u8, length: u64, mask: u64, field: u64): u32
		local face: font.Face
		local coverage: font.Atlas
		local distance: font.Atlas
		if font.init(&face, data, length, 0) ~= 0 or font.init_atlas(&coverage, &data[length], mask) ~= 0 or font.init_atlas(&distance, &data[length + mask], field) ~= 0 then return 1 end
		local boxes: [16]runs.Box
		local sources: [2]runs.Source
		if runs.prepare(&sources[1], &face, &boxes[0], 16) ~= 0 then return 2 end
		local primary = face
		primary.codes = 2
		sources[0] = sources[1]
		sources[0].face = &primary
		local pages: [2]atlas.Pages
		pages[0] = { coverage = &coverage, distance = &distance }
		pages[1] = pages[0]
		local paint: atlas.Paint = { pages = &pages[0], faces = 2, generation = 1, x = 128, baseline = 1536, argb = 0x804080e0 }
		local req: runs.Request = { sources = &sources[0], faces = 2, text = "AVA", length = 3, ppem = 1024, generation = 1, ..0 }
		local spans: [3]runs.Span
		local scratch: [3]font.Placement
		local work: runs.Scratch = { spans = &spans[0], items = &scratch[0], capacity = 3 }
		local items: [3]runs.Glyph
		local line: runs.Run = { items = &items[0], capacity = 3, ..0 }
		local list: [3]atlas.Quad
		local slots: [2]atlas.Slot
		local dirty: [2]atlas.Rect
		local pixels: [4608]u8
		local image: atlas.Image = { pixels = &pixels[0], bytes = 4608, width = 48, height = 24, stride = 192 }
		local backing: [4800]u8
		local texture: bt.Texture = { cpu_va = &backing[0] as u64, pitch = 200, width = 48, height = 24, mip_levels = 1, format = bt.FMT_RGBA8, ..0 }
		local cache: atlas.Atlas
		if atlas.init(&cache, &image, 24, &slots[0], &dirty[0], 2) ~= 0 then return 3 end
		local vertices: [28]ui.UiVertex
		local indices: [42]u32
		local batches: [2]ui.UiBatch
		local uniforms: ui.UiUniforms
		local stream: ui.Ui2dBatcher = { batches = &batches[0], max_batches = 2, max_verts = 28, max_indices = 42, ..0 }
		stream.vb_buf.cpu_va = &vertices[0] as u64
		stream.ib_buf.cpu_va = &indices[0] as u64
		stream.ubo_buf.cpu_va = &uniforms as u64
		local epoch: u64 = 1
		while epoch <= 4 do
			if epoch == 3 then req.ppem = 1568 paint.x = 144 end
			if epoch == 4 then req.ppem = 1632 paint.x = -48 end
			if runs.shape(&req, &work, &line) ~= 0 or line.count ~= 3 or items[0].face ~= 0 or items[1].face ~= 1 then return 4 end
			local completed: u64 = 0
			if epoch >= 3 then completed = 2 end
			if atlas.begin(&cache, epoch, completed) ~= 0 then return 5 end
			if atlas.stage(&cache, &line, &paint, &list[0], 2) ~= font.NO_SPACE or cache.changes ~= 0 then return 6 end
			if atlas.stage(&cache, &line, &paint, &list[0], 3) ~= 0 then return 7 end
			if cache.occupied ~= 2 or list[0].slot ~= list[2].slot or list[0].slot == list[1].slot then return 8 end
			if epoch % 2 == 1 then
				if cache.changes ~= 2 or cache.upload_bytes ~= 3696 or dirty[0].width ~= 21 or dirty[1].height ~= 22 then return 9 end
			elseif cache.changes ~= 0 or cache.upload_bytes ~= 0 then return 10 end
			backing[192] = 123
			local uploaded, result = atlas.upload(&cache, &texture, 0)
			if result ~= 0 or uploaded ~= cache.upload_bytes or backing[192] ~= 123 then return 22 end
			local row: u32 = 0
			while row < 22 do
				local col: u32 = 0
				while col < 84 do
					if backing[row * 200 + col] ~= pixels[row * 192 + col] then return 23 end
					col += 1
				end
				row += 1
			end
			local status = compare(&req, &cache, &line, &paint, &list[0])
			if status ~= 0 then return status end
			if ui.begin(&stream, 64, 32) ~= 0 or ui.set_texture(&stream, 256) ~= 0 or ui.push_scissor(&stream, 5, 3, 43, 26) ~= 0 then return 11 end
			if batch.submit(&stream, &cache, &line, &list[0], 3, paint.argb) ~= 0 then return 12 end
			if stream.batch_count ~= 1 or stream.index_count ~= 18 or vertices[4].sx ~= list[1].x or vertices[4].sy ~= list[1].y or batches[0].scissor.x ~= 5 then return 13 end
			if epoch <= 2 and vertices[0].mode ~= ui.MODE_GLYPH_R8 then return 14 end
			if epoch > 2 and vertices[0].mode ~= ui.MODE_MSDF_GLYPH then return 15 end
			if ui.rect(&stream, 4.0, 4.0, 30.0, 24.0, 0xffffffff) ~= 0 or batch.submit(&stream, &cache, &line, &list[0], 3, paint.argb) ~= 0 then return 16 end
			if stream.batch_count ~= 1 or stream.index_count ~= 42 or vertices[12].mode ~= 0.0 or vertices[16].mode ~= vertices[0].mode then return 17 end
			if batch.submit(&stream, &cache, &line, &list[0], 3, paint.argb) ~= bt.ERR_OVERFLOW or stream.index_count ~= 42 then return 18 end
			if epoch == 2 then
				line.ppem = 1568
				if atlas.stage(&cache, &line, &paint, &list[0], 3) ~= font.NO_SPACE or cache.upload_bytes ~= 0 then return 19 end
				if atlas.reset(&cache, 1) ~= font.INVALID then return 20 end
			end
			epoch += 1
		end
		if atlas.begin(&cache, 5, 4) ~= 0 then return 24 end
		line.generation = 2
		if atlas.stage(&cache, &line, &paint, &list[0], 3) ~= font.INVALID then return 25 end
		paint.generation = 2
		if atlas.stage(&cache, &line, &paint, &list[0], 3) ~= 0 or cache.changes ~= 2 then return 26 end
		if atlas.reset(&cache, 5) ~= 0 or cache.occupied ~= 0 or batch.submit(&stream, &cache, &line, &list[0], 3, paint.argb) ~= bt.ERR_INVALID then return 21 end
		return 0
	end
end
EOF
run_fixture
echo 'A8 16px / MTSDF 24.5px: each cold 3696 bytes (2 rects), warm 0 bytes; 2/2 slots; 3 glyphs = 1 batch; 2 runs + rect = 1 batch'
