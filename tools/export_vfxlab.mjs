#!/usr/bin/env node
/**
 * tools/export_vfxlab.mjs — Exports real starter presets directly from vfx.lab-main/js/presets.js
 * into a zero-dependency Sapphire assembly data module (examples/gpu/aquarium_shaders/vfxlab_data.asm):
 *   - Shared parametric 3D unit meshes (ring, disc, cylinder, sphere, dome, torus, spikes, floor grid)
 *   - Exact Catmull-Rom 3D spline ribbon strips (including multi-strand helixes & jittering bolts)
 *   - Exact deterministic particle quad buffers (Mulberry32 RNG + shape/path emission)
 *   - Exact 64x2 RGBA8 gradient + sizeCurve/visCurve ramp textures (monotone cubic spline)
 *   - Preset & Layer descriptor tables consumed directly by examples/gpu/aquarium.asm!
 */

import fs from 'fs';
import path from 'path';
import { execFileSync } from 'child_process';

const vfxlabDir = process.argv[2] || path.join(process.env.HOME, 'Downloads', 'vfx.lab-main');
const outPath = process.argv[3] || path.join('examples', 'gpu', 'aquarium_shaders', 'vfxlab_data.asm');
const atlasPath = path.join(path.dirname(outPath), 'vfxlab_text_atlas.bin');

global.window = {};
eval(fs.readFileSync(path.join(vfxlabDir, 'js', 'presets.js'), 'utf8'));
const ALL_PRESETS = window.VFX.data.PRESETS;

// Export ALL 26 starter presets from vfx.lab-main/js/presets.js!
const SELECTED = ALL_PRESETS.map(p => p.name);

const NOISE_TYPES = ['clouds', 'flames', 'cells', 'sigil', 'none', 'streaks', 'waves', 'dots', 'image'];
const GRAD_MAPS = ['life', 'noise', 'v'];
const SPRITES = ['glow', 'disc', 'ring', 'star', 'streak', 'smoke', 'flame', 'diamond', 'shard', 'cross', 'crescent', 'square', 'image', 'heart', 'drop', 'vein', 'bang', 'spiral'];
const FACES = ['camera', 'flat', 'upright'];
const EASES = ['linear', 'in', 'out', 'inOut', 'cubicOut', 'expoOut'];
const MANGA_MODES = ['focus', 'speed', 'burst', 'tone', 'impact'];

function mapEase(name) {
  const idx = EASES.indexOf(name || 'linear');
  if (idx >= 0) return idx;
  if (name === 'cubicIn' || name === 'expoIn') return 1;
  if (name === 'backOut') return 2;
  return 0;
}

const clamp = (x, a, b) => (x < a ? a : x > b ? b : x);
const lerp = (a, b, t) => a + (b - a) * t;
const TAU = Math.PI * 2;

function rng(seed) {
  let a = (Math.imul((seed | 0) + 1, 2654435761) >>> 0) || 1;
  return function () {
    a |= 0; a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const EASE = {
  linear: t => t,
  in: t => t * t,
  out: t => 1 - (1 - t) * (1 - t),
  inOut: t => (t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2),
  cubicIn: t => t * t * t,
  cubicOut: t => 1 - Math.pow(1 - t, 3),
  expoIn: t => (t <= 0 ? 0 : Math.pow(2, 10 * t - 10)),
  expoOut: t => (t >= 1 ? 1 : 1 - Math.pow(2, -10 * t)),
  backOut: t => { const c = 1.70158; return 1 + (c + 1) * Math.pow(t - 1, 3) + c * Math.pow(t - 1, 2); },
};
const ease = (name, t) => (EASE[name] || EASE.linear)(clamp(t, 0, 1));

function evalCurve(pts, t) {
  const n = pts ? pts.length : 0;
  if (!n) return 1;
  if (n === 1 || t <= pts[0].t) return pts[0].v;
  if (t >= pts[n - 1].t) return pts[n - 1].v;
  let i = 0; while (i < n - 2 && t > pts[i + 1].t) i++;
  const p0 = pts[i], p1 = pts[i + 1], h = p1.t - p0.t;
  if (h < 1e-6) return p1.v;
  const d = (p1.v - p0.v) / h;
  const dP = i > 0 ? (p0.v - pts[i - 1].v) / Math.max(1e-6, p0.t - pts[i - 1].t) : d;
  const dN = i < n - 2 ? (pts[i + 2].v - p1.v) / Math.max(1e-6, pts[i + 2].t - p1.t) : d;
  let m0 = dP * d <= 0 ? 0 : (dP + d) / 2, m1 = dN * d <= 0 ? 0 : (d + dN) / 2;
  if (i === 0) m0 = d; if (i === n - 2) m1 = d;
  if (d === 0) { m0 = 0; m1 = 0; }
  else { const a = m0 / d, b = m1 / d, s = a * a + b * b; if (s > 9) { const k = 3 / Math.sqrt(s); m0 = k * a * d; m1 = k * b * d; } }
  const x = (t - p0.t) / h, x2 = x * x, x3 = x2 * x;
  return (2 * x3 - 3 * x2 + 1) * p0.v + (x3 - 2 * x2 + x) * h * m0 + (-2 * x3 + 3 * x2) * p1.v + (x3 - x2) * h * m1;
}

function hexRGB(h) {
  h = (h || '#ffffff').replace('#', '');
  if (h.length === 3) h = h[0] + h[0] + h[1] + h[1] + h[2] + h[2];
  const n = parseInt(h, 16);
  return [((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255];
}

function evalGradient(stops, t) {
  const n = stops ? stops.length : 0;
  if (!n) return [1, 1, 1];
  if (t <= stops[0].t) return hexRGB(stops[0].c);
  if (t >= stops[n - 1].t) return hexRGB(stops[n - 1].c);
  let i = 0; while (i < n - 2 && t > stops[i + 1].t) i++;
  const a = hexRGB(stops[i].c), b = hexRGB(stops[i + 1].c);
  const f = clamp((t - stops[i].t) / Math.max(1e-6, stops[i + 1].t - stops[i].t), 0, 1);
  return [lerp(a[0], b[0], f), lerp(a[1], b[1], f), lerp(a[2], b[2], f)];
}

// 3D Vector helpers
const v3 = (x = 0, y = 0, z = 0) => [x, y, z];
const add3 = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub3 = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const mul3 = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
const dot3 = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross3 = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const len3 = a => Math.hypot(a[0], a[1], a[2]);
const norm3 = a => { const l = len3(a); return l > 1e-8 ? [a[0] / l, a[1] / l, a[2] / l] : [0, 1, 0]; };

function eulerRot(v, deg) {
  const rx = deg[0] * Math.PI / 180, ry = deg[1] * Math.PI / 180, rz = deg[2] * Math.PI / 180;
  let [x, y, z] = v;
  // Exact Three.js Euler('XYZ'): M = Rx(rx) * Ry(ry) * Rz(rz) -> apply Rz, then Ry, then Rx!
  if (rz) { const c = Math.cos(rz), s = Math.sin(rz); [x, y] = [x * c - y * s, x * s + y * c]; }
  if (ry) { const c = Math.cos(ry), s = Math.sin(ry); [x, z] = [x * c + z * s, -x * s + z * c]; }
  if (rx) { const c = Math.cos(rx), s = Math.sin(rx); [y, z] = [y * c - z * s, y * s + z * c]; }
  return [x, y, z];
}

// Quaternion helpers matching Three.js setFromUnitVectors(UP, Tn) * setFromEulerXYZ(rot) -> EulerXYZ deg!
function quatFromUnitVectors(a, b) {
  let r = dot3(a, b) + 1;
  let q;
  if (r < 1e-6) {
    r = 0;
    q = Math.abs(a[0]) > Math.abs(a[2]) ? [-a[1], a[0], 0, r] : [0, -a[2], a[1], r];
  } else {
    const c = cross3(a, b);
    q = [c[0], c[1], c[2], r];
  }
  const l = Math.hypot(q[0], q[1], q[2], q[3]) || 1;
  return [q[0] / l, q[1] / l, q[2] / l, q[3] / l];
}
function quatFromEulerXYZ(deg) {
  const hx = deg[0] * Math.PI / 360, hy = deg[1] * Math.PI / 360, hz = deg[2] * Math.PI / 360;
  const cx = Math.cos(hx), sx = Math.sin(hx), cy = Math.cos(hy), sy = Math.sin(hy), cz = Math.cos(hz), sz = Math.sin(hz);
  return [
    sx * cy * cz + cx * sy * sz,
    cx * sy * cz - sx * cy * sz,
    cx * cy * sz + sx * sy * cz,
    cx * cy * cz - sx * sy * sz,
  ];
}
function quatMul(a, b) {
  return [
    a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
    a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
    a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
    a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
  ];
}
function quatToEulerXYZDeg(q) {
  const [x, y, z, w] = q;
  // Rotation matrix elements matching Three.js Matrix4.makeRotationFromQuaternion + Euler.setFromRotationMatrix('XYZ')
  const m11 = 1 - 2 * (y * y + z * z), m12 = 2 * (x * y - z * w), m13 = 2 * (x * z + y * w);
  const m22 = 1 - 2 * (x * x + z * z), m23 = 2 * (y * z - x * w);
  const m32 = 2 * (y * z + x * w), m33 = 1 - 2 * (x * x + y * y);
  const ry = Math.asin(clamp(m13, -1, 1));
  let rx, rz;
  if (Math.abs(m13) < 0.9999999) {
    rx = Math.atan2(-m23, m33);
    rz = Math.atan2(-m12, m11);
  } else {
    rx = Math.atan2(m32, m22);
    rz = 0;
  }
  const R2D = 180 / Math.PI;
  return [rx * R2D, ry * R2D, rz * R2D];
}

// Catmull-Rom centripetal spline sampler (matches Three.js CatmullRomCurve3!)
function buildPath(pObj) {
  const raw = pObj.points.map(p => [p[0], p[1], p[2]]);
  const closed = !!pObj.closed && raw.length > 2;
  const n = raw.length;
  function catmull(t) {
    const segs = closed ? n : n - 1;
    const u = clamp(t, 0, 1) * segs;
    let i = Math.floor(u);
    if (i >= segs) i = segs - 1;
    const f = u - i;
    const at = k => closed ? raw[((k % n) + n) % n] : raw[clamp(k, 0, n - 1)];
    const p0 = at(i - 1), p1 = at(i), p2 = at(i + 1), p3 = at(i + 2);
    const f2 = f * f, f3 = f2 * f;
    const out = [0, 0, 0];
    for (let c = 0; c < 3; c++) {
      out[c] = 0.5 * ((2 * p1[c]) + (-p0[c] + p2[c]) * f + (2 * p0[c] - 5 * p1[c] + 4 * p2[c] - p3[c]) * f2 + (-p0[c] + 3 * p1[c] - 3 * p2[c] + p3[c]) * f3);
    }
    return out;
  }
  const N = 64;
  const pts = [], T = [], Nor = [], B = [];
  for (let i = 0; i < N; i++) pts.push(catmull(i / (N - 1)));
  for (let i = 0; i < N; i++) {
    const a = closed ? (i - 1 + N - 1) % (N - 1) : Math.max(0, i - 1);
    const b = closed ? (i + 1) % (N - 1) : Math.min(N - 1, i + 1);
    T.push(norm3(sub3(pts[b], pts[a])));
  }
  // Parallel transport frames (Bishop frame, matches engine.js PathData!)
  let ref = Math.abs(T[0][1]) > 0.9 ? [1, 0, 0] : [0, 1, 0];
  Nor.push(norm3(sub3(ref, mul3(T[0], dot3(ref, T[0])))));
  for (let i = 1; i < N; i++) {
    const prevN = Nor[i - 1];
    const proj = sub3(prevN, mul3(T[i], dot3(prevN, T[i])));
    Nor.push(len3(proj) > 1e-6 ? norm3(proj) : prevN);
  }
  for (let i = 0; i < N; i++) B.push(norm3(cross3(T[i], Nor[i])));
  return {
    closed,
    sample(u) {
      const uu = closed ? ((u % 1) + 1) % 1 : clamp(u, 0, 1);
      const x = uu * (N - 1), i0 = Math.min(N - 2, Math.floor(x)), f = x - i0;
      const P = [0, 1, 2].map(c => lerp(pts[i0][c], pts[i0 + 1][c], f));
      const Tn = norm3([0, 1, 2].map(c => lerp(T[i0][c], T[i0 + 1][c], f)));
      const Nn = norm3([0, 1, 2].map(c => lerp(Nor[i0][c], Nor[i0 + 1][c], f)));
      const Bn = norm3(cross3(Tn, Nn));
      return { P, T: Tn, N: Nn, B: Bn };
    },
  };
}

// Bake 64x2 RGBA8 ramp texture (512 bytes, exact makeRamp/bakeRamp from engine.js!)
function bakeRamp64x2(layer) {
  const W = 64;
  const buf = new Uint8Array(W * 2 * 4);
  const g = (layer.grad || []).slice().sort((a, b) => a.t - b.t);
  for (let i = 0; i < W; i++) {
    const t = i / (W - 1);
    const c = evalGradient(g, t);
    buf[i * 4 + 0] = Math.round(clamp(c[0], 0, 1) * 255);
    buf[i * 4 + 1] = Math.round(clamp(c[1], 0, 1) * 255);
    buf[i * 4 + 2] = Math.round(clamp(c[2], 0, 1) * 255);
    buf[i * 4 + 3] = Math.round(clamp(evalCurve(layer.alphaCurve, t), 0, 1) * 255);
    const o = (W + i) * 4;
    buf[o + 0] = Math.round(clamp(evalCurve(layer.sizeCurve, t), 0, 1) * 255);
    buf[o + 1] = Math.round(clamp(evalCurve(layer.visCurve, t), 0, 1) * 255);
    buf[o + 2] = 0;
    buf[o + 3] = 255;
  }
  return buf;
}

// Vertex format: 12 f32 (48 bytes): pos.xyzw, col/nor.xyzw, uv.xyzw
function makeSurfGeo(fn, su, sv) {
  const verts = [], idxs = [], e = 1e-3;
  for (let j = 0; j <= sv; j++) {
    for (let i = 0; i <= su; i++) {
      const u = i / su, v = j / sv;
      const v0 = Math.max(0, v - e), v1 = Math.min(1, v + e);
      const p = fn(u, v);
      const du = sub3(fn(u + e, v), fn(u - e, v));
      const dv = sub3(fn(u, v1), fn(u, v0));
      let n = cross3(du, dv);
      if (len3(n) < 1e-7) n = len3(p) > 1e-5 ? norm3(p) : [0, 1, 0];
      else n = norm3(n);
      verts.push(p[0], p[1], p[2], 1.0, n[0], n[1], n[2], 0.0, u, v, 0.0, 0.0);
    }
  }
  for (let j = 0; j < sv; j++) {
    for (let i = 0; i < su; i++) {
      const k = j * (su + 1) + i;
      idxs.push(k, k + 1, k + su + 1, k + 1, k + su + 2, k + su + 1);
    }
  }
  return { verts, idxs };
}

function makeSpikesGeo(count, inner, seed, flat) {
  const R = rng(seed * 31 + 7);
  const verts = [], idxs = [];
  let vi = 0;
  for (let k = 0; k < count; k++) {
    let d;
    if (flat) {
      const a = (k + R() * 0.8) / count * TAU;
      d = [Math.cos(a), 0, Math.sin(a)];
    } else {
      const z = R() * 2 - 1, ph = R() * TAU, s = Math.sqrt(Math.max(0, 1 - z * z));
      d = [s * Math.cos(ph), z, s * Math.sin(ph)];
    }
    const len = lerp(0.45, 1.0, R()), w = lerp(0.025, 0.075, R()), ux = R();
    const up = Math.abs(d[1]) > 0.9 ? [1, 0, 0] : [0, 1, 0];
    const s1 = norm3(cross3(d, up)), s2 = norm3(cross3(d, s1));
    const planes = flat ? [s1, [0, 1, 0]] : [s1, s2];
    for (const s of planes) {
      const b = mul3(d, inner), tip = mul3(d, inner + len * (1 - inner));
      const p0 = sub3(b, mul3(s, w)), p1 = add3(b, mul3(s, w));
      verts.push(p0[0], p0[1], p0[2], 1.0, d[0], d[1], d[2], 0.0, ux, 0.0, 0.0, 0.0);
      verts.push(p1[0], p1[1], p1[2], 1.0, d[0], d[1], d[2], 0.0, ux, 0.0, 0.0, 0.0);
      verts.push(tip[0], tip[1], tip[2], 1.0, d[0], d[1], d[2], 0.0, ux, 1.0, 0.0, 0.0);
      idxs.push(vi, vi + 1, vi + 2);
      vi += 3;
    }
  }
  return { verts, idxs };
}

function buildPrimMesh(l) {
  const inner = clamp(l.inner ?? 0.78, 0, 0.99), tp = l.taper ?? 1.0;
  switch (l.prim) {
    case 'disc': return makeSurfGeo((u, v) => [Math.cos(u * TAU) * v, 0, Math.sin(u * TAU) * v], 72, 12);
    case 'cylinder': return makeSurfGeo((u, v) => { const r = lerp(1, tp, v); return [Math.cos(u * TAU) * r, v, Math.sin(u * TAU) * r]; }, 40, 14);
    case 'sphere': return makeSurfGeo((u, v) => { const s = Math.sin(v * Math.PI); return [Math.cos(u * TAU) * s, -Math.cos(v * Math.PI), Math.sin(u * TAU) * s]; }, 28, 12);
    case 'dome': return makeSurfGeo((u, v) => { const c = Math.cos(v * Math.PI * 0.5); return [Math.cos(u * TAU) * c, Math.sin(v * Math.PI * 0.5), Math.sin(u * TAU) * c]; }, 28, 8);
    case 'torus': { const tr = Math.max(0.01, inner * 0.5); return makeSurfGeo((u, v) => { const r = 1 + tr * Math.cos(v * TAU); return [Math.cos(u * TAU) * r, tr * Math.sin(v * TAU), Math.sin(u * TAU) * r]; }, 40, 10); }
    case 'spikes': return makeSpikesGeo(clamp(Math.round(l.spikes || 28), 3, 56), inner * 0.9, l.seed | 0, false);
    case 'burst': return makeSpikesGeo(clamp(Math.round(l.spikes || 28), 3, 56), inner * 0.9, l.seed | 0, true);
    default: return makeSurfGeo((u, v) => { const r = lerp(inner, 1, v); return [Math.cos(u * TAU) * r, 0, Math.sin(u * TAU) * r]; }, 72, 6);
  }
}

// Bake raw Catmull-Rom path frame (P, Tn, Nn) per ribbon segment & strand for 100% LIVE GPU R_VS extrusion!
// Vertex format (48B):
//   in_pos = (P.x, P.y, P.z, un)
//   in_col = (Tn.x, Tn.y, Tn.z, strand_idx)
//   in_uv  = (Nn.x, Nn.y, Nn.z, side_sign: -1 or +1)
function buildRibbonMesh(l, pathMap) {
  const pd = l.pathId ? pathMap.get(l.pathId) : null;
  if (!pd) return null;
  const segs = 56;
  const strands = clamp(Math.round(l.strands || 1), 1, 6);
  const from = Math.min(l.pathFrom ?? 0, l.pathTo ?? 1);
  const to = Math.max(l.pathFrom ?? 0, l.pathTo ?? 1);
  const off = l.pos || [0, 0, 0];
  const verts = [], idxs = [];
  let baseV = 0;

  for (let st = 0; st < strands; st++) {
    for (let i = 0; i <= segs; i++) {
      const un = i / segs;
      const u = lerp(from, to, un);
      const fr = pd.sample(u);
      const P = add3(fr.P, off);
      verts.push(P[0], P[1], P[2], un, fr.T[0], fr.T[1], fr.T[2], st, fr.N[0], fr.N[1], fr.N[2], -1.0);
      verts.push(P[0], P[1], P[2], un, fr.T[0], fr.T[1], fr.T[2], st, fr.N[0], fr.N[1], fr.N[2],  1.0);
    }
    for (let i = 0; i < segs; i++) {
      const k = baseV + i * 2;
      idxs.push(k, k + 1, k + 2, k + 1, k + 3, k + 2);
    }
    baseV += (segs + 1) * 2;
  }
  return { verts, idxs };
}

// Bake deterministic particle quad buffer (exact engine.js ParticleFX.sync!)
function buildParticleMesh(l, pathMap) {
  const pd = l.pathId ? pathMap.get(l.pathId) : null;
  const rawCount = l.count ?? 100;
  const n = rawCount <= 20 ? Math.max(1, Math.round(rawCount)) : clamp(Math.round(rawCount * 0.85), 20, 320);
  const R = rng((l.seed | 0) * 7919 + 13);
  const dir = norm3(l.dir || [0, 1, 0]);
  let e1 = Math.abs(dir[0]) > 0.9 ? [0, 0, 1] : [1, 0, 0];
  e1 = norm3(sub3(e1, mul3(dir, dot3(e1, dir))));
  const e2 = cross3(dir, e1);
  const cosMax = Math.cos(clamp(l.spread ?? 25, 0, 180) * Math.PI / 180);
  const burst = l.emit === 'burst', dur = Math.max(1e-4, l.dur || 1), inner = 1 - clamp(l.thickness ?? 1, 0, 1);
  const off = l.pos || [0, 0, 0];
  const verts = [], idxs = [];
  const corners = [[-1, -1], [1, -1], [1, 1], [-1, 1]];

  for (let i = 0; i < n; i++) {
    const birth = burst ? R() * (l.burstSpread || 0) : ((i + R()) / n) * dur;
    const life = Math.max(0.04, lerp(l.life[0], l.life[1], R()));
    let P = [0, 0, 0], Tn = [0, 1, 0], Nn = [1, 0, 0], Bn = [0, 0, 1];
    if (pd) {
      const uu = l.emitMode === 'along' ? lerp(l.pathFrom ?? 0, l.pathTo ?? 1, R()) : lerp(l.pathFrom ?? 0, l.pathTo ?? 1, ease(l.pathEase, birth / dur));
      const fr = pd.sample(uu);
      P = fr.P; Tn = fr.T; Nn = fr.N; Bn = fr.B;
    }
    const r1 = R(), r2 = R(), r3 = R();
    let L = [0, 0, 0];
    if (l.shape === 'sphere') {
      const z = r1 * 2 - 1, ph = r2 * TAU, s = Math.sqrt(Math.max(0, 1 - z * z)), rr = Math.cbrt(lerp(inner ** 3, 1, r3));
      L = [s * Math.cos(ph) * rr, z * rr, s * Math.sin(ph) * rr];
    } else if (l.shape === 'ring') {
      const ph = r1 * TAU, rr = Math.sqrt(lerp(inner * inner, 1, r2));
      L = [Math.cos(ph) * rr, 0, Math.sin(ph) * rr];
    } else if (l.shape === 'box') {
      L = [r1 * 2 - 1, r2 * 2 - 1, r3 * 2 - 1];
    }
    const sc = l.shapeScale || [1, 1, 1], rad = l.radius || 0.3;
    L = [L[0] * rad * sc[0], L[1] * rad * sc[1], L[2] * rad * sc[2]];
    let O = len3(L) > 1e-6 ? norm3(L) : (() => { const z = R() * 2 - 1, ph = R() * TAU, s = Math.sqrt(Math.max(0, 1 - z * z)); return [s * Math.cos(ph), z, s * Math.sin(ph)]; })();
    const ct = lerp(cosMax, 1, R()), st = Math.sqrt(Math.max(0, 1 - ct * ct)), ph2 = R() * TAU;
    const D = add3(mul3(dir, ct), add3(mul3(e1, st * Math.cos(ph2)), mul3(e2, st * Math.sin(ph2))));
    let V = add3(mul3(O, lerp(l.radial[0], l.radial[1], R())), mul3(D, lerp(l.speed[0], l.speed[1], R())));
    L = eulerRot(L, l.rot || [0, 0, 0]);
    V = eulerRot(V, l.rot || [0, 0, 0]);
    if (pd && l.alignPath) {
      L = add3(mul3(Nn, L[0]), add3(mul3(Tn, L[1]), mul3(Bn, L[2])));
      V = add3(mul3(Nn, V[0]), add3(mul3(Tn, V[1]), mul3(Bn, V[2])));
    }
    const px = P[0] + L[0] + off[0], py = P[1] + L[1] + off[1], pz = P[2] + L[2] + off[2];
    const sz = lerp(l.size[0], l.size[1], R());
    // Store raw independent seed in [0, 1); PART_VS multiplies by uRotRand * TAU so rotRand=0 never zeroes seed!
    const seedRaw = R();
    const base = i * 4;
    for (const [qx, qy] of corners) {
      // in_pos = (pos.xyz, birth), in_col = (vel.xyz, life), in_uv = (qx, qy, sz, seedRaw)
      verts.push(px, py, pz, birth, V[0], V[1], V[2], life, qx, qy, sz, seedRaw);
    }
    idxs.push(base, base + 1, base + 2, base, base + 2, base + 3);
  }
  return { verts, idxs };
}

// Build exact 28x20 LatheGeometry reference dummy figure (matches engine.js:950-951!)
function buildDummyMesh() {
  const su = 28, sv = 20;
  const profileR = v => Math.sin(Math.min(1, v * 3) * Math.PI / 2) * 0.32 * (v > 0.78 ? Math.cos((v - 0.78) / 0.22 * Math.PI / 2) * 0.9 + 0.02 : 1);
  const profileY = v => v * 1.75;
  const verts = [], idxs = [];
  const e = 1e-3;
  for (let j = 0; j <= sv; j++) {
    const v = j / sv;
    const r = profileR(v);
    const y = profileY(v);
    const v0 = Math.max(0, v - e), v1 = Math.min(1, v + e);
    const dr = (profileR(v1) - profileR(v0)) / (v1 - v0);
    const dy = (profileY(v1) - profileY(v0)) / (v1 - v0);
    const nl = Math.hypot(dy, dr) || 1;
    const nr = dy / nl, ny = -dr / nl;
    for (let i = 0; i <= su; i++) {
      const u = i / su;
      const phi = u * TAU;
      const sp = Math.sin(phi), cp = Math.cos(phi);
      verts.push(sp * r, y, cp * r, 1.0, sp * nr, ny, cp * nr, 0.0, u, v, 0.0, 0.0);
    }
  }
  for (let j = 0; j < sv; j++) {
    for (let i = 0; i < su; i++) {
      const k = j * (su + 1) + i;
      idxs.push(k, k + 1, k + su + 1, k + 1, k + su + 2, k + su + 1);
    }
  }
  return { verts, idxs };
}

// Shared unit billboard quad for kind=4 TextFX cards (UV.y=0 at top +0.5, UV.y=1 at bottom -0.5 for sample2d)
function buildTextQuad() {
  const verts = [
    -0.5, -0.5, 0.0, 0.0,   0.0, 0.0, 1.0, 0.0,   0.0, 1.0, 0.0, 0.0,
     0.5, -0.5, 0.0, 0.0,   0.0, 0.0, 1.0, 0.0,   1.0, 1.0, 0.0, 0.0,
     0.5,  0.5, 0.0, 0.0,   0.0, 0.0, 1.0, 0.0,   1.0, 0.0, 0.0, 0.0,
    -0.5,  0.5, 0.0, 0.0,   0.0, 0.0, 1.0, 0.0,   0.0, 0.0, 0.0, 0.0,
  ];
  const idxs = [0, 1, 2, 0, 2, 3];
  return { verts, idxs };
}

// Bake all unique 128x128 straight-alpha RGBA8 SFX text cards via inline Python Cairo + PangoCairo
const TEXT_CARD_W = 128;
const TEXT_CARD_H = 128;

function bakeTextAtlas(cards, outBinPath) {
  if (cards.length === 0) {
    fs.mkdirSync(path.dirname(outBinPath), { recursive: true });
    fs.writeFileSync(outBinPath, Buffer.alloc(0));
    return [];
  }
  const pyScript = `
import sys, json, math, cairo, gi
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Pango, PangoCairo

payload = json.loads(sys.stdin.read())
cards = payload["cards"]
CW = payload["w"]
CH = payload["h"]
out_path = payload["outPath"]

FS = 150.0
font_desc = Pango.FontDescription("Noto Sans CJK JP Black 150px")
fo = cairo.FontOptions()
fo.set_hint_style(cairo.HINT_STYLE_NONE)
fo.set_hint_metrics(cairo.HINT_METRICS_OFF)
fo.set_antialias(cairo.ANTIALIAS_BEST)

def draw_glyphs(ctx, chars, layouts, metrics, adv, W, H, card, pad):
    sk = math.tan(card["skew"] * math.pi / 180.0)
    tf = card["tf"]
    vertical = card["vertical"]
    stroke_w = card["strokeW"]
    fill_rgb = card["fill"]
    stroke_rgb = card["stroke"]

    ctx.set_font_options(fo)
    ctx.set_line_join(cairo.LINE_JOIN_ROUND)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.set_miter_limit(2.0)

    for p_idx in range(2):
        if p_idx == 0 and not (stroke_w > 0.0):
            continue
        cur = pad
        for i, ch in enumerate(chars):
            c = cur + adv[i] * 0.5
            cur += adv[i]
            cx = W * 0.5 if vertical else c
            cy = c if vertical else H * 0.5
            rot, sc, dy = tf[i]
            lx, ly, lw, lh = metrics[i]

            ctx.save()
            ctx.translate(cx, cy)
            ctx.rotate(rot)
            ctx.scale(sc, sc)
            ctx.transform(cairo.Matrix(1.0, 0.0, -sk, 1.0, 0.0, 0.0))
            ctx.translate(0.0, dy * FS)
            ctx.translate(-(lx + lw * 0.5), -(ly + lh * 0.5))
            ctx.new_path()
            PangoCairo.layout_path(ctx, layouts[i])
            if p_idx == 0:
                ctx.set_line_width(stroke_w * FS * 2.0)
                ctx.set_source_rgb(stroke_rgb[0], stroke_rgb[1], stroke_rgb[2])
                ctx.stroke()
            else:
                ctx.set_source_rgb(fill_rgb[0], fill_rgb[1], fill_rgb[2])
                ctx.fill()
            ctx.restore()

# Scratch surface for glyph measurement
meas_surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, 8, 8)
meas_ctx = cairo.Context(meas_surf)
meas_ctx.set_font_options(fo)

atlas_chunks = []
results = []

for card in cards:
    chars = list(card["text"])
    if not chars:
        chars = [" "]
    layouts = []
    metrics = []
    ws = []
    for ch in chars:
        lo = PangoCairo.create_layout(meas_ctx)
        lo.set_font_description(font_desc)
        lo.set_text(ch, -1)
        ink, log = lo.get_extents()
        sc_p = float(Pango.SCALE)
        # Use ink extents for tight visual centering, logical width for advance (matching Canvas2D measureText)
        ix, iy, iw, ih = ink.x / sc_p, ink.y / sc_p, ink.width / sc_p, ink.height / sc_p
        lx, ly, lw, lh = log.x / sc_p, log.y / sc_p, log.width / sc_p, log.height / sc_p
        if iw > 0.0 and ih > 0.0:
            metrics.append((ix, iy, iw, ih))
        else:
            metrics.append((lx, ly, lw, lh))
        ws.append(max(FS * 0.3, lw))
        layouts.append(lo)

    sp = 1.0 + card["spacing"]
    pad = FS * (0.4 + card["strokeW"] + card["chaos"] * 0.35 + 0.25)
    col_w = max([FS * 0.6] + ws)
    adv = [FS * 0.98 * sp for _ in chars] if card["vertical"] else [w * sp for w in ws]
    total = sum(adv)
    W = (col_w if card["vertical"] else total) + pad * 2.0
    H = (total if card["vertical"] else FS * 1.1) + pad * 2.0

    # Pass 1: Measure exact ink bounding box on high-res in-memory canvas
    hi_w = max(16, int(math.ceil(W)))
    hi_h = max(16, int(math.ceil(H)))
    hi_surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, hi_w, hi_h)
    hi_ctx = cairo.Context(hi_surf)
    draw_glyphs(hi_ctx, chars, layouts, metrics, adv, W, H, card, pad)
    hi_surf.flush()
    hi_buf = memoryview(hi_surf.get_data())

    min_x, min_y, max_x, max_y = hi_w, hi_h, -1, -1
    stride = hi_surf.get_stride()
    for y in range(hi_h):
        row_off = y * stride
        for x in range(hi_w):
            if hi_buf[row_off + x * 4 + 3] > 2:
                if x < min_x: min_x = x
                if x > max_x: max_x = x
                if y < min_y: min_y = y
                if y > max_y: max_y = y

    if max_x < min_x or max_y < min_y:
        min_x, min_y, max_x, max_y = 0, 0, hi_w - 1, hi_h - 1

    ink_w = float(max_x - min_x + 1)
    ink_h = float(max_y - min_y + 1)
    # Add ~4% transparent border on each side (>= 4px in 128x128) for clean linear sampling
    pad_x = max(6.0, ink_w * 0.05)
    pad_y = max(6.0, ink_h * 0.05)
    bw = ink_w + pad_x * 2.0
    bh = ink_h + pad_y * 2.0

    # Pass 2: Render crisp vectors fitted into exact CW x CH card
    card_surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, CW, CH)
    card_ctx = cairo.Context(card_surf)
    card_ctx.scale(CW / bw, CH / bh)
    card_ctx.translate(-(min_x - pad_x), -(min_y - pad_y))
    draw_glyphs(card_ctx, chars, layouts, metrics, adv, W, H, card, pad)
    card_surf.flush()

    # Convert Cairo native little-endian premultiplied BGRA -> straight-alpha RGBA8
    raw = bytes(card_surf.get_data())
    rgba = bytearray(CW * CH * 4)
    nz_px = 0
    bx0, by0, bx1, by1 = CW, CH, -1, -1
    for y in range(CH):
        for x in range(CW):
            off = (y * CW + x) * 4
            b = raw[off]
            g = raw[off + 1]
            r = raw[off + 2]
            a = raw[off + 3]
            if a > 0:
                nz_px += 1
                if x < bx0: bx0 = x
                if x > bx1: bx1 = x
                if y < by0: by0 = y
                if y > by1: by1 = y
                if a == 255:
                    rgba[off] = r
                    rgba[off + 1] = g
                    rgba[off + 2] = b
                    rgba[off + 3] = 255
                else:
                    rr = (r * 255 + (a >> 1)) // a
                    gg = (g * 255 + (a >> 1)) // a
                    bb = (b * 255 + (a >> 1)) // a
                    rgba[off] = 255 if rr > 255 else rr
                    rgba[off + 1] = 255 if gg > 255 else gg
                    rgba[off + 2] = 255 if bb > 255 else bb
                    rgba[off + 3] = a
    atlas_chunks.append(bytes(rgba))
    results.append({
        "aw": bw / FS,
        "ah": bh / FS,
        "nzPx": nz_px,
        "bbox": [bx0, by0, bx1, by1],
    })

with open(out_path, "wb") as f:
    for ch in atlas_chunks:
        f.write(ch)

sys.stdout.write(json.dumps(results))
`;
  fs.mkdirSync(path.dirname(outBinPath), { recursive: true });
  const stdout = execFileSync('python3', ['-c', pyScript], {
    input: JSON.stringify({ cards, w: TEXT_CARD_W, h: TEXT_CARD_H, outPath: outBinPath }),
    encoding: 'utf8',
    maxBuffer: 16 * 1024 * 1024,
  });
  return JSON.parse(stdout);
}

// Build dark studio floor grid mesh (20 lines x 20 lines as thin quads on y=0)
function buildFloorGrid() {
  const verts = [], idxs = [];
  let vi = 0;
  const N = 8, halfW = 0.018, span = 8.0;
  for (let i = -N; i <= N; i++) {
    const c = i * 1.0;
    const bright = (i === 0) ? 0.24 : 0.10;
    // Line along X
    verts.push(-span, 0, c - halfW, 1, 0, 1, 0, bright, 0, 0, 0, 0);
    verts.push( span, 0, c - halfW, 1, 0, 1, 0, bright, 1, 0, 0, 0);
    verts.push( span, 0, c + halfW, 1, 0, 1, 0, bright, 1, 1, 0, 0);
    verts.push(-span, 0, c + halfW, 1, 0, 1, 0, bright, 0, 1, 0, 0);
    idxs.push(vi, vi + 1, vi + 2, vi, vi + 2, vi + 3); vi += 4;
    // Line along Z
    verts.push(c - halfW, 0, -span, 1, 0, 1, 0, bright, 0, 0, 0, 0);
    verts.push(c + halfW, 0, -span, 1, 0, 1, 0, bright, 1, 0, 0, 0);
    verts.push(c + halfW, 0,  span, 1, 0, 1, 0, bright, 1, 1, 0, 0);
    verts.push(c - halfW, 0,  span, 1, 0, 1, 0, bright, 0, 1, 0, 0);
    idxs.push(vi, vi + 1, vi + 2, vi, vi + 2, vi + 3); vi += 4;
  }
  return { verts, idxs };
}

// Pack everything into flat binary arrays:
//   g_vb_bytes (48B verts), g_ib_u32 (u32 indices), g_ramps_u8 (64x2 RGBA8 = 512B per layer)
const vbFloats = [];
const ibU32s = [];
const rampBytes = [];
const layersOut = [];
const screensOut = [];
const mangasOut = [];
const presetsOut = [];
const textCardMap = new Map();
const textCards = [];

const meshCache = new Map();
function pushMesh(geo) {
  const vbOff = vbFloats.length * 4;
  const ibOff = ibU32s.length * 4;
  const idxCount = geo.idxs.length;
  for (let i = 0; i < geo.verts.length; i++) vbFloats.push(geo.verts[i]);
  for (let i = 0; i < geo.idxs.length; i++) ibU32s.push(geo.idxs[i]);
  return { vbOff, ibOff, idxCount };
}
function getPrimMesh(l) {
  const key = [l.prim || 'ring', (l.inner ?? 0.78).toFixed(2), (l.taper ?? 1).toFixed(2), l.prim === 'spikes' || l.prim === 'burst' ? `${l.spikes}_${l.seed}` : ''].join('|');
  if (!meshCache.has(key)) meshCache.set(key, pushMesh(buildPrimMesh(l)));
  return meshCache.get(key);
}

// Exact Three.js occGeo() from vfx.lab-main/js/engine.js: floor, box, cylinder, sphere
function buildOccMesh(shape) {
  if (shape === 'floor') {
    const S = 6.0;
    const verts = [
      -S, 0.0, -S, 1.0,   0.0, 1.0, 0.0, 0.0,   0.0, 0.0, 0.0, 0.0,
       S, 0.0, -S, 1.0,   0.0, 1.0, 0.0, 0.0,   1.0, 0.0, 0.0, 0.0,
       S, 0.0,  S, 1.0,   0.0, 1.0, 0.0, 0.0,   1.0, 1.0, 0.0, 0.0,
      -S, 0.0,  S, 1.0,   0.0, 1.0, 0.0, 0.0,   0.0, 1.0, 0.0, 0.0,
    ];
    return { verts, idxs: [0, 1, 2, 0, 2, 3] };
  }
  if (shape === 'box') {
    const faces = [
      { n: [0, 0, 1],  v: [[-0.5, 0,  0.5], [ 0.5, 0,  0.5], [ 0.5, 1,  0.5], [-0.5, 1,  0.5]] },
      { n: [0, 0, -1], v: [[ 0.5, 0, -0.5], [-0.5, 0, -0.5], [-0.5, 1, -0.5], [ 0.5, 1, -0.5]] },
      { n: [1, 0, 0],  v: [[ 0.5, 0,  0.5], [ 0.5, 0, -0.5], [ 0.5, 1, -0.5], [ 0.5, 1,  0.5]] },
      { n: [-1, 0, 0], v: [[-0.5, 0, -0.5], [-0.5, 0,  0.5], [-0.5, 1,  0.5], [-0.5, 1, -0.5]] },
      { n: [0, 1, 0],  v: [[-0.5, 1,  0.5], [ 0.5, 1,  0.5], [ 0.5, 1, -0.5], [-0.5, 1, -0.5]] },
      { n: [0, -1, 0], v: [[-0.5, 0, -0.5], [ 0.5, 0, -0.5], [ 0.5, 0,  0.5], [-0.5, 0,  0.5]] },
    ];
    const verts = [], idxs = [];
    const uvs = [[0, 0], [1, 0], [1, 1], [0, 1]];
    let vi = 0;
    for (const f of faces) {
      for (let i = 0; i < 4; i++) {
        const p = f.v[i];
        verts.push(p[0], p[1], p[2], 1.0, f.n[0], f.n[1], f.n[2], 0.0, uvs[i][0], uvs[i][1], 0.0, 0.0);
      }
      idxs.push(vi, vi + 1, vi + 2, vi, vi + 2, vi + 3);
      vi += 4;
    }
    return { verts, idxs };
  }
  if (shape === 'cylinder') {
    return makeSurfGeo((u, v) => [Math.cos(u * TAU) * 0.5, v, Math.sin(u * TAU) * 0.5], 32, 8);
  }
  return makeSurfGeo((u, v) => {
    const s = Math.sin(v * Math.PI) * 0.5;
    return [Math.cos(u * TAU) * s, 0.5 - Math.cos(v * Math.PI) * 0.5, Math.sin(u * TAU) * s];
  }, 28, 14);
}

function getOccMesh(shape) {
  const key = 'occ|' + (shape || 'sphere');
  if (!meshCache.has(key)) meshCache.set(key, pushMesh(buildOccMesh(shape || 'sphere')));
  return meshCache.get(key);
}

function getOrAddTextCard(l) {
  const key = [l.text || '', l.font || '', l.fill || '#ffffff', l.stroke || '#0c0b12', l.strokeW ?? 0.09, !!l.vertical, l.skew ?? 8, l.spacing ?? 0, l.chaos ?? 0.3, l.seed | 0].join('|');
  if (textCardMap.has(key)) return textCardMap.get(key);
  const idx = textCards.length;
  const chars = [...(l.text || '')];
  const R = rng((l.seed | 0) * 53 + 5);
  const chaos = l.chaos ?? 0.3;
  const tf = chars.map(() => [
    (R() - 0.5) * chaos * 0.7,
    1 + (R() - 0.5) * chaos * 0.5,
    (R() - 0.5) * chaos * 0.35,
  ]);
  textCards.push({
    key,
    text: l.text || '',
    fill: hexRGB(l.fill || '#ffffff'),
    stroke: hexRGB(l.stroke || '#0c0b12'),
    strokeW: l.strokeW ?? 0.09,
    vertical: !!l.vertical,
    skew: l.skew ?? 8,
    spacing: l.spacing ?? 0,
    chaos,
    seed: l.seed | 0,
    tf,
  });
  textCardMap.set(key, idx);
  return idx;
}

function pushRamp(bytes) {
  const idx = rampBytes.length / 512;
  for (let i = 0; i < bytes.length; i++) rampBytes.push(bytes[i]);
  return idx;
}

const gridGeo = pushMesh(buildFloorGrid());
const dummyGeo = pushMesh(buildDummyMesh());
const textQuadGeo = pushMesh(buildTextQuad());

let totalOccCount = 0;
let totalTextCount = 0;

for (const wantName of SELECTED) {
  const pr = ALL_PRESETS.find(p => p.name === wantName);
  if (!pr) throw new Error('Preset not found: ' + wantName);
  const proj = pr.build();
  const pathMap = new Map();
  for (const po of proj.paths) pathMap.set(po.id, buildPath(po));

  const firstLayer = layersOut.length;
  const firstScreen = screensOut.length;
  const firstManga = mangasOut.length;

  // Export screen & manga layers in original preset order
  for (const l of proj.layers) {
    if (!l.visible) continue;
    if (l.type === 'screen') {
      const fc = hexRGB(l.flashColor || '#cfe9ff');
      const visK = [];
      for (let k = 0; k < 8; k++) visK.push(clamp(evalCurve(l.visCurve, k / 7), 0, 1));
      screensOut.push({
        start: l.start ?? 0.0,
        dur: Math.max(0.01, l.dur ?? 0.25),
        flashRGB: fc,
        flashAmt: l.flashAmt ?? 0.35,
        shakeAmp: l.shakeAmp ?? 0.08,
        shakeFreq: l.shakeFreq ?? 9.0,
        visK,
      });
    } else if (l.type === 'manga') {
      const c1 = hexRGB(l.color || '#ffffff');
      const c2 = hexRGB(l.color2 || '#f3efe6');
      const visK = [];
      for (let k = 0; k < 8; k++) visK.push(clamp(evalCurve(l.visCurve, k / 7), 0, 1));
      const modeIdx = Math.max(0, MANGA_MODES.indexOf(l.mode || 'focus'));
      const anchorIdx = l.anchor === 'world' ? 1 : 0;
      const mp = l.pos || [0, 1.2, 0];
      mangasOut.push({
        mode: modeIdx,
        anchor: anchorIdx,
        start: l.start ?? 0.0,
        dur: Math.max(0.01, l.dur ?? 1.0),
        colRGB: c1,
        col2RGB: c2,
        opacity: l.opacity ?? 1.0,
        density: l.density ?? 150.0,
        thick: l.thick ?? 0.5,
        inner: l.inner ?? 0.5,
        innerVar: l.innerVar ?? 0.35,
        skip: l.skip ?? 0.25,
        rate: l.rate ?? 12.0,
        scroll: l.scroll ?? 2.0,
        angleRad: (l.angle ?? 0.0) * Math.PI / 180,
        dotSize: l.dotSize ?? l.size ?? 1.0,
        gradA: l.grad ? l.grad[0] : 0.2,
        gradB: l.grad ? l.grad[1] : 0.9,
        thr: l.thr ?? 0.35,
        invert: l.invert ? 1.0 : 0.0,
        seed: l.seed ?? 1.0,
        pos: [mp[0], mp[1], mp[2]],
        visK,
      });
    }
  }

  // Sort occluders FIRST (matching Three.js opaque depth-writing pass before translucent layers!)
  const orderedLayers = proj.layers.slice().sort((a, b) => (a.type === 'occluder' ? 0 : 1) - (b.type === 'occluder' ? 0 : 1));
  for (const l of orderedLayers) {
    if (!l.visible) continue;
    if (!['mesh', 'ribbon', 'particles', 'occluder', 'text'].includes(l.type)) continue;

    let m = null;
    let kind = 0; // 0=mesh, 1=ribbon, 2=particles, 3=occluder, 4=text
    let textCardIdx = -1;
    if (l.type === 'mesh') {
      kind = 0;
      m = getPrimMesh(l);
    } else if (l.type === 'ribbon') {
      kind = 1;
      const geo = buildRibbonMesh(l, pathMap);
      if (geo && geo.idxs.length > 0) m = pushMesh(geo);
    } else if (l.type === 'particles') {
      kind = 2;
      const geo = buildParticleMesh(l, pathMap);
      if (geo && geo.idxs.length > 0) m = pushMesh(geo);
    } else if (l.type === 'occluder') {
      kind = 3;
      m = getOccMesh(l.shape || 'sphere');
      totalOccCount++;
    } else if (l.type === 'text') {
      if (!l.text) continue;
      kind = 4;
      m = textQuadGeo;
      textCardIdx = getOrAddTextCard(l);
      totalTextCount++;
    }
    if (!m || m.idxCount === 0) continue;

    const rampIdx = kind === 4 ? -1 : pushRamp(bakeRamp64x2(l));

    // Sample path position if mesh/occluder/text follows a path (8 keyframes!)
    const pd = l.pathId ? pathMap.get(l.pathId) : null;
    const posK = [];
    for (let k = 0; k < 8; k++) {
      const tn = k / 7;
      let P = l.pos || [0, 0, 0];
      if ((kind === 0 || kind === 3 || kind === 4) && pd) {
        const u = lerp(l.pathFrom ?? 0, l.pathTo ?? 1, ease(l.pathEase, tn));
        P = add3(P, pd.sample(u).P);
      }
      const sc = (kind === 0 || kind === 3 || kind === 4) ? Math.max(0.001, evalCurve(l.sizeCurve, tn)) : 1.0;
      posK.push([P[0], P[1], P[2], sc]);
    }
    const visK = [];
    for (let k = 0; k < 8; k++) visK.push(clamp(evalCurve(l.visCurve, k / 7), 0, 1));

    const wrapped = (kind === 0) && ['ring', 'disc', 'cylinder', 'sphere', 'dome', 'torus'].includes(l.prim || 'ring');
    const rawTile = l.tile || [2, 1];
    const rawTile2 = l.tile2 || [1, 1];
    const tx1 = wrapped ? Math.max(1, Math.round(rawTile[0])) : rawTile[0];
    const tx2 = wrapped ? Math.max(1, Math.round(rawTile2[0])) : rawTile2[0];
    let rotDeg = l.rot || [0, 0, 0];
    if (kind === 0 && pd && l.alignPath) {
      const fr0 = pd.sample(lerp(l.pathFrom ?? 0, l.pathTo ?? 1, 0.5));
      const qAlign = quatFromUnitVectors([0, 1, 0], fr0.T);
      rotDeg = quatToEulerXYZDeg(quatMul(qAlign, quatFromEulerXYZ(rotDeg)));
    }
    let axis = norm3(eulerRot([0, 1, 0], rotDeg));
    let emitPos = l.pos || [0, 0, 0];
    let orbitVal = l.orbit ?? 0.0;
    if (kind === 2 && pd) {
      if (l.motion === 'path' && pd.closed) {
        // Closed path loop (e.g., Rift Portal Rim motes): orbit smoothly around loop center & plane normal!
        let cx = 0, cy = 0, cz = 0;
        for (let s = 0; s < 16; s++) { const pp = pd.sample(s / 16).P; cx += pp[0]; cy += pp[1]; cz += pp[2]; }
        emitPos = add3([cx / 16, cy / 16, cz / 16], l.pos || [0, 0, 0]);
        const p0 = sub3(pd.sample(0).P, [cx / 16, cy / 16, cz / 16]);
        const p1 = sub3(pd.sample(0.25).P, [cx / 16, cy / 16, cz / 16]);
        axis = norm3(cross3(p0, p1));
        orbitVal = (l.pathTravel ?? 0.35) * TAU / Math.max(0.2, l.life ? (l.life[0] + l.life[1]) * 0.5 : 1.0);
      } else {
        // Path-attached emitter (e.g., Nova Beam Gather at0 & Impact spray at1): converge to actual path point!
        const uMid = lerp(l.pathFrom ?? 0, l.pathTo ?? 1, 0.5);
        emitPos = add3(pd.sample(uMid).P, l.pos || [0, 0, 0]);
      }
    }

    // Occluder timing: honor l.start/l.dur when animated (!l.always); otherwise span full preset duration
    const layerStart = (kind === 3 && l.always) ? 0.0 : (l.start ?? 0.0);
    const layerDur = (kind === 3 && l.always) ? (proj.duration || 4.0) : Math.max(0.05, l.dur ?? 1.0);
    const layerSize = (kind === 3 && l.shape === 'floor') ? [1.0, 1.0, 1.0] : (l.size || [1.0, 1.0, 1.0]);

    layersOut.push({
      kind,
      vbOff: m.vbOff,
      ibOff: m.ibOff,
      idxCount: m.idxCount,
      rampIdx,
      textCardIdx,
      textScale: kind === 4 ? (l.scale ?? 0.9) : 1.0,
      start: layerStart,
      dur: layerDur,
      lifeMax: kind === 2 ? (l.life ? l.life[1] : 1.0) : 0.0,
      loop: (kind === 2 && l.loop && l.emit !== 'burst') ? 1 : 0,
      // Transform / scale / rot / spin
      size: layerSize,
      rotDeg,
      spinDeg: l.spin ?? 0,
      facingCam: l.facing === 'camera' ? 1 : 0,
      // Surface / ribbon / particle / text uniforms
      noiseType: kind === 2 ? Math.max(0, SPRITES.indexOf(l.sprite || 'glow')) : (kind === 4 ? 0 : Math.max(0, NOISE_TYPES.indexOf(l.noise || 'clouds'))),
      gradMap: kind === 4 ? 0 : Math.max(0, GRAD_MAPS.indexOf(l.gradMap || 'noise')),
      tile: [tx1, rawTile[1]],
      scroll: l.scroll || [1, 0],
      tile2: [tx2, rawTile2[1]],
      scroll2: l.scroll2 || [0.4, 0],
      per1: kind === 4 ? (l.seed ?? 0.0) : (wrapped ? tx1 : 64.0),
      per2: wrapped ? tx2 : 64.0,
      distort: l.distort ?? 0.0,
      edgeW: l.edgeW ?? 0.1,
      cut: l.cut ?? 0.15,
      fill: l.fill ?? 0.3,
      soft: Math.max(0.003, l.soft ?? 0.03),
      edgeBoost: l.edgeBoost ?? 0.5,
      core: l.core ?? 0.5,
      coreThr: l.coreThr ?? 0.65,
      bands: l.bands ?? 0,
      intensity: kind === 4 ? (l.bright ?? 1.0) : (l.intensity ?? 2.0),
      additive: kind === 4 ? (l.additive ? 1.0 : 0.0) : (l.additive ?? 1.0),
      alpha: kind === 4 ? (l.opacity ?? 1.0) : (l.alpha ?? 1.0),
      fadeV0: l.fadeV0 ?? 0.0,
      fadeV1: l.fadeV1 ?? 0.0,
      fresnel: l.fresnel ?? 0.0,
      fresPow: l.fresPow ?? 2.0,
      twist: l.twist ?? 0.0,
      wobble: l.wobble ?? 0.0,
      wobTile: l.wobTile ?? 3.0,
      wobSpeed: l.wobSpeed ?? 1.5,
      contrast: Math.max(0.2, l.contrast ?? 1.4),
      skew: l.skew ?? 0.0,
      // Ribbon params (jitAmp/jitRate also carry text shake/shakeRate for kind=4!)
      ribFull: (kind === 1 && l.mode === 'full') ? 1 : 0,
      pathEase: mapEase(l.pathEase),
      travel: l.travel ?? 0.6,
      tailDelay: l.tailDelay ?? 0.3,
      ribLen: l.len ?? 1.0,
      ribWidth: l.width ?? 0.4,
      ribStrands: clamp(Math.round(l.strands || 1), 1, 6),
      helixR: l.helixR ?? 0.0,
      helixTurns: l.helixTurns ?? 3.0,
      helixSpin: l.helixSpin ?? 0.0,
      jitAmp: kind === 4 ? (l.shake ?? 0.0) : (l.jitAmp ?? 0.0),
      jitFreq: l.jitFreq ?? 7.0,
      jitRate: kind === 4 ? (l.shakeRate ?? 12.0) : (l.jitRate ?? 0.0),
      pin: l.pin ?? 0.0,
      strandVar: l.strandVar ?? 0.0,
      faceMode: Math.max(0, FACES.indexOf(l.face || 'camera')),
      bias: l.bias ?? 0.0,
      anchor: l.anchor ? 1.0 : 0.0,
      edgePow: Math.max(0.2, l.edgePow ?? 2.0),
      tailErode: l.tailErode ?? 0.5,
      // Particle physics params
      drag: l.drag ?? 0.0,
      gravity: l.gravity ?? 0.0,
      orbit: orbitVal,
      converge: l.converge ?? 0.0,
      stretch: l.stretch ?? 0.0,
      halo: l.halo ?? 0.0,
      dissolve: l.dissolve ?? 0.0,
      shade: l.shade ?? 0.0,
      turbAmp: l.turbAmp ?? 0.0,
      turbFreq: l.turbFreq ?? 1.2,
      turbSpeed: l.turbSpeed ?? 1.0,
      flicker: l.flicker ?? 0.0,
      hueVar: l.hueVar ?? 0.0,
      rotRand: l.rotRand ?? 1.0,
      axis,
      emitPos,
      posK,
      visK,
    });
  }

  const lk = proj.look || {};
  const bl = proj.bloom || {};
  const tgt = proj.cam.target || [0, 1.3, 0];
  presetsOut.push({
    name: 'VFX.LAB: ' + proj.name,
    rawName: proj.name,
    duration: proj.duration || 3.0,
    camTheta: proj.cam.theta ?? 0.45,
    camPhi: proj.cam.phi ?? 1.22,
    camDist: proj.cam.dist ?? 9.0,
    camTgtX: tgt[0] ?? 0.0,
    camTgtY: tgt[1] ?? 1.3,
    camTgtZ: tgt[2] ?? 0.0,
    firstLayer,
    layerCount: layersOut.length - firstLayer,
    flags: proj.figure ? 1 : 0,
    bloomStr: bl.strength ?? 1.15,
    bloomRad: bl.radius ?? 0.85,
    bloomThr: bl.threshold ?? 0.70,
    lookPoster: lk.poster ?? 0.0,
    lookOutline: lk.outline ?? 0.0,
    lookHalftone: lk.halftone ?? 0.0,
    lookSat: lk.sat ?? 1.0,
    lookContrast: lk.contrast ?? 1.0,
    lookTintAmt: lk.tintAmt ?? 0.0,
    lookGrain: lk.grain ?? 0.0,
    lookVignette: lk.vignette ?? 0.5,
    outlineRGB: hexRGB(lk.outlineCol || '#0a0a14'),
    tintARGB: hexRGB(lk.tintA || '#000000'),
    tintBRGB: hexRGB(lk.tintB || '#ffffff'),
    firstScreen,
    screenCount: screensOut.length - firstScreen,
    firstManga,
    mangaCount: mangasOut.length - firstManga,
  });
}

// Bake all unique 128x128 straight-alpha RGBA8 SFX text cards into vfxlab_text_atlas.bin
const totalRampCount = rampBytes.length / 512;
const textCardMeta = bakeTextAtlas(textCards, atlasPath);
for (const l of layersOut) {
  if (l.kind === 4) {
    const meta = textCardMeta[l.textCardIdx];
    l.rampIdx = totalRampCount + l.textCardIdx;
    l.size = [l.textScale * meta.aw, l.textScale * meta.ah, 1.0];
  }
}
const textAtlasBytes = textCards.length * TEXT_CARD_W * TEXT_CARD_H * 4;
const actualAtlasSize = fs.statSync(atlasPath).size;
if (actualAtlasSize !== textAtlasBytes) {
  throw new Error(`Text atlas size mismatch: expected ${textAtlasBytes}B, got ${actualAtlasSize}B`);
}

// Helper to emit raw bytes efficiently as byte string arrays (tiny & fast for Sapphire to parse!)
const f32Buf = new ArrayBuffer(4);
const f32View = new Float32Array(f32Buf);
const u32View = new Uint32Array(f32Buf);
const fbits = x => { f32View[0] = Number.isFinite(x) ? x : 0; return '0x' + u32View[0].toString(16).padStart(8, '0'); };

function emitRawBytes(out, label, u8arr) {
  out.push('align 16');
  out.push(label + ':');
  for (let i = 0; i < u8arr.length; i += 192) {
    let s = '';
    const end = Math.min(u8arr.length, i + 192);
    for (let j = i; j < end; j++) {
      s += '\\x' + u8arr[j].toString(16).padStart(2, '0');
    }
    out.push('    byte "' + s + '"');
  }
}

const out = [];
out.push('// Auto-generated by tools/export_vfxlab.mjs directly from ~/Downloads/vfx.lab-main/js/presets.js');
out.push('// Emits 0 bytes on import. Contains real 3D meshes, Catmull-Rom ribbons, particles, occluders, dummy figure,');
out.push('// 64x2 RGBA8 ramps, per-preset look/bloom/screen/manga descriptors, and 128x128 RGBA8 SFX text atlas!');
out.push(`VFXLAB_PRESET_COUNT     = ${presetsOut.length}`);
out.push(`VFXLAB_LAYER_COUNT      = ${layersOut.length}`);
out.push(`VFXLAB_SCREEN_COUNT     = ${screensOut.length}`);
out.push(`VFXLAB_MANGA_COUNT      = ${mangasOut.length}`);
out.push(`VFXLAB_RAMP_COUNT       = ${totalRampCount}`);
out.push(`VFXLAB_TEXT_CARD_COUNT  = ${textCards.length}`);
out.push(`VFXLAB_TEXT_CARD_W      = ${TEXT_CARD_W}`);
out.push(`VFXLAB_TEXT_CARD_H      = ${TEXT_CARD_H}`);
out.push(`VFXLAB_TEXT_ATLAS_BYTES = ${textAtlasBytes}`);
out.push(`VFXLAB_VB_BYTES         = ${vbFloats.length * 4}`);
out.push(`VFXLAB_IB_BYTES         = ${ibU32s.length * 4}`);
out.push(`VFXLAB_RAMPS_BYTES      = ${rampBytes.length}`);
out.push(`VFXLAB_GRID_VB_OFF      = ${gridGeo.vbOff}`);
out.push(`VFXLAB_GRID_IB_OFF      = ${gridGeo.ibOff}`);
out.push(`VFXLAB_GRID_IDX_CNT     = ${gridGeo.idxCount}`);
out.push(`VFXLAB_DUMMY_VB_OFF     = ${dummyGeo.vbOff}`);
out.push(`VFXLAB_DUMMY_IB_OFF     = ${dummyGeo.ibOff}`);
out.push(`VFXLAB_DUMMY_IDX_COUNT  = ${dummyGeo.idxCount}`);
out.push('');
out.push('// VfxPreset (144 bytes): camera, layer range, figure flag, bloom, whole-frame look, screen & manga ranges');
out.push('struct VfxPreset');
out.push('    title_ptr:     u64        // +0');
out.push('    duration:      f32        // +8');
out.push('    cam_theta:     f32        // +12');
out.push('    cam_phi:       f32        // +16');
out.push('    cam_dist:      f32        // +20');
out.push('    cam_tgt_x:     f32        // +24');
out.push('    cam_tgt_y:     f32        // +28');
out.push('    cam_tgt_z:     f32        // +32');
out.push('    first_layer:   u32        // +36');
out.push('    layer_count:   u32        // +40');
out.push('    flags:         u32        // +44 bit0 = proj.figure');
out.push('    bloom_str:     f32        // +48');
out.push('    bloom_rad:     f32        // +52');
out.push('    bloom_thr:     f32        // +56');
out.push('    look_poster:   f32        // +60');
out.push('    look_outline:  f32        // +64');
out.push('    look_halftone: f32        // +68');
out.push('    look_sat:      f32        // +72');
out.push('    look_contrast: f32        // +76');
out.push('    look_tint_amt: f32        // +80');
out.push('    look_grain:    f32        // +84');
out.push('    look_vignette: f32        // +88');
out.push('    outline_r:     f32        // +92');
out.push('    outline_g:     f32        // +96');
out.push('    outline_b:     f32        // +100');
out.push('    tint_a_r:      f32        // +104');
out.push('    tint_a_g:      f32        // +108');
out.push('    tint_a_b:      f32        // +112');
out.push('    tint_b_r:      f32        // +116');
out.push('    tint_b_g:      f32        // +120');
out.push('    tint_b_b:      f32        // +124');
out.push('    first_screen:  u32        // +128');
out.push('    screen_count:  u32        // +132');
out.push('    first_manga:   u32        // +136');
out.push('    manga_count:   u32        // +140');
out.push('end');
out.push('assert VfxPreset.SIZE == 144');
out.push('');
out.push('// VfxScreen (64 bytes): flash + camera shake descriptor');
out.push('struct VfxScreen');
out.push('    start_t:       f32        // +0');
out.push('    dur_t:         f32        // +4');
out.push('    flash_r:       f32        // +8');
out.push('    flash_g:       f32        // +12');
out.push('    flash_b:       f32        // +16');
out.push('    flash_amt:     f32        // +20');
out.push('    shake_amp:     f32        // +24');
out.push('    shake_freq:    f32        // +28');
out.push('    vis_k:         f32[8]     // +32..63');
out.push('end');
out.push('assert VfxScreen.SIZE == 64');
out.push('');
out.push('// VfxManga (144 bytes): focus/speed/burst/tone/impact overlay descriptor');
out.push('struct VfxManga');
out.push('    mode:          u32        // +0  0=focus, 1=speed, 2=burst, 3=tone, 4=impact');
out.push('    anchor:        u32        // +4  0=screen, 1=world');
out.push('    start_t:       f32        // +8');
out.push('    dur_t:         f32        // +12');
out.push('    col_r:         f32        // +16');
out.push('    col_g:         f32        // +20');
out.push('    col_b:         f32        // +24');
out.push('    col2_r:        f32        // +28');
out.push('    col2_g:        f32        // +32');
out.push('    col2_b:        f32        // +36');
out.push('    opacity:       f32        // +40');
out.push('    density:       f32        // +44');
out.push('    thick:         f32        // +48');
out.push('    inner:         f32        // +52');
out.push('    inner_var:     f32        // +56');
out.push('    skip:          f32        // +60');
out.push('    rate:          f32        // +64');
out.push('    scroll:        f32        // +68');
out.push('    angle_rad:     f32        // +72');
out.push('    dot_size:      f32        // +76');
out.push('    grad_a:        f32        // +80');
out.push('    grad_b:        f32        // +84');
out.push('    thr:           f32        // +88');
out.push('    invert:        f32        // +92');
out.push('    seed:          f32        // +96');
out.push('    pos_x:         f32        // +100');
out.push('    pos_y:         f32        // +104');
out.push('    pos_z:         f32        // +108');
out.push('    vis_k:         f32[8]     // +112..143');
out.push('end');
out.push('assert VfxManga.SIZE == 144');
out.push('');
out.push('// VfxLayer (512 bytes): complete GPU-ready descriptor for mesh, ribbon, particle, occluder, or text layer');
out.push('struct VfxLayer');
out.push('    kind:        u32        // +0  0=mesh, 1=ribbon, 2=particles, 3=occluder, 4=text');
out.push('    vb_off:      u32        // +4');
out.push('    ib_off:      u32        // +8');
out.push('    idx_count:   u32        // +12');
out.push('    ramp_idx:    u32        // +16 (for kind=4: VFXLAB_RAMP_COUNT + cardIdx)');
out.push('    noise_type:  u32        // +20 (or sprite shape for particles)');
out.push('    grad_map:    u32        // +24');
out.push('    flags:       u32        // +28 bit0=loop, bit1=facingCam, bit2=ribFull, bits[5:3]=pathEase, bits[7:6]=faceMode');
out.push('    start_t:     f32        // +32');
out.push('    dur_t:       f32        // +36');
out.push('    life_max:    f32        // +40');
out.push('    size_x:      f32        // +44');
out.push('    size_y:      f32        // +48');
out.push('    size_z:      f32        // +52');
out.push('    rot_x:       f32        // +56 (radians)');
out.push('    rot_y:       f32        // +60');
out.push('    rot_z:       f32        // +64');
out.push('    spin_rad:    f32        // +68 (rad/sec)');
out.push('    tile_x:      f32        // +72');
out.push('    tile_y:      f32        // +76');
out.push('    scroll_x:    f32        // +80');
out.push('    scroll_y:    f32        // +84');
out.push('    cut:         f32        // +88');
out.push('    fill:        f32        // +92');
out.push('    soft:        f32        // +96');
out.push('    edge_boost:  f32        // +100');
out.push('    core:        f32        // +104');
out.push('    core_thr:    f32        // +108');
out.push('    bands:       f32        // +112');
out.push('    intensity:   f32        // +116');
out.push('    additive:    f32        // +120');
out.push('    alpha:       f32        // +124');
out.push('    fade_v0:     f32        // +128');
out.push('    fade_v1:     f32        // +132');
out.push('    fresnel:     f32        // +136');
out.push('    fres_pow:    f32        // +140');
out.push('    twist:       f32        // +144');
out.push('    wobble:      f32        // +148');
out.push('    travel:      f32        // +152');
out.push('    tail_delay:  f32        // +156');
out.push('    edge_pow:    f32        // +160');
out.push('    tail_erode:  f32        // +164');
out.push('    drag:        f32        // +168');
out.push('    gravity:     f32        // +172');
out.push('    orbit:       f32        // +176');
out.push('    converge:    f32        // +180');
out.push('    stretch:     f32        // +184');
out.push('    halo:        f32        // +188');
out.push('    dissolve:    f32        // +192');
out.push('    shade:       f32        // +196');
out.push('    pos_k:       f32[32]    // +200..327 (8 keyframes x vec4(x,y,z,scale))');
out.push('    vis_k:       f32[8]     // +328..359 (8 visibility keyframes)');
out.push('    // Extended G_SURF + Live R_VS + P_VS physics fields (+360..511)');
out.push('    contrast:    f32        // +360');
out.push('    distort:     f32        // +364');
out.push('    skew:        f32        // +368');
out.push('    edge_w:      f32        // +372');
out.push('    tile2_x:     f32        // +376');
out.push('    tile2_y:     f32        // +380');
out.push('    scroll2_x:   f32        // +384');
out.push('    scroll2_y:   f32        // +388');
out.push('    per1:        f32        // +392');
out.push('    per2:        f32        // +396');
out.push('    wob_tile:    f32        // +400');
out.push('    wob_speed:   f32        // +404');
out.push('    rib_len:     f32        // +408');
out.push('    rib_width:   f32        // +412');
out.push('    rib_strands: f32        // +416');
out.push('    helix_r:     f32        // +420');
out.push('    helix_turns: f32        // +424');
out.push('    helix_spin:  f32        // +428');
out.push('    jit_amp:     f32        // +432');
out.push('    jit_freq:    f32        // +436');
out.push('    jit_rate:    f32        // +440');
out.push('    pin:         f32        // +444');
out.push('    strand_var:  f32        // +448');
out.push('    bias:        f32        // +452');
out.push('    anchor:      f32        // +456');
out.push('    turb_amp:    f32        // +460');
out.push('    turb_freq:   f32        // +464');
out.push('    turb_speed:  f32        // +468');
out.push('    flicker:     f32        // +472');
out.push('    axis_x:      f32        // +476');
out.push('    axis_y:      f32        // +480');
out.push('    axis_z:      f32        // +484');
out.push('    emit_x:      f32        // +488');
out.push('    emit_y:      f32        // +492');
out.push('    emit_z:      f32        // +496');
out.push('    hue_var:     f32        // +500');
out.push('    rot_rand:    f32        // +504');
out.push('    _pad3:       u32        // +508..511 (512B power-of-2 stride -> shl eax, 9!)');
out.push('end');
out.push('assert VfxLayer.SIZE == 512');
out.push('');
out.push('region rodata, align=16');
out.push('vfx_presets:');
for (let i = 0; i < presetsOut.length; i++) {
  const p = presetsOut[i];
  out.push(`    qword vfx_title_${i}`);
  const pdws = [
    fbits(p.duration), fbits(p.camTheta), fbits(p.camPhi), fbits(p.camDist),
    fbits(p.camTgtX), fbits(p.camTgtY), fbits(p.camTgtZ),
    p.firstLayer, p.layerCount, p.flags,
    fbits(p.bloomStr), fbits(p.bloomRad), fbits(p.bloomThr),
    fbits(p.lookPoster), fbits(p.lookOutline), fbits(p.lookHalftone), fbits(p.lookSat),
    fbits(p.lookContrast), fbits(p.lookTintAmt), fbits(p.lookGrain), fbits(p.lookVignette),
    fbits(p.outlineRGB[0]), fbits(p.outlineRGB[1]), fbits(p.outlineRGB[2]),
    fbits(p.tintARGB[0]), fbits(p.tintARGB[1]), fbits(p.tintARGB[2]),
    fbits(p.tintBRGB[0]), fbits(p.tintBRGB[1]), fbits(p.tintBRGB[2]),
    p.firstScreen, p.screenCount, p.firstManga, p.mangaCount,
  ];
  if (pdws.length !== 34) throw new Error('Expected 34 dwords (+8B title_ptr = 144B), got ' + pdws.length);
  for (let j = 0; j < pdws.length; j += 10) {
    out.push('    dword ' + pdws.slice(j, j + 10).join(', '));
  }
}
for (let i = 0; i < presetsOut.length; i++) {
  out.push(`vfx_title_${i}: byte "${presetsOut[i].name}", 0`);
}

out.push('align 16');
out.push('vfx_screens:');
if (screensOut.length === 0) {
  out.push('    dword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0');
} else {
  for (const s of screensOut) {
    const sdws = [
      fbits(s.start), fbits(s.dur),
      fbits(s.flashRGB[0]), fbits(s.flashRGB[1]), fbits(s.flashRGB[2]),
      fbits(s.flashAmt), fbits(s.shakeAmp), fbits(s.shakeFreq),
      ...s.visK.map(fbits),
    ];
    if (sdws.length !== 16) throw new Error('Expected 16 dwords (64B) for VfxScreen, got ' + sdws.length);
    out.push('    dword ' + sdws.slice(0, 8).join(', '));
    out.push('    dword ' + sdws.slice(8, 16).join(', '));
  }
}

out.push('align 16');
out.push('vfx_mangas:');
if (mangasOut.length === 0) {
  out.push('    dword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0');
  out.push('    dword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0');
  out.push('    dword 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0');
} else {
  for (const mg of mangasOut) {
    const mdws = [
      mg.mode, mg.anchor,
      fbits(mg.start), fbits(mg.dur),
      fbits(mg.colRGB[0]), fbits(mg.colRGB[1]), fbits(mg.colRGB[2]),
      fbits(mg.col2RGB[0]), fbits(mg.col2RGB[1]), fbits(mg.col2RGB[2]),
      fbits(mg.opacity), fbits(mg.density), fbits(mg.thick), fbits(mg.inner),
      fbits(mg.innerVar), fbits(mg.skip), fbits(mg.rate), fbits(mg.scroll),
      fbits(mg.angleRad), fbits(mg.dotSize),
      fbits(mg.gradA), fbits(mg.gradB), fbits(mg.thr), fbits(mg.invert),
      fbits(mg.seed), fbits(mg.pos[0]), fbits(mg.pos[1]), fbits(mg.pos[2]),
      ...mg.visK.map(fbits),
    ];
    if (mdws.length !== 36) throw new Error('Expected 36 dwords (144B) for VfxManga, got ' + mdws.length);
    for (let j = 0; j < mdws.length; j += 9) {
      out.push('    dword ' + mdws.slice(j, j + 9).join(', '));
    }
  }
}

out.push('align 16');
out.push('vfx_layers:');
const D2R = Math.PI / 180;
for (const l of layersOut) {
  const flg = (l.loop ? 1 : 0) | (l.facingCam ? 2 : 0) | (l.ribFull ? 4 : 0) | ((l.pathEase & 7) << 3) | ((l.faceMode & 3) << 6);
  // Particles store l.spin directly in rad/sec (engine.js P_VS); meshes/text/occluders use deg/sec -> rad/sec!
  const spinRad = l.kind === 2 ? l.spinDeg : (l.spinDeg * D2R);
  const dws = [
    l.kind, l.vbOff, l.ibOff, l.idxCount, l.rampIdx, l.noiseType, l.gradMap, flg,
    fbits(l.start), fbits(l.dur), fbits(l.lifeMax),
    fbits(l.size[0]), fbits(l.size[1]), fbits(l.size[2]),
    fbits(l.rotDeg[0] * D2R), fbits(l.rotDeg[1] * D2R), fbits(l.rotDeg[2] * D2R), fbits(spinRad),
    fbits(l.tile[0]), fbits(l.tile[1]), fbits(l.scroll[0]), fbits(l.scroll[1]),
    fbits(l.cut), fbits(l.fill), fbits(l.soft), fbits(l.edgeBoost), fbits(l.core), fbits(l.coreThr),
    fbits(l.bands), fbits(l.intensity), fbits(l.additive), fbits(l.alpha),
    fbits(l.fadeV0), fbits(l.fadeV1), fbits(l.fresnel), fbits(l.fresPow),
    fbits(l.twist), fbits(l.wobble), fbits(l.travel), fbits(l.tailDelay), fbits(l.edgePow), fbits(l.tailErode),
    fbits(l.drag), fbits(l.gravity), fbits(l.orbit), fbits(l.converge), fbits(l.stretch),
    fbits(l.halo), fbits(l.dissolve), fbits(l.shade),
  ];
  for (const k of l.posK) dws.push(fbits(k[0]), fbits(k[1]), fbits(k[2]), fbits(k[3]));
  for (const v of l.visK) dws.push(fbits(v));
  dws.push(
    fbits(l.contrast), fbits(l.distort), fbits(l.skew), fbits(l.edgeW),
    fbits(l.tile2[0]), fbits(l.tile2[1]), fbits(l.scroll2[0]), fbits(l.scroll2[1]),
    fbits(l.per1), fbits(l.per2), fbits(l.wobTile), fbits(l.wobSpeed),
    fbits(l.ribLen), fbits(l.ribWidth), fbits(l.ribStrands),
    fbits(l.helixR), fbits(l.helixTurns), fbits(l.helixSpin),
    fbits(l.jitAmp), fbits(l.jitFreq), fbits(l.jitRate),
    fbits(l.pin), fbits(l.strandVar), fbits(l.bias), fbits(l.anchor),
    fbits(l.turbAmp), fbits(l.turbFreq), fbits(l.turbSpeed), fbits(l.flicker),
    fbits(l.axis[0]), fbits(l.axis[1]), fbits(l.axis[2]),
    fbits(l.emitPos[0]), fbits(l.emitPos[1]), fbits(l.emitPos[2]),
    fbits(l.hueVar), fbits(l.rotRand), 0
  );
  if (dws.length !== 128) throw new Error('Expected 128 dwords (512B), got ' + dws.length);
  for (let i = 0; i < dws.length; i += 10) {
    out.push('    dword ' + dws.slice(i, i + 10).join(', '));
  }
}

// Emit VB, IB, Ramps, and incbin Text Atlas
const vbU8 = new Uint8Array(new Float32Array(vbFloats).buffer);
const ibU8 = new Uint8Array(new Uint32Array(ibU32s).buffer);
const rampU8 = new Uint8Array(rampBytes);

emitRawBytes(out, 'vfx_vb_data', vbU8);
emitRawBytes(out, 'vfx_ib_data', ibU8);
emitRawBytes(out, 'vfx_ramps_data', rampU8);

const atlasIncPath = atlasPath.replace(/\\/g, '/');
out.push('align 16');
out.push('vfx_text_atlas:');
out.push(`    incbin "${atlasIncPath}"`);
out.push('end');

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, out.join('\n') + '\n');
console.log(`Exported ${presetsOut.length} VFX.LAB presets (${layersOut.length} layers [${totalOccCount} occ, ${totalTextCount} text], ${screensOut.length} screens, ${mangasOut.length} mangas, ${totalRampCount} ramps, ${textCards.length} text cards)`);
console.log(`Sizes: VB=${(vbFloats.length*4/1024).toFixed(1)}KiB, IB=${(ibU32s.length*4/1024).toFixed(1)}KiB, Ramps=${(rampBytes.length/1024).toFixed(1)}KiB, TextAtlas=${(textAtlasBytes/1024).toFixed(1)}KiB -> ${outPath}`);
for (let i = 0; i < textCards.length; i++) {
  const c = textCards[i], m = textCardMeta[i];
  console.log(`  Card[${i}] "${c.text}" (skew=${c.skew}, seed=${c.seed}): aw=${m.aw.toFixed(3)}, ah=${m.ah.toFixed(3)}, nzPx=${m.nzPx}/${TEXT_CARD_W*TEXT_CARD_H}, bbox=[${m.bbox.join(',')}]`);
}
