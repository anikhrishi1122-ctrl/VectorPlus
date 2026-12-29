#version 460 core
// PROOF SHADER V1: changes each screen colour to its print colour.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform sampler2D uArt;
uniform sampler2D uColours;

out vec4 fragColor;

// one entry of the 17 x 17 x 17 colour table
vec3 entry(float r, float g, float b) {
  vec2 at = vec2(b * 17.0 + r + 0.5, g + 0.5);
  return texture(uColours, at / vec2(289.0, 17.0)).rgb;
}

void main() {
  vec4 seen = texture(uArt, FlutterFragCoord().xy / uSize);
  if (seen.a <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  vec3 p = clamp(seen.rgb / seen.a, 0.0, 1.0) * 16.0;
  vec3 i = min(floor(p), vec3(15.0));
  vec3 f = p - i;
  vec3 low = mix(
      mix(entry(i.r, i.g, i.b), entry(i.r + 1.0, i.g, i.b), f.r),
      mix(entry(i.r, i.g + 1.0, i.b), entry(i.r + 1.0, i.g + 1.0, i.b), f.r),
      f.g);
  vec3 high = mix(
      mix(entry(i.r, i.g, i.b + 1.0), entry(i.r + 1.0, i.g, i.b + 1.0), f.r),
      mix(entry(i.r, i.g + 1.0, i.b + 1.0),
          entry(i.r + 1.0, i.g + 1.0, i.b + 1.0), f.r),
      f.g);
  fragColor = vec4(mix(low, high, f.b) * seen.a, seen.a);
}
