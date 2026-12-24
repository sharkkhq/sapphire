// GFX10.3 wave32, one raw 32-bit texel per lane. s[0:1] is the source VA;
// s[8:15] holds an inline T# with extent and source stride in its unused tail.
module_version 1, 0, 0
import "std/bifrost/types.asm" as bt
import "std/gpu/amd/rdna.asm" as rdna

region program, align=8
	dword bt.ProgramKind.NATIVE, bt.ISA_AMD_RDNA2
	qword _store - $, _store_end - _store
	dword 0, 4, 0, 0, 0, 0
	dword 8, 8, 1, 1
end

region shader_code, align=256
_store:
	dword 0x8f108310 // s_lshl_b32 s16, s16, 3
	dword 0x8f118311 // s_lshl_b32 s17, s17, 3
	dword 0x4a000010 // v_add_nc_u32 v0, s16, v0
	dword 0x4a020211 // v_add_nc_u32 v1, s17, v1
	dword 0x8710ff0e, 0x0000ffff // s_and_b32 s16, s14, 0xffff
	dword 0x9011900e // s_lshr_b32 s17, s14, 16
	dword 0x7dac0010 // v_cmpx_ge_u32_e32 s16, v0
	dword 0x7dac0211 // v_cmpx_ge_u32_e32 s17, v1
	dword 0xd5690002, 0x0202020f // v_mul_lo_u32 v2, s15, v1
	dword 0xd7470002, 0x020a0102 // v_add_lshl_u32 v2, v2, v0, 2
	dword 0xdc308000, 0x03000002 // global_load_dword v3, v2, s[0:1]
	dword 0xbe8e0480 // s_mov_b64 s[14:15], 0
	dword 0xbf8c3f70 // s_waitcnt vmcnt(0)
	dword rdna.RDNA2_MIMG_IMAGE_STORE_2D | (1 << 8), (2 << 16) | (3 << 8) // image_store v3, v[0:1], s[8:15] dmask:0x1 dim:SQ_RSRC_IMG_2D
	dword 0xbf810000 // s_endpgm
	align 256
_store_end:
end
