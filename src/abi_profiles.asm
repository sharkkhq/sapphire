// ABI registry shared by the native and EXE1 compilers. Exact tags are dense
// profile indices. Family predicates occupy a separate namespace.
FAMILY_SYSV = 256
FAMILY_WINDOWS = 257
FAMILY_DARWIN = 258
FAMILY_LP64 = 259
FAMILY_LLP64 = 260
FAMILY_ILP32 = 261
FAMILY_WIN64 = 262
assert sapphire.ABI_COUNT < FAMILY_SYSV

contract get
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg2, flags
	stack_max 0
	stack_net 0
end

// The raw profile supplies historical defaults, including object width.
get:
	do
		let id @ abi.arg0, result @ abi.ret0, base @ abi.arg2
		if id >u sapphire.ABI_COUNT then
			id = 0
		end
		base = sapphire.AP_SIZE
		result := id
		result *= base
		addr.near @base, records
		result += base
		ret
	end

contract lookup
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 64
	stack_net 0
end

lookup:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		let text @ abi.s0, entry @ abi.s1, id @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			text = a0
			addr.near @entry, records
			id = 0
			while id <=u sapphire.ABI_COUNT do
				a1 = mem64[entry + sapphire.AP_NAME]
				a1 += entry
				a0 = text
				invoke sys.strcaseeq
				if result ~= 0 then
					result = id
					goto .done
				end
				entry += sapphire.AP_SIZE
				id += 1
			end
			addr.near @entry, aliases
			repeat
				a1 = mem64[entry]
				if a1 == 0 then
					result = -1
					break
				end
				addr.near @a0, aliases
				a1 += a0
				a0 = text
				invoke sys.strcaseeq
				if result ~= 0 then
					result = mem64[entry + 8]
					break
				end
				entry += 16
			until entry == 0
			.done:
		end
		ret
	end

contract matches
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 0
	stack_net 0
end

matches:
	do
		let tag @ abi.arg0, id @ abi.arg1, width @ abi.arg2, format @ abi.arg3, result @ abi.ret0
		if tag <=u sapphire.ABI_COUNT then
			if tag == id then
				goto .yes
			end
			goto .no
		end
		if id == 0 then
			goto .no
		end
		if id >u sapphire.ABI_COUNT then
			goto .no
		end
		width = sapphire.AP_SIZE
		id *= width
		addr.near @width, records
		id += width
		format = mem64[id + sapphire.AP_OBJECT]
		width = mem64[id + sapphire.AP_WORD]
		match tag
			when FAMILY_SYSV then
				if format == sapphire.OBJ_ELF then
					goto .yes
				end
			when FAMILY_WINDOWS then
				if format == sapphire.OBJ_COFF then
					goto .yes
				end
			when FAMILY_DARWIN then
				if format == sapphire.OBJ_MACHO then
					goto .yes
				end
			when FAMILY_LP64 then
				width = mem64[id + sapphire.AP_LONG]
				if width == 8 then
					goto .yes
				end
			when FAMILY_LLP64 then
				if width == 8 then
					width = mem64[id + sapphire.AP_LONG]
					if width == 4 then
						goto .yes
					end
				end
			when FAMILY_ILP32 then
				if width == 4 then
					goto .yes
				end
			when FAMILY_WIN64 then
				if format == sapphire.OBJ_COFF then
					if width == 8 then
						goto .yes
					end
				end
		end
		.no:
		result = 0
		ret
		.yes:
		result = 1
		ret
	end

// Produce the set of matching IDs for portable native-arm validation.
contract mask
	inputs abi.arg0
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
	stack_max 64
	stack_net 0
end
mask:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0
		let tag @ abi.s0, id @ abi.s1, bit @ abi.s2, found @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			tag = a0
			id = 1
			bit = 2
			found = 0
			while id <=u sapphire.ABI_COUNT do
				a0 = tag
				a1 = id
				invoke matches
				if result ~= 0 then
					found |= bit
				end
				id += 1
				bit <<= 1
			end
			result = found
		end
		ret
	end

// Both frame saves and portable aliases validate the same set of profiles.
// Keep the active ABI and its opposite-ISA counterpart first for diagnostics.
contract portable
	inputs abi.arg0, abi.arg1
	outputs abi.ret0
	clobbers abi.volatile_gp, flags
	stack_max 80
	stack_net 0
end
portable:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, result @ abi.ret0, tmp @ abi.t0
		let out @ abi.s0, active @ abi.s1, other @ abi.s2, id @ abi.s3, count @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			out = a0
			active = a1
			mem64[out] = active
			a0 = active
			invoke get
			tmp = mem64[result + sapphire.AP_ARCH]
			other = sapphire.ABI_AAPCS64
			if tmp == sapphire.ARCH_AARCH64 then
				other = sapphire.ABI_SYSV_X64
			end
			mem64[out + 8] = other
			count = 2
			id = 1
			while id <=u sapphire.ABI_COUNT do
				if id ~= active then
					if id ~= other then
						a0 = id
						invoke get
						tmp = mem64[result + sapphire.AP_WORD]
						if tmp == 8 then
							mem64[out + count * 8] = id
							count += 1
						end
					end
				end
				id += 1
			end
			result = count
		end
		ret
	end

// Register role maps, grouped by calling convention. A missing role is 255.
// Layout: AbiRoles in state.asm. Stack arguments have no register aliases.
roles_sysv: byte 7,6,2,1,8,9,255,255, 3,5,12,13,14,15,255,255,255,255, 0,2,10,11, 0,0,2, 15,4
roles_win64: byte 1,2,8,9,255,255,255,255, 3,5,7,6,12,13,14,15,255,255, 0,2,10,11, 6,10,1, 15,4
roles_a64: byte 0,1,2,3,4,5,6,7, 19,20,21,22,23,24,25,26,27,28, 0,1,9,10, 8,8,2, 28,9
roles_i386: byte 255,255,255,255,255,255,255,255, 3,5,7,6,255,255,255,255,255,255, 0,2,1,255, 0,0,0, 255,0
roles_end:
assert roles_win64 - roles_sysv == sapphire.AR_SIZE
assert roles_a64 - roles_win64 == sapphire.AR_SIZE
assert roles_i386 - roles_a64 == sapphire.AR_SIZE
assert roles_end - roles_i386 == sapphire.AR_SIZE

align 8
// AbiProfile: name, arch, object, word, long, stack alignment, wide field
// alignment, shadow, red zone, GP/FP argument counts, GP and vector masks
// (volatile then preserved), syscall clobbers, role map, indirect-result cleanup bytes.
records:
	qword n_none - records, sapphire.ARCH_X86, sapphire.OBJ_ELF, 8,8,16,8,0,0,0,0
	qword 0,0,0,0,0,0,0
sysv64:
	qword n_sysv64 - sysv64, sapphire.ARCH_X86, sapphire.OBJ_ELF, 8,8,16,8,0,128,6,8
	qword 0x0fc7,0xf028,0xffff,0,0x0803,roles_sysv - sysv64,0
win64:
	qword n_win64 - win64, sapphire.ARCH_X86, sapphire.OBJ_COFF, 8,4,16,8,32,0,4,4
	qword 0x0f07,0xf0e8,0x003f,0xffc0,0x0803,roles_win64 - win64,0
linux_arm:
	qword n_linux_arm - linux_arm, sapphire.ARCH_AARCH64, sapphire.OBJ_ELF, 8,8,16,8,0,0,8,8
	qword 0x3ffff,0x1ff80000,0xffff00ff,0xff00,1<<8,roles_a64 - linux_arm,0
win_arm:
	qword n_win_arm - win_arm, sapphire.ARCH_AARCH64, sapphire.OBJ_COFF, 8,4,16,8,0,0,8,8
	qword 0x3ffff,0x1ff80000,0xffff00ff,0xff00,1<<8,roles_a64 - win_arm,0
mac_arm:
	qword n_mac_arm - mac_arm, sapphire.ARCH_AARCH64, sapphire.OBJ_MACHO, 8,8,16,8,0,128,8,8
	qword 0x3ffff,0x1ff80000,0xffff00ff,0xff00,1<<16,roles_a64 - mac_arm,0
mac64:
	qword n_mac64 - mac64, sapphire.ARCH_X86, sapphire.OBJ_MACHO, 8,8,16,8,0,128,6,8
	qword 0x0fc7,0xf028,0xffff,0,0x0803,roles_sysv - mac64,0
win32:
	qword n_win32 - win32, sapphire.ARCH_X86, sapphire.OBJ_COFF, 4,4,4,8,0,0,0,0
	qword 7,0xe8,0xff,0,0,roles_i386 - win32,0
sysv32:
	qword n_sysv32 - sysv32, sapphire.ARCH_X86, sapphire.OBJ_ELF, 4,4,16,4,0,0,0,0
	qword 7,0xe8,0xff,0,1,roles_i386 - sysv32,4
records_end:
assert sysv64 - records == sapphire.ABI_SYSV_X64 * sapphire.AP_SIZE
assert win64 - records == sapphire.ABI_WIN64_X64 * sapphire.AP_SIZE
assert linux_arm - records == sapphire.ABI_AAPCS64 * sapphire.AP_SIZE
assert win_arm - records == sapphire.ABI_WIN64_A64 * sapphire.AP_SIZE
assert mac_arm - records == sapphire.ABI_DARWIN_A64 * sapphire.AP_SIZE
assert mac64 - records == sapphire.ABI_DARWIN_X64 * sapphire.AP_SIZE
assert win32 - records == sapphire.ABI_WIN32_X86 * sapphire.AP_SIZE
assert sysv32 - records == sapphire.ABI_SYSV_X86 * sapphire.AP_SIZE
assert records_end - records == (sapphire.ABI_COUNT + 1) * sapphire.AP_SIZE

n_none: byte "none",0
n_sysv64: byte "sysv_x64",0
n_win64: byte "win64_x64",0
n_linux_arm: byte "aapcs64",0
n_win_arm: byte "win64_a64",0
n_mac_arm: byte "darwin_a64",0
n_mac64: byte "darwin_x64",0
n_win32: byte "win32_x86",0
n_sysv32: byte "sysv_x86",0
n_linux_x64: byte "linux_x86_64",0
n_sysv_amd64: byte "sysv_amd64",0
n_windows_x64: byte "windows_x86_64",0
n_linux_a64: byte "linux_aarch64",0
n_sysv_a64: byte "sysv_aarch64",0
n_windows_a64: byte "windows_aarch64",0
n_win_arm64: byte "win_arm64",0
n_macos_a64: byte "macos_aarch64",0
n_macos_x64: byte "macos_x86_64",0
n_sysv: byte "sysv",0
n_linux: byte "linux",0
n_windows: byte "windows",0
n_win64_family: byte "win64",0
n_darwin: byte "darwin",0
n_macos: byte "macos",0
n_lp64: byte "lp64",0
n_llp64: byte "llp64",0
n_ilp32: byte "ilp32",0
align 8
aliases:
	qword n_linux_x64 - aliases, sapphire.ABI_SYSV_X64
	qword n_sysv_amd64 - aliases, sapphire.ABI_SYSV_X64
	qword n_windows_x64 - aliases, sapphire.ABI_WIN64_X64
	qword n_linux_a64 - aliases, sapphire.ABI_AAPCS64
	qword n_sysv_a64 - aliases, sapphire.ABI_AAPCS64
	qword n_windows_a64 - aliases, sapphire.ABI_WIN64_A64
	qword n_win_arm64 - aliases, sapphire.ABI_WIN64_A64
	qword n_macos_a64 - aliases, sapphire.ABI_DARWIN_A64
	qword n_macos_x64 - aliases, sapphire.ABI_DARWIN_X64
	qword n_sysv - aliases, FAMILY_SYSV
	qword n_linux - aliases, FAMILY_SYSV
	qword n_windows - aliases, FAMILY_WINDOWS
	qword n_win64_family - aliases, FAMILY_WIN64
	qword n_darwin - aliases, FAMILY_DARWIN
	qword n_macos - aliases, FAMILY_DARWIN
	qword n_lp64 - aliases, FAMILY_LP64
	qword n_llp64 - aliases, FAMILY_LLP64
	qword n_ilp32 - aliases, FAMILY_ILP32
	qword 0,0
