// Kyogre Assembly-Time Dead-Routine Elimination (`--gc`) — portable assembly
// Sound reachability pruning over imported library regions (zero runtime cost).
// Runs after parsing and before layout/relaxation/emission for both raw and elf64-obj.

// GcCtx layout (64 bytes, passed explicitly as `ctx` to internal helpers)
GC_CHUNKS     = 0       // Chunk* array
GC_N_CHUNKS   = 8       // u64 count
GC_CAP_CHUNKS = 16      // u64 capacity
GC_SYM_CHUNK  = 24      // i32[ST_SYM_LEN] sym_idx -> chunk_idx (-1 if none)
GC_CONST_VIS  = 32      // u8[ST_SYM_LEN] visited flags for SYM_CONST
GC_WL         = 40      // u32[cap_chunks] BFS worklist
GC_WL_HEAD    = 48      // u64
GC_WL_TAIL    = 56      // u64
GC_SIZE       = 64

// Chunk layout (64 bytes = 1 << 6)
CK_STMTS   = 0          // Stmt* base pointer
CK_START   = 8          // u64 start index (inclusive)
CK_END     = 16         // u64 end index (exclusive)
CK_MOD     = 24         // u64 owning module id (0 = root, >0 = imported)
CK_SRC_REG = 32         // i64 source region id
CK_FLAGS   = 40         // bit0=alive, bit1=is_root, bit2=fallthrough_next
CK_REG_IDX = 48         // i64 (-1 for raw ST_STMTS, >=0 for elf64-obj RegRec)
CK_HAS_LBL = 56         // u64 (1 if chunk defines a top-level SYM_LABEL)
CK_SIZE    = 64

CKF_ALIVE     = 1
CKF_ROOT      = 2
CKF_FALLTHRU  = 4

// OpenChunkArgs layout (56 bytes): caller-owned parameter record for open_chunk(ctx*, args*)
OCA_STMTS   = 0
OCA_START   = 8
OCA_MOD     = 16
OCA_SRC_REG = 24
OCA_FLAGS   = 32
OCA_REG_IDX = 40
OCA_HAS_LBL = 48
OCA_SIZE    = 56

contract open_chunk
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract close_chunk
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end
contract is_uncond_terminator
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.t0, flags
    stack_max 32
    stack_net 0
end
contract chunk_falls_through
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, flags
    stack_max 96
    stack_net 0
end
contract partition_stream
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end
contract mark_chunk
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract mark_sym
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract walk_expr
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract scan_stmt_refs
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract seed_root_asserts
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract assert_owner_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract scan_chunk_asserts
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract run_gc
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_net 0
end
contract compact_stream
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end
contract remap_mcases
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end
contract remap_asserts
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract remap_marms
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 32
    stack_net 0
end

align 4
// run_gc() — partition emitted streams, trace reachability from roots, compact dead chunks
run_gc:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, fmt @ abi.s1, idx @ abi.s2, lim @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(total: u64, end_idx: u64, kept: u64, pruned: u64), align 16
            t0 = 0
            mem64[state + kyogre.ST_GC_KEPT] = t0
            mem64[state + kyogre.ST_GC_PRUNED] = t0
            mem64[state + kyogre.ST_GC_STMTS_RM] = t0

            // Count total emitted statements across raw or elf64-obj streams
            fmt = mem64[state + kyogre.ST_OUT_FMT]
            if fmt ~= kyogre.FMT_RAW then
                cur = 0
                idx = 0
                lim = mem64[state + kyogre.ST_REG_LEN]
                while idx <s lim do
                    a0 = idx
                    invoke core.reg_ptr
                    t0 = mem64[r0 + kyogre.RG_EMITTED]
                    if t0 ~= 0 then
                        t1 = mem64[r0 + kyogre.RG_STMT_LEN]
                        cur += t1
                    end
                    idx += 1
                end
            else
                cur = mem64[state + kyogre.ST_STMT_LEN]
            end

            if cur ~= 0 then
                cur += 64               // chunk capacity = total_stmts + 64
                mem64[stack + frame.total] = cur

                // Allocate GcCtx
                a0 = GC_SIZE
                invoke sys.alloc
                ctx = r0
                cur = mem64[stack + frame.total]
                mem64[ctx + GC_CAP_CHUNKS] = cur

                // Allocate chunks[cap], wl[cap]
                a0 = cur
                a0 <<= 6                // cap * 64
                invoke sys.alloc
                mem64[ctx + GC_CHUNKS] = r0
                a0 = cur
                a0 <<= 2                // cap * 4
                invoke sys.alloc
                mem64[ctx + GC_WL] = r0

                // Allocate sym_to_chunk[ST_SYM_LEN] filled with -1, and const_vis[ST_SYM_LEN]
                lim = mem64[state + kyogre.ST_SYM_LEN]
                lim += 1
                a0 = lim
                a0 <<= 2
                invoke sys.alloc
                mem64[ctx + GC_SYM_CHUNK] = r0
                t0 = 0
                t1 = -1
                while t0 <s lim do
                    mem32[r0 + t0 * 4] = t1:32
                    t0 += 1
                end
                a0 = lim
                invoke sys.alloc
                mem64[ctx + GC_CONST_VIS] = r0

                // 1. Partition emitted statement streams into atomic chunks
                if fmt ~= kyogre.FMT_RAW then
                    idx = 0
                    lim = mem64[state + kyogre.ST_REG_LEN]
                    while idx <s lim do
                        a0 = idx
                        invoke core.reg_ptr
                        cur = r0
                        t0 = mem64[cur + kyogre.RG_EMITTED]
                        if t0 ~= 0 then
                            a2 = mem64[cur + kyogre.RG_STMT_LEN]
                            if a2 ~= 0 then
                                a0 = ctx
                                a1 = mem64[cur + kyogre.RG_STMTS]
                                a3 = idx
                                invoke partition_stream
                            end
                        end
                        idx += 1
                    end
                else
                    a0 = ctx
                    a1 = mem64[state + kyogre.ST_STMTS]
                    a2 = mem64[state + kyogre.ST_STMT_LEN]
                    a3 = -1
                    invoke partition_stream
                end

                // 2. Seed GC roots
                // 2a. Every root chunk (mod == 0 or unlabeled imported payload)
                idx = 0
                lim = mem64[ctx + GC_N_CHUNKS]
                cur = mem64[ctx + GC_CHUNKS]
                while idx <s lim do
                    t0 = idx
                    t0 <<= 6
                    t0 += cur
                    t1 = mem64[t0 + CK_FLAGS]
                    t1 &= CKF_ROOT
                    if t1 ~= 0 then
                        a0 = ctx
                        a1 = idx
                        invoke mark_chunk
                    end
                    idx += 1
                end

                // 2b. All exported symbols
                idx = 0
                lim = mem64[state + kyogre.ST_EXPORT_LEN]
                while idx <s lim do
                    t0 = mem64[state + kyogre.ST_EXPORTS]
                    t1 = kyogre.ED_SIZE
                    cur = idx
                    cur *= t1
                    cur += t0
                    a0 = mem64[cur + kyogre.ED_MOD]
                    a1 = mem64[cur + kyogre.ED_NAME]
                    invoke core.find_ordinary_sym
                    t0 = r0
                    if t0 >=s 0 then
                        a0 = ctx
                        a1 = t0
                        invoke mark_sym
                    end
                    idx += 1
                end

                // 2c. All address= region base expressions
                idx = 0
                lim = mem64[state + kyogre.ST_REG_LEN]
                while idx <s lim do
                    a0 = idx
                    invoke core.reg_ptr
                    cur = r0
                    a1 = mem64[cur + kyogre.RG_ADDR_EXPR]
                    if a1 ~= 0 then
                        a0 = ctx
                        a2 = mem64[cur + kyogre.RG_ADDR_MOD]
                        a3 = mem64[cur + kyogre.RG_ADDR_SCOPE]
                        a4 = -1
                        invoke walk_expr
                    end
                    idx += 1
                end

                // 2d. All root-module (mod == 0) asserts
                a0 = ctx
                a1 = mem64[state + kyogre.ST_ASSERTS]
                a2 = mem64[state + kyogre.ST_ASSERT_LEN]
                invoke seed_root_asserts
                if fmt ~= kyogre.FMT_RAW then
                    idx = 0
                    lim = mem64[state + kyogre.ST_REG_LEN]
                    while idx <s lim do
                        a0 = idx
                        invoke core.reg_ptr
                        cur = r0
                        t0 = mem64[cur + kyogre.RG_EMITTED]
                        if t0 ~= 0 then
                            a0 = ctx
                            a1 = mem64[cur + kyogre.RG_ASSERTS]
                            a2 = mem64[cur + kyogre.RG_ASRT_LEN]
                            invoke seed_root_asserts
                        end
                        idx += 1
                    end
                end

                // 3. Worklist BFS
                idx = mem64[ctx + GC_WL_HEAD]
                lim = mem64[ctx + GC_WL_TAIL]
                while idx <s lim do
                    t0 = mem64[ctx + GC_WL]
                    cur:32 = mem32[t0 + idx * 4]    // c = wl[head++]
                    idx += 1
                    mem64[ctx + GC_WL_HEAD] = idx

                    t0 = mem64[ctx + GC_CHUNKS]
                    t1 = cur
                    t1 <<= 6
                    t0 += t1                        // Chunk*
                    lim = t0                        // reuse lim as Chunk* inside BFS step

                    // Fall-through edge to c + 1
                    t1 = mem64[lim + CK_FLAGS]
                    t1 &= CKF_FALLTHRU
                    if t1 ~= 0 then
                        a0 = ctx
                        a1 = cur
                        a1 += 1
                        invoke mark_chunk
                    end

                    idx = mem64[lim + CK_START]
                    t0 = mem64[lim + CK_END]
                    mem64[stack + frame.end_idx] = t0
                    cur = t0
                    while idx <s cur do
                        t0 = mem64[lim + CK_STMTS]
                        t1 = kyogre.SN_SIZE
                        a1 = idx
                        a1 *= t1
                        a1 += t0                    // Stmt*
                        a0 = ctx
                        invoke scan_stmt_refs
                        idx += 1
                    end

                    // Walk any imported assert positioned inside or at the boundary of this live chunk
                    t0 = mem64[lim + CK_MOD]
                    if t0 ~= 0 then
                        a0 = ctx
                        a1 = lim
                        invoke scan_chunk_asserts
                    end

                    idx = mem64[ctx + GC_WL_HEAD]
                    lim = mem64[ctx + GC_WL_TAIL]
                end

                // 4. Tally kept / pruned imported routine chunks
                idx = 0
                lim = mem64[ctx + GC_N_CHUNKS]
                cur = mem64[ctx + GC_CHUNKS]
                t0 = 0
                mem64[stack + frame.kept] = t0
                mem64[stack + frame.pruned] = t0
                while idx <s lim do
                    t0 = idx
                    t0 <<= 6
                    t0 += cur
                    t1 = mem64[t0 + CK_MOD]
                    if t1 ~= 0 then
                        t1 = mem64[t0 + CK_FLAGS]
                        a0 = t1
                        a0 &= CKF_ROOT
                        if a0 == 0 then
                            t1 &= CKF_ALIVE
                            if t1 ~= 0 then
                                a0 = mem64[stack + frame.kept]
                                a0 += 1
                                mem64[stack + frame.kept] = a0
                            else
                                a0 = mem64[stack + frame.pruned]
                                a0 += 1
                                mem64[stack + frame.pruned] = a0
                            end
                        end
                    end
                    idx += 1
                end

                t0 = mem64[stack + frame.kept]
                mem64[state + kyogre.ST_GC_KEPT] = t0
                t1 = mem64[stack + frame.pruned]
                mem64[state + kyogre.ST_GC_PRUNED] = t1

                // 5. Compact dead statements out of stream(s) & remap anchor/match/assert indices
                if t1 ~= 0 then
                    if fmt ~= kyogre.FMT_RAW then
                        idx = 0
                        lim = mem64[state + kyogre.ST_REG_LEN]
                        while idx <s lim do
                            a0 = idx
                            invoke core.reg_ptr
                            t0 = mem64[r0 + kyogre.RG_EMITTED]
                            if t0 ~= 0 then
                                t1 = mem64[r0 + kyogre.RG_STMT_LEN]
                                if t1 ~= 0 then
                                    a0 = ctx
                                    a1 = idx
                                    invoke compact_stream
                                end
                            end
                            idx += 1
                        end
                    else
                        a0 = ctx
                        a1 = -1
                        invoke compact_stream
                    end
                end
            end
        end
        ret
    end

// ============================================================================
// Chunk Partitioning & Fall-Through Detection
// ============================================================================

// open_chunk(ctx*, OpenChunkArgs*) -> chunk_idx
open_chunk:
    do
        let ctx @ abi.arg0, args @ abi.arg1
        let n @ abi.arg2, chunks @ abi.arg3, ck @ abi.arg4, val @ abi.arg5
        let next_n @ abi.t0
        let res @ abi.ret0
        assert_distinct res, n
        n = mem64[ctx + GC_N_CHUNKS]
        chunks = mem64[ctx + GC_CHUNKS]
        ck = n
        ck <<= 6
        ck += chunks
        val = mem64[args + OCA_STMTS]
        mem64[ck + CK_STMTS] = val
        val = mem64[args + OCA_START]
        mem64[ck + CK_START] = val
        mem64[ck + CK_END] = val
        val = mem64[args + OCA_MOD]
        mem64[ck + CK_MOD] = val
        val = mem64[args + OCA_SRC_REG]
        mem64[ck + CK_SRC_REG] = val
        val = mem64[args + OCA_FLAGS]
        mem64[ck + CK_FLAGS] = val
        val = mem64[args + OCA_REG_IDX]
        mem64[ck + CK_REG_IDX] = val
        val = mem64[args + OCA_HAS_LBL]
        mem64[ck + CK_HAS_LBL] = val
        next_n = n
        next_n += 1
        mem64[ctx + GC_N_CHUNKS] = next_n
        res = n
        ret
    end

// close_chunk(ctx*, chunk_idx, end_idx)
close_chunk:
    do
        let ctx @ abi.arg0, ck_idx @ abi.arg1, end_idx @ abi.arg2
        let chunks @ abi.arg3, off @ abi.arg4
        if ck_idx >=s 0 then
            chunks = mem64[ctx + GC_CHUNKS]
            off = ck_idx
            off <<= 6
            chunks += off
            mem64[chunks + CK_END] = end_idx
        end
        ret
    end

// partition_stream(ctx*, stmts, stmt_len, reg_idx)
partition_stream:
    do
        let ctx_in @ abi.arg0, stmts_in @ abi.arg1, slen_in @ abi.arg2, ridx_in @ abi.arg3
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let t3 @ abi.arg3, t4 @ abi.arg4, t5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, idx @ abi.s1, cur_ck @ abi.s2, cur_mod @ abi.s3, stmt_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(stmts: u64, stmt_len: u64, reg_idx: u64, first_chunk: u64, cur_src_reg: u64, pending_align: u64, s_mod: u64, s_reg: u64, oca_stmts: u64, oca_start: u64, oca_mod: u64, oca_src_reg: u64, oca_flags: u64, oca_reg_idx: u64, oca_has_lbl: u64), align 16
            ctx = ctx_in
            mem64[stack + frame.stmts] = stmts_in
            mem64[stack + frame.stmt_len] = slen_in
            mem64[stack + frame.reg_idx] = ridx_in
            t0 = mem64[ctx + GC_N_CHUNKS]
            mem64[stack + frame.first_chunk] = t0
            idx = 0
            cur_ck = -1
            cur_mod = -1
            t0 = -2
            mem64[stack + frame.cur_src_reg] = t0
            t0 = -1
            mem64[stack + frame.pending_align] = t0

            t5 = mem64[stack + frame.stmt_len]
            while idx <s t5 do
                t0 = kyogre.SN_SIZE
                stmt_p = idx
                stmt_p *= t0
                t0 = mem64[stack + frame.stmts]
                stmt_p += t0            // Stmt*
                t0 = mem64[stmt_p + kyogre.SN_MOD]
                mem64[stack + frame.s_mod] = t0
                t1 = mem64[stmt_p + kyogre.SN_SRC_REG]
                mem64[stack + frame.s_reg] = t1
                t3 = mem64[stmt_p + kyogre.SN_KIND]
                t4 = 0                  // rec_sym = 0

                if t0 == 0 then
                    // Root-module statement (mod == 0): always root chunk
                    t1 = -1
                    mem64[stack + frame.pending_align] = t1
                    t1 = 0              // need_open = 0
                    if cur_ck <s 0 then
                        t1 = 1
                    else
                        if cur_mod ~= 0 then
                            t1 = 1
                        end
                    end
                    if t1 ~= 0 then
                        a0 = ctx
                        a1 = cur_ck
                        a2 = idx
                        invoke close_chunk
                        t0 = mem64[stack + frame.stmts]
                        mem64[stack + frame.oca_stmts] = t0
                        mem64[stack + frame.oca_start] = idx
                        t0 = 0
                        mem64[stack + frame.oca_mod] = t0
                        t0 = mem64[stack + frame.s_reg]
                        mem64[stack + frame.oca_src_reg] = t0
                        t1 = CKF_ROOT
                        mem64[stack + frame.oca_flags] = t1
                        t1 = mem64[stack + frame.reg_idx]
                        mem64[stack + frame.oca_reg_idx] = t1
                        t1 = 0
                        mem64[stack + frame.oca_has_lbl] = t1
                        a0 = ctx
                        addr_stack @a1, frame.oca_stmts
                        invoke open_chunk
                        cur_ck = r0
                        cur_mod = 0
                        t0 = mem64[stack + frame.s_reg]
                        mem64[stack + frame.cur_src_reg] = t0
                    end
                    t4 = 1
                else
                    // Imported module statement
                    if t3 == kyogre.STMT_ALIGN then
                        // Case 1: STMT_ALIGN -> may belong to following top-level label
                        t1 = 0          // need_new = 0
                        if cur_ck <s 0 then
                            t1 = 1
                        else
                            if t0 ~= cur_mod then
                                t1 = 1
                            end
                        end
                        if t1 ~= 0 then
                            a0 = ctx
                            a1 = cur_ck
                            a2 = idx
                            invoke close_chunk
                            t0 = mem64[stack + frame.stmts]
                            mem64[stack + frame.oca_stmts] = t0
                            mem64[stack + frame.oca_start] = idx
                            t0 = mem64[stack + frame.s_mod]
                            mem64[stack + frame.oca_mod] = t0
                            t0 = mem64[stack + frame.s_reg]
                            mem64[stack + frame.oca_src_reg] = t0
                            t1 = 0
                            mem64[stack + frame.oca_flags] = t1
                            t1 = mem64[stack + frame.reg_idx]
                            mem64[stack + frame.oca_reg_idx] = t1
                            t1 = 0
                            mem64[stack + frame.oca_has_lbl] = t1
                            a0 = ctx
                            addr_stack @a1, frame.oca_stmts
                            invoke open_chunk
                            cur_ck = r0
                            cur_mod = mem64[stack + frame.s_mod]
                            t0 = mem64[stack + frame.s_reg]
                            mem64[stack + frame.cur_src_reg] = t0
                            mem64[stack + frame.pending_align] = idx
                            t4 = 0
                        else
                            t1 = mem64[stack + frame.pending_align]
                            if t1 <s 0 then
                                mem64[stack + frame.pending_align] = idx
                            end
                        end
                    else
                        // Check Case 2: Top-level SYM_LABEL in imported module
                        t1 = 0          // is_top_lbl = 0
                        if t3 == 0 then // STMT_LABEL == 0
                            t0 = mem64[stmt_p + kyogre.SN_ARG1]
                            if t0 >=s 0 then
                                a0 = t0
                                invoke core.sym_ptr
                                t0 = mem64[r0 + kyogre.SM_KIND]
                                if t0 == 0 then
                                    t1 = 1
                                else
                                    t1 = 0
                                end
                            end
                        end

                        if t1 ~= 0 then
                            // Top-level label found! Check pending_align absorption
                            t3 = mem64[stack + frame.pending_align]
                            t0 = -1
                            mem64[stack + frame.pending_align] = t0
                            t0 = mem64[stack + frame.s_mod]
                            t1 = 0      // handled = 0
                            if cur_ck >=s 0 then
                                if t0 == cur_mod then
                                    if t3 >=s 0 then
                                        t4 = mem64[ctx + GC_CHUNKS]
                                        t5 = cur_ck
                                        t5 <<= 6
                                        t4 += t5
                                        t5 = mem64[t4 + CK_HAS_LBL]
                                        if t5 == 0 then
                                            t5 = mem64[t4 + CK_START]
                                            if t5 == t3 then
                                                // Reuse current align-only chunk as this label's chunk!
                                                t5 = 1
                                                mem64[t4 + CK_HAS_LBL] = t5
                                                t5 = mem64[stack + frame.s_reg]
                                                mem64[t4 + CK_SRC_REG] = t5
                                                mem64[stack + frame.cur_src_reg] = t5
                                                t1 = 1
                                            end
                                        end
                                        if t1 == 0 then
                                            // Move pending trailing aligns from previous chunk to this new label's chunk
                                            mem64[stack + frame.oca_start] = t3
                                            a0 = ctx
                                            a1 = cur_ck
                                            a2 = t3
                                            invoke close_chunk
                                            t0 = mem64[stack + frame.stmts]
                                            mem64[stack + frame.oca_stmts] = t0
                                            t0 = mem64[stack + frame.s_mod]
                                            mem64[stack + frame.oca_mod] = t0
                                            t0 = mem64[stack + frame.s_reg]
                                            mem64[stack + frame.oca_src_reg] = t0
                                            t0 = 0
                                            mem64[stack + frame.oca_flags] = t0
                                            t0 = mem64[stack + frame.reg_idx]
                                            mem64[stack + frame.oca_reg_idx] = t0
                                            t0 = 1
                                            mem64[stack + frame.oca_has_lbl] = t0
                                            a0 = ctx
                                            addr_stack @a1, frame.oca_stmts
                                            invoke open_chunk
                                            cur_ck = r0
                                            cur_mod = mem64[stack + frame.s_mod]
                                            t0 = mem64[stack + frame.s_reg]
                                            mem64[stack + frame.cur_src_reg] = t0
                                            t1 = 1
                                        end
                                    end
                                end
                            end
                            if t1 == 0 then
                                a0 = ctx
                                a1 = cur_ck
                                a2 = idx
                                invoke close_chunk
                                t0 = mem64[stack + frame.stmts]
                                mem64[stack + frame.oca_stmts] = t0
                                mem64[stack + frame.oca_start] = idx
                                t0 = mem64[stack + frame.s_mod]
                                mem64[stack + frame.oca_mod] = t0
                                t0 = mem64[stack + frame.s_reg]
                                mem64[stack + frame.oca_src_reg] = t0
                                t0 = 0
                                mem64[stack + frame.oca_flags] = t0
                                t0 = mem64[stack + frame.reg_idx]
                                mem64[stack + frame.oca_reg_idx] = t0
                                t0 = 1
                                mem64[stack + frame.oca_has_lbl] = t0
                                a0 = ctx
                                addr_stack @a1, frame.oca_stmts
                                invoke open_chunk
                                cur_ck = r0
                                cur_mod = mem64[stack + frame.s_mod]
                                t0 = mem64[stack + frame.s_reg]
                                mem64[stack + frame.cur_src_reg] = t0
                            end
                            t4 = 1
                        else
                            // Case 3: Body statement in imported module
                            t0 = -1
                            mem64[stack + frame.pending_align] = t0
                            t0 = mem64[stack + frame.s_mod]
                            t1 = 0      // open_unlbl = 0
                            if cur_ck <s 0 then
                                t1 = 1
                            else
                                if t0 ~= cur_mod then
                                    t1 = 1
                                else
                                    t3 = mem64[stack + frame.cur_src_reg]
                                    t5 = mem64[stack + frame.s_reg]
                                    if t3 <s 0 then
                                        mem64[stack + frame.cur_src_reg] = t5
                                        t4 = mem64[ctx + GC_CHUNKS]
                                        t3 = cur_ck
                                        t3 <<= 6
                                        t4 += t3
                                        mem64[t4 + CK_SRC_REG] = t5
                                    else
                                        if t5 >=s 0 then
                                            if t3 ~= t5 then
                                                t1 = 1
                                            end
                                        end
                                    end
                                end
                            end
                            if t1 ~= 0 then
                                a0 = ctx
                                a1 = cur_ck
                                a2 = idx
                                invoke close_chunk
                                t0 = mem64[stack + frame.stmts]
                                mem64[stack + frame.oca_stmts] = t0
                                mem64[stack + frame.oca_start] = idx
                                t0 = mem64[stack + frame.s_mod]
                                mem64[stack + frame.oca_mod] = t0
                                t0 = mem64[stack + frame.s_reg]
                                mem64[stack + frame.oca_src_reg] = t0
                                t0 = CKF_ROOT
                                mem64[stack + frame.oca_flags] = t0
                                t0 = mem64[stack + frame.reg_idx]
                                mem64[stack + frame.oca_reg_idx] = t0
                                t0 = 0
                                mem64[stack + frame.oca_has_lbl] = t0
                                a0 = ctx
                                addr_stack @a1, frame.oca_stmts
                                invoke open_chunk
                                cur_ck = r0
                                cur_mod = mem64[stack + frame.s_mod]
                                t0 = mem64[stack + frame.s_reg]
                                mem64[stack + frame.cur_src_reg] = t0
                            else
                                t4 = mem64[ctx + GC_CHUNKS]
                                t3 = cur_ck
                                t3 <<= 6
                                t4 += t3
                                t5 = mem64[t4 + CK_HAS_LBL]
                                if t5 == 0 then
                                    // Unlabeled imported payload -> conservatively mark root!
                                    t5 = mem64[t4 + CK_FLAGS]
                                    t5 |= CKF_ROOT
                                    mem64[t4 + CK_FLAGS] = t5
                                end
                            end
                            t4 = 1
                        end
                    end
                end

                if t4 ~= 0 then
                    // Map STMT_LABEL and STMT_ANCHOR symbols -> cur_ck
                    t0 = mem64[stmt_p + kyogre.SN_KIND]
                    t1 = 0
                    if t0 == 0 then
                        t1 = 1
                    else
                        if t0 == kyogre.STMT_ANCHOR then
                            t1 = 1
                        end
                    end
                    if t1 ~= 0 then
                        t0 = mem64[stmt_p + kyogre.SN_ARG1]
                        if t0 >=s 0 then
                            t3 = mem64[ctx + GC_SYM_CHUNK]
                            mem32[t3 + t0 * 4] = cur_ck:32
                        end
                    end
                end

                idx += 1
                t5 = mem64[stack + frame.stmt_len]
            end

            a0 = ctx
            a1 = cur_ck
            a2 = mem64[stack + frame.stmt_len]
            invoke close_chunk

            // Post-pass over stream chunks: mark stray align-only chunks as root & compute fall-through edges
            idx = mem64[stack + frame.first_chunk]
            cur_ck = mem64[ctx + GC_N_CHUNKS]
            cur_mod = mem64[ctx + GC_CHUNKS]
            while idx <s cur_ck do
                t0 = idx
                t0 <<= 6
                stmt_p = cur_mod
                stmt_p += t0            // Chunk* c
                t0 = mem64[stmt_p + CK_HAS_LBL]
                if t0 == 0 then
                    t1 = mem64[stmt_p + CK_FLAGS]
                    t1 |= CKF_ROOT
                    mem64[stmt_p + CK_FLAGS] = t1
                end
                t0 = idx
                t0 += 1
                if t0 <s cur_ck then
                    t1 = mem64[stmt_p + CK_MOD]
                    if t1 ~= 0 then     // root does not fall into imported emit
                        t3 = t0
                        t3 <<= 6
                        t3 += cur_mod   // Chunk* c+1
                        t4 = mem64[t3 + CK_MOD]
                        if t1 == t4 then
                            t1 = mem64[stmt_p + CK_SRC_REG]
                            t4 = mem64[t3 + CK_SRC_REG]
                            if t1 == t4 then
                                a0 = stmt_p
                                invoke chunk_falls_through
                                if r0 ~= 0 then
                                    t1 = mem64[stmt_p + CK_FLAGS]
                                    t1 |= CKF_FALLTHRU
                                    mem64[stmt_p + CK_FLAGS] = t1
                                end
                            end
                        end
                    end
                end
                idx += 1
            end
        end
        ret
    end

// chunk_falls_through(Chunk*) -> 1 if chunk can fall through to next chunk, else 0
chunk_falls_through:
    do
        let ck_in @ abi.arg0
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t4 @ abi.arg4
        let stmts @ abi.s0, start_i @ abi.s1, cur_i @ abi.s2, done @ abi.s3, res_v @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            stmts = mem64[ck_in + CK_STMTS]
            start_i = mem64[ck_in + CK_START]
            cur_i = mem64[ck_in + CK_END]
            done = 0
            res_v = 1                   // label-only chunk falls through!
            while done == 0 do
                if cur_i <=s start_i then
                    res_v = 1
                    done = 1
                else
                    cur_i -= 1
                    t0 = kyogre.SN_SIZE
                    t4 = cur_i
                    t4 *= t0
                    t4 += stmts
                    t0 = mem64[t4 + kyogre.SN_KIND]
                    if t0 ~= kyogre.STMT_ANCHOR then
                        if t0 ~= kyogre.STMT_ALIGN then
                            if t0 == kyogre.STMT_LABEL then
                                res_v = 1
                                done = 1
                            else
                                if t0 ~= kyogre.STMT_INSN then
                                    res_v = 0
                                    done = 1
                                else
                                    t0 = mem64[t4 + kyogre.SN_ARG1]
                                    a0 = mem64[t0] // XI_MNEM == 0 and AI_MNEM == 0
                                    invoke is_uncond_terminator
                                    if r0 == 0 then
                                        res_v = 1
                                    else
                                        res_v = 0
                                    end
                                    done = 1
                                end
                            end
                        end
                    end
                end
            end
            r0 = res_v
        end
        ret
    end

// is_uncond_terminator(mnem_cstr) -> 1 if unconditional control terminator, else 0
is_uncond_terminator:
    do
        let mnem_in @ abi.arg0
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let mnem @ abi.s0, tbl @ abi.s1, found @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            mnem = mnem_in
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                addr.near @tbl, gc_a64_terms
            else
                addr.near @tbl, gc_x86_terms
            end
            found = 0
            a1 = mem64[tbl]
            while a1 ~= 0 do
                tbl += 8
                a0 = mnem
                invoke sys.strcaseeq
                if r0 ~= 0 then
                    found = 1
                    a1 = 0
                else
                    a1 = mem64[tbl]
                end
            end
            r0 = found
        end
        ret
    end

align 8
gc_x86_terms:
    qword gc_t_ret, gc_t_retn, gc_t_retf, gc_t_iret, gc_t_iretq, gc_t_iretd, gc_t_jmp, gc_t_ud2, gc_t_hlt, 0
gc_a64_terms:
    qword gc_t_ret, gc_t_b, gc_t_br, gc_t_eret, gc_t_brk, gc_t_hlt, 0
gc_t_ret:   byte "ret", 0
gc_t_retn:  byte "retn", 0
gc_t_retf:  byte "retf", 0
gc_t_iret:  byte "iret", 0
gc_t_iretq: byte "iretq", 0
gc_t_iretd: byte "iretd", 0
gc_t_jmp:   byte "jmp", 0
gc_t_ud2:   byte "ud2", 0
gc_t_hlt:   byte "hlt", 0
gc_t_b:     byte "b", 0
gc_t_br:    byte "br", 0
gc_t_eret:  byte "eret", 0
gc_t_brk:   byte "brk", 0

// ============================================================================
// Reachability Marking & Expression Reference Traversal
// ============================================================================

align 4
// mark_chunk(ctx*, chunk_idx)
mark_chunk:
    do
        let ctx @ abi.arg0, ck_idx @ abi.arg1
        let n @ abi.arg2, ck @ abi.arg3, fl @ abi.arg4, wl @ abi.arg5
        let tail @ abi.t0
        if ck_idx >=s 0 then
            n = mem64[ctx + GC_N_CHUNKS]
            if ck_idx <s n then
                ck = mem64[ctx + GC_CHUNKS]
                tail = ck_idx
                tail <<= 6
                ck += tail
                fl = mem64[ck + CK_FLAGS]
                tail = fl
                tail &= CKF_ALIVE
                if tail == 0 then
                    fl |= CKF_ALIVE
                    mem64[ck + CK_FLAGS] = fl
                    wl = mem64[ctx + GC_WL]
                    tail = mem64[ctx + GC_WL_TAIL]
                    mem32[wl + tail * 4] = ck_idx:32
                    tail += 1
                    mem64[ctx + GC_WL_TAIL] = tail
                end
            end
        end
        ret
    end

// mark_sym(ctx*, sym_idx) — follows SYM_ALIAS chains, walks SYM_CONST exprs, marks label chunks
mark_sym:
    do
        let ctx_in @ abi.arg0, sid_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, sid @ abi.s1, hops @ abi.s2, done @ abi.s3, sym_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = ctx_in
            sid = sid_in
            hops = 0
            done = 0
            while done == 0 do
                if sid <s 0 then
                    done = 1
                else
                    t0 = mem64[state + kyogre.ST_SYM_LEN]
                    if sid >=s t0 then
                        done = 1
                    else
                        a0 = sid
                        invoke core.sym_ptr
                        sym_p = r0
                        t0 = mem64[sym_p + kyogre.SM_KIND]
                        if t0 == kyogre.SYM_ALIAS then
                            a0 = sid
                            invoke core.resolve_alias_sym
                            t1 = r0
                            if t1 <s 0 then
                                done = 1
                            else
                                sid = t1
                                hops += 1
                                if hops >u 64 then
                                    done = 1
                                end
                            end
                        else
                            if t0 == kyogre.SYM_CONST then
                                // Also mark anchor chunk if const captures `$`
                                t1 = mem64[ctx + GC_SYM_CHUNK]
                                a1 = smem32[t1 + sid * 4]
                                if a1 >=s 0 then
                                    a0 = ctx
                                    invoke mark_chunk
                                end
                                t1 = mem64[ctx + GC_CONST_VIS]
                                t0:32 = mem8[t1 + sid]
                                if t0:32 == 0 then
                                    t0 = 1
                                    mem8[t1 + sid] = t0:32
                                    a0 = ctx
                                    a1 = mem64[sym_p + kyogre.SM_ADDR] // Expr*
                                    a2 = mem64[sym_p + kyogre.SM_MOD]
                                    a3 = mem64[sym_p + kyogre.SM_PARENT]
                                    a4 = mem64[sym_p + kyogre.SM_REG_IDX]
                                    invoke walk_expr
                                end
                                done = 1
                            else
                                if t0 ~= kyogre.SYM_EXTERN then
                                    // SYM_LABEL / SYM_LOCAL_LABEL / SYM_PRIVATE_LABEL
                                    t1 = mem64[ctx + GC_SYM_CHUNK]
                                    a1 = smem32[t1 + sid * 4]
                                    if a1 >=s 0 then
                                        a0 = ctx
                                        invoke mark_chunk
                                    end
                                end
                                done = 1
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// walk_expr(ctx*, Expr*, mod_id, scope, src_reg)
walk_expr:
    do
        let ctx_in @ abi.arg0, expr_in @ abi.arg1, mod_in @ abi.arg2, scope_in @ abi.arg3, sreg_in @ abi.arg4
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, expr @ abi.s1, mod_id @ abi.s2, scope @ abi.s3, sreg @ abi.s4
        if expr_in == 0 then
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_p: u64, rp_arr: u64, rp_len: u64, rp_i: u64, rp_cur: u64, hit: u64), align 16
            ctx = ctx_in
            expr = expr_in
            mod_id = mod_in
            scope = scope_in
            sreg = sreg_in
            t0 = mem64[expr + kyogre.EX_KIND]

            if t0 == kyogre.EXPR_INT then
                // no refs
            else
                if t0 == kyogre.EXPR_DOLLAR then
                    // no refs
                else
                    if t0 == kyogre.EXPR_UNARY then
                        a0 = ctx
                        a1 = mem64[expr + kyogre.EX_A]
                        a2 = mod_id
                        a3 = scope
                        a4 = sreg
                        invoke walk_expr
                    else
                        if t0 == kyogre.EXPR_RELOC then
                            a0 = ctx
                            a1 = mem64[expr + kyogre.EX_A]
                            a2 = mod_id
                            a3 = scope
                            a4 = sreg
                            invoke walk_expr
                        else
                            if t0 == kyogre.EXPR_BINARY then
                                a0 = ctx
                                a1 = mem64[expr + kyogre.EX_A]
                                a2 = mod_id
                                a3 = scope
                                a4 = sreg
                                invoke walk_expr
                                a0 = ctx
                                a1 = mem64[expr + kyogre.EX_B]
                                a2 = mod_id
                                a3 = scope
                                a4 = sreg
                                invoke walk_expr
                            else
                                if t0 == kyogre.EXPR_PRIV_SYM then
                                    a0 = ctx
                                    a1 = mem64[expr + kyogre.EX_LO]
                                    invoke mark_sym
                                else
                                    if t0 == kyogre.EXPR_LOCAL then
                                        if scope >=s 0 then
                                            a0 = scope
                                            a1 = mem64[expr + kyogre.EX_B]
                                            invoke core.find_local_sym
                                            t1 = r0
                                            if t1 >=s 0 then
                                                a0 = ctx
                                                a1 = t1
                                                invoke mark_sym
                                            end
                                        end
                                    else
                                        if t0 == kyogre.EXPR_QUAL then
                                            a0 = mod_id
                                            a1 = mem64[expr + kyogre.EX_A]
                                            invoke core.find_mod_in_scope
                                            t1 = r0
                                            if t1 >=s 0 then
                                                a0 = t1
                                                a1 = mem64[expr + kyogre.EX_B]
                                                invoke core.find_ordinary_sym
                                                t1 = r0
                                                if t1 >=s 0 then
                                                    a0 = ctx
                                                    a1 = t1
                                                    invoke mark_sym
                                                end
                                            else
                                                a0 = mem64[expr + kyogre.EX_A]
                                                a1 = mem64[expr + kyogre.EX_B]
                                                invoke sys.str_join_dot
                                                a1 = r0
                                                a0 = mod_id
                                                invoke core.find_ordinary_sym
                                                t1 = r0
                                                if t1 >=s 0 then
                                                    a0 = ctx
                                                    a1 = t1
                                                    invoke mark_sym
                                                end
                                            end
                                        else
                                            // EXPR_SYM: check region param binding first, then module ordinary symbol
                                            t1 = 0
                                            mem64[stack + frame.hit] = t1
                                            if sreg >=s 0 then
                                                a0 = sreg
                                                invoke core.reg_ptr
                                                mem64[stack + frame.reg_p] = r0
                                                t0 = mem64[r0 + kyogre.RG_PARAM_LEN]
                                                if t0 ~= 0 then
                                                    mem64[stack + frame.rp_len] = t0
                                                    t1 = mem64[r0 + kyogre.RG_PARAMS]
                                                    mem64[stack + frame.rp_arr] = t1
                                                    t1 = 0
                                                    mem64[stack + frame.rp_i] = t1
                                                    while t1 <s t0 do
                                                        t0 = kyogre.RP_SIZE
                                                        a0 = t1
                                                        a0 *= t0
                                                        t0 = mem64[stack + frame.rp_arr]
                                                        a0 += t0
                                                        mem64[stack + frame.rp_cur] = a0
                                                        a0 = mem64[a0 + kyogre.RP_NAME]
                                                        a1 = mem64[expr + kyogre.EX_B]
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t0 = 1
                                                            mem64[stack + frame.hit] = t0
                                                            t0 = mem64[stack + frame.rp_cur]
                                                            a1 = mem64[t0 + kyogre.RP_ARG]
                                                            if a1 ~= 0 then
                                                                a0 = ctx
                                                                a2 = mem64[t0 + kyogre.RP_ARG_MOD]
                                                                a3 = mem64[t0 + kyogre.RP_ARG_SCOPE]
                                                                a4 = mem64[t0 + kyogre.RP_ARG_REGION]
                                                                invoke walk_expr
                                                            else
                                                                a0 = ctx
                                                                a1 = mem64[t0 + kyogre.RP_DEFAULT]
                                                                t1 = mem64[stack + frame.reg_p]
                                                                a2 = mem64[t1 + kyogre.RG_MOD]
                                                                a3 = -1
                                                                a4 = sreg
                                                                invoke walk_expr
                                                            end
                                                            t0 = mem64[stack + frame.rp_len]
                                                            t1 = t0 // break
                                                        else
                                                            t1 = mem64[stack + frame.rp_i]
                                                            t1 += 1
                                                            mem64[stack + frame.rp_i] = t1
                                                            t0 = mem64[stack + frame.rp_len]
                                                        end
                                                    end
                                                end
                                            end
                                            t0 = mem64[stack + frame.hit]
                                            if t0 == 0 then
                                                a0 = mod_id
                                                a1 = mem64[expr + kyogre.EX_B]
                                                invoke core.find_ordinary_sym
                                                t1 = r0
                                                if t1 >=s 0 then
                                                    a0 = ctx
                                                    a1 = t1
                                                    invoke mark_sym
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ret
    end

// scan_stmt_refs(ctx*, Stmt*) — walk all expressions referenced by an instruction or data directive
scan_stmt_refs:
    do
        let ctx_in @ abi.arg0, stmt_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, idx @ abi.s1, nops @ abi.s2, base @ abi.s3, op_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(mod_id: u64, scope: u64, src_reg: u64), align 16
            ctx = ctx_in
            t0 = mem64[stmt_in + kyogre.SN_MOD]
            mem64[stack + frame.mod_id] = t0
            t0 = mem64[stmt_in + kyogre.SN_SCOPE]
            mem64[stack + frame.scope] = t0
            t0 = mem64[stmt_in + kyogre.SN_SRC_REG]
            mem64[stack + frame.src_reg] = t0
            t0 = mem64[stmt_in + kyogre.SN_KIND]

            if t0 == kyogre.STMT_DATA then
                base = mem64[stmt_in + kyogre.SN_ARG2] // DataItem*
                nops = mem64[stmt_in + kyogre.SN_ARG3] // count
                idx = 0
                while idx <s nops do
                    t0 = kyogre.DI_SIZE
                    op_p = idx
                    op_p *= t0
                    op_p += base
                    t0 = mem64[op_p + kyogre.DI_KIND]
                    if t0 == 0 then     // expression item (not string literal)
                        a0 = ctx
                        a1 = mem64[op_p + kyogre.DI_PTR]
                        a2 = mem64[stack + frame.mod_id]
                        a3 = mem64[stack + frame.scope]
                        a4 = mem64[stack + frame.src_reg]
                        invoke walk_expr
                    end
                    idx += 1
                end
            else
                if t0 == kyogre.STMT_INSN then
                    t0 = mem64[state + kyogre.ST_ARCH]
                    if t0 == kyogre.ARCH_AARCH64 then
                        // AArch64 instruction operands
                        base = mem64[stmt_in + kyogre.SN_ARG1] // A64Insn*
                        nops = mem64[base + a64_enc.AI_NOPS]
                        idx = 0
                        while idx <s nops do
                            t0 = a64_enc.AO_SIZE
                            op_p = idx
                            op_p *= t0
                            op_p += base
                            op_p += a64_enc.AI_OPS // A64Op*
                            t0 = mem64[op_p + a64_enc.AO_KIND]
                            if t0 == a64_enc.AOP_IMM then
                                a0 = ctx
                                a1 = mem64[op_p + a64_enc.AO_E]
                                a2 = mem64[stack + frame.mod_id]
                                a3 = mem64[stack + frame.scope]
                                a4 = mem64[stack + frame.src_reg]
                                invoke walk_expr
                            else
                                if t0 == a64_enc.AOP_MOD then
                                    a1 = mem64[op_p + a64_enc.AO_B]
                                    if a1 ~= 0 then
                                        a0 = ctx
                                        a2 = mem64[stack + frame.mod_id]
                                        a3 = mem64[stack + frame.scope]
                                        a4 = mem64[stack + frame.src_reg]
                                        invoke walk_expr
                                    end
                                else
                                    if t0 == a64_enc.AOP_MEM then
                                        t1 = mem64[op_p + a64_enc.AO_A] // mem mode
                                        if t1 <=s a64_enc.AMEM_POST then
                                            a1 = mem64[op_p + a64_enc.AO_E]
                                            if a1 ~= 0 then
                                                a0 = ctx
                                                a2 = mem64[stack + frame.mod_id]
                                                a3 = mem64[stack + frame.scope]
                                                a4 = mem64[stack + frame.src_reg]
                                                invoke walk_expr
                                            end
                                        else
                                            if t1 == a64_enc.AMEM_REG then
                                                a1 = mem64[op_p + a64_enc.AO_G]
                                                if a1 ~= 0 then
                                                    a0 = ctx
                                                    a2 = mem64[stack + frame.mod_id]
                                                    a3 = mem64[stack + frame.scope]
                                                    a4 = mem64[stack + frame.src_reg]
                                                    invoke walk_expr
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    else
                        // x86 instruction operands
                        base = mem64[stmt_in + kyogre.SN_ARG1] // X86Insn*
                        nops = mem64[base + x86_enc.XI_NOPS]
                        idx = 0
                        while idx <s nops do
                            t0 = x86_enc.XO_SIZE
                            op_p = idx
                            op_p *= t0
                            op_p += base
                            op_p += x86_enc.XI_OPS // X86Op*
                            t0 = mem64[op_p + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                a0 = ctx
                                a1 = mem64[op_p + x86_enc.XO_BASE_CLS]
                                a2 = mem64[stack + frame.mod_id]
                                a3 = mem64[stack + frame.scope]
                                a4 = mem64[stack + frame.src_reg]
                                invoke walk_expr
                            else
                                if t0 == x86_enc.XOP_MEM then
                                    a1 = mem64[op_p + x86_enc.XO_DISP]
                                    if a1 ~= 0 then
                                        a0 = ctx
                                        a2 = mem64[stack + frame.mod_id]
                                        a3 = mem64[stack + frame.scope]
                                        a4 = mem64[stack + frame.src_reg]
                                        invoke walk_expr
                                    end
                                else
                                    if t0 == x86_enc.XOP_FAR_PTR then
                                        a0 = ctx
                                        a1 = mem64[op_p + x86_enc.XO_BASE_CLS]
                                        a2 = mem64[stack + frame.mod_id]
                                        a3 = mem64[stack + frame.scope]
                                        a4 = mem64[stack + frame.src_reg]
                                        invoke walk_expr
                                        a0 = ctx
                                        a1 = mem64[op_p + x86_enc.XO_BASE_NUM]
                                        a2 = mem64[stack + frame.mod_id]
                                        a3 = mem64[stack + frame.scope]
                                        a4 = mem64[stack + frame.src_reg]
                                        invoke walk_expr
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end

// assert_owner_stmt(stmts, old_len, mod_idx, stmt_pos) -> owning stmt idx in [0, old_len) or -1
// A region-placed assert recorded at statement boundary `stmt_pos` belongs to its preceding statement
// `stmt_pos - 1` when that statement is in the same module (e.g. `assert $ - tbl == 256` after a table
// or routine), otherwise to `stmt_pos` when leading a module's emitted region.
assert_owner_stmt:
    do
        let stmts @ abi.arg0, old_len @ abi.arg1, mod_idx @ abi.arg2, pos @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, res @ abi.ret0
        if pos >s 0 then
            if pos <=s old_len then
                t0 = pos
                t0 -= 1
                t1 = kyogre.SN_SIZE
                t0 *= t1
                t0 += stmts
                t1 = mem64[t0 + kyogre.SN_MOD]
                if t1 == mod_idx then
                    res = pos
                    res -= 1
                    ret
                end
            end
        end
        if pos >=s 0 then
            if pos <s old_len then
                t0 = pos
                t1 = kyogre.SN_SIZE
                t0 *= t1
                t0 += stmts
                t1 = mem64[t0 + kyogre.SN_MOD]
                if t1 == mod_idx then
                    res = pos
                    ret
                end
            end
        end
        res = -1
        ret
    end

// seed_root_asserts(ctx*, AssertCheck*, count) — walk root (mod==0) & unplaced (stmt<0) asserts as GC roots
seed_root_asserts:
    do
        let ctx_in @ abi.arg0, arr_in @ abi.arg1, cnt_in @ abi.arg2
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, arr @ abi.s1, cnt @ abi.s2, idx @ abi.s3, cur @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            ctx = ctx_in
            arr = arr_in
            cnt = cnt_in
            idx = 0
            while idx <s cnt do
                cur = idx
                cur <<= 6               // AS_SIZE == 64
                cur += arr
                t0 = mem64[cur + kyogre.AS_MOD]
                t1 = 0
                if t0 == 0 then
                    t1 = 1
                else
                    t0 = mem64[cur + kyogre.AS_STMT]
                    if t0 <s 0 then
                        t1 = 1
                    end
                end
                if t1 ~= 0 then
                    a0 = ctx
                    a1 = mem64[cur + kyogre.AS_LHS]
                    a2 = mem64[cur + kyogre.AS_MOD]
                    a3 = mem64[cur + kyogre.AS_SCOPE]
                    a4 = -1
                    invoke walk_expr
                    a0 = ctx
                    a1 = mem64[cur + kyogre.AS_RHS]
                    a2 = mem64[cur + kyogre.AS_MOD]
                    a3 = mem64[cur + kyogre.AS_SCOPE]
                    a4 = -1
                    invoke walk_expr
                end
                idx += 1
            end
        end
        ret
    end

// scan_chunk_asserts(ctx*, Chunk*) — walk imported asserts owned by this live chunk
scan_chunk_asserts:
    do
        let ctx_in @ abi.arg0, ck_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, ck @ abi.s1, arr @ abi.s2, cnt @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ck_start: u64, ck_end: u64, cur_as: u64, stmts: u64, slen: u64), align 16
            ctx = ctx_in
            ck = ck_in
            t0 = mem64[ck + CK_REG_IDX]
            if t0 >=s 0 then
                a0 = t0
                invoke core.reg_ptr
                arr = mem64[r0 + kyogre.RG_ASSERTS]
                cnt = mem64[r0 + kyogre.RG_ASRT_LEN]
                t0 = mem64[r0 + kyogre.RG_STMTS]
                mem64[stack + frame.stmts] = t0
                t0 = mem64[r0 + kyogre.RG_STMT_LEN]
                mem64[stack + frame.slen] = t0
            else
                arr = mem64[state + kyogre.ST_ASSERTS]
                cnt = mem64[state + kyogre.ST_ASSERT_LEN]
                t0 = mem64[state + kyogre.ST_STMTS]
                mem64[stack + frame.stmts] = t0
                t0 = mem64[state + kyogre.ST_STMT_LEN]
                mem64[stack + frame.slen] = t0
            end
            t0 = mem64[ck + CK_START]
            mem64[stack + frame.ck_start] = t0
            t0 = mem64[ck + CK_END]
            mem64[stack + frame.ck_end] = t0
            idx = 0
            while idx <s cnt do
                t0 = idx
                t0 <<= 6
                t0 += arr
                t1 = mem64[t0 + kyogre.AS_MOD]
                a2 = mem64[ck + CK_MOD]
                if t1 == a2 then
                    a3 = mem64[t0 + kyogre.AS_STMT]
                    if a3 >=s 0 then
                        mem64[stack + frame.cur_as] = t0
                        a0 = mem64[stack + frame.stmts]
                        a1 = mem64[stack + frame.slen]
                        invoke assert_owner_stmt
                        t0 = mem64[stack + frame.ck_start]
                        if r0 >=s t0 then
                            t0 = mem64[stack + frame.ck_end]
                            if r0 <s t0 then
                                t0 = mem64[stack + frame.cur_as]
                                a0 = ctx
                                a1 = mem64[t0 + kyogre.AS_LHS]
                                a2 = mem64[t0 + kyogre.AS_MOD]
                                a3 = mem64[t0 + kyogre.AS_SCOPE]
                                a4 = mem64[ck + CK_SRC_REG]
                                invoke walk_expr
                                t0 = mem64[stack + frame.cur_as]
                                a0 = ctx
                                a1 = mem64[t0 + kyogre.AS_RHS]
                                a2 = mem64[t0 + kyogre.AS_MOD]
                                a3 = mem64[t0 + kyogre.AS_SCOPE]
                                a4 = mem64[ck + CK_SRC_REG]
                                invoke walk_expr
                            end
                        end
                    end
                end
                idx += 1
            end
        end
        ret
    end

// ============================================================================
// In-Place Stream Compaction & Metadata Remapping
// ============================================================================

// compact_stream(ctx*, reg_idx; -1 for raw ST_STMTS, >=0 for elf64-obj RegRec)
compact_stream:
    do
        let ctx_in @ abi.arg0, ridx_in @ abi.arg1
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0
        let ctx @ abi.s0, stmts @ abi.s1, dst @ abi.s2, cur_i @ abi.s3, end_i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(reg_idx: u64, reg_ptr: u64, old_to_new: u64, prefix_live: u64, old_len: u64, c_idx: u64, n_chunks: u64), align 16
            ctx = ctx_in
            mem64[stack + frame.reg_idx] = ridx_in
            if ridx_in >=s 0 then
                a0 = ridx_in
                invoke core.reg_ptr
                mem64[stack + frame.reg_ptr] = r0
                stmts = mem64[r0 + kyogre.RG_STMTS]
                t0 = mem64[r0 + kyogre.RG_STMT_LEN]
            else
                t1 = 0
                mem64[stack + frame.reg_ptr] = t1
                stmts = mem64[state + kyogre.ST_STMTS]
                t0 = mem64[state + kyogre.ST_STMT_LEN]
            end
            mem64[stack + frame.old_len] = t0

            if t0 ~= 0 then
                a0 = t0
                a0 <<= 3                // i64[old_len]
                invoke sys.alloc
                mem64[stack + frame.old_to_new] = r0
                t0 = 0
                t1 = -1
                a1 = mem64[stack + frame.old_len]
                while t0 <s a1 do
                    mem64[r0 + t0 * 8] = t1
                    t0 += 1
                end

                // Pass 1: build old_to_new[0..old_len) before mutating stmts[] in place
                dst = 0
                t0 = 0
                mem64[stack + frame.c_idx] = t0
                t1 = mem64[ctx + GC_N_CHUNKS]
                mem64[stack + frame.n_chunks] = t1
                while t0 <s t1 do
                    a0 = mem64[ctx + GC_CHUNKS]
                    a1 = t0
                    a1 <<= 6
                    a0 += a1            // Chunk*
                    a1 = mem64[a0 + CK_REG_IDX]
                    a2 = mem64[stack + frame.reg_idx]
                    if a1 == a2 then
                        a3 = mem64[a0 + CK_FLAGS]
                        a3 &= CKF_ALIVE
                        if a3 ~= 0 then
                            cur_i = mem64[a0 + CK_START]
                            end_i = mem64[a0 + CK_END]
                            a4 = mem64[stack + frame.old_to_new]
                            while cur_i <s end_i do
                                mem64[a4 + cur_i * 8] = dst
                                dst += 1
                                cur_i += 1
                            end
                        end
                    end
                    t0 = mem64[stack + frame.c_idx]
                    t0 += 1
                    mem64[stack + frame.c_idx] = t0
                    t1 = mem64[stack + frame.n_chunks]
                end

                // Build monotonic prefix_live[0..old_len] = count of live stmts strictly before k
                a0 = mem64[stack + frame.old_len]
                a0 += 1
                a0 <<= 3
                invoke sys.alloc
                mem64[stack + frame.prefix_live] = r0
                t0 = 0
                mem64[r0] = t0
                cur_i = 0               // running live count
                end_i = 0               // index 0..old_len-1
                a1 = mem64[stack + frame.old_len]
                a2 = mem64[stack + frame.old_to_new]
                while end_i <s a1 do
                    t0 = mem64[a2 + end_i * 8]
                    if t0 >=s 0 then
                        cur_i += 1
                    end
                    end_i += 1
                    mem64[r0 + end_i * 8] = cur_i
                end

                // Remap asserts BEFORE in-place statement compaction overwrites stmts[i].SN_MOD!
                cur_i = mem64[stack + frame.reg_ptr]
                if cur_i == 0 then
                    a0 = mem64[state + kyogre.ST_ASSERTS]
                    a1 = mem64[state + kyogre.ST_ASSERT_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.prefix_live]
                    a4 = stmts
                    a5 = mem64[stack + frame.old_len]
                    invoke remap_asserts
                    mem64[state + kyogre.ST_ASSERT_LEN] = r0
                else
                    a0 = mem64[cur_i + kyogre.RG_ASSERTS]
                    a1 = mem64[cur_i + kyogre.RG_ASRT_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.prefix_live]
                    a4 = stmts
                    a5 = mem64[stack + frame.old_len]
                    invoke remap_asserts
                    mem64[cur_i + kyogre.RG_ASRT_LEN] = r0
                end

                // Pass 2: compact statements in place & clear pruned label defs
                dst = 0
                t0 = 0
                mem64[stack + frame.c_idx] = t0
                t1 = mem64[stack + frame.n_chunks]
                while t0 <s t1 do
                    a0 = mem64[ctx + GC_CHUNKS]
                    a1 = t0
                    a1 <<= 6
                    a0 += a1            // Chunk*
                    a1 = mem64[a0 + CK_REG_IDX]
                    a2 = mem64[stack + frame.reg_idx]
                    if a1 == a2 then
                        a3 = mem64[a0 + CK_FLAGS]
                        cur_i = mem64[a0 + CK_START]
                        end_i = mem64[a0 + CK_END]
                        a3 &= CKF_ALIVE
                        if a3 ~= 0 then
                            // Live chunk: compact statements [start .. end) -> dst
                            while cur_i <s end_i do
                                a1 = kyogre.SN_SIZE
                                a2 = cur_i
                                a2 *= a1
                                a2 += stmts     // src Stmt*
                                a3 = dst
                                a3 *= a1
                                a3 += stmts     // dst Stmt*
                                if dst ~= cur_i then
                                    // Copy SN_SIZE (120 bytes = 15 qwords) in ascending order
                                    a4 = 0
                                    while a4 <s kyogre.SN_SIZE do
                                        a5 = mem64[a2 + a4]
                                        mem64[a3 + a4] = a5
                                        a4 += 8
                                    end
                                end
                                // If STMT_ANCHOR with valid sym_idx, update sym->SM_ADDR_DEF = dst
                                a4 = mem64[a3 + kyogre.SN_KIND]
                                if a4 == kyogre.STMT_ANCHOR then
                                    a0 = mem64[a3 + kyogre.SN_ARG1]
                                    if a0 >=s 0 then
                                        invoke core.sym_ptr
                                        mem64[r0 + kyogre.SM_ADDR_DEF] = dst
                                    end
                                end
                                dst += 1
                                cur_i += 1
                            end
                        else
                            // Dead chunk: count removed statements & clear SM_ADDR_DEF / SM_REG_IDX on pruned labels
                            a0 = end_i
                            a0 -= cur_i
                            a1 = mem64[state + kyogre.ST_GC_STMTS_RM]
                            a1 += a0
                            mem64[state + kyogre.ST_GC_STMTS_RM] = a1
                            while cur_i <s end_i do
                                a1 = kyogre.SN_SIZE
                                a2 = cur_i
                                a2 *= a1
                                a2 += stmts
                                a3 = mem64[a2 + kyogre.SN_KIND]
                                if a3 == 0 then // STMT_LABEL == 0
                                    a0 = mem64[a2 + kyogre.SN_ARG1]
                                    if a0 >=s 0 then
                                        invoke core.sym_ptr
                                        a1 = 0
                                        mem64[r0 + kyogre.SM_ADDR_DEF] = a1
                                        a1 = -1
                                        mem64[r0 + kyogre.SM_REG_IDX] = a1
                                    end
                                end
                                cur_i += 1
                            end
                        end
                    end
                    t0 = mem64[stack + frame.c_idx]
                    t0 += 1
                    mem64[stack + frame.c_idx] = t0
                    t1 = mem64[stack + frame.n_chunks]
                end

                cur_i = mem64[stack + frame.reg_ptr]
                if cur_i == 0 then
                    mem64[state + kyogre.ST_STMT_LEN] = dst
                    a0 = mem64[state + kyogre.ST_MCASES]
                    a1 = mem64[state + kyogre.ST_MCASE_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.old_len]
                    invoke remap_mcases
                    mem64[state + kyogre.ST_MCASE_LEN] = r0

                    a0 = mem64[state + kyogre.ST_MARMS]
                    a1 = mem64[state + kyogre.ST_MARM_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.old_len]
                    invoke remap_marms
                    mem64[state + kyogre.ST_MARM_LEN] = r0
                else
                    mem64[cur_i + kyogre.RG_STMT_LEN] = dst
                    a0 = mem64[cur_i + kyogre.RG_MCASES]
                    a1 = mem64[cur_i + kyogre.RG_MCASE_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.old_len]
                    invoke remap_mcases
                    mem64[cur_i + kyogre.RG_MCASE_LEN] = r0

                    a0 = mem64[cur_i + kyogre.RG_MARMS]
                    a1 = mem64[cur_i + kyogre.RG_MARM_LEN]
                    a2 = mem64[stack + frame.old_to_new]
                    a3 = mem64[stack + frame.old_len]
                    invoke remap_marms
                    mem64[cur_i + kyogre.RG_MARM_LEN] = r0
                end
            end
        end
        ret
    end

// remap_mcases(arr, len, old_to_new, old_len) -> new_len
// Replaces 8 non-SP ldp/stp pairs with ascending single 64-bit accesses over disjoint 64B elements (dst < i).
remap_mcases:
    do
        let arr @ abi.arg0, len @ abi.arg1, o2n @ abi.arg2, old_len @ abi.arg3
        let idx @ abi.arg4, dst @ abi.arg5
        let src_p @ abi.t0, val @ abi.t1
        let res @ abi.ret0
        let dst_p @ abi.s0, off @ abi.s1
        assert_distinct res, dst
        frame save abi.s0, abi.s1
            idx = 0
            dst = 0
            while idx <s len do
                src_p = idx
                src_p <<= 6             // MC_SIZE == 64
                src_p += arr
                val = mem64[src_p + kyogre.MC_STMT_IDX]
                off = 1                 // keep = 1
                if val <s old_len then
                    val = mem64[o2n + val * 8]
                    if val <s 0 then
                        off = 0         // dropped!
                    else
                        mem64[src_p + kyogre.MC_STMT_IDX] = val
                    end
                end
                if off ~= 0 then
                    if dst ~= idx then
                        dst_p = dst
                        dst_p <<= 6
                        dst_p += arr
                        off = 0
                        while off <s 64 do
                            val = mem64[src_p + off]
                            mem64[dst_p + off] = val
                            off += 8
                        end
                    end
                    dst += 1
                end
                idx += 1
            end
            res = dst
        end
        ret
    end

// remap_asserts(arr, len, old_to_new, prefix_live, stmts, old_len) -> new_len
// Drops imported asserts owned by pruned chunks; remaps surviving asserts via monotonic prefix_live[k].
remap_asserts:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let arr @ abi.s0, len @ abi.s1, idx @ abi.s2, dst @ abi.s3, src_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(o2n: u64, pfx: u64, stmts: u64, old_len: u64, keep: u64, dst_p: u64), align 16
            arr = a0
            len = a1
            mem64[stack + frame.o2n] = a2
            mem64[stack + frame.pfx] = a3
            mem64[stack + frame.stmts] = a4
            mem64[stack + frame.old_len] = a5
            idx = 0
            dst = 0
            while idx <s len do
                src_p = idx
                src_p <<= 6             // AS_SIZE == 64
                src_p += arr
                t0 = 1
                mem64[stack + frame.keep] = t0
                a3 = mem64[src_p + kyogre.AS_STMT]
                if a3 >=s 0 then
                    a2 = mem64[src_p + kyogre.AS_MOD]
                    if a2 ~= 0 then
                        a0 = mem64[stack + frame.stmts]
                        a1 = mem64[stack + frame.old_len]
                        invoke assert_owner_stmt
                        if r0 >=s 0 then
                            t0 = mem64[stack + frame.o2n]
                            t1 = mem64[t0 + r0 * 8]
                            if t1 <s 0 then
                                t0 = 0
                                mem64[stack + frame.keep] = t0
                            end
                        end
                    end
                    t0 = mem64[stack + frame.keep]
                    if t0 ~= 0 then
                        t0 = mem64[src_p + kyogre.AS_STMT]
                        t1 = mem64[stack + frame.old_len]
                        if t0 >s t1 then
                            t0 = t1
                        end
                        a0 = mem64[stack + frame.pfx]
                        t1 = mem64[a0 + t0 * 8]
                        mem64[src_p + kyogre.AS_STMT] = t1
                    end
                end
                t0 = mem64[stack + frame.keep]
                if t0 ~= 0 then
                    if dst ~= idx then
                        t0 = dst
                        t0 <<= 6
                        t0 += arr
                        mem64[stack + frame.dst_p] = t0
                        a0 = 0
                        while a0 <s 64 do
                            t1 = mem64[src_p + a0]
                            a1 = mem64[stack + frame.dst_p]
                            mem64[a1 + a0] = t1
                            a0 += 8
                        end
                    end
                    dst += 1
                end
                idx += 1
            end
            r0 = dst
        end
        ret
    end

// remap_marms(arr, len, old_to_new, old_len) -> new_len
// Replaces 8 non-SP ldp/stp pairs with ascending single 64-bit accesses over disjoint 64B elements (dst < i).
remap_marms:
    do
        let arr @ abi.arg0, len @ abi.arg1, o2n @ abi.arg2, old_len @ abi.arg3
        let idx @ abi.arg4, dst @ abi.arg5
        let src_p @ abi.t0, val @ abi.t1
        let res @ abi.ret0
        let dst_p @ abi.s0, off @ abi.s1
        assert_distinct res, dst
        frame save abi.s0, abi.s1
            idx = 0
            dst = 0
            while idx <s len do
                src_p = idx
                src_p <<= 6             // MAM_SIZE == 64
                src_p += arr
                off = 0                 // keep = 0
                val = mem64[src_p + kyogre.MAM_CMP_START]
                if val <s old_len then
                    val = mem64[o2n + val * 8]
                    if val >=s 0 then
                        mem64[src_p + kyogre.MAM_CMP_START] = val
                        val = mem64[src_p + kyogre.MAM_BODY_START]
                        if val <s old_len then
                            val = mem64[o2n + val * 8]
                            if val >=s 0 then
                                mem64[src_p + kyogre.MAM_BODY_START] = val
                                val = mem64[src_p + kyogre.MAM_BODY_END]
                                if val >s 0 then
                                    val -= 1
                                    if val <s old_len then
                                        val = mem64[o2n + val * 8]
                                        if val >=s 0 then
                                            val += 1
                                            mem64[src_p + kyogre.MAM_BODY_END] = val
                                            off = 1
                                            val = mem64[src_p + kyogre.MAM_HAS_EXIT]
                                            if val ~= 0 then
                                                val = mem64[src_p + kyogre.MAM_EXIT_IDX]
                                                if val <s old_len then
                                                    val = mem64[o2n + val * 8]
                                                    if val >=s 0 then
                                                        mem64[src_p + kyogre.MAM_EXIT_IDX] = val
                                                    else
                                                        val = 0
                                                        mem64[src_p + kyogre.MAM_HAS_EXIT] = val
                                                    end
                                                else
                                                    val = 0
                                                    mem64[src_p + kyogre.MAM_HAS_EXIT] = val
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                if off ~= 0 then
                    if dst ~= idx then
                        dst_p = dst
                        dst_p <<= 6
                        dst_p += arr
                        off = 0
                        while off <s 64 do
                            val = mem64[src_p + off]
                            mem64[dst_p + off] = val
                            off += 8
                        end
                    end
                    dst += 1
                end
                idx += 1
            end
            res = dst
        end
        ret
    end
