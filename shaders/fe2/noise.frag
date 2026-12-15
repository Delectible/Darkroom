#version 460 core
// Film Engine 2: a grain field from the noise tile (Fe2Noise), read from
// the field's offset: shared and own noise per layer (Fe2CpuDevice._noise).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uOff;
uniform float uRho;
uniform float uMono;
uniform sampler2D uTile;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  // The tile is 1024 x 2048: three normals per pixel on top, the fourth
  // below (alpha stays 1: uploads multiply colour by alpha).
  vec2 q = mod(min(ij, uSize - 1.0) + uOff, 1024.0);
  vec3 t = TEXEL(uTile, vec2(1024.0, 2048.0), q).rgb;
  float t3 = TEXEL(uTile, vec2(1024.0, 2048.0), q + vec2(0.0, 1024.0)).r;
  vec3 z = vec3(t.r);
  if (uMono < 0.5) z = sqrt(uRho) * vec3(t.r) + sqrt(1.0 - uRho) * vec3(t.g, t.b, t3);
  fragColor = vec4(z, 1.0);
}
