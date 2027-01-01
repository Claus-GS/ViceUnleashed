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

// The scout alone, a look every 25 ms: for what one look says
struct Looks {
    World w;
    Scout scout;
    Sizes sizes;
    Rig g = car();
    Vec at;
    uint32_t ms = 1000;
    const Room& look() {
        ms += 25;
        return scout.look(g, at, ms, sizes, [this](Vec a, Vec b) { return w.ray(a, b); });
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

    // ---- looking ahead: the scout answers for where the camera will be a tenth of a second on ----
    {
        // backing up to a wall: how near does the camera come to it?
        const auto back = [](float speed, float lead) {
            Run r;
            r.sizes.lead = lead;
            r.w.boxes = {road(), {{-180, -50, -1}, {-140, 50, 30}}};
            float least = 100;
            for (int i = 0; i < 45 * 30; i++) {
                if (r.at.x > -137.5f) r.at.x -= speed / 45;  // to 2.5 m short of it
                const Vec p = r.frame(1 / 45.f);
                least = std::min(least, r.at.x + p.x + 140);
            }
            return least;
        };
        const float slow = back(5, 0.1f), fast = back(10, 0.1f), faster = back(20, 0.1f), blind = back(5, 0), blinder = back(10, 0);
        CHECK(slow > 0.3f && fast > 0.3f && faster > 0.2f, "backing up to a wall at 18, 36 and 72 km/h: the camera is never nearer to it than %.2f, %.2f and %.2f m",
              double(slow), double(fast), double(faster));
        CHECK(blind < 0.1f && blinder < 0, "what the look ahead is for: without it %.2f m, and %.2f m inside the wall", double(blind), double(-blinder));
    }
    {
        // ... and it isn't overdone: while he backs up at 18 km/h the camera is the 0.35 m off the wall that it keeps,
        // and the half metre that the wall comes nearer in a tenth of a second. Then he drives off again
        Run r;
        r.w.boxes = {road(), {{-80, -50, -1}, {-40, 50, 30}}};
        float most = 0, least = 100;
        for (int i = 0; i < 45 * 8; i++) {
            if (r.at.x > -37.5f) r.at.x -= 5 / 45.f;
            const Vec p = r.frame(1 / 45.f);
            if (r.fit.arm() < 0.95f && r.at.x > -37.4f) most = std::max(most, r.at.x + p.x + 40);
        }
        CHECK(most > 0.35f && most < 0.95f, "backing up at 18 km/h the camera is %.2f m off the wall at the most: no further in than it has to be", double(most));
        for (int i = 0; i < 45 * 3; i++) {
            r.at.x += 10 / 45.f;  // away from it at 36 km/h
            const Vec p = r.frame(1 / 45.f);
            least = std::min(least, r.at.x + p.x + 40);
        }
        CHECK(least > 0.3f && r.fit.whole(), "driving away from the wall: the camera goes out behind him, never nearer to it than %.2f m", double(least));
    }
    {
        // what one look says. Backing up at 2 m/s with a wall 3 m behind the car's top: it is 0.2 m nearer by then.
        // Driving off at 5 m/s: as far as it is, and no further
        Looks k;
        k.w.boxes = {road(), {{-40, -40, -1}, {-4, 40, 30}}};
        float arm = 0;
        for (int i = 0; i < 20; i++) k.at.x -= 0.05f, arm = k.look().arm;
        const float way = k.at.x + 4;
        const bool near = way > 2.9f && way < 3.1f && std::fabs(arm - (way - 0.2f - 0.35f) / 5.5f) < 0.003f;
        CHECK(near, "a wall 3 m behind him as he backs up at 2 m/s: %.3f of the arm, 0.2 m ahead of it (%.3f)", double(arm), double((way - 0.55f) / 5.5f));
        for (int i = 0; i < 20; i++) k.at.x += 0.125f, arm = k.look().arm;
        const float off = k.at.x + 4;
        CHECK(off > 5.4f && off < 5.6f && std::fabs(arm - (off - 0.35f) / 5.5f) < 0.002f, "the same wall as he drives off at 18 km/h: %.3f of the arm, as it stands",
              double(arm));
    }
    {
        // however far ahead the mod says to look: nothing is taken to be more than 2 m nearer than it is
        Looks k;
        k.sizes.lead = 0.4f;
        k.w.boxes = {road(), {{-80, -40, -1}, {-11, 40, 30}}};
        float arm = 0;
        for (int i = 0; i < 20; i++) k.at.x -= 0.25f, arm = k.look().arm;  // backing up at 10 m/s: 4 m in 0.4 s
        const float way = k.at.x + 11, want = (way - 2 - 0.35f) / 5.5f;
        CHECK(way > 5.9f && way < 6.1f && std::fabs(arm - want) < 0.003f, "looking 0.4 s ahead at 36 km/h: %.3f of the arm, 2 m ahead of the wall and no more (%.3f)",
              double(arm), double(want));
    }
    {
        // told not to look ahead, it doesn't: what is past the arm's way isn't looked at
        Looks k;
        k.sizes.lead = 0;
        k.w.boxes = {road(), {{-40, -40, -1}, {-11, 40, 30}}};
        float arm = 0;
        for (int i = 0; i < 20; i++) k.at.x -= 0.25f, arm = k.look().arm;  // to 0.15 m past the arm's way
        CHECK(arm == 1 && k.scout.tally().map == 0, "told to look 0 s ahead: a wall 0.15 m past the arm's way isn't met, backing up at 36 km/h");
    }
    {
        // a drift's swing takes the camera's end 1.5 m into a wall along the road, 3 m to his side. The way to where
        // the end will be is looked along as well, and the camera comes in before the arm is in the wall
        const auto swing = [](float speed, float lead, float stop, float* in = nullptr) {
            Run r;
            r.sizes.lead = lead;
            r.w.boxes = {road(), {{-500, 3, -1}, {5000, 12, 30}}};
            float least = 100, y = 0, arm = 1;
            for (int i = 0; i < 45 * 4; i++) {
                r.at.x += 20 / 45.f;
                if (i > 45) y = std::min(stop, y + speed / 45);
                const float l = std::sqrt(5.5f * 5.5f + y * y);
                r.g.place = {-5.5f, y, 1.6f}, r.g.right = {-y / l, -5.5f / l, 0};
                least = std::min(least, 3 - r.frame(1 / 45.f).y), arm = std::min(arm, r.fit.arm());
            }
            if (in) in[0] = arm, in[1] = r.fit.arm();
            return least;
        };
        float in[2] = {};
        const float a = swing(4, 0.1f, 4.5f), b = swing(8, 0.1f, 4.5f, in), c = swing(12, 0.1f, 4.5f), blind = swing(8, 0, 4.5f);
        CHECK(a > 0.25f && b > 0.25f && c > 0.25f, "a swing into a wall beside him at 4, 8 and 12 m/s: never nearer to it than %.2f, %.2f and %.2f m", double(a), double(b),
              double(c));
        CHECK(blind < 0, "without the look ahead, at 8 m/s: %.2f m inside it", double(-blind));
        // (the swing ends 1.5 m inside the wall, and for a tenth of a second it is taken to go on for 0.8 m more)
        CHECK(in[1] < 0.7f && in[0] > in[1] - 0.08f && in[0] < in[1], "on the way it is in by what the swing would take a tenth of a second on, no more: %.2f of the arm, %.2f in the end",
              double(in[0]), double(in[1]));
        // a swing that stops 0.4 m short of the wall is taken for one that goes on, for a moment: a little way in,
        // and out again
        const float short_ = swing(8, 0.1f, 2.6f, in);
        CHECK(short_ > 0.39f && in[0] < 1 && in[0] > 0.85f && in[1] == 1, "a swing at 8 m/s that stops 0.4 m short of the wall: in to %.2f of the arm at the most, and out again",
              double(in[0]));
    }
    {
        // what one look says: the arm turns round him at 8 m/s, and its end is 0.5 m from the wall. A tenth of a
        // second on it has turned 0.145 radians further: the way to there is free for 3 / 3.18 of its length, and
        // 0.35 m are kept off the wall
        const float rate = 8 / 5.5f;
        const auto place = [](Looks& k, float a) { k.g.place = {-5.5f * std::cos(a), 5.5f * std::sin(a), 1.6f}, k.g.right = {-std::sin(a), -std::cos(a), 0}; };
        // (SPEED: he drives along the wall. ODD: on that look, counted from the last, the rig's top is no number.
        // TWICE: that look is done again in the same millisecond)
        const auto turn = [&](Looks& k, float last, float speed, int odd = -1, int twice = -1) {
            k.w.boxes.insert(k.w.boxes.begin(), {road(), {{-500, 3, -1}, {5000, 12, 30}}});
            for (int i = 40; i >= 0; i--) {
                k.at.x += speed * 0.025f, k.g.top.x = i == odd ? std::nanf("") : 0;
                place(k, last - rate * 0.025f * i), k.look();
                if (i == twice) k.ms -= 25, k.look();
            }
            return k.scout.room().arm;
        };
        const float last = std::asin(2.5f / 5.5f), want = 3 / (5.5f * std::sin(last + rate * 0.1f)) - 0.35f / 5.5f;
        Looks k, m, e, o, o1, two, q, all;
        const float arm = turn(k, last, 0);
        CHECK(std::fabs(arm - want) < 0.003f && k.scout.tally().map == 0, "one look, 0.5 m from the wall at 8 m/s: %.3f of the arm, for the way to where it will be (%.3f)",
              double(arm), double(want));
        const Tally t = k.scout.tally();
        CHECK(t.nexts == 40 && t.early > 0 && t.early < 5, "counted for the log: that way looked along on %u looks of %u, shorter than the arm's own on %u", t.nexts, t.looks,
              t.early);
        // (as he drives along the wall at 72 km/h, the way there is 2 m shorter, and as much of it is free)
        CHECK(std::fabs(turn(m, last, 20) - want) < 0.003f, "the same at 72 km/h along the wall: %.3f of the arm", double(m.scout.room().arm));
        // 0.1 m short of the wall by then: the way ahead goes on for the 0.35 m that are kept off things
        const float near_ = turn(e, std::asin(2.9f / 5.5f) - rate * 0.1f, 0), kept = 3 / 2.9f - 0.35f / 5.5f;
        CHECK(std::fabs(near_ - kept) < 0.003f, "its end 0.1 m short of the wall by then: %.3f of the arm, for the 0.35 m kept off it (%.3f)", double(near_), double(kept));
        // a rig that is no number for one look, half a second before: begun again, and right by then
        CHECK(std::fabs(turn(o, last, 0, 20) - want) < 0.003f, "a rig that was no number for one look: begun again after it (%.3f of the arm)", double(o.scout.room().arm));
        // on the look before this one: nothing is known of how the arm goes, and as it is, all of it is free
        CHECK(turn(o1, last, 0, 1) == 1, "a rig that was no number on the look before: nothing is taken from how it went until then");
        // two looks in the same millisecond say nothing new of how it goes
        CHECK(std::fabs(turn(two, last, 0, -1, 2) - want) < 0.003f, "two looks at once: it goes as it went (%.3f of the arm)", double(two.scout.room().arm));
        // a lamp post in the way ahead, 4 m along it, and the wall half a metre further than its end by then:
        // looked past, as in the arm's own
        const float short_ = last - 0.15f, then = short_ + rate * 0.1f;
        for (Looks* x : {&q, &all}) x->w.boxes.push_back({{-4 * std::cos(then) - 0.06f, 4 * std::sin(then) - 0.06f, -1}, {-4 * std::cos(then) + 0.06f, 4 * std::sin(then) + 0.06f, 8}});
        all.sizes.thin = 0;
        const float post = turn(q, short_, 0), wall = turn(all, short_, 0);
        CHECK(post == 1 && wall > 0.6f && wall < 0.7f, "a lamp post in the way ahead: looked past (told that nothing is a post: %.2f of the arm)", double(wall));

        for (int i = 0; i < 8; i++) k.look();  // the swing ends there
        CHECK(k.scout.room().arm == 1 && k.scout.tally().nexts < 48, "the swing ends 0.5 m from the wall: nothing in the arm's way, and the other way isn't looked along");
        // a view without an arm, and then one with an arm while no ray can be cast: nothing is known of that arm
        place(k, std::asin(3.5f / 5.5f)), k.look();
        const float in = k.scout.room().arm;
        k.g.place = k.g.top, k.look();
        k.w.fails = true, place(k, 0.3f), k.look();
        CHECK(in < 0.9f && k.scout.room().arm == 1, "an arm that was in the wall (%.2f of it free), no arm, another arm and no ray: all of that one is free", double(in));
    }
    {
        // the arm turns and tips up: its end comes nearer to him, on the ground, by 0.26 m in a tenth of a second.
        // It is the length without the height that counts
        Looks k;
        k.w.boxes = {road(), {{-500, 3, -1}, {5000, 12, 30}}};
        const float rate = 8 / 5.5f, flat = 5.5f * std::cos(0.5f), last = std::asin(2.5f / flat);
        for (int i = 40; i >= 0; i--) {
            const float a = last - rate * 0.025f * i, tip = 0.5f - 0.025f * i, l = 5.5f * std::cos(tip);
            k.g.place = {-l * std::cos(a), l * std::sin(a), 1.6f + 5.5f * std::sin(tip)}, k.g.right = {-std::sin(a), -std::cos(a), 0};
            k.look();
        }
        const float want = 3 / ((flat - 5.5f * std::sin(0.5f) * 0.1f) * std::sin(last + rate * 0.1f)) - 0.35f / 5.5f, arm = k.scout.room().arm;
        CHECK(want < 0.99f && std::fabs(arm - want) < 0.012f, "an arm that turns and tips up: %.3f of it, for the way to where its end will be (%.3f)", double(arm), double(want));
    }
    {
        // an arm straight up (a view from above), and he drives at 36 km/h under a beam at the camera's height: the
        // way to where its end will be is looked along all the same
        Looks k;
        k.g.place = {0, 0, 6.6f};
        k.w.boxes = {road(), {{10.6f, -5, 6.4f}, {11, 5, 6.8f}}};
        for (int i = 0; i < 40; i++) k.at.x += 0.25f, k.look();
        CHECK(k.scout.room().arm > 0.8f && k.scout.room().arm < 0.95f, "an arm straight up, a beam 1 m ahead of its end at 36 km/h: in to %.2f of it", double(k.scout.room().arm));
    }
    {
        // on foot the rig is in the world's own axes, and the place said with it stays where it is. He walks
        // sideways at 4 m/s, the camera 3 m behind him, past the corner of a house that he is in front of: a
        // tenth of a second on the camera's end is behind that corner
        const auto walk = [](bool foot) {
            Looks k;
            k.g = car(3), k.sizes.clear = 0;
            k.w.boxes = {road(), {{-10, 3, -1}, {-1.5f, 20, 10}}};
            const Rig stood = k.g;
            for (int i = 0; i < 40; i++) {
                const Vec on = {0, -1.3f + 0.1f * (i + 1), 0};
                if (foot) k.g.root = stood.root + on, k.g.top = stood.top + on, k.g.place = stood.place + on;
                else k.at = on;
                k.look();
            }
            return k.scout.room().arm;
        };
        const float want = 0.3f / 0.4f - 0.35f / 3, drove = walk(false), walked = walk(true);
        CHECK(std::fabs(walked - want) < 0.004f && std::fabs(walked - drove) < 0.001f,
              "on foot, sideways past a corner at 4 m/s: in to %.3f of the arm before its end is behind it (%.3f; with a vehicle's place said: %.3f)", double(walked),
              double(want), double(drove));
    }
    {
        // he stops short and goes back the way he came, at 22 km/h: his way isn't taken to bend round, and no way
        // but the arm's own is looked along
        Looks k;
        k.w.boxes = {road()};
        for (int i = 0; i < 40; i++) k.at.x += 0.15f, k.look();
        for (int i = 0; i < 12; i++) k.at.x -= 0.15f, k.look();
        CHECK(k.scout.tally().nexts == 0, "he stops short and goes back the way he came: his way isn't taken to bend (another way looked along on %u looks)",
              k.scout.tally().nexts);
    }
    {
        // an alley: walls 0.3 m to both sides of the camera. Each is looked at as often as the other (but for the
        // first four looks, when the one to the right hasn't been found yet)
        Looks k;
        k.sizes.thin = 0;
        k.w.boxes = {road(), {{-7, 0.3f, -1}, {-4.5f, 3, 5}}, {{-7, -3, -1}, {-4.5f, -0.3f, 5}}};
        int right = 0, left = 0;
        for (int i = 0; i < 40; i++) {
            k.ms += 25;
            k.scout.look(k.g, k.at, k.ms, k.sizes, [&](Vec a, Vec b) {
                const Vec d = b - a;
                if (length(d) < 0.6f) right += d.y < -0.1f, left += d.y > 0.1f;
                return k.w.ray(a, b);
            });
        }
        CHECK(left - right <= 3 && right >= 28 && length(k.scout.room().push) < 0.001f, "an alley, 0.3 m to each side: both sides looked at as often (%d and %d rays in 40 looks)",
              right, left);
    }
    {
        // two vehicles: a bus across the arm's own way, and a car that drives along beside him, in the way ahead
        // only (he slides sideways at 5 m/s). Each way keeps count of its own: both count after their moment
        Looks k;
        k.w.boxes = {road(), {{-4.6f, -50, -1}, {-4, 50, 3}, VEHICLE, 1}, {{-3.2f, 0.2f, -1}, {-2.8f, 0.36f, 3}, VEHICLE, 2}};
        float soon = 0;
        for (int i = 0; i < 24; i++) {
            k.at.y += 0.125f, k.w.boxes[2].lo.y += 0.125f, k.w.boxes[2].hi.y += 0.125f;
            k.look();
            if (i == 3) soon = k.scout.room().arm;
        }
        CHECK(soon == 1 && k.scout.room().arm < 0.5f, "a bus in the arm's way and a car in the way ahead: each counted after its moment (%.2f of the arm)",
              double(k.scout.room().arm));
    }
    {
        // a ceiling over the car and a lamp post behind it, as far along the arm as the ceiling is up the mast:
        // the post is still asked about, and looked past
        Looks k;
        k.w.boxes = {road(), {{-0.5f, -0.5f, 1.7f}, {0.5f, 0.5f, 2.2f}}, {{-1.6f, -0.1f, -1}, {-1.4f, 0.1f, 8}}};
        for (int i = 0; i < 8; i++) k.look();
        CHECK(k.scout.room().mast < 0.8f && k.scout.room().arm == 1, "a ceiling over the car and a lamp post behind it: the mast comes down (%.2f), the arm stays out",
              double(k.scout.room().mast));
    }
    {
        // the arm turns at 1 radian a second and grows by 3 m a second: a tenth of a second on its end is both
        // further round and further out
        Looks k;
        k.w.boxes = {road(), {{-500, 3, -1}, {5000, 12, 30}}};
        const float last = std::asin(2.5f / 5.5f);
        for (int i = 40; i >= 0; i--) {
            const float a = last - 0.025f * i, l = 5.5f - 0.075f * i;
            k.g.place = {-l * std::cos(a), l * std::sin(a), 1.6f}, k.g.right = {-std::sin(a), -std::cos(a), 0};
            k.look();
        }
        const float want = 3 / (5.8f * std::sin(last + 0.1f)) - 0.35f / 5.5f, arm = k.scout.room().arm;
        CHECK(std::fabs(arm - want) < 0.003f, "an arm that turns and grows: %.3f of it, for the way to where its end will be (%.3f)", double(arm), double(want));
    }
    {
        // a swing of under 1 m/s isn't looked ahead for: its end is no hand's width off the arm's own way by then
        const auto slow = [](float speed) {
            Looks k;
            k.w.boxes = {road()};
            for (int i = 0; i < 40; i++) {
                const float a = speed / 5.5f * 0.025f * i;
                k.g.place = {-5.5f * std::cos(a), 5.5f * std::sin(a), 1.6f}, k.g.right = {-std::sin(a), -std::cos(a), 0};
                k.look();
            }
            return k.scout.tally().nexts;
        };
        const uint32_t under = slow(0.9f), over = slow(1.2f);
        CHECK(under == 0 && over > 30, "a swing at 0.9 m/s: the arm's own way is all that is looked along. At 1.2 m/s: the way ahead on %u looks of 40", over);
    }
    {
        // on foot the camera can be turned round him at 10 radians a second: a whole radian in a tenth of a second.
        // It is taken to turn 0.6 radians on, no further
        const auto round = [](float wallAt) {
            Looks k;
            k.g.root = {0, 0, 1.5f}, k.g.top = {0, 0, 1.7f};
            k.w.boxes = {road(), {{-500, wallAt, -1}, {5000, wallAt + 9, 30}}};
            for (int i = 20; i >= 0; i--) {
                const float a = -0.25f * i;  // (to straight behind him, in the end)
                k.g.place = {-2.5f * std::cos(a), 2.5f * std::sin(a), 1.7f}, k.g.right = {-std::sin(a), -std::cos(a), 0};
                k.look();
            }
            return k.scout.room().arm;
        };
        // 0.6 radians on, its end is 1.41 m to the side; a whole radian on, 2.10 m
        const float near_ = round(1.2f), further = round(1.9f);
        const float want = 1.2f / (2.5f * std::sin(0.6f)) - 0.35f / 2.5f;
        CHECK(std::fabs(near_ - want) < 0.004f && further == 1, "the camera turned round him at 10 radians a second: looked along 0.6 radians on (%.3f of the arm for %.3f), no further",
              double(near_), double(want));
    }
    {
        // however fast he goes along the wall. At 216 km/h the camera's end is beside where the car's top is now
        // by then, at 360 km/h ahead of it: the way to there goes sideways, or ahead, and what it meets is in the
        // arm's way by then all the same
        const auto slide = [](float step) {
            Looks k;
            k.w.boxes = {road(), {{-5000, 3, -1}, {5000, 12, 30}}};
            float y = 0.1f;
            for (int i = 0; i < 32; i++) {
                if (i >= 20) y += 0.2f;  // (8 m/s to the side, and 0.5 m from the wall in the end)
                k.at.x += step;
                const float l = std::sqrt(5.5f * 5.5f + y * y);
                k.g.place = {-5.5f, y, 1.6f}, k.g.right = {-y / l, -5.5f / l, 0};
                k.look();
            }
            return k.scout.tally().nexts >= 10 ? k.scout.room().arm : -1.f;
        };
        const float want = 3 / 3.3f - 0.35f / std::sqrt(5.5f * 5.5f + 2.5f * 2.5f);
        const float slow = slide(0.5f), fast = slide(1.5f), faster = slide(2.5f);
        CHECK(std::fabs(slow - want) < 0.02f && std::fabs(fast - slow) < 0.01f && std::fabs(faster - slow) < 0.01f,
              "sliding at a wall at 8 m/s: %.3f of the arm at 72 km/h along it, %.3f at 216 km/h, %.3f at 360 km/h (%.3f)", double(slow), double(fast), double(faster),
              double(want));
        // the plugins' clock goes in steps of 16 ms, and a look comes with each frame, 22 ms apart: by that clock
        // he goes at 0.7 or at 1.4 times his speed from one look to the next. At 252 km/h that is 20 m/s more or
        // less with every look, and no leap: each look says what it says standing by the same clock
        const auto coarse = [](float speed, float& worst) {
            Looks k;
            k.w.boxes = {road(), {{-50000, 3, -1}, {50000, 12, 30}}};
            std::vector<float> said;
            worst = 0;
            for (int i = 0; i < 200; i++) {
                const float t = i / 45.f, y = t < 4 ? 0.1f : 0.1f + 8 * (t - 4);
                k.at.x = speed * t;
                const float l = std::sqrt(5.5f * 5.5f + y * y);
                k.g.place = {-5.5f, y, 1.6f}, k.g.right = {-y / l, -5.5f / l, 0};
                k.ms = 1000 + uint32_t(std::floor(t * 1000 / 15.625f) * 15.625f) - 25;
                k.look();
                if (y < 1.2f || y > 2.6f) continue;
                said.push_back(k.scout.room().arm);
                // (as it is by an even clock: for what is 0.8 m further to the side)
                worst = std::max(worst, std::fabs(k.scout.room().arm - std::min(1.f, 3 / (y + 0.8f) - 0.35f / l)));
            }
            return said;
        };
        float off = 0, offStood = 0, apart = 0;
        const std::vector<float> flew = coarse(70, off), stood = coarse(0, offStood);
        for (size_t i = 0; i < flew.size() && i < stood.size(); i++) apart = std::max(apart, std::fabs(flew[i] - stood[i]));
        CHECK(flew.size() >= 7 && flew.size() == stood.size() && apart < 0.01f && off < 0.08f,
              "by a clock in steps of 16 ms, at 252 km/h along the wall: each look says what it says standing (%.3f apart at the most; %.3f off an even clock's)", double(apart),
              double(off));
    }
    {
        // a drift along a wall, the arm 20 degrees out and the wall 0.3 m to the side of the camera's way: moved off
        // it by what a camera that stands there is, however fast he goes (he only goes along it), and not brought in
        const auto along = [](float speed, float& arm) {
            Run r;
            r.w.boxes = {road(), {{-500, 2.3f, -1}, {5000, 12, 30}}};
            const float l = std::sqrt(5.5f * 5.5f + 4);
            r.g.place = {-5.5f, 2, 1.6f}, r.g.right = {-2 / l, -5.5f / l, 0};
            Vec p;
            arm = 1;
            for (int i = 0; i < 45 * 3; i++) r.at.x += speed / 45, p = r.frame(1 / 45.f), arm = std::min(arm, r.fit.arm());
            return length(p - r.g.place);
        };
        float arm = 0, in = 0;
        const float still = along(0, arm), fast = along(30, in);
        CHECK(still > 0.1f && std::fabs(fast - still) < 0.005f && arm == 1 && in == 1,
              "drifting along a wall 0.3 m beside the camera at 108 km/h: moved %.2f m off it, as one that stands (%.2f), and not brought in", double(fast), double(still));
    }
    {
        // the arm turns round him at 6 m/s while the car slides toward the wall at 2
        Run r;
        r.w.boxes = {road(), {{-500, 3, -1}, {5000, 12, 30}}};
        float least = 100, turn = 0;
        for (int i = 0; i < 45 * 4; i++) {
            r.at.x += 20 / 45.f;
            if (i > 45 && turn < 1) turn += 6 / 5.5f / 45;
            if (i > 45 && r.at.y < 1) r.at.y += 2 / 45.f;
            r.g.place = {-5.5f * std::cos(turn), 5.5f * std::sin(turn), 1.6f}, r.g.right = {-std::sin(turn), -std::cos(turn), 0};
            least = std::min(least, 3 - (r.at.y + r.frame(1 / 45.f).y));
        }
        CHECK(least > 0.25f, "a drift's swing at 6 m/s with the car sliding at the wall: never nearer to it than %.2f m", double(least));
    }
    {
        // a bend: the tail swings out against the car all the way round, at 3.7 m/s here, and the camera comes no
        // nearer to the rail outside. It is the speed through the world that counts
        const auto lap = [](float rail, float& moved) {
            Run r;
            r.w.boxes = {road()};
            for (int i = 0; i < 1000; i++) {  // a ring of little boxes round (0, 30): its inner edge RAIL m from there, 0.2 m more in places
                const float a = i * 6.2832f / 1000, x = (rail + 0.6f) * std::sin(a), y = 30 - (rail + 0.6f) * std::cos(a);
                r.w.boxes.push_back({{x - 0.4f, y - 0.4f, -1}, {x + 0.4f, y + 0.4f, 8}});
            }
            bool whole = true;
            moved = 0;
            for (int i = 0; i < 45 * 10; i++) {  // a lap's best part at 72 km/h, 30 m round
                const float a = i / 45.f * 20 / 30;
                r.at = {30 * std::sin(a), 30 - 30 * std::cos(a), 0};
                r.g.place = {-5.5f * std::cos(a), -5.5f * std::sin(a), 1.6f}, r.g.right = {std::sin(a), -std::cos(a), 0};
                const Vec p = r.frame(1 / 45.f);
                whole = whole && r.fit.whole();
                moved = std::max(moved, length(p - r.g.place));
            }
            return whole;
        };
        // and where the arm will be is reckoned round the bend, not straight on: a fine rail 0.05 m outside the
        // camera's way is never met, by the arm's own way or by the way ahead. To the left and to the right
        const auto fine = [](float hand, uint32_t& nexts) {
            Run r;
            r.sizes.skin = 0.2f, r.sizes.clear = 0;
            r.w.boxes = {road()};
            for (int i = 0; i < 2000; i++) {  // (its inner edge 0.05 to 0.09 m outside)
                const float a = i * 6.2832f / 2000, rr = 30.5f + 0.05f + 0.1414f, x = rr * std::sin(a), y = hand * (30 - rr * std::cos(a));
                r.w.boxes.push_back({{x - 0.1f, y - 0.1f, -1}, {x + 0.1f, y + 0.1f, 8}});
            }
            bool whole = true;
            for (int i = 0; i < 45 * 8; i++) {
                const float a = i / 45.f * 20 / 30;
                r.at = {30 * std::sin(a), hand * (30 - 30 * std::cos(a)), 0};
                r.g.place = {-5.5f * std::cos(a), -hand * 5.5f * std::sin(a), 1.6f}, r.g.right = {hand * std::sin(a), -std::cos(a), 0};
                r.frame(1 / 45.f);
                whole = whole && r.fit.whole();
            }
            nexts = r.scout.tally().nexts;
            return whole && r.scout.tally().early == 0 && r.scout.tally().map == 0;
        };
        uint32_t left = 0, right = 0;
        const bool l = fine(1, left), rgt = fine(-1, right);
        CHECK(l && rgt && left > 150 && right > 150, "a bend at 72 km/h with a fine rail 0.05 m outside the camera's way: never met, to the left or to the right (the way ahead on %u and %u looks)",
              left, right);
        // and to the hand's width: a peg 0.08 m wide stands 0.1 m past where the camera's end will be, in line
        // with the top. The way ahead ends on it
        // (ROUND: the bend's radius, SPEED: metres a second)
        const auto peg = [](float hand, float round = 30, float speed = 20) {
            Looks k;
            k.sizes.thin = 0, k.sizes.clear = 0;
            k.w.boxes = {road()};
            const auto car = [hand, round](float a) { return Vec{round * std::sin(a), hand * (round - round * std::cos(a)), 0}; };
            const auto arm = [hand](float a) { return Vec{-5.5f * std::cos(a), -hand * 5.5f * std::sin(a), 1.6f}; };
            for (int i = 0; i < 80; i++) {
                const float a = 0.025f * i * speed / round;
                k.at = car(a), k.g.place = arm(a), k.g.right = {hand * std::sin(a), -std::cos(a), 0};
                if (i == 79) {
                    const Vec then = car(a + 0.1f * speed / round) + arm(a + 0.1f * speed / round), from = k.at + k.g.top;
                    const Vec to = {then.x - from.x, then.y - from.y, 0};
                    const Vec at = then + to * (0.1f / length(to));
                    k.w.boxes.push_back({{at.x - 0.04f, at.y - 0.04f, -1}, {at.x + 0.04f, at.y + 0.04f, 8}});
                }
                k.look();
            }
            return k.scout.tally().map == 0 ? k.scout.room().arm : -1.f;
        };
        const float pl = peg(1), pr = peg(-1);
        CHECK(pl > 0.93f && pl < 0.97f && std::fabs(pr - pl) < 0.002f, "a peg 0.1 m past where its end will be in the bend: the way ahead ends on it (%.3f of the arm, %.3f to the right)",
              double(pl), double(pr));
        // a hairpin, 8 m round at 58 km/h: his way bends at 2 radians a second
        const float tight = peg(1, 8, 16);
        CHECK(tight > 0.9f && tight < 0.99f, "the same in a hairpin, where his way bends at 2 radians a second: %.3f of the arm", double(tight));
        float moved = 0;
        const bool clear = lap(30.5f + 0.75f, moved);  // (the camera's end goes round 30.5 m from there)
        CHECK(clear, "a bend at 72 km/h with a rail 0.75 m outside the camera's way: it never moves for it (%.2f m)", double(moved));
        lap(30.5f + 0.25f, moved);  // (the ring's boxes face up to 45 degrees off the bend's middle: a rough rail)
        CHECK(moved > 0.1f && moved < 0.25f, "with a rough rail 0.25 m outside its way it is moved %.2f m off it at the most (a camera that stands there: 0.2)", double(moved));
    }
    {
        // the rule's place leaps for one look (another view) with a wall on that side: no swing, so nothing to look
        // ahead for
        Looks k;
        k.w.boxes = {road(), {{-40, 1.6f, -1}, {40, 5, 30}}};
        for (int i = 0; i < 8; i++) k.look();
        k.g.place.y = 0.6f;  // 0.6 m to its left in one look: 24 m/s if it were a swing. The wall is 1 m further
        float least = 1;
        for (int i = 0; i < 8; i++) least = std::min(least, k.look().arm);
        CHECK(least == 1 && k.scout.tally().nexts == 0, "a leap of the camera's place toward a wall 1 m off: not taken for a swing (%.2f of the arm)", double(least));
        k.g.place.y = 1.2f;  // and again, with the wall 0.4 m further
        for (int i = 0; i < 8; i++) least = std::min(least, k.look().arm);
        CHECK(least == 1 && k.scout.tally().nexts == 0, "nor is the next leap, a moment later (%.2f of the arm)", double(least));
    }
    {
        // the same leap at 216 km/h, the wall 0.6 m further: across his way a leap is a leap however fast he goes
        Looks k;
        k.w.boxes = {road(), {{-5000, 1.2f, -1}, {5000, 5, 30}}};
        for (int i = 0; i < 20; i++) k.at.x += 1.5f, k.look();
        k.g.place.y = 0.6f;
        float least = 1;
        for (int i = 0; i < 8; i++) k.at.x += 1.5f, least = std::min(least, k.look().arm);
        CHECK(least == 1, "the same leap at 216 km/h, a wall 0.6 m further: not taken for a swing (%.2f of the arm)", double(least));
        // and along his way: the game puts him 30 m back on the road in one look, with a wall 1.5 m behind the
        // camera there. He isn't taken to back up at it
        Looks back;
        back.w.boxes = {road(), {{-500, -50, -1}, {-27, 50, 30}}};
        for (int i = 0; i < 20; i++) back.at.x += 0.5f, back.look();
        back.at.x = -20;
        least = 1;
        for (int i = 0; i < 4; i++) least = std::min(least, back.look().arm);
        CHECK(least == 1, "put 30 m back along his way in one look, a wall 1.5 m behind the camera there: not taken for backing up (%.2f of the arm)", double(least));
    }
    {
        // a view with no arm (the camera where the arm would begin), a wall 0.3 m beside it: moved off it as any
        Looks k;
        k.g.place = k.g.top;
        k.w.boxes = {road(), {{-40, 0.3f, -1}, {40, 5, 30}}};
        for (int i = 0; i < 8; i++) k.look();
        CHECK(std::fabs(k.scout.room().push.y + 0.15f) < 0.001f && k.scout.room().arm == 1, "a view with no arm, a wall 0.3 m beside it: moved %.2f m off it", double(-k.scout.room().push.y));
    }
    {
        // he drives off a ledge 1.8 m high at 18 km/h and comes down at 5 m/s. The camera, still over the upper
        // ground, comes down on it: felt on every look, and before it is there
        const auto drop = [](float lead, float& arm) {
            Run r;
            r.sizes.lead = lead;
            r.w.boxes = {{{-500, -500, -5}, {0, 500, -0.5f}}, {{0, -500, -5}, {500, 500, -2.3f}}};
            r.at.x = -4;
            float least = 100;
            arm = 1;
            for (int i = 0; i < 45 * 2; i++) {
                if (r.at.x < 3.5f) r.at.x += 5 / 45.f;
                if (r.at.x > 1 && r.at.z > -1.8f) r.at.z -= 5 / 45.f;
                least = std::min(least, r.at.z + r.frame(1 / 45.f).z + 0.5f), arm = std::min(arm, r.fit.arm());
            }
            return least;
        };
        float arm = 0, in = 0;
        const float a = drop(0.1f, arm), blind = drop(0, in);
        CHECK(a > 0.4f && blind < a - 0.1f, "coming down on the ground at 5 m/s: the camera is never nearer to it than %.2f m (%.2f without the look ahead)",
              double(a), double(blind));
        CHECK(arm == 1, "and it isn't brought in for that: its fall ends 0.2 m over the ground, and a way that went on down would end in it");
    }
    {
        // down a hill of 1 in 10 at 72 km/h, the camera 0.3 m over the ground: the ground under where it will be
        // is as much lower as the camera is by then. Moved up by what a camera that stands there is
        Looks k, still;
        for (Looks* x : {&k, &still}) {
            x->w.boxes.clear();
            for (int i = -40; i < 200; i++) x->w.boxes.push_back({{i * 0.5f, -50, -9}, {i * 0.5f + 0.5f, 50, -0.5f - 0.05f * i}});
            x->g.place.z = 0.35f;
        }
        for (int i = 0; i <= 60; i++) k.at = {0.25f + 0.5f * i, 0, -0.05f * i}, k.look();
        still.at = k.at;
        for (int i = 0; i < 8; i++) still.look();
        const float up = k.scout.room().push.z, stands = still.scout.room().push.z;
        CHECK(std::fabs(stands - 0.15f) < 0.005f && std::fabs(up - stands) < 0.005f, "down a hill at 72 km/h, 0.3 m over the ground: moved up %.3f m, as one that stands (%.3f)",
              double(up), double(stands));
    }
    {
        // rising off the ground it is let go of: at 1.2 m/s, looking 0.4 s ahead, the camera is 0.48 m higher by then
        Looks k, still;
        k.sizes.lead = still.sizes.lead = 0.4f;
        for (Looks* x : {&k, &still}) x->w.boxes = {road()};
        k.g.place.z = -0.45f;  // 0.05 m over the road
        for (int i = 0; i < 12; i++) k.g.place.z += 0.03f, k.look();
        still.g.place.z = k.g.place.z;  // 0.41 m over it
        for (int i = 0; i < 12; i++) still.look();
        CHECK(k.scout.room().push.z == 0 && still.scout.room().push.z > 0.03f, "rising off the ground 0.41 m under it: let go of (a camera that stands there is moved up %.2f m)",
              double(still.scout.room().push.z));
        // and the side it leaves isn't looked at at all: in the open, a ray less on every fourth look
        const auto open = [](float lead) {
            Looks x;
            x.sizes.lead = lead;
            x.w.boxes = {{{-500, -500, -900}, {500, 500, -50}}};
            for (int i = 0; i < 24; i++) x.g.place.z += 0.03f, x.look();
            return x.w.rays;
        };
        const int left = open(0.4f), looked = open(0);
        CHECK(left < looked && left > looked - 7, "rising in the open, the side under it isn't looked at: %d rays for %d", left, looked);
        // it was being moved up for the ground when it began to be looked ahead for: let go of at once
        Looks late;
        late.sizes.lead = 0;
        late.w.boxes = {road()};
        late.g.place.z = -0.45f;
        for (int i = 0; i < 12; i++) late.g.place.z += 0.03f, late.look();
        const float held = late.scout.room().push.z;
        late.sizes.lead = 0.4f, late.g.place.z += 0.03f, late.look();
        CHECK(held > 0.03f && late.scout.room().push.z == 0, "moved up %.2f m for the ground under it, then taken to rise away from it: let go of on that look", double(held));
    }
    {
        // falling at 108 km/h it would be 3 m lower by then: nothing is taken to be more than 2 m nearer than it is.
        // And the side it falls or rises to is looked at on every look
        const auto fall = [](float speed, float ground, float& rays) {
            Looks k;
            k.w.boxes = {{{-500, -500, -900}, {500, 500, ground}}, {{-500, 0.6f, -900}, {500, 5, 900}}};  // (and a wall 0.6 m beside it)
            for (int i = 0; i < 40; i++) k.at.z -= speed * 0.025f, k.w.boxes[0].hi.z -= speed * 0.025f, k.look();  // (the ground stays as far under it)
            rays = k.w.rays / 40.f;
            return k.scout.room().push.y == 0 ? k.scout.room().push.z : -1.f;  // (beside it nothing is other than standing)
        };
        float fast = 0, slow = 0, up = 0, other = 0;  // (falling fast the side over it isn't looked at: a ray less on every fourth look)
        const float past = fall(30, 1.6f - 2.6f, fast), met = fall(30, 1.6f - 2.3f, other), creep = fall(1, 1.6f - 2.3f, slow), rise = fall(-4, 1.6f - 2.3f, up);
        CHECK(past == 0 && std::fabs(met - 0.15f) < 0.01f && creep == 0 && rise == 0, "falling at 108 km/h: ground 2.6 m under the camera isn't met, 2.3 m under it is (moved up %.2f m)",
              double(met));
        CHECK(fast > 2.6f && up > 2.8f && slow < 2.3f, "falling or rising fast, that side is looked at on every look: %.2f and %.2f rays a look (%.2f at 1 m/s)", double(fast),
              double(up), double(slow));
    }
    {
        // driving past parked things with the camera at rest behind him: they aren't coming nearer. Nothing is looked
        // at that wasn't before, and the camera never moves. Held 2 m out it never moves either: the side it goes
        // to is felt on every look there, along the way it goes
        const auto pass = [](float lead, float out, int& rays) {
            Run r;
            r.sizes.lead = lead;
            r.w.boxes = {road()};
            for (int i = 0; i < 80; i++)  // 3 m long, 1.5 m apart, 0.7 to 1.3 m off the camera's line
                r.w.boxes.push_back({{-20 + i * 4.5f, out + 0.7f + 0.2f * (i % 4), -1}, {-17 + i * 4.5f, out + 3, 1 + 0.5f * (i % 3)}});
            const float l = std::sqrt(5.5f * 5.5f + out * out);
            r.g.place = {-5.5f, out, 1.6f}, r.g.right = {-out / l, -5.5f / l, 0};
            bool whole = true;
            for (int i = 0; i < 45 * 10; i++) {
                r.at.x += 30 / 45.f;
                r.frame(1 / 45.f);
                whole = whole && r.fit.whole();
            }
            rays = r.w.rays;
            return whole;
        };
        int a = 0, b = 0, c = 0;
        const bool behind = pass(0.1f, 0, a), swung = pass(0.1f, 2, c);
        CHECK(behind && swung, "108 km/h past parked things 0.7 m off the camera's line: it never moves, behind him or held 2 m out");
        CHECK(pass(0, 0, b) && a == b && c < a * 3 / 2, "behind him not a ray more is cast than without the look ahead (%d), held out one more on most looks (%d)", a, c);
    }
    {
        // the same with the things in steps toward the camera's line, so that the arm, held 4 m out, would meet each a
        // little nearer than the last: nothing is coming nearer, and what is past the arm's way isn't met
        const auto stairs = [](float first, float step, float& least, uint32_t& met) {
            Run r;
            r.w.boxes = {road()};
            for (int i = 0; i < 300; i++) r.w.boxes.push_back({{20 + i * 1.4f, first - step * (i % 4), -1}, {21.4f + i * 1.4f, 9, 30}});
            const float l = std::sqrt(5.5f * 5.5f + 16);
            r.g.place = {-5.5f, 4, 1.6f}, r.g.right = {-4 / l, -5.5f / l, 0};
            least = 1;
            for (int i = 0; i < 45 * 10; i++) {
                r.at.x += 30 / 45.f;
                r.frame(1 / 45.f);
                least = std::min(least, r.scout.room().arm);
            }
            met = r.scout.tally().map;
        };
        float least = 0;
        uint32_t met = 0;
        stairs(4.75f, 0.115f, least, met);  // (0.4 to 0.75 m past the arm's end)
        CHECK(least == 1 && met == 0, "steps of things just past the arm's end, at 108 km/h: not met, not come in for");
        stairs(4.19f, 0.06f, least, met);   // (within the 0.35 m it keeps off things: the last of them 0.02 m past the end)
        const float want = (6.8007f + 0.01f / 0.5882f - 0.35f) / 6.8007f;
        CHECK(std::fabs(least - want) < 0.008f, "steps that reach into the arm's way: come in for as they stand, %.3f of the arm (%.3f), and no further", double(least),
              double(want));
    }
    {
        // lamp posts that the camera goes by 0.3 m off its side: they don't count there either. A wall's end does
        const auto by = [](float speed, float thin, float width) {
            Run r;
            r.sizes.thin = thin;
            r.w.boxes = {road()};
            for (int i = 0; i < 40; i++) r.w.boxes.push_back({{10 + i * 3.7f, 0.3f, -1}, {10 + i * 3.7f + width, 0.6f, 8}});
            float most = 0;
            for (int i = 0; i < int(45 * 160 / speed); i++) {
                r.at.x += speed / 45;
                most = std::max(most, std::fabs(r.frame(1 / 45.f).y));
            }
            return most;
        };
        CHECK(by(20, 0.6f, 0.3f) == 0 && by(3, 0.6f, 0.3f) == 0, "lamp posts 0.3 m beside the camera's way, at 72 and at 11 km/h: it never moves for one");
        const float all = by(3, 0, 0.3f), wall = by(3, 0.6f, 2.5f);
        CHECK(all > 0.05f, "(told that nothing is a post, it does: %.2f m)", double(all));
        CHECK(wall > 0.05f, "the end of a wall 0.3 m beside it is no post: the camera moves off (%.2f m)", double(wall));
    }
    {
        // beside the camera nothing is looked at ahead of time: at 72 km/h a wall that begins 1 m on, 0.2 m to its
        // left, isn't felt yet
        Looks k;
        k.w.boxes = {road(), {{20, 0.2f, -1}, {900, 5, 30}}};
        k.at.x = 4.25f;
        for (int i = 0; i < 40; i++) k.at.x += 0.5f, k.look();  // (the camera is 5.5 m behind him: at x = 18.75)
        const float before = k.scout.room().push.y;
        for (int i = 0; i < 8; i++) k.at.x += 0.5f, k.look();
        CHECK(before == 0 && k.scout.room().push.y < -0.2f, "a wall that begins 1.25 m on, beside the camera's way: not felt yet. Beside it: moved %.2f m off",
              double(-k.scout.room().push.y));
    }
    {
        // a wall that begins beside the camera as he drives: felt on every look from then on, not on every fourth
        Run r;
        r.w.boxes = {road(), {{20, 0.2f, -1}, {900, 5, 30}}};  // 0.2 m to the camera's left, from x = 20 on
        uint32_t looks = 0;
        int rays = 0;
        Vec p;
        for (int i = 0; i < 45 * 4; i++) {
            r.at.x += 10 / 45.f;
            if (i == 45 * 3) looks = r.scout.tally().looks, rays = r.w.rays;  // (beside it for 0.4 s by then)
            p = r.frame(1 / 45.f);
        }
        const float each = float(r.w.rays - rays) / float(r.scout.tally().looks - looks);
        CHECK(each > 2.7f && each < 3.1f && std::fabs(p.y + 0.25f) < 0.01f,
              "a wall beside the camera: %.2f rays a look (its side on every one, and asked once whether it is a post), and 0.45 m off it", double(each));
    }

    // ---- numbers the mod says while the game runs, so that the camera can be tuned without starting it again ----
    {
        Tune t(Sizes{0.35f, 0.45f, 0.6f});
        CHECK(t.plain() && t.sizes().skin == 0.35f && t.sizes().clear == 0.45f && t.sizes().thin == 0.6f && t.sizes().lead == 0.1f &&
              t.pace().in == kIn && t.pace().out == kOut && t.pace().hold == kHold && t.kinds() == -1,
              "nothing said: every number as built, and every kind of thing is met");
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
        Said ahead;
        ahead.lead = 0.2f;
        const bool took = t.set(ahead) && !t.plain() && t.sizes().lead == 0.2f;
        ahead.lead = 5;
        t.set(ahead);
        const bool held = t.sizes().lead == 0.4f;
        ahead.lead = -1;
        t.set(ahead);
        CHECK(took && held && t.sizes().lead == 0 && t.set(Said()) && t.sizes().lead == 0.1f,
              "how far it looks ahead can be said as well: taken, held to 0.4 s, 0 for none, and as built again");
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
