// tools/defogger/descriptions/adreno_a7xx.asm — KHD v1 Hardware Description for Adreno A7xx PM4 (Type-4 & Type-7)
// Compiles directly with `./kyogre build tools/defogger/descriptions/adreno_a7xx.asm -o adreno_a7xx.khd`.
// Imports generated register/bitfield tables from tools/defogger/descriptions/adreno_regs_gen.asm
// (single source of truth: std/gpu/adreno/a7xx_cs_regs.asm & a7xx_3d_regs.asm).

org 0

import "defogger/desc/schema.asm" as khd
import "defogger/descriptions/adreno_regs_gen.asm" as reggen

ADR_DEV_COUNT   = 1
ADR_SPACE_COUNT = 1
ADR_FAM_COUNT   = 2
ADR_OP_COUNT    = 30
ADR_PROTO_COUNT = 4

// ============================================================================
// KHD v1 Header (32 bytes)
// ============================================================================
khd_base:
    dword khd.KHD_MAGIC
    word  khd.KHD_VER_MAJOR, khd.KHD_VER_MINOR
    dword khd_end - khd_base
    dword khd.KHD_FLAG_REGS_SORTED | khd.KHD_FLAG_OPCODES_SORTED | khd.KHD_FLAG_ENUMS_SORTED
    dword 9
    dword sec_dir - khd_base
    dword sec_str - khd_base
    dword sec_str_end - sec_str

// ============================================================================
// Directory (9 * 16 = 144 bytes)
// ============================================================================
sec_dir:
    dword khd.KHD_KIND_DEVICE,     ADR_DEV_COUNT,               sec_dev - khd_base,     khd.KhdDevice.SIZE
    dword khd.KHD_KIND_SPACE,      ADR_SPACE_COUNT,             sec_space - khd_base,   khd.KhdSpace.SIZE
    dword khd.KHD_KIND_REG,        reggen.adr_g_REG_COUNT,      sec_regs - khd_base,    khd.KhdReg.SIZE
    dword khd.KHD_KIND_FIELD,      reggen.adr_g_FIELD_COUNT,    sec_fields - khd_base,  khd.KhdField.SIZE
    dword khd.KHD_KIND_ENUM,       (sec_enums_end - sec_enums) >> 4, sec_enums - khd_base, khd.KhdEnum.SIZE
    dword khd.KHD_KIND_PKT_FAMILY, ADR_FAM_COUNT,               sec_fam - khd_base,     khd.KhdPktFamily.SIZE
    dword khd.KHD_KIND_PKT_OPCODE, ADR_OP_COUNT,                sec_ops - khd_base,     khd.KhdPktOpcode.SIZE
    dword khd.KHD_KIND_PKT_FIELD,  39, sec_pflds - khd_base, khd.KhdPktField.SIZE
    dword khd.KHD_KIND_PROTOCOL,   ADR_PROTO_COUNT,             sec_proto - khd_base,   khd.KhdProtocol.SIZE

// ============================================================================
// Device (1 * 32 bytes)
// ============================================================================
sec_dev:
    dword s_dev_a7xx - khd_base, khd.KHD_VENDOR_QCOM, 0x0700, khd.KHD_GEN_ADRENO_A7XX
    word  khd.KHD_FAM_ADRENO_TYPE7, khd.KHD_SPACE_ADRENO_REG
    dword s_prov_adr - khd_base, 1, 0

// ============================================================================
// Address Space (1 * 24 bytes) — dword-addressed register file
// ============================================================================
sec_space:
    dword khd.KHD_SPACE_ADRENO_REG, s_sp_a7xx - khd_base
    qword 0
    word  4, 32
    dword khd.KHD_SPACE_F_LITTLE_ENDIAN

// ============================================================================
// Packet Families (2 * 32 bytes)
// ============================================================================
sec_fam:
    // Adreno PM4 Type-4: 0x40000000 | cnt[6:0] | odd(cnt)<<7 | reg[25:8] | odd(reg)<<27
    dword khd.KHD_FAM_ADRENO_TYPE4, s_fam_t4 - khd_base
    dword 0xf0000000, 0x40000000
    byte  0, 7, 0, 8, 18, khd.KHD_PKTF_PARITY_ODD | khd.KHD_PKTF_REG_WRITE_HDR
    word  khd.KHD_SPACE_ADRENO_REG
    dword 0, khd.KHD_GEN_ADRENO_A7XX

    // Adreno PM4 Type-7: 0x70000000 | cnt[13:0] | odd(cnt)<<15 | op[22:16] | odd(op)<<23
    dword khd.KHD_FAM_ADRENO_TYPE7, s_fam_t7 - khd_base
    dword 0xf0000000, 0x70000000
    byte  0, 14, 0, 16, 7, khd.KHD_PKTF_PARITY_ODD
    word  0
    dword 0, khd.KHD_GEN_ADRENO_A7XX

// ============================================================================
// Registers & Fields (generated from std/gpu/adreno/a7xx_*_regs.asm, pre-sorted)
// ============================================================================
sec_regs:
    emit reggen.regs(base=khd_base)

sec_fields:
    emit reggen.fields(base=khd_base)

// ============================================================================
// Enumerations (sorted ascending by value within each slice)
// ============================================================================
sec_enums:
en_a7_event:
    qword 0x04
    dword s_ev_cache_flush_ts - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x05
    dword s_ev_context_done - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x18
    dword s_ev_ccu_inv_depth - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x19
    dword s_ev_ccu_inv_color - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x1c
    dword s_ev_ccu_flush_depth - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x1d
    dword s_ev_ccu_flush_color - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x1e
    dword s_ev_ccu_resolve - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x30
    dword s_ev_cache_reset - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x31
    dword s_ev_cache_clean - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x32
    dword s_ev_cache_flush7 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 0x33
    dword s_ev_cache_inv7 - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_a7_event_end:

en_st6_type:
    qword 0
    dword s_st6_shader - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 1
    dword s_st6_const - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 2
    dword s_st6_ubo - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_st6_type_end:

en_st6_src:
    qword 0
    dword s_ss6_direct - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 1
    dword s_ss6_bindless - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 2
    dword s_ss6_indirect - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_st6_src_end:

en_st6_block:
    qword 4
    dword s_sb6_fs_tex - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 8
    dword s_sb6_vs_shader - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 12
    dword s_sb6_fs_shader - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 13
    dword s_sb6_cs_shader - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_st6_block_end:

en_ev_wsrc:
    qword 0
    dword s_wsrc_u32 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 1
    dword s_wsrc_u64 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 2
    dword s_wsrc_ts - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_ev_wsrc_end:

en_marker_mode:
    qword 0
    dword s_mk_gmem - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 1
    dword s_mk_bypass - khd_base, khd.KHD_GEN_ADRENO_A7XX
    qword 4
    dword s_mk_compute - khd_base, khd.KHD_GEN_ADRENO_A7XX
en_marker_mode_end:
    emit reggen.enums(base=khd_base)
sec_enums_end:

// ============================================================================
// Packet Body Fields (24 bytes each)
// ============================================================================
sec_pflds:
pf_thread_ctl:
    dword s_f_thread - khd_base
    byte  0, 0, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_sync_th - khd_base
    byte  0, 31, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_thread_ctl_end:

pf_load_state6:
    dword s_f_dst_off - khd_base
    byte  0, 0, 14, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_st_type - khd_base
    byte  0, 14, 2, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_st6_type - khd_base, (en_st6_type_end - en_st6_type) >> 4, 0
    dword s_f_st_src - khd_base
    byte  0, 16, 2, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_st6_src - khd_base, (en_st6_src_end - en_st6_src) >> 4, 0
    dword s_f_st_blk - khd_base
    byte  0, 18, 4, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_st6_block - khd_base, (en_st6_block_end - en_st6_block) >> 4, 0
    dword s_f_num_unit - khd_base
    byte  0, 22, 10, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ext_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ext_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_load_state6_end:

pf_exec_cs:
    dword s_f_ngroup_x - khd_base
    byte  1, 0, 32, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ngroup_y - khd_base
    byte  2, 0, 32, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ngroup_z - khd_base
    byte  3, 0, 32, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_exec_cs_end:

pf_draw_indx_off:
    dword s_f_prim_type - khd_base
    byte  0, 0, 6, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_src_sel - khd_base
    byte  0, 6, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_idx_sz - khd_base
    byte  0, 11, 2, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_num_inst - khd_base
    byte  1, 0, 32, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_num_idx - khd_base
    byte  2, 0, 32, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_draw_indx_off_end:

pf_mem_write:
    dword s_f_addr_lo - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_data - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_REPEAT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_mem_write_end:

pf_reg_to_mem:
    dword s_f_reg - khd_base
    byte  0, 0, 18, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_cnt - khd_base
    byte  0, 18, 12, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_is64 - khd_base
    byte  0, 30, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_accum - khd_base
    byte  0, 31, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_dest_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_dest_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_reg_to_mem_end:

pf_ib:
    dword s_f_ib_lo - khd_base
    byte  0, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ib_hi - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_ib_sz - khd_base
    byte  2, 0, 20, 0
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_ib_end:

pf_event_write7:
    dword s_f_event - khd_base
    byte  0, 0, 8, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_a7_event - khd_base, (en_a7_event_end - en_a7_event) >> 4, 0
    dword s_f_wsrc - khd_base
    byte  0, 20, 3, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_ev_wsrc - khd_base, (en_ev_wsrc_end - en_ev_wsrc) >> 4, 0
    dword s_f_wdst - khd_base
    byte  0, 24, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_wena - khd_base
    byte  0, 27, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_irq - khd_base
    byte  0, 31, 1, khd.KHD_PFLD_FLAG_BIT
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_addr_lo - khd_base
    byte  1, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_LO
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_addr_hi - khd_base
    byte  2, 0, 32, khd.KHD_PFLD_HEX | khd.KHD_PFLD_ADDR_HI
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_pay0 - khd_base
    byte  3, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
    dword s_f_pay1 - khd_base
    byte  4, 0, 32, khd.KHD_PFLD_HEX
    dword khd.KHD_GEN_ADRENO_A7XX, 0, 0, 0
pf_event_write7_end:

pf_set_marker:
    dword s_f_mode - khd_base
    byte  0, 0, 4, khd.KHD_PFLD_ENUM
    dword khd.KHD_GEN_ADRENO_A7XX, en_marker_mode - khd_base, (en_marker_mode_end - en_marker_mode) >> 4, 0
pf_set_marker_end:
sec_pflds_end:

// ============================================================================
// Packet Opcodes (30 * 40 bytes, STRICTLY SORTED by (family_id=5, opcode))
// ============================================================================
sec_ops:
    // 0x10 CP_NOP
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x10, s_op_nop - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  0, 0xffff
    dword khd.KHD_OPF_NOP
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x12 CP_WAIT_MEM_WRITES
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x12, s_op_wait_mw - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  0, 0
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x13 CP_WAIT_FOR_ME
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x13, s_op_wait_me - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  0, 0
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x17 CP_THREAD_CONTROL
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x17, s_op_th_ctl - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 1
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_thread_ctl - khd_base, 2

    // 0x24 CP_DRAW_AUTO
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x24, s_op_draw_auto - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 8
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x26 CP_WAIT_FOR_IDLE
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x26, s_op_wait_idle - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  0, 0
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x28 CP_DRAW_INDIRECT
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x28, s_op_draw_ind - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 6
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x29 CP_DRAW_INDX_INDIRECT
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x29, s_op_draw_indx_ind - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  5, 8
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x2c CP_BLIT
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x2c, s_op_blit - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 8
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x2f CP_SET_BIN_DATA5
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x2f, s_op_bin_data5 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  5, 12
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x32 CP_LOAD_STATE6_GEOM
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x32, s_op_ls6_geom - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_state6 - khd_base, 7

    // 0x33 CP_EXEC_CS
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x33, s_op_exec_cs - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  4, 4
    dword khd.KHD_OPF_DISPATCH
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_exec_cs - khd_base, 3

    // 0x34 CP_LOAD_STATE6_FRAG
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x34, s_op_ls6_frag - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_state6 - khd_base, 7

    // 0x36 CP_LOAD_STATE6
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x36, s_op_ls6 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_load_state6 - khd_base, 7

    // 0x38 CP_DRAW_INDX_OFFSET
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x38, s_op_draw_indx_off - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 8
    dword khd.KHD_OPF_DRAW
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_draw_indx_off - khd_base, 5

    // 0x3b CP_INVALIDATE_STATE
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x3b, s_op_inv_state - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 1
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x3c CP_WAIT_REG_MEM
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x3c, s_op_wait_rm - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  6, 6
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x3d CP_MEM_WRITE
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x3d, s_op_mem_write - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_mem_write - khd_base, 3

    // 0x3e CP_REG_TO_MEM
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x3e, s_op_reg_to_mem - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 3
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_reg_to_mem - khd_base, 6

    // 0x3f CP_INDIRECT_BUFFER
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x3f, s_op_ib - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 3
    dword khd.KHD_OPF_NESTED_IB
    word  0
    byte  0, 1, 2, 20, 0, 0
    dword pf_ib - khd_base, 3

    // 0x41 CP_EXEC_CS_INDIRECT
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x41, s_op_exec_cs_ind - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  4, 4
    dword khd.KHD_OPF_DISPATCH
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x43 CP_SET_DRAW_STATE
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x43, s_op_set_draw_st - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x44 CP_COND_EXEC
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x44, s_op_cond_exec - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  4, 4
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x46 CP_EVENT_WRITE7
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x46, s_op_ev7 - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 5
    dword khd.KHD_OPF_BARRIER
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_event_write7 - khd_base, 9

    // 0x57 CP_INDIRECT_BUFFER_CHAIN
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x57, s_op_ib_chain - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  3, 3
    dword khd.KHD_OPF_NESTED_IB | khd.KHD_OPF_IB_CHAIN
    word  0
    byte  0, 1, 2, 20, 0, 0
    dword pf_ib - khd_base, 3

    // 0x5c CP_CONTEXT_REG_BUNCH
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x5c, s_op_ctx_bunch - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  2, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x5d CP_NON_CONTEXT_REG_BUNCH
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x5d, s_op_nctx_bunch - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  2, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x65 CP_SET_MARKER
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x65, s_op_set_marker - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  1, 1
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword pf_set_marker - khd_base, 1

    // 0x73 CP_MEM_TO_MEM
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x73, s_op_m2m - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  5, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

    // 0x78 CP_REG_WR_NO_CTXT
    dword khd.KHD_FAM_ADRENO_TYPE7, 0x78, s_op_reg_wr_nc - khd_base, khd.KHD_GEN_ADRENO_A7XX
    word  2, 0xffff
    dword 0
    word  0
    byte  0, 0, 0, 0, 0, 0
    dword 0, 0

// ============================================================================
// Protocols (Adreno Compute Dispatch Sequence: 4 * 24 bytes)
// ============================================================================
sec_proto:
    dword s_pr_load - khd_base, khd.KHD_FAM_ADRENO_TYPE7
    word  0, 1
    dword 0x36, khd.KHD_GEN_ADRENO_A7XX, 0
    dword s_pr_exec - khd_base, khd.KHD_FAM_ADRENO_TYPE7
    word  1, 2
    dword 0x33, khd.KHD_GEN_ADRENO_A7XX, 0
    dword s_pr_wait - khd_base, khd.KHD_FAM_ADRENO_TYPE7
    word  2, 3
    dword 0x26, khd.KHD_GEN_ADRENO_A7XX, 0
    dword s_pr_ev7 - khd_base, khd.KHD_FAM_ADRENO_TYPE7
    word  3, 0
    dword 0x46, khd.KHD_GEN_ADRENO_A7XX, 0

// ============================================================================
// String Pool (NUL-terminated ASCII)
// ============================================================================
sec_str:
    emit reggen.strings

s_dev_a7xx:             byte "adreno_a7xx", 0
s_prov_adr:             byte "Mesa Freedreno rnndb adreno_pm4.xml + a6xx.xml variant=A7XX (via std/gpu/adreno/*_regs.asm)", 0
s_sp_a7xx:              byte "A7XX_REG", 0

s_fam_t4:               byte "ADRENO_PM4_TYPE4", 0
s_fam_t7:               byte "ADRENO_PM4_TYPE7", 0

s_ev_cache_flush_ts:    byte "CACHE_FLUSH_TS", 0
s_ev_context_done:      byte "CONTEXT_DONE", 0
s_ev_ccu_inv_depth:     byte "CCU_INVALIDATE_DEPTH", 0
s_ev_ccu_inv_color:     byte "CCU_INVALIDATE_COLOR", 0
s_ev_ccu_flush_depth:   byte "CCU_FLUSH_DEPTH", 0
s_ev_ccu_flush_color:   byte "CCU_FLUSH_COLOR", 0
s_ev_ccu_resolve:       byte "CCU_RESOLVE", 0
s_ev_cache_reset:       byte "CACHE_RESET", 0
s_ev_cache_clean:       byte "CACHE_CLEAN", 0
s_ev_cache_flush7:      byte "CACHE_FLUSH7", 0
s_ev_cache_inv7:        byte "CACHE_INVALIDATE7", 0

s_st6_shader:           byte "ST6_SHADER", 0
s_st6_const:            byte "ST6_CONSTANTS", 0
s_st6_ubo:              byte "ST6_UBO", 0

s_ss6_direct:           byte "SS6_DIRECT", 0
s_ss6_bindless:         byte "SS6_BINDLESS", 0
s_ss6_indirect:         byte "SS6_INDIRECT", 0

s_sb6_fs_tex:           byte "SB6_FS_TEX", 0
s_sb6_vs_shader:        byte "SB6_VS_SHADER", 0
s_sb6_fs_shader:        byte "SB6_FS_SHADER", 0
s_sb6_cs_shader:        byte "SB6_CS_SHADER", 0

s_wsrc_u32:             byte "EV_WRITE_USER_32B", 0
s_wsrc_u64:             byte "EV_WRITE_USER_64B", 0
s_wsrc_ts:              byte "EV_WRITE_TIMESTAMP_SUM", 0

s_mk_gmem:              byte "RM6_GMEM", 0
s_mk_bypass:            byte "RM6_BYPASS", 0
s_mk_compute:           byte "RM6_COMPUTE", 0

s_f_thread:             byte "thread", 0
s_f_sync_th:            byte "sync_threads", 0
s_f_dst_off:            byte "dst_off", 0
s_f_st_type:            byte "state_type", 0
s_f_st_src:             byte "state_src", 0
s_f_st_blk:             byte "state_block", 0
s_f_num_unit:           byte "num_unit", 0
s_f_ext_lo:             byte "ext_src_addr_lo", 0
s_f_ext_hi:             byte "ext_src_addr_hi", 0
s_f_ngroup_x:           byte "ngroup_x", 0
s_f_ngroup_y:           byte "ngroup_y", 0
s_f_ngroup_z:           byte "ngroup_z", 0
s_f_prim_type:          byte "prim_type", 0
s_f_src_sel:            byte "src_sel", 0
s_f_idx_sz:             byte "index_size", 0
s_f_num_inst:           byte "num_instances", 0
s_f_num_idx:            byte "num_indices", 0
s_f_addr_lo:            byte "addr_lo", 0
s_f_addr_hi:            byte "addr_hi", 0
s_f_data:               byte "data", 0
s_f_reg:                byte "reg", 0
s_f_cnt:                byte "cnt", 0
s_f_is64:               byte "is_64b", 0
s_f_accum:              byte "accumulate", 0
s_f_dest_lo:            byte "dest_lo", 0
s_f_dest_hi:            byte "dest_hi", 0
s_f_ib_lo:              byte "ib_base_lo", 0
s_f_ib_hi:              byte "ib_base_hi", 0
s_f_ib_sz:              byte "ib_size_dw", 0
s_f_event:              byte "event", 0
s_f_wsrc:               byte "write_src", 0
s_f_wdst:               byte "write_dst", 0
s_f_wena:               byte "write_enabled", 0
s_f_irq:                byte "irq", 0
s_f_pay0:               byte "payload_0", 0
s_f_pay1:               byte "payload_1", 0
s_f_mode:               byte "mode", 0

s_op_nop:               byte "CP_NOP", 0
s_op_wait_mw:           byte "CP_WAIT_MEM_WRITES", 0
s_op_wait_me:           byte "CP_WAIT_FOR_ME", 0
s_op_th_ctl:            byte "CP_THREAD_CONTROL", 0
s_op_draw_auto:         byte "CP_DRAW_AUTO", 0
s_op_wait_idle:         byte "CP_WAIT_FOR_IDLE", 0
s_op_draw_ind:          byte "CP_DRAW_INDIRECT", 0
s_op_draw_indx_ind:     byte "CP_DRAW_INDX_INDIRECT", 0
s_op_blit:              byte "CP_BLIT", 0
s_op_bin_data5:         byte "CP_SET_BIN_DATA5", 0
s_op_ls6_geom:          byte "CP_LOAD_STATE6_GEOM", 0
s_op_exec_cs:           byte "CP_EXEC_CS", 0
s_op_ls6_frag:          byte "CP_LOAD_STATE6_FRAG", 0
s_op_ls6:               byte "CP_LOAD_STATE6", 0
s_op_draw_indx_off:     byte "CP_DRAW_INDX_OFFSET", 0
s_op_inv_state:         byte "CP_INVALIDATE_STATE", 0
s_op_wait_rm:           byte "CP_WAIT_REG_MEM", 0
s_op_mem_write:         byte "CP_MEM_WRITE", 0
s_op_reg_to_mem:        byte "CP_REG_TO_MEM", 0
s_op_ib:                byte "CP_INDIRECT_BUFFER", 0
s_op_exec_cs_ind:       byte "CP_EXEC_CS_INDIRECT", 0
s_op_set_draw_st:       byte "CP_SET_DRAW_STATE", 0
s_op_cond_exec:         byte "CP_COND_EXEC", 0
s_op_ev7:               byte "CP_EVENT_WRITE7", 0
s_op_ib_chain:          byte "CP_INDIRECT_BUFFER_CHAIN", 0
s_op_ctx_bunch:         byte "CP_CONTEXT_REG_BUNCH", 0
s_op_nctx_bunch:        byte "CP_NON_CONTEXT_REG_BUNCH", 0
s_op_set_marker:        byte "CP_SET_MARKER", 0
s_op_m2m:               byte "CP_MEM_TO_MEM", 0
s_op_reg_wr_nc:         byte "CP_REG_WR_NO_CTXT", 0

s_pr_load:              byte "cs_load_state", 0
s_pr_exec:              byte "cs_exec", 0
s_pr_wait:              byte "cs_wait_idle", 0
s_pr_ev7:               byte "cs_event_write7", 0
sec_str_end:
khd_end:

// Compile-time section size checks
assert sec_pflds_end - sec_pflds == 39 * khd.KhdPktField.SIZE
assert pf_thread_ctl_end - pf_thread_ctl == 2 * khd.KhdPktField.SIZE
assert pf_load_state6_end - pf_load_state6 == 7 * khd.KhdPktField.SIZE
assert pf_exec_cs_end - pf_exec_cs == 3 * khd.KhdPktField.SIZE
assert pf_draw_indx_off_end - pf_draw_indx_off == 5 * khd.KhdPktField.SIZE
assert pf_mem_write_end - pf_mem_write == 3 * khd.KhdPktField.SIZE
assert pf_reg_to_mem_end - pf_reg_to_mem == 6 * khd.KhdPktField.SIZE
assert pf_ib_end - pf_ib == 3 * khd.KhdPktField.SIZE
assert pf_event_write7_end - pf_event_write7 == 9 * khd.KhdPktField.SIZE
assert pf_set_marker_end - pf_set_marker == 1 * khd.KhdPktField.SIZE
