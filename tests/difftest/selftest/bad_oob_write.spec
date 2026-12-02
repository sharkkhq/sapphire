routine bad_oob_write
source tests/difftest/selftest/bad_oob_write.asm

arg buf outbuf
arg idx u64
arg val u64
compare mem buf

case in_bounds      buf=fill(4,0x00) idx=3 val=0x55 expect mem:buf=hex(00000055)
case oob_past_guard buf=fill(4,0x00) idx=4 val=0x99
