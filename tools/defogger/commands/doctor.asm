// tools/defogger/commands/doctor.asm — target & capability doctor summary command
// Regions: rodata, text

import "std/str.hydro" as str
import "defogger/api/types.asm" as kapi
import "defogger/platform/linux/io.asm" as io
import "defogger/core/pe.asm" as pe
import "defogger/core/offline.asm" as offl
import "defogger/core/abi.asm" as abi
import "defogger/core/annot.asm" as annot
import "defogger/target/linux/breakpoints.asm" as bpt
import "defogger/commands/state.asm" as st
import "defogger/commands/common.asm" as cmn
import "defogger/commands/annot.asm" as annotcmd


region rodata, align=8
if_arch x86_64
	s_os:          byte "linux", 0
	s_bit64:       byte "64-bit", 0
	s_bit32:       byte "32-bit", 0
	s_bit32c:      byte "32-bit compat", 0
	s_live:        byte "live", 0
	s_offline:     byte "offline", 0
	s_idle:        byte "idle", 0
	s_t_m00:       byte "target: os=linux bitness=", 0
	s_t_abi:       byte " abi=", 0
	s_t_mode:      byte " mode=", 0
	s_t_live:      byte " live=", 0
	s_t_pid:       byte " pid=", 0
	s_t_file:      byte " file=", 0
	s_t_wine:      byte "wine: ", 0
	s_t_wow:       byte " wow64: ", 0
	s_t_compat:    byte " compat32: ", 0
	s_t_hw:        byte "hw slots: ", 0
	s_t_hw2:       byte "/4 free (", 0
	s_t_hw3:       byte "/4 used)", 0
	s_t_bp:        byte "bp mode: ", 0
	s_t_preset:    byte "preset: ", 0
	s_t_side:      byte "sidecars: defogger=", 0
	s_t_yes:       byte "loaded", 0
	s_t_no:        byte "not loaded", 0
	s_t_notes:     byte " notes=", 0
	s_t_ann:       byte "annotations: SYM=", 0
	s_t_cmt:       byte " CMT=", 0
	s_t_bmk:       byte " BMK=", 0
	s_t_type:      byte " TYPE=", 0
	s_t_mods:      byte "modules: ", 0
	s_t_mod:       byte "module ", 0
	s_t_base:      byte " base=", 0
	s_t_size:      byte " size=", 0
	s_t_fmt:       byte " format=", 0
	s_t_nomod:     byte "none", 0
	s_mode_auto:   byte "auto", 0
	s_mode_hw:     byte "hw", 0
	s_mode_sw:     byte "sw", 0
	s_preset_linux:byte "linux", 0
	s_preset_wine: byte "wine", 0
	s_k_pe32:      byte "PE32", 0
	s_k_pe32p:     byte "PE32+", 0
	s_k_elf32:     byte "ELF32", 0
	s_k_elf64:     byte "ELF64", 0
	s_k_unk:       byte "unknown", 0
	s_j_open:      byte "{\"os\":\"linux\",\"bitness\":\"", 0
	s_j_bits:      byte "\",\"bits\":", 0
	s_j_compat:    byte ",\"compat32\":", 0
	s_j_abi:       byte ",\"abi\":", 0
	s_j_mode:      byte ",\"mode\":", 0
	s_j_live:      byte ",\"live\":", 0
	s_j_pid:       byte ",\"pid\":", 0
	s_j_file:      byte ",\"file\":", 0
	s_j_wine:      byte ",\"wine\":", 0
	s_j_wow:       byte ",\"wow64\":", 0
	s_j_hwf:       byte ",\"hw_slots_free\":", 0
	s_j_hwu:       byte ",\"hw_slots_used\":", 0
	s_j_hwt:       byte ",\"hw_slots_total\":4", 0
	s_j_bpm:       byte ",\"bp_mode\":", 0
	s_j_preset:    byte ",\"exception_preset\":", 0
	s_j_dfg:       byte ",\"defogger_sidecar\":", 0
	s_j_notes:     byte ",\"notes_sidecar\":", 0
	s_j_an_sym:    byte ",\"annotation_symbols\":", 0
	s_j_an_cmt:    byte ",\"annotation_comments\":", 0
	s_j_an_bmk:    byte ",\"annotation_bookmarks\":", 0
	s_j_an_typ:    byte ",\"annotation_types\":", 0
	s_j_mods:      byte ",\"modules\":[", 0
	s_j_mod_p:     byte "{\"name\":", 0
	s_j_mod_base:  byte ",\"base\":\"", 0
	s_j_mod_size:  byte "\",\"size\":\"", 0
	s_j_mod_fmt:   byte "\",\"format\":", 0
	s_j_mod_path:  byte ",\"path\":", 0
	s_j_end:       byte "]}\n", 0
	s_h_doc_tsv:   byte "os\tbitness\tabi\tmode\tpid\twine\twow64\tcompat32\thw_slots_free\tbp_mode\tpreset\tmodules\tannotation_symbols\tannotation_comments\tannotation_bookmarks\tannotation_types\tnotes_sidecar\n", 0
	s_tab:         byte 9, 0
	s_comma1:      byte 44, 0
	s_quote:       byte 34, 0
	s_rbrace:      byte 125, 0
	s_empty_json:  byte 34, 34, 0
end
end

if_arch x86_64
	contract _kind_name
		inputs    rdi
		outputs   rax
		clobbers  flags
		stack_max 0
		stack_net 0
	end
	contract _bitness_str
		inputs    none
		outputs   rax
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 16
		stack_net 0
	end
	contract cmd_doctor
		inputs    rdi, rsi, rdx, rcx
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 4544
		stack_net 0
	end
end

region text, align=16
if_arch x86_64
	_kind_name:
		cmp edi, pe.MOD_PE32
		je .pe32
		cmp edi, pe.MOD_PE32P
		je .pe32p
		cmp edi, pe.MOD_ELF32
		je .elf32
		cmp edi, pe.MOD_ELF64
		je .elf64
		lea rax, [s_k_unk]
		ret
	.pe32:
		lea rax, [s_k_pe32]
		ret
	.pe32p:
		lea rax, [s_k_pe32p]
		ret
	.elf32:
		lea rax, [s_k_elf32]
		ret
	.elf64:
		lea rax, [s_k_elf64]
		ret

	_bitness_str:
		// returns string and bits in rdx? caller uses helper write; return pointer, and separate helper for bits.
		call cmn.target_x86_bits
		cmp eax, 32
		je .b32
		lea rax, [s_bit64]
		ret
	.b32:
		lea rax, [s_bit32]
		ret

	cmd_doctor:
		frame save rbx, r12, r13, r14, r15, locals(buf: u8[160]), align 16
			// [rsp+0]=bitness (32/64), [rsp+8]=hw_used, [rsp+16]=wine, [rsp+24]=mode ptr,
			// [rsp+32]=counts? use locals
			call cmn.target_x86_bits
			mov qword [rsp + 0], rax
			lea rdi, [st.g_ctx]
			call bpt.count_hw_used
			mov qword [rsp + 8], rax
			call cmn.target_is_wine
			mov qword [rsp + 16], rax
			cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
			je .d_off
			lea rax, [s_live]
			jmp .d_mode_set
		.d_off:
			call offl.has_images
			test rax, rax
			jz .d_idle
			lea rax, [s_offline]
			jmp .d_mode_set
		.d_idle:
			lea rax, [s_idle]
		.d_mode_set:
			mov qword [rsp + 24], rax
			// determine file path: module 0 if loaded else last prog path
			xor r15d, r15d                  // path ptr
			xor ebx, ebx                    // path len
			call offl.module_num
			test rax, rax
			jz .d_try_prog
			xor edi, edi
			call offl.module_at
			test rax, rax
			jz .d_try_prog
			mov r15, qword [rax + pe.ModuleEntry.path]
			mov ebx, dword [rax + pe.ModuleEntry.path_len]
			jmp .d_path_ok
		.d_try_prog:
			lea r15, [st.g_last_prog_path]
			mov rdi, r15
			call str.len
			mov rbx, rax
		.d_path_ok:
			cmp dword [st.g_out_fmt], 1
			je .d_json
			cmp dword [st.g_out_fmt], 2
			je .d_tsv
			// text output
			lea rdi, [s_t_m00]
			call io.write_cstr
			cmp qword [rsp + 0], 32
			je .dt_bit32
			lea rdi, [s_bit64]
			jmp .dt_bit_pr
		.dt_bit32:
			lea rdi, [s_bit32]
		.dt_bit_pr:
			call io.write_cstr
			lea rdi, [s_t_abi]
			call io.write_cstr
			mov edi, dword [st.g_abi_mode]
			call abi.name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_t_mode]
			call io.write_cstr
			mov rdi, qword [rsp + 24]
			call io.write_cstr
			lea rdi, [s_t_live]
			call io.write_cstr
			cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
			setne al
			movzx edi, al
			call cmn.json_bool_val
			lea rdi, [s_t_pid]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
			call io.write_dec64
			lea rdi, [s_t_file]
			call io.write_cstr
			mov rdi, r15
			mov rsi, rbx
			call io.write_str
			call io.write_nl
			lea rdi, [s_t_wine]
			call io.write_cstr
			mov rdi, qword [rsp + 16]
			call cmn.json_bool_val
			lea rdi, [s_t_wow]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 16], 0
			je .dt_wow_pr
			cmp qword [rsp + 0], 32
			sete dil
		.dt_wow_pr:
			call cmn.json_bool_val
			lea rdi, [s_t_compat]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 0], 32
			sete dil
			movzx edi, dil
			call cmn.json_bool_val
			call io.write_nl
			lea rdi, [s_t_hw]
			call io.write_cstr
			mov edi, 4
			sub rdi, qword [rsp + 8]
			call io.write_dec64
			lea rdi, [s_t_hw2]
			call io.write_cstr
			mov rdi, qword [rsp + 8]
			call io.write_dec64
			lea rdi, [s_t_hw3]
			call io.write_cstr
			call io.write_nl
			lea rdi, [s_t_bp]
			call io.write_cstr
			mov eax, dword [st.g_bp_mode]
			cmp eax, kapi.BP_MODE_HW
			je .dt_bphw
			cmp eax, kapi.BP_MODE_SW
			je .dt_bpsw
			lea rdi, [s_mode_auto]
			jmp .dt_bppr
		.dt_bphw:
			lea rdi, [s_mode_hw]
			jmp .dt_bppr
		.dt_bpsw:
			lea rdi, [s_mode_sw]
		.dt_bppr:
			call io.write_cstr
			call io.write_nl
			lea rdi, [s_t_preset]
			call io.write_cstr
			cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
			je .dt_pw
			lea rdi, [s_preset_linux]
			jmp .dt_pp
		.dt_pw:
			lea rdi, [s_preset_wine]
		.dt_pp:
			call io.write_cstr
			call io.write_nl
			lea rdi, [s_t_side]
			call io.write_cstr
			cmp dword [st.g_dfg_loaded], 0
			je .dt_nodfg
			lea rdi, [s_t_yes]
			jmp .dt_dfgpr
		.dt_nodfg:
			lea rdi, [s_t_no]
		.dt_dfgpr:
			call io.write_cstr
			lea rdi, [s_t_notes]
			call io.write_cstr
			call annotcmd.auto_notes_path
			test rax, rax
			jz .dt_nonames
			mov rdi, rax
			call io.write_cstr
			jmp .dt_nl2
		.dt_nonames:
			lea rdi, [s_t_nomod]
			call io.write_cstr
		.dt_nl2:
			call io.write_nl
			lea rdi, [s_t_ann]
			call io.write_cstr
			mov edi, annot.ANNOT_SYM
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_t_cmt]
			call io.write_cstr
			mov edi, annot.ANNOT_CMT
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_t_bmk]
			call io.write_cstr
			mov edi, annot.ANNOT_BMK
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_t_type]
			call io.write_cstr
			mov edi, annot.ANNOT_TYPE
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			call io.write_nl
			// modules
			call offl.module_num
			mov r12, rax
			lea rdi, [s_t_mods]
			call io.write_cstr
			mov rdi, r12
			call io.write_dec64
			call io.write_nl
			xor r13d, r13d
		.dt_mlp:
			cmp r13, r12
			jae .ok
			mov rdi, r13
			call offl.module_at
			test rax, rax
			jz .ok
			mov r14, rax
			lea rdi, [s_t_mod]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.path]
			mov esi, dword [r14 + pe.ModuleEntry.path_len]
			call io.write_str
			lea rdi, [s_t_base]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.base]
			call io.write_hex64
			lea rdi, [s_t_size]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.size]
			call io.write_hex64
			lea rdi, [s_t_fmt]
			call io.write_cstr
			mov edi, dword [r14 + pe.ModuleEntry.kind]
			call _kind_name
			mov rdi, rax
			call io.write_cstr
			call io.write_nl
			inc r13
			jmp .dt_mlp
		.d_json:
			lea rdi, [s_j_open]
			call io.write_cstr
			cmp qword [rsp + 0], 32
			je .dj_b32
			lea rdi, [s_bit64]
			jmp .dj_bpr
		.dj_b32:
			lea rdi, [s_bit32]
		.dj_bpr:
			call io.write_cstr
			lea rdi, [s_j_bits]
			call io.write_cstr
			mov rdi, qword [rsp + 0]
			call io.write_dec64
			lea rdi, [s_j_compat]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 0], 32
			sete dil
			movzx edi, dil
			call cmn.json_bool_val
			lea rdi, [s_j_abi]
			call io.write_cstr
			mov edi, dword [st.g_abi_mode]
			call abi.name
			mov r12, rax
			mov rdi, rax
			call str.len
			mov rdi, r12
			mov rsi, rax
			call cmn.json_str
			lea rdi, [s_j_mode]
			call io.write_cstr
			mov rdi, qword [rsp + 24]
			call str.len
			mov rsi, rax
			mov rdi, qword [rsp + 24]
			call cmn.json_str
			lea rdi, [s_j_live]
			call io.write_cstr
			cmp dword [st.g_ctx + kapi.TargetCtx.pid], 0
			setne al
			movzx edi, al
			call cmn.json_bool_val
			lea rdi, [s_j_pid]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
			call io.write_dec64
			lea rdi, [s_j_file]
			call io.write_cstr
			mov rdi, r15
			mov rsi, rbx
			call cmn.json_str
			lea rdi, [s_j_wine]
			call io.write_cstr
			mov rdi, qword [rsp + 16]
			call cmn.json_bool_val
			lea rdi, [s_j_wow]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 16], 0
			je .dj_wow_pr
			cmp qword [rsp + 0], 32
			sete dil
		.dj_wow_pr:
			movzx edi, dil
			call cmn.json_bool_val
			lea rdi, [s_j_hwf]
			call io.write_cstr
			mov edi, 4
			sub rdi, qword [rsp + 8]
			call io.write_dec64
			lea rdi, [s_j_hwu]
			call io.write_cstr
			mov rdi, qword [rsp + 8]
			call io.write_dec64
			lea rdi, [s_j_hwt]
			call io.write_cstr
			lea rdi, [s_j_bpm]
			call io.write_cstr
			mov eax, dword [st.g_bp_mode]
			cmp eax, kapi.BP_MODE_HW
			je .dj_bphw
			cmp eax, kapi.BP_MODE_SW
			je .dj_bpsw
			lea r12, [s_mode_auto]
			jmp .dj_bppr
		.dj_bphw:
			lea r12, [s_mode_hw]
			jmp .dj_bppr
		.dj_bpsw:
			lea r12, [s_mode_sw]
		.dj_bppr:
			mov rdi, r12
			call str.len
			mov rsi, rax
			mov rdi, r12
			call cmn.json_str
			lea rdi, [s_j_preset]
			call io.write_cstr
			cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
			je .dj_pw
			lea r12, [s_preset_linux]
			jmp .dj_ppr
		.dj_pw:
			lea r12, [s_preset_wine]
		.dj_ppr:
			mov rdi, r12
			call str.len
			mov rsi, rax
			mov rdi, r12
			call cmn.json_str
			lea rdi, [s_j_dfg]
			call io.write_cstr
			movzx edi, byte [st.g_dfg_loaded]
			call cmn.json_bool_val
			lea rdi, [s_j_notes]
			call io.write_cstr
			call annotcmd.auto_notes_path
			test rax, rax
			jz .dj_nonames
			mov r12, rax
			mov rdi, rax
			call str.len
			mov rdi, r12
			mov rsi, rax
			call cmn.json_str
			jmp .dj_an
		.dj_nonames:
			lea rdi, [s_empty_json]
			call io.write_cstr
		.dj_an:
			lea rdi, [s_j_an_sym]
			call io.write_cstr
			mov edi, annot.ANNOT_SYM
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_j_an_cmt]
			call io.write_cstr
			mov edi, annot.ANNOT_CMT
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_j_an_bmk]
			call io.write_cstr
			mov edi, annot.ANNOT_BMK
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_j_an_typ]
			call io.write_cstr
			mov edi, annot.ANNOT_TYPE
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_j_mods]
			call io.write_cstr
			call offl.module_num
			mov r12, rax
			xor r13d, r13d
		.dj_mlp:
			cmp r13, r12
			jae .dj_mdone
			mov rdi, r13
			call offl.module_at
			test rax, rax
			jz .dj_mdone
			mov r14, rax
			test r13, r13
			jz .dj_mnc
			lea rdi, [s_comma1]
			call io.write_cstr
		.dj_mnc:
			lea rdi, [s_j_mod_p]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.path]
			mov esi, dword [r14 + pe.ModuleEntry.path_len]
			call cmn.json_str
			lea rdi, [s_j_mod_base]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.base]
			call io.write_hex64
			lea rdi, [s_j_mod_size]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.size]
			call io.write_hex64
			lea rdi, [s_j_mod_fmt]
			call io.write_cstr
			mov edi, dword [r14 + pe.ModuleEntry.kind]
			call _kind_name
			mov rbx, rax
			mov rdi, rax
			call str.len
			mov rdi, rbx
			mov rsi, rax
			call cmn.json_str
			lea rdi, [s_j_mod_path]
			call io.write_cstr
			mov rdi, qword [r14 + pe.ModuleEntry.path]
			mov esi, dword [r14 + pe.ModuleEntry.path_len]
			call cmn.json_str
			lea rdi, [s_rbrace]
			call io.write_cstr
			inc r13
			jmp .dj_mlp
		.dj_mdone:
			lea rdi, [s_j_end]
			call io.write_cstr
			jmp .ok
		.d_tsv:
			lea rdi, [s_h_doc_tsv]
			call io.write_cstr
			lea rdi, [s_os]
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			cmp qword [rsp + 0], 32
			je .dt_b32v
			lea rdi, [s_bit64]
			jmp .dt_bprv
		.dt_b32v:
			lea rdi, [s_bit32]
		.dt_bprv:
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, dword [st.g_abi_mode]
			call abi.name
			mov rdi, rax
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			mov rdi, qword [rsp + 24]
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, dword [st.g_ctx + kapi.TargetCtx.pid]
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov rdi, qword [rsp + 16]
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 16], 0
			je .dt_wowv
			cmp qword [rsp + 0], 32
			sete dil
		.dt_wowv:
			movzx edi, dil
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			xor edi, edi
			cmp qword [rsp + 0], 32
			sete dil
			movzx edi, dil
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, 4
			sub rdi, qword [rsp + 8]
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov eax, dword [st.g_bp_mode]
			cmp eax, kapi.BP_MODE_HW
			je .dt_bphwv
			cmp eax, kapi.BP_MODE_SW
			je .dt_bpswv
			lea rdi, [s_mode_auto]
			jmp .dt_bpmv
		.dt_bphwv:
			lea rdi, [s_mode_hw]
			jmp .dt_bpmv
		.dt_bpswv:
			lea rdi, [s_mode_sw]
		.dt_bpmv:
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			cmp dword [st.g_exc_preset], kapi.EXC_PRESET_WINE
			je .dt_pwv
			lea rdi, [s_preset_linux]
			jmp .dt_presetv
		.dt_pwv:
			lea rdi, [s_preset_wine]
		.dt_presetv:
			call io.write_cstr
			lea rdi, [s_tab]
			call io.write_cstr
			call offl.module_num
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, annot.ANNOT_SYM
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, annot.ANNOT_CMT
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, annot.ANNOT_BMK
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			mov edi, annot.ANNOT_TYPE
			call annot.count_kind
			mov rdi, rax
			call io.write_dec64
			lea rdi, [s_tab]
			call io.write_cstr
			call annotcmd.auto_notes_path
			test rax, rax
			jz .dt_nl
			mov rdi, rax
			call io.write_cstr
		.dt_nl:
			call io.write_nl
		.ok:
			xor eax, eax
		end
		ret
end
end
