// tools/defogger/desc/lookup.asm — Layer 1: Freestanding KHD v1 Validator & O(log n) Lookup Library (x86-64)
// Dependencies: Layer 0 (tools/defogger/desc/schema.asm).
// Zero OS calls, zero allocations, 0 bytes emitted on import.
// All exported routines carry machine-checked contracts (`kyogre advise --abi sysv_x64 --contracts`).

if_arch x86_64
bits 64

import "defogger/desc/schema.asm" as khd

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract khd_validate
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract khd_find_section
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, r8, flags
    stack_max 0
    stack_net 0
end

contract khd_str
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, flags
    stack_max 0
    stack_net 0
end

contract khd_find_device
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r11, flags
    stack_max 32
    stack_net 0
end

contract khd_find_space
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r10, flags
    stack_max 16
    stack_net 0
end

contract khd_find_family
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r10, flags
    stack_max 16
    stack_net 0
end

contract khd_find_reg
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract khd_find_opcode
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract khd_find_enum
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  r9..r11, flags
    stack_max 32
    stack_net 0
end

contract khd_proto_step
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax, rdx
    clobbers  rcx, rsi, r8..r11, flags
    stack_max 48
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// khd_validate(rdi=base, rsi=len) -> rax=KHD_OK (0) or KHD_ERR_*
// Validates header, bounds, string table NUL termination, directory, section sizes,
// sortedness of REG and PKT_OPCODE tables, and nested field slice bounds.
khd_validate:
    push rbx
    push r12
    push r13
    push r14
    push r15

    test rdi, rdi
    jnz .non_null
    mov eax, khd.KHD_ERR_NULL
    jmp .done
.non_null:
    cmp rsi, khd.KhdHeader.SIZE
    jae .len_ok
    mov eax, khd.KHD_ERR_TOO_SMALL
    jmp .done
.len_ok:
    mov eax, [rdi + khd.KhdHeader.magic]
    cmp eax, khd.KHD_MAGIC
    je .magic_ok
    mov eax, khd.KHD_ERR_BAD_MAGIC
    jmp .done
.magic_ok:
    movzx eax, word [rdi + khd.KhdHeader.ver_major]
    cmp eax, khd.KHD_VER_MAJOR
    je .ver_ok
    mov eax, khd.KHD_ERR_BAD_VERSION
    jmp .done
.ver_ok:
    // r12 = total_size (zero-extended u64)
    mov r12d, [rdi + khd.KhdHeader.total_size]
    cmp r12, khd.KhdHeader.SIZE
    jb .bad_size
    cmp r12, rsi
    jbe .size_ok
.bad_size:
    mov eax, khd.KHD_ERR_BAD_SIZE
    jmp .done
.size_ok:
    // Validate string table: str_off + str_size <= total_size, NUL-terminated if non-empty
    mov eax, [rdi + khd.KhdHeader.str_off]
    mov ecx, [rdi + khd.KhdHeader.str_size]
    lea rdx, [rax + rcx]
    cmp rdx, r12
    ja .bad_strtab
    test rcx, rcx
    jz .strtab_ok
    cmp byte [rdi + rdx - 1], 0
    je .strtab_ok
.bad_strtab:
    mov eax, khd.KHD_ERR_BAD_STRTAB
    jmp .done
.strtab_ok:
    // Validate directory bounds: dir_off + dir_count * 16 <= total_size
    mov r13d, [rdi + khd.KhdHeader.dir_off]
    mov r14d, [rdi + khd.KhdHeader.dir_count]
    mov rax, r14
    shl rax, 4
    add rax, r13
    cmp rax, r12
    jbe .dir_ok
    mov eax, khd.KHD_ERR_BAD_DIR
    jmp .done
.dir_ok:
    // Walk each directory entry: r15 = index (0..r14-1)
    xor r15d, r15d
.dir_loop:
    cmp r15, r14
    jae .all_ok
    mov rax, r15
    shl rax, 4
    lea rbx, [rdi + r13]
    add rbx, rax                            // rbx = KhdDirEntry*

    mov r8d, [rbx + khd.KhdDirEntry.kind]
    mov r9d, [rbx + khd.KhdDirEntry.count]
    mov r10d, [rbx + khd.KhdDirEntry.offset]
    mov r11d, [rbx + khd.KhdDirEntry.entry_size]

    // Expected entry_size by kind
    xor ecx, ecx
    cmp r8d, khd.KHD_KIND_DEVICE
    jne .ck_space
    mov ecx, khd.KhdDevice.SIZE
    jmp .ck_esize
.ck_space:
    cmp r8d, khd.KHD_KIND_SPACE
    jne .ck_reg
    mov ecx, khd.KhdSpace.SIZE
    jmp .ck_esize
.ck_reg:
    cmp r8d, khd.KHD_KIND_REG
    jne .ck_field
    mov ecx, khd.KhdReg.SIZE
    jmp .ck_esize
.ck_field:
    cmp r8d, khd.KHD_KIND_FIELD
    jne .ck_enum
    mov ecx, khd.KhdField.SIZE
    jmp .ck_esize
.ck_enum:
    cmp r8d, khd.KHD_KIND_ENUM
    jne .ck_fam
    mov ecx, khd.KhdEnum.SIZE
    jmp .ck_esize
.ck_fam:
    cmp r8d, khd.KHD_KIND_PKT_FAMILY
    jne .ck_op
    mov ecx, khd.KhdPktFamily.SIZE
    jmp .ck_esize
.ck_op:
    cmp r8d, khd.KHD_KIND_PKT_OPCODE
    jne .ck_pfld
    mov ecx, khd.KhdPktOpcode.SIZE
    jmp .ck_esize
.ck_pfld:
    cmp r8d, khd.KHD_KIND_PKT_FIELD
    jne .ck_proto
    mov ecx, khd.KhdPktField.SIZE
    jmp .ck_esize
.ck_proto:
    cmp r8d, khd.KHD_KIND_PROTOCOL
    jne .bad_esize
    mov ecx, khd.KhdProtocol.SIZE
.ck_esize:
    cmp r11d, ecx
    je .esize_ok
.bad_esize:
    mov eax, khd.KHD_ERR_BAD_ENTRY_SIZE
    jmp .done
.esize_ok:
    // Section bounds: offset + count * entry_size <= total_size
    mov rax, r9
    mul r11                                 // rdx:rax = count * entry_size
    test rdx, rdx
    jnz .bad_sec
    add rax, r10
    jc .bad_sec
    cmp rax, r12
    jbe .sec_ok
.bad_sec:
    mov eax, khd.KHD_ERR_BAD_SECTION
    jmp .done
.sec_ok:
    // Extra checks for sorted sections (REG and PKT_OPCODE)
    cmp r8d, khd.KHD_KIND_REG
    je .check_regs
    cmp r8d, khd.KHD_KIND_PKT_OPCODE
    je .check_ops
    jmp .dir_next

.check_regs:
    // Verify regs sorted by (space_id, offset) and field slices in bounds
    xor ecx, ecx                            // i = 0
    lea rbx, [rdi + r10]                    // rbx = &reg[0]
.reg_loop:
    cmp rcx, r9
    jae .dir_next
    // Check field slice bounds: field_off + field_count * 24 <= total_size
    mov eax, [rbx + khd.KhdReg.field_count]
    test rax, rax
    jz .reg_slice_ok
    mov edx, [rbx + khd.KhdReg.field_off]
    imul rax, rax, khd.KhdField.SIZE
    add rax, rdx
    cmp rax, r12
    jbe .reg_slice_ok
    mov eax, khd.KHD_ERR_BAD_SLICE
    jmp .done
.reg_slice_ok:
    test rcx, rcx
    jz .reg_next
    // Compare prev (rbx - 40) <= curr (rbx)
    mov eax, [rbx - khd.KhdReg.SIZE + khd.KhdReg.space_id]
    mov edx, [rbx + khd.KhdReg.space_id]
    cmp eax, edx
    jb .reg_next
    ja .unsorted_regs
    mov rax, [rbx - khd.KhdReg.SIZE + khd.KhdReg.offset]
    cmp rax, [rbx + khd.KhdReg.offset]
    jbe .reg_next
.unsorted_regs:
    mov eax, khd.KHD_ERR_UNSORTED_REGS
    jmp .done
.reg_next:
    add rbx, khd.KhdReg.SIZE
    inc rcx
    jmp .reg_loop

.check_ops:
    // Verify opcodes sorted by (family_id, opcode) and field slices in bounds
    xor ecx, ecx
    lea rbx, [rdi + r10]
.op_loop:
    cmp rcx, r9
    jae .dir_next
    mov eax, [rbx + khd.KhdPktOpcode.field_count]
    test rax, rax
    jz .op_slice_ok
    mov edx, [rbx + khd.KhdPktOpcode.field_off]
    imul rax, rax, khd.KhdPktField.SIZE
    add rax, rdx
    cmp rax, r12
    jbe .op_slice_ok
    mov eax, khd.KHD_ERR_BAD_SLICE
    jmp .done
.op_slice_ok:
    test rcx, rcx
    jz .op_next
    mov eax, [rbx - khd.KhdPktOpcode.SIZE + khd.KhdPktOpcode.family_id]
    mov edx, [rbx + khd.KhdPktOpcode.family_id]
    cmp eax, edx
    jb .op_next
    ja .unsorted_ops
    mov eax, [rbx - khd.KhdPktOpcode.SIZE + khd.KhdPktOpcode.opcode]
    cmp eax, [rbx + khd.KhdPktOpcode.opcode]
    jbe .op_next
.unsorted_ops:
    mov eax, khd.KHD_ERR_UNSORTED_OPS
    jmp .done
.op_next:
    add rbx, khd.KhdPktOpcode.SIZE
    inc rcx
    jmp .op_loop

.dir_next:
    inc r15
    jmp .dir_loop

.all_ok:
    xor eax, eax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// khd_find_section(rdi=base, rsi=kind) -> rax=KhdDirEntry* (or 0)
khd_find_section:
    test rdi, rdi
    jz .not_found
    mov ecx, [rdi + khd.KhdHeader.dir_count]
    test ecx, ecx
    jz .not_found
    mov edx, [rdi + khd.KhdHeader.dir_off]
    lea r8, [rdi + rdx]
.loop:
    cmp [r8 + khd.KhdDirEntry.kind], esi
    je .found
    add r8, khd.KhdDirEntry.SIZE
    dec ecx
    jnz .loop
.not_found:
    xor eax, eax
    ret
.found:
    mov rax, r8
    ret

// khd_str(rdi=base, rsi=str_off) -> rax=cstr_ptr (or 0 if out of string pool)
khd_str:
    test rdi, rdi
    jz .bad
    mov eax, [rdi + khd.KhdHeader.str_off]
    mov ecx, [rdi + khd.KhdHeader.str_size]
    cmp rsi, rax
    jb .bad
    lea rdx, [rax + rcx]
    cmp rsi, rdx
    jae .bad
    lea rax, [rdi + rsi]
    ret
.bad:
    xor eax, eax
    ret

// khd_find_device(rdi=base, rsi=vendor_id, rdx=gen_mask) -> rax=KhdDevice* (or 0)
// If vendor_id == 0, matches any vendor. If gen_mask == 0, matches any gen.
khd_find_device:
    push rbx
    push r12
    mov r12, rsi                            // vendor_id
    mov rbx, rdx                            // gen_mask
    mov esi, khd.KHD_KIND_DEVICE
    call khd_find_section
    test rax, rax
    jz .not_found
    mov r9d, [rax + khd.KhdDirEntry.count]
    test r9d, r9d
    jz .not_found
    mov r10d, [rax + khd.KhdDirEntry.offset]
    lea r11, [rdi + r10]
.loop:
    test r12d, r12d
    jz .v_ok
    cmp [r11 + khd.KhdDevice.vendor_id], r12d
    jne .next
.v_ok:
    test ebx, ebx
    jz .found
    mov eax, [r11 + khd.KhdDevice.gen_mask]
    test eax, ebx
    jnz .found
.next:
    add r11, khd.KhdDevice.SIZE
    dec r9d
    jnz .loop
.not_found:
    xor eax, eax
    pop r12
    pop rbx
    ret
.found:
    mov rax, r11
    pop r12
    pop rbx
    ret

// khd_find_space(rdi=base, rsi=space_id) -> rax=KhdSpace* (or 0)
khd_find_space:
    push rbx
    mov ebx, esi
    mov esi, khd.KHD_KIND_SPACE
    call khd_find_section
    test rax, rax
    jz .not_found
    mov r9d, [rax + khd.KhdDirEntry.count]
    test r9d, r9d
    jz .not_found
    mov r10d, [rax + khd.KhdDirEntry.offset]
    lea r8, [rdi + r10]
.loop:
    cmp [r8 + khd.KhdSpace.space_id], ebx
    je .found
    add r8, khd.KhdSpace.SIZE
    dec r9d
    jnz .loop
.not_found:
    xor eax, eax
    pop rbx
    ret
.found:
    mov rax, r8
    pop rbx
    ret

// khd_find_family(rdi=base, rsi=family_id) -> rax=KhdPktFamily* (or 0)
khd_find_family:
    push rbx
    mov ebx, esi
    mov esi, khd.KHD_KIND_PKT_FAMILY
    call khd_find_section
    test rax, rax
    jz .not_found
    mov r9d, [rax + khd.KhdDirEntry.count]
    test r9d, r9d
    jz .not_found
    mov r10d, [rax + khd.KhdDirEntry.offset]
    lea r8, [rdi + r10]
.loop:
    cmp [r8 + khd.KhdPktFamily.family_id], ebx
    je .found
    add r8, khd.KhdPktFamily.SIZE
    dec r9d
    jnz .loop
.not_found:
    xor eax, eax
    pop rbx
    ret
.found:
    mov rax, r8
    pop rbx
    ret

// khd_find_reg(rdi=base, rsi=space_id, rdx=offset, rcx=gen_mask) -> rax=KhdReg* (or 0)
// O(log n) binary search on sorted (space_id, offset), with gen_mask filtering.
khd_find_reg:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12d, esi                           // space_id
    mov r13, rdx                            // offset
    mov r14d, ecx                           // gen_mask

    mov esi, khd.KHD_KIND_REG
    call khd_find_section
    test rax, rax
    jz .not_found
    mov r15d, [rax + khd.KhdDirEntry.count]
    test r15, r15
    jz .not_found
    mov r8d, [rax + khd.KhdDirEntry.offset]
    lea rbx, [rdi + r8]                     // rbx = KhdReg* array

    // Binary search: r8 = lo (0), r9 = hi (count)
    xor r8d, r8d
    mov r9, r15
.bsearch:
    cmp r8, r9
    jae .not_found
    lea r10, [r8 + r9]
    shr r10, 1                              // mid = (lo + hi) >> 1
    imul r11, r10, khd.KhdReg.SIZE
    add r11, rbx                            // r11 = &regs[mid]

    mov eax, [r11 + khd.KhdReg.space_id]
    cmp eax, r12d
    jb .go_right
    ja .go_left
    mov rax, [r11 + khd.KhdReg.offset]
    cmp rax, r13
    jb .go_right
    ja .go_left

    // Found equal (space_id, offset) at index r10.
    // Rewind to first equal key in case multiple generations share offset.
.rewind:
    test r10, r10
    jz .scan_fwd
    lea rcx, [r11 - khd.KhdReg.SIZE]
    cmp [rcx + khd.KhdReg.space_id], r12d
    jne .scan_fwd
    cmp [rcx + khd.KhdReg.offset], r13
    jne .scan_fwd
    dec r10
    mov r11, rcx
    jmp .rewind

.scan_fwd:
    cmp r10, r15
    jae .not_found
    cmp [r11 + khd.KhdReg.space_id], r12d
    jne .not_found
    cmp [r11 + khd.KhdReg.offset], r13
    jne .not_found
    test r14d, r14d
    jz .found
    mov eax, [r11 + khd.KhdReg.gen_mask]
    test eax, r14d
    jnz .found
    inc r10
    add r11, khd.KhdReg.SIZE
    jmp .scan_fwd

.go_right:
    lea r8, [r10 + 1]
    jmp .bsearch
.go_left:
    mov r9, r10
    jmp .bsearch

.found:
    mov rax, r11
    jmp .done
.not_found:
    xor eax, eax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// khd_find_opcode(rdi=base, rsi=family_id, rdx=opcode, rcx=gen_mask) -> rax=KhdPktOpcode* (or 0)
// O(log n) binary search on sorted (family_id, opcode), with gen_mask filtering.
khd_find_opcode:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12d, esi                           // family_id
    mov r13d, edx                           // opcode
    mov r14d, ecx                           // gen_mask

    mov esi, khd.KHD_KIND_PKT_OPCODE
    call khd_find_section
    test rax, rax
    jz .not_found
    mov r15d, [rax + khd.KhdDirEntry.count]
    test r15, r15
    jz .not_found
    mov r8d, [rax + khd.KhdDirEntry.offset]
    lea rbx, [rdi + r8]                     // rbx = KhdPktOpcode* array

    xor r8d, r8d
    mov r9, r15
.bsearch:
    cmp r8, r9
    jae .not_found
    lea r10, [r8 + r9]
    shr r10, 1
    imul r11, r10, khd.KhdPktOpcode.SIZE
    add r11, rbx

    mov eax, [r11 + khd.KhdPktOpcode.family_id]
    cmp eax, r12d
    jb .go_right
    ja .go_left
    mov eax, [r11 + khd.KhdPktOpcode.opcode]
    cmp eax, r13d
    jb .go_right
    ja .go_left

.rewind:
    test r10, r10
    jz .scan_fwd
    lea rcx, [r11 - khd.KhdPktOpcode.SIZE]
    cmp [rcx + khd.KhdPktOpcode.family_id], r12d
    jne .scan_fwd
    cmp [rcx + khd.KhdPktOpcode.opcode], r13d
    jne .scan_fwd
    dec r10
    mov r11, rcx
    jmp .rewind

.scan_fwd:
    cmp r10, r15
    jae .not_found
    cmp [r11 + khd.KhdPktOpcode.family_id], r12d
    jne .not_found
    cmp [r11 + khd.KhdPktOpcode.opcode], r13d
    jne .not_found
    test r14d, r14d
    jz .found
    mov eax, [r11 + khd.KhdPktOpcode.gen_mask]
    test eax, r14d
    jnz .found
    inc r10
    add r11, khd.KhdPktOpcode.SIZE
    jmp .scan_fwd

.go_right:
    lea r8, [r10 + 1]
    jmp .bsearch
.go_left:
    mov r9, r10
    jmp .bsearch

.found:
    mov rax, r11
    jmp .done
.not_found:
    xor eax, eax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

// khd_find_enum(rdi=base, rsi=enum_off, rdx=enum_count, rcx=value, r8=gen_mask) -> rax=KhdEnum* (or 0)
// O(log n) binary search on sorted enum values within [enum_off, enum_off + enum_count*16).
khd_find_enum:
    push rbx
    push r12
    push r13

    test rdi, rdi
    jz .not_found
    test rdx, rdx
    jz .not_found
    // Bounds check against total_size
    mov r9d, [rdi + khd.KhdHeader.total_size]
    mov r10, rdx
    shl r10, 4
    add r10, rsi
    cmp r10, r9
    ja .not_found

    lea rbx, [rdi + rsi]                    // KhdEnum* array
    xor r12d, r12d                          // lo = 0
    mov r13, rdx                            // hi = count
.bsearch:
    cmp r12, r13
    jae .not_found
    lea r9, [r12 + r13]
    shr r9, 1
    mov r10, r9
    shl r10, 4
    add r10, rbx                            // &enums[mid]
    mov rax, [r10 + khd.KhdEnum.value]
    cmp rax, rcx
    jb .go_right
    ja .go_left

.rewind:
    test r9, r9
    jz .scan_fwd
    lea r11, [r10 - khd.KhdEnum.SIZE]
    cmp [r11 + khd.KhdEnum.value], rcx
    jne .scan_fwd
    dec r9
    mov r10, r11
    jmp .rewind

.scan_fwd:
    cmp r9, rdx
    jae .not_found
    cmp [r10 + khd.KhdEnum.value], rcx
    jne .not_found
    test r8d, r8d
    jz .found
    mov eax, [r10 + khd.KhdEnum.gen_mask]
    test eax, r8d
    jnz .found
    inc r9
    add r10, khd.KhdEnum.SIZE
    jmp .scan_fwd

.go_right:
    lea r12, [r9 + 1]
    jmp .bsearch
.go_left:
    mov r13, r9
    jmp .bsearch

.found:
    mov rax, r10
    jmp .done
.not_found:
    xor eax, eax
.done:
    pop r13
    pop r12
    pop rbx
    ret

// khd_proto_step(rdi=base, rsi=family_id, rdx=opcode, rcx=gen_mask, r8=cur_state)
//   -> rax = KHD_PROTO_UNCONSTRAINED (0) | KHD_PROTO_OK (1) | KHD_PROTO_VIOLATION (-1)
//      rdx = next_state (when OK), first matching KhdProtocol* (when VIOLATION), or cur_state (when UNCONSTRAINED)
khd_proto_step:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12d, esi                           // family_id
    mov r13d, edx                           // opcode
    mov r14d, ecx                           // gen_mask
    mov r15d, r8d                           // cur_state

    mov esi, khd.KHD_KIND_PROTOCOL
    call khd_find_section
    test rax, rax
    jz .unconstrained
    mov r9d, [rax + khd.KhdDirEntry.count]
    test r9d, r9d
    jz .unconstrained
    mov r10d, [rax + khd.KhdDirEntry.offset]
    lea r11, [rdi + r10]                    // KhdProtocol*

    xor ebx, ebx                            // first_match_edge = 0
.loop:
    cmp [r11 + khd.KhdProtocol.family_id], r12d
    jne .next
    cmp [r11 + khd.KhdProtocol.opcode], r13d
    jne .next
    test r14d, r14d
    jz .gen_ok
    mov eax, [r11 + khd.KhdProtocol.gen_mask]
    test eax, r14d
    jz .next
.gen_ok:
    test rbx, rbx
    jnz .chk_edge
    mov rbx, r11                            // remember first matching edge for violation diagnostic
.chk_edge:
    movzx eax, word [r11 + khd.KhdProtocol.from_state]
    cmp eax, r15d
    je .matched
    // Also allow self-loop in to_state if KHD_PROTO_F_ALLOW_REPEAT is set
    test dword [r11 + khd.KhdProtocol.flags], khd.KHD_PROTO_F_ALLOW_REPEAT
    jz .next
    movzx eax, word [r11 + khd.KhdProtocol.to_state]
    cmp eax, r15d
    je .matched
.next:
    add r11, khd.KhdProtocol.SIZE
    dec r9d
    jnz .loop

    test rbx, rbx
    jz .unconstrained
    mov rax, khd.KHD_PROTO_VIOLATION
    mov rdx, rbx
    jmp .done

.matched:
    movzx edx, word [r11 + khd.KhdProtocol.to_state]
    mov eax, khd.KHD_PROTO_OK
    jmp .done

.unconstrained:
    xor eax, eax
    mov edx, r15d
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

end
end
