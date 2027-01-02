// The plugin's own side without a game: the wheel's angle as the game gives it, and the driver's body as the game poses
// it, go through the detours' own functions. g++ -I plugin/steer/test -I plugin plugin/steer/test/steer_test.cpp
#include <windows.h>
ULONGLONG g_testNow = 1000000;
int g_testSlept;
bool g_testFull, g_testLocked;
#include "../ViceSteer.cpp"
#include "man.h"

#include <string>

static int g_bad, g_n;
#define CHECK(c, ...) do { g_n++; if (!(c)) { g_bad++; printf("FAIL %s:%d ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static std::string g_log;
static void say(const char* mode) { onState("", mode, nullptr); }

// The skeleton object round a Man's bones, and how big the game draws him
constexpr float kDrawn = 0.942f;
struct Body {
    Man man;
    std::vector<uint8_t> skel = std::vector<uint8_t>(0x1E0), data = std::vector<uint8_t>(0x80);
    std::vector<int16_t> parents;
    std::vector<uint8_t> game;
    template <class T> static void put(std::vector<uint8_t>& v, size_t off, T x) { memcpy(v.data() + off, &x, sizeof(x)); }
    Body() {
        for (int p : man.parent) parents.push_back(int16_t(p));
        game = man.mem;
        const int n = int(man.parent.size());
        put(skel, kBuffer, man.mem.data()), put(skel, kData, data.data()), put(data, kParents, parents.data());
        put(skel, kBody, n), put(skel, kAll, n), put(skel, kActive, n);
        for (int k = 0; k < 2; k++) for (int i = 0; i < 3; i++) g_arms[k][i] = man.arm[k][i + 1];
        // (the wheel is measured in the world, where he is smaller than his skeleton)
        static int count;
        g_wheel = man.w, g_wheel.middle = man.w.middle * kDrawn, g_wheelKnown = ++count, g_size = kDrawn;
    }
    Vec hand(int k) { return Bones::read(man.bones().object(man.arm[k][3])).t; }
    // How far from the rim's middle line the hand holds, and where round it
    Vec holds(int k) {
        const Place h = Bones::read(man.bones().object(man.arm[k][3]));
        return h.t + turn(h.q, g_driver.arm[k].through(g_said.tune.of(kDrawn)));
    }
    float off(int k) { return std::hypot(man.w.out(holds(k)) - man.ring().radius, man.w.before(holds(k))); }
    void pose(bool anew = true) {
        if (anew) memcpy(man.mem.data(), game.data(), game.size());
        driverPosed(skel.data()), hideArms(skel.data());
    }
};

// A frame of MS: what was noted as "the last time" goes that far into the past
static void frame(double ms) {
    g_testNow += ULONGLONG(ms);
    g_rimWas -= ms / 1000, g_driver.when = g_driver.when < 0 ? -1 : g_driver.when - ms / 1000;
    if (g_turned.when >= 0) g_turned.when -= ms / 1000;
}

static uint64_t g_ret[2];
int main() {
    pInit = [](uint64_t) {}, pPush = [](uint64_t) {};
    pCall = []() -> uint64_t* { const float f[4] = {3, 12, 0, 0}; memcpy(g_ret, f, 16); return g_ret; };
    Vec goes;
    CHECK(motionOf({1, 1}, goes) && goes.x == 3 && goes.y == 12, "the car's own speed");
    pLog = [](const char* s) { g_log += s, g_log += "\n"; };
    pEmit = [](const char*, const char*) -> BOOL { return 1; };
    static int car, other;
    // (this man's rim is 0.185 of his skeleton's metres wide)
    const char* const on = "{\"on\":1,\"hands\":1,\"lock\":900,\"radius\":0.17427,\"both\":0}";
    // the wheel
    CHECK(wheelAngle(&car, 1) == 1, "nobody drives: the game's");
    g_car = &car;
    CHECK(wheelAngle(&car, 1) == 1, "the mod hasn't said a word: the game's");
    say(on);
    CHECK(std::fabs(g_said.tune.lock / kDeg - 450) < 0.01f, "900 from lock to lock");
    CHECK(wheelAngle(&other, 1) == 1, "another car's wheel is its own");
    float a = 0;
    for (int i = 0; i < 180; i++) frame(16), say(on), a = wheelAngle(&car, 135 * kDeg);
    CHECK(std::fabs(a / kDeg - 450) < 1, "all of the way: %.0f", a / kDeg);
    say("{\"on\":0}");
    for (int i = 0; i < 120; i++) frame(16), a = wheelAngle(&car, 50 * kDeg);
    CHECK(a == 50 * kDeg, "switched off it goes back to the game's: %.1f", a / kDeg);
    for (int i = 0; i < 180; i++) frame(16), say(on), a = wheelAngle(&car, 0);
    CHECK(std::isnan(wheelAngle(&car, NAN)), "what isn't a number goes through as it came");

    // the hands
    Body b;
    const Vec home[2] = {b.hand(0), b.hand(1)};
    for (int i = 0; i < 60; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    for (int k = 0; k < 2; k++) {
        CHECK(g_driver.arm[k].handy && g_driver.side[k].share == 1, "hand %d is the mod's (%s)", k, kOdd[g_tally.last]);
        CHECK(b.off(k) < 0.002f, "hand %d is on the rim: %.4f m off it", k, b.off(k));
        CHECK(std::fabs(std::fabs(b.man.w.round(b.holds(k))) / kDeg - 42) < 1, "at about 10 and 2 o'clock: %.0f", b.man.w.round(b.holds(k)) / kDeg);
    }
    // (that is what a driver smaller than his skeleton needs: as big as it, his hands would be beside the rim)
    g_size = 1, frame(16), say(on), b.pose();
    CHECK(b.off(0) > 0.015f && b.off(1) > 0.015f, "the measure is his own: %.3f, %.3f", b.off(0), b.off(1));
    g_size = kDrawn;
    for (int i = 0; i < 20; i++) frame(16), say(on), b.pose();
    float most = 0, moved = 0, far_ = 0;
    Vec was[2] = {b.hand(0), b.hand(1)};
    for (int i = 0; i < 400; i++) {
        frame(16), say(on), a = wheelAngle(&car, (i < 200 ? std::min(1.f, float(i) / 60) : 0.f) * 135 * kDeg), b.pose();
        for (int k = 0; k < 2; k++) {
            const Vec h = b.hand(k);
            most = std::max(most, length(h - was[k])), moved = std::max(moved, length(h - home[k])), was[k] = h;
            const Hand& m = g_driver.hands.hand[k];
            CHECK(b.man.w.holds(h, m.moves ? 0.1f : 0.02f), "hand %d is at the wheel, %.2f out, %.2f off it", k, b.man.w.out(h), b.man.w.before(h));
            if (!m.moves) far_ = std::max(far_, b.off(k));
        }
        CHECK(!(g_driver.hands.hand[0].moves && g_driver.hands.hand[1].moves), "one of them always holds it");
        if (i == 199) CHECK(a > 445 * kDeg, "the wheel is at its lock: %.0f", a / kDeg);
    }
    CHECK(std::fabs(a) < 2 * kDeg, "and back: %.1f", a / kDeg);
    CHECK(far_ < 0.004f, "a hand that holds the rim is on it, all the way: %.4f m off at the most", far_);
    CHECK(g_tally.taken >= 6, "they took it anew: %u", g_tally.taken.load());
    CHECK(moved > 0.15f, "they moved: %.2f", moved);
    CHECK(most < 0.11f, "no jump: %.3f m in a frame at the most", most);
    for (int i = 0; i < 120; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    // the game doesn't pose him afresh: nothing adds up
    const Vec h0 = b.hand(0);
    for (int i = 0; i < 20; i++) frame(1), b.pose(false);
    CHECK(length(b.hand(0) - h0) < 0.02f, "posed over our own pose it stays");
    CHECK(g_tally.again > 0, "and that is told apart");
    // he shifts: the hand at the car's middle goes to the lever there, and is back a second later. The other one holds the wheel
    for (float middle : {0.38f, -0.38f}) {
        g_aside = middle;
        const int k = middle > 0 ? 1 : 0;
        const auto word = [&](int shift, int was, int gear) {
            char t[200];
            snprintf(t, sizeof(t), "{\"on\":1,\"hands\":1,\"lock\":900,\"radius\":0.17427,\"both\":0,\"shift\":%d,\"was\":%d,\"gear\":%d}", shift, was, gear);
            return std::string(t);
        };
        for (int i = 0; i < 30; i++) frame(16), say(word(700, 1, 2).c_str()), wheelAngle(&car, 0), b.pose();  // (one it heard of a while ago)
        const uint32_t before = g_tally.shifts;
        for (int i = 0; i < 60; i++) frame(16), say(word(700, 1, 2).c_str()), wheelAngle(&car, 0), b.pose();
        CHECK(g_tally.shifts == before, "said again it is the same shift");
        const Vec rim = b.hand(k);
        float nearest = 9, jump = 0;
        Vec last = rim;
        for (int i = 0; i < 90; i++) {
            frame(16), say(word(701, 2, 3).c_str()), wheelAngle(&car, 0), b.pose();
            const Place h = Bones::read(b.man.bones().object(b.man.arm[k][3]));
            const Vec in = h.t + turn(h.q, g_driver.arm[k].through(g_driver.arm[k].forKnob(g_said.tune.of(kDrawn))));
            const Vec knob{middle / kDrawn, b.man.w.middle.y + 0.035f / kDrawn, b.man.w.middle.z - 0.095f / kDrawn};
            nearest = std::min(nearest, length(in - knob) + (h.t.z < knob.z ? 1 : 0)), jump = std::max(jump, length(h.t - last)), last = h.t;
            CHECK(b.off(1 - k) < 0.002f, "the other one is on the rim: %.4f", b.off(1 - k));
        }
        CHECK(g_tally.shifts == before + 1, "one shift: %u", g_tally.shifts.load() - before);
        CHECK(nearest < 0.03f, "hand %d has been at the lever: %.3f m from it", k, nearest);
        CHECK(length(b.hand(k) - rim) < 0.01f && b.off(k) < 0.002f, "and is back on the rim: %.3f", length(b.hand(k) - rim));
        CHECK(jump < 0.09f, "without a jump: %.3f m in a frame", jump);
    }
    g_aside = 0.37f;
    for (int i = 0; i < 30; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    // one hand goes to the gears: that one is the game's
    b.pose();
    {
        const Bones s{b.game.data(), b.man.bones().n};
        for (int f = b.man.arm[1][3]; f < s.n; f++) {
            Place p = Bones::read(s.object(f));
            p.t = p.t + Vec{0.1f, -0.2f, -0.5f};
            Bones::write(s.object(f), p);
        }
    }
    const Vec gear = Bones::read(Bones{b.game.data(), b.man.bones().n}.object(b.man.arm[1][3])).t;
    for (int i = 0; i < 300; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    CHECK(length(b.hand(1) - gear) < 1e-4f, "straight ahead the hand at the gears is left alone");
    for (int i = 0; i < 120; i++) frame(16), say(on), wheelAngle(&car, 135 * kDeg), b.pose();
    CHECK(length(b.hand(1) - gear) > 0.2f && b.man.w.holds(b.hand(1), 0.07f), "a lot to turn: it comes to help");
    for (int i = 0; i < 400; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    CHECK(length(b.hand(1) - gear) < 1e-4f, "and straight ahead it goes back");
    // he drives: both hands, unless he wants it otherwise. Standing again that hand may lie where it did
    const char* const two = "{\"on\":1,\"hands\":1,\"lock\":900,\"radius\":0.17427}";
    g_motion = {12, 0};
    for (int i = 0; i < 120; i++) frame(16), say(two), wheelAngle(&car, 0), b.pose();
    CHECK(b.off(1) < 0.002f, "under way the hand that lay about is on the rim: %.3f m off", b.off(1));
    g_motion = {};
    for (int i = 0; i < 300; i++) frame(16), say(two), wheelAngle(&car, 0), b.pose();
    CHECK(length(b.hand(1) - gear) < 1e-4f, "and standing it is the game's");
    for (int i = 0; i < 120; i++) frame(16), say(on), wheelAngle(&car, 135 * kDeg), b.pose();
    for (int i = 0; i < 70; i++) {  // the game moves it: to change gear, say
        const Bones s{b.game.data(), b.man.bones().n};
        for (int f = b.man.arm[1][3]; f < s.n; f++) {
            Place p = Bones::read(s.object(f));
            p.t = p.t + Vec{0.01f, 0, 0};
            Bones::write(s.object(f), p);
        }
        frame(16), say(on), wheelAngle(&car, 135 * kDeg), b.pose();
    }
    CHECK(!b.man.w.holds(b.hand(1)) && g_driver.side[1].share < 0.1f, "busy with something the game has it back: %.2f", g_driver.side[1].share);
    CHECK(g_driver.side[0].share == 1, "the other still steers");
    // in first person without his hands: both arms are a speck in his chest, and back as soon as he is seen from outside
    for (int i = 0; i < 400; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    {
        const Vec seen[2] = {b.hand(0), b.hand(1)};
        const auto size = [&](int bone) { float f; memcpy(&f, b.man.bones().object(bone) + 32, 4); return f; };
        const Bones s = b.man.bones();
        for (const char* word : {"{\"on\":1,\"hands\":1,\"hide\":1,\"lock\":900}", "{\"on\":1,\"hands\":0,\"hide\":1,\"lock\":900}"}) {
            for (int i = 0; i < 40; i++) {
                frame(16), say(word), wheelAngle(&car, 0), b.pose(i % 3 != 2);  // (not posed afresh now and then)
                for (int k = 0; k < 2; k++) {
                    const Vec c = Bones::read(s.object(b.man.arm[k][0])).t;
                    for (int f = b.man.arm[k][1]; f <= b.man.arm[k][3] + 4; f++)
                        CHECK(length(Bones::read(s.object(f)).t - c) < 1e-4f && size(f) == 0.001f, "hidden: bone %d is %.3f m off, size %.3f", f, length(Bones::read(s.object(f)).t - c), size(f));
                }
            }
            CHECK(size(0) != 0.001f && size(1) != 0.001f, "the rest of him is as it was");
        }
        for (int i = 0; i < 40; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
        for (int k = 0; k < 2; k++) CHECK(length(b.hand(k) - seen[k]) < 0.01f && size(b.man.arm[k][3]) != 0.001f, "and hand %d is back: %.3f", k, length(b.hand(k) - seen[k]));
        const int knew = g_wheelKnown;
        g_wheelKnown = 0;
        frame(16), say("{\"on\":1,\"hands\":1,\"hide\":1,\"lock\":900}"), b.pose();
        CHECK(size(b.man.arm[0][3]) == 0.001f, "a wheel the mod can't place hides them too");
        g_wheelKnown = knew;
        for (int i = 0; i < 60; i++) frame(16), say(on), wheelAngle(&car, 0), b.pose();
    }
    // the mod falls silent: the game's own again
    for (int i = 0; i < 120; i++) frame(16), wheelAngle(&car, 0), b.pose();
    CHECK(length(b.hand(0) - home[0]) < 1e-5f, "silent: the game's own arms");
    // a skeleton that isn't one
    Body::put(b.skel, kActive, 3);
    b.pose();
    CHECK(g_tally.odd[LAYOUT] > 0, "what doesn't read as a skeleton is left alone");
    Body::put(b.skel, kActive, int(b.man.parent.size()));
    frame(16), say(on);
    const double from = seconds();
    for (int i = 0; i < 20000; i++) say(on), wheelAngle(&car, 0.5f), b.pose();
    printf("a pass: %.2f us for a body of %d bones\n", (seconds() - from) / 20000 * 1e6, b.man.bones().n);
    {   // how wide the rim is, told by the game's own hands: a wheel as wide as the one it was measured at, and a wider one
        for (float wide : {0.187f, 0.215f}) {
            Body c;
            g_driver = Driver(), g_rim.reset();
            // (the game's fingers, moved to where they would go round such a rim)
            for (int k = 0; k < 2; k++) {
                Arm arm;
                const Bones s{c.game.data(), c.man.bones().n};
                arm.find(k, s.n, c.man.arm[k][1], c.man.arm[k][2], c.man.arm[k][3], [&](int i) { return c.man.parent[size_t(i)]; });
                arm.learn(s, 1), arm.study([&](int i) { return arm.base[i]; });
                const Vec in = arm.grip(s);
                const float at = c.man.w.round(in);
                Ring r = c.man.ring();
                const Vec by = r.w.middle + r.out(at) * ((wide - 0.012f) / kDrawn) - r.w.axis * (0.018f / kDrawn) - in;
                for (int b = c.man.arm[k][3]; b < (k ? s.n : c.man.arm[1][0]); b++) {
                    Place h = Bones::read(s.object(b));
                    h.t = h.t + by;
                    Bones::write(s.object(b), h);
                }
            }
            for (int i = 0; i < 1800; i++) frame(16), say("{\"on\":1,\"hands\":1,\"lock\":900}"), wheelAngle(&car, 0), c.pose();
            CHECK(std::fabs(g_tally.radius - wide) < 0.002f && std::fabs(g_tally.before) < 0.002f, "a rim %.3f m wide is taken for %.3f, %.3f before its bone", wide, g_tally.radius.load(), g_tally.before.load());
            for (int k = 0; k < 2; k++) {
                const float o = std::hypot(c.man.w.out(c.holds(k)) * kDrawn - wide, c.man.w.before(c.holds(k)));
                CHECK(o < 0.004f, "and hand %d is on it: %.4f m off", k, o);
            }
        }
    }
    {   // a hand without fingers stays the game's
        Body c;
        for (int k = 0; k < 2; k++) for (int b = c.man.arm[k][3] + 1; b < (k ? int(c.man.parent.size()) : c.man.arm[1][0]); b++) c.parents[size_t(b)] = int16_t(c.man.arm[k][3]);
        g_driver = Driver();
        const Vec is[2] = {c.hand(0), c.hand(1)};
        for (int i = 0; i < 90; i++) frame(16), say(on), wheelAngle(&car, 135 * kDeg), c.pose();
        CHECK(length(c.hand(0) - is[0]) < 1e-6f && length(c.hand(1) - is[1]) < 1e-6f, "no fingers, no grip: the game's own hands");
        CHECK(g_log.find("its fingers weren't found") != std::string::npos, "and the log says so");
    }
    for (int i = 0; i < 90; i++) frame(16), say("{\"on\":1,\"hands\":1}");
    CHECK(std::fabs(g_said.tune.rest / kDeg - 42) < 0.1f, "on a straight at 10 and 2 o'clock, unless he wants it otherwise");
    // what the numbers of a message may be
    say("{\"on\":1,\"lock\":99999,\"over\":-5,\"move\":1e9,\"take_over\":500}");
    CHECK(g_said.tune.lock <= 721 * kDeg && g_said.tune.over >= 59 * kDeg && g_said.tune.takeOver <= g_said.tune.across, "numbers are held");
    sayDrive(g_testNow, true);
    printf("%s", g_log.c_str());
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
