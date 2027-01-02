// The wheel's and the hands' rule without a game: g++ -I plugin plugin/steer/test/rule_test.cpp && ./a.out
#include "../steerfx.h"
#include "man.h"

#include <cstdio>
#include <vector>

using namespace steerfx;
static int g_bad, g_n;
#define CHECK(c, ...) do { g_n++; if (!(c)) { g_bad++; printf("FAIL %s:%d ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)
static bool near(float a, float b, float e) { return std::fabs(a - b) <= e; }

// Turns to WANT (of the game's whole, -1 .. 1) for S seconds; the quickest it went, degrees a second
static float go(Rim& r, const Tune& t, float want, float s, Motion m, float fps = 60) {
    float most = 0, was = r.at;
    for (int i = 0; i < int(s * fps); i++) {
        r.step(want * 135 * kDeg, 1 / fps, t, m);
        most = std::max(most, std::fabs(r.at - was) * fps), was = r.at;
    }
    return most / kDeg;
}

static void wheel() {
    Tune t;
    t.life = 0;
    const Motion parked{1, 0}, town{14, 0}, motorway{33, 0}, slide{15, 6};
    for (float fps : {30.f, 60.f, 144.f}) {
        Rim r;
        r.step(0, 1 / fps, t);
        const float most = go(r, t, 1, 2.5f, parked, fps);
        CHECK(near(r.at, 450 * kDeg, 0.02f), "full lock is 450 degrees: %.1f at %.0f fps", r.at / kDeg, fps);
        CHECK(most > 380 && most < 445, "parking he spins it, but no faster than arms: %.0f", most);
        go(r, t, -0.5f, 2.5f, parked, fps);
        CHECK(near(r.at, -225 * kDeg, 0.02f), "half lock the other way: %.1f", r.at / kDeg);
    }
    {   // by what the car does
        Rim a, b, c, d;
        a.step(0, 0.016f, t, town), b.step(0, 0.016f, t, motorway), c.step(0, 0.016f, t, slide), d.step(0, 0.016f, t, motorway);
        const float bend = go(a, t, 0.5f, 1.5f, town), lane = go(b, t, 0.3f, 1.5f, motorway), sliding = go(c, t, 1, 1.8f, slide);
        CHECK(bend > 150 && bend < 400, "a bend in town isn't hurried: %.0f", bend);
        CHECK(lane < bend, "and on a fast road less still: %.0f", lane);
        CHECK(sliding > 500 && sliding <= 561, "a slide is caught quickly: %.0f", sliding);
        CHECK(near(c.at, 442 * kDeg, 0.03f), "with all of the lock: %.0f", c.at / kDeg);
        go(d, t, 1, 2, motorway);
        CHECK(d.at > 50 * kDeg && d.at < 110 * kDeg, "nobody turns it 450 degrees at 120: %.0f", d.at / kDeg);
    }
    {   // a movement gathers way and dies away, and doesn't overshoot
        Rim r;
        r.step(0, 1 / 120.f, t);
        float peak = 0, far_ = 0;
        int at = 0, done = 0;
        for (int i = 1; i < 240; i++) {
            r.step(0.15f * 135 * kDeg, 1 / 120.f, t, parked);
            if (r.speed > peak) peak = r.speed, at = i;
            if (!done && r.at > 0.95f * 67.5f * kDeg) done = i;
            far_ = std::max(far_, r.at);
        }
        CHECK(at >= 4, "its quickest isn't at once: after %d of 120 a second", at);
        CHECK(done > 36 && done < 90, "a movement takes half a second to three quarters: %.2f", done / 120.f);
        CHECK(far_ <= 67.6f * kDeg, "never past it: %.1f", far_ / kDeg);
    }
    {   // out of a bend it runs back through his hands, and stands still at a stop
        Rim r;
        r.step(0, 0.016f, t);
        go(r, t, 1, 2, {6, 0});
        float runs = 0;
        for (int i = 0; i < 60; i++) r.step(0, 1 / 60.f, t, {6, 0}), runs = std::max(runs, r.runs);
        CHECK(runs == 1, "rolling it runs by itself: %.1f", runs);
        go(r, t, 1, 2, {0, 0}), runs = 0;
        for (int i = 0; i < 60; i++) r.step(0, 1 / 60.f, t, {0, 0}), runs = std::max(runs, r.runs);
        CHECK(runs == 0, "standing he has to turn it: %.1f", runs);
    }
    CHECK(Motion({15, 0.5f}).sliding() == 0 && Motion({15, 6}).sliding() == 1 && Motion({-5, 4}).sliding() == 0, "what a slide is");
    Rim r;
    r.step(0, 0.016f, t);
    for (int i = 0; i < 300; i++) r.step(300 * kDeg, 0.016f, t);
    CHECK(near(r.at, 375 * kDeg, 0.02f), "a model with 360 of its own: %.1f", r.at / kDeg);
    const float at = r.at;
    CHECK(r.step(NAN, 0.016f, t) == at, "no number: it stays");
    r.step(0, 0.016f, t, {NAN, 1});
    CHECK(std::isfinite(r.at), "nor a speed that isn't one");
}

struct Drive {
    Tune t;
    Hands h;
    float time = 0, rim = 0, worst = 0, want = 0, runs = 0;
    bool both = false, same = false;
    bool on[2] = {true, true};
    Drive() { h.rest(-80 * kDeg, 80 * kDeg), tick(60); }
    void to(float w, float speed, float fps = 60) {
        want = w;
        while (std::fabs(want - rim) > 1e-4f) rim += std::clamp(want - rim, -speed / fps, speed / fps), tick(fps);
    }
    void wait(float s, float fps = 60) { for (int i = 0; i < int(s * fps); i++) tick(fps); }
    void tick(float fps) {
        const float a[2] = {h.hand[0].at, h.hand[1].at};
        h.step(rim, 1 / fps, t, on, runs, want - rim);
        time += 1 / fps;
        for (int k = 0; k < 2; k++) worst = std::max(worst, std::fabs(h.hand[k].at - a[k]) * fps);
        if (h.hand[0].moves && h.hand[1].moves) both = true;
        if (on[0] && on[1] && !h.hand[0].moves && !h.hand[1].moves && std::fabs(h.hand[1].at - h.hand[0].at) < 12 * kDeg) same = true;
    }
};

static void hands() {
    {   // a bend on a road: nobody lets go, and both are home again after it
        Drive d;
        d.to(70 * kDeg, 200 * kDeg), d.to(-70 * kDeg, 200 * kDeg), d.to(0, 200 * kDeg);
        CHECK(d.h.taken == 0, "70 degrees either way: the hands stay on (%u)", d.h.taken);
        CHECK(near(d.h.hand[0].at, -80 * kDeg, 0.01f) && near(d.h.hand[1].at, 80 * kDeg, 0.01f), "home again");
    }
    for (float way : {1.f, -1.f}) for (float speed : {200.f, 300.f, 440.f, 800.f}) for (float fps : {30.f, 60.f, 144.f}) {
        Drive d;
        d.to(way * 450 * kDeg, speed * kDeg, fps);
        CHECK(d.h.taken >= (speed < 600 ? 2u : 1u) && d.h.taken <= 5, "full lock hand over hand at %.0f: %u", speed, d.h.taken);
        CHECK(!d.both, "one hand always holds it (%.0f, %.0f fps)", speed, fps);
        CHECK(!d.same, "never two hands in one place (%.0f, %.0f fps)", speed, fps);
        for (int k = 0; k < 2; k++) {
            const float in = d.h.inward(k, d.h.hand[k].at);
            CHECK(in < 165 * kDeg && in > -115 * kDeg, "within reach: hand %d %.0f", k, in / kDeg);
        }
        if (speed <= 440) CHECK(d.h.slipped <= unsigned(fps / 6), "the rim hardly slips at %.0f, %.0f fps: %u frames", speed, fps, d.h.slipped);
        d.wait(2.5f, fps);
        for (int k = 0; k < 2; k++)
            CHECK(std::fabs(d.h.hand[k].at - d.h.hand[k].home) < 41 * kDeg, "held there: hand %d is back in its place: %.0f", k, d.h.hand[k].at / kDeg);
        d.to(0, speed * kDeg, fps), d.wait(2.5f, fps);
        for (int k = 0; k < 2; k++)
            CHECK(std::fabs(d.h.hand[k].at - d.h.hand[k].home) < 17 * kDeg, "straight again: hand %d is home: %.0f", k, d.h.hand[k].at / kDeg);
        CHECK(!d.both && !d.same, "and back");
        CHECK(d.worst < 2600 * kDeg, "no hand jumps: %.0f", d.worst / kDeg);
    }
    {   // the arms cross in a quick turn, and the one that came last is the upper
        Drive d;
        float r[2] = {0, 0};
        d.want = 450 * kDeg;
        for (int i = 0; i < 45; i++) { d.rim += 10 * kDeg, d.tick(60); for (int k = 0; k < 2; k++) r[k] = std::max(r[k], d.h.raise[k]); }
        CHECK(r[0] > 0.3f || r[1] > 0.3f, "one goes over the other: %.2f %.2f", r[0], r[1]);
    }
    {   // the wheel runs by itself: they wait for it at their places
        Drive d;
        d.to(450 * kDeg, 400 * kDeg), d.wait(2);
        const uint32_t n = d.h.taken;
        d.runs = 1, d.to(30 * kDeg, 700 * kDeg);
        CHECK(d.h.taken <= n + 1, "nobody takes it: %u", d.h.taken - n);
        for (int k = 0; k < 2; k++) CHECK(std::fabs(d.h.hand[k].at - d.h.hand[k].home) < 15 * kDeg, "hand %d waits at home: %.0f", k, d.h.hand[k].at / kDeg);
    }
    {   // a slide: the right hand lies open at its place, the left one works
        Tune t;
        Rim r;
        Hands h;
        const bool on[2] = {true, true};
        h.rest(-80 * kDeg, 80 * kDeg);
        float right = 0, left = 0, jerk = 0, was = 80 * kDeg, v0 = 0;
        for (int i = 0; i < 600; i++) {  // thrown from side to side every two seconds, through straight ahead
            const float x = std::fmod(float(i) / 60, 4.f), s = x < 2 ? 1.f : -1.f, in = std::min(1.f, std::fmod(x, 2.f) / 0.4f);
            r.step(s * in * 0.7f * 135 * kDeg, 1 / 60.f, t, {15, 6 * s * in});
            h.step(r.at, 1 / 60.f, t, on, r.runs, r.left, r.slid);
            right = std::max(right, std::fabs(h.hand[1].at - h.hand[1].home)), left = std::max(left, std::fabs(h.hand[0].at - h.hand[0].home));
            const float v = (h.hand[1].at - was) * 60;
            if (i) jerk = std::max(jerk, std::fabs(v - v0));
            v0 = v, was = h.hand[1].at;
            if (i > 60) CHECK(r.slid > 0.45f, "it is one slide all along: %.2f", r.slid);
        }
        CHECK(right < 35 * kDeg, "the right hand stays about its place: %.0f", right / kDeg);
        CHECK(left > 20 * kDeg, "the left one throws it: %.0f", left / kDeg);
        CHECK(h.taken <= 6, "and hardly lets go to take it anew: %u", h.taken);
        CHECK(jerk < 250 * kDeg, "nothing twitches: %.0f", jerk / kDeg);
    }
    {   // the stick trembles in a slide: the wheel stands still
        Tune t;
        Rim r;
        r.step(0, 1 / 60.f, t, {15, 6});
        go(r, t, 0.52f, 2, {15, 6});
        const float at = r.at;
        for (int i = 0; i < 5; i++) go(r, t, 0.5f, 0.2f, {15, 6}), go(r, t, 0.52f, 0.2f, {15, 6});
        CHECK(near(r.at, at, 1.5f * kDeg), "it stands: %.1f", (r.at - at) / kDeg);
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
            d.want = (float((seed >> 8) % 901) - 450) * kDeg;
            d.runs = (seed >> 27) % 4 ? 0.f : 1.f;
            const float fps = 20 + float((seed >> 20) % 160);
            for (int j = 0; j < 3; j++) d.rim += std::clamp(d.want - d.rim, -900 * kDeg / fps, 900 * kDeg / fps), d.tick(fps);
        }
        CHECK(std::isfinite(d.h.hand[0].at) && std::isfinite(d.h.hand[1].at), "numbers");
        CHECK(!d.both, "thrown about: one always holds");
    }
}

// The bone says the wheel is here, and the hands go round there
static void rounds() {
    const Wheel bone{{0, 0.45f, 0.05f}, unit(Vec{0, -0.9f, 0.43f})};
    const Wheel is{{0.02f, 0.46f, 0.08f}, unit(Vec{0.03f, -0.85f, 0.55f})};
    const Vec wrist = is.middle + is.up() * 0.2f + is.axis * 0.05f;
    const auto seen = [&](float from, float to, float wobble, Wheel& w) {
        Rounds r;
        int i = 0;
        for (float a = from; a <= to; a += 2, i++) r.look(bone, is.middle + turn(is.spun(a * kDeg), wrist - is.middle) + Vec{0, i / 8 % 2 ? wobble : -wobble, 0});
        return r.fit(bone, w);
    };
    Wheel w;
    CHECK(seen(-170, 20, 0, w), "found");
    CHECK(length(w.axis - is.axis) < 0.01f, "its column: %.3f off", length(w.axis - is.axis));
    const Vec d = w.middle - is.middle;
    CHECK(length(d - is.axis * dot(d, is.axis)) < 0.003f, "its middle: %.4f off", length(d - is.axis * dot(d, is.axis)));
    CHECK(seen(-170, 20, 0.002f, w), "he sways a little");
    CHECK(!seen(-90, -50, 0, w), "too little of it is a guess");
    CHECK(!seen(-170, 20, 0.05f, w), "what isn't a circle isn't taken");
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
        for (float in = -85; in <= 155; in += 5) {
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
        // the elbow goes up with the arms crossed, and the hand stays where it is
        m.mem = was;
        const Place high = a.goal(m.w, a.round + (k ? -60 : 60) * kDeg, 0, 65 * kDeg);
        a.pose(s, high, 1);
        const float low = Bones::read(s.object(a.fore)).t.z;
        m.mem = was;
        a.pose(s, high, 1, 35 * kDeg);
        CHECK(Bones::read(s.object(a.fore)).t.z > low + 0.01f, "the elbow comes up: %.3f", Bones::read(s.object(a.fore)).t.z - low);
        CHECK(length(Bones::read(s.object(a.hand)).t - high.t) < 0.02f, "its hand doesn't");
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

// The right hand lies limp in his lap: it gets the left one's hold, mirrored
static void mirrored() {
    for (const Quat flip : {Quat{0, 1, 0, 0}, Quat{1, 0, 0, 0}, Quat{0, 0, 1, 0}, Quat{}}) {
        Man m(flip);
        const Bones s = m.bones();
        const auto up = [&](int b) { return m.parent[size_t(b)]; };
        Arm l, r;
        CHECK(l.find(s.n, m.arm[0][1], m.arm[0][2], m.arm[0][3], up) && r.find(s.n, m.arm[1][1], m.arm[1][2], m.arm[1][3], up), "two arms");
        const std::vector<uint8_t> held = m.mem;
        CHECK(!r.mirror(s, m.w, l), "nothing to mirror yet");
        l.learn(s, m.w, 1);
        // bent and turned at the shoulder, the elbow, the wrist and a finger
        for (int b : {m.arm[1][1], m.arm[1][2], m.arm[1][3], m.arm[1][3] + 1}) m.local[size_t(b)].q = m.local[size_t(b)].q * about(unit(Vec{1, float(b % 3), 0.5f}), 0.6f);
        m.put();
        CHECK(length(Bones::read(s.object(r.hand)).t - Bones::read(held.data() + (s.object(r.hand) - s.at)).t) > 0.04f, "it is somewhere else");
        CHECK(r.mirror(s, m.w, l), "a pair");
        CHECK(near(r.round, -l.round, 0.01f), "on the other side: %.1f", r.round / kDeg);
        CHECK(r.pose(s, r.goal(m.w, r.round, 0, 65 * kDeg), 1), "posed");
        for (int i = 0; i < r.n; i++) {  // every bone is where it was as he held it with both
            if (r.part[i] == BESIDE) continue;
            const Place is = Bones::read(s.object(r.bone[i])), want = Bones::read(held.data() + (s.object(r.bone[i]) - s.at));
            CHECK(length(is.t - want.t) < 2e-3f, "bone %d: %.4f m off", r.bone[i], length(is.t - want.t));
            CHECK(std::fabs(is.q.x * want.q.x + is.q.y * want.q.y + is.q.z * want.q.z + is.q.w * want.q.w) > 0.9999f, "bone %d is turned right", r.bone[i]);
        }
        CHECK(r.mirror(s, m.w, l) && near(r.round, -l.round, 0.01f), "and again");
    }
    Man m;  // not each other's image: left as it is
    m.local[size_t(m.arm[1][3] + 1)].t = {0.2f, 0.1f, 0}, m.local[size_t(m.arm[1][3] + 2)].t = {0.2f, 0.1f, 0}, m.local[size_t(m.arm[1][3])].t = {0.1f, 0.2f, 0};
    m.put();
    const auto up = [&](int b) { return m.parent[size_t(b)]; };
    Arm l, r;
    l.find(m.bones().n, m.arm[0][1], m.arm[0][2], m.arm[0][3], up), r.find(m.bones().n, m.arm[1][1], m.arm[1][2], m.arm[1][3], up);
    l.learn(m.bones(), m.w, 1);
    CHECK(!r.mirror(m.bones(), m.w, l) && !r.learnt, "no pair");
}

int main() {
    wheel(), hands(), rounds(), arms(), mirrored();
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
