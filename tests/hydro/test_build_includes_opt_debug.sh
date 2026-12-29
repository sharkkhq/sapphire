#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir vendor 'shared libs' alternate
cat >app.hydro <<'HYDRO'
import "vendor.asm" as lib
region text
	export noinline function reachable(): i64
		return lib.value()
	end
	export function app_main(argc: u64, argv: **const u8, envp: **const u8): i64
		return reachable()
	end
end
HYDRO
cat >vendor/vendor.asm <<'ASM'
import "helper.asm" as helper
// hydro: function value(): i64
contract value
	inputs none
	outputs abi.ret0
	clobbers abi.t0, flags
	stack_net 0
end
region text
value:
	do
		let result @ abi.ret0, delta @ abi.t0
		result = helper.answer
		delta = 1
		result += delta
		ret
	end
end
ASM
echo 'answer = 40' >'shared libs/helper.asm'
echo 'answer = 72' >alternate/helper.asm

fail() { echo "FAIL: $*" >&2; exit 1; }
reject() {
	local message=$1
	shift
	if "${build[@]}" "${roots[@]}" "$@" >error 2>&1; then fail "accepted $*"; fi
	grep -Fq -- "$message" error || { cat error >&2; fail "expected $message"; }
}
check() {
	local expected=$1 cache=$2 status=0 sidecar='' report=''
	shift 2
	"${build[@]}" "${roots[@]}" "$@" 2>log || { cat log >&2; fail "$target $*"; }
	grep -Fq "compiled $cache," log || { cat log >&2; fail 'unexpected graph reuse'; }
	local options=()
	while (($#)); do
		case $1 in
			--opt) options+=(--opt "$2"); shift ;;
			-g) sidecar=$2; options+=(-g reference.defogger); shift ;;
			--link-report) report=$2; options+=(--link-report reference.txt); shift ;;
			--prune) options+=(--prune) ;;
			*) fail "unhandled reference option: $1" ;;
		esac
		shift
	done
	"$root/sapphire" build "$target/host.asm" -t "$target" --no-cache "${roots[@]}" "${options[@]}" -o reference
	cmp app reference
	if [[ -n $sidecar ]]; then cmp "$sidecar" reference.defogger; fi
	if [[ -n $report ]]; then cmp "$report" reference.txt; fi
	"${runner[@]}" ./app || status=$?
	[[ $status == "$expected" ]] || fail "$target returned $status, expected $expected"
}
symbols() {
	local name
	for name in app_main reachable; do
		"$root/defogger" disas app "$name" 1 -g "$1" >disassembly || fail "cannot resolve $name in $1"
		grep -Fq '"instructions":[{' disassembly || { cat disassembly; fail "$name not resolved"; }
	done
}

"$root/hydro" build app.hydro -I vendor -I 'shared libs' --entry app_main -o app
for target in sysv_x64 aapcs64; do
	runner=()
	case $(uname -m):$target in
		x86_64:aapcs64) runner=(qemu-aarch64) ;;
		aarch64:sysv_x64) runner=(qemu-x86_64) ;;
	esac
	build=("$root/hydro" build app.hydro --entry app_main -t "$target" --out-dir "$target" -o app)
	roots=(-I vendor --include 'shared libs' -I alternate)
	check 41 1
	check 41 0
	roots=(-I 'shared libs' -I vendor -I alternate)
	check 41 1
	roots=(-I vendor -I alternate --include 'shared libs')
	check 73 1
	roots=()
	for i in {1..33}; do mkdir -p "empty$i"; roots+=(-I "empty$i"); done
	roots+=(-I vendor -I 'shared libs')
	check 41 1
	roots=(-I vendor -I 'shared libs')
	check 41 1 --opt none
	cp app unoptimized
	check 41 1 --opt safe
	cmp -s app unoptimized && fail "$target fixture did not exercise optimization"
	check 41 1 --opt max
	check 41 1 -g app.defogger
	symbols app.defogger
	flags=(--opt max --prune --link-report links)
	check 41 1 "${flags[@]}" -g app.defogger
	grep -Fq 'root app.app_main' links
	symbols app.defogger
	check 41 0 "${flags[@]}" -g app.defogger
	check 41 1 "${flags[@]}" -g 'new symbols.defogger'
	symbols 'new symbols.defogger'
	cp app good
	cp app.defogger good.defogger
	reject 'could not assemble' "${flags[@]}" -g app.defogger -S vendor
	cmp good app
	cmp good.defogger app.defogger
	echo "$target OK"
done
reject 'missing root' --include 'missing root'
reject '-I' -I
reject '--opt' --opt fast
reject '--opt' --opt
reject '-g' -g
reject '-g' -g --prune
ln app hardlink
for path in app ./app hardlink vendor app.hydro "$target/host.asm" "$target/main.asm"; do
	reject collision -g "$path"
done
reject collision --link-report links -g links
reject collision --plan plan -g ./plan
cmp good app
cmp good.defogger app.defogger
