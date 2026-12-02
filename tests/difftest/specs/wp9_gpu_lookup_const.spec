# Differential test spec for src/core_abi.asm:gpu_lookup_const
routine gpu_lookup_const
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
aux st struct
pin_state st
compare ret0
compare ret1

# st[208] = ST_GPU (1=a7xx, 2=rdna2, 3=rdna3, 4=spirv10, 5=shader_ir)
case none_gpu    name="WAVE_SIZE"       st=zero(512)                    expect ret0=0     expect ret1=0
case shal_a7xx   name="SHADER_ALIGN"    st=zero(208),u64(1),zero(296)   expect ret0=128   expect ret1=1
case shal_rdna2  name="SHADER_ALIGN"    st=zero(208),u64(2),zero(296)   expect ret0=256   expect ret1=1
case tpal_a7xx   name="TEX_PITCH_ALIGN" st=zero(208),u64(1),zero(296)   expect ret0=64    expect ret1=1
case dal_rdna3   name="DEPTH_ALIGN"     st=zero(208),u64(3),zero(296)   expect ret0=65536 expect ret1=1
case bal_spv     name="MIN_BUF_ALIGN"   st=zero(208),u64(4),zero(296)   expect ret0=16    expect ret1=1
case wave_a7xx   name="wave_size"       st=zero(208),u64(1),zero(296)   expect ret0=64    expect ret1=1
case wave_rdna   name="WAVE_SIZE"       st=zero(208),u64(3),zero(296)   expect ret0=32    expect ret1=1
case wg_any      name="MAX_WG_SIZE"     st=zero(208),u64(5),zero(296)   expect ret0=1024  expect ret1=1
case tslot_a7xx  name="TEX_SLOT_BYTES"  st=zero(208),u64(1),zero(296)   expect ret0=80    expect ret1=1
case tslot_spv   name="TEX_SLOT_BYTES"  st=zero(208),u64(4),zero(296)   expect ret0=0     expect ret1=1
case isamd_y     name="IS_AMD"          st=zero(208),u64(3),zero(296)   expect ret0=1     expect ret1=1
case isamd_n     name="IS_AMD"          st=zero(208),u64(1),zero(296)   expect ret0=0     expect ret1=1
case isadr_y     name="IS_ADRENO"       st=zero(208),u64(1),zero(296)   expect ret0=1     expect ret1=1
case isadr_n     name="IS_ADRENO"       st=zero(208),u64(4),zero(296)   expect ret0=0     expect ret1=1
case isspv_y     name="IS_SPIRV"        st=zero(208),u64(4),zero(296)   expect ret0=1     expect ret1=1
case tid         name="TARGET_ID"       st=zero(208),u64(5),zero(296)   expect ret0=5     expect ret1=1
case unknown     name="NO_SUCH"         st=zero(208),u64(1),zero(296)   expect ret0=0     expect ret1=0
