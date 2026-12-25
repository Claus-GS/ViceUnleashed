// The air camera's rule, worked out once per drawn frame: the game's own third-person camera behind an aircraft in, the
// same camera re-framed out, for ViceFlight.asi.
//
// It corrects the game's camera, it doesn't replace it. Following the aircraft, looking round, looking behind, the zoom
// levels and the shake stay the game's. What changes is the picture: the camera sits higher and looks down a little, so
// the aircraft is on the lower third of the screen and the ground ahead is in view; more so for a landing; from further
// back and through a wider lens at speed; and the horizon is level.
//
// How: each frame it measures the game's picture (how far the camera looks down, how far below the screen's centre the
// aircraft is, how far away, how rolled) and keeps slow corrections, "trims", that go to wanted less measured. So in
// steady flight the picture is the wanted one whatever the game's camera does at any zoom or height setting, and the
// game's own quick motion passes through. The trims hold still while the player looks round, so a look is the game's.
//
// No game code and no Windows here: numbers in, numbers out. Angles are radians, lengths metres, times seconds; a pitch
// is up +, a roll is left side down +; z is up in the world.
#pragma once
#include <algorithm>
#include <cmath>

namespace airfx {

constexpr float kPi = 3.14159265f, kTurn = 6.2831853f, kDeg = kPi / 180;

struct Vec {
    float x = 0, y = 0, z = 0;
    Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator-(Vec o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec operator*(float k) const { return {x * k, y * k, z * k}; }
};
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline float length(Vec a) { return std::sqrt(dot(a, a)); }
inline float wrap(float a) { return std::remainder(a, kTurn); }
inline float mix(float a, float b, float t) { return a + (b - a) * t; }
inline float smooth(float t) {
    t = std::clamp(t, 0.f, 1.f);
    return t * t * (3 - 2 * t);
}
// The share of the way to go in DT seconds with a time constant of T seconds: the same at any frame rate.
inline float share(float dt, float t) { return t > 1e-4f ? 1 - std::exp(-dt / t) : 1.f; }

// The picture wanted, for one kind of aircraft. The mod says its own with every change in its menu; these are the
// starting values (docs/HOW-IT-WORKS.md says where they come from).
struct Settings {
    float look = 9 * kDeg, below = 9 * kDeg, back = 1.2f;  // cruise: looks down, the aircraft below the centre, times the
                                                          // game's own distance
    float lowLook = 20 * kDeg, lowBelow = 11 * kDeg;      // coming in to land
    float lowHigh = 40, lowFull = 12;                     // which begins under this height and is whole under that,
    float lowFast = 25, lowSlow = 8;                      // and under this speed and that
    float fastLook = 7 * kDeg, fastBack = 1.15f, fastLens = 5;  // at speed: looks down; times further back again; degrees wider
    float fastFrom = 30, fastFull = 55;
    float climb = 0.25f, climbMost = 8 * kDeg;            // the share of the flight path's angle the view follows
    float bank = 0;                                       // the share of the bank the horizon keeps (1: the game's own roll)
    float tiltTime = 0.25f, placeTime = 0.8f;             // how slowly the tilt, and the height and distance, are trimmed
    float shake = 0;                                      // how much the view trembles flat out, 0 to 1
};
inline Settings helicopter() { return {}; }
inline Settings plane() {
    Settings s;
    s.look = -1 * kDeg, s.below = 7 * kDeg, s.back = 1.15f;
    s.lowLook = 9 * kDeg, s.lowBelow = 9 * kDeg;
    s.lowHigh = 50, s.lowFull = 20, s.lowFast = 45, s.lowSlow = 35;
    s.fastLook = -1 * kDeg, s.fastBack = 1.25f, s.fastLens = 8;
    s.fastFrom = 45, s.fastFull = 90;
    s.climb = 0.5f, s.climbMost = 15 * kDeg;
    s.bank = 0.15f;
    return s;
}

struct Frame {  // what the game shows, and the aircraft on this very frame
    Vec right, forward, up;     // the camera's axes
    Vec to;                     // from the camera to the aircraft
    float lens = 50;            // its field of view, degrees
    Vec aRight, aForward;       // the aircraft's right side and nose
    Vec moved;                  // how far the aircraft moved since the frame before
    float dt = 0;               // how long that took; 0: the same frame again, or the game is paused
    float height = -1;          // over the ground; under 0: not known
    bool looking = false;       // the player looks round
    bool wanted = true;         // false: ease back to the game's own picture
};

struct Shot {  // what to show
    Vec right, forward, up, to;
    float lens = 50;
    bool changed = false;
};

struct Picture {  // a camera's picture in numbers, for the rule and the tests
    float pitch = 0, roll = 0, below = 0, side = 0, dist = 0;
};

// The level right and up of a view along F. False when F is as good as straight up or down.
inline bool levelAxes(Vec f, Vec& r, Vec& u) {
    const float h = std::hypot(f.x, f.y);
    if (!(h > 0.02f)) return false;
    r = {f.y / h, -f.x / h, 0};
    u = cross(r, f);
    return true;
}
inline float rollOf(Vec right, Vec f) {
    Vec r, u;
    return levelAxes(f, r, u) ? std::atan2(dot(right, u), dot(right, r)) : 0.f;
}
inline Picture measure(Vec right, Vec forward, Vec up, Vec to) {
    Picture p;
    p.pitch = std::asin(std::clamp(forward.z, -1.f, 1.f));
    p.roll = rollOf(right, forward);
    p.dist = dot(to, forward);
    p.below = std::atan2(-dot(to, up), p.dist);
    p.side = std::atan2(dot(to, right), p.dist);
    return p;
}

class Rule {
public:
    void reset() { *this = Rule(); }
    bool begun() const { return frames_ > 0; }
    float weight() const { return smooth(w_); }   // how much of the picture is ours, 0 to 1
    float low() const { return low_; }            // how much of the landing view is in it
    float fast() const { return fast_; }          // and of the one at speed
    float speed() const { return length(v_); }
    float climbing() const { return v_.z; }       // m/s
    float path() const { return path_; }          // the flight path's angle
    bool fed() const { return fed_ >= kFedFrames; }            // the game takes our camera back in as its own
    bool lensFed() const { return lensFed_ >= kFedFrames; }    // or our lens
    const Picture& game() const { return game_; }

    Shot step(const Frame& f, const Settings& s) {
        Shot out{f.right, f.forward, f.up, f.to, f.lens, false};
        const float dt = f.dt > 0 ? std::min(f.dt, 0.25f) : 0.f;
        game_ = measure(f.right, f.forward, f.up, f.to);
        const Picture& g = game_;
        if (dt > 0) watch(f);
        motion(f.moved, f.dt, f.aForward);
        const float tame = loop(f);

        // the picture wanted: cruise, a landing, speed
        const bool fresh = frames_ < 4;  // (nothing to ease from yet, and the speed is only just known)
        const float slowly = fresh ? 1.f : share(dt, s.placeTime), v = speed();
        const float down = f.height < 0 ? 0.f : 1 - smooth((f.height - s.lowFull) / std::max(s.lowHigh - s.lowFull, 1.f));
        const float slow = 1 - smooth((v - s.lowSlow) / std::max(s.lowFast - s.lowSlow, 1.f));
        const float rising = fresh ? 0.f : smooth((v_.z - 1) / 3);  // (a take-off is no landing)
        low_ += (down * slow * (1 - rising) - low_) * slowly;
        fast_ += (smooth((v - s.fastFrom) / std::max(s.fastFull - s.fastFrom, 1.f)) - fast_) * slowly;
        const float along = std::clamp(path_ * s.climb, -s.climbMost, s.climbMost) * smooth((v - 5) / 10) * (1 - low_);
        const float pitch = along - mix(mix(s.look, s.fastLook, fast_), s.lowLook, low_);
        const float below = mix(s.below, s.lowBelow, low_);
        const float back = s.back * mix(1.f, s.fastBack, fast_);

        // Looking round: the stick, or a view that is well off the nose (a look behind). The trims hold until it is
        // over, and then take up again gently, so that a look let go of isn't snatched back. They hold on the way out too:
        // what is measured then may be another camera's picture coming in.
        const bool leaving = !f.wanted && w_ > 0;
        const float off = std::fabs(yawOff(f.forward, f.aForward));
        const bool steady = !f.looking && off < 70 * kDeg && !over_;
        calm_ = steady ? calm_ + dt : 0.f;
        const float pace = fresh ? 1.f : smooth((calm_ - 0.3f) / 1.2f);
        if (fresh && steady) calm_ = 2;
        if (fresh && steady && !set_) {
            tilt_ = pitch - g.pitch, drop_ = below - g.below, side_ = -g.side;
            set_ = frames_ > 1;
        } else if (steady && !leaving && pace > 0) {
            tilt_ += (pitch - g.pitch - tilt_) * share(dt * pace, s.tiltTime);
            drop_ += (below - g.below - drop_) * share(dt * pace, s.placeTime);
            side_ += (-g.side - side_) * share(dt * pace, s.placeTime);
        }
        // Close behind it the game's camera has a wall at its back: ours comes in with it.
        usual_ = usual_ > 0 ? usual_ + (g.dist - usual_) * share(dt, g.dist > usual_ ? 0.3f : 4.f) : g.dist;
        const float room = smooth((g.dist / std::max(usual_, 0.1f) - 0.35f) / 0.35f);

        // Loops, and dives and climbs with the nose past 65 degrees, are the game's: a view held level would spin round
        // over the top. It stays the game's until the aircraft is the right way up again: see loop(). (The nose, not the
        // flight path: a helicopter goes straight up with its nose level.)
        tame_ += (tame - tame_) * (fresh ? 1.f : share(dt, 0.4f));

        // coming and going is eased; a view straight up or down has no horizon to level
        w_ = std::clamp(w_ + (f.wanted ? dt : -dt) / kEase, 0.f, 1.f);
        if (frames_ < 1000) frames_++;
        const float w = smooth(w_);
        const float flat = smooth((std::hypot(f.forward.x, f.forward.y) - 0.17f) / 0.25f);
        const float turn = w * tame_ * flat;
        horizon(f, s, dt, fresh);
        if (!(w > 0) || !(g.dist > 0.5f)) return remember(f, out);

        Vec r0, u0;
        const bool level = levelAxes(f.forward, r0, u0);
        // (the way round to level is only chosen while it is all the way there: half-way, the other way is a jump)
        const float by = wrap(kept_ - g.roll);
        level_ = turn > 0.999f || turn < 0.001f ? by : level_ + wrap(by - level_);
        const float roll = s.bank >= 0.995f ? g.roll : g.roll + level_ * turn;
        const float up = std::clamp(g.pitch + tilt_ * turn, std::min(g.pitch, -80 * kDeg), std::max(g.pitch, 80 * kDeg));
        if (level && turn > 0) {  // (otherwise the game's axes as they are; the framing below goes on)
            const Vec ahead{-r0.y, r0.x, 0};
            out.forward = ahead * std::cos(up) + Vec{0, 0, 1} * std::sin(up);
            u0 = cross(r0, out.forward);
            out.right = r0 * std::cos(roll) + u0 * std::sin(roll);
            out.up = u0 * std::cos(roll) - r0 * std::sin(roll);
        }
        const float most = 35 * kDeg;
        const float beta = std::clamp(g.below + drop_ * turn, std::min(g.below, -most), std::max(g.below, most));
        const float aside = std::clamp(g.side + side_ * turn, std::min(g.side, -most), std::max(g.side, most));
        const float d = g.dist * (1 + (back - 1) * room * w);
        out.to = out.forward * d - out.up * (d * std::tan(beta)) + out.right * (d * std::tan(aside));
        // never under the ground, nor lower than the game's own where that is low already
        if (f.height >= 0) out.to.z = std::min(out.to.z, std::max(f.to.z, f.height - kClear));
        if (s.shake > 0) tremble(out, s.shake * fast_ * fast_ * w, dt);
        if (!lensFed() && f.lens > 20 && f.lens < 90) out.lens = std::min(f.lens + s.fastLens * fast_ * w, 100.f);
        out.changed = true;
        return remember(f, out);
    }

    static float yawOff(Vec view, Vec nose) {
        if (!(std::hypot(view.x, view.y) > 0.02f) || !(std::hypot(nose.x, nose.y) > 0.02f)) return 0;
        return wrap(std::atan2(view.y, view.x) - std::atan2(nose.y, nose.x));
    }

private:
    static constexpr float kEase = 0.8f;   // seconds from the game's picture to ours, and back
    static constexpr float kClear = 1.2f;  // metres the camera keeps over the ground
    static constexpr int kFedFrames = 10;

    // The aircraft's speed and flight path, from its places, a quarter of a second behind.
    void motion(Vec moved, float dt, Vec nose) {
        nose_ = std::asin(std::clamp(nose.z, -1.f, 1.f));
        if (!(dt > 0) || !begun()) return;
        const Vec v = moved * (1 / dt);
        if (!(dot(v, v) < 400.f * 400.f)) return;  // (put somewhere else: no aircraft here does 1400 km/h)
        v_ = frames_ < 4 ? v : v_ + (v - v_) * share(dt, 0.25f);
        path_ = std::atan2(v_.z, std::max(std::hypot(v_.x, v_.y), 0.1f));
    }

    // How much of the levelling the aircraft's attitude leaves, 0 to 1. Once the nose has been past 60 degrees a loop is
    // on: the view goes over the top with the aircraft and isn't levelled again before that is the right way up. (A
    // roll without a loop keeps its level horizon.)
    float loop(const Frame& f) {
        const float nose = std::fabs(nose_) / kDeg, shallow = 1 - smooth((nose - 35) / 30);
        if (nose > 60) over_ = true;
        if (!over_) return shallow;
        const float bank = std::fabs(rollOf(f.aRight, f.aForward)) / kDeg;
        if (nose < 35 && bank < 50) over_ = false;
        return shallow * (1 - smooth((bank - 50) / 50));
    }

    // The roll the horizon is to have: a share of the aircraft's own bank, whether the game's camera rolls with the
    // aircraft or not (its "Follow Roll" setting). Seen from the side a bank is no roll, seen from ahead it is the
    // other way round; upside down there is none.
    void horizon(const Frame& f, const Settings& s, float dt, bool fresh) {
        float want = 0;
        if (s.bank > 0) {
            const float bank = rollOf(f.aRight, f.aForward);
            const float level = smooth((std::hypot(f.aForward.x, f.aForward.y) - 0.17f) / 0.25f);
            want = s.bank * bank * (1 - smooth((std::fabs(bank) / kDeg - 100) / 80)) * level *
                   std::cos(yawOff(f.forward, f.aForward));
        }
        kept_ += (want - kept_) * (fresh ? 1.f : share(dt, 0.25f));
    }

    // The view trembles by a fifth of a degree or so, around where it is: the camera keeps its place, so nothing of the
    // rest of the picture depends on it. Two waves an axis that never fall in step.
    void tremble(Shot& out, float much, float dt) {
        beat_ = std::fmod(beat_ + dt, 20 * kPi);  // (every rate below is a whole number of tenths: no jump there)
        const float up = much * kDeg * (0.13f * std::sin(41.3f * beat_) + 0.08f * std::sin(67.9f * beat_));
        const float side = much * kDeg * (0.10f * std::sin(37.1f * beat_) + 0.07f * std::sin(59.3f * beat_));
        const float roll = much * kDeg * (0.16f * std::sin(29.7f * beat_) + 0.09f * std::sin(47.9f * beat_));
        const Vec f = out.forward + out.up * up + out.right * side;
        out.forward = f * (1 / length(f));
        const Vec r = out.right + out.up * roll, r1 = r - out.forward * dot(r, out.forward);
        out.right = r1 * (1 / length(r1));
        out.up = cross(out.right, out.forward);
    }

    // Does the camera the game hands over follow from the one put out the frame before? It is made afresh each frame as
    // far as is known; if it weren't, each correction would be put on top of the last and the camera would run away.
    void watch(const Frame& f) {
        if (!wrote_) return;
        const float by = length(lastOut_ - lastIn_);
        fed_ = fed() ? fed_ : by > 1 && length(f.to - lastOut_) < 0.3f * by ? fed_ + 1 : 0;
        const float wider = lastOutLens_ - lastInLens_;
        lensFed_ = lensFed() ? lensFed_ : wider > 0.5f && std::fabs(f.lens - lastOutLens_) < 0.3f * wider ? lensFed_ + 1 : 0;
    }
    Shot remember(const Frame& f, const Shot& out) {
        wrote_ = out.changed;
        lastIn_ = f.to, lastOut_ = out.to, lastInLens_ = f.lens, lastOutLens_ = out.lens;
        return out;
    }

    Picture game_;
    Vec v_, lastIn_, lastOut_;
    float lastInLens_ = 0, lastOutLens_ = 0;
    float path_ = 0, nose_ = 0;
    float tilt_ = 0, drop_ = 0, side_ = 0, kept_ = 0;
    float low_ = 0, fast_ = 0, beat_ = 0, tame_ = 1, calm_ = 0, usual_ = 0, w_ = 0, level_ = 0;
    int frames_ = 0, fed_ = 0, lensFed_ = 0;
    bool wrote_ = false, set_ = false, over_ = false;
};

}  // namespace airfx
