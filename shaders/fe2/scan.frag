#version 460 core
// Film Engine 2: the lab scanner (sharpening, black and white points),
// a black and white glass's toner, then sRGB with dither, 8-bit
// (engine.scan; Fe2CpuDevice._scan).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uSharpen;
uniform vec3 uLb;
uniform float uGain;
uniform float uScanBlack;
uniform float uTone;
uniform vec3 uToneS;
uniform vec3 uToneH;
uniform vec2 uOff;
uniform sampler2D uV1;
uniform sampler2D uV2;
uniform sampler2D uTile;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

const vec3 REC = vec3(0.2126, 0.7152, 0.0722);

float srgb(float v) {
  v = clamp(v, 0.0, 1.0);
  return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055;
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 v1 = TEXEL(uV1, uSize, ij).rgb;
  vec3 d = v1 + uSharpen * (v1 - TEXEL(uV2, uSize, ij).rgb);
  vec3 l = max((pow(vec3(10.0), -d) - uLb) / (1.0 - uLb), vec3(0.0));
  vec3 o = uScanBlack + (1.0 - uScanBlack) * (l * uGain);
  if (uTone > 0.5) {
    float y = dot(o, REC);
    float wv = sqrt(clamp(y, 0.0, 1.0));
    vec3 col = uToneS * (1.0 - wv) + uToneH * wv;
    o = y * col / dot(col, REC);
  }
  vec3 z = TEXEL(uTile, vec2(1024.0, 2048.0), mod(ij + uOff, 1024.0)).rgb * 64.0;
  vec3 s = vec3(srgb(o.r), srgb(o.g), srgb(o.b));
  vec3 q = clamp(floor(s * 255.0 + (z - floor(z))), 0.0, 255.0);
  fragColor = vec4(q / 255.0, 1.0);
}
