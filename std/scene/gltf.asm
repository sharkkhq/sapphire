// std/scene/gltf.asm — Layer 0/1: Freestanding glTF 2.0 & GLB 2.0 Parser + Geometry Extractor (AArch64)
// Dependencies: Layer 1 only (std/parse.asm, std/json.asm, std/scene/material.asm, std/math/math3d.asm).
// Zero OS, zero heap allocation (caller-owned GltfAsset), 0 bytes emitted on import, preserves x18.
// All JSON parsing/validation delegates to std/json.asm (strict RFC 8259 streaming cursor API).
// All 3D TRS & inverse-transpose normal matrix math delegates to std/math/math3d.asm.
// All routines are contract-verified by sapphire advise --contracts.

module_version 1, 0, 0

// ============================================================================
// Layer 0: glTF 2.0 & GLB 2.0 Constants and Structs (dual-arch aarch64/x86)
// ============================================================================

GLB_MAGIC          = 0x46546c67     // "glTF" little-endian
GLB_VERSION        = 2
GLB_CHUNK_JSON     = 0x4e4f534a     // "JSON"
GLB_CHUNK_BIN      = 0x004e4942     // "BIN\0"

GLTF_COMP_U8       = 5121
GLTF_COMP_U16      = 5123
GLTF_COMP_U32      = 5125
GLTF_COMP_F32      = 5126

GLTF_TYPE_SCALAR   = 1
GLTF_TYPE_VEC2     = 2
GLTF_TYPE_VEC3     = 3
GLTF_TYPE_VEC4     = 4
GLTF_TYPE_MAT4     = 16

GLTF_MODE_TRIANGLES = 4
GLTF_NONE           = 0xffffffff

GLTF_MAX_VIEWS      = 32
GLTF_MAX_ACCESSORS  = 64
GLTF_MAX_MATERIALS  = 16
GLTF_MAX_MESHES     = 16
GLTF_MAX_PRIMS      = 32
GLTF_MAX_NODES      = 32

struct GltfBufferView
	buffer:      u32    // +0
	byte_offset: u32    // +4
	byte_length: u32    // +8
	byte_stride: u32    // +12 (0 = tightly packed)
end
assert GltfBufferView.SIZE == 16

struct GltfAccessor
	buffer_view: u32    // +0  GLTF_NONE if omitted
	byte_offset: u32    // +4
	comp_type:   u32    // +8  GLTF_COMP_*
	count:       u32    // +12
	elem_comps:  u32    // +16 GLTF_TYPE_* (1,2,3,4,16)
	normalized:  u32    // +20 0 or 1
end
assert GltfAccessor.SIZE == 24

struct GltfMesh
	first_prim:  u32    // +0
	prim_count:  u32    // +4
end
assert GltfMesh.SIZE == 8

struct GltfPrimitive
	attr_pos:    u32    // +0  accessor index (required)
	attr_nrm:    u32    // +4  accessor index or GLTF_NONE
	attr_uv0:    u32    // +8  accessor index or GLTF_NONE
	attr_col0:   u32    // +12 accessor index or GLTF_NONE
	indices:     u32    // +16 accessor index or GLTF_NONE
	material:    u32    // +20 material index or GLTF_NONE
	mode:        u32    // +24 default GLTF_MODE_TRIANGLES (4)
	mesh_idx:    u32    // +28 owning mesh index
end
assert GltfPrimitive.SIZE == 32

struct GltfNode
	mesh:        i32    // +0   mesh index or -1
	parent:      i32    // +4   parent node index or -1
	has_matrix:  u32    // +8   1 if explicit matrix provided, 0 if TRS
	pad0:        u32    // +12
	tx:          f32    // +16  translation (default 0,0,0)
	ty:          f32    // +20
	tz:          f32    // +24
	pad1:        u32    // +28
	rx:          f32    // +32  quaternion [x, y, z, w] (default 0,0,0,1)
	ry:          f32    // +36
	rz:          f32    // +40
	rw:          f32    // +44
	sx:          f32    // +48  scale (default 1,1,1)
	sy:          f32    // +52
	sz:          f32    // +56
	pad2:        u32    // +60
	matrix:      u8[64] // +64  column-major Mat4 (identity default)
end
assert GltfNode.SIZE == 128

// Extracted general-purpose vertex (48 bytes)
struct GltfVertex
	px: f32             // +0
	py: f32             // +4
	pz: f32             // +8
	nx: f32             // +12
	ny: f32             // +16
	nz: f32             // +20
	u:  f32             // +24
	v:  f32             // +28
	cr: f32             // +32 (default 1.0)
	cg: f32             // +36 (default 1.0)
	cb: f32             // +40 (default 1.0)
	ca: f32             // +44 (default 1.0)
end
assert GltfVertex.SIZE == 48

// Direct Adreno A7xx 3D rasterizer vertex (32 bytes, matches std/gpu/adreno/gfx.asm)
struct AdrenoVertex
	px: f32             // +0
	py: f32             // +4
	pz: f32             // +8
	pw: f32             // +12
	cr: f32             // +16
	cg: f32             // +20
	cb: f32             // +24
	ca: f32             // +28
end
assert AdrenoVertex.SIZE == 32

// Caller-owned parsed glTF 2.0 asset (8,368 bytes; zero heap allocation)
struct GltfAsset
	bin_ptr:       u64              // +0
	bin_len:       u64              // +8
	num_views:     u32              // +16
	num_accessors: u32              // +20
	num_materials: u32              // +24
	num_meshes:    u32              // +28
	num_prims:     u32              // +32
	num_nodes:     u32              // +36
	pad0:          u64              // +40
	views:         u8[512]          // +48   32 * 16
	accessors:     u8[1536]         // +560  64 * 24
	materials:     u8[1024]         // +2096 16 * 64 (mat.MaterialPbr[])
	meshes:        u8[128]          // +3120 16 * 8
	prims:         u8[1024]         // +3248 32 * 32
	nodes:         u8[4096]         // +4272 32 * 128
end
assert GltfAsset.SIZE == 8368

// Extended glTF 2.0 constants & structs (opt-in via region text_ext; zero impact on GltfAsset)
GLTF_INTERP_LINEAR      = 0
GLTF_INTERP_STEP        = 1
GLTF_INTERP_CUBICSPLINE = 2

GLTF_PATH_TRANSLATION   = 0
GLTF_PATH_ROTATION      = 1
GLTF_PATH_SCALE         = 2
GLTF_PATH_WEIGHTS       = 3

struct GltfExtPrim, layout=c
	attr_pos:      u32
	attr_nrm:      u32
	attr_uv0:      u32
	attr_col0:     u32
	attr_tangent:  u32
	attr_joints0:  u32
	attr_weights0: u32
	indices:       u32
	material:      u32
	mode:          u32
	mesh_idx:      u32
	_pad:          u32
end
assert GltfExtPrim.SIZE == 48

struct GltfSkin, layout=c
	inverse_bind_matrices: u32
	skeleton:              i32
	first_joint:           u32
	joint_count:           u32
end
assert GltfSkin.SIZE == 16

struct GltfAnimSampler, layout=c
	input_accessor:  u32
	output_accessor: u32
	interpolation:   u32
	_pad:            u32
end
assert GltfAnimSampler.SIZE == 16

struct GltfAnimChannel, layout=c
	sampler_idx: u32
	target_node: i32
	target_path: u32
	_pad:        u32
end
assert GltfAnimChannel.SIZE == 16

struct GltfAnimation, layout=c
	first_channel: u32
	channel_count: u32
	first_sampler: u32
	sampler_count: u32
end
assert GltfAnimation.SIZE == 16

struct GltfTexture, layout=c
	sampler_idx: i32
	source_idx:  i32
end
assert GltfTexture.SIZE == 8

struct GltfImage, layout=c
	buffer_view: i32
	uri_offset:  u32
	uri_len:     u32
	mime_offset: u32
	mime_len:    u32
	_pad:        u32
end
assert GltfImage.SIZE == 24

struct GltfSampler, layout=c
	mag_filter: u32
	min_filter: u32
	wrap_s:     u32
	wrap_t:     u32
end
assert GltfSampler.SIZE == 16

struct GltfParseBuffers, layout=c
	views_ptr:         u64
	views_cap:         u32
	accessors_cap:     u32
	accessors_ptr:     u64
	meshes_ptr:        u64
	meshes_cap:        u32
	prims_cap:         u32
	prims_ptr:         u64
	nodes_ptr:         u64
	nodes_cap:         u32
	skins_cap:         u32
	skins_ptr:         u64
	skin_joints_ptr:   u64
	skin_joints_cap:   u32
	anims_cap:         u32
	anims_ptr:         u64
	anim_channels_ptr: u64
	anim_channels_cap: u32
	anim_samplers_cap: u32
	anim_samplers_ptr: u64
	textures_ptr:      u64
	textures_cap:      u32
	images_cap:        u32
	images_ptr:        u64
	samplers_ptr:      u64
	samplers_cap:      u32
	_pad:              u32
end
assert GltfParseBuffers.SIZE == 160

struct GltfExtAsset, layout=c
	views:             u64
	accessors:         u64
	meshes:            u64
	prims:             u64
	nodes:             u64
	skins:             u64
	skin_joints:       u64
	animations:        u64
	anim_channels:     u64
	anim_samplers:     u64
	textures:          u64
	images:            u64
	samplers:          u64
	num_views:         u32
	num_accessors:     u32
	num_meshes:        u32
	num_prims:         u32
	num_nodes:         u32
	num_skins:         u32
	num_skin_joints:   u32
	num_animations:    u32
	num_anim_channels: u32
	num_anim_samplers: u32
	num_textures:      u32
	num_images:        u32
	num_samplers:      u32
	_pad:              u32
end
assert GltfExtAsset.SIZE == 160

struct GltfAnimEval, layout=c
	asset:      u64
	out_trs:    u64
	node_count: u32
	time_bits:  u32
end
assert GltfAnimEval.SIZE == 24

import "std/parse.asm" as prs
import "std/json.asm" as json
import "std/scene/material.asm" as mat
import "std/math/math3d.asm" as m3d

if_arch aarch64

	// ============================================================================
	// Machine-Checkable Contracts
	// ============================================================================

	contract parse_tex_index
		inputs    x0, x1
		outputs   x0, x1
		clobbers  x2..x7, x9..x12, flags
		stack_max 256
		stack_net 0
	end

	contract parse_buffer_views
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 288
		stack_net 0
	end

	contract parse_accessors
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 288
		stack_net 0
	end

	contract parse_pbr_block
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 352
		stack_net 0
	end

	contract parse_materials
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 448
		stack_net 0
	end

	contract parse_prim_attrs
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 288
		stack_net 0
	end

	contract parse_meshes
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x12, flags
		stack_max 384
		stack_net 0
	end

	contract parse_nodes
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 320
		stack_net 0
	end

	contract validate
		inputs    x0
		outputs   x0
		clobbers  x1..x7, x9..x15, flags
		stack_max 0
		stack_net 0
	end

	contract parse_json
		inputs    x0, x1, x2, x3, x4
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 544
		stack_net 0
	end

	contract parse_glb
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v4, flags
		stack_max 624
		stack_net 0
	end

	contract node_local_matrix
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x5, v0..v7, v16..v22, flags
		stack_max 16
		stack_net 0
	end

	contract node_world_matrix
		inputs    x0, x1, x2
		outputs   x0
		clobbers  x1..x7, x9..x11, v0..v7, v16..v22, flags
		stack_max 208
		stack_net 0
	end

	contract read_component_f32
		inputs    x0, x1, x2
		outputs   v0
		clobbers  x1, x3, v1, flags
		stack_max 0
		stack_net 0
	end

	contract extract_primitive
		inputs    x0, x1, x2, x3, x4, x5, x6
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v3, flags
		stack_max 112
		stack_net 0
	end

	contract bake_adreno_vertices
		inputs    x0, x1, x2, x3, x4, x5, x6
		outputs   x0
		clobbers  x1..x7, x9..x15, v0..v7, v16..v31, flags
		stack_max 240
		stack_net 0
	end

	// ============================================================================
	// Implementation (Freestanding AArch64, ASIMD)
	// ============================================================================

	region text, requires=asimd, align=16

	align 8
	gltf_norm_consts:
		f32 0.00392156862745098 // [0] 1.0 / 255.0
		f32 1.52590218966964e-5 // [4] 1.0 / 65535.0

		// glTF JSON keys
	js_bufferViews:     byte "bufferViews", 0
	js_accessors:       byte "accessors", 0
	js_materials:       byte "materials", 0
	js_meshes:          byte "meshes", 0
	js_nodes:           byte "nodes", 0
	js_buffer:          byte "buffer", 0
	js_byteOffset:      byte "byteOffset", 0
	js_byteLength:      byte "byteLength", 0
	js_byteStride:      byte "byteStride", 0
	js_bufferView:      byte "bufferView", 0
	js_componentType:   byte "componentType", 0
	js_count:           byte "count", 0
	js_type:            byte "type", 0
	js_normalized:      byte "normalized", 0
	js_sparse:          byte "sparse", 0
	js_SCALAR:          byte "SCALAR", 0
	js_VEC2:            byte "VEC2", 0
	js_VEC3:            byte "VEC3", 0
	js_VEC4:            byte "VEC4", 0
	js_MAT4:            byte "MAT4", 0
	js_pbrMR:           byte "pbrMetallicRoughness", 0
	js_baseColorFactor: byte "baseColorFactor", 0
	js_metallicFactor:  byte "metallicFactor", 0
	js_roughnessFactor: byte "roughnessFactor", 0
	js_baseColorTex:    byte "baseColorTexture", 0
	js_mrTex:           byte "metallicRoughnessTexture", 0
	js_normalTex:       byte "normalTexture", 0
	js_emissiveFactor:  byte "emissiveFactor", 0
	js_alphaMode:       byte "alphaMode", 0
	js_alphaCutoff:     byte "alphaCutoff", 0
	js_doubleSided:     byte "doubleSided", 0
	js_extensions:      byte "extensions", 0
	js_unlit_ext:       byte "KHR_materials_unlit", 0
	js_OPAQUE:          byte "OPAQUE", 0
	js_MASK:            byte "MASK", 0
	js_BLEND:           byte "BLEND", 0
	js_index:           byte "index", 0
	js_primitives:      byte "primitives", 0
	js_attributes:      byte "attributes", 0
	js_POSITION:        byte "POSITION", 0
	js_NORMAL:          byte "NORMAL", 0
	js_TEXCOORD_0:      byte "TEXCOORD_0", 0
	js_COLOR_0:         byte "COLOR_0", 0
	js_indices:         byte "indices", 0
	js_material:        byte "material", 0
	js_mode:            byte "mode", 0
	js_mesh:            byte "mesh", 0
	js_children:        byte "children", 0
	js_translation:     byte "translation", 0
	js_rotation:        byte "rotation", 0
	js_scale:           byte "scale", 0
	js_matrix:          byte "matrix", 0

	align 4
	// parse_tex_index(x0=cur, x1=end) -> x0=next (0=fail), x1=tex_idx
	// Parses glTF textureInfo object `{"index": N, ...}` strictly via std/json.asm.
	parse_tex_index:
		frame save x30, x19..x24 align 16
			mov x20, x1
			movi x21, GLTF_NONE
			bl json.object_begin
			cbz x0, .fail
			cbnz x1, .fail                  // empty {} missing required "index"
			mov x19, x0
		.lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x22, x1
			mov x23, x2
			mov x24, x3
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_index
			bl json.string_equals_cstr
			cbz x0, .skip_v
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail
			mov x19, x0
			mov w21, w1
			b .step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .lp
			cmp w21, -1
			b.eq .fail
			mov x0, x19
			mov x1, x21
			b .done
		.fail:
			mov x0, 0
			mov x1, 0
		.done:
		end
		ret

		// parse_buffer_views(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
	parse_buffer_views:
		frame save x30, x19..x27 align 16
			mov x20, x1
			mov x21, x2
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.arr_lp:
			ldr w22, [x21, GltfAsset.num_views]
			cmp w22, GLTF_MAX_VIEWS
			b.hs .fail
			add x23, x21, GltfAsset.views
			add x23, x23, x22, lsl 4
			str wzr, [x23, GltfBufferView.buffer]
			str wzr, [x23, GltfBufferView.byte_offset]
			str wzr, [x23, GltfBufferView.byte_length]
			str wzr, [x23, GltfBufferView.byte_stride]

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_done
		.obj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3

			mov x27, GltfBufferView.buffer
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_buffer
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfBufferView.byte_offset
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_byteOffset
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfBufferView.byte_length
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_byteLength
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfBufferView.byte_stride
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_byteStride
			bl json.string_equals_cstr
			cbz x0, .skip_v
		.u32_f:
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			str w1, [x23, x27]
			mov x19, x0
			b .obj_step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.obj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_lp
		.obj_done:
			add w22, w22, 1
			str w22, [x21, GltfAsset.num_views]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .arr_lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_accessors(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
	parse_accessors:
		frame save x30, x19..x27 align 16
			mov x20, x1
			mov x21, x2
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.arr_lp:
			ldr w22, [x21, GltfAsset.num_accessors]
			cmp w22, GLTF_MAX_ACCESSORS
			b.hs .fail
			add x23, x21, GltfAsset.accessors
			mov x4, GltfAccessor.SIZE
			madd x23, x22, x4, x23
			movi w4, GLTF_NONE
			str w4,  [x23, GltfAccessor.buffer_view]
			str wzr, [x23, GltfAccessor.byte_offset]
			str wzr, [x23, GltfAccessor.comp_type]
			str wzr, [x23, GltfAccessor.count]
			str wzr, [x23, GltfAccessor.elem_comps]
			str wzr, [x23, GltfAccessor.normalized]

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_done
		.obj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3

			// Reject unsupported sparse accessors explicitly
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_sparse
			bl json.string_equals_cstr
			cbnz x0, .fail

			mov x27, GltfAccessor.buffer_view
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_bufferView
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfAccessor.byte_offset
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_byteOffset
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfAccessor.comp_type
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_componentType
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x27, GltfAccessor.count
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_count
			bl json.string_equals_cstr
			cbnz x0, .u32_f

			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_type
			bl json.string_equals_cstr
			cbz x0, .chk_norm
			mov x0, x19
			mov x1, x20
			bl json.scan_string
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3
			mov w27, GLTF_TYPE_SCALAR
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_SCALAR
			bl json.string_equals_cstr
			cbnz x0, .set_type
			mov w27, GLTF_TYPE_VEC2
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_VEC2
			bl json.string_equals_cstr
			cbnz x0, .set_type
			mov w27, GLTF_TYPE_VEC3
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_VEC3
			bl json.string_equals_cstr
			cbnz x0, .set_type
			mov w27, GLTF_TYPE_VEC4
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_VEC4
			bl json.string_equals_cstr
			cbnz x0, .set_type
			mov w27, GLTF_TYPE_MAT4
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_MAT4
			bl json.string_equals_cstr
			cbz x0, .fail
		.set_type:
			str w27, [x23, GltfAccessor.elem_comps]
			b .obj_step

		.chk_norm:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_normalized
			bl json.string_equals_cstr
			cbz x0, .skip_v
			mov x0, x19
			mov x1, x20
			bl json.read_bool
			cbz x0, .fail
			str w1, [x23, GltfAccessor.normalized]
			mov x19, x0
			b .obj_step

		.u32_f:
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail
			str w1, [x23, x27]
			mov x19, x0
			b .obj_step

		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.obj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_lp
		.obj_done:
			add w22, w22, 1
			str w22, [x21, GltfAsset.num_accessors]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .arr_lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_pbr_block(x0=cur, x1=end, x2=MaterialPbr*) -> x0=next (0=fail)
	parse_pbr_block:
		frame save x30, x19..x24 align 16
			mov x20, x1
			mov x21, x2
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x22, x1
			mov x23, x2
			mov x24, x3

			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_baseColorFactor
			bl json.string_equals_cstr
			cbz x0, .chk_met
			mov x0, x19
			mov x1, x20
			add x2, x21, mat.MaterialPbr.base_r
			mov x3, 4
			mov x4, 4
			bl json.read_f32_array
			cbz x0, .fail
			mov x19, x0
			b .step
		.chk_met:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_metallicFactor
			bl json.string_equals_cstr
			cbz x0, .chk_rgh
			mov x0, x19
			mov x1, x20
			bl json.read_f32
			cbz x0, .fail
			str s0, [x21, mat.MaterialPbr.metallic]
			mov x19, x0
			b .step
		.chk_rgh:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_roughnessFactor
			bl json.string_equals_cstr
			cbz x0, .chk_btex
			mov x0, x19
			mov x1, x20
			bl json.read_f32
			cbz x0, .fail
			str s0, [x21, mat.MaterialPbr.roughness]
			mov x19, x0
			b .step
		.chk_btex:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_baseColorTex
			bl json.string_equals_cstr
			cbz x0, .chk_mrtex
			mov x0, x19
			mov x1, x20
			bl parse_tex_index
			cbz x0, .fail
			mov x19, x0
			str w1, [x21, mat.MaterialPbr.base_color_tex]
			ldr w4, [x21, mat.MaterialPbr.flags]
			orr w4, w4, mat.MAT_FLAG_HAS_BASE_TEX
			str w4, [x21, mat.MaterialPbr.flags]
			b .step
		.chk_mrtex:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_mrTex
			bl json.string_equals_cstr
			cbz x0, .skip_v
			mov x0, x19
			mov x1, x20
			bl parse_tex_index
			cbz x0, .fail
			mov x19, x0
			str w1, [x21, mat.MaterialPbr.mr_tex]
			ldr w4, [x21, mat.MaterialPbr.flags]
			orr w4, w4, mat.MAT_FLAG_HAS_MR_TEX
			str w4, [x21, mat.MaterialPbr.flags]
			b .step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_materials(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
	parse_materials:
		frame save x30, x19..x27 align 16
			mov x20, x1
			mov x21, x2
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.arr_lp:
			ldr w22, [x21, GltfAsset.num_materials]
			cmp w22, GLTF_MAX_MATERIALS
			b.hs .fail
			add x23, x21, GltfAsset.materials
			add x23, x23, x22, lsl 6
			mov x0, x23
			bl mat.init_gltf_default

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_done
		.obj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3

			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_pbrMR
			bl json.string_equals_cstr
			cbz x0, .chk_em
			mov x0, x19
			mov x1, x20
			mov x2, x23
			bl parse_pbr_block
			cbz x0, .fail
			mov x19, x0
			b .obj_step
		.chk_em:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_emissiveFactor
			bl json.string_equals_cstr
			cbz x0, .chk_nrm
			mov x0, x19
			mov x1, x20
			add x2, x23, mat.MaterialPbr.emissive_r
			mov x3, 3
			mov x4, 3
			bl json.read_f32_array
			cbz x0, .fail
			mov x19, x0
			b .obj_step
		.chk_nrm:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_normalTex
			bl json.string_equals_cstr
			cbz x0, .chk_am
			mov x0, x19
			mov x1, x20
			bl parse_tex_index
			cbz x0, .fail
			mov x19, x0
			str w1, [x23, mat.MaterialPbr.normal_tex]
			ldr w4, [x23, mat.MaterialPbr.flags]
			orr w4, w4, mat.MAT_FLAG_HAS_NORMAL_TEX
			str w4, [x23, mat.MaterialPbr.flags]
			b .obj_step
		.chk_am:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_alphaMode
			bl json.string_equals_cstr
			cbz x0, .chk_ac
			mov x0, x19
			mov x1, x20
			bl json.scan_string
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3
			mov w27, mat.MAT_ALPHA_OPAQUE
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_OPAQUE
			bl json.string_equals_cstr
			cbnz x0, .set_am
			mov w27, mat.MAT_ALPHA_MASK
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_MASK
			bl json.string_equals_cstr
			cbnz x0, .set_am
			mov w27, mat.MAT_ALPHA_BLEND
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_BLEND
			bl json.string_equals_cstr
			cbz x0, .fail
		.set_am:
			ldr w4, [x23, mat.MaterialPbr.flags]
			bic w4, w4, mat.MAT_FLAG_ALPHA_MASK
			orr w4, w4, w27, lsl mat.MAT_FLAG_ALPHA_SHIFT
			str w4, [x23, mat.MaterialPbr.flags]
			b .obj_step
		.chk_ac:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_alphaCutoff
			bl json.string_equals_cstr
			cbz x0, .chk_ds
			mov x0, x19
			mov x1, x20
			bl json.read_f32
			cbz x0, .fail
			str s0, [x23, mat.MaterialPbr.alpha_cutoff]
			mov x19, x0
			b .obj_step
		.chk_ds:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_doubleSided
			bl json.string_equals_cstr
			cbz x0, .chk_ext
			mov x0, x19
			mov x1, x20
			bl json.read_bool
			cbz x0, .fail
			mov x19, x0
			cbz x1, .obj_step
			ldr w4, [x23, mat.MaterialPbr.flags]
			orr w4, w4, mat.MAT_FLAG_DOUBLE_SIDED
			str w4, [x23, mat.MaterialPbr.flags]
			b .obj_step
		.chk_ext:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_extensions
			bl json.string_equals_cstr
			cbz x0, .skip_v
			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_step
		.ext_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x0, x1
			mov x1, x2
			mov x2, x3
			adr x3, js_unlit_ext
			bl json.string_equals_cstr
			cbz x0, .ext_skip
			ldr w4, [x23, mat.MaterialPbr.flags]
			orr w4, w4, mat.MAT_FLAG_UNLIT
			str w4, [x23, mat.MaterialPbr.flags]
		.ext_skip:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ext_lp
			b .obj_step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.obj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_lp
		.obj_done:
			mov x0, x23
			bl mat.validate
			cbz x0, .fail
			add w22, w22, 1
			str w22, [x21, GltfAsset.num_materials]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .arr_lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_prim_attrs(x0=cur, x1=end, x2=GltfPrimitive*) -> x0=next (0=fail)
	parse_prim_attrs:
		frame save x30, x19..x25 align 16
			mov x20, x1
			mov x21, x2
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x22, x1
			mov x23, x2
			mov x24, x3

			mov x25, GltfPrimitive.attr_pos
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_POSITION
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x25, GltfPrimitive.attr_nrm
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_NORMAL
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x25, GltfPrimitive.attr_uv0
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_TEXCOORD_0
			bl json.string_equals_cstr
			cbnz x0, .u32_f
			mov x25, GltfPrimitive.attr_col0
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_COLOR_0
			bl json.string_equals_cstr
			cbz x0, .skip_v
		.u32_f:
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail
			str w1, [x21, x25]
			mov x19, x0
			b .step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_meshes(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
	parse_meshes:
		frame save x30, x19..x27, locals(ks: u64), align 16
			mov x20, x1
			mov x21, x2
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.mesh_lp:
			ldr w22, [x21, GltfAsset.num_meshes]
			cmp w22, GLTF_MAX_MESHES
			b.hs .fail
			add x23, x21, GltfAsset.meshes
			add x23, x23, x22, lsl 3
			ldr w4, [x21, GltfAsset.num_prims]
			str w4,  [x23, GltfMesh.first_prim]
			str wzr, [x23, GltfMesh.prim_count]

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .mobj_done
		.mobj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x0, x1
			mov x1, x2
			mov x2, x3
			adr x3, js_primitives
			bl json.string_equals_cstr
			cbz x0, .mskip_v

			mov x0, x19
			mov x1, x20
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .mobj_step
		.prim_lp:
			ldr w26, [x21, GltfAsset.num_prims]
			cmp w26, GLTF_MAX_PRIMS
			b.hs .fail
			add x27, x21, GltfAsset.prims
			add x27, x27, x26, lsl 5
			movi w4, GLTF_NONE
			str w4, [x27, GltfPrimitive.attr_pos]
			str w4, [x27, GltfPrimitive.attr_nrm]
			str w4, [x27, GltfPrimitive.attr_uv0]
			str w4, [x27, GltfPrimitive.attr_col0]
			str w4, [x27, GltfPrimitive.indices]
			str w4, [x27, GltfPrimitive.material]
			mov w4, GLTF_MODE_TRIANGLES
			str w4, [x27, GltfPrimitive.mode]
			str w22, [x27, GltfPrimitive.mesh_idx]

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .pobj_done
		.pobj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			str x3, [sp, frame.ks]

			mov x0, x24
			mov x1, x25
			ldr x2, [sp, frame.ks]
			adr x3, js_attributes
			bl json.string_equals_cstr
			cbz x0, .p_chk
			mov x0, x19
			mov x1, x20
			mov x2, x27
			bl parse_prim_attrs
			cbz x0, .fail
			mov x19, x0
			b .pobj_step
		.p_chk:
			mov x0, x24
			mov x1, x25
			ldr x2, [sp, frame.ks]
			adr x3, js_indices
			bl json.string_equals_cstr
			cbnz x0, .p_set_idx
			mov x0, x24
			mov x1, x25
			ldr x2, [sp, frame.ks]
			adr x3, js_material
			bl json.string_equals_cstr
			cbnz x0, .p_set_mat
			mov x0, x24
			mov x1, x25
			ldr x2, [sp, frame.ks]
			adr x3, js_mode
			bl json.string_equals_cstr
			cbz x0, .p_skip
			mov x24, GltfPrimitive.mode
			b .p_u32
		.p_set_idx:
			mov x24, GltfPrimitive.indices
			b .p_u32
		.p_set_mat:
			mov x24, GltfPrimitive.material
		.p_u32:
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail
			str w1, [x27, x24]
			mov x19, x0
			b .pobj_step
		.p_skip:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.pobj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .pobj_lp
		.pobj_done:
			add w26, w26, 1
			str w26, [x21, GltfAsset.num_prims]
			ldr w4, [x23, GltfMesh.prim_count]
			add w4, w4, 1
			str w4, [x23, GltfMesh.prim_count]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .prim_lp
			b .mobj_step

		.mskip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.mobj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .mobj_lp
		.mobj_done:
			ldr w4, [x23, GltfMesh.prim_count]
			cbz w4, .fail                   // glTF 2.0 requires >= 1 primitive per mesh
			add w22, w22, 1
			str w22, [x21, GltfAsset.num_meshes]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .mesh_lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_nodes(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
		// Enforces mutual exclusion of `matrix` and TRS (`translation`/`rotation`/`scale`) per glTF 2.0 §5.22.
	parse_nodes:
		frame save x30, x19..x27, locals(flags: u64), align 16
			mov x20, x1
			mov x21, x2

			// Pre-initialize all GLTF_MAX_NODES slots (parent=-1, mesh=-1, T=0, R=(0,0,0,1), S=(1,1,1))
			movi x9, GltfAsset.nodes
			add x9, x21, x9
			mov w10, 0
			mov w11, -1
			movi w12, 0x3f800000
		.init_n:
			cmp w10, GLTF_MAX_NODES
			b.hs .init_done
			add x4, x9, x10, lsl 7
			str w11, [x4, GltfNode.mesh]
			str w11, [x4, GltfNode.parent]
			str wzr, [x4, GltfNode.has_matrix]
			str wzr, [x4, GltfNode.tx]
			str wzr, [x4, GltfNode.ty]
			str wzr, [x4, GltfNode.tz]
			str wzr, [x4, GltfNode.rx]
			str wzr, [x4, GltfNode.ry]
			str wzr, [x4, GltfNode.rz]
			str w12, [x4, GltfNode.rw]
			str w12, [x4, GltfNode.sx]
			str w12, [x4, GltfNode.sy]
			str w12, [x4, GltfNode.sz]
			add w10, w10, 1
			b .init_n
		.init_done:

			mov x1, x20
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ok
		.arr_lp:
			ldr w22, [x21, GltfAsset.num_nodes]
			cmp w22, GLTF_MAX_NODES
			b.hs .fail
			movi x23, GltfAsset.nodes
			add x23, x21, x23
			add x23, x23, x22, lsl 7
			str xzr, [sp, frame.flags]      // bit0=has_trs, bit1=has_matrix

			mov x0, x19
			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_done
		.obj_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x24, x1
			mov x25, x2
			mov x26, x3

			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_mesh
			bl json.string_equals_cstr
			cbz x0, .chk_t
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			cmp w1, -1
			b.eq .fail
			str w1, [x23, GltfNode.mesh]
			mov x19, x0
			b .obj_step
		.chk_t:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_translation
			bl json.string_equals_cstr
			cbz x0, .chk_r
			ldr w9, [sp, frame.flags]
			orr w9, w9, 1
			str w9, [sp, frame.flags]
			mov x0, x19
			mov x1, x20
			add x2, x23, GltfNode.tx
			mov x3, 3
			mov x4, 3
			bl json.read_f32_array
			cbz x0, .fail
			mov x19, x0
			b .obj_step
		.chk_r:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_rotation
			bl json.string_equals_cstr
			cbz x0, .chk_s
			ldr w9, [sp, frame.flags]
			orr w9, w9, 1
			str w9, [sp, frame.flags]
			mov x0, x19
			mov x1, x20
			add x2, x23, GltfNode.rx
			mov x3, 4
			mov x4, 4
			bl json.read_f32_array
			cbz x0, .fail
			mov x19, x0
			b .obj_step
		.chk_s:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_scale
			bl json.string_equals_cstr
			cbz x0, .chk_m
			ldr w9, [sp, frame.flags]
			orr w9, w9, 1
			str w9, [sp, frame.flags]
			mov x0, x19
			mov x1, x20
			add x2, x23, GltfNode.sx
			mov x3, 3
			mov x4, 3
			bl json.read_f32_array
			cbz x0, .fail
			mov x19, x0
			b .obj_step
		.chk_m:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_matrix
			bl json.string_equals_cstr
			cbz x0, .chk_ch
			ldr w9, [sp, frame.flags]
			orr w9, w9, 2
			str w9, [sp, frame.flags]
			mov x0, x19
			mov x1, x20
			add x2, x23, GltfNode.matrix
			mov x3, 16
			mov x4, 16
			bl json.read_f32_array
			cbz x0, .fail
			mov w4, 1
			str w4, [x23, GltfNode.has_matrix]
			mov x19, x0
			b .obj_step
		.chk_ch:
			mov x0, x24
			mov x1, x25
			mov x2, x26
			adr x3, js_children
			bl json.string_equals_cstr
			cbz x0, .skip_v
			mov x0, x19
			mov x1, x20
			bl json.array_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_step
		.ch_lp:
			mov x0, x19
			mov x1, x20
			bl json.read_u32
			cbz x0, .fail
			mov x19, x0
			cmp x1, GLTF_MAX_NODES
			b.hs .fail
			movi x27, GltfAsset.nodes
			add x27, x21, x27
			add x27, x27, x1, lsl 7
			ldr w4, [x27, GltfNode.parent]
			cmp w4, -1
			b.ne .fail                      // reject multi-parent node
			str w22, [x27, GltfNode.parent]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .ch_lp
			b .obj_step
		.skip_v:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.obj_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .obj_lp
		.obj_done:
			ldr w9, [sp, frame.flags]
			cmp w9, 3
			b.eq .fail                      // glTF 2.0 §5.22: node cannot specify both matrix and TRS
			add w22, w22, 1
			str w22, [x21, GltfAsset.num_nodes]
			mov x0, x19
			mov x1, x20
			bl json.array_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .arr_lp
		.ok:
			mov x0, x19
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// validate(x0=GltfAsset*) -> x0=1 valid / 0 invalid
	validate:
		ldr x1, [x0, GltfAsset.bin_len]
		ldr x2, [x0, GltfAsset.bin_ptr]

		// 1. Validate bufferViews[0..num_views-1]: buffer == 0, (u64)off + len <= bin_len
		ldr w3, [x0, GltfAsset.num_views]
		add x4, x0, GltfAsset.views
		mov w5, 0
	.bv_lp:
		cmp w5, w3
		b.hs .val_acc
		add x6, x4, x5, lsl 4
		ldr w7, [x6, GltfBufferView.buffer]
		cbnz w7, .bad
		ldr w9, [x6, GltfBufferView.byte_offset]
		ldr w10, [x6, GltfBufferView.byte_length]
		add x11, x9, x10
		cmp x11, x1
		b.hi .bad
		cbz x10, .bv_nx
		cbz x2, .bad
	.bv_nx:
		add w5, w5, 1
		b .bv_lp

		// 2. Validate accessors[0..num_accessors-1]
	.val_acc:
		ldr w3, [x0, GltfAsset.num_accessors]
		ldr w12, [x0, GltfAsset.num_views]
		add x4, x0, GltfAsset.accessors
		mov w5, 0
	.ac_lp:
		cmp w5, w3
		b.hs .val_prims
		mov x6, GltfAccessor.SIZE
		madd x6, x5, x6, x4
		ldr w7, [x6, GltfAccessor.buffer_view]
		cmp w7, w12
		b.hs .bad
		ldr w9, [x6, GltfAccessor.comp_type]
		sub w9, w9, 0x1000
		mov x10, 1
		cmp w9, GLTF_COMP_U8 - 0x1000
		b.eq .cs_ok
		mov x10, 2
		cmp w9, GLTF_COMP_U16 - 0x1000
		b.eq .cs_ok
		mov x10, 4
		cmp w9, GLTF_COMP_U32 - 0x1000
		b.eq .cs_ok
		cmp w9, GLTF_COMP_F32 - 0x1000
		b.ne .bad
	.cs_ok:
		ldr w11, [x6, GltfAccessor.elem_comps]
		cbz w11, .bad
		ldr w9, [x6, GltfAccessor.normalized]
		cbz w9, .norm_ok
		cmp x10, 4
		b.eq .bad
	.norm_ok:
		mul x13, x10, x11
		add x14, x0, GltfAsset.views
		add x14, x14, x7, lsl 4
		ldr w9, [x14, GltfBufferView.byte_offset]
		ldr w11, [x6, GltfAccessor.byte_offset]
		orr w9, w9, w11
		sub x15, x10, 1
		tst x9, x15
		b.ne .bad
		ldr w15, [x14, GltfBufferView.byte_stride]
		cbnz w15, .chk_stride
		mov x15, x13
		b .stride_ok
	.chk_stride:
		cmp x15, 4
		b.lo .bad
		cmp x15, 252
		b.hi .bad
		tst x15, 3
		b.ne .bad
		cmp x15, x13
		b.lo .bad
	.stride_ok:
		ldr w9, [x6, GltfAccessor.count]
		cbz w9, .bad
		ldr w10, [x6, GltfAccessor.byte_offset]
		sub x11, x9, 1
		madd x11, x11, x15, x13
		add x11, x11, x10
		ldr w10, [x14, GltfBufferView.byte_length]
		cmp x11, x10
		b.hi .bad
		add w5, w5, 1
		b .ac_lp

		// 3. Validate primitives[0..num_prims-1]
	.val_prims:
		ldr w3, [x0, GltfAsset.num_prims]
		ldr w12, [x0, GltfAsset.num_accessors]
		ldr w13, [x0, GltfAsset.num_materials]
		add x4, x0, GltfAsset.prims
		mov w5, 0
	.pr_lp:
		cmp w5, w3
		b.hs .val_nodes
		add x6, x4, x5, lsl 5
		ldr w7, [x6, GltfPrimitive.mode]
		cmp w7, GLTF_MODE_TRIANGLES
		b.ne .bad
		ldr w7, [x6, GltfPrimitive.attr_pos]
		cmp w7, w12
		b.hs .bad
		add x14, x0, GltfAsset.accessors
		mov x15, GltfAccessor.SIZE
		madd x9, x7, x15, x14
		ldr w10, [x9, GltfAccessor.comp_type]
		sub w10, w10, 0x1000
		cmp w10, GLTF_COMP_F32 - 0x1000
		b.ne .bad
		ldr w10, [x9, GltfAccessor.elem_comps]
		cmp w10, GLTF_TYPE_VEC3
		b.ne .bad
		ldr w11, [x9, GltfAccessor.count]
		cbz w11, .bad

		ldr w7, [x6, GltfPrimitive.attr_nrm]
		cmp w7, -1
		b.eq .p_uv
		cmp w7, w12
		b.hs .bad
		madd x9, x7, x15, x14
		ldr w10, [x9, GltfAccessor.comp_type]
		sub w10, w10, 0x1000
		cmp w10, GLTF_COMP_F32 - 0x1000
		b.ne .bad
		ldr w10, [x9, GltfAccessor.elem_comps]
		cmp w10, GLTF_TYPE_VEC3
		b.ne .bad
		ldr w10, [x9, GltfAccessor.count]
		cmp w10, w11
		b.ne .bad

	.p_uv:
		ldr w7, [x6, GltfPrimitive.attr_uv0]
		cmp w7, -1
		b.eq .p_col
		cmp w7, w12
		b.hs .bad
		madd x9, x7, x15, x14
		ldr w10, [x9, GltfAccessor.elem_comps]
		cmp w10, GLTF_TYPE_VEC2
		b.ne .bad
		ldr w10, [x9, GltfAccessor.comp_type]
		sub w10, w10, 0x1000
		cmp w10, GLTF_COMP_U32 - 0x1000
		b.eq .bad
		cmp w10, GLTF_COMP_F32 - 0x1000
		b.eq .p_uv_cnt
		ldr w10, [x9, GltfAccessor.normalized]
		cbz w10, .bad
	.p_uv_cnt:
		ldr w10, [x9, GltfAccessor.count]
		cmp w10, w11
		b.ne .bad

	.p_col:
		ldr w7, [x6, GltfPrimitive.attr_col0]
		cmp w7, -1
		b.eq .p_idx
		cmp w7, w12
		b.hs .bad
		madd x9, x7, x15, x14
		ldr w10, [x9, GltfAccessor.elem_comps]
		cmp w10, GLTF_TYPE_VEC3
		b.eq .p_col_t
		cmp w10, GLTF_TYPE_VEC4
		b.ne .bad
	.p_col_t:
		ldr w10, [x9, GltfAccessor.comp_type]
		sub w10, w10, 0x1000
		cmp w10, GLTF_COMP_U32 - 0x1000
		b.eq .bad
		cmp w10, GLTF_COMP_F32 - 0x1000
		b.eq .p_col_cnt
		ldr w10, [x9, GltfAccessor.normalized]
		cbz w10, .bad
	.p_col_cnt:
		ldr w10, [x9, GltfAccessor.count]
		cmp w10, w11
		b.ne .bad

	.p_idx:
		ldr w7, [x6, GltfPrimitive.indices]
		cmp w7, -1
		b.ne .p_idx_has
		mov w9, 3
		udiv w10, w11, w9
		msub w10, w10, w9, w11
		cbnz w10, .bad
		b .p_mat
	.p_idx_has:
		cmp w7, w12
		b.hs .bad
		madd x9, x7, x15, x14
		ldr w10, [x9, GltfAccessor.elem_comps]
		cmp w10, GLTF_TYPE_SCALAR
		b.ne .bad
		ldr w10, [x9, GltfAccessor.comp_type]
		sub w10, w10, 0x1000
		cmp w10, GLTF_COMP_F32 - 0x1000
		b.eq .bad
		ldr w7, [x9, GltfAccessor.buffer_view]
		add x10, x0, GltfAsset.views
		add x10, x10, x7, lsl 4
		ldr w7, [x10, GltfBufferView.byte_stride]
		cbnz w7, .bad
		ldr w10, [x9, GltfAccessor.count]
		cbz w10, .bad
		mov w9, 3
		udiv w11, w10, w9
		msub w11, w11, w9, w10
		cbnz w11, .bad

	.p_mat:
		ldr w7, [x6, GltfPrimitive.material]
		cmp w7, -1
		b.eq .pr_nx
		cmp w7, w13
		b.hs .bad
	.pr_nx:
		add w5, w5, 1
		b .pr_lp

		// 4. Validate nodes[0..num_nodes-1] + OOB children[] in [num_nodes..GLTF_MAX_NODES-1]
	.val_nodes:
		ldr w3, [x0, GltfAsset.num_nodes]
		ldr w12, [x0, GltfAsset.num_meshes]
		movi x4, GltfAsset.nodes
		add x4, x0, x4
		mov w5, 0
	.nd_lp:
		cmp w5, w3
		b.hs .val_oob_children
		add x6, x4, x5, lsl 7
		ldr w7, [x6, GltfNode.mesh]
		cmp w7, -1
		b.eq .nd_par
		cmp w7, w12
		b.hs .bad
	.nd_par:
		mov w9, w5
		mov w10, 0
	.par_walk:
		add x11, x4, x9, lsl 7
		ldr w9, [x11, GltfNode.parent]
		cmp w9, -1
		b.eq .nd_nx
		cmp w9, w3
		b.hs .bad
		add w10, w10, 1
		cmp w10, w3
		b.hs .bad
		b .par_walk
	.nd_nx:
		add w5, w5, 1
		b .nd_lp

	.val_oob_children:
		cbz w3, .ok
	.oob_ch_lp:
		cmp w5, GLTF_MAX_NODES
		b.hs .ok
		add x6, x4, x5, lsl 7
		ldr w7, [x6, GltfNode.parent]
		cmp w7, -1
		b.ne .bad
		add w5, w5, 1
		b .oob_ch_lp

	.ok:
		mov x0, 1
		ret
	.bad:
		mov x0, 0
		ret

		// parse_json(x0=json_ptr, x1=json_len, x2=bin_ptr, x3=bin_len, x4=GltfAsset*) -> x0=1 ok / 0 fail
	parse_json:
		frame save x30, x19..x26 align 16
			cbz x0, .fail
			cbz x1, .fail
			cbz x4, .fail
			add x20, x0, x1
			mov x21, x4

			str x2,  [x21, GltfAsset.bin_ptr]
			str x3,  [x21, GltfAsset.bin_len]
			str wzr, [x21, GltfAsset.num_views]
			str wzr, [x21, GltfAsset.num_accessors]
			str wzr, [x21, GltfAsset.num_materials]
			str wzr, [x21, GltfAsset.num_meshes]
			str wzr, [x21, GltfAsset.num_prims]
			str wzr, [x21, GltfAsset.num_nodes]
			mov w26, 0                      // seen top-level section mask

			mov x1, x20
			bl json.object_begin
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .top_done
		.top_lp:
			mov x0, x19
			mov x1, x20
			bl json.object_key
			cbz x0, .fail
			mov x19, x0
			mov x22, x1
			mov x23, x2
			mov x24, x3

			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_bufferViews
			bl json.string_equals_cstr
			cbz x0, .k_acc
			tst w26, 1
			b.ne .fail
			orr w26, w26, 1
			mov x0, x19
			mov x1, x20
			mov x2, x21
			bl parse_buffer_views
			cbz x0, .fail
			mov x19, x0
			b .top_step
		.k_acc:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_accessors
			bl json.string_equals_cstr
			cbz x0, .k_mat
			tst w26, 2
			b.ne .fail
			orr w26, w26, 2
			mov x0, x19
			mov x1, x20
			mov x2, x21
			bl parse_accessors
			cbz x0, .fail
			mov x19, x0
			b .top_step
		.k_mat:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_materials
			bl json.string_equals_cstr
			cbz x0, .k_mesh
			tst w26, 4
			b.ne .fail
			orr w26, w26, 4
			mov x0, x19
			mov x1, x20
			mov x2, x21
			bl parse_materials
			cbz x0, .fail
			mov x19, x0
			b .top_step
		.k_mesh:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_meshes
			bl json.string_equals_cstr
			cbz x0, .k_node
			tst w26, 8
			b.ne .fail
			orr w26, w26, 8
			mov x0, x19
			mov x1, x20
			mov x2, x21
			bl parse_meshes
			cbz x0, .fail
			mov x19, x0
			b .top_step
		.k_node:
			mov x0, x22
			mov x1, x23
			mov x2, x24
			adr x3, js_nodes
			bl json.string_equals_cstr
			cbz x0, .k_skip
			tst w26, 16
			b.ne .fail
			orr w26, w26, 16
			mov x0, x19
			mov x1, x20
			mov x2, x21
			bl parse_nodes
			cbz x0, .fail
			mov x19, x0
			b .top_step
		.k_skip:
			mov x0, x19
			mov x1, x20
			bl json.skip_value
			cbz x0, .fail
			mov x19, x0
		.top_step:
			mov x0, x19
			mov x1, x20
			bl json.object_step
			cbz x0, .fail
			mov x19, x0
			cbnz x1, .top_lp
		.top_done:
			mov x0, x19
			mov x1, x20
			bl prs.skip_ws
			cmp x0, x20
			b.ne .fail
			mov x0, x21
			bl validate
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// parse_glb(x0=glb_ptr, x1=glb_len, x2=GltfAsset*) -> x0=1 ok / 0 fail
	parse_glb:
		frame save x30, x19..x24 align 16
			cbz x0, .fail
			cbz x2, .fail
			cmp x1, 20
			b.lo .fail

			ldr w3, [x0, 0]
			movi w4, GLB_MAGIC
			cmp w3, w4
			b.ne .fail
			ldr w3, [x0, 4]
			cmp w3, GLB_VERSION
			b.ne .fail
			ldr w19, [x0, 8]
			cmp x19, 20
			b.lo .fail
			cmp x19, x1
			b.ne .fail

			ldr w20, [x0, 12]
			ldr w3,  [x0, 16]
			movi w4, GLB_CHUNK_JSON
			cmp w3, w4
			b.ne .fail
			cbz x20, .fail
			tst x20, 3
			b.ne .fail
			add x21, x20, 20
			cmp x21, x19
			b.hi .fail

			add x22, x0, 20
			mov x23, 0
			mov x24, 0
			mov x10, 1
		.ck_lp:
			cmp x21, x19
			b.hs .parse_now
			add x5, x21, 8
			cmp x5, x19
			b.hi .fail
			ldr w6, [x0, x21]
			add x7, x21, 4
			ldr w7, [x0, x7]
			tst x6, 3
			b.ne .fail
			add x9, x5, x6
			cmp x9, x19
			b.hi .fail
			movi w4, GLB_CHUNK_BIN
			cmp w7, w4
			b.ne .ck_nx
			cmp x10, 1
			b.ne .fail
			add x23, x0, x5
			mov x24, x6
		.ck_nx:
			add x10, x10, 1
			mov x21, x9
			b .ck_lp

		.parse_now:
			mov x4, x2
			mov x0, x22
			mov x1, x20
			mov x2, x23
			mov x3, x24
			bl parse_json
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// node_local_matrix(x0=GltfAsset*, x1=node_idx, x2=out_mat4*) -> x0=1 ok / 0 fail
		// Delegates TRS -> Mat4 directly to std/math/math3d.asm (`m3d.mat4_from_trs`).
	node_local_matrix:
		frame save x30 align 16
			cbz x0, .fail
			cbz x2, .fail
			ldr w3, [x0, GltfAsset.num_nodes]
			cmp x1, x3
			b.hs .fail
			movi x4, GltfAsset.nodes
			add x4, x0, x4
			add x4, x4, x1, lsl 7
			ldr w3, [x4, GltfNode.has_matrix]
			cbz w3, .trs
			add x4, x4, GltfNode.matrix
			mov w5, 16
		.cpy_m:
			ldr w3, [x4], 4
			str w3, [x2], 4
			subs w5, w5, 1
			b.ne .cpy_m
			mov x0, 1
			b .done
		.trs:
			mov x0, x2
			add x1, x4, GltfNode.tx
			add x2, x4, GltfNode.rx
			add x3, x4, GltfNode.sx
			bl m3d.mat4_from_trs
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// node_world_matrix(x0=GltfAsset*, x1=node_idx, x2=out_mat4*) -> x0=1 ok / 0 fail
	node_world_matrix:
		frame save x30, x19..x22, locals(par_m: u8[64], tmp_m: u8[64]) align 16
			cbz x0, .fail
			cbz x2, .fail
			mov x19, x0
			mov x20, x1
			mov x21, x2

			bl node_local_matrix
			cbz x0, .fail

			mov w22, 0
		.up_lp:
			movi x9, GltfAsset.nodes
			add x9, x19, x9
			add x9, x9, x20, lsl 7
			ldr w10, [x9, GltfNode.parent]
			cmp w10, -1
			b.eq .ok
			add w22, w22, 1
			cmp w22, GLTF_MAX_NODES
			b.hs .fail
			mov w20, w10
			mov x0, x19
			mov x1, x20
			add x2, sp, frame.par_m
			bl node_local_matrix
			cbz x0, .fail
			add x0, sp, frame.tmp_m
			add x1, sp, frame.par_m
			mov x2, x21
			bl m3d.mat4_mul
			add x9, sp, frame.tmp_m
			mov x10, x21
			mov w11, 16
		.cp_lp:
			ldr w3, [x9], 4
			str w3, [x10], 4
			subs w11, w11, 1
			b.ne .cp_lp
			b .up_lp
		.ok:
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// read_component_f32(x0=ptr, w1=comp_type, w2=normalized) -> s0=f32
	read_component_f32:
		adr x3, gltf_norm_consts
		sub w1, w1, 0x1000
		cmp w1, GLTF_COMP_F32 - 0x1000
		b.ne .not_f32
		ldr s0, [x0]
		ret
	.not_f32:
		cmp w1, GLTF_COMP_U8 - 0x1000
		b.ne .is_u16
		ldrb w1, [x0]
		ucvtf s0, w1
		cbz w2, .r_done
		ldr s1, [x3, 0]                     // 1/255
		fmul s0, s0, s1
	.r_done:
		ret
	.is_u16:
		ldrh w1, [x0]
		ucvtf s0, w1
		cbz w2, .r_done
		ldr s1, [x3, 4]                     // 1/65535
		fmul s0, s0, s1
		ret

		// extract_primitive(x0=GltfAsset*, x1=prim_idx, x2=GltfVertex* verts_out, x3=max_verts,
		//                        x4=u32* idx_out, x5=max_idx, x6=u32* out_nv_ni[2]) -> x0=1 ok / 0 fail
	extract_primitive:
		frame save x30, x19..x27 align 16
			cbz x0, .fail
			cbz x2, .fail
			cbz x4, .fail
			cbz x6, .fail
			ldr w9, [x0, GltfAsset.num_prims]
			cmp x1, x9
			b.hs .fail

			mov x19, x0
			add x20, x0, GltfAsset.prims
			add x20, x20, x1, lsl 5
			mov x21, x2
			mov x22, x4
			mov x23, x6

			ldr w9, [x20, GltfPrimitive.attr_pos]
			add x10, x19, GltfAsset.accessors
			mov x11, GltfAccessor.SIZE
			madd x24, x9, x11, x10
			ldr w25, [x24, GltfAccessor.count]
			cbz x25, .fail
			cmp x25, x3
			b.hi .fail

			ldr w9, [x24, GltfAccessor.buffer_view]
			add x10, x19, GltfAsset.views
			add x10, x10, x9, lsl 4
			ldr x11, [x19, GltfAsset.bin_ptr]
			ldr w12, [x10, GltfBufferView.byte_offset]
			ldr w13, [x24, GltfAccessor.byte_offset]
			add x11, x11, x12
			add x26, x11, x13
			ldr w27, [x10, GltfBufferView.byte_stride]
			cbnz w27, .pos_s_ok
			mov w27, 12
		.pos_s_ok:

			movi w12, 0x3f800000
			mov x7, 0
		.pos_lp:
			cmp x7, x25
			b.hs .do_nrm
			mov x9, GltfVertex.SIZE
			madd x10, x7, x9, x21
			ldr w13, [x26, 0]
			ldr w14, [x26, 4]
			ldr w15, [x26, 8]
			str w13, [x10, GltfVertex.px]
			str w14, [x10, GltfVertex.py]
			str w15, [x10, GltfVertex.pz]
			str wzr, [x10, GltfVertex.nx]
			str w12, [x10, GltfVertex.ny]
			str wzr, [x10, GltfVertex.nz]
			str wzr, [x10, GltfVertex.u]
			str wzr, [x10, GltfVertex.v]
			str w12, [x10, GltfVertex.cr]
			str w12, [x10, GltfVertex.cg]
			str w12, [x10, GltfVertex.cb]
			str w12, [x10, GltfVertex.ca]
			add x26, x26, x27
			add x7, x7, 1
			b .pos_lp

		.do_nrm:
			ldr w9, [x20, GltfPrimitive.attr_nrm]
			cmp w9, -1
			b.eq .do_uv0
			add x10, x19, GltfAsset.accessors
			mov x11, GltfAccessor.SIZE
			madd x24, x9, x11, x10
			ldr w9, [x24, GltfAccessor.buffer_view]
			add x10, x19, GltfAsset.views
			add x10, x10, x9, lsl 4
			ldr x11, [x19, GltfAsset.bin_ptr]
			ldr w12, [x10, GltfBufferView.byte_offset]
			ldr w13, [x24, GltfAccessor.byte_offset]
			add x11, x11, x12
			add x26, x11, x13
			ldr w27, [x10, GltfBufferView.byte_stride]
			cbnz w27, .nrm_s_ok
			mov w27, 12
		.nrm_s_ok:
			mov x7, 0
		.nrm_lp:
			cmp x7, x25
			b.hs .do_uv0
			mov x9, GltfVertex.SIZE
			madd x10, x7, x9, x21
			ldr w13, [x26, 0]
			ldr w14, [x26, 4]
			ldr w15, [x26, 8]
			str w13, [x10, GltfVertex.nx]
			str w14, [x10, GltfVertex.ny]
			str w15, [x10, GltfVertex.nz]
			add x26, x26, x27
			add x7, x7, 1
			b .nrm_lp

		.do_uv0:
			ldr w9, [x20, GltfPrimitive.attr_uv0]
			cmp w9, -1
			b.eq .do_col0
			add x10, x19, GltfAsset.accessors
			mov x11, GltfAccessor.SIZE
			madd x24, x9, x11, x10
			ldr w9, [x24, GltfAccessor.buffer_view]
			add x10, x19, GltfAsset.views
			add x10, x10, x9, lsl 4
			ldr x11, [x19, GltfAsset.bin_ptr]
			ldr w12, [x10, GltfBufferView.byte_offset]
			ldr w13, [x24, GltfAccessor.byte_offset]
			add x11, x11, x12
			add x26, x11, x13
			ldr w14, [x24, GltfAccessor.comp_type]
			sub w9, w14, 0x1000
			mov x15, 4
			cmp w9, GLTF_COMP_F32 - 0x1000
			b.eq .uv_cs
			mov x15, 1
			cmp w9, GLTF_COMP_U8 - 0x1000
			b.eq .uv_cs
			mov x15, 2
		.uv_cs:
			ldr w27, [x10, GltfBufferView.byte_stride]
			cbnz w27, .uv_s_ok
			lsl x27, x15, 1
		.uv_s_ok:
			mov x7, 0
		.uv_lp:
			cmp x7, x25
			b.hs .do_col0
			mov x9, GltfVertex.SIZE
			madd x10, x7, x9, x21
			mov x0, x26
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.u]
			add x0, x26, x15
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.v]
			add x26, x26, x27
			add x7, x7, 1
			b .uv_lp

		.do_col0:
			ldr w9, [x20, GltfPrimitive.attr_col0]
			cmp w9, -1
			b.eq .do_indices
			add x10, x19, GltfAsset.accessors
			mov x11, GltfAccessor.SIZE
			madd x24, x9, x11, x10
			ldr w9, [x24, GltfAccessor.buffer_view]
			add x10, x19, GltfAsset.views
			add x10, x10, x9, lsl 4
			ldr x11, [x19, GltfAsset.bin_ptr]
			ldr w12, [x10, GltfBufferView.byte_offset]
			ldr w13, [x24, GltfAccessor.byte_offset]
			add x11, x11, x12
			add x26, x11, x13
			ldr w14, [x24, GltfAccessor.comp_type]
			sub w9, w14, 0x1000
			mov x15, 4
			cmp w9, GLTF_COMP_F32 - 0x1000
			b.eq .c_cs
			mov x15, 1
			cmp w9, GLTF_COMP_U8 - 0x1000
			b.eq .c_cs
			mov x15, 2
		.c_cs:
			ldr w13, [x24, GltfAccessor.elem_comps]
			ldr w27, [x10, GltfBufferView.byte_stride]
			cbnz w27, .c_s_ok
			mul x27, x15, x13
		.c_s_ok:
			mov x7, 0
		.c_lp:
			cmp x7, x25
			b.hs .do_indices
			mov x9, GltfVertex.SIZE
			madd x10, x7, x9, x21
			mov x0, x26
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.cr]
			add x0, x26, x15
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.cg]
			add x0, x26, x15, lsl 1
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.cb]
			cmp w13, 4
			b.ne .c_nx
			add x0, x26, x15, lsl 1
			add x0, x0, x15
			mov w1, w14
			ldr w2, [x24, GltfAccessor.normalized]
			bl read_component_f32
			str s0, [x10, GltfVertex.ca]
		.c_nx:
			add x26, x26, x27
			add x7, x7, 1
			b .c_lp

		.do_indices:
			ldr w9, [x20, GltfPrimitive.indices]
			cmp w9, -1
			b.eq .seq_idx
			add x10, x19, GltfAsset.accessors
			mov x11, GltfAccessor.SIZE
			madd x24, x9, x11, x10
			ldr w7, [x24, GltfAccessor.count]
			cmp x7, x5
			b.hi .fail
			ldr w9, [x24, GltfAccessor.buffer_view]
			add x10, x19, GltfAsset.views
			add x10, x10, x9, lsl 4
			ldr x11, [x19, GltfAsset.bin_ptr]
			ldr w12, [x10, GltfBufferView.byte_offset]
			ldr w13, [x24, GltfAccessor.byte_offset]
			add x11, x11, x12
			add x26, x11, x13
			ldr w14, [x24, GltfAccessor.comp_type]
			sub w14, w14, 0x1000
			mov x9, 0
		.idx_lp:
			cmp x9, x7
			b.hs .write_counts
			cmp w14, GLTF_COMP_U8 - 0x1000
			b.ne .idx_u16
			ldrb w10, [x26], 1
			cmp w10, 0xff
			b.eq .fail
			b .idx_chk
		.idx_u16:
			cmp w14, GLTF_COMP_U16 - 0x1000
			b.ne .idx_u32
			ldrh w10, [x26], 2
			mov w11, 0xffff
			cmp w10, w11
			b.eq .fail
			b .idx_chk
		.idx_u32:
			ldr w10, [x26], 4
			cmp w10, -1
			b.eq .fail
		.idx_chk:
			cmp x10, x25
			b.hs .fail
			str w10, [x22, x9, lsl 2]
			add x9, x9, 1
			b .idx_lp

		.seq_idx:
			mov w9, 3
			udiv w10, w25, w9
			msub w10, w10, w9, w25
			cbnz w10, .fail
			cmp x25, x5
			b.hi .fail
			mov x7, x25
			mov x9, 0
		.seq_lp:
			cmp x9, x7
			b.hs .write_counts
			str w9, [x22, x9, lsl 2]
			add x9, x9, 1
			b .seq_lp

		.write_counts:
			str w25, [x23, 0]
			str w7, [x23, 4]
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

		// bake_adreno_vertices(x0=GltfVertex*, x1=count, x2=MaterialPbr* (or NULL), x3=Mat4* model (or NULL),
		//                        x4=f32* cam_pos3, x5=f32* light_dir3, x6=AdrenoVertex* out) -> x0=1 ok / 0 fail
		// Delegates 3x3 normal matrix, point/vector transforms to std/math/math3d.asm and GGX shading to std/scene/material.asm.
	bake_adreno_vertices:
		frame save x30, x19..x27, locals(def_mat: u8[64], nmat: u8[36], wnrm: u8[12], vdir: u8[12], ldir: u8[12], cpos: u8[12]) align 16
			cbz x0, .fail
			cbz x4, .fail
			cbz x5, .fail
			cbz x6, .fail
			mov x19, x0
			mov x20, x1
			mov x21, x2
			mov x22, x3
			mov x23, x6

			ldr w9, [x4, 0]
			ldr w10, [x4, 4]
			ldr w11, [x4, 8]
			str w9,  [sp, frame.cpos + 0]
			str w10, [sp, frame.cpos + 4]
			str w11, [sp, frame.cpos + 8]
			ldr w9, [x5, 0]
			ldr w10, [x5, 4]
			ldr w11, [x5, 8]
			str w9,  [sp, frame.ldir + 0]
			str w10, [sp, frame.ldir + 4]
			str w11, [sp, frame.ldir + 8]

			cbnz x21, .mat_ok
			add x21, sp, frame.def_mat
			mov x0, x21
			bl mat.init_gltf_default
		.mat_ok:
			cbz x22, .v_start
			add x0, sp, frame.nmat
			mov x1, x22
			bl m3d.mat3_normal_from_mat4

		.v_start:
			mov x24, 0
		.v_lp:
			cmp x24, x20
			b.hs .ok
			mov x9, GltfVertex.SIZE
			madd x25, x24, x9, x19
			add x26, x23, x24, lsl 5

			// World position -> vout.px..pz, pw = 1.0f
			cbz x22, .pos_id
			mov x0, x26
			mov x1, x22
			mov x2, x25
			bl m3d.mat4_transform_point3
			b .pos_w
		.pos_id:
			ldr w9,  [x25, GltfVertex.px]
			ldr w10, [x25, GltfVertex.py]
			ldr w11, [x25, GltfVertex.pz]
			str w9,  [x26, AdrenoVertex.px]
			str w10, [x26, AdrenoVertex.py]
			str w11, [x26, AdrenoVertex.pz]
		.pos_w:
			movi w9, 0x3f800000
			str w9, [x26, AdrenoVertex.pw]

			// V = cam_pos - world_pos -> [sp, frame.vdir]
			ldr s0, [x26, AdrenoVertex.px]
			ldr s1, [x26, AdrenoVertex.py]
			ldr s2, [x26, AdrenoVertex.pz]
			ldr s3, [sp, frame.cpos + 0]
			ldr s4, [sp, frame.cpos + 4]
			ldr s5, [sp, frame.cpos + 8]
			fsub s3, s3, s0
			fsub s4, s4, s1
			fsub s5, s5, s2
			str s3, [sp, frame.vdir + 0]
			str s4, [sp, frame.vdir + 4]
			str s5, [sp, frame.vdir + 8]

			// World normal -> [sp, frame.wnrm]
			cbz x22, .nrm_id
			add x0, sp, frame.wnrm
			add x1, sp, frame.nmat
			add x2, x25, GltfVertex.nx
			bl m3d.mat3_transform_vec3
			b .shade
		.nrm_id:
			ldr w9,  [x25, GltfVertex.nx]
			ldr w10, [x25, GltfVertex.ny]
			ldr w11, [x25, GltfVertex.nz]
			str w9,  [sp, frame.wnrm + 0]
			str w10, [sp, frame.wnrm + 4]
			str w11, [sp, frame.wnrm + 8]

		.shade:
			mov x0, x21
			add x1, sp, frame.wnrm
			add x2, sp, frame.vdir
			add x3, sp, frame.ldir
			add x4, x25, GltfVertex.cr
			add x5, x26, AdrenoVertex.cr
			bl mat.shade_lit

			add x24, x24, 1
			b .v_lp

		.ok:
			mov x0, 1
			b .done
		.fail:
			mov x0, 0
		.done:
		end
		ret

	end

elseif_arch x86_64
	if_abi win64_x64
		contract parse_tex_index
			inputs    rcx, rdx
			outputs   rax, rdx
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 832
			stack_net 0
		end

		contract parse_buffer_views
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 896
			stack_net 0
		end

		contract parse_accessors
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 896
			stack_net 0
		end

		contract parse_pbr_block
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 960
			stack_net 0
		end

		contract parse_materials
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1088
			stack_net 0
		end

		contract parse_prim_attrs
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 896
			stack_net 0
		end

		contract parse_meshes
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1056
			stack_net 0
		end

		contract parse_nodes
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 960
			stack_net 0
		end

		contract validate
			inputs    rcx
			outputs   rax
			clobbers  abi.volatile_gp, flags
			stack_max 432
			stack_net 0
		end

		contract parse_json
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1280
			stack_net 0
		end

		contract parse_glb
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1344
			stack_net 0
		end

		contract node_local_matrix
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 832
			stack_net 0
		end

		contract node_world_matrix
			inputs    rcx, rdx, r8
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1088
			stack_net 0
		end

		contract read_component_f32
			inputs    rcx, rdx, r8
			outputs   xmm0
			clobbers  abi.volatile_gp, flags
			stack_max 432
			stack_net 0
		end

		contract extract_primitive
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  abi.volatile_gp, xmm0, flags
			stack_max 640
			stack_net 0
		end

		contract bake_adreno_vertices
			inputs    rcx, rdx, r8, r9
			outputs   rax
			clobbers  abi.volatile_gp, xmm0..xmm5, flags
			stack_max 1344
			stack_net 0
		end

		contract _gl_prs_skip_ws
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 64
			stack_net 0
		end

		contract _gl_mat_init_gltf_default
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, flags
			stack_max 80
			stack_net 0
		end

		contract _gl_mat_validate
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm2, flags
			stack_max 112
			stack_net 0
		end

		contract _gl_mat_shade_lit
			inputs    rdi, rsi, rdx, rcx, r8, r9
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 320
			stack_net 0
		end

		contract _gl_m3d_mat4_from_trs
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 272
			stack_net 0
		end

		contract _gl_m3d_mat4_mul
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 272
			stack_net 0
		end

		contract _gl_m3d_mat3_normal_from_mat4
			inputs    rdi, rsi
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 304
			stack_net 0
		end

		contract _gl_m3d_mat4_transform_point3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 272
			stack_net 0
		end

		contract _gl_m3d_mat3_transform_vec3
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 272
			stack_net 0
		end

		contract _gl_json_array_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 128
			stack_net 0
		end

		contract _gl_json_array_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 128
			stack_net 0
		end

		contract _gl_json_object_begin
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 128
			stack_net 0
		end

		contract _gl_json_object_key
			inputs    rdi, rsi
			outputs   rax, rdx, rcx, r8
			clobbers  r9..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end

		contract _gl_json_object_step
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 128
			stack_net 0
		end

		contract _gl_json_read_bool
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 160
			stack_net 0
		end

		contract _gl_json_read_f32
			inputs    rdi, rsi
			outputs   rax, xmm0
			clobbers  rcx, rdx, r8..r11, xmm1..xmm5, flags
			stack_max 320
			stack_net 0
		end

		contract _gl_json_read_f32_array
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax, rdx
			clobbers  rcx, r8..r11, xmm0..xmm5, flags
			stack_max 416
			stack_net 0
		end

		contract _gl_json_read_u32
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, r8..r11, flags
			stack_max 160
			stack_net 0
		end

		contract _gl_json_scan_string
			inputs    rdi, rsi
			outputs   rax, rdx, rcx
			clobbers  r8..r11, xmm0..xmm5, flags
			stack_max 192
			stack_net 0
		end

		contract _gl_json_skip_value
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, r8..r11, xmm0..xmm5, flags
			stack_max 320
			stack_net 0
		end

		contract _gl_json_string_equals_cstr
			inputs    rdi, rsi, rdx, rcx
			outputs   rax
			clobbers  rcx, rdx, r8..r11, flags
			stack_max 256
			stack_net 0
		end

		// ============================================================================
		// Machine-Checkable Contracts (x86-64 SysV AMD64)
		// ============================================================================

		contract _gl_parse_tex_index
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 640
			stack_net 0
		end

		contract _gl_parse_buffer_views
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 704
			stack_net 0
		end

		contract _gl_parse_accessors
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 704
			stack_net 0
		end

		contract _gl_parse_pbr_block
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 768
			stack_net 0
		end

		contract _gl_parse_materials
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 896
			stack_net 0
		end

		contract _gl_parse_prim_attrs
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 704
			stack_net 0
		end

		contract _gl_parse_meshes
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 864
			stack_net 0
		end

		contract _gl_parse_nodes
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 768
			stack_net 0
		end

		contract _gl_validate
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r11, flags
			stack_max 320
			stack_net 0
		end

		contract _gl_parse_json
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 1024
			stack_net 0
		end

		contract _gl_parse_glb
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 1088
			stack_net 0
		end

		contract _gl_node_local_matrix
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_max 352
			stack_net 0
		end

		contract _gl_node_world_matrix
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_max 576
			stack_net 0
		end

		contract _gl_read_component_f32
			inputs    rdi, rsi, rdx
			outputs   xmm0
			clobbers  rax, flags
			stack_max 320
			stack_net 0
		end

		contract _gl_extract_primitive
			inputs    rdi, rsi, rdx, rcx, r8, r9, r10
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
			stack_max 512
			stack_net 0
		end

		contract _gl_bake_adreno_vertices
			inputs    rdi, rsi, rdx, rcx, r8, r9, r10
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_max 768
			stack_net 0
		end

	else
		// ============================================================================
		// Machine-Checkable Contracts (x86-64 SysV AMD64)
		// ============================================================================

		contract parse_tex_index
			inputs    rdi, rsi
			outputs   rax, rdx
			clobbers  rcx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 320
			stack_net 0
		end

		contract parse_buffer_views
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 384
			stack_net 0
		end

		contract parse_accessors
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 384
			stack_net 0
		end

		contract parse_pbr_block
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 448
			stack_net 0
		end

		contract parse_materials
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 576
			stack_net 0
		end

		contract parse_prim_attrs
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 384
			stack_net 0
		end

		contract parse_meshes
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 544
			stack_net 0
		end

		contract parse_nodes
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 448
			stack_net 0
		end

		contract validate
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, r8..r11, flags
			stack_max 0
			stack_net 0
		end

		contract parse_json
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 704
			stack_net 0
		end

		contract parse_glb
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm5, flags
			stack_max 768
			stack_net 0
		end

		contract node_local_matrix
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm15, flags
			stack_max 32
			stack_net 0
		end

		contract node_world_matrix
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, xmm0..xmm15, flags
			stack_max 256
			stack_net 0
		end

		contract read_component_f32
			inputs    rdi, rsi, rdx
			outputs   xmm0
			clobbers  rax, flags
			stack_max 0
			stack_net 0
		end

		contract extract_primitive
			inputs    rdi, rsi, rdx, rcx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0, flags
			stack_max 192
			stack_net 0
		end

		contract bake_adreno_vertices
			inputs    rdi, rsi, rdx, rcx, r8, r9
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_max 448
			stack_net 0
		end

	end

	// ============================================================================
	// Implementation (Freestanding x86-64 SysV AMD64, SSE2)
	// ============================================================================

	region text, requires=sse2, align=16
	if_abi win64_x64
		align 16
		_gl_prs_skip_ws:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call prs.skip_ws
			add rsp, 40
			ret
			align 16
		_gl_mat_init_gltf_default:
			mov rcx, rdi
			sub rsp, 40
			call mat.init_gltf_default
			add rsp, 40
			ret
			align 16
		_gl_mat_validate:
			mov rcx, rdi
			sub rsp, 40
			call mat.validate
			add rsp, 40
			ret
			align 16
		_gl_mat_shade_lit:
			sub rsp, 56
			mov [rsp + 32], r8
			mov [rsp + 40], r9
			mov r9, rcx
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			call mat.shade_lit
			add rsp, 56
			ret
			align 16
		_gl_m3d_mat4_from_trs:
			mov r9, rcx
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call m3d.mat4_from_trs
			add rsp, 40
			ret
			align 16
		_gl_m3d_mat4_mul:
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call m3d.mat4_mul
			add rsp, 40
			ret
			align 16
		_gl_m3d_mat3_normal_from_mat4:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call m3d.mat3_normal_from_mat4
			add rsp, 40
			ret
			align 16
		_gl_m3d_mat4_transform_point3:
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call m3d.mat4_transform_point3
			add rsp, 40
			ret
			align 16
		_gl_m3d_mat3_transform_vec3:
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call m3d.mat3_transform_vec3
			add rsp, 40
			ret
			align 16
		_gl_json_array_begin:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.array_begin
			add rsp, 40
			ret
			align 16
		_gl_json_array_step:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.array_step
			add rsp, 40
			ret
			align 16
		_gl_json_object_begin:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.object_begin
			add rsp, 40
			ret
			align 16
		_gl_json_object_key:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.object_key
			add rsp, 40
			ret
			align 16
		_gl_json_object_step:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.object_step
			add rsp, 40
			ret
			align 16
		_gl_json_read_bool:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.read_bool
			add rsp, 40
			ret
			align 16
		_gl_json_read_f32:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.read_f32
			add rsp, 40
			ret
			align 16
		_gl_json_read_f32_array:
			sub rsp, 56
			mov [rsp + 32], r8
			mov r9, rcx
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			call json.read_f32_array
			add rsp, 56
			ret
			align 16
		_gl_json_read_u32:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.read_u32
			add rsp, 40
			ret
			align 16
		_gl_json_scan_string:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.scan_string
			add rsp, 40
			ret
			align 16
		_gl_json_skip_value:
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.skip_value
			add rsp, 40
			ret
			align 16
		_gl_json_string_equals_cstr:
			mov r9, rcx
			mov r8, rdx
			mov rcx, rdi
			mov rdx, rsi
			sub rsp, 40
			call json.string_equals_cstr
			add rsp, 40
			ret
	end

	align 8
	gltf_norm_consts:
		f32 0.00392156862745098 // [0] 1.0 / 255.0
		f32 1.52590218966964e-5 // [4] 1.0 / 65535.0

		// glTF JSON keys
	js_bufferViews:     byte "bufferViews", 0
	js_accessors:       byte "accessors", 0
	js_materials:       byte "materials", 0
	js_meshes:          byte "meshes", 0
	js_nodes:           byte "nodes", 0
	js_buffer:          byte "buffer", 0
	js_byteOffset:      byte "byteOffset", 0
	js_byteLength:      byte "byteLength", 0
	js_byteStride:      byte "byteStride", 0
	js_bufferView:      byte "bufferView", 0
	js_componentType:   byte "componentType", 0
	js_count:           byte "count", 0
	js_type:            byte "type", 0
	js_normalized:      byte "normalized", 0
	js_sparse:          byte "sparse", 0
	js_SCALAR:          byte "SCALAR", 0
	js_VEC2:            byte "VEC2", 0
	js_VEC3:            byte "VEC3", 0
	js_VEC4:            byte "VEC4", 0
	js_MAT4:            byte "MAT4", 0
	js_pbrMR:           byte "pbrMetallicRoughness", 0
	js_baseColorFactor: byte "baseColorFactor", 0
	js_metallicFactor:  byte "metallicFactor", 0
	js_roughnessFactor: byte "roughnessFactor", 0
	js_baseColorTex:    byte "baseColorTexture", 0
	js_mrTex:           byte "metallicRoughnessTexture", 0
	js_normalTex:       byte "normalTexture", 0
	js_emissiveFactor:  byte "emissiveFactor", 0
	js_alphaMode:       byte "alphaMode", 0
	js_alphaCutoff:     byte "alphaCutoff", 0
	js_doubleSided:     byte "doubleSided", 0
	js_extensions:      byte "extensions", 0
	js_unlit_ext:       byte "KHR_materials_unlit", 0
	js_OPAQUE:          byte "OPAQUE", 0
	js_MASK:            byte "MASK", 0
	js_BLEND:           byte "BLEND", 0
	js_index:           byte "index", 0
	js_primitives:      byte "primitives", 0
	js_attributes:      byte "attributes", 0
	js_POSITION:        byte "POSITION", 0
	js_NORMAL:          byte "NORMAL", 0
	js_TEXCOORD_0:      byte "TEXCOORD_0", 0
	js_COLOR_0:         byte "COLOR_0", 0
	js_indices:         byte "indices", 0
	js_material:        byte "material", 0
	js_mode:            byte "mode", 0
	js_mesh:            byte "mesh", 0
	js_children:        byte "children", 0
	js_translation:     byte "translation", 0
	js_rotation:        byte "rotation", 0
	js_scale:           byte "scale", 0
	js_matrix:          byte "matrix", 0

	align 16
	// parse_tex_index(rdi=cur, rsi=end) -> rax=next (0=fail), rdx=tex_idx
	// Parses glTF textureInfo object `{"index": N, ...}` strictly via std/json.asm.
	if_abi win64_x64
		align 16
		parse_tex_index:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			call _gl_parse_tex_index
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_tex_index:
		else
		parse_tex_index:
	end
	frame save rbx, r12, r13, align 16
		mov r12, rsi
		mov r13d, GLTF_NONE
		if_abi win64_x64
			call _gl_json_object_begin
		else
			call json.object_begin
		end
		test rax, rax
		jz .fail
		test rdx, rdx
		jnz .fail                       // empty {} missing required "index"
		mov rbx, rax
		.lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_index]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail
			mov rbx, rax
			mov r13d, edx
			jmp .step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .lp
			cmp r13d, -1
			je .fail
			mov rax, rbx
			mov edx, r13d
			jmp .done
		.fail:
			xor eax, eax
			xor edx, edx
		.done:
	end
		ret

	align 16
	// parse_buffer_views(rdi=cur, rsi=end, rdx=GltfAsset*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_buffer_views:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_buffer_views
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_buffer_views:
		else
		parse_buffer_views:
	end
	frame save rbx, rbp, r12, r13, r14, locals(ks: u64, ke: u64, kesc: u64, vp: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_array_begin
		else
			call json.array_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.arr_lp:
			mov r14d, dword [r13 + GltfAsset.num_views]
			cmp r14d, GLTF_MAX_VIEWS
			jae .fail
			mov rax, r14
			shl rax, 4
			lea rcx, [r13 + rax + GltfAsset.views]
			mov qword [rsp + frame.vp], rcx
			mov qword [rcx + 0], 0
			mov qword [rcx + 8], 0

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_done
		.obj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov qword [rsp + frame.ks], rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov ebp, GltfBufferView.buffer
			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_buffer]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfBufferView.byte_offset
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_byteOffset]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfBufferView.byte_length
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_byteLength]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfBufferView.byte_stride
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_byteStride]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
		.u32_f:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			mov rcx, qword [rsp + frame.vp]
			mov dword [rcx + rbp], edx
			mov rbx, rax
			jmp .obj_step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.obj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_lp
		.obj_done:
			add r14d, 1
			mov dword [r13 + GltfAsset.num_views], r14d
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .arr_lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_accessors(rdi=cur, rsi=end, rdx=GltfAsset*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_accessors:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_accessors
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_accessors:
		else
		parse_accessors:
	end
	frame save rbx, rbp, r12, r13, r14, locals(ks: u64, ke: u64, kesc: u64, ap: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_array_begin
		else
			call json.array_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.arr_lp:
			mov r14d, dword [r13 + GltfAsset.num_accessors]
			cmp r14d, GLTF_MAX_ACCESSORS
			jae .fail
			imul rax, r14, GltfAccessor.SIZE
			lea rcx, [r13 + rax + GltfAsset.accessors]
			mov qword [rsp + frame.ap], rcx
			mov dword [rcx + GltfAccessor.buffer_view], GLTF_NONE
			mov dword [rcx + GltfAccessor.byte_offset], 0
			mov dword [rcx + GltfAccessor.comp_type], 0
			mov dword [rcx + GltfAccessor.count], 0
			mov dword [rcx + GltfAccessor.elem_comps], 0
			mov dword [rcx + GltfAccessor.normalized], 0

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_done
		.obj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov qword [rsp + frame.ks], rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			// Reject unsupported sparse accessors explicitly
			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_sparse]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .fail

			mov ebp, GltfAccessor.buffer_view
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_bufferView]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfAccessor.byte_offset
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_byteOffset]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfAccessor.comp_type
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_componentType]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfAccessor.count
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_count]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_type]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_norm

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_scan_string
			else
				call json.scan_string
			end
			test rax, rax
			jz .fail
			lea r8, [rbx + 1]
			mov qword [rsp + frame.ks], r8
			mov qword [rsp + frame.ke], rdx
			shr ecx, 1
			and ecx, 1
			mov qword [rsp + frame.kesc], rcx
			mov rbx, rax

			mov ebp, GLTF_TYPE_SCALAR
			mov rdi, r8
			mov rsi, rdx
			mov rdx, rcx
			lea rcx, [rel js_SCALAR]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_type

			mov ebp, GLTF_TYPE_VEC2
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_VEC2]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_type

			mov ebp, GLTF_TYPE_VEC3
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_VEC3]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_type

			mov ebp, GLTF_TYPE_VEC4
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_VEC4]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_type

			mov ebp, GLTF_TYPE_MAT4
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_MAT4]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .fail
		.set_type:
			mov rcx, qword [rsp + frame.ap]
			mov dword [rcx + GltfAccessor.elem_comps], ebp
			jmp .obj_step

		.chk_norm:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_normalized]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_bool
			else
				call json.read_bool
			end
			test rax, rax
			jz .fail
			mov rcx, qword [rsp + frame.ap]
			mov dword [rcx + GltfAccessor.normalized], edx
			mov rbx, rax
			jmp .obj_step

		.u32_f:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail
			mov rcx, qword [rsp + frame.ap]
			mov dword [rcx + rbp], edx
			mov rbx, rax
			jmp .obj_step

		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.obj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_lp
		.obj_done:
			add r14d, 1
			mov dword [r13 + GltfAsset.num_accessors], r14d
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .arr_lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_pbr_block(rdi=cur, rsi=end, rdx=MaterialPbr*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_pbr_block:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_pbr_block
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_pbr_block:
		else
		parse_pbr_block:
	end
	frame save rbx, rbp, r12, r13, r14, locals(ke: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_object_begin
		else
			call json.object_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov r14, rdx
			mov qword [rsp + frame.ke], rcx
			mov rbp, r8

			mov rdi, r14
			mov rsi, rcx
			mov rdx, rbp
			lea rcx, [rel js_baseColorFactor]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_met
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r13 + mat.MaterialPbr.base_r]
			mov ecx, 4
			mov r8d, 4
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .step
		.chk_met:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, rbp
			lea rcx, [rel js_metallicFactor]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_rgh
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_f32
			else
				call json.read_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + mat.MaterialPbr.metallic], xmm0
			mov rbx, rax
			jmp .step
		.chk_rgh:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, rbp
			lea rcx, [rel js_roughnessFactor]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_btex
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_f32
			else
				call json.read_f32
			end
			test rax, rax
			jz .fail
			movss dword [r13 + mat.MaterialPbr.roughness], xmm0
			mov rbx, rax
			jmp .step
		.chk_btex:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, rbp
			lea rcx, [rel js_baseColorTex]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_mrtex
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_parse_tex_index
			else
				call parse_tex_index
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov dword [r13 + mat.MaterialPbr.base_color_tex], edx
			or dword [r13 + mat.MaterialPbr.flags], mat.MAT_FLAG_HAS_BASE_TEX
			jmp .step
		.chk_mrtex:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, rbp
			lea rcx, [rel js_mrTex]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_parse_tex_index
			else
				call parse_tex_index
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov dword [r13 + mat.MaterialPbr.mr_tex], edx
			or dword [r13 + mat.MaterialPbr.flags], mat.MAT_FLAG_HAS_MR_TEX
			jmp .step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_materials(rdi=cur, rsi=end, rdx=GltfAsset*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_materials:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_materials
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_materials:
		else
		parse_materials:
	end
	frame save rbx, rbp, r12, r13, r14, locals(ks: u64, ke: u64, kesc: u64, mat_idx: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_array_begin
		else
			call json.array_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.arr_lp:
			mov eax, dword [r13 + GltfAsset.num_materials]
			cmp eax, GLTF_MAX_MATERIALS
			jae .fail
			mov qword [rsp + frame.mat_idx], rax
			shl rax, 6
			lea r14, [r13 + rax + GltfAsset.materials]
			mov rdi, r14
			if_abi win64_x64
				call _gl_mat_init_gltf_default
			else
				call mat.init_gltf_default
			end

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_done
		.obj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov qword [rsp + frame.ks], rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_pbrMR]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_em
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r14
			if_abi win64_x64
				call _gl_parse_pbr_block
			else
				call parse_pbr_block
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .obj_step
		.chk_em:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_emissiveFactor]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_nrm
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r14 + mat.MaterialPbr.emissive_r]
			mov ecx, 3
			mov r8d, 3
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .obj_step
		.chk_nrm:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_normalTex]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_am
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_parse_tex_index
			else
				call parse_tex_index
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov dword [r14 + mat.MaterialPbr.normal_tex], edx
			or dword [r14 + mat.MaterialPbr.flags], mat.MAT_FLAG_HAS_NORMAL_TEX
			jmp .obj_step
		.chk_am:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_alphaMode]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_ac
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_scan_string
			else
				call json.scan_string
			end
			test rax, rax
			jz .fail
			lea r8, [rbx + 1]
			mov qword [rsp + frame.ks], r8
			mov qword [rsp + frame.ke], rdx
			shr ecx, 1
			and ecx, 1
			mov qword [rsp + frame.kesc], rcx
			mov rbx, rax

			mov ebp, mat.MAT_ALPHA_OPAQUE
			mov rdi, r8
			mov rsi, rdx
			mov rdx, rcx
			lea rcx, [rel js_OPAQUE]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_am

			mov ebp, mat.MAT_ALPHA_MASK
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_MASK]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .set_am

			mov ebp, mat.MAT_ALPHA_BLEND
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_BLEND]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .fail
		.set_am:
			mov eax, dword [r14 + mat.MaterialPbr.flags]
			and eax, (0xffffffff ^ mat.MAT_FLAG_ALPHA_MASK)
			shl ebp, mat.MAT_FLAG_ALPHA_SHIFT
			or eax, ebp
			mov dword [r14 + mat.MaterialPbr.flags], eax
			jmp .obj_step
		.chk_ac:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_alphaCutoff]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_ds
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_f32
			else
				call json.read_f32
			end
			test rax, rax
			jz .fail
			movss dword [r14 + mat.MaterialPbr.alpha_cutoff], xmm0
			mov rbx, rax
			jmp .obj_step
		.chk_ds:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_doubleSided]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_ext
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_bool
			else
				call json.read_bool
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jz .obj_step
			or dword [r14 + mat.MaterialPbr.flags], mat.MAT_FLAG_DOUBLE_SIDED
			jmp .obj_step
		.chk_ext:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_extensions]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_step
		.ext_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_unlit_ext]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .ext_skip
			or dword [r14 + mat.MaterialPbr.flags], mat.MAT_FLAG_UNLIT
		.ext_skip:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .ext_lp
			jmp .obj_step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.obj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_lp
		.obj_done:
			mov rdi, r14
			if_abi win64_x64
				call _gl_mat_validate
			else
				call mat.validate
			end
			test rax, rax
			jz .fail
			mov eax, dword [rsp + frame.mat_idx]
			add eax, 1
			mov dword [r13 + GltfAsset.num_materials], eax
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .arr_lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_prim_attrs(rdi=cur, rsi=end, rdx=GltfPrimitive*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_prim_attrs:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_prim_attrs
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_prim_attrs:
		else
		parse_prim_attrs:
	end
	frame save rbx, rbp, r12, r13, r14, locals(kesc: u64, ke: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_object_begin
		else
			call json.object_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov r14, rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov ebp, GltfPrimitive.attr_pos
			mov rdi, r14
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_POSITION]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfPrimitive.attr_nrm
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_NORMAL]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfPrimitive.attr_uv0
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_TEXCOORD_0]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .u32_f

			mov ebp, GltfPrimitive.attr_col0
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_COLOR_0]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
		.u32_f:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail
			mov dword [r13 + rbp], edx
			mov rbx, rax
			jmp .step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_meshes(rdi=cur, rsi=end, rdx=GltfAsset*) -> rax=next (0=fail)
	if_abi win64_x64
		align 16
		parse_meshes:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_meshes
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_meshes:
		else
		parse_meshes:
	end
	frame save rbx, rbp, r12, r13, r14, locals(mesh_idx: u64, prim_idx: u64, ks: u64, ke: u64, kesc: u64, mesh_ptr: u64), align 16
		mov r12, rsi
		mov r13, rdx
		if_abi win64_x64
			call _gl_json_array_begin
		else
			call json.array_begin
		end
		test rax, rax
		jz .fail
		mov rbx, rax
		test rdx, rdx
		jnz .ok
		.mesh_lp:
			mov eax, dword [r13 + GltfAsset.num_meshes]
			cmp eax, GLTF_MAX_MESHES
			jae .fail
			mov qword [rsp + frame.mesh_idx], rax
			lea rdx, [r13 + rax * 8 + GltfAsset.meshes]
			mov qword [rsp + frame.mesh_ptr], rdx
			mov ecx, dword [r13 + GltfAsset.num_prims]
			mov dword [rdx + GltfMesh.first_prim], ecx
			mov dword [rdx + GltfMesh.prim_count], 0

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .mobj_done
		.mobj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_primitives]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .mskip_v

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_begin
			else
				call json.array_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .mobj_step
		.prim_lp:
			mov eax, dword [r13 + GltfAsset.num_prims]
			cmp eax, GLTF_MAX_PRIMS
			jae .fail
			mov qword [rsp + frame.prim_idx], rax
			shl rax, 5
			lea r14, [r13 + rax + GltfAsset.prims]
			mov dword [r14 + GltfPrimitive.attr_pos], GLTF_NONE
			mov dword [r14 + GltfPrimitive.attr_nrm], GLTF_NONE
			mov dword [r14 + GltfPrimitive.attr_uv0], GLTF_NONE
			mov dword [r14 + GltfPrimitive.attr_col0], GLTF_NONE
			mov dword [r14 + GltfPrimitive.indices], GLTF_NONE
			mov dword [r14 + GltfPrimitive.material], GLTF_NONE
			mov dword [r14 + GltfPrimitive.mode], GLTF_MODE_TRIANGLES
			mov eax, dword [rsp + frame.mesh_idx]
			mov dword [r14 + GltfPrimitive.mesh_idx], eax

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .pobj_done
		.pobj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov qword [rsp + frame.ks], rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_attributes]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .p_chk
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r14
			if_abi win64_x64
				call _gl_parse_prim_attrs
			else
				call parse_prim_attrs
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .pobj_step
		.p_chk:
			mov ebp, GltfPrimitive.indices
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_indices]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .p_u32

			mov ebp, GltfPrimitive.material
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_material]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jnz .p_u32

			mov ebp, GltfPrimitive.mode
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_mode]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .p_skip
		.p_u32:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail
			mov dword [r14 + rbp], edx
			mov rbx, rax
			jmp .pobj_step
		.p_skip:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.pobj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .pobj_lp
		.pobj_done:
			mov eax, dword [rsp + frame.prim_idx]
			add eax, 1
			mov dword [r13 + GltfAsset.num_prims], eax
			mov rcx, qword [rsp + frame.mesh_ptr]
			add dword [rcx + GltfMesh.prim_count], 1
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .prim_lp
			jmp .mobj_step

		.mskip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.mobj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .mobj_lp
		.mobj_done:
			mov rcx, qword [rsp + frame.mesh_ptr]
			cmp dword [rcx + GltfMesh.prim_count], 0
			je .fail                        // glTF 2.0 requires >= 1 primitive per mesh
			mov eax, dword [rsp + frame.mesh_idx]
			add eax, 1
			mov dword [r13 + GltfAsset.num_meshes], eax
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .mesh_lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// parse_nodes(rdi=cur, rsi=end, rdx=GltfAsset*) -> rax=next (0=fail)
	// Enforces mutual exclusion of `matrix` and TRS (`translation`/`rotation`/`scale`) per glTF 2.0 §5.22.
	if_abi win64_x64
		align 16
		parse_nodes:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_nodes
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_nodes:
		else
		parse_nodes:
	end
	frame save rbx, rbp, r12, r13, r14, locals(ks: u64, ke: u64, kesc: u64, node_idx: u64), align 16
		mov r12, rsi
		mov r13, rdx

		// Pre-initialize all GLTF_MAX_NODES slots (parent=-1, mesh=-1, T=0, R=(0,0,0,1), S=(1,1,1))
		lea r8, [r13 + GltfAsset.nodes]
		xor ecx, ecx
		.init_n:
			cmp ecx, GLTF_MAX_NODES
			jae .init_done
			mov rax, rcx
			shl rax, 7
			lea r9, [r8 + rax]
			mov dword [r9 + GltfNode.mesh], -1
			mov dword [r9 + GltfNode.parent], -1
			mov dword [r9 + GltfNode.has_matrix], 0
			mov dword [r9 + GltfNode.tx], 0
			mov dword [r9 + GltfNode.ty], 0
			mov dword [r9 + GltfNode.tz], 0
			mov dword [r9 + GltfNode.rx], 0
			mov dword [r9 + GltfNode.ry], 0
			mov dword [r9 + GltfNode.rz], 0
			mov dword [r9 + GltfNode.rw], 0x3f800000
			mov dword [r9 + GltfNode.sx], 0x3f800000
			mov dword [r9 + GltfNode.sy], 0x3f800000
			mov dword [r9 + GltfNode.sz], 0x3f800000
			add ecx, 1
			jmp .init_n
		.init_done:

			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_begin
			else
				call json.array_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .ok
		.arr_lp:
			mov eax, dword [r13 + GltfAsset.num_nodes]
			cmp eax, GLTF_MAX_NODES
			jae .fail
			mov qword [rsp + frame.node_idx], rax
			shl rax, 7
			lea r14, [r13 + rax + GltfAsset.nodes]
			xor ebp, ebp                    // bit0=has_trs, bit1=has_matrix

			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_done
		.obj_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov qword [rsp + frame.ks], rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov rdi, rdx
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_mesh]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_t
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			cmp edx, -1
			je .fail
			mov dword [r14 + GltfNode.mesh], edx
			mov rbx, rax
			jmp .obj_step
		.chk_t:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_translation]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_r
			or ebp, 1
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r14 + GltfNode.tx]
			mov ecx, 3
			mov r8d, 3
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .obj_step
		.chk_r:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_rotation]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_s
			or ebp, 1
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r14 + GltfNode.rx]
			mov ecx, 4
			mov r8d, 4
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .obj_step
		.chk_s:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_scale]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_m
			or ebp, 1
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r14 + GltfNode.sx]
			mov ecx, 3
			mov r8d, 3
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .obj_step
		.chk_m:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_matrix]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .chk_ch
			or ebp, 2
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [r14 + GltfNode.matrix]
			mov ecx, 16
			mov r8d, 16
			if_abi win64_x64
				call _gl_json_read_f32_array
			else
				call json.read_f32_array
			end
			test rax, rax
			jz .fail
			mov dword [r14 + GltfNode.has_matrix], 1
			mov rbx, rax
			jmp .obj_step
		.chk_ch:
			mov rdi, qword [rsp + frame.ks]
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_children]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .skip_v
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_begin
			else
				call json.array_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_step
		.ch_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_read_u32
			else
				call json.read_u32
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			cmp rdx, GLTF_MAX_NODES
			jae .fail
			shl rdx, 7
			lea rcx, [r13 + rdx + GltfAsset.nodes]
			cmp dword [rcx + GltfNode.parent], -1
			jne .fail                       // reject multi-parent node
			mov eax, dword [rsp + frame.node_idx]
			mov dword [rcx + GltfNode.parent], eax
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .ch_lp
			jmp .obj_step
		.skip_v:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.obj_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .obj_lp
		.obj_done:
			cmp ebp, 3
			je .fail                        // glTF 2.0 §5.22: node cannot specify both matrix and TRS
			mov eax, dword [rsp + frame.node_idx]
			add eax, 1
			mov dword [r13 + GltfAsset.num_nodes], eax
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_array_step
			else
				call json.array_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .arr_lp
		.ok:
			mov rax, rbx
			jmp .done
		.fail:
			xor eax, eax
		.done:
	end
		ret

	align 16
	// validate(rdi=GltfAsset*) -> rax=1 valid / 0 invalid
	if_abi win64_x64
		align 16
		validate:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			call _gl_validate
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_validate:
		else
		validate:
	end
		mov rsi, qword [rdi + GltfAsset.bin_len]
		mov rdx, qword [rdi + GltfAsset.bin_ptr]

	// 1. Validate bufferViews[0..num_views-1]: buffer == 0, (u64)off + len <= bin_len
		mov ecx, dword [rdi + GltfAsset.num_views]
		lea r8, [rdi + GltfAsset.views]
		xor r9d, r9d
	.bv_lp:
		cmp r9d, ecx
		jae .val_acc
		mov rax, r9
		shl rax, 4
		lea r10, [r8 + rax]
		cmp dword [r10 + GltfBufferView.buffer], 0
		jne .bad
		mov eax, dword [r10 + GltfBufferView.byte_offset]
		mov r11d, dword [r10 + GltfBufferView.byte_length]
		add rax, r11
		cmp rax, rsi
		ja .bad
		test r11, r11
		jz .bv_nx
		test rdx, rdx
		jz .bad
	.bv_nx:
		add r9d, 1
		jmp .bv_lp

		// 2. Validate accessors[0..num_accessors-1]
	.val_acc:
		xor r9d, r9d
	.ac_lp:
		cmp r9d, dword [rdi + GltfAsset.num_accessors]
		jae .val_prims
		imul rax, r9, GltfAccessor.SIZE
		lea r10, [rdi + rax + GltfAsset.accessors]
		mov ecx, dword [r10 + GltfAccessor.buffer_view]
		cmp ecx, dword [rdi + GltfAsset.num_views]
		jae .bad

		mov eax, dword [r10 + GltfAccessor.comp_type]
		mov r11d, 1
		cmp eax, GLTF_COMP_U8
		je .cs_ok
		mov r11d, 2
		cmp eax, GLTF_COMP_U16
		je .cs_ok
		mov r11d, 4
		cmp eax, GLTF_COMP_U32
		je .cs_ok
		cmp eax, GLTF_COMP_F32
		jne .bad
	.cs_ok:
		mov edx, dword [r10 + GltfAccessor.elem_comps]
		test edx, edx
		jz .bad
		cmp dword [r10 + GltfAccessor.normalized], 0
		je .norm_ok
		cmp r11d, 4
		je .bad
	.norm_ok:
		imul rdx, r11                       // rdx = elem_size
		shl rcx, 4
		lea r8, [rdi + rcx + GltfAsset.views]
		mov eax, dword [r8 + GltfBufferView.byte_offset]
		or eax, dword [r10 + GltfAccessor.byte_offset]
		lea rsi, [r11 - 1]
		test rax, rsi
		jnz .bad
		mov esi, dword [r8 + GltfBufferView.byte_stride]
		test esi, esi
		jnz .chk_stride
		mov rsi, rdx
		jmp .stride_ok
	.chk_stride:
		cmp rsi, 4
		jb .bad
		cmp rsi, 252
		ja .bad
		test rsi, 3
		jnz .bad
		cmp rsi, rdx
		jb .bad
	.stride_ok:
		mov eax, dword [r10 + GltfAccessor.count]
		test eax, eax
		jz .bad
		sub rax, 1
		imul rax, rsi
		add rax, rdx
		mov ecx, dword [r10 + GltfAccessor.byte_offset]
		add rax, rcx
		mov ecx, dword [r8 + GltfBufferView.byte_length]
		cmp rax, rcx
		ja .bad
		add r9d, 1
		jmp .ac_lp

		// 3. Validate primitives[0..num_prims-1]
	.val_prims:
		xor r9d, r9d
	.pr_lp:
		cmp r9d, dword [rdi + GltfAsset.num_prims]
		jae .val_nodes
		mov rax, r9
		shl rax, 5
		lea r10, [rdi + rax + GltfAsset.prims]
		cmp dword [r10 + GltfPrimitive.mode], GLTF_MODE_TRIANGLES
		jne .bad

		mov eax, dword [r10 + GltfPrimitive.attr_pos]
		cmp eax, dword [rdi + GltfAsset.num_accessors]
		jae .bad
		imul rax, rax, GltfAccessor.SIZE
		lea r8, [rdi + rax + GltfAsset.accessors]
		cmp dword [r8 + GltfAccessor.comp_type], GLTF_COMP_F32
		jne .bad
		cmp dword [r8 + GltfAccessor.elem_comps], GLTF_TYPE_VEC3
		jne .bad
		mov r11d, dword [r8 + GltfAccessor.count]
		test r11d, r11d
		jz .bad

		mov eax, dword [r10 + GltfPrimitive.attr_nrm]
		cmp eax, -1
		je .p_uv
		cmp eax, dword [rdi + GltfAsset.num_accessors]
		jae .bad
		imul rax, rax, GltfAccessor.SIZE
		lea r8, [rdi + rax + GltfAsset.accessors]
		cmp dword [r8 + GltfAccessor.comp_type], GLTF_COMP_F32
		jne .bad
		cmp dword [r8 + GltfAccessor.elem_comps], GLTF_TYPE_VEC3
		jne .bad
		cmp dword [r8 + GltfAccessor.count], r11d
		jne .bad

	.p_uv:
		mov eax, dword [r10 + GltfPrimitive.attr_uv0]
		cmp eax, -1
		je .p_col
		cmp eax, dword [rdi + GltfAsset.num_accessors]
		jae .bad
		imul rax, rax, GltfAccessor.SIZE
		lea r8, [rdi + rax + GltfAsset.accessors]
		cmp dword [r8 + GltfAccessor.elem_comps], GLTF_TYPE_VEC2
		jne .bad
		mov ecx, dword [r8 + GltfAccessor.comp_type]
		cmp ecx, GLTF_COMP_U32
		je .bad
		cmp ecx, GLTF_COMP_F32
		je .p_uv_cnt
		cmp dword [r8 + GltfAccessor.normalized], 0
		je .bad
	.p_uv_cnt:
		cmp dword [r8 + GltfAccessor.count], r11d
		jne .bad

	.p_col:
		mov eax, dword [r10 + GltfPrimitive.attr_col0]
		cmp eax, -1
		je .p_idx
		cmp eax, dword [rdi + GltfAsset.num_accessors]
		jae .bad
		imul rax, rax, GltfAccessor.SIZE
		lea r8, [rdi + rax + GltfAsset.accessors]
		mov ecx, dword [r8 + GltfAccessor.elem_comps]
		cmp ecx, GLTF_TYPE_VEC3
		je .p_col_t
		cmp ecx, GLTF_TYPE_VEC4
		jne .bad
	.p_col_t:
		mov ecx, dword [r8 + GltfAccessor.comp_type]
		cmp ecx, GLTF_COMP_U32
		je .bad
		cmp ecx, GLTF_COMP_F32
		je .p_col_cnt
		cmp dword [r8 + GltfAccessor.normalized], 0
		je .bad
	.p_col_cnt:
		cmp dword [r8 + GltfAccessor.count], r11d
		jne .bad

	.p_idx:
		mov eax, dword [r10 + GltfPrimitive.indices]
		cmp eax, -1
		jne .p_idx_has
		mov eax, r11d
		xor edx, edx
		mov ecx, 3
		div ecx
		test edx, edx
		jnz .bad
		jmp .p_mat
	.p_idx_has:
		cmp eax, dword [rdi + GltfAsset.num_accessors]
		jae .bad
		imul rax, rax, GltfAccessor.SIZE
		lea r8, [rdi + rax + GltfAsset.accessors]
		cmp dword [r8 + GltfAccessor.elem_comps], GLTF_TYPE_SCALAR
		jne .bad
		cmp dword [r8 + GltfAccessor.comp_type], GLTF_COMP_F32
		je .bad
		mov ecx, dword [r8 + GltfAccessor.buffer_view]
		shl rcx, 4
		cmp dword [rdi + rcx + GltfAsset.views + GltfBufferView.byte_stride], 0
		jne .bad
		mov eax, dword [r8 + GltfAccessor.count]
		test eax, eax
		jz .bad
		xor edx, edx
		mov ecx, 3
		div ecx
		test edx, edx
		jnz .bad

	.p_mat:
		mov eax, dword [r10 + GltfPrimitive.material]
		cmp eax, -1
		je .pr_nx
		cmp eax, dword [rdi + GltfAsset.num_materials]
		jae .bad
	.pr_nx:
		add r9d, 1
		jmp .pr_lp

		// 4. Validate nodes[0..num_nodes-1] + OOB children[] in [num_nodes..GLTF_MAX_NODES-1]
	.val_nodes:
		mov ecx, dword [rdi + GltfAsset.num_nodes]
		mov esi, dword [rdi + GltfAsset.num_meshes]
		lea r8, [rdi + GltfAsset.nodes]
		xor r9d, r9d
	.nd_lp:
		cmp r9d, ecx
		jae .val_oob_children
		mov rax, r9
		shl rax, 7
		mov eax, dword [r8 + rax + GltfNode.mesh]
		cmp eax, -1
		je .nd_par
		cmp eax, esi
		jae .bad
	.nd_par:
		mov r11d, r9d
		xor edx, edx
	.par_walk:
		mov rax, r11
		shl rax, 7
		mov r11d, dword [r8 + rax + GltfNode.parent]
		cmp r11d, -1
		je .nd_nx
		cmp r11d, ecx
		jae .bad
		add edx, 1
		cmp edx, ecx
		jae .bad
		jmp .par_walk
	.nd_nx:
		add r9d, 1
		jmp .nd_lp

	.val_oob_children:
		test ecx, ecx
		jz .ok
	.oob_ch_lp:
		cmp r9d, GLTF_MAX_NODES
		jae .ok
		mov rax, r9
		shl rax, 7
		cmp dword [r8 + rax + GltfNode.parent], -1
		jne .bad
		add r9d, 1
		jmp .oob_ch_lp

	.ok:
		mov eax, 1
		ret
	.bad:
		xor eax, eax
		ret

		align 16
		// parse_json(rdi=json_ptr, rsi=json_len, rdx=bin_ptr, rcx=bin_len, r8=GltfAsset*) -> rax=1 ok / 0 fail
		if_abi win64_x64
			align 16
		parse_json:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			call _gl_parse_json
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_json:
		else
		parse_json:
		end
		frame save rbx, rbp, r12, r13, r14, locals(kesc: u64, ke: u64), align 16
			test rdi, rdi
			jz .fail
			test rsi, rsi
			jz .fail
			test r8, r8
			jz .fail
			lea r12, [rdi + rsi]
			mov r13, r8

			mov qword [r13 + GltfAsset.bin_ptr], rdx
			mov qword [r13 + GltfAsset.bin_len], rcx
			mov dword [r13 + GltfAsset.num_views], 0
			mov dword [r13 + GltfAsset.num_accessors], 0
			mov dword [r13 + GltfAsset.num_materials], 0
			mov dword [r13 + GltfAsset.num_meshes], 0
			mov dword [r13 + GltfAsset.num_prims], 0
			mov dword [r13 + GltfAsset.num_nodes], 0
			xor ebp, ebp                    // seen top-level section mask

			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_begin
			else
				call json.object_begin
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .top_done
		.top_lp:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_key
			else
				call json.object_key
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			mov r14, rdx
			mov qword [rsp + frame.ke], rcx
			mov qword [rsp + frame.kesc], r8

			mov rdi, r14
			mov rsi, rcx
			mov rdx, r8
			lea rcx, [rel js_bufferViews]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .k_acc
			test ebp, 1
			jnz .fail
			or ebp, 1
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			if_abi win64_x64
				call _gl_parse_buffer_views
			else
				call parse_buffer_views
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .top_step
		.k_acc:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_accessors]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .k_mat
			test ebp, 2
			jnz .fail
			or ebp, 2
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			if_abi win64_x64
				call _gl_parse_accessors
			else
				call parse_accessors
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .top_step
		.k_mat:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_materials]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .k_mesh
			test ebp, 4
			jnz .fail
			or ebp, 4
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			if_abi win64_x64
				call _gl_parse_materials
			else
				call parse_materials
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .top_step
		.k_mesh:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_meshes]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .k_node
			test ebp, 8
			jnz .fail
			or ebp, 8
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			if_abi win64_x64
				call _gl_parse_meshes
			else
				call parse_meshes
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .top_step
		.k_node:
			mov rdi, r14
			mov rsi, qword [rsp + frame.ke]
			mov rdx, qword [rsp + frame.kesc]
			lea rcx, [rel js_nodes]
			if_abi win64_x64
				call _gl_json_string_equals_cstr
			else
				call json.string_equals_cstr
			end
			test rax, rax
			jz .k_skip
			test ebp, 16
			jnz .fail
			or ebp, 16
			mov rdi, rbx
			mov rsi, r12
			mov rdx, r13
			if_abi win64_x64
				call _gl_parse_nodes
			else
				call parse_nodes
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			jmp .top_step
		.k_skip:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_skip_value
			else
				call json.skip_value
			end
			test rax, rax
			jz .fail
			mov rbx, rax
		.top_step:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_json_object_step
			else
				call json.object_step
			end
			test rax, rax
			jz .fail
			mov rbx, rax
			test rdx, rdx
			jnz .top_lp
		.top_done:
			mov rdi, rbx
			mov rsi, r12
			if_abi win64_x64
				call _gl_prs_skip_ws
			else
				call prs.skip_ws
			end
			cmp rax, r12
			jne .fail
			mov rdi, r13
			if_abi win64_x64
				call _gl_validate
			else
				call validate
			end
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// parse_glb(rdi=glb_ptr, rsi=glb_len, rdx=GltfAsset*) -> rax=1 ok / 0 fail
		if_abi win64_x64
			align 16
		parse_glb:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_parse_glb
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_parse_glb:
		else
		parse_glb:
		end
		frame save rbx, r12, r13, align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			cmp rsi, 20
			jb .fail

			cmp dword [rdi + 0], GLB_MAGIC
			jne .fail
			cmp dword [rdi + 4], GLB_VERSION
			jne .fail
			mov r8d, dword [rdi + 8]        // total_len
			cmp r8, 20
			jb .fail
			cmp r8, rsi
			jne .fail

			mov r9d, dword [rdi + 12]       // json_len
			cmp dword [rdi + 16], GLB_CHUNK_JSON
			jne .fail
			test r9, r9
			jz .fail
			test r9, 3
			jnz .fail
			lea r10, [r9 + 20]              // offset
			cmp r10, r8
			ja .fail

			lea r11, [rdi + 20]             // json_ptr
			xor ebx, ebx                    // bin_ptr
			xor r12d, r12d                  // bin_len
			mov r13d, 1                     // chunk_idx
		.ck_lp:
			cmp r10, r8
			jae .parse_now
			lea rcx, [r10 + 8]              // data_off
			cmp rcx, r8
			ja .fail
			mov eax, dword [rdi + r10]      // chunk_len
			test rax, 3
			jnz .fail
			lea rsi, [rcx + rax]            // next_off
			cmp rsi, r8
			ja .fail
			cmp dword [rdi + r10 + 4], GLB_CHUNK_BIN
			jne .ck_nx
			cmp r13, 1
			jne .fail
			lea rbx, [rdi + rcx]
			mov r12, rax
		.ck_nx:
			add r13, 1
			mov r10, rsi
			jmp .ck_lp

		.parse_now:
			mov r8, rdx                     // GltfAsset*
			mov rdi, r11                    // json_ptr
			mov rsi, r9                     // json_len
			mov rdx, rbx                    // bin_ptr
			mov rcx, r12                    // bin_len
			if_abi win64_x64
				call _gl_parse_json
			else
				call parse_json
			end
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// node_local_matrix(rdi=GltfAsset*, rsi=node_idx, rdx=out_mat4*) -> rax=1 ok / 0 fail
		// Delegates TRS -> Mat4 directly to std/math/math3d.asm (`m3d.mat4_from_trs`).
		if_abi win64_x64
			align 16
		node_local_matrix:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_node_local_matrix
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_gl_node_local_matrix:
		else
		node_local_matrix:
		end
		frame save rbx, align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			mov eax, dword [rdi + GltfAsset.num_nodes]
			cmp rsi, rax
			jae .fail
			shl rsi, 7
			lea rcx, [rdi + rsi + GltfAsset.nodes]
			cmp dword [rcx + GltfNode.has_matrix], 0
			je .trs
			movups xmm0, oword [rcx + GltfNode.matrix + 0]
			movups xmm1, oword [rcx + GltfNode.matrix + 16]
			movups xmm2, oword [rcx + GltfNode.matrix + 32]
			movups xmm3, oword [rcx + GltfNode.matrix + 48]
			movups oword [rdx + 0], xmm0
			movups oword [rdx + 16], xmm1
			movups oword [rdx + 32], xmm2
			movups oword [rdx + 48], xmm3
			mov eax, 1
			jmp .done
		.trs:
			mov rdi, rdx
			lea rsi, [rcx + GltfNode.tx]
			lea rdx, [rcx + GltfNode.rx]
			lea rcx, [rcx + GltfNode.sx]
			if_abi win64_x64
				call _gl_m3d_mat4_from_trs
			else
				call m3d.mat4_from_trs
			end
			mov eax, 1
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// node_world_matrix(rdi=GltfAsset*, rsi=node_idx, rdx=out_mat4*) -> rax=1 ok / 0 fail
		if_abi win64_x64
			align 16
		node_world_matrix:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_node_world_matrix
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_gl_node_world_matrix:
		else
		node_world_matrix:
		end
		frame save rbx, r12, r13, r14, locals(par_m: u8[64], tmp_m: u8[64]), align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			mov rbx, rdi
			mov r12, rsi
			mov r13, rdx

			if_abi win64_x64
				call _gl_node_local_matrix
			else
				call node_local_matrix
			end
			test rax, rax
			jz .fail

			xor r14d, r14d
		.up_lp:
			mov rax, r12
			shl rax, 7
			mov ecx, dword [rbx + rax + GltfAsset.nodes + GltfNode.parent]
			cmp ecx, -1
			je .ok
			add r14d, 1
			cmp r14d, GLTF_MAX_NODES
			jae .fail
			mov r12d, ecx
			mov rdi, rbx
			mov rsi, r12
			lea rdx, [rsp + frame.par_m]
			if_abi win64_x64
				call _gl_node_local_matrix
			else
				call node_local_matrix
			end
			test rax, rax
			jz .fail
			lea rdi, [rsp + frame.tmp_m]
			lea rsi, [rsp + frame.par_m]
			mov rdx, r13
			if_abi win64_x64
				call _gl_m3d_mat4_mul
			else
				call m3d.mat4_mul
			end
			movups xmm0, oword [rsp + frame.tmp_m + 0]
			movups xmm1, oword [rsp + frame.tmp_m + 16]
			movups xmm2, oword [rsp + frame.tmp_m + 32]
			movups xmm3, oword [rsp + frame.tmp_m + 48]
			movups oword [r13 + 0], xmm0
			movups oword [r13 + 16], xmm1
			movups oword [r13 + 32], xmm2
			movups oword [r13 + 48], xmm3
			jmp .up_lp
		.ok:
			mov eax, 1
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// read_component_f32(rdi=ptr, esi=comp_type, edx=normalized) -> xmm0=f32
		if_abi win64_x64
			align 16
		read_component_f32:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _gl_read_component_f32
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_read_component_f32:
		else
		read_component_f32:
		end
		cmp esi, GLTF_COMP_F32
		jne .not_f32
		movss xmm0, dword [rdi]
		ret
	.not_f32:
		cmp esi, GLTF_COMP_U8
		jne .is_u16
		movzx eax, byte [rdi]
		cvtsi2ss xmm0, eax
		test edx, edx
		jz .r_done
		mulss xmm0, dword [rel gltf_norm_consts + 0]
	.r_done:
		ret
	.is_u16:
		movzx eax, word [rdi]
		cvtsi2ss xmm0, eax
		test edx, edx
		jz .r_done
		mulss xmm0, dword [rel gltf_norm_consts + 4]
		ret

		align 16
		// extract_primitive(rdi=GltfAsset*, rsi=prim_idx, rdx=GltfVertex* verts_out, rcx=max_verts,
		//                        r8=u32* idx_out, r9=max_idx, [rsp+8]=u32* out_nv_ni[2]) -> rax=1 ok / 0 fail
		if_abi win64_x64
			align 16
		extract_primitive:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			mov r10, qword [rsp + 80]
			call _gl_extract_primitive
			add rsp, 8
			pop rsi
			pop rdi
			ret
			align 16
		_gl_extract_primitive:
		else
		extract_primitive:
			mov r10, qword [rsp + 8]
		end
		frame save rbx, rbp, r12, r13, r14, locals(idx_out: u64, max_idx: u64, out_nv_ni: u64, acc_ptr: u64, comp_type: u64, comp_size: u64, elem_comps: u64, stride: u64, verts_out: u64), align 16
			test rdi, rdi
			jz .fail
			test rdx, rdx
			jz .fail
			test r8, r8
			jz .fail
			test r10, r10
			jz .fail
			mov eax, dword [rdi + GltfAsset.num_prims]
			cmp rsi, rax
			jae .fail

			mov rbx, rdi
			shl rsi, 5
			lea r12, [rdi + rsi + GltfAsset.prims]
			mov qword [rsp + frame.verts_out], rdx
			mov qword [rsp + frame.idx_out], r8
			mov qword [rsp + frame.max_idx], r9
			mov qword [rsp + frame.out_nv_ni], r10

			mov eax, dword [r12 + GltfPrimitive.attr_pos]
			imul rax, rax, GltfAccessor.SIZE
			lea r14, [rbx + rax + GltfAsset.accessors]
			mov r13d, dword [r14 + GltfAccessor.count]
			test r13, r13
			jz .fail
			cmp r13, rcx
			ja .fail

			mov eax, dword [r14 + GltfAccessor.buffer_view]
			shl rax, 4
			lea r9, [rbx + rax + GltfAsset.views]
			mov rbp, qword [rbx + GltfAsset.bin_ptr]
			mov eax, dword [r9 + GltfBufferView.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.byte_offset]
			add rbp, rax
			mov r8d, dword [r9 + GltfBufferView.byte_stride]
			test r8d, r8d
			jnz .pos_s_ok
			mov r8d, 12
		.pos_s_ok:
			mov r10, qword [rsp + frame.verts_out]
			xor ecx, ecx
		.pos_lp:
			cmp rcx, r13
			jae .do_nrm
			mov eax, dword [rbp + 0]
			mov dword [r10 + GltfVertex.px], eax
			mov eax, dword [rbp + 4]
			mov dword [r10 + GltfVertex.py], eax
			mov eax, dword [rbp + 8]
			mov dword [r10 + GltfVertex.pz], eax
			mov dword [r10 + GltfVertex.nx], 0
			mov dword [r10 + GltfVertex.ny], 0x3f800000
			mov dword [r10 + GltfVertex.nz], 0
			mov dword [r10 + GltfVertex.u], 0
			mov dword [r10 + GltfVertex.v], 0
			mov dword [r10 + GltfVertex.cr], 0x3f800000
			mov dword [r10 + GltfVertex.cg], 0x3f800000
			mov dword [r10 + GltfVertex.cb], 0x3f800000
			mov dword [r10 + GltfVertex.ca], 0x3f800000
			add rbp, r8
			add r10, GltfVertex.SIZE
			add rcx, 1
			jmp .pos_lp

		.do_nrm:
			mov eax, dword [r12 + GltfPrimitive.attr_nrm]
			cmp eax, -1
			je .do_uv0
			imul rax, rax, GltfAccessor.SIZE
			lea r14, [rbx + rax + GltfAsset.accessors]
			mov eax, dword [r14 + GltfAccessor.buffer_view]
			shl rax, 4
			lea r9, [rbx + rax + GltfAsset.views]
			mov rbp, qword [rbx + GltfAsset.bin_ptr]
			mov eax, dword [r9 + GltfBufferView.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.byte_offset]
			add rbp, rax
			mov r8d, dword [r9 + GltfBufferView.byte_stride]
			test r8d, r8d
			jnz .nrm_s_ok
			mov r8d, 12
		.nrm_s_ok:
			mov r10, qword [rsp + frame.verts_out]
			xor ecx, ecx
		.nrm_lp:
			cmp rcx, r13
			jae .do_uv0
			mov eax, dword [rbp + 0]
			mov dword [r10 + GltfVertex.nx], eax
			mov eax, dword [rbp + 4]
			mov dword [r10 + GltfVertex.ny], eax
			mov eax, dword [rbp + 8]
			mov dword [r10 + GltfVertex.nz], eax
			add rbp, r8
			add r10, GltfVertex.SIZE
			add rcx, 1
			jmp .nrm_lp

		.do_uv0:
			mov eax, dword [r12 + GltfPrimitive.attr_uv0]
			cmp eax, -1
			je .do_col0
			imul rax, rax, GltfAccessor.SIZE
			lea r14, [rbx + rax + GltfAsset.accessors]
			mov qword [rsp + frame.acc_ptr], r14
			mov eax, dword [r14 + GltfAccessor.buffer_view]
			shl rax, 4
			lea r9, [rbx + rax + GltfAsset.views]
			mov rbp, qword [rbx + GltfAsset.bin_ptr]
			mov eax, dword [r9 + GltfBufferView.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.comp_type]
			mov qword [rsp + frame.comp_type], rax
			mov ecx, 4
			cmp eax, GLTF_COMP_F32
			je .uv_cs
			mov ecx, 1
			cmp eax, GLTF_COMP_U8
			je .uv_cs
			mov ecx, 2
		.uv_cs:
			mov qword [rsp + frame.comp_size], rcx
			mov eax, dword [r9 + GltfBufferView.byte_stride]
			test eax, eax
			jnz .uv_s_ok
			lea rax, [rcx * 2]
		.uv_s_ok:
			mov qword [rsp + frame.stride], rax
			mov r10, qword [rsp + frame.verts_out]
			xor r8d, r8d
		.uv_lp:
			cmp r8, r13
			jae .do_col0
			mov rdi, rbp
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.u], xmm0
			mov rdi, rbp
			add rdi, qword [rsp + frame.comp_size]
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.v], xmm0
			add rbp, qword [rsp + frame.stride]
			add r10, GltfVertex.SIZE
			add r8, 1
			jmp .uv_lp

		.do_col0:
			mov eax, dword [r12 + GltfPrimitive.attr_col0]
			cmp eax, -1
			je .do_indices
			imul rax, rax, GltfAccessor.SIZE
			lea r14, [rbx + rax + GltfAsset.accessors]
			mov qword [rsp + frame.acc_ptr], r14
			mov eax, dword [r14 + GltfAccessor.buffer_view]
			shl rax, 4
			lea r9, [rbx + rax + GltfAsset.views]
			mov rbp, qword [rbx + GltfAsset.bin_ptr]
			mov eax, dword [r9 + GltfBufferView.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.comp_type]
			mov qword [rsp + frame.comp_type], rax
			mov ecx, 4
			cmp eax, GLTF_COMP_F32
			je .c_cs
			mov ecx, 1
			cmp eax, GLTF_COMP_U8
			je .c_cs
			mov ecx, 2
		.c_cs:
			mov qword [rsp + frame.comp_size], rcx
			mov eax, dword [r14 + GltfAccessor.elem_comps]
			mov qword [rsp + frame.elem_comps], rax
			mov r8d, dword [r9 + GltfBufferView.byte_stride]
			test r8d, r8d
			jnz .c_s_ok
			mov r8, rcx
			imul r8, rax
		.c_s_ok:
			mov qword [rsp + frame.stride], r8
			mov r10, qword [rsp + frame.verts_out]
			xor r8d, r8d
		.c_lp:
			cmp r8, r13
			jae .do_indices
			mov r11, qword [rsp + frame.comp_size]
			mov rdi, rbp
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.cr], xmm0
			lea rdi, [rbp + r11]
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.cg], xmm0
			lea rdi, [rbp + r11 * 2]
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.cb], xmm0
			cmp dword [rsp + frame.elem_comps], 4
			jne .c_nx
			lea rdi, [rbp + r11 * 2]
			add rdi, r11
			mov esi, dword [rsp + frame.comp_type]
			mov edx, dword [r14 + GltfAccessor.normalized]
			if_abi win64_x64
				call _gl_read_component_f32
			else
				call read_component_f32
			end
			movss dword [r10 + GltfVertex.ca], xmm0
		.c_nx:
			add rbp, qword [rsp + frame.stride]
			add r10, GltfVertex.SIZE
			add r8, 1
			jmp .c_lp

		.do_indices:
			mov eax, dword [r12 + GltfPrimitive.indices]
			cmp eax, -1
			je .seq_idx
			imul rax, rax, GltfAccessor.SIZE
			lea r14, [rbx + rax + GltfAsset.accessors]
			mov eax, dword [r14 + GltfAccessor.count]
			mov r11, rax                    // ni
			cmp r11, qword [rsp + frame.max_idx]
			ja .fail
			mov eax, dword [r14 + GltfAccessor.buffer_view]
			shl rax, 4
			lea r9, [rbx + rax + GltfAsset.views]
			mov rbp, qword [rbx + GltfAsset.bin_ptr]
			mov eax, dword [r9 + GltfBufferView.byte_offset]
			add rbp, rax
			mov eax, dword [r14 + GltfAccessor.byte_offset]
			add rbp, rax
			mov r8d, dword [r14 + GltfAccessor.comp_type]
			mov r10, qword [rsp + frame.idx_out]
			xor ecx, ecx
		.idx_lp:
			cmp rcx, r11
			jae .write_counts
			cmp r8d, GLTF_COMP_U8
			jne .idx_u16
			movzx eax, byte [rbp]
			add rbp, 1
			cmp eax, 0xff
			je .fail
			jmp .idx_chk
		.idx_u16:
			cmp r8d, GLTF_COMP_U16
			jne .idx_u32
			movzx eax, word [rbp]
			add rbp, 2
			cmp eax, 0xffff
			je .fail
			jmp .idx_chk
		.idx_u32:
			mov eax, dword [rbp]
			add rbp, 4
			cmp eax, -1
			je .fail
		.idx_chk:
			cmp rax, r13
			jae .fail
			mov dword [r10 + rcx * 4], eax
			add rcx, 1
			jmp .idx_lp

		.seq_idx:
			mov eax, r13d
			xor edx, edx
			mov ecx, 3
			div ecx
			test edx, edx
			jnz .fail
			cmp r13, qword [rsp + frame.max_idx]
			ja .fail
			mov r11, r13
			mov r10, qword [rsp + frame.idx_out]
			xor ecx, ecx
		.seq_lp:
			cmp rcx, r11
			jae .write_counts
			mov dword [r10 + rcx * 4], ecx
			add rcx, 1
			jmp .seq_lp

		.write_counts:
			mov rax, qword [rsp + frame.out_nv_ni]
			mov dword [rax + 0], r13d
			mov dword [rax + 4], r11d
			mov eax, 1
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

		align 16
		// bake_adreno_vertices(rdi=GltfVertex*, rsi=count, rdx=MaterialPbr* (or NULL), rcx=Mat4* model (or NULL),
		//                        r8=f32* cam_pos3, r9=f32* light_dir3, [rsp+8]=AdrenoVertex* out) -> rax=1 ok / 0 fail
		// Delegates 3x3 normal matrix, point/vector transforms to std/math/math3d.asm and GGX shading to std/scene/material.asm.
		if_abi win64_x64
			align 16
		bake_adreno_vertices:
			push rdi
			push rsi
			sub rsp, 168
			movaps [rsp + 0], xmm6
			movaps [rsp + 16], xmm7
			movaps [rsp + 32], xmm8
			movaps [rsp + 48], xmm9
			movaps [rsp + 64], xmm10
			movaps [rsp + 80], xmm11
			movaps [rsp + 96], xmm12
			movaps [rsp + 112], xmm13
			movaps [rsp + 128], xmm14
			movaps [rsp + 144], xmm15
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 224]
			mov r9, [rsp + 232]
			mov r10, qword [rsp + 240]
			call _gl_bake_adreno_vertices
			movaps xmm6, [rsp + 0]
			movaps xmm7, [rsp + 16]
			movaps xmm8, [rsp + 32]
			movaps xmm9, [rsp + 48]
			movaps xmm10, [rsp + 64]
			movaps xmm11, [rsp + 80]
			movaps xmm12, [rsp + 96]
			movaps xmm13, [rsp + 112]
			movaps xmm14, [rsp + 128]
			movaps xmm15, [rsp + 144]
			add rsp, 168
			pop rsi
			pop rdi
			ret
			align 16
		_gl_bake_adreno_vertices:
		else
		bake_adreno_vertices:
			mov r10, qword [rsp + 8]
		end
		frame save rbx, rbp, r12, r13, r14, locals(out_ptr: u64, cur_vout: u64, count: u64, def_mat: u8[64], nmat: u8[36], wnrm: u8[12], vdir: u8[12], ldir: u8[12], cpos: u8[12]), align 16
			test rdi, rdi
			jz .fail
			test r8, r8
			jz .fail
			test r9, r9
			jz .fail
			test r10, r10
			jz .fail
			mov rbx, rdi
			mov qword [rsp + frame.count], rsi
			mov r13, rdx
			mov r14, rcx
			mov qword [rsp + frame.out_ptr], r10

			mov eax, dword [r8 + 0]
			mov dword [rsp + frame.cpos + 0], eax
			mov eax, dword [r8 + 4]
			mov dword [rsp + frame.cpos + 4], eax
			mov eax, dword [r8 + 8]
			mov dword [rsp + frame.cpos + 8], eax
			mov eax, dword [r9 + 0]
			mov dword [rsp + frame.ldir + 0], eax
			mov eax, dword [r9 + 4]
			mov dword [rsp + frame.ldir + 4], eax
			mov eax, dword [r9 + 8]
			mov dword [rsp + frame.ldir + 8], eax

			test r13, r13
			jnz .mat_ok
			lea r13, [rsp + frame.def_mat]
			mov rdi, r13
			if_abi win64_x64
				call _gl_mat_init_gltf_default
			else
				call mat.init_gltf_default
			end
		.mat_ok:
			test r14, r14
			jz .v_start
			lea rdi, [rsp + frame.nmat]
			mov rsi, r14
			if_abi win64_x64
				call _gl_m3d_mat3_normal_from_mat4
			else
				call m3d.mat3_normal_from_mat4
			end

		.v_start:
			xor r12d, r12d
		.v_lp:
			cmp r12, qword [rsp + frame.count]
			jae .ok
			imul rax, r12, GltfVertex.SIZE
			lea rbp, [rbx + rax]
			mov rax, r12
			shl rax, 5
			add rax, qword [rsp + frame.out_ptr]
			mov qword [rsp + frame.cur_vout], rax

			// World position -> vout.px..pz, pw = 1.0f
			test r14, r14
			jz .pos_id
			mov rdi, rax
			mov rsi, r14
			mov rdx, rbp
			if_abi win64_x64
				call _gl_m3d_mat4_transform_point3
			else
				call m3d.mat4_transform_point3
			end
			jmp .pos_w
		.pos_id:
			mov ecx, dword [rbp + GltfVertex.px]
			mov dword [rax + AdrenoVertex.px], ecx
			mov ecx, dword [rbp + GltfVertex.py]
			mov dword [rax + AdrenoVertex.py], ecx
			mov ecx, dword [rbp + GltfVertex.pz]
			mov dword [rax + AdrenoVertex.pz], ecx
		.pos_w:
			mov rax, qword [rsp + frame.cur_vout]
			mov dword [rax + AdrenoVertex.pw], 0x3f800000

			// V = cam_pos - world_pos -> [rsp + frame.vdir]
			movss xmm0, dword [rsp + frame.cpos + 0]
			subss xmm0, dword [rax + AdrenoVertex.px]
			movss dword [rsp + frame.vdir + 0], xmm0
			movss xmm1, dword [rsp + frame.cpos + 4]
			subss xmm1, dword [rax + AdrenoVertex.py]
			movss dword [rsp + frame.vdir + 4], xmm1
			movss xmm2, dword [rsp + frame.cpos + 8]
			subss xmm2, dword [rax + AdrenoVertex.pz]
			movss dword [rsp + frame.vdir + 8], xmm2

			// World normal -> [rsp + frame.wnrm]
			test r14, r14
			jz .nrm_id
			lea rdi, [rsp + frame.wnrm]
			lea rsi, [rsp + frame.nmat]
			lea rdx, [rbp + GltfVertex.nx]
			if_abi win64_x64
				call _gl_m3d_mat3_transform_vec3
			else
				call m3d.mat3_transform_vec3
			end
			jmp .shade
		.nrm_id:
			mov ecx, dword [rbp + GltfVertex.nx]
			mov dword [rsp + frame.wnrm + 0], ecx
			mov ecx, dword [rbp + GltfVertex.ny]
			mov dword [rsp + frame.wnrm + 4], ecx
			mov ecx, dword [rbp + GltfVertex.nz]
			mov dword [rsp + frame.wnrm + 8], ecx

		.shade:
			mov rdi, r13
			lea rsi, [rsp + frame.wnrm]
			lea rdx, [rsp + frame.vdir]
			lea rcx, [rsp + frame.ldir]
			lea r8, [rbp + GltfVertex.cr]
			mov r9, qword [rsp + frame.cur_vout]
			add r9, AdrenoVertex.cr
			if_abi win64_x64
				call _gl_mat_shade_lit
			else
				call mat.shade_lit
			end

			add r12, 1
			jmp .v_lp

		.ok:
			mov eax, 1
			jmp .done
		.fail:
			xor eax, eax
		.done:
		end
		ret

	end

end

// ============================================================================
// Portable Extended glTF 2.0 Parser & Animation Sampler (region text_ext)
// Opt-in, all 6 ABIs, pin-safe (0 abi.s5/r15/x28), zero heap allocation.
// Callers emitting gltf.text_ext must also emit prs.text, json.text, json.text_fp.
// ============================================================================

if_abi none
else

	struct _GltfExtCtx, layout=c
		json_ptr: u64
		end_ptr:  u64
		out_ext:  u64
		bufs:     u64
	end
	assert _GltfExtCtx.SIZE == 32

	struct _GltfSpan, layout=c
		start:   u64
		stop:    u64
		has_esc: u64
	end
	assert _GltfSpan.SIZE == 24

	_GLTF_F32_ZERO    = 0x0000
	_GLTF_F32_ONE_HI  = 0x3f80
	_GLTF_F32_TWO_HI  = 0x4000
	_GLTF_F32_THREE_HI = 0x4040
	_GLTF_F32_SIGN_HI = 0x8000
	_GLTF_F32_EPS12_HI = 0x2b8c

	contract _gf32_add
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _gf32_sub
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _gf32_mul
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _gf32_div
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _gf32_sqrt
		inputs    abi.arg0
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _gf32_lt
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 0
		stack_net 0
	end

	contract _ext_obj_key
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 192
		stack_net 0
	end

	contract _ext_scan_str
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 192
		stack_net 0
	end

	contract _ext_span_eq
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 256
		stack_net 0
	end

	contract _ext_read_f32_arr
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 416
		stack_net 0
	end

	contract _ext_parse_views
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 384
		stack_net 0
	end

	contract _ext_parse_accessors
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 448
		stack_net 0
	end

	contract _ext_parse_meshes
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 448
		stack_net 0
	end

	contract _ext_parse_nodes
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 576
		stack_net 0
	end

	contract _ext_parse_skins
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 416
		stack_net 0
	end

	contract _ext_parse_anims
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 480
		stack_net 0
	end

	contract _ext_parse_textures
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 384
		stack_net 0
	end

	contract _ext_parse_images
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 416
		stack_net 0
	end

	contract _ext_parse_samplers
		inputs    abi.arg0, abi.arg1
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 384
		stack_net 0
	end

	// hydro: function parse_ext(json_ptr: *const u8, json_len: usize, out_ext: *GltfExtAsset, bufs: *const GltfParseBuffers): i64
	contract parse_ext
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 768
		stack_net 0
	end

	// hydro: function sample_animation(anim: *const GltfAnimation, bin_ptr: *const u8, bin_len: usize, eval: *GltfAnimEval): i64
	contract sample_animation
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile, flags
		stack_max 384
		stack_net 0
	end

	region text_ext, exec, align=16

	_gf32_add:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				addss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				addss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fadd s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_gf32_sub:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				subss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				subss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fsub s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_gf32_mul:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				mulss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				mulss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fmul s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_gf32_div:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				divss xmm0, xmm1
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				divss xmm0, xmm1
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fdiv s0, s0, s1
				fmov w0, s0
			end
			ret
		end

	_gf32_sqrt:
		do
			if_abi win64_x64
				movd xmm0, ecx
				sqrtss xmm0, xmm0
				movd eax, xmm0
			elseif_arch x86_64
				movd xmm0, edi
				sqrtss xmm0, xmm0
				movd eax, xmm0
			elseif_arch aarch64
				fmov s0, w0
				fsqrt s0, s0
				fmov w0, s0
			end
			ret
		end

	_gf32_lt:
		do
			if_abi win64_x64
				movd xmm0, ecx
				movd xmm1, edx
				xor eax, eax
				ucomiss xmm1, xmm0
				seta al
			elseif_arch x86_64
				movd xmm0, edi
				movd xmm1, esi
				xor eax, eax
				ucomiss xmm1, xmm0
				seta al
			elseif_arch aarch64
				fmov s0, w0
				fmov s1, w1
				fcmp s0, s1
				cset x0, mi
			end
			ret
		end

	_ext_obj_key:
		do
			let psp @ abi.s0
			let a2 @ abi.arg2
			frame save abi.lr, abi.s0, align 16
				psp := a2
				invoke json.object_key // advise:ignore alias-clobber
				if_arch x86_64
					mov qword [rbx + _GltfSpan.start], rdx
					mov qword [rbx + _GltfSpan.stop], rcx
					mov qword [rbx + _GltfSpan.has_esc], r8
				elseif_arch aarch64
					str x1, [x19, _GltfSpan.start]
					str x2, [x19, _GltfSpan.stop]
					str x3, [x19, _GltfSpan.has_esc]
				end
			end
			ret
		end

	_ext_scan_str:
		do
			let psp @ abi.s0, cur @ abi.s1, endp @ abi.s2
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
				endp := a1
				psp := a2
				invoke prs.skip_ws // advise:ignore alias-clobber
				cur := r0
				a0 := cur
				a1 := endp
				invoke json.scan_string // advise:ignore alias-clobber
				if_arch x86_64
					lea r9, [rbp + 1]
					mov qword [rbx + _GltfSpan.start], r9
					mov qword [rbx + _GltfSpan.stop], rdx
					mov qword [rbx + _GltfSpan.has_esc], rcx
				elseif_arch aarch64
					str x1, [x19, _GltfSpan.start]
					str x2, [x19, _GltfSpan.stop]
					str x3, [x19, _GltfSpan.has_esc]
				end
			end
			ret
		end

	_ext_span_eq:
		do
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
			let psp @ abi.s0, pcs @ abi.s1
			frame save abi.lr, abi.s0, abi.s1, align 16
				psp := a0
				pcs := a1
				a0 = mem64[psp + _GltfSpan.start]
				a1 = mem64[psp + _GltfSpan.stop]
				a2 = mem64[psp + _GltfSpan.has_esc]
				a3 := pcs
				invoke json.string_equals_cstr // advise:ignore alias-clobber
			end
			ret
		end

	_ext_read_f32_arr:
		do
			let cur @ abi.s0, endp @ abi.s1, dst @ abi.s2, cnt @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
				cur := a0
				endp := a1
				dst := a2
				cnt := a3
				a0 := cur
				a1 := endp
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 = 0
					goto .done
				end
				i = 0
				while i <u cnt do
					a0 := cur
					a1 := endp
					invoke json.read_f32_bits // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					a0 := i
					a0 <<= 2
					mem32[dst + a0] = r1
					a0 := cur
					a1 := endp
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					i += 1
					if i <u cnt then
						if r1 == 0 then
							r0 = 0
							goto .done
						end
					else
						if r1 ~= 0 then
							r0 = 0
							goto .done
						end
					end
				end
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_views:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.views_cap]
				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.views]
					a0 := cnt
					a0 <<= 4
					dst += a0
					a0 = 0
					mem64[dst + 0] = a0
					mem64[dst + 8] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_buffer
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfBufferView.buffer] = r1
								goto .v_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_byteOffset
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfBufferView.byte_offset] = r1
								goto .v_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_byteLength
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfBufferView.byte_length] = r1
								goto .v_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_byteStride
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfBufferView.byte_stride] = r1
								goto .v_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.v_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_views] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_accessors:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24], vs: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.accessors_cap]
				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.accessors]
					a0 := cnt
					a1 = GltfAccessor.SIZE
					a0 *= a1
					dst += a0
					a0 = 0
					mem64[dst + 0] = a0
					mem64[dst + 8] = a0
					mem64[dst + 16] = a0
					a0 = -1
					mem32[dst + GltfAccessor.buffer_view] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_bufferView
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfAccessor.buffer_view] = r1
								goto .a_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_byteOffset
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfAccessor.byte_offset] = r1
								goto .a_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_componentType
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfAccessor.comp_type] = r1
								goto .a_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_count
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfAccessor.count] = r1
								goto .a_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_normalized
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_bool // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfAccessor.normalized] = r1
								goto .a_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_type
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								addr_stack @a2, frame.vs
								invoke _ext_scan_str // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								addr_stack @a0, frame.vs
								addr.near @a1, _gk_SCALAR
								invoke _ext_span_eq // advise:ignore alias-clobber
								if r0 ~= 0 then
									a0 = GLTF_TYPE_SCALAR
									mem32[dst + GltfAccessor.elem_comps] = a0
									goto .a_step
								end
								addr_stack @a0, frame.vs
								addr.near @a1, _gk_VEC2
								invoke _ext_span_eq // advise:ignore alias-clobber
								if r0 ~= 0 then
									a0 = GLTF_TYPE_VEC2
									mem32[dst + GltfAccessor.elem_comps] = a0
									goto .a_step
								end
								addr_stack @a0, frame.vs
								addr.near @a1, _gk_VEC3
								invoke _ext_span_eq // advise:ignore alias-clobber
								if r0 ~= 0 then
									a0 = GLTF_TYPE_VEC3
									mem32[dst + GltfAccessor.elem_comps] = a0
									goto .a_step
								end
								addr_stack @a0, frame.vs
								addr.near @a1, _gk_VEC4
								invoke _ext_span_eq // advise:ignore alias-clobber
								if r0 ~= 0 then
									a0 = GLTF_TYPE_VEC4
									mem32[dst + GltfAccessor.elem_comps] = a0
									goto .a_step
								end
								addr_stack @a0, frame.vs
								addr.near @a1, _gk_MAT4
								invoke _ext_span_eq // advise:ignore alias-clobber
								if r0 ~= 0 then
									a0 = GLTF_TYPE_MAT4
									mem32[dst + GltfAccessor.elem_comps] = a0
									goto .a_step
								end
								r0 = 0
								goto .done
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.a_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_accessors] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_meshes:
		do
			let cur @ abi.s0, ctx @ abi.s1, prim @ abi.s2, mcnt @ abi.s3, pcnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24], asp: u8[24], mfirst: u32), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				mcnt = 0
				pcnt = 0
				repeat
					a0 = mem64[ctx + _GltfExtCtx.bufs]
					a1 = mem32[a0 + GltfParseBuffers.meshes_cap]
					if mcnt >=u a1 then
						r0 = 0
						goto .done
					end
					mem32[stack + frame.mfirst] = pcnt
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_primitives
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.array_begin // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								if r1 == 0 then
									repeat
										a0 = mem64[ctx + _GltfExtCtx.bufs]
										a1 = mem32[a0 + GltfParseBuffers.prims_cap]
										if pcnt >=u a1 then
											r0 = 0
											goto .done
										end
										a0 = mem64[ctx + _GltfExtCtx.out_ext]
										prim = mem64[a0 + GltfExtAsset.prims]
										a0 := pcnt
										a1 = GltfExtPrim.SIZE
										a0 *= a1
										prim += a0
										a0 = -1
										mem32[prim + GltfExtPrim.attr_pos] = a0
										mem32[prim + GltfExtPrim.attr_nrm] = a0
										mem32[prim + GltfExtPrim.attr_uv0] = a0
										mem32[prim + GltfExtPrim.attr_col0] = a0
										mem32[prim + GltfExtPrim.attr_tangent] = a0
										mem32[prim + GltfExtPrim.attr_joints0] = a0
										mem32[prim + GltfExtPrim.attr_weights0] = a0
										mem32[prim + GltfExtPrim.indices] = a0
										mem32[prim + GltfExtPrim.material] = a0
										a0 = GLTF_MODE_TRIANGLES
										mem32[prim + GltfExtPrim.mode] = a0
										mem32[prim + GltfExtPrim.mesh_idx] = mcnt
										a0 = 0
										mem32[prim + GltfExtPrim._pad] = a0

										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.object_begin // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
										if r1 == 0 then
											repeat
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												addr_stack @a2, frame.sp
												invoke _ext_obj_key // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_attributes
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.object_begin // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													if r1 == 0 then
														repeat
															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															addr_stack @a2, frame.asp
															invoke _ext_obj_key // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0

															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															invoke json.read_u32 // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0
															// Temporarily save accessor index in _pad
															mem32[prim + GltfExtPrim._pad] = r1

															addr_stack @a0, frame.asp
															addr.near @a1, _gk_POSITION
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_pos] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_NORMAL
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_nrm] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_TEXCOORD_0
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_uv0] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_COLOR_0
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_col0] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_TANGENT
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_tangent] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_JOINTS_0
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_joints0] = a0
																goto .attr_step
															end
															addr_stack @a0, frame.asp
															addr.near @a1, _gk_WEIGHTS_0
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 = mem32[prim + GltfExtPrim._pad]
																mem32[prim + GltfExtPrim.attr_weights0] = a0
															end
															.attr_step:
															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															invoke json.object_step // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0
														until r1 == 0
													end
													a0 = 0
													mem32[prim + GltfExtPrim._pad] = a0
													goto .p_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_indices
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[prim + GltfExtPrim.indices] = r1
													goto .p_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_material
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[prim + GltfExtPrim.material] = r1
													goto .p_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_mode
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[prim + GltfExtPrim.mode] = r1
													goto .p_step
												end

												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.skip_value // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												.p_step:
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.object_step // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0
											until r1 == 0
										end
										pcnt += 1
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.array_step // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
									until r1 == 0
								end
								goto .m_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.m_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					a1 = mem64[a0 + GltfExtAsset.meshes]
					a0 := mcnt
					a0 <<= 3
					a1 += a0
					a0 = mem32[stack + frame.mfirst]
					mem32[a1 + GltfMesh.first_prim] = a0
					a2 := pcnt
					a2 -= a0
					mem32[a1 + GltfMesh.prim_count] = a2
					mcnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_meshes] = mcnt
				mem32[a0 + GltfExtAsset.num_prims] = pcnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_nodes:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.nodes_cap]
				// Pre-initialize parent = -1 for all node slots so forward children[] work in 1 pass
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				dst = mem64[a0 + GltfExtAsset.nodes]
				cnt = 0
				a1 = -1
				while cnt <u cap do
					a0 := cnt
					a0 <<= 7
					a0 += dst
					mem32[a0 + GltfNode.parent] = a1
					cnt += 1
				end

				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.nodes]
					a0 := cnt
					a0 <<= 7
					dst += a0
					// Default TRS (preserve parent!)
					a0 = -1
					mem32[dst + GltfNode.mesh] = a0
					a0 = 0
					mem32[dst + GltfNode.has_matrix] = a0
					mem32[dst + GltfNode.pad0] = a0
					mem32[dst + GltfNode.tx] = a0
					mem32[dst + GltfNode.ty] = a0
					mem32[dst + GltfNode.tz] = a0
					mem32[dst + GltfNode.pad1] = a0
					mem32[dst + GltfNode.rx] = a0
					mem32[dst + GltfNode.ry] = a0
					mem32[dst + GltfNode.rz] = a0
					a1 = _GLTF_F32_ONE_HI
					a1 <<= 16
					mem32[dst + GltfNode.rw] = a1
					mem32[dst + GltfNode.sx] = a1
					mem32[dst + GltfNode.sy] = a1
					mem32[dst + GltfNode.sz] = a1
					mem32[dst + GltfNode.pad2] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_mesh
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfNode.mesh] = r1
								goto .n_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_children
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.array_begin // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								if r1 == 0 then
									repeat
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.read_u32 // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
										if r1 <u cap then
											a0 = mem64[ctx + _GltfExtCtx.out_ext]
											a0 = mem64[a0 + GltfExtAsset.nodes]
											a2 := r1
											a2 <<= 7
											a0 += a2
											mem32[a0 + GltfNode.parent] = cnt
										end
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.array_step // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
									until r1 == 0
								end
								goto .n_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_translation
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								a2 := dst
								a2 += GltfNode.tx
								a3 = 3
								invoke _ext_read_f32_arr // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								goto .n_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_rotation
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								a2 := dst
								a2 += GltfNode.rx
								a3 = 4
								invoke _ext_read_f32_arr // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								goto .n_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_scale
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								a2 := dst
								a2 += GltfNode.sx
								a3 = 3
								invoke _ext_read_f32_arr // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								goto .n_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_matrix
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								a2 := dst
								a2 += GltfNode.matrix
								a3 = 16
								invoke _ext_read_f32_arr // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								a0 = 1
								mem32[dst + GltfNode.has_matrix] = a0
								goto .n_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.n_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_nodes] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_skins:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, scnt @ abi.s3, jcnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				scnt = 0
				jcnt = 0
				repeat
					a0 = mem64[ctx + _GltfExtCtx.bufs]
					a1 = mem32[a0 + GltfParseBuffers.skins_cap]
					if scnt >=u a1 then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.skins]
					a0 := scnt
					a0 <<= 4
					dst += a0
					a0 = -1
					mem32[dst + GltfSkin.inverse_bind_matrices] = a0
					mem32[dst + GltfSkin.skeleton] = a0
					mem32[dst + GltfSkin.first_joint] = jcnt
					a0 = 0
					mem32[dst + GltfSkin.joint_count] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_inverseBindMatrices
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSkin.inverse_bind_matrices] = r1
								goto .s_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_skeleton
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSkin.skeleton] = r1
								goto .s_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_joints
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								mem32[dst + GltfSkin.first_joint] = jcnt
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.array_begin // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								if r1 == 0 then
									repeat
										a0 = mem64[ctx + _GltfExtCtx.bufs]
										a1 = mem32[a0 + GltfParseBuffers.skin_joints_cap]
										if jcnt >=u a1 then
											r0 = 0
											goto .done
										end
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.read_u32 // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
										a0 = mem64[ctx + _GltfExtCtx.out_ext]
										a0 = mem64[a0 + GltfExtAsset.skin_joints]
										t0 := jcnt
										t0 <<= 2
										mem32[a0 + t0] = r1
										jcnt += 1
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.array_step // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
									until r1 == 0
								end
								a0 = mem32[dst + GltfSkin.first_joint]
								a1 := jcnt
								a1 -= a0
								mem32[dst + GltfSkin.joint_count] = a1
								goto .s_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.s_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					scnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_skins] = scnt
				mem32[a0 + GltfExtAsset.num_skin_joints] = jcnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_anims:
		do
			let cur @ abi.s0, ctx @ abi.s1, cur_obj @ abi.s2, acnt @ abi.s3, sub @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24], vs: u8[24], ccnt: u32, scnt: u32, anim_ptr: u64), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				acnt = 0
				a0 = 0
				mem32[stack + frame.ccnt] = a0
				mem32[stack + frame.scnt] = a0
				repeat
					a0 = mem64[ctx + _GltfExtCtx.bufs]
					a1 = mem32[a0 + GltfParseBuffers.anims_cap]
					if acnt >=u a1 then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					a0 = mem64[a0 + GltfExtAsset.animations]
					a1 := acnt
					a1 <<= 4
					a0 += a1
					mem64[stack + frame.anim_ptr] = a0
					a1 = mem32[stack + frame.ccnt]
					mem32[a0 + GltfAnimation.first_channel] = a1
					a1 = 0
					mem32[a0 + GltfAnimation.channel_count] = a1
					a1 = mem32[stack + frame.scnt]
					mem32[a0 + GltfAnimation.first_sampler] = a1
					a1 = 0
					mem32[a0 + GltfAnimation.sampler_count] = a1

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_channels
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 = mem64[stack + frame.anim_ptr]
								a1 = mem32[stack + frame.ccnt]
								mem32[a0 + GltfAnimation.first_channel] = a1
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.array_begin // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								if r1 == 0 then
									repeat
										sub = mem32[stack + frame.ccnt]
										a0 = mem64[ctx + _GltfExtCtx.bufs]
										a1 = mem32[a0 + GltfParseBuffers.anim_channels_cap]
										if sub >=u a1 then
											r0 = 0
											goto .done
										end
										a0 = mem64[ctx + _GltfExtCtx.out_ext]
										cur_obj = mem64[a0 + GltfExtAsset.anim_channels]
										a0 := sub
										a0 <<= 4
										cur_obj += a0
										a0 = 0
										mem32[cur_obj + GltfAnimChannel.sampler_idx] = a0
										mem32[cur_obj + GltfAnimChannel.target_path] = a0
										mem32[cur_obj + GltfAnimChannel._pad] = a0
										a0 = -1
										mem32[cur_obj + GltfAnimChannel.target_node] = a0

										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.object_begin // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
										if r1 == 0 then
											repeat
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												addr_stack @a2, frame.sp
												invoke _ext_obj_key // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_sampler
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[cur_obj + GltfAnimChannel.sampler_idx] = r1
													goto .ch_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_target
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.object_begin // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													if r1 == 0 then
														repeat
															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															addr_stack @a2, frame.vs
															invoke _ext_obj_key // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0

															addr_stack @a0, frame.vs
															addr.near @a1, _gk_node
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 := cur
																a1 = mem64[ctx + _GltfExtCtx.end_ptr]
																invoke json.read_u32 // advise:ignore alias-clobber
																if r0 == 0 then
																	r0 = 0
																	goto .done
																end
																cur := r0
																mem32[cur_obj + GltfAnimChannel.target_node] = r1
																goto .t_step
															end

															addr_stack @a0, frame.vs
															addr.near @a1, _gk_path
															invoke _ext_span_eq // advise:ignore alias-clobber
															if r0 ~= 0 then
																a0 := cur
																a1 = mem64[ctx + _GltfExtCtx.end_ptr]
																addr_stack @a2, frame.vs
																invoke _ext_scan_str // advise:ignore alias-clobber
																if r0 == 0 then
																	r0 = 0
																	goto .done
																end
																cur := r0
																addr_stack @a0, frame.vs
																addr.near @a1, _gk_translation
																invoke _ext_span_eq // advise:ignore alias-clobber
																if r0 ~= 0 then
																	a0 = GLTF_PATH_TRANSLATION
																	mem32[cur_obj + GltfAnimChannel.target_path] = a0
																	goto .t_step
																end
																addr_stack @a0, frame.vs
																addr.near @a1, _gk_rotation
																invoke _ext_span_eq // advise:ignore alias-clobber
																if r0 ~= 0 then
																	a0 = GLTF_PATH_ROTATION
																	mem32[cur_obj + GltfAnimChannel.target_path] = a0
																	goto .t_step
																end
																addr_stack @a0, frame.vs
																addr.near @a1, _gk_scale
																invoke _ext_span_eq // advise:ignore alias-clobber
																if r0 ~= 0 then
																	a0 = GLTF_PATH_SCALE
																	mem32[cur_obj + GltfAnimChannel.target_path] = a0
																	goto .t_step
																end
																a0 = GLTF_PATH_WEIGHTS
																mem32[cur_obj + GltfAnimChannel.target_path] = a0
																goto .t_step
															end

															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															invoke json.skip_value // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0

															.t_step:
															a0 := cur
															a1 = mem64[ctx + _GltfExtCtx.end_ptr]
															invoke json.object_step // advise:ignore alias-clobber
															if r0 == 0 then
																r0 = 0
																goto .done
															end
															cur := r0
														until r1 == 0
													end
													goto .ch_step
												end

												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.skip_value // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												.ch_step:
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.object_step // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0
											until r1 == 0
										end
										sub += 1
										mem32[stack + frame.ccnt] = sub
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.array_step // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
									until r1 == 0
								end
								a0 = mem64[stack + frame.anim_ptr]
								a1 = mem32[a0 + GltfAnimation.first_channel]
								a2 = mem32[stack + frame.ccnt]
								a2 -= a1
								mem32[a0 + GltfAnimation.channel_count] = a2
								goto .an_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_samplers
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 = mem64[stack + frame.anim_ptr]
								a1 = mem32[stack + frame.scnt]
								mem32[a0 + GltfAnimation.first_sampler] = a1
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.array_begin // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								if r1 == 0 then
									repeat
										sub = mem32[stack + frame.scnt]
										a0 = mem64[ctx + _GltfExtCtx.bufs]
										a1 = mem32[a0 + GltfParseBuffers.anim_samplers_cap]
										if sub >=u a1 then
											r0 = 0
											goto .done
										end
										a0 = mem64[ctx + _GltfExtCtx.out_ext]
										cur_obj = mem64[a0 + GltfExtAsset.anim_samplers]
										a0 := sub
										a0 <<= 4
										cur_obj += a0
										a0 = -1
										mem32[cur_obj + GltfAnimSampler.input_accessor] = a0
										mem32[cur_obj + GltfAnimSampler.output_accessor] = a0
										a0 = GLTF_INTERP_LINEAR
										mem32[cur_obj + GltfAnimSampler.interpolation] = a0
										a0 = 0
										mem32[cur_obj + GltfAnimSampler._pad] = a0

										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.object_begin // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
										if r1 == 0 then
											repeat
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												addr_stack @a2, frame.sp
												invoke _ext_obj_key // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_input
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[cur_obj + GltfAnimSampler.input_accessor] = r1
													goto .as_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_output
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													invoke json.read_u32 // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													mem32[cur_obj + GltfAnimSampler.output_accessor] = r1
													goto .as_step
												end

												addr_stack @a0, frame.sp
												addr.near @a1, _gk_interpolation
												invoke _ext_span_eq // advise:ignore alias-clobber
												if r0 ~= 0 then
													a0 := cur
													a1 = mem64[ctx + _GltfExtCtx.end_ptr]
													addr_stack @a2, frame.vs
													invoke _ext_scan_str // advise:ignore alias-clobber
													if r0 == 0 then
														r0 = 0
														goto .done
													end
													cur := r0
													addr_stack @a0, frame.vs
													addr.near @a1, _gk_STEP
													invoke _ext_span_eq // advise:ignore alias-clobber
													if r0 ~= 0 then
														a0 = GLTF_INTERP_STEP
														mem32[cur_obj + GltfAnimSampler.interpolation] = a0
														goto .as_step
													end
													addr_stack @a0, frame.vs
													addr.near @a1, _gk_CUBICSPLINE
													invoke _ext_span_eq // advise:ignore alias-clobber
													if r0 ~= 0 then
														a0 = GLTF_INTERP_CUBICSPLINE
														mem32[cur_obj + GltfAnimSampler.interpolation] = a0
														goto .as_step
													end
													a0 = GLTF_INTERP_LINEAR
													mem32[cur_obj + GltfAnimSampler.interpolation] = a0
													goto .as_step
												end

												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.skip_value // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0

												.as_step:
												a0 := cur
												a1 = mem64[ctx + _GltfExtCtx.end_ptr]
												invoke json.object_step // advise:ignore alias-clobber
												if r0 == 0 then
													r0 = 0
													goto .done
												end
												cur := r0
											until r1 == 0
										end
										sub += 1
										mem32[stack + frame.scnt] = sub
										a0 := cur
										a1 = mem64[ctx + _GltfExtCtx.end_ptr]
										invoke json.array_step // advise:ignore alias-clobber
										if r0 == 0 then
											r0 = 0
											goto .done
										end
										cur := r0
									until r1 == 0
								end
								a0 = mem64[stack + frame.anim_ptr]
								a1 = mem32[a0 + GltfAnimation.first_sampler]
								a2 = mem32[stack + frame.scnt]
								a2 -= a1
								mem32[a0 + GltfAnimation.sampler_count] = a2
								goto .an_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.an_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					acnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_animations] = acnt
				a1 = mem32[stack + frame.ccnt]
				mem32[a0 + GltfExtAsset.num_anim_channels] = a1
				a1 = mem32[stack + frame.scnt]
				mem32[a0 + GltfExtAsset.num_anim_samplers] = a1
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_textures:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.textures_cap]
				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.textures]
					a0 := cnt
					a0 <<= 3
					dst += a0
					a0 = -1
					mem32[dst + GltfTexture.sampler_idx] = a0
					mem32[dst + GltfTexture.source_idx] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_sampler
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfTexture.sampler_idx] = r1
								goto .tx_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_source
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfTexture.source_idx] = r1
								goto .tx_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.tx_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_textures] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_images:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24], vs: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.images_cap]
				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.images]
					a0 := cnt
					a1 = GltfImage.SIZE
					a0 *= a1
					dst += a0
					a0 = 0
					mem64[dst + 0] = a0
					mem64[dst + 8] = a0
					mem64[dst + 16] = a0
					a0 = -1
					mem32[dst + GltfImage.buffer_view] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_bufferView
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfImage.buffer_view] = r1
								goto .im_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_uri
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								addr_stack @a2, frame.vs
								invoke _ext_scan_str // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								a0 = mem64[stack + frame.vs + _GltfSpan.start]
								a1 = mem64[stack + frame.vs + _GltfSpan.stop]
								a1 -= a0
								a2 = mem64[ctx + _GltfExtCtx.json_ptr]
								a0 -= a2
								mem32[dst + GltfImage.uri_offset] = a0
								mem32[dst + GltfImage.uri_len] = a1
								goto .im_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_mimeType
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								addr_stack @a2, frame.vs
								invoke _ext_scan_str // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								a0 = mem64[stack + frame.vs + _GltfSpan.start]
								a1 = mem64[stack + frame.vs + _GltfSpan.stop]
								a1 -= a0
								a2 = mem64[ctx + _GltfExtCtx.json_ptr]
								a0 -= a2
								mem32[dst + GltfImage.mime_offset] = a0
								mem32[dst + GltfImage.mime_len] = a1
								goto .im_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.im_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_images] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	_ext_parse_samplers:
		do
			let cur @ abi.s0, ctx @ abi.s1, dst @ abi.s2, cap @ abi.s3, cnt @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp: u8[24]), align 16
				cur := a0
				ctx := a1
				a0 := cur
				a1 = mem64[ctx + _GltfExtCtx.end_ptr]
				invoke json.array_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 ~= 0 then
					r0 := cur
					goto .done
				end
				a0 = mem64[ctx + _GltfExtCtx.bufs]
				cap = mem32[a0 + GltfParseBuffers.samplers_cap]
				cnt = 0
				repeat
					if cnt >=u cap then
						r0 = 0
						goto .done
					end
					a0 = mem64[ctx + _GltfExtCtx.out_ext]
					dst = mem64[a0 + GltfExtAsset.samplers]
					a0 := cnt
					a0 <<= 4
					dst += a0
					a0 = 0
					mem32[dst + GltfSampler.mag_filter] = a0
					mem32[dst + GltfSampler.min_filter] = a0
					a0 = 10497
					mem32[dst + GltfSampler.wrap_s] = a0
					mem32[dst + GltfSampler.wrap_t] = a0

					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.object_begin // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
					if r1 == 0 then
						repeat
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							addr_stack @a2, frame.sp
							invoke _ext_obj_key // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_magFilter
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSampler.mag_filter] = r1
								goto .sm_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_minFilter
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSampler.min_filter] = r1
								goto .sm_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_wrapS
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSampler.wrap_s] = r1
								goto .sm_step
							end

							addr_stack @a0, frame.sp
							addr.near @a1, _gk_wrapT
							invoke _ext_span_eq // advise:ignore alias-clobber
							if r0 ~= 0 then
								a0 := cur
								a1 = mem64[ctx + _GltfExtCtx.end_ptr]
								invoke json.read_u32 // advise:ignore alias-clobber
								if r0 == 0 then
									r0 = 0
									goto .done
								end
								cur := r0
								mem32[dst + GltfSampler.wrap_t] = r1
								goto .sm_step
							end

							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.skip_value // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0

							.sm_step:
							a0 := cur
							a1 = mem64[ctx + _GltfExtCtx.end_ptr]
							invoke json.object_step // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
						until r1 == 0
					end
					cnt += 1
					a0 := cur
					a1 = mem64[ctx + _GltfExtCtx.end_ptr]
					invoke json.array_step // advise:ignore alias-clobber
					if r0 == 0 then
						r0 = 0
						goto .done
					end
					cur := r0
				until r1 == 0
				a0 = mem64[ctx + _GltfExtCtx.out_ext]
				mem32[a0 + GltfExtAsset.num_samplers] = cnt
				r0 := cur
				.done:
			end
			ret
		end

	parse_ext:
		do
			let cur @ abi.s0, endp @ abi.s1, oext @ abi.s2, bufs @ abi.s3, i @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ctx: u8[32], sp: u8[24]), align 16
				cur := a0
				endp := a0
				endp += a1
				oext := a2
				bufs := a3
				if cur == 0 then
					r0 = 0
					goto .done
				end
				if oext == 0 then
					r0 = 0
					goto .done
				end
				if bufs == 0 then
					r0 = 0
					goto .done
				end
				// Zero out_ext and copy buffer pointers
				i = 0
				a0 = 0
				while i <u GltfExtAsset.SIZE do
					mem64[oext + i] = a0
					i += 8
				end
				a0 = mem64[bufs + GltfParseBuffers.views_ptr]
				mem64[oext + GltfExtAsset.views] = a0
				a0 = mem64[bufs + GltfParseBuffers.accessors_ptr]
				mem64[oext + GltfExtAsset.accessors] = a0
				a0 = mem64[bufs + GltfParseBuffers.meshes_ptr]
				mem64[oext + GltfExtAsset.meshes] = a0
				a0 = mem64[bufs + GltfParseBuffers.prims_ptr]
				mem64[oext + GltfExtAsset.prims] = a0
				a0 = mem64[bufs + GltfParseBuffers.nodes_ptr]
				mem64[oext + GltfExtAsset.nodes] = a0
				a0 = mem64[bufs + GltfParseBuffers.skins_ptr]
				mem64[oext + GltfExtAsset.skins] = a0
				a0 = mem64[bufs + GltfParseBuffers.skin_joints_ptr]
				mem64[oext + GltfExtAsset.skin_joints] = a0
				a0 = mem64[bufs + GltfParseBuffers.anims_ptr]
				mem64[oext + GltfExtAsset.animations] = a0
				a0 = mem64[bufs + GltfParseBuffers.anim_channels_ptr]
				mem64[oext + GltfExtAsset.anim_channels] = a0
				a0 = mem64[bufs + GltfParseBuffers.anim_samplers_ptr]
				mem64[oext + GltfExtAsset.anim_samplers] = a0
				a0 = mem64[bufs + GltfParseBuffers.textures_ptr]
				mem64[oext + GltfExtAsset.textures] = a0
				a0 = mem64[bufs + GltfParseBuffers.images_ptr]
				mem64[oext + GltfExtAsset.images] = a0
				a0 = mem64[bufs + GltfParseBuffers.samplers_ptr]
				mem64[oext + GltfExtAsset.samplers] = a0

				mem64[stack + frame.ctx + _GltfExtCtx.json_ptr] = cur
				mem64[stack + frame.ctx + _GltfExtCtx.end_ptr] = endp
				mem64[stack + frame.ctx + _GltfExtCtx.out_ext] = oext
				mem64[stack + frame.ctx + _GltfExtCtx.bufs] = bufs

				a0 := cur
				a1 := endp
				invoke json.object_begin // advise:ignore alias-clobber
				if r0 == 0 then
					r0 = 0
					goto .done
				end
				cur := r0
				if r1 == 0 then
					repeat
						a0 := cur
						a1 := endp
						addr_stack @a2, frame.sp
						invoke _ext_obj_key // advise:ignore alias-clobber
						if r0 == 0 then
							r0 = 0
							goto .done
						end
						cur := r0

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_bufferViews
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_views // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_accessors
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_accessors // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_meshes
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_meshes // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_nodes
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_nodes // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_skins
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_skins // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_animations
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_anims // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_textures
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_textures // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_images
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_images // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						addr_stack @a0, frame.sp
						addr.near @a1, _gk_samplers
						invoke _ext_span_eq // advise:ignore alias-clobber
						if r0 ~= 0 then
							a0 := cur
							addr_stack @a1, frame.ctx
							invoke _ext_parse_samplers // advise:ignore alias-clobber
							if r0 == 0 then
								r0 = 0
								goto .done
							end
							cur := r0
							goto .top_step
						end

						a0 := cur
						a1 := endp
						invoke json.skip_value // advise:ignore alias-clobber
						if r0 == 0 then
							r0 = 0
							goto .done
						end
						cur := r0

						.top_step:
						a0 := cur
						a1 := endp
						invoke json.object_step // advise:ignore alias-clobber
						if r0 == 0 then
							r0 = 0
							goto .done
						end
						cur := r0
					until r1 == 0
				end
				r0 = 1
				.done:
			end
			ret
		end

	sample_animation:
		do
			let panim @ abi.s0, bptr @ abi.s1, blen @ abi.s2, peval @ abi.s3, chi @ abi.s4
			let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, t0 @ abi.t0, r0 @ abi.ret0
			frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(in_base: u64, out_base: u64, in_stride: u64, out_stride: u64, nkeys: u32, ncomp: u32, interp: u32, tpath: u32, tnode: u32, kidx: u32, dt: u32, sval: u32, h00: u32, h10: u32, h01: u32, h11: u32, q0: u32[4], q1: u32[4], res: u32[4], acc: u32, c: u32), align 16
				panim := a0
				bptr := a1
				blen := a2
				peval := a3
				if panim == 0 then
					r0 = 0
					goto .done
				end
				if peval == 0 then
					r0 = 0
					goto .done
				end
				chi = 0
				a0 = mem32[panim + GltfAnimation.channel_count]
				while chi <u a0 do
					// Look up channel
					a0 = mem64[peval + GltfAnimEval.asset]
					a1 = mem64[a0 + GltfExtAsset.anim_channels]
					a2 = mem32[panim + GltfAnimation.first_channel]
					a2 += chi
					a2 <<= 4
					a1 += a2
					a2 = mem32[a1 + GltfAnimChannel.target_node]
					a3 = mem32[peval + GltfAnimEval.node_count]
					if a2 >=u a3 then
						goto .next_ch
					end
					mem32[stack + frame.tnode] = a2
					a2 = mem32[a1 + GltfAnimChannel.target_path]
					if a2 == GLTF_PATH_WEIGHTS then
						goto .next_ch
					end
					mem32[stack + frame.tpath] = a2
					if a2 == GLTF_PATH_ROTATION then
						a3 = 4
					else
						a3 = 3
					end
					mem32[stack + frame.ncomp] = a3

					// Look up sampler
					a2 = mem32[a1 + GltfAnimChannel.sampler_idx]
					a3 = mem32[panim + GltfAnimation.sampler_count]
					if a2 >=u a3 then
						r0 = 0
						goto .done
					end
					a3 = mem32[panim + GltfAnimation.first_sampler]
					a2 += a3
					a2 <<= 4
					a1 = mem64[a0 + GltfExtAsset.anim_samplers]
					a1 += a2
					a2 = mem32[a1 + GltfAnimSampler.interpolation]
					mem32[stack + frame.interp] = a2

					// Resolve input accessor (timestamps, SCALAR f32)
					a2 = mem32[a1 + GltfAnimSampler.input_accessor]
					a3 = mem32[a0 + GltfExtAsset.num_accessors]
					if a2 >=u a3 then
						r0 = 0
						goto .done
					end
					a3 = GltfAccessor.SIZE
					a2 *= a3
					a3 = mem64[a0 + GltfExtAsset.accessors]
					a2 += a3
					a3 = mem32[a2 + GltfAccessor.comp_type]
					t0 = GLTF_COMP_F32
					if a3 ~= t0 then
						r0 = 0
						goto .done
					end
					a3 = mem32[a2 + GltfAccessor.count]
					if a3 == 0 then
						r0 = 0
						goto .done
					end
					mem32[stack + frame.nkeys] = a3
					a3 = mem32[a2 + GltfAccessor.buffer_view]
					// Check buffer_view < num_views
					t0 = mem32[a0 + GltfExtAsset.num_views]
					if a3 >=u t0 then
						r0 = 0
						goto .done
					end
					a3 <<= 4
					t0 = mem64[a0 + GltfExtAsset.views]
					a3 += t0
					t0 = mem32[a3 + GltfBufferView.byte_stride]
					if t0 == 0 then
						t0 = 4
					end
					mem64[stack + frame.in_stride] = t0
					// Byte offset = view.byte_offset + acc.byte_offset
					a3 = mem32[a3 + GltfBufferView.byte_offset]
					a2 = mem32[a2 + GltfAccessor.byte_offset]
					a3 += a2
					// Bounds check: offset + (nkeys - 1) * in_stride + 4 <= blen
					a2 = mem32[stack + frame.nkeys]
					a2 -= 1
					a2 *= t0
					a2 += a3
					a2 += 4
					if a2 >u blen then
						r0 = 0
						goto .done
					end
					a3 += bptr
					mem64[stack + frame.in_base] = a3

					// Resolve output accessor
					a2 = mem32[a1 + GltfAnimSampler.output_accessor]
					a3 = mem32[a0 + GltfExtAsset.num_accessors]
					if a2 >=u a3 then
						r0 = 0
						goto .done
					end
					a3 = GltfAccessor.SIZE
					a2 *= a3
					a3 = mem64[a0 + GltfExtAsset.accessors]
					a2 += a3
					a3 = mem32[a2 + GltfAccessor.comp_type]
					t0 = GLTF_COMP_F32
					if a3 ~= t0 then
						r0 = 0
						goto .done
					end
					a3 = mem32[a2 + GltfAccessor.elem_comps]
					t0 = mem32[stack + frame.ncomp]
					if a3 ~= t0 then
						r0 = 0
						goto .done
					end
					// Needed output count
					a3 = mem32[stack + frame.nkeys]
					t0 = mem32[stack + frame.interp]
					if t0 == GLTF_INTERP_CUBICSPLINE then
						t0 = 3
						a3 *= t0
					end
					t0 = mem32[a2 + GltfAccessor.count]
					if t0 <u a3 then
						r0 = 0
						goto .done
					end
					a3 = mem32[a2 + GltfAccessor.buffer_view]
					t0 = mem32[a0 + GltfExtAsset.num_views]
					if a3 >=u t0 then
						r0 = 0
						goto .done
					end
					a3 <<= 4
					t0 = mem64[a0 + GltfExtAsset.views]
					a3 += t0
					t0 = mem32[a3 + GltfBufferView.byte_stride]
					if t0 == 0 then
						t0 = mem32[stack + frame.ncomp]
						t0 <<= 2
					end
					mem64[stack + frame.out_stride] = t0
					a3 = mem32[a3 + GltfBufferView.byte_offset]
					a2 = mem32[a2 + GltfAccessor.byte_offset]
					a3 += a2
					// Bounds check output
					a2 = mem32[stack + frame.nkeys]
					a1 = mem32[stack + frame.interp]
					if a1 == GLTF_INTERP_CUBICSPLINE then
						a1 = 3
						a2 *= a1
					end
					a2 -= 1
					a2 *= t0
					a2 += a3
					a1 = mem32[stack + frame.ncomp]
					a1 <<= 2
					a2 += a1
					if a2 >u blen then
						r0 = 0
						goto .done
					end
					a3 += bptr
					mem64[stack + frame.out_base] = a3

					// Check clamping: t <= times[0] or nkeys == 1
					a0 = mem32[stack + frame.nkeys]
					if a0 == 1 then
						a0 = 0
						goto .clamp_k
					end
					a1 = mem64[stack + frame.in_base]
					a0 = mem32[a1 + 0]
					a1 = mem32[peval + GltfAnimEval.time_bits]
					invoke _gf32_lt // advise:ignore alias-clobber
					if r0 == 0 then
						a0 = 0
						goto .clamp_k
					end
					// Check t >= times[nkeys - 1]
					a0 = mem32[stack + frame.nkeys]
					a0 -= 1
					a1 = mem64[stack + frame.in_stride]
					a0 *= a1
					a1 = mem64[stack + frame.in_base]
					a1 = mem32[a1 + a0]
					a0 = mem32[peval + GltfAnimEval.time_bits]
					invoke _gf32_lt // advise:ignore alias-clobber
					if r0 == 0 then
						a0 = mem32[stack + frame.nkeys]
						a0 -= 1
						goto .clamp_k
					end

					// Find k such that times[k] <= t < times[k+1]
					a0 = 0
					mem32[stack + frame.kidx] = a0
					a1 = mem32[stack + frame.nkeys]
					a1 -= 2
					while a0 <u a1 do
						a0 += 1
						a1 = mem64[stack + frame.in_stride]
						a0 *= a1
						a1 = mem64[stack + frame.in_base]
						a1 = mem32[a1 + a0]
						a0 = mem32[peval + GltfAnimEval.time_bits]
						invoke _gf32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							break
						end
						a0 = mem32[stack + frame.kidx]
						a0 += 1
						mem32[stack + frame.kidx] = a0
						a1 = mem32[stack + frame.nkeys]
						a1 -= 2
					end

					// STEP interpolation
					a0 = mem32[stack + frame.interp]
					if a0 == GLTF_INTERP_STEP then
						a0 = mem32[stack + frame.kidx]
						goto .clamp_k
					end

					// Compute dt = times[k+1] - times[k], s = (t - times[k]) / dt
					a2 = mem32[stack + frame.kidx]
					a3 = mem64[stack + frame.in_stride]
					a2 *= a3
					a3 = mem64[stack + frame.in_base]
					a2 += a3
					a1 = mem32[a2 + 0]
					a3 = mem64[stack + frame.in_stride]
					a0 = mem32[a2 + a3]
					invoke _gf32_sub // advise:ignore alias-clobber
					mem32[stack + frame.dt] = r0

					// Guard duplicate timestamps (dt == 0) -> u = 0.0 without div0
					a0 := r0
					a0 <<= 33
					a0 >>= 33
					if a0 == 0 then
						a0 = 0
						mem32[stack + frame.sval] = a0
					else
						a2 = mem32[stack + frame.kidx]
						a3 = mem64[stack + frame.in_stride]
						a2 *= a3
						a3 = mem64[stack + frame.in_base]
						a1 = mem32[a3 + a2]
						a0 = mem32[peval + GltfAnimEval.time_bits]
						invoke _gf32_sub // advise:ignore alias-clobber
						a0 := r0
						a1 = mem32[stack + frame.dt]
						invoke _gf32_div // advise:ignore alias-clobber
						mem32[stack + frame.sval] = r0
					end

					a0 = mem32[stack + frame.interp]
					if a0 == GLTF_INTERP_CUBICSPLINE then
						goto .do_cubic
					end

					// LINEAR interpolation: load q0 = out[k], q1 = out[k+1]
					a0 = mem32[stack + frame.kidx]
					a1 = mem64[stack + frame.out_stride]
					a0 *= a1
					a2 = mem64[stack + frame.out_base]
					a0 += a2
					a1 += a0
					a2 = 0
					a3 = mem32[stack + frame.ncomp]
					a3 <<= 2
					while a2 <u a3 do
						t0 = mem32[a0 + a2]
						addr_stack @a3, frame.q0
						mem32[a3 + a2] = t0
						t0 = mem32[a1 + a2]
						addr_stack @a3, frame.q1
						mem32[a3 + a2] = t0
						a2 += 4
						a3 = mem32[stack + frame.ncomp]
						a3 <<= 2
					end

					// For ROTATION: shortest-path hemisphere flip if dot(q0, q1) < 0
					a0 = mem32[stack + frame.tpath]
					if a0 == GLTF_PATH_ROTATION then
						a0 = 0
						mem32[stack + frame.acc] = a0
						mem32[stack + frame.c] = a0
						a2 = 0
						while a2 <u 16 do
							addr_stack @a0, frame.q0
							a0 = mem32[a0 + a2]
							addr_stack @a1, frame.q1
							a1 = mem32[a1 + a2]
							invoke _gf32_mul // advise:ignore alias-clobber
							a1 := r0
							a0 = mem32[stack + frame.acc]
							invoke _gf32_add // advise:ignore alias-clobber
							mem32[stack + frame.acc] = r0
							a2 = mem32[stack + frame.c]
							a2 += 4
							mem32[stack + frame.c] = a2
						end
						a0 = mem32[stack + frame.acc]
						a1 = _GLTF_F32_ZERO
						invoke _gf32_lt // advise:ignore alias-clobber
						if r0 ~= 0 then
							a2 = 0
							a1 = _GLTF_F32_SIGN_HI
							a1 <<= 16
							addr_stack @a3, frame.q1
							while a2 <u 16 do
								a0 = mem32[a3 + a2]
								a0 ^= a1
								mem32[a3 + a2] = a0
								a2 += 4
							end
						end
					end

					// res[c] = q0[c] + s * (q1[c] - q0[c])
					a0 = 0
					mem32[stack + frame.c] = a0
					a2 = 0
					a3 = mem32[stack + frame.ncomp]
					a3 <<= 2
					while a2 <u a3 do
						addr_stack @a0, frame.q1
						a0 = mem32[a0 + a2]
						addr_stack @a1, frame.q0
						a1 = mem32[a1 + a2]
						invoke _gf32_sub // advise:ignore alias-clobber
						a0 := r0
						a1 = mem32[stack + frame.sval]
						invoke _gf32_mul // advise:ignore alias-clobber
						a1 := r0
						a2 = mem32[stack + frame.c]
						addr_stack @a0, frame.q0
						a0 = mem32[a0 + a2]
						invoke _gf32_add // advise:ignore alias-clobber
						a2 = mem32[stack + frame.c]
						addr_stack @a1, frame.res
						mem32[a1 + a2] = r0
						a2 += 4
						mem32[stack + frame.c] = a2
						a3 = mem32[stack + frame.ncomp]
						a3 <<= 2
					end
					goto .maybe_norm

					.do_cubic:
					// Hermite basis: s2 = s*s, s3 = s2*s
					a0 = mem32[stack + frame.sval]
					a1 := a0
					invoke _gf32_mul // advise:ignore alias-clobber
					mem32[stack + frame.h01] = r0 // temp s2
					a0 := r0
					a1 = mem32[stack + frame.sval]
					invoke _gf32_mul // advise:ignore alias-clobber
					mem32[stack + frame.h11] = r0 // temp s3

					// h00 = 2*s3 - 3*s2 + 1
					a0 = _GLTF_F32_TWO_HI
					a0 <<= 16
					a1 = mem32[stack + frame.h11]
					invoke _gf32_mul // advise:ignore alias-clobber
					mem32[stack + frame.acc] = r0
					a0 = _GLTF_F32_THREE_HI
					a0 <<= 16
					a1 = mem32[stack + frame.h01]
					invoke _gf32_mul // advise:ignore alias-clobber
					a1 := r0
					a0 = mem32[stack + frame.acc]
					invoke _gf32_sub // advise:ignore alias-clobber
					a0 := r0
					a1 = _GLTF_F32_ONE_HI
					a1 <<= 16
					invoke _gf32_add // advise:ignore alias-clobber
					mem32[stack + frame.h00] = r0

					// h10 = (s3 - 2*s2 + s) * dt
					a0 = _GLTF_F32_TWO_HI
					a0 <<= 16
					a1 = mem32[stack + frame.h01]
					invoke _gf32_mul // advise:ignore alias-clobber
					a1 := r0
					a0 = mem32[stack + frame.h11]
					invoke _gf32_sub // advise:ignore alias-clobber
					a0 := r0
					a1 = mem32[stack + frame.sval]
					invoke _gf32_add // advise:ignore alias-clobber
					a0 := r0
					a1 = mem32[stack + frame.dt]
					invoke _gf32_mul // advise:ignore alias-clobber
					mem32[stack + frame.h10] = r0

					// h01_final = -2*s3 + 3*s2 = 1 - h00
					a0 = _GLTF_F32_ONE_HI
					a0 <<= 16
					a1 = mem32[stack + frame.h00]
					invoke _gf32_sub // advise:ignore alias-clobber
					mem32[stack + frame.acc] = r0

					// h11_final = (s3 - s2) * dt
					a0 = mem32[stack + frame.h11]
					a1 = mem32[stack + frame.h01]
					invoke _gf32_sub // advise:ignore alias-clobber
					a0 := r0
					a1 = mem32[stack + frame.dt]
					invoke _gf32_mul // advise:ignore alias-clobber
					mem32[stack + frame.h11] = r0
					a0 = mem32[stack + frame.acc]
					mem32[stack + frame.h01] = a0

					// Evaluate p(t) = h00*v_k + h10*b_k + h01*v_{k+1} + h11*a_{k+1}
					a0 = 0
					mem32[stack + frame.c] = a0
					a2 = 0
					a3 = mem32[stack + frame.ncomp]
					a3 <<= 2
					while a2 <u a3 do
						// vk at 3*k + 1
						a0 = mem32[stack + frame.kidx]
						a1 = 3
						a0 *= a1
						a0 += 1
						a1 = mem64[stack + frame.out_stride]
						a0 *= a1
						a3 = mem64[stack + frame.out_base]
						a0 += a3
						a0 = mem32[a0 + a2]
						a1 = mem32[stack + frame.h00]
						invoke _gf32_mul // advise:ignore alias-clobber
						mem32[stack + frame.acc] = r0

						// bk at 3*k + 2
						a2 = mem32[stack + frame.c]
						a0 = mem32[stack + frame.kidx]
						a1 = 3
						a0 *= a1
						a0 += 2
						a1 = mem64[stack + frame.out_stride]
						a0 *= a1
						a3 = mem64[stack + frame.out_base]
						a0 += a3
						a0 = mem32[a0 + a2]
						a1 = mem32[stack + frame.h10]
						invoke _gf32_mul // advise:ignore alias-clobber
						a1 := r0
						a0 = mem32[stack + frame.acc]
						invoke _gf32_add // advise:ignore alias-clobber
						mem32[stack + frame.acc] = r0

						// a_{k+1} at 3*(k+1) + 0
						a2 = mem32[stack + frame.c]
						a0 = mem32[stack + frame.kidx]
						a0 += 1
						a1 = 3
						a0 *= a1
						a1 = mem64[stack + frame.out_stride]
						a0 *= a1
						a3 = mem64[stack + frame.out_base]
						a0 += a3
						a0 = mem32[a0 + a2]
						a1 = mem32[stack + frame.h11]
						invoke _gf32_mul // advise:ignore alias-clobber
						a1 := r0
						a0 = mem32[stack + frame.acc]
						invoke _gf32_add // advise:ignore alias-clobber
						mem32[stack + frame.acc] = r0

						// v_{k+1} at 3*(k+1) + 1
						a2 = mem32[stack + frame.c]
						a0 = mem32[stack + frame.kidx]
						a0 += 1
						a1 = 3
						a0 *= a1
						a0 += 1
						a1 = mem64[stack + frame.out_stride]
						a0 *= a1
						a3 = mem64[stack + frame.out_base]
						a0 += a3
						a0 = mem32[a0 + a2]
						a1 = mem32[stack + frame.h01]
						invoke _gf32_mul // advise:ignore alias-clobber
						a1 := r0
						a0 = mem32[stack + frame.acc]
						invoke _gf32_add // advise:ignore alias-clobber
						a2 = mem32[stack + frame.c]
						addr_stack @a1, frame.res
						mem32[a1 + a2] = r0
						a2 += 4
						mem32[stack + frame.c] = a2
						a3 = mem32[stack + frame.ncomp]
						a3 <<= 2
					end
					goto .maybe_norm

					.clamp_k:
					// a0 = keyframe index k
					a1 = mem32[stack + frame.interp]
					if a1 == GLTF_INTERP_CUBICSPLINE then
						a1 = 3
						a0 *= a1
						a0 += 1
					end
					a1 = mem64[stack + frame.out_stride]
					a0 *= a1
					a1 = mem64[stack + frame.out_base]
					a0 += a1
					a2 = 0
					a3 = mem32[stack + frame.ncomp]
					a3 <<= 2
					addr_stack @a1, frame.res
					while a2 <u a3 do
						t0 = mem32[a0 + a2]
						mem32[a1 + a2] = t0
						a2 += 4
					end

					.maybe_norm:
					// Normalize rotation quaternion
					a0 = mem32[stack + frame.tpath]
					if a0 == GLTF_PATH_ROTATION then
						a0 = 0
						mem32[stack + frame.acc] = a0
						mem32[stack + frame.c] = a0
						a2 = 0
						while a2 <u 16 do
							addr_stack @a0, frame.res
							a0 = mem32[a0 + a2]
							a1 := a0
							invoke _gf32_mul // advise:ignore alias-clobber
							a1 := r0
							a0 = mem32[stack + frame.acc]
							invoke _gf32_add // advise:ignore alias-clobber
							mem32[stack + frame.acc] = r0
							a2 = mem32[stack + frame.c]
							a2 += 4
							mem32[stack + frame.c] = a2
						end
						a0 = mem32[stack + frame.acc]
						invoke _gf32_sqrt
						mem32[stack + frame.acc] = r0
						a0 := r0
						a1 = _GLTF_F32_EPS12_HI
						a1 <<= 16
						invoke _gf32_lt // advise:ignore alias-clobber
						if r0 == 0 then
							a0 = _GLTF_F32_ONE_HI
							a0 <<= 16
							a1 = mem32[stack + frame.acc]
							invoke _gf32_div // advise:ignore alias-clobber
							mem32[stack + frame.acc] = r0
							a0 = 0
							mem32[stack + frame.c] = a0
							a2 = 0
							while a2 <u 16 do
								addr_stack @a0, frame.res
								a0 = mem32[a0 + a2]
								a1 = mem32[stack + frame.acc]
								invoke _gf32_mul // advise:ignore alias-clobber
								a2 = mem32[stack + frame.c]
								addr_stack @a1, frame.res
								mem32[a1 + a2] = r0
								a2 += 4
								mem32[stack + frame.c] = a2
							end
						end
					end

					// Write res into eval.out_trs[tnode]
					a0 = mem32[stack + frame.tnode]
					a0 <<= 7
					a1 = mem64[peval + GltfAnimEval.out_trs]
					a0 += a1
					a2 = mem32[stack + frame.tpath]
					if a2 == GLTF_PATH_TRANSLATION then
						a0 += GltfNode.tx
					elseif a2 == GLTF_PATH_ROTATION then
						a0 += GltfNode.rx
					else
						a0 += GltfNode.sx
					end
					a2 = 0
					a3 = mem32[stack + frame.ncomp]
					a3 <<= 2
					addr_stack @a1, frame.res
					while a2 <u a3 do
						t0 = mem32[a1 + a2]
						mem32[a0 + a2] = t0
						a2 += 4
					end

					.next_ch:
					chi += 1
					a0 = mem32[panim + GltfAnimation.channel_count]
				end
				r0 = 1
				.done:
			end
			ret
		end

	// NUL-terminated JSON key strings for parse_ext
	_gk_bufferViews:         byte "bufferViews", 0
	_gk_accessors:           byte "accessors", 0
	_gk_meshes:              byte "meshes", 0
	_gk_nodes:               byte "nodes", 0
	_gk_skins:               byte "skins", 0
	_gk_animations:          byte "animations", 0
	_gk_textures:            byte "textures", 0
	_gk_images:              byte "images", 0
	_gk_samplers:            byte "samplers", 0
	_gk_buffer:              byte "buffer", 0
	_gk_byteOffset:          byte "byteOffset", 0
	_gk_byteLength:          byte "byteLength", 0
	_gk_byteStride:          byte "byteStride", 0
	_gk_bufferView:          byte "bufferView", 0
	_gk_componentType:       byte "componentType", 0
	_gk_count:               byte "count", 0
	_gk_normalized:          byte "normalized", 0
	_gk_type:                byte "type", 0
	_gk_SCALAR:              byte "SCALAR", 0
	_gk_VEC2:                byte "VEC2", 0
	_gk_VEC3:                byte "VEC3", 0
	_gk_VEC4:                byte "VEC4", 0
	_gk_MAT4:                byte "MAT4", 0
	_gk_primitives:          byte "primitives", 0
	_gk_attributes:          byte "attributes", 0
	_gk_POSITION:            byte "POSITION", 0
	_gk_NORMAL:              byte "NORMAL", 0
	_gk_TEXCOORD_0:          byte "TEXCOORD_0", 0
	_gk_COLOR_0:             byte "COLOR_0", 0
	_gk_TANGENT:             byte "TANGENT", 0
	_gk_JOINTS_0:            byte "JOINTS_0", 0
	_gk_WEIGHTS_0:           byte "WEIGHTS_0", 0
	_gk_indices:             byte "indices", 0
	_gk_material:            byte "material", 0
	_gk_mode:                byte "mode", 0
	_gk_mesh:                byte "mesh", 0
	_gk_children:            byte "children", 0
	_gk_translation:         byte "translation", 0
	_gk_rotation:            byte "rotation", 0
	_gk_scale:               byte "scale", 0
	_gk_matrix:              byte "matrix", 0
	_gk_inverseBindMatrices: byte "inverseBindMatrices", 0
	_gk_skeleton:            byte "skeleton", 0
	_gk_joints:              byte "joints", 0
	_gk_channels:            byte "channels", 0
	_gk_sampler:             byte "sampler", 0
	_gk_target:              byte "target", 0
	_gk_node:                byte "node", 0
	_gk_path:                byte "path", 0
	_gk_input:               byte "input", 0
	_gk_output:              byte "output", 0
	_gk_interpolation:       byte "interpolation", 0
	_gk_STEP:                byte "STEP", 0
	_gk_CUBICSPLINE:         byte "CUBICSPLINE", 0
	_gk_source:              byte "source", 0
	_gk_uri:                 byte "uri", 0
	_gk_mimeType:            byte "mimeType", 0
	_gk_magFilter:           byte "magFilter", 0
	_gk_minFilter:           byte "minFilter", 0
	_gk_wrapS:               byte "wrapS", 0
	_gk_wrapT:               byte "wrapT", 0

	end

end
