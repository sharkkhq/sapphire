# Differential test spec for src/shader.asm:parse_decl
routine w_parse_decl
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:136]

case compute_basic src="shader compute s0, local=(8, 8, 1)\nbuffer fb @ 0\nuniform w @ 0\nlet gx @ v0, p @ v1\ngx = global_id.x\np = w\np = p + gx\np = p + 4\np = p - 1\np = p << 2\nstore32 fb[p], gx\nend_shader\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case compute_shared_cf src="shader compute s0, local=(4, 1, 1), shared=256\nbuffer fb @ 0\nv0 = local_id.x\nstore_shared32 [v0], v0\nbarrier\nv1 = load_shared32 [v0]\nv2 = atomic_add32 fb[v0], v1\nif u32 v1 < v2 then\nv3 = cmp f32 v1 <= v2\nelse\nwhile s32 v0 != v1 do\nv0 = v0 + 1\nend\nend\nend_shader\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case compute_float_builtins src="shader compute s0, local=(1, 1, 1)\nv0 = 1.5\nv1 = -2.25\nv2 = fadd(v0, 0.5)\nv3 = fsub(1.0, v1)\nv4 = fma(v0, 2.0, v1)\nv5 = fma(v0, v1, -0.25)\nv6 = fsin(v2)\nv7 = sel(v0, v1, v2)\nend_shader\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case vertex_stage src="shader vertex s0\nv0 = in_pos.x\nv1 = in_col.w\nv2 = instance_id\nend_shader\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case fragment_stage src="shader fragment s0\ntexture tex0 @ 0\nv0 = bary(0)\nv1 = bary_last(1)\n(v4, v5, v6, v7) = sample2d(tex0, v0, v1)\nend_shader\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=0
case err_bad_hdr src="shader bogus s0\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
case err_unterm src="shader compute s0, local=(1, 1, 1)\nv0 = 1\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
case err_bad_stmt src="shader compute s0, local=(1, 1, 1)\nnot_a_vreg = 1\nend\n" out=zero(136) arena=zero(65536) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(64),u64(1),zero(552) expect ret0=1
