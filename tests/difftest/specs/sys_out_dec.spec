# Differential test spec for src/sys.asm:out_dec
routine out_dec
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg val u64
aux st struct
aux out outbuf
pin_state st

# Compare ST_OUT_LEN (bytes 32..40) and output buffer
compare mem st[32:40]
compare mem out

case zero     val=0                    st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0100000000000000)
case pos_42   val=42                   st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0200000000000000)
case neg_1    val=-1                   st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(0200000000000000)
case i64_max  val=0x7fffffffffffffff   st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(1300000000000000)
case i64_min  val=0x8000000000000000   st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(32),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(32) expect mem:st[32:40]=hex(1400000000000000)
