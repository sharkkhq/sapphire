#!/usr/bin/env bash
# Offline packet/ABI checks; --run [--all-gpus] exercises VCN 3 split queues.
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/.."
source tests/test_common.sh
case "$*" in
	'') nodes=() ;;
	--run) nodes=(/dev/dri/renderD128) ;;
	'--run --all-gpus') nodes=(/dev/dri/renderD128 /dev/dri/renderD129) ;;
	*) echo "usage: $0 [--run [--all-gpus]]" >&2; exit 2 ;;
esac
sap=${SAPPHIRE:-./sapphire}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
check() {
	"$sap" check --contracts --target "$1" --check-unemitted --std-pin --pin-safe --lint --fmt "$2" >/dev/null
}
check sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64 std/gpu/amd/vcn.hydro
check sysv_x64,aapcs64 std/gpu/drm/amdgpu_rt.asm
check sysv_x64,aapcs64 std/gpu/backend/amd_drm.asm

cat > "$tmp/probe.hydro" <<'HYDRO'
module_version 1, 0, 0
import "std/abi/drm.asm" as drm
import "std/gpu/types.asm" as gt
import "std/gpu/amd/vcn.hydro" as vcn
import "std/gpu/backend/amd_drm.asm" as gpu
import "std/os/time.asm" as clock
import "std/mem.hydro" as mem

struct Report
	device: u32
	dec: u32
	enc: u32
	length: u32
	times: [6]u64
	enc_feedback: [10]u32
	dec_feedback: [11]u32
	pixels: [6144]u8
	stream: [131072]u8
end

region text
function offline(p: *u8): i32
	local words = p as *u32
	local va: u64 = 0x1ffff0000
	words[0] = 99
	if vcn.encode(p, vcn.WORK_BYTES - 1, va, 0) ~= 0 then return 1 end
	local request: vcn.Decode = { operation = 3, handle = 17, slice_bytes = 129 }
	if vcn.decode(p, vcn.WORK_BYTES, va, &request) ~= 0 then return 2 end
	if vcn.encode(p, vcn.WORK_BYTES, va + 1, 1) ~= 0 then return 3 end
	if words[0] ~= 99 then return 4 end
	for i in 0 ..< 3 do
		local size = vcn.encode(p, vcn.WORK_BYTES, va, i as u32)
		if size < 52 or size > 4096 or words[8] ~= size - 24 then return 5 end
		if words[3] ~= 2 or words[4] ~= 0x20000 or words[9] ~= (i as u32) + 1 then return 6 end
		local offset: usize = 0
		while offset < (size as usize) do
			local length = words[offset >> 2]
			if length < 8 or (length & 3) ~= 0 then return 7 end
			offset += length as usize
		end
		if offset ~= (size as usize) then return 8 end
		request.operation = i as u32
		local count = vcn.decode(p, vcn.WORK_BYTES, va, &request)
		if words[1028] ~= 17 then return 13 end
		if words[0] ~= 16 or words[1] ~= 0x40000 or words[2] ~= 17 or words[3] ~= 2 or words[4] ~= 15 or words[5] ~= 10 then return 9 end
		if words[1027] ~= (i as u32) or words[7] ~= 0xffff1000 or words[9] ~= 1 then return 10 end
		if i == 1 then
			if words[1042] ~= 256 or count ~= 256 or words[48] ~= 0x26d or words[49] ~= 1 or words[62] ~= 41 then return 11 end
		else
			if count ~= 64 or words[12] ~= 41 or words[15] ~= 0 then return 12 end
		end
	end
	return 0
end

export function run(path: u64, storage: u64): i32
	if path == 0 then return offline(storage as *u8) end
	local rep = storage as *Report
	local dev: gpu.GpuDevice
	if gpu.dev_open_path(&dev, path) ~= 0 then return 20 end
	defer gpu.dev_close(&dev)
	rep.device = dev.info.device_id
	rep.dec = gpu.vcn_dec_rings(&dev)
	rep.enc = gpu.vcn_enc_rings(&dev)
	if rep.device ~= 0x73df and rep.device ~= 0x164e then return 21 end
	if (rep.dec & rep.enc & 1) == 0 then return 22 end
	local work: gt.GpuSlab
	if gpu.slab_alloc(&dev, vcn.WORK_BYTES, gt.GPU_MEM_HOST_VISIBLE, &work) ~= 0 then return 23 end
	defer gpu.slab_free(&dev, &work)
	local p = work.cpu_va as *u8
	mem.zero(p, vcn.WORK_BYTES)
	mem.set(&p[vcn.INPUT], 80, vcn.CHROMA)
	mem.set(&p[vcn.INPUT + vcn.CHROMA], 128, vcn.CHROMA / 2)
	mem.set(&p[vcn.SCALING], 16, 224)
	local enc = &p[vcn.ENC_FEEDBACK] as *u32
	local dec = &p[vcn.DEC_FEEDBACK] as *u32
	mem.set(&p[vcn.ENC_FEEDBACK], 255, 40)
	dec[0] = 44
	dec[1] = 44
	dec[4] = 0xffffffff
	local cb: gt.GpuCmdBuf = { ib_gpu_va = work.gpu_va, ib_cpu_va = work.cpu_va, ib_cap_bytes = 4096, ..0 }
	local request: vcn.Decode = { handle = 1, ..0 }
	local fence: gt.GpuFence
	for i in 0 ..< 6 do
		local op = (i % 3) as u32
		if i < 3 then
			cb.cursor_bytes = vcn.encode(p, vcn.WORK_BYTES, work.gpu_va, op) as u64
		else
			request.operation = op
			cb.cursor_bytes = vcn.decode(p, vcn.WORK_BYTES, work.gpu_va, &request) as u64
		end
		if cb.cursor_bytes == 0 then return 24 end
		local start = clock.clock_monotonic_ns()
		if i < 3 then
			if gpu.submit_vcn_enc(&dev, &cb, &fence) ~= 0 then return 30 + (i as i32) end
		else
			if gpu.submit_vcn_dec(&dev, &cb, &fence) ~= 0 then return 30 + (i as i32) end
		end
		if gpu.wait_fence(&dev, &fence, start + 5000000000) ~= 0 then return 40 + (i as i32) end
		rep.times[i] = clock.clock_monotonic_ns() - start
		if i == 1 then
			mem.copy(&rep.enc_feedback[0] as *u8, &p[vcn.ENC_FEEDBACK], 40)
			if enc[6] > enc[8] and enc[6] <= vcn.BITSTREAM_BYTES then
				rep.length = enc[6] - enc[8]
				mem.copy(&rep.stream[0], &p[vcn.BITSTREAM], rep.length as usize)
			end
		end
		if i == 2 then
			if enc[0] ~= 2 or enc[1] ~= 1 or enc[3] ~= 0 or rep.length <= 25 then return 50 end
			// Direct-output SPS and PPS occupy 13 and 8 bytes respectively.
			if rep.stream[21] ~= 0 or rep.stream[22] ~= 0 then return 51 end
			local nal: usize = 23
			if rep.stream[nal] == 0 then nal += 1 end
			if rep.stream[nal] ~= 1 or (rep.stream[nal + 1] & 31) ~= 5 then return 52 end
			request.slice_bytes = rep.length - 21
			mem.copy(&p[vcn.SLICE], &rep.stream[21], request.slice_bytes as usize)
		end
		if i == 4 then
			mem.copy(&rep.dec_feedback[0] as *u8, &p[vcn.DEC_FEEDBACK], 44)
			for row in 0 ..< 96 do
				mem.copy(&rep.pixels[row * 64], &p[vcn.TARGET + row * vcn.PITCH], 64)
			end
		end
	end
	return 0
end
end
HYDRO
"${HYDRO:-./hydro}" compile -t portable --reproducible "$tmp/probe.hydro" -o "$tmp/probe.asm"
cat > "$tmp/host.asm" <<'ASM'
import "std/elf64_exe.asm" as elf
import "std/mem.hydro" as mem
import "std/os/linux.asm" as linux
import "std/os/proc.asm" as proc
import "std/os/io.asm" as io
import "std/os/time.asm" as clock
org 0x400000
before_import:
import "std/gpu/amd/vcn.hydro" as vcn
after_import:
assert after_import - before_import == 0
import "std/gpu/drm/amdgpu_rt.asm" as amdgpu
import "std/gpu/backend/amd_drm.asm" as gpu
import "probe.asm" as probe
emit elf.wx(entry=_start, text_end=text_end, mem_end=bss_end)
_start:
	if_arch x86_64
		mov rdi, [rsp + 16]
	elseif_arch aarch64
		ldr x0, [sp, #16]
	end
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, rc @ abi.ret0, status @ abi.s0
		addr.near @a1, text_end
		invoke probe.run
		status := rc
		a0 = 1
		addr.near @a1, text_end
		movi @a2, probe.Report.SIZE
		invoke io.write_all
		a0 := status
		invoke proc.exit
	end
emit mem.text
emit linux.text
emit proc.text
emit io.text
emit clock.text
emit vcn.text
emit amdgpu.text
emit gpu.core
emit gpu.gfx
emit probe.text
align 4096
text_end:
bss_end = text_end + vcn.WORK_BYTES
ASM
for abi in sysv_x64 aapcs64; do
	"$sap" build -t "$abi" "$tmp/host.asm" -o "$tmp/$abi"
	chmod +x "$tmp/$abi"
done
run_x64 "$tmp/sysv_x64" >/dev/null
if ((A64_CAN_RUN)); then run_a64 "$tmp/aapcs64" >/dev/null; fi
echo 'PASS: VCN contracts, zero-byte import, packet lengths, relocations and bounds'
((${#nodes[@]})) || exit 0
cursor=$(journalctl -k -n0 --show-cursor --no-pager | sed -n 's/^-- cursor: //p')
[[ -n $cursor ]] || { echo 'kernel journal unavailable' >&2; exit 1; }
python3 - "$tmp/sysv_x64" "${nodes[@]}" <<'PY'
import struct, subprocess, sys
for node in sys.argv[2:]:
    proc = subprocess.run([sys.argv[1], node], stdout=subprocess.PIPE, timeout=30)
    data = proc.stdout
    if len(data) != 137368:
        raise SystemExit(f'{node}: exit {proc.returncode}, short report')
    device, dec, enc, size, *ns = struct.unpack_from('<4I6Q', data)
    ef = struct.unpack_from('<10I', data, 64)
    df = struct.unpack_from('<11I', data, 104)
    pixels = data[148:6292]
    stream = data[6292:6292+size]
    print(f'{node} PCI={device:04x} dec={dec:#x} enc={enc:#x} bytes={size} feedback={ef} {df}')
    print('submit-to-fence us (initialize, encode, close, create, decode, destroy):', *(n/1000 for n in ns))
    if proc.returncode or not all(ns):
        raise SystemExit(f'{node}: probe exit {proc.returncode}')
    if ef[1] != 1 or ef[3] != 0 or df[3] != 1 or df[4] != 0 or df[6] != 0:
        raise SystemExit('firmware feedback failure')
    raw = subprocess.run(['ffmpeg','-v','error','-xerror','-f','h264','-i','pipe:0','-pix_fmt','nv12','-f','rawvideo','pipe:1'],input=stream,stdout=subprocess.PIPE,check=True).stdout
    if len(raw) != 6144 or raw != pixels or not any(raw[:4096]) or not any(raw[4096:]):
        raise SystemExit('NV12 mismatch against software decode')
PY
journalctl -k --after-cursor="$cursor" --no-pager > "$tmp/kernel"
if grep -Ei '(amdgpu|vcn).*(fault|timeout|reset|hang|error)' "$tmp/kernel"; then exit 1; fi
echo 'PASS: VCN H.264 loopback, no kernel GPU faults'
