// Tests orbitfx.h by itself: the player's own look round the vehicle, and his aim.
//   g++ -std=c++17 -I plugin plugin/test/orbit_test.cpp -o build/orbit_test && build/orbit_test
#include <cstdio>
#include "../orbitfx.h"
using namespace orbitfx;
static int fails;
#define CHECK(c, what) do { if (c) printf("ok   %s\n", what); else fails++, printf("FAIL %s (line %d)\n", what, __LINE__); } while (0)

int main() {
    const Tune t;
    const float dt = 1 / 60.f;
    const auto deg = [](float a) { return a / kDeg; };
    {   // left alone: nothing
        Orbit o;
        In in;
        in.mode = LOOK, in.yaw = 1, in.pitch = -0.15f, in.speed = 20;
        for (int i = 0; i < 200; i++) in.yaw += 0.03f, in.sx = i % 2 ? 0.08f : -0.1f, o.step(in, dt, t);
        CHECK(!o.active() && std::fabs(wrap(o.yaw() - in.yaw)) < 1e-6f, "the stick at rest, with its noise: the view is the rule's");
    }
    {   // all the way round, both ways, smoothly
        for (float way : {1.f, -1.f}) {
            Orbit o;
            In in;
            in.mode = LOOK, in.pitch = -0.15f, in.sx = way;
            float round = 0, was = 0, v = 0, jerk = 0;
            for (int i = 0; i < 180; i++) {
                o.step(in, dt, t);
                const float s = wrap(o.yaw() - was);
                jerk = std::max(jerk, std::fabs(s - v)), v = s, round += s, was = o.yaw();
            }
            CHECK(way * round < -2 * kPi, "the stick held to a side: all the way round, to that side");
            CHECK(deg(jerk) < 0.8f, "setting off without a jolt");
        }
    }
    {   // the camera comes in with the stick held, into a view that turns already: it goes on at that, and on to the stick's
        Orbit o;
        In in;
        in.mode = LOOK, in.yaw = 1, in.pitch = -0.15f, in.sx = 1;
        o.step(in, 0, t);  // (the frame it comes in on)
        float was = o.yaw(), least = 9, most = 0;
        for (int i = 0; i < 40; i++) {
            in.yaw -= 2.5f * std::exp(-i / 20.f) * dt, o.step(in, dt, t);
            const float pace = -wrap(o.yaw() - was) / dt;
            least = std::min(least, pace), most = std::max(most, pace), was = o.yaw();
        }
        printf("     a view that turns at 143 degrees a second with the stick held: %.0f at the least, %.0f at the most\n", double(deg(least)), double(deg(most)));
        CHECK(least > 2.45f && std::fabs(deg(most) - t.yaw) < 1, "the stick held as the camera comes in: the view doesn't begin from nothing");
    }
    {   // slowly: a little push is a slow turn, and with a weapon out slower still
        const auto pace = [&](float push, Mode m) {
            Orbit o;
            In in;
            in.mode = m, in.sx = push;
            for (int i = 0; i < 60; i++) o.step(in, dt, t);
            const float a = o.yaw();
            o.step(in, dt, t);
            return -deg(wrap(o.yaw() - a)) * 60;
        };
        const float a = pace(0.3f, LOOK), b = pace(1, LOOK), c = pace(0.3f, GUN), d = pace(0.9f, GUN), e = pace(1, AIM);
        printf("     degrees a second: looking %.1f at a third, %.0f at the end; armed %.1f, %.0f at nine tenths, %.0f at the end\n", double(a), double(b), double(c), double(d), double(e));
        CHECK(a > 5 && a < 30 && std::fabs(b - t.yaw) < 1, "looking round");
        CHECK(c > 1 && c < a / 2 && d < t.gunYaw && std::fabs(e - t.gunYaw - t.boost) < 1, "aiming");
    }
    {   // held in the world while the car spins; then back behind it, turning as it did at first
        for (float spin : {0.f, 1.5f, -3.f}) {
            Orbit o;
            In in;
            in.mode = LOOK, in.pitch = -0.15f, in.speed = 20, in.sx = 0.8f;
            for (int i = 0; i < 40; i++) in.yaw = wrap(in.yaw + spin * dt), o.step(in, dt, t);
            in.sx = 0;
            for (int i = 0; i < 30; i++) in.yaw = wrap(in.yaw + spin * dt), o.step(in, dt, t);
            const float held = o.yaw();
            for (int i = 0; i < 30; i++) in.yaw = wrap(in.yaw + spin * dt), o.step(in, dt, t);
            CHECK(std::fabs(wrap(o.yaw() - held)) < 2e-3f && o.held(), "let go: it looks where it looked, the car turning or not");
            float was = o.yaw(), v = 0, jerk = 0;
            for (int i = 0; i < 400; i++) {
                in.yaw = wrap(in.yaw + spin * dt), o.step(in, dt, t);
                const float s = wrap(o.yaw() - was);
                jerk = std::max(jerk, std::fabs(s - v)), v = s, was = o.yaw();
            }
            CHECK(!o.active() && o.yaw() == in.yaw && o.pitch() == in.pitch, "then it is back with the rule's, exactly");
            printf("     the car turning at %.0f degrees a second: %.2f degrees from one frame's turn to the next at the most\n", double(deg(spin)), double(deg(jerk)));
            CHECK(deg(jerk) < 0.75f, "and no frame jolts on the way");
        }
    }
    {   // standing it stays; firing it stays; a weapon out waits longer
        const auto after = [&](Mode m, float speed, float s) {
            Orbit o;
            In in;
            in.mode = m == AIM ? GUN : m, in.speed = speed, in.sx = 1;
            for (int i = 0; i < 30; i++) o.step(in, dt, t);
            in.sx = 0, in.mode = m;
            for (float a = 0; a < s; a += dt) o.step(in, dt, t);
            return o.held();
        };
        CHECK(after(LOOK, 0, 60), "standing: the view stays");
        CHECK(!after(LOOK, 20, 1.4f) && after(LOOK, 20, 1), "under way: about a second and it goes back");
        CHECK(after(GUN, 20, 2.8f) && !after(GUN, 20, 3.3f), "with a weapon out: three");
        CHECK(after(AIM, 40, 60), "firing: never");
    }
    {   // firing with the stick left alone: the view comes to rest in the world
        Orbit o;
        In in;
        in.mode = GUN, in.speed = 20;
        for (int i = 0; i < 30; i++) in.yaw += 0.02f, o.step(in, dt, t);
        in.mode = AIM;
        for (int i = 0; i < 30; i++) in.yaw += 0.02f, o.step(in, dt, t);
        const float held = o.yaw();
        for (int i = 0; i < 60; i++) in.yaw += 0.02f, o.step(in, dt, t);
        CHECK(std::fabs(wrap(o.yaw() - held)) < 1e-3f, "he fires while the car turns: the view stands still in the world");
    }
    {   // up and down: between the ends, and a narrower range comes in softly
        Orbit o;
        In in;
        in.mode = GUN, in.low = -0.7f, in.high = 0.6f, in.sy = 1;
        float most = 0, was = 0, v = 0, jerk = 0;
        for (int i = 0; i < 300; i++) {
            o.step(in, dt, t);
            jerk = std::max(jerk, std::fabs(o.pitch() - was - v)), v = o.pitch() - was, was = o.pitch(), most = std::max(most, was);
        }
        CHECK(most < 0.6f + 1.5f * kDeg && deg(jerk) < 0.3f, "and it slows down as it gets there, past it by no more than a hair");
        CHECK(std::fabs(o.pitch() - 0.6f) < 1e-3f, "up to the end and no further");
        in.mode = LOOK, in.high = 0.2f, in.sy = 0;
        o.step(in, dt, t);
        const float a = o.pitch();
        for (int i = 0; i < 120; i++) o.step(in, dt, t);
        CHECK(a > 0.5f && o.pitch() < 0.21f, "the weapon away: eased back under the lower end");
        in.sy = -1;
        for (int i = 0; i < 300; i++) o.step(in, dt, t);
        CHECK(std::fabs(o.pitch() + 0.7f) < 1e-3f, "and down");
    }
    {   // not the player's any more (R3): back at once, in about half a second
        Orbit o;
        In in;
        in.mode = LOOK, in.sx = 1;
        for (int i = 0; i < 40; i++) o.step(in, dt, t);
        in.mode = OFF;
        o.step(in, dt, t);
        CHECK(!o.held() && o.active(), "let go of");
        for (int i = 0; i < 90; i++) o.step(in, dt, t);
        CHECK(!o.active() && o.yaw() == in.yaw, "and back");
    }
    {   // the same at any frame rate; no numbers, no frames
        const auto at = [&](float step) {
            Orbit o;
            In in;
            in.mode = LOOK, in.sx = 0.7f;
            for (float a = 0; a < 1 - step / 2; a += step) o.step(in, step, t);
            return o.yaw();
        };
        CHECK(std::fabs(wrap(at(1 / 30.f) - at(1 / 144.f))) < 0.03f, "30 and 144 frames a second: the same turn");
        Orbit o;
        In in;
        in.mode = LOOK, in.sx = NAN, in.sy = NAN;
        o.step(in, dt, t), o.step(in, 0, t), o.step(in, 9, t), o.step(in, NAN, t);
        CHECK(std::isfinite(o.yaw()) && !o.active(), "no number for the stick or the frame: nothing");
    }
    {
        const Spot s = spot(0.5f, -0.2f, 0, 0, 1.5f, 5, 0.1f);
        const float dx = -s.x, dy = -s.y, dz = 1.5f - s.z, n = std::hypot(std::hypot(dx, dy), dz);
        CHECK(std::fabs(n - 5) < 1e-4f && std::fabs(dx / n - s.fx) < 1e-4f && std::fabs(dz / n - s.fz) < 1e-4f, "the view goes through the point it turns about");
        CHECK(spot(0, 0.5f, 0, 0, 1, 5, 0.1f).z == 0.1f, "never under the floor");
    }
    printf("%s: %d failed\n", fails ? "FAIL" : "PASS", fails);
    return fails != 0;
}
