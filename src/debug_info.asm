// Kyogre Source Provenance Sidecar Writer (.defogger v1)
// Portable assembly (aapcs64 + sysv_x64), matching docs/defogger/format.md byte-for-byte.
// Zero effect on emitted binary bytes or default behavior when --defogger is omitted.

DFG_MAGIC       = 0x52474644    // "DFGR" little-endian
DFG_VERSION    = 1
DFG_HDR_SIZE   = 80
DFG_DIR_SIZE   = 32
DFG_NONE       = 0xFFFFFFFF

// Header flags
DFG_FLG_ELF_SECTIONS  = 1
DFG_FLG_GC_ENABLED    = 2
DFG_FLG_HAS_CONTRACTS = 4
DFG_FLG_HAS_FRAMES    = 8
DFG_FLG_HAS_RELOCS    = 16
DFG_FLG_HAS_SHADERS   = 32

// Table kind IDs
DFG_TBL_STRINGS        = 1
DFG_TBL_FILES          = 2
DFG_TBL_REGIONS        = 3
DFG_TBL_EXPANSIONS     = 4
DFG_TBL_RANGES         = 5
DFG_TBL_RESERVATIONS   = 6
DFG_TBL_SYMBOLS        = 7
DFG_TBL_CONTRACTS      = 8
DFG_TBL_FRAMES         = 9
DFG_TBL_SECTIONS       = 10
DFG_TBL_SHADERS        = 11
DFG_TBL_SHADER_RANGES  = 12
DFG_TBL_SHADER_REGS    = 13
DFG_TBL_SHADER_ORIGINS = 14

// Fixed entry sizes
DFG_FILE_SZ     = 48
DFG_REGION_SZ   = 40
DFG_EXP_SZ      = 32
DFG_RANGE_SZ    = 56
DFG_RESV_SZ     = 48
DFG_SYM_SZ      = 56
DFG_CONTRACT_SZ = 96
DFG_FRAME_SZ    = 48
DFG_SECTION_SZ  = 48
DFG_SHADER_SZ   = 80
DFG_SHRANGE_SZ  = 48
DFG_SHREG_SZ    = 32
DFG_SHORIG_SZ   = 24

// Expansion kinds
EXP_NONE         = 0
EXP_INCLUDE      = 1
EXP_REGION_EMIT  = 2
EXP_SCOPED_DO    = 3
EXP_SCOPED_LET   = 4
EXP_SCOPED_IF    = 5
EXP_SCOPED_WHILE = 6
EXP_SCOPED_REPEAT = 7
EXP_SCOPED_MATCH = 8
EXP_FRAME        = 9
EXP_MECH_CALL    = 10
EXP_REGION_PARAM = 11

// Range stmt kinds
RK_INSN      = 1
RK_DATA      = 2
RK_FILL      = 3
RK_ALIGN_PAD = 4
RK_PADTO_PAD = 5
RK_ELF_META  = 6

// Internal recording structs
struct RecExp
    parent: u64
    kind:   u64
    file:   u64
    line:   u64
    name:   u64
    detail: u64
end
assert RecExp.SIZE == 48
RE_PARENT = RecExp.parent
RE_KIND   = RecExp.kind
RE_FILE   = RecExp.file
RE_LINE   = RecExp.line
RE_NAME   = RecExp.name
RE_DETAIL = RecExp.detail
RE_SIZE   = RecExp.SIZE

struct RecFrame
    fid:     u64
    mod:     u64
    scope:   u64
    file:    u64
    line:    u64
    frsz:    u64
    locsz:   u64
    savarea: u64
    savbase: u64
    gpmask:  u64
    vecmask: u64
end
assert RecFrame.SIZE == 88
RF_FID      = RecFrame.fid
RF_MOD      = RecFrame.mod
RF_SCOPE    = RecFrame.scope
RF_FILE     = RecFrame.file
RF_LINE     = RecFrame.line
RF_FRSZ     = RecFrame.frsz
RF_LOCSZ    = RecFrame.locsz
RF_SAVAREA  = RecFrame.savarea
RF_SAVBASE  = RecFrame.savbase
RF_GPMASK   = RecFrame.gpmask
RF_VECMASK  = RecFrame.vecmask
RF_SIZE     = RecFrame.SIZE

struct RecRange
    addr:   u64
    foff:   u64
    size_b: u64
    reg:    u64
    stmt:   u64
    flags:  u64
end
assert RecRange.SIZE == 48
RR_ADDR   = RecRange.addr
RR_FOFF   = RecRange.foff
RR_SIZE_B = RecRange.size_b
RR_REG    = RecRange.reg
RR_STMT   = RecRange.stmt
RR_FLAGS  = RecRange.flags
RR_SIZE   = RecRange.SIZE

// ElfSnap (64 bytes)
struct ElfSnap
    secs:    u64
    sec_len: u64
    r2s:     u64
    reg_len: u64
    shstr:   u64
    shoff:   u64
    totlen:  u64
    rcnt:    u64
end
assert ElfSnap.SIZE == 64
ELFS_SECS    = ElfSnap.secs
ELFS_SEC_LEN = ElfSnap.sec_len
ELFS_R2S     = ElfSnap.r2s
ELFS_REG_LEN = ElfSnap.reg_len
ELFS_SHSTR   = ElfSnap.shstr
ELFS_SHOFF   = ElfSnap.shoff
ELFS_TOTLEN  = ElfSnap.totlen
ELFS_RCNT    = ElfSnap.rcnt
ELFS_SIZE    = ElfSnap.SIZE

// RecShader (128 bytes, stored in ST_DFG_SHADERS)
struct RecShader
    data_item: u64
    decl:      u64
    target:    u64
    prov:      u64
    emit_file: u64
    emit_line: u64
    emit_exp:  u64
    code_size: u64
    op_count:  u64
    fullregs:  u64
    constvec4: u64
    local_x:   u64
    local_y:   u64
    local_z:   u64
    bstack:    u64
    host_rng:  u64
end
assert RecShader.SIZE == 128
RS_DATA_ITEM = RecShader.data_item
RS_DECL      = RecShader.decl
RS_TARGET    = RecShader.target
RS_PROV      = RecShader.prov
RS_EMIT_FILE = RecShader.emit_file
RS_EMIT_LINE = RecShader.emit_line
RS_EMIT_EXP  = RecShader.emit_exp
RS_CODE_SIZE = RecShader.code_size
RS_OP_COUNT  = RecShader.op_count
RS_FULLREGS  = RecShader.fullregs
RS_CONSTVEC4 = RecShader.constvec4
RS_LOCAL_X   = RecShader.local_x
RS_LOCAL_Y   = RecShader.local_y
RS_LOCAL_Z   = RecShader.local_z
RS_BSTACK    = RecShader.bstack
RS_HOST_RNG  = RecShader.host_rng
RS_SIZE      = RecShader.SIZE

// Growable byte buffer (24 bytes): [0]=ptr, [8]=len, [16]=cap
struct DfgBuf
    ptr: u64
    len: u64
    cap: u64
end
assert DfgBuf.SIZE == 24
DB_PTR  = DfgBuf.ptr
DB_LEN  = DfgBuf.len
DB_CAP  = DfgBuf.cap
DB_SIZE = DfgBuf.SIZE

// String-intern hash table extension on sbuf (u64[6] = 48 bytes)
SBUF_HT_PTR      = 24
SBUF_HT_CAP      = 32
SBUF_HT_CNT      = 40
SBUF_HT_INIT_CAP = 4096

// ShaderEmitArgs layout (64 bytes): caller-owned parameter record for record_shader_emit(args*)
struct ShaderEmitArgs
    data_item: u64
    decl:      u64
    target:    u64
    meta:      u64
    prov:      u64
    emit_file: u64
    emit_line: u64
    emit_exp:  u64
end
assert ShaderEmitArgs.SIZE == 64
SEA_DATA_ITEM = ShaderEmitArgs.data_item
SEA_DECL      = ShaderEmitArgs.decl
SEA_TARGET    = ShaderEmitArgs.target
SEA_META      = ShaderEmitArgs.meta
SEA_PROV      = ShaderEmitArgs.prov
SEA_EMIT_FILE = ShaderEmitArgs.emit_file
SEA_EMIT_LINE = ShaderEmitArgs.emit_line
SEA_EMIT_EXP  = ShaderEmitArgs.emit_exp
SEA_SIZE      = ShaderEmitArgs.SIZE

// BuildGpuOut layout (24 bytes): caller-owned out-struct for build_gpu_tables(..., out*)
struct BuildGpuOut
    sh_cnt:   u64
    shr_cnt:  u64
    shrg_cnt: u64
end
assert BuildGpuOut.SIZE == 24
BGT_SH_CNT   = BuildGpuOut.sh_cnt
BGT_SHR_CNT  = BuildGpuOut.shr_cnt
BGT_SHRG_CNT = BuildGpuOut.shrg_cnt
BGT_OUT_SIZE = BuildGpuOut.SIZE

// ============================================================================
// Portable Contracts (all 33 routines)
// ============================================================================

contract db_init
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 160
    stack_net 0
end
contract db_ensure
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 160
    stack_net 0
end
contract db_u8
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 192
    stack_net 0
end
contract db_u16
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 192
    stack_net 0
end
contract db_u32
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 192
    stack_net 0
end
contract db_u64
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 192
    stack_net 0
end
contract db_bytes
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 208
    stack_net 0
end
contract db_align8
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, flags
    stack_max 224
    stack_net 0
end
contract sha256_compress
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.volatile_gp, flags
    stack_max 96
    stack_net 0
end
contract sha256_compute
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.volatile_gp, flags
    stack_max 528
    stack_net 0
end
contract ensure_exp_init
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, flags
    stack_max 144
    stack_net 0
end
contract push_exp
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 208
    stack_net 0
end
contract pop_exp
    inputs    abi.arg0, state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end
contract pop_frame_exp
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract clone_exp_under
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end
contract record_frame
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end
contract push_rec_range
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.volatile_gp, flags
    stack_max 208
    stack_net 0
end
contract push_rec_resv
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.ret0, flags
    stack_max 192
    stack_net 0
end
contract record_raw_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.volatile_gp, flags
    stack_max 208
    stack_net 0
end
contract record_obj_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.volatile_gp, flags
    stack_max 256
    stack_net 0
end
contract record_elf_layout
    inputs    abi.arg0, state
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end
contract is_pmap_eq_opt
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract add_path_prefix_map
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 208
    stack_net 0
end
contract map_path
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 240
    stack_net 0
end
contract sbuf_ht_grow
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, flags
    stack_max 192
    stack_net 0
end
contract str_intern_ht
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 272
    stack_net 0
end
contract str_intern
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 256
    stack_net 0
end
contract resolve_file_id
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 64
    stack_net 0
end
contract find_line_cols
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.volatile_gp, flags
    stack_max 192
    stack_net 0
end
contract emit_range_row
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.volatile_gp, flags
    stack_max 320
    stack_net 0
end
contract record_shader_emit
    inputs    abi.arg0, state
    clobbers  abi.volatile_gp, flags
    stack_max 160
    stack_net 0
end
contract build_gpu_tables
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.volatile_gp, flags
    stack_max 608
    stack_net 0
end
contract fmt_priv_label
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end
contract emit_dir_entry
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, flags
    stack_max 288
    stack_net 0
end
contract write_defogger_file
    inputs    state
    outputs   abi.ret0
    clobbers  abi.volatile_gp, flags
    stack_max 1536
    stack_net 0
end

// ============================================================================
// Growable Buffer Helpers
// ============================================================================

align 4
// db_init(db*, cap)
db_init:
    do
        let db_in @ abi.arg0, cap_in @ abi.arg1
        let db @ abi.s0, cap @ abi.s1
        let a0 @ abi.arg0, r0 @ abi.ret0
        let zero @ abi.arg2
        frame save abi.lr, abi.s0, abi.s1, align 16
            db = db_in
            cap = cap_in
            a0 = cap
            invoke sys.alloc
            mem64[db + DB_PTR] = r0
            zero = 0
            mem64[db + DB_LEN] = zero
            mem64[db + DB_CAP] = cap
        end
        ret
    end

// db_ensure(db*, add)
db_ensure:
    do
        let db_in @ abi.arg0, add_in @ abi.arg1
        let len @ abi.arg2, cap @ abi.arg3, need @ abi.arg4
        let db @ abi.s0, cap_s @ abi.s1, newp @ abi.s2
        let a0 @ abi.arg0, r0 @ abi.ret0
        let oldp @ abi.arg1, idx @ abi.arg3, bv @ abi.arg5
        len = mem64[db_in + DB_LEN]
        cap = mem64[db_in + DB_CAP]
        need = len
        need += add_in
        if need >u cap then
            frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
                db = db_in
                cap_s = cap
                repeat
                    cap_s <<= 1
                until cap_s >=u need
                a0 = cap_s
                invoke sys.alloc
                newp = r0
                oldp = mem64[db + DB_PTR]
                len = mem64[db + DB_LEN]
                idx = 0
                while idx <s len do
                    bv:32 = mem8[oldp + idx]
                    mem8[newp + idx] = bv:32
                    idx += 1
                end
                mem64[db + DB_PTR] = newp
                mem64[db + DB_CAP] = cap_s
            end
        end
        ret
    end

// db_u8(db*, val)
db_u8:
    do
        let db_in @ abi.arg0, val_in @ abi.arg1
        let db @ abi.s0, val @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ptr @ abi.arg2, len @ abi.arg3
        frame save abi.lr, abi.s0, abi.s1, align 16
            db = db_in
            val = val_in
            a0 = db
            a1 = 1
            invoke db_ensure
            ptr = mem64[db + DB_PTR]
            len = mem64[db + DB_LEN]
            mem8[ptr + len] = val:32
            len += 1
            mem64[db + DB_LEN] = len
        end
        ret
    end

// db_u16(db*, val)
db_u16:
    do
        let db_in @ abi.arg0, val_in @ abi.arg1
        let db @ abi.s0, val @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ptr @ abi.arg2, len @ abi.arg3
        frame save abi.lr, abi.s0, abi.s1, align 16
            db = db_in
            val = val_in
            a0 = db
            a1 = 2
            invoke db_ensure
            ptr = mem64[db + DB_PTR]
            len = mem64[db + DB_LEN]
            mem8[ptr + len] = val:32
            val >>= 8
            len += 1
            mem8[ptr + len] = val:32
            len += 1
            mem64[db + DB_LEN] = len
        end
        ret
    end

// db_u32(db*, val)
db_u32:
    do
        let db_in @ abi.arg0, val_in @ abi.arg1
        let db @ abi.s0, val @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ptr @ abi.arg2, len @ abi.arg3, cnt @ abi.arg4
        frame save abi.lr, abi.s0, abi.s1, align 16
            db = db_in
            val = val_in
            a0 = db
            a1 = 4
            invoke db_ensure
            ptr = mem64[db + DB_PTR]
            len = mem64[db + DB_LEN]
            cnt = 4
            repeat
                mem8[ptr + len] = val:32
                val >>= 8
                len += 1
                cnt -= 1
            until cnt == 0
            mem64[db + DB_LEN] = len
        end
        ret
    end

// db_u64(db*, val)
db_u64:
    do
        let db_in @ abi.arg0, val_in @ abi.arg1
        let db @ abi.s0, val @ abi.s1
        let a0 @ abi.arg0, a1 @ abi.arg1
        let ptr @ abi.arg2, len @ abi.arg3, cnt @ abi.arg4
        frame save abi.lr, abi.s0, abi.s1, align 16
            db = db_in
            val = val_in
            a0 = db
            a1 = 8
            invoke db_ensure
            ptr = mem64[db + DB_PTR]
            len = mem64[db + DB_LEN]
            cnt = 8
            repeat
                mem8[ptr + len] = val:32
                val >>= 8
                len += 1
                cnt -= 1
            until cnt == 0
            mem64[db + DB_LEN] = len
        end
        ret
    end

// db_bytes(db*, src, len)
db_bytes:
    do
        let db_in @ abi.arg0, src_in @ abi.arg1, len_in @ abi.arg2
        let db @ abi.s0, src @ abi.s1, nbytes @ abi.s2
        let a0 @ abi.arg0, a1 @ abi.arg1
        let dst @ abi.arg2, cur @ abi.arg3, idx @ abi.arg4, bv @ abi.arg5
        if len_in ~= 0 then
            frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
                db = db_in
                src = src_in
                nbytes = len_in
                a0 = db
                a1 = nbytes
                invoke db_ensure
                dst = mem64[db + DB_PTR]
                cur = mem64[db + DB_LEN]
                dst += cur
                idx = 0
                while idx <s nbytes do
                    bv:32 = mem8[src + idx]
                    mem8[dst + idx] = bv:32
                    idx += 1
                end
                cur += nbytes
                mem64[db + DB_LEN] = cur
            end
        end
        ret
    end

// db_align8(db*)
db_align8:
    do
        let db_in @ abi.arg0
        let db @ abi.s0
        let a0 @ abi.arg0, a1 @ abi.arg1
        let rem @ abi.arg2
        frame save abi.lr, abi.s0, align 16
            db = db_in
            rem = mem64[db + DB_LEN]
            rem &= 7
            while rem ~= 0 do
                a0 = db
                a1 = 0
                invoke db_u8
                rem = mem64[db + DB_LEN]
                rem &= 7
            end
        end
        ret
    end

// ============================================================================
// FIPS 180-4 SHA-256 (software AArch64)
// sha256_compute(x0=data_ptr, x1=data_len, x2=out32_ptr)
// ============================================================================

align 4
sha256_k:
    dword 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    dword 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    dword 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    dword 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    dword 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    dword 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    dword 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    dword 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    dword 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    dword 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    dword 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    dword 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    dword 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    dword 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    dword 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    dword 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

sha256_iv:
    dword 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    dword 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19

align 4
// sha256_compress(state_u32[8], block64, w_u32[64])
sha256_compress:
    do
        let h_in @ abi.arg0, blk_in @ abi.arg1, w_in @ abi.arg2
        let a @ abi.s0, b @ abi.s1, c @ abi.s2, d @ abi.s3, e @ abi.s4
        let f @ abi.arg0, g @ abi.arg1, h @ abi.arg2
        let t1 @ abi.arg3, t2 @ abi.arg4, idx @ abi.arg5
        let temp1 @ abi.t0, w_ptr @ abi.t1

        frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h_ptr: u64, k_ptr: u64)
            mem64[stack + frame.h_ptr] = h_in
            w_ptr = w_in
            // Use a = blk_in during W[0..15] load
            a = blk_in

            // Load W[0..15] big-endian
            idx = 0
            while idx <s 16 do
                b = idx
                b <<= 2
                t1:32 = mem8[a + b]
                t1:32 <<= 24
                b += 1
                t2:32 = mem8[a + b]
                t2:32 <<= 16
                t1:32 |= t2:32
                b += 1
                t2:32 = mem8[a + b]
                t2:32 <<= 8
                t1:32 |= t2:32
                b += 1
                t2:32 = mem8[a + b]
                t1:32 |= t2:32
                mem32[w_ptr + idx * 4] = t1:32
                idx += 1
            end

            // Expand W[16..63]
            while idx <s 64 do
                // s0 = rotr(W[i-15], 7) ^ rotr(W[i-15], 18) ^ (W[i-15] >> 3)
                b = idx
                b -= 15
                c:32 = mem32[w_ptr + b * 4]
                if_arch aarch64
                    ror @t1:32, @c:32, 7
                    ror @t2:32, @c:32, 18
                elseif_arch x86
                    mov @t1:32, @c:32
                    ror @t1:32, 7
                    mov @t2:32, @c:32
                    ror @t2:32, 18
                end
                t1:32 ~= t2:32
                c:32 >>= 3
                t1:32 ~= c:32
                // d = s0
                d:32 = t1:32

                // s1 = rotr(W[i-2], 17) ^ rotr(W[i-2], 19) ^ (W[i-2] >> 10)
                b = idx
                b -= 2
                c:32 = mem32[w_ptr + b * 4]
                if_arch aarch64
                    ror @t1:32, @c:32, 17
                    ror @t2:32, @c:32, 19
                elseif_arch x86
                    mov @t1:32, @c:32
                    ror @t1:32, 17
                    mov @t2:32, @c:32
                    ror @t2:32, 19
                end
                t1:32 ~= t2:32
                c:32 >>= 10
                t1:32 ~= c:32
                // t1 = s1

                b = idx
                b -= 16
                c:32 = mem32[w_ptr + b * 4]
                b = idx
                b -= 7
                t2:32 = mem32[w_ptr + b * 4]
                c:32 += d:32
                c:32 += t2:32
                c:32 += t1:32
                mem32[w_ptr + idx * 4] = c:32
                idx += 1
            end

            // Save sha256_k pointer
            addr.near @t1, sha256_k
            mem64[stack + frame.k_ptr] = t1

            // Load a..h from H[0..7]
            t1 = mem64[stack + frame.h_ptr]
            a:32 = mem32[t1]
            b:32 = mem32[t1 + 4]
            c:32 = mem32[t1 + 8]
            d:32 = mem32[t1 + 12]
            e:32 = mem32[t1 + 16]
            f:32 = mem32[t1 + 20]
            g:32 = mem32[t1 + 24]
            h:32 = mem32[t1 + 28]

            idx = 0
            while idx <s 64 do
                // S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                if_arch aarch64
                    ror @t1:32, @e:32, 6
                    ror @t2:32, @e:32, 11
                elseif_arch x86
                    mov @t1:32, @e:32
                    ror @t1:32, 6
                    mov @t2:32, @e:32
                    ror @t2:32, 11
                end
                t1:32 ~= t2:32
                if_arch aarch64
                    ror @t2:32, @e:32, 25
                elseif_arch x86
                    mov @t2:32, @e:32
                    ror @t2:32, 25
                end
                t1:32 ~= t2:32
                temp1:32 = h:32
                temp1:32 += t1:32

                // ch = (e & f) ^ (~e & g)
                t1:32 = e:32
                t1:32 &= f:32
                t2:32 = e:32
                t2:32 = ~t2:32
                t2:32 &= g:32
                t1:32 ~= t2:32
                temp1:32 += t1:32

                // + K[i] + W[i]
                t1 = mem64[stack + frame.k_ptr]
                t2:32 = mem32[t1 + idx * 4]
                temp1:32 += t2:32
                t2:32 = mem32[w_ptr + idx * 4]
                temp1:32 += t2:32

                // S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                if_arch aarch64
                    ror @t1:32, @a:32, 2
                    ror @t2:32, @a:32, 13
                elseif_arch x86
                    mov @t1:32, @a:32
                    ror @t1:32, 2
                    mov @t2:32, @a:32
                    ror @t2:32, 13
                end
                t1:32 ~= t2:32
                if_arch aarch64
                    ror @t2:32, @a:32, 22
                elseif_arch x86
                    mov @t2:32, @a:32
                    ror @t2:32, 22
                end
                t1:32 ~= t2:32

                // maj = (a & (b | c)) | (b & c); h is dead now
                t2:32 = b:32
                t2:32 |= c:32
                t2:32 &= a:32
                h:32 = b:32
                h:32 &= c:32
                t2:32 |= h:32
                // temp2 = S0 + maj in t1
                t1:32 += t2:32

                h:32 = g:32
                g:32 = f:32
                f:32 = e:32
                e:32 = d:32
                e:32 += temp1:32
                d:32 = c:32
                c:32 = b:32
                b:32 = a:32
                a:32 = temp1:32
                a:32 += t1:32

                idx += 1
            end

            // Accumulate back into H[0..7]
            t1 = mem64[stack + frame.h_ptr]
            t2:32 = mem32[t1]
            t2:32 += a:32
            mem32[t1] = t2:32
            t2:32 = mem32[t1 + 4]
            t2:32 += b:32
            mem32[t1 + 4] = t2:32
            t2:32 = mem32[t1 + 8]
            t2:32 += c:32
            mem32[t1 + 8] = t2:32
            t2:32 = mem32[t1 + 12]
            t2:32 += d:32
            mem32[t1 + 12] = t2:32
            t2:32 = mem32[t1 + 16]
            t2:32 += e:32
            mem32[t1 + 16] = t2:32
            t2:32 = mem32[t1 + 20]
            t2:32 += f:32
            mem32[t1 + 20] = t2:32
            t2:32 = mem32[t1 + 24]
            t2:32 += g:32
            mem32[t1 + 24] = t2:32
            t2:32 = mem32[t1 + 28]
            t2:32 += h:32
            mem32[t1 + 28] = t2:32
        end
        ret
    end

// sha256_compute(data_ptr, data_len, out32_ptr)
sha256_compute:
    do
        let data_in @ abi.arg0, len_in @ abi.arg1, out_in @ abi.arg2
        let data @ abi.s0, dlen @ abi.s1, out32 @ abi.s2, off @ abi.s3, pad @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.arg3, t1 @ abi.arg4, t2 @ abi.arg5, t3 @ abi.t0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h_buf: u8[32], pad_buf: u8[64], w_buf: u8[256]), align 16
            data = data_in
            dlen = len_in
            out32 = out_in

            // Init H[0..7]
            addr.near @t0, sha256_iv
            addr_stack @a0, frame.h_buf
            t1 = 0
            while t1 <s 8 do
                t2:32 = mem32[t0 + t1 * 4]
                mem32[a0 + t1 * 4] = t2:32
                t1 += 1
            end

            // Process full 64-byte blocks
            off = 0
            t0 = 64
            while t0 <=u dlen do
                addr_stack @a0, frame.h_buf
                a1 = data
                a1 += off
                addr_stack @a2, frame.w_buf
                invoke sha256_compress
                off += 64
                t0 = off
                t0 += 64
            end

            // Zero 64-byte pad block
            addr_stack @pad, frame.pad_buf
            t0 = 0
            t1 = 0
            while t0 <s 64 do
                mem64[pad + t0] = t1
                t0 += 8
            end

            // Copy remaining bytes (rem = dlen - off, 0..63)
            t1 = dlen
            t1 -= off
            t0 = 0
            while t0 <s t1 do
                t2 = off
                t2 += t0
                t3:32 = mem8[data + t2]
                mem8[pad + t0] = t3:32
                t0 += 1
            end
            t3 = 0x80
            mem8[pad + t1] = t3:32

            // If rem >= 56, compress this block and zero a fresh block for length
            if t1 >=s 56 then
                addr_stack @a0, frame.h_buf
                a1 = pad
                addr_stack @a2, frame.w_buf
                invoke sha256_compress
                t0 = 0
                t1 = 0
                while t0 <s 64 do
                    mem64[pad + t0] = t1
                    t0 += 8
                end
            end

            // Append bit length (big-endian u64) at pad[56..63]
            t1 = dlen
            t1 <<= 3
            t0 = 63
            repeat
                mem8[pad + t0] = t1:32
                t1 >>= 8
                t0 -= 1
            until t0 <s 56

            addr_stack @a0, frame.h_buf
            a1 = pad
            addr_stack @a2, frame.w_buf
            invoke sha256_compress

            // Write 32-byte big-endian digest to out32
            addr_stack @a0, frame.h_buf
            t0 = 0
            while t0 <s 8 do
                t1:32 = mem32[a0 + t0 * 4]
                t2 = t0
                t2 <<= 2
                t3:32 = t1:32
                t3:32 >>= 24
                mem8[out32 + t2] = t3:32
                t2 += 1
                t3:32 = t1:32
                t3:32 >>= 16
                mem8[out32 + t2] = t3:32
                t2 += 1
                t3:32 = t1:32
                t3:32 >>= 8
                mem8[out32 + t2] = t3:32
                t2 += 1
                mem8[out32 + t2] = t1:32
                t0 += 1
            end
        end
        ret
    end

// ============================================================================
// Recording Hooks (no-ops when ST_DEFOGGER_PATH == 0)
// ============================================================================

align 4
// ensure_exp_init() — ensures ST_EXP_BUF exists with root sentinel at index 0
ensure_exp_init:
    do
        let buf @ abi.t0, a0 @ abi.arg0, r0 @ abi.ret0, tmp @ abi.arg1
        buf = mem64[state + kyogre.ST_EXP_BUF]
        if buf == 0 then
            frame save abi.lr, align 16
                movi @a0, 16384 * RE_SIZE
                invoke sys.alloc
                mem64[state + kyogre.ST_EXP_BUF] = r0
                tmp = 1
                mem64[state + kyogre.ST_EXP_LEN] = tmp
                tmp = 16384
                mem64[state + kyogre.ST_EXP_CAP] = tmp
            end
        end
        ret
    end

// push_exp(kind, file_ptr, line, name_ptr, detail) -> old_exp
push_exp:
    do
        let k_in @ abi.arg0, f_in @ abi.arg1, l_in @ abi.arg2
        let n_in @ abi.arg3, d_in @ abi.arg4
        let k_s @ abi.s0, f_s @ abi.s1, l_s @ abi.s2, n_s @ abi.s3, d_s @ abi.s4
        let res @ abi.ret0
        let elen @ abi.arg1, ecap @ abi.arg2, old_exp @ abi.arg3
        let ebuf @ abi.arg4, slot @ abi.arg5, tmp @ abi.t0
        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            res = 0
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            k_s = k_in
            f_s = f_in
            l_s = l_in
            n_s = n_in
            d_s = d_in
            invoke ensure_exp_init
            elen = mem64[state + kyogre.ST_EXP_LEN]
            ecap = mem64[state + kyogre.ST_EXP_CAP]
            old_exp = mem64[state + kyogre.ST_CUR_EXP]
            if elen <s ecap then
                ebuf = mem64[state + kyogre.ST_EXP_BUF]
                slot = RE_SIZE
                slot *= elen
                slot += ebuf
                mem64[slot + RE_PARENT] = old_exp
                mem64[slot + RE_KIND] = k_s
                mem64[slot + RE_FILE] = f_s
                mem64[slot + RE_LINE] = l_s
                mem64[slot + RE_NAME] = n_s
                mem64[slot + RE_DETAIL] = d_s
                tmp = elen
                tmp += 1
                mem64[state + kyogre.ST_EXP_LEN] = tmp
                mem64[state + kyogre.ST_CUR_EXP] = elen
            end
            res = old_exp
        end
        ret
    end

// pop_exp(old_exp)
pop_exp:
    do
        let old_exp @ abi.arg0, p @ abi.t0
        p = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if p ~= 0 then
            mem64[state + kyogre.ST_CUR_EXP] = old_exp
        end
        ret
    end

// pop_frame_exp() — if current expansion is EXP_FRAME, pop to its parent
pop_frame_exp:
    do
        let p @ abi.t0, cur @ abi.t1, buf @ abi.arg0
        let slot @ abi.arg1, val @ abi.arg2
        p = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if p ~= 0 then
            cur = mem64[state + kyogre.ST_CUR_EXP]
            if cur ~= 0 then
                buf = mem64[state + kyogre.ST_EXP_BUF]
                if buf ~= 0 then
                    slot = RE_SIZE
                    slot *= cur
                    slot += buf
                    val = mem64[slot + RE_KIND]
                    if val == EXP_FRAME then
                        val = mem64[slot + RE_PARENT]
                        mem64[state + kyogre.ST_CUR_EXP] = val
                    end
                end
            end
        end
        ret
    end

// clone_exp_under(orig_exp, new_parent) -> chained_exp
// Chains orig_exp's ancestor path (up to 16 levels) under new_parent so parent_id < self_id.
clone_exp_under:
    do
        let orig_in @ abi.arg0, par_in @ abi.arg1, res @ abi.ret0
        let cur_par @ abi.s0, depth @ abi.s1, walk @ abi.s2, ebuf @ abi.s3
        let ids_p @ abi.arg2, elen @ abi.arg3, ecap @ abi.arg4
        let src_p @ abi.arg5, dst_p @ abi.t0, tmp @ abi.t1
        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            res = 0
            ret
        end
        if orig_in == 0 then
            res = par_in
            ret
        end
        frame save abi.s0, abi.s1, abi.s2, abi.s3, locals(ids: u64[16])
            cur_par = par_in
            depth = 0
            walk = orig_in
            ebuf = mem64[state + kyogre.ST_EXP_BUF]
            addr_stack @ids_p, frame.ids
            while walk ~= 0 do
                if depth >=s 16 then
                    walk = 0
                else
                    mem64[ids_p + depth * 8] = walk
                    depth += 1
                    src_p = RE_SIZE
                    src_p *= walk
                    src_p += ebuf
                    walk = mem64[src_p + RE_PARENT]
                end
            end
            while depth ~= 0 do
                depth -= 1
                walk = mem64[ids_p + depth * 8]
                elen = mem64[state + kyogre.ST_EXP_LEN]
                ecap = mem64[state + kyogre.ST_EXP_CAP]
                if elen >=s ecap then
                    depth = 0
                else
                    src_p = RE_SIZE
                    src_p *= walk
                    src_p += ebuf
                    dst_p = RE_SIZE
                    dst_p *= elen
                    dst_p += ebuf
                    mem64[dst_p + RE_PARENT] = cur_par
                    tmp = mem64[src_p + RE_KIND]
                    mem64[dst_p + RE_KIND] = tmp
                    tmp = mem64[src_p + RE_FILE]
                    mem64[dst_p + RE_FILE] = tmp
                    tmp = mem64[src_p + RE_LINE]
                    mem64[dst_p + RE_LINE] = tmp
                    tmp = mem64[src_p + RE_NAME]
                    mem64[dst_p + RE_NAME] = tmp
                    tmp = mem64[src_p + RE_DETAIL]
                    mem64[dst_p + RE_DETAIL] = tmp
                    tmp = elen
                    tmp += 1
                    mem64[state + kyogre.ST_EXP_LEN] = tmp
                    cur_par = elen
                end
            end
            res = cur_par
        end
        ret
    end

// record_frame(ActiveFrame*, mod, scope, file_ptr, open_line)
record_frame:
    do
        let fr_in @ abi.arg0, mod_in @ abi.arg1, scp_in @ abi.arg2
        let fil_in @ abi.arg3, lin_in @ abi.arg4
        let fr @ abi.s0, mod_s @ abi.s1, scp_s @ abi.s2, fil_s @ abi.s3, lin_s @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let fbuf @ abi.arg1, flen @ abi.arg2, rn @ abi.arg3
        let dst @ abi.arg4, mask @ abi.arg5, arr @ abi.t0, idx @ abi.t1
        idx = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if idx == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            fr = fr_in
            mod_s = mod_in
            scp_s = scp_in
            fil_s = fil_in
            lin_s = lin_in

            fbuf = mem64[state + kyogre.ST_FRAMES_BUF]
            if fbuf == 0 then
                movi @a0, 4096 * RF_SIZE
                invoke sys.alloc
                mem64[state + kyogre.ST_FRAMES_BUF] = r0
                fbuf = r0
            end
            flen = mem64[state + kyogre.ST_FRAMES_LEN]
            idx = 4096
            if flen <s idx then
                dst = RF_SIZE
                dst *= flen
                dst += fbuf
                idx = mem64[fr + frames.FR_ID]
                mem64[dst + RF_FID] = idx
                mem64[dst + RF_MOD] = mod_s
                mem64[dst + RF_SCOPE] = scp_s
                mem64[dst + RF_FILE] = fil_s
                mem64[dst + RF_LINE] = lin_s
                idx = mem64[fr + frames.FR_FRAME_SZ]
                mem64[dst + RF_FRSZ] = idx
                idx = mem64[fr + frames.FR_LOCALS_SZ]
                mem64[dst + RF_LOCSZ] = idx
                idx = mem64[fr + frames.FR_SAVE_AREA]
                mem64[dst + RF_SAVAREA] = idx
                idx = mem64[fr + frames.FR_SAVE_BASE]
                mem64[dst + RF_SAVBASE] = idx

                // Build saved GP mask from save_regs[0..n_saved)
                mask = 0
                fbuf = mem64[fr + frames.FR_NSAVED]
                arr = fr
                arr += frames.FR_SAVED
                idx = 0
                while idx <s fbuf do
                    rn:32 = mem8[arr + idx]
                    if rn:32 <=u 63 then
                        a0 = 1
                        if_arch aarch64
                            lsl @a0, @a0, @rn
                        elseif_arch x86
                            shl @a0, cl
                        end
                        mask |= a0
                    end
                    idx += 1
                end
                mem64[dst + RF_GPMASK] = mask

                // Build saved vec mask from save_dregs[0..n_saved_d)
                mask = 0
                fbuf = mem64[fr + frames.FR_NSAVED_D]
                arr = fr
                arr += frames.FR_SAVED_D
                idx = 0
                while idx <s fbuf do
                    rn:32 = mem8[arr + idx]
                    if rn:32 <=u 63 then
                        a0 = 1
                        if_arch aarch64
                            lsl @a0, @a0, @rn
                        elseif_arch x86
                            shl @a0, cl
                        end
                        mask |= a0
                    end
                    idx += 1
                end
                mem64[dst + RF_VECMASK] = mask

                flen += 1
                mem64[state + kyogre.ST_FRAMES_LEN] = flen
            end
        end
        ret
    end

// push_rec_range(addr, foff, size, reg, stmt, flags)
push_rec_range:
    do
        let addr_in @ abi.arg0, foff_in @ abi.arg1, sz_in @ abi.arg2
        let reg_in @ abi.arg3, stmt_in @ abi.arg4, flg_in @ abi.arg5
        let addr_s @ abi.s0, foff_s @ abi.s1, sz_s @ abi.s2, reg_s @ abi.s3, stmt_s @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let rbuf @ abi.arg1, rlen @ abi.arg2, rcap @ abi.arg3
        let ncap @ abi.arg4, tmp @ abi.arg5, dst @ abi.t0, idx @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_flags: u64, sp_ncap: u64), align 16
            addr_s = addr_in
            foff_s = foff_in
            sz_s = sz_in
            reg_s = reg_in
            stmt_s = stmt_in
            mem64[stack + frame.sp_flags] = flg_in

            rbuf = mem64[state + kyogre.ST_DFG_RANGES]
            rlen = mem64[state + kyogre.ST_DFG_RLEN]
            rcap = mem64[state + kyogre.ST_DFG_RCAP]
            if rlen >=s rcap then
                if rcap == 0 then
                    ncap = 4096
                else
                    ncap = rcap
                    ncap <<= 1
                end
                mem64[stack + frame.sp_ncap] = ncap
                a0 = RR_SIZE
                a0 *= ncap
                invoke sys.alloc
                dst = r0
                rbuf = mem64[state + kyogre.ST_DFG_RANGES]
                rlen = mem64[state + kyogre.ST_DFG_RLEN]
                tmp = RR_SIZE
                tmp *= rlen
                idx = 0
                while idx <u tmp do
                    rcap = mem64[rbuf + idx]
                    mem64[dst + idx] = rcap
                    idx += 8
                end
                mem64[state + kyogre.ST_DFG_RANGES] = dst
                ncap = mem64[stack + frame.sp_ncap]
                mem64[state + kyogre.ST_DFG_RCAP] = ncap
                rbuf = dst
                rlen = mem64[state + kyogre.ST_DFG_RLEN]
            end
            dst = RR_SIZE
            dst *= rlen
            dst += rbuf
            mem64[dst + RR_ADDR] = addr_s
            mem64[dst + RR_FOFF] = foff_s
            mem64[dst + RR_SIZE_B] = sz_s
            mem64[dst + RR_REG] = reg_s
            mem64[dst + RR_STMT] = stmt_s
            tmp = mem64[stack + frame.sp_flags]
            mem64[dst + RR_FLAGS] = tmp
            rlen += 1
            mem64[state + kyogre.ST_DFG_RLEN] = rlen
        end
        ret
    end

// push_rec_resv(vaddr, size, reg, stmt, flags)
push_rec_resv:
    do
        let vaddr_in @ abi.arg0, sz_in @ abi.arg1, reg_in @ abi.arg2
        let stmt_in @ abi.arg3, flg_in @ abi.arg4
        let vaddr_s @ abi.s0, sz_s @ abi.s1, reg_s @ abi.s2, stmt_s @ abi.s3, flg_s @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let rbuf @ abi.arg1, rlen @ abi.arg2, dst @ abi.arg3, tmp @ abi.arg4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            vaddr_s = vaddr_in
            sz_s = sz_in
            reg_s = reg_in
            stmt_s = stmt_in
            flg_s = flg_in

            rbuf = mem64[state + kyogre.ST_DFG_RESV]
            if rbuf == 0 then
                movi @a0, 16384 * RR_SIZE
                invoke sys.alloc
                mem64[state + kyogre.ST_DFG_RESV] = r0
                rbuf = r0
            end
            rlen = mem64[state + kyogre.ST_DFG_RESV_LEN]
            tmp = 16384
            if rlen <s tmp then
                dst = RR_SIZE
                dst *= rlen
                dst += rbuf
                mem64[dst + RR_ADDR] = vaddr_s
                tmp = 0
                mem64[dst + RR_FOFF] = tmp
                mem64[dst + RR_SIZE_B] = sz_s
                mem64[dst + RR_REG] = reg_s
                mem64[dst + RR_STMT] = stmt_s
                mem64[dst + RR_FLAGS] = flg_s
                rlen += 1
                mem64[state + kyogre.ST_DFG_RESV_LEN] = rlen
            end
        end
        ret
    end

// record_raw_stmt(Stmt*, off_before, off_after)
record_raw_stmt:
    do
        let stmt_in @ abi.arg0, ob_in @ abi.arg1, oa_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let tmp @ abi.t0, kind @ abi.t1
        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            ret
        end
        kind = mem64[stmt_in + kyogre.SN_KIND]
        if kind == kyogre.STMT_RESERVE then
            tmp = mem64[state + kyogre.ST_ORG]
            kind = mem64[stmt_in + kyogre.SN_OFFSET]
            tmp += kind
            a1 = mem64[stmt_in + kyogre.SN_ARG1]
            a2 = mem64[stmt_in + kyogre.SN_SRC_REG]
            a3 = stmt_in
            a0 = tmp
            a4 = 0
            tail_invoke push_rec_resv
        end
        if oa_in <=u ob_in then
            ret
        end
        tmp = mem64[state + kyogre.ST_ORG]
        tmp += ob_in
        a2 -= ob_in
        a4 = stmt_in
        a3 = mem64[a4 + kyogre.SN_SRC_REG]
        a0 = tmp
        a5 = 0
        tail_invoke push_rec_range
    end

// record_obj_stmt(reg_idx, Stmt*, off_before, off_after)
record_obj_stmt:
    do
        let reg_in @ abi.arg0, stmt_in @ abi.arg1, ob_in @ abi.arg2, oa_in @ abi.arg3
        let reg_s @ abi.s0, stmt_s @ abi.s1, ob_s @ abi.s2, oa_s @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, tmp @ abi.t0, kind @ abi.t1

        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            reg_s = reg_in
            stmt_s = stmt_in
            ob_s = ob_in
            oa_s = oa_in
            a0 = reg_s
            invoke core.reg_ptr
            tmp = mem64[r0 + kyogre.RG_ATTRS]
            tmp &= 8
            kind = mem64[stmt_s + kyogre.SN_KIND]
            if tmp ~= 0 then
                // REG_ATTR_NOBITS
                if kind == kyogre.STMT_RESERVE then
                    a0 = mem64[stmt_s + kyogre.SN_OFFSET]
                    a1 = mem64[stmt_s + kyogre.SN_ARG1]
                    a2 = reg_s
                    a3 = stmt_s
                    a4 = 1
                    invoke push_rec_resv
                else
                    if oa_s >u ob_s then
                        a0 = ob_s
                        a1 = oa_s
                        a1 -= ob_s
                        a2 = reg_s
                        a3 = stmt_s
                        a4 = 1
                        invoke push_rec_resv
                    end
                end
            else
                if kind == kyogre.STMT_RESERVE then
                    a0 = mem64[stmt_s + kyogre.SN_OFFSET]
                    a1 = mem64[stmt_s + kyogre.SN_ARG1]
                    a2 = reg_s
                    a3 = stmt_s
                    a4 = 0
                    invoke push_rec_resv
                else
                    if oa_s >u ob_s then
                        a0 = ob_s
                        a1 = 0
                        a2 = oa_s
                        a2 -= ob_s
                        a3 = reg_s
                        a4 = stmt_s
                        a5 = 0
                        invoke push_rec_range
                    end
                end
            end
        end
        ret
    end

// ElfLayoutArgs layout (56 bytes): caller-owned parameter record for record_elf_layout(args*)
ELA_SECS    = 0
ELA_SEC_LEN = 8
ELA_R2S     = 16
ELA_REG_LEN = 24
ELA_SHSTR   = 32
ELA_SHOFF   = 40
ELA_TOTLEN  = 48
ELA_SIZE    = 56

// record_elf_layout(ElfLayoutArgs*)
record_elf_layout:
    do
        let args_in @ abi.arg0
        let args_s @ abi.s0, secs @ abi.s1, sec_len @ abi.s2, elfs @ abi.s3
        let rcnt @ abi.s0
        let a0 @ abi.arg0, r0 @ abi.ret0
        let num @ abi.ret0, rem @ abi.ret1
        let sec_idx @ abi.arg3, es_p @ abi.arg4, shndx @ abi.arg5
        let div24 @ abi.t0, tmp @ abi.t1

        assert_distinct num, rem
        assert_distinct num, div24
        assert_distinct rem, div24

        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            args_s = args_in
            secs = mem64[args_s + ELA_SECS]
            sec_len = mem64[args_s + ELA_SEC_LEN]

            a0 = ELFS_SIZE
            invoke sys.alloc
            elfs = r0
            mem64[state + kyogre.ST_DFG_ELF] = elfs
            mem64[elfs + ELFS_SECS] = secs
            mem64[elfs + ELFS_SEC_LEN] = sec_len
            tmp = mem64[args_s + ELA_R2S]
            mem64[elfs + ELFS_R2S] = tmp
            tmp = mem64[args_s + ELA_REG_LEN]
            mem64[elfs + ELFS_REG_LEN] = tmp
            tmp = mem64[args_s + ELA_SHSTR]
            mem64[elfs + ELFS_SHSTR] = tmp
            tmp = mem64[args_s + ELA_SHOFF]
            mem64[elfs + ELFS_SHOFF] = tmp
            tmp = mem64[args_s + ELA_TOTLEN]
            mem64[elfs + ELFS_TOTLEN] = tmp

            // Allocate reloc_counts[sec_len] (u32 each) and populate from SHT_RELA sections
            a0 = sec_len
            a0 += 1
            a0 <<= 2
            invoke sys.alloc
            mem64[elfs + ELFS_RCNT] = r0
            rcnt = r0
            sec_idx = 1
            while sec_idx <s sec_len do
                es_p = elf64_obj.ES_STRUCT_SIZE
                es_p *= sec_idx
                es_p += secs
                tmp = mem64[es_p + elf64_obj.ES_TYPE]
                if tmp == elf64_obj.SHT_RELA then
                    shndx = mem64[es_p + elf64_obj.ES_INFO]
                    if shndx <u sec_len then
                        num = mem64[es_p + elf64_obj.ES_SIZE_B]
                        div24 = 24
                        if_arch aarch64
                            udiv @num, @num, @div24
                        elseif_arch x86
                            xor edx, edx
                            div @div24
                        end
                        tmp:32 = mem32[rcnt + shndx * 4]
                        tmp:32 += num:32
                        mem32[rcnt + shndx * 4] = tmp:32
                    end
                end
                sec_idx += 1
            end
        end
        ret
    end

// ============================================================================
// Path Prefix Mapping (--path-prefix-map OLD=NEW)
// ============================================================================

PMAP_MAX = 64

align 4
// is_pmap_eq_opt(arg) -> 1 if starts with "--remap-path=", else 0
is_pmap_eq_opt:
    do
        let arg @ abi.arg0, pfx @ abi.arg1, idx @ abi.arg2
        let c1 @ abi.arg3, c2 @ abi.arg4, res @ abi.ret0
        addr.near @pfx, _ipm_pfx
        idx = 0
        while idx <s 32 do
            c1:32 = mem8[pfx + idx]
            if c1:32 == 0 then
                res = 1
                ret
            end
            c2:32 = mem8[arg + idx]
            if c1:32 ~= c2:32 then
                res = 0
                ret
            end
            idx += 1
        end
        res = 0
        ret
    end
_ipm_pfx: byte "--remap-path=", 0

align 4
// add_path_prefix_map(arg_cstr "OLD=NEW") -> 1/0
add_path_prefix_map:
    do
        let arg_in @ abi.arg0
        let arg @ abi.s0, cur @ abi.s1, old_len @ abi.s2, new_p @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let chr @ abi.arg2, plen @ abi.arg3, arr_o @ abi.arg4, arr_n @ abi.arg5
        let ok @ abi.t0
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            arg = arg_in
            cur = arg
            ok = 0
            chr:32 = mem8[cur]
            while chr:32 ~= 0 do
                if chr:32 == '=' then
                    ok = 1
                    chr = 0
                else
                    cur += 1
                    chr:32 = mem8[cur]
                end
            end
            if ok ~= 0 then
                old_len = cur
                old_len -= arg
                if old_len == 0 then
                    ok = 0
                else
                    new_p = cur
                    new_p += 1
                    plen = mem64[state + kyogre.ST_PMAP_LEN]
                    if plen >=s PMAP_MAX then
                        ok = 0
                    else
                        arr_o = mem64[state + kyogre.ST_PMAP_OLD]
                        if arr_o == 0 then
                            a0 = PMAP_MAX * 8
                            invoke sys.alloc
                            mem64[state + kyogre.ST_PMAP_OLD] = r0
                            a0 = PMAP_MAX * 8
                            invoke sys.alloc
                            mem64[state + kyogre.ST_PMAP_NEW] = r0
                        end
                        a0 = arg
                        a1 = old_len
                        invoke sys.strndup
                        plen = mem64[state + kyogre.ST_PMAP_LEN]
                        arr_o = mem64[state + kyogre.ST_PMAP_OLD]
                        arr_n = mem64[state + kyogre.ST_PMAP_NEW]
                        mem64[arr_o + plen * 8] = r0
                        mem64[arr_n + plen * 8] = new_p
                        plen += 1
                        mem64[state + kyogre.ST_PMAP_LEN] = plen
                        ok = 1
                    end
                end
            end
            r0 = ok
        end
        ret
    end

align 4
// map_path(path) -> remapped_path (last matching --path-prefix-map wins)
map_path:
    do
        let path_in @ abi.arg0, res @ abi.ret0
        let path @ abi.s0, cnt @ abi.s1, old_p @ abi.s2, new_p @ abi.s3, tail @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let idx @ abi.arg1, c1 @ abi.arg2, c2 @ abi.arg3, tmp @ abi.arg4
        let done_f @ abi.arg5, buf @ abi.t0, j @ abi.t1

        if path_in == 0 then
            res := path_in
            ret
        end
        tmp = mem64[state + kyogre.ST_PMAP_LEN]
        if tmp == 0 then
            res := path_in
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_old_arr: u64, sp_new_arr: u64, sp_nlen: u64, sp_tlen: u64, sp_res: u64), align 16
            path = path_in
            cnt = tmp
            new_p = 0
            tail = 0
            tmp = mem64[state + kyogre.ST_PMAP_OLD]
            mem64[stack + frame.sp_old_arr] = tmp
            tmp = mem64[state + kyogre.ST_PMAP_NEW]
            mem64[stack + frame.sp_new_arr] = tmp
            mem64[stack + frame.sp_res] = path
            done_f = 0

            while cnt ~= 0 do
                cnt -= 1
                tmp = mem64[stack + frame.sp_old_arr]
                old_p = mem64[tmp + cnt * 8]
                tmp = mem64[stack + frame.sp_new_arr]
                new_p = mem64[tmp + cnt * 8]
                idx = 0
                c1:32 = mem8[old_p + idx]
                tmp = 1
                while c1:32 ~= 0 do
                    c2:32 = mem8[path + idx]
                    if c1:32 ~= c2:32 then
                        tmp = 0
                        c1 = 0
                    else
                        idx += 1
                        c1:32 = mem8[old_p + idx]
                    end
                end
                if tmp ~= 0 then
                    // Prefix matched of length idx (> 0). Check if old ends with '/'
                    c1 = idx
                    c1 -= 1
                    c1:32 = mem8[old_p + c1]
                    if c1:32 == '/' then
                        // Literal trailing-slash prefix
                        tail = path
                        tail += idx
                        a0 = new_p
                        invoke sys.strlen
                        mem64[stack + frame.sp_nlen] = r0
                        if r0 == 0 then
                            c2:32 = mem8[tail]
                            if c2:32 == 0 then
                                addr.near @tmp, _mp_dot
                                mem64[stack + frame.sp_res] = tmp
                            else
                                mem64[stack + frame.sp_res] = tail
                            end
                            done_f = 1
                            cnt = 0
                        else
                            done_f = 2
                            cnt = 0
                        end
                    else
                        // Non-slash old: require path[idx] == '/' or '\0'
                        c2:32 = mem8[path + idx]
                        if c2:32 == 0 then
                            c1:32 = mem8[new_p]
                            if c1:32 == 0 then
                                addr.near @tmp, _mp_dot
                                mem64[stack + frame.sp_res] = tmp
                            else
                                mem64[stack + frame.sp_res] = new_p
                            end
                            done_f = 1
                            cnt = 0
                        else
                            if c2:32 == '/' then
                                tail = path
                                tail += idx
                                a0 = new_p
                                invoke sys.strlen
                                mem64[stack + frame.sp_nlen] = r0
                                if r0 == 0 then
                                    tail += 1
                                    c1:32 = mem8[tail]
                                    if c1:32 == 0 then
                                        addr.near @tmp, _mp_dot
                                        mem64[stack + frame.sp_res] = tmp
                                    else
                                        mem64[stack + frame.sp_res] = tail
                                    end
                                    done_f = 1
                                    cnt = 0
                                else
                                    c1 = r0
                                    c1 -= 1
                                    c1:32 = mem8[new_p + c1]
                                    if c1:32 == '/' then
                                        tail += 1
                                    end
                                    done_f = 2
                                    cnt = 0
                                end
                            end
                        end
                    end
                end
            end

            if done_f == 2 then
                // Concatenate new_p (sp_nlen) + tail
                a0 = tail
                invoke sys.strlen
                mem64[stack + frame.sp_tlen] = r0
                tmp = mem64[stack + frame.sp_nlen]
                tmp += r0
                tmp += 1
                a0 = tmp
                invoke sys.alloc
                buf = r0
                tmp = mem64[stack + frame.sp_nlen]
                idx = 0
                while idx <s tmp do
                    c1:32 = mem8[new_p + idx]
                    mem8[buf + idx] = c1:32
                    idx += 1
                end
                c2 = mem64[stack + frame.sp_tlen]
                j = 0
                while j <s c2 do
                    c1:32 = mem8[tail + j]
                    idx = tmp
                    idx += j
                    mem8[buf + idx] = c1:32
                    j += 1
                end
                idx = tmp
                idx += c2
                c1 = 0
                mem8[buf + idx] = c1:32
                mem64[stack + frame.sp_res] = buf
            end

            res = mem64[stack + frame.sp_res]
        end
        ret
    end
_mp_dot: byte ".", 0

// ============================================================================
// String Interning, File Resolution & Source Column Extraction
// ============================================================================

align 4
// sbuf_ht_grow(sbuf*)
sbuf_ht_grow:
    do
        let sbuf_in @ abi.arg0
        let sbuf @ abi.s0, old_ht @ abi.s1, old_cap @ abi.s2, new_ht @ abi.s3, new_mask @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let sptr @ abi.arg1, idx @ abi.arg2, off @ abi.arg3
        let hash @ abi.arg4, prime @ abi.arg5, cur @ abi.t0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sbuf = sbuf_in
            old_ht = mem64[sbuf + SBUF_HT_PTR]
            old_cap = mem64[sbuf + SBUF_HT_CAP]
            new_mask = old_cap
            new_mask += old_cap
            a0 = new_mask
            a0 <<= 2
            invoke sys.alloc
            new_ht = r0
            mem64[sbuf + SBUF_HT_PTR] = new_ht
            mem64[sbuf + SBUF_HT_CAP] = new_mask
            new_mask -= 1

            sptr = mem64[sbuf + DB_PTR]
            idx = 0
            while idx <u old_cap do
                off:32 = mem32[old_ht + idx * 4]
                if off ~= 0 then
                    movi @hash, 0x811c9dc5
                    movi @prime, 0x01000193
                    cur = sptr
                    cur += off
                    a0:32 = mem8[cur]
                    while a0:32 ~= 0 do
                        hash:32 ~= a0:32
                        hash:32 *= prime:32
                        cur += 1
                        a0:32 = mem8[cur]
                    end
                    hash &= new_mask
                .shg_probe:
                    a0:32 = mem32[new_ht + hash * 4]
                    if a0 ~= 0 then
                        hash += 1
                        hash &= new_mask
                        goto .shg_probe
                    end
                    mem32[new_ht + hash * 4] = off:32
                end
                idx += 1
            end
        end
        ret
    end

align 4
// str_intern_ht(sbuf_with_ht*, cstr) -> u32_off (O(1) FNV-1a open-addressed hash table)
str_intern_ht:
    do
        let sbuf_in @ abi.arg0, cstr_in @ abi.arg1, res @ abi.ret0
        let sbuf @ abi.s0, str_p @ abi.s1, slen @ abi.s2, slot @ abi.s3, new_off @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let ht @ abi.arg3, mask @ abi.arg4, sptr @ abi.arg5, tmp @ abi.t0

        if cstr_in == 0 then
            res = 0
            ret
        end
        tmp:32 = mem8[cstr_in]
        if tmp:32 == 0 then
            res = 0
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sbuf = sbuf_in
            str_p = cstr_in

            // Compute FNV-1a 32-bit hash and length in one pass
            movi @slot, 0x811c9dc5
            movi @mask, 0x01000193
            a0 = str_p
            tmp:32 = mem8[a0]
            while tmp:32 ~= 0 do
                slot:32 ~= tmp:32
                slot:32 *= mask:32
                a0 += 1
                tmp:32 = mem8[a0]
            end
            slen = a0
            slen -= str_p

            ht = mem64[sbuf + SBUF_HT_PTR]
            mask = mem64[sbuf + SBUF_HT_CAP]
            mask -= 1
            sptr = mem64[sbuf + DB_PTR]
            slot &= mask

        .si_probe:
            new_off:32 = mem32[ht + slot * 4]
            if new_off == 0 then
                goto .si_insert
            end
            a0 = sptr
            a0 += new_off
            a1 = str_p
        .si_cmp:
            a2:32 = mem8[a0]
            tmp:32 = mem8[a1]
            if a2:32 ~= tmp:32 then
                slot += 1
                slot &= mask
                goto .si_probe
            end
            if a2:32 == 0 then
                res = new_off
                goto .si_done
            end
            a0 += 1
            a1 += 1
            goto .si_cmp

        .si_insert:
            new_off = mem64[sbuf + DB_LEN]
            a0 = sbuf
            a1 = str_p
            a2 = slen
            a2 += 1
            invoke db_bytes
            ht = mem64[sbuf + SBUF_HT_PTR]
            mem32[ht + slot * 4] = new_off:32
            a0 = mem64[sbuf + SBUF_HT_CNT]
            a0 += 1
            mem64[sbuf + SBUF_HT_CNT] = a0
            a1 = a0
            a1 += a0
            a2 = mem64[sbuf + SBUF_HT_CAP]
            if a1 >=u a2 then
                a0 = sbuf
                invoke sbuf_ht_grow
            end
            res = new_off

        .si_done:
        end
        ret
    end

align 4
// str_intern(sbuf*, cstr) -> u32_off (plain 24-byte DynBuf-compatible fallback)
str_intern:
    do
        let sbuf_in @ abi.arg0, cstr_in @ abi.arg1, res @ abi.ret0
        let sbuf @ abi.s0, str_p @ abi.s1, sptr @ abi.s2, slen @ abi.s3, pos @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let bv @ abi.arg3, found @ abi.t0

        if cstr_in == 0 then
            res = 0
            ret
        end
        bv:32 = mem8[cstr_in]
        if bv:32 == 0 then
            res = 0
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            sbuf = sbuf_in
            str_p = cstr_in
            sptr = mem64[sbuf + DB_PTR]
            slen = mem64[sbuf + DB_LEN]
            pos = 1
            found = 0
            while pos <s slen do
                a0 = sptr
                a0 += pos
                a1 = str_p
                invoke sys.streq
                if r0 ~= 0 then
                    found = 1
                    slen = pos
                else
                    repeat
                        bv:32 = mem8[sptr + pos]
                        pos += 1
                    until bv:32 == 0
                end
            end
            if found ~= 0 then
                res = pos
            else
                a0 = str_p
                invoke sys.strlen
                sptr = r0
                slen = mem64[sbuf + DB_LEN]
                a0 = sbuf
                a1 = str_p
                a2 = sptr
                a2 += 1
                invoke db_bytes
                res = slen
            end
        end
        ret
    end

// resolve_file_id(file_ptr) -> file_id or DFG_NONE
resolve_file_id:
    do
        let fp_in @ abi.arg0, res @ abi.ret0
        let f_ptr @ abi.s0, mlen @ abi.s1, idx @ abi.s2, found @ abi.s3
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, mp @ abi.arg2

        if fp_in == 0 then
            movi @res, DFG_NONE
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            f_ptr = fp_in
            mlen = mem64[state + kyogre.ST_MOD_LEN]
            idx = 0
            found = 0
            while idx <s mlen do
                a0 = idx
                invoke core.mod_ptr
                mp = mem64[r0 + kyogre.MOD_PATH]
                if mp == f_ptr then
                    found = 1
                    mlen = idx
                else
                    idx += 1
                end
            end
            if found == 0 then
                mlen = mem64[state + kyogre.ST_MOD_LEN]
                idx = 0
                while idx <s mlen do
                    a0 = idx
                    invoke core.mod_ptr
                    a0 = mem64[r0 + kyogre.MOD_PATH]
                    a1 = f_ptr
                    invoke sys.streq
                    if r0 ~= 0 then
                        found = 1
                        mlen = idx
                    else
                        idx += 1
                    end
                end
            end
            if found ~= 0 then
                res = idx
            else
                movi @res, DFG_NONE
            end
        end
        ret
    end

// find_line_cols(file_id, line, skip_label) -> (col: u16, end_col: u16)
find_line_cols:
    do
        let fid_in @ abi.arg0, line_in @ abi.arg1, skip_in @ abi.arg2
        let res0 @ abi.ret0, res1 @ abi.ret1
        let line_s @ abi.s0, skip_s @ abi.s1, fid_s @ abi.s2, lptr @ abi.s3, lstart @ abi.s4
        let a0 @ abi.arg0, r0 @ abi.ret0
        let cur @ abi.arg1, inq @ abi.arg2, eff @ abi.arg3, chr @ abi.arg4
        let tmp @ abi.arg5, c2 @ abi.t0, ok @ abi.t1

        assert_distinct res0, res1

        tmp = mem64[state + kyogre.ST_MOD_LEN]
        if fid_in >=u tmp then
            res0 = 0
            res1 = 0
            ret
        end
        if line_in == 0 then
            res0 = 0
            res1 = 0
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            fid_s = fid_in
            line_s = line_in
            skip_s = skip_in
            lptr = 0
            lstart = 0
            cur = 0
            eff = 0

            // Check monotonic line cache [defogger_flc] = {fid, line, ptr}
            tmp = mem64[state + kyogre.ST_DFG_FLC]
            if tmp == 0 then
                a0 = 24
                invoke sys.alloc
                tmp = r0
                c2 = -1
                mem64[tmp] = c2
                c2 = 0
                mem64[tmp + 8] = c2
                mem64[tmp + 16] = c2
                mem64[state + kyogre.ST_DFG_FLC] = tmp
            end
            cur = 1
            ok = 0
            c2 = mem64[tmp]
            if c2 == fid_s then
                cur = mem64[tmp + 8]
                if line_s >=u cur then
                    lptr = mem64[tmp + 16]
                    if lptr ~= 0 then
                        ok = 1
                    end
                end
            end
            if ok == 0 then
                a0 = fid_s
                invoke core.mod_ptr
                lptr = mem64[r0 + kyogre.MOD_SRC]
                cur = 1
                if lptr ~= 0 then
                    ok = 1
                end
            end
            eff = 0
            if ok ~= 0 then
                while cur ~= line_s do
                    chr:32 = mem8[lptr]
                    lptr += 1
                    if chr:32 == 0 then
                        ok = 0
                        cur = line_s
                    else
                        if chr:32 == 10 then
                            cur += 1
                        end
                    end
                end
            end
            if ok ~= 0 then
                tmp = mem64[state + kyogre.ST_DFG_FLC]
                mem64[tmp] = fid_s
                mem64[tmp + 8] = cur
                mem64[tmp + 16] = lptr

                // Find effective end before \n, \0, or // (outside quotes)
                eff = 0
                inq = 0
                c2 = 1
                while c2 ~= 0 do
                    chr:32 = mem8[lptr + eff]
                    if chr:32 == 0 then
                        c2 = 0
                    else
                        if chr:32 == 10 then
                            c2 = 0
                        else
                            if inq ~= 0 then
                                if chr:32 == '\\' then
                                    eff += 1
                                    chr:32 = mem8[lptr + eff]
                                    if chr:32 == 0 then
                                        c2 = 0
                                    else
                                        eff += 1
                                    end
                                else
                                    if chr:32 == inq:32 then
                                        inq = 0
                                    end
                                    eff += 1
                                end
                            else
                                if chr:32 == '"' then
                                    inq = chr
                                    eff += 1
                                else
                                    if chr:32 == '\'' then
                                        inq = chr
                                        eff += 1
                                    else
                                        if chr:32 == '/' then
                                            tmp = eff
                                            tmp += 1
                                            tmp:32 = mem8[lptr + tmp]
                                            if tmp:32 == '/' then
                                                c2 = 0
                                            else
                                                eff += 1
                                            end
                                        else
                                            eff += 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                // Trim leading spaces/tabs -> lstart (0-based)
                lstart = 0
                c2 = 1
                while c2 ~= 0 do
                    if lstart >=s eff then
                        ok = 0
                        c2 = 0
                    else
                        chr:32 = mem8[lptr + lstart]
                        if chr:32 == ' ' then
                            lstart += 1
                        else
                            if chr:32 == 9 then
                                lstart += 1
                            else
                                c2 = 0
                            end
                        end
                    end
                end
            end

            if ok ~= 0 then
                // If skip_label != 0, check if line begins with <ident>: followed by more tokens
                if skip_s ~= 0 then
                    tmp = lstart
                    c2 = 1
                    while c2 ~= 0 do
                        if tmp >=s eff then
                            c2 = 0
                        else
                            chr:32 = mem8[lptr + tmp]
                            if chr:32 == ':' then
                                tmp += 1
                                // Skip whitespace after ':'
                                while tmp <s eff do
                                    chr:32 = mem8[lptr + tmp]
                                    if chr:32 == ' ' then
                                        tmp += 1
                                    else
                                        if chr:32 == 9 then
                                            tmp += 1
                                        else
                                            lstart = tmp
                                            tmp = eff
                                        end
                                    end
                                end
                                c2 = 0
                            else
                                if chr:32 == ' ' then
                                    c2 = 0
                                else
                                    if chr:32 == 9 then
                                        c2 = 0
                                    else
                                        tmp += 1
                                    end
                                end
                            end
                        end
                    end
                end

                // Trim trailing spaces/tabs/cr -> eff = end_excl
                c2 = 1
                while c2 ~= 0 do
                    if eff <=s lstart then
                        ok = 0
                        c2 = 0
                    else
                        tmp = eff
                        tmp -= 1
                        chr:32 = mem8[lptr + tmp]
                        if chr:32 == ' ' then
                            eff = tmp
                        else
                            if chr:32 == 9 then
                                eff = tmp
                            else
                                if chr:32 == 13 then
                                    eff = tmp
                                else
                                    c2 = 0
                                end
                            end
                        end
                    end
                end
            end

            if ok ~= 0 then
                lstart += 1
                tmp = 65535
                if lstart >u tmp then
                    lstart = tmp
                end
                if eff >u tmp then
                    eff = tmp
                end
                res0 = lstart
                res1 = eff
            else
                res0 = 0
                res1 = 0
            end
        end
        ret
    end

// ============================================================================
// Helper: emit one 56-byte Range entry into db
// emit_range_row(db*, sbuf*, RecRange*, sec_id, sym_map*)
// ============================================================================

align 4
emit_range_row:
    do
        let rdb_in @ abi.arg0, sbuf_in @ abi.arg1, rec_in @ abi.arg2
        let sec_in @ abi.arg3, smap_in @ abi.arg4
        let rdb @ abi.s0, rec @ abi.s1, sec_id @ abi.s2, smap @ abi.s3, stmt @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let num @ abi.ret0, rem @ abi.ret1
        let sh_idx @ abi.arg3, rs_p @ abi.arg4, sh_len @ abi.arg5
        let div56 @ abi.t0, sh_arr @ abi.t1

        assert_distinct num, rem
        assert_distinct num, div56
        assert_distinct rem, div56

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_fid: u64, sp_line: u64, sp_col: u64, sp_ecol: u64), align 16
            rdb = rdb_in
            rec = rec_in
            sec_id = sec_in
            smap = smap_in
            stmt = mem64[rec + RR_STMT]

            // If this is a shader STMT_DATA range, record its Defogger range index in matching RecShader
            if stmt ~= 0 then
                sh_len = mem64[state + kyogre.ST_DFG_SHLEN]
                if sh_len ~= 0 then
                    div56 = mem64[stmt + kyogre.SN_KIND]
                    if div56 == kyogre.STMT_DATA then
                        rs_p = mem64[stmt + kyogre.SN_ARG2]
                        sh_arr = mem64[state + kyogre.ST_DFG_SHADERS]
                        sh_idx = 0
                        while sh_idx <s sh_len do
                            num = sh_idx
                            num <<= 7
                            num += sh_arr
                            div56 = mem64[num + RS_DATA_ITEM]
                            if div56 == rs_p then
                                rs_p = num
                                num = mem64[rdb + DB_LEN]
                                div56 = DFG_RANGE_SZ
                                if_arch aarch64
                                    udiv @num, @num, @div56
                                elseif_arch x86
                                    xor edx, edx
                                    div @div56
                                end
                                mem64[rs_p + RS_HOST_RNG] = num
                                sh_idx = sh_len
                            else
                                sh_idx += 1
                            end
                        end
                    end
                end
            end

            // 0x00 addr, 0x08 file_off, 0x10 size, 0x14 section_id
            a0 = rdb
            a1 = mem64[rec + RR_ADDR]
            invoke db_u64
            a0 = rdb
            a1 = mem64[rec + RR_FOFF]
            invoke db_u64
            a0 = rdb
            a1 = mem64[rec + RR_SIZE_B]
            invoke db_u32
            a0 = rdb
            a1 = sec_id
            invoke db_u32

            if stmt ~= 0 then
                // Resolve file_id, line, col, end_col
                a0 = mem64[stmt + kyogre.SN_FILE]
                invoke resolve_file_id
                mem64[stack + frame.sp_fid] = r0
                a1 = mem64[stmt + kyogre.SN_LINE]
                mem64[stack + frame.sp_line] = a1
                a0 := r0
                a2 = 1
                invoke find_line_cols
                mem64[stack + frame.sp_col] = r0
                mem64[stack + frame.sp_ecol] = r1

                // 0x18 file_id, 0x1C line, 0x20 col, 0x22 end_col
                a0 = rdb
                a1 = mem64[stack + frame.sp_fid]
                invoke db_u32
                a0 = rdb
                a1 = mem64[stack + frame.sp_line]
                invoke db_u32
                a0 = rdb
                a1 = mem64[stack + frame.sp_col]
                invoke db_u16
                a0 = rdb
                a1 = mem64[stack + frame.sp_ecol]
                invoke db_u16

                // 0x24 mod_id, 0x28 region_id
                a0 = rdb
                a1 = mem64[stmt + kyogre.SN_MOD]
                invoke db_u32
                a1 = mem64[rec + RR_REG]
                if a1 <s 0 then
                    a1 = mem64[stmt + kyogre.SN_SRC_REG]
                    if a1 <s 0 then
                        movi @a1, DFG_NONE
                    end
                end
                a0 = rdb
                invoke db_u32

                // 0x2C expansion_id
                a0 = rdb
                a1 = mem64[stmt + kyogre.SN_EXP_ID]
                invoke db_u32

                // 0x30 scope_sym_id
                sh_idx = mem64[stmt + kyogre.SN_SCOPE]
                movi @a1, DFG_NONE
                if sh_idx >=s 0 then
                    sh_len = mem64[state + kyogre.ST_SYM_LEN]
                    if sh_idx <s sh_len then
                        a1:32 = mem32[smap + sh_idx * 4]
                    end
                end
                a0 = rdb
                invoke db_u32

                // 0x34 stmt_kind
                sh_idx = mem64[stmt + kyogre.SN_KIND]
                a1 = RK_DATA
                if sh_idx == kyogre.STMT_INSN then
                    a1 = RK_INSN
                else
                    if sh_idx == kyogre.STMT_FILL then
                        a1 = RK_FILL
                    else
                        if sh_idx == kyogre.STMT_ALIGN then
                            a1 = RK_ALIGN_PAD
                        else
                            if sh_idx == kyogre.STMT_PADTO then
                                a1 = RK_PADTO_PAD
                            end
                        end
                    end
                end
                a0 = rdb
                invoke db_u8

                // 0x35 isa_bits
                sh_idx = mem64[stmt + kyogre.SN_KIND]
                a1 = 0
                if sh_idx == kyogre.STMT_INSN then
                    a1 = mem64[stmt + kyogre.SN_BITS]
                end
                a0 = rdb
                invoke db_u8

                // 0x36 flags: bit 0 = SUGAR, bit 1 = MECH_CALL
                a1 = 0
                sh_idx = mem64[stmt + kyogre.SN_SUGAR]
                if sh_idx ~= 0 then
                    a1 |= 1
                end
                sh_idx = mem64[stmt + kyogre.SN_MECH_CALL]
                if sh_idx ~= 0 then
                    a1 |= 2
                end
                a0 = rdb
                invoke db_u16
            else
                // Synthetic ELF_META range
                a0 = rdb
                movi @a1, DFG_NONE
                invoke db_u32
                a0 = rdb
                a1 = 0
                invoke db_u32
                a0 = rdb
                a1 = 0
                invoke db_u32
                a0 = rdb
                movi @a1, DFG_NONE
                invoke db_u32
                a0 = rdb
                movi @a1, DFG_NONE
                invoke db_u32
                a0 = rdb
                a1 = 0
                invoke db_u32
                a0 = rdb
                movi @a1, DFG_NONE
                invoke db_u32
                a0 = rdb
                a1 = RK_ELF_META
                invoke db_u8
                a0 = rdb
                a1 = 0
                invoke db_u8
                a0 = rdb
                a1 = 0
                invoke db_u16
            end
        end
        ret
    end

// ============================================================================
// GPU Shader Provenance Recording & Table Serialization
// ============================================================================

// record_shader_emit(ShaderEmitArgs*)
align 4
record_shader_emit:
    do
        let args_in @ abi.arg0
        let args_s @ abi.s0, sh_arr @ abi.s1
        let a0 @ abi.arg0, r0 @ abi.ret0
        let slen @ abi.arg1, scap @ abi.arg2, oldp @ abi.arg3
        let qcnt @ abi.arg4, idx @ abi.arg5, dst @ abi.t0, tmp @ abi.t1

        tmp = mem64[state + kyogre.ST_DEFOGGER_PATH]
        if tmp == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, align 16
            args_s = args_in
            sh_arr = mem64[state + kyogre.ST_DFG_SHADERS]
            if sh_arr == 0 then
                a0 = 32 * RS_SIZE
                invoke sys.alloc
                mem64[state + kyogre.ST_DFG_SHADERS] = r0
                tmp = 0
                mem64[state + kyogre.ST_DFG_SHLEN] = tmp
                tmp = 32
                mem64[state + kyogre.ST_DFG_SHCAP] = tmp
                sh_arr = r0
            else
                slen = mem64[state + kyogre.ST_DFG_SHLEN]
                scap = mem64[state + kyogre.ST_DFG_SHCAP]
                if slen >=s scap then
                    scap <<= 1
                    mem64[state + kyogre.ST_DFG_SHCAP] = scap
                    a0 = scap
                    a0 <<= 7
                    invoke sys.alloc
                    oldp = mem64[state + kyogre.ST_DFG_SHADERS]
                    slen = mem64[state + kyogre.ST_DFG_SHLEN]
                    qcnt = slen
                    qcnt <<= 4
                    idx = 0
                    while idx <s qcnt do
                        tmp = mem64[oldp + idx * 8]
                        mem64[r0 + idx * 8] = tmp
                        idx += 1
                    end
                    mem64[state + kyogre.ST_DFG_SHADERS] = r0
                    sh_arr = r0
                end
            end

            slen = mem64[state + kyogre.ST_DFG_SHLEN]
            dst = slen
            dst <<= 7
            dst += sh_arr
            slen += 1
            mem64[state + kyogre.ST_DFG_SHLEN] = slen

            tmp = mem64[args_s + SEA_DATA_ITEM]
            mem64[dst + RS_DATA_ITEM] = tmp
            tmp = mem64[args_s + SEA_DECL]
            mem64[dst + RS_DECL] = tmp
            tmp = mem64[args_s + SEA_TARGET]
            mem64[dst + RS_TARGET] = tmp
            tmp = mem64[args_s + SEA_PROV]
            mem64[dst + RS_PROV] = tmp
            tmp = mem64[args_s + SEA_EMIT_FILE]
            mem64[dst + RS_EMIT_FILE] = tmp
            tmp = mem64[args_s + SEA_EMIT_LINE]
            mem64[dst + RS_EMIT_LINE] = tmp
            tmp = mem64[args_s + SEA_EMIT_EXP]
            mem64[dst + RS_EMIT_EXP] = tmp

            oldp = mem64[args_s + SEA_META]
            tmp = mem64[oldp + shdr.SMETA_SIZE]
            mem64[dst + RS_CODE_SIZE] = tmp
            tmp = mem64[oldp + shdr.SMETA_OP_COUNT]
            mem64[dst + RS_OP_COUNT] = tmp
            tmp = mem64[oldp + shdr.SMETA_FULLREGS]
            mem64[dst + RS_FULLREGS] = tmp
            tmp = mem64[oldp + shdr.SMETA_CONSTVEC4S]
            mem64[dst + RS_CONSTVEC4] = tmp
            tmp = mem64[oldp + shdr.SMETA_LOCAL_X]
            mem64[dst + RS_LOCAL_X] = tmp
            tmp = mem64[oldp + shdr.SMETA_LOCAL_Y]
            mem64[dst + RS_LOCAL_Y] = tmp
            tmp = mem64[oldp + shdr.SMETA_LOCAL_Z]
            mem64[dst + RS_LOCAL_Z] = tmp
            tmp = mem64[oldp + shdr.SMETA_BSTACK]
            mem64[dst + RS_BSTACK] = tmp
            movi @tmp, DFG_NONE
            mem64[dst + RS_HOST_RNG] = tmp
        end
        ret
    end

// build_gpu_tables(sbuf*, shbuf*, shrbuf*, shrgbuf*, out_counts*)
//   writes out_counts[BGT_SH_CNT / BGT_SHR_CNT / BGT_SHRG_CNT]
align 4
build_gpu_tables:
    do
        let sbuf_in @ abi.arg0, shbuf_in @ abi.arg1, shrbuf_in @ abi.arg2
        let shrgbuf_in @ abi.arg3, out_in @ abi.arg4
        let rs @ abi.s0, sd @ abi.s1, prov @ abi.s2, rec @ abi.s3, db @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.arg3, t1 @ abi.arg4, t2 @ abi.arg5
        let t3 @ abi.t0, t4 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_sbuf: u64, sp_shbuf: u64, sp_shrbuf: u64, sp_shrgbuf: u64, sp_out: u64, sp_sh_cnt: u64, sp_shr_cnt: u64, sp_shrg_cnt: u64, sp_decl_fid: u64, sp_rng_start: u64, sp_reg_start: u64, sp_i: u64, sp_src_ptr: u64, sp_src_line: u64, sp_cache_line: u64, sp_cache_col: u64, sp_cache_ecol: u64, sp_rec_arr: u64, sp_rec_cnt: u64, sp_j: u64, sp_ir_op: u64, sp_fid: u64, sp_line: u64, sp_col: u64, sp_ecol: u64, sp_alias: u64, sp_name_str: u64, sp_efid: u64), align 16
            mem64[stack + frame.sp_sbuf] = sbuf_in
            mem64[stack + frame.sp_shbuf] = shbuf_in
            mem64[stack + frame.sp_shrbuf] = shrbuf_in
            mem64[stack + frame.sp_shrgbuf] = shrgbuf_in
            mem64[stack + frame.sp_out] = out_in
            t0 = 0
            mem64[stack + frame.sp_sh_cnt] = t0
            mem64[stack + frame.sp_shr_cnt] = t0
            mem64[stack + frame.sp_shrg_cnt] = t0
            mem64[stack + frame.sp_i] = t0

            t0 = mem64[stack + frame.sp_i]
            t1 = mem64[state + kyogre.ST_DFG_SHLEN]
            while t0 <s t1 do
                t2 = mem64[state + kyogre.ST_DFG_SHADERS]
                rs = t0
                rs <<= 7
                rs += t2
                t3 = mem64[rs + RS_HOST_RNG]
                movi @t4, DFG_NONE
                if t3 ~= t4 then
                    sd = mem64[rs + RS_DECL]
                    prov = mem64[rs + RS_PROV]

                    // Resolve decl_file_id and init O(file_size) line cursor for this shader
                    a0 = mem64[sd + shdr.SD_FILE]
                    invoke resolve_file_id
                    mem64[stack + frame.sp_decl_fid] = r0
                    t0 = 0
                    mem64[stack + frame.sp_src_ptr] = t0
                    mem64[stack + frame.sp_cache_line] = t0
                    mem64[stack + frame.sp_cache_col] = t0
                    mem64[stack + frame.sp_cache_ecol] = t0
                    t0 = 1
                    mem64[stack + frame.sp_src_line] = t0
                    t1 = mem64[state + kyogre.ST_MOD_LEN]
                    if r0 <u t1 then
                        a0 := r0
                        invoke core.mod_ptr
                        t0 = mem64[r0 + kyogre.MOD_SRC]
                        mem64[stack + frame.sp_src_ptr] = t0
                    end

                    t0 = mem64[stack + frame.sp_shr_cnt]
                    mem64[stack + frame.sp_rng_start] = t0
                    t0 = mem64[stack + frame.sp_shrg_cnt]
                    mem64[stack + frame.sp_reg_start] = t0

                    // ---- Emit SHADER_RANGES for this shader ----
                    if prov ~= 0 then
                        t0 = mem64[prov + shir.ShaderProvSink.recs]
                        if t0 ~= 0 then
                            mem64[stack + frame.sp_rec_arr] = t0
                            t1 = mem64[prov + shir.ShaderProvSink.rec_cnt]
                            mem64[stack + frame.sp_rec_cnt] = t1
                            t2 = 0
                            mem64[stack + frame.sp_j] = t2
                            db = mem64[stack + frame.sp_shrbuf]
                            while t2 <s t1 do
                                t0 = mem64[stack + frame.sp_rec_arr]
                                rec = t2
                                rec <<= 4
                                rec += t0
                                t3:32 = mem32[rec + shir.ShaderProvRec.ir_op_idx]
                                mem64[stack + frame.sp_ir_op] = t3
                                movi @t4, DFG_NONE
                                a0 = 0
                                if t3:32 ~= t4:32 then
                                    t4 = mem64[sd + shdr.SD_OP_LEN]
                                    if t3 <u t4 then
                                        a0 = 1
                                    end
                                end
                                if a0 ~= 0 then
                                    // Valid IR op -> resolve (file_id, line, col, end_col, exp_id)
                                    t0 = mem64[stack + frame.sp_decl_fid]
                                    mem64[stack + frame.sp_fid] = t0
                                    t1 = mem64[sd + shdr.SD_OP_LINES]
                                    t2:32 = mem32[t1 + t3 * 4]
                                    mem64[stack + frame.sp_line] = t2
                                    t4 = mem64[stack + frame.sp_cache_line]
                                    if t2 == t4 then
                                        t0 = mem64[stack + frame.sp_cache_col]
                                        mem64[stack + frame.sp_col] = t0
                                        t0 = mem64[stack + frame.sp_cache_ecol]
                                        mem64[stack + frame.sp_ecol] = t0
                                    else
                                        t0 = mem64[stack + frame.sp_src_ptr]
                                        t1 = mem64[stack + frame.sp_src_line]
                                        t3 = 0
                                        if t0 ~= 0 then
                                            if t2 >=u t1 then
                                                t3 = 1
                                            end
                                        end
                                        if t3 ~= 0 then
                                            // Seek forward from (t0=src_ptr, t1=src_line) to t2=target_line
                                            while t1 ~= t2 do
                                                a1:32 = mem8[t0]
                                                t0 += 1
                                                if a1:32 == 0 then
                                                    t3 = 0
                                                    t1 = t2
                                                else
                                                    if a1:32 == 10 then
                                                        t1 += 1
                                                    end
                                                end
                                            end
                                            if t3 == 0 then
                                                t0 = 0
                                                mem64[stack + frame.sp_col] = t0
                                                mem64[stack + frame.sp_ecol] = t0
                                            else
                                                mem64[stack + frame.sp_src_ptr] = t0
                                                mem64[stack + frame.sp_src_line] = t1
                                                // Compute 1-based col & end_col on line at t0
                                                a1 = 0
                                                t4 = 1
                                                while t4 ~= 0 do
                                                    a2:32 = mem8[t0 + a1]
                                                    if a2:32 == 0 then
                                                        t4 = 0
                                                    else
                                                        if a2:32 == 10 then
                                                            t4 = 0
                                                        else
                                                            if a2:32 == 13 then
                                                                t4 = 0
                                                            else
                                                                if a2:32 == 47 then
                                                                    t1 = a1
                                                                    t1 += 1
                                                                    t1:32 = mem8[t0 + t1]
                                                                    if t1:32 == 47 then
                                                                        t4 = 0
                                                                    else
                                                                        a1 += 1
                                                                    end
                                                                else
                                                                    a1 += 1
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                                // Trim trailing spaces/tabs
                                                t4 = 1
                                                while t4 ~= 0 do
                                                    if a1 == 0 then
                                                        t4 = 0
                                                    else
                                                        t1 = a1
                                                        t1 -= 1
                                                        a2:32 = mem8[t0 + t1]
                                                        if a2:32 == 32 then
                                                            a1 = t1
                                                        else
                                                            if a2:32 == 9 then
                                                                a1 = t1
                                                            else
                                                                t4 = 0
                                                            end
                                                        end
                                                    end
                                                end
                                                // Skip leading spaces/tabs
                                                t1 = 0
                                                t4 = 1
                                                while t4 ~= 0 do
                                                    if t1 >=s a1 then
                                                        t4 = 0
                                                    else
                                                        a2:32 = mem8[t0 + t1]
                                                        if a2:32 == 32 then
                                                            t1 += 1
                                                        else
                                                            if a2:32 == 9 then
                                                                t1 += 1
                                                            else
                                                                t4 = 0
                                                            end
                                                        end
                                                    end
                                                end
                                                if t1 >=s a1 then
                                                    t0 = 0
                                                    mem64[stack + frame.sp_col] = t0
                                                    mem64[stack + frame.sp_ecol] = t0
                                                else
                                                    t1 += 1
                                                    mem64[stack + frame.sp_col] = t1
                                                    mem64[stack + frame.sp_ecol] = a1
                                                end
                                            end
                                        else
                                            a0 = mem64[stack + frame.sp_fid]
                                            a1 = mem64[stack + frame.sp_line]
                                            a2 = 0
                                            invoke find_line_cols
                                            mem64[stack + frame.sp_col] = r0
                                            mem64[stack + frame.sp_ecol] = r1
                                        end
                                        t0 = mem64[stack + frame.sp_line]
                                        mem64[stack + frame.sp_cache_line] = t0
                                        t0 = mem64[stack + frame.sp_col]
                                        mem64[stack + frame.sp_cache_col] = t0
                                        t0 = mem64[stack + frame.sp_ecol]
                                        mem64[stack + frame.sp_cache_ecol] = t0
                                    end

                                    a0 = db
                                    a1 = mem64[stack + frame.sp_sh_cnt]
                                    invoke db_u32
                                    a0 = db
                                    a1:32 = mem32[rec + shir.ShaderProvRec.byte_off]
                                    invoke db_u32
                                    a0 = db
                                    a1:32 = mem32[rec + shir.ShaderProvRec.byte_len]
                                    invoke db_u32
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_ir_op]
                                    invoke db_u32
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_fid]
                                    invoke db_u32
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_line]
                                    invoke db_u32
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_col]
                                    invoke db_u16
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_ecol]
                                    invoke db_u16
                                    a0 = db
                                    a1 = mem64[sd + shdr.SD_EXP_ID]
                                    invoke db_u32
                                else
                                    a0 = db
                                    a1 = mem64[stack + frame.sp_sh_cnt]
                                    invoke db_u32
                                    a0 = db
                                    a1:32 = mem32[rec + shir.ShaderProvRec.byte_off]
                                    invoke db_u32
                                    a0 = db
                                    a1:32 = mem32[rec + shir.ShaderProvRec.byte_len]
                                    invoke db_u32
                                    a0 = db
                                    movi @a1, DFG_NONE
                                    invoke db_u32
                                    a0 = db
                                    movi @a1, DFG_NONE
                                    invoke db_u32
                                    a0 = db
                                    a1 = 0
                                    invoke db_u32
                                    a0 = db
                                    a1 = 0
                                    invoke db_u16
                                    a0 = db
                                    a1 = 0
                                    invoke db_u16
                                    a0 = db
                                    a1 = 0
                                    invoke db_u32
                                end

                                a0 = db
                                a1:32 = mem32[rec + shir.ShaderProvRec.flags]
                                invoke db_u32
                                a0 = db
                                a1 = 0
                                invoke db_u32
                                a0 = db
                                a1 = 0
                                invoke db_u32
                                a0 = db
                                a1 = 0
                                invoke db_u32

                                t0 = mem64[stack + frame.sp_shr_cnt]
                                t0 += 1
                                mem64[stack + frame.sp_shr_cnt] = t0
                                t2 = mem64[stack + frame.sp_j]
                                t2 += 1
                                mem64[stack + frame.sp_j] = t2
                                t1 = mem64[stack + frame.sp_rec_cnt]
                            end
                        end
                    end

                    // ---- Emit SHADER_REGS for this shader ----
                    if prov ~= 0 then
                        t0 = mem64[prov + shir.ShaderProvSink.regs]
                        if t0 ~= 0 then
                            mem64[stack + frame.sp_rec_arr] = t0
                            t1 = mem64[prov + shir.ShaderProvSink.reg_cnt]
                            mem64[stack + frame.sp_rec_cnt] = t1
                            t2 = 0
                            mem64[stack + frame.sp_j] = t2
                            db = mem64[stack + frame.sp_shrgbuf]
                            while t2 <s t1 do
                                t0 = mem64[stack + frame.sp_rec_arr]
                                rec = t2
                                rec <<= 4
                                rec += t0

                                // Find optional alias_str for vreg in ShaderDecl.SD_ALIASES
                                t0 = 0
                                mem64[stack + frame.sp_alias] = t0
                                t3:32 = mem16[rec + shir.ShaderRegRec.vreg]
                                t4 = shir.SHREG_VREG_NONE
                                if t3:32 ~= t4:32 then
                                    t0 = mem64[sd + shdr.SD_ALIASES]
                                    t1 = mem64[sd + shdr.SD_ALIAS_LEN]
                                    t2 = 0
                                    while t2 <s t1 do
                                        a1 = shdr.SA_SIZE
                                        a1 *= t2
                                        a1 += t0
                                        a2 = mem64[a1 + shdr.SA_KIND]
                                        if a2 == 0 then
                                            a2 = mem64[a1 + shdr.SA_INDEX]
                                            if a2 == t3 then
                                                a0 = mem64[stack + frame.sp_sbuf]
                                                a1 = mem64[a1 + shdr.SA_NAME]
                                                invoke str_intern
                                                mem64[stack + frame.sp_alias] = r0
                                                t3:32 = mem16[rec + shir.ShaderRegRec.vreg]
                                                t0 = mem64[sd + shdr.SD_ALIASES]
                                                t1 = mem64[sd + shdr.SD_ALIAS_LEN]
                                                t2 = t1
                                            else
                                                t2 += 1
                                            end
                                        else
                                            t2 += 1
                                        end
                                    end
                                end

                                a0 = db
                                a1 = mem64[stack + frame.sp_sh_cnt]
                                invoke db_u32
                                a0 = db
                                a1:32 = mem32[rec + shir.ShaderRegRec.start_off]
                                invoke db_u32
                                a0 = db
                                a1:32 = mem32[rec + shir.ShaderRegRec.end_off]
                                invoke db_u32
                                a0 = db
                                a1:32 = mem16[rec + shir.ShaderRegRec.vreg]
                                invoke db_u16
                                a0 = db
                                a1:32 = mem8[rec + shir.ShaderRegRec.hw_class]
                                invoke db_u8
                                a0 = db
                                a1:32 = mem8[rec + shir.ShaderRegRec.flags]
                                invoke db_u8
                                a0 = db
                                a1:32 = mem32[rec + shir.ShaderRegRec.hw_reg]
                                invoke db_u32
                                a0 = db
                                a1 = mem64[stack + frame.sp_alias]
                                invoke db_u32
                                a0 = db
                                movi @a1, DFG_NONE
                                invoke db_u32
                                a0 = db
                                movi @a1, DFG_NONE
                                invoke db_u32

                                t0 = mem64[stack + frame.sp_shrg_cnt]
                                t0 += 1
                                mem64[stack + frame.sp_shrg_cnt] = t0
                                t2 = mem64[stack + frame.sp_j]
                                t2 += 1
                                mem64[stack + frame.sp_j] = t2
                                t1 = mem64[stack + frame.sp_rec_cnt]
                            end
                        end
                    end

                    // ---- Emit SHADERS row (80 bytes) ----
                    a0 = mem64[sd + shdr.SD_MOD]
                    invoke core.mod_ptr
                    a0 = mem64[r0 + kyogre.MOD_NAME]
                    a1 = mem64[sd + shdr.SD_NAME]
                    invoke sys.str_join_dot
                    a1 = r0
                    a0 = mem64[stack + frame.sp_sbuf]
                    invoke str_intern
                    mem64[stack + frame.sp_name_str] = r0

                    a0 = mem64[rs + RS_EMIT_FILE]
                    invoke resolve_file_id
                    mem64[stack + frame.sp_efid] = r0

                    db = mem64[stack + frame.sp_shbuf]
                    a0 = db
                    a1 = mem64[stack + frame.sp_sh_cnt]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_name_str]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[sd + shdr.SD_MOD]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_efid]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_EMIT_LINE]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_EMIT_EXP]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_HOST_RNG]
                    invoke db_u32
                    a0 = db
                    a1:32 = mem32[sd + shdr.SD_STAGE]
                    invoke db_u8
                    a0 = db
                    a1 = mem64[rs + RS_TARGET]
                    invoke db_u8
                    a0 = db
                    a1 = 0
                    invoke db_u16
                    a0 = db
                    a1 = mem64[rs + RS_CODE_SIZE]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_OP_COUNT]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_FULLREGS]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_CONSTVEC4]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_LOCAL_X]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_LOCAL_Y]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_LOCAL_Z]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_rng_start]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_shr_cnt]
                    t0 = mem64[stack + frame.sp_rng_start]
                    a1 -= t0
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_reg_start]
                    invoke db_u32
                    a0 = db
                    a1 = mem64[stack + frame.sp_shrg_cnt]
                    t0 = mem64[stack + frame.sp_reg_start]
                    a1 -= t0
                    invoke db_u32
                    a0 = db
                    a1 = mem64[rs + RS_BSTACK]
                    invoke db_u32

                    t0 = mem64[stack + frame.sp_sh_cnt]
                    t0 += 1
                    mem64[stack + frame.sp_sh_cnt] = t0
                end

                t0 = mem64[stack + frame.sp_i]
                t0 += 1
                mem64[stack + frame.sp_i] = t0
                t1 = mem64[state + kyogre.ST_DFG_SHLEN]
            end

            t0 = mem64[stack + frame.sp_out]
            t1 = mem64[stack + frame.sp_sh_cnt]
            mem64[t0 + BGT_SH_CNT] = t1
            t1 = mem64[stack + frame.sp_shr_cnt]
            mem64[t0 + BGT_SHR_CNT] = t1
            t1 = mem64[stack + frame.sp_shrg_cnt]
            mem64[t0 + BGT_SHRG_CNT] = t1
        end
        ret
    end

// ============================================================================
// Helper: format ".L<id>\0" into dst_ptr (replaces frames.buf_u64 in Defogger)
// fmt_priv_label(dst_ptr, id)
// ============================================================================

align 4
fmt_priv_label:
    do
        let dst_in @ abi.arg0, id_in @ abi.arg1
        let dst @ abi.s0
        let val @ abi.ret0, rem @ abi.ret1
        let buf @ abi.arg3, cnt @ abi.arg4, idx @ abi.arg5
        let ten @ abi.t0, chr @ abi.t1

        assert_distinct val, rem
        assert_distinct val, ten
        assert_distinct rem, ten

        frame save abi.s0, locals(digits: u8[24])
            dst = dst_in
            val = id_in
            chr = '.'
            mem8[dst] = chr:32
            chr = 'L'
            mem8[dst + 1] = chr:32
            dst += 2

            addr_stack @buf, frame.digits
            cnt = 0
            ten = 10
            repeat
                if_arch aarch64
                    udiv @idx, @val, @ten
                    msub @rem, @idx, @ten, @val
                    mov @val, @idx
                elseif_arch x86
                    xor edx, edx
                    div @ten
                end
                rem += '0'
                mem8[buf + cnt] = rem:32
                cnt += 1
            until val == 0

            idx = 0
            while cnt ~= 0 do
                cnt -= 1
                chr:32 = mem8[buf + cnt]
                mem8[dst + idx] = chr:32
                idx += 1
            end
            chr = 0
            mem8[dst + idx] = chr:32
        end
        ret
    end

// ============================================================================
// Main Serializer: write_defogger_file() -> err (0=ok, nonzero=error)
// Runs BEFORE --expand/--list/--map while ST_OUT_BUF holds exact emitted binary.
// ============================================================================

align 4
write_defogger_file:
    do
        let sv0 @ abi.s0, sv1 @ abi.s1, sv2 @ abi.s2, sv3 @ abi.s3, sv4 @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sbuf: u64[6], fbuf: u64[3], rgbuf: u64[3], ebuf: u64[3], rnbuf: u64[3], rsbuf: u64[3], sybuf: u64[3], ctbuf: u64[3], frbuf: u64[3], scbuf: u64[3], outbuf: u64[3], shbuf: u64[3], shrbuf: u64[3], shrgbuf: u64[3], img_hash: u8[32], file_hash: u8[32], tmp_rec: u64[6], tmp_name: u8[128], bgt_out: u64[3], sym_map: u64, sym_ct: u64, sym_cnt: u64, rng_cnt: u64, rsv_cnt: u64, sec_cnt: u64, hdr_flags: u64, sp_a: u64, sp_b: u64, sp_c: u64, sp_d: u64, sp_e: u64, sp_f: u64, sp_g: u64), align 16
            // Ensure expansion table has root sentinel
            invoke ensure_exp_init

            // Init all growable buffers
            addr_stack @a0, frame.sbuf
            a1 = 16384
            invoke db_init
            addr_stack @a0, frame.sbuf
            a1 = 0
            invoke db_u8
            a0 = SBUF_HT_INIT_CAP * 4
            invoke sys.alloc
            mem64[stack + frame.sbuf + SBUF_HT_PTR] = r0
            a0 = SBUF_HT_INIT_CAP
            mem64[stack + frame.sbuf + SBUF_HT_CAP] = a0
            a0 = 0
            mem64[stack + frame.sbuf + SBUF_HT_CNT] = a0

            addr_stack @a0, frame.fbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.rgbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.ebuf
            a1 = 8192
            invoke db_init
            addr_stack @a0, frame.rnbuf
            a1 = 32768
            invoke db_init
            addr_stack @a0, frame.rsbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.sybuf
            a1 = 16384
            invoke db_init
            addr_stack @a0, frame.ctbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.frbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.scbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.outbuf
            movi @a1, 65536
            invoke db_init
            addr_stack @a0, frame.shbuf
            a1 = 1024
            invoke db_init
            addr_stack @a0, frame.shrbuf
            a1 = 4096
            invoke db_init
            addr_stack @a0, frame.shrgbuf
            a1 = 2048
            invoke db_init

            t0 = 0
            mem64[stack + frame.sym_cnt] = t0
            mem64[stack + frame.rng_cnt] = t0
            mem64[stack + frame.rsv_cnt] = t0
            mem64[stack + frame.sec_cnt] = t0
            mem64[stack + frame.hdr_flags] = t0
            mem64[stack + frame.bgt_out + BGT_SH_CNT] = t0
            mem64[stack + frame.bgt_out + BGT_SHR_CNT] = t0
            mem64[stack + frame.bgt_out + BGT_SHRG_CNT] = t0

            // 1. Compute SHA-256 of emitted binary image ST_OUT_BUF[0..ST_OUT_LEN)
            a0 = mem64[state + kyogre.ST_OUT_BUF]
            a1 = mem64[state + kyogre.ST_OUT_LEN]
            addr_stack @a2, frame.img_hash
            invoke sha256_compute

            // Allocate sym_map and sym_ct arrays filled with DFG_NONE
            sv0 = mem64[state + kyogre.ST_SYM_LEN]
            a0 = sv0
            a0 += 1
            a0 <<= 2
            invoke sys.alloc
            mem64[stack + frame.sym_map] = r0
            a1 = r0
            movi @a2, DFG_NONE
            a3 = 0
            while a3 <=u sv0 do
                mem32[a1 + a3 * 4] = a2:32
                a3 += 1
            end

            a0 = sv0
            a0 += 1
            a0 <<= 2
            invoke sys.alloc
            mem64[stack + frame.sym_ct] = r0
            a1 = r0
            movi @a2, DFG_NONE
            a3 = 0
            while a3 <=u sv0 do
                mem32[a1 + a3 * 4] = a2:32
                a3 += 1
            end

            // 2. Build FILES table from ST_MODS[0..ST_MOD_LEN)
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_MOD_LEN]
            while sv0 <s sv1 do
                a0 = sv0
                invoke core.mod_ptr
                sv2 = r0
                a0 = mem64[sv2 + kyogre.MOD_PATH]
                invoke map_path
                a1 = r0
                addr_stack @a0, frame.sbuf
                invoke str_intern_ht
                mem64[stack + frame.sp_a] = r0

                a0 = mem64[sv2 + kyogre.MOD_NORM]
                invoke map_path
                a0 := r0
                invoke sys.path_normalize
                a1 = r0
                addr_stack @a0, frame.sbuf
                invoke str_intern_ht
                mem64[stack + frame.sp_b] = r0

                addr_stack @a0, frame.sbuf
                a1 = mem64[sv2 + kyogre.MOD_NAME]
                invoke str_intern_ht
                mem64[stack + frame.sp_c] = r0

                sv3 = mem64[sv2 + kyogre.MOD_SRC]
                sv4 = 0
                if sv3 ~= 0 then
                    a0 = sv3
                    invoke sys.strlen
                    sv4 = r0
                end
                a0 = sv3
                a1 = sv4
                addr_stack @a2, frame.file_hash
                invoke sha256_compute

                addr_stack @a0, frame.fbuf
                a1 = mem64[stack + frame.sp_a]
                invoke db_u32
                addr_stack @a0, frame.fbuf
                a1 = mem64[stack + frame.sp_b]
                invoke db_u32
                addr_stack @a0, frame.fbuf
                a1 = mem64[stack + frame.sp_c]
                invoke db_u32
                addr_stack @a0, frame.fbuf
                a1 = sv4
                invoke db_u32
                addr_stack @a0, frame.fbuf
                addr_stack @a1, frame.file_hash
                a2 = 32
                invoke db_bytes

                sv0 += 1
            end

            // 3. Build REGIONS table from ST_REGIONS[0..ST_REG_LEN)
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_REG_LEN]
            while sv0 <s sv1 do
                a0 = sv0
                invoke core.reg_ptr
                sv2 = r0

                addr_stack @a0, frame.sbuf
                a1 = mem64[sv2 + kyogre.RG_NAME]
                invoke str_intern_ht
                mem64[stack + frame.sp_a] = r0

                // attrs: bits 0..3 from RG_ATTRS, bit 4 = EMITTED, bit 5 = ADDR_ONLY
                sv3 = mem64[sv2 + kyogre.RG_ATTRS]
                sv3 &= 0x0F
                t0 = mem64[sv2 + kyogre.RG_EMITTED]
                if t0 ~= 0 then
                    sv3 |= 16
                end
                t0 = mem64[sv2 + kyogre.RG_ATTRS]
                t0 &= kyogre.REG_ATTR_ADDRESS
                if t0 ~= 0 then
                    sv3 |= 32
                end

                // elf_shndx
                movi @sv4, DFG_NONE
                t0 = mem64[state + kyogre.ST_DFG_ELF]
                if t0 ~= 0 then
                    a2 = mem64[t0 + ELFS_R2S]
                    a3 = mem64[t0 + ELFS_REG_LEN]
                    if sv0 <s a3 then
                        a4 = mem64[a2 + sv0 * 8]
                        if a4 >=s 0 then
                            sv4 = a4
                        end
                    end
                end

                // Compute region size: in ELF mode RG_DATA_LEN; in raw mode sum RecRanges for this region
                a5 = mem64[sv2 + kyogre.RG_DATA_LEN]
                t0 = mem64[state + kyogre.ST_OUT_FMT]
                if t0 ~= kyogre.FMT_ELF64_OBJ then
                    a5 = 0
                    a2 = mem64[state + kyogre.ST_DFG_RANGES]
                    a3 = mem64[state + kyogre.ST_DFG_RLEN]
                    a4 = 0
                    while a4 <s a3 do
                        t0 = RR_SIZE
                        t0 *= a4
                        t0 += a2
                        t1 = mem64[t0 + RR_REG]
                        if t1 == sv0 then
                            t1 = mem64[t0 + RR_SIZE_B]
                            a5 += t1
                        end
                        a4 += 1
                    end
                end
                mem64[stack + frame.sp_b] = a5

                addr_stack @a0, frame.rgbuf
                a1 = mem64[stack + frame.sp_a]
                invoke db_u32
                addr_stack @a0, frame.rgbuf
                a1 = mem64[sv2 + kyogre.RG_MOD]
                invoke db_u32
                addr_stack @a0, frame.rgbuf
                a1 = sv3
                invoke db_u32
                addr_stack @a0, frame.rgbuf
                a1 = sv4
                invoke db_u32
                addr_stack @a0, frame.rgbuf
                a1 = mem64[sv2 + kyogre.RG_ALIGN]
                invoke db_u64
                addr_stack @a0, frame.rgbuf
                a1 = 0
                invoke db_u64
                addr_stack @a0, frame.rgbuf
                a1 = mem64[stack + frame.sp_b]
                invoke db_u64

                sv0 += 1
            end

            // 4. Build EXPANSIONS table from ST_EXP_BUF[0..ST_EXP_LEN)
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_EXP_LEN]
            sv2 = mem64[state + kyogre.ST_EXP_BUF]
            while sv0 <s sv1 do
                sv3 = RE_SIZE
                sv3 *= sv0
                sv3 += sv2

                a0 = mem64[sv3 + RE_FILE]
                invoke resolve_file_id
                mem64[stack + frame.sp_a] = r0
                a1 = mem64[sv3 + RE_LINE]
                mem64[stack + frame.sp_b] = a1
                a0 := r0
                a2 = 0
                invoke find_line_cols
                mem64[stack + frame.sp_c] = r0
                mem64[stack + frame.sp_d] = r1

                a1 = mem64[sv3 + RE_NAME]
                t0 = mem64[sv3 + RE_KIND]
                if t0 == EXP_INCLUDE then
                    a0 = a1
                    invoke map_path
                    a1 = r0
                end
                addr_stack @a0, frame.sbuf
                invoke str_intern_ht
                sv4 = r0

                addr_stack @a0, frame.ebuf
                a1 = mem64[sv3 + RE_PARENT]
                invoke db_u32
                addr_stack @a0, frame.ebuf
                a1 = mem64[sv3 + RE_KIND]
                invoke db_u16
                addr_stack @a0, frame.ebuf
                a1 = mem64[stack + frame.sp_c]
                invoke db_u16
                addr_stack @a0, frame.ebuf
                a1 = mem64[stack + frame.sp_a]
                invoke db_u32
                addr_stack @a0, frame.ebuf
                a1 = mem64[stack + frame.sp_b]
                invoke db_u32
                addr_stack @a0, frame.ebuf
                a1 = sv4
                invoke db_u32
                addr_stack @a0, frame.ebuf
                a1 = mem64[stack + frame.sp_d]
                invoke db_u16
                addr_stack @a0, frame.ebuf
                a1 = 0
                invoke db_u16
                addr_stack @a0, frame.ebuf
                a1 = mem64[sv3 + RE_DETAIL]
                invoke db_u64

                sv0 += 1
            end

            // 5a. Pre-pass: assign dfg_sym_id for all emitted/placed symbols & externs
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_SYM_LEN]
            sv2 = mem64[stack + frame.sym_map]
            sv3 = 0
            while sv0 <s sv1 do
                a0 = sv0
                invoke core.sym_ptr
                sv4 = r0
                t0 = mem64[sv4 + kyogre.SM_KIND]
                a2 = 0
                if t0 == kyogre.SYM_EXTERN then
                    a2 = 1
                else
                    if t0 ~= kyogre.SYM_CONST then
                        t1 = mem64[sv4 + kyogre.SM_ADDR_DEF]
                        if t1 ~= 0 then
                            t1 = mem64[sv4 + kyogre.SM_REG_IDX]
                            if t1 <s 0 then
                                a2 = 1
                            else
                                a0 = t1
                                invoke core.reg_ptr
                                a2 = 0
                                t0 = mem64[r0 + kyogre.RG_EMITTED]
                                if t0 ~= 0 then
                                    a2 = 1
                                else
                                    t0 = mem64[r0 + kyogre.RG_ATTRS]
                                    t0 &= kyogre.REG_ATTR_ADDRESS
                                    if t0 ~= 0 then
                                        a2 = 1
                                    end
                                end
                            end
                        end
                    end
                end
                if a2 ~= 0 then
                    mem32[sv2 + sv0 * 4] = sv3:32
                    sv3 += 1
                end
                sv0 += 1
            end
            mem64[stack + frame.sym_cnt] = sv3

            // 5b. Build CONTRACTS table and record raw_sym -> contract_id in sym_ct
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_CONTRACT_LEN]
            if sv1 ~= 0 then
                t0 = mem64[stack + frame.hdr_flags]
                t0 |= DFG_FLG_HAS_CONTRACTS
                mem64[stack + frame.hdr_flags] = t0
                while sv0 <s sv1 do
                    t0 = mem64[state + kyogre.ST_CONTRACTS]
                    sv2 = kyogre.CT_SIZE
                    sv2 *= sv0
                    sv2 += t0

                    t0 = mem64[sv2 + kyogre.CT_MOD]
                    mem64[stack + frame.sp_a] = t0
                    t0 = mem64[sv2 + kyogre.CT_NAME]
                    mem64[stack + frame.sp_b] = t0
                    movi @t0, DFG_NONE
                    mem64[stack + frame.sp_c] = t0
                    t0 = 0
                    mem64[stack + frame.sp_d] = t0

                    sv3 = 0
                    sv4 = mem64[state + kyogre.ST_SYM_LEN]
                    while sv3 <s sv4 do
                        a0 = sv3
                        invoke core.sym_ptr
                        mem64[stack + frame.sp_e] = r0
                        t0 = mem64[r0 + kyogre.SM_MOD]
                        t1 = mem64[stack + frame.sp_a]
                        if t0 == t1 then
                            t0 = mem64[r0 + kyogre.SM_KIND]
                            if t0 == kyogre.SYM_LABEL then
                                a0 = mem64[r0 + kyogre.SM_NAME]
                                a1 = mem64[stack + frame.sp_b]
                                invoke sys.streq
                                if r0 ~= 0 then
                                    t0 = mem64[stack + frame.sym_map]
                                    t1:32 = mem32[t0 + sv3 * 4]
                                    mem64[stack + frame.sp_c] = t1
                                    t0 = mem64[stack + frame.sym_ct]
                                    mem32[t0 + sv3 * 4] = sv0:32
                                    t0 = mem64[stack + frame.sp_e]
                                    t1 = mem64[t0 + kyogre.SM_REG_IDX]
                                    if t1 >=s 0 then
                                        a0 = t1
                                        invoke core.reg_ptr
                                        t0 = mem64[r0 + kyogre.RG_REQS]
                                        mem64[stack + frame.sp_d] = t0
                                    end
                                    sv3 = sv4
                                else
                                    sv3 += 1
                                end
                            else
                                sv3 += 1
                            end
                        else
                            sv3 += 1
                        end
                    end

                    addr_stack @a0, frame.sbuf
                    a1 = mem64[stack + frame.sp_b]
                    invoke str_intern_ht
                    sv3 = r0
                    a0 = mem64[sv2 + kyogre.CT_FILE]
                    invoke resolve_file_id
                    sv4 = r0

                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[stack + frame.sp_c]
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[stack + frame.sp_a]
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = sv3
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = sv4
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_LINE]
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_FLAGS]
                    invoke db_u32
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_IN_MASK]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_IN_VEC]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_OUT_MASK]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_OUT_VEC]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_CLOB_MASK]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_CLOB_VEC]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_STACK_MAX]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[sv2 + kyogre.CT_STACK_NET]
                    invoke db_u64
                    addr_stack @a0, frame.ctbuf
                    a1 = mem64[stack + frame.sp_d]
                    invoke db_u64

                    sv0 += 1
                end
            end

            // 5c. Build SYMBOLS table
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_SYM_LEN]
            while sv0 <s sv1 do
                t0 = mem64[stack + frame.sym_map]
                a2:32 = mem32[t0 + sv0 * 4]
                movi @t1, DFG_NONE
                if a2:32 ~= t1:32 then
                    a0 = sv0
                    invoke core.sym_ptr
                    sv2 = r0

                    // Compute symbol size
                    sv3 = mem64[sv2 + kyogre.SM_SYM_SIZE]
                    t0 = mem64[state + kyogre.ST_OUT_FMT]
                    if t0 ~= kyogre.FMT_ELF64_OBJ then
                        t0 = mem64[sv2 + kyogre.SM_KIND]
                        if t0 == 0 then
                            a2 = mem64[sv2 + kyogre.SM_ADDR]
                            a3 = mem64[state + kyogre.ST_ORG]
                            t1 = mem64[state + kyogre.ST_OUT_LEN]
                            a3 += t1
                            if a2 <u a3 then
                                mem64[stack + frame.sp_a] = a2
                                sv3 = a3
                                sv4 = 0
                                while sv4 <s sv1 do
                                    t0 = mem64[stack + frame.sym_map]
                                    t1:32 = mem32[t0 + sv4 * 4]
                                    movi @a4, DFG_NONE
                                    if t1:32 ~= a4:32 then
                                        a0 = sv4
                                        invoke core.sym_ptr
                                        t0 = mem64[r0 + kyogre.SM_KIND]
                                        if t0 == 0 then
                                            t1 = mem64[r0 + kyogre.SM_ADDR]
                                            a2 = mem64[stack + frame.sp_a]
                                            if t1 >u a2 then
                                                if t1 <u sv3 then
                                                    sv3 = t1
                                                end
                                            end
                                        end
                                    end
                                    sv4 += 1
                                end
                                a2 = mem64[stack + frame.sp_a]
                                sv3 -= a2
                            end
                        end
                    end
                    mem64[stack + frame.sp_a] = sv3

                    // Intern short name_str and qual_name_str
                    t0 = mem64[sv2 + kyogre.SM_KIND]
                    if t0 == kyogre.SYM_PRIVATE_LABEL then
                        addr_stack @a0, frame.tmp_name
                        a1 = sv0
                        invoke fmt_priv_label
                        addr_stack @a0, frame.sbuf
                        addr_stack @a1, frame.tmp_name
                        invoke str_intern_ht
                        sv3 = r0
                        sv4 = r0
                    else
                        addr_stack @a0, frame.sbuf
                        a1 = mem64[sv2 + kyogre.SM_NAME]
                        invoke str_intern_ht
                        sv3 = r0
                        t0 = mem64[sv2 + kyogre.SM_KIND]
                        a2 = 0
                        if t0 == kyogre.SYM_LABEL then
                            a2 = 1
                        else
                            if t0 == kyogre.SYM_ALIAS then
                                a2 = 1
                            end
                        end
                        if a2 ~= 0 then
                            a0 = mem64[sv2 + kyogre.SM_MOD]
                            invoke core.mod_ptr
                            a1 = mem64[r0 + kyogre.MOD_NAME]
                            addr_stack @a2, frame.tmp_name
                            a3 = 0
                            t0 = 1
                            while t0 ~= 0 do
                                if a3 >=s 60 then
                                    t0 = 0
                                else
                                    a4:32 = mem8[a1 + a3]
                                    if a4:32 == 0 then
                                        t0 = 0
                                    else
                                        mem8[a2 + a3] = a4:32
                                        a3 += 1
                                    end
                                end
                            end
                            a4 = '.'
                            mem8[a2 + a3] = a4:32
                            a3 += 1
                            a1 = mem64[sv2 + kyogre.SM_NAME]
                            a5 = 0
                            t0 = 1
                            while t0 ~= 0 do
                                if a3 >=s 126 then
                                    t0 = 0
                                else
                                    a4:32 = mem8[a1 + a5]
                                    if a4:32 == 0 then
                                        t0 = 0
                                    else
                                        mem8[a2 + a3] = a4:32
                                        a3 += 1
                                        a5 += 1
                                    end
                                end
                            end
                            a4 = 0
                            mem8[a2 + a3] = a4:32
                            addr_stack @a0, frame.sbuf
                            addr_stack @a1, frame.tmp_name
                            invoke str_intern_ht
                            sv4 = r0
                        else
                            sv4 = sv3
                        end
                    end
                    mem64[stack + frame.sp_b] = sv3
                    mem64[stack + frame.sp_c] = sv4

                    // section_id
                    sv3 = 0
                    a2 = mem64[sv2 + kyogre.SM_REG_IDX]
                    t0 = mem64[state + kyogre.ST_DFG_ELF]
                    if t0 ~= 0 then
                        if a2 >=s 0 then
                            a3 = mem64[t0 + ELFS_R2S]
                            a4 = mem64[t0 + ELFS_REG_LEN]
                            if a2 <s a4 then
                                a5 = mem64[a3 + a2 * 8]
                                if a5 >=s 0 then
                                    sv3 = a5
                                end
                            end
                        end
                    end

                    a0 = mem64[sv2 + kyogre.SM_FILE]
                    invoke resolve_file_id
                    sv4 = r0

                    // Write 56-byte Symbol row
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[sv2 + kyogre.SM_ADDR]
                    invoke db_u64
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[stack + frame.sp_a]
                    invoke db_u64
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[stack + frame.sp_b]
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[stack + frame.sp_c]
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[sv2 + kyogre.SM_MOD]
                    invoke db_u32
                    a1 = mem64[sv2 + kyogre.SM_REG_IDX]
                    if a1 <s 0 then
                        movi @a1, DFG_NONE
                    end
                    addr_stack @a0, frame.sybuf
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = sv3
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = sv4
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[sv2 + kyogre.SM_LINE]
                    invoke db_u32
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[sv2 + kyogre.SM_KIND]
                    invoke db_u8
                    addr_stack @a0, frame.sybuf
                    a1 = mem64[sv2 + kyogre.SM_OBJ_META]
                    a1 &= 0x1F
                    invoke db_u8
                    addr_stack @a0, frame.sybuf
                    a1 = 0
                    invoke db_u16

                    // 0x30 parent_sym_id
                    a2 = mem64[sv2 + kyogre.SM_PARENT]
                    movi @a1, DFG_NONE
                    if a2 >=s 0 then
                        if a2 <s sv1 then
                            t0 = mem64[stack + frame.sym_map]
                            a1:32 = mem32[t0 + a2 * 4]
                        end
                    end
                    addr_stack @a0, frame.sybuf
                    invoke db_u32

                    // 0x34 contract_id
                    t0 = mem64[stack + frame.sym_ct]
                    a1:32 = mem32[t0 + sv0 * 4]
                    addr_stack @a0, frame.sybuf
                    invoke db_u32
                end
                sv0 += 1
            end

            // 6. Build FRAMES table from ST_FRAMES_BUF[0..ST_FRAMES_LEN)
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_FRAMES_LEN]
            if sv1 ~= 0 then
                t0 = mem64[stack + frame.hdr_flags]
                t0 |= DFG_FLG_HAS_FRAMES
                mem64[stack + frame.hdr_flags] = t0
                sv2 = mem64[state + kyogre.ST_FRAMES_BUF]
                while sv0 <s sv1 do
                    sv3 = RF_SIZE
                    sv3 *= sv0
                    sv3 += sv2
                    a0 = mem64[sv3 + RF_FILE]
                    invoke resolve_file_id
                    sv4 = r0
                    a2 = mem64[sv3 + RF_SCOPE]
                    movi @a3, DFG_NONE
                    if a2 >=s 0 then
                        t0 = mem64[state + kyogre.ST_SYM_LEN]
                        if a2 <s t0 then
                            t1 = mem64[stack + frame.sym_map]
                            a3:32 = mem32[t1 + a2 * 4]
                        end
                    end
                    mem64[stack + frame.sp_a] = a3

                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_FID]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = sv4
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_LINE]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[stack + frame.sp_a]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_FRSZ]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_LOCSZ]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_SAVAREA]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_SAVBASE]
                    invoke db_u32
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_GPMASK]
                    invoke db_u64
                    addr_stack @a0, frame.frbuf
                    a1 = mem64[sv3 + RF_VECMASK]
                    invoke db_u64

                    sv0 += 1
                end
            end

            // 7. Build SECTIONS & RANGES tables
            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 ~= kyogre.FMT_ELF64_OBJ then
                // ---- 7a. RAW MODE RANGES ----
                sv0 = 0
                sv1 = mem64[state + kyogre.ST_DFG_RLEN]
                sv2 = mem64[state + kyogre.ST_DFG_RANGES]
                while sv0 <s sv1 do
                    a2 = RR_SIZE
                    a2 *= sv0
                    a2 += sv2
                    addr_stack @a0, frame.rnbuf
                    addr_stack @a1, frame.sbuf
                    a3 = 0
                    a4 = mem64[stack + frame.sym_map]
                    invoke emit_range_row
                    sv0 += 1
                end
                mem64[stack + frame.rng_cnt] = sv1
            else
                // ---- 7b. ELF64-OBJ SECTIONS + RANGES ----
                t0 = mem64[stack + frame.hdr_flags]
                t0 |= DFG_FLG_ELF_SECTIONS
                mem64[stack + frame.hdr_flags] = t0
                sv2 = mem64[state + kyogre.ST_DFG_ELF]
                if sv2 ~= 0 then
                    t0 = mem64[sv2 + ELFS_SECS]
                    mem64[stack + frame.sp_a] = t0
                    t0 = mem64[sv2 + ELFS_SEC_LEN]
                    mem64[stack + frame.sp_b] = t0
                    t0 = mem64[sv2 + ELFS_R2S]
                    mem64[stack + frame.sp_c] = t0
                    t0 = mem64[sv2 + ELFS_REG_LEN]
                    mem64[stack + frame.sp_d] = t0
                    t0 = mem64[sv2 + ELFS_SHSTR]
                    mem64[stack + frame.sp_e] = t0
                    t0 = mem64[sv2 + ELFS_RCNT]
                    mem64[stack + frame.sp_f] = t0

                    // Emit SECTIONS table (shndx 1..sec_len-1)
                    sv0 = 1
                    sv1 = mem64[stack + frame.sp_b]
                    while sv0 <s sv1 do
                        t0 = mem64[stack + frame.sp_a]
                        sv2 = elf64_obj.ES_STRUCT_SIZE
                        sv2 *= sv0
                        sv2 += t0

                        movi @sv3, DFG_NONE
                        a2 = mem64[stack + frame.sp_c]
                        a3 = mem64[stack + frame.sp_d]
                        a4 = 0
                        while a4 <s a3 do
                            a5 = mem64[a2 + a4 * 8]
                            if a5 == sv0 then
                                sv3 = a4
                                a4 = a3
                            else
                                a4 += 1
                            end
                        end

                        a1 = mem64[sv2 + elf64_obj.ES_NAME]
                        t0 = mem64[stack + frame.sp_e]
                        a1 += t0
                        addr_stack @a0, frame.sbuf
                        invoke str_intern_ht
                        sv4 = r0

                        t0 = mem64[stack + frame.sp_f]
                        a2:32 = mem32[t0 + sv0 * 4]
                        mem64[stack + frame.sp_g] = a2
                        if a2:32 ~= 0 then
                            t1 = mem64[stack + frame.hdr_flags]
                            t1 |= DFG_FLG_HAS_RELOCS
                            mem64[stack + frame.hdr_flags] = t1
                        end

                        addr_stack @a0, frame.scbuf
                        a1 = sv0
                        invoke db_u32
                        addr_stack @a0, frame.scbuf
                        a1 = sv4
                        invoke db_u32
                        addr_stack @a0, frame.scbuf
                        a1 = mem64[sv2 + elf64_obj.ES_TYPE]
                        invoke db_u32
                        addr_stack @a0, frame.scbuf
                        a1 = sv3
                        invoke db_u32
                        addr_stack @a0, frame.scbuf
                        a1 = mem64[sv2 + elf64_obj.ES_FLAGS]
                        invoke db_u64
                        addr_stack @a0, frame.scbuf
                        a1 = mem64[sv2 + elf64_obj.ES_OFFSET]
                        invoke db_u64
                        addr_stack @a0, frame.scbuf
                        a1 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                        invoke db_u64
                        addr_stack @a0, frame.scbuf
                        a1 = mem64[stack + frame.sp_g]
                        invoke db_u32
                        addr_stack @a0, frame.scbuf
                        a1 = 0
                        invoke db_u32

                        t0 = mem64[stack + frame.sec_cnt]
                        t0 += 1
                        mem64[stack + frame.sec_cnt] = t0
                        sv0 += 1
                    end

                    // Emit complete file-covering RANGES for ELF64 object
                    sv3 = 0
                    sv0 = 1
                    sv1 = mem64[stack + frame.sp_b]
                    while sv0 <s sv1 do
                        t0 = mem64[stack + frame.sp_a]
                        sv2 = elf64_obj.ES_STRUCT_SIZE
                        sv2 *= sv0
                        sv2 += t0
                        a2 = mem64[sv2 + elf64_obj.ES_TYPE]
                        a3 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                        a4 = 0
                        if a2 ~= elf64_obj.SHT_NOBITS then
                            if a3 ~= 0 then
                                a4 = 1
                            end
                        end
                        if a4 ~= 0 then
                            a5 = mem64[sv2 + elf64_obj.ES_OFFSET]
                            if a5 >u sv3 then
                                addr_stack @a2, frame.tmp_rec
                                mem64[a2 + RR_ADDR] = sv3
                                mem64[a2 + RR_FOFF] = sv3
                                t0 = a5
                                t0 -= sv3
                                mem64[a2 + RR_SIZE_B] = t0
                                t0 = -1
                                mem64[a2 + RR_REG] = t0
                                t0 = 0
                                mem64[a2 + RR_STMT] = t0
                                mem64[a2 + RR_FLAGS] = t0
                                addr_stack @a0, frame.rnbuf
                                addr_stack @a1, frame.sbuf
                                a3 = 0
                                a4 = mem64[stack + frame.sym_map]
                                invoke emit_range_row
                                t0 = mem64[stack + frame.rng_cnt]
                                t0 += 1
                                mem64[stack + frame.rng_cnt] = t0
                                sv3 = mem64[sv2 + elf64_obj.ES_OFFSET]
                            end

                            sv4 = -1
                            a2 = mem64[stack + frame.sp_c]
                            a3 = mem64[stack + frame.sp_d]
                            a4 = 0
                            while a4 <s a3 do
                                a5 = mem64[a2 + a4 * 8]
                                if a5 == sv0 then
                                    sv4 = a4
                                    a4 = a3
                                else
                                    a4 += 1
                                end
                            end

                            if sv4 >=s 0 then
                                t0 = 0
                                mem64[stack + frame.sp_g] = t0
                                a4 = mem64[state + kyogre.ST_DFG_RLEN]
                                while t0 <s a4 do
                                    a3 = mem64[state + kyogre.ST_DFG_RANGES]
                                    a2 = RR_SIZE
                                    a2 *= t0
                                    a2 += a3
                                    t1 = mem64[a2 + RR_REG]
                                    if t1 == sv4 then
                                        a5 = mem64[sv2 + elf64_obj.ES_OFFSET]
                                        t1 = mem64[a2 + RR_ADDR]
                                        t1 += a5
                                        mem64[a2 + RR_FOFF] = t1
                                        addr_stack @a0, frame.rnbuf
                                        addr_stack @a1, frame.sbuf
                                        a3 = sv0
                                        a4 = mem64[stack + frame.sym_map]
                                        invoke emit_range_row
                                        t0 = mem64[stack + frame.rng_cnt]
                                        t0 += 1
                                        mem64[stack + frame.rng_cnt] = t0
                                        t0 = mem64[stack + frame.sp_g]
                                        a3 = mem64[state + kyogre.ST_DFG_RANGES]
                                        a2 = RR_SIZE
                                        a2 *= t0
                                        a2 += a3
                                        sv3 = mem64[a2 + RR_FOFF]
                                        t1 = mem64[a2 + RR_SIZE_B]
                                        sv3 += t1
                                    end
                                    t0 = mem64[stack + frame.sp_g]
                                    t0 += 1
                                    mem64[stack + frame.sp_g] = t0
                                    a4 = mem64[state + kyogre.ST_DFG_RLEN]
                                end

                                a5 = mem64[sv2 + elf64_obj.ES_OFFSET]
                                a3 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                                a5 += a3
                                if a5 >u sv3 then
                                    addr_stack @a2, frame.tmp_rec
                                    t0 = sv3
                                    t0 -= a5
                                    t0 += a3
                                    mem64[a2 + RR_ADDR] = t0
                                    mem64[a2 + RR_FOFF] = sv3
                                    t0 = a5
                                    t0 -= sv3
                                    mem64[a2 + RR_SIZE_B] = t0
                                    t0 = -1
                                    mem64[a2 + RR_REG] = t0
                                    t0 = 0
                                    mem64[a2 + RR_STMT] = t0
                                    mem64[a2 + RR_FLAGS] = t0
                                    addr_stack @a0, frame.rnbuf
                                    addr_stack @a1, frame.sbuf
                                    a3 = sv0
                                    a4 = mem64[stack + frame.sym_map]
                                    invoke emit_range_row
                                    t0 = mem64[stack + frame.rng_cnt]
                                    t0 += 1
                                    mem64[stack + frame.rng_cnt] = t0
                                    sv3 = mem64[sv2 + elf64_obj.ES_OFFSET]
                                    t0 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                                    sv3 += t0
                                end
                            else
                                a5 = mem64[sv2 + elf64_obj.ES_OFFSET]
                                a3 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                                addr_stack @a2, frame.tmp_rec
                                t0 = 0
                                mem64[a2 + RR_ADDR] = t0
                                mem64[a2 + RR_FOFF] = a5
                                mem64[a2 + RR_SIZE_B] = a3
                                t1 = -1
                                mem64[a2 + RR_REG] = t1
                                mem64[a2 + RR_STMT] = t0
                                mem64[a2 + RR_FLAGS] = t0
                                addr_stack @a0, frame.rnbuf
                                addr_stack @a1, frame.sbuf
                                a3 = sv0
                                a4 = mem64[stack + frame.sym_map]
                                invoke emit_range_row
                                t0 = mem64[stack + frame.rng_cnt]
                                t0 += 1
                                mem64[stack + frame.rng_cnt] = t0
                                sv3 = mem64[sv2 + elf64_obj.ES_OFFSET]
                                t0 = mem64[sv2 + elf64_obj.ES_SIZE_B]
                                sv3 += t0
                            end
                        end
                        sv0 += 1
                    end

                    // Trailing alignment + Section Header Table [cursor, image_size)
                    a5 = mem64[state + kyogre.ST_OUT_LEN]
                    if a5 >u sv3 then
                        addr_stack @a2, frame.tmp_rec
                        mem64[a2 + RR_ADDR] = sv3
                        mem64[a2 + RR_FOFF] = sv3
                        t0 = a5
                        t0 -= sv3
                        mem64[a2 + RR_SIZE_B] = t0
                        t0 = -1
                        mem64[a2 + RR_REG] = t0
                        t0 = 0
                        mem64[a2 + RR_STMT] = t0
                        mem64[a2 + RR_FLAGS] = t0
                        addr_stack @a0, frame.rnbuf
                        addr_stack @a1, frame.sbuf
                        a3 = 0
                        a4 = mem64[stack + frame.sym_map]
                        invoke emit_range_row
                        t0 = mem64[stack + frame.rng_cnt]
                        t0 += 1
                        mem64[stack + frame.rng_cnt] = t0
                    end
                end
            end

            // 8. Build RESERVATIONS table
            sv0 = 0
            sv1 = mem64[state + kyogre.ST_REG_LEN]
            while sv0 <s sv1 do
                a0 = sv0
                invoke core.reg_ptr
                sv2 = r0
                t0 = mem64[sv2 + kyogre.RG_ATTRS]
                t0 &= kyogre.REG_ATTR_ADDRESS
                if t0 ~= 0 then
                    t1 = mem64[sv2 + kyogre.RG_FROM_IMP]
                    if t1 == 0 then
                        sv3 = mem64[sv2 + kyogre.RG_STMTS]
                        sv4 = mem64[sv2 + kyogre.RG_STMT_LEN]
                        t0 = 0
                        mem64[stack + frame.sp_a] = t0
                        while t0 <s sv4 do
                            a3 = kyogre.SN_SIZE
                            a3 *= t0
                            a3 += sv3
                            t1 = mem64[a3 + kyogre.SN_KIND]
                            if t1 == kyogre.STMT_RESERVE then
                                a0 = mem64[a3 + kyogre.SN_OFFSET]
                                a1 = mem64[a3 + kyogre.SN_SIZE_B]
                                a2 = sv0
                                a4 = 2
                                invoke push_rec_resv
                            end
                            t0 = mem64[stack + frame.sp_a]
                            t0 += 1
                            mem64[stack + frame.sp_a] = t0
                        end
                    end
                end
                sv0 += 1
            end

            sv0 = 0
            sv1 = mem64[state + kyogre.ST_DFG_RESV_LEN]
            sv2 = mem64[state + kyogre.ST_DFG_RESV]
            while sv0 <s sv1 do
                sv3 = RR_SIZE
                sv3 *= sv0
                sv3 += sv2
                sv4 = mem64[sv3 + RR_STMT]

                a2 = 0
                a3 = mem64[sv3 + RR_REG]
                t0 = mem64[state + kyogre.ST_DFG_ELF]
                if t0 ~= 0 then
                    if a3 >=s 0 then
                        a4 = mem64[t0 + ELFS_R2S]
                        a5 = mem64[t0 + ELFS_REG_LEN]
                        if a3 <s a5 then
                            t1 = mem64[a4 + a3 * 8]
                            if t1 >=s 0 then
                                a2 = t1
                            end
                        end
                    end
                end
                mem64[stack + frame.sp_a] = a2

                a0 = mem64[sv4 + kyogre.SN_FILE]
                invoke resolve_file_id
                mem64[stack + frame.sp_b] = r0
                a1 = mem64[sv4 + kyogre.SN_LINE]
                mem64[stack + frame.sp_c] = a1
                a0 := r0
                a2 = 1
                invoke find_line_cols
                mem64[stack + frame.sp_d] = r0
                mem64[stack + frame.sp_e] = r1

                addr_stack @a0, frame.rsbuf
                a1 = mem64[sv3 + RR_ADDR]
                invoke db_u64
                addr_stack @a0, frame.rsbuf
                a1 = mem64[sv3 + RR_SIZE_B]
                invoke db_u64
                addr_stack @a0, frame.rsbuf
                a1 = mem64[stack + frame.sp_a]
                invoke db_u32
                addr_stack @a0, frame.rsbuf
                a1 = mem64[stack + frame.sp_b]
                invoke db_u32
                addr_stack @a0, frame.rsbuf
                a1 = mem64[stack + frame.sp_c]
                invoke db_u32
                addr_stack @a0, frame.rsbuf
                a1 = mem64[stack + frame.sp_d]
                invoke db_u16
                addr_stack @a0, frame.rsbuf
                a1 = mem64[stack + frame.sp_e]
                invoke db_u16
                addr_stack @a0, frame.rsbuf
                a1 = mem64[sv4 + kyogre.SN_MOD]
                invoke db_u32
                a1 = mem64[sv3 + RR_REG]
                if a1 <s 0 then
                    movi @a1, DFG_NONE
                end
                addr_stack @a0, frame.rsbuf
                invoke db_u32
                addr_stack @a0, frame.rsbuf
                a1 = mem64[sv4 + kyogre.SN_EXP_ID]
                invoke db_u32
                addr_stack @a0, frame.rsbuf
                a1 = mem64[sv3 + RR_FLAGS]
                invoke db_u32

                sv0 += 1
            end
            mem64[stack + frame.rsv_cnt] = sv1

            // 8b. Build optional GPU shader provenance tables
            addr_stack @a0, frame.sbuf
            addr_stack @a1, frame.shbuf
            addr_stack @a2, frame.shrbuf
            addr_stack @a3, frame.shrgbuf
            addr_stack @a4, frame.bgt_out
            invoke build_gpu_tables
            t0 = mem64[stack + frame.bgt_out + BGT_SH_CNT]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.hdr_flags]
                t1 |= DFG_FLG_HAS_SHADERS
                mem64[stack + frame.hdr_flags] = t1
            end

            // 9. Assemble final Defogger file in outbuf
            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.hdr_flags]
                t1 |= DFG_FLG_GC_ENABLED
                mem64[stack + frame.hdr_flags] = t1
            end

            sv0 = 6
            t0 = mem64[stack + frame.rsv_cnt]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[state + kyogre.ST_CONTRACT_LEN]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[state + kyogre.ST_FRAMES_LEN]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[stack + frame.sec_cnt]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[stack + frame.bgt_out + BGT_SH_CNT]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[stack + frame.bgt_out + BGT_SHR_CNT]
            if t0 ~= 0 then
                sv0 += 1
            end
            t0 = mem64[stack + frame.bgt_out + BGT_SHRG_CNT]
            if t0 ~= 0 then
                sv0 += 1
            end

            // Write 80-byte header
            addr_stack @a0, frame.outbuf
            movi @a1, DFG_MAGIC
            invoke db_u32
            addr_stack @a0, frame.outbuf
            a1 = DFG_VERSION
            invoke db_u16
            addr_stack @a0, frame.outbuf
            a1 = DFG_HDR_SIZE
            invoke db_u16
            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.hdr_flags]
            invoke db_u32
            addr_stack @a0, frame.outbuf
            a1 = sv0
            invoke db_u32
            addr_stack @a0, frame.outbuf
            a1 = mem64[state + kyogre.ST_ARCH]
            invoke db_u8
            addr_stack @a0, frame.outbuf
            a1 = 64
            invoke db_u8
            addr_stack @a0, frame.outbuf
            a1 = mem64[state + kyogre.ST_ABI]
            invoke db_u8
            addr_stack @a0, frame.outbuf
            a1 = mem64[state + kyogre.ST_OUT_FMT]
            invoke db_u8
            addr_stack @a0, frame.outbuf
            a1 = 0
            invoke db_u32
            addr_stack @a0, frame.outbuf
            a1 = mem64[state + kyogre.ST_ORG]
            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 == kyogre.FMT_ELF64_OBJ then
                a1 = 0
            end
            invoke db_u64
            addr_stack @a0, frame.outbuf
            a1 = mem64[state + kyogre.ST_OUT_LEN]
            invoke db_u64
            addr_stack @a0, frame.outbuf
            a1 = 0
            invoke db_u64
            addr_stack @a0, frame.outbuf
            addr_stack @a1, frame.img_hash
            a2 = 32
            invoke db_bytes

            // Compute payload start offset = 80 + table_count * 32
            sv1 = DFG_DIR_SIZE
            sv1 *= sv0
            sv1 += DFG_HDR_SIZE

            // 1. STRINGS
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_STRINGS
            a2 = sv1
            a3 = mem64[stack + frame.sbuf + DB_LEN]
            a4 = a3
            a5 = 0
            invoke emit_dir_entry
            sv1 = r0

            // 2. FILES
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_FILES
            a2 = sv1
            a3 = mem64[stack + frame.fbuf + DB_LEN]
            a4 = mem64[state + kyogre.ST_MOD_LEN]
            a5 = DFG_FILE_SZ
            invoke emit_dir_entry
            sv1 = r0

            // 3. REGIONS
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_REGIONS
            a2 = sv1
            a3 = mem64[stack + frame.rgbuf + DB_LEN]
            a4 = mem64[state + kyogre.ST_REG_LEN]
            a5 = DFG_REGION_SZ
            invoke emit_dir_entry
            sv1 = r0

            // 4. EXPANSIONS
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_EXPANSIONS
            a2 = sv1
            a3 = mem64[stack + frame.ebuf + DB_LEN]
            a4 = mem64[state + kyogre.ST_EXP_LEN]
            a5 = DFG_EXP_SZ
            invoke emit_dir_entry
            sv1 = r0

            // 5. RANGES
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_RANGES
            a2 = sv1
            a3 = mem64[stack + frame.rnbuf + DB_LEN]
            a4 = mem64[stack + frame.rng_cnt]
            a5 = DFG_RANGE_SZ
            invoke emit_dir_entry
            sv1 = r0

            // 6. RESERVATIONS (optional)
            a4 = mem64[stack + frame.rsv_cnt]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_RESERVATIONS
                a2 = sv1
                a3 = mem64[stack + frame.rsbuf + DB_LEN]
                a5 = DFG_RESV_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 7. SYMBOLS
            addr_stack @a0, frame.outbuf
            a1 = DFG_TBL_SYMBOLS
            a2 = sv1
            a3 = mem64[stack + frame.sybuf + DB_LEN]
            a4 = mem64[stack + frame.sym_cnt]
            a5 = DFG_SYM_SZ
            invoke emit_dir_entry
            sv1 = r0

            // 8. CONTRACTS (optional)
            a4 = mem64[state + kyogre.ST_CONTRACT_LEN]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_CONTRACTS
                a2 = sv1
                a3 = mem64[stack + frame.ctbuf + DB_LEN]
                a5 = DFG_CONTRACT_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 9. FRAMES (optional)
            a4 = mem64[state + kyogre.ST_FRAMES_LEN]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_FRAMES
                a2 = sv1
                a3 = mem64[stack + frame.frbuf + DB_LEN]
                a5 = DFG_FRAME_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 10. SECTIONS (optional)
            a4 = mem64[stack + frame.sec_cnt]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_SECTIONS
                a2 = sv1
                a3 = mem64[stack + frame.scbuf + DB_LEN]
                a5 = DFG_SECTION_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 11. SHADERS (optional)
            a4 = mem64[stack + frame.bgt_out + BGT_SH_CNT]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_SHADERS
                a2 = sv1
                a3 = mem64[stack + frame.shbuf + DB_LEN]
                a5 = DFG_SHADER_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 12. SHADER_RANGES (optional)
            a4 = mem64[stack + frame.bgt_out + BGT_SHR_CNT]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_SHADER_RANGES
                a2 = sv1
                a3 = mem64[stack + frame.shrbuf + DB_LEN]
                a5 = DFG_SHRANGE_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // 13. SHADER_REGS (optional)
            a4 = mem64[stack + frame.bgt_out + BGT_SHRG_CNT]
            if a4 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = DFG_TBL_SHADER_REGS
                a2 = sv1
                a3 = mem64[stack + frame.shrgbuf + DB_LEN]
                a5 = DFG_SHREG_SZ
                invoke emit_dir_entry
                sv1 = r0
            end

            // Append table payloads in exact same order, 8-byte aligned
            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.sbuf + DB_PTR]
            a2 = mem64[stack + frame.sbuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.fbuf + DB_PTR]
            a2 = mem64[stack + frame.fbuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.rgbuf + DB_PTR]
            a2 = mem64[stack + frame.rgbuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.ebuf + DB_PTR]
            a2 = mem64[stack + frame.ebuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.rnbuf + DB_PTR]
            a2 = mem64[stack + frame.rnbuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            t0 = mem64[stack + frame.rsv_cnt]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.rsbuf + DB_PTR]
                a2 = mem64[stack + frame.rsbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            addr_stack @a0, frame.outbuf
            a1 = mem64[stack + frame.sybuf + DB_PTR]
            a2 = mem64[stack + frame.sybuf + DB_LEN]
            invoke db_bytes
            addr_stack @a0, frame.outbuf
            invoke db_align8

            t0 = mem64[state + kyogre.ST_CONTRACT_LEN]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.ctbuf + DB_PTR]
                a2 = mem64[stack + frame.ctbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            t0 = mem64[state + kyogre.ST_FRAMES_LEN]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.frbuf + DB_PTR]
                a2 = mem64[stack + frame.frbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            t0 = mem64[stack + frame.sec_cnt]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.scbuf + DB_PTR]
                a2 = mem64[stack + frame.scbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            t0 = mem64[stack + frame.bgt_out + BGT_SH_CNT]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.shbuf + DB_PTR]
                a2 = mem64[stack + frame.shbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            t0 = mem64[stack + frame.bgt_out + BGT_SHR_CNT]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.shrbuf + DB_PTR]
                a2 = mem64[stack + frame.shrbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            t0 = mem64[stack + frame.bgt_out + BGT_SHRG_CNT]
            if t0 ~= 0 then
                addr_stack @a0, frame.outbuf
                a1 = mem64[stack + frame.shrgbuf + DB_PTR]
                a2 = mem64[stack + frame.shrgbuf + DB_LEN]
                invoke db_bytes
                addr_stack @a0, frame.outbuf
                invoke db_align8
            end

            // Patch total_size at header offset 0x28
            a1 = mem64[stack + frame.outbuf + DB_PTR]
            a2 = mem64[stack + frame.outbuf + DB_LEN]
            mem64[a1 + 0x28] = a2

            // Write file to ST_DEFOGGER_PATH
            a0 = mem64[state + kyogre.ST_DEFOGGER_PATH]
            invoke sys.write_file
        end
        ret
    end

// emit_dir_entry(db*, kind, off, size, count, entry_size) -> next_aligned_off
emit_dir_entry:
    do
        let db_in @ abi.arg0, kind_in @ abi.arg1, off_in @ abi.arg2
        let sz_in @ abi.arg3, cnt_in @ abi.arg4, esz_in @ abi.arg5
        let db @ abi.s0, kind_s @ abi.s1, off_s @ abi.s2, sz_s @ abi.s3, cnt_s @ abi.s4
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_esz: u64), align 16
            db = db_in
            kind_s = kind_in
            off_s = off_in
            sz_s = sz_in
            cnt_s = cnt_in
            mem64[stack + frame.sp_esz] = esz_in

            a0 = db
            a1 = kind_s
            invoke db_u32
            a0 = db
            a1 = 0
            invoke db_u32
            a0 = db
            a1 = off_s
            invoke db_u64
            a0 = db
            a1 = sz_s
            invoke db_u64
            a0 = db
            a1 = cnt_s
            invoke db_u32
            a0 = db
            a1 = mem64[stack + frame.sp_esz]
            invoke db_u32

            res = off_s
            res += sz_s
            res += 7
            res &= ~7
        end
        ret
    end
