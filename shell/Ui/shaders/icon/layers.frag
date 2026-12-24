#version 440
#extension GL_GOOGLE_include_directive : require

// An icon of our own: up to four flat layers, side by side in one picture,
// stacked over a tile or standing free. bin/omarchy-theme-icon-layers writes
// the picture and works out every colour given here.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float uColumns;
  float uTexels;
  float uTile;
  float uShine;
  float uShade;
  float uSpread;
  vec2 uTilt;
  vec2 uLight;
  vec4 uGlow;
  vec4 uTop;
  vec4 uBottom;
  vec4 uShadow;
  vec4 uFillA1;
  vec4 uFillB1;
  vec4 uFillA2;
  vec4 uFillB2;
  vec4 uFillA3;
  vec4 uFillB3;
  vec4 uFillA4;
  vec4 uFillB4;
  vec4 uGlass;
  vec4 uLift;
  vec4 uThrow;
  vec4 uCut;
  vec4 uMove1;
  vec4 uMove2;
  vec4 uMove3;
  vec4 uMove4;
} ubuf;

layout(binding = 1) uniform sampler2D source;

#include "icon.glsl"

float pixels;
float sharp;

// A layer's picture at a place, blurred by a mip level: 0 is as drawn. The
// clamp keeps a blurred look from reaching into the layer beside it.
vec4 look(float layer, vec2 at, float blur) {
  float lod = sharp + blur;
  float keep = 0.5 * exp2(max(lod, 0.0)) / ubuf.uTexels;
  vec2 inside = clamp(at, vec2(keep), vec2(1.0 - keep));
  return textureLod(source, vec2((layer + inside.x) / ubuf.uColumns, inside.y), lod);
}

// A layer's shape blurred over `reach` of the canvas. A mip level alone is
// square blocks; looks on a ring around the place, a level sharper, make it round.
float soft(float layer, vec2 at, float reach) {
  float blur = max(log2(reach * pixels * 0.9), 0.0);
  float r = reach, d = 0.707 * reach;
  return 0.2 * look(layer, at, blur).a + 0.1 * (
      look(layer, at + vec2(r, 0.0), blur).a + look(layer, at + vec2(-r, 0.0), blur).a
    + look(layer, at + vec2(0.0, r), blur).a + look(layer, at + vec2(0.0, -r), blur).a
    + look(layer, at + vec2(d, d), blur).a + look(layer, at + vec2(-d, d), blur).a
    + look(layer, at + vec2(d, -d), blur).a + look(layer, at + vec2(-d, -d), blur).a);
}

// Where on its own drawing a layer is seen: shifted by the tilt as far as it
// lies above the tile, then moved as a live part (dx, dy, turn, growth).
vec2 placed(vec2 at, float lift, vec4 move) {
  vec2 c = at - 0.5 - ubuf.uTilt * lift * ubuf.uSpread - move.xy;
  float s = sin(move.z), k = cos(move.z);
  return vec2(k * c.x + s * c.y, k * c.y - s * c.x) / (1.0 + move.w) + 0.5;
}

// How much of a layer a level shows: a battery's charge from the left (above
// 0) or a pile from the bottom (below 0). 1 is all of it.
float cut(vec2 at, float level) {
  if (level >= 1.0) return 1.0;
  float edge = level >= 0.0 ? level - at.x : at.y - 1.0 - level;
  return clamp(edge * pixels + 0.5, 0.0, 1.0);
}

// One layer laid over what is below it. `behind` is the same below, blurred
// for the layer to be frosted glass over, and takes this layer in as well.
void lay(inout vec4 icon, inout vec4 behind, float layer, vec2 at, vec4 a, vec4 b, float glass, float lift, float throws, float level, vec4 move) {
  vec2 p = placed(at, lift, move);
  // The light as the layer has it, which may itself be turned.
  float s = sin(move.z), k = cos(move.z);
  vec2 light = vec2(k * ubuf.uLight.x + s * ubuf.uLight.y, k * ubuf.uLight.y - s * ubuf.uLight.x);
  float px = 1.0 / pixels;
  float cutHere = cut(p, level);
  vec4 art = look(layer, p, 0.0) * cutHere;

  // The shadow it throws on whatever is under it, away from the light: longer,
  // softer and fainter the higher it lies. What is printed on a layer has none.
  if (throws > 0.0) {
    float far = lift * ubuf.uSpread;
    vec2 thrown = p + light * (0.006 + 0.009 * far);
    float dark = ubuf.uShade * throws * soft(layer, thrown, 0.012 + 0.011 * far) * cut(thrown, level) * (0.50 - 0.05 * far);
    icon.rgb = mix(icon.rgb, ubuf.uShadow.rgb * icon.a, dark);
    // Off a tile, or on a clear one, it also lies on the desktop.
    icon.a += dark * 0.5 * (1.0 - icon.a);
    // With no tile the shape itself needs the hairline that keeps it apart
    // from a white page.
    if (ubuf.uTile <= 0.0) icon.a += 0.34 * look(layer, p, 1.4).a * cutHere * (1.0 - icon.a);
  }

  vec4 fill = mix(a, b, smoothstep(0.12, 0.88, p.y));
  fill.rgb /= max(fill.a, 1e-3);
  float whole = art.a;
  // A mask is white and takes the fill; a picture keeps its own colours.
  vec3 face = art.rgb * fill.rgb;
  // Frosted: the below shows through, softened, a little brighter, and the
  // glass is no more solid than what is behind it and its own tint together.
  vec3 through = behind.rgb + 0.07 * (vec3(behind.a) - behind.rgb);
  float body = fill.a * (1.0 - glass);
  vec4 pane = vec4(face * body + through * whole * (1.0 - body), whole * (body + behind.a * (1.0 - body)));

  // Its edge: one pixel, bright where it faces the light, dark where it turns
  // away; and, in glass, the light gathered inside the near and the far side.
  if (throws > 0.0) {
    float lit = max(whole - look(layer, p + light * px, 0.0).a * cutHere, 0.0);
    float away = max(whole - look(layer, p - light * px, 0.0).a * cutHere, 0.0);
    float near = whole * (1.0 - soft(layer, p + light * 0.014, 0.012));
    float gathered = glass > 0.0 ? whole * (1.0 - soft(layer, p - light * 0.018, 0.018)) : 0.0;
    pane.rgb *= 1.0 - away * (0.16 - 0.16 * glass);
    float add = (lit * mix(0.30, 0.80, glass) + away * 0.34 * glass) * fine(pixels) + near * mix(0.04, 0.30, glass) + gathered * 0.26 * glass;
    pane += vec4(vec3(1.0), 0.6) * add * ubuf.uShine * (vec4(whole) - pane);
  }

  icon = over(pane, icon);
  float seen = soft(layer, p, 0.016) * cutHere;
  behind = over(vec4(fill.rgb, 1.0) * seen * mix(1.0, 0.28, glass) * fill.a, behind);
}

void main() {
  vec2 at = qt_TexCoord0;
  pixels = 1.0 / max(max(abs(dFdx(at.x)) + abs(dFdx(at.y)), abs(dFdy(at.x)) + abs(dFdy(at.y))), 1e-5);
  sharp = log2(ubuf.uTexels / pixels);

  vec4 icon = vec4(0.0);
  vec2 outward = vec2(0.0);
  float cover = 1.0, edge = 0.0;
  if (ubuf.uTile > 0.0) {
    edge = tileEdge(at, pixels, outward);
    cover = covers(edge);
    icon = mix(ubuf.uTop, ubuf.uBottom, smoothstep(0.03, 0.97, at.y));
    vec2 from = at - ubuf.uGlow.xy;
    icon.rgb += ubuf.uGlow.w * exp(-dot(from, from) / (ubuf.uGlow.z * ubuf.uGlow.z)) * (vec3(icon.a) - icon.rgb);
    icon = tileBody(icon, ubuf.uTop, at, edge, outward, ubuf.uLight, pixels, ubuf.uShine);
  }
  vec4 behind = icon;
  lay(icon, behind, 0.0, at, ubuf.uFillA1, ubuf.uFillB1, ubuf.uGlass.x, ubuf.uLift.x, ubuf.uThrow.x, ubuf.uCut.x, ubuf.uMove1);
  if (ubuf.uColumns > 1.5) lay(icon, behind, 1.0, at, ubuf.uFillA2, ubuf.uFillB2, ubuf.uGlass.y, ubuf.uLift.y, ubuf.uThrow.y, ubuf.uCut.y, ubuf.uMove2);
  if (ubuf.uColumns > 2.5) lay(icon, behind, 2.0, at, ubuf.uFillA3, ubuf.uFillB3, ubuf.uGlass.z, ubuf.uLift.z, ubuf.uThrow.z, ubuf.uCut.z, ubuf.uMove3);
  if (ubuf.uColumns > 3.5) lay(icon, behind, 3.0, at, ubuf.uFillA4, ubuf.uFillB4, ubuf.uGlass.w, ubuf.uLift.w, ubuf.uThrow.w, ubuf.uCut.w, ubuf.uMove4);

  if (ubuf.uTile > 0.0) {
    icon = tileRim(icon, edge, outward, ubuf.uLight, pixels, ubuf.uShine) * cover;
    icon = over(icon, vec4(0.0, 0.0, 0.0, max(tileLine(at, pixels), ubuf.uShade * tileShadow(at, pixels)) * (1.0 - cover)));
  }
  fragColor = icon * ubuf.qt_Opacity;
}
