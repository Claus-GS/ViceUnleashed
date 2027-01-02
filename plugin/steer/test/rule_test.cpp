// The wheel's and the hands' rule without a game: g++ -I plugin plugin/steer/test/rule_test.cpp && ./a.out
#include "../steerfx.h"
#include "man.h"

#include <cstdio>
#include <vector>

using namespace steerfx;
static int g_bad, g_n;
#define CHECK(c, ...) do { g_n++; if (!(c)) { g_bad++; printf("FAIL %s:%d ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)
static bool near(float a, float b, float e) { return std::fabs(a - b) <= e; }

static void wheel() {
    for (float fps : {30.f, 60.f, 144.f}) {
        Tune t;
        Rim r;
        r.step(0, 1 / fps, t);
        float most = 0, was = 0;
        for (int i = 0; i < int(2 * fps); i++) {
            r.step(135 * kDeg, 1 / fps, t);
            most = std::max(most, (r.at - was) * fps), was = r.at;
        }
        CHECK(near(r.at, 450 * kDeg, 0.02f), "full lock is 450 degrees: %.1f at %.0f fps", r.at / kDeg, fps);
        CHECK(most <= 901 * kDeg, "no faster than arms: %.0f", most / kDeg);
        for (int i = 0; i < int(2 * fps); i++) r.step(-67.5f * kDeg, 1 / fps, t);
        CHECK(near(r.at, -225 * kDeg, 0.02f), "half lock the other way: %.1f", r.at / kDeg);
    }
    Tune t;
    Rim r;
    r.step(0, 0.016f, t);
    for (int i = 0; i < 300; i++) r.step(300 * kDeg, 0.016f, t);
    CHECK(near(r.at, 375 * kDeg, 0.02f), "a model with 360 of its own: %.1f", r.at / kDeg);
    const float at = r.at;
    CHECK(r.step(NAN, 0.016f, t) == at, "no number: it stays");
}

struct Drive {
    Tune t;
    Hands h;
    float time = 0, worstJump = 0, rim = 0;
    bool both = false, cross = false, unheld = false;
    bool on[2] = {true, true};
    Drive() { h.rest(-80 * kDeg, 80 * kDeg), tick(60); }
    void to(float want, float speed, float fps = 60) {
        while (std::fabs(want - rim) > 1e-4f) {
            const float d = std::clamp(want - rim, -speed / fps, speed / fps);
            rim += d, tick(fps);
        }
    }
    void wait(float s, float fps = 60) { for (int i = 0; i < int(s * fps); i++) tick(fps); }
    void tick(float fps) {
        const float a[2] = {h.hand[0].at, h.hand[1].at};
        h.step(rim, 1 / fps, t, on);
        time += 1 / fps;
        for (int k = 0; k < 2; k++) worstJump = std::max(worstJump, std::fabs(h.hand[k].at - a[k]) * fps);
        if (h.hand[0].moves && h.hand[1].moves) both = true;
        if (on[0] && on[1] && h.hand[1].at - h.hand[0].at < 31 * kDeg) cross = true;
    }
};

static void hands() {
    {   // a small correction: nobody lets go, and both are home again after it
        Drive d;
        d.to(45 * kDeg, 200 * kDeg), d.to(-45 * kDeg, 200 * kDeg), d.to(0, 200 * kDeg);
        CHECK(d.h.taken == 0, "45 degrees either way: the hands stay on (%u)", d.h.taken);
        CHECK(near(d.h.hand[0].at, -80 * kDeg, 0.01f) && near(d.h.hand[1].at, 80 * kDeg, 0.01f), "home again");
    }
    for (float way : {1.f, -1.f}) for (float speed : {200.f, 400.f, 600.f, 900.f}) for (float fps : {30.f, 60.f, 144.f}) {
        Drive d;
        d.to(way * 450 * kDeg, speed * kDeg, fps);
        CHECK(d.h.taken >= (speed < 800 ? 3u : 2u), "full lock hand over hand at %.0f: %u", speed, d.h.taken);
        CHECK(!d.both, "one hand always holds it (%.0f, %.0f fps)", speed, fps);
        CHECK(!d.cross, "the hands never cross (%.0f, %.0f fps)", speed, fps);
        for (int k = 0; k < 2; k++) {
            const float in = d.h.inward(k, d.h.hand[k].at);
            CHECK(in < 135 * kDeg && in > -115 * kDeg, "within reach: hand %d %.0f", k, in / kDeg);
        }
        if (speed <= 400) CHECK(d.h.slipped < unsigned(fps / 4), "the rim hardly slips at %.0f, %.0f fps: %u frames", speed, fps, d.h.slipped);
        d.wait(2.5f, fps);
        for (int k = 0; k < 2; k++)
            CHECK(std::fabs(d.h.inward(k, d.h.hand[k].at)) < 41 * kDeg, "held there: hand %d is back in its place: %.0f", k, d.h.inward(k, d.h.hand[k].at) / kDeg);
        d.to(0, speed * kDeg, fps), d.wait(2.5f, fps);
        CHECK(!d.both && !d.cross, "and back");
    }
    {   // one hand at the window: the other steers by itself
        Drive d;
        d.on[0] = false;
        d.to(450 * kDeg, 300 * kDeg);
        CHECK(d.h.taken >= 1, "one hand takes it again: %u", d.h.taken);
        CHECK(near(d.h.hand[0].at, -80 * kDeg, 1e-4f), "the other isn't there");
    }
    {   // a stick thrown from side to side, and frames that don't come evenly: never a number that isn't one
        Drive d;
        uint32_t seed = 7;
        for (int i = 0; i < 20000; i++) {
            seed = seed * 1103515245u + 12345u;
            const float want = (float((seed >> 8) % 901) - 450) * kDeg;
            const float fps = 20 + float((seed >> 20) % 160);
            for (int j = 0; j < 3; j++) d.rim += std::clamp(want - d.rim, -900 * kDeg / fps, 900 * kDeg / fps), d.tick(fps);
        }
        CHECK(std::isfinite(d.h.hand[0].at) && std::isfinite(d.h.hand[1].at), "numbers");
        CHECK(!d.both && !d.cross, "thrown about: one always holds, never crossed");
    }
}

static void arms() {
    Man m;
    const Bones s = m.bones();
    CHECK(m.w.sane(), "a wheel");
    CHECK(near(m.w.round(m.w.middle + Vec{0.2f, 0, 0}), 90 * kDeg, 0.01f), "right is 90 degrees: %.1f", m.w.round(m.w.middle + Vec{0.2f, 0, 0}) / kDeg);
    CHECK(turn(m.w.spun(0.3f), m.w.up()).x > 0.1f, "clockwise takes the top to the right");
    for (int k = 0; k < 2; k++) {
        const auto up = [&](int b) { return m.parent[size_t(b)]; };
        Arm a;
        CHECK(!a.find(s.n, m.arm[k][1], m.arm[1 - k][2], m.arm[k][3], up), "not the other arm's elbow");
        CHECK(a.find(s.n, m.arm[k][1], m.arm[k][2], m.arm[k][3], up), "the arm");
        CHECK(a.n == 10, "its bones: %d", a.n);
        CHECK(m.w.holds(Bones::read(s.object(a.hand)).t), "he holds the wheel");
        a.learn(s, m.w, 1);
        CHECK(near(a.round, (k ? 80 : -80) * kDeg, 0.06f), "at 80 degrees: %.1f", a.round / kDeg);
        const std::vector<uint8_t> was = m.mem;
        CHECK(a.pose(s, a.goal(m.w, a.round, 0, 70 * kDeg), 1), "posed");
        float off = 0;
        for (int b = 0; b < s.n; b++) off = std::max(off, length(Bones::read(s.object(b)).t - Bones::read(was.data() + (s.object(b) - s.at)).t));
        CHECK(off < 1e-3f, "straight ahead nothing moves: %.5f m", off);
        const float l1 = length(Bones::read(s.object(a.fore)).t - Bones::read(s.object(a.upper)).t);
        const float l2 = length(Bones::read(s.object(a.hand)).t - Bones::read(s.object(a.fore)).t);
        for (float in = -80; in <= 130; in += 5) {
            m.mem = was;
            const float at = a.round + (k ? -in : in) * kDeg;
            const Place g = a.goal(m.w, at, 0, 70 * kDeg);
            CHECK(a.pose(s, g, 1), "posed");
            const Place h = Bones::read(s.object(a.hand));
            CHECK(length(h.t - g.t) < (in < -70 ? 0.035f : 0.02f), "the hand is there at %.0f: %.3f m off", in, length(h.t - g.t));
            // the grip is on the rim wherever it is
            const Vec palm = h.t + turn(h.q * conj(a.hold.q), a.palm - a.hold.t);
            CHECK(near(m.w.out(palm), m.w.out(a.palm), 0.02f) && near(m.w.round(palm), at, 0.12f) , "on the rim at %.0f: %.3f, %.1f", in, m.w.out(palm), m.w.round(palm) / kDeg);
            CHECK(near(length(Bones::read(s.object(a.fore)).t - Bones::read(s.object(a.upper)).t), l1, 1e-3f), "the upper arm keeps its length");
            CHECK(near(length(h.t - Bones::read(s.object(a.fore)).t), l2, 1e-3f), "and the forearm");
            for (int b = 0; b < s.n; b++) {
                if (m.parent[size_t(b)] < 0) continue;
                const Place o = Bones::read(s.object(m.parent[size_t(b)])) * Bones::read(s.local(b));
                CHECK(length(o.t - Bones::read(s.object(b)).t) < 1e-3f, "bone %d: its place from its parent fits", b);
            }
        }
        // the body sways: the hand stays on the rim
        m.mem = was;
        for (int b = 0; b < s.n; b++) { Place p = Bones::read(s.object(b)); p.t = p.t + Vec{0.05f, 0, 0}; Bones::write(s.object(b), p); }
        const Place g = a.goal(m.w, a.round, 0, 70 * kDeg);
        a.pose(s, g, 1);
        CHECK(length(Bones::read(s.object(a.hand)).t - g.t) < 1e-3f, "he sways, the hand stays");
        // half way in
        m.mem = was;
        const Vec h0 = Bones::read(s.object(a.hand)).t;
        const Place g2 = a.goal(m.w, a.round + (k ? -60 : 60) * kDeg, 0, 70 * kDeg);
        a.pose(s, g2, 0.5f);
        CHECK(length(Bones::read(s.object(a.hand)).t - mix(h0, g2.t, 0.5f)) < 0.01f, "half of the way");
        CHECK(!a.pose(s, {{}, {NAN, 0, 0}}, 1), "no number, no arm");
        m.mem = was;
    }
}

int main() {
    wheel(), hands(), arms();
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
