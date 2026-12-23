// std/os/dialog.asm — Layer 2: Cross-OS Native File Open / Save / Folder Dialogs
// Targets: ALL 6 profiles (`sysv_x64`, `aapcs64`, `win64_x64`, `win64_a64`, `darwin_x64`, `darwin_a64`).
// Dependencies:
//   - Linux:   std/os/linux_proc.asm (find_on_path + spawn_io; zenity / kdialog)
//   - macOS:   std/os/darwin_proc.asm (spawn_io; /usr/bin/osascript, no shell)
//   - Windows: comdlg32.dll / shell32.dll / ole32.dll (dll_import) + local UTF-8<->UTF-16LE transcode
// Zero hidden mutable globals; 0 bytes emitted on import; all contracts pin-safe & 6-ABI proven.
//
// Caller emits:
//   - Linux:   osproc.text, dlg.text
//   - macOS:   osproc.text, dlg.text
//   - Windows: dlg.text, dlg.iat, dlg.idt, dlg.rdata

module_version 1, 0, 0

// ---- Status Codes ----
OK              = 0
CANCELLED       = 1
ERR_INVALID     = -1
ERR_UNSUPPORTED = -2
ERR_BUFFER      = -3
ERR_IO          = -4

// ---- Modes & Flags ----
MODE_OPEN_FILE     = 0
MODE_SAVE_FILE     = 1
MODE_SELECT_FOLDER = 2
FLAG_MULTI         = 1 << 0

// ---- Caller-Owned Dialog Descriptor (56 bytes, align 8) ----
struct FileDialogDesc, layout=c
	mode:           u32 // +0   MODE_*
	flags:          u32 // +4   FLAG_*
	title_z:        ptr // +8   nullable NUL-terminated UTF-8 title
	default_path_z: ptr // +16  nullable NUL-terminated UTF-8 default dir/file
	filter_z:       ptr // +24  nullable NUL-terminated UTF-8 filter pattern
	envp:           ptr // +32  Linux/macOS envp pointer (nullable)
	out_buf:        ptr // +40  caller-owned UTF-8 output buffer
	out_cap:        usize // +48 out_buf capacity in bytes (>= 2)
end
assert FileDialogDesc.SIZE             == 56
assert FileDialogDesc.ALIGN            == 8
assert FileDialogDesc.mode             == 0
assert FileDialogDesc.flags            == 4
assert FileDialogDesc.title_z          == 8
assert FileDialogDesc.default_path_z   == 16
assert FileDialogDesc.filter_z         == 24
assert FileDialogDesc.envp             == 32
assert FileDialogDesc.out_buf          == 40
assert FileDialogDesc.out_cap          == 48

// Internal 4-arg core descriptor (keeps all public routines <= 4 GP args on Win64).
struct _DialogOutPair, layout=c
	out_buf: u64 // +0
	out_cap: u64 // +8
end
assert _DialogOutPair.SIZE     == 16
assert _DialogOutPair.out_buf  == 0
assert _DialogOutPair.out_cap  == 8

// Win32 OPENFILENAMEW (x64 / ARM64 LLP64 layout, 152 bytes)
struct OpenFileNameW, layout=c
	struct_size:       u32 // +0
	_pad0:             u32 // +4
	owner:             u64 // +8
	instance:          u64 // +16
	filter:            u64 // +24
	custom_filter:     u64 // +32
	max_custom_filter: u32 // +40
	filter_index:      u32 // +44
	file:              u64 // +48
	max_file:          u32 // +56
	_pad1:             u32 // +60
	file_title:        u64 // +64
	max_file_title:    u32 // +72
	_pad2:             u32 // +76
	initial_dir:       u64 // +80
	title:             u64 // +88
	flags:             u32 // +96
	file_offset:       u16 // +100
	file_ext:          u16 // +102
	def_ext:           u64 // +104
	cust_data:         u64 // +112
	hook:              u64 // +120
	template_name:     u64 // +128
	reserved:          u64 // +136
	reserved_dword:    u32 // +144
	flags_ex:          u32 // +148
end
assert OpenFileNameW.SIZE          == 152
assert OpenFileNameW.ALIGN         == 8
assert OpenFileNameW.struct_size   == 0
assert OpenFileNameW.owner         == 8
assert OpenFileNameW.filter        == 24
assert OpenFileNameW.file          == 48
assert OpenFileNameW.max_file      == 56
assert OpenFileNameW.initial_dir   == 80
assert OpenFileNameW.title         == 88
assert OpenFileNameW.flags         == 96
assert OpenFileNameW.def_ext       == 104
assert OpenFileNameW.flags_ex      == 148

// Win32 BROWSEINFOW (x64 / ARM64 LLP64 layout, 64 bytes)
struct BrowseInfoW, layout=c
	owner:        u64 // +0
	root:         u64 // +8
	display_name: u64 // +16
	title:        u64 // +24
	flags:        u32 // +32
	_pad0:        u32 // +36
	callback:     u64 // +40
		lparam:       u64 // +48
		image:        i32 // +56
		_pad1:        u32 // +60
	end
	assert BrowseInfoW.SIZE      == 64
	assert BrowseInfoW.ALIGN     == 8
	assert BrowseInfoW.title     == 24
	assert BrowseInfoW.flags     == 32
	assert BrowseInfoW.callback  == 40
	assert BrowseInfoW.image     == 56

	if_abi win64
		O_FN_ALLOWMULTISELECT = 0x00000200
		O_FN_OVERWRITEPROMPT  = 0x00000002
		O_FN_NOCHANGEDIR      = 0x00000008
		O_FN_PATHMUSTEXIST    = 0x00000800
		O_FN_FILEMUSTEXIST    = 0x00001000
		O_FN_EXPLORER         = 0x00080000
		B_IF_RETURNONLYFSDIRS = 0x0001
		B_IF_NEWDIALOGSTYLE   = 0x0040
	end

	if_abi win64
	elseif_abi darwin
		import "darwin_proc.asm" as osproc
	elseif_abi none
	else
		import "linux_proc.asm" as osproc
	end

	if_abi none
	else

		// ============================================================================
		// Machine-Checkable Contracts + Hydro FFI Annotations
		// ============================================================================

		// hydro: function parse_dialog_output(raw: *const u8, raw_len: usize, multi: u32, out_buf: *u8, out_cap: usize): i64
		if_abi win64_x64
			contract parse_dialog_output
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 512
				stack_net 0
			end
		else
			contract parse_dialog_output
				inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4
				outputs   abi.ret0
				clobbers  abi.volatile, flags
				stack_max 512
				stack_net 0
			end
		end

		contract _dialog_parse_into
			inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
			outputs   abi.ret0
			clobbers  abi.volatile, flags
			stack_max 256
			stack_net 0
		end

		if_abi win64
			// hydro: function run_file_dialog(desc: *const FileDialogDesc, out_len: *usize): i64
			contract run_file_dialog
				inputs    abi.arg0, abi.arg1
				outputs   abi.ret0
				clobbers  abi.volatile, abi.lr, flags
				stack_max 12288
				stack_net 0
			end

			contract iat_GetOpenFileNameW
				callback
					inputs    abi.arg0
					outputs   abi.ret0
					clobbers  abi.volatile, flags
					stack_max 0
					stack_net 0
				end
				contract iat_GetSaveFileNameW
					callback
						inputs    abi.arg0
						outputs   abi.ret0
						clobbers  abi.volatile, flags
						stack_max 0
						stack_net 0
					end
					contract iat_SHBrowseForFolderW
						callback
							inputs    abi.arg0
							outputs   abi.ret0
							clobbers  abi.volatile, flags
							stack_max 0
							stack_net 0
						end
						contract iat_SHGetPathFromIDListW
							callback
								inputs    abi.arg0, abi.arg1
								outputs   abi.ret0
								clobbers  abi.volatile, flags
								stack_max 0
								stack_net 0
							end
							contract iat_CoTaskMemFree
								callback
									inputs    abi.arg0
									outputs   none
									clobbers  abi.volatile, flags
									stack_max 0
									stack_net 0
								end

								contract _dlg_w_getopen
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_w_getsave
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_w_browse
									inputs    abi.arg0
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_w_getpath
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_w_freeptr
									inputs    abi.arg0
									outputs   none
									clobbers  abi.volatile, abi.lr, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_w_utf8_to_wide
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 128
									stack_net 0
								end
								contract _dlg_w_utf16le_to_utf8
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 128
									stack_net 0
								end
								contract _dlg_w_format_multi
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 2400
									stack_net 0
								end
							elseif_abi darwin
								// hydro: function run_file_dialog(desc: *const FileDialogDesc, out_len: *usize): i64
								contract run_file_dialog
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.syscall_clobbers, flags
									stack_max 8192
									stack_net 0
								end
								contract _dlg_as_put_str
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_as_put_esc
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 64
									stack_net 0
								end
								contract _dlg_as_build
									inputs    abi.arg0, abi.arg1, abi.arg2
									outputs   abi.ret0
									clobbers  abi.volatile, abi.lr, flags
									stack_max 192
									stack_net 0
								end
							else
								// hydro: function run_file_dialog(desc: *const FileDialogDesc, out_len: *usize): i64
								contract run_file_dialog
									inputs    abi.arg0, abi.arg1
									outputs   abi.ret0
									clobbers  abi.volatile, abi.syscall_clobbers, flags
									stack_max 8192
									stack_net 0
								end
								contract _dlg_build_opt
									inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
									outputs   abi.ret0
									clobbers  abi.volatile, flags
									stack_max 48
									stack_net 0
								end
							end

							// ============================================================================
							// Implementation Region
							// ============================================================================

							if_abi win64
								dll_import dlg_comdlg32, "comdlg32.dll"
									GetOpenFileNameW
									GetSaveFileNameW
								end
								dll_import dlg_shell32, "shell32.dll"
									SHBrowseForFolderW
									SHGetPathFromIDListW
								end
								dll_import dlg_ole32, "ole32.dll"
									CoTaskMemFree
								end
							end

							region text, align=16

							// ---- Shared Parsing Core: raw stdout -> NUL-terminated UTF-8 path(s) ----
							// _dialog_parse_into(arg0=raw, arg1=raw_len, arg2=multi, arg3=out_spec: *_DialogOutPair) -> ret0
							_dialog_parse_into:
								do
									let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
									let res @ abi.ret0
									let raw @ abi.s0, raw_len @ abi.s1, n @ abi.s2, out_buf @ abi.s3, out_cap @ abi.s4
									let t0 @ abi.t0, t1 @ abi.t1
									frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(multi: u64, written: u64, do_write: u64, failed: u64), align 16
										raw = a0
										raw_len = a1
										out_cap = 0
										out_buf = 0
										a0 = 0
										mem64[stack + frame.multi] = a2
										mem64[stack + frame.written] = a0
										mem64[stack + frame.failed] = a0
										if raw == 0 then
											res = ERR_INVALID
										elseif a3 == 0 then
											res = ERR_INVALID
										else
											out_buf = mem64[a3 + _DialogOutPair.out_buf]
											out_cap = mem64[a3 + _DialogOutPair.out_cap]
											if out_buf == 0 then
												res = ERR_INVALID
											elseif out_cap <u 2 then
												res = ERR_BUFFER
											else
												n = raw_len
												while n >u 0 do
													a0 = n
													a0 -= 1
													a0 = mem8[raw + a0]
													if a0 == 10 then
														n -= 1
													elseif a0 == 13 then
														n -= 1
													else
														break
													end
												end
												if n == 0 then
													a0 = 0
													mem8[out_buf] = a0
													res = CANCELLED
												else
													t0 = 0
													a0 = n
													while t0 <u a0 do
														t1 = mem8[raw + t0]
														a0 = 1
														mem64[stack + frame.do_write] = a0
														a0 = mem64[stack + frame.multi]
														if a0 ~= 0 then
															if t1 == 13 then
																a0 = t0
																a0 += 1
																if a0 <u n then
																	a0 = mem8[raw + a0]
																	if a0 == 10 then
																		a0 = 0
																		mem64[stack + frame.do_write] = a0
																	end
																end
															elseif t1 == 10 then
																t1 = 0
															end
														end
														a0 = mem64[stack + frame.do_write]
														if a0 ~= 0 then
															a0 = out_cap
															a0 -= 1
															a1 = mem64[stack + frame.written]
															if a1 >=u a0 then
																a0 = 1
																mem64[stack + frame.failed] = a0
																break
															end
															mem8[out_buf + a1] = t1
															a1 += 1
															mem64[stack + frame.written] = a1
														end
														t0 += 1
														a0 = n
													end
													a0 = mem64[stack + frame.failed]
													if a0 ~= 0 then
														a0 = 0
														mem8[out_buf] = a0
														res = ERR_BUFFER
													else
														a1 = mem64[stack + frame.written]
														a0 = 0
														mem8[out_buf + a1] = a0
														res = a1
													end
												end
											end
										end
									end
									ret
								end

							// parse_dialog_output(raw, raw_len, multi, out_buf, out_cap) -> written length or error status
							// Win64 ABI: fifth argument (out_cap) arrives on the stack at [rsp+40].
							if_abi win64_x64
								parse_dialog_output:
									mov r11, [rsp + 40]
									frame save rbx, r12, locals(spec: _DialogOutPair, raw_v: u64, len_v: u64, multi_v: u64), outargs 32, align 16
										mov [rsp + frame.raw_v], rcx
										mov [rsp + frame.len_v], rdx
										mov [rsp + frame.multi_v], r8
										mov [rsp + frame.spec + _DialogOutPair.out_buf], r9
										mov [rsp + frame.spec + _DialogOutPair.out_cap], r11
										mov rcx, [rsp + frame.raw_v]
										mov rdx, [rsp + frame.len_v]
										mov r8, [rsp + frame.multi_v]
										lea r9, [rsp + frame.spec]
										call _dialog_parse_into
									end
									ret
								else
								parse_dialog_output:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
										let res @ abi.ret0
										frame save abi.lr, locals(spec: _DialogOutPair), align 16
											mem64[stack + frame.spec + _DialogOutPair.out_buf] = a3
											mem64[stack + frame.spec + _DialogOutPair.out_cap] = a4
											addr_stack @a3, frame.spec
											invoke _dialog_parse_into
										end
										ret
									end
								align 4
							end

							// ---- Platform Implementations ----

							if_abi win64

								// ---- Win32 IAT call wrappers (dual arch) ----
								if_arch aarch64
									align 4
									_dlg_w_getopen:
										frame save x29, x30, align 16
											call [iat_GetOpenFileNameW] using x8
											cmp w0, 0
											cset x0, ne
										end
										ret
										align 4
									_dlg_w_getsave:
										frame save x29, x30, align 16
											call [iat_GetSaveFileNameW] using x8
											cmp w0, 0
											cset x0, ne
										end
										ret
										align 4
									_dlg_w_browse:
										frame save x29, x30, align 16
											call [iat_SHBrowseForFolderW] using x8
										end
										ret
										align 4
									_dlg_w_getpath:
										frame save x29, x30, align 16
											call [iat_SHGetPathFromIDListW] using x8
											cmp w0, 0
											cset x0, ne
										end
										ret
										align 4
									_dlg_w_freeptr:
										frame save x29, x30, align 16
											call [iat_CoTaskMemFree] using x8
										end
										ret
									elseif_arch x86_64
										align 16
									_dlg_w_getopen:
										frame outargs 32, align 16
											call [iat_GetOpenFileNameW] // advise:contract iat_GetOpenFileNameW
											test eax, eax
											setnz al
											movzx eax, al
										end
										ret
										align 16
									_dlg_w_getsave:
										frame outargs 32, align 16
											call [iat_GetSaveFileNameW] // advise:contract iat_GetSaveFileNameW
											test eax, eax
											setnz al
											movzx eax, al
										end
										ret
										align 16
									_dlg_w_browse:
										frame outargs 32, align 16
											call [iat_SHBrowseForFolderW] // advise:contract iat_SHBrowseForFolderW
										end
										ret
										align 16
									_dlg_w_getpath:
										frame outargs 32, align 16
											call [iat_SHGetPathFromIDListW] // advise:contract iat_SHGetPathFromIDListW
											test eax, eax
											setnz al
											movzx eax, al
										end
										ret
										align 16
									_dlg_w_freeptr:
										frame outargs 32, align 16
											call [iat_CoTaskMemFree] // advise:contract iat_CoTaskMemFree
										end
										ret
								end

								// _dlg_w_utf8_to_wide(arg0=src_cstr, arg1=dst_u16, arg2=cap_bytes) -> ret0=1/0
								_dlg_w_utf8_to_wide:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
										let res @ abi.ret0
										let src @ abi.s0, dst @ abi.s1, cap @ abi.s2, out @ abi.s3, idx @ abi.s4
										let t0 @ abi.t0, t1 @ abi.t1
										frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
											src = a0
											dst = a1
											cap = a2
											res = 0
											if src == 0 then
												goto .finish
											end
											if dst == 0 then
												goto .finish
											end
											if cap <u 4 then
												goto .finish
											end
											out = 0
											idx = 0
											.loop:
											t0 = mem8[src + idx]
											if t0 == 0 then
												goto .ok
											end
											if t0 <u 0x80 then
												a0 = t0
												a3 = 1
											else
												a1 = t0
												a1 &= 0xE0
												if a1 == 0xC0 then
													a1 = idx
													a1 += 1
													t1 = mem8[src + a1]
													a1 = t1
													a1 &= 0xC0
													if a1 ~= 0x80 then
														goto .bad
													end
													a0 = t0
													a0 &= 0x1F
													a0 <<= 6
													t1 &= 0x3F
													a0 |= t1
													a3 = 2
												else
													a1 = t0
													a1 &= 0xF0
													if a1 == 0xE0 then
														a1 = idx
														a1 += 1
														t1 = mem8[src + a1]
														a1 = t1
														a1 &= 0xC0
														if a1 ~= 0x80 then
															goto .bad
														end
														a0 = t0
														a0 &= 0x0F
														a0 <<= 12
														t1 &= 0x3F
														t1 <<= 6
														a0 |= t1
														a1 = idx
														a1 += 2
														t1 = mem8[src + a1]
														a1 = t1
														a1 &= 0xC0
														if a1 ~= 0x80 then
															goto .bad
														end
														t1 &= 0x3F
														a0 |= t1
														a3 = 3
													else
														a1 = t0
														a1 &= 0xF8
														if a1 == 0xF0 then
															a1 = idx
															a1 += 1
															t1 = mem8[src + a1]
															a1 = t1
															a1 &= 0xC0
															if a1 ~= 0x80 then
																goto .bad
															end
															a0 = t0
															a0 &= 0x07
															a0 <<= 18
															t1 &= 0x3F
															t1 <<= 12
															a0 |= t1
															a1 = idx
															a1 += 2
															t1 = mem8[src + a1]
															a1 = t1
															a1 &= 0xC0
															if a1 ~= 0x80 then
																goto .bad
															end
															t1 &= 0x3F
															t1 <<= 6
															a0 |= t1
															a1 = idx
															a1 += 3
															t1 = mem8[src + a1]
															a1 = t1
															a1 &= 0xC0
															if a1 ~= 0x80 then
																goto .bad
															end
															t1 &= 0x3F
															a0 |= t1
															a3 = 4
														else
															goto .bad
														end
													end
												end
											end
											.emit:
											movi @a1, 0x10000
											if a0 <u a1 then
												a1 = out
												a1 += 4
												if a1 >u cap then
													goto .ovf
												end
												mem16[dst + out] = a0
												out += 2
											else
												a1 = out
												a1 += 6
												if a1 >u cap then
													goto .ovf
												end
												t1 = a0
												movi @a1, 0x10000
												t1 -= a1
												a0 = t1
												a0 >>= 10
												movi @a1, 0xD800
												a0 |= a1
												mem16[dst + out] = a0
												out += 2
												a0 = t1
												movi @a1, 0x3FF
												a0 &= a1
												movi @a1, 0xDC00
												a0 |= a1
												mem16[dst + out] = a0
												out += 2
											end
											idx += a3
											goto .loop
											.bad:
											movi @a0, 0xFFFD
											a3 = 1
											goto .emit
											.ok:
											a1 = out
											a1 += 2
											if a1 >u cap then
												goto .ovf
											end
											t0 = 0
											mem16[dst + out] = t0
											res = 1
											goto .finish
											.ovf:
											res = 0
											goto .finish
											.finish:
										end
										ret
									end

								// _dlg_w_utf16le_to_utf8(arg0=src_u16, arg1=src_bytes, arg2=dst, arg3=dst_cap) -> ret0=bytes_written
								_dlg_w_utf16le_to_utf8:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
										let res @ abi.ret0
										let src @ abi.s0, rem @ abi.s1, dst @ abi.s2, cap @ abi.s3, out @ abi.s4
										let t0 @ abi.t0, t1 @ abi.t1
										frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
											src = a0
											rem = a1
											dst = a2
											cap = a3
											out = 0
											res = 0
											if src == 0 then
												goto .finish
											end
											if rem <u 2 then
												goto .finish
											end
											if dst == 0 then
												goto .finish
											end
											if cap == 0 then
												goto .finish
											end
											.loop:
											if rem <u 2 then
												goto .done
											end
											t0 = mem16[src]
											src += 2
											rem -= 2
											movi @a0, 0xD800
											if t0 >=u a0 then
												movi @a1, 0xDC00
												if t0 <u a1 then
													if rem >=u 2 then
														t1 = mem16[src]
														movi @a2, 0xDC00
														if t1 >=u a2 then
															movi @a2, 0xE000
															if t1 <u a2 then
																src += 2
																rem -= 2
																a0 = t0
																movi @a1, 0xD800
																a0 -= a1
																a0 <<= 10
																a1 = t1
																movi @a2, 0xDC00
																a1 -= a2
																a1 &= 0x3FF
																a0 |= a1
																movi @a1, 0x10000
																a0 += a1
																t0 = a0
																goto .enc
															end
														end
													end
													movi @t0, 0xFFFD
												end
											end
											movi @a0, 0xDC00
											if t0 >=u a0 then
												movi @a2, 0xE000
												if t0 <u a2 then
													movi @t0, 0xFFFD
												end
											end
											.enc:
											movi @a0, 0x80
											if t0 <u a0 then
												a0 = out
												a0 += 1
												if a0 >u cap then
													goto .done
												end
												mem8[dst + out] = t0
												out += 1
											else
												movi @a0, 0x800
												if t0 <u a0 then
													a0 = out
													a0 += 2
													if a0 >u cap then
														goto .done
													end
													a1 = t0
													a1 >>= 6
													movi @a2, 0xC0
													a1 |= a2
													mem8[dst + out] = a1
													out += 1
													a1 = t0
													a1 &= 0x3F
													movi @a2, 0x80
													a1 |= a2
													mem8[dst + out] = a1
													out += 1
												else
													movi @a0, 0x10000
													if t0 <u a0 then
														a0 = out
														a0 += 3
														if a0 >u cap then
															goto .done
														end
														a1 = t0
														a1 >>= 12
														movi @a2, 0xE0
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
														a1 = t0
														a1 >>= 6
														a1 &= 0x3F
														movi @a2, 0x80
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
														a1 = t0
														a1 &= 0x3F
														movi @a2, 0x80
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
													else
														a0 = out
														a0 += 4
														if a0 >u cap then
															goto .done
														end
														a1 = t0
														a1 >>= 18
														movi @a2, 0xF0
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
														a1 = t0
														a1 >>= 12
														a1 &= 0x3F
														movi @a2, 0x80
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
														a1 = t0
														a1 >>= 6
														a1 &= 0x3F
														movi @a2, 0x80
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
														a1 = t0
														a1 &= 0x3F
														movi @a2, 0x80
														a1 |= a2
														mem8[dst + out] = a1
														out += 1
													end
												end
											end
											goto .loop
											.done:
											res = out
											goto .finish
											.finish:
										end
										ret
									end

								// _dlg_w_format_multi(arg0=wide_buf, arg1=out_buf, arg2=out_cap) -> written length or error
								// Decodes OPENFILENAMEW multi-select buffer: single full path, or dir\0file1\0file2\0...\0
								_dlg_w_format_multi:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
										let res @ abi.ret0
										let wide @ abi.s0, out_buf @ abi.s1, out_cap @ abi.s2, out_len @ abi.s3, dir_len @ abi.s4
										let t0 @ abi.t0, t1 @ abi.t1
										frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pos: u64, entry_len: u64, tmp_len: u64, err_v: u64, tmp_w: u8[2048]), align 16
											wide = a0
											out_buf = a1
											out_cap = a2
											out_len = 0
											a0 = 0
											mem64[stack + frame.pos] = a0
											mem64[stack + frame.err_v] = a0
											if wide == 0 then
												res = ERR_INVALID
											elseif out_buf == 0 then
												res = ERR_INVALID
											elseif out_cap <u 2 then
												res = ERR_BUFFER
											else
												dir_len = 0
												t0 = mem16[wide]
												while t0 ~= 0 do
													dir_len += 2
													t0 = mem16[wide + dir_len]
												end
												a1 = dir_len
												a1 += 2
												t0 = mem16[wide + a1]
												if t0 == 0 then
													a0 = wide
													a1 = dir_len
													a2 = out_buf
													a3 = out_cap
													a3 -= 1
													invoke _dlg_w_utf16le_to_utf8
													t0 = res
													a0 = 0
													mem8[out_buf + t0] = a0
													res = t0
												else
													a0 = dir_len
													a0 += 2
													mem64[stack + frame.pos] = a0
													repeat
														a0 = mem64[stack + frame.pos]
														t0 = mem16[wide + a0]
														if t0 == 0 then
															break
														end
														t0 = 0
														a3 = wide
														a3 += a0
														a1 = mem16[a3]
														while a1 ~= 0 do
															t0 += 2
															a1 = mem16[a3 + t0]
														end
														mem64[stack + frame.entry_len] = t0
														a2 = dir_len
														a2 += 2
														a2 += t0
														mem64[stack + frame.tmp_len] = a2
														if a2 >u 2048 then
															a0 = ERR_BUFFER
															mem64[stack + frame.err_v] = a0
															break
														end
														addr_stack @a1, frame.tmp_w
														a2 = 0
														while a2 <u dir_len do
															t0 = mem8[wide + a2]
															mem8[a1 + a2] = t0
															a2 += 1
														end
														a2 = dir_len
														t0 = 92
														mem8[a1 + a2] = t0
														a2 += 1
														t0 = 0
														mem8[a1 + a2] = t0
														a2 += 1
														a0 = mem64[stack + frame.pos]
														a3 = wide
														a3 += a0
														a0 = mem64[stack + frame.entry_len]
														while a0 ~= 0 do
															t0 = mem8[a3]
															mem8[a1 + a2] = t0
															a3 += 1
															a2 += 1
															a0 -= 1
														end
														if out_len ~= 0 then
															a0 = out_cap
															a0 -= 1
															if out_len >=u a0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.err_v] = a0
																break
															end
															t0 = 0
															mem8[out_buf + out_len] = t0
															out_len += 1
														end
														a0 = out_cap
														a0 -= 1
														if out_len >=u a0 then
															a0 = ERR_BUFFER
															mem64[stack + frame.err_v] = a0
															break
														end
														a3 = a0
														a3 -= out_len
														addr_stack @a0, frame.tmp_w
														a1 = mem64[stack + frame.tmp_len]
														a2 = out_buf
														a2 += out_len
														invoke _dlg_w_utf16le_to_utf8
														out_len += res
														a0 = mem64[stack + frame.pos]
														a1 = mem64[stack + frame.entry_len]
														a0 += a1
														a0 += 2
														mem64[stack + frame.pos] = a0
														a0 = mem16[wide + a0]
													until a0 == 0
													t1 = mem64[stack + frame.err_v]
													if t1 ~= 0 then
														t0 = 0
														mem8[out_buf] = t0
													else
														if out_len >=u out_cap then
															t1 = ERR_BUFFER
														else
															t0 = 0
															mem8[out_buf + out_len] = t0
															t1 = out_len
														end
													end
													res = t1
												end
											end
										end
										ret
									end

								// run_file_dialog(arg0=desc, arg1=out_len) -> status
								run_file_dialog:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
										let res @ abi.ret0
										let desc @ abi.s0, out_len @ abi.s1
										let t0 @ abi.t0, t1 @ abi.t1
										if a1 ~= 0 then
											a2 = 0
											mem64[a1] = a2
										end
										if a0 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem32[a0 + FileDialogDesc.mode]
										if a2 >u MODE_SELECT_FOLDER then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_buf]
										if a2 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_cap]
										if a2 <u 2 then
											res = ERR_INVALID
											ret
										end
										frame save abi.lr, abi.s0, abi.s1, locals(ofn: OpenFileNameW, bi: BrowseInfoW, wide: u8[2048], title_w: u8[512], dir_w: u8[512], filter_w: u8[512], mode_v: u64, multi_v: u64, pidl_v: u64, wlen_v: u64, ret_v: u64), align 16
											desc = a0
											out_len = a1
											a0 = 0
											mem64[stack + frame.ret_v] = a0
											a0 = mem32[desc + FileDialogDesc.flags]
											a0 &= FLAG_MULTI
											mem64[stack + frame.multi_v] = a0
											a0 = mem32[desc + FileDialogDesc.mode]
											mem64[stack + frame.mode_v] = a0

											repeat
												a0 = mem64[stack + frame.mode_v]
												if a0 == MODE_SELECT_FOLDER then
													// ---- SHBrowseForFolderW ----
													t0 = 0
													while t0 <u BrowseInfoW.SIZE do
														a1 = 0
														addr_stack @a0, frame.bi
														mem8[a0 + t0] = a1
														t0 += 1
													end
													// title_w
													a0 = mem64[desc + FileDialogDesc.title_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr_stack @a1, frame.title_w
															movi @a2, 512
															invoke _dlg_w_utf8_to_wide
															if res == 1 then
																addr_stack @a0, frame.title_w
																mem64[stack + frame.bi + BrowseInfoW.title] = a0
															end
														end
													end
													a0 = B_IF_RETURNONLYFSDIRS | B_IF_NEWDIALOGSTYLE
													mem32[stack + frame.bi + BrowseInfoW.flags] = a0:32
													addr_stack @a0, frame.bi
													invoke _dlg_w_browse
													if res == 0 then
														a0 = CANCELLED
														mem64[stack + frame.ret_v] = a0
														break
													end
													mem64[stack + frame.pidl_v] = res
													a0 = mem64[stack + frame.pidl_v]
													addr_stack @a1, frame.wide
													invoke _dlg_w_getpath
													mem64[stack + frame.wlen_v] = res
													a0 = mem64[stack + frame.pidl_v]
													invoke _dlg_w_freeptr
													a0 = mem64[stack + frame.wlen_v]
													if a0 == 0 then
														a0 = ERR_IO
														mem64[stack + frame.ret_v] = a0
														break
													end
													// convert wide folder path to UTF-8
													a0 = 0
													mem64[stack + frame.wlen_v] = a0
													addr_stack @a2, frame.wide
													t0 = mem16[a2 + a0]
													while t0 ~= 0 do
														a0 += 2
														mem64[stack + frame.wlen_v] = a0
														t0 = mem16[a2 + a0]
													end
													addr_stack @a0, frame.wide
													a1 = mem64[stack + frame.wlen_v]
													a2 = mem64[desc + FileDialogDesc.out_buf]
													a3 = mem64[desc + FileDialogDesc.out_cap]
													if a3 <u 2 then
														a0 = ERR_BUFFER
														mem64[stack + frame.ret_v] = a0
														break
													end
													a3 -= 1
													invoke _dlg_w_utf16le_to_utf8
													t0 = res
													a0 = mem64[desc + FileDialogDesc.out_buf]
													a1 = 0
													mem8[a0 + t0] = a1
													if out_len ~= 0 then
														mem64[out_len] = t0
													end
													a0 = OK
													mem64[stack + frame.ret_v] = a0
												else
													// ---- GetOpenFileNameW / GetSaveFileNameW ----
													t0 = 0
													while t0 <u OpenFileNameW.SIZE do
														a1 = 0
														addr_stack @a0, frame.ofn
														mem8[a0 + t0] = a1
														t0 += 1
													end
													a0 = 0
													mem8[stack + frame.wide + 0] = a0
													mem8[stack + frame.wide + 1] = a0

													// title
													a0 = mem64[desc + FileDialogDesc.title_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr_stack @a1, frame.title_w
															movi @a2, 512
															invoke _dlg_w_utf8_to_wide
															if res == 1 then
																addr_stack @a0, frame.title_w
																mem64[stack + frame.ofn + OpenFileNameW.title] = a0
															end
														end
													end

													// default path: SAVE -> initial filename; OPEN -> initial dir
													a0 = mem64[desc + FileDialogDesc.default_path_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															a0 = mem64[stack + frame.mode_v]
															if a0 == MODE_SAVE_FILE then
																a0 = mem64[desc + FileDialogDesc.default_path_z]
																addr_stack @a1, frame.wide
																movi @a2, 2048
																invoke _dlg_w_utf8_to_wide
															else
																a0 = mem64[desc + FileDialogDesc.default_path_z]
																addr_stack @a1, frame.dir_w
																movi @a2, 512
																invoke _dlg_w_utf8_to_wide
																if res == 1 then
																	addr_stack @a0, frame.dir_w
																	mem64[stack + frame.ofn + OpenFileNameW.initial_dir] = a0
																end
															end
														end
													end

													// filter: "Files\0<pattern with spaces->;>\0\0"
													a0 = mem64[desc + FileDialogDesc.filter_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															// prefix "Files\\0" in UTF-16LE
															a1 = 0x46
															mem8[stack + frame.filter_w + 0] = a1
															a1 = 0
															mem8[stack + frame.filter_w + 1] = a1
															a1 = 0x69
															mem8[stack + frame.filter_w + 2] = a1
															a1 = 0
															mem8[stack + frame.filter_w + 3] = a1
															a1 = 0x6C
															mem8[stack + frame.filter_w + 4] = a1
															a1 = 0
															mem8[stack + frame.filter_w + 5] = a1
															a1 = 0x65
															mem8[stack + frame.filter_w + 6] = a1
															a1 = 0
															mem8[stack + frame.filter_w + 7] = a1
															a1 = 0x73
															mem8[stack + frame.filter_w + 8] = a1
															a1 = 0
															mem8[stack + frame.filter_w + 9] = a1
															mem8[stack + frame.filter_w + 10] = a1
															mem8[stack + frame.filter_w + 11] = a1
															addr_stack @a1, frame.filter_w
															a1 += 12
															movi @a2, 500
															invoke _dlg_w_utf8_to_wide
															if res == 1 then
																t0 = 12
																addr_stack @a2, frame.filter_w
																a3 = mem16[a2 + t0]
																while a3 ~= 0 do
																	a0 = a3
																	if a0 == 32 then
																		a0 = 59
																		mem16[a2 + t0] = a0
																	end
																	t0 += 2
																	a3 = mem16[a2 + t0]
																end
																a2 += t0
																a0 = 0
																mem8[a2] = a0
																mem8[a2 + 1] = a0
																mem8[a2 + 2] = a0
																mem8[a2 + 3] = a0
																a2 -= t0
																mem64[stack + frame.ofn + OpenFileNameW.filter] = a2
															end
														end
													end

													// populate OPENFILENAMEW
													a0 = OpenFileNameW.SIZE
													mem32[stack + frame.ofn + OpenFileNameW.struct_size] = a0:32
													addr_stack @a0, frame.wide
													mem64[stack + frame.ofn + OpenFileNameW.file] = a0
													a0 = 1024
													mem32[stack + frame.ofn + OpenFileNameW.max_file] = a0:32
													a0 = mem64[stack + frame.mode_v]
													if a0 == MODE_SAVE_FILE then
														movi @a1, O_FN_EXPLORER | O_FN_PATHMUSTEXIST | O_FN_OVERWRITEPROMPT | O_FN_NOCHANGEDIR
													else
														movi @a1, O_FN_EXPLORER | O_FN_FILEMUSTEXIST | O_FN_PATHMUSTEXIST | O_FN_NOCHANGEDIR
														a0 = mem64[stack + frame.multi_v]
														if a0 ~= 0 then
															a1 |= O_FN_ALLOWMULTISELECT
														end
													end
													mem32[stack + frame.ofn + OpenFileNameW.flags] = a1:32

													addr_stack @a0, frame.ofn
													a0 = mem64[stack + frame.mode_v]
													if a0 == MODE_SAVE_FILE then
														addr_stack @a0, frame.ofn
														invoke _dlg_w_getsave
													else
														addr_stack @a0, frame.ofn
														invoke _dlg_w_getopen
													end
													if res == 0 then
														a0 = CANCELLED
														mem64[stack + frame.ret_v] = a0
														break
													end

													// Format result
													a0 = mem64[stack + frame.mode_v]
													a1 = mem64[stack + frame.multi_v]
													a2 = 0
													if a0 == MODE_OPEN_FILE then
														if a1 ~= 0 then
															a2 = 1
														end
													end
													if a2 ~= 0 then
														addr_stack @a0, frame.wide
														a1 = mem64[desc + FileDialogDesc.out_buf]
														a2 = mem64[desc + FileDialogDesc.out_cap]
														invoke _dlg_w_format_multi
														if res == CANCELLED then
															mem64[stack + frame.ret_v] = res
															break
														end
														if res <s 0 then
															mem64[stack + frame.ret_v] = res
															break
														end
														if out_len ~= 0 then
															mem64[out_len] = res
														end
														a0 = OK
														mem64[stack + frame.ret_v] = a0
													else
														// single path
														a0 = 0
														mem64[stack + frame.wlen_v] = a0
														addr_stack @a2, frame.wide
														t0 = mem16[a2 + a0]
														while t0 ~= 0 do
															a0 += 2
															mem64[stack + frame.wlen_v] = a0
															t0 = mem16[a2 + a0]
														end
														a1 = mem64[stack + frame.wlen_v]
														if a1 == 0 then
															a0 = CANCELLED
															mem64[stack + frame.ret_v] = a0
															break
														end
														addr_stack @a0, frame.wide
														a2 = mem64[desc + FileDialogDesc.out_buf]
														a3 = mem64[desc + FileDialogDesc.out_cap]
														a3 -= 1
														invoke _dlg_w_utf16le_to_utf8
														t0 = res
														a0 = mem64[desc + FileDialogDesc.out_buf]
														a1 = 0
														mem8[a0 + t0] = a1
														if out_len ~= 0 then
															mem64[out_len] = t0
														end
														a0 = OK
														mem64[stack + frame.ret_v] = a0
													end
												end
											until a0 == OK
											res = mem64[stack + frame.ret_v]
										end
										ret
									end

							elseif_abi darwin

								// _dlg_as_put_str(arg0=dst, arg1=cap, arg2=pos_ptr, arg3=src) -> ret0=1/0
								_dlg_as_put_str:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
										let res @ abi.ret0
										let t0 @ abi.t0
										frame locals(ok_v: u64), align 16
											a5 = 0
											mem64[stack + frame.ok_v] = a5
											if a2 ~= 0 then
												t0 = mem64[a2]
												if a0 ~= 0 then
													if a1 >=u 2 then
														if a3 ~= 0 then
															a4 = 0
															a5 = mem8[a3]
															while a5 ~= 0 do
																a5 = a1
																a5 -= 1
																if t0 >=u a5 then
																	a5 = 1
																	break
																end
																a5 = mem8[a3 + a4]
																mem8[a0 + t0] = a5
																t0 += 1
																a4 += 1
																a5 = mem8[a3 + a4]
															end
															if a5 == 0 then
																mem64[a2] = t0
																a5 = 1
																mem64[stack + frame.ok_v] = a5
															end
														end
													end
												end
											end
											res = mem64[stack + frame.ok_v]
										end
										ret
									end

								// _dlg_as_put_esc(arg0=dst, arg1=cap, arg2=pos_ptr, arg3=src) -> ret0=1/0
								// Copies src into dst escaping AppleScript backslash and double-quote characters.
								_dlg_as_put_esc:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
										let res @ abi.ret0
										let t0 @ abi.t0, t1 @ abi.t1
										frame locals(ok_v: u64), align 16
											a5 = 0
											mem64[stack + frame.ok_v] = a5
											if a2 ~= 0 then
												t0 = mem64[a2]
												if a0 ~= 0 then
													if a1 >=u 4 then
														if a3 ~= 0 then
															a4 = 0
															a5 = mem8[a3]
															while a5 ~= 0 do
																t1 = t0
																t1 += 3
																if t1 >=u a1 then
																	a5 = 1
																	break
																end
																if a5 == 34 then
																	t1 = 92
																	mem8[a0 + t0] = t1
																	t0 += 1
																elseif a5 == 92 then
																	t1 = 92
																	mem8[a0 + t0] = t1
																	t0 += 1
																end
																mem8[a0 + t0] = a5
																t0 += 1
																a4 += 1
																a5 = mem8[a3 + a4]
															end
															if a5 == 0 then
																mem64[a2] = t0
																a5 = 1
																mem64[stack + frame.ok_v] = a5
															end
														end
													end
												end
											end
											res = mem64[stack + frame.ok_v]
										end
										ret
									end

								// _dlg_as_build(arg0=desc, arg1=buf, arg2=cap) -> script length or negative error
								_dlg_as_build:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
										let res @ abi.ret0
										let desc @ abi.s0, buf @ abi.s1, cap @ abi.s2
										frame save abi.lr, abi.s0, abi.s1, abi.s2, locals(pos: u64, ok_v: u64), align 16
											desc = a0
											buf = a1
											cap = a2
											a0 = 0
											mem64[stack + frame.pos] = a0
											a0 = 1
											mem64[stack + frame.ok_v] = a0
											if desc == 0 then
												a0 = ERR_INVALID
												mem64[stack + frame.ok_v] = a0
											end
											if buf == 0 then
												a0 = ERR_INVALID
												mem64[stack + frame.ok_v] = a0
											end
											if cap <u 16 then
												a0 = ERR_BUFFER
												mem64[stack + frame.ok_v] = a0
											end
											a0 = mem64[stack + frame.ok_v]
											if a0 == 1 then
												// prefix "POSIX path of ("
												a0 = buf
												a1 = cap
												addr_stack @a2, frame.pos
												addr.near @a3, _dlg_s_as_prefix
												invoke _dlg_as_put_str
												if res == 0 then
													a0 = ERR_BUFFER
													mem64[stack + frame.ok_v] = a0
												end
												// mode verb
												a0 = mem64[stack + frame.ok_v]
												if a0 == 1 then
													a0 = mem32[desc + FileDialogDesc.mode]
													addr.near @a3, _dlg_s_as_open
													if a0 == MODE_OPEN_FILE then
														addr.near @a3, _dlg_s_as_open
													elseif a0 == MODE_SAVE_FILE then
														addr.near @a3, _dlg_s_as_save
													elseif a0 == MODE_SELECT_FOLDER then
														addr.near @a3, _dlg_s_as_folder
													else
														a0 = ERR_INVALID
														mem64[stack + frame.ok_v] = a0
													end
													a0 = mem64[stack + frame.ok_v]
													if a0 == 1 then
														a0 = buf
														a1 = cap
														addr_stack @a2, frame.pos
														invoke _dlg_as_put_str
														if res == 0 then
															a0 = ERR_BUFFER
															mem64[stack + frame.ok_v] = a0
														end
													end
												end
												// optional prompt
												a0 = mem64[stack + frame.ok_v]
												if a0 == 1 then
													a0 = mem64[desc + FileDialogDesc.title_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															a0 = buf
															a1 = cap
															addr_stack @a2, frame.pos
															addr.near @a3, _dlg_s_as_prompt
															invoke _dlg_as_put_str
															if res == 0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.ok_v] = a0
															end
															a0 = mem64[stack + frame.ok_v]
															if a0 == 1 then
																a0 = buf
																a1 = cap
																addr_stack @a2, frame.pos
																a3 = mem64[desc + FileDialogDesc.title_z]
																invoke _dlg_as_put_esc
																if res == 0 then
																	a0 = ERR_BUFFER
																	mem64[stack + frame.ok_v] = a0
																end
															end
															a0 = mem64[stack + frame.ok_v]
															if a0 == 1 then
																a0 = buf
																a1 = cap
																addr_stack @a2, frame.pos
																addr.near @a3, _dlg_s_as_quote
																invoke _dlg_as_put_str
																if res == 0 then
																	a0 = ERR_BUFFER
																	mem64[stack + frame.ok_v] = a0
																end
															end
														end
													end
												end
												// optional default location
												a0 = mem64[stack + frame.ok_v]
												if a0 == 1 then
													a0 = mem64[desc + FileDialogDesc.default_path_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															a0 = buf
															a1 = cap
															addr_stack @a2, frame.pos
															addr.near @a3, _dlg_s_as_default
															invoke _dlg_as_put_str
															if res == 0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.ok_v] = a0
															end
															a0 = mem64[stack + frame.ok_v]
															if a0 == 1 then
																a0 = buf
																a1 = cap
																addr_stack @a2, frame.pos
																a3 = mem64[desc + FileDialogDesc.default_path_z]
																invoke _dlg_as_put_esc
																if res == 0 then
																	a0 = ERR_BUFFER
																	mem64[stack + frame.ok_v] = a0
																end
															end
															a0 = mem64[stack + frame.ok_v]
															if a0 == 1 then
																a0 = buf
																a1 = cap
																addr_stack @a2, frame.pos
																addr.near @a3, _dlg_s_as_quote
																invoke _dlg_as_put_str
																if res == 0 then
																	a0 = ERR_BUFFER
																	mem64[stack + frame.ok_v] = a0
																end
															end
														end
													end
												end
												// closing ')'
												a0 = mem64[stack + frame.ok_v]
												if a0 == 1 then
													a0 = buf
													a1 = cap
													addr_stack @a2, frame.pos
													addr.near @a3, _dlg_s_as_close
													invoke _dlg_as_put_str
													if res == 0 then
														a0 = ERR_BUFFER
														mem64[stack + frame.ok_v] = a0
													end
												end
											end
											a0 = mem64[stack + frame.ok_v]
											if a0 == 1 then
												res = mem64[stack + frame.pos]
											else
												res := a0
											end
										end
										ret
									end

								// run_file_dialog(arg0=desc, arg1=out_len) -> status
								run_file_dialog:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
										let res @ abi.ret0
										let desc @ abi.s0, out_len @ abi.s1
										if a1 ~= 0 then
											a2 = 0
											mem64[a1] = a2
										end
										if a0 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem32[a0 + FileDialogDesc.mode]
										if a2 >u MODE_SELECT_FOLDER then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_buf]
										if a2 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_cap]
										if a2 <u 2 then
											res = ERR_INVALID
											ret
										end
										frame save abi.lr, abi.s0, abi.s1, locals(script_buf: u8[1536], argv: u64[5], opts: osproc.SpawnIoOpts, raw: u8[4096], empty_env: u64, envp_v: u64, multi_v: u64, ret_v: u64, once_v: u64), align 16
											desc = a0
											out_len = a1
											a0 = 0
											mem64[stack + frame.empty_env] = a0
											a0 = mem32[desc + FileDialogDesc.flags]
											a0 &= FLAG_MULTI
											mem64[stack + frame.multi_v] = a0
											a0 = mem64[desc + FileDialogDesc.envp]
											mem64[stack + frame.envp_v] = a0
											a0 = ERR_IO
											mem64[stack + frame.ret_v] = a0
											a0 = 0
											mem64[stack + frame.once_v] = a0

											repeat
												a0 = desc
												addr_stack @a1, frame.script_buf
												movi @a2, 1536
												invoke _dlg_as_build
												if res <s 0 then
													mem64[stack + frame.ret_v] = res
													break
												end
												addr.near @a0, _dlg_s_osascript
												mem64[stack + frame.argv + 0] = a0
												addr.near @a0, _dlg_s_dash_e
												mem64[stack + frame.argv + 8] = a0
												addr_stack @a0, frame.script_buf
												mem64[stack + frame.argv + 16] = a0
												a0 = 0
												mem64[stack + frame.argv + 24] = a0
												mem64[stack + frame.argv + 32] = a0

												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdin_ptr] = a0
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdin_len] = a0
												addr_stack @a1, frame.raw
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_buf] = a1
												movi @a1, 4096
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_cap] = a1
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stderr_buf] = a0
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stderr_cap] = a0
												mem32[stack + frame.opts + osproc.SpawnIoOpts.flags] = a0:32

												addr.near @a0, _dlg_s_osascript
												addr_stack @a1, frame.argv
												a2 = mem64[stack + frame.envp_v]
												if a2 == 0 then
													addr_stack @a2, frame.empty_env
												end
												addr_stack @a3, frame.opts
												invoke osproc.spawn_io
												if res <s 0 then
													a0 = ERR_IO
													mem64[stack + frame.ret_v] = a0
													break
												end
												a0 = mem32[stack + frame.opts + osproc.SpawnIoOpts.exit_code]
												if a0 == 1 then
													a0 = CANCELLED
													mem64[stack + frame.ret_v] = a0
													break
												end
												if a0 ~= 0 then
													a0 = ERR_IO
													mem64[stack + frame.ret_v] = a0
													break
												end
												addr_stack @a0, frame.raw
												a1 = mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_len]
												a2 = mem64[stack + frame.multi_v]
												a3 = mem64[desc + FileDialogDesc.out_buf]
												a4 = mem64[desc + FileDialogDesc.out_cap]
												invoke parse_dialog_output
												if res == CANCELLED then
													mem64[stack + frame.ret_v] = res
													break
												end
												if res <s 0 then
													mem64[stack + frame.ret_v] = res
													break
												end
												if out_len ~= 0 then
													mem64[out_len] = res
												end
												a0 = OK
												mem64[stack + frame.ret_v] = a0
												a0 = 1
												mem64[stack + frame.once_v] = a0
											until a0 == 1
											res = mem64[stack + frame.ret_v]
										end
										ret
									end

							else

								// _dlg_build_opt(arg0=dst, arg1=cap, arg2=prefix, arg3=value) -> ret0=1/0
								_dlg_build_opt:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
										let res @ abi.ret0
										let t0 @ abi.t0, t1 @ abi.t1
										frame locals(ok_v: u64), align 16
											a4 = 0
											mem64[stack + frame.ok_v] = a4
											if a0 ~= 0 then
												if a1 >=u 4 then
													if a2 ~= 0 then
														if a3 ~= 0 then
															t0 = 0
															t1 = mem8[a2]
															while t1 ~= 0 do
																t0 += 1
																t1 = mem8[a2 + t0]
															end
															a4 = 0
															a5 = mem8[a3]
															while a5 ~= 0 do
																a4 += 1
																a5 = mem8[a3 + a4]
															end
															a5 = t0
															a5 += a4
															a5 += 1
															if a5 <=u a1 then
																a5 = 0
																while a5 <u t0 do
																	t1 = mem8[a2 + a5]
																	mem8[a0 + a5] = t1
																	a5 += 1
																end
																a2 = a0
																a2 += t0
																a5 = 0
																while a5 <u a4 do
																	t1 = mem8[a3 + a5]
																	mem8[a2 + a5] = t1
																	a5 += 1
																end
																t1 = 0
																mem8[a2 + a4] = t1
																a4 = 1
																mem64[stack + frame.ok_v] = a4
															end
														end
													end
												end
											end
											res = mem64[stack + frame.ok_v]
										end
										ret
									end

								// run_file_dialog(arg0=desc, arg1=out_len) -> status
								run_file_dialog:
									do
										let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
										let res @ abi.ret0
										let desc @ abi.s0, out_len @ abi.s1
										let t0 @ abi.t0, t1 @ abi.t1
										if a1 ~= 0 then
											a2 = 0
											mem64[a1] = a2
										end
										if a0 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem32[a0 + FileDialogDesc.mode]
										if a2 >u MODE_SELECT_FOLDER then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_buf]
										if a2 == 0 then
											res = ERR_INVALID
											ret
										end
										a2 = mem64[a0 + FileDialogDesc.out_cap]
										if a2 <u 2 then
											res = ERR_INVALID
											ret
										end
										frame save abi.lr, abi.s0, abi.s1, locals(tool_buf: u8[512], title_arg: u8[256], path_arg: u8[512], filter_arg: u8[256], argv: u64[13], opts: osproc.SpawnIoOpts, raw: u8[4096], empty_env: u64, argc: u64, tool_kind: u64, multi_v: u64, envp_v: u64, ret_v: u64, once_v: u64), align 16
											desc = a0
											out_len = a1
											a0 = 0
											mem64[stack + frame.empty_env] = a0
											a0 = ERR_UNSUPPORTED
											mem64[stack + frame.ret_v] = a0
											a0 = 0
											mem64[stack + frame.once_v] = a0
											a0 = mem32[desc + FileDialogDesc.flags]
											a0 &= FLAG_MULTI
											mem64[stack + frame.multi_v] = a0
											a0 = mem64[desc + FileDialogDesc.envp]
											mem64[stack + frame.envp_v] = a0

											repeat
												addr.near @a0, _dlg_s_zenity
												a1 = mem64[stack + frame.envp_v]
												addr_stack @a2, frame.tool_buf
												movi @a3, 512
												invoke osproc.find_on_path
												if res ~= 0 then
													a0 = 0
													mem64[stack + frame.tool_kind] = a0
												else
													addr.near @a0, _dlg_s_kdialog
													a1 = mem64[stack + frame.envp_v]
													addr_stack @a2, frame.tool_buf
													movi @a3, 512
													invoke osproc.find_on_path
													if res == 0 then
														a0 = ERR_UNSUPPORTED
														mem64[stack + frame.ret_v] = a0
														break
													end
													a0 = 1
													mem64[stack + frame.tool_kind] = a0
												end

												addr_stack @a0, frame.tool_buf
												mem64[stack + frame.argv] = a0
												a0 = 1
												mem64[stack + frame.argc] = a0

												a0 = mem64[stack + frame.tool_kind]
												if a0 == 0 then
													// ---- zenity ----
													addr.near @a0, _dlg_s_zen_selection
													t0 = mem64[stack + frame.argc]
													addr_stack @a1, frame.argv
													mem64[a1 + t0 * 8] = a0
													t0 += 1
													mem64[stack + frame.argc] = t0

													a0 = mem32[desc + FileDialogDesc.mode]
													if a0 == MODE_SAVE_FILE then
														addr.near @a0, _dlg_s_zen_save
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a0
														t0 += 1
														mem64[stack + frame.argc] = t0
													elseif a0 == MODE_SELECT_FOLDER then
														addr.near @a0, _dlg_s_zen_dir
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a0
														t0 += 1
														mem64[stack + frame.argc] = t0
													end

													a0 = mem64[stack + frame.multi_v]
													if a0 ~= 0 then
														addr.near @a0, _dlg_s_zen_multi
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a0
														t0 += 1
														mem64[stack + frame.argc] = t0
														addr.near @a0, _dlg_s_zen_sep
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a0
														t0 += 1
														mem64[stack + frame.argc] = t0
													end

													a0 = mem64[desc + FileDialogDesc.title_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr_stack @a0, frame.title_arg
															movi @a1, 256
															addr.near @a2, _dlg_s_pref_title
															a3 = mem64[desc + FileDialogDesc.title_z]
															invoke _dlg_build_opt
															if res == 0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.ret_v] = a0
																break
															end
															addr_stack @a0, frame.title_arg
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a0
															t0 += 1
															mem64[stack + frame.argc] = t0
														end
													end

													a0 = mem64[desc + FileDialogDesc.default_path_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr_stack @a0, frame.path_arg
															movi @a1, 512
															addr.near @a2, _dlg_s_pref_filename
															a3 = mem64[desc + FileDialogDesc.default_path_z]
															invoke _dlg_build_opt
															if res == 0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.ret_v] = a0
																break
															end
															addr_stack @a0, frame.path_arg
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a0
															t0 += 1
															mem64[stack + frame.argc] = t0
														end
													end

													a0 = mem64[desc + FileDialogDesc.filter_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr_stack @a0, frame.filter_arg
															movi @a1, 256
															addr.near @a2, _dlg_s_pref_filter
															a3 = mem64[desc + FileDialogDesc.filter_z]
															invoke _dlg_build_opt
															if res == 0 then
																a0 = ERR_BUFFER
																mem64[stack + frame.ret_v] = a0
																break
															end
															addr_stack @a0, frame.filter_arg
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a0
															t0 += 1
															mem64[stack + frame.argc] = t0
														end
													end
												else
													// ---- kdialog ----
													a0 = mem32[desc + FileDialogDesc.mode]
													if a0 == MODE_OPEN_FILE then
														addr.near @a5, _dlg_s_kdialog_open
													elseif a0 == MODE_SAVE_FILE then
														addr.near @a5, _dlg_s_kdialog_save
													else
														addr.near @a5, _dlg_s_kdialog_dir
													end
													t0 = mem64[stack + frame.argc]
													addr_stack @a1, frame.argv
													mem64[a1 + t0 * 8] = a5
													t0 += 1
													mem64[stack + frame.argc] = t0

													a0 = mem64[desc + FileDialogDesc.title_z]
													if a0 ~= 0 then
														a1 = mem8[a0]
														if a1 ~= 0 then
															addr.near @a5, _dlg_s_kdialog_title
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a5
															t0 += 1
															mem64[stack + frame.argc] = t0
															a5 = mem64[desc + FileDialogDesc.title_z]
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a5
															t0 += 1
															mem64[stack + frame.argc] = t0
														end
													end

													a5 = mem64[desc + FileDialogDesc.default_path_z]
													if a5 ~= 0 then
														a0 = mem8[a5]
														if a0 == 0 then
															a5 = 0
														end
													end
													if a5 == 0 then
														addr.near @a5, _dlg_s_dot
													end
													t0 = mem64[stack + frame.argc]
													addr_stack @a1, frame.argv
													mem64[a1 + t0 * 8] = a5
													t0 += 1
													mem64[stack + frame.argc] = t0

													a5 = mem64[desc + FileDialogDesc.filter_z]
													if a5 ~= 0 then
														a0 = mem8[a5]
														if a0 ~= 0 then
															t0 = mem64[stack + frame.argc]
															addr_stack @a1, frame.argv
															mem64[a1 + t0 * 8] = a5
															t0 += 1
															mem64[stack + frame.argc] = t0
														end
													end

													a0 = mem64[stack + frame.multi_v]
													if a0 ~= 0 then
														addr.near @a5, _dlg_s_kdialog_multi
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a5
														t0 += 1
														mem64[stack + frame.argc] = t0
														addr.near @a5, _dlg_s_kdialog_sepout
														t0 = mem64[stack + frame.argc]
														addr_stack @a1, frame.argv
														mem64[a1 + t0 * 8] = a5
														t0 += 1
														mem64[stack + frame.argc] = t0
													end
												end

												// NUL-terminate argv and init spawn options
												t0 = mem64[stack + frame.argc]
												a0 = 0
												addr_stack @a1, frame.argv
												mem64[a1 + t0 * 8] = a0
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdin_ptr] = a0
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdin_len] = a0
												addr_stack @a1, frame.raw
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_buf] = a1
												movi @a1, 4096
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_cap] = a1
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stderr_buf] = a0
												mem64[stack + frame.opts + osproc.SpawnIoOpts.stderr_cap] = a0
												mem32[stack + frame.opts + osproc.SpawnIoOpts.flags] = a0:32

												addr_stack @a0, frame.tool_buf
												addr_stack @a1, frame.argv
												a2 = mem64[stack + frame.envp_v]
												if a2 == 0 then
													addr_stack @a2, frame.empty_env
												end
												addr_stack @a3, frame.opts
												invoke osproc.spawn_io
												if res <s 0 then
													a0 = ERR_IO
													mem64[stack + frame.ret_v] = a0
													break
												end
												a0 = mem32[stack + frame.opts + osproc.SpawnIoOpts.exit_code]
												if a0 == 1 then
													a0 = CANCELLED
													mem64[stack + frame.ret_v] = a0
													break
												end
												if a0 ~= 0 then
													a0 = ERR_IO
													mem64[stack + frame.ret_v] = a0
													break
												end
												addr_stack @a0, frame.raw
												a1 = mem64[stack + frame.opts + osproc.SpawnIoOpts.stdout_len]
												a2 = mem64[stack + frame.multi_v]
												a3 = mem64[desc + FileDialogDesc.out_buf]
												a4 = mem64[desc + FileDialogDesc.out_cap]
												invoke parse_dialog_output
												if res == CANCELLED then
													mem64[stack + frame.ret_v] = res
													break
												end
												if res <s 0 then
													mem64[stack + frame.ret_v] = res
													break
												end
												if out_len ~= 0 then
													mem64[out_len] = res
												end
												a0 = OK
												mem64[stack + frame.ret_v] = a0
												a0 = 1
												mem64[stack + frame.once_v] = a0
											until a0 == 1
											res = mem64[stack + frame.ret_v]
										end
										ret
									end

							end

							// ---- Immutable String Literals ----
							_dlg_s_zenity:            byte "zenity", 0
							_dlg_s_kdialog:           byte "kdialog", 0
							_dlg_s_dot:               byte ".", 0
							_dlg_s_zen_selection:     byte "--file-selection", 0
							_dlg_s_zen_save:          byte "--save", 0
							_dlg_s_zen_dir:           byte "--directory", 0
							_dlg_s_zen_multi:         byte "--multiple", 0
							_dlg_s_zen_sep:           byte "--separator=", 10, 0
							_dlg_s_pref_title:        byte "--title=", 0
							_dlg_s_pref_filename:     byte "--filename=", 0
							_dlg_s_pref_filter:       byte "--file-filter=", 0
							_dlg_s_kdialog_open:      byte "--getopenfilename", 0
							_dlg_s_kdialog_save:      byte "--getsavefilename", 0
							_dlg_s_kdialog_dir:       byte "--getexistingdirectory", 0
							_dlg_s_kdialog_title:     byte "--title", 0
							_dlg_s_kdialog_multi:     byte "--multiple", 0
							_dlg_s_kdialog_sepout:    byte "--separate-output", 0
							_dlg_s_osascript:         byte "/usr/bin/osascript", 0
							_dlg_s_dash_e:            byte "-e", 0
							_dlg_s_as_prefix:         byte "POSIX path of (", 0
							_dlg_s_as_open:           byte "choose file", 0
							_dlg_s_as_save:           byte "choose file name", 0
							_dlg_s_as_folder:         byte "choose folder", 0
							_dlg_s_as_prompt:         byte " with prompt \"", 0
							_dlg_s_as_default:        byte " default location POSIX file \"", 0
							_dlg_s_as_quote:          byte "\"", 0
							_dlg_s_as_close:          byte ")", 0

							align 16
							end // end region text

							if_abi win64
								region iat, align=8
									emit dlg_comdlg32_iat
									emit dlg_shell32_iat
									emit dlg_ole32_iat
								end
								region idt, align=4
									emit dlg_comdlg32_idt
									emit dlg_shell32_idt
									emit dlg_ole32_idt
								end
								region rdata, align=8
									emit dlg_comdlg32_rdata
									emit dlg_shell32_rdata
									emit dlg_ole32_rdata
								end
							end

						end // end if_abi none ... else
