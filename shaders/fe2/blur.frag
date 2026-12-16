#version 460 core
// Film Engine 2: one direction of a Gaussian, one sigma per channel, radius
// uR (at most 18), edges clamped. uW: each tap's weight from the middle
// (0 to 18), four channels, worked out on the CPU (Fe2Program.blurUniforms;
// Fe2CpuDevice._blur).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uDir;
uniform vec4 uW0;
uniform vec4 uW1;
uniform vec4 uW2;
uniform vec4 uW3;
uniform vec4 uW4;
uniform vec4 uW5;
uniform vec4 uW6;
uniform vec4 uW7;
uniform vec4 uW8;
uniform vec4 uW9;
uniform vec4 uW10;
uniform vec4 uW11;
uniform vec4 uW12;
uniform vec4 uW13;
uniform vec4 uW14;
uniform vec4 uW15;
uniform vec4 uW16;
uniform vec4 uW17;
uniform vec4 uW18;
uniform float uR;
uniform sampler2D uIn;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

// A tap pair k px either side of the middle, if within the radius.
#define PAIR(k, W)                                                         \
  if (float(k) <= uR) {                                                    \
    acc += (TEXEL(uIn, uSize, clamp(ij + uDir * float(k), vec2(0.0), m)) + \
            TEXEL(uIn, uSize, clamp(ij - uDir * float(k), vec2(0.0), m))) * \
           W;                                                              \
  }

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec2 m = uSize - 1.0;
  vec4 acc = TEXEL(uIn, uSize, ij) * uW0;
  PAIR(1, uW1)
  PAIR(2, uW2)
  PAIR(3, uW3)
  PAIR(4, uW4)
  PAIR(5, uW5)
  PAIR(6, uW6)
  PAIR(7, uW7)
  PAIR(8, uW8)
  PAIR(9, uW9)
  PAIR(10, uW10)
  PAIR(11, uW11)
  PAIR(12, uW12)
  PAIR(13, uW13)
  PAIR(14, uW14)
  PAIR(15, uW15)
  PAIR(16, uW16)
  PAIR(17, uW17)
  PAIR(18, uW18)
  fragColor = acc;
}
