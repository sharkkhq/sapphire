# TUN facade packet fixtures (`std/os/tun`)

Hexadecimal layer-3 IP packets, one byte per two hex digits, whitespace
insignificant. `tests/test_std_tun.sh` embeds these files into a dual-arch
runtime harness (`sysv_x64` native and `aapcs64` under QEMU) and verifies
`tun.packet_family` without requiring a privileged TUN device.

| File | Bytes | Expected `packet_family` | Why |
| --- | --- | --- | --- |
| `ipv4_header.hex` | 20 | `TUN_IPV4` (4) | Minimum IPv4 header (version nibble 4) |
| `ipv4_udp.hex` | 28 | `TUN_IPV4` (4) | IPv4 header (20) + UDP header (8) |
| `ipv6_header.hex` | 40 | `TUN_IPV6` (6) | Minimum IPv6 header (version nibble 6) |
| `ipv6_udp.hex` | 48 | `TUN_IPV6` (6) | IPv6 header (40) + UDP header (8) |
| `ipv4_truncated.hex` | 19 | `0` | IPv4 version but shorter than the 20-byte header |
| `ipv6_truncated.hex` | 39 | `0` | IPv6 version but shorter than the 40-byte header |
| `bad_version.hex` | 20 | `0` | Version nibble 3 is neither IPv4 nor IPv6 |
| `short_prefix.hex` | 1 | `0` | Only the version nibble is present |

The packets are hand-built byte strings (no captured traffic and no external
fixture dependency). The same classifier drives the Darwin utun address-family
header adapter and is usable by callers to validate packets before `write`.
