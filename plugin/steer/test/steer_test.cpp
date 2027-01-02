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

// The skeleton object round a Man's bones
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
        g_wheel = man.w, g_wheelKnown = 1;
    }
    Vec hand(int k) { return Bones::read(man.bones().object(man.arm[k][3])).t; }
    void pose(bool anew = true) {
        if (anew) memcpy(man.mem.data(), game.data(), game.size());
        driverPosed(skel.data());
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
    const char* const on = "{\"on\":1,\"hands\":1,\"lock\":900}";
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
    CHECK(g_tally.learnt >= 1 && g_driver.pair, "straight ahead the left hold is learnt, and the right one is its image: %u (%s)", g_tally.learnt.load(), kOdd[g_tally.last]);
    CHECK(g_driver.side[0].share == 1 && g_driver.side[1].share == 1, "and the hands are the mod's");
    for (int k = 0; k < 2; k++) CHECK(length(b.hand(k) - home[k]) < 2e-3f, "but where they were: %.4f", length(b.hand(k) - home[k]));
    float most = 0, moved = 0;
    Vec was[2] = {b.hand(0), b.hand(1)};
    for (int i = 0; i < 240; i++) {
        frame(16), say(on), a = wheelAngle(&car, std::min(1.f, float(i) / 60) * 135 * kDeg), b.pose();
        for (int k = 0; k < 2; k++) {
            const Vec h = b.hand(k);
            most = std::max(most, length(h - was[k])), moved = std::max(moved, length(h - home[k])), was[k] = h;
            CHECK(b.man.w.holds(h, 0.07f), "hand %d is at the wheel, %.2f out, %.2f off it", k, b.man.w.out(h), b.man.w.before(h));
        }
    }
    CHECK(a > 445 * kDeg, "the wheel is at its lock");
    CHECK(g_tally.taken >= 2, "they took it anew: %u", g_tally.taken.load());
    CHECK(moved > 0.15f, "they moved: %.2f", moved);
    CHECK(most < 0.11f, "no jump: %.3f m in a frame at the most", most);
    // the game doesn't pose him afresh: nothing adds up
    const Vec h0 = b.hand(0);
    for (int i = 0; i < 20; i++) frame(1), b.pose(false);
    CHECK(length(b.hand(0) - h0) < 0.02f, "posed over our own pose it stays");
    CHECK(g_tally.again > 0, "and that is told apart");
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
    for (int i = 0; i < 40; i++) {  // the game moves it: to change gear, say
        const Bones s{b.game.data(), b.man.bones().n};
        for (int f = b.man.arm[1][3]; f < s.n; f++) {
            Place p = Bones::read(s.object(f));
            p.t = p.t + Vec{0.01f, 0, 0};
            Bones::write(s.object(f), p);
        }
        frame(16), say(on), wheelAngle(&car, 135 * kDeg), b.pose();
    }
    CHECK(length(b.hand(1) - gear) < 0.45f && g_driver.side[1].share < 0.3f, "busy with something the game has it back: %.2f", g_driver.side[1].share);
    CHECK(g_driver.side[0].share == 1, "the other still steers");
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
    {   // the car's bones have the wheel 4 cm too low: the game's own hands go round where it is
        Body c;
        const Wheel is = c.man.w;
        g_wheel.middle = is.middle - is.up() * 0.04f, g_wheelKnown = 2;
        g_driver = Driver(), g_rim.reset(), g_offBones = {};
        const std::vector<uint8_t> straight = c.game;
        for (int i = 0; i < 700; i++) {
            frame(16), say(on);
            const float turned = wheelAngle(&car, 40 * kDeg * std::sin(float(i) / 60));
            c.game = straight;
            const Bones s{c.game.data(), c.man.bones().n};
            // the fingers go round with the rim, and the hand isn't turned by it: so the game does it
            Arm left;
            left.find(s.n, c.man.arm[0][1], c.man.arm[0][2], c.man.arm[0][3], [&](int b) { return c.man.parent[size_t(b)]; });
            const Vec in = left.grip(s), by = is.middle + turn(is.spun(turned), in - is.middle) - in;
            for (int b = c.man.arm[0][3]; b < c.man.arm[1][0]; b++) {
                Place h = Bones::read(s.object(b));
                h.t = h.t + by;
                Bones::write(s.object(b), h);
            }
            c.pose();
        }
        CHECK(g_driver.foundShare == 1, "the wheel's true place is found (%.1f)", g_driver.foundShare);
        const Vec d = g_driver.found.middle - is.middle;
        CHECK(length(d - is.axis * dot(d, is.axis)) < 0.004f, "and right: %.4f m off", length(d - is.axis * dot(d, is.axis)));
    }
    // what the numbers of a message may be
    say("{\"on\":1,\"lock\":99999,\"over\":-5,\"move\":1e9,\"take_over\":500}");
    CHECK(g_said.tune.lock <= 721 * kDeg && g_said.tune.over >= 39 * kDeg && g_said.tune.takeOver < g_said.tune.over, "numbers are held");
    sayDrive(g_testNow, true);
    printf("%s", g_log.c_str());
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
