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

// The hands on a rim that goes as the mod's does
struct Drive {
    Tune t;
    Rim r;
    Hands h;
    Motion car{3, 0};
    float worst = 0, far_[2] = {0, 0}, low[2] = {0, 0}, fps = 60;
    bool both = false, same = false, on[2] = {true, true};
    int frames = 0, upper = 0;
    explicit Drive(float f = 60) : fps(f) { t.life = 0, h.rest(-t.rest, t.rest), go(0, 1); }
    void go(float want, float s) { for (int i = 0; i < int(s * fps); i++) tick(want, fps); }
    void tick(float want, float f) {
        const float a[2] = {h.where(0), h.where(1)};
        r.step(want * 135 * kDeg, 1 / f, t, car);
        h.step(r.at, 1 / f, t, on, Bound(r), r.runs, r.slid);
        frames++;
        for (int k = 0; k < 2; k++) {
            const float in = h.inward(k, h.hand[k].at);
            worst = std::max(worst, std::fabs(h.where(k) - a[k]) * f);
            if (!h.hand[k].moves) far_[k] = std::max(far_[k], in), low[k] = std::min(low[k], in);
        }
        if (h.hand[0].moves && h.hand[1].moves) both = true;
        if (on[0] && on[1] && !h.hand[0].moves && !h.hand[1].moves && std::fabs(std::remainder(h.hand[1].at - h.hand[0].at, 2 * kPi)) < 12 * kDeg) same = true;
    }
    bool home(float deg) const { return near(h.hand[0].at, h.hand[0].home, deg * kDeg) && near(h.hand[1].at, h.hand[1].home, deg * kDeg); }
};

static void hands() {
    {   // where the rim will be
        Rim r;
        Tune t;
        t.life = 0;
        r.step(0, 1 / 60.f, t, {3, 0});
        for (int i = 0; i < 12; i++) r.step(135 * kDeg, 1 / 60.f, t, {3, 0});
        const float says = r.at + Bound(r).after(0.3f);
        for (int i = 0; i < 18; i++) r.step(135 * kDeg, 1 / 60.f, t, {3, 0});
        CHECK(near(r.at, says, 6 * kDeg), "in 0.3 s it is where it was said to be: %.0f, %.0f", r.at / kDeg, says / kDeg);
    }
    for (float fps : {30.f, 60.f, 144.f}) for (float way : {1.f, -1.f}) {
        {   // a bend on a road: nobody lets go, and both are home again after it
            Drive d(fps);
            d.car = {12, 0};
            d.go(0.19f * way, 1.2f), d.go(-0.19f * way, 1.5f), d.go(0, 1.5f);
            CHECK(d.h.taken == 0, "85 degrees either way: the hands stay on (%u)", d.h.taken);
            CHECK(d.home(3), "home again: %.0f %.0f", d.h.hand[0].at / kDeg, d.h.hand[1].at / kDeg);
        }
        // As in the film the movement was taken from: a quick turn to the lock. The hand on that side lets go at the side of
        // the wheel, reaches over the other and takes the rim past the top; the other goes over the top right across
        Drive d(fps);
        const int near_ = way < 0 ? 0 : 1, other = 1 - near_;
        float from = NAN, to = NAN, over = 0;
        for (int i = 0; i < int(2.2f * fps); i++) {
            const bool was = d.h.hand[near_].moves;
            const float at = d.h.inward(near_, d.h.hand[near_].at);
            d.tick(way, fps);
            if (!was && d.h.hand[near_].moves && std::isnan(from)) from = at;
            if (was && !d.h.hand[near_].moves && std::isnan(to)) to = d.h.inward(near_, d.h.hand[near_].at);
            if (!d.h.hand[other].moves) over = std::max(over, d.h.inward(other, d.h.hand[other].at));
        }
        CHECK(from > -25 * kDeg && from < 40 * kDeg, "it lets go at the wheel's side: %.0f (%.0f fps)", from / kDeg, fps);
        CHECK(to > 125 * kDeg && to < 200 * kDeg, "and takes it past the top: %.0f", to / kDeg);
        CHECK(over > 185 * kDeg && over < 226 * kDeg, "the other one goes right across: %.0f", over / kDeg);
        CHECK(d.h.taken >= 2 && d.h.taken <= 3, "hand over hand: %u", d.h.taken);
        d.go(way, 2), d.go(0, 3);
        CHECK(d.h.taken <= 9, "there and back: %u", d.h.taken);
        CHECK(!d.both, "one hand always holds it (%.0f fps)", fps);
        CHECK(!d.same, "never two hands in one place (%.0f fps)", fps);
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 246 * kDeg && d.low[k] > -85 * kDeg, "within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
        CHECK(d.h.slipped <= unsigned(fps / 10), "the rim doesn't slip: %u frames", d.h.slipped);
        CHECK(d.home(14), "straight again they are home: %.0f %.0f", d.h.hand[0].at / kDeg, d.h.hand[1].at / kDeg);
        CHECK(d.worst < 1900 * kDeg, "no hand jumps: %.0f", d.worst / kDeg);
    }
    {   // the arms cross in a quick turn: an elbow comes up with its hand going over
        Drive d;
        float r[2] = {0, 0};
        for (int i = 0; i < 120; i++) { d.tick(-1, 60); for (int k = 0; k < 2; k++) r[k] = std::max(r[k], d.h.raise[k]); }
        CHECK(r[0] > 0.9f && r[1] > 0.7f, "both in turn: %.2f %.2f", r[0], r[1]);
        CHECK(r[0] <= 1.5f && r[1] <= 1.5f, "and no further than that");
    }
    {   // if he wants it so the wheel runs back through his hands, and they wait for it at their places
        Drive d;
        d.t.loose = 1, d.car = {6, 0};
        d.go(1, 3);
        const uint32_t n = d.h.taken;
        d.go(0, 2);
        CHECK(d.h.taken <= n + 2, "nobody takes it, but one that was far from its place: %u", d.h.taken - n);
        CHECK(d.home(15), "they wait at home: %.0f %.0f", d.h.hand[0].at / kDeg, d.h.hand[1].at / kDeg);
    }
    {   // one hand right across, the other at its place, and the wheel creeps on: that one doesn't let go of the rim to take
        // it again at the same spot, over and over
        Tune t;
        Hands h;
        const bool on[2] = {true, true};
        h.rest(-t.rest, t.rest);
        float at = 300 * kDeg;
        h.step(at, 1 / 60.f, t, on);
        h.hand[0].at = Hands::outAt(0, t.over + 2 * kDeg);
        for (int i = 0; i < 300; i++) {
            at += 50 * kDeg / 60 * (i % 60 < 30 ? 1.f : -1.f);
            Bound b;
            b.left = 3 * kDeg * (i % 60 < 30 ? 1.f : -1.f), b.speed = 50 * kDeg * (i % 60 < 30 ? 1.f : -1.f);
            h.step(at, 1 / 60.f, t, on, b);
        }
        CHECK(h.taken <= 2, "nobody grabs at it over and over: %u", h.taken);
    }
    {   // a slide: both hands stay on their own sides, and the rim runs through them when it spins
        Tune t;
        Rim r;
        Hands h;
        const bool on[2] = {true, true};
        h.rest(-50 * kDeg, 50 * kDeg);
        float right = 0, left = 0, jerk = 0, was = 50 * kDeg, v0 = 0, near_ = 9;
        for (int i = 0; i < 600; i++) {  // thrown from side to side every two seconds, through straight ahead
            const float x = std::fmod(float(i) / 60, 4.f), s_ = x < 2 ? 1.f : -1.f, in = std::min(1.f, std::fmod(x, 2.f) / 0.4f);
            r.step(s_ * in * 0.7f * 135 * kDeg, 1 / 60.f, t, {15, 6 * s_ * in});
            h.step(r.at, 1 / 60.f, t, on, Bound(r), r.runs, r.slid);
            right = std::max(right, std::fabs(h.hand[1].at - h.hand[1].home)), left = std::max(left, std::fabs(h.hand[0].at - h.hand[0].home));
            near_ = std::min(near_, h.where(1) - h.where(0));
            const float v = (h.hand[1].at - was) * 60;
            if (i) jerk = std::max(jerk, std::fabs(v - v0));
            v0 = v, was = h.hand[1].at;
            if (i > 60) CHECK(r.slid > 0.45f, "it is one slide all along: %.2f", r.slid);
        }
        CHECK(right > 15 * kDeg && right < 70 * kDeg, "the right hand stays on its side: %.0f", right / kDeg);
        CHECK(left > 20 * kDeg && left < 90 * kDeg, "and so does the left one, which throws it: %.0f", left / kDeg);
        CHECK(near_ > 40 * kDeg, "the one isn't where the other is: %.0f", near_ / kDeg);
        CHECK(h.taken <= 5, "and nobody grabs at it: %u", h.taken);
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
        d.go(1, 3);
        CHECK(d.h.taken >= 1, "one hand takes it again: %u", d.h.taken);
        CHECK(near(d.h.hand[0].at, d.h.hand[0].home, 1e-4f), "the other isn't there");
    }
    {   // a stick thrown from side to side, and frames that don't come evenly: never a number that isn't one
        Drive d;
        uint32_t seed = 7;
        for (int i = 0; i < 20000; i++) {
            seed = seed * 1103515245u + 12345u;
            const float want = float((seed >> 8) % 901) / 450 - 1;
            if ((seed >> 26) % 8 == 0) d.car = {float((seed >> 16) % 40), float((seed >> 21) % 17) - 8};
            if ((seed >> 25) % 64 == 0) d.on[(seed >> 5) & 1] = (seed >> 6) & 1;
            const float fps = 20 + float((seed >> 20) % 160);
            for (int j = 0; j < 6; j++) d.tick(want, fps);
        }
        for (int k = 0; k < 2; k++) CHECK(std::isfinite(d.h.hand[k].at) && std::isfinite(d.h.raise[k]) && std::isfinite(d.h.hand[k].shut), "numbers");
        CHECK(!d.both, "thrown about: one always holds");
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 300 * kDeg && d.low[k] > -140 * kDeg, "about within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
    }
}

// How far up an elbow is with its hand there, as Hands has it with nothing crossed
static float raised(float in) { return smooth((in - 60 * kDeg) / (115 * kDeg)) + 0.5f * smooth((in - 165 * kDeg) / (70 * kDeg)); }
static float between(Quat a, Quat b) { return 2 * std::acos(std::min(1.f, std::fabs(a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w))) / kDeg; }

static Vec on(Place p, Vec v) { return p.t + turn(p.q, v); }
static void arm(const Man::Body& body, const char* who, bool thorough) {
    Man m(body);
    const Bones s = m.bones();
    const Ring ring = m.ring();
    const Tune t;
    for (int k = 0; k < 2; k++) {
        const auto up = [&](int b) { return m.parent[size_t(b)]; };
        Arm a;
        CHECK(!a.find(k, s.n, m.arm[k][1], m.arm[1 - k][2], m.arm[k][3], up), "not the other arm's elbow");
        CHECK(a.find(k, s.n, m.arm[k][1], m.arm[k][2], m.arm[k][3], up), "%s: the arm", who);
        const Place collar = Bones::read(s.object(a.collar)), his = Bones::read(s.object(a.hand));
        CHECK(m.w.holds(his.t), "he holds the wheel");
        Hand h;
        h.at = Hands::outAt(k, 48 * kDeg);
        CHECK(!a.pose(s, ring, h, 0, 0, t, 1, collar, his), "nothing is known of him yet");
        a.learn(s, 1);
        CHECK(a.study([&](int i) { return a.base[i]; }), "%s: his fingers, from the hand as it is", who);
        for (int f = 0; f < 5; f++) for (int j = 0; j < 3; j++) {
            bool found = false;
            for (int i = 0; i < a.n; i++) if (a.bone[i] == m.finger[k][f][j]) found = a.goes[i] == f * 3 + j;
            CHECK(found, "%s: finger %d's bone %d is taken for what it is", who, f, j);
        }
        const std::vector<uint8_t> was = m.mem;
        const float l1 = length(Bones::read(s.object(a.fore)).t - Bones::read(s.object(a.upper)).t);
        const float l2 = length(Bones::read(s.object(a.hand)).t - Bones::read(s.object(a.fore)).t);
        Quat last{}, lastFore{};
        for (float in = -75; in <= 235; in += thorough ? 1.f : 10.f) {
            m.mem = was;
            h.at = Hands::outAt(k, in * kDeg);
            CHECK(a.pose(s, ring, h, 0, raised(in * kDeg), t, 1, collar, his), "posed");
            const Place hand = Bones::read(s.object(a.hand)), fore = Bones::read(s.object(a.fore));
            CHECK(length(on(hand, a.through(t)) - ring.point(h.at)) < 0.002f, "%s: hand %d is on the rim at %.0f: %.4f m off", who, k, in, length(on(hand, a.through(t)) - ring.point(h.at)));
            CHECK(a.twisted > -118 * kDeg && a.twisted < 140 * kDeg, "%s: no forearm is wrung at %.0f: %.0f", who, in, a.twisted / kDeg);
            CHECK(near(length(fore.t - Bones::read(s.object(a.upper)).t), l1, 1e-3f) && near(length(hand.t - fore.t), l2, 1e-3f), "its bones keep their lengths");
            const Vec l = turn(hand.q, a.along);
            CHECK(dot(l, unit(hand.t - fore.t)) > 0.48f, "the wrist isn't broken at %.0f: %.0f degrees", in, std::acos(dot(l, unit(hand.t - fore.t))) / kDeg);
            // every finger lies round the rim: near it all the way, and not in it
            for (int f = 1; f < 5; f++) for (int j = 0; j < 3; j++) {
                const Place b = Bones::read(s.object(m.finger[k][f][j]));
                const Vec e = b.t + turn(b.q, m.tip[size_t(m.finger[k][f][j])]);
                for (float u : {0.f, 0.5f, 1.f}) {
                    const Vec p = mix(b.t, e, u);
                    const float d = std::hypot(m.w.out(p) - ring.radius, m.w.before(p) - ring.before);
                    CHECK(d > t.tube + 0.0005f && d < t.tube + 0.034f, "%s: finger %d.%d is round the rim at %.0f: %.4f m", who, f, j, in, d);
                }
            }
            if (thorough && in > -75) {
                CHECK(between(last, hand.q) < 6 && between(lastFore, fore.q) < 6, "nothing leaps at %.0f: %.1f, %.1f degrees", in, between(last, hand.q), between(lastFore, fore.q));
            }
            last = hand.q, lastFore = fore.q;
            for (int b = 0; b < s.n; b++) {
                if (m.parent[size_t(b)] < 0) continue;
                const Place o = Bones::read(s.object(m.parent[size_t(b)])) * Bones::read(s.local(b));
                CHECK(length(o.t - Bones::read(s.object(b)).t) < 1e-3f, "bone %d: its place from its parent fits", b);
            }
            // what is told of a grip is where the last two joints of its four fingers are
            Vec joints;
            for (int f = 1; f < 5; f++) for (int j = 1; j < 3; j++) joints = joints + Bones::read(s.object(m.finger[k][f][j])).t * 0.125f;
            CHECK(length(a.grip(s) - joints) < 1e-4f, "the grip is the fingers': %.4f m off", length(a.grip(s) - joints));
        }
        // from one place to the other: the near way round, and no faster than a hand goes
        static const float kWays[3][2] = {{-10, 232}, {232, -40}, {130, 48}};
        for (const auto& go : kWays) {
            Hand v;
            v.moves = true, v.takes = 0.28f, v.from = Hands::outAt(k, go[0] * kDeg), v.to = Hands::outAt(k, go[1] * kDeg);
            Quat before{};
            float turned = 0;
            for (int i = 0; i <= 20; i++) {
                m.mem = was;
                v.gone = v.takes * float(i) / 20, v.shut = 0.2f;
                const float in = (go[0] + (go[1] - go[0]) * smooth(v.way())) * kDeg;
                CHECK(a.pose(s, ring, v, 0, raised(in), t, 1, collar, his), "posed");
                const Quat q = Bones::read(s.object(a.hand)).q;
                if (i) {
                    CHECK(between(before, q) < 45, "%s: on its way it doesn't spin: %.0f degrees at %d", who, between(before, q), i);
                    turned += between(before, q);
                }
                CHECK(a.twisted > -140 * kDeg && a.twisted < 175 * kDeg, "nor is the forearm wrung: %.0f at %d", a.twisted / kDeg, i);
                before = q;
            }
            CHECK(turned < 330, "%s: from %.0f to %.0f it turns no further than it has to: %.0f", who, go[0], go[1], turned);
        }
        // he sways: the hand stays
        m.mem = was;
        h.at = h.home = Hands::outAt(k, 48 * kDeg);
        Place c = collar;
        c.t = c.t + Vec{0.04f, 0.02f, 0};
        CHECK(a.pose(s, ring, h, 0, 0, t, 1, c, his), "posed");
        CHECK(length(on(Bones::read(s.object(a.hand)), a.through(t)) - ring.point(h.at)) < 0.002f, "he sways, the hand stays");
        // done again on what it left it is the same: nothing adds up
        const std::vector<uint8_t> once = m.mem;
        for (int i = 0; i < 5; i++) a.pose(s, ring, h, 0, 0, t, 1, c, his);
        float off = 0;
        for (int b = 0; b < s.n; b++) off = std::max(off, length(Bones::read(s.object(b)).t - Bones::read(once.data() + (s.object(b) - s.at)).t));
        CHECK(off < 1e-5f, "over our own pose it stays: %.6f", off);
        // half way in, and what isn't a number
        m.mem = was;
        a.pose(s, ring, h, 0, 0, t, 1, collar, his);
        const Vec full = Bones::read(s.object(a.hand)).t;
        m.mem = was;
        a.pose(s, ring, h, 0, 0, t, 0.5f, collar, his);
        CHECK(length(Bones::read(s.object(a.hand)).t - mix(his.t, full, 0.5f)) < 0.06f, "half of the way");
        m.mem = was;
        CHECK(!a.pose(s, ring, h, 0, 0, t, 1, {{}, {NAN, 0, 0}}, his), "no number, no arm");
        Ring none = ring;
        none.w.middle.x = NAN;
        CHECK(!a.pose(s, none, h, 0, 0, t, 1, collar, his) && m.mem == was, "nor a wheel that is nowhere");
    }
}

static void arms() {
    const Man m;
    CHECK(m.w.sane(), "a wheel");
    CHECK(near(m.w.round(m.w.middle + Vec{0.2f, 0, 0}), 90 * kDeg, 0.01f), "right is 90 degrees: %.1f", m.w.round(m.w.middle + Vec{0.2f, 0, 0}) / kDeg);
    CHECK(turn(m.w.spun(0.3f), m.w.up()).x > 0.1f, "clockwise takes the top to the right");
    Man::Body b;
    arm(b, "a man", true);
    b.upper = 0.265f, b.fore = 0.235f, b.hand = 0.9f, b.shoulder = {0.155f, -0.32f, 0.31f};
    arm(b, "a woman", true);
    // nothing depends on how the bones' own axes lie, on bones in the palm, or on a bone at a finger's tip
    b = Man::Body(), b.axes = unit(Quat{0.3f, -0.5f, 0.2f, 0.7f}), arm(b, "other axes", false);
    b = Man::Body(), b.metacarpals = false, arm(b, "no bones in the palm", false);
    b = Man::Body(), b.tips = true, arm(b, "tips", false);
    Gauge g;
    for (int i = 0; i < 200; i++) CHECK(!g.see(0.4f, 0, 0.02f) && !g.see(0.18f, 0.1f, 0.02f) && !g.see(NAN, 0, 0.02f), "a hand that isn't on the rim tells nothing of it");
    for (int i = 0; i < 300; i++) g.see(0.228f, -0.018f, 1 / 60.f);
    CHECK(g.radius > 0.228f && g.radius < 0.241f, "a lorry's is wider: %.3f", g.radius);
    Tune t;
    t.radius = 0.2f, t.closer = 0.01f;
    const Ring r = g.ring(m.w, t, 0.5f);
    CHECK(near(r.radius, 0.4f, 1e-4f) && near(r.before, 0.02f, 1e-4f) && near(t.of(0.5f).tube, t.tube * 2, 1e-5f), "metres of a body drawn at half its size are twice as many");
}

int main() {
    wheel(), hands(), arms();
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
