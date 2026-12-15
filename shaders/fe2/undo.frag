#version 460 core
// Film Engine 2: undo the phone's tone-mapping (engine.undo_phone;
// Fe2CpuDevice._undo): rolled-off and clipped highlights given back their
// energy, bright saturated colours extended. Alpha: log2 luminance.
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uCoreF;
uniform vec2 uCoreLow;
uniform float uSoftF;
uniform vec2 uSoftLow;
uniform sampler2D uA;
uniform sampler2D uCore;
uniform sampler2D uSoft;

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

float smooth3(float v, float lo, float hi) {
  float t = clamp((v - lo) / (hi - lo), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

const vec3 REC = vec3(0.2126, 0.7152, 0.0722);

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec4 a = TEXEL(uA, uSize, ij);
  vec3 lin = a.rgb;
  float c = smooth3(dot(lin, REC), 0.72, 0.98);
  float co = UP(uCore, uCoreF, uCoreLow, ij).a;
  float gain = 1.0 + 1.2 * c * c + 5.0 * a.a * co * co;
  vec3 soft = UP(uSoft, uSoftF, uSoftLow, ij).rgb;
  float mx = max(soft.r, max(soft.g, soft.b));
  float mn = min(soft.r, min(soft.g, soft.b));
  float sat = (mx - mn) / max(mx, 1e-4);
  vec3 o;
  o.r = lin.r * gain * (1.0 + 0.7 * smooth3(soft.r, 0.86, 0.99) * smooth3(lin.r, 0.45, 0.8) * sat);
  o.g = lin.g * gain * (1.0 + 0.7 * smooth3(soft.g, 0.86, 0.99) * smooth3(lin.g, 0.45, 0.8) * sat);
  o.b = lin.b * gain * (1.0 + 0.7 * smooth3(soft.b, 0.86, 0.99) * smooth3(lin.b, 0.45, 0.8) * sat);
  fragColor = vec4(o, log2(max(dot(o, REC), 1e-4)));
}
