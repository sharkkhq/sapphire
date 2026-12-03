# Differential test spec for src/shader.asm:emit_as (12-arg -> EmitAsArgs* parameter record)
routine w_emit_as
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg dsrc cstr
arg esrc cstr
arg with_defogger u64
arg gpu_name cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:256]

case emit_adreno_meta dsrc="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" esrc="as adreno_a7xx, meta=sh_meta\n" with_defogger=1 gpu_name="adreno_a7xx" out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case emit_gpu_target_rdna2 dsrc="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nv0 = global_id.x\nv1 = v0 << 2\nstore32 fb[v1], v0\nend_shader\nend\n" esrc="as gpu.target, meta=sh_r2\n" with_defogger=1 gpu_name="amd_rdna2" out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case emit_spirv_nodefogger dsrc="shader compute s0, local=(4, 4, 1)\nbuffer fb @ 0\nv0 = global_id.x\nstore32 fb[v0], v0\nend_shader\nend\n" esrc="as spirv10\n" with_defogger=0 gpu_name="spirv10" out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case emit_err_reserved_meta dsrc="shader compute s0, local=(1, 1, 1)\nend_shader\nend\n" esrc="as shader_ir, meta=mov\n" with_defogger=0 gpu_name="shader_ir" out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
case emit_err_bad_tgt dsrc="shader compute s0, local=(1, 1, 1)\nend_shader\nend\n" esrc="as unknown_gpu\n" with_defogger=0 gpu_name="shader_ir" out=zero(256) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
