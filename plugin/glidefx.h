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
// A change that comes while a glide is still under way goes on from where the picture is, and at the speed it has:
// what is left of the old glide's going is the new one's setting off, so that two changes in a row are one move
// with no stop in it. And where the plugin knows the very frame the view changes on (CUT), that frame is glided
// over whatever its size: a change of a hand's breadth is a twitch too.
//
// The picture's own going is carried on too, where the plugin knows how the new camera goes (KNOWN, GOES): the old
// picture went one way, the new camera goes another, and what is between the two is the speed the glide sets off
// with, any way it points. So the picture neither stops nor starts at a change of view: it goes on as it went, and
// bends over to the new camera's going as it closes in. (Without that word the new camera is taken to go as the old
// one did: two views of one vehicle.)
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
// A big turn takes its time: the picture turns no faster than this on average, radians a second (150 degrees), so a
// glide to a view that looks 120 degrees another way turns for 0.8 s where it was 0.4. Its place is there as before.
// (His word, Dec 31: "every single aspect of every camera needs to be smooth". His log of that day had the picture
// turn at over a thousand degrees a second as he got on a bike in first person. Turns of up to 60 degrees, which is
// all of getting out of a car as he called it "very smooth", go as they did.)
constexpr float kTurnPace = 2.6f;
// What counts as a cut: the camera is this far (metres) from where its going so far leads, and this much of one
// frame's going on top. kCut with the mod's word that a change is coming; kBig without it, or while a glide is on.
constexpr float kCut = 0.15f, kCutPace = 0.15f, kBig = 1.f, kBigPace = 0.5f;

// The way into first person: how long it takes for a glide of SECONDS from WAY metres off, when in it the game is
// asked (a share of that time), how far short of the eyes it stops if the game's change doesn't come (metres, and
// a share of the way when that is more), and no further than kLeadFar to go.
inline float leadTime(float seconds, float way) { return seconds * 0.66f * std::clamp(0.75f + way / 12, 0.75f, 1.5f); }
constexpr float kLeadAsk = 0.6f, kShort = 0.35f, kShortShare = 0.12f, kLeadFar = 40.f;
constexpr float kGoingLeast = 0.4f;  // a glide that goes on from another at speed takes this much of its length at the least
constexpr float kCarryMost = 8.f;    // metres a second: no more of the picture's own going than this is carried on

// The share of the way that is still to go, U of the glide's time in, for a glide that sets off at M times its
// mean speed (0 to 3): 0 is off gently and in gently, 3 is off at once and in gently.
inline float ease(float m, float u) {
    u = std::clamp(u, 0.f, 1.f);
    return (2 * u - 3) * u * u + 1 - m * u * (u - 1) * (u - 1);
}
inline float curve(int shape, float u) { return ease(shape == LEAVE ? 3.f : 0.f, u); }
// ... and how far a going that is carried on has got, in units of that speed times the glide's time: off at that
// speed, and in gently to nothing.
inline float carried(float u) {
    u = std::clamp(u, 0.f, 1.f);
    return u * (u - 1) * (u - 1);
}

struct In {
    Vec right, forward, up;  // the camera's axes
    Vec step;                // how far it went since the frame before
    float lens = 50;
    float dt = 0;            // how long that took; 0: the same frame again, or the game is paused
    bool fresh = false;      // nothing is known of the frame before (the first one, or the first after a break)
    int allow = NONE;        // the mod changes the view just now: a cut is glided over, in this shape
    bool cut = false;        // ... and it changes on this very frame, the plugin knows: glided over whatever its size
    bool known = false;      // ... and how the camera it changes to goes, metres a second in the world's axes
    Vec goes;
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
    float takes() const { return on_ ? std::max(T_, turnT_) : 0.f; }  // how long the one under way takes, seconds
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
        } else if (allowed && (f.cut || small)) {
            // (also while a glide is under way: it goes on from where the picture is, at the speed it has)
            begin(f, off, dt);
            seed_ = cut = true;
        } else if (big && !allowed) {
            on_ = false;  // a cut nobody of ours asked for: it stays one
            seed_ = cut = true;
        } else if (small && !lead_) {
            // a hop nobody of ours asked for, too small to end a glide: it goes into the picture as it is, and the
            // camera's going isn't learned from it (the next frame says how it goes on)
            seed_ = true;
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
            else k_ = ease(m_, t_ / T_), h_ = carried(t_ / T_), turnK_ = ease(turnM_, t_ / turnT_);
        }
        // (how the picture's place and turn over the camera's own went on this frame, for a change that comes
        // while this glide is under way: begin)
        const Vec had = out_;
        const float turned = turnOut_;
        const Out done = put(f, o);
        went_ = (out_ - had) * (1 / dt), turnWent_ = (turnOut_ - turned) / dt, going_ = on_ && !cut;
        return done;
    }

private:
    // The frame goes out as it came
    Out keep(const In& f, Out o) {
        out_ = {}, turnOut_ = 0, r_ = f.right, f_ = f.forward, u_ = f.up, lensOut_ = f.lens;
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
        out_ = o.move, turnOut_ = 0, r_ = f.right, f_ = f.forward, u_ = f.up, lensOut_ = f.lens;
        return o;
    }
    // ... or with what is left of the glide on it
    Out put(const In& f, Out o) {
        if (lead_) return pushed(f, o);
        if (!on_) return keep(f, o);
        const Vec l = off_ * k_ + side_ * h_;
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
        out_ = o.move, turnOut_ = a, r_ = o.right, f_ = o.forward, u_ = o.up, lensOut_ = o.lens;
        return o;
    }
    // A cut that is to be glided over. OFF: how far the camera is from where its going so far leads. DT: the frame.
    void begin(const In& f, Vec off, float dt) {
        // How the picture went over the new camera's own going, metres a second: carried on. A glide under way: its
        // picture's going over its camera's (and radians a second about the axis it turned about); and with the
        // plugin's word how the new camera goes, the old camera's going less that. (This frame's share of the new
        // glide is gone at that speed already as it leaves here: step.)
        const bool going = going_ && dt > 0;
        Vec rest = going ? went_ : Vec{}, over;
        if (f.known && dt > 0) {
            // (the old camera's going is a guess from its last few frames: no more of it than kCarryMost)
            over = vel_ - f.goes;
            const float fast = length(over);
            if (!std::isfinite(fast)) over = {};
            else if (fast > kCarryMost) over = over * (kCarryMost / fast);
            rest = rest + over;
        }
        const bool carry = going || (f.known && dt > 0);
        // where the picture would be now had nothing happened, from the new camera (OFF has the new camera going as
        // the old one did for this frame: where it is known to go otherwise, the frame's share of that is taken
        // back here, for it is gone again at the speed carried on as this leaves)
        const Vec was = out_ - off - over * dt;
        const float way = length(was);
        // ... of which this much is towards the new camera, along the way there is now
        const float pace = carry && way > 1e-3f ? -dot(rest, was) / way : 0.f;
        if (pace > 0) rest = rest + was * (pace / way);  // (the rest of it: across the way)
        const float turnPace = going ? -turnWent_ : 0.f;
        const Vec about = axis_;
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
        t_ = 0, k_ = turnK_ = 1, h_ = 0, side_ = {};
        T_ = turnT_ = f.seconds * std::clamp(0.75f + way / 12, 0.75f, 1.5f);
        if (angle_ > kTurnPace * turnT_) turnT_ = angle_ / kTurnPace;
        m_ = turnM_ = f.allow == LEAVE ? 3.f : 0.f;
        if (lead_ && way > 1e-3f) {
            // after the way in the picture comes at speed: its place goes on at that speed (and takes less time if
            // that is what it needs), its turn and its lens set off gently
            m_ = pace_ * T_ / way;
            if (m_ > 3) T_ = std::max(3 * way / pace_, 0.08f), m_ = 3;
        } else if (carry) {
            // on at the speed the picture had, the place and the turn each (the turn out of a glide that was under
            // way, where it is about the same axis still). Towards the new camera a glide sets off at three times
            // its mean speed at the most: a short way come to at speed takes less time, down to kGoingLeast of its
            // own, for that. Across the way, and away from the camera, the going is carried as it is, and comes to
            // nothing as the glide does.
            if (pace > 0 && way > 1e-3f) {
                if (pace * T_ / way > 3) T_ = std::max(3 * way / pace, kGoingLeast * T_);
                m_ = std::max(m_, std::min(pace * T_ / way, 3.f));
            }
            side_ = Vec{dot(rest, f.right), dot(rest, f.forward), dot(rest, f.up)} * T_;
            if (turnPace > 0 && angle_ > 1e-4f && dot(about, axis_) > 0.5f) {
                if (turnPace * turnT_ / angle_ > 3) turnT_ = std::max(3 * angle_ / turnPace, kGoingLeast * turnT_);
                turnM_ = std::max(turnM_, std::min(turnPace * turnT_ / angle_, 3.f));
            }
        }
        on_ = true, begun_++, way_ = way;
    }
    // The way in that no cut followed: from where the picture is back to the camera's own place.
    void release(const In& f) {
        const float way = length(out_);
        if (!(way > 0.02f)) return;
        off_ = {dot(out_, f.right), dot(out_, f.forward), dot(out_, f.up)};
        axis_ = {0, 0, 1}, angle_ = 0, lens_ = 0;
        t_ = 0, k_ = turnK_ = 1, m_ = turnM_ = 0, h_ = 0, side_ = {};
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
    Vec side_;           // ... and its going that is carried on (across the way, or away), times the glide's time
    float h_ = 0;        // ... and how far that has got (carried)
    Vec axis_;           // its turn from it: about this axis (in the camera's axes) ...
    float angle_ = 0;    // ... by this much
    float lens_ = 0;     // and its lens, less the new one
    float t_ = 0;        // how long it has gone
    float T_ = 0, m_ = 0, k_ = 0;              // the place: how long it takes, how it sets off, the share that is left
    float turnT_ = 0, turnM_ = 0, turnK_ = 0;  // the turn and the lens: the same
    Vec out_;            // what the place went out with on the frame before, over the camera's own
    float turnOut_ = 0;  // ... and how far the picture was turned from the camera's own then, radians
    Vec went_;           // how those two went on that frame, a second: for a change that comes meanwhile
    float turnWent_ = 0;
    bool going_ = false; // ... while a glide was under way (and it wasn't the frame it began on)
    Vec r_, f_, u_;      // and the axes
    float lensOut_ = 0;  // and the lens
    int begun_ = 0, led_ = 0;
    float way_ = 0;
};

}  // namespace glidefx
