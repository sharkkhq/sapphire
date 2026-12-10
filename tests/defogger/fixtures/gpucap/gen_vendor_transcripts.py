#!/usr/bin/env python3
"""Generate deterministic offline KGPU v1 raw-ioctl transcripts for MSM (Adreno) & WSL2 DXG.

Reads real Sapphire-emitted Adreno A7xx PM4 primary + nested IBs from emit_adreno_ib output
and writes:
  <out_dir>/msm_adreno.kgpu
  <out_dir>/dxg_adreno.kgpu
  <out_dir>/msm_edge.kgpu
  <out_dir>/dxg_edge.kgpu
"""
import os
import struct
import sys

MAGIC = 0x5550474B  # "KGPU"
VER = 1
GPU_DRV_MSM = 2
GPU_DRV_DXG = 3

TREC_OPEN = 1
TREC_MMAP = 5
TREC_BO_DATA = 11
TREC_RAW_IOCTL = 14

# MSM DRM ioctls (verified against /usr/include/drm/msm_drm.h & std/abi/drm.asm)
DRM_IOCTL_GEM_CLOSE             = 0x40086409
DRM_IOCTL_SYNCOBJ_WAIT          = 0xC02864C3
DRM_IOCTL_MSM_GET_PARAM         = 0xC0186440
DRM_IOCTL_MSM_GEM_NEW           = 0xC0106442
DRM_IOCTL_MSM_GEM_INFO          = 0xC0186443
DRM_IOCTL_MSM_GEM_SUBMIT        = 0xC0486446
DRM_IOCTL_MSM_WAIT_FENCE        = 0x40206447
DRM_IOCTL_MSM_SUBMITQUEUE_NEW   = 0xC00C644A
DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE = 0x4004644B

MSM_PIPE_3D0 = 0x10
MSM_PARAM_GPU_ID = 0x01
MSM_PARAM_CHIP_ID = 0x03
MSM_PARAM_TIMESTAMP = 0x05
MSM_BO_GPU_READONLY = 0x00000002
MSM_BO_WC = 0x00020000
MSM_INFO_GET_OFFSET = 0
MSM_INFO_GET_IOVA = 1
MSM_SUBMIT_BO_READ = 0x0001
MSM_SUBMIT_BO_WRITE = 0x0002
MSM_SUBMIT_CMD_BUF = 0x0001
MSM_SUBMIT_SYNCOBJ_IN = 0x08000000
MSM_SUBMIT_SYNCOBJ_OUT = 0x04000000

# WSL2 /dev/dxg ioctls (verified against WSL2 include/uapi/misc/d3dkmthk.h & std/abi/dxg.asm)
LX_DXCREATEDEVICE                        = 0xC0404702
LX_DXCREATECONTEXTVIRTUAL                = 0xC0284704
LX_DXDESTROYCONTEXT                      = 0xC0044705
LX_DXCREATEALLOCATION                    = 0xC0484706
LX_DXQUERYADAPTERINFO                    = 0xC0184709
LX_DXMAPGPUVIRTUALADDRESS                = 0xC068470C
LX_DXSUBMITCOMMAND                       = 0xC180470F
LX_DXCREATESYNCHRONIZATIONOBJECT         = 0xC0604710
LX_DXDESTROYALLOCATION2                  = 0xC0184713
LX_DXCREATEHWQUEUE                       = 0xC0304718
LX_DXDESTROYDEVICE                       = 0xC0044719
LX_DXDESTROYHWQUEUE                      = 0xC004471B
LX_DXDESTROYSYNCHRONIZATIONOBJECT        = 0xC004471D
LX_DXFREEGPUVIRTUALADDRESS               = 0xC0184720
LX_DXLOCK2                               = 0xC0184725
LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2 = 0xC0604733
LX_DXSUBMITCOMMANDTOHWQUEUE              = 0xC0384734
LX_DXUNLOCK2                             = 0xC0084737
LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU = 0xC028473A
LX_DXQUERYCLOCKCALIBRATION               = 0xC028473D

KMTQAITYPE_ADAPTERTYPE = 15
ADAPTERTYPE_RENDER_SUPPORTED = 1 << 0
ADAPTERTYPE_COMPUTE_ONLY = 1 << 11

ARG_VA = 0x7FFF00001000


def pack_rec(rec_type, enter_ns, exit_ns, args, payload=b""):
    a = list(args) + [0] * (6 - len(args))
    hdr = struct.pack("<IIQQ6Q", rec_type, len(payload), enter_ns, exit_ns, *a[:6])
    return hdr + payload


def pack_subbuf(remote_va, data):
    return struct.pack("<QII", remote_va, len(data), 0) + data


def pack_raw_ioctl(enter_ns, exit_ns, req, ret_val, enter_bytes, exit_bytes, subbufs=()):
    aux = b"".join(pack_subbuf(va, data) for va, data in subbufs)
    payload = enter_bytes + exit_bytes + aux
    return pack_rec(
        TREC_RAW_IOCTL,
        enter_ns,
        exit_ns,
        [req, ret_val & 0xFFFFFFFFFFFFFFFF, len(enter_bytes), len(exit_bytes), ARG_VA],
        payload,
    )


def write_kgpu(path, driver_kind, recs):
    hdr = struct.pack("<IIII", MAGIC, VER, driver_kind, len(recs))
    with open(path, "wb") as f:
        f.write(hdr)
        for r in recs:
            f.write(r)


def build_msm_adreno(primary_ib, nested_ib):
    recs = []
    t = 2_000_000_000
    recs.append(pack_rec(TREC_OPEN, t, t + 4000, [3, GPU_DRV_MSM]))
    t += 10_000

    # GET_PARAM: GPU_ID (0x740), CHIP_ID (0x43050a01)
    p_in = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_GPU_ID, 0, 0, 0)
    p_out = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_GPU_ID, 0x0740, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GET_PARAM, 0, p_in, p_out))
    t += 5_000
    p_in = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_CHIP_ID, 0, 0, 0)
    p_out = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_CHIP_ID, 0x43050A01, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GET_PARAM, 0, p_in, p_out))
    t += 10_000

    # 4 bracketed MSM_PARAM_TIMESTAMP samples at 19.2 MHz (19200 kHz)
    # gpu_ns = (ticks * 1_000_000) // 19200; true offset = 1_000_000_000 ns
    cal_cases = [
        (t + 0,      t + 5000, ((t + 2000 - 1_000_000_000) * 19200) // 1_000_000),
        (t + 10_000, t + 14000, ((t + 12000 - 1_000_000_000) * 19200) // 1_000_000),
        (t + 20_000, t + 23000, ((t + 21500 - 1_000_000_000) * 19200) // 1_000_000),
        (t + 30_000, t + 36000, ((t + 33000 - 1_000_000_000) * 19200) // 1_000_000),
    ]
    for c0, c1, gtick in cal_cases:
        p_in = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_TIMESTAMP, 0, 0, 0)
        p_out = struct.pack("<IIQII", MSM_PIPE_3D0, MSM_PARAM_TIMESTAMP, gtick, 0, 0)
        recs.append(pack_raw_ioctl(c0, c1, DRM_IOCTL_MSM_GET_PARAM, 0, p_in, p_out))
    t += 50_000

    # SUBMITQUEUE_NEW (prio=1 -> id=1)
    sq_in = struct.pack("<III", 0, 1, 0)
    sq_out = struct.pack("<III", 0, 1, 1)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_SUBMITQUEUE_NEW, 0, sq_in, sq_out))
    t += 5_000

    # BO #1: 64 KiB WC + GPU_READONLY (bit 1! must remain CPU-visible!)
    gn_in = struct.pack("<QII", 65536, MSM_BO_WC | MSM_BO_GPU_READONLY, 0)
    gn_out = struct.pack("<QII", 65536, MSM_BO_WC | MSM_BO_GPU_READONLY, 1)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GEM_NEW, 0, gn_in, gn_out))
    gi_in = struct.pack("<IIQII", 1, MSM_INFO_GET_OFFSET, 0, 0, 0)
    gi_out = struct.pack("<IIQII", 1, MSM_INFO_GET_OFFSET, 0x100100000, 0, 0)
    recs.append(pack_raw_ioctl(t + 3000, t + 4000, DRM_IOCTL_MSM_GEM_INFO, 0, gi_in, gi_out))
    recs.append(pack_rec(TREC_MMAP, t + 5000, t + 6000, [0x100100000, 0x7F1000100000, 65536]))
    gi_in = struct.pack("<IIQII", 1, MSM_INFO_GET_IOVA, 0, 0, 0)
    gi_out = struct.pack("<IIQII", 1, MSM_INFO_GET_IOVA, 0x20000000, 0, 0)
    recs.append(pack_raw_ioctl(t + 7000, t + 8000, DRM_IOCTL_MSM_GEM_INFO, 0, gi_in, gi_out))
    # Snapshot BO #1 with primary IB at offset 0 and space through 0x1028 for EOP timestamp
    bo1_buf = bytearray(0x1040)
    bo1_buf[0:len(primary_ib)] = primary_ib
    recs.append(pack_rec(TREC_BO_DATA, t + 9000, t + 9100, [1, 0], bytes(bo1_buf)))
    t += 15_000

    # BO #2: 4 KiB unmapped / no BO_DATA -> unavailable!
    gn_in = struct.pack("<QII", 4096, MSM_BO_WC, 0)
    gn_out = struct.pack("<QII", 4096, MSM_BO_WC, 2)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GEM_NEW, 0, gn_in, gn_out))
    gi_in = struct.pack("<IIQII", 2, MSM_INFO_GET_IOVA, 0, 0, 0)
    gi_out = struct.pack("<IIQII", 2, MSM_INFO_GET_IOVA, 0x20020000, 0, 0)
    recs.append(pack_raw_ioctl(t + 3000, t + 4000, DRM_IOCTL_MSM_GEM_INFO, 0, gi_in, gi_out))
    t += 10_000

    # BO #3: 4 KiB holding nested IB at GPU VA 0x20040000
    gn_in = struct.pack("<QII", 4096, MSM_BO_WC, 0)
    gn_out = struct.pack("<QII", 4096, MSM_BO_WC, 3)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GEM_NEW, 0, gn_in, gn_out))
    gi_in = struct.pack("<IIQII", 3, MSM_INFO_GET_OFFSET, 0, 0, 0)
    gi_out = struct.pack("<IIQII", 3, MSM_INFO_GET_OFFSET, 0x100200000, 0, 0)
    recs.append(pack_raw_ioctl(t + 3000, t + 4000, DRM_IOCTL_MSM_GEM_INFO, 0, gi_in, gi_out))
    recs.append(pack_rec(TREC_MMAP, t + 5000, t + 6000, [0x100200000, 0x7F1000200000, 4096]))
    gi_in = struct.pack("<IIQII", 3, MSM_INFO_GET_IOVA, 0, 0, 0)
    gi_out = struct.pack("<IIQII", 3, MSM_INFO_GET_IOVA, 0x20040000, 0, 0)
    recs.append(pack_raw_ioctl(t + 7000, t + 8000, DRM_IOCTL_MSM_GEM_INFO, 0, gi_in, gi_out))
    recs.append(pack_rec(TREC_BO_DATA, t + 9000, t + 9100, [3, 0], nested_ib))
    t += 15_000

    # Submit #0: primary IB in BO #1 (follows CP_INDIRECT_BUFFER to BO #3) + in/out syncobjs
    bos_va = 0x7FFF00002000
    cmds_va = 0x7FFF00003000
    insync_va = 0x7FFF00004000
    outsync_va = 0x7FFF00005000
    bos_arr = (
        struct.pack("<IIQ", MSM_SUBMIT_BO_READ | MSM_SUBMIT_BO_WRITE, 1, 0x20000000)
        + struct.pack("<IIQ", MSM_SUBMIT_BO_READ, 3, 0x20040000)
    )
    cmds_arr = struct.pack("<IIIIIIQ", MSM_SUBMIT_CMD_BUF, 0, 0, len(primary_ib), 0, 0, 0)
    in_sync = struct.pack("<IIQ", 10, 0, 1)
    out_sync = struct.pack("<IIQ", 11, 0, 2)
    sflags = MSM_PIPE_3D0 | MSM_SUBMIT_SYNCOBJ_IN | MSM_SUBMIT_SYNCOBJ_OUT
    sub_in = struct.pack(
        "<IIIIQQiIQQIIII",
        sflags, 0, 2, 1, bos_va, cmds_va, -1, 1, insync_va, outsync_va, 1, 1, 16, 0,
    )
    sub_out = struct.pack(
        "<IIIIQQiIQQIIII",
        sflags, 1, 2, 1, bos_va, cmds_va, -1, 1, insync_va, outsync_va, 1, 1, 16, 0,
    )
    recs.append(pack_raw_ioctl(
        t, t + 12000, DRM_IOCTL_MSM_GEM_SUBMIT, 0, sub_in, sub_out,
        subbufs=[(bos_va, bos_arr), (cmds_va, cmds_arr), (insync_va, in_sync), (outsync_va, out_sync)],
    ))
    t += 20_000

    # Submit #1: IB in unavailable BO #2 -> must record GPU_CAP_UNAVAILABLE
    bos2 = struct.pack("<IIQ", MSM_SUBMIT_BO_READ, 2, 0x20020000)
    cmds2 = struct.pack("<IIIIIIQ", MSM_SUBMIT_CMD_BUF, 0, 0, 64, 0, 0, 0)
    sub2_in = struct.pack("<IIIIQQiIQQIIII", MSM_PIPE_3D0, 0, 1, 1, bos_va, cmds_va, -1, 1, 0, 0, 0, 0, 0, 0)
    sub2_out = struct.pack("<IIIIQQiIQQIIII", MSM_PIPE_3D0, 2, 1, 1, bos_va, cmds_va, -1, 1, 0, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(
        t, t + 8000, DRM_IOCTL_MSM_GEM_SUBMIT, 0, sub2_in, sub2_out,
        subbufs=[(bos_va, bos2), (cmds_va, cmds2)],
    ))
    t += 15_000

    # Simulate GPU EOP timestamp writeback to 0x20001018 (BO #1 offset 0x1018) before WAIT_FENCE
    eop_ts = ((t + 5000 - 1_000_000_000) * 19200) // 1_000_000
    recs.append(pack_rec(TREC_BO_DATA, t - 1000, t - 900, [1, 0x1018], struct.pack("<Q", eop_ts)))

    # WAIT_FENCE for queueid=1, fence=1 -> signaled + EOP TS readback!
    wf = struct.pack("<IIqqII", 1, 0, 10, 0, 1, 0)
    recs.append(pack_raw_ioctl(t, t + 14000, DRM_IOCTL_MSM_WAIT_FENCE, 0, wf, wf))
    t += 20_000

    # SYNCOBJ_WAIT on out_syncobj handle 11
    sw = struct.pack("<QqIIIIQ", 0x7FFF00006000, 1000000, 1, 1, 0, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 3000, DRM_IOCTL_SYNCOBJ_WAIT, 0, sw, sw))
    t += 10_000

    # Cleanup: GEM_CLOSE(1), SUBMITQUEUE_CLOSE(1)
    gc = struct.pack("<II", 1, 0)
    recs.append(pack_raw_ioctl(t, t + 1000, DRM_IOCTL_GEM_CLOSE, 0, gc, gc))
    sqc = struct.pack("<I", 1)
    recs.append(pack_raw_ioctl(t + 2000, t + 3000, DRM_IOCTL_MSM_SUBMITQUEUE_CLOSE, 0, sqc, sqc))
    return recs


def build_dxg_adreno(primary_ib, nested_ib):
    recs = []
    t = 3_000_000_000
    recs.append(pack_rec(TREC_OPEN, t, t + 4000, [4, GPU_DRV_DXG]))
    t += 10_000

    # QueryAdapterInfo(KMTQAITYPE_ADAPTERTYPE)
    priv_va = 0x7FFF00002000
    atype = struct.pack("<I", ADAPTERTYPE_RENDER_SUPPORTED | ADAPTERTYPE_COMPUTE_ONLY)
    qai = struct.pack("<IIQII", 1, KMTQAITYPE_ADAPTERTYPE, priv_va, 4, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXQUERYADAPTERINFO, 0, qai, qai, subbufs=[(priv_va, atype)]))
    t += 10_000

    # 4 bracketed QueryClockCalibration samples at 19.2 MHz (19_200_000 Hz)
    # true offset = 1_500_000_000 ns
    cal_cases = [
        (t + 0,      t + 5000, ((t + 2000 - 1_500_000_000) * 19200) // 1_000_000),
        (t + 10_000, t + 14000, ((t + 12000 - 1_500_000_000) * 19200) // 1_000_000),
        (t + 20_000, t + 23000, ((t + 21500 - 1_500_000_000) * 19200) // 1_000_000),
        (t + 30_000, t + 36000, ((t + 33000 - 1_500_000_000) * 19200) // 1_000_000),
    ]
    for c0, c1, gtick in cal_cases:
        qc_in = struct.pack("<IIIQQQI", 1, 0, 0, 0, 0, 0, 0)
        qc_out = struct.pack("<IIIQQQI", 1, 0, 0, 19_200_000, gtick, c0, 0)
        recs.append(pack_raw_ioctl(c0, c1, LX_DXQUERYCLOCKCALIBRATION, 0, qc_in, qc_out))
    t += 50_000

    # CreateDevice -> device=0x100
    cd_in = struct.pack("<IIIIQIIQIIQII", 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    cd_out = struct.pack("<IIIIQIIQIIQII", 1, 0, 0, 0x100, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATEDEVICE, 0, cd_in, cd_out))
    t += 5_000

    # CreateContextVirtual -> context=0x200
    cc_in = struct.pack("<IIIIQIIII", 0x100, 0, 1, 0, 0, 0, 10, 0, 0)
    cc_out = struct.pack("<IIIIQIIII", 0x100, 0, 1, 0, 0, 0, 10, 0x200, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATECONTEXTVIRTUAL, 0, cc_in, cc_out))
    t += 5_000

    # CreateHwQueue -> queue=0x300
    hq_in = struct.pack("<IIIIQIIQQ", 0x200, 0, 0, 0, 0, 0, 0, 0, 0)
    hq_out = struct.pack("<IIIIQIIQQ", 0x200, 0, 0, 0, 0, 0x300, 0x301, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATEHWQUEUE, 0, hq_in, hq_out))
    t += 5_000

    # CreateAllocation x3 (alloc handles 1, 2, 3) + MapGpuVirtualAddress
    ainfo_va = 0x7FFF00003000
    for handle, pages, gpu_va in [(1, 16, 0x20000000), (2, 1, 0x20020000), (3, 1, 0x20040000)]:
        ai_out = struct.pack("<IIQQIIIIQQ5Q", handle, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        ca = struct.pack("<IIIIQIIQIIQIIQ", 0x100, 0, 0, 0, 0, 0, 0, 0, 0, 1, ainfo_va, 0, 0, 0)
        recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATEALLOCATION, 0, ca, ca, subbufs=[(ainfo_va, ai_out)]))
        mv_in = struct.pack("<IIQQQIIQQQQIIQQQ", 1, 0, 0, 0, 0, handle, 0, 0, pages, 3, 0, 0, 0, 0, 0, 0)
        mv_out = struct.pack("<IIQQQIIQQQQIIQQQ", 1, 0, 0, 0, 0, handle, 0, 0, pages, 3, 0, 0, 0, 0, gpu_va, 1)
        recs.append(pack_raw_ioctl(t + 3000, t + 4000, LX_DXMAPGPUVIRTUALADDRESS, 0, mv_in, mv_out))
        t += 10_000

    # Lock2 alloc #1 & #3, snapshot BO data (alloc #2 stays unlocked/unavailable!)
    lk1_in = struct.pack("<IIIIQ", 0x100, 1, 0, 0, 0)
    lk1_out = struct.pack("<IIIIQ", 0x100, 1, 0, 0, 0x7F2000100000)
    recs.append(pack_raw_ioctl(t, t + 1000, LX_DXLOCK2, 0, lk1_in, lk1_out))
    bo1_buf = bytearray(0x1040)
    bo1_buf[0:len(primary_ib)] = primary_ib
    recs.append(pack_rec(TREC_BO_DATA, t + 1500, t + 1600, [1, 0], bytes(bo1_buf)))

    lk3_in = struct.pack("<IIIIQ", 0x100, 3, 0, 0, 0)
    lk3_out = struct.pack("<IIIIQ", 0x100, 3, 0, 0, 0x7F2000200000)
    recs.append(pack_raw_ioctl(t + 2000, t + 3000, LX_DXLOCK2, 0, lk3_in, lk3_out))
    recs.append(pack_rec(TREC_BO_DATA, t + 3500, t + 3600, [3, 0], nested_ib))
    ul3 = struct.pack("<II", 0x100, 3)
    recs.append(pack_raw_ioctl(t + 4000, t + 5000, LX_DXUNLOCK2, 0, ul3, ul3))
    t += 10_000

    # CreateSynchronizationObject2 -> sync_object=0x400
    cs_in = struct.pack("<IIIIQQQI36sIII", 0x100, 0, 5, 0, 0, 0, 0, 1, b"\x00" * 36, 0, 0, 0)
    cs_out = struct.pack("<IIIIQQQI36sIII", 0x100, 0, 5, 0, 0, 0, 0, 1, b"\x00" * 36, 0, 0, 0x400)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATESYNCHRONIZATIONOBJECT, 0, cs_in, cs_out))
    t += 5_000

    # SubmitCommand #0 on context 0x200: primary IB at 0x20000000 (follows CP_INDIRECT_BUFFER to 0x20040000)
    sc = bytearray(384)
    struct.pack_into("<QIIQII", sc, 0, 0x20000000, len(primary_ib), 0, 0, 1, 0x200)
    recs.append(pack_raw_ioctl(t, t + 11000, LX_DXSUBMITCOMMAND, 0, bytes(sc), bytes(sc)))
    t += 15_000

    # SignalSynchronizationObjectFromGpu2(ctx=0x200, fence_val=1)
    objs_va = 0x7FFF00004000
    ctxs_va = 0x7FFF00004100
    fvals_va = 0x7FFF00004200
    sg2 = struct.pack("<IIQIIQQ7Q", 1, 0, objs_va, 0, 1, ctxs_va, fvals_va, 0, 0, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(
        t, t + 2000, LX_DXSIGNALSYNCHRONIZATIONOBJECTFROMGPU2, 0, sg2, sg2,
        subbufs=[(objs_va, struct.pack("<I", 0x400)), (ctxs_va, struct.pack("<I", 0x200)), (fvals_va, struct.pack("<Q", 1))],
    ))
    t += 10_000

    # SubmitCommandToHwQueue #1 on hwqueue 0x300, progress_fence_id=2, unavailable BO #2 at 0x20020000
    shq = struct.pack("<IIQQIIQIIQ", 0x300, 0, 2, 0x20020000, 64, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 8000, LX_DXSUBMITCOMMANDTOHWQUEUE, 0, shq, shq))
    t += 15_000

    # Simulate GPU EOP timestamp writeback to 0x20001018 (alloc #1 offset 0x1018) before CPU wait
    eop_ts = ((t + 5000 - 1_500_000_000) * 19200) // 1_000_000
    recs.append(pack_rec(TREC_BO_DATA, t - 1000, t - 900, [1, 0x1018], struct.pack("<Q", eop_ts)))

    # WaitForSynchronizationObjectFromCpu(fence_val=1) -> marks submit #0 signaled + EOP TS!
    wcpu = struct.pack("<IIQQQII", 0x100, 1, objs_va, fvals_va, 0, 0, 0)
    recs.append(pack_raw_ioctl(
        t, t + 13000, LX_DXWAITFORSYNCHRONIZATIONOBJECTFROMCPU, 0, wcpu, wcpu,
        subbufs=[(objs_va, struct.pack("<I", 0x400)), (fvals_va, struct.pack("<Q", 1))],
    ))
    t += 20_000

    # Cleanup: FreeGpuVA, DestroyAllocation2, DestroyHwQueue, DestroyContext, DestroyDevice
    fva = struct.pack("<IIQQ", 1, 0, 0x20000000, 65536)
    recs.append(pack_raw_ioctl(t, t + 1000, LX_DXFREEGPUVIRTUALADDRESS, 0, fva, fva))
    da = struct.pack("<IIQII", 0x100, 0, objs_va, 1, 0)
    recs.append(pack_raw_ioctl(t + 2000, t + 3000, LX_DXDESTROYALLOCATION2, 0, da, da, subbufs=[(objs_va, struct.pack("<I", 1))]))
    recs.append(pack_raw_ioctl(t + 4000, t + 5000, LX_DXDESTROYHWQUEUE, 0, struct.pack("<I", 0x300), struct.pack("<I", 0x300)))
    recs.append(pack_raw_ioctl(t + 6000, t + 7000, LX_DXDESTROYCONTEXT, 0, struct.pack("<I", 0x200), struct.pack("<I", 0x200)))
    recs.append(pack_raw_ioctl(t + 8000, t + 9000, LX_DXDESTROYDEVICE, 0, struct.pack("<I", 0x100), struct.pack("<I", 0x100)))
    return recs


def build_msm_edge():
    recs = []
    t = 4_000_000_000
    recs.append(pack_rec(TREC_OPEN, t, t + 1000, [3, GPU_DRV_MSM]))
    t += 5_000
    # 1. Unknown ioctl (must be ignored cleanly)
    recs.append(pack_raw_ioctl(t, t + 1000, 0xC0106499, 0, b"\x00" * 16, b"\x00" * 16))
    t += 5_000
    # 2. Truncated DrmMsmGemSubmit struct (16 bytes < 72 bytes) -> must not crash or alloc submit
    recs.append(pack_raw_ioctl(t, t + 1000, DRM_IOCTL_MSM_GEM_SUBMIT, 0, b"\x00" * 16, b"\x00" * 16))
    t += 5_000
    # 3. Truncated bos[] (24B = 1.5 entries) & cmds[] (40B = 1.25 entries) with out-of-range submit_idx=3
    bos_va = 0x7FFF00002000
    cmds_va = 0x7FFF00003000
    bos_trunc = struct.pack("<IIQ", MSM_SUBMIT_BO_READ, 99, 0x30000000) + b"\xAA" * 8
    cmds_trunc = struct.pack("<IIIIIIQ", MSM_SUBMIT_CMD_BUF, 3, 0, 64, 0, 0, 0) + b"\xBB" * 8
    sub_in = struct.pack("<IIIIQQiIQQIIII", MSM_PIPE_3D0, 0, 4, 2, bos_va, cmds_va, -1, 7, 0, 0, 0, 0, 0, 0)
    sub_out = struct.pack("<IIIIQQiIQQIIII", MSM_PIPE_3D0, 1, 4, 2, bos_va, cmds_va, -1, 7, 0, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(
        t, t + 4000, DRM_IOCTL_MSM_GEM_SUBMIT, 0, sub_in, sub_out,
        subbufs=[(bos_va, bos_trunc), (cmds_va, cmds_trunc)],
    ))
    t += 10_000
    # 4. Failed submit returning -EINVAL (-22)
    recs.append(pack_raw_ioctl(t, t + 2000, DRM_IOCTL_MSM_GEM_SUBMIT, -22, sub_in, sub_in))
    return recs


def build_dxg_edge():
    recs = []
    t = 5_000_000_000
    recs.append(pack_rec(TREC_OPEN, t, t + 1000, [4, GPU_DRV_DXG]))
    t += 5_000
    # 1. Unknown ioctl
    recs.append(pack_raw_ioctl(t, t + 1000, 0xC01047FE, 0, b"\x00" * 16, b"\x00" * 16))
    t += 5_000
    # 2. Truncated LX_DXSUBMITCOMMAND (12 bytes < 36 bytes)
    recs.append(pack_raw_ioctl(t, t + 1000, LX_DXSUBMITCOMMAND, 0, b"\x00" * 12, b"\x00" * 12))
    t += 5_000
    # 3. CreateAllocation with alloc_count=4 but truncated allocation_info[] (144 bytes = 1.5 entries -> only 1 BO)
    ainfo_va = 0x7FFF00003000
    ai_trunc = struct.pack("<IIQQIIIIQQ5Q", 42, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) + b"\xCC" * 48
    ca = struct.pack("<IIIIQIIQIIQIIQ", 0x100, 0, 0, 0, 0, 0, 0, 0, 0, 4, ainfo_va, 0, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXCREATEALLOCATION, 0, ca, ca, subbufs=[(ainfo_va, ai_trunc)]))
    t += 5_000
    # 4. SubmitCommandToHwQueue to unmapped GPU VA -> unavailable IB
    shq = struct.pack("<IIQQIIQIIQ", 0x500, 0, 1, 0xDEAD0000, 64, 0, 0, 0, 0, 0)
    recs.append(pack_raw_ioctl(t, t + 4000, LX_DXSUBMITCOMMANDTOHWQUEUE, 0, shq, shq))
    t += 5_000
    # 5. Failed SubmitCommand returning -ENOMEM (-12)
    sc = bytearray(384)
    struct.pack_into("<QIIQII", sc, 0, 0xDEAD0000, 64, 0, 0, 1, 0x500)
    recs.append(pack_raw_ioctl(t, t + 2000, LX_DXSUBMITCOMMAND, -12, bytes(sc), bytes(sc)))
    return recs


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: gen_vendor_transcripts.py <ibs.bin> <out_dir>")
    ibs_path, out_dir = sys.argv[1], sys.argv[2]
    data = open(ibs_path, "rb").read()
    p_len, n_len = struct.unpack_from("<II", data, 0)
    assert len(data) == 8 + p_len + n_len, f"Bad ibs.bin size: {len(data)}"
    primary_ib = data[8:8 + p_len]
    nested_ib = data[8 + p_len:8 + p_len + n_len]

    write_kgpu(os.path.join(out_dir, "msm_adreno.kgpu"), GPU_DRV_MSM, build_msm_adreno(primary_ib, nested_ib))
    write_kgpu(os.path.join(out_dir, "dxg_adreno.kgpu"), GPU_DRV_DXG, build_dxg_adreno(primary_ib, nested_ib))
    write_kgpu(os.path.join(out_dir, "msm_edge.kgpu"), GPU_DRV_MSM, build_msm_edge())
    write_kgpu(os.path.join(out_dir, "dxg_edge.kgpu"), GPU_DRV_DXG, build_dxg_edge())


if __name__ == "__main__":
    main()
