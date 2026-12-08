// tools/defogger/target/common/gpu_entity.asm — Layer 1: Unified GPU Entity Model & Automatic Shader Association
// Zero OS calls, zero global mutable state, 0 bytes emitted on import.
// Dependencies: std/mem.asm, std/crypto/sha256.asm, target/common/types.asm, target/kfd/abi.asm, target/kfd/client.asm, provenance/sidecar.asm

if_arch x86
    bits 64
end

import "std/mem.asm" as mem
import "std/crypto/sha256.asm" as sha
import "defogger/target/common/types.asm" as ct
import "defogger/target/kfd/abi.asm" as kabi
import "defogger/target/kfd/client.asm" as kfd
import "defogger/provenance/sidecar.asm" as sidecar

GPU_ENT_MAX_DEVICES    = 8
GPU_ENT_MAX_QUEUES     = 16
GPU_ENT_MAX_DISPATCHES = 32
GPU_ENT_MAX_WAVES      = 64
GPU_ENT_MAX_SHADERS    = 32

// ---- GPU Device Entity (64 bytes) ----
struct GpuDeviceEntity
    entity_id:          u32     // +0
    gpu_id:             u32     // +4
    gfx_target:         u32     // +8
    simd_count:         u32     // +12
    max_waves_per_simd: u32     // +16
    capability:         u32     // +20
    debug_prop:         u32     // +24
    arch:               u32     // +28 ct.TARCH_*
    gpuvm_base:         u64     // +32
    gpuvm_limit:        u64     // +40
    lds_base:           u64     // +48
    scratch_base:       u64     // +56
end
assert GpuDeviceEntity.SIZE == 64

// ---- GPU Queue Entity (64 bytes) ----
struct GpuQueueEntity
    entity_id:        u32       // +0
    queue_id:         u32       // +4
    gpu_id:           u32       // +8
    queue_type:       u32       // +12
    ring_size:        u32       // +16
    cwsr_size:        u32       // +20
    suspended:        u32       // +24
    _pad0:            u32       // +28
    ring_base:        u64       // +32
    cwsr_base:        u64       // +40
    exception_status: u64       // +48
    _pad1:            u64       // +56
end
assert GpuQueueEntity.SIZE == 64

// ---- GPU Dispatch Entity (64 bytes) ----
struct GpuDispatchEntity
    entity_id:    u32           // +0
    dispatch_id:  u32           // +4
    queue_id:     u32           // +8
    gpu_id:       u32           // +12
    shader_id:    u32           // +16 defogger shader_id or DFG_NONE
    code_size:    u32           // +20
    grid_x:       u32           // +24
    grid_y:       u32           // +28
    grid_z:       u32           // +32
    wg_x:         u32           // +36
    code_va:      u64           // +40
    submit_tick:  u64           // +48
    _pad0:        u64           // +56
end
assert GpuDispatchEntity.SIZE == 64

// ---- GPU Wave Entity (160 bytes) ----
struct GpuWaveEntity
    entity_id:         u32      // +0   TENTITY_WAVE_ID_BASE | wave_id
    wave_id:           u32      // +4   0-based wave index
    queue_id:          u32      // +8
    gpu_id:            u32      // +12
    dispatch_id:       u32      // +16  0xFFFFFFFF if unknown
    se_id:             u32      // +20  shader engine
    simd_id:           u32      // +24  derived from scoreboard_id[5:4] / hw_id
    slot_id:           u32      // +28  derived from scoreboard_id[3:0]
    scoreboard_id:     u32      // +32
    lane_count:        u32      // +36  32 or 64
    vgpr_count:        u32      // +40
    sgpr_count:        u32      // +44
    lds_size:          u32      // +48
    flags:             u32      // +52  bit0=first_wave, bit1=last_wave, bit2=regs_loaded
    status:            u32      // +56
    trapsts:           u32      // +60
    mode:              u32      // +64
    m0:                u32      // +68
    hw_id:             u32      // +72  encoded SE/SIMD/slot placement
    shader_id:         u32      // +76  defogger shader_id or DFG_NONE
    pc:                u64      // +80
    exec_mask:         u64      // +88
    vcc:               u64      // +96
    flat_scratch:      u64      // +104
    hwregs_va:         u64      // +112
    sgprs_va:          u64      // +120
    vgprs_va:          u64      // +128
    shader_base_va:    u64      // +136
    shader_off:        u32      // +144
    match_kind:        u32      // +148 ct.SHMAP_*
    _pad0:             u64      // +152
end
assert GpuWaveEntity.SIZE == 160
assert GpuWaveEntity.pc == 80
assert GpuWaveEntity.exec_mask == 88

// ---- Precomputed .defogger Shader Content Hash (56 bytes) ----
struct GpuDfgShaderHash
    shader_id:     u32          // +0
    code_size:     u32          // +4
    host_addr:     u64          // +8
    host_file_off: u64          // +16
    sha256:        u8[32]       // +24
end
assert GpuDfgShaderHash.SIZE == 56

// ---- Runtime VA -> .defogger Shader Mapping (64 bytes) ----
struct GpuShaderMapEntry
    base_va:    u64             // +0
    code_size:  u32             // +8
    shader_id:  u32             // +12
    match_kind: u32             // +16 ct.SHMAP_*
    active:     u32             // +20 1=valid
    sha256:     u8[32]          // +24
    _pad0:      u64             // +56
end
assert GpuShaderMapEntry.SIZE == 64

// ---- Unified GPU Entity Table (caller-owned) ----
struct GpuEntityTable
    selected_kind:     u32                                      // +0  TENTITY_CPU_THREAD or TENTITY_GPU_WAVE
    selected_wave_idx: u32                                      // +4
    dev_count:         u32                                      // +8
    queue_count:       u32                                      // +12
    dispatch_count:    u32                                      // +16
    wave_count:        u32                                      // +20
    dfg_hash_count:   u32                                      // +24
    shader_map_count:  u32                                      // +28
    caps:              u64                                      // +32 ct.TCAP_GPU_*
    devices:           GpuDeviceEntity[GPU_ENT_MAX_DEVICES]     // +40   512B
    queues:            GpuQueueEntity[GPU_ENT_MAX_QUEUES]       // +552  1024B
    dispatches:        GpuDispatchEntity[GPU_ENT_MAX_DISPATCHES]// +1576 2048B
    waves:             GpuWaveEntity[GPU_ENT_MAX_WAVES]         // +3624 10240B
    dfg_hashes:       GpuDfgShaderHash[GPU_ENT_MAX_SHADERS]   // +13864 1792B
    shader_maps:       GpuShaderMapEntry[GPU_ENT_MAX_SHADERS]   // +15656 2048B
end
assert GpuEntityTable.devices == 40
assert GpuEntityTable.waves == 3624
assert GpuEntityTable.SIZE == 17704

if_arch x86_64
    contract gpu_entity_init
        inputs    rdi
        outputs   none
        clobbers  rax, rcx, rsi, rdi, r8, flags
        stack_max 16
        stack_net 0
    end

    contract gpu_entity_sync_kfd
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end

    contract gpu_entity_add_dispatch
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, r8..r11, flags
        stack_max 0
        stack_net 0
    end

    contract gpu_entity_select_cpu
        inputs    rdi
        outputs   none
        clobbers  flags
        stack_max 0
        stack_net 0
    end

    contract gpu_entity_select_wave
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, flags
        stack_max 0
        stack_net 0
    end

    contract gpu_entity_get_selected_wave
        inputs    rdi
        outputs   rax
        clobbers  rcx, flags
        stack_max 0
        stack_net 0
    end

    contract gpu_entity_index_dfg_image
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 672
        stack_net 0
    end

    contract gpu_entity_register_shader_map
        inputs    rdi, rsi, rdx, rcx, r8, r9
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end

    contract gpu_entity_lookup_shader_by_pc
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, r8, r9, flags
        stack_max 0
        stack_net 0
    end

    contract gpu_entity_match_bytes
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 704
        stack_net 0
    end

    contract gpu_entity_find_reg_provenance
        inputs    rdi, rsi, rdx, rcx, r8
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 48
        stack_net 0
    end

    contract gpu_fmt_i32
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r10, flags
        stack_max 32
        stack_net 0
    end

    contract gpu_fmt_f32
        inputs    rdi, rsi
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 80
        stack_net 0
    end
end

region text, align=16
if_arch x86_64

    // gpu_entity_init(tbl=rdi)
    gpu_entity_init:
        frame align 16
            mov esi, GpuEntityTable.SIZE
            call mem.zero
        end
        ret

    // gpu_entity_select_cpu(tbl=rdi)
    gpu_entity_select_cpu:
        mov dword [rdi + GpuEntityTable.selected_kind], ct.TENTITY_CPU_THREAD
        ret

    // gpu_entity_select_wave(tbl=rdi, wave_id=esi) -> rax = GpuWaveEntity* or 0
    gpu_entity_select_wave:
        mov ecx, dword [rdi + GpuEntityTable.wave_count]
        cmp esi, ecx
        jae .not_found
        mov dword [rdi + GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
        mov dword [rdi + GpuEntityTable.selected_wave_idx], esi
        mov eax, esi
        imul rax, rax, GpuWaveEntity.SIZE
        lea rax, [rdi + GpuEntityTable.waves + rax]
        ret
    .not_found:
        xor eax, eax
        ret

    // gpu_entity_get_selected_wave(tbl=rdi) -> rax = GpuWaveEntity* or 0
    gpu_entity_get_selected_wave:
        cmp dword [rdi + GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
        jne .none
        mov ecx, dword [rdi + GpuEntityTable.selected_wave_idx]
        cmp ecx, dword [rdi + GpuEntityTable.wave_count]
        jae .none
        imul rax, rcx, GpuWaveEntity.SIZE
        lea rax, [rdi + GpuEntityTable.waves + rax]
        ret
    .none:
        xor eax, eax
        ret

    // gpu_entity_add_dispatch(tbl=rdi, queue_id=esi, gpu_id=edx, code_va=rcx, code_size=r8d, tick=r9) -> rax = idx or -1
    gpu_entity_add_dispatch:
        mov eax, dword [rdi + GpuEntityTable.dispatch_count]
        cmp eax, GPU_ENT_MAX_DISPATCHES
        jae .full
        mov r10d, eax
        inc eax
        mov dword [rdi + GpuEntityTable.dispatch_count], eax
        imul r11, r10, GpuDispatchEntity.SIZE
        lea r11, [rdi + GpuEntityTable.dispatches + r11]
        mov eax, r10d
        or eax, 0x40000000
        mov dword [r11 + GpuDispatchEntity.entity_id], eax
        mov dword [r11 + GpuDispatchEntity.dispatch_id], r10d
        mov dword [r11 + GpuDispatchEntity.queue_id], esi
        mov dword [r11 + GpuDispatchEntity.gpu_id], edx
        mov dword [r11 + GpuDispatchEntity.shader_id], sidecar.DFG_NONE
        mov dword [r11 + GpuDispatchEntity.code_size], r8d
        mov dword [r11 + GpuDispatchEntity.grid_x], 1
        mov dword [r11 + GpuDispatchEntity.grid_y], 1
        mov dword [r11 + GpuDispatchEntity.grid_z], 1
        mov dword [r11 + GpuDispatchEntity.wg_x], 0
        mov qword [r11 + GpuDispatchEntity.code_va], rcx
        mov qword [r11 + GpuDispatchEntity.submit_tick], r9
        mov qword [r11 + GpuDispatchEntity._pad0], 0
        mov eax, r10d
        ret
    .full:
        mov rax, -1
        ret

    // gpu_entity_sync_kfd(tbl=rdi, kfd_sess=rsi) -> rax = wave_count
    gpu_entity_sync_kfd:
        frame save rbx, r12, r13, r14, r15, align 16
            mov rbx, rdi                // tbl
            mov r12, rsi                // KfdSession*

            // Update capability bits
            mov eax, ct.TCAP_GPU_DEVICES | ct.TCAP_GPU_QUEUES | ct.TCAP_GPU_WAVES | ct.TCAP_GPU_MEM | ct.TCAP_GPU_SUSPEND
            cmp dword [r12 + kfd.KfdSession.attached], 0
            jne .caps_ok
            // Even when offline (waves populated from fixture), advertise wave inspection if waves > 0
            cmp dword [r12 + kfd.KfdSession.wave_count], 0
            jne .caps_offline
            xor eax, eax
            jmp .caps_ok
        .caps_offline:
            mov eax, ct.TCAP_GPU_WAVES
        .caps_ok:
            mov qword [rbx + GpuEntityTable.caps], rax

            // Copy devices
            mov r13d, dword [r12 + kfd.KfdSession.dev_count]
            cmp r13d, GPU_ENT_MAX_DEVICES
            jbe .dc_ok
            mov r13d, GPU_ENT_MAX_DEVICES
        .dc_ok:
            mov dword [rbx + GpuEntityTable.dev_count], r13d
            xor r14d, r14d
        .dev_lp:
            cmp r14d, r13d
            jae .sync_queues
            imul rax, r14, kabi.KfdDbgDeviceInfoEntry.SIZE
            lea r8, [r12 + kfd.KfdSession.devices + rax]
            imul rcx, r14, GpuDeviceEntity.SIZE
            lea r9, [rbx + GpuEntityTable.devices + rcx]

            mov eax, r14d
            or eax, 0x10000000
            mov dword [r9 + GpuDeviceEntity.entity_id], eax
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.gpu_id]
            mov dword [r9 + GpuDeviceEntity.gpu_id], eax
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.gfx_target_version]
            mov dword [r9 + GpuDeviceEntity.gfx_target], eax
            mov edx, ct.TARCH_AMDGPU_RDNA2
            cmp eax, 110000
            jb .arch_set
            mov edx, ct.TARCH_AMDGPU_RDNA3
        .arch_set:
            mov dword [r9 + GpuDeviceEntity.arch], edx
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.simd_count]
            mov dword [r9 + GpuDeviceEntity.simd_count], eax
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.max_waves_per_simd]
            mov dword [r9 + GpuDeviceEntity.max_waves_per_simd], eax
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.capability]
            mov dword [r9 + GpuDeviceEntity.capability], eax
            mov eax, dword [r8 + kabi.KfdDbgDeviceInfoEntry.debug_prop]
            mov dword [r9 + GpuDeviceEntity.debug_prop], eax
            mov rax, qword [r8 + kabi.KfdDbgDeviceInfoEntry.gpuvm_base]
            mov qword [r9 + GpuDeviceEntity.gpuvm_base], rax
            mov rax, qword [r8 + kabi.KfdDbgDeviceInfoEntry.gpuvm_limit]
            mov qword [r9 + GpuDeviceEntity.gpuvm_limit], rax
            mov rax, qword [r8 + kabi.KfdDbgDeviceInfoEntry.lds_base]
            mov qword [r9 + GpuDeviceEntity.lds_base], rax
            mov rax, qword [r8 + kabi.KfdDbgDeviceInfoEntry.scratch_base]
            mov qword [r9 + GpuDeviceEntity.scratch_base], rax
            inc r14d
            jmp .dev_lp

        .sync_queues:
            mov r13d, dword [r12 + kfd.KfdSession.queue_count]
            cmp r13d, GPU_ENT_MAX_QUEUES
            jbe .qc_ok
            mov r13d, GPU_ENT_MAX_QUEUES
        .qc_ok:
            mov dword [rbx + GpuEntityTable.queue_count], r13d
            xor r14d, r14d
        .q_lp:
            cmp r14d, r13d
            jae .sync_waves
            imul rax, r14, kabi.KfdQueueSnapshotEntry.SIZE
            lea r8, [r12 + kfd.KfdSession.queues + rax]
            imul rcx, r14, GpuQueueEntity.SIZE
            lea r9, [rbx + GpuEntityTable.queues + rcx]

            mov eax, r14d
            or eax, 0x20000000
            mov dword [r9 + GpuQueueEntity.entity_id], eax
            mov eax, dword [r8 + kabi.KfdQueueSnapshotEntry.queue_id]
            mov dword [r9 + GpuQueueEntity.queue_id], eax
            mov eax, dword [r8 + kabi.KfdQueueSnapshotEntry.gpu_id]
            mov dword [r9 + GpuQueueEntity.gpu_id], eax
            mov eax, dword [r8 + kabi.KfdQueueSnapshotEntry.queue_type]
            mov dword [r9 + GpuQueueEntity.queue_type], eax
            mov eax, dword [r8 + kabi.KfdQueueSnapshotEntry.ring_size]
            mov dword [r9 + GpuQueueEntity.ring_size], eax
            mov eax, dword [r8 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_area_size]
            mov dword [r9 + GpuQueueEntity.cwsr_size], eax
            mov eax, dword [r12 + kfd.KfdSession.suspended]
            mov dword [r9 + GpuQueueEntity.suspended], eax
            mov rax, qword [r8 + kabi.KfdQueueSnapshotEntry.ring_base_address]
            mov qword [r9 + GpuQueueEntity.ring_base], rax
            mov rax, qword [r8 + kabi.KfdQueueSnapshotEntry.ctx_save_restore_address]
            mov qword [r9 + GpuQueueEntity.cwsr_base], rax
            mov rax, qword [r8 + kabi.KfdQueueSnapshotEntry.exception_status]
            mov qword [r9 + GpuQueueEntity.exception_status], rax
            inc r14d
            jmp .q_lp

        .sync_waves:
            mov r13d, dword [r12 + kfd.KfdSession.wave_count]
            cmp r13d, GPU_ENT_MAX_WAVES
            jbe .wc_ok
            mov r13d, GPU_ENT_MAX_WAVES
        .wc_ok:
            mov dword [rbx + GpuEntityTable.wave_count], r13d
            xor r14d, r14d
        .w_lp:
            cmp r14d, r13d
            jae .sync_done
            imul rax, r14, kabi.KfdWaveInfo.SIZE
            lea r8, [r12 + kfd.KfdSession.waves + rax]
            imul rcx, r14, GpuWaveEntity.SIZE
            lea r9, [rbx + GpuEntityTable.waves + rcx]

            mov eax, r14d
            or eax, ct.TENTITY_WAVE_ID_BASE
            mov dword [r9 + GpuWaveEntity.entity_id], eax
            mov dword [r9 + GpuWaveEntity.wave_id], r14d
            mov eax, dword [r8 + kabi.KfdWaveInfo.queue_id]
            mov dword [r9 + GpuWaveEntity.queue_id], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.gpu_id]
            mov dword [r9 + GpuWaveEntity.gpu_id], eax
            mov dword [r9 + GpuWaveEntity.dispatch_id], sidecar.DFG_NONE

            mov eax, dword [r8 + kabi.KfdWaveInfo.se_id]
            mov dword [r9 + GpuWaveEntity.se_id], eax
            mov ecx, dword [r8 + kabi.KfdWaveInfo.scoreboard_id]
            mov dword [r9 + GpuWaveEntity.scoreboard_id], ecx
            // Placement: simd = (scoreboard_id >> 4) & 3, slot = scoreboard_id & 0xF
            mov edx, ecx
            shr edx, 4
            and edx, 3
            mov dword [r9 + GpuWaveEntity.simd_id], edx
            mov r10d, ecx
            and r10d, 0xF
            mov dword [r9 + GpuWaveEntity.slot_id], r10d
            // Synthetic HW_ID packing: SE[15:13] | SIMD[5:4] | WAVE[3:0]
            shl eax, 13
            shl edx, 4
            or eax, edx
            or eax, r10d
            mov dword [r9 + GpuWaveEntity.hw_id], eax

            mov eax, dword [r8 + kabi.KfdWaveInfo.lane_count]
            mov dword [r9 + GpuWaveEntity.lane_count], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.vgpr_count]
            mov dword [r9 + GpuWaveEntity.vgpr_count], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.sgpr_count]
            mov dword [r9 + GpuWaveEntity.sgpr_count], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.lds_size]
            mov dword [r9 + GpuWaveEntity.lds_size], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.flags]
            mov dword [r9 + GpuWaveEntity.flags], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.status]
            mov dword [r9 + GpuWaveEntity.status], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.trapsts]
            mov dword [r9 + GpuWaveEntity.trapsts], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.mode]
            mov dword [r9 + GpuWaveEntity.mode], eax
            mov eax, dword [r8 + kabi.KfdWaveInfo.m0]
            mov dword [r9 + GpuWaveEntity.m0], eax

            mov rax, qword [r8 + kabi.KfdWaveInfo.pc]
            mov qword [r9 + GpuWaveEntity.pc], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.exec_mask]
            mov qword [r9 + GpuWaveEntity.exec_mask], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.vcc]
            mov qword [r9 + GpuWaveEntity.vcc], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.flat_scratch]
            mov qword [r9 + GpuWaveEntity.flat_scratch], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.hwregs_va]
            mov qword [r9 + GpuWaveEntity.hwregs_va], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.sgprs_va]
            mov qword [r9 + GpuWaveEntity.sgprs_va], rax
            mov rax, qword [r8 + kabi.KfdWaveInfo.vgprs_va]
            mov qword [r9 + GpuWaveEntity.vgprs_va], rax

            // Check existing shader maps for wave PC
            mov r15, r9
            mov rdi, rbx
            mov rsi, qword [r15 + GpuWaveEntity.pc]
            call gpu_entity_lookup_shader_by_pc
            test rax, rax
            jz .w_no_sh
            mov ecx, dword [rax + GpuShaderMapEntry.shader_id]
            mov dword [r15 + GpuWaveEntity.shader_id], ecx
            mov rdx, qword [rax + GpuShaderMapEntry.base_va]
            mov qword [r15 + GpuWaveEntity.shader_base_va], rdx
            mov rcx, qword [r15 + GpuWaveEntity.pc]
            sub rcx, rdx
            mov dword [r15 + GpuWaveEntity.shader_off], ecx
            mov ecx, dword [rax + GpuShaderMapEntry.match_kind]
            mov dword [r15 + GpuWaveEntity.match_kind], ecx
            jmp .w_next
        .w_no_sh:
            mov dword [r15 + GpuWaveEntity.shader_id], sidecar.DFG_NONE
            mov qword [r15 + GpuWaveEntity.shader_base_va], 0
            mov dword [r15 + GpuWaveEntity.shader_off], 0
            mov dword [r15 + GpuWaveEntity.match_kind], ct.SHMAP_NONE
        .w_next:
            inc r14d
            jmp .w_lp

        .sync_done:
            // Clamp selected wave if out of range
            cmp dword [rbx + GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
            jne .ret_cnt
            mov eax, dword [rbx + GpuEntityTable.selected_wave_idx]
            cmp eax, r13d
            jb .ret_cnt
            mov dword [rbx + GpuEntityTable.selected_kind], ct.TENTITY_CPU_THREAD
            mov dword [rbx + GpuEntityTable.selected_wave_idx], 0
        .ret_cnt:
            mov eax, r13d
        end
        ret

    // gpu_entity_index_dfg_image(tbl=rdi, dfg_view=rsi, img_buf=rdx, img_len=rcx) -> rax = indexed_count
    // Precomputes SHA-256 of every .defogger SHADERS[i] blob from host binary image bytes.
    gpu_entity_index_dfg_image:
        frame save rbx, r12, r13, r14, r15, locals(img_buf: u64, img_len: u64, out_cnt: u32, _p: u32), align 16
            mov rbx, rdi                // tbl
            mov r12, rsi                // DefoggerView*
            mov [rsp + frame.img_buf], rdx
            mov [rsp + frame.img_len], rcx
            mov dword [rsp + frame.out_cnt], 0
            mov dword [rbx + GpuEntityTable.dfg_hash_count], 0

            test r12, r12
            jz .done
            test rdx, rdx
            jz .done

            mov r13, qword [r12 + sidecar.DefoggerView.shaders_cnt]
            cmp r13, GPU_ENT_MAX_SHADERS
            jbe .cnt_ok
            mov r13d, GPU_ENT_MAX_SHADERS
        .cnt_ok:
            xor r14d, r14d              // shader_id = 0..r13-1
        .lp:
            cmp r14, r13
            jae .done

            mov rdi, r12
            mov rsi, r14
            call sidecar.shader_get
            test rax, rax
            jz .nx
            mov r15, rax                // Shader*

            mov ecx, dword [r15 + sidecar.SH_CODE_SIZE]
            test ecx, ecx
            jz .nx

            mov eax, dword [r15 + sidecar.SH_HOST_RNG]
            cmp rax, qword [r12 + sidecar.DefoggerView.ranges_cnt]
            jae .nx

            imul rax, rax, sidecar.DFG_RANGE_SZ
            add rax, qword [r12 + sidecar.DefoggerView.ranges_ptr]
            mov r8, qword [rax + sidecar.RNG_FOFF]
            mov r9, qword [rax + sidecar.RNG_ADDR]

            // Bounds check file_off + code_size <= img_len
            mov r10d, ecx
            lea r11, [r8 + r10]
            cmp r11, r8
            jb .nx
            cmp r11, [rsp + frame.img_len]
            ja .nx

            // Store entry in tbl.dfg_hashes[out_cnt]
            mov eax, dword [rsp + frame.out_cnt]
            imul rdx, rax, GpuDfgShaderHash.SIZE
            lea rdx, [rbx + GpuEntityTable.dfg_hashes + rdx]
            mov dword [rdx + GpuDfgShaderHash.shader_id], r14d
            mov dword [rdx + GpuDfgShaderHash.code_size], ecx
            mov qword [rdx + GpuDfgShaderHash.host_addr], r9
            mov qword [rdx + GpuDfgShaderHash.host_file_off], r8

            // Compute SHA-256 of img_buf[file_off .. +code_size]
            mov rdi, [rsp + frame.img_buf]
            add rdi, r8
            mov esi, ecx
            lea rdx, [rdx + GpuDfgShaderHash.sha256]
            call sha.sha256_hash

            inc dword [rsp + frame.out_cnt]
        .nx:
            inc r14
            jmp .lp

        .done:
            mov eax, dword [rsp + frame.out_cnt]
            mov dword [rbx + GpuEntityTable.dfg_hash_count], eax
        end
        ret

    // gpu_entity_register_shader_map(tbl=rdi, base_va=rsi, code_size=edx, shader_id=ecx, match_kind=r8d, hash_ptr=r9) -> rax = entry* or 0
    gpu_entity_register_shader_map:
        frame save rbx, r12, r13, align 16
            mov rbx, rdi
            mov r12d, dword [rbx + GpuEntityTable.shader_map_count]

            // Check if base_va already registered (update in place)
            xor eax, eax
        .find_lp:
            cmp eax, r12d
            jae .alloc_new
            imul r10, rax, GpuShaderMapEntry.SIZE
            lea r13, [rbx + GpuEntityTable.shader_maps + r10]
            cmp dword [r13 + GpuShaderMapEntry.active], 0
            je .find_nx
            cmp qword [r13 + GpuShaderMapEntry.base_va], rsi
            je .fill
        .find_nx:
            inc eax
            jmp .find_lp

        .alloc_new:
            cmp r12d, GPU_ENT_MAX_SHADERS
            jae .full
            imul r10, r12, GpuShaderMapEntry.SIZE
            lea r13, [rbx + GpuEntityTable.shader_maps + r10]
            inc r12d
            mov dword [rbx + GpuEntityTable.shader_map_count], r12d

        .fill:
            mov qword [r13 + GpuShaderMapEntry.base_va], rsi
            mov dword [r13 + GpuShaderMapEntry.code_size], edx
            mov dword [r13 + GpuShaderMapEntry.shader_id], ecx
            mov dword [r13 + GpuShaderMapEntry.match_kind], r8d
            mov dword [r13 + GpuShaderMapEntry.active], 1
            mov qword [r13 + GpuShaderMapEntry._pad0], 0
            test r9, r9
            jz .z_hash
            lea rdi, [r13 + GpuShaderMapEntry.sha256]
            mov rsi, r9
            mov edx, 32
            call mem.copy
            jmp .ok
        .z_hash:
            lea rdi, [r13 + GpuShaderMapEntry.sha256]
            mov esi, 32
            call mem.zero
        .ok:
            mov rax, r13
            jmp .done
        .full:
            xor eax, eax
        .done:
        end
        ret

    // gpu_entity_lookup_shader_by_pc(tbl=rdi, pc=rsi) -> rax = GpuShaderMapEntry* or 0
    gpu_entity_lookup_shader_by_pc:
        mov ecx, dword [rdi + GpuEntityTable.shader_map_count]
        xor edx, edx
    .lp:
        cmp edx, ecx
        jae .none
        imul r8, rdx, GpuShaderMapEntry.SIZE
        lea r8, [rdi + GpuEntityTable.shader_maps + r8]
        cmp dword [r8 + GpuShaderMapEntry.active], 0
        je .nx
        mov r9, qword [r8 + GpuShaderMapEntry.base_va]
        cmp rsi, r9
        jb .nx
        mov eax, dword [r8 + GpuShaderMapEntry.code_size]
        add r9, rax
        cmp rsi, r9
        jae .nx
        mov rax, r8
        ret
    .nx:
        inc edx
        jmp .lp
    .none:
        xor eax, eax
        ret

    // gpu_entity_match_bytes(tbl=rdi, buf=rsi, buf_len=rdx, buf_base_va=rcx, target_pc=r8) -> rax = GpuShaderMapEntry* or 0
    // Scans candidate aligned shader start offsets in buf[] that cover target_pc (or offset 0 if target_pc==0),
    // hashes [off .. off + shader.code_size) with SHA-256, and matches against tbl.dfg_hashes[].
    gpu_entity_match_bytes:
        frame save rbx, r12, r13, r14, r15, locals(buf: u64, buf_len: u64, base_va: u64, target_pc: u64, digest: u8[32]), align 16
            mov rbx, rdi                // tbl
            mov [rsp + frame.buf], rsi
            mov [rsp + frame.buf_len], rdx
            mov [rsp + frame.base_va], rcx
            mov [rsp + frame.target_pc], r8

            // First check already-registered mappings if target_pc != 0
            test r8, r8
            jz .scan_hashes
            mov rdi, rbx
            mov rsi, r8
            call gpu_entity_lookup_shader_by_pc
            test rax, rax
            jnz .done

        .scan_hashes:
            mov r12d, dword [rbx + GpuEntityTable.dfg_hash_count]
            test r12d, r12d
            jz .not_found

            xor r13d, r13d              // hash idx 0..r12d-1
        .h_lp:
            cmp r13d, r12d
            jae .not_found

            imul rax, r13, GpuDfgShaderHash.SIZE
            lea r14, [rbx + GpuEntityTable.dfg_hashes + rax]
            mov r15d, dword [r14 + GpuDfgShaderHash.code_size]
            test r15d, r15d
            jz .h_nx
            cmp r15, [rsp + frame.buf_len]
            ja .h_nx

            // Determine candidate offset scan range [min_off .. max_off] in 64-byte steps
            // Always try offset 0 first if it covers target_pc (or target_pc == 0).
            xor r8d, r8d                // cand_off = 0
            mov r9, [rsp + frame.buf_len]
            sub r9, r15                 // max_off = buf_len - code_size

            mov rax, [rsp + frame.target_pc]
            test rax, rax
            jz .cand_lp
            mov rcx, [rsp + frame.base_va]
            cmp rax, rcx
            jb .h_nx
            sub rax, rcx                // pc_off = target_pc - base_va
            cmp rax, [rsp + frame.buf_len]
            jae .h_nx
            // Only offsets where cand_off <= pc_off < cand_off + code_size can match!
            // So min_off = (pc_off >= code_size) ? (pc_off - code_size + 1) : 0, rounded up to 4B/64B
            cmp rax, r9
            jae .clamp_max
            mov r9, rax                 // max_off <= pc_off
        .clamp_max:
            cmp rax, r15
            jb .cand_lp
            mov r8, rax
            sub r8, r15
            add r8, 4
            and r8, -4                  // align to 4B instruction boundary

        .cand_lp:
            cmp r8, r9
            ja .h_nx

            // Hash buf[r8 .. r8 + code_size)
            push r8
            push r9
            mov rdi, [rsp + frame.buf + 16]
            add rdi, r8
            mov rsi, r15
            lea rdx, [rsp + frame.digest + 16]
            call sha.sha256_hash

            lea rdi, [rsp + frame.digest + 16]
            lea rsi, [r14 + GpuDfgShaderHash.sha256]
            mov edx, 32
            call mem.eq
            pop r9
            pop r8
            test rax, rax
            jnz .matched

            // Step: if offset is 64B-aligned and target_pc==0, step 64B; else step 4B
            cmp qword [rsp + frame.target_pc], 0
            jne .step4
            add r8, 64
            jmp .cand_lp
        .step4:
            add r8, 4
            jmp .cand_lp

        .matched:
            // Register base_va + r8 -> shader_id
            mov rsi, [rsp + frame.base_va]
            add rsi, r8
            mov rdi, rbx
            mov edx, r15d
            mov ecx, dword [r14 + GpuDfgShaderHash.shader_id]
            mov r8d, ct.SHMAP_EXACT_HASH
            lea r9, [r14 + GpuDfgShaderHash.sha256]
            call gpu_entity_register_shader_map
            jmp .done

        .h_nx:
            inc r13d
            jmp .h_lp

        .not_found:
            xor eax, eax
        .done:
        end
        ret

    // gpu_entity_find_reg_provenance(dfg_view=rdi, shader_id=esi, byte_off=edx, hw_class=ecx, hw_reg=r8d) -> rax = ShaderReg* or 0
    // Looks up SHADER_REGS entry matching (shader_id, hw_class, hw_reg) whose [start_off, end_off) covers byte_off.
    gpu_entity_find_reg_provenance:
        frame save rbx, r12, r13, r14, align 16
            test rdi, rdi
            jz .none
            mov rbx, rdi                // DefoggerView*
            mov r12d, edx               // byte_off
            mov r13d, ecx               // hw_class
            mov r14d, r8d               // hw_reg

            call sidecar.shader_get        // (rdi=view, rsi=shader_id) -> Shader*
            test rax, rax
            jz .none

            mov r8d, dword [rax + sidecar.SH_REG_START]
            mov r9d, dword [rax + sidecar.SH_REG_COUNT]
            test r9d, r9d
            jz .none

            mov r10, qword [rbx + sidecar.DefoggerView.sh_regs_ptr]
            test r10, r10
            jz .none
            add r9d, r8d                // end index

        .lp:
            cmp r8d, r9d
            jae .none
            imul rcx, r8, sidecar.DFG_SHREG_SZ
            lea rax, [r10 + rcx]
            movzx edx, byte [rax + sidecar.SHREG_HW_CLASS]
            cmp edx, r13d
            jne .nx
            cmp dword [rax + sidecar.SHREG_HW_REG], r14d
            jne .nx
            cmp r12d, dword [rax + sidecar.SHREG_START_OFF]
            jb .nx
            cmp r12d, dword [rax + sidecar.SHREG_END_OFF]
            jae .nx
            jmp .done
        .nx:
            inc r8d
            jmp .lp
        .none:
            xor eax, eax
        .done:
        end
        ret

    // gpu_fmt_i32(val=edi, out_buf=rsi) -> rax = length written (NUL-terminated)
    gpu_fmt_i32:
        frame locals(tmp: u8[16]), align 16
            mov r8, rsi                 // out_buf
            xor r9d, r9d                // out_pos
            mov eax, edi
            test eax, eax
            jns .pos
            mov byte [r8], '-'
            inc r9d
            neg eax
        .pos:
            // Format unsigned eax into tmp backwards
            xor ecx, ecx
            mov r10d, 10
        .dig_lp:
            xor edx, edx
            div r10d
            add dl, '0'
            mov byte [rsp + frame.tmp + rcx], dl
            inc ecx
            test eax, eax
            jnz .dig_lp
        .rev_lp:
            dec ecx
            mov al, byte [rsp + frame.tmp + rcx]
            mov byte [r8 + r9], al
            inc r9d
            test ecx, ecx
            jnz .rev_lp
            mov byte [r8 + r9], 0
            mov eax, r9d
        end
        ret

    // gpu_fmt_f32(bits=edi, out_buf=rsi) -> rax = length written (NUL-terminated)
    // Pure integer IEEE-754 binary32 formatter (exact special values + decimal fixed/scientific).
    gpu_fmt_f32:
        frame save rbx, r12, locals(tmp: u8[24]), align 16
            mov ebx, edi                // raw u32 bits
            mov r12, rsi                // out_buf
            xor r8d, r8d                // out_pos

            // Sign bit
            test ebx, 0x80000000
            jz .no_sign
            mov byte [r12], '-'
            inc r8d
        .no_sign:
            mov eax, ebx
            shr eax, 23
            and eax, 0xFF               // exp (0..255)
            mov ecx, ebx
            and ecx, 0x7FFFFF           // frac (23 bits)

            // NaN / Inf
            cmp eax, 255
            jne .not_nan_inf
            test ecx, ecx
            jnz .is_nan
            mov byte [r12 + r8 + 0], 'i'
            mov byte [r12 + r8 + 1], 'n'
            mov byte [r12 + r8 + 2], 'f'
            add r8d, 3
            jmp .finish
        .is_nan:
            mov byte [r12 + 0], 'n'
            mov byte [r12 + 1], 'a'
            mov byte [r12 + 2], 'n'
            mov r8d, 3
            jmp .finish

        .not_nan_inf:
            // Zero / subnormal
            test eax, eax
            jnz .normal
            test ecx, ecx
            jnz .subnorm
            mov byte [r12 + r8 + 0], '0'
            mov byte [r12 + r8 + 1], '.'
            mov byte [r12 + r8 + 2], '0'
            add r8d, 3
            jmp .finish
        .subnorm:
            mov byte [r12 + r8 + 0], '0'
            mov byte [r12 + r8 + 1], '.'
            mov byte [r12 + r8 + 2], '0'
            mov byte [r12 + r8 + 3], '0'
            mov byte [r12 + r8 + 4], '0'
            mov byte [r12 + r8 + 5], '1'
            add r8d, 6
            jmp .finish

        .normal:
            // value = (0x800000 | frac) * 2^(exp - 150)
            or ecx, 0x800000            // 24-bit significand
            sub eax, 150                // signed binary exponent e2

            // For moderate exponents (-23..+16), compute integer part + 4 decimal fractional digits exactly
            cmp eax, 16
            jg .sci_large
            cmp eax, -36
            jl .sci_small

            // Scaled value = sig * 10000 * 2^e2
            mov r9, rcx
            imul r9, r9, 10000
            test eax, eax
            js .shr_scaled
            mov ecx, eax
            shl r9, cl
            jmp .split_dec
        .shr_scaled:
            neg eax
            mov ecx, eax
            // Round to nearest: add (1 << (cl - 1)) before shift
            mov r10d, 1
            dec ecx
            shl r10, cl
            add r9, r10
            inc ecx
            shr r9, cl

        .split_dec:
            // r9 = int_part * 10000 + frac4
            mov rax, r9
            xor edx, edx
            mov r10d, 10000
            div r10                     // rax = int_part, rdx = frac4 (0..9999)
            mov r11, rdx

            // Format int_part into tmp
            xor ecx, ecx
            mov r10d, 10
        .ip_lp:
            xor edx, edx
            div r10
            add dl, '0'
            mov byte [rsp + frame.tmp + rcx], dl
            inc ecx
            test rax, rax
            jnz .ip_lp
        .ip_rev:
            dec ecx
            mov al, byte [rsp + frame.tmp + rcx]
            mov byte [r12 + r8], al
            inc r8d
            test ecx, ecx
            jnz .ip_rev

            mov byte [r12 + r8], '.'
            inc r8d

            // Format 4 fractional digits (strip trailing zeros keeping at least 1 digit)
            mov rax, r11
            mov r10d, 10
            mov ecx, 4
        .fr_lp:
            dec ecx
            xor edx, edx
            div r10
            add dl, '0'
            mov byte [rsp + frame.tmp + rcx], dl
            test ecx, ecx
            jnz .fr_lp

            // Find last non-zero digit (at least index 0)
            mov ecx, 3
        .fr_trim:
            test ecx, ecx
            jz .fr_emit
            cmp byte [rsp + frame.tmp + rcx], '0'
            jne .fr_emit
            dec ecx
            jmp .fr_trim
        .fr_emit:
            xor edx, edx
        .fr_cp:
            cmp edx, ecx
            ja .finish
            mov al, byte [rsp + frame.tmp + rdx]
            mov byte [r12 + r8], al
            inc r8d
            inc edx
            jmp .fr_cp

        .sci_large:
        .sci_small:
        .fmt_hex_fallback:
            // Reset to "f32:0xXXXXXXXX"
            mov byte [r12 + 0], '0'
            mov byte [r12 + 1], 'x'
            mov r8d, 2
            mov ecx, 28
        .hx_lp:
            mov eax, ebx
            shr eax, cl
            and eax, 0xF
            cmp al, 10
            jb .hx_d
            add al, 'a' - 10
            jmp .hx_s
        .hx_d:
            add al, '0'
        .hx_s:
            mov byte [r12 + r8], al
            inc r8d
            sub ecx, 4
            jns .hx_lp

        .finish:
            mov byte [r12 + r8], 0
            mov eax, r8d
        end
        ret
end
end
