// tools/defogger/trace/lz4.asm — Layer 1: KTR LZ4 block codec wrapper over std/compress/lz4.hydro
// Dependencies: std/compress/lz4.hydro, tools/defogger/trace/format.asm (zero OS calls, zero global state)
// Regions: text

import "std/compress/lz4.hydro" as std_lz4
import "defogger/trace/format.asm" as fmt

if_arch x86
    bits 64
end

LZ4_HASH_BITS = std_lz4.LZ4_HASH_BITS
LZ4_HASH_SIZE = std_lz4.LZ4_HASH_SIZE
LZ4_HASH_MASK = LZ4_HASH_SIZE - 1
LZ4_MIN_MATCH = std_lz4.LZ4_MIN_MATCH
LZ4_LAST_LITS = std_lz4.LZ4_LAST_LITS
LZ4_MFLIMIT   = std_lz4.LZ4_MFLIMIT

if_arch x86_64
    contract lz4_compress_block
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 4336
        stack_net 0
    end
    contract lz4_decompress_block
        inputs    rdi, rsi, rdx, rcx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
end

region text, align=16
emit std_lz4.text

if_arch x86_64
    // lz4_compress_block(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax=compressed_len or KTR_ERR_BUF_SMALL
    // Standard LZ4 block format, deterministic, 4 KiB stack hash table.
    lz4_compress_block:
        do
            let a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
            frame locals(scratch: u8[std_lz4.LZ4_SCRATCH_BYTES]), align 16
                addr_stack @a4, frame.scratch
                invoke std_lz4.compress
                if r1 == 0 then
                    r0 = fmt.KTR_ERR_BUF_SMALL
                end
            end
            ret
        end

    // lz4_decompress_block(rdi=src, rsi=src_len, rdx=dst, rcx=dst_cap) -> rax=decompressed_len or err
    lz4_decompress_block:
        do
            let r0 @ abi.ret0, r1 @ abi.ret1
            invoke std_lz4.decompress
            if r1 == 0 then
                r0 = fmt.KTR_ERR_INVALID
            end
            ret
        end
end
end
