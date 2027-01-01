// The air camera's rule, worked out once per drawn frame: the game's own third-person camera behind an aircraft in, the
// same camera re-framed out, for ViceFlight.asi.
//
// It corrects the game's camera, it doesn't replace it. Following the aircraft, looking round, looking behind, the zoom
// levels and the shake stay the game's. What changes is the picture: the camera sits higher and looks down a little, so
// the aircraft is on the lower third of the screen and the ground ahead is in view; more so for a landing; from further
// back and through a wider lens at speed; and the horizon is level.
//
// How: the view hangs on the aircraft itself, a set moment behind it ("swing"), and only takes the distance from the
// game's camera. The game's camera has inertia: it falls behind in every quick move and swings back into place after it.
//
// While the player looks round, or behind, the view is the game's camera's, corrected: each frame the rule measures the
// game's picture (how far the camera looks down, how far below the screen's centre the aircraft is, how far away, how
// rolled) and keeps slow corrections, "trims", that go to wanted less measured. In steady flight both ways show the same
// picture, so one goes over into the other unseen. The trims hold still during a look, so a look is the game's.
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
    float lens = 0;                                       // degrees wider than the game's, always
    float swing = 0.1f;                                   // how far the view falls behind a quick move: 0 hardly, 1 far
    float fixed = 0;                                      // 1: bolted to the aircraft, the horizon turns with every move
    float loose = 0;                                      // how freely the aircraft rises and sinks in the picture: 0 not at all
    float stay = 0;                                       // 1: in a stunt the view stays level behind it and the aircraft
                                                          // turns over in the picture; 0: the view goes round with it
    float shake = 0;                                      // how much the view trembles flat out, 0 to 1
};
inline Settings helicopter() {
    Settings s;
    s.stay = 1;
    return s;
}
inline Settings plane() {
    Settings s;
    s.look = -5 * kDeg, s.below = 11 * kDeg, s.back = 0.55f, s.lens = 6, s.swing = 0.5f;
    s.lowLook = 9 * kDeg, s.lowBelow = 9 * kDeg;
    s.lowHigh = 50, s.lowFull = 20, s.lowFast = 45, s.lowSlow = 35;
    s.fastLook = -5 * kDeg, s.fastBack = 1.25f, s.fastLens = 8;
    s.fastFrom = 45, s.fastFull = 90;
    s.climb = 0.6f, s.climbMost = 15 * kDeg;
    s.bank = 0.6f;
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
    bool stunt = false;         // the mod is flying a stunt for the player
    float load = 0;             // how hard it pulls in one, 0 to 1: the view shakes with it
    bool wanted = true;         // false: ease back to the game's own picture
};

// The rotation that takes axes A (right, forward, up) to axes B, seen from A: along the axis it turns about, as long as
// the angle, at most half a turn. And A turned by such a one.
struct Axes { Vec right, forward, up; };
inline Vec turnFrom(const Axes& a, const Axes& b) {
    const Vec* const from[3] = {&a.right, &a.forward, &a.up};
    const Vec* const to[3] = {&b.right, &b.forward, &b.up};
    float m[3][3];
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) m[i][j] = dot(*from[i], *to[j]);
    const Vec twice{m[2][1] - m[1][2], m[0][2] - m[2][0], m[1][0] - m[0][1]};
    const float sine = length(twice) / 2, cosine = (m[0][0] + m[1][1] + m[2][2] - 1) / 2;
    if (sine > 1e-5f) return twice * (std::atan2(sine, cosine) / (2 * sine));
    if (cosine > 0) return twice * 0.5f;
    return {std::sqrt(std::max(m[0][0] + 1, 0.f) / 2) * kPi, std::sqrt(std::max(m[1][1] + 1, 0.f) / 2) * kPi,
            std::sqrt(std::max(m[2][2] + 1, 0.f) / 2) * kPi};  // (half a turn: any way round will do)
}
inline Vec turned(Vec v, Vec axis, float angle) {
    const float c = std::cos(angle);
    return v * c + cross(axis, v) * std::sin(angle) + axis * (dot(axis, v) * (1 - c));
}
inline Axes turnBy(const Axes& a, Vec by) {
    const float angle = length(by);
    if (angle < 1e-6f) return a;
    const Vec axis = (a.right * by.x + a.forward * by.y + a.up * by.z) * (1 / angle);
    Axes o{turned(a.right, axis, angle), turned(a.forward, axis, angle), {}};
    o.forward = o.forward * (1 / length(o.forward));
    o.right = o.right - o.forward * dot(o.right, o.forward);
    o.right = o.right * (1 / length(o.right));
    o.up = cross(o.right, o.forward);
    return o;
}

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
    float ride() const { return ride_.at; }          // how far the view goes round with the aircraft, as in a stunt
    float speed() const { return length(v_); }
    float climbing() const { return v_.z; }       // m/s
    float path() const { return path_; }          // the flight path's angle
    bool fed() const { return fed_ >= kFedTime; }              // the game takes our camera back in as its own
    bool lensFed() const { return lensFed_ >= kFedFrames; }    // or our lens
    const Picture& game() const { return game_; }

    Shot step(const Frame& f, const Settings& s) {
        Shot out{f.right, f.forward, f.up, f.to, f.lens, false};
        const float dt = f.dt > 0 ? std::min(f.dt, 0.25f) : 0.f;
        game_ = measure(f.right, f.forward, f.up, f.to);
        const Picture& g = game_;
        if (dt > 0) watch(f);
        motion(f.moved, f.dt, f.aForward);
        stunt(f, s, dt);
        follow(f, s, dt);
        stage(f, s, dt);

        // the picture wanted: cruise, a landing, speed
        const bool fresh = frames_ < 4;  // (nothing to ease from yet, and the speed is only just known)
        const float slowly = fresh ? 1.f : share(dt, s.placeTime), v = speed();
        const float down = f.height < 0 ? 0.f : 1 - smooth((f.height - s.lowFull) / std::max(s.lowHigh - s.lowFull, 1.f));
        const float slow = 1 - smooth((v - s.lowSlow) / std::max(s.lowFast - s.lowSlow, 1.f));
        const float rising = fresh ? 0.f : smooth((v_.z - 1) / 3);  // (a take-off is no landing)
        // (slower than the rest: a roof passed under a slow helicopter is no landing)
        low_ += ((over_ ? 0.f : down * slow * (1 - rising)) - low_) * (fresh ? 1.f : share(dt, kLowTime * s.placeTime));
        // (over the top an aircraft is slow: the camera doesn't come closer for that, or it would run into it)
        const float quick = smooth((v - s.fastFrom) / std::max(s.fastFull - s.fastFrom, 1.f));
        if (!over_ || quick > fast_) fast_ += (quick - fast_) * slowly;
        const float along = std::clamp(path_ * s.climb, -s.climbMost, s.climbMost) * smooth((v - 5) / 10) * (1 - low_);
        const float pitch = along - mix(mix(s.look, s.fastLook, fast_), s.lowLook, low_);
        const float below = mix(s.below, s.lowBelow, low_);
        const float set = s.back * mix(1.f, s.fastBack, fast_);
        const float back = mix(set, std::max(set, kStuntNear), ride_.at * (1 - fixed_));  // (room for a stunt)

        // Looking round: the stick, or a view that is well off the nose (a look behind). The trims hold until it is
        // over, and then take up again gently, so that a look let go of isn't snatched back. They hold on the way out too:
        // what is measured then may be another camera's picture coming in.
        const bool leaving = !f.wanted && w_ > 0;
        const float off = std::fabs(yawOff(f.forward, f.aForward));
        const bool steady = !f.looking && !aside_ && off < 70 * kDeg && !over_ && ride_.at < 0.05f;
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

        // How far off the game's camera is, without its give when the aircraft speeds up or brakes. The further in it comes
        // the sooner ours does (a wall, or the player getting out): soon, but never in one frame.
        const float in = calmDist_ > 0 ? smooth((g.dist / calmDist_ - 0.7f) / 0.25f) : 0.f;
        calmDist_ = calmDist_ > 0 ? calmDist_ + (g.dist - calmDist_) * share(dt, mix(kComesIn, 1.f, in)) : g.dist;
        fixed_ += (s.fixed - fixed_) * (fresh ? 1.f : share(dt, 0.3f));
        // The aircraft rises and sinks in the picture: the camera's height comes after it, softened twice.
        const float up1 = f.moved.z * f.moved.z < 100 ? f.moved.z : 0.f;
        riseA_ = (riseA_ - up1) * (1 - share(dt, kLoose));
        riseB_ += (riseA_ - (riseB_ - up1)) * share(dt, kLoose) - up1;
        const float stays = staged_.at, loose = s.loose;
        sway(f.moved, dt);
        aimPitch_ += (pitch - aimPitch_) * (fresh ? 1.f : share(dt, 0.15f));
        aimLook_ += (pitch - along - aimLook_) * (fresh ? 1.f : share(dt, 0.15f));  // (seen from the aircraft)
        aimBelow_ += (below - aimBelow_) * (fresh ? 1.f : share(dt, 0.15f));

        // The game's own distance in a stunt: the one it began with, but for a wall behind the camera.
        if (!over_) held_ = held_ > 0 ? held_ + (g.dist - held_) * share(dt, 0.5f) : g.dist;
        // (each by the distance it is about: with one eased and the other not, ours went out as the game's came in)
        const auto away = [&](float dist) {
            const float room = smooth((dist / std::max(usual_, 0.1f) - 0.35f) / 0.35f);
            const float keep = ride_.at * smooth((dist / std::max(held_, 0.1f) - 0.6f) / 0.25f);
            return mix(dist, std::max(dist, held_), keep) * (1 + kStuntBack * ride_.at * (1 - fixed_)) * (1 + (back - 1) * room);
        };

        // coming and going is eased; a view straight up or down has no horizon to level
        w_ = std::clamp(w_ + (f.wanted ? dt : -dt) / kEase, 0.f, 1.f);
        if (frames_ < 1000) frames_++;
        const float w = smooth(w_);
        const float flat = smooth((std::hypot(f.forward.x, f.forward.y) - 0.17f) / 0.25f);
        const float turn = w * flat;
        horizon(f, s, dt, fresh);
        if (!(w > 0) || !(g.dist > 0.5f)) return remember(f, out);

        // On the way out another camera's picture may be coming in: what was ours to add to the game's is kept, and fades.
        if (leaving && wrote_) {
            const Axes a = turnBy({f.right, f.forward, f.up}, addTurn_ * w);
            out.right = a.right, out.forward = a.forward, out.up = a.up;
            out.to = f.to + (f.right * addTo_.x + f.forward * addTo_.y + f.up * addTo_.z) * w;
            if (f.height >= 0) out.to.z = std::min(out.to.z, std::max(f.to.z, f.height - kClear));
            out.lens = f.lens + addLens_ * w, out.changed = true;
            return remember(f, out);
        }

        Vec r0, u0;
        const bool level = levelAxes(f.forward, r0, u0);
        // (the way round to level is only chosen while it is all the way there: half-way, the other way is a jump)
        const float by = wrap(kept_ - g.roll);
        level_ = turn > 0.999f || turn < 0.001f ? by : level_ + wrap(by - level_);
        const float roll = s.bank >= 0.995f ? g.roll : g.roll + level_ * turn;
        const float up = std::clamp(g.pitch + tilt_ * turn, std::min(g.pitch, -80 * kDeg), std::max(g.pitch, 80 * kDeg));
        const Axes theirs{f.right, f.forward, f.up};
        Axes ours = theirs;  // the level view
        if (level && turn > 0) {
            const Vec ahead{-r0.y, r0.x, 0};
            ours.forward = ahead * std::cos(up) + Vec{0, 0, 1} * std::sin(up);
            u0 = cross(r0, ours.forward);
            ours.right = r0 * std::cos(roll) + u0 * std::sin(roll);
            ours.up = u0 * std::cos(roll) - r0 * std::sin(roll);
        }
        ours = looked_.between(theirs, ours, ride_.at, dt);

        // the view that hangs on the aircraft: level, or in a stunt the same picture turned with it
        Axes own = hung_.between(turnBy(hang_, Vec{aimLook_, 0, 0}), levelView(hang_, aimPitch_, kept_), ride_.at, dt);
        // or, where it is to stay, a level one of its own. The change from one to the other starts from where the view was
        // and dies away, so there is none to be seen.
        const Axes stood = stageView();
        if (stage_ != stageWas_ && seen_) late_ = turnFrom(stage_ ? stood : own, view_), lateV_ = {};
        stageWas_ = stage_;
        settle(late_, lateV_, kStayLate, dt);
        own = turnBy(stage_ ? stood : own, late_);
        view_ = own, seen_ = true;
        const float mine = hold_.at * w;
        // (all of it: no turn to reckon, which exactly half a turn apart has no one way round)
        ours = mine > 0.9999f ? own : turnBy(ours, turnFrom(ours, own) * mine);
        out.right = ours.right, out.forward = ours.forward, out.up = ours.up;
        const float most = 35 * kDeg;
        // In a stunt the aircraft moves ahead of the view in the picture as well, up in a backflip, aside in a roll.
        const float give = ride_.at * (1 - fixed_) * (1 - stays);
        const float rise = kGive * std::tanh(kGiveUp * lead_.x / kGive) * give, lean = kGive * std::tanh(kGiveAside * lead_.y / kGive) * give;
        const float beta = mix(std::clamp(g.below + drop_ * w, std::min(g.below, -most), std::max(g.below, most)), aimBelow_ - rise, mine);
        const float aside = mix(std::clamp(g.side + side_ * w, std::min(g.side, -most), std::max(g.side, most)), lean, mine);
        const float d = mix(g.dist, mix(away(g.dist), away(calmDist_), hold_.at), w);
        out.to = out.forward * d - out.up * (d * std::tan(beta)) + out.right * (d * std::tan(aside));
        const float reach = 0.2f * d * loose * (1 - fixed_);  // (at most that reach: it stays in the picture)
        if (reach > 0.01f) out.to.z -= mine * reach * std::tanh(riseB_ * loose / reach);
        if (stays > 0.001f) {  // (the camera has a weight of its own: the aircraft drops, or is thrown aside, before it follows)
            const float off = length(sway_), most = kSway * d;
            if (off > 0.01f) out.to = out.to + sway_ * (mine * stays * (1 - loose) * most * std::tanh(off / most) / off);
        }
        // never under the ground, nor lower than the game's own where that is low already. The ground is the roof under the
        // aircraft too, which begins and ends at an edge: the camera is lifted over it, not put there.
        const float under = f.height >= 0 ? std::max(out.to.z - std::max(f.to.z, f.height - kClear), 0.f) : 0.f;
        liftA_ += (under - liftA_) * (fresh ? 1.f : share(dt, kLift));
        lift_ += (liftA_ - lift_) * (fresh ? 1.f : share(dt, kLift));
        out.to.z -= lift_;
        // (a pull is told some ten to thirty times a second: softened, or the shake would come in steps)
        load_ += (f.load - load_) * share(dt, kLoad);
        const float shaken = s.shake * fast_ * fast_ + kLoadShake * load_;
        if (shaken > 0.002f) tremble(out, shaken * w, dt);
        if (!lensFed() && f.lens > 20 && f.lens < 90) out.lens = std::clamp(f.lens + (s.lens + s.fastLens * fast_) * w, 20.f, 105.f);
        out.changed = true;
        const Vec add = out.to - f.to;
        addTurn_ = turnFrom(theirs, {out.right, out.forward, out.up}) * (1 / w), addLens_ = (out.lens - f.lens) / w;
        addTo_ = Vec{dot(add, f.right), dot(add, f.forward), dot(add, f.up)} * (1 / w);
        return remember(f, out);
    }

    static float yawOff(Vec view, Vec nose) {
        if (!(std::hypot(view.x, view.y) > 0.02f) || !(std::hypot(nose.x, nose.y) > 0.02f)) return 0;
        return wrap(std::atan2(view.y, view.x) - std::atan2(nose.y, nose.x));
    }

private:
    static constexpr float kEase = 0.8f;   // seconds from the game's picture to ours, and back
    static constexpr float kClear = 1.2f;  // metres the camera keeps over the ground
    static constexpr float kLowTime = 1.6f;  // times placeTime: the landing view, coming and going
    static constexpr float kLift = 0.07f;  // seconds, twice: how soon it is lifted for that
    static constexpr float kComesIn = 0.12f;     // seconds in which it follows the game's that comes in close
    static constexpr float kLoad = 0.06f;        // seconds: how soon the view shakes with a pull,
    static constexpr float kLoadShake = 2.2f;    // and how many times as hard as flat out, with all of it
    static constexpr float kLinger = 1.5f;       // seconds a look stays after the stick is let go of, at most,
    static constexpr float kHover = 5;           // but for a hover, slower than this (m/s)
    static constexpr float kBackPull = 250 * kDeg;  // how hard the view sets off back from it, in radians a second, a second
    static constexpr float kAhead = 0.45f;      // seconds a stunt is seen coming
    static constexpr float kStuntBack = 0.1f;   // the share further back in one
    static constexpr float kStuntNear = 0.62f;   // and never nearer than this share of the game's own distance
    static constexpr float kTrail = 45 * kDeg;       // degrees behind at which it is pulled twice as hard, in flight
    static constexpr float kStuntTrail = 26 * kDeg;      // and in a stunt, with this much more at a swing of 100 %
    static constexpr float kStuntTrailSwing = 16 * kDeg;
    static constexpr float kGive = 10 * kDeg;            // the most the aircraft moves in the picture for that,
    static constexpr float kGiveUp = 0.45f, kGiveAside = 0.25f;  // and the share of the angle it is ahead by
    static constexpr float kStuntLoose = 0.14f; // seconds the view hangs further behind in one, twice over
    static constexpr float kLoose = 0.35f;      // seconds, twice: the height's
    static constexpr float kStayLate = 0.8f;             // seconds: from the one view to the other, in a stunt seen from behind,
    static constexpr float kStayTurn = 1.0f;             // how fast at most it comes round to a new heading (radians a second),
    static constexpr float kStayLag = 0.12f;             // how late it nods and leans along (seconds),
    static constexpr float kNod = 13 * kDeg, kLean = 15 * kDeg;  // how far,
    static constexpr float kSway = 0.13f;                // and the most the aircraft is thrown about, as a share of the distance
    static constexpr float kFedTime = 1.5f;     // seconds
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

    // Stunts: loops, rolls, a climb or a dive that is nearly straight. The level view has no place there: over the top and
    // past straight up "level" turns round by half a turn. So for as long as one lasts the view rides along, which the
    // game's own camera does well: it follows the aircraft round, upside down and all, a little behind.
    //
    // What must not be is a change from one view to the other while they are far apart: that is a swing. So it begins
    // early, by where the aircraft will be in half a second at the rate it turns now (or, as the mod flies a stunt, with
    // its first move: the view needn't catch up then), and the level view is back
    // only once the aircraft is the right way up and the two views are close.
    void stunt(const Frame& f, const Settings& s, float dt) {
        const Vec nose = f.aForward, side = f.aRight;
        if (dt > 0 && begun()) {
            const Vec up = cross(side, nose), up0 = cross(sideWas_, noseWas_);
            const Vec by = (cross(noseWas_, nose) + cross(sideWas_, side) + cross(up0, up)) * (0.5f / dt);  // (over 290 degrees a second: put there)
            if (length(by) < 5) spin_ = spin_ + (by - spin_) * share(dt, 0.08f);
        }
        noseWas_ = nose, sideWas_ = side;
        const float now = attitude(nose, side), rate = length(spin_), soon = rate * kAhead;
        float then = now;
        if (soon > 0.01f) {
            const Vec axis = spin_ * (1 / rate);
            then = attitude(turned(nose, axis, soon), turned(side, axis, soon));
        }
        if (now > 1 || then > 1 || f.stunt) over_ = true, rest_ = near_ = 0;
        if (over_) {
            const bool calm = rate < 45 * kDeg;  // (level for a moment between two loops isn't the end of them)
            rest_ = calm && now < 0.65f && then < 0.8f ? rest_ + dt : 0;
            near_ = calm && now < 0.45f && then < 0.65f && hung_.apart < 30 * kDeg ? near_ + dt : 0;
            if (near_ > 0.15f || rest_ > 1.5f) over_ = false;
        }
        const float want = over_ || s.fixed > 0.5f ? 1.f : smooth((std::max(now, then) - 0.8f) / 0.2f);
        if (frames_ < 4) ride_ = {want, 0};
        else ride_.go(want, over_ ? 3.2f : 2.6f, dt);
    }

    // A stunt seen from behind (s.stay). His words: with the view going round with the aircraft it is "way too fixed", as the
    // aircraft hangs still on the screen and the world turns about it, and loosening that made it swing. So here the view
    // keeps the way the aircraft was heading, level, and the aircraft turns over in the picture. It nods and leans along
    // by the sine of the aircraft's own angles, which is there and back again in every turn: nothing to catch up with.
    void stage(const Frame& f, const Settings& s, float dt) {
        const Vec nose = f.aForward, side = f.aRight;
        const Vec up = cross(side, nose);
        const float flat = std::hypot(nose.x, nose.y);
        const float heading = flat > 0.02f ? std::atan2(nose.y, nose.x) : stageYaw_;
        if (f.stunt && !stage_ && s.stay > 0.5f && s.fixed < 0.5f && frames_ >= 4) {
            stage_ = true;
            const Vec from = std::hypot(hang_.forward.x, hang_.forward.y) > 0.3f && hang_.up.z > 0 ? hang_.forward : f.forward;
            stageYaw_ = std::atan2(from.y, from.x), stageV_ = 0, headWas_ = heading;
            nod_ = leans_ = 0;
        }
        if (f.stunt) after_ = 0;
        else after_ += dt;
        // Only an aircraft that is nearly upright has a heading worth following: over the top it is the other way round.
        // What is missing is come to at a walking pace, and a turn it flies is flown along with.
        const float sure = smooth((up.z - 0.35f) / 0.4f) * smooth((flat - 0.5f) / 0.3f);
        if (stage_ && dt > 0) {
            const float turns = std::clamp(wrap(heading - headWas_) / dt, -2.f, 2.f), off = wrap(heading - stageYaw_);
            stageV_ += (sure * (turns * (1 - smooth((std::fabs(off) - 0.5f) / 0.5f)) + std::clamp(off / 0.5f, -kStayTurn, kStayTurn)) - stageV_) * share(dt, 0.18f);
            stageYaw_ = wrap(stageYaw_ + stageV_ * dt);
            // (back to the usual view once that is the level one again, and the two look the same way)
            if (!f.stunt && ((ride_.at < 0.03f && !over_ && std::fabs(off) < 1.5f * kDeg) || after_ > 6)) stage_ = false;
        }
        headWas_ = heading;
        staged_.go(stage_ && f.stunt ? 1.f : 0.f, 3.2f, dt);
        nod_ += (hang_.forward.z - nod_) * share(dt, kStayLag);
        leans_ += (-hang_.right.z - leans_) * share(dt, kStayLag);
    }
    // How far the aircraft is from where it would be, had it gone on as it was going: what the camera is late by.
    void sway(Vec moved, float dt) {
        if (!(dt > 0) || frames_ < 4 || dot(moved, moved) > 100) return sway_ = {}, void(carried_ = v_);
        carried_ = carried_ + (moved * (1 / dt) - carried_) * share(dt, 0.45f);
        sway_ = (sway_ + moved - carried_ * dt) * (1 - share(dt, 0.8f));
    }
    Axes stageView() const {
        Axes a;
        a.forward = {std::cos(stageYaw_), std::sin(stageYaw_), 0};
        return levelView(a, aimPitch_ + kNod * nod_ * staged_.at, kept_ * (1 - staged_.at) - kLean * leans_ * staged_.at);
    }
    // A turn that is left over dies away without a jerk at either end.
    static void settle(Vec& at, Vec& v, float time, float dt) {
        const float q = 2 / time, fades = std::exp(-q * dt);
        const Vec pull = v + at * q;
        at = (at + pull * dt) * fades, v = (v - pull * (q * dt)) * fades;
        if (length(at) < 1e-5f && length(v) < 1e-5f) at = v = {};
    }

    // There and back like a weight on a spring that never goes past: no jerk at either end.
    struct Eased {
        float at = 0, v = 0;
        void go(float want, float quick, float dt) {
            const float off = at - want, pull = v + quick * off, fades = std::exp(-quick * dt);
            at = std::clamp(want + (off + pull * dt) * fades, 0.f, 1.f), v = (v - quick * pull * dt) * fades;
        }
    };

    // What the view hangs on: the aircraft's own axes, softened twice, so it starts and stops turning without a jerk and
    // never goes past. And how much of the picture that view has: all of it, but for a look round or behind.
    void follow(const Frame& f, const Settings& s, float dt) {
        const Axes craft{f.aRight, f.aForward, cross(f.aRight, f.aForward)};
        // In a stunt it hangs looser, or the aircraft would stand still on the screen and the world turn around it. It trails
        // freely at first and is pulled along ever harder the further behind it is: movement, but never a swing.
        const bool fresh = frames_ < 4;
        const float loose = mix(0.22f * s.swing, kStuntLoose + 0.24f * s.swing, ride_.at) * (1 - fixed_);
        const float trail = mix(kTrail, kStuntTrail + kStuntTrailSwing * s.swing, ride_.at);
        const float strain = fresh ? 0.f : length(turnFrom(craft, hang_)) / trail;
        const float time = 0.02f + loose / (1 + strain * strain);
        soft_ = fresh ? craft : turnBy(soft_, turnFrom(soft_, craft) * share(dt, time));
        hang_ = fresh ? craft : turnBy(hang_, turnFrom(hang_, soft_) * share(dt, time));
        lead_ = turnFrom(hang_, craft);
        const float off = std::acos(std::clamp(dot(f.forward, hang_.forward), -1.f, 1.f));
        const bool look = looksAway(f, s, off, fresh, dt);
        unlooked_ = look ? 0.f : unlooked_ + dt;
        if (fresh) hold_ = {look ? 0.f : 1.f, 0};
        else if (look && off > 110 * kDeg) hold_ = {};  // (a look behind is a cut)
        else if (unlooked_ > 0.3f) {
            // (the further the way back, the longer it takes: it sets off equally softly from anywhere)
            if (!(back_ > 0)) back_ = over_ ? 3.5f : std::clamp(std::sqrt(kBackPull / std::max(lookedOff_, 0.01f)), 1.4f, 3.5f);
            hold_.go(1.f, back_, dt);
        } else hold_.go(0.f, 14.f, dt);
        if (look) back_ = 0;
    }
    // Does the player look elsewhere? By the stick, and for as long as the view is well off after it; or behind, when the
    // game's camera is there at once. A camera that is far off without either has only fallen behind the aircraft, as it
    // does by up to 130 degrees over the top of a loop: that is no look, and going over to it there throws the view about.
    //
    // A look let go of stays where it is for a moment, as the game's own does, from however small or wide an angle: until
    // the game's camera sets off back to the aircraft, or kLinger is over. In a hover it stays for as long as the game's.
    bool looksAway(const Frame& f, const Settings& s, float off, bool fresh, float dt) {
        const float step = std::acos(std::clamp(dot(f.forward, viewWas_), -1.f, 1.f));
        const bool quick = !fresh && dt > 0 && step > 5 * dt + 0.02f && !f.looking && !aside_;
        viewWas_ = f.forward;
        const bool wide = off > 60 * kDeg;
        if (quick && !(quick_ > 0)) turning_ = !behind_, behind_ = false;  // (there, or back again)
        quick_ = quick ? 0.25f : std::max(quick_ - dt, 0.f);
        // (in a stunt the aircraft itself comes round to where the player looks: only the way back ends it there)
        behind_ = (quick_ > 0 ? turning_ : behind_) && (wide || over_);
        lookedOff_ = lookOff(f);
        if (f.looking) lingers_ = 0, lookedMost_ = lookedOff_;
        else lingers_ += dt, lookedMost_ = std::max(lookedMost_, lookedOff_);
        const bool stays = lookedOff_ > 10 * kDeg && lookedOff_ > lookedMost_ - 4 * kDeg &&
                           (lingers_ < kLinger || speed() < kHover) && s.fixed < 0.5f;
        aside_ = f.looking || (fresh ? wide : aside_ && !over_ && stays);
        return aside_ || behind_;
    }
    // How far the game's view, corrected as ours is, looks off the one that hangs on the aircraft: nothing in steady flight.
    float lookOff(const Frame& f) const {
        const float h = std::hypot(f.forward.x, f.forward.y);
        const Axes own = levelView(hang_, aimPitch_, 0);
        if (!(h > 0.02f)) return std::acos(std::clamp(dot(f.forward, own.forward), -1.f, 1.f));
        const float up = std::clamp(std::asin(std::clamp(f.forward.z, -1.f, 1.f)) + tilt_, -80 * kDeg, 80 * kDeg);
        const Vec view = Vec{f.forward.x / h, f.forward.y / h, 0} * std::cos(up) + Vec{0, 0, 1} * std::sin(up);
        return std::acos(std::clamp(dot(view, own.forward), -1.f, 1.f));
    }
    static Axes levelView(const Axes& a, float pitch, float roll) {
        Vec r, u;
        if (!levelAxes(a.forward, r, u)) return a;
        Axes o;
        o.forward = Vec{-r.y, r.x, 0} * std::cos(pitch) + Vec{0, 0, 1} * std::sin(pitch);
        u = cross(r, o.forward);
        o.right = r * std::cos(roll) + u * std::sin(roll), o.up = u * std::cos(roll) - r * std::sin(roll);
        return o;
    }
    // How far from ordinary flight, 1 where a stunt is: the nose 50 degrees up or down, or a bank of 78.
    static float attitude(Vec nose, Vec side) {
        const float up = std::asin(std::clamp(std::fabs(nose.z), 0.f, 1.f)) / (50 * kDeg);
        return std::max(up, up > 1.5f ? 0.f : std::fabs(rollOf(side, nose)) / (78 * kDeg));
    }

    // The view between the level one and the one that rides along: as far from that as RIDE leaves. Where "level" turns
    // round (straight up or down, upside down) what was last known of it goes on, and what is found after it is come to
    // gently.
    struct Between {
        Vec late, last;
        float apart = 0;
        Axes between(const Axes& riding, const Axes& level, float ride, float dt) {
            const Vec by = turnFrom(riding, level);
            apart = length(by);
            const bool sound = std::hypot(riding.forward.x, riding.forward.y) > 0.5f && apart < 140 * kDeg;
            if (ride < 0.001f && sound && !(length(late) > 0.002f)) return late = {}, last = by, level;
            if (sound) late = late * (1 - share(dt, 0.3f)), last = by + late;
            else late = last - by;
            return turnBy(riding, last * (1 - ride));
        }
    };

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
        // (the view that hangs on the aircraft doesn't come from the game's: that one is known by its very axes. In flight
        // and with all of it ours only: as the player gets in, or looks round, ours and the game's are the same)
        const bool same = length(f.forward - lastForward_) < 2e-4f && length(f.up - lastUp_) < 2e-4f && speed() > 5 &&
                          w_ > 0.95f && hold_.at > 0.95f && length(f.to - lastOut_) < 1;
        fed_ = fed() ? fed_ : (by > 1 && length(f.to - lastOut_) < 0.3f * by) || same ? fed_ + f.dt : 0;
        const float wider = lastOutLens_ - lastInLens_;
        lensFed_ = lensFed() ? lensFed_ : wider > 0.5f && std::fabs(f.lens - lastOutLens_) < 0.3f * wider ? lensFed_ + 1 : 0;
    }
    Shot remember(const Frame& f, const Shot& out) {
        wrote_ = out.changed;
        lastForward_ = out.forward, lastUp_ = out.up;
        lastIn_ = f.to, lastOut_ = out.to, lastInLens_ = f.lens, lastOutLens_ = out.lens;
        return out;
    }

    Picture game_;
    Vec v_, lastIn_, lastOut_, lastForward_, lastUp_;
    float lastInLens_ = 0, lastOutLens_ = 0;
    float path_ = 0, nose_ = 0;
    float tilt_ = 0, drop_ = 0, side_ = 0, kept_ = 0;
    float load_ = 0, low_ = 0, fast_ = 0, beat_ = 0, calm_ = 0, usual_ = 0, w_ = 0, level_ = 0;
    float rest_ = 0, near_ = 0, held_ = 0;  // stunts
    float aimPitch_ = 0, aimLook_ = 0, aimBelow_ = 0, calmDist_ = 0, unlooked_ = 0;
    float fixed_ = 0, riseA_ = 0, riseB_ = 0;
    Eased ride_, hold_, staged_;
    bool stage_ = false, stageWas_ = false, seen_ = false;  // a stunt seen from behind
    float stageYaw_ = 0, stageV_ = 0, headWas_ = 0, after_ = 0, nod_ = 0, leans_ = 0;
    Vec late_, lateV_, sway_, carried_;
    Axes view_;
    Between hung_, looked_;
    Axes soft_, hang_;
    Vec spin_, noseWas_, sideWas_, viewWas_;
    Vec lead_;                  // how far the aircraft has turned ahead of the view that hangs on it
    float quick_ = 0;           // a look round or behind
    float lingers_ = 99, lookedOff_ = 0, lookedMost_ = 0, back_ = 0;  // one let go of
    float liftA_ = 0, lift_ = 0;  // over the ground
    bool aside_ = false, behind_ = false, turning_ = false;
    Vec addTurn_, addTo_;       // what ours adds to the game's picture
    float addLens_ = 0, fed_ = 0;
    int frames_ = 0, lensFed_ = 0;
    bool wrote_ = false, set_ = false, over_ = false;
};

}  // namespace airfx
