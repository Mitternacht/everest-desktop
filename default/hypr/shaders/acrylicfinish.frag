#version 300 es
#define ALLOW_INCLUDES
#extension GL_ARB_shading_language_include : enable

precision highp float;

in vec2 v_texcoord;
uniform sampler2D tex;
uniform sampler2D sharpTex;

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
// Everest liquid glass (acrylicLiquid = 1). The provider hands this pass a
// reduced-resolution backdrop instead of a full one: `sharpTex` holds level 1
// (half resolution, lightly softened, the clear layer) in its top-left half and
// `tex` holds level 2 (quarter resolution, frosted) in its top-left quarter.
// One pass draws the whole material: a rounded-box SDF and its gradient; a
// convex bezel that pulls the backdrop inward like thick glass (quarter-circle
// displacement); frost, tint and dimming; a thin two-sided specular rim; and a
// Fresnel glow inside the bezel. Interior pixels read two texels, bezel pixels
// four. Settings: refraction = shift at the edge in pixels, bulb = bezel width,
// clarity = clear share, aberration = rim colour split, tint and dim as before.
const vec2  LIQUID_LIGHT = vec2(-0.6, 0.8);   // toward the light, gl_FragCoord space
const float LIQUID_RIM = 0.55;                // specular line strength
const float LIQUID_RIM_DEPTH = 1.0;           // its distance inside the edge, px
const float LIQUID_RIM_WIDTH = 1.15;          // its half width, px
const float LIQUID_GLOW = 0.06;               // bezel fresnel glow

float liquidSDF(vec2 p, vec2 h, float r, float power, out vec2 grad) {
    vec2 q = abs(p) - h + r;
    vec2 m = max(q, 0.0);
    if (m.x > 0.0 && m.y > 0.0) {
        vec2 n = m / max(r, 0.0001);
        float len = r * pow(pow(n.x, power) + pow(n.y, power), 1.0 / power);
        grad = normalize(pow(n, vec2(power - 1.0))) * sign(p);
        return len - r;
    }
    grad = q.x > q.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
    return max(q.x, q.y) - r;
}

vec3 liquidFetch(sampler2D t, vec2 uv, float scale) {
    vec2 halfTexel = 0.5 / vec2(textureSize(t, 0));
    vec4 c = texture(t, clamp(uv * scale, halfTexel, vec2(scale) - halfTexel));
    return c.rgb / max(c.a, 0.001);
}

vec4 applyLiquid() {
    vec2 halfSize = acrylicExtent.zw * 0.5;
    vec2 p = gl_FragCoord.xy - acrylicExtent.xy - halfSize;
    float power = clamp(acrylicRoundingPower, 1.0, 10.0);
    float minHalf = min(halfSize.x, halfSize.y);
    float r = clamp(acrylicRadius, 0.0, minHalf);
    float effect = clamp(acrylicStrength, 0.0, 1.0);

    vec2 edgeNormal;
    float d = liquidSDF(p, halfSize, r, power, edgeNormal);
    float aa = max(fwidth(d), 0.5);
    float shape = clamp(0.5 - d / aa, 0.0, 1.0);

    vec2 dx = dFdx(v_texcoord);
    vec2 dy = dFdy(v_texcoord);

    // The bezel is at most two thirds of the half short side; its normal comes
    // from a corner at least as round as the bezel, so it never creases.
    float bezel = min(max(acrylicBulb, 1.0), minHalf * 0.66);
    vec2 n = edgeNormal;
    if (bezel > r) {
        float unused = liquidSDF(p, halfSize, min(bezel, minHalf), power, n);
    }
    float inside = max(-d, 0.0);
    float s = clamp(1.0 - inside / bezel, 0.0, 1.0);          // 1 at the edge
    float circle = 1.0 - sqrt(max(1.0 - s * s, 0.0));
    vec2 shiftPx = -n * circle * max(acrylicRefraction, 0.0) * effect;
    vec2 uv = v_texcoord + shiftPx.x * dx + shiftPx.y * dy;

    vec3 clear = liquidFetch(sharpTex, uv, 0.5);
    vec3 frosted = liquidFetch(tex, uv, 0.25);
    float dispersion = clamp(acrylicAberration, 0.0, 0.25) * 4.0;
    if (s > 0.0 && dispersion > 0.001) {
        vec2 spread = (shiftPx.x * dx + shiftPx.y * dy) * dispersion;
        clear.r = liquidFetch(sharpTex, uv + spread, 0.5).r;
        clear.b = liquidFetch(sharpTex, uv - spread, 0.5).b;
    }

    float frost = 1.0 - clamp(acrylicClarity, 0.0, 1.0);
    vec3 encoded = mix(clear, frosted, frost) * max(brightness, 1.0);
    vec3 lin = toLinearRGB(encoded, acrylicTransferFunction);
    vec3 frostedLin = toLinearRGB(frosted, acrylicTransferFunction);
    float scale = max(acrylicLuminanceScale, 0.001);
    float lum = clamp(dot(frostedLin, vec3(0.2126, 0.7152, 0.0722)) / scale, 0.0, 1.0);

    // Tint by absorption, then dim toward the tint over bright backdrops.
    float transmission = exp(-acrylicTint.a * effect);
    lin = lin * transmission + acrylicTint.rgb * (1.0 - transmission);
    float dim = clamp(acrylicDim, 0.0, 1.0) * effect * smoothstep(0.12, 0.85, lum);
    lin = mix(lin, acrylicTint.rgb, dim);

    // Light: a specular line just inside the edge, bright where the edge faces
    // the light, fainter on the opposite edge, a little all round; and Fresnel
    // brightening across the steep bezel.
    float facing = dot(n, LIQUID_LIGHT);
    float lit = facing > 0.0 ? facing * facing : 0.0;
    float far = facing < 0.0 ? facing * facing : 0.0;
    float lineOffset = (inside - LIQUID_RIM_DEPTH) / LIQUID_RIM_WIDTH;
    float line = exp(-lineOffset * lineOffset);
    float spec = LIQUID_RIM * line * (0.1 + 1.0 * lit + 0.75 * far);
    float fres = LIQUID_GLOW * s * s * s * (0.55 + 0.45 * abs(facing));
    lin += vec3(scale) * (spec + fres) * effect * (1.0 - 0.45 * lum);

    vec4 glass = fromLinear(vec4(max(lin, vec3(0.0)), 1.0), acrylicTransferFunction);
    // Outside the card the surface's own alpha clips the blur; show the clear layer.
    vec4 outside = vec4(liquidFetch(sharpTex, v_texcoord, 0.5), 1.0);
    return mix(outside, glass, shape);
}

void main() {
    vec4 color;
    if (acrylicLiquid != 0)
        color = acrylicEnabled != 0 ? applyLiquid() : vec4(liquidFetch(tex, v_texcoord, 0.25), 1.0);
    else {
        color = texture(tex, v_texcoord);
        if (acrylicEnabled != 0)
            color = applyAcrylic(color);
    }

    fragColor = blurFinish(color, v_texcoord, noise, brightness
#if USE_CM
                           ,
                           sourceTF, targetTF, convertMatrix, srcTFRange, dstTFRange
#endif
    );
}
