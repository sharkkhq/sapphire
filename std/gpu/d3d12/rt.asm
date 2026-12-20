// std/gpu/d3d12/rt.asm — Layer 1: Composable Direct3D 12 Runtime Helpers (win64_a64 & win64_x64)
// Zero Win32/PE hard dependencies: imports only Layer 0 d3d12.asm & dxgi.asm.
// Emits 0 bytes on import. Pin-safe (never touches r15/x28). Caller owns all COM objects.

module_version 1, 0, 0

import "std/abi/d3d12.asm" as d3d
import "std/abi/dxgi.asm" as dxgi

if_arch x86_64
	contract cb_d12_com
		callback
			inputs    none
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 0
			stack_net 0
		end

		contract descriptor_cpu_handle
			inputs    abi.arg0
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 96
			stack_net 0
		end

		contract transition_resource
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			clobbers  abi.volatile, flags
			stack_max 128
			stack_net 0
		end

		contract create_buffer
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		contract create_depth_texture
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		contract fence_sync
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			clobbers  abi.volatile, flags
			stack_max 128
			stack_net 0
		end
	end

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

		if_arch aarch64
			// ---- Composable D3D12 Helper Routines (win64_a64) ----

			// descriptor_cpu_handle(x0 = ID3D12DescriptorHeap*) -> x0 = CPU descriptor handle (u64)
			align 4
		descriptor_cpu_handle:
			frame save x29, x30, locals(out_h: u64) align 16
				str xzr, [sp, frame.out_h]
				add x1, sp, frame.out_h
				vcall x0, d3d.ID3D12DH_GET_CPU_START using x8
				ldr x0, [sp, frame.out_h]
			end
			ret

			// transition_resource(x0 = ID3D12GraphicsCommandList*, x1 = ID3D12Resource*, x2 = before, x3 = after)
			align 4
		transition_resource:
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

			// create_buffer(x0 = ID3D12Device*, x1 = size_bytes, x2 = heap_type, x3 = init_state, x4 = ID3D12Resource** out) -> x0 = HRESULT
			align 4
		create_buffer:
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

			// create_depth_texture(x0 = ID3D12Device*, x1 = width, x2 = height, x3 = ID3D12Resource** out) -> x0 = HRESULT
			align 4
		create_depth_texture:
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

			// fence_sync(x0 = ID3D12CommandQueue*, x1 = ID3D12Fence*, x2 = value, x3 = hEvent, x4 = WaitForSingleObject_fn)
			align 4
		fence_sync:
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
		elseif_arch x86_64
			// ---- Composable D3D12 Helper Routines (win64_x64) ----

			// descriptor_cpu_handle(rcx = ID3D12DescriptorHeap*) -> rax = CPU descriptor handle (u64)
		descriptor_cpu_handle:
			frame outargs 32, locals(out_h: u64), align 16
				mov qword [rsp + frame.out_h], 0
				lea rdx, [rsp + frame.out_h]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DH_GET_CPU_START] // advise:contract cb_d12_com
				mov rax, [rsp + frame.out_h]
			end
			ret

			// transition_resource(rcx = ID3D12GraphicsCommandList*, rdx = ID3D12Resource*, r8d = before, r9d = after)
		transition_resource:
			frame outargs 32, locals(bar: d3d.D3d12ResourceBarrier), align 16
				mov dword [rsp + frame.bar + d3d.D3d12ResourceBarrier.type], 0
				mov dword [rsp + frame.bar + d3d.D3d12ResourceBarrier.flags], 0
				mov [rsp + frame.bar + d3d.D3d12ResourceBarrier.resource], rdx
				mov dword [rsp + frame.bar + d3d.D3d12ResourceBarrier.subresource], d3d.D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES
				mov [rsp + frame.bar + d3d.D3d12ResourceBarrier.state_before], r8d
				mov [rsp + frame.bar + d3d.D3d12ResourceBarrier.state_after], r9d
				mov dword [rsp + frame.bar + d3d.D3d12ResourceBarrier._pad0], 0
				mov edx, 1
				lea r8, [rsp + frame.bar]
				mov rax, [rcx]
				call [rax + d3d.ID3D12CL_RESOURCE_BARRIER] // advise:contract cb_d12_com
			end
			ret

			// create_buffer(rcx = ID3D12Device*, rdx = size_bytes, r8d = heap_type, r9d = init_state, [rsp+40] = ID3D12Resource** out) -> eax = HRESULT
		create_buffer:
			mov r10, [rsp + 40]
			frame outargs 64, locals(hp: d3d.D3d12HeapProperties, _p0: u32, rd: d3d.D3d12ResourceDesc), align 16
				// Zero hp (20B) + _p0 (4B) + rd (56B) = 80B
				xor eax, eax
				mov [rsp + frame.hp + 0], rax
				mov [rsp + frame.hp + 8], rax
				mov [rsp + frame.hp + 16], rax
				mov [rsp + frame.rd + 0], rax
				mov [rsp + frame.rd + 8], rax
				mov [rsp + frame.rd + 16], rax
				mov [rsp + frame.rd + 24], rax
				mov [rsp + frame.rd + 32], rax
				mov [rsp + frame.rd + 40], rax
				mov [rsp + frame.rd + 48], rax

				mov [rsp + frame.hp + d3d.D3d12HeapProperties.type], r8d
				mov dword [rsp + frame.hp + d3d.D3d12HeapProperties.creation_node_mask], 1
				mov dword [rsp + frame.hp + d3d.D3d12HeapProperties.visible_node_mask], 1

				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.dimension], d3d.D3D12_RESOURCE_DIMENSION_BUFFER
				mov [rsp + frame.rd + d3d.D3d12ResourceDesc.width], rdx
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.height], 1
				mov word [rsp + frame.rd + d3d.D3d12ResourceDesc.depth_or_array], 1
				mov word [rsp + frame.rd + d3d.D3d12ResourceDesc.mip_levels], 1
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.sample_count], 1
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.layout], d3d.D3D12_TEXTURE_LAYOUT_ROW_MAJOR

				mov [rsp + 32], r9
				mov qword [rsp + 40], 0
				lea rax, [rel iid_ID3D12Resource]
				mov [rsp + 48], rax
				mov [rsp + 56], r10
				lea rdx, [rsp + frame.hp]
				xor r8d, r8d
				lea r9, [rsp + frame.rd]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_COMMITTED_RES] // advise:contract cb_d12_com
			end
			ret

			// create_depth_texture(rcx = ID3D12Device*, rdx = width, r8d = height, r9 = ID3D12Resource** out) -> eax = HRESULT
		create_depth_texture:
			frame outargs 64, locals(hp: d3d.D3d12HeapProperties, _p0: u32, rd: d3d.D3d12ResourceDesc, cv: d3d.D3d12ClearValue), align 16
				xor eax, eax
				mov [rsp + frame.hp + 0], rax
				mov [rsp + frame.hp + 8], rax
				mov [rsp + frame.hp + 16], rax
				mov [rsp + frame.rd + 0], rax
				mov [rsp + frame.rd + 8], rax
				mov [rsp + frame.rd + 16], rax
				mov [rsp + frame.rd + 24], rax
				mov [rsp + frame.rd + 32], rax
				mov [rsp + frame.rd + 40], rax
				mov [rsp + frame.rd + 48], rax
				mov [rsp + frame.cv + 0], rax
				mov [rsp + frame.cv + 8], rax
				mov [rsp + frame.cv + 16], eax

				mov dword [rsp + frame.hp + d3d.D3d12HeapProperties.type], d3d.D3D12_HEAP_TYPE_DEFAULT
				mov dword [rsp + frame.hp + d3d.D3d12HeapProperties.creation_node_mask], 1
				mov dword [rsp + frame.hp + d3d.D3d12HeapProperties.visible_node_mask], 1

				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.dimension], d3d.D3D12_RESOURCE_DIMENSION_TEXTURE2D
				mov [rsp + frame.rd + d3d.D3d12ResourceDesc.width], rdx
				mov [rsp + frame.rd + d3d.D3d12ResourceDesc.height], r8d
				mov word [rsp + frame.rd + d3d.D3d12ResourceDesc.depth_or_array], 1
				mov word [rsp + frame.rd + d3d.D3d12ResourceDesc.mip_levels], 1
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.format], dxgi.DXGI_FORMAT_D32_FLOAT
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.sample_count], 1
				mov dword [rsp + frame.rd + d3d.D3d12ResourceDesc.flags], d3d.D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL

				mov dword [rsp + frame.cv + d3d.D3d12ClearValue.format], dxgi.DXGI_FORMAT_D32_FLOAT
				mov dword [rsp + frame.cv + d3d.D3d12ClearValue.c0], 0x3F800000 // 1.0f

				mov qword [rsp + 32], d3d.D3D12_RESOURCE_STATE_DEPTH_WRITE
				lea rax, [rsp + frame.cv]
				mov [rsp + 40], rax
				lea rax, [rel iid_ID3D12Resource]
				mov [rsp + 48], rax
				mov [rsp + 56], r9
				lea rdx, [rsp + frame.hp]
				xor r8d, r8d
				lea r9, [rsp + frame.rd]
				mov rax, [rcx]
				call [rax + d3d.ID3D12DEV_CREATE_COMMITTED_RES] // advise:contract cb_d12_com
			end
			ret

			// fence_sync(rcx = ID3D12CommandQueue*, rdx = ID3D12Fence*, r8 = value, r9 = hEvent, [rsp+40] = WaitForSingleObject_fn)
		fence_sync:
			mov r10, [rsp + 40]
			frame save rbx, rsi, rdi, r12, outargs 32, align 16
				mov rbx, rdx                // fence
				mov rsi, r8                 // value
				mov rdi, r9                 // hEvent
				mov r12, r10                // WaitForSingleObject fn

				mov rax, [rcx]
				call [rax + d3d.ID3D12CQ_SIGNAL] // advise:contract cb_d12_com

				mov rcx, rbx
				mov rax, [rcx]
				call [rax + d3d.ID3D12FENCE_GET_COMPLETED] // advise:contract cb_d12_com
				cmp rax, rsi
				jae .fs_done

				mov rcx, rbx
				mov rdx, rsi
				mov r8, rdi
				mov rax, [rcx]
				call [rax + d3d.ID3D12FENCE_SET_EVENT] // advise:contract cb_d12_com

				mov rcx, rdi
				mov edx, -1
				call r12 // advise:contract cb_d12_com
			.fs_done:
			end
			ret
		end

	end
