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
    float across = 0, crossed = 0, longest = 0, all = 0;  // the furthest his hands were past each other; for how long, s: now, at the longest, in all
    bool both = false, same = false, on[2] = {true, true};
    int frames = 0, upper = 0;
    explicit Drive(float f = 60) : fps(f) { t.life = 0, h.rest(-t.rest, t.rest), go(0, 1); }
    void go(float want, float s) { for (int i = 0; i < int(s * fps); i++) tick(want, fps); }
    void tick(float want, float f) {
        const float a[2] = {h.where(0), h.where(1)};
        r.step(want * 135 * kDeg, 1 / f, t, car);
        h.step(r.at, 1 / f, t, on, Bound(r));
        frames++;
        for (int k = 0; k < 2; k++) {
            const float in = h.inward(k, h.hand[k].at);
            worst = std::max(worst, std::fabs(h.where(k) - a[k]) * f);
            if (!h.hand[k].moves && h.hand[k].leg == Hand::RIM) far_[k] = std::max(far_[k], in), low[k] = std::min(low[k], in);
        }
        if (h.hand[0].moves && h.hand[1].moves) both = true;
        const float past = h.inward(0, h.where(0)) + h.inward(1, h.where(1)) - 180 * kDeg;
        const bool wheel = on[0] && on[1] && h.hand[0].leg == Hand::RIM && h.hand[1].leg == Hand::RIM;
        across = std::max(across, wheel ? past : 0.f);
        crossed = wheel && past > 0 ? crossed + 1 / f : 0, longest = std::max(longest, crossed), all += crossed > 0 ? 1 / f : 0;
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
        {   // turns as there are in town, to there and back, quick or slow: his arms don't cross (but for a moment in the longest)
            for (float turn : {0.2f, 0.3f, 0.4f}) for (float held : {0.4f, 1.f, 2.f}) {
                Drive d(fps);
                d.go(turn * way, held), d.go(0, held), d.go(-turn * way, held), d.go(0, 2.5f);
                CHECK(turn > 0.35f ? d.all < 0.25f : d.across <= 0, "%.0f degrees: his hands stay on their own sides: %.0f past each other (%.0f fps)", turn * 450, d.across / kDeg, fps);
                CHECK(!d.same && d.far_[0] < 160 * kDeg && d.far_[1] < 160 * kDeg, "and don't go right across: %.0f %.0f", d.far_[0] / kDeg, d.far_[1] / kDeg);
                CHECK(d.home(14), "home again: %.0f %.0f", d.h.hand[0].at / kDeg, d.h.hand[1].at / kDeg);
            }
        }
        // A quick turn to the lock. The hand that goes up with the rim lets go past the top, back to its own side. The one
        // that comes down takes the rim again at the top, and now and then it reaches over the other for it
        Drive d(fps);
        d.go(way, 2.2f);
        const uint32_t there = d.h.taken;
        CHECK(there >= 5 && there <= 10, "hand over hand: %u (%.0f fps)", there, fps);
        CHECK(d.longest < 0.25f && d.all < 0.5f, "the arms come apart at once: %.2f s, %.2f in all (%.0f fps)", d.longest, d.all, fps);
        d.go(way, 2), d.go(0, 3);
        CHECK(d.h.taken <= 21, "there and back: %u", d.h.taken);
        CHECK(!d.same, "never two hands in one place (%.0f fps)", fps);
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 180 * kDeg && d.low[k] > -82 * kDeg, "within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
        CHECK(d.home(14), "straight again they are home: %.0f %.0f", d.h.hand[0].at / kDeg, d.h.hand[1].at / kDeg);
        CHECK(d.worst < 1500 * kDeg, "no hand jumps: %.0f", d.worst / kDeg);
        {   // and if he is told never to reach over his arm, he doesn't
            Drive n(fps);
            n.t.cross = 1000 * kDeg;
            n.go(way, 2.2f), n.go(-way, 3), n.go(0, 3);
            CHECK(n.across <= 0 && n.home(14), "never: %.0f past each other (%.0f fps)", n.across / kDeg, fps);
        }
    }
    {   // what he makes of a turn he sees coming
        const Tune t;
        const float off = 45 * kDeg, home = 90 * kDeg - t.rest;
        const Ahead look{t, off, off, home};
        CHECK(look.best(home, home, 20 * kDeg).who == 0 && look.best(home, home, 100 * kDeg).who == 0, "a short one: both hold on");
        const Ahead::Step s = look.best(home, home, 180 * kDeg), up = look.best(150 * kDeg, 0, 120 * kDeg), down = look.best(0, 0, 120 * kDeg);
        CHECK(s.who != 0 && s.cost > look.best(home, home, 20 * kDeg).cost, "a longer one: one of them will let go");
        CHECK(up.who > 0 && up.place < home && up.wait <= t.across - 150 * kDeg, "the one that is over goes back to its side: %d, %.0f", up.who, up.place / kDeg);
        CHECK(down.who < 0 && down.place >= -t.takeUnder - 5 * kDeg && down.place <= t.takeOver, "the one that is down comes up again: %d, %.0f", down.who, down.place / kDeg);
    }
    {   // the wheel is put somewhere else, as when he gets in or puts the phone away: no hand goes along with that
        Drive d;
        const float at[2] = {d.h.hand[0].at, d.h.hand[1].at};
        d.h.step(d.r.at + 300 * kDeg, 1 / 60.f, d.t, d.on);
        CHECK(d.h.hand[0].at == at[0] && d.h.hand[1].at == at[1] && !d.h.hand[0].moves && !d.h.hand[1].moves, "they stay where they are");
    }
    {   // a hand goes up and over: its elbow comes up
        Drive d;
        float r[2] = {0, 0};
        for (int i = 0; i < 240; i++) { d.tick(i < 120 ? -1.f : 1.f, 60); for (int k = 0; k < 2; k++) r[k] = std::max(r[k], d.h.raise[k]); }
        CHECK(r[0] > 0.2f && r[1] > 0.2f, "each in its turn: %.2f %.2f", r[0], r[1]);
        CHECK(r[0] <= 1.5f && r[1] <= 1.5f, "and no further than that");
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
    {   // a slide, thrown from side to side every two seconds: they turn it all the way, hand over hand, and one always holds it
        Drive d;
        d.h = Hands(), d.h.rest(-d.t.rest, d.t.rest);
        float idle = 0, longest = 0;
        for (int i = 0; i < 600; i++) {
            const float x = std::fmod(float(i) / 60, 4.f), s_ = x < 2 ? 1.f : -1.f, in = std::min(1.f, std::fmod(x, 2.f) / 0.4f);
            d.car = {15, 6 * s_ * in};
            const float was[2] = {d.h.hand[0].at, d.h.hand[1].at}, rim = d.h.rim;
            const bool held[2] = {!d.h.hand[0].moves, !d.h.hand[1].moves};
            d.tick(s_ * in * 0.7f, 60);
            bool goes = false;  // (a hand that goes with the rim, and isn't under the wheel where he doesn't see it)
            for (int k = 0; k < 2; k++) goes = goes || (held[k] && std::fabs(d.h.hand[k].at - was[k] - (d.r.at - rim)) < 1 * kDeg && Hands::inward(k, d.h.hand[k].at) > -30 * kDeg);
            idle = goes || std::fabs(d.r.speed) < 90 * kDeg ? 0 : idle + 1 / 60.f, longest = std::max(longest, idle);
        }
        CHECK(longest < 0.35f, "the wheel hardly ever turns by itself: %.2f s", longest);
        CHECK(d.longest < 0.25f && d.all < 1.5f, "the arms come apart at once: %.2f s, %.2f in all", d.longest, d.all);
        CHECK(d.h.taken > 15 && d.h.taken < 40, "hand over hand: %u", d.h.taken);
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 180 * kDeg && d.low[k] > -82 * kDeg, "within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
        CHECK(d.worst < 1500 * kDeg, "no hand jumps: %.0f", d.worst / kDeg);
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
        for (int i = 0; i < 20000; i++) {  // and he shifts all the while
            seed = seed * 1103515245u + 12345u;
            if ((seed >> 24) % 32 == 0) d.h.shift(1, int((seed >> 10) % 8) - 1, int((seed >> 13) % 8) - 1, d.t);
            d.tick(float((seed >> 8) % 901) / 450 - 1, 20 + float((seed >> 20) % 160));
            CHECK(finite(d.h.lever.at()) && length(d.h.lever.at()) < 4, "the lever is in its gate");
        }
        for (int k = 0; k < 2; k++) CHECK(std::isfinite(d.h.hand[k].at) && std::isfinite(d.h.raise[k]) && std::isfinite(d.h.hand[k].shut), "numbers");
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 270 * kDeg && d.low[k] > -130 * kDeg, "about within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
    }
}

// He shifts: the hand goes to the lever, moves it and is back, and the other one has the wheel meanwhile
static void shifts() {
    Lever l;
    l.gear = 2, l.next = 3, l.gone = 0;
    const Vec second = Lever::gate(2), third = Lever::gate(3);
    CHECK(length(l.at() - second) < 1e-5f, "out of second");
    l.gone = 0.5f;
    CHECK(std::fabs(l.at().y) < 0.1f && l.at().x > second.x && l.at().x < third.x, "across through the middle: %.2f %.2f", l.at().x, l.at().y);
    l.gone = 1;
    CHECK(length(l.at() - third) < 1e-5f, "into third");
    CHECK(Lever::gate(1).y > 0 && Lever::gate(4).y < 0 && Lever::gate(5).x > Lever::gate(3).x && length(Lever::gate(0)) == 0 && Lever::gate(-1).y < 0, "the gate");
    for (float fps : {30.f, 60.f, 144.f}) for (float want : {0.f, 0.15f}) {
        Drive d(fps);
        d.go(want, 1.5f);
        const float before = d.h.hand[1].at;  // (it takes the rim again at its place, or right beside the other one)
        d.h.shift(1, 3, 4, d.t);
        float there = NAN, moved = NAN, back = NAN;
        for (int i = 1; i <= int(1.5f * fps); i++) {
            d.tick(want, fps);
            const Hand& h = d.h.hand[1];
            if (h.leg == Hand::LEVER && std::isnan(there)) there = float(i) / fps;
            if (h.leg == Hand::LEVER && length(d.h.lever.at() - Lever::gate(4)) < 0.05f && std::isnan(moved)) moved = float(i) / fps;
            if (h.leg == Hand::RIM && std::isnan(back)) back = float(i) / fps;
            CHECK(!d.h.hand[0].moves && d.h.hand[0].leg == Hand::RIM, "the left one holds the wheel");
        }
        CHECK(near(there, d.t.fetch, 1.5f / fps + 0.01f), "the hand is at the lever after %.2f s", there);
        CHECK(near(moved, d.t.fetch + d.t.push, 3 / fps + 0.02f), "and has moved it after %.2f", moved);
        CHECK(near(back, d.t.fetch + d.t.push + d.t.stay + d.t.leave, 5 / fps + 0.02f), "and is back after %.2f", back);
        CHECK(d.h.hand[1].at > d.h.hand[1].home - 3 * kDeg && d.h.hand[1].at < before + 3 * kDeg, "about where it was: %.0f, %.0f", d.h.hand[1].at / kDeg, before / kDeg);
        CHECK(!d.h.hand[0].moves && d.h.taken == 1 && d.h.shifts == 1, "once: %u", d.h.taken);
    }
    {   // the next shift while the hand is still there: it moves the lever on, and goes back once
        Drive d;
        d.h.shift(1, 1, 2, d.t), d.go(0, 0.3f), d.h.shift(1, 2, 3, d.t), d.go(0, 0.1f), d.h.shift(1, 3, 4, d.t), d.go(0, 0.3f);
        CHECK(d.h.hand[1].leg == Hand::LEVER, "it is still on the lever");
        d.go(0, 1.5f);
        CHECK(d.h.taken == 1 && d.h.hand[1].leg == Hand::RIM && length(d.h.lever.at() - Lever::gate(4)) < 1e-3f, "back once, in fourth: %u", d.h.taken);
        // and one on its way back turns round
        d.h.shift(1, 4, 5, d.t), d.go(0, 0.6f);
        CHECK(d.h.hand[1].leg == Hand::BACK, "on its way back");
        d.h.shift(1, 5, 6, d.t), d.go(0, 0.25f);
        CHECK(d.h.hand[1].leg == Hand::LEVER, "and there again");
        d.go(0, 1.5f);
        CHECK(d.h.hand[1].leg == Hand::RIM && d.home(3) && length(d.h.lever.at() - Lever::gate(6)) < 1e-3f, "and home");
    }
    for (float way : {1.f, -1.f}) for (float at : {0.1f, 0.3f, 0.5f, 0.8f, 1.1f}) {  // in the middle of a big turn: the other one turns it
        Drive d;
        d.go(way, at), d.h.shift(1, 3, 2, d.t);
        int nobody = 0;
        for (int i = 0; i < 150; i++) {
            d.tick(way, 60);
            if ((d.h.hand[0].moves || d.h.hand[0].leg != Hand::RIM) && (d.h.hand[1].moves || d.h.hand[1].leg != Hand::RIM)) nobody++;
        }
        CHECK(nobody <= 28, "somebody has the wheel but for a moment: %d of 150 frames (%.0f, %.1f)", nobody, way, at);
        CHECK(d.h.hand[1].leg == Hand::RIM && d.worst < 2200 * kDeg, "and all is well after it: %.0f", d.worst / kDeg);
        for (int k = 0; k < 2; k++) CHECK(d.far_[k] < 210 * kDeg && d.low[k] > -82 * kDeg, "within reach: hand %d %.0f .. %.0f", k, d.low[k] / kDeg, d.far_[k] / kDeg);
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
        CHECK(!a.pose(s, ring, h, 0, t, 1, collar, his), "nothing is known of him yet");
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
            CHECK(a.pose(s, ring, h, raised(in * kDeg), t, 1, collar, his), "posed");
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
            v.moves = true, v.takes = 0.28f, v.from = Hands::outAt(k, go[0] * kDeg), v.to = v.aims = Hands::outAt(k, go[1] * kDeg);
            Quat before{};
            float turned = 0;
            for (int i = 0; i <= 20; i++) {
                m.mem = was;
                v.gone = v.takes * float(i) / 20, v.shut = 0.2f;
                const float in = (go[0] + (go[1] - go[0]) * smooth(v.way())) * kDeg;
                CHECK(a.pose(s, ring, v, raised(in), t, 1, collar, his), "posed");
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
        // on the gear lever: the palm on the knob, the fingers round it, and nothing wrung; and the way there and back
        {
            Ring r = ring;
            r.knob = m.w.middle + Vec{k ? 0.40f : -0.40f, 0.037f, -0.10f};
            const Tune tk = a.forKnob(t);
            Hand v;
            v.leg = Hand::LEVER, v.at = Hands::outAt(k, -50 * kDeg);
            m.mem = was;
            CHECK(a.pose(s, r, v, 0, t, 1, collar, his), "posed");
            const Place hand = Bones::read(s.object(a.hand));
            CHECK(a.shorts < 0.016f, "%s: he reaches it: %.3f m short", who, a.shorts);
            CHECK(length(on(hand, a.through(tk)) - r.knob) < 0.003f + a.shorts, "%s: the knob is in his hand: %.4f m off", who, length(on(hand, a.through(tk)) - r.knob));
            CHECK(turn(hand.q, a.palm).z < -0.75f, "the palm is down: %.2f", turn(hand.q, a.palm).z);
            CHECK(a.twisted > -60 * kDeg && a.twisted < 120 * kDeg, "no forearm is wrung: %.0f", a.twisted / kDeg);
            for (int f = 1; f < 5; f++) {
                const Place b = Bones::read(s.object(m.finger[k][f][2]));
                CHECK(b.t.z < hand.t.z && b.t.y > r.knob.y - 0.01f, "%s: finger %d comes down over the front of it", who, f);
            }
            const Vec lies = hand.t;
            for (const auto leg : {Hand::THERE, Hand::BACK}) for (float in : {48.f, 150.f}) {
                v = Hand(), v.leg = leg, v.moves = true, v.takes = 0.3f, v.wide = v.rise = 1, v.above = false;
                v.from = v.aims = v.to = Hands::outAt(k, in * kDeg);
                a.had = {};
                Vec before, first, end;
                for (int i = 0; i <= 30; i++) {
                    m.mem = was, v.gone = v.takes * float(i) / 30;
                    CHECK(a.pose(s, r, v, raised(in * kDeg), t, 1, collar, his), "posed");
                    const Vec at = Bones::read(s.object(a.hand)).t;
                    if (i) CHECK(length(at - before) < 0.05f, "%s: no jump on the way: %.3f m at %d", who, length(at - before), i);
                    else first = at;
                    before = end = at;
                }
                CHECK(length((leg == Hand::THERE ? end : first) - lies) < 0.03f, "the lever's end of it is the lever: %.3f m", length((leg == Hand::THERE ? end : first) - lies));
            }
        }
        // he sways: the hand stays
        m.mem = was;
        h.at = h.home = Hands::outAt(k, 48 * kDeg);
        Place c = collar;
        c.t = c.t + Vec{0.04f, 0.02f, 0};
        CHECK(a.pose(s, ring, h, 0, t, 1, c, his), "posed");
        CHECK(length(on(Bones::read(s.object(a.hand)), a.through(t)) - ring.point(h.at)) < 0.002f, "he sways, the hand stays");
        // done again on what it left it is the same: nothing adds up
        const std::vector<uint8_t> once = m.mem;
        for (int i = 0; i < 5; i++) a.pose(s, ring, h, 0, t, 1, c, his);
        float off = 0;
        for (int b = 0; b < s.n; b++) off = std::max(off, length(Bones::read(s.object(b)).t - Bones::read(once.data() + (s.object(b) - s.at)).t));
        CHECK(off < 1e-5f, "over our own pose it stays: %.6f", off);
        // half way in, and what isn't a number
        m.mem = was;
        a.pose(s, ring, h, 0, t, 1, collar, his);
        const Vec full = Bones::read(s.object(a.hand)).t;
        m.mem = was;
        a.pose(s, ring, h, 0, t, 0.5f, collar, his);
        CHECK(length(Bones::read(s.object(a.hand)).t - mix(his.t, full, 0.5f)) < 0.06f, "half of the way");
        m.mem = was;
        CHECK(!a.pose(s, ring, h, 0, t, 1, {{}, {NAN, 0, 0}}, his), "no number, no arm");
        Ring none = ring;
        none.w.middle.x = NAN;
        CHECK(!a.pose(s, none, h, 0, t, 1, collar, his) && m.mem == was, "nor a wheel that is nowhere");
    }
}

// Arms that cross: the one that came last passes over the other
static void crossed() {
    Man m;
    const Bones s = m.bones();
    const Ring ring = m.ring();
    const Tune t;
    const std::vector<uint8_t> was = m.mem;
    Arm a[2];
    Place collar[2], his[2];
    for (int k = 0; k < 2; k++) {
        a[k].find(k, s.n, m.arm[k][1], m.arm[k][2], m.arm[k][3], [&](int b) { return m.parent[size_t(b)]; });
        a[k].learn(s, 1), a[k].study([&](int i) { return a[k].base[i]; });
        collar[k] = Bones::read(s.object(a[k].collar)), his[k] = Bones::read(s.object(a[k].hand));
    }
    static const float kAt[4][2] = {{160, 75}, {75, 160}, {140, 110}, {110, 140}};
    for (const auto& in : kAt) {
        const int upper = in[0] > in[1] ? 1 : 0;  // (the one that reached across last isn't as far over yet)
        float gap = 9;
        for (int i = 0; i < 40; i++) {
            m.mem = was;
            Arm::Plan p[2];
            for (int k = 0; k < 2; k++) {
                Hand h;
                h.at = Hands::outAt(k, in[k] * kDeg);
                p[k] = a[k].plan(ring, h, raised(in[k] * kDeg) * (k == upper ? 1 : 0.55f) + (k == upper ? 0.25f : 0), t, 1, collar[k], his[k]);
                CHECK(p[k].ok, "planned");
            }
            Arm::apart(a, p, m.w.axis, upper, 1 / 60.f);
            for (int k = 0; k < 2; k++) {
                CHECK(a[k].put(s, p[k], t), "posed");
                const Vec holds = on(Bones::read(s.object(a[k].hand)), a[k].through(t));
                CHECK(length(holds - ring.point(Hands::outAt(k, in[k] * kDeg))) < 0.006f, "a hand that holds the rim stays on it: %.4f", length(holds - ring.point(Hands::outAt(k, in[k] * kDeg))));
            }
        }
        for (int i = 0; i <= 20; i++) for (int j = 0; j <= 20; j++) {
            const auto along = [&](int k, int n) { return mix(Bones::read(s.object(a[k].fore)).t, Bones::read(s.object(a[k].hand)).t, float(n) / 20); };
            gap = std::min(gap, length(along(0, i) - along(1, j)));
        }
        CHECK(gap > 0.045f, "%.0f over %.0f: the forearms don't go through each other: %.3f m", in[0], in[1], gap);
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
    wheel(), hands(), shifts(), arms(), crossed();
    printf("%s: %d checks, %d failed\n", g_bad ? "FAIL" : "PASS", g_n, g_bad);
    return g_bad != 0;
}
