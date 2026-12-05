// std/gpu/apple/agx.asm — Layer 0/1: Apple AGX (G13..G16 / M1..M4) Hardware Constants & Experimental USC Encoders
// Dependencies: none (strictly freestanding, 0 bytes emitted on import).
//
// References:
//   - Asahi Linux Mesa AGX compiler & ISA docs (src/asahi/isa/, G13/G14/G15/G16)
//   - Aurora Silicon T8132 / J713 (Apple M4 G16G B0) bringup notes
//   - Direct empirical probing on MacBook Air M4 (macOS 27.2.1, AGXAcceleratorG16G, IOSourceVersion 362.5.1)

// ============================================================================
// Apple Silicon GPU Family & M4 (t8132 / G16G) Hardware Identity
// ============================================================================
APPLE_VENDOR_ID         = 0x106b

// Mach-O GPU slice architecture IDs observed in MTLBinaryArchive on M4 (AGXMetalG16G_B0)
CPU_TYPE_APPLE_AIR      = 0x01000017
CPU_TYPE_APPLE_AGX      = 0x01000013
CPU_SUBTYPE_AGX_G16G_B0 = 0x00000193    // Apple M4 (t8132, gpu_gen=16, gpu_var='G', usc_gen=3)

// Empirical M4 MacBook Air (J713 / t8132) hardware geometry (verified via ioreg + Metal 4)
AGX_G16G_GPU_GEN        = 16
AGX_G16G_USC_GEN        = 3
AGX_G16G_NUM_CORES      = 10
AGX_G16G_NUM_GPS        = 4
AGX_G16G_SIMD_WIDTH     = 32            // threadExecutionWidth = 32
AGX_G16G_MAX_TG_THREADS = 1024
AGX_G16G_MAX_TG_MEM     = 32768         // 32 KiB threadgroup memory (matches SH_MAX_SHARED_BYTES)
AGX_G16G_ICACHE_ALIGN   = 64            // 64-byte USC shader entry alignment observed in __TEXT,__text

// ============================================================================
// macOS IOKit AGXAcceleratorG16G UserClient Types & Selectors
// (Verified via tools/m4_iokit_trace.c on macOS 27.2.1, IOSourceVersion 362.5.1)
// ============================================================================
AGX_UC_DEVICE           = 5             // AGXDeviceUserClient (unentitled IOServiceOpen)
AGX_UC_DEVICE_METAL     = 0x100005      // AGXDeviceUserClient opened by AGXMetalG16G_B0
AGX_UC_SHARED           = 7             // AGXSharedUserClient (unentitled IOServiceOpen)

// Empirically observed AGXDeviceUserClient (IOSourceVersion 362.5.1) selectors & struct sizes
AGX_SEL_GET_INFO0       = 0             // StructMethod: in=0B, out=64B
AGX_SEL_GET_CONFIG      = 2             // StructMethod: in=0B, out=536B (G16G device config)
AGX_SEL_GET_INFO5       = 5             // StructMethod: in=0B, out=32B
AGX_SEL_GET_INFO6       = 6             // StructMethod: in=0B, out=16B
AGX_SEL_NEW_CMD_QUEUE   = 7             // CallMethod:   in=1040B, out=16B
AGX_SEL_NEW_RESOURCE    = 9             // CallMethod:   in=104B, out=88B (allocates GPU BO + VA)
AGX_SEL_QUEUE_EVENT     = 14            // CallMethod:   inS=2, out=16B
AGX_SEL_CREATE_SHMEM    = 16            // CallMethod:   inS=2, out=16B
AGX_SEL_QUEUE_CFG       = 28            // CallMethod:   inS=2, out=0B
AGX_SEL_G16_EXT256      = 256           // StructMethod: in=0B, out=152B (G16G extended info)
AGX_SEL_G16_EXT258      = 258           // StructMethod: in=0B, out=456B (G16G extended caps)
AGX_SEL_G16_EXT261      = 261           // StructMethod: in=72B, out=72B

// ============================================================================
// AGX USC Instruction Encodings (G13/G14 Asahi Reference vs G16G usc_gen=3 Observed)
// ============================================================================
// G13/G14 (M1/M2, usc_gen=1/2 — Asahi Linux Mesa agx_isa reference)
AGX_G13_OP_STOP         = 0x0088        // 16-bit stop
AGX_G13_OP_NOP          = 0x0000        // 16-bit nop
AGX_G13_OP_MOV_IMM      = 0x62          // 48-bit/64-bit mov_imm base opcode byte
AGX_G13_OP_IADD         = 0x0e          // integer add/sub base opcode byte
AGX_G13_OP_BITOP        = 0x7e          // bitwise truth-table op (and/or/xor/not)
AGX_G13_OP_FADD32       = 0x2a          // f32 add
AGX_G13_OP_FMUL32       = 0x1a          // f32 mul
AGX_G13_OP_FFMA32       = 0x3a          // f32 fma
AGX_G13_OP_GET_SR       = 0x72          // read special register (thread_position_in_grid, etc.)
AGX_G13_OP_DEV_LOAD     = 0x05          // device_load
AGX_G13_OP_DEV_STORE    = 0x45          // device_store
AGX_G13_OP_BARRIER      = 0x0068        // threadgroup_barrier

// G16G B0 (M4, usc_gen=3 — empirically verified via tools/m4_agx_probe.m MTLBinaryArchive diffs)
AGX_G16_INSN_NOP16      = 0x0006        // 16-bit NOP used for 64-byte entry alignment padding
AGX_G16_INSN_STOP32     = 0x0000000e    // 32-bit shader terminator observed at entry stub & end
AGX_G16_OP_BARRIER      = 0x07          // 6-byte threadgroup_barrier (byte3 bit5 = mem_threadgroup fence)
AGX_G16_BAR_FENCE_TG    = 0x20          // byte3 diff: 0x41 (mem_none) vs 0x61 (mem_threadgroup)
AGX_G16_OP_FALU32       = 0x09          // 6/8-byte f32 ALU: byte2[1:0] 0=fadd(0x1c), 1=fmul(0x1d), 2=ffma(0x1e)
AGX_G16_FALU_ADD        = 0
AGX_G16_FALU_MUL        = 1
AGX_G16_FALU_FMA        = 2
AGX_G16_OP_BITOP        = 0x0b          // 10-byte bitwise truth-table op (and/or/xor verified)
AGX_G16_OP_MOV_IMM      = 0x0c          // 8-byte mov immediate
AGX_G16_OP_GET_SR       = 0x1c          // 4-byte get_sr (sr_gid.x=0x50, sr_lid.x=0x52, sr_simd_lane=0x41)
AGX_G16_SR_SIMD_LANE    = 0x41          // thread_index_in_simdgroup (byte1 = 0x82)
AGX_G16_SR_GID_X        = 0x50          // thread_position_in_grid.x (byte1 = 0xa0)
AGX_G16_SR_LID_X        = 0x52          // thread_position_in_threadgroup.x (byte1 = 0xa4)
AGX_G16_OP_DEV_LOAD     = 0x67          // 12-byte device_load
AGX_G16_OP_IADD         = 0x9f          // 10-byte iadd / 12-byte imad integer ALU family
AGX_G16_OP_DEV_STORE    = 0xe7          // 12-byte device_store
AGX_G16_INSN_WAIT_ST    = 0x0011        // 2-byte store completion wait
AGX_G16_INSN_WAIT_LD    = 0x0046        // 2-byte load completion wait

// ============================================================================
// Portable Helper Contracts & Encoders (0 bytes emitted on import)
// ============================================================================
if_abi none
else

contract agx_g16_emit_nop16
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract agx_g16_emit_stop32
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end

contract agx_g16_pad_icache64
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

region text, align=16

// agx_g16_emit_nop16(arg0=u8* dst) -> ret0=2 (bytes written)
agx_g16_emit_nop16:
    do
        let dst @ abi.arg0, tmp @ abi.arg1, r0 @ abi.ret0
        tmp = AGX_G16_INSN_NOP16
        mem16[dst] = tmp:32
        r0 = 2
        ret
    end

// agx_g16_emit_stop32(arg0=u8* dst) -> ret0=4 (bytes written)
agx_g16_emit_stop32:
    do
        let dst @ abi.arg0, tmp @ abi.arg1, r0 @ abi.ret0
        tmp = AGX_G16_INSN_STOP32
        mem32[dst] = tmp:32
        r0 = 4
        ret
    end

// agx_g16_pad_icache64(arg0=u8* base, arg1=cur_off) -> ret0=new_off (aligned to 64B with G16G NOP16)
agx_g16_pad_icache64:
    do
        let base @ abi.arg0, off @ abi.arg1, rem @ abi.arg2, nopv @ abi.arg3
        let r0 @ abi.ret0
        rem = off
        rem &= 1
        if rem ~= 0 then
            nopv = 0
            mem8[base + off] = nopv
            off += 1
        end
        nopv = AGX_G16_INSN_NOP16
        rem = off
        rem &= 63
        while rem ~= 0 do
            mem16[base + off] = nopv:32
            off += 2
            rem = off
            rem &= 63
        end
        r0 = off
        ret
    end

end
end
