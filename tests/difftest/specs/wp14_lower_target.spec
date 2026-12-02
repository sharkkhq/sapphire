# Differential test spec for src/shader.asm:lower_target (all 5 GPU targets + provenance + error)
routine w_lower_target
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg target cstr
arg with_prov u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:256]

case tgt_shader_ir src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" target="shader_ir" with_prov=1 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
case tgt_adreno src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" target="adreno_a7xx" with_prov=1 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=2
case tgt_rdna2 src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" target="amd_rdna2" with_prov=1 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=3
case tgt_rdna3 src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" target="amd_rdna3" with_prov=1 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=4
case tgt_spirv10 src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" target="spirv10" with_prov=1 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=5
case tgt_unknown src="shader compute s0, local=(1, 1, 1)\nend_shader\nend\n" target="bogus_gpu" with_prov=0 out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
