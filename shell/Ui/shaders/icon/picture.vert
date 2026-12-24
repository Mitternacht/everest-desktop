#version 440

// An app's own icon on a tile of ours. How it goes there depends on the
// picture, which nobody drew for this, so it is looked over here, once per
// corner of the item: what it fills, whether that is a tile already, and how
// light it is.
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;
layout(location = 0) out vec2 vAt;
// The middle of what the picture fills, how much of the canvas a whole one of
// the picture takes, and whether it is a tile of its own.
layout(location = 1) out vec4 vFit;
// Its color on average, and how light that is.
layout(location = 2) out vec4 vTone;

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

const int CELLS = 32;

float solid(vec2 at, float lod) { return textureLod(source, at, lod).a; }

void main() {
  float cell = 1.0 / float(CELLS);
  float lod = max(log2(ubuf.uTexels * cell), 0.0);
  float left = 1.0, right = 0.0, top = 1.0, bottom = 0.0;
  vec4 sum = vec4(0.0);
  for (int y = 0; y < CELLS; y++) {
    for (int x = 0; x < CELLS; x++) {
      vec2 at = (vec2(float(x), float(y)) + 0.5) * cell;
      vec4 c = textureLod(source, at, lod);
      sum += c;
      // A soft shadow under the picture is not the picture.
      float is = smoothstep(0.35, 0.75, c.a);
      if (is <= 0.0) continue;
      left = min(left, at.x + (0.5 - is) * cell);
      right = max(right, at.x - (0.5 - is) * cell);
      top = min(top, at.y + (0.5 - is) * cell);
      bottom = max(bottom, at.y - (0.5 - is) * cell);
    }
  }
  vec2 low = clamp(vec2(left, top), 0.0, 1.0), high = clamp(vec2(right, bottom), 0.0, 1.0);
  vec2 size = max(high - low, vec2(cell));
  vec2 shown = size * ubuf.uSides;
  float across = max(shown.x, shown.y);
  // A tile of its own reaches near its corners, where a disc or a free shape
  // is long gone, and is about as wide as it is high.
  vec2 d = size * 0.105;
  float corners = min(min(solid(low + d, lod - 1.0), solid(high - d, lod - 1.0)), min(solid(vec2(low.x + d.x, high.y - d.y), lod - 1.0), solid(vec2(high.x - d.x, low.y + d.y), lod - 1.0)));
  float tile = corners > 0.80 && min(shown.x, shown.y) > 0.90 * across ? 1.0 : 0.0;

  // A tile fills ours, its own edge just outside. A disc or a shape stands on
  // ours with the room our own marks have.
  float grown = tile > 0.0 ? 0.875 * 1.045 / min(shown.x, shown.y) : 0.60 / across;
  vAt = qt_MultiTexCoord0;
  vFit = vec4((low + high) * 0.5, grown, tile);
  vec3 tone = sum.rgb / max(sum.a, 1e-3);
  vTone = vec4(tone, dot(tone, vec3(0.299, 0.587, 0.114)));
  gl_Position = ubuf.qt_Matrix * qt_Vertex;
}
