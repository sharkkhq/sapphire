# Sample 1: Live inspection (architecture.md §7.2)
b copy_loop if { reg.rcx 0x100 >u reg.rdi 15 & 0 != and }
watch write { sym("result") } size 8
p { reg.rax 0xff & }
assert { reg.rsp 15 & 8 = } "SysV function-entry stack alignment"
