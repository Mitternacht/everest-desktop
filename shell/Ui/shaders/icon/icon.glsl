// What every app icon is made of: a squircle tile, pieces of glass lying over
// it, and one light from above. The art is flat shapes; everything that makes
// it look like a thing (edge light, shadow, frost, depth) is worked out here,
// so it can move and so no icon carries light of its own.
//
// Places are on the icon's canvas, 0 to 1 from its top left corner. The tile
// takes the middle 14 of its 16ths, which puts its edge on whole pixels at 16,
// 32, 48, 64, 96 and 128 alike.

const float TILE = 0.875;    // the tile's half side, the canvas's being 1
const float CORNER = 0.490;  // how far a corner reaches along a side
const float SQUARISH = 2.6;  // its curve, tightening gradually: 2 would be a circle's

// Distance to the tile's edge in device pixels, negative inside, and the way
// out of it.
float tileEdge(vec2 at, float pixels, out vec2 outward) {
  vec2 c = (at - 0.5) * 2.0;
  vec2 q = abs(c) - (TILE - CORNER);
  // Along the straight sides the nearer one counts, inside the corners' reach
  // their curve.
  if (min(q.x, q.y) <= 0.0) {
    outward = q.x > q.y ? vec2(sign(c.x), 0.0) : vec2(0.0, sign(c.y));
    return (max(q.x, q.y) - CORNER) * 0.5 * pixels;
  }
  float size = pow(pow(q.x, SQUARISH) + pow(q.y, SQUARISH), 1.0 / SQUARISH);
  vec2 slope = pow(q / size, vec2(SQUARISH - 1.0)) * sign(c);
  outward = normalize(slope + 1e-6);
  return (size - CORNER) / max(length(slope), 1e-3) * 0.5 * pixels;
}

float covers(float edge) { return clamp(0.5 - edge, 0.0, 1.0); }

// Lays one premultiplied colour over another.
vec4 over(vec4 top, vec4 under) { return top + under * (1.0 - top.a); }

// The shadow a tile stands on: a tight one where it touches and a wide soft
// one, both inside the canvas's margin.
float tileShadow(vec2 at, float pixels) {
  vec2 n;
  float near = tileEdge(at - vec2(0.0, 0.010), pixels, n) / pixels;
  float wide = tileEdge(at - vec2(0.0, 0.020), pixels, n) / pixels;
  return 0.30 * (1.0 - smoothstep(-0.012, 0.016, near)) + 0.26 * (1.0 - smoothstep(-0.045, 0.044, wide));
}

// How much of its edge light an icon keeps at this size. A line is never under
// a device pixel, so on a small icon it would grow into a frame.
float fine(float pixels) { return mix(0.35, 1.0, smoothstep(22.0, 72.0, pixels)); }

// Light in the tile. `light` points at the light: what goes in at the top
// gathers again low in the glass, in the tile's own color.
vec4 tileBody(vec4 body, vec4 bright, vec2 at, float edge, vec2 outward, vec2 light, float pixels, float shine) {
  float slab = exp(min(edge, 0.0) / (0.026 * pixels));
  vec2 low = (at - 0.5 + light * 0.50) / vec2(0.44, 0.24);
  float pool = exp(-dot(low, low));
  body.rgb *= 1.0 - 0.10 * slab * max(-dot(outward, light), 0.0);
  body.rgb += (bright.rgb * 1.05 + 0.02 * bright.a - body.rgb) * pool * 0.55 * shine;
  return body;
}

// Light on its edge, over whatever lies on the tile: a line of one device
// pixel, and inside it the thickness of the slab.
vec4 tileRim(vec4 icon, float edge, vec2 outward, vec2 light, float pixels, float shine) {
  float facing = dot(outward, light);
  float lit = max(facing, 0.0), far = max(-facing, 0.0);
  float slab = exp(min(edge, 0.0) / (0.026 * pixels));
  float line = clamp(1.0 - abs(edge + 0.9), 0.0, 1.0) * fine(pixels);
  float add = slab * (0.015 + 0.13 * lit + 0.06 * far) + line * (0.06 + 0.58 * lit * lit + 0.24 * far * far);
  return vec4(icon.rgb + vec3(add * shine) * (vec3(1.0) * icon.a - icon.rgb * 0.5), icon.a);
}

// A dark hairline outside keeps the tile apart from a white page.
float tileLine(vec2 at, float pixels) {
  vec2 n;
  return clamp(1.5 - abs(tileEdge(at, pixels, n) - 0.5), 0.0, 1.0) * 0.16 * fine(pixels);
}
