// Sapphire Standard Library — Layer 1: Freestanding 5x7 ASCII Bitmap Font & HUD Renderer (x86-64 & AArch64)
// Zero OS, libc, or graphics-API dependencies. Emits 0 bytes on import.
// Draws crisp 1x or 2x scaled ASCII HUD text, decimal numbers, fixed-point 1-decimal values,
// and solid rectangles directly into any linear XRGB8888 / ARGB8888 framebuffer.

module_version 1, 0, 0

// Pack (color_xrgb, scale) into a single 64-bit register:
//   low 32 bits  = 0xFFRRGGBB color
//   high 32 bits = pixel scale (0 or 1 -> 1x [6px advance], 2 -> 2x [12px advance])
SCALE_1X = 0x0000000100000000
SCALE_2X = 0x0000000200000000

if_abi win64_x64
	contract fill_rect
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 96
		stack_net 0
	end

	contract draw_char
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 112
		stack_net 0
	end

	contract draw_string
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 176
		stack_net 0
	end

	contract draw_u64
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 272
		stack_net 0
	end

	contract draw_fixed1
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   abi.ret0
		clobbers  abi.volatile_gp, flags
		stack_max 272
		stack_net 0
	end

	contract draw_close_button
		inputs    abi.arg0, abi.arg1, abi.arg2
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 160
		stack_net 0
	end

	contract draw_titlebar
		inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
		outputs   none
		clobbers  abi.volatile_gp, flags
		stack_max 256
		stack_net 0
	end

	contract _f57_fill_rect
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end

	contract _f57_draw_char
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract _f57_draw_string
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end

	contract _f57_draw_u64
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end

	contract _f57_draw_fixed1
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end

	contract _f57_draw_close_button
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end

	contract _f57_draw_titlebar
		inputs    rdi, rsi, rdx, rcx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 192
		stack_net 0
	end

elseif_arch x86_64
	contract fill_rect
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 48
		stack_net 0
	end

	contract draw_char
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 64
		stack_net 0
	end

	contract draw_string
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 128
		stack_net 0
	end

	contract draw_u64
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end

	contract draw_fixed1
		inputs    rdi, rsi, rdx, rcx, r8, r9
		outputs   rax
		clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 224
		stack_net 0
	end

	contract draw_close_button
		inputs    rdi, rsi, rdx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 112
		stack_net 0
	end

	contract draw_titlebar
		inputs    rdi, rsi, rdx, rcx
		outputs   none
		clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
		stack_max 192
		stack_net 0
	end

elseif_arch aarch64

	contract fill_rect
		inputs    x0, x1, x2, x3, x4, x5
		outputs   none
		clobbers  x6..x12, flags
		stack_max 0
		stack_net 0
	end

	contract draw_char
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x4, x6..x15, flags
		stack_max 0
		stack_net 0
	end

	contract draw_string
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x1..x15, x30, flags
		stack_max 64
		stack_net 0
	end

	contract draw_u64
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x1..x15, x30, flags
		stack_max 112
		stack_net 0
	end

	contract draw_fixed1
		inputs    x0, x1, x2, x3, x4, x5
		outputs   x0
		clobbers  x1..x15, x30, flags
		stack_max 112
		stack_net 0
	end

	contract draw_close_button
		inputs    x0, x1, x2
		outputs   none
		clobbers  x0..x12, x30, flags
		stack_max 48
		stack_net 0
	end

	contract draw_titlebar
		inputs    x0, x1, x2, x3
		outputs   none
		clobbers  x0..x15, x30, flags
		stack_max 112
		stack_net 0
	end

end

region text, align=16

// Full 5x7 uppercase ASCII glyph bitmap table for chars 0x20 (' ') .. 0x5F ('_')
// 64 glyphs x 7 rows (MSB bit 4 = leftmost pixel, bit 0 = rightmost pixel).
align 4
GLYPH_TABLE:
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00   // 0x20 ' '
	byte 0x04, 0x04, 0x04, 0x04, 0x04, 0x00, 0x04   // 0x21 '!'
	byte 0x0a, 0x0a, 0x0a, 0x00, 0x00, 0x00, 0x00   // 0x22 '"'
	byte 0x0a, 0x0a, 0x1f, 0x0a, 0x1f, 0x0a, 0x0a   // 0x23 '#'
	byte 0x04, 0x0f, 0x14, 0x0e, 0x05, 0x1e, 0x04   // 0x24 '$'
	byte 0x18, 0x19, 0x02, 0x04, 0x08, 0x13, 0x03   // 0x25 '%'
	byte 0x0c, 0x12, 0x14, 0x08, 0x15, 0x12, 0x0d   // 0x26 '&'
	byte 0x06, 0x04, 0x08, 0x00, 0x00, 0x00, 0x00   // 0x27 '''
	byte 0x02, 0x04, 0x08, 0x08, 0x08, 0x04, 0x02   // 0x28 '('
	byte 0x08, 0x04, 0x02, 0x02, 0x02, 0x04, 0x08   // 0x29 ')'
	byte 0x00, 0x04, 0x15, 0x0e, 0x15, 0x04, 0x00   // 0x2A '*'
	byte 0x00, 0x04, 0x04, 0x1f, 0x04, 0x04, 0x00   // 0x2B '+'
	byte 0x00, 0x00, 0x00, 0x00, 0x06, 0x04, 0x08   // 0x2C ','
	byte 0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00   // 0x2D '-'
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c   // 0x2E '.'
	byte 0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x00   // 0x2F '/'
	byte 0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e   // 0x30 '0'
	byte 0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e   // 0x31 '1'
	byte 0x0e, 0x11, 0x01, 0x02, 0x04, 0x08, 0x1f   // 0x32 '2'
	byte 0x1f, 0x02, 0x04, 0x02, 0x01, 0x11, 0x0e   // 0x33 '3'
	byte 0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02   // 0x34 '4'
	byte 0x1f, 0x10, 0x1e, 0x01, 0x01, 0x11, 0x0e   // 0x35 '5'
	byte 0x06, 0x08, 0x10, 0x1e, 0x11, 0x11, 0x0e   // 0x36 '6'
	byte 0x1f, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08   // 0x37 '7'
	byte 0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e   // 0x38 '8'
	byte 0x0e, 0x11, 0x11, 0x0f, 0x01, 0x02, 0x0c   // 0x39 '9'
	byte 0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x0c, 0x00   // 0x3A ':'
	byte 0x00, 0x0c, 0x0c, 0x00, 0x0c, 0x04, 0x08   // 0x3B ';'
	byte 0x02, 0x04, 0x08, 0x10, 0x08, 0x04, 0x02   // 0x3C '<'
	byte 0x00, 0x00, 0x1f, 0x00, 0x1f, 0x00, 0x00   // 0x3D '='
	byte 0x08, 0x04, 0x02, 0x01, 0x02, 0x04, 0x08   // 0x3E '>'
	byte 0x0e, 0x11, 0x01, 0x02, 0x04, 0x00, 0x04   // 0x3F '?'
	byte 0x0e, 0x11, 0x17, 0x15, 0x17, 0x10, 0x0e   // 0x40 '@'
	byte 0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11   // 0x41 'A'
	byte 0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e   // 0x42 'B'
	byte 0x0e, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0e   // 0x43 'C'
	byte 0x1c, 0x12, 0x11, 0x11, 0x11, 0x12, 0x1c   // 0x44 'D'
	byte 0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f   // 0x45 'E'
	byte 0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10   // 0x46 'F'
	byte 0x0e, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0f   // 0x47 'G'
	byte 0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11   // 0x48 'H'
	byte 0x0e, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0e   // 0x49 'I'
	byte 0x07, 0x02, 0x02, 0x02, 0x12, 0x12, 0x0c   // 0x4A 'J'
	byte 0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11   // 0x4B 'K'
	byte 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f   // 0x4C 'L'
	byte 0x11, 0x1b, 0x15, 0x15, 0x11, 0x11, 0x11   // 0x4D 'M'
	byte 0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11   // 0x4E 'N'
	byte 0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e   // 0x4F 'O'
	byte 0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10   // 0x50 'P'
	byte 0x0e, 0x11, 0x11, 0x11, 0x15, 0x12, 0x0d   // 0x51 'Q'
	byte 0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11   // 0x52 'R'
	byte 0x0f, 0x10, 0x10, 0x0e, 0x01, 0x01, 0x1e   // 0x53 'S'
	byte 0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04   // 0x54 'T'
	byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e   // 0x55 'U'
	byte 0x11, 0x11, 0x11, 0x11, 0x11, 0x0a, 0x04   // 0x56 'V'
	byte 0x11, 0x11, 0x11, 0x15, 0x15, 0x1b, 0x11   // 0x57 'W'
	byte 0x11, 0x11, 0x0a, 0x04, 0x0a, 0x11, 0x11   // 0x58 'X'
	byte 0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04   // 0x59 'Y'
	byte 0x1f, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1f   // 0x5A 'Z'
	byte 0x0e, 0x08, 0x08, 0x08, 0x08, 0x08, 0x0e   // 0x5B '['
	byte 0x00, 0x10, 0x08, 0x04, 0x02, 0x01, 0x00   // 0x5C '\'
	byte 0x0e, 0x02, 0x02, 0x02, 0x02, 0x02, 0x0e   // 0x5D ']'
	byte 0x04, 0x0a, 0x11, 0x00, 0x00, 0x00, 0x00   // 0x5E '^'
	byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x1f   // 0x5F '_'

	if_arch x86_64

		// fill_rect(rdi=u32* fb, esi=stride_px, edx=(x | (y<<16)), ecx=(w | (h<<16)), r8d=color, r9d=max_w)
		// Clamps x+w <= max_w safely.
		if_abi win64_x64
			align 16
		fill_rect:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_fill_rect:
		else
			align 16
		fill_rect:
		_f57_fill_rect:
		end
		frame save rbx, r12, r13, align 16
			mov eax, edx
			and eax, 0xffff             // x
			shr edx, 16                 // y
			mov r10d, ecx
			and r10d, 0xffff            // w
			shr ecx, 16                 // h
			cmp eax, r9d
			jae .done
			lea r11d, [eax + r10d]
			cmp r11d, r9d
			jbe .w_ok
			mov r10d, r9d
			sub r10d, eax
		.w_ok:
			test r10d, r10d
			jz .done
			test ecx, ecx
			jz .done
			mov r12d, eax               // x
			mov r13d, edx               // y
		.ry:
			mov eax, r13d
			mul esi
			add eax, r12d
			lea rbx, [rdi + rax * 4]
			xor r11d, r11d
		.rx:
			mov [rbx + r11 * 4], r8d
			add r11d, 1
			cmp r11d, r10d
			jb .rx
			add r13d, 1
			sub ecx, 1
			jnz .ry
		.done:
		end
		ret

		// draw_char(rdi=u32* fb, esi=stride_px, edx=x, ecx=y, r8d=ascii, r9=color|(scale<<32)) -> eax=next_x
		if_abi win64_x64
			align 16
		draw_char:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			call _f57_draw_char
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_char:
		else
			align 16
		draw_char:
		_f57_draw_char:
		end
		frame save rbx, rbp, r12, r13, r14, align 16
			mov rbp, r9
			shr rbp, 32                 // scale: 0 or 1 -> 1x, >=2 -> 2x
			mov eax, 1
			cmp ebp, 2
			jb .sc_ok
			mov eax, 2
		.sc_ok:
			mov ebp, eax               // scale in {1, 2}

			// Fold lowercase 'a'..'z' -> 'A'..'Z'
			cmp r8d, 'a'
			jb .chk_rng
			cmp r8d, 'z'
			ja .chk_rng
			sub r8d, 32
		.chk_rng:
			sub r8d, 0x20
			cmp r8d, 64
			jb .idx_ok
			xor r8d, r8d                // unknown -> space
		.idx_ok:
			lea r10, [rel GLYPH_TABLE]
			imul eax, r8d, 7
			add r10, rax
			xor r11d, r11d              // row = 0..6
		.ry:
			movzx ebx, byte [r10 + r11]
			test ebx, ebx
			jz .nx_y
			xor r12d, r12d              // col = 0..4
		.rx:
			mov r13d, 4
			sub r13d, r12d
			mov eax, ebx
			push rcx
			mov ecx, r13d
			shr eax, cl
			pop rcx
			test eax, 1
			jz .nx_x
			cmp ebp, 2
			je .draw_2x
			// 1x pixel
			lea eax, [ecx + r11d]
			mov r13d, edx
			mul esi
			mov edx, r13d
			lea r14d, [edx + r12d]
			add eax, r14d
			mov [rdi + rax * 4], r9d
			jmp .nx_x
		.draw_2x:
			lea eax, [ecx + r11d * 2]
			mov r13d, edx
			mul esi
			mov edx, r13d
			lea r14d, [edx + r12d * 2]
			add eax, r14d
			mov [rdi + rax * 4], r9d
			mov [rdi + rax * 4 + 4], r9d
			add eax, esi
			mov [rdi + rax * 4], r9d
			mov [rdi + rax * 4 + 4], r9d
		.nx_x:
			add r12d, 1
			cmp r12d, 5
			jb .rx
		.nx_y:
			add r11d, 1
			cmp r11d, 7
			jb .ry

			// next_x = x + 6 * scale
			imul eax, ebp, 6
			add eax, edx
		end
		ret

		// draw_string(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=cstr, r9=color|(scale<<32)) -> eax=next_x
		// Stops cleanly if x + 12 >= stride_px.
		if_abi win64_x64
			align 16
		draw_string:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			if_abi win64_x64
				call _f57_draw_string
			else
				call draw_string
			end
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_string:
		else
			align 16
		draw_string:
		_f57_draw_string:
		end
		frame save rbx, rbp, r12, r13, r14, align 16
			mov rbx, rdi                // fb
			mov r12d, esi               // stride_px
			mov r13d, edx               // cur_x
			mov r14d, ecx               // y
			mov rbp, r8                 // cstr
			push r9                     // save color_scale
		.lp:
			movzx r8d, byte [rbp]
			test r8d, r8d
			jz .done
			lea eax, [r13d + 12]
			cmp eax, r12d
			jae .done
			mov rdi, rbx
			mov esi, r12d
			mov edx, r13d
			mov ecx, r14d
			mov r9, [rsp]
			if_abi win64_x64
				call _f57_draw_char
			else
				call draw_char
			end
			mov r13d, eax
			add rbp, 1
			jmp .lp
		.done:
			pop r9
			mov eax, r13d
		end
		ret

		// draw_u64(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=val, r9=color|(scale<<32)) -> eax=next_x
		if_abi win64_x64
			align 16
		draw_u64:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			call _f57_draw_u64
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_u64:
		else
			align 16
		draw_u64:
		_f57_draw_u64:
		end
		frame save rbx, rbp, r12, r13, r14, locals(b0: u64, b1: u64, b2: u64, b3: u64), align 16
			mov rbx, rdi
			mov r12d, esi
			mov r13d, edx
			mov r14d, ecx
			mov rbp, r9

			// Format decimal digits into stack buffer [b0..b3+7], NUL-terminated
			lea rdi, [rsp + frame.b0 + 31]
			mov byte [rdi], 0
			mov rax, r8
			mov r10d, 10
			test rax, rax
			jnz .dig_lp
			sub rdi, 1
			mov byte [rdi], '0'
			jmp .draw
		.dig_lp:
			xor edx, edx
			div r10
			add dl, '0'
			sub rdi, 1
			mov [rdi], dl
			test rax, rax
			jnz .dig_lp
		.draw:
			mov r8, rdi
			mov rdi, rbx
			mov esi, r12d
			mov edx, r13d
			mov ecx, r14d
			mov r9, rbp
			if_abi win64_x64
				call _f57_draw_string
			else
				call draw_string
			end
		end
		ret

		// draw_fixed1(rdi=fb, esi=stride_px, edx=x, ecx=y, r8=tenths, r9=color|(scale<<32)) -> eax=next_x
		// Formats tenths as "<whole>.<frac>" (e.g. 2569 -> "256.9")
		if_abi win64_x64
			align 16
		draw_fixed1:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			mov r8, [rsp + 64]
			mov r9, [rsp + 72]
			call _f57_draw_fixed1
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_fixed1:
		else
			align 16
		draw_fixed1:
		_f57_draw_fixed1:
		end
		frame save rbx, rbp, r12, r13, r14, locals(b0: u64, b1: u64, b2: u64, b3: u64), align 16
			mov rbx, rdi
			mov r12d, esi
			mov r13d, edx
			mov r14d, ecx
			mov rbp, r9

			lea rdi, [rsp + frame.b0 + 31]
			mov byte [rdi], 0
			mov rax, r8
			mov r10d, 10
			xor edx, edx
			div r10
			add dl, '0'
			sub rdi, 1
			mov [rdi], dl
			sub rdi, 1
			mov byte [rdi], '.'
			test rax, rax
			jnz .dig_lp
			sub rdi, 1
			mov byte [rdi], '0'
			jmp .draw
		.dig_lp:
			xor edx, edx
			div r10
			add dl, '0'
			sub rdi, 1
			mov [rdi], dl
			test rax, rax
			jnz .dig_lp
		.draw:
			mov r8, rdi
			mov rdi, rbx
			mov esi, r12d
			mov edx, r13d
			mov ecx, r14d
			mov r9, rbp
			if_abi win64_x64
				call _f57_draw_string
			else
				call draw_string
			end
		end
		ret

		// draw_close_button(rdi=u32* fb, esi=stride_px, edx=vis_w)
		// Draws the standard crimson [X] close button at [vis_w-30 .. vis_w-6, 4 .. 28)
		// matching lwin.win_handle_chrome's standard top-right hit target!
		if_abi win64_x64
			align 16
		draw_close_button:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			call _f57_draw_close_button
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_close_button:
		else
			align 16
		draw_close_button:
		_f57_draw_close_button:
		end
		frame save rbx, r12, r13, r14, align 16
			cmp edx, 40
			jb .done
			mov rbx, rdi                // fb
			mov r12d, esi               // stride_px
			mov r13d, edx               // vis_w

			// 24x24 crimson button fill at (vis_w - 30, 4)
			lea r14d, [r13d - 30]
			mov rdi, rbx
			mov esi, r12d
			mov edx, 4 << 16
			or edx, r14d
			mov ecx, (24 << 16) | 24
			mov r8d, 0xff7a2232
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			// Crisp 1px highlight top edge on button
			mov rdi, rbx
			mov esi, r12d
			mov edx, 4 << 16
			or edx, r14d
			mov ecx, (1 << 16) | 24
			mov r8d, 0xffb83c52
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			// Crisp 10x10 bold white X centered at (vis_w - 23, 11)
			lea r14d, [r13d - 23]
			xor ecx, ecx
		.x_lp:
			lea eax, [ecx + 11]
			mul r12d
			lea edx, [r14d + ecx]
			add edx, eax
			mov dword [rbx + rdx * 4], 0xfff4f7ff
			mov dword [rbx + rdx * 4 + 4], 0xfff4f7ff
			mov edx, 9
			sub edx, ecx
			add edx, r14d
			add edx, eax
			mov dword [rbx + rdx * 4], 0xfff4f7ff
			mov dword [rbx + rdx * 4 + 4], 0xfff4f7ff
			add ecx, 1
			cmp ecx, 10
			jb .x_lp
		.done:
		end
		ret

		// draw_titlebar(rdi=u32* fb, esi=stride_px, edx=vis_w, rcx=title_cstr)
		// Renders a sleek 32px dark titlebar chrome (1px highlight, 1px divider, two accent dots,
		// 2x scaled uppercase ASCII title, and crimson [X] close button).
		if_abi win64_x64
			align 16
		draw_titlebar:
			push rdi
			push rsi
			sub rsp, 8
			mov rdi, rcx
			mov rsi, rdx
			mov rdx, r8
			mov rcx, r9
			call _f57_draw_titlebar
			add rsp, 8
			pop rsi
			pop rdi
			ret
		_f57_draw_titlebar:
		else
			align 16
		draw_titlebar:
		_f57_draw_titlebar:
		end
		frame save rbx, r12, r13, r14, align 16
			test rdi, rdi
			jz .tb_done
			cmp edx, 40
			jb .tb_done
			mov rbx, rdi                // fb
			mov r12d, esi               // stride_px
			mov r13d, edx               // vis_w
			mov r14, rcx                // title_cstr

			// Background [0..vis_w, 0..32)
			mov rdi, rbx
			mov esi, r12d
			xor edx, edx
			mov ecx, 32 << 16
			or ecx, r13d
			mov r8d, 0xff1b2130
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			// Top 1px highlight (y=0) & bottom 1px divider (y=31)
			mov rdi, rbx
			mov esi, r12d
			xor edx, edx
			mov ecx, 1 << 16
			or ecx, r13d
			mov r8d, 0xff2c354c
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			mov rdi, rbx
			mov esi, r12d
			mov edx, 31 << 16
			mov ecx, 1 << 16
			or ecx, r13d
			mov r8d, 0xff313c56
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			// Two 8x8 accent dots at (14, 12) and (26, 12)
			mov rdi, rbx
			mov esi, r12d
			mov edx, (12 << 16) | 14
			mov ecx, (8 << 16) | 8
			mov r8d, 0xff46d0e8
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			mov rdi, rbx
			mov esi, r12d
			mov edx, (12 << 16) | 26
			mov ecx, (8 << 16) | 8
			mov r8d, 0xffe07b42
			mov r9d, r13d
			if_abi win64_x64
				call _f57_fill_rect
			else
				call fill_rect
			end

			// Title string at (46, 9), 2x scale
			test r14, r14
			jz .tb_btn
			mov rdi, rbx
			mov esi, r12d
			mov edx, 46
			mov ecx, 9
			mov r8, r14
			mov r9, SCALE_2X | 0xffe8eefc
			if_abi win64_x64
				call _f57_draw_string
			else
				call draw_string
			end

		.tb_btn:
			mov rdi, rbx
			mov esi, r12d
			mov edx, r13d
			if_abi win64_x64
				call _f57_draw_close_button
			else
				call draw_close_button
			end
		.tb_done:
		end
		ret

	elseif_arch aarch64

		// fill_rect(x0=u32* fb, w1=stride_px, w2=(x | (y<<16)), w3=(w | (h<<16)), w4=color, w5=max_w)
		// Clamps x+w <= max_w safely.
		align 4
	fill_rect:
		and w6, w2, 0xffff              // x
		lsr w7, w2, 16                  // y
		and w8, w3, 0xffff              // w
		lsr w9, w3, 16                  // h
		cmp w6, w5
		b.hs .fr_done
		add w10, w6, w8
		cmp w10, w5
		b.ls .fr_w_ok
		sub w8, w5, w6
	.fr_w_ok:
		cbz w8, .fr_done
		cbz w9, .fr_done
	.fr_ry:
		umull x10, w7, w1
		add x10, x10, x6
		add x11, x0, x10, lsl 2
		mov w12, w8
	.fr_rx:
		str w4, [x11], 4
		subs w12, w12, 1
		b.ne .fr_rx
		add w7, w7, 1
		subs w9, w9, 1
		b.ne .fr_ry
	.fr_done:
		ret

		// draw_char(x0=u32* fb, w1=stride_px, w2=x, w3=y, w4=ascii, x5=color|(scale<<32)) -> w0=next_x
		align 4
	draw_char:
		lsr x7, x5, 32                  // scale: 0 or 1 -> 1x, >=2 -> 2x
		cmp w7, 2
		b.lo .dc_sc1
		mov w7, 2
		b .dc_sc_ok
	.dc_sc1:
		mov w7, 1
	.dc_sc_ok:
		// Fold lowercase 'a'..'z' -> 'A'..'Z'
		cmp w4, 'a'
		b.lo .dc_chk_rng
		cmp w4, 'z'
		b.hi .dc_chk_rng
		sub w4, w4, 32
	.dc_chk_rng:
		sub w4, w4, 0x20
		cmp w4, 64
		b.lo .dc_idx_ok
		mov w4, 0                       // unknown -> space
	.dc_idx_ok:
		adr x6, GLYPH_TABLE
		mov w8, 7
		umaddl x6, w4, w8, x6           // glyph ptr = GLYPH_TABLE + idx*7
		mov x8, 0                       // row = 0..6
	.dc_ry:
		ldrb w9, [x6, x8]
		cbz w9, .dc_nx_y
		mov w10, 0                      // col = 0..4
	.dc_rx:
		mov w11, 4
		sub w11, w11, w10
		lsr w12, w9, w11
		tbz w12, 0, .dc_nx_x
		cmp w7, 2
		b.eq .dc_draw_2x
		// 1x pixel
		add w12, w3, w8
		add w13, w2, w10
		umull x14, w12, w1
		add x14, x14, w13, uxtw
		str w5, [x0, x14, lsl 2]
		b .dc_nx_x
	.dc_draw_2x:
		add w12, w3, w8, lsl 1
		add w13, w2, w10, lsl 1
		umull x14, w12, w1
		add x14, x14, w13, uxtw
		add x15, x0, x14, lsl 2
		str w5, [x15, 0]
		str w5, [x15, 4]
		mov w14, w1
		add x15, x15, x14, lsl 2
		str w5, [x15, 0]
		str w5, [x15, 4]
	.dc_nx_x:
		add w10, w10, 1
		cmp w10, 5
		b.lo .dc_rx
	.dc_nx_y:
		add w8, w8, 1
		cmp w8, 7
		b.lo .dc_ry

		// next_x = x + 6 * scale
		mov w6, 6
		madd w0, w7, w6, w2
		ret

		// draw_string(x0=fb, w1=stride_px, w2=x, w3=y, x4=cstr, x5=color|(scale<<32)) -> w0=next_x
		// Stops cleanly if x + 12 >= stride_px.
		align 4
	draw_string:
		stp x29, x30, [sp, -64]!
		stp x19, x20, [sp, 16]
		stp x21, x22, [sp, 32]
		stp x23, x24, [sp, 48]
		mov x19, x0                     // fb
		mov w20, w1                     // stride_px
		mov w21, w2                     // cur_x
		mov w22, w3                     // y
		mov x23, x4                     // cstr
		mov x24, x5                     // color_scale
	.ds_lp:
		ldrb w4, [x23]
		cbz w4, .ds_done
		add w6, w21, 12
		cmp w6, w20
		b.hs .ds_done
		mov x0, x19
		mov w1, w20
		mov w2, w21
		mov w3, w22
		mov x5, x24
		bl draw_char
		mov w21, w0
		add x23, x23, 1
		b .ds_lp
	.ds_done:
		mov w0, w21
		ldp x23, x24, [sp, 48]
		ldp x21, x22, [sp, 32]
		ldp x19, x20, [sp, 16]
		ldp x29, x30, [sp], 64
		ret

		// draw_u64(x0=fb, w1=stride_px, w2=x, w3=y, x4=val, x5=color|(scale<<32)) -> w0=next_x
		align 4
	draw_u64:
		stp x29, x30, [sp, -48]!
		add x6, sp, 47
		strb wzr, [x6]
		mov x7, x4
		mov x8, 10
		cbnz x7, .du_lp
		mov w9, '0'
		strb w9, [x6, -1]!
		b .du_draw
	.du_lp:
		udiv x9, x7, x8
		msub x10, x9, x8, x7
		add w10, w10, '0'
		strb w10, [x6, -1]!
		mov x7, x9
		cbnz x7, .du_lp
	.du_draw:
		mov x4, x6
		bl draw_string
		ldp x29, x30, [sp], 48
		ret

		// draw_fixed1(x0=fb, w1=stride_px, w2=x, w3=y, x4=tenths, x5=color|(scale<<32)) -> w0=next_x
		// Formats tenths as "<whole>.<frac>" (e.g. 2569 -> "256.9")
		align 4
	draw_fixed1:
		stp x29, x30, [sp, -48]!
		add x6, sp, 47
		strb wzr, [x6]
		mov x8, 10
		udiv x7, x4, x8
		msub x10, x7, x8, x4
		add w10, w10, '0'
		strb w10, [x6, -1]!
		mov w10, '.'
		strb w10, [x6, -1]!
		cbnz x7, .df_lp
		mov w10, '0'
		strb w10, [x6, -1]!
		b .df_draw
	.df_lp:
		udiv x9, x7, x8
		msub x10, x9, x8, x7
		add w10, w10, '0'
		strb w10, [x6, -1]!
		mov x7, x9
		cbnz x7, .df_lp
	.df_draw:
		mov x4, x6
		bl draw_string
		ldp x29, x30, [sp], 48
		ret

		// draw_close_button(x0=u32* fb, w1=stride_px, w2=vis_w)
		// Draws the standard crimson [X] close button at [vis_w-30 .. vis_w-6, 4 .. 28)
		align 4
	draw_close_button:
		stp x29, x30, [sp, -48]!
		stp x19, x20, [sp, 16]
		stp x21, x22, [sp, 32]
		cmp w2, 40
		b.lo .cb_done
		mov x19, x0                     // fb
		mov w20, w1                     // stride_px
		mov w21, w2                     // vis_w

		// 24x24 crimson button fill at (vis_w - 30, 4)
		sub w22, w21, 30
		mov x0, x19
		mov w1, w20
		movz w2, 4, lsl 16
		orr w2, w2, w22
		mov w3, (24 << 16) | 24
		movz w4, 0x2232
		movk w4, 0xff7a, lsl 16
		mov w5, w21
		bl fill_rect

		// Crisp 1px highlight top edge on button
		mov x0, x19
		mov w1, w20
		movz w2, 4, lsl 16
		orr w2, w2, w22
		movz w3, 24
		movk w3, 1, lsl 16
		movz w4, 0x3c52
		movk w4, 0xffb8, lsl 16
		mov w5, w21
		bl fill_rect

		// Crisp 10x10 bold white X centered at (vis_w - 23, 11)
		sub w22, w21, 23
		mov w6, 0
		movz w7, 0xf7ff
		movk w7, 0xfff4, lsl 16
	.cb_x_lp:
		add w8, w6, 11
		umull x9, w8, w20
		add w10, w22, w6
		add x11, x9, w10, uxtw
		add x12, x19, x11, lsl 2
		str w7, [x12, 0]
		str w7, [x12, 4]
		mov w10, 9
		sub w10, w10, w6
		add w10, w10, w22
		add x11, x9, w10, uxtw
		add x12, x19, x11, lsl 2
		str w7, [x12, 0]
		str w7, [x12, 4]
		add w6, w6, 1
		cmp w6, 10
		b.lo .cb_x_lp
	.cb_done:
		ldp x21, x22, [sp, 32]
		ldp x19, x20, [sp, 16]
		ldp x29, x30, [sp], 48
		ret

		// draw_titlebar(x0=u32* fb, w1=stride_px, w2=vis_w, x3=title_cstr)
		// Renders a sleek 32px dark titlebar chrome (1px highlight, 1px divider, two accent dots,
		// 2x scaled uppercase ASCII title, and crimson [X] close button).
		align 4
	draw_titlebar:
		stp x29, x30, [sp, -48]!
		stp x19, x20, [sp, 16]
		stp x21, x22, [sp, 32]
		cbz x0, .tb_done
		cmp w2, 40
		b.lo .tb_done
		mov x19, x0                     // fb
		mov w20, w1                     // stride_px
		mov w21, w2                     // vis_w
		mov x22, x3                     // title_cstr

		// Background [0..vis_w, 0..32)
		mov x0, x19
		mov w1, w20
		mov w2, 0
		movz w3, 32, lsl 16
		orr w3, w3, w21
		movz w4, 0x2130
		movk w4, 0xff1b, lsl 16
		mov w5, w21
		bl fill_rect

		// Top 1px highlight (y=0) & bottom 1px divider (y=31)
		mov x0, x19
		mov w1, w20
		mov w2, 0
		movz w3, 1, lsl 16
		orr w3, w3, w21
		movz w4, 0x354c
		movk w4, 0xff2c, lsl 16
		mov w5, w21
		bl fill_rect

		mov x0, x19
		mov w1, w20
		movz w2, 31, lsl 16
		movz w3, 1, lsl 16
		orr w3, w3, w21
		movz w4, 0x3c56
		movk w4, 0xff31, lsl 16
		mov w5, w21
		bl fill_rect

		// Two 8x8 accent dots at (14, 12) and (26, 12)
		mov x0, x19
		mov w1, w20
		movz w2, 14
		movk w2, 12, lsl 16
		mov w3, (8 << 16) | 8
		movz w4, 0xd0e8
		movk w4, 0xff46, lsl 16
		mov w5, w21
		bl fill_rect

		mov x0, x19
		mov w1, w20
		movz w2, 26
		movk w2, 12, lsl 16
		mov w3, (8 << 16) | 8
		movz w4, 0x7b42
		movk w4, 0xffe0, lsl 16
		mov w5, w21
		bl fill_rect

		// Title string at (46, 9), 2x scale
		cbz x22, .tb_btn
		mov x0, x19
		mov w1, w20
		mov w2, 46
		mov w3, 9
		mov x4, x22
		movz x5, 0xeefc
		movk x5, 0xffe8, lsl 16
		movk x5, 0x0002, lsl 32
		bl draw_string

	.tb_btn:
		mov x0, x19
		mov w1, w20
		mov w2, w21
		bl draw_close_button
	.tb_done:
		ldp x21, x22, [sp, 32]
		ldp x19, x20, [sp, 16]
		ldp x29, x30, [sp], 48
		ret

	end

end
