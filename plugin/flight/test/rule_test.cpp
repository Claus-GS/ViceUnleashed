// Tests the air camera's rule (airfx.h) with no game: made-up cameras stand in for the game's, near and far, flat and
// steep, following the aircraft's nose and bank or not, and an aircraft is flown past them.
//   g++ -std=c++17 plugin/test/rule_test.cpp -o build/rule_test && build/rule_test
#include <cstdio>
#include <functional>
#include <vector>

#include "../airfx.h"

using namespace airfx;

static int g_failed, g_passed;
#define CHECK(c, ...)                                              \
    do {                                                           \
        const bool ok_ = (c);                                      \
        (ok_ ? g_passed : g_failed)++;                             \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__);      \
        if (!ok_) printf(" (line %d)", __LINE__);                 \
        printf("\n");                                              \
    } while (0)

// (roll: left side down +)
static Axes axes(float yaw, float pitch, float roll) {
    Axes a;
    a.forward = {std::cos(yaw) * std::cos(pitch), std::sin(yaw) * std::cos(pitch), std::sin(pitch)};
    const Vec r{std::sin(yaw), -std::cos(yaw), 0}, u = cross(r, a.forward);
    a.right = r * std::cos(roll) + u * std::sin(roll), a.up = u * std::cos(roll) - r * std::sin(roll);
    return a;
}

// The game's camera as it isn't known: distance, height over the aircraft, resting pitch, how much of the nose's pitch
// and of the bank it follows, whether its rig rolls with it, and its lag.
struct Stock {
    float dist = 10, height = 1.5f, rest = -5 * kDeg, nose = 0, bank = 0, lag = 0.25f;
    bool rig = true;
    float pitch = 0, roll = 0, yaw = 0;
    bool begun = false;
    Frame see(float yawB, float pitchB, float rollB, float lookUp, float lookSide, float dt) {
        const float a = begun ? share(dt, lag) : 1.f;
        begun = true;
        pitch += (rest + nose * pitchB - pitch) * a, roll += (bank * rollB - roll) * a;
        yaw += wrap(yawB - yaw) * a;
        const Axes c = axes(yaw + lookSide, pitch + lookUp, roll), level = axes(yaw + lookSide, pitch + lookUp, 0);
        Frame f;
        f.right = c.right, f.forward = c.forward, f.up = c.up, f.lens = 49.6f;
        f.to = c.forward * dist - (rig ? c.up : level.up) * height;
        const Axes b = axes(yawB, pitchB, rollB);
        f.aRight = b.right, f.aForward = b.forward;
        return f;
    }
};

struct Flying {  // the aircraft and the player at one moment
    float speed = 45, climb = 0, yaw = 0, pitch = 0, bank = 0, height = 200, lookUp = 0, lookSide = 0;
    bool looking = false, wanted = true;
};
struct Seen {
    float t;
    Picture game, ours;
    Shot shot;
    float weight, low, fast;
};
static std::vector<Seen> fly(Stock stock, const Settings& s, float seconds, const std::function<Flying(float)>& at,
                             float fps = 60, Rule* keep = nullptr) {
    Rule own, &rule = keep ? *keep : own;
    std::vector<Seen> seen;
    const float dt = 1 / fps;
    for (int i = 0; i * dt < seconds; i++) {
        const float t = i * dt;
        const Flying a = at(t);
        Frame f = stock.see(a.yaw, a.pitch, a.bank, a.lookUp, a.lookSide, dt);
        f.moved = Vec{std::cos(a.yaw) * a.speed, std::sin(a.yaw) * a.speed, a.climb} * dt;
        f.dt = dt, f.height = a.height, f.looking = a.looking, f.wanted = a.wanted;
        const Shot o = rule.step(f, s);
        seen.push_back({t, measure(f.right, f.forward, f.up, f.to), measure(o.right, o.forward, o.up, o.to), o,
                        rule.weight(), rule.low(), rule.fast()});
    }
    return seen;
}
static const Seen& when(const std::vector<Seen>& v, float t) {
    size_t i = 0;
    while (i + 1 < v.size() && v[i].t < t) i++;
    return v[i];
}
static bool near(float a, float b, float by) { return std::fabs(a - b) <= by; }  // (not a number is not near)
static bool axesGood(const Shot& o) {
    return near(dot(o.right, o.right), 1, 1e-3f) && near(dot(o.forward, o.forward), 1, 1e-3f) &&
           near(dot(o.up, o.up), 1, 1e-3f) && near(dot(o.right, o.forward), 0, 1e-3f) &&
           near(dot(cross(o.right, o.forward), o.up), 1, 1e-3f);
}

// Every made-up camera: 64 of them.
static std::vector<Stock> stocks() {
    std::vector<Stock> all;
    for (float d : {8.f, 14.f})
        for (float h : {0.5f, 2.5f})
            for (float rest : {-3 * kDeg, -12 * kDeg})
                for (float nose : {0.f, 1.f})
                    for (float bank : {0.f, 1.f})
                        for (bool rig : {true, false}) {
                            Stock s;
                            s.dist = d, s.height = h, s.rest = rest, s.nose = nose, s.bank = bank, s.rig = rig;
                            all.push_back(s);
                        }
    return all;
}

int main() {
    // ---- a steady cruise ends on the wanted picture, whatever the game's camera does
    {
        float worst = 0, worstDist = 0, worstBank = 0, worstSide = 0;
        bool good = true;
        for (const Stock& s : stocks()) {
            Settings h = helicopter();
            const auto v = fly(s, h, 30, [](float t) {
                Flying a;
                a.speed = 28;
                a.pitch = t < 15 ? -6 * kDeg : -4 * kDeg;
                if (t >= 20) a.bank = -20 * kDeg, a.yaw = 0.2f * (t - 20);  // a turn to the left
                return a;
            });
            const Seen& c = when(v, 14);
            worst = std::max({worst, std::fabs(c.ours.pitch + h.look), std::fabs(c.ours.below - h.below)});
            worstDist = std::max(worstDist, std::fabs(c.ours.dist / c.game.dist - h.back));
            const Seen& b = when(v, 27);
            worstBank = std::max(worstBank, std::fabs(b.ours.roll)), worstSide = std::max(worstSide, std::fabs(b.ours.side));
            for (const Seen& x : v) good = good && axesGood(x.shot);
        }
        CHECK(worst < 0.3f * kDeg, "64 stand-in cameras, a steady cruise: 9 down and 9 below the centre, %.2f off at most",
              worst / kDeg);
        CHECK(worstDist < 0.01f, "and 1.2 times the game's own distance (%.4f off)", worstDist);
        CHECK(worstBank < 0.1f * kDeg, "a banked turn, the game's camera rolling or not: the horizon %.3f degrees off level",
              worstBank / kDeg);
        CHECK(worstSide < 1.f * kDeg, "and the aircraft in the middle, %.2f degrees aside at most", worstSide / kDeg);
        CHECK(good, "the camera's axes stay a camera's on every frame");
    }
    // ---- a plane keeps 60 % of its bank, with the game's camera rolling or not
    for (float follows : {0.f, 1.f}) {
        Stock s;
        s.bank = follows;
        const auto v = fly(s, plane(), 20, [](float) {
            Flying a;
            a.speed = 60, a.bank = 40 * kDeg;
            return a;
        });
        CHECK(near(when(v, 19).ours.roll, 24 * kDeg, 0.2f * kDeg), "a plane banked 40 degrees, the game's roll %s: %.1f kept",
              follows > 0 ? "on" : "off", when(v, 19).ours.roll / kDeg);
    }
    {
        Settings p = plane();
        p.bank = 1;
        Stock s;
        s.bank = 1;
        const auto v = fly(s, p, 10, [](float) {
            Flying a;
            a.bank = 40 * kDeg;
            return a;
        });
        CHECK(near(when(v, 9).ours.roll, 40 * kDeg, 0.1f * kDeg), "the horizon left to the game: its own roll, %.1f",
              when(v, 9).ours.roll / kDeg);
    }
    // ---- a landing, and speed
    {
        const Settings h = helicopter();
        const auto v = fly(Stock(), h, 60, [](float t) {
            Flying a;
            a.height = std::max(2.f, 120 - 4 * t), a.speed = std::max(1.f, 30 - t), a.climb = t < 29 ? -4.f : 0.f;
            return a;
        });
        CHECK(near(when(v, 58).ours.pitch, -20 * kDeg, 0.3f * kDeg) && near(when(v, 58).ours.below, 11 * kDeg, 0.3f * kDeg),
              "a helicopter landing: looks down %.1f, %.1f below the centre", -when(v, 58).ours.pitch / kDeg,
              when(v, 58).ours.below / kDeg);
        float jump = 0;
        for (size_t i = 120; i < v.size(); i++) jump = std::max(jump, std::fabs(v[i].ours.pitch - v[i - 1].ours.pitch) * 60);
        CHECK(jump < 12 * kDeg, "and it comes in slowly: %.1f degrees a second at most", jump / kDeg);
        const auto fast = fly(Stock(), plane(), 30, [](float) {
            Flying a;
            a.speed = 95;
            return a;
        });
        const Seen& f = when(fast, 29);
        CHECK(near(f.ours.dist / f.game.dist, 0.55f * 1.25f, 0.01f) && near(f.shot.lens, 63.6f, 0.05f),
              "a plane at full speed: %.2f times the distance, the lens %.1f", f.ours.dist / f.game.dist, f.shot.lens);
        const auto up = fly(Stock(), plane(), 30, [](float) {
            Flying a;
            a.speed = 60, a.climb = 60 * std::tan(20 * kDeg), a.pitch = 20 * kDeg;
            return a;
        });
        CHECK(near(when(up, 29).ours.pitch, 17 * kDeg, 0.4f * kDeg), "a plane climbing 20 degrees: the view goes %.1f up",
              when(up, 29).ours.pitch / kDeg);
        const auto lift = fly(Stock(), helicopter(), 30, [](float) {
            Flying a;
            a.speed = 0, a.climb = 20;
            return a;
        });
        CHECK(when(lift, 29).ours.pitch > -3 * kDeg && near(when(lift, 29).ours.below, 9 * kDeg, 0.3f * kDeg),
              "a helicopter going straight up keeps the view: %.1f", when(lift, 29).ours.pitch / kDeg);
    }
    // ---- the player's own look goes through, and is let go of gently
    {
        const auto v = fly(Stock(), helicopter(), 40, [](float t) {
            Flying a;
            a.speed = 28;
            const bool look = t >= 20 && t < 24;
            a.looking = look, a.lookUp = look ? -25 * kDeg : 0.f, a.lookSide = look ? 60 * kDeg : 0.f;
            return a;
        });
        const float before = when(v, 19.5f).ours.pitch, held = when(v, 23.9f).ours.pitch;
        CHECK(near(before - held, 25 * kDeg, 0.5f * kDeg), "a look 25 down held 4 s: %.1f of it is there at the end",
              (before - held) / kDeg);
        CHECK(near(when(v, 38).ours.pitch, -9 * kDeg, 0.2f * kDeg), "and the wanted picture is back after it");
        // a look let go of that the game's camera is slow to bring back: ours brings it back, but not at a snatch
        const auto w = fly(Stock(), helicopter(), 40, [](float t) {
            Flying a;
            a.speed = 28, a.looking = t >= 20 && t < 22, a.lookUp = t >= 20 ? -20 * kDeg : 0.f;
            return a;
        });
        float jump = 0;
        for (size_t i = 1; i < w.size(); i++)
            if (w[i].t > 22.1f) jump = std::max(jump, std::fabs(w[i].ours.pitch - w[i - 1].ours.pitch) * 60);
        CHECK(jump < 40 * kDeg && near(when(w, 38).ours.pitch, -9 * kDeg, 0.3f * kDeg),
              "a look the game leaves where it is comes back at %.0f degrees a second at most", jump / kDeg);
        // let go of at any angle it stays for a moment, and sets off back softly; in a hover it stays as long as the game's
        for (const float side : {30.f, 55.f, 65.f, 100.f}) {
            const auto let = [&](float speed) {
                return fly(Stock(), helicopter(), 32, [&](float t) {
                    Flying a;
                    a.speed = speed, a.looking = t >= 20 && t < 22, a.lookSide = t >= 20 ? side * kDeg * smooth(t - 20) : 0.f;
                    return a;
                });
            };
            const auto off = [&](const Seen& x) { return std::fabs(std::atan2(x.shot.forward.y, x.shot.forward.x)) / kDeg; };
            const auto l = let(28), hover = let(1);
            float pull = 0;
            for (size_t i = 22 * 60 + 2; i < l.size(); i++)
                pull = std::max(pull, std::fabs(off(l[i]) - 2 * off(l[i - 1]) + off(l[i - 2])) * 3600);
            CHECK(off(when(l, 23)) > side - 2 && off(when(l, 31)) < 2 && pull < 290 && off(when(hover, 31)) > side - 2,
                  "a look %.0f aside let go of: %.0f a second later, %.1f in the end, %.0f degrees/s2 at most; %.0f in a hover",
                  side, off(when(l, 23)), off(when(l, 31)), pull, off(when(hover, 31)));
        }
        // (looking as the ride begins: the look stays a look)
        const auto x = fly(Stock(), helicopter(), 8, [](float) {
            Flying a;
            a.looking = true, a.lookUp = -30 * kDeg;
            return a;
        });
        CHECK(near(when(x, 7).ours.pitch, when(x, 7).game.pitch, 0.1f * kDeg), "looking round from the first frame: left alone");
        // looking behind: no stick, but the view is off the nose
        const auto b = fly(Stock(), helicopter(), 30, [](float t) {
            Flying a;
            a.speed = 28, a.pitch = -8 * kDeg, a.lookSide = t >= 20 && t < 23 ? kPi : 0.f;
            return a;
        });
        CHECK(near(when(b, 22.9f).ours.pitch, when(b, 19.9f).ours.pitch, 0.5f * kDeg), "looking behind keeps the same tilt");
    }
    // ---- the same at any frame rate
    {
        std::vector<float> at;
        for (float fps : {30.f, 60.f, 144.f}) {
            Stock s;
            s.nose = 1;
            const auto v = fly(s, helicopter(), 12, [](float t) {
                Flying a;
                a.speed = 28, a.pitch = t > 8 ? -14 * kDeg : 0.f;
                return a;
            }, fps);
            at.push_back(when(v, 8.6f).ours.pitch);
        }
        CHECK(near(at[0], at[1], 0.8f * kDeg) && near(at[2], at[1], 0.5f * kDeg),
              "30, 60 and 144 fps in the middle of a quick move: %.2f, %.2f and %.2f", at[0] / kDeg, at[1] / kDeg, at[2] / kDeg);
    }
    // ---- the nose pushed down 14 degrees under a camera that follows it all the way: a dip, soon over
    {
        Stock s;
        s.nose = 1;
        const auto v = fly(s, helicopter(), 14, [](float t) {
            Flying a;
            a.speed = 28, a.pitch = t > 10 ? -14 * kDeg : 0.f;
            return a;
        });
        float dip = 0, over = 0;
        for (const Seen& x : v)
            if (x.t > 10) {
                const float off = std::fabs(x.ours.pitch + 9 * kDeg);
                dip = std::max(dip, off), over += off > 2 * kDeg ? 1 / 60.f : 0;
            }
        CHECK(dip < 5.5f * kDeg && over < 0.9f, "the nose down 14 degrees: the view dips %.1f, over 2 for %.2f s", dip / kDeg, over);
    }
    // ---- coming and going, and an aircraft's own loops
    {
        const auto v = fly(Stock(), helicopter(), 20, [](float t) {
            Flying a;
            a.speed = 28, a.wanted = t < 10;
            return a;
        });
        CHECK(!v[0].shot.changed || near(v[0].ours.pitch, v[0].game.pitch, 0.1f * kDeg), "it begins at the game's own picture");
        CHECK(near(when(v, 9).weight, 1, 1e-4f) && !when(v, 12).shot.changed, "and gives it back when it isn't wanted");
        float jump = 0;
        for (size_t i = 1; i < v.size(); i++) jump = std::max(jump, length(v[i].shot.to - v[i - 1].shot.to));
        CHECK(jump < 0.12f, "with no cut either way: %.3f m in a frame at most", jump);
        Stock s;
        s.nose = 1, s.bank = 1;
        const auto l = fly(s, plane(), 24, [](float t) {  // a loop in eight seconds
            Flying a;
            const float round = t < 10 ? 0.f : std::min((t - 10) / 8, 1.f) * kTurn;
            const Vec nose{std::cos(round), 0, std::sin(round)};
            a.pitch = std::asin(nose.z), a.yaw = nose.x < 0 ? kPi : 0.f, a.bank = nose.x < 0 ? kPi : 0.f;
            a.speed = 60 * std::fabs(nose.x), a.climb = 60 * nose.z;
            return a;
        });
        bool good = true;
        for (const Seen& x : l) good = good && axesGood(x.shot) && std::isfinite(x.shot.to.x) && x.ours.dist < 25;
        CHECK(good, "a loop: a camera on every frame");
        const Seen& top = when(l, 12);  // the nose straight up
        CHECK(length(top.shot.forward - axes(0, 0, 0).forward) >= 0 && top.ours.pitch > 70 * kDeg,
              "and with the nose straight up it looks up with it (%.1f)", top.ours.pitch / kDeg);
    }
    // ---- stunts. The game's camera rides round with the aircraft, a little behind (as in a flight log of 0.1.5), and the
    // view does the same: it turns no faster than the aircraft does, gets no closer, and is level again afterwards.
    {
        const auto stunt = [](const Settings& s, float seconds, float dt, const std::function<Axes(float)>& at, float& fastest,
                              float& closest, float& farOff, Picture& end) {
            Rule rule;
            Axes cam = at(0), was{};
            Vec turning{};
            fastest = 0, closest = 1e9f, farOff = 0;
            bool good = true;
            for (int i = 0; i * dt < seconds; i++) {
                const float t = i * dt;
                const Axes a = at(t);
                Vec lag = turnFrom(cam, a);
                lag = {lag.x * share(dt, 0.08f), lag.y * share(dt, 0.33f), lag.z * share(dt, 0.08f)};
                cam = turnBy(cam, lag);
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300, f.lens = 53;
                f.to = f.forward * 16.3f - f.up * 2.2f;
                f.moved = a.forward * ((55 - 25 * std::max(a.forward.z, 0.f)) * dt);  // (slower going up)
                const Shot o = rule.step(f, s);
                good = good && axesGood(o);
                const Axes now{o.right, o.forward, o.up};
                if (t > 6) {
                    turning = turning + (turnFrom(was, now) * (1 / dt) - turning) * share(dt, 0.03f);
                    fastest = std::max(fastest, length(turning) / kDeg);
                    closest = std::min(closest, dot(o.to, o.forward));
                    farOff = std::max(farOff, length(turnFrom(a, now)) / kDeg);
                }
                was = now, end = measure(o.right, o.forward, o.up, o.to);
            }
            return good;
        };
        const auto eased = [](float t, float from, float over) { return smooth((t - from) / over); };
        const auto wheel = [](float round) {  // in a loop, wings level
            const Vec nose{std::cos(round), 0, std::sin(round)}, side{0, -1, 0};
            return Axes{side, nose, cross(side, nose)};
        };
        float fastest, closest, farOff;
        Picture end;
        for (const bool heli : {false, true}) for (const float dt : {1 / 30.f, 1 / 144.f}) {
            const Settings s = heli ? helicopter() : plane();
            const char* const what = heli ? "a helicopter" : "a plane";
            const float level = -s.fastLook / kDeg;  // (at this speed)
            // (eased from end to end, so the middle of it is half as fast again)
            bool good = stunt(s, 30, dt, [&](float t) { return wheel(2 * kTurn * eased(t, 8, 14)); }, fastest, closest, farOff, end);
            CHECK(good && fastest < 85 && closest > (heli ? 16.2f : 8.8f) && farOff < 38 && near(end.pitch / kDeg, level, 0.5f) &&
                      near(end.roll, 0, 0.5f * kDeg),
                  "%s, two loops at up to 77 degrees a second: the view's %.0f, %.1f m off at the closest, %.0f degrees behind",
                  what, fastest, closest, farOff);
            good = stunt(s, 30, dt, [&](float t) { return axes(0.4f, 0, 2 * kTurn * eased(t, 8, 9)); }, fastest, closest, farOff, end);
            CHECK(good && fastest < 130 && closest > (heli ? 16.2f : 8.8f) && farOff < 65 && near(end.pitch / kDeg, level, 0.5f) &&
                      near(end.roll, 0, 0.5f * kDeg),
                  "%s, two rolls at up to 120: the view's %.0f, %.1f m, %.0f degrees behind", what, fastest, closest, farOff);
            // straight up, held there, turned about on the way, and back down to level
            good = stunt(s, 34, dt, [&](float t) {
                Axes a = wheel(kTurn / 4 * (eased(t, 8, 3) - eased(t, 18, 3)));
                return turnBy(a, Vec{0, 1.2f * eased(t, 12, 3) - 1.2f * eased(t, 21, 3), 0});
            }, fastest, closest, farOff, end);
            CHECK(good && fastest < 85 && closest > (heli ? 16.2f : 8.8f) && farOff < 45 && near(end.pitch / kDeg, level, 0.5f) &&
                      near(end.roll, 0, 0.5f * kDeg),
                  "%s, straight up at 45 and back: the view's %.0f, %.1f m, %.0f degrees behind", what, fastest, closest, farOff);
        }
        // A flip in a helicopter: the game's camera hardly goes with it and is up to 130 degrees behind over the top (as in
        // a flight log). That is no look behind: the view stays behind the aircraft, trails enough to be seen, and isn't
        // thrown to the side. A real look behind, a cut, and one by the stick are still the game's, there and back.
        for (const int look : {0, 1, 2}) {
            Rule rule;
            const float dt = 1 / 60.f;
            float turns = 0, aside = 0, behind = 0, game = 0, there = 0, after = 0;
            Axes was{};
            Vec turning{};
            for (int i = 0; i * dt < 18; i++) {
                const float t = i * dt;
                Axes a = turnBy(wheel(kTurn * eased(t, 8, 6)), Vec{0, 0.15f * eased(t, 8, 3), 0});
                Axes cam = axes(0.9f * (eased(t, 10, 2) - eased(t, 12, 3)), -8 * kDeg, 0.6f * (eased(t, 10, 2) - eased(t, 12, 3)));
                const bool away = look && t > 9.5f && t < 10.5f;
                if (away) cam = turnBy(cam, Vec{0, 0, kPi});
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * 17.f - f.up * 1.5f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300, f.moved = a.forward * (30 * dt);
                f.looking = away && look == 2;
                const Shot o = rule.step(f, helicopter());
                const Axes now{o.right, o.forward, o.up};
                if (t > 6) {
                    turning = turning + (turnFrom(was, now) * (1 / dt) - turning) * share(dt, 0.03f);
                    turns = std::max(turns, length(turning) / kDeg);
                    aside = std::max(aside, std::fabs(std::asin(std::clamp(dot(a.right, o.forward), -1.f, 1.f))) / kDeg);
                    behind = std::max(behind, length(turnFrom(a, now)) / kDeg);
                    game = std::max(game, std::acos(std::clamp(dot(cam.forward, a.forward), -1.f, 1.f)) / kDeg);
                }
                if (t > 10 && t < 10.4f) there = std::max(there, length(turnFrom(cam, now)) / kDeg);
                if (t > 12) after = std::max(after, length(turnFrom(a, now)) / kDeg);
                was = now;
            }
            if (!look)
                CHECK(game > 115 && turns < 125 && aside < 10 && behind > 25 && behind < 55,
                      "a flip with the game's camera %.0f degrees behind: the view turns at %.0f at most, %.0f aside, %.0f behind",
                      game, turns, aside, behind);
            else
                CHECK(there < 3 && after < 55, "a look %s in a flip: the game's view, %.1f off; %.0f behind the aircraft after it",
                      look == 1 ? "behind" : "by the stick", there, after);
        }
        // The mod says when it flies a stunt: the view goes along from its first move, so it never has to catch up. And the
        // aircraft moves in the picture while it turns: up in a backflip, to its own side in a roll, and not far.
        for (const bool heli : {false, true}) for (const bool roll : {false, true}) {
            Rule rule;
            const float dt = 1 / 60.f, over = roll ? 5.f : 7.f;
            float turns = 0, craft = 0, near0 = 1e9f, far0 = 0, low = 9, high = -9, right = 0, zoom = 0;
            Axes was{}, wasA{};
            Vec turning{};
            float dist = 0;
            for (int i = 0; i * dt < 8 + over + 4; i++) {
                const float t = i * dt, by = kTurn * eased(t, 8, over);
                const Axes a = roll ? axes(0.4f, 0, -by) : wheel(by), cam = axes(0, -8 * kDeg, 0);  // (to the right)
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * 18.f - f.up * 2.f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300, f.moved = a.forward * (30 * dt);
                f.stunt = t > 8 && t < 8 + over;
                Settings round = heli ? helicopter() : plane();
                round.stay = 0;
                const Shot o = rule.step(f, round);
                const Axes now{o.right, o.forward, o.up};
                const Picture p = measure(o.right, o.forward, o.up, o.to);
                if (t > 7) {
                    turning = turning + (turnFrom(was, now) * (1 / dt) - turning) * share(dt, 0.03f);
                    turns = std::max(turns, length(turning) / kDeg);
                    craft = std::max(craft, length(turnFrom(wasA, a)) / dt / kDeg);
                    near0 = std::min(near0, p.dist), far0 = std::max(far0, p.dist), zoom = std::max(zoom, std::fabs(p.dist - dist) / dt);
                    low = std::min(low, p.below / kDeg), high = std::max(high, p.below / kDeg), right = std::max(right, p.side / kDeg);
                }
                was = now, wasA = a, dist = p.dist;
            }
            const float rest = (heli ? 9.f : 11.f);
            CHECK(turns < 1.06f * craft && far0 < 1.35f * near0 && zoom < 4 &&
                      (roll ? right > 3 && right < 10 : low < rest - 3 && low > rest - 11),
                  "a %s in a %s: it turns at %.0f, the view at %.0f; %.1f to %.1f m off; %.1f degrees %s in the picture",
                  roll ? "roll" : "flip", heli ? "helicopter" : "plane", craft, turns, near0, far0, roll ? right : rest - low,
                  roll ? "aside" : "up");
        }
        // A stunt seen from behind (s.stay): the view keeps the way it was heading, close to level, and never turns round
        // with the aircraft. A flip that ends turned half round is panned after, slowly; nothing jumps at either end, nor
        // when X is pressed in a dive that the view was already riding along with.
        for (const int kind : {0, 1, 2, 3}) {
            static const char* const what[] = {"a flip", "a roll", "half a flip and half a roll", "a flip out of a steep dive"};
            Rule rule;
            const float dt = 1 / 60.f;
            float turns = 0, pull = 0, tilt = 0, roll = 0, first = 0, hop = 0, moves = 0;
            Axes was{};
            Vec turning{}, to{};
            bool good = true;
            for (int i = 0; i * dt < 24; i++) {
                const float t = i * dt, by = kTurn * eased(t, 8, 5), dive = kind == 3 ? -65 * kDeg * (smooth((t - 4) / 2) - smooth((t - 14) / 2)) : 0;
                Axes a = axes(0, 0, 0);
                if (kind == 0) a = turnBy(a, {by, 0, 0});
                if (kind == 1) a = turnBy(a, {0, by, 0});
                if (kind == 2) a = turnBy(turnBy(a, {kPi * eased(t, 8, 3), 0, 0}), {0, kPi * eased(t, 11, 3), 0});
                if (kind == 3) a = turnBy(axes(0, dive, 0), {by, 0, 0});
                const Axes cam = axes(0, -8 * kDeg, 0);
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * 18.f - f.up * 2.f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300, f.moved = Vec{20 * dt, 0, 0};
                f.stunt = t > 8 && t < 14;
                const Shot o = rule.step(f, helicopter());
                good = good && axesGood(o);
                const Axes now{o.right, o.forward, o.up};
                if (i > 2) {
                    const Vec w = turnFrom(was, now) * (1 / dt);
                    if (t > 7.9f) {
                        turns = std::max(turns, length(w) / kDeg), pull = std::max(pull, length(w - turning) / dt / kDeg);
                        hop = std::max(hop, std::fabs(length(o.to) - length(to)));
                    }
                    if (t > 9) tilt = std::max(tilt, std::fabs(o.forward.z)), roll = std::max(roll, std::fabs(rollOf(o.right, o.forward)) / kDeg);
                    if (t > 7.9f && t < 13) moves = std::max(moves, std::acos(std::clamp(dot(now.up, a.up), -1.f, 1.f)) / kDeg);
                    turning = w;
                }
                was = now, to = o.to;
                first = std::fabs(Rule::yawOff(o.forward, a.forward)) / kDeg;
            }
            CHECK(good && turns < 75 && pull < 700 && hop < 0.15f && moves > 150 && (kind == 3 || tilt < 0.5f) && roll < 20 && first < 2,
                  "%s seen from behind: the view turns at %.0f at most, %.0f a second more in one; leans %.0f; %.2f m in a frame; "
                  "the aircraft is turned %.0f in the picture, and the view behind it again after (%.1f off)",
                  what[kind], turns, pull, roll, hop, moves, first);
        }
        // turned about on the spot faster than the game's camera follows: no look either
        {
            Rule rule;
            const float dt = 1 / 60.f;
            float worst = 0;
            for (int i = 0; i * dt < 14; i++) {
                const float t = i * dt, yaw = 6 * eased(t, 5, 5);
                const Axes a = axes(yaw, 0, 0), cam = axes(6 * eased(t, 6.5f, 5), -8 * kDeg, 0);
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * 17.f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300;
                const Shot o = rule.step(f, helicopter());
                worst = std::max(worst, std::fabs(Rule::yawOff(o.forward, a.forward)) / kDeg);
            }
            CHECK(worst < 15, "a helicopter spun about, the game's camera far behind: the view at most %.0f degrees off", worst);
        }
        // no inertia: once a roll stops dead the view is still at once too, and never went past
        for (const float swing : {0.f, 0.25f, 1.f}) {
            Settings s = plane();
            s.swing = swing, s.look = s.fastLook = 0;
            const float dt = 1 / 60.f, stop = 8 + kPi / 1.75f;  // half a roll at 100 degrees a second
            Rule rule;
            float settled = 0, behind = 0, past = 0;
            for (int i = 0; i * dt < stop + 1.5f; i++) {
                const float t = i * dt;
                const Axes a = axes(0, 0, 1.75f * (std::clamp(t, 8.f, stop) - 8));
                const Axes cam = axes(0, 0, t > 8 ? 0.5f * std::sin(3 * t) : 0);  // (the game's camera swings as it likes)
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * 16.3f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? dt : 0.f, f.height = 300, f.moved = a.forward * (50 * dt);
                const Shot o = rule.step(f, s);
                const Vec off = turnFrom(Axes{o.right, o.forward, o.up}, a);
                if (t <= stop) behind = off.y;
                else past = std::max(past, behind > 0 ? -off.y : off.y);
                if (t > stop && length(off) > 4 * kDeg) settled = t - stop;
            }
            CHECK(settled < (swing == 0 ? 0.5f : swing < 0.5f ? 0.7f : 1.3f) && past < 1 * kDeg,
                  "a roll stopped dead at a swing of %.0f %%: %.0f degrees behind, there after %.2f s, %.1f past it",
                  swing * 100, std::fabs(behind) / kDeg, settled, past / kDeg);
        }
        // fixed to the aircraft: all of its turns at once, the wings level in the picture whatever it does
        for (const bool heli : {false, true}) {
            Settings s = heli ? helicopter() : plane();
            s.fixed = 1, s.look = s.fastLook = 0;
            const auto v = fly(Stock(), s, 20, [](float t) {
                Flying a;
                a.speed = 50, a.bank = t < 6 ? 0.f : 1.2f * std::sin(2 * (t - 6)), a.pitch = t < 6 ? 0.f : 0.5f * std::sin(1.3f * (t - 6));
                return a;
            });
            float worst = 0;
            for (const Seen& x : v) {
                const float at = x.t < 6 ? 0.f : x.t - 6;
                const Axes a = axes(0, x.t < 6 ? 0.f : 0.5f * std::sin(1.3f * at), x.t < 6 ? 0.f : 1.2f * std::sin(2 * at));
                if (x.t > 3) worst = std::max(worst, length(turnFrom(Axes{x.shot.right, x.shot.forward, x.shot.up}, a)));
            }
            CHECK(worst < 7 * kDeg, "%s, the camera fixed: never more than %.1f degrees off it", heli ? "a helicopter" : "a plane",
                  worst / kDeg);
        }
        // the height: locked it is the same in the picture through a climb; loose it rises, and not out of it
        for (const float loose : {0.f, 0.5f, 1.f}) {
            Settings s = helicopter();
            s.loose = loose;
            const auto v = fly(Stock(), s, 24, [](float t) {
                Flying a;
                a.speed = 28, a.climb = t > 10 && t < 14 ? 14.f : 0.f;
                return a;
            });
            float least = 1, jump = 0;
            for (size_t i = 300; i < v.size(); i++)
                least = std::min(least, v[i].ours.below), jump = std::max(jump, std::fabs(v[i].ours.below - v[i - 1].ours.below) * 60);
            const float up = (9 * kDeg - least) / kDeg;
            CHECK((loose == 0 ? up < 0.3f : up > 2 && up < 13) && jump < 70 * kDeg && near(v.back().ours.below, 9 * kDeg, 0.3f * kDeg),
                  "the height %.0f %% loose, a climb at 14 m/s: up by %.1f degrees and back, %.0f a second", loose * 100, up, jump / kDeg);
        }
        // getting in: the player looks aside as the game's camera backs off (this was once taken for a camera fed back in)
        {
            Rule rule;
            for (int i = 0; i < 400; i++) {
                const float d = 19 - 9 * std::exp(-i / 60.f);
                const Axes cam = axes(-95 * kDeg, -14 * kDeg, 0), a = axes(0, 0, 0);
                Frame f;
                f.right = cam.right, f.forward = cam.forward, f.up = cam.up, f.to = f.forward * d - f.up * 0.9f;
                f.aRight = a.right, f.aForward = a.forward, f.dt = i ? 1 / 60.f : 0.f, f.height = 2.5f;
                rule.step(f, helicopter());
            }
            CHECK(!rule.fed(), "getting in from the side, the game's camera backing off: no camera fed back in");
        }
        // a steep turn is no stunt: the horizon stays as it is set
        Stock s;
        s.nose = 1, s.bank = 1;
        const auto v = fly(s, helicopter(), 20, [](float t) {
            Flying a;
            a.speed = 28, a.bank = 55 * kDeg * smooth((t - 8) / 2), a.yaw = std::max(t - 9, 0.f) * 0.3f;
            return a;
        });
        float worst = 0;
        for (const Seen& x : v) worst = std::max(worst, std::fabs(x.ours.roll));
        CHECK(worst < 0.5f * kDeg, "a turn banked 55 degrees: the horizon at most %.2f off level", worst / kDeg);
    }
    // ---- two loops on end, nine seconds each, the game's camera going round behind the aircraft as it does in the game:
    // the wings stay level in the picture and nothing jumps, and after them the wanted picture is back
    {
        Rule rule;
        const float dt = 1 / 120.f;
        const Vec side{0, -1, 0};
        float cam = 0, tilted = 0, jump = 0, was = 0;
        Picture end;
        for (int i = 0; i * dt < 36; i++) {
            const float a = std::clamp((i * dt - 8) / 9, 0.f, 2.f) * kTurn;
            cam += (a - cam) * share(dt, 0.25f);
            const Vec nose{std::cos(a), 0, std::sin(a)};
            Frame f;
            f.right = f.aRight = side, f.aForward = nose, f.forward = {std::cos(cam), 0, std::sin(cam)};
            f.up = cross(f.right, f.forward), f.to = f.forward * 16.3f - f.up * 2.2f, f.lens = 53;
            f.dt = i ? dt : 0.f, f.moved = nose * (40 * dt), f.height = 300;
            const Shot o = rule.step(f, plane());
            const float d = dot(o.to, o.forward);
            tilted = std::max(tilted, std::fabs(std::atan2(dot(side, o.up), dot(side, o.right))));
            if (i * dt > 7) jump = std::max(jump, std::fabs(d - was));
            was = d, end = measure(o.right, o.forward, o.up, o.to);
        }
        CHECK(tilted < 5 * kDeg, "two loops: the wings %.1f degrees off level in the picture at most", tilted / kDeg);
        CHECK(jump < 0.1f, "with the distance steady: %.3f m in a frame at most", jump);
        CHECK(near(end.pitch, 5 * kDeg, 0.5f * kDeg) && near(end.roll, 0, 0.5f * kDeg), "and the wanted picture after them (%.1f up)", end.pitch / kDeg);
    }
    // ---- a take-off isn't a landing: low and slow, but going up
    {
        const auto v = fly(Stock(), helicopter(), 12, [](float) {
            Flying a;
            a.speed = 5, a.climb = 5, a.height = 15;
            return a;
        });
        const auto w = fly(Stock(), helicopter(), 12, [](float) {
            Flying a;
            a.speed = 5, a.climb = -2, a.height = 10;
            return a;
        });
        CHECK(v.back().ours.pitch > -11 * kDeg && w.back().ours.pitch < -19 * kDeg,
              "low and slow it looks %.1f down going up, %.1f coming down", -v.back().ours.pitch / kDeg, -w.back().ours.pitch / kDeg);
    }
    // ---- a hard pull in a stunt shakes the view, in its place and not in steps
    {
        const auto fly2 = [&](float load) {
            Rule r;
            std::vector<Shot> v;
            for (int i = 0; i < 600; i++) {
                Frame f;
                f.forward = {0, 1, 0}, f.right = {1, 0, 0}, f.up = {0, 0, 1}, f.to = {0, 12, -1};
                f.aRight = {1, 0, 0}, f.aForward = {0, 1, 0}, f.moved = {0, 0.3f, 0}, f.dt = 1 / 60.f, f.height = 100;
                f.load = i >= 300 && i < 420 ? load : 0;
                v.push_back(r.step(f, helicopter()));
            }
            return v;
        };
        const auto a = fly2(0), b = fly2(1);
        float before = 0, most = 0, after = 0, step = 0, was = 0;
        bool good = true;
        for (size_t i = 0; i < a.size(); i++) {
            const Vec by = b[i].forward - a[i].forward;
            const float off = length(by) / kDeg, up = by.z / kDeg;
            (i < 300 ? before : i < 450 ? most : after) = std::max(i < 300 ? before : i < 450 ? most : after, off);
            step = std::max(step, std::fabs(up - was)), was = up;
            good = good && axesGood(b[i]) && length(a[i].to - b[i].to) < 1e-4f;
        }
        CHECK(before == 0 && most > 0.3f && most < 0.7f && after < 0.01f && good && step < 0.5f,
              "a hard pull shakes the view by %.2f degrees at most, in its place, %.2f in a frame", most, step);
    }
    // ---- the tremble at speed
    {
        const auto fastest = [](float) {
            Flying a;
            a.speed = 120;
            return a;
        };
        Settings still = plane(), on = plane();
        on.shake = 1;
        const auto a = fly(Stock(), still, 20, fastest), b = fly(Stock(), on, 20, fastest);
        float most = 0, sum = 0;
        bool good = true, place = true;
        for (size_t i = a.size() / 2; i < a.size(); i++) {
            const float by = length(a[i].shot.forward - b[i].shot.forward) / kDeg;
            most = std::max(most, by), sum += by;
            good = good && axesGood(b[i].shot);
            place = place && length(a[i].shot.to - b[i].shot.to) < 1e-4f;
        }
        CHECK(most > 0.1f && most < 0.35f && good && place, "flat out the view trembles by %.2f degrees at most, in its place", most);
        const auto c = fly(Stock(), on, 20, [](float) { return Flying(); });
        const auto d = fly(Stock(), still, 20, [](float) { return Flying(); });
        CHECK(length(c.back().shot.forward - d.back().shot.forward) < 1e-3f, "and not at a cruise");
    }
    // ---- walls, the ground, a pause
    {
        Stock s;
        Rule rule;
        fly(s, helicopter(), 10, [](float) { return Flying(); }, 60, &rule);
        s.begun = false, s.dist = 3;  // a wall behind: the game's camera pulled in
        const auto v = fly(s, helicopter(), 1.5f, [](float) { return Flying(); }, 60, &rule);
        float most = 0;
        for (size_t i = 1; i < v.size(); i++) most = std::max(most, std::fabs(v[i].ours.dist - v[i - 1].ours.dist));
        CHECK(most < 1.8f, "and it goes there over a few frames, %.2f m in one at most (it was all of it)", most);
        CHECK(v.back().ours.dist < 3.35f, "the game's camera pulled in to 3 m: ours is at %.2f", v.back().ours.dist);
        // the game's camera closing in: a plane's own never goes out for it
        {
            Rule near1;
            Stock st;
            st.dist = 17;
            const auto at = [](float) { Flying a; a.speed = 60; return a; };
            fly(st, plane(), 10, at, 60, &near1);
            float out = 0, one = 0, was = 0;
            for (int i = 0; i < 40; i++) {
                st.dist = std::max(6.f, 17 - 0.6f * i);
                const float d = fly(st, plane(), 0.016f, at, 60, &near1).back().ours.dist;
                if (i) out = std::max(out, d - was), one = std::max(one, was - d);
                was = d;
            }
            CHECK(out < 0.1f && one < 0.6f, "the game's camera closing in from 17 m to 6: a plane's goes out by %.2f m in a frame at most, in by %.2f", out, one);
        }
        // over the edge of a roof, climbing: the camera is lifted over it, not put there
        {
            const auto e = fly(Stock(), plane(), 12, [](float t) {
                Flying a;
                a.speed = 40, a.climb = 10, a.pitch = 14 * kDeg, a.height = t > 8 && t < 8.7f ? 1.3f : 60;
                return a;
            });
            float step = 0;
            for (size_t i = 120; i < e.size(); i++) step = std::max(step, length(e[i].shot.to - e[i - 1].shot.to));
            CHECK(step < 0.12f, "over the edge of a roof the camera moves by %.2f m in a frame at most", step);
        }
        const auto g = fly(Stock(), plane(), 12, [](float) {
            Flying a;
            a.speed = 60, a.climb = 60 * std::tan(28 * kDeg), a.height = 3;
            return a;
        });
        CHECK(3 - g.back().shot.to.z >= 1.19f || g.back().shot.to.z <= g.back().ours.dist, "never under the ground");
        Rule r;
        Stock t;
        fly(t, helicopter(), 5, [](float) { return Flying(); }, 60, &r);
        Frame f = t.see(0, 0, 0, 0, 0, 0);
        f.dt = 0, f.height = 200;
        const Shot one = r.step(f, helicopter()), two = r.step(f, helicopter());
        CHECK(length(one.to - two.to) < 1e-4f && one.changed, "paused, the picture stands still");
    }
    // ---- a game that took the camera back in as its own would run away: seen, and said
    {
        Rule rule;
        Stock s;
        Frame f = s.see(0, 0, 0, 0, 0, 1 / 60.f);
        f.dt = 1 / 60.f, f.height = 200, f.moved = {0.5f, 0, 0};
        int n = 0;
        for (; n < 600 && !rule.fed(); n++) {
            const Shot o = rule.step(f, helicopter());
            f.right = o.right, f.forward = o.forward, f.up = o.up, f.to = o.to, f.lens = o.lens;
        }
        CHECK(rule.fed() && length(f.to) < 60, "fed its own camera it says so after %d frames, %.0f m away", n, length(f.to));
        Rule fine;
        fly(Stock(), plane(), 60, [](float t) {
            Flying a;
            a.speed = 50 + 40 * std::sin(t), a.yaw = 0.8f * t, a.bank = 0.7f * std::sin(2 * t), a.pitch = 0.3f * std::sin(t);
            return a;
        }, 60, &fine);
        CHECK(!fine.fed() && !fine.lensFed(), "and a minute of hard flying isn't taken for that");
    }
    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed ? 1 : 0;
}
