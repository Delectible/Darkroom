#version 460 core
// Film Engine 2: a box average of f x f pixels, edges clamped
// (Fe2CpuDevice._down).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uF;
uniform vec2 uSrc;
uniform sampler2D uIn;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  ij = min(ij, uSize - 1.0);
  vec4 acc = vec4(0.0);
  for (int j = 0; j < 16; j++) {
    if (float(j) < uF) {
      for (int i = 0; i < 16; i++) {
        if (float(i) < uF) {
          vec2 q = min(ij * uF + vec2(float(i), float(j)), uSrc - 1.0);
          acc += TEXEL(uIn, uSrc, q);
        }
      }
    }
  }
  fragColor = acc / (uF * uF);
}
