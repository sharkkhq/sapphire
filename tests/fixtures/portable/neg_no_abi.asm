// Negative: portable block without a supported --abi (tested with --arch only and --abi win64_x64)
bad_no_abi:
    do portable
        let x @ abi.arg0
        ret
    end
