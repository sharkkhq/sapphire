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
	let nx @ v12, ny @ v13, nz @ v14, c @ v15

	// Copy in_col (surface normal) into v12..v14 BEFORE writing v0..v3 (Adreno alias-safe!)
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

	// World-space normal (mat3(Model) * normal) & position (Model * pos) column-by-column,
	// loading w00..w22 ONCE each and staying inside v0..v15 (24 VGPRs on RDNA).
	// Temporary accumulators: wpx_t @ v11 (wnw), wpy_t @ v10 (wnz), wnz_t @ v12 (nx), wpz_t @ v0 (px).
	// Column 0 (consumes nx @ v12 and px @ v0)
	c   = w00
	wnx = fmul(c, nx)
	wnw = fmul(c, px)
	c   = w10
	wny = fmul(c, nx)
	wnz = fmul(c, px)
	c   = w20
	nx  = fmul(c, nx)
	px  = fmul(c, px)

	// Column 1 (consumes ny @ v13 and py @ v1)
	c   = w01
	wnx = fma(c, ny, wnx)
	wnw = fma(c, py, wnw)
	c   = w11
	wny = fma(c, ny, wny)
	wnz = fma(c, py, wnz)
	c   = w21
	nx  = fma(c, ny, nx)
	px  = fma(c, py, px)

	// Column 2 (consumes nz @ v14 and pz @ v2)
	c   = w02
	wnx = fma(c, nz, wnx)
	wnw = fma(c, pz, wnw)
	c   = w12
	wny = fma(c, nz, wny)
	wnz = fma(c, pz, wnz)
	c   = w22
	nx  = fma(c, nz, nx)
	px  = fma(c, pz, px)

	// Column 3 (adds translation w03..w23 * pw and places outputs in final v8..v15 slots)
	c   = w13
	wpy = fma(c, pw, wnz)
	wnz = nx
	c   = w03
	wpx = fma(c, pw, wnw)
	c   = w23
	wpz = fma(c, pw, px)
	wnw = 1.0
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
	let nx @ v4, ny @ v5, nz @ v6
	let wpx @ v7, wpy @ v8, wpz @ v9
	let vx @ v7, vy @ v8, vz @ v9
	let diff_k @ v10, spec @ v11, rim @ v12, met @ v13
	let tmp0 @ v14, tmp1 @ v15

	// Interpolate & normalize world normal N and world pos P (skip unused wnw/wpw slots 3 & 7)
	nx  = bary(0)
	ny  = bary(1)
	nz  = bary(2)
	wpx = bary(4)
	wpy = bary(5)
	wpz = bary_last(6)

	tmp0 = fmul(nx, nx)
	tmp0 = fma(ny, ny, tmp0)
	tmp0 = fma(nz, nz, tmp0)
	tmp0 = fmax(tmp0, 0.00001)
	tmp0 = frsq(tmp0)
	nx = fmul(nx, tmp0)
	ny = fmul(ny, tmp0)
	nz = fmul(nz, tmp0)

	// Diffuse weight = 1 - 0.72 * metallic (computed once for point + directional diffuse)
	met    = metal
	tmp0   = fmul(met, 0.72)
	diff_k = fsub(1.0, tmp0)

	// 1. Dynamic point light irradiance (accumulated into out_r/g/b before V overwrites P)
	tmp0  = 0.0
	out_a = pt_int
	if f32 out_a > tmp0 then
		out_r = pt_x
		out_r = fsub(out_r, wpx)
		out_g = pt_y
		out_g = fsub(out_g, wpy)
		out_b = pt_z
		out_b = fsub(out_b, wpz)
		tmp0  = fmul(out_r, out_r)
		tmp0  = fma(out_g, out_g, tmp0)
		tmp0  = fma(out_b, out_b, tmp0)
		// atten = pt_int / (1.0 + 0.12 * dist2)
		tmp1  = fmul(tmp0, 0.12)
		tmp1  = fadd(tmp1, 1.0)
		tmp1  = frcp(tmp1)
		tmp1  = fmul(tmp1, out_a)
		// ndotl = max(dot(N, L) * rsqrt(max(dist2, 1e-5)), 0.0)
		tmp0  = fmax(tmp0, 0.00001)
		tmp0  = frsq(tmp0)
		out_a = fmul(nx, out_r)
		out_a = fma(ny, out_g, out_a)
		out_a = fma(nz, out_b, out_a)
		out_a = fmul(out_a, tmp0)
		out_a = fmax(out_a, 0.0)
		tmp1  = fmul(tmp1, out_a)
		tmp1  = fmul(tmp1, diff_k)
		out_r = pc_r
		out_r = fmul(out_r, tmp1)
		out_g = pc_g
		out_g = fmul(out_g, tmp1)
		out_b = pc_b
		out_b = fmul(out_b, tmp1)
	else
		out_r = 0.0
		out_g = 0.0
		out_b = 0.0
	end

	// View vector V = normalize(cam_pos - P), computed in-place over wpx/wpy/wpz (v7..v9)
	tmp0 = cam_x
	vx   = fsub(tmp0, wpx)
	tmp0 = cam_y
	vy   = fsub(tmp0, wpy)
	tmp0 = cam_z
	vz   = fsub(tmp0, wpz)
	tmp0 = fmul(vx, vx)
	tmp0 = fma(vy, vy, tmp0)
	tmp0 = fma(vz, vz, tmp0)
	tmp0 = fmax(tmp0, 0.00001)
	tmp0 = frsq(tmp0)
	vx   = fmul(vx, tmp0)
	vy   = fmul(vy, tmp0)
	vz   = fmul(vz, tmp0)

	// 2. Directional key light diffuse scalar & Blinn-Phong roughness specular scalar
	spec = ld_x
	rim  = ld_y
	tmp0 = ld_z
	tmp1 = fmul(nx, spec)
	tmp1 = fma(ny, rim, tmp1)
	tmp1 = fma(nz, tmp0, tmp1)
	tmp1 = fmax(tmp1, 0.0)
	out_a = ld_int
	tmp1  = fmul(tmp1, out_a)

	// Half-vector H = normalize(L + V); ndh = max(dot(N, L+V) * rsqrt(|L+V|^2), 0.0)
	spec  = fadd(spec, vx)
	rim   = fadd(rim, vy)
	tmp0  = fadd(tmp0, vz)
	out_a = fmul(spec, spec)
	out_a = fma(rim, rim, out_a)
	out_a = fma(tmp0, tmp0, out_a)
	out_a = fmax(out_a, 0.00001)
	out_a = frsq(out_a)
	spec  = fmul(nx, spec)
	spec  = fma(ny, rim, spec)
	spec  = fma(nz, tmp0, spec)
	spec  = fmul(spec, out_a)
	spec  = fmax(spec, 0.0)

	// Fast roughness-controlled specular lobe: pow(ndh, 32) / pow(ndh, 8) blend
	spec  = fmul(spec, spec)
	spec  = fmul(spec, spec)
	spec  = fmul(spec, spec)
	rim   = rough
	rim   = fmax(rim, 0.08)
	tmp0  = fsub(1.0, rim)
	out_a = fmul(spec, spec)
	out_a = fmul(out_a, out_a)
	spec  = fmul(rim, spec)
	spec  = fma(tmp0, out_a, spec)
	tmp0  = fsub(1.35, rim)
	spec  = fmul(spec, tmp0)
	spec  = fmul(spec, tmp1)
	diff_k = fmul(tmp1, diff_k)

	// 3. Subtle Fresnel rim scalar, ambient + hemisphere sky lift, and dielectric F0 base
	rim  = fmul(nx, vx)
	rim  = fma(ny, vy, rim)
	rim  = fma(nz, vz, rim)
	rim  = fmax(rim, 0.0)
	rim  = fsub(1.0, rim)
	rim  = fmul(rim, rim)
	rim  = fmul(rim, 0.18)

	tmp0 = amb
	tmp1 = fmax(ny, 0.0)
	tmp0 = fma(tmp1, 0.14, tmp0)

	tmp1 = fsub(1.0, met)
	tmp1 = fmul(tmp1, 0.08)

	// 4. Per-channel combine (single load each of base_*, lc_*, em_*) + Reinhard tonemap c / (1 + c)
	// N (v4..v6) and V (v7..v9) are now dead and reused as channel scratch.
	nx    = base_r
	ny    = lc_r
	nz    = fma(met, nx, tmp1)
	out_r = fadd(out_r, tmp0)
	out_r = fma(ny, diff_k, out_r)
	out_r = fmul(out_r, nx)
	vx    = fma(ny, spec, rim)
	out_r = fma(nz, vx, out_r)
	vx    = em_r
	out_r = fadd(out_r, vx)
	vx    = fadd(out_r, 1.0)
	vx    = frcp(vx)
	out_r = fmul(out_r, vx)

	nx    = base_g
	ny    = lc_g
	nz    = fma(met, nx, tmp1)
	out_g = fadd(out_g, tmp0)
	out_g = fma(ny, diff_k, out_g)
	out_g = fmul(out_g, nx)
	vx    = fma(ny, spec, rim)
	out_g = fma(nz, vx, out_g)
	vx    = em_g
	out_g = fadd(out_g, vx)
	vx    = fadd(out_g, 1.0)
	vx    = frcp(vx)
	out_g = fmul(out_g, vx)

	nx    = base_b
	ny    = lc_b
	nz    = fma(met, nx, tmp1)
	out_b = fadd(out_b, tmp0)
	out_b = fma(ny, diff_k, out_b)
	out_b = fmul(out_b, nx)
	vx    = fma(ny, spec, rim)
	out_b = fma(nz, vx, out_b)
	vx    = em_b
	out_b = fadd(out_b, vx)
	vx    = fadd(out_b, 1.0)
	vx    = frcp(vx)
	out_b = fmul(out_b, vx)

	out_a = base_a
	end_shader
end
