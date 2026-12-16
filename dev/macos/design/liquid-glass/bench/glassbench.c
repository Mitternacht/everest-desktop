// glassbench: headless GLES 3 benchmark of Everest glass pipelines on one GPU.
//
// Runs Hyprland 0.57.2's current per-card acrylic pipeline (its own shaders,
// CM off) and the proposed liquid-glass pipeline at 2560x1440 on a DRM render
// node, timing each with GL_TIME_ELAPSED_EXT queries. Optionally writes the
// rendered frames as PPM for visual comparison.
//
//   glassbench /dev/dri/renderD129 bg.rgba out-prefix [frames]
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

#define W 2560
#define H 1440
#define SH "shaders/"

typedef struct { GLuint fbo, tex; int w, h; } FB;
typedef struct { float x, y, w, h; } Rect;
typedef struct {
    Rect  box;
    float radius;
    int   clear;       // current: clear acrylic settings; new: clear-ish frost
    float bezel, refraction, frost;
} Card;

static GLuint vao;

static FB fbMake(int w, int h) {
    FB f = {0, 0, w, h};
    glGenTextures(1, &f.tex);
    glBindTexture(GL_TEXTURE_2D, f.tex);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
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
    return f;
}

static char* readFile(const char* path) {
    FILE* f = fopen(path, "rb");
    if (!f) { perror(path); exit(1); }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char* s = malloc(n + 1);
    if (fread(s, 1, n, f) != (size_t)n) { perror(path); exit(1); }
    s[n] = 0;
    fclose(f);
    return s;
}

static GLuint compile(GLenum type, const char* src, const char* name) {
    GLuint s = glCreateShader(type);
    glShaderSource(s, 1, &src, NULL);
    glCompileShader(s);
    GLint ok;
    glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        char log[8192];
        glGetShaderInfoLog(s, sizeof log, NULL, log);
        fprintf(stderr, "%s: %s\n", name, log);
        exit(1);
    }
    return s;
}

static GLuint program(const char* frag) {
    static char* vs = NULL;
    if (!vs) vs = readFile(SH "quad.vert");
    char path[256];
    snprintf(path, sizeof path, SH "%s", frag);
    char*  fs = readFile(path);
    GLuint p  = glCreateProgram();
    glAttachShader(p, compile(GL_VERTEX_SHADER, vs, "quad.vert"));
    glAttachShader(p, compile(GL_FRAGMENT_SHADER, fs, frag));
    glBindAttribLocation(p, 0, "pos");
    glLinkProgram(p);
    GLint ok;
    glGetProgramiv(p, GL_LINK_STATUS, &ok);
    if (!ok) {
        char log[8192];
        glGetProgramInfoLog(p, sizeof log, NULL, log);
        fprintf(stderr, "link %s: %s\n", frag, log);
        exit(1);
    }
    free(fs);
    return p;
}

#define U(p, n) glGetUniformLocation(p, n)

static void drawRect(GLuint p, Rect r, int tw, int th) {
    glUniform4f(U(p, "rect"), r.x, r.y, r.w, r.h);
    glUniform2f(U(p, "target"), tw, th);
    glBindVertexArray(vao);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
}

static Rect expandClip(Rect r, float by) {
    float x0 = fmaxf(r.x - by, 0), y0 = fmaxf(r.y - by, 0);
    float x1 = fminf(r.x + r.w + by, W), y1 = fminf(r.y + r.h + by, H);
    return (Rect){x0, y0, x1 - x0, y1 - y0};
}

static void scissorScaled(Rect r, float s) {
    int x0 = (int)floorf(r.x * s), y0 = (int)floorf(r.y * s);
    int x1 = (int)ceilf((r.x + r.w) * s), y1 = (int)ceilf((r.y + r.h) * s);
    glScissor(x0, y0, x1 - x0, y1 - y0);
}

static void bindTex(int unit, GLuint tex) {
    glActiveTexture(GL_TEXTURE0 + unit);
    glBindTexture(GL_TEXTURE_2D, tex);
}

// ---------------------------------------------------------------- current
static GLuint pPrepare, pBlur1, pBlur2, pFinish, pComposite;
static FB     scene, bg, mirror, swapFB, prepared;

// Everest's macos-materials.lua, dark clear appearance.
static const float BLUR_SIZE = 9, CONTRAST = 0.95f, BRIGHTNESS = 1.08f, NOISE = 0.01f;
static const int   PASSES = 3;
static const float VIBRANCY = 0.7f, VIBRANCY_DARKNESS = 0.3f;

static float srgbToLinear(float v) { return v <= 0.04045f ? v / 12.92f : powf((v + 0.055f) / 1.055f, 2.4f); }

static float lensPeak(float ior) {
    float peak = 0;
    for (int i = 0; i <= 512; ++i) {
        float inner = 1.f - i / 512.f;
        float q = fmaxf(1.f - powf(inner, 4.f), 0.00001f);
        float height = powf(q, 0.25f);
        float theta = atanf(powf(inner, 3.f) * powf(q, -0.75f));
        float thetaT = asinf(fminf(fmaxf(sinf(theta) / ior, -1.f), 1.f));
        peak = fmaxf(peak, height * tanf(theta - thetaT));
    }
    return fmaxf(peak, 0.0001f);
}

static void currentCard(Card c) {
    Rect  out = c.box;
    float reach = 2.f * BLUR_SIZE * ((1 << PASSES) - 1) + ceilf((c.clear ? 36.f : 24.f) + 1.f);
    reach = 2.f * BLUR_SIZE * ((1 << PASSES) - 1) + ceilf(36.f + 1.f); // samples as far as the stronger lens
    Rect working = expandClip(out, reach);
    Rect full = {0, 0, W, H};

    glDisable(GL_BLEND);
    glEnable(GL_SCISSOR_TEST);
    glViewport(0, 0, W, H);

    // prepare
    glBindFramebuffer(GL_FRAMEBUFFER, prepared.fbo);
    glUseProgram(pPrepare);
    bindTex(0, scene.tex);
    glUniform1i(U(pPrepare, "tex"), 0);
    glUniform1f(U(pPrepare, "contrast"), CONTRAST);
    glUniform1f(U(pPrepare, "brightness"), BRIGHTNESS);
    scissorScaled(working, 1);
    drawRect(pPrepare, full, W, H);

    FB* cur = &prepared;
    FB* dst;
    glUseProgram(pBlur1);
    glUniform1i(U(pBlur1, "tex"), 0);
    glUniform1f(U(pBlur1, "radius"), BLUR_SIZE);
    glUniform2f(U(pBlur1, "halfpixel"), 0.5f / (W / 2.f), 0.5f / (H / 2.f));
    glUniform1i(U(pBlur1, "passes"), PASSES);
    glUniform1f(U(pBlur1, "vibrancy"), VIBRANCY);
    glUniform1f(U(pBlur1, "vibrancy_darkness"), VIBRANCY_DARKNESS);
    for (int i = 1; i <= PASSES; ++i) {
        dst = cur == &mirror ? &swapFB : &mirror;
        glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
        bindTex(0, cur->tex);
        scissorScaled(working, 1.f / (1 << i));
        drawRect(pBlur1, full, W, H);
        cur = dst;
    }
    glUseProgram(pBlur2);
    glUniform1i(U(pBlur2, "tex"), 0);
    glUniform1f(U(pBlur2, "radius"), BLUR_SIZE);
    glUniform2f(U(pBlur2, "halfpixel"), 0.5f / (W * 2.f), 0.5f / (H * 2.f));
    for (int i = PASSES - 1; i >= 0; --i) {
        dst = cur == &mirror ? &swapFB : &mirror;
        glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
        bindTex(0, cur->tex);
        scissorScaled(working, 1.f / (1 << i));
        drawRect(pBlur2, full, W, H);
        cur = dst;
    }

    // finish (acrylic)
    dst = cur == &mirror ? &swapFB : &mirror;
    glBindFramebuffer(GL_FRAMEBUFFER, dst->fbo);
    glUseProgram(pFinish);
    bindTex(0, cur->tex);
    bindTex(1, prepared.tex);
    glUniform1i(U(pFinish, "tex"), 0);
    glUniform1i(U(pFinish, "sharpTex"), 1);
    glUniform1f(U(pFinish, "noise"), NOISE);
    glUniform1f(U(pFinish, "brightness"), BRIGHTNESS);
    glUniform1i(U(pFinish, "acrylicEnabled"), 1);
    glUniform4f(U(pFinish, "acrylicExtent"), c.box.x, c.box.y, c.box.w, c.box.h);
    glUniform1f(U(pFinish, "acrylicRadius"), c.radius);
    glUniform1f(U(pFinish, "acrylicRoundingPower"), 2.f);
    glUniform1f(U(pFinish, "acrylicRefraction"), c.clear ? 36.f : 24.f);
    glUniform1f(U(pFinish, "acrylicBulb"), c.clear ? 24.f : 20.f);
    glUniform1f(U(pFinish, "acrylicClarity"), c.clear ? 0.45f : 0.f);
    glUniform1f(U(pFinish, "acrylicAberration"), c.clear ? 0.02f : 0.03f);
    glUniform1f(U(pFinish, "acrylicDim"), c.clear ? 0.4f : 0.9f);
    glUniform1f(U(pFinish, "acrylicIor"), 1.5f);
    glUniform1f(U(pFinish, "acrylicLensNorm"), lensPeak(1.5f));
    // tint rgba(0c0d1226) / rgba(0c0d1214)
    float ta = (c.clear ? 0x14 : 0x26) / 255.f;
    glUniform4f(U(pFinish, "acrylicTint"), srgbToLinear(0x0c / 255.f), srgbToLinear(0x0d / 255.f), srgbToLinear(0x12 / 255.f), -logf(fmaxf(1.f - ta, 0.0001f)));
    glUniform1f(U(pFinish, "acrylicStrength"), 1.f);
    glUniform1i(U(pFinish, "acrylicTransferFunction"), 9);
    glUniform1f(U(pFinish, "acrylicLuminanceScale"), 1.f);
    scissorScaled(out, 1);
    drawRect(pFinish, full, W, H);
    cur = dst;

    // composite into the scene with rounding
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(pComposite);
    bindTex(0, cur->tex);
    glUniform1i(U(pComposite, "tex"), 0);
    glUniform4f(U(pComposite, "box"), c.box.x, c.box.y, c.box.w, c.box.h);
    glUniform1f(U(pComposite, "radius"), c.radius);
    glUniform1f(U(pComposite, "power"), 2.f);
    scissorScaled(out, 1);
    drawRect(pComposite, out, W, H);
    glDisable(GL_BLEND);
    glDisable(GL_SCISSOR_TEST);
}

// ---------------------------------------------------------------- liquid glass
static GLuint pDown, pUp, pLens;
static FB     l1, l2, l3, l4, b2, b3;
static int    levels = 3;          // 3: frost at 1/4 from 1/8; 4: from 1/16
static const float PYRAMID_REACH = 96.f;

static void downPass(FB* dstFB, FB* src, Rect* rects, int n, int prepare) {
    glBindFramebuffer(GL_FRAMEBUFFER, dstFB->fbo);
    glViewport(0, 0, dstFB->w, dstFB->h);
    glUseProgram(pDown);
    bindTex(0, src->tex);
    glUniform1i(U(pDown, "tex"), 0);
    glUniform2f(U(pDown, "texel"), 1.f / src->w, 1.f / src->h);
    glUniform1f(U(pDown, "offset"), 1.f);
    glUniform1i(U(pDown, "prepare"), prepare);
    glUniform1f(U(pDown, "saturation"), 1.5f);
    glUniform1f(U(pDown, "contrast"), 0.95f);
    glUniform1f(U(pDown, "brightness"), 1.04f);
    float s = (float)dstFB->w / W;
    for (int i = 0; i < n; ++i) {
        scissorScaled(rects[i], s);
        drawRect(pDown, (Rect){0, 0, dstFB->w, dstFB->h}, dstFB->w, dstFB->h);
    }
}

static void upPass(FB* dstFB, FB* src, Rect* rects, int n) {
    glBindFramebuffer(GL_FRAMEBUFFER, dstFB->fbo);
    glViewport(0, 0, dstFB->w, dstFB->h);
    glUseProgram(pUp);
    bindTex(0, src->tex);
    glUniform1i(U(pUp, "tex"), 0);
    glUniform2f(U(pUp, "texel"), 1.f / src->w, 1.f / src->h);
    glUniform1f(U(pUp, "offset"), 1.f);
    float s = (float)dstFB->w / W;
    for (int i = 0; i < n; ++i) {
        scissorScaled(rects[i], s);
        drawRect(pUp, (Rect){0, 0, dstFB->w, dstFB->h}, dstFB->w, dstFB->h);
    }
}

// Builds the shared backdrop pyramid over the given regions of the scene.
static FB* pyramid(Rect* rects, int n) {
    glDisable(GL_BLEND);
    glEnable(GL_SCISSOR_TEST);
    downPass(&l1, &scene, rects, n, 1);
    downPass(&l2, &l1, rects, n, 0);
    downPass(&l3, &l2, rects, n, 0);
    if (levels >= 4) {
        downPass(&l4, &l3, rects, n, 0);
        upPass(&b3, &l4, rects, n);
        upPass(&b2, &b3, rects, n);
    } else
        upPass(&b2, &l3, rects, n);
    glDisable(GL_SCISSOR_TEST);
    return &b2;
}

static float shadowOn = 1.f;

static void lens(Card c, FB* blurred) {
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
    glViewport(0, 0, W, H);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glUseProgram(pLens);
    bindTex(0, l1.tex);
    bindTex(1, blurred->tex);
    glUniform1i(U(pLens, "clearTex"), 0);
    glUniform1i(U(pLens, "blurTex"), 1);
    glUniform2f(U(pLens, "screenSize"), W, H);
    glUniform4f(U(pLens, "box"), c.box.x, c.box.y, c.box.w, c.box.h);
    glUniform1f(U(pLens, "radius"), c.radius);
    glUniform1f(U(pLens, "power"), 2.f);
    glUniform1f(U(pLens, "bezel"), c.bezel);
    glUniform1f(U(pLens, "refraction"), c.refraction);
    glUniform1f(U(pLens, "frost"), c.frost);
    // dark appearance: a faint dark veil, more over bright backdrops
    glUniform4f(U(pLens, "tint"), 0.010f, 0.011f, 0.016f, c.clear ? 0.10f : 0.22f);
    glUniform1f(U(pLens, "dimAmount"), c.clear ? 0.30f : 0.55f);
    // light from the top left; the bench's y runs down the screen
    glUniform2f(U(pLens, "lightDir"), -0.6f, -0.8f);
    glUniform1f(U(pLens, "rim"), 0.55f);
    glUniform1f(U(pLens, "glow"), 0.10f);
    glUniform1f(U(pLens, "dispersion"), 0.12f);
    glUniform1f(U(pLens, "pixel"), 1.6f);
    glUniform4f(U(pLens, "shadow"), 0.28f * shadowOn, 28.f, -6.f, 0.f);
    float margin = shadowOn > 0 ? 32.f : 0.f;
    Rect r = expandClip(c.box, margin);
    drawRect(pLens, r, W, H);
    glDisable(GL_BLEND);
}

// per = 1: a pyramid per card (stacked glass sees glass below); 0: one shared
// pyramid for all cards (Apple: glass cannot sample glass); cached: lens only.
static void liquid(Card* cards, int n, int per, int cached) {
    Rect regions[16];
    for (int i = 0; i < n; ++i)
        regions[i] = expandClip(cards[i].box, PYRAMID_REACH);
    if (cached) {
        for (int i = 0; i < n; ++i)
            lens(cards[i], &b2);
        return;
    }
    if (per) {
        for (int i = 0; i < n; ++i) {
            FB* b = pyramid(&regions[i], 1);
            lens(cards[i], b);
        }
    } else {
        FB* b = pyramid(regions, n);
        for (int i = 0; i < n; ++i)
            lens(cards[i], b);
    }
}


static void restoreScene(void);
static void writePPM(const char* path);
static int cmpf(const void* a, const void* b);
// ---------------------------------------------------------------- move and morph
static GLuint pLensMulti;
typedef struct { Rect b[4]; float r[4]; int n; } Group;

static Rect groupBounds(Group g, float by) {
    float x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9;
    for (int i = 0; i < g.n; ++i) {
        x0 = fminf(x0, g.b[i].x); y0 = fminf(y0, g.b[i].y);
        x1 = fmaxf(x1, g.b[i].x + g.b[i].w); y1 = fmaxf(y1, g.b[i].y + g.b[i].h);
    }
    return expandClip((Rect){x0, y0, x1 - x0, y1 - y0}, by);
}

static void lensGroup(Group g, float merge) {
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
    glViewport(0, 0, W, H);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    GLuint p = pLensMulti;
    glUseProgram(p);
    bindTex(0, l1.tex);
    bindTex(1, b2.tex);
    glUniform1i(U(p, "clearTex"), 0);
    glUniform1i(U(p, "blurTex"), 1);
    glUniform2f(U(p, "screenSize"), W, H);
    float boxes[16], radii[4];
    for (int i = 0; i < 4; ++i) {
        Rect b = g.b[i < g.n ? i : 0];
        boxes[i * 4 + 0] = b.x; boxes[i * 4 + 1] = b.y; boxes[i * 4 + 2] = b.w; boxes[i * 4 + 3] = b.h;
        radii[i] = g.r[i < g.n ? i : 0];
    }
    glUniform1i(U(p, "count"), g.n);
    glUniform4fv(U(p, "boxes"), 4, boxes);
    glUniform1fv(U(p, "radii"), 4, radii);
    glUniform1f(U(p, "merge"), merge);
    glUniform1f(U(p, "power"), 2.f);
    glUniform1f(U(p, "bezel"), 26.f);
    glUniform1f(U(p, "refraction"), 22.f);
    glUniform1f(U(p, "frost"), 0.3f);
    glUniform4f(U(p, "tint"), 0.010f, 0.011f, 0.016f, 0.08f);
    glUniform1f(U(p, "dimAmount"), 0.25f);
    glUniform2f(U(p, "lightDir"), -0.6f, -0.8f);
    glUniform1f(U(p, "rim"), 0.55f);
    glUniform1f(U(p, "glow"), 0.10f);
    glUniform1f(U(p, "dispersion"), 0.12f);
    glUniform1f(U(p, "pixel"), 1.6f);
    glUniform4f(U(p, "shadow"), 0.25f, 28.f, -6.f, 0.f);
    drawRect(p, groupBounds(g, 32.f + merge), W, H);
    glDisable(GL_BLEND);
}

// A pill with a round button that slides into it, merges and pulls away again.
static Group morphFrame(int f, int frames) {
    float t = (float)f / (frames - 1);
    float travel = sinf((float)M_PI * t);
    Group g = {.n = 2};
    g.b[0] = (Rect){880, 620, 600, 136}; g.r[0] = 68;
    g.b[1] = (Rect){1640 - 300 * travel, 624 + 60 * travel * (1 - travel), 128, 128}; g.r[1] = 64;
    return g;
}

static void morphMode(const char* prefix) {
    const int frames = 24;
    const float merge = 44.f;
    Group whole = morphFrame(0, frames);
    for (int f = 0; f < frames; ++f) {
        Group g = morphFrame(f, frames);
        for (int i = 0; i < g.n; ++i) whole.b[i] = g.b[i];
        whole.n = 2;
        Rect region = groupBounds(g, PYRAMID_REACH + merge);
        restoreScene();
        pyramid(&region, 1);
        lensGroup(g, merge);
        char path[512];
        snprintf(path, sizeof path, "%s-morph-%02d.ppm", prefix, f);
        writePPM(path);
    }
    // timing: every frame of the animation, with the backdrop cached (shapes
    // move over a still backdrop) and with the pyramid rebuilt (it moves too)
    GLuint q[2];
    glGenQueries(2, q);
    int runs = 40;
    float* cached = calloc(runs * frames, sizeof(float));
    float* rebuilt = calloc(runs * frames, sizeof(float));
    int m = 0;
    for (int r = -5; r < runs; ++r) {
        for (int f = 0; f < frames; ++f) {
            Group g = morphFrame(f, frames);
            Rect region = groupBounds(g, PYRAMID_REACH + merge);
            restoreScene();
            glBeginQuery(GL_TIME_ELAPSED_EXT, q[0]);
            lensGroup(g, merge);
            glEndQuery(GL_TIME_ELAPSED_EXT);
            restoreScene();
            glBeginQuery(GL_TIME_ELAPSED_EXT, q[1]);
            pyramid(&region, 1);
            lensGroup(g, merge);
            glEndQuery(GL_TIME_ELAPSED_EXT);
            glFinish();
            GLuint a = 0, b = 0;
            glGetQueryObjectuiv(q[0], GL_QUERY_RESULT, &a);
            glGetQueryObjectuiv(q[1], GL_QUERY_RESULT, &b);
            if (r >= 0) { cached[m] = a / 1e6f; rebuilt[m] = b / 1e6f; ++m; }
        }
    }
    qsort(cached, m, sizeof(float), cmpf);
    qsort(rebuilt, m, sizeof(float), cmpf);
    printf("morph frame, lens only (backdrop cached)   median %.3f p90 %.3f ms\n", cached[m / 2], cached[m * 9 / 10]);
    printf("morph frame, pyramid + lens (backdrop live) median %.3f p90 %.3f ms\n", rebuilt[m / 2], rebuilt[m * 9 / 10]);
}

// ---------------------------------------------------------------- harness
static void restoreScene(void) {
    glBindFramebuffer(GL_READ_FRAMEBUFFER, bg.fbo);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, scene.fbo);
    glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST);
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
}

static GLuint pCopy;
static void refPass(void) {
    // one full-screen textured pass, the unit cost of a 2560x1440 draw
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
    glViewport(0, 0, W, H);
    glUseProgram(pCopy);
    bindTex(0, bg.tex);
    glUniform1i(U(pCopy, "tex"), 0);
    glUniform4f(U(pCopy, "box"), 0, 0, W, H);
    glUniform1f(U(pCopy, "radius"), 0.f);
    glUniform1f(U(pCopy, "power"), 2.f);
    drawRect(pCopy, (Rect){0, 0, W, H}, W, H);
}

static void writePPM(const char* path) {
    unsigned char* px = malloc(W * H * 4);
    glBindFramebuffer(GL_FRAMEBUFFER, scene.fbo);
    glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, px);
    FILE* f = fopen(path, "wb");
    fprintf(f, "P6\n%d %d\n255\n", W, H);
    for (int i = 0; i < W * H; ++i)
        fwrite(px + i * 4, 1, 3, f);
    fclose(f);
    free(px);
}

static int cmpf(const void* a, const void* b) {
    float x = *(const float*)a, y = *(const float*)b;
    return (x > y) - (x < y);
}

// Card sets in screen pixels (y down) for a 2560x1440 panel at scale 1.6.
static Card dock  = {{848, 1292, 866, 122}, 40, 1, 24, 22, 0.35f};
static Card cc    = {{1984, 58, 544, 880}, 52, 0, 22, 18, 0.9f};
static Card menu  = {{40, 56, 416, 512}, 20, 0, 16, 14, 0.9f};
static Card notif = {{1952, 960, 576, 128}, 36, 0, 20, 16, 0.85f};
static Card bar   = {{0, 0, 2560, 52}, 0, 0, 12, 8, 0.9f};

typedef struct { const char* name; int kind; Card set[8]; int n; } Config;

static void runConfig(Config* c) {
    switch (c->kind) {
        case 0: refPass(); break;
        case 1: for (int i = 0; i < c->n; ++i) currentCard(c->set[i]); break;
        case 2: liquid(c->set, c->n, 1, 0); break;
        case 3: liquid(c->set, c->n, 0, 0); break;
        case 4: liquid(c->set, c->n, 0, 1); break;
    }
}

int main(int argc, char** argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s RENDER_NODE BG.rgba OUT_PREFIX [frames] [levels]\n", argv[0]);
        return 1;
    }
    int frames = argc > 4 ? atoi(argv[4]) : 300;
    if (argc > 5) levels = atoi(argv[5]);

    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror(argv[1]); return 1; }
    struct gbm_device* gbm = gbm_create_device(fd);
    PFNEGLGETPLATFORMDISPLAYEXTPROC getPlatformDisplay = (void*)eglGetProcAddress("eglGetPlatformDisplayEXT");
    EGLDisplay dpy = getPlatformDisplay(EGL_PLATFORM_GBM_KHR, gbm, NULL);
    eglInitialize(dpy, NULL, NULL);
    eglBindAPI(EGL_OPENGL_ES_API);
    EGLint ctxAttr[] = {EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE};
    EGLContext ctx = eglCreateContext(dpy, EGL_NO_CONFIG_KHR, EGL_NO_CONTEXT, ctxAttr);
    if (ctx == EGL_NO_CONTEXT || !eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, ctx)) {
        fprintf(stderr, "EGL context failed\n");
        return 1;
    }
    printf("renderer: %s\n", glGetString(GL_RENDERER));
    if (!strstr((const char*)glGetString(GL_EXTENSIONS), "GL_EXT_disjoint_timer_query")) {
        fprintf(stderr, "no GL_EXT_disjoint_timer_query\n");
        return 1;
    }

    float quad[] = {0, 0, 1, 0, 0, 1, 1, 1};
    GLuint vbo;
    glGenVertexArrays(1, &vao);
    glBindVertexArray(vao);
    glGenBuffers(1, &vbo);
    glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER, sizeof quad, quad, GL_STATIC_DRAW);
    glEnableVertexAttribArray(0);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, 0);

    pPrepare   = program("cur_prepare.frag");
    pBlur1     = program("cur_blur1.frag");
    pBlur2     = program("cur_blur2.frag");
    pFinish    = program("cur_finish.frag");
    pComposite = program("composite.frag");
    pCopy      = pComposite;
    pDown      = program("lg_down.frag");
    pUp        = program("lg_up.frag");
    pLens      = program("lg_lens.frag");
    pLensMulti = program("lg_lens_multi.frag");

    scene = fbMake(W, H);
    bg = fbMake(W, H);
    mirror = fbMake(W, H);
    swapFB = fbMake(W, H);
    prepared = fbMake(W, H);
    l1 = fbMake(W / 2, H / 2);
    l2 = fbMake(W / 4, H / 4);
    l3 = fbMake(W / 8, H / 8);
    l4 = fbMake(W / 16, H / 16);
    b3 = fbMake(W / 8, H / 8);
    b2 = fbMake(W / 4, H / 4);

    char* pixels = readFile(argv[2]);
    glBindTexture(GL_TEXTURE_2D, bg.tex);
    glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    free(pixels);

    if (argc > 6 && strcmp(argv[6], "morph") == 0) {
        morphMode(argv[3]);
        return 0;
    }

    Config configs[] = {
        {"ref: one full-screen pass", 0, {}, 0},
        {"current  dock", 1, {dock}, 1},
        {"liquid   dock (own pyramid)", 2, {dock}, 1},
        {"liquid   dock (backdrop cached)", 4, {dock}, 1},
        {"current  dock+cc+menu+banner", 1, {dock, cc, menu, notif}, 4},
        {"liquid   dock+cc+menu+banner, pyramid each", 2, {dock, cc, menu, notif}, 4},
        {"liquid   dock+cc+menu+banner, shared pyramid", 3, {dock, cc, menu, notif}, 4},
        {"liquid   dock+cc+menu+banner, backdrop cached", 4, {dock, cc, menu, notif}, 4},
        {"current  bar strip", 1, {bar}, 1},
        {"liquid   bar strip (own pyramid)", 2, {bar}, 1},
    };
    int nc = sizeof configs / sizeof *configs;

    // images first (also warms up shaders)
    for (int i = 1; i < nc; ++i) {
        restoreScene();
        if (configs[i].kind == 4) { // cached needs a pyramid from a previous frame
            Rect regions[8];
            for (int k = 0; k < configs[i].n; ++k) regions[k] = expandClip(configs[i].set[k].box, PYRAMID_REACH);
            pyramid(regions, configs[i].n);
        }
        runConfig(&configs[i]);
        char path[512];
        snprintf(path, sizeof path, "%s-%02d.ppm", argv[3], i);
        writePPM(path);
    }

    GLuint* queries = calloc(nc, sizeof(GLuint));
    glGenQueries(nc, queries);
    float* times = calloc((size_t)nc * frames, sizeof(float));
    for (int f = -30; f < frames; ++f) {
        for (int i = 0; i < nc; ++i) {
            restoreScene();
            glBeginQuery(GL_TIME_ELAPSED_EXT, queries[i]);
            runConfig(&configs[i]);
            glEndQuery(GL_TIME_ELAPSED_EXT);
        }
        glFinish();
        GLint disjoint = 0;
        glGetIntegerv(GL_GPU_DISJOINT_EXT, &disjoint);
        for (int i = 0; i < nc; ++i) {
            GLuint ns = 0;
            glGetQueryObjectuiv(queries[i], GL_QUERY_RESULT, &ns);
            if (f >= 0) times[(size_t)i * frames + f] = disjoint ? NAN : ns / 1e6f;
        }
    }
    printf("%-50s %8s %8s %8s\n", "pipeline (2560x1440)", "median", "p10", "p90");
    for (int i = 0; i < nc; ++i) {
        float* t = times + (size_t)i * frames;
        int    m = 0;
        for (int k = 0; k < frames; ++k) if (!isnan(t[k])) t[m++] = t[k];
        qsort(t, m, sizeof(float), cmpf);
        printf("%-50s %8.3f %8.3f %8.3f ms\n", configs[i].name, t[m / 2], t[m / 10], t[m * 9 / 10]);
    }
    return 0;
}
