// tools/defogger/commands/mem.asm — Register, memory examine (x/), disassembly, and where commands
// Regions: rodata, text

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "defogger/api/types.asm" as kapi
import "defogger/provenance/sidecar.asm" as sidecar
import "defogger/platform/linux/io.asm" as io
import "defogger/core/symmap.asm" as sym
import "defogger/core/provenance.asm" as prov
import "defogger/core/decode_hook.asm" as dec
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/types_reg.asm" as treg
import "defogger/commands/types.asm" as ctypes
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/linux/ptrace.asm" as ptc
import "defogger/target/common/types.asm" as ct
import "defogger/target/common/dispatch.asm" as disp
import "defogger/target/common/adapter_rsp.asm" as arsp
import "defogger/target/common/gpu_entity.asm" as gent
import "defogger/target/kfd/wave_inspect.asm" as wi
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn


if_arch x86_64
	contract cmd_regs
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2112
		stack_net 0
	end
	contract cmd_x
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2080
		stack_net 0
	end
	contract cmd_disas
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2560
		stack_net 0
	end
	contract cmd_where
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2560
		stack_net 0
	end
	contract cmd_str
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1120
		stack_net 0
	end
	contract _ptr_width_at
		inputs    rdi
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 72
		stack_net 0
	end
	contract _ptr_preview
		inputs    rdi
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 760
		stack_net 0
	end
	contract cmd_ptr
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1056
		stack_net 0
	end
	contract cmd_list_walk
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 2144
		stack_net 0
	end
	contract cmd_cpp
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 1152
		stack_net 0
	end
	contract cmd_dump
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 5312
		stack_net 0
	end
end

region rodata, align=8
s_err_reg:     byte "error: unknown register\n", 0
s_eq:          byte "=", 0
s_wfmt_f32:      byte "f32", 0
s_wfmt_i32:      byte "i32", 0
s_wfmt_all:      byte "all", 0
s_err_gpu_mem:   byte "gpu memory unavailable at ", 0
s_str_utf8:    byte "utf8", 0
s_str_utf16:   byte "utf16", 0
s_str_len16:   byte "len16", 0
s_str_len32:   byte "len32", 0
s_str_hdr:     byte "str ", 0
s_str_colon:   byte ": ", 0
s_str_esc:     byte " ...", 0
s_str_err:     byte "error: string read failed (unmapped/inaccessible)\n", 0
s_ptr_arrow:   byte " -> ", 0
s_ptr_cycle:   byte " (cycle at ", 0
	s_ptr_unmapped:byte " <unmapped>", 0
s_rparen_nl:   byte ")\n", 0
s_cpp_string:  byte "cpp string ", 0
s_cpp_size:    byte " size=", 0
s_cpp_cap:     byte " cap=", 0
s_cpp_inline:  byte " [inline] ", 0
s_cpp_heap:    byte " [heap] ", 0
s_cpp_trunc:   byte " ... (truncated)", 0
s_cpp_vector:  byte "cpp vector begin=", 0
s_cpp_end:     byte " end=", 0
s_cpp_cap2:    byte " cap=", 0
s_cpp_count:   byte " count=", 0
s_cpp_esize:   byte " elem_size=", 0
s_cpp_elem:    byte "  elem[", 0
s_cpp_elem2:   byte "] = ", 0
s_cpp_unknown: byte "error: unknown cpp helper\n", 0
s_c_string:    byte "string", 0
s_c_vector:    byte "vector", 0
s_c_msvc32:    byte "msvc32", 0
s_c_msvc64:    byte "msvc64", 0
s_c_libstd:    byte "libstdcxx", 0
s_lw_node:     byte "node ", 0
s_lw_end:      byte "end\n", 0
s_lw_unmap:    byte "unmapped\n", 0
s_lw_cycle:    byte "cycle at ", 0
s_dump_wrote:  byte "wrote ", 0
s_dump_to:     byte " bytes to ", 0
s_dump_warn:   byte "warning: partial dump: ", 0
s_dump_slash:  byte "/", 0
s_dump_rem:    byte " bytes (unmapped/inaccessible at ", 0
s_dump_open:   byte "error: failed to open dump file\n", 0
s_dis_cmt:     byte "  ; ", 0
s_j_disas:      byte "{\"va\":\"", 0
s_j_disas2:     byte "\",\"instructions\":[", 0
s_j_i_va:       byte "{\"va\":\"", 0
s_j_i_len:      byte "\",\"len\":", 0
s_j_i_bytes:    byte ",\"bytes\":\"", 0
s_j_i_text:     byte "\",\"text\":", 0
s_j_i_target:   byte ",\"target\":\"", 0
s_j_i_cmt:      byte ",\"comment\":", 0
s_h_disas_tsv:  byte "va\tbytes\tinsn\ttarget\n", 0
s_tab:          byte 9, 0
s_comma1:       byte 44, 0
s_quote:        byte 34, 0
s_rbrace:       byte 125, 0
s_j_end_arr:    byte "]}\n", 0
s_j_x:          byte "{\"addr\":\"", 0
s_j_x2:         byte "\",\"elem_size\":", 0
s_j_x_bytes:    byte ",\"bytes_read\":", 0
s_j_x_values:   byte ",\"values\":[", 0
s_h_x_tsv:      byte "addr\telem_size\tvalues\n", 0
end

region text, align=16
cmd_regs:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[96]), align 16
		// [rsp+0..63]=TargetDesc, [rsp+64]=val
		mov r12, rdi                    // args_ptr
		mov r13, rsi                    // args_end

		// GPU wave selected?
		lea rdi, [st.g_gpu_ent]
		call gent.get_selected_wave
		test rax, rax
		jz .regs_cpu
		mov rbx, rax                    // GpuWaveEntity*
		mov eax, dword [st.g_dfg_loaded]
		mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
		xor r14d, r14d                  // fmt = TWAVE_FMT_HEX
		xor r15d, r15d                  // show_all = 0
	.regs_w_arg:
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .regs_w_go
		mov r12, rcx
		mov qword [rsp + 72], rax
		mov qword [rsp + 80], rdx
		mov rdi, rax
		mov rsi, rdx
		lea rdx, [s_wfmt_f32]
		call cmn.tok_is
		test rax, rax
		jz .regs_w_chk_i32
		mov r14d, ct.TWAVE_FMT_F32
		jmp .regs_w_arg
	.regs_w_chk_i32:
		mov rdi, qword [rsp + 72]
		mov rsi, qword [rsp + 80]
		lea rdx, [s_wfmt_i32]
		call cmn.tok_is
		test rax, rax
		jz .regs_w_chk_all
		mov r14d, ct.TWAVE_FMT_I32
		jmp .regs_w_arg
	.regs_w_chk_all:
		mov rdi, qword [rsp + 72]
		mov rsi, qword [rsp + 80]
		lea rdx, [s_wfmt_all]
		call cmn.tok_is
		test rax, rax
		jz .regs_w_arg
		mov r15d, 1
		jmp .regs_w_arg
	.regs_w_go:
		lea rdi, [st.g_wave_ctx]
		mov rsi, rbx
		mov edx, r14d
		mov ecx, r15d
		call wi.print_regs
		jmp .ok

	.regs_cpu:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.describe
		test rax, rax
		js .notgt

		// Check optional single-register name argument
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jnz .single_reg

		// Native x86-64: preserve exact M0/M1 regs formatting
		cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_NATIVE
		jne .remote_all
		mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
		call ptc.print_regs
		jmp .ok

	.single_reg:
		mov r14, rax                    // name_ptr
		mov r15, rdx                    // name_len
		mov rdi, rsp
		mov rsi, r14
		mov rdx, r15
		call disp.find_reg_by_name
		test rax, rax
		js .bad_reg
		mov rbx, rax
		mov rdi, r14
		mov rsi, r15
		call io.write_str
		lea rdi, [s_eq]
		call io.write_cstr
		lea rdi, [st.g_target]
		mov rsi, rbx
		lea rdx, [rsp + 64]
		call disp.read_reg
		test rax, rax
		js .s_unavail
		mov rdi, qword [rsp + 64]
		call io.write_hex64
		call io.write_nl
		jmp .ok
	.s_unavail:
		lea rdi, [cmn.s_unavail]
		call io.write_cstr
		call io.write_nl
		jmp .ok
	.bad_reg:
		lea rdi, [s_err_reg]
		call io.write_cstr
		jmp .ok

	.remote_all:
		mov r14d, dword [rsp + ct.TargetDesc.reg_count]
		cmp r14d, 40
		jbe .rc_ok
		mov r14d, 40
	.rc_ok:
		xor r15d, r15d                  // reg index
		xor ebx, ebx                    // col counter (0..3)
	.rlp:
		cmp r15d, r14d
		jae .rdone
		mov rax, qword [rsp + ct.TargetDesc.regs_ptr]
		imul rcx, r15, ct.TargetRegDesc.SIZE
		lea r12, [rax + rcx]
		// Show registers with bitsize <= 64
		cmp dword [r12 + ct.TargetRegDesc.bitsize], 64
		ja .rnx
		test ebx, ebx
		jz .no_sp
		lea rdi, [cmn.s_sp]
		call io.write_cstr
	.no_sp:
		mov rdi, qword [r12 + ct.TargetRegDesc.name_ptr]
		mov esi, dword [r12 + ct.TargetRegDesc.name_len]
		call io.write_str
		lea rdi, [s_eq]
		call io.write_cstr
		lea rdi, [st.g_target]
		mov rsi, r15
		lea rdx, [rsp + 64]
		call disp.read_reg
		test rax, rax
		js .r_unav
		mov rdi, qword [rsp + 64]
		call io.write_hex64
		jmp .r_col
	.r_unav:
		lea rdi, [cmn.s_unavail]
		call io.write_cstr
	.r_col:
		inc ebx
		cmp ebx, 4
		jb .rnx
		call io.write_nl
		xor ebx, ebx
	.rnx:
		inc r15d
		jmp .rlp
	.rdone:
		test ebx, ebx
		jz .ok
		call io.write_nl
		jmp .ok
	.notgt:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_x:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[128]), align 16
		// [rsp+0]=count, [rsp+8]=elem_sz, [rsp+16]=addr, [rsp+24]=got, [rsp+32]=fault
		// [rsp+40]=tok ptr, [rsp+48]=tok len, [rsp+56]=rest, [rsp+64]=TypeDef*
		mov rbx, rdi                    // args_ptr
		mov r13, rsi                    // args_end
		// tok_ptr = rdx ("x/..."), tok_len = rcx
		cmp rcx, 3
		jb .usage
		lea rdi, [rdx + 2]
		lea rsi, [rcx - 2]
		call clip.parse_x_spec
		test rcx, rcx
		jz .usage
		mov qword [rsp + 0], rax        // count
		mov qword [rsp + 8], rdx        // elem_size

		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov qword [rsp + 40], rax
		mov qword [rsp + 48], rdx
		mov qword [rsp + 56], rcx
		// typed examine if first argument matches a defined type name
		mov rdi, rax
		mov rsi, rdx
		call treg.find
		test rax, rax
		jz .normal_tok
		mov qword [rsp + 64], rax
		mov rdi, qword [rsp + 56]
		mov rsi, r13
		lea rdx, [rsp + 72]
		call cmn.resolve_addr_span
		test rdx, rdx
		jz .bad_sym
		cmp qword [rsp + 72], r13
		jne .usage
		mov rdi, qword [rsp + 64]
		mov rsi, rax
		mov rdx, qword [rsp + 0]
		xor ecx, ecx
		call ctypes.decode_type_def
		jmp .ok
	.normal_tok:
		mov rdi, qword [rsp + 40]
		mov rsi, r13
		lea rdx, [rsp + 72]
		call cmn.resolve_addr_span
		test rdx, rdx
		jz .bad_sym
		cmp qword [rsp + 72], r13
		jne .usage
		mov qword [rsp + 16], rax       // addr

		mov rcx, qword [rsp + 0]
		imul rcx, qword [rsp + 8]
		cmp rcx, 4096
		jbe .len_ok
		mov ecx, 4096
	.len_ok:
		cmp dword [st.g_gpu_ent + gent.GpuEntityTable.selected_kind], ct.TENTITY_GPU_WAVE
		jne .x_cpu_rd
		lea rdi, [st.g_wave_ctx]
		mov rsi, qword [rsp + 16]
		lea rdx, [st.g_mem_buf]
		call wi.read_mem
		test rax, rax
		jle .x_gpu_unavail
		xor edx, edx
		jmp .x_rd_ok
	.x_gpu_unavail:
		lea rdi, [s_err_gpu_mem]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_hex64
		call io.write_nl
		jmp .ok
	.x_cpu_rd:
		mov rdi, qword [rsp + 16]
		lea rsi, [st.g_mem_buf]
		mov rdx, qword [rsp + 0]
		imul rdx, qword [rsp + 8]
		cmp rdx, 4096
		jbe .x_pe_len
		mov edx, 4096
	.x_pe_len:
		call cmn.read_va
		test rax, rax
		jle .mem_err
		xor edx, edx
	.x_rd_ok:
		mov qword [rsp + 24], rax       // bytes read
		mov qword [rsp + 32], rdx       // fault
		cmp dword [st.g_out_fmt], 1
		je .x_fmt_json
		cmp dword [st.g_out_fmt], 2
		je .x_fmt_tsv
		mov rdi, qword [rsp + 16]
		call io.write_hex64
		lea rdi, [cmn.s_colon]
		call io.write_cstr

		mov r12, qword [rsp + 8]        // elem_size
		xor r14d, r14d                  // offset
		mov r15, qword [rsp + 24]       // total_got
	.x_lp:
		lea rax, [r14 + r12]
		cmp rax, r15
		ja .x_end
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		lea rcx, [st.g_mem_buf]
		add rcx, r14
		do native
			let elem_sz @ r12
			match elem_sz
				when 1 goto .x1
				when 2 goto .x2
				when 4 goto .x4
			end
		end
	mov rdi, qword [rcx]
	call io.write_hex64
	jmp .x_nx
	.x1:
		movzx edi, byte [rcx]
		call io.write_hex8
		jmp .x_nx
	.x2:
		movzx edi, word [rcx]
		call io.write_hex32
		jmp .x_nx
	.x4:
		mov edi, dword [rcx]
		call io.write_hex32
	.x_nx:
		add r14, r12
		jmp .x_lp
	.x_end:
		call io.write_nl
		jmp .x_partial_chk
	.x_fmt_json:
		lea rdi, [s_j_x]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_hex64
		lea rdi, [s_j_x2]
		call io.write_cstr
		mov rdi, qword [rsp + 8]
		call io.write_dec64
		lea rdi, [s_j_x_bytes]
		call io.write_cstr
		mov rdi, qword [rsp + 24]
		call io.write_dec64
		lea rdi, [s_j_x_values]
		call io.write_cstr
		mov r12, qword [rsp + 8]
		xor r14d, r14d
		mov r15, qword [rsp + 24]
		xor ebx, ebx
	.xj_lp:
		lea rax, [r14 + r12]
		cmp rax, r15
		ja .xj_done
		test rbx, rbx
		jz .xj_nc
		lea rdi, [s_comma1]
		call io.write_cstr
	.xj_nc:
		inc rbx
		lea rcx, [st.g_mem_buf]
		add rcx, r14
		cmp r12, 8
		je .xj_8
		cmp r12, 4
		je .xj_4
		cmp r12, 2
		je .xj_2
		movzx rdi, byte [rcx]
		jmp .xj_val
	.xj_2:
		movzx rdi, word [rcx]
		jmp .xj_val
	.xj_4:
		mov edi, dword [rcx]
		jmp .xj_val
	.xj_8:
		mov rdi, qword [rcx]
	.xj_val:
		call cmn.json_hex_val
		add r14, r12
		jmp .xj_lp
	.xj_done:
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .ok
	.x_fmt_tsv:
		lea rdi, [s_h_x_tsv]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 8]
		call io.write_dec64
		lea rdi, [s_tab]
		call io.write_cstr
		mov r12, qword [rsp + 8]
		xor r14d, r14d
		mov r15, qword [rsp + 24]
		xor ebx, ebx
	.xt_lp:
		lea rax, [r14 + r12]
		cmp rax, r15
		ja .xt_done
		test rbx, rbx
		jz .xt_nc
		lea rdi, [s_comma1]
		call io.write_cstr
	.xt_nc:
		inc rbx
		lea rcx, [st.g_mem_buf]
		add rcx, r14
		cmp r12, 8
		je .xt_8
		cmp r12, 4
		je .xt_4
		cmp r12, 2
		je .xt_2
		movzx edi, byte [rcx]
		call io.write_hex8
		jmp .xt_nx
	.xt_2:
		movzx edi, word [rcx]
		call io.write_hex32
		jmp .xt_nx
	.xt_4:
		mov edi, dword [rcx]
		call io.write_hex32
		jmp .xt_nx
	.xt_8:
		mov rdi, qword [rcx]
		call io.write_hex64
	.xt_nx:
		add r14, r12
		jmp .xt_lp
	.xt_done:
		call io.write_nl
		jmp .ok
	.x_partial_chk:
		mov rax, qword [rsp + 0]
		imul rax, qword [rsp + 8]
		cmp qword [rsp + 24], rax
		jae .ok
		lea rdi, [cmn.s_partial_1]
		call io.write_cstr
		mov rdi, qword [rsp + 24]
		call io.write_dec64
		lea rdi, [cmn.s_slash]
		call io.write_cstr
		mov rax, qword [rsp + 0]
		imul rax, qword [rsp + 8]
		mov rdi, rax
		call io.write_dec64
		lea rdi, [cmn.s_partial_2]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		add rdi, qword [rsp + 24]
		call io.write_hex64
		lea rdi, [cmn.s_rparen_nl]
		call io.write_cstr
		jmp .ok
	.mem_err:
		lea rdi, [cmn.s_err_mem]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_disas:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[320]), align 16
		// [rsp+0..63]=TargetDesc, [rsp+64..79]=insn_bytes, [rsp+80]=pc, [rsp+88]=count, [rsp+96]=target
		mov r12, rdi                    // args_ptr
		mov r13, rsi                    // args_end
		mov qword [rsp + 88], 10        // default count = 10

		// GPU wave selected?
		lea rdi, [st.g_gpu_ent]
		call gent.get_selected_wave
		test rax, rax
		jz .disas_cpu
		mov rbx, rax                    // GpuWaveEntity*
		mov eax, dword [st.g_dfg_loaded]
		mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
		mov r14, qword [rbx + gent.GpuWaveEntity.pc]
		mov r15d, 8                     // default count = 8
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .disas_w_go
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .disas_w_go
		cmp rax, 64
		jbe .disas_w_cnt
		mov r14, rax                    // address argument
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .disas_w_go
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .disas_w_go
	.disas_w_cnt:
		mov r15d, eax
	.disas_w_go:
		lea rdi, [st.g_wave_ctx]
		mov rsi, rbx
		mov rdx, r14
		mov ecx, r15d
		call wi.print_disas
		jmp .ok

	.disas_cpu:
		mov qword [rsp + 312], 0
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.describe
		test rax, rax
		jns .disas_have_tgt
		call offl.has_images
		test rax, rax
		jz .notgt
		mov qword [rsp + 312], 1
		xor eax, eax
		mov qword [rsp + 0], rax
		mov qword [rsp + 8], rax
		mov qword [rsp + 16], rax
		mov qword [rsp + 24], rax
		mov qword [rsp + 32], rax
		mov qword [rsp + 40], rax
		mov qword [rsp + 48], rax
		mov qword [rsp + 56], rax
		mov dword [rsp + ct.TargetDesc.arch], ct.TARCH_X86_64
	.disas_have_tgt:
		// Optional addr/sym arg
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .use_pc
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 80], rax
		// Optional count arg
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .have_addr
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .have_addr
		test rax, rax
		jz .have_addr
		mov qword [rsp + 88], rax
		jmp .have_addr

	.use_pc:
		cmp qword [rsp + 312], 0
		je .use_live_pc
		xor edi, edi
		call offl.module_at
		test rax, rax
		jz .notgt
		mov ecx, dword [rax + pe.ModuleEntry.entry_rva]
		mov rdx, qword [rax + pe.ModuleEntry.base]
		add rdx, rcx
		mov qword [rsp + 80], rdx
		jmp .have_addr
	.use_live_pc:
		lea rdi, [st.g_target]
		lea rsi, [rsp + 80]
		call disp.read_pc
		test rax, rax
		js .notgt
		cmp dword [rsp + ct.TargetDesc.backend], ct.TBACKEND_RSP
		jne .have_addr
		lea rdi, [st.g_rsp_ad]
		mov rsi, qword [rsp + 80]
		call arsp.rsp_effective_pc
		mov qword [rsp + 80], rax

	.have_addr:
		mov r14, qword [rsp + 80]       // cur_addr
		mov r15, qword [rsp + 88]       // remaining count
		mov qword [rsp + 128], 0        // JSON instruction counter
		cmp dword [st.g_out_fmt], 1
		jne .d_chk_tsv_open
		lea rdi, [s_j_disas]
		call io.write_cstr
		mov rdi, qword [rsp + 80]
		call io.write_hex64
		lea rdi, [s_j_disas2]
		call io.write_cstr
		jmp .d_lp
	.d_chk_tsv_open:
		cmp dword [st.g_out_fmt], 2
		jne .d_lp
		lea rdi, [s_h_disas_tsv]
		call io.write_cstr

	.d_lp:
		test r15, r15
		jz .d_finish
		cmp dword [st.g_out_fmt], 0
		jne .d_no_symhdr
		mov rdi, r14
		call cmn.print_sym_if_exact
	.d_no_symhdr:
		mov rdi, r14
		lea rsi, [rsp + 64]
		mov edx, 16
		call cmn.read_va
		test rax, rax
		jle .d_finish
	.d_read_ok:
		mov qword [rsp + 104], rax
		mov ebx, dword [rsp + ct.TargetDesc.arch]
		cmp ebx, ct.TARCH_X86_64
		jne .d_arch_ok
		mov rdi, r14
		call pe.module_kind_va
		cmp eax, pe.MOD_PE32
		je .d_set32
		cmp eax, pe.MOD_ELF32
		je .d_set32
		call cmn.target_x86_bits
		cmp eax, 32
		jne .d_arch_ok
	.d_set32:
		mov ebx, ct.TARCH_X86_32
	.d_arch_ok:
		mov qword [rsp + 304], 64
		cmp ebx, ct.TARCH_X86_32
		jne .d_bits_ok
		mov qword [rsp + 304], 32
	.d_bits_ok:
		mov rdx, qword [rsp + 104]
		mov edi, ebx
		lea rsi, [rsp + 64]
		mov rcx, r14
		lea r8, [st.g_dec_buf]
		mov r9d, 255
		call dec.decode_insn_isa
		mov rbx, rdx                    // insn_len
		mov qword [rsp + 96], rcx       // branch_target
		mov qword [rsp + 136], rax      // formatted_len
		cmp dword [st.g_out_fmt], 1
		je .d_json_row
		cmp dword [st.g_out_fmt], 2
		je .d_tsv_row
		// Print "  0x<addr>: <mnemonic>"
		lea rdi, [cmn.s_sp2]
		call io.write_cstr
		mov rdi, r14
		call io.write_hex64
		lea rdi, [cmn.s_colon_sp]
		call io.write_cstr
		mov rsi, qword [rsp + 136]
		lea rdi, [st.g_dec_buf]
		call io.write_str

		// Branch target annotation if present
		mov rax, qword [rsp + 96]
		test rax, rax
		jz .no_bt
		lea rdi, [cmn.s_branch_arrow]
		call io.write_cstr
		mov rdi, qword [rsp + 96]
		call io.write_hex64
	.no_bt:
		// ABI annotation for ret N / indirect vtable calls
		cmp dword [st.g_abi_mode], kapi.ABI_SYSV
		je .no_hint
		lea rdi, [rsp + 64]
		mov rsi, qword [rsp + 104]
		mov rdx, r14
		lea rcx, [rsp + 112]
		mov r8, qword [rsp + 304]
		call dec.decode_structured_bits
		test eax, eax
		jnz .no_hint
		lea rdi, [rsp + 112]
		mov rsi, r14
		call cmn.print_abi_hint
	.no_hint:
		// Provenance annotation if loaded
		cmp dword [st.g_dfg_loaded], 0
		je .no_pr
		mov rdi, r14
		call cmn.print_dfg_loc_inline
	.no_pr:
		// Persistent user comment annotation
		mov rdi, r14
		call cmn.annot_get_comment
		test rax, rax
		jz .no_cmt
		mov qword [rsp + 144], rax
		mov qword [rsp + 152], rdx
		lea rdi, [s_dis_cmt]
		call io.write_cstr
		mov rdi, qword [rsp + 144]
		mov rsi, qword [rsp + 152]
		call io.write_str
	.no_cmt:
		call io.write_nl
		jmp .d_next
	.d_json_row:
		mov rax, qword [rsp + 128]
		test rax, rax
		jz .d_j_nc
		lea rdi, [s_comma1]
		call io.write_cstr
	.d_j_nc:
		inc qword [rsp + 128]
		lea rdi, [s_j_i_va]
		call io.write_cstr
		mov rdi, r14
		call io.write_hex64
		lea rdi, [s_j_i_len]
		call io.write_cstr
		mov rdi, rbx
		call io.write_dec64
		lea rdi, [s_j_i_bytes]
		call io.write_cstr
		// hex bytes string
		xor r12d, r12d
	.d_jb_lp:
		cmp r12, rbx
		jae .d_jb_done
		movzx edi, byte [rsp + 64 + r12]
		call io.write_hex8
		inc r12
		jmp .d_jb_lp
	.d_jb_done:
		lea rdi, [s_j_i_text]
		call io.write_cstr
		lea rdi, [st.g_dec_buf]
		mov rsi, qword [rsp + 136]
		call cmn.json_str
		mov rax, qword [rsp + 96]
		test rax, rax
		jz .d_j_nobt
		lea rdi, [s_j_i_target]
		call io.write_cstr
		mov rdi, qword [rsp + 96]
		call io.write_hex64
		lea rdi, [s_quote]
		call io.write_cstr
	.d_j_nobt:
		mov rdi, r14
		call cmn.annot_get_comment
		test rax, rax
		jz .d_j_close
		mov qword [rsp + 144], rax
		mov qword [rsp + 152], rdx
		lea rdi, [s_j_i_cmt]
		call io.write_cstr
		mov rdi, qword [rsp + 144]
		mov rsi, qword [rsp + 152]
		call cmn.json_str
	.d_j_close:
		lea rdi, [s_rbrace]
		call io.write_cstr
		jmp .d_next
	.d_tsv_row:
		mov rdi, r14
		call io.write_hex64
		lea rdi, [s_tab]
		call io.write_cstr
		xor r12d, r12d
	.d_tb_lp:
		cmp r12, rbx
		jae .d_tb_done
		movzx edi, byte [rsp + 64 + r12]
		call io.write_hex8
		inc r12
		jmp .d_tb_lp
	.d_tb_done:
		lea rdi, [s_tab]
		call io.write_cstr
		lea rdi, [st.g_dec_buf]
		mov rsi, qword [rsp + 136]
		call cmn.tsv_str
		lea rdi, [s_tab]
		call io.write_cstr
		mov rdi, qword [rsp + 96]
		test rdi, rdi
		jz .d_t_nl
		call io.write_hex64
	.d_t_nl:
		call io.write_nl
	.d_next:

		test rbx, rbx
		jnz .adv
		mov ebx, 1
		cmp dword [rsp + ct.TargetDesc.arch], ct.TARCH_AARCH64
		jne .adv
		mov ebx, 4
	.adv:
		add r14, rbx
		dec r15
		jmp .d_lp
	.d_finish:
		cmp dword [st.g_out_fmt], 1
		jne .ok
		lea rdi, [s_j_end_arr]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.notgt:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

cmd_where:
	frame save rbx, r12, locals(buf: u8[112]), align 16
		// [rsp+0..63]=TargetDesc, [rsp+64..79]=bytes, [rsp+80]=pc
		// GPU wave selected?
		lea rdi, [st.g_gpu_ent]
		call gent.get_selected_wave
		test rax, rax
		jz .where_cpu
		mov rbx, rax
		mov eax, dword [st.g_dfg_loaded]
		mov dword [st.g_wave_ctx + wi.WaveInspectCtx.has_dfg], eax
		lea rdi, [st.g_wave_ctx]
		mov rsi, rbx
		call wi.print_where
		jmp .ok

	.where_cpu:
		lea rdi, [st.g_target]
		mov rsi, rsp
		call disp.describe
		test rax, rax
		js .notgt
		lea rdi, [st.g_target]
		lea rsi, [rsp + 80]
		call disp.read_pc
		test rax, rax
		js .notgt
		mov r12, qword [rsp + 80]

		mov rdi, r12
		call io.write_hex64
		// Symbol lookup (.defogger or --map)
		cmp dword [st.g_dfg_loaded], 0
		je .w_sym
		mov rdx, r12
		sub rdx, qword [st.g_load_bias]
		lea rdi, [st.g_dfg_view]
		xor esi, esi
		call sidecar.find_sym_by_addr
		test rax, rax
		jz .w_sym
		mov rcx, r12
		sub rcx, qword [st.g_load_bias]
		sub rcx, qword [rax + sidecar.SYM_ADDR]
		push rcx
		mov esi, dword [rax + sidecar.SYM_QUAL_STR]
		lea rdi, [st.g_dfg_view]
		call sidecar.get_string
		pop rdx
		test rax, rax
		jz .w_sym
		push rdx
		push rax
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		pop rdi
		call io.write_cstr
		pop rdx
		test rdx, rdx
		jz .w_loc
		push rdx
		lea rdi, [cmn.s_plus]
		call io.write_cstr
		pop rdi
		call io.write_hex64
		jmp .w_loc

	.w_sym:
		lea rdi, [st.g_symtab]
		mov rsi, r12
		call sym.find_by_addr
		test rax, rax
		jz .w_loc
		push rdx
		push rax
		lea rdi, [cmn.s_sp]
		call io.write_cstr
		pop rax
		mov rdi, qword [rax + kapi.SymEntry.name_ptr]
		mov esi, dword [rax + kapi.SymEntry.name_len]
		call io.write_str
		pop rdx
		test rdx, rdx
		jz .w_loc
		push rdx
		lea rdi, [cmn.s_plus]
		call io.write_cstr
		pop rdi
		call io.write_hex64

	.w_loc:
		cmp dword [st.g_dfg_loaded], 0
		je .w_list_prov
		mov rdi, r12
		call cmn.print_dfg_loc_inline
		jmp .w_nl
	.w_list_prov:
		lea rdi, [st.g_provtab]
		mov rsi, r12
		call prov.lookup_addr
		test rdx, rdx
		jz .w_nl
		lea rdi, [st.g_provtab]
		mov rsi, rax
		call prov.get_entry
		test rax, rax
		jz .w_nl
		push rax
		lea rdi, [cmn.s_semi_sp]
		call io.write_cstr
		pop rax
		push rax
		mov rdi, qword [rax + kapi.ProvEntry.file_ptr]
		mov esi, dword [rax + kapi.ProvEntry.file_len]
		call io.write_str
		lea rdi, [cmn.s_colon]
		call io.write_cstr
		pop rax
		mov edi, dword [rax + kapi.ProvEntry.line_num]
		call io.write_dec64
	.w_nl:
		call io.write_nl

		// Read & decode current instruction
		mov rdi, r12
		lea rsi, [rsp + 64]
		mov edx, 16
		call cmn.read_va
		test rax, rax
		jle .ok
		mov rbx, rax
		lea rdi, [cmn.s_bytes_pfx]
		call io.write_cstr
		lea rdi, [rsp + 64]
		mov rsi, rbx
		lea rdx, [st.g_dec_buf]
		mov ecx, 255
		call dec.format_raw_bytes
		lea rdi, [st.g_dec_buf]
		mov rsi, rax
		call io.write_str
		call io.write_nl

		mov qword [rsp + 96], rbx
		mov ebx, dword [rsp + ct.TargetDesc.arch]
		cmp ebx, ct.TARCH_X86_64
		jne .w_arch_ok
		mov rdi, r12
		call pe.module_kind_va
		cmp eax, pe.MOD_PE32
		je .w_set32
		cmp eax, pe.MOD_ELF32
		je .w_set32
		call cmn.target_x86_bits
		cmp eax, 32
		jne .w_arch_ok
	.w_set32:
		mov ebx, ct.TARCH_X86_32
	.w_arch_ok:
		mov edi, ebx
		lea rsi, [rsp + 64]
		mov rdx, qword [rsp + 96]
		mov rcx, r12
		lea r8, [st.g_dec_buf]
		mov r9d, 255
		call dec.decode_insn_isa
		test rax, rax
		jz .ok
		push rax
		lea rdi, [cmn.s_arrow_pc]
		call io.write_cstr
		mov rdi, r12
		call io.write_hex64
		lea rdi, [cmn.s_colon_sp]
		call io.write_cstr
		pop rsi
		lea rdi, [st.g_dec_buf]
		call io.write_str
		call io.write_nl
		jmp .ok
	.notgt:
		lea rdi, [cmn.s_err_notgt]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

	// ============================================================================
	// str <addr> [utf8|utf16|len16|len32] [max_len]
	// ============================================================================
cmd_str:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[224]), align 16
		// [rsp+0]=addr [8]=mode [16]=max [24]=bufptr [32]=alloc
		// [40]=mode cstr [48]=got [56]=len [64]=trunc [72]=origlen
		mov r12, rdi
		mov r13, rsi
		mov qword [rsp + 8], 0
		mov qword [rsp + 16], 4096
		mov qword [rsp + 64], 0
		mov qword [rsp + 72], 0
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 0], rax
	.arg_lp:
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .args_done
		mov r12, rcx
		mov r14, rax
		mov r15, rdx
		// numeric max?
		mov rdi, r14
		mov rsi, r15
		call clip.parse_u64
		test rdx, rdx
		jz .chk_mode
		mov qword [rsp + 16], rax
		jmp .arg_lp
	.chk_mode:
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_str_utf8]
		call cmn.tok_is
		test rax, rax
		jz .chk_u16
		mov qword [rsp + 8], 0
		jmp .arg_lp
	.chk_u16:
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_str_utf16]
		call cmn.tok_is
		test rax, rax
		jz .chk_l16
		mov qword [rsp + 8], 1
		jmp .arg_lp
	.chk_l16:
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_str_len16]
		call cmn.tok_is
		test rax, rax
		jz .chk_l32
		mov qword [rsp + 8], 2
		jmp .arg_lp
	.chk_l32:
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_str_len32]
		call cmn.tok_is
		test rax, rax
		jz .arg_lp
		mov qword [rsp + 8], 3
		jmp .arg_lp
	.args_done:
		// clamp max_len so max_len*2 + 4 cannot wrap
		mov rax, qword [rsp + 16]
		cmp rax, 65536
		jbe .max_ok
		mov eax, 65536
		mov qword [rsp + 16], rax
	.max_ok:
		// choose mode label
		mov rax, qword [rsp + 8]
		lea rcx, [s_str_utf8]
		test rax, rax
		je .ml_ok
		lea rcx, [s_str_utf16]
		cmp rax, 1
		je .ml_ok
		lea rcx, [s_str_len16]
		cmp rax, 2
		je .ml_ok
		lea rcx, [s_str_len32]
	.ml_ok:
		mov qword [rsp + 40], rcx
		// allocate buffer
		mov rax, qword [rsp + 16]
		cmp qword [rsp + 8], 1
		jne .alloc_1
		shl rax, 1
		add rax, 4
		jmp .alloc_go
	.alloc_1:
		add rax, 4
	.alloc_go:
		mov qword [rsp + 32], rax
		mov rdi, rax
		mov esi, sys.PROT_READ | sys.PROT_WRITE
		call linux.mmap_anon
		test rax, rax
		js .str_err
		mov qword [rsp + 24], rax
		// read based on mode
		mov rax, qword [rsp + 8]
		test rax, rax
		je .do_utf8
		cmp rax, 1
		je .do_utf16
		cmp rax, 2
		je .do_len16
		jmp .do_len32
	.do_utf8:
		mov rdi, qword [rsp + 0]
		mov rsi, qword [rsp + 24]
		mov rdx, qword [rsp + 16]
		inc rdx
		call cmn.read_va
		test rax, rax
		jle .str_err_free
		mov qword [rsp + 48], rax
		// scan NUL
		xor ecx, ecx
	.u8_scan:
		cmp rcx, qword [rsp + 48]
		jae .u8_nonul
		mov rdx, qword [rsp + 24]
		cmp byte [rdx + rcx], 0
		je .u8_found
		inc rcx
		jmp .u8_scan
	.u8_found:
		mov qword [rsp + 56], rcx
		mov qword [rsp + 64], 0
		jmp .print_result
	.u8_nonul:
		mov rax, qword [rsp + 48]
		mov rcx, qword [rsp + 16]
		cmp rax, rcx
		jbe .u8_len2
		mov rax, rcx
	.u8_len2:
		mov qword [rsp + 56], rax
		mov qword [rsp + 64], 1
		jmp .print_result
	.do_utf16:
		mov rdi, qword [rsp + 0]
		mov rsi, qword [rsp + 24]
		mov rdx, qword [rsp + 16]
		shl rdx, 1
		add rdx, 2
		call cmn.read_va
		test rax, rax
		jle .str_err_free
		mov qword [rsp + 48], rax
		xor ecx, ecx
	.u16_scan:
		lea rax, [rcx + 1]
		cmp rax, qword [rsp + 48]
		jae .u16_nonul
		mov rdx, qword [rsp + 24]
		cmp word [rdx + rcx], 0
		je .u16_found
		add rcx, 2
		jmp .u16_scan
	.u16_found:
		mov qword [rsp + 56], rcx
		mov qword [rsp + 64], 0
		jmp .print_result
	.u16_nonul:
		mov rax, qword [rsp + 48]
		mov rcx, qword [rsp + 16]
		shl rcx, 1
		cmp rax, rcx
		jbe .u16_len2
		mov rax, rcx
	.u16_len2:
		and rax, -2
		mov qword [rsp + 56], rax
		mov qword [rsp + 64], 1
		jmp .print_result
	.do_len16:
		// read 2-byte length prefix into stack slot rsp+80
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 80]
		mov edx, 2
		call cmn.read_va
		cmp rax, 2
		jb .str_err_free
		movzx eax, word [rsp + 80]
		mov qword [rsp + 72], rax
		mov rcx, rax
		cmp rcx, qword [rsp + 16]
		jbe .l16_len_ok
		mov rcx, qword [rsp + 16]
		mov qword [rsp + 64], 1
	.l16_len_ok:
		mov qword [rsp + 56], rcx
		test rcx, rcx
		jz .print_result
		mov rdi, qword [rsp + 0]
		add rdi, 2
		mov rsi, qword [rsp + 24]
		mov rdx, rcx
		call cmn.read_va
		test rax, rax
		jle .str_err_free
		cmp rax, qword [rsp + 56]
		jae .l16_got
		mov qword [rsp + 56], rax
		mov qword [rsp + 64], 1
	.l16_got:
		jmp .print_result
	.do_len32:
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 80]
		mov edx, 4
		call cmn.read_va
		cmp rax, 4
		jb .str_err_free
		mov eax, dword [rsp + 80]
		mov qword [rsp + 72], rax
		mov rcx, rax
		cmp rcx, qword [rsp + 16]
		jbe .l32_len_ok
		mov rcx, qword [rsp + 16]
		mov qword [rsp + 64], 1
	.l32_len_ok:
		mov qword [rsp + 56], rcx
		test rcx, rcx
		jz .print_result
		mov rdi, qword [rsp + 0]
		add rdi, 4
		mov rsi, qword [rsp + 24]
		mov rdx, rcx
		call cmn.read_va
		test rax, rax
		jle .str_err_free
		cmp rax, qword [rsp + 56]
		jae .l32_got
		mov qword [rsp + 56], rax
		mov qword [rsp + 64], 1
	.l32_got:
	.print_result:
		lea rdi, [s_str_hdr]
		call io.write_cstr
		mov rdi, qword [rsp + 0]
		call io.write_hex64
		lea rdi, [s_str_hdr + 4]
		// print ' ' via s_lw? use stack char
		sub rsp, 16
		mov byte [rsp], ' '
		mov rdi, rsp
		mov esi, 1
		call io.write_str
		add rsp, 16
		mov rdi, qword [rsp + 40]
		call io.write_cstr
		lea rdi, [s_str_colon]
		call io.write_cstr
		mov rdi, qword [rsp + 24]
		mov rsi, qword [rsp + 56]
		cmp qword [rsp + 8], 1
		jne .pr_a
		call ctypes.print_quoted_utf16
		jmp .pr_done
	.pr_a:
		call ctypes.print_quoted_ascii
	.pr_done:
		cmp qword [rsp + 64], 0
		je .pr_nl
		lea rdi, [s_str_esc]
		call io.write_cstr
	.pr_nl:
		call io.write_nl
		// free buffer
		mov rdi, qword [rsp + 24]
		mov rsi, qword [rsp + 32]
		call linux.munmap
		jmp .ok
	.str_err_free:
		mov rdi, qword [rsp + 24]
		mov rsi, qword [rsp + 32]
		call linux.munmap
	.str_err:
		lea rdi, [s_str_err]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

	// _ptr_width_at(addr=rdi) -> rax=4 or 8
_ptr_width_at:
	frame save rbx, align 16
		mov rbx, rdi
		call pe.module_kind_va
		cmp eax, pe.MOD_PE32
		je .w4
		cmp eax, pe.MOD_ELF32
		je .w4
		cmp eax, pe.MOD_PE32P
		je .w8
		cmp eax, pe.MOD_ELF64
		je .w8
		call treg.ptr_size
		jmp .out
	.w4:
		mov eax, 4
		jmp .out
	.w8:
		mov eax, 8
	.out:
	end
	ret

	// _ptr_preview(val=rdi) — if readable printable, append " \"...\""
_ptr_preview:
	frame save rbx, r12, locals(buf: u8[112]), align 16
		mov rbx, rdi
		test rbx, rbx
		jz .done
		mov rdi, rbx
		lea rsi, [rsp]
		mov edx, 64
		call cmn.read_va
		test rax, rax
		jle .done
		mov r12, rax
		movzx eax, byte [rsp]
		cmp al, 0x20
		jb .done
		cmp al, 0x7e
		ja .done
		// scan NUL
		xor ecx, ecx
	.sc:
		cmp rcx, r12
		jae .pr
		cmp byte [rsp + rcx], 0
		je .pr
		inc rcx
		jmp .sc
	.pr:
		mov qword [rsp + 72], rcx
		sub rsp, 16
		mov byte [rsp], ' '
		mov rdi, rsp
		mov esi, 1
		call io.write_str
		add rsp, 16
		lea rdi, [rsp + 0]
		mov rsi, qword [rsp + 72]
		call ctypes.print_quoted_ascii
	.done:
	end
	ret

	// ptr <addr> [depth]
cmd_ptr:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[160]), align 16
		// [rsp+0]=depth [8]=visited ptr [16]=alloc [24]=addr [32]=width [40]=count [48]=val [56]=cur
		mov r12, rdi
		mov r13, rsi
		mov qword [rsp + 0], 3
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 24], rax
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .have_depth
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .have_depth
		test rax, rax
		jz .have_depth
		mov qword [rsp + 0], rax
	.have_depth:
		// clamp depth to 1..1024
		mov rax, qword [rsp + 0]
		test rax, rax
		jnz .depth_nz
		mov eax, 1
		jmp .depth_store
	.depth_nz:
		cmp rax, 1024
		jbe .depth_store
		mov eax, 1024
	.depth_store:
		mov qword [rsp + 0], rax
		mov rdi, qword [rsp + 24]
		call _ptr_width_at
		mov qword [rsp + 32], rax
		// alloc visited = depth*8
		mov rax, qword [rsp + 0]
		mov rcx, 0x1ffffffffffffffe
		cmp rax, rcx
		ja .ok
		shl rax, 3
		add rax, 8
		mov qword [rsp + 16], rax
		mov rdi, rax
		mov esi, sys.PROT_READ | sys.PROT_WRITE
		call linux.mmap_anon
		test rax, rax
		js .ok
		mov qword [rsp + 8], rax
		mov qword [rsp + 40], 0          // count
		mov rax, qword [rsp + 24]
		mov qword [rsp + 56], rax        // cur
		xor r14d, r14d                   // depth idx
	.hop:
		cmp r14, qword [rsp + 0]
		jae .free_done
		mov r15, qword [rsp + 56]        // cur
		// cycle check against visited[0..count)
		xor r12d, r12d
	.cyc_lp:
		cmp r12, qword [rsp + 40]
		jae .no_cycle
		mov rax, qword [rsp + 8]
		cmp qword [rax + r12 * 8], r15
		je .cyc_found
		inc r12
		jmp .cyc_lp
	.cyc_found:
		lea rdi, [s_ptr_cycle]
		call io.write_cstr
		mov rdi, r15
		call io.write_hex64
		lea rdi, [s_rparen_nl]
		call io.write_cstr
		jmp .free_done
	.no_cycle:
		mov rax, qword [rsp + 8]
		mov rcx, qword [rsp + 40]
		mov qword [rax + rcx * 8], r15
		inc qword [rsp + 40]
		// read pointer
		mov rdi, r15
		lea rsi, [rsp + 64]
		mov rdx, qword [rsp + 32]
		call cmn.read_va
		cmp rax, qword [rsp + 32]
		jb .hop_unmapped
		mov rax, qword [rsp + 32]
		cmp rax, 4
		jne .rd64
		mov eax, dword [rsp + 64]
		jmp .rd_ok
	.rd64:
		mov rax, qword [rsp + 64]
	.rd_ok:
		mov qword [rsp + 48], rax
		mov rdi, r15
		call io.write_hex64
		lea rdi, [s_ptr_arrow]
		call io.write_cstr
		mov rdi, qword [rsp + 48]
		call io.write_hex64
		mov rdi, qword [rsp + 48]
		call pe.write_va_sym
		mov rdi, qword [rsp + 48]
		call _ptr_preview
		call io.write_nl
		cmp qword [rsp + 48], 0
		je .free_done
		mov rax, qword [rsp + 48]
		mov qword [rsp + 56], rax
		inc r14
		jmp .hop
	.hop_unmapped:
		mov rdi, r15
		call io.write_hex64
		lea rdi, [s_ptr_arrow]
		call io.write_cstr
		lea rdi, [s_ptr_unmapped]
		call io.write_cstr
		call io.write_nl
	.free_done:
		mov rdi, qword [rsp + 8]
		mov rsi, qword [rsp + 16]
		call linux.munmap
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

	// list-walk <addr> <next_off> [max_nodes] [TypeName]
cmd_list_walk:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[192]), align 16
		// [rsp+0]=addr [8]=next_off [16]=max [24]=width [32]=visited
		// [40]=alloc [48]=type ptr [56]=cur [64]=count [72]=next_off_value
		// [80]=type name ptr [88]=type name len
		mov r12, rdi
		mov r13, rsi
		mov qword [rsp + 16], 16
		mov qword [rsp + 48], 0
		mov qword [rsp + 80], 0
		mov qword [rsp + 88], 0
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 0], rax
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov qword [rsp + 8], rax
		// optional max_nodes
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .have_max
		mov r12, rcx
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		call clip.parse_u64
		test rdx, rdx
		jz .maybe_type
		test rax, rax
		jz .have_max
		mov qword [rsp + 16], rax
		jmp .after_max
	.maybe_type:
		mov qword [rsp + 80], r14
		mov qword [rsp + 88], r15
		// also second token as type if max not provided
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .resolve_type
		mov qword [rsp + 80], rax
		mov qword [rsp + 88], rdx
		jmp .resolve_type
	.have_max:
	.after_max:
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .resolve_type
		mov qword [rsp + 80], rax
		mov qword [rsp + 88], rdx
	.resolve_type:
		cmp qword [rsp + 88], 0
		je .type_done
		mov rdi, qword [rsp + 80]
		mov rsi, qword [rsp + 88]
		call treg.find
		mov qword [rsp + 48], rax
	.type_done:
		// clamp max_nodes to 1..65536
		mov rax, qword [rsp + 16]
		test rax, rax
		jnz .max_nz
		mov eax, 1
		jmp .max_store
	.max_nz:
		cmp rax, 65536
		jbe .max_store
		mov eax, 65536
	.max_store:
		mov qword [rsp + 16], rax
		mov rdi, qword [rsp + 0]
		call _ptr_width_at
		mov qword [rsp + 24], rax
		mov rax, qword [rsp + 16]
		mov rcx, 0x1ffffffffffffffe
		cmp rax, rcx
		ja .ok
		inc rax
		shl rax, 3
		mov qword [rsp + 40], rax
		mov rdi, rax
		mov esi, sys.PROT_READ | sys.PROT_WRITE
		call linux.mmap_anon
		test rax, rax
		js .ok
		mov qword [rsp + 32], rax
		mov qword [rsp + 64], 0
		mov rcx, qword [rsp + 0]
		mov qword [rsp + 56], rcx
	.node_lp:
		mov rcx, qword [rsp + 64]
		cmp rcx, qword [rsp + 16]
		jae .free_done
		// print node line
		lea rdi, [s_lw_node]
		call io.write_cstr
		mov rdi, qword [rsp + 56]
		call io.write_hex64
		call io.write_nl
		// typed decode if requested
		mov rax, qword [rsp + 48]
		test rax, rax
		jz .no_type
		mov rdi, rax
		mov rsi, qword [rsp + 56]
		mov edx, 1
		mov ecx, 2
		call ctypes.decode_type_def
	.no_type:
		// mark visited
		mov rax, qword [rsp + 32]
		mov rcx, qword [rsp + 64]
		mov rdx, qword [rsp + 56]
		mov qword [rax + rcx * 8], rdx
		inc qword [rsp + 64]
		// read next pointer
		mov rdi, qword [rsp + 56]
		add rdi, qword [rsp + 8]
		lea rsi, [rsp + 96]
		mov rdx, qword [rsp + 24]
		call cmn.read_va
		cmp rax, qword [rsp + 24]
		jb .lw_unmapped
		mov rax, qword [rsp + 24]
		cmp rax, 4
		jne .lw64
		mov eax, dword [rsp + 96]
		jmp .lw_val
	.lw64:
		mov rax, qword [rsp + 96]
	.lw_val:
		mov qword [rsp + 72], rax
		test rax, rax
		jz .lw_end
		// cycle check
		xor r12d, r12d
	.lw_cyc:
		cmp r12, qword [rsp + 64]
		jae .lw_adv
		mov rax, qword [rsp + 32]
		mov rcx, qword [rsp + 72]
		cmp qword [rax + r12 * 8], rcx
		je .lw_cycle
		inc r12
		jmp .lw_cyc
	.lw_adv:
		mov rax, qword [rsp + 72]
		mov qword [rsp + 56], rax
		jmp .node_lp
	.lw_end:
		lea rdi, [s_lw_end]
		call io.write_cstr
		jmp .free_done
	.lw_unmapped:
		lea rdi, [s_lw_unmap]
		call io.write_cstr
		jmp .free_done
	.lw_cycle:
		lea rdi, [s_lw_cycle]
		call io.write_cstr
		mov rdi, qword [rsp + 72]
		call io.write_hex64
		call io.write_nl
	.free_done:
		mov rdi, qword [rsp + 32]
		mov rsi, qword [rsp + 40]
		call linux.munmap
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

	// cpp string <addr> [msvc32|msvc64|libstdcxx]
	// cpp vector <addr> [elem_size] [count]
cmd_cpp:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[256]), align 16
		// [0]=addr [8]=mode [16]=elem_size [24]=count [32]=type ptr etc
		// [64..127]=object header bytes, [128]=size [136]=cap [144]=data ptr
		// [152]=dbuf [160]=dalloc [168]=inline flag
		mov r12, rdi
		mov r13, rsi
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r14, rax
		mov r15, rdx
		mov rbx, rcx
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_c_string]
		call cmn.tok_is
		test rax, rax
		jnz .do_string
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_c_vector]
		call cmn.tok_is
		test rax, rax
		jnz .do_vector
		lea rdi, [s_cpp_unknown]
		call io.write_cstr
		jmp .ok
	.do_string:
		mov qword [rsp + 8], 0          // mode msvc32 default
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov rbx, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 0], rax
		// optional mode
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .str_have_mode
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_c_msvc64]
		call cmn.tok_is
		test rax, rax
		jz .chk_libstd
		mov qword [rsp + 8], 1
		jmp .str_have_mode
	.chk_libstd:
		mov rdi, r14
		mov rsi, r15
		lea rdx, [s_c_libstd]
		call cmn.tok_is
		test rax, rax
		jz .chk_msvc32
		mov qword [rsp + 8], 2
		jmp .str_have_mode
	.chk_msvc32:
		mov qword [rsp + 8], 0
	.str_have_mode:
		// read header bytes based mode
		mov rax, qword [rsp + 8]
		cmp rax, 1
		je .str_hdr64
		cmp rax, 2
		je .str_hdr_std
		// msvc32: 24 bytes
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 64]
		mov edx, 24
		call cmn.read_va
		cmp rax, 24
		jb .str_bad
		mov eax, dword [rsp + 64 + 16]
		mov qword [rsp + 128], rax      // size
		mov eax, dword [rsp + 64 + 20]
		mov qword [rsp + 136], rax      // cap
		cmp rax, 15
		ja .s32_heap
		mov rax, qword [rsp + 0]
		mov qword [rsp + 144], rax
		mov qword [rsp + 168], 1
		jmp .str_load_data
	.s32_heap:
		mov eax, dword [rsp + 64 + 0]
		mov qword [rsp + 144], rax
		mov qword [rsp + 168], 0
		jmp .str_load_data
	.str_hdr64:
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 64]
		mov edx, 32
		call cmn.read_va
		cmp rax, 32
		jb .str_bad
		mov rax, qword [rsp + 64 + 16]
		mov qword [rsp + 128], rax
		mov rax, qword [rsp + 64 + 24]
		mov qword [rsp + 136], rax
		cmp rax, 15
		ja .s64_heap
		mov rax, qword [rsp + 0]
		mov qword [rsp + 144], rax
		mov qword [rsp + 168], 1
		jmp .str_load_data
	.s64_heap:
		mov rax, qword [rsp + 64 + 0]
		mov qword [rsp + 144], rax
		mov qword [rsp + 168], 0
		jmp .str_load_data
	.str_hdr_std:
		mov rdi, qword [rsp + 0]
		call _ptr_width_at
		mov qword [rsp + 176], rax      // width
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 64]
		mov rdx, rax
		shl rdx, 1
		call cmn.read_va
		test rax, rax
		jle .str_bad
		mov rax, qword [rsp + 176]
		cmp rax, 4
		jne .std64
		mov eax, dword [rsp + 64]
		mov qword [rsp + 144], rax
		mov eax, dword [rsp + 68]
		mov qword [rsp + 128], rax
		jmp .std_cap
	.std64:
		mov rax, qword [rsp + 64]
		mov qword [rsp + 144], rax
		mov rax, qword [rsp + 72]
		mov qword [rsp + 128], rax
	.std_cap:
		mov rax, qword [rsp + 176]
		shl rax, 1
		add rax, qword [rsp + 0]
		cmp qword [rsp + 144], rax
		jne .std_heap_cap
		mov qword [rsp + 136], 15
		mov qword [rsp + 168], 1
		jmp .str_load_data
	.std_heap_cap:
		mov rdi, qword [rsp + 0]
		add rdi, rax
		lea rsi, [rsp + 80]
		mov rdx, qword [rsp + 176]
		call cmn.read_va
		mov rax, qword [rsp + 80]
		mov qword [rsp + 136], rax
		mov qword [rsp + 168], 0
	.str_load_data:
		// clamp read length to 4096 (never allocate based on corrupt guest size)
		mov rax, qword [rsp + 128]
		xor ecx, ecx
		cmp rax, 4096
		jbe .str_sz_clamped
		mov ecx, 1
		mov eax, 4096
	.str_sz_clamped:
		mov qword [rsp + 192], rax      // bytes to read/mmap
		mov qword [rsp + 200], rcx      // truncated flag
		add rax, 16
		mov qword [rsp + 160], rax
		mov rdi, rax
		mov esi, sys.PROT_READ | sys.PROT_WRITE
		call linux.mmap_anon
		test rax, rax
		js .str_bad
		mov qword [rsp + 152], rax
		// read data bytes (clamped length)
		mov rdi, qword [rsp + 144]
		mov rsi, qword [rsp + 152]
		mov rdx, qword [rsp + 192]
		test rdx, rdx
		jz .str_have_data
		call cmn.read_va
		test rax, rax
		jle .str_zero_data
		mov qword [rsp + 184], rax
		jmp .str_print
	.str_zero_data:
		mov qword [rsp + 184], 0
		jmp .str_print
	.str_have_data:
		mov qword [rsp + 184], 0
	.str_print:
		lea rdi, [s_cpp_string]
		call io.write_cstr
		// print mode name
		mov rax, qword [rsp + 8]
		lea rdi, [s_c_msvc32]
		cmp rax, 1
		jne .pm_ok
		lea rdi, [s_c_msvc64]
	.pm_ok:
		cmp rax, 2
		jne .pm_ok2
		lea rdi, [s_c_libstd]
	.pm_ok2:
		call io.write_cstr
		lea rdi, [s_cpp_size]
		call io.write_cstr
		mov rdi, qword [rsp + 128]
		call io.write_dec64
		lea rdi, [s_cpp_cap]
		call io.write_cstr
		mov rdi, qword [rsp + 136]
		call io.write_dec64
		cmp qword [rsp + 168], 0
		je .pm_heap
		lea rdi, [s_cpp_inline]
		call io.write_cstr
		jmp .pm_data
	.pm_heap:
		lea rdi, [s_cpp_heap]
		call io.write_cstr
	.pm_data:
		mov rdi, qword [rsp + 152]
		mov rsi, qword [rsp + 184]
		call ctypes.print_quoted_ascii
		cmp qword [rsp + 200], 0
		je .pm_nl
		lea rdi, [s_cpp_trunc]
		call io.write_cstr
	.pm_nl:
		call io.write_nl
		mov rdi, qword [rsp + 152]
		mov rsi, qword [rsp + 160]
		call linux.munmap
		jmp .ok
	.str_bad:
		lea rdi, [cmn.s_err_mem]
		call io.write_cstr
		jmp .ok

	.do_vector:
		mov qword [rsp + 16], 1         // elem_size default 1
		mov qword [rsp + 24], 0         // count optional
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov rbx, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 0], rax
		// optional elem_size
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .vec_go
		mov r14, rax
		mov r15, rdx
		mov rdi, r14
		mov rsi, r15
		call clip.parse_u64
		test rdx, rdx
		jz .vec_go
		test rax, rax
		jz .vec_go
		mov qword [rsp + 16], rax
		mov rdi, rbx
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .vec_go
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .vec_go
		mov qword [rsp + 24], rax
	.vec_go:
		mov rdi, qword [rsp + 0]
		call _ptr_width_at
		mov qword [rsp + 176], rax      // ptr width
		mov rdi, qword [rsp + 0]
		lea rsi, [rsp + 64]
		mov rdx, rax
		imul rdx, 3
		call cmn.read_va
		mov rcx, qword [rsp + 176]
		imul rcx, 3
		cmp rax, rcx
		jb .vec_bad
		// read begin/end/cap
		mov rax, qword [rsp + 176]
		cmp rax, 4
		jne .vec64
		mov eax, dword [rsp + 64]
		mov qword [rsp + 128], rax      // begin
		mov eax, dword [rsp + 68]
		mov qword [rsp + 136], rax      // end
		mov eax, dword [rsp + 72]
		mov qword [rsp + 144], rax      // cap
		jmp .vec_fields
	.vec64:
		mov rax, qword [rsp + 64]
		mov qword [rsp + 128], rax
		mov rax, qword [rsp + 72]
		mov qword [rsp + 136], rax
		mov rax, qword [rsp + 80]
		mov qword [rsp + 144], rax
	.vec_fields:
		mov rax, qword [rsp + 136]
		cmp rax, qword [rsp + 128]
		jae .vec_end_ge
		xor eax, eax
		jmp .vec_count_ok
	.vec_end_ge:
		sub rax, qword [rsp + 128]
		xor edx, edx
		div qword [rsp + 16]
	.vec_count_ok:
		mov qword [rsp + 152], rax      // computed count
		// print count = min/computed? print computed count
		lea rdi, [s_cpp_vector]
		call io.write_cstr
		mov rdi, qword [rsp + 128]
		call io.write_hex64
		lea rdi, [s_cpp_end]
		call io.write_cstr
		mov rdi, qword [rsp + 136]
		call io.write_hex64
		lea rdi, [s_cpp_cap2]
		call io.write_cstr
		mov rdi, qword [rsp + 144]
		call io.write_hex64
		lea rdi, [s_cpp_count]
		call io.write_cstr
		mov rdi, qword [rsp + 152]
		call io.write_dec64
		lea rdi, [s_cpp_esize]
		call io.write_cstr
		mov rdi, qword [rsp + 16]
		call io.write_dec64
		call io.write_nl
		// elements to print
		mov r14, qword [rsp + 152]
		mov rax, qword [rsp + 24]
		test rax, rax
		jnz .vec_explicit_cnt
		cmp r14, 256
		jbe .vec_cap_total
		mov r14d, 256
		jmp .vec_cap_total
	.vec_explicit_cnt:
		cmp rax, r14
		jae .vec_cap_total
		mov r14, rax
	.vec_cap_total:
		cmp r14, 4096
		jbe .vec_print_cnt
		mov r14d, 4096
	.vec_print_cnt:
		xor r15d, r15d
	.vec_lp:
		cmp r15, r14
		jae .ok
		mov rax, qword [rsp + 16]
		imul rax, r15
		add rax, qword [rsp + 128]
		mov rdi, rax
		lea rsi, [rsp + 96]
		mov rdx, qword [rsp + 16]
		cmp rdx, 8
		jbe .vec_rd_ok
		mov edx, 8
	.vec_rd_ok:
		call cmn.read_va
		test rax, rax
		jle .vec_nx
		mov rcx, qword [rsp + 16]
		cmp rcx, 4
		jne .vec_chk8
		mov eax, dword [rsp + 96]
		mov qword [rsp + 184], rax
		jmp .vec_val
	.vec_chk8:
		cmp rcx, 8
		jne .vec_byte
		mov rax, qword [rsp + 96]
		mov qword [rsp + 184], rax
		jmp .vec_val
	.vec_byte:
		movzx eax, byte [rsp + 96]
		mov qword [rsp + 184], rax
	.vec_val:
		lea rdi, [s_cpp_elem]
		call io.write_cstr
		mov rdi, r15
		call io.write_dec64
		lea rdi, [s_cpp_elem2]
		call io.write_cstr
		mov rdi, qword [rsp + 184]
		mov rsi, qword [rsp + 16]
		cmp rsi, 8
		jbe .vec_w_ok
		mov esi, 8
	.vec_w_ok:
		shl rsi, 1
		call ctypes.print_hex_n
		call io.write_nl
	.vec_nx:
		inc r15
		jmp .vec_lp
	.vec_bad:
		lea rdi, [cmn.s_err_mem]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

	// dump <addr> <len> <file>
cmd_dump:
	frame save rbx, r12, r13, r14, r15, locals(buf: u8[4416]), align 16
		// [0..4095]=stream buffer, [4096..4351]=path C string
		// [4352]=chunk, [4360]=orig_addr, [4368]=len
		mov r12, rdi
		mov r13, rsi
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call cmn.resolve_addr
		test rdx, rdx
		jz .bad_sym
		mov qword [rsp + 4360], rax
		mov qword [rsp + 4360], rax
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		mov r12, rcx
		mov rdi, rax
		mov rsi, rdx
		call clip.parse_u64
		test rdx, rdx
		jz .usage
		mov qword [rsp + 4368], rax
		mov rdi, r12
		mov rsi, r13
		call clip.next_tok
		test rdx, rdx
		jz .usage
		cmp rdx, 255
		jae .usage
		mov r14, rax
		xor ecx, ecx
	.cp_path:
		cmp rcx, rdx
		jae .cp_done
		mov r8b, byte [r14 + rcx]
		mov byte [rsp + 4096 + rcx], r8b
		inc rcx
		jmp .cp_path
	.cp_done:
		mov byte [rsp + 4096 + rcx], 0
		// open file
		mov rdi, sys.AT_FDCWD
		lea rsi, [rsp + 4096]
		mov edx, sys.O_WRONLY | sys.O_CREAT | sys.O_TRUNC | sys.O_CLOEXEC
		mov ecx, 420
		call linux.openat
		test rax, rax
		js .open_err
		mov rbx, rax                    // fd
		mov r12, qword [rsp + 4360]     // cur addr
		mov r13, qword [rsp + 4368]     // remaining
		xor r14d, r14d                  // total
	.loop:
		test r13, r13
		jz .close_print
		mov rax, r13
		cmp rax, 4096
		jbe .chunk_ok
		mov eax, 4096
	.chunk_ok:
		mov qword [rsp + 4352], rax
		mov rdi, r12
		lea rsi, [rsp + 0]
		mov rdx, rax
		call cmn.read_va
		test rax, rax
		jle .close_print
		mov r15, rax                    // got
		mov rdi, rbx
		lea rsi, [rsp + 0]
		mov rdx, r15
		call linux.write_all
		test rax, rax
		js .close_print
		add r14, r15
		add r12, r15
		sub r13, r15
		cmp r15, qword [rsp + 4352]
		jb .close_print
		jmp .loop
	.close_print:
		mov rdi, rbx
		call linux.close
		lea rdi, [s_dump_wrote]
		call io.write_cstr
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_dump_to]
		call io.write_cstr
		lea rdi, [rsp + 4096]
		call io.write_cstr
		call io.write_nl
		cmp r14, qword [rsp + 4368]
		jae .ok
		lea rdi, [s_dump_warn]
		call io.write_cstr
		mov rdi, r14
		call io.write_dec64
		lea rdi, [s_dump_slash]
		call io.write_cstr
		mov rdi, qword [rsp + 4368]
		call io.write_dec64
		lea rdi, [s_dump_rem]
		call io.write_cstr
		mov rdi, qword [rsp + 4360]
		add rdi, r14
		call io.write_hex64
		lea rdi, [s_rparen_nl]
		call io.write_cstr
		jmp .ok
	.open_err:
		lea rdi, [s_dump_open]
		call io.write_cstr
		jmp .ok
	.bad_sym:
		lea rdi, [cmn.s_err_sym]
		call io.write_cstr
		jmp .ok
	.usage:
		lea rdi, [cmn.s_err_usage]
		call io.write_cstr
	.ok:
		xor eax, eax
	end
	ret

end
