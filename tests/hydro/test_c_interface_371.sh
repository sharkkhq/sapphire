#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
sap=${SAPPHIRE:-./sapphire}
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
trap 'echo "FAIL: $LINENO: $BASH_COMMAND" >&2' ERR

cat >"$d/types.hydro" <<'EOF'
export enum Kind: u32
	Add = 3
	Multiply = 7
end
export struct Event
	kind: Kind
	value: i64
end
type PrivateHandler = function(*Event): i64
export type Handler = function(*const Event): i64
export type Dispatch = function(*const Event, Handler): i64
EOF
cat >"$d/api.hydro" <<'EOF'
import "types.hydro" as types
export from "types.hydro" { Kind, Event, Handler, Dispatch }
export extern "c" function dispatch(event: *const types.Event, callback: types.Handler): i64
EOF
cat >"$d/private.hydro" <<'EOF'
region detail, exec
	export function offset(): i64
		return 11
	end
end
EOF
cat >"$d/core.hydro" <<'EOF'
import "types.hydro" as types
import "private.hydro" as detail
region text, exec
	export "c" function dispatch(event: *const types.Event, callback: types.Handler): i64
		return callback(event) + detail.offset()
	end
end
EOF
# A compile-only witness checks both sides against one function type. Neither
# consumer imports this module or any implementation source.
cat >"$d/witness.hydro" <<'EOF'
import "core.hydro" as core
import "api.hydro" as api
region text
	function signatures()
		local definition: api.Dispatch = core.dispatch
		local declaration: api.Dispatch = api.dispatch
	end
end
EOF
cat >"$d/left.hydro" <<'EOF'
import "api.hydro" as api
region text
	export "c" function left(event: *const api.Event, callback: api.Handler): i64
		return api.dispatch(event, callback)
	end
end
EOF
cat >"$d/right.hydro" <<'EOF'
import "api.hydro" as api
region text
	export "c" function right(event: *const api.Event): i64
		local send: api.Dispatch = api.dispatch
		return send(event, handle)
	end
	export "c" function handle(event: *const api.Event): i64
		if event.kind == api.Kind.Multiply then return event.value * 7 end
		return 0
	end
end
EOF
cat >"$d/main.c" <<'EOF'
#include <stddef.h>
#include <stdint.h>
typedef struct { uint32_t kind; int64_t value; } Event;
_Static_assert(sizeof(Event) == 16 && _Alignof(Event) == 8 && offsetof(Event, value) == 8, "Event layout");
typedef int64_t Handler(const Event *);
extern int64_t left(const Event *, Handler *), right(const Event *);
static int64_t add(const Event *event) { return event->value + event->kind; }
int main(void) {
	const Event event = {7, -6};
	return left(&event, add) != 12 || right(&event) != -31;
}
EOF
hydro=${HYDRO:-./hydro}
"$hydro" check "$d/witness.hydro"
printf 'export from "types.hydro" { PrivateHandler }\n' >"$d/leak.hydro"
if "$hydro" check "$d/leak.hydro" >"$d/error" 2>&1; then exit 1; fi
grep -q 'private symbol' "$d/error"
cp "$d/core.hydro" "$d/valid.hydro"
sed -i 's/\*const types.Event/\*types.Event/' "$d/core.hydro"
if "$hydro" check "$d/witness.hydro" >"$d/error" 2>&1; then exit 1; fi
grep -q 'type mismatch' "$d/error"
mv "$d/valid.hydro" "$d/core.hydro"
for abi in sysv_x64 aapcs64; do
	build=("$sap" build --target "$abi" --emit obj --prune)
	"${build[@]}" "$d/core.hydro" -o "$d/core.o"
	for name in left right; do
		"${build[@]}" --deps "$d/$name.d" "$d/$name.hydro" -o "$d/$name.o"
		grep -q 'api.hydro' "$d/$name.d"
		grep -q 'types.hydro' "$d/$name.d"
		if grep -Eq '(core|private)\.hydro' "$d/$name.d"; then exit 1; fi
		[[ $(llvm-nm -u -j "$d/$name.o") == dispatch ]]
	done
	if [[ $abi == sysv_x64 ]]; then
		compiler=cc; runner=()
	else
		compiler=aarch64-linux-gnu-gcc; runner=(qemu-aarch64 -L /usr/aarch64-linux-gnu)
	fi
	"$compiler" "$d/main.c" "$d/left.o" "$d/right.o" "$d/core.o" -o "$d/run"
	[[ $(llvm-nm --defined-only -j "$d/run" | grep -cx dispatch) == 1 ]]
	"${runner[@]}" "$d/run"
done
sed -i 's/return 11/return 12/' "$d/private.hydro"
"${build[@]}" "$d/core.hydro" -o "$d/changed.o"
if cmp -s "$d/core.o" "$d/changed.o"; then exit 1; fi
for name in left right; do
	"${build[@]}" --no-cache "$d/$name.hydro" -o "$d/rebuilt.o"
	cmp "$d/$name.o" "$d/rebuilt.o"
done
sed -i 's/\*const types.Event/\*types.Event/' "$d/api.hydro"
for name in left right; do
	if "${build[@]}" "$d/$name.hydro" -o "$d/$name.o" >"$d/error" 2>&1; then exit 1; fi
	grep -q 'type mismatch' "$d/error"
done
echo 'PASS: declaration-only C interface, ABI witness, independent consumers and invalidation'
