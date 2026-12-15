#version 460 core
// Film Engine 2: the camera's lens, distortion and colour fringes (a
// bilinear remap per channel, edges clamped) and vignette
// (Fe2CpuDevice._lens).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uDistortion;
uniform float uCa;
uniform float uVignette;
uniform sampler2D uE;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

// Squared distance from the centre, 1 at the corners.
float radius2(vec2 ij) {
  vec2 c = (uSize - 1.0) / 2.0;
  vec2 d = ij - c;
  return dot(d, d) / dot(c, c);
}

float sample1(vec2 p, int ch) {
  p = clamp(p, vec2(0.0), uSize - 1.0);
  vec2 i0 = min(floor(p), uSize - 2.0);
  vec2 f = p - i0;
  vec4 a = TEXEL(uE, uSize, i0) * (1.0 - f.x) + TEXEL(uE, uSize, i0 + vec2(1.0, 0.0)) * f.x;
  vec4 b = TEXEL(uE, uSize, i0 + vec2(0.0, 1.0)) * (1.0 - f.x) + TEXEL(uE, uSize, i0 + vec2(1.0, 1.0)) * f.x;
  vec4 v = a * (1.0 - f.y) + b * f.y;
  return ch == 0 ? v.r : (ch == 1 ? v.g : v.b);
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  float r2 = radius2(ij);
  vec3 v;
  if (uDistortion != 0.0 || uCa != 0.0) {
    vec2 c = (uSize - 1.0) / 2.0;
    float k = (1.0 + uDistortion * r2) / (1.0 + uDistortion);
    v.r = sample1(c + (ij - c) * (k + uCa), 0);
    v.g = sample1(c + (ij - c) * k, 1);
    v.b = sample1(c + (ij - c) * (k - uCa), 2);
  } else {
    v = TEXEL(uE, uSize, ij).rgb;
  }
  fragColor = vec4(v * exp2(-uVignette * r2), 1.0);
}
