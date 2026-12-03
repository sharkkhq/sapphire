// tools/defogger/contract/cmd_table.asm — Command Registration Table for Lane A Integration
// Pure declarative metadata (zero OS calls). Lane A's command dispatcher can import this
// module and register the runtime contract validation subcommands without modifying contract/.

if_arch x86
    bits 64
end

// Command descriptor layout (32 bytes):
//   +0  name_ptr:   u64 (NUL-terminated command name)
//   +8  usage_ptr:  u64 (NUL-terminated usage string)
//   +16 help_ptr:   u64 (NUL-terminated one-line help)
//   +24 flags:      u64 (bit 0 = requires_dfg, bit 1 = requires_live, bit 2 = offline_ok)

CMD_F_NEEDS_DFG = 1 << 0
CMD_F_NEEDS_LIVE = 1 << 1
CMD_F_OFFLINE_OK = 1 << 2

CONTRACT_CMD_COUNT = 3
CONTRACT_REG_COUNT = 1

if_arch x86_64
    contract contract_fill_cmd_descs
        inputs    rdi, rsi
        outputs   rax
        clobbers  rdx, flags
        stack_max 0
        stack_net 0
    end
end

region rodata, align=8
s_ct_top_name: byte "contract", 0
s_ct_top_args: byte "[sym] | check|live|offline|watch|report ...", 0
s_ct_top_help: byte "Static .defogger contracts and live/offline runtime contract checking", 0

contract_cmd_table:
    // 1. contract live
    qword .s_name_live
    qword .s_use_live
    qword .s_help_live
    qword CMD_F_NEEDS_DFG | CMD_F_NEEDS_LIVE

    // 2. contract offline
    qword .s_name_off
    qword .s_use_off
    qword .s_help_off
    qword CMD_F_NEEDS_DFG | CMD_F_OFFLINE_OK

    // 3. contract report
    qword .s_name_rep
    qword .s_use_rep
    qword .s_help_rep
    qword CMD_F_NEEDS_DFG | CMD_F_OFFLINE_OK

.s_name_live: byte "contract live", 0
.s_use_live:  byte "contract live [--sym <name>] [--poison <bytes>] <defogger> <binary> [args...]", 0
.s_help_live: byte "Run live ptrace contract validation (GP/SIMD/flags/stack_net/stack_max-lb/tier)", 0

.s_name_off:  byte "contract offline", 0
.s_use_off:   byte "contract offline [--sym <name>] <defogger> <trace.ktr> [binary]", 0
.s_help_off:  byte "Validate contracts offline over a KTR trace (exact stack_max, dataflow, tier)", 0

.s_name_rep:  byte "contract report", 0
.s_use_rep:   byte "contract report", 0
.s_help_rep:  byte "Print summary and detailed diagnostics of runtime contract findings", 0
end

region text, align=16
if_arch x86_64
    // contract_fill_cmd_descs(out_descs=rdi, handler=rsi) -> rax = CONTRACT_REG_COUNT
    contract_fill_cmd_descs:
        lea rdx, [rel s_ct_top_name]
        mov qword [rdi + 0], rdx
        mov qword [rdi + 8], 0
        lea rdx, [rel s_ct_top_args]
        mov qword [rdi + 16], rdx
        lea rdx, [rel s_ct_top_help]
        mov qword [rdi + 24], rdx
        mov qword [rdi + 32], rsi
        mov qword [rdi + 40], 0
        mov qword [rdi + 48], 0
        mov eax, CONTRACT_REG_COUNT
        ret
end
end
