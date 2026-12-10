#!/usr/bin/env python3
"""
Generate ALL 18 real VFX.LAB shaders (VS/FS + 4-pass FP16 Dual-Kawase HDR Bloom + LOOK_FS/MANGA_FS)
in clean portable Sapphire Shader IR:
  1.  vfx_grid_vs  / vfx_grid_fs       — dark studio 3D floor grid (linear HDR -> RGBA16F)
  2.  vfx_occ_vs   / vfx_occ_fs        — depth-only holdout occluder (color=(0,0,0,0) + depthWrite)
  3.  vfx_dummy_vs / vfx_dummy_fs      — 3D reference character silhouette (exact DUMMY_VS/DUMMY_FS)
  4.  vfx_text_vs  / vfx_text_fs       — inked Japanese SFX billboard cards (exact TextFX/CARD_FS)
  5.  vfx_surf_vs                      — exact M_VS mesh shader (wobble, twist, camera-facing billboard)
  6.  vfx_rib_vs                       — exact live GPU R_VS Catmull-Rom ribbon shader (live helixSpin,
                                         live animated lightning jitter, live camera-facing extrusion)
  7.  vfx_surf_fs                      — exact G_SURF (u0..u36: skew, 2nd-octave distort/tile2/scroll2,
                                         periodic fbmP/voroP, exact sigil, streaks, waves, dots, contrast,
                                         edgeW, bands, core, Row-1 visCurve dissolve, unclamped HDR!)
  8.  vfx_part_vs  / vfx_part_fs       — exact P_VS/P_FS (rotAx around emitter axis, 3D curl turbulence,
                                         velocity-aligned screen-space streak stretch, uRotRand, uHueVar,
                                         flicker, fbmP smoke/flame, unclamped HDR!)
  9.  vfx_bloom_pre_cs                 — FP16 Dual-Kawase prefilter (dynamic u_thr, clamp 24.0)
  10. vfx_bloom_down_cs                — FP16 Dual-Kawase 5-tap downsample pyramid
  11. vfx_bloom_up_cs                  — FP16 Dual-Kawase 8-tap additive tent upsample (dynamic u_rad_div16)
  12. vfx_bloom_comp_cs                — FP16 HDR composite + dynamic bloom_gain + flash + COMP_FS tonemap -> LDR
  13. vfx_look_manga_cs                — exact LOOK_FS (outline, grade, poster, halftone, duotone, impact,
                                         grain, vignette, dither) + exact MANGA_FS (focus, speed, burst, tone)
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glsl2sapphire as g2k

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
    // True colorWrite=false, depthWrite=true holdout under GPU_PASS_BLEND_PREMUL
    fragColor = vec4(0.0, 0.0, 0.0, 0.0);
}
"""

# 2b. 3D Reference Character Silhouette (exact engine.js DUMMY_VS / DUMMY_FS)
# Uniforms (VS): u0..u15 = VP (col-major, dummy at origin), u16..u18 = camPos.xyz
# Inputs   (VS): in_pos.xyz = world pos, in_col.xyz = world normal
DUMMY_VS = r"""
#version 300 es
precision highp float;
void main() {
    vec3 p = in_pos.xyz;
    vec3 N = in_col.xyz;
    vec3 V = normalize(vec3(u16, u17, u18) - p);
    gl_Position = vec4(
        u0 * p.x + u4 * p.y + u8  * p.z + u12,
        u1 * p.x + u5 * p.y + u9  * p.z + u13,
        u2 * p.x + u6 * p.y + u10 * p.z + u14,
        u3 * p.x + u7 * p.y + u11 * p.z + u15
    );
    vParam0 = vec4(N.x, N.y, N.z, 0.0);
    vParam1 = vec4(V.x, V.y, V.z, 0.0);
}
"""

DUMMY_FS = r"""
#version 300 es
precision highp float;
void main() {
    vec3 N = normalize(vParam0.xyz);
    vec3 V = normalize(vParam1.xyz);
    float f = pow(max(0.0, 1.0 - abs(dot(N, V))), 2.2);
    float l = step(0.1, dot(N, normalize(vec3(0.4, 0.8, 0.5)))) * 0.05;
    vec3 col = vec3(0.07, 0.075, 0.11) + vec3(l) + f * vec3(0.18, 0.2, 0.34);
    fragColor = vec4(col, 1.0);
}
"""

# 2c. Inked Japanese SFX Billboard Cards (exact TextFX / CARD_FS)
# Uniforms (VS):
#   u0..u15  = VP (col-major)
#   u16..u18 = centerPos.xyz (includes stepped anime shake offset)
#   u19..u21 = camR.xyz
#   u22..u24 = camU.xyz
#   u25      = worldW, u26 = worldH (includes sizeCurve(tn) * shakeScale)
#   u27      = cosRoll, u28 = sinRoll
TEXT_VS = r"""
#version 300 es
precision highp float;
void main() {
    float lx = in_pos.x * u25;
    float ly = in_pos.y * u26;
    float rx = lx * u27 - ly * u28;
    float ry = lx * u28 + ly * u27;
    vec3 wp = vec3(u16, u17, u18)
            + vec3(u19, u20, u21) * rx
            + vec3(u22, u23, u24) * ry;
    gl_Position = vec4(
        u0 * wp.x + u4 * wp.y + u8  * wp.z + u12,
        u1 * wp.x + u5 * wp.y + u9  * wp.z + u13,
        u2 * wp.x + u6 * wp.y + u10 * wp.z + u14,
        u3 * wp.x + u7 * wp.y + u11 * wp.z + u15
    );
    vParam0 = vec4(in_uv.x, in_uv.y, 0.0, 0.0);
}
"""

# Uniforms (FS): u0 = uBright, u1 = uAlpha (vis_k), u2 = uAdditive
TEXT_FS = r"""
#version 300 es
precision highp float;
void main() {
    vec4 t = sampleRamp(vParam0.x, vParam0.y);
    float a = t.a * u1;
    if (a < 0.01) {
        fragColor = vec4(0.0, 0.0, 0.0, 0.0);
    } else {
        fragColor = vec4(t.rgb * u0 * a, clamp(a * (1.0 - u2), 0.0, 1.0));
    }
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
#   u44      = uRotRand (initial random Z rotation multiplier)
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
        float rot0 = seed * 6.2831853 * u44;
        float a = rot0 + u30 * age * dirSign;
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

# 7. Exact VFX.LAB Sprite SDF Particle Fragment Shader (P_FS: fbmP smoke/flame + hueVar + flicker + unclamped HDR!)
# Uniforms: u0=shape, u1=soft, u2=halo, u3=dissolve, u4=core, u5=intensity, u6=additive,
#           u7=shade, u8=uTime, u9=alpha, u10=flicker, u11=hueVar
PART_FS = r"""
#version 300 es
precision highp float;
vec3 hueRot(vec3 c, float a) {
    vec3 k = vec3(0.57735027);
    float ca = cos(a), sa = sin(a);
    return c * ca + cross(k, c) * sa + k * dot(k, c) * (1.0 - ca);
}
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
    if (u11 > 0.001) {
        col = max(hueRot(col, (seed - 0.5) * u11 * 6.2831853), vec3(0.0));
    }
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
# Written directly in clean hardware-native Sapphire Shader IR (f16_lo/f16_hi/pack_f16)!
# ============================================================================

def emit_fp16_load_rgb(buf_name, x_reg, y_reg, w_reg, r_out, g_out, b_out, tmp_off, tmp_p0, tmp_p1):
    """Emit Sapphire Shader IR to load RGBA16F pixel (x,y) -> (r_out, g_out, b_out) f32."""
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
# Exact engine.js PRE_FS: 2x2 box average, dynamic soft-knee threshold u_thr (knee=0.2), clamp 24.0!
BLOOM_PRE_CS = f"""
shader compute vfx_bloom_pre_cs, local=(8, 8, 1)
    buffer dst_mip @ 0
    buffer src_hdr @ 1
    uniform u_dw @ 0
    uniform u_dh @ 1
    uniform u_sw @ 2
    uniform u_sh @ 3
    uniform u_thr @ 4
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
            // Soft-knee threshold: dynamic u_thr, knee=0.2 -> soft = clamp(br - u_thr + 0.2, 0, 0.4)^2 / 0.8
            v16 = fmax(v13, v14)
            v16 = fmax(v16, v15)
            v21 = u_thr
            v22 = fsub(v16, v21)
            v17 = 0x3e4ccccd
            v18 = fadd(v22, v17)
            v19 = 0x00000000
            v18 = fmax(v18, v19)
            v20 = 0x3ecccccd
            v18 = fmin(v18, v20)
            v18 = fmul(v18, v18)
            v20 = 0x3fa00000
            v18 = fmul(v18, v20)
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

# Pass 3: Dual-Kawase 8-tap Tent Upsample & Accumulate: dst_mip += tent(src_mip) * u_rad_div16
BLOOM_UP_CS = f"""
shader compute vfx_bloom_up_cs, local=(8, 8, 1)
    buffer dst_mip @ 0
    buffer src_mip @ 1
    uniform u_dw @ 0
    uniform u_dh @ 1
    uniform u_sw @ 2
    uniform u_sh @ 3
    uniform u_rad_div16 @ 4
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
            // Scale by dynamic preset.bloom_rad / 16.0 (u_rad_div16) and accumulate onto dst_mip!
            v19 = u_rad_div16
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

# Pass 4: Exact engine.js COMP_FS Composite + Dynamic Bloom + Flash + Shoulder-Knee HDR Tonemapping
# Reads hdr_buf (RGBA16F, buf1) + mip0 (W/2 x H/2 RGBA16F, buf2) + post_ubo (buf3) -> writes dst_ldr XRGB8888 (buf0)!
BLOOM_COMP_CS = f"""
shader compute vfx_bloom_comp_cs, local=(8, 8, 1)
    buffer dst_ldr  @ 0
    buffer src_hdr  @ 1
    buffer src_blm  @ 2
    buffer post_ubo @ 3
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

            // Read dynamic bloom_gain = post_ubo[0] (bloom_str * 0.26 * 0.25); skip src_blm if <= 0.0!
            v20 = 0
            v19 = load32 post_ubo[v20]
            v21 = 0x00000000
            if f32 v19 > v21 then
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
                // 4-tap bilinear sum of bloom mip0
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
                v10 = fma(v13, v19, v10)
                v11 = fma(v14, v19, v11)
                v12 = fma(v15, v19, v12)
            end

            // Add linear screen flash = post_ubo[1..3] BEFORE shoulder-knee tonemap (matching COMP_FS!)
            v20 = 4
            v13 = load32 post_ubo[v20]
            v20 = 8
            v14 = load32 post_ubo[v20]
            v20 = 12
            v15 = load32 post_ubo[v20]
            v10 = fadd(v10, v13)
            v11 = fadd(v11, v14)
            v12 = fadd(v12, v15)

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

            // Clamp [0,1] -> pack XRGB8888 (0xff_RR_GG_BB) to dst_ldr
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
            store32 dst_ldr[v20], v15
        end
    end
    end_shader
end
"""

# ============================================================================
# Pass 5: Exact LOOK_FS + MANGA_FS Post-Processing Compute Shader (GLSL -> Sapphire IR)
#   local=(8, 4, 1)
#   buf0 (dst_fb)   : output XRGB8888 (0xff_RR_GG_BB)
#   buf1 (src_ldr)  : input  XRGB8888 (0xff_RR_GG_BB) from vfx_bloom_comp_cs
#   buf2 (post_ubo) : 128-dword f32 UBO:
#     [0..3]        : bloom_gain, flash_r, flash_g, flash_b (consumed by vfx_bloom_comp_cs)
#     [4..11]       : poster, outline, halftone, sat, contrast, tint_amt, grain, vignette
#     [12..14]      : outline_r, outline_g, outline_b
#     [15..17]      : tint_a_r, tint_a_g, tint_a_b
#     [18..20]      : tint_b_r, tint_b_g, tint_b_b
#     [21]          : u_time
#     [22..30]      : imp_amt, imp_thr, imp_inv, imp_a_r..b, imp_b_r..b
#     [31]          : manga_count (f32: 0.0..4.0)
#     [32+k*20..+19]: k=0..3 manga layer params:
#                     +0:mode, +1:op, +2..4:col.rgb, +5..6:cx,cy, +7:density, +8:thick,
#                     +9:inner, +10:inner_var, +11:skip, +12:seed, +13:scroll,
#                     +14..15:cosA,sinA, +16:dot_size, +17..18:grad_a,grad_b, +19:local_t
#   uniforms: u_w @ 0 (gpu_w stride), u_h @ 1 (gpu_h), u_win_w @ 2 (visible width)
# ============================================================================

LOOK_MANGA_GLSL = r"""
#version 300 es
precision highp float;

float hash21(vec2 p) {
    return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float h1(float x, float seed) {
    return fract(sin(x * 127.1 + seed * 17.31) * 43758.5453);
}

float lum(vec3 c) {
    return dot(c, vec3(0.299, 0.587, 0.114));
}

vec3 unpackRgb(uint px) {
    float r = float((px >> 16u) & 255u) * (1.0 / 255.0);
    float g = float((px >> 8u)  & 255u) * (1.0 / 255.0);
    float b = float(px & 255u) * (1.0 / 255.0);
    return vec3(r, g, b);
}

vec3 loadLdr(uint px, uint py) {
    return unpackRgb(loadBuf1(py * u_w + px));
}

void main() {
    float resW = float(u_win_w);
    float resH = float(u_h);
    vec2 vUv = vec2((float(g_x) + 0.5) / resW, 1.0 - (float(g_y) + 0.5) / resH);
    vec2 fragCoord = vec2(float(g_x) + 0.5, float(u_h - 1u - g_y) + 0.5);

    vec3 c = loadLdr(g_x, g_y);

    // 1. Optional 4-tap +-2px max3(rgb) Outline (0 extra memory reads when uOutline <= 0.001!)
    float uOutline = loadUboF(5u);
    float ol = 0.0;
    if (uOutline > 0.001) {
        uint maxX = (u_win_w > 1u) ? (u_win_w - 1u) : 0u;
        if (maxX >= u_w && u_w > 0u) maxX = u_w - 1u;
        uint maxY = (u_h > 1u) ? (u_h - 1u) : 0u;
        uint xp = (g_x + 2u < maxX) ? (g_x + 2u) : maxX;
        uint xm = (g_x > 2u) ? (g_x - 2u) : 0u;
        uint ym = (g_y > 2u) ? (g_y - 2u) : 0u;
        uint yp = (g_y + 2u < maxY) ? (g_y + 2u) : maxY;
        vec3 a  = loadLdr(xp, g_y);
        vec3 b  = loadLdr(xm, g_y);
        vec3 c2 = loadLdr(g_x, ym);
        vec3 d  = loadLdr(g_x, yp);
        float gx = max(a.r, max(a.g, a.b)) - max(b.r, max(b.g, b.b));
        float gy = max(c2.r, max(c2.g, c2.b)) - max(d.r, max(d.g, d.b));
        ol = smoothstep(0.12, 0.4, length(vec2(gx, gy))) * uOutline;
    }

    // 2. Grade: sat, contrast, poster, 45-deg halftone, luminance duotone
    float uSat = loadUboF(7u);
    c = mix(vec3(lum(c)), c, uSat);
    float uContrast = loadUboF(8u);
    c = max((c - 0.5) * uContrast + 0.5, vec3(0.0));

    float uPoster = loadUboF(4u);
    if (uPoster > 1.5) {
        c = floor(c * uPoster + 0.5) / uPoster;
    }

    float uHalftone = loadUboF(6u);
    if (uHalftone > 0.001) {
        float sz = max(5.0, resH / 105.0);
        vec2 g = vec2(
            0.70710678 * fragCoord.x + 0.70710678 * fragCoord.y,
           -0.70710678 * fragCoord.x + 0.70710678 * fragCoord.y
        ) / sz;
        float d = length(fract(g) - 0.5);
        float l0 = clamp(lum(c), 0.0, 1.0);
        float rad = l0 * 0.64 + 0.04 * step(0.02, l0);
        float dm = 1.0 - smoothstep(rad - 0.05, rad + 0.05, d);
        vec3 full = c / max(l0, 0.001) * min(1.0, l0 * 1.6 + 0.25);
        c = mix(c, full * dm, uHalftone * step(0.02, l0));
    }

    float uTintAmt = loadUboF(9u);
    if (uTintAmt > 0.001) {
        vec3 tintA = vec3(loadUboF(15u), loadUboF(16u), loadUboF(17u));
        vec3 tintB = vec3(loadUboF(18u), loadUboF(19u), loadUboF(20u));
        c = mix(c, mix(tintA, tintB, clamp(lum(c), 0.0, 1.0)), uTintAmt);
    }

    // 3. Apply outline
    if (uOutline > 0.001) {
        vec3 outlineCol = vec3(loadUboF(12u), loadUboF(13u), loadUboF(14u));
        c = mix(c, outlineCol, ol);
    }

    // 4. Apply impact frame (high-contrast 2-tone threshold)
    float impAmt = loadUboF(22u);
    if (impAmt > 0.001) {
        float impThr = loadUboF(23u);
        float impInv = loadUboF(24u);
        vec3 impA = vec3(loadUboF(25u), loadUboF(26u), loadUboF(27u));
        vec3 impB = vec3(loadUboF(28u), loadUboF(29u), loadUboF(30u));
        float bw = smoothstep(impThr - 0.03, impThr + 0.03, lum(c));
        if (impInv > 0.5) bw = 1.0 - bw;
        c = mix(c, mix(impA, impB, bw), impAmt);
    }

    // 5. Grain, Vignette, subtle Dither
    float uGrain = loadUboF(10u);
    if (uGrain > 0.001) {
        float uTime = loadUboF(21u);
        c += (hash21(fragCoord + fract(uTime) * 91.7) - 0.5) * uGrain * 0.28;
    }

    float uVignette = loadUboF(11u);
    vec2 d2 = vUv - 0.5;
    c *= 1.0 - uVignette * dot(d2, d2) * 1.6;

    c += (hash21(fragCoord) - 0.5) / 255.0;
    c = clamp(c, vec3(0.0), vec3(1.0));

    // 6. Exact MANGA_FS overlay loop (up to 4 layers: 0=focus, 1=speed, 2=burst, 3=tone)
    float mangaCount = loadUboF(31u);
    if (mangaCount > 0.5) {
        float asp = resW / resH;
        float px = 2.0 / resH;
        for (int k = 0; k < 4; k++) {
            if (float(k) >= mangaCount) break;
            uint base = 32u + uint(k) * 20u;
            float mode = loadUboF(base + 0u);
            float op = loadUboF(base + 1u);
            if (op > 0.001) {
                float a = 0.0;
                if (mode < 0.5 || (mode > 1.5 && mode < 2.5)) {
                    // 0=focus or 2=burst
                    vec2 center = vec2(loadUboF(base + 5u), loadUboF(base + 6u));
                    vec2 p = (vUv - center) * vec2(asp, 1.0) * 2.0;
                    float density = loadUboF(base + 7u);
                    float thick = loadUboF(base + 8u);
                    float inner = loadUboF(base + 9u);
                    float r = length(p);
                    float scrollOff = (mode > 1.5) ? (loadUboF(base + 19u) * loadUboF(base + 13u)) : 0.0;
                    float kv = (atan(p.y, p.x) / 6.2831853 + 0.5) * density + scrollOff;
                    float id = floor(kv);
                    float f = abs(fract(kv) - 0.5) * 2.0;
                    float aa = density / (6.2831853 * max(r, 0.02)) * px * 1.5;
                    if (mode > 1.5) {
                        a = smoothstep(inner, inner + 0.02, r) * (1.0 - smoothstep(thick - aa, thick + aa, f));
                    } else {
                        float innerVar = loadUboF(base + 10u);
                        float skip = loadUboF(base + 11u);
                        float seed = loadUboF(base + 12u);
                        float rnd = h1(id, seed);
                        float rnd2 = h1(id * 1.7 + 3.0, seed);
                        float rnd3 = h1(id * 2.3 + 7.0, seed);
                        float st = inner * (1.0 + innerVar * (rnd * 2.0 - 1.0));
                        float tv = clamp((r - st) / max(0.05, 1.5 - st), 0.0, 1.0);
                        float lw = thick * (0.3 + 0.7 * rnd2) * tv;
                        a = step(st, r) * step(skip, rnd3) * (1.0 - smoothstep(lw - aa, lw + aa, f));
                    }
                } else if (mode < 1.5) {
                    // 1=speed
                    vec2 center = vec2(loadUboF(base + 5u), loadUboF(base + 6u));
                    vec2 p = (vUv - center) * vec2(asp, 1.0) * 2.0;
                    float cosA = loadUboF(base + 14u);
                    float sinA = loadUboF(base + 15u);
                    vec2 q = vec2(cosA * p.x + sinA * p.y, -sinA * p.x + cosA * p.y);
                    float density = loadUboF(base + 7u);
                    float thick = loadUboF(base + 8u);
                    float inner = loadUboF(base + 9u);
                    float skip = loadUboF(base + 11u);
                    float seed = loadUboF(base + 12u);
                    float scroll = loadUboF(base + 13u);
                    float localT = loadUboF(base + 19u);
                    float kv = q.y * density * 0.5;
                    float id = floor(kv);
                    float f = abs(fract(kv) - 0.5) * 2.0;
                    float aa = density * 0.5 * px * 1.5;
                    float rnd = h1(id, seed);
                    float rnd2 = h1(id * 1.7 + 3.0, seed);
                    float rnd3 = h1(id * 2.3 + 7.0, seed);
                    float seg = fract(q.x * 0.22 * (0.6 + rnd) + rnd * 7.0 - localT * scroll * (0.5 + rnd2) * 0.25);
                    float len = 0.4 + 0.5 * rnd2;
                    float lw = thick * (0.3 + 0.7 * rnd2) * sin(3.14159265 * clamp(seg / len, 0.0, 1.0));
                    a = step(seg, len) * step(skip, rnd3) * (1.0 - smoothstep(lw - aa, lw + aa, f));
                    if (inner > 0.0) {
                        a *= smoothstep(inner, inner + 0.3, abs(q.y));
                    }
                } else {
                    // 3=tone
                    float cosA = loadUboF(base + 14u);
                    float sinA = loadUboF(base + 15u);
                    float dotSize = loadUboF(base + 16u);
                    float gradA = loadUboF(base + 17u);
                    float gradB = loadUboF(base + 18u);
                    vec2 g = vec2(
                        0.70710678 * fragCoord.x + 0.70710678 * fragCoord.y,
                       -0.70710678 * fragCoord.x + 0.70710678 * fragCoord.y
                    ) / max(3.0, dotSize * resH / 95.0);
                    float d = length(fract(g) - 0.5);
                    vec2 pc = (vUv - 0.5) * vec2(asp, 1.0) * 2.0;
                    float tv = clamp((dot(pc, vec2(cosA, sinA)) * 0.5 + 0.5 - gradA) / max(0.001, gradB - gradA), 0.0, 1.0);
                    float rad = tv * 0.72;
                    a = (1.0 - smoothstep(rad - 0.06, rad + 0.06, d)) * step(0.001, tv);
                }
                if (a > 0.001) {
                    vec3 mcol = vec3(loadUboF(base + 2u), loadUboF(base + 3u), loadUboF(base + 4u));
                    c = mix(c, mcol, a * op);
                }
            }
        }
    }

    fragColor = vec4(c, 1.0);
}
"""


class _PostComputeLowerer(g2k.Lowerer):
    """Extends glsl2sapphire.Lowerer for multi-buffer compute post-processing shaders."""

    def lower_builtin(self, name, args):
        if name == 'loadBuf1':
            idx_r = self.coerce_val(args[0], 'uint').regs[0]
            off_r = self.new_reg()
            self.emit(('bop_imm', 'shl_imm', off_r, idx_r, 2))
            dst = self.new_reg()
            self.emit(('load', dst, 1, off_r))
            return g2k.Val('uint', regs=[dst])
        if name == 'loadUboF':
            idx_r = self.coerce_val(args[0], 'uint').regs[0]
            c = self.is_const(idx_r)
            if c is not None and c[0] in ('i', 'u'):
                off_r = self.const_u((c[1] & 0xFFFFFFFF) << 2)
            else:
                off_r = self.new_reg()
                self.emit(('bop_imm', 'shl_imm', off_r, idx_r, 2))
            dst = self.new_reg()
            self.emit(('load', dst, 2, off_r))
            return g2k.Val('float', regs=[dst])
        return super().lower_builtin(name, args)

    def compile(self, raw_src):
        top_gvars = []
        for d in self.decls:
            if d[0] == 'multi':
                for sub in d[1]:
                    self._reg_top(sub, top_gvars)
            else:
                self._reg_top(d, top_gvars)

        gx = self.new_reg(); self.emit(('sys', gx, 'global_id.x'))
        gy = self.new_reg(); self.emit(('sys', gy, 'global_id.y'))
        uw = self.new_reg(); self.emit(('unif', uw, 0))
        uh = self.new_reg(); self.emit(('unif', uh, 1))
        uwin = self.new_reg(); self.emit(('unif', uwin, 2))

        self.define_var('g_x', g2k.Val('uint', regs=[gx]))
        self.define_var('g_y', g2k.Val('uint', regs=[gy]))
        self.define_var('u_w', g2k.Val('uint', regs=[uw]))
        self.define_var('u_h', g2k.Val('uint', regs=[uh]))
        self.define_var('u_win_w', g2k.Val('uint', regs=[uwin]))

        frag_out = self.alloc_var('vec4')
        self.define_var('fragColor', frag_out)
        self.define_var('gl_FragColor', frag_out)

        # Bounds-guard all loads, ALU, and final store32 for edge workgroups
        self.emit(('if', 'u32', '<', gx, uw))
        self.emit(('if', 'u32', '<', gy, uh))

        for quals, tname, items in top_gvars:
            if 'uniform' in quals or 'out' in quals:
                continue
            for nm, arr, init in items:
                if init is not None:
                    v = self.lower_init(tname, arr, init)
                    if 'const' not in quals:
                        v = self.copy_val(v)
                    self.define_var(nm, v)
                else:
                    self.define_var(nm, self.alloc_var(tname, arr))

        main_fn = self.funcs['main'][-1]
        self.lower_fn_body(main_fn[4], ret_ty='void')

        # Pack clamped [0,1] RGB -> XRGB8888 (0xff_RR_GG_BB) and store to dst_fb[(gy * uw + gx) << 2]
        z = self.const_f(0.0)
        one = self.const_f(1.0)
        c255 = self.const_f(255.0)
        half_f = self.const_f(0.5)
        r_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[0], z), one), c255, half_f)
        g_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[1], z), one), c255, half_f)
        b_f = self.fma_op(self.b_op('fmin', self.b_op('fmax', frag_out.regs[2], z), one), c255, half_f)
        ri = self.u_op('f2u', r_f)
        gi = self.u_op('f2u', g_f)
        bi = self.u_op('f2u', b_f)

        t_g = self.new_reg(); self.emit(('bop_imm', 'shl_imm', t_g, gi, 8))
        t_r = self.new_reg(); self.emit(('bop_imm', 'shl_imm', t_r, ri, 16))
        px = self.b_op('or', bi, t_g)
        px = self.b_op('or', px, t_r)
        alpha = self.const_u(0xFF000000)
        px = self.b_op('or', px, alpha)

        row = self.b_op('mul', gy, uw)
        idx = self.b_op('add', row, gx)
        off = self.new_reg(); self.emit(('bop_imm', 'shl_imm', off, idx, 2))
        self.emit(('store', 0, off, px))

        self.emit(('endif',))
        self.emit(('endif',))
        return self.ops, False


def _compile_post_compute_glsl(src, shader_name, buffers, uniforms, local_x=8, local_y=4, max_vregs=96):
    """Compile a multi-buffer GLSL compute shader using glsl2sapphire frontend + VIR optimizer + allocator."""
    import heapq
    pre = g2k.preprocess_glsl(src)
    toks = g2k.tokenize(pre)
    decls = g2k.Parser(toks).parse_translation_unit()
    low = _PostComputeLowerer(decls, mode='2d', stage='compute', n_params=0)
    vir, _ = low.compile(src)
    if low.max_cf_depth > 31:
        raise ValueError(f"Control-flow nesting depth {low.max_cf_depth} exceeds portable limit 31")
    vir = g2k.fix_while_conditions(vir)
    ops = g2k.optimize_vir(vir)
    n = len(ops)

    loop_stack = []
    loop_spans = []
    for i, op in enumerate(ops):
        if op[0] == 'while_begin':
            loop_stack.append(i)
        elif op[0] == 'while_end' and loop_stack:
            loop_spans.append((loop_stack.pop(), i))

    first_def, last_use, use_cnt = {}, {}, {}
    cur_ldepth = 0
    for i, op in enumerate(ops):
        if op[0] == 'while_begin': cur_ldepth += 1
        elif op[0] == 'while_end': cur_ldepth = max(0, cur_ldepth - 1)
        w = 1 << (min(cur_ldepth, 4) * 4)
        ds, us = g2k.op_defs_uses(op)
        for r in ds:
            if r not in first_def: first_def[r] = i
            last_use[r] = max(last_use.get(r, i), i)
            use_cnt[r] = use_cnt.get(r, 0) + w
        for r in us:
            if r not in first_def: first_def[r] = 0
            last_use[r] = max(last_use.get(r, i), i)
            use_cnt[r] = use_cnt.get(r, 0) + w

    changed = True
    while changed:
        changed = False
        for ls, le in loop_spans:
            for r in list(first_def.keys()):
                s, e = first_def[r], last_use[r]
                if s <= ls and e >= ls and e < le:
                    last_use[r] = le
                    changed = True

    def_cnt_all = {}
    for op in ops:
        for d in g2k.op_defs_uses(op)[0]:
            def_cnt_all[d] = def_cnt_all.get(d, 0) + 1
    remat_imm = {op[1]: op[2] & 0xFFFFFFFF for op in ops if op[0] == 'imm' and def_cnt_all.get(op[1], 0) == 1}
    pinned_regs = set()
    for op in ops:
        if op[0] == 'while_cond':
            pinned_regs.add(op[3]); pinned_regs.add(op[4])

    intervals = sorted(((first_def[r], last_use[r], r) for r in first_def), key=lambda x: (x[0], x[1]))
    copy_hint = {}
    for op in ops:
        if op[0] == 'mov' and op[1] not in copy_hint:
            copy_hint[op[1]] = op[2]

    def spill_key(vreg, end_pos):
        return (1 if vreg in remat_imm else 0, -use_cnt.get(vreg, 0), end_pos)

    def try_alloc(max_phys):
        active = []
        free_regs = list(range(0, max_phys))
        heapq.heapify(free_regs)
        free_set = set(free_regs)
        reg_map, spilled_vregs, remat_vregs = {}, set(), set()

        def evict(vr):
            (remat_vregs if vr in remat_imm else spilled_vregs).add(vr)

        for s, e, r in intervals:
            can_reuse = (s < n and ops[s][0] in ('mov', 'uop', 'bop', 'bop_imm', 'fop_imm', 'fmamk', 'fmaak', 'cmp', 'fma', 'sel'))
            still = []
            for ae, ap, ar in active:
                if ae < s or (can_reuse and ae == s):
                    if ap not in free_set:
                        heapq.heappush(free_regs, ap)
                        free_set.add(ap)
                else:
                    still.append((ae, ap, ar))
            active = still
            if free_set:
                hs = copy_hint.get(r)
                hp = reg_map.get(hs) if hs is not None else None
                if hp is not None and hp in free_set:
                    free_set.remove(hp)
                    p = hp
                else:
                    p = heapq.heappop(free_regs)
                    while p not in free_set:
                        p = heapq.heappop(free_regs)
                    free_set.remove(p)
                reg_map[r] = p
                active.append((e, p, r))
            else:
                spillable = [x for x in active if x[2] not in pinned_regs]
                if r in pinned_regs and spillable:
                    spillable.sort(key=lambda x: spill_key(x[2], x[0]))
                    cand = spillable[-1]
                    active.remove(cand); del reg_map[cand[2]]; evict(cand[2])
                    reg_map[r] = cand[1]; active.append((e, cand[1], r))
                elif spillable:
                    spillable.sort(key=lambda x: spill_key(x[2], x[0]))
                    cand = spillable[-1]
                    if spill_key(r, e) < spill_key(cand[2], cand[0]):
                        active.remove(cand); del reg_map[cand[2]]; evict(cand[2])
                        reg_map[r] = cand[1]; active.append((e, cand[1], r))
                    else:
                        evict(r)
                else:
                    evict(r)

        spill_map, active_spills, free_spills, peak_spills = {}, [], [], 0
        for s, e, r in intervals:
            if r not in spilled_vregs:
                continue
            still_sp = []
            for se, ss in active_spills:
                if se < s: free_spills.append(ss)
                else: still_sp.append((se, ss))
            active_spills = still_sp
            slot = free_spills.pop() if free_spills else peak_spills
            if slot == peak_spills: peak_spills += 1
            spill_map[r] = slot
            active_spills.append((e, slot))
        return reg_map, spill_map, remat_vregs, peak_spills

    chosen = None
    for cand_cap in (44, 52, 60, 68, 76, 84, 92, 108, max_vregs):
        if cand_cap > max_vregs:
            continue
        rm, sm, rv, ns = try_alloc(cand_cap)
        if ns == 0 and (not rv or (max(rm.values(), default=0) + 5 <= max_vregs)):
            chosen = (rm, sm, rv, ns)
            break
    if chosen is not None:
        reg_map, spill_map, remat_vregs, n_spills = chosen
    else:
        reg_map, spill_map, remat_vregs, n_spills = try_alloc(max_vregs - 5)
    if n_spills > 0:
        raise MemoryError(f"{shader_name} spilled {n_spills} regs (simplify or raise max_vregs)")

    peak_alloc = max(reg_map.values(), default=-1) + 1
    scr_base = min(max_vregs - 4, peak_alloc)
    SCR = [scr_base, scr_base + 1, scr_base + 2, scr_base + 3]
    peak_vregs = (scr_base + 4) if remat_vregs else peak_alloc

    lines = [f"shader compute {shader_name}, local=({local_x}, {local_y}, 1)"]
    for bid, bname in enumerate(buffers):
        lines.append(f"    buffer {bname} @ {bid}")
    for uid, uname in enumerate(uniforms):
        lines.append(f"    uniform {uname} @ {uid}")

    indent = 1
    def emit_ln(txt):
        lines.append("    " * indent + txt)

    def load_src(r, scr_idx):
        if r in reg_map:
            return reg_map[r]
        pr = SCR[scr_idx]
        emit_ln(f"v{pr} = 0x{remat_imm[r]:08x}")
        return pr

    UOP_MAP = {
        'fneg': 'fneg', 'fabs': 'fabs', 'frcp': 'frcp', 'frsq': 'frsq',
        'fsqrt': 'fsqrt', 'ffloor': 'ffloor', 'fsin': 'fsin', 'fcos': 'fcos',
        'fexp2': 'fexp2', 'flog2': 'flog2', 'ffract': 'ffract',
        'u2f': 'u32_to_f32', 'f2u': 'f32_to_u32', 's2f': 's32_to_f32', 'f2s': 'f32_to_s32',
    }
    BOP_SYM = {'add': '+', 'sub': '-', 'mul': '*', 'and': '&', 'or': '|', 'xor': '^'}
    BOP_FN  = {'fadd': 'fadd', 'fsub': 'fsub', 'fmul': 'fmul', 'fmin': 'fmin', 'fmax': 'fmax'}
    IMM_SYM = {'add_imm': '+', 'shl_imm': '<<', 'shr_imm': '>>', 'and_imm': '&', 'or_imm': '|'}

    for op in ops:
        k = op[0]
        if k == 'imm':
            if op[1] in remat_vregs: continue
            emit_ln(f"v{reg_map[op[1]]} = 0x{op[2] & 0xFFFFFFFF:08x}")
        elif k == 'unif':
            emit_ln(f"v{reg_map[op[1]]} = {uniforms[op[2]]}")
        elif k == 'sys':
            emit_ln(f"v{reg_map[op[1]]} = {op[2]}")
        elif k == 'mov':
            ps = load_src(op[2], 1)
            pd = reg_map[op[1]]
            if pd != ps: emit_ln(f"v{pd} = v{ps}")
        elif k == 'uop':
            ps = load_src(op[3], 1)
            emit_ln(f"v{reg_map[op[2]]} = {UOP_MAP[op[1]]}(v{ps})")
        elif k == 'bop':
            p0, p1 = load_src(op[3], 1), load_src(op[4], 2)
            pd = reg_map[op[2]]
            if op[1] in BOP_FN: emit_ln(f"v{pd} = {BOP_FN[op[1]]}(v{p0}, v{p1})")
            else: emit_ln(f"v{pd} = v{p0} {BOP_SYM[op[1]]} v{p1}")
        elif k == 'cmp':
            p0, p1 = load_src(op[4], 1), load_src(op[5], 2)
            emit_ln(f"v{reg_map[op[3]]} = cmp {op[1]} v{p0} {op[2]} v{p1}")
        elif k == 'bop_imm':
            p0 = load_src(op[3], 1)
            emit_ln(f"v{reg_map[op[2]]} = v{p0} {IMM_SYM[op[1]]} 0x{op[4] & 0xFFFFFFFF:08x}")
        elif k == 'fop_imm':
            p0 = load_src(op[3], 1)
            pd = reg_map[op[2]]
            if op[1] == 'frsub': emit_ln(f"v{pd} = fsub(0x{op[4] & 0xFFFFFFFF:08x}, v{p0})")
            else: emit_ln(f"v{pd} = {op[1]}(v{p0}, 0x{op[4] & 0xFFFFFFFF:08x})")
        elif k == 'fma':
            p0, p1, p2 = load_src(op[2], 0), load_src(op[3], 1), load_src(op[4], 2)
            emit_ln(f"v{reg_map[op[1]]} = fma(v{p0}, v{p1}, v{p2})")
        elif k == 'fmamk':
            p0, p1 = load_src(op[2], 1), load_src(op[3], 2)
            emit_ln(f"v{reg_map[op[1]]} = fma(v{p0}, 0x{op[4] & 0xFFFFFFFF:08x}, v{p1})")
        elif k == 'fmaak':
            p0, p1 = load_src(op[2], 1), load_src(op[3], 2)
            emit_ln(f"v{reg_map[op[1]]} = fma(v{p0}, v{p1}, 0x{op[4] & 0xFFFFFFFF:08x})")
        elif k == 'sel':
            p0, p1, p2 = load_src(op[2], 0), load_src(op[3], 1), load_src(op[4], 2)
            emit_ln(f"v{reg_map[op[1]]} = sel(v{p0}, v{p1}, v{p2})")
        elif k == 'load':
            poff = load_src(op[3], 1)
            emit_ln(f"v{reg_map[op[1]]} = load32 {buffers[op[2]]}[v{poff}]")
        elif k == 'store':
            poff, pval = load_src(op[2], 1), load_src(op[3], 2)
            emit_ln(f"store32 {buffers[op[1]]}[v{poff}], v{pval}")
        elif k == 'if':
            p0, p1 = load_src(op[3], 1), load_src(op[4], 2)
            emit_ln(f"if {op[1]} v{p0} {op[2]} v{p1} then")
            indent += 1
        elif k == 'else':
            indent -= 1
            emit_ln("else")
            indent += 1
        elif k == 'endif':
            indent -= 1
            emit_ln("end")
        elif k == 'while_begin':
            pass
        elif k == 'while_cond':
            p0, p1 = load_src(op[3], 1), load_src(op[4], 2)
            emit_ln(f"while {op[1]} v{p0} {op[2]} v{p1} do")
            indent += 1
        elif k == 'while_end':
            indent -= 1
            emit_ln("end")

    emit_ln("end_shader")
    lines.append("end")
    stats = {
        'vir_ops': len(ops),
        'ir_lines': len(lines),
        'spills': n_spills,
        'vregs': peak_vregs,
        'cf_depth': low.max_cf_depth,
    }
    return '\n'.join(lines) + '\n', stats


def main():
    out_path = os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
        "examples", "gpu", "aquarium_shaders", "vfxlab_shaders.asm",
    )
    shaders = [
        ("vfx_grid_vs",  "vertex",   1, GRID_VS),
        ("vfx_grid_fs",  "fragment", 1, GRID_FS),
        ("vfx_occ_vs",   "vertex",   1, OCC_VS),
        ("vfx_occ_fs",   "fragment", 1, OCC_FS),
        ("vfx_dummy_vs", "vertex",   2, DUMMY_VS),
        ("vfx_dummy_fs", "fragment", 2, DUMMY_FS),
        ("vfx_text_vs",  "vertex",   1, TEXT_VS),
        ("vfx_text_fs",  "fragment", 1, TEXT_FS),
        ("vfx_surf_vs",  "vertex",   2, SURF_VS),
        ("vfx_rib_vs",   "vertex",   2, RIB_VS),
        ("vfx_surf_fs",  "fragment", 2, SURF_FS),
        ("vfx_part_vs",  "vertex",   1, PART_VS),
        ("vfx_part_fs",  "fragment", 1, PART_FS),
    ]
    parts = ["// Auto-generated by tools/gen_vfxlab_shaders.py — Full VFX.LAB 3D Shaders + FP16 Bloom + LOOK_FS/MANGA_FS\n"]
    names = []
    for name, stage, n_params, src in shaders:
        ir, _is3d, stats = g2k.compile_glsl_to_sapphire(src, name, stage=stage, n_params=n_params)
        print(f"  {name:18s} ({stage:8s}): ops={stats.get('vir_ops',0):4d} lines={stats.get('ir_lines',0):4d} spills={stats.get('spills',0)}")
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
        print(f"  {cs_name:18s} (compute ): hand-IR lines={len(cs_src.splitlines()):4d} spills=0")

    lm_ir, lm_stats = _compile_post_compute_glsl(
        LOOK_MANGA_GLSL,
        "vfx_look_manga_cs",
        buffers=["dst_fb", "src_ldr", "post_ubo"],
        uniforms=["u_w", "u_h", "u_win_w"],
        local_x=8,
        local_y=4,
        max_vregs=96,
    )
    print(f"  {'vfx_look_manga_cs':18s} (compute ): ops={lm_stats['vir_ops']:4d} lines={lm_stats['ir_lines']:4d} vregs={lm_stats['vregs']:3d} spills={lm_stats['spills']} cf={lm_stats['cf_depth']}")
    parts.append(lm_ir)
    names.append("vfx_look_manga_cs")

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
