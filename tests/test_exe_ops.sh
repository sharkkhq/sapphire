#!/usr/bin/env bash
# End-to-End Verification Suite for Issue #93:
#   `sapphire inspect`, `sapphire status`, and `sapphire update`
set -euo pipefail
ulimit -c 0 2>/dev/null || true

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KY="$(realpath "${SAPPHIRE:-$ROOT/sapphire}")"

HOST_ARCH="$(uname -m)"
if [ "$HOST_ARCH" = "aarch64" ] || [ "$HOST_ARCH" = "arm64" ]; then
	HOST_ABI="aapcs64"
else
	HOST_ABI="sysv_x64"
fi

TMP_BASE="/tmp/opencode"
mkdir -p "$TMP_BASE" 2>/dev/null || TMP_BASE="/tmp"
TMP="$(mktemp -d "$TMP_BASE/test_exe_ops.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

echo "=== Issue #93 EXE Operations Test Suite (inspect / status / update) [$HOST_ABI] ==="

# Locate or build host `hydro` compiler into $TMP/bin alongside a copy of `sapphire`
mkdir -p "$TMP/bin"
cp "$KY" "$TMP/bin/sapphire"
chmod +x "$TMP/bin/sapphire"
"$KY" build --target "$HOST_ABI" "$ROOT/tools/hydro/hydro.asm" -o "$TMP/bin/hydro"
chmod +x "$TMP/bin/hydro"
KY_BIN="$TMP/bin/sapphire"
HYDRO_BIN="$TMP/bin/hydro"

# Prepare isolated custom std/ tree with a versioned test module (used + unused routines)
make_custom_std() {
	local dst="$1"
	mkdir -p "$dst/abi" "$dst/testmod"
	cp "$ROOT/std/abi/linux.asm" "$dst/abi/linux.asm"
	cat > "$dst/testmod/ops_helper.asm" <<'EOF'
module_version 1, 0, 0

contract used_add
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

contract dead_unused
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

region text, exec, align=16
used_add:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 10
		ret
	end

dead_unused:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 99
		ret
	end
end
EOF
}

STD_CUSTOM="$TMP/custom_std"
make_custom_std "$STD_CUSTOM"

# Helper to build a EXE1 app that imports custom std/testmod/ops_helper.asm, local helper, incbin asset, and -DFOO=7
make_app_project() {
	local pdir="$1"
	mkdir -p "$pdir/sub" "$pdir/assets"
	printf 'ASSET-DATA-V1-0123456789' > "$pdir/assets/blob.bin"
	cat > "$pdir/sub/local_math.asm" <<'EOF'
module_version 1, 0, 0

contract add_one
	inputs    abi.arg0
	outputs   abi.ret0
	clobbers  abi.ret0, flags
	stack_max 0
	stack_net 0
end

region text, exec, align=16
add_one:
	do
		let x @ abi.arg0, r0 @ abi.ret0
		r0 := x
		r0 += 1
		ret
	end
end
EOF
	cat > "$pdir/app.asm" <<'EOF'
module_version 1, 0, 0
import "std/testmod/ops_helper.asm" as helper
import "sub/local_math.asm" as lmath

export _start

contract _start
	inputs    none
	outputs   abi.ret0
	clobbers  abi.volatile_gp, flags
	stack_max 64
	stack_net 0
end

region text, exec, align=16
_start:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		frame save abi.lr, align 16
			a0 = FOO
			invoke helper.used_add
			a0 := r0
			invoke lmath.add_one
			addr @t0, ro_blob
			t0 = mem8[t0]
			r0 += t0
		end
		ret
	end
emit helper.text
emit lmath.text
end

region rodata, alloc, align=16
ro_blob:
	incbin "assets/blob.bin"
end

region relro, relro, align=16
fn_tbl:
	qword _start
	qword ro_blob
end

region data, write, align=16
rw_slot:
	qword 0x1234
end
EOF
}

echo "=== 1. sapphire inspect (human & --toml: header, segments, DBG0, ISA0, SIG0, DEP0, EXE_LIB, capsule) ==="
PROJ1="$TMP/proj1"
make_app_project "$PROJ1"
"$KY_BIN" build --target "$HOST_ABI" --emit exe --prune --embed-source -DFOO=7 -S "$STD_CUSTOM" "$PROJ1/app.asm" -o "$TMP/app1.exe"

# Sign a copy with vendor trust tier to test SIG0 reporting in inspect
SEED_HEX="9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"
printf '%s\n' "$SEED_HEX" > "$TMP/vendor.key"
"$KY_BIN" sign "$TMP/app1.exe" -o "$TMP/app1_signed.exe" --key "$TMP/vendor.key" --trust vendor

# Craft a valid EXE1 with a DEP0_KIND_EXE_LIB input entry + ISA0 + DBG0 to verify EXE_LIB inspection too
python3 - "$TMP/app1.exe" "$TMP/app1_with_lib.exe" "$TMP/app1_legacy.exe" <<'PYEOF'
import struct, sys

src, out_lib, out_leg = sys.argv[1], sys.argv[2], sys.argv[3]
data = bytearray(open(src, "rb").read())

def crc32c(buf):
    c = 0xffffffff
    for b in buf:
        c ^= b
        for _ in range(8):
            c = (c >> 1) ^ (0x82f63b78 if (c & 1) else 0)
    return c ^ 0xffffffff

def fix_crc(buf):
    scnt, ecnt = buf[7], buf[8]
    mend = 64 + scnt * 32 + ecnt * 16
    buf[60:64] = b"\x00\x00\x00\x00"
    struct.pack_into("<I", buf, 60, crc32c(buf[:mend]))

# 1. Produce LEGACY EXE1 by stripping DEP0 extension cleanly
scnt, ecnt = data[7], data[8]
ext_base = 64 + scnt * 32
TAG_DEP0 = 0x30504544
exts = [struct.unpack_from("<IIII", data, ext_base + i * 16) for i in range(ecnt)]
dep_idx = next(i for i, e in enumerate(exts) if e[0] == TAG_DEP0)
dep_fo, dep_sz = exts[dep_idx][2], exts[dep_idx][3]

# Strip DEP0 descriptor and trailing DEP0 bytes (DEP0 is last in file)
leg = bytearray(data[:dep_fo])
new_exts = [e for e in exts if e[0] != TAG_DEP0]
leg[8] = len(new_exts)
for i, e in enumerate(new_exts):
    struct.pack_into("<IIII", leg, ext_base + i * 16, *e)
# Zero vacated descriptor slot in page 0
old_mend = ext_base + ecnt * 16
new_mend = ext_base + len(new_exts) * 16
leg[new_mend:old_mend] = b"\x00" * (old_mend - new_mend)
struct.pack_into("<Q", leg, 48, len(leg))
fix_crc(leg)
open(out_leg, "wb").write(leg)

# 2. Produce valid EXE1 where one Dep0Input has kind=DEP0_KIND_EXE_LIB (6)
with_lib = bytearray(data)
in_cnt = struct.unpack_from("<I", with_lib, dep_fo + 0xF0)[0]
in_off = struct.unpack_from("<I", with_lib, dep_fo + 0xF8)[0]
assert in_cnt >= 1
# Change last input's kind to DEP0_KIND_EXE_LIB (6)
last_in = dep_fo + in_off + (in_cnt - 1) * 48
with_lib[last_in + 6] = 6
open(out_lib, "wb").write(with_lib)
PYEOF

# Inspect unsigned, signed, and exe_lib images (both human and --toml)
INSP_HUM="$("$KY_BIN" inspect "$TMP/app1.exe")"
INSP_TOML="$("$KY_BIN" inspect --toml "$TMP/app1.exe")"
INSP_SIGNED_TOML="$("$KY_BIN" inspect --toml "$TMP/app1_signed.exe")"
INSP_LIB_TOML="$("$KY_BIN" inspect --toml "$TMP/app1_with_lib.exe")"

python3 - "$INSP_HUM" "$INSP_TOML" "$INSP_SIGNED_TOML" "$INSP_LIB_TOML" <<'PYEOF'
import sys, tomllib

hum, t_uns, t_sig, t_lib = sys.argv[1:5]
for kw in ("EXE1 arch=", "DBG0.build_id:", "SIG0: unsigned", "SEG_RX", "SEG_RO", "SEG_RO_REL", "SEG_RW", "DEP0:", "sapphire:", "recipe_digest:", "capsule(RBY1):", "FOO=7", "std/testmod/ops_helper.asm", "assets/blob.bin"):
    assert kw in hum, f"missing {kw!r} in human inspect output:\n{hum}"

u = tomllib.loads(t_uns)
assert u["kind"] == "user" and u["flags"] == "pic" and u["signed"] is False
assert len(u["build_id"]) == 64
assert len(u["segment"]) == 4
assert {s["kind"] for s in u["segment"]} == {"SEG_RX", "SEG_RO", "SEG_RO_REL", "SEG_RW"}
d = u["dep0"]
assert d["pruned"] is True and d["pic"] is True and d["has_src_capsule"] is True
assert d["capsule_file_count"] >= 3 and d["capsule_raw_bytes"] > 0 and d["capsule_comp_bytes"] > 0
assert any(x["name"] == "FOO" and x["val"] == 7 for x in d["define"])
kinds = {x["kind"] for x in d["input"]}
assert {"std", "local", "incbin"}.issubset(kinds), f"unexpected input kinds: {kinds}"

s = tomllib.loads(t_sig)
assert s["signed"] is True and s["trust_tier"] == "vendor"
assert s["build_id"] == u["build_id"]

l = tomllib.loads(t_lib)
assert any(x["kind"] == "exe_lib" for x in l["dep0"]["input"]), "exe_lib input missing in inspect"
PYEOF

# Malformed EXE1 must fail inspect cleanly
printf 'NOT-A-EXE-FILE' > "$TMP/bad.exe"
if "$KY_BIN" inspect "$TMP/bad.exe" >/dev/null 2>&1; then
	echo "FAIL: inspect accepted invalid EXE1"
	exit 1
fi
echo "  PASS: inspect (human + valid TOML, unsigned/signed SIG0, segments, DBG0, DEP0, EXE_LIB, RBY1 capsule, malformed rejection)"

echo "=== 2. sapphire status (FRESH, LEGACY, NO_SOURCE, recursive directory scan, --toml) ==="
ST_FRESH="$("$KY_BIN" status --source-root "$PROJ1" -S "$STD_CUSTOM" "$TMP/app1.exe")"
printf '%s\n' "$ST_FRESH" | grep -q '^FRESH ' || { echo "FAIL: expected FRESH, got: $ST_FRESH"; exit 1; }

ST_FRESH_TOML="$("$KY_BIN" status --toml --source-root "$PROJ1" -S "$STD_CUSTOM" "$TMP/app1.exe")"
python3 - "$ST_FRESH_TOML" <<'PYEOF'
import sys, tomllib
doc = tomllib.loads(sys.argv[1])
assert len(doc["binary"]) == 1
assert doc["binary"][0]["status"] == "FRESH"
assert len(doc["binary"][0]["build_id"]) == 64
PYEOF

ST_LEG="$("$KY_BIN" status -S "$STD_CUSTOM" "$TMP/app1_legacy.exe")"
printf '%s\n' "$ST_LEG" | grep -q '^LEGACY ' || { echo "FAIL: expected LEGACY, got: $ST_LEG"; exit 1; }

# NO_SOURCE: build WITHOUT --embed-source, move to empty dir, bump std/, check status
PROJ_NOSRC="$TMP/proj_nosrc"
make_app_project "$PROJ_NOSRC"
mkdir -p "$TMP/empty_nosrc"
"$KY_BIN" build --target "$HOST_ABI" --emit exe -DFOO=7 -S "$STD_CUSTOM" "$PROJ_NOSRC/app.asm" -o "$TMP/empty_nosrc/orphan.exe"
rm -rf "$PROJ_NOSRC"

STD_BUMP="$TMP/std_bump_nosrc"
cp -r "$STD_CUSTOM" "$STD_BUMP"
sed -i 's/module_version 1, 0, 0/module_version 1, 0, 1/' "$STD_BUMP/testmod/ops_helper.asm"

ST_NOSRC="$(cd "$TMP/empty_nosrc" && "$KY_BIN" status -S "$STD_BUMP" "$TMP/empty_nosrc/orphan.exe")"
printf '%s\n' "$ST_NOSRC" | grep -q '^NO_SOURCE ' || { echo "FAIL: expected NO_SOURCE, got: $ST_NOSRC"; exit 1; }
if (cd "$TMP/empty_nosrc" && "$KY_BIN" update -S "$STD_BUMP" "$TMP/empty_nosrc/orphan.exe" >/dev/null 2>&1); then
	echo "FAIL: update should fail on NO_SOURCE binary"
	exit 1
fi
if "$KY_BIN" update -S "$STD_CUSTOM" "$TMP/app1_legacy.exe" >/dev/null 2>&1; then
	echo "FAIL: update should fail on LEGACY binary"
	exit 1
fi

# Recursive directory scan (sorted order)
mkdir -p "$TMP/scan_dir/b_sub" "$TMP/scan_dir/a_sub"
cp "$TMP/app1.exe" "$TMP/scan_dir/b_sub/z.exe"
cp "$TMP/app1_legacy.exe" "$TMP/scan_dir/a_sub/a.exe"
ST_DIR="$("$KY_BIN" status --source-root "$PROJ1" -S "$STD_CUSTOM" "$TMP/scan_dir")"
python3 - "$ST_DIR" <<'PYEOF'
import sys
lines = [l for l in sys.argv[1].splitlines() if l.strip()]
assert len(lines) == 2, f"expected 2 lines, got {lines}"
assert lines[0].startswith("LEGACY ") and "a_sub/a.exe" in lines[0], lines
assert lines[1].startswith("FRESH ") and "b_sub/z.exe" in lines[1], lines
PYEOF
echo "  PASS: status (FRESH, LEGACY, NO_SOURCE, recursive sorted dir scan, valid TOML)"

echo "=== 3. Dead/pruned std/ routine change -> NOOP_EQUIVALENT ==="
STD_PRUNE="$TMP/std_prune_test"
make_custom_std "$STD_PRUNE"
PROJ_PRUNE="$TMP/proj_prune"
make_app_project "$PROJ_PRUNE"
"$KY_BIN" build --target "$HOST_ABI" --emit exe --prune -DFOO=7 -S "$STD_PRUNE" "$PROJ_PRUNE/app.asm" -o "$TMP/pruned_app.exe"
OLD_INODE="$(stat -c %i "$TMP/pruned_app.exe")"
cp "$TMP/pruned_app.exe" "$TMP/pruned_app.orig"

# Mutate ONLY dead_unused routine and bump patch 1.0.0 -> 1.0.1
sed -i 's/module_version 1, 0, 0/module_version 1, 0, 1/' "$STD_PRUNE/testmod/ops_helper.asm"
sed -i 's/r0 += 99/r0 += 123/' "$STD_PRUNE/testmod/ops_helper.asm"

ST_PRUNE="$("$KY_BIN" status --source-root "$PROJ_PRUNE" -S "$STD_PRUNE" "$TMP/pruned_app.exe")"
printf '%s\n' "$ST_PRUNE" | grep -q '^STALE_PATCH ' || { echo "FAIL: expected STALE_PATCH on pruned std change, got: $ST_PRUNE"; exit 1; }

UPD_PRUNE="$("$KY_BIN" update --source-root "$PROJ_PRUNE" -S "$STD_PRUNE" "$TMP/pruned_app.exe")"
printf '%s\n' "$UPD_PRUNE" | grep -q '^NOOP_EQUIVALENT ' || { echo "FAIL: expected NOOP_EQUIVALENT, got: $UPD_PRUNE"; exit 1; }
NEW_INODE="$(stat -c %i "$TMP/pruned_app.exe")"
[ "$OLD_INODE" = "$NEW_INODE" ] || { echo "FAIL: NOOP_EQUIVALENT replaced file inode!"; exit 1; }
cmp -s "$TMP/pruned_app.exe" "$TMP/pruned_app.orig" || { echo "FAIL: NOOP_EQUIVALENT modified file bytes!"; exit 1; }
echo "  PASS: pruned std/ routine change -> status STALE_PATCH -> update NOOP_EQUIVALENT (file untouched)"

echo "=== 4. Used std/ routine patch (1.0.0->1.0.1) & minor (1.0.1->1.1.0), --dry-run, --out-dir, --verify-contracts, atomic swap ==="
STD_LIVE="$TMP/std_live"
make_custom_std "$STD_LIVE"
PROJ_LIVE="$TMP/proj_live"
make_app_project "$PROJ_LIVE"
mkdir -p "$TMP/live_bins/sub"
"$KY_BIN" build --target "$HOST_ABI" --emit exe --prune -DFOO=7 -S "$STD_LIVE" "$PROJ_LIVE/app.asm" -o "$TMP/live_bins/sub/app.exe"
cp "$TMP/live_bins/sub/app.exe" "$TMP/live_orig.exe"
BID_V0="$("$KY_BIN" inspect --toml "$TMP/live_bins/sub/app.exe" | grep '^build_id = ')"

# Patch bump 1.0.0 -> 1.0.1 in USED routine (r0 += 10 -> r0 += 20)
sed -i 's/module_version 1, 0, 0/module_version 1, 0, 1/' "$STD_LIVE/testmod/ops_helper.asm"
sed -i 's/r0 += 10/r0 += 20/' "$STD_LIVE/testmod/ops_helper.asm"

ST_PATCH="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_PATCH" | grep -q '^STALE_PATCH ' || { echo "FAIL: expected STALE_PATCH, got: $ST_PATCH"; exit 1; }
printf '%s\n' "$ST_PATCH" | grep -q '1.0.0 -> 1.0.1' || { echo "FAIL: expected version delta 1.0.0 -> 1.0.1, got: $ST_PATCH"; exit 1; }

# --dry-run must NOT touch disk
DRY_OUT="$("$KY_BIN" update --dry-run --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$DRY_OUT" | grep -q '^DRY_RUN ' || { echo "FAIL: expected DRY_RUN, got: $DRY_OUT"; exit 1; }
cmp -s "$TMP/live_bins/sub/app.exe" "$TMP/live_orig.exe" || { echo "FAIL: --dry-run modified binary!"; exit 1; }

# --out-dir <staging> + --verify-contracts: stage unsigned binary, leave original 100% untouched!
STAGING="$TMP/staging_out"
UPD_STG="$("$KY_BIN" update --verify-contracts --out-dir "$STAGING" --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins")"
printf '%s\n' "$UPD_STG" | grep -q '^UPDATED ' || { echo "FAIL: expected UPDATED for --out-dir, got: $UPD_STG"; exit 1; }
cmp -s "$TMP/live_bins/sub/app.exe" "$TMP/live_orig.exe" || { echo "FAIL: --out-dir modified original binary!"; exit 1; }
[ -f "$STAGING/sub/app.exe" ] || { echo "FAIL: staged binary missing at $STAGING/sub/app.exe"; exit 1; }
BID_STG="$("$KY_BIN" inspect --toml "$STAGING/sub/app.exe" | grep '^build_id = ')"
[ "$BID_STG" != "$BID_V0" ] || { echo "FAIL: staged binary build_id did not change!"; exit 1; }
"$KY_BIN" inspect --toml "$STAGING/sub/app.exe" | grep -q '^signed = false$' || { echo "FAIL: update emitted signed image!"; exit 1; }

# Local atomic swap (without --out-dir): new inode, new build_id, post-update status == FRESH
OLD_INO="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe" >/dev/null; stat -c %i "$TMP/live_bins/sub/app.exe")"
UPD_LOC="$("$KY_BIN" update --verify-contracts --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$UPD_LOC" | grep -q '^UPDATED ' || { echo "FAIL: expected UPDATED on local swap, got: $UPD_LOC"; exit 1; }
NEW_INO="$(stat -c %i "$TMP/live_bins/sub/app.exe")"
[ "$OLD_INO" != "$NEW_INO" ] || { echo "FAIL: local update mutated file in-place instead of atomic rename!"; exit 1; }
BID_V1="$("$KY_BIN" inspect --toml "$TMP/live_bins/sub/app.exe" | grep '^build_id = ')"
[ "$BID_V1" != "$BID_V0" ] || { echo "FAIL: build_id unchanged after patch update"; exit 1; }
ST_POST1="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_POST1" | grep -q '^FRESH ' || { echo "FAIL: expected FRESH after patch update, got: $ST_POST1"; exit 1; }

# Minor bump 1.0.1 -> 1.1.0 in USED routine (r0 += 20 -> r0 += 30)
sed -i 's/module_version 1, 0, 1/module_version 1, 1, 0/' "$STD_LIVE/testmod/ops_helper.asm"
sed -i 's/r0 += 20/r0 += 30/' "$STD_LIVE/testmod/ops_helper.asm"

ST_MINOR="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_MINOR" | grep -q '^STALE_MINOR ' || { echo "FAIL: expected STALE_MINOR, got: $ST_MINOR"; exit 1; }
printf '%s\n' "$ST_MINOR" | grep -q '1.0.1 -> 1.1.0' || { echo "FAIL: expected 1.0.1 -> 1.1.0, got: $ST_MINOR"; exit 1; }

UPD_MIN="$("$KY_BIN" update --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$UPD_MIN" | grep -q '^UPDATED ' || { echo "FAIL: expected UPDATED on minor bump, got: $UPD_MIN"; exit 1; }
BID_V2="$("$KY_BIN" inspect --toml "$TMP/live_bins/sub/app.exe" | grep '^build_id = ')"
[ "$BID_V2" != "$BID_V1" ] || { echo "FAIL: build_id unchanged after minor update"; exit 1; }
echo "  PASS: STALE_PATCH / STALE_MINOR, --dry-run, --out-dir staging, --verify-contracts, and atomic rename swap"

echo "=== 5. Breaking major bump (1.1.0 -> 2.0.0) -> STALE_MAJOR refused unless --allow-major ==="
sed -i 's/module_version 1, 1, 0/module_version 2, 0, 0/' "$STD_LIVE/testmod/ops_helper.asm"
sed -i 's/r0 += 30/r0 += 40/' "$STD_LIVE/testmod/ops_helper.asm"

ST_MAJ="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_MAJ" | grep -q '^STALE_MAJOR ' || { echo "FAIL: expected STALE_MAJOR, got: $ST_MAJ"; exit 1; }
printf '%s\n' "$ST_MAJ" | grep -q 'std/testmod/ops_helper.asm 1.1.0 -> 2.0.0' || { echo "FAIL: missing module/version delta in STALE_MAJOR: $ST_MAJ"; exit 1; }

cp "$TMP/live_bins/sub/app.exe" "$TMP/live_pre_major.exe"
set +e
MAJ_ERR="$("$KY_BIN" update --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe" 2>&1)"
MAJ_RC=$?
set -e
[ "$MAJ_RC" -ne 0 ] || { echo "FAIL: update allowed breaking major bump without --allow-major!"; exit 1; }
printf '%s\n' "$MAJ_ERR" | grep -q 'std/testmod/ops_helper.asm 1.1.0 -> 2.0.0' || { echo "FAIL: major refusal missing diagnostic: $MAJ_ERR"; exit 1; }
cmp -s "$TMP/live_bins/sub/app.exe" "$TMP/live_pre_major.exe" || { echo "FAIL: refused major update modified file!"; exit 1; }

UPD_MAJ="$("$KY_BIN" update --allow-major --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$UPD_MAJ" | grep -q '^UPDATED ' || { echo "FAIL: --allow-major update failed: $UPD_MAJ"; exit 1; }
ST_POST_MAJ="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_POST_MAJ" | grep -q '^FRESH ' || { echo "FAIL: expected FRESH after --allow-major, got: $ST_POST_MAJ"; exit 1; }
echo "  PASS: STALE_MAJOR detected, refused by default with exact delta, allowed with --allow-major"

echo "=== 6. Stale incbin asset, Hydro .hydro input rebuild, and simulated compiler binary change ==="
# 6a. Mutate incbin asset (std/ unchanged!)
printf 'ASSET-DATA-V2-MUTATED!!' > "$PROJ_LIVE/assets/blob.bin"
ST_IB="$("$KY_BIN" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_IB" | grep -q '^STALE_PATCH ' || { echo "FAIL: incbin mutation not detected: $ST_IB"; exit 1; }
printf '%s\n' "$ST_IB" | grep -q 'assets/blob.bin' || { echo "FAIL: incbin path missing in status: $ST_IB"; exit 1; }
BID_PRE_IB="$("$KY_BIN" inspect --toml "$TMP/live_bins/sub/app.exe" | grep '^build_id = ')"
UPD_IB="$("$KY_BIN" update --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$UPD_IB" | grep -q '^UPDATED ' || { echo "FAIL: incbin update failed: $UPD_IB"; exit 1; }
BID_POST_IB="$("$KY_BIN" inspect --toml "$TMP/live_bins/sub/app.exe" | grep '^build_id = ')"
[ "$BID_POST_IB" != "$BID_PRE_IB" ] || { echo "FAIL: incbin update did not change build_id!"; exit 1; }

# 6b. Real Hydro .hydro input + sapphire update invoking hydro + sapphire
PROJ_HY="$TMP/proj_hydro"
mkdir -p "$PROJ_HY"
cat > "$PROJ_HY/calc.hydro" <<'EOF'
function calc_val(): i64
	return 41
end
EOF
cat > "$PROJ_HY/main.asm" <<'EOF'
export _start

region text, exec, align=16
_start:
	do
		tail_invoke calc_gen.calc_val
	end
include "calc_gen.asm"
end
EOF
"$HYDRO_BIN" compile "$PROJ_HY/calc.hydro" -o "$PROJ_HY/calc_gen.asm" -S "$ROOT/std"
"$KY_BIN" build --target "$HOST_ABI" --emit exe -S "$ROOT/std" "$PROJ_HY/main.asm" -o "$TMP/hydro_app.exe"

# Verify inspect reports DEP0_F_HAS_HYDRO & hydro fingerprint
"$KY_BIN" inspect --toml "$TMP/hydro_app.exe" | grep -q '^has_hydro = true$' || { echo "FAIL: hydro_app missing has_hydro=true"; exit 1; }
"$KY_BIN" inspect --toml "$TMP/hydro_app.exe" | grep -q '^kind = "hydro"$' || { echo "FAIL: hydro_app missing hydro input"; exit 1; }

ST_HY_FRESH="$("$KY_BIN" status --source-root "$PROJ_HY" -S "$ROOT/std" "$TMP/hydro_app.exe")"
printf '%s\n' "$ST_HY_FRESH" | grep -q '^FRESH ' || { echo "FAIL: expected FRESH for hydro_app, got: $ST_HY_FRESH"; exit 1; }

# Mutate calc.hydro (std/ unchanged!)
cat > "$PROJ_HY/calc.hydro" <<'EOF'
function calc_val(): i64
	return 77
end
EOF
ST_HY_STALE="$("$KY_BIN" status --source-root "$PROJ_HY" -S "$ROOT/std" "$TMP/hydro_app.exe")"
printf '%s\n' "$ST_HY_STALE" | grep -q '^STALE_PATCH ' || { echo "FAIL: hydro mutation not detected: $ST_HY_STALE"; exit 1; }
printf '%s\n' "$ST_HY_STALE" | grep -q 'calc.hydro' || { echo "FAIL: calc.hydro missing in status: $ST_HY_STALE"; exit 1; }

BID_HY_OLD="$("$KY_BIN" inspect --toml "$TMP/hydro_app.exe" | grep '^build_id = ')"
UPD_HY="$("$KY_BIN" update --source-root "$PROJ_HY" -S "$ROOT/std" "$TMP/hydro_app.exe")"
printf '%s\n' "$UPD_HY" | grep -q '^UPDATED ' || { echo "FAIL: hydro update failed: $UPD_HY"; exit 1; }
BID_HY_NEW="$("$KY_BIN" inspect --toml "$TMP/hydro_app.exe" | grep '^build_id = ')"
[ "$BID_HY_NEW" != "$BID_HY_OLD" ] || { echo "FAIL: hydro update did not change build_id!"; exit 1; }

# 6c. Simulated compiler binary change (append 1 trailing byte to ELF binary copy so BLAKE3 changes)
cp "$KY_BIN" "$TMP/bin/sapphire_v2"
printf '\x00' >> "$TMP/bin/sapphire_v2"
chmod +x "$TMP/bin/sapphire_v2"
ST_TC="$("$TMP/bin/sapphire_v2" status --source-root "$PROJ_LIVE" -S "$STD_LIVE" "$TMP/live_bins/sub/app.exe")"
printf '%s\n' "$ST_TC" | grep -q '^STALE_TOOLCHAIN ' || { echo "FAIL: compiler binary change not detected as STALE_TOOLCHAIN: $ST_TC"; exit 1; }
echo "  PASS: incbin mutation, real Hydro .hydro rebuild, and compiler binary BLAKE3 STALE_TOOLCHAIN"

echo "=== 7. Self-reassembling --embed-source test (deleted original source!) ==="
STD_EMB="$TMP/std_emb"
make_custom_std "$STD_EMB"
PROJ_EMB="$TMP/proj_emb"
make_app_project "$PROJ_EMB"
mkdir -p "$TMP/isolated_dir"
"$KY_BIN" build --target "$HOST_ABI" --emit exe --prune --embed-source -DFOO=7 -S "$STD_EMB" "$PROJ_EMB/app.asm" -o "$TMP/isolated_dir/self_contained.exe"
# Completely delete original source tree!
rm -rf "$PROJ_EMB"

BID_EMB_OLD="$("$KY_BIN" inspect --toml "$TMP/isolated_dir/self_contained.exe" | grep '^build_id = ')"
# Update std/ used routine
sed -i 's/module_version 1, 0, 0/module_version 1, 0, 1/' "$STD_EMB/testmod/ops_helper.asm"
sed -i 's/r0 += 10/r0 += 55/' "$STD_EMB/testmod/ops_helper.asm"

ST_EMB="$(cd "$TMP/isolated_dir" && "$KY_BIN" status -S "$STD_EMB" "$TMP/isolated_dir/self_contained.exe")"
printf '%s\n' "$ST_EMB" | grep -q '^STALE_PATCH ' || { echo "FAIL: expected STALE_PATCH (not NO_SOURCE) with RBY1 capsule, got: $ST_EMB"; exit 1; }

UPD_EMB="$(cd "$TMP/isolated_dir" && "$KY_BIN" update -S "$STD_EMB" "$TMP/isolated_dir/self_contained.exe")"
printf '%s\n' "$UPD_EMB" | grep -q '^UPDATED ' || { echo "FAIL: --embed-source capsule update failed: $UPD_EMB"; exit 1; }

BID_EMB_NEW="$("$KY_BIN" inspect --toml "$TMP/isolated_dir/self_contained.exe" | grep '^build_id = ')"
[ "$BID_EMB_NEW" != "$BID_EMB_OLD" ] || { echo "FAIL: capsule-reassembled binary build_id did not change!"; exit 1; }
"$KY_BIN" inspect --toml "$TMP/isolated_dir/self_contained.exe" | grep -q '^has_src_capsule = true$' || { echo "FAIL: updated binary lost RBY1 capsule!"; exit 1; }

ST_EMB_POST="$(cd "$TMP/isolated_dir" && "$KY_BIN" status -S "$STD_EMB" "$TMP/isolated_dir/self_contained.exe")"
printf '%s\n' "$ST_EMB_POST" | grep -q '^FRESH ' || { echo "FAIL: expected FRESH after capsule rebuild, got: $ST_EMB_POST"; exit 1; }
echo "  PASS: self-reassembling --embed-source capsule recovery with deleted source tree"

echo "=== 8. Privilege separation: sapphire update MUST reject --key and --trust at CLI parse time ==="
set +e
"$KY_BIN" update --key "$TMP/vendor.key" "$TMP/app1.exe" >/dev/null 2>&1
RC_KEY=$?
"$KY_BIN" update --trust vendor "$TMP/app1.exe" >/dev/null 2>&1
RC_TRUST=$?
set -e
[ "$RC_KEY" -eq 2 ] || { echo "FAIL: sapphire update --key returned $RC_KEY (expected 2)!"; exit 1; }
[ "$RC_TRUST" -eq 2 ] || { echo "FAIL: sapphire update --trust returned $RC_TRUST (expected 2)!"; exit 1; }
echo "  PASS: privilege separation enforced (--key and --trust rejected with exit code 2)"

echo "=== ALL ISSUE #93 EXE OPS (inspect / status / update) TESTS PASSED ==="
