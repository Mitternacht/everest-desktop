// finishbench: headless GLES 3 render of Everest's liquid glass finish pass.
//
// Runs the real default/hypr/shaders/acrylicfinish.frag (expanded by
// finish-expand.py, linked against Hyprland's tex300.vert) on a DRM render node
// with the three inputs the compositor's liquid path gives it:
//   liquidSource (unit 2) the full-resolution scene
//   sharpTex     (unit 1) level 1, half resolution, in the top-left half
//   tex          (unit 0) level 2, frosted, in the top-left quarter
// The pyramid is built with Hyprland's own blur1/blur2 the way liquidBlurGL
// does. gl_FragCoord.y runs down the picture, as it does down the screen in the
// compositor. Writes a PPM and can check the pass's invariants.
//
//   finishbench NODE                      print the node's renderer
//   finishbench NODE SHADER_DIR BG.rgba WIDTH HEIGHT OUT.ppm [key=value ...] [next key=value ...]
//
// The keys describe one group (one blur call of the compositor); `next` draws
// it and starts another over the result, keeping the settings. Lengths are
// logical pixels and are multiplied by scale= (shapes, merge, shadow, pointer)
// or lensscale= (refraction, bulb, shift limit; defaults to scale). probe=x,y,w,h
// prints the mean colour and linear luminance of a logical region of the
// group's picture. prism_colors=rrggbb[aa],... (up to 10) are converted to
// OkLab as the compositor's gradient keeps them, prism_angle= is in degrees
// and folded with the group's bounds into the ramp as the compositor does.
// See finishbench.sh for the keys in use.
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <gbm.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MAX_SHAPES 16
#define MAX_PROBES 8
// Hyprland's LayerMaterial::PRISM_RIPPLE: the share of a joined edge's light
// left showing while glass pours. -DPRISM_RIPPLE=... to try another.
#ifndef PRISM_RIPPLE
#define PRISM_RIPPLE 0.05f
#endif

typedef struct { GLuint fbo, tex; } FB;

static int    W, H;
static GLuint vao;

static FB fbMake(GLenum internal, GLenum type) {
    FB f = {0, 0};
    glGenTextures(1, &f.tex);
    glBindTexture(GL_TEXTURE_2D, f.tex);
    glTexImage2D(GL_TEXTURE_2D, 0, internal, W, H, 0, GL_RGBA, type, NULL);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glGenFramebuffers(1, &f.fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, f.fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, f.tex, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        fprintf(stderr, "fbo incomplete\n");
        exit(1);
    }
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    return f;
}

static char* readFile(const char* path, long* size) {
    FILE* f = fopen(path, "rb");
    if (!f) { perror(path); exit(1); }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char* s = malloc(n + 1);
    if (fread(s, 1, n, f) != (size_t)n) { perror(path); exit(1); }
    s[n] = 0;
    fclose(f);
    if (size) *size = n;
    return s;
}

static GLuint compile(GLenum type, const char* src, const char* name) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    char log[16384];
    glGetShaderInfoLog(s, sizeof log, NULL, log);
    if (!ok) {
        fprintf(stderr, "compile %s FAILED:\n%s\n", name, log);
        exit(1);
    }
    if (log[0]) fprintf(stderr, "compile %s log: %s\n", name, log);
    return s;
}

static GLuint link2(const char* vs, const char* fs, const char* name) {
    GLuint p = glCreateProgram();
    glAttachShader(p, compile(GL_VERTEX_SHADER, vs, "tex300.vert"));
    glAttachShader(p, compile(GL_FRAGMENT_SHADER, fs, name));
    glBindAttribLocation(p, 0, "pos");
    glBindAttribLocation(p, 1, "texcoord");
    glLinkProgram(p);
    GLint ok;
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    char log[16384];
    glGetProgramInfoLog(p, sizeof log, NULL, log);
    if (!ok) {
        fprintf(stderr, "link %s FAILED:\n%s\n", name, log);
        exit(1);
    }
    if (log[0]) fprintf(stderr, "link %s log: %s\n", name, log);
    return p;
}

static GLuint program(const char* dir, const char* frag) {
    char path[1024];
    snprintf(path, sizeof path, "%s/tex300.vert", dir);
    char* vs = readFile(path, NULL);
    snprintf(path, sizeof path, "%s/%s", dir, frag);
    char*  fs = readFile(path, NULL);
    GLuint p  = link2(vs, fs, frag);
    free(vs);
    free(fs);
    return p;
}

#define U(p, n) glGetUniformLocation(p, n)

// Hyprland's full quad through its projection: position (0,0) is the top left
// of the monitor, lands on NDC (-1,-1), which is row 0 of the target.
static void drawQuad(GLuint p) {
    static const float proj[9] = {2, 0, -1, 0, 2, -1, 0, 0, 1};
    glUniformMatrix3fv(U(p, "proj"), 1, GL_TRUE, proj);
    glBindVertexArray(vao);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static void bindTex(int unit, GLuint tex) {
    glActiveTexture(GL_TEXTURE0 + unit);
    glBindTexture(GL_TEXTURE_2D, tex);
}

static float srgbToLinear(float v) { return v <= 0.04045f ? v / 12.92f : powf((v + 0.055f) / 1.055f, 2.4f); }

static int cmpf(const void* a, const void* b) {
    float x = *(const float*)a, y = *(const float*)b;
    return (x > y) - (x < y);
}

// ---------------------------------------------------------------- settings
typedef struct { float x, y, w, h, radius, power, strength; } Shape;

static struct {
    Shape shapes[MAX_SHAPES];
    int   count;
    int   liquid, enabled, mode, cm, levels, tf, floatTarget, composite, timeRuns;
    float scale, lensScale;
    float merge, materialize, thickness;
    float shadowAlpha, shadowSize, shadowOffset;
    float pointerX, pointerY, pointerRadius, pointerIntensity;
    float rim, glow, saturation;
    float caustic, magnify, depth;
    float prism, prismReach, prismAngle;
    int   prismCount;
    float prismLab[40];
    float refraction, maxRefraction, bulb, clarity, aberration, dim, strength;
    float tint[4];
    float lumScale, noise, brightness, vibrancy, vibrancyDarkness, blurStrength;
    float ior, checkMargin;
    float probes[MAX_PROBES][4];
    int   probeCount;
    const char* check;
    const char* sceneOut;
} S = {
    .liquid = 1, .enabled = 1, .mode = 1, .levels = 4, .tf = 9,
    .scale = 1, .lensScale = -1,
    .materialize = 1, .thickness = 1,
    .shadowAlpha = 0.24f, .shadowSize = 28, .shadowOffset = 8,
    .pointerRadius = 140,
    .rim = 0.6f, .glow = 0.07f, .saturation = 1.2f,
    .prismReach = 40,
    .refraction = 16, .maxRefraction = 24, .bulb = 22, .aberration = 0.02f, .dim = 0.6f, .strength = 1,
    .tint = {0x0c / 255.f, 0x0d / 255.f, 0x12 / 255.f, 0x26 / 255.f},
    .lumScale = 1, .noise = 0.01f, .brightness = 1.08f, .vibrancy = 0.7f, .vibrancyDarkness = 0.3f, .blurStrength = 1,
    .checkMargin = -1,
};

static void parse(const char* arg) {
    const char* eq = strchr(arg, '=');
    if (!eq) { fprintf(stderr, "bad argument %s\n", arg); exit(1); }
    char key[64];
    snprintf(key, sizeof key, "%.*s", (int)(eq - arg), arg);
    const char* v = eq + 1;
    float       f = strtof(v, NULL);
#define F(name, field) if (!strcmp(key, name)) { S.field = f; return; }
#define I(name, field) if (!strcmp(key, name)) { S.field = atoi(v); return; }
    I("liquid", liquid) I("enabled", enabled) I("mode", mode) I("cm", cm) I("levels", levels) I("tf", tf)
    I("float", floatTarget) I("composite", composite) I("time", timeRuns)
    F("scale", scale) F("lensscale", lensScale) F("merge", merge) F("materialize", materialize) F("thickness", thickness)
    F("rim", rim) F("glow", glow) F("saturation", saturation) F("refraction", refraction) F("maxrefraction", maxRefraction)
    F("caustic", caustic) F("magnify", magnify) F("depth", depth)
    F("prism", prism) F("prism_reach", prismReach) F("prism_angle", prismAngle)
    F("bulb", bulb) F("clarity", clarity) F("aberration", aberration) F("dim", dim) F("strength", strength)
    F("lumscale", lumScale) F("noise", noise) F("brightness", brightness) F("vibrancy", vibrancy)
    F("vibrancy_darkness", vibrancyDarkness) F("blurstrength", blurStrength) F("ior", ior) F("margin", checkMargin)
#undef F
#undef I
    if (!strcmp(key, "shape")) {
        if (S.count >= MAX_SHAPES) { fprintf(stderr, "too many shapes\n"); exit(1); }
        Shape* s = &S.shapes[S.count++];
        s->power = 2;
        s->strength = 1;
        if (sscanf(v, "%f,%f,%f,%f,%f,%f,%f", &s->x, &s->y, &s->w, &s->h, &s->radius, &s->power, &s->strength) < 5) { fprintf(stderr, "bad shape %s\n", v); exit(1); }
        return;
    }
    if (!strcmp(key, "shadow")) { sscanf(v, "%f,%f,%f", &S.shadowAlpha, &S.shadowSize, &S.shadowOffset); return; }
    if (!strcmp(key, "pointer")) { sscanf(v, "%f,%f,%f", &S.pointerX, &S.pointerY, &S.pointerIntensity); return; }
    if (!strcmp(key, "tint")) { // rrggbbaa, as in the config's rgba(...)
        unsigned c = strtoul(v, NULL, 16);
        S.tint[0] = ((c >> 24) & 255) / 255.f;
        S.tint[1] = ((c >> 16) & 255) / 255.f;
        S.tint[2] = ((c >> 8) & 255) / 255.f;
        S.tint[3] = (c & 255) / 255.f;
        return;
    }
    if (!strcmp(key, "prism_colors")) { // rrggbb[aa],rrggbb[aa],... as the config's gradient colours
        S.prismCount = 0;
        for (const char* c = v; *c && S.prismCount < 10;) {
            char* end;
            unsigned long hex = strtoul(c, &end, 16);
            int digits = (int)(end - c);
            if (digits != 6 && digits != 8) { fprintf(stderr, "bad prism colour in %s\n", v); exit(1); }
            unsigned rgba = digits == 6 ? (unsigned)(hex << 8) | 0xff : (unsigned)hex;
            // OkLab from sRGB as Hyprland's colours keep it (hyprgraphics: the sRGB curve).
            double lin[3];
            for (int k = 0; k < 3; ++k) {
                double s = ((rgba >> (24 - 8 * k)) & 255) / 255.0;
                lin[k] = s >= 0.04045 ? pow((s + 0.055) / 1.055, 2.4) : s / 12.92;
            }
            double l = cbrt(0.4122214708 * lin[0] + 0.5363325363 * lin[1] + 0.0514459929 * lin[2]);
            double m = cbrt(0.2119034982 * lin[0] + 0.6806995451 * lin[1] + 0.1073969566 * lin[2]);
            double s = cbrt(0.0883024619 * lin[0] + 0.2817188376 * lin[1] + 0.6299787005 * lin[2]);
            float* lab = &S.prismLab[S.prismCount++ * 4];
            lab[0] = (float)(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s);
            lab[1] = (float)(1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s);
            lab[2] = (float)(0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s);
            lab[3] = (rgba & 255) / 255.f;
            c = *end == ',' ? end + 1 : end;
        }
        return;
    }
    if (!strcmp(key, "probe")) {
        if (S.probeCount >= MAX_PROBES) { fprintf(stderr, "too many probes\n"); exit(1); }
        float* r = S.probes[S.probeCount++];
        if (sscanf(v, "%f,%f,%f,%f", &r[0], &r[1], &r[2], &r[3]) != 4) { fprintf(stderr, "bad probe %s\n", v); exit(1); }
        return;
    }
    if (!strcmp(key, "check")) { S.check = v; return; }
    if (!strcmp(key, "sceneout")) { S.sceneOut = v; return; }
    fprintf(stderr, "unknown key %s\n", key);
    exit(1);
}

// ---------------------------------------------------------------- passes
static GLuint pBlur1, pBlur2, pFinish, pComposite;
static FB     scene, clearFB, fbA, fbB, outFB, finalFB;

// Level n is written into the top-left 1/2^n of a full-size buffer. The real
// working damage overhangs the monitor by the reach, which pads level edges.
static void blurPass(FB* target, GLuint input, int down, int level) {
    GLuint p = down ? pBlur1 : pBlur2;
    glBindFramebuffer(GL_FRAMEBUFFER, target->fbo);
    glViewport(0, 0, W, H);
    glUseProgram(p);
    bindTex(0, input);
    glUniform1i(U(p, "tex"), 0);
    glUniform1f(U(p, "radius"), 1.25f * S.blurStrength);
    if (down) {
        glUniform2f(U(p, "halfpixel"), 0.5f / (W / 2.f), 0.5f / (H / 2.f));
        glUniform1i(U(p, "passes"), S.levels);
        glUniform1f(U(p, "vibrancy"), S.vibrancy);
        glUniform1f(U(p, "vibrancy_darkness"), S.vibrancyDarkness);
    } else
        glUniform2f(U(p, "halfpixel"), 0.5f / (W * 2.f), 0.5f / (H * 2.f));
    const float reach = 96;
    glEnable(GL_SCISSOR_TEST);
    glScissor(0, 0, (int)ceilf((W + reach) / (1 << level)), (int)ceilf((H + reach) / (1 << level)));
    drawQuad(p);
    glDisable(GL_SCISSOR_TEST);
}

// As liquidBlurGL: the scene to level 1 (kept), down to level N, up to level 2.
static FB* pyramid(FB** spare) {
    blurPass(&clearFB, scene.tex, 1, 1);
    FB* current = &clearFB;
    FB* next = &fbA;
    for (int level = 2; level <= S.levels; ++level) {
        blurPass(next, current->tex, 1, level);
        current = next;
        next = current == &fbA ? &fbB : &fbA;
    }
    for (int level = S.levels - 1; level >= 2; --level) {
        blurPass(next, current->tex, 0, level);
        current = next;
        next = current == &fbA ? &fbB : &fbA;
    }
    *spare = current == &fbA ? &fbB : &fbA;
    return current;
}

static void finish(FB* frosted) {
    GLuint p = pFinish;
    float  s = S.scale, ls = S.lensScale;
    glBindFramebuffer(GL_FRAMEBUFFER, outFB.fbo);
    glViewport(0, 0, W, H);
    glUseProgram(p);
    bindTex(0, frosted->tex);
    bindTex(1, clearFB.tex);
    bindTex(2, scene.tex);
    glActiveTexture(GL_TEXTURE0);
    glUniform1i(U(p, "tex"), 0);
    glUniform1i(U(p, "sharpTex"), 1);
    glUniform1i(U(p, "liquidSource"), 2);
    glUniform1f(U(p, "noise"), S.noise);
    glUniform1f(U(p, "brightness"), S.brightness);

    // the legacy single shape: the first one
    Shape first = S.count ? S.shapes[0] : (Shape){0, 0, 0, 0, 0, 2, 1};
    glUniform1i(U(p, "acrylicEnabled"), S.enabled && S.count > 0);
    glUniform4f(U(p, "acrylicExtent"), first.x * s, first.y * s, first.w * s, first.h * s);
    glUniform1f(U(p, "acrylicRadius"), first.radius * s);
    glUniform1f(U(p, "acrylicRoundingPower"), first.power);
    glUniform1f(U(p, "acrylicRefraction"), S.refraction * ls);
    glUniform1f(U(p, "acrylicBulb"), S.bulb * ls);
    glUniform1f(U(p, "acrylicClarity"), S.clarity);
    glUniform1f(U(p, "acrylicAberration"), S.aberration);
    glUniform1f(U(p, "acrylicDim"), S.dim);
    glUniform1f(U(p, "acrylicIor"), S.ior);
    glUniform1f(U(p, "acrylicLensNorm"), 1.f);
    glUniform4f(U(p, "acrylicTint"), srgbToLinear(S.tint[0]) * S.lumScale, srgbToLinear(S.tint[1]) * S.lumScale, srgbToLinear(S.tint[2]) * S.lumScale,
                -logf(fmaxf(1.f - S.tint[3], 0.0001f)));
    glUniform1f(U(p, "acrylicStrength"), S.strength);
    glUniform1i(U(p, "acrylicTransferFunction"), S.tf);
    glUniform1f(U(p, "acrylicLuminanceScale"), S.lumScale);

    // the liquid contract (LIQUID-GLASS-SPEC 2.7), physical pixels
    float boxes[MAX_SHAPES * 4] = {0}, shapes[MAX_SHAPES * 4] = {0};
    for (int i = 0; i < S.count; ++i) {
        Shape b = S.shapes[i];
        boxes[i * 4 + 0] = b.x * s;
        boxes[i * 4 + 1] = b.y * s;
        boxes[i * 4 + 2] = b.w * s;
        boxes[i * 4 + 3] = b.h * s;
        shapes[i * 4 + 0] = fminf(b.radius, fminf(b.w, b.h) * 0.5f) * s;
        shapes[i * 4 + 1] = b.power;
        shapes[i * 4 + 2] = b.strength;
    }
    // The prism's cover of each lower edge, as Hyprland's
    // LayerMaterial::prismCover works it out: the part that joined glass
    // carries on below.
    for (int i = 0; S.prism > 0.f && i < S.count; ++i) {
        float* a = &boxes[i * 4];
        if (!(a[2] > 0.f) || !(a[3] > 0.f))
            continue;
        float merge = fmaxf(S.merge * s, 0.f), bottom = a[1] + a[3], half = 0.5f * fminf(a[2], a[3]);
        float band = fmaxf(0.5f * fminf(S.prismReach * s, half), 1.f), sum = 0.f;
        float edge = fmaxf(a[2] - 2.f * fminf(fmaxf(shapes[i * 4], 0.f), half), 0.25f * a[2]), left = a[0] + 0.5f * (a[2] - edge);
        for (int j = 0; j < S.count; ++j) {
            float* b = &boxes[j * 4];
            if (j == i || !(b[2] > 0.f) || !(b[3] > 0.f) || !(S.shapes[j].strength > 0.f))
                continue;
            float joined = fminf(fmaxf((0.5f * merge - (b[1] - bottom)) / fmaxf(0.25f * merge, 1.f), 0.f), 1.f);
            float spread = 0.25f * merge * joined;
            float across = fminf(fmaxf((fminf(left + edge, b[0] + b[2] + spread) - fmaxf(left, b[0] - spread)) / edge, 0.f), 1.f);
            float deeper = fminf(fmaxf((b[1] + b[3] - bottom) / band, 0.f), 1.f);
            sum += across * joined * deeper * fminf(S.shapes[j].strength, 1.f);
        }
        float pour = fminf(fmaxf((fmaxf(S.merge, 0.f) - 12.f) / 12.f, 0.f), 1.f);
        pour = pour * pour * (3.f - 2.f * pour);
        shapes[i * 4 + 3] = isfinite(sum) ? fminf(fmaxf(sum, 0.f), 1.f) * (1.f - PRISM_RIPPLE * pour) : 0.f;
    }
    glUniform1i(U(p, "acrylicLiquid"), S.liquid);
    glUniform1i(U(p, "liquidCount"), S.count);
    glUniform4fv(U(p, "liquidBoxes"), MAX_SHAPES, boxes);
    glUniform4fv(U(p, "liquidShapes"), MAX_SHAPES, shapes);
    glUniform1f(U(p, "liquidMerge"), S.merge * s);
    glUniform1f(U(p, "liquidMaterialize"), S.materialize);
    glUniform1f(U(p, "liquidThickness"), S.thickness);
    glUniform4f(U(p, "liquidShadow"), S.shadowAlpha, S.shadowSize * s, S.shadowOffset * s, (float)S.mode);
    glUniform4f(U(p, "liquidPointer"), S.pointerX * s, S.pointerY * s, S.pointerRadius * s, S.pointerIntensity);
    glUniform4f(U(p, "liquidLight"), S.rim, S.glow, S.saturation, s);
    glUniform1f(U(p, "liquidShiftMax"), fmaxf(S.maxRefraction, S.refraction) * ls * 1.5f);
    glUniform4f(U(p, "liquidOptics"), S.caustic, S.magnify, S.depth, 0.f);
    // The prism's colours run across the group's bounds, the angle folded as
    // Hyprland's border shader folds it: a pixel's place is one dot product.
    float x0 = 1e9f, y0 = 1e9f, x1 = -1e9f, y1 = -1e9f;
    for (int i = 0; i < S.count; ++i) {
        x0 = fminf(x0, boxes[i * 4]);
        y0 = fminf(y0, boxes[i * 4 + 1]);
        x1 = fmaxf(x1, boxes[i * 4] + boxes[i * 4 + 2]);
        y1 = fmaxf(y1, boxes[i * 4 + 1] + boxes[i * 4 + 3]);
    }
    float ramp[3] = {0.f, 0.f, 0.f};
    if (S.count > 0) {
        float angle = fmodf(S.prismAngle * 3.14159265f / 180.f, 6.2831853f);
        if (angle < 0.f)
            angle += 6.2831853f;
        int flipX = 0, flipY = 0;
        if (angle > 4.71f) {
            flipY = 1;
            angle = 6.28f - angle;
        } else if (angle > 3.14f) {
            flipX = flipY = 1;
            angle = angle - 3.14f;
        } else if (angle > 1.57f) {
            flipX = 1;
            angle = 3.14f - angle;
        }
        float sn = sinf(angle), ax = (1.f - sn) / fmaxf(x1 - x0, 1.f), ay = sn / fmaxf(y1 - y0, 1.f);
        ramp[0] = flipX ? -ax : ax;
        ramp[1] = flipY ? -ay : ay;
        ramp[2] = (flipX ? 1.f - sn + ax * x0 : -ax * x0) + (flipY ? sn + ay * y0 : -ay * y0);
    }
    glUniform4f(U(p, "liquidPrism"), S.prismCount > 0 ? S.prism : 0.f, S.prismReach * s, (float)S.prismCount, 0.f);
    glUniform4f(U(p, "liquidPrismRamp"), ramp[0], ramp[1], ramp[2], 0.f);
    glUniform4fv(U(p, "liquidPrismColors"), 10, S.prismLab);
    drawQuad(p);
}

// MODE 0 stand-in for the compositor's stencil: the finished buffer shows only
// inside each shape's rounded box, over the untouched scene.
static const char* COMPOSITE_FRAG =
    "#version 300 es\n"
    "precision highp float;\n"
    "in vec2 v_texcoord;\n"
    "uniform sampler2D tex;\n"
    "uniform vec4 box;\n"
    "uniform float radius;\n"
    "uniform float power;\n"
    "layout(location = 0) out vec4 fragColor;\n"
    "void main() {\n"
    "    vec2 h = box.zw * 0.5;\n"
    "    vec2 p = gl_FragCoord.xy - box.xy - h;\n"
    "    vec2 q = abs(p) - h + radius;\n"
    "    vec2 m = max(q, 0.0);\n"
    "    float corner = pow(pow(m.x, power) + pow(m.y, power), 1.0 / power);\n"
    "    float d = corner + min(max(q.x, q.y), 0.0) - radius;\n"
    "    fragColor = texture(tex, v_texcoord) * clamp(0.5 - d, 0.0, 1.0);\n"
    "}\n";

static void blit(FB* from, FB* to) {
    glBindFramebuffer(GL_READ_FRAMEBUFFER, from->fbo);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, to->fbo);
    glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST);
}

static void composite(void) {
    blit(&scene, &finalFB);
    glBindFramebuffer(GL_FRAMEBUFFER, finalFB.fbo);
    glViewport(0, 0, W, H);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(pComposite);
    bindTex(0, outFB.tex);
    glUniform1i(U(pComposite, "tex"), 0);
    for (int i = 0; i < S.count; ++i) {
        Shape b = S.shapes[i];
        float s = S.scale;
        glUniform4f(U(pComposite, "box"), b.x * s, b.y * s, b.w * s, b.h * s);
        glUniform1f(U(pComposite, "radius"), fminf(b.radius, fminf(b.w, b.h) * 0.5f) * s);
        glUniform1f(U(pComposite, "power"), b.power);
        drawQuad(pComposite);
    }
    glDisable(GL_BLEND);
}

static unsigned char* readBytes(FB* f) {
    unsigned char* px = malloc((size_t)W * H * 4);
    glBindFramebuffer(GL_FRAMEBUFFER, f->fbo);
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
    return px;
}

static void writePPM(const char* path, const unsigned char* px) {
    FILE* f = fopen(path, "wb");
    if (!f) { perror(path); exit(1); }
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    for (int i = 0; i < W * H; ++i)
        fwrite(px + i * 4, 1, 3, f);
    fclose(f);
}

// LIQUID-GLASS-SPEC 2.3: how far the merged outline may lie outside the boxes.
static float swell(int n) {
    float s = 0;
    for (int i = 2; i <= n; ++i)
        s = (1 + s) * (1 + s) / 4;
    return s;
}

// Pyramid, finish, checks and (for MODE 0) the stencil stand-in for the group
// in S over the current scene. Returns the picture as RGBA bytes.
static unsigned char* runPass(void) {
    glDisable(GL_BLEND);
    FB* spare;
    FB* frosted = pyramid(&spare);
    (void)spare;
    finish(frosted);

    unsigned char* scenePx = readBytes(&scene);
    if (S.sceneOut) writePPM(S.sceneOut, scenePx);

    unsigned char* outPx;
    if (S.floatTarget) {
        // Float target: any NaN or infinity the shader produces survives to here.
        float* fl = malloc((size_t)W * H * 4 * sizeof(float));
        glBindFramebuffer(GL_FRAMEBUFFER, outFB.fbo);
        glReadPixels(0, 0, W, H, GL_RGBA, GL_FLOAT, fl);
        long  bad = 0, range = 0;
        float low = 0, high = 0;
        outPx = malloc((size_t)W * H * 4);
        for (long i = 0; i < (long)W * H * 4; ++i) {
            float v = fl[i];
            if (isnan(v) || isinf(v)) { ++bad; v = (i / 4) % 2 ? 1 : 0; }
            else if (v < -0.001f || v > 1.5f) ++range;
            if (!isnan(v) && !isinf(v)) { low = fminf(low, v); high = fmaxf(high, v); }
            outPx[i] = (unsigned char)lrintf(fminf(fmaxf(v, 0), 1) * 255.f);
        }
        printf("float target: %ld NaN or infinite components, %ld outside [-0.001, 1.5] (smallest %.4f, largest %.4f)\n", bad, range, low, high);
        free(fl);
    } else
        outPx = readBytes(&outFB);

    if (S.check) {
        float s = S.scale;
        float margin = S.merge * s * swell(S.count) + (S.shadowAlpha > 0 ? (S.shadowSize + S.shadowOffset) * s : 0) + 1 + 2;
        if (S.checkMargin >= 0) margin = S.checkMargin; // physical pixels, to show the check can fail
        int   outsideOnly = !strcmp(S.check, "outside");
        long  differ = 0, tested = 0;
        int   worst = 0;
        for (int y = 0; y < H; ++y) {
            for (int x = 0; x < W; ++x) {
                if (outsideOnly) {
                    int inside = 0;
                    for (int i = 0; i < S.count && !inside; ++i) {
                        Shape b = S.shapes[i];
                        inside = x + 1 > b.x * s - margin && x < (b.x + b.w) * s + margin && y + 1 > b.y * s - margin && y < (b.y + b.h) * s + margin;
                    }
                    if (inside) continue;
                }
                ++tested;
                const unsigned char* a = outPx + ((size_t)y * W + x) * 4;
                const unsigned char* b = scenePx + ((size_t)y * W + x) * 4;
                int                  d = 0;
                for (int c = 0; c < 4; ++c)
                    d = abs(a[c] - b[c]) > d ? abs(a[c] - b[c]) : d;
                if (d) ++differ;
                if (d > worst) worst = d;
            }
        }
        printf("check %s: %ld of %ld pixels differ from the scene (largest difference %d/255)", S.check, differ, tested, worst);
        if (outsideOnly) printf(", tested further than %.1f px from every shape's box", margin);
        printf("\n");
    }
    free(scenePx);

    // Mean colour of each probe region: encoded bytes and linear luminance.
    for (int i = 0; i < S.probeCount; ++i) {
        const float* r = S.probes[i];
        float        s = S.scale;
        int          x0 = (int)(r[0] * s), y0 = (int)(r[1] * s), x1 = (int)((r[0] + r[2]) * s), y1 = (int)((r[1] + r[3]) * s);
        double       sum[3] = {0, 0, 0}, lum = 0, lowest = 1e9, highest = 0;
        long         n = 0;
        for (int y = y0 < 0 ? 0 : y0; y < y1 && y < H; ++y) {
            for (int x = x0 < 0 ? 0 : x0; x < x1 && x < W; ++x) {
                const unsigned char* c = outPx + ((size_t)y * W + x) * 4;
                double               l = 0.2126 * srgbToLinear(c[0] / 255.f) + 0.7152 * srgbToLinear(c[1] / 255.f) + 0.0722 * srgbToLinear(c[2] / 255.f);
                for (int k = 0; k < 3; ++k)
                    sum[k] += c[k];
                lum += l;
                lowest = l < lowest ? l : lowest;
                highest = l > highest ? l : highest;
                ++n;
            }
        }
        if (n)
            printf("probe %g,%g,%g,%g: mean rgb %.1f %.1f %.1f, luminance mean %.4f lowest %.4f highest %.4f\n", r[0], r[1], r[2], r[3], sum[0] / n, sum[1] / n,
                   sum[2] / n, lum / n, lowest, highest);
    }
    S.probeCount = 0;

    if (S.composite) {
        composite();
        free(outPx);
        outPx = readBytes(&finalFB);
    }
    return outPx;
}

// GPU time of the pyramid and of the finish for the group in S, drawn over the
// whole picture (the compositor draws only the damaged part of the group's bounds).
static void timePass(void) {
    if (!strstr((const char*)glGetString(GL_EXTENSIONS), "GL_EXT_disjoint_timer_query")) {
        fprintf(stderr, "no GL_EXT_disjoint_timer_query\n");
        return;
    }
    GLuint q[2];
    glGenQueries(2, q);
    FB*    spare;
    FB*    frosted;
    float* tp = calloc(S.timeRuns, sizeof(float));
    float* tf = calloc(S.timeRuns, sizeof(float));
    for (int r = -10; r < S.timeRuns; ++r) {
        glBeginQuery(GL_TIME_ELAPSED_EXT, q[0]);
        frosted = pyramid(&spare);
        glEndQuery(GL_TIME_ELAPSED_EXT);
        glBeginQuery(GL_TIME_ELAPSED_EXT, q[1]);
        for (int k = 0; k < 8; ++k) // several, so the pass outweighs the query's own overhead
            finish(frosted);
        glEndQuery(GL_TIME_ELAPSED_EXT);
        glFinish();
        GLuint a = 0, b = 0;
        glGetQueryObjectuiv(q[0], GL_QUERY_RESULT, &a);
        glGetQueryObjectuiv(q[1], GL_QUERY_RESULT, &b);
        if (r >= 0) { tp[r] = a / 1e6f; tf[r] = b / 8e6f; }
    }
    qsort(tp, S.timeRuns, sizeof(float), cmpf);
    qsort(tf, S.timeRuns, sizeof(float), cmpf);
    printf("full-frame %dx%d: pyramid median %.3f ms, finish median %.3f ms (p90 %.3f)\n", W, H, tp[S.timeRuns / 2], tf[S.timeRuns / 2], tf[S.timeRuns * 9 / 10]);
}

int main(int argc, char** argv) {
    if (argc != 2 && argc < 7) {
        fprintf(stderr, "usage: %s RENDER_NODE [SHADER_DIR BG.rgba WIDTH HEIGHT OUT.ppm [key=value ...] [next ...]]\n", argv[0]);
        return 1;
    }
    if (argc > 2) {
        W = atoi(argv[4]);
        H = atoi(argv[5]);
    }
    for (int i = 7; i < argc; ++i) // target format and shader variant are fixed for the run
        if (!strncmp(argv[i], "float=", 6) || !strncmp(argv[i], "cm=", 3)) parse(argv[i]);

    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror(argv[1]); return 1; }
    struct gbm_device* gbm = gbm_create_device(fd);
    PFNEGLGETPLATFORMDISPLAYEXTPROC getPlatformDisplay = (void*)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay dpy = getPlatformDisplay(EGL_PLATFORM_GBM_KHR, gbm, NULL);
    if (!eglInitialize(dpy, NULL, NULL)) { fprintf(stderr, "eglInitialize failed\n"); return 1; }
    eglBindAPI(EGL_OPENGL_ES_API);
    EGLint ctxAttr[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE};
    EGLContext ctx = eglCreateContext(dpy, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, ctxAttr);
    if (ctx == EGL_NO_CONTEXT || !eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) {
        fprintf(stderr, "EGL context failed\n");
        return 1;
    }
    printf("renderer: %s | %s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
    if (argc == 2) // only asked which driver this node is
        return 0;

    float  quad[] = {0, 0, 1, 0, 0, 1, 1, 1};
    GLuint vbo;
    glGenVertexArrays(1, &vao);
    glBindVertexArray(vao);
    glGenBuffers(1, &vbo);
    glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof quad, quad, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);
    glEnableVertexAttribArray(1);
    glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 0, 0);

    // Both variants the compositor builds must compile and link on this driver.
    GLuint pCM0 = program(argv[2], "finish-cm0.frag");
    GLuint pCM1 = program(argv[2], "finish-cm1.frag");
    printf("finish shader: USE_CM 0 and USE_CM 1 compiled and linked\n");
    static const char* liquidUniforms[] = {"acrylicLiquid", "liquidCount", "liquidBoxes", "liquidShapes", "liquidMerge", "liquidMaterialize", "liquidThickness",
                                           "liquidShadow", "liquidPointer", "liquidLight", "liquidShiftMax", "liquidOptics", "liquidPrism", "liquidPrismRamp", "liquidPrismColors",
                                           "liquidSource", "tex", "sharpTex"};
    for (size_t i = 0; i < sizeof liquidUniforms / sizeof *liquidUniforms; ++i)
        if (U(pCM0, liquidUniforms[i]) < 0) printf("WARNING: uniform %s is not active in the USE_CM 0 program\n", liquidUniforms[i]);
    pFinish = S.cm ? pCM1 : pCM0;
    pBlur1 = program(argv[2], "blur1.frag");
    pBlur2 = program(argv[2], "blur2.frag");
    {
        char path[1024];
        snprintf(path, sizeof path, "%s/tex300.vert", argv[2]);
        char* vs = readFile(path, NULL);
        pComposite = link2(vs, COMPOSITE_FRAG, "composite");
        free(vs);
    }

    if (S.floatTarget && !strstr((const char*)glGetString(GL_EXTENSIONS), "GL_EXT_color_buffer_float") &&
        !strstr((const char*)glGetString(GL_EXTENSIONS), "GL_EXT_color_buffer_half_float")) {
        fprintf(stderr, "no float colour buffers on this driver\n");
        return 1;
    }

    scene = fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);
    clearFB = fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);
    fbA = fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);
    fbB = fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);
    finalFB = fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);
    outFB = S.floatTarget ? fbMake(GL_RGBA16F, GL_HALF_FLOAT) : fbMake(GL_RGBA8, GL_UNSIGNED_BYTE);

    long  size = 0;
    char* pixels = readFile(argv[3], &size);
    if (size != (long)W * H * 4) { fprintf(stderr, "%s is %ld bytes, expected %dx%d RGBA\n", argv[3], size, W, H); return 1; }
    glBindTexture(GL_TEXTURE_2D, scene.tex);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    free(pixels);

    unsigned char* outPx = NULL;
    for (int i = 7; i <= argc; ++i) {
        if (i < argc && strcmp(argv[i], "next") != 0) {
            parse(argv[i]);
            continue;
        }
        // One blur call of the compositor: a group drawn over what is there.
        if (S.lensScale < 0) S.lensScale = S.scale;
        if (outPx) {
            glBindTexture(GL_TEXTURE_2D, scene.tex);
            glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, outPx);
            free(outPx);
        }
        outPx = runPass();
        if (S.timeRuns > 0) timePass();
        S.timeRuns = 0;
        S.count = 0;
    }
    writePPM(argv[6], outPx);

    return 0;
}
