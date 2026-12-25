// The in-car view that leans and looks the way Assetto Corsa's NeckFX does: our own implementation of its behaviour, for
// ViceUnleashed.asi. Credit: the behaviour is NeckFX's, from Custom Shaders Patch by x4fab (ac-custom-shaders-patch,
// cockpit-camera/default). That script comes without a licence, so its text isn't used here: this is our own code for the
// same movement, written after reading it and compared with the original, frame by frame.
//
// No game code and no Windows here: numbers in, numbers out, once per drawn frame.
#pragma once
#include <algorithm>
#include <cmath>

namespace neckfx {

struct Vec {
    float x = 0, y = 0, z = 0;
    Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator*(float k) const { return {x * k, y * k, z * k}; }
};
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline Vec unit(Vec a) {
    const float n = std::sqrt(dot(a, a));
    return n > 1e-9f ? a * (1.f / n) : a;
}

// NeckFX's own defaults, as Content Manager shows them.
struct Settings {
    float slideLook = 0.5f;  // "Slide following amount"
    float roadLook = 0.7f;   // "Track following amount"
    float steerLook = 0;     // "Steering following", 0.7 there; NeckFX only uses it with its "Track following" off
    // Ours, not NeckFX's: its body movement as shares of its own (1 = as NeckFX), and the head's place from the seat's.
    float lean = 1, tilt = 1, push = 1, bumps = 1;
    float seatUp = 0, seatForward = 0;  // metres
    // How fast each look follows, as a share of NeckFX's own pace (his word, Dec 23: "the camera is not picking up as
    // fast as the turns are ... going from left to right on a big drift"), and how much of NeckFX's dead zone at the
    // start of a slide is kept (0: the head turns from the first of the slide).
    float slideSpeed = 1, steerSpeed = 1, roadSpeed = 1, slideFrom = 1;
    bool rigid = false;  // a camera fixed to the car (the hood, the bumper): it looks, but no head moves
};

// The car this frame. "Side" is the car's right (either side would do, as long as it is the same one throughout).
struct Car {
    float dt = 0;                            // the frame's length on the game's clock, seconds
    float side = 0, speed = 0;               // m/s: sideways, and in all
    float gSide = 0, gUp = 0, gForward = 0;  // acceleration in G
    float roadSide = 0, roadForward = 0;     // which way the road is 20 m on (a unit vector); 0, 0 = no road known
    float steer = 0;                         // the front wheels' angle, radians, + towards the side
    float tyreSide = 0, tyreSpeed = 0;       // the front wheel over the ground, m/s: across its own rolling direction, in all
    bool teleported = false;
    float lookMix = 1;                       // 0 while the player looks round himself
};

// What to add to the seat's view, in the car's axes.
struct Lean {
    float lookSide = 0, lookUp = 0;             // onto the forward vector
    float tiltSide = 0;                         // onto the up vector
    float moveSide = 0, moveUp = 0, moveForward = 0;  // metres
};

class Neck {
public:
    Lean step(const Car& c, const Settings& s = {}) {
        // A frame's share of the way: what is left after a sixtieth is KEEP. Straight in dt, as NeckFX has it, so a
        // slow frame goes as far as NeckFX goes on one.
        const float sixtieths = c.dt * 60.f;
        const auto ease = [sixtieths](float& v, float to, float keep, float pace = 1.f) {
            v += (to - v) * std::clamp((1.f - keep) * pace * sixtieths, 0.f, 1.f);
        };

        // The slide: the head turns to where the car is going once it goes sideways enough. "Grip" is 1 while driving
        // and runs out over 2 s of sliding (4 s back); it takes away the first 0.2 of the slide and hands the steering
        // look over to the slide look.
        const float slide = c.side / std::max(3.f, c.speed);
        const float size = std::fabs(slide) * s.slideLook;
        grip_ = std::clamp(grip_ + (size > 0.2f ? -c.dt / 2 : c.dt / 4), 0.f, 1.f);
        ease(quick_, size / 2, 0.99f);
        ease(slideTurn_, std::copysign(std::max(size - 0.2f * s.slideFrom * grip_, 0.f), slide), 0.964f + quick_ / 50,
             s.slideSpeed);
        const float grip2 = grip_ * grip_;

        // The steering: twice the wheels' angle past a small dead zone, from 1 m/s up to full at 11; less with the front tyre slipping.
        float steer = 2 * c.steer * std::clamp(c.speed / 10 - 0.1f, 0.f, 1.f);
        steer = std::copysign(std::max(std::fabs(steer) - 0.05f, 0.f), steer);
        const float slip = std::fabs(c.tyreSide) / (1 + c.tyreSpeed);
        ease(steerAim_, steer / (1 + slip), 0.97f, s.steerSpeed);
        const float away = std::fabs(steerWas_ - steer);
        steerWas_ = steerAim_;
        ease(steerTurn_, steerAim_ * grip2, 0.85f - std::min(away * std::sqrt(away) * 0.15f, 0.15f), s.steerSpeed);

        // The road: towards where it is 20 m on, from the same speeds as the steering, given up in a slide.
        ease(roadBlend_, std::sqrt(std::clamp(c.roadForward, 0.f, 1.f)), 0.99f);
        ease(roadTurn_, c.roadSide * grip2 * std::clamp(c.speed / 10 - 0.1f, 0.f, 1.f) * s.roadLook * roadBlend_, 0.95f,
             s.roadSpeed);

        const float turn = slideTurn_ + roadTurn_ + steerTurn_ * s.steerLook;

        // The body: the head is left behind by the push, then catches up.
        ease(pushZ_, -c.gForward, 0.96f);
        ease(headZ_, pushZ_, 0.98f);
        ease(moveZ_, std::clamp((pushZ_ - headZ_) * 0.02f / (1 + std::fabs(turn)), -0.02f, 0.2f), 0.9f);
        ease(headZ_, 0, 0.99f);

        ease(pushX_, -c.gSide, 0.96f);
        ease(headX_, pushX_, 0.98f);
        ease(moveX_, (pushX_ - headX_) * 0.01f / (2 - grip2 + std::fabs(turn)), 0.9f);
        ease(headX_, 0, 0.99f);

        ease(pushY_, std::copysign((std::sqrt(std::fabs(c.gUp) + 1) - 1) * 0.02f, c.gUp), 0.952f);
        ease(headY_, pushY_, 0.98f);
        const float bob = std::clamp(pushY_, -0.01f, 0.01f) / (1 + headY_ * 2);
        ease(headY_, 0, 0.99f);

        if (c.teleported || c.speed < 3) pushX_ = pushY_ = pushZ_ = headX_ = headZ_ = moveX_ = moveZ_ = 0;

        // (the shares are put on what comes out, not on the movement itself: at 1 it is NeckFX's to the last bit)
        const float mx = s.rigid ? 0 : moveX_ * s.lean, mz = s.rigid ? 0 : moveZ_ * s.push, b = s.rigid ? 0 : bob * s.bumps;
        Lean l;
        l.lookSide = (turn - mx / 2) * c.lookMix;
        l.lookUp = -mz / (2 + std::fabs(headZ_) * 2) - b / 3;
        l.tiltSide = mx * s.tilt;
        l.moveSide = mx;
        l.moveUp = b - (mz + std::fabs(mx)) * 0.1f + s.seatUp;
        l.moveForward = mz + s.seatForward;
        return l;
    }
    void reset() { *this = Neck(); }

private:
    float grip_ = 1, quick_ = 0, slideTurn_ = 0;
    float steerAim_ = 0, steerWas_ = 0, steerTurn_ = 0;
    float roadBlend_ = 0, roadTurn_ = 0;
    float pushX_ = 0, headX_ = 0, moveX_ = 0;
    float pushY_ = 0, headY_ = 0;
    float pushZ_ = 0, headZ_ = 0, moveZ_ = 0;
};

// The lean put onto a camera. SIDE, UP and FORWARD are the car's; the camera's own three axes and place are changed.
inline void apply(const Lean& l, Vec side, Vec up, Vec forward, Vec& camRight, Vec& camForward, Vec& camUp, Vec& camPos) {
    camPos = camPos + side * l.moveSide + up * l.moveUp + forward * l.moveForward;
    camForward = unit(camForward + side * l.lookSide + up * l.lookUp);
    camRight = unit(cross(camForward, camUp + side * l.tiltSide));  // (right-handed axes, z up, as GTA VI has them)
    camUp = cross(camRight, camForward);
}

}  // namespace neckfx
