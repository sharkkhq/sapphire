// tools/kdb/diff/cmd_table.asm — Command Registration Table for Lane A Integration
// Pure declarative metadata (zero OS calls). Lane A's command dispatcher can import this
// module and register the differential debugging subcommands without modifying diff/.

if_arch x86
    bits 64
end

DIFF_CMD_F_OFFLINE = 1 << 0
DIFF_CMD_F_LIVE    = 1 << 1
DIFF_CMD_F_KHD     = 1 << 2

DIFF_CMD_COUNT = 4

region rodata, align=8

diff_cmd_table:
    // 1. diff trace
    qword .s_name_trace
    qword .s_use_trace
    qword .s_help_trace
    qword DIFF_CMD_F_OFFLINE

    // 2. diff gpu
    qword .s_name_gpu
    qword .s_use_gpu
    qword .s_help_gpu
    qword DIFF_CMD_F_OFFLINE | DIFF_CMD_F_KHD

    // 3. trace record-x64
    qword .s_name_rx64
    qword .s_use_rx64
    qword .s_help_rx64
    qword DIFF_CMD_F_LIVE

    // 4. trace record-a64
    qword .s_name_ra64
    qword .s_use_ra64
    qword .s_help_ra64
    qword DIFF_CMD_F_LIVE

.s_name_trace: byte "diff trace", 0
.s_use_trace:  byte "diff trace <kdbg_a> <trace_a.ktr> <kdbg_b> <trace_b.ktr>", 0
.s_help_trace: byte "Align and compare two executions (x86-64/AArch64) by provenance anchors", 0

.s_name_gpu:   byte "diff gpu", 0
.s_use_gpu:    byte "diff gpu <amd_pm4.khd> <rdna2.bin> <rdna3.bin>", 0
.s_help_gpu:   byte "Align and compare RDNA2 vs RDNA3 PM4 command streams by packet semantics", 0

.s_name_rx64:  byte "trace record-x64", 0
.s_use_rx64:   byte "trace record-x64 <out.ktr> <binary> [args...]", 0
.s_help_rx64:  byte "Record single-step x86-64 execution trace into KTR v1 format", 0

.s_name_ra64:  byte "trace record-a64", 0
.s_use_ra64:   byte "trace record-a64 <port> <out.ktr> [--max-steps N]", 0
.s_help_ra64:  byte "Record single-step AArch64 execution via QEMU RSP into KTR v1 format", 0
end
