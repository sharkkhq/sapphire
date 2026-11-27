// Kyogre Standard Library — Layer 1: Composable Direct3D 12 Runtime Helpers (AArch64)
// Zero Win32/PE hard dependencies: imports only Layer 0 d3d12.asm & dxgi.asm.
// Emits 0 bytes on import. Caller owns all COM objects and synchronization handles.

if_arch aarch64

import "d3d12.asm" as d3d
import "dxgi.asm" as dxgi

region text, align=16

// ---- Standard D3D12 / DXGI COM IIDs (PC-relative inside text region) ----
align 4
iid_IDXGIFactory4:
    dword 0x1bc6ea02
    word  0xef36, 0x464f
    byte  0xbf, 0x0c, 0x21, 0xca, 0x39, 0xe5, 0x16, 0x8a

iid_IDXGISwapChain3:
    dword 0x94d99bdb
    word  0xf1f8, 0x4ab0
    byte  0xb2, 0x36, 0x7d, 0xa0, 0x17, 0x0e, 0xda, 0xb1

iid_ID3D12Device:
    dword 0x189819f1
    word  0x1db6, 0x4b57
    byte  0xbe, 0x54, 0x18, 0x21, 0x33, 0x9b, 0x85, 0xf7

iid_ID3D12CommandQueue:
    dword 0x0ec870a6
    word  0x5d7e, 0x4c22
    byte  0x8c, 0xfc, 0x5b, 0xaa, 0xe0, 0x76, 0x16, 0xed

iid_ID3D12CommandAllocator:
    dword 0x6102dee4
    word  0xaf59, 0x4b09
    byte  0xb9, 0x99, 0xb4, 0x4d, 0x73, 0xf0, 0x9b, 0x24

iid_ID3D12GraphicsCommandList:
    dword 0x5b160d0f
    word  0xac1b, 0x4185
    byte  0x8b, 0xa8, 0xb3, 0xae, 0x42, 0xa5, 0xa4, 0x55

iid_ID3D12DescriptorHeap:
    dword 0x8efb471d
    word  0x616c, 0x4f49
    byte  0x90, 0xf7, 0x12, 0x7b, 0xb7, 0x63, 0xfa, 0x51

iid_ID3D12Resource:
    dword 0x696442be
    word  0xa72e, 0x4059
    byte  0xbc, 0x79, 0x5b, 0x5c, 0x98, 0x04, 0x0f, 0xad

iid_ID3D12Fence:
    dword 0x0a753dcf
    word  0xc4d8, 0x4b91
    byte  0xad, 0xf6, 0xbe, 0x5a, 0x60, 0xd9, 0x5a, 0x76

iid_ID3D12RootSignature:
    dword 0xc54a6b66
    word  0x72df, 0x4ee8
    byte  0x8b, 0xe5, 0xa9, 0x46, 0xa1, 0x42, 0x92, 0x14

iid_ID3D12PipelineState:
    dword 0x765a30f3
    word  0xf624, 0x4c6f
    byte  0xa8, 0x28, 0xac, 0xe9, 0x48, 0x62, 0x24, 0x45

// ---- Composable D3D12 Helper Routines ----

// d3d12_get_cpu_handle(x0 = ID3D12DescriptorHeap*) -> x0 = CPU descriptor handle (u64)
// Handles MSVC ARM64 COM struct-return convention (hidden output pointer in x1).
align 4
d3d12_get_cpu_handle:
    frame save x29, x30, locals(out_h: u64) align 16
        str xzr, [sp, frame.out_h]
        add x1, sp, frame.out_h
        vcall x0, d3d.ID3D12DH_GET_CPU_START using x8
        ldr x0, [sp, frame.out_h]
    end
    ret

// d3d12_transition(x0 = ID3D12GraphicsCommandList*, x1 = ID3D12Resource*, x2 = before, x3 = after)
align 4
d3d12_transition:
    frame save x29, x30, locals(bar: d3d.D3d12ResourceBarrier) align 16
        str wzr, [sp, frame.bar + d3d.D3d12ResourceBarrier.type]
        str wzr, [sp, frame.bar + d3d.D3d12ResourceBarrier.flags]
        str x1,  [sp, frame.bar + d3d.D3d12ResourceBarrier.resource]
        mov w9, d3d.D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES
        str w9,  [sp, frame.bar + d3d.D3d12ResourceBarrier.subresource]
        str w2,  [sp, frame.bar + d3d.D3d12ResourceBarrier.state_before]
        str w3,  [sp, frame.bar + d3d.D3d12ResourceBarrier.state_after]
        str wzr, [sp, frame.bar + d3d.D3d12ResourceBarrier._pad0]
        mov x1, 1
        add x2, sp, frame.bar
        vcall x0, d3d.ID3D12CL_RESOURCE_BARRIER using x8
    end
    ret

// d3d12_create_buffer(x0 = ID3D12Device*, x1 = size_bytes, x2 = heap_type, x3 = init_state, x4 = ID3D12Resource** out) -> x0 = HRESULT
align 4
d3d12_create_buffer:
    frame save x29, x30, locals(hp: d3d.D3d12HeapProperties, _p0: u32, rd: d3d.D3d12ResourceDesc) align 16
        stp xzr, xzr, [sp, 0]
        stp xzr, xzr, [sp, 16]
        stp xzr, xzr, [sp, 32]
        stp xzr, xzr, [sp, 48]
        stp xzr, xzr, [sp, 64]

        str w2, [sp, frame.hp + d3d.D3d12HeapProperties.type]
        mov w9, 1
        str w9, [sp, frame.hp + d3d.D3d12HeapProperties.creation_node_mask]
        str w9, [sp, frame.hp + d3d.D3d12HeapProperties.visible_node_mask]

        mov w9, d3d.D3D12_RESOURCE_DIMENSION_BUFFER
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.dimension]
        str x1, [sp, frame.rd + d3d.D3d12ResourceDesc.width]
        mov w9, 1
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.height]
        strh w9, [sp, frame.rd + d3d.D3d12ResourceDesc.depth_or_array]
        strh w9, [sp, frame.rd + d3d.D3d12ResourceDesc.mip_levels]
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.sample_count]
        mov w9, d3d.D3D12_TEXTURE_LAYOUT_ROW_MAJOR
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.layout]

        mov x7, x4
        mov x4, x3
        add x1, sp, frame.hp
        mov x2, 0
        add x3, sp, frame.rd
        mov x5, 0
        adr x6, iid_ID3D12Resource
        vcall x0, d3d.ID3D12DEV_CREATE_COMMITTED_RES using x8
    end
    ret

// d3d12_create_depth_tex(x0 = ID3D12Device*, x1 = width, x2 = height, x3 = ID3D12Resource** out) -> x0 = HRESULT
align 4
d3d12_create_depth_tex:
    frame save x29, x30, locals(hp: d3d.D3d12HeapProperties, _p0: u32, rd: d3d.D3d12ResourceDesc, cv: d3d.D3d12ClearValue) align 16
        stp xzr, xzr, [sp, 0]
        stp xzr, xzr, [sp, 16]
        stp xzr, xzr, [sp, 32]
        stp xzr, xzr, [sp, 48]
        stp xzr, xzr, [sp, 64]
        stp xzr, xzr, [sp, 80]
        str xzr, [sp, 96]

        mov w9, d3d.D3D12_HEAP_TYPE_DEFAULT
        str w9, [sp, frame.hp + d3d.D3d12HeapProperties.type]
        mov w9, 1
        str w9, [sp, frame.hp + d3d.D3d12HeapProperties.creation_node_mask]
        str w9, [sp, frame.hp + d3d.D3d12HeapProperties.visible_node_mask]

        mov w9, d3d.D3D12_RESOURCE_DIMENSION_TEXTURE2D
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.dimension]
        str x1, [sp, frame.rd + d3d.D3d12ResourceDesc.width]
        str w2, [sp, frame.rd + d3d.D3d12ResourceDesc.height]
        mov w9, 1
        strh w9, [sp, frame.rd + d3d.D3d12ResourceDesc.depth_or_array]
        strh w9, [sp, frame.rd + d3d.D3d12ResourceDesc.mip_levels]
        mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.format]
        mov w9, 1
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.sample_count]
        mov w9, d3d.D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL
        str w9, [sp, frame.rd + d3d.D3d12ResourceDesc.flags]

        mov w9, dxgi.DXGI_FORMAT_D32_FLOAT
        str w9, [sp, frame.cv + d3d.D3d12ClearValue.format]
        fmov s0, #1.0
        str s0, [sp, frame.cv + d3d.D3d12ClearValue.c0]

        mov x7, x3
        add x1, sp, frame.hp
        mov x2, 0
        add x3, sp, frame.rd
        mov x4, d3d.D3D12_RESOURCE_STATE_DEPTH_WRITE
        add x5, sp, frame.cv
        adr x6, iid_ID3D12Resource
        vcall x0, d3d.ID3D12DEV_CREATE_COMMITTED_RES using x8
    end
    ret

// d3d12_fence_sync(x0 = ID3D12CommandQueue*, x1 = ID3D12Fence*, x2 = value, x3 = hEvent, x4 = WaitForSingleObject_fn)
align 4
d3d12_fence_sync:
    frame save x29, x30, x19..x22 align 16
        mov x19, x1                 // fence
        mov x20, x2                 // value
        mov x21, x3                 // hEvent
        mov x22, x4                 // WaitForSingleObject fn

        vcall x0, d3d.ID3D12CQ_SIGNAL using x8

        mov x0, x19
        vcall x0, d3d.ID3D12FENCE_GET_COMPLETED using x8
        cmp x0, x20
        b.hs .fs_done

        mov x0, x19
        mov x1, x20
        mov x2, x21
        vcall x0, d3d.ID3D12FENCE_SET_EVENT using x8

        mov x0, x21
        mov w1, -1
        blr x22
.fs_done:
    end
    ret

end

end
