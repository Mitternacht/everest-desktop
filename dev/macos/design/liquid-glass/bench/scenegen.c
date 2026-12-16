// scenegen: a photo-like test backdrop for finishbench, drawn procedurally.
//
//   scenegen spheres WIDTH HEIGHT SCALE OUT.rgba
//
// A 1280x800 logical picture at the given output scale: felt-textured spheres
// under a soft top light, blue ones around a pink one, in front of a plain sky.
// Strong round shapes, saturated colour, fine grain and smooth gradients, so a
// lens over it shows its bend, magnification, dispersion and gathered colour.
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float x, y, r, red, green, blue; } Sphere;

// Back to front. Colours are linear-light albedo.
static const Sphere SPHERES[] = {
    {170, 250, 150, 0.150, 0.270, 0.640},  {1010, 215, 140, 0.160, 0.300, 0.680}, {1225, 330, 150, 0.130, 0.250, 0.620},
    {405, 300, 135, 0.170, 0.300, 0.660},  {835, 290, 125, 0.140, 0.260, 0.630},  {620, 385, 185, 0.800, 0.330, 0.520},
    {60, 470, 170, 0.130, 0.240, 0.600},   {300, 500, 180, 0.150, 0.280, 0.660},  {960, 470, 190, 0.150, 0.270, 0.640},
    {1250, 600, 190, 0.160, 0.290, 0.670}, {640, 700, 215, 0.140, 0.260, 0.640},  {150, 760, 200, 0.160, 0.290, 0.680},
    {1010, 800, 220, 0.130, 0.250, 0.610}, {400, 880, 180, 0.150, 0.270, 0.650},
};

static float clampf(float v, float lo, float hi) { return v < lo ? lo : v > hi ? hi : v; }
static float mixf(float a, float b, float t) { return a + (b - a) * t; }
static float smooth(float e0, float e1, float v) {
    float t = clampf((v - e0) / (e1 - e0), 0, 1);
    return t * t * (3 - 2 * t);
}

static float hash(int x, int y, int seed) {
    unsigned h = (unsigned)x * 374761393u + (unsigned)y * 668265263u + (unsigned)seed * 2246822519u;
    h = (h ^ (h >> 13)) * 1274126177u;
    return ((h ^ (h >> 16)) & 0xffffff) / 16777215.f;
}

// Value noise with smooth interpolation, period 1.
static float noise(float x, float y, int seed) {
    int   ix = (int)floorf(x), iy = (int)floorf(y);
    float fx = x - ix, fy = y - iy;
    fx = fx * fx * (3 - 2 * fx);
    fy = fy * fy * (3 - 2 * fy);
    return mixf(mixf(hash(ix, iy, seed), hash(ix + 1, iy, seed), fx), mixf(hash(ix, iy + 1, seed), hash(ix + 1, iy + 1, seed), fx), fy);
}

static unsigned char encode(float linear) {
    linear = clampf(linear, 0, 1);
    float v = linear <= 0.0031308f ? linear * 12.92f : 1.055f * powf(linear, 1 / 2.4f) - 0.055f;
    return (unsigned char)lrintf(v * 255);
}

int main(int argc, char** argv) {
    if (argc != 6 || strcmp(argv[1], "spheres") != 0) {
        fprintf(stderr, "usage: %s spheres WIDTH HEIGHT SCALE OUT.rgba\n", argv[0]);
        return 1;
    }
    int            w = atoi(argv[2]), h = atoi(argv[3]);
    float          scale = strtof(argv[4], NULL);
    unsigned char* px = malloc((size_t)w * h * 4);
    const float    light[3] = {-0.22f, -0.78f, 0.585f};
    const int      count = sizeof SPHERES / sizeof *SPHERES;

    for (int py = 0; py < h; ++py) {
        for (int ix = 0; ix < w; ++ix) {
            float x = (ix + 0.5f) / scale, y = (py + 0.5f) / scale;
            // The sky: a flat blue that lightens a little toward the horizon.
            float t = clampf(y / 520.f, 0, 1);
            float c[3] = {mixf(0.150f, 0.250f, t), mixf(0.270f, 0.400f, t), mixf(0.480f, 0.620f, t)};

            for (int i = 0; i < count; ++i) {
                Sphere s = SPHERES[i];
                float  dx = (x - s.x) / s.r, dy = (y - s.y) / s.r;
                float  rr = dx * dx + dy * dy;
                float  cover = clampf((1 - sqrtf(rr)) * s.r * scale + 0.5f, 0, 1);
                if (cover <= 0) {
                    // The contact shadow a sphere drops on what lies behind it.
                    float reach = sqrtf(rr);
                    float shade = 0.55f * (1 - smooth(1.0f, 1.30f, reach)) * smooth(-0.4f, 0.5f, dy);
                    for (int k = 0; k < 3; ++k)
                        c[k] *= 1 - shade;
                    continue;
                }
                float nz = sqrtf(fmaxf(1 - rr, 0));
                float lit = dx * light[0] + dy * light[1] + nz * light[2];
                float wrap = clampf((lit + 0.42f) / 1.42f, 0, 1);
                float fuzz = powf(1 - nz, 2.2f);
                // Felt: grain at two sizes, stretched a little around the sphere.
                float u = atan2f(dy, dx) * s.r * 0.55f, v = acosf(clampf(nz, 0, 1)) * s.r;
                float grain = 0.62f * noise(u * 0.9f + s.x, v * 0.9f + s.y, i) + 0.38f * noise(u * 0.27f + s.y, v * 0.27f + s.x, i + 31);
                float shadeLow = 1 - 0.68f * smooth(0.0f, 1.0f, dy);
                float body = (0.07f + 1.10f * wrap * wrap) * shadeLow * (0.74f + 0.52f * grain);
                float albedo[3] = {s.red, s.green, s.blue};
                for (int k = 0; k < 3; ++k) {
                    float sphere = albedo[k] * body + (0.10f + 0.55f * albedo[k]) * fuzz * (0.35f + 0.65f * wrap) * (0.6f + 0.8f * grain);
                    c[k] = mixf(c[k], sphere, cover);
                }
            }
            unsigned char* o = px + ((size_t)py * w + ix) * 4;
            o[0] = encode(c[0]);
            o[1] = encode(c[1]);
            o[2] = encode(c[2]);
            o[3] = 255;
        }
    }

    FILE* f = fopen(argv[5], "wb");
    if (!f) { perror(argv[5]); return 1; }
    fwrite(px, 4, (size_t)w * h, f);
    fclose(f);
    free(px);
    return 0;
}
