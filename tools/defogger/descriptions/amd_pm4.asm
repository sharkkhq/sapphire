// tools/defogger/descriptions/amd_pm4.asm — KHD v1 Hardware Description for AMD PM4 (RDNA2 gfx10.3 & RDNA3 gfx11)
// Compiles directly with `./kyogre build tools/defogger/descriptions/amd_pm4.asm -o amd_pm4.khd`.
// Imports generated register/bitfield tables from tools/defogger/descriptions/amd_regs_gen.asm
// (single source of truth: std/gpu/amd/gfx10_regs.asm & gfx10_3d_regs.asm).

org 0

import "defogger/desc/schema.asm" as khd
import "defogger/descriptions/amd_regs_gen.asm" as reggen

AMD_DEV_COUNT   = 3
AMD_SPACE_COUNT = 4
AMD_FAM_COUNT   = 3
AMD_OP_COUNT    = 43
AMD_PROTO_COUNT = 12

// ============================================================================
// KHD v1 Header (32 bytes)
// ============================================================================
khd_base:
    dword khd.KHD_MAGIC
    word  khd.KHD_VER_MAJOR, khd.KHD_VER_MINOR
    dword khd_end - khd_base
    dword khd.KHD_FLAG_REGS_SORTED | khd.KHD_FLAG_OPCODES_SORTED | khd.KHD_FLAG_ENUMS_SORTED
    dword 9                                     // dir_count
    dword sec_dir - khd_base
    dword sec_str - khd_base
    dword sec_str_end - sec_str

// ============================================================================
// Directory (9 * 16 = 144 bytes)
// ============================================================================
sec_dir:
    dword khd.KHD_KIND_DEVICE,     AMD_DEV_COUNT,               sec_dev - khd_base,     khd.KhdDevice.SIZE
    dword khd.KHD_KIND_SPACE,      AMD_SPACE_COUNT,             sec_space - khd_base,   khd.KhdSpace.SIZE
    dword khd.KHD_KIND_REG,        reggen.amd_g_REG_COUNT,      sec_regs - khd_base,    khd.KhdReg.SIZE
    dword khd.KHD_KIND_FIELD,      reggen.amd_g_FIELD_COUNT,    sec_fields - khd_base,  khd.KhdField.SIZE
    dword khd.KHD_KIND_ENUM,       (sec_enums_end - sec_enums) >> 4, sec_enums - khd_base, khd.KhdEnum.SIZE
    dword khd.KHD_KIND_PKT_FAMILY, AMD_FAM_COUNT,               sec_fam - khd_base,     khd.KhdPktFamily.SIZE
    dword khd.KHD_KIND_PKT_OPCODE, AMD_OP_COUNT,                sec_ops - khd_base,     khd.KhdPktOpcode.SIZE
    dword khd.KHD_KIND_PKT_FIELD,  98, sec_pflds - khd_base, khd.KhdPktField.SIZE
    dword khd.KHD_KIND_PROTOCOL,   AMD_PROTO_COUNT,             sec_proto - khd_base,   khd.KhdProtocol.SIZE

// ============================================================================
// Devices (3 * 32 bytes)
// ============================================================================
sec_dev:
    // gfx1032 (Navi 22, RDNA2)
    dword s_dev_gfx1032 - khd_base, khd.KHD_VENDOR_AMD, 0x1032, khd.KHD_GEN_AMD_GFX103
    word  khd.KHD_FAM_AMD_TYPE3, khd.KHD_SPACE_AMD_SH
    dword s_prov_amd - khd_base, 1, 0
    // gfx1036 (Raphael, RDNA2)
    dword s_dev_gfx1036 - khd_base, khd.KHD_VENDOR_AMD, 0x1036, khd.KHD_GEN_AMD_GFX103
    word  khd.KHD_FAM_AMD_TYPE3, khd.KHD_SPACE_AMD_SH
    dword s_prov_amd - khd_base, 1, 0
    // gfx1100 (Navi 31, RDNA3)
    dword s_dev_gfx1100 - khd_base, khd.KHD_VENDOR_AMD, 0x1100, khd.KHD_GEN_AMD_GFX11
    word  khd.KHD_FAM_AMD_TYPE3, khd.KHD_SPACE_AMD_SH
    dword s_prov_amd - khd_base, 1, 0

// ============================================================================
// Address Spaces (4 * 24 bytes)
// ============================================================================
sec_space:
    dword khd.KHD_SPACE_AMD_MMIO,    s_sp_mmio - khd_base
    qword 0x00000000
    word  1, 32
    dword khd.KHD_SPACE_F_LITTLE_ENDIAN | khd.KHD_SPACE_F_PRIVILEGED

    dword khd.KHD_SPACE_AMD_SH,      s_sp_sh - khd_base
    qword 0x0000b000
    word  1, 32
    dword khd.KHD_SPACE_F_LITTLE_ENDIAN

    dword khd.KHD_SPACE_AMD_CONTEXT, s_sp_ctx - khd_base
    qword 0x00028000
    word  1, 32
    dword khd.KHD_SPACE_F_LITTLE_ENDIAN

    dword khd.KHD_SPACE_AMD_UCONFIG, s_sp_ucfg - khd_base
    qword 0x00030000
    word  1, 32
    dword khd.KHD_SPACE_F_LITTLE_ENDIAN

// ============================================================================
// Packet Families (3 * 32 bytes)
// ============================================================================
sec_fam:
    // AMD PM4 Type-3: hdr[31:30]=3, count=hdr[29:16]+1, opcode=hdr[15:8], special NOP=0xffff1000
    dword khd.KHD_FAM_AMD_TYPE3, s_fam_t3 - khd_base
    dword 0xc0000000, 0xc0000000
    byte  16, 14, 1, 8, 8, khd.KHD_PKTF_AMD_NOP_3FFF
    word  0
    dword 0xffff1000, khd.KHD_GEN_ALL

    // AMD PM4 Type-2: hdr[31:30]=2, header-only filler
    dword khd.KHD_FAM_AMD_TYPE2, s_fam_t2 - khd_base
    dword 0xc0000000, 0x80000000
    byte  0, 0, 0, 0, 0, khd.KHD_PKTF_HEADER_ONLY
    word  0
    dword 0, khd.KHD_GEN_ALL

    // AMD PM4 Type-0: hdr[31:30]=0, count=hdr[29:16]+1, base_reg=hdr[15:0] (dword index)
    dword khd.KHD_FAM_AMD_TYPE0, s_fam_t0 - khd_base
    dword 0xc0000000, 0x00000000
    byte  16, 14, 1, 0, 16, khd.KHD_PKTF_REG_WRITE_HDR
    word  khd.KHD_SPACE_AMD_MMIO
    dword 0, khd.KHD_GEN_ALL

// ============================================================================
// Registers & Fields (generated from std/gpu/amd/gfx10*_regs.asm, pre-sorted)
// ============================================================================
sec_regs:
    emit reggen.regs(base=khd_base)

sec_fields:
    emit reggen.fields(base=khd_base)

// ============================================================================
// Enumerations (sorted ascending by value within each slice)
// ============================================================================
sec_enums:
en_event_type:
    qword 0x04
    dword s_ev_cache_flush_ts - khd_base, khd.KHD_GEN_ALL
    qword 0x06
    dword s_ev_cache_flush - khd_base, khd.KHD_GEN_ALL
    qword 0x07
    dword s_ev_cs_partial_flush - khd_base, khd.KHD_GEN_ALL
    qword 0x0f
    dword s_ev_vs_partial_flush - khd_base, khd.KHD_GEN_ALL
    qword 0x10
    dword s_ev_ps_partial_flush - khd_base, khd.KHD_GEN_ALL
    qword 0x14
    dword s_ev_cache_flush_inv_ts - khd_base, khd.KHD_GEN_ALL
    qword 0x15
    dword s_ev_zpass_done - khd_base, khd.KHD_GEN_ALL
    qword 0x16
    dword s_ev_cache_flush_inv - khd_base, khd.KHD_GEN_ALL
    qword 0x28
    dword s_ev_bottom_of_pipe_ts - khd_base, khd.KHD_GEN_ALL
    qword 0x2a
    dword s_ev_db_cache_flush_inv - khd_base, khd.KHD_GEN_ALL
    qword 0x2d
    dword s_ev_flush_inv_cb_ts - khd_base, khd.KHD_GEN_ALL
    qword 0x2f
    dword s_ev_cs_done - khd_base, khd.KHD_GEN_ALL
    qword 0x30
    dword s_ev_ps_done - khd_base, khd.KHD_GEN_ALL
en_event_type_end:

en_event_index:
    qword 0
    dword s_evi_other - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_evi_zpass - khd_base, khd.KHD_GEN_ALL
    qword 4
    dword s_evi_partial_flush - khd_base, khd.KHD_GEN_ALL
    qword 5
    dword s_evi_eop - khd_base, khd.KHD_GEN_ALL
en_event_index_end:

en_wd_dst_sel:
    qword 0
    dword s_wd_reg - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_wd_mem_grbm - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_wd_tc_l2 - khd_base, khd.KHD_GEN_ALL
    qword 5
    dword s_wd_mem_async - khd_base, khd.KHD_GEN_ALL
en_wd_dst_sel_end:

en_engine_sel:
    qword 0
    dword s_eng_me - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_eng_pfp - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_eng_ce - khd_base, khd.KHD_GEN_ALL
en_engine_sel_end:

en_eop_data_sel:
    qword 0
    dword s_ds_discard - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_ds_val32 - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_ds_val64 - khd_base, khd.KHD_GEN_ALL
    qword 3
    dword s_ds_timestamp - khd_base, khd.KHD_GEN_ALL
en_eop_data_sel_end:

en_wait_func:
    qword 0
    dword s_wf_always - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_wf_lt - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_wf_le - khd_base, khd.KHD_GEN_ALL
    qword 3
    dword s_wf_eq - khd_base, khd.KHD_GEN_ALL
    qword 4
    dword s_wf_ne - khd_base, khd.KHD_GEN_ALL
    qword 5
    dword s_wf_ge - khd_base, khd.KHD_GEN_ALL
    qword 6
    dword s_wf_gt - khd_base, khd.KHD_GEN_ALL
en_wait_func_end:

en_idx_type:
    qword 0
    dword s_idx16 - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_idx32 - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_idx8 - khd_base, khd.KHD_GEN_ALL
en_idx_type_end:

en_gcr_seq:
    qword 0
    dword s_seq_par - khd_base, khd.KHD_GEN_ALL
    qword 1
    dword s_seq_fwd - khd_base, khd.KHD_GEN_ALL
    qword 2
    dword s_seq_rev - khd_base, khd.KHD_GEN_ALL
en_gcr_seq_end:
    emit reggen.enums(base=khd_base)
sec_enums_end:

// ============================================================================
// Packet Body Fields (24 bytes each)
// ============================================================================
sec_pflds:
pf_set_base:
    dword s_f_base_idx - khd_base
    byte  0, 0, 4, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_set_base_end:

pf_dispatch_direct:
    dword s_f_dim_x - khd_base
    byte  0, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dim_y - khd_base
    byte  1, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dim_z - khd_base
    byte  2, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_cs_en - khd_base
    byte  3, 0, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_force_start - khd_base
    byte  3, 2, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_use_th_dim - khd_base
    byte  3, 5, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_cs_w32 - khd_base
    byte  3, 15, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_dispatch_direct_end:

pf_dispatch_indirect:
    dword s_f_data_off - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_initiator - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_dispatch_indirect_end:

pf_index_base:
    dword s_f_addr_lo - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_index_base_end:

pf_draw_index_2:
    dword s_f_max_size - khd_base
    byte  0, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_idx_cnt - khd_base
    byte  3, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_initiator - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_draw_index_2_end:

pf_context_control:
    dword s_f_load_ctl - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_shadow_ctl - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_context_control_end:

pf_index_type:
    dword s_f_idx_type - khd_base
    byte  0, 0, 2, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_idx_type - khd_base, (en_idx_type_end - en_idx_type) >> 4, 0
pf_index_type_end:

pf_draw_index_auto:
    dword s_f_idx_cnt - khd_base
    byte  0, 0, 32, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_initiator - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_draw_index_auto_end:

pf_write_data:
    dword s_f_dst_sel - khd_base
    byte  0, 8, 4, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_wd_dst_sel - khd_base, (en_wd_dst_sel_end - en_wd_dst_sel) >> 4, 0
    dword s_f_addr_no_incr - khd_base
    byte  0, 16, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_wr_confirm - khd_base
    byte  0, 20, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_engine_sel - khd_base
    byte  0, 30, 2, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_engine_sel - khd_base, (en_engine_sel_end - en_engine_sel) >> 4, 0
    dword s_f_dst_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_data - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_REPEAT
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_write_data_end:

pf_wait_reg_mem:
    dword s_f_func - khd_base
    byte  0, 0, 3, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_wait_func - khd_base, (en_wait_func_end - en_wait_func) >> 4, 0
    dword s_f_mem_space - khd_base
    byte  0, 4, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_engine_sel - khd_base
    byte  0, 8, 1, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_engine_sel - khd_base, 2, 0
    dword s_f_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_ref - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_mask - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_poll_int - khd_base
    byte  5, 0, 16, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_wait_reg_mem_end:

pf_indirect_buffer:
    dword s_f_ib_lo - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_ib_hi - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_ib_size - khd_base
    byte  2, 0, 20, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_chain - khd_base
    byte  2, 20, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_valid - khd_base
    byte  2, 23, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_vmid - khd_base
    byte  2, 24, 4, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_indirect_buffer_end:

pf_copy_data:
    dword s_f_src_sel - khd_base
    byte  0, 0, 4, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_sel - khd_base
    byte  0, 8, 4, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_wr_confirm - khd_base
    byte  0, 20, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_src_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_src_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_addr_lo - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_addr_hi - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_copy_data_end:

pf_event_write:
    dword s_f_ev_type - khd_base
    byte  0, 0, 6, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_event_type - khd_base, (en_event_type_end - en_event_type) >> 4, 0
    dword s_f_ev_idx - khd_base
    byte  0, 8, 4, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_event_index - khd_base, (en_event_index_end - en_event_index) >> 4, 0
pf_event_write_end:

pf_release_mem:
    dword s_f_ev_type - khd_base
    byte  0, 0, 6, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_event_type - khd_base, (en_event_type_end - en_event_type) >> 4, 0
    dword s_f_ev_idx - khd_base
    byte  0, 8, 4, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_event_index - khd_base, (en_event_index_end - en_event_index) >> 4, 0
    // RDNA2 (gfx10.3) vs RDNA3 (gfx11) GCR differences on word 0
    dword s_f_glm_wb - khd_base
    byte  0, 12, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX103, 0, 0, 0
    dword s_f_glm_inv - khd_base
    byte  0, 13, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX103, 0, 0, 0
    dword s_f_glv_inv - khd_base
    byte  0, 14, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl1_inv - khd_base
    byte  0, 15, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl2_inv - khd_base
    byte  0, 20, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl2_wb - khd_base
    byte  0, 21, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    // RDNA3 (gfx11) adds PWS enable bit in word 0 bit 26
    dword s_f_pws_ena - khd_base
    byte  0, 26, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX11, 0, 0, 0
    // Word 1: dst_sel, int_sel, data_sel
    dword s_f_dst_sel - khd_base
    byte  1, 16, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_int_sel - khd_base
    byte  1, 24, 3, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_data_sel - khd_base
    byte  1, 29, 3, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_eop_data_sel - khd_base, (en_eop_data_sel_end - en_eop_data_sel) >> 4, 0
    // Words 2..6: addr_lo, addr_hi, data_lo, data_hi, int_ctxid
    dword s_f_addr_lo - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_data_lo - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_data_hi - khd_base
    byte  5, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_int_ctxid - khd_base
    byte  6, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_release_mem_end:

pf_dma_data:
    dword s_f_engine_sel - khd_base
    byte  0, 0, 1, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_engine_sel - khd_base, 2, 0
    dword s_f_dst_sel - khd_base
    byte  0, 20, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_src_sel - khd_base
    byte  0, 29, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_cp_sync - khd_base
    byte  0, 31, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_src_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_src_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_addr_lo - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_dst_addr_hi - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_byte_cnt - khd_base
    byte  5, 0, 26, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_dma_data_end:

pf_acquire_mem:
    // RDNA3 (gfx11) PWS control in word 0 bit 31
    dword s_f_pws_ena - khd_base
    byte  0, 31, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX11, 0, 0, 0
    dword s_f_coher_sz - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_coher_base_lo - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_coher_base_hi - khd_base
    byte  4, 0, 24, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    // Word 6: GCR_CNTL
    dword s_f_gli_inv - khd_base
    byte  6, 0, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_glm_wb - khd_base
    byte  6, 4, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX103, 0, 0, 0
    dword s_f_glm_inv - khd_base
    byte  6, 5, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_AMD_GFX103, 0, 0, 0
    dword s_f_glk_wb - khd_base
    byte  6, 6, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_glk_inv - khd_base
    byte  6, 7, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_glv_inv - khd_base
    byte  6, 8, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl1_inv - khd_base
    byte  6, 9, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl2_inv - khd_base
    byte  6, 14, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gl2_wb - khd_base
    byte  6, 15, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_gcr_seq - khd_base
    byte  6, 16, 2, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ALL, en_gcr_seq - khd_base, (en_gcr_seq_end - en_gcr_seq) >> 4, 0
pf_acquire_mem_end:

pf_load_reg:
    dword s_f_addr_lo - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_reg_off - khd_base
    byte  2, 0, 16, khd.KHD_PFLD_HEX | khd.KHD_PFLD_REG_OFFSET
    dword khd.KHD_GEN_ALL, 0, 0, 0
    dword s_f_num_dw - khd_base
    byte  3, 0, 14, 0
    dword khd.KHD_GEN_ALL, 0, 0, 0
pf_load_reg_end:
sec_pflds_end:

// ============================================================================
// Packet Opcodes (37 * 40 bytes, STRICTLY SORTED by (family_id, opcode))
// ============================================================================
sec_ops:
    // 0x10 PKT3_NOP
    dword khd.KHD_FAM_AMD_TYPE3, 0x10, s_op_nop - khd_base, khd.KHD_GEN_ALL
    word  0, 0xffff
    dword khd.KHD_OPF_NOP
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x11 PKT3_SET_BASE
    dword khd.KHD_FAM_AMD_TYPE3, 0x11, s_op_set_base - khd_base, khd.KHD_GEN_ALL
    word  3, 3
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_set_base - khd_base, 3

    // 0x12 PKT3_CLEAR_STATE
    dword khd.KHD_FAM_AMD_TYPE3, 0x12, s_op_clear_state - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x13 PKT3_INDEX_BUFFER_SIZE
    dword khd.KHD_FAM_AMD_TYPE3, 0x13, s_op_idx_buf_sz - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x15 PKT3_DISPATCH_DIRECT
    dword khd.KHD_FAM_AMD_TYPE3, 0x15, s_op_dispatch_direct - khd_base, khd.KHD_GEN_ALL
    word  4, 4
    dword khd.KHD_OPF_DISPATCH
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_dispatch_direct - khd_base, 7

    // 0x16 PKT3_DISPATCH_INDIRECT
    dword khd.KHD_FAM_AMD_TYPE3, 0x16, s_op_dispatch_indirect - khd_base, khd.KHD_GEN_ALL
    word  2, 2
    dword khd.KHD_OPF_DISPATCH
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_dispatch_indirect - khd_base, 2

    // 0x24 PKT3_DRAW_INDIRECT
    dword khd.KHD_FAM_AMD_TYPE3, 0x24, s_op_draw_indirect - khd_base, khd.KHD_GEN_ALL
    word  5, 5
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x25 PKT3_DRAW_INDEX_INDIRECT
    dword khd.KHD_FAM_AMD_TYPE3, 0x25, s_op_draw_idx_indirect - khd_base, khd.KHD_GEN_ALL
    word  5, 5
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x26 PKT3_INDEX_BASE
    dword khd.KHD_FAM_AMD_TYPE3, 0x26, s_op_idx_base - khd_base, khd.KHD_GEN_ALL
    word  2, 2
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_index_base - khd_base, 2

    // 0x27 PKT3_DRAW_INDEX_2
    dword khd.KHD_FAM_AMD_TYPE3, 0x27, s_op_draw_idx2 - khd_base, khd.KHD_GEN_ALL
    word  5, 5
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_draw_index_2 - khd_base, 5

    // 0x28 PKT3_CONTEXT_CONTROL
    dword khd.KHD_FAM_AMD_TYPE3, 0x28, s_op_ctx_ctl - khd_base, khd.KHD_GEN_ALL
    word  2, 2
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_context_control - khd_base, 2

    // 0x2a PKT3_INDEX_TYPE
    dword khd.KHD_FAM_AMD_TYPE3, 0x2a, s_op_idx_type - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_index_type - khd_base, 1

    // 0x2c PKT3_DRAW_INDIRECT_MULTI
    dword khd.KHD_FAM_AMD_TYPE3, 0x2c, s_op_draw_ind_multi - khd_base, khd.KHD_GEN_ALL
    word  8, 9
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x2d PKT3_DRAW_INDEX_AUTO
    dword khd.KHD_FAM_AMD_TYPE3, 0x2d, s_op_draw_idx_auto - khd_base, khd.KHD_GEN_ALL
    word  2, 2
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_draw_index_auto - khd_base, 2

    // 0x2f PKT3_NUM_INSTANCES
    dword khd.KHD_FAM_AMD_TYPE3, 0x2f, s_op_num_inst - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x33 PKT3_INDIRECT_BUFFER_CONST
    dword khd.KHD_FAM_AMD_TYPE3, 0x33, s_op_ib_const - khd_base, khd.KHD_GEN_ALL
    word  3, 3
    dword khd.KHD_OPF_NESTED_IB
    word  0
    byte  0, 1, 2, 20, 0, 0
    dword pf_indirect_buffer - khd_base, 6

    // 0x37 PKT3_WRITE_DATA
    dword khd.KHD_FAM_AMD_TYPE3, 0x37, s_op_write_data - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_write_data - khd_base, 7

    // 0x38 PKT3_DRAW_INDEX_INDIRECT_MULTI
    dword khd.KHD_FAM_AMD_TYPE3, 0x38, s_op_draw_idx_ind_multi - khd_base, khd.KHD_GEN_ALL
    word  8, 9
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x3c PKT3_WAIT_REG_MEM
    dword khd.KHD_FAM_AMD_TYPE3, 0x3c, s_op_wait_reg_mem - khd_base, khd.KHD_GEN_ALL
    word  6, 6
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_wait_reg_mem - khd_base, 8

    // 0x3f PKT3_INDIRECT_BUFFER
    dword khd.KHD_FAM_AMD_TYPE3, 0x3f, s_op_ib - khd_base, khd.KHD_GEN_ALL
    word  3, 3
    dword khd.KHD_OPF_NESTED_IB
    word  0
    byte  0, 1, 2, 20, 0, 0
    dword pf_indirect_buffer - khd_base, 6

    // 0x40 PKT3_COPY_DATA
    dword khd.KHD_FAM_AMD_TYPE3, 0x40, s_op_copy_data - khd_base, khd.KHD_GEN_ALL
    word  5, 5
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_copy_data - khd_base, 7

    // 0x42 PKT3_PFP_SYNC_ME
    dword khd.KHD_FAM_AMD_TYPE3, 0x42, s_op_pfp_sync_me - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x46 PKT3_EVENT_WRITE
    dword khd.KHD_FAM_AMD_TYPE3, 0x46, s_op_event_write - khd_base, khd.KHD_GEN_ALL
    word  1, 4
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_event_write - khd_base, 2

    // 0x47 PKT3_EVENT_WRITE_EOP
    dword khd.KHD_FAM_AMD_TYPE3, 0x47, s_op_event_write_eop - khd_base, khd.KHD_GEN_ALL
    word  5, 5
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_event_write - khd_base, 2

    // 0x48 PKT3_EVENT_WRITE_EOS
    dword khd.KHD_FAM_AMD_TYPE3, 0x48, s_op_event_write_eos - khd_base, khd.KHD_GEN_ALL
    word  4, 4
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_event_write - khd_base, 2

    // 0x49 PKT3_RELEASE_MEM
    dword khd.KHD_FAM_AMD_TYPE3, 0x49, s_op_release_mem - khd_base, khd.KHD_GEN_ALL
    word  7, 7
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_release_mem - khd_base, 17

    // 0x4a PKT3_PREAMBLE_CNTL
    dword khd.KHD_FAM_AMD_TYPE3, 0x4a, s_op_preamble_cntl - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x50 PKT3_DMA_DATA
    dword khd.KHD_FAM_AMD_TYPE3, 0x50, s_op_dma_data - khd_base, khd.KHD_GEN_ALL
    word  6, 6
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_dma_data - khd_base, 9

    // 0x58 PKT3_ACQUIRE_MEM
    dword khd.KHD_FAM_AMD_TYPE3, 0x58, s_op_acquire_mem - khd_base, khd.KHD_GEN_ALL
    word  7, 7
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_acquire_mem - khd_base, 14

    // 0x5e PKT3_LOAD_UCONFIG_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x5e, s_op_load_ucfg_reg - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword 0
    word  khd.KHD_SPACE_AMD_UCONFIG
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0x5f PKT3_LOAD_SH_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x5f, s_op_load_sh_reg - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword 0
    word  khd.KHD_SPACE_AMD_SH
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0x60 PKT3_LOAD_CONFIG_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x60, s_op_load_cfg_reg - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword 0
    word  khd.KHD_SPACE_AMD_MMIO
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0x61 PKT3_LOAD_CONTEXT_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x61, s_op_load_ctx_reg - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword 0
    word  khd.KHD_SPACE_AMD_CONTEXT
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0x63 PKT3_LOAD_SH_REG_INDEX
    dword khd.KHD_FAM_AMD_TYPE3, 0x63, s_op_load_sh_reg_idx - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword khd.KHD_OPF_REG_INDEXED
    word  khd.KHD_SPACE_AMD_SH
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0x69 PKT3_SET_CONTEXT_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x69, s_op_set_ctx_reg - khd_base, khd.KHD_GEN_ALL
    word  2, 0xffff
    dword khd.KHD_OPF_REG_WRITE
    word  khd.KHD_SPACE_AMD_CONTEXT
    byte  0, 0, 0, 0, 0, 1
    dword 0, 0

    // 0x76 PKT3_SET_SH_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x76, s_op_set_sh_reg - khd_base, khd.KHD_GEN_ALL
    word  2, 0xffff
    dword khd.KHD_OPF_REG_WRITE
    word  khd.KHD_SPACE_AMD_SH
    byte  0, 0, 0, 0, 0, 1
    dword 0, 0

    // 0x79 PKT3_SET_UCONFIG_REG
    dword khd.KHD_FAM_AMD_TYPE3, 0x79, s_op_set_ucfg_reg - khd_base, khd.KHD_GEN_ALL
    word  2, 0xffff
    dword khd.KHD_OPF_REG_WRITE
    word  khd.KHD_SPACE_AMD_UCONFIG
    byte  0, 0, 0, 0, 0, 1
    dword 0, 0

    // 0x7a PKT3_SET_UCONFIG_REG_INDEX
    dword khd.KHD_FAM_AMD_TYPE3, 0x7a, s_op_set_ucfg_reg_idx - khd_base, khd.KHD_GEN_ALL
    word  2, 0xffff
    dword khd.KHD_OPF_REG_WRITE | khd.KHD_OPF_REG_INDEXED
    word  khd.KHD_SPACE_AMD_UCONFIG
    byte  0, 0, 0, 0, 0, 1
    dword 0, 0

    // 0x95 PKT3_HDP_FLUSH
    dword khd.KHD_FAM_AMD_TYPE3, 0x95, s_op_hdp_flush - khd_base, khd.KHD_GEN_ALL
    word  1, 1
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x9b PKT3_SET_SH_REG_INDEX
    dword khd.KHD_FAM_AMD_TYPE3, 0x9b, s_op_set_sh_reg_idx - khd_base, khd.KHD_GEN_ALL
    word  2, 0xffff
    dword khd.KHD_OPF_REG_WRITE | khd.KHD_OPF_REG_INDEXED
    word  khd.KHD_SPACE_AMD_SH
    byte  0, 0, 0, 0, 0, 1
    dword 0, 0

    // 0x9f PKT3_LOAD_CONTEXT_REG_INDEX
    dword khd.KHD_FAM_AMD_TYPE3, 0x9f, s_op_load_ctx_reg_idx - khd_base, khd.KHD_GEN_ALL
    word  4, 0xffff
    dword khd.KHD_OPF_REG_INDEXED
    word  khd.KHD_SPACE_AMD_CONTEXT
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_reg - khd_base, 4

    // 0xb8 PKT3_SET_CONTEXT_REG_PAIRS (RDNA3 / gfx11 only)
    dword khd.KHD_FAM_AMD_TYPE3, 0xb8, s_op_set_ctx_pairs - khd_base, khd.KHD_GEN_AMD_GFX11
    word  2, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0xb9 PKT3_SET_SH_REG_PAIRS (RDNA3 / gfx11 only)
    dword khd.KHD_FAM_AMD_TYPE3, 0xb9, s_op_set_sh_pairs - khd_base, khd.KHD_GEN_AMD_GFX11
    word  2, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

// ============================================================================
// Protocols (AMD Compute Dispatch Sequence: 4 * 24 bytes)
// ============================================================================
sec_proto:
    // States: 0=IDLE, 1=PREAMBLE_OK, 2=ACQUIRED, 3=STATE_LOADED, 4=WORK_ISSUED
    // Preamble ordering: CONTEXT_CONTROL (0x28) / CLEAR_STATE (0x12) valid at stream start (0 -> 1)
    dword s_pr_ctx_ctl - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  0, 1
    dword 0x28, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    dword s_pr_clr_state - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  0, 1
    dword 0x12, khd.KHD_GEN_ALL, 0
    dword s_pr_clr_state - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  1, 1
    dword 0x12, khd.KHD_GEN_ALL, 0
    // ACQUIRE_MEM (0x58): valid from IDLE (0 -> 2) or PREAMBLE_OK (1 -> 2)
    dword s_pr_cs_inv - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  0, 2
    dword 0x58, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    dword s_pr_cs_inv - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  1, 2
    dword 0x58, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    // SET_SH_REG (0x76): loads shader state from PREAMBLE_OK or ACQUIRED (1/2 -> 3, repeatable)
    dword s_pr_cs_state - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  1, 3
    dword 0x76, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    dword s_pr_cs_state - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  2, 3
    dword 0x76, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    // DISPATCH_DIRECT (0x15): requires shader state loaded (3 -> 4, repeatable)
    dword s_pr_cs_disp - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  3, 4
    dword 0x15, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    // INDIRECT_BUFFER (0x3f): requires preamble/acquire (1 -> 1 or 2 -> 2, repeatable)
    dword s_pr_ib_chain - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  1, 1
    dword 0x3f, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    dword s_pr_ib_chain - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  2, 2
    dword 0x3f, khd.KHD_GEN_ALL, khd.KHD_PROTO_F_ALLOW_REPEAT
    // RELEASE_MEM (0x49): closes WORK_ISSUED (4 -> 0) or PREAMBLE_OK/IB (1 -> 0)
    dword s_pr_cs_rel - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  4, 0
    dword 0x49, khd.KHD_GEN_ALL, 0
    dword s_pr_cs_rel - khd_base, khd.KHD_FAM_AMD_TYPE3
    word  1, 0
    dword 0x49, khd.KHD_GEN_ALL, 0

// ============================================================================
// String Pool (NUL-terminated ASCII)
// ============================================================================
sec_str:
    emit reggen.strings

s_dev_gfx1032:          byte "amd_gfx1032_navi22", 0
s_dev_gfx1036:          byte "amd_gfx1036_raphael", 0
s_dev_gfx1100:          byte "amd_gfx1100_navi31", 0
s_prov_amd:             byte "Mesa sid.h + pkt3.json + gfx103.json (via std/gpu/amd/*_regs.asm)", 0

s_sp_mmio:              byte "MMIO", 0
s_sp_sh:                byte "SH", 0
s_sp_ctx:               byte "CONTEXT", 0
s_sp_ucfg:              byte "UCONFIG", 0

s_fam_t3:               byte "AMD_PM4_TYPE3", 0
s_fam_t2:               byte "AMD_PM4_TYPE2", 0
s_fam_t0:               byte "AMD_PM4_TYPE0", 0

s_ev_cache_flush_ts:    byte "CACHE_FLUSH_TS", 0
s_ev_cache_flush:       byte "CACHE_FLUSH", 0
s_ev_cs_partial_flush:  byte "CS_PARTIAL_FLUSH", 0
s_ev_vs_partial_flush:  byte "VS_PARTIAL_FLUSH", 0
s_ev_ps_partial_flush:  byte "PS_PARTIAL_FLUSH", 0
s_ev_cache_flush_inv_ts: byte "CACHE_FLUSH_AND_INV_TS_EVENT", 0
s_ev_zpass_done:        byte "ZPASS_DONE", 0
s_ev_cache_flush_inv:   byte "CACHE_FLUSH_AND_INV_EVENT", 0
s_ev_bottom_of_pipe_ts: byte "BOTTOM_OF_PIPE_TS", 0
s_ev_db_cache_flush_inv: byte "DB_CACHE_FLUSH_AND_INV", 0
s_ev_flush_inv_cb_ts:   byte "FLUSH_AND_INV_CB_DATA_TS", 0
s_ev_cs_done:           byte "CS_DONE", 0
s_ev_ps_done:           byte "PS_DONE", 0

s_evi_other:            byte "OTHER", 0
s_evi_zpass:            byte "ZPASS_DONE", 0
s_evi_partial_flush:    byte "PARTIAL_FLUSH", 0
s_evi_eop:              byte "EOP", 0

s_wd_reg:               byte "MEM_REG", 0
s_wd_mem_grbm:          byte "MEM_GRBM", 0
s_wd_tc_l2:             byte "TC_L2", 0
s_wd_mem_async:         byte "MEM_ASYNC", 0

s_eng_me:               byte "ME", 0
s_eng_pfp:              byte "PFP", 0
s_eng_ce:               byte "CE", 0

s_ds_discard:           byte "DISCARD", 0
s_ds_val32:             byte "VALUE_32", 0
s_ds_val64:             byte "VALUE_64", 0
s_ds_timestamp:         byte "TIMESTAMP", 0

s_wf_always:            byte "ALWAYS", 0
s_wf_lt:                byte "LT", 0
s_wf_le:                byte "LE", 0
s_wf_eq:                byte "EQ", 0
s_wf_ne:                byte "NE", 0
s_wf_ge:                byte "GE", 0
s_wf_gt:                byte "GT", 0

s_idx16:                byte "VGT_INDEX_16", 0
s_idx32:                byte "VGT_INDEX_32", 0
s_idx8:                 byte "VGT_INDEX_8", 0

s_seq_par:              byte "PARALLEL", 0
s_seq_fwd:              byte "FORWARD", 0
s_seq_rev:              byte "REVERSE", 0

s_f_base_idx:           byte "base_index", 0
s_f_addr_lo:            byte "addr_lo", 0
s_f_addr_hi:            byte "addr_hi", 0
s_f_dim_x:              byte "dim_x", 0
s_f_dim_y:              byte "dim_y", 0
s_f_dim_z:              byte "dim_z", 0
s_f_cs_en:              byte "COMPUTE_SHADER_EN", 0
s_f_force_start:        byte "FORCE_START_AT_000", 0
s_f_use_th_dim:         byte "USE_THREAD_DIM", 0
s_f_cs_w32:             byte "CS_W32_EN", 0
s_f_data_off:           byte "data_offset", 0
s_f_initiator:          byte "initiator", 0
s_f_max_size:           byte "max_size", 0
s_f_idx_cnt:            byte "index_count", 0
s_f_load_ctl:           byte "load_control", 0
s_f_shadow_ctl:         byte "shadow_control", 0
s_f_idx_type:           byte "index_type", 0
s_f_dst_sel:            byte "dst_sel", 0
s_f_src_sel:            byte "src_sel", 0
s_f_addr_no_incr:       byte "addr_no_incr", 0
s_f_wr_confirm:         byte "wr_confirm", 0
s_f_engine_sel:         byte "engine_sel", 0
s_f_dst_addr_lo:        byte "dst_addr_lo", 0
s_f_dst_addr_hi:        byte "dst_addr_hi", 0
s_f_src_addr_lo:        byte "src_addr_lo", 0
s_f_src_addr_hi:        byte "src_addr_hi", 0
s_f_data:               byte "data", 0
s_f_func:               byte "function", 0
s_f_mem_space:          byte "mem_space", 0
s_f_ref:                byte "reference", 0
s_f_mask:               byte "mask", 0
s_f_poll_int:           byte "poll_interval", 0
s_f_ib_lo:              byte "ib_base_lo", 0
s_f_ib_hi:              byte "ib_base_hi", 0
s_f_ib_size:            byte "ib_size_dw", 0
s_f_chain:              byte "chain", 0
s_f_valid:              byte "valid", 0
s_f_vmid:               byte "vmid", 0
s_f_ev_type:            byte "event_type", 0
s_f_ev_idx:             byte "event_index", 0
s_f_glm_wb:             byte "GLM_WB", 0
s_f_glm_inv:            byte "GLM_INV", 0
s_f_glk_wb:             byte "GLK_WB", 0
s_f_glk_inv:            byte "GLK_INV", 0
s_f_glv_inv:            byte "GLV_INV", 0
s_f_gl1_inv:            byte "GL1_INV", 0
s_f_gl2_inv:            byte "GL2_INV", 0
s_f_gl2_wb:             byte "GL2_WB", 0
s_f_gli_inv:            byte "GLI_INV", 0
s_f_gcr_seq:            byte "GCR_SEQ", 0
s_f_pws_ena:            byte "PWS_ENA", 0
s_f_int_sel:            byte "int_sel", 0
s_f_data_sel:           byte "data_sel", 0
s_f_data_lo:            byte "data_lo", 0
s_f_data_hi:            byte "data_hi", 0
s_f_int_ctxid:          byte "int_ctxid", 0
s_f_cp_sync:            byte "cp_sync", 0
s_f_byte_cnt:           byte "byte_count", 0
s_f_coher_sz:           byte "coher_size", 0
s_f_coher_base_lo:      byte "coher_base_lo", 0
s_f_coher_base_hi:      byte "coher_base_hi", 0
s_f_reg_off:            byte "reg_offset", 0
s_f_num_dw:             byte "num_dwords", 0

s_op_nop:               byte "PKT3_NOP", 0
s_op_set_base:          byte "PKT3_SET_BASE", 0
s_op_clear_state:       byte "PKT3_CLEAR_STATE", 0
s_op_idx_buf_sz:        byte "PKT3_INDEX_BUFFER_SIZE", 0
s_op_dispatch_direct:   byte "PKT3_DISPATCH_DIRECT", 0
s_op_dispatch_indirect: byte "PKT3_DISPATCH_INDIRECT", 0
s_op_draw_indirect:     byte "PKT3_DRAW_INDIRECT", 0
s_op_draw_idx_indirect: byte "PKT3_DRAW_INDEX_INDIRECT", 0
s_op_idx_base:          byte "PKT3_INDEX_BASE", 0
s_op_draw_idx2:         byte "PKT3_DRAW_INDEX_2", 0
s_op_ctx_ctl:           byte "PKT3_CONTEXT_CONTROL", 0
s_op_idx_type:          byte "PKT3_INDEX_TYPE", 0
s_op_draw_ind_multi:    byte "PKT3_DRAW_INDIRECT_MULTI", 0
s_op_draw_idx_auto:     byte "PKT3_DRAW_INDEX_AUTO", 0
s_op_num_inst:          byte "PKT3_NUM_INSTANCES", 0
s_op_ib_const:          byte "PKT3_INDIRECT_BUFFER_CONST", 0
s_op_write_data:        byte "PKT3_WRITE_DATA", 0
s_op_draw_idx_ind_multi: byte "PKT3_DRAW_INDEX_INDIRECT_MULTI", 0
s_op_wait_reg_mem:      byte "PKT3_WAIT_REG_MEM", 0
s_op_ib:                byte "PKT3_INDIRECT_BUFFER", 0
s_op_copy_data:         byte "PKT3_COPY_DATA", 0
s_op_pfp_sync_me:       byte "PKT3_PFP_SYNC_ME", 0
s_op_event_write:       byte "PKT3_EVENT_WRITE", 0
s_op_event_write_eop:   byte "PKT3_EVENT_WRITE_EOP", 0
s_op_event_write_eos:   byte "PKT3_EVENT_WRITE_EOS", 0
s_op_release_mem:       byte "PKT3_RELEASE_MEM", 0
s_op_preamble_cntl:     byte "PKT3_PREAMBLE_CNTL", 0
s_op_dma_data:          byte "PKT3_DMA_DATA", 0
s_op_acquire_mem:       byte "PKT3_ACQUIRE_MEM", 0
s_op_load_ucfg_reg:     byte "PKT3_LOAD_UCONFIG_REG", 0
s_op_load_sh_reg:       byte "PKT3_LOAD_SH_REG", 0
s_op_load_cfg_reg:      byte "PKT3_LOAD_CONFIG_REG", 0
s_op_load_ctx_reg:      byte "PKT3_LOAD_CONTEXT_REG", 0
s_op_load_sh_reg_idx:   byte "PKT3_LOAD_SH_REG_INDEX", 0
s_op_set_ctx_reg:       byte "PKT3_SET_CONTEXT_REG", 0
s_op_set_sh_reg:        byte "PKT3_SET_SH_REG", 0
s_op_set_ucfg_reg:      byte "PKT3_SET_UCONFIG_REG", 0
s_op_set_ucfg_reg_idx:  byte "PKT3_SET_UCONFIG_REG_INDEX", 0
s_op_hdp_flush:         byte "PKT3_HDP_FLUSH", 0
s_op_set_sh_reg_idx:    byte "PKT3_SET_SH_REG_INDEX", 0
s_op_load_ctx_reg_idx:  byte "PKT3_LOAD_CONTEXT_REG_INDEX", 0
s_op_set_ctx_pairs:     byte "PKT3_SET_CONTEXT_REG_PAIRS", 0
s_op_set_sh_pairs:      byte "PKT3_SET_SH_REG_PAIRS", 0

s_pr_ctx_ctl:           byte "preamble_context_control", 0
s_pr_clr_state:         byte "preamble_clear_state", 0
s_pr_ib_chain:          byte "ib_chain", 0
s_pr_cs_inv:            byte "cs_invalidate", 0
s_pr_cs_state:          byte "cs_program_sh", 0
s_pr_cs_disp:           byte "cs_dispatch", 0
s_pr_cs_rel:            byte "cs_release", 0
sec_str_end:
khd_end:

// Compile-time section size checks
assert sec_pflds_end - sec_pflds == 98 * khd.KhdPktField.SIZE
assert pf_load_reg_end - pf_load_reg == 4 * khd.KhdPktField.SIZE
assert pf_set_base_end - pf_set_base == 3 * khd.KhdPktField.SIZE
assert pf_dispatch_direct_end - pf_dispatch_direct == 7 * khd.KhdPktField.SIZE
assert pf_dispatch_indirect_end - pf_dispatch_indirect == 2 * khd.KhdPktField.SIZE
assert pf_index_base_end - pf_index_base == 2 * khd.KhdPktField.SIZE
assert pf_draw_index_2_end - pf_draw_index_2 == 5 * khd.KhdPktField.SIZE
assert pf_context_control_end - pf_context_control == 2 * khd.KhdPktField.SIZE
assert pf_index_type_end - pf_index_type == 1 * khd.KhdPktField.SIZE
assert pf_draw_index_auto_end - pf_draw_index_auto == 2 * khd.KhdPktField.SIZE
assert pf_write_data_end - pf_write_data == 7 * khd.KhdPktField.SIZE
assert pf_wait_reg_mem_end - pf_wait_reg_mem == 8 * khd.KhdPktField.SIZE
assert pf_indirect_buffer_end - pf_indirect_buffer == 6 * khd.KhdPktField.SIZE
assert pf_copy_data_end - pf_copy_data == 7 * khd.KhdPktField.SIZE
assert pf_event_write_end - pf_event_write == 2 * khd.KhdPktField.SIZE
assert pf_release_mem_end - pf_release_mem == 17 * khd.KhdPktField.SIZE
assert pf_dma_data_end - pf_dma_data == 9 * khd.KhdPktField.SIZE
assert pf_acquire_mem_end - pf_acquire_mem == 14 * khd.KhdPktField.SIZE
