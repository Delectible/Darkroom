#version 460 core
// Film Engine 2: light back from the film base re-exposing the layers
// (engine.halation; Fe2CpuDevice._halation).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uF1;
uniform vec2 uLow1;
uniform float uF2;
uniform vec2 uLow2;
uniform float uF3;
uniform vec2 uLow3;
uniform vec3 uHal;
uniform sampler2D uG;
uniform sampler2D uH1;
uniform sampler2D uH2;
uniform sampler2D uH3;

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

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 g = TEXEL(uG, uSize, ij).rgb;
  vec3 h = UP(uH1, uF1, uLow1, ij).rgb + 0.5 * UP(uH2, uF2, uLow2, ij).rgb + 0.25 * UP(uH3, uF3, uLow3, ij).rgb;
  fragColor = vec4(g + h / 1.75 * uHal, 1.0);
}
