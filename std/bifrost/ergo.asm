// std/bifrost/ergo.asm — Layer 1: Bifrost Ergo — Zero-Cost Three.js-Inspired Ergonomic 3D/2D Facade
// Targets: All 6 ABI profiles (sysv_x64, win64_x64, darwin_x64, aapcs64, win64_a64, darwin_a64) + EXE1.
// Built on Bifrost Core (`std/bifrost/bifrost.asm`, `std/bifrost/types.asm`).
// Zero hidden globals, zero hidden heap, zero syscalls, zero artificial caps, 0 bytes emitted on import.
// For device selection, default pipelines, depth and presentation, use the optional Layer 2
// `std/bifrost/ergo_setup.asm` RendererSetup and emit its runtime instead of wiring Core by hand.
// This freestanding facade exposes scene operations without pulling in the OS or device selector.
// Pay only for the fine-grained regions you explicitly emit (all use `emit_once`, so overlapping
// regions and hosts also emitting std/parse.asm or std/json.asm never duplicate symbols):
//   emit ergo.math       (sc.math: trig/f32 helpers; no dependencies)
//   emit ergo.tex2d      (sc.tex2d: Texture2D binding helpers; no dependencies)
//   emit ergo.tex        (sc.tex2d + ast.tex: self-contained checkerboard, mipmaps, premips & create-and-bind)
//   emit ergo.geo        (sc.math + ast.geo: procedural cylinder/capsule/icosphere builders)
//   emit ergo.gltf       (parse/json text+text_fp + ast.rodata + sc.math + ast.geo + ast.gltf: GLB 2.0/OBJ loaders)
//   emit ergo.core       (sc.math + sc.tex2d + sc.scene: Scene, Camera, Renderer, StaticBatch, DynamicMeshStream, PsoCache, Raycasting)
//   emit ergo.ui2d       (Portable 2D quad/sprite/R8-glyph/SDF-glyph/disc/rounded-rect/bezier/tilemap/scissor batcher)
//   emit ergo.post       (PostChain HDR/Bloom/ACES, R32F+D32F ShadowMap, GpuCuller compute+SIMD)
//   emit ergo.anim       (Quat/SLERP, zero-cap AnimClip/AnimMixer, RGBA32F skin palette & CPU LBS, deterministic 3D particles)
//   emit ergo.debug      (Immediate 3D LineBatcher, PointBatcher & hardware bf.timestamp GpuProfiler)
//   emit ergo.assets     (parse/json + ast.rodata + sc.tex2d + ast.tex/geo/gltf: full asset suite; pair with ergo.core for scene APIs)
//   emit ergo.pack_tex   (ergo_pack_tex.text — SPK1/SIDX AssetPack + TEX1 streaming + TexResidencyCache; zero scene/anim/post deps!)
//   emit ergo.pack_scene (ergo_pack.text — MEX1/MATS/SKEL mex_load_scene/mex_load_geometry; pair with ergo.core + ergo.anim + ergo.post)
//   emit ergo.pack       (Backwards-compatible umbrella emitting both pack_tex + pack_scene via emit_once)
//   emit ergo.pack_deps  (Format & codec deps for ergo.pack: crc32c/blake3/lz4/zstd/spk/sidx/tex/mex; emit std/mem.asm once in host)
// Note: Built-in GPU/CPU shaders live in `std/bifrost/shaders.asm` and `std/bifrost/ui2d_shaders.asm`
//       and lower via `emit sh.<name> as <target>` / `emit uish.<name> as <target>`.

module_version 1, 0, 0

import "../hash/crc32c.asm" as crc32c
import "../crypto/blake3.asm" as blake3
import "../compress/lz4.asm" as lz4
import "../compress/zstd.asm" as zstd
import "../compress/corphish.asm" as crph
import "../storage/spk.asm" as spk
import "../storage/sidx.asm" as sidx
import "std/image/tex.asm" as tex
import "std/image/tex_codec.asm" as tcodec
import "std/scene/mex.asm" as mex
import "std/scene/mex_mat.asm" as mmat
import "std/scene/mex_filter.asm" as mflt
import "../parse.asm" as prs
import "../json.asm" as json
import "scene.asm" as sc
import "ui2d.asm" as ui
import "ergo_post.asm" as post
import "ergo_anim.asm" as anim
import "ergo_debug.asm" as dbg
import "ergo_assets.asm" as ast
import "ergo_pack_tex.asm" as ptex
import "ergo_pack.asm" as pack

// ---- Zero-Byte Re-Exports: Scene Constants ----
alias NODE_FREE_NONE                = sc.NODE_FREE_NONE
alias NODE_GROUP                    = sc.NODE_GROUP
alias NODE_MESH                     = sc.NODE_MESH
alias NODE_INSTANCED                = sc.NODE_INSTANCED
alias MAT_BASIC                     = sc.MAT_BASIC
alias MAT_STANDARD                  = sc.MAT_STANDARD
alias MAT_SHADER                    = sc.MAT_SHADER
alias MAT_FLG_ALBEDO_MAP            = sc.MAT_FLG_ALBEDO_MAP
alias MAT_FLG_MR_MAP                = sc.MAT_FLG_MR_MAP
alias MAT_FLG_NORMAL_MAP            = sc.MAT_FLG_NORMAL_MAP
alias MAT_FLG_EMISSIVE_MAP          = sc.MAT_FLG_EMISSIVE_MAP
alias MAT_FLG_ALPHA_KILL            = sc.MAT_FLG_ALPHA_KILL
alias MAT_FLG_LINEAR_HDR            = sc.MAT_FLG_LINEAR_HDR
alias ForwardMaps = sc.ForwardMaps
alias bind_forward_maps = sc.bind_forward_maps
alias node_set_instance_map = sc.node_set_instance_map
alias MAT_FLG_SHADOW_MAP            = sc.MAT_FLG_SHADOW_MAP
alias MAT_FLG_DOUBLE_SIDED          = sc.MAT_FLG_DOUBLE_SIDED
alias MAT_FLG_NORMAL_DERIVE_Z       = sc.MAT_FLG_NORMAL_DERIVE_Z
alias LIGHT_DIR                     = sc.LIGHT_DIR
alias LIGHT_POINT                   = sc.LIGHT_POINT
alias LIGHT_AMBIENT                 = sc.LIGHT_AMBIENT
alias LIGHT_SPOT                    = sc.LIGHT_SPOT
alias UBO_STRIDE                    = sc.UBO_STRIDE
alias VERTEX_STRIDE                 = sc.VERTEX_STRIDE
alias CAM_PERSPECTIVE               = sc.CAM_PERSPECTIVE
alias CAM_ORTHOGRAPHIC              = sc.CAM_ORTHOGRAPHIC
alias CAM_RH                        = sc.CAM_RH
alias CAM_LH                        = sc.CAM_LH
alias FOG_NONE                      = sc.FOG_NONE
alias FOG_LINEAR                    = sc.FOG_LINEAR
alias FOG_EXP                       = sc.FOG_EXP
alias CLEAR_COLOR                   = sc.CLEAR_COLOR
alias CLEAR_DEPTH                   = sc.CLEAR_DEPTH
alias NEAREST_FILTER                = sc.NEAREST_FILTER
alias LINEAR_FILTER                 = sc.LINEAR_FILTER
alias NEAREST_MIPMAP_NEAREST_FILTER = sc.NEAREST_MIPMAP_NEAREST_FILTER
alias LINEAR_MIPMAP_NEAREST_FILTER  = sc.LINEAR_MIPMAP_NEAREST_FILTER
alias NEAREST_MIPMAP_LINEAR_FILTER  = sc.NEAREST_MIPMAP_LINEAR_FILTER
alias LINEAR_MIPMAP_LINEAR_FILTER   = sc.LINEAR_MIPMAP_LINEAR_FILTER
alias REPEAT_WRAPPING               = sc.REPEAT_WRAPPING
alias CLAMP_TO_EDGE_WRAPPING        = sc.CLAMP_TO_EDGE_WRAPPING

// ---- Zero-Byte Re-Exports: Scene Structs ----
alias Vec3                          = sc.Vec3
alias Mat4                          = sc.Mat4
alias Plane                         = sc.Plane
alias Frustum                       = sc.Frustum
alias Vertex                        = sc.Vertex
alias DrawUniforms                  = sc.DrawUniforms
alias OrthoDesc                     = sc.OrthoDesc
alias Ray                           = sc.Ray
alias Aabb                          = sc.Aabb
alias OrbitCamera                   = sc.OrbitCamera
alias DrawSortItem                  = sc.DrawSortItem
alias SpotLightDesc                 = sc.SpotLightDesc
alias TargetSyncDesc                = sc.TargetSyncDesc
alias PsoEntry                      = sc.PsoEntry
alias ShaderLibrary                 = sc.ShaderLibrary
alias ShaderPair                    = sc.ShaderPair
alias PsoKeyDesc                    = sc.PsoKeyDesc
alias PsoCache                      = sc.PsoCache
alias Camera                        = sc.Camera
alias Geometry                      = sc.Geometry
alias DetailLevel                   = sc.DetailLevel
alias Material                      = sc.Material
alias Texture2D                     = sc.Texture2D
alias Light                         = sc.Light
alias SceneNode                     = sc.SceneNode
alias Scene                         = sc.Scene
alias Occluder                      = sc.Occluder
alias FogDesc                       = sc.FogDesc
alias RenderTargetDesc              = sc.RenderTargetDesc
alias FrameCtx                      = sc.FrameCtx
alias StaticBatch                   = sc.StaticBatch
alias DynamicMeshStream             = sc.DynamicMeshStream
alias RendererConfig                = sc.RendererConfig
alias RendererConfigEx              = sc.RendererConfigEx
alias Renderer                      = sc.Renderer

// ---- Zero-Byte Re-Exports: Core Scene Functions & Camera/Scene/Renderer Methods ----
alias sqrt_f32                      = sc.sqrt_f32
alias sincos_f32                    = sc.sincos_f32
alias sin_f32                       = sc.sin_f32
alias cos_f32                       = sc.cos_f32
alias f32_abs                       = sc.f32_abs
alias color_from_hex                = sc.color_from_hex
alias mat4_identity                 = sc.mat4_identity
alias mat4_mul                      = sc.mat4_mul
alias mat4_invert                   = sc.mat4_invert
alias mat4_trs                      = sc.mat4_trs
alias mat4_perspective              = sc.mat4_perspective
alias mat4_perspective_lh           = sc.mat4_perspective_lh
alias mat4_orthographic             = sc.mat4_orthographic
alias mat4_orthographic_lh          = sc.mat4_orthographic_lh
alias mat4_look_at                  = sc.mat4_look_at
alias mat4_look_at_lh               = sc.mat4_look_at_lh
alias normalize_plane               = sc.normalize_plane
alias frustum_from_vp               = sc.frustum_from_vp
alias frustum_test_sphere           = sc.frustum_test_sphere
alias camera_set_handedness         = sc.camera_set_handedness
alias camera_set_matrices           = sc.camera_set_matrices
alias camera_set_layer_mask         = sc.camera_set_layer_mask
alias camera_get_layer_mask         = sc.camera_get_layer_mask
alias camera_project                = sc.camera_project
alias camera_unproject              = sc.camera_unproject
alias camera_screen_to_ray          = sc.camera_screen_to_ray
alias ray_intersect_sphere          = sc.ray_intersect_sphere
alias ray_intersect_aabb            = sc.ray_intersect_aabb
alias Camera__perspective           = sc.Camera__perspective
alias Camera__orthographic          = sc.Camera__orthographic
alias Camera__orthographic_box      = sc.Camera__orthographic_box
alias Camera__set_reverse_z         = sc.Camera__set_reverse_z
alias Camera__set_position          = sc.Camera__set_position
alias Camera__look_at               = sc.Camera__look_at
alias Camera__update                = sc.Camera__update
alias vertex_set_rgba_pick          = sc.vertex_set_rgba_pick
alias vertex_set_argb_pick          = sc.vertex_set_argb_pick
alias plane_geometry                = sc.plane_geometry
alias box_geometry                  = sc.box_geometry
alias sphere_geometry               = sc.sphere_geometry
alias torus_geometry                = sc.torus_geometry
alias geo_set_submesh               = sc.geo_set_submesh
alias material_basic                = sc.material_basic
alias material_standard             = sc.material_standard
alias material_shader               = sc.material_shader
alias mat_set_custom_fs_unif        = sc.mat_set_custom_fs_unif
alias static_batch_init             = sc.static_batch_init
alias static_batch_add              = sc.static_batch_add
alias static_batch_finish           = sc.static_batch_finish
alias dyn_stream_init               = sc.dyn_stream_init
alias dyn_stream_begin_frame        = sc.dyn_stream_begin_frame
alias dyn_stream_alloc              = sc.dyn_stream_alloc
alias scene_get_node                = sc.scene_get_node
alias Scene__init                   = sc.Scene__init
alias Scene__set_background         = sc.Scene__set_background
alias Scene__set_occluders          = sc.Scene__set_occluders
alias scene_set_fog_desc            = sc.scene_set_fog_desc
alias scene_set_sky                 = sc.scene_set_sky
alias scene_set_sky_custom          = sc.scene_set_sky_custom
alias LIGHT_TEX_ROWS                = sc.LIGHT_TEX_ROWS
alias scene_pack_lights_tex         = sc.scene_pack_lights_tex
alias Scene__add_group              = sc.Scene__add_group
alias Scene__add_mesh               = sc.Scene__add_mesh
alias Scene__bind_forward = sc.Scene__bind_forward
alias Scene__set_detail_levels      = sc.Scene__set_detail_levels
alias Scene__add_instanced          = sc.Scene__add_instanced
alias Scene__remove                 = sc.Scene__remove
alias Scene__set_parent             = sc.Scene__set_parent
alias Scene__set_position           = sc.Scene__set_position
alias Scene__set_rotation           = sc.Scene__set_rotation
alias Scene__rotate_y               = sc.Scene__rotate_y
alias Scene__set_scale              = sc.Scene__set_scale
alias Scene__set_visible            = sc.Scene__set_visible
alias node_set_layer_mask           = sc.node_set_layer_mask
alias node_set_pick_id              = sc.node_set_pick_id
alias node_set_instance_count       = sc.node_set_instance_count
alias node_set_indirect_count       = sc.node_set_indirect_count_va
alias Scene__add_directional_light  = sc.Scene__add_directional_light
alias Scene__add_point_light        = sc.Scene__add_point_light
alias Scene__add_spot_light         = sc.Scene__add_spot_light
alias Scene__add_ambient_light      = sc.Scene__add_ambient_light
alias Scene__set_light_range        = sc.Scene__set_light_range
alias node_local_max_scale          = sc.node_local_max_scale
alias Scene__update_world_matrices  = sc.Scene__update_world_matrices
alias Scene__node_world_pos         = sc.Scene__node_world_pos
alias pso_pack_key                  = sc.pso_pack_key
alias pso_cache_init                = sc.pso_cache_init
alias pso_cache_get_or_create       = sc.pso_cache_get_or_create
alias pso_cache_destroy             = sc.pso_cache_destroy
alias sort_draw_items               = sc.sort_draw_items
alias Renderer__init                = sc.Renderer__init
alias Renderer__init_ex             = sc.Renderer__init_ex
alias Renderer__destroy             = sc.Renderer__destroy
alias Renderer__set_clear_color     = sc.Renderer__set_clear_color
alias Renderer__set_depth_texture   = sc.Renderer__set_depth_texture
alias Renderer__set_extra_pipes     = sc.Renderer__set_extra_pipes
alias Renderer__set_pick_target     = sc.Renderer__set_pick_target
alias Renderer__set_pick_pipeline     = sc.Renderer__set_pick_pipeline
alias Renderer__set_textured_pick_pipeline = sc.Renderer__set_textured_pick_pipeline
alias Renderer__sync_targets        = sc.Renderer__sync_targets
alias Renderer__mark_geometry       = sc.Renderer__mark_geometry
alias Renderer__reset_geometry      = sc.Renderer__reset_geometry
alias renderer_pick_sample          = sc.renderer_pick_sample
alias Renderer__set_custom_pass     = sc.Renderer__set_custom_pass
alias Renderer__set_compute_pass    = sc.Renderer__set_compute_pass
alias Renderer__set_overlay_pass    = sc.Renderer__set_overlay_pass
alias Renderer__set_sort_scratch    = sc.Renderer__set_sort_scratch
alias Renderer__set_pso_cache       = sc.Renderer__set_pso_cache
alias Renderer__begin_frame         = sc.Renderer__begin_frame
alias Renderer__begin_offscreen     = sc.Renderer__begin_offscreen
alias Renderer__record_scene        = sc.Renderer__record_scene
alias Renderer__end_frame           = sc.Renderer__end_frame
alias Renderer__end_offscreen       = sc.Renderer__end_offscreen
alias Renderer__render_to_target    = sc.Renderer__render_to_target
alias render_to_target_ex           = sc.render_to_target_ex
alias Renderer__render              = sc.Renderer__render
alias Renderer__snap_hash           = sc.Renderer__snap_hash
alias renderer_pick_at              = sc.renderer_pick_at
alias renderer_pick_query           = sc.renderer_pick_query
alias orbit_init                    = sc.orbit_init
alias orbit_rotate                  = sc.orbit_rotate
alias orbit_zoom                    = sc.orbit_zoom
alias orbit_fit_sphere              = sc.orbit_fit_sphere
alias orbit_apply                   = sc.orbit_apply

// ---- Zero-Byte Re-Exports: Scene 2D Texture Binding Helpers ----
alias aniso_to_filter_bits          = sc.aniso_to_filter_bits
alias texture2d_init                = sc.texture2d_init
alias texture2d_to_binding          = sc.texture2d_to_binding
alias texture2d_bind_table          = sc.texture2d_bind_table

// ---- Zero-Byte Re-Exports: UI2D Batcher ----
alias UI_VERTEX_STRIDE              = ui.VERTEX_STRIDE
alias UI_TEX_SLOT_STRIDE            = ui.TEX_SLOT_STRIDE
alias UI_SCISSOR_STACK_CAP          = ui.SCISSOR_STACK_CAP
alias TEX_SLOT_STRIDE               = ui.TEX_SLOT_STRIDE
alias SCISSOR_STACK_CAP             = ui.SCISSOR_STACK_CAP
alias FLIP_H                        = ui.FLIP_H
alias FLIP_V                        = ui.FLIP_V
alias MODE_SOLID                    = ui.MODE_SOLID
alias MODE_SPRITE                   = ui.MODE_SPRITE
alias MODE_GLYPH_R8                 = ui.MODE_GLYPH_R8
alias MODE_DISC                     = ui.MODE_DISC
alias MODE_ROUNDED                  = ui.MODE_ROUNDED
alias MODE_SDF_GLYPH                = ui.MODE_SDF_GLYPH
alias MODE_SHADOW                   = ui.MODE_SHADOW
alias MODE_BORDER                   = ui.MODE_BORDER
alias MODE_MSDF_GLYPH               = ui.MODE_MSDF_GLYPH
alias UiVertex                      = ui.UiVertex
alias UiUniforms                    = ui.UiUniforms
alias UiBatch                       = ui.UiBatch
alias Ui2dConfig                    = ui.Ui2dConfig
alias Ui2dBatcher                   = ui.Ui2dBatcher
alias UiRectGrad                    = ui.UiRectGrad
alias UiRectRounded                 = ui.UiRectRounded
alias UiShadow                      = ui.UiShadow
alias UiRectBorder                  = ui.UiRectBorder
alias UiOutline                     = ui.UiOutline
alias UiDisc                        = ui.UiDisc
alias UiPoint                       = ui.UiPoint
alias UiPolyline                    = ui.UiPolyline
alias UiSprite                      = ui.UiSprite
alias UiAtlasPage                   = ui.UiAtlasPage
alias UiAtlasSprite                 = ui.UiAtlasSprite
alias UiAtlasTile                   = ui.UiAtlasTile
alias UiTilemap                     = ui.UiTilemap
alias TILE_NONE                     = ui.TILE_NONE
alias UiNineSlice                   = ui.UiNineSlice
alias UiThreeSlice                  = ui.UiThreeSlice
alias UiGlyph                       = ui.UiGlyph
alias ui_init                       = ui.init
alias ui_begin                      = ui.begin
alias ui_set_scissor_stack          = ui.set_scissor_stack
alias ui_push_scissor               = ui.push_scissor
alias ui_pop_scissor                = ui.pop_scissor
alias ui_set_texture                = ui.set_texture
alias ui_bind_texture               = ui.bind_texture
alias ui_rect                       = ui.rect
alias ui_rect_grad                  = ui.rect_grad
alias ui_rect_rounded               = ui.rect_rounded
alias ui_shadow                     = ui.shadow
alias ui_rect_border                = ui.rect_border
alias ui_rect_outline               = ui.rect_outline
alias ui_disc                       = ui.disc
alias ui_polyline                   = ui.polyline
alias UiDashedPolyline = ui.UiDashedPolyline
alias ui_dashed_polyline = ui.dashed_polyline
alias ui_bezier                     = ui.bezier
alias ui_tilemap                    = ui.tilemap
alias ui_sprite                     = ui.sprite
alias ui_sprite_batch               = ui.sprite_batch
alias ui_atlas_sprite               = ui.atlas_sprite
alias ui_atlas_batch                = ui.atlas_batch
alias ui_nine_slice                 = ui.nine_slice
alias ui_three_slice                = ui.three_slice
alias ui_glyph_r8                   = ui.glyph_r8
alias ui_glyph_sdf                  = ui.glyph_sdf
alias ui_glyph_msdf                 = ui.glyph_msdf
alias ui_flush                      = ui.flush

// ---- Zero-Byte Re-Exports: HDR Post-Processing, Shadow Maps & GPU/CPU Culler ----
alias TonemapMode                   = post.TonemapMode
alias TonemapMode__ACES             = post.TonemapMode__ACES
alias TonemapMode__AGX              = post.TonemapMode__AGX
alias TonemapMode__AGX_PUNCHY       = post.TonemapMode__AGX_PUNCHY
alias TonemapMode__KHRONOS_PBR_NEUTRAL = post.TonemapMode__KHRONOS_PBR_NEUTRAL
alias POST_UBO_STRIDE               = post.POST_UBO_STRIDE
alias POST_TEX_TBL_STRIDE           = post.POST_TEX_TBL_STRIDE
alias POST_TEX_TBL_SLOTS            = post.POST_TEX_TBL_SLOTS
alias PostUniforms                  = post.PostUniforms
alias PostLink                      = post.PostLink
alias PostPassDesc                  = post.PostPassDesc
alias CullUniforms                  = post.CullUniforms
alias CullItem                      = post.CullItem
alias PostConfig                    = post.PostConfig
alias PostParams                    = post.PostParams
alias PostChain                     = post.PostChain
alias ShadowConfig                  = post.ShadowConfig
alias ShadowMap                     = post.ShadowMap
alias ShadowCascadeDesc             = post.ShadowCascadeDesc
alias ShadowCascade                 = post.ShadowCascade
alias ShadowCascadeOwner            = post.ShadowCascadeOwner
alias GpuCullConfig                 = post.GpuCullConfig
alias GpuCuller                     = post.GpuCuller
alias post_init                     = post.post_init
alias post_resize                   = post.post_resize
alias post_set_params               = post.post_set_params
alias post_set_tonemap              = post.post_set_tonemap
alias post_hdr_target               = post.post_hdr_target
alias post_record                   = post.post_record
alias post_fxaa                     = post.post_fxaa
alias post_msaa4_resolve            = post.post_msaa4_resolve
alias post_destroy                  = post.post_destroy
alias tonemap_apply                 = post.tonemap_apply
alias tonemap_aces                  = post.tonemap_aces
alias tonemap_agx                   = post.tonemap_agx
alias tonemap_agx_punchy            = post.tonemap_agx_punchy
alias tonemap_khronos_pbr_neutral   = post.tonemap_khronos_pbr_neutral
alias khronos_pbr_neutral_linear    = post.khronos_pbr_neutral_linear
alias frustum_test_node_simd        = post.frustum_test_node_simd
alias shadow_init                   = post.shadow_init
alias shadow_update_dir             = post.shadow_update_directional
alias shadow_update_spot            = post.shadow_update_spot
alias shadow_record                 = post.shadow_record
alias shadow_fit_cascades           = post.shadow_fit_cascades
alias shadow_apply_cascade          = post.shadow_apply_cascade
alias shadow_record_cascades        = post.shadow_record_cascades
alias shadow_atlas_grid = post.shadow_atlas_grid
alias shadow_record_atlas = post.shadow_record_atlas
alias shadow_record_spots = post.shadow_record_spots
alias shadow_cascade_owner_rows = post.shadow_cascade_owner_rows
alias shadow_record_cascade_owners = post.shadow_record_cascade_owners
alias shadow_destroy                = post.shadow_destroy
alias culler_init                   = post.culler_init
alias culler_set_item               = post.culler_set_item
alias culler_record                 = post.culler_record
alias culler_destroy                = post.culler_destroy

// ---- Zero-Byte Re-Exports: Quat, Keyframe Animation, Skeletal Skinning & Particles ----
alias ANIM_PATH_POS                 = anim.ANIM_PATH_POS
alias ANIM_PATH_ROT                 = anim.ANIM_PATH_ROT
alias ANIM_PATH_SCALE               = anim.ANIM_PATH_SCALE
alias ANIM_INTERP_STEP              = anim.ANIM_INTERP_STEP
alias ANIM_INTERP_LINEAR            = anim.ANIM_INTERP_LINEAR
alias Quat                          = anim.Quat
alias AnimSampler                   = anim.AnimSampler
alias AnimChannel                   = anim.AnimChannel
alias AnimClip                      = anim.AnimClip
alias AnimTrack                     = anim.AnimTrack
alias AnimMixer                     = anim.AnimMixer
alias Skin                          = anim.Skin
alias SkinVertWeight                = anim.SkinVertWeight
alias SkinDeformDesc                = anim.SkinDeformDesc
alias MorphTarget = anim.MorphTarget
alias morph_vertices = anim.morph_vertices
alias quat_identity                 = anim.quat_identity
alias quat_normalize                = anim.quat_normalize
alias quat_mul                      = anim.quat_mul
alias quat_from_axis_angle          = anim.quat_from_axis_angle
alias quat_from_euler               = anim.quat_from_euler
alias quat_to_euler                 = anim.quat_to_euler
alias quat_slerp                    = anim.quat_slerp
alias mat4_trs_quat                 = anim.mat4_trs_quat
alias node_set_quat                 = anim.node_set_quat
alias node_set_local_matrix         = anim.node_set_local_matrix
alias anim_sample_vec3              = anim.anim_sample_vec3
alias anim_sample_quat              = anim.anim_sample_quat
alias anim_clip_apply               = anim.anim_clip_apply
alias anim_mixer_init               = anim.anim_mixer_init
alias anim_mixer_play               = anim.anim_mixer_play
alias anim_mixer_update             = anim.anim_mixer_update
alias skin_compute_matrices         = anim.skin_compute_matrices
alias skin_pack_rgba32f_tex         = anim.skin_pack_rgba32f_tex
alias skin_deform_vertices_cpu      = anim.skin_deform_vertices_cpu
alias skin_deform_vertices_cpu_bounds = anim.skin_deform_vertices_cpu_bounds
alias PARTICLE_TEX_ROWS             = anim.PARTICLE_TEX_ROWS
alias PARTICLE_BILLBOARD_PICK_ID    = anim.PARTICLE_BILLBOARD_PICK_ID
alias PARTICLE_BACK_TO_FRONT = anim.PARTICLE_BACK_TO_FRONT
alias Particle                      = anim.Particle
alias ParticleSystem                = anim.ParticleSystem
alias ParticleEmitter               = anim.ParticleEmitter
alias ParticleBillboardDesc         = anim.ParticleBillboardDesc
alias particle_system_init          = anim.particle_system_init
alias particle_system_reset         = anim.particle_system_reset
alias particle_system_set_forces    = anim.particle_system_set_forces
alias particle_spawn                = anim.particle_spawn
alias particle_emit_burst           = anim.particle_emit_burst
alias particle_emit_rate            = anim.particle_emit_rate
alias particle_system_step          = anim.particle_system_step
alias particle_compute_bounds       = anim.particle_compute_bounds
alias particle_pack_rgba32f_tex     = anim.particle_pack_rgba32f_tex
alias particle_build_billboards     = anim.particle_build_billboards
alias particle_build_points         = anim.particle_build_points

// ---- Zero-Byte Re-Exports: 3D Debug Draw & Hardware GPU Profiler ----
alias SPHERE_SEGMENTS               = dbg.SPHERE_SEGMENTS
alias COLOR_AXIS_X                  = dbg.COLOR_AXIS_X
alias COLOR_AXIS_Y                  = dbg.COLOR_AXIS_Y
alias COLOR_AXIS_Z                  = dbg.COLOR_AXIS_Z
alias NS_PER_SEC                    = dbg.NS_PER_SEC
alias MAX_SAFE_MUL_NS               = dbg.MAX_SAFE_MUL_NS
alias SPHERE_STEP_RAD               = dbg.SPHERE_STEP_RAD
alias LineBatchConfig               = dbg.LineBatchConfig
alias LineBatcher                   = dbg.LineBatcher
alias PointBatchConfig              = dbg.PointBatchConfig
alias PointBatcher                  = dbg.PointBatcher
alias GpuProfilerConfig             = dbg.GpuProfilerConfig
alias GpuProfiler                   = dbg.GpuProfiler
alias lines_init                    = dbg.lines_init
alias lines_begin                   = dbg.lines_begin
alias lines_seg                     = dbg.lines_seg
alias lines_aabb                    = dbg.lines_aabb
alias lines_sphere                  = dbg.lines_sphere
alias lines_frustum                 = dbg.lines_frustum
alias lines_axes                    = dbg.lines_axes
alias lines_grid                    = dbg.lines_grid
alias lines_flush                   = dbg.lines_flush
alias points_init                   = dbg.points_init
alias points_begin                  = dbg.points_begin
alias points_add                    = dbg.points_add
alias points_flush                  = dbg.points_flush
alias profiler_init                 = dbg.profiler_init
alias profiler_reset                = dbg.profiler_reset
alias profiler_mark                 = dbg.profiler_mark
alias profiler_delta_ticks          = dbg.profiler_delta_ticks
alias profiler_delta_ns             = dbg.profiler_delta_ns

// ---- Zero-Byte Re-Exports: 6-ABI Sans-IO GLB/OBJ Loaders & Procedural Builders ----
alias MipTextureDesc                = ast.MipTextureDesc
alias PremippedTextureDesc          = ast.PremippedTextureDesc
alias TexCreateBindDesc             = ast.TexCreateBindDesc
alias CylinderDesc                  = ast.CylinderDesc
alias CapsuleDesc                   = ast.CapsuleDesc
alias TerrainDesc = ast.TerrainDesc
alias terrain_geometry = ast.terrain_geometry
alias terrain_height = ast.terrain_height
alias ObjScratch                    = ast.ObjScratch
alias GlbLoadDesc                   = ast.GlbLoadDesc
alias cylinder_geometry                  = ast.cylinder_geometry
alias capsule_geometry                   = ast.capsule_geometry
alias icosphere_geometry                 = ast.icosphere_geometry
alias obj_load_geometry             = ast.obj_load_geometry
alias glb_load_scene                = ast.glb_load_scene
alias tex_mip_scratch_bytes         = ast.tex_mip_scratch_bytes
alias tex_gen_checkerboard          = ast.tex_gen_checkerboard
alias tex_gen_mip_rgba8             = ast.tex_gen_mip_rgba8
alias tex_create_mipmapped          = ast.tex_create_mipmapped
alias tex_create_premipped          = ast.tex_create_premipped
alias tex_create_and_bind           = ast.tex_create_and_bind

// ---- Zero-Byte Re-Exports: SPK1/SIDX AssetPack + TEX1 Streaming + MEX1/MATS/SKEL Loader ----
alias TEX_MIP_ALL                   = ptex.TEX_MIP_ALL
alias TEX_MIP_TAIL                  = ptex.TEX_MIP_TAIL
alias PACK_TEX_BY_PATH              = ptex.PACK_TEX_BY_PATH
alias PACK_TEX_BY_BLAKE3            = ptex.PACK_TEX_BY_BLAKE3
alias PACK_DIR_NONE                 = ptex.PACK_DIR_NONE
alias MATERIAL_TABLE_BYTES          = pack.MATERIAL_TABLE_BYTES
alias PackSource                    = ptex.PackSource
alias AssetPack                     = ptex.AssetPack
alias PackOpenDesc                  = ptex.PackOpenDesc
alias SidxMountDesc                 = ptex.SidxMountDesc
alias PackLoc                       = ptex.PackLoc
alias PackReadReq                   = ptex.PackReadReq
alias TexUploadDesc                 = ptex.TexUploadDesc
alias PackTexLoadDesc               = ptex.PackTexLoadDesc
alias TexResidencyEntry             = ptex.TexResidencyEntry
alias TexResidencyCache             = ptex.TexResidencyCache
alias TexCacheAcquireDesc           = ptex.TexCacheAcquireDesc
alias MexLoadDesc                   = pack.MexLoadDesc
alias MexSceneBindings              = pack.MexSceneBindings
alias pack_open_single              = ptex.pack_open_single
alias pack_open_single_ex           = ptex.pack_open_single_ex
alias pack_open_sidx                = ptex.pack_open_sidx
alias pack_find_path                = ptex.pack_find_path
alias pack_find_blake3              = ptex.pack_find_blake3
alias pack_slice_or_read            = ptex.pack_slice_or_read
alias tex_load_memory               = ptex.tex_load_memory
alias pack_load_tex                 = ptex.pack_load_tex
alias pack_tex_cache_init           = ptex.pack_tex_cache_init
alias pack_tex_cache_advance_epoch  = ptex.pack_tex_cache_advance_epoch
alias pack_tex_cache_release        = ptex.pack_tex_cache_release
alias pack_tex_cache_evict_unused   = ptex.pack_tex_cache_evict_unused
alias pack_tex_cache_destroy        = ptex.pack_tex_cache_destroy
alias pack_tex_cache_acquire        = ptex.pack_tex_cache_acquire
alias mex_load_geometry             = pack.mex_load_geometry
alias mex_load_scene                = pack.mex_load_scene
alias mex_load_scene_with_bindings  = pack.mex_load_scene_with_bindings
alias mex_load_skin_weights         = pack.mex_load_skin_weights

// ---- Pay-Only-For-What-You-Emit Composable Fine-Grained Regions ----

region math, align=16
	emit_once sc.math
end

region tex2d, align=16
	emit_once sc.tex2d
end

region tex, align=16
	emit_once sc.tex2d
	emit_once ast.tex
end

region geo, align=16
	emit_once sc.math
	emit_once ast.geo
end

region gltf, align=16
	emit_once prs.text
	emit_once prs.text_fp
	emit_once json.text
	emit_once json.text_fp
	emit_once ast.rodata
	emit_once sc.math
	emit_once sc.tex2d
	emit_once sc.scene
	emit_once ast.geo
	emit_once ast.gltf
end

region core, align=16
	emit_once sc.math
	emit_once sc.tex2d
	emit_once sc.scene
end

region ui2d, align=16
	emit_once ui.text
end

region post, align=16
	emit_once post.text
end

region anim, align=16
	emit_once sc.math
	emit_once anim.text
end

region debug, align=16
	emit_once dbg.text
end

region assets, align=16
	emit_once prs.text
	emit_once prs.text_fp
	emit_once json.text
	emit_once json.text_fp
	emit_once ast.rodata
	emit_once sc.math
	emit_once sc.tex2d
	emit_once sc.scene
	emit_once ast.tex
	emit_once ast.geo
	emit_once ast.gltf
end

region pack_spk_deps, align=16
	emit_once crc32c.rodata
	emit_once crc32c.text
	emit_once blake3.text
	emit_once lz4.text
	emit_once zstd.text
	emit_once crph.rodata
	emit_once crph.text
	emit_once spk.decode
	emit_once sidx.decode
end

region pack_tex_deps, align=16
	emit_once pack_spk_deps
	emit_once tex.decode
	emit_once tcodec.decode
end

region pack_mex_deps, align=16
	emit_once mex.decode
	emit_once mmat.text
	emit_once mflt.decode
end

region pack_deps, align=16
	emit_once pack_spk_deps
	emit_once pack_tex_deps
	emit_once pack_mex_deps
end

region pack_encode_deps, align=16
	emit_once pack_deps
	emit_once spk.encode
	emit_once sidx.encode
	emit_once tex.encode
	emit_once tcodec.encode
	emit_once mex.encode
	emit_once mflt.encode
end

region pack_tex, align=16
	emit_once ptex.text
end

region pack_scene, align=16
	emit_once ptex.text
	emit_once pack.text
end

region pack, align=16
	emit_once pack_tex
	emit_once pack_scene
end
