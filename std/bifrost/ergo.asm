// std/bifrost/ergo.asm — Layer 1: Bifrost Ergo — Zero-Cost Three.js-Inspired Ergonomic 3D/2D Facade
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Built on Bifrost Core (`std/bifrost/bifrost.asm`, `std/bifrost/types.asm`).
// Zero hidden globals, zero hidden heap, zero syscalls, zero artificial caps, 0 bytes emitted on import.
// Pay only for the regions you explicitly emit:
//   emit ergo.core   (Scene, Camera, Renderer, StaticBatch, DynamicMeshStream, PsoCache, Raycasting)
//   emit ergo.ui2d   (Portable 2D quad/sprite/R8-glyph/SDF-glyph/disc/rounded-rect/scissor batcher)
//   emit ergo.post   (PostChain HDR/Bloom/ACES, R32F+D32F ShadowMap, GpuCuller compute+SIMD)
//   emit ergo.anim   (Quat/SLERP, zero-cap AnimClip/AnimMixer, RGBA32F skin palette & CPU LBS)
//   emit ergo.debug  (Immediate 3D LineBatcher, PointBatcher & hardware bf.timestamp GpuProfiler)
//   emit ergo.assets (6-ABI sans-IO GLB 2.0 & Wavefront OBJ loaders, procedural geometry & mipmaps)
//   emit ergo.pack      (ergo_pack.text — SPK1/SIDX AssetPack + TEX1 + MEX1/MATS/SKEL loader)
//   emit ergo.pack_deps (Format & codec deps for ergo.pack: crc32c/blake3/lz4/zstd/spk/sidx/tex/mex; emit std/mem.asm once in host)
// Note: Built-in GPU/CPU shaders live in `std/bifrost/shaders.asm` and `std/bifrost/ui2d_shaders.asm`
//       and lower via `emit sh.<name> as <target>` / `emit uish.<name> as <target>`.

module_version 1, 0, 0

import "../hash/crc32c.asm" as crc32c
import "../crypto/blake3.asm" as blake3
import "../compress/lz4.asm" as lz4
import "../compress/zstd.asm" as zstd
import "../storage/spk.asm" as spk
import "../storage/sidx.asm" as sidx
import "../gfx/tex.asm" as tex
import "../gfx/tex_codec.asm" as tcodec
import "../gfx/mex.asm" as mex
import "../gfx/mex_mat.asm" as mmat
import "../gfx/mex_filter.asm" as mflt
import "../parse.asm" as prs
import "../json.asm" as json
import "scene.asm" as sc
import "ui2d.asm" as ui
import "ergo_post.asm" as post
import "ergo_anim.asm" as anim
import "ergo_debug.asm" as dbg
import "ergo_assets.asm" as ast
import "ergo_pack.asm" as pack

// ---- Zero-Byte Re-Exports: Core Scene, Camera, Renderer & PsoCache ----
alias sqrt_f32                 = sc.sqrt_f32
alias sincos_f32               = sc.sincos_f32
alias sin_f32                  = sc.sin_f32
alias cos_f32                  = sc.cos_f32
alias mat4_identity            = sc.mat4_identity
alias mat4_mul                 = sc.mat4_mul
alias mat4_invert              = sc.mat4_invert
alias mat4_trs                 = sc.mat4_trs
alias mat4_perspective         = sc.mat4_perspective
alias mat4_perspective_lh      = sc.mat4_perspective_lh
alias mat4_orthographic        = sc.mat4_orthographic
alias mat4_orthographic_lh     = sc.mat4_orthographic_lh
alias mat4_look_at             = sc.mat4_look_at
alias mat4_look_at_lh          = sc.mat4_look_at_lh
alias camera_set_handedness    = sc.camera_set_handedness
alias camera_set_matrices      = sc.camera_set_matrices
alias camera_set_layer_mask    = sc.camera_set_layer_mask
alias camera_project           = sc.camera_project
alias camera_unproject         = sc.camera_unproject
alias camera_screen_to_ray     = sc.camera_screen_to_ray
alias ray_intersect_sphere     = sc.ray_intersect_sphere
alias ray_intersect_aabb       = sc.ray_intersect_aabb
alias frustum_test_sphere      = sc.frustum_test_sphere
alias geo_plane                = sc.geo_plane
alias geo_box                  = sc.geo_box
alias geo_sphere               = sc.geo_sphere
alias geo_torus                = sc.geo_torus
alias vertex_set_rgba_pick     = sc.vertex_set_rgba_pick
alias static_batch_init        = sc.static_batch_init
alias static_batch_add         = sc.static_batch_add
alias static_batch_finish      = sc.static_batch_finish
alias dyn_stream_init          = sc.dyn_stream_init
alias dyn_stream_begin_frame   = sc.dyn_stream_begin_frame
alias dyn_stream_alloc         = sc.dyn_stream_alloc
alias mat_basic                = sc.mat_basic
alias mat_standard             = sc.mat_standard
alias mat_shader               = sc.mat_shader
alias scene_set_fog_desc       = sc.scene_set_fog_desc
alias scene_set_sky            = sc.scene_set_sky
alias scene_pack_lights_tex    = sc.scene_pack_lights_tex
alias node_set_layer_mask      = sc.node_set_layer_mask
alias node_set_pick_id         = sc.node_set_pick_id
alias node_set_instance_count  = sc.node_set_instance_count
alias node_set_indirect_count  = sc.node_set_indirect_count_va
alias renderer_pick_sample     = sc.renderer_pick_sample
alias render_to_target_ex      = sc.render_to_target_ex
alias pso_cache_init           = sc.pso_cache_init
alias pso_cache_get_or_create  = sc.pso_cache_get_or_create
alias pso_cache_destroy        = sc.pso_cache_destroy
alias aniso_to_filter_bits     = sc.aniso_to_filter_bits
alias texture2d_init           = sc.texture2d_init
alias texture2d_to_binding     = sc.texture2d_to_binding
alias texture2d_bind_table     = sc.texture2d_bind_table

// ---- Zero-Byte Re-Exports: UI2D Batcher ----
alias ui_init                  = ui.init
alias ui_begin                 = ui.begin
alias ui_set_scissor_stack     = ui.set_scissor_stack
alias ui_push_scissor          = ui.push_scissor
alias ui_pop_scissor           = ui.pop_scissor
alias ui_set_texture           = ui.set_texture
alias ui_bind_texture          = ui.bind_texture
alias ui_rect                  = ui.rect
alias ui_rect_grad             = ui.rect_grad
alias ui_rect_rounded          = ui.rect_rounded
alias ui_rect_outline          = ui.rect_outline
alias ui_disc                  = ui.disc
alias ui_sprite                = ui.sprite
alias ui_nine_slice            = ui.nine_slice
alias ui_glyph_r8              = ui.glyph_r8
alias ui_glyph_sdf             = ui.glyph_sdf
alias ui_flush                 = ui.flush

// ---- Zero-Byte Re-Exports: HDR Post-Processing, Shadow Maps & GPU/CPU Culler ----
alias post_init                = post.post_init
alias post_resize              = post.post_resize
alias post_set_params          = post.post_set_params
alias post_hdr_target          = post.post_hdr_target
alias post_record              = post.post_record
alias post_destroy             = post.post_destroy
alias shadow_init              = post.shadow_init
alias shadow_update_dir        = post.shadow_update_directional
alias shadow_record            = post.shadow_record
alias shadow_destroy           = post.shadow_destroy
alias culler_init              = post.culler_init
alias culler_set_item          = post.culler_set_item
alias culler_record            = post.culler_record
alias culler_destroy           = post.culler_destroy

// ---- Zero-Byte Re-Exports: Quat, Keyframe Animation & Skeletal Skinning ----
alias quat_identity            = anim.quat_identity
alias quat_normalize           = anim.quat_normalize
alias quat_mul                 = anim.quat_mul
alias quat_from_axis_angle     = anim.quat_from_axis_angle
alias quat_from_euler          = anim.quat_from_euler
alias quat_to_euler            = anim.quat_to_euler
alias quat_slerp               = anim.quat_slerp
alias mat4_trs_quat            = anim.mat4_trs_quat
alias node_set_quat            = anim.node_set_quat
alias node_set_local_matrix    = anim.node_set_local_matrix
alias anim_sample_vec3         = anim.anim_sample_vec3
alias anim_sample_quat         = anim.anim_sample_quat
alias anim_clip_apply          = anim.anim_clip_apply
alias anim_mixer_init          = anim.anim_mixer_init
alias anim_mixer_play          = anim.anim_mixer_play
alias anim_mixer_update        = anim.anim_mixer_update
alias skin_compute_matrices    = anim.skin_compute_matrices
alias skin_pack_rgba32f_tex    = anim.skin_pack_rgba32f_tex
alias skin_deform_vertices_cpu = anim.skin_deform_vertices_cpu

// ---- Zero-Byte Re-Exports: 3D Debug Draw & Hardware GPU Profiler ----
alias lines_init               = dbg.lines_init
alias lines_begin              = dbg.lines_begin
alias lines_seg                = dbg.lines_seg
alias lines_aabb               = dbg.lines_aabb
alias lines_sphere             = dbg.lines_sphere
alias lines_frustum            = dbg.lines_frustum
alias lines_axes               = dbg.lines_axes
alias lines_grid               = dbg.lines_grid
alias lines_flush              = dbg.lines_flush
alias points_init              = dbg.points_init
alias points_begin             = dbg.points_begin
alias points_add               = dbg.points_add
alias points_flush             = dbg.points_flush
alias profiler_init            = dbg.profiler_init
alias profiler_reset           = dbg.profiler_reset
alias profiler_mark            = dbg.profiler_mark
alias profiler_delta_ticks     = dbg.profiler_delta_ticks
alias profiler_delta_ns        = dbg.profiler_delta_ns

// ---- Zero-Byte Re-Exports: 6-ABI Sans-IO GLB/OBJ Loaders & Procedural Builders ----
alias geo_cylinder             = ast.geo_cylinder
alias geo_capsule              = ast.geo_capsule
alias geo_icosphere            = ast.geo_icosphere
alias obj_load_geometry        = ast.obj_load_geometry
alias glb_load_scene           = ast.glb_load_scene
alias tex_gen_checkerboard     = ast.tex_gen_checkerboard
alias tex_gen_mip_rgba8        = ast.tex_gen_mip_rgba8
alias tex_create_mipmapped     = ast.tex_create_mipmapped
alias PremippedTextureDesc     = ast.PremippedTextureDesc
alias tex_create_premipped     = ast.tex_create_premipped

// ---- Zero-Byte Re-Exports: SPK1/SIDX AssetPack + TEX1 + MEX1/MATS/SKEL Loader ----
alias pack_open_single         = pack.pack_open_single
alias pack_open_single_ex      = pack.pack_open_single_ex
alias pack_open_sidx           = pack.pack_open_sidx
alias pack_find_path           = pack.pack_find_path
alias pack_find_blake3         = pack.pack_find_blake3
alias pack_slice_or_read       = pack.pack_slice_or_read
alias tex_load_memory          = pack.tex_load_memory
alias pack_load_tex            = pack.pack_load_tex
alias mex_load_geometry        = pack.mex_load_geometry
alias mex_load_scene           = pack.mex_load_scene

// ---- Pay-Only-For-What-You-Emit Composable Regions ----

region core, align=16
	emit sc.text
end

region ui2d, align=16
	emit ui.text
end

region post, align=16
	emit post.text
end

region anim, align=16
	emit anim.text
end

region debug, align=16
	emit dbg.text
end

region assets, align=16
	emit prs.text
	emit prs.text_fp
	emit json.text
	emit json.text_fp
	emit ast.rodata
	emit ast.text
end

region pack_deps, align=16
	emit crc32c.rodata
	emit crc32c.text
	emit blake3.text
	emit lz4.text
	emit zstd.text
	emit spk.text
	emit sidx.text
	emit tex.text
	emit tcodec.text
	emit mex.text
	emit mmat.text
	emit mflt.text
end

region pack, align=16
	emit pack.text
end
