// The glass engine of Liquid Glass UI, ported from its WebGL2 shaders.
// Copyright (c) 2026 Bilal Abdullah Gürşen, MIT; the frosted face is from
// moerat's Liquid Glass, MIT. Both notices: LICENSE.liquid-glass, beside this.
//
// Three shaders are made of it, each a few lines that say which:
//
//   LENS   glass-lens.frag   clear glass on a control's own picture: a slider's
//                            thumb, a switch's knob, a segmented control's choice
//   BODY   glass-pad.frag    the body of a button or a field, no picture read
//   FACE   glass-plate.frag  a frosted pane that carries text
//
// The library's names are kept, so the two can be held side by side. Lengths
// are its design units, 120 to the height of the glass (FACE: logical pixels),
// and its constants stand as they are. Colours are premultiplied sRGB, as Qt
// hands them over.
//
// What Everest does differently, marked "Everest" below:
// - The library paints opaque glass over a page colour it knows. Here glass
//   lies on a panel that is glass already, and stays see-through: its shading
//   is worked out for what it paints and for what shows through alike.
// - The rim carries the desktop's ring light, the compositor's prism, all the
//   way round, where the library has a warm and a cool tint.
// - A dark hairline outside keeps the rim apart from a pale page.
// - The surface normal's fresnel is left out: at the library's 0.02 it adds
//   less than a step of an 8-bit screen, and it costs two more height fields.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float uDevicePx;
  float uRadius;
  float uBevel;
  vec2 uSize;
  vec2 uCenter;
  vec2 uHalf;
  vec2 uLightDir;
  float uLightMix;
  float uRim;
  float uInner;
  float uTopRefl;
  float uCaustic;
  float uShadow;
  float uShadowSoft;
  float uShadowOffset;
  float uHairline;
  float uPrism;
  vec4 uGlow;
  vec4 uLight;
  vec4 uSurface;
  vec4 uPrismFrom;
  vec4 uPrismVia;
  vec4 uPrismTo;
#ifdef LENS
  vec2 uStretch;
  float uRefract;
  float uMag;
  float uDisp;
  float uBlurCenter;
  float uBlurEdge;
  float uBlurShift;
  float uFrost;
  vec4 uFrostCenter;
  vec4 uFrostRim;
#endif
#ifdef BODY
  vec4 uColor;
  float uEdgeClear;
#endif
#ifdef FACE
  vec4 uFace;
  vec4 uFaceTone;
  vec4 uFaceLight;
  vec4 uBacking;
  vec4 uVeil;
  vec4 uBlob;
  vec4 uBlobShape;
  float uFrostBlur;
  float uRefract;
  float uBend;
#endif
} ubuf;

#ifndef BODY
layout(binding = 1) uniform sampler2D uBack;
#endif

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

float roundRect(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float melt(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (a - b) / k, 0.0, 1.0);
  return mix(a, b, h) - k * h * (1.0 - h);
}

// The glass: a rounded box; a pane may still hang on the control it pours out
// of (the library's blob, the other way round), by a bridge that thins into a
// thread before it breaks.
float shape(vec2 p) {
  float s = roundRect(p, ubuf.uHalf, ubuf.uRadius);
#ifdef FACE
  if (ubuf.uBlobShape.y > 0.0) {
    float n = (p.x - ubuf.uBlob.x) / max(ubuf.uBlobShape.w, 1.0);
    // Softness swells both halves. It fades out across the control, which is
    // thinner than it is, or the glass would bulge from its far side too.
    float side = (p.y - ubuf.uBlob.y) * -sign(ubuf.uBlob.y) / max(ubuf.uBlob.w, 1.0);
    float k = ubuf.uBlobShape.y * exp(0.2 - sqrt(n * n + 0.04)) * smoothstep(-0.7, 1.0, side);
    s = melt(roundRect(p - ubuf.uBlob.xy, ubuf.uBlob.zw, ubuf.uBlobShape.x), s, max(k, 1e-3));
  }
#endif
  return s;
}

// The library darkens linear colour; on sRGB values the same factor is k^(1/2.2).
float dim(float k) { return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2); }
vec3 dim(vec3 k) { return pow(clamp(k, 0.0, 1.0), vec3(1.0 / 2.2)); }

float height(float dist, float bevel) {
  float t = pow(clamp(-dist / bevel, 0.0, 1.0), 1.0 / 1.4);
  return sqrt(1.0 - (1.0 - t) * (1.0 - t));
}

// The way out of the glass. On the diagonal of a flat middle a step to either
// side leaves the distance as it was: there the glass faces nowhere.
vec2 outwards(vec2 local, float dist) {
  const float e = 1.25;
  vec2 slope = vec2(shape(local + vec2(e, 0.0)) - dist, shape(local + vec2(0.0, e)) - dist);
  return dot(slope, slope) > 0.0 ? normalize(slope) : vec2(0.0);
}

// Everest: shade laid on see-through glass falls on what shows through it too.
vec4 shaded(vec4 glass, vec3 keep) {
  return vec4(glass.rgb * keep, 1.0 - (1.0 - glass.a) * dot(keep, vec3(1.0 / 3.0)));
}

// The ring light's colour at a place across the glass.
vec3 prism(float across) {
  float at = clamp(0.5 + 0.5 * across, 0.0, 1.0) * 2.0;
  return at < 1.0 ? mix(ubuf.uPrismFrom.rgb, ubuf.uPrismVia.rgb, at) : mix(ubuf.uPrismVia.rgb, ubuf.uPrismTo.rgb, at - 1.0);
}

// GLOW and LIGHT. A press lets light in where it lands: GLOW brightens what is
// there and keeps its colour (luminance L becomes L^(1 / (1 + amount))), LIGHT
// lays soft white over it.
vec4 pressed(vec4 glass, vec2 local) {
  if (ubuf.uGlow.w > 0.0) {
    vec2 away = (local - ubuf.uGlow.xy) / max(ubuf.uGlow.z, 1.0);
    float glow = ubuf.uGlow.w * exp(-dot(away, away));
    float seen = max(dot(glass.rgb + (1.0 - glass.a) * ubuf.uSurface.rgb, LUMA), 1e-4);
    float gain = pow(seen, 1.0 / (1.0 + glow)) / seen;
    // Everest: what shows through is brightened as the library brightens the
    // page around open glass: its own colour at its brightest, laid over just
    // thick enough.
    float most = max(max(ubuf.uSurface.r, ubuf.uSurface.g), max(ubuf.uSurface.b, 1e-3));
    float cover = clamp((gain - 1.0) * most / max(1.0 - most, 1e-3), 0.0, 1.0) * (1.0 - glass.a);
    glass = vec4(min(glass.rgb * gain, vec3(1.0)) + ubuf.uSurface.rgb / most * cover, glass.a + cover);
  }
  float white = ubuf.uLight.w > 0.0 ? ubuf.uLight.w * max(1.0 - length(local - ubuf.uLight.xy) / max(ubuf.uLight.z, 1e-3), 0.0) : 0.0;
  return mix(glass, vec4(1.0), min(white, 1.0));
}

#ifndef FACE
// Everything that gives the glass its body: the reflection along its top, the
// shade inside the rim, the rim's own light, which leans a little towards the
// pointer, and the light gathering inside the lower edge.
vec4 body(vec4 glass, vec2 local, float dist, vec2 dir) {
  float ny = local.y / ubuf.uHalf.y;
  float nx = local.x / ubuf.uHalf.x;
  float up = clamp(-dir.y, 0.0, 1.0);
  float down = clamp(dir.y, 0.0, 1.0);
  float left = clamp(-dir.x, 0.0, 1.0);
  float right = clamp(dir.x, 0.0, 1.0);
  float bevel = ubuf.uBevel;

  float innerBand = smoothstep(bevel * -0.19, bevel * -0.024, dist);
  float keep = dim(1.0 - innerBand * (up + left * 0.6 + right * 0.3 + down * 0.15) * ubuf.uInner * 2.2);
  float deepBand = smoothstep(bevel * -0.73, bevel * -0.13, dist);
  keep *= dim(1.0 - deepBand * left * ubuf.uInner * 2.0);
  float hx = (dist + bevel * 0.45) / (bevel * 0.26);
  keep *= dim(1.0 - exp(-hx * hx) * (right * 0.9 + up * 0.5 + left * 0.4 + down * 0.3) * ubuf.uInner * 1.5);
  glass = shaded(glass, vec3(keep));

  float rimW = max(ubuf.uDevicePx * 1.1, 1.0);
  // Everest: a hairline nearer the edge than the library's (1.6 wide, 1.8 in).
  float rimLine = 1.0 - smoothstep(0.0, rimW * 1.25, abs(dist + rimW * 1.15));
  float fall = exp(-4.0 * ny * ny);
  float studio = right * right * fall * 0.9 + down * down * 0.2 + left * left * 0.55;
  float lightCos = dot(dir, ubuf.uLightDir);
  float facing = clamp(lightCos, 0.0, 1.0);
  float away = clamp(-lightCos, 0.0, 1.0);
  float lean = ubuf.uLightMix * 0.4;
  float rimDir = mix(studio, facing * facing * 0.9 + away * away * 0.55, lean);
  // Everest: the ring light. White where the light lands, the prism's colours
  // where it comes back out, and a little of them all the way round.
  vec3 ring = prism(nx);
  vec3 rimCol = mix(vec3(1.0), ring, ubuf.uPrism * (0.25 + 0.6 * max(down, left * 0.5)));
  float depth = 1.0 - height(dist, bevel);
  glass.rgb += rimLine * (rimCol * rimDir + mix(vec3(1.0), ring, 0.5) * ubuf.uPrism * (0.34 + 0.4 * down)) * ubuf.uRim;
  glass = pressed(glass, local);
  glass.rgb += mix(vec3(1.0, 0.92, 0.86), ring, ubuf.uPrism) * smoothstep(0.72, 0.98, depth) * down * ubuf.uCaustic;
  return glass;
}

vec4 topped(vec4 glass, vec2 local) {
  float top = (1.0 - smoothstep(-0.05, 0.75, local.y / ubuf.uHalf.y)) * (1.0 - local.x / ubuf.uHalf.x * 0.12) * ubuf.uTopRefl * 0.6 + ubuf.uTopRefl * 0.0667;
  return shaded(glass, dim(1.0 - vec3(1.0, 1.0, 0.72) * top));
}

// The drop shadow: tight and ambient, kept near the glass.
float dropShadow(vec2 local, float dist) {
  if (ubuf.uShadow <= 0.0) return 0.0;
  float vFade = smoothstep(-0.1, 0.9, local.y / ubuf.uHalf.y) * 0.92 + 0.08;
  float near = 1.0 - smoothstep(-6.0, ubuf.uShadowSoft, shape(local - vec2(0.0, ubuf.uShadowOffset)));
  float far = 1.0 - smoothstep(-10.0, ubuf.uShadowSoft * 1.5, shape(local - vec2(0.0, ubuf.uShadowOffset * 1.6)));
  return 1.0 - dim(1.0 - clamp((near + far) * ubuf.uShadow * vFade * smoothstep(-4.0, 14.0, dist), 0.0, 0.85));
}
#endif

#ifdef LENS
vec4 backdrop(vec2 at, float lod) {
  return textureLod(uBack, clamp(at / ubuf.uSize, vec2(0.0005), vec2(0.9995)), lod);
}

// Refraction: the middle enlarged, the rim bent inwards, the colours parted.
vec4 seen(vec2 local, float dist, vec2 dir, float h) {
  float edge = 1.0 - smoothstep(0.0, ubuf.uBevel * 0.35, -dist);
  vec2 bend = -dir * ubuf.uRefract * pow(edge, 1.6);
  vec2 at = ubuf.uCenter + local / (ubuf.uMag * h + 1.0);
  float split = ubuf.uDisp * 0.35;
  float lod = max(mix(ubuf.uBlurCenter, ubuf.uBlurEdge, pow(edge, 1.3)) + ubuf.uBlurShift, 0.0);
  vec4 red = backdrop(at + bend * (1.0 + split), lod);
  vec4 green = backdrop(at + bend, lod);
  vec4 blue = backdrop(at + bend * (1.0 - split), lod);
  // Everest: where the control has drawn nothing, its panel shows.
  return vec4(red.r, green.g, blue.b, max(green.a, max(red.a, blue.a)));
}
#endif

#ifdef FACE
// The frosted face, in logical pixels.
float cover(float d, float px) {
  return 1.0 - smoothstep(-0.8 * px, 0.8 * px, d);
}

// A thin line that fades out from the edge towards positive d.
float line(float d, float width, float px) {
  float sum = 7.0 * (cover(d - width * 0.173, px) + cover(d - width * 0.827, px)) + 16.0 * cover(d - width * 0.5, px);
  return max(sum / 30.0 - cover(d, px), 0.0);
}

// A gaussian edge: 0 far below x, 1 far above it.
float gaussianEdge(float x) {
  float a = abs(x) * 0.70710678;
  float t = 1.0 + a * (0.278393 + a * (0.230389 + a * (0.000972 + a * 0.078108)));
  float t2 = t * t;
  return 0.5 * (1.0 + sign(x) * (1.0 - 1.0 / (t2 * t2)));
}

float profile(float within, float band) {
  float t = clamp(within / max(band, 1e-4), 0.0, 1.0);
  return 1.0 - sqrt(t * (2.0 - t));
}

// What lies behind under a gaussian blur, gathered on a golden-angle spiral out
// to 2.5 deviations; each tap reads a mip about as wide as the gap between
// taps. Everest: 16 taps for the library's 32, on a picture already taken at a
// third of the size. Where the window has drawn nothing the backing stands in.
vec4 frosted(vec2 at, float sigma) {
  float lod = max(log2(sigma * 0.8 * float(textureSize(uBack, 0).x) / ubuf.uSize.x), 0.0);
  vec4 sum = vec4(0.0);
  float total = 0.0;
  for (int i = 0; i < 16; i++) {
    float f = float(i) + 0.5;
    float r = sqrt(f / 16.0) * 2.5 * sigma;
    float a = f * 2.39996323;
    float w = exp(-0.5 * r * r / (sigma * sigma));
    sum += textureLod(uBack, clamp((at + r * vec2(cos(a), sin(a))) / ubuf.uSize, vec2(0.0005), vec2(0.9995)), lod) * w;
    total += w;
  }
  sum /= total;
  return sum + ubuf.uBacking * (1.0 - sum.a);
}

// The light on a frosted face, from straight above: a faint shade inside the
// lit edge and along the flanks, a sheen just inside the top and the bottom,
// and a thin line of light on the rim.
vec3 finished(vec3 face, vec2 n, float d, float px) {
  if (d <= -18.0) return face;
  float depth = max(-d, 0.0);
  float flank = 1.0 - abs(n.y);
  float bump = depth < 7.0 ? smoothstep(0.0, 7.0, depth) : 1.0 - smoothstep(7.0, 18.0, depth);
  face *= 1.0 - 0.019 * (max(-n.y, 0.0) * bump + flank * (1.0 - smoothstep(5.0, 17.0, depth)));
  float shine = abs(n.y * n.y * n.y);
  face += (1.0 - face) * ubuf.uFaceLight.y * shine * max(1.0 - depth / 6.0, 0.0);
  return min(face + ubuf.uFaceLight.x * shine * line(-d, 1.02, px) / max(cover(d, px), 1e-4), vec3(1.0));
}
#endif

void main() {
  vec2 local = qt_TexCoord0 * ubuf.uSize - ubuf.uCenter;
#ifdef LENS
  local /= ubuf.uStretch;
#endif
  float dist = shape(local);

#ifdef FACE
  float mask = cover(dist, ubuf.uDevicePx);
  float shade = ubuf.uShadow * (1.0 - gaussianEdge(shape(local - vec2(0.0, ubuf.uShadowOffset)) / ubuf.uShadowSoft));
  shade += (1.0 - shade) * line(dist, 0.85, ubuf.uDevicePx) * ubuf.uHairline;
  vec4 outer = vec4(0.0, 0.0, 0.0, shade);
  // Poured out of a control, the pane leaves that control's own face alone.
  float clearOf = ubuf.uBlobShape.z > 0.0 ? cover(-roundRect(local - ubuf.uBlob.xy, ubuf.uBlob.zw, ubuf.uBlobShape.x), ubuf.uDevicePx) : 1.0;
  if (mask <= 0.0) {
    fragColor = outer * (clearOf * ubuf.qt_Opacity);
    return;
  }
  vec2 n = outwards(local, dist);
  float within = max(-dist, 0.0);
  float bend = ubuf.uRefract * profile(within, ubuf.uBend);
  vec3 frost = frosted(ubuf.uCenter + local - n * bend, ubuf.uFrostBlur).rgb;
  // What dims the page around a dialog dims it behind the glass too.
  frost = frost * (1.0 - ubuf.uVeil.a) + ubuf.uVeil.rgb;
  // The tone: what is behind is drawn towards smoke, or milk, so far that text
  // reads on it whatever it was, and keeps its colour.
  float luma = dot(frost, LUMA);
  vec3 face = clamp(ubuf.uFaceTone.rgb + luma * (ubuf.uFace.x - ubuf.uFace.y * luma) + (frost - luma) * ubuf.uFace.z * (1.0 - ubuf.uFaceLight.z * luma), 0.0, 1.0);
  // Everest: smoke takes the colour out of a bright backdrop as it takes its
  // light (uFaceLight.z), or a pale pink comes through as a deep red.
  // And the library's curve keeps words readable over any grey, but a
  // bright red or green comes out lighter than the grey it was made for. Held
  // to the light the ink can stand, it keeps its hue.
  if (ubuf.uFace.w > 0.0) {
    float light = dot(pow(face, vec3(2.2)), vec3(0.2126, 0.7152, 0.0722));
    face *= pow(min(ubuf.uFace.w / max(light, 1e-4), 1.0), 1.0 / 2.2);
  }
  face = finished(face, n, dist, ubuf.uDevicePx);
  // Everest: the ring light, brightest below, with its echo inside the rim.
  float down = clamp(n.y, 0.0, 1.0);
  vec3 ring = prism(local.x / ubuf.uHalf.x);
  float far = 1.0 - clamp(within / 9.0, 0.0, 1.0);
  face += ring * ubuf.uPrism * (line(-dist, 1.4, ubuf.uDevicePx) * (0.3 + 0.7 * down) + 0.1 * far * far * down);
  vec4 glass = pressed(vec4(min(face, vec3(1.0)), 1.0), local);
  fragColor = mix(outer, glass, mask) * (clearOf * ubuf.qt_Opacity);
#else
  float aa = max(fwidth(dist), 1e-4);
  float mask = 1.0 - smoothstep(-aa, aa, dist);
#ifdef LENS
  vec4 page = texture(uBack, qt_TexCoord0);
#else
  vec4 page = vec4(0.0);
#endif
  float dark = dropShadow(local, dist);
  dark = max(dark, ubuf.uHairline * (1.0 - smoothstep(0.0, 1.5 * ubuf.uDevicePx, abs(dist - 0.5 * ubuf.uDevicePx))));
  vec4 outer = shaded(page, vec3(1.0 - dark));
  if (mask <= 0.0) {
    fragColor = outer * ubuf.qt_Opacity;
    return;
  }

  vec2 dir = outwards(local, dist);
#ifdef LENS
  float h = height(dist, ubuf.uBevel);
  vec4 glass = topped(seen(local, dist, dir, h), local);
  // Frosted at rest: a still lens is a flat pill.
  glass = mix(glass, mix(ubuf.uFrostCenter, ubuf.uFrostRim, pow(clamp(1.0 - h, 0.0, 1.0), 1.6)), ubuf.uFrost);
#else
  // Tinted glass: its own colour in the middle, thinning towards the rim.
  float edge = 1.0 - smoothstep(0.0, ubuf.uBevel * 0.35, -dist);
  vec4 glass = topped(ubuf.uColor * (1.0 - edge * ubuf.uEdgeClear), local);
#endif
  glass = body(glass, local, dist, dir);
  fragColor = mix(outer, clamp(glass, 0.0, 1.0), mask) * ubuf.qt_Opacity;
#endif
}
