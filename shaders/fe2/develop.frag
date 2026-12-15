#version 460 core
// Film Engine 2: the layer curves and the grain, two crystal populations
// (engine.curve, engine.grain; Fe2CpuDevice._develop).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uRev;
uniform float uMono;
uniform vec3 uGamma;
uniform vec3 uToe;
uniform vec3 uShoulder;
uniform vec3 uDmin;
uniform vec3 uDmax;
uniform float uToeSoft;
uniform float uShSoft;
uniform float uGrain;
uniform vec3 uK;
uniform vec3 uWf;
uniform vec3 uWs;
uniform float uFastUntil;
uniform float uClump;
uniform float uInvF;
uniform float uInvS;
uniform float uMottle;
uniform float uMF;
uniform vec2 uMLow;
uniform float uInvM;
uniform sampler2D uX;
uniform sampler2D uNF;
uniform sampler2D uNS;
uniform sampler2D uM;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

// A low-res image (shrunk by f) read back bilinearly at a full-size pixel
// (fe2/ops.py up, Fe2CpuDevice._up). A macro: samplers can't be passed.
vec2 upU(float f, vec2 low, vec2 ij) {
  return clamp((ij + 0.5) / f - 0.5, vec2(0.0), low - 1.0);
}

vec2 upI0(float f, vec2 low, vec2 ij) {
  return min(floor(upU(f, low, ij)), max(low - 2.0, vec2(0.0)));
}

vec2 upC(float f, vec2 low, vec2 ij, float ox, float oy) {
  vec2 i0 = upI0(f, low, ij);
  vec2 i1 = min(i0 + 1.0, low - 1.0);
  return (vec2(ox > 0.5 ? i1.x : i0.x, oy > 0.5 ? i1.y : i0.y) + 0.5) / low;
}

vec4 upLerp(vec4 a, vec4 b, vec4 c, vec4 d, vec2 fr) {
  vec4 top = a * (1.0 - fr.x) + b * fr.x;
  vec4 bot = c * (1.0 - fr.x) + d * fr.x;
  return top * (1.0 - fr.y) + bot * fr.y;
}

#define UP(s, f, low, ij) upLerp(texture(s, upC(f, low, ij, 0.0, 0.0)), texture(s, upC(f, low, ij, 1.0, 0.0)), \
    texture(s, upC(f, low, ij, 0.0, 1.0)), texture(s, upC(f, low, ij, 1.0, 1.0)), upU(f, low, ij) - upI0(f, low, ij))

float softplus(float u) {
  return u > 0.0 ? u + log(1.0 + exp(-u)) : log(1.0 + exp(u));
}

float sig(float u) {
  return 1.0 / (1.0 + exp(-u));
}

float layerD(float x, float gm, float toe, float sh, float dmin, float dmax, float zf, float zs, float k, float wf,
    float ws) {
  float rise = uToeSoft * softplus((x - toe) / uToeSoft) - uShSoft * softplus((x - sh) / uShSoft);
  float d = uRev > 0.5 ? max(dmax - gm * rise, dmin) : dmin + gm * rise;
  if (uGrain > 0.5) {
    float u = x - toe;
    float pf = sig((u - 0.1) / 0.25);
    float ps = sig((u - uFastUntil - 0.6) / 0.35);
    float lift = 1.0;
    if (uRev > 0.5) {
      pf = 1.0 - pf;
      ps = 1.0 - ps;
    } else {
      float l = 1.0 + 2.5 * sig((0.85 - u) / 0.22) * sig((u - 0.3) / 0.12);
      lift = l * l;
    }
    float gf = pf * (1.0 - 0.9 * pf) * lift;
    float gs = ps * (1.0 - 0.9 * ps);
    if (uClump > 0.0) zs = (zs + uClump * (zs * zs - 1.0)) / sqrt(1.0 + 2.0 * uClump * uClump);
    d += k * (sqrt(wf * gf) * zf + sqrt(ws * gs) * zs);
  }
  return d;
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 x = TEXEL(uX, uSize, ij).rgb;
  vec3 zf = TEXEL(uNF, uSize, ij).rgb * uInvF;
  vec3 zs = TEXEL(uNS, uSize, ij).rgb * uInvS;
  float m = 0.0;
  if (uMottle > 0.0) m = uMottle * UP(uM, uMF, uMLow, ij).r * uInvM;
  float r = layerD(x.r, uGamma.r, uToe.r, uShoulder.r, uDmin.r, uDmax.r, zf.r, zs.r, uK.r, uWf.r, uWs.r) + m;
  vec4 res = vec4(r, r, r, 1.0);
  if (uMono < 0.5) {
    res.g = layerD(x.g, uGamma.g, uToe.g, uShoulder.g, uDmin.g, uDmax.g, zf.g, zs.g, uK.g, uWf.g, uWs.g) + m;
    res.b = layerD(x.b, uGamma.b, uToe.b, uShoulder.b, uDmin.b, uDmax.b, zf.b, zs.b, uK.b, uWf.b, uWs.b) + m;
  }
  fragColor = res;
}
