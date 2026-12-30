// Film Engine 2 in WebGL2: the app's own shaders (shaders/fe2/*.frag, put
// in by build.py) and a port of Fe2Frame + Fe2Program (lib/core/processing/fe2).
// check.js holds it to the same reference pictures as the app's engines.

const LOG2OF10 = Math.log10(2);
const softplus = (u) => (u > 0 ? u + Math.log(1 + Math.exp(-u)) : Math.log(1 + Math.exp(u)));
const sigmoid = (u) => 1 / (1 + Math.exp(-u));
const clamp = (v, a, b) => Math.min(b, Math.max(a, v));
const three = (f) => [f(0), f(1), f(2)];

// ---------------------------------------------------------------- one shot's numbers (Fe2Frame)
class Frame {
  constructor(pack, st, shot, width, height) {
    Object.assign(this, { pack, st, shot, width, height });
    const cam = st.camera;
    this.mono = st.type === 'mono';
    this.reversal = st.type === 'slide' || st.type === 'instant';
    const n = (this.layers = this.mono ? 1 : 3);
    this.short = Math.min(width, height);
    this.pxMm = this.short / st.frame_mm;
    this.pxUm = 1000 / this.pxMm;
    const g = (this.g = shot.glass ? st.glass[shot.glass] : null);
    const cast = pack.lights[shot.flash ? 'day' : shot.light];
    const film = pack.lights[st.balance === 'tungsten' ? 'tungsten' : 'day'];
    const recorded = three((c) => cast[c] - film[c]);
    this.castMult = three((c) => 2 ** (cast[c] * 0.7 - film[c]));

    const glassCast = g && three((c) => g.mid[c] / Math.LN2);
    const glassFactor = g ? -Math.log2(pack.rec709.reduce((t, r, c) => t + r * Math.exp(g.mid[c]), 0)) : 0;
    const iso = Math.log2(st.iso / 100);
    const lo = Math.log2(cam.aperture ** 2 / cam.slowest) - iso;
    let err;
    if (cam.mode === 'fixed') err = (shot.ev ?? lo) - glassFactor - lo + cam.bias;
    else {
      const hi = Math.log2(cam.smallest ** 2 / cam.fastest) - iso;
      const set = shot.ev == null ? 0 : shot.ev - glassFactor;
      err = shot.ev == null ? cam.bias : set - clamp(set, lo, hi) + cam.bias;
    }
    if (shot.flash) err = cam.bias;
    const exposure = clamp(err, -3, 5);
    this.exposureMult = 2 ** (exposure + glassFactor);
    this.paperGamma = (this.mono && g?.paper_gamma) || st.paper_gamma;
    this.paperT0 = (this.mono && g?.paper_t0) || st.paper_t0;

    const lift = clamp(st.lab_exposure * exposure, -st.lab_range, st.lab_range);
    if (!this.reversal) {
      const alpha = recorded[0] - recorded[2] > 0 ? st.lab_colour : st.lab_cool;
      const grey = three((c) => {
        const tilt = alpha * recorded[c] + (g ? st.lab_glass * (glassCast[c] + glassFactor) : 0);
        return pack.grey * 2 ** (lift + (this.mono ? 0 : tilt));
      });
      const x = this.expose(...grey);
      this.printer = Array.from({ length: n }, (_, c) => this.curve(x[c], c));
      this.shift = [0, 0, 0];
      this.base = 0;
    } else {
      this.printer = [0, 0, 0];
      const frac = Math.abs(exposure) > 1e-3 ? lift / exposure : 0;
      this.shift = three((c) => (this.curve(exposure * LOG2OF10, c) - this.curve(0, c)) * frac);
      this.base = Math.min(...st.dmin);
    }
    this.dyes = st.dyes.map((r) => r.map((v) => v / (r[0] + r[1] + r[2])));
    const black = this.finish(this.look(this.reversal ? st.dmax : st.dmin));
    const mean = (black[0] + black[1] + black[2]) / 3;
    this.blackPoint = black.map((b) => b + st.black_tint * (mean - b));

    this.grainSigma = (st.rms / 1000) * Math.sqrt(1810 / this.pxUm ** 2);
    this.grainSizes = st.grain_um.map((u) => u / this.pxUm);
    this.wf = [0, 0, 0];
    this.ws = [0, 0, 0];
    for (let c = 0; c < n; c++) {
      const [pf, ps] = this.pops(-st.toe[c]);
      this.wf[c] = st.fast_share / Math.max(pf, 1e-4);
      this.ws[c] = (1 - st.fast_share) / Math.max(ps, 1e-4);
    }
  }

  expose(r, g, b) {
    const st = this.st;
    const fold = (e) => 0.5 * (e + Math.sqrt(e * e + 1e-6));
    const lay = (m) => Math.log10(Math.max(fold(m[0] * r + m[1] * g + m[2] * b), 1e-6) / this.pack.grey);
    if (this.mono) return three(() => lay(st.mono_weights));
    const x = three((c) => lay(st.matrix[c]));
    if (st.interimage === 0) return x;
    const t = (st.toe[0] + st.toe[1] + st.toe[2]) / 3;
    const n = Math.max(Math.min(x[0], x[1]), Math.min(Math.max(x[0], x[1]), x[2]));
    const w = sigmoid((n - t - 0.9) / 0.35) / sigmoid((-t - 0.9) / 0.35);
    const y = x.map((v) => n + (1 + st.interimage * w) * (v - n));
    return three((c) => y[c] - w * y.reduce((s, v, j) => s + Math.max(v - y[c], 0) * st.inhibit[c][j], 0));
  }

  curve(x, c) {
    const s = this.st;
    const rise =
      s.toe_soft * softplus((x - s.toe[c]) / s.toe_soft) -
      s.shoulder_soft * softplus((x - s.shoulder[c]) / s.shoulder_soft);
    return this.reversal ? Math.max(s.dmax[c] - s.gamma[c] * rise, s.dmin[c]) : s.dmin[c] + s.gamma[c] * rise;
  }

  look(d) {
    const s = this.st;
    if (this.reversal) return three((c) => d[c] - this.shift[c] - this.base);
    return this.printer.map((p, c) => {
      const x = -(d[c] - p), g = this.paperGamma[c], t0 = this.paperT0[c];
      const span = (s.paper_dmax - s.paper_dmin) / g;
      return g * (s.paper_toe * softplus((x - t0) / s.paper_toe) -
        s.paper_shoulder * softplus((x - t0 - span) / s.paper_shoulder));
    });
  }

  finish(v) {
    const t = this.st.tint, m = this.dyes;
    if (this.mono) return three((c) => v[0] + t[c]);
    return three((c) => m[c][0] * v[0] + m[c][1] * v[1] + m[c][2] * v[2] + t[c]);
  }

  pops(u) {
    let pf = sigmoid((u - 0.1) / 0.25), ps = sigmoid((u - this.st.fast_until - 0.6) / 0.35), lift = 1;
    if (this.reversal) [pf, ps] = [1 - pf, 1 - ps];
    else lift = (1 + 2.5 * sigmoid((0.85 - u) / 0.22) * sigmoid((u - 0.3) / 0.12)) ** 2;
    return [pf * (1 - 0.9 * pf) * lift, ps * (1 - 0.9 * ps)];
  }

  whiteGain(white) {
    const w = this.st.scan_white;
    return w === 0 ? 1 : clamp(w / Math.max(white, 1e-4), 1, 1.26);
  }
}

// ---------------------------------------------------------------- the noise tile (Fe2Noise)
const Noise = {
  hash(x) {
    x = Math.imul(x ^ (x >>> 16), 0x7feb352d);
    x = Math.imul(x ^ (x >>> 15), 0x846ca68b);
    return (x ^ (x >>> 16)) >>> 0;
  },
  offset(seed, k) {
    const h = Noise.hash((seed * 4 + k) >>> 0);
    return [h & 1023, (h >>> 10) & 1023];
  },
  // three normals a pixel on top, the fourth in the bottom half
  tile() {
    const n = 1024 * 1024, out = new Float32Array(n * 8), z = [0, 0, 0, 0];
    for (let p = 0; p < n; p++) {
      for (let j = 0; j < 2; j++) {
        const i = p * 2 + j;
        const r = Math.sqrt(-2 * Math.log(((Noise.hash(i * 2) >>> 8) + 0.5) / 16777216));
        const t = (2 * Math.PI * (Noise.hash(i * 2 + 1) >>> 8)) / 16777216;
        z[j * 2] = r * Math.cos(t);
        z[j * 2 + 1] = r * Math.sin(t);
      }
      out.set([z[0], z[1], z[2], 1], p * 4);
      out.set([z[3], 0, 0, 1], (n + p) * 4);
    }
    return out;
  },
};

function noiseStd(sigma) {
  if (sigma < 0.25) return 1;
  let s = 0, q = 0;
  const r = Math.ceil(3 * sigma), k = [];
  for (let i = -r; i <= r; i++) s += k[k.push(Math.exp((-i * i) / (2 * sigma * sigma))) - 1];
  for (const v of k) q += (v / s) ** 2;
  return q;
}

function percentile(v, q) {
  v.sort();
  const pos = (q / 100) * (v.length - 1), lo = Math.floor(pos), hi = Math.min(lo + 1, v.length - 1);
  return v[lo] + (v[hi] - v[lo]) * (pos - lo);
}

// ---------------------------------------------------------------- WebGL2 helpers
const VERTEX = `#version 300 es
void main() {
  vec2 p = vec2(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0);
  gl_Position = vec4(p, 0.0, 1.0);
}`;

/** A Flutter .frag as a WebGL2 program; its uniforms are set in the order they are declared. */
function program(gl, source, fragCoord = 'gl_FragCoord') {
  const body = source.replace(/^#version.*$/m, '').replace(/^#include.*$/gm, '')
    .replace(/^precision .*$/gm, '').replace(/FlutterFragCoord\(\)/g, fragCoord);
  const text = `#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2D;\n${body}`;
  const p = gl.createProgram();
  for (const [type, src] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, text]]) {
    const s = gl.createShader(type);
    gl.shaderSource(s, src);
    gl.compileShader(s);
    gl.attachShader(p, s);
    gl.deleteShader(s);
  }
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) {
    const logs = (gl.getAttachedShaders(p) || []).map((s) => gl.getShaderInfoLog(s)).join(' ');
    throw new Error(`shader: ${gl.getProgramInfoLog(p)} ${logs}`);
  }
  const floats = [], samplers = [];
  for (const [, type, name] of source.matchAll(/^uniform (\w+) (\w+);/gm)) {
    const at = gl.getUniformLocation(p, name);
    if (type === 'sampler2D') samplers.push(at);
    else floats.push([at, type === 'float' ? 1 : +type.slice(3)]);
  }
  return { p, floats, samplers };
}

function setUniforms(gl, prog, values, textures) {
  gl.useProgram(prog.p);
  let i = 0;
  for (const [at, n] of prog.floats) {
    gl[`uniform${n}fv`](at, values.slice(i, i + n));
    i += n;
  }
  if (i !== values.length) throw new Error(`uniforms: ${values.length} given, ${i} wanted`);
  prog.samplers.forEach((at, k) => {
    gl.activeTexture(gl.TEXTURE0 + k);
    gl.bindTexture(gl.TEXTURE_2D, textures[k]);
    gl.uniform1i(at, k);
  });
}

function texture(gl, filter = gl.NEAREST, wrap = gl.CLAMP_TO_EDGE) {
  const t = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, t);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, filter);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, wrap);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, wrap);
  return t;
}

// ---------------------------------------------------------------- the engine (Fe2Program)
class Engine {
  /** precision: 'full' (32-bit floats), 'half' (16-bit), or 'auto': full where the phone can draw it. */
  constructor(gl, shaders, precision = 'auto') {
    this.gl = gl;
    this.vao = gl.createVertexArray();
    this.fbo = gl.createFramebuffer();
    this.pool = [];
    const float = !!gl.getExtension('EXT_color_buffer_float');
    const half = float || !!gl.getExtension('EXT_color_buffer_half_float');
    this.can = { full: float && this.draws(gl.RGBA32F), half: half && this.draws(gl.RGBA16F) };
    this.precision = precision === 'half' || !this.can.full ? 'half' : 'full';
    if (!this.can[this.precision]) throw new Error('This browser can’t draw float pictures (no EXT_color_buffer_float).');
    this.kernels = {};
    for (const [k, src] of Object.entries(shaders)) this.kernels[k] = program(gl, src);
    this.tile = { w: 1024, h: 2048, t: texture(gl), keep: true };
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA32F, 1024, 2048, 0, gl.RGBA, gl.FLOAT, Noise.tile());
  }

  /** Whether a texture of this format can be drawn into and read back. */
  draws(format) {
    const gl = this.gl, t = texture(gl);
    gl.texStorage2D(gl.TEXTURE_2D, 1, format, 4, 4);
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.fbo);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
    let ok = gl.checkFramebufferStatus(gl.FRAMEBUFFER) === gl.FRAMEBUFFER_COMPLETE;
    if (ok) {
      gl.clearBufferfv(gl.COLOR, 0, [3.25, -2, 0.5, 1]);
      const px = new Float32Array(4);
      gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.FLOAT, px);
      ok = px[0] === 3.25 && px[1] === -2;
    }
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.deleteTexture(t);
    while (gl.getError() && !gl.isContextLost());
    return ok;
  }

  image(w, h, format) {
    const i = this.pool.findIndex((x) => x.w === w && x.h === h && x.format === format);
    if (i >= 0) return this.pool.splice(i, 1)[0];
    const gl = this.gl, t = texture(gl);
    gl.texStorage2D(gl.TEXTURE_2D, 1, format, w, h);
    this.bytes += w * h * (format === gl.RGBA32F ? 16 : format === gl.RGBA16F ? 8 : 4);
    return { w, h, format, t };
  }

  free(img) {
    if (img && !img.keep && !this.pool.includes(img)) this.pool.push(img);
  }

  /** The 8-bit picture: a canvas, bitmap or ImageData, top row first. */
  source(pic, w, h) {
    const gl = this.gl, t = texture(gl);
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, pic);
    this.bytes += w * h * 4;
    return { w, h, t, format: -1 };
  }

  run(k, inputs, u, w, h) {
    const gl = this.gl;
    const out = this.image(w, h, k === 'scan' ? gl.RGBA8 : this.precision === 'full' ? gl.RGBA32F : gl.RGBA16F);
    const t0 = performance.now();
    gl.bindVertexArray(this.vao);
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.fbo);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, out.t, 0);
    gl.viewport(0, 0, w, h);
    gl.disable(gl.BLEND);
    gl.disable(gl.DITHER);
    setUniforms(gl, this.kernels[k], [w, h, ...u], inputs.map((i) => i.t));
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    this.passes++;
    // A big pass is finished before the next (one pixel read back), as in
    // the app: honest times, and no single job long enough for the browser
    // to give up on.
    if (w * h > 1 << 18) {
      if (k === 'scan') gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(4));
      else gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.FLOAT, new Float32Array(4));
      this.steps.push([k, performance.now() - t0]);
    }
    if (gl.isContextLost()) throw new Error('The browser took the graphics chip away (out of memory, or too slow).');
    return out;
  }

  read(img) {
    const gl = this.gl;
    gl.bindFramebuffer(gl.FRAMEBUFFER, this.fbo);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, img.t, 0);
    const eight = img.format === gl.RGBA8;
    const out = eight ? new Uint8ClampedArray(img.w * img.h * 4) : new Float32Array(img.w * img.h * 4);
    gl.readPixels(0, 0, img.w, img.h, gl.RGBA, eight ? gl.UNSIGNED_BYTE : gl.FLOAT, out);
    return out;
  }

  /** A low-res image (shrunk by f) read back at full size (Fe2CpuDevice._up). */
  up(low, f, w, h) {
    const s = this.read(low);
    if (f === 1) return s;
    const axis = (n, ln) => Array.from({ length: n }, (_, x) => {
      const u = clamp((x + 0.5) / f - 0.5, 0, ln - 1), i = ln > 1 ? Math.min(Math.floor(u), ln - 2) : 0;
      return [i, Math.min(i + 1, ln - 1), u - i];
    });
    const xs = axis(w, low.w), ys = axis(h, low.h), out = new Float32Array(w * h * 4);
    for (let y = 0, o = 0; y < h; y++) {
      const [y0, y1, fy] = ys[y], p = y0 * low.w, q = y1 * low.w;
      for (let x = 0; x < w; x++) {
        const [x0, x1, fx] = xs[x], a = (p + x0) * 4, b = (p + x1) * 4, c = (q + x0) * 4, d = (q + x1) * 4;
        for (let k = 0; k < 4; k++, o++)
          out[o] = (s[a + k] * (1 - fx) + s[b + k] * fx) * (1 - fy) + (s[c + k] * (1 - fx) + s[d + k] * fx) * fy;
      }
    }
    return out;
  }

  gauss(img, sigma) {
    const top = Math.max(...sigma);
    if (top < 0.25) return img;
    const r = Math.ceil(3 * top), wts = new Array(19 * 4).fill(0);
    if (r > 18) throw new Error(`blur too wide: ${r}`);
    sigma.forEach((s, k) => {
      if (s < 0.25) return (wts[k] = 1);
      const g = Array.from({ length: r + 1 }, (_, i) => Math.exp((-i * i) / (2 * s * s)));
      const sum = g.reduce((a, v, i) => a + (i ? 2 * v : v), 0);
      g.forEach((v, i) => (wts[i * 4 + k] = v / sum));
    });
    const hp = this.run('blur', [img], [1, 0, ...wts, r], img.w, img.h);
    const vp = this.run('blur', [hp], [0, 1, ...wts, r], img.w, img.h);
    this.free(hp);
    return vp;
  }

  wide(img, sigma) {
    if (sigma < 0.25) return [img, 1];
    let k = 1, low = img;
    while (sigma / (2 * k) >= 3 && k < 16) k *= 2;
    if (k > 1) low = this.run('down', [img], [k, img.w, img.h], Math.ceil(img.w / k), Math.ceil(img.h / k));
    const out = this.gauss(low, new Array(4).fill(sigma / k));
    if (low !== img && out !== low) this.free(low);
    return [out, k];
  }

  /**
   * The chain. meter null: this is the small metering copy, and the
   * whole-frame numbers are worked out on the way. A generator: it yields
   * between stages so the page can breathe.
   */
  *render(src, f, { linear = false, seed = 0, meter = null }) {
    const { st, g, pack, short, mono, width: w, height: h } = f, cam = st.camera, n = f.layers;
    const run = (k, inputs, u) => this.run(k, inputs, u, w, h);
    const lowU = (img, k) => [k, img.w, img.h];
    const free = (img, ...keep) => { if (!keep.includes(img)) this.free(img); };
    const lay = (v) => three((c) => v[Math.min(c, n - 1)]);
    let { ref, mean, white } = meter ?? { ref: 0, mean: [0, 0, 0], white: 0 };

    // undo the phone's own processing
    const a = run('prep', [src], [linear ? 1 : 0]);
    const [core, kc] = this.wide(a, short * 0.004), [soft, ks] = this.wide(a, short * 0.012);
    const b = run('undo', [a, core, soft], [...lowU(core, kc), ...lowU(soft, ks)]);
    free(core, a);
    free(soft, a);
    free(a);
    yield;
    let base = b, kb = 1;
    if (f.shot.phone) {
      [base, kb] = this.wide(b, short * 0.04);
      if (!meter) ref = percentile(this.up(base, kb, w, h).filter((_, i) => i % 4 === 3), 50);
    }

    // the light's cast, the glass
    const c = run('light', [b, base], [
      ...lowU(base, kb), f.shot.phone ? 1 : 0, ref, ...f.castMult, g ? 1 : 0, mono ? 1 : 0,
      g?.vivid ?? 0, g?.mono_ir ?? 0, pack.glass.edge_from, pack.glass.glow_from,
      ...(g ? g.mid.map(Math.exp) : new Array(12).fill(1)), ...(g ? g.rim.map(Math.exp) : new Array(12).fill(1)),
    ]);
    free(base, b);
    free(b);
    let e = c;
    if (g) {
      const [bright, kg] = this.wide(c, pack.glass.glow_size * short);
      e = run('glow', [c, bright], [...lowU(bright, kg), ...three((i) => pack.glass.glow * g.glow_tint[i])]);
      free(bright, c);
      free(c);
      if (mono && g.mono_glow > 0) {
        const dd = e, [sl, km] = this.wide(dd, 0.015 * short);
        e = run('soft', [dd, sl], [...lowU(sl, km), g.mono_glow]);
        free(sl, dd);
        free(dd);
      }
    }

    // the lens
    const lf = run('lens', [e], [cam.distortion, cam.lateral_ca, cam.vignette]);
    free(e);
    let glow = null, kgl = 1;
    if (cam.glow > 0) [glow, kgl] = this.wide(lf, cam.glow_mm * f.pxMm);
    if (!meter) {
      const m = this.read(lf), gl = glow && this.up(glow, kgl, w, h);
      mean = three((k) => {
        let s = 0;
        for (let i = k; i < m.length; i += 4) s += m[i] + (gl ? cam.glow * gl[i] : 0);
        return s / (w * h);
      });
    }
    const lg = run('lens2', [lf, glow ?? lf], [...lowU(glow ?? lf, kgl), cam.glow, cam.glare, ...mean, f.exposureMult]);
    free(glow, lf);
    free(lf);
    yield;

    // halation
    let hh = lg;
    const hal = mono ? three(() => st.halation[0]) : st.halation;
    if (hal.some((v) => v !== 0)) {
      const s = (st.halation_um / 1000) * f.pxMm;
      const src = st.halation_all < 1 ? run('spill', [lg], [st.halation_all, ...st.halation_from]) : lg;
      const hs = st.halation_reach.map((m) => this.wide(src, m * s));
      if (!hs.some((x) => x[0] === src)) free(src, lg);
      hh = run('halation', [lg, ...hs.map((x) => x[0])], [...hs.flatMap((x) => lowU(...x)), ...hal]);
      hs.forEach((x) => free(x[0], lg));
      free(lg);
    }
    yield;

    // sharpness: lens and emulsion, softer to the corners
    const sig = (lens) => {
      const fc = three((ch) => 1 / Math.sqrt(1 / st.f50[Math.min(ch, st.f50.length - 1)] ** 2 + 1 / lens ** 2));
      return [0.085, 0.26].map((m) => [...fc.map((v) => (m / v) * f.pxMm), 0]);
    };
    const edge = cam.lens_f50_edge < cam.lens_f50, [s1, s2] = sig(cam.lens_f50);
    const c1 = this.gauss(hh, s1), c2 = this.gauss(hh, s2);
    yield;
    let e1 = c1, e2 = c2;
    if (edge) [e1, e2] = sig(cam.lens_f50_edge).map((s) => this.gauss(hh, s));
    const ii = run('sharp', [c1, c2, e1, e2], [edge ? 1 : 0]);
    new Set([c1, c2, e1, e2]).forEach((x) => free(x, hh));
    free(hh);
    yield;

    // the emulsion
    const t = (st.toe[0] + st.toe[st.toe.length > 1 ? 1 : 0] + st.toe[st.toe.length > 2 ? 2 : 0]) / 3;
    const x = run('expose', [ii], [
      mono ? 1 : 0, ...st.mono_weights, ...st.matrix.flat(), mono ? 0 : st.interimage, t,
      sigmoid((-t - 0.9) / 0.35), ...st.inhibit.flat(),
    ]);
    free(ii);
    let nf = null, ns = null, mot = null;
    const grain = !!meter && st.rms > 0;
    if (grain) {
      const field = (k, size) => {
        const z = run('noise', [this.tile], [...Noise.offset(seed, k), st.grain_shared, n === 1 ? 1 : 0]);
        const out = this.gauss(z, new Array(4).fill(size));
        free(z, out);
        return out;
      };
      nf = field(0, f.grainSizes[0]);
      ns = field(1, f.grainSizes[1]);
      if (st.mottle > 0) {
        const z = this.run('noise', [this.tile], [...Noise.offset(seed, 2), 1, 1], Math.ceil(w / 16), Math.ceil(h / 16));
        mot = this.gauss(z, [3, 3, 3, 3]);
        free(z, mot);
      }
    }
    yield;
    const dn = run('develop', [x, nf ?? x, ns ?? x, mot ?? x], [
      f.reversal ? 1 : 0, mono ? 1 : 0, ...lay(st.gamma), ...lay(st.toe), ...lay(st.shoulder), ...lay(st.dmin),
      ...lay(st.dmax), st.toe_soft, st.shoulder_soft, grain ? 1 : 0,
      ...three((ch) => f.grainSigma * (n > 1 ? st.grain_layers[ch] : 1)), ...lay(f.wf), ...lay(f.ws),
      st.fast_until, st.clump, 1 / noiseStd(f.grainSizes[0]), 1 / noiseStd(f.grainSizes[1]),
      mot ? st.mottle : 0, mot ? 16 : 1, (mot ?? x).w, (mot ?? x).h, 1 / noiseStd(3),
    ]);
    [nf, ns, mot, x].forEach((i) => free(i));

    // edge effects, then the print or the slide itself
    const db = st.adjacency > 0 ? this.gauss(dn, new Array(4).fill(st.adjacency_um / f.pxUm)) : dn;
    const v = run('view', [dn, db], [
      db === dn ? 0 : st.adjacency, f.reversal ? 0 : 1, mono ? 1 : 0, ...lay(f.printer), ...lay(f.paperGamma),
      ...lay(f.paperT0), ...lay(f.paperGamma).map((y) => (st.paper_dmax - st.paper_dmin) / y),
      st.paper_toe, st.paper_shoulder, ...f.shift, f.base, ...f.dyes.flat(), ...st.tint,
    ]);
    free(db, dn);
    free(dn);
    yield;

    // the scanner
    const v1 = this.gauss(v, new Array(4).fill(0.1874 / st.scan_f50));
    free(v, v1);
    const v2 = st.scan_sharpen > 0 ? this.gauss(v1, [1.2, 1.2, 1.2, 1.2]) : v1;
    const lb = f.blackPoint.map((y) => 10 ** -y);
    if (!meter && st.scan_white > 0) {
      const p = this.read(v1), q = this.read(v2), y = new Float64Array(w * h);
      for (let i = 0; i < y.length; i++)
        for (let k = 0; k < 3; k++) {
          const d = p[i * 4 + k] + st.scan_sharpen * (p[i * 4 + k] - q[i * 4 + k]);
          y[i] += [0.2126, 0.7152, 0.0722][k] * Math.max((10 ** -d - lb[k]) / (1 - lb[k]), 0);
        }
      white = percentile(y, 99.5);
    }
    const tone = mono ? g?.tone : null;
    const out = run('scan', [v1, v2, this.tile], [
      st.scan_sharpen, ...lb, f.whiteGain(white), st.scan_black, tone ? 1 : 0,
      ...(tone?.[0] ?? [1, 1, 1]), ...(tone?.[1] ?? [1, 1, 1]), ...Noise.offset(seed, 3),
    ]);
    free(v2, v1);
    free(v1);
    return { out, meter: meter ?? { ref, mean, white } };
  }

  /** Runs a render, letting the page draw every so often. */
  async drive(steps, onStep) {
    let last = performance.now();
    for (;;) {
      const r = steps.next();
      if (r.done) return r.value;
      if (performance.now() - last > 60) {
        onStep?.(this.passes);
        await new Promise((ok) => setTimeout(ok, 0));
        last = performance.now();
      }
    }
  }

  /** Develops a w x h picture; the pixels (RGBA, top row first) and how it went. */
  async develop(pic, w, h, { pack, stock, shot, seed, proxy, onStep }) {
    const gl = this.gl, st = pack.stocks[stock];
    Object.assign(this, { passes: 0, steps: [], bytes: 0 });
    const t0 = performance.now();
    try {
      const src = this.source(pic, w, h);
      // the meter: the chain on a small copy
      const k = Math.max(1, Math.floor(Math.min(w, h) / (proxy ?? pack.proxy)));
      const lw = Math.ceil(w / k), lh = Math.ceil(h / k);
      const lin = this.run('prep', [src], [0], w, h);
      const small = this.run('down', [lin], [k, w, h], lw, lh);
      this.free(lin);
      const m = await this.drive(this.render(small, new Frame(pack, st, shot, lw, lh), { linear: true }), onStep);
      this.free(small);
      this.free(m.out);
      const t1 = performance.now();
      const r = await this.drive(this.render(src, new Frame(pack, st, shot, w, h), { seed, meter: m.meter }), onStep);
      const pixels = this.read(r.out);
      this.free(r.out);
      gl.deleteTexture(src.t);
      const err = gl.getError();
      if (err && !gl.isContextLost()) throw new Error(`WebGL error ${err}`);
      if (gl.isContextLost()) throw new Error('The browser took the graphics chip away (out of memory, or too slow).');
      return { pixels, meter: m.meter, ms: { meter: t1 - t0, develop: performance.now() - t1 }, bytes: this.bytes,
        passes: this.passes, steps: this.steps };
    } finally {
      this.pool.forEach((i) => gl.deleteTexture(i.t));
      this.pool = [];
      gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    }
  }
}
