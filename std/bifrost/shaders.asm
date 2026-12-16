// std/bifrost/shaders.asm — Layer 1: Built-In Portable Three.js-Compatible Basic & Lit PBR Shaders
// Emits 0 bytes on import. Lowers to any GPU target via `emit sh.standard_vs as gpu.target` (or `amd_rdna2`, etc.).
// Matches `std/bifrost/scene.asm` `Vertex` (48B: in_pos + in_col(normal) + in_uv) and `DrawUniforms` (256B: u0..u63).

module_version 1, 0, 0

// ============================================================================
// 1. MeshBasicMaterial (Unlit Flat / Color-Tinted)
// ============================================================================

shader vertex basic_vs
	uniform m00 @ 0
	uniform m01 @ 1
	uniform m02 @ 2
	uniform m03 @ 3
	uniform m10 @ 4
	uniform m11 @ 5
	uniform m12 @ 6
	uniform m13 @ 7
	uniform m20 @ 8
	uniform m21 @ 9
	uniform m22 @ 10
	uniform m23 @ 11
	uniform m30 @ 12
	uniform m31 @ 13
	uniform m32 @ 14
	uniform m33 @ 15
	uniform col_r @ 32
	uniform col_g @ 33
	uniform col_b @ 34
	uniform col_a @ 35

	let px @ v0, py @ v1, pz @ v2, pw @ v3
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let cr @ v8, cg @ v9, cb @ v10, ca @ v11
	let c @ v12

	px = in_pos.x
	py = in_pos.y
	pz = in_pos.z
	pw = in_pos.w

	c  = m00
	ox = fmul(c, px)
	c  = m01
	ox = fma(c, py, ox)
	c  = m02
	ox = fma(c, pz, ox)
	c  = m03
	ox = fma(c, pw, ox)

	c  = m10
	oy = fmul(c, px)
	c  = m11
	oy = fma(c, py, oy)
	c  = m12
	oy = fma(c, pz, oy)
	c  = m13
	oy = fma(c, pw, oy)

	c  = m20
	oz = fmul(c, px)
	c  = m21
	oz = fma(c, py, oz)
	c  = m22
	oz = fma(c, pz, oz)
	c  = m23
	oz = fma(c, pw, oz)

	c  = m30
	ow = fmul(c, px)
	c  = m31
	ow = fma(c, py, ow)
	c  = m32
	ow = fma(c, pz, ow)
	c  = m33
	ow = fma(c, pw, ow)

	cr = col_r
	cg = col_g
	cb = col_b
	ca = col_a
	end_shader
end

shader fragment basic_fs
	v0 = bary(0)
	v1 = bary(1)
	v2 = bary(2)
	v3 = bary_last(3)
	end_shader
end

// ============================================================================
// 2. MeshStandardMaterial (Lit PBR-Inspired Directional + Point + Specular + Rim)
// ============================================================================

shader vertex standard_vs
	uniform m00 @ 0
	uniform m01 @ 1
	uniform m02 @ 2
	uniform m03 @ 3
	uniform m10 @ 4
	uniform m11 @ 5
	uniform m12 @ 6
	uniform m13 @ 7
	uniform m20 @ 8
	uniform m21 @ 9
	uniform m22 @ 10
	uniform m23 @ 11
	uniform m30 @ 12
	uniform m31 @ 13
	uniform m32 @ 14
	uniform m33 @ 15
	uniform w00 @ 16
	uniform w01 @ 17
	uniform w02 @ 18
	uniform w03 @ 19
	uniform w10 @ 20
	uniform w11 @ 21
	uniform w12 @ 22
	uniform w13 @ 23
	uniform w20 @ 24
	uniform w21 @ 25
	uniform w22 @ 26
	uniform w23 @ 27

	let px @ v0, py @ v1, pz @ v2, pw @ v3
	let ox @ v4, oy @ v5, oz @ v6, ow @ v7
	let wnx @ v8, wny @ v9, wnz @ v10, wnw @ v11
	let wpx @ v12, wpy @ v13, wpz @ v14, wpw @ v15
	let nx @ v16, ny @ v17, nz @ v18, c @ v19

	// Copy in_col (surface normal) BEFORE writing v0..v3 (Adreno alias-safe!)
	nx = in_col.x
	ny = in_col.y
	nz = in_col.z

	px = in_pos.x
	py = in_pos.y
	pz = in_pos.z
	pw = in_pos.w

	// Clip-space position = MVP * pos
	c  = m00
	ox = fmul(c, px)
	c  = m01
	ox = fma(c, py, ox)
	c  = m02
	ox = fma(c, pz, ox)
	c  = m03
	ox = fma(c, pw, ox)

	c  = m10
	oy = fmul(c, px)
	c  = m11
	oy = fma(c, py, oy)
	c  = m12
	oy = fma(c, pz, oy)
	c  = m13
	oy = fma(c, pw, oy)

	c  = m20
	oz = fmul(c, px)
	c  = m21
	oz = fma(c, py, oz)
	c  = m22
	oz = fma(c, pz, oz)
	c  = m23
	oz = fma(c, pw, oz)

	c  = m30
	ow = fmul(c, px)
	c  = m31
	ow = fma(c, py, ow)
	c  = m32
	ow = fma(c, pz, ow)
	c  = m33
	ow = fma(c, pw, ow)

	// World-space normal = mat3(Model) * normal
	c   = w00
	wnx = fmul(c, nx)
	c   = w01
	wnx = fma(c, ny, wnx)
	c   = w02
	wnx = fma(c, nz, wnx)

	c   = w10
	wny = fmul(c, nx)
	c   = w11
	wny = fma(c, ny, wny)
	c   = w12
	wny = fma(c, nz, wny)

	c   = w20
	wnz = fmul(c, nx)
	c   = w21
	wnz = fma(c, ny, wnz)
	c   = w22
	wnz = fma(c, nz, wnz)
	wnw = 1.0

	// World-space position = Model * pos
	c   = w00
	wpx = fmul(c, px)
	c   = w01
	wpx = fma(c, py, wpx)
	c   = w02
	wpx = fma(c, pz, wpx)
	c   = w03
	wpx = fma(c, pw, wpx)

	c   = w10
	wpy = fmul(c, px)
	c   = w11
	wpy = fma(c, py, wpy)
	c   = w12
	wpy = fma(c, pz, wpy)
	c   = w13
	wpy = fma(c, pw, wpy)

	c   = w20
	wpz = fmul(c, px)
	c   = w21
	wpz = fma(c, py, wpz)
	c   = w22
	wpz = fma(c, pz, wpz)
	c   = w23
	wpz = fma(c, pw, wpz)
	wpw = 1.0
	end_shader
end

shader fragment standard_fs
	uniform base_r @ 32
	uniform base_g @ 33
	uniform base_b @ 34
	uniform base_a @ 35
	uniform em_r @ 36
	uniform em_g @ 37
	uniform em_b @ 38
	uniform rough @ 39
	uniform cam_x @ 40
	uniform cam_y @ 41
	uniform cam_z @ 42
	uniform metal @ 43
	uniform ld_x @ 44
	uniform ld_y @ 45
	uniform ld_z @ 46
	uniform ld_int @ 47
	uniform lc_r @ 48
	uniform lc_g @ 49
	uniform lc_b @ 50
	uniform amb @ 51
	uniform pt_x @ 52
	uniform pt_y @ 53
	uniform pt_z @ 54
	uniform pt_int @ 55
	uniform pc_r @ 56
	uniform pc_g @ 57
	uniform pc_b @ 58

	let out_r @ v0, out_g @ v1, out_b @ v2, out_a @ v3
	let nx @ v4, ny @ v5, nz @ v6, n_inv @ v7
	let wpx @ v8, wpy @ v9, wpz @ v10, vx @ v11
	let vy @ v12, vz @ v13, hx @ v14, hy @ v15
	let hz @ v16, ndl @ v17, spec @ v18, diff_k @ v19
	let br @ v20, bg @ v21, bb @ v22, tmp0 @ v23
	let tmp1 @ v24, zero @ v25, one @ v26, met @ v27
	let sr @ v28, sg @ v29, sb @ v30, rgh @ v31

	zero = 0.0
	one  = 1.0

	// Interpolate & normalize world normal N and world pos P
	nx  = bary(0)
	ny  = bary(1)
	nz  = bary(2)
	tmp0 = bary(3)
	wpx = bary(4)
	wpy = bary(5)
	wpz = bary(6)
	tmp1 = bary_last(7)

	n_inv = fmul(nx, nx)
	n_inv = fma(ny, ny, n_inv)
	n_inv = fma(nz, nz, n_inv)
	n_inv = fmax(n_inv, 0.00001)
	n_inv = frsq(n_inv)
	nx = fmul(nx, n_inv)
	ny = fmul(ny, n_inv)
	nz = fmul(nz, n_inv)

	// View vector V = normalize(cam_pos - P)
	vx = cam_x
	vx = fsub(vx, wpx)
	vy = cam_y
	vy = fsub(vy, wpy)
	vz = cam_z
	vz = fsub(vz, wpz)
	tmp0 = fmul(vx, vx)
	tmp0 = fma(vy, vy, tmp0)
	tmp0 = fma(vz, vz, tmp0)
	tmp0 = fmax(tmp0, 0.00001)
	tmp0 = frsq(tmp0)
	vx = fmul(vx, tmp0)
	vy = fmul(vy, tmp0)
	vz = fmul(vz, tmp0)

	// Material base color, metallic, roughness
	br  = base_r
	bg  = base_g
	bb  = base_b
	met = metal
	rgh = rough
	rgh = fmax(rgh, 0.08)

	// Diffuse weight = 1 - 0.72 * metallic; specular F0 tint = lerp(0.08, base_color, metallic)
	tmp0   = fmul(met, 0.72)
	diff_k = fsub(one, tmp0)
	tmp1   = fsub(one, met)
	tmp1   = fmul(tmp1, 0.08)
	sr = fma(met, br, tmp1)
	sg = fma(met, bg, tmp1)
	sb = fma(met, bb, tmp1)

	// 1. Ambient + hemisphere sky lift + emissive
	tmp0 = amb
	tmp1 = fmax(ny, zero)
	tmp1 = fmul(tmp1, 0.14)
	tmp0 = fadd(tmp0, tmp1)
	out_r = fmul(br, tmp0)
	out_g = fmul(bg, tmp0)
	out_b = fmul(bb, tmp0)
	tmp0 = em_r
	out_r = fadd(out_r, tmp0)
	tmp0 = em_g
	out_g = fadd(out_g, tmp0)
	tmp0 = em_b
	out_b = fadd(out_b, tmp0)

	// 2. Directional key light diffuse + Blinn-Phong specular
	hx = ld_x
	hy = ld_y
	hz = ld_z
	ndl = fmul(nx, hx)
	ndl = fma(ny, hy, ndl)
	ndl = fma(nz, hz, ndl)
	ndl = fmax(ndl, zero)
	tmp0 = ld_int
	ndl  = fmul(ndl, tmp0)
	tmp1 = fmul(ndl, diff_k)

	tmp0  = lc_r
	tmp0  = fmul(tmp0, tmp1)
	out_r = fma(br, tmp0, out_r)
	tmp0  = lc_g
	tmp0  = fmul(tmp0, tmp1)
	out_g = fma(bg, tmp0, out_g)
	tmp0  = lc_b
	tmp0  = fmul(tmp0, tmp1)
	out_b = fma(bb, tmp0, out_b)

	// Half-vector H = normalize(L + V)
	hx = fadd(hx, vx)
	hy = fadd(hy, vy)
	hz = fadd(hz, vz)
	tmp0 = fmul(hx, hx)
	tmp0 = fma(hy, hy, tmp0)
	tmp0 = fma(hz, hz, tmp0)
	tmp0 = fmax(tmp0, 0.00001)
	tmp0 = frsq(tmp0)
	hx = fmul(hx, tmp0)
	hy = fmul(hy, tmp0)
	hz = fmul(hz, tmp0)

	spec = fmul(nx, hx)
	spec = fma(ny, hy, spec)
	spec = fma(nz, hz, spec)
	spec = fmax(spec, zero)
	// Fast roughness-controlled specular lobe: pow(ndh, 32) / pow(ndh, 8) blend
	spec = fmul(spec, spec)
	spec = fmul(spec, spec)
	spec = fmul(spec, spec)
	tmp0 = fsub(one, rgh)
	tmp1 = fmul(spec, spec)
	tmp1 = fmul(tmp1, tmp1)
	spec = fmul(rgh, spec)
	spec = fma(tmp0, tmp1, spec)
	tmp0 = fsub(1.35, rgh)
	spec = fmul(spec, tmp0)
	spec = fmul(spec, ndl)

	tmp0  = lc_r
	tmp0  = fmul(tmp0, spec)
	out_r = fma(sr, tmp0, out_r)
	tmp0  = lc_g
	tmp0  = fmul(tmp0, spec)
	out_g = fma(sg, tmp0, out_g)
	tmp0  = lc_b
	tmp0  = fmul(tmp0, spec)
	out_b = fma(sb, tmp0, out_b)

	// 3. Dynamic point light (attenuated diffuse + specular)
	tmp1 = pt_int
	if f32 tmp1 > zero then
		hx = pt_x
		hx = fsub(hx, wpx)
		hy = pt_y
		hy = fsub(hy, wpy)
		hz = pt_z
		hz = fsub(hz, wpz)
		tmp0 = fmul(hx, hx)
		tmp0 = fma(hy, hy, tmp0)
		tmp0 = fma(hz, hz, tmp0)
		// atten = pt_int / (1.0 + 0.12 * dist2)
		ndl = fma(tmp0, 0.12, one)
		ndl = frcp(ndl)
		ndl = fmul(ndl, tmp1)

		tmp0 = fmax(tmp0, 0.00001)
		tmp0 = frsq(tmp0)
		hx = fmul(hx, tmp0)
		hy = fmul(hy, tmp0)
		hz = fmul(hz, tmp0)

		tmp0 = fmul(nx, hx)
		tmp0 = fma(ny, hy, tmp0)
		tmp0 = fma(nz, hz, tmp0)
		tmp0 = fmax(tmp0, zero)
		ndl  = fmul(ndl, tmp0)
		tmp1 = fmul(ndl, diff_k)

		tmp0  = pc_r
		tmp0  = fmul(tmp0, tmp1)
		out_r = fma(br, tmp0, out_r)
		tmp0  = pc_g
		tmp0  = fmul(tmp0, tmp1)
		out_g = fma(bg, tmp0, out_g)
		tmp0  = pc_b
		tmp0  = fmul(tmp0, tmp1)
		out_b = fma(bb, tmp0, out_b)
	end

	// 4. Subtle Fresnel rim light + Reinhard filmic tonemap c / (1 + c)
	tmp0 = fmul(nx, vx)
	tmp0 = fma(ny, vy, tmp0)
	tmp0 = fma(nz, vz, tmp0)
	tmp0 = fmax(tmp0, zero)
	tmp0 = fsub(one, tmp0)
	tmp0 = fmul(tmp0, tmp0)
	tmp0 = fmul(tmp0, 0.18)
	out_r = fma(sr, tmp0, out_r)
	out_g = fma(sg, tmp0, out_g)
	out_b = fma(sb, tmp0, out_b)

	tmp0  = fadd(out_r, one)
	tmp0  = frcp(tmp0)
	out_r = fmul(out_r, tmp0)
	tmp0  = fadd(out_g, one)
	tmp0  = frcp(tmp0)
	out_g = fmul(out_g, tmp0)
	tmp0  = fadd(out_b, one)
	tmp0  = frcp(tmp0)
	out_b = fmul(out_b, tmp0)
	out_a = base_a
	end_shader
end
