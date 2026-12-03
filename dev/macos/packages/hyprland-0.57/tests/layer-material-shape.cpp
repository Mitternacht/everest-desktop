#include "LayerMaterialShape.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
#include <limits>

using namespace Render::LayerMaterial;
static bool near(double a, double b) { return std::abs(a - b) < 0.00001; }

int main() {
    auto parsed = parse("omarchy-dock,DP-2,8.5,170,600,68,24,2");
    assert(parsed && parsed->monitor == "DP-2" && near(parsed->shape.x, 8.5));
    assert(!parsed->shape.clip); // Existing callers retain unrestricted blur.
    const auto bounded = parse("omarchy-dock,DP-2,8.5,170,600,68,24,2,1");
    assert(bounded && bounded->shape.clip);
    assert(!parse("dock,DP-2,1,2,3,4,1,2,true"));
    assert(!parse("dock,DP-2,1,2,3,4,1,2,1,extra"));
    // Older callers keep regular glass; a tenth field picks the glass type.
    assert(parsed->shape.glass == EGlass::REGULAR && bounded->shape.glass == EGlass::REGULAR);
    const auto clearCard = parse("omarchy-dock,DP-2,8.5,170,600,68,24,2,1,clear");
    assert(clearCard && clearCard->shape.clip && clearCard->shape.glass == EGlass::CLEAR);
    const auto regularCard = parse("omarchy-dock,DP-2,8.5,170,600,68,24,2,0,regular");
    assert(regularCard && !regularCard->shape.clip && regularCard->shape.glass == EGlass::REGULAR);
    assert(!parse("dock,DP-2,1,2,3,4,1,2,1,Clear") && !parse("dock,DP-2,1,2,3,4,1,2,1,clear,extra"));
    const auto clearTexture = toTexture(clearCard->shape, {0, 0, 1600, 1000}, 1280, 800);
    assert(clearTexture && clearTexture->glass == EGlass::CLEAR);
    for (const auto* invalid : {"", "dock,DP-2,1,2,3,4,5", "dock,DP-2,1,2,3,4,5,2,extra", "dock,DP-2,nan,2,3,4,5,2", "dock,DP-2,1,2,inf,4,5,2",
                                "dock,DP-2,1,2,-3,4,5,2", "dock,DP-2,1,2,0,4,5,2", "dock,DP-2,32769,2,3,4,5,2", "dock,DP-2,1,2,3,4,5,17",
                                "dock,DP-2,1,2,3px,4,5,2", "dock,DP-2, 1,2,3,4,5,2", "dock\"bad,DP-2,1,2,3,4,5,2"})
        assert(!parse(invalid));
    const auto clamped = parse("dock,DP-2,0,0,100,20,99,2");
    assert(clamped && clamped->shape.radius == 10);

    const SShape card{30, 20, 400, 80, 20, 2};
    const auto fractional = toTexture(card, {100, 200, 1200, 600}, 800, 400);
    assert(fractional && near(fractional->x, 145) && near(fractional->y, 230));
    assert(near(fractional->width, 600) && near(fractional->height, 120) && near(fractional->radius, 30));
    // A native layer animation changes the rendered box, not client geometry.
    const auto animated = toTexture(card, {-20, 10, 400, 200}, 800, 400);
    assert(animated && near(animated->x, -5) && near(animated->y, 20) && near(animated->width, 200) && near(animated->radius, 10));
    assert(!toTexture(card, {0, 0, 800, 400}, 0, 400));
    assert(!toTexture(card, {0, 0, 800, 400}, std::numeric_limits<double>::infinity(), 400));

    const SShape viewport{0, 0, 1920, 1080};
    const auto pixels = rasterBounds({100.4, 200.2, 400, 80}, viewport);
    assert(pixels && pixels->x == 98 && pixels->y == 198 && pixels->width == 405 && pixels->height == 85);
    const auto edge = rasterBounds({-10.5, -2.25, 50, 20}, viewport);
    assert(edge && edge->x == 0 && edge->y == 0 && edge->width == 42 && edge->height == 20);
    assert(!rasterBounds({2000, 0, 50, 20}, viewport));
    assert(!rasterBounds({0, 0, 0, 20}, viewport));
    assert(!rasterBounds({0, 0, std::numeric_limits<double>::infinity(), 20}, viewport));
    assert(!rasterBounds(card, viewport, std::numeric_limits<double>::quiet_NaN()));
    assert(!rasterBounds(card, viewport, -1));
    assert(!rasterBounds(card, {std::numeric_limits<double>::max(), 0, std::numeric_limits<double>::max(), 100}));
    const auto scaled = toTexture(bounded->shape, {0, 0, 1600, 1000}, 1280, 800);
    assert(scaled && scaled->clip);
    const auto scaledPixels = rasterBounds(*scaled, viewport);
    assert(scaledPixels && scaledPixels->x == 8 && scaledPixels->y == 210 && scaledPixels->width == 755 && scaledPixels->height == 90);
    // The same projection/bounds functions drive old+new IPC damage. Moving a
    // card must cover its previous pixels without damaging the entire output.
    auto moved = *scaled;
    moved.x += 50;
    const auto movedPixels = rasterBounds(moved, viewport);
    assert(movedPixels && movedPixels->x == scaledPixels->x + 50);
    assert(scaledPixels->width * scaledPixels->height < viewport.width * viewport.height / 20);
    const auto barPixels = rasterBounds({0, 0, 1920, 28}, viewport);
    assert(barPixels && barPixels->width == 1920 && barPixels->height == 30);
    // A full-screen layer scaled 50% about its center becomes this box. Its
    // off-center card follows that same projection, not its own center scale.
    const auto centered = toTexture({895, 31, 380, 579, 24, 2, true}, {320, 200, 640, 400}, 1280, 800);
    assert(centered && near(centered->x, 767.5) && near(centered->y, 215.5));
    assert(near(centered->width, 190) && near(centered->height, 289.5) && near(centered->radius, 12));
    assert(canClip(true, true, false, false));
    assert(!canClip(false, true, false, false));
    assert(!canClip(true, true, true, false));
    assert(!canClip(true, true, false, true));
    assert(canClip(true, false, true, true));
    // A 1280x800 output rotated 90 degrees has an 800x1280 transformed
    // viewport. At 1.25 scale its logical surface is 640x1024; retain the
    // fractional right/bottom edge while clipping the AA fringe to that view.
    const SShape portraitViewport{0, 0, 800, 1280};
    const auto portrait = toTexture({600.5, 990.25, 39.5, 33.75, 8, 2, true}, portraitViewport, 640, 1024);
    assert(portrait && near(portrait->x, 750.625) && near(portrait->y, 1237.8125));
    assert(near(portrait->x + portrait->width, 800) && near(portrait->y + portrait->height, 1280));
    const auto portraitPixels = rasterBounds(*portrait, portraitViewport);
    assert(portraitPixels && portraitPixels->x == 748 && portraitPixels->y == 1235);
    assert(portraitPixels->x + portraitPixels->width == 800 && portraitPixels->y + portraitPixels->height == 1280);

    assert(update(*parsed));
    assert(find("omarchy-dock", "DP-2") && !find("omarchy-dock", "DP-1"));
    auto other = *parsed;
    other.monitor = "DP-1";
    other.shape.x = 90;
    assert(update(other));
    assert(find("omarchy-dock", "DP-1")->x == 90 && find("omarchy-dock", "DP-2")->x == 8.5);
    const auto clear = parse("omarchy-dock,DP-2,0,0,0,0,0,2");
    assert(clear && update(*clear) && !find("omarchy-dock", "DP-2"));
    assert(find("omarchy-dock", "DP-1"));
    const auto json = list();
    assert(json.find("layer-local-logical") != std::string::npos && json.find("DP-1") != std::string::npos && json.find("DP-2") == std::string::npos);
    assert(json.find("\"glass\":\"regular\"") != std::string::npos);
    std::cout << json << '\n';
    shapes.clear();
    for (int i = 0; i < 128; ++i) {
        other.layerNamespace = "card" + std::to_string(i);
        assert(update(other));
    }
    other.layerNamespace = "overflow";
    assert(!update(other));
    other.layerNamespace = "card0";
    assert(update(other));
    other.shape.width = other.shape.height = 0;
    assert(update(other));
    other.layerNamespace = "overflow";
    other.shape.width = other.shape.height = 10;
    assert(update(other));
    std::cout << "PASS: finite parsing, limits, clip opt-in, glass type, fractional/animated projection, bounded raster output, old/new damage, output isolation, clear and diagnostics\n";
}
