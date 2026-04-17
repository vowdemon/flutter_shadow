#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uOutputSize;
uniform vec2 uContentOffset;
uniform vec2 uContentSize;
uniform sampler2D uTexture;
uniform float uShadowCount;
uniform vec4 uShadowParams[8];
uniform vec4 uShadowColors[8]; // premultiplied RGBA
uniform float uShadowOnly;

out vec4 fragColor;

const float TAU = 6.28318530717958647692;
const int MAX_SHADOW_COUNT = 8;
const int MAX_BLUR_SAMPLE_COUNT = 12;

float saturate(float x) {
  return clamp(x, 0.0, 1.0);
}

float rand(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float sampleAlpha(vec2 uv) {
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
    return 0.0;
  }
  return texture(uTexture, uv).a;
}

float sampleInverseAlpha(vec2 uv) {
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
    return 1.0;
  }
  return 1.0 - texture(uTexture, uv).a;
}

vec4 sampleSource(vec2 uv) {
  if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
    return vec4(0.0);
  }
  return texture(uTexture, uv);
}

float sampleSpreadKernel(vec2 uv, float spreadPx, bool invertAlpha) {
  float center = invertAlpha ? sampleInverseAlpha(uv) : sampleAlpha(uv);
  if (spreadPx <= 0.001) {
    return center;
  }

  vec2 px = vec2(spreadPx) / uContentSize;
  vec2 dirs[8];
  dirs[0] = vec2(1.0, 0.0);
  dirs[1] = vec2(-1.0, 0.0);
  dirs[2] = vec2(0.0, 1.0);
  dirs[3] = vec2(0.0, -1.0);
  dirs[4] = vec2(0.70710678, 0.70710678);
  dirs[5] = vec2(-0.70710678, 0.70710678);
  dirs[6] = vec2(0.70710678, -0.70710678);
  dirs[7] = vec2(-0.70710678, -0.70710678);

  float a = center * 0.42;
  float w = 0.42;

  for (int i = 0; i < 8; i++) {
    float weight = (i < 4) ? 0.085 : 0.06;
    float sampleValue = invertAlpha
      ? sampleInverseAlpha(uv + dirs[i] * px)
      : sampleAlpha(uv + dirs[i] * px);
    a += sampleValue * weight;
    w += weight;
  }

  float grown = a / max(w, 0.0001);
  return max(center, grown * 0.92);
}

// Apply CSS-like spread first, then blur the resulting alpha mask.
float spreadAlpha(vec2 uv, float spreadPx) {
  if (abs(spreadPx) <= 0.001) {
    return sampleAlpha(uv);
  }
  if (spreadPx > 0.0) {
    return sampleSpreadKernel(uv, spreadPx, false);
  }
  return 1.0 - sampleSpreadKernel(uv, -spreadPx, true);
}

// Sample across a continuous distribution to reduce visible banding.
float smoothShadowAlpha(vec2 shadowUv, vec2 fragPx, float blurPx, float spreadPx) {
  float base = spreadAlpha(shadowUv, spreadPx);
  if (blurPx <= 0.001) {
    return base;
  }

  int sampleCount = int(clamp(blurPx * 0.35 + 4.0, 4.0, float(MAX_BLUR_SAMPLE_COUNT)));

  float seed = rand(fragPx * 0.91 + vec2(3.17, 7.23));
  float angleOffset = seed * TAU;

  float a = 0.0;
  float w = 0.0;

  {
    float weight = 0.16;
    a += base * weight;
    w += weight;
  }

  for (int i = 0; i < MAX_BLUR_SAMPLE_COUNT; i++) {
    if (i >= sampleCount) {
      break;
    }

    float t = (float(i) + 0.5) / float(sampleCount);
    float radiusPx = blurPx * sqrt(t);

    float angle = angleOffset + t * 17.0;
    vec2 dir = vec2(cos(angle), sin(angle));
    vec2 offsetUv = dir * (radiusPx / uContentSize);

    float weight = mix(0.9, 0.18, t);
    a += spreadAlpha(shadowUv + offsetUv, spreadPx) * weight;
    w += weight;
  }

  float alpha = a / max(w, 0.0001);
  alpha = pow(alpha, 1.10);

  // Add subtle dithering to hide banding on light backgrounds.
  float dither = (rand(fragPx * 1.371 + vec2(11.7, 5.3)) - 0.5) / 255.0;
  alpha = saturate(alpha + dither);

  return alpha;
}

vec4 buildShadow(vec2 localPx, vec2 fragPx, vec4 params, vec4 premulColor) {
  vec2 shadowLocalPx = localPx - params.xy;
  vec2 shadowUv = shadowLocalPx / uContentSize;
  float alpha = smoothShadowAlpha(shadowUv, fragPx, params.z, params.w);

  return vec4(
    premulColor.rgb * alpha,
    premulColor.a * alpha
  );
}

vec4 compositePremul(vec4 below, vec4 above) {
  return above + below * (1.0 - above.a);
}

void main() {
  vec2 fragPx = FlutterFragCoord().xy;
  vec2 localPx = fragPx - uContentOffset;
  vec2 uv = localPx / uContentSize;

  vec4 src = sampleSource(uv);
  vec4 shadow = vec4(0.0);
  int shadowCount = int(uShadowCount + 0.5);

  for (int i = 0; i < MAX_SHADOW_COUNT; i++) {
    if (i >= shadowCount) {
      break;
    }

    vec4 shadowLayer = buildShadow(
      localPx,
      fragPx,
      uShadowParams[i],
      uShadowColors[i]
    );

    // CSS box-shadow paints the first listed shadow on top.
    shadow = compositePremul(shadowLayer, shadow);
  }

  if (uShadowOnly > 0.5) {
    fragColor = shadow;
    return;
  }

  fragColor = compositePremul(shadow, src);
}
