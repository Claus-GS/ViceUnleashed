// Tests glidefx.h by itself: a camera that is cut from one view to another, frame by frame.
//   g++ -std=c++17 -I plugin plugin/test/glide_test.cpp -o build/glide_test && build/glide_test
#include <cstdio>
#include <vector>

#include "../glidefx.h"

using namespace glidefx;

static int g_failed, g_passed;
#define CHECK(c, ...)                                         \
    do {                                                      \
        const bool ok_ = (c);                                 \
        (ok_ ? g_passed : g_failed)++;                        \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__); \
        if (!ok_) printf(" (line %d)", __LINE__);             \
        printf("\n");                                         \
    } while (0)

// A camera: where it is, which way it looks (yaw and pitch, radians) and its lens
struct Cam {
    Vec at;
    float yaw = 0, pitch = 0, lens = 50;
    Vec forward() const { return {std::cos(yaw) * std::cos(pitch), std::sin(yaw) * std::cos(pitch), std::sin(pitch)}; }
    Vec right() const { return {std::sin(yaw), -std::cos(yaw), 0}; }
    Vec up() const { return cross(right(), forward()); }
};

// The plugin's side of it: frames in, the picture out
struct Run {
    Glide g;
    Cam was;
    bool first = true;
    Vec out, right, forward, up;  // the picture as it went out
    float lens = 0;
    bool changed = false;
    bool same = false;  // the plugin knows that it is the camera of the frame before
    float seconds = kSeconds;
    float flip = 0, side = 1;  // he looks behind just now: seconds half a turn takes, and which way round
    // EYES: first person is about to be asked for, and that is where its camera will be. SURE: the plugin knows that
    // the view changes on this very frame.
    // GOES: ... and how the camera it changes to goes, metres a second.
    void frame(const Cam& c, float dt, int allow, const Vec* eyes = nullptr, bool sure = false, const Vec* goes = nullptr) {
        In f;
        f.right = c.right(), f.forward = c.forward(), f.up = c.up(), f.lens = c.lens;
        f.fresh = first, f.dt = first ? 0 : dt, f.step = first ? Vec{} : c.at - was.at;
        f.allow = allow, f.seconds = seconds, f.cut = sure, f.same = same;
        f.flip = flip, f.side = side;
        if (goes) f.known = true, f.goes = *goes;
        if (eyes) f.lead = true, f.to = *eyes - c.at;
        const Out o = g.step(f);
        out = c.at + o.move, right = o.right, forward = o.forward, up = o.up, lens = o.lens, changed = o.changed;
        was = c, first = false;
    }
    bool sound() const {
        const auto one = [](Vec v) { return std::fabs(dot(v, v) - 1) < 1e-3f; };
        return one(right) && one(forward) && one(up) && std::fabs(dot(right, forward)) < 1e-3f &&
               std::fabs(dot(right, up)) < 1e-3f && std::fabs(dot(forward, up)) < 1e-3f &&
               length(cross(right, forward) - up) < 1e-3f;
    }
};
static float degrees(Vec a, Vec b) { return std::acos(std::clamp(dot(a, b), -1.f, 1.f)) * 57.29578f; }

// How evenly a picture goes: the most its going (metres a second) and its turning (radians a second) change from one
// frame to the next.
struct Even {
    Vec was, wasR, wasF, wasU, going, turning;
    int n = 0;
    float jolt = 0, twist = 0, fastest = 0;
    void see(const Run& r, float dt) {
        const Vec goes = (r.out - was) * (1 / dt);
        const Vec turns = (cross(wasR, r.right) + cross(wasF, r.forward) + cross(wasU, r.up)) * (0.5f / dt);
        if (n > 0) fastest = std::max(fastest, length(goes));
        if (n > 1) jolt = std::max(jolt, length(goes - going)), twist = std::max(twist, length(turns - turning));
        was = r.out, wasR = r.right, wasF = r.forward, wasU = r.up, going = goes, turning = turns, n++;
    }
};
// A camera BACK metres behind a place, ROUND radians round it, looking at it
static Cam behind(Vec at, float back, float up, float round) {
    Cam c;
    c.yaw = round, c.pitch = -std::atan2(up, back);
    c.at = at + Vec{-back * std::cos(round), -back * std::sin(round), up};
    return c;
}

int main() {
    const float dt = 1 / 60.f;

    // ---- nothing asked for: nothing done, whatever the camera does
    {
        Run r;
        Cam c;
        bool touched = false;
        for (int i = 0; i < 600; i++) {
            c.at = c.at + Vec{30 * dt, std::sin(i * 0.1f) * 0.05f, 0}, c.yaw += 0.01f;
            if (i == 200) c.at = c.at + Vec{5, 2, 1}, c.yaw += 1;
            if (i == 400) c.at = c.at + Vec{300, 0, 0};
            r.frame(c, dt, NONE);
            touched = touched || r.changed;
        }
        CHECK(!touched && r.g.begun() == 0, "nothing asked for: every frame goes out as it came");
    }

    // ---- a big turn takes its time (kTurnPace): no faster than 150 degrees a second on average. His word, Dec 31:
    // "every single aspect of every camera needs to be smooth"
    {
        const auto turn = [&](float round, int shape, float& took, float& fastest, float& placeTook) {
            Run r;
            Cam a, b;
            b.at = {0.6f, 0.3f, 0}, b.yaw = round;
            for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
            r.frame(b, dt, shape);
            Vec was = r.forward;
            int frames = 1;
            fastest = 0, placeTook = 0;
            bool closer = true;
            float left = degrees(r.forward, b.forward());
            while (r.changed && frames < 600) {
                r.frame(b, dt, NONE);
                frames++;
                fastest = std::max(fastest, degrees(was, r.forward) / dt);
                const float now = degrees(r.forward, b.forward());
                closer = closer && now <= left + 0.01f && r.sound();
                if (!placeTook && length(r.out - b.at) < 1e-4f) placeTook = frames * dt;
                left = now, was = r.forward;
            }
            took = frames * dt;
            return closer && !r.changed;
        };
        const float usual = kSeconds * (0.75f + 0.67f / 12);
        float took, fastest, place;
        bool fine = turn(0.7f, EVEN, took, fastest, place);  // 40 degrees
        CHECK(fine && std::fabs(took - usual) < 2.5f * dt && fastest < 1.5f * 40 / usual * 1.05f,
              "a view 40 degrees round: as it was, %.2f s, %.0f degrees a second at the most", double(took), double(fastest));
        fine = turn(1.75f, EVEN, took, fastest, place);      // 100 degrees
        CHECK(fine && std::fabs(took - 1.75f / kTurnPace) < 2.5f * dt && fastest < 1.5f * kTurnPace * 57.3f * 1.05f && fastest > 180,
              "a view 100 degrees round: the turn takes %.2f s (%.2f as it was), %.0f degrees a second at the most (%.0f as it was)",
              double(took), double(usual), double(fastest), double(1.5f * 100 / usual));
        CHECK(std::fabs(place - usual) < 2.5f * dt, "... and its place is there in %.2f s, as it was", double(place));
        float out;
        fine = turn(1.75f, LEAVE, took, out, place);          // out of first person: the turn is off gently too
        CHECK(fine && std::fabs(took - 1.75f / kTurnPace) < 2.5f * dt && std::fabs(out - fastest) < 1,
              "the same out of first person, though its place sets off at once: %.0f degrees a second at the most", double(out));
        // (and with smooth switching at 0 there is no glide at all, as before)
        Run r;
        r.seconds = 0;
        Cam a, b;
        b.at = {0.6f, 0.3f, 0}, b.yaw = 1.75f;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        CHECK(!r.changed, "smooth switching at 0: a cut, whatever the turn");
    }

    // ---- a cut the mod asked for, between two cameras that stand still
    {
        Run r;
        Cam a, b;
        b.at = {4, 3, 0}, b.yaw = 0.5f, b.pitch = -0.2f, b.lens = 62;  // 5 m off, turned 30 degrees and more, a wider lens
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        const float far = 5, T = kSeconds * (0.75f + far / 12);
        CHECK(r.changed && r.g.begun() == 1 && length(r.out - a.at) < 0.02f * far && degrees(r.forward, a.forward()) < 0.5f &&
                  std::fabs(r.lens - 50) < 0.1f, "the frame of the cut: the picture is where it was (%.3f m off, %.2f degrees, lens %.2f)",
              double(length(r.out - a.at)), double(degrees(r.forward, a.forward())), double(r.lens));
        bool closer = true, whole = true;
        float most = 0, left = length(r.out - b.at), turn = degrees(r.forward, b.forward()), lens = r.lens;
        Vec was = r.out;
        int frames = 1;
        while (r.changed && frames < 600) {
            r.frame(b, dt, frames < 10 ? EVEN : NONE);
            frames++;
            const float now = length(r.out - b.at), t = degrees(r.forward, b.forward());
            closer = closer && now <= left + 1e-4f && t <= turn + 0.01f && r.lens >= lens - 1e-3f;
            whole = whole && r.sound();
            most = std::max(most, length(r.out - was));
            left = now, turn = t, lens = r.lens, was = r.out;
        }
        CHECK(closer, "it only ever closes in: the place, the turn and the lens");
        CHECK(whole, "its axes are a camera's on every frame");
        CHECK(std::fabs(frames * dt - T) < 2.5f * dt, "it takes %.2f s for 5 m (%.2f wanted)", double(frames * dt), double(T));
        CHECK(most < 1.5f * far / T * dt * 1.05f, "no frame goes further than %.3f m (%.3f)", double(1.5f * far / T * dt), double(most));
        CHECK(!r.changed && length(r.out - b.at) == 0 && r.lens == 62, "and then the frame is the game's own, to the last bit");
        r.frame(b, dt, NONE);
        CHECK(!r.changed, "and stays so");
    }

    // ---- at speed: the old camera and the new one both go with the car
    {
        Run r;
        Cam c;
        const Vec v{40, 0, 0};
        bool before = false;
        for (int i = 0; i < 120; i++) {
            c.at = c.at + v * dt + Vec{0, 0.5f * 4 * dt * dt * float(i), 0};  // (and speeds up sideways, 4 m/s2)
            r.frame(c, dt, i > 60 ? ARRIVE : NONE);
            before = before || r.changed;
        }
        CHECK(!before && r.g.begun() == 0, "driving on with a change announced: no cut seen where there is none");
        const Vec last = r.out;
        c.at = c.at + v * dt + Vec{5.2f, 0.4f, -0.6f};  // into the seat, 5 m ahead
        r.frame(c, dt, ARRIVE);
        CHECK(r.g.begun() == 1 && length(r.out - (last + v * dt)) < 0.08f, "the cut at 144 km/h: the picture goes on as it went (%.3f m off)",
              double(length(r.out - (last + v * dt))));
        float most = 0;
        Vec was = r.out;
        int frames = 0;
        while (r.changed && frames++ < 600) {
            c.at = c.at + v * dt;
            r.frame(c, dt, frames < 12 ? ARRIVE : NONE);
            most = std::max(most, length(r.out - was - v * dt));
            was = r.out;
        }
        CHECK(r.g.begun() == 1 && most < 0.3f && length(r.out - c.at) == 0, "and closes in on the seat, %.3f m a frame at most over the car's own",
              double(most));
    }

    // ---- a small change at speed: the seat to the hood, 0.85 m
    {
        Run r;
        Cam c;
        const Vec v{50, 0, 0};
        for (int i = 0; i < 60; i++) c.at = c.at + v * dt, r.frame(c, dt, NONE);
        c.at = c.at + v * dt + Vec{0.85f, 0, -0.05f};
        r.frame(c, dt, EVEN);
        CHECK(r.g.begun() == 1 && r.changed, "the seat to the hood at 180 km/h is seen");
        int frames = 0;
        while (r.changed && frames++ < 600) c.at = c.at + v * dt, r.frame(c, dt, EVEN);
        CHECK(r.g.begun() == 1 && std::fabs(frames * dt - kSeconds * (0.75f + 0.85f / 12)) < 3 * dt, "and takes %.2f s", double(frames * dt));
    }

    // ---- out of first person: out of the head at once, in gently
    {
        Run r;
        Cam a, b;
        b.at = {-2.5f, 0.4f, 0.3f};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, LEAVE);
        const float far = length(b.at), first = length(r.out - a.at);
        CHECK(first > 0.75f * kLeaveMost * dt && first < kLeaveMost * dt && first < 0.1f * far,
              "leaving first person: %.2f m out on the first frame of %.2f, out of his head and no more than that", double(first), double(far));
        float last = 0;
        Vec was = r.out;
        while (r.changed) r.frame(b, dt, NONE), last = length(r.out - was), was = r.out;
        CHECK(last < 0.005f, "and in so gently that the last frame moves %.4f m", double(last));
    }

    // ---- the same glide whatever the frame rate
    {
        float at[3];
        int n = 0;
        for (const float fps : {30.f, 60.f, 144.f}) {
            Run r;
            Cam a, b;
            b.at = {6, 0, 0};
            const float d = 1 / fps;
            for (int i = 0; i < 30; i++) r.frame(a, d, NONE);
            r.frame(b, d, EVEN);
            const int frames = int(std::lround(fps / 3));
            for (int i = 1; i < frames; i++) r.frame(b, d, NONE);
            at[n++] = length(r.out - b.at);
        }
        CHECK(std::fabs(at[0] - at[1]) < 0.01f && std::fabs(at[2] - at[1]) < 0.01f, "a third of a second in: %.3f, %.3f and %.3f m to go at 30, 60 and 144 frames a second",
              double(at[0]), double(at[1]), double(at[2]));
    }

    // ---- two cuts, one after the other (the drift camera lets go, then the game goes into first person)
    {
        Run r;
        Cam a, b, c;
        b.at = {2, 1, 0.5f}, c.at = {6, 1, -0.2f};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, ARRIVE);
        for (int i = 0; i < 6; i++) r.frame(b, dt, ARRIVE);
        const Vec was = r.out;
        r.frame(c, dt, ARRIVE);
        CHECK(r.g.begun() == 2 && length(r.out - was) < 0.15f, "the second cut on top of the first: the picture goes on from where it was (%.3f m)",
              double(length(r.out - was)));
        while (r.changed) r.frame(c, dt, NONE);
        CHECK(length(r.out - c.at) == 0, "and ends at the last camera");
    }

    // ---- a change in the middle of a glide goes on at the speed the picture has: no stop, and no start anew
    {
        Run r;
        Cam a, b, c;
        b.at = {2, 1, 0.5f}, c.at = {6, 1, -0.2f};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        Vec was = r.out;
        float before = 0;
        for (int i = 0; i < 8; i++) r.frame(b, dt, EVEN), before = length(r.out - was), was = r.out;
        r.frame(c, dt, EVEN);
        const float on = length(r.out - was);
        was = r.out;
        r.frame(c, dt, NONE);
        const float after = length(r.out - was);
        CHECK(r.g.begun() == 2 && before > 0.05f && std::fabs(on - before) < 0.25f * before && after > 0.9f * on,
              "a change in the middle of a glide: %.3f m a frame before it, %.3f on it, %.3f after", double(before),
              double(on), double(after));
        // ... and from there to the end no frame's step differs from the one before by more than a little
        float jolt = 0, last = after;
        was = r.out;
        while (r.changed) {
            r.frame(c, dt, NONE);
            const float step = length(r.out - was);
            jolt = std::max(jolt, std::fabs(step - last)), last = step, was = r.out;
        }
        CHECK(jolt < 0.03f && length(r.out - c.at) == 0, "and on to the last camera with no jolt (%.4f m a frame at the most)",
              double(jolt));
    }
    // (a short way come to at speed takes less time, and still starts no faster than the picture went)
    {
        Run r;
        Cam a, b, c;
        b.at = {8, 0, 0}, c.at = {8.3f, 0.2f, 0};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        Vec was = r.out;
        float before = 0;
        for (int i = 0; i < 14; i++) r.frame(b, dt, EVEN), before = length(r.out - was), was = r.out;
        r.frame(c, dt, EVEN);
        const float on = length(r.out - was);
        CHECK(r.g.begun() == 2 && on < 1.1f * before && on > 0.5f * before,
              "to a camera close by, at speed: %.3f m a frame before, %.3f on the change", double(before), double(on));
        int frames = 0;
        float most = 0;
        was = r.out;
        while (r.changed && frames < 600) r.frame(c, dt, NONE), most = std::max(most, length(r.out - was)), was = r.out, frames++;
        CHECK(most < 1.1f * before && length(r.out - c.at) == 0, "it never goes faster than it came (%.3f m a frame), and is there after %d frames",
              double(most), frames);
    }
    // (the turn goes on likewise, where it is about the same axis)
    {
        Run r;
        Cam a, b, c;
        b.at = {3, 0, 0}, b.yaw = 0.8f, c.at = {5, 1, 0}, c.yaw = 1.5f;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        Vec was = r.forward;
        float before = 0;
        for (int i = 0; i < 8; i++) r.frame(b, dt, EVEN), before = degrees(r.forward, was), was = r.forward;
        r.frame(c, dt, EVEN);
        const float on = degrees(r.forward, was);
        was = r.forward;
        r.frame(c, dt, NONE);
        const float after = degrees(r.forward, was);
        CHECK(r.g.begun() == 2 && before > 0.5f && std::fabs(on - before) < 0.3f * before && after > 0.85f * on && r.sound(),
              "its turn too: %.2f degrees a frame before the change, %.2f on it, %.2f after", double(before), double(on),
              double(after));
    }

    // ---- the plugin knows the frame the view changes on: glided over whatever its size
    {
        Run r;
        Cam a, b;
        b.at = {0.08f, 0.05f, 0.03f};  // a hand's breadth: under what a cut is told by
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        CHECK(!r.changed && r.g.begun() == 0, "a change of 10 cm that only may come isn't taken for one");
        Run q;
        for (int i = 0; i < 30; i++) q.frame(a, dt, NONE);
        q.frame(b, dt, EVEN, nullptr, true);
        CHECK(q.changed && q.g.begun() == 1 && length(q.out - a.at) < 0.005f,
              "one the plugin is sure of is glided over: %.4f m on its frame", double(length(q.out - a.at)));
        while (q.changed) q.frame(b, dt, NONE);
        CHECK(length(q.out - b.at) == 0, "and ends at the new camera");
        // nothing changed after all: nothing is done
        Run n;
        for (int i = 0; i < 30; i++) n.frame(a, dt, NONE);
        n.frame(a, dt, EVEN, nullptr, true);
        CHECK(!n.changed && n.g.begun() == 0, "sure of a change that isn't one: the frame goes out as it came");
        // not allowed: the plugin's word alone glides nothing
        Run u;
        for (int i = 0; i < 30; i++) u.frame(a, dt, NONE);
        u.frame(b, dt, NONE, nullptr, true);
        CHECK(!u.changed && u.g.begun() == 0, "and without the mod's leave nothing is glided");
    }

    // ---- the picture's own going is carried over a change, where the plugin says how the new camera goes
    {
        // a camera that wanders at 3 m/s, and a change to one that stands, 3 m off to the side and up; beside it the
        // same change from a camera that stood (PLAIN): what the glide alone does
        Run r, plain;
        Cam a, a0, b;
        const Vec v{2.4f, 1.8f, 0}, still{};
        for (int i = 0; i < 40; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE), plain.frame(a0, dt, NONE);
        b.at = a.at + Vec{-1, 2.5f, 1.2f}, b.yaw = 0.3f;
        Cam b0 = b;
        b0.at = a0.at + Vec{-1, 2.5f, 1.2f};
        Vec was = r.out, was0 = plain.out;
        const float before = length(v) * dt;
        r.frame(b, dt, EVEN, nullptr, true, &still), plain.frame(b0, dt, EVEN, nullptr, true, &still);
        // (the glide's own share of the frame is in both: what is left is the going carried on)
        const Vec on = (r.out - was) - (plain.out - was0);
        was = r.out, was0 = plain.out;
        r.frame(b, dt, NONE), plain.frame(b0, dt, NONE);
        const Vec after = (r.out - was) - (plain.out - was0);
        // (it comes to nothing over the glide's time, at first by 4 times itself over that time: a tenth less on the
        // change's own frame, a fifth on the next)
        CHECK(r.g.begun() == 1 && length(on - v * dt) < 0.1f * before && length(after - v * dt) < 0.25f * before &&
                  length(after) < length(on),
              "the picture went %.3f m a frame; over what the glide alone does it goes %.3f on the change and %.3f on "
              "the next, the same way", double(before), double(length(on)), double(length(after)));
        float jolt = 0, jolt0 = 0;
        Vec last = r.out - was, last0 = plain.out - was0;
        was = r.out, was0 = plain.out;
        int frames = 0;
        while (r.changed && frames < 600) {
            r.frame(b, dt, NONE), plain.frame(b0, dt, NONE);
            const Vec step = r.out - was, step0 = plain.out - was0;
            jolt = std::max(jolt, length(step - last)), jolt0 = std::max(jolt0, length(step0 - last0));
            last = step, last0 = step0, was = r.out, was0 = plain.out, frames++;
        }
        CHECK(jolt < 1.25f * jolt0 + 0.002f && length(r.out - b.at) == 0 && frames > 20,
              "and bends over to the new camera: %.4f m a frame is the most its step changes (%.4f for the glide alone), "
              "there after %d frames", double(jolt), double(jolt0), frames);
        // without that word the new camera is taken to go as the old one did. It doesn't, which the next frame says:
        // the picture goes on as it went all the same, and bends over to the new camera from there
        Run q;
        Even e;
        Cam c;
        for (int i = 0; i < 40; i++) c.at = c.at + v * dt, q.frame(c, dt, NONE), e.see(q, dt);
        b.at = c.at + Vec{-1, 2.5f, 1.2f};
        q.frame(b, dt, EVEN), e.see(q, dt);
        was = q.out;
        q.frame(b, dt, NONE), e.see(q, dt);
        const Vec next = q.out - was;
        while (q.changed) q.frame(b, dt, NONE), e.see(q, dt);
        CHECK(q.g.begun() == 1 && length(next - v * dt) < 0.05f && e.jolt < 1.5f && length(q.out - b.at) == 0,
              "with no word how the new camera goes the picture goes on as it went as well (%.3f m off on the next frame, with "
              "the glide in it), and bends over to it: its going changes by %.2f m/s a frame at the most",
              double(length(next - v * dt)), double(e.jolt));
    }
    // (a new camera that goes its own way: the picture's going is the same before and after)
    {
        Run r, plain;
        Cam a, a0, b;
        const Vec v{0, 4, 0}, w{-1.5f, 0, 0.5f}, still{};
        for (int i = 0; i < 40; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE), plain.frame(a0, dt, NONE);
        b.at = a.at + Vec{2, -3, 1};
        Cam b0;
        b0.at = a0.at + Vec{2, -3, 1};
        Vec was = r.out, was0 = plain.out;
        r.frame(b, dt, EVEN, nullptr, true, &w), plain.frame(b0, dt, EVEN, nullptr, true, &still);
        const Vec on = (r.out - was) - (plain.out - was0);
        was = r.out, was0 = plain.out;
        b.at = b.at + w * dt;
        r.frame(b, dt, NONE), plain.frame(b0, dt, NONE);
        const Vec after = (r.out - was) - (plain.out - was0);
        CHECK(length(on - v * dt) < 0.1f * length(v) * dt && length(after - v * dt) < 0.25f * length(v) * dt,
              "to a camera that goes its own way: over the glide's own, %.3f m a frame on the change, %.3f on the next "
              "(it went %.3f)", double(length(on)), double(length(after)), double(length(v) * dt));
        while (r.changed) b.at = b.at + w * dt, r.frame(b, dt, NONE);
        CHECK(length(r.out - b.at) == 0, "and ends on it");
    }
    // (the old camera's going is a guess: a wild one carries no more than kCarryMost)
    {
        Run r;
        Cam a, b;
        const Vec v{0, 60, 0}, still{};
        for (int i = 0; i < 40; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE);
        b.at = a.at + Vec{3, 0, 0};
        Vec was = r.out;
        r.frame(b, dt, EVEN, nullptr, true, &still);
        was = r.out;
        r.frame(b, dt, NONE);
        CHECK(length(r.out - was) < (kCarryMost + 0.5f) * dt, "a camera at 60 m/s to one that stands: %.3f m a frame carried on",
              double(length(r.out - was)));
        float furthest = 0;
        while (r.changed) r.frame(b, dt, NONE), furthest = std::max(furthest, length(r.out - b.at));
        CHECK(furthest < 3.6f, "and the picture is never further than %.2f m from the new camera (3 m as it began)", double(furthest));
    }
    // (a hop nobody asked for isn't taken for the camera's going)
    {
        Run r;
        Cam a, b;
        const Vec v{5, 0, 0}, still{};
        for (int i = 0; i < 40; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE);
        a.at = a.at + v * dt + Vec{0, 0.5f, 0};
        r.frame(a, dt, NONE);
        CHECK(!r.changed, "a hop of half a metre that nobody asked for goes into the picture as it is");
        for (int i = 0; i < 3; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE);
        b.at = a.at + Vec{0, 3, 1};
        Vec was = r.out;
        r.frame(b, dt, EVEN, nullptr, true, &still);
        const Vec on = r.out - was;
        // (the glide's own share of that frame goes towards the new camera, which is across and up from here)
        CHECK(std::fabs(on.x - v.x * dt) < 0.1f * v.x * dt && std::fabs(on.y) < 0.03f,
              "and a change of view a moment later goes on as the camera really went (%.3f m along, %.3f across)",
              double(on.x), double(on.y));
    }

    // ---- a cut that isn't ours, in the middle of a glide
    {
        Run r;
        Cam a, b, c;
        b.at = {5, 0, 0}, c.at = {40, 20, 3}, c.yaw = 2;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        for (int i = 0; i < 8; i++) r.frame(b, dt, i < 4 ? EVEN : NONE);
        CHECK(r.changed, "(gliding)");
        r.frame(c, dt, NONE);
        CHECK(!r.changed && r.g.begun() == 1, "a scene cuts in: its first frame is its own");
        r.frame(c, dt, NONE);
        CHECK(!r.changed, "and so is the next");
    }

    // ---- the game paused in the middle of a glide
    {
        Run r;
        Cam a, b;
        b.at = {5, 0, 0};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        for (int i = 0; i < 8; i++) r.frame(b, dt, NONE);
        const Vec was = r.out;
        for (int i = 0; i < 50; i++) r.frame(b, 0, NONE);
        CHECK(r.changed && length(r.out - was) == 0, "paused: the picture stays where it is");
        r.frame(b, dt, NONE);
        CHECK(r.changed && length(r.out - was) > 0.01f, "and goes on after");
    }

    // ---- a view that looks the other way; and no glide between views that have nothing to do with each other
    {
        Run r;
        Cam a, b;
        b.at = {3, 0, 0}, b.yaw = 2.9f;
        Even e;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE), e.see(r, dt);
        int frames = 0;
        do r.frame(b, dt, EVEN), e.see(r, dt), frames++; while (r.changed && frames < 600);
        CHECK(std::fabs(frames * dt - 2.9f / kTurnPace) < 3 * dt && e.twist < 1 && e.jolt < 1.5f && length(r.out - b.at) == 0,
              "to a view that looks the other way: a glide as well, %.2f s for the turn", double(frames * dt));
        Run s;
        Cam c;
        c.at = {80, 0, 0};
        for (int i = 0; i < 30; i++) s.frame(a, dt, NONE);
        s.frame(c, dt, EVEN);
        CHECK(!s.changed, "to one 80 m off: a cut");
        Run z;
        z.seconds = 0;
        Cam d;
        d.at = {3, 0, 0};
        for (int i = 0; i < 30; i++) z.frame(a, dt, NONE);
        z.frame(d, dt, EVEN);
        CHECK(!z.changed && z.g.begun() == 0, "switched off: a cut");
    }

    // ---- after a cut that wasn't ours the camera's going is taken up anew
    {
        Run r;
        Cam c;
        for (int i = 0; i < 30; i++) r.frame(c, dt, NONE);
        c.at = c.at + Vec{300, 0, 0};
        r.frame(c, dt, NONE);
        bool any = false;
        for (int i = 0; i < 60; i++) c.at = c.at + Vec{20 * dt, 0, 0}, r.frame(c, dt, EVEN), any = any || r.changed;
        CHECK(!any && r.g.begun() == 0, "put somewhere else, and then a change announced: nothing made of it");
    }

    // ---- from a camera that stood still to one that goes with a car
    {
        Run r;
        Cam a, b;
        b.at = {3, 0, 0};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        for (int i = 0; i < 200; i++) b.at = b.at + Vec{30 * dt, 0, 0}, r.frame(b, dt, i < 15 ? EVEN : NONE);
        CHECK(r.g.begun() == 1 && !r.changed && length(r.out - b.at) == 0, "the new camera goes off at 108 km/h: one glide, and it ends on it");
    }

    // ---- into first person while the player turns his view: the picture stays behind his eyes
    {
        Run r;
        Cam a, b;
        a.at = {-2.2f, -0.4f, 0.3f};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, ARRIVE);
        bool behind = true;
        for (int i = 0; i < 12; i++) {
            b.yaw += 0.08f;  // (275 degrees a second)
            r.frame(b, dt, NONE);
            const Vec to = r.out - b.at;
            behind = behind && dot(to, b.forward()) < -0.9f * length(to) * 0.98f && r.sound();
        }
        CHECK(r.changed && behind, "the view turned during the glide: the picture comes in from behind it all the way");
    }

    // ---- the curve a glide goes by
    {
        bool even = true, leave = true, falls = true;
        for (int i = 0; i <= 100; i++) {
            const float u = i / 100.f;
            even = even && std::fabs(ease(0, u) - (1 - u * u * (3 - 2 * u))) < 1e-6f;
            leave = leave && std::fabs(ease(3, u) - (1 - u) * (1 - u) * (1 - u)) < 1e-6f;
            for (float m = 0; m <= 3; m += 0.25f)
                falls = falls && ease(m, u) >= -1e-6f && ease(m, u) <= 1 + 1e-6f && (i == 0 || ease(m, u) <= ease(m, (i - 1) / 100.f) + 1e-6f);
        }
        CHECK(even && leave && falls, "the curve: gentle both ways at 0, off at once at 3, and it only ever falls between them");
    }

    // ---- into first person, on foot: the picture sets off for the eyes, the game is asked on the way, and its
    // change of view is somewhere inside the one move
    for (int late = 1; late <= 4; late++) {
        Run r;
        Cam third, first;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f}, third.pitch = -0.12f;  // 2 m behind him, over his right shoulder
        first.at = eyes, first.pitch = 0.05f, first.lens = 58;
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        const float far = length(eyes - third.at);
        bool whole = true, nearer = true, off = true;
        float left = far, pace = 0, most = 0, jolt = 0, least = far, turnMost = 0;
        Vec was = r.out, looked = r.forward;
        int frames = 0, ask = -1, cutAt = 0;  // ask: the frame the script asks the game on (the one after the word)
        float atCut = 0, paceAtCut = 0;
        while (frames < 600) {
            const bool cut = ask >= 0 && frames >= ask + late;
            r.frame(cut ? first : third, dt, ask >= 0 && frames >= ask ? ARRIVE : NONE, ask < 0 || frames < ask + 12 ? &eyes : nullptr);
            frames++;
            if (ask < 0 && r.g.asks()) ask = frames;
            const float now = length(r.out - eyes), went = length(r.out - was) / dt;
            nearer = nearer && now <= left + 1e-4f;
            whole = whole && r.sound();
            if (!cut) least = std::min(least, now), off = off && r.g.begun() == 0;
            if (cut && !cutAt) cutAt = frames, atCut = now, paceAtCut = went;
            most = std::max(most, went), jolt = std::max(jolt, std::fabs(went - pace));
            turnMost = std::max(turnMost, degrees(r.forward, looked));
            left = now, pace = went, was = r.out, looked = r.forward;
            if (cut && !r.changed) break;
        }
        const float stop = std::max(kShort, kShortShare * far);
        CHECK(nearer && whole, "into first person, the game %d frame(s) after it is asked: the picture only ever nears the eyes", late);
        CHECK(off && least > stop - 1e-3f, "before the game's change it stays %.2f m short of them (%.2f)", double(stop), double(least));
        CHECK(r.g.begun() == 1 && r.g.led() == 1 && atCut < stop + 0.35f * far, "asked %.0f ms in, the change comes with %.2f m to go, at %.1f m/s",
              double(ask * dt * 1000), double(atCut), double(paceAtCut));
        CHECK(jolt < 0.2f * most + 0.6f, "one move: its speed changes by %.2f m/s a frame at most (%.1f m/s at its fastest)", double(jolt), double(most));
        CHECK(turnMost < 1.2f, "its turn is gentle: %.2f degrees a frame at most", double(turnMost));
        CHECK(frames * dt < 0.75f && !r.changed && length(r.out - eyes) == 0 && r.lens == 58, "%.2f s in all, and then the frame is the game's own",
              double(frames * dt));
    }

    // ---- the same into a car's seat from 6.5 m behind it: a longer way takes longer
    {
        Run r;
        Cam third, first;
        const Vec eyes{0, 0, 1.2f};
        third.at = eyes + Vec{-6.2f, 0, 1.9f}, third.pitch = -0.2f;
        first.at = eyes, first.lens = 55;
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        const float far = length(eyes - third.at);
        bool nearer = true;
        float left = far, pace = 0, most = 0, jolt = 0;
        Vec was = r.out;
        int frames = 0, ask = -1;
        while (frames < 600) {
            const bool cut = ask >= 0 && frames >= ask + 2;
            r.frame(cut ? first : third, dt, ask >= 0 ? ARRIVE : NONE, ask < 0 || frames < ask + 12 ? &eyes : nullptr);
            frames++;
            if (ask < 0 && r.g.asks()) ask = frames;
            const float now = length(r.out - eyes), went = length(r.out - was) / dt;
            nearer = nearer && now <= left + 1e-4f;
            most = std::max(most, went), jolt = std::max(jolt, std::fabs(went - pace));
            left = now, pace = went, was = r.out;
            if (cut && !r.changed) break;
        }
        CHECK(nearer && r.g.begun() == 1 && jolt < 0.2f * most + 0.6f && frames * dt < 0.9f && length(r.out - eyes) == 0,
              "into a car's seat from %.1f m: asked %.0f ms in, %.2f s in all, %.0f m/s at its fastest", double(far), double(ask * dt * 1000),
              double(frames * dt), double(most));
    }

    // ---- the game takes its time: the picture waits a little short of the eyes, and goes on when the change comes
    {
        Run r;
        Cam third, first;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f}, first.at = eyes;
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        const float far = length(eyes - third.at), stop = std::max(kShort, kShortShare * far);
        bool nearer = true;
        float left = far, jolt = 0, pace = 0;
        Vec was = r.out;
        for (int i = 0; i < 40; i++) {
            r.frame(third, dt, ARRIVE, &eyes);
            const float now = length(r.out - eyes), went = length(r.out - was) / dt;
            nearer = nearer && now <= left + 1e-4f, jolt = std::max(jolt, std::fabs(went - pace));
            left = now, pace = went, was = r.out;
        }
        CHECK(nearer && std::fabs(left - stop) < 1e-3f && pace < 1e-3f && r.g.asks(), "the game takes its time: the picture waits %.2f m short of the eyes",
              double(left));
        int frames = 0;
        jolt = 0;
        while (frames++ < 600) {
            r.frame(first, dt, ARRIVE, frames < 5 ? &eyes : nullptr);
            const float now = length(r.out - eyes), went = length(r.out - was) / dt;
            nearer = nearer && now <= left + 1e-4f, jolt = std::max(jolt, std::fabs(went - pace));
            left = now, pace = went, was = r.out;
            if (!r.changed) break;
        }
        CHECK(nearer && jolt < 1.f && r.g.begun() == 1 && length(r.out - eyes) == 0, "and goes on gently when it comes (%.2f m/s a frame at most)", double(jolt));
    }

    // ---- the game doesn't change its view at all: back out to the view that is
    {
        Run r;
        Cam third;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f};
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        for (int i = 0; i < 30; i++) r.frame(third, dt, ARRIVE, &eyes);
        const float in = length(r.out - third.at);
        bool back = true;
        float left = in, jolt = 0, pace = 0;
        Vec was = r.out;
        int frames = 0;
        while (frames++ < 600) {
            r.frame(third, dt, NONE);
            const float now = length(r.out - third.at), went = length(r.out - was) / dt;
            back = back && now <= left + 1e-4f, jolt = std::max(jolt, std::fabs(went - pace));
            left = now, pace = went, was = r.out;
            if (!r.changed) break;
        }
        CHECK(in > 1 && back && jolt < 1.f && r.g.begun() == 0 && length(r.out - third.at) == 0, "first person never came: back out to the view that is, gently");
    }

    // ---- he changed his mind on the way in (the next view was picked before the game was asked)
    {
        Run r;
        Cam third;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f};
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        Even e;
        for (int i = 0; i < 6; i++) r.frame(third, dt, NONE, &eyes), e.see(r, dt);
        const float in = length(r.out - third.at), left = length(r.out - eyes);
        float nearest = left;
        int frames = 0;
        do {
            r.frame(third, dt, NONE), e.see(r, dt);
            nearest = std::min(nearest, length(r.out - eyes));
        } while (r.changed && frames++ < 600);
        CHECK(in > 0.1f && nearest < left && nearest > (1 - kBackMost) * left - 0.05f && e.jolt < 2.5f,
              "another view picked on the way in, at %.1f m/s: it slows down, by %.2f m of the %.2f to his eyes, and turns back (%.2f m/s a frame at the most)",
              double(e.fastest), double(left - nearest), double(left), double(e.jolt));
        CHECK(length(r.out - third.at) == 0 && r.g.led() == 1, "and ends on the view that is");
        // from further off it is faster, and half way in there is less room: it still never stops dead
        Run far_;
        Cam boat = behind({0, 0, 1.6f}, 13, 1, 0.2f);
        Even f;
        for (int i = 0; i < 30; i++) far_.frame(boat, dt, NONE), f.see(far_, dt);
        int n = 0;
        do far_.frame(boat, dt, NONE, &eyes), f.see(far_, dt); while (!far_.g.asks() && n++ < 100);
        nearest = 99, n = 0;
        do far_.frame(boat, dt, NONE), f.see(far_, dt), nearest = std::min(nearest, length(far_.out - eyes));
        while (far_.changed && n++ < 600);
        CHECK(f.fastest > 20 && nearest > 1 && f.jolt < 6 && length(far_.out - boat.at) == 0,
              "the same behind a long boat, at %.0f m/s: no nearer his eyes than %.1f m, %.1f m/s a frame at the most", double(f.fastest), double(nearest), double(f.jolt));
    }

    // ---- a scene cuts in on the way: that stays a cut, and there is no way in after it
    {
        Run r;
        Cam third, scene;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f}, scene.at = {40, 12, 3}, scene.yaw = 2;
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        for (int i = 0; i < 8; i++) r.frame(third, dt, NONE, &eyes);
        r.frame(scene, dt, NONE, &eyes);
        bool own = !r.changed;
        for (int i = 0; i < 40; i++) r.frame(scene, dt, NONE, &eyes), own = own && !r.changed;
        CHECK(own && r.g.begun() == 0 && r.g.led() == 1, "a scene cuts in on the way: a cut, and the scene's frames are left alone");
    }

    // ---- on the way in while he runs: the camera and the eyes both go, the picture goes with them
    {
        Run r;
        Cam third, first;
        const Vec v{0, 6, 0};
        Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-2, -0.35f, 0.4f};
        for (int i = 0; i < 30; i++) eyes = eyes + v * dt, third.at = third.at + v * dt, r.frame(third, dt, NONE);
        bool nearer = true;
        float left = length(r.out - eyes), jolt = 0, pace = 0;
        Vec was = r.out - eyes;
        int frames = 0, ask = -1;
        while (frames < 600) {
            eyes = eyes + v * dt, third.at = third.at + v * dt, first.at = eyes;
            const bool cut = ask >= 0 && frames >= ask + 2;
            r.frame(cut ? first : third, dt, ask >= 0 ? ARRIVE : NONE, ask < 0 || frames < ask + 12 ? &eyes : nullptr);
            frames++;
            if (ask < 0 && r.g.asks()) ask = frames;
            const float now = length(r.out - eyes), went = length(r.out - eyes - was) / dt;
            nearer = nearer && now <= left + 1e-3f, jolt = std::max(jolt, std::fabs(went - pace));
            left = now, pace = went, was = r.out - eyes;
            if (cut && !r.changed) break;
        }
        CHECK(nearer && jolt < 3.f && r.g.begun() == 1 && length(r.out - eyes) == 0, "at a run (6 m/s): the same move, seen from him (%.2f m/s a frame at most)",
              double(jolt));
    }

    // ---- the camera is at his head already (a wall behind him), or the way in is switched off: nothing before the change
    {
        Run r, z;
        Cam third, first;
        const Vec eyes{0, 0, 1.6f};
        third.at = eyes + Vec{-0.38f, 0, 0.05f}, first.at = eyes;
        for (int i = 0; i < 30; i++) r.frame(third, dt, NONE);
        bool touched = false;
        for (int i = 0; i < 14; i++) r.frame(third, dt, ARRIVE, &eyes), touched = touched || r.changed;
        r.frame(first, dt, ARRIVE, &eyes);
        CHECK(!touched && r.g.asks() && r.changed && r.g.begun() == 1 && length(r.out - third.at) < 0.02f,
              "the camera at his head already: no way in, the game is asked at once, and the change is glided over");
        z.seconds = 0;
        third.at = eyes + Vec{-2, -0.35f, 0.4f};
        for (int i = 0; i < 30; i++) z.frame(third, dt, NONE);
        touched = false;
        for (int i = 0; i < 14; i++) z.frame(third, dt, ARRIVE, &eyes), touched = touched || z.changed;
        z.frame(first, dt, ARRIVE, &eyes);
        CHECK(!touched && !z.changed && z.g.led() == 0 && z.g.asks(), "switched off: no way in either");
    }

    // ---- the way in at 30, 60 and 144 frames a second
    {
        float at[3];
        const float rates[3] = {30, 60, 144};
        for (int n = 0; n < 3; n++) {
            Run r;
            Cam third;
            const Vec eyes{0, 0, 1.6f};
            third.at = eyes + Vec{-2, -0.35f, 0.4f};
            const float step = 1 / rates[n];
            for (int i = 0; i < 30; i++) r.frame(third, step, NONE);
            for (int i = 0; i < int(rates[n] / 6 + 0.5f); i++) r.frame(third, step, NONE, &eyes);  // 1/6 s: whole frames at each
            at[n] = length(r.out - third.at);
        }
        CHECK(std::fabs(at[0] - at[1]) < 0.01f && std::fabs(at[1] - at[2]) < 0.01f, "a sixth of a second in: %.2f, %.2f and %.2f m at 30, 60 and 144 fps",
              double(at[0]), double(at[1]), double(at[2]));
    }

    // ---- he looks round with the stick while a change of view may be glided over. His log, Jan 1, 2:38 and 2:46 AM: the
    // camera went round so fast that frame after frame was taken for a cut. The picture was held where it was, and as
    // soon as changes were no longer glided over the rest of the way went by in one frame, 37 and 58 degrees of it.
    for (const bool knows : {true, false}) {
        Run r;
        Even e, cam;
        Run bare;  // (the camera's own going, for what is the look's and what the glide's)
        float round = 0, rate = 0, lag = 0;
        bool touched = false;
        for (int i = 0; i < 160; i++) {
            rate += ((i >= 40 && i < 80 ? 3.f : 0.f) - rate) * (1 - std::exp(-dt / 0.06f)), round += rate * dt;
            const Cam c = behind({0, 0, 1}, 12, 2, round);
            r.same = knows && i > 0;
            r.frame(c, dt, i >= 20 && i < 60 ? EVEN : NONE), bare.frame(c, dt, NONE);  // (the leave ends in the middle of it)
            e.see(r, dt), cam.see(bare, dt), touched = touched || r.changed;
            lag = std::max(lag, length(r.out - c.at));
        }
        if (knows)
            CHECK(!touched && r.g.begun() == 0, "a look round at %.0f m/s, and the plugin knows that it is the same camera: every frame goes out as it came", double(cam.fastest));
        else
            CHECK(r.g.begun() <= 1 && e.jolt < cam.jolt + 0.5f && e.fastest < 1.2f * cam.fastest && lag < 1.5f && length(r.out - r.was.at) == 0,
                  "the same where it doesn't know: never held, never let go of (%.2f m behind at the most; %.1f m/s a frame, the camera itself %.1f)",
                  double(lag), double(e.jolt), double(cam.jolt));
    }

    // ---- a camera known to be the same is put somewhere else with its vehicle: no glide of that, and nothing learned from it
    {
        Run r;
        Cam c;
        bool touched = false;
        for (int i = 0; i < 60; i++) {
            c.at = c.at + Vec{10 * dt, 0, 0};
            if (i == 30) c.at = c.at + Vec{0, 250, 0};
            r.same = i > 0, r.frame(c, dt, EVEN), touched = touched || r.changed;
        }
        CHECK(!touched && r.g.begun() == 0, "the same camera, put somewhere else with its vehicle: the frames are its own");
        r.same = false, c.at = c.at + Vec{10 * dt, 2, 0}, r.frame(c, dt, EVEN);
        CHECK(r.changed && r.g.begun() == 1, "and a change of view after it is glided over");
    }

    // ---- the new camera hops on its second frame (his log, Jan 1, 2:38 AM, flicking through the views: 1.3 m in one
    // frame just after a change): that is part of the change, and glided over with it
    {
        Run r;
        Even e;
        Cam a, b;
        const Vec v{12, 0, 0};
        b.yaw = 0.2f;
        for (int i = 0; i < 40; i++) a.at = a.at + v * dt, r.frame(a, dt, NONE), e.see(r, dt);
        b.at = a.at + v * dt + Vec{4, 0.5f, -0.6f};
        r.frame(b, dt, EVEN), e.see(r, dt);
        for (int i = 0; i < 90; i++) {
            b.at = b.at + v * dt;
            if (i == 0) b.at = b.at + Vec{0.8f, 0, 0.2f};
            r.frame(b, dt, i < 15 ? EVEN : NONE), e.see(r, dt);
        }
        CHECK(e.jolt < 2 && !r.changed && r.g.begun() == 1, "the new camera hops 0.8 m on its second frame: glided over with the change (%.2f m/s a frame at the most, the hop is 49)", double(e.jolt));
    }

    // ---- the new camera looks elsewhere on its first frame than on its second (his log, Jan 1, 4:03 AM: the game's first
    // person in a helicopter, 7 degrees, with the picture still 22 m off): that turn is part of the change as well. It
    // swung the picture 2.9 m in one frame, and had it turn for seven more.
    for (const bool told : {true, false}) {
        Run r;
        Even e;
        Vec craft{0, 0, 100};
        const float v = 17;
        Cam a, b;
        a.pitch = -9 / 57.3f, b.lens = 58;
        const auto fly = [&] { craft.x += v * dt, a.at = craft + Vec{-21.9f, 0, 3}, b.at = craft + Vec{0.5f, 0, 1}; };
        for (int i = 0; i < 30; i++) fly(), r.frame(a, dt, NONE), e.see(r, dt);
        fly(), b.pitch = 7.4f / 57.3f, b.yaw = -3 / 57.3f, r.frame(b, dt, ARRIVE), e.see(r, dt);
        b.pitch = b.yaw = 0;
        for (int i = 0; i < 120; i++) fly(), r.frame(b, dt, told && i < 12 ? ARRIVE : NONE), e.see(r, dt);
        CHECK(e.jolt < 5 && e.twist < 0.5f && !r.changed && r.g.begun() == 1 && length(r.out - b.at) == 0,
              "the new camera looks 8 degrees elsewhere on its first frame, 22 m from the picture%s: one glide (its going changes by %.2f m/s a frame at the most, its turning by %.2f radians a second)",
              told ? "" : " (and the mod's leave is over by then)", double(e.jolt), double(e.twist));
    }
    // (him looking behind is to be there at once, glide or not)
    {
        Run r;
        Cam a, b;
        a.at = {-6, 0, 1.5f};
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        for (int i = 0; i < 12; i++) r.frame(b, dt, ARRIVE);
        const bool gliding = r.changed;
        b.yaw = 3.14159f;
        r.frame(b, dt, ARRIVE);
        CHECK(gliding && degrees(r.forward, b.forward()) < 12, "he looks behind him in the middle of it: that view is there at once (%.1f degrees off)", double(degrees(r.forward, b.forward())));
    }
    // (a hop back is no going: what goes the other way after it isn't taken for more of the same)
    {
        Run r;
        Even e;
        Cam a, b;
        a.at = {-6, 0, 1.5f};
        float car = 0;
        const auto at = [&](float x, float z) { return Vec{car + x, 0, z}; };
        const auto drive = [&] { car += 15 * dt, a.at = at(-6, 1.5f); };
        for (int i = 0; i < 30; i++) drive(), r.frame(a, dt, NONE), e.see(r, dt);
        drive(), b.at = at(-0.8f, 0), r.frame(b, dt, EVEN), e.see(r, dt);
        for (int i = 0; i < 2; i++) drive(), b.at = at(0, 0), r.frame(b, dt, EVEN), e.see(r, dt);
        for (int i = 0; i < 120; i++) drive(), b.at = at(-1, 0), r.frame(b, dt, i < 12 ? EVEN : NONE), e.see(r, dt);
        CHECK(e.jolt < 4 && !r.changed && length(r.out - b.at) == 0, "0.8 m off on its first frame, and another view 1 m the other way two frames later: even all the way (%.2f m/s a frame at the most)", double(e.jolt));
    }
    // ---- the first frames that are looked at: how the camera goes isn't known yet, and is no change of view
    for (const float v : {8.f, 30.f, 90.f, 115.f}) {
        Run r;
        Cam a;
        bool touched = false;
        for (int i = 0; i < 40; i++) a.at.x += v * dt, r.frame(a, dt, EVEN), touched = touched || r.changed;
        CHECK(!touched && r.g.begun() == 0, "looked at from a start at %.0f m/s, a change announced: none seen", double(v));
        const Vec was = r.out;
        Cam b;
        b.at = a.at + Vec{5 + v * dt, 0, 0};
        r.frame(b, dt, EVEN);
        CHECK(r.g.begun() == 1 && std::fabs(r.out.x - was.x - v * dt) < 0.1f, "and the change that comes then is, at that speed (%.3f m off)", double(std::fabs(r.out.x - was.x - v * dt)));
    }

    // ---- the view turns as it changes, and the new one doesn't (or the other way round): the picture goes on turning
    for (const bool first : {true, false}) {
        Run r;
        Even e;
        float round = 0, rate = 2;
        for (int i = 0; i < 160; i++) {
            const bool now = i >= 60;
            round += (now == first ? 0 : rate) * dt;
            Cam c = behind({0, 0, 1}, now ? 5.5f : 6.5f, 2, round);
            c.lens = now ? 62.f : 50.f;
            r.frame(c, dt, i >= 60 && i < 70 ? EVEN : NONE), e.see(r, dt);
        }
        CHECK(e.twist < 0.5f && e.jolt < 3 && !r.changed && r.g.begun() == 1,
              "%s: its turning changes by %.2f radians a second a frame at the most, its going by %.2f m/s",
              first ? "a view turned at 115 degrees a second gives way to one that stands" : "and the other way round", double(e.twist), double(e.jolt));
    }

    // ---- two views of his car from opposite sides: round it, and not through it
    {
        Run r;
        Even e;
        const Vec car{10, 20, 1};
        const Cam a = behind(car, 6, 1, 0.4f), b = behind(car, 7, 1.5f, 0.4f + 2.8f);
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE), e.see(r, dt);
        float nearest = 99, off = 0;
        int frames = 0;
        do {
            r.frame(b, dt, EVEN), e.see(r, dt);
            nearest = std::min(nearest, length(r.out - car));
            off = std::max(off, degrees(r.forward, (car - r.out) * (1 / length(car - r.out))));
        } while (r.changed && frames++ < 600);
        CHECK(nearest > 5.5f && off < 6 && e.twist < 0.5f && e.jolt < 3 && length(r.out - b.at) == 0,
              "from one side of his car to the other: round it, never nearer than %.1f m and looking at it all the way (%.1f degrees off at the most)",
              double(nearest), double(off));
        // and up to 45 degrees apart straight across, as all of getting out of a car did
        Run q;
        const Cam c = behind(car, 7, 1.5f, 0.4f + 0.75f);
        for (int i = 0; i < 30; i++) q.frame(a, dt, NONE);
        q.frame(c, dt, EVEN);
        float aside = 0;
        const Vec across = (c.at - a.at) * (1 / length(c.at - a.at));
        while (q.changed) q.frame(c, dt, NONE), aside = std::max(aside, length(cross(q.out - a.at, across)));
        CHECK(aside < 0.01f, "43 degrees apart: straight across, as before");
    }

    // ---- the camera turns on the spot with the picture still a long way off (his log, Jan 1, 2:17 PM: he got off a quad
    // at 14 m/s, and the game's camera on the other side of him panned 0.8, 2.2 and 2.2 degrees from its third frame on):
    // the picture's place doesn't swing along. Its going changed by 30 m/s from one frame to the next.
    {
        Run r;
        Even e;
        Vec him{0, 0, 1};
        float pan = 0, off = 0;
        const auto there = [&] {
            Cam c = behind(him, 6.5f, 1, 3.1f);
            c.yaw += pan;
            return c;
        };
        for (int i = 0; i < 30; i++) him.x += 14 * dt, r.frame(behind(him, 11, 1.5f, 0), dt, NONE), e.see(r, dt);
        int frames = 0;
        do {
            him.x += 14 * dt;
            pan += frames == 2 ? 0.014f : frames == 3 || frames == 4 ? 0.038f : 0;
            r.frame(there(), dt, frames < 18 ? EVEN : NONE), e.see(r, dt);
            const Vec to = him - r.out;
            off = std::max(off, degrees(r.forward, to * (1 / length(to))));
        } while (r.changed && frames++ < 600);
        CHECK(e.jolt < 6 && off < 15 && frames < 100 && r.g.begun() == 1 && length(r.out - there().at) == 0,
              "half round him as he goes at 14 m/s, and the new camera pans 5 degrees on the spot: one even move (%.1f m/s a frame at the most), he is %.0f degrees off its middle at the most",
              double(e.jolt), double(off));
    }
    // (a pan that is over as suddenly as it came, and fast enough to be a change of its own: the place doesn't swing on)
    for (const int lasts : {1, 2, 4, 9}) {
        Run r;
        Even e;
        const Vec him{0, 0, 1};
        float off = 0;
        Cam c = behind(him, 4.6f, 1, 3);
        for (int i = 0; i < 30; i++) r.frame(behind(him, 10, 1.5f, 0), dt, NONE), e.see(r, dt);
        int frames = 0;
        do {
            if (frames >= 2 && frames < 2 + lasts) c.yaw += 0.044f;
            r.frame(c, dt, frames < 18 ? EVEN : NONE), e.see(r, dt);
            const Vec to = him - r.out;
            off = std::max(off, degrees(r.forward, to * (1 / length(to))));
        } while (r.changed && frames++ < 600);
        CHECK(e.jolt < 6 && off < 2.5f * float(lasts) + 16 && length(r.out - c.at) == 0,
              "it pans 2.5 degrees a frame for %d: %.1f m/s a frame at the most, and he is %.0f degrees off the middle at the most (%.0f off that camera's)",
              lasts, double(e.jolt), double(off), 2.52 * lasts);
    }
    // (and one that pans, and then much faster from one frame to the next, which is a change of its own: no more does it)
    for (const float first : {1.f, 2.f}) for (const float then : {4.f, 7.f}) for (const int lasts : {3, 8}) {
        Run r;
        Even e;
        Cam c = behind(Vec{0, 0, 1}, 4.6f, 1, 3);
        for (int i = 0; i < 30; i++) r.frame(behind(Vec{0, 0, 1}, 10, 1.5f, 0), dt, NONE), e.see(r, dt);
        int frames = 0;
        do {
            c.yaw += (frames >= 2 && frames < 9 ? first : frames >= 9 && frames < 9 + lasts ? then : 0) * dt;
            r.frame(c, dt, frames < 30 ? EVEN : NONE), e.see(r, dt);
        } while (r.changed && frames++ < 600);
        CHECK(e.jolt < 6 && length(r.out - c.at) == 0, "it pans at %.0f radians a second, and then at %.0f for %d frames: %.1f m/s a frame at the most",
              double(first), double(then), lasts, double(e.jolt));
    }
    // (and one that shakes doesn't shake the picture 10 m from it)
    {
        Run r;
        Even e;
        const Vec him{0, 0, 1};
        for (int i = 0; i < 30; i++) r.frame(behind(him, 6, 1.5f, 0), dt, NONE), e.see(r, dt);
        int frames = 0;
        do {
            Cam c = behind(him, 5, 1, 2.6f);
            c.yaw += 0.012f * std::sin(float(frames) * 1.3f), c.pitch += 0.012f * std::cos(float(frames) * 1.7f);
            r.frame(c, dt, frames < 18 ? EVEN : NONE), e.see(r, dt);
        } while (r.changed && frames++ < 600);
        CHECK(e.jolt < 4, "the new camera shakes by 0.7 degrees: the picture's going changes by %.1f m/s a frame at the most", double(e.jolt));
    }
    // ---- but where the new camera goes round him as it turns (he looks round with the stick), the picture goes round him
    // as well: he stays in its middle
    for (const float back : {2.5f, 6.f}) {
        Run r;
        Vec him{0, 0, 1};
        float round = 3, rate = 0, off = 0, went = 0;
        for (int i = 0; i < 30; i++) him.x += 10 * dt, r.frame(behind(him, 9, 1.5f, 0), dt, NONE);
        int frames = 0;
        do {
            rate += ((frames >= 3 && frames < 20 ? 2.5f : 0) - rate) * share(dt, 0.06f);  // (as the game's stick does)
            him.x += 10 * dt, round += rate * dt, went += rate * dt;
            r.frame(behind(him, back, 1, round), dt, frames < 18 ? EVEN : NONE);
            const Vec to = him - r.out;
            off = std::max(off, degrees(r.forward, to * (1 / length(to))));
        } while (r.changed && frames++ < 600);
        CHECK(off < 22 && went > 0.5f, "the stick turns the new camera round him, %.1f m off, by %.0f degrees: he is %.0f degrees off the picture's middle at the most",
              double(back), double(went * 57.3f), double(off));
    }

    // ---- he looks round with the stick from the seat, and 0.4 s into that view the chase camera is back, which goes round
    // him with the same stick: what the seat's camera turned on the spot says nothing of it, and he stays in the middle
    {
        Run r;
        const Vec him{0, 0, 1};
        float yaw = 0, rate = 0, off = 0;
        int n = 0;
        const auto go = [&] { rate += ((n++ > 33 ? 3.f : 0) - rate) * share(dt, 0.06f), yaw += rate * dt; };
        for (int i = 0; i < 31; i++) go(), r.frame(behind(him, 7, 1, yaw), dt, NONE);
        for (int i = 0; i < 24; i++) {
            Cam seat;
            go(), seat.yaw = yaw, seat.at = him, r.frame(seat, dt, EVEN, nullptr, i == 0);
        }
        int frames = 0;
        do {
            go(), r.frame(behind(him, 7, 1, yaw), dt, EVEN, nullptr, frames == 0);
            const Vec to = him - r.out;
            if (length(to) > 2) off = std::max(off, degrees(r.forward, to * (1 / length(to))));
        } while (r.changed && frames++ < 600);
        CHECK(off < 12, "from the seat back to the chase camera, both turning with the stick: he is %.0f degrees off the picture's middle at the most", double(off));
    }

    // ---- first person is picked while the glide before is still under way: it goes on, and the way in on top of it
    {
        Run r;
        Even e;
        Cam a, b, first;
        const Vec eyes{0, 0, 1.6f};
        a = behind(eyes, 7.5f, 0.8f, 0.5f), b = behind(eyes, 5.5f, 0.4f, 0), b.lens = 62, first.at = eyes, first.lens = 60;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE), e.see(r, dt);
        r.frame(b, dt, EVEN, nullptr, true), e.see(r, dt);
        for (int i = 0; i < 6; i++) r.frame(b, dt, NONE), e.see(r, dt);
        int asked = 0;
        while (!(asked && r.g.asks()) && asked < 100) r.frame(b, dt, NONE, &eyes), e.see(r, dt), asked++;
        const float left = length(r.out - eyes);
        for (int i = 0; i < 4; i++) r.frame(b, dt, ARRIVE, &eyes), e.see(r, dt);
        int frames = 0;
        do r.frame(first, dt, ARRIVE, frames < 8 ? &eyes : nullptr), e.see(r, dt); while (r.changed && frames++ < 600);
        CHECK(asked > 8 && left < 3 && e.jolt < 6 && e.twist < 0.6f && r.g.begun() == 2 && r.g.led() == 1 && length(r.out - eyes) == 0,
              "first person picked a tenth of a second into another glide: one move (%.1f m/s a frame and %.2f radians a second at the most)",
              double(e.jolt), double(e.twist));
    }

    // ---- ... and on the very frame of another change (the drift camera is let go of for it): it sets off all the same
    {
        Run r;
        const Vec eyes{0, 0, 1.6f};
        const Cam a = behind(eyes, 5.5f, 0.4f, 0), b = behind(eyes, 5.8f, 0.5f, 0.02f);
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN, &eyes, true);
        CHECK(r.g.leading() && !r.g.asks(), "first person picked on the frame the camera under it changes: the picture sets off, the game is not asked at once");
        for (int i = 0; i < 9; i++) r.frame(b, dt, NONE, &eyes);
        CHECK(length(r.out - eyes) < 4.5f && r.g.leading(), "and it is on its way");
    }

    // ---- the lens goes on as it went, as another change comes half way
    {
        Run r;
        Cam a, b, c;
        b.at = {4, 0, 0}, b.lens = 70, c.at = {5, 1, 0}, c.lens = 60;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        float was = r.lens, pace = 0, jolt = 0;
        for (int i = 0; i < 90; i++) {
            r.frame(i < 14 ? b : c, dt, i < 30 ? EVEN : NONE);
            const float now = (r.lens - was) / dt;
            jolt = std::max(jolt, std::fabs(now - pace)), pace = now, was = r.lens;
        }
        CHECK(jolt < 16 && r.lens == 60 && !r.changed, "the lens as well: it goes at 60 degrees a second and never changes by more than %.1f a frame", double(jolt));
    }

    // ---- he looks behind, where the game itself cuts there and back (the views from inside, an aircraft). His word, Jan 1,
    // 2:41 PM: "the reverse camera is too aggressive of a switch. It needs to be smoother. And then once you're done holding
    // R3, it should instantly come back and recenter smoothly."
    {
        constexpr float out = 0.96f, back = 0.82f;
        struct Said {
            float spin = 0, pace = 0, whole = 0, half = 0, right = 0, off = 0, hop = 0, first = 0, tilt = 0;
            bool sound = true;
        };
        // LATE frames after the button the game's view changes; he holds it for HOLDS seconds. ROUND: it is an aircraft's
        // camera, this far off; 0: his eyes, looking DOWN radians down. It goes 40 m/s and turns at TURN radians a second.
        const auto look = [&](float holds, float round, float down, float turn, int late, float fps, Said* let, float hopped = 0) {
            const float d = 1 / fps;
            Run r;
            Even e;
            Said n;
            r.seconds = 0.55f;
            float heading = 0.4f;
            Vec place;
            const auto cam = [&](bool behind_) {
                if (round > 0) return behind(place, round, 0.25f * round, heading + (behind_ ? kPi : 0.f));
                Cam c;
                c.at = place + Vec{0, 0, 1.2f}, c.yaw = heading + (behind_ ? kPi : 0.f), c.pitch = -down;
                return c;
            };
            const auto go = [&] { heading += turn * d, place = place + Vec{std::cos(heading), std::sin(heading), 0} * (40 * d); };
            const int pressed = 40, released = pressed + int(holds * fps), all = released + int(3 * fps);
            bool was = false, done = false;
            float since = 0, from = 0;
            for (int i = 0; i < all; i++) {
                go();
                const bool held = i >= pressed && i < released, is = i >= pressed + late && i < released + late;
                const float ago = float(i < released ? i - pressed : i - released) * d;
                r.flip = i >= pressed && ago < 0.4f ? (held ? out : back) : 0.f, r.side = held ? 1.f : -1.f;
                Cam c = cam(is);
                if (is != was && hopped != 0) c.yaw += hopped;
                const Vec f0 = r.forward, r0 = r.out;
                r.frame(c, d, NONE);
                n.sound = n.sound && r.sound();
                if (i > 2) e.see(r, d);
                if (is != was) from = degrees(f0, c.forward()), since = 0, done = false, n.first = degrees(f0, r.forward), n.hop = length(r.out - r0 - Vec{std::cos(heading), std::sin(heading), 0} * (40 * d));
                was = is, since += d;
                Said& to = i >= released && let ? *let : n;
                const float off = degrees(r.forward, c.forward());
                if (i >= pressed && !done && off < 0.05f * from) done = true, to.whole = since;
                if (i >= pressed) {
                    to.spin = std::max(to.spin, degrees(f0, r.forward) / d);
                    to.right = std::max(to.right, -dot(r.forward, cam(false).right() * -1.f));
                    if (round > 0) to.off = std::max(to.off, std::fabs(length(r.out - place) - length(c.at - place))), to.tilt = std::max(to.tilt, degrees(r.forward, place - r.out));
                }
            }
            n.pace = e.twist * 57.29578f, n.half = e.jolt;
            n.sound = n.sound && !r.changed && length(r.out - cam(false).at) == 0;
            return n;
        };
        for (const float down : {0.f, 0.15f, -0.2f}) {
            Said let;
            const Said n = look(2, 0, down, 0, 1, 60, &let);
            CHECK(n.sound && n.whole > 0.6f && n.whole < 1 && n.spin < 320 && n.first < 1.5f && n.pace < 40,
                  "from his seat, looking %.0f degrees down: the picture turns round in %.2f s, %.0f degrees a second at the most, %.1f degrees on its first frame, its pace never changes by more than %.0f a frame", double(down * 57.3f), double(n.whole), double(n.spin), double(n.first), double(n.pace));
            CHECK(let.whole < n.whole && let.spin < 380, "let go of: ahead again in %.2f s, %.0f degrees a second at the most", double(let.whole), double(let.spin));
            CHECK(n.right > 0.95f && let.right > 0.95f, "there over the right shoulder (%.2f), and back the same way (%.2f)", double(n.right), double(let.right));
        }
        for (const float off : {6.f, 14.f, 24.f, 38.f}) {
            Said let;
            const Said n = look(2, off, 0, 0, 1, 50, &let);
            CHECK(n.sound && std::max(n.off, let.off) < 0.02f * off && std::max(n.tilt, let.tilt) < 2 && std::max(n.spin, let.spin) < 380 && n.whole > 0.6f && let.whole < n.whole,
                  "round an aircraft, %.0f m off: in %.2f and back in %.2f s, never more than %.2f m further or nearer, nor looking %.1f degrees past it", double(off), double(n.whole), double(let.whole), double(std::max(n.off, let.off)), double(std::max(n.tilt, let.tilt)));
        }
        // in a turn, with the game's view late or its first frame off, at any frame rate, let go of at any moment
        float spin = 0, pace = 0, tilt = 0, slow = 0;
        int bad = 0, n = 0;
        for (const float round : {0.f, 14.f})
            for (const float fps : {30.f, 60.f, 144.f})
                for (const float turn : {-0.9f, 0.f, 0.9f})
                    for (const int late : {0, 2, 5})
                        for (const float holds : {0.15f, 0.3f, 0.5f, 0.8f, 1.5f}) {
                            Said let;
                            const Said s = look(holds, round, 0.1f, turn, late, fps, &let, round > 0 ? 0.f : n % 2 ? 0.1f : -0.1f);
                            spin = std::max({spin, s.spin, let.spin}), pace = std::max(pace, s.pace * fps / 60), tilt = std::max({tilt, s.tilt, let.tilt});
                            slow = std::max({slow, s.whole, let.whole});
                            if (!s.sound || s.pace * fps > 60 * 60) bad++;
                            n++;
                        }
        CHECK(!bad && spin < 480 && slow < 1.2f && tilt < 8, "%d looks behind, held for 0.15 to 1.5 s in turns both ways at 30 to 144 frames a second: %.0f degrees a second at the most, its pace changes by %.0f a frame, %.2f s at the longest, %.1f degrees past the aircraft", n, double(spin), double(pace), double(slow), double(tilt));
        // (its first frame looks 6 degrees elsewhere than its second: still the one turn, over the same shoulder)
        for (const float elsewhere : {0.1f, -0.1f}) {
            Said let;
            const Said n = look(2, 0, 0.05f, 0, 1, 50, &let, elsewhere);
            CHECK(n.sound && n.right > 0.95f && let.right > 0.95f && n.whole < 1 && let.whole < 0.9f && n.spin < 340 && n.pace < 60,
                  "its first frame is 6 degrees off: over the right shoulder in %.2f s all the same, and back in %.2f (%.0f degrees a second at the most)",
                  double(n.whole), double(let.whole), double(std::max(n.spin, let.spin)));
        }
        // Should the game swing there by itself: in a tenth of a second or a few frames it is a cut like any other; in more it
        // is the game's own look behind, and stays as the game has it, to the last bit.
        for (const float round : {0.f, 14.f})
            for (const float fps : {30.f, 47.f, 60.f, 120.f}) {
                float pace = 0, jolt = 0, tilt = 0;
                int touched = 0;
                for (const float takes : {2.f, 3.f, 0.07f, 0.2f, 0.3f, 0.5f, 1.f})  // (over 1: frames)
                    for (const float way : {1.f, -1.f}) {
                        const float d = 1 / fps, lasts = takes > 1 ? takes * d : takes;
                        const bool own = takes <= 1 && takes >= 0.2f;
                        if (takes == 0.2f && fps < 40) continue;  // (six frames: some of both)
                        Run r;
                        Even e;
                        const Vec him{0, 0, 1};
                        for (int i = 0; i < int(5 * fps); i++) {
                            // (from a second in on he looks behind, for two seconds)
                            const float t = float(i + 1) * d - 1, u = std::clamp((t < 2 ? t : t - 2) / lasts, 0.f, 1.f);
                            const float s = takes > 1 ? std::round(u * takes) / takes : u * u * (3 - 2 * u);
                            const float yaw = way * kPi * (t < 2 ? s : 1 - s);
                            Cam c;
                            if (round > 0) c = behind(him, round, 2, yaw);
                            else c.yaw = yaw, c.pitch = -0.05f, c.at = him;
                            const float ago = t < 2 ? t : t - 2;
                            r.flip = t >= 0 && ago < 0.4f ? (t < 2 ? out : back) : 0.f, r.side = t < 2 ? 1.f : -1.f, r.seconds = 0.55f;
                            r.frame(c, d, NONE);
                            if (own) touched += r.changed;
                            else e.see(r, d);
                            if (round > 0 && !own) tilt = std::max(tilt, degrees(r.forward, him - r.out));
                        }
                        pace = std::max(pace, e.twist * 57.3f * fps / 60), jolt = std::max(jolt, e.jolt * fps / 60);
                    }
                CHECK(touched == 0 && pace < 80 && jolt < 12 && tilt < 3,
                      "the game swings there by itself at %.0f frames a second, %s: slowly, and it is left alone; in a tenth of a second or less, and it is glided (%.0f degrees a second a frame, %.0f m/s)",
                      double(fps), round > 0 ? "round an aircraft" : "from the seat", double(pace), double(jolt));
            }
        // without the plugin's word it is a scene's, and there at once
        {
            Run r;
            Cam a, b;
            b.yaw = kPi;
            for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
            r.frame(b, dt, EVEN);
            CHECK(!r.changed && degrees(r.forward, b.forward()) < 0.1f, "the other way all of a sudden, and nobody said he looks behind: there at once");
        }
        // a view he looks behind to that is no view of the same thing, and far off: a cut
        {
            Run r;
            Cam a, b;
            r.flip = out;
            b.yaw = kPi, b.at = {0, 70, 0};
            for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
            r.frame(b, dt, EVEN);
            CHECK(!r.changed, "70 m aside as he looks behind: a cut");
        }
    }

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed != 0;
}
