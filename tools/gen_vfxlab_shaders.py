#!/usr/bin/env python3
"""
tools/gen_vfxlab_shaders.py — Compiles authentic VFX.LAB 3D shaders (surface/ribbon,
billboarded particles, studio floor grid, and HDR anime bloom post-pass) into
portable Kyogre Shader IR (`examples/gpu/aquarium_shaders/vfxlab_shaders.asm`).
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glsl2kyogre as g

GRID_VS = r"""
#version 300 es
precision highp float;
void main() {
    vec4 p = vec4(in_pos.x, in_pos.y, in_pos.z, 1.0);
    gl_Position = vec4(
        u0 * p.x + u4 * p.y + u8  * p.z + u12,
        u1 * p.x + u5 * p.y + u9  * p.z + u13,
        u2 * p.x + u6 * p.y + u10 * p.z + u14,
        u3 * p.x + u7 * p.y + u11 * p.z + u15
    );
    vParam0 = vec4(in_pos.x, in_pos.z, in_col.w, 0.0);
}
"""

GRID_FS = r"""
#version 300 es
precision highp float;
void main() {
    float r2 = vParam0.x * vParam0.x + vParam0.y * vParam0.y;
    float fade = exp(-r2 * 0.032) * vParam0.z;
    vec3 col = vec3(0.043, 0.047, 0.075) + vec3(0.28, 0.34, 0.52) * fade;
    fragColor = vec4(col, 1.0);
}
"""

# Unified Mesh + Catmull-Rom Ribbon Vertex Shader (exact M_VS + live ribbon travel window!)
SURF_VS = r"""
#version 300 es
precision highp float;
float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
               mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void main() {
    vec3 p = in_pos.xyz;
    vec3 n = in_col.xyz;
    vec2 uv = in_uv.xy;
    // Mesh wobble & twist (M_VS)
    if (u19 > 0.001) {
        float w = vn(vec2(uv.x * 4.0, uv.y * 3.0 - u16 * 1.8));
        p += n * (w - 0.5) * 2.0 * u19;
    }
    if (abs(u18) > 0.001) {
        float a = u18 * uv.y;
        float ca = cos(a), sa = sin(a);
        p.xz = vec2(ca * p.x - sa * p.z, sa * p.x + ca * p.z);
        n.xz = vec2(ca * n.x - sa * n.z, sa * n.x + ca * n.z);
    }
    gl_Position = vec4(
        u0 * p.x + u4 * p.y + u8  * p.z + u12,
        u1 * p.x + u5 * p.y + u9  * p.z + u13,
        u2 * p.x + u6 * p.y + u10 * p.z + u14,
        u3 * p.x + u7 * p.y + u11 * p.z + u15
    );
    // Ribbon travel mask along path coordinate un = in_pos.w
    float un = in_pos.w;
    float ribMask = 1.0;
    float lifeCoord = u17;
    if (u20 > 0.5) {
        float span = max(0.02, u21 - u22);
        float rel = clamp((u21 - un) / span, 0.0, 1.0);
        float inWin = step(u22, un) * step(un, u21);
        ribMask = inWin * smoothstep(0.0, 0.08, un - u22) * smoothstep(0.0, 0.06, u21 - un);
        uv.x = rel + in_col.w;
        lifeCoord = rel;
    }
    float ndv = abs(dot(normalize(n + vec3(0.0, 0.0001, 0.0)), normalize(vec3(u23, u24, u25))));
    vParam0 = vec4(uv.x, uv.y, lifeCoord, ndv);
    vParam1 = vec4(ribMask, u27 * uv.x, u26, 0.0);
}
"""

# Exact VFX.LAB G_NOISE + G_SURF stylize() Fragment Shader (with hardware sample2d 64x2 ramp!)
SURF_FS = r"""
#version 300 es
precision highp float;
float h21(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
               mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm3(vec2 p) {
    float s = 0.0, a = 0.52;
    for (int i = 0; i < 3; i++) {
        s += a * vn(p);
        p = mat2(1.6, 1.2, -1.2, 1.6) * p + vec2(1.7, 3.1);
        a *= 0.5;
    }
    return s;
}
float sigilPat(vec2 q) {
    float r = q.y;
    float s = 0.0;
    s = max(s, 1.0 - smoothstep(0.004, 0.024, abs(r - 0.94)));
    s = max(s, 1.0 - smoothstep(0.004, 0.020, abs(r - 0.85)));
    s = max(s, 1.0 - smoothstep(0.004, 0.018, abs(r - 0.52)));
    s = max(s, 1.0 - smoothstep(0.004, 0.018, abs(r - 0.24)));
    float ang = q.x * 6.28318;
    float spoke = abs(fract(q.x * 2.0) - 0.5);
    float band = smoothstep(0.52, 0.56, r) * smoothstep(0.85, 0.81, r);
    s = max(s, band * (1.0 - smoothstep(0.08, 0.14, spoke)) * 0.85);
    float poly = r * cos((fract(q.x) - 0.5) * 1.0472) - 0.72;
    s = max(s, (1.0 - smoothstep(0.004, 0.022, abs(poly))) * step(r, 0.86));
    float poly2 = r * cos((fract(q.x + 0.5) - 0.5) * 1.0472) - 0.72;
    s = max(s, (1.0 - smoothstep(0.004, 0.022, abs(poly2))) * step(r, 0.86));
    return clamp(s, 0.0, 1.0);
}
void main() {
    vec2 uv = vParam0.xy;
    float lifeCoord = vParam0.z;
    float ndv = vParam0.w;
    float m = vParam1.x;
    if (u23 < 0.5) {
        if (u18 > 0.001) m *= smoothstep(0.0, u18, uv.y);
        if (u19 > 0.001) m *= smoothstep(0.0, u19, 1.0 - uv.y);
        if (abs(u20) > 0.001) {
            float fr = pow(clamp(1.0 - ndv, 0.0, 1.0), max(0.5, u21));
            m *= (u20 > 0.0) ? mix(1.0, fr, u20) : mix(1.0, 1.0 - fr, -u20);
        }
    } else {
        float across = 1.0 - pow(clamp(abs(uv.y * 2.0 - 1.0), 0.0, 1.0), max(0.5, vParam1.z));
        m *= across;
    }
    vec2 q = uv * vec2(u2, u3) - u0 * vec2(u4, u5);
    float n = 1.0;
    if (u6 < 0.5) {
        // 0: clouds
        n = smoothstep(0.18, 0.82, fbm3(q));
    } else if (u6 < 1.5) {
        // 1: flames (ridged turbulence)
        float f = fbm3(q);
        f = 1.0 - abs(2.0 * f - 1.0);
        n = smoothstep(0.15, 0.85, f * f);
    } else if (u6 < 2.5) {
        // 2: cells
        vec2 i = floor(q), f = fract(q);
        float d1 = length(f - vec2(0.5 + 0.3 * sin(h21(i) * 6.28)));
        n = clamp(1.0 - d1 * 1.4, 0.0, 1.0);
    } else if (u6 < 3.5) {
        // 3: arcane sigil
        n = sigilPat(q);
    } else if (u6 > 4.5 && u6 < 5.5) {
        // 5: streaks
        n = smoothstep(0.25, 0.85, vn(vec2(q.x * 4.0, q.y * 0.3)));
    } else if (u6 > 5.5 && u6 < 6.5) {
        // 6: waves
        n = 0.5 + 0.5 * sin(6.28318 * (q.y + 0.35 * fbm3(q)));
    }
    float v = mix(n, 1.0, u8) * m;
    float dissolve = clamp(1.0 - u22 * (1.0 - vParam1.y), 0.0, 1.0);
    float thr = mix(max(u7, u9 + 0.003), 1.0 + u9, dissolve);
    float a = smoothstep(thr - u9, thr + u9, v);
    float vr = clamp((v - thr) / max(0.01, 1.0 - thr), 0.0, 1.0);
    float vb = (u13 > 0.5) ? (floor(vr * u13 + 0.5) / u13) : vr;
    float gc = (u17 < 0.5) ? lifeCoord : ((u17 < 1.5) ? vb : uv.y);
    vec4 ramp = sampleRamp(clamp(gc, 0.02, 0.98), 0.25);
    vec4 rampA = sampleRamp(clamp(lifeCoord, 0.02, 0.98), 0.25);
    vec3 col = ramp.rgb;
    float edge = 1.0 - smoothstep(thr + u9, thr + u9 + 0.10, v);
    col *= 1.0 + u10 * edge;
    float core = smoothstep(u12, u12 + max(u9, 0.02), vr);
    col = mix(col, vec3(1.0), core * u11);
    a *= rampA.a * u16;
    // Exponential HDR tone compression strictly in [0, 1] so UNORM8 CB export never wraps
    vec3 outRgb = col * u14 * a;
    outRgb = clamp(vec3(1.0) - exp(-outRgb * 0.85), 0.0, 1.0);
    fragColor = vec4(outRgb, clamp(a * (1.0 - u15), 0.0, 1.0));
}
"""

# Exact VFX.LAB Stateless Billboarded Particle Vertex Shader (P_VS)
PART_VS = r"""
#version 300 es
precision highp float;
void main() {
    float birth = in_pos.w;
    float life = max(0.02, in_col.w);
    float age = (u24 > 0.5) ? mod(u22 - birth, max(0.05, u23)) : (u22 - birth);
    if (age < 0.0 || age > life) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vParam0 = vec4(0.0, 0.0, 0.0, 0.0);
        return;
    }
    float t = clamp(age / life, 0.0, 1.0);
    float k = u25;
    float e = (k > 0.005) ? ((1.0 - exp(-k * age)) / k) : age;
    vec3 p = in_pos.xyz + in_col.xyz * e;
    // Orbit around Y axis
    if (abs(u27) > 0.001) {
        float ang = u27 * age;
        float ca = cos(ang), sa = sin(ang);
        p.xz = vec2(ca * p.x - sa * p.z, sa * p.x + ca * p.z);
    }
    // Converge toward center
    if (abs(u28) > 0.001) {
        p *= (1.0 - u28 * t);
    }
    float ge = (k > 0.005) ? ((age - e) / k) : (0.5 * age * age);
    p.y -= u26 * ge;

    // Smooth bell size envelope
    float szEnv = smoothstep(0.0, 0.18, t) * (1.0 - 0.72 * smoothstep(0.45, 1.0, t));
    float sz = in_uv.z * max(0.15, szEnv) * u30;

    // Billboard rotation (spin or velocity-stretch)
    float a = in_uv.w + 2.5 * age;
    float ca = cos(a), sa = sin(a);
    vec2 q = in_uv.xy;
    float sx = 1.0 + u29 * 14.0 * length(in_col.xyz) * 0.15;
    vec2 qr = vec2(ca * q.x * sx - sa * q.y, sa * q.x * sx + ca * q.y);
    vec3 wp = p + (vec3(u16, u17, u18) * qr.x + vec3(u19, u20, u21) * qr.y) * sz;

    gl_Position = vec4(
        u0 * wp.x + u4 * wp.y + u8  * wp.z + u12,
        u1 * wp.x + u5 * wp.y + u9  * wp.z + u13,
        u2 * wp.x + u6 * wp.y + u10 * wp.z + u14,
        u3 * wp.x + u7 * wp.y + u11 * wp.z + u15
    );
    vParam0 = vec4(in_uv.x, in_uv.y, t, in_uv.w);
}
"""

# Exact VFX.LAB Sprite SDF Particle Fragment Shader (P_FS)
PART_FS = r"""
#version 300 es
precision highp float;
float h21(vec2 p) {
    vec3 p3 = fract(p.xyx * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vn(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x),
               mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
void main() {
    vec2 p = vParam0.xy;
    float t = vParam0.z;
    float seed = vParam0.w;
    float r = length(p);
    float d = r - 0.72;
    float a = 0.0;
    if (u0 < 0.5) {
        // 0: soft glow orb
        a = exp(-r * r * mix(9.0, 3.0, u1)) * (1.0 - smoothstep(0.7, 1.0, r));
        d = r - 0.45;
    } else {
        if (u0 < 1.5) d = r - 0.80;                                                                 // 1: disc
        else if (u0 < 2.5) d = abs(r - 0.72) - 0.10;                                                // 2: ring
        else if (u0 < 3.5) d = (sqrt(abs(p.x)) + sqrt(abs(p.y)) - 0.92) * 0.6;                      // 3: 4-pt star
        else if (u0 < 4.5) {                                                                        // 4: tapered streak
            float w = 0.26 * pow(clamp((p.x + 1.0) * 0.57, 0.0, 1.0), 1.4);
            d = max(abs(p.y) - w, (p.x - 0.75) * 0.8 + abs(p.y) * 0.6 - 0.1);
        } else if (u0 < 5.5) {                                                                      // 5: cel smoke puff
            float nz = vn(p * 1.8 + vec2(seed * 3.1, -t * 0.6));
            d = r - 0.72 + (nz - 0.5) * 0.55;
        } else if (u0 < 6.5) {                                                                      // 6: flame lick
            vec2 fp = vec2(p.x * (1.0 + (p.y + 1.0) * 0.55), p.y * 0.9 + 0.12);
            float nz = vn(vec2(p.x * 2.2, p.y * 1.6 - t * 2.2) + vec2(seed * 2.7));
            d = length(fp) - 0.70 + (nz - 0.5) * 0.45;
        } else if (u0 < 7.5) d = (abs(p.x) * 1.7 + abs(p.y) - 0.86) * 0.55;                         // 7: diamond
        else if (u0 < 8.5) d = max(max(dot(p, vec2(0.9, 0.44)) - 0.34, dot(p, vec2(-0.75, 0.66)) - 0.3), -p.y * 0.9 - p.x * 0.25 - 0.5); // 8: shard
        else if (u0 < 9.5) d = min(max(abs(p.x) - 0.17, abs(p.y) - 0.85), max(abs(p.y) - 0.17, abs(p.x) - 0.85)); // 9: cross
        else d = max(r - 0.86, 0.72 - length(p - vec2(0.38, 0.0)));                                 // 10: crescent
        a = 1.0 - smoothstep(-u1 * 0.5 - 0.02, u1 * 0.5 + 0.02, d);
    }
    float box = 1.0 - smoothstep(0.72, 1.0, max(abs(p.x), abs(p.y)));
    a = clamp(a + u2 * exp(-max(d, 0.0) * 5.0) * box * (1.0 - a) * 0.75, 0.0, 1.0);
    if (u3 > 0.01) {
        float n2 = vn(p * 2.4 + vec2(seed * 5.3, seed * 2.9));
        float e = u3 * t * 1.05;
        a *= smoothstep(e - 0.08, e + 0.08, n2 * 0.82 + 0.18);
    }
    vec4 g = sampleRamp(clamp(t, 0.02, 0.98), 0.25);
    vec3 col = g.rgb;
    if (u7 > 0.01) {
        float sh = smoothstep(-0.08, 0.08, dot(p, vec2(-0.45, 0.6)) + 0.15);
        col *= mix(1.0 - u7, 1.0, sh);
    }
    float core = 1.0 - smoothstep(-0.03, 0.03, d + 0.35);
    col = mix(col, vec3(1.0), core * u4);
    a *= g.a * u9;
    vec3 outRgb = col * u5 * a;
    outRgb = clamp(vec3(1.0) - exp(-outRgb * 0.85), 0.0, 1.0);
    fragColor = vec4(outRgb, clamp(a * (1.0 - u6), 0.0, 1.0));
}
"""

# Fast Compute Anime HDR Bloom + Vignette Post-Pass (reads src_fb -> writes dst_fb, 13-tap star + halo!)
BLOOM_CS = r"""
shader compute vfx_bloom_cs, local=(8, 8, 1)
    buffer dst_fb @ 0
    buffer src_fb @ 1
    uniform u_w @ 0
    uniform u_h @ 1
    v0 = global_id.x
    v1 = global_id.y
    v2 = u_w
    v3 = u_h
    if u32 v0 < v2 then
        if u32 v1 < v3 then
            v4 = v1 * v2
            v4 = v4 + v0
            v5 = v4 << 2
            v6 = load32 src_fb[v5]
            v7 = 255
            v8 = v6 >> 16
            v8 = v8 & v7
            v9 = v6 >> 8
            v9 = v9 & v7
            v10 = v6 & v7
            v11 = 0x3b808081
            v12 = u32_to_f32(v8)
            v12 = fmul(v12, v11)
            v13 = u32_to_f32(v9)
            v13 = fmul(v13, v11)
            v14 = u32_to_f32(v10)
            v14 = fmul(v14, v11)

            v15 = 0x00000000
            v16 = 0x00000000
            v17 = 0x00000000
            v18 = 0x3ea8f5c3
            v19 = 0x00000000
            v20 = 1
            v21 = v2 - v20
            v22 = v3 - v20

            v23 = 0
            v24 = 8
            while u32 v23 < v24 do
                v25 = v0
                v26 = v1
                v27 = 3
                v28 = 6
                v29 = 0
                if u32 v23 == v29 then
                    v25 = v0 + v27
                    if u32 v25 > v21 then
                        v25 = v21
                    end
                end
                v29 = 1
                if u32 v23 == v29 then
                    if u32 v0 > v27 then
                        v25 = v0 - v27
                    else
                        v25 = 0
                    end
                end
                v29 = 2
                if u32 v23 == v29 then
                    v26 = v1 + v27
                    if u32 v26 > v22 then
                        v26 = v22
                    end
                end
                v29 = 3
                if u32 v23 == v29 then
                    if u32 v1 > v27 then
                        v26 = v1 - v27
                    else
                        v26 = 0
                    end
                end
                v29 = 4
                if u32 v23 == v29 then
                    v25 = v0 + v28
                    if u32 v25 > v21 then
                        v25 = v21
                    end
                    v26 = v1 + v28
                    if u32 v26 > v22 then
                        v26 = v22
                    end
                end
                v29 = 5
                if u32 v23 == v29 then
                    if u32 v0 > v28 then
                        v25 = v0 - v28
                    else
                        v25 = 0
                    end
                    if u32 v1 > v28 then
                        v26 = v1 - v28
                    else
                        v26 = 0
                    end
                end
                v29 = 6
                if u32 v23 == v29 then
                    v25 = v0 + v28
                    if u32 v25 > v21 then
                        v25 = v21
                    end
                    if u32 v1 > v28 then
                        v26 = v1 - v28
                    else
                        v26 = 0
                    end
                end
                v29 = 7
                if u32 v23 == v29 then
                    if u32 v0 > v28 then
                        v25 = v0 - v28
                    else
                        v25 = 0
                    end
                    v26 = v1 + v28
                    if u32 v26 > v22 then
                        v26 = v22
                    end
                end

                v30 = v26 * v2
                v30 = v30 + v25
                v30 = v30 << 2
                v31 = load32 src_fb[v30]
                v32 = v31 >> 16
                v32 = v32 & v7
                v33 = v31 >> 8
                v33 = v33 & v7
                v34 = v31 & v7
                v35 = u32_to_f32(v32)
                v35 = fmul(v35, v11)
                v36 = u32_to_f32(v33)
                v36 = fmul(v36, v11)
                v37 = u32_to_f32(v34)
                v37 = fmul(v37, v11)
                v38 = fmax(v35, v36)
                v38 = fmax(v38, v37)
                v38 = fsub(v38, v18)
                v38 = fmax(v38, v19)
                v39 = 0x3ea3d70a
                v38 = fmul(v38, v39)
                v15 = fma(v35, v38, v15)
                v16 = fma(v36, v38, v16)
                v17 = fma(v37, v38, v17)
                v23 = v23 + 1
            end

            v12 = fadd(v12, v15)
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v40 = 0x3f800000
            v41 = 0x437f0000
            v42 = 0x3f000000
            v12 = fmax(v12, v19)
            v12 = fmin(v12, v40)
            v12 = fma(v12, v41, v42)
            v13 = fmax(v13, v19)
            v13 = fmin(v13, v40)
            v13 = fma(v13, v41, v42)
            v14 = fmax(v14, v19)
            v14 = fmin(v14, v40)
            v14 = fma(v14, v41, v42)
            v8  = f32_to_u32(v12)
            v9  = f32_to_u32(v13)
            v10 = f32_to_u32(v14)
            v9  = v9 << 8
            v8  = v8 << 16
            v6  = v10 | v9
            v6  = v6 | v8
            v43 = 0xff000000
            v6  = v6 | v43
            store32 dst_fb[v5], v6
        end
    end
    end_shader
end
"""

out_path = os.path.join('examples', 'gpu', 'aquarium_shaders', 'vfxlab_shaders.asm')
parts = ['// Auto-generated by tools/gen_vfxlab_shaders.py — Portable VFX.LAB 3D Hardware Shaders\n']
for name, stage, n_params, src in [
    ('vfx_grid_vs', 'vertex',   1, GRID_VS),
    ('vfx_grid_fs', 'fragment', 1, GRID_FS),
    ('vfx_surf_vs', 'vertex',   2, SURF_VS),
    ('vfx_surf_fs', 'fragment', 2, SURF_FS),
    ('vfx_part_vs', 'vertex',   1, PART_VS),
    ('vfx_part_fs', 'fragment', 1, PART_FS),
]:
    asm, _, st = g.compile_glsl_to_kyogre(src, name, stage=stage, n_params=n_params)
    parts.append(asm + '\n')
    print(f"  {name:14s} ({stage:8s}): ops={st['vir_ops']:4d} lines={st['ir_lines']:4d} spills={st['spills']}")

parts.append(BLOOM_CS.strip() + '\n\n')
parts.append("region bins, align=256\n")
for nm in ('vfx_grid_vs', 'vfx_grid_fs', 'vfx_surf_vs', 'vfx_surf_fs', 'vfx_part_vs', 'vfx_part_fs', 'vfx_bloom_cs'):
    parts.append(f"align 256\n{nm}_bin:\n    emit {nm} as gpu.target\n")
parts.append("end\n")
for nm in ('vfx_grid_vs', 'vfx_grid_fs', 'vfx_surf_vs', 'vfx_surf_fs', 'vfx_part_vs', 'vfx_part_fs', 'vfx_bloom_cs'):
    for fld in ('SIZE', 'INSTRLEN', 'FULLREGS', 'CONSTVEC4S', 'BUF_CBASE', 'USER_CBASE', 'BRANCHSTACK', 'LOCAL_X', 'LOCAL_Y', 'LOCAL_Z', 'NUM_BUFS'):
        parts.append(f"{nm}_{fld} = {nm}_bin.{fld}\n")

with open(out_path, 'w') as f:
    f.write(''.join(parts))
print(f"Wrote {out_path}")
