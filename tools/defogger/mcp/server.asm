// tools/defogger/mcp/server.asm — Pure-Assembly MCP (Model Context Protocol) Stdio Server for Defogger
// Zero external tools, zero libc, zero artificial buffer caps (mremap-backed DynBuf + memfd_create stdout capture).
// Implements JSON-RPC 2.0 over newline-delimited stdio per MCP spec (initialize, ping, tools/list, tools/call).
// Enforces stdout isolation (F_DUPFD_CLOEXEC + dup3(memfd, 1)) and safety guardrails (blocks tui & live GPU hazards).
// Regions: rodata, text, bss

import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/mem.hydro" as mem
import "std/alloc/growth.hydro" as growth
import "std/str.hydro" as str
import "std/fmt.hydro" as fmt
import "std/parse.hydro" as prs
import "std/json.hydro" as json
import "defogger/api/types.asm" as kapi
import "defogger/core/cli_parse.asm" as clip
import "defogger/target/common/dispatch.asm" as disp
import "defogger/commands/state.asm" as st
import "defogger/target/kfd/signal.asm" as kfdsig


MCP_MFD_CLOEXEC = 1
MCP_RD_CHUNK    = 8192
MCP_INIT_CAP    = 65536

// Unbounded dynamic buffer backed by anonymous mmap + mremap (24 bytes)
struct DynBuf
	ptr: u64
	len: u64
	cap: u64
end
assert DynBuf.SIZE == 24

// Persistent MCP server context (192 bytes)
struct McpCtx
	out_fd:         i32         // +0   FD_CLOEXEC dup of real MCP stdout
	cap_fd:         i32         // +4   memfd_create fd redirected onto fd 1
	allow_live_gpu: u32         // +8   1 if --allow-live-gpu passed on CLI
	_pad0:          u32         // +12
	exec_cb:        u64         // +16  advise:callback exec_line_cb
	rd_pos:         u64         // +24  buffered stdin read cursor
	rd_end:         u64         // +32  buffered stdin read end
	req:            DynBuf      // +40  current request JSON line
	toks:           DynBuf      // +64  JsonToken[] buffer (24 B/tok)
	cmd:            DynBuf      // +88  unescaped command/arg string
	cap:            DynBuf      // +112 captured stdout from memfd
	out:            DynBuf      // +136 outbound JSON-RPC response buffer
	doc:            json.JsonDoc // +160 parsed JSON document handle
end
assert McpCtx.SIZE == 192

if_arch x86_64
	contract exec_line_cb
		callback
			inputs    rdi, rsi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_max 6560
			stack_net 0
		end
		contract _db_ensure
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_free
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_push
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_push_cstr
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_push_u64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_push_i64
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _db_push_json_str
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _read_line
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _cap_reset
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _cap_read
			inputs    rdi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _span_eq_cstr
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, r8, r10, r11, flags
			stack_max 0
			stack_net 0
		end
		contract _check_cmd_policy
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _flush_out
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _emit_id_prefix
			inputs    rdi, rsi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _send_error
			inputs    rdi, rsi, rdx, rcx
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _send_tool_text
			inputs    rdi, rsi, rdx, rcx, r8
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _unescape_to_cmd
			inputs    rdi, rsi
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _exec_one_checked
			inputs    rdi, rsi, rdx
			outputs   rax
			clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
			stack_net 0
		end
		contract _handle_tools_call
			inputs    rdi, rsi, rdx
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_net 0
		end
		contract _handle_request
			inputs    rdi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_net 0
		end
		contract run
			inputs    rdi, rsi
			outputs   none
			clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, xmm0..xmm15, flags
			stack_net 0
		end
	end

	region bss, nobits, align=16
	g_mcp:      reserve McpCtx, align=16
	g_mcp_rd:   reserve u8[MCP_RD_CHUNK], align=16
	end

	region rodata, align=8
	s_mfd_name:    byte "defogger_mcp", 0
	s_hex:         byte "0123456789abcdef", 0
	s_k_id:        byte "id", 0
	s_k_method:    byte "method", 0
	s_k_params:    byte "params", 0
	s_k_pver:      byte "protocolVersion", 0
	s_k_name:      byte "name", 0
	s_k_args:      byte "arguments", 0
	s_k_command:   byte "command", 0
	s_k_commands:  byte "commands", 0
	s_k_expr:      byte "expr", 0
	s_k_assert:    byte "assert", 0

	s_m_init:      byte "initialize", 0
	s_m_ping:      byte "ping", 0
	s_m_tlist:     byte "tools/list", 0
	s_m_tcall:     byte "tools/call", 0

	s_t_cmd:       byte "defogger_cmd", 0
	s_t_batch:     byte "defogger_batch", 0
	s_t_eval:      byte "defogger_eval", 0
	s_t_state:     byte "defogger_state", 0

	s_def_pver:    byte "2024-11-05", 0
	s_rpc_pre:     byte "{\"jsonrpc\":\"2.0\",\"id\":", 0
	s_rpc_null:    byte "null", 0
	s_rpc_res:     byte ",\"result\":", 0
	s_rpc_err1:    byte ",\"error\":{\"code\":", 0
	s_rpc_err2:    byte ",\"message\":", 0
	s_rpc_err3:    byte "}}\n", 0
	s_rpc_end:     byte "}\n", 0

	s_init_1:      byte "{\"protocolVersion\":", 0
	s_init_2:      byte ",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"defogger\",\"version\":\"2.0.0\"}}", 0
	s_empty_obj:   byte "{}", 0

	s_tools_list:
		byte "{\"tools\":["
		byte "{\"name\":\"defogger_cmd\",\"description\":\"Run one Defogger command in the persistent debug session and return captured output.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"command\":{\"type\":\"string\"}},\"required\":[\"command\"]}},"
		byte "{\"name\":\"defogger_batch\",\"description\":\"Run newline-separated Defogger commands sequentially in one call and return combined output.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"commands\":{\"type\":\"string\"}},\"required\":[\"commands\"]}},"
		byte "{\"name\":\"defogger_eval\",\"description\":\"Evaluate a Kscript expression or assertion against the active target.\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"expr\":{\"type\":\"string\"},\"assert\":{\"type\":\"boolean\"}},\"required\":[\"expr\"]}},"
		byte "{\"name\":\"defogger_state\",\"description\":\"Return JSON snapshot of active Defogger session state (target, caps, sidecar, KTR, exit code).\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}}}"
		byte "]}"
		byte 0

	s_tc_1:        byte "{\"content\":[{\"type\":\"text\",\"text\":", 0
	s_tc_ok:       byte "}],\"isError\":false}", 0
	s_tc_err:      byte "}],\"isError\":true}", 0

	s_e_parse:     byte "Parse error", 0
	s_e_invreq:    byte "Invalid Request", 0
	s_e_nometh:    byte "Method not found", 0
	s_e_invpar:    byte "Invalid params", 0
	s_e_notool:    byte "Unknown tool", 0

	s_c_tui:       byte "tui", 0
	s_c_quit:      byte "quit", 0
	s_c_q:         byte "q", 0
	s_c_gbreak:    byte "gbreak", 0
	s_c_gpu:       byte "gpu", 0
	s_c_attach:    byte "attach", 0
	s_c_capture:   byte "capture", 0
	s_c_suspend:   byte "suspend", 0
	s_c_resume:    byte "resume", 0
	s_c_mode:      byte "mode", 0
	s_c_perf:      byte "perf", 0
	s_c_replay:    byte "replay", 0
	s_c_goto:      byte "goto", 0
	s_c_diffrep:   byte "diff-replay", 0
	s_c_gpuperf:   byte "gpuperf", 0
	s_c_source:    byte "source", 0
	s_p_eval:      byte "eval ", 0
	s_p_assert:    byte "assert ", 0

	s_blk_tui:     byte "error: 'tui' is interactive-only and disabled in --mcp mode\n", 0
	s_blk_quit:    byte "note: 'quit' ignored in --mcp mode; close stdin to end session\n", 0
	s_blk_gpu:     byte "error: live GPU command blocked in --mcp mode (pass --allow-live-gpu to opt in)\n", 0
	s_blk_src:     byte "error: 'source' is disabled in --mcp mode (use defogger_batch instead)\n", 0

	s_st_1:        byte "{\"pid\":", 0
	s_st_2:        byte ",\"tgid\":", 0
	s_st_3:        byte ",\"target_state\":", 0
	s_st_4:        byte ",\"stop_reason\":", 0
	s_st_5:        byte ",\"stop_sig\":", 0
	s_st_6:        byte ",\"last_rip\":", 0
	s_st_7:        byte ",\"threads\":", 0
	s_st_8:        byte ",\"caps\":", 0
	s_st_9:        byte ",\"sidecar_loaded\":", 0
	s_st_10:       byte ",\"sidecar_verified\":", 0
	s_st_11:       byte ",\"ktr_open\":", 0
	s_st_12:       byte ",\"live_rec_active\":", 0
	s_st_13:       byte ",\"exit_code\":", 0
	s_st_14:       byte ",\"allow_live_gpu\":", 0
	s_true:        byte "true", 0
	s_false:       byte "false", 0
	end

	region text
	if_arch x86_64
		emit growth.text

		// _db_ensure(db=rdi, needed=rsi) -> rax=1 ok / 0 oom
		_db_ensure:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
				let r0 @ abi.ret0, t0 @ abi.t0
				let db @ abi.s0, need @ abi.s1, ncap @ abi.s2
				frame save abi.s0, abi.s1, abi.s2, align 16
					db = a0
					need = a1
					t0 = mem64[db + DynBuf.cap]
					if need <=u t0 then
						r0 = 1
						goto .done
					end
					a0 = t0
					if a0 == 0 then
						movi @a0, MCP_INIT_CAP
					end
					a1 = need
					a2 = 1
					invoke growth.next_capacity
					ncap = r0
					ncap += 4095
					ncap &= ~4095
					if ncap == 0 then
						r0 = 0
						goto .done
					end
					a0 = mem64[db + DynBuf.ptr]
					if a0 == 0 then
						a0 = ncap
						a1 = sys.PROT_READ | sys.PROT_WRITE
						invoke linux.mmap_anon
						if r0 <s 0 then
							r0 = 0
							goto .done
						end
					else
						a1 = mem64[db + DynBuf.cap]
						a2 = ncap
						a3 = sys.MREMAP_MAYMOVE
						invoke linux.mremap
						if r0 <s 0 then
							r0 = 0
							goto .done
						end
					end
					mem64[db + DynBuf.ptr] = r0
					mem64[db + DynBuf.cap] = ncap
					r0 = 1
					.done:
				end
				ret
			end

		// _db_free(db=rdi)
		_db_free:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, t0 @ abi.t0
				let db @ abi.s0
				frame save abi.s0, align 16
					db = a0
					a0 = mem64[db + DynBuf.ptr]
					a1 = mem64[db + DynBuf.cap]
					if a0 ~= 0 then
						if a1 ~= 0 then
							invoke linux.munmap
						end
					end
					t0 = 0
					mem64[db + DynBuf.ptr] = t0
					mem64[db + DynBuf.len] = t0
					mem64[db + DynBuf.cap] = t0
				end
				ret
			end

		// _db_push(db=rdi, src=rsi, n=rdx) -> rax=1 ok / 0 oom
		_db_push:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
				let db @ abi.s0, src @ abi.s1, n @ abi.s2, old_l @ abi.s3
				frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
					if a2 == 0 then
						r0 = 1
						goto .done
					end
					db = a0
					src = a1
					n = a2
					old_l = mem64[db + DynBuf.len]
					a1 = old_l
					a1 += n
					if a1 <u old_l then
						r0 = 0
						goto .done
					end
					a0 = db
					invoke _db_ensure
					if r0 == 0 then
						goto .done
					end
					a0 = mem64[db + DynBuf.ptr]
					a0 += old_l
					a1 = src
					a2 = n
					invoke mem.copy
					t0 = old_l
					t0 += n
					mem64[db + DynBuf.len] = t0
					r0 = 1
					.done:
				end
				ret
			end

		// _db_push_cstr(db=rdi, cstr=rsi) -> rax=1 ok / 0 oom
		_db_push_cstr:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
				let db @ abi.s0, s @ abi.s1
				frame save abi.s0, abi.s1, align 16
					db = a0
					s = a1
					a0 = s
					invoke str.len
					a2 := r0
					a0 = db
					a1 = s
					invoke _db_push
				end
				ret
			end

		// _db_push_u64(db=rdi, val=rsi) -> rax=1 ok / 0 oom
		_db_push_u64:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
				let db @ abi.s0
				frame save abi.s0, locals(buf: u8[32]), align 16
					db = a0
					a2 = a1
					addr_stack @a0, frame.buf
					a1 = 32
					invoke fmt.u64_dec
					a2 := r0
					a0 = db
					addr_stack @a1, frame.buf
					invoke _db_push
				end
				ret
			end

		// _db_push_i64(db=rdi, val=rsi) -> rax=1 ok / 0 oom
		_db_push_i64:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
				let db @ abi.s0
				frame save abi.s0, locals(buf: u8[32]), align 16
					db = a0
					a2 = a1
					addr_stack @a0, frame.buf
					a1 = 32
					invoke fmt.i64_dec
					a2 := r0
					a0 = db
					addr_stack @a1, frame.buf
					invoke _db_push
				end
				ret
			end

		// _db_push_json_str(db=rdi, src=rsi, n=rdx) -> rax=1 ok / 0 oom
		// Writes RFC 8259 quoted & escaped JSON string into unbounded DynBuf
		_db_push_json_str:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let db @ abi.s0, src @ abi.s1, n @ abi.s2, dst @ abi.s3, i @ abi.s4
				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_l: u64, htbl: u64), align 16
					db = a0
					src = a1
					n = a2
					t0 = mem64[db + DynBuf.len]
					mem64[stack + frame.old_l] = t0
					// Worst-case expansion is 6*n + 2 bytes (\u00XX per byte + quotes)
					a0 = n
					a1 = 6
					a2 = t0
					a2 += 2
					if a2 <u t0 then
						r0 = 0
						goto .done
					end
					invoke growth.required_bytes
					if r0 == 0 then
						goto .done
					end
					a1 = r0
					a0 = db
					invoke _db_ensure
					if r0 == 0 then
						goto .done
					end
					addr.near @t0, s_hex
					mem64[stack + frame.htbl] = t0
					dst = mem64[db + DynBuf.ptr]
					t0 = mem64[stack + frame.old_l]
					dst += t0
					t0 = '"'
					mem8[dst] = t0:32
					dst += 1
					i = 0
					while i <u n do
						t0:32 = mem8[src + i]
						if t0:32 == '"' then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = '"'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == '\\' then
							t1 = '\\'
							mem8[dst] = t1:32
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == 10 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 'n'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == 13 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 'r'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == 9 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 't'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == 8 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 'b'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 == 12 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 'f'
							mem8[dst + 1] = t1:32
							dst += 2
						elseif t0:32 <u 32 then
							t1 = '\\'
							mem8[dst] = t1:32
							t1 = 'u'
							mem8[dst + 1] = t1:32
							t1 = '0'
							mem8[dst + 2] = t1:32
							mem8[dst + 3] = t1:32
							a0 = mem64[stack + frame.htbl]
							t1 = t0
							t1 >>= 4
							t1 &= 15
							t1:32 = mem8[a0 + t1]
							mem8[dst + 4] = t1:32
							t1 = t0
							t1 &= 15
							t1:32 = mem8[a0 + t1]
							mem8[dst + 5] = t1:32
							dst += 6
						else
							mem8[dst] = t0:32
							dst += 1
						end
						i += 1
					end
					t0 = '"'
					mem8[dst] = t0:32
					dst += 1
					t0 = mem64[db + DynBuf.ptr]
					dst -= t0
					mem64[db + DynBuf.len] = dst
					r0 = 1
					.done:
				end
				ret
			end

		// _read_line(ctx=rdi) -> rax=1 got line (in ctx.req), 0 EOF
		_read_line:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let ctx @ abi.s0, pos @ abi.s1, endp @ abi.s2, scan @ abi.s3, rdb @ abi.s4
				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ctx = a0
					t0 = 0
					mem64[ctx + McpCtx.req + DynBuf.len] = t0
					addr.near @rdb, g_mcp_rd
					while ctx == ctx do
						pos = mem64[ctx + McpCtx.rd_pos]
						endp = mem64[ctx + McpCtx.rd_end]
						if pos >=u endp then
							a0 = sys.STDIN
							a1 = rdb
							movi @a2, MCP_RD_CHUNK
							invoke linux.read
							if r0 <s 0 then
								t0 = -sys.EINTR
								if r0 == t0 then
									continue
								end
								goto .eof
							end
							if r0 == 0 then
								goto .eof
							end
							pos = 0
							endp := r0
							mem64[ctx + McpCtx.rd_pos] = pos
							mem64[ctx + McpCtx.rd_end] = endp
						end
						// Scan for '\n' in g_mcp_rd[pos..endp)
						scan = pos
						while scan <u endp do
							t0:32 = mem8[rdb + scan]
							if t0:32 == 10 then
								break
							end
							scan += 1
						end
						// Push g_mcp_rd[pos..scan) into ctx.req
						a2 = scan
						a2 -= pos
						if a2 ~= 0 then
							a0 = ctx
							a0 += McpCtx.req
							a1 = rdb
							a1 += pos
							invoke _db_push
							if r0 == 0 then
								r0 = 0
								goto .ret
							end
						end
						if scan <u endp then
							// Consumed '\n'
							scan += 1
							mem64[ctx + McpCtx.rd_pos] = scan
							// Strip trailing '\r' if present
							t0 = mem64[ctx + McpCtx.req + DynBuf.len]
							if t0 ~= 0 then
								t1 = mem64[ctx + McpCtx.req + DynBuf.ptr]
								t0 -= 1
								a0:32 = mem8[t1 + t0]
								if a0:32 == 13 then
									mem64[ctx + McpCtx.req + DynBuf.len] = t0
								end
							end
							r0 = 1
							goto .ret
						end
						mem64[ctx + McpCtx.rd_pos] = endp
					end
					.eof:
					t0 = mem64[ctx + McpCtx.req + DynBuf.len]
					if t0 ~= 0 then
						r0 = 1
					else
						r0 = 0
					end
					.ret:
				end
				ret
			end

		// _cap_reset(ctx=rdi) — ftruncate(cap_fd, 0) + lseek(cap_fd, 0, SEEK_SET)
		_cap_reset:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
				let ctx @ abi.s0
				frame save abi.s0, align 16
					ctx = a0
					a0:32 = mem32[ctx + McpCtx.cap_fd]
					a1 = 0
					sys_trap sys.SYS_FTRUNCATE
					a0:32 = mem32[ctx + McpCtx.cap_fd]
					a1 = 0
					a2 = sys.SEEK_SET
					sys_trap sys.SYS_LSEEK
				end
				ret
			end

		// _cap_read(ctx=rdi) -> rax=captured byte count (in ctx.cap)
		_cap_read:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
				let ctx @ abi.s0, total @ abi.s1, got @ abi.s2, fd @ abi.s3
				frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
					ctx = a0
					t0 = 0
					mem64[ctx + McpCtx.cap + DynBuf.len] = t0
					fd:32 = mem32[ctx + McpCtx.cap_fd]
					// Query current file size via lseek(cap_fd, 0, SEEK_END)
					a0 = fd
					a1 = 0
					a2 = sys.SEEK_END
					sys_trap sys.SYS_LSEEK
					if r0 <=s 0 then
						r0 = 0
						goto .ret
					end
					total := r0
					a0 = ctx
					a0 += McpCtx.cap
					a1 = total
					invoke _db_ensure
					if r0 == 0 then
						r0 = 0
						goto .ret
					end
					// Rewind to 0 and read all `total` bytes
					a0 = fd
					a1 = 0
					a2 = sys.SEEK_SET
					sys_trap sys.SYS_LSEEK
					got = 0
					while got <u total do
						a0 = fd
						a1 = mem64[ctx + McpCtx.cap + DynBuf.ptr]
						a1 += got
						a2 = total
						a2 -= got
						invoke linux.read
						if r0 <s 0 then
							t0 = -sys.EINTR
							if r0 == t0 then
								continue
							end
							break
						end
						if r0 == 0 then
							break
						end
						got += r0
					end
					mem64[ctx + McpCtx.cap + DynBuf.len] = got
					r0 := got
					.ret:
				end
				ret
			end

		// _span_eq_cstr(ptr=rdi, len=rsi, cstr=rdx) -> rax=1 if exact match else 0
		_span_eq_cstr:
			do
				let ptr @ abi.arg0, n @ abi.arg1, cstr_p @ abi.arg2
				let i @ abi.arg3, c1 @ abi.t0, c2 @ abi.t1, r0 @ abi.ret0
				i = 0
				while i <u n do
					c2:32 = mem8[cstr_p + i]
					if c2:32 == 0 then
						r0 = 0
						ret
					end
					c1:32 = mem8[ptr + i]
					if c1:32 ~= c2:32 then
						r0 = 0
						ret
					end
					i += 1
				end
				c2:32 = mem8[cstr_p + i]
				if c2:32 == 0 then
					r0 = 1
				else
					r0 = 0
				end
				ret
			end

		// _check_cmd_policy(ctx=rdi, line_ptr=rsi, line_len=rdx) -> rax=0 allowed, or cstr error/notice msg
		_check_cmd_policy:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
				let ctx @ abi.s0, tok @ abi.s1, tlen @ abi.s2, rest @ abi.s3, endp @ abi.s4
				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ctx = a0
					a0 = a1
					endp = a1
					endp += a2
					a1 = endp
					invoke clip.next_tok
					if r1 == 0 then
						r0 = 0
						goto .ret
					end
					tok := r0
					tlen := r1
					rest = a3

					// Block interactive TUI
					a0 = tok
					a1 = tlen
					addr.near @a2, s_c_tui
					invoke _span_eq_cstr
					if r0 ~= 0 then
						addr.near @r0, s_blk_tui
						goto .ret
					end

					// Intercept quit / q cleanly
					a0 = tok
					a1 = tlen
					addr.near @a2, s_c_quit
					invoke _span_eq_cstr
					if r0 ~= 0 then
						addr.near @r0, s_blk_quit
						goto .ret
					end
					a0 = tok
					a1 = tlen
					addr.near @a2, s_c_q
					invoke _span_eq_cstr
					if r0 ~= 0 then
						addr.near @r0, s_blk_quit
						goto .ret
					end

					// Block 'source' in --mcp mode so script files cannot bypass policy guardrails
					a0 = tok
					a1 = tlen
					addr.near @a2, s_c_source
					invoke _span_eq_cstr
					if r0 ~= 0 then
						addr.near @r0, s_blk_src
						goto .ret
					end
					// Live GPU safety guardrails unless --allow-live-gpu was passed
					t0:32 = mem32[ctx + McpCtx.allow_live_gpu]
					if t0:32 == 0 then
						a0 = tok
						a1 = tlen
						addr.near @a2, s_c_gbreak
						invoke _span_eq_cstr
						if r0 ~= 0 then
							addr.near @r0, s_blk_gpu
							goto .ret
						end
						a0 = tok
						a1 = tlen
						addr.near @a2, s_c_gpuperf
						invoke _span_eq_cstr
						if r0 ~= 0 then
							addr.near @r0, s_blk_gpu
							goto .ret
						end
						a0 = tok
						a1 = tlen
						addr.near @a2, s_c_gpu
						invoke _span_eq_cstr
						if r0 ~= 0 then
							a0 = rest
							a1 = endp
							invoke clip.next_tok
							if r1 ~= 0 then
								tok := r0
								tlen := r1
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_attach
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_capture
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_suspend
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_resume
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_mode
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_perf
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_replay
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_goto
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
								a0 = tok
								a1 = tlen
								addr.near @a2, s_c_diffrep
								invoke _span_eq_cstr
								if r0 ~= 0 then
									addr.near @r0, s_blk_gpu
									goto .ret
								end
							end
						end
					end
					r0 = 0
					.ret:
				end
				ret
			end

		// _flush_out(ctx=rdi) — writes ctx.out to g_mcp.out_fd and resets ctx.out.len=0
		_flush_out:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0
				let ctx @ abi.s0
				frame save abi.s0, align 16
					ctx = a0
					a2 = mem64[ctx + McpCtx.out + DynBuf.len]
					if a2 ~= 0 then
						a0:32 = mem32[ctx + McpCtx.out_fd]
						a1 = mem64[ctx + McpCtx.out + DynBuf.ptr]
						invoke linux.write_all
					end
					t0 = 0
					mem64[ctx + McpCtx.out + DynBuf.len] = t0
				end
				ret
			end

		// _emit_id_prefix(ctx=rdi, id_tok_idx=rsi (or -1 for null))
		// Resets ctx.out and writes `{"jsonrpc":"2.0","id":<raw_id>`
		_emit_id_prefix:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, t0 @ abi.t0, t1 @ abi.t1
				let ctx @ abi.s0, id_idx @ abi.s1
				frame save abi.s0, abi.s1, align 16
					ctx = a0
					id_idx = a1
					t0 = 0
					mem64[ctx + McpCtx.out + DynBuf.len] = t0
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_pre
					invoke _db_push_cstr
					if id_idx <s 0 then
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_null
						invoke _db_push_cstr
					else
						// Compute JsonToken* = doc.tokens + id_idx * 24
						t0 = id_idx
						t0 <<= 4
						t1 = id_idx
						t1 <<= 3
						t0 += t1
						t1 = mem64[ctx + McpCtx.doc + json.JsonDoc.tokens]
						t0 += t1
						a1:32 = mem32[t0 + json.JsonToken.start]
						a2:32 = mem32[t0 + json.JsonToken.end_off]
						// For JSON_STRING, include surrounding quotes from raw source
						t1:32 = mem8[t0 + json.JsonToken.kind]
						if t1:32 == json.JSON_STRING then
							a1 -= 1
							a2 += 1
						end
						a2 -= a1
						t1 = mem64[ctx + McpCtx.doc + json.JsonDoc.src]
						a1 += t1
						a0 = ctx
						a0 += McpCtx.out
						invoke _db_push
					end
				end
				ret
			end

		// _send_error(ctx=rdi, id_idx=rsi, code=rdx, msg_cstr=rcx)
		_send_error:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
				let ctx @ abi.s0, code @ abi.s1, msg @ abi.s2
				frame save abi.s0, abi.s1, abi.s2, align 16
					ctx = a0
					code = a2
					msg = a3
					invoke _emit_id_prefix
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_err1
					invoke _db_push_cstr
					a0 = ctx
					a0 += McpCtx.out
					a1 = code
					invoke _db_push_i64
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_err2
					invoke _db_push_cstr
					a0 = msg
					invoke str.len
					a2 := r0
					a0 = ctx
					a0 += McpCtx.out
					a1 = msg
					invoke _db_push_json_str
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_err3
					invoke _db_push_cstr
					a0 = ctx
					invoke _flush_out
				end
				ret
			end

		// _send_tool_text(ctx=rdi, id_idx=rsi, text_ptr=rdx, text_len=rcx, is_err=r8)
		_send_tool_text:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let ctx @ abi.s0, tptr @ abi.s1, tlen @ abi.s2, is_e @ abi.s3
				frame save abi.s0, abi.s1, abi.s2, abi.s3, align 16
					ctx = a0
					tptr = a2
					tlen = a3
					is_e = a4
					invoke _emit_id_prefix
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_res
					invoke _db_push_cstr
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_tc_1
					invoke _db_push_cstr
					a0 = ctx
					a0 += McpCtx.out
					a1 = tptr
					a2 = tlen
					invoke _db_push_json_str
					a0 = ctx
					a0 += McpCtx.out
					if is_e ~= 0 then
						addr.near @a1, s_tc_err
					else
						addr.near @a1, s_tc_ok
					end
					invoke _db_push_cstr
					a0 = ctx
					a0 += McpCtx.out
					addr.near @a1, s_rpc_end
					invoke _db_push_cstr
					a0 = ctx
					invoke _flush_out
				end
				ret
			end

		// _unescape_to_cmd(ctx=rdi, str_tok_idx=rsi) -> rax=decoded_len (>=0) or -1 on error
		_unescape_to_cmd:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let ctx @ abi.s0, tidx @ abi.s1
				frame save abi.s0, abi.s1, align 16
					ctx = a0
					tidx = a1
					t0 = tidx
					t0 <<= 4
					t1 = tidx
					t1 <<= 3
					t0 += t1
					t1 = mem64[ctx + McpCtx.doc + json.JsonDoc.tokens]
					t0 += t1
					t1:32 = mem8[t0 + json.JsonToken.kind]
					if t1:32 ~= json.JSON_STRING then
						r0 = -1
						goto .ret
					end
					a1:32 = mem32[t0 + json.JsonToken.end_off]
					t1:32 = mem32[t0 + json.JsonToken.start]
					a1 -= t1
					// Unescaped UTF-8 length is always <= raw JSON string byte length + 16
					a1 += 16
					a0 = ctx
					a0 += McpCtx.cmd
					invoke _db_ensure
					if r0 == 0 then
						r0 = -1
						goto .ret
					end
					a0 = ctx
					a0 += McpCtx.doc
					a1 = tidx
					a2 = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
					a3 = mem64[ctx + McpCtx.cmd + DynBuf.cap]
					a3 -= 1
					invoke json.unescape
					if r0 <s 0 then
						goto .ret
					end
					mem64[ctx + McpCtx.cmd + DynBuf.len] = r0
					t0 = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
					t1 = 0
					mem8[t0 + r0] = t1:32
					.ret:
				end
				ret
			end

		// _exec_one_checked(ctx=rdi, line_ptr=rsi, line_len=rdx) -> rax=0 ok, or cstr blocked_msg
		_exec_one_checked:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
				let ctx @ abi.s0, lptr @ abi.s1, llen @ abi.s2
				frame save abi.s0, abi.s1, abi.s2, align 16
					ctx = a0
					lptr = a1
					llen = a2
					invoke _check_cmd_policy
					if r0 ~= 0 then
						goto .ret
					end
					t0 = 0
					addr.near @a0, st.g_quit_flag
					mem32[a0] = t0:32
					a0 = lptr
					a1 = llen
					t0 = mem64[ctx + McpCtx.exec_cb]
					invoke_ind @t0   // advise:contract exec_line_cb
					t0 = 0
					addr.near @a0, st.g_quit_flag
					mem32[a0] = t0:32
					r0 = 0
					.ret:
				end
				ret
			end

		// _handle_tools_call(ctx=rdi, id_idx=rsi, params_idx=rdx)
		_handle_tools_call:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
				let ctx @ abi.s0, id_idx @ abi.s1, name_idx @ abi.s2, args_idx @ abi.s3, cur @ abi.s4
				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(endp: u64, is_assert: u64, eval_len: u64), align 16
					ctx = a0
					id_idx = a1
					if a2 <s 0 then
						a0 = ctx
						a1 = id_idx
						movi @a2, -32602
						addr.near @a3, s_e_invpar
						invoke _send_error
						goto .ret
					end
					// Extract params.name
					a0 = ctx
					a0 += McpCtx.doc
					a1 = a2
					mem64[stack + frame.endp] = a2
					addr.near @a2, s_k_name
					invoke json.object_get
					if r0 <s 0 then
						a0 = ctx
						a1 = id_idx
						movi @a2, -32602
						addr.near @a3, s_e_invpar
						invoke _send_error
						goto .ret
					end
					name_idx := r0
					// Optional params.arguments
					a0 = ctx
					a0 += McpCtx.doc
					a1 = mem64[stack + frame.endp]
					addr.near @a2, s_k_args
					invoke json.object_get
					args_idx := r0

					// 1. defogger_state (takes no required args)
					a0 = ctx
					a0 += McpCtx.doc
					a1 = name_idx
					addr.near @a2, s_t_state
					invoke json.token_equals
					if r0 ~= 0 then
						// Build JSON state snapshot into ctx.cap
						t0 = 0
						mem64[ctx + McpCtx.cap + DynBuf.len] = t0
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_1
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.pid]
						a1 = sext32(a1)
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_i64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_2
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.tgid]
						a1 = sext32(a1)
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_i64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_3
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.state]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_4
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.stop_reason]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_5
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.stop_sig]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_6
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1 = mem64[t0 + kapi.TargetCtx.last_rip]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_7
						invoke _db_push_cstr
						addr.near @t0, st.g_ctx
						a1:32 = mem32[t0 + kapi.TargetCtx.thread_cnt]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_8
						invoke _db_push_cstr
						addr.near @a0, st.g_target
						invoke disp.caps
						a1 := r0
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_9
						invoke _db_push_cstr
						addr.near @t0, st.g_dfg_loaded
						t0:32 = mem32[t0]
						if t0:32 ~= 0 then
							addr.near @a1, s_true
						else
							addr.near @a1, s_false
						end
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_10
						invoke _db_push_cstr
						addr.near @t0, st.g_dfg_verified
						t0:32 = mem32[t0]
						if t0:32 ~= 0 then
							addr.near @a1, s_true
						else
							addr.near @a1, s_false
						end
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_11
						invoke _db_push_cstr
						addr.near @t0, st.g_rev_open
						t0:32 = mem32[t0]
						if t0:32 ~= 0 then
							addr.near @a1, s_true
						else
							addr.near @a1, s_false
						end
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_12
						invoke _db_push_cstr
						addr.near @t0, st.g_live_rec_active
						t0:32 = mem32[t0]
						if t0:32 ~= 0 then
							addr.near @a1, s_true
						else
							addr.near @a1, s_false
						end
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_13
						invoke _db_push_cstr
						addr.near @t0, st.g_exit_code
						a1:32 = mem32[t0]
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_u64
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_st_14
						invoke _db_push_cstr
						t0:32 = mem32[ctx + McpCtx.allow_live_gpu]
						if t0:32 ~= 0 then
							addr.near @a1, s_true
						else
							addr.near @a1, s_false
						end
						a0 = ctx
						a0 += McpCtx.cap
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.cap
						addr.near @a1, s_rpc_end
						a2 = 1
						invoke _db_push

						a0 = ctx
						a1 = id_idx
						a2 = mem64[ctx + McpCtx.cap + DynBuf.ptr]
						a3 = mem64[ctx + McpCtx.cap + DynBuf.len]
						a4 = 0
						invoke _send_tool_text
						goto .ret
					end

					// Remaining tools require arguments object
					if args_idx <s 0 then
						a0 = ctx
						a1 = id_idx
						movi @a2, -32602
						addr.near @a3, s_e_invpar
						invoke _send_error
						goto .ret
					end

					// 2. defogger_cmd
					a0 = ctx
					a0 += McpCtx.doc
					a1 = name_idx
					addr.near @a2, s_t_cmd
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a0 += McpCtx.doc
						a1 = args_idx
						addr.near @a2, s_k_command
						invoke json.object_get
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						a1 := r0
						a0 = ctx
						invoke _unescape_to_cmd
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						a0 = ctx
						invoke _cap_reset
						addr.near @t0, st.g_exit_code
						t1 = 0
						mem32[t0] = t1:32
						a0 = ctx
						a1 = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
						a2 = mem64[ctx + McpCtx.cmd + DynBuf.len]
						invoke _exec_one_checked
						if r0 ~= 0 then
							cur := r0
							a0 = cur
							invoke str.len
							a3 := r0
							a0 = ctx
							a1 = id_idx
							a2 = cur
							a4 = 1
							invoke _send_tool_text
							goto .ret
						end
						a0 = ctx
						invoke _cap_read
						addr.near @t0, st.g_exit_code
						t1:32 = mem32[t0]
						if t1:32 ~= 0 then
							a4 = 1
						else
							a4 = 0
						end
						a0 = ctx
						a1 = id_idx
						a2 = mem64[ctx + McpCtx.cap + DynBuf.ptr]
						a3 = mem64[ctx + McpCtx.cap + DynBuf.len]
						invoke _send_tool_text
						goto .ret
					end

					// 3. defogger_batch
					a0 = ctx
					a0 += McpCtx.doc
					a1 = name_idx
					addr.near @a2, s_t_batch
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a0 += McpCtx.doc
						a1 = args_idx
						addr.near @a2, s_k_commands
						invoke json.object_get
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						a1 := r0
						a0 = ctx
						invoke _unescape_to_cmd
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						a0 = ctx
						invoke _cap_reset
						cur = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
						t0 = cur
						t1 = mem64[ctx + McpCtx.cmd + DynBuf.len]
						t0 += t1
						mem64[stack + frame.endp] = t0
						t0 = 0
						mem64[stack + frame.is_assert] = t0
						t1 = mem64[stack + frame.endp]
						while cur <u t1 do
							// Find next '\n'
							t0 = cur
							while t0 <u t1 do
								a0:32 = mem8[t0]
								if a0:32 == 10 then
									break
								end
								t0 += 1
							end
							a2 = t0
							a2 -= cur
							// Strip trailing '\r'
							if a2 ~= 0 then
								a1 = cur
								a1 += a2
								a1 -= 1
								a0:32 = mem8[a1]
								if a0:32 == 13 then
									a2 -= 1
								end
							end
							mem64[stack + frame.eval_len] = t0
							if a2 ~= 0 then
								addr.near @t0, st.g_exit_code
								t1 = 0
								mem32[t0] = t1:32
								a0 = ctx
								a1 = cur
								invoke _exec_one_checked
								if r0 ~= 0 then
									// Append blocked message directly to cap_fd and mark isError=1
									cur := r0
									a0 = cur
									invoke str.len
									a2 := r0
									a0:32 = mem32[ctx + McpCtx.cap_fd]
									a1 = cur
									invoke linux.write_all
									t0 = 1
									mem64[stack + frame.is_assert] = t0
									break
								end
								addr.near @t0, st.g_exit_code
								t1:32 = mem32[t0]
								if t1:32 ~= 0 then
									t0 = 1
									mem64[stack + frame.is_assert] = t0
									break
								end
							end
							cur = mem64[stack + frame.eval_len]
							t1 = mem64[stack + frame.endp]
							if cur <u t1 then
								cur += 1
							end
						end
						a0 = ctx
						invoke _cap_read
						a0 = ctx
						a1 = id_idx
						a2 = mem64[ctx + McpCtx.cap + DynBuf.ptr]
						a3 = mem64[ctx + McpCtx.cap + DynBuf.len]
						a4 = mem64[stack + frame.is_assert]
						invoke _send_tool_text
						goto .ret
					end

					// 4. defogger_eval
					a0 = ctx
					a0 += McpCtx.doc
					a1 = name_idx
					addr.near @a2, s_t_eval
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a0 += McpCtx.doc
						a1 = args_idx
						addr.near @a2, s_k_expr
						invoke json.object_get
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						cur := r0
						// Optional boolean "assert"
						t0 = 0
						mem64[stack + frame.is_assert] = t0
						a0 = ctx
						a0 += McpCtx.doc
						a1 = args_idx
						addr.near @a2, s_k_assert
						invoke json.object_get
						if r0 >=s 0 then
							a1 := r0
							a0 = ctx
							a0 += McpCtx.doc
							invoke json.as_bool
							if r0 ~= 0 then
								mem64[stack + frame.is_assert] = r1
							end
						end
						a0 = ctx
						a1 = cur
						invoke _unescape_to_cmd
						if r0 <s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32602
							addr.near @a3, s_e_invpar
							invoke _send_error
							goto .ret
						end
						// Build "eval <expr>" or "assert <expr>" in ctx.out temporarily
						t0 = 0
						mem64[ctx + McpCtx.out + DynBuf.len] = t0
						a0 = ctx
						a0 += McpCtx.out
						t0 = mem64[stack + frame.is_assert]
						if t0 ~= 0 then
							addr.near @a1, s_p_assert
						else
							addr.near @a1, s_p_eval
						end
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						a1 = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
						a2 = mem64[ctx + McpCtx.cmd + DynBuf.len]
						invoke _db_push
						t0 = 0
						addr.near @a0, st.g_exit_code
						mem32[a0] = t0:32
						a0 = ctx
						invoke _cap_reset
						a0 = ctx
						a1 = mem64[ctx + McpCtx.out + DynBuf.ptr]
						a2 = mem64[ctx + McpCtx.out + DynBuf.len]
						invoke _exec_one_checked
						a0 = ctx
						invoke _cap_read
						// If assert failed, g_exit_code != 0 -> isError=true
						a4 = 0
						t0 = mem64[stack + frame.is_assert]
						if t0 ~= 0 then
							addr.near @t1, st.g_exit_code
							t1:32 = mem32[t1]
							if t1:32 ~= 0 then
								a4 = 1
							end
						end
						a0 = ctx
						a1 = id_idx
						a2 = mem64[ctx + McpCtx.cap + DynBuf.ptr]
						a3 = mem64[ctx + McpCtx.cap + DynBuf.len]
						invoke _send_tool_text
						goto .ret
					end

					// Unknown tool name
					a0 = ctx
					a1 = id_idx
					movi @a2, -32602
					addr.near @a3, s_e_notool
					invoke _send_error
					.ret:
				end
				ret
			end

		// _handle_request(ctx=rdi) — parses ctx.req and dispatches one JSON-RPC 2.0 message
		_handle_request:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
				let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
				let ctx @ abi.s0, id_idx @ abi.s1, meth_idx @ abi.s2, par_idx @ abi.s3, rlen @ abi.s4
				frame save abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
					ctx = a0
					rlen = mem64[ctx + McpCtx.req + DynBuf.len]
					// Skip blank / whitespace-only lines
					a0 = mem64[ctx + McpCtx.req + DynBuf.ptr]
					a1 = a0
					a1 += rlen
					invoke prs.skip_ws
					a1 = mem64[ctx + McpCtx.req + DynBuf.ptr]
					a1 += rlen
					if r0 >=u a1 then
						goto .ret
					end

					// Guarantee token buffer >= max(256, rlen + 1) tokens (24 bytes/token) -> zero overflow
					a1 = rlen
					a1 += 1
					if a1 <u 256 then
						a1 = 256
					end
					a0 = a1
					a1 = json.JsonToken.SIZE
					a2 = 0
					invoke growth.required_bytes
					if r0 ~= 0 then
						a1 = r0
						a0 = ctx
						a0 += McpCtx.toks
						invoke _db_ensure
					end
					if r0 == 0 then
						a0 = ctx
						a1 = -1
						movi @a2, -32603
						addr.near @a3, s_e_parse
						invoke _send_error
						goto .ret
					end

					// tok_cap = ctx.toks.cap / 24 (actually we know >= max(256, rlen+1))
					a3 = rlen
					a3 += 1
					if a3 <u 256 then
						a3 = 256
					end
					a0 = mem64[ctx + McpCtx.req + DynBuf.ptr]
					a1 = rlen
					a2 = mem64[ctx + McpCtx.toks + DynBuf.ptr]
					a4 = ctx
					a4 += McpCtx.doc
					invoke json.parse
					if r0 == 0 then
						a0 = ctx
						a1 = -1
						movi @a2, -32700
						addr.near @a3, s_e_parse
						invoke _send_error
						goto .ret
					end

					// Root must be JSON_OBJECT
					t0 = mem64[ctx + McpCtx.doc + json.JsonDoc.tokens]
					t1:32 = mem8[t0 + json.JsonToken.kind]
					if t1:32 ~= json.JSON_OBJECT then
						a0 = ctx
						a1 = -1
						movi @a2, -32600
						addr.near @a3, s_e_invreq
						invoke _send_error
						goto .ret
					end

					// Extract optional "id"
					a0 = ctx
					a0 += McpCtx.doc
					a1 = 0
					addr.near @a2, s_k_id
					invoke json.object_get
					id_idx := r0

					// Extract required "method"
					a0 = ctx
					a0 += McpCtx.doc
					a1 = 0
					addr.near @a2, s_k_method
					invoke json.object_get
					if r0 <s 0 then
						if id_idx >=s 0 then
							a0 = ctx
							a1 = id_idx
							movi @a2, -32600
							addr.near @a3, s_e_invreq
							invoke _send_error
						end
						goto .ret
					end
					meth_idx := r0

					// Per JSON-RPC 2.0 & MCP spec: notifications (no "id") MUST NOT receive a response
					if id_idx <s 0 then
						goto .ret
					end

					// Extract optional "params"
					a0 = ctx
					a0 += McpCtx.doc
					a1 = 0
					addr.near @a2, s_k_params
					invoke json.object_get
					par_idx := r0

					// 1. initialize
					a0 = ctx
					a0 += McpCtx.doc
					a1 = meth_idx
					addr.near @a2, s_m_init
					invoke json.token_equals
					if r0 ~= 0 then
						// Echo client protocolVersion if present and string, else default "2024-11-05"
						t0 = -1
						if par_idx >=s 0 then
							a0 = ctx
							a0 += McpCtx.doc
							a1 = par_idx
							addr.near @a2, s_k_pver
							invoke json.object_get
							t0 := r0
						end
						rlen = t0
						a0 = ctx
						a1 = id_idx
						invoke _emit_id_prefix
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_res
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_init_1
						invoke _db_push_cstr
						if rlen >=s 0 then
							a0 = ctx
							a1 = rlen
							invoke _unescape_to_cmd
							if r0 >s 0 then
								a0 = ctx
								a0 += McpCtx.out
								a1 = mem64[ctx + McpCtx.cmd + DynBuf.ptr]
								a2 = mem64[ctx + McpCtx.cmd + DynBuf.len]
								invoke _db_push_json_str
							else
								a0 = ctx
								a0 += McpCtx.out
								addr.near @a1, s_def_pver
								a2 = 10
								invoke _db_push_json_str
							end
						else
							a0 = ctx
							a0 += McpCtx.out
							addr.near @a1, s_def_pver
							a2 = 10
							invoke _db_push_json_str
						end
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_init_2
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_end
						invoke _db_push_cstr
						a0 = ctx
						invoke _flush_out
						goto .ret
					end

					// 2. ping
					a0 = ctx
					a0 += McpCtx.doc
					a1 = meth_idx
					addr.near @a2, s_m_ping
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a1 = id_idx
						invoke _emit_id_prefix
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_res
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_empty_obj
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_end
						invoke _db_push_cstr
						a0 = ctx
						invoke _flush_out
						goto .ret
					end

					// 3. tools/list
					a0 = ctx
					a0 += McpCtx.doc
					a1 = meth_idx
					addr.near @a2, s_m_tlist
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a1 = id_idx
						invoke _emit_id_prefix
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_res
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_tools_list
						invoke _db_push_cstr
						a0 = ctx
						a0 += McpCtx.out
						addr.near @a1, s_rpc_end
						invoke _db_push_cstr
						a0 = ctx
						invoke _flush_out
						goto .ret
					end

					// 4. tools/call
					a0 = ctx
					a0 += McpCtx.doc
					a1 = meth_idx
					addr.near @a2, s_m_tcall
					invoke json.token_equals
					if r0 ~= 0 then
						a0 = ctx
						a1 = id_idx
						a2 = par_idx
						invoke _handle_tools_call
						goto .ret
					end

					// Unknown method
					a0 = ctx
					a1 = id_idx
					movi @a2, -32601
					addr.near @a3, s_e_nometh
					invoke _send_error
					.ret:
				end
				ret
			end

		// run(exec_cb=rdi, allow_live_gpu=rsi) — enters stdio MCP server loop until STDIN EOF
		run:
			do
				let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
				let ctx @ abi.s0, cb @ abi.s1, agpu @ abi.s2
				frame save abi.s0, abi.s1, abi.s2, align 16
					cb = a0
					agpu = a1
					addr.near @ctx, g_mcp
					mem64[ctx + McpCtx.exec_cb] = cb
					mem32[ctx + McpCtx.allow_live_gpu] = agpu:32
					t0 = 0
					mem64[ctx + McpCtx.rd_pos] = t0
					mem64[ctx + McpCtx.rd_end] = t0

					// 1. Dup real STDOUT onto an FD_CLOEXEC descriptor so child processes cannot corrupt MCP JSON-RPC
					a0 = sys.STDOUT
					a1 = sys.F_DUPFD_CLOEXEC
					a2 = 3
					sys_trap sys.SYS_FCNTL
					if r0 <s 0 then
						goto .ret
					end
					mem32[ctx + McpCtx.out_fd] = r0:32

					// 2. Create anonymous in-RAM memfd and redirect fd 1 (STDOUT) onto it
					addr.near @a0, s_mfd_name
					a1 = MCP_MFD_CLOEXEC
					sys_trap sys.SYS_MEMFD_CREATE
					if r0 <s 0 then
						goto .cleanup_out
					end
					mem32[ctx + McpCtx.cap_fd] = r0:32
					a0 := r0
					a1 = sys.STDOUT
					a2 = 0
					sys_trap sys.SYS_DUP3

					// 3. Main newline-delimited JSON-RPC 2.0 loop until EOF
					while ctx == ctx do
						a0 = ctx
						invoke _read_line
						if r0 == 0 then
							break
						end
						a0 = ctx
						invoke _handle_request
						addr.near @a0, kfdsig.g_pipe_failed
						t0:32 = mem32[a0]
						if t0 ~= 0 then
							break
						end
					end

					// 4. Clean teardown: unmap all DynBufs and close fds
					a0 = ctx
					a0 += McpCtx.req
					invoke _db_free
					a0 = ctx
					a0 += McpCtx.toks
					invoke _db_free
					a0 = ctx
					a0 += McpCtx.cmd
					invoke _db_free
					a0 = ctx
					a0 += McpCtx.cap
					invoke _db_free
					a0 = ctx
					a0 += McpCtx.out
					invoke _db_free

					a0:32 = mem32[ctx + McpCtx.cap_fd]
					invoke linux.close
					.cleanup_out:
					a0:32 = mem32[ctx + McpCtx.out_fd]
					invoke linux.close
					// Clean EOF shutdown of MCP server always exits 0 (tool errors were already reported via JSON-RPC isError)
					t0 = 0
					addr.near @a0, st.g_exit_code
					mem32[a0] = t0:32
					.ret:
				end
				ret
			end
	end
	end
