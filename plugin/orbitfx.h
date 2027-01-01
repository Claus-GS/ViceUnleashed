// The player's own look round the vehicle with the drift camera up, and his aim: the right stick turns the view all the
// way round, up and down, for ViceUnleashed.asi.
//
// His word, Jan 1, 2:17 AM: "figure out a way that we can still, when clutch is disabled, we can use L1 to pick a gun
// and use the drift camera, but still have controls over our view and slowly aim. So that also means you have to rework
// the left and right, so it's not just a switch to the left and right. You have to be able to rotate the whole camera
// around with the drift cam."
//
// The rule (chasefx.h) still says where the view looks from while nobody touches the stick. The stick takes the view
// over from wherever it is, turning as it turns: from then on the view is the player's, held in the world and not on the
// car, so that what he looks or aims at stays where it is while the car swings about under it. Left alone for a moment
// with the car under way, it goes back to the rule's on a spring, the short way round, and softly: it sets off turning
// as it did in the world. Standing still it stays. With a weapon out it turns slower, and waits longer before it goes
// back; while he fires or aims it never does.
//
// No game code and no Windows here: numbers in, numbers out, once per drawn frame. Angles are radians in the world (yaw
// counter-clockwise, pitch up), times seconds.
#pragma once
#include <algorithm>
#include <cmath>

namespace orbitfx {

constexpr float kPi = 3.14159265f, kTurn = 6.2831853f, kDeg = kPi / 180;
inline float wrap(float a) { return std::remainder(a, kTurn); }

enum Mode { OFF = 0, LOOK = 1, GUN = 2, AIM = 3 };  // not the player's now; looking round; a weapon out; fired or aimed

struct Tune {  // (degrees a second, seconds; cam_orbit_tune in config.lua changes any of them while the game runs)
    float yaw = 170, pitch = 95, curve = 1.8f;         // the stick at its end, and how gently it begins
    float gunYaw = 75, gunPitch = 45, gunCurve = 2.2f;  // the same with a weapon out
    float boost = 65;                                  // and this much more once the stick has been at its end for BOOSTIN
    float boostIn = 0.25f;
    float dead = 0.12f;                                // of the stick's way: nothing
    float up = 0.08f, down = 0.05f;                    // how soon the turning follows the stick; and lets go
    float wait = 1.2f, gunWait = 3.f;                  // the stick left alone for this long, the view goes back ...
    float back = 0.9f;                                 // ... in this, and as much again for half a turn
    float lift = 0.55f;                                // a weapon out: the view turns about a point this far over the roof
    float level = -3.f;                                // ... looking down by this much at first (degrees, up)
    float zoom = 0.9f;                                 // ... with this share of the field of view
};

struct In {
    float yaw = 0, pitch = 0;     // where the view looks without the player's look
    float sx = 0, sy = 0;         // the right stick, -1 to 1: right, up
    Mode mode = OFF;
    bool over = false;            // the stick isn't his for this view any more: back at once, moving or not
    float speed = 0;              // the vehicle's, metres a second
    float low = -0.9f, high = 0.3f;  // the pitch the player may look at
    float carry = 0;              // how much of PITCH's change since the last frame his view goes along with (radians)
    float keep = 1;               // and the share of how far up or down of the rule's it is that stays, on this frame
};

class Orbit {
public:
    void reset() { *this = Orbit(); }
    // Is the view the player's, or on its way back from there? (false: it is the rule's to the last bit)
    bool active() const { return held_ || off_ != 0 || offUp_ != 0 || offV_ != 0 || offUpV_ != 0 || mix_ != 0; }
    bool held() const { return held_; }
    float yaw() const { return yaw_; }
    float pitch() const { return pitch_; }
    float mix() const { return mix_; }  // how much of the view is his (0 to 1, softly)

    // The view's way round handed to another look (behind, with R3): how far round from the rest of the view it is, and
    // how it turns from there. From here on only what is up or down of it is still on its way back.
    bool give(float* round, float* turning) {
        if (!held_ && off_ == 0 && offV_ == 0) return false;
        *round = wrap(yaw_ - was_), *turning = held_ ? rate_ - turns_ : offV_;
        if (held_) offUp_ = pitch_ - wasUp_, offUpV_ = rateUp_, backS_ = 0.5f, backT_ = 0;
        held_ = false, off_ = offV_ = 0;
        return true;
    }

    void step(const In& in, float dt, const Tune& t) {
        if (!(dt > 0) || !(dt < 1)) {  // (the same frame again, or the game is paused)
            if (!held_) yaw_ = wrap(in.yaw + off_), pitch_ = in.pitch + offUp_;
            // (the first frame of all: how the view turns from here is known on the next, so that a stick held as the
            // camera comes in takes over a view that turns already, and doesn't begin from nothing)
            if (!known_) known_ = true, was_ = in.yaw, wasUp_ = in.pitch;
            return;
        }
        // how the rule's view turns
        const float turns = known_ ? std::clamp(wrap(in.yaw - was_) / dt, -6.f, 6.f) : 0.f;
        const float nods = known_ ? std::clamp((in.pitch - in.carry - wasUp_) / dt, -3.f, 3.f) : 0.f;
        if (!known_) yaw_ = wrap(in.yaw), pitch_ = in.pitch;
        turns_ = turns;
        known_ = true, was_ = in.yaw, wasUp_ = in.pitch;

        const bool gun = in.mode >= GUN;
        float sx = std::isfinite(in.sx) ? in.sx : 0.f, sy = std::isfinite(in.sy) ? in.sy : 0.f;
        const float way = std::min(std::hypot(sx, sy), 1.f);
        float push = in.mode == OFF ? 0.f : std::clamp((way - t.dead) / std::max(1 - t.dead, 0.05f), 0.f, 1.f);
        if (push > 0.95f && gun) ends_ += dt; else ends_ = 0;
        const float more = gun ? t.boost * std::clamp((ends_ - t.boostIn) / 0.3f, 0.f, 1.f) : 0.f;
        const float share = push > 0 ? std::pow(push, gun ? t.gunCurve : t.curve) / std::hypot(sx, sy) : 0.f;
        const float toYaw = -sx * share * ((gun ? t.gunYaw : t.yaw) + more) * kDeg;  // (the stick right: the view turns right)
        float toUp = sy * share * ((gun ? t.gunPitch : t.pitch) + more / 2) * kDeg;

        if (in.mode != OFF && !held_ && (push > 0 || in.mode == AIM)) {  // his from where it was on the frame before, turning as it turned
            rate_ = turns + offV_, rateUp_ = nods + offUpV_;
            held_ = true, idle_ = 0;
            off_ = offUp_ = offV_ = offUpV_ = 0;
        }
        bool just = false;  // (let go of on this very frame, which has been gone already)
        if (held_) {
            // (a weapon comes out or goes away: the camera rises over the roof or sinks back, and the view tips with it
            // as the rule's does, so that it is no lower on the way than at either end. His word, Jan 1, 2:54 AM: "once you
            // put the gun away ... it brings the camera down a little bit, and then it brings it back up")
            // ... nor does what he aimed up or down by stay as the camera sinks: it goes with the weapon.
            pitch_ += in.carry;
            pitch_ = in.pitch + (pitch_ - in.pitch) * in.keep;
            const auto follow = [&](float& r, float to) {
                const float s = std::fabs(to) >= std::fabs(r) && to * r >= 0 ? t.up : t.down;
                r += (to - r) * (1 - std::exp(-dt / std::max(s, 0.005f)));
            };
            // (up and down it slows as it nears an end, and a view past one, the weapon just put away, is drawn back)
            toUp = std::clamp(toUp, std::min((in.low - pitch_) * 8, 0.6f), std::max((in.high - pitch_) * 8, -0.6f));
            follow(rate_, toYaw), follow(rateUp_, toUp);
            yaw_ = wrap(yaw_ + rate_ * dt), pitch_ = std::clamp(pitch_ + rateUp_ * dt, -1.4f, 1.4f);
            idle_ = push > 0 || in.mode == AIM ? 0 : idle_ + dt;
            // back by itself only with the vehicle under way: from a crawl up to 10 m/s it waits up to twice as long
            const float slow = std::clamp((10 - in.speed) / 7, 0.f, 1.f);
            const bool due = in.speed > 3 && idle_ > (gun ? t.gunWait : t.wait) * (1 + slow);
            if (in.mode == OFF || in.over || due) {
                held_ = false, just = true, backT_ = 0;
                off_ = wrap(yaw_ - in.yaw), offUp_ = pitch_ - in.pitch;
                offV_ = rate_ - turns, offUpV_ = rateUp_ - nods;
                backS_ = in.mode == OFF ? 0.5f : std::max(t.back, 0.1f) * (1 + std::fabs(off_) / kPi);
            }
        }
        if (!held_ && !just) {
            // (the spring takes hold over a third of a second: the view sets off softly)
            backT_ += dt;
            const float u = std::min(backT_ / 0.35f, 1.f), soft = u * u * (3 - 2 * u);
            const auto spring = [&](float& x, float& v) {
                const float k = 4.744f / backS_ * soft, e = std::exp(-k * dt), c = v + k * x;
                x = (x + c * dt) * e, v = (v - k * c * dt) * e;
                if (std::fabs(x) < 2e-4f && std::fabs(v) < 2e-3f) x = v = 0;
            };
            spring(off_, offV_), spring(offUp_, offUpV_);
            offUp_ *= in.keep, offUpV_ *= in.keep;
            yaw_ = wrap(in.yaw + off_), pitch_ = in.pitch + offUp_;
        }
        const float to = held_ ? 1.f : 0.f;
        mix_ += (to - mix_) * (1 - std::exp(-dt / 0.15f));
        if (std::fabs(mix_ - to) < 1e-3f) mix_ = to;
    }

private:
    bool held_ = false, known_ = false;
    float yaw_ = 0, pitch_ = 0, rate_ = 0, rateUp_ = 0;   // his view in the world, and how it turns
    float off_ = 0, offUp_ = 0, offV_ = 0, offUpV_ = 0;   // on its way back: how far it is from the rule's
    float turns_ = 0, was_ = 0, wasUp_ = 0, idle_ = 0, ends_ = 0, backS_ = 0.9f, backT_ = 1, mix_ = 0;
};

// Where the camera is for a view that looks along YAW and PITCH through PIVOT (metres from the vehicle's middle), ARM
// metres behind it, and never lower than FLOOR: the view looks where it looks all the same.
struct Spot { float x, y, z, fx, fy, fz; };
inline Spot spot(float yaw, float pitch, float px, float py, float pz, float arm, float floor) {
    const float c = std::cos(pitch);
    Spot s{0, 0, 0, std::cos(yaw) * c, std::sin(yaw) * c, std::sin(pitch)};
    s.x = px - s.fx * arm, s.y = py - s.fy * arm, s.z = std::max(pz - s.fz * arm, floor);
    return s;
}

}  // namespace orbitfx
