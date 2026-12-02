// assert_distinct inside a portable block: arg0/ret0 are distinct on sysv_x64 (rdi/rax)
// and share x0 on aapcs64, so this assembles on x86-64 and fails on AArch64.
copy_arg:
    do portable
        let src @ abi.arg0, result @ abi.ret0
        assert_distinct src, result
        result = src
        ret
    end
