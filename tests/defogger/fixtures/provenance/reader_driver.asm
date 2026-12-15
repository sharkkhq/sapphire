// tests/defogger/fixtures/provenance/reader_driver.asm
// Native x86-64 test driver exercising tools/defogger/provenance/sidecar.asm:
// - valid raw + elf64-obj .defogger parsing
// - addr->range binary search, line->addrs, symbol lookup, contract lookup, expansion chains
// - malformed/truncated/corrupted/cyclic sidecar rejection

import "../../../../std/abi/elf64.asm" as elf
import "../../../../std/abi/linux.asm" as lsys
import "../../../../tools/defogger/provenance/sidecar.asm" as sidecar

bits 64
org 0x400000

ehdr:
    byte elf.ELF_MAG0, elf.ELF_MAG1, elf.ELF_MAG2, elf.ELF_MAG3
    byte elf.ELFCLASS64, elf.ELFDATA2LSB, elf.EV_CURRENT, elf.ELFOSABI_NONE
    fill 8, 0
    word elf.ET_EXEC
    word elf.EM_X86_64
    dword elf.EV_CURRENT
    qword _start
    qword phdr - ehdr
    qword 0
    dword 0
    word elf.Elf64Ehdr.SIZE
    word elf.Elf64Phdr.SIZE
    word 1
    word 0, 0, 0

phdr:
    dword elf.PT_LOAD
    dword elf.PF_R | elf.PF_X
    qword 0
    qword ehdr
    qword ehdr
    qword file_end - ehdr
    qword file_end - ehdr
    qword 0x1000

// Helper: read_whole_file(rdi=path, rsi=buf, rdx=cap) -> rax=len or <0
read_whole_file:
    push rbx
    push r12
    push r13
    mov r12, rsi
    mov r13, rdx
    // openat(AT_FDCWD, path, O_RDONLY, 0)
    mov rsi, rdi
    mov rdi, lsys.AT_FDCWD
    xor edx, edx
    xor r10d, r10d
    mov eax, lsys.SYS_OPENAT
    syscall
    test rax, rax
    js .rwf_err
    mov rbx, rax                // fd
    // read(fd, buf, cap)
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    mov eax, lsys.SYS_READ
    syscall
    push rax
    mov rdi, rbx
    mov eax, lsys.SYS_CLOSE
    syscall
    pop rax
.rwf_err:
    pop r13
    pop r12
    pop rbx
    ret

// Helper: copy_buf(rdi=dst, rsi=src, rdx=len)
copy_buf:
    xor ecx, ecx
.cb_lp:
    cmp rcx, rdx
    jae .cb_done
    mov al, byte [rsi + rcx]
    mov byte [rdi + rcx], al
    inc rcx
    jmp .cb_lp
.cb_done:
    ret

// Helper: fail(edi=code)
fail_exit:
    mov eax, lsys.SYS_EXIT_GROUP
    syscall

_start:
    // Linux x86-64 entry stack: [rsp]=argc, [rsp+8]=argv[0], [rsp+16]=argv[1] (raw.defogger), [rsp+24]=argv[2] (obj.defogger)
    mov rax, qword [rsp]
    cmp rax, 3
    jb .bad_args
    mov r14, qword [rsp + 16]   // argv[1] = raw.defogger path
    mov r15, qword [rsp + 24]   // argv[2] = obj.defogger path

    // Allocate 256 KiB RW anonymous arena via mmap
    xor edi, edi
    mov esi, 262144
    mov edx, lsys.PROT_READ | lsys.PROT_WRITE
    mov r10d, lsys.MAP_PRIVATE | lsys.MAP_ANONYMOUS
    mov r8, -1
    xor r9d, r9d
    mov eax, lsys.SYS_MMAP
    syscall
    test rax, rax
    js .oom
    mov rbp, rax
    // Arena layout:
    //   rbp + 0      : raw_buf (65536)
    //   rbp + 65536  : mut_buf (65536)
    //   rbp + 131072 : obj_buf (65536)
    //   rbp + 196608 : DefoggerView raw_view (512)
    //   rbp + 197120 : DefoggerView obj_view (512)
    //   rbp + 197632 : DefoggerView tmp_view (512)
    //   rbp + 198144 : out_addrs[32] (256)

    // 1. Read raw.defogger
    mov rdi, r14
    mov rsi, rbp
    mov edx, 65536
    call read_whole_file
    cmp rax, 80
    jl .fail_read_raw
    mov r12, rax                // raw_len

    // 2. Parse valid raw.defogger
    lea rdi, [rbp + 196608]
    mov rsi, rbp
    mov rdx, r12
    call sidecar.parse
    test rax, rax
    jnz .fail_parse_raw

    // 3. addr_to_range binary search: 0x400000 must hit, 0x3FFFFF must return 0
    lea rdi, [rbp + 196608]
    xor esi, esi
    mov edx, 0x400000
    call sidecar.addr_to_range
    test rax, rax
    jz .fail_atr_hit
    cmp dword [rax + sidecar.RNG_FILE_ID], 0
    jne .fail_atr_fid

    lea rdi, [rbp + 196608]
    xor esi, esi
    mov edx, 0x3FFFFF
    call sidecar.addr_to_range
    test rax, rax
    jnz .fail_atr_miss

    // 4. find_sym_by_name("lib.add_scaled") & contract_by_sym
    lea rdi, [rbp + 196608]
    lea rsi, [s_add_scaled]
    call sidecar.find_sym_by_name
    test rax, rax
    jz .fail_sym_find
    mov rbx, rax                // Symbol* for lib.add_scaled

    // Verify find_sym_by_addr(0, sym.addr) returns lib.add_scaled
    lea rdi, [rbp + 196608]
    xor esi, esi
    mov rdx, qword [rbx + sidecar.SYM_ADDR]
    call sidecar.find_sym_by_addr
    cmp rax, rbx
    jne .fail_sym_addr

    // Verify contract_by_sym matches add_scaled contract:
    // inputs rdi(7), rsi(6) -> 0xC0; outputs rax(0) -> 0x1; clobbers rcx(1), flags(bit0)
    lea rdi, [rbp + 196608]
    mov rsi, rbx
    call sidecar.contract_by_sym
    test rax, rax
    jz .fail_ct_sym
    cmp qword [rax + sidecar.CT_IN_GP], 0xC0
    jne .fail_ct_in
    cmp qword [rax + sidecar.CT_OUT_GP], 0x1
    jne .fail_ct_out
    cmp qword [rax + sidecar.CT_CLOB_GP], 0x2
    jne .fail_ct_clob
    // flags: CLOB_FLAGS(1) | HAS_SMAX(2) | HAS_SNET(4) = 7
    cmp dword [rax + sidecar.CT_FLAGS], 7
    jne .fail_ct_flg

    // Also verify contract_by_name("lib.add_scaled") returns same pointer
    mov r13, rax
    lea rdi, [rbp + 196608]
    lea rsi, [s_add_scaled]
    call sidecar.contract_by_name
    cmp rax, r13
    jne .fail_ct_name

    // Verify pruned symbol "lib.unused_fn" is NOT in SYMBOLS
    lea rdi, [rbp + 196608]
    lea rsi, [s_unused_fn]
    call sidecar.find_sym_by_name
    test rax, rax
    jnz .fail_gc_sym

    // 5. line_to_addrs: file_id=0, line=9 ("mov rbx, rdi") must return >= 1 addr
    lea rdi, [rbp + 196608]
    xor esi, esi
    mov edx, 9
    lea rcx, [rbp + 198144]
    mov r8d, 32
    call sidecar.line_to_addrs
    test rax, rax
    jz .fail_lta

    // 6. expansion_get: walk parent chain from first range's exp_id to 0
    lea rdi, [rbp + 196608]
    xor esi, esi
    mov edx, 0x400000
    call sidecar.addr_to_range
    mov esi, dword [rax + sidecar.RNG_EXP_ID]
    test esi, esi
    jz .fail_exp_zero           // entry starts inside `frame`, so exp_id must be > 0!
    lea rdi, [rbp + 196608]
    call sidecar.expansion_get
    test rax, rax
    jz .fail_exp_get

    // 7. Read & parse obj.defogger (ELF64-obj)
    mov rdi, r15
    lea rsi, [rbp + 131072]
    mov edx, 65536
    call read_whole_file
    cmp rax, 80
    jl .fail_read_obj
    mov r13, rax                // obj_len

    lea rdi, [rbp + 197120]
    lea rsi, [rbp + 131072]
    mov rdx, r13
    call sidecar.parse
    test rax, rax
    jnz .fail_parse_obj
    cmp byte [rbp + 197120 + sidecar.DefoggerView.out_fmt], 1
    jne .fail_obj_fmt
    cmp qword [rbp + 197120 + sidecar.DefoggerView.secs_cnt], 0
    je .fail_obj_secs
    // addr_to_range(sec=1, addr=0) must hit .text
    lea rdi, [rbp + 197120]
    mov esi, 1
    xor edx, edx
    call sidecar.addr_to_range
    test rax, rax
    jz .fail_obj_atr

    // 8. Negative tests: malformed / truncated / corrupted sidecars MUST be rejected!
    // 8a. Truncated header (len = 40) -> DFG_ERR_TRUNC
    lea rdi, [rbp + 197632]
    mov rsi, rbp
    mov edx, 40
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_TRUNC
    jne .fail_neg_trunc1

    // 8b. Truncated payload (len = raw_len - 1) -> DFG_ERR_TRUNC
    lea rdi, [rbp + 197632]
    mov rsi, rbp
    lea rdx, [r12 - 1]
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_TRUNC
    jne .fail_neg_trunc2

    // 8c. Bad magic -> DFG_ERR_MAGIC
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov dword [rbp + 65536], 0x21444142
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_MAGIC
    jne .fail_neg_magic

    // 8d. Bad version -> DFG_ERR_MAGIC
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov word [rbp + 65536 + sidecar.HDR_VERSION], 99
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_MAGIC
    jne .fail_neg_ver

    // 8e. Out-of-bounds directory entry size -> DFG_ERR_DIR
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov qword [rbp + 65536 + sidecar.DFG_HDR_SIZE + sidecar.DIR_SIZE], 0x1000000
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_DIR
    jne .fail_neg_dir

    // 8f. Duplicate directory kind (set dir[1].kind = dir[0].kind) -> DFG_ERR_DIR
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov dword [rbp + 65536 + sidecar.DFG_HDR_SIZE + sidecar.DFG_DIR_SIZE + sidecar.DIR_KIND], 1
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_DIR
    jne .fail_neg_dup

    // 8g. Cyclic expansion (exp[1].parent = 1) -> DFG_ERR_EXPANSION
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov rax, qword [rbp + 196608 + sidecar.DefoggerView.exps_ptr]
    sub rax, rbp                // offset of EXPANSIONS table
    lea rcx, [rbp + 65536 + rax]
    mov dword [rcx + sidecar.DFG_EXP_SZ + sidecar.EXP_PARENT], 1
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_EXPANSION
    jne .fail_neg_exp

    // 8h. Range gap (ranges[0].size -= 1) -> DFG_ERR_RANGES
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov rax, qword [rbp + 196608 + sidecar.DefoggerView.ranges_ptr]
    sub rax, rbp
    lea rcx, [rbp + 65536 + rax]
    sub dword [rcx + sidecar.RNG_SIZE], 1
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_RANGES
    jne .fail_neg_rng

    // 8i. Non-NUL-terminated STRINGS -> DFG_ERR_STRINGS
    lea rdi, [rbp + 65536]
    mov rsi, rbp
    mov rdx, r12
    call copy_buf
    mov rax, qword [rbp + 196608 + sidecar.DefoggerView.strings_ptr]
    sub rax, rbp
    add rax, qword [rbp + 196608 + sidecar.DefoggerView.strings_size]
    mov byte [rbp + rax + 65535], 'X'
    lea rdi, [rbp + 197632]
    lea rsi, [rbp + 65536]
    mov rdx, r12
    call sidecar.parse
    cmp rax, sidecar.DFG_ERR_STRINGS
    jne .fail_neg_str

    // ALL CHECKS PASSED!
    xor edi, edi
    jmp fail_exit

.bad_args:
    mov edi, 2
    jmp fail_exit
.oom:
    mov edi, 3
    jmp fail_exit
.fail_read_raw:
    mov edi, 4
    jmp fail_exit
.fail_parse_raw:
    mov edi, 5
    jmp fail_exit
.fail_atr_hit:
    mov edi, 6
    jmp fail_exit
.fail_atr_fid:
    mov edi, 7
    jmp fail_exit
.fail_atr_miss:
    mov edi, 8
    jmp fail_exit
.fail_sym_find:
    mov edi, 9
    jmp fail_exit
.fail_sym_addr:
    mov edi, 10
    jmp fail_exit
.fail_ct_sym:
    mov edi, 11
    jmp fail_exit
.fail_ct_in:
    mov edi, 12
    jmp fail_exit
.fail_ct_out:
    mov edi, 13
    jmp fail_exit
.fail_ct_clob:
    mov edi, 14
    jmp fail_exit
.fail_ct_flg:
    mov edi, 15
    jmp fail_exit
.fail_ct_name:
    mov edi, 16
    jmp fail_exit
.fail_gc_sym:
    mov edi, 17
    jmp fail_exit
.fail_lta:
    mov edi, 18
    jmp fail_exit
.fail_exp_zero:
    mov edi, 19
    jmp fail_exit
.fail_exp_get:
    mov edi, 20
    jmp fail_exit
.fail_read_obj:
    mov edi, 21
    jmp fail_exit
.fail_parse_obj:
    mov edi, 22
    jmp fail_exit
.fail_obj_fmt:
    mov edi, 23
    jmp fail_exit
.fail_obj_secs:
    mov edi, 24
    jmp fail_exit
.fail_obj_atr:
    mov edi, 25
    jmp fail_exit
.fail_neg_trunc1:
    mov edi, 30
    jmp fail_exit
.fail_neg_trunc2:
    mov edi, 31
    jmp fail_exit
.fail_neg_magic:
    mov edi, 32
    jmp fail_exit
.fail_neg_ver:
    mov edi, 33
    jmp fail_exit
.fail_neg_dir:
    mov edi, 34
    jmp fail_exit
.fail_neg_dup:
    mov edi, 35
    jmp fail_exit
.fail_neg_exp:
    mov edi, 36
    jmp fail_exit
.fail_neg_rng:
    mov edi, 37
    jmp fail_exit
.fail_neg_str:
    mov edi, 38
    jmp fail_exit

s_add_scaled: byte "lib.add_scaled", 0
s_unused_fn:  byte "lib.unused_fn", 0

align 16
emit sidecar.text

align 8
file_end:
