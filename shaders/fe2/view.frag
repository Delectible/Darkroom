#version 460 core
// Film Engine 2: edge effects, then the print (negatives) or the film
// itself (slides, instant), through the dyes (engine.view;
// Fe2CpuDevice._view).
// Uniforms in Fe2Program order, every one used (the compiler drops unused
// ones and the rest would shift); no y-flip. See the contract test.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform float uAdj;
uniform float uNeg;
uniform float uMono;
uniform vec3 uP;
uniform vec3 uPaperGamma;
uniform vec3 uPaperT0;
uniform vec3 uSpan;
uniform float uPaperToe;
uniform float uPaperShoulder;
uniform vec3 uShift;
uniform float uBase;
uniform vec3 uDye0;
uniform vec3 uDye1;
uniform vec3 uDye2;
uniform vec3 uTint;
uniform sampler2D uDn;
uniform sampler2D uDb;

out vec4 fragColor;

// One texel (the samplers read nearest). A macro: samplers can't be passed.
#define TEXEL(s, size, ij) texture(s, ((ij) + 0.5) / (size))

float softplus(float u) {
  return u > 0.0 ? u + log(1.0 + exp(-u)) : log(1.0 + exp(u));
}

float sig(float u) {
  return 1.0 / (1.0 + exp(-u));
}

float paper(float d, float p, float g, float t0, float span) {
  float x = -(d - p) - t0;
  return g * (uPaperToe * softplus(x / uPaperToe) - uPaperShoulder * softplus((x - span) / uPaperShoulder));
}

void main() {
  vec2 ij = floor(FlutterFragCoord().xy);
  vec3 dn = TEXEL(uDn, uSize, ij).rgb;
  vec3 d = dn + uAdj * (dn - TEXEL(uDb, uSize, ij).rgb);
  vec3 dv;
  if (uNeg > 0.5) {
    dv = vec3(paper(d.r, uP.r, uPaperGamma.r, uPaperT0.r, uSpan.r), paper(d.g, uP.g, uPaperGamma.g, uPaperT0.g, uSpan.g),
        paper(d.b, uP.b, uPaperGamma.b, uPaperT0.b, uSpan.b));
  } else {
    dv = d - uShift - vec3(uBase);
  }
  if (uMono > 0.5) {
    fragColor = vec4(vec3(dv.r) + uTint, 1.0);
  } else {
    fragColor = vec4(dot(uDye0, dv) + uTint.r, dot(uDye1, dv) + uTint.g, dot(uDye2, dv) + uTint.b, 1.0);
  }
}
