// Tests roomfx.h by itself: a made-up street of boxes, a camera's arm in it, and the two threads' halves.
//   g++ -std=c++17 -I plugin plugin/test/room_test.cpp -o build/room_test && build/room_test
#include <cstdio>
#include <cstring>
#include <vector>

#include "../roomfx.h"

using namespace roomfx;

static int g_failed, g_passed;
#define CHECK(c, ...)                                         \
    do {                                                      \
        const bool ok_ = (c);                                 \
        (ok_ ? g_passed : g_failed)++;                        \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__); \
        if (!ok_) printf(" (line %d)", __LINE__);             \
        printf("\n");                                         \
    } while (0)

// The world: boxes along the axes. A ray that begins inside one doesn't meet it (the worst the game could do).
struct Box {
    Vec lo, hi;
    Kind kind = MAP;
    uint64_t who = 0;
    bool there = true;
};
struct World {
    std::vector<Box> boxes;
    bool fails = false;
    int rays = 0;
    Hit ray(Vec from, Vec to) {
        rays++;
        if (fails) return {FAILED, 0, 0};
        const Vec d = to - from;
        const float len = length(d);
        Hit best;
        float nearest = 2;
        for (const Box& b : boxes) {
            if (!b.there) continue;
            float t0 = 0, t1 = 1;
            bool inside = true, miss = false;
            const float f[3] = {from.x, from.y, from.z}, v[3] = {d.x, d.y, d.z};
            const float lo[3] = {b.lo.x, b.lo.y, b.lo.z}, hi[3] = {b.hi.x, b.hi.y, b.hi.z};
            for (int i = 0; i < 3; i++) {
                if (f[i] < lo[i] || f[i] > hi[i]) inside = false;
                if (std::fabs(v[i]) < 1e-9f) {
                    if (f[i] < lo[i] || f[i] > hi[i]) miss = true;
                    continue;
                }
                float a = (lo[i] - f[i]) / v[i], c = (hi[i] - f[i]) / v[i];
                if (a > c) std::swap(a, c);
                t0 = std::max(t0, a), t1 = std::min(t1, c);
            }
            if (inside || miss || t0 > t1) continue;
            if (t0 < nearest) nearest = t0, best = {b.kind, t0 * len, b.who};
        }
        return best;
    }
};

// A car heading along +x with its middle 0.5 m over the road: the drift camera's arm as the plugin says it
static Rig car(float back = 5.5f, float height = 1.6f) {
    Rig g;
    g.root = {0, 0, 0.7f}, g.top = {0, 0, height}, g.place = {-back, 0, height}, g.right = {0, -1, 0};
    return g;
}
static Box road() { return {{-500, -500, -5}, {500, 500, -0.5f}, MAP, 0, true}; }

// The script's thread and the camera's, as the plugin runs them: a look every 25 ms, a frame every 1/FPS
struct Run {
    World w;
    Scout scout;
    Fit fit;
    Sizes sizes;
    Rig g = car();
    Vec at;
    uint32_t ms = 1000;
    float sinceLook = 1, tick = 0.025f;  // (tick: seconds between two of the script's)
    Pace pace;
    bool looks = true;
    float most = 0;  // metres the camera moved in one frame at the most
    Vec was;
    bool first = true;
    Vec frame(float dt) {
        sinceLook += dt, ms += uint32_t(dt * 1000 + 0.5f);
        if (looks && sinceLook >= tick) {
            sinceLook = 0;
            g.mast = fit.mast(), g.arm = fit.arm();
            if (scout.due(g, at, ms)) scout.look(g, at, ms, sizes, [this](Vec a, Vec b) { return w.ray(a, b); });
        }
        fit.step(scout.room(), dt, true, pace);
        const Vec p = fit.place(g);
        if (!first) most = std::max(most, length(p - was));
        was = p, first = false;
        return p;
    }
    Vec run(float seconds, float fps = 45) {
        Vec p = fit.place(g);
        for (int i = 0; i < int(seconds * fps + 0.5f); i++) p = frame(1 / fps);
        return p;
    }
};

int main() {
    // ---- the open road ----
    {
        Run r;
        r.w.boxes = {road()};
        const Vec p = r.run(2);
        CHECK(r.scout.room().mast == 1 && r.scout.room().arm == 1 && length(r.scout.room().push) == 0,
              "the open road: everything is free (mast %.2f, arm %.2f)", double(r.scout.room().mast),
              double(r.scout.room().arm));
        CHECK(r.fit.whole() && memcmp(&p, &r.g.place, sizeof(Vec)) == 0, "and the camera is where the rule has it, to the last bit");
        const Tally& t = r.scout.tally();
        CHECK(t.looks >= 10 && t.looks <= 13 && t.rays <= t.looks * 2 + t.looks / 6 + 2, "standing in the open for 2 s: %u looks, %u rays", t.looks, t.rays);
    }
    {
        Run r;
        r.w.boxes = {road()};
        int looks = 0, rays = 0;
        for (int i = 0; i < 60; i++) {
            r.at = r.at + Vec{0.5f, 0, 0};  // 20 m/s
            const int before = r.w.rays;
            r.ms += 25;
            if (r.scout.due(r.g, r.at, r.ms)) r.scout.look(r.g, r.at, r.ms, r.sizes, [&r](Vec a, Vec b) { return r.w.ray(a, b); }), looks++;
            rays += r.w.rays - before;
        }
        CHECK(looks == 60 && rays <= 60 * 2 + 10 + 1, "driving in the open: a look on every tick, %.2f rays a look", double(rays) / looks);
    }
    {
        Run r;
        r.w.boxes = {road()};
        int looks = 0;
        for (int i = 0; i < 40; i++) {
            r.ms += 25;
            if (r.scout.due(r.g, r.at, r.ms)) r.scout.look(r.g, r.at, r.ms, r.sizes, [&r](Vec a, Vec b) { return r.w.ray(a, b); }), looks++;
        }
        CHECK(looks == 10, "standing still: a look on every fourth tick (%d of 40)", looks);
        looks = 0;
        for (int i = 0; i < 40; i++) {
            r.ms += 100;
            if (r.scout.due(r.g, r.at, r.ms)) r.scout.look(r.g, r.at, r.ms, r.sizes, [&r](Vec a, Vec b) { return r.w.ray(a, b); }), looks++;
        }
        CHECK(looks == 20, "ticks that come 0.1 s apart: a look on every second, so none is later than 0.2 s (%d of 40)", looks);
    }

    // ---- a wall behind the car ----
    {
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        Vec p = r.run(0.2f);
        const float want = -(3 - 0.35f);
        CHECK(std::fabs(r.scout.room().arm - (3 - 0.35f) / 5.5f) < 0.005f, "a wall 3 m behind: %.2f of the arm is free", double(r.scout.room().arm));
        CHECK(std::fabs(p.x - want) < 0.15f && p.z == 1.6f, "0.2 s on the camera is %.2f m behind the car, at its own height (%.2f wanted)", double(-p.x), double(-want));
        p = r.run(1);
        CHECK(std::fabs(p.x - want) < 0.005f && p.x > -3 + 0.3f, "and stays %.2f m off the wall", double(p.x + 3));
        CHECK(r.most < 0.8f, "it comes in smoothly: %.2f m in a frame at the most", double(r.most));
        // the wall goes (he drives on): out again, after a moment, gently
        r.w.boxes[1].there = false;
        r.most = 0;
        p = r.run(0.2f);
        CHECK(std::fabs(p.x - want) < 0.005f, "the wall gone: the camera waits a moment (%.2f m)", double(-p.x));
        Vec q = r.run(0.3f);
        CHECK(q.x < p.x - 0.05f && q.x > -5.5f, "then it goes out (%.2f m after half a second)", double(-q.x));
        float least = q.x;
        bool back = true;
        for (int i = 0; i < 90; i++) {
            const Vec n = r.frame(1 / 45.f);
            if (n.x > least + 1e-5f) back = false;
            least = std::min(least, n.x);
        }
        q = r.was;
        CHECK(back && q.x >= -5.5f, "never back in on the way, and never past its place");
        CHECK(r.most < 0.2f, "gently: %.3f m in a frame at the most", double(r.most));
        CHECK(memcmp(&q, &r.g.place, sizeof(Vec)) == 0 && r.fit.whole(), "and it ends where the rule has it, to the last bit");
    }
    {
        // the same wall at 30, 60 and 144 frames a second: the same way in
        float at[3];
        const float rates[3] = {30, 60, 144};
        for (int n = 0; n < 3; n++) {
            Run r;
            r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
            r.fit.step(Room(), 0.01f, true);
            Room in;
            in.arm = 0.4f, in.count = 1;
            for (int i = 0; i < int(rates[n] / 10 + 0.5f); i++) in.count++, r.fit.step(in, 1 / rates[n], true);
            at[n] = r.fit.arm();
        }
        CHECK(std::fabs(at[0] - at[1]) < 0.01f && std::fabs(at[1] - at[2]) < 0.01f, "a tenth of a second in: %.3f, %.3f and %.3f of the arm at 30, 60 and 144 fps",
              double(at[0]), double(at[1]), double(at[2]));
    }
    {
        // a wall right behind the car's middle: the camera ends over the roof, not past the wall, not inside the car
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-0.2f, 40, 30}}};
        const Vec p = r.run(1);
        CHECK(r.scout.room().arm == 0 && std::fabs(p.x) < 0.01f && p.z == 1.6f, "a wall at the car's middle: the camera is over the roof (%.2f m back, %.2f up)",
              double(-p.x), double(p.z));
    }

    // ---- a post ----
    {
        Run r;
        r.w.boxes = {road(), {{-3.15f, -0.15f, -1}, {-2.85f, 0.15f, 8}}};
        const Vec p = r.run(1);
        CHECK(r.scout.room().arm == 1 && r.fit.whole() && p.x == -5.5f, "a lamp post in the arm's way: the camera stays where it is");
        CHECK(r.scout.tally().posts > 0 && r.scout.tally().map > 0, "it was seen, and told from a wall (%u looks met a post)", r.scout.tally().posts);
        const Tally t = r.scout.tally();
        CHECK(t.rays <= t.looks * 3 + 6, "what telling costs: %u rays on %u looks", t.rays, t.looks);
    }
    {
        Run r;
        r.w.boxes = {road(), {{-3.15f, -0.15f, -1}, {-2.85f, 0.15f, 8}}, {{-40, -40, -1}, {-4.5f, 40, 30}}};
        r.run(1);
        CHECK(std::fabs(r.scout.room().arm - (4.5f - 0.35f) / 5.5f) < 0.005f, "a post with a wall behind it: the wall counts (%.2f of the arm)",
              double(r.scout.room().arm));
    }
    {
        // a post made of an object (the game has it as a thing of its own): the same
        Run r;
        r.w.boxes = {road(), {{-3.15f, -0.15f, -1}, {-2.85f, 0.15f, 8}, OBJECT, 77}};
        r.run(1);
        CHECK(r.scout.room().arm == 1 && r.scout.tally().objects > 0, "a post that is an object: looked past as well");
    }
    {
        // a container: an object, but no post
        Run r;
        r.w.boxes = {road(), {{-6, -3, -1}, {-3, 3, 3}, OBJECT, 78}};
        r.run(1);
        CHECK(std::fabs(r.scout.room().arm - (3 - 0.35f) / 5.5f) < 0.005f, "a container behind the car: come in for (%.2f of the arm)", double(r.scout.room().arm));
    }
    {
        // a building's corner that reaches into the arm from one side
        Run r;
        r.w.boxes = {road(), {{-30, -0.1f, -1}, {-3, 30, 30}}};
        r.run(1);
        CHECK(std::fabs(r.scout.room().arm - (3 - 0.35f) / 5.5f) < 0.005f, "a building's corner in the way: come in for (%.2f of the arm)", double(r.scout.room().arm));
    }
    {
        // a row of posts driven past: nothing
        Run r;
        r.w.boxes = {road()};
        for (int i = 0; i < 12; i++) r.w.boxes.push_back({{-3.15f + i * 8.f, -0.15f, -1}, {-2.85f + i * 8.f, 0.15f, 8}});
        bool whole = true;
        for (int i = 0; i < 180; i++) {
            r.at = r.at + Vec{30 / 45.f, 0, 0};  // 30 m/s along the row
            r.frame(1 / 45.f);
            whole = whole && r.fit.whole();
        }
        CHECK(whole, "a row of lamp posts at 108 km/h, each through the arm: the camera never moved for one (%u posts met)", r.scout.tally().posts);
    }

    // ---- people and other vehicles ----
    {
        Run r;
        r.w.boxes = {road(), {{-0.3f, -0.3f, 0.3f}, {0.3f, 0.3f, 1.9f}, PED, 5}, {{-3.3f, -0.3f, -0.5f}, {-2.7f, 0.3f, 1.9f}, PED, 6}};
        r.run(1);
        CHECK(r.scout.room().arm == 1 && r.scout.room().mast == 1 && r.fit.whole(), "his rider on the mast and a person in the arm: neither counts");
        CHECK(r.scout.tally().people > 0, "(both were met: %u looks)", r.scout.tally().people);
        r.w.boxes.push_back({{-40, -40, -1}, {-4, 40, 30}});
        r.run(1);
        CHECK(std::fabs(r.scout.room().arm - (4 - 0.35f) / 5.5f) < 0.005f, "a wall behind the person: seen past him (%.2f of the arm)", double(r.scout.room().arm));
    }
    {
        Run r;
        r.w.boxes = {road(), {{-6, -1.2f, -0.5f}, {-3, 1.2f, 2.5f}, VEHICLE, 9, false}};
        r.run(0.5f);
        r.w.boxes[1].there = true;  // a car crosses the arm: there for 80 ms
        r.run(0.08f);
        r.w.boxes[1].there = false;
        r.run(0.5f);
        CHECK(r.fit.whole() && r.scout.tally().vehicles > 0, "a car that crosses the arm in 80 ms: the camera stays");
        r.w.boxes[1].there = true;  // a bus that stays behind him
        const Vec p = r.run(1);
        CHECK(std::fabs(p.x + (3 - 0.35f)) < 0.01f, "a bus that stays behind him: the camera comes in front of it (%.2f m back)", double(-p.x));
    }

    // ---- a low ceiling ----
    {
        Run r;
        r.w.boxes = {road(), {{-500, -500, 1.3f}, {500, 500, 4}}};
        const Vec p = r.run(1.5f);
        CHECK(std::fabs(r.scout.room().mast - (1.3f - 0.7f - 0.35f) / 0.9f) < 0.01f && r.scout.room().arm == 1,
              "a ceiling 0.3 m under the camera's height: the mast is cut (%.2f), the arm under it is free", double(r.scout.room().mast));
        CHECK(std::fabs(p.z - (1.3f - 0.45f)) < 0.01f && std::fabs(p.x + 5.5f) < 0.01f, "the camera is 0.45 m under it, as far back as ever (%.2f m up, %.2f back)",
              double(p.z), double(-p.x));
    }

    // ---- beside the camera, over it and under it ----
    {
        Run r;
        r.w.boxes = {road(), {{-30, -5, -1}, {30, -0.2f, 30}}};  // a wall along the road, 0.2 m to the camera's right
        const Vec p = r.run(1.5f);
        CHECK(r.scout.room().arm == 1 && std::fabs(r.scout.room().push.y - 0.25f) < 0.005f, "a wall 0.2 m beside the camera: pushed %.2f m away from it",
              double(r.scout.room().push.y));
        CHECK(std::fabs(p.y - 0.25f) < 0.01f && p.x == -5.5f && p.z == 1.6f, "the camera is 0.45 m off it, as far back and as high as ever");
        CHECK(r.most < 0.05f, "it got there smoothly: %.3f m in a frame at the most", double(r.most));
        float low = 1, high = 0;
        for (int i = 0; i < 90; i++) {
            r.frame(1 / 45.f);
            low = std::min(low, r.scout.room().push.y), high = std::max(high, r.scout.room().push.y);
        }
        CHECK(high - low < 0.001f, "and the push stands still (it is measured from where the rule has the camera)");
        r.w.boxes[1].there = false;
        const Vec q = r.run(2.5f);
        CHECK(r.fit.whole() && q.y == 0, "the wall gone: back where the rule has it");
    }
    {
        Run r;
        r.g = car(5.5f, 0.5f);  // (the drag wheelie's camera is low)
        r.g.top = {0, 0, 1.3f}, r.g.place = {-5.5f, 0, -0.3f};  // 0.2 m over the road
        r.w.boxes = {road()};
        const Vec p = r.run(1.5f);
        CHECK(std::fabs(p.z - (-0.05f)) < 0.01f, "a camera 0.2 m over the road: lifted to 0.45 m (%.2f)", double(p.z + 0.5f));
    }
    {
        Run r;
        r.sizes.clear = 0;
        r.w.boxes = {road(), {{-30, -5, -1}, {30, -0.2f, 30}}};
        r.run(1);
        CHECK(r.fit.whole(), "with no look beside it asked for, none is taken");
    }

    // ---- when the game doesn't answer ----
    {
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        r.w.fails = true;
        r.run(1);
        CHECK(r.fit.whole() && r.scout.tally().failed > 0, "rays that can't run: the camera is left where the rule has it");
        r.w.fails = false;
        r.run(1);
        const float arm = r.scout.room().arm;
        r.w.fails = true;
        r.run(0.3f);
        CHECK(arm < 0.5f && r.scout.room().arm == arm, "rays that stop running: what was known stands");
        r.looks = false;  // and the script's thread stops altogether (the pause menu, the game out of front)
        const Vec p = r.run(3);
        CHECK(r.fit.whole() && p.x == -5.5f, "no look for 0.6 s: the camera goes out to where the rule has it");
    }
    {
        // script ticks that come slowly (a game at 5 frames a second) while he stands at a wall: the looks keep coming
        // often enough for the camera's thread not to take the scout for gone
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        r.run(1);
        const float arm = r.fit.arm();
        float least = arm, most = arm;
        r.tick = 0.2f;
        for (int i = 0; i < 45 * 6; i++) r.frame(1 / 45.f), least = std::min(least, r.fit.arm()), most = std::max(most, r.fit.arm());
        CHECK(arm < 0.5f && most - least < 0.001f, "script ticks 0.2 s apart, standing at a wall: the camera stays where it is (%.4f)",
              double(most - least));
    }
    {
        // parked at a wall, out of the car, and into one again where nothing is: what the scout said last was for
        // the drive before, and the camera doesn't set off for it
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        r.run(1);
        const Room old = r.scout.room();
        Fit f;
        f.step(old, 1 / 45.f, true);
        const bool went = !f.whole();
        f.reset(old.count);
        for (int i = 0; i < 45; i++) f.step(old, 1 / 45.f, true);
        Room fresh = old;
        fresh.arm = 0.8f, fresh.count++;
        const bool waited = f.whole();
        f.step(fresh, 1 / 45.f, true);
        CHECK(old.arm < 0.5f && went && waited && !f.whole(),
              "a new drive: the room found for the last one isn't gone by, the next one is");
    }
    {
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        r.run(1);
        r.g.place.x = std::nanf("");
        r.scout.look(r.g, r.at, r.ms, r.sizes, [&r](Vec a, Vec b) { return r.w.ray(a, b); });
        Room odd = r.scout.room();
        odd.arm = std::nanf(""), odd.push.x = std::nanf(""), odd.count++;
        Fit f;
        f.step(odd, 0.02f, true);
        const Vec p = f.place(car());
        CHECK(std::fabs(r.scout.room().arm - (3 - 0.35f) / 5.5f) < 0.005f && finite(p), "numbers that are none: nothing is done with them");
    }
    {
        // the switch off: out again, gently
        Run r;
        r.w.boxes = {road(), {{-40, -40, -1}, {-3, 40, 30}}};
        r.run(1);
        Vec p;
        float most = 0, was = r.was.x;
        for (int i = 0; i < 135; i++) {
            r.fit.step(r.scout.room(), 1 / 45.f, false);
            p = r.fit.place(r.g);
            most = std::max(most, std::fabs(p.x - was)), was = p.x;
        }
        CHECK(r.fit.whole() && most < 0.2f, "switched off with a wall there: the camera goes back out gently (%.3f m a frame at the most)", double(most));
    }

    // ---- numbers the mod says while the game runs, so that the camera can be tuned without starting it again ----
    {
        Tune t(Sizes{0.35f, 0.45f, 0.6f});
        CHECK(t.plain() && t.sizes().skin == 0.35f && t.sizes().clear == 0.45f && t.sizes().thin == 0.6f && t.pace().in == kIn &&
              t.pace().out == kOut && t.pace().hold == kHold && t.kinds() == -1, "nothing said: every number as built, and every kind of thing is met");
        Said s;
        s.skin = 0.8f, s.out = 0.3f, s.kinds = 4294967039.0;
        CHECK(t.set(s) && !t.plain() && t.sizes().skin == 0.8f && t.sizes().clear == 0.45f && t.pace().out == 0.3f && t.pace().in == kIn &&
              t.kinds() == ~0x100, "some said: those are taken, the rest are as built");
        CHECK(!t.set(s), "the same said again: nothing is other than it was");
        Said odd;
        odd.skin = -4, odd.clear = 50, odd.thin = std::nanf(""), odd.in = 0, odd.out = 1e9f, odd.hold = -1, odd.kinds = -5;
        t.set(odd);
        CHECK(t.sizes().skin == 0.05f && t.sizes().clear == 2 && t.sizes().thin == 0.6f && t.pace().in == 0.005f && t.pace().out == 5 &&
              t.pace().hold == 0 && t.kinds() == -1, "numbers that make no sense are held to what does");
        odd.kinds = 1e12;
        t.set(odd);
        CHECK(t.kinds() == -1, "kinds that are no 32 bits: all of them");
        CHECK(t.set(Said()) && t.plain(), "nothing said any more: as built again");
    }
    {
        // the pace: in quicker, no wait, out quicker
        Run plain, quick;
        quick.pace = {0.02f, 0.3f, 0.f};
        for (Run* x : {&plain, &quick}) x->w.boxes = {road()}, x->run(0.5f), x->w.boxes.push_back({{-40, -40, -1}, {-3, 40, 30}});
        for (Run* x : {&plain, &quick}) x->run(4 / 45.f);
        const float a = plain.fit.arm(), b = quick.fit.arm();
        for (Run* x : {&plain, &quick}) x->run(1), x->w.boxes.pop_back();
        int slow = 0, fast = 0;
        while (!plain.fit.whole() && slow < 900) plain.frame(1 / 45.f), slow++;
        while (!quick.fit.whole() && fast < 900) quick.frame(1 / 45.f), fast++;
        CHECK(a < 1 && b < a - 0.05f && fast < slow / 2 && fast > 3,
              "a quicker pace said: further in after four frames (%.2f of the arm for %.2f), and out again in %.2f s for %.2f", double(b),
              double(a), fast / 45.0, slow / 45.0);
    }

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed != 0;
}
