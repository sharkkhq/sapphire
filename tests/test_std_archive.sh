#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/test_common.sh"

TMP=$(mktemp -d /tmp/opencode/test_std_archive.XXXXXX)
trap 'rm -rf "$TMP"' EXIT

echo "=== 1. Import-Only Zero-Byte Guarantee (aapcs64 + sysv_x64) ==="
cat > "$TMP/import_only.asm" <<'EOF'
import "std/storage/tar.hydro" as tar
import "std/storage/zip.hydro" as zip
EOF

for target in aapcs64 sysv_x64; do
    ./sapphire build --target "$target" "$TMP/import_only.asm" -o "$TMP/imp_${target}.bin"
    sz=$(wc -c < "$TMP/imp_${target}.bin")
    if [ "$sz" -ne 0 ]; then
        echo "FAIL: import-only emitted $sz bytes on $target (expected 0)"
        exit 1
    fi
done
echo "PASS: Importing std/storage/tar.hydro and std/storage/zip.hydro emits 0 bytes on aapcs64 and sysv_x64!"

echo "=== 2. 6-ABI Pin-Safe Contract, Lint & Format Verification ==="
ALL_6_ABIS="sysv_x64,win64_x64,darwin_x64,aapcs64,win64_a64,darwin_a64"
for mod in std/storage/tar.hydro std/storage/zip.hydro; do
    check_out=$(./sapphire check --target "$ALL_6_ABIS" --check-unemitted --std-pin --pin-safe --lint --fmt "$mod")
    printf '%s\n' "$check_out"
    for target in sysv_x64 win64_x64 darwin_x64 aapcs64 win64_a64 darwin_a64; do
        summary=$(printf '%s\n' "$check_out" | awk -v t="# target: $target" '
            $0 == t { in_t = 1; next }
            /^# target: / { in_t = 0 }
            in_t && /^# check summary:/ { print }
        ')
        if ! printf '%s\n' "$summary" | grep -qE '^# check summary: [1-9][0-9]* proven, 0 violated, 0 unproven, 0 findings$'; then
            echo "FAIL: unexpected check summary for $mod on $target: $summary"
            exit 1
        fi
    done
done
echo "PASS: Both std/storage/tar.hydro and std/storage/zip.hydro PROVEN with 0 findings across all 6 ABIs!"

echo "=== 3. Generate Reference Python tarfile & zipfile Fixtures ==="
python3 - "$TMP/py.tar" "$TMP/py.zip" <<'PYEOF'
import io, sys, tarfile, zipfile

tar_path, zip_path = sys.argv[1], sys.argv[2]

with tarfile.open(tar_path, "w", format=tarfile.USTAR_FORMAT) as tf:
    payload = b"Python tarfile fixture payload 12345!\n"
    ti = tarfile.TarInfo("pkg/readme.txt")
    ti.size = len(payload)
    ti.mode = 0o644
    ti.uid = 501
    ti.gid = 20
    ti.mtime = 1700001234
    tf.addfile(ti, io.BytesIO(payload))

    di = tarfile.TarInfo("pkg/empty_dir")
    di.type = tarfile.DIRTYPE
    di.mode = 0o755
    di.size = 0
    tf.addfile(di)

with zipfile.ZipFile(zip_path, "w") as zf:
    zf.comment = b"Sapphire ZIP comment!"
    zf.writestr("py_store.txt", b"Hello from Python ZIP_STORED!", compress_type=zipfile.ZIP_STORED)
    zf.writestr("py_deflate.txt", b"Repeating Python DEFLATE test line! " * 6, compress_type=zipfile.ZIP_DEFLATED)
PYEOF

echo "=== 4. Dual-Arch Runtime Round-Trip + Interop + Negative Tests ==="
cat > "$TMP/runtime_test.asm" <<'EOF'
import "std/abi/elf64.asm" as elf
import "std/abi/linux.asm" as sys
import "std/os/linux.asm" as linux
import "std/hash/crc32.hydro" as crc32
import "std/compress/deflate.hydro" as deflate
import "std/storage/tar.hydro" as tar
import "std/storage/zip.hydro" as zip

org 0x400000

ehdr:
	emit elf.elf64_wx_header(entry=_start, base=ehdr, rx_size=text_end - ehdr, rw_off=rw_start - ehdr, rw_vaddr=rw_start, rw_filesz=file_end - rw_start, rw_memsz=mem_end - rw_start)

emit crc32.rodata
emit crc32.text
emit deflate.rodata
emit deflate.text
emit tar.text
emit zip.text
emit linux.text

align 16
// Test strings & fixtures
s_oct_644:     byte "000644 ", 0
s_oct_spaces:  byte "      "
s_oct_bad:     byte "000844", 0
s_oct_ovf:     byte "77777777777777777777777"
s_b256_pos:    byte 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00
s_b256_neg:    byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xfe

s_tar_name1:   byte "hello.txt"
s_tar_pfx1:    byte "dir"
s_tar_data1:   byte "Hello from Sapphire tar!", 10
s_tar_name2:   byte "sub/"
s_tar_name3:   byte "link.txt"
s_tar_link3:   byte "dir/hello.txt"

s_py_tname1:   byte "pkg/readme.txt"
s_py_tdata1:   byte "Python tarfile fixture payload 12345!", 10

s_zip_name1:   byte "stored.txt"
s_zip_data1:   byte "Stored payload in Sapphire ZIP!"
s_zip_name2:   byte "deflated.txt"
s_zip_chunk:   byte "Sapphire ZIP + DEFLATE + CRC32 freestanding round-trip! "

s_py_zname1:   byte "py_store.txt"
s_py_zdata1:   byte "Hello from Python ZIP_STORED!"
s_py_zname2:   byte "py_deflate.txt"
s_py_zchunk:   byte "Repeating Python DEFLATE test line! "

align 16
// byte_eq(a: *const u8, b: *const u8, len: usize) -> u64 (1 if equal, 0 if not)
byte_eq:
	do
		let p0 @ abi.arg0, p1 @ abi.arg1, n @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
		while n ~= 0 do
			t0 = mem8[p0]
			t1 = mem8[p1]
			if t0 ~= t1 then
				r0 = 0
				ret
			end
			p0 += 1
			p1 += 1
			n -= 1
		end
		r0 = 1
		ret
	end

align 16
// memcpy_bytes(dst: *u8, src: *const u8, len: usize)
memcpy_bytes:
	do
		let d @ abi.arg0, s @ abi.arg1, n @ abi.arg2
		let b @ abi.t0
		while n ~= 0 do
			b = mem8[s]
			mem8[d] = b
			d += 1
			s += 1
			n -= 1
		end
		ret
	end

align 16
// memzero(dst: *u8, len: usize)
memzero:
	do
		let d @ abi.arg0, n @ abi.arg1
		let z @ abi.t0
		z = 0
		while n ~= 0 do
			mem8[d] = z
			d += 1
			n -= 1
		end
		ret
	end

align 16
// read_fd_all(fd: i64, dst: *u8, cap: usize) -> usize
read_fd_all:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let r0 @ abi.ret0
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			let fd @ abi.s0, dst @ abi.s1, cap @ abi.s2, tot @ abi.s3
			fd = a0
			dst = a1
			cap = a2
			tot = 0
			.loop:
			if tot >=u cap then
				goto .done
			end
			a0 = fd
			a1 = dst
			a1 += tot
			a2 = cap
			a2 -= tot
			invoke linux.read
			if r0 <=s 0 then
				goto .done
			end
			tot += r0
			goto .loop
			.done:
			r0 = tot
		end
		ret
	end

align 16
fail_code:
	do
		tail_invoke linux.exit
	end

align 16
_start:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
		let t0 @ abi.t0, t1 @ abi.t1
		let r0 @ abi.ret0, r1 @ abi.ret1
		let u0 @ abi.s0, u1 @ abi.s1, u2 @ abi.s2, u3 @ abi.s3, u4 @ abi.s4

		frame save abi.lr, align 16
			// =================================================================
			// PART A: std/storage/tar.hydro
			// =================================================================

			// A1: parse_octal tests
			addr.near @a0, s_oct_644
			a1 = 8
			invoke tar.parse_octal
			if r1 ~= 1 then
				a0 = 1
				invoke fail_code
			end
			if r0 ~= 0x1a4 then
				a0 = 2
				invoke fail_code
			end

			addr.near @a0, s_oct_spaces
			a1 = 6
			invoke tar.parse_octal
			if r1 ~= 1 then
				a0 = 3
				invoke fail_code
			end
			if r0 ~= 0 then
				a0 = 4
				invoke fail_code
			end

			addr.near @a0, s_oct_bad
			a1 = 7
			invoke tar.parse_octal
			if r1 ~= 0 then
				a0 = 5
				invoke fail_code
			end

			addr.near @a0, s_oct_ovf
			a1 = 23
			invoke tar.parse_octal
			if r1 ~= 0 then
				a0 = 6
				invoke fail_code
			end

			// GNU base-256 positive (+256)
			addr.near @a0, s_b256_pos
			a1 = 8
			invoke tar.parse_octal
			if r1 ~= 1 then
				a0 = 7
				invoke fail_code
			end
			if r0 ~= 256 then
				a0 = 8
				invoke fail_code
			end

			// GNU base-256 negative (-2)
			addr.near @a0, s_b256_neg
			a1 = 8
			invoke tar.parse_octal
			if r1 ~= 1 then
				a0 = 9
				invoke fail_code
			end
			movi @t0, -2
			if r0 ~= t0 then
				a0 = 10
				invoke fail_code
			end

			// A2: is_zero_block
			addr.near @a0, tar_buf
			a1 = 512
			invoke memzero
			addr.near @a0, tar_buf
			invoke tar.is_zero_block
			if r0 ~= 1 then
				a0 = 11
				invoke fail_code
			end
			addr.near @u0, tar_buf
			t0 = 1
			mem8[u0 + 300] = t0
			a0 = u0
			invoke tar.is_zero_block
			if r0 ~= 0 then
				a0 = 12
				invoke fail_code
			end

			// A3: Build 3-entry ustar tar archive in tar_buf
			addr.near @u0, tar_buf
			addr.near @u1, tar_ent
			a0 = u0
			a1 = 4096
			invoke memzero

			// Entry 1: dir/hello.txt (regular file, 25 bytes)
			a0 = u1
			a1 = tar.TarEntry.SIZE
			invoke memzero
			addr.near @t0, s_tar_name1
			mem64[u1 + tar.TarEntry.name_ptr] = t0
			t0 = 9
			mem64[u1 + tar.TarEntry.name_len] = t0
			addr.near @t0, s_tar_pfx1
			mem64[u1 + tar.TarEntry.prefix_ptr] = t0
			t0 = 3
			mem64[u1 + tar.TarEntry.prefix_len] = t0
			t0 = 25
			mem64[u1 + tar.TarEntry.data_len] = t0
			t0 = 0x1a4
			mem32[u1 + tar.TarEntry.mode] = t0
			t0 = 1000
			mem32[u1 + tar.TarEntry.uid] = t0
			mem32[u1 + tar.TarEntry.gid] = t0
			t0 = tar.TYPE_FILE
			mem8[u1 + tar.TarEntry.typeflag] = t0
			movi @t0, 1700000000
			mem64[u1 + tar.TarEntry.mtime] = t0

			a0 = u0
			a1 = u1
			invoke tar.write_header
			if r0 ~= 1 then
				a0 = 13
				invoke fail_code
			end
			// Copy 25-byte payload to tar_buf + 512
			a0 = u0
			a0 += 512
			addr.near @a1, s_tar_data1
			a2 = 25
			invoke memcpy_bytes

			// Entry 2 at +1024: sub/ (directory)
			a0 = u1
			a1 = tar.TarEntry.SIZE
			invoke memzero
			addr.near @t0, s_tar_name2
			mem64[u1 + tar.TarEntry.name_ptr] = t0
			t0 = 4
			mem64[u1 + tar.TarEntry.name_len] = t0
			t0 = 0x1ed
			mem32[u1 + tar.TarEntry.mode] = t0
			t0 = tar.TYPE_DIR
			mem8[u1 + tar.TarEntry.typeflag] = t0
			movi @t0, 1700000001
			mem64[u1 + tar.TarEntry.mtime] = t0

			a0 = u0
			a0 += 1024
			a1 = u1
			invoke tar.write_header
			if r0 ~= 1 then
				a0 = 14
				invoke fail_code
			end

			// Entry 3 at +1536: link.txt -> dir/hello.txt (symlink)
			a0 = u1
			a1 = tar.TarEntry.SIZE
			invoke memzero
			addr.near @t0, s_tar_name3
			mem64[u1 + tar.TarEntry.name_ptr] = t0
			t0 = 8
			mem64[u1 + tar.TarEntry.name_len] = t0
			addr.near @t0, s_tar_link3
			mem64[u1 + tar.TarEntry.link_ptr] = t0
			t0 = 13
			mem64[u1 + tar.TarEntry.link_len] = t0
			t0 = 0x1ff
			mem32[u1 + tar.TarEntry.mode] = t0
			t0 = tar.TYPE_SYMLINK
			mem8[u1 + tar.TarEntry.typeflag] = t0
			movi @t0, 1700000002
			mem64[u1 + tar.TarEntry.mtime] = t0

			a0 = u0
			a0 += 1536
			a1 = u1
			invoke tar.write_header
			if r0 ~= 1 then
				a0 = 15
				invoke fail_code
			end

			// Write EOF (1024 zero bytes) at +2048 -> total 3072 bytes
			a0 = u0
			a0 += 2048
			a1 = 1024
			invoke tar.write_eof
			if r1 ~= 1 then
				a0 = 16
				invoke fail_code
			end
			if r0 ~= 1024 then
				a0 = 17
				invoke fail_code
			end

			// Write generated tar to fd 3 for Python tarfile verification
			a0 = 3
			a1 = u0
			a2 = 3072
			invoke linux.write_all

			// A4: Parse generated tar back with tar.next_entry
			a0 = u0
			a1 = 3072
			a2 = 0
			a3 = u1
			invoke tar.next_entry
			if r0 ~= 1 then
				a0 = 18
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.data_len]
			if t0 ~= 25 then
				a0 = 19
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.next_off]
			if t0 ~= 1024 then
				a0 = 20
				invoke fail_code
			end
			a0 = mem64[u1 + tar.TarEntry.data_ptr]
			addr.near @a1, s_tar_data1
			a2 = 25
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 21
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.prefix_len]
			if t0 ~= 3 then
				a0 = 22
				invoke fail_code
			end

			// Entry 2
			a0 = u0
			a1 = 3072
			a2 = mem64[u1 + tar.TarEntry.next_off]
			a3 = u1
			invoke tar.next_entry
			if r0 ~= 1 then
				a0 = 23
				invoke fail_code
			end
			t0 = mem8[u1 + tar.TarEntry.typeflag]
			if t0 ~= tar.TYPE_DIR then
				a0 = 24
				invoke fail_code
			end

			// Entry 3
			a0 = u0
			a1 = 3072
			a2 = mem64[u1 + tar.TarEntry.next_off]
			a3 = u1
			invoke tar.next_entry
			if r0 ~= 1 then
				a0 = 25
				invoke fail_code
			end
			t0 = mem8[u1 + tar.TarEntry.typeflag]
			if t0 ~= tar.TYPE_SYMLINK then
				a0 = 26
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.link_len]
			if t0 ~= 13 then
				a0 = 27
				invoke fail_code
			end

			// EOF
			a0 = u0
			a1 = 3072
			a2 = mem64[u1 + tar.TarEntry.next_off]
			a3 = u1
			invoke tar.next_entry
			if r0 ~= 0 then
				a0 = 28
				invoke fail_code
			end

			// A5: Parse Python-generated tar from fd 5
			a0 = 5
			addr.near @a1, py_buf
			a2 = 16384
			invoke read_fd_all
			u2 = r0
			if u2 <u 1024 then
				a0 = 29
				invoke fail_code
			end
			addr.near @a0, py_buf
			a1 = u2
			a2 = 0
			a3 = u1
			invoke tar.next_entry
			if r0 ~= 1 then
				a0 = 30
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.name_len]
			if t0 ~= 14 then
				a0 = 31
				invoke fail_code
			end
			a0 = mem64[u1 + tar.TarEntry.name_ptr]
			addr.near @a1, s_py_tname1
			a2 = 14
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 32
				invoke fail_code
			end
			t0 = mem64[u1 + tar.TarEntry.data_len]
			if t0 ~= 38 then
				a0 = 33
				invoke fail_code
			end
			a0 = mem64[u1 + tar.TarEntry.data_ptr]
			addr.near @a1, s_py_tdata1
			a2 = 38
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 34
				invoke fail_code
			end

			// A6: Corrupt / truncated tar rejection
			// Truncated header (100 bytes)
			a0 = u0
			a1 = 100
			a2 = 0
			a3 = u1
			invoke tar.next_entry
			movi @t0, -1
			if r0 ~= t0 then
				a0 = 35
				invoke fail_code
			end
			// Truncated payload (520 bytes when data_len == 25)
			a0 = u0
			a1 = 520
			a2 = 0
			a3 = u1
			invoke tar.next_entry
			movi @t0, -1
			if r0 ~= t0 then
				a0 = 36
				invoke fail_code
			end
			// Corrupt checksum (mutate byte 0)
			t0 = mem8[u0]
			t0 += 1
			mem8[u0] = t0
			a0 = u0
			a1 = 3072
			a2 = 0
			a3 = u1
			invoke tar.next_entry
			movi @t0, -1
			if r0 ~= t0 then
				a0 = 37
				invoke fail_code
			end
			// write_header rejects name_len > 100
			t0 = 101
			mem64[u1 + tar.TarEntry.name_len] = t0
			a0 = u0
			a1 = u1
			invoke tar.write_header
			if r0 ~= 0 then
				a0 = 38
				invoke fail_code
			end
			// write_eof rejects cap < 1024
			a0 = u0
			a1 = 512
			invoke tar.write_eof
			if r1 ~= 0 then
				a0 = 39
				invoke fail_code
			end

			// =================================================================
			// PART B: std/storage/zip.hydro + crc32 + deflate
			// =================================================================

			// Prepare compressible payload (56 * 8 = 448 bytes) in raw_buf
			addr.near @u0, raw_buf
			u1 = 0
			u2 = 0
			while u1 <u 8 do
				a0 = u0
				a0 += u2
				addr.near @a1, s_zip_chunk
				a2 = 56
				invoke memcpy_bytes
				u2 += 56
				u1 += 1
			end

			// Compress raw_buf (448 bytes) into comp_buf using deflate.compress
			addr.near @a0, raw_buf
			a1 = 448
			addr.near @a2, comp_buf
			a3 = 2048
			addr.near @a4, def_scratch
			invoke deflate.compress
			if r1 ~= 1 then
				a0 = 40
				invoke fail_code
			end
			u3 = r0
			if u3 == 0 then
				a0 = 41
				invoke fail_code
			end

			// Build 2-entry ZIP archive in zip_buf
			// u0 = zip_buf base, u4 = write cursor
			addr.near @u0, zip_buf
			u4 = 0

			// --- ZIP Entry 1: stored.txt (METHOD_STORE, 31 bytes) ---
			addr.near @u1, zent1
			a0 = u1
			a1 = zip.ZipEntry.SIZE
			invoke memzero
			addr.near @a0, s_zip_data1
			a1 = 31
			invoke crc32.hash
			mem32[u1 + zip.ZipEntry.crc32] = r0
			addr.near @t0, s_zip_name1
			mem64[u1 + zip.ZipEntry.name_ptr] = t0
			t0 = 10
			mem64[u1 + zip.ZipEntry.name_len] = t0
			t0 = 31
			mem64[u1 + zip.ZipEntry.comp_size] = t0
			mem64[u1 + zip.ZipEntry.uncomp_size] = t0
			mem64[u1 + zip.ZipEntry.local_hdr_off] = u4
			t0 = zip.METHOD_STORE
			mem16[u1 + zip.ZipEntry.method] = t0

			a0 = u0
			a0 += u4
			a1 = 4096
			a1 -= u4
			a2 = u1
			invoke zip.write_local_header
			if r1 ~= 1 then
				a0 = 42
				invoke fail_code
			end
			u4 += r0
			a0 = u0
			a0 += u4
			addr.near @a1, s_zip_data1
			a2 = 31
			invoke memcpy_bytes
			u4 += 31

			// --- ZIP Entry 2: deflated.txt (METHOD_DEFLATE, 448 -> u3 bytes) ---
			addr.near @u2, zent2
			a0 = u2
			a1 = zip.ZipEntry.SIZE
			invoke memzero
			addr.near @a0, raw_buf
			a1 = 448
			invoke crc32.hash
			mem32[u2 + zip.ZipEntry.crc32] = r0
			addr.near @t0, s_zip_name2
			mem64[u2 + zip.ZipEntry.name_ptr] = t0
			t0 = 12
			mem64[u2 + zip.ZipEntry.name_len] = t0
			mem64[u2 + zip.ZipEntry.comp_size] = u3
			t0 = 448
			mem64[u2 + zip.ZipEntry.uncomp_size] = t0
			mem64[u2 + zip.ZipEntry.local_hdr_off] = u4
			t0 = zip.METHOD_DEFLATE
			mem16[u2 + zip.ZipEntry.method] = t0

			a0 = u0
			a0 += u4
			a1 = 4096
			a1 -= u4
			a2 = u2
			invoke zip.write_local_header
			if r1 ~= 1 then
				a0 = 43
				invoke fail_code
			end
			u4 += r0
			a0 = u0
			a0 += u4
			addr.near @a1, comp_buf
			a2 = u3
			invoke memcpy_bytes
			u4 += u3

			// --- Central Directory ---
			addr.near @t0, zeocd
			mem32[t0 + zip.ZipEocd.cd_off] = u4
			u3 = u4

			a0 = u0
			a0 += u4
			a1 = 4096
			a1 -= u4
			a2 = u1
			invoke zip.write_cd_header
			if r1 ~= 1 then
				a0 = 44
				invoke fail_code
			end
			u4 += r0

			a0 = u0
			a0 += u4
			a1 = 4096
			a1 -= u4
			a2 = u2
			invoke zip.write_cd_header
			if r1 ~= 1 then
				a0 = 45
				invoke fail_code
			end
			u4 += r0

			// --- EOCD ---
			addr.near @t1, zeocd
			t0 = u4
			t0 -= u3
			mem32[t1 + zip.ZipEocd.cd_size] = t0
			t0 = 2
			mem16[t1 + zip.ZipEocd.total_entries] = t0
			mem16[t1 + zip.ZipEocd.disk_entries] = t0
			t0 = 0
			mem16[t1 + zip.ZipEocd.comment_len] = t0

			a0 = u0
			a0 += u4
			a1 = 4096
			a1 -= u4
			a2 = t1
			invoke zip.write_eocd
			if r1 ~= 1 then
				a0 = 46
				invoke fail_code
			end
			u4 += r0

			// Write generated ZIP to fd 4 for Python zipfile verification
			a0 = 4
			a1 = u0
			a2 = u4
			invoke linux.write_all

			// B2: Parse generated ZIP back in Sapphire
			addr.near @u1, zeocd_out
			a0 = u0
			a1 = u4
			a2 = u1
			invoke zip.find_eocd
			if r0 ~= 1 then
				a0 = 47
				invoke fail_code
			end
			t0 = mem16[u1 + zip.ZipEocd.total_entries]
			if t0 ~= 2 then
				a0 = 48
				invoke fail_code
			end

			// Parse Entry 1 (STORE)
			addr.near @u2, zent_out
			a0 = u0
			a1 = u4
			a2 = mem32[u1 + zip.ZipEocd.cd_off]
			a3 = u2
			invoke zip.next_cd_entry
			if r0 ~= 1 then
				a0 = 49
				invoke fail_code
			end
			t0 = mem16[u2 + zip.ZipEntry.method]
			if t0 ~= zip.METHOD_STORE then
				a0 = 50
				invoke fail_code
			end
			a0 = mem64[u2 + zip.ZipEntry.data_ptr]
			addr.near @a1, s_zip_data1
			a2 = 31
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 51
				invoke fail_code
			end

			// Parse Entry 2 (DEFLATE)
			a0 = u0
			a1 = u4
			a2 = mem64[u2 + zip.ZipEntry.next_cd_off]
			a3 = u2
			invoke zip.next_cd_entry
			if r0 ~= 1 then
				a0 = 52
				invoke fail_code
			end
			t0 = mem16[u2 + zip.ZipEntry.method]
			if t0 ~= zip.METHOD_DEFLATE then
				a0 = 53
				invoke fail_code
			end
			a0 = mem64[u2 + zip.ZipEntry.data_ptr]
			a1 = mem64[u2 + zip.ZipEntry.comp_size]
			addr.near @a2, decomp_buf
			a3 = 2048
			addr.near @a4, def_scratch
			invoke deflate.decompress
			if r1 ~= 1 then
				a0 = 54
				invoke fail_code
			end
			if r0 ~= 448 then
				a0 = 55
				invoke fail_code
			end
			addr.near @a0, decomp_buf
			addr.near @a1, raw_buf
			a2 = 448
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 56
				invoke fail_code
			end
			addr.near @a0, decomp_buf
			a1 = 448
			invoke crc32.hash
			t0 = mem32[u2 + zip.ZipEntry.crc32]
			if r0:32 ~= t0:32 then
				a0 = 57
				invoke fail_code
			end

			// B3: Parse Python-generated ZIP (with comment, STORE + DEFLATE) from fd 6
			a0 = 6
			addr.near @a1, py_buf
			a2 = 16384
			invoke read_fd_all
			u3 = r0
			if u3 <u 64 then
				a0 = 58
				invoke fail_code
			end
			addr.near @a0, py_buf
			a1 = u3
			a2 = u1
			invoke zip.find_eocd
			if r0 ~= 1 then
				a0 = 59
				invoke fail_code
			end
			t0 = mem16[u1 + zip.ZipEocd.total_entries]
			if t0 ~= 2 then
				a0 = 60
				invoke fail_code
			end
			t0 = mem16[u1 + zip.ZipEocd.comment_len]
			if t0 ~= 21 then
				a0 = 61
				invoke fail_code
			end

			// Python ZIP entry 1: py_store.txt
			addr.near @a0, py_buf
			a1 = u3
			a2 = mem32[u1 + zip.ZipEocd.cd_off]
			a3 = u2
			invoke zip.next_cd_entry
			if r0 ~= 1 then
				a0 = 62
				invoke fail_code
			end
			a0 = mem64[u2 + zip.ZipEntry.data_ptr]
			addr.near @a1, s_py_zdata1
			a2 = 29
			invoke byte_eq
			if r0 ~= 1 then
				a0 = 63
				invoke fail_code
			end

			// Python ZIP entry 2: py_deflate.txt
			addr.near @a0, py_buf
			a1 = u3
			a2 = mem64[u2 + zip.ZipEntry.next_cd_off]
			a3 = u2
			invoke zip.next_cd_entry
			if r0 ~= 1 then
				a0 = 64
				invoke fail_code
			end
			a0 = mem64[u2 + zip.ZipEntry.data_ptr]
			a1 = mem64[u2 + zip.ZipEntry.comp_size]
			addr.near @a2, decomp_buf
			a3 = 2048
			addr.near @a4, def_scratch
			invoke deflate.decompress
			if r1 ~= 1 then
				a0 = 65
				invoke fail_code
			end
			if r0 ~= 216 then
				a0 = 66
				invoke fail_code
			end
			addr.near @a0, decomp_buf
			a1 = 216
			invoke crc32.hash
			t0 = mem32[u2 + zip.ZipEntry.crc32]
			if r0:32 ~= t0:32 then
				a0 = 67
				invoke fail_code
			end

			// B4: Corrupt / truncated ZIP rejection
			// Truncated buffer (< 22 bytes)
			a0 = u0
			a1 = 21
			a2 = u1
			invoke zip.find_eocd
			if r0 ~= 0 then
				a0 = 68
				invoke fail_code
			end
			// Corrupt EOCD signature
			t0 = u4
			t0 -= 22
			t1 = 0
			mem32[u0 + t0] = t1
			a0 = u0
			a1 = u4
			a2 = u1
			invoke zip.find_eocd
			if r0 ~= 0 then
				a0 = 69
				invoke fail_code
			end
			// Corrupt local file header signature (byte 0)
			mem32[u0] = t1
			a0 = u0
			a1 = u4
			a2 = mem32[u1 + zip.ZipEocd.cd_off]
			a3 = u2
			invoke zip.next_cd_entry
			if r0 ~= 0 then
				a0 = 70
				invoke fail_code
			end
			// Short buffer on write_local_header / write_cd_header / write_eocd
			a0 = u0
			a1 = 10
			a2 = u2
			invoke zip.write_local_header
			if r1 ~= 0 then
				a0 = 71
				invoke fail_code
			end
			a0 = u0
			a1 = 10
			a2 = u2
			invoke zip.write_cd_header
			if r1 ~= 0 then
				a0 = 72
				invoke fail_code
			end
			a0 = u0
			a1 = 10
			a2 = u1
			invoke zip.write_eocd
			if r1 ~= 0 then
				a0 = 73
				invoke fail_code
			end

			// All tests passed!
			a0 = 0
			invoke linux.exit
		end
	end

align 4096
text_end:

rw_start:
	qword 0
file_end:
region bss, nobits, align=16
tar_ent:     reserve u8[128]
zent1:       reserve u8[96]
zent2:       reserve u8[96]
zent_out:    reserve u8[96]
zeocd:       reserve u8[32]
zeocd_out:   reserve u8[32]
tar_buf:     reserve u8[4096]
zip_buf:     reserve u8[4096]
raw_buf:     reserve u8[2048]
comp_buf:    reserve u8[2048]
decomp_buf:  reserve u8[2048]
py_buf:      reserve u8[16384]
def_scratch: reserve u8[8192]
end
emit bss
mem_end:
EOF

verify_outputs() {
    local target="$1"
    python3 - "$TMP/out_${target}.tar" "$TMP/out_${target}.zip" <<'PYEOF'
import sys, tarfile, zipfile

tar_path, zip_path = sys.argv[1], sys.argv[2]

with tarfile.open(tar_path, "r:") as tf:
    members = tf.getmembers()
    assert len(members) == 3, f"expected 3 tar members, got {len(members)}"
    m0, m1, m2 = members
    assert m0.name == "dir/hello.txt", f"unexpected m0.name={m0.name!r}"
    assert m0.isfile() and m0.mode == 0o644 and m0.uid == 1000 and m0.gid == 1000 and m0.mtime == 1700000000
    assert tf.extractfile(m0).read() == b"Hello from Sapphire tar!\n"
    assert m1.name in ("sub", "sub/") and m1.isdir() and m1.mode == 0o755
    assert m2.name == "link.txt" and m2.issym() and m2.linkname == "dir/hello.txt"

with zipfile.ZipFile(zip_path, "r") as zf:
    bad = zf.testzip()
    assert bad is None, f"zipfile.testzip() failed on {bad}"
    infos = zf.infolist()
    assert len(infos) == 2, f"expected 2 zip entries, got {len(infos)}"
    assert infos[0].filename == "stored.txt" and infos[0].compress_type == zipfile.ZIP_STORED
    assert zf.read("stored.txt") == b"Stored payload in Sapphire ZIP!"
    assert infos[1].filename == "deflated.txt" and infos[1].compress_type == zipfile.ZIP_DEFLATED
    assert zf.read("deflated.txt") == b"Sapphire ZIP + DEFLATE + CRC32 freestanding round-trip! " * 8
PYEOF
}

if [ "$A64_CAN_RUN" -eq 1 ]; then
    ./sapphire build --target aapcs64 "$TMP/runtime_test.asm" -o "$TMP/test_a64"
    chmod +x "$TMP/test_a64"
    run_a64 "$TMP/test_a64" 3>"$TMP/out_aapcs64.tar" 4>"$TMP/out_aapcs64.zip" 5<"$TMP/py.tar" 6<"$TMP/py.zip"
    verify_outputs aapcs64
    echo "PASS: aapcs64 runtime + Python tarfile/zipfile verification!"
else
    echo "SKIP: aapcs64 runtime (no emulator/host)"
fi

if [ "$X64_CAN_RUN" -eq 1 ]; then
    ./sapphire build --target sysv_x64 "$TMP/runtime_test.asm" -o "$TMP/test_x64"
    chmod +x "$TMP/test_x64"
    run_x64 "$TMP/test_x64" 3>"$TMP/out_sysv_x64.tar" 4>"$TMP/out_sysv_x64.zip" 5<"$TMP/py.tar" 6<"$TMP/py.zip"
    verify_outputs sysv_x64
    echo "PASS: sysv_x64 runtime + Python tarfile/zipfile verification!"
else
    echo "SKIP: sysv_x64 runtime (no emulator/host)"
fi

echo "ALL std/storage/{tar,zip}.asm TESTS PASSED!"
