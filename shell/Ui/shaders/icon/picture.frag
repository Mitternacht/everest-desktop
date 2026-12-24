#version 440
#extension GL_GOOGLE_include_directive : require

// An app's own icon in the light, on the grid and with the edge of ours. The
// art stays as it is: a picture that is a tile already is cut to ours, any
// other lies on one. See picture.vert.
layout(location = 0) in vec2 vAt;
layout(location = 1) in vec4 vFit;
layout(location = 2) in vec4 vTone;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float uTexels;
  float uMono;
  float uShine;
  float uShade;
  float uSpread;
  vec2 uSides;
  vec2 uTilt;
  vec2 uLight;
  vec4 uGlow;
  vec4 uTop;
  vec4 uBottom;
  vec4 uOtherTop;
  vec4 uOtherBottom;
  vec4 uShadow;
  vec4 uMark;
  vec4 uInk;
} ubuf;

layout(binding = 1) uniform sampler2D source;

#include "icon.glsl"

float pixels;
float sharp;

vec4 look(vec2 at, float blur) {
  vec2 p = (at - 0.5) / (ubuf.uSides * vFit.z) + vFit.xy;
  vec2 inside = step(vec2(0.0), p) * step(p, vec2(1.0));
  return textureLod(source, p, max(sharp + blur, 0.0)) * inside.x * inside.y;
}

float soft(vec2 at, float reach) {
  float blur = max(log2(reach * pixels * 0.9), 0.0);
  float r = reach, d = 0.707 * reach;
  return 0.2 * look(at, blur).a + 0.1 * (
      look(at + vec2(r, 0.0), blur).a + look(at + vec2(-r, 0.0), blur).a
    + look(at + vec2(0.0, r), blur).a + look(at + vec2(0.0, -r), blur).a
    + look(at + vec2(d, d), blur).a + look(at + vec2(-d, d), blur).a
    + look(at + vec2(d, -d), blur).a + look(at + vec2(-d, -d), blur).a);
}

float light(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void main() {
  vec2 at = vAt;
  pixels = 1.0 / max(max(abs(dFdx(at.x)) + abs(dFdx(at.y)), abs(dFdy(at.x)) + abs(dFdy(at.y))), 1e-5);
  sharp = log2(ubuf.uTexels / (pixels * vFit.z));
  bool whole = vFit.w > 0.5;

  vec2 outward;
  float edge = tileEdge(at, pixels, outward);
  float cover = covers(edge);
  float down = smoothstep(0.03, 0.97, at.y);

  // The tile: ours, or the other one when the picture would drown in it.
  vec4 a = ubuf.uTop, b = ubuf.uBottom;
  // A strong color shows on any tile, a grey only on one unlike it.
  float vivid = max(vTone.r, max(vTone.g, vTone.b)) - min(vTone.r, min(vTone.g, vTone.b));
  if (!whole && ubuf.uMono < 0.5 && abs(vTone.a - light(ubuf.uTop.rgb)) < mix(0.24, 0.03, clamp(vivid * 2.0, 0.0, 1.0))) { a = ubuf.uOtherTop; b = ubuf.uOtherBottom; }
  vec4 icon = mix(a, b, down);
  vec2 p = at - ubuf.uTilt * (whole ? 0.5 : 1.6) * ubuf.uSpread;
  vec4 art = look(p, 0.0);
  if (ubuf.uMono > 0.5) {
    // One color, by how light the picture is: the mark light on a tile that
    // is not, whichever way around the picture had them. A pure red or blue
    // counts as lighter than it is, or it would be lost.
    vec3 c = art.rgb / max(art.a, 1e-3);
    float l = mix(light(c), max(c.r, max(c.g, c.b)), 0.45);
    if (vTone.a > 0.76 ? whole : !whole && vTone.a < 0.5) l = 1.0 - l;
    float weight = whole ? smoothstep(0.02, 0.85, l) : 0.55 + 0.45 * l;
    vec4 one = mix(ubuf.uInk, ubuf.uMark, weight);
    art = vec4(one.rgb * art.a, art.a) * (whole ? mix(0.35, 0.95, weight) : 1.0);
  }

  if (whole) {
    if (ubuf.uMono < 0.5) icon = vec4(vTone.rgb, 1.0);
    icon = over(art, icon);
  }
  vec2 from = at - ubuf.uGlow.xy;
  icon.rgb += ubuf.uGlow.w * exp(-dot(from, from) / (ubuf.uGlow.z * ubuf.uGlow.z)) * (vec3(icon.a) - icon.rgb);
  icon = tileBody(icon, whole ? icon : a, at, edge, outward, ubuf.uLight, pixels, ubuf.uShine);

  if (!whole) {
    float far = 1.4 * ubuf.uSpread, px = 1.0 / pixels;
    float dark = ubuf.uShade * soft(p + ubuf.uLight * (0.006 + 0.009 * far), 0.012 + 0.011 * far) * (0.44 - 0.05 * far);
    icon.rgb = mix(icon.rgb, ubuf.uShadow.rgb * icon.a, dark);
    icon.a += dark * 0.5 * (1.0 - icon.a);
    float lit = max(art.a - look(p + ubuf.uLight * px, 0.0).a, 0.0);
    float away = max(art.a - look(p - ubuf.uLight * px, 0.0).a, 0.0);
    art.rgb *= 1.0 - away * 0.14;
    art += vec4(vec3(1.0), 0.6) * lit * 0.26 * fine(pixels) * ubuf.uShine * (vec4(art.a) - art);
    icon = over(art, icon);
  }

  icon = tileRim(icon, edge, outward, ubuf.uLight, pixels, ubuf.uShine) * cover;
  icon = over(icon, vec4(0.0, 0.0, 0.0, max(tileLine(at, pixels), ubuf.uShade * tileShadow(at, pixels)) * (1.0 - cover)));
  fragColor = icon * ubuf.qt_Opacity;
}
