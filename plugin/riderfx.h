// The rider's view on a bike, for ViceUnleashed.asi.
//
// His word, Dec 31, after riding a Sanchez in first person: "the in-bike camera needs to be way smoother. It is super
// aggressive and moves left to right a lot. Make it so it is very smooth for the bike and not twitchy", and then: "I
// want you to take a look into first-person bike racing, into other first-person racing games such as MotoGP, and
// take inspiration for that, because it needs to be a lot smoother."
//
// What those games do, as far as it can be read up: the view is the rider's head, and the head is steadier than the
// bike. Milestone's MotoGP and RIDE tilt the horizon in their helmet view by a lean angle of the view's own, less than
// the bike's; TT Isle of Man 2 keeps the horizon still and lets the bike pivot under the rider; the camera on the real
// MotoGP bikes since 2010 is held level by a gyroscope, so that "the bike is moving around a reference point"; and
// where a cockpit view has a "lock to horizon" slider, about half is what people keep it at. Seeing the full roll is
// what riders in simulators get sick from.
//
// The game's own first person on a bike is the rider's head as his animation has it: it leans, bobs and turns with
// every push of the stick. So this doesn't smooth that view, it builds one from the bike itself, which is a body with
// weight and moves like one:
//  - the horizon takes a share of the bike's lean (Tune::level), and takes it softly: the bike leans under the view;
//  - the view looks where the bike's nose points over the ground. A nose that wiggles a little is smoothed over, one
//    that really turns is followed closely, so the view is never far behind it (soft, firm);
//  - when the tail steps out, the nose is thrown round while the bike goes on the way it went. The view takes a share
//    of that, evenly and from the first of it: it is between where the nose points and where the bike is going
//    (drift), so the world swings by half of what the nose does. (This isn't the look into a slide that the car's
//    view has, which waits for a slide and then turns the head to it, and which threw this view about.)
//  - the nose going up in a wheelie or down under braking is followed by a share (pitch): what the view follows in
//    full is the way the bike is travelling, up a hill and down it;
//  - the camera's place is the rider's head on the bike, smoothed in the bike's own frame, so it goes with the bike at
//    any speed with nothing left behind, and of the head's own sideways movement only a share is kept (still, hang);
//  - his own look round is his: while he looks, the view's heading and height are the game's, and the horizon stays
//    as it is here.
//
// No game code and no Windows here: numbers in, numbers out, once per drawn frame. Axes are right-handed with z up,
// as GTA VI has them.
#pragma once
#include <algorithm>
#include <cmath>

#include "neckfx.h"

namespace riderfx {

using neckfx::cross;
using neckfx::dot;
using neckfx::unit;
using neckfx::Vec;

// Numbers the mod can say while the game runs (bike_neck_tune in config.lua), so it can be dialled in without a start
// of the game. They are first values: nobody has seen them in the game yet.
struct Tune {
    float on = 1;          // the share of all of it (0: the game's own view, as it comes)
    float level = 0.3f;    // the share of the bike's lean the horizon takes (0: level whatever the bike does, 1: with it)
    float pitch = 0.3f;    // the share of the nose's going up and down against the bike's way that the view takes
    float calm = 0.2f;     // seconds the horizon and the view's height are smoothed over
    float soft = 0.16f;    // seconds the heading is smoothed over while the nose is only a little off it
    float firm = 0.035f;   // radians off the nose from which the heading follows faster (2 degrees)
    float drift = 0.5f;    // the share of the way from where the nose points to where the bike is going that the view takes
    float still = 0.25f;   // seconds the head's place on the bike is smoothed over
    float hang = 0.3f;     // the share of the head's sideways movement on the bike that is kept
    float reach = 0.3f;    // metres the camera may be from where the game has the head
};

struct Axes {
    Vec right, forward, up;
};

struct View {
    Axes axes;             // the view's axes
    Vec shift;             // metres to move the camera by from where the game has it, in the world
    bool changed = false;  // false: nothing to write
};

// What the view did and what the game's own would have done, for the log: it can't be seen from here.
struct Seen {
    unsigned frames = 0;
    double seconds = 0;
    float gameOff = 0;                 // radians the game's own view was off the bike's heading at the most, he not looking
    double leanTimesRoll = 0, leanSquared = 0;  // the game's horizon against the bike's lean (its share: the one over the other)
    float low[3] = {9, 9, 9}, high[3] = {-9, -9, -9};  // the head's place on the bike: right, ahead, up (metres)
    float behind = 0;                  // radians the view's heading was behind where it was going to at the most
    float slip = 0;                    // radians the bike's way was off its nose at the most, as the view had it
    float moved = 0;                   // metres the camera was moved from the game's place at the most
    float leanMost = 0, noseMost = 0;  // radians: the bike's lean and its nose's height, at the most
    float leanPace = 0, rollPace = 0;  // radians a second: how fast the bike leaned at the most, and the horizon
    neckfx::Uneven nose, heading, bike, horizon;  // degrees: how unevenly each went
    float share() const { return leanSquared > 1e-6 ? float(leanTimesRoll / leanSquared) : 0; }
};

constexpr float kPi = 3.14159265f;
constexpr float kOwnLook = 0.5f;   // radians the game's view is off the bike's heading: further is a look, not the head's wobble
constexpr float kCut = 1.2f;       // further still: the game cut there (looking behind), and so does this
constexpr float kLookIn = 0.25f, kLookOut = 0.5f;  // seconds a look is let go over, and taken back over
constexpr float kPath = 1.f;       // radians the way the view follows may be from the nose (a nose at the sky, a fall)
constexpr float kWay = 0.3f;       // seconds the bike's way up and down is smoothed over
constexpr float kSlow = 0.6f;      // seconds: the nose's own height, slowly, for where the bike hardly moves
constexpr float kGoes = 0.03f;     // seconds the bike's speed is taken over: a frame on which the game didn't move it is no stop
constexpr float kSlip = 0.5f;      // radians between the nose and the bike's way that count at the most (a spin)

inline float smooth01(float x) {
    x = std::clamp(x, 0.f, 1.f);
    return x * x * (3 - 2 * x);
}
inline float share(float dt, float time) { return time > 1e-4f ? 1.f - std::exp(-dt / time) : 1.f; }
inline double wrap(double a) {
    a = std::fmod(a + double(kPi), 2.0 * double(kPi));
    return (a < 0 ? a + 2.0 * double(kPi) : a) - double(kPi);
}
// X held within MOST either way: itself up to seven tenths of that, and rounded off from there on
inline float softCap(float x, float most) {
    if (!(most > 1e-5f)) return 0.f;
    const float straight = 0.7f * most, a = std::fabs(x);
    if (a <= straight) return x;
    const float rest = most - straight;
    return std::copysign(straight + rest * std::tanh((a - straight) / rest), x);
}
inline float angleOf(float sine) { return std::asin(std::clamp(sine, -1.f, 1.f)); }
// How far axes lean to the right, about their own forward: what the horizon is tilted by in a picture taken along it.
// It stays a number through a roll right round (up to a quarter turn and back), and with the nose at the sky, where
// there is no horizon to tilt.
inline float leanOf(Vec right, Vec forward) {
    return angleOf(-right.z / std::max(std::sqrt(std::max(1.f - forward.z * forward.z, 0.f)), 0.2f));
}
inline bool finite(Vec v) { return std::isfinite(v.x) && std::isfinite(v.y) && std::isfinite(v.z); }
inline Vec turned(Vec v, Vec axis, float angle) {  // (Rodrigues; AXIS a unit vector)
    const float c = std::cos(angle), s = std::sin(angle);
    return v * c + cross(axis, v) * s + axis * (dot(axis, v) * (1 - c));
}

// Axes that look along HEADING (radians from the world's x towards its y) and PITCH up, the right side ROLL down.
inline Axes built(double heading, float pitch, float roll) {
    const float ch = float(std::cos(heading)), sh = float(std::sin(heading));
    const Vec ahead{ch, sh, 0}, side{sh, -ch, 0}, sky{0, 0, 1};
    const float cp = std::cos(pitch), sp = std::sin(pitch), cr = std::cos(roll), sr = std::sin(roll);
    const Vec forward = ahead * cp + sky * sp, up = sky * cp + ahead * -sp;
    return {side * cr + up * -sr, forward, up * cr + side * sr};
}
// FROM turned a SHARE of the way to TO.
inline Axes between(const Axes& from, const Axes& to, float part) {
    if (part >= 0.999f) return to;
    const Vec twice = cross(from.right, to.right) + cross(from.forward, to.forward) + cross(from.up, to.up);
    const float sine = 0.5f * std::sqrt(dot(twice, twice));
    const float cosine = 0.5f * (dot(from.right, to.right) + dot(from.forward, to.forward) + dot(from.up, to.up) - 1);
    if (!(sine > 1e-6f)) return cosine < 0 ? to : from;  // (the same, or right round: no axis to turn about)
    const Vec axis = twice * (0.5f / sine);
    const float angle = std::atan2(sine, cosine) * part;
    return {unit(turned(from.right, axis, angle)), unit(turned(from.forward, axis, angle)), unit(turned(from.up, axis, angle))};
}

class Rider {
public:
    void reset() { *this = Rider(); }
    // After a break (a pause, a loading screen): the view starts afresh, what it did so far stays for the log.
    void restart() {
        const Seen keep = seen_;
        *this = Rider();
        seen_ = keep;
    }
    bool known() const { return known_; }
    const Seen& seen() const { return seen_; }
    void forget() { seen_ = Seen(); }
    float heading() const { return float(wrap(heading_)); }  // for the tests: where the view looks over the ground
    float behind() const { return float(aim_ - heading_); }  // ... how far it is behind where it is going to
    float slip() const { return slip_; }                     // ... and how far the bike's way is off its nose, as the view has it
    float roll() const { return roll_; }
    float pitch() const { return pitch_; }
    float look() const { return look_; }
    // The frame before's view once more: the game works its camera out again on a frame it has shown (a pause).
    const View& again() const { return last_; }

    // BIKE, CAM: the bike's axes and the game's camera's on this frame. HEAD: the camera's place from the bike's, in the
    // world, metres. MOVED: how far the bike went since the frame before, in the world. DT: the frame's length, seconds.
    // LOOKING: he looks round himself. JUMPED: the bike was put somewhere else.
    View step(const Axes& bike, const Axes& cam, Vec head, Vec moved, float dt, bool looking, bool jumped, const Tune& t) {
        View out;
        out.axes = cam;
        const bool sound = finite(bike.right) && finite(bike.forward) && finite(bike.up) && finite(cam.right) &&
                           finite(cam.forward) && finite(cam.up) && finite(head) && finite(moved) && std::isfinite(dt);
        if (!sound || !(t.on > 0.001f)) return reset(), out;
        if (!(dot(head, head) < 5.f * 5.f)) return reset(), out;  // (not a camera on this bike: left as it is)
        dt = std::clamp(dt, 0.0005f, 0.1f);

        const float lean = leanOf(bike.right, bike.forward), nose = angleOf(bike.forward.z);
        const float flat = std::hypot(bike.forward.x, bike.forward.y);
        const double noseHeading = std::atan2(double(bike.forward.y), double(bike.forward.x));
        const float camFlat = std::hypot(cam.forward.x, cam.forward.y);
        const double camHeading = std::atan2(double(cam.forward.y), double(cam.forward.x));
        const Vec on{dot(head, bike.right), dot(head, bike.forward), dot(head, bike.up)};  // the head on the bike

        const float level = std::clamp(t.level, 0.f, 1.f), pitchPart = std::clamp(t.pitch, 0.f, 1.f);
        if (!known_ || jumped) {
            // the first frame, or the first after a break: all of it is where it would come to rest, nothing moves in
            const Seen keep = seen_;
            *this = Rider();
            seen_ = keep, seen_.nose.rest(), seen_.heading.rest(), seen_.bike.rest(), seen_.horizon.rest();
            known_ = true, was_ = bike;
            ref_ = flat > 0.3f ? noseHeading : camHeading;
            aim_ = mid_ = heading_ = ref_;
            rollMid_ = roll_ = level * lean;
            slow_ = wayMid_ = way_ = pitchMid_ = pitch_ = nose;
            onMid_ = on_ = on;
            stale_ = !looking, look_ = looking ? 1.f : 0.f;
        } else {
            // 1. the bike's heading over the ground: how far it turned about the world's up since the frame before,
            // which holds through a wheelie and a flip, kept to the nose's own heading while the bike is the right
            // way up and its nose isn't at the sky
            const Vec twice = cross(was_.right, bike.right) + cross(was_.forward, bike.forward) + cross(was_.up, bike.up);
            const double before = ref_, aimBefore = aim_;
            ref_ += 0.5 * double(twice.z);
            const float upright = smooth01((flat - 0.45f) / 0.25f) * smooth01((bike.up.z - 0.2f) / 0.3f);
            ref_ += wrap(noseHeading - ref_) * double(upright * share(dt, 0.05f));
            was_ = bike;

            // 2. where the bike is going, against where its nose points: a share of that is the view's, at once, so
            // that the view goes with a part of what the nose does and never after it and back. From the bike's speed
            // over a few frames, which is as steady as the bike is heavy. At a walk there is no way to speak of,
            // backwards it is the tail's, and a bike going sideways has none either.
            const float goes = share(dt, kGoes);
            going_ = going_ + (moved * (1.f / dt) + going_ * -1.f) * goes;
            const float speed = std::sqrt(dot(going_, going_)), back = dot(going_, bike.forward) < 0 ? -1.f : 1.f;
            const float overGround = std::hypot(going_.x, going_.y);
            float slip = 0;
            if (speed > 0.5f && overGround > 0.3f * speed && flat > 0.3f) {
                const float along = std::fabs(going_.x * bike.forward.x + going_.y * bike.forward.y) / (overGround * flat);
                slip = softCap(float(wrap(std::atan2(double(going_.y * back), double(going_.x * back)) - ref_)), kSlip) *
                       smooth01((along - 0.2f) / 0.65f) * smooth01((speed - 2.f) / 4.f) * upright;
            }
            slip_ = slip;
            aim_ = ref_ + double(std::clamp(t.drift, 0.f, 1.f) * slip_);

            // 3. the view's heading: after that softly while it is close, faster the further it is off, twice over so
            // that it starts and stops without a jerk
            // (how fast it follows changes with how far off it is, so a frame is gone over in steps of 4 ms or less:
            // the same at any frame rate)
            const float firm = std::max(t.firm, 0.005f), half = std::max(t.soft, 0.f) / 2;
            const int steps = std::clamp(int(std::ceil(dt / 0.004f)), 1, 25);
            const float h = dt / float(steps);
            const auto pull = [&](double& x, double to) {
                const double e = to - x, far_ = e / double(firm);
                x += e * double(share(h, float(double(half) / (1.0 + far_ * far_))));
            };
            for (int i = 1; i <= steps; i++) pull(mid_, aimBefore + (aim_ - aimBefore) * (double(i) / steps)), pull(heading_, mid_);

            // 4. the horizon
            const float rollWas = roll_, calm = share(dt, std::max(t.calm, 0.f) / 2);
            rollMid_ += (level * lean - rollMid_) * calm, roll_ += (rollMid_ - roll_) * calm;

            // 5. the view's height: the way the bike travels, and a share of the nose against that
            float way = nose;
            if (speed > 0.5f) way = angleOf(going_.z / speed) * back;
            slow_ += (nose - slow_) * share(dt, kSlow);
            const float moving = smooth01((speed - 1.5f) / 3.f);
            way = nose + softCap(moving * way + (1 - moving) * slow_ - nose, kPath);
            const float wayPace = share(dt, kWay / 2);
            wayMid_ += (way - wayMid_) * wayPace, way_ += (wayMid_ - way_) * wayPace;
            pitchMid_ += (way_ + pitchPart * (nose - way_) - pitchMid_) * calm, pitch_ += (pitchMid_ - pitch_) * calm;

            // 6. the head's place on the bike
            const float still = share(dt, std::max(t.still, 0.f) / 2);
            onMid_ = onMid_ + (on + onMid_ * -1.f) * still, on_ = on_ + (onMid_ + on_ * -1.f) * still;

            // for the log
            const float deg = 57.29578f;
            seen_.leanPace = std::max(seen_.leanPace, std::fabs(lean - leanWas_) / dt);
            seen_.rollPace = std::max(seen_.rollPace, std::fabs(roll_ - rollWas) / dt);
            headingSeen_ += (ref_ - before) * double(deg);
            seen_.nose.add(headingSeen_, dt), seen_.heading.add(heading_ * double(deg), dt);
            seen_.bike.add(double(lean * deg), dt), seen_.horizon.add(double(roll_ * deg), dt);
            seen_.seconds += double(dt);
        }
        leanWas_ = lean;

        // his own look round, and the game's when it looks somewhere on purpose. How far the game's view is off the
        // bike is taken two ways, over the ground and about the bike's own up, and the smaller counts: the one is
        // wrong for a view that goes with the bike while it flips, the other for one that stays level while the bike
        // stands on its back wheel, and which of them the game's is can't be known from here.
        const float across = dot(cam.forward, bike.right), along = dot(cam.forward, bike.forward);
        const float overGround = camFlat > 0.2f ? float(wrap(camHeading - ref_)) : 0.f;
        const float aboutBike = std::hypot(across, along) > 0.2f ? -std::atan2(across, along) : overGround;
        const float off = std::fabs(aboutBike) < std::fabs(overGround) ? aboutBike : overGround;
        if (stale_ && (looking || std::fabs(off) < 0.3f)) stale_ = false;  // (as the view starts the game's looks where it did before)
        const bool own = looking || (!stale_ && std::fabs(off) > kOwnLook);
        if (!stale_ && std::fabs(off) > kCut) look_ = 1;
        else look_ = std::clamp(look_ + (own ? dt / kLookIn : -dt / kLookOut), 0.f, 1.f);
        const float his = smooth01(look_);
        const double heading = heading_ + double(his) * wrap(camHeading - heading_);
        const float pitch = pitch_ + his * (angleOf(cam.forward.z) - pitch_);

        // the camera's place: with the bike, of the head's sideways movement a share, and never far from the head
        const Vec to{on_.x * std::clamp(t.hang, 0.f, 1.f), on_.y, on_.z};
        Vec shift = bike.right * (to.x - on.x) + bike.forward * (to.y - on.y) + bike.up * (to.z - on.z);
        const float far_ = std::sqrt(dot(shift, shift));
        if (far_ > 1e-6f) shift = shift * (softCap(far_, std::max(t.reach, 0.f)) / far_);

        const float part = std::clamp(t.on, 0.f, 1.f);
        out.axes = between(cam, built(heading, pitch, roll_), part);
        out.shift = shift * part;
        out.changed = true;

        // for the log
        seen_.frames++;
        if (!own && !stale_) seen_.gameOff = std::max(seen_.gameOff, std::fabs(off));
        if (std::fabs(lean) > 0.05f && look_ < 0.01f)
            seen_.leanTimesRoll += double(lean) * double(leanOf(cam.right, cam.forward)), seen_.leanSquared += double(lean) * double(lean);
        const float place[3] = {on.x, on.y, on.z};
        for (int i = 0; i < 3; i++) seen_.low[i] = std::min(seen_.low[i], place[i]), seen_.high[i] = std::max(seen_.high[i], place[i]);
        seen_.behind = std::max(seen_.behind, std::fabs(float(aim_ - heading_)));
        seen_.slip = std::max(seen_.slip, std::fabs(slip_));
        seen_.moved = std::max(seen_.moved, std::sqrt(dot(out.shift, out.shift)));
        seen_.leanMost = std::max(seen_.leanMost, std::fabs(lean)), seen_.noseMost = std::max(seen_.noseMost, std::fabs(nose));
        return last_ = out;
    }

private:
    Axes was_;
    // the bike's heading, where the view is going to, and the view's after it (radians, not wrapped)
    double ref_ = 0, aim_ = 0, mid_ = 0, heading_ = 0, headingSeen_ = 0;
    Vec going_;                    // the bike's speed, m/s, over a few frames
    float slip_ = 0;               // how far its way is off its nose, as the view has it
    float rollMid_ = 0, roll_ = 0, leanWas_ = 0;
    float slow_ = 0, wayMid_ = 0, way_ = 0, pitchMid_ = 0, pitch_ = 0;
    Vec onMid_, on_;
    float look_ = 0;
    bool known_ = false, stale_ = false;
    View last_;
    Seen seen_;
};

}  // namespace riderfx
