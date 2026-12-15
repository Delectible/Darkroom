#version 460 core
// Film Engine 2: the phone's large-scale contrast put back, the light's
// cast as the film sees it, and the colour filter glass (glass.apply;
// Fe2CpuDevice._light). Alpha: how far over the glow threshold.
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uBaseF;
uniform vec2 uBaseLow;
uniform float uPhone;
uniform float uRef;
uniform vec3 uMult;
uniform float uGlass;
uniform float uMono;
uniform float uVivid;
uniform float uIr;
uniform float uEdgeFrom;
uniform float uGlowFrom;
uniform vec4 uMidA;
uniform vec4 uMidB;
uniform vec4 uMidC;
uniform vec4 uRimA;
uniform vec4 uRimB;
uniform vec4 uRimC;
uniform sampler2D uB;
uniform sampler2D uBase;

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

const vec3 REC = vec3(0.2126, 0.7152, 0.0722);

// glass.through: white + one secondary + one primary, each through its
// (spectrum, layer) pair. e: what the 12 pairs let through.
vec3 through(vec3 v, vec4 ea, vec4 eb, vec4 ec) {
  float r = v.r, g = v.g, b = v.b;
  float m = min(min(r, g), b);
  vec3 o = m * ea.xyz;
  bool rmin = r <= g && r <= b;
  bool gmin = !rmin && g <= b;
  bool bmin = !rmin && !gmin;
  float second = rmin ? min(g, b) : (gmin ? min(r, b) : min(r, g));
  float k = second - m;
  o.r += k * (gmin ? eb.y : (bmin ? eb.w : 0.0));
  o.g += k * (rmin ? ea.w : (bmin ? ec.x : 0.0));
  o.b += k * (rmin ? eb.x : (gmin ? eb.z : 0.0));
  float p = max(max(r, g), b) - second;
  bool isR = r >= g && r >= b;
  bool isG = !isR && g >= b;
  bool isB = !isR && !isG;
  o.r += p * (isR ? ec.y : 0.0);
  o.g += p * (isG ? ec.z : 0.0);
  o.b += p * (isB ? ec.w : 0.0);
  return o;
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 lin = TEXEL(uB, uSize, ij).rgb;
  float k = 1.0;
  if (uPhone > 0.5) k = exp2(0.28 * (UP(uBase, uBaseF, uBaseLow, ij).a - uRef));
  lin = lin * k * uMult;
  vec4 res = vec4(lin, 0.0);
  if (uGlass > 0.5) {
    vec2 c = (uSize - 1.0) / 2.0;
    vec2 d = ij - c;
    float rad = sqrt(dot(d, d) / dot(c, c));
    float xm = clamp((rad - uEdgeFrom) / (1.0 - uEdgeFrom), 0.0, 1.0);
    float mixv = xm * xm * (3.0 - 2.0 * xm);
    vec3 o = through(lin, uMidA, uMidB, uMidC) * (1.0 - mixv) + through(lin, uRimA, uRimB, uRimC) * mixv;
    if (uMono > 0.5 && uIr > 0.0) {
      float leaf = max(lin.g - max(lin.r, lin.b), 0.0) / (lin.g + 1e-4);
      o += vec3(uIr * leaf * lin.g * uMidA.y);
    }
    if (uMono < 0.5 && uVivid > 0.0) {
      float y = dot(o, REC);
      o = max(vec3(y) + (o - vec3(y)) * (1.0 + uVivid), vec3(0.0));
    }
    res = vec4(o, max(max(max(lin.r, lin.g), lin.b) - uGlowFrom, 0.0));
  }
  fragColor = res;
}
