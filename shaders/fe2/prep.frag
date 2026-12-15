#version 460 core
// Film Engine 2: the 8-bit picture to linear light (or a linear one as
// is), and how clipped it is in alpha (Fe2CpuDevice._prep).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uLinear;
uniform sampler2D uIn;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

float smooth3(float v, float lo, float hi) {
  float t = clamp((v - lo) / (hi - lo), 0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

const vec3 REC = vec3(0.2126, 0.7152, 0.0722);

float lin1(float v) {
  return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4);
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 v = TEXEL(uIn, uSize, ij).rgb;
  if (uLinear < 0.5) v = vec3(lin1(v.r), lin1(v.g), lin1(v.b));
  fragColor = vec4(v, smooth3(dot(v, REC), 0.90, 0.99));
}
