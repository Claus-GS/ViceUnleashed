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
    float seconds = kSeconds;
    // EYES: first person is about to be asked for, and that is where its camera will be. SURE: the plugin knows that
    // the view changes on this very frame.
    // GOES: ... and how the camera it changes to goes, metres a second.
    void frame(const Cam& c, float dt, int allow, const Vec* eyes = nullptr, bool sure = false, const Vec* goes = nullptr) {
        In f;
        f.right = c.right(), f.forward = c.forward(), f.up = c.up(), f.lens = c.lens;
        f.fresh = first, f.dt = first ? 0 : dt, f.step = first ? Vec{} : c.at - was.at;
        f.allow = allow, f.seconds = seconds, f.cut = sure;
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
        fine = turn(1.75f, LEAVE, took, out, place);          // out of first person: off at once
        CHECK(fine && std::fabs(took - 1.75f / kTurnPace) < 2.5f * dt && out < 3 * kTurnPace * 57.3f * 1.05f,
              "the same out of first person, where it sets off at once: %.0f degrees a second at the most (%.0f as it was)",
              double(out), double(3 * 100 / usual));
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
        CHECK(first > 0.1f * far && first < 0.3f * far, "leaving first person: %.2f m out on the first frame", double(first));
        float last = 0;
        Vec was = r.out;
        while (r.changed) r.frame(b, dt, NONE), last = length(r.out - was), was = r.out;
        CHECK(last < 0.003f, "and in so gently that the last frame moves %.4f m", double(last));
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
        // without that word it goes on as the new camera does, as it did
        Run q;
        Cam c;
        for (int i = 0; i < 40; i++) c.at = c.at + v * dt, q.frame(c, dt, NONE);
        was = q.out;
        q.frame(b, dt, EVEN);
        was = q.out;
        q.frame(b, dt, NONE);
        CHECK(length(q.out - was) < 0.05f && q.g.begun() == 1,
              "with no word how the new camera goes the picture goes as that camera does, plus the glide (%.4f m)",
              double(length(q.out - was)));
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

    // ---- no glide between views that have nothing to do with each other
    {
        Run r;
        Cam a, b;
        b.at = {3, 0, 0}, b.yaw = 2.9f;
        for (int i = 0; i < 30; i++) r.frame(a, dt, NONE);
        r.frame(b, dt, EVEN);
        CHECK(!r.changed, "to a view that looks the other way: a cut");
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
        for (int i = 0; i < 6; i++) r.frame(third, dt, NONE, &eyes);
        const Vec at = r.out;
        r.frame(third, dt, NONE);
        CHECK(length(at - third.at) > 0.1f && length(r.out - at) < 0.05f, "another view picked on the way in: the picture turns back from where it is");
        int frames = 0;
        while (r.changed && frames++ < 600) r.frame(third, dt, NONE);
        CHECK(length(r.out - third.at) == 0 && r.g.led() == 1, "and ends on the view that is");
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

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed != 0;
}
