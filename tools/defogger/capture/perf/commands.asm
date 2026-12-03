// tools/defogger/capture/perf/commands.asm — Command table for kdb CLI integration
// Emits 0 bytes on import; consumers emit rodata to register `perf` subcommands.

if_arch x86
    bits 64
end

PERF_CMD_STAT   = 1
PERF_CMD_RECORD = 2
PERF_CMD_REPORT = 3
PERF_CMD_EXPORT = 4
PERF_CMD_COUNT  = 4
PERF_REG_COUNT  = 1

struct PerfCmdEntry
    name_cstr:  u64
    usage_cstr: u64
    help_cstr:  u64
    cmd_id:     u32
    flags:      u32
end
assert PerfCmdEntry.SIZE == 32

if_arch x86_64
    contract perf_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_perf_top_name:   byte "perf", 0
s_perf_top_args:   byte "stat|record|report|export [opts...]", 0
s_perf_top_help:   byte "PMU/IBS/LBR stat, sampling record, source report, and Perfetto/JSON export", 0
s_cmd_stat_name:   byte "perf stat", 0
s_cmd_stat_usage:  byte "perf stat [--core-only] [--out <file.ktr>] -- <prog> [args...]", 0
s_cmd_stat_help:   byte "Count AMD Zen 4 PMC groups (cycles/insns/branches/cache/stalls) with multiplexing reporting", 0

s_cmd_rec_name:    byte "perf record", 0
s_cmd_rec_usage:   byte "perf record -o <file.ktr> [--period <N>] [--no-ibs] [--no-lbr] -- <prog> [args...]", 0
s_cmd_rec_help:    byte "Sample child with PMC+LbrExtV2+IBS Op/Fetch into KTR with CLOCK_MONOTONIC calibration", 0

s_cmd_rep_name:    byte "perf report", 0
s_cmd_rep_usage:   byte "perf report -i <file.ktr> [--defogger <file.defogger>] [--bin <file.elf>]", 0
s_cmd_rep_help:    byte "Attribute samples to source lines, annotated x86 disassembly, IBS misses, and LBR basic blocks", 0

s_cmd_exp_name:    byte "perf export", 0
s_cmd_exp_usage:   byte "perf export -i <file.ktr> -o <out> [--format perfetto|json]", 0
s_cmd_exp_help:    byte "Export any KTR trace to deterministic Perfetto protobuf (.pftrace) or Chrome Trace JSON", 0

align 8
perf_cmd_table:
    qword s_cmd_stat_name
    qword s_cmd_stat_usage
    qword s_cmd_stat_help
    dword PERF_CMD_STAT
    dword 0

    qword s_cmd_rec_name
    qword s_cmd_rec_usage
    qword s_cmd_rec_help
    dword PERF_CMD_RECORD
    dword 0

    qword s_cmd_rep_name
    qword s_cmd_rep_usage
    qword s_cmd_rep_help
    dword PERF_CMD_REPORT
    dword 0

    qword s_cmd_exp_name
    qword s_cmd_exp_usage
    qword s_cmd_exp_help
    dword PERF_CMD_EXPORT
    dword 0
end

region text, align=16
if_arch x86_64
    // perf_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax = PERF_REG_COUNT
    perf_fill_cmd_descs:
        lea rdx, [rel s_perf_top_name]
        mov qword [rdi + 0], rdx
        mov qword [rdi + 8], 0
        lea rdx, [rel s_perf_top_args]
        mov qword [rdi + 16], rdx
        lea rdx, [rel s_perf_top_help]
        mov qword [rdi + 24], rdx
        mov qword [rdi + 32], rsi
        mov qword [rdi + 40], 0
        mov qword [rdi + 48], 0
        mov eax, PERF_REG_COUNT
        ret
end
end
