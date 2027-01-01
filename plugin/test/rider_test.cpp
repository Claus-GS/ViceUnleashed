// Tests riderfx.h by itself: the rider's view on a bike, frame by frame, from the bike's axes and the game's camera
// alone, as the plugin has them.
//   g++ -std=c++17 -I plugin plugin/test/rider_test.cpp -o build/rider_test && build/rider_test
#include <cstdio>
#include <cstring>
#include <functional>

#include "../riderfx.h"

using riderfx::Axes;
using riderfx::Rider;
using riderfx::Tune;
using riderfx::Vec;
using riderfx::View;

static int g_failed, g_passed;
#define CHECK(c, ...)                                         \
    do {                                                      \
        const bool ok_ = (c);                                 \
        (ok_ ? g_passed : g_failed)++;                        \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__); \
        if (!ok_) printf(" (line %d)", __LINE__);             \
        printf("\n");                                         \
    } while (0)

constexpr double kDeg = 57.29577951;
static double deg(double rad) { return rad * kDeg; }
static float rad(double degrees) { return float(degrees / kDeg); }

// A bike and the game's own first-person camera on it. The bike: where its nose points over the ground (HEADING,
// radians, as riderfx has it: from the world's x towards its y, so turning right makes it smaller), how far its nose is
// up (NOSE) and how far it leans to the right (LEAN), its speed along its nose's heading and the slope it travels on.
// The game's camera: the rider's head, a set way above and behind the bike's middle, which looks where the bike does
// and leans with it, and can be moved and turned against the bike as the rider's animation would.
struct Ride {
    double heading = 0.7, nose = 0, lean = 0, speed = 15, slope = 0;
    double slide = 0;  // radians the bike's way is to the left of its nose: its tail is out to the left
    double x = 100, y = 50, z = 20;
    double headSide = 0, headUp = 0, headAhead = 0;  // the head's own movement on the bike, metres
    double headTurn = 0, headNod = 0;                // ... and its look against the bike: to the right, up (radians)
    bool looking = false;
    Tune t;
    Rider rider;
    float dt = 1 / 60.f;
    // what came of the last frame
    View v;
    Axes bike, cam;
    Vec head;
    double viewHeading = 0, viewPitch = 0, viewRoll = 0;  // of the view: over the ground, up, the right side down
    double camHeading = 0, camPitch = 0;                   // of the game's own camera
    Vec place;                                             // the camera from the bike's middle, on the bike: right, ahead, up
    // over the frames since clear()
    double rollPace = 0, turnPace = 0, pitchPace = 0, jerk = 0, placeLow = 9, placeHigh = -9, apart = 0;
    double before[3] = {0, 0, 0}, paceBefore = 0;
    int counted = 0;
    void clear() { rollPace = turnPace = pitchPace = jerk = apart = 0, placeLow = 9, placeHigh = -9, counted = 0; }

    void frame(bool jumped = false) {
        const double was[3] = {x, y, z};
        x += speed * std::cos(heading + slide) * std::cos(slope) * dt, y += speed * std::sin(heading + slide) * std::cos(slope) * dt;
        z += speed * std::sin(slope) * dt;
        bike = riderfx::built(heading, float(nose), float(lean));
        // the head: 0.25 m behind the bike's middle and 0.75 m over it, and where the animation has it from there
        const Vec on{float(headSide), float(-0.25 + headAhead), float(0.75 + headUp)};
        head = bike.right * on.x + bike.forward * on.y + bike.up * on.z;
        cam = bike;
        if (headTurn != 0 || headNod != 0) {  // (round the bike's up, then up about the head's own right)
            cam.forward = riderfx::unit(riderfx::turned(bike.forward, bike.up, float(-headTurn)));
            cam.right = riderfx::unit(riderfx::cross(cam.forward, bike.up));
            cam.forward = riderfx::unit(riderfx::turned(cam.forward, cam.right, float(headNod)));
            cam.up = riderfx::cross(cam.right, cam.forward);
        }
        camHeading = std::atan2(double(cam.forward.y), double(cam.forward.x)), camPitch = std::asin(double(cam.forward.z));
        const Vec moved{float(x - was[0]), float(y - was[1]), float(z - was[2])};
        v = rider.step(bike, cam, head, moved, dt, looking, jumped, t);
        const Axes& a = v.axes;
        viewHeading = std::atan2(double(a.forward.y), double(a.forward.x)), viewPitch = std::asin(double(a.forward.z));
        viewRoll = -std::asin(std::clamp(double(a.right.z) / std::max(1e-6, std::cos(viewPitch)), -1.0, 1.0));
        const Vec at = head + v.shift;
        place = {riderfx::dot(at, bike.right), riderfx::dot(at, bike.forward), riderfx::dot(at, bike.up)};
        const double now[3] = {viewRoll, viewHeading, viewPitch};
        if (counted++) {
            const double roll = std::fabs(now[0] - before[0]) / dt, turn = std::fabs(riderfx::wrap(now[1] - before[1])) / dt;
            rollPace = std::max(rollPace, roll), turnPace = std::max(turnPace, turn);
            pitchPace = std::max(pitchPace, std::fabs(now[2] - before[2]) / dt);
            if (counted > 2) jerk = std::max(jerk, std::fabs(turn - paceBefore));
            paceBefore = turn;
        }
        memcpy(before, now, sizeof(now));
        placeLow = std::min(placeLow, double(place.x)), placeHigh = std::max(placeHigh, double(place.x));
        apart = std::max(apart, double(std::sqrt(riderfx::dot(v.shift, v.shift))));
    }
    // SECONDS of frames; EACH is called before every one with the seconds since the start
    void go(double seconds, const std::function<void(double)>& each = nullptr) {
        const int n = int(std::lround(seconds / dt));
        for (int i = 1; i <= n; i++) {
            if (each) each(i * double(dt));
            frame();
        }
    }
    double off() const { return riderfx::wrap(viewHeading - heading); }  // the view's heading from the nose's (+: to the left)
    double fromGame() const { return riderfx::wrap(viewHeading - camHeading); }  // ... and from the game's own view's
    bool sound() const {
        const Axes& a = v.axes;
        const auto one = [](Vec p) { return std::fabs(riderfx::dot(p, p) - 1) < 1e-3f; };
        return one(a.right) && one(a.forward) && one(a.up) && std::fabs(riderfx::dot(a.right, a.forward)) < 1e-3f &&
               std::fabs(riderfx::dot(a.right, a.up)) < 1e-3f && std::fabs(riderfx::dot(a.forward, a.up)) < 1e-3f &&
               riderfx::dot(riderfx::cross(a.right, a.forward), a.up) > 0.99f && riderfx::finite(v.shift);
    }
};
static double ease(double u) {
    u = std::clamp(u, 0.0, 1.0);
    return u * u * (3 - 2 * u);
}

int main() {
    const Tune built;

    // ---- going straight, upright: the view is the bike's, to the last bit, and nothing is moved
    {
        Ride r;
        r.go(2);
        CHECK(r.v.changed && std::fabs(r.off()) < 1e-5 && std::fabs(r.viewRoll) < 1e-5 && std::fabs(r.viewPitch) < 1e-5 && r.apart < 1e-5 && r.sound(),
              "going straight and upright: the view looks where the nose points, level, at the head's place (%.5f degrees, %.5f m off)",
              deg(r.off()), r.apart);
    }

    // ---- the horizon: a share of the lean, and softly
    {
        Ride r;
        r.go(1), r.clear();
        r.go(1.5, [&](double s) { r.lean = rad(40) * ease(s / 0.3); });
        CHECK(std::fabs(deg(r.viewRoll) - 40 * built.level) < 0.2 && r.rollPace < 0.75 * rad(40) * 1.5 / 0.3 * built.level,
              "the bike leans 40 degrees in 0.3 s (%.0f degrees a second at the most): the horizon takes %.1f degrees of it, at %.0f degrees a second at the most",
              40 * 1.5 / 0.3, deg(r.viewRoll), deg(r.rollPace));
        // thrown from side to side
        r.clear();
        double most = 0;
        r.go(4, [&](double s) { r.lean = rad(35) * std::sin(6.2832 * 1.5 * s), most = s > 2 ? std::max(most, std::fabs(r.viewRoll)) : most; });
        CHECK(deg(most) < 35 * built.level * 0.75 && deg(most) > 3,
              "thrown 35 degrees to either side one and a half times a second (%.0f degrees a second): the horizon goes %.1f degrees either way, %.0f degrees a second",
              35 * 6.2832 * 1.5, deg(most), deg(r.rollPace));
        // a long corner: all of its share
        r.go(1, [&](double s) { r.lean = rad(-30) * ease(s / 0.5); }), r.go(2);
        CHECK(std::fabs(deg(r.viewRoll) + 30 * built.level) < 0.1, "a long corner to the left at 30 degrees: %.1f degrees of horizon, the same way", deg(r.viewRoll));
        // other shares
        r.t.level = 0, r.go(2);
        const double none = r.viewRoll;
        r.t.level = 1, r.go(2);
        CHECK(std::fabs(none) < 1e-4 && std::fabs(deg(r.viewRoll) + 30) < 0.1, "a share of 0 said: level; of 1: with the bike (%.1f degrees)", deg(r.viewRoll));
    }

    // ---- the heading: on the nose, a little wiggle smoothed over, a real turn followed closely
    {
        Ride r;
        r.go(1), r.clear();
        double most = 0;
        // (a hard turn to the right: 60 degrees a second, taken up over 0.15 s)
        r.go(2, [&](double s) { r.heading -= rad(60) * ease(s / 0.15) * r.dt, most = std::max(most, std::fabs(r.off())); });
        const double held = std::fabs(r.off());
        CHECK(deg(most) < 6 && deg(held) < 6 && r.off() > 0,
              "the bike turns right at 60 degrees a second: the view is %.1f degrees behind the nose at the most, %.1f while it lasts", deg(most), deg(held));
        r.clear();
        double past = 0;
        r.go(1.5, [&](double) { past = std::min(past, r.off()); });
        CHECK(std::fabs(deg(r.off())) < 0.05 && deg(past) > -0.05 && deg(r.jerk) < 10,
              "the turn ends in one frame: the view comes onto the nose and not past it (%.2f degrees), with no jerk (%.2f degrees a second from one frame to the next)",
              deg(past), deg(r.jerk));
        // a nose that wiggles
        r.clear();
        const double from = r.heading;
        double wide = 0;
        r.go(4, [&](double s) { r.heading = from + rad(2) * std::sin(6.2832 * 2 * s), wide = s > 2 ? std::max(wide, std::fabs(riderfx::wrap(r.viewHeading - from))) : wide; });
        CHECK(deg(wide) < 1.3, "the nose wiggles 2 degrees either way twice a second: the view %.2f degrees", deg(wide));
        r.heading = from, r.go(1), r.clear();
        wide = 0;
        r.go(4, [&](double s) { r.heading = from + rad(12) * std::sin(6.2832 * 1 * s), wide = s > 2 ? std::max(wide, std::fabs(riderfx::wrap(r.viewHeading - from))) : wide; });
        double off = 0;
        r.go(2, [&](double s) { r.heading = from + rad(12) * std::sin(6.2832 * 1 * s), off = std::max(off, std::fabs(r.off())); });
        CHECK(deg(wide) > 9 && deg(off) < 7, "it swings 12 degrees either way once a second, a real change of direction: the view goes %.1f degrees with it, %.1f behind at the most", deg(wide), deg(off));
        // stiffer, and not at all
        r.heading = from, r.go(1);
        r.t.soft = 0, r.t.drift = 0, r.go(0.5, [&](double s) { r.heading = from + rad(12) * std::sin(6.2832 * 1 * s); });
        CHECK(std::fabs(r.off()) < 1e-4, "a time of 0 said for the heading, and no share of the bike's way: on the nose");
    }

    // ---- the tail steps out: the view is between where the nose points and where the bike is going
    {
        Ride r;
        r.go(1), r.clear();
        const double way = r.heading;
        r.go(2, [&](double s) { r.slide = rad(24) * ease(s / 0.25), r.heading = way - r.slide; });
        CHECK(std::fabs(deg(r.off()) - 24 * built.drift) < 0.5 && deg(r.turnPace) < 0.75 * 24 * 1.5 / 0.25,
              "the tail steps out and the nose is thrown 24 degrees round in a quarter of a second (%.0f degrees a second), the bike going on as it went: "
              "the view turns %.1f degrees with the nose, at %.0f degrees a second at the most", 24 * 1.5 / 0.25, 24 - deg(r.off()), deg(r.turnPace));
        r.clear();
        double wide = 0;
        r.go(4, [&](double s) { r.slide = rad(15) * std::sin(6.2832 * 1.5 * s), r.heading = way - r.slide, wide = s > 2 ? std::max(wide, std::fabs(riderfx::wrap(r.viewHeading - way))) : wide; });
        CHECK(deg(wide) < 15 * 0.62, "the tail wags, the nose 15 degrees to either side one and a half times a second: the view goes %.1f degrees either way", deg(wide));
        // none of it at a walk, backwards it is the tail's way, and what the mod says
        r.slide = 0, r.heading = way, r.go(1.5);
        r.speed = 1.5, r.go(1), r.go(2, [&](double s) { r.slide = rad(60) * ease(s / 0.5), r.heading = way - r.slide; });
        CHECK(std::fabs(deg(r.off())) < 0.3, "at a walk the bike is turned round on the spot: the view goes with its nose (%.2f degrees off)", deg(r.off()));
        r.slide = 0, r.heading = way, r.speed = -6, r.go(3);
        const double straight = r.off();
        r.go(2, [&](double s) { r.slide = rad(10) * ease(s / 0.5); });
        CHECK(std::fabs(deg(straight)) < 0.05 && std::fabs(deg(r.off()) - 10 * built.drift) < 0.5, "rolling backwards: the view looks ahead, not behind, and a slide there counts as it does forwards");
        r.speed = 15, r.slide = rad(24), r.heading = way - r.slide, r.t.drift = 0, r.go(2);
        const double none = r.off();
        r.t.drift = 1, r.go(2);
        CHECK(std::fabs(deg(none)) < 0.05 && std::fabs(deg(r.off()) - 24) < 0.5, "a share of 0 said: the view is on the nose; of 1: it looks where the bike is going");
        // a spin at speed, right round: never more than a part of it, and no jump as the bike goes sideways and backwards
        r.t = Tune(), r.slide = 0, r.heading = way, r.go(2), r.clear();
        double most = 0, noseMost = 0, was = r.heading;
        r.go(2, [&](double s) {
            r.slide = rad(360) * ease(s / 1.6), r.heading = way - r.slide;
            noseMost = std::max(noseMost, std::fabs(riderfx::wrap(r.heading - was)) / r.dt), was = r.heading;
            most = std::max(most, std::fabs(r.off()));
        });
        CHECK(deg(most) < deg(riderfx::kSlip) * built.drift + 14 && r.turnPace < noseMost * 1.6 && std::fabs(deg(r.off())) < 0.3,
              "the bike spins right round over the way it goes, at up to %.0f degrees a second: the view is never more than %.1f degrees off its nose, "
              "turns at %.0f degrees a second at the most, and is on the nose after", deg(noseMost), deg(most), deg(r.turnPace));
    }

    // ---- a wheelie: the heading holds, the view goes up by a share
    {
        Ride r;
        r.go(1), r.clear();
        r.go(2.5, [&](double s) { r.nose = rad(50) * ease(s / 0.5); });
        CHECK(std::fabs(deg(r.viewPitch) - 50 * built.pitch) < 1.5 && std::fabs(deg(r.off())) < 0.01 && std::fabs(r.viewRoll) < 1e-4,
              "a wheelie to 50 degrees on the flat: the view goes up %.1f degrees, and looks where it did (%.3f degrees off)", deg(r.viewPitch), deg(r.off()));
        r.go(1.5, [&](double s) { r.nose = rad(50) * (1 - ease(s / 0.3)); });
        CHECK(std::fabs(deg(r.viewPitch)) < 0.3, "the front comes down: level again (%.2f degrees)", deg(r.viewPitch));
        // up to the sky and turning on the back wheel
        r.clear();
        double jump = 0, was = r.viewHeading;
        const double h0 = r.heading;
        r.go(3, [&](double s) {
            r.nose = rad(88) * ease(s / 0.6) * (1 - ease((s - 2) / 0.6)), r.heading = h0 - rad(40) * ease((s - 0.5) / 2);
            jump = std::max(jump, std::fabs(riderfx::wrap(r.viewHeading - was))), was = r.viewHeading;
        });
        CHECK(deg(jump) < 2 && std::fabs(deg(r.off())) < 1 && r.sound(),
              "a wheelie to 88 degrees while the bike turns 40: the view's heading never jumps (%.2f degrees a frame at the most) and is on the nose after (%.2f)", deg(jump), deg(r.off()));
    }

    // ---- leaning in a wheelie, and all of it said: the bike's own view
    {
        Ride r;
        r.go(1);
        r.go(3, [&](double s) { r.nose = rad(40) * ease(s / 0.5), r.lean = rad(25) * ease(s / 0.5); });
        CHECK(std::fabs(deg(r.viewRoll) - 25 * built.level) < 0.1, "leaning 25 degrees in a wheelie of 40: the horizon takes its share of the lean (%.1f degrees)", deg(r.viewRoll));
        r.t.level = 1, r.t.pitch = 1, r.go(2);
        const Vec f = r.v.axes.forward, u = r.v.axes.up;
        CHECK(riderfx::dot(f, r.bike.forward) > 0.99999f && riderfx::dot(u, r.bike.up) > 0.99999f, "all of the lean and all of the nose said: the view is the bike's own, leaning and nose up");
    }

    // ---- hills: followed in full
    {
        Ride r;
        r.go(1);
        r.go(3, [&](double s) { r.slope = r.nose = rad(18) * ease(s / 0.8); });
        CHECK(std::fabs(deg(r.viewPitch) - 18) < 0.2, "up a hill of 18 degrees: the view looks along it (%.1f degrees)", deg(r.viewPitch));
        r.go(2.5, [&](double s) { r.nose = rad(18) + rad(40) * ease(s / 0.4); });
        CHECK(std::fabs(deg(r.viewPitch) - (18 + 40 * built.pitch)) < 1.5, "a wheelie on it: %.1f degrees more", deg(r.viewPitch) - 18);
        r.nose = r.slope, r.go(1.5);
        // standing on it
        r.go(2, [&](double s) { r.speed = 15 * (1 - ease(s / 1)); }), r.go(2);
        CHECK(std::fabs(deg(r.viewPitch) - 18) < 0.3, "stopped on the hill: still along it (%.1f degrees)", deg(r.viewPitch));
        // rolling back down it
        r.speed = -4, r.go(3);
        CHECK(std::fabs(deg(r.viewPitch) - 18) < 0.5, "rolling backwards down it: the same (%.1f degrees)", deg(r.viewPitch));
    }

    // ---- flips: nothing jumps
    {
        Ride r;
        r.go(1), r.clear();
        double jump = 0, was = r.viewHeading, rolled = 0;
        bool sound = true;
        r.go(1.2, [&](double s) {  // (a backflip in the air)
            r.nose = -6.2832 * s / 1.2;
            jump = std::max(jump, std::fabs(riderfx::wrap(r.viewHeading - was))), was = r.viewHeading;
            rolled = std::max(rolled, std::fabs(r.viewRoll)), sound = sound && r.sound();
        });
        r.nose = 0, r.go(1);
        CHECK(sound && deg(jump) < 0.5 && deg(rolled) < 1 && std::fabs(deg(r.off())) < 0.5,
              "a backflip: the view's heading moves %.2f degrees a frame at the most, the horizon %.1f degrees, and it is on the nose after", deg(jump), deg(rolled));
        jump = 0, was = r.viewHeading, sound = true;
        double most = 0;
        r.go(1.2, [&](double s) {  // (a barrel roll)
            r.lean = 6.2832 * s / 1.2;
            jump = std::max(jump, std::fabs(riderfx::wrap(r.viewHeading - was))), was = r.viewHeading;
            most = std::max(most, std::fabs(r.viewRoll)), sound = sound && r.sound();
        });
        r.lean = 0, r.go(1);
        CHECK(sound && deg(jump) < 0.5 && deg(most) < 90 * built.level + 1 && std::fabs(deg(r.off())) < 0.5,
              "a barrel roll: the heading moves %.2f degrees a frame at the most, the horizon goes %.1f degrees either way and comes back", deg(jump), deg(most));
    }

    // ---- the head's own movement on the bike
    {
        Ride r;
        r.go(1), r.clear();
        r.go(4, [&](double s) { r.headSide = 0.25 * std::sin(6.2832 * 1.2 * s), r.headTurn = rad(15) * std::sin(6.2832 * 1.2 * s), r.headUp = 0.04 * std::sin(6.2832 * 3 * s); });
        CHECK(r.placeHigh - r.placeLow < 0.12 && std::fabs(deg(r.off())) < 0.01 && deg(r.turnPace) < 0.01 && r.apart < built.reach,
              "the rider's head swings 0.25 m and 15 degrees either way with his steering: the camera moves %.3f m either way, never more than %.2f m from his head, and the view doesn't turn",
              (r.placeHigh - r.placeLow) / 2, r.apart);
        // it stays to one side through a long corner
        r.headTurn = r.headUp = 0, r.headSide = 0, r.go(2), r.clear();
        r.go(3, [&](double s) { r.headSide = -0.2 * ease(s / 0.3); });
        CHECK(std::fabs(double(r.place.x) + 0.2 * built.hang) < 0.005, "he hangs 0.2 m to the left through a corner: the camera goes %.3f m with him", -double(r.place.x));
        // he tucks in
        r.go(3, [&](double s) { r.headUp = -0.15 * ease(s / 0.25), r.headAhead = 0.1 * ease(s / 0.25); });
        CHECK(std::fabs(double(r.place.z) - 0.6) < 0.005 && std::fabs(double(r.place.y) + 0.15) < 0.005, "he tucks in, 0.15 m down and 0.1 forward: so does the camera");
        // at speed nothing is left behind
        r.headSide = r.headUp = r.headAhead = 0, r.go(2), r.clear();
        r.speed = 80, r.go(2);
        CHECK(r.apart < 1e-4, "at 80 m/s: the camera is at his head (%.5f m off)", r.apart);
        // what the mod says
        r.speed = 15, r.t.hang = 1, r.t.still = 0, r.clear();
        r.go(2, [&](double s) { r.headSide = 0.25 * std::sin(6.2832 * 1.2 * s); });
        CHECK(r.apart < 1e-4, "all of the sideways movement kept and no smoothing said: the camera is the head's");
        r.t = Tune(), r.t.reach = 0.05f, r.clear();
        r.go(2, [&](double s) { r.headSide = 0.25 * std::sin(6.2832 * 1.2 * s); });
        CHECK(r.apart < 0.05 + 1e-4, "5 cm of reach said: never further from his head (%.3f m)", r.apart);
    }

    // ---- his own look round
    {
        Ride r;
        r.lean = rad(25), r.go(2), r.clear();
        r.looking = true;
        double most = 0;
        r.go(1, [&](double s) { r.headTurn = rad(70) * ease(s / 0.4); most = std::max(most, r.turnPace); });
        CHECK(std::fabs(deg(r.fromGame())) < 0.01 && -deg(r.off()) > 60 && std::fabs(deg(r.viewPitch - r.camPitch)) < 0.01 &&
                  std::fabs(deg(r.viewRoll) - 25 * built.level) < 0.3 && deg(most) < 70 * 1.5 / 0.4 * 1.5,
              "he looks 70 degrees to the right, leaning: the view looks where the game's does (%.1f degrees right of the nose, %.0f degrees a second at the most), "
              "and the horizon stays the view's (%.1f degrees)", -deg(r.off()), deg(most), deg(r.viewRoll));
        const double lower = r.viewPitch;
        r.go(1, [&](double s) { r.headNod = rad(20) * ease(s / 0.3); });
        CHECK(std::fabs(deg(r.viewPitch - r.camPitch)) < 0.01 && deg(r.viewPitch - lower) > 15, "and 20 degrees up: so does the view (%.1f degrees more)", deg(r.viewPitch - lower));
        // let go: the game's view comes back by itself, or it doesn't
        r.looking = false, r.clear();
        r.go(2, [&](double s) { r.headTurn = rad(70) * (1 - ease(s / 0.5)), r.headNod = rad(20) * (1 - ease(s / 0.5)); });
        CHECK(std::fabs(deg(r.off())) < 0.05 && std::fabs(deg(r.viewPitch)) < 0.1 && deg(r.jerk) < 70 * 6 / 0.25 / 60,  // (the game's own, coming back)
              "he lets go and the game's view comes back: on the nose again (%.2f degrees off, %.2f up), without a jerk (%.1f degrees a second from one frame to the next)",
              deg(r.off()), deg(r.viewPitch), deg(r.jerk));
        r.looking = true, r.headTurn = rad(20), r.go(1), r.looking = false, r.clear(), r.go(1.5);
        CHECK(std::fabs(deg(r.off())) < 0.05 && deg(r.turnPace) < 80, "he lets go and the game's view stays 20 degrees off: taken back onto the nose over half a second (%.0f degrees a second at the most)", deg(r.turnPace));
        // the game looks behind: a cut
        r.headTurn = rad(180), r.frame();
        CHECK(std::fabs(std::fabs(deg(r.off())) - 180) < 0.5, "the game cuts to the view behind: so does this, on that frame");
        r.go(1), r.headTurn = 0, r.go(1.5);
        CHECK(std::fabs(deg(r.off())) < 0.05, "and back");
        // a look the game holds, unasked (an aim): his
        r.headTurn = rad(45), r.go(1.5);
        CHECK(std::fabs(deg(r.fromGame())) < 0.01 && -deg(r.off()) > 40, "the game's view held 45 degrees off the nose, as when he aims: the view's too (%.1f degrees)", -deg(r.off()));
        r.headTurn = 0, r.go(1.5);
    }

    // ---- as the view starts
    {
        Ride r;
        r.headTurn = rad(-50), r.lean = rad(20), r.nose = rad(10), r.slope = rad(10);
        r.frame();
        CHECK(std::fabs(deg(r.off())) < 1e-3 && std::fabs(deg(r.viewRoll) - 20 * built.level) < 0.02 && std::fabs(deg(r.viewPitch) - 10) < 0.05,
              "the view starts with the game's looking 50 degrees left, where it looked before: on the nose from the first frame, and all of it where it comes "
              "to rest (%.3f degrees off, the horizon %.2f, %.2f up)", deg(r.off()), deg(r.viewRoll), deg(r.viewPitch));
        r.clear(), r.go(3);
        CHECK(std::fabs(deg(r.off())) < 1e-3 && deg(r.turnPace) < 1e-2, "the game's stays there: so does this, on the nose");
        r.go(1, [&](double s) { r.headTurn = rad(-50) * (1 - ease(s / 0.4)); }), r.headTurn = rad(-45), r.go(1.5);
        CHECK(std::fabs(deg(r.fromGame())) < 0.01 && deg(r.off()) > 40, "once the game's has come round to the nose, a look of its own is one (%.1f degrees)", deg(r.off()));
        // put somewhere else
        Ride j;
        j.go(1, [&](double s) { j.heading -= rad(60) * j.dt, j.lean = rad(30) * ease(s / 0.3); });
        j.x += 500, j.heading += 2, j.lean = 0, j.frame(true);
        CHECK(std::fabs(deg(j.off())) < 1e-3 && std::fabs(j.viewRoll) < 1e-5 && j.sound(), "the bike is put somewhere else, the other way round: the view is there with it, on that frame");
    }

    // ---- shares of all of it, bad numbers, frame rates
    {
        Ride r;
        r.lean = rad(40), r.headTurn = rad(-10), r.go(2);
        r.t.on = 0, r.frame();
        CHECK(!r.v.changed && !r.rider.known(), "all of it at 0: nothing changed, nothing kept");
        r.t.on = 0.5f, r.go(2);
        CHECK(std::fabs(deg(r.viewRoll) - (40 + 40 * built.level) / 2) < 0.7 && std::fabs(deg(r.off()) - deg(riderfx::wrap(r.camHeading - r.heading)) / 2) < 0.5 && r.sound(),
              "at a half: half way between the game's view and this one (the horizon %.1f degrees, %.1f off the nose)", deg(r.viewRoll), deg(r.off()));
        r.t.on = 1;
        const float nan = std::nanf("");
        r.go(1);
        Axes bad = r.bike;
        bad.forward.y = nan;
        const View v = r.rider.step(bad, r.cam, r.head, {0.2f, 0, 0}, r.dt, false, false, r.t);
        CHECK(!v.changed && !r.rider.known(), "a bike that isn't a number: nothing changed");
        const View w = r.rider.step(r.bike, r.cam, r.head, {0.2f, 0, 0}, nan, false, false, r.t);
        CHECK(!w.changed, "nor a frame's length that isn't one");
        // one ride at three frame rates
        double roll[3], off[3], pitch[3];
        const float rates[3] = {30, 60, 144};
        for (int i = 0; i < 3; i++) {
            Ride f;
            f.dt = 1 / rates[i];
            f.go(1);
            f.go(0.5, [&](double s) { f.lean = rad(35) * ease(s / 0.3), f.heading -= rad(50) * ease(s / 0.2) * f.dt, f.nose = rad(30) * ease(s / 0.4); });
            roll[i] = f.viewRoll, off[i] = f.off(), pitch[i] = f.viewPitch;
        }
        CHECK(std::fabs(deg(roll[0] - roll[2])) < 0.8 && std::fabs(deg(off[0] - off[2])) < 0.8 && std::fabs(deg(pitch[0] - pitch[2])) < 0.8,
              "half a second into a lean, a turn and a wheelie at 30, 60 and 144 frames a second: the horizon %.1f, %.1f, %.1f degrees; behind the nose %.1f, %.1f, %.1f; up %.1f, %.1f, %.1f",
              deg(roll[0]), deg(roll[1]), deg(roll[2]), deg(off[0]), deg(off[1]), deg(off[2]), deg(pitch[0]), deg(pitch[1]), deg(pitch[2]));
    }

    // ---- what the log gets
    {
        Ride r;
        r.go(1);
        r.go(6, [&](double s) {
            r.lean = rad(30) * std::sin(6.2832 * 0.5 * s), r.heading -= rad(40) * std::sin(6.2832 * 0.5 * s) * r.dt;
            r.headSide = 0.2 * std::sin(6.2832 * 0.5 * s), r.headTurn = rad(8) * std::sin(6.2832 * 0.5 * s);
        });
        const riderfx::Seen& s = r.rider.seen();
        CHECK(s.frames > 400 && std::fabs(s.share() - 1) < 0.02 && deg(s.gameOff) > 6.5 && deg(s.gameOff) < 8.1 && std::fabs(s.high[0] - 0.2f) < 0.01f &&
                  std::fabs(s.low[0] + 0.2f) < 0.01f && std::fabs(deg(s.leanMost) - 30) < 0.5 && s.rollPace < s.leanPace * 0.5f,
              "for the log: the game's horizon took %.0f %% of the lean, its view was %.1f degrees off the nose, the head went %.2f m to %.2f m sideways; "
              "the bike leaned at %.0f degrees a second at the most and the horizon at %.0f; the view was %.1f degrees behind the nose at the most",
              double(s.share()) * 100, deg(s.gameOff), double(s.low[0]), double(s.high[0]), deg(s.leanPace), deg(s.rollPace), deg(s.behind));
        r.rider.forget();
        CHECK(r.rider.seen().frames == 0 && r.rider.known(), "forgotten once it is read, and the view goes on");
    }

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed ? 1 : 0;
}
