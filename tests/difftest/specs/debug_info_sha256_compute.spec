# Differential test spec for src/debug_info.asm:sha256_compute
routine sha256_compute
source src/debug_info.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
preamble import "tests/difftest/fixtures/wp8_frames_consts.asm" as frames
preamble import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
preamble import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
preamble import "std/gpu/shader_ir.hydro" as shir
preamble include once "tests/difftest/fixtures/wp8_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp8_core_stub.asm" as core
ref_aapcs64 tests/difftest/ref/debug_info_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp8_frames_ref.asm" as frames
ref_const import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
ref_const import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
ref_const import "std/gpu/shader_ir.hydro" as shir
ref_const include once "tests/difftest/fixtures/wp8_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp8_core_stub.asm" as core

arg data buf
arg len u64
arg out outbuf
compare mem out[0:32]

case empty   data=""                                                                 len=0   out=zero(32) expect mem:out[0:32]=hex(e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855)
case abc     data="abc"                                                              len=3   out=zero(32) expect mem:out[0:32]=hex(ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad)
case nist_56 data="abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"         len=56  out=zero(32) expect mem:out[0:32]=hex(248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1)
case len_55  data="0123456789012345678901234567890123456789012345678901234"          len=55  out=zero(32)
case len_64  data="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef" len=64  out=zero(32)
case len_112 data="abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu" len=112 out=zero(32) expect mem:out[0:32]=hex(cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1)
