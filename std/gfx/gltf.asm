// std/gfx/gltf.asm — Layer 0/1: Freestanding glTF 2.0 & GLB 2.0 Parser + Geometry Extractor (AArch64)
// Dependencies: Layer 1 only (std/gfx/material.asm, std/gfx/math3d.asm).
// Zero OS, zero heap allocation (caller-owned GltfAsset), 0 bytes emitted on import, preserves x18.
// All routines are contract-verified by kyogre advise --contracts.
//
// Supports:
//   - GLB 2.0 binary container (`gltf_parse_glb`: 12B header, JSON chunk, optional BIN chunk, skips unknown chunks)
//   - Standalone glTF 2.0 JSON + external binary slice (`gltf_parse_json`)
//   - bufferViews, accessors (u8/u16/u32/f32, SCALAR/VEC2/VEC3/VEC4/MAT4, byteStride, normalized)
//   - materials (pbrMetallicRoughness, emissiveFactor, normalTexture, alphaMode/Cutoff, doubleSided, KHR_materials_unlit)
//     populated directly into reusable 64-byte `mat.MaterialPbr` records!
//   - meshes (multi-primitive ranges) & primitives (POSITION, NORMAL, TEXCOORD_0, COLOR_0, indices, material, mode)
//   - nodes (mesh, parent hierarchy via children[], TRS T*R*S or column-major matrix, cycle/multi-parent rejection)
//   - Geometry extraction (`gltf_extract_primitive`) & direct Adreno 3D vertex baking (`gltf_bake_adreno_verts`)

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
GLTF_MAX_JSON_DEPTH = 32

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

if_arch aarch64

import "material.asm" as mat
import "math3d.asm" as m3d

// ============================================================================
// Machine-Checkable Contracts
// ============================================================================

contract json_skip_ws
    inputs    x0, x1
    outputs   x0
    clobbers  x2, flags
    stack_max 0
    stack_net 0
end

contract json_parse_string
    inputs    x0, x1
    outputs   x0, x1, x2
    clobbers  x3, x4, flags
    stack_max 0
    stack_net 0
end

contract json_skip_value
    inputs    x0, x1
    outputs   x0
    clobbers  x2..x7, flags
    stack_max 0
    stack_net 0
end

contract json_parse_bool
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x5, flags
    stack_max 0
    stack_net 0
end

contract json_parse_f32_array
    inputs    x0, x1, x2, x3, x4
    outputs   x0, x1
    clobbers  x2..x7, x9..x15, v0..v4, flags
    stack_max 64
    stack_net 0
end

contract json_parse_tex_index
    inputs    x0, x1
    outputs   x0, x1
    clobbers  x2..x7, x9, flags
    stack_max 48
    stack_net 0
end

contract gltf_parse_buffer_views
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 80
    stack_net 0
end

contract gltf_parse_accessors
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 80
    stack_net 0
end

contract gltf_parse_pbr_block
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 144
    stack_net 0
end

contract gltf_parse_materials
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 224
    stack_net 0
end

contract gltf_parse_prim_attrs
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 80
    stack_net 0
end

contract gltf_parse_meshes
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x12, flags
    stack_max 160
    stack_net 0
end

contract gltf_parse_nodes
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 144
    stack_net 0
end

contract gltf_validate_asset
    inputs    x0
    outputs   x0
    clobbers  x1..x7, x9..x15, flags
    stack_max 0
    stack_net 0
end

contract gltf_parse_json
    inputs    x0, x1, x2, x3, x4
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 304
    stack_net 0
end

contract gltf_parse_glb
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v4, flags
    stack_max 368
    stack_net 0
end

contract gltf_node_local_matrix
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x5, v0..v7, v16..v23, flags
    stack_max 0
    stack_net 0
end

contract gltf_node_world_matrix
    inputs    x0, x1, x2
    outputs   x0
    clobbers  x1..x7, x9..x11, v0..v7, v16..v23, flags
    stack_max 240
    stack_net 0
end

contract gltf_read_comp_f32
    inputs    x0, x1, x2
    outputs   v0
    clobbers  x1, x3, v1, flags
    stack_max 0
    stack_net 0
end

contract gltf_extract_primitive
    inputs    x0, x1, x2, x3, x4, x5, x6
    outputs   x0
    clobbers  x1..x7, x9..x15, v0..v3, flags
    stack_max 112
    stack_net 0
end

contract gltf_bake_adreno_verts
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
gltf_f32_consts:
    f32 0.0                 // [0]
    f32 1.0                 // [4]
    f32 2.0                 // [8]
    f32 0.00392156862745098 // [12] 1.0 / 255.0
    f32 1.52590218966964e-5 // [16] 1.0 / 65535.0
    f32 1e-6                // [20]

// JSON keyword strings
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
// json_skip_ws(x0=cur, x1=end) -> x0=next
json_skip_ws:
.lp:
    cmp x0, x1
    b.hs .done
    ldrb w2, [x0]
    cmp w2, ' '
    b.eq .adv
    cmp w2, 9
    b.eq .adv
    cmp w2, 10
    b.eq .adv
    cmp w2, 13
    b.ne .done
.adv:
    add x0, x0, 1
    b .lp
.done:
    ret

// json_parse_string(x0=cur, x1=end) -> x0=next (0 on fail), x1=str_start, x2=str_end
// Expects opening '"'; handles '\"' and '\\' escapes safely without reading past end.
json_parse_string:
    cmp x0, x1
    b.hs .fail
    ldrb w3, [x0]
    cmp w3, '"'
    b.ne .fail
    add x0, x0, 1
    mov x4, x0                          // str_start
.lp:
    cmp x0, x1
    b.hs .fail
    ldrb w3, [x0]
    cmp w3, '"'
    b.eq .ok
    cmp w3, '\\'
    b.ne .nx
    add x0, x0, 2                       // skip escape pair
    cmp x0, x1
    b.hi .fail
    b .lp
.nx:
    cmp w3, 0x20
    b.lo .fail                          // reject unescaped control char
    add x0, x0, 1
    b .lp
.ok:
    mov x2, x0                          // str_end
    add x0, x0, 1                       // past closing '"'
    mov x1, x4                          // str_start
    ret
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    ret

// json_skip_value(x0=cur, x1=end) -> x0=next (0 on fail)
// Iterative (zero recursion!) depth-bounded JSON value skipper (max depth GLTF_MAX_JSON_DEPTH).
json_skip_value:
    // Skip leading ws inline
.ws0:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0]
    cmp w2, ' '
    b.eq .ws0_a
    cmp w2, 9
    b.eq .ws0_a
    cmp w2, 10
    b.eq .ws0_a
    cmp w2, 13
    b.ne .start
.ws0_a:
    add x0, x0, 1
    b .ws0

.start:
    cmp w2, '{'
    b.eq .container
    cmp w2, '['
    b.eq .container
    cmp w2, '"'
    b.eq .str_only
    // Primitive token (number, true, false, null): scan until delimiter or ws
    mov x3, x0
.prim_lp:
    cmp x0, x1
    b.hs .prim_done
    ldrb w2, [x0]
    cmp w2, ','
    b.eq .prim_done
    cmp w2, '}'
    b.eq .prim_done
    cmp w2, ']'
    b.eq .prim_done
    cmp w2, ' '
    b.eq .prim_done
    cmp w2, 9
    b.eq .prim_done
    cmp w2, 10
    b.eq .prim_done
    cmp w2, 13
    b.eq .prim_done
    add x0, x0, 1
    b .prim_lp
.prim_done:
    cmp x0, x3
    b.eq .fail
    ret

.str_only:
    add x0, x0, 1
.so_lp:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0], 1
    cmp w2, '"'
    b.eq .so_ok
    cmp w2, '\\'
    b.ne .so_lp
    cmp x0, x1
    b.hs .fail
    add x0, x0, 1
    b .so_lp
.so_ok:
    ret

.container:
    mov w4, 0                           // depth = 0
.ct_lp:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0], 1
    cmp w2, '"'
    b.eq .ct_str
    cmp w2, '{'
    b.eq .ct_push
    cmp w2, '['
    b.eq .ct_push
    cmp w2, '}'
    b.eq .ct_pop
    cmp w2, ']'
    b.ne .ct_lp
.ct_pop:
    cbz w4, .fail
    sub w4, w4, 1
    cbz w4, .ct_done
    b .ct_lp
.ct_push:
    add w4, w4, 1
    cmp w4, GLTF_MAX_JSON_DEPTH
    b.hi .fail
    b .ct_lp
.ct_str:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0], 1
    cmp w2, '"'
    b.eq .ct_lp
    cmp w2, '\\'
    b.ne .ct_str
    cmp x0, x1
    b.hs .fail
    add x0, x0, 1
    b .ct_str
.ct_done:
    ret
.fail:
    mov x0, 0
    ret

// json_parse_bool(x0=cur, x1=end) -> x0=next (0 on fail), x1=0 or 1
json_parse_bool:
    // Skip ws inline
.ws:
    cmp x0, x1
    b.hs .fail
    ldrb w2, [x0]
    cmp w2, ' '
    b.eq .wsa
    cmp w2, 9
    b.eq .wsa
    cmp w2, 10
    b.eq .wsa
    cmp w2, 13
    b.ne .chk
.wsa:
    add x0, x0, 1
    b .ws
.chk:
    sub x3, x1, x0
    cmp w2, 't'
    b.ne .chk_f
    cmp x3, 4
    b.lo .fail
    ldrb w4, [x0, 1]
    cmp w4, 'r'
    b.ne .fail
    ldrb w4, [x0, 2]
    cmp w4, 'u'
    b.ne .fail
    ldrb w4, [x0, 3]
    cmp w4, 'e'
    b.ne .fail
    add x0, x0, 4
    mov x1, 1
    ret
.chk_f:
    cmp w2, 'f'
    b.ne .fail
    cmp x3, 5
    b.lo .fail
    ldrb w4, [x0, 1]
    cmp w4, 'a'
    b.ne .fail
    ldrb w4, [x0, 2]
    cmp w4, 'l'
    b.ne .fail
    ldrb w4, [x0, 3]
    cmp w4, 's'
    b.ne .fail
    ldrb w4, [x0, 4]
    cmp w4, 'e'
    b.ne .fail
    add x0, x0, 5
    mov x1, 0
    ret
.fail:
    mov x0, 0
    mov x1, 0
    ret

// json_parse_f32_array(x0=cur, x1=end, x2=dst_f32*, x3=min_cnt, x4=max_cnt) -> x0=next (0=fail), x1=cnt
json_parse_f32_array:
    frame save x30, x19..x24 align 16
        mov x19, x0                     // cur
        mov x20, x1                     // end
        mov x21, x2                     // dst
        mov x22, x3                     // min_cnt
        mov x23, x4                     // max_cnt
        mov x24, 0                      // cnt

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .close
    .lp:
        cmp x24, x23
        b.hs .fail
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_f32
        cbz x0, .fail
        str s0, [x21, x24, lsl 2]
        add x24, x24, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_end
        add x0, x19, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        b .lp
    .chk_end:
        cmp w2, ']'
        b.ne .fail
    .close:
        cmp x24, x22
        b.lo .fail
        add x0, x19, 1
        mov x1, x24
        b .done
    .fail:
        mov x0, 0
        mov x1, 0
    .done:
    end
    ret

// json_parse_tex_index(x0=cur, x1=end) -> x0=next (0=fail), x1=tex_idx (GLTF_NONE if missing)
// Parses glTF textureInfo object `{"index": N, ...}` skipping optional fields.
json_parse_tex_index:
    frame save x30, x19..x22 align 16
        mov x19, x0
        mov x20, x1
        movi x21, GLTF_NONE             // tex_idx

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .ok
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x22, x1                     // k_start
        mov x9,  x2                     // k_end
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x22
        mov x1, x9
        adr x2, js_index
        bl mat.mat_tok_eq
        cbz x0, .skip_v
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        cmp w1, -1
        b.eq .fail
        mov x19, x0
        mov w21, w1
        b .comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrace
        add x19, x19, 1
        b .lp
    .chk_rbrace:
        cmp w2, '}'
        b.ne .fail
    .ok:
        cmp w21, -1
        b.eq .fail                      // textureInfo requires "index"
        add x0, x19, 1
        mov x1, x21
        b .done
    .fail:
        mov x0, 0
        mov x1, 0
    .done:
    end
    ret

// gltf_parse_buffer_views(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
gltf_parse_buffer_views:
    frame save x30, x19..x25 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ok
    .arr_lp:
        ldr w22, [x21, GltfAsset.num_views]
        cmp w22, GLTF_MAX_VIEWS
        b.hs .fail
        add x23, x21, GltfAsset.views
        add x23, x23, x22, lsl 4        // &views[idx] (16B each)
        str wzr, [x23, GltfBufferView.buffer]
        str wzr, [x23, GltfBufferView.byte_offset]
        str wzr, [x23, GltfBufferView.byte_length]
        str wzr, [x23, GltfBufferView.byte_stride]

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .obj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .obj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x9, GltfBufferView.buffer
        mov x0, x24
        mov x1, x25
        adr x2, js_buffer
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfBufferView.byte_offset
        mov x0, x24
        mov x1, x25
        adr x2, js_byteOffset
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfBufferView.byte_length
        mov x0, x24
        mov x1, x25
        adr x2, js_byteLength
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfBufferView.byte_stride
        mov x0, x24
        mov x1, x25
        adr x2, js_byteStride
        bl mat.mat_tok_eq
        cbz x0, .skip_v
    .u32_field:
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        str w1, [x23, x9]
        mov x19, x0
        b .obj_comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .obj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .obj_rbrace
        add x19, x19, 1
        b .obj_lp
    .obj_rbrace:
        cmp w2, '}'
        b.ne .fail
    .obj_done:
        add x19, x19, 1
        add w22, w22, 1
        str w22, [x21, GltfAsset.num_views]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrack
        add x19, x19, 1
        b .arr_lp
    .chk_rbrack:
        cmp w2, ']'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_accessors(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
gltf_parse_accessors:
    frame save x30, x19..x25 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ok
    .arr_lp:
        ldr w22, [x21, GltfAsset.num_accessors]
        cmp w22, GLTF_MAX_ACCESSORS
        b.hs .fail
        add x23, x21, GltfAsset.accessors
        mov x4, GltfAccessor.SIZE
        madd x23, x22, x4, x23          // &accessors[idx] (24B each)
        movi w4, GLTF_NONE
        str w4,  [x23, GltfAccessor.buffer_view]
        str wzr, [x23, GltfAccessor.byte_offset]
        str wzr, [x23, GltfAccessor.comp_type]
        str wzr, [x23, GltfAccessor.count]
        str wzr, [x23, GltfAccessor.elem_comps]
        str wzr, [x23, GltfAccessor.normalized]

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .obj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .obj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        // Reject unsupported sparse accessors explicitly
        mov x0, x24
        mov x1, x25
        adr x2, js_sparse
        bl mat.mat_tok_eq
        cbnz x0, .fail

        mov x9, GltfAccessor.buffer_view
        mov x0, x24
        mov x1, x25
        adr x2, js_bufferView
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfAccessor.byte_offset
        mov x0, x24
        mov x1, x25
        adr x2, js_byteOffset
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfAccessor.comp_type
        mov x0, x24
        mov x1, x25
        adr x2, js_componentType
        bl mat.mat_tok_eq
        cbnz x0, .u32_field
        mov x9, GltfAccessor.count
        mov x0, x24
        mov x1, x25
        adr x2, js_count
        bl mat.mat_tok_eq
        cbnz x0, .u32_field

        // type: "SCALAR" | "VEC2" | "VEC3" | "VEC4" | "MAT4"
        mov x0, x24
        mov x1, x25
        adr x2, js_type
        bl mat.mat_tok_eq
        cbz x0, .chk_norm
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov w9, GLTF_TYPE_SCALAR
        mov x0, x24
        mov x1, x25
        adr x2, js_SCALAR
        bl mat.mat_tok_eq
        cbnz x0, .set_type
        mov w9, GLTF_TYPE_VEC2
        mov x0, x24
        mov x1, x25
        adr x2, js_VEC2
        bl mat.mat_tok_eq
        cbnz x0, .set_type
        mov w9, GLTF_TYPE_VEC3
        mov x0, x24
        mov x1, x25
        adr x2, js_VEC3
        bl mat.mat_tok_eq
        cbnz x0, .set_type
        mov w9, GLTF_TYPE_VEC4
        mov x0, x24
        mov x1, x25
        adr x2, js_VEC4
        bl mat.mat_tok_eq
        cbnz x0, .set_type
        mov w9, GLTF_TYPE_MAT4
        mov x0, x24
        mov x1, x25
        adr x2, js_MAT4
        bl mat.mat_tok_eq
        cbz x0, .fail
    .set_type:
        str w9, [x23, GltfAccessor.elem_comps]
        b .obj_comma

    .chk_norm:
        mov x0, x24
        mov x1, x25
        adr x2, js_normalized
        bl mat.mat_tok_eq
        cbz x0, .skip_v
        mov x0, x19
        mov x1, x20
        bl json_parse_bool
        cbz x0, .fail
        str w1, [x23, GltfAccessor.normalized]
        mov x19, x0
        b .obj_comma

    .u32_field:
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        str w1, [x23, x9]
        mov x19, x0
        b .obj_comma

    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .obj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .obj_rbrace
        add x19, x19, 1
        b .obj_lp
    .obj_rbrace:
        cmp w2, '}'
        b.ne .fail
    .obj_done:
        add x19, x19, 1
        add w22, w22, 1
        str w22, [x21, GltfAsset.num_accessors]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrack
        add x19, x19, 1
        b .arr_lp
    .chk_rbrack:
        cmp w2, ']'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_pbr_block(x0=cur, x1=end, x2=MaterialPbr*) -> x0=next (0=fail)
// Parses glTF `pbrMetallicRoughness` JSON object directly into MaterialPbr.
gltf_parse_pbr_block:
    frame save x30, x19..x23 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .ok
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x22, x1
        mov x23, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x22
        mov x1, x23
        adr x2, js_baseColorFactor
        bl mat.mat_tok_eq
        cbz x0, .chk_met
        mov x0, x19
        mov x1, x20
        add x2, x21, mat.MaterialPbr.base_r
        mov x3, 4
        mov x4, 4
        bl json_parse_f32_array
        cbz x0, .fail
        mov x19, x0
        b .comma
    .chk_met:
        mov x0, x22
        mov x1, x23
        adr x2, js_metallicFactor
        bl mat.mat_tok_eq
        cbz x0, .chk_rgh
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_f32
        cbz x0, .fail
        str s0, [x21, mat.MaterialPbr.metallic]
        mov x19, x0
        b .comma
    .chk_rgh:
        mov x0, x22
        mov x1, x23
        adr x2, js_roughnessFactor
        bl mat.mat_tok_eq
        cbz x0, .chk_btex
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_f32
        cbz x0, .fail
        str s0, [x21, mat.MaterialPbr.roughness]
        mov x19, x0
        b .comma
    .chk_btex:
        mov x0, x22
        mov x1, x23
        adr x2, js_baseColorTex
        bl mat.mat_tok_eq
        cbz x0, .chk_mrtex
        mov x0, x19
        mov x1, x20
        bl json_parse_tex_index
        cbz x0, .fail
        mov x19, x0
        cmp w1, -1
        b.eq .comma
        str w1, [x21, mat.MaterialPbr.base_color_tex]
        ldr w4, [x21, mat.MaterialPbr.flags]
        orr w4, w4, mat.MAT_FLAG_HAS_BASE_TEX
        str w4, [x21, mat.MaterialPbr.flags]
        b .comma
    .chk_mrtex:
        mov x0, x22
        mov x1, x23
        adr x2, js_mrTex
        bl mat.mat_tok_eq
        cbz x0, .skip_v
        mov x0, x19
        mov x1, x20
        bl json_parse_tex_index
        cbz x0, .fail
        mov x19, x0
        cmp w1, -1
        b.eq .comma
        str w1, [x21, mat.MaterialPbr.mr_tex]
        ldr w4, [x21, mat.MaterialPbr.flags]
        orr w4, w4, mat.MAT_FLAG_HAS_MR_TEX
        str w4, [x21, mat.MaterialPbr.flags]
        b .comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrace
        add x19, x19, 1
        b .lp
    .chk_rbrace:
        cmp w2, '}'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_materials(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
gltf_parse_materials:
    frame save x30, x19..x25 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ok
    .arr_lp:
        ldr w22, [x21, GltfAsset.num_materials]
        cmp w22, GLTF_MAX_MATERIALS
        b.hs .fail
        add x23, x21, GltfAsset.materials
        add x23, x23, x22, lsl 6        // &materials[idx] (64B MaterialPbr)
        mov x0, x23
        bl mat.mat_init_gltf_default

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .obj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .obj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x24
        mov x1, x25
        adr x2, js_pbrMR
        bl mat.mat_tok_eq
        cbz x0, .chk_em
        mov x0, x19
        mov x1, x20
        mov x2, x23
        bl gltf_parse_pbr_block
        cbz x0, .fail
        mov x19, x0
        b .obj_comma
    .chk_em:
        mov x0, x24
        mov x1, x25
        adr x2, js_emissiveFactor
        bl mat.mat_tok_eq
        cbz x0, .chk_nrm
        mov x0, x19
        mov x1, x20
        add x2, x23, mat.MaterialPbr.emissive_r
        mov x3, 3
        mov x4, 3
        bl json_parse_f32_array
        cbz x0, .fail
        mov x19, x0
        b .obj_comma
    .chk_nrm:
        mov x0, x24
        mov x1, x25
        adr x2, js_normalTex
        bl mat.mat_tok_eq
        cbz x0, .chk_amode
        mov x0, x19
        mov x1, x20
        bl json_parse_tex_index
        cbz x0, .fail
        mov x19, x0
        cmp w1, -1
        b.eq .obj_comma
        str w1, [x23, mat.MaterialPbr.normal_tex]
        ldr w4, [x23, mat.MaterialPbr.flags]
        orr w4, w4, mat.MAT_FLAG_HAS_NORMAL_TEX
        str w4, [x23, mat.MaterialPbr.flags]
        b .obj_comma
    .chk_amode:
        mov x0, x24
        mov x1, x25
        adr x2, js_alphaMode
        bl mat.mat_tok_eq
        cbz x0, .chk_acut
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov w9, mat.MAT_ALPHA_OPAQUE
        mov x0, x24
        mov x1, x25
        adr x2, js_OPAQUE
        bl mat.mat_tok_eq
        cbnz x0, .set_am
        mov w9, mat.MAT_ALPHA_MASK
        mov x0, x24
        mov x1, x25
        adr x2, js_MASK
        bl mat.mat_tok_eq
        cbnz x0, .set_am
        mov w9, mat.MAT_ALPHA_BLEND
        mov x0, x24
        mov x1, x25
        adr x2, js_BLEND
        bl mat.mat_tok_eq
        cbz x0, .fail
    .set_am:
        ldr w4, [x23, mat.MaterialPbr.flags]
        bic w4, w4, mat.MAT_FLAG_ALPHA_MASK
        orr w4, w4, w9, lsl mat.MAT_FLAG_ALPHA_SHIFT
        str w4, [x23, mat.MaterialPbr.flags]
        b .obj_comma
    .chk_acut:
        mov x0, x24
        mov x1, x25
        adr x2, js_alphaCutoff
        bl mat.mat_tok_eq
        cbz x0, .chk_ds
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_f32
        cbz x0, .fail
        str s0, [x23, mat.MaterialPbr.alpha_cutoff]
        mov x19, x0
        b .obj_comma
    .chk_ds:
        mov x0, x24
        mov x1, x25
        adr x2, js_doubleSided
        bl mat.mat_tok_eq
        cbz x0, .chk_ext
        mov x0, x19
        mov x1, x20
        bl json_parse_bool
        cbz x0, .fail
        mov x19, x0
        cbz x1, .obj_comma
        ldr w4, [x23, mat.MaterialPbr.flags]
        orr w4, w4, mat.MAT_FLAG_DOUBLE_SIDED
        str w4, [x23, mat.MaterialPbr.flags]
        b .obj_comma
    .chk_ext:
        mov x0, x24
        mov x1, x25
        adr x2, js_extensions
        bl mat.mat_tok_eq
        cbz x0, .skip_v
        // Scan material.extensions object for KHR_materials_unlit
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '{'
        b.ne .skip_v
        add x19, x19, 1
    .ext_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .ext_end
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        mov x0, x24
        mov x1, x25
        adr x2, js_unlit_ext
        bl mat.mat_tok_eq
        cbz x0, .ext_skip
        ldr w4, [x23, mat.MaterialPbr.flags]
        orr w4, w4, mat.MAT_FLAG_UNLIT
        str w4, [x23, mat.MaterialPbr.flags]
    .ext_skip:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .ext_rb
        add x19, x19, 1
        b .ext_lp
    .ext_rb:
        cmp w2, '}'
        b.ne .fail
    .ext_end:
        add x19, x19, 1
        b .obj_comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .obj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .obj_rbrace
        add x19, x19, 1
        b .obj_lp
    .obj_rbrace:
        cmp w2, '}'
        b.ne .fail
    .obj_done:
        add x19, x19, 1
        mov x0, x23
        bl mat.mat_validate
        cbz x0, .fail
        add w22, w22, 1
        str w22, [x21, GltfAsset.num_materials]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrack
        add x19, x19, 1
        b .arr_lp
    .chk_rbrack:
        cmp w2, ']'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_prim_attrs(x0=cur, x1=end, x2=GltfPrimitive*) -> x0=next (0=fail)
gltf_parse_prim_attrs:
    frame save x30, x19..x23 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .ok
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x22, x1
        mov x23, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x9, GltfPrimitive.attr_pos
        mov x0, x22
        mov x1, x23
        adr x2, js_POSITION
        bl mat.mat_tok_eq
        cbnz x0, .attr_u32
        mov x9, GltfPrimitive.attr_nrm
        mov x0, x22
        mov x1, x23
        adr x2, js_NORMAL
        bl mat.mat_tok_eq
        cbnz x0, .attr_u32
        mov x9, GltfPrimitive.attr_uv0
        mov x0, x22
        mov x1, x23
        adr x2, js_TEXCOORD_0
        bl mat.mat_tok_eq
        cbnz x0, .attr_u32
        mov x9, GltfPrimitive.attr_col0
        mov x0, x22
        mov x1, x23
        adr x2, js_COLOR_0
        bl mat.mat_tok_eq
        cbz x0, .skip_v
    .attr_u32:
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        cmp w1, -1
        b.eq .fail                      // reject GLTF_NONE sentinel
        str w1, [x21, x9]
        mov x19, x0
        b .comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rb
        add x19, x19, 1
        b .lp
    .chk_rb:
        cmp w2, '}'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_meshes(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
gltf_parse_meshes:
    frame save x30, x19..x27 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ok
    .mesh_lp:
        ldr w22, [x21, GltfAsset.num_meshes]
        cmp w22, GLTF_MAX_MESHES
        b.hs .fail
        add x23, x21, GltfAsset.meshes
        add x23, x23, x22, lsl 3        // &meshes[mesh_idx] (8B)
        ldr w4, [x21, GltfAsset.num_prims]
        str w4,  [x23, GltfMesh.first_prim]
        str wzr, [x23, GltfMesh.prim_count]

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .mobj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .mobj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x24
        mov x1, x25
        adr x2, js_primitives
        bl mat.mat_tok_eq
        cbz x0, .mskip_v

        // Parse primitives array `[ { attributes:{...}, indices:..., material:..., mode:... }, ... ]`
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '['
        b.ne .fail
        add x19, x19, 1
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .prims_end
    .prim_lp:
        ldr w26, [x21, GltfAsset.num_prims]
        cmp w26, GLTF_MAX_PRIMS
        b.hs .fail
        add x27, x21, GltfAsset.prims
        add x27, x27, x26, lsl 5        // &prims[pidx] (32B)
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
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .pobj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .pobj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x24
        mov x1, x25
        adr x2, js_attributes
        bl mat.mat_tok_eq
        cbz x0, .p_chk_idx
        mov x0, x19
        mov x1, x20
        mov x2, x27
        bl gltf_parse_prim_attrs
        cbz x0, .fail
        mov x19, x0
        b .pobj_comma
    .p_chk_idx:
        mov x9, GltfPrimitive.indices
        mov x0, x24
        mov x1, x25
        adr x2, js_indices
        bl mat.mat_tok_eq
        cbnz x0, .p_u32
        mov x9, GltfPrimitive.material
        mov x0, x24
        mov x1, x25
        adr x2, js_material
        bl mat.mat_tok_eq
        cbnz x0, .p_u32
        mov x9, GltfPrimitive.mode
        mov x0, x24
        mov x1, x25
        adr x2, js_mode
        bl mat.mat_tok_eq
        cbz x0, .p_skip
    .p_u32:
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        cmp w1, -1
        b.eq .fail                      // reject GLTF_NONE sentinel
        str w1, [x27, x9]
        mov x19, x0
        b .pobj_comma
    .p_skip:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .pobj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .pobj_rb
        add x19, x19, 1
        b .pobj_lp
    .pobj_rb:
        cmp w2, '}'
        b.ne .fail
    .pobj_done:
        add x19, x19, 1
        add w26, w26, 1
        str w26, [x21, GltfAsset.num_prims]
        ldr w4, [x23, GltfMesh.prim_count]
        add w4, w4, 1
        str w4, [x23, GltfMesh.prim_count]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .prims_rb
        add x19, x19, 1
        b .prim_lp
    .prims_rb:
        cmp w2, ']'
        b.ne .fail
    .prims_end:
        add x19, x19, 1
        b .mobj_comma

    .mskip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .mobj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .mobj_rb
        add x19, x19, 1
        b .mobj_lp
    .mobj_rb:
        cmp w2, '}'
        b.ne .fail
    .mobj_done:
        ldr w4, [x23, GltfMesh.prim_count]
        cbz w4, .fail                   // glTF 2.0 requires >= 1 primitive per mesh
        add x19, x19, 1
        add w22, w22, 1
        str w22, [x21, GltfAsset.num_meshes]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrack
        add x19, x19, 1
        b .mesh_lp
    .chk_rbrack:
        cmp w2, ']'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_nodes(x0=cur, x1=end, x2=GltfAsset*) -> x0=next (0=fail)
// Pre-initializes all GLTF_MAX_NODES parent=-1 so forward children[] indices work safely.
gltf_parse_nodes:
    frame save x30, x19..x26 align 16
        mov x19, x0
        mov x20, x1
        mov x21, x2

        // Pre-initialize all node slots to defaults (parent=-1, mesh=-1, T=0, R=(0,0,0,1), S=(1,1,1))
        movi x9, GltfAsset.nodes
        add x9, x21, x9
        mov w10, 0
        mov w11, -1
        movi w12, 0x3f800000            // 1.0f
    .init_n:
        cmp w10, GLTF_MAX_NODES
        b.hs .init_done
        add x4, x9, x10, lsl 7          // 128B per node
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

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '['
        b.ne .fail
        add x19, x0, 1

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ok
    .arr_lp:
        ldr w22, [x21, GltfAsset.num_nodes]
        cmp w22, GLTF_MAX_NODES
        b.hs .fail
        movi x23, GltfAsset.nodes
        add x23, x21, x23
        add x23, x23, x22, lsl 7        // &nodes[nidx]

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .obj_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .obj_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x24, x1
        mov x25, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x24
        mov x1, x25
        adr x2, js_mesh
        bl mat.mat_tok_eq
        cbz x0, .chk_t
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        cmp w1, -1
        b.eq .fail                      // reject GLTF_NONE sentinel
        str w1, [x23, GltfNode.mesh]
        mov x19, x0
        b .obj_comma
    .chk_t:
        mov x0, x24
        mov x1, x25
        adr x2, js_translation
        bl mat.mat_tok_eq
        cbz x0, .chk_r
        mov x0, x19
        mov x1, x20
        add x2, x23, GltfNode.tx
        mov x3, 3
        mov x4, 3
        bl json_parse_f32_array
        cbz x0, .fail
        mov x19, x0
        b .obj_comma
    .chk_r:
        mov x0, x24
        mov x1, x25
        adr x2, js_rotation
        bl mat.mat_tok_eq
        cbz x0, .chk_s
        mov x0, x19
        mov x1, x20
        add x2, x23, GltfNode.rx
        mov x3, 4
        mov x4, 4
        bl json_parse_f32_array
        cbz x0, .fail
        mov x19, x0
        b .obj_comma
    .chk_s:
        mov x0, x24
        mov x1, x25
        adr x2, js_scale
        bl mat.mat_tok_eq
        cbz x0, .chk_m
        mov x0, x19
        mov x1, x20
        add x2, x23, GltfNode.sx
        mov x3, 3
        mov x4, 3
        bl json_parse_f32_array
        cbz x0, .fail
        mov x19, x0
        b .obj_comma
    .chk_m:
        mov x0, x24
        mov x1, x25
        adr x2, js_matrix
        bl mat.mat_tok_eq
        cbz x0, .chk_ch
        mov x0, x19
        mov x1, x20
        add x2, x23, GltfNode.matrix
        mov x3, 16
        mov x4, 16
        bl json_parse_f32_array
        cbz x0, .fail
        mov w4, 1
        str w4, [x23, GltfNode.has_matrix]
        mov x19, x0
        b .obj_comma
    .chk_ch:
        mov x0, x24
        mov x1, x25
        adr x2, js_children
        bl mat.mat_tok_eq
        cbz x0, .skip_v
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '['
        b.ne .fail
        add x19, x19, 1
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ']'
        b.eq .ch_end
    .ch_lp:
        mov x0, x19
        mov x1, x20
        bl mat.mat_parse_u32
        cbz x0, .fail
        mov x19, x0
        cmp x1, GLTF_MAX_NODES
        b.hs .fail
        movi x26, GltfAsset.nodes
        add x26, x21, x26
        add x26, x26, x1, lsl 7
        ldr w4, [x26, GltfNode.parent]
        cmp w4, -1
        b.ne .fail                      // reject node with multiple parents!
        str w22, [x26, GltfNode.parent]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .ch_rb
        add x0, x19, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        b .ch_lp
    .ch_rb:
        cmp w2, ']'
        b.ne .fail
    .ch_end:
        add x19, x19, 1
        b .obj_comma
    .skip_v:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .obj_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .obj_rbrace
        add x19, x19, 1
        b .obj_lp
    .obj_rbrace:
        cmp w2, '}'
        b.ne .fail
    .obj_done:
        add x19, x19, 1
        add w22, w22, 1
        str w22, [x21, GltfAsset.num_nodes]
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .chk_rbrack
        add x19, x19, 1
        b .arr_lp
    .chk_rbrack:
        cmp w2, ']'
        b.ne .fail
    .ok:
        add x0, x19, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_validate_asset(x0=GltfAsset*) -> x0=1 valid / 0 invalid
// Post-parse cross-reference pass: validates all bufferViews in bin_len, all accessors
// with exact u64 interleaved stride end check, all primitives, and node hierarchy acyclicity.
gltf_validate_asset:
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
    cbnz w7, .bad                       // single binary buffer (buffer 0) supported
    ldr w9, [x6, GltfBufferView.byte_offset]
    ldr w10, [x6, GltfBufferView.byte_length]
    add x11, x9, x10                    // exact u64 sum
    cmp x11, x1
    b.hi .bad
    cbz x10, .bv_nx
    cbz x2, .bad                        // nonzero view requires non-null bin_ptr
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
    b.hs .bad                           // missing or OOB bufferView
    ldr w9, [x6, GltfAccessor.comp_type]
    sub w9, w9, 0x1000
    mov x10, 1                          // comp_size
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
    // glTF 2.0 §5.1: normalized is only valid on integer types (U8/U16), never F32/U32 (comp_size==4)
    ldr w9, [x6, GltfAccessor.normalized]
    cbz w9, .norm_ok
    cmp x10, 4
    b.eq .bad
.norm_ok:
    mul x13, x10, x11                   // elem_size = comp_size * elem_comps
    add x14, x0, GltfAsset.views
    add x14, x14, x7, lsl 4             // &views[bv]
    // glTF 2.0 §3.6.2.4: both bufferView.byteOffset and accessor.byteOffset must be multiples of comp_size
    ldr w9, [x14, GltfBufferView.byte_offset]
    ldr w11, [x6, GltfAccessor.byte_offset]
    orr w9, w9, w11
    sub x15, x10, 1
    tst x9, x15
    b.ne .bad
    ldr w15, [x14, GltfBufferView.byte_stride]
    cbnz w15, .chk_stride
    mov x15, x13                        // eff_stride = elem_size
    b .stride_ok
.chk_stride:
    // glTF 2.0 §5.11: byteStride must be in [4..252], multiple of 4, and >= elem_size
    cmp x15, 4
    b.lo .bad
    cmp x15, 252
    b.hi .bad
    tst x15, 3
    b.ne .bad
    cmp x15, x13
    b.lo .bad                           // byteStride < elem_size
.stride_ok:
    ldr w9, [x6, GltfAccessor.count]
    cbz w9, .bad                        // glTF 2.0 §5.1: accessor.count >= 1
    ldr w10, [x6, GltfAccessor.byte_offset]
    sub x11, x9, 1                      // count - 1 (u64)
    madd x11, x11, x15, x13             // (count - 1) * eff_stride + elem_size
    add x11, x11, x10                   // + accessor.byteOffset
    ldr w10, [x14, GltfBufferView.byte_length]
    cmp x11, x10
    b.hi .bad
.ac_nx:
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
    // Required POSITION accessor (VEC3 F32, count > 0)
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
    ldr w11, [x9, GltfAccessor.count]   // pos_count
    cbz w11, .bad

    // Optional NORMAL (VEC3 F32, count == pos_count)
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
    // Optional TEXCOORD_0 (VEC2, F32 or normalized U8/U16, count == pos_count)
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
    cbz w10, .bad                       // glTF 2.0 §3.7.2.1: integer TEXCOORD_0 must be normalized
.p_uv_cnt:
    ldr w10, [x9, GltfAccessor.count]
    cmp w10, w11
    b.ne .bad

.p_col:
    // Optional COLOR_0 (VEC3 or VEC4, F32 or normalized U8/U16, count == pos_count)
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
    cbz w10, .bad                       // glTF 2.0 §3.7.2.1: integer COLOR_0 must be normalized
.p_col_cnt:
    ldr w10, [x9, GltfAccessor.count]
    cmp w10, w11
    b.ne .bad

.p_idx:
    // Optional indices (SCALAR, U8/U16/U32, tightly packed byteStride==0, count % 3 == 0)
    ldr w7, [x6, GltfPrimitive.indices]
    cmp w7, -1
    b.ne .p_idx_has
    // Non-indexed TRIANGLES requires pos_count % 3 == 0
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
    // Reject byteStride != 0 on index bufferView (glTF 2.0 §5.11)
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
    cbnz w11, .bad                      // must be multiple of 3 for TRIANGLES

.p_mat:
    ldr w7, [x6, GltfPrimitive.material]
    cmp w7, -1
    b.eq .pr_nx
    cmp w7, w13
    b.hs .bad
.pr_nx:
    add w5, w5, 1
    b .pr_lp

    // 4. Validate nodes[0..num_nodes-1]: valid mesh ref, valid parent ref, acyclic parent chain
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
    // Walk parent chain: must terminate at -1 in < num_nodes steps (catches cycles)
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
    b.hs .bad                           // cycle detected!
    b .par_walk
.nd_nx:
    add w5, w5, 1
    b .nd_lp

    // Reject OOB children[] entries written to slots [num_nodes .. GLTF_MAX_NODES-1]
.val_oob_children:
    cbz w3, .ok                         // if nodes[] absent, node table was never initialized
.oob_ch_lp:
    cmp w5, GLTF_MAX_NODES
    b.hs .ok
    add x6, x4, x5, lsl 7
    ldr w7, [x6, GltfNode.parent]
    cmp w7, -1
    b.ne .bad                           // child index >= num_nodes!
    add w5, w5, 1
    b .oob_ch_lp

.ok:
    mov x0, 1
    ret
.bad:
    mov x0, 0
    ret

// gltf_parse_json(x0=json_ptr, x1=json_len, x2=bin_ptr, x3=bin_len, x4=GltfAsset*) -> x0=1 ok / 0 fail
gltf_parse_json:
    frame save x30, x19..x25 align 16
        cbz x0, .fail
        cbz x1, .fail
        cbz x4, .fail
        mov x19, x0                     // cur
        add x20, x0, x1                 // end
        mov x21, x4                     // GltfAsset*

        // Zero asset header counts & record binary slice
        str x2,  [x21, GltfAsset.bin_ptr]
        str x3,  [x21, GltfAsset.bin_len]
        str wzr, [x21, GltfAsset.num_views]
        str wzr, [x21, GltfAsset.num_accessors]
        str wzr, [x21, GltfAsset.num_materials]
        str wzr, [x21, GltfAsset.num_meshes]
        str wzr, [x21, GltfAsset.num_prims]
        str wzr, [x21, GltfAsset.num_nodes]
        mov w24, 0                      // seen top-level section bitmask

        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, '{'
        b.ne .fail
        add x19, x0, 1
    .top_lp:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, '}'
        b.eq .top_done
        mov x0, x19
        mov x1, x20
        bl json_parse_string
        cbz x0, .fail
        mov x19, x0
        mov x22, x1
        mov x23, x2
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.hs .fail
        ldrb w2, [x0]
        cmp w2, ':'
        b.ne .fail
        add x0, x0, 1
        mov x1, x20
        bl json_skip_ws
        mov x19, x0

        mov x0, x22
        mov x1, x23
        adr x2, js_bufferViews
        bl mat.mat_tok_eq
        cbz x0, .k_acc
        tst w24, 1
        b.ne .fail
        orr w24, w24, 1
        mov x0, x19
        mov x1, x20
        mov x2, x21
        bl gltf_parse_buffer_views
        cbz x0, .fail
        mov x19, x0
        b .top_comma
    .k_acc:
        mov x0, x22
        mov x1, x23
        adr x2, js_accessors
        bl mat.mat_tok_eq
        cbz x0, .k_mat
        tst w24, 2
        b.ne .fail
        orr w24, w24, 2
        mov x0, x19
        mov x1, x20
        mov x2, x21
        bl gltf_parse_accessors
        cbz x0, .fail
        mov x19, x0
        b .top_comma
    .k_mat:
        mov x0, x22
        mov x1, x23
        adr x2, js_materials
        bl mat.mat_tok_eq
        cbz x0, .k_mesh
        tst w24, 4
        b.ne .fail
        orr w24, w24, 4
        mov x0, x19
        mov x1, x20
        mov x2, x21
        bl gltf_parse_materials
        cbz x0, .fail
        mov x19, x0
        b .top_comma
    .k_mesh:
        mov x0, x22
        mov x1, x23
        adr x2, js_meshes
        bl mat.mat_tok_eq
        cbz x0, .k_node
        tst w24, 8
        b.ne .fail
        orr w24, w24, 8
        mov x0, x19
        mov x1, x20
        mov x2, x21
        bl gltf_parse_meshes
        cbz x0, .fail
        mov x19, x0
        b .top_comma
    .k_node:
        mov x0, x22
        mov x1, x23
        adr x2, js_nodes
        bl mat.mat_tok_eq
        cbz x0, .k_skip
        tst w24, 16
        b.ne .fail
        orr w24, w24, 16
        mov x0, x19
        mov x1, x20
        mov x2, x21
        bl gltf_parse_nodes
        cbz x0, .fail
        mov x19, x0
        b .top_comma
    .k_skip:
        mov x0, x19
        mov x1, x20
        bl json_skip_value
        cbz x0, .fail
        mov x19, x0
    .top_comma:
        mov x0, x19
        mov x1, x20
        bl json_skip_ws
        mov x19, x0
        cmp x19, x20
        b.hs .fail
        ldrb w2, [x19]
        cmp w2, ','
        b.ne .top_rb
        add x19, x19, 1
        b .top_lp
    .top_rb:
        cmp w2, '}'
        b.ne .fail
    .top_done:
        add x0, x19, 1
        mov x1, x20
        bl json_skip_ws
        cmp x0, x20
        b.ne .fail                      // reject trailing non-whitespace garbage
        mov x0, x21
        bl gltf_validate_asset
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_parse_glb(x0=glb_ptr, x1=glb_len, x2=GltfAsset*) -> x0=1 ok / 0 fail
// Validates 12B GLB 2.0 header + JSON chunk + optional BIN chunk (safely skips unknown chunks).
gltf_parse_glb:
    frame save x30, x19..x24 align 16
        cbz x0, .fail
        cbz x2, .fail
        cmp x1, 20                      // 12B header + 8B minimum JSON chunk header
        b.lo .fail

        ldr w3, [x0, 0]                 // magic
        movi w4, GLB_MAGIC
        cmp w3, w4
        b.ne .fail
        ldr w3, [x0, 4]                 // version
        cmp w3, GLB_VERSION
        b.ne .fail
        ldr w19, [x0, 8]                // declared total length (u32 -> x19)
        cmp x19, 20
        b.lo .fail
        cmp x19, x1
        b.ne .fail                      // exact GLB total length (no truncation or trailing garbage)

        // Chunk 0 MUST be JSON (glTF 2.0 spec §4.4)
        ldr w20, [x0, 12]               // json_len
        ldr w3,  [x0, 16]               // chunk_type
        movi w4, GLB_CHUNK_JSON
        cmp w3, w4
        b.ne .fail
        cbz x20, .fail
        tst x20, 3
        b.ne .fail                      // GLB chunk lengths must be 4-byte aligned
        add x21, x20, 20                // offset after JSON chunk
        cmp x21, x19
        b.hi .fail

        add x22, x0, 20                 // json_ptr
        mov x23, 0                      // bin_ptr = NULL
        mov x24, 0                      // bin_len = 0
        mov x10, 1                      // chunk_idx = 1

        // Walk optional remaining chunks: BIN allowed only as chunk 1 (at most once) per spec §4.4
    .ck_lp:
        cmp x21, x19
        b.hs .parse_now
        add x5, x21, 8
        cmp x5, x19
        b.hi .fail                      // truncated chunk header
        ldr w6, [x0, x21]               // ck_len (u32 -> x6)
        add x7, x21, 4
        ldr w7, [x0, x7]                // ck_type
        tst x6, 3
        b.ne .fail
        add x9, x5, x6                  // next_off
        cmp x9, x19
        b.hi .fail                      // chunk exceeds GLB length
        movi w4, GLB_CHUNK_BIN
        cmp w7, w4
        b.ne .ck_nx
        cmp x10, 1
        b.ne .fail                      // BIN chunk must be chunk 1 (reject duplicate or late BIN)
        add x23, x0, x5                 // bin_ptr
        mov x24, x6                     // bin_len
    .ck_nx:
        add x10, x10, 1
        mov x21, x9
        b .ck_lp

    .parse_now:
        mov x4, x2                      // GltfAsset*
        mov x0, x22                     // json_ptr
        mov x1, x20                     // json_len
        mov x2, x23                     // bin_ptr
        mov x3, x24                     // bin_len
        bl gltf_parse_json
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_node_local_matrix(x0=GltfAsset*, x1=node_idx, x2=out_mat4*) -> x0=1 ok / 0 fail
// Outputs column-major 4x4 Mat4: explicit `matrix` if present, else exact T * R(quat) * S.
gltf_node_local_matrix:
    cbz x0, .fail
    cbz x2, .fail
    ldr w3, [x0, GltfAsset.num_nodes]
    cmp x1, x3
    b.hs .fail
    movi x4, GltfAsset.nodes
    add x4, x0, x4
    add x4, x4, x1, lsl 7               // &nodes[node_idx]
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
    ret

.trs:
    // Load quaternion (x,y,z,w) = (s0,s1,s2,s3) and normalize defensively
    adr x5, gltf_f32_consts
    ldr s16, [x5, 0]                    // 0.0
    ldr s17, [x5, 4]                    // 1.0
    ldr s18, [x5, 8]                    // 2.0
    ldr s19, [x5, 20]                   // 1e-6
    ldr s0, [x4, GltfNode.rx]
    ldr s1, [x4, GltfNode.ry]
    ldr s2, [x4, GltfNode.rz]
    ldr s3, [x4, GltfNode.rw]
    fmul s4, s0, s0
    fmadd s4, s1, s1, s4
    fmadd s4, s2, s2, s4
    fmadd s4, s3, s3, s4
    fcmp s4, s19
    b.gt .q_norm
    fmov s0, s16
    fmov s1, s16
    fmov s2, s16
    fmov s3, s17
    b .q_mat
.q_norm:
    fsqrt s4, s4
    fdiv s4, s17, s4
    fmul s0, s0, s4
    fmul s1, s1, s4
    fmul s2, s2, s4
    fmul s3, s3, s4
.q_mat:
    // Load scale (sx,sy,sz) = (s20,s21,s22)
    ldr s20, [x4, GltfNode.sx]
    ldr s21, [x4, GltfNode.sy]
    ldr s22, [x4, GltfNode.sz]

    // Precompute 2*x, 2*y, 2*z
    fmul s4, s0, s18                    // x2
    fmul s5, s1, s18                    // y2
    fmul s6, s2, s18                    // z2

    // Column 0 = R.col0 * sx: (1 - (yy+zz), xy+wz, xz-wy, 0) * sx
    fmul s7,  s1, s5                    // yy
    fmadd s7, s2, s6, s7                // yy+zz
    fsub s7,  s17, s7
    fmul s7,  s7, s20
    str s7, [x2, 0]

    fmul s7,  s0, s5                    // xy
    fmadd s7, s3, s6, s7                // xy+wz
    fmul s7,  s7, s20
    str s7, [x2, 4]

    fmul s7,  s0, s6                    // xz
    fmsub s7, s3, s5, s7                // xz-wy (wait: fmsub d,a,b,c = c - a*b!)
    fmul s7,  s7, s20
    str s7, [x2, 8]
    str s16, [x2, 12]

    // Column 1 = R.col1 * sy: (xy-wz, 1-(xx+zz), yz+wx, 0) * sy
    fmul s7,  s0, s5                    // xy
    fmsub s7, s3, s6, s7                // xy - wz
    fmul s7,  s7, s21
    str s7, [x2, 16]

    fmul s7,  s0, s4                    // xx
    fmadd s7, s2, s6, s7                // xx+zz
    fsub s7,  s17, s7
    fmul s7,  s7, s21
    str s7, [x2, 20]

    fmul s7,  s1, s6                    // yz
    fmadd s7, s3, s4, s7                // yz+wx
    fmul s7,  s7, s21
    str s7, [x2, 24]
    str s16, [x2, 28]

    // Column 2 = R.col2 * sz: (xz+wy, yz-wx, 1-(xx+yy), 0) * sz
    fmul s7,  s0, s6                    // xz
    fmadd s7, s3, s5, s7                // xz+wy
    fmul s7,  s7, s22
    str s7, [x2, 32]

    fmul s7,  s1, s6                    // yz
    fmsub s7, s3, s4, s7                // yz - wx
    fmul s7,  s7, s22
    str s7, [x2, 36]

    fmul s7,  s0, s4                    // xx
    fmadd s7, s1, s5, s7                // xx+yy
    fsub s7,  s17, s7
    fmul s7,  s7, s22
    str s7, [x2, 40]
    str s16, [x2, 44]

    // Column 3 = (tx, ty, tz, 1.0)
    ldr s7, [x4, GltfNode.tx]
    str s7, [x2, 48]
    ldr s7, [x4, GltfNode.ty]
    str s7, [x2, 52]
    ldr s7, [x4, GltfNode.tz]
    str s7, [x2, 56]
    str s17, [x2, 60]
    mov x0, 1
    ret
.fail:
    mov x0, 0
    ret

// gltf_node_world_matrix(x0=GltfAsset*, x1=node_idx, x2=out_mat4*) -> x0=1 ok / 0 fail
// Composes M_world = M_root * ... * M_parent * M_local across the node parent chain.
gltf_node_world_matrix:
    frame save x30, x19..x22, locals(par_m: u8[64], tmp_m: u8[64]) align 16
        cbz x0, .fail
        cbz x2, .fail
        mov x19, x0                     // asset
        mov x20, x1                     // cur_node
        mov x21, x2                     // out_mat4*

        bl gltf_node_local_matrix
        cbz x0, .fail

        mov w22, 0                      // guard steps < GLTF_MAX_NODES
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
        bl gltf_node_local_matrix
        cbz x0, .fail
        // tmp_m = par_m * out_mat4
        add x0, sp, frame.tmp_m
        add x1, sp, frame.par_m
        mov x2, x21
        bl m3d.mat4_mul
        // Copy tmp_m -> out_mat4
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

// gltf_read_comp_f32(x0=ptr, w1=comp_type, w2=normalized) -> s0=f32
// Alignment-safe scalar component reader supporting F32, U8 (norm/raw), and U16 (norm/raw).
gltf_read_comp_f32:
    adr x3, gltf_f32_consts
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
    ldr s1, [x3, 12]                    // 1/255
    fmul s0, s0, s1
.r_done:
    ret
.is_u16:
    ldrh w1, [x0]
    ucvtf s0, w1
    cbz w2, .r_done
    ldr s1, [x3, 16]                    // 1/65535
    fmul s0, s0, s1
    ret

// gltf_extract_primitive(x0=GltfAsset*, x1=prim_idx, x2=GltfVertex* verts_out, x3=max_verts,
//                        x4=u32* idx_out, x5=max_idx, x6=u32* out_nv_ni[2]) -> x0=1 ok / 0 fail
// Extracts POSITION, optional NORMAL (default 0,1,0), optional TEXCOORD_0 (default 0,0),
// optional COLOR_0 (default 1,1,1,1), and expands u8/u16/u32 indices (or sequential 0..nv-1)
// with strict idx < nv validation!
gltf_extract_primitive:
    frame save x30, x19..x28 align 16
        cbz x0, .fail
        cbz x2, .fail
        cbz x4, .fail
        cbz x6, .fail
        ldr w9, [x0, GltfAsset.num_prims]
        cmp x1, x9
        b.hs .fail

        mov x19, x0                     // asset
        add x20, x0, GltfAsset.prims
        add x20, x20, x1, lsl 5         // prim*
        mov x21, x2                     // verts_out
        mov x22, x4                     // idx_out
        mov x23, x6                     // out_nv_ni*

        // Lookup POSITION accessor (required)
        ldr w9, [x20, GltfPrimitive.attr_pos]
        add x10, x19, GltfAsset.accessors
        mov x11, GltfAccessor.SIZE
        madd x24, x9, x11, x10          // pos_acc*
        ldr w25, [x24, GltfAccessor.count] // nv (u32 -> x25)
        cbz x25, .fail
        cmp x25, x3
        b.hi .fail

        // Compute base pointer & stride for POSITION
        ldr w9, [x24, GltfAccessor.buffer_view]
        add x10, x19, GltfAsset.views
        add x10, x10, x9, lsl 4
        ldr x11, [x19, GltfAsset.bin_ptr]
        ldr w12, [x10, GltfBufferView.byte_offset]
        ldr w13, [x24, GltfAccessor.byte_offset]
        add x11, x11, x12
        add x26, x11, x13               // pos_ptr
        ldr w27, [x10, GltfBufferView.byte_stride]
        cbnz w27, .pos_s_ok
        mov w27, 12                     // 3 * f32
    .pos_s_ok:

        // 1. Initialize all vertices with defaults & copy POSITION
        movi w12, 0x3f800000            // 1.0f
        mov x28, 0                      // i = 0
    .pos_lp:
        cmp x28, x25
        b.hs .do_nrm
        mov x9, GltfVertex.SIZE
        madd x10, x28, x9, x21
        ldr w13, [x26, 0]
        ldr w14, [x26, 4]
        ldr w15, [x26, 8]
        str w13, [x10, GltfVertex.px]
        str w14, [x10, GltfVertex.py]
        str w15, [x10, GltfVertex.pz]
        // Defaults: nrm=(0,1,0), uv=(0,0), col=(1,1,1,1)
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
        add x28, x28, 1
        b .pos_lp

        // 2. Optional NORMAL (VEC3 F32)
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
        mov x28, 0
    .nrm_lp:
        cmp x28, x25
        b.hs .do_uv0
        mov x9, GltfVertex.SIZE
        madd x10, x28, x9, x21
        ldr w13, [x26, 0]
        ldr w14, [x26, 4]
        ldr w15, [x26, 8]
        str w13, [x10, GltfVertex.nx]
        str w14, [x10, GltfVertex.ny]
        str w15, [x10, GltfVertex.nz]
        add x26, x26, x27
        add x28, x28, 1
        b .nrm_lp

        // 3. Optional TEXCOORD_0 (VEC2, F32/U8n/U16n)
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
        lsl x27, x15, 1                 // 2 * comp_size
    .uv_s_ok:
        mov x28, 0
    .uv_lp:
        cmp x28, x25
        b.hs .do_col0
        mov x9, GltfVertex.SIZE
        madd x10, x28, x9, x21
        mov x0, x26
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.u]
        add x0, x26, x15
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.v]
        add x26, x26, x27
        add x28, x28, 1
        b .uv_lp

        // 4. Optional COLOR_0 (VEC3 or VEC4, F32/U8n/U16n)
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
        ldr w13, [x24, GltfAccessor.elem_comps] // 3 or 4
        ldr w27, [x10, GltfBufferView.byte_stride]
        cbnz w27, .c_s_ok
        mul x27, x15, x13
    .c_s_ok:
        mov x28, 0
    .c_lp:
        cmp x28, x25
        b.hs .do_indices
        mov x9, GltfVertex.SIZE
        madd x10, x28, x9, x21
        mov x0, x26
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.cr]
        add x0, x26, x15
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.cg]
        add x0, x26, x15, lsl 1
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.cb]
        cmp w13, 4
        b.ne .c_nx
        add x0, x26, x15, lsl 1
        add x0, x0, x15
        mov w1, w14
        ldr w2, [x24, GltfAccessor.normalized]
        bl gltf_read_comp_f32
        str s0, [x10, GltfVertex.ca]
    .c_nx:
        add x26, x26, x27
        add x28, x28, 1
        b .c_lp

        // 5. Indices: decode u8/u16/u32 -> u32[] with idx < nv check, or sequential 0..nv-1
    .do_indices:
        ldr w9, [x20, GltfPrimitive.indices]
        cmp w9, -1
        b.eq .seq_idx
        add x10, x19, GltfAsset.accessors
        mov x11, GltfAccessor.SIZE
        madd x24, x9, x11, x10
        ldr w28, [x24, GltfAccessor.count]      // ni (u32 -> x28)
        cmp x28, x5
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
        cmp x9, x28
        b.hs .write_counts
        cmp w14, GLTF_COMP_U8 - 0x1000
        b.ne .idx_u16
        ldrb w10, [x26], 1
        cmp w10, 0xff
        b.eq .fail                              // reject primitive restart sentinel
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
        b.hs .fail                              // OOB vertex index!
        str w10, [x22, x9, lsl 2]
        add x9, x9, 1
        b .idx_lp

    .seq_idx:
        // Non-indexed triangle list: require nv % 3 == 0 and nv <= max_idx
        mov w9, 3
        udiv w10, w25, w9
        msub w10, w10, w9, w25
        cbnz w10, .fail
        cmp x25, x5
        b.hi .fail
        mov x28, x25
        mov x9, 0
    .seq_lp:
        cmp x9, x28
        b.hs .write_counts
        str w9, [x22, x9, lsl 2]
        add x9, x9, 1
        b .seq_lp

    .write_counts:
        str w25, [x23, 0]                       // out_nv
        str w28, [x23, 4]                       // out_ni
        mov x0, 1
        b .done
    .fail:
        mov x0, 0
    .done:
    end
    ret

// gltf_bake_adreno_verts(x0=GltfVertex*, x1=count, x2=MaterialPbr* (or NULL), x3=Mat4* model (or NULL),
//                        x4=f32* cam_pos3, x5=f32* light_dir3, x6=AdrenoVertex* out) -> x0=1 ok / 0 fail
// Transforms positions by model (if non-null), transforms normals by the 3x3 cofactor
// (inverse-transpose) of model, computes per-vertex V = normalize(cam_pos - world_pos),
// evaluates mat.mat_shade_lit (GGX + Schlick Fresnel), and writes 32B AdrenoVertex records!
gltf_bake_adreno_verts:
    frame save x30, x19..x27, locals(def_mat: u8[64], nmat: u8[36], wnrm: u8[12], vdir: u8[12], ldir: u8[12], cpos: u8[12]) align 16
        cbz x0, .fail
        cbz x4, .fail
        cbz x5, .fail
        cbz x6, .fail
        mov x19, x0                     // verts_in
        mov x20, x1                     // count
        mov x21, x2                     // mat*
        mov x22, x3                     // model_mat* (or NULL)
        mov x23, x6                     // out*

        // Copy cam_pos3 and light_dir3 to stack so they stay valid across calls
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

        // Default glTF material if mat* == NULL
        cbnz x21, .mat_ok
        add x21, sp, frame.def_mat
        mov x0, x21
        bl mat.mat_init_gltf_default
    .mat_ok:

        // Precompute 3x3 cofactor (adjugate transpose) of model_mat's upper-left 3x3 if model != NULL
        // Column-major Mat4 upper-left 3x3:
        //   col0 = (a00,a10,a20) at +0,+4,+8; col1 = (a01,a11,a21) at +16,+20,+24; col2 = (a02,a12,a22) at +32,+36,+40
        //   cofactor col0 = col1 x col2, col1 = col2 x col0, col2 = col0 x col1!
        cbz x22, .v_start
        ldr s0, [x22, 0]                // c0.x
        ldr s1, [x22, 4]                // c0.y
        ldr s2, [x22, 8]                // c0.z
        ldr s3, [x22, 16]               // c1.x
        ldr s4, [x22, 20]               // c1.y
        ldr s5, [x22, 24]               // c1.z
        ldr s6, [x22, 32]               // c2.x
        ldr s7, [x22, 36]               // c2.y
        ldr s16, [x22, 40]              // c2.z

        // n_col0 = c1 x c2, det = dot(c0, n_col0) -> scale by 1/det to form true (A^-1)^T!
        // Fixes BOTH mirrored scales (det < 0 normal flip) and tiny scales (s^2 underflow)!
        fmul s17, s4, s16
        fmsub s17, s5, s7, s17
        fmul s18, s5, s6
        fmsub s18, s3, s16, s18
        fmul s19, s3, s7
        fmsub s19, s4, s6, s19

        // det = c0.x * n0.x + c0.y * n0.y + c0.z * n0.z -> s20; inv_det -> s20 (1.0 if |det| <= 1e-30)
        fmul s20, s0, s17
        fmadd s20, s1, s18, s20
        fmadd s20, s2, s19, s20
        fabs s21, s20
        movi w9, 0x0da24260             // ~1e-30f
        fmov s22, w9
        movi w9, 0x3f800000             // 1.0f
        fmov s23, w9
        fcmp s21, s22
        b.gt .inv_det_ok
        fmov s20, s23
        b .apply_inv_det
    .inv_det_ok:
        fdiv s20, s23, s20              // 1.0 / det (preserves sign for mirrored transforms!)
    .apply_inv_det:
        fmul s17, s17, s20
        fmul s18, s18, s20
        fmul s19, s19, s20
        str s17, [sp, frame.nmat + 0]
        str s18, [sp, frame.nmat + 4]
        str s19, [sp, frame.nmat + 8]

        // n_col1 = (c2 x c0) / det
        fmul s17, s7, s2
        fmsub s17, s16, s1, s17
        fmul s18, s16, s0
        fmsub s18, s6, s2, s18
        fmul s19, s6, s1
        fmsub s19, s7, s0, s19
        fmul s17, s17, s20
        fmul s18, s18, s20
        fmul s19, s19, s20
        str s17, [sp, frame.nmat + 12]
        str s18, [sp, frame.nmat + 16]
        str s19, [sp, frame.nmat + 20]

        // n_col2 = (c0 x c1) / det
        fmul s17, s1, s5
        fmsub s17, s2, s4, s17
        fmul s18, s2, s3
        fmsub s18, s0, s5, s18
        fmul s19, s0, s4
        fmsub s19, s1, s3, s19
        fmul s17, s17, s20
        fmul s18, s18, s20
        fmul s19, s19, s20
        str s17, [sp, frame.nmat + 24]
        str s18, [sp, frame.nmat + 28]
        str s19, [sp, frame.nmat + 32]

    .v_start:
        mov x24, 0
    .v_lp:
        cmp x24, x20
        b.hs .ok
        mov x9, GltfVertex.SIZE
        madd x25, x24, x9, x19          // vin*
        add x26, x23, x24, lsl 5        // vout* (32B)

        // Transform position (or copy directly if model == NULL)
        ldr s0, [x25, GltfVertex.px]
        ldr s1, [x25, GltfVertex.py]
        ldr s2, [x25, GltfVertex.pz]
        cbz x22, .pos_id
        ldr s3, [x22, 48]               // c3.x
        ldr s4, [x22, 0]
        fmadd s3, s0, s4, s3
        ldr s4, [x22, 16]
        fmadd s3, s1, s4, s3
        ldr s4, [x22, 32]
        fmadd s3, s2, s4, s3            // wx

        ldr s5, [x22, 52]               // c3.y
        ldr s4, [x22, 4]
        fmadd s5, s0, s4, s5
        ldr s4, [x22, 20]
        fmadd s5, s1, s4, s5
        ldr s4, [x22, 36]
        fmadd s5, s2, s4, s5            // wy

        ldr s6, [x22, 56]               // c3.z
        ldr s4, [x22, 8]
        fmadd s6, s0, s4, s6
        ldr s4, [x22, 24]
        fmadd s6, s1, s4, s6
        ldr s4, [x22, 40]
        fmadd s6, s2, s4, s6            // wz
        fmov s0, s3
        fmov s1, s5
        fmov s2, s6
    .pos_id:
        str s0, [x26, AdrenoVertex.px]
        str s1, [x26, AdrenoVertex.py]
        str s2, [x26, AdrenoVertex.pz]
        movi w9, 0x3f800000             // pw = 1.0f
        str w9, [x26, AdrenoVertex.pw]

        // V = cam_pos - world_pos -> [sp, frame.vdir]
        ldr s3, [sp, frame.cpos + 0]
        ldr s4, [sp, frame.cpos + 4]
        ldr s5, [sp, frame.cpos + 8]
        fsub s3, s3, s0
        fsub s4, s4, s1
        fsub s5, s5, s2
        str s3, [sp, frame.vdir + 0]
        str s4, [sp, frame.vdir + 4]
        str s5, [sp, frame.vdir + 8]

        // World normal = nmat * nrm (or object nrm if model == NULL) -> [sp, frame.wnrm]
        ldr s0, [x25, GltfVertex.nx]
        ldr s1, [x25, GltfVertex.ny]
        ldr s2, [x25, GltfVertex.nz]
        cbz x22, .nrm_id
        ldr s3, [sp, frame.nmat + 0]
        fmul s3, s3, s0
        ldr s4, [sp, frame.nmat + 12]
        fmadd s3, s4, s1, s3
        ldr s4, [sp, frame.nmat + 24]
        fmadd s3, s4, s2, s3            // wnx

        ldr s5, [sp, frame.nmat + 4]
        fmul s5, s5, s0
        ldr s4, [sp, frame.nmat + 16]
        fmadd s5, s4, s1, s5
        ldr s4, [sp, frame.nmat + 28]
        fmadd s5, s4, s2, s5            // wny

        ldr s6, [sp, frame.nmat + 8]
        fmul s6, s6, s0
        ldr s4, [sp, frame.nmat + 20]
        fmadd s6, s4, s1, s6
        ldr s4, [sp, frame.nmat + 32]
        fmadd s6, s4, s2, s6            // wnz
        fmov s0, s3
        fmov s1, s5
        fmov s2, s6
    .nrm_id:
        str s0, [sp, frame.wnrm + 0]
        str s1, [sp, frame.wnrm + 4]
        str s2, [sp, frame.wnrm + 8]

        // Shade via GGX + Schlick Fresnel directly into vout.cr..ca!
        mov x0, x21                     // MaterialPbr*
        add x1, sp, frame.wnrm
        add x2, sp, frame.vdir
        add x3, sp, frame.ldir
        add x4, x25, GltfVertex.cr      // vertex color4
        add x5, x26, AdrenoVertex.cr    // out_rgba4
        bl mat.mat_shade_lit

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
end
