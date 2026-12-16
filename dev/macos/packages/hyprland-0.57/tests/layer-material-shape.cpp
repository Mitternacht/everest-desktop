#include "LayerMaterialShape.hpp"
#include <cassert>
#include <cmath>
#include <iostream>
#include <limits>
#include <string>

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
    // The single-shape verb stores a group of one with default group scalars.
    const auto* single = find("omarchy-dock", "DP-1");
    assert(single->count == 1 && single->shapes[0].x == 90 && find("omarchy-dock", "DP-2")->shapes[0].x == 8.5);
    assert(single->merge == 0 && single->strength == 1 && single->thickness == 1 && single->shadow && single->pointer == 0 && !single->clip);
    const auto clear = parse("omarchy-dock,DP-2,0,0,0,0,0,2");
    assert(clear && update(*clear) && !find("omarchy-dock", "DP-2"));
    assert(find("omarchy-dock", "DP-1"));
    const auto json = list();
    assert(json.find("layer-local-logical") != std::string::npos && json.find("DP-1") != std::string::npos && json.find("DP-2") == std::string::npos);
    assert(json.find("\"glass\":\"regular\"") != std::string::npos);
    std::cout << json << '\n';
    Render::LayerMaterial::clear();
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

    // Groups: one header, then up to 16 shapes, each behind a '|'.
    Render::LayerMaterial::clear();
    const auto group = parseGroup("omarchy-dock,DP-2,1,clear,24,0.5,1.5,1,0.25|10,20,300,60,30,2,1|320,20.5,60,60,99,4,0.5");
    assert(group && group->layerNamespace == "omarchy-dock" && group->monitor == "DP-2" && group->group.count == 2);
    assert(group->group.clip && group->group.glass == EGlass::CLEAR && group->group.shadow);
    assert(near(group->group.merge, 24) && near(group->group.strength, 0.5) && near(group->group.thickness, 1.5) && near(group->group.pointer, 0.25));
    const auto& second = group->group.shapes[1];
    assert(near(second.x, 320) && near(second.y, 20.5) && second.radius == 30 && second.power == 4 && near(second.strength, 0.5));
    // Zero shapes is valid: the layer is registered and has no glass right now.
    const auto empty = parseGroup("omarchy-dock,DP-2,1,regular,0,1,1,0,0");
    assert(empty && empty->group.count == 0 && !empty->group.shadow && empty->group.glass == EGlass::REGULAR);
    for (const auto* invalid : {"",
                                "dock,DP-2,1,regular,0,1,1,1",
                                "dock,DP-2,1,regular,0,1,1,1,0,0",
                                "dock,DP-2,2,regular,0,1,1,1,0",
                                "dock,DP-2,1,frosted,0,1,1,1,0",
                                "dock,DP-2,1,regular,-1,1,1,1,0",
                                "dock,DP-2,1,regular,257,1,1,1,0",
                                "dock,DP-2,1,regular,0,1.1,1,1,0",
                                "dock,DP-2,1,regular,0,1,0.2,1,0",
                                "dock,DP-2,1,regular,0,1,2.1,1,0",
                                "dock,DP-2,1,regular,0,1,1,true,0",
                                "dock,DP-2,1,regular,0,1,1,1,1.5",
                                "dock,DP-2,1,regular,nan,1,1,1,0",
                                "dock,DP-2,1,regular,0,1,1,1, 0",
                                "dock\"bad,DP-2,1,regular,0,1,1,1,0",
                                "dock,DP-2,1,regular,0,1,1,1,0|",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,5,2",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,5,2,1,0",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,0,4,5,2,1",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,-4,5,2,1",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,5,17,1",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,5,2,1.5",
                                "dock,DP-2,1,regular,0,1,1,1,0|32769,2,3,4,5,2,1",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,inf,2,1",
                                "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,5,2,1|1,2,3,4,5,2",
                                "dock,DP-2,1,regular,0,1,1,1,0;1,2,3,4,5,2,1"})
        assert(!parseGroup(invalid));
    std::string many = "dock,DP-2,1,regular,0,1,1,1,0";
    for (int i = 0; i < 16; ++i)
        many += "|1,2,3,4,1,2,1";
    const auto sixteen = parseGroup(many);
    assert(sixteen && sixteen->group.count == 16 && !parseGroup(many + "|1,2,3,4,1,2,1"));
    const std::string longest = "dock,DP-2,1,regular,0,1,1,1,0|1,2,3,4,1,2,1.";
    assert(parseGroup(longest + std::string(2048 - longest.size(), '0')) && !parseGroup(longest + std::string(2049 - longest.size(), '0')));

    // Every shape takes the layer's projection; merge scales with it, the
    // unitless scalars do not.
    const auto liquid = projectGroup(group->group, {0, 0, 1600, 1000}, 1280, 800);
    assert(liquid && liquid->count == 2 && near(liquid->scale, 1.25) && near(liquid->merge, 30) && liquid->clear && liquid->shadow && !liquid->bounded);
    assert(near(liquid->strength, 0.5) && near(liquid->thickness, 1.5) && near(liquid->pointer, 0.25));
    assert(near(liquid->shapes[0].x, 12.5) && near(liquid->shapes[0].y, 25) && near(liquid->shapes[0].width, 375) && near(liquid->shapes[0].radius, 37.5));
    assert(near(liquid->shapes[1].x, 400) && near(liquid->shapes[1].y, 25.625) && near(liquid->shapes[1].strength, 0.5) && liquid->shapes[1].power == 4);
    assert(!projectGroup(empty->group, {0, 0, 1600, 1000}, 1280, 800) && !projectGroup(group->group, {0, 0, 1600, 1000}, 0, 800));

    // The smooth minimum swells the outline past the union, more per fold.
    assert(swell(0) == 0 && swell(1) == 0 && near(swell(2), 0.25) && near(swell(3), 0.390625) && near(swell(4), 0.4834594727));
    assert(swell(16) > 0.80 && swell(16) < 0.81);
    // Bounds: each box grown by swell, shadow, hairline and fringe, clipped to the view.
    assert(near(groupMargin(*liquid, 45), 30 * 0.25 + 45 + 3));
    const auto reach = groupBounds(*liquid, viewport, 45);
    assert(reach.count == 2 && reach.rects[0].x == 0 && reach.rects[0].y == 0 && reach.rects[0].width == 443 && reach.rects[0].height == 156);
    assert(reach.rects[1].x == 344 && reach.rects[1].y == 0 && reach.rects[1].width == 187 && reach.rects[1].height == 157);
    auto flat   = *liquid;
    flat.shadow = false;
    assert(near(groupMargin(flat, 45), 10.5));
    const auto tight = groupBounds(flat, viewport, 45);
    assert(tight.count == 2 && tight.rects[0].x == 2 && tight.rects[0].y == 14 && tight.rects[0].width == 396 && tight.rects[0].height == 97);
    // A shape outside the view drops out instead of emptying the group.
    flat.shapes[1].x = 4000;
    assert(groupBounds(flat, viewport, 45).count == 1);

    // The prism's cover: a menu growing out of a bar has its lower edge inside
    // the bar, which carries on below it; the bar's own edge is the glass's end.
    SProjectedGroup pour;
    pour.count     = 2;
    pour.merge     = 40;
    pour.shapes[0] = {330, 612, 620, 76, 38, 2, 1};
    pour.shapes[1] = {560, 476, 138, 158, 24, 2, 1};
    auto cover     = prismCover(pour, 90);
    assert(near(cover[1], 1 - PRISM_RIPPLE) && cover[0] == 0);
    // Resting, a stack folded no wider than a shut deck keeps its seams dark,
    // at any scale; only a pouring drop ripples.
    pour.merge = 10;
    assert(prismCover(pour, 90)[1] == 1);
    pour.merge = 20;
    pour.scale = 2;
    assert(prismCover(pour, 90)[1] == 1);
    pour.scale = 1;
    // Parted past half the merge distance, it pools its own light again;
    // halfway joined (a 14 px gap at merge 35), part of it.
    pour.merge     = 20;
    pour.shapes[1] = {560, 440, 138, 150, 24, 2, 1};
    cover          = prismCover(pour, 90);
    assert(cover[0] == 0 && cover[1] == 0);
    pour.merge     = 35;
    pour.shapes[1] = {560, 448, 138, 150, 24, 2, 1};
    assert(near(prismCover(pour, 90)[1], 0.4 * (1 - PRISM_RIPPLE)));
    // A bar fading out covers as much as it is there; side by side covers nothing.
    pour.shapes[1] = {560, 476, 138, 158, 24, 2, 1};
    pour.shapes[0].strength = 0.5;
    assert(near(prismCover(pour, 90)[1], 0.5 * (1 - PRISM_RIPPLE)));
    pour.shapes[0].strength = 0;
    assert(prismCover(pour, 90)[1] == 0);
    pour.shapes[0] = {0, 0, 100, 100, 26, 2, 1};
    pour.shapes[1] = {110, 0, 100, 140, 26, 2, 1};
    assert(prismCover(pour, 14)[0] == 0);

    // Both verbs write one key; registered-empty is an entry, erased is none.
    assert(pointerLit == 0 && update(*group) && pointerLit == 1 && find("omarchy-dock", "DP-2")->count == 2);
    assert(update(*group) && pointerLit == 1);
    auto lit    = *group;
    lit.monitor = "DP-1";
    assert(update(lit) && pointerLit == 2 && groups.size() == 2);
    const auto groupJson = list();
    assert(groupJson.find("\"x\":10,\"y\":20,\"width\":300") != std::string::npos && groupJson.find("\"shapes\":[{\"x\":10,") != std::string::npos);
    assert(groupJson.find("\"strength\":0.5}],\"merge\":24,\"strength\":0.5,\"thickness\":1.5,\"shadow\":true,\"pointer\":0.25}") != std::string::npos);
    assert(groupJson.find("\"glass\":\"clear\"") != std::string::npos);
    std::cout << groupJson << '\n';
    assert(update(*bounded) && pointerLit == 1 && groups.size() == 2);
    assert(find("omarchy-dock", "DP-2")->count == 1 && find("omarchy-dock", "DP-2")->merge == 0 && find("omarchy-dock", "DP-2")->clip);
    assert(update(*empty) && find("omarchy-dock", "DP-2") && find("omarchy-dock", "DP-2")->count == 0);
    assert(list().find("\"width\":0,\"height\":0,\"radius\":0,\"power\":2,\"clip\":true,\"glass\":\"regular\",\"shapes\":[],") != std::string::npos);
    // A layer with no glass has nothing to light, whatever pointer it sends.
    auto dark          = *empty;
    dark.group.pointer = 1;
    assert(update(dark) && find("omarchy-dock", "DP-2")->count == 0 && pointerLit == 1);
    // Erasing a lit entry through the single-shape verb puts its light out.
    assert(update(*group) && pointerLit == 2);
    assert(update(*clear) && !find("omarchy-dock", "DP-2") && pointerLit == 1);
    lit.group.pointer = 0;
    assert(update(lit) && pointerLit == 0 && find("omarchy-dock", "DP-1")->count == 2);
    // clear() forgets every entry and its light.
    lit.group.pointer = 1;
    assert(update(lit) && pointerLit == 1);
    Render::LayerMaterial::clear();
    assert(pointerLit == 0 && groups.empty());
    // The 128 entry limit holds for groups, and a refused entry lights nothing.
    for (int i = 0; i < 128; ++i) {
        other.layerNamespace = "card" + std::to_string(i);
        assert(update(other));
    }
    lit.layerNamespace = "overflow";
    assert(!update(lit) && pointerLit == 0);

    // A window's glass takes in its titlebar: a 34 px bar over a window at
    // scale 2 lifts the slab's top by 68 physical pixels and moves no other edge.
    {
        namespace LM = Render::LayerMaterial;
        const SShape surface{100, 200, 800, 600};
        const auto   bar = LM::reach(surface, {100, 166, 800, 34});
        assert(near(bar.top, 34) && bar.left == 0 && bar.right == 0 && bar.bottom == 0 && LM::reaches(bar));
        const auto slab = LM::windowSlab({200, 400, 1600, 1200}, bar, 2);
        assert(near(slab.x, 200) && near(slab.y, 332) && near(slab.width, 1600) && near(slab.height, 1268));
        // Whole physical pixels at a fractional scale, as the bar's own box.
        assert(near(LM::windowSlab({0, 100, 50, 50}, bar, 1.25).y, 57));
        // A hidden bar (nothing reserved) or a part inside the window reaches nowhere.
        assert(!LM::reaches(LM::reach(surface, {100, 200, 800, 0})) && !LM::reaches(LM::reach(surface, {120, 220, 100, 100})));
        assert(!LM::reaches(LM::reach(surface, {std::numeric_limits<double>::quiet_NaN(), 166, 800, 34})));
        // Several parts: each edge goes as far as the furthest.
        auto edges = bar;
        LM::cover(edges, LM::reach(surface, {90, 180, 820, 20}));
        assert(near(edges.top, 34) && near(edges.left, 10) && near(edges.right, 10) && edges.bottom == 0);
        const auto unscaled = LM::windowSlab(surface, bar, std::numeric_limits<double>::quiet_NaN());
        assert(near(unscaled.y, 200) && near(unscaled.height, 600));
    }

    std::cout << "PASS: finite parsing, limits, clip opt-in, glass type, fractional/animated projection, bounded raster output, old/new damage, output isolation, clear and diagnostics, "
                 "group parsing, group projection, swell and bounds, prism cover, registered-empty, shared key, pointer count, window glass slab\n";
}
