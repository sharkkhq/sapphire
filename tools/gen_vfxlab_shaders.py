#!/usr/bin/env python3
"""
Generate ALL 11 real VFX.LAB shaders (VS/FS + 4-pass FP16 Dual-Kawase HDR Bloom)
in clean portable Kyogre Shader IR:
  1.  vfx_grid_vs / vfx_grid_fs       — dark studio 3D floor grid (linear HDR -> RGBA16F)
  2.  vfx_occ_vs  / vfx_occ_fs        — opaque depth-writing occluder sphere (Black Hole horizon)
  3.  vfx_surf_vs                     — exact M_VS mesh shader (wobble, twist, camera-facing billboard)
  4.  vfx_rib_vs                      — exact live GPU R_VS Catmull-Rom ribbon shader (live helixSpin,
                                        live animated lightning jitter, live camera-facing extrusion)
  5.  vfx_surf_fs                     — exact G_SURF (u0..u35: skew, 2nd-octave distort/tile2/scroll2,
                                        periodic fbmP/voroP, exact sigil, streaks, waves, dots, contrast,
                                        edgeW, bands, core, Row-1 visCurve dissolve, unclamped HDR!)
  6.  vfx_part_vs / vfx_part_fs       — exact P_VS/P_FS (rotAx around emitter axis, 3D curl turbulence,
                                        velocity-aligned screen-space streak stretch, flicker, fbmP smoke/flame,
                                        unclamped HDR!)
  7.  vfx_bloom_pre_cs                — FP16 Dual-Kawase prefilter (soft-knee threshold 0.8, clamp 24.0)
  8.  vfx_bloom_down_cs               — FP16 Dual-Kawase 5-tap downsample pyramid
  9.  vfx_bloom_up_cs                 — FP16 Dual-Kawase 8-tap additive tent upsample
  10. vfx_bloom_comp_cs               — FP16 HDR composite + exact COMP_FS shoulder-knee tonemap + vignette
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glsl2kyogre as g2k

# 1. Studio 3D Floor Grid (linear HDR -> RGBA16F)
GRID_VS = r"""
#version 300 es
precision highp float;
void main() {
    vec3 p = in_pos.xyz;
    gl_Position = vec4(
        u0 * p.x + u4 * p.y + u8  * p.z + u12,
        u1 * p.x + u5 * p.y + u9  * p.z + u13,
        u2 * p.x + u6 * p.y + u10 * p.z + u14,
        u3 * p.x + u7 * p.y + u11 * p.z + u15
    );
    vParam0 = vec4(p.x, p.z, in_col.w, 1.0);
}
"""

GRID_FS = r"""
#version 300 es
precision highp float;
void main() {
    float r2 = vParam0.x * vParam0.x + vParam0.y * vParam0.y;
    float fade = exp(-r2 * 0.030) * vParam0.z;
    vec3 col = vec3(0.32, 0.38, 0.58) * fade;
    fragColor = vec4(col, 0.0);
}
"""

# 2. Opaque Depth-Writing Occluder Sphere (Black Hole Event Horizon)
OCC_VS = r"""
#version 300 es
precision highp float;
void main() {
    vec3 p = in_pos.xyz;
    gl_Position = vec4(
        u0 * p.x + u4 * p.y + u8  * p.z + u12,
        u1 * p.x + u5 * p.y + u9  * p.z + u13,
        u2 * p.x + u6 * p.y + u10 * p.z + u14,
        u3 * p.x + u7 * p.y + u11 * p.z + u15
    );
    vParam0 = vec4(0.0, 0.0, 0.0, 1.0);
}
"""

OCC_FS = r"""
#version 300 es
precision highp float;
void main() {
    fragColor = vec4(0.008, 0.008, 0.014, 1.0);
}
"""

# 3. Exact VFX.LAB Mesh Vertex Shader (M_VS: periodic wobble + twist + view-space ndv!)
# Uniforms:
#   u0..u15  = MVP (col-major)
#   u16      = uTime
#   u17      = uT (0..1)
#   u18      = uTwist
#   u19      = uWobble
#   u20      = uWobTile
#   u21      = uWobSpeed
#   u22      = uPer1 (for seamless wobble wrapping)
#   u23..u25 = camForward (for Fresnel ndv)
SURF_VS = r"""
#version 300 es
precision highp float;
float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float vnP(vec2 p, float per) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float x0 = mod(i.x, per), x1 = mod(i.x + 1.0, per);
    return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x),
               mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}
void main() {
    vec3 p = in_pos.xyz;
    vec3 n = in_col.xyz;
    vec2 uv = in_uv.xy;
    if (u19 > 0.001) {
        float per = max(1.0, u22);
        vec2 wp = vec2(uv.x * per, uv.y * u20 - u16 * u21);
        float w = 0.65 * vnP(wp, per) + 0.35 * vnP(wp * 2.0 + vec2(0.0, 7.3), per * 2.0);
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
    float ndv = abs(dot(normalize(n + vec3(0.0, 0.0001, 0.0)), normalize(vec3(u23, u24, u25))));
    vParam0 = vec4(uv.x, uv.y, u17, ndv);
    vParam1 = vec4(1.0, 0.0, 0.0, 0.0);
}
"""

# 4. Exact Live GPU Catmull-Rom Ribbon Vertex Shader (R_VS!)
# Vertex attrs:
#   in_pos = (P.x, P.y, P.z, un)
#   in_col = (Tn.x, Tn.y, Tn.z, strand_idx)
#   in_uv  = (Nn.x, Nn.y, Nn.z, side_sign: -1 or +1)
# Uniforms:
#   u0..u15  = VP (col-major)
#   u16      = uTime
#   u17      = uT
#   u18      = uHead (0..1)
#   u19      = uTail (0..1)
#   u20      = uLen
#   u21      = uWidth
#   u22      = uStrands
#   u23      = uHelixR
#   u24      = uHelixTurns
#   u25      = uHelixSpin
#   u26      = uJitAmp
#   u27      = uJitFreq
#   u28      = uJitRate
#   u29      = uPin
#   u30      = uStrandVar
#   u31      = uFace (0=camera, 1=flat, 2=upright)
#   u32..u34 = camPos (world-space eye position for TRUE camera-facing billboard ribbon extrusion!)
#   u35      = uAnchor
RIB_VS = r"""
#version 300 es
precision highp float;
float n1(float x) {
    float i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(fract(sin(i * 127.1) * 43758.5453), fract(sin((i + 1.0) * 127.1) * 43758.5453), f);
}
void main() {
    vec3 P = in_pos.xyz;
    float un = in_pos.w;
    vec3 Tn = normalize(in_col.xyz + vec3(0.0, 0.0001, 0.0));
    float strand = in_col.w;
    vec3 Nn = normalize(in_uv.xyz + vec3(0.0, 0.0001, 0.0));
    float sideSign = in_uv.w;

    float hi = clamp(u18, 0.0, 1.0);
    float lo = clamp(max(hi - u20, u19), 0.0, 1.0);
    float span = hi - lo;
    if (span <= 0.002) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vParam0 = vec4(0.0);
        vParam1 = vec4(0.0);
        return;
    }

    vec3 B = normalize(cross(Tn, Nn) + vec3(0.0001, 0.0, 0.0));
    float env = mix(1.0, sin(3.14159265 * clamp(un, 0.0, 1.0)), u29);
    if (u23 > 0.0001) {
        float ph = (strand / max(1.0, u22)) * 6.2831853 + un * u24 * 6.2831853 + u16 * u25;
        P += (Nn * cos(ph) + B * sin(ph)) * u23 * env;
    }
    if (u26 > 0.0001) {
        float st = ((u28 > 0.001) ? floor(u16 * u28) : 0.0) * 17.3 + strand * 31.7;
        float x = un * u27;
        float jx = (n1(x + st) + 0.5 * n1(x * 2.3 + st + 5.0) + 0.25 * n1(x * 5.1 + st + 9.0)) / 1.75 - 0.5;
        float jy = (n1(x + st + 50.0) + 0.5 * n1(x * 2.3 + st + 55.0) + 0.25 * n1(x * 5.1 + st + 59.0)) / 1.75 - 0.5;
        P += (Nn * jx + B * jy) * 2.0 * u26 * env * (1.0 + strand * 0.25);
    }

    // Clip smoothly to live [lo, hi] travel window & sample exact Row-1 sizeCurve via VS sample2d!
    float rel = clamp((hi - un) / max(0.01, span), 0.0, 1.0);
    float inWin = step(lo - 0.015, un) * step(un, hi + 0.015);
    float winFade = smoothstep(0.0, 0.05, un - (lo - 0.015)) * smoothstep(0.0, 0.04, (hi + 0.015) - un);
    float wCurve = sampleRamp(clamp(rel, 0.01, 0.99), 0.75).r;
    float w = u21 * max(0.04, wCurve) * (1.0 - u30 * fract(strand * 0.618 + 0.31)) * inWin;

    vec3 camPos = vec3(u32, u33, u34);
    vec3 side;
    if (u31 < 0.5) side = cross(Tn, camPos - P);
    else if (u31 < 1.5) side = cross(Tn, Nn);
    else side = Nn - Tn * dot(Nn, Tn);
    float sl = length(side);
    side = (sl > 0.0001) ? (side / sl) : vec3(1.0, 0.0, 0.0);

    vec3 wp = P + side * sideSign * w * 0.5;
    gl_Position = vec4(
        u0 * wp.x + u4 * wp.y + u8  * wp.z + u12,
        u1 * wp.x + u5 * wp.y + u9  * wp.z + u13,
        u2 * wp.x + u6 * wp.y + u10 * wp.z + u14,
        u3 * wp.x + u7 * wp.y + u11 * wp.z + u15
    );
    float uvX = mix(rel, un, u35) + strand * 0.37;
    float uvY = sideSign * 0.5 + 0.5;
    vParam0 = vec4(uvX, uvY, rel, 1.0);
    vParam1 = vec4(inWin * winFade, rel, 1.0, 0.0);
}
"""

# 5. Exact VFX.LAB G_NOISE + G_SURF stylize() Fragment Shader (u0..u35, UNCLAMPED HDR -> RGBA16F!)
# Uniforms:
#   u0=uTime, u1=uT, u2=tile.x, u3=tile.y, u4=scroll.x, u5=scroll.y,
#   u6=noiseType, u7=cut, u8=fill, u9=soft, u10=edgeBoost, u11=core, u12=coreThr,
#   u13=bands, u14=intensity, u15=additive, u16=alpha, u17=gradMap,
#   u18=fadeV0, u19=fadeV1, u20=fresnel, u21=fresPow, u22=visVal, u23=kind(0=mesh,1=ribbon),
#   u24=contrast, u25=distort, u26=skew, u27=edgeW,
#   u28=tile2.x, u29=tile2.y, u30=scroll2.x, u31=scroll2.y,
#   u32=per1, u33=per2, u34=edgePow, u35=tailErode, u36=bias
SURF_FS = r"""
#version 300 es
precision highp float;
float h21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
float vnP(vec2 p, float per) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float x0 = mod(i.x, per), x1 = mod(i.x + 1.0, per);
    return mix(mix(h21(vec2(x0, i.y)), h21(vec2(x1, i.y)), f.x),
               mix(h21(vec2(x0, i.y + 1.0)), h21(vec2(x1, i.y + 1.0)), f.x), f.y);
}
float fbmP(vec2 p, float per) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) {
        s += a * vnP(p, per);
        p *= 2.0;
        p.y += 7.3;
        per *= 2.0;
        a *= 0.5;
    }
    return s / 0.9375;
}
float voroP(vec2 p, float per) {
    vec2 i = floor(p), f = fract(p);
    float md = 1.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 g = vec2(float(x), float(y));
            vec2 c = i + g;
            c.x = mod(c.x, per);
            vec2 o = vec2(h21(c), h21(c + 19.7));
            md = min(md, length(g + o - f));
        }
    }
    return md;
}
float ln(float d, float w) {
    float fw = min(fwidth(d) * 0.75, w * 2.5);
    float hw = max(w, fw);
    return (1.0 - smoothstep(w * 0.35, hw, abs(d))) * (w / hw);
}
float sigil(vec2 q, float per) {
    float N = max(3.0, per);
    float r = q.y;
    float sx = fract(q.x);
    float th = (sx - 0.5) * 6.2831853 / N;
    float ap = cos(3.14159265 / N);
    float s = 0.0;
    s = max(s, ln(r - 0.965, 0.022));
    s = max(s, ln(r - 0.84, 0.014));
    s = max(s, ln(r - 0.47, 0.014));
    s = max(s, ln(r - 0.20, 0.016));
    float band = step(0.865, r) * step(r, 0.94);
    float cell = floor(mod(q.x, N) * 7.0);
    s = max(s, band * step(0.42, h21(vec2(cell, 3.0))) * step(0.18, fract(q.x * 7.0)) * step(fract(q.x * 7.0), 0.82) * 0.9);
    float d1 = r * cos(th) - 0.84 * ap;
    s = max(s, ln(d1, 0.014) * step(r, 0.85));
    float th2 = (fract(q.x + 0.5) - 0.5) * 6.2831853 / N;
    float d2 = r * cos(th2) - 0.84 * ap;
    s = max(s, ln(d2, 0.014) * step(r, 0.85));
    float d3 = r * cos(th2) - 0.47 * ap;
    s = max(s, ln(d3, 0.012) * step(r, 0.48));
    vec2 gp = vec2(th * r, r - 0.655);
    s = max(s, ln(length(gp) - 0.055, 0.014));
    s = max(s, 1.0 - smoothstep(0.012, 0.022, length(gp)));
    s = max(s, (1.0 - smoothstep(0.0, 0.02, abs(th2 * r))) * step(0.20, r) * step(r, 0.47) * 0.8);
    return s;
}
void main() {
    vec2 uv = vParam0.xy;
    float lifeCoord = vParam0.z;
    float ndv = vParam0.w;
    float m = vParam1.x;
    float tailFactor = 1.0;

    if (u23 < 0.5) {
        if (u18 > 0.001) m *= smoothstep(0.0, u18, uv.y);
        if (u19 > 0.001) m *= smoothstep(0.0, u19, 1.0 - uv.y);
        if (abs(u20) > 0.001) {
            float fr = pow(clamp(1.0 - ndv, 0.0, 1.0), max(0.5, u21));
            m *= (u20 > 0.0) ? mix(1.0, fr, u20) : mix(1.0, 1.0 - fr, -u20);
        }
    } else {
        float y = pow(clamp(uv.y, 0.001, 0.999), exp2(u36 * 1.6));
        float across = 1.0 - pow(clamp(abs(y * 2.0 - 1.0), 0.0, 1.0), max(0.2, u34));
        m *= across;
        tailFactor = 1.0 - u35 * vParam1.y;
    }

    // Exact G_SURF uv skew + 2nd-octave FBM domain warp!
    vec2 suv = vec2(uv.x + uv.y * u26, uv.y);
    vec2 q = suv * vec2(u2, u3) - u0 * vec2(u4, u5);
    if (u25 > 0.001) {
        float dn = fbmP(suv * vec2(u28, u29) - u0 * vec2(u30, u31), max(1.0, u33));
        q += (dn - 0.5) * u25;
    }

    float n = 1.0;
    float hc = 0.5 / max(0.2, u24);
    float per = max(1.0, u32);
    if (u6 < 0.5) {
        // 0: clouds
        n = smoothstep(0.5 - hc, 0.5 + hc, fbmP(q, per));
    } else if (u6 < 1.5) {
        // 1: flames (ridged turbulence)
        float f = fbmP(q, per);
        f = 1.0 - abs(2.0 * f - 1.0);
        n = smoothstep(0.5 - hc, 0.5 + hc, f * f);
    } else if (u6 < 2.5) {
        // 2: Voronoi cells
        float vv = voroP(q, per);
        n = clamp(pow(clamp(1.0 - vv, 0.0, 1.0), max(0.2, u24)), 0.0, 1.0);
    } else if (u6 < 3.5) {
        // 3: exact arcane sigil
        n = sigil(q, per);
    } else if (u6 > 4.5 && u6 < 5.5) {
        // 5: 2-octave streaks
        float ns = vnP(vec2(q.x * 4.0, q.y * 0.22), per * 4.0) * 0.65
                 + vnP(vec2(q.x * 9.0, q.y * 0.5 + 3.1), per * 9.0) * 0.35;
        n = smoothstep(0.5 - hc, 0.5 + hc, ns * ns * 1.7);
    } else if (u6 > 5.5 && u6 < 6.5) {
        // 6: waves
        float nw = 0.5 + 0.5 * sin(6.2831853 * (q.y + 0.25 * sin(6.2831853 * q.x) + 0.45 * fbmP(q, per)));
        n = smoothstep(0.5 - hc, 0.5 + hc, nw);
    } else if (u6 > 6.5 && u6 < 7.5) {
        // 7: dots
        vec2 id = floor(q);
        id.x = mod(id.x, per);
        vec2 ff = fract(q) - 0.5;
        float rad = 0.14 + 0.34 * h21(id + 3.7);
        n = 1.0 - smoothstep(rad * (1.0 - 0.6 / max(0.2, u24)), rad, length(ff));
    }

    float v = mix(n, 1.0, u8) * m;
    // Sample Row 1 (.g) of the 64x2 ramp for exact visCurve dissolve!
    float visRamp = sampleRamp(clamp(u1, 0.01, 0.99), 0.75).g;
    float dissolve = clamp(1.0 - visRamp * tailFactor, 0.0, 1.0);
    float thr = mix(max(u7, u9 + 0.002), 1.0 + u9, dissolve);
    float a = smoothstep(thr - u9, thr + u9, v);
    float vr = clamp((v - thr) / max(0.001, 1.0 - thr), 0.0, 1.0);
    float vb = (u13 > 0.5) ? (floor(vr * u13 + 0.5) / u13) : vr;
    float gc = (u17 < 0.5) ? lifeCoord : ((u17 < 1.5) ? vb : uv.y);

    vec4 ramp = sampleRamp(clamp(gc, 0.01, 0.99), 0.25);
    vec4 rampA = sampleRamp(clamp(lifeCoord, 0.01, 0.99), 0.25);
    vec3 col = ramp.rgb;
    float edge = 1.0 - smoothstep(thr + u9, thr + u9 + u27 + 0.001, v);
    col *= 1.0 + u10 * edge;
    float core = smoothstep(u12, u12 + max(u9, 0.015), vr);
    col = mix(col, vec3(1.0), core * u11);
    a *= rampA.a * u16;
    // TRUE UNCLAMPED LINEAR HDR OUTPUT into RGBA16F!
    fragColor = vec4(col * u14 * a, clamp(a * (1.0 - u15), 0.0, 1.0));
}
"""

# 6. Exact VFX.LAB Stateless Billboarded Particle Vertex Shader (P_VS!)
# Uniforms:
#   u0..u15  = VP (col-major)
#   u16..u18 = camRight
#   u19..u21 = camUp
#   u22=uTime, u23=uDur, u24=uLoop, u25=uDrag, u26=uGravity, u27=uOrbit, u28=uConverge,
#   u29=uStretch, u30=uSpinRad, u31=uTurbAmp, u32=uTurbFreq, u33=uTurbSpeed,
#   u34..u36 = uAxis (emitter rotated up axis for exact plane-aligned orbit!)
#   u37..u39 = uEmit (emitter origin!)
PART_VS = r"""
#version 300 es
precision highp float;
vec3 rotAx(vec3 v, vec3 k, float a) {
    float c = cos(a), s = sin(a);
    return v * c + cross(k, v) * s + k * dot(k, v) * (1.0 - c);
}
vec3 sn3(vec3 p) {
    return vec3(
        sin(p.y * 1.3 + sin(p.z * 1.7)) + sin(p.z * 2.1 + p.x),
        sin(p.z * 1.1 + sin(p.x * 1.9)) + sin(p.x * 2.3 + p.y),
        sin(p.x * 1.5 + sin(p.y * 1.3)) + sin(p.y * 1.9 + p.z)
    ) * 0.5;
}
void main() {
    float birth = in_pos.w;
    float life = max(0.02, in_col.w);
    float age = (u24 > 0.5) ? mod(u22 - birth, max(0.05, u23)) : (u22 - birth);
    if (age < 0.0 || age > life) {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        vParam0 = vec4(0.0);
        return;
    }
    float t = clamp(age / life, 0.0, 1.0);
    float k = u25;
    float expk = (k > 0.002) ? exp(-k * age) : 1.0;
    float e = (k > 0.002) ? ((1.0 - expk) / k) : age;
    vec3 emit0 = vec3(u37, u38, u39);
    vec3 axis0 = normalize(vec3(u34, u35, u36) + vec3(0.0, 0.0001, 0.0));
    vec3 d = (in_pos.xyz - emit0) + in_col.xyz * e;
    if (abs(u27) > 0.001) {
        d = rotAx(d, axis0, u27 * age);
    }
    float conv = 1.0 - u28 * t;
    vec3 p = emit0 + d * conv;
    float ge = (k > 0.002) ? ((age - e) / k) : (0.5 * age * age);
    p.y -= u26 * ge;
    float seed = in_uv.w;
    if (u31 > 0.001) {
        vec3 svec = vec3(seed * 6.28318, fract(seed * 3.71) * 6.28318, fract(seed * 7.13) * 6.28318);
        p += sn3(in_pos.xyz * u32 + svec + age * u33) * u31 * smoothstep(0.0, 0.35, t);
    }

    // Sample exact Row-1 sizeCurve(t) from the layer's 64x2 ramp via hardware VS sample2d!
    float szCurve = sampleRamp(clamp(t, 0.01, 0.99), 0.75).r;
    float sz = in_uv.z * max(0.01, szCurve);

    vec3 camR = vec3(u16, u17, u18);
    vec3 camU = vec3(u19, u20, u21);
    vec2 ax = vec2(1.0, 0.0);
    vec2 ay = vec2(0.0, 1.0);
    float sx = 1.0;
    float didStretch = 0.0;
    if (u29 > 0.0005) {
        // Exact analytical velocity: v_drag + orbit_tangent + converge_radial + gravity!
        vec3 dv = in_col.xyz * expk * conv + cross(axis0, d * conv) * u27 - d * (u28 / life);
        dv.y -= u26 * ((k > 0.002) ? ((1.0 - expk) / k) : age);
        vec2 scrV = vec2(dot(dv, camR), dot(dv, camU));
        float sp = length(scrV);
        if (sp > 0.01) {
            ax = scrV / sp;
            ay = vec2(-ax.y, ax.x);
            sx = clamp(1.0 + u29 * sp / max(sz, 0.01), 1.0, 14.0);
            didStretch = 1.0;
        }
    }
    if (didStretch < 0.5) {
        float dirSign = (fract(seed * 5.31) > 0.5) ? 1.0 : -1.0;
        float a = seed + u30 * age * dirSign;
        ax = vec2(cos(a), sin(a));
        ay = vec2(-ax.y, ax.x);
    }
    vec2 q = in_uv.xy;
    vec2 off2 = (ax * q.x * sx + ay * q.y) * sz;
    vec3 wp = p + camR * off2.x + camU * off2.y;
    gl_Position = vec4(
        u0 * wp.x + u4 * wp.y + u8  * wp.z + u12,
        u1 * wp.x + u5 * wp.y + u9  * wp.z + u13,
        u2 * wp.x + u6 * wp.y + u10 * wp.z + u14,
        u3 * wp.x + u7 * wp.y + u11 * wp.z + u15
    );
    vParam0 = vec4(in_uv.x, in_uv.y, t, seed);
}
"""

# 7. Exact VFX.LAB Sprite SDF Particle Fragment Shader (P_FS: fbmP smoke/flame + flicker + unclamped HDR!)
# Uniforms: u0=shape, u1=soft, u2=halo, u3=dissolve, u4=core, u5=intensity, u6=additive,
#           u7=shade, u8=uTime, u9=alpha, u10=flicker
PART_FS = r"""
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
float fbm3(vec2 p) {
    float s = 0.0, a = 0.5;
    for (int i = 0; i < 3; i++) {
        s += a * vn(p);
        p = p * 2.0 + vec2(0.0, 7.3);
        a *= 0.5;
    }
    return s / 0.875;
}
void main() {
    vec2 p = vParam0.xy;
    float t = vParam0.z;
    float seed = vParam0.w;
    float r = length(p);
    float d = r - 0.72;
    float a = 0.0;
    if (u0 < 0.5) {
        float rf = max(fwidth(r) * 0.8, 0.08);
        a = exp(-r * r * mix(9.0, 3.0, u1)) * (1.0 - smoothstep(max(0.62, 0.98 - rf * 2.5), 1.0, r));
        d = r - 0.45;
    } else {
        // Balanced binary dispatch across all 17 non-glow VFX.LAB sprite SDFs (max branch depth = 4!)
        if (u0 < 8.5) {
            if (u0 < 4.5) {
                if (u0 < 2.5) {
                    d = (u0 < 1.5) ? (r - 0.80) : (abs(r - 0.72) - 0.10);
                } else if (u0 < 3.5) {
                    d = (sqrt(abs(p.x)) + sqrt(abs(p.y)) - 0.92) * 0.6;
                } else {
                    float w = 0.26 * pow(clamp((p.x + 1.0) / 1.75, 0.0, 1.0), 1.4);
                    d = max(abs(p.y) - w, (p.x - 0.75) * 0.8 + abs(p.y) * 0.6 - 0.1);
                }
            } else {
                if (u0 < 6.5) {
                    if (u0 < 5.5) {
                        float nz = fbm3(p * 1.4 + vec2(seed * 17.0, -t * 0.5));
                        d = r - 0.72 + (nz - 0.5) * 0.60;
                    } else {
                        vec2 fp = vec2(p.x * (1.0 + (p.y + 1.0) * 0.6), p.y * 0.9 + 0.12);
                        float nz = fbm3(vec2(p.x * 2.0, p.y * 1.5 - t * 2.0) + vec2(seed * 9.0));
                        d = length(fp) - 0.70 + (nz - 0.5) * 0.50;
                    }
                } else if (u0 < 7.5) {
                    d = (abs(p.x) * 1.7 + abs(p.y) - 0.86) * 0.55;
                } else {
                    d = max(max(dot(p, vec2(0.9, 0.44)) - 0.34, dot(p, vec2(-0.75, 0.66)) - 0.3), -p.y * 0.9 - p.x * 0.25 - 0.5);
                }
            }
        } else {
            if (u0 < 13.5) {
                if (u0 < 10.5) {
                    d = (u0 < 9.5) ? min(max(abs(p.x) - 0.17, abs(p.y) - 0.85), max(abs(p.y) - 0.17, abs(p.x) - 0.85))
                                   : max(r - 0.86, 0.72 - length(p - vec2(0.38, 0.0)));
                } else if (u0 < 12.5) {
                    d = (u0 < 11.5) ? (max(abs(p.x), abs(p.y)) - 0.70) : -0.5;
                } else {
                    vec2 q = vec2(abs(p.x), p.y + 0.8) / 1.6;
                    float dd;
                    if (q.y + q.x > 1.0) dd = length(q - vec2(0.25, 0.75)) - 0.35355;
                    else {
                        vec2 a2 = q - vec2(0.0, 1.0);
                        vec2 b2 = q - 0.5 * max(q.x + q.y, 0.0);
                        dd = sqrt(min(dot(a2, a2), dot(b2, b2))) * sign(q.x - q.y);
                    }
                    d = dd * 1.6;
                }
            } else {
                if (u0 < 15.5) {
                    if (u0 < 14.5) {
                        d = (p.y < -0.3) ? (length(p + vec2(0.0, 0.3)) - 0.45) : max(abs(p.x) - 0.45 * (1.0 - (p.y + 0.3) / 1.15), p.y - 0.85);
                    } else {
                        vec2 q = abs(p);
                        d = max(abs(length(q - vec2(0.8)) - 0.55) - 0.11, max(q.x - 0.8, q.y - 0.8));
                    }
                } else if (u0 < 16.5) {
                    float w = 0.12 + 0.11 * clamp((p.y + 0.3) / 1.15, 0.0, 1.0);
                    d = min(max(abs(p.x) - w, abs(p.y - 0.28) - 0.58), length(p - vec2(0.0, -0.68)) - 0.17);
                } else {
                    float s2 = r * 2.4 - atan(p.y, p.x) / 6.28318;
                    d = max((abs(fract(s2) - 0.5) - 0.2) * 0.32, r - 0.88);
                }
            }
        }
        // Hardware quad-derivative pixel-exact anti-aliasing via fwidth(d)!
        float aa = max(fwidth(d) * 0.75, 0.015);
        float edgeSoft = max(u1 * 0.5 + 0.012, aa);
        a = 1.0 - smoothstep(-edgeSoft, edgeSoft, d);
    }
    float box = 1.0 - smoothstep(0.72, 1.0, max(abs(p.x), abs(p.y)));
    a = clamp(a + u2 * exp(-max(d, 0.0) * 5.0) * box * (1.0 - a) * 0.75, 0.0, 1.0);
    if (u3 > 0.01) {
        float n2 = fbm3(p * 2.2 + vec2(seed * 23.0, seed * 11.7));
        float e = u3 * t * 1.1;
        a *= smoothstep(e - 0.06, e + 0.06, n2 * 0.85 + 0.15);
    }
    vec4 g = sampleRamp(clamp(t, 0.01, 0.99), 0.25);
    vec3 col = g.rgb;
    if (u7 > 0.01) {
        float sh = smoothstep(-0.06, 0.06, dot(p, vec2(-0.45, 0.6)) + (fbm3(p * 1.8 + vec2(seed * 31.0)) - 0.5) * 0.7 + 0.12);
        col *= mix(1.0 - u7, 1.0, sh);
    }
    float caa = max(fwidth(d) * 0.75, 0.035);
    float core = 1.0 - smoothstep(-caa, caa, d + 0.38);
    col = mix(col, vec3(1.0), core * u4);
    if (u10 > 0.01) {
        a *= 1.0 - u10 * step(0.5, fract(seed * 13.0 + u8 * 17.0));
    }
    a *= g.a * u9;
    // TRUE UNCLAMPED LINEAR HDR OUTPUT into RGBA16F!
    fragColor = vec4(col * u5 * a, clamp(a * (1.0 - u6), 0.0, 1.0));
}
"""

# ============================================================================
# 4-Pass Hardware FP16 Dual-Kawase HDR Bloom + Exact COMP_FS Shoulder Tonemap
# Written directly in clean hardware-native Kyogre Shader IR (f16_lo/f16_hi/pack_f16)!
# ============================================================================

def emit_fp16_load_rgb(buf_name, x_reg, y_reg, w_reg, r_out, g_out, b_out, tmp_off, tmp_p0, tmp_p1):
    """Emit Kyogre Shader IR to load RGBA16F pixel (x,y) -> (r_out, g_out, b_out) f32."""
    return f"""            {tmp_off} = {y_reg} * {w_reg}
            {tmp_off} = {tmp_off} + {x_reg}
            {tmp_off} = {tmp_off} << 3
            {tmp_p0} = load32 {buf_name}[{tmp_off}]
            {tmp_off} = {tmp_off} + 4
            {tmp_p1} = load32 {buf_name}[{tmp_off}]
            {r_out} = f16_lo({tmp_p0})
            {g_out} = f16_hi({tmp_p0})
            {b_out} = f16_lo({tmp_p1})"""

# Pass 1: Prefilter hdr_buf (src_w x src_h RGBA16F) -> mip0 (dst_w x dst_h RGBA16F)
# Exact engine.js PRE_FS: 2x2 box average, soft-knee threshold=0.8 (knee=0.2), clamp 24.0!
BLOOM_PRE_CS = f"""
shader compute vfx_bloom_pre_cs, local=(8, 8, 1)
    buffer dst_mip @ 0
    buffer src_hdr @ 1
    uniform u_dw @ 0
    uniform u_dh @ 1
    uniform u_sw @ 2
    uniform u_sh @ 3
    v0 = global_id.x
    v1 = global_id.y
    v2 = u_dw
    v3 = u_dh
    if u32 v0 < v2 then
        if u32 v1 < v3 then
            v4 = u_sw
            v5 = u_sh
            v6 = 1
            v7 = v4 - v6
            v8 = v5 - v6
            v9 = v0 << 1
            v10 = v1 << 1
            v11 = v9 + v6
            if u32 v11 > v7 then
                v11 = v7
            end
            v12 = v10 + v6
            if u32 v12 > v8 then
                v12 = v8
            end
            // Tap 0: (2x, 2y)
{emit_fp16_load_rgb("src_hdr", "v9", "v10", "v4", "v13", "v14", "v15", "v20", "v21", "v22")}
            // Tap 1: (2x+1, 2y)
{emit_fp16_load_rgb("src_hdr", "v11", "v10", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            // Tap 2: (2x, 2y+1)
{emit_fp16_load_rgb("src_hdr", "v9", "v12", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            // Tap 3: (2x+1, 2y+1)
{emit_fp16_load_rgb("src_hdr", "v11", "v12", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            v19 = 0x3e800000
            v13 = fmul(v13, v19)
            v14 = fmul(v14, v19)
            v15 = fmul(v15, v19)
            // Soft-knee threshold: thr=0.8 (0x3f4ccccd), knee=0.2 -> soft = clamp(br-0.6, 0, 0.4)^2 / 0.8
            v16 = fmax(v13, v14)
            v16 = fmax(v16, v15)
            v17 = 0x3f19999a
            v18 = fsub(v16, v17)
            v19 = 0x00000000
            v18 = fmax(v18, v19)
            v20 = 0x3ecccccd
            v18 = fmin(v18, v20)
            v18 = fmul(v18, v18)
            v20 = 0x3fa00000
            v18 = fmul(v18, v20)
            v21 = 0x3f4ccccd
            v22 = fsub(v16, v21)
            v18 = fmax(v18, v22)
            v21 = 0x38d1b717
            v16 = fmax(v16, v21)
            v16 = frcp(v16)
            v18 = fmul(v18, v16)
            v20 = 0x41c00000
            v13 = fmul(v13, v18)
            v13 = fmin(v13, v20)
            v14 = fmul(v14, v18)
            v14 = fmin(v14, v20)
            v15 = fmul(v15, v18)
            v15 = fmin(v15, v20)
            // Store packed RGBA16F (8 bytes/pixel)
            v21 = pack_f16(v13, v14)
            v22 = pack_f16(v15, v19)
            v20 = v1 * v2
            v20 = v20 + v0
            v20 = v20 << 3
            store32 dst_mip[v20], v21
            v20 = v20 + 4
            store32 dst_mip[v20], v22
        end
    end
    end_shader
end
"""

# Pass 2: Dual-Kawase 5-tap Downsample: src (sw x sh RGBA16F) -> dst (dw x dh RGBA16F)
BLOOM_DOWN_CS = f"""
shader compute vfx_bloom_down_cs, local=(8, 8, 1)
    buffer dst_mip @ 0
    buffer src_mip @ 1
    uniform u_dw @ 0
    uniform u_dh @ 1
    uniform u_sw @ 2
    uniform u_sh @ 3
    v0 = global_id.x
    v1 = global_id.y
    v2 = u_dw
    v3 = u_dh
    if u32 v0 < v2 then
        if u32 v1 < v3 then
            v4 = u_sw
            v5 = u_sh
            v6 = 1
            v7 = v4 - v6
            v8 = v5 - v6
            v9 = v0 << 1
            v10 = v1 << 1
            if u32 v9 > v7 then
                v9 = v7
            end
            if u32 v10 > v8 then
                v10 = v8
            end
            // Center (4x weight)
{emit_fp16_load_rgb("src_mip", "v9", "v10", "v4", "v13", "v14", "v15", "v20", "v21", "v22")}
            v19 = 0x40800000
            v13 = fmul(v13, v19)
            v14 = fmul(v14, v19)
            v15 = fmul(v15, v19)
            // Clamped neighbors xm=max(0,x-1), xp=min(sw-1,x+1), ym=max(0,y-1), yp=min(sh-1,y+1)
            v23 = 0
            if u32 v9 > v6 then
                v23 = v9 - v6
            end
            v24 = v9 + v6
            if u32 v24 > v7 then
                v24 = v7
            end
            v25 = 0
            if u32 v10 > v6 then
                v25 = v10 - v6
            end
            v26 = v10 + v6
            if u32 v26 > v8 then
                v26 = v8
            end
            // 4 diagonal corners (1x weight each)
{emit_fp16_load_rgb("src_mip", "v23", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v24", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v23", "v26", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v24", "v26", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            v19 = 0x3e000000
            v13 = fmul(v13, v19)
            v14 = fmul(v14, v19)
            v15 = fmul(v15, v19)
            v19 = 0x00000000
            v21 = pack_f16(v13, v14)
            v22 = pack_f16(v15, v19)
            v20 = v1 * v2
            v20 = v20 + v0
            v20 = v20 << 3
            store32 dst_mip[v20], v21
            v20 = v20 + 4
            store32 dst_mip[v20], v22
        end
    end
    end_shader
end
"""

# Pass 3: Dual-Kawase 8-tap Tent Upsample & Accumulate: dst_mip += tent(src_mip) * 0.90
BLOOM_UP_CS = f"""
shader compute vfx_bloom_up_cs, local=(8, 8, 1)
    buffer dst_mip @ 0
    buffer src_mip @ 1
    uniform u_dw @ 0
    uniform u_dh @ 1
    uniform u_sw @ 2
    uniform u_sh @ 3
    v0 = global_id.x
    v1 = global_id.y
    v2 = u_dw
    v3 = u_dh
    if u32 v0 < v2 then
        if u32 v1 < v3 then
            v4 = u_sw
            v5 = u_sh
            v6 = 1
            v7 = v4 - v6
            v8 = v5 - v6
            v9 = v0 >> 1
            v10 = v1 >> 1
            if u32 v9 > v7 then
                v9 = v7
            end
            if u32 v10 > v8 then
                v10 = v8
            end
            // Center (4x) + 4 cardinal (2x) + 4 diagonal (1x) = / 16 (smooth 3x3 tent filter)
            v23 = 0
            if u32 v9 > v6 then
                v23 = v9 - v6
            end
            v24 = v9 + v6
            if u32 v24 > v7 then
                v24 = v7
            end
            v25 = 0
            if u32 v10 > v6 then
                v25 = v10 - v6
            end
            v26 = v10 + v6
            if u32 v26 > v8 then
                v26 = v8
            end
            // Center * 4
{emit_fp16_load_rgb("src_mip", "v9", "v10", "v4", "v13", "v14", "v15", "v20", "v21", "v22")}
            v19 = 0x40800000
            v13 = fmul(v13, v19)
            v14 = fmul(v14, v19)
            v15 = fmul(v15, v19)
            // 4 cardinals * 2
            v27 = 0x40000000
{emit_fp16_load_rgb("src_mip", "v23", "v10", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fma(v16, v27, v13)
            v14 = fma(v17, v27, v14)
            v15 = fma(v18, v27, v15)
{emit_fp16_load_rgb("src_mip", "v24", "v10", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fma(v16, v27, v13)
            v14 = fma(v17, v27, v14)
            v15 = fma(v18, v27, v15)
{emit_fp16_load_rgb("src_mip", "v9", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fma(v16, v27, v13)
            v14 = fma(v17, v27, v14)
            v15 = fma(v18, v27, v15)
{emit_fp16_load_rgb("src_mip", "v9", "v26", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fma(v16, v27, v13)
            v14 = fma(v17, v27, v14)
            v15 = fma(v18, v27, v15)
            // 4 diagonals * 1
{emit_fp16_load_rgb("src_mip", "v23", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v24", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v23", "v26", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_mip", "v24", "v26", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            // Scale by 0.90 / 16.0 = 0.05625 (0x3d666666) and accumulate onto dst_mip!
            v19 = 0x3d666666
            v13 = fmul(v13, v19)
            v14 = fmul(v14, v19)
            v15 = fmul(v15, v19)
{emit_fp16_load_rgb("dst_mip", "v0", "v1", "v2", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            v19 = 0x00000000
            v21 = pack_f16(v13, v14)
            v22 = pack_f16(v15, v19)
            v20 = v1 * v2
            v20 = v20 + v0
            v20 = v20 << 3
            store32 dst_mip[v20], v21
            v20 = v20 + 4
            store32 dst_mip[v20], v22
        end
    end
    end_shader
end
"""

# Pass 4: Exact engine.js COMP_FS Composite + Shoulder-Knee HDR Tonemapping + Vignette
# Reads hdr_buf (RGBA16F, buf1) + mip0 (W/2 x H/2 RGBA16F, buf2) -> writes swapchain XRGB8888 (buf0)!
BLOOM_COMP_CS = f"""
shader compute vfx_bloom_comp_cs, local=(8, 8, 1)
    buffer dst_fb  @ 0
    buffer src_hdr @ 1
    buffer src_blm @ 2
    uniform u_w  @ 0
    uniform u_h  @ 1
    uniform u_bw @ 2
    uniform u_bh @ 3
    v0 = global_id.x
    v1 = global_id.y
    v2 = u_w
    v3 = u_h
    if u32 v0 < v2 then
        if u32 v1 < v3 then
            // Load linear HDR scene pixel from src_hdr (RGBA16F) and composite over #0b0c13 backdrop via hdr.a!
{emit_fp16_load_rgb("src_hdr", "v0", "v1", "v2", "v10", "v11", "v12", "v20", "v21", "v22")}
            v26 = f16_hi(v22)
            v19 = 0x3f800000
            v26 = fsub(v19, v26)
            v19 = 0x00000000
            v26 = fmax(v26, v19)
            v20 = 0x3d3020c5
            v10 = fma(v26, v20, v10)
            v20 = 0x3d408312
            v11 = fma(v26, v20, v11)
            v20 = 0x3d99999a
            v12 = fma(v26, v20, v12)
            // Bilinearly sample mip0 bloom at (x*0.5, y*0.5)
            v4 = u_bw
            v5 = u_bh
            v6 = 1
            v7 = v4 - v6
            v8 = v5 - v6
            v9 = v0 >> 1
            v23 = v1 >> 1
            if u32 v9 > v7 then
                v9 = v7
            end
            if u32 v23 > v8 then
                v23 = v8
            end
            v24 = v9 + v6
            if u32 v24 > v7 then
                v24 = v7
            end
            v25 = v23 + v6
            if u32 v25 > v8 then
                v25 = v8
            end
            // 4-tap bilinear average of bloom mip0
{emit_fp16_load_rgb("src_blm", "v9", "v23", "v4", "v13", "v14", "v15", "v20", "v21", "v22")}
{emit_fp16_load_rgb("src_blm", "v24", "v23", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_blm", "v9", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
{emit_fp16_load_rgb("src_blm", "v24", "v25", "v4", "v16", "v17", "v18", "v20", "v21", "v22")}
            v13 = fadd(v13, v16)
            v14 = fadd(v14, v17)
            v15 = fadd(v15, v18)
            // bloomStrength * 0.25 = 0.90 * 0.25 = 0.225 (0x3e666666)
            v19 = 0x3e666666
            v10 = fma(v13, v19, v10)
            v11 = fma(v14, v19, v11)
            v12 = fma(v15, v19, v12)

            // Exact engine.js COMP_FS shoulder-knee HDR tonemap:
            //   m = max(c.r, max(c.g, c.b))
            //   k = 0.6; mm = m < k ? m : k + (1 - exp(-(m - k)/0.4)) * 0.4
            //   c *= mm / m; c = mix(c, vec3(mm), smoothstep(1.3, 6.0, m) * 0.7)
            v16 = fmax(v10, v11)
            v16 = fmax(v16, v12)
            v17 = 0x38d1b717
            if f32 v16 > v17 then
                v18 = 0x3f19999a
                v19 = v16
                if f32 v16 > v18 then
                    // -(m - 0.6) / 0.4 * log2(e) = (m - 0.6) * (-3.6067376 = 0xc066d4bd)
                    v20 = fsub(v16, v18)
                    v21 = 0xc066d4bd
                    v20 = fmul(v20, v21)
                    v20 = fexp2(v20)
                    v21 = 0x3f800000
                    v20 = fsub(v21, v20)
                    v22 = 0x3ecccccd
                    v19 = fma(v20, v22, v18)
                end
                v20 = frcp(v16)
                v20 = fmul(v19, v20)
                v10 = fmul(v10, v20)
                v11 = fmul(v11, v20)
                v12 = fmul(v12, v20)
                // Highlight desaturation: smoothstep(1.3, 6.0, m) * 0.7
                v21 = 0x3fa66666
                v22 = fsub(v16, v21)
                v21 = 0x3e59c4cd
                v22 = fmul(v22, v21)
                v21 = 0x00000000
                v22 = fmax(v22, v21)
                v21 = 0x3f800000
                v22 = fmin(v22, v21)
                v20 = fmul(v22, v22)
                v21 = 0x40400000
                v26 = 0xc0000000
                v26 = fma(v26, v22, v21)
                v22 = fmul(v20, v26)
                v21 = 0x3f333333
                v22 = fmul(v22, v21)
                v20 = fsub(v19, v10)
                v10 = fma(v20, v22, v10)
                v20 = fsub(v19, v11)
                v11 = fma(v20, v22, v11)
                v20 = fsub(v19, v12)
                v12 = fma(v20, v22, v12)
            end

            // Subtle LOOK_FS vignette (0.42 * dot(uv-0.5, uv-0.5) * 1.6)
            v20 = u32_to_f32(v0)
            v21 = u32_to_f32(v2)
            v21 = frcp(v21)
            v20 = fmul(v20, v21)
            v22 = 0x3f000000
            v20 = fsub(v20, v22)
            v21 = u32_to_f32(v1)
            v26 = u32_to_f32(v3)
            v26 = frcp(v26)
            v21 = fmul(v21, v26)
            v21 = fsub(v21, v22)
            v20 = fmul(v20, v20)
            v20 = fma(v21, v21, v20)
            v21 = 0xbf2c0831
            v26 = 0x3f800000
            v20 = fma(v20, v21, v26)
            v10 = fmul(v10, v20)
            v11 = fmul(v11, v20)
            v12 = fmul(v12, v20)

            // Clamp [0,1] -> pack XRGB8888 (0xff_RR_GG_BB)
            v19 = 0x00000000
            v20 = 0x3f800000
            v21 = 0x437f0000
            v22 = 0x3f000000
            v10 = fmax(v10, v19)
            v10 = fmin(v10, v20)
            v10 = fma(v10, v21, v22)
            v11 = fmax(v11, v19)
            v11 = fmin(v11, v20)
            v11 = fma(v11, v21, v22)
            v12 = fmax(v12, v19)
            v12 = fmin(v12, v20)
            v12 = fma(v12, v21, v22)
            v13 = f32_to_u32(v10)
            v14 = f32_to_u32(v11)
            v15 = f32_to_u32(v12)
            v14 = v14 << 8
            v13 = v13 << 16
            v15 = v15 | v14
            v15 = v15 | v13
            v26 = 0xff000000
            v15 = v15 | v26
            v20 = v1 * v2
            v20 = v20 + v0
            v20 = v20 << 2
            store32 dst_fb[v20], v15
        end
    end
    end_shader
end
"""


def main():
    out_path = os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "examples", "gpu", "aquarium_shaders", "vfxlab_shaders.asm",
    )
    shaders = [
        ("vfx_grid_vs", "vertex",   1, GRID_VS),
        ("vfx_grid_fs", "fragment", 1, GRID_FS),
        ("vfx_occ_vs",  "vertex",   1, OCC_VS),
        ("vfx_occ_fs",  "fragment", 1, OCC_FS),
        ("vfx_surf_vs", "vertex",   2, SURF_VS),
        ("vfx_rib_vs",  "vertex",   2, RIB_VS),
        ("vfx_surf_fs", "fragment", 2, SURF_FS),
        ("vfx_part_vs", "vertex",   1, PART_VS),
        ("vfx_part_fs", "fragment", 1, PART_FS),
    ]
    parts = ["// Auto-generated by tools/gen_vfxlab_shaders.py — Real HDR VFX.LAB 3D Shaders + 4-Pass FP16 Dual-Kawase Bloom\n"]
    names = []
    for name, stage, n_params, src in shaders:
        ir, _is3d, stats = g2k.compile_glsl_to_kyogre(src, name, stage=stage, n_params=n_params)
        print(f"  {name:18s} ({stage:8s}): ops={stats.get('vir_ops',0):4d} lines={stats.get('lines',0):4d} spills={stats.get('spills',0)}")
        parts.append(ir)
        names.append(name)

    for cs_name, cs_src in [
        ("vfx_bloom_pre_cs",  BLOOM_PRE_CS),
        ("vfx_bloom_down_cs", BLOOM_DOWN_CS),
        ("vfx_bloom_up_cs",   BLOOM_UP_CS),
        ("vfx_bloom_comp_cs", BLOOM_COMP_CS),
    ]:
        parts.append(cs_src)
        names.append(cs_name)

    parts.append("\nregion bins, align=256")
    for name in names:
        parts.append(f"align 256\n{name}_bin:\n    emit {name} as gpu.target")
    parts.append("end")
    for name in names:
        for f in ("SIZE", "INSTRLEN", "FULLREGS", "CONSTVEC4S", "BUF_CBASE", "USER_CBASE", "BRANCHSTACK", "LOCAL_X", "LOCAL_Y", "LOCAL_Z", "NUM_BUFS"):
            parts.append(f"{name}_{f} = {name}_bin.{f}")
    with open(out_path, "w") as f:
        f.write("\n".join(parts) + "\n")
    print(f"Wrote {out_path} ({len(names)} shaders)")


if __name__ == "__main__":
    main()
