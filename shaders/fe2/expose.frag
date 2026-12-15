#version 460 core
// Film Engine 2: light to each layer's log exposure, with the interlayer
// effects (engine.layer_exposure; Fe2CpuDevice._expose).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uMono;
uniform vec3 uMonoW;
uniform vec3 uM0;
uniform vec3 uM1;
uniform vec3 uM2;
uniform float uInter;
uniform float uToe;
uniform float uW0;
uniform vec3 uA0;
uniform vec3 uA1;
uniform vec3 uA2;
uniform sampler2D uI;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

float softplus(float u) {
  return u > 0.0 ? u + log(1.0 + exp(-u)) : log(1.0 + exp(u));
}

float sig(float u) {
  return 1.0 / (1.0 + exp(-u));
}

float layer(float e) {
  e = 0.5 * (e + sqrt(e * e + 1e-6));
  return log(max(e, 1e-6) / 0.18) / log(10.0);
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 v = TEXEL(uI, uSize, ij).rgb;
  vec3 x = vec3(layer(dot(uM0, v)), layer(dot(uM1, v)), layer(dot(uM2, v)));
  if (uMono > 0.5) {
    x = vec3(layer(dot(uMonoW, v)));
  } else if (uInter != 0.0) {
    float n = max(min(x.r, x.g), min(max(x.r, x.g), x.b));
    float wv = sig((n - uToe - 0.9) / 0.35) / uW0;
    vec3 y = vec3(n) + (1.0 + uInter * wv) * (x - vec3(n));
    x.r = y.r - wv * dot(max(y - vec3(y.r), vec3(0.0)), uA0);
    x.g = y.g - wv * dot(max(y - vec3(y.g), vec3(0.0)), uA1);
    x.b = y.b - wv * dot(max(y - vec3(y.b), vec3(0.0)), uA2);
  }
  fragColor = vec4(x, 1.0);
}
