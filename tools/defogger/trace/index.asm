// tools/defogger/trace/index.asm — Layer 2: KIDX sidecar index builder & query engine
// Dependencies: event.asm, format.asm, io.asm, crc.asm, reader.asm (zero OS calls)
// Regions: text

import "defogger/api/event.asm" as ev
import "defogger/trace/format.asm" as fmt
import "defogger/trace/io.asm" as io
import "defogger/trace/crc.asm" as crc
import "defogger/trace/reader.asm" as rdr

if_arch x86
    bits 64
end

KIDX_MAX_L0_BUCKETS = 32768
KIDX_MAX_LOD_LEVELS = 8
KIDX_DEDUP_SLOTS    = 2048      // Power-of-2 per-chunk posting dedup hash table

struct KidxReader
    mem_base:        u64        // loaded KIDX image in caller buffer
    mem_size:        u64
    chunk_dir:       u64        // ptr to KidxChunkEntry[chunk_count]
    pc_posts:        u64        // ptr to KidxPosting[pc_post_count]
    addr_posts:      u64        // ptr to KidxPosting[addr_post_count]
    lod_levels:      u64        // ptr to KidxLodLevel[lod_level_count]
    ktr_file_size:   u64
    total_events:    u64
    tick_min:        u64
    tick_max:        u64
    chunk_count:     u32
    pc_post_count:   u32
    addr_post_count: u32
    lod_level_count: u32
    ktr_header_crc:  u32
    version:         u32
end
assert KidxReader.SIZE == 104

struct KidxPos
    chunk_id: u64
    ev_idx:   u64
end
assert KidxPos.SIZE == 16

struct KidxQuery
    start_chunk: u64
    start_ev:    u64
    pc_min:      u64
    pc_max:      u64
    addr_min:    u64
    addr_max:    u64
    kind_filter: u32
    addr_space:  u32
    flags:       u32            // bit 0: require EVID_MEM_WRITE
    reserved:    u32
end
assert KidxQuery.SIZE == 64

struct KidxLastWriteReq
    addr_space:   u32
    reserved:     u32
    target_addr:  u64
    before_chunk: u64
    before_ev:    u64
end
assert KidxLastWriteReq.SIZE == 32

struct KidxPager
    io_vtable:       u64
    io_ctx:          u64
    win_buf:         u64
    win_cap:         u64
    win_file_off:    u64
    win_valid_len:   u64
    file_size:       u64
    chunk_dir_off:   u64
    pc_post_off:     u64
    addr_post_off:   u64
    lod_dir_off:     u64
    total_events:    u64
    tick_min:        u64
    tick_max:        u64
    pages_loaded:    u64
    chunk_count:     u32
    pc_post_count:   u32
    addr_post_count: u32
    lod_level_count: u16
    version:         u16
end
assert KidxPager.SIZE == 136

if_arch x86_64
    contract kidx_sift_down
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rsi, r8..r11, flags
        stack_max 0
        stack_net 0
    end
    contract kidx_sort_postings
        inputs    rdi, rsi
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
    contract build
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 1200
        stack_net 0
    end
    contract open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract seek_time
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract seek_pos
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract find_next
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 664
        stack_net 0
    end
    contract find_prev
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 640
        stack_net 0
    end
    contract last_write
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 664
        stack_net 0
    end
    contract lod_query
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 128
        stack_net 0
    end
    contract pager_open
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 256
        stack_net 0
    end
    contract pager_read
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 160
        stack_net 0
    end
    contract pager_seek_time
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract pager_seek_pos
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 384
        stack_net 0
    end
    contract kidx_scan_chunk_find_next
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract kidx_scan_chunk_last_write
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 560
        stack_net 0
    end
    contract pager_find_next
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 664
        stack_net 0
    end
    contract pager_last_write
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 680
        stack_net 0
    end
end

region text, align=16
if_arch x86_64
    // ---- Internal helper: max-heap sift-down on KidxPosting[0..heap_end) ----
    // kidx_sift_down(rdi=KidxPosting* arr, rsi=u64 root, rdx=u64 heap_end)
    // Order: (key ASC, chunk_id ASC, flags ASC)
    kidx_sift_down:
    .sd_loop:
        lea r10, [rsi * 2 + 1]          // left = 2*root + 1
        cmp r10, rdx
        jae .sd_ret
        mov r11, rsi                    // largest = root
        // Compare arr[left] > arr[largest]
        mov r8, r10
        shl r8, 4
        mov r9, r11
        shl r9, 4
        mov rax, qword [rdi + r8 + 0]
        cmp rax, qword [rdi + r9 + 0]
        ja .sd_left_gt
        jb .sd_chk_right
        mov eax, dword [rdi + r8 + 8]
        cmp eax, dword [rdi + r9 + 8]
        ja .sd_left_gt
        jb .sd_chk_right
        mov eax, dword [rdi + r8 + 12]
        cmp eax, dword [rdi + r9 + 12]
        jbe .sd_chk_right
    .sd_left_gt:
        mov r11, r10
    .sd_chk_right:
        inc r10                         // right = left + 1
        cmp r10, rdx
        jae .sd_swap_chk
        mov r8, r10
        shl r8, 4
        mov r9, r11
        shl r9, 4
        mov rax, qword [rdi + r8 + 0]
        cmp rax, qword [rdi + r9 + 0]
        ja .sd_right_gt
        jb .sd_swap_chk
        mov eax, dword [rdi + r8 + 8]
        cmp eax, dword [rdi + r9 + 8]
        ja .sd_right_gt
        jb .sd_swap_chk
        mov eax, dword [rdi + r8 + 12]
        cmp eax, dword [rdi + r9 + 12]
        jbe .sd_swap_chk
    .sd_right_gt:
        mov r11, r10
    .sd_swap_chk:
        cmp r11, rsi
        je .sd_ret
        mov r8, rsi
        shl r8, 4
        mov r9, r11
        shl r9, 4
        mov rax, qword [rdi + r8 + 0]
        mov rcx, qword [rdi + r9 + 0]
        mov qword [rdi + r8 + 0], rcx
        mov qword [rdi + r9 + 0], rax
        mov rax, qword [rdi + r8 + 8]
        mov rcx, qword [rdi + r9 + 8]
        mov qword [rdi + r8 + 8], rcx
        mov qword [rdi + r9 + 8], rax
        mov rsi, r11
        jmp .sd_loop
    .sd_ret:
        ret

    // ---- Internal helper: iterative deterministic heapsort on KidxPosting[n] ----
    // kidx_sort_postings(rdi=KidxPosting* arr, rsi=u64 count)
    // Order: (key ASC, chunk_id ASC, flags ASC)
    kidx_sort_postings:
        push rbx
        push r12
        push r13
        cmp rsi, 2
        jb .sp_done

        mov rbx, rdi                    // arr
        mov r13, rsi                    // count

        // Build max-heap: i = count/2 down to 1 (using i-1 as root)
        mov r12, r13
        shr r12, 1                      // start = count / 2
    .sp_build:
        test r12, r12
        jz .sp_extract
        dec r12
        mov rdi, rbx
        mov rsi, r12                    // root
        mov rdx, r13                    // heap_end = count
        call kidx_sift_down
        jmp .sp_build

    .sp_extract:
        dec r13
        jz .sp_done
        // Swap arr[0] and arr[r13]
        mov r8, r13
        shl r8, 4
        mov rax, qword [rbx + 0]
        mov rcx, qword [rbx + r8 + 0]
        mov qword [rbx + 0], rcx
        mov qword [rbx + r8 + 0], rax
        mov rax, qword [rbx + 8]
        mov rcx, qword [rbx + r8 + 8]
        mov qword [rbx + 8], rcx
        mov qword [rbx + r8 + 8], rax

        mov rdi, rbx
        xor esi, esi                    // root = 0
        mov rdx, r13                    // heap_end = r13
        call kidx_sift_down
        jmp .sp_extract

    .sp_done:
        pop r13
        pop r12
        pop rbx
        ret

    // ---- build ----
    // build(rdi=KtrReader*, rsi=kidx_io_vtable, rdx=kidx_io_ctx, rcx=work_buf, r8=work_cap, r9=ev_scratch) -> rax=KTR_OK or err
    // work_buf layout (carved dynamically from work_buf[0..work_cap)):
    //   1. dedup_pc_keys  : 2048 * 8 = 16384B (key) + 2048 * 4 = 8192B (epoch tag)
    //   2. dedup_addr_keys: 2048 * 8 = 16384B (key) + 2048 * 4 = 8192B (epoch tag) + 2048 * 4 = 8192B (posting idx)
    //   3. chunk_dir      : chunk_count * 64B
    //   4. lod_l0_buckets : l0_count * 64B (plus higher levels ~ l0_count/3 * 64B)
    //   5. pc_postings    : half of remaining work_buf
    //   6. addr_postings  : other half of remaining work_buf
    build:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 576
        // Stack locals:
        // [rsp+0]   = KtrReader*
        // [rsp+8]   = kidx_io_vtable
        // [rsp+16]  = kidx_io_ctx
        // [rsp+24]  = work_buf
        // [rsp+32]  = work_cap
        // [rsp+40]  = ev_scratch
        // [rsp+48]  = chunk_count
        // [rsp+56]  = total_events
        // [rsp+64]  = global_tick_min
        // [rsp+72]  = global_tick_max
        // [rsp+80]  = lod_base_shift
        // [rsp+88]  = lod_base_dt
        // [rsp+96]  = lod_l0_count
        // [rsp+104] = chunk_dir_ptr
        // [rsp+112] = lod_buf_ptr
        // [rsp+120] = pc_post_ptr
        // [rsp+128] = pc_post_cap
        // [rsp+136] = pc_post_count
        // [rsp+144] = addr_post_ptr
        // [rsp+152] = addr_post_cap
        // [rsp+160] = addr_post_count
        // [rsp+168] = lod_level_count
        // [rsp+176..271] = KtrChunkHeader (96B)
        // [rsp+272..367] = KidxHeader (96B)
        // [rsp+368..559] = KidxLodLevel[8] (192B)

        mov qword [rsp + 0], rdi
        mov qword [rsp + 8], rsi
        mov qword [rsp + 16], rdx
        mov qword [rsp + 24], rcx
        mov qword [rsp + 32], r8
        mov qword [rsp + 40], r9

        // Require at least 256 KiB workspace
        cmp r8, 262144
        jb .kb_buf_small

        // Zero dedup tables at work_buf[0..57344) (56 KiB = 7168 qwords)
        xor eax, eax
        mov rdi, rcx
        mov r9d, 7168
    .kb_zero_dedup:
        mov qword [rdi], rax
        add rdi, 8
        dec r9d
        jnz .kb_zero_dedup

        // Pass 1: fast chunk-header scan to count valid chunks & find tick_min/tick_max
        mov rbx, qword [rsp + 0]        // KtrReader*
        mov r12d, fmt.KtrFileHeader.SIZE // cur_off
        xor r13d, r13d                  // chunk_count
        mov r14, -1                     // tick_min = UINT64_MAX
        xor r15d, r15d                  // tick_max = 0
        mov qword [rsp + 56], 0         // total_events = 0

    .kb_p1_loop:
        cmp r12, qword [rbx + rdr.KtrReader.file_size]
        jae .kb_p1_done
        lea rax, [r12 + fmt.KtrChunkHeader.SIZE]
        cmp rax, qword [rbx + rdr.KtrReader.file_size]
        ja .kb_p1_done

        // Read 96B chunk header
        mov rax, qword [rbx + rdr.KtrReader.io_vtable]
        mov rdi, qword [rbx + rdr.KtrReader.io_ctx]
        mov rsi, r12
        lea rdx, [rsp + 176]
        mov ecx, fmt.KtrChunkHeader.SIZE
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.read_at
        cmp rax, fmt.KtrChunkHeader.SIZE
        jne .kb_p1_done

        cmp dword [rsp + 176 + fmt.KtrChunkHeader.magic], fmt.KTR_CHUNK_MAGIC
        jne .kb_p1_done

        // Compute total_chunk_bytes
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.stored_bytes]
        add rax, 7
        and rax, -8
        add rax, fmt.KtrChunkHeader.SIZE + fmt.KtrChunkTrailer.SIZE
        lea rcx, [r12 + rax]
        cmp rcx, qword [rbx + rdr.KtrReader.file_size]
        ja .kb_p1_done

        cmp word [rsp + 176 + fmt.KtrChunkHeader.kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .kb_p1_adv
        mov ecx, dword [rsp + 176 + fmt.KtrChunkHeader.item_count]
        test ecx, ecx
        jz .kb_p1_adv
        add qword [rsp + 56], rcx
        mov rdx, qword [rsp + 176 + fmt.KtrChunkHeader.tick_min]
        cmp rdx, r14
        cmovb r14, rdx
        mov rdx, qword [rsp + 176 + fmt.KtrChunkHeader.tick_max]
        cmp rdx, r15
        cmova r15, rdx
    .kb_p1_adv:
        add r12, rax
        inc r13
        jmp .kb_p1_loop

    .kb_p1_done:
        mov qword [rsp + 48], r13       // chunk_count
        cmp r14, -1
        jne .kb_have_ticks
        xor r14d, r14d
        xor r15d, r15d
    .kb_have_ticks:
        mov qword [rsp + 64], r14       // global_tick_min
        mov qword [rsp + 72], r15       // global_tick_max

        // Compute lod_base_shift so ((tick_max - tick_min) >> shift) + 1 <= KIDX_MAX_L0_BUCKETS
        mov rax, r15
        sub rax, r14                    // tick_span
        xor ecx, ecx                    // shift = 0
    .kb_shift_loop:
        mov rdx, rax
        shr rdx, cl
        cmp rdx, KIDX_MAX_L0_BUCKETS - 1
        jbe .kb_shift_ok
        inc ecx
        cmp ecx, 56
        jb .kb_shift_loop
    .kb_shift_ok:
        mov qword [rsp + 80], rcx       // lod_base_shift
        mov edx, 1
        shl rdx, cl
        mov qword [rsp + 88], rdx       // lod_base_dt = 1 << shift
        mov rdx, rax
        shr rdx, cl
        inc rdx                         // l0_count = (tick_span >> shift) + 1
        mov qword [rsp + 96], rdx

        // Carve work_buf:
        // [0 .. 57344): dedup tables
        // chunk_dir_ptr = work_buf + 57344
        mov r8, qword [rsp + 24]
        lea r9, [r8 + 57344]
        mov qword [rsp + 104], r9       // chunk_dir_ptr
        mov rax, r13
        shl rax, 6                      // chunk_count * 64
        add r9, rax

        // lod_buf_ptr = r9; reserve (l0_count + l0_count/2 + 64) * 64 bytes
        mov qword [rsp + 112], r9
        mov rax, qword [rsp + 96]       // l0_count
        mov rcx, rax
        shr rcx, 1
        add rax, rcx
        add rax, 64
        shl rax, 6
        add r9, rax

        // Check remaining space for postings
        mov r10, qword [rsp + 24]
        add r10, qword [rsp + 32]       // work_end
        cmp r9, r10
        jae .kb_buf_small
        sub r10, r9                     // remaining bytes
        shr r10, 5                      // each posting is 16B, split 50/50 -> cap = rem / 32
        cmp r10, 64
        jb .kb_buf_small
        mov qword [rsp + 120], r9       // pc_post_ptr
        mov qword [rsp + 128], r10      // pc_post_cap
        mov qword [rsp + 136], 0        // pc_post_count
        mov rax, r10
        shl rax, 4
        add r9, rax
        mov qword [rsp + 144], r9       // addr_post_ptr
        mov qword [rsp + 152], r10      // addr_post_cap
        mov qword [rsp + 160], 0        // addr_post_count

        // Initialize Level 0 LOD buckets
        mov rdi, qword [rsp + 112]      // lod_buf_ptr
        mov rcx, qword [rsp + 96]       // l0_count
        mov r14, qword [rsp + 64]       // global_tick_min
        mov r15, qword [rsp + 88]       // lod_base_dt
        xor r8d, r8d                    // i = 0
    .kb_init_l0:
        cmp r8, rcx
        jae .kb_p2_start
        mov qword [rdi + fmt.KidxLodBucket.t_start], r14
        mov qword [rdi + fmt.KidxLodBucket.total_count], 0
        mov qword [rdi + fmt.KidxLodBucket.min_val], -1
        mov qword [rdi + fmt.KidxLodBucket.max_val], 0
        mov dword [rdi + fmt.KidxLodBucket.loss_count], 0
        mov dword [rdi + fmt.KidxLodBucket.first_chunk_id], -1
        mov qword [rdi + fmt.KidxLodBucket.kind_counts + 0], 0
        mov qword [rdi + fmt.KidxLodBucket.kind_counts + 8], 0
        mov qword [rdi + fmt.KidxLodBucket.kind_counts + 16], 0
        add r14, r15
        add rdi, fmt.KidxLodBucket.SIZE
        inc r8
        jmp .kb_init_l0

        // Pass 2: iterate chunks, populate chunk_dir, postings, and Level 0 LOD
    .kb_p2_start:
        mov rbx, qword [rsp + 0]        // KtrReader*
        mov qword [rbx + rdr.KtrReader.cur_offset], fmt.KtrFileHeader.SIZE
        xor r12d, r12d                  // chunk_idx = 0

    .kb_p2_chunk:
        cmp r12, qword [rsp + 48]
        jae .kb_p2_done
        mov r13, qword [rbx + rdr.KtrReader.cur_offset]     // file_offset of this chunk

        mov rdi, rbx
        lea rsi, [rsp + 176]            // KtrChunkHeader
        mov rdx, qword [rsp + 40]       // ev_scratch
        mov ecx, dword [rbx + rdr.KtrReader.chunk_target]
        test ecx, ecx
        jnz .kb_p2_have_cap
        mov ecx, 65536
    .kb_p2_have_cap:
        call rdr.next_chunk
        test rax, rax
        js .kb_ret
        mov r14, rax                    // decoded_count (or stored_bytes for meta)

        // Fill KidxChunkEntry[r12]
        mov rbp, r12
        shl rbp, 6
        add rbp, qword [rsp + 104]      // &chunk_dir[r12]
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.chunk_id]
        mov qword [rbp + fmt.KidxChunkEntry.chunk_id], rax
        mov qword [rbp + fmt.KidxChunkEntry.file_offset], r13
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.first_seq]
        mov qword [rbp + fmt.KidxChunkEntry.first_seq], rax
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.last_seq]
        mov qword [rbp + fmt.KidxChunkEntry.last_seq], rax
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.tick_min]
        mov qword [rbp + fmt.KidxChunkEntry.tick_min], rax
        mov rax, qword [rsp + 176 + fmt.KtrChunkHeader.tick_max]
        mov qword [rbp + fmt.KidxChunkEntry.tick_max], rax
        mov eax, dword [rsp + 176 + fmt.KtrChunkHeader.item_count]
        mov dword [rbp + fmt.KidxChunkEntry.item_count], eax
        mov eax, dword [rsp + 176 + fmt.KtrChunkHeader.source_id]
        mov dword [rbp + fmt.KidxChunkEntry.source_id], eax
        mov dword [rbp + fmt.KidxChunkEntry.kind_mask], 0
        movzx eax, word [rsp + 176 + fmt.KtrChunkHeader.kind]
        mov word [rbp + fmt.KidxChunkEntry.chunk_kind], ax
        movzx ecx, word [rsp + 176 + fmt.KtrChunkHeader.codec]
        mov word [rbp + fmt.KidxChunkEntry.codec], cx

        cmp eax, fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .kb_p2_next_chunk

        // Scan decoded events in ev_scratch[0..r14)
        mov r15, qword [rsp + 40]       // cur event ptr
        lea r13d, [r12d + 1]            // dedup epoch tag = chunk_idx + 1 (nonzero)
        xor r8d, r8d                    // ev_i = 0
        xor r9d, r9d                    // kind_mask accumulator

    .kb_ev_loop:
        cmp r8, r14
        jae .kb_ev_done

        // Update kind_mask
        movzx eax, word [r15 + ev.KtrEvent.kind]
        cmp eax, 32
        jae .kb_ev_lod
        mov ecx, eax
        mov edx, 1
        shl edx, cl
        or r9d, edx

        // Update Level 0 LOD bucket
    .kb_ev_lod:
        mov rdx, qword [r15 + ev.KtrEvent.local_tick]
        sub rdx, qword [rsp + 64]       // tick - global_tick_min
        mov rcx, qword [rsp + 80]       // lod_base_shift
        shr rdx, cl
        cmp rdx, qword [rsp + 96]
        jae .kb_ev_pc_post
        shl rdx, 6                      // bucket_idx * 64
        add rdx, qword [rsp + 112]      // &l0[bucket_idx]

        inc qword [rdx + fmt.KidxLodBucket.total_count]
        mov rcx, qword [r15 + ev.KtrEvent.value]
        cmp rcx, qword [rdx + fmt.KidxLodBucket.min_val]
        jae .kb_lod_chk_max
        mov qword [rdx + fmt.KidxLodBucket.min_val], rcx
    .kb_lod_chk_max:
        cmp rcx, qword [rdx + fmt.KidxLodBucket.max_val]
        jbe .kb_lod_fc
        mov qword [rdx + fmt.KidxLodBucket.max_val], rcx
    .kb_lod_fc:
        cmp dword [rdx + fmt.KidxLodBucket.first_chunk_id], -1
        jne .kb_lod_kind
        mov dword [rdx + fmt.KidxLodBucket.first_chunk_id], r12d
    .kb_lod_kind:
        cmp eax, ev.EVT_LOSS
        jne .kb_lod_kbin
        inc dword [rdx + fmt.KidxLodBucket.loss_count]
    .kb_lod_kbin:
        // Map kind 1..5 to slot 0..4, everything else to slot 5
        mov ecx, 5
        cmp eax, 1
        jb .kb_lod_kinc
        cmp eax, 5
        ja .kb_lod_kinc
        lea ecx, [eax - 1]
    .kb_lod_kinc:
        inc dword [rdx + fmt.KidxLodBucket.kind_counts + rcx * 4]

        // PC-page posting (key = pc >> 12), deduped per chunk via 2048-slot table at work_buf[0..24576)
    .kb_ev_pc_post:
        mov rax, qword [r15 + ev.KtrEvent.pc]
        test rax, rax
        jz .kb_ev_addr_post
        shr rax, 12                     // pc_page
        mov rcx, rax
        shr rcx, 7
        xor rcx, rax
        and ecx, KIDX_DEDUP_SLOTS - 1
        mov r10, qword [rsp + 24]       // pc_keys at +0, pc_tags at +16384
        mov r11d, 8                     // up to 8 linear probes
    .kb_pc_probe:
        cmp dword [r10 + 16384 + rcx * 4], r13d
        jne .kb_pc_insert
        cmp qword [r10 + rcx * 8], rax
        je .kb_ev_addr_post             // already recorded in this chunk
        inc ecx
        and ecx, KIDX_DEDUP_SLOTS - 1
        dec r11d
        jnz .kb_pc_probe
        jmp .kb_ev_addr_post
    .kb_pc_insert:
        mov dword [r10 + 16384 + rcx * 4], r13d
        mov qword [r10 + rcx * 8], rax
        mov rdx, qword [rsp + 136]      // pc_post_count
        cmp rdx, qword [rsp + 128]      // pc_post_cap
        jae .kb_ev_addr_post
        mov r11, rdx
        shl r11, 4
        add r11, qword [rsp + 120]
        mov qword [r11 + fmt.KidxPosting.key], rax
        mov dword [r11 + fmt.KidxPosting.chunk_id], r12d
        mov dword [r11 + fmt.KidxPosting.flags], 0
        inc qword [rsp + 136]

        // v2 Write-address postings: 64-byte cache-line granularity
        // key   = (addr_space_id << 58) | ((addr >> 6) & 0x03ffffffffffffff)
        // flags = bit 0: KIDX_POST_WRITE | bits 1..15: last_ev_idx (capped 32767)
        //       | bits 16..23: exact 8B-slot write bitmap | bits 24..31: 512-ev block-group bitmap
    .kb_ev_addr_post:
        cmp word [r15 + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
        jne .kb_ev_next
        test word [r15 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .kb_ev_next
        mov rax, qword [r15 + ev.KtrEvent.addr]
        test rax, rax
        jz .kb_ev_next
        mov edx, dword [r15 + ev.KtrEvent.aux]
        test edx, edx
        jnz .kb_ap_hsz
        mov edx, 1
    .kb_ap_hsz:
        // start_addr = rax, end_addr = rax + rdx - 1
        lea rdi, [rax + rdx - 1]        // end_addr
        mov rsi, rax
        shr rsi, 6                      // start_line (64B)
        mov rdx, rdi
        shr rdx, 6                      // end_line (64B)
        // Cap cross-line span to 64 lines (4 KiB)
        lea rcx, [rsi + 63]
        cmp rdx, rcx
        cmova rdx, rcx
        push rbx
        push r8
        push r9
        mov rbx, rsi                    // cur_line
        mov r9, rax                     // start_addr
    .kb_ap_blk_lp:
        // Compute lo_slot (0..7) and hi_slot (0..7) inside cur_line (64B)
        xor ecx, ecx                    // lo_slot = 0
        cmp rbx, rsi
        jne .kb_ap_lo_ok
        mov rcx, r9
        and ecx, 63
        shr ecx, 3
    .kb_ap_lo_ok:
        mov eax, 7                      // hi_slot = 7
        cmp rbx, rdx
        jne .kb_ap_hi_ok
        mov rax, rdi
        and eax, 63
        shr eax, 3
    .kb_ap_hi_ok:
        // slot_mask = ((2 << hi_slot) - (1 << lo_slot)) << 16 (bits 16..23)
        push rdx
        push rsi
        mov r10d, 1
        shl r10d, cl                    // 1 << lo_slot
        mov ecx, eax
        mov r11d, 2
        shl r11d, cl                    // 2 << hi_slot
        sub r11d, r10d
        shl r11d, 16                    // slot_mask in bits 16..23
        // grp_bit = 1 << (24 + min(7, ev_idx >> 9)) in bits 24..31
        mov rax, qword [rsp + 24]       // saved r8 (ev_idx)
        mov rcx, rax
        shr rcx, 9
        cmp rcx, 7
        jbe .kb_ap_grp_ok
        mov ecx, 7
    .kb_ap_grp_ok:
        add ecx, 24
        mov r10d, 1
        shl r10d, cl
        or r11d, r10d
        // ev_bits = (min(ev_idx, 32767) << 1) | KIDX_POST_WRITE
        cmp rax, 32767
        jbe .kb_ap_ev_ok
        mov eax, 32767
    .kb_ap_ev_ok:
        shl eax, 1
        or eax, fmt.KIDX_POST_WRITE
        or eax, r11d
        mov esi, eax                    // new_flags

        // Build key = (addr_space_id << 58) | (cur_line & 0x03ffffffffffffff)
        mov rax, rbx
        mov rdx, 0x03ffffffffffffff
        and rax, rdx
        mov ecx, dword [r15 + ev.KtrEvent.addr_space_id]
        shl rcx, 58
        or rax, rcx                     // addr_key

        mov rcx, rax
        shr rcx, 7
        xor rcx, rax
        and ecx, KIDX_DEDUP_SLOTS - 1
        mov r10, qword [rsp + 24 + 40]  // work_buf (rsp+24 + 5 pushes*8)
        add r10, 24576                  // addr_keys at +0, addr_tags at +16384, addr_idx at +24576
        mov r11d, 8
    .kb_ap_probe:
        cmp dword [r10 + 16384 + rcx * 4], r13d
        jne .kb_ap_insert
        cmp qword [r10 + rcx * 8], rax
        je .kb_ap_found
        inc ecx
        and ecx, KIDX_DEDUP_SLOTS - 1
        dec r11d
        jnz .kb_ap_probe
        jmp .kb_ap_blk_nx
    .kb_ap_found:
        // Update existing posting: OR slot_mask (bits 16..31) & replace last_ev_idx (bits 1..15)
        mov edx, dword [r10 + 24576 + rcx * 4]
        shl rdx, 4
        add rdx, qword [rsp + 144 + 40]
        mov eax, dword [rdx + fmt.KidxPosting.flags]
        and eax, 0xffff0001             // keep KIDX_POST_WRITE + existing slot_mask
        or eax, esi                     // set new slot_mask + latest last_ev_idx
        mov dword [rdx + fmt.KidxPosting.flags], eax
        jmp .kb_ap_blk_nx
    .kb_ap_insert:
        mov rdx, qword [rsp + 160 + 40] // addr_post_count
        cmp rdx, qword [rsp + 152 + 40] // addr_post_cap
        jae .kb_ap_blk_nx
        mov dword [r10 + 16384 + rcx * 4], r13d
        mov qword [r10 + rcx * 8], rax
        mov dword [r10 + 24576 + rcx * 4], edx
        mov r11, rdx
        shl r11, 4
        add r11, qword [rsp + 144 + 40]
        mov qword [r11 + fmt.KidxPosting.key], rax
        mov dword [r11 + fmt.KidxPosting.chunk_id], r12d
        mov dword [r11 + fmt.KidxPosting.flags], esi
        inc qword [rsp + 160 + 40]
    .kb_ap_blk_nx:
        pop rsi
        pop rdx
        cmp rbx, rdx
        jae .kb_ap_blk_done
        inc rbx
        jmp .kb_ap_blk_lp
    .kb_ap_blk_done:
        pop r9
        pop r8
        pop rbx

    .kb_ev_next:
        add r15, ev.KtrEvent.SIZE
        inc r8
        jmp .kb_ev_loop

    .kb_ev_done:
        mov dword [rbp + fmt.KidxChunkEntry.kind_mask], r9d

    .kb_p2_next_chunk:
        inc r12
        jmp .kb_p2_chunk

    .kb_p2_done:
        // Sort PC postings and Addr postings deterministically
        mov rdi, qword [rsp + 120]
        mov rsi, qword [rsp + 136]
        call kidx_sort_postings

        mov rdi, qword [rsp + 144]
        mov rsi, qword [rsp + 160]
        call kidx_sort_postings

        // Build higher LOD levels (4x coarsening per level)
        // KidxLodLevel[0..7] live at [rsp + 368] (24 bytes each)
        mov r12, qword [rsp + 112]      // prev_level_ptr = lod_buf_ptr
        mov r13, qword [rsp + 96]       // prev_count = l0_count
        mov r14, qword [rsp + 88]       // cur_dt = lod_base_dt
        xor r15d, r15d                  // level_idx = 0

        // Record Level 0 descriptor (buckets_off will be fixed up to file offset later)
        mov qword [rsp + 368 + fmt.KidxLodLevel.bucket_dt], r14
        mov dword [rsp + 368 + fmt.KidxLodLevel.bucket_count], r13d
        mov dword [rsp + 368 + fmt.KidxLodLevel.reserved], 0
        mov qword [rsp + 368 + fmt.KidxLodLevel.buckets_off], 0     // relative offset in lod_buf

        mov rax, r13
        shl rax, 6
        lea rbx, [r12 + rax]            // next_write_ptr
        inc r15

    .kb_lod_lvl_loop:
        cmp r15, KIDX_MAX_LOD_LEVELS
        jae .kb_lod_done
        cmp r13, 4
        jbe .kb_lod_done

        shl r14, 2                      // bucket_dt *= 4
        lea rcx, [r13 + 3]
        shr rcx, 2                      // new_count = ceil(prev_count / 4)

        // Store level descriptor at [rsp + 368 + r15*24]
        mov rax, r15
        imul rax, rax, fmt.KidxLodLevel.SIZE
        lea rdx, [rsp + 368 + rax]
        mov qword [rdx + fmt.KidxLodLevel.bucket_dt], r14
        mov dword [rdx + fmt.KidxLodLevel.bucket_count], ecx
        mov dword [rdx + fmt.KidxLodLevel.reserved], 0
        mov rax, rbx
        sub rax, qword [rsp + 112]      // rel offset in lod_buf
        mov qword [rdx + fmt.KidxLodLevel.buckets_off], rax

        // Merge groups of up to 4 buckets from r12[0..r13) into rbx[0..rcx)
        mov r8, rbx                     // dst bucket ptr
        xor r9d, r9d                    // src index
    .kb_lod_merge_grp:
        cmp r9, r13
        jae .kb_lod_lvl_next
        mov r10, r9
        shl r10, 6
        add r10, r12                    // &src[r9]
        // Copy first bucket in group as initial accumulator (8 qwords)
        mov rax, qword [r10 + 0]
        mov qword [r8 + 0], rax
        mov rax, qword [r10 + 8]
        mov qword [r8 + 8], rax
        mov rax, qword [r10 + 16]
        mov qword [r8 + 16], rax
        mov rax, qword [r10 + 24]
        mov qword [r8 + 24], rax
        mov rax, qword [r10 + 32]
        mov qword [r8 + 32], rax
        mov rax, qword [r10 + 40]
        mov qword [r8 + 40], rax
        mov rax, qword [r10 + 48]
        mov qword [r8 + 48], rax
        mov rax, qword [r10 + 56]
        mov qword [r8 + 56], rax

        // Merge remaining 3 buckets in group
        mov r11d, 1
    .kb_lod_merge_sub:
        cmp r11d, 4
        jae .kb_lod_grp_done
        lea rax, [r9 + r11]
        cmp rax, r13
        jae .kb_lod_grp_done
        shl rax, 6
        add rax, r12
        mov rdx, qword [rax + fmt.KidxLodBucket.total_count]
        add qword [r8 + fmt.KidxLodBucket.total_count], rdx
        mov rdx, qword [rax + fmt.KidxLodBucket.min_val]
        cmp rdx, qword [r8 + fmt.KidxLodBucket.min_val]
        jae .kb_lm_max
        mov qword [r8 + fmt.KidxLodBucket.min_val], rdx
    .kb_lm_max:
        mov rdx, qword [rax + fmt.KidxLodBucket.max_val]
        cmp rdx, qword [r8 + fmt.KidxLodBucket.max_val]
        jbe .kb_lm_fc
        mov qword [r8 + fmt.KidxLodBucket.max_val], rdx
    .kb_lm_fc:
        mov edx, dword [rax + fmt.KidxLodBucket.loss_count]
        add dword [r8 + fmt.KidxLodBucket.loss_count], edx
        cmp dword [r8 + fmt.KidxLodBucket.first_chunk_id], -1
        jne .kb_lm_kinds
        mov edx, dword [rax + fmt.KidxLodBucket.first_chunk_id]
        mov dword [r8 + fmt.KidxLodBucket.first_chunk_id], edx
    .kb_lm_kinds:
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 0]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 0], edx
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 4]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 4], edx
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 8]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 8], edx
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 12]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 12], edx
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 16]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 16], edx
        mov edx, dword [rax + fmt.KidxLodBucket.kind_counts + 20]
        add dword [r8 + fmt.KidxLodBucket.kind_counts + 20], edx
        inc r11d
        jmp .kb_lod_merge_sub

    .kb_lod_grp_done:
        add r8, fmt.KidxLodBucket.SIZE
        add r9, 4
        jmp .kb_lod_merge_grp

    .kb_lod_lvl_next:
        mov r12, rbx
        mov r13, rcx
        mov rbx, r8
        inc r15
        jmp .kb_lod_lvl_loop

    .kb_lod_done:
        mov qword [rsp + 168], r15      // lod_level_count
        sub rbx, qword [rsp + 112]      // total_lod_bucket_bytes in rbx

        // Compute file offsets for KIDX sections
        // [0..96): KidxHeader
        // [96..): chunk_dir (chunk_count * 64)
        mov r8d, fmt.KidxHeader.SIZE    // chunk_dir_off = 96
        mov r9, qword [rsp + 48]
        shl r9, 6                       // chunk_dir_bytes
        lea r10, [r8 + r9]              // pc_post_off
        mov r11, qword [rsp + 136]
        shl r11, 4                      // pc_post_bytes
        lea r12, [r10 + r11]            // addr_post_off
        mov r13, qword [rsp + 160]
        shl r13, 4                      // addr_post_bytes
        lea r14, [r12 + r13]            // lod_dir_off

        // Fix up KidxLodLevel[i].buckets_off += lod_dir_off + lod_level_count * 24
        mov rax, r15
        imul rax, rax, fmt.KidxLodLevel.SIZE
        lea rdx, [r14 + rax]            // lod_buckets_file_base
        xor ecx, ecx
    .kb_fix_lod_off:
        cmp rcx, r15
        jae .kb_build_hdr
        mov rdi, rcx
        imul rdi, rdi, fmt.KidxLodLevel.SIZE
        add qword [rsp + 368 + rdi + fmt.KidxLodLevel.buckets_off], rdx
        inc rcx
        jmp .kb_fix_lod_off

    .kb_build_hdr:
        // Populate KidxHeader at [rsp + 272]
        mov rdi, qword [rsp + 0]        // KtrReader*
        mov dword [rsp + 272 + fmt.KidxHeader.magic], fmt.KIDX_FILE_MAGIC
        mov word  [rsp + 272 + fmt.KidxHeader.version], fmt.KIDX_VERSION
        mov word  [rsp + 272 + fmt.KidxHeader.header_bytes], fmt.KidxHeader.SIZE
        mov rax, qword [rdi + rdr.KtrReader.file_size]
        mov qword [rsp + 272 + fmt.KidxHeader.ktr_file_size], rax
        mov eax, dword [rdi + rdr.KtrReader.hdr_crc32c]
        mov dword [rsp + 272 + fmt.KidxHeader.ktr_header_crc], eax
        mov eax, dword [rsp + 48]
        mov dword [rsp + 272 + fmt.KidxHeader.chunk_count], eax
        mov rax, qword [rsp + 56]
        mov qword [rsp + 272 + fmt.KidxHeader.total_events], rax
        mov rax, qword [rsp + 64]
        mov qword [rsp + 272 + fmt.KidxHeader.tick_min], rax
        mov rax, qword [rsp + 72]
        mov qword [rsp + 272 + fmt.KidxHeader.tick_max], rax
        mov qword [rsp + 272 + fmt.KidxHeader.chunk_dir_off], r8
        mov qword [rsp + 272 + fmt.KidxHeader.pc_post_off], r10
        mov eax, dword [rsp + 136]
        mov dword [rsp + 272 + fmt.KidxHeader.pc_post_count], eax
        mov eax, dword [rsp + 160]
        mov dword [rsp + 272 + fmt.KidxHeader.addr_post_count], eax
        mov qword [rsp + 272 + fmt.KidxHeader.addr_post_off], r12
        mov qword [rsp + 272 + fmt.KidxHeader.lod_dir_off], r14
        mov dword [rsp + 272 + fmt.KidxHeader.lod_level_count], r15d
        mov dword [rsp + 272 + fmt.KidxHeader.header_crc32c], 0

        // Compute header_crc32c over bytes [0..92)
        push r9
        push r11
        push r13
        xor edi, edi
        lea rsi, [rsp + 272 + 24]
        mov edx, fmt.KidxHeader.header_crc32c
        call crc.crc32c
        pop r13
        pop r11
        pop r9
        mov dword [rsp + 272 + fmt.KidxHeader.header_crc32c], eax

        // Write KIDX sections via kidx_io_vtable->write_append
        mov rbp, qword [rsp + 8]        // kidx_io_vtable
        // 1. Header (96B)
        mov rdi, qword [rsp + 16]
        lea rsi, [rsp + 272]
        mov edx, fmt.KidxHeader.SIZE
        push r9
        push r11
        push r13
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        pop r13
        pop r11
        pop r9
        cmp rax, fmt.KidxHeader.SIZE
        jne .kb_io_err

        // 2. Chunk directory (r9 bytes)
        test r9, r9
        jz .kb_wr_pc
        mov rdi, qword [rsp + 16]
        mov rsi, qword [rsp + 104]
        mov rdx, r9
        push r9
        push r11
        push r13
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        pop r13
        pop r11
        pop r9
        cmp rax, r9
        jne .kb_io_err

        // 3. PC postings (r11 bytes)
    .kb_wr_pc:
        test r11, r11
        jz .kb_wr_addr
        mov rdi, qword [rsp + 16]
        mov rsi, qword [rsp + 120]
        mov rdx, r11
        push r11
        push r13
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        pop r13
        pop r11
        cmp rax, r11
        jne .kb_io_err

        // 4. Addr postings (r13 bytes)
    .kb_wr_addr:
        test r13, r13
        jz .kb_wr_lod_dir
        mov rdi, qword [rsp + 16]
        mov rsi, qword [rsp + 144]
        mov rdx, r13
        push r13
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        pop r13
        cmp rax, r13
        jne .kb_io_err

        // 5. LOD level descriptors (r15 * 24 bytes)
    .kb_wr_lod_dir:
        mov rdx, r15
        imul rdx, rdx, fmt.KidxLodLevel.SIZE
        mov rdi, qword [rsp + 16]
        lea rsi, [rsp + 368]
        push rdx
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        pop rdx
        cmp rax, rdx
        jne .kb_io_err

        // 6. LOD buckets (rbx bytes)
        test rbx, rbx
        jz .kb_wr_sync
        mov rdi, qword [rsp + 16]
        mov rsi, qword [rsp + 112]
        mov rdx, rbx
        call qword [rbp + io.KtrIoVtable.write_append]  // advise:contract io.write_append
        cmp rax, rbx
        jne .kb_io_err

    .kb_wr_sync:
        mov rdi, qword [rsp + 16]
        call qword [rbp + io.KtrIoVtable.sync]  // advise:contract io.sync
        test rax, rax
        js .kb_io_err
        xor eax, eax
        jmp .kb_ret

    .kb_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .kb_ret
    .kb_io_err:
        mov rax, fmt.KTR_ERR_IO
    .kb_ret:
        add rsp, 576
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- open ----
    // open(rdi=KidxReader*, rsi=kidx_io_vtable, rdx=kidx_io_ctx, rcx=mem_buf, r8=mem_cap) -> rax=KTR_OK or err
    open:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi                    // KidxReader*
        mov r12, rsi                    // io_vtable
        mov r13, rdx                    // io_ctx
        mov r14, rcx                    // mem_buf

        mov rdi, r13
        push r8
        call qword [r12 + io.KtrIoVtable.size]  // advise:contract io.size
        pop r8
        test rax, rax
        js .ko_io_err
        cmp rax, fmt.KidxHeader.SIZE
        jb .ko_trunc
        cmp rax, r8
        ja .ko_buf_small
        mov qword [rbx + KidxReader.mem_base], r14
        mov qword [rbx + KidxReader.mem_size], rax

        // Read entire KIDX into mem_buf
        mov rdi, r13
        xor esi, esi
        mov rdx, r14
        mov rcx, rax
        call qword [r12 + io.KtrIoVtable.read_at]  // advise:contract io.read_at
        cmp rax, qword [rbx + KidxReader.mem_size]
        jne .ko_io_err

        // Validate KidxHeader (accept v1 and v2)
        cmp dword [r14 + fmt.KidxHeader.magic], fmt.KIDX_FILE_MAGIC
        jne .ko_bad_magic
        movzx eax, word [r14 + fmt.KidxHeader.version]
        cmp eax, fmt.KIDX_VERSION_V1
        jb .ko_bad_ver
        cmp eax, fmt.KIDX_VERSION
        ja .ko_bad_ver
        mov dword [rbx + KidxReader.version], eax
        cmp word [r14 + fmt.KidxHeader.header_bytes], fmt.KidxHeader.SIZE
        jne .ko_bad_ver

        xor edi, edi
        mov rsi, r14
        mov edx, fmt.KidxHeader.header_crc32c
        call crc.crc32c
        cmp eax, dword [r14 + fmt.KidxHeader.header_crc32c]
        jne .ko_bad_crc

        // Populate pointers & metadata
        mov rax, qword [r14 + fmt.KidxHeader.chunk_dir_off]
        add rax, r14
        mov qword [rbx + KidxReader.chunk_dir], rax
        mov rax, qword [r14 + fmt.KidxHeader.pc_post_off]
        add rax, r14
        mov qword [rbx + KidxReader.pc_posts], rax
        mov rax, qword [r14 + fmt.KidxHeader.addr_post_off]
        add rax, r14
        mov qword [rbx + KidxReader.addr_posts], rax
        mov rax, qword [r14 + fmt.KidxHeader.lod_dir_off]
        add rax, r14
        mov qword [rbx + KidxReader.lod_levels], rax
        mov rax, qword [r14 + fmt.KidxHeader.ktr_file_size]
        mov qword [rbx + KidxReader.ktr_file_size], rax
        mov rax, qword [r14 + fmt.KidxHeader.total_events]
        mov qword [rbx + KidxReader.total_events], rax
        mov rax, qword [r14 + fmt.KidxHeader.tick_min]
        mov qword [rbx + KidxReader.tick_min], rax
        mov rax, qword [r14 + fmt.KidxHeader.tick_max]
        mov qword [rbx + KidxReader.tick_max], rax
        mov eax, dword [r14 + fmt.KidxHeader.chunk_count]
        mov dword [rbx + KidxReader.chunk_count], eax
        mov eax, dword [r14 + fmt.KidxHeader.pc_post_count]
        mov dword [rbx + KidxReader.pc_post_count], eax
        mov eax, dword [r14 + fmt.KidxHeader.addr_post_count]
        mov dword [rbx + KidxReader.addr_post_count], eax
        mov eax, dword [r14 + fmt.KidxHeader.lod_level_count]
        mov dword [rbx + KidxReader.lod_level_count], eax
        mov eax, dword [r14 + fmt.KidxHeader.ktr_header_crc]
        mov dword [rbx + KidxReader.ktr_header_crc], eax

        xor eax, eax
        jmp .ko_ret
    .ko_io_err:
        mov rax, fmt.KTR_ERR_IO
        jmp .ko_ret
    .ko_trunc:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .ko_ret
    .ko_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .ko_ret
    .ko_bad_magic:
        mov rax, fmt.KTR_ERR_BAD_MAGIC
        jmp .ko_ret
    .ko_bad_ver:
        mov rax, fmt.KTR_ERR_BAD_VERSION
        jmp .ko_ret
    .ko_bad_crc:
        mov rax, fmt.KTR_ERR_BAD_CRC
    .ko_ret:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ---- seek_time ----
    // seek_time(rdi=KidxReader*, rsi=KtrReader*, rdx=source_id, rcx=target_tick, r8=ev_buf, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    seek_time:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        mov qword [rsp + 0], rdx        // source_id (0xffffffff = any)
        mov qword [rsp + 8], rcx        // target_tick
        mov qword [rsp + 16], r8        // ev_buf
        mov qword [rsp + 24], r9        // out KidxPos*

        mov rbx, rdi                    // KidxReader*
        mov rbp, rsi                    // KtrReader*
        mov r12d, dword [rbx + KidxReader.chunk_count]
        test r12d, r12d
        jz .st_not_found

        // Binary search chunk_dir for first chunk with tick_max >= target_tick (only EVENT_COLUMNS chunks have ticks)
        // Lower bound on chunk_dir[0..r12):
        xor r13d, r13d                  // lo = 0
        mov r14, r12                    // hi = chunk_count
        mov r15, qword [rbx + KidxReader.chunk_dir]
    .st_bsearch:
        cmp r13, r14
        jae .st_scan_from
        mov rax, r13
        add rax, r14
        shr rax, 1                      // mid
        mov rdx, rax
        shl rdx, 6
        cmp word [r15 + rdx + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .st_bs_linear
        cmp qword [r15 + rdx + fmt.KidxChunkEntry.tick_max], rcx
        jb .st_bs_right
        mov r14, rax
        jmp .st_bsearch
    .st_bs_right:
        lea r13, [rax + 1]
        jmp .st_bsearch
    .st_bs_linear:
        // If metadata chunks are interleaved, fall back safely from lo

    .st_scan_from:
    .st_chunk_loop:
        cmp r13, r12
        jae .st_not_found
        mov rdx, r13
        shl rdx, 6
        cmp word [r15 + rdx + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .st_next_c
        mov eax, dword [rsp + 0]
        cmp eax, -1
        je .st_chk_tmax
        cmp eax, dword [r15 + rdx + fmt.KidxChunkEntry.source_id]
        jne .st_next_c
    .st_chk_tmax:
        mov rcx, qword [rsp + 8]
        cmp qword [r15 + rdx + fmt.KidxChunkEntry.tick_max], rcx
        jb .st_next_c

        // Fast v1.1 skip-table single-column seek
        mov rdi, rbp
        mov rsi, qword [r15 + rdx + fmt.KidxChunkEntry.file_offset]
        mov edx, fmt.KTR_COL_TICK
        call rdr.seek_chunk_u64
        test rax, rax
        jns .st_fast_hit
        cmp rax, fmt.KTR_ERR_NOT_FOUND
        je .st_next_c

        // v1.0 / RAW fallback: decode full chunk into ev_buf
        mov rdx, r13
        shl rdx, 6
        mov rdi, rbp
        mov rsi, qword [r15 + rdx + fmt.KidxChunkEntry.file_offset]
        xor edx, edx
        mov rcx, qword [rsp + 16]
        mov r8d, dword [rbp + rdr.KtrReader.chunk_target]
        test r8d, r8d
        jnz .st_read_c
        mov r8d, 65536
    .st_read_c:
        call rdr.read_chunk
        test rax, rax
        jle .st_next_c

        // Binary search ev_buf[0..rax) for first local_tick >= target_tick
        mov r8, qword [rsp + 16]
        mov r9, qword [rsp + 8]         // target_tick
        xor r10d, r10d                  // lo = 0
        mov r11, rax                    // hi = count
    .st_ev_bs:
        cmp r10, r11
        jae .st_ev_done
        mov rcx, r10
        add rcx, r11
        shr rcx, 1
        mov rdx, rcx
        shl rdx, 6
        cmp qword [r8 + rdx + ev.KtrEvent.local_tick], r9
        jb .st_ev_right
        mov r11, rcx
        jmp .st_ev_bs
    .st_ev_right:
        lea r10, [rcx + 1]
        jmp .st_ev_bs
    .st_ev_done:
        cmp r10, rax
        jae .st_next_c
        mov rax, r10
    .st_fast_hit:
        mov rdi, qword [rsp + 24]
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
        xor eax, eax
        jmp .st_ret

    .st_next_c:
        inc r13
        jmp .st_chunk_loop
    .st_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .st_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- seek_pos ----
    // seek_pos(rdi=KidxReader*, rsi=KtrReader*, rdx=source_id, rcx=target_seq, r8=ev_buf, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    seek_pos:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        mov qword [rsp + 0], rdx        // source_id
        mov qword [rsp + 8], rcx        // target_seq
        mov qword [rsp + 16], r8        // ev_buf
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi
        mov rbp, rsi
        mov r12d, dword [rbx + KidxReader.chunk_count]
        test r12d, r12d
        jz .spos_not_found

        xor r13d, r13d
        mov r14, r12
        mov r15, qword [rbx + KidxReader.chunk_dir]
    .spos_bsearch:
        cmp r13, r14
        jae .spos_scan
        mov rax, r13
        add rax, r14
        shr rax, 1
        mov rdx, rax
        shl rdx, 6
        cmp word [r15 + rdx + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .spos_scan
        cmp qword [r15 + rdx + fmt.KidxChunkEntry.last_seq], rcx
        jb .spos_bs_right
        mov r14, rax
        jmp .spos_bsearch
    .spos_bs_right:
        lea r13, [rax + 1]
        jmp .spos_bsearch

    .spos_scan:
        cmp r13, r12
        jae .spos_not_found
        mov rdx, r13
        shl rdx, 6
        cmp word [r15 + rdx + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .spos_next
        mov eax, dword [rsp + 0]
        cmp eax, -1
        je .spos_chk_seq
        cmp eax, dword [r15 + rdx + fmt.KidxChunkEntry.source_id]
        jne .spos_next
    .spos_chk_seq:
        mov rcx, qword [rsp + 8]
        cmp qword [r15 + rdx + fmt.KidxChunkEntry.last_seq], rcx
        jb .spos_next

        // Fast v1.1 skip-table single-column seek
        mov rdi, rbp
        mov rsi, qword [r15 + rdx + fmt.KidxChunkEntry.file_offset]
        mov edx, fmt.KTR_COL_SEQ
        call rdr.seek_chunk_u64
        test rax, rax
        jns .spos_fast_hit
        cmp rax, fmt.KTR_ERR_NOT_FOUND
        je .spos_next

        // v1.0 / RAW fallback: decode full chunk
        mov rdx, r13
        shl rdx, 6
        mov rdi, rbp
        mov rsi, qword [r15 + rdx + fmt.KidxChunkEntry.file_offset]
        xor edx, edx
        mov rcx, qword [rsp + 16]
        mov r8d, dword [rbp + rdr.KtrReader.chunk_target]
        test r8d, r8d
        jnz .spos_read
        mov r8d, 65536
    .spos_read:
        call rdr.read_chunk
        test rax, rax
        jle .spos_next

        mov r8, qword [rsp + 16]
        mov r9, qword [rsp + 8]
        xor r10d, r10d
        mov r11, rax
    .spos_ev_bs:
        cmp r10, r11
        jae .spos_ev_done
        mov rcx, r10
        add rcx, r11
        shr rcx, 1
        mov rdx, rcx
        shl rdx, 6
        cmp qword [r8 + rdx + ev.KtrEvent.source_seq], r9
        jb .spos_ev_right
        mov r11, rcx
        jmp .spos_ev_bs
    .spos_ev_right:
        lea r10, [rcx + 1]
        jmp .spos_ev_bs
    .spos_ev_done:
        cmp r10, rax
        jae .spos_next
        mov rax, r10
    .spos_fast_hit:
        mov rdi, qword [rsp + 24]
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
        xor eax, eax
        jmp .spos_ret

    .spos_next:
        inc r13
        jmp .spos_scan
    .spos_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .spos_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- find_next ----
    // find_next(rdi=KidxReader*, rsi=KtrReader*, rdx=KidxQuery*, rcx=ev_buf, r8=out_event_64, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    find_next:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        mov qword [rsp + 0], rdx        // KidxQuery*
        mov qword [rsp + 8], rcx        // ev_buf
        mov qword [rsp + 16], r8        // out_event_64
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi                    // KidxReader*
        mov rbp, rsi                    // KtrReader*
        mov r12d, dword [rbx + KidxReader.chunk_count]
        mov r13, qword [rdx + KidxQuery.start_chunk]
        mov r14, qword [rdx + KidxQuery.start_ev]
        mov r15, qword [rbx + KidxReader.chunk_dir]

    .fn_chunk_loop:
        cmp r13, r12
        jae .fn_not_found
        mov rax, r13
        shl rax, 6
        cmp word [r15 + rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .fn_next_chunk

        // Skip chunk via kind_mask if kind_filter != 0
        mov rdx, qword [rsp + 0]
        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .fn_decode_chunk
        cmp ecx, 32
        jae .fn_decode_chunk
        mov r8d, 1
        shl r8d, cl
        test dword [r15 + rax + fmt.KidxChunkEntry.kind_mask], r8d
        jz .fn_next_chunk

    .fn_decode_chunk:
        mov rdi, rbp
        mov rsi, qword [r15 + rax + fmt.KidxChunkEntry.file_offset]
        mov rdx, qword [rsp + 0]        // KidxQuery*
        mov rcx, r14                    // start_ev
        mov r8, qword [rsp + 8]         // ev_buf
        mov r9, qword [rsp + 16]        // out_event_64
        call kidx_scan_chunk_find_next
        test rax, rax
        js .fn_next_chunk

        mov rdi, qword [rsp + 24]
        test rdi, rdi
        jz .fn_ok
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
    .fn_ok:
        xor eax, eax
        jmp .fn_ret

    .fn_next_chunk:
        inc r13
        xor r14d, r14d
        jmp .fn_chunk_loop

    .fn_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .fn_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- find_prev ----
    // find_prev(rdi=KidxReader*, rsi=KtrReader*, rdx=KidxQuery*, rcx=ev_buf, r8=out_event_64, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    find_prev:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        mov qword [rsp + 0], rdx        // KidxQuery*
        mov qword [rsp + 8], rcx        // ev_buf
        mov qword [rsp + 16], r8        // out_event_64
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi
        mov rbp, rsi
        mov r12d, dword [rbx + KidxReader.chunk_count]
        test r12d, r12d
        jz .fp_not_found

        mov r13, qword [rdx + KidxQuery.start_chunk]
        cmp r13, r12
        jb .fp_sc_ok
        lea r13, [r12 - 1]
    .fp_sc_ok:
        mov r14, qword [rdx + KidxQuery.start_ev]
        mov qword [rsp + 40], 1         // first_chunk flag
        mov r15, qword [rbx + KidxReader.chunk_dir]

    .fp_chunk_loop:
        mov rax, r13
        shl rax, 6
        cmp word [r15 + rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .fp_prev_chunk

        mov rdx, qword [rsp + 0]
        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .fp_decode
        cmp ecx, 32
        jae .fp_decode
        mov r8d, 1
        shl r8d, cl
        test dword [r15 + rax + fmt.KidxChunkEntry.kind_mask], r8d
        jz .fp_prev_chunk

    .fp_decode:
        mov rdi, rbp
        mov rsi, qword [r15 + rax + fmt.KidxChunkEntry.file_offset]
        xor edx, edx
        mov rcx, qword [rsp + 8]
        mov r8d, dword [rbp + rdr.KtrReader.chunk_target]
        test r8d, r8d
        jnz .fp_read
        mov r8d, 65536
    .fp_read:
        call rdr.read_chunk
        test rax, rax
        jle .fp_prev_chunk

        // Determine starting ev index (inclusive)
        cmp qword [rsp + 40], 0
        je .fp_use_last
        mov qword [rsp + 40], 0
        cmp r14, rax
        jb .fp_ev_ready
    .fp_use_last:
        lea r14, [rax - 1]
    .fp_ev_ready:
        mov rdx, qword [rsp + 0]
        mov r8, qword [rsp + 8]
    .fp_ev_loop:
        mov r9, r14
        shl r9, 6
        add r9, r8

        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .fp_chk_as
        movzx eax, word [r9 + ev.KtrEvent.kind]
        cmp eax, ecx
        jne .fp_ev_prev
    .fp_chk_as:
        mov ecx, dword [rdx + KidxQuery.addr_space]
        test ecx, ecx
        jz .fp_chk_wr
        cmp dword [r9 + ev.KtrEvent.addr_space_id], ecx
        jne .fp_ev_prev
    .fp_chk_wr:
        test dword [rdx + KidxQuery.flags], 1
        jz .fp_chk_pc
        test word [r9 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .fp_ev_prev
    .fp_chk_pc:
        mov rcx, qword [rdx + KidxQuery.pc_max]
        test rcx, rcx
        jz .fp_chk_addr
        mov rax, qword [r9 + ev.KtrEvent.pc]
        cmp rax, qword [rdx + KidxQuery.pc_min]
        jb .fp_ev_prev
        cmp rax, rcx
        ja .fp_ev_prev
    .fp_chk_addr:
        mov rcx, qword [rdx + KidxQuery.addr_max]
        test rcx, rcx
        jz .fp_match
        mov rax, qword [r9 + ev.KtrEvent.addr]
        cmp rax, qword [rdx + KidxQuery.addr_min]
        jb .fp_ev_prev
        cmp rax, rcx
        ja .fp_ev_prev

    .fp_match:
        mov rdi, qword [rsp + 16]
        test rdi, rdi
        jz .fp_out_pos
        mov rax, qword [r9 + 0]
        mov qword [rdi + 0], rax
        mov rax, qword [r9 + 8]
        mov qword [rdi + 8], rax
        mov rax, qword [r9 + 16]
        mov qword [rdi + 16], rax
        mov rax, qword [r9 + 24]
        mov qword [rdi + 24], rax
        mov rax, qword [r9 + 32]
        mov qword [rdi + 32], rax
        mov rax, qword [r9 + 40]
        mov qword [rdi + 40], rax
        mov rax, qword [r9 + 48]
        mov qword [rdi + 48], rax
        mov rax, qword [r9 + 56]
        mov qword [rdi + 56], rax
    .fp_out_pos:
        mov rdi, qword [rsp + 24]
        test rdi, rdi
        jz .fp_ok
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], r14
    .fp_ok:
        xor eax, eax
        jmp .fp_ret

    .fp_ev_prev:
        test r14, r14
        jz .fp_prev_chunk
        dec r14
        jmp .fp_ev_loop

    .fp_prev_chunk:
        mov qword [rsp + 40], 0
        test r13, r13
        jz .fp_not_found
        dec r13
        jmp .fp_chunk_loop

    .fp_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .fp_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- last_write ----
    // Uses sorted Address-Page Posting Index for O(log P) lookup of candidate chunks!
    // last_write(rdi=KidxReader*, rsi=KtrReader*, rdx=KidxLastWriteReq*, rcx=ev_buf, r8=out_event_64, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    last_write:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        mov qword [rsp + 0], rdx        // KidxLastWriteReq*
        mov qword [rsp + 8], rcx        // ev_buf
        mov qword [rsp + 16], r8        // out_event_64
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi                    // KidxReader*
        mov rbp, rsi                    // KtrReader*

        // Build key: v2 uses 64-byte cache lines (addr >> 6), v1 uses 4 KiB pages (addr >> 12)
        mov rax, qword [rdx + KidxLastWriteReq.target_addr]
        cmp dword [rbx + KidxReader.version], fmt.KIDX_VERSION
        jb .lw_key_v1
        // v2: key = (addr_space << 58) | ((target_addr >> 6) & 0x03ffffffffffffff)
        mov rcx, rax
        and ecx, 63
        shr ecx, 3
        add ecx, 16
        mov r8d, 1
        shl r8d, cl                     // exact 8-byte slot mask in bits 16..23
        mov qword [rsp + 40], r8        // slot_bit_mask
        shr rax, 6
        mov r8, 0x03ffffffffffffff
        and rax, r8
        mov ecx, dword [rdx + KidxLastWriteReq.addr_space]
        shl rcx, 58
        or rax, rcx
        jmp .lw_key_ok
    .lw_key_v1:
        mov qword [rsp + 40], 0
        shr rax, 12
        mov r8, 0x000fffffffffffff
        and rax, r8
        mov ecx, dword [rdx + KidxLastWriteReq.addr_space]
        shl rcx, 52
        or rax, rcx
    .lw_key_ok:
        mov qword [rsp + 32], rax       // search_key

        // Upper-bound binary search in addr_posts[0..addr_post_count) for (key <= search_key)
        mov r12d, dword [rbx + KidxReader.addr_post_count]
        test r12d, r12d
        jz .lw_not_found
        mov r15, qword [rbx + KidxReader.addr_posts]

        xor r13d, r13d                  // lo = 0
        mov r14, r12                    // hi = count
    .lw_ub:
        cmp r13, r14
        jae .lw_ub_done
        mov rcx, r13
        add rcx, r14
        shr rcx, 1
        mov r8, rcx
        shl r8, 4
        cmp qword [r15 + r8 + fmt.KidxPosting.key], rax
        jbe .lw_ub_right
        mov r14, rcx
        jmp .lw_ub
    .lw_ub_right:
        lea r13, [rcx + 1]
        jmp .lw_ub

    .lw_ub_done:
        // r13 is first index with key > search_key; walk backwards while key == search_key
        test r13, r13
        jz .lw_not_found
        dec r13

    .lw_post_loop:
        mov r8, r13
        shl r8, 4
        mov rax, qword [r15 + r8 + fmt.KidxPosting.key]
        cmp rax, qword [rsp + 32]
        jne .lw_not_found

        // Require KIDX_POST_WRITE flag
        mov r9d, dword [r15 + r8 + fmt.KidxPosting.flags]
        test r9d, fmt.KIDX_POST_WRITE
        jz .lw_post_prev

        // v2 exact 8-byte slot filter (skips non-matching chunks in ~2 ns)
        mov rax, qword [rsp + 40]
        test rax, rax
        jz .lw_chk_cid
        test r9d, eax
        jz .lw_post_prev

    .lw_chk_cid:
        // Check chunk_id <= before_chunk
        mov r14d, dword [r15 + r8 + fmt.KidxPosting.chunk_id]
        mov rdx, qword [rsp + 0]
        cmp r14, qword [rdx + KidxLastWriteReq.before_chunk]
        ja .lw_post_prev

        // Compute max_ev_excl (low 32 bits) + v2 blk_group_mask (high 32 bits)
        mov ecx, 0xffffffff             // default: full chunk
        cmp r14, qword [rdx + KidxLastWriteReq.before_chunk]
        jne .lw_try_hint
        mov rcx, qword [rdx + KidxLastWriteReq.before_ev]
        test rcx, rcx
        jz .lw_post_prev
        mov eax, 0xffffffff
        cmp rcx, rax
        cmova rcx, rax
    .lw_try_hint:
        cmp qword [rsp + 40], 0
        je .lw_scan_chunk
        mov eax, r9d
        shr eax, 1
        and eax, 0x7fff                 // last_ev_idx (0..32767)
        cmp eax, 32767
        jae .lw_pack_grp
        inc rax                         // last_ev_idx + 1 (exclusive)
        cmp rax, rcx
        cmovb rcx, rax
    .lw_pack_grp:
        mov eax, r9d
        shr eax, 24                     // 8-bit block-group mask
        shl rax, 32
        or rcx, rax

    .lw_scan_chunk:
        mov r9, qword [rbx + KidxReader.chunk_dir]
        mov rax, r14
        shl rax, 6
        mov rdi, rbp                    // KtrReader*
        mov rsi, qword [r9 + rax + fmt.KidxChunkEntry.file_offset]
        // rdx = KidxLastWriteReq*, rcx = max_ev_excl
        mov r8, qword [rsp + 8]         // ev_buf
        mov r9, qword [rsp + 16]        // out_event_64
        call kidx_scan_chunk_last_write
        test rax, rax
        js .lw_post_prev

        mov rdi, qword [rsp + 24]
        test rdi, rdi
        jz .lw_ok
        mov qword [rdi + KidxPos.chunk_id], r14
        mov qword [rdi + KidxPos.ev_idx], rax
    .lw_ok:
        xor eax, eax
        jmp .lw_ret

    .lw_post_prev:
        test r13, r13
        jz .lw_not_found
        dec r13
        jmp .lw_post_loop

    .lw_not_found:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .lw_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- lod_query ----
    // O(log B + width_px) multi-resolution LOD query!
    // lod_query(rdi=KidxReader*, rsi=t0, rdx=t1, rcx=width_px, r8=KidxLodBucket* out_buckets) -> rax=buckets_scanned or err
    lod_query:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32

        test rcx, rcx
        jz .lq_invalid
        cmp rdx, rsi
        jbe .lq_invalid

        mov qword [rsp + 0], rsi        // t0
        mov qword [rsp + 8], rdx        // t1
        mov qword [rsp + 16], rcx       // width_px
        mov qword [rsp + 24], r8        // out_buckets

        // Initialize out_buckets[0..width_px)
        mov r9, rdx
        sub r9, rsi                     // span = t1 - t0
        mov r10, r8
        xor r11d, r11d                  // px = 0
    .lq_init:
        cmp r11, rcx
        jae .lq_pick_lvl
        // t_start = t0 + (px * span) / width_px
        mov rax, r11
        mul r9
        div rcx
        add rax, rsi
        mov qword [r10 + fmt.KidxLodBucket.t_start], rax
        mov qword [r10 + fmt.KidxLodBucket.total_count], 0
        mov qword [r10 + fmt.KidxLodBucket.min_val], -1
        mov qword [r10 + fmt.KidxLodBucket.max_val], 0
        mov dword [r10 + fmt.KidxLodBucket.loss_count], 0
        mov dword [r10 + fmt.KidxLodBucket.first_chunk_id], -1
        mov qword [r10 + fmt.KidxLodBucket.kind_counts + 0], 0
        mov qword [r10 + fmt.KidxLodBucket.kind_counts + 8], 0
        mov qword [r10 + fmt.KidxLodBucket.kind_counts + 16], 0
        add r10, fmt.KidxLodBucket.SIZE
        inc r11
        jmp .lq_init

    .lq_pick_lvl:
        mov r12d, dword [rdi + KidxReader.lod_level_count]
        test r12d, r12d
        jz .lq_zero_scanned

        // pixel_dt = max(1, span / width_px)
        mov rax, r9
        xor edx, edx
        div rcx
        test rax, rax
        jnz .lq_pdt_ok
        mov eax, 1
    .lq_pdt_ok:
        mov r10, rax                    // pixel_dt

        // Pick highest level L where bucket_dt <= pixel_dt (default 0)
        mov rbx, qword [rdi + KidxReader.lod_levels]
        xor r11d, r11d                  // chosen = 0
        mov r13d, 1
    .lq_lvl_loop:
        cmp r13, r12
        jae .lq_lvl_done
        mov rax, r13
        imul rax, rax, fmt.KidxLodLevel.SIZE
        cmp qword [rbx + rax + fmt.KidxLodLevel.bucket_dt], r10
        ja .lq_lvl_done
        mov r11, r13
        inc r13
        jmp .lq_lvl_loop

    .lq_lvl_done:
        mov rax, r11
        imul rax, rax, fmt.KidxLodLevel.SIZE
        mov r12, qword [rbx + rax + fmt.KidxLodLevel.bucket_dt]     // bucket_dt
        mov r13d, dword [rbx + rax + fmt.KidxLodLevel.bucket_count] // bucket_count
        mov r14, qword [rbx + rax + fmt.KidxLodLevel.buckets_off]
        add r14, qword [rdi + KidxReader.mem_base]                  // buckets ptr

        test r13d, r13d
        jz .lq_zero_scanned

        // Binary search for first bucket with (t_start + bucket_dt) > t0
        mov rsi, qword [rsp + 0]        // t0
        xor r10d, r10d                  // lo = 0
        mov r11, r13                    // hi = bucket_count
    .lq_bs:
        cmp r10, r11
        jae .lq_scan
        mov rax, r10
        add rax, r11
        shr rax, 1
        mov rdx, rax
        shl rdx, 6
        mov rcx, qword [r14 + rdx + fmt.KidxLodBucket.t_start]
        add rcx, r12                    // t_end = t_start + bucket_dt
        cmp rcx, rsi
        jbe .lq_bs_right
        mov r11, rax
        jmp .lq_bs
    .lq_bs_right:
        lea r10, [rax + 1]
        jmp .lq_bs

    .lq_scan:
        // Scan buckets[r10 .. r13) while bucket.t_start < t1
        xor r15d, r15d                  // scanned_count = 0
        mov rbp, qword [rsp + 8]        // t1
        mov r8, qword [rsp + 24]        // out_buckets
    .lq_scan_loop:
        cmp r10, r13
        jae .lq_done
        mov rdx, r10
        shl rdx, 6
        lea rbx, [r14 + rdx]            // &buckets[r10]
        mov rax, qword [rbx + fmt.KidxLodBucket.t_start]
        cmp rax, rbp
        jae .lq_done
        inc r15

        cmp qword [rbx + fmt.KidxLodBucket.total_count], 0
        je .lq_scan_next

        // Compute pixel index: px = (max(0, b.t_start - t0) * width_px) / span
        mov rsi, qword [rsp + 0]        // t0
        sub rax, rsi
        jns .lq_px_calc
        xor eax, eax
    .lq_px_calc:
        mov rcx, qword [rsp + 16]       // width_px
        mul rcx                         // rdx:rax = (b.t_start - t0) * width_px
        div r9                          // rax = px (r9 = span)
        cmp rax, rcx
        jb .lq_px_ok
        lea rax, [rcx - 1]
    .lq_px_ok:
        shl rax, 6
        lea rdi, [r8 + rax]             // &out_buckets[px]

        // Merge bucket rbx into out_buckets[px] (rdi)
        mov rax, qword [rbx + fmt.KidxLodBucket.total_count]
        add qword [rdi + fmt.KidxLodBucket.total_count], rax
        mov rax, qword [rbx + fmt.KidxLodBucket.min_val]
        cmp rax, qword [rdi + fmt.KidxLodBucket.min_val]
        jae .lq_m_max
        mov qword [rdi + fmt.KidxLodBucket.min_val], rax
    .lq_m_max:
        mov rax, qword [rbx + fmt.KidxLodBucket.max_val]
        cmp rax, qword [rdi + fmt.KidxLodBucket.max_val]
        jbe .lq_m_fc
        mov qword [rdi + fmt.KidxLodBucket.max_val], rax
    .lq_m_fc:
        mov eax, dword [rbx + fmt.KidxLodBucket.loss_count]
        add dword [rdi + fmt.KidxLodBucket.loss_count], eax
        cmp dword [rdi + fmt.KidxLodBucket.first_chunk_id], -1
        jne .lq_m_kinds
        mov eax, dword [rbx + fmt.KidxLodBucket.first_chunk_id]
        mov dword [rdi + fmt.KidxLodBucket.first_chunk_id], eax
    .lq_m_kinds:
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 0]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 0], eax
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 4]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 4], eax
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 8]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 8], eax
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 12]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 12], eax
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 16]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 16], eax
        mov eax, dword [rbx + fmt.KidxLodBucket.kind_counts + 20]
        add dword [rdi + fmt.KidxLodBucket.kind_counts + 20], eax

    .lq_scan_next:
        inc r10
        jmp .lq_scan_loop

    .lq_zero_scanned:
        xor r15d, r15d
    .lq_done:
        mov rax, r15
        jmp .lq_ret
    .lq_invalid:
        mov rax, fmt.KTR_ERR_INVALID
    .lq_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- pager_open ----
    // Windowed KIDX pager: O(win_cap) bounded memory for arbitrarily large .kidx files.
    // pager_open(rdi=KidxPager*, rsi=kidx_io_vtable, rdx=kidx_io_ctx, rcx=win_buf, r8=win_cap) -> rax=KTR_OK or err
    pager_open:
        push rbx
        push r12
        push r13
        sub rsp, 112                    // 96B KidxHeader + 16B align
        mov rbx, rdi
        mov r12, rsi
        mov r13, rdx

        cmp r8, 4096
        jb .kpo_buf_small

        mov qword [rbx + KidxPager.io_vtable], rsi
        mov qword [rbx + KidxPager.io_ctx], rdx
        mov qword [rbx + KidxPager.win_buf], rcx
        mov qword [rbx + KidxPager.win_cap], r8
        mov qword [rbx + KidxPager.win_file_off], 0
        mov qword [rbx + KidxPager.win_valid_len], 0
        mov qword [rbx + KidxPager.pages_loaded], 0

        mov rdi, r13
        call qword [r12 + io.KtrIoVtable.size]  // advise:contract io.size
        test rax, rax
        js .kpo_io_err
        cmp rax, fmt.KidxHeader.SIZE
        jb .kpo_trunc
        mov qword [rbx + KidxPager.file_size], rax

        // Read ONLY the 96-byte KidxHeader
        mov rdi, r13
        xor esi, esi
        mov rdx, rsp
        mov ecx, fmt.KidxHeader.SIZE
        call qword [r12 + io.KtrIoVtable.read_at]  // advise:contract io.read_at
        cmp rax, fmt.KidxHeader.SIZE
        jne .kpo_io_err

        cmp dword [rsp + fmt.KidxHeader.magic], fmt.KIDX_FILE_MAGIC
        jne .kpo_bad_magic
        movzx eax, word [rsp + fmt.KidxHeader.version]
        cmp eax, fmt.KIDX_VERSION_V1
        jb .kpo_bad_ver
        cmp eax, fmt.KIDX_VERSION
        ja .kpo_bad_ver
        mov word [rbx + KidxPager.version], ax
        cmp word [rsp + fmt.KidxHeader.header_bytes], fmt.KidxHeader.SIZE
        jne .kpo_bad_ver

        xor edi, edi
        mov rsi, rsp
        mov edx, fmt.KidxHeader.header_crc32c
        call crc.crc32c
        cmp eax, dword [rsp + fmt.KidxHeader.header_crc32c]
        jne .kpo_bad_crc

        mov rax, qword [rsp + fmt.KidxHeader.chunk_dir_off]
        mov qword [rbx + KidxPager.chunk_dir_off], rax
        mov rax, qword [rsp + fmt.KidxHeader.pc_post_off]
        mov qword [rbx + KidxPager.pc_post_off], rax
        mov rax, qword [rsp + fmt.KidxHeader.addr_post_off]
        mov qword [rbx + KidxPager.addr_post_off], rax
        mov rax, qword [rsp + fmt.KidxHeader.lod_dir_off]
        mov qword [rbx + KidxPager.lod_dir_off], rax
        mov rax, qword [rsp + fmt.KidxHeader.total_events]
        mov qword [rbx + KidxPager.total_events], rax
        mov rax, qword [rsp + fmt.KidxHeader.tick_min]
        mov qword [rbx + KidxPager.tick_min], rax
        mov rax, qword [rsp + fmt.KidxHeader.tick_max]
        mov qword [rbx + KidxPager.tick_max], rax
        mov eax, dword [rsp + fmt.KidxHeader.chunk_count]
        mov dword [rbx + KidxPager.chunk_count], eax
        mov eax, dword [rsp + fmt.KidxHeader.pc_post_count]
        mov dword [rbx + KidxPager.pc_post_count], eax
        mov eax, dword [rsp + fmt.KidxHeader.addr_post_count]
        mov dword [rbx + KidxPager.addr_post_count], eax
        mov eax, dword [rsp + fmt.KidxHeader.lod_level_count]
        mov word [rbx + KidxPager.lod_level_count], ax

        xor eax, eax
        jmp .kpo_ret
    .kpo_io_err:
        mov rax, fmt.KTR_ERR_IO
        jmp .kpo_ret
    .kpo_trunc:
        mov rax, fmt.KTR_ERR_TRUNCATED
        jmp .kpo_ret
    .kpo_buf_small:
        mov rax, fmt.KTR_ERR_BUF_SMALL
        jmp .kpo_ret
    .kpo_bad_magic:
        mov rax, fmt.KTR_ERR_BAD_MAGIC
        jmp .kpo_ret
    .kpo_bad_ver:
        mov rax, fmt.KTR_ERR_BAD_VERSION
        jmp .kpo_ret
    .kpo_bad_crc:
        mov rax, fmt.KTR_ERR_BAD_CRC
    .kpo_ret:
        add rsp, 112
        pop r13
        pop r12
        pop rbx
        ret

    // ---- pager_read ----
    // pager_read(rdi=KidxPager*, rsi=file_off, rdx=len) -> rax=ptr inside win_buf, or 0 on error
    pager_read:
        push rbx
        push r12
        push r13
        push r14
        mov rbx, rdi
        mov r12, rsi                    // file_off
        mov r13, rdx                    // len

        // Bounds check
        lea rax, [r12 + r13]
        cmp rax, r12
        jb .kpr_fail
        cmp rax, qword [rbx + KidxPager.file_size]
        ja .kpr_fail
        cmp r13, qword [rbx + KidxPager.win_cap]
        ja .kpr_fail

        // Check if [file_off .. file_off+len) is inside cached window
        mov r8, qword [rbx + KidxPager.win_valid_len]
        test r8, r8
        jz .kpr_load
        mov r9, qword [rbx + KidxPager.win_file_off]
        cmp r12, r9
        jb .kpr_load
        lea r10, [r9 + r8]
        cmp rax, r10
        ja .kpr_load
        // Cache hit!
        mov rax, r12
        sub rax, r9
        add rax, qword [rbx + KidxPager.win_buf]
        jmp .kpr_ret

    .kpr_load:
        // Align window start down to 4096 if [aligned .. file_off+len) fits in win_cap, else use file_off
        mov r14, r12
        and r14, -4096
        lea rax, [r12 + r13]
        sub rax, r14
        cmp rax, qword [rbx + KidxPager.win_cap]
        jbe .kpr_read_len
        mov r14, r12
    .kpr_read_len:
        mov rcx, qword [rbx + KidxPager.file_size]
        sub rcx, r14
        cmp rcx, qword [rbx + KidxPager.win_cap]
        cmova rcx, qword [rbx + KidxPager.win_cap]

        mov rax, qword [rbx + KidxPager.io_vtable]
        mov rdi, qword [rbx + KidxPager.io_ctx]
        mov rsi, r14
        mov rdx, qword [rbx + KidxPager.win_buf]
        push rcx
        call qword [rax + io.KtrIoVtable.read_at]  // advise:contract io.read_at
        pop rcx
        cmp rax, rcx
        jne .kpr_fail

        mov qword [rbx + KidxPager.win_file_off], r14
        mov qword [rbx + KidxPager.win_valid_len], rcx
        inc qword [rbx + KidxPager.pages_loaded]

        mov rax, r12
        sub rax, r14
        add rax, qword [rbx + KidxPager.win_buf]
        jmp .kpr_ret

    .kpr_fail:
        xor eax, eax
    .kpr_ret:
        pop r14
        pop r13
        pop r12
        pop rbx
        ret

    // ---- pager_seek_time ----
    // pager_seek_time(rdi=KidxPager*, rsi=KtrReader*, rdx=source_id, rcx=target_tick, r8=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    pager_seek_time:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        mov qword [rsp + 0], rdx        // source_id
        mov qword [rsp + 8], rcx        // target_tick
        mov qword [rsp + 16], r8        // KidxPos*

        mov rbx, rdi                    // KidxPager*
        mov rbp, rsi                    // KtrReader*
        mov r12d, dword [rbx + KidxPager.chunk_count]
        test r12d, r12d
        jz .kpst_nf

        xor r13d, r13d                  // lo = 0
        mov r14, r12                    // hi = chunk_count
	.kpst_bs:
		cmp r13, r14
		jae .kpst_scan
		mov r15, r13
		add r15, r14
		shr r15, 1                      // mid
		mov qword [rsp + 24], r15       // save mid
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpst_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		je .kpst_bs_cmp

		// Non-event chunk at mid: probe right (mid+1..hi-1), then left (mid-1..lo)
	.kpst_probe_r:
		inc r15
		cmp r15, r14
		jae .kpst_probe_l_init
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpst_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		jne .kpst_probe_r
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.tick_max], rcx
		jb .kpst_bs_r
		mov r14, qword [rsp + 24]       // [mid, probe) are all non-event
		jmp .kpst_bs

	.kpst_probe_l_init:
		mov r15, qword [rsp + 24]
	.kpst_probe_l:
		cmp r15, r13
		jbe .kpst_no_ev                 // no event chunk in [lo, hi)
		dec r15
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpst_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		jne .kpst_probe_l
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.tick_max], rcx
		jb .kpst_no_ev                  // [lo..probe] < target and (probe..hi) non-event
		mov r14, r15
		jmp .kpst_bs

	.kpst_no_ev:
		mov r13, r14
		jmp .kpst_scan

	.kpst_bs_cmp:
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.tick_max], rcx
		jb .kpst_bs_r
		mov r14, r15
		jmp .kpst_bs
	.kpst_bs_r:
		lea r13, [r15 + 1]
		jmp .kpst_bs

    .kpst_scan:
        cmp r13, r12
        jae .kpst_nf
        mov rsi, r13
        shl rsi, 6
        add rsi, qword [rbx + KidxPager.chunk_dir_off]
        mov rdi, rbx
        mov edx, fmt.KidxChunkEntry.SIZE
        call pager_read
        test rax, rax
        jz .kpst_nf
        cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .kpst_nx
        mov ecx, dword [rsp + 0]
        cmp ecx, -1
        je .kpst_chk_t
        cmp ecx, dword [rax + fmt.KidxChunkEntry.source_id]
        jne .kpst_nx
    .kpst_chk_t:
        mov rcx, qword [rsp + 8]
        cmp qword [rax + fmt.KidxChunkEntry.tick_max], rcx
        jb .kpst_nx

        mov rdi, rbp
        mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
        mov edx, fmt.KTR_COL_TICK
        call rdr.seek_chunk_u64
        test rax, rax
        js .kpst_nx
        mov rdi, qword [rsp + 16]
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
        xor eax, eax
        jmp .kpst_ret
    .kpst_nx:
        inc r13
        jmp .kpst_scan
    .kpst_nf:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .kpst_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- pager_seek_pos ----
    // pager_seek_pos(rdi=KidxPager*, rsi=KtrReader*, rdx=source_id, rcx=target_seq, r8=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    pager_seek_pos:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 32
        mov qword [rsp + 0], rdx        // source_id
        mov qword [rsp + 8], rcx        // target_seq
        mov qword [rsp + 16], r8        // KidxPos*

        mov rbx, rdi                    // KidxPager*
        mov rbp, rsi                    // KtrReader*
        mov r12d, dword [rbx + KidxPager.chunk_count]
        test r12d, r12d
        jz .kpsp_nf

        xor r13d, r13d                  // lo = 0
        mov r14, r12                    // hi = chunk_count
	.kpsp_bs:
		cmp r13, r14
		jae .kpsp_scan
		mov r15, r13
		add r15, r14
		shr r15, 1                      // mid
		mov qword [rsp + 24], r15       // save mid
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpsp_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		je .kpsp_bs_cmp

		// Non-event chunk at mid: probe right (mid+1..hi-1), then left (mid-1..lo)
	.kpsp_probe_r:
		inc r15
		cmp r15, r14
		jae .kpsp_probe_l_init
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpsp_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		jne .kpsp_probe_r
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.last_seq], rcx
		jb .kpsp_bs_r
		mov r14, qword [rsp + 24]       // [mid, probe) are all non-event
		jmp .kpsp_bs

	.kpsp_probe_l_init:
		mov r15, qword [rsp + 24]
	.kpsp_probe_l:
		cmp r15, r13
		jbe .kpsp_no_ev                 // no event chunk in [lo, hi)
		dec r15
		mov rsi, r15
		shl rsi, 6
		add rsi, qword [rbx + KidxPager.chunk_dir_off]
		mov rdi, rbx
		mov edx, fmt.KidxChunkEntry.SIZE
		call pager_read
		test rax, rax
		jz .kpsp_nf
		cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
		jne .kpsp_probe_l
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.last_seq], rcx
		jb .kpsp_no_ev                  // [lo..probe] < target and (probe..hi) non-event
		mov r14, r15
		jmp .kpsp_bs

	.kpsp_no_ev:
		mov r13, r14
		jmp .kpsp_scan

	.kpsp_bs_cmp:
		mov rcx, qword [rsp + 8]
		cmp qword [rax + fmt.KidxChunkEntry.last_seq], rcx
		jb .kpsp_bs_r
		mov r14, r15
		jmp .kpsp_bs
	.kpsp_bs_r:
		lea r13, [r15 + 1]
		jmp .kpsp_bs

    .kpsp_scan:
        cmp r13, r12
        jae .kpsp_nf
        mov rsi, r13
        shl rsi, 6
        add rsi, qword [rbx + KidxPager.chunk_dir_off]
        mov rdi, rbx
        mov edx, fmt.KidxChunkEntry.SIZE
        call pager_read
        test rax, rax
        jz .kpsp_nf
        cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .kpsp_nx
        mov ecx, dword [rsp + 0]
        cmp ecx, -1
        je .kpsp_chk_s
        cmp ecx, dword [rax + fmt.KidxChunkEntry.source_id]
        jne .kpsp_nx
    .kpsp_chk_s:
        mov rcx, qword [rsp + 8]
        cmp qword [rax + fmt.KidxChunkEntry.last_seq], rcx
        jb .kpsp_nx

        mov rdi, rbp
        mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
        mov edx, fmt.KTR_COL_SEQ
        call rdr.seek_chunk_u64
        test rax, rax
        js .kpsp_nx
        mov rdi, qword [rsp + 16]
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
        xor eax, eax
        jmp .kpsp_ret
    .kpsp_nx:
        inc r13
        jmp .kpsp_scan
    .kpsp_nf:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .kpsp_ret:
        add rsp, 32
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- kidx_scan_chunk_find_next ----
    // kidx_scan_chunk_find_next(rdi=KtrReader*, rsi=chunk_file_off, rdx=KidxQuery*,
    //                           rcx=start_ev, r8=ev_buf, r9=out_event_64)
    //   -> rax = matched ev_idx (>=0) or -1 if not found in this chunk
    // Uses v1.2 per-skip-block kind_mask/write_bloom + selective column decoding (~2-3 us).
    // Falls back cleanly to full-chunk decode on v1.0 / v1.1 / RAW / LZ4 chunks.
    kidx_scan_chunk_find_next:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 104
        mov qword [rsp + 0], rdi        // KtrReader*
        mov qword [rsp + 8], rsi        // chunk_file_off
        mov qword [rsp + 16], rdx       // KidxQuery*
        mov qword [rsp + 24], rcx       // start_ev
        mov qword [rsp + 32], r8        // ev_buf
        mov qword [rsp + 40], r9        // out_event_64

        // Load chunk into KtrReader.scratch_buf in 1 read_at syscall
        call rdr.read_skip_table
        test rax, rax
        jle .scfn_fallback
        mov r10, qword [rsp + 0]
        mov r10, qword [r10 + rdr.KtrReader.scratch_buf]
        mov qword [rsp + 80], r10       // chunk_base
        test dword [r10 + 96 + fmt.KtrColBatchHdr.flags], fmt.KTR_BATCH_HAS_SKIP_META
        jz .scfn_fallback

        mov qword [rsp + 48], rax       // skip_count
        movzx r12d, word [r10 + 96 + fmt.KtrColBatchHdr.restart_stride]
        mov qword [rsp + 56], r12       // stride
        mov eax, dword [r10 + 96 + fmt.KtrColBatchHdr.num_events]
        cmp qword [rsp + 24], rax
        jae .scfn_nf

        // Compute filter_col_mask from query predicates
        mov rdx, qword [rsp + 16]
        xor ebx, ebx
        cmp dword [rdx + KidxQuery.kind_filter], 0
        je .scfn_m1
        or ebx, 1 << fmt.KTR_COL_KIND
    .scfn_m1:
        test dword [rdx + KidxQuery.flags], 1
        jz .scfn_m2
        or ebx, 1 << fmt.KTR_COL_EVIDENCE
    .scfn_m2:
        cmp dword [rdx + KidxQuery.addr_space], 0
        je .scfn_m3
        or ebx, 1 << fmt.KTR_COL_ADDR_SPACE
    .scfn_m3:
        cmp qword [rdx + KidxQuery.pc_max], 0
        je .scfn_m4
        or ebx, 1 << fmt.KTR_COL_PC
    .scfn_m4:
        cmp qword [rdx + KidxQuery.addr_max], 0
        je .scfn_m5
        or ebx, 1 << fmt.KTR_COL_ADDR
    .scfn_m5:
        test ebx, ebx
        jnz .scfn_have_mask
        mov ebx, 0x7ff
    .scfn_have_mask:
        mov qword [rsp + 64], rbx       // filter_col_mask

        // Compute start_blk = start_ev / stride, start_in_blk = start_ev % stride
        mov rax, qword [rsp + 24]
        xor edx, edx
        div r12
        mov r13, rax                    // cur_blk
        mov r14, rdx                    // start_in_blk

    .scfn_blk_lp:
        cmp r13, qword [rsp + 48]
        jae .scfn_nf
        mov rax, r13
        shl rax, 6
        mov r10, qword [rsp + 80]
        lea rbp, [r10 + 272 + rax]      // &skip_table[cur_blk]

        // Filter via skip_table[cur_blk].kind_mask & write_bloom
        mov rdx, qword [rsp + 16]
        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .scfn_chk_wb
        cmp ecx, 32
        jae .scfn_chk_wb
        mov eax, 1
        shl eax, cl
        test dword [rbp + fmt.KtrColSkipEntry.kind_mask], eax
        jz .scfn_next_blk
    .scfn_chk_wb:
        test dword [rdx + KidxQuery.flags], 1
        jz .scfn_dec_blk
        cmp dword [rbp + fmt.KtrColSkipEntry.write_bloom], 0
        je .scfn_next_blk

    .scfn_dec_blk:
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        mov rdx, r13
        mov rcx, qword [rsp + 32]
        mov r8, qword [rsp + 64]        // filter_col_mask
        call rdr.decode_skip_block
        test rax, rax
        jle .scfn_next_blk
        mov qword [rsp + 72], rax       // blk_cnt

        mov rdx, qword [rsp + 16]       // KidxQuery*
        mov r8, qword [rsp + 32]        // ev_buf
        mov r15, r14                    // i = start_in_blk
    .scfn_ev_lp:
        cmp r15, qword [rsp + 72]
        jae .scfn_next_blk
        mov r9, r15
        shl r9, 6
        add r9, r8

        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .scfn_p_as
        movzx eax, word [r9 + ev.KtrEvent.kind]
        cmp eax, ecx
        jne .scfn_ev_nx
    .scfn_p_as:
        mov ecx, dword [rdx + KidxQuery.addr_space]
        test ecx, ecx
        jz .scfn_p_wr
        cmp dword [r9 + ev.KtrEvent.addr_space_id], ecx
        jne .scfn_ev_nx
    .scfn_p_wr:
        test dword [rdx + KidxQuery.flags], 1
        jz .scfn_p_pc
        test word [r9 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .scfn_ev_nx
    .scfn_p_pc:
        mov rcx, qword [rdx + KidxQuery.pc_max]
        test rcx, rcx
        jz .scfn_p_addr
        mov rax, qword [r9 + ev.KtrEvent.pc]
        cmp rax, qword [rdx + KidxQuery.pc_min]
        jb .scfn_ev_nx
        cmp rax, rcx
        ja .scfn_ev_nx
    .scfn_p_addr:
        mov rcx, qword [rdx + KidxQuery.addr_max]
        test rcx, rcx
        jz .scfn_hit
        mov rax, qword [r9 + ev.KtrEvent.addr]
        cmp rax, qword [rdx + KidxQuery.addr_min]
        jb .scfn_ev_nx
        cmp rax, rcx
        ja .scfn_ev_nx

    .scfn_hit:
        // Decode remaining columns + source_id if out_event_64 != NULL and filter_col_mask != 0x7ff
        mov rdi, qword [rsp + 40]
        test rdi, rdi
        jz .scfn_ret_idx
        mov r8, qword [rsp + 64]
        cmp r8, 0x7ff
        je .scfn_copy_out
        not r8
        and r8, 0x3ff
        or r8, 0x400                    // remaining cols + source_id
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        mov rdx, r13
        mov rcx, qword [rsp + 32]
        call rdr.decode_skip_block
        test rax, rax
        js .scfn_nf
    .scfn_copy_out:
        mov r9, r15
        shl r9, 6
        add r9, qword [rsp + 32]
        mov rdi, qword [rsp + 40]
        mov rax, qword [r9 + 0]
        mov qword [rdi + 0], rax
        mov rax, qword [r9 + 8]
        mov qword [rdi + 8], rax
        mov rax, qword [r9 + 16]
        mov qword [rdi + 16], rax
        mov rax, qword [r9 + 24]
        mov qword [rdi + 24], rax
        mov rax, qword [r9 + 32]
        mov qword [rdi + 32], rax
        mov rax, qword [r9 + 40]
        mov qword [rdi + 40], rax
        mov rax, qword [r9 + 48]
        mov qword [rdi + 48], rax
        mov rax, qword [r9 + 56]
        mov qword [rdi + 56], rax
    .scfn_ret_idx:
        mov rax, r13
        imul rax, qword [rsp + 56]
        add rax, r15
        jmp .scfn_ret

    .scfn_ev_nx:
        inc r15
        jmp .scfn_ev_lp

    .scfn_next_blk:
        inc r13
        xor r14d, r14d
        jmp .scfn_blk_lp

    .scfn_fallback:
        // v1.0 / v1.1 / RAW / LZ4 fallback: full-chunk decode
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        xor edx, edx
        mov rcx, qword [rsp + 32]
        mov r8d, dword [rdi + rdr.KtrReader.chunk_target]
        test r8d, r8d
        jnz .scfn_fb_rd
        mov r8d, 65536
    .scfn_fb_rd:
        call rdr.read_chunk
        test rax, rax
        jle .scfn_nf
        mov qword [rsp + 72], rax
        mov rdx, qword [rsp + 16]
        mov r8, qword [rsp + 32]
        mov r15, qword [rsp + 24]
    .scfn_fb_lp:
        cmp r15, qword [rsp + 72]
        jae .scfn_nf
        mov r9, r15
        shl r9, 6
        add r9, r8
        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .scfn_fb_as
        movzx eax, word [r9 + ev.KtrEvent.kind]
        cmp eax, ecx
        jne .scfn_fb_nx
    .scfn_fb_as:
        mov ecx, dword [rdx + KidxQuery.addr_space]
        test ecx, ecx
        jz .scfn_fb_wr
        cmp dword [r9 + ev.KtrEvent.addr_space_id], ecx
        jne .scfn_fb_nx
    .scfn_fb_wr:
        test dword [rdx + KidxQuery.flags], 1
        jz .scfn_fb_pc
        test word [r9 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .scfn_fb_nx
    .scfn_fb_pc:
        mov rcx, qword [rdx + KidxQuery.pc_max]
        test rcx, rcx
        jz .scfn_fb_addr
        mov rax, qword [r9 + ev.KtrEvent.pc]
        cmp rax, qword [rdx + KidxQuery.pc_min]
        jb .scfn_fb_nx
        cmp rax, rcx
        ja .scfn_fb_nx
    .scfn_fb_addr:
        mov rcx, qword [rdx + KidxQuery.addr_max]
        test rcx, rcx
        jz .scfn_fb_hit
        mov rax, qword [r9 + ev.KtrEvent.addr]
        cmp rax, qword [rdx + KidxQuery.addr_min]
        jb .scfn_fb_nx
        cmp rax, rcx
        ja .scfn_fb_nx
    .scfn_fb_hit:
        mov rdi, qword [rsp + 40]
        test rdi, rdi
        jz .scfn_fb_ret
        mov rax, qword [r9 + 0]
        mov qword [rdi + 0], rax
        mov rax, qword [r9 + 8]
        mov qword [rdi + 8], rax
        mov rax, qword [r9 + 16]
        mov qword [rdi + 16], rax
        mov rax, qword [r9 + 24]
        mov qword [rdi + 24], rax
        mov rax, qword [r9 + 32]
        mov qword [rdi + 32], rax
        mov rax, qword [r9 + 40]
        mov qword [rdi + 40], rax
        mov rax, qword [r9 + 48]
        mov qword [rdi + 48], rax
        mov rax, qword [r9 + 56]
        mov qword [rdi + 56], rax
    .scfn_fb_ret:
        mov rax, r15
        jmp .scfn_ret
    .scfn_fb_nx:
        inc r15
        jmp .scfn_fb_lp

    .scfn_nf:
        mov rax, -1
    .scfn_ret:
        add rsp, 104
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- kidx_scan_chunk_last_write ----
    // kidx_scan_chunk_last_write(rdi=KtrReader*, rsi=chunk_file_off, rdx=KidxLastWriteReq*,
    //                            rcx=max_ev_excl, r8=ev_buf, r9=out_event_64)
    //   -> rax = matched ev_idx (>=0) or -1 if not found in this chunk
    // Uses 1 read_at into KtrReader.scratch_buf + v1.2 write_bloom + zero-syscall skip-block decode (~2-3 us).
    kidx_scan_chunk_last_write:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 104
        mov qword [rsp + 0], rdi        // KtrReader*
        mov qword [rsp + 8], rsi        // chunk_file_off
        mov qword [rsp + 16], rdx       // KidxLastWriteReq*
        mov eax, ecx
        mov qword [rsp + 24], rax       // max_ev_excl (low 32 bits)
        shr rcx, 32
        mov qword [rsp + 88], rcx       // blk_group_mask (high 32 bits; 0 = all)
        mov qword [rsp + 32], r8        // ev_buf
        mov qword [rsp + 40], r9        // out_event_64

        test rax, rax
        jz .sclw_nf

        call rdr.read_skip_table
        test rax, rax
        jle .sclw_fallback
        mov r10, qword [rsp + 0]
        mov r10, qword [r10 + rdr.KtrReader.scratch_buf]
        mov qword [rsp + 80], r10       // chunk_base
        test dword [r10 + 96 + fmt.KtrColBatchHdr.flags], fmt.KTR_BATCH_HAS_SKIP_META
        jz .sclw_fallback

        mov qword [rsp + 48], rax       // skip_count
        movzx r12d, word [r10 + 96 + fmt.KtrColBatchHdr.restart_stride]
        mov qword [rsp + 56], r12       // stride
        mov eax, dword [r10 + 96 + fmt.KtrColBatchHdr.num_events]
        cmp qword [rsp + 24], rax
        jb .sclw_have_max
        mov qword [rsp + 24], rax
    .sclw_have_max:
        mov rax, qword [rsp + 24]
        test rax, rax
        jz .sclw_nf
        dec rax                         // max_ev_incl = max_ev_excl - 1
        mov qword [rsp + 64], rax

        // Compute 32-bit write_bloom bit for target_addr's 8-byte word
        mov rdx, qword [rsp + 16]
        mov rcx, qword [rdx + KidxLastWriteReq.target_addr]
        and rcx, -8
        mov rax, rcx
        shr rcx, 3
        shr rax, 9
        xor rcx, rax
        and ecx, 31
        mov eax, 1
        shl eax, cl
        mov qword [rsp + 72], rax       // bloom_bit

        // start_blk = max_ev_incl / stride
        mov rax, qword [rsp + 64]
        xor edx, edx
        div r12
        mov r13, rax                    // cur_blk

    .sclw_blk_lp:
        // v2 512-event block-group filter (skips empty chunk regions in 1 cycle)
        mov rdx, qword [rsp + 88]
        test rdx, rdx
        jz .sclw_chk_bloom
        mov rcx, r13
        shr rcx, 2
        cmp rcx, 7
        jbe .sclw_grp_ok
        mov ecx, 7
    .sclw_grp_ok:
        mov eax, 1
        shl eax, cl
        test edx, eax
        jz .sclw_prev_blk
    .sclw_chk_bloom:
        mov rax, r13
        shl rax, 6
        mov r10, qword [rsp + 80]
        lea rbp, [r10 + 272 + rax]
        mov eax, dword [rsp + 72]
        test dword [rbp + fmt.KtrColSkipEntry.write_bloom], eax
        jz .sclw_prev_blk

        // Decode only the 5 filter columns: kind(0), evidence(1), addr_space(5), addr(7), aux(9) = 0x2a3
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        mov rdx, r13
        mov rcx, qword [rsp + 32]
        mov r8d, 0x2a3
        call rdr.decode_skip_block
        test rax, rax
        jle .sclw_prev_blk

        // max_i_in_blk = min(blk_cnt - 1, max_ev_incl - cur_blk * stride)
        dec rax                         // blk_cnt - 1
        mov rcx, r13
        imul rcx, qword [rsp + 56]
        mov rdx, qword [rsp + 64]
        sub rdx, rcx
        cmp rdx, rax
        cmovb rax, rdx
        mov r15, rax                    // i

        mov rdx, qword [rsp + 16]       // KidxLastWriteReq*
        mov r8, qword [rsp + 32]        // ev_buf
        mov r10, qword [rdx + KidxLastWriteReq.target_addr]
        mov r11d, dword [rdx + KidxLastWriteReq.addr_space]
    .sclw_ev_lp:
        mov r9, r15
        shl r9, 6
        add r9, r8
        cmp word [r9 + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
        jne .sclw_ev_prev
        test word [r9 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .sclw_ev_prev
        cmp dword [r9 + ev.KtrEvent.addr_space_id], r11d
        jne .sclw_ev_prev
        mov rcx, qword [r9 + ev.KtrEvent.addr]
        cmp r10, rcx
        jb .sclw_ev_prev
        mov edi, dword [r9 + ev.KtrEvent.aux]
        test edi, edi
        jnz .sclw_hsz
        mov edi, 1
    .sclw_hsz:
        add rcx, rdi
        cmp r10, rcx
        jae .sclw_ev_prev

        // Match! Decode remaining 5 columns + source_id (0x55c) if out_event_64 != NULL
        mov rdi, qword [rsp + 40]
        test rdi, rdi
        jz .sclw_ret_idx
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        mov rdx, r13
        mov rcx, qword [rsp + 32]
        mov r8d, 0x55c
        call rdr.decode_skip_block
        test rax, rax
        js .sclw_nf

        mov r9, r15
        shl r9, 6
        add r9, qword [rsp + 32]
        mov rdi, qword [rsp + 40]
        mov rax, qword [r9 + 0]
        mov qword [rdi + 0], rax
        mov rax, qword [r9 + 8]
        mov qword [rdi + 8], rax
        mov rax, qword [r9 + 16]
        mov qword [rdi + 16], rax
        mov rax, qword [r9 + 24]
        mov qword [rdi + 24], rax
        mov rax, qword [r9 + 32]
        mov qword [rdi + 32], rax
        mov rax, qword [r9 + 40]
        mov qword [rdi + 40], rax
        mov rax, qword [r9 + 48]
        mov qword [rdi + 48], rax
        mov rax, qword [r9 + 56]
        mov qword [rdi + 56], rax
    .sclw_ret_idx:
        mov rax, r13
        imul rax, qword [rsp + 56]
        add rax, r15
        jmp .sclw_ret

    .sclw_ev_prev:
        test r15, r15
        jz .sclw_prev_blk
        dec r15
        jmp .sclw_ev_lp

    .sclw_prev_blk:
        test r13, r13
        jz .sclw_nf
        dec r13
        jmp .sclw_blk_lp

    .sclw_fallback:
        mov rdi, qword [rsp + 0]
        mov rsi, qword [rsp + 8]
        xor edx, edx
        mov rcx, qword [rsp + 32]
        mov r8d, dword [rdi + rdr.KtrReader.chunk_target]
        test r8d, r8d
        jnz .sclw_fb_rd
        mov r8d, 65536
    .sclw_fb_rd:
        call rdr.read_chunk
        test rax, rax
        jle .sclw_nf
        mov rcx, qword [rsp + 24]
        cmp rcx, rax
        cmovb rax, rcx
        test rax, rax
        jz .sclw_nf
        dec rax
        mov rdx, qword [rsp + 16]
        mov r8, qword [rsp + 32]
        mov r10, qword [rdx + KidxLastWriteReq.target_addr]
        mov r11d, dword [rdx + KidxLastWriteReq.addr_space]
    .sclw_fb_lp:
        mov r9, rax
        shl r9, 6
        add r9, r8
        cmp word [r9 + ev.KtrEvent.kind], ev.EVT_MEM_ACCESS
        jne .sclw_fb_prev
        test word [r9 + ev.KtrEvent.evidence_flags], ev.EVID_MEM_WRITE
        jz .sclw_fb_prev
        cmp dword [r9 + ev.KtrEvent.addr_space_id], r11d
        jne .sclw_fb_prev
        mov rcx, qword [r9 + ev.KtrEvent.addr]
        cmp r10, rcx
        jb .sclw_fb_prev
        mov edi, dword [r9 + ev.KtrEvent.aux]
        test edi, edi
        jnz .sclw_fb_hsz
        mov edi, 1
    .sclw_fb_hsz:
        add rcx, rdi
        cmp r10, rcx
        jae .sclw_fb_prev
        mov rdi, qword [rsp + 40]
        test rdi, rdi
        jz .sclw_ret
        mov rcx, qword [r9 + 0]
        mov qword [rdi + 0], rcx
        mov rcx, qword [r9 + 8]
        mov qword [rdi + 8], rcx
        mov rcx, qword [r9 + 16]
        mov qword [rdi + 16], rcx
        mov rcx, qword [r9 + 24]
        mov qword [rdi + 24], rcx
        mov rcx, qword [r9 + 32]
        mov qword [rdi + 32], rcx
        mov rcx, qword [r9 + 40]
        mov qword [rdi + 40], rcx
        mov rcx, qword [r9 + 48]
        mov qword [rdi + 48], rcx
        mov rcx, qword [r9 + 56]
        mov qword [rdi + 56], rcx
        jmp .sclw_ret
    .sclw_fb_prev:
        test rax, rax
        jz .sclw_nf
        dec rax
        jmp .sclw_fb_lp

    .sclw_nf:
        mov rax, -1
    .sclw_ret:
        add rsp, 104
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- pager_find_next ----
    // pager_find_next(rdi=KidxPager*, rsi=KtrReader*, rdx=KidxQuery*,
    //                      rcx=ev_buf, r8=out_event_64, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    pager_find_next:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 48
        mov qword [rsp + 0], rdx        // KidxQuery*
        mov qword [rsp + 8], rcx        // ev_buf
        mov qword [rsp + 16], r8        // out_event_64
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi                    // KidxPager*
        mov rbp, rsi                    // KtrReader*
        mov r12d, dword [rbx + KidxPager.chunk_count]
        mov r13, qword [rdx + KidxQuery.start_chunk]
        mov r14, qword [rdx + KidxQuery.start_ev]

    .kpfn_lp:
        cmp r13, r12
        jae .kpfn_nf
        mov rsi, r13
        shl rsi, 6
        add rsi, qword [rbx + KidxPager.chunk_dir_off]
        mov rdi, rbx
        mov edx, fmt.KidxChunkEntry.SIZE
        call pager_read
        test rax, rax
        jz .kpfn_nf
        cmp word [rax + fmt.KidxChunkEntry.chunk_kind], fmt.KTR_CHUNK_EVENT_COLUMNS
        jne .kpfn_nx

        mov rdx, qword [rsp + 0]
        mov ecx, dword [rdx + KidxQuery.kind_filter]
        test ecx, ecx
        jz .kpfn_scan
        cmp ecx, 32
        jae .kpfn_scan
        mov r8d, 1
        shl r8d, cl
        test dword [rax + fmt.KidxChunkEntry.kind_mask], r8d
        jz .kpfn_nx

    .kpfn_scan:
        mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
        mov rdi, rbp
        mov rdx, qword [rsp + 0]
        mov rcx, r14
        mov r8, qword [rsp + 8]
        mov r9, qword [rsp + 16]
        call kidx_scan_chunk_find_next
        test rax, rax
        js .kpfn_nx

        mov rdi, qword [rsp + 24]
        test rdi, rdi
        jz .kpfn_ok
        mov qword [rdi + KidxPos.chunk_id], r13
        mov qword [rdi + KidxPos.ev_idx], rax
    .kpfn_ok:
        xor eax, eax
        jmp .kpfn_ret
    .kpfn_nx:
        inc r13
        xor r14d, r14d
        jmp .kpfn_lp
    .kpfn_nf:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .kpfn_ret:
        add rsp, 48
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret

    // ---- pager_last_write ----
    // pager_last_write(rdi=KidxPager*, rsi=KtrReader*, rdx=KidxLastWriteReq*,
    //                       rcx=ev_buf, r8=out_event_64, r9=KidxPos*) -> rax=KTR_OK or KTR_ERR_NOT_FOUND
    pager_last_write:
        push rbx
        push rbp
        push r12
        push r13
        push r14
        push r15
        sub rsp, 64
        mov qword [rsp + 0], rdx        // KidxLastWriteReq*
        mov qword [rsp + 8], rcx        // ev_buf
        mov qword [rsp + 16], r8        // out_event_64
        mov qword [rsp + 24], r9        // KidxPos*

        mov rbx, rdi                    // KidxPager*
        mov rbp, rsi                    // KtrReader*

        // Build key & v2 slot mask (64B cache lines)
        mov rax, qword [rdx + KidxLastWriteReq.target_addr]
        cmp word [rbx + KidxPager.version], fmt.KIDX_VERSION
        jb .kplw_kv1
        mov rcx, rax
        and ecx, 63
        shr ecx, 3
        add ecx, 16
        mov r8d, 1
        shl r8d, cl
        mov qword [rsp + 40], r8        // slot_bit_mask
        shr rax, 6
        mov r8, 0x03ffffffffffffff
        and rax, r8
        mov ecx, dword [rdx + KidxLastWriteReq.addr_space]
        shl rcx, 58
        or rax, rcx
        jmp .kplw_kok
    .kplw_kv1:
        mov qword [rsp + 40], 0
        shr rax, 12
        mov r8, 0x000fffffffffffff
        and rax, r8
        mov ecx, dword [rdx + KidxLastWriteReq.addr_space]
        shl rcx, 52
        or rax, rcx
    .kplw_kok:
        mov qword [rsp + 32], rax       // search_key

        mov r12d, dword [rbx + KidxPager.addr_post_count]
        test r12d, r12d
        jz .kplw_nf

        xor r13d, r13d                  // lo = 0
        mov r14, r12                    // hi = count
    .kplw_ub:
        cmp r13, r14
        jae .kplw_ub_done
        mov r15, r13
        add r15, r14
        shr r15, 1
        mov rsi, r15
        shl rsi, 4
        add rsi, qword [rbx + KidxPager.addr_post_off]
        mov rdi, rbx
        mov edx, fmt.KidxPosting.SIZE
        call pager_read
        test rax, rax
        jz .kplw_nf
        mov rcx, qword [rsp + 32]
        cmp qword [rax + fmt.KidxPosting.key], rcx
        jbe .kplw_ub_r
        mov r14, r15
        jmp .kplw_ub
    .kplw_ub_r:
        lea r13, [r15 + 1]
        jmp .kplw_ub

    .kplw_ub_done:
        test r13, r13
        jz .kplw_nf
        dec r13

    .kplw_plp:
        mov rsi, r13
        shl rsi, 4
        add rsi, qword [rbx + KidxPager.addr_post_off]
        mov rdi, rbx
        mov edx, fmt.KidxPosting.SIZE
        call pager_read
        test rax, rax
        jz .kplw_nf
        mov rcx, qword [rsp + 32]
        cmp qword [rax + fmt.KidxPosting.key], rcx
        jne .kplw_nf

        mov r9d, dword [rax + fmt.KidxPosting.flags]
        test r9d, fmt.KIDX_POST_WRITE
        jz .kplw_prev

        mov rcx, qword [rsp + 40]
        test rcx, rcx
        jz .kplw_cid
        test r9d, ecx
        jz .kplw_prev

    .kplw_cid:
        mov r14d, dword [rax + fmt.KidxPosting.chunk_id]
        mov rdx, qword [rsp + 0]
        cmp r14, qword [rdx + KidxLastWriteReq.before_chunk]
        ja .kplw_prev

        // Compute max_ev_excl (low 32 bits) + v2 blk_group_mask (high 32 bits)
        mov r15d, 0xffffffff
        cmp r14, qword [rdx + KidxLastWriteReq.before_chunk]
        jne .kplw_hint
        mov r15, qword [rdx + KidxLastWriteReq.before_ev]
        test r15, r15
        jz .kplw_prev
        mov eax, 0xffffffff
        cmp r15, rax
        cmova r15, rax
    .kplw_hint:
        cmp qword [rsp + 40], 0
        je .kplw_rd_dir
        mov eax, r9d
        shr eax, 1
        and eax, 0x7fff
        cmp eax, 32767
        jae .kplw_pack_grp
        inc rax
        cmp rax, r15
        cmovb r15, rax
    .kplw_pack_grp:
        mov eax, r9d
        shr eax, 24
        shl rax, 32
        or r15, rax

    .kplw_rd_dir:
        mov rsi, r14
        shl rsi, 6
        add rsi, qword [rbx + KidxPager.chunk_dir_off]
        mov rdi, rbx
        mov edx, fmt.KidxChunkEntry.SIZE
        call pager_read
        test rax, rax
        jz .kplw_nf
        mov rsi, qword [rax + fmt.KidxChunkEntry.file_offset]
        mov rdi, rbp
        mov rdx, qword [rsp + 0]
        mov rcx, r15
        mov r8, qword [rsp + 8]
        mov r9, qword [rsp + 16]
        call kidx_scan_chunk_last_write
        test rax, rax
        js .kplw_prev

        mov rdi, qword [rsp + 24]
        test rdi, rdi
        jz .kplw_ok
        mov qword [rdi + KidxPos.chunk_id], r14
        mov qword [rdi + KidxPos.ev_idx], rax
    .kplw_ok:
        xor eax, eax
        jmp .kplw_ret

    .kplw_prev:
        test r13, r13
        jz .kplw_nf
        dec r13
        jmp .kplw_plp

    .kplw_nf:
        mov rax, fmt.KTR_ERR_NOT_FOUND
    .kplw_ret:
        add rsp, 64
        pop r15
        pop r14
        pop r13
        pop r12
        pop rbp
        pop rbx
        ret
end
end
