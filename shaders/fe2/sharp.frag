#version 460 core
// Film Engine 2: lens + emulsion sharpness, two Gaussians per layer, the
// softer edge lens towards the corners (Fe2CpuDevice._sharp).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uEdge;
uniform sampler2D uC1;
uniform sampler2D uC2;
uniform sampler2D uE1;
uniform sampler2D uE2;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

// Squared distance from the centre, 1 at the corners.
float radius2(vec2 ij) {
  vec2 c = (uSize - 1.0) / 2.0;
  vec2 d = ij - c;
  return dot(d, d) / dot(c, c);
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 c = 0.38 * TEXEL(uC1, uSize, ij).rgb + 0.62 * TEXEL(uC2, uSize, ij).rgb;
  if (uEdge > 0.5) {
    float e = clamp(radius2(ij), 0.0, 1.0);
    c = c * (1.0 - e) + (0.38 * TEXEL(uE1, uSize, ij).rgb + 0.62 * TEXEL(uE2, uSize, ij).rgb) * e;
  }
  fragColor = vec4(c, 1.0);
}
