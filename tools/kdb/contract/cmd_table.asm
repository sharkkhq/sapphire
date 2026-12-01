// tools/kdb/contract/cmd_table.asm — Command Registration Table for Lane A Integration
// Pure declarative metadata (zero OS calls). Lane A's command dispatcher can import this
// module and register the runtime contract validation subcommands without modifying contract/.

if_arch x86
    bits 64
end

// Command descriptor layout (32 bytes):
//   +0  name_ptr:   u64 (NUL-terminated command name)
//   +8  usage_ptr:  u64 (NUL-terminated usage string)
//   +16 help_ptr:   u64 (NUL-terminated one-line help)
//   +24 flags:      u64 (bit 0 = requires_kdbg, bit 1 = requires_live, bit 2 = offline_ok)

CMD_F_NEEDS_KDBG = 1 << 0
CMD_F_NEEDS_LIVE = 1 << 1
CMD_F_OFFLINE_OK = 1 << 2

CONTRACT_CMD_COUNT = 3

region rodata, align=8

contract_cmd_table:
    // 1. contract live
    qword .s_name_live
    qword .s_use_live
    qword .s_help_live
    qword CMD_F_NEEDS_KDBG | CMD_F_NEEDS_LIVE

    // 2. contract offline
    qword .s_name_off
    qword .s_use_off
    qword .s_help_off
    qword CMD_F_NEEDS_KDBG | CMD_F_OFFLINE_OK

    // 3. contract report
    qword .s_name_rep
    qword .s_use_rep
    qword .s_help_rep
    qword CMD_F_NEEDS_KDBG | CMD_F_OFFLINE_OK

.s_name_live: byte "contract live", 0
.s_use_live:  byte "contract live [--sym <name>] [--poison <bytes>] <kdbg> <binary> [args...]", 0
.s_help_live: byte "Run live ptrace contract validation (GP/SIMD/flags/stack_net/stack_max-lb/tier)", 0

.s_name_off:  byte "contract offline", 0
.s_use_off:   byte "contract offline [--sym <name>] <kdbg> <trace.ktr> [binary]", 0
.s_help_off:  byte "Validate contracts offline over a KTR trace (exact stack_max, dataflow, tier)", 0

.s_name_rep:  byte "contract report", 0
.s_use_rep:   byte "contract report", 0
.s_help_rep:  byte "Print summary and detailed diagnostics of runtime contract findings", 0
end
