// WP10 sys wrapper: forwards all of src/sys.asm except write_fd (captures stdout into ST_TMP_BUF
// so difftest.py's binary stdout protocol is undisturbed while verifying exact --expand bytes).
include once "src/sys.asm" as real_sys

alloc                = real_sys.alloc
mmap_anon            = real_sys.mmap_anon
write_cstr           = real_sys.write_cstr
exit                 = real_sys.exit
alias next_capacity = real_sys.next_capacity
alias try_remap = real_sys.try_remap
alias grow_array = real_sys.grow_array
alias release_scratch = real_sys.release_scratch
munmap_anon          = real_sys.munmap_anon
diag_err             = real_sys.diag_err
i128_fits_data_width = real_sys.i128_fits_data_width
out_bytes            = real_sys.out_bytes
out_cstr             = real_sys.out_cstr
out_dec              = real_sys.out_dec
out_fill             = real_sys.out_fill
out_hex_pad          = real_sys.out_hex_pad
out_hex_raw          = real_sys.out_hex_raw
out_push_byte        = real_sys.out_push_byte
out_push_u16         = real_sys.out_push_u16
out_push_u32         = real_sys.out_push_u32
out_push_u64         = real_sys.out_push_u64
streq                = real_sys.streq
write_file           = real_sys.write_file

align 4
write_fd:
    do
        let a1 @ abi.arg1, a2 @ abi.arg2
        let t0 @ abi.t0, t1 @ abi.t1, a3 @ abi.arg3
        t0 = mem64[state + sapphire.ST_TMP_BUF]
        mem64[state + sapphire.ST_TST_CALLS] = a2
        if t0 ~= 0 then
            a3 = 0
            while a3 <s a2 do
                t1:32 = mem8[a1 + a3]
                mem8[t0 + a3] = t1:32
                a3 += 1
            end
        end
        ret
    end
