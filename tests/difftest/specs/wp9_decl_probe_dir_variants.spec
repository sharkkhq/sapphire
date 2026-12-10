# Differential test spec for src/core_decl.asm:probe_dir_variants
routine probe_dir_variants
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg dir cstr
arg cands struct
aux p_hit cstr
aux p_miss cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0_cstr
compare ret1

# sys.read_file checks ST_ARENA_END - ST_ARENA_CUR >= 16 MiB (writes only file len + 1 bytes into arena)
case hit_plain dir="/etc" cands=u64(0),u64(0),u64(0),u64(@ptr:p_hit)  p_hit="hostname" p_miss="no_such_sapphire_file" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+16781312),zero(496) expect ret0_cstr="/etc/hostname" expect ret1=0
case hit_var   dir="/etc" cands=u64(0),u64(@ptr:p_hit),u64(0),u64(0)  p_hit="hostname" p_miss="no_such_sapphire_file" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+16781312),zero(496) expect ret0_cstr="/etc/hostname" expect ret1=1
case miss_all  dir="/etc" cands=u64(0),u64(0),u64(0),u64(@ptr:p_miss) p_hit="hostname" p_miss="no_such_sapphire_file" arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+16781312),zero(496) expect ret1=0
