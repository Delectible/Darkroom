#version 460 core
// Film Engine 2: one direction of a Gaussian, one sigma per channel, radius
// uR (at most 18), edges clamped; a sigma under 0.25 leaves its channel
// alone (Fe2CpuDevice._blur).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uDir;
uniform vec4 uSigma;
uniform vec4 uNorm;
uniform float uR;
uniform sampler2D uIn;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec4 s = max(uSigma, vec4(0.25));
  vec4 inv = 1.0 / (2.0 * s * s);
  vec4 small = vec4(lessThan(uSigma, vec4(0.25)));
  vec4 acc = vec4(0.0);
  for (int k = -18; k <= 18; k++) {
    float i = float(k);
    if (abs(i) <= uR) {
      vec2 q = clamp(ij + uDir * i, vec2(0.0), uSize - 1.0);
      vec4 g = exp(-i * i * inv) * uNorm;
      vec4 wt = mix(g, vec4(i == 0.0 ? 1.0 : 0.0), small);
      acc += TEXEL(uIn, uSize, q) * wt;
    }
  }
  fragColor = acc;
}
