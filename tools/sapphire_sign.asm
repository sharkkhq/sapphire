// tools/sapphire_sign.asm — Pure-Sapphire Zero-C macOS ARM64 Mach-O Ad-Hoc SHA-256 Signer!
// Built natively for `darwin_a64` using std/crypto/sha256.hydro + std/os/darwin.asm + std/macho64_exe.asm.
// Emits a deterministic, XNU/AMFI-valid LC_CODE_SIGNATURE (CS_SuperBlob + CS_CodeDirectory v0x20400,
// flags=CS_ADHOC|CS_LINKER_SIGNED, 4 KiB SHA-256 page hashes) with ZERO dependency on /usr/bin/codesign!
//
// Usage: sapphire_sign <unsigned_macho_file> [identifier]

org 0x100000000

import "std/abi/macho64.asm" as mo
import "std/abi/darwin.asm" as dar
import "std/macho64_exe.asm" as mo_exe
import "std/os/darwin.asm" as dos
import "std/crypto/sha256.hydro" as sha

BUF_CAP          = 32 * 1024 * 1024     // 32 MiB max executable size
CS_MAGIC_SUPER   = 0xfade0cc0
CS_MAGIC_CODEDIR = 0xfade0c02
CS_CD_VERSION    = 0x00020400
CS_FLAGS_ADHOC   = 0x00020002           // CS_ADHOC | CS_LINKER_SIGNED
CS_CD_HDR_SIZE   = 88                   // 0x58 bytes for v0x20400

mach_hdr:
    emit mo_exe.hdr_minimal(entry=_start, base=mach_hdr, text_end=text_end, file_end=file_end, uuid1=0x6e676973)

align 4
_start:
    frame save x19..x27, x29, x30, locals(path: u64, ident: u64, ident_len: u64, text_foff: u64, text_fsz: u64, le_ptr: u64, le_foff: u64, sig_off: u64, sig_sz: u64, nslots: u64, hash_off: u64, cd_ptr: u64), align 16
        cmp x0, 2
        b.lt .usage
        ldr x9, [x1, 8]                 // argv[1] = file path
        str x9, [sp, frame.path]
        adr x10, s_def_ident
        cmp x0, 3
        b.lt .have_id
        ldr x10, [x1, 16]               // argv[2] = identifier
    .have_id:
        str x10, [sp, frame.ident]
        // Compute ident_len = strlen(ident) + 1
        mov x11, 0
    .id_len_lp:
        ldrb w12, [x10, x11]
        add x11, x11, 1
        cbnz w12, .id_len_lp
        str x11, [sp, frame.ident_len]

        // 1. Allocate 32 MiB zeroed buffer via Darwin mmap
        mov x0, 0
        movz x1, (BUF_CAP >> 16) & 0xffff, lsl 16
        mov x2, dar.PROT_READ | dar.PROT_WRITE
        mov x3, dar.MAP_PRIV_ANON
        mov x4, -1
        mov x5, 0
        bl dos.mmap
        cmp x0, 0
        b.le .fail
        mov x19, x0                     // x19 = file buffer

        // 2. Read entire unsigned Mach-O file into x19
        mov x0, dar.AT_FDCWD
        ldr x1, [sp, frame.path]
        mov x2, dar.O_RDONLY
        mov x3, 0
        bl dos.openat
        cmp x0, 0
        b.lt .fail
        mov x20, x0                     // fd
        mov x21, 0                      // total bytes read
        movz x22, ((BUF_CAP - 0x100000) >> 16) & 0xffff, lsl 16
    .rd_lp:
        mov x0, x20
        add x1, x19, x21
        sub x2, x22, x21
        cbz x2, .fail_close
        bl dos.read
        cmp x0, 0
        b.lt .fail_close
        cbz x0, .rd_done
        add x21, x21, x0
        b .rd_lp
    .rd_done:
        mov x0, x20
        bl dos.close
        cmp x21, 64
        b.lt .fail

        // 3. Validate MH_MAGIC_64 & scan load commands for __TEXT and __LINKEDIT
        ldr w9, [x19, 0]
        movz w10, 0xfacf
        movk w10, 0xfeed, lsl 16
        cmp w9, w10
        b.ne .fail

        ldr w22, [x19, 16]              // ncmds
        ldr w23, [x19, 20]              // sizeofcmds
        add x24, x19, 32                // cur load cmd ptr
        mov x25, 0                      // cmd idx
        str xzr, [sp, frame.text_foff]
        str xzr, [sp, frame.text_fsz]
        str xzr, [sp, frame.le_ptr]
    .lc_lp:
        cmp x25, x22
        b.ge .lc_done
        ldr w9, [x24, 0]                // cmd
        ldr w10, [x24, 4]               // cmdsize
        cmp w9, mo.LC_CODE_SIGNATURE
        b.eq .fail                      // already signed
        cmp w9, mo.LC_SEGMENT_64
        b.ne .lc_next

        // Check segname == "__TEXT" or "__LINKEDIT"
        ldr x11, [x24, 8]
        // "__TEXT\0\0" = 0x0000545845545f5f
        movz x12, 0x5f5f
        movk x12, 0x5445, lsl 16
        movk x12, 0x5458, lsl 32
        cmp x11, x12
        b.ne .chk_le
        ldr x13, [x24, 40]              // fileoff
        ldr x14, [x24, 48]              // filesize
        str x13, [sp, frame.text_foff]
        str x14, [sp, frame.text_fsz]
        b .lc_next

    .chk_le:
        // "__LINKED" = 0x44454b4e494c5f5f
        movz x12, 0x5f5f
        movk x12, 0x494c, lsl 16
        movk x12, 0x4b4e, lsl 32
        movk x12, 0x4445, lsl 48
        cmp x11, x12
        b.ne .lc_next
        str x24, [sp, frame.le_ptr]
        ldr x13, [x24, 40]
        str x13, [sp, frame.le_foff]

    .lc_next:
        add x24, x24, x10
        add x25, x25, 1
        b .lc_lp
    .lc_done:
        ldr x26, [sp, frame.le_ptr]
        cbz x26, .fail                  // must have __LINKEDIT

        // 4. Compute sig_off, nslots (4 KiB pages), cd_len, sb_len, sig_sz (16B aligned)
        add x9, x21, 15
        and x9, x9, ~15                 // sig_off = align16(unsigned_len)
        str x9, [sp, frame.sig_off]
        add x10, x9, 4095
        lsr x10, x10, 12                // nslots = ceil(sig_off / 4096)
        str x10, [sp, frame.nslots]
        ldr x11, [sp, frame.ident_len]
        add x11, x11, CS_CD_HDR_SIZE    // hashOffset = 88 + ident_len
        str x11, [sp, frame.hash_off]
        lsl x12, x10, 5                 // nslots * 32
        add x13, x11, x12               // cd_len = hashOffset + nslots * 32
        add x14, x13, 20                // sb_len = 20 + cd_len
        add x15, x14, 15
        and x15, x15, ~15               // sig_sz = align16(sb_len)
        str x15, [sp, frame.sig_sz]

        // 5. Patch Mach-O header, append LC_CODE_SIGNATURE, and grow __LINKEDIT BEFORE hashing page 0!
        add x24, x19, 32
        add x24, x24, x23               // append point = 32 + old_sizeofcmds
        mov w0, mo.LC_CODE_SIGNATURE
        str w0, [x24, 0]
        mov w0, 16
        str w0, [x24, 4]
        str w9, [x24, 8]                // dataoff = sig_off
        str w15, [x24, 12]              // datasize = sig_sz

        add w22, w22, 1
        str w22, [x19, 16]              // ncmds += 1
        add w23, w23, 16
        str w23, [x19, 20]              // sizeofcmds += 16

        // Update __LINKEDIT.filesize and __LINKEDIT.vmsize (aligned to 0x4000)
        ldr x0, [sp, frame.le_foff]
        add x1, x9, x15                 // total_file_len = sig_off + sig_sz
        sub x2, x1, x0                  // new __LINKEDIT.filesize
        str x2, [x26, 48]
        mov x3, 0x3fff
        add x3, x2, x3
        and x3, x3, ~0x3fff             // new __LINKEDIT.vmsize
        str x3, [x26, 32]

        // 6. Emit big-endian CS_SuperBlob (20B) + CS_CodeDirectory v0x20400 (88B) at x19 + sig_off
        add x27, x19, x9                // x27 = SuperBlob ptr

        // SuperBlob: magic=0xfade0cc0, length=sb_len, count=1, slot0.type=0, slot0.off=20
        movz w0, 0x0cc0
        movk w0, 0xfade, lsl 16
        rev w0, w0
        str w0, [x27, 0]
        rev w0, w14                     // sb_len
        str w0, [x27, 4]
        mov w0, 1
        rev w0, w0
        str w0, [x27, 8]
        str wzr, [x27, 12]              // type = 0 (CSSLOT_CODEDIRECTORY)
        mov w0, 20
        rev w0, w0
        str w0, [x27, 16]               // offset = 20

        // CodeDirectory at x27 + 20
        add x25, x27, 20
        str x25, [sp, frame.cd_ptr]
        movz w0, 0x0c02
        movk w0, 0xfade, lsl 16
        rev w0, w0
        str w0, [x25, 0]                // +0x00 magic
        rev w0, w13                     // cd_len
        str w0, [x25, 4]                // +0x04 length
        movz w0, 0x0400
        movk w0, 0x0002, lsl 16
        rev w0, w0
        str w0, [x25, 8]                // +0x08 version = 0x20400
        mov w0, CS_FLAGS_ADHOC
        rev w0, w0
        str w0, [x25, 12]               // +0x0c flags = 0x20002 (CS_ADHOC | CS_LINKER_SIGNED)
        rev w0, w11                     // hashOffset
        str w0, [x25, 16]               // +0x10 hashOffset
        mov w0, CS_CD_HDR_SIZE
        rev w0, w0
        str w0, [x25, 20]               // +0x14 identOffset = 0x58
        str wzr, [x25, 24]              // +0x18 nSpecialSlots = 0
        rev w0, w10                     // nCodeSlots
        str w0, [x25, 28]               // +0x1c nCodeSlots
        rev w0, w9                      // codeLimit = sig_off
        str w0, [x25, 32]               // +0x20 codeLimit
        mov w0, 32
        strb w0, [x25, 36]              // +0x24 hashSize = 32
        mov w0, 2
        strb w0, [x25, 37]              // +0x25 hashType = SHA-256
        strb wzr, [x25, 38]             // +0x26 platform = 0
        mov w0, 12
        strb w0, [x25, 39]              // +0x27 pageSize = 12 (4096B)
        // +0x28..+0x3f remain 0 from zeroed anon mmap
        ldr x0, [sp, frame.text_foff]
        rev x0, x0
        str x0, [x25, 64]               // +0x40 execSegBase
        ldr x0, [sp, frame.text_fsz]
        rev x0, x0
        str x0, [x25, 72]               // +0x48 execSegLimit
        mov x0, 1
        rev x0, x0
        str x0, [x25, 80]               // +0x50 execSegFlags = CS_EXECSEG_MAIN_BINARY

        // Copy NUL-terminated identifier at cd + 0x58
        ldr x0, [sp, frame.ident]
        ldr x1, [sp, frame.ident_len]
        add x2, x25, CS_CD_HDR_SIZE
        mov x3, 0
    .cpy_id:
        ldrb w4, [x0, x3]
        strb w4, [x2, x3]
        add x3, x3, 1
        cmp x3, x1
        b.lt .cpy_id

        // 7. Compute SHA-256 hash of every 4 KiB page in [0, sig_off) (last page partial if sig_off % 4096 != 0!)
        mov x20, 0                      // slot i = 0 .. nslots-1
        ldr x21, [sp, frame.nslots]
        ldr x22, [sp, frame.sig_off]
        ldr x23, [sp, frame.cd_ptr]
        ldr x24, [sp, frame.hash_off]
        add x23, x23, x24               // x23 = hash table base
    .hash_lp:
        cmp x20, x21
        b.ge .hash_done
        lsl x24, x20, 12                // page_off = i * 4096
        sub x1, x22, x24                // rem = sig_off - page_off
        mov x2, 4096
        cmp x1, x2
        csel x1, x1, x2, lo             // chunk_len = min(rem, 4096)
        add x0, x19, x24                // data ptr
        add x2, x23, x20, lsl 5         // out32 = hash_base + i * 32
        bl sha.hash
        add x20, x20, 1
        b .hash_lp
    .hash_done:

        // 8. Write complete signed Mach-O back to path (sig_off + sig_sz bytes)
        mov x0, dar.AT_FDCWD
        ldr x1, [sp, frame.path]
        mov x2, dar.O_WRCREAT
        mov x3, 0x1ed                   // 0755 executable permissions!
        bl dos.openat
        cmp x0, 0
        b.lt .fail
        mov x20, x0                     // fd
        ldr x9, [sp, frame.sig_off]
        ldr x10, [sp, frame.sig_sz]
        add x2, x9, x10                 // total_len
        mov x1, x19
        bl dos.write_all
        cmp x0, 0
        b.lt .fail_close
        mov x0, x20
        bl dos.close

        mov x0, 0
        bl dos.exit

    .usage:
        mov x0, 2
        adr x1, s_usage
        mov x2, s_usage_end - s_usage
        bl dos.write_all
        mov x0, 2
        bl dos.exit

    .fail_close:
        mov x0, x20
        bl dos.close
    .fail:
        mov x0, 2
        adr x1, s_err
        mov x2, s_err_end - s_err
        bl dos.write_all
        mov x0, 1
        bl dos.exit
    end
    ret

s_def_ident: byte "sapphire", 0
s_usage:     byte "usage: sapphire_sign <unsigned_macho> [identifier]\n"
s_usage_end:
s_err:       byte "error: sapphire_sign failed\n"
s_err_end:

emit dos.text
emit sha.text

text_end:
align 0x4000
file_end:
