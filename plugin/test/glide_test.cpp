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
    // EYES: first person is about to be asked for, and that is where its camera will be
    void frame(const Cam& c, float dt, int allow, const Vec* eyes = nullptr) {
        In f;
        f.right = c.right(), f.forward = c.forward(), f.up = c.up(), f.lens = c.lens;
        f.fresh = first, f.dt = first ? 0 : dt, f.step = first ? Vec{} : c.at - was.at;
        f.allow = allow, f.seconds = seconds;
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
