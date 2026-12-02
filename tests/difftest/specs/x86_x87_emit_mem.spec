# Differential test spec for src/x86_x87.asm:emit_mem_x87 (via EmitMemX87Args* parameter record)
routine emit_mem_x87
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg args struct
aux insn struct
aux op struct
aux es outbuf
aux mem struct
aux best outbuf
compare ret0
compare ret1
compare mem es[0:64]
compare mem best[0:64]

case nowait_ok   args=u64(@ptr:insn),u64(@ptr:op),u64(64),u64(@ptr:es),u64(@ptr:mem),u64(@ptr:best),u64(0xd9),u64(5)   insn=zero(16) op=zero(16) es=zero(64) mem=u64(1),zero(8) best=zero(64) expect ret0=1
case wait_ok     args=u64(@ptr:insn),u64(@ptr:op),u64(64),u64(@ptr:es),u64(@ptr:mem),u64(@ptr:best),u64(0x1d9),u64(7)  insn=zero(16) op=zero(16) es=zero(64) mem=u64(1),zero(8) best=zero(64) expect ret0=1
case unhandled   args=u64(@ptr:insn),u64(@ptr:op),u64(32),u64(@ptr:es),u64(@ptr:mem),u64(@ptr:best),u64(0xdd),u64(2)   insn=zero(16) op=zero(16) es=zero(64) mem=u64(0),zero(8) best=zero(64) expect ret0=0
case error_ret   args=u64(@ptr:insn),u64(@ptr:op),u64(16),u64(@ptr:es),u64(@ptr:mem),u64(@ptr:best),u64(0x1dd),u64(6)  insn=zero(16) op=zero(16) es=zero(64) mem=u64(2),zero(8) best=zero(64) expect ret0=1
