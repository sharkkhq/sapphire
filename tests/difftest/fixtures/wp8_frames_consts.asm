// ActiveFrame layout constants (from src/frames.asm) for WP8 difftest
struct ActiveFrame
    active:       u64
    frame_id:     u64
    cond_depth:   u64
    open_line:    u64
    n_saved:      u64
    n_saved_d:    u64
    outargs_size: u64
    locals_size:  u64
    save_base:    u64
    dsave_base:   u64
    save_area:    u64
    split_sub:    u64
    frame_size:   u64
    a64_preidx:   u64
    call_align:   u64
    save_regs:    u8[32]
    save_dregs:   u8[32]
end

FR_ID        = ActiveFrame.frame_id
FR_NSAVED    = ActiveFrame.n_saved
FR_NSAVED_D  = ActiveFrame.n_saved_d
FR_LOCALS_SZ = ActiveFrame.locals_size
FR_SAVE_BASE = ActiveFrame.save_base
FR_SAVE_AREA = ActiveFrame.save_area
FR_FRAME_SZ  = ActiveFrame.frame_size
FR_SAVED     = ActiveFrame.save_regs
FR_SAVED_D   = ActiveFrame.save_dregs
FR_SIZE      = ActiveFrame.SIZE
