// Tests neckfx.h by itself: the in-car view's head, frame by frame, from a car's places alone, as the plugin has them.
//   g++ -std=c++17 -I plugin plugin/test/neck_test.cpp -o build/neck_test && build/neck_test
#include <cstdio>
#include <cstring>
#include <random>
#include <vector>

#include "../neckfx.h"
#include "neckfx_was.h"

using neckfx::Vec;

static int g_failed, g_passed;
#define CHECK(c, ...)                                         \
    do {                                                      \
        const bool ok_ = (c);                                 \
        (ok_ ? g_passed : g_failed)++;                        \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__); \
        if (!ok_) printf(" (line %d)", __LINE__);             \
        printf("\n");                                         \
    } while (0)

static double degrees(double look) { return std::atan(look) * 57.29578; }

// A car on flat ground, moved a millisecond at a time and looked at once a frame: where it is and how it stands is
// all the rule gets, as in the game. WAY is the way it travels, SLIDE how far its nose is turned off that (+: the car
// goes to the right of its nose), BEND 1 / the radius of its path (+ to the right).
struct Car {
    double x = 0, y = 0, z = 0, way = 0, slide = 0, speed = 0, bend = 0;
    double push = 0;                    // m/s2 along its way
    double shake = 0;                   // m/s: how hard the ground shakes it, every way
    double knock = 0, knockLeft = 0;    // a blow from the side: m/s, and the seconds it is still being dealt over
    double hop = 0, hopLeft = 0;        // and from below: m/s, for so long
    bool turnsNose = false;             // a blow turns the way it travels and the nose with it (a rut), not the way alone
    std::mt19937 rng{4};
    double shakeS = 0, shakeF = 0, shakeU = 0;

    void blow(double ms, double over = 0.04) { knock = ms, knockLeft = knockOver = over; }
    // A hump: the body goes up HEIGHT metres and comes down again, over SECONDS, evenly.
    void hump(double height, double seconds) { humpHigh = height, humpOver = seconds, humpAt = 0; }
    // A knock from below: UP m/s for one go of SECONDS (a wheel on a stone).
    void bump(double ms, double over) { hop = ms, hopLeft = over; }
    void go(double seconds) {
        std::normal_distribution<double> n(0, 1);
        const int steps = std::max(1, int(std::ceil(seconds / 0.001 - 1e-9)));
        const double h = seconds / steps;  // (a frame is gone over in whole steps, so the car goes as far as the frame is long)
        for (int i = 0; i < steps; i++) {
            speed = std::max(0.0, speed + push * h);
            way += bend * speed * h;
            if (knockLeft > 0) {
                const double part = knock * std::min(h, knockLeft) / knockOver / std::max(speed, 3.0);
                way += part, knockLeft -= h;
                if (!turnsNose) slide += part;
            }
            double up = 0;
            if (hopLeft > 0) up += hop * std::min(h, hopLeft) / h, hopLeft -= h;
            if (humpAt < humpOver) {
                const double a = humpAt, b = std::min(humpAt + h, humpOver);
                up += humpHigh / 2 * (std::cos(6.283185307 * a / humpOver) - std::cos(6.283185307 * b / humpOver)) / h;
                humpAt = b;
            }
            const double k = h / 0.04, sd = std::sqrt(2 * k);
            shakeS += -shakeS * k + shake * sd * n(rng), shakeF += -shakeF * k + shake * sd * n(rng);
            shakeU += -shakeU * k + shake * sd * n(rng);
            const double nose = way - slide;
            x += (std::sin(way) * speed + shakeS * std::cos(nose) + shakeF * std::sin(nose)) * h;
            y += (std::cos(way) * speed - shakeS * std::sin(nose) + shakeF * std::cos(nose)) * h;
            z += (up + shakeU) * h;
        }
    }
    Vec right() const { return {float(std::cos(way - slide)), float(-std::sin(way - slide)), 0}; }
    Vec forward() const { return {float(std::sin(way - slide)), float(std::cos(way - slide)), 0}; }
    double knockOver = 0.04, humpHigh = 0, humpOver = 0, humpAt = 0;
};

// The rule as it is and as it was, given the same car on the same frames.
struct Both {
    neckfx::Ride ride;
    neckfx::Neck neck;
    neckfx_was::Ride rideWas;
    neckfx_was::Neck neckWas;
    neckfx::Settings s;
    neckfx_was::Settings w;
    float reach = 20;
    neckfx::Lean now;
    neckfx_was::Lean was;
    neckfx::Car in;
    double px = 0, py = 0, pz = 0;
    bool first = true;

    void rally() {  // his settings on Dec 31: the preset "Rally"
        s.slideLook = 0.6f, s.slideSpeed = 1.5f, s.slideFrom = 0.75f, s.roadLook = 0.6f, s.roadSpeed = 1.5f, reach = 15;
        s.lean = 0.75f, s.tilt = 0.5f, s.push = 0.75f, s.bumps = 1.5f;
        same();
    }
    void same() {  // what the old rule knows of the settings
        w.slideLook = s.slideLook, w.roadLook = s.roadLook, w.steerLook = s.steerLook, w.lean = s.lean, w.tilt = s.tilt;
        w.push = s.push, w.bumps = s.bumps, w.seatUp = s.seatUp, w.seatForward = s.seatForward;
        w.slideSpeed = s.slideSpeed, w.steerSpeed = s.steerSpeed, w.roadSpeed = s.roadSpeed, w.slideFrom = s.slideFrom;
        w.rigid = s.rigid;
    }
    void frame(Car& c, double dt) {
        c.go(dt);
        const Vec up{0, 0, 1};
        if (first) {
            first = false, px = c.x, py = c.y, pz = c.z;
            ride.start(c.right()), rideWas.start(c.right());
            return;
        }
        const Vec moved{float(c.x - px), float(c.y - py), float(c.z - pz)};
        px = c.x, py = c.y, pz = c.z;
        in = ride.car(moved, c.right(), c.forward(), up, float(dt), reach, s.smooth);
        now = neck.step(in, s);
        was = neckWas.step(rideWas.car(moved, c.right(), c.forward(), up, float(dt), reach), w);
    }
    void run(Car& c, double seconds, double fps = 46) {
        for (int i = 0; i < int(seconds * fps + 0.5); i++) frame(c, 1 / fps);
    }
};

// What a look does over some frames: the biggest step, the biggest change of step from one frame to the next, and
// how unevenly it went (neckfx::Uneven's measure, as the plugin logs it).
struct Seen {
    double step = 0, change = 0, least = 1e9, most = -1e9;
    neckfx::Uneven uneven;
    double last = 0, lastStep = 0;
    int n = 0;
    void add(double look, double dt = 1 / 46.0) {
        const double d = degrees(look);
        uneven.add(float(d), float(dt));
        if (n >= 1) step = std::max(step, std::fabs(d - last));
        if (n >= 2) change = std::max(change, std::fabs(d - last - lastStep));
        lastStep = d - last, last = d, n++;
        least = std::min(least, d), most = std::max(most, d);
    }
    double rough() const { return uneven.rough(); }
};

int main() {
    // ---- smoothing 0: the rule as it was, to the last bit
    {
        std::mt19937 rng(12345);
        std::uniform_real_distribution<float> u(-1, 1);
        long frames = 0, differ = 0;
        for (int ride = 0; ride < 200; ride++) {
            neckfx::Ride now;
            neckfx::Neck neckNow;
            neckfx_was::Ride was;
            neckfx_was::Neck neckWas;
            Both b;
            b.s.smooth = 0;
            b.s.slideLook = 0.1f + 0.9f * std::fabs(u(rng)), b.s.roadLook = std::fabs(u(rng));
            b.s.steerLook = ride % 3 ? 0 : 2 * std::fabs(u(rng));
            b.s.lean = 1 + u(rng), b.s.tilt = 1 + u(rng), b.s.push = 1 + u(rng), b.s.bumps = 1 + u(rng);
            b.s.slideSpeed = 0.25f + 4 * std::fabs(u(rng)), b.s.steerSpeed = 0.25f + 4 * std::fabs(u(rng));
            b.s.roadSpeed = 0.25f + 4 * std::fabs(u(rng)), b.s.slideFrom = 1 + u(rng), b.s.rigid = ride % 5 == 0;
            b.same();
            float head = u(rng) * 3, speed = 0, slip = 0, turn = 0;
            Vec right{std::cos(head), -std::sin(head), 0}, forward{std::sin(head), std::cos(head), 0};
            const Vec up{0, 0, 1};
            now.start(right), was.start(right);
            const float reach = 10 + 30 * std::fabs(u(rng));
            for (int f = 0; f < 1500; f++, frames++) {
                const float dt = 0.004f + 0.03f * std::fabs(u(rng)) + (f % 97 == 0 ? 0.1f : 0);
                if (f % 60 == 0) turn = u(rng) * 1.5f;
                speed = std::max(0.f, speed + u(rng) * 0.8f + (f < 300 ? 0.2f : f > 1200 ? -0.3f : 0));
                slip = std::clamp(slip + u(rng) * 0.05f, -1.2f, 1.2f);
                head += turn * dt;
                right = {std::cos(head), -std::sin(head), 0}, forward = {std::sin(head), std::cos(head), 0};
                const float way = head + slip;
                Vec moved{std::sin(way) * speed * dt + u(rng) * 0.002f, std::cos(way) * speed * dt + u(rng) * 0.002f,
                          u(rng) * 0.003f};
                if (f % 411 == 0) moved = moved * 500.f;  // put somewhere else
                neckfx::Car a = now.car(moved, right, forward, up, dt, reach, 0);
                neckfx_was::Car o = was.car(moved, right, forward, up, dt, reach);
                a.lookMix = o.lookMix = f % 200 < 150 ? 1.f : 0.3f;
                const bool sameCar = a.dt == o.dt && a.side == o.side && a.speed == o.speed && a.gSide == o.gSide &&
                                     a.gUp == o.gUp && a.gForward == o.gForward && a.roadSide == o.roadSide &&
                                     a.roadForward == o.roadForward && a.steer == o.steer && a.tyreSide == o.tyreSide &&
                                     a.tyreSpeed == o.tyreSpeed && a.teleported == o.teleported;
                const neckfx::Lean la = neckNow.step(a, b.s);
                const neckfx_was::Lean lb = neckWas.step(o, b.w);
                // (a camera fixed to the car no longer looks: the one thing that isn't as it was)
                const bool sameLean = (b.s.rigid ? la.lookSide == 0 : la.lookSide == lb.lookSide) && la.lookUp == lb.lookUp && la.tiltSide == lb.tiltSide &&
                                      la.moveSide == lb.moveSide && la.moveUp == lb.moveUp && la.moveForward == lb.moveForward;
                if (!sameCar || !sameLean) differ++;
            }
        }
        CHECK(differ == 0 && frames == 300000, "smoothing 0, no inertia: the rule as it was, to the last bit, on %ld frames of every kind (%ld differ)",
              frames, differ);
    }

    // ---- held steady, the look is as far as it was
    {
        Both b;
        Car c;
        c.speed = 22, c.bend = 1 / 60.0;  // a bend of 60 m at 80 km/h: 0.82 G
        b.run(c, 8);
        CHECK(std::fabs(degrees(b.now.lookSide) - degrees(b.was.lookSide)) < 0.02 && degrees(b.now.lookSide) > 4,
              "a bend held: the head looks %.2f degrees into it, %.2f before", degrees(b.now.lookSide), degrees(b.was.lookSide));
        CHECK(std::fabs(b.now.moveSide - b.was.moveSide) < 2e-5f && std::fabs(b.now.tiltSide - b.was.tiltSide) < 2e-5f,
              "and leans as far (%.2f mm)", double(b.now.moveSide) * 1000);
        CHECK(std::fabs(b.ride.bend() - 22 * 22 / 60.0) < 0.05, "the bend's push as the road look has it: %.2f m/s2 of %.2f",
              double(b.ride.bend()), 22 * 22 / 60.0);
        Both d;
        Car e;
        e.speed = 15, e.slide = -0.6;
        d.run(e, 8);
        CHECK(std::fabs(degrees(d.now.lookSide) - degrees(d.was.lookSide)) < 0.02 && degrees(d.now.lookSide) < -10,
              "a slide held: %.2f degrees, %.2f before", degrees(d.now.lookSide), degrees(d.was.lookSide));
        Both f;
        f.s.roadLook = 0, f.s.steerLook = 1.2f, f.same();
        Car g;
        g.speed = 12, g.bend = 1 / 14.0;
        f.run(g, 8);
        CHECK(std::fabs(degrees(f.now.lookSide) - degrees(f.was.lookSide)) < 0.02 && degrees(f.now.lookSide) > 1,
              "steering following, track following off: %.2f degrees, %.2f before", degrees(f.now.lookSide),
              degrees(f.was.lookSide));
    }

    // ---- a look sets off softly, and is there as soon
    {
        // (the car is straight, then all at once in a slide, in a bend or steering: what the look goes to jumps)
        const auto swing = [](int kind, float pace, double fps, bool rally) {
            Both b;
            if (rally) b.rally();
            b.s.slideSpeed = b.s.roadSpeed = b.s.steerSpeed = pace;
            if (kind == 2) b.s.roadLook = 0, b.s.steerLook = 0.7f;
            b.same();
            Car c;
            c.speed = kind == 2 ? 12 : 20;
            b.run(c, 4, fps);
            struct Out { std::vector<double> now, was; } o;
            const auto note = [&] { o.now.push_back(degrees(b.now.lookSide)), o.was.push_back(degrees(b.was.lookSide)); };
            note(), note();  // (two frames from before it, so that the first step and its change count)
            if (kind == 0) c.slide = 0.7;
            else c.bend = kind == 2 ? 1 / 14.0 : 1 / 45.0;
            for (int i = 0; i < int(5 * fps); i++) b.frame(c, 1 / fps), note();
            return o;
        };
        const auto when = [](const std::vector<double>& x, double share, double fps) {
            for (size_t i = 2; i < x.size(); i++)
                if (std::fabs(x[i]) >= share * std::fabs(x.back())) return double(i - 1) / fps;
            return 99.0;
        };
        const auto jerk = [](const std::vector<double>& x) {
            double most = 0;
            for (size_t i = 2; i < x.size(); i++) most = std::max(most, std::fabs(x[i] - 2 * x[i - 1] + x[i - 2]));
            return most;
        };
        const char* names[] = {"a slide", "a bend", "the wheels"};
        for (int kind = 0; kind < 3; kind++) {
            const auto o = swing(kind, 1.5f, 46, kind < 2);
            const double first = std::fabs(o.now[2] - o.now[1]), firstWas = std::fabs(o.was[2] - o.was[1]);
            CHECK(std::fabs(o.now.back() - o.was.back()) < 0.05 && std::fabs(o.now.back()) > 2,
                  "%s all at once: the look ends at %.2f degrees, %.2f before", names[kind], o.now.back(), o.was.back());
            CHECK(when(o.now, 0.5, 46) <= when(o.was, 0.5, 46) + 0.07 && when(o.now, 0.9, 46) <= when(o.was, 0.9, 46),
                  "  half-way after %.2f s (%.2f before), nine tenths after %.2f s (%.2f)", when(o.now, 0.5, 46),
                  when(o.was, 0.5, 46), when(o.now, 0.9, 46), when(o.was, 0.9, 46));
            CHECK(jerk(o.now) < jerk(o.was) * 0.6 && first < firstWas * 0.6,
                  "  its first frame goes %.3f degrees (%.3f before), and its step never changes by more than %.3f from one frame to the next (%.3f)",
                  first, firstWas, jerk(o.now), jerk(o.was));
        }
        // the same at every frame rate
        double at[4];
        const double rates[] = {30, 46, 60, 144};
        for (int n = 0; n < 4; n++) at[n] = swing(0, 1.5f, rates[n], true).now[1 + size_t(rates[n] * 0.5 + 0.5)];
        CHECK(std::fabs(at[0] - at[1]) < 0.12 * std::fabs(at[1]) && std::fabs(at[2] - at[1]) < 0.06 * std::fabs(at[1]) &&
              std::fabs(at[3] - at[1]) < 0.08 * std::fabs(at[1]),
              "half a second into a slide: %.2f, %.2f, %.2f and %.2f degrees at 30, 46, 60 and 144 frames a second", at[0], at[1],
              at[2], at[3]);
        // a quick look on a long frame: no frame goes further than it did before
        bool further = false;
        for (float pace : {1.f, 2.5f, 4.f, 8.f})
            for (double fps : {20.0, 30.0, 46.0})
                for (int kind = 0; kind < 3; kind++) {
                    const auto o = swing(kind, pace, fps, false);
                    further = further || std::fabs(o.now[2]) > std::fabs(o.was[2]) * 1.001 + 1e-4;
                    for (size_t i = 3; i < o.now.size(); i++)  // and never past where it goes
                        further = further || std::fabs(o.now[i]) > std::max(std::fabs(o.now.back()), std::fabs(o.was[i])) * 1.25 + 0.05;
                }
        CHECK(!further, "a quick look on long frames (speeds up to 800 %%, down to 20 frames a second): no first frame goes further than before, none overshoots");
        // softer and slower past 1, between the two under it
        const auto half = [&](float smooth) {
            Both b;
            b.s.smooth = smooth;
            Car c;
            c.speed = 20;
            b.run(c, 4);
            c.bend = 1 / 45.0;
            double first = 0;
            std::vector<double> x;
            for (int i = 0; i < 230; i++) {
                b.frame(c, 1 / 46.0), x.push_back(degrees(b.now.lookSide));
                if (i == 0) first = x[0];
            }
            struct R { double first, when; };
            return R{first, when(x, 0.5, 46)};
        };
        const auto h0 = half(0), h05 = half(0.5f), h1 = half(1), h2 = half(2);
        CHECK(h0.first > h05.first && h05.first > h1.first && h1.first > h2.first && h2.when > h1.when + 0.08,
              "smoothing 0, 50, 100 and 200 %%: the first frame of a look goes %.3f, %.3f, %.3f and %.3f degrees; at 200 it is half-way after %.2f s, not %.2f",
              h0.first, h05.first, h1.first, h2.first, h2.when, h1.when);
    }

    // ---- bumps: a blow is not a bend
    {
        // straight on at 90 km/h, a rut knocks the car 2.5 m/s sideways over two frames and it comes straight back
        Both b;
        b.rally();
        Car c;
        c.speed = 25, c.turnsNose = true;
        b.run(c, 4);
        Seen now, was;
        now.add(b.now.lookSide), was.add(b.was.lookSide);
        c.blow(2.5), b.frame(c, 1 / 46.0), now.add(b.now.lookSide), was.add(b.was.lookSide);
        b.frame(c, 1 / 46.0), now.add(b.now.lookSide), was.add(b.was.lookSide);
        c.blow(-2.5);
        for (int i = 0; i < 92; i++) b.frame(c, 1 / 46.0), now.add(b.now.lookSide), was.add(b.was.lookSide);
        CHECK(was.most - was.least > 3 && now.most - now.least < 0.25 * (was.most - was.least),
              "a rut knocks the car aside and back: the look swings %.2f degrees, %.2f before", now.most - now.least,
              was.most - was.least);
        CHECK(now.step < 0.2 * was.step && now.change < 0.12 * was.change,
              "  its biggest step %.2f degrees a frame (%.2f before), and that step changes by %.3f at the most (%.3f)", now.step,
              was.step, now.change, was.change);
        // a blow that lasts: the car goes another way from now on, and the head turns to it, without the lunge
        Both d;
        d.rally();
        Car e;
        e.speed = 25;
        d.run(e, 4);
        Seen n2, w2;
        n2.add(d.now.lookSide), w2.add(d.was.lookSide);
        e.blow(3);
        for (int i = 0; i < 138; i++) d.frame(e, 1 / 46.0), n2.add(d.now.lookSide), w2.add(d.was.lookSide);
        CHECK(std::fabs(degrees(d.now.lookSide) - degrees(d.was.lookSide)) < 0.3 && std::fabs(degrees(d.now.lookSide)) > 1,
              "a blow that turns the car's way for good: the head ends %.2f degrees round, %.2f before", degrees(d.now.lookSide),
              degrees(d.was.lookSide));
        CHECK(n2.step < 0.45 * w2.step && n2.most - n2.least < (w2.most - w2.least) * 1.02,
              "  on the way its biggest step is %.2f degrees a frame, %.2f before, and it swings no further (%.2f, %.2f)", n2.step,
              w2.step, n2.most - n2.least, w2.most - w2.least);
        CHECK(std::fabs(b.ride.bend()) < 2.5 * 9.81 + 0.01 && std::fabs(d.ride.bend()) < 2.5 * 9.81 + 0.01,
              "the bend's push never past what tyres hold");

        // from below. A wheel on a stone knocks the body up 12 mm within a frame: before, the head went up on that
        // frame and was back on the next, a flicker; a hump the car rides over lifts it as it did.
        const auto second = [](const std::vector<double>& x) {
            double most = 0;
            for (size_t i = 2; i < x.size(); i++) most = std::max(most, std::fabs(x[i] - 2 * x[i - 1] + x[i - 2]));
            return most;
        };
        const auto top = [](const std::vector<double>& x) {
            double most = 0;
            for (double v : x) most = std::max(most, std::fabs(v));
            return most;
        };
        for (int kind = 0; kind < 2; kind++) {
            Both f;
            f.rally();
            Car g;
            g.speed = 25;
            f.run(g, 4);
            std::vector<double> up{0, 0}, upWas{0, 0};
            if (kind == 0) g.bump(0.6, 0.02);
            else g.hump(0.05, 0.35);
            for (int i = 0; i < 60; i++)
                f.frame(g, 1 / 46.0), up.push_back(f.now.moveUp * 1000), upWas.push_back(f.was.moveUp * 1000);
            if (kind == 0)
                CHECK(top(upWas) > 1 && second(up) < 0.3 * second(upWas) && top(up) < 0.45 * top(upWas),
                      "a knock from below within a frame: the head goes %.2f mm at the most (%.2f before), and its step changes by %.2f mm from one frame to the next, not %.2f",
                      top(up), top(upWas), second(up), second(upWas));
            else
                CHECK(top(upWas) > 1 && top(up) > 0.85 * top(upWas) && top(up) < 1.1 * top(upWas) && second(up) < 0.6 * second(upWas),
                      "a hump the car rides over: the head goes %.2f mm at the most (%.2f before), its step changing by %.3f mm a frame at the most (%.3f)",
                      top(up), top(upWas), second(up), second(upWas));
        }
    }

    // ---- turning on rough ground: the look is even
    {
        const auto drive = [](double shake, double speed, double seconds, float smooth = 1) {
            Both b;
            b.rally();
            b.s.smooth = smooth;
            Car c;
            c.speed = speed, c.shake = shake;
            b.run(c, 3);
            struct Out { Seen now, was; } o;
            for (int i = 0; i < int(seconds * 46); i++) {
                const double t = i / 46.0;
                c.bend = std::sin(t * 0.9) / 50.0, c.slide = 0.12 * std::sin(t * 1.7);  // bends and slides, one into the next
                const double dt = 1 / 46.0 * (1 + 0.05 * std::sin(i * 1.3));
                b.frame(c, dt), o.now.add(b.now.lookSide, dt), o.was.add(b.was.lookSide, dt);
            }
            return o;
        };
        const auto fast = drive(0.006, 25, 40);
        CHECK(fast.was.rough() > 0.01 && fast.now.rough() < 0.35 * fast.was.rough(),
              "bends and slides at 90 km/h on ground that shakes the car by 6 mm/s: the look goes unevenly by %.4f degrees a frame, %.4f before",
              fast.now.rough(), fast.was.rough());
        CHECK(fast.now.most - fast.now.least > 0.8 * (fast.was.most - fast.was.least),
              "  and swings as far: %.1f degrees from side to side, %.1f before", fast.now.most - fast.now.least,
              fast.was.most - fast.was.least);
        const auto slow = drive(0.006, 6, 40);
        CHECK(slow.was.rough() > 0.05 && slow.now.rough() < 0.1 * slow.was.rough(),
              "the same at 22 km/h, where a little push is a tight bend: %.4f degrees a frame, %.4f before", slow.now.rough(),
              slow.was.rough());
        const auto calm = drive(0, 25, 40);
        CHECK(calm.now.rough() <= calm.was.rough() * 1.05 + 1e-4, "on ground that doesn't shake it: %.4f, %.4f before", calm.now.rough(),
              calm.was.rough());
        const auto more = drive(0.006, 25, 40, 2), less = drive(0.006, 25, 40, 0.5f);
        CHECK(more.now.rough() < fast.now.rough() && fast.now.rough() < less.now.rough() && less.now.rough() < fast.was.rough(),
              "smoothing 50, 100 and 200 %%: %.4f, %.4f and %.4f", less.now.rough(), fast.now.rough(), more.now.rough());
    }

    // ---- braking: the head isn't cut back at walking pace
    {
        Both b;
        b.rally();
        Car c;
        c.speed = 25;
        b.run(c, 4);
        c.push = -9;  // 0.92 G
        double jump = 0, jumpWas = 0, look = 0, lookWas = 0, most = 0;
        float last = 0, lastWas = 0, lastUp = 0, lastUpWas = 0;
        for (int i = 0; i < 46 * 8; i++) {
            if (c.speed <= 0) c.push = 0;
            b.frame(c, 1 / 46.0);
            most = std::max(most, double(b.now.moveForward));
            if (i > 0) {
                jump = std::max(jump, double(std::fabs(b.now.moveForward - last)));
                jumpWas = std::max(jumpWas, double(std::fabs(b.was.moveForward - lastWas)));
                look = std::max(look, std::fabs(degrees(b.now.lookUp) - degrees(lastUp)));
                lookWas = std::max(lookWas, std::fabs(degrees(b.was.lookUp) - degrees(lastUpWas)));
            }
            last = b.now.moveForward, lastWas = b.was.moveForward, lastUp = b.now.lookUp, lastUpWas = b.was.lookUp;
        }
        CHECK(most > 0.003 && jumpWas > 0.002 && jump < 0.0006 && jump < 0.2 * jumpWas,
              "braking to a stop: the head is %.1f mm forward, and moves %.2f mm a frame at the most on its way back (%.2f before, cut at walking pace)",
              most * 1000, jump * 1000, jumpWas * 1000);
        CHECK(look < 0.25 * lookWas, "  the view nods by %.3f degrees a frame at the most, %.3f before", look, lookWas);
        const float left = std::max({std::fabs(b.now.lookSide), std::fabs(b.now.lookUp), std::fabs(b.now.tiltSide),
                                     std::fabs(b.now.moveSide), std::fabs(b.now.moveUp), std::fabs(b.now.moveForward)});
        CHECK(left < 1e-5f, "standing for a few seconds: nothing left of it (%.2g)", double(left));
        // and it is the same push as before above walking pace
        Both d;
        d.rally();
        Car e;
        e.speed = 30, e.push = -8;
        d.run(e, 2.5);
        CHECK(std::fabs(d.now.moveForward - d.was.moveForward) < 1e-6f && d.now.moveForward > 0.003f,
              "braking, above walking pace: the head forward as before (%.2f mm)", double(d.now.moveForward) * 1000);
        // pulling away from rest is as it was too
        Both f;
        f.rally();
        Car g;
        f.run(g, 1);
        g.push = 5;
        f.run(g, 3);
        CHECK(std::fabs(f.now.moveForward - f.was.moveForward) < 1e-6f && f.now.moveForward < -0.001f,
              "pulling away: the head back as before (%.2f mm)", double(f.now.moveForward) * 1000);
    }

    // ---- by inertia: the head as a weight on a neck
    {
        const auto inert = [](Both& b) {
            b.s = neckfx::Settings();
            b.s.inertia = 1, b.s.slideLook = 0.6f, b.s.slideSpeed = 1.5f, b.s.slideFrom = 0.75f, b.s.roadLook = 0, b.s.steerLook = 0;
            // (big enough to measure how the neck gives; what a car has as built is checked by itself, below)
            b.s.tune.brake = 0.025f, b.s.tune.power = 0.012f, b.s.tune.nod = 0.017f, b.s.tune.bob = 0.015f;
            b.same();
        };
        // the heading of the view in the world: the car's and the look
        const auto heading = [](const Car& c, const Both& b) { return (c.way - c.slide) + std::atan(double(b.now.lookSide)); };

        // The nose is thrown round by 6 degrees within a frame (a kerb, a hit): the world doesn't jump past with it
        {
            Both b;
            inert(b);
            b.s.tune.hold = 1, b.same();
            Car c;
            c.speed = 20;
            b.run(c, 3);
            const double before = heading(c, b);
            c.way += 0.105, b.frame(c, 1 / 46.0);
            const double first = heading(c, b) - before;
            std::vector<double> view{0, first};
            for (int i = 0; i < 46; i++) b.frame(c, 1 / 46.0), view.push_back(heading(c, b) - before);
            CHECK(first < 0.2 * 0.105 && first > 0 && std::fabs(view.back() - 0.105) < 0.002,
                  "the nose thrown 6 degrees round within a frame: the view turns %.2f degrees on that frame, and is round with it a second on (%.2f)",
                  first * 57.29578, view.back() * 57.29578);
            double most = 0;
            for (size_t i = 1; i < view.size(); i++) most = std::max(most, view[i] - view[i - 1]);
            CHECK(most < 0.3 * 0.105, "  no frame of the view turns more than %.2f degrees", most * 57.29578);
        }
        // A car twitched left and right by the stick: the view's turning is even where the car's isn't
        {
            Both b;
            inert(b);
            Car c;
            c.speed = 22;
            b.run(c, 3);
            Seen car, view;
            std::mt19937 rng(3);
            std::uniform_real_distribution<double> u(-1, 1);
            for (int i = 0; i < 46 * 20; i++) {
                if (i % 4 == 0) c.bend = (std::sin(i / 46.0 * 0.8) * 0.5 + 0.35 * u(rng)) / 22;  // (rad/s over the speed)
                b.frame(c, 1 / 46.0), car.add(std::tan(c.way)), view.add(std::tan(heading(c, b)));
            }
            CHECK(car.rough() > 0.05 && view.rough() < 0.4 * car.rough(),
                  "a car twitched left and right five times a second: the world goes past unevenly by %.3f degrees a frame, %.3f with a view bolted to the car",
                  view.rough(), car.rough());
        }
        // The same at any frame rate, and the look is behind the turn, never into the bend
        {
            double at[4], kept[4];
            const double rates[] = {30, 46, 60, 144};
            for (int n = 0; n < 4; n++) {
                Both b;
                inert(b);
                Car c;
                c.speed = 20;
                b.run(c, 3, rates[n]);
                c.bend = 0.6 / 20;  // the nose turns right at 0.6 rad/s from now on
                b.run(c, 0.25, rates[n]), at[n] = degrees(b.now.lookSide);
                b.run(c, 6, rates[n]), kept[n] = degrees(b.now.lookSide);
            }
            CHECK(at[1] < -1 && std::fabs(at[0] - at[1]) < 0.03 * std::fabs(at[1]) && std::fabs(at[2] - at[1]) < 0.03 * std::fabs(at[1]) &&
                  std::fabs(at[3] - at[1]) < 0.03 * std::fabs(at[1]),
                  "a quarter of a second into a turn to the right: the head is %.2f, %.2f, %.2f and %.2f degrees behind it at 30, 46, 60 and 144 frames a second",
                  at[0], at[1], at[2], at[3]);
            CHECK(std::fabs(kept[1] - (-0.3 * 0.07 * 0.6 * 57.29578)) < 0.05 && std::fabs(kept[0] - kept[3]) < 0.02,
                  "the car goes on turning: the view comes back to %.2f degrees behind (%.2f at 30 frames a second)", kept[1], kept[0]);
            // harder swung, further behind
            double behind[3];
            for (int n = 0; n < 3; n++) {
                Both b;
                inert(b);
                Car c;
                c.speed = 20;
                b.run(c, 3);
                c.bend = (0.5 + n * 0.75) / 20;
                double most = 0;
                for (int i = 0; i < 46; i++) b.frame(c, 1 / 46.0), most = std::min(most, degrees(b.now.lookSide));
                behind[n] = most;
            }
            CHECK(behind[0] < -0.8 && behind[1] < 2 * behind[0] && behind[2] < 1.4 * behind[1],
                  "swung round at 0.5, 1.25 and 2 rad/s: the head is up to %.1f, %.1f and %.1f degrees behind", behind[0], behind[1],
                  behind[2]);
            // parking: at a crawl the head goes with the car
            Both p;
            inert(p);
            Car q;
            q.speed = 0.9;
            p.run(q, 2);
            q.bend = 0.5 / 0.9;
            double most = 0;
            for (int i = 0; i < 92; i++) p.frame(q, 1 / 46.0), most = std::max(most, std::fabs(degrees(p.now.lookSide)));
            CHECK(most < 0.01, "at a crawl the head goes with the car (%.3f degrees)", most);
        }
        // It doesn't look at the road: in a bend, with every look of NeckFX's left on in the settings but the slide's
        {
            Both b;
            inert(b);
            Car c;
            c.speed = 22, c.bend = 1 / 60.0;
            double into = 0;
            for (int i = 0; i < 46 * 8; i++) b.frame(c, 1 / 46.0), into = std::max(into, degrees(b.now.lookSide));
            CHECK(into <= 0 && degrees(b.now.lookSide) > -0.6, "a bend to the right, held: the view never turns into it (%.2f degrees at the most, %.2f at the end)",
                  into, degrees(b.now.lookSide));
            CHECK(std::fabs(b.now.moveSide + 0.05f * std::tanh(0.015f * 0.8226f / 0.05f)) < 2e-4f && b.now.moveSide < -0.01f &&
                  std::fabs(b.now.tiltSide + 0.07f * std::tanh(0.017f * 0.8226f / 0.07f)) < 2e-4f,
                  "0.82 G to the right: the head leans %.1f mm out and tilts %.2f degrees", double(b.now.moveSide) * 1000,
                  degrees(b.now.tiltSide));
        }
        // A slide still swings it, as the drift camera swings (the one look it keeps)
        {
            Both b;
            inert(b);
            Car c;
            c.speed = 18, c.slide = -0.55;
            b.run(c, 6);
            CHECK(degrees(b.now.lookSide) < -10, "a slide held: the view is %.1f degrees round to where the car goes", degrees(b.now.lookSide));
        }
        // A slow car (his word, Jan 2: "there's no inertia, but it still turns the head"): the view stays ahead, in a turn on
        // full lock too, where the middle goes sideways with no tyre slipping; from Tune::full on it is the whole swing
        {
            const float axle = 1.35f;
            const auto corner = [&](double kmh, double turn, bool old) {  // rolling round a corner, turned in at once: the furthest the view goes
                Both b;
                inert(b);
                if (old) b.s.tune.slow = 0, b.s.tune.full = 0;
                neckfx::Neck n;
                double most = 0;
                for (int i = 0; i < 60; i++) {
                    neckfx::Car c;
                    c.dt = 1 / 60.f, c.speed = float(kmh / 3.6), c.turn = float(turn), c.side = c.turn * axle;
                    c.gSide = c.turn * c.speed / 9.81f;
                    most = std::max(most, std::fabs(degrees(n.step(c, b.s).lookSide)));
                }
                return most;
            };
            CHECK(corner(12, 1, false) < 0.05 && corner(18, 1, false) < 0.5 && corner(45, 1, false) > 2.5,
                  "turned in at 1 rad/s at 12, 18 and 45 km/h: the view goes %.2f, %.2f and %.2f degrees (%.2f at 18 with no slow end)",
                  corner(12, 1, false), corner(18, 1, false), corner(45, 1, false), corner(18, 1, true));
            const auto slid = [&](double kmh, double turn) {  // a slide held: where the view is after 4 s
                Both b;
                inert(b);
                neckfx::Neck n;
                double at = 0;
                for (int i = 0; i < 240; i++) {
                    neckfx::Car c;
                    c.dt = 1 / 60.f, c.speed = float(kmh / 3.6), c.side = -0.7f * c.speed, c.turn = float(turn);
                    n.step(c, b.s), at = degrees(n.look());
                }
                return at;
            };
            CHECK(std::fabs(slid(70, 0.5) + std::atan(0.6 * 0.7) * 57.29578) < 0.5 && std::fabs(slid(70, 0.5) - slid(70, 0)) < 0.01,
                  "a slide at 70 km/h: the view goes all the way it went, %.1f degrees", slid(70, 0.5));
            CHECK(std::fabs(slid(12, 0.5)) < 0.1, "the same slide run out to 12 km/h: the view is ahead again (%.2f degrees)", slid(12, 0.5));
        }
        // His Neck FX settings in Assetto Corsa (Jan 2): velocity 120 %, full from 50 km/h, filtering speed 10 %
        {
            const auto set = [&](Both& b) { inert(b), b.s.tune = neckfx::Tune(), b.s.velocity = 1.2f; };
            const auto held = [&](double kmh, double slide) {  // a slide held straight on: where the view ends
                Both b;
                set(b);
                Car c;
                c.speed = kmh / 3.6, c.slide = slide;
                b.run(c, 4);
                return degrees(b.now.lookSide);
            };
            const double some = held(70, 0.35), deep = held(70, 0.87), other = held(70, -0.87);
            CHECK(std::fabs(some - 10.8) < 1 && deep > 23 && deep < 30 && std::fabs(deep + other) < 0.2,
                  "his velocity 120 %%: 20 degrees sideways turns the view %.1f, 50 degrees %.1f (the other way %.1f)", some, deep, other);
            CHECK(std::fabs(held(12, 0.87)) < 0.1 && held(31, 0.87) > 0.3 * deep && held(31, 0.87) < 0.7 * deep && std::fabs(held(50, 0.87) - deep) < 0.3,
                  "the same 50 degrees at 12, 31 and 50 km/h: %.1f, %.1f and %.1f", held(12, 0.87), held(31, 0.87), held(50, 0.87));
            CHECK(std::fabs(held(60, 3.14159)) < 0.1, "backing up straight: the view stays ahead (%.2f degrees)", held(60, 3.14159));
            double most = 0;
            for (int i = -31; i <= 31; i++) most = std::max(most, std::fabs(held(80, i * 0.1)));
            CHECK(most < 52, "spun all the way round: never further than %.0f degrees", most);
            // thrown from one side to the other and over shaking ground: no jerk
            Both b;
            set(b);
            Car c;
            c.speed = 22, c.shake = 0.006;
            b.run(c, 3);
            Seen look;
            for (int i = 0; i < 46 * 12; i++) c.slide = 0.6 * std::sin(i / 46.0 * 2.5), b.frame(c, 1 / 46.0), look.add(b.neck.look());
            CHECK(look.most > 12 && look.least < -12 && look.rough() < 0.1,
                  "from one slide into the other: %.0f to %.0f degrees, unevenly by %.3f degrees a frame", look.least, look.most, look.rough());
            // reversing round on full lock at 10 km/h, which swung the view to one side in his clip of Jan 1
            neckfx::Neck n;
            double far = 0;
            for (int i = 0; i < 120; i++) {
                neckfx::Car r;
                r.dt = 1 / 60.f, r.speed = 2.8f, r.turn = 2, r.side = r.turn * 1.35f, r.ahead = -1;
                far = std::max(far, std::fabs(degrees(n.step(r, b.s).lookSide)));
            }
            CHECK(far < 0.1, "reversing round on full lock: the view stays ahead (%.2f degrees)", far);
        }
        // As built, braking, power and bumps hardly move the head (his word, Jan 2)
        {
            Both b;
            inert(b);
            b.s.tune = neckfx::Tune();
            Car c;
            c.speed = 30;
            b.run(c, 2);
            double ahead = 0, up = 0, nod = 0;
            const auto watch = [&](double seconds) {
                for (int i = 0; i < int(46 * seconds); i++) {
                    b.frame(c, 1 / 46.0), ahead = std::max(ahead, std::fabs(b.now.moveForward * 1000.0));
                    up = std::max(up, std::fabs(b.now.moveUp * 1000.0)), nod = std::max(nod, std::fabs(degrees(b.now.lookUp)));
                }
            };
            c.push = -9.81, watch(1.5), c.push = 4.9, watch(1.5), c.push = 0, c.hump(0.08, 0.5), watch(1);
            CHECK(ahead > 1 && ahead < 5 && up < 1 && nod < 0.2,
                  "braking at 1 G, pulling away, a hump: the head goes %.1f mm along, %.2f mm up or down and nods %.2f degrees", ahead, up, nod);
        }
        // Braking, power, and a stop: forward and down, back and up, and nothing cut
        {
            Both b;
            inert(b);
            Car c;
            c.speed = 30, c.push = -9.81;
            std::vector<double> ahead{0, 0};
            for (int i = 0; i < 85; i++) b.frame(c, 1 / 46.0), ahead.push_back(b.now.moveForward * 1000);
            CHECK(std::fabs(b.now.moveForward - 0.06f * std::tanh(0.025f / 0.06f)) < 3e-4f && b.now.lookUp < -0.014f && b.now.lookUp > -0.018f,
                  "braking at 1 G: the head is %.1f mm forward and the view %.2f degrees down", double(b.now.moveForward) * 1000,
                  degrees(b.now.lookUp));
            for (int i = 0; i < 46 * 6; i++) {
                if (c.speed <= 0) c.push = 0;
                b.frame(c, 1 / 46.0), ahead.push_back(b.now.moveForward * 1000);
            }
            double step = 0, change = 0;
            for (size_t i = 2; i < ahead.size(); i++)
                step = std::max(step, std::fabs(ahead[i] - ahead[i - 1])), change = std::max(change, std::fabs(ahead[i] - 2 * ahead[i - 1] + ahead[i - 2]));
            CHECK(step < 3.5 && change < 2 && std::fabs(ahead.back()) < 0.01,
                  "to a stop and standing: it moves %.2f mm a frame at the most, its step changes by %.2f mm, and it is back (%.3f mm)", step, change,
                  ahead.back());
            Both d;
            inert(d);
            Car e;
            d.run(e, 1);
            e.push = 4.905;
            d.run(e, 3);
            CHECK(d.now.moveForward < -0.004f && d.now.moveForward > -0.008f && d.now.lookUp > 0.003f,
                  "pulling away at half a G: the head is %.1f mm back and the view %.2f degrees up", double(d.now.moveForward) * 1000,
                  degrees(d.now.lookUp));
        }
        // Bumps: pressed down, softly
        {
            const auto second = [](const std::vector<double>& x) {
                double most = 0;
                for (size_t i = 2; i < x.size(); i++) most = std::max(most, std::fabs(x[i] - 2 * x[i - 1] + x[i - 2]));
                return most;
            };
            for (int kind = 0; kind < 2; kind++) {
                Both b;
                inert(b);
                Car c;
                c.speed = 25;
                b.run(c, 4);
                std::vector<double> up{0, 0};
                if (kind == 0) c.bump(0.6, 0.02);
                else c.hump(0.08, 0.5);
                double low = 0, high = 0;
                for (int i = 0; i < 80; i++) b.frame(c, 1 / 46.0), up.push_back(b.now.moveUp * 1000), low = std::min(low, up.back()), high = std::max(high, up.back());
                if (kind == 0)
                    CHECK(second(up) < 1.5 && low > -1.2 && low < -0.2, "a knock from below within a frame: the head dips %.2f mm, its step changing by %.2f mm a frame at the most",
                          -low, second(up));
                else
                    CHECK(low < -1 && high > 1.5 && second(up) < 0.5, "over a hump: pressed down %.1f mm going up it, %.1f mm light over the top, its step changing by %.2f mm a frame at the most",
                          -low, high, second(up));
            }
        }
        // A blow of 6 G from the side for two frames (a hit): the head goes, but nothing of it starts at once
        {
            Both b;
            inert(b);
            Car c;
            c.speed = 20;
            b.run(c, 3);
            std::vector<double> side{0, 0}, tilt{0, 0};
            c.blow(2.6, 0.043);
            for (int i = 0; i < 60; i++) b.frame(c, 1 / 46.0), side.push_back(b.now.moveSide * 1000), tilt.push_back(degrees(b.now.tiltSide));
            double far = 0, step = 0;
            for (size_t i = 1; i < side.size(); i++) far = std::max(far, std::fabs(side[i])), step = std::max(step, std::fabs(side[i] - side[i - 1]));
            CHECK(far > 5 && far < 30 && step < 0.45 * far, "a hit from the side: the head goes %.1f mm, %.1f mm a frame at the most", far, step);
        }
        // The share, and the smoothing
        {
            double lean[3], behind[3];
            const float shares[] = {0.5f, 1, 2};
            for (int n = 0; n < 3; n++) {
                Both b;
                inert(b);
                b.s.inertia = shares[n];
                Car c;
                c.speed = 22;
                b.run(c, 2);
                c.bend = 1 / 60.0;
                double most = 0;
                for (int i = 0; i < 46 * 4; i++) b.frame(c, 1 / 46.0), most = std::min(most, degrees(b.now.lookSide));
                lean[n] = b.now.moveSide * 1000, behind[n] = most;
            }
            CHECK(std::fabs(lean[0] * 2 - lean[1]) < 0.01 && std::fabs(lean[2] - lean[1] * 2) < 0.01 && std::fabs(behind[0] * 2 - behind[1]) < 0.02 &&
                  std::fabs(behind[2] - behind[1] * 2) < 0.02,
                  "inertia at 50, 100 and 200 %%: leaning %.1f, %.1f and %.1f mm, up to %.2f, %.2f and %.2f degrees behind", lean[0], lean[1],
                  lean[2], behind[0], behind[1], behind[2]);
            double when[3];
            const float smooths[] = {0, 1, 2};
            for (int n = 0; n < 3; n++) {
                Both b;
                inert(b);
                b.s.smooth = smooths[n];
                Car c;
                c.speed = 30;
                b.run(c, 2);
                c.push = -9.81;
                int i = 0;
                for (; i < 200 && b.now.moveForward < 0.0118f; i++) b.frame(c, 1 / 200.0);
                when[n] = i / 200.0;
            }
            CHECK(when[0] < when[1] && when[1] < when[2] && when[1] > 0.08 && when[1] < 0.2,
                  "smoothing 0, 100 and 200 %%: half-way forward under braking after %.2f, %.2f and %.2f s", when[0], when[1], when[2]);
        }
        // Fixed to the car: nothing, whatever is set and whatever the car does
        {
            Both b;
            b.rally();
            b.s.inertia = 1, b.s.rigid = true, b.s.seatUp = 0.03f, b.s.seatForward = -0.4f, b.same();
            Car c;
            c.speed = 20, c.shake = 0.02;
            bool fixed = true;
            b.frame(c, 1 / 46.0);
            for (int i = 0; i < 46 * 20; i++) {
                c.bend = std::sin(i * 0.01) / 20, c.slide = 0.6 * std::sin(i * 0.013), c.push = 6 * std::sin(i * 0.004);
                if (i % 97 == 0) c.blow(2, 0.04), c.bump(0.5, 0.02);
                b.frame(c, 1 / 46.0);
                fixed = fixed && b.now.lookSide == 0 && b.now.lookUp == 0 && b.now.tiltSide == 0 && b.now.moveSide == 0 &&
                        b.now.moveUp == 0.03f && b.now.moveForward == -0.4f;
            }
            Both d;
            d.rally();
            d.s.rigid = true, d.same();
            d.frame(c, 1 / 46.0);
            for (int i = 0; i < 46 * 20; i++) {
                c.bend = std::sin(i * 0.01) / 20, c.slide = 0.6 * std::sin(i * 0.013);
                d.frame(c, 1 / 46.0);
                fixed = fixed && d.now.lookSide == 0 && d.now.lookUp == 0 && d.now.tiltSide == 0 && d.now.moveSide == 0 && d.now.moveUp == 0;
            }
            CHECK(fixed, "a camera fixed to the car (hood, bumper, bow): through slides, bends, braking and blows it doesn't turn, tilt or move, with inertia and without");
        }
    }

    // ---- nothing odd goes in or comes out
    {
        Both b;
        Car c;
        c.speed = 20, c.shake = 0.02;
        bool sound = true;
        std::mt19937 rng(9);
        std::uniform_real_distribution<double> u(0, 1);
        for (int i = 0; i < 20000; i++) {
            const double dt = i % 50 == 0 ? 0.25 : i % 7 == 0 ? 0.0005 : 0.004 + 0.03 * u(rng);
            if (i % 300 == 0) c.x += 500;  // put somewhere else
            if (i % 211 == 0) c.blow(8 * (u(rng) - 0.5)), c.bump(4 * (u(rng) - 0.5), 0.02);
            c.bend = std::sin(i * 0.01) / 20, c.slide = std::sin(i * 0.013), c.push = 6 * std::sin(i * 0.004);
            b.s.smooth = float(i / 4000) * 0.5f, b.s.inertia = i % 8000 < 4000 ? 0 : 1.5f;
            b.frame(c, dt);
            for (float v : {b.now.lookSide, b.now.lookUp, b.now.tiltSide, b.now.moveSide, b.now.moveUp, b.now.moveForward})
                sound = sound && std::isfinite(v) && std::fabs(v) < 2;
            sound = sound && std::fabs(b.ride.bend()) <= 2.5f * 9.81f + 0.01f;
        }
        CHECK(sound, "long frames, short ones, blows, teleports and the smoothing changed on the way: every number sound");
        neckfx::Ride r;
        r.start({1, 0, 0});
        const neckfx::Car still = r.car({0, 0, 0}, {1, 0, 0}, {0, 1, 0}, {0, 0, 1}, 0.02f, 20, 1);
        CHECK(still.roadSide == 0 && still.roadForward == 0 && still.speed == 0 && r.bend() == 0, "standing: no road known, no bend");
    }

    // ---- the measure the log uses
    {
        neckfx::Uneven even, jerky, broken, hitched;
        const float dt = 0.02f;
        for (int i = 0; i < 100; i++) even.add(0.01f * i * i, dt), jerky.add(0.01f * i * i + (i % 2 ? 0.05f : -0.05f), dt);
        CHECK(even.counted() == 97 && even.rough() < 1e-3f && jerky.rough() > 0.3f,
              "a swing that only gathers speed counts as even (%.5f), the same with a shiver on it doesn't (%.3f)", double(even.rough()),
              double(jerky.rough()));
        CHECK(std::fabs(even.most() - 0.02f) < 1e-3f && jerky.most() > 0.15f, "the biggest change of step: %.3f and %.3f", double(even.most()),
              double(jerky.most()));
        for (int i = 0; i < 10; i++) broken.add(float(i), dt);
        broken.rest();
        for (int i = 0; i < 10; i++) broken.add(100.f + i, dt);
        CHECK(broken.sum() < 1e-6 && broken.most() < 1e-3f && broken.counted() == 14, "a break isn't a jerk");
        // a steady turn seen on frames of every length: a long frame goes further, and that is no jerk
        float x = 0;
        for (int i = 0; i < 200; i++) {
            const float step = i % 7 == 0 ? 0.05f : 0.015f + 0.002f * float(i % 3);
            x += 30 * step, hitched.add(x, step);
        }
        CHECK(hitched.rough() < 1e-3f && hitched.most() < 1e-3f, "a steady turn on frames of uneven length counts as even (%.5f)", double(hitched.rough()));
        jerky.forgetMost();
        CHECK(jerky.most() == 0, "the biggest forgotten on request");
    }

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed != 0;
}
