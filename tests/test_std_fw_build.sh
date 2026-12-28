#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

SAPPHIRE="${SAPPHIRE:-./sapphire}"
HYDRO="${HYDRO:-./hydro}"
TMP="$(mktemp -d /tmp/opencode/test_std_fw_build.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. 6-ABI contract/lint/fmt/pin-safe & 0-byte import check (std/hw/fdt_build & std/hw/acpi_build) ==="
for m in std/hw/fdt_build.hydro std/hw/acpi_build.hydro; do
	"$SAPPHIRE" check --target sysv_x64,aapcs64,win64_x64,win64_a64,darwin_x64,darwin_a64 \
		--check-unemitted --std-pin --pin-safe --lint --fmt "$m" >/dev/null
done

cat > "$TMP/zero.asm" <<'EOF'
import "std/hw/fdt_build.hydro" as fdtb
import "std/hw/acpi_build.hydro" as acpib
EOF
for tgt in sysv_x64 aapcs64 win64_x64 win64_a64 darwin_x64 darwin_a64; do
	"$SAPPHIRE" build --target "$tgt" "$TMP/zero.asm" -o "$TMP/zero_$tgt.bin"
	sz="$(wc -c < "$TMP/zero_$tgt.bin")"
	if [ "$sz" -ne 0 ]; then
		echo "FAIL: non-zero import size ($sz bytes) on $tgt"
		exit 1
	fi
done

echo "=== 2. Dual-arch round-trip verification: fdt_build <-> fdt & acpi_build <-> acpi ==="
cat > "$TMP/test_logic.hydro" <<'EOF'
module_version 1, 0, 0

import "std/mem.hydro" as smem
import "std/hw/fdt.hydro" as fdt
import "std/hw/fdt_build.hydro" as fdtb
import "std/hw/acpi.hydro" as acpi
import "std/hw/acpi_build.hydro" as acpib

region text
	export function run_tests(): u64
		// ---- Part A: FDT v17 Builder -> std/hw/fdt Parser Round-Trip ----
		local dtb: [1024]u8
		local str_buf: [256]u8
		local idesc: fdtb.InitDesc
		idesc.out = &dtb[0]
		idesc.limit = 1024
		idesc.str_scratch = &str_buf[0]
		idesc.str_limit = 256

		local b: fdtb.Builder
		fdtb.init(&b, &idesc)
		fdtb.begin_node(&b, "" as *const u8, 0)
		fdtb.prop_u32(&b, "#address-cells" as *const u8, 14, 2)
		fdtb.prop_u32(&b, "#size-cells" as *const u8, 11, 2)
		local pd: fdtb.PropDesc
		pd.name = "compatible" as *const u8
		pd.name_len = 10
		pd.data = "sapphire,virt" as *const u8
		pd.data_len = 13
		fdtb.prop_str(&b, &pd)
		fdtb.begin_node(&b, "memory@40000000" as *const u8, 15)
		fdtb.prop_u64(&b, "size" as *const u8, 4, 0x40000000)
		fdtb.end_node(&b)
		fdtb.end_node(&b)
		local dtb_len, dtb_ok = fdtb.finish(&b)
		if (not dtb_ok) or dtb_len < 64 then
			return 1
		end

		local info: fdt.Info
		if not fdt.parse_header(&dtb[0] as *const u8, dtb_len, &info) then
			return 2
		end
		if info.version ~= fdt.VERSION or (info.totalsize as usize) ~= dtb_len then
			return 3
		end
		// Walk tokens and count BEGIN_NODE (expect 2) & PROP (expect 4)
		local cur: u32 = 0
		local depth: u32 = 0
		local nodes: u32 = 0
		local props: u32 = 0
		local tok: fdt.Token
		while true do
			local rc: i64 = fdt.next_token(&dtb[0] as *const u8, &info, cur, depth, &tok)
			if rc < 0 then
				return 4
			end
			if rc == 0 then
				break
			end
			if tok.kind == fdt.TOKEN_BEGIN_NODE then
				nodes += 1
			elseif tok.kind == fdt.TOKEN_PROP then
				props += 1
			end
			cur = tok.next_off
			depth = tok.depth
		end
		if nodes ~= 2 or props ~= 4 then
			return 5
		end

		// ---- Part B: ACPI v2 Builder -> std/hw/acpi Parser Round-Trip ----
		local abuf: [2048]u8
		local adesc: acpib.TableDesc
		local _za = smem.zero(&adesc as *u8, sizeof(acpib.TableDesc))
		adesc.guest_base = 0x000E0000
		adesc.host_out = &abuf[0]
		adesc.out_limit = 2048
		adesc.lapic_addr = 0xFEE00000
		adesc.ioapic_addr = 0xFEC00000
		adesc.ecam_base = 0xB0000000
		adesc.cpu_count = 4
		adesc.ioapic_gsi_base = 0
		local alen, aok = acpib.build_tables(&adesc)
		if (not aok) or alen < 256 then
			return 10
		end

		local rev: u8 = 0
		if not acpi.validate_rsdp(&abuf[0] as *const u8, alen, &rev) or rev ~= 2 then
			return 11
		end
		// Read XSDT guest addr at RSDP+24 -> host offset
		local xsdt_gpa: u64 = ((&abuf[24]) as *const u64)[0]
		local xsdt_off: usize = (xsdt_gpa - adesc.guest_base) as usize
		if not acpi.validate_sdt(&abuf[xsdt_off] as *const u8, alen - xsdt_off, acpi.SIG_XSDT) then
			return 12
		end
		local xcnt: usize = acpi.xsdt_entry_count(&abuf[xsdt_off] as *const u8, alen - xsdt_off)
		if xcnt ~= 3 then
			return 13
		end
		// Validate FADT (0), MADT (1), MCFG (2)
		local fadt_off: usize = (acpi.xsdt_entry_addr(&abuf[xsdt_off] as *const u8, alen - xsdt_off, 0) - adesc.guest_base) as usize
		local madt_off: usize = (acpi.xsdt_entry_addr(&abuf[xsdt_off] as *const u8, alen - xsdt_off, 1) - adesc.guest_base) as usize
		local mcfg_off: usize = (acpi.xsdt_entry_addr(&abuf[xsdt_off] as *const u8, alen - xsdt_off, 2) - adesc.guest_base) as usize
		if not acpi.validate_sdt(&abuf[fadt_off] as *const u8, alen - fadt_off, acpi.SIG_FADT) then
			return 14
		end
		if not acpi.validate_sdt(&abuf[madt_off] as *const u8, alen - madt_off, acpi.SIG_MADT) then
			return 15
		end
		if not acpi.validate_sdt(&abuf[mcfg_off] as *const u8, alen - mcfg_off, acpi.SIG_MCFG) then
			return 16
		end
		if acpi.mcfg_entry_count(&abuf[mcfg_off] as *const u8, alen - mcfg_off) ~= 1 then
			return 17
		end
		// Walk MADT entries: expect 4 LAPIC + 1 IOAPIC = 5 entries
		local ev: acpi.EntryView
		local moff: u32 = 44
		local lapics: u32 = 0
		local ioapics: u32 = 0
		while acpi.madt_next_entry(&abuf[madt_off] as *const u8, alen - madt_off, moff, &ev) do
			if ev.entry_type == (acpi.MADT_LAPIC as u16) then
				lapics += 1
			elseif ev.entry_type == (acpi.MADT_IOAPIC as u16) then
				ioapics += 1
			end
			moff = ev.next_offset
		end
		if lapics ~= 4 or ioapics ~= 1 then
			return 18
		end
		return 0
	end
end
EOF

"$HYDRO" compile --reproducible "$TMP/test_logic.hydro" -o "$TMP/test_logic.asm"
cat > "$TMP/test_exe.asm" <<EOF
import "std/host_exe.asm" as host
import "std/mem.hydro" as smem
import "std/hw/fdt.hydro" as fdt
import "std/hw/fdt_build.hydro" as fdtb
import "std/hw/acpi.hydro" as acpi
import "std/hw/acpi_build.hydro" as acpib
import "$TMP/test_logic.asm" as logic

org host.ORG_BASE
emit host.header_wx(entry=host._start, text_end=text_end, mem_end=mem_end)
emit host.start_main(entry_fn=main)

main:
	do
		tail_invoke logic.run_tests
	end

emit smem.text
emit fdt.text
emit fdtb.text
emit acpi.text
emit acpib.text
emit logic.rodata
emit logic.text

align host.PAGE_SIZE
text_end:
emit host.footer
mem_end:
EOF

"$SAPPHIRE" build --target sysv_x64 "$TMP/test_exe.asm" -o "$TMP/test_x64"
chmod +x "$TMP/test_x64"
run_x64 "$TMP/test_x64"

"$SAPPHIRE" build --target aapcs64 "$TMP/test_exe.asm" -o "$TMP/test_a64"
chmod +x "$TMP/test_a64"
if [ "$HOST_ARCH" = "aarch64" ] || [ -n "${A64_QEMU:-}" ]; then
	run_a64 "$TMP/test_a64"
fi

echo "PASS: std/hw/fdt_build & std/hw/acpi_build verified across 6 ABIs + parser round-trips!"
