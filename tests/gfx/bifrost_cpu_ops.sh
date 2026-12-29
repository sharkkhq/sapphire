#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
source "$ROOT/tests/test_common.sh"
SAP="${SAPPHIRE:-$ROOT/sapphire}"
HYDRO="${HYDRO:-$ROOT/hydro}"
MODE="${1:?mode 0=hashes, 1=blur, 2=SDF}"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/bifrost_cpu_ops.XXXXXX")"
trap 'if [ "${KEEP_CPU_OPS_TMP:-0}" = 0 ]; then rm -rf "$TMP"; fi' EXIT
ulimit -c 0 2>/dev/null || true
"$HYDRO" compile --reproducible tests/gfx/bifrost_cpu_ops.hydro -o "$TMP/ops.asm"
cat > "$TMP/main.asm" <<EOF
import "std/host_exe.asm" as host
import "std/arch/cpu.asm" as cpu
import "std/os/io.asm" as osio
import "std/math/fixed.hydro" as fixed
import "std/bifrost/bifrost.asm" as bf
import "std/bifrost/ui2d.hydro" as ui
import "std/bifrost/ui2d_ops.hydro" as ops
import "std/bifrost/color.hydro" as color
import "std/bifrost/geom.hydro" as geom
import "std/bifrost/motion.hydro" as motion
import "std/bifrost/surface.hydro" as surf
import "std/bifrost/drivers/cpu_pixel.hydro" as px
import "std/bifrost/drivers/cpu_pixel_dispatch.hydro" as pxd
import "$TMP/ops.asm" as app
org host.ORG_BASE
emit host.header(entry=host._start, text_end=text_end, data_start=data_start, data_end=data_end, mem_end=mem_end)
main:
 do
  let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, rv @ abi.ret0
  frame save abi.lr, align 16
   addr.near @a0, accel
   invoke init_accel
   a0 = $MODE
   addr.near @a1, arena
   addr.near @a2, accel
   addr.near @a3, out
   invoke app.run
EOF
if [ "$MODE" = 0 ]; then cat >> "$TMP/main.asm" <<'EOF'
   if rv == 0 then
   a0 = 1
   addr.near @a1, out
   a2 = 48
   invoke osio.write_all
   rv = 0
   end
EOF
fi
cat >> "$TMP/main.asm" <<'EOF'
  end
  ret
 end
init_accel:
 if_arch x86_64
  do
   let a0 @ abi.arg0, a1 @ abi.arg1, rv @ abi.ret0
   frame save abi.lr, abi.s0, align 16
    let saved @ abi.s0
    saved = a0
    invoke cpu.has_avx2
    a0 = saved
    mem32[a0] = rv:32
    addr.near @a1, px.rgba8_to_f32x4_linear_avx2
    mem64[a0 + 8] = a1
    addr.near @a1, px.f32x4_to_rgba8_linear_avx2
    mem64[a0 + 16] = a1
    addr.near @a1, px.color_mat3x3_f32x4_avx2
    mem64[a0 + 24] = a1
   end
   ret
  end
 else
  do
   let a0 @ abi.arg0, a1 @ abi.arg1
   a1 = 0
   mem32[a0] = a1:32
   ret
  end
 end
emit host.start_main(entry_fn=main)
emit app.text
emit ui.text
emit bf.core
emit ops.text
emit color.text
emit color.rodata
emit geom.text
emit motion.text
emit surf.text
emit px.text
emit px.blur
emit px.rodata
if_arch x86_64
 emit px.text_avx2
end
emit pxd.text
emit fixed.text
emit fixed.rodata
emit osio.text
emit cpu.text
text_end:
align 4096
data_start:
data_end:
region bss, nobits, address=data_end
 arena: reserve u8[131072], align=16
 accel: reserve u8[32], align=8
 out: reserve u64[6], align=8
 mem_end:
end
EOF
for target in sysv_x64 aapcs64; do
 "$SAP" build -t "$target" "$TMP/main.asm" -o "$TMP/$target"
 chmod +x "$TMP/$target"
done
for target in sysv_x64 aapcs64; do
 if [ "$target" = aapcs64 ]; then
  if ! command -v qemu-aarch64 >/dev/null 2>&1; then echo 'SKIP: qemu-aarch64 unavailable'; continue; fi
  qemu-aarch64 "$TMP/$target" > "$TMP/$target.out"
 else
  "$TMP/$target" > "$TMP/$target.out"
 fi
 if [ "$MODE" = 0 ]; then
  python3 - "$TMP/$target.out" <<'PY'
import struct, sys
values = struct.unpack('<6Q', open(sys.argv[1], 'rb').read())
for name, value in zip(('tonemap', 'atlas', 'color', 'geom', 'motion', 'pixel_parity'), values):
 print(f'HASH {name}={value:016x}')
PY
  if [ "$target" = aapcs64 ]; then cmp "$TMP/sysv_x64.out" "$TMP/aapcs64.out"; fi
 fi
done
