// tools/defogger/target/rsp/types.asm — Layer 0: GDB RSP client structs, constants, error codes (0 bytes emitted)
// Dependencies: none

// ---- Return / Error Codes ----
RSP_OK              = 0
RSP_ERR_IO          = -1
RSP_ERR_EOF         = -2
RSP_ERR_CHECKSUM    = -3
RSP_ERR_NAK         = -4
RSP_ERR_OVERFLOW    = -5
RSP_ERR_PROTO       = -6
RSP_ERR_UNSUPPORTED = -7
RSP_ERR_PEER        = -8
RSP_ERR_UNAVAIL     = -9
RSP_ERR_XML         = -10
RSP_ERR_XML_DEPTH   = -11
RSP_ERR_XML_ENTITY  = -12
RSP_ERR_XML_LIMIT   = -13
RSP_ERR_INVAL       = -14

// ---- Connection / Target States (mirrors kdb TargetCtx.state) ----
RSP_STATE_NONE      = 0
RSP_STATE_STOPPED   = 1
RSP_STATE_RUNNING   = 2
RSP_STATE_EXITED    = 3

// ---- Negotiated Peer Features ----
RSP_FEAT_NOACK        = 0x0001
RSP_FEAT_XFER_FEAT    = 0x0002
RSP_FEAT_SWBREAK      = 0x0004
RSP_FEAT_HWBREAK      = 0x0008
RSP_FEAT_VCONT        = 0x0010
RSP_FEAT_MULTIPROCESS = 0x0020
RSP_FEAT_VCONT_C      = 0x0040
RSP_FEAT_VCONT_S      = 0x0080
RSP_FEAT_VCONT_T      = 0x0100
RSP_FEAT_NONSTOP      = 0x0200
RSP_FEAT_XFER_MEMMAP  = 0x0400
RSP_FEAT_REV_STEP     = 0x0800
RSP_FEAT_REV_CONT     = 0x1000

// ---- Memory Map Region Types (qXfer:memory-map:read) ----
RSP_MEM_RAM           = 0
RSP_MEM_ROM           = 1
RSP_MEM_FLASH         = 2
RSP_MAX_MEM_REGIONS   = 64

struct RspMemRegion
    start:     u64              // +0  region start address
    length:    u64              // +8  region byte length
    kind:      u32              // +16 RSP_MEM_*
    blocksize: u32              // +20 flash erase blocksize (0 for RAM/ROM)
end
assert RspMemRegion.SIZE == 24

struct RspMemMap
    regions_ptr: u64            // +0  pointer to RspMemRegion[cap]
    cap:         u32            // +8
    count:       u32            // +12
end
assert RspMemMap.SIZE == 16

// ---- Architecture IDs ----
RSP_ARCH_UNKNOWN    = 0
RSP_ARCH_I386       = 1
RSP_ARCH_X86_64     = 2
RSP_ARCH_AARCH64    = 3

// ---- Breakpoint / Watchpoint Types (Z0-Z4 / z0-z4) ----
RSP_BP_SW           = 0
RSP_BP_HW           = 1
RSP_WP_WRITE        = 2
RSP_WP_READ         = 3
RSP_WP_ACCESS       = 4

// ---- Stop Reply Kinds ----
RSP_STOP_NONE         = 0
RSP_STOP_SIGNAL       = 1
RSP_STOP_SWBREAK      = 2
RSP_STOP_HWBREAK      = 3
RSP_STOP_WATCH_WRITE  = 4
RSP_STOP_WATCH_READ   = 5
RSP_STOP_WATCH_ACCESS = 6
RSP_STOP_EXITED       = 7
RSP_STOP_TERMINATED   = 8

// ---- Bounded Limits ----
RSP_DEFAULT_PKT_SIZE  = 4096
RSP_DEFAULT_RETRIES   = 4
RSP_MAX_INLINE_REGS   = 16
RSP_MAX_XML_DEPTH     = 4
RSP_MAX_XML_TOTAL     = 262144
RSP_MAX_XML_DOC       = 65536
RSP_REG_GOFF_UNKNOWN  = 0xFFFFFFFF

// ---- Register Descriptor Flags ----
RSP_REG_FLAG_EXPLICIT_NUM = 1

// ---- Transport Vtable (caller-supplied, pure RSP makes no OS calls) ----
struct RspTransport
    read_fn:  u64               // +0  (ud=rdi, buf=rsi, cap=rdx) -> rax (>0 bytes, 0 EOF, <0 err)
    write_fn: u64               // +8  (ud=rdi, buf=rsi, len=rdx) -> rax (>0 bytes, <0 err)
    close_fn: u64               // +16 (ud=rdi) -> rax (0 or <0)
end
assert RspTransport.SIZE == 24
assert RspTransport.write_fn == 8
assert RspTransport.close_fn == 16

// ---- Inline Register in T Stop Reply ----
struct RspInlineReg
    regnum: u32                 // +0  GDB register number
    len:    u32                 // +4  decoded byte length (up to 16)
    avail:  u32                 // +8  1=valid value, 0=unavailable ('xx' seen)
    _pad0:  u32                 // +12
    val:    u8[16]              // +16 raw target-order bytes
end
assert RspInlineReg.SIZE == 32
assert RspInlineReg.val == 16

// ---- Parsed Stop Reply (T/S/W/X) ----
struct RspStopReply
    kind:        u32            // +0  RSP_STOP_*
    signal:      u32            // +4  GDB target signal (or exit status for W)
    pid:         i32            // +8  multiprocess pid (-1 if absent)
    tid:         i32            // +12 thread id (-1 if absent)
    watch_addr:  u64            // +16 watchpoint trigger address (if watch/rwatch/awatch)
    has_watch:   u32            // +24 1 if watch_addr valid
    inline_cnt:  u32            // +28 number of populated inline_regs entries
    inline_regs: u8[512]        // +32 RspInlineReg[16] (16 * 32 = 512)
end
assert RspStopReply.SIZE == 544
assert RspStopReply.watch_addr == 16
assert RspStopReply.inline_cnt == 28
assert RspStopReply.inline_regs == 32

// ---- Register Descriptor (from target.xml) ----
struct RspRegDesc
    name_off:  u32              // +0  offset into RspRegTable string pool
    name_len:  u16              // +4
    type_len:  u16              // +6
    type_off:  u32              // +8
    group_off: u32              // +12
    group_len: u16              // +16
    feat_len:  u16              // +18
    feat_off:  u32              // +20
    regnum:    u32              // +24 GDB regnum (used in p/P packets)
    bitsize:   u32              // +28 register width in bits
    g_offset:  u32              // +32 byte offset in g/G packet (or RSP_REG_GOFF_UNKNOWN)
    flags:     u32              // +36 RSP_REG_FLAG_*
end
assert RspRegDesc.SIZE == 40
assert RspRegDesc.regnum == 24
assert RspRegDesc.bitsize == 28
assert RspRegDesc.g_offset == 32

// ---- Register Table (populated by target.xml parser) ----
struct RspRegTable
    regs_ptr:       u64         // +0  pointer to RspRegDesc[regs_cap]
    regs_cap:       u32         // +8
    regs_count:     u32         // +12
    str_ptr:        u64         // +16 pointer to byte string pool
    str_cap:        u32         // +24
    str_used:       u32         // +28
    arch_id:        u32         // +32 RSP_ARCH_*
    arch_name_off:  u32         // +36 offset in str_ptr
    arch_name_len:  u32         // +40
    next_regnum:    u32         // +44 auto-incrementing regnum
    next_g_offset:  u32         // +48 cumulative byte offset in g packet
    xml_bytes_used: u32         // +52 total XML bytes consumed across includes
    xml_depth:      u32         // +56 current xi:include recursion depth
    _pad0:          u32         // +60
end
assert RspRegTable.SIZE == 64
assert RspRegTable.str_ptr == 16
assert RspRegTable.arch_id == 32
assert RspRegTable.xml_bytes_used == 52

// ---- Bulk Register Read Request (for rsp_read_regs_bulk) ----
struct RspRegReadReq
    regnum:   u32               // +0  GDB register number
    out_cap:  u32               // +4  max bytes to decode into out_buf (and byte size if in g)
    out_buf:  u64               // +8  caller destination buffer
    g_offset: u32               // +16 byte offset in g-packet (or RSP_REG_GOFF_UNKNOWN)
    out_len:  i32               // +20 result: decoded bytes (>=0) or negative RSP_ERR_*
end
assert RspRegReadReq.SIZE == 24
assert RspRegReadReq.out_buf == 8
assert RspRegReadReq.g_offset == 16
assert RspRegReadReq.out_len == 20

// ---- RSP Session Context ----
struct RspCtx
    transport:   u64            // +0  pointer to RspTransport
    userdata:    u64            // +8  opaque pointer passed to transport fns
    on_console:  u64            // +16 optional callback (ud=rdi, ptr=rsi, len=rdx) for 'O' packets
    console_ud:  u64            // +24 userdata for on_console
    rx_buf:      u64            // +32 buffered read ring/staging buffer
    rx_cap:      u32            // +40
    rx_pos:      u32            // +44 current read cursor in rx_buf
    rx_len:      u32            // +48 valid bytes in rx_buf
    _pad0:       u32            // +52
    pkt_buf:     u64            // +56 scratch buffer for decoded inbound packets
    pkt_cap:     u32            // +64
    tx_cap:      u32            // +68
    tx_buf:      u64            // +72 scratch buffer for framed outbound packets
    packet_size: u32            // +80 negotiated max packet size
    features:    u32            // +84 RSP_FEAT_*
    no_ack:      u32            // +88 0=ack mode, 1=no-ack mode
    last_errno:  u32            // +92 last peer Enn error code
    max_retries: u32            // +96 max NAK/checksum retries
    cur_pid:          i32       // +100
    cur_tid:          i32       // +104
    state:            u32       // +108 RSP_STATE_*
    nonstop:          u32       // +112 0=all-stop, 1=QNonStop active
    last_was_notif:   u32       // +116 1 if last recv_packet_any was '%' notification
    pending_stop:     u32       // +120 1 if async %Stop captured during exchange
    pending_stop_len: u32       // +124 byte length of stop body in notif_buf
    notif_buf:        u8[128]   // +128 buffered async %Stop body (after "Stop:")
end
assert RspCtx.SIZE == 256
assert RspCtx.rx_buf == 32
assert RspCtx.pkt_buf == 56
assert RspCtx.tx_buf == 72
assert RspCtx.packet_size == 80
assert RspCtx.no_ack == 88
assert RspCtx.state == 108
assert RspCtx.nonstop == 112

if_arch x86_64
    contract rsp_read_cb
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8
        stack_net 0
    end
    contract rsp_write_cb
        callback
        inputs    rdi, rsi, rdx
        outputs   rax
        clobbers  rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 8
        stack_net 0
    end
    contract rsp_console_cb
        callback
        inputs    rdi, rsi, rdx
        outputs   none
        clobbers  rax, rcx, rdx, rsi, rdi, r8..r11, flags
        stack_max 64
        stack_net 0
    end
end
