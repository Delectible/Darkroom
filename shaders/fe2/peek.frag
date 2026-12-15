#version 460 core
// Film Engine 2, Debug only (Fe2SizeTest): a pass's colour (uAlpha 0) or
// its alpha as grey (uAlpha 1), opaque, so the GPU reads it back exactly
// (a readback divides colour by alpha). Fe2CpuDevice._peek.
// Uniforms in order, every one used; no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uAlpha;
uniform sampler2D uIn;

out vec4 fragColor;

void main() {
  vec2 ij = min(floor(FlutterFragCoord().xy), uSize - 1.0);
  vec4 v = texture(uIn, (ij + 0.5) / uSize);
  fragColor = vec4(mix(v.rgb, vec3(v.a), uAlpha), 1.0);
}
