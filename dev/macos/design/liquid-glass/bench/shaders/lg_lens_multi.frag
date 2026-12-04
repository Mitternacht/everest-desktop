#version 300 es
// Everest liquid glass: one pass per glass shape, drawn straight into the
// scene. It reads a shared, reduced-resolution backdrop: `clearTex` (half
// resolution, lightly softened) and `blurTex` (quarter resolution, frosted).
//
// Per pixel: an analytic rounded-box SDF and its gradient; a convex bezel
// whose displacement pulls the backdrop inward like thick glass (quarter-circle
// map, as in Kyant0's Apache-2.0 lens); frost; tint and adaptive dimming; a thin
// two-sided specular rim; a Fresnel glow in the bezel; an optional soft shadow
// outside. Interior pixels take two texture fetches, bezel pixels four.
precision highp float;

uniform sampler2D clearTex;
uniform sampler2D blurTex;
uniform vec2  screenSize;     // target size in pixels
uniform int   count;          // shapes in this group (1..4)
uniform vec4  boxes[4];       // shape boxes in target pixels
uniform float radii[4];
uniform float merge;          // smooth-union distance in pixels
uniform float power;          // corner exponent (2 = circular)
uniform float bezel;          // bezel width in pixels
uniform float refraction;     // displacement at the edge in pixels (+ inward)
uniform float frost;          // 0 clear .. 1 frosted
uniform vec4  tint;           // linear rgb, amount
uniform float dimAmount;      // extra pull toward tint over bright backdrop
uniform vec2  lightDir;       // unit vector toward the light, target pixel space
uniform float rim;            // specular rim strength
uniform float glow;           // bezel fresnel glow strength
uniform float dispersion;     // 0..0.3, rim colour split
uniform float pixel;          // physical pixels per logical pixel (monitor scale)
uniform vec4  shadow;         // alpha, radius px, y offset px, unused

out vec4 fragColor;

// Rounded box with an Lp corner; returns distance, writes the outward gradient.
float shapeSDF(vec2 p, vec2 h, float r, out vec2 grad) {
    vec2 q = abs(p) - h + r;
    vec2 m = max(q, 0.0);
    if (m.x > 0.0 && m.y > 0.0) {
        vec2 n = m / r;
        float len = r * pow(pow(n.x, power) + pow(n.y, power), 1.0 / power);
        grad = normalize(pow(n, vec2(power - 1.0))) * sign(p);
        return len - r;
    }
    grad = q.x > q.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
    return max(q.x, q.y) - r;
}

float groupSDF(vec2 frag, out vec2 grad) {
    vec2 g0;
    vec4 b = boxes[0];
    vec2 h0 = b.zw * 0.5;
    float d = shapeSDF(frag - b.xy - h0, h0, min(radii[0], min(h0.x, h0.y)), grad);
    for (int i = 1; i < 4; ++i) {
        if (i >= count) break;
        vec4 bi = boxes[i];
        vec2 hi = bi.zw * 0.5;
        vec2 gi;
        float di = shapeSDF(frag - bi.xy - hi, hi, min(radii[i], min(hi.x, hi.y)), gi);
        float k = max(merge, 0.001);
        float w = clamp(0.5 + 0.5 * (di - d) / k, 0.0, 1.0);   // weight of the current union
        d = mix(di, d, w) - k * w * (1.0 - w);
        grad = normalize(mix(gi, grad, w) + 1e-5);
    }
    return d;
}

void main() {
    vec2 frag = gl_FragCoord.xy;
    vec2 edgeNormal;
    float d = groupSDF(frag, edgeNormal);
    float aa = max(fwidth(d), 0.5);
    float cover = clamp(0.5 - d / aa, 0.0, 1.0);
    if (cover <= 0.0) {
        vec2 sn;
        float sd = groupSDF(frag - vec2(0.0, shadow.z), sn);
        float a = shadow.x * (1.0 - smoothstep(-shadow.y * 0.35, shadow.y, sd));
        fragColor = vec4(0.0, 0.0, 0.0, a);
        return;
    }
    float bz = bezel;
    vec2 n2 = edgeNormal;
    float inside = -d;
    float s = clamp(1.0 - inside / bz, 0.0, 1.0);   // 1 at the edge, 0 past the bezel
    float circle = 1.0 - sqrt(max(1.0 - s * s, 0.0));

    vec2 uv = frag / screenSize;
    vec2 shift = -n2 * circle * refraction;          // inward, in pixels
    vec2 duv = shift / screenSize;

    vec3 clear = texture(clearTex, uv + duv).rgb;
    vec3 blurred = texture(blurTex, uv + duv).rgb;
    if (s > 0.0 && dispersion > 0.0) {
        clear.r = texture(clearTex, uv + duv * (1.0 + dispersion)).r;
        clear.b = texture(clearTex, uv + duv * (1.0 - dispersion)).b;
    }

    // Light work in (approximately) linear light.
    vec3 base = mix(clear, blurred, frost);
    vec3 lin = base * base;
    vec3 blurLin = blurred * blurred;
    float lum = dot(blurLin, vec3(0.2126, 0.7152, 0.0722));
    vec3 tintLin = tint.rgb;
    float veil = clamp(tint.a + dimAmount * smoothstep(0.12, 0.75, lum), 0.0, 1.0);
    lin = mix(lin, tintLin, veil);

    // Light: the facing of the edge toward the light.
    float facing = dot(n2, lightDir);
    float lit = facing > 0.0 ? facing * facing : 0.0;
    float far = facing < 0.0 ? facing * facing : 0.0;

    // A specular line a pixel and a half wide hugging the edge, bright where
    // the edge faces the light and, fainter, on the opposite edge where the
    // light leaves the glass; a little all around.
    float lineDepth = inside / pixel - 0.6;
    float line = exp(-lineDepth * lineDepth * 1.6);
    float spec = rim * line * (0.22 + 0.9 * lit + 0.55 * far);

    // Fresnel: the steep bezel reflects more of the (bright) surroundings.
    float fres = glow * s * s * s * (0.55 + 0.45 * abs(facing));

    float over = 1.0 - 0.45 * lum;
    lin += vec3(spec + fres) * over;

    vec3 rgb = sqrt(max(lin, 0.0));
    fragColor = vec4(rgb * cover, cover);
}
