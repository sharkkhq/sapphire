#!/usr/bin/env bash
# tests/defogger/test_hw_remote.sh — Portable Remote/Offline Defogger Host, Non-GPU KHD,
# EVT_MMIO/EVT_DMA/EVT_PCIE_TLP, PCAP/PCAPNG & DMA/Descriptor Ring Inspector Test Suite.
# 100% offline/loopback/QEMU-safe: never touches /dev/dri, KFD, or live display GPU.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
if [[ ! -x "$SAPPHIRE" ]]; then
	echo "error: SAPPHIRE assembler not found at $SAPPHIRE" >&2
	exit 1
fi

SCRATCH="/tmp/opencode/defogger_hw_remote_$$"
mkdir -p "$SCRATCH"
trap 'rm -rf "$SCRATCH"' EXIT

echo "=== [1/6] Strict contract verification across sysv_x64, aapcs64, darwin_a64 ==="
nice -n 10 "$SAPPHIRE" check --target sysv_x64,aapcs64,darwin_a64 --contracts \
	tools/defogger/main_remote.asm > "$SCRATCH/check.log"
grep '^# check summary:' "$SCRATCH/check.log"
if grep -qE '([1-9][0-9]* violated|[1-9][0-9]* unproven|[1-9][0-9]* findings)' "$SCRATCH/check.log"; then
	echo "FAIL: contract check had violations or findings" >&2
	cat "$SCRATCH/check.log" >&2
	exit 1
fi
echo "PASS: 0 violated, 0 unproven, 0 findings across sysv_x64, aapcs64, darwin_a64"

echo "=== [2/6] Build main_remote.asm for sysv_x64, aapcs64, and darwin_a64 ==="
BIN_X64="$SCRATCH/defogger_remote_x64"
BIN_A64="$SCRATCH/defogger_remote_a64"
BIN_DAR="$SCRATCH/defogger_remote_darwin_a64"

nice -n 10 "$SAPPHIRE" build --target sysv_x64 tools/defogger/main_remote.asm -o "$BIN_X64"
nice -n 10 "$SAPPHIRE" build --target aapcs64 tools/defogger/main_remote.asm -o "$BIN_A64"
nice -n 10 "$SAPPHIRE" build --target darwin_a64 tools/defogger/main_remote.asm -o "$BIN_DAR"
chmod +x "$BIN_X64" "$BIN_A64"

# Verify darwin_a64 Mach-O 64-bit ARM64 header magic (0xfeedfacf LE = cf fa ed fe) + CPU_TYPE_ARM64 (0x0100000c)
python3 - "$BIN_DAR" <<'PY'
import struct, sys
data = open(sys.argv[1], "rb").read()
assert len(data) >= 32, f"Mach-O too small: {len(data)}"
magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, rsvd = struct.unpack_from("<8I", data, 0)
assert magic == 0xfeedfacf, f"bad Mach-O magic: {magic:#x}"
assert cputype == 0x0100000c, f"bad cputype: {cputype:#x}"
assert filetype == 2, f"bad filetype: {filetype}"
assert b"__DATA" in data[:1024] and b"__bss" in data[:1024], "missing __DATA/__bss segment"
print(f"PASS: darwin_a64 Mach-O verified ({len(data)} B, ncmds={ncmds})")
PY

echo "=== [3/6] Generate binary fixtures (KtrEvent stream, PCAP, PCAPNG, KTR->PCAP blob, 6 ring dumps) ==="
python3 - "$SCRATCH" <<'PY'
import os, socket, struct, sys

out_dir = sys.argv[1]

# 1. Binary KtrEvent stream (3 events * 64 bytes: MMIO, DMA, PCIE_TLP)
def pack_event(kind, evid, src_id, seq, tick, actor, space, pc, addr, val, aux):
    return struct.pack("<HHIQQIIQQQQ", kind, evid, src_id, seq, tick, actor, space, pc, addr, val, aux)

evs = b"".join([
    # EVT_MMIO (7), WRITE (0x101), space=22 (nvme), width=4, off=0x14 (CC), val=0x00460001
    pack_event(7, 0x0101, 1, 1, 1000, 0, 4, 0, 0x14, 0x00460001, (22 << 32) | 4),
    # EVT_DMA (8), DEV->MEM (0x101), bdf=01:00.0 (0x0100), iova=0x7f000000, len=4096, aux=0x12
    pack_event(8, 0x0101, 1, 2, 2000, 0x0100, 2, 0, 0x7f000000, 4096, 0x12),
    # EVT_PCIE_TLP (9), MWr64 (fmt=3, type=0 -> 0x60 << 24 | 16dw), req=01:00.0 tag=0x1a be=0xff
    pack_event(9, 0x0001, 1, 3, 3000, (0x0100 << 16) | (0x1a << 8) | 0xff, 4, 0x60000010, 0xfe001000, 0xdeadbeef, 0),
])
open(os.path.join(out_dir, "events.bin"), "wb").write(evs)

# Helper: build Ethernet + IPv4 + UDP/TCP/ARP packets
def ip4_csum(hdr):
    s = 0
    for i in range(0, len(hdr), 2):
        s += (hdr[i] << 8) | hdr[i + 1]
    while s >> 16:
        s = (s & 0xffff) + (s >> 16)
    return (~s) & 0xffff

def mk_ipv4(proto, src_s, dst_s, payload):
    src = socket.inet_aton(src_s)
    dst = socket.inet_aton(dst_s)
    total = 20 + len(payload)
    h = struct.pack("!BBHHHBBH4s4s", 0x45, 0, total, 0x1234, 0, 64, proto, 0, src, dst)
    c = ip4_csum(h)
    h = struct.pack("!BBHHHBBH4s4s", 0x45, 0, total, 0x1234, 0, 64, proto, c, src, dst)
    return h + payload

dst_mac = b"\x00\x11\x22\x33\x44\x55"
src_mac = b"\x66\x77\x88\x99\xaa\xbb"

# Packet 0: Eth + IPv4 + UDP (10.0.0.1:1234 -> 10.0.0.2:5353, 5B payload)
udp_pay = b"hello"
udp_hdr = struct.pack("!HHHH", 1234, 5353, 8 + len(udp_pay), 0)
pkt_udp = dst_mac + src_mac + struct.pack("!H", 0x0800) + mk_ipv4(17, "10.0.0.1", "10.0.0.2", udp_hdr + udp_pay)

# Packet 1: Eth + 802.1Q VLAN 42 + IPv4 + TCP SYN+ACK (192.168.1.10:443 -> 192.168.1.20:55555)
tcp_hdr = struct.pack("!HHIIBBHHH", 443, 55555, 1000, 2000, 0x50, 0x12, 65535, 0, 0)
pkt_tcp = dst_mac + src_mac + struct.pack("!HHH", 0x8100, 42, 0x0800) + mk_ipv4(6, "192.168.1.10", "192.168.1.20", tcp_hdr)

# Packet 2: Eth + ARP request (10.0.0.1 -> 10.0.0.254)
arp_pay = struct.pack("!HHBBH6s4s6s4s", 1, 0x0800, 6, 4, 1, src_mac, socket.inet_aton("10.0.0.1"), b"\x00"*6, socket.inet_aton("10.0.0.254"))
pkt_arp = b"\xff"*6 + src_mac + struct.pack("!H", 0x0806) + arp_pay

# 2. Classic PCAP (nanosecond precision)
pcap_buf = struct.pack("<IHHiIII", 0xa1b23c4d, 2, 4, 0, 0, 65535, 1)
for idx, (sec, ns, pkt) in enumerate([(1, 500, pkt_udp), (1, 1500, pkt_tcp), (1, 2500, pkt_arp)]):
    pcap_buf += struct.pack("<IIII", sec, ns, len(pkt), len(pkt)) + pkt
open(os.path.join(out_dir, "sample.pcap"), "wb").write(pcap_buf)

# 3. PCAPNG (SHB + IDB + 2 EPBs)
shb = struct.pack("<IIIHHqI", 0x0a0d0d0a, 28, 0x1a2b3c4d, 1, 0, -1, 28)
idb = struct.pack("<IIHHII", 1, 20, 1, 0, 65535, 20)
def mk_epb(ts_us, pkt):
    pad = (-len(pkt)) & 3
    tot = 32 + len(pkt) + pad
    return struct.pack("<IIIIIII", 6, tot, 0, ts_us >> 32, ts_us & 0xffffffff, len(pkt), len(pkt)) + pkt + (b"\x00" * pad) + struct.pack("<I", tot)
open(os.path.join(out_dir, "sample.pcapng"), "wb").write(shb + idb + mk_epb(1000000, pkt_udp) + mk_epb(1000250, pkt_tcp))

# 4. KTR packet events + packet blob for pcap-export round-trip
blob = pkt_udp + pkt_tcp
ktr_pkts = b"".join([
    pack_event(8, 1, 1, 1, 1000000500, 0, 2, 0, 0, len(pkt_udp), 0),
    pack_event(8, 1, 1, 2, 1000001500, 0, 2, 0, len(pkt_udp), len(pkt_tcp), 0),
])
open(os.path.join(out_dir, "ktr_pkts.bin"), "wb").write(ktr_pkts)
open(os.path.join(out_dir, "pkt_blob.bin"), "wb").write(blob)

# 4b. Edge-case KTR events: overflowing (addr=0xfffffffffffffff8, value=16) + huge O(1) timestamp (1700000000123456789 ns)
ktr_edge = b"".join([
    pack_event(8, 1, 1, 1, 1000, 0, 2, 0, 0xfffffffffffffff8, 16, 0),
    pack_event(8, 1, 1, 2, 1700000000123456789, 0, 2, 0, 0, len(pkt_udp), 0),
])
open(os.path.join(out_dir, "ktr_edge.bin"), "wb").write(ktr_edge)

# 5. VirtIO split virtqueue (qsize=4: desc 64B, avail 12B, used 36B)
vq = bytearray()
# desc[0]: addr=0x100000, len=512, flags=NEXT(1), next=1
vq += struct.pack("<QIHH", 0x100000, 512, 1, 1)
# desc[1]: addr=0x200000, len=16, flags=WRITE(2), next=0
vq += struct.pack("<QIHH", 0x200000, 16, 2, 0)
vq += b"\x00" * 32
# avail: flags=0, idx=1, ring=[0, 0, 0, 0]
vq += struct.pack("<HHHHHH", 0, 1, 0, 0, 0, 0)
# used: flags=0, idx=1, elem[0]={id=0, len=528}
vq += struct.pack("<HH", 0, 1) + struct.pack("<II", 0, 528) + b"\x00" * 24
open(os.path.join(out_dir, "ring_virtio.bin"), "wb").write(vq)

# 6. Intel NIC ring (2 descriptors)
intel_r = struct.pack("<QHHBBH", 0x80001000, 1514, 0, 0x03, 0, 0) + b"\x00" * 16
open(os.path.join(out_dir, "ring_intel.bin"), "wb").write(intel_r)

# 7. Realtek NIC ring (2 descriptors: OWN|EOR|FS|LS | len=64)
rtk_opts1 = (1 << 31) | (1 << 30) | (1 << 29) | (1 << 28) | 64
rtk_r = struct.pack("<IIQ", rtk_opts1, 0, 0x90002000) + b"\x00" * 16
open(os.path.join(out_dir, "ring_realtek.bin"), "wb").write(rtk_r)

# 8. NVMe SQ (2 * 64B SQEs: READ cid=7 nsid=1 prp1=0x40000000, IDENTIFY cid=8 nsid=0 prp1=0x40001000)
sq0 = struct.pack("<IIQQQQ6I", (7 << 16) | 0x02, 1, 0, 0, 0x40000000, 0, 0, 0, 0, 0, 0, 0)
sq1 = struct.pack("<IIQQQQ6I", (8 << 16) | 0x06, 0, 0, 0, 0x40001000, 0, 0, 0, 0, 0, 0, 0)
open(os.path.join(out_dir, "ring_nvme_sq.bin"), "wb").write(sq0 + sq1)

# 9. NVMe CQ (2 * 16B CQEs: cid=7 sq_id=1 phase=1 sc=0)
cq0 = struct.pack("<IIHHHH", 0, 0, 1, 1, 7, 0x0001)
open(os.path.join(out_dir, "ring_nvme_cq.bin"), "wb").write(cq0 + b"\x00" * 16)

# 10. xHCI TRB ring (2 * 16B TRBs: NORMAL C=1 slot=2, CMD_COMPLETION C=1 cc=1 slot=2)
trb0 = struct.pack("<QII", 0x50000000, 512, (2 << 24) | (1 << 10) | 1)
trb1 = struct.pack("<QII", 0x50001000, (1 << 24), (2 << 24) | (33 << 10) | 1)
open(os.path.join(out_dir, "ring_xhci.bin"), "wb").write(trb0 + trb1)
PY

run_matrix() {
	local arch="$1"
	local out_file="$2"
	shift 2
	local -a runner=("$@")
	: > "$out_file"

	echo "--- [$arch] hw list & 10 non-GPU KHD spaces ---" >> "$out_file"
	"${runner[@]}" hw list >> "$out_file"
	"${runner[@]}" hw pcie COMMAND_STATUS 0x00100007 >> "$out_file"
	"${runner[@]}" hw pcie 0xb0 0x800f0000 >> "$out_file"
	"${runner[@]}" hw virtio STATUS 0x0f >> "$out_file"
	"${runner[@]}" hw nvme CC 0x00460001 >> "$out_file"
	"${runner[@]}" hw nvme CSTS 0x01 >> "$out_file"
	"${runner[@]}" hw xhci PORTSC 0x00000c03 >> "$out_file"
	"${runner[@]}" hw intel ICR >> "$out_file"
	"${runner[@]}" hw realtek PHYstatus 0x13 >> "$out_file"
	"${runner[@]}" hw gicv3 GICD_CTLR 0x13 >> "$out_file"
	"${runner[@]}" hw apic X2APIC_ID >> "$out_file"
	"${runner[@]}" hw pl011 UARTDR >> "$out_file"
	"${runner[@]}" hw pl011 UARTFR 0x90 >> "$out_file"
	"${runner[@]}" hw 16550 LSR 0x61 >> "$out_file"

	echo "--- [$arch] mmio / dma / pcie / events ---" >> "$out_file"
	"${runner[@]}" mmio nvme W 4 0x14 0x00460001 >> "$out_file"
	"${runner[@]}" dma write 0x0100 0x7f000000 4096 0x12 >> "$out_file"
	"${runner[@]}" pcie 0x60000010 0x01001aff 0xfe001000 0xdeadbeef >> "$out_file"
	"${runner[@]}" events "$SCRATCH/events.bin" >> "$out_file"

	echo "--- [$arch] pcap / pcapng / pcap-export round-trip ---" >> "$out_file"
	"${runner[@]}" pcap "$SCRATCH/sample.pcap" 1000000000 >> "$out_file"
	"${runner[@]}" pcap "$SCRATCH/sample.pcapng" >> "$out_file"
	"${runner[@]}" pcap-export "$SCRATCH/ktr_pkts.bin" "$SCRATCH/pkt_blob.bin" "$SCRATCH/exported_${arch}.pcap" >> "$out_file"
	"${runner[@]}" pcap "$SCRATCH/exported_${arch}.pcap" 1000000000 >> "$out_file"
	"${runner[@]}" pcap-export "$SCRATCH/ktr_edge.bin" "$SCRATCH/pkt_blob.bin" "$SCRATCH/exported_edge_${arch}.pcap" >> "$out_file"
	"${runner[@]}" pcap "$SCRATCH/exported_edge_${arch}.pcap" >> "$out_file"

	echo "--- [$arch] ring inspectors ---" >> "$out_file"
	"${runner[@]}" ring virtio "$SCRATCH/ring_virtio.bin" 4 >> "$out_file"
	"${runner[@]}" ring virtio "$SCRATCH/ring_virtio.bin" 65536 >> "$out_file"
	"${runner[@]}" ring intel "$SCRATCH/ring_intel.bin" >> "$out_file"
	"${runner[@]}" ring realtek "$SCRATCH/ring_realtek.bin" >> "$out_file"
	"${runner[@]}" ring nvme-sq "$SCRATCH/ring_nvme_sq.bin" >> "$out_file"
	"${runner[@]}" ring nvme-cq "$SCRATCH/ring_nvme_cq.bin" >> "$out_file"
	"${runner[@]}" ring xhci "$SCRATCH/ring_xhci.bin" >> "$out_file"

	# Verify local ptrace/KFD backends are cleanly gated & invalid IPv4 hosts rejected
	set +e
	"${runner[@]}" ptrace >> "$out_file"
	rc_pt=$?
	"${runner[@]}" kfd >> "$out_file"
	rc_kfd=$?
	"${runner[@]}" rsp not-an-ip 1234 >> "$out_file"
	rc_rsp_bad=$?
	"${runner[@]}" kdp 999.999.999.999 1234 >> "$out_file"
	rc_kdp_bad=$?
	set -e
	if [[ "$rc_pt" -eq 0 || "$rc_kfd" -eq 0 ]]; then
		echo "FAIL [$arch]: expected non-zero exit for gated ptrace/kfd" >&2
		exit 1
	fi
	if [[ "$rc_rsp_bad" -eq 0 || "$rc_kdp_bad" -eq 0 ]]; then
		echo "FAIL [$arch]: expected non-zero exit for invalid IPv4 host" >&2
		exit 1
	fi

	# Verify monotonic clock returns positive ns
	local t_ns
	t_ns="$("${runner[@]}" time)"
	if [[ ! "$t_ns" =~ ^[0-9]+$ || "$t_ns" -eq 0 ]]; then
		echo "FAIL [$arch]: bad monotonic time output: $t_ns" >&2
		exit 1
	fi
}

echo "=== [4/6] Execute full matrix on sysv_x64 (native) & aapcs64 (qemu-aarch64) ==="
run_matrix "x64" "$SCRATCH/out_x64.txt" "$BIN_X64"
if command -v qemu-aarch64 >/dev/null 2>&1; then
	run_matrix "a64" "$SCRATCH/out_a64.txt" qemu-aarch64 "$BIN_A64"
	# Verify dual-arch parity (normalize arch tag in section banners)
	sed 's/\[x64\]/[ARCH]/g' "$SCRATCH/out_x64.txt" > "$SCRATCH/norm_x64.txt"
	sed 's/\[a64\]/[ARCH]/g' "$SCRATCH/out_a64.txt" > "$SCRATCH/norm_a64.txt"
	diff -u "$SCRATCH/norm_x64.txt" "$SCRATCH/norm_a64.txt"
	echo "PASS: sysv_x64 and aapcs64 outputs are 100% byte-identical"
else
	echo "WARN: qemu-aarch64 not installed; skipping AArch64 runtime execution"
fi

echo "=== [5/6] Verify key decoded outputs ==="
grep -q "COMMAND_STATUS (off=0x4, 32b, flags=R|W|W1C|READ_SAFE) = 0x100007 \[IO_EN=1 MEM_EN=1 BUS_MASTER=1 INTX_DIS=0 CAP_LIST=1\]" "$SCRATCH/out_x64.txt"
grep -q "ICR (off=0xc0, 32b, flags=R|RC|W1C)" "$SCRATCH/out_x64.txt"
grep -q "UARTDR (off=0x0, 32b, flags=R|W|RC)" "$SCRATCH/out_x64.txt"
grep -q "MMIO W4 \[nvme\] CC(0x14) = 0x460001 \[EN=1 MPS=0 SHN=0 IOSQES=6 IOCQES=4\]" "$SCRATCH/out_x64.txt"
grep -q "DMA DEV->MEM bdf=01:00.0 iova=0x7f000000 len=4096 aux=0x12" "$SCRATCH/out_x64.txt"
grep -q "PCIE_TLP MWr64 req=01:00.0 tag=0x1a addr=0xfe001000 len=16dw (64B) data=0xdeadbeef" "$SCRATCH/out_x64.txt"
grep -q "IPv4 10.0.0.1->10.0.0.2 UDP 1234->5353 plen=5" "$SCRATCH/out_x64.txt"
grep -q "VLAN=42 IPv4 192.168.1.10->192.168.1.20 TCP 443->55555 \[SYN,ACK\] seq=1000 win=65535" "$SCRATCH/out_x64.txt"
grep -q "ARP REQ 10.0.0.1->10.0.0.254" "$SCRATCH/out_x64.txt"
grep -q "FORMAT PCAPNG" "$SCRATCH/out_x64.txt"
grep -q "VirtIO split vq: qsize=4 avail.idx=1 used.idx=1" "$SCRATCH/out_x64.txt"
grep -q "avail\[0\] head=0: \[d0 addr=0x100000 len=512 flags=RN\] \[d1 addr=0x200000 len=16 flags=W\]" "$SCRATCH/out_x64.txt"
grep -q "used\[0\] id=0 len=528" "$SCRATCH/out_x64.txt"
grep -q "Intel NIC ring: entries=2" "$SCRATCH/out_x64.txt"
grep -q "DD EOP" "$SCRATCH/out_x64.txt"
grep -q "Realtek NIC ring: entries=2" "$SCRATCH/out_x64.txt"
grep -q "OWN,EOR,FS,LS," "$SCRATCH/out_x64.txt"
grep -q "sqe\[0\] op=READ cid=7 nsid=1 prp1=0x40000000" "$SCRATCH/out_x64.txt"
grep -q "sqe\[1\] op=IDENTIFY cid=8 nsid=0 prp1=0x40001000" "$SCRATCH/out_x64.txt"
grep -q "cqe\[0\] cid=7 sq_id=1 phase=1 sc=0x0" "$SCRATCH/out_x64.txt"
grep -q "trb\[0\] type=NORMAL C=1 cc=0 slot=2 param=0x50000000" "$SCRATCH/out_x64.txt"
grep -q "trb\[1\] type=CMD_COMPLETION C=1 cc=1 slot=2 param=0x50001000" "$SCRATCH/out_x64.txt"
grep -q "#0 ts=1700000000123456789 len=" "$SCRATCH/out_x64.txt"
grep -q "Total packets: 1" "$SCRATCH/out_x64.txt"
grep -q "error: invalid VirtIO split virtqueue buffer" "$SCRATCH/out_x64.txt"
grep -q "error: invalid IPv4 host address" "$SCRATCH/out_x64.txt"
echo "PASS: all KHD, MMIO, DMA, PCIe TLP, PCAP/PCAPNG, KTR->PCAP & ring assertions matched"

echo "=== [6/6] Loopback portable QEMU RSP TCP transport check ==="
python3 - "$BIN_X64" <<'PY'
import socket, subprocess, sys, threading

srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", 0))
port = srv.getsockname()[1]
srv.listen(1)

received = []
def serve():
    conn, _ = srv.accept()
    data = conn.recv(256)
    received.append(data)
    conn.sendall(b"+$PacketSize=4096#00")
    conn.close()
    srv.close()

t = threading.Thread(target=serve, daemon=True)
t.start()
res = subprocess.run([sys.argv[1], "rsp", "127.0.0.1", str(port), "qSupported"], capture_output=True, text=True, check=True)
t.join(timeout=2)
assert received and received[0].startswith(b"$qSupported#"), f"bad RSP tx: {received}"
assert "PacketSize=4096" in res.stdout, f"bad RSP rx: {res.stdout!r}"
print(f"PASS: RSP loopback TCP verified (tx={received[0]!r}, rx={res.stdout.strip()!r})")
PY

echo "=== ALL DEFOGGER REMOTE/HW/PCAP/RING TESTS PASSED ==="
