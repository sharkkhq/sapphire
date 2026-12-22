#!/usr/bin/env bash
# Native call stacks on both x86 ABIs, without a multilib libc dependency.
source "$(cd "$(dirname "$0")" && pwd)/common.sh"
cd "$(dirname "$0")/../.."
debugger=${DEFOGGER:-./defogger-linux-live}
work=$(mktemp -d /tmp/opencode/defogger300.XXXXXX)
trap 'rm -rf "$work"' EXIT
addr() { nm "$app" | awk -v symbol="$1" '$3 == symbol { print "0x" $1 }'; }

cat > "$work/calls.c" <<'EOF'
__attribute__((noinline)) int leaf(int a) {
    volatile int local = a;
    void *volatile code_pointer = leaf;
    __asm__ volatile ("stopped: nop" ::: "memory");
    return local;
}
__attribute__((noinline)) int middle(void) {
    int result = leaf(0x12345678);
    __asm__ volatile ("returned: nop" ::: "memory");
    return result;
}
#ifdef DEEP
__attribute__((noinline)) int recurse(int n) {
    return n ? recurse(n - 1) + 1 : middle();
}
#endif
void _start(void) {
#ifdef DEEP
    recurse(600);
#else
    middle();
#endif
    __asm__ volatile ("outer: nop" ::: "memory");
#ifdef __i386__
    __asm__ volatile ("int $0x80" :: "a"(1), "b"(0));
#else
    __asm__ volatile ("syscall" :: "a"(60), "D"(0));
#endif
}
EOF

for bits in 32 64; do
    for mode in no-omit omit; do
        app="$work/demo$bits-$mode"
        gcc -m"$bits" -O1 -f"$mode"-frame-pointer -fno-optimize-sibling-calls \
            -fno-pie -no-pie -nostdlib -fno-stack-protector "$work/calls.c" -o "$app"
        stop=$(addr stopped)
        ret=0x$(objdump -d "$app" | awk '/ret$/ && !found {sub(":", "", $1); print $1; found=1}')
        after_call() {
            objdump -d "$app" | awk -v target="<$1>" '
                pending && $1 ~ /:$/ {sub(":", "", $1); print $1; pending=0}
                /call/ && $NF == target {pending=1}'
        }
        caller=$(after_call leaf)
        outer=$(after_call middle)
        [[ -n $caller && -n $outer ]]
        if [[ $mode == no-omit ]]; then
            printf '## Symbols\n%s  leaf\n%s  middle\n%s  _start\n' \
                "$(addr leaf)" "$(addr middle)" "$(addr _start)" > "$work/demo.map"
            out=$("$debugger" --map "$work/demo.map" -e "run $app" -e 'bp mode sw' \
                -e "break $stop" -e c -e bt -e finish -e c 2>&1)
            kdb_assert_grep "$out" "^#1 0x0*$caller middle+" "map symbol ($bits)"
            kdb_assert_grep "$out" "stepped to 0x0*$caller" "finish via saved BP ($bits)"
        fi
        strip "$app"
        out=$("$debugger" -e "run $app" -e 'bp mode sw' -e "break $stop" -e c \
            -e bt -e "break $ret" -e c -e finish -e backtrace -e c 2>&1)
        # The .text mapping begins one page into this freestanding ELF.
        origin=$(readelf -lW "$app" | awk '$1 == "LOAD" && !seen {print $3; seen=1}')
        offset=$(printf '%x' "$((stop - origin))")
        kdb_assert_grep "$out" "^#0 .*$(basename "$app")+0x0*$offset$" "stripped module offset"
        marker=' '
        if [[ $mode == omit ]]; then marker=' \[guess\] '; fi
        kdb_assert_grep "$out" "^#1 0x0*$caller$marker$(basename "$app")+" "leaf caller ($bits $mode)"
        kdb_assert_grep "$out" "^#2 0x0*$outer$marker$(basename "$app")+" "outer caller ($bits $mode)"
        kdb_assert_grep "$out" "stepped to 0x0*$caller" "finish at ret ($bits $mode)"
        kdb_assert_grep "$out" "^#0 0x0*$caller " "backtrace after finish"
        kdb_assert_grep "$out" 'exited with code 0' 'clean exit'
        echo "PASS: $bits-bit $mode-frame-pointer"
    done
done

app="$work/deep"
gcc -m64 -O1 -fomit-frame-pointer -fno-optimize-sibling-calls -DDEEP \
    -fno-pie -no-pie -nostdlib -fno-stack-protector "$work/calls.c" -o "$app"
out=$("$debugger" -e "run $app" -e "break $(addr stopped)" -e c -e bt -e c 2>&1)
grep -q '^#603 .*\[guess\] deep+' <<< "$out"
echo 'PASS: 603 callers across stack read boundaries'

"${SAPPHIRE:-./sapphire}" build --target sysv_x64 --debug tests/defogger/fixtures/cpu/frameless_demo.asm -o "$work/frames"
chmod +x "$work/frames"
out=$("$debugger" -g "$work/frames.defogger" -e "run $work/frames" -e 'break frameless_mid' -e c -e bt -e c 2>&1)
kdb_assert_grep "$out" '^#1 0x[0-9a-f]* frameless_demo\.after_frameless+' 'Sapphire frame metadata'
echo 'PASS: Sapphire frame metadata and sidecar symbols'

# Both nested tracers use the command workspace, separate from the interactive
# session's thread table. Exercise each in the same process, including reuse.
"${SAPPHIRE:-./sapphire}" build -t sysv_x64 --debug tests/defogger/fixtures/cpu/contract_demo.asm -o "$work/contracts"
chmod +x "$work/contracts"
check="contract check $work/contracts.defogger $work/contracts"
out=$("$debugger" -e "$check" -e "diff record-x64 $work/trace.ktr $work/frames" -e "$check" -e quit 2>&1)
kdb_assert_grep "$out" '^RECORD_OK steps=[1-9]' 'live x64 diff trace'
test -s "$work/trace.ktr"
test "$(grep -c '^contract summary: .*violations=1 ' <<< "$out")" -eq 2
echo 'PASS: nested contract and diff tracers have space for their sparse thread tables'

# The artificial BP record points at data. Never actually execute the RET:
# inspect the stopped PC after finish and terminate this fixture in place.
cat > "$work/invalid.S" <<'EOF'
.text
.globl _start
_start:
    push $data_word
#ifdef __i386__
    push %ebp
    mov %esp, %ebp
record: nop
    pop %ebp
#else
    push %rbp
    mov %rsp, %rbp
record: nop
    pop %rbp
#endif
bad_ret: ret
#ifdef EXEC_DATA
.section .fixture,"awx",@progbits
    .fill 16,1,0x90
#else
.data
    # A call-shaped suffix in non-executable memory is insufficient too.
    call _start
#endif
data_word: .long 0x12345678
EOF

for bits in 32 64; do
    for mapping in EXEC_DATA NONEXEC_DATA; do
        app="$work/invalid$bits-$mapping"
        # Avoid i386 READ_IMPLIES_EXEC, which would also make .data executable.
        gcc -m"$bits" -D"$mapping" -nostdlib -no-pie -Wl,-z,noexecstack,--no-warn-rwx-segments "$work/invalid.S" -o "$app"
        pc=$(addr bad_ret)
        out=$("$debugger" -e "run $app" -e 'bp mode sw' -e "break $(addr record)" -e c -e bt \
            -e "break $pc" -e c -e finish -e bt -e kill 2>&1)
        kdb_assert_grep "$out" 'expected executable code following a call' "reject data ($bits $mapping)"
        kdb_assert_grep "$out" "^#0 $(printf '0x%016x' "$pc") " 'finish left PC at RET'
        if [[ $mapping == EXEC_DATA ]]; then
            kdb_assert_grep "$out" "^#1 $(printf '0x%016x' "$(addr data_word)") \[guess\]" 'uncorroborated BP record'
        else
            ! grep -q '^#1 ' <<< "$out" || exit 1
        fi
        echo "PASS: $bits-bit $mapping rejected"
    done
done

# A valid CALL/RET pair must still stay stopped if the trap cannot be armed.
cat > "$work/valid.S" <<'EOF'
.text
.globl _start
_start: mov $leaf, %eax
    call *%eax
resume:
    mov $1, %eax
    xor %ebx, %ebx
    int $0x80
leaf: ret
padding: .fill 64,1,0x90
EOF
app="$work/valid32"
gcc -m32 -nostdlib -no-pie "$work/valid.S" -o "$app"
leaf=$(addr leaf)
padding=$(addr padding)
out=$("$debugger" -e "run $app" -e 'bp mode sw' -e "break $leaf" -e c -e finish -e c 2>&1)
kdb_assert_grep "$out" "stepped to $(printf '0x%016x' "$(addr resume)")" 'indirect CALL'
kdb_assert_grep "$out" 'exited with code 0' 'indirect CALL completed'
echo 'PASS: indirect CALL verified'
for reason in disabled full; do
    if [[ $reason == disabled ]]; then
        args=(-e "break $(addr resume)" -e 'disable 2')
    else
        args=()
        for ((i=0; i<63; ++i)); do args+=(-e "break $(printf '0x%x' "$((padding+i))")"); done
    fi
    out=$("$debugger" -e "run $app" -e 'bp mode sw' -e "break $leaf" -e c \
        "${args[@]}" -e finish -e bt -e kill 2>&1)
    kdb_assert_grep "$out" 'failed to set software breakpoint' "trap unavailable: $reason"
    kdb_assert_grep "$out" "^#0 $(printf '0x%016x' "$leaf") " "no resume: $reason"
    echo "PASS: failed temporary breakpoint ($reason) left target stopped"
done
