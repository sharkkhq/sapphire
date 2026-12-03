// tools/defogger/ui/model.asm — Layer 0: View-Model & Command-Table Interface (0 bytes emitted)
// Pure data model contract between Defogger UI and any target/offline backend.
// Lane A binds live targets (ptrace/RSP/KDP) to UiModelVtable + UiCmdTable;
// model_offline.asm binds KTR/KIDX/.defogger/KHD/x86/A64 offline artifacts.
// Dependencies: tools/defogger/api/event.asm, tools/defogger/trace/format.asm

if_arch x86_64
else
    assert 0
end

bits 64

// ---- View IDs ----
VIEW_SOURCE   = 0
VIEW_REGS     = 1
VIEW_MEM      = 2
VIEW_PACKETS  = 3
VIEW_TIMELINE = 4
VIEW_EVENTS   = 5
VIEW_COUNTERS = 6
VIEW_CONTRACT = 7
VIEW_COUNT    = 8

// ---- Register / SIMD Display Formats ----
REGFMT_HEX64  = 0
REGFMT_U32    = 1
REGFMT_F32    = 2
REGFMT_U8     = 3
REGFMT_COUNT  = 4

// ---- Memory Display Formats ----
MEMFMT_HEX    = 0
MEMFMT_U32    = 1
MEMFMT_U64    = 2
MEMFMT_COUNT  = 3

// ---- ISA Modes ----
ISA_X86_64    = 0
ISA_A64       = 1
ISA_RDNA2     = 2

// ---- Register Groups ----
REGG_GP       = 0
REGG_FLAGS    = 1
REGG_SIMD     = 2
REGG_CTRL     = 3

// ---- Contract Check Status ----
CSTAT_DECLARED    = 0
CSTAT_PASS        = 1
CSTAT_FAIL        = 2
CSTAT_NO_CONTRACT = 3

// ---- Shared Immutable Cross-View Cursor (64 bytes) ----
struct UiCursor
    cursor_time:    u64     // +0  selected timestamp / tick
    cursor_seq:     u64     // +8  selected event sequence number
    cursor_pc:      u64     // +16 selected instruction pointer
    cursor_addr:    u64     // +24 selected memory address
    cursor_gen:     u64     // +32 monotone generation (incremented on change)
    addr_space:     u32     // +40 ADDR_SPACE_*
    isa_mode:       u32     // +44 ISA_X86_64 or ISA_A64
    selected_track: u32     // +48 active timeline track
    selected_pkt:   u32     // +52 active packet line
    has_trace:      u32     // +56 1 if trace loaded
    reserved:       u32     // +60
end
assert UiCursor.SIZE == 64

// ---- Model Summary (96 bytes) ----
struct UiSummary
    total_events:  u64      // +0
    tick_min:      u64      // +8
    tick_max:      u64      // +16
    source_rows:   u32      // +24
    reg_rows:      u32      // +28
    pkt_rows:      u32      // +32
    counter_count: u32      // +36
    has_ktr:       u32      // +40
    has_dfg:      u32      // +44
    has_khd:       u32      // +48
    isa_mode:      u32      // +52
    mode_len:      u32      // +56
    reserved:      u32      // +60
    mode_str:      u8[32]   // +64
end
assert UiSummary.SIZE == 96

// ---- Source + Disassembly Row (256 bytes) ----
struct UiSourceRow
    addr:       u64         // +0
    file_line:  u32         // +8  1-based line (0 if none)
    insn_len:   u32         // +12 1..15 bytes
    is_cursor:  u32         // +16 1 if addr == cursor_pc
    has_prov:   u32         // +20 1 if provenance from .defogger
    raw_bytes:  u8[16]      // +24
    disasm_len: u32         // +40
    file_len:   u32         // +44
    src_len:    u32         // +48
    pad0:       u32         // +52
    disasm:     u8[76]      // +56
    file_name:  u8[44]      // +132
    src_text:   u8[80]      // +176
end
assert UiSourceRow.SIZE == 256

// ---- Register Row (128 bytes) ----
struct UiRegRow
    group:    u32           // +0  REGG_*
    changed:  u32           // +4  1 if changed vs previous snapshot
    known:    u32           // +8  1 if observed, 0 if unknown
    name_len: u32           // +12
    val_len:  u32           // +16
    pad0:     u32           // +20
    name:     u8[16]        // +24
    val_text: u8[88]        // +40
end
assert UiRegRow.SIZE == 128

// ---- Memory Row (48 bytes) ----
struct UiMemRow
    addr:          u64      // +0
    space_id:      u32      // +8  ADDR_SPACE_*
    mapping_epoch: u32      // +12
    known_mask:    u16      // +16 bit i = 1 iff byte i is observed/valid
    pad0:          u16      // +18
    pad1:          u32      // +20
    data:          u8[16]   // +24
    reserved:      u64      // +40
end
assert UiMemRow.SIZE == 48

// ---- Packet Inspector Row (160 bytes) ----
PKT_F_IB     = 1
PKT_F_ERR    = 2
PKT_F_HEADER = 4

struct UiPktRow
    depth:    u32           // +0  nested IB depth (0..8)
    flags:    u32           // +4  PKT_F_*
    text_len: u32           // +8
    pad0:     u32           // +12
    text:     u8[144]       // +16
end
assert UiPktRow.SIZE == 160

// ---- Contract Panel Info (208 bytes) ----
struct UiContractInfo
    has_contract:  u32      // +0  1 if function has contract in .defogger
    check_status:  u32      // +4  CSTAT_*
    flags:         u32      // +8  DFGR CT_FLAGS
    line:          u32      // +12
    sym_addr:      u64      // +16
    in_gp:         u64      // +24
    in_vec:        u64      // +32
    out_gp:        u64      // +40
    out_vec:       u64      // +48
    clob_gp:       u64      // +56
    clob_vec:      u64      // +64
    stack_max:     i64      // +72
    stack_net:     i64      // +80
    req_tier:      u64      // +88
    sym_name_len:  u32      // +96
    file_name_len: u32      // +100
    sym_name:      u8[48]   // +104
    file_name:     u8[56]   // +152
end
assert UiContractInfo.SIZE == 208

// ---- Command Table Interface (for Lane A command registration + TUI completion) ----
struct UiCmdEntry
    name_ptr: u64           // +0  pointer to command name ASCII
    name_len: u64           // +8  byte length of name
    help_ptr: u64           // +16 pointer to short help text
    help_len: u64           // +24 byte length of help text
    handler:  u64           // +32 fn(rdi=tui_ctx, rsi=arg_ptr, rdx=arg_len) -> rax
end
assert UiCmdEntry.SIZE == 40

struct UiCmdTable
    entries: u64            // +0  UiCmdEntry*
    count:   u64            // +8  number of entries
end
assert UiCmdTable.SIZE == 16

// ---- View Model Vtable (96 bytes = 12 fn pointers) ----
struct UiModelVtable
    get_summary:       u64  // +0  fn(ctx, UiSummary*) -> rax (0=ok)
    get_source_row:    u64  // +8  fn(ctx, row_idx, isa_mode, UiSourceRow*) -> rax (1=ok, 0=eof)
    get_reg_row:       u64  // +16 fn(ctx, row_idx, reg_fmt, UiRegRow*) -> rax (1=ok, 0=eof)
    get_mem_row:       u64  // +24 fn(ctx, row_idx, space_id, base_addr, UiMemRow*) -> rax (1=ok)
    get_pkt_row:       u64  // +32 fn(ctx, row_idx, view_mask, UiPktRow*) -> rax (1=ok, 0=eof)
    query_timeline:    u64  // +40 fn(ctx, t0, t1, width_px, KidxLodBucket*) -> rax (buckets_scanned or <0)
    get_event_row:     u64  // +48 fn(ctx, seq_idx, KtrEvent*) -> rax (1=ok, 0=eof)
    get_contract_info: u64  // +56 fn(ctx, pc, UiContractInfo*) -> rax (1=has, 0=none)
    seek_time:         u64  // +64 fn(ctx, target_tick, UiCursor*) -> rax (0=ok, <0=err)
    seek_seq:          u64  // +72 fn(ctx, target_seq, UiCursor*) -> rax (0=ok, <0=err)
    get_pkt_count:     u64  // +80 fn(ctx, view_mask) -> rax (line count)
    reserved_fn:       u64  // +88
end
assert UiModelVtable.SIZE == 96

// ---- Abstract Contracts for Indirect Vtable & Command Handler Calls ----
contract ui_vfn_get_summary
    callback
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract ui_vfn_get_source_row
    callback
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 512
    stack_net 0
end

contract ui_vfn_get_reg_row
    callback
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract ui_vfn_get_mem_row
    callback
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 128
    stack_net 0
end

contract ui_vfn_get_pkt_row
    callback
    inputs    rdi, rsi, rdx, rcx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract ui_vfn_query_timeline
    callback
    inputs    rdi, rsi, rdx, rcx, r8
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract ui_vfn_get_event_row
    callback
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract ui_vfn_get_contract_info
    callback
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 256
    stack_net 0
end

contract ui_vfn_seek_time
    callback
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract ui_vfn_seek_seq
    callback
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract ui_vfn_get_pkt_count
    callback
    inputs    rdi, rsi
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end

contract ui_cmd_handler
    callback
    inputs    rdi, rsi, rdx
    outputs   rax
    clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
    stack_max 768
    stack_net 0
end
