#version 300 es
#define ALLOW_INCLUDES
#extension GL_ARB_shading_language_include : enable

precision highp float;

in vec2 v_texcoord;
uniform highp sampler2D tex;
uniform highp sampler2D sharpTex;
uniform highp sampler2D liquidSource;

uniform int acrylicEnabled;
uniform vec4 acrylicExtent;
uniform float acrylicRadius;
uniform float acrylicRoundingPower;
uniform float acrylicRefraction;
uniform float acrylicBulb;
uniform float acrylicClarity;
uniform float acrylicAberration;
uniform vec4 acrylicTint;
uniform float acrylicStrength;
uniform int acrylicTransferFunction;
uniform float acrylicLuminanceScale;
uniform float acrylicDim;
uniform float acrylicIor;
uniform float acrylicLensNorm;
uniform int acrylicLiquid;
uniform float noise;
uniform float brightness;

#include "defines.h"
#if USE_CM
uniform int sourceTF;
uniform int targetTF;
#include "CM.glsl"
#endif

#include "cm_helpers.glsl"
#include "blurFinish.glsl"

layout(location = 0) out vec4 fragColor;

float acrylicLength(vec2 value, float power) {
    value = abs(value);
    return pow(pow(value.x, power) + pow(value.y, power), 1.0 / power);
}

float roundedBoxSDF(vec2 position, vec2 halfSize, float radius, float power) {
    radius = clamp(radius, 0.0, min(halfSize.x, halfSize.y));
    vec2 offset = abs(position) - (halfSize - vec2(radius));
    vec2 outside = max(offset, vec2(0.0));
    float cornerDistance = (outside.x > 0.0 || outside.y > 0.0) ? acrylicLength(outside, power) : 0.0;
    return cornerDistance + min(max(offset.x, offset.y), 0.0) - radius;
}

float smootherstep(float edge0, float edge1, float value) {
    float progress = clamp((value - edge0) / max(edge1 - edge0, 0.0001), 0.0, 1.0);
    return progress * progress * progress * (progress * (progress * 6.0 - 15.0) + 10.0);
}

float nestedRoundedBoxSDF(vec2 position, vec2 halfSize, float radius, float power, float inset) {
    vec2 nestedHalfSize = max(halfSize - vec2(inset), vec2(0.001));
    float nestedRadius = clamp(radius, 0.0, min(nestedHalfSize.x, nestedHalfSize.y));
    return roundedBoxSDF(position, nestedHalfSize, nestedRadius, power);
}

float roundedProfileDepth(vec2 position, vec2 halfSize, float radius, float power, float width, float boundarySdf) {
    if (boundarySdf >= 0.0)
        return 0.0;

    if (nestedRoundedBoxSDF(position, halfSize, radius, power, width) <= 0.0)
        return width;

    float lower = 0.0;
    float upper = width;
    for (int i = 0; i < 8; ++i) {
        float middle = (lower + upper) * 0.5;
        if (nestedRoundedBoxSDF(position, halfSize, radius, power, middle) <= 0.0)
            lower = middle;
        else
            upper = middle;
    }

    return (lower + upper) * 0.5;
}

vec2 roundedProfileNormal(vec2 position, vec2 halfSize, float radius, float power, float inset) {
    vec2 nestedHalfSize = max(halfSize - vec2(inset), vec2(0.001));
    float nestedRadius = clamp(radius, 0.0, min(nestedHalfSize.x, nestedHalfSize.y));
    vec2 corner = max(abs(position) - (nestedHalfSize - vec2(nestedRadius)), vec2(0.0));
    vec2 gradient;

    if (corner.x > 0.0001 || corner.y > 0.0001) {
        if (power <= 1.0001)
            gradient = vec2(corner.x > 0.0001 ? 1.0 : 0.0, corner.y > 0.0001 ? 1.0 : 0.0);
        else
            gradient = pow(corner, vec2(power - 1.0));
    } else {
        vec2 edgeDistance = nestedHalfSize - abs(position);
        gradient = edgeDistance.x < edgeDistance.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    }

    gradient *= sign(position);
    return gradient / max(length(gradient), 0.0001);
}

// Everest edge: the rim as a share of the glass' shorter side, the most it may
// bend per pixel of rim, and the specular line's place, width and strengths.
const float EVEREST_RIM_FRACTION = 0.125;
const float EVEREST_BEND_PER_RIM = 1.1;
const float EVEREST_SPECULAR_DEPTH = 0.75;
const float EVEREST_SPECULAR_WIDTH = 0.9;
const float EVEREST_SPECULAR_LIT = 0.62;
const float EVEREST_SPECULAR_FAR = 0.14;
const float EVEREST_SPECULAR_SIDE = 0.03;
const float EVEREST_SHEEN = 0.05;
const float EVEREST_EDGE_SHADE = 0.14;

// Everest: the rim as thick glass. In profile it is a quarter squircle (the
// continuous-corner curve) as tall as the bulb is wide. A ray entering straight
// down meets the curved face at angle theta, refracts to thetaT (Snell's law),
// and crosses the glass height, shifting sideways by height * tan(theta - thetaT).
// t runs from 0 at the outer edge to 1 where the rim meets the flat face.
// Returns the shift (normalised by acrylicLensNorm) and sin(theta).
vec2 everestLens(float t, float ior) {
    float inner = 1.0 - clamp(t, 0.0, 1.0);
    float q = max(1.0 - pow(inner, 4.0), 0.00001);
    float height = pow(q, 0.25);
    float slope = pow(inner, 3.0) * pow(q, -0.75);
    float theta = atan(slope);
    float thetaT = asin(clamp(sin(theta) / ior, -1.0, 1.0));
    return vec2(height * tan(theta - thetaT) / max(acrylicLensNorm, 0.0001), sin(theta));
}

float availableTextureTravel(vec2 origin, vec2 direction, vec2 minimumUV, vec2 maximumUV) {
    float travel = 1e10;

    if (direction.x > 0.000001)
        travel = min(travel, (maximumUV.x - origin.x) / direction.x);
    else if (direction.x < -0.000001)
        travel = min(travel, (minimumUV.x - origin.x) / direction.x);

    if (direction.y > 0.000001)
        travel = min(travel, (maximumUV.y - origin.y) / direction.y);
    else if (direction.y < -0.000001)
        travel = min(travel, (minimumUV.y - origin.y) / direction.y);

    return max(travel, 0.0);
}

vec4 applyAcrylic(vec4 blurred) {
    float effect = clamp(acrylicStrength, 0.0, 1.0);
    if (effect <= 0.0)
        return blurred;

    vec2 halfSize = acrylicExtent.zw * 0.5;
    vec2 center = acrylicExtent.xy + halfSize;
    vec2 position = gl_FragCoord.xy - center;
    float power = clamp(acrylicRoundingPower, 1.0, 10.0);
    float minimumHalfSize = min(halfSize.x, halfSize.y);
    float boundaryRadius = clamp(acrylicRadius, 0.0, minimumHalfSize);
    // Everest: glass with a physical lens (an index of refraction set) has a
    // rim in proportion to its size, an eighth of its shorter side at most, so
    // a small control is not all rim; bulb is the widest it gets.
    bool  everestEdge = acrylicIor > 1.0;
    float maximumBulb = everestEdge ? max(minimumHalfSize * EVEREST_RIM_FRACTION * 2.0, 2.0) : max(minimumHalfSize * 0.8, 1.0);
    float bulbWidth = clamp(acrylicBulb, 1.0, maximumBulb);

    float boundarySdf = roundedBoxSDF(position, halfSize, boundaryRadius, power);
    float antialias = max(fwidth(boundarySdf), 0.75);
    float shape = 1.0 - smoothstep(-antialias, antialias, boundarySdf);
    vec2 texcoordDx = dFdx(v_texcoord);
    vec2 texcoordDy = dFdy(v_texcoord);
    if (shape <= 0.0)
        return blurred;

    float opticalDepth = roundedProfileDepth(position, halfSize, boundaryRadius, power, bulbWidth, boundarySdf);
    float progress = clamp(opticalDepth / bulbWidth, 0.0, 1.0);
    float clarityCore = smootherstep(0.25, 0.6, progress);
    float curvature = 1.0 - smootherstep(0.0, 1.0, progress);
    float lensEntry = smootherstep(0.0, 0.08, progress);
    float lensExit = 1.0 - smootherstep(0.16, 1.0, progress);
    float lens = lensEntry * lensExit;
    // Everest: with an index of refraction set, the bend and the surface tilt
    // that shades the rim both come from the physical profile instead.
    if (acrylicIor > 1.0) {
        vec2 physical = everestLens(progress, acrylicIor);
        lens = clamp(physical.x, 0.0, 1.0);
        curvature = physical.y;
    }
    float outerRim = 1.0 - smootherstep(0.0, max(bulbWidth * 0.07, 2.0), opticalDepth);
    float caustic = smootherstep(0.04, 0.13, progress) * (1.0 - smootherstep(0.22, 0.48, progress));
    float counterRim = smootherstep(0.18, 0.34, progress) * (1.0 - smootherstep(0.42, 0.72, progress));

    vec2 outward = roundedProfileNormal(position, halfSize, boundaryRadius, power, opticalDepth);
    vec2 sourceSize = vec2(textureSize(tex, 0));
    vec2 halfTexel = 0.5 / sourceSize;
    vec2 maximumUV = vec2(1.0) - halfTexel;
    vec2 outwardUV = outward.x * texcoordDx + outward.y * texcoordDy;
    float maximumRefraction = max(acrylicRefraction, 0.0);
    // Everest: the bend scales with the rim, so a narrow rim does not smear
    // a wide stretch of the backdrop into itself.
    if (everestEdge)
        maximumRefraction = min(maximumRefraction, bulbWidth * EVEREST_BEND_PER_RIM);
    float availableTravel = availableTextureTravel(v_texcoord, outwardUV, halfTexel, maximumUV);
    float edgeValidity = smoothstep(0.0, maximumRefraction + 1.0, availableTravel);
    float safeRefraction = min(maximumRefraction * edgeValidity, max(availableTravel - 0.5, 0.0));
    vec2 displacementPixels = outward * safeRefraction * lens * effect;
    vec2 displacementUV = displacementPixels.x * texcoordDx + displacementPixels.y * texcoordDy;
    float aberration = clamp(acrylicAberration, 0.0, 0.25);
    vec2 redUV = clamp(v_texcoord + displacementUV, halfTexel, maximumUV);
    vec2 greenUV = clamp(v_texcoord + displacementUV * (1.0 - aberration * 0.5), halfTexel, maximumUV);
    vec2 blueUV = clamp(v_texcoord + displacementUV * (1.0 - aberration), halfTexel, maximumUV);

    float outputAlpha = blurred.a;
    vec3 blurredLinear = toLinearRGB(blurred.rgb / max(blurred.a, 0.001), acrylicTransferFunction);
    vec3 acrylicLinear = blurredLinear;
    if (lens > 0.0001 && safeRefraction > 0.0001) {
        vec4 displacedBlurred = texture(tex, greenUV);
        vec3 displacedBlurredLinear = toLinearRGB(displacedBlurred.rgb / max(displacedBlurred.a, 0.001), acrylicTransferFunction);
        acrylicLinear = mix(acrylicLinear, displacedBlurredLinear, effect * curvature * edgeValidity);
    }

    // Everest: the rim is the same glass as the middle, so it shows the
    // backdrop as clearly; only the bend tells it apart, not a blurrier band.
    float fresnelTransmission = mix(1.0, everestEdge ? 0.95 : 0.84, curvature);
    float clarity = clamp(acrylicClarity, 0.0, 1.0) * effect * fresnelTransmission * (everestEdge ? 1.0 : clarityCore);
    if (clarity > 0.0001) {
        vec4 refractedGreen = texture(sharpTex, greenUV);
        vec3 refractedLinear = toLinearRGB(refractedGreen.rgb / max(refractedGreen.a, 0.001), acrylicTransferFunction);
        if (aberration > 0.0001 && lens > 0.0001 && safeRefraction > 0.0001) {
            vec4 refractedRed = texture(sharpTex, redUV);
            vec4 refractedBlue = texture(sharpTex, blueUV);
            vec3 refractedRedLinear = toLinearRGB(refractedRed.rgb / max(refractedRed.a, 0.001), acrylicTransferFunction);
            vec3 refractedBlueLinear = toLinearRGB(refractedBlue.rgb / max(refractedBlue.a, 0.001), acrylicTransferFunction);
            refractedLinear.r = refractedRedLinear.r;
            refractedLinear.b = refractedBlueLinear.b;
        }
        acrylicLinear = mix(acrylicLinear, refractedLinear, clarity);
    }

    vec3 tintLinear = acrylicTint.rgb;
    // Everest: no thicker, darker tint along the rim; that made a band.
    float thickness = everestEdge ? 1.0 : mix(0.34, 1.0, curvature);
    float transmission = exp(-acrylicTint.a * effect * thickness);
    acrylicLinear = acrylicLinear * transmission + tintLinear * (1.0 - transmission);

    // Everest: over a bright backdrop the glass darkens toward its tint so what
    // sits on it stays readable. Most in the clear core, least on the lens rim,
    // and before the highlights so the rim keeps its light.
    float dimLuma = clamp(dot(acrylicLinear, vec3(0.2126, 0.7152, 0.0722)) / max(acrylicLuminanceScale, 0.001), 0.0, 1.0);
    float dim = clamp(acrylicDim, 0.0, 1.0) * effect * smoothstep(0.12, 0.9, dimLuma) * (everestEdge ? 1.0 : mix(0.55, 1.0, clarityCore));
    acrylicLinear = mix(acrylicLinear, tintLinear, dim);

    vec3 surfaceNormal = normalize(vec3(outward * curvature * 2.15, 1.0));
    const vec2 LIGHT_DIRECTION = vec2(-0.451219, 0.892413);
    vec3 light = normalize(vec3(LIGHT_DIRECTION, 0.72));
    vec3 halfway = normalize(light + vec3(0.0, 0.0, 1.0));
    float oneMinusNV = 1.0 - max(surfaceNormal.z, 0.0);
    float fresnel = 0.0204 + 0.9796 * pow(oneMinusNV, 5.0);
    float specular = pow(max(dot(surfaceNormal, halfway), 0.0), 40.0);
    float directional = dot(outward, LIGHT_DIRECTION);
    float backdropLuma = dot(acrylicLinear, vec3(0.2126, 0.7152, 0.0722));
    float normalizedLuma = clamp(backdropLuma / max(acrylicLuminanceScale, 0.001), 0.0, 1.0);
    float highlight = 0.0;
    float shadow = 0.0;
    if (everestEdge) {
        // Everest: light, not a frame. A specular line about a pixel and a half
        // wide just inside the edge, bright where the edge faces the light,
        // a fainter reflection on the far side and almost nothing along the
        // sides; a soft sheen a few pixels into the lit edge; and a faint
        // dark line on the shadowed side over bright content, so the glass
        // keeps its edge there.
        float depthPx = max(-boundarySdf, 0.0);
        vec2 edgeNormal = roundedProfileNormal(position, halfSize, boundaryRadius, power, 0.0);
        float facing = dot(edgeNormal, LIGHT_DIRECTION);
        float lit = pow(max(facing, 0.0), 1.5);
        float far = pow(max(-facing, 0.0), 2.0);
        float lineOffset = (depthPx - EVEREST_SPECULAR_DEPTH) / EVEREST_SPECULAR_WIDTH;
        float specularLine = exp(-lineOffset * lineOffset);
        float sheen = exp(-depthPx / max(bulbWidth * 0.4, 1.0));
        highlight = specularLine * (EVEREST_SPECULAR_LIT * lit + EVEREST_SPECULAR_FAR * far + EVEREST_SPECULAR_SIDE) + sheen * EVEREST_SHEEN * lit;
        highlight *= effect * mix(1.0, 0.55, normalizedLuma);
        shadow = specularLine * EVEREST_EDGE_SHADE * (1.0 - lit) * normalizedLuma * effect;
    } else {
        highlight = outerRim * (0.045 + 0.12 * max(directional, 0.0));
        highlight += caustic * (0.035 + 0.08 * max(directional, 0.0));
        highlight += curvature * (0.08 * fresnel + 0.13 * specular);
        highlight *= effect * mix(1.0, 0.4, normalizedLuma);

        shadow = outerRim * 0.09 * max(-directional, 0.0) + counterRim * (0.025 + 0.05 * max(-directional, 0.0));
        shadow *= effect * mix(0.45, 1.0, normalizedLuma);
    }
    acrylicLinear *= 1.0 - shadow;
    acrylicLinear += mix(vec3(acrylicLuminanceScale), tintLinear, 0.08) * highlight;

    vec4 acrylic = fromLinear(vec4(max(acrylicLinear, vec3(0.0)) * outputAlpha, outputAlpha), acrylicTransferFunction);
    return mix(blurred, acrylic, shape);
}

// ---------------------------------------------------------------------------
// Everest liquid glass (acrylicLiquid = 1). The provider hands this pass three
// inputs instead of one full-resolution blur: `liquidSource` is the untouched
// scene, `sharpTex` holds level 1 (half resolution, lightly softened) in its
// top-left half and `tex` holds level 2 (quarter resolution, frosted) in its
// top-left quarter. One pass draws the whole material for a GROUP of up to 16
// shapes joined by a smooth minimum, so glass merges, splits and morphs.
//
// Every shape is a slab of thick clear glass with a rounded shoulder. Its
// shoulder (the bezel) bends the backdrop hard at the outline, squeezing and
// mirroring it into a thin band, and relaxes into the face; the face enlarges
// the backdrop a little about the shape's centre; red, green and blue bend by
// different amounts, so the rim fringes. Light from the upper left of the
// screen draws a thin specular line on the outline and a fainter one where the
// shoulder meets the face, shades the inside of the lit rim and pools, in the
// backdrop's own colour, inside the far rim. Frosted glass (regular glass,
// which carries text) is a thick frosted slab instead of a lens: one softened
// picture behind it with no trace of the sharp layer, a polished edge that
// bends the backdrop broadly, a soft lit edge with no colour fringe and, when
// it is dark, smoke that deepens away from the light. Frost, saturation, tint
// and dimming act on the face; the pointer lights it; and when the caller
// composites the group's bounds without a stencil (liquidShadow.w = 1) the
// pass also draws the soft shadow and hairline outside the glass.
//
// Everything is in physical pixels of gl_FragCoord, whose y grows DOWN the
// screen in this pass. The quad is 1:1 with the buffer. No derivatives and no
// implicit-LOD fetches here: pixels return early.
//
// Settings: refraction = inward shift at the outline in pixels, bulb = bezel
// width, clarity = how sharp the backdrop stays (1 = the scene itself, 0.5 =
// level 1, 0 = frosted), aberration = width of the rim's colour fringe, tint as
// in the acrylic path, dim = how far the face moves toward the tint where the
// backdrop is far from it. liquidOptics adds the pooled light (caustic), the
// face's enlargement (magnify) and the shade inside the lit rim (depth); at
// zero each is off. liquidPrism adds coloured light inside the glass, rising
// from each shape's lower edge, in the colours of a gradient set like a
// border's; the same light runs round the whole rim (strongest below, where it
// pools), is reflected faintly inside the top rim and, in bounded mode, spills
// a little onto the scene just outside; at zero it is all off. "Materialize"
// (liquidMaterialize and each shape's own strength) ramps all of it from the
// untouched scene.
uniform int   liquidCount;        // shapes in the group, 1..16
uniform vec4  liquidBoxes[16];    // x, y, w, h
uniform vec4  liquidShapes[16];   // radius, rounding power, strength 0..1, prism cover 0..1
uniform float liquidMerge;        // smooth-minimum distance, 0 = plain union
uniform float liquidMaterialize;  // group strength 0..1
uniform float liquidThickness;    // scales bezel width, refraction and magnification
uniform vec4  liquidShadow;       // alpha, blur radius, downward offset, mode (1 = bounded, 0 = stencilled)
uniform vec4  liquidPointer;      // cursor x, y, radius, intensity (0 = off)
uniform vec4  liquidLight;        // rim strength, glow strength, saturation, output scale
uniform float liquidShiftMax;     // upper bound of every sampling shift
uniform vec4  liquidOptics;       // caustic 0..1, magnify 0..0.25, depth 0..1, unused; all zero = off
uniform vec4  liquidPrism;        // strength 0..1 (0 = off), reach in pixels, colour count 0..10, unused
uniform vec4  liquidPrismRamp;    // the colours' place: dot(xyz, vec3(frag, 1)), 0..1 across the group at the gradient's angle
uniform vec4  liquidPrismColors[10]; // OkLab L, a, b and alpha of each colour, as a border gradient keeps them

const vec2  LIQUID_LIGHT = vec2(-0.6, -0.8);            // toward the light: the upper left of the screen
const vec3  LIQUID_LUMA = vec3(0.2126, 0.7152, 0.0722);
const float LIQUID_HAIRLINE = 0.4;                      // dark line just outside the edge, bounded mode
const float LIQUID_POINTER = 0.10;                      // most the pointer light adds inside, linear
const float LIQUID_BEZEL_CAP = 0.72;                    // widest bezel, as a share of the shape's smaller half extent
const float LIQUID_BEND_TAIL = 0.42;                    // share of the bend carried by the shoulder's long slope
const float LIQUID_BEND_SPIKE = 26.0;                   // how fast the rest falls off behind the outline
const float LIQUID_DIM_KNEE = 0.10;                     // distance from the tint at which dimming is half way
const float LIQUID_POOL_REACH = 1.6;                    // how far the pooled light runs into a clear face, in bezel widths
// Frosted glass (a frost from 0.5, all of it from 0.85) is a thick slab rather
// than a lens: these set how it differs from clear glass.
const float LIQUID_SLAB_TAIL = 0.72;                    // share of the bend on the shoulder's long slope (LIQUID_BEND_TAIL on clear glass)
const float LIQUID_SLAB_POLISH = 0.5;                   // the polished edge, unfrosted out to this share of the bezel
const float LIQUID_SLAB_POLISH_LIGHT = 0.3;             // on light glass frosted this much further (0.5 = fully frosted)
const float LIQUID_SLAB_LINE = 0.35;                    // the rim line this much wider (1.0 read as a 3 px frame at 1x) ...
const float LIQUID_SLAB_LINE_DIM = 0.45;                // ... and this share dimmer at its peak
const float LIQUID_SLAB_SHEEN = 0.4;                    // the shoulder's glow on the side away from the light, against 1 on the lit side
const float LIQUID_SMOKE = 1.4;                         // dark glass: most of the way to the tint the far side goes, at depth 1
const float LIQUID_SMOKE_FAR = 0.8;                     // where across the shape (lit corner -1.4, far corner 1.4) the smoke is full
const float LIQUID_FROST_RADIUS = 9.0;                  // widest disc of the frost on level 1, logical pixels
const int   LIQUID_FROST_TAPS = 12;                     // taps in that disc
const float LIQUID_FROST_SETTLE = 0.04;                 // the last share of a fade over which the disc opens
// The prism's light in the rim, around and outside the glass, as in an
// edge-lit slab: it enters at the lower edge (the underglow) and is carried
// through the glass, leaking out all round the outline and fainter the further
// it has come. The ring is that leak, a thin line a pixel or two inside the
// edge; the echo is the underglow reflected off the top face, a softer band
// inside the top rim; the halo is what spills onto the scene just outside the
// outline. Each is a share of the prism's own light; frost scatters them, and
// all three are brightest below, where it pools.
const float LIQUID_RING = 0.8;                          // the ring's strength
const float LIQUID_RING_RISE = 0.9;                     // logical px over which it rises from the outline
const float LIQUID_RING_FALL = 0.12;                    // its width inward, as a share of the bezel (1.5 to 3.5 logical px)
const float LIQUID_RING_TOP = 1.0;                      // the share of it that climbs the sides to the top, before the way there
const float LIQUID_CARRY = 80.0;                        // logical px over which clear glass carries 1/e of it...
const float LIQUID_CARRY_SIZE = 2.0;                    // ...plus this many of the shape's smaller half extents (and half the prism's reach)
const float LIQUID_ECHO = 0.24;                         // the reflection inside the top rim
const float LIQUID_ECHO_REACH = 0.35;                   // its depth, as a share of the prism's reach or the shape's smaller half extent
const float LIQUID_HALO = 0.10;                         // the spill at the outline, linear
const float LIQUID_HALO_FALL = 3.5;                     // its fall-off, logical pixels per e-fold
const float LIQUID_HALO_REACH = 18.0;                   // where it is gone, logical pixels (well inside the shadow's margin)
const float LIQUID_KNEE = 0.8;                          // where added light starts to roll off instead of clipping, of full scale
const float LIQUID_WHITEN = 0.75;                       // how much of that roll-off whitens, as an overexposed highlight does

// One shape: the superellipse rounded box's distance and its outward gradient
// (unit length, never NaN). `lens` is the gradient of the same box with corners
// at least `lensRadius` round: the bezel bends along it, so a bezel wider than
// the corner radius does not crease along the corner's diagonal.
float liquidShape(vec2 p, vec2 h, float r, float lensRadius, float power, out vec2 grad, out vec2 lens, out float lensDist) {
    vec2  side = vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);
    vec2  box = abs(p) - h;
    vec2  axis = box.x > box.y ? vec2(side.x, 0.0) : vec2(0.0, side.y);
    vec2  q = box + r;
    float d;
    if (q.x > 0.0 && q.y > 0.0) {
        // Scaled so the larger component is 1: a high power cannot underflow
        // both components and leave nothing to normalize.
        float big = max(q.x, q.y);
        vec2  t = q / big;
        vec2  slope = pow(t, vec2(power - 1.0));
        grad = slope * inversesqrt(dot(slope, slope)) * side;
        d = big * pow(dot(slope, t), 1.0 / power) - r;
    } else {
        grad = axis;
        d = max(q.x, q.y) - r;
    }

    lens = grad;
    lensDist = d;
    if (lensRadius > r + 0.01) {
        // Deeper than the corner radius the box's contours have square
        // corners; a smooth maximum rounds them for the bezel's profile.
        if (q.x < 0.0 && q.y < 0.0) {
            float width = lensRadius - r;
            float blend = max(1.0 - abs(q.x - q.y) / width, 0.0);
            lensDist = min(max(q.x, q.y) + 0.25 * width * blend * blend, 0.0) - r;
        }
        vec2 ql = box + lensRadius;
        if (ql.x > 0.0 && ql.y > 0.0) {
            vec2 t = ql / max(ql.x, ql.y);
            vec2 slope = pow(t, vec2(power - 1.0));
            lens = slope * inversesqrt(dot(slope, slope)) * side;
        } else
            lens = axis;
    }
    return d;
}

// What the group's field says about one pixel.
struct SLiquidField {
    float dist;      // signed distance to the merged outline
    float lensDist;  // the same with rounded inner contours, for the bezel
    vec2  grad;      // raw blended gradient: shorter than 1 in a neck, zero at its saddle
    vec2  lens;      // gradient the bezel bends along
    vec2  place;     // where the pixel sits in its shape, -1..1 on both axes
    vec2  offset;    // the same in pixels from the shape's centre
    float cap;       // the shape's smaller half extent
    float prismBody; // the prism's band here, 0..1
    float prismCover; // how much of the nearest lower edge joined glass carries on below
    float strength;  // the shape's own strength
    float open;      // 1 where the nearest edge is the group's outline, 0 where joined glass covers it
    float above;     // how far up the lower edge of the nearest shape lying above the pixel is
};

// The group's field at `frag`: shapes folded left to right with a polynomial
// smooth minimum. The gradients, the place in the shape, the cap and the
// strength are blended with the fold's own weight; the gradient is NOT
// renormalized, because the raw blend is the field's exact gradient and goes to
// zero at a neck's saddle instead of flipping. The prism's band is not blended:
// the strongest shape's band is kept. Shapes further than `reject` are skipped.
// Returns false when no shape is near (a far pixel).
bool liquidField(vec2 frag, float reject, float lensRound, out SLiquidField field) {
    float k = max(liquidMerge, 0.0);
    bool  hit = false;
    float d = 0.0, dl = 0.0, c = 0.0, body = 0.0, folded = 0.0, cover = 0.0, blended = 0.0, insideStrength = 0.0;
    float nearest = 1e6, second = 1e6, above = 1e6;
    vec2  g = vec2(0.0), gl = vec2(0.0), spot = vec2(0.0), off = vec2(0.0);

    for (int i = 0; i < 16; ++i) {
        if (i >= liquidCount)
            break;

        vec4 extent = liquidBoxes[i];
        vec4 shape = liquidShapes[i];
        vec2 h = extent.zw * 0.5;
        vec2 p = frag - extent.xy - h;
        vec2 box = abs(p) - h;
        if (max(box.x, box.y) > reject)
            continue;

        float minHalf = min(h.x, h.y);
        float r = clamp(shape.x, 0.0, minHalf);
        float si = clamp(shape.z, 0.0, 1.0);
        vec2  gi, li;
        float dli;
        float di = liquidShape(p, h, r, min(max(r, lensRound), minHalf), clamp(shape.y, 1.0, 16.0), gi, li, dli);

        // The strongest shape this pixel lies in, ramped in over the merge
        // distance (one pixel without a merge): a shape's own outline inside
        // the joined glass must not show as a step where strengths differ.
        float ci = clamp(0.5 - di / max(k, 1.0), 0.0, 1.0);
        insideStrength = max(insideStrength, si * ci);
        // The two nearest shapes' own distances, for `open`; and glass over
        // the pixel, for `roof`: a shape whose outline faces down here lies
        // above it, its lower edge about this far up (as its outline turns
        // sideways the estimate runs off to infinity, so it never steps).
        second = min(second, max(nearest, di));
        nearest = min(nearest, di);
        above = min(above, gi.y > 0.0 ? di / gi.y : 1e6);

        // The prism's band in this shape: up from its lower edge as far as its
        // reach and never past its middle, less the part of that edge that
        // joined glass carries on below (the compositor's cover, `shape.w`),
        // and as strong as the shape. It is blended with the fold's weight,
        // which carries it out into the swell under a merged group's lowest
        // edge, and each band also counts in full inside its own shape, fading
        // over half the merge distance outside it: where the fold hands over
        // between two bands, the stronger one is kept instead of cut.
        float shapeCover = clamp(shape.w, 0.0, 1.0);
        float rise = clamp((h.y - p.y) / max(min(liquidPrism.y, minHalf), 1.0), 0.0, 1.0);
        float band = (1.0 - smoothstep(0.25, 1.0, rise)) * (1.0 - shapeCover) * si;
        body = max(body, band * clamp(1.0 - di / max(0.5 * k, 1.0), 0.0, 1.0));

        if (!hit) {
            hit = true;
            d = di;
            dl = dli;
            g = gi;
            gl = li;
            spot = p / max(h, vec2(0.5));
            off = p;
            c = minHalf;
            folded = band;
            cover = shapeCover;
            blended = si;
        } else {
            float w = k > 0.0 ? clamp(0.5 + 0.5 * (di - d) / k, 0.0, 1.0) : (di < d ? 0.0 : 1.0);
            d = mix(di, d, w) - k * w * (1.0 - w);
            dl = mix(dli, dl, w) - k * w * (1.0 - w);
            g = mix(gi, g, w);
            gl = mix(li, gl, w);
            spot = mix(p / max(h, vec2(0.5)), spot, w);
            off = mix(p, off, w);
            c = mix(minHalf, c, w);
            folded = mix(band, folded, w);
            cover = mix(shapeCover, cover, w);
            blended = mix(si, blended, w);
        }
    }

    field.dist = d;
    field.lensDist = dl;
    field.grad = g;
    field.lens = gl;
    field.place = spot;
    field.offset = off;
    field.cap = c;
    field.prismBody = max(body, folded);
    field.prismCover = cover;
    // The blend, raised to the strongest shape this pixel lies in (a faded
    // shape must not punch a hole in an opaque one). Both are continuous, so
    // their maximum is; with equal strengths it is that strength everywhere.
    field.strength = max(blended, insideStrength);
    // Inside joined glass the folded distance still runs to each shape's own
    // outline, so an edge another shape covers would read as an edge. Where
    // the second nearest shape is no further away than the nearest one's
    // outline is deep, their sum (about the overlap) is negative: the edge is
    // shut. Shapes merely near each other keep their edges.
    float kOpen = max(k, 2.0);
    field.open = smoothstep(-0.5 * kOpen, 0.5 * kOpen, nearest + second);
    field.above = above;
    return hit;
}

// A pyramid level: valid data in the top-left `scale` of a full-size buffer.
vec3 liquidLevel(highp sampler2D level, vec2 uv, float scale) {
    vec2 halfTexel = 0.5 / vec2(textureSize(level, 0));
    vec4 c = textureLod(level, clamp(uv * scale, halfTexel, vec2(scale) - halfTexel), 0.0);
    return c.rgb / max(c.a, 0.001);
}

vec3 liquidScene(vec2 uv) {
    vec2 halfTexel = 0.5 / vec2(textureSize(liquidSource, 0));
    vec4 c = textureLod(liquidSource, clamp(uv, halfTexel, vec2(1.0) - halfTexel), 0.0);
    return c.rgb / max(c.a, 0.001);
}

// The backdrop at `uv`, as soft as `blur` asks: 0 is the scene itself, 0.5
// level 1 and 1 the frosted level, with the two nearest blended between.
vec3 liquidBackdrop(vec2 uv, float blur) {
    vec3 middle = liquidLevel(sharpTex, uv, 0.5);
    if (blur < 0.5)
        return mix(liquidScene(uv), middle, max(blur, 0.0) * 2.0);
    return mix(middle, liquidLevel(tex, uv, 0.25), min(blur, 1.0) * 2.0 - 1.0);
}

// The backdrop up to `blur` 0.5: the scene softening into level 1.
vec3 liquidBackdropClear(vec2 uv, float blur) {
    return mix(liquidScene(uv), liquidLevel(sharpTex, uv, 0.5), clamp(blur, 0.0, 0.5) * 2.0);
}

// Frosted glass, `blur` from 0.5 to 1: a true low-pass. Blending level 1 into
// the frosted level, as liquidBackdrop does, leaves a faint copy of every sharp
// edge over the haze (the page behind a label shows through as ghost text).
// Instead a disc of taps on level 1 widens with the frost, and the frosted
// level takes over its long tail toward full frost. At full frost (clarity 0)
// the frosted level alone is the answer and no tap is taken. While the glass
// fades in or out the blend stands in, unseen in motion, so most of an
// animation never pays for the taps; over its last LIQUID_FROST_SETTLE of
// effect (`settle` 0 to 1) the disc opens from a point and its weight moves
// from the blend's to its own, so the glass settles without a step. A switch
// at full effect moved the polished edge by up to 13/255 at once (40/255 on
// light glass); over the ramp a step of 0.002 moves it by 8/255 at most, near
// text on light glass. The face is fully frosted by then (see liquidGlass),
// so only the polished edge takes taps and the settle costs what settled
// glass does. The disc is a sunflower spiral, turned by the golden angle
// from tap to tap; its count comes through a uniform so the loop stays a loop
// (unrolled, its fetches would all be alive at once and cost the 16-wide
// build). Its weight is worked out before the loop, in place of `t`, so the
// loop keeps no more alive than before.
vec3 liquidFrost(vec2 uv, float blur, vec2 texel, float settle) {
    float t = clamp(blur * 2.0 - 1.0, 0.0, 1.0);
    int   taps = t < 0.999 && settle > 0.0 ? LIQUID_FROST_TAPS * min(liquidCount, 1) : 0;
    vec2  radius = texel * (LIQUID_FROST_RADIUS * max(liquidLight.w, 1.0) * t * settle);
    float far = taps > 0 ? mix(t, t * t * t, settle) : t;
    const vec2 TURN = vec2(-0.7373688781, 0.6754902942);
    vec2  dir = vec2(1.0, 0.0);
    vec3  sum = vec3(0.0);
    for (int i = 0; i < taps; ++i) {
        float r = sqrt((float(i) + 0.5) / float(LIQUID_FROST_TAPS));
        sum += liquidLevel(sharpTex, uv + radius * (r * dir), 0.5);
        dir = vec2(dir.x * TURN.x - dir.y * TURN.y, dir.x * TURN.y + dir.y * TURN.x);
    }
    vec3 near = taps > 0 ? sum / float(LIQUID_FROST_TAPS) : liquidLevel(sharpTex, uv, 0.5);
    return mix(near, liquidLevel(tex, uv, 0.25), far);
}

// The slab's shoulder in profile, from 1 at the outline (u = 0) to 0 where it
// meets the face (u = 1): a spike right behind the outline, which squeezes and
// mirrors the backdrop into a thin band, on a long slope that lands flat on
// the face; `tail` is the slope's share of the bend. Returns the bend and its
// derivative.
vec2 liquidBend(float u, float tail) {
    float x = 1.0 - clamp(u, 0.0, 1.0);
    float spike = 1.0 / (1.0 + LIQUID_BEND_SPIKE * u);
    float lift = tail + (1.0 - tail) * spike;
    return vec2(x * x * lift, -2.0 * x * lift - x * x * (1.0 - tail) * LIQUID_BEND_SPIKE * spike * spike);
}

// The prism's colour at `t`, blended in OkLab like a border's and returned in
// linear RGB, with the colour's alpha as its weight.
vec4 liquidPrismColor(float t) {
    int   count = clamp(int(liquidPrism.z + 0.5), 1, 10);
    float at = t * float(count - 1);
    int   i = min(int(at), max(count - 2, 0));
    vec4  lab = count > 1 ? mix(liquidPrismColors[i], liquidPrismColors[i + 1], clamp(at - float(i), 0.0, 1.0)) : liquidPrismColors[0];
    float l = lab.x + 0.3963377774 * lab.y + 0.2158037573 * lab.z;
    float m = lab.x - 0.1055613458 * lab.y - 0.0638541728 * lab.z;
    float s = lab.x - 0.0894841775 * lab.y - 1.2914855480 * lab.z;
    vec3  lms = vec3(l * l * l, m * m * m, s * s * s);
    vec3  rgb = mat3(4.0767416621, -1.2684380046, -0.0041960863, -3.3077115913, 2.6097574011, -0.7034186147, 0.2309699292, -0.3413193965, 1.7076147010) * lms;
    return vec4(clamp(rgb, vec3(0.0), vec3(1.0)), clamp(lab.w, 0.0, 1.0));
}

// The same colour for the halo, times its alpha, from constants of its own:
// the halo's branch then keeps them to itself instead of sharing them with the
// glass, which would hold them in registers across all of it (OkLab to LMS at
// twice the scale, cubed, so eight times; the LMS matrix an eighth of the
// usual).
vec3 liquidPrismHaloColor(float t) {
    int   count = clamp(int(liquidPrism.z + 0.5), 1, 10);
    float at = t * float(count - 1);
    int   i = min(int(at), max(count - 2, 0));
    vec4  lab = count > 1 ? mix(liquidPrismColors[i], liquidPrismColors[i + 1], clamp(at - float(i), 0.0, 1.0)) : liquidPrismColors[0];
    float l = 2.0 * lab.x + 0.7926755548 * lab.y + 0.4316075146 * lab.z;
    float m = 2.0 * lab.x - 0.2111226916 * lab.y - 0.1277083456 * lab.z;
    float s = 2.0 * lab.x - 0.1789683550 * lab.y - 2.5829710960 * lab.z;
    vec3  lms = vec3(l * l * l, m * m * m, s * s * s);
    vec3  rgb = mat3(0.5095927078, -0.1585547506, -0.0005245108, -0.4134639489, 0.3262196751, -0.0879273268, 0.0288712412, -0.0426649246, 0.2134518376) * lms;
    return clamp(rgb, vec3(0.0), vec3(1.0)) * clamp(lab.w, 0.0, 1.0);
}

// Light added to `under` (linear, full scale `scale`) that would pass full
// scale rolls off instead of clipping to a flat plateau: above the knee it
// bends smoothly toward full scale, part of it keeping the light's own
// proportions (its hue) and part channel by channel (whitening, as an
// overexposed highlight does), and never darker than what was there before.
vec3 liquidRollOff(vec3 under, vec3 total, float scale) {
    float knee = LIQUID_KNEE * scale;
    float top = max(total.r, max(total.g, total.b));
    if (top <= knee)
        return total;
    float room = max(scale - knee, 0.0001);
    vec3  each = mix(total, knee + room * (1.0 - exp(min(knee - total, vec3(0.0)) / room)), step(knee, total));
    vec3  whole = total * ((knee + room * (1.0 - exp((knee - top) / room))) / top);
    return max(under, mix(whole, each, LIQUID_WHITEN));
}

// The bezel's width, the one place it is worked out: as wide as the settings
// ask (narrower while the glass materializes, at effect `e`), or as the shape
// allows, LIQUID_BEZEL_CAP of its smaller half extent `cap`. Also returns its
// share of what was asked, which scales a small shape's bend, reach and echo.
// The widest it can be, at full effect, is what applyLiquid bounds the field by.
vec2 liquidBezel(float e, float cap) {
    float asked = max(max(acrylicBulb, 0.0) * max(liquidThickness, 0.0) * mix(0.45, 1.0, e), 0.001);
    float bezel = max(min(asked, LIQUID_BEZEL_CAP * cap), 0.001);
    return vec2(bezel, bezel / asked);
}

vec4 liquidFinish(vec4 color) {
    return blurFinish(color, v_texcoord, noise, brightness
#if USE_CM
                      ,
                      sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}

// The glass itself at `frag`, for a pixel inside the outline with effect `e`.
// Everything the outline alone decides (the lens and the light's shares) comes
// first and is boiled down to a few numbers; then the backdrop is fetched and
// coloured. The order matters: Mesa's Intel compiler builds its 16-wide program
// only while few values are alive at once, and falls back to the 8-wide one,
// at nearly twice the time, beyond that (finishbench.sh says which it built).
//
// There is no room to spare. Measured with Mesa 26.3 on Alder Lake: one more
// float kept alive across this function and both programs (USE_CM 0 and 1)
// build 8 wide only, and both build 16 wide only with the third of the four
// schedules Mesa tries before giving up on the wider program. Every change
// here has to be probed again (INTEL_DEBUG=perf, count "SIMD16 shader failed
// to compile"). What holds it, in order of what it is worth:
// - the ring and the echo worked out before the lens, where few values are
//   alive, and added to prismBody;
// - the seam folded into the glow and its lean (seamTilt);
// - the weights read only after the fetches (white and glow, shade and smoke,
//   prismBody and prismRim) packed two to a register as half floats;
// - the places the pooled light and the prism's colour are read from
//   (gatherUV, prismAt) worked out before the fetches, so `frag` can go;
// - the pooled light's and the prism's shares of the backdrop folded in right
//   after the tint (band, prismFill, prismGlow, prismRimLight);
// - the colour split reading the plain blend (liquidBackdrop) rather than the
//   frosted path, which only frosted glass takes and which never splits;
// - in applyLiquid, one value (hairlineOrFrost) carrying whichever of the
//   hairline and the stencilled body's frost the mode needs.
// Dropping the frost disc in liquidFrost wins nothing back: without it the
// programs need the same schedule or a later one.
vec3 liquidGlass(vec2 frag, SLiquidField field, float e, float frost, float pool) {
    float thickness = max(liquidThickness, 0.0);

    // Where shapes blend the field is flatter than a distance, so the way to
    // the outline is longer than -d by the gradient's length: a neck's floor
    // is then far from the edge, not all bezel.
    float slope = length(field.grad);
    float depth = max(-field.lensDist, 0.0) / max(slope, 0.001);
    float edgeDepth = max(-field.dist, 0.0) / max(slope, 0.001);

    // Lens. A small shape is a small slab, its shoulder, its bend and its
    // reach all scaled down together, and it enlarges more, as a bead does.
    // Bend and enlargement both shift the sample toward the inside.
    vec2  bezelAndShare = liquidBezel(e, field.cap);
    float bezel = bezelAndShare.x;
    float small = bezelAndShare.y;
    float u = depth / bezel;
    // The prism fills the glass from where it ends below, as the field works it
    // out shape by shape; its pooled light is worked out with the rim's below.
    // Both are applied last.
    float prismBody = field.prismBody;
    float prismRim = 0.0;
    if (liquidPrism.x > 0.0 && liquidPrism.z > 0.5) {
        // The rest of the prism's light in the glass, worked out here, before
        // the lens, where few values are alive, and added to the underglow:
        // the ring and the echo (see LIQUID_RING). Both keep off seams that
        // the merge has closed: the depth is measured as if the field were as
        // steep as a distance, so where it flattens toward a neck's saddle
        // the edge seems further than -d / slope says, and both fade there.
        float px = max(liquidLight.w, 1.0);
        float ringDepth = edgeDepth / max(slope, 0.001);
        float fall = clamp(LIQUID_RING_FALL * bezel, 1.5 * px, 3.5 * px) * (1.0 - 0.45 * frost);
        float echoReach = max(min(LIQUID_ECHO_REACH * min(liquidPrism.y, field.cap), 0.8 * bezel), px);
        if (ringDepth < 4.0 * fall || ringDepth < echoReach) {
            vec2  side = field.grad * inversesqrt(max(dot(field.grad, field.grad), 0.00000001));
            float below = 0.5 + 0.5 * side.y;
            below *= below;
            // How much of the light comes this far up from the lower edge:
            // frost scatters it on the way, and a larger slab carries it
            // further, so the top of a tall one is dimmer than the bottom
            // but not dark.
            float travel = (1.0 - clamp(field.place.y, -1.0, 1.0)) * field.cap;
            float carried = exp(-travel / max((LIQUID_CARRY * px + 0.5 * liquidPrism.y + LIQUID_CARRY_SIZE * field.cap) * (1.0 - 0.55 * frost), 1.0));
            // The ring: rising over a pixel from the outline and gone a few
            // pixels in (a gaussian, so no long tail lights a closed seam),
            // as wide as an eighth of the bezel, narrower on frosted glass.
            // Full along the bottom; up the sides and along the top as much
            // as is carried there. Only on the group's own outline.
            float ring = (1.0 - exp(-ringDepth / (LIQUID_RING_RISE * px))) * exp(-(ringDepth * ringDepth) / (fall * fall));
            float light = LIQUID_RING * (1.0 - 0.65 * frost) * ring * (below + (1.0 - below) * LIQUID_RING_TOP * carried * (1.0 - 0.5 * field.prismCover));
            // The echo: the underglow reflected off the top face, a soft band
            // under the top edge, as strong as the underglow it mirrors (none
            // where joined glass covers the lower edge) and what is carried
            // up to it, and weaker in a small shape, whose bezel is too thin
            // to show much of it. Not under a junction: an edge that faces up
            // with a shape just above it, nearer than the merge closes, is
            // the underside of joined glass that goes on up, not the group's
            // top.
            // It opens from a quarter of the merge on and fully at three
            // quarters (and a few pixels), so the echo fades in along a
            // fillet instead of stepping.
            // It is seen through the top face, so it starts inside the ring:
            // from nothing at the outline it rises over twice the ring's
            // width. Stacked on the ring there, it lit the top of the
            // outline as brightly as its sides, where only the carried light
            // should reach it.
            float echoV = ringDepth / echoReach;
            float roof = smoothstep(0.25 * max(liquidMerge, 0.0), 0.75 * max(liquidMerge, 0.0) + 4.0 * px, field.above - edgeDepth);
            light += LIQUID_ECHO * (1.0 - 0.75 * frost) * small * carried * (1.0 - field.prismCover) * exp(-2.3 * echoV) * smoothstep(0.0, 2.0 * fall, ringDepth) * (1.0 - smoothstep(0.5, 1.0, echoV)) * smoothstep(0.0, 0.7, -side.y) * roof;
            prismBody += light * field.open;
        }
    }
    // Frosted glass is a slab (1 from a frost of 0.85 on): its shoulder
    // carries more of the bend on its long slope, a thick edge that displaces
    // the backdrop broadly instead of mirroring it into a thin band.
    float slab = smoothstep(0.5, 0.85, frost);
    vec2  bend = liquidBend(u, mix(LIQUID_BEND_TAIL, LIQUID_SLAB_TAIL, slab));
    float reach = min(max(acrylicRefraction, 0.0) * thickness, liquidShiftMax) * small * e;
    vec2  bent = -field.lens * (bend.x * reach);
    vec2  shift = bent;

    float magnify = clamp(liquidOptics.y, 0.0, 0.25) * min(thickness, 2.0) * min(1.0 / small, 2.5) * e;
    if (magnify > 0.0) {
        // About the shape's centre, levelling off along a long shape so its
        // far ends are not dragged across the screen.
        float span = max(1.5 * field.cap, 0.5);
        vec2  pull = field.offset * inversesqrt(vec2(1.0) + field.offset * field.offset / (span * span)) * magnify;
        float pullMax = 0.5 * liquidShiftMax;
        shift -= pull * inversesqrt(1.0 + dot(pull, pull) / max(pullMax * pullMax, 0.0001));
    }

    // The backdrop's scale along the bend: 1 on the face, large and negative
    // where the shoulder squeezes and mirrors it, near zero where it is
    // stretched into streaks.
    float squeeze = 1.0 + bend.y * reach / bezel;
    float shoulder = 1.0 - clamp(u, 0.0, 1.0);

    // Red bends least and blue most. The fringe is widest at the rim and gone
    // on the face (whose gentle enlargement splits nothing). It is sized as it
    // shows on screen: where the backdrop is stretched the colours are read
    // closer together, or they would part into separate pictures there. No
    // colour reads further away than the compositor pads for. Frosted glass
    // scatters its fringe away: none on it.
    float spread = clamp(acrylicAberration, 0.0, 0.25) * 4.0 * (1.0 - slab);
    float fringe = min(spread * reach * shoulder * shoulder * shoulder * min(abs(squeeze), 2.0), liquidShiftMax);
    vec2  split = -field.lens * fringe;
    shift *= min(1.0, (liquidShiftMax - fringe) / max(length(shift), 0.0001));
    // Where the pooled light is gathered from: up the light's way and inward.
    vec2 from = shift + (LIQUID_LIGHT - field.lens) * (0.5 * bezel);
    from *= min(1.0, liquidShiftMax / max(length(from), 0.0001));

    // Behind the face the backdrop is as sharp as the clarity asks. Where the
    // shoulder squeezes it, a softer level stands in for the texels skipped
    // between neighbouring pixels. The frost is all there by the time the
    // frost disc starts to settle (LIQUID_FROST_SETTLE short of full
    // effect): a fully frosted face takes no taps, so the frames of the
    // settle cost no more than settled glass.
    float blur = max(frost * min(e / (1.0 - LIQUID_FROST_SETTLE), 1.0), clamp((abs(squeeze) - 1.5) * 0.14, 0.0, 0.5) * step(u, 1.0));
    // A frosted slab keeps a polished edge: across the outer shoulder the
    // backdrop it bends stays as sharp as the soft level, then frosts. Light
    // glass keeps it softer: on a pale veil, dark text squeezed into the edge
    // reads as dirt rather than polish.
    float polish = 0.5 + LIQUID_SLAB_POLISH_LIGHT * smoothstep(0.1, 0.4, dot(acrylicTint.rgb, LIQUID_LUMA) / max(acrylicLuminanceScale, 0.001));
    blur = mix(blur, min(blur, polish), slab * (1.0 - smoothstep(LIQUID_SLAB_POLISH * 0.3, LIQUID_SLAB_POLISH, u)));

    // Light from the upper left, as far as the outline decides it. Where the
    // edge sits in its shape leans the normal a little, so a long straight
    // edge is brightest toward the lit corner instead of evenly outlined. All
    // of it fades where the gradient does, so nothing flips at a neck.
    float shade = 0.0, band = 0.0, white = 0.0, glow = 0.0, seam = 0.0, seamTilt = 0.0, line = 0.0;
    float lineWidth = 0.5 + 0.5 * max(liquidLight.w, 1.0);
    // Frost keeps the pooled light close to the rim, and a small shape keeps
    // it off its middle.
    float poolDepth = max(min(mix(0.75, LIQUID_POOL_REACH, 1.0 - frost) * bezel, 0.8 * field.cap), 0.001);
    // The block stays open until the seam (the fainter line where the shoulder
    // lands) has decayed: closing it at the bezel's inner edge would cut the
    // seam off there and draw a hard inner outline.
    float seamWidth = max(0.2 * bezel, 2.0 * lineWidth);
    if (u < 1.0 || edgeDepth < 4.0 * lineWidth || depth < 0.78 * bezel + 3.0 * seamWidth || (pool > 0.0 && depth < poolDepth)) {
        vec2  outward = field.grad * inversesqrt(max(dot(field.grad, field.grad), 0.00000001));
        vec2  n = outward + 0.6 * field.place;
        vec2  soft = field.lens + 0.6 * field.place;
        float facing = dot(n * inversesqrt(max(dot(n, n), 0.00000001)), LIQUID_LIGHT);
        float around = dot(soft * inversesqrt(max(dot(soft, soft), 0.00000001)), LIQUID_LIGHT);
        float neck = smoothstep(0.0, 1.0, slope);
        // The shade and the pooled light reach deep into the glass, where two
        // overlapping shapes still meet along a ridge: they fade sooner.
        float ridge = smoothstep(0.4, 1.0, slope);

        // The slab's own shadow: a soft darker band inside the lit rim.
        shade = clamp(liquidOptics.z, 0.0, 1.0) * 0.9 * e * smoothstep(-0.3, 0.9, around) * smoothstep(0.0, 0.3, u) * shoulder * shoulder * ridge;

        // The light that crossed the slab pools inside the far rim: a bright
        // thread along the rim and a bloom that falls off into the face,
        // both strongest straight across from the light.
        float v = min(depth / poolDepth, 1.0);
        float thread = depth / (0.22 * bezel);
        float far = clamp(-around, 0.0, 1.0);
        band = pool * (smoothstep(0.0, 0.1, v) * (1.0 - v) * (1.0 - v) + 0.9 * exp(-thread * thread)) * far * far * (3.9 - 2.6 * far) * ridge;

        // A crisp line just inside the outline: thin all the way round, bright
        // on the arc that faces the light with a hot spot at its middle, and a
        // fainter return on the opposite arc. On a frosted slab the line is
        // softer and wider, and dimmer at its peak: a lit edge, not a drawn
        // one.
        float softLine = lineWidth * (1.0 + LIQUID_SLAB_LINE * slab);
        float lineOffset = (edgeDepth - 0.7 * softLine) / softLine;
        line = exp(-1.6 * lineOffset * lineOffset) * neck;
        float lit = smoothstep(0.35, 1.0, facing);
        white = liquidLight.x * line * (0.10 + lit + 0.5 * lit * lit * lit * lit + 0.3 * smoothstep(0.45, 1.0, -facing)) * (1.0 - LIQUID_SLAB_LINE_DIM * slab);

        // A soft glow across the shoulder, the slab's milky edge. On a
        // frosted slab it gathers on the lit side: a sheen, not a frame.
        glow = liquidLight.y * shoulder * shoulder * (0.75 + 0.25 * around) * neck * mix(1.0, LIQUID_SLAB_SHEEN + (1.0 - LIQUID_SLAB_SHEEN) * smoothstep(-0.2, 0.9, around), slab);

        // A second, much fainter and softer line where the shoulder lands on
        // the face of a slab wide enough to have one. It leans red on one
        // flank and blue on the other, like the rim it belongs to. A frosted
        // slab has no such line: its shoulder lands under frost, and often
        // under a label.
        float seamOffset = (depth - 0.78 * bezel) / seamWidth;
        float seamLit = smoothstep(0.5, 1.0, around);
        seam = liquidLight.x * 0.07 * exp(-seamOffset * seamOffset) * neck * smoothstep(0.8, 1.0, small) * (seamLit * seamLit + 0.5 * smoothstep(0.55, 1.0, -around)) * (1.0 - slab);
        // Carried on as part of the glow plus its lean alone, so the glass
        // holds one value fewer across the lens.
        seamTilt = seam * clamp(seamOffset * spread * 2.0, -0.6, 0.6);
        glow += seam;

        // The prism's pooled light: a soft band a little inside the lower rim,
        // no deeper than the prism reaches, most where the rim turns up at
        // either end. Frost scatters what clear glass gathers there: less of
        // it, and least in those ends, where a label starts on frosted glass.
        // None where joined glass carries on below: the field is shallow along
        // a shape's own lower edge inside a merge and would light it as a rim.
        float prismDepth = max(min(bezel, liquidPrism.y), 1.0);
        float into = (edgeDepth - 0.3 * prismDepth) / max(0.32 * prismDepth, 1.0);
        float ends = smoothstep(0.2, 0.75, abs(outward.x)) * (1.0 - 0.8 * frost);
        prismRim = exp(-into * into) * smoothstep(0.0, 0.7, outward.y) * neck * (0.3 + 1.2 * ends) * (1.0 - 0.5 * frost) * (1.0 - field.prismCover);
    }
    // Pointer light: a soft pool under the cursor, a little more on the rim.
    if (liquidPointer.w > 0.0) {
        float close = clamp(1.0 - length(frag - liquidPointer.xy) / max(liquidPointer.z, 1.0), 0.0, 1.0);
        close = close * close * (3.0 - 2.0 * close);
        white += liquidPointer.w * close * (LIQUID_POINTER * close + 0.35 * line);
    }

    // A dark frosted slab is smoked glass, denser away from the light: its
    // face moves further toward the tint across the shape, from none at the
    // lit corner to nearly all of the way at the far one, by as much as the
    // depth knob shades the lit rim. Only toward a dark tint: light glass
    // made denser turns to milk, not glass. Never less contrast for what is
    // written on it.
    float smoke = slab * clamp(liquidOptics.z, 0.0, 1.0) * e * smoothstep(-1.2, LIQUID_SMOKE_FAR, -dot(field.place, LIQUID_LIGHT))
                * (1.0 - smoothstep(0.1, 0.4, dot(acrylicTint.rgb, LIQUID_LUMA) / max(acrylicLuminanceScale, 0.001)));
    // Fewer values alive across the fetches below: the places the pooled
    // light and the prism's colour are read from are worked out now, so the
    // pixel's own place can go.
    vec2  texel = 1.0 / vec2(textureSize(liquidSource, 0));
    vec2  gatherUV = (frag + from) * texel;
    float prismAt = clamp(dot(liquidPrismRamp.xyz, vec3(frag, 1.0)), 0.0, 1.0);
    // Weights that are only read after the fetches travel two to a register,
    // as half floats (small and not negative, where a half keeps three
    // digits): the 16-wide build has no room to spare for them. The rounding
    // moves a pixel by at most 1/255, along the rim line, so glass without the
    // prism matches the unpacked result to within 1/255, not bit for bit.
    uint  litPair = packHalf2x16(vec2(white, glow));
    uint  shadePair = packHalf2x16(vec2(shade, smoke));
    uint  prismPair = packHalf2x16(vec2(prismBody, prismRim));

    // Backdrop, the rim splitting its colours. A frosted slab has no fringe
    // (see spread), so only glass short of a slab splits, and its two extra
    // fetches read the plain blend: the frosted path there would cost the
    // 16-wide build and show nowhere.
    vec2 uv = (frag + shift) * texel;
    vec3 back = blur > 0.5 ? liquidFrost(uv, blur, texel, clamp((e - 1.0) / LIQUID_FROST_SETTLE + 1.0, 0.0, 1.0)) : liquidBackdropClear(uv, blur);
    split *= texel;
    if (dot(split, split) > 0.09 * dot(texel, texel)) {
        back.r = liquidBackdrop(uv - split, blur).r;
        back.b = liquidBackdrop(uv + split, blur).b;
    }

    float scale = max(acrylicLuminanceScale, 0.001);
    vec3  lin = toLinearRGB(back * mix(1.0, max(brightness, 1.0), e), acrylicTransferFunction);
    float lum = clamp(dot(lin, LIQUID_LUMA) / scale, 0.0, 1.0);
    lin = max(mix(vec3(dot(lin, LIQUID_LUMA)), lin, mix(1.0, liquidLight.z, e)), vec3(0.0));

    // Tint by absorption. Then the face moves toward the tint wherever the
    // backdrop is far from it, pixel by pixel: dark glass caps what shines
    // through, light glass lifts what is dark, and what is written on the
    // glass keeps its contrast over any backdrop. The smoke takes it further.
    float transmission = exp(-acrylicTint.a * e);
    lin = lin * transmission + acrylicTint.rgb * (1.0 - transmission);
    float away = abs(dot(lin - acrylicTint.rgb, LIQUID_LUMA)) / scale;
    float dimmed = clamp(acrylicDim, 0.0, 1.0) * e * away / (away + LIQUID_DIM_KNEE);
    vec2  shades = unpackHalf2x16(shadePair);
    dimmed += (1.0 - dimmed) * min(LIQUID_SMOKE * shades.y, 1.0);
    lin = mix(lin, acrylicTint.rgb, dimmed) * (1.0 - shades.x);
    // What the pooled light and the prism take from the backdrop, folded in
    // now so only their weights stay alive to the end. The pooled light's
    // threshold stays on its raw band, so folding the weights in lights no
    // pixel the band left dark.
    band = band > 0.001 ? band * 2.0 * (1.0 - 0.85 * dimmed) * e * (1.0 - 0.45 * lum) : 0.0;
    float prismStrength = clamp(liquidPrism.x, 0.0, 1.0) * e;
    vec2  prisms = unpackHalf2x16(prismPair);
    float prismRimLight = prisms.y * prismStrength * 1.1 * (1.0 - 0.4 * lum);
    float prismGlow = prisms.x * prismStrength * 0.7 * (1.0 - 0.5 * lum);
    float prismFill = prisms.x * prismStrength;

    // The lights are worth less over a bright backdrop. The glow and the seam
    // are the backdrop's own light scattered, so a dark one gives little of
    // them.
    float gain = scale * e * (1.0 - 0.45 * lum);
    vec2  lights = unpackHalf2x16(litPair);
    lin += gain * (lights.x + mix(0.3, 1.5, lum) * (vec3(lights.y) + vec3(1.0, 0.0, -1.0) * seamTilt));
    if (band > 0.0) {
        // The pooled light has the backdrop's own colour, brightened; and
        // made more vivid where the backdrop has colour to give, so a white
        // page pools white light, not a tint.
        vec3  gathered = toLinearRGB(liquidLevel(tex, gatherUV, 0.25), acrylicTransferFunction);
        float top = max(gathered.r, max(gathered.g, gathered.b));
        float vivid = smoothstep(0.1, 0.45, (top - min(gathered.r, min(gathered.g, gathered.b))) / max(top, 0.0001));
        gathered = max(mix(vec3(dot(gathered, LIQUID_LUMA)), gathered, 1.0 + 1.4 * vivid), vec3(0.0));
        lin += gathered * band;
    }

    // The prism: coloured light inside the glass, as from a source below it,
    // its colour running across the whole group. Light added to the backdrop,
    // so it glows saturated over dark and pale over bright, and partly painted
    // over, so it still shows on light glass; its pooled light is added,
    // whiter, like the rim lines. It comes last, where few values are alive.
    if (liquidPrism.x > 0.0 && liquidPrism.z > 0.5) {
        vec4  hue = liquidPrismColor(prismAt);
        vec3  light = hue.rgb * scale;
        lin = mix(lin, light, 0.6 * hue.a * prismFill);
        // Where it adds up it rolls off instead of burning to flat white.
        lin = liquidRollOff(lin, lin + light * (hue.a * prismGlow) + mix(light, vec3(scale), 0.55) * (hue.a * prismRimLight), scale);
    }

    vec3 glass = fromLinear(vec4(max(lin, vec3(0.0)), 1.0), acrylicTransferFunction).rgb;
    return mix(glass, liquidFinish(vec4(glass, 1.0)).rgb, e);
}

vec4 applyLiquid() {
    vec2  frag = gl_FragCoord.xy;
    bool  bounded = liquidShadow.w > 0.5;
    float groupEffect = clamp(acrylicStrength, 0.0, 1.0) * clamp(liquidMaterialize, 0.0, 1.0);
    float frost = 1.0 - clamp(acrylicClarity, 0.0, 1.0);
    // Frosted glass scatters the light that clear glass gathers.
    float pool = clamp(liquidOptics.x, 0.0, 1.0) * mix(0.35, 1.0, 1.0 - frost);

    // The widest bezel there is (liquidBezel at full effect, before a shape caps it).
    float bezelMax = max(acrylicBulb, 0.0) * max(liquidThickness, 0.0);
    float shadowReach = bounded ? max(liquidShadow.y, 0.5) + max(liquidShadow.z, 0.0) : 0.0;
    // The pooled light reaches past the bezel; the lens gradient stays smooth
    // as deep as it goes.
    SLiquidField field;
    bool         hit = liquidField(frag, 2.0 * max(liquidMerge, 0.0) + bezelMax + shadowReach + 2.0, bezelMax * (pool > 0.0 ? LIQUID_POOL_REACH : 1.0), field);
    // Far from every shape the bounded pass leaves the scene as it is.
    if (!hit && bounded)
        return texelFetch(liquidSource, ivec2(frag), 0);

    float aa = clamp(abs(field.grad.x) + abs(field.grad.y), 0.5, 1.5);
    float coverage = hit ? clamp(0.5 - field.dist / aa, 0.0, 1.0) : 0.0;
    float e = groupEffect * field.strength;
    // The hairline of bounded mode, one pixel wide just outside the edge. It
    // is darkest on the side away from the light, where no rim tells the edge;
    // on the lit side the rim does, and a full line there would read as an
    // outline. Stencilled mode draws no hairline; what it needs outside the
    // glass instead is how frosted to show the body. Both are worked out here,
    // before the glass, and one value carries whichever the mode needs past
    // it to the outside (see below), so the glass keeps one value fewer alive
    // across it (Mesa's Intel compiler keeps the finish 16 wide only so).
    vec2  outward = field.grad * inversesqrt(max(dot(field.grad, field.grad), 0.00000001));
    float hairlineOrFrost = bounded ? LIQUID_HAIRLINE * e * clamp(1.0 - abs(field.dist / aa - 0.5), 0.0, 1.0) * mix(1.0, 0.3, smoothstep(-0.2, 0.8, dot(outward, LIQUID_LIGHT))) : frost * min(groupEffect / (1.0 - LIQUID_FROST_SETTLE), 1.0);

    // Inside the glass. Without effect it is the scene's own texel.
    vec3 finished = vec3(0.0);
    if (coverage > 0.0)
        finished = e > 0.0 ? liquidGlass(frag, field, e, frost, pool) : texelFetch(liquidSource, ivec2(frag), 0).rgb;
    if (coverage >= 1.0)
        return vec4(finished, 1.0);

    // Outside the glass.
    vec4 outside;
    if (bounded) {
        // The untouched scene, then the shadow the glass casts down the screen
        // and the hairline hugging the edge. Exact where neither reaches, so
        // the composite of the group's bounds leaves no seam. The shadow needs
        // the outline only, as far as it and the merge reach.
        float shade = 0.0, halo = 0.0;
        float shadowRadius = max(liquidShadow.y, 0.5);
        if (liquidShadow.x > 0.0 && groupEffect > 0.0) {
            SLiquidField under;
            if (liquidField(frag - vec2(0.0, liquidShadow.z), shadowRadius + 2.0 * max(liquidMerge, 0.0) + 2.0, 0.0, under)) {
                shade = liquidShadow.x * groupEffect * under.strength * (1.0 - smoothstep(-0.35 * shadowRadius, shadowRadius, under.dist));
                // The prism's halo: a little of the rim's light spills onto
                // the scene just outside the outline, falling off fast and
                // gone well inside the margin the compositor draws for the
                // shadow (with no shadow there is no margin, and no halo).
                // It comes from the shadow's own copy of the outline, lowered
                // by its drop: measured from there plus the drop it is the
                // distance itself below the glass, a drop more beside it and
                // two more above it, so it is a halo below the glass that
                // fades out round the sides and is all but gone along the
                // top, whichever shape is nearest. It needs no value of the
                // glass (frosted glass, which lets less of it out, is read
                // from the uniform again), and it lights the edge's own
                // antialiased pixels too.
                if (liquidPrism.x > 0.0 && liquidPrism.z > 0.5) {
                    float px = max(liquidLight.w, 1.0);
                    float drop = max(liquidShadow.z, 0.0);
                    float spill = max(under.dist + drop, 0.0);
                    float haloReach = min(LIQUID_HALO_REACH * px, shadowRadius + drop - 4.0 * px);
                    if (spill < haloReach)
                        halo = LIQUID_HALO * clamp(liquidPrism.x, 0.0, 1.0) * groupEffect * under.strength * (0.4 + 0.6 * clamp(acrylicClarity, 0.0, 1.0)) * exp(-spill / (LIQUID_HALO_FALL * px)) *
                            (1.0 - smoothstep(0.4 * haloReach, haloReach, spill));
                }
            }
        }
        outside = texelFetch(liquidSource, ivec2(frag), 0);
        // Bounded: the hairline (see hairlineOrFrost).
        outside.rgb *= (1.0 - shade) * (1.0 - hairlineOrFrost);

        // The halo, light added to the scene in the colour of the edge it
        // leaves: it shows over a dark backdrop and fades into a bright one.
        // As much as the backdrop has room for: it is faint, so it never
        // needs the glass' roll-off.
        if (halo > 0.0) {
            vec3  hue = liquidPrismHaloColor(clamp(dot(liquidPrismRamp.xyz, vec3(frag, 1.0)), 0.0, 1.0));
            float scale = max(acrylicLuminanceScale, 0.001);
            vec3  lin = toLinearRGB(outside.rgb, acrylicTransferFunction);
            lin += hue * (scale * halo) * clamp(1.0 - lin / scale, 0.0, 1.0);
            outside.rgb = fromLinear(vec4(max(lin, vec3(0.0)), 1.0), acrylicTransferFunction).rgb;
        }
    } else {
        // The surface's own alpha clips this pass: show the glass body without
        // its lens, tint or light, as frosted as the group (stencilled mode:
        // hairlineOrFrost carries the frost, ramped in as inside the glass).
        vec3 body = liquidBackdrop(frag / vec2(textureSize(liquidSource, 0)), hairlineOrFrost);
        outside = vec4(mix(body, liquidFinish(vec4(body, 1.0)).rgb, groupEffect), 1.0);
    }

    // Written so that glass equal to the outside returns the outside exactly.
    return outside + (vec4(finished, 1.0) - outside) * coverage;
}

void main() {
    if (acrylicLiquid != 0) {
        // The liquid path finishes its own pixels: the ones outside the glass
        // must stay exactly the scene.
        if (acrylicEnabled != 0)
            fragColor = applyLiquid();
        else
            fragColor = liquidFinish(vec4(liquidLevel(tex, gl_FragCoord.xy / vec2(textureSize(tex, 0)), 0.25), 1.0));
        return;
    }

    vec4 color = texture(tex, v_texcoord);
    if (acrylicEnabled != 0)
        color = applyAcrylic(color);

    fragColor = blurFinish(color, v_texcoord, noise, brightness
#if USE_CM
                           ,
                           sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}
