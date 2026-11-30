#!/usr/bin/env python3
"""
tools/aquarium_compare.py — Local WebGL2 Side-by-Side Comparison Viewer for The Aquarium.

Serves the exact original unmodified GLSL ES 3.00 shaders from glsl-studies-main
(with live WebGL2 rendering + reference preview JPGs) AND serves vfx.lab-main locally
so you can compare every exhibit in ./aquarium side-by-side in your browser!

Usage:
  python3 tools/aquarium_compare.py [--port 8765] [--open]
  make aquarium-browser
"""

import argparse
import glob
import http.server
import json
import mimetypes
import os
import socketserver
import urllib.parse
import webbrowser

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST_PATH = os.path.join(ROOT_DIR, 'examples', 'gpu', 'aquarium_shaders', 'manifest.json')
STUDIES_DIR = os.path.expanduser('~/Downloads/glsl-studies-main')
VFXLAB_DIR = os.path.expanduser('~/Downloads/vfx.lab-main')

INDEX_HTML = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>The Aquarium — Original GLSL Studies &amp; VFX.LAB Browser Comparison</title>
<style>
  :root { --bg: #0c0e14; --panel: #151924; --border: #262d3f; --text: #e6ecf8; --muted: #8a95ad; --accent: #56c2ff; --accent2: #a970ff; }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text); font: 14px/1.45 system-ui, -apple-system, sans-serif; display: flex; flex-direction: column; height: 100vh; overflow: hidden; }
  header { display: flex; align-items: center; gap: 12px; padding: 10px 16px; background: var(--panel); border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  header h1 { margin: 0; font-size: 15px; font-weight: 700; letter-spacing: 0.4px; color: var(--accent); }
  .pill { background: #1e2536; border: 1px solid var(--border); color: var(--text); border-radius: 6px; padding: 5px 10px; cursor: pointer; font-size: 13px; }
  .pill:hover { border-color: var(--accent); }
  .pill.active { background: #1b3652; border-color: var(--accent); color: #fff; }
  select.pill { max-width: 320px; }
  .spacer { flex: 1; }
  .meta { color: var(--muted); font-size: 12px; font-family: ui-monospace, monospace; }
  main { flex: 1; display: grid; grid-template-columns: 280px 1fr; min-height: 0; }
  aside { border-right: 1px solid var(--border); overflow-y: auto; padding: 8px; background: #10131c; }
  .sec-title { font-size: 11px; text-transform: uppercase; letter-spacing: 0.8px; color: var(--muted); padding: 8px 8px 4px; }
  .item { padding: 7px 9px; border-radius: 6px; cursor: pointer; display: flex; justify-content: space-between; align-items: center; gap: 6px; font-size: 12.5px; border: 1px solid transparent; }
  .item:hover { background: #181e2c; }
  .item.active { background: #1a2740; border-color: var(--accent); }
  .tag { font-size: 10px; padding: 1px 5px; border-radius: 4px; font-family: ui-monospace, monospace; background: #1f2738; color: var(--accent); flex-shrink: 0; }
  .tag.vfx { color: var(--accent2); }
  .tag.d2 { color: #5ee6a0; }
  .stage { display: flex; flex-direction: column; min-width: 0; min-height: 0; position: relative; }
  .stage-bar { display: flex; align-items: center; gap: 10px; padding: 8px 14px; background: #121621; border-bottom: 1px solid var(--border); flex-wrap: wrap; }
  .stage-body { flex: 1; display: flex; gap: 10px; padding: 10px; min-height: 0; align-items: center; justify-content: center; position: relative; }
  canvas { width: 100%; height: 100%; max-width: 896px; max-height: 512px; background: #000; border: 1px solid var(--border); border-radius: 6px; object-fit: contain; }
  iframe { width: 100%; height: 100%; border: 1px solid var(--border); border-radius: 6px; background: #0b0c13; display: none; }
  #previewBox { display: none; flex-direction: column; gap: 6px; max-width: 360px; }
  #previewBox img { width: 100%; border: 1px solid var(--border); border-radius: 6px; }
  #errBox { position: absolute; bottom: 14px; left: 14px; right: 14px; background: rgba(120,20,25,0.92); color: #ffd7d7; padding: 10px 14px; border-radius: 6px; font-family: ui-monospace, monospace; font-size: 12px; display: none; white-space: pre-wrap; max-height: 180px; overflow: auto; }
  input[type="text"].pill { width: 100%; margin-bottom: 6px; }
</style>
</head>
<body>
<header>
  <h1>THE AQUARIUM · Browser Reference Compare</h1>
  <button class="pill" id="btnPrev" title="Left Arrow">◀ Prev</button>
  <button class="pill" id="btnNext" title="Right Arrow">Next ▶</button>
  <button class="pill" id="btnPause">Pause (Space)</button>
  <button class="pill" id="btnPreview">Toggle Preview JPG</button>
  <a class="pill" href="/vfxlab/index.html" target="_blank" style="text-decoration:none;">Open VFX.LAB ↗</a>
  <div class="spacer"></div>
  <span class="meta" id="fpsInfo">-- FPS</span>
</header>
<main>
  <aside>
    <div class="sec-title">Aquarium 20 Exhibits (Synced ←/→)</div>
    <div id="exhibitList"></div>
    <div class="sec-title" style="margin-top:10px;">All GLSL Studies (460+)</div>
    <input type="text" class="pill" id="searchAll" placeholder="Filter all glsl-studies...">
    <div id="allList"></div>
  </aside>
  <section class="stage">
    <div class="stage-bar">
      <strong id="curTitle">Loading...</strong>
      <span class="meta" id="curPath"></span>
      <div class="spacer"></div>
      <label class="meta">Light:
        <select class="pill" id="selLight" style="padding:2px 6px;">
          <option value="0">0 Hero</option><option value="1">1 Grayscale</option>
          <option value="2">2 Grazing</option><option value="3">3 Backlit</option>
        </select>
      </label>
      <label class="meta"><input type="checkbox" id="chkOpen"> uOpen</label>
      <label class="meta"><input type="checkbox" id="chkCam"> Macro</label>
    </div>
    <div class="stage-body">
      <canvas id="glCanvas" width="896" height="512"></canvas>
      <iframe id="vfxFrame" src="about:blank"></iframe>
      <div id="previewBox">
        <span class="meta">Original glsl-studies preview JPG</span>
        <img id="previewImg" alt="preview">
      </div>
      <div id="errBox"></div>
    </div>
  </section>
</main>
<script>
const canvas = document.getElementById('glCanvas');
const gl = canvas.getContext('webgl2', { antialias: false, preserveDrawingBuffer: false });
const vfxFrame = document.getElementById('vfxFrame');
const errBox = document.getElementById('errBox');
const previewBox = document.getElementById('previewBox');
const previewImg = document.getElementById('previewImg');

let manifest = [];
let allStudies = [];
let curIdx = 0;
let curProg = null;
let curUniforms = {};
let paused = false;
let animTime = 1.2;
let lastTs = performance.now();
let frames = 0, fpsTs = performance.now();
let showPreview = false;

const VS_SRC = `#version 300 es
in vec2 aPos;
void main() { gl_Position = vec4(aPos, 0.0, 1.0); }`;

const quadBuf = gl.createBuffer();
gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1,-1, 3,-1, -1,3]), gl.STATIC_DRAW);

function compileShader(type, src) {
  const s = gl.createShader(type);
  gl.shaderSource(s, src);
  gl.compileShader(s);
  if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) {
    const log = gl.getShaderInfoLog(s);
    gl.deleteShader(s);
    throw new Error(log);
  }
  return s;
}

function loadGlslSource(src) {
  errBox.style.display = 'none';
  if (curProg) { gl.deleteProgram(curProg); curProg = null; }
  try {
    const vs = compileShader(gl.VERTEX_SHADER, VS_SRC);
    const fs = compileShader(gl.FRAGMENT_SHADER, src);
    const p = gl.createProgram();
    gl.attachShader(p, vs); gl.attachShader(p, fs);
    gl.linkProgram(p);
    gl.deleteShader(vs); gl.deleteShader(fs);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    curProg = p;
    curUniforms = {
      res: gl.getUniformLocation(p, 'uResolution'),
      time: gl.getUniformLocation(p, 'uTime'),
      open: gl.getUniformLocation(p, 'uOpen'),
      light: gl.getUniformLocation(p, 'uLightMode'),
      cam: gl.getUniformLocation(p, 'uCamMode'),
    };
  } catch (e) {
    errBox.textContent = e.message;
    errBox.style.display = 'block';
  }
}

async function selectStudy(relPath, title, idx = -1) {
  canvas.style.display = 'block';
  vfxFrame.style.display = 'none';
  document.getElementById('curTitle').textContent = (idx >= 0 ? `[${String(idx+1).padStart(2,'0')}/${manifest.length}] ` : '') + title;
  document.getElementById('curPath').textContent = relPath;
  const resp = await fetch('/api/glsl/' + encodeURIComponent(relPath));
  const src = await resp.text();
  loadGlslSource(src);
  const prevPath = relPath.replace('/lib/', '/').replace(/\.glsl$/, '.jpg');
  previewImg.src = '/api/preview/' + encodeURIComponent(prevPath);
  previewBox.style.display = showPreview ? 'flex' : 'none';
}

function selectVfxLab(ex) {
  canvas.style.display = 'none';
  previewBox.style.display = 'none';
  errBox.style.display = 'none';
  vfxFrame.style.display = 'block';
  document.getElementById('curTitle').textContent = `[${String(ex.index+1).padStart(2,'0')}/${manifest.length}] ${ex.title} (Original Three.js VFX.LAB)`;
  document.getElementById('curPath').textContent = 'Select preset "' + ex.rel_path + '" inside VFX.LAB library';
  if (!vfxFrame.src.includes('/vfxlab/index.html')) {
    vfxFrame.src = '/vfxlab/index.html';
  }
}

function selectExhibit(i) {
  curIdx = (i + manifest.length) % manifest.length;
  document.querySelectorAll('#exhibitList .item').forEach((el, k) => el.classList.toggle('active', k === curIdx));
  const ex = manifest[curIdx];
  if (ex.source === 'vfx.lab') {
    selectVfxLab(ex);
  } else {
    selectStudy(ex.rel_path, ex.title, curIdx);
  }
}

function render(now) {
  const dt = Math.min(0.05, Math.max(0.0, (now - lastTs) / 1000));
  lastTs = now;
  if (!paused) animTime += dt;
  frames++;
  if (now - fpsTs >= 500) {
    document.getElementById('fpsInfo').textContent = `${(frames * 1000 / (now - fpsTs)).toFixed(1)} FPS · t=${animTime.toFixed(1)}s`;
    frames = 0; fpsTs = now;
  }
  if (curProg && canvas.style.display !== 'none') {
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.useProgram(curProg);
    const loc = gl.getAttribLocation(curProg, 'aPos');
    gl.bindBuffer(gl.ARRAY_BUFFER, quadBuf);
    gl.enableVertexAttribArray(loc);
    gl.vertexAttribPointer(loc, 2, gl.FLOAT, false, 0, 0);
    if (curUniforms.res) gl.uniform2f(curUniforms.res, canvas.width, canvas.height);
    if (curUniforms.time) gl.uniform1f(curUniforms.time, animTime);
    if (curUniforms.open) gl.uniform1f(curUniforms.open, document.getElementById('chkOpen').checked ? 1.0 : 0.0);
    if (curUniforms.light) gl.uniform1i(curUniforms.light, parseInt(document.getElementById('selLight').value, 10));
    if (curUniforms.cam) gl.uniform1i(curUniforms.cam, document.getElementById('chkCam').checked ? 1 : 0);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }
  requestAnimationFrame(render);
}

function renderAllList(filter = '') {
  const q = filter.toLowerCase();
  const box = document.getElementById('allList');
  box.innerHTML = '';
  const shown = allStudies.filter(s => !q || s.toLowerCase().includes(q)).slice(0, 120);
  for (const rel of shown) {
    const div = document.createElement('div');
    div.className = 'item';
    div.innerHTML = `<span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${rel.replace('/lib/',' / ').replace('.glsl','')}</span>`;
    div.onclick = () => selectStudy(rel, rel);
    box.appendChild(div);
  }
}

async function init() {
  manifest = await (await fetch('/api/manifest')).json();
  allStudies = await (await fetch('/api/all_studies')).json();
  const box = document.getElementById('exhibitList');
  manifest.forEach((ex, i) => {
    const div = document.createElement('div');
    div.className = 'item';
    const cls = ex.source === 'vfx.lab' ? 'tag vfx' : (ex.is_3d ? 'tag' : 'tag d2');
    const lbl = ex.source === 'vfx.lab' ? 'VFX' : (ex.is_3d ? '3D' : '2D');
    div.innerHTML = `<span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${String(i+1).padStart(2,'0')}. ${ex.title}</span><span class="${cls}">${lbl}</span>`;
    div.onclick = () => selectExhibit(i);
    box.appendChild(div);
  });
  renderAllList();
  // Start on first glsl-studies exhibit (#09 Violet Void) so live WebGL2 renders immediately!
  const firstGlsl = manifest.findIndex(x => x.source === 'glsl-studies');
  selectExhibit(firstGlsl >= 0 ? firstGlsl : 0);
  requestAnimationFrame(render);
}

document.getElementById('btnPrev').onclick = () => selectExhibit(curIdx - 1);
document.getElementById('btnNext').onclick = () => selectExhibit(curIdx + 1);
document.getElementById('btnPause').onclick = () => { paused = !paused; document.getElementById('btnPause').classList.toggle('active', paused); };
document.getElementById('btnPreview').onclick = () => { showPreview = !showPreview; previewBox.style.display = (showPreview && canvas.style.display !== 'none') ? 'flex' : 'none'; document.getElementById('btnPreview').classList.toggle('active', showPreview); };
document.getElementById('searchAll').oninput = e => renderAllList(e.target.value);
window.addEventListener('keydown', e => {
  if (document.activeElement.tagName === 'INPUT') return;
  if (e.key === 'ArrowRight') selectExhibit(curIdx + 1);
  else if (e.key === 'ArrowLeft') selectExhibit(curIdx - 1);
  else if (e.key === ' ') { e.preventDefault(); document.getElementById('btnPause').click(); }
});
init();
</script>
</body>
</html>
"""

class CompareHandler(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send(self, code, ctype, data: bytes):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-cache')
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path
        if path in ('/', '/index.html'):
            return self._send(200, 'text/html; charset=utf-8', INDEX_HTML.encode('utf-8'))
        if path == '/api/manifest':
            data = open(MANIFEST_PATH, 'rb').read() if os.path.exists(MANIFEST_PATH) else b'[]'
            return self._send(200, 'application/json', data)
        if path == '/api/all_studies':
            files = sorted(glob.glob(os.path.join(STUDIES_DIR, '*', 'lib', '*.glsl')))
            rels = [os.path.relpath(f, STUDIES_DIR) for f in files if not os.path.basename(f).startswith('00_')]
            return self._send(200, 'application/json', json.dumps(rels).encode('utf-8'))
        if path.startswith('/api/glsl/'):
            rel = urllib.parse.unquote(path[len('/api/glsl/'):])
            full = os.path.normpath(os.path.join(STUDIES_DIR, rel))
            if not full.startswith(os.path.normpath(STUDIES_DIR) + os.sep) or not os.path.isfile(full):
                return self._send(404, 'text/plain', b'Not found')
            return self._send(200, 'text/plain; charset=utf-8', open(full, 'rb').read())
        if path.startswith('/api/preview/'):
            rel = urllib.parse.unquote(path[len('/api/preview/'):])
            full = os.path.normpath(os.path.join(STUDIES_DIR, 'previews', rel))
            if not full.startswith(os.path.normpath(os.path.join(STUDIES_DIR, 'previews')) + os.sep) or not os.path.isfile(full):
                return self._send(404, 'text/plain', b'Not found')
            return self._send(200, 'image/jpeg', open(full, 'rb').read())
        if path.startswith('/vfxlab/'):
            rel = urllib.parse.unquote(path[len('/vfxlab/'):]) or 'index.html'
            full = os.path.normpath(os.path.join(VFXLAB_DIR, rel))
            if not full.startswith(os.path.normpath(VFXLAB_DIR)) or not os.path.isfile(full):
                return self._send(404, 'text/plain', b'Not found')
            ctype = mimetypes.guess_type(full)[0] or 'application/octet-stream'
            return self._send(200, ctype, open(full, 'rb').read())
        return self._send(404, 'text/plain', b'Not found')


def main():
    ap = argparse.ArgumentParser(description='Local WebGL2 comparison viewer for The Aquarium')
    ap.add_argument('--port', type=int, default=8765)
    ap.add_argument('--open', action='store_true', help='Open browser automatically')
    args = ap.parse_args()

    socketserver.TCPServer.allow_reuse_address = True
    with socketserver.TCPServer(('127.0.0.1', args.port), CompareHandler) as httpd:
        url = f'http://127.0.0.1:{args.port}/'
        print(f'Aquarium Browser Compare running at {url}  (Ctrl+C to stop)', flush=True)
        if args.open:
            webbrowser.open(url)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
