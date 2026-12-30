#version 460 core
// Film Engine 2: the light that makes the red glow, all of the bright light
// and a share of the rest (engine.spill; Fe2CpuDevice._spill).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uAll;
uniform float uFrom;
uniform float uTo;
uniform sampler2D uG;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

void main() {
  vec3 g = TEXEL(uG, uSize, floor(FlutterFragCoord().xy)).rgb;
  float t = clamp((max(g.r, max(g.g, g.b)) - uFrom) / (uTo - uFrom), 0.0, 1.0);
  fragColor = vec4(g * (uAll + (1.0 - uAll) * (t * t * (3.0 - 2.0 * t))), 1.0);
}
