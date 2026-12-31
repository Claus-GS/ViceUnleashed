// The glide from one view to the next, worked out once per drawn frame: the game's finished camera frame in, the same
// frame out, or one on its way to it. For ViceUnleashed.asi and ViceFootCam.asi, which have the same file each.
//
// A change of view is a cut: from one frame to the next the camera is somewhere else, looks another way and has
// another lens. Where the mod itself asked for the change (ALLOW), the picture goes on from where it was instead and
// closes in on the new view over a moment. What is kept is how far the old picture was from the new camera, seen
// from that camera: its place, its turn and its lens. That shrinks to nothing. So the new view is followed from its
// first frame, wherever it goes and however it turns meanwhile, and when the glide is over the frame is the game's
// own again, to the last bit.
//
// A cut that nobody of ours asked for (a scene, a respawn) stays a cut, and ends a glide that is under way. So does
// a change to a view that looks the other way, or is very far off: there is nothing to glide between those.
//
// Into first person it goes the other way round (LEAD): the game hides the player's head in that view, so a picture
// that came in from behind after the change would show him without one. So before the game is asked, the picture
// sets off for where the eyes will be, in the view it still has, with all of him in it. The game is asked while it
// is on its way (kLeadAsk of leadTime in), its change comes a frame or a few later, and what is left of the way is
// the glide above, going on at the speed the picture had: one move, with the change of view inside it.
//
// No game code and no Windows here: numbers in, numbers out. Lengths are metres, times seconds, the lens degrees.
// (Nothing here is named far or near: windows.h, which the plugins have, makes those two words vanish.)
#pragma once
#include <algorithm>
#include <cmath>

namespace glidefx {

struct Vec {
    float x = 0, y = 0, z = 0;
    Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator-(Vec o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec operator*(float k) const { return {x * k, y * k, z * k}; }
};
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline float length(Vec a) { return std::sqrt(dot(a, a)); }
// The share of the way to go in DT seconds with a time constant of T seconds: the same at any frame rate.
inline float share(float dt, float t) { return t > 1e-4f ? 1 - std::exp(-dt / t) : 1.f; }

// How a glide goes. EVEN: off gently and in gently. ARRIVE: into first person, the same. LEAVE: out of first person,
// where the camera begins inside the player's head: out of it at once, and in gently.
enum Shape : int { NONE = 0, EVEN = 1, ARRIVE = 2, LEAVE = 3 };

constexpr float kSeconds = 0.45f;  // a glide's length as the mods come (a short way takes 3/4 of it, a long one 1.5)
constexpr float kFar = 60.f;       // metres: to a view further off than this there is no glide
constexpr float kTurn = 2.1f;      // radians: nor to one that looks the other way (120 degrees and more)
// What counts as a cut: the camera is this far (metres) from where its going so far leads, and this much of one
// frame's going on top. kCut with the mod's word that a change is coming; kBig without it, or while a glide is on.
constexpr float kCut = 0.15f, kCutPace = 0.15f, kBig = 1.f, kBigPace = 0.5f;

// The way into first person: how long it takes for a glide of SECONDS from WAY metres off, when in it the game is
// asked (a share of that time), how far short of the eyes it stops if the game's change doesn't come (metres, and
// a share of the way when that is more), and no further than kLeadFar to go.
inline float leadTime(float seconds, float way) { return seconds * 0.66f * std::clamp(0.75f + way / 12, 0.75f, 1.5f); }
constexpr float kLeadAsk = 0.6f, kShort = 0.35f, kShortShare = 0.12f, kLeadFar = 40.f;

// The share of the way that is still to go, U of the glide's time in, for a glide that sets off at M times its
// mean speed (0 to 3): 0 is off gently and in gently, 3 is off at once and in gently.
inline float ease(float m, float u) {
    u = std::clamp(u, 0.f, 1.f);
    return (2 * u - 3) * u * u + 1 - m * u * (u - 1) * (u - 1);
}
inline float curve(int shape, float u) { return ease(shape == LEAVE ? 3.f : 0.f, u); }

struct In {
    Vec right, forward, up;  // the camera's axes
    Vec step;                // how far it went since the frame before
    float lens = 50;
    float dt = 0;            // how long that took; 0: the same frame again, or the game is paused
    bool fresh = false;      // nothing is known of the frame before (the first one, or the first after a break)
    int allow = NONE;        // the mod changes the view just now: a cut is glided over, in this shape
    float seconds = kSeconds;  // how long a glide takes; 0: none
    bool lead = false;       // first person is about to be asked for: on the way in already
    Vec to;                  // ... to there: from the camera to the eyes that view will have
};

struct Out {
    Vec move;                // metres to put the camera's place on by
    Vec right, forward, up;  // its axes
    float lens = 50;
    bool changed = false;    // false: the frame is left as it came
};

class Glide {
public:
    // Nothing is known of the frames so far. (The counts go on: they are for the log.)
    void reset() {
        const int n = begun_, led = led_;
        const float went = way_;
        *this = Glide();
        begun_ = n, led_ = led, way_ = went;
    }
    bool on() const { return on_; }
    bool leading() const { return lead_; }
    // On the way into first person: is it time to ask the game for it? (Always, when there is no way in.)
    bool asks() const { return !lead_ || idle_ || lt_ >= kLeadAsk * time_; }
    int begun() const { return begun_; }   // how many glides there were, and how many metres the last one went
    float way() const { return way_; }
    int led() const { return led_; }       // and how many ways into first person

    Out step(const In& f) {
        Out o;
        o.right = f.right, o.forward = f.forward, o.up = f.up, o.lens = f.lens;
        if (f.fresh || !has_) {
            reset();
            has_ = true;
            return keep(f, o);
        }
        if (!(f.dt > 0)) return put(f, o);  // the same frame again, or the game is paused: as it was
        const float dt = std::min(f.dt, 0.25f);
        const Vec usual = vel_ * dt, off = f.step - usual;
        const float jump = length(off), pace = length(usual);
        // (on the way into first person the cut that is waited for is most of the way to the eyes, nothing less)
        const bool small = jump > std::max(kCut + kCutPace * pace, lead_ ? 0.4f * length(f.to) : 0.f);
        const bool big = jump > kBig + kBigPace * pace;
        const bool allowed = f.allow != NONE && f.seconds > 0;
        const bool seeded = seed_ && !big;
        bool cut = false;
        seed_ = false;
        if (seeded) {
            vel_ = f.step * (1 / dt);  // the frame after a cut: this is how the new camera goes
        } else if (allowed && small && (big || !on_ || jump > 0.25f * length(out_))) {
            begin(f, off);
            seed_ = cut = true;
        } else if (big && !allowed) {
            on_ = false;  // a cut nobody of ours asked for: it stays one
            seed_ = cut = true;
        } else {
            vel_ = vel_ + (f.step * (1 / dt) - vel_) * share(dt, 0.06f);
        }
        const bool wanted = f.lead && f.seconds > 0;
        if (cut) {
            lead_ = false, spent_ = wanted;  // (a way in ends with a cut, whoever made it)
        } else if (!wanted) {
            spent_ = false;
            if (lead_) {
                lead_ = false;
                if (!on_) release(f);  // not asked for after all: back out
            }
        } else if (!lead_ && !spent_ && !on_) {
            lead_ = true, idle_ = false, lt_ = 0, pace_ = 0, led_++;
            time_ = leadTime(f.seconds, length(f.to));
        }
        if (lead_) lt_ += dt;
        if (on_) {
            t_ += dt;
            if (t_ >= std::max(T_, turnT_)) on_ = false;
            else k_ = ease(m_, t_ / T_), turnK_ = ease(turnM_, t_ / turnT_);
        }
        return put(f, o);
    }

private:
    // The frame goes out as it came
    Out keep(const In& f, Out o) {
        out_ = {}, r_ = f.right, f_ = f.forward, u_ = f.up, lensOut_ = f.lens;
        return o;
    }
    // ... or on its way to the eyes of the first person to come: off gently, and in gently to a stop a little short
    // of them, where it stays if the game's change doesn't come
    Out pushed(const In& f, Out o) {
        const float way = length(f.to), stop = std::max(kShort, kShortShare * way);
        pace_ = 0, idle_ = !(way > stop + 0.1f) || !(way < kLeadFar) || !(time_ > 0);
        if (idle_) return keep(f, o);  // there already, or nothing to go by
        const float u = std::clamp(lt_ / time_, 0.f, 1.f);
        o.move = f.to * ((1 - stop / way) * (1 - ease(0, u)));
        pace_ = (way - stop) * 6 * u * (1 - u) / time_;  // metres a second, towards the eyes
        o.changed = true;
        out_ = o.move, r_ = f.right, f_ = f.forward, u_ = f.up, lensOut_ = f.lens;
        return o;
    }
    // ... or with what is left of the glide on it
    Out put(const In& f, Out o) {
        if (lead_) return pushed(f, o);
        if (!on_) return keep(f, o);
        const Vec l = off_ * k_;
        o.move = f.right * l.x + f.forward * l.y + f.up * l.z;
        const float a = angle_ * turnK_;
        if (a > 1e-5f) {
            const float c = std::cos(a), s = std::sin(a);
            // one of the camera's own axes turned by A about the glide's axis, and then in the world's axes
            const auto turned = [&](Vec e) {
                const Vec v = e * c + cross(axis_, e) * s + axis_ * (dot(axis_, e) * (1 - c));
                return f.right * v.x + f.forward * v.y + f.up * v.z;
            };
            o.right = turned({1, 0, 0}), o.forward = turned({0, 1, 0}), o.up = turned({0, 0, 1});
        }
        o.lens = f.lens + lens_ * turnK_;
        o.changed = true;
        out_ = o.move, r_ = o.right, f_ = o.forward, u_ = o.up, lensOut_ = o.lens;
        return o;
    }
    // A cut that is to be glided over. OFF: how far the camera is from where its going so far leads.
    void begin(const In& f, Vec off) {
        // where the picture would be now had nothing happened, from the new camera
        const Vec was = out_ - off;
        const float way = length(was);
        // and how it is turned from the new camera: the turn that takes this one's axes to the old picture's
        const Vec in[3] = {f.right, f.forward, f.up}, old[3] = {r_, f_, u_};
        float m[3][3];
        for (int j = 0; j < 3; j++)
            for (int i = 0; i < 3; i++) m[j][i] = dot(in[j], old[i]);
        const Vec w{(m[2][1] - m[1][2]) / 2, (m[0][2] - m[2][0]) / 2, (m[1][0] - m[0][1]) / 2};
        const float s = length(w), c = (m[0][0] + m[1][1] + m[2][2] - 1) / 2;
        const float angle = std::atan2(s, c), lens = lensOut_ - f.lens;
        on_ = false;
        if (!(way < kFar) || !(angle < kTurn) || !std::isfinite(lens)) return;   // no glide between those: a cut
        if (way < 0.02f && angle < 0.01f && std::fabs(lens) < 0.2f) return;      // nothing to speak of
        off_ = {dot(was, f.right), dot(was, f.forward), dot(was, f.up)};
        axis_ = s > 1e-6f ? w * (1 / s) : Vec{0, 0, 1};
        angle_ = s > 1e-6f ? angle : 0.f;
        lens_ = lens;
        t_ = 0, k_ = turnK_ = 1;
        T_ = turnT_ = f.seconds * std::clamp(0.75f + way / 12, 0.75f, 1.5f);
        m_ = turnM_ = f.allow == LEAVE ? 3.f : 0.f;
        if (lead_ && way > 1e-3f) {
            // after the way in the picture comes at speed: its place goes on at that speed (and takes less time if
            // that is what it needs), its turn and its lens set off gently
            m_ = pace_ * T_ / way;
            if (m_ > 3) T_ = std::max(3 * way / pace_, 0.08f), m_ = 3;
        }
        on_ = true, begun_++, way_ = way;
    }
    // The way in that no cut followed: from where the picture is back to the camera's own place.
    void release(const In& f) {
        const float way = length(out_);
        if (!(way > 0.02f)) return;
        off_ = {dot(out_, f.right), dot(out_, f.forward), dot(out_, f.up)};
        axis_ = {0, 0, 1}, angle_ = 0, lens_ = 0;
        t_ = 0, k_ = turnK_ = 1, m_ = turnM_ = 0;
        T_ = turnT_ = f.seconds * std::clamp(0.75f + way / 12, 0.75f, 1.5f);
        on_ = true;
    }

    bool has_ = false;   // the frame before this one is known
    bool on_ = false;    // a glide is under way
    bool seed_ = false;  // the next frame's step is the new camera's own going (the frame after a cut)
    bool lead_ = false;  // on the way into first person, the game not asked yet (or not there yet)
    bool spent_ = false; // that way ended with a cut: not again until it is asked for anew
    bool idle_ = false;  // ... with nothing to do on it: the camera is at his head already
    float lt_ = 0;       // how long it has been on that way, and how long the way takes
    float time_ = 0;
    float pace_ = 0;     // and how fast the picture goes on it, metres a second
    Vec vel_;            // how the camera in goes, metres a second
    Vec off_;            // the glide: the old picture's place from the new camera, in that camera's axes, as it began
    Vec axis_;           // its turn from it: about this axis (in the camera's axes) ...
    float angle_ = 0;    // ... by this much
    float lens_ = 0;     // and its lens, less the new one
    float t_ = 0;        // how long it has gone
    float T_ = 0, m_ = 0, k_ = 0;              // the place: how long it takes, how it sets off, the share that is left
    float turnT_ = 0, turnM_ = 0, turnK_ = 0;  // the turn and the lens: the same
    Vec out_;            // what the place went out with on the frame before, over the camera's own
    Vec r_, f_, u_;      // and the axes
    float lensOut_ = 0;  // and the lens
    int begun_ = 0, led_ = 0;
    float way_ = 0;
};

}  // namespace glidefx
