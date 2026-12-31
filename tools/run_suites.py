#!/usr/bin/env python3
"""Parallel tiered test runner for Sapphire.

Runs independent test suites concurrently with Longest-Processing-Time-first
ordering, captures per-suite logs under .cache/test_logs/<tier>_<ts>/, and
prints a compact summary table with per-suite wall times and log paths.

``--report PATH`` (or ``SAPPHIRE_SUITE_REPORT``) also writes a machine-readable
result for ``tools/qualify.py``. ``--list --json`` exports the registry, the
milestone exit-criteria map and hardware capability markers.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

ROOT = Path(__file__).resolve().parent.parent
REPORT_SCHEMA = "sapphire-suite-report/1"

# Executable exit criteria for milestones 1-8. Every suite must be registered
# in a qualification tier and pass there; tools/qualify.py fails if one is
# missing from a report, not only when it exits nonzero.
MILESTONE_SUITES: Dict[int, Tuple[str, ...]] = {
    1: ("test-mixed-hydro", "test-hydro", "test-serve-project"),
    2: ("test-milestone2-direct-lower", "test-milestone6-migration", "test-glyf-cli"),
    3: ("test-milestone3-ir-alloc", "test-milestone3-lang", "test-std-writer", "test-std-arena"),
    4: ("test-milestone4-hydro-verify", "test-prove", "test-unown-snapshot"),
    5: ("test-milestone5-cache",),
    6: ("test-milestone6-migration", "test-std", "check-hydro-sources"),
    7: ("test-selfhost", "test-exe-seams", "test-difftest", "m7-inventory", "test-milestone7-selfhost"),
    8: ("test-m8-offline", "test-m8-machine", "test-m8-modules", "check-hydro-sources"),
}

# Hardware, emulators and host consumers. A suite whose scripts mention a
# marker may lose coverage when the capability is absent; qualification names
# those suites instead of counting their pass as full evidence.
CAPABILITY_MARKERS: Dict[str, Tuple[str, ...]] = {
    "amd-kfd": ("/dev/kfd",),
    "drm-render": ("/dev/dri",),
    "offscreen-compositor": ("offscreen ",),
    "qemu-system": ("qemu-system",),
    "qemu-user-aarch64": ("qemu-aarch64",),
    "i386-runtime": ("gcc -m32",),
    "wine-pe32": ("wine",),
}

_SKIP_LINE = re.compile(r"\bSKIP(?:PED|PING)?\b|^\s*\[?(?i:skip(?:ped|ping)?)\b")
_SCRIPT_REF = re.compile(r"((?:tests|tools)/[\w/.-]+\.(?:sh|py))")


@dataclass(frozen=True)
class Suite:
    name: str
    cmd: str
    est_s: float  # Rough serial duration for LPT scheduling (longest first)
    env: Optional[Dict[str, str]] = None
    quiet_tail: bool = False  # Latency/timing-sensitive; run after main parallel wave


def _defogger_suites(sapphire: str, defogger_bin: str, skip_qemu_rr: bool = False) -> List[Suite]:
    # Some fixtures change directory before executing these tools. Preserve
    # bare command names for PATH lookup, but anchor explicit paths here.
    if '/' in sapphire:
        sapphire = str((ROOT / sapphire).resolve())
    if '/' in defogger_bin:
        defogger_bin = str((ROOT / defogger_bin).resolve())
    env_ky = {"SAPPHIRE": sapphire}
    env_both = {"SAPPHIRE": sapphire, "DEFOGGER": defogger_bin}
    env_rec = {"SAPPHIRE": sapphire, **({"DEFOGGER_SKIP_QEMU_RR": "1"} if skip_qemu_rr else {})}
    # Ordered longest-first by measured wall time
    return [
        Suite("defogger/test_x86dec", "nice -n 10 bash tests/defogger/test_x86dec.sh", 50.0, env_ky),
        Suite("defogger/test_advise_gate", "nice -n 10 bash tests/defogger/test_advise_gate.sh", 31.0, env_ky),
        Suite("defogger/test_rr", "nice -n 10 bash tests/defogger/test_rr.sh", 17.0, env_ky),
        Suite("defogger/test_record", "bash tests/defogger/test_record.sh", 15.0, env_rec, quiet_tail=not skip_qemu_rr),
        Suite("defogger/test_unify", "nice -n 10 bash tests/defogger/test_unify.sh", 14.0, env_both),
        Suite("defogger/test_ptrace", "nice -n 10 bash tests/defogger/test_ptrace.sh", 13.0, env_both),
        Suite("defogger/test_contract", "nice -n 10 bash tests/defogger/test_contract.sh", 13.0, env_ky),
        Suite("defogger/test_shaderprov", "nice -n 10 bash tests/defogger/test_shaderprov.sh", 12.0, env_ky),
        Suite("defogger/test_a64dec", "nice -n 10 bash tests/defogger/test_a64dec.sh", 8.0, env_ky),
        Suite("defogger/test_tui", "nice -n 10 bash tests/defogger/test_tui.sh", 8.0, env_ky),
        Suite("defogger/test_bare", "nice -n 10 bash tests/defogger/test_bare.sh", 7.5, env_ky, quiet_tail=True),  # QEMU SMP stop-all timing; flaky under full parallel load
        Suite("defogger/test_perf", "nice -n 10 bash tests/defogger/test_perf.sh", 6.2, env_ky),
        Suite("defogger/test_gpucap", "nice -n 10 bash tests/defogger/test_gpucap.sh", 4.8, env_both),
        Suite("defogger/test_ktr", "nice -n 10 bash tests/defogger/test_ktr.sh", 4.3, env_ky),
        Suite("defogger/test_gpugfx", "nice -n 10 bash tests/defogger/test_gpugfx.sh", 4.0, env_both),
        Suite("defogger/test_diff", "nice -n 10 bash tests/defogger/test_diff.sh", 3.7, env_ky),
        Suite("defogger/test_gpuunify", "nice -n 10 bash tests/defogger/test_gpuunify.sh", 3.3, env_both),
        Suite("defogger/test_provenance", "nice -n 10 bash tests/defogger/test_provenance.sh", 2.8, env_ky),
        Suite("defogger/test_gpuisa", "nice -n 10 bash tests/defogger/test_gpuisa.sh", 2.2, env_ky),
        Suite("defogger/test_khd", "nice -n 10 bash tests/defogger/test_khd.sh", 1.9, env_ky),
        Suite("defogger/test_hw_remote", "nice -n 10 bash tests/defogger/test_hw_remote.sh", 2.0, env_ky),
        Suite("defogger/test_rsp", "nice -n 10 bash tests/defogger/test_rsp.sh", 1.8, env_ky),
        Suite("defogger/test_gpuperf", "nice -n 10 bash tests/defogger/test_gpuperf.sh", 1.5, env_both),
        Suite("defogger/test_integrate", "nice -n 10 bash tests/defogger/test_integrate.sh", 1.3, env_both),
        Suite("defogger/test_kfd", "nice -n 10 bash tests/defogger/test_kfd.sh", 0.8, env_both),
        Suite("defogger/test_kscript", "nice -n 10 bash tests/defogger/test_kscript.sh", 0.6, env_ky),
        Suite("defogger/test_gpureplay", "nice -n 10 bash tests/defogger/test_gpureplay.sh", 0.6, env_both),
        Suite("defogger/test_gpubreak", "nice -n 10 bash tests/defogger/test_gpubreak.sh", 0.4, env_both),
        Suite("defogger/test_mcp", "nice -n 10 bash tests/defogger/test_mcp.sh", 0.5, env_both),
        Suite("defogger/test_cli", "nice -n 10 bash tests/defogger/test_cli.sh", 0.2, env_both),
        Suite("defogger/test_issue268", "nice -n 10 bash tests/defogger/test_issue268.sh", 1.5, env_both),
        Suite("defogger/test_pe_compat32", "nice -n 10 bash tests/defogger/test_pe_compat32.sh", 2.0, env_both),
        Suite("defogger/test_tracepoints_bp_mode", "nice -n 10 bash tests/defogger/test_tracepoints_bp_mode.sh", 2.5, env_both),
        Suite("defogger/test_analysis_types", "nice -n 10 bash tests/defogger/test_analysis_types.sh", 2.5, env_both),
        Suite("defogger/test_kscript_annot_pe32wb", "nice -n 10 bash tests/defogger/test_kscript_annot_pe32wb.sh", 3.0, env_both),
        Suite("defogger/test_m1_code_intel", "nice -n 10 bash tests/defogger/test_m1_code_intel.sh", 3.0, env_ky),
        Suite("defogger/test_m2_proj_diff_sig", "nice -n 10 bash tests/defogger/test_m2_proj_diff_sig.sh", 4.0, env_ky),
        Suite("defogger/test_m3_wb_tui", "nice -n 10 bash tests/defogger/test_m3_wb_tui.sh", 4.0, env_ky),
        Suite("defogger/test_m5_m6_m7_evolution", "nice -n 10 bash tests/defogger/test_m5_m6_m7_evolution.sh", 8.0, env_ky),
        Suite("defogger/test_cli_wb_v2", "nice -n 10 bash tests/defogger/test_cli_wb_v2.sh", 4.0, env_ky),
        Suite("defogger/test_m_bucket2_portable", "nice -n 10 bash tests/defogger/test_m_bucket2_portable.sh", 6.0, env_ky),
        Suite("defogger/test_jit_sym", "nice -n 10 bash tests/defogger/test_jit_sym.sh", 2.0, env_both),
    ]


def _check_suites(difftest_jobs: int) -> List[Suite]:
    return [
        Suite("test-isa-x86-gp", "bash tests/test_isa_x86_gp.sh", 62.0),
        Suite("test-selfhost", "bash tests/test_selfhost.sh", 30.5),
        Suite(
            "test-difftest",
            f"bash tests/difftest/run.sh --mode both --jobs {difftest_jobs}",
            76.0,
        ),
        Suite("test-isa-x86-simd", "bash tests/test_isa_x86_simd.sh", 21.0),
        Suite("test-bootstrap-oracle", "bash tests/test_bootstrap_goldens.sh && bash tests/verify_oracle.sh", 5.0),
        Suite("test-isa-a64-base", "bash tests/test_isa_a64_base.sh", 6.0),
        Suite("test-portable", "bash tests/test_portable.sh", 4.1),
        Suite("test-portable-6abi", "bash tests/test_portable_6abi.sh", 2.0),
        Suite("test-opt-safe", "bash tests/test_opt_safe.sh", 2.5),
        Suite("test-opt-inline-264", "bash tests/test_opt_inline_264.sh", 2.0),
        Suite("test-opt-max-correctness", "bash tests/test_opt_max_correctness.sh", 2.5),
        Suite("test-portable-ergo-part1", "bash tests/test_portable_ergo_part1.sh", 2.5),
        Suite("test-portable-ergo-part2", "bash tests/test_portable_ergo_part2.sh", 2.5),
        Suite("test-hydro-select", "bash tests/hydro/test_hydro_select.sh", 2.5),
        Suite("test-hydro-simd128", "bash tests/hydro/test_hydro_simd128.sh", 3.0),
        Suite("test-idempotent-emit", "bash tests/test_idempotent_emit.sh", 2.0),
        Suite("test-sym-grow-reloc", "bash tests/test_sym_grow_and_obj_reloc.sh", 4.0),
        Suite("test-simd", "bash tests/test_simd.sh && bash tests/test_std_simd.sh && bash tests/test_std_simd_x64.sh && bash tests/test_std_simd_scan.sh && bash tests/test_std_simd_geom_pixel.sh && bash tests/test_std_regex.sh", 8.0),
        Suite("test-seed-portable", "bash tests/test_seed_portable.sh", 2.8),
        Suite("test-isa-a64-fpsimd", "bash tests/test_isa_a64_fpsimd.sh", 2.6),
        Suite("test-abi", "bash tests/test_abi.sh", 2.4),
        Suite("test-gc-discovery", "bash tests/test_gc_discovery.sh", 0.6),
        Suite("test-abi-registry", "python3 tests/test_abi_registry.py", 1.0),
        Suite("test-i386-contracts", "bash tests/test_i386_contracts.sh", 0.3),
        Suite("test-i386-elf", "bash tests/test_elf32_obj.sh && bash tests/test_i386_reloc.sh", 0.7),
        Suite("test-i386-coff", "bash tests/test_coff32_obj.sh && bash tests/test_stdcall_i386.sh", 1.0),
        Suite("test-i386-interop", "bash tests/test_export_i386.sh && bash tests/test_i386_interop.sh", 0.7),
        Suite("test-i386-heap", "bash tests/test_i386_heap.sh", 0.5),
        Suite("test-i386-net", "bash tests/test_i386_net.sh", 0.5),
        Suite("test-i386-lock", "bash tests/test_i386_lock.sh", 2.0),
        Suite("test-i386-proc", "bash tests/test_i386_proc.sh", 2.2),
        Suite("test-i386-async-file", "bash tests/test_i386_async_file.sh", 1.0),
        Suite("test-i386-defogger", "bash tests/defogger/test_issue283.sh && python3 tests/defogger/test_sapphire_pe32.py", 1.0),
        Suite("test-i386-operands", "bash tests/defogger/test_issue283_address.sh && bash tests/defogger/test_issue283_flags.sh", 1.0),
        Suite("test-defogger-windows", "bash tests/defogger/test_issue308.sh", 0.6),
        Suite("test-defogger-unified", "bash tests/defogger/test_unified_defogger.sh", 3.0),
        Suite("test-defogger-backtrace", "bash tests/defogger/test_issue300.sh", 1.0),
        Suite("test-defogger-memory", "bash tests/defogger/test_memory.sh", 0.3),
        Suite("test-defogger-attach", "python3 tests/defogger/test_attach_threads.py ./defogger", 2.0),
        Suite("test-defogger-alloc-signals", "python3 tests/defogger/test_alloc_signal.py", 6.0),
        Suite("test-defogger-allocation", "bash tests/defogger/test_alloc_track.sh && python3 tests/defogger/test_allocation_model.py", 5.0),
        Suite("test-std-os-net-bind", "bash tests/test_std_os_net_bind.sh", 0.8),
        Suite("test-std-os-async-file", "bash tests/test_std_os_async_file.sh", 2.0),
        Suite("test-std-atomic-file", "bash tests/test_std_atomic_file.sh", 0.4),
        Suite("test-std-os-lock", "bash tests/test_std_os_lock.sh", 4.0),
        Suite("test-std-proc-detached", "bash tests/test_std_proc_detached.sh", 0.5),
        Suite("test-defogger-context", "bash tests/defogger/test_issue282.sh && python3 tests/defogger/test_context_i386.py && python3 tests/defogger/test_context_resident.py", 1.0),
        Suite("test-std", "bash tests/test_std.sh", 2.2),
        Suite("test-std-linux-fs", "bash tests/test_std_linux_fs.sh", 1.5),
        Suite("test-std-os-fs-ext", "bash tests/test_std_os_fs_ext.sh", 2.0),
        Suite("test-std-os-posix", "bash tests/test_std_os_posix.sh", 2.0),
        Suite("test-std-vm", "bash tests/test_std_vm.sh", 1.5),
        Suite("test-std-buffer-vm", "bash tests/test_std_buffer_vm.sh", 1.5),
        Suite("test-no-draw2d-imports", "bash tests/test_no_draw2d_imports.sh", 0.2),
        Suite("test-docs-reader-journey", "bash tests/test_docs_reader_journey.sh", 1.5),
        Suite("test-std-pin-safety", "bash tests/test_std_pin_safety.sh", 1.0),
        Suite("test-prune-align", "bash tests/test_prune_align.sh", 1.5),
        Suite("test-layout-retry", "python3 tests/test_layout_retry.py", 0.5),
        Suite("test-pic", "bash tests/test_pic.sh", 1.0),
        Suite("test-std-sysfont", "bash tests/test_std_sysfont.sh", 1.5),
        Suite("test-std-os-dialog", "bash tests/test_std_os_dialog.sh", 1.5),
        Suite("test-std-glyf", "bash tests/test_std_glyf.sh", 1.5),
        Suite("test-std-glyf3", "bash tests/test_std_glyf3.sh", 1.5),
        Suite("test-std-glyf3-convert", "bash tests/test_std_glyf3_convert.sh", 1.5),
        Suite("test-glyf-cli", "bash tests/test_glyf_cli.sh", 1.0),
        Suite("test-std-glyf3-svg", "bash tests/test_std_glyf3_svg.sh", 1.5),
        Suite("test-std-writer", "bash tests/test_std_writer.sh", 1.0),
        Suite("test-std-svg", "bash tests/test_std_svg.sh", 1.0),
        Suite("test-std-sfnt", "bash tests/test_std_sfnt.sh", 1.0),
        Suite("test-std-storage-prims", "bash tests/test_std_storage_prims.sh", 1.5),
        Suite("test-std-core-plumbing", "bash tests/test_std_core_plumbing.sh", 1.5),
        Suite("test-std-win64-core", "bash tests/test_std_win64_core.sh", 2.0),
        Suite("test-std-win64-codecs", "bash tests/test_std_win64_codecs.sh", 2.5),
        Suite("test-std-cli", "bash tests/test_std_cli.sh", 1.5),
        Suite("test-std-chacha20", "bash tests/test_std_chacha20.sh", 1.5),
        Suite("test-std-csprng", "bash tests/test_std_csprng.sh", 1.5),
        Suite("test-std-tui-epoll", "bash tests/test_std_tui_epoll.sh", 1.5),
        Suite("test-std-math-ops", "bash tests/test_std_math_ops.sh", 1.5),
        Suite("test-std-checked-prefix", "bash tests/test_std_checked_conv_prefix.sh", 0.3),
        Suite("test-std-checked-model", "python3 tests/test_checked_conv_model.py", 0.5),
        Suite("test-std-siphash-keyed", "bash tests/test_std_siphash_keyed.sh", 1.5),
        Suite("test-std-bigint", "bash tests/test_std_bigint.sh", 2.0),
        Suite("test-std-bigrat", "bash tests/test_std_bigrat.sh", 2.0),
        Suite("test-std-softfp", "bash tests/test_std_softfp.sh", 2.0),
        Suite("test-std-poly", "bash tests/test_std_poly.sh", 2.0),
        Suite("test-std-immix-tzif", "bash tests/test_std_immix_tzif.sh", 2.0),
        Suite("test-std-atomic", "bash tests/test_std_atomic.sh", 1.5),
        Suite("test-std-jit-slab", "bash tests/test_std_jit_slab.sh", 1.5),
        Suite("test-std-jit", "bash tests/test_std_jit.sh", 2.0),
        Suite("test-std-code-scan", "bash tests/test_std_code_scan.sh", 3.0),
        Suite("test-std-parse-f64-exact", "bash tests/test_std_parse_f64_exact.sh", 2.0),
        Suite("test-std-time-calendar", "bash tests/test_std_time_calendar.sh", 2.0),
        Suite("test-std-time-date", "bash tests/test_std_time_date.sh", 1.5),
        Suite("test-std-time-timer", "bash tests/test_std_time_timer.sh", 1.5),
        Suite("test-std-unicode-ext", "bash tests/test_std_unicode_ext.sh", 2.5),
        Suite("test-std-unicode-props", "bash tests/test_std_unicode_props.sh", 1.5),
        Suite("test-std-unicode-utf", "bash tests/test_std_unicode_utf.sh", 1.5),
        Suite("test-std-unicode-grapheme", "bash tests/test_std_unicode_grapheme.sh", 2.0),
        Suite("test-check-config", "bash tests/test_check_config.sh", 1.0),
        Suite("test-lexer-toml-fastpath", "bash tests/test_lexer_toml_fastpath.sh", 1.0),
        Suite("test-resolve", "bash tests/test_resolve.sh", 1.5),
        Suite("test-local-packages", "bash tests/test_packages_331.sh && bash tests/hydro/test_packages.sh", 1.5),
        Suite("test-link-plan", "bash tests/test_link_329.sh", 1.5),
        Suite("test-link-manual", "bash tests/test_link_343.sh", 2.0),
        Suite("test-std-archive", "bash tests/test_std_archive.sh", 2.0),
        Suite("test-std-sha512", "bash tests/test_std_sha512.sh", 1.5),
        Suite("test-std-x25519", "bash tests/test_std_x25519.sh", 2.0),
        Suite("test-std-ed25519", "bash tests/test_std_ed25519.sh", 2.5),
        Suite("test-std-storage", "bash tests/test_std_storage.sh", 2.0),
        Suite("test-std-storage-6abi", "bash tests/test_std_storage_6abi.sh", 2.0),
        Suite("test-std-toml-tui", "bash tests/test_std_toml_tui.sh", 1.5),
        Suite("test-std-toml-json-ext", "bash tests/test_std_toml_json_ext.sh", 2.0),
        Suite("test-std-toml-turbo", "bash tests/test_std_toml_turbo.sh", 3.0),
        Suite("test-std-noise", "bash tests/test_std_noise.sh", 2.0),
        Suite("test-std-noise-ikpsk2", "bash tests/test_std_noise_ikpsk2.sh", 2.0),
        Suite("test-std-cbor", "bash tests/test_std_cbor.sh", 1.5),
        Suite("test-std-gfx-noise-y4m", "bash tests/test_std_gfx_noise_y4m.sh", 3.0),
        Suite("test-std-gfx-gif-env", "bash tests/test_std_gfx_gif_env.sh", 3.0),
        Suite("test-std-crypto-win64", "bash tests/test_std_crypto_win64_171.sh", 3.0),
        Suite("test-std-sync-proc", "bash tests/test_std_sync_proc.sh", 2.0),
        Suite("test-std-os-thread-sync", "bash tests/test_std_os_thread_sync.sh", 2.0),
        Suite("test-std-os-poll", "bash tests/test_std_os_poll.sh", 2.5),
        Suite("test-std-os-time-poll", "bash tests/test_std_os_time_poll.sh", 3.0),
        Suite("test-std-os-watch", "bash tests/test_std_os_watch.sh", 2.5),
        Suite("test-std-os-net-ext", "bash tests/test_std_os_net_ext.sh", 3.0),
        Suite("test-std-proc-net-ext", "bash tests/test_std_proc_net_ext.sh", 3.0),
        Suite("test-std-config-dir", "bash tests/test_std_config_dir.sh", 2.0),
        Suite("test-std-slab", "bash tests/test_std_slab.sh", 1.5),
        Suite("test-std-ds", "bash tests/test_std_ds.sh", 1.5),
        Suite("test-std-ds-ext", "bash tests/test_std_ds_ext.sh", 1.5),
        Suite("test-std-ds-omap", "bash tests/test_std_ds_omap.sh", 1.5),
        Suite("test-std-alloc-seg", "bash tests/test_std_alloc_seg.sh", 1.5),
        Suite("test-std-vec-outbuf", "bash tests/test_std_vec_outbuf.sh", 1.5),
        Suite("test-std-heap", "bash tests/test_std_heap.sh", 1.5),
        Suite("test-std-egraph", "bash tests/test_std_egraph.sh", 1.5),
        Suite("test-std-ds-v2", "bash tests/test_std_ds_v2.sh", 2.5),
        Suite("test-std-rangemap", "bash tests/test_std_rangemap.sh", 1.5),
        Suite("test-std-json-fp", "bash tests/test_std_json_fp.sh", 1.5),
        Suite("test-std-json-simd", "bash tests/test_std_json_simd.sh", 2.0),
        Suite("test-std-thread-linux", "bash tests/test_std_thread_linux.sh", 1.5),
        Suite("test-std-pty-linux", "bash tests/test_std_pty_linux.sh", 1.5),
        Suite("test-std-vt", "bash tests/test_std_vt.sh", 1.5),
        Suite("test-std-icon", "bash tests/test_std_icon.sh", 1.5),
        Suite("test-std-unicode-xkb", "bash tests/test_std_unicode_xkb.sh", 1.5),
        Suite("test-std-hydro-simd-portable", "bash tests/test_std_hydro_simd_portable.sh", 1.5),
        Suite("test-std-gfx-2d", "bash tests/test_std_gfx_2d.sh", 1.5),
        Suite("test-std-vex", "bash tests/test_std_vex.sh", 2.0),
        Suite("test-std-vpk2", "bash tests/test_std_vpk2.sh", 2.0),
        Suite("test-std-gfx-ui-ext", "bash tests/test_std_gfx_ui_ext.sh", 1.5),
        Suite("test-std-gfx-geom", "bash tests/test_std_gfx_geom.sh", 1.5),
        Suite("test-std-gfx-sdf", "bash tests/test_std_gfx_sdf.sh", 1.5),
        Suite("test-std-gfx-aspect", "bash tests/test_std_gfx_aspect.sh", 1.5),
        Suite("test-std-qoi", "bash tests/test_std_qoi.sh", 1.5),
        Suite("test-std-math-fmt-float", "bash tests/test_std_math_fmt_float.sh", 2.0),
        Suite("test-std-math-f64-bits", "bash tests/test_std_math_f64_bits.sh", 2.0),
        Suite("test-std-fmt-shortest", "bash tests/test_std_fmt_shortest.sh", 2.0),
        Suite("test-std-f16", "bash tests/test_std_f16.sh", 2.0),
        Suite("test-std-net-web", "bash tests/test_std_net_web.sh", 1.5),
        Suite("test-std-pki-http1", "bash tests/test_std_pki_http1.sh", 2.0),
        Suite("test-std-http2", "bash tests/test_std_http2.sh", 2.0),
        Suite("test-std-quic", "bash tests/test_std_quic.sh", 3.0),
        Suite("test-std-http3", "bash tests/test_std_http3.sh", 2.0),
        Suite("test-std-net-core", "bash tests/test_std_net_core.sh", 1.5),
        Suite("test-std-net-udp", "bash tests/test_std_net_udp.sh", 1.5),
        Suite("test-std-stun", "bash tests/test_std_stun.sh", 1.5),
        Suite("test-std-tcp6-peer", "bash tests/test_std_tcp6_peer.sh", 1.5),
        Suite("test-std-tun", "bash tests/test_std_tun.sh", 1.5),
        Suite("test-std-net-ca-bundle", "bash tests/test_std_net_ca_bundle.sh", 1.5),
        Suite("test-std-net-wire", "bash tests/test_std_net_wire.sh", 1.5),
        Suite("test-std-virt-abi", "bash tests/test_std_virt_abi.sh", 2.0),
        Suite("test-std-vm-mirror", "bash tests/test_std_vm_mirror.sh", 2.0),
        Suite("test-std-sandbox", "bash tests/test_std_sandbox.sh", 2.0),
        Suite("test-std-rfb-rsp", "bash tests/test_std_rfb_rsp.sh", 2.0),
        Suite("test-std-fw-build", "bash tests/test_std_fw_build.sh", 2.0),
        Suite("test-std-display-usb", "bash tests/test_std_display_usb.sh", 2.0),
        Suite("test-std-display-intel", "bash tests/test_std_display_intel.sh", 2.0),
        Suite("test-std-usb-ext", "bash tests/test_std_usb_ext.sh", 2.0),
        Suite("test-std-hw", "bash tests/test_std_hw.sh", 2.0),
        Suite("test-std-hw-iommu", "bash tests/test_std_hw_iommu.sh", 2.0),
        Suite("test-std-virtio-gpu", "bash tests/test_std_virtio_gpu.sh", 2.0),
        Suite("test-std-hw-nic", "bash tests/test_std_hw_nic.sh", 3.0),
        Suite("test-std-gpu-intel-abi", "bash tests/test_std_gpu_intel_abi.sh", 2.0),
        Suite("test-std-gpu-intel-eu", "bash tests/test_std_gpu_intel_eu.sh", 4.0),
        Suite("test-std-gpu-intel-cmd", "bash tests/test_std_gpu_intel_cmd.sh", 3.0),
        Suite("test-std-gpu-intel-e2e", "bash tests/test_std_gpu_intel_e2e.sh", 4.0),
        Suite("test-std-gpu-intel", "bash tests/test_std_gpu_intel.sh", 3.0),
        Suite("test-std-gpu-nvidia-abi", "bash tests/test_std_gpu_nvidia_abi.sh", 2.0),
        Suite("test-std-gpu-nvidia-sass", "bash tests/test_std_gpu_nvidia_sass.sh", 4.0),
        Suite("test-std-gpu-nvidia-sass64", "bash tests/test_std_gpu_nvidia_sass64.sh", 4.0),
        Suite("test-std-gpu-nvidia-cmd", "bash tests/test_std_gpu_nvidia_cmd.sh", 3.0),
        Suite("test-std-gpu-nvidia", "bash tests/test_std_gpu_nvidia.sh", 3.0),
        Suite("test-std-gpu-nvidia-legacy", "bash tests/test_std_gpu_nvidia_legacy.sh", 4.0),
        Suite("test-std-gpu-gfx-6abi", "bash tests/test_std_gpu_gfx_6abi.sh", 3.0),
        Suite("test-gpu-amd-sgpr", "bash tests/test_gpu_amd_sgpr.sh", 2.0),
        Suite("test-gpu-spirv-unif", "bash tests/test_gpu_spirv_unif.sh", 2.0),
        Suite("test-std-gfx-dual", "bash tests/test_std_gfx_dual.sh", 2.5),
        Suite("test-std-gfx-parity", "bash tests/test_std_gfx_parity.sh", 3.0),
        Suite("test-std-gfx-win64", "bash tests/test_std_gfx_win64.sh", 2.5),
        Suite("test-std-gfx-3d-ext", "bash tests/test_std_gfx_3d_ext.sh", 2.5),
        Suite("test-std-math-fixed", "bash tests/test_std_math_fixed.sh", 2.0),
        Suite("test-std-gfx-jpeg", "bash tests/test_std_gfx_jpeg.sh", 2.5),
        Suite("test-std-image-wave0", "bash tests/test_std_image_wave0.sh", 3.0),
        Suite("test-std-image-wave1a", "bash tests/test_std_image_wave1a.sh", 3.5),
        Suite("test-std-image-wave2", "bash tests/test_std_image_wave2.sh", 5.0),
        Suite("test-std-image-wave3", "bash tests/test_std_image_wave3.sh", 6.0),
        Suite("test-std-image-wave4", "bash tests/test_std_image_wave4.sh", 6.0),
        Suite("test-std-gfx-blur-surface", "bash tests/test_std_gfx_blur_surface.sh", 2.5),
        Suite("test-std-bifrost-pixel", "bash tests/test_std_bifrost_pixel.sh", 2.5),
        Suite("test-std-bifrost-motion", "bash tests/test_std_bifrost_motion.sh", 2.5),
        Suite("test-std-milotic-upstreams", "bash tests/test_std_milotic_upstreams.sh", 3.5),
        Suite("test-std-arena-vm", "bash tests/test_std_arena_vm.sh", 2.0),
        Suite("test-std-atomic-publish", "bash tests/test_std_atomic_publish.sh", 2.5),
        Suite("test-std-image-scale", "bash tests/test_std_image_scale.sh", 3.0),
        Suite("test-std-image-hdr-post", "bash tests/test_std_image_hdr_post.sh", 3.5),
        Suite("test-std-image-metrics", "bash tests/test_std_image_metrics.sh", 3.5),
        Suite("test-std-image-geometry", "bash tests/test_std_image_geometry.sh", 3.5),
        Suite("test-std-scene-stl-obj", "bash tests/test_std_scene_stl_obj.sh", 2.5),
        Suite("test-std-scene-gltf-rt", "bash tests/test_std_scene_gltf_rt.sh", 2.5),
        Suite("test-std-scene-ply-vox-spz", "bash tests/test_std_scene_ply_vox_spz.sh", 3.0),
        Suite("test-std-scene-3mf-bvh-usda-blend", "bash tests/test_std_scene_3mf_bvh_usda_blend.sh", 3.5),
        Suite("test-std-poly2d-bvh2-pbr", "bash tests/test_std_poly2d_bvh2_pbr.sh", 3.0),
        Suite("test-std-scene-topo-uv-skin", "bash tests/test_std_scene_topo_uv_skin.sh", 3.5),
        Suite("test-std-ds-cow-trie-mcp", "bash tests/test_std_ds_cow_trie_mcp.sh", 2.5),
        Suite("test-std-aes-gcm", "bash tests/test_std_aes_gcm.sh", 2.0),
        Suite("test-std-p256", "bash tests/test_std_p256.sh", 2.5),
        Suite("test-std-p384", "bash tests/test_std_p384.sh", 3.0),
        Suite("test-std-rsa-verify", "bash tests/test_std_rsa_verify.sh", 2.5),
        Suite("test-std-crypto-ext", "bash tests/test_std_crypto_ext.sh", 3.5),
        Suite("test-std-crypto-hashes", "bash tests/test_std_crypto_hashes.sh", 3.0),
        Suite("test-std-crypto-aes", "bash tests/test_std_crypto_aes.sh", 3.5),
        Suite("test-std-aes-simd", "bash tests/test_std_aes_simd.sh", 3.5),
        Suite("test-std-crypto-simd", "bash tests/test_std_crypto_simd.sh", 3.5),
        Suite("test-std-crypto-compress-compose", "bash tests/test_std_crypto_compress_compose.sh", 6.0),
        Suite("test-std-crypto-ciphers-a", "bash tests/test_std_crypto_ciphers_a.sh", 3.0),
        Suite("test-std-crypto-ciphers-b", "bash tests/test_std_crypto_ciphers_b.sh", 2.5),
        Suite("test-std-crypto-kdf", "bash tests/test_std_crypto_kdf.sh", 4.0),
        Suite("test-std-crypto-bcrypt", "bash tests/test_std_crypto_bcrypt.sh", 3.0),
        Suite("test-std-crypto-ecc-ext", "bash tests/test_std_crypto_ecc_ext.sh", 5.0),
        Suite("test-std-crypto-mlkem", "bash tests/test_std_crypto_mlkem.sh", 4.0),
        Suite("test-std-crypto-legacy-hashes-a", "bash tests/test_std_crypto_legacy_hashes_a.sh", 3.0),
        Suite("test-std-crypto-legacy-hashes-b", "bash tests/test_std_crypto_legacy_hashes_b.sh", 3.0),
        Suite("test-std-crypto-legacy-ciphers-a", "bash tests/test_std_crypto_legacy_ciphers_a.sh", 3.0),
        Suite("test-std-crypto-legacy-ciphers-b", "bash tests/test_std_crypto_legacy_ciphers_b.sh", 3.0),
        Suite("test-std-crypto-classical", "bash tests/test_std_crypto_classical.sh", 3.0),
        Suite("test-std-asn1-pem", "bash tests/test_std_asn1_pem.sh", 1.5),
        Suite("test-std-enc-bits", "bash tests/test_std_enc_bits.sh", 2.0),
        Suite("test-std-hash-crc", "bash tests/test_std_hash_crc.sh", 2.5),
        Suite("test-std-hash-fast", "bash tests/test_std_hash_fast.sh", 2.5),
        Suite("test-std-hash-ext", "bash tests/test_std_hash_ext.sh", 3.0),
        Suite("test-std-hash-perf", "bash tests/test_std_hash_perf.sh", 3.0),
        Suite("test-std-core-enc", "bash tests/test_std_core_enc.sh", 3.0),
        Suite("test-std-enc-ans", "bash tests/test_std_enc_ans.sh", 3.0),
        Suite("test-std-deflate-gemm", "bash tests/test_std_deflate_gemm.sh", 2.0),
        Suite("test-std-deflate-stream", "bash tests/test_std_deflate_stream.sh", 2.0),
        Suite("test-std-compress-ext", "bash tests/test_std_compress_ext.sh", 267.0),
        Suite("test-std-compress-fast", "bash tests/test_std_compress_fast.sh", 3.5),
        Suite("test-std-compress-lzma-d64", "bash tests/test_std_compress_lzma_d64.sh", 4.0),
        Suite("test-std-compress-brotli", "bash tests/test_std_compress_brotli.sh", 4.5),
        Suite("test-std-compress-legacy-a", "bash tests/test_std_compress_legacy_a.sh", 3.5),
        Suite("test-std-compress-legacy-b", "bash tests/test_std_compress_legacy_b.sh", 4.0),
        Suite("test-std-corphish-core", "bash tests/test_std_corphish_core.sh", 3.0),
        Suite("test-std-corphish-entropy", "bash tests/test_std_corphish_entropy.sh", 3.0),
        Suite("test-std-corphish-mid", "bash tests/test_std_corphish_mid.sh", 4.0),
        Suite("test-std-corphish-crabhammer", "bash tests/test_std_corphish_crabhammer.sh", 4.5),
        Suite("test-std-corphish", "bash tests/test_std_corphish.sh", 27.0),
        Suite("test-std-whismur", "bash tests/test_std_whismur.sh", 3.0),
        Suite("test-std-audio-core", "bash tests/test_std_audio_core.sh", 2.5),
        Suite("test-std-audio-containers", "bash tests/test_std_audio_containers.sh", 2.5),
        Suite("test-std-audio-dsp-mixer", "bash tests/test_std_audio_dsp_mixer.sh", 3.0),
        Suite("test-std-audio-spatial", "bash tests/test_std_audio_spatial.sh", 3.5),
        Suite("test-std-audio-lossless", "bash tests/test_std_audio_lossless.sh", 3.5),
        Suite("test-std-audio-mp3-vorbis", "bash tests/test_std_audio_mp3_vorbis.sh", 3.5),
        Suite("test-std-audio-opus", "bash tests/test_std_audio_opus.sh", 4.0),
        Suite("test-std-audio-e2e", "bash tests/test_std_audio_e2e.sh", 4.0),
        Suite("test-std-audio-ext", "bash tests/test_std_audio_ext.sh", 3.0),
        Suite("test-std-audio-ruby-spectrum", "bash tests/test_std_audio_ruby_spectrum.sh", 3.0),
        Suite("test-std-spk", "bash tests/test_std_spk.sh", 3.0),
        Suite("test-std-tex", "bash tests/test_std_tex.sh", 4.0),
        Suite("test-std-mex", "bash tests/test_std_mex.sh", 4.0),
        Suite("test-std-zstd", "bash tests/test_std_zstd.sh", 2.5),
        Suite("test-std-window", "bash tests/test_std_window.sh", 2.5),
        Suite("test-std-window-dpi", "bash tests/test_std_window_dpi.sh", 2.5),
        Suite("test-std-window-ext", "bash tests/test_std_window_ext.sh", 3.0),
        Suite("test-std-elf64-wx3", "bash tests/test_std_elf64_wx3.sh", 1.5),
        Suite("test-std-macho64-bss", "bash tests/test_std_macho64_bss.sh", 1.5),
        Suite("test-macho-jit-sign", "bash tests/test_macho_jit_sign.sh", 2.0),
        Suite("test-std-host-exe", "bash tests/test_std_host_exe.sh", 1.5),
        Suite("test-std-macho-gui-exe", "bash tests/test_std_macho_gui_exe.sh", 2.0),
        Suite("test-obj-macho-coff", "bash tests/test_obj_macho_coff.sh", 3.0),
        Suite("test-export", "bash tests/test_export.sh", 8.0),
        Suite("test-std-darwin-exe-path", "bash tests/test_std_darwin_exe_path.sh", 2.0),
        Suite("test-std-darwin-parity", "bash tests/test_std_darwin_parity.sh", 2.5),
        Suite("test-std-darwin-x64", "bash tests/test_std_darwin_x64.sh", 2.5),
        Suite("test-check-kernel-gates", "bash tests/test_check_kernel_gates.sh", 2.0),
        Suite("test-alias-clobber-v2", "bash tests/test_alias_clobber_v2.sh", 2.0),
        Suite("test-check-hw-models", "bash tests/test_check_hw_models.sh", 2.0),
        Suite("test-bitfield", "bash tests/test_bitfield.sh", 1.5),
        Suite("test-portable-hw", "bash tests/test_portable_hw.sh && bash tests/test_portable_fp_ops.sh", 2.5),
        Suite("test-exe", "bash tests/test_exe.sh", 3.0),
        Suite("test-exe-seams", "bash tests/test_exe_seams.sh", 10.0),
        Suite("test-exe-dep0", "bash tests/test_exe_dep0.sh", 3.5),
        Suite("test-exe-sign-cli", "bash tests/test_exe_sign_cli.sh", 3.5),
        Suite("test-exe-ops", "bash tests/test_exe_ops.sh", 4.0),
        Suite("test-exe-lib", "bash tests/test_exe_lib.sh", 3.5),
        Suite("test-std-exe-sig0", "bash tests/test_std_exe_sig0.sh", 3.0),
        Suite("test-std-exe-load", "bash tests/test_std_exe_load.sh", 3.0),
        Suite("test-ruby-exe", "bash tests/test_ruby_exe.sh", 4.0),
        Suite("test-versioning", "bash tests/test_versioning.sh && ./sapphire std-manifest --check", 127.0),
        Suite("check-hydro-sources", "python3 tools/m8_inventory.py --check", 0.3),
        Suite("m7-inventory", "python3 tools/src_m7_inventory.py --check", 1.0),
        Suite("test-hydro-prov", "bash tests/test_hydro_prov.sh", 2.5),
        Suite("test-std-hydro-ffi-surface", "bash tests/test_std_hydro_ffi_surface.sh", 4.0),
        Suite("test-hydro-inline-params", "bash tests/hydro/test_inline_and_params.sh", 3.0),
        Suite("test-hydro-byte-simd", "bash tests/hydro/test_byte_simd_277.sh", 1.0),
        Suite("test-hydro-reg-local", "bash tests/hydro/test_hydro_reg_local.sh", 1.0),
        Suite("test-hydro-ambiguous-ops", "bash tests/hydro/test_ambiguous_ops_296.sh", 0.3),
        Suite("test-addr-region-emit-hydro-depfile", "bash tests/test_addr_region_emit_and_hydro_depfile.sh", 2.5),
        Suite("test-hydro-opt-m4b", "bash tests/hydro/test_opt_m4b.sh", 2.0),
        Suite("test-std-x509", "bash tests/test_std_x509.sh", 3.0),
        Suite("test-std-tls13-record", "bash tests/test_std_tls13_record.sh", 2.0),
        Suite("test-std-tls13-https", "bash tests/test_std_tls13_https.sh", 6.0),
        Suite("test-std-tls-hardened", "bash tests/test_std_tls_hardened.sh", 3.0),
        Suite("test-std-tls12", "bash tests/test_std_tls12.sh", 3.0),
        Suite("test-std-tls-unified", "bash tests/test_std_tls_unified.sh", 3.5),
        Suite("test-std-http-util", "bash tests/test_std_http_util.sh", 1.5),
        Suite("test-std-net-client", "bash tests/test_std_net_client.sh", 3.5),
        Suite("test-std-net-deadlines", "bash tests/test_std_net_client_timeouts.sh", 1.5),
        Suite("test-std-png-wav", "bash tests/test_std_png_wav.sh", 2.0),
        Suite("test-std-win32-pe", "bash tests/test_std_win32_pe.sh", 2.5),
        Suite("test-std-win32-io", "bash tests/test_std_win32_io.sh", 2.5),
        Suite("test-std-win32-fs-proc", "bash tests/test_std_win32_fs_proc.sh", 2.5),
        Suite("test-std-win32-sync-net", "bash tests/test_std_win32_sync_net.sh", 2.5),
        Suite("test-std-win32-window", "bash tests/test_std_win32_window.sh", 2.0),
        Suite("test-std-linux-window", "bash tests/test_std_linux_window.sh", 2.5),
        Suite("test-crypto-net", "bash tests/test_crypto_net.sh", 2.0),
        Suite("test-obj", "bash tests/test_obj.sh", 1.5),
        Suite("test-seed-abi", "bash tests/test_seed_abi.sh", 0.9),
        Suite("test-spine", "bash tests/spine/run.sh", 0.7),
        Suite("test-hydro", "bash tests/hydro/run.sh && bash tests/hydro/test_interop.sh && bash tests/hydro/test_phase1b.sh && bash tests/hydro/test_float_cf.sh && bash tests/hydro/test_shader.sh && bash tests/hydro/test_shader_full.sh && bash tests/hydro/test_tier1_regalloc.sh && bash tests/hydro/test_shifts_clobbers.sh && bash tests/hydro/test_imports_structs.sh && bash tests/hydro/test_modules.sh && bash tests/hydro/test_reexport.sh && bash tests/hydro/test_sys_intrinsics.sh && bash tests/hydro/test_alias_interop.sh && bash tests/hydro/test_peephole_prov.sh && bash tests/hydro/test_codegen_156.sh && bash tests/hydro/test_float_opt_158.sh && bash tests/hydro/test_agg_copy_161.sh && bash tests/hydro/test_abi6_163.sh && bash tests/hydro/test_simd_vec_164.sh && bash tests/hydro/test_tooling_167.sh && bash tests/hydro/test_lang_165.sh && bash tests/hydro/test_match_obj.sh && bash tests/hydro/test_m1_hardening.sh && bash tests/hydro/test_m2_sema_interop.sh && bash tests/hydro/test_m3_codegen.sh && bash tests/hydro/test_m4_shader.sh && bash tests/hydro/test_m5_scale_perf.sh && bash tests/hydro/test_adversarial_m5.sh && bash tests/hydro/test_m6_inliner.sh && bash tests/hydro/test_m7_gp_spills.sh && bash tests/hydro/test_opt_m3a.sh && bash tests/hydro/test_opt_m3b.sh && bash tests/hydro/test_far_rodata_a64.sh && bash tests/hydro/test_lint_fmt_clean.sh", 30.0),
        Suite("test-privisa", "bash tests/test_privisa.sh", 0.4),
        Suite("test-seed-advise-callbacks", "bash tests/test_seed_advise_callbacks.sh", 0.4),
        Suite("test-assert-distinct", "bash tests/test_assert_distinct.sh", 0.4),
        Suite("test-imports", "bash tests/test_imports.sh", 0.2),
        Suite("test-advise-callbacks", "bash tests/test_advise_callbacks.sh", 0.1),
        Suite("test-advise-fmt", "bash tests/test_advise_fmt.sh", 1.5),
        Suite("test-advise-lint", "bash tests/test_advise_lint.sh", 1.5),
        Suite("test-abi-alias-flow", "python3 tests/test_alias_flow.py && bash tests/test_win64_numeric_abi.sh", 0.6),
        Suite("test-advise-157", "bash tests/test_advise_157.sh", 2.0),
        Suite("test-advise-266", "bash tests/test_advise_266.sh", 2.0),
        Suite("test-addr-stack-265", "bash tests/test_addr_stack_265.sh", 2.0),
        Suite("test-gpu-bindless-168", "bash tests/test_gpu_bindless_168.sh", 5.0),
        Suite("test-std-gfx-facade-170", "bash tests/test_std_gfx_facade.sh", 5.0),
        Suite("test-std-bifrost", "bash tests/test_std_bifrost.sh", 5.0),
        Suite("test-std-bifrost-live", "bash tests/test_std_bifrost_live.sh", 5.0),
        Suite("test-std-bifrost-safemode-live", "bash tests/test_std_bifrost_safemode_live.sh", 5.0),
        Suite("test-vapor-bifrost-amd", "bash tests/test_vapor_bifrost_amd.sh", 8.0),
        Suite("test-std-bifrost-scene", "bash tests/test_std_bifrost_scene.sh", 5.0),
        Suite("test-bifrost-cpu", "bash tests/test_bifrost_cpu.sh", 8.0),
        Suite("test-bifrost-cpu-raster", "bash tests/test_bifrost_cpu_raster.sh", 6.0),
        Suite("test-bifrost-218", "bash tests/test_bifrost_218.sh", 6.0),
        Suite("test-bifrost-220-cad", "bash tests/test_bifrost_220_cad.sh", 6.0),
        Suite("test-bifrost-230-231-232", "bash tests/test_bifrost_230_231_232.sh", 6.0),
        Suite("test-bifrost-241", "bash tests/test_bifrost_241.sh", 4.0),
        Suite("test-bifrost-three-cpu", "bash tests/test_bifrost_three_cpu.sh", 8.0),
        Suite("test-vapor-bifrost-cpu", "bash tests/test_vapor_bifrost_cpu.sh", 8.0),
        Suite("test-bifrost-adreno-live", "bash tests/test_bifrost_adreno_live.sh", 6.0),
        Suite("test-vapor-bifrost-adreno", "bash tests/test_vapor_bifrost_adreno.sh", 10.0),
        Suite("test-amd-pm4-safety", "bash tests/test_amd_pm4_safety.sh", 2.0),
        Suite("test-vapor-pm4-shadow", "bash tests/test_vapor_pm4_shadow.sh", 5.0),
        Suite("test-bifrost-defogger", "bash tests/test_bifrost_defogger.sh", 5.0),
        Suite("test-bifrost-6abi-parity", "bash tests/test_bifrost_6abi_parity.sh", 5.0),
        Suite("test-bifrost-ui2d-live", "bash tests/test_bifrost_ui2d_live.sh", 5.0),
        Suite("test-bifrost-scene-game", "bash tests/test_bifrost_scene_game.sh", 5.0),
        Suite("test-bifrost-ergo", "bash tests/test_bifrost_ergo.sh", 6.0),
        Suite("test-bifrost-tex-wrap", "bash tests/test_bifrost_tex_wrap.sh", 6.0),
        Suite("test-bifrost-tex-scratch", "bash tests/test_bifrost_tex_scratch.sh", 5.0),
        Suite("test-wave1-regressions", "bash tests/hydro/test_wave1_regressions.sh", 3.0),
        Suite("test-hydro-build-includes-opt-debug", "bash tests/hydro/test_build_includes_opt_debug.sh", 4.0),
        Suite("test-std-autolink-ergo-scan-parse", "bash tests/hydro/test_std_autolink_ergo_scan_parse.sh", 8.0),
        Suite("test-std-mex-vextra", "bash tests/test_std_mex_vextra.sh", 3.0),
        Suite("test-std-os-poll-hydro", "bash tests/test_std_os_poll_hydro.sh", 3.0),
        Suite("test-std-os-fs-io-hydro", "bash tests/test_std_os_fs_io_hydro.sh", 3.0),
        Suite("test-std-os-net-hydro", "bash tests/test_std_os_net_hydro.sh", 3.0),
        Suite("test-std-os-thread-sync-hydro", "bash tests/test_std_os_thread_sync_hydro.sh", 3.0),
        Suite("test-std-os-proc-hydro", "bash tests/test_std_os_proc_hydro.sh", 3.0),
        Suite("test-std-tui-session-hydro", "bash tests/test_std_tui_session_hydro.sh", 3.0),
        Suite("test-std-os-window-deadline", "bash tests/test_std_os_window_deadline.sh", 3.0),
        Suite("test-std-os-vm-jit", "bash tests/test_std_os_vm_jit.sh", 3.0),
        Suite("test-std-bytecursor", "bash tests/test_std_bytecursor.sh", 3.0),
        Suite("test-std-fs-positional", "bash tests/test_std_fs_positional.sh", 5.0),
        Suite("test-std-fs-metadata", "bash tests/test_std_fs_metadata.sh", 5.0),
        Suite("test-std-fs-open-identity", "bash tests/test_std_fs_open_identity.sh", 5.0),
        Suite("test-std-net-local-ipc", "bash tests/test_std_net_local_ipc.sh", 4.0),
        Suite("test-std-vm-headroom", "bash tests/test_std_vm_headroom.sh", 4.0),
        Suite("test-std-graph-distance", "bash tests/test_std_graph_distance.sh", 4.0),
        Suite("test-std-graph-grid-search", "bash tests/test_std_graph_grid_search.sh", 6.0),
        Suite("test-std-graph-relax", "bash tests/test_std_graph_relax.sh", 4.0),
        Suite("test-defogger-win-allocation", "bash tests/defogger/test_win_allocation.sh", 4.0),
        Suite("test-std-scene-lsht", "bash tests/test_std_scene_lsht.sh", 3.0),
        Suite("test-scene-descriptive-assets", "bash tests/test_scene_descriptive_assets.sh", 5.0),
        Suite("test-bifrost-pixel-dispatch", "bash tests/test_bifrost_pixel_dispatch.sh", 4.0),
        Suite("test-bifrost-texture-slots", "bash tests/test_bifrost_texture_slots.sh", 6.0),
        Suite("test-glyf-shaped-mtsdf", "bash tests/test_glyf_shaped_mtsdf.sh", 4.0),
        Suite("test-bifrost-glyph-batch", "bash tests/test_bifrost_glyph_batch.sh", 5.0),
        Suite("test-bifrost-freeze-parity", "bash tests/gfx/test_draw2d_freeze_baseline.sh", 6.0),
        Suite("test-bifrost-mapping", "bash tests/gfx/test_bifrost_draw2d_mapping.sh", 8.0),
        Suite("test-bifrost-ui-bundle", "bash tests/test_bifrost_ui_bundle.sh", 5.0),
        Suite("test-gui-profile", "bash tests/test_gui_profile.sh", 4.0),
        Suite("test-custom-image-placement", "bash tests/hydro/test_custom_image_placement.sh", 5.0),
        Suite("test-c-abi-7arg", "bash tests/hydro/test_c_abi_7arg.sh", 4.0),
        Suite("test-extern-c-import", "bash tests/hydro/test_extern_c_import.sh", 3.0),
        Suite("test-c-interface-371", "bash tests/hydro/test_c_interface_371.sh", 3.0),
        Suite("test-lib-export-aliases-372", "bash tests/hydro/test_lib_export_aliases_372.sh", 4.0),
        Suite("test-hydro-link-plan-373", "bash tests/hydro/test_hydro_link_plan_373.sh", 4.0),
        Suite("test-embed-assets-374", "bash tests/hydro/test_embed_assets_374.sh", 4.0),
        Suite("test-bifrost-253-259", "bash tests/test_bifrost_253_259.sh", 6.0),
        Suite("test-bifrost-250-bcn-premipped", "bash tests/test_bifrost_250_bcn_premipped.sh", 6.0),
        Suite("test-bifrost-mip-live", "bash tests/test_bifrost_mip_live.sh", 6.0),
        Suite("test-bifrost-formats-live", "bash tests/test_bifrost_formats_live.sh", 6.0),
        Suite("test-bifrost-shader-ir-auto", "bash tests/test_bifrost_shader_ir_auto.sh", 3.0),
        Suite("test-bifrost-amd-arb-width", "bash tests/test_bifrost_amd_arb_width.sh", 2.0),
        Suite("test-gpu-dxil-169", "bash tests/test_gpu_dxil_169.sh", 4.0),
        Suite("test-shader-vertex-index", "bash tests/test_shader_vertex_index.sh", 6.0),
        Suite("test-gpu-m2-parity", "bash tests/test_gpu_m2_parity.sh", 6.0),
        Suite("test-gpu-cpu-simd", "bash tests/test_gpu_cpu_simd.sh", 8.0),
        Suite("test-gpu-cpu-atomics", "bash tests/test_gpu_cpu_atomics.sh", 8.0),
        Suite("test-gpu-bda-f16-217", "bash tests/test_gpu_bda_f16_217.sh", 8.0),
        Suite("test-gpu-amd-aapcs64", "bash tests/test_gpu_amd_aapcs64.sh", 4.0),
        Suite("test-tooling-167", "bash tests/test_tooling_167.sh && bash tests/defogger/test_hydro_locals.sh", 6.0),
        Suite("test-agent-cli", "bash tests/test_agent_cli.sh", 2.0),
        Suite("test-semantic-cli", "bash tests/test_semantic_cli.sh", 2.0),
        Suite("test-unown-snapshot", "python3 tests/test_unown_snapshot.py", 4.0),
        Suite("test-vapor-proof", 'if [ -n "$VAPOR_DIR" ] || [ -d ../vapor ]; then bash tests/test_vapor_proof.sh; else echo "SKIP: no VAPOR checkout"; fi', 3.0),
        Suite("test-vapor-fix", "bash tests/test_vapor_fix.sh", 3.0),
        Suite("test-vapor-crypto", "bash tests/test_vapor_crypto.sh", 10.0),
        Suite("test-vapor-compress", "bash tests/test_vapor_compress.sh", 12.0),
        Suite("test-vapor-audio-spatial", "bash tests/test_vapor_audio_spatial.sh", 6.0),
        Suite("test-defogger-ct", "bash tests/test_defogger_ct.sh", 655.0),
        Suite("test-vapor-hydro-diff", "bash tests/test_vapor_hydro_diff.sh", 15.0),
        Suite("test-vapor-hydro-shader", "bash tests/test_vapor_hydro_shader.sh", 5.0),
        Suite("test-self-hardening-sapphire", "bash tests/test_self_hardening_sapphire.sh", 3.0),
        Suite("test-serve-project", "bash tests/test_serve_project.sh", 3.0),
        Suite("test-serve-mcp", "bash tests/test_serve_mcp.sh", 4.0),
        Suite("test-defogger-wb", "bash tests/defogger/test_workbench.sh && bash tests/defogger/test_wb_perf_doctor.sh && bash tests/defogger/test_wb_abi_doctor_267.sh && bash tests/defogger/test_m1_code_intel.sh && bash tests/defogger/test_m2_proj_diff_sig.sh && bash tests/defogger/test_m3_wb_tui.sh", 18.0),
        Suite("test-advise-audit", "bash tests/test_advise_audit.sh", 2.0),
        Suite("test-x86-vec-upper-contracts", "bash tests/test_x86_vec_upper_contracts.sh", 1.0),
        Suite("test-cli-v2", "bash tests/test_cli_v2.sh", 3.0),
        Suite("test-mixed-hydro", "bash tests/test_mixed_hydro.sh", 3.0),
        Suite("test-api-hydro", "bash tests/test_api_hydro.sh", 2.0),
        Suite("test-std-arena", "bash tests/test_std_arena.sh", 3.0),
        Suite("test-milestone2-direct-lower", "bash tests/test_milestone2_direct_lower.sh", 10.0),
        Suite("test-hydro-iface-reuse", "bash tests/test_hydro_iface_reuse.sh", 1.0),
        Suite("test-parallel-hydro", "python3 tests/test_parallel_hydro.py", 1.0),
        Suite("test-milestone3-ir-alloc", "bash tests/test_milestone3_ir_alloc.sh", 8.0),
        Suite("test-milestone3-lang", "bash tests/hydro/test_milestone3_lang.sh", 6.0),
        Suite("test-milestone4-hydro-verify", "bash tests/test_milestone4_hydro_verify.sh", 6.0),
        Suite("test-milestone5-cache", "bash tests/test_milestone5_cache.sh", 6.0),
        Suite("test-milestone6-migration", "bash tests/test_milestone6_migration.sh", 6.0),
        Suite("test-m8-machine", "bash tests/test_m8_machine.sh", 2.0),
        Suite("test-direct-loop-liveness", "bash tests/test_direct_lower_loop_liveness.sh", 1.0),
        Suite("test-m8-modules", "bash tests/test_m8_modules.sh", 2.0),
        Suite("test-m8-offline", "bash tests/test_milestone8_offline.sh", 5.0),
        Suite("test-qualify", "python3 tests/test_qualify.py && python3 tests/test_qualify_corpus.py && python3 tests/test_m8_inventory.py", 1.0),
        Suite("test-release-benchmarks", "python3 tests/test_bench_milestone5.py", 3.0),
        Suite("test-audit-m1", "bash tests/test_audit_m1.sh", 1.0),
        Suite("test-audit-m2", "bash tests/test_audit_m2.sh", 1.0),
        Suite("test-audit-m3", "bash tests/test_audit_m3.sh", 1.0),
        Suite("test-audit-m5", "bash tests/test_audit_m5.sh", 1.0),
        Suite("test-prove", "bash tests/test_prove_frontend.sh && bash tests/test_prove_core.sh && bash tests/test_prove_loops_calls.sh && bash tests/test_prove_adversarial.sh && bash tests/test_prove_equiv.sh", 25.0),
        Suite("test-prove-toolchain", "bash tests/test_prove_toolchain.sh", 8.0),
        Suite("test-prove-ct", "bash tests/test_prove_ct.sh", 20.0),
        Suite("test-prove-crypto", "bash tests/test_prove_crypto.sh", 21.0),
        Suite("test-prove-net", "bash tests/test_prove_net.sh", 132.0),
        Suite("test-fv-crypto-protocol-smt", "bash tests/test_fv_crypto_protocol_smt.sh", 4.0),
        Suite("test-cve-defenses", "bash tests/test_cve_defenses.sh", 4.0),
    ]


CT_GROUPS = ("ct-1", "ct-2", "ct-3", "ct-4")
CI_GROUPS = ("build", "core", "stdlib", "compression", "proofs", *CT_GROUPS)


def _ci_group(name: str) -> str:
    # Classify the existing check tier, so new suites run by default.
    if name in ("test-versioning", "check-hydro-sources", "m7-inventory"):
        return "build"
    if name.startswith(("test-prove", "test-fv-")) or name in ("test-cli-v2", "test-unown-snapshot", "test-vapor-proof"):
        return "proofs"
    if name.startswith(("test-std-compress", "test-std-corphish", "test-std-zstd", "test-std-deflate")):
        return "compression"
    if name.startswith(("test-std", "test-gpu-", "test-bifrost-")):
        return "stdlib"
    if name == "test-defogger-ct":
        return "ct"
    return "core"


def _ci_suites(suites: List[Suite], group: str) -> List[Suite]:
    if group in CT_GROUPS:
        (ct,) = [s for s in suites if _ci_group(s.name) == "ct"]
        return [Suite(ct.name, f"{ct.cmd} {group}", ct.est_s / len(CT_GROUPS))]
    return [s for s in suites if _ci_group(s.name) == group]


def _full_suites(sapphire: str, defogger_bin: str, difftest_jobs: int) -> List[Suite]:
    # Start from check suites, upgrading the 4 ISA audits to --full
    base = [
        s for s in _check_suites(difftest_jobs)
        if not s.name.startswith("test-isa-")
    ]
    extra = [
        Suite("test-isa-x86-simd-full", "bash tests/test_isa_x86_simd.sh --full", 108.0),
        Suite("test-isa-x86-gp-full", "bash tests/test_isa_x86_gp.sh --full", 80.5),
        Suite("test-gpu", "bash tests/test_gpu.sh", 37.0),
        Suite("test-gpu-g3-ops", "bash tests/test_gpu_g3_ops.sh", 3.0),
        Suite("test-defogger-perf", "bash tests/test_defogger_perf.sh", 2.0),
        Suite("test-gpu-shader-ir-v2", "bash tests/test_gpu_shader_ir_v2.sh", 3.0),
        Suite("test-isa-a64-base-full", "bash tests/test_isa_a64_base.sh --full", 13.5),
        Suite("advise-defogger", f"nice -n 10 {sapphire} check --target sysv_x64 --contracts tools/defogger/main.asm", 12.3),
        Suite("test-isa-a64-fpsimd-full", "bash tests/test_isa_a64_fpsimd.sh --full", 5.7),
        Suite(
            "fuzz",
            'h1=$(./sapphire_fuzz --target json --seed 12345 --ops 200); '
            'h2=$(./sapphire_fuzz --target json --seed 12345 --ops 200); '
            'test "$h1" = "$h2" || { echo "FAIL: fuzz determinism mismatch"; exit 1; }; '
            './sapphire_fuzz --target all --seed 42',
            4.1,
        ),
        Suite("test-gfx", "bash tests/test_gfx.sh", 2.1),
        Suite("test-milestone7-selfhost", "bash tests/test_milestone7_selfhost.sh", 25.0),
    ]
    return base + extra + _defogger_suites(sapphire, defogger_bin)


def _run_suite(suite: Suite, log_dir: Path) -> tuple[Suite, int, float, Path]:
    safe = suite.name.replace("/", "_")
    log_path = log_dir / f"{safe}.log"
    env = os.environ.copy()
    # Only the top-level runner owns the report; nested runners must not overwrite it.
    env.pop("SAPPHIRE_SUITE_REPORT", None)
    if suite.env:
        env.update(suite.env)
    t0 = time.monotonic()
    command = ['bash', '-c', suite.cmd]
    budget = env.pop('SAPPHIRE_SUITE_TIMEOUT', None)
    if budget:
        command = ['timeout', '--kill-after=10', budget, *command]
    with log_path.open("wb") as f:
        p = subprocess.run(
            command,
            cwd=ROOT,
            env=env,
            stdout=f,
            stderr=subprocess.STDOUT,
        )
    dt = time.monotonic() - t0
    return suite, p.returncode, dt, log_path


def suite_capabilities(suite: Suite, root: Path = ROOT) -> List[str]:
    text = suite.cmd
    for ref in sorted(set(_SCRIPT_REF.findall(suite.cmd))):
        path = root / ref
        if path.is_file():
            text += path.read_text(encoding="utf-8", errors="replace")
    return [cap for cap, marks in CAPABILITY_MARKERS.items() if any(m in text for m in marks)]


def harvest_skips(log_path: Path) -> List[str]:
    if not log_path.is_file():
        return []
    lines = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
    return [line.strip() for line in lines if _SKIP_LINE.search(line)]


def _sha256(path: Path) -> Optional[str]:
    if not path.is_file():
        return None
    return hashlib.sha256(path.read_bytes()).hexdigest()


def registry(tiers: List[str], sapphire: str, defogger_bin: str, difftest_jobs: int) -> dict:
    out: Dict[str, object] = {"schema": "sapphire-suite-registry/1", "tiers": {}}
    for tier in tiers:
        out["tiers"][tier] = [
            {
                "name": s.name,
                "cmd": s.cmd,
                "est_s": s.est_s,
                "quiet_tail": s.quiet_tail,
                "capabilities": suite_capabilities(s),
            }
            for s in tier_suites(tier, sapphire, defogger_bin, difftest_jobs)
        ]
    out["milestones"] = {str(k): list(v) for k, v in MILESTONE_SUITES.items()}
    out["capabilities"] = {k: list(v) for k, v in CAPABILITY_MARKERS.items()}
    return out


def tier_suites(tier: str, sapphire: str, defogger_bin: str, difftest_jobs: int, ci_group: Optional[str] = None) -> List[Suite]:
    if tier == "check":
        suites = _check_suites(difftest_jobs)
        return _ci_suites(suites, ci_group) if ci_group else suites
    if tier == "defogger":
        return _defogger_suites(sapphire, defogger_bin, skip_qemu_rr=True)
    if tier == "full":
        return _full_suites(sapphire, defogger_bin, difftest_jobs)
    raise ValueError(f"unknown tier {tier}")


def write_report(
    path: Path,
    label: str,
    tier: str,
    ci_group: Optional[str],
    jobs: int,
    suites: List[Suite],
    results: List[tuple],
    wall: float,
    complete: bool,
) -> None:
    by_name = {r[0].name: r for r in results}
    rows = []
    for suite in suites:
        r = by_name.get(suite.name)
        row = {"name": suite.name, "cmd": suite.cmd, "quiet_tail": suite.quiet_tail,
               "capabilities": suite_capabilities(suite)}
        if r is None:
            row.update(outcome="missing", rc=None)
        else:
            _, rc, dt, log_path = r
            row.update(
                outcome="pass" if rc == 0 else "fail",
                rc=rc,
                duration_s=round(dt, 3),
                log=str(log_path),
                log_sha256=_sha256(log_path),
                skips=harvest_skips(log_path),
            )
        rows.append(row)
    report = {
        "schema": REPORT_SCHEMA,
        "label": label,
        "tier": tier,
        "ci_group": ci_group,
        "jobs": jobs,
        "root": str(ROOT),
        "complete": complete,
        "wall_s": round(wall, 3),
        "expected": [s.name for s in suites],
        "results": rows,
        "passed": sum(1 for r in rows if r["outcome"] == "pass"),
        "failed": sum(1 for r in rows if r["outcome"] == "fail"),
        "missing": [r["name"] for r in rows if r["outcome"] == "missing"],
    }
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(report, indent=2) + "\n")
    tmp.replace(path)


def main() -> int:
    ap = argparse.ArgumentParser(description="Sapphire parallel tiered test suite runner")
    ap.add_argument("--tier", choices=["check", "full", "defogger"], help="Test tier to run")
    ap.add_argument("--ci-group", choices=CI_GROUPS, help="Run one parallel CI group of --tier check")
    ap.add_argument("--list", action="store_true", help="List suites for the selected tier (or all tiers) and exit")
    ap.add_argument("--json", action="store_true", help="With --list, print the registry as JSON")
    ap.add_argument("--report", type=Path, default=os.environ.get("SAPPHIRE_SUITE_REPORT") or None,
                    help="Write a machine-readable result (default: $SAPPHIRE_SUITE_REPORT)")
    ap.add_argument("-j", "--jobs", type=int, default=0, help="Concurrent suite workers (default: min(cpu/2, 16))")
    ap.add_argument("--sapphire", type=str, default="./sapphire")
    ap.add_argument("--defogger", type=str, default=str(ROOT / "defogger"))
    args = ap.parse_args()
    if args.ci_group and args.tier != "check":
        ap.error("--ci-group requires --tier check")

    cpus = os.cpu_count() or 4
    jobs = args.jobs if args.jobs > 0 else max(2, min(cpus // 2, 16))
    difftest_jobs = max(2, min(cpus // 4, 8))

    def _tier_suites(tier: str) -> List[Suite]:
        suites = tier_suites(tier, args.sapphire, args.defogger, difftest_jobs, args.ci_group)
        if not suites:
            ap.error(f"empty CI group: {args.ci_group}")
        return suites

    if args.list:
        tiers = [args.tier] if args.tier else ["check", "full", "defogger"]
        if args.json:
            print(json.dumps(registry(tiers, args.sapphire, args.defogger, difftest_jobs), indent=2))
            return 0
        for tier in tiers:
            listed = _tier_suites(tier)
            print(f"=== {tier} ({len(listed)} suites) ===")
            for suite in sorted(listed, key=lambda s: s.est_s, reverse=True):
                print(f"  {suite.est_s:5.1f}s  {suite.name:28s}  {suite.cmd}")
        return 0

    if not args.tier:
        ap.error("the following arguments are required: --tier")

    # Legacy fixtures use this absolute path even when TMPDIR is set. Create
    # it before starting workers so a fresh host needs no editor setup.
    Path('/tmp/opencode').mkdir(mode=0o700, exist_ok=True)
    suites = _tier_suites(args.tier)

    main_suites = sorted([s for s in suites if not s.quiet_tail], key=lambda s: s.est_s, reverse=True)
    tail_suites = sorted([s for s in suites if s.quiet_tail], key=lambda s: s.est_s, reverse=True)

    ts = time.strftime("%Y%m%d_%H%M%S")
    label = args.ci_group or args.tier
    log_dir = ROOT / ".cache" / "test_logs" / f"{label}_{ts}"
    log_dir.mkdir(parents=True, exist_ok=True)

    print(
        f"=== Sapphire {label} ({len(suites)} suites, jobs={jobs}, logs={log_dir.relative_to(ROOT)}) ===",
        flush=True,
    )
    t_all = time.monotonic()
    results: List[tuple[Suite, int, float, Path]] = []

    def _run_batch(batch: List[Suite], max_workers: int) -> None:
        if not batch:
            return
        with concurrent.futures.ThreadPoolExecutor(max_workers=max_workers) as ex:
            futs = [ex.submit(_run_suite, s, log_dir) for s in batch]
            for fut in concurrent.futures.as_completed(futs):
                suite, rc, dt, log_path = fut.result()
                results.append((suite, rc, dt, log_path))
                tag = "PASS" if rc == 0 else f"FAIL(rc={rc})"
                rel_log = log_path.relative_to(ROOT)
                print(f"  {tag:12s} {dt:6.2f}s  {suite.name:28s}  {rel_log}", flush=True)

    complete = False
    try:
        _run_batch(main_suites, jobs)
        if tail_suites:
            print(f"--- quiet tail ({len(tail_suites)} latency/timing-sensitive suites, jobs=2) ---", flush=True)
            _run_batch(tail_suites, min(2, len(tail_suites)))
        complete = True
    finally:
        if args.report:
            write_report(Path(args.report).resolve(), label, args.tier, args.ci_group, jobs, suites,
                         results, time.monotonic() - t_all, complete)

    wall = time.monotonic() - t_all
    failed = [r for r in results if r[1] != 0]
    passed = len(results) - len(failed)
    sum_cpu = sum(r[2] for r in results)

    print(
        f"=== {label} summary: {passed}/{len(results)} passed, {len(failed)} failed, "
        f"wall={wall:.2f}s (serial_sum={sum_cpu:.1f}s, speedup={sum_cpu / max(wall, 0.01):.1f}x) ===",
        flush=True,
    )

    if failed:
        for suite, rc, dt, log_path in sorted(failed, key=lambda r: r[0].name):
            print(f"\n--- FAIL {suite.name} (rc={rc}, {dt:.2f}s) [{log_path.relative_to(ROOT)}] ---", flush=True)
            lines = log_path.read_text(encoding="utf-8", errors="replace").splitlines()
            for line in lines[-25:]:
                print(f"  {line}", flush=True)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
