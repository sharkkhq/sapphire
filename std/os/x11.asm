// std/os/x11.asm — Layer 2: Zero-Dependency Native X11 Wire-Protocol Client (x86-64)
// Dependencies: Layer 0 (abi/linux, abi/wayland, abi/x11), Layer 1 (mem), Layer 2 (os/linux text+ipc).
// ZERO libX11, ZERO libxcb, ZERO libc, ZERO hidden globals (caller owns X11Window & LinuxInput).
// Speaks raw AF_UNIX X11 binary wire protocol (/tmp/.X11-unix/X<N> + MIT-MAGIC-COOKIE-1 .Xauthority),
// CreateWindow, CreateGC, WM_NAME/WM_CLASS/WM_DELETE_WINDOW, PutImage ZPixmap, and input events!
// All routines are contract-verified by kyogre advise --contracts.

if_arch x86_64
bits 64

import "../abi/linux.asm" as sys
import "../abi/wayland.asm" as wl
import "../abi/x11.asm" as x11p
import "../mem.asm" as mem
import "linux.asm" as linux

X11_STRIP_BUF_BYTES = 16384     // 16 KiB strip buffer for PutImage RGBA->XRGB swizzle

// Caller-owned X11 window state (16480 bytes: 96B header + 16384B PutImage strip buffer)
struct X11Window
    fd:          i32            // +0   X11 AF_UNIX socket fd (-1 if closed)
    root_depth:  u32            // +4   root screen depth (24 or 32)
    root_win:    u32            // +8   root window XID
    root_visual: u32            // +12  root visual ID
    wid:         u32            // +16  our window XID
    gc:          u32            // +20  our GC XID
    wm_proto:    u32            // +24  WM_PROTOCOLS atom
    wm_delete:   u32            // +28  WM_DELETE_WINDOW atom
    input_ptr:   u64            // +32  pointer to caller-owned wl.LinuxInput
    width:       u32            // +40
    height:      u32            // +44
    seq:         u32            // +48  request sequence counter
    rx_len:      u32            // +52  buffered unread event bytes (0..31)
    app_id_ptr:  u64            // +56  optional cstr WM_CLASS (set via x11_set_app_id before x11_open; default "kyogre")
    rx_ev:       u8[32]         // +64..95 partial 32B event accumulator
    strip_buf:   u8[X11_STRIP_BUF_BYTES] // +96..16479
end
assert X11Window.SIZE == 16480
assert X11Window.strip_buf == 96

// ============================================================================
// Machine-Checkable Contracts (x86-64 SysV AMD64)
// ============================================================================

contract x11_env_lookup
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rdi, r8, r9, flags
    stack_max 0
    stack_net 0
end

contract x11_read_exact
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 48
    stack_net 0
end

contract x11_intern_atom
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 192
    stack_net 0
end

contract x11_load_xauth
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 4416
    stack_net 0
end

contract x11_open
    inputs    rdi, rsi, rdx, rcx, r8, r9
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 17152
    stack_net 0
end

contract x11_poll
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 96
    stack_net 0
end

contract x11_present_xrgb32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract x11_present_rgba32
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 112
    stack_net 0
end

contract x11_close
    inputs    rdi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 64
    stack_net 0
end

contract x11_resize
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  flags
    stack_max 0
    stack_net 0
end

// ============================================================================
// Implementation
// ============================================================================

region text, align=16

// x11_env_lookup(rdi=char** envp, rsi=key_with_eq_cstr) -> rax=val_cstr or 0
x11_env_lookup:
    test rdi, rdi
    jz .nf
    test rsi, rsi
    jz .nf
.elp:
    mov r8, [rdi]
    test r8, r8
    jz .nf
    mov r9, rsi
    mov rdx, r8
.clp:
    mov al, [r9]
    test al, al
    jz .hit
    mov cl, [rdx]
    cmp al, cl
    jne .nx
    add r9, 1
    add rdx, 1
    jmp .clp
.hit:
    mov rax, rdx
    ret
.nx:
    add rdi, 8
    jmp .elp
.nf:
    xor eax, eax
    ret

// x11_read_exact(edi=fd, rsi=buf, rdx=len) -> rax=0 ok / -err
x11_read_exact:
    frame save rbx, r12, r13, align 16
        mov ebx, edi
        mov r12, rsi
        mov r13, rdx
    .lp:
        test r13, r13
        jz .ok
        mov edi, ebx
        mov rsi, r12
        mov rdx, r13
        call linux.read
        test rax, rax
        jg .adv
        jz .eof
        cmp rax, -sys.EINTR
        je .lp
        jmp .done
    .adv:
        add r12, rax
        sub r13, rax
        jmp .lp
    .eof:
        mov rax, -sys.EPIPE
        jmp .done
    .ok:
        xor eax, eax
    .done:
    end
    ret

// x11_intern_atom(edi=fd, rsi=name_cstr, edx=name_len) -> rax=atom_id (0 on error)
x11_intern_atom:
    frame save rbx, r12, locals(tx: u8[80], rx: u8[32]), align 16
        mov ebx, edi
        mov r12d, edx
        cmp r12d, 64
        ja .zero

        // Header (8B): opcode=16, only_if_exists=0, req_len_dwords=(8+padded)/4, name_len, pad=0
        lea eax, [r12d + 3]
        and eax, -4
        lea ecx, [eax + 8]          // total bytes
        mov edx, ecx
        shr edx, 2                  // dwords
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_INTERN_ATOM
        mov byte [rsp + frame.tx + 1], 0
        mov [rsp + frame.tx + 2], dx
        mov [rsp + frame.tx + 4], r12w
        mov word [rsp + frame.tx + 6], 0

        // Copy name + zero pad
        xor r8d, r8d
    .cp:
        cmp r8d, r12d
        jae .pad
        mov r9b, [rsi + r8]
        mov [rsp + frame.tx + 8 + r8], r9b
        add r8d, 1
        jmp .cp
    .pad:
        cmp r8d, eax
        jae .send
        mov byte [rsp + frame.tx + 8 + r8], 0
        add r8d, 1
        jmp .pad
    .send:
        mov edi, ebx
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .zero

        // Read 32B reply (skip any interleaved events until reply byte == 1)
    .rd_lp:
        mov edi, ebx
        lea rsi, [rsp + frame.rx]
        mov edx, 32
        call x11_read_exact
        test rax, rax
        jnz .zero
        movzx eax, byte [rsp + frame.rx + 0]
        cmp eax, 1                  // Reply
        je .got_reply
        test eax, eax               // Error
        jz .zero
        jmp .rd_lp
    .got_reply:
        mov eax, [rsp + frame.rx + 8]
        jmp .done
    .zero:
        xor eax, eax
    .done:
    end
    ret

// x11_load_xauth(rdi=envp, rsi=disp_num_cstr, rdx=disp_num_len, rcx=out_cookie16) -> rax=16 if found / 0 if none
// Reads MIT-MAGIC-COOKIE-1 (16 bytes) from $XAUTHORITY or $HOME/.Xauthority if present.
x11_load_xauth:
    frame save rbx, r12, r13, r14, r15, locals(path: u8[256], buf: u8[4096]), align 16
        mov rbx, rdi                // envp
        mov r12, rsi                // disp_num_cstr
        mov r13d, edx               // disp_num_len
        mov r14, rcx                // out_cookie16

        // Try $XAUTHORITY first, else $HOME/.Xauthority
        mov rdi, rbx
        lea rsi, [rel .s_env_xauth]
        call x11_env_lookup
        test rax, rax
        jnz .open_path

        mov rdi, rbx
        lea rsi, [rel .s_env_home]
        call x11_env_lookup
        test rax, rax
        jz .none
        lea r8, [rsp + frame.path]
        xor ecx, ecx
    .cp_home:
        mov dl, [rax + rcx]
        test dl, dl
        jz .add_xa
        cmp ecx, 230
        jae .none
        mov [r8 + rcx], dl
        add ecx, 1
        jmp .cp_home
    .add_xa:
        lea rsi, [rel .s_dot_xauth]
        xor edx, edx
    .cp_xa:
        mov r9b, [rsi + rdx]
        mov [r8 + rcx], r9b
        add ecx, 1
        add edx, 1
        test r9b, r9b
        jnz .cp_xa
        lea rax, [rsp + frame.path]

    .open_path:
        mov edi, sys.AT_FDCWD
        mov rsi, rax
        mov edx, sys.O_RDONLY | sys.O_CLOEXEC
        xor ecx, ecx
        call linux.openat
        cmp rax, 0
        jl .none
        mov r15d, eax               // fd

        mov edi, r15d
        lea rsi, [rsp + frame.buf]
        mov edx, 4096
        call linux.read
        mov ebx, eax                // bytes read
        mov edi, r15d
        call linux.close
        cmp ebx, 32
        jl .none

        // Parse .Xauthority big-endian records: family(2), alen(2), addr, nlen(2), num, mlen(2), name, dlen(2), data
        xor r8d, r8d                // pos
    .rec_lp:
        lea eax, [r8d + 4]
        cmp eax, ebx
        ja .none
        // Skip family (2B) + addr (be16 len)
        movzx eax, byte [rsp + frame.buf + r8 + 2]
        shl eax, 8
        movzx ecx, byte [rsp + frame.buf + r8 + 3]
        or eax, ecx                 // alen
        lea r8d, [r8d + 4 + eax]
        lea eax, [r8d + 2]
        cmp eax, ebx
        ja .none
        // num_len (be16)
        movzx eax, byte [rsp + frame.buf + r8 + 0]
        shl eax, 8
        movzx ecx, byte [rsp + frame.buf + r8 + 1]
        or eax, ecx                 // nlen
        lea r9d, [r8d + 2]          // num offset
        lea r8d, [r9d + eax]
        lea ecx, [r8d + 2]
        cmp ecx, ebx
        ja .none
        // Check num matches disp_num OR nlen == 0 (wildcard)
        xor r15d, r15d              // num_ok = 0
        test eax, eax
        jz .num_ok
        cmp eax, r13d
        jne .read_name
        lea rdi, [rsp + frame.buf]
        add rdi, r9
        mov rsi, r12
        mov edx, r13d
        push r8
        call mem.eq
        pop r8
        test rax, rax
        jz .read_name
    .num_ok:
        mov r15d, 1
    .read_name:
        // name_len (be16)
        movzx eax, byte [rsp + frame.buf + r8 + 0]
        shl eax, 8
        movzx ecx, byte [rsp + frame.buf + r8 + 1]
        or eax, ecx                 // mlen
        lea r9d, [r8d + 2]          // name offset
        lea r8d, [r9d + eax]
        lea ecx, [r8d + 2]
        cmp ecx, ebx
        ja .none
        // data_len (be16)
        movzx ecx, byte [rsp + frame.buf + r8 + 0]
        shl ecx, 8
        movzx edx, byte [rsp + frame.buf + r8 + 1]
        or ecx, edx                 // dlen
        lea r10d, [r8d + 2]         // data offset
        lea r8d, [r10d + ecx]
        cmp r8d, ebx
        ja .none
        // Accept MIT-MAGIC-COOKIE-1 (18B) with 16-byte cookie when num matched!
        test r15d, r15d
        jz .rec_lp
        cmp eax, 18
        jne .rec_lp
        cmp ecx, 16
        jne .rec_lp
        lea rdi, [rsp + frame.buf]
        add rdi, r9
        lea rsi, [rel x11_s_mit]
        mov edx, 18
        push r8
        push r10
        call mem.eq
        pop r10
        pop r8
        test rax, rax
        jz .rec_lp
        // Copy 16-byte cookie into out_cookie16
        lea rsi, [rsp + frame.buf]
        add rsi, r10
        mov rax, [rsi + 0]
        mov [r14 + 0], rax
        mov rax, [rsi + 8]
        mov [r14 + 8], rax
        mov eax, 16
        jmp .done
    .none:
        xor eax, eax
    .done:
    end
    ret

.s_env_xauth: byte "XAUTHORITY=", 0
.s_env_home:  byte "HOME=", 0
.s_dot_xauth: byte "/.Xauthority", 0
x11_s_mit:    byte "MIT-MAGIC-COOKIE-1", 0

// x11_open(rdi=X11Window*, rsi=LinuxInput*, rdx=envp, ecx=width, r8d=height, r9=title_cstr) -> rax=0 ok / -err
x11_open:
    frame save rbx, r12, r13, r14, r15, locals(sa: sys.SockAddrUn, cookie: u8[16], disp_num: u8[16], tx: u8[256], setup: u8[12288]), align 16
        test rdi, rdi
        jz .bad
        test rdx, rdx
        jz .bad
        test ecx, ecx
        jz .bad
        test r8d, r8d
        jz .bad
        mov rbx, rdi                // X11Window*
        mov r12, rsi                // LinuxInput*
        mov r13, rdx                // envp
        mov r14d, ecx               // width
        mov r15d, r8d               // height
        mov [rsp + frame.tx + 240], r9 // stash title_cstr
        mov rax, [rbx + X11Window.app_id_ptr]
        mov [rsp + frame.tx + 248], rax // preserve optional pre-open app_id_ptr across mem.zero

        mov rdi, rbx
        mov esi, X11Window.SIZE
        call mem.zero
        mov rax, [rsp + frame.tx + 248]
        mov [rbx + X11Window.app_id_ptr], rax
        mov dword [rbx + X11Window.fd], -1
        mov [rbx + X11Window.input_ptr], r12
        mov [rbx + X11Window.width], r14d
        mov [rbx + X11Window.height], r15d
        test r12, r12
        jz .no_inp_z
        mov rdi, r12
        mov esi, wl.LinuxInput.SIZE
        call mem.zero
        mov [r12 + wl.LinuxInput.client_w], r14d
        mov [r12 + wl.LinuxInput.client_h], r15d
    .no_inp_z:

        // 1. Parse DISPLAY from envp (find ':' then digits -> disp_num)
        mov rdi, r13
        lea rsi, [rel .s_env_disp]
        call x11_env_lookup
        test rax, rax
        jz .no_disp
    .find_colon:
        mov cl, [rax]
        test cl, cl
        jz .no_disp
        add rax, 1
        cmp cl, ':'
        jne .find_colon
        xor ecx, ecx                // disp_num_len
    .cp_num:
        mov dl, [rax + rcx]
        cmp dl, '0'
        jb .got_num
        cmp dl, '9'
        ja .got_num
        cmp ecx, 10
        jae .got_num
        mov [rsp + frame.disp_num + rcx], dl
        add ecx, 1
        jmp .cp_num
    .got_num:
        test ecx, ecx
        jz .no_disp
        mov byte [rsp + frame.disp_num + rcx], 0
        mov r12d, ecx               // disp_num_len

        // 2. Connect AF_UNIX /tmp/.X11-unix/X<disp_num>
        lea rdi, [rsp + frame.sa]
        mov esi, sys.SockAddrUn.SIZE
        call mem.zero
        mov word [rsp + frame.sa + sys.SockAddrUn.sun_family], sys.AF_UNIX
        lea rdi, [rsp + frame.sa + sys.SockAddrUn.sun_path]
        lea rsi, [rel .s_x11_pfx]
        mov edx, 16                 // "/tmp/.X11-unix/X" (16 bytes)
        call mem.copy
        lea rdi, [rsp + frame.sa + sys.SockAddrUn.sun_path + 16]
        lea rsi, [rsp + frame.disp_num]
        mov edx, r12d
        call mem.copy
        mov byte [rsp + frame.sa + sys.SockAddrUn.sun_path + 16 + r12], 0

        mov edi, sys.AF_UNIX
        mov esi, sys.SOCK_STREAM | sys.SOCK_CLOEXEC
        xor edx, edx
        call linux.socket
        test rax, rax
        jl .done
        mov [rbx + X11Window.fd], eax

        mov edi, eax
        lea rsi, [rsp + frame.sa]
        lea edx, [r12d + 19]        // 2 + 16 + disp_num_len + 1
        call linux.connect
        test rax, rax
        jl .fail_close

        // 3. Load optional MIT-MAGIC-COOKIE-1 and send X11 Connection Setup
        mov rdi, r13
        lea rsi, [rsp + frame.disp_num]
        mov edx, r12d
        lea rcx, [rsp + frame.cookie]
        call x11_load_xauth
        mov r12d, eax               // 16 if cookie found, 0 if none

        lea rdi, [rsp + frame.tx]
        mov esi, 64
        call mem.zero
        mov byte [rsp + frame.tx + 0], 'l' // little-endian
        mov word [rsp + frame.tx + 2], 11  // major = 11
        mov word [rsp + frame.tx + 4], 0   // minor = 0
        mov edx, 12                 // total setup bytes
        test r12d, r12d
        jz .send_setup
        mov word [rsp + frame.tx + 6], 18  // len("MIT-MAGIC-COOKIE-1")
        mov word [rsp + frame.tx + 8], 16  // cookie bytes
        lea rdi, [rsp + frame.tx + 12]
        lea rsi, [rel x11_s_mit]
        mov edx, 18
        call mem.copy               // padded to 20B (12..31)
        mov rax, [rsp + frame.cookie + 0]
        mov [rsp + frame.tx + 32], rax
        mov rax, [rsp + frame.cookie + 8]
        mov [rsp + frame.tx + 40], rax
        mov edx, 48                 // 12 + 20 + 16
    .send_setup:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .fail_close

        // 4. Read 8-byte Setup Reply header + payload
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.setup]
        mov edx, 8
        call x11_read_exact
        test rax, rax
        jnz .fail_close
        cmp byte [rsp + frame.setup + 0], 1 // Success
        jne .fail_io
        movzx r12d, word [rsp + frame.setup + 6]
        shl r12d, 2                 // extra_bytes = dwords * 4
        cmp r12d, 12280
        ja .fail_io
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.setup + 8]
        mov edx, r12d
        call x11_read_exact
        test rax, rax
        jnz .fail_close

        // Parse resource_id_base (+12), vendor_len (+24), num_formats (+29)
        // Note: setup[0..7] is header, so body offsets are +8 from RFC!
        // Body[+4]=rid_base -> setup+12; Body[+16]=vlen -> setup+24; Body[+21]=nfmt -> setup+29; Body[+32]=vendor -> setup+40
        mov eax, [rsp + frame.setup + 12]
        lea ecx, [eax + 1]
        mov [rbx + X11Window.wid], ecx
        lea ecx, [eax + 2]
        mov [rbx + X11Window.gc], ecx

        movzx eax, word [rsp + frame.setup + 24] // vendor_len
        add eax, 3
        and eax, -4
        movzx ecx, byte [rsp + frame.setup + 29] // num_formats
        shl ecx, 3                  // formats * 8
        lea r8d, [eax + ecx + 40]   // offset of first SCREEN inside setup[]
        lea eax, [r8d + 40]
        cmp eax, 12288
        ja .fail_io
        mov eax, [rsp + frame.setup + r8 + 0]
        mov [rbx + X11Window.root_win], eax
        mov eax, [rsp + frame.setup + r8 + 32]
        mov [rbx + X11Window.root_visual], eax
        movzx eax, byte [rsp + frame.setup + r8 + 38]
        mov [rbx + X11Window.root_depth], eax

        // 5. CreateWindow (40B = 10 dwords: 32B header + 2 value dwords) + CreateGC (16B = 4 dwords)
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CREATE_WINDOW
        mov al, [rbx + X11Window.root_depth]
        mov [rsp + frame.tx + 1], al
        mov word [rsp + frame.tx + 2], 10
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], eax
        mov eax, [rbx + X11Window.root_win]
        mov [rsp + frame.tx + 8], eax
        mov word [rsp + frame.tx + 12], 0  // x
        mov word [rsp + frame.tx + 14], 0  // y
        mov [rsp + frame.tx + 16], r14w    // width
        mov [rsp + frame.tx + 18], r15w    // height
        mov word [rsp + frame.tx + 20], 0  // border_width
        mov word [rsp + frame.tx + 22], x11p.X11_CLASS_INPUT_OUTPUT
        mov eax, [rbx + X11Window.root_visual]
        mov [rsp + frame.tx + 24], eax
        mov dword [rsp + frame.tx + 28], x11p.X11_CW_BACK_PIXEL | x11p.X11_CW_EVENT_MASK
        mov dword [rsp + frame.tx + 32], 0x0010141e
        mov dword [rsp + frame.tx + 36], x11p.X11_DEFAULT_EVENT_MASK

        // CreateGC (16B at tx+40)
        mov byte [rsp + frame.tx + 40], x11p.X11_REQ_CREATE_GC
        mov byte [rsp + frame.tx + 41], 0
        mov word [rsp + frame.tx + 42], 4
        mov eax, [rbx + X11Window.gc]
        mov [rsp + frame.tx + 44], eax
        mov eax, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 48], eax
        mov dword [rsp + frame.tx + 52], 0

        // Send CreateWindow + CreateGC (56B)
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 56
        call linux.write_all
        test rax, rax
        jl .fail_close

        // ChangeProperty WM_CLASS = "<app_id>\0<app_id>\0" (custom app_id_ptr or default "kyogre")
        mov rsi, [rbx + X11Window.app_id_ptr]
        test rsi, rsi
        jnz .got_cls
        lea rsi, [rel .s_wm_class]
    .got_cls:
        xor r12d, r12d
    .clen:
        cmp byte [rsi + r12], 0
        je .got_clen
        add r12d, 1
        cmp r12d, 56
        jb .clen
    .got_clen:
        lea r8d, [r12d + 1]         // single string + NUL
        lea r9d, [r8d + r8d]        // total payload = 2 * (len + 1)
        lea eax, [r9d + 3]
        and eax, -4                 // padded payload
        lea ecx, [eax + 24]         // total request bytes
        mov edx, ecx
        shr edx, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov [rsp + frame.tx + 2], dx
        mov r10d, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], r10d
        mov dword [rsp + frame.tx + 8], x11p.X11_ATOM_WM_CLASS
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_STRING
        mov byte [rsp + frame.tx + 16], 8
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov [rsp + frame.tx + 20], r9d
        xor r10d, r10d
    .ccp:
        cmp r10d, r12d
        jae .cnul
        mov r11b, [rsi + r10]
        mov [rsp + frame.tx + 24 + r10], r11b
        lea edx, [r10d + r8d]
        mov [rsp + frame.tx + 24 + rdx], r11b
        add r10d, 1
        jmp .ccp
    .cnul:
        mov byte [rsp + frame.tx + 24 + r12], 0
        lea edx, [r12d + r8d]
        mov byte [rsp + frame.tx + 24 + rdx], 0
        mov r10d, r9d
    .cpad:
        cmp r10d, eax
        jae .csend
        mov byte [rsp + frame.tx + 24 + r10], 0
        add r10d, 1
        jmp .cpad
    .csend:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .fail_close

        // 6. Optional ChangeProperty WM_NAME = title_cstr
        mov rsi, [rsp + frame.tx + 240]
        test rsi, rsi
        jz .do_atoms
        xor r12d, r12d
    .tlen:
        cmp byte [rsi + r12], 0
        je .got_tlen
        add r12d, 1
        cmp r12d, 120
        jb .tlen
    .got_tlen:
        test r12d, r12d
        jz .do_atoms
        lea eax, [r12d + 3]
        and eax, -4                 // padded len
        lea ecx, [eax + 24]         // total bytes
        mov edx, ecx
        shr edx, 2
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov [rsp + frame.tx + 2], dx
        mov r8d, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], r8d
        mov dword [rsp + frame.tx + 8], x11p.X11_ATOM_WM_NAME
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_STRING
        mov byte [rsp + frame.tx + 16], 8
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov [rsp + frame.tx + 20], r12d
        xor r8d, r8d
    .tcp:
        cmp r8d, r12d
        jae .tpad
        mov r9b, [rsi + r8]
        mov [rsp + frame.tx + 24 + r8], r9b
        add r8d, 1
        jmp .tcp
    .tpad:
        cmp r8d, eax
        jae .tsend
        mov byte [rsp + frame.tx + 24 + r8], 0
        add r8d, 1
        jmp .tpad
    .tsend:
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, ecx
        call linux.write_all
        test rax, rax
        jl .fail_close

    .do_atoms:
        // 7. Intern WM_PROTOCOLS & WM_DELETE_WINDOW, attach WM_DELETE_WINDOW, and MapWindow!
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_wm_proto]
        mov edx, 12
        call x11_intern_atom
        mov [rbx + X11Window.wm_proto], eax

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_wm_del]
        mov edx, 16
        call x11_intern_atom
        mov [rbx + X11Window.wm_delete], eax

        // 7b. Set EWMH _NET_WM_WINDOW_TYPE = [_NET_WM_WINDOW_TYPE_NORMAL] so docks/compositors treat as normal app
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_wtype]
        mov edx, 19
        call x11_intern_atom
        mov r12d, eax
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rel .s_net_wnorm]
        mov edx, 26
        call x11_intern_atom
        test r12d, r12d
        jz .do_map
        test eax, eax
        jz .do_map
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 7
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov [rsp + frame.tx + 8], r12d
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_ATOM
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 1
        mov [rsp + frame.tx + 24], eax
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        mov edx, 28
        call linux.write_all
        test rax, rax
        jl .fail_close

    .do_map:
        xor edx, edx
        cmp dword [rbx + X11Window.wm_proto], 0
        je .map_win
        mov eax, [rbx + X11Window.wm_delete]
        test eax, eax
        jz .map_win
        // ChangeProperty WM_PROTOCOLS = [wm_delete] (28B = 7 dwords)
        mov byte [rsp + frame.tx + 0], x11p.X11_REQ_CHANGE_PROPERTY
        mov byte [rsp + frame.tx + 1], x11p.X11_PROP_MODE_REPLACE
        mov word [rsp + frame.tx + 2], 7
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + 4], ecx
        mov ecx, [rbx + X11Window.wm_proto]
        mov [rsp + frame.tx + 8], ecx
        mov dword [rsp + frame.tx + 12], x11p.X11_ATOM_ATOM
        mov byte [rsp + frame.tx + 16], 32
        mov byte [rsp + frame.tx + 17], 0
        mov word [rsp + frame.tx + 18], 0
        mov dword [rsp + frame.tx + 20], 1
        mov [rsp + frame.tx + 24], eax
        mov edx, 28
    .map_win:
        // MapWindow (8B = 2 dwords)
        mov byte [rsp + frame.tx + rdx + 0], x11p.X11_REQ_MAP_WINDOW
        mov byte [rsp + frame.tx + rdx + 1], 0
        mov word [rsp + frame.tx + rdx + 2], 2
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.tx + rdx + 4], ecx
        add edx, 8
        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.tx]
        call linux.write_all
        test rax, rax
        jl .fail_close

        xor eax, eax
        jmp .done

    .fail_io:
        mov rax, -sys.EIO
    .fail_close:
        mov r12, rax
        mov rdi, rbx
        call x11_close
        mov rax, r12
        jmp .done
    .no_disp:
        mov rax, -sys.ENOENT
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

.s_env_disp: byte "DISPLAY=", 0
.s_x11_pfx:  byte "/tmp/.X11-unix/X"
.s_wm_class: byte "kyogre", 0, "kyogre", 0, 0, 0
.s_wm_proto:  byte "WM_PROTOCOLS", 0
.s_wm_del:    byte "WM_DELETE_WINDOW", 0
.s_net_wtype: byte "_NET_WM_WINDOW_TYPE", 0
.s_net_wnorm: byte "_NET_WM_WINDOW_TYPE_NORMAL", 0

// x11_poll(rdi=X11Window*, esi=timeout_ms) -> rax=0 ok / -err
x11_poll:
    frame save rbx, r12, locals(pfd: sys.PollFd), align 16
        test rdi, rdi
        jz .bad
        mov rbx, rdi
        mov r12d, esi
        mov eax, [rbx + X11Window.fd]
        cmp eax, 0
        jl .bad

    .poll_once:
        mov eax, [rbx + X11Window.fd]
        mov [rsp + frame.pfd + sys.PollFd.fd], eax
        mov word [rsp + frame.pfd + sys.PollFd.events], sys.POLLIN
        mov word [rsp + frame.pfd + sys.PollFd.revents], 0
        lea rdi, [rsp + frame.pfd]
        mov esi, 1
        mov edx, r12d
        call linux.poll
        test rax, rax
        jl .poll_err
        jz .ok
        test word [rsp + frame.pfd + sys.PollFd.revents], sys.POLLERR | sys.POLLHUP
        jnz .hup

        // Read remaining bytes of next 32-byte X11 event
        mov eax, [rbx + X11Window.rx_len]
        mov edx, 32
        sub edx, eax
        lea rsi, [rbx + X11Window.rx_ev]
        add rsi, rax
        mov edi, [rbx + X11Window.fd]
        call linux.read
        test rax, rax
        jl .rd_err
        jz .hup
        add eax, [rbx + X11Window.rx_len]
        cmp eax, 32
        jb .partial
        mov dword [rbx + X11Window.rx_len], 0

        // Dispatch 32B event at [rbx + X11Window.rx_ev]
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .drain_more
        movzx eax, byte [rbx + X11Window.rx_ev + 0]
        and eax, 0x7f
        cmp eax, x11p.X11_EVENT_KEY_PRESS
        je .ev_kdown
        cmp eax, x11p.X11_EVENT_KEY_RELEASE
        je .ev_kup
        cmp eax, x11p.X11_EVENT_BUTTON_PRESS
        je .ev_bdown
        cmp eax, x11p.X11_EVENT_BUTTON_RELEASE
        je .ev_bup
        cmp eax, x11p.X11_EVENT_MOTION_NOTIFY
        je .ev_motion
        cmp eax, x11p.X11_EVENT_CONFIGURE
        je .ev_cfg
        cmp eax, x11p.X11_EVENT_CLIENT_MESSAGE
        jne .drain_more
        mov ecx, [rbx + X11Window.rx_ev + 12]
        cmp ecx, [rbx + X11Window.wm_delete]
        jne .drain_more
        mov dword [r8 + wl.LinuxInput.quit_req], 1
        jmp .drain_more

    .ev_kdown:
        movzx ecx, byte [rbx + X11Window.rx_ev + 1]
        sub ecx, x11p.X11_EVDEV_KEYCODE_OFFSET
        and ecx, 0xff
        or byte [r8 + wl.LinuxInput.key_down + rcx], 3   // bit0=held, bit1=latched press pulse
        cmp ecx, wl.LINUX_KEY_ESC
        jne .drain_more
        mov dword [r8 + wl.LinuxInput.quit_req], 1
        jmp .drain_more

    .ev_kup:
        movzx ecx, byte [rbx + X11Window.rx_ev + 1]
        sub ecx, x11p.X11_EVDEV_KEYCODE_OFFSET
        and ecx, 0xff
        and byte [r8 + wl.LinuxInput.key_down + rcx], 2  // clear held, preserve latched pulse
        jmp .drain_more

    .ev_bdown:
        movzx ecx, byte [rbx + X11Window.rx_ev + 1]
        mov edx, 1
        cmp ecx, 1
        je .bd_or
        mov edx, 4
        cmp ecx, 2
        je .bd_or
        mov edx, 2
        cmp ecx, 3
        jne .drain_more
    .bd_or:
        or [r8 + wl.LinuxInput.mouse_buttons], edx
        shl edx, 8                  // latch click pulse in bits [10:8]
        or [r8 + wl.LinuxInput.mouse_buttons], edx
        jmp .drain_more

    .ev_bup:
        movzx ecx, byte [rbx + X11Window.rx_ev + 1]
        mov edx, 1
        cmp ecx, 1
        je .bu_and
        mov edx, 4
        cmp ecx, 2
        je .bu_and
        mov edx, 2
        cmp ecx, 3
        jne .drain_more
    .bu_and:
        not edx
        and [r8 + wl.LinuxInput.mouse_buttons], edx
        jmp .drain_more

    .ev_motion:
        movsx eax, word [rbx + X11Window.rx_ev + 24]
        movsx ecx, word [rbx + X11Window.rx_ev + 26]
        mov [r8 + wl.LinuxInput.mouse_x], eax
        mov [r8 + wl.LinuxInput.mouse_y], ecx
        jmp .drain_more

    .ev_cfg:
        movzx eax, word [rbx + X11Window.rx_ev + 20]
        movzx ecx, word [rbx + X11Window.rx_ev + 22]
        test eax, eax
        jz .drain_more
        test ecx, ecx
        jz .drain_more
        mov [r8 + wl.LinuxInput.client_w], eax
        mov [r8 + wl.LinuxInput.client_h], ecx
        mov dword [r8 + wl.LinuxInput.resized], 1

    .drain_more:
        xor r12d, r12d              // drain remaining queued events with timeout = 0
        jmp .poll_once
    .partial:
        mov [rbx + X11Window.rx_len], eax
    .ok:
        xor eax, eax
        jmp .done
    .rd_err:
        cmp rax, -sys.EINTR
        je .drain_more
        cmp rax, -sys.EAGAIN
        je .ok
        jmp .done
    .poll_err:
        cmp rax, -sys.EINTR
        je .ok
        jmp .done
    .hup:
        mov r8, [rbx + X11Window.input_ptr]
        test r8, r8
        jz .hup_ret
        mov dword [r8 + wl.LinuxInput.quit_req], 1
    .hup_ret:
        mov rax, -sys.EPIPE
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_present_xrgb32(rdi=X11Window*, rsi=u32* xrgb_pixels) -> rax=0 ok / -err
// Sends width*height XRGB8888/BGRA8 pixels via chunked PutImage (ZPixmap) strips (<= 16 KiB/req).
x11_present_xrgb32:
    frame save rbx, r12, r13, r14, r15, locals(hdr: u8[24], rows: u32, sbytes: u32), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi                // cur pixel ptr
        mov r13d, [rbx + X11Window.width]
        mov r14d, [rbx + X11Window.height]
        xor r15d, r15d              // cur_y = 0

    .row_lp:
        cmp r15d, r14d
        jae .ok
        mov eax, X11_STRIP_BUF_BYTES
        xor edx, edx
        mov ecx, r13d
        shl ecx, 2                  // row_bytes = width * 4
        div ecx                     // max rows fitting in 16 KiB
        test eax, eax
        jnz .rps_nz
        mov eax, 1
    .rps_nz:
        mov ecx, r14d
        sub ecx, r15d
        cmp eax, ecx
        jbe .have_rows
        mov eax, ecx
    .have_rows:
        mov [rsp + frame.rows], eax
        // strip_bytes = rows * width * 4
        mov ecx, r13d
        shl ecx, 2
        mul ecx                     // eax = strip_bytes
        mov [rsp + frame.sbytes], eax
        lea ecx, [eax + 24]
        shr ecx, 2                  // req_len_dwords

        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov [rsp + frame.hdr + 12], r13w
        mov ax, [rsp + frame.rows]
        mov [rsp + frame.hdr + 14], ax
        mov word [rsp + frame.hdr + 16], 0
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.root_depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        mov rsi, r12
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        add r15d, [rsp + frame.rows]
        jmp .row_lp
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_present_rgba32(rdi=X11Window*, rsi=u32* rgba_pixels) -> rax=0 ok / -err
// Swizzles RGBA8 (0xAABBGGRR) -> XRGB8888 (0xFFRRGGBB) into strip_buf and sends PutImage strips.
x11_present_rgba32:
    frame save rbx, r12, r13, r14, r15, locals(hdr: u8[24], rows: u32, sbytes: u32), align 16
        test rdi, rdi
        jz .bad
        test rsi, rsi
        jz .bad
        mov rbx, rdi
        mov r12, rsi
        mov r13d, [rbx + X11Window.width]
        mov r14d, [rbx + X11Window.height]
        xor r15d, r15d

    .row_lp:
        cmp r15d, r14d
        jae .ok
        mov eax, X11_STRIP_BUF_BYTES
        xor edx, edx
        mov ecx, r13d
        shl ecx, 2
        div ecx
        test eax, eax
        jnz .rps_nz
        mov eax, 1
    .rps_nz:
        mov ecx, r14d
        sub ecx, r15d
        cmp eax, ecx
        jbe .have_rows
        mov eax, ecx
    .have_rows:
        mov [rsp + frame.rows], eax
        mov ecx, r13d
        shl ecx, 2
        mul ecx                     // eax = strip_bytes
        mov [rsp + frame.sbytes], eax

        // Swizzle strip_bytes/4 pixels from r12 -> rbx.strip_buf
        mov ecx, eax
        shr ecx, 2
        lea r8, [rbx + X11Window.strip_buf]
        xor edx, edx
    .swiz:
        mov eax, [r12 + rdx * 4]
        bswap eax
        shr eax, 8
        or eax, 0xff000000
        mov [r8 + rdx * 4], eax
        add edx, 1
        cmp edx, ecx
        jb .swiz

        mov eax, [rsp + frame.sbytes]
        lea ecx, [eax + 24]
        shr ecx, 2
        mov byte [rsp + frame.hdr + 0], x11p.X11_REQ_PUT_IMAGE
        mov byte [rsp + frame.hdr + 1], x11p.X11_IMAGE_ZPIXMAP
        mov [rsp + frame.hdr + 2], cx
        mov ecx, [rbx + X11Window.wid]
        mov [rsp + frame.hdr + 4], ecx
        mov ecx, [rbx + X11Window.gc]
        mov [rsp + frame.hdr + 8], ecx
        mov [rsp + frame.hdr + 12], r13w
        mov ax, [rsp + frame.rows]
        mov [rsp + frame.hdr + 14], ax
        mov word [rsp + frame.hdr + 16], 0
        mov [rsp + frame.hdr + 18], r15w
        mov byte [rsp + frame.hdr + 20], 0
        mov cl, [rbx + X11Window.root_depth]
        mov [rsp + frame.hdr + 21], cl
        mov word [rsp + frame.hdr + 22], 0

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rsp + frame.hdr]
        mov edx, 24
        call linux.write_all
        test rax, rax
        jl .done

        mov edi, [rbx + X11Window.fd]
        lea rsi, [rbx + X11Window.strip_buf]
        mov edx, [rsp + frame.sbytes]
        call linux.write_all
        test rax, rax
        jl .done

        mov eax, [rsp + frame.sbytes]
        add r12, rax
        add r15d, [rsp + frame.rows]
        jmp .row_lp
    .ok:
        xor eax, eax
        jmp .done
    .bad:
        mov rax, -sys.EINVAL
    .done:
    end
    ret

// x11_resize(rdi=X11Window*, esi=new_w, edx=new_h) -> rax=0 ok / -err
x11_resize:
    test rdi, rdi
    jz .bad
    cmp esi, 64
    jb .bad
    cmp edx, 64
    jb .bad
    cmp esi, 4096
    ja .bad
    cmp edx, 4096
    ja .bad
    mov [rdi + X11Window.width], esi
    mov [rdi + X11Window.height], edx
    xor eax, eax
    ret
.bad:
    mov rax, -sys.EINVAL
    ret

// x11_close(rdi=X11Window*) -> rax=0
x11_close:
    frame save rbx, align 16
        test rdi, rdi
        jz .done
        mov rbx, rdi
        mov edi, [rbx + X11Window.fd]
        cmp edi, 0
        jl .done
        call linux.close
        mov dword [rbx + X11Window.fd], -1
    .done:
        xor eax, eax
    end
    ret

end
end
